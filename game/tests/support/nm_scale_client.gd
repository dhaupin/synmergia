## nm_scale_client.gd -- ONE guest process holding K real ENet clients of the
## NetworkManager scale harness. Each peer is its own ENetMultiplayerPeer
## socket to --host (default 127.0.0.1; set a non-loopback address for a real
## network link); several peers share this process so a 100-slot server can be
## loaded from a handful of OS processes on a small host.
##
## Scale round 4 item 4 (T145-SYN-4BFK9): every connected peer's ENet link is
## sampled for its own round-trip time (ENetPacketPeer.PEER_ROUND_TRIP_TIME
## after ping(), in ms) and packet loss statistic, so the real-network harness
## can report RTT beside join pacing over a non-loopback link.
##
## Each peer connects, drains every packet the server sends (counting bytes and
## packets), and -- with CHURN=1 -- repeatedly drops and rejoins while the
## session runs. A JOIN is complete when the peer is connected AND has heard
## its first state packet from the server: that proves the server admitted it,
## so a server-side join queue counts in the measured join latency. It records
## join latency (p50/p99/max), joins, leaves, failed connections, bytes
## received, RSS and guest CPU ms (round 4: cpu_ms from /proc/self/stat over
## the run window, so the bytes/tick win can be read beside guest cost).
##
## Scale round 5 (T146-SYN-EZ9TX): a churn leave closes GRACEFULLY. The slot
## calls ENetPacketPeer.peer_disconnect() and stays in state "closing", polling
## the peer until ENet's DISCONNECT command is acknowledged (connection status
## DISCONNECTED) or CLOSE_TIMEOUT_MS passes, so the server frees the seat in
## milliseconds instead of waiting for a lost disconnect datagram / peer
## timeout. A join refused before admission retries after 20 ms instead of
## waiting the full churn gap. CLIENT RESULT also carries close_p50_ms,
## close_p99_ms, close_max_ms and close_timeouts.
##
## With --overcap=1 it is the one peer past the cap: it meets the bounded join
## queue. At a stationary full session it stays connected with no state until
## the queue timeout refusal (the server sends the named RPC and disconnects
## after 0.2 s); under churn it is promoted into a freed seat (proved only by
## a world-state packet) and retries. Admission is never inferred from connect
## time, and tiny SceneMultiplayer control frames (6-byte peer info, 53-byte
## peer auth) do not count as state.
##
## Run it through `sh scripts/nm_scale_harness.sh`. Alone:
##   godot --headless --path game --script res://tests/support/nm_scale_client.gd \
##     -- --port=18320 --host=127.0.0.1 --index=0 --peers=8 --seconds=12 --churn=1
##
## Scale round 6 (T147-SYN-FJ4ZX): one guest process can hold peers for
## several shard ports in one process with
##   --targets=PORT:COUNT,PORT:COUNT
## (for example --targets=18401:100,18402:100 forms 200 peers split 100/100).
## --port/--peers stays the single-target form and its output fields are
## unchanged (CLIENT RESULT appends target_ports=<n>). Run this script from
## the minimal project game/tests/support/scale_guest (absolute --script path)
## to skip the game autoloads: guest RSS is ~134 MB instead of ~286 MB.
##
## Prints one `CLIENT RESULT ...` line (including host=, rtt_p50_ms=,
## rtt_p99_ms=, rtt_max_ms=, rtt_samples=, enet_loss_pct_max=).
##
## Memory model: a long churn soak collects hundreds of thousands of joins,
## connects and closes. The three latency distributions are fixed-size 1 ms
## histograms (0..60000 ms, overflow clamped) so their memory never grows with
## churn; the exact max is tracked separately. RTT samples stay in a bounded
## array of 40,000 entries (filled in the first seconds, then flat).
extends SceneTree

