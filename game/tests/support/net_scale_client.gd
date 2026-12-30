## net_scale_client.gd -- ONE real guest process of the N-client scale harness.
##
## Joins the host process on loopback, then drives a short loop: a small
## movement claim every MOVE_INTERVAL_MS and a damage intent every
## ACTION_INTERVAL_MS, both through the normal NetSession doors. It records
## what the client itself saw: handshake time, state snapshots, missed state
## ticks (tick gaps), movement refusals, intent latency (p50/p99/max), intent
## refusals and unacknowledged intents (dropped messages), and the close
## reason. A guest past the session cap records the named refusal and exits 0
## so the runner can read it.
##
## Run it through `sh scripts/net_scale_harness.sh`. Alone:
##
##   godot --headless --path game --script res://tests/support/net_scale_client.gd \
##     -- --port=18260 --secret=lion --agent=guest0 --seconds=12
##
## Prints one `CLIENT RESULT ...` line.
extends SceneTree

const NetSessionScript = preload("res://core/net/net_session.gd")

const START := Vector3(10.0, 0.0, 40.0)
## 0.15 m per 100 ms = 1.5 m/s, well inside the 25 m/s movement cap.
const MOVE_STEP_M: float = 0.15
const MOVE_INTERVAL_MS: int = 100
const ACTION_INTERVAL_MS: int = 400
const POLL_MS: int = 5
const HANDSHAKE_WAIT_MS: int = 20000
const STATE_WAIT_MS: int = 8000
const DRAIN_MS: int = 300

var _session
var _agent: String = "guest"

var _acks: Array = []
var _pending_ack_ms: int = -1
var _intents_sent: int = 0
var _intents_ok: int = 0
var _intents_refused: int = 0
var _moves_sent: int = 0
var _moves_refused: int = 0
var _snapshots: int = 0
var _missed_ticks: int = 0
var _max_tick_gap: int = 0
var _last_tick: int = -1
var _last_intent_error: String = ""
var _last_move_error: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	var port: int = int(args.get("port", "18260"))
	var secret: String = str(args.get("secret", "lion"))
	_agent = str(args.get("agent", "guest"))
	var seconds: float = float(args.get("seconds", "12"))

	_session = NetSessionScript.new()
	_session.agent_id = _agent
	_session.intent_acknowledged.connect(_on_intent_acknowledged)
	_session.intent_refused.connect(_on_intent_refused)
	_session.movement_refused.connect(_on_movement_refused)
	_session.agents_updated.connect(_on_agents_updated)

	var joined: Dictionary = _session.join("127.0.0.1", port, secret)
	if not bool(joined.get("ok", false)):
		print("CLIENT RESULT agent=%s pid=%d joined=0 refused=1 reason=\"%s\"" % [
			_agent, OS.get_process_id(), str(joined.get("reason", "join refused"))])
		quit(0)
		return

	var until: int = Time.get_ticks_msec() + HANDSHAKE_WAIT_MS
	while Time.get_ticks_msec() < until:
		_session.poll(0.0)
		if bool(_session.status().get("joined", false)) or str(_session.last_error) != "":
			break
		OS.delay_msec(POLL_MS)
	if str(_session.last_error) != "":
		print("CLIENT RESULT agent=%s pid=%d joined=0 refused=1 reason=\"%s\"" % [
			_agent, OS.get_process_id(), str(_session.last_error)])
		quit(0)
		return
	if not bool(_session.status().get("joined", false)):
		print("CLIENT RESULT agent=%s pid=%d joined=0 refused=0 reason=\"handshake timeout\"" % [
			_agent, OS.get_process_id()])
		quit(1)
		return
	var handshake_ms: int = int(_session.status().get("rtt_ms", -1))

	# Wait for the host's state to carry our body before claiming a step: the
	# host judges a first step from its own record of the body.
	until = Time.get_ticks_msec() + STATE_WAIT_MS
	while Time.get_ticks_msec() < until:
		_session.poll(0.0)
		if _session.agents().has(_agent):
			break
		OS.delay_msec(POLL_MS)
	var have_state: bool = _session.agents().has(_agent)

	var pos: Vector3 = START
	var deadline_ms: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	var next_move_ms: int = Time.get_ticks_msec()
	var next_action_ms: int = Time.get_ticks_msec() + 120
	while Time.get_ticks_msec() < deadline_ms:
		_session.poll(0.0)
		if str(_session.status().get("role", "")) == "offline":
			break
		var now: int = Time.get_ticks_msec()
		if now >= next_move_ms:
			pos.x += MOVE_STEP_M
			var moved: Dictionary = _session.send_move(pos, 0.0)
			if bool(moved.get("sent", false)):
				_moves_sent += 1
			next_move_ms = now + MOVE_INTERVAL_MS
		if now >= next_action_ms:
			var tick: int = int(_session.status().get("tick", 0))
			_pending_ack_ms = now
			var intent := {"kind": "damage", "actor": _agent, "target": "dummy",
				"damage": 5.0, "reach_m": 2.0, "tick": tick}
			var sent: Dictionary = _session.send_intent(intent)
			if bool(sent.get("sent", false)):
				_intents_sent += 1
			else:
				_intents_refused += 1
				_pending_ack_ms = -1
			next_action_ms = now + ACTION_INTERVAL_MS
		OS.delay_msec(POLL_MS)

	# Let the last verdicts land before reading the counters.
	var drain_until: int = Time.get_ticks_msec() + DRAIN_MS
	while Time.get_ticks_msec() < drain_until:
		_session.poll(0.0)
		OS.delay_msec(POLL_MS)

	var unacked: int = maxi(0, _intents_sent - _intents_ok - _intents_refused)
	_acks.sort()
	var p50: int = _percentile(_acks, 0.50)
	var p99: int = _percentile(_acks, 0.99)
	var ack_max: int = int(_acks[_acks.size() - 1]) if not _acks.is_empty() else -1
	var rss: Dictionary = _proc_rss_kb()
	var line := "CLIENT RESULT agent=%s pid=%d joined=1 refused=0 handshake_ms=%d state_ok=%d snapshots=%d missed_ticks=%d max_tick_gap=%d moves_sent=%d moves_refused=%d intents_sent=%d intents_ok=%d intents_refused=%d intents_unacked=%d ack_p50_ms=%d ack_p99_ms=%d ack_max_ms=%d rss_kb=%d last_intent_error=\"%s\" last_move_error=\"%s\"" % [
		_agent, OS.get_process_id(), handshake_ms, int(have_state), _snapshots, _missed_ticks,
		_max_tick_gap, _moves_sent, _moves_refused, _intents_sent, _intents_ok,
		_intents_refused, unacked, p50, p99, ack_max, int(rss.get("rss_kb", -1)),
		_last_intent_error, _last_move_error]
	print(line)
	_session.close("client done")
	quit(0)


