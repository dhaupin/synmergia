## nm_scale_host.gd -- the HOST half of the 100-slot NetworkManager scale harness.
##
## Starts the REAL NetworkManager ENet server (start_server, MAX_PLAYERS slots
## plus REFUSAL_SLOTS), seats one world row per live connected peer, and sends
## the per-tick state snapshot to every connected peer at 20 Hz (the tick rate
## TickService uses).
##
## Two transport modes (round 4, T142-SYN-2MWMJ):
##   - --aoi_radius=0 (default): the legacy full broadcast through the real
##     `NetworkManager.broadcast_world_state()` door. One snapshot is built and
##     serialized once per tick and the same bytes go to every connected peer.
##   - --aoi_radius=R > 0: per-peer AOI/diff scoping through
##     `NetworkManager.broadcast_world_state_scoped()`. Each live peer row sits
##     at a deterministic grid slot (slot = peer_id % 100 on a 10x10 grid 12 m
##     apart); a peer sees only rows whose anchor is within R metres of its own
##     position, plus the global `world/host` row (no anchor). With
##     --delta=1 (default) a peer's later ticks carry only rows changed since
##     its previous tick plus `del` rows for rows that left its view.
##
## Row layout (same rows in both modes, so the full-broadcast byte figure is
## measured on the same snapshot):
##   - world/host: global row (no anchor).
##   - agent/peer_<pid>: one row per live peer at its grid slot; about 10% of
##     rows step 0.25 m every tick (bounded), so delta scoping has real changes
##     to report. The tick counter lives in the payload envelope only, never in
##     a row state.
##
## It measures, tick by tick:
##   - the host tick cost in microseconds (build + serialize + queue for every
##     connected peer), reported as p50 / p99 / max against the 50 ms budget;
##   - the bytes queued per tick: bytes_per_tick_peak is the REAL peak total
##     serialized payload bytes sent in one tick across all peers (full mode:
##     snapshot x peers; scoped mode: the scoped door's returned bytes);
##   - joins and leaves (churn) through NetworkManager's own signals;
##   - host RSS / peak RSS and CPU ms over the run;
##   - join-queue counters (round 4 item 2, T143-SYN-JJCNW): a peer past the
##     cap is queued (peer_queued) for up to NetworkManager.join_queue_timeout_ms;
##     a freed seat promotes the oldest waiter (peer_queue_promoted); a timeout
##     refuses by name ("server full (N players)") and disconnects after 0.2 s
##     (peer_queue_refused with timed_out=true); a full queue refuses at once
##     (timed_out=false). The runner reads the named line from this log.
##
## Loopback firewall note: every guest socket shares 127.0.0.1, and the
## production AppFirewall per-IP cap is 3 connections. This load harness lifts
## that per-IP cap to cap + 16 for its own run (the real clients in a
## deployment have distinct addresses); the firewall gate itself stays pinned
## by game/tests/test_net_limits.gd.
##
## Run it through `sh scripts/nm_scale_harness.sh`. Alone:
##   godot --headless --path game --script res://tests/support/nm_scale_host.gd \
##     -- --port=18320 --clients=8 --hold=40
##   godot --headless --path game --script res://tests/support/nm_scale_host.gd \
##     -- --port=18320 --clients=8 --hold=40 --aoi_radius=25 --delta=1
##
## Prints:
##   HOST READY pid, port, cap, expected
##   HOST FULL live=<n>                  (once, when live peers first reach cap)
##   HOST MEM t, rss_kb, hwm_kb, live, joins, leaves, ticks, bytes_sent
##                                       (every --mem_every_ms, default 5000)
##   HOST RESULT pid, cap, expected, peak_peers, joins, leaves, ticks, tick_us,
##               tick_p50_us, tick_p99_us, tick_max_us, tick_over_budget,
##               tick_gap_max_us, first_join_ms, last_join_ms,
##               snap_bytes, snap_bytes_peak, bytes_per_tick_peak,
##               bytes_per_tick_max, bytes_per_tick_avg,
##               full_broadcast_bytes_per_tick, mode, aoi_radius, delta,
##               bytes_sent, rss_kb, rss_peak_kb, cpu_ms, wall_ms,
##               host_mem_samples, queue_queued, queue_promoted,
##               queue_refused_timeout, queue_refused_full, queue_peak,
##               queue_max, join_queue_timeout_ms
## snap_bytes / snap_bytes_peak are the FULL-broadcast snapshot size at the
## peak live count (cached; the same measure as round 3). In scoped mode that
## is the comparison baseline, not what was queued; bytes_per_tick_peak is
## always the real peak bytes queued in one tick, and bytes_per_tick_avg is
## bytes_sent / ticks.
## --settle_ms=<n> keeps the host alive <n> ms AFTER the last peer leaves so
## the memory curve shows the post-run settle with no peers left (it no
## longer waits out the 90 s hold pad: a 30-minute soak ends ~SETTLE_MS after
## its clients finish).
extends SceneTree

