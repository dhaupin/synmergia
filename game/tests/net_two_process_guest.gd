## net_two_process_guest.gd -- the GUEST half of the two-process rung.
##
## A separate OS process joins the host the runner started, presents the host's
## body through `NetProxyLayer`, and measures where that presented body stands
## against the state it READ OFF THE WIRE. It shares no memory with the host:
## every number it prints came out of a packet.
##
## Run it through `sh scripts/net_two_process.sh`. Alone:
##
##   godot --headless --path game --script res://tests/net_two_process_guest.gd \
##     -- --port=18240 --secret=lion
##
## Prints:
##   GUEST RESULT pid, peer, rtt, snapshots, wire_start_*, wire_end_*,
##                proxy_start_*, proxy_end_*, err, moved, wire_nonce
##   GUEST REFUSED <named reason>   and exit 1
extends SceneTree

const NetSessionScript = preload("res://core/net/net_session.gd")
const NetProxyLayerScript = preload("res://core/net/net_proxy_layer.gd")

const HERO: String = "hero"
## Where the presented body may stand from the state it was given. The same
## 0.15 m the one-process gate uses, so the two rungs are comparable.
const TOLERANCE_M: float = 0.15
const HANDSHAKE_WAIT_MS: int = 8000
const SNAPSHOT_WAIT_MS: int = 5000
const MOVE_WAIT_MS: int = 5000
## Polls at ~2 ms that let the proxy ease onto a state before it is measured.
const SETTLE_POLLS: int = 45
## Progress the host must make, in metres, before this side calls it a move.
const MIN_MOVE_M: float = 1.0
## The move the host says it makes. A proxy that travelled less than this did
## not follow it.
const WANT_MOVE_M: float = 2.8

var _session
var _layer
var _snapshots: int = 0
var _last_tick: int = -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = _args()
	var port: int = int(args.get("port", "18240"))
	var secret: String = str(args.get("secret", "lion"))

	_session = NetSessionScript.new()
	_session.agent_id = "guest"
	var joined: Dictionary = _session.join("127.0.0.1", port, secret)
	if not bool(joined.get("ok", false)):
		print("GUEST REFUSED: %s" % str(joined.get("reason", "join refused without a reason")))
		quit(1)
		return
	_layer = NetProxyLayerScript.new()
	root.add_child(_layer)

	# A refusal is a verdict, not a slow handshake: stop waiting the moment the
	# host names one.
	_drive_until(func() -> bool:
		return bool(_session.status().get("joined", false)) or str(_session.last_error) != "",
		HANDSHAKE_WAIT_MS)
	if str(_session.last_error) != "":
		print("GUEST REFUSED: %s" % str(_session.last_error))
		quit(1)
		return
	if not bool(_session.status().get("joined", false)):
		print("GUEST REFUSED: handshake did not complete within %d ms (last_error='%s', role='%s')" % [
			HANDSHAKE_WAIT_MS, str(_session.last_error),
			str(_session.status().get("role", "?"))])
		quit(1)
		return
	var peer_id: int = int(_session.status().get("peer_id", 0))
	var rtt_ms: int = int(_session.status().get("rtt_ms", -1))

	# The state carries the body the host owns. Wait for it by name.
	_drive_until(func() -> bool: return _session.agents().has(HERO), SNAPSHOT_WAIT_MS)
	if not _session.agents().has(HERO):
		print("GUEST REFUSED: no snapshot named '%s' within %d ms" % [HERO, SNAPSHOT_WAIT_MS])
		quit(1)
		return

	# Settle at the start pose, then remember both halves: the wire's numbers
	# and where the presented body actually stands.
	_settle()
	var wire_start: Vector3 = _session.agent_position(HERO)
	var proxy_start: Vector3 = _layer.agent_position(HERO)

	# The host walks its body 3 m once the guest has joined. A state that never
	# changes is a named refusal, not a pass with a still body.
	_drive_until(func() -> bool:
		return _session.agent_position(HERO).distance_to(wire_start) >= MIN_MOVE_M,
		MOVE_WAIT_MS)
	if _session.agent_position(HERO).distance_to(wire_start) < MIN_MOVE_M:
		print("GUEST REFUSED: the published state never moved within %d ms" % MOVE_WAIT_MS)
		quit(1)
		return
	_settle()
	var wire_end: Vector3 = _session.agent_position(HERO)
	var proxy_end: Vector3 = _layer.agent_position(HERO)
	var err: float = proxy_end.distance_to(wire_end)
	var moved: float = proxy_end.distance_to(proxy_start)
	var wire_nonce: String = str((_session.agents().get(HERO, {}) as Dictionary).get("n", ""))

	print("GUEST RESULT pid=%d peer=%d rtt=%d snapshots=%d wire_nonce=%s " % [
			OS.get_process_id(), peer_id, rtt_ms, _snapshots, wire_nonce]
		+ "wire_start_x=%.3f wire_start_z=%.3f wire_end_x=%.3f wire_end_z=%.3f " % [
			wire_start.x, wire_start.z, wire_end.x, wire_end.z]
		+ "proxy_start_x=%.3f proxy_start_z=%.3f proxy_end_x=%.3f proxy_end_z=%.3f " % [
			proxy_start.x, proxy_start.z, proxy_end.x, proxy_end.z]
		+ "err=%.3f moved=%.3f tolerance=%.3f" % [err, moved, TOLERANCE_M])
	var ok: bool = err <= TOLERANCE_M and moved >= WANT_MOVE_M
	if not ok:
		print("GUEST REFUSED: proxy err %.3f m (tolerance %.3f m) or moved %.3f m (want >= %.1f m)"
			% [err, TOLERANCE_M, moved, WANT_MOVE_M])
	_session.close("harness done")
	_layer.clear_all()
	quit(0 if ok else 1)


## Service the socket and feed the proxy layer, then wait ~2 ms. One loop is
## the whole client tick: no second transport, no second state copy.
func _poll_once() -> void:
	_session.poll(0.01)
	_layer.sync(_session.agents(), int(_session.status().get("tick", 0)), 0.01)
	var tick: int = int(_session.status().get("tick", -1))
	if tick != _last_tick:
		_last_tick = tick
		_snapshots += 1
	OS.delay_msec(2)


## Poll until `cond` holds or the wall clock passes `ms`. Returns what `cond`
## said last.
func _drive_until(cond: Callable, ms: int) -> bool:
	var until: int = Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		_poll_once()
		if bool(cond.call()):
			return true
	return bool(cond.call())


func _settle() -> void:
	for i in SETTLE_POLLS:
		_poll_once()


## `-- --port=18240 --secret=lion` -> {port: "18240", secret: "lion"}.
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
