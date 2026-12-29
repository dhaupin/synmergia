## nm_scale_host.gd -- the HOST half of the 100-slot NetworkManager scale harness.
##
## Starts the REAL NetworkManager ENet server (start_server, MAX_PLAYERS slots
## plus REFUSAL_SLOTS), seats one world row per live connected peer, and sends
## the same per-tick state snapshot to every connected peer through the real
## `NetworkManager.send_to_peer()` door at 20 Hz (the tick rate TickService
## uses). It measures, tick by tick:
##   - the host tick cost in microseconds (build + serialize + queue for every
##     connected peer), reported as p50 / p99 / max against the 50 ms budget;
##   - the snapshot size per tick (serialized payload bytes x connected peers);
##   - joins and leaves (churn) through NetworkManager's own signals;
##   - host RSS / peak RSS and CPU ms over the run.
## A peer past the cap is refused by NetworkManager by name ("server full
## (N players)"); the runner reads that line from this log.
##
## Run it through `sh scripts/nm_scale_harness.sh`. Alone:
##   godot --headless --path game --script res://tests/support/nm_scale_host.gd \
##     -- --port=18320 --clients=8 --hold=40
##
## Prints:
##   HOST READY pid, port, cap, expected
##   HOST FULL live=<n>                  (once, when live peers first reach cap)
##   HOST RESULT pid, cap, expected, peak_peers, joins, leaves, ticks, tick_us,
##               tick_p50_us, tick_p99_us, tick_max_us, tick_over_budget,
##               snap_bytes, snap_bytes_per_tick, snap_bytes_per_tick_max,
##               bytes_sent, rss_kb, rss_peak_kb, cpu_ms, wall_ms
extends SceneTree

const TICK_USEC: int = 50000
const TICK_BUDGET_US: int = 50000
const QUIET_EXIT_MS: int = 3000
const JOIN_WAIT_MS: int = 30000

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
var _tick_us: Array = []
var _bytes_sent: int = 0
var _snap_bytes: int = 0
var _snap_bytes_per_tick_max: int = 0
var _snap_bytes_last: int = 0
var _rss_kb: int = -1
var _rss_peak_kb: int = -1
var _cpu_ms_end: int = -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_port = int(args.get("port", "18320"))
	_expected = int(args.get("clients", "8"))
	_hold_sec = int(args.get("hold", "40"))
	await process_frame
	await process_frame
	_nm = root.get_node_or_null("NetworkManager")
	if _nm == null:
		print("HOST REFUSED: no NetworkManager autoload")
		quit(1)
		return
	_cap = int(_nm.MAX_PLAYERS)
	if not _nm.start_server(_port):
		print("HOST REFUSED: NetworkManager.start_server(%d) returned false" % _port)
		quit(1)
		return
	_root_hash.resize(32)
	_root_hash.fill(7)
	_nm.peer_connected.connect(_on_peer_joined)
	_nm.peer_disconnected.connect(_on_peer_left)
	var started_ms: int = Time.get_ticks_msec()
	var cpu_start: int = _proc_cpu_ms()
	_snapshot_proc()
	print("HOST READY pid=%d port=%d cap=%d expected=%d" % [
		OS.get_process_id(), _port, _cap, _expected])

	var deadline_ms: int = started_ms + int(_hold_sec) * 1000
	var next_tick_us: int = Time.get_ticks_usec() + TICK_USEC
	var quiet_since_ms: int = -1
	while Time.get_ticks_msec() < deadline_ms:
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		if now_us >= next_tick_us:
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
		# Stop early once every expected peer has joined and the session has
		# been empty for a quiet window (churn gaps are far shorter than this).
		if _joins >= _expected and live == 0 and _joins > 0:
			if quiet_since_ms < 0:
				quiet_since_ms = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - quiet_since_ms >= QUIET_EXIT_MS:
				break
		else:
			quiet_since_ms = -1
		# Nobody ever came: stop at the join wait instead of burning the hold.
		if _joins == 0 and Time.get_ticks_msec() - started_ms >= JOIN_WAIT_MS:
			break
		OS.delay_msec(1)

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
	var per_tick_peak: int = snap_peak * _peak_peers
	print("HOST RESULT pid=%d port=%d cap=%d expected=%d peak_peers=%d joins=%d leaves=%d ticks=%d tick_us=%d tick_p50_us=%d tick_p99_us=%d tick_max_us=%d tick_over_budget=%d snap_bytes=%d snap_bytes_peak=%d bytes_per_tick_peak=%d bytes_per_tick_max=%d bytes_sent=%d rss_kb=%d rss_peak_kb=%d cpu_ms=%d wall_ms=%d" % [
		OS.get_process_id(), _port, _cap, _expected, _peak_peers, _joins, _leaves,
		_tick_us.size(), _tick_us.size(), p50, p99, worst, over, snap_peak,
		snap_peak, per_tick_peak, _snap_bytes_per_tick_max, _bytes_sent, _rss_kb,
		_rss_peak_kb, _cpu_ms_end, wall_ms])
	_nm.stop_server()
	quit(0)


func _live_peers() -> int:
	return _nm.connected_peers.size() if _nm != null else 0


func _on_peer_joined(_id: int) -> void:
	_joins += 1
	_last_join_ms = Time.get_ticks_msec()


func _on_peer_left(_id: int) -> void:
	_leaves += 1


## One host tick: build the state snapshot from the live peers and hand it to
## every connected peer through the real per-peer send door. The timer only
## covers the tick work itself (build + serialize + queue), not the 50 ms wait.
func _run_tick() -> void:
	var ids: Array = _nm.connected_peers.keys()
	if ids.is_empty():
		return
	ids.sort()
	var t0: int = Time.get_ticks_usec()
	_tick += 1
	var payload: Dictionary = _build_payload(ids)
	for raw in ids:
		_nm.send_to_peer(int(raw), payload)
	var cost: int = Time.get_ticks_usec() - t0
	_tick_us.append(cost)
	var peers: int = ids.size()
	var snap: int = _payload_bytes(peers)
	_snap_bytes = snap
	_bytes_sent += snap * peers
	var per_tick: int = snap * peers
	_snap_bytes_last = per_tick
	if per_tick > _snap_bytes_per_tick_max:
		_snap_bytes_per_tick_max = per_tick


func _build_payload(ids: Array) -> Dictionary:
	var rows: Array = []
	var t: int = _tick
	rows.append({"op": "set", "path": "world/host",
		"state": {"p": [10.0, 0.0, 40.0], "y": 0.0, "hp": 100, "tick": t}})
	for i in range(ids.size()):
		var x: float = 10.0 + float(i % 50)
		rows.append({"op": "set", "path": "agent/peer_%d" % i,
			"state": {"p": [x, 0.0, 40.0], "y": 0.0, "hp": 100, "tick": t}})
	return {"tick": t, "root_hash": _root_hash, "diff": rows, "lod_level": 0}


## The exact byte size `NetworkManager._serialize_payload` produces for one
## snapshot at `live` peers (cached per peer count: the row shape depends only
## on the count, so the measurement is not charged to every tick).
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


func _pct(values: Array, fraction: float) -> int:
	if values.is_empty():
		return -1
	var index: int = int(round(float(values.size() - 1) * fraction))
	index = clampi(index, 0, values.size() - 1)
	return int(values[index])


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