const TICK_USEC: int = 50000
const TICK_BUDGET_US: int = 50000
const QUIET_EXIT_MS: int = 3000
const JOIN_WAIT_MS: int = 30000
const GRID_COLS: int = 10
const GRID_SPACING_M: float = 12.0
const GRID_ORIGIN: Vector3 = Vector3(10.0, 0.0, 40.0)

var _nm
var _port: int = 18320
var _expected: int = 8
var _hold_sec: int = 40
var _cap: int = 0
var _root_hash: PackedByteArray = PackedByteArray()
var _tick: int = 0
var _joins: int = 0
var _leaves: int = 0
var _peak_peers: int = 0
var _full_printed: bool = false
var _last_join_ms: int = 0
## Join span relative to HOST READY (ms): when the first and last peer was
## admitted, and the max gap between two consecutive tick launches (shows a
## stalled main loop that tick cost alone would hide).
var _ready_ms: int = 0
var _first_join_ms: int = -1
var _last_join_rel_ms: int = -1
var _prev_tick_us: int = 0
var _tick_gap_max_us: int = 0
var _tick_us: Array = []
## Host memory curve: one `HOST MEM` line every --mem_every_ms (and during the
## post-run settle window). RSS is VmRSS; HWM is the kernel high-water mark.
var _mem_every_ms: int = 5000
var _settle_ms: int = 0
var _mem_samples: int = 0
var _next_mem_ms: int = 0
var _bytes_sent: int = 0
var _bytes_per_tick_max: int = 0
## Round 4 scoping: --aoi_radius=0 is the full broadcast baseline; > 0 scopes
## each peer's rows by distance (and --delta = 1 sends per-peer deltas).
var _aoi_radius: float = 0.0
var _aoi_radius_text: String = "0"
var _delta: bool = true
var _rss_kb: int = -1
var _rss_peak_kb: int = -1
var _cpu_ms_end: int = -1
## Join-queue counters (T143-SYN-JJCNW).
var _queue_queued: int = 0
var _queue_promoted: int = 0
var _queue_refused_timeout: int = 0
var _queue_refused_full: int = 0
var _queue_peak: int = 0
## Tick-shape mode (T0G2YX-SYN-7KPCZ): `--row_shape=tick` sends the PRODUCTION
## tick door's rows -- `[path, old_hash, new_hash, value_bytes]` through
## `send_to_peer`, one payload per peer -- instead of the dict-row snapshot the
## broadcast doors fan out. The SAME payloads are serialized twice (with and
## without the wire codec) on a sampled tick, so a before/after byte figure is
## taken on one row set, one peer count and one tick shape.
const TICK_SAMPLE_EVERY: int = 5
var _row_shape: String = "state"
var _value_bytes: int = 200
var _tick_bytes_encoded: int = 0
var _tick_bytes_plain: int = 0
var _tick_samples: int = 0
var _tick_bytes_encoded_max: int = 0
var _tick_bytes_plain_max: int = 0
var _sent_hashes: Dictionary = {}
var _tick_send_us: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_port = int(args.get("port", "18320"))
	_expected = int(args.get("clients", "8"))
	_hold_sec = int(args.get("hold", "40"))
	_mem_every_ms = int(args.get("mem_every_ms", "5000"))
	_settle_ms = int(args.get("settle_ms", "0"))
	_aoi_radius_text = str(args.get("aoi_radius", "0")).strip_edges()
	if _aoi_radius_text == "":
		_aoi_radius_text = "0"
	_aoi_radius = float(_aoi_radius_text)
	_delta = str(args.get("delta", "1")) == "1"
	_row_shape = str(args.get("row_shape", "state")).strip_edges()
	_value_bytes = int(args.get("value_bytes", "200"))
	await process_frame
	await process_frame
	_nm = root.get_node_or_null("NetworkManager")
	if _nm == null:
		print("HOST REFUSED: no NetworkManager autoload")
		quit(1)
		return
	if _aoi_radius > 0.0 and not _nm.has_method("broadcast_world_state_scoped"):
		print("HOST REFUSED: NetworkManager has no broadcast_world_state_scoped")
		quit(1)
		return
	_cap = int(_nm.MAX_PLAYERS)
	# Loopback load test: 100 guests share 127.0.0.1, so lift the per-IP
	# connection cap (default 3) for this harness process only.
	var fw = root.get_node_or_null("AppFirewall")
	if fw != null and fw.has_method("configure"):
		fw.configure(-1, -1, _cap + 16)
	if not _nm.start_server(_port):
		print("HOST REFUSED: NetworkManager.start_server(%d) returned false" % _port)
		quit(1)
		return
	_root_hash.resize(32)
	_root_hash.fill(7)
	_nm.peer_connected.connect(_on_peer_joined)
	_nm.peer_disconnected.connect(_on_peer_left)
	if _nm.has_signal("peer_queued"):
		_nm.peer_queued.connect(_on_peer_queued)
	if _nm.has_signal("peer_queue_promoted"):
		_nm.peer_queue_promoted.connect(_on_peer_promoted)
	if _nm.has_signal("peer_queue_refused"):
		_nm.peer_queue_refused.connect(_on_peer_refused)
	var started_ms: int = Time.get_ticks_msec()
	_ready_ms = started_ms
	var cpu_start: int = _proc_cpu_ms()
	_snapshot_proc()
	print("HOST READY pid=%d port=%d cap=%d expected=%d" % [
		OS.get_process_id(), _port, _cap, _expected])

	var deadline_ms: int = started_ms + int(_hold_sec) * 1000
	_next_mem_ms = started_ms
	var settle_deadline_ms: int = deadline_ms + _settle_ms
	var next_tick_us: int = Time.get_ticks_usec() + TICK_USEC
	# With --settle_ms > 0 the host stays SETTLE_MS after the last peer leaves
	# (empty_since_ms), not until deadline + settle: a 30-minute soak must show
	# its post-run window without also waiting out the 90 s hold pad.
	var empty_since_ms: int = -1
	while Time.get_ticks_msec() < deadline_ms or Time.get_ticks_msec() < settle_deadline_ms:
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		var now_ms: int = Time.get_ticks_msec()
		if _nm.has_method("get_join_queue_size"):
			var qs: int = int(_nm.get_join_queue_size())
			if qs > _queue_peak:
				_queue_peak = qs
		if now_ms >= _next_mem_ms:
			_next_mem_ms = now_ms + _mem_every_ms
			_sample_mem(now_ms - started_ms)
		if now_us >= next_tick_us:
			if _prev_tick_us > 0:
				var gap_us: int = now_us - _prev_tick_us
				if gap_us > _tick_gap_max_us:
					_tick_gap_max_us = gap_us
			_prev_tick_us = now_us
			next_tick_us += TICK_USEC
			if next_tick_us < now_us - TICK_USEC:
				next_tick_us = now_us + TICK_USEC
			_run_tick()
		var live: int = _live_peers()
		if live > _peak_peers:
			_peak_peers = live
		if not _full_printed and live >= _cap:
			_full_printed = true
			print("HOST FULL live=%d" % live)
		# Stop once every expected peer has joined and the session has been
		# empty for its settle window (with --settle_ms > 0) or the quiet window
		# (churn gaps are far shorter than either).
		if _joins >= _expected and live == 0 and _joins > 0:
			if empty_since_ms < 0:
				empty_since_ms = now_ms
			var empty_for_ms: int = now_ms - empty_since_ms
			if _settle_ms > 0:
				if empty_for_ms >= _settle_ms:
					break
			elif empty_for_ms >= QUIET_EXIT_MS:
				break
		else:
			empty_since_ms = -1
		# Nobody ever came: stop at the join wait instead of burning the hold.
		if _joins == 0 and Time.get_ticks_msec() - started_ms >= JOIN_WAIT_MS:
			break
		OS.delay_msec(1)

	_sample_mem(Time.get_ticks_msec() - started_ms)
	var wall_ms: int = Time.get_ticks_msec() - started_ms
	_cpu_ms_end = _proc_cpu_ms() - cpu_start
	_snapshot_proc()
	_tick_us.sort()
	var p50: int = _pct(_tick_us, 0.50)
	var p99: int = _pct(_tick_us, 0.99)
	var worst: int = int(_tick_us[_tick_us.size() - 1]) if not _tick_us.is_empty() else 0
	var over: int = 0
	for us in _tick_us:
		if int(us) > TICK_BUDGET_US:
			over += 1
	var snap_peak: int = _payload_bytes(_peak_peers)
	var full_per_tick_peak: int = snap_peak * _peak_peers
	var ticks: int = _tick_us.size()
	var per_tick_avg: int = int(float(_bytes_sent) / float(max(1, ticks)))
	var mode: String = "full"
	if _row_shape == "tick":
		mode = "tick"
	elif _aoi_radius > 0.0:
		mode = "aoi_delta" if _delta else "aoi"
	var qmax_raw: Variant = _nm.get("max_join_queue")
	var queue_max: int = int(qmax_raw) if qmax_raw != null else -1
	var qt_raw: Variant = _nm.get("join_queue_timeout_ms")
	var join_timeout_ms: int = int(qt_raw) if qt_raw != null else -1
	print("HOST RESULT pid=%d port=%d cap=%d expected=%d peak_peers=%d joins=%d leaves=%d ticks=%d tick_us=%d tick_p50_us=%d tick_p99_us=%d tick_max_us=%d tick_over_budget=%d tick_gap_max_us=%d first_join_ms=%d last_join_ms=%d snap_bytes=%d snap_bytes_peak=%d bytes_per_tick_peak=%d bytes_per_tick_max=%d bytes_per_tick_avg=%d full_broadcast_bytes_per_tick=%d mode=%s aoi_radius=%s delta=%d bytes_sent=%d rss_kb=%d rss_peak_kb=%d cpu_ms=%d wall_ms=%d host_mem_samples=%d queue_queued=%d queue_promoted=%d queue_refused_timeout=%d queue_refused_full=%d queue_peak=%d queue_max=%d join_queue_timeout_ms=%d row_shape=%s value_bytes=%d tick_send_p50_us=%d tick_send_p99_us=%d tick_bytes_encoded_avg=%d tick_bytes_plain_avg=%d tick_bytes_encoded_max=%d tick_bytes_plain_max=%d tick_samples=%d" % [
		OS.get_process_id(), _port, _cap, _expected, _peak_peers, _joins, _leaves,
		ticks, ticks, p50, p99, worst, over, _tick_gap_max_us,
		_first_join_ms, _last_join_rel_ms, snap_peak,
		snap_peak, _bytes_per_tick_max, _bytes_per_tick_max, per_tick_avg,
		full_per_tick_peak, mode, _aoi_radius_text, int(_delta),
		_bytes_sent, _rss_kb, _rss_peak_kb, _cpu_ms_end, wall_ms, _mem_samples,
		_queue_queued, _queue_promoted, _queue_refused_timeout, _queue_refused_full,
		_queue_peak, queue_max, join_timeout_ms,
		_row_shape, _value_bytes,
		_pct(_tick_send_us, 0.5), _pct(_tick_send_us, 0.99),
		int(float(_tick_bytes_encoded) / float(max(1, _tick_samples))),
		int(float(_tick_bytes_plain) / float(max(1, _tick_samples))),
		_tick_bytes_encoded_max, _tick_bytes_plain_max, _tick_samples])
	_nm.stop_server()
	quit(0)