func _on_intent_acknowledged(_tick: int) -> void:
	_intents_ok += 1
	if _pending_ack_ms >= 0:
		_acks.append(Time.get_ticks_msec() - _pending_ack_ms)
		_pending_ack_ms = -1


func _on_intent_refused(_peer_id: int, _code: String, reason: String) -> void:
	_intents_refused += 1
	_last_intent_error = reason
	_pending_ack_ms = -1


func _on_movement_refused(_peer_id: int, _code: String, reason: String) -> void:
	_moves_refused += 1
	_last_move_error = reason


func _on_agents_updated(_agents: Dictionary, tick: int) -> void:
	_snapshots += 1
	if _last_tick >= 0:
		var gap: int = tick - _last_tick
		if gap > _max_tick_gap:
			_max_tick_gap = gap
		if gap > 1:
			_missed_ticks += gap - 1
	_last_tick = tick


func _percentile(sorted_values: Array, fraction: float) -> int:
	if sorted_values.is_empty():
		return -1
	var index: int = int(round(float(sorted_values.size() - 1) * fraction))
	index = clampi(index, 0, sorted_values.size() - 1)
	return int(sorted_values[index])


func _proc_rss_kb() -> Dictionary:
	var out := {"rss_kb": -1}
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return out
	# Line by line: procfs reports size 0, so get_as_text() reads nothing.
	while not f.eof_reached():
		var line: String = f.get_line()
		if line.begins_with("VmRSS:"):
			for token in line.split(" ", false):
				if token.is_valid_int():
					out["rss_kb"] = int(token)
					return out
	return out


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
