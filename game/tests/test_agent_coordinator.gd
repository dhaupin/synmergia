## test_agent_coordinator.gd - LIVE receipt for the multi-agent roster + the
## door's remote posture (labs/prd-agent-play.md sec 8-9).
##
##   cd game && xvfb-run godot --path . --script res://tests/test_agent_coordinator.gd
##
## Legs:
##   1. roster: register / list / get / pause / resume / terminate.
##   2. delegate -> step -> poll: a real move runs on the local seat.
##   3. the sign-off gate: a gated verb parks, approve runs it, reject buries it.
##   3b. N35's events: the park is `approval_parked`, the decision is `approval`
##      (a waiter resolves on the answer, never on its own request); a spent
##      approval cannot run twice, a self-approval is refused, and a closing
##      seat decides parked work as a rejection ("approval expired").
##   4. round-robin: two agents each get exactly one turn.
##   5. door auth: fail-closed when SYN_AGENT_TOKEN is set (no header dies).
##   6. door /coord: the multi-agent wire the door serves (the generic MCP
##      projection now lives in gamestruct, so POST /call is GONE).
extends SceneTree

var _pass := 0
var _fail := 0
var _globe: Node = null
var _boot = null
var _player: Node = null
var _driver: Node = null
var _coord: Node = null
var _door: Node = null


func _initialize() -> void:
	print("=== AGENT COORDINATOR LIVE TEST ===")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	_globe = await _boot.boot(self, _boot.HERO_STAGE_M, "")
	if _globe == null:
		print("  FAIL: could not load globe_world.tscn")
		quit(1)
		return
	current_scene = _globe
	_run.call_deferred()


func _run() -> void:
	_driver = root.get_node_or_null("AgentDriver")
	_coord = root.get_node_or_null("AgentCoordinator")
	_door = root.get_node_or_null("AgentDoor")
	_assert(_coord != null, "AgentCoordinator autoload present")
	if _coord == null:
		return _finish()
	_driver.set_enabled(true)
	_player = _boot.player(_globe)

	_leg_roster()
	await _leg_delegate_move()
	_leg_gate()
	await _leg_gate_events()
	await _leg_round_robin()
	_leg_door_auth()
	await _leg_door_coord()
	await _leg_door_principals()
	_finish()


func _leg_roster() -> void:
	var r: Dictionary = _coord.register("alpha", {"name": "Alpha", "role": "scout"})
	_assert(bool(r.get("ok", false)), "register alpha")
	var dup: Dictionary = _coord.register("alpha", {})
	_assert(not bool(dup.get("ok", true)), "duplicate handle refused")
	var list: Array = _coord.list_agents()
	_assert(list.size() == 1 and String(list[0]["handle"]) == "alpha", "roster lists alpha")
	_assert(bool(_coord.pause("alpha")), "pause alpha")
	_assert(String(_coord.get_agent("alpha")["state"]) == "paused", "paused state holds")
	_assert(bool(_coord.resume("alpha")), "resume alpha")
	_assert(String(_coord.get_agent("alpha")["state"]) == "idle", "resumed to idle")


func _leg_delegate_move() -> void:
	var before: Vector3 = _player.global_position
	var d: Dictionary = _coord.delegate("alpha", {"verb": "move", "args": {"forward": 1.0}})
	_assert(bool(d.get("ok", false)) and not bool(d.get("gated", true)), "delegate move is queued (not gated)")
	var s: Dictionary = _coord.step()
	_assert(bool(s.get("ok", false)) and String(s.get("handle", "")) == "alpha", "step ran alpha's turn")
	for i in range(30):
		await process_frame
	_driver.act("stop", {})
	var moved: float = before.distance_to(_player.global_position)
	_assert(moved > 0.05, "delegated move rode the real input map (%.3f m)" % moved)
	var poll: Dictionary = _coord.poll_work("alpha")
	_assert(bool(poll.get("ok", false)), "poll_work returns the finished item")
	print("    [delegate] moved %.3f m" % moved)