func _live_peers() -> int:
	return _nm.connected_peers.size() if _nm != null else 0


## One point of the host memory curve. rss_kb / hwm_kb come from
## /proc/self/status (VmRSS / VmHWM); live is NetworkManager.connected_peers.
func _sample_mem(rel_ms: int) -> void:
	_snapshot_proc()
	_mem_samples += 1
	print("HOST MEM t=%d rss_kb=%d hwm_kb=%d live=%d joins=%d leaves=%d ticks=%d bytes_sent=%d" % [
		rel_ms, _rss_kb, _rss_peak_kb, _live_peers(), _joins, _leaves,
		_tick_us.size(), _bytes_sent])


func _on_peer_joined(_id: int) -> void:
	_joins += 1
	_last_join_ms = Time.get_ticks_msec()
	var rel: int = _last_join_ms - _ready_ms
	if _first_join_ms < 0:
		_first_join_ms = rel
	_last_join_rel_ms = rel


func _on_peer_left(_id: int) -> void:
	_leaves += 1


func _on_peer_queued(_id: int) -> void:
	_queue_queued += 1


func _on_peer_promoted(_id: int) -> void:
	_queue_promoted += 1


func _on_peer_refused(_id: int, _reason: String, timed_out: bool) -> void:
	if timed_out:
		_queue_refused_timeout += 1
	else:
		_queue_refused_full += 1


