## nm_scale_client.gd -- ONE guest process holding K real ENet clients of the
## NetworkManager scale harness. Each peer is its own ENetMultiplayerPeer
## socket on 127.0.0.1; several peers share this process so a 100-slot server
## can be loaded from a handful of OS processes on a small host.
##
## Each peer connects, drains every packet the server sends (counting bytes and
## packets), and -- with CHURN=1 -- repeatedly drops and rejoins while the
## session runs. It records join latency (p50/p99/max), joins, leaves, failed
## connections, bytes received, and RSS.
##
## With --overcap=1 it is the one peer past the cap: it must connect at the
## socket and be disconnected by the server's named refusal, never admitted.
##
## Run it through `sh scripts/nm_scale_harness.sh`. Alone:
##   godot --headless --path game --script res://tests/support/nm_scale_client.gd \
##     -- --port=18320 --index=0 --peers=8 --seconds=12 --churn=1
##
## Prints one `CLIENT RESULT ...` line.
extends SceneTree

const JOIN_TIMEOUT_MS: int = 10000
const POLL_DELAY_MS: int = 1

var _port: int = 18320
var _peers_count: int = 8
var _seconds: float = 12.0
var _churn: bool = true
var _overcap: bool = false
## Kept as text so the over-cap run prints index=overcap (not an int 0).
var _index_text: String = "0"

var _slots: Array = []
var _joins: int = 0
var _leaves: int = 0
var _failures: int = 0
var _packets: int = 0
var _bytes: int = 0
var _join_latencies: Array = []
var _overcap_connected: bool = false
var _overcap_refused: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	_port = int(args.get("port", "18320"))
	_index_text = str(args.get("index", "0"))
	var index_num: int = int(_index_text) if _index_text.is_valid_int() else 0
	_peers_count = int(args.get("peers", "8"))
	_seconds = float(args.get("seconds", "12"))
	_churn = str(args.get("churn", "1")) == "1"
	_overcap = str(args.get("overcap", "0")) == "1"
	var run_ms: int = int(_seconds * 1000.0)
	var end_ms: int = Time.get_ticks_msec() + run_ms
	for i in range(_peers_count):
		var global_i: int = index_num * _peers_count + i
		_slots.append({
			"peer": null,
			"state": "gap",
			"state_since_ms": Time.get_ticks_msec(),
			"connect_start_ms": 0,
			"dwell_ms": 4500 + (global_i * 137) % 1500,
			"gap_ms": 250 + (global_i * 53) % 250,
		})
	# Every slot opens its first connection at once.
	var open_ms: int = Time.get_ticks_msec()
	for i in range(_slots.size()):
		_open_slot(_slots[i], open_ms)

	var connected_once: int = 0
	var overcap_start_ms: int = 0
	while Time.get_ticks_msec() < end_ms:
		await process_frame
		var now: int = Time.get_ticks_msec()
		for i in range(_slots.size()):
			var slot: Dictionary = _slots[i]
			var peer: ENetMultiplayerPeer = slot.get("peer")
			if peer != null:
				peer.poll()
				while peer.get_available_packet_count() > 0:
					var pkt: PackedByteArray = peer.get_packet()
					_packets += 1
					_bytes += pkt.size()
			var state: String = str(slot.get("state", "gap"))
			if state == "connect" and peer != null:
				var status: int = peer.get_connection_status()
				if status == MultiplayerPeer.CONNECTION_CONNECTED:
					slot["state"] = "connected"
					slot["state_since_ms"] = now
					_joins += 1
					connected_once += 1
					_join_latencies.append(now - int(slot.get("connect_start_ms", now)))
					if _overcap:
						_overcap_connected = true
						overcap_start_ms = now
				elif status == MultiplayerPeer.CONNECTION_DISCONNECTED \
						or now - int(slot.get("connect_start_ms", now)) >= JOIN_TIMEOUT_MS:
					_failures += 1
					_close_slot(slot)
					slot["state"] = "gap"
					slot["state_since_ms"] = now
			elif state == "connected" and peer != null:
				var status2: int = peer.get_connection_status()
				if status2 != MultiplayerPeer.CONNECTION_CONNECTED:
					# The server dropped us (an over-cap refusal does this).
					if _overcap and _overcap_connected:
						_overcap_refused = true
					_leave_slot(slot, now)
					continue
				var stayed: int = now - int(slot.get("state_since_ms", now))
				if _overcap:
					if stayed >= 2500:
						# Still connected after 2.5 s past the cap: not refused.
						_leave_slot(slot, now)
					continue
				if _churn and stayed >= int(slot.get("dwell_ms", 4500)):
					_leave_slot(slot, now)
			elif state == "gap":
				if now - int(slot.get("state_since_ms", now)) >= int(slot.get("gap_ms", 250)):
					_open_slot(slot, now)
		OS.delay_msec(POLL_DELAY_MS)

	# End of the run: close everything still connected.
	for i in range(_slots.size()):
		var slot: Dictionary = _slots[i]
		if slot.get("peer") != null:
			_close_slot(slot)
			if str(slot.get("state", "")) == "connected":
				_leaves += 1
			slot["state"] = "closed"
	_join_latencies.sort()
	var p50: int = _pct(_join_latencies, 0.50)
	var p99: int = _pct(_join_latencies, 0.99)
	var worst: int = int(_join_latencies[_join_latencies.size() - 1]) \
		if not _join_latencies.is_empty() else -1
	var rss: int = _proc_rss_kb()
	var line := "CLIENT RESULT index=%s pid=%d peers=%d joins=%d leaves=%d failures=%d join_p50_ms=%d join_p99_ms=%d join_max_ms=%d packets=%d bytes=%d overcap=%d overcap_connected=%d overcap_refused=%d rss_kb=%d" % [
		_index_text, OS.get_process_id(), _peers_count, _joins, _leaves, _failures,
		p50, p99, worst, _packets, _bytes, int(_overcap), int(_overcap_connected),
		int(_overcap_refused), rss]
	print(line)
	quit(0)


func _open_slot(slot: Dictionary, now: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	var err: int = peer.create_client("127.0.0.1", _port)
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


func _leave_slot(slot: Dictionary, now: int) -> void:
	_close_slot(slot)
	_leaves += 1
	slot["state"] = "gap"
	slot["state_since_ms"] = now


func _pct(values: Array, fraction: float) -> int:
	if values.is_empty():
		return -1
	var index: int = int(round(float(values.size() - 1) * fraction))
	index = clampi(index, 0, values.size() - 1)
	return int(values[index])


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