func _leg_gate() -> void:
	# A name-gated verb parks before it can run.
	var d: Dictionary = _coord.delegate("alpha", {"verb": "spend", "args": {"amount": 5}})
	_assert(bool(d.get("ok", false)) and bool(d.get("gated", false)), "gated verb parks for approval")
	var wid: int = int(d.get("work_id", 0))
	var s: Dictionary = _coord.step()
	_assert(not bool(s.get("ok", true)), "step runs nothing while work awaits approval")
	var q: Array = _coord.queue_of("alpha")
	var parked: bool = false
	for it in q:
		if int(it["work_id"]) == wid and String(it["state"]) == "pending_approval":
			parked = true
	_assert(parked, "queue shows the item pending_approval")
	# The decision surface reads ONE call: status().parked names the seat, the
	# token and the human-readable line (the door invents no node).
	var row: Dictionary = {}
	for p in _coord.status().get("parked", []):
		if int((p as Dictionary).get("token", 0)) == wid:
			row = p
	_assert(String(row.get("seat", "")) == "alpha", "status().parked names the seat that must sign")
	_assert(String(row.get("verb", "")) == "spend", "status().parked names the verb")
	_assert(String(row.get("summary", "")) != "", "status().parked carries the summary for the surface")
	_assert(bool(_coord.approve("alpha", wid).get("ok", false)), "approve moves it to queued")
	var still: bool = false
	for p in _coord.status().get("parked", []):
		if int((p as Dictionary).get("token", 0)) == wid:
			still = true
	_assert(not still, "a decided item leaves the surface's list")
	var s2: Dictionary = _coord.step()
	_assert(bool(s2.get("ok", false)), "step runs the approved item")
	# A requires_approval flag gates a normally-open verb.
	var d2: Dictionary = _coord.delegate("alpha", {"verb": "move", "args": {"forward": 1.0}, "requires_approval": true})
	_assert(bool(d2.get("gated", false)), "requires_approval flag also gates")
	var rej: Dictionary = _coord.reject("alpha", int(d2.get("work_id", 0)), "no")
	_assert(bool(rej.get("ok", false)), "reject buries the gated item")


func _ring_count(event: String) -> int:
	var n: int = 0
	for e in _driver.events(-1):
		if String((e as Dictionary).get("event", "")) == event:
			n += 1
	return n


func _defer_approve(handle: String, token: int) -> void:
	await process_frame
	await process_frame
	_coord.approve(handle, token, "parent-human")


func _leg_gate_events() -> void:
	# N35: two names, so a waiter is not woken by its own request. The park is
	# `approval_parked`; the human's answer is `approval`.
	var parked_before: int = _ring_count("approval_parked")
	var d: Dictionary = _coord.delegate("alpha", {"verb": "sell", "args": {"item": "sword"}})
	_assert(bool(d.get("gated", false)) and int(d.get("token", 0)) > 0, "a delegated gated verb parks with a token")
	_assert(_ring_count("approval_parked") == parked_before + 1, "the park is an `approval_parked` event")
	var token: int = int(d.get("token", 0))
	var listed: bool = false
	for p in _coord.parked_of("alpha"):
		if int((p as Dictionary).get("token", 0)) == token:
			listed = true
	_assert(listed, "parked_of lists the item for the decision surface")
	# A brain waits on the DECISION; the human's approval resolves it.
	_defer_approve("alpha", token)
	var w: Dictionary = await _driver.wait_for({"event": "approval"}, 4000)
	_assert(bool(w.get("ok", false)), "wait_for({event:'approval'}) resolves on the decision")
	var s1: Dictionary = _coord.step()
	_assert(bool(s1.get("ok", false)), "step runs the approved item")
	var res: Dictionary = s1.get("result", {})
	_assert(String(res.get("reason", "")) == "unknown verb 'sell'", "the approved act cleared the gate (reached the verb pipeline)")
	var s2: Dictionary = _coord.step()
	_assert(not bool(s2.get("ok", true)), "a spent approval does not run twice")
	# A self-approval is refused by name: the approver is never the agent.
	var d2: Dictionary = _coord.delegate("alpha", {"verb": "destroy", "args": {"id": "crate"}})
	var t2: int = int(d2.get("token", 0))
	_assert(not bool(_coord.approve("alpha", t2, "alpha").get("ok", true)), "an agent cannot approve its own act")
	# Reject: the decision is an `approval` event, and the act never runs.
	var dec: int = _ring_count("approval")
	_assert(bool(_coord.reject("alpha", t2, "not now", "parent-human").get("ok", false)), "reject decides the item")
	_assert(_ring_count("approval") == dec + 1, "the rejection is an `approval` event")
	var rejected: bool = false
	for it in _coord.queue_of("alpha"):
		if int((it as Dictionary)["work_id"]) == t2 and String((it as Dictionary)["state"]) == "rejected":
			rejected = true
	_assert(rejected, "the rejected item is buried, not run")
	# The seat closes: parked work is decided as a rejection, not left to rot.
	var d3: Dictionary = _coord.delegate("alpha", {"verb": "trade", "args": {}})
	var t3: int = int(d3.get("token", 0))
	var dec3: int = _ring_count("approval")
	_assert(_coord.expire_parked(["alpha"]) >= 1, "closing the seat expires the parked approval")
	_assert(_ring_count("approval") == dec3 + 1, "the expiry is an `approval` event too")
	var expiry_reason: String = ""
	for e in _driver.events(-1):
		var ev: Dictionary = e
		var data: Dictionary = ev.get("data", {})
		if String(ev.get("event", "")) == "approval" and int(data.get("token", 0)) == t3:
			expiry_reason = String(data.get("reason", ""))
	_assert(expiry_reason.begins_with("approval expired"), "the expiry names the reason (the human left)")