## One host tick: build the state snapshot from the live peers and hand it to
## every connected peer through the real send door (full broadcast when
## --aoi_radius=0, per-peer AOI/delta scoping otherwise). The timer only
## covers the tick work itself (build + serialize + queue), not the 50 ms wait.
func _run_tick() -> void:
	var ids: Array = _nm.connected_peers.keys()
	if ids.is_empty():
		return
	ids.sort()
	var t0: int = Time.get_ticks_usec()
	_tick += 1
	if _row_shape == "tick":
		_run_tick_rows(ids)
		return
	var payload: Dictionary = _build_payload(ids)
	var per_tick: int = 0
	if _aoi_radius > 0.0:
		var scoped: Dictionary = _nm.broadcast_world_state_scoped(
			payload, _build_views(ids), _build_anchors(ids), _aoi_radius, _delta)
		per_tick = int(scoped.get("bytes", 0))
	else:
		var full: Dictionary = _nm.broadcast_world_state(payload)
		per_tick = int(full.get("bytes", 0)) * int(full.get("peers", 0))
	var cost: int = Time.get_ticks_usec() - t0
	_tick_us.append(cost)
	_bytes_sent += per_tick
	if per_tick > _bytes_per_tick_max:
		_bytes_per_tick_max = per_tick


## Deterministic 10x10 grid seat for a peer: slot = peer_id % 100, 12 m apart.
## About 10% of rows step 0.25 m every tick (the row stays at the new offset
## until its next step), so delta scoping has real changed rows to send and
## positions stay bounded near the grid seat.
func _peer_pos(peer_id: int, tick: int) -> Vector3:
	var slot: int = absi(peer_id) % 100
	var col: int = slot % GRID_COLS
	var row_i: int = int(slot / GRID_COLS)
	var pos := Vector3(GRID_ORIGIN.x + float(col) * GRID_SPACING_M, 0.0,
		GRID_ORIGIN.z + float(row_i) * GRID_SPACING_M)
	var phase: int = int((tick + slot) / 10)
	if (phase + slot) % 2 == 0:
		pos.x += 0.25
	return pos


