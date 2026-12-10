## net_two_process_host.gd -- the HOST half of the two-process rung.
##
## The one-process gate (`test_net_two_clients`) drives two sessions inside one
## Godot process. This script is one end of the honest next step: a guest that
## lives in a DIFFERENT OS process, so the only thing the two sides can share
## is the ENet socket. No memory, no globals, nothing but packets.
##
## Run it through `sh scripts/net_two_process.sh`, which starts this process and
## the guest process, compares both logs and exits non-zero on any failure.
## Alone:
##
##   godot --headless --path game --script res://tests/net_two_process_host.gd \
##     -- --port=18240 --secret=lion --nonce=7 --hold=10
##
## `nonce` is invented by the runner and published with the agent state. The
## guest prints the nonce it READ FROM THE WIRE, so the runner can prove the
## value crossed the process boundary rather than being agreed on both sides.
##
## What it prints, and nothing more:
##   HOST READY  pid, port, nonce          (the runner waits for this line)
##   HOST RESULT pid, peers, joined, ticks, from_*, to_*, moved
##   HOST REFUSED <named reason>           and exit 1
extends SceneTree

const NetSessionScript = preload("res://core/net/net_session.gd")

## The body this host owns and publishes. One agent id, one snapshot.
const HERO: String = "hero"
## Where the body stands before the guest arrives, and where it walks to. The
## 3 m is the same 3 m the one-process gate measures, so the two rungs are
## comparable.
const START := Vector3(10.0, 0.0, 40.0)
const MOVED := Vector3(13.0, 0.0, 40.0)
## Hold the start pose this long after the guest's handshake, so the guest can
## read the start state before the body moves.
const HOLD_BEFORE_MOVE_MS: int = 1000
## A guest that never arrives is a named failure, not a silent hang. This is
## measured from READY, and it must clear a guest's whole Godot boot (a loaded
## box took ~6 s), not just the handshake.
const JOIN_WAIT_MS: int = 10000

var _host


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	var port: int = int(args.get("port", "18240"))
	var secret: String = str(args.get("secret", "lion"))
	var nonce: String = str(args.get("nonce", "0"))
	var hold_sec: float = float(args.get("hold", "10"))

	_host = NetSessionScript.new()
	# The claimed body travels in the handshake, so the host's roster shows the
	# same agent id the guest reads off the wire.
	_host.agent_id = HERO
	var started: Dictionary = _host.host(port, secret)
	if not bool(started.get("ok", false)):
		print("HOST REFUSED: %s" % str(started.get("reason", "host refused without a reason")))
		quit(1)
		return
	print("HOST READY pid=%d port=%d nonce=%s hero=%s" % [
		OS.get_process_id(), port, nonce, HERO])

	var ready_ms: int = Time.get_ticks_msec()
	var deadline_ms: int = ready_ms + int(hold_sec * 1000.0)
	var join_ms: int = -1
	var peak_peers: int = 0
	var left_ms: int = -1
	var refused_once: bool = false
	var ticks: int = 0
	var published: int = 0
	var last_usec: int = Time.get_ticks_usec()
	while Time.get_ticks_msec() < deadline_ms:
		var now_usec: int = Time.get_ticks_usec()
		var delta: float = float(now_usec - last_usec) / 1000000.0
		last_usec = now_usec
		var peers: Array = _host.peer_ids()
		peak_peers = maxi(peak_peers, peers.size())
		if join_ms < 0 and not peers.is_empty():
			join_ms = Time.get_ticks_msec()
		# The guest measures and leaves. Keep serving a moment (so its last
		# packets drain), then stop: the harness must not burn its whole hold
		# waiting for a body nobody is watching.
		if left_ms < 0 and peak_peers > 0 and peers.is_empty():
			left_ms = Time.get_ticks_msec()
		if left_ms >= 0 and Time.get_ticks_msec() - left_ms >= 500:
			break
		# Nobody came. Stop at the join wait instead of burning the whole hold
		# on a session with no peer, and say which door was missing.
		if peak_peers == 0 and Time.get_ticks_msec() - ready_ms >= JOIN_WAIT_MS:
			break
		# The negative control reads this line: the host must name the refusal
		# it sent, so a silent drop cannot look like a refusal.
		if not refused_once and str(_host.last_error) != "":
			refused_once = true
			print("HOST REFUSED A PEER: %s" % str(_host.last_error))
		var at: Vector3 = START
		if join_ms >= 0 and Time.get_ticks_msec() - join_ms >= HOLD_BEFORE_MOVE_MS:
			at = MOVED
		# `n` rides the state record: the proxy layer reads p and y and ignores
		# the rest, so the nonce costs the protocol nothing.
		_host.publish_agents({HERO: {"p": at, "y": 1.5, "n": nonce}})
		published += 1
		_host.poll(delta)
		ticks = int(_host.status().get("tick", 0))
		# A short yield, not a spin: two Godot processes on one host must share
		# the CPU or the guest's polls starve behind this loop.
		OS.delay_msec(2)

	var moved: bool = join_ms >= 0 and Time.get_ticks_msec() - join_ms >= HOLD_BEFORE_MOVE_MS
	print("HOST RESULT pid=%d port=%d peers=%d peak_peers=%d joined=%d ticks=%d published=%d "
		% [OS.get_process_id(), port, _host.peer_ids().size(), peak_peers, int(join_ms >= 0),
			ticks, published]
		+ "from_x=%.3f from_y=%.3f from_z=%.3f to_x=%.3f to_y=%.3f to_z=%.3f moved=%d"
		% [START.x, START.y, START.z, MOVED.x, MOVED.y, MOVED.z, int(moved)])
	if join_ms < 0:
		print("HOST REFUSED: no guest joined within %d ms (port %d)" % [JOIN_WAIT_MS, port])
	_host.close("harness done")
	quit(0 if moved else 1)


## `-- --port=18240 --secret=lion` -> {port: "18240", secret: "lion"}. A token
## without `=` is ignored by name in the report, never guessed at.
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