func _leg_round_robin() -> void:
	_coord.register("beta", {"name": "Beta"})
	_coord.delegate("alpha", {"verb": "move", "args": {"forward": 1.0}})
	_coord.delegate("beta", {"verb": "move", "args": {"forward": 1.0}})
	var s1: Dictionary = _coord.step()
	var s2: Dictionary = _coord.step()
	var h1: String = String(s1.get("handle", ""))
	var h2: String = String(s2.get("handle", ""))
	_assert(h1 != "" and h2 != "" and h1 != h2, "round-robin gave each agent one turn (%s, %s)" % [h1, h2])
	for i in range(10):
		await process_frame
	_driver.act("stop", {})


func _leg_door_auth() -> void:
	# The auth gate is a pure function; test it directly (never _route on the
	# main thread -- _route blocks on the driver, which only the main thread
	# drains, so calling it here would deadlock).
	OS.set_environment("SYN_AGENT_TOKENS", "")
	OS.set_environment("SYN_AGENT_TOKEN", "")
	_assert(_door._authorized({}), "no-token door is open (loopback dev posture)")
	OS.set_environment("SYN_AGENT_TOKEN", "s3cret")
	_assert(not _door._authorized({}), "missing bearer is refused (fail closed)")
	_assert(_door._authorized({"authorization": "Bearer s3cret"}), "correct bearer is allowed")
	_assert(_door._authorized({"x-api-key": "s3cret"}), "x-api-key is accepted too")
	_assert(not _door._authorized({"authorization": "Bearer nope"}), "wrong bearer is refused")
	# L4: a token that maps to a principal binds the seat.
	OS.set_environment("SYN_AGENT_TOKENS", JSON.stringify({"tok-alpha": "alpha"}))
	var bound: Dictionary = _door._auth({"authorization": "Bearer tok-alpha"})
	_assert(bool(bound.get("ok", false)) and String(bound.get("principal", "")) == "alpha", "a mapped token binds its principal")
	_assert(bool(bound.get("bound", false)), "a mapped token is marked bound")
	_assert(not _door._authorized({"authorization": "Bearer tok-alpha2"}), "a near-miss token is refused")
	OS.set_environment("SYN_AGENT_TOKENS", "")
	OS.set_environment("SYN_AGENT_TOKEN", "")