## The production tick door, measured: the state-tree diff is built ONCE (one
## value blob and one hash per row, as the server's T3 tree does), then each
## peer gets its own AOI/delta slice of it through `NetworkManager.send_to_peer`
## -- the door the game uses. Byte cost is read off the SAME payloads two ways
## (`encode_wire_payload` and the bare form) on a sampled tick, so the
## comparison cannot drift on row count, peer count or tick shape. The tick
## figure covers build + select + send; `tick_send_*` is the send alone.
func _run_tick_rows(ids: Array) -> void:
	var t0: int = Time.get_ticks_usec()
	var table: Dictionary = _tick_row_table(ids)
	var payloads: Array = []
	for raw in ids:
		var pid: int = int(raw)
		var peer_payload: Dictionary = _build_tick_payload_for(pid, ids, table)
		if peer_payload.is_empty():
			continue
		payloads.append([pid, peer_payload])
	var t_built: int = Time.get_ticks_usec()
	for entry in payloads:
		_nm.send_to_peer(int(entry[0]), entry[1])
	var t_sent: int = Time.get_ticks_usec()
	_tick_us.append(t_sent - t0)
	_tick_send_us.append(t_sent - t_built)
	var encoded_total: int = 0
	var plain_total: int = 0
	if (_tick % TICK_SAMPLE_EVERY) == 0:
		for entry in payloads:
			var peer_payload: Dictionary = entry[1]
			encoded_total += _nm._serialize_payload(_nm.encode_wire_payload(peer_payload)).size()
			plain_total += _nm._serialize_payload(peer_payload).size()
		_tick_bytes_encoded += encoded_total
		_tick_bytes_plain += plain_total
		_tick_samples += 1
		_tick_bytes_encoded_max = maxi(_tick_bytes_encoded_max, encoded_total)
		_tick_bytes_plain_max = maxi(_tick_bytes_plain_max, plain_total)
	_bytes_sent += encoded_total
	if encoded_total > _bytes_per_tick_max:
		_bytes_per_tick_max = encoded_total