const JOIN_TIMEOUT_MS: int = 10000
const POLL_DELAY_MS: int = 1
## Graceful churn close: poll the peer until ENet completes DISCONNECT, at
## most this long before forcing close (the server join queue timeout is
## 2000 ms, so a slow close still frees the seat well inside it).
const CLOSE_TIMEOUT_MS: int = 1000
## A join refused before admission (queue timeout / queue full) retries soon
## instead of waiting the full churn gap.
const RETRY_AFTER_REFUSAL_MS: int = 20
## A world-state chunk packet is at least this big (the smallest scoped delta
## payload + RPC framing is > 300 bytes; a refusal RPC for "server full (N
## players)" is < 100 bytes). SceneMultiplayer control frames (6-byte peer
## info, ~53-byte peer auth) are far below it and are not state.
const STATE_PKT_MIN: int = 128

var _port: int = 18320
var _host: String = "127.0.0.1"
var _peers_count: int = 8
var _seconds: float = 12.0
var _churn: bool = true
var _overcap: bool = false
## Kept as text so the over-cap run prints index=overcap (not an int 0).
var _index_text: String = "0"
## Optional pacing of the FIRST connection of each peer in this process (ms
## between consecutive first attempts). Real clients arrive independently; a
## test harness that opens 25 sockets in one millisecond creates an artificial
## connect burst.
var _stagger_ms: int = 0
## If set, wait until this file exists before opening any socket (the runner
## touches it when the host reports HOST FULL, so the over-cap control runs
## at the cap before any churn seat has freed).
var _wait_file: String = ""

## Fixed-memory millisecond histogram for join/connect/close latency.
class MsHistogram:
	extends RefCounted

	const MAX_MS: int = 60000
	var bins: PackedInt32Array = PackedInt32Array()
	var count: int = 0
	var max_ms: int = 0
	var max_bin: int = 0

	func _init() -> void:
		bins.resize(MAX_MS + 1)
		bins.fill(0)

	func add(ms: int) -> void:
		var v: int = clampi(ms, 0, MAX_MS)
		bins[v] = bins[v] + 1
		count += 1
		if ms > max_ms:
			max_ms = ms
		if v > max_bin:
			max_bin = v

	## Same nearest-rank quantile index the previous sorted-array helper used.
	func percentile(fraction: float) -> int:
		if count <= 0:
			return -1
		var rank: int = int(round(float(count - 1) * fraction))
		rank = clampi(rank, 0, count - 1)
		var acc: int = 0
		for i in range(max_bin + 1):
			acc += bins[i]
			if acc > rank:
				return i
		return max_bin


