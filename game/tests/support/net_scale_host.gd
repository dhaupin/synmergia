## net_scale_host.gd -- the HOST half of the N-client scale harness.
##
## One real NetSession hosts up to its own MAX_CLIENTS cap. Every guest is a
## separate Godot process (net_scale_client.gd) that shares only this ENet
## socket. The host seats a body for each joined peer, publishes their state at
## TICK_HZ, and judges every movement claim and intent through the normal
## NetSession door. An over-cap guest is accepted at the socket and refused BY
## NAME at its hello ("session full (7 clients)"); the runner reads
## `refusals_sent` and `last_refusal` to prove that refusal happened.
##
## Run it through `sh scripts/net_scale_harness.sh`. Alone:
##
##   godot --headless --path game --script res://tests/support/net_scale_host.gd \
##     -- --port=18260 --secret=lion --clients=7 --hold=40
##
## Prints:
##   HOST READY pid, port, cap, expected
##   HOST FULL peers=<n>                 (once, when the session reaches cap)
##   HOST RESULT pid, peak_peers, joined_seen, refusals_sent, last_refusal,
##               ticks, rss_kb, rss_peak_kb
##   HOST REFUSED: <named reason>        and exit 1
extends SceneTree

const NetSessionScript = preload("res://core/net/net_session.gd")

## Where every body starts. Small steps from here stay inside the movement cap.
const START := Vector3(10.0, 0.0, 40.0)
const JOIN_WAIT_MS: int = 15000
const LEAVE_GRACE_MS: int = 400

var _host
var _seats: Dictionary = {}
var _joined_seen: Dictionary = {}
var _expected: int = 7
var _peak_peers: int = 0
var _full_printed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	var port: int = int(args.get("port", "18260"))
	var secret: String = str(args.get("secret", "lion"))
	_expected = int(args.get("clients", str(NetSessionScript.MAX_CLIENTS)))
	var hold_sec: float = float(args.get("hold", "40"))

	_host = NetSessionScript.new()
	_host.agent_id = "host"
	var started: Dictionary = _host.host(port, secret)
	if not bool(started.get("ok", false)):
		print("HOST REFUSED: %s" % str(started.get("reason", "host refused without a reason")))
		quit(1)
		return
	_host.peer_joined.connect(_on_peer_joined)
	_host.peer_left.connect(_on_peer_left)
	print("HOST READY pid=%d port=%d cap=%d expected=%d" % [
		OS.get_process_id(), port, NetSessionScript.MAX_CLIENTS, _expected])

	var ready_ms: int = Time.get_ticks_msec()
	var deadline_ms: int = ready_ms + int(hold_sec * 1000.0)
	var left_at_ms: int = -1
	var last_usec: int = Time.get_ticks_usec()
	while Time.get_ticks_msec() < deadline_ms:
		var now_usec: int = Time.get_ticks_usec()
		var delta: float = float(now_usec - last_usec) / 1000000.0
		last_usec = now_usec
		var peers: Array = _host.peer_ids()
		_peak_peers = maxi(_peak_peers, peers.size())
		if not _full_printed and peers.size() >= NetSessionScript.MAX_CLIENTS:
			_full_printed = true
			print("HOST FULL peers=%d" % peers.size())
		# Everybody expected has joined and everybody has gone: stop serving.
		if _joined_seen.size() >= _expected and peers.is_empty():
			if left_at_ms < 0:
				left_at_ms = Time.get_ticks_msec()
			if Time.get_ticks_msec() - left_at_ms >= LEAVE_GRACE_MS:
				break
		# Nobody came: stop at the join wait instead of burning the whole hold.
		if _joined_seen.is_empty() and Time.get_ticks_msec() - ready_ms >= JOIN_WAIT_MS:
			break
		_publish()
		_host.poll(delta)
		OS.delay_msec(2)

	var rss: Dictionary = _proc_rss_kb()
	var result := "HOST RESULT pid=%d port=%d cap=%d expected=%d peak_peers=%d joined_seen=%d refusals_sent=%d ticks=%d rss_kb=%d rss_peak_kb=%d last_refusal=\"%s\"" % [
		OS.get_process_id(), port, NetSessionScript.MAX_CLIENTS, _expected, _peak_peers,
		_joined_seen.size(), int(_host.refusals_sent), int(_host.status().get("tick", 0)),
		int(rss.get("rss_kb", -1)), int(rss.get("rss_peak_kb", -1)), str(_host.last_error)]
	print(result)
	_host.close("harness done")
	quit(0)


func _on_peer_joined(peer_id: int) -> void:
	var agent: String = str(_host.peer_agent(peer_id))
	var body := Node3D.new()
	body.name = "Seat_%d" % peer_id
	root.add_child(body)
	body.position = START
	_seats[peer_id] = {"body": body, "agent": agent}
	_joined_seen[peer_id] = true
	var bound: Dictionary = _host.bind_seat_body(peer_id, body)
	if not bool(bound.get("ok", false)):
		print("HOST SEAT FAILED peer=%d reason=%s" % [peer_id, str(bound.get("reason", ""))])


func _on_peer_left(peer_id: int) -> void:
	var seat: Variant = _seats.get(peer_id, null)
	if seat is Dictionary:
		var body: Variant = (seat as Dictionary).get("body")
		if body != null and is_instance_valid(body):
			body.queue_free()
		_seats.erase(peer_id)


## Publish the host body plus one row per seated peer. submit_move writes the
## accepted position into the host's `_agents`, so read it back rather than
## overwriting a peer's movement with the start pose.
func _publish() -> void:
	var agents: Dictionary = {"host": {"p": START, "y": 0.0}}
	var held: Dictionary = _host.agents()
	for raw_id in _seats.keys():
		var seat: Dictionary = _seats[raw_id]
		var agent: String = str(seat.get("agent", ""))
		if agent == "":
			continue
		var at: Vector3 = _host.agent_position(agent) if held.has(agent) else START
		agents[agent] = {"p": at, "y": 0.0}
	_host.publish_agents(agents)


func _proc_rss_kb() -> Dictionary:
	var out := {"rss_kb": -1, "rss_peak_kb": -1}
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return out
	# Line by line: procfs reports size 0, so get_as_text() reads nothing.
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
			out["rss_kb"] = _first_int(line)
		elif line.begins_with("VmHWM:"):
			out["rss_peak_kb"] = _first_int(line)
	return out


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