## One value blob and one hash per row, computed ONCE per tick: the server's T3
## tree hashes a row once and fans the same bytes to every peer, so a per-peer
## hash would charge the harness for work the game never does.
func _tick_row_table(ids: Array) -> Dictionary:
	var table: Dictionary = {}
	var host_value: PackedByteArray = _row_value(-1, Vector3.ZERO)
	table["world/host"] = [host_value, _hash32(host_value)]
	for raw in ids:
		var other: int = int(raw)
		var path: String = "agent/peer_%d" % other
		var value: PackedByteArray = _row_value(other, _peer_pos(other, _tick))
		table[path] = [value, _hash32(value)]
	return table


## One peer's tick payload in the production row shape
## `[path, old_hash, new_hash, value_bytes]`: `_aoi_radius` decides what it can
## see (0 = every row, the flat case), `_delta` sends only rows whose value hash
## changed since that peer's last tick.
func _build_tick_payload_for(pid: int, ids: Array, table: Dictionary) -> Dictionary:
	var view: Vector3 = _peer_pos(pid, _tick)
	var rows: Array = []
	var sent: Dictionary = _sent_hashes.get(pid, {})
	var next_sent: Dictionary = {}
	var host_entry: Array = table["world/host"]
	var host_old: PackedByteArray = sent.get("world/host", _zero_hash())
	if not _delta or host_old != host_entry[1]:
		rows.append(["world/host", host_old, host_entry[1], host_entry[0]])
	next_sent["world/host"] = host_entry[1]
	for raw in ids:
		var other: int = int(raw)
		if _aoi_radius > 0.0 and view.distance_to(_peer_pos(other, _tick)) > _aoi_radius:
			continue
		var path: String = "agent/peer_%d" % other
		var entry: Array = table[path]
		var new_hash: PackedByteArray = entry[1]
		var old_hash: PackedByteArray = sent.get(path, _zero_hash())
		if _delta and old_hash == new_hash:
			continue
		rows.append([path, old_hash, new_hash, entry[0]])
		next_sent[path] = new_hash
	_sent_hashes[pid] = next_sent
	if rows.is_empty():
		return {}
	return {"tick": _tick, "root_hash": _root_hash, "diff": rows, "lod_level": 0}


## A deterministic value blob of the production size: `var_to_bytes` of an
## entity's state is a few hundred bytes, and that blob is what the wire codec
## exists for. The blob depends on the row's POSITION, so a row that did not
## move hashes the same and a delta leg can elide it.
func _row_value(id: int, pos: Vector3) -> PackedByteArray:
	var v := PackedByteArray()
	v.resize(_value_bytes)
	var seed: int = (id * 2654435761) ^ int(pos.x * 1000.0) ^ (int(pos.z * 1000.0) << 3)
	for i in range(_value_bytes):
		v[i] = (seed >> ((i % 4) * 8)) & 0xff
	return v