var _slots: Array = []
var _joins: int = 0
var _leaves: int = 0
var _failures: int = 0
var _packets: int = 0
var _bytes: int = 0
var _join_latency_hist: MsHistogram = MsHistogram.new()
## ENet connect only (before the first state packet proves admission).
var _connect_latency_hist: MsHistogram = MsHistogram.new()
var _overcap_connected: bool = false
var _overcap_refused: bool = false
## How many over-cap attempts the server admitted into a freed churn seat
## (each was dropped again at once so the peer could retry at the cap).
var _overcap_admitted_attempts: int = 0
## Longest time an over-cap attempt spent connected before it was admitted
## (state heard) or refused (server disconnect with no state): the join queue
## wait, about join_queue_timeout_ms (+0.2 s disconnect grace) on a timeout.
var _overcap_wait_ms_max: int = 0
## ENet RTT samples (ms) and worst packet-loss statistic across all peers.
var _rtt_samples: Array = []
var _rtt_max_samples: int = 40000
var _rtt_next_ms: int = 0
var _enet_loss_pct_max: float = 0.0
## Graceful close telemetry: observed close durations and forced closes.
var _close_latency_hist: MsHistogram = MsHistogram.new()
var _close_timeouts: int = 0
## Multi-target slots (T147-SYN-FJ4ZX): one entry {port, count} per target
## port; single-target runs have one entry built from --port/--peers.
var _targets: Array = []
var _target_ports: int = 1
## Round 7 (T148-SYN-12RGA): periodic memory/state samples for soak drift.
var _mem_every_ms: int = 5000
var _next_mem_ms: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_port = int(args.get("port", "18320"))
	_host = str(args.get("host", "127.0.0.1")).strip_edges()
	if _host == "":
		_host = "127.0.0.1"
	_index_text = str(args.get("index", "0"))
	var index_num: int = int(_index_text) if _index_text.is_valid_int() else 0
	_peers_count = int(args.get("peers", "8"))
	var targets_raw: String = str(args.get("targets", "")).strip_edges()
	if targets_raw != "":
		if not _parse_targets(targets_raw):
			print("CLIENT REFUSED: bad --targets='%s' (want PORT:COUNT,PORT:COUNT)" % targets_raw)
			quit(1)
			return
	else:
		_targets.append({"port": _port, "count": _peers_count})
	_target_ports = _targets.size()
	_seconds = float(args.get("seconds", "12"))
	_churn = str(args.get("churn", "1")) == "1"
	_overcap = str(args.get("overcap", "0")) == "1"
	_stagger_ms = int(args.get("stagger_ms", "0"))
	_mem_every_ms = max(100, int(args.get("mem_every_ms", "5000")))
	_wait_file = str(args.get("wait_file", ""))
	if _wait_file != "":
		var wait_until: int = Time.get_ticks_msec() + 20000
		while not FileAccess.file_exists(_wait_file) and Time.get_ticks_msec() < wait_until:
			await process_frame
			OS.delay_msec(2)
	var cpu_start_ms: int = _proc_cpu_ms()
	var run_ms: int = int(_seconds * 1000.0)
	var run_start_ms: int = Time.get_ticks_msec()
	var end_ms: int = run_start_ms + run_ms
	var slot_i: int = 0
	for target in _targets:
		var target_port: int = int(target.get("port", _port))
		var target_count: int = int(target.get("count", 0))
		for _j in range(target_count):
			var global_i: int = index_num * _peers_count + slot_i
			_slots.append({
				"peer": null,
				"port": target_port,
				"state": "gap",
				"admitted": false,
				"state_since_ms": Time.get_ticks_msec(),
				"connect_start_ms": 0,
				"connected_at_ms": 0,
				"dwell_ms": 4500 + (global_i * 137) % 1500,
				"gap_ms": 100 if _overcap else 250 + (global_i * 53) % 250,
			})
			slot_i += 1
	# First connection: immediate unless paced by --stagger_ms.
	var open_ms: int = Time.get_ticks_msec()
	for i in range(_slots.size()):
		if _stagger_ms <= 0:
			_open_slot(_slots[i], open_ms)
		else:
			# A gap slot opens when now - state_since >= gap_ms; push its
			# state_since back so the first attempt lands at open_ms + i*stagger.
			var gap: int = int(_slots[i].get("gap_ms", 250))
			_slots[i]["state_since_ms"] = open_ms - gap + i * _stagger_ms
	_next_mem_ms = Time.get_ticks_msec() + _mem_every_ms
	_sample_mem(run_start_ms)

	var connected_once: int = 0
	while Time.get_ticks_msec() < end_ms:
		await process_frame
		var now: int = Time.get_ticks_msec()
		for i in range(_slots.size()):
			var slot: Dictionary = _slots[i]
			var peer: ENetMultiplayerPeer = slot.get("peer")
			var heard: bool = false
			if peer != null:
				peer.poll()
				while peer.get_available_packet_count() > 0:
					var pkt: PackedByteArray = peer.get_packet()
					_packets += 1
					_bytes += pkt.size()
					# Tiny SceneMultiplayer control frames are not world state.
					if pkt.size() >= STATE_PKT_MIN:
						heard = true
			var state: String = str(slot.get("state", "gap"))
			if state == "connect" and peer != null:
				var status: int = peer.get_connection_status()
				if status == MultiplayerPeer.CONNECTION_CONNECTED:
					slot["state"] = "connected"
					slot["admitted"] = false
					slot["connected_at_ms"] = now
					_connect_latency_hist.add(now - int(slot.get("connect_start_ms", now)))
					var first_ref: ENetPacketPeer = peer.get_peer(1)
					if first_ref != null:
						first_ref.ping()
					if _overcap:
						_overcap_connected = true
						slot["state_since_ms"] = now
				elif status == MultiplayerPeer.CONNECTION_DISCONNECTED \
						or now - int(slot.get("connect_start_ms", now)) >= JOIN_TIMEOUT_MS:
					if not _overcap:
						_failures += 1
					_close_slot(slot)
					slot["state"] = "gap"
					slot["state_since_ms"] = now
			elif state == "connected" and peer != null:
				var status2: int = peer.get_connection_status()
				if status2 != MultiplayerPeer.CONNECTION_CONNECTED:
					if _overcap:
						# Queued peer refused on the queue timeout (or a full queue):
						# the server sent its named refusal RPC and disconnected
						# before any state arrived. Admission is proved only below.
						if not bool(slot.get("admitted", false)):
							_overcap_refused = true
							var refused_wait: int = now - int(slot.get("connected_at_ms", now))
							if refused_wait > _overcap_wait_ms_max:
								_overcap_wait_ms_max = refused_wait
					elif not bool(slot.get("admitted", false)):
						# Connected at the socket but dropped before we heard state:
						# never admitted.
						_failures += 1
					_leave_slot(slot, now)
					if str(slot.get("state", "")) == "gap":
						# Retry the refused join soon instead of waiting the gap.
						slot["state_since_ms"] = now - int(slot.get("gap_ms", 250)) + RETRY_AFTER_REFUSAL_MS
					continue
				if _overcap:
					# The over-cap guest meets the bounded join queue. A state-sized
					# packet proves it was promoted into a freed seat; with no state
					# it is queued and waits for that seat or the timeout refusal.
					if bool(slot.get("admitted", false)):
						continue
					if heard:
						_overcap_admitted_attempts += 1
						var admit_wait: int = now - int(slot.get("connected_at_ms", now))
						if admit_wait > _overcap_wait_ms_max:
							_overcap_wait_ms_max = admit_wait
						slot["admitted"] = true
						_leave_slot(slot, now)
						continue
					if now - int(slot.get("connected_at_ms", now)) >= JOIN_TIMEOUT_MS:
						_close_slot(slot)
						slot["state"] = "gap"
						slot["state_since_ms"] = now
					continue
				if not bool(slot.get("admitted", false)) and heard:
					# First state packet: the server admitted this peer.
					slot["admitted"] = true
					slot["state_since_ms"] = now
					_joins += 1
					connected_once += 1
					_join_latency_hist.add(now - int(slot.get("connect_start_ms", now)))
				if not bool(slot.get("admitted", false)):
					continue
				var stayed: int = now - int(slot.get("state_since_ms", now))
				if _churn and stayed >= int(slot.get("dwell_ms", 4500)):
					_leave_slot(slot, now)
			elif state == "closing":
				if peer == null:
					slot["state"] = "gap"
					slot["state_since_ms"] = now
				else:
					var status_c: int = peer.get_connection_status()
					if status_c == MultiplayerPeer.CONNECTION_DISCONNECTED:
						_finish_close_slot(slot, now, false)
					elif now - int(slot.get("close_start_ms", now)) >= CLOSE_TIMEOUT_MS:
						_finish_close_slot(slot, now, true)
			elif state == "gap":
				if now - int(slot.get("state_since_ms", now)) >= int(slot.get("gap_ms", 250)):
					_open_slot(slot, now)
		# ENet link RTT and loss samples for every connected peer (5 Hz).
		if now >= _rtt_next_ms:
			_rtt_next_ms = now + 200
			for i in range(_slots.size()):
				var rslot: Dictionary = _slots[i]
				var rpeer: ENetMultiplayerPeer = rslot.get("peer")
				if rpeer == null or str(rslot.get("state", "")) != "connected":
					continue
				if rpeer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
					continue
				var ep: ENetPacketPeer = rpeer.get_peer(1)
				if ep == null:
					continue
				ep.ping()
				var rtt: float = float(ep.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
				if rtt > 0.0 and _rtt_samples.size() < _rtt_max_samples:
					_rtt_samples.append(rtt)
				var loss: float = float(ep.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS))
				if loss > _enet_loss_pct_max:
					_enet_loss_pct_max = loss
		if Time.get_ticks_msec() >= _next_mem_ms:
			_sample_mem(run_start_ms)
			_next_mem_ms = Time.get_ticks_msec() + _mem_every_ms
		OS.delay_msec(POLL_DELAY_MS)

	_sample_mem(run_start_ms)
	# End of the run: close everything still connected.
	for i in range(_slots.size()):
		var slot: Dictionary = _slots[i]
		if slot.get("peer") != null:
			_close_slot(slot)
			if str(slot.get("state", "")) == "connected":
				_leaves += 1
			slot["state"] = "closed"
	_rtt_samples.sort()
	var cl_p50: int = _close_latency_hist.percentile(0.50)
	var cl_p99: int = _close_latency_hist.percentile(0.99)
	var cl_worst: int = _close_latency_hist.max_ms \
		if _close_latency_hist.count > 0 else -1
	var r_p50: float = _pct_float(_rtt_samples, 0.50)
	var r_p99: float = _pct_float(_rtt_samples, 0.99)
	var r_worst: float = float(_rtt_samples[_rtt_samples.size() - 1]) \
		if not _rtt_samples.is_empty() else -1.0
	var r_count: int = _rtt_samples.size()
	var p50: int = _join_latency_hist.percentile(0.50)
	var p99: int = _join_latency_hist.percentile(0.99)
	var worst: int = _join_latency_hist.max_ms \
		if _join_latency_hist.count > 0 else -1
	var c_p50: int = _connect_latency_hist.percentile(0.50)
	var c_p99: int = _connect_latency_hist.percentile(0.99)
	var c_worst: int = _connect_latency_hist.max_ms \
		if _connect_latency_hist.count > 0 else -1
	var rss: int = _proc_rss_kb()
	var cpu_end_ms: int = _proc_cpu_ms()
	var cpu_ms: int = -1
	if cpu_start_ms >= 0 and cpu_end_ms >= 0:
		cpu_ms = max(0, cpu_end_ms - cpu_start_ms)
	var line := "CLIENT RESULT index=%s host=%s pid=%d peers=%d joins=%d leaves=%d failures=%d join_p50_ms=%d join_p99_ms=%d join_max_ms=%d connect_p50_ms=%d connect_p99_ms=%d connect_max_ms=%d rtt_p50_ms=%.3f rtt_p99_ms=%.3f rtt_max_ms=%.3f rtt_samples=%d enet_loss_pct_max=%.2f packets=%d bytes=%d overcap=%d overcap_connected=%d overcap_refused=%d overcap_admitted_attempts=%d overcap_wait_ms_max=%d close_p50_ms=%d close_p99_ms=%d close_max_ms=%d close_timeouts=%d rss_kb=%d cpu_ms=%d target_ports=%d" % [
		_index_text, _host, OS.get_process_id(), _peers_count, _joins, _leaves, _failures,
		p50, p99, worst, c_p50, c_p99, c_worst, r_p50, r_p99, r_worst, r_count,
		_enet_loss_pct_max, _packets, _bytes, int(_overcap), int(_overcap_connected),
		int(_overcap_refused), _overcap_admitted_attempts, _overcap_wait_ms_max,
		cl_p50, cl_p99, cl_worst, _close_timeouts, rss, cpu_ms, _target_ports]
	print(line)
	quit(0)