func _leg_door_coord() -> void:
	var port: int = _door.start(0)
	_assert(port > 0, "door binds an ephemeral port")
	if port <= 0:
		return
	# the multi-agent wire: POST /coord {op, ...}
	var reg := await _http_post(port, "/coord", {"op": "register", "handle": "gamma", "opts": {"name": "Gamma"}})
	_assert(bool(reg.get("ok", false)), "POST /coord {op:register} lands on the roster")
	var has_gamma: bool = false
	for a in _coord.list_agents():
		if String(a["handle"]) == "gamma":
			has_gamma = true
	_assert(has_gamma, "door-registered agent lands on the roster")
	# the generic MCP projection is GONE from the door (gamestruct owns it now)
	var call := await _http_post(port, "/call", {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
	_assert(not bool(call.get("ok", true)), "POST /call is GONE (MCP projection lives in gamestruct)")
	var tools := await _http_get(port, "/tools")
	_assert(not bool(tools.get("ok", true)), "GET /tools is GONE (tool catalog lives in gamestruct)")
	# A watcher surface and a brain share the door: a socket that connects
	# and says nothing must not hold the serving slot.
	var idle := StreamPeerTCP.new()
	idle.connect_to_host("127.0.0.1", port)
	await process_frame
	await process_frame
	var t0: int = Time.get_ticks_msec()
	var health := await _http_get(port, "/health")
	var dt: int = Time.get_ticks_msec() - t0
	idle.disconnect_from_host()
	_assert(bool(health.get("ok", false)), "the door answers beside an idle socket")
	# The law is "an idle socket must not HOLD the serving slot", i.e. it may
	# never deadlock -- not "the answer beats 3 s". This leg runs beside three
	# sibling Godot instances on a 4-core shard, where a loopback GET measures
	# seconds of pure scheduling; a 3000 ms ceiling turns that into a red that
	# says nothing about the door.
	_assert(dt < 15000, "an idle socket does not hold the serving slot (%d ms)" % dt)
	_door.stop()


func _leg_door_principals() -> void:
	# L4: the token IS the principal. The map is authoritative, a body that
	# claims another seat is refused by name (403), and /health stays tokenless.
	OS.set_environment("SYN_AGENT_TOKEN", "")
	OS.set_environment("SYN_AGENT_TOKENS", JSON.stringify({"tok-alpha": "alpha", "tok-beta": "beta"}))
	var port: int = _door.start(0)
	_assert(port > 0, "door binds with per-principal tokens")
	if port <= 0:
		OS.set_environment("SYN_AGENT_TOKENS", "")
		return
	var a: Dictionary = {"authorization": "Bearer tok-alpha"}
	var h: Dictionary = await _request(port, "GET", "/health", "")
	_assert(bool(h.get("ok", false)), "/health needs no token even when tokens are set")
	var none: Dictionary = await _request(port, "GET", "/observe", "")
	_assert(int(none.get("__status", 0)) == 401, "a tokenless call is refused 401")
	var wrong: Dictionary = await _request(port, "GET", "/observe", "", {"authorization": "Bearer nope"})
	_assert(int(wrong.get("__status", 0)) == 401, "an unknown token is refused 401")
	var ok: Dictionary = await _request(port, "GET", "/observe", "", a)
	_assert(int(ok.get("__status", 0)) == 200, "a bound token is accepted")
	var clash: Dictionary = await _request(port, "GET", "/observe?principal=beta", "", a)
	_assert(int(clash.get("__status", 0)) == 403, "a foreign principal claim is 403")
	_assert(String(clash.get("reason", "")).find("alpha") >= 0, "the refusal names the token's principal")
	# The token's principal is what the driver sees. No body is spawned for alpha
	# in this harness, so the refusal BY NAME is the receipt: a call that had
	# fallen back to the local seat would never mention alpha.
	var act: Dictionary = await _request(port, "POST", "/act", JSON.stringify({"id": "move", "verb": "move", "value": {"forward": 1.0}}), a)
	_assert(String(act.get("reason", "")).find("alpha") >= 0, "the token's principal reaches the driver (%s)" % String(act.get("reason", "")))
	# The shared secret stays the trusted-peer mode: the body's principal is
	# honoured there, so a claim is NOT policed (the docs say so).
	OS.set_environment("SYN_AGENT_TOKENS", "")
	OS.set_environment("SYN_AGENT_TOKEN", "legacy")
	var legacy: Dictionary = await _request(port, "POST", "/act", JSON.stringify({"id": "move", "verb": "move", "value": {"forward": 1.0}, "principal": "beta"}), {"authorization": "Bearer legacy"})
	_assert(int(legacy.get("__status", 0)) != 403, "the shared-secret mode does not police a body's principal")
	# ... and with the map back on, borrowing beta is refused by name.
	OS.set_environment("SYN_AGENT_TOKEN", "")
	OS.set_environment("SYN_AGENT_TOKENS", JSON.stringify({"tok-alpha": "alpha", "tok-beta": "beta"}))
	var borrow: Dictionary = await _request(port, "POST", "/act", JSON.stringify({"id": "spend", "verb": "spend", "value": {"amount": 1}, "principal": "beta"}), a)
	_assert(int(borrow.get("__status", 0)) == 403, "a body cannot borrow a seat to park work under")
	# A bound token cannot sign as the human, nor register another seat.
	var sign := await _request(port, "POST", "/coord", JSON.stringify({"op": "approve", "handle": "alpha", "work_id": 1, "by": "operator"}), a)
	_assert(int(sign.get("__status", 0)) == 403, "a bound token cannot sign as 'operator'")
	var reg := await _request(port, "POST", "/coord", JSON.stringify({"op": "register", "handle": "beta"}), a)
	_assert(int(reg.get("__status", 0)) == 403, "a bound token cannot register another seat")
	_door.stop()
	OS.set_environment("SYN_AGENT_TOKENS", "")


func _http_get(port: int, path: String) -> Dictionary:
	return await _request(port, "GET", path, "")

func _http_post(port: int, path: String, body: Dictionary) -> Dictionary:
	return await _request(port, "POST", path, JSON.stringify(body))

func _request(port: int, method: String, path: String, payload: String, extra: Dictionary = {}) -> Dictionary:
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host("127.0.0.1", port) != OK:
		return {}
	var deadline: int = Time.get_ticks_msec() + 5000
	while peer.get_status() != StreamPeerTCP.STATUS_CONNECTED and Time.get_ticks_msec() < deadline:
		await process_frame
		peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return {}
	var hdrs: String = ""
	for k in extra:
		hdrs += "%s: %s\r\n" % [k, String(extra[k])]
	var req: String = (
		"%s %s HTTP/1.1\r\nHost: 127.0.0.1\r\n" % [method, path]
		+ "Content-Type: application/json\r\n"
		+ hdrs
		+ "Content-Length: %d\r\n" % payload.to_utf8_buffer().size()
		+ "Connection: keep-alive\r\n\r\n" + payload
	)
	peer.put_data(req.to_utf8_buffer())
	var raw := PackedByteArray()
	deadline = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		peer.poll()
		var avail: int = peer.get_available_bytes()
		if avail > 0:
			var chunk: Array = peer.get_partial_data(avail)
			if chunk[0] == OK:
				raw.append_array(chunk[1])
		var text: String = raw.get_string_from_utf8()
		var sep: int = text.find("\r\n\r\n")
		if sep >= 0 and text.substr(sep + 4).strip_edges() != "":
			var parsed = JSON.parse_string(text.substr(sep + 4))
			var code: int = 0
			var line: String = text.substr(0, text.find("\r\n"))
			var bits: Array = line.split(" ")
			if bits.size() > 1:
				code = int(bits[1])
			peer.disconnect_from_host()
			if parsed is Dictionary:
				parsed["__status"] = code
				return parsed
			return {}
	peer.disconnect_from_host()
	return {}


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		print("  [FAIL] %s" % label)


func _finish() -> void:
	print("=== AGENT COORDINATOR: %d passed / %d failed ===" % [_pass, _fail])
	if _globe != null and is_instance_valid(_globe):
		_globe.free()
	quit(0 if _fail == 0 else 1)