## SHA-256 of a value blob, the same 32 bytes a state-tree row carries in its
## two hash slots (`PackedByteArray` has no `sha256_buffer`; that is a String
## method, so the byte hash goes through HashingContext).
func _hash32(value: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(value)
	return ctx.finish()


func _zero_hash() -> PackedByteArray:
	var h := PackedByteArray()
	h.resize(32)
	return h


func _build_payload(ids: Array) -> Dictionary:
	var rows: Array = []
	var t: int = _tick
	rows.append({"op": "set", "path": "world/host",
		"state": {"p": [GRID_ORIGIN.x, 0.0, GRID_ORIGIN.z], "y": 0.0, "hp": 100}})
	for raw in ids:
		var pid: int = int(raw)
		var pos: Vector3 = _peer_pos(pid, t)
		rows.append({"op": "set", "path": "agent/peer_%d" % pid,
			"state": {"p": [pos.x, 0.0, pos.z], "y": 0.0, "hp": 100}})
	return {"tick": t, "root_hash": _root_hash, "diff": rows, "lod_level": 0}


## Per-peer world positions for the scoped door (one per live peer).
func _build_views(ids: Array) -> Dictionary:
	var views: Dictionary = {}
	for raw in ids:
		var pid: int = int(raw)
		views[pid] = _peer_pos(pid, _tick)
	return views


## Row anchors for the scoped door; `world/host` is deliberately absent so it
## stays a global row every peer receives.
func _build_anchors(ids: Array) -> Dictionary:
	var anchors: Dictionary = {}
	for raw in ids:
		var pid: int = int(raw)
		anchors["agent/peer_%d" % pid] = _peer_pos(pid, _tick)
	return anchors


## The exact byte size `NetworkManager._serialize_payload` produces for one
## FULL-broadcast snapshot at `live` peers (cached per peer count: the row
## shape depends only on the count, so the measurement is not charged to every
## tick). Used for the full_broadcast_bytes_per_tick comparison figure.
var _size_cache: Dictionary = {}
func _payload_bytes(live: int) -> int:
	if _size_cache.has(live):
		return int(_size_cache[live])
	var ids: Array = []
	for i in range(live):
		ids.append(i + 2)
	var payload: Dictionary = _build_payload(ids)
	var n: int = _nm._serialize_payload(payload).size()
	_size_cache[live] = n
	return n


## A real percentile: the values are a TIME SERIES, so the element at
## `size * fraction` is "the tick halfway through the run", not the median.
## Sorting a copy is what makes p50/p99 answer the question the gate asks.
func _pct(values: Array, fraction: float) -> int:
	if values.is_empty():
		return -1
	var sorted_values: Array = values.duplicate()
	sorted_values.sort()
	var index: int = int(round(float(sorted_values.size() - 1) * fraction))
	index = clampi(index, 0, sorted_values.size() - 1)
	return int(sorted_values[index])


func _snapshot_proc() -> void:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
			_rss_kb = _first_int(line)
		elif line.begins_with("VmHWM:"):
			_rss_peak_kb = _first_int(line)


func _proc_cpu_ms() -> int:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return -1
	var line: String = f.get_line()
	var close_paren: int = line.rfind(")")
	if close_paren < 0:
		return -1
	var rest: PackedStringArray = line.substr(close_paren + 2).split(" ", false)
	# rest[0] is field 3 (state); utime is field 14 (index 11), stime 15 (12).
	if rest.size() < 13:
		return -1
	var ticks: int = int(rest[11]) + int(rest[12])
	# USER_HZ is 100 on Linux: one clock tick is 10 ms.
	return ticks * 10


func _first_int(line: String) -> int:
	for token in line.split(" ", false):
		if token.is_valid_int():
			return int(token)
	return -1


func _args() -> Dictionary:
	var out: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var token: String = str(raw)
		if not token.begins_with("--") or not token.contains("="):
			continue
		var body: String = token.substr(2)
		var eq: int = body.find("=")
		out[body.substr(0, eq)] = body.substr(eq + 1)
	return out