func _parse_targets(raw: String) -> bool:
	_targets.clear()
	var total: int = 0
	for part in raw.split(",", false):
		var fields: PackedStringArray = part.split(":", false)
		if fields.size() != 2:
			return false
		var ptext: String = fields[0].strip_edges()
		var ctext: String = fields[1].strip_edges()
		if not ptext.is_valid_int() or not ctext.is_valid_int():
			return false
		var port: int = int(ptext)
		var count: int = int(ctext)
		if port < 1 or port > 65535 or count < 1:
			return false
		_targets.append({"port": port, "count": count})
		total += count
	if _targets.is_empty() or total < 1:
		return false
	_peers_count = total
	return true


func _open_slot(slot: Dictionary, now: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client(_host, int(slot.get("port", _port)))
	if err != OK:
		_failures += 1
		slot["state"] = "gap"
		slot["state_since_ms"] = now
		return
	slot["peer"] = peer
	slot["state"] = "connect"
	slot["state_since_ms"] = now
	slot["connect_start_ms"] = now


func _close_slot(slot: Dictionary) -> void:
	var peer: ENetMultiplayerPeer = slot.get("peer")
	if peer != null:
		peer.close()
	slot["peer"] = null


## Start a graceful churn leave: ask ENet to disconnect and keep the peer in
## state "closing" (still polled each frame) until DISCONNECT is acknowledged
## or CLOSE_TIMEOUT_MS passes. This lets ENet retransmit a lost DISCONNECT
## command so the server frees the seat at once instead of holding it until a
## peer timeout while queued joins run out their 2 s queue timeout.
func _leave_slot(slot: Dictionary, now: int) -> void:
	_leaves += 1
	var peer: ENetMultiplayerPeer = slot.get("peer")
	if peer == null:
		slot["state"] = "gap"
		slot["state_since_ms"] = now
		return
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		var ep: ENetPacketPeer = peer.get_peer(1)
		if ep != null:
			ep.peer_disconnect()
			slot["state"] = "closing"
			slot["close_start_ms"] = now
			slot["state_since_ms"] = now
			return
	_close_slot(slot)
	slot["state"] = "gap"
	slot["state_since_ms"] = now


func _finish_close_slot(slot: Dictionary, now: int, timed_out: bool) -> void:
	var start_ms: int = int(slot.get("close_start_ms", now))
	_close_latency_hist.add(max(0, now - start_ms))
	if timed_out:
		_close_timeouts += 1
	_close_slot(slot)
	slot["state"] = "gap"
	slot["state_since_ms"] = now


## One soak sample: guest RSS and churn counters at t ms since run start.
func _sample_mem(run_start_ms: int) -> void:
	var connected: int = 0
	for slot in _slots:
		if str(slot.get("state", "")) == "connected" and bool(slot.get("admitted", false)):
			connected += 1
	var rel_ms: int = Time.get_ticks_msec() - run_start_ms
	print("CLIENT MEM t=%d rss_kb=%d joins=%d leaves=%d failures=%d connected=%d" % [
		rel_ms, _proc_rss_kb(), _joins, _leaves, _failures, connected])


func _pct_float(values: Array, fraction: float) -> float:
	if values.is_empty():
		return -1.0
	var index: int = int(round(float(values.size() - 1) * fraction))
	index = clampi(index, 0, values.size() - 1)
	return float(values[index])


## Guest CPU ms over the run window: /proc/self/stat utime + stime (fields 14
## and 15, USER_HZ=100 => ticks * 10 ms). -1 when /proc is unavailable.
func _proc_cpu_ms() -> int:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return -1
	var line: String = f.get_line()
	var close_paren: int = line.rfind(")")
	if close_paren < 0:
		return -1
	var rest: PackedStringArray = line.substr(close_paren + 2).split(" ", false)
	if rest.size() < 13:
		return -1
	var ticks: int = int(rest[11]) + int(rest[12])
	return ticks * 10


func _proc_rss_kb() -> int:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return -1
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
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
