## test_agent_driver.gd - LIVE receipt for the agent-play control layer
## (labs/prd-agent-play.md). Boots the real globe and drives it through the
## SAME verbs an agent/companion app uses: observe() -> act() -> wait_for(),
## plus a real HTTP round-trip through the AgentDoor transport.
##
##   cd game && xvfb-run godot --path . --script res://tests/test_agent_driver.gd
##
## Legs:
##   1. observe() reports in_world + a structured player block.
##   2. movement rides the REAL input map (action_press) -- the body walks.
##   3. wait_for resolves (in_world) and honestly times out on a false pred.
##   4. act() refuses unknown verbs / missing handles by name.
##   5. the AgentDoor serves a real HTTP request (thread -> driver -> socket).
##   6. the door speaks the gamestruct wire (POST /act {id,verb,value}, /coord,
##      /see), and the generic projections (/tools, /call) are gone (gamestruct
##      owns them).
##   7. see() captures a real PNG (the eyes verb) that the agent reads itself.
##   8. the sign-off gate is on the ACT (N35, prd-agent-lane sec 5): a gated
##      verb parks with a token and `approval_parked` on the ring; the token is
##      not a bypass until a human approves; the approved act then runs.
##   9. wait_for({event:"approval"}) resolves on the DECISION, never on the
##      brain's own request.
##  10. the ring RESUME (vant's `events(since=cursor)`): an approval that
##      lands while the brain is away is readable once from the cursor it
##      left behind, and re-reading that cursor replays it (a resume is a
##      read, not a consume).
##
## Exit 0 = every leg observed. Failures print FAIL lines and exit 1.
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
	print("=== AGENT DRIVER LIVE TEST: booting globe scene ===")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	_globe = await _boot.boot(self)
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
	_assert(_driver != null, "AgentDriver autoload present")
	_assert(_door != null, "AgentDoor autoload present")
	if _driver == null:
		return _finish()
	_assert(str(_driver._principal({"handle": "stranger", "name": "Stranger"}, "spawn_agent")) == "" \
			and str(_driver._principal({"handle": "stranger"}, "move")) == "stranger",
		"spawn_agent reads `handle` as the new body's name (a move call still reads it as the principal)")

	# A shipped server keeps the door closed; the test opens it.
	_driver.set_enabled(true)
	_player = _boot.player(_globe)
	_assert(_player != null, "local player present on the globe")

	_leg_observe()
	await _leg_ready_and_reach()
	await _leg_move()
	await _leg_wait_for()
	await _leg_event_names()
	_leg_refusals()
	_leg_handle_verbs()
	_leg_oneshot_verbs()
	_leg_see()
	await _leg_gate()
	await _leg_wait_approval()
	await _leg_approval_ring()
	await _leg_door()
	await _leg_door_budget()
	await _leg_door_wire()
	_leg_level_seam()
	_leg_party_seam()

	_finish()


func _leg_observe() -> void:
	var obs: Dictionary = _driver.observe()
	_assert(bool(obs.get("ok", false)), "observe() returns ok")
	_assert(bool(obs.get("in_world", false)), "observe() reports in_world")
	var p = obs.get("player", null)
	_assert(p is Dictionary, "observe() carries a structured player block")
	if p is Dictionary:
		_assert(p.has("position") and p.has("health"), "player block has position + health")
	_assert(obs.get("actions") is Array, "observe() carries the actionable list")
	_assert(bool(obs.get("canSee", false)), "observe() advertises the eyes (canSee, N29)")
	_assert(obs.has("ready"), "observe() carries the world's readiness")
	var preds = obs.get("predicates", null)
	_assert(preds is Array and (preds as Array).has("in_world"), "observe() advertises the predicate vocabulary (N34)")
	_assert(preds is Array and (preds as Array).has("world_ready"), "the vocabulary advertises world_ready (N34)")
	print("    [observe] scene=%s actions=%d" % [str(obs.get("scene", "")), (obs.get("actions", []) as Array).size()])


## Readiness and reach: the world says when it is dressed, and the tree never
## publishes a verb it cannot land. Both are one contract for both lanes.
func _leg_ready_and_reach() -> void:
	var ready: Dictionary = await _driver.wait_for({"world_ready": true}, 8000)
	_assert(bool(ready.get("ok", false)), "wait_for({world_ready:true}) resolves once the waves are done")
	var obs: Dictionary = _driver.observe()
	_assert(bool(obs.get("ready", false)), "observe() reports ready on a dressed world")
	var a11y = root.get_node_or_null("A11yService")
	_assert(a11y != null, "A11yService present for the reach leg")
	if a11y != null:
		var was: float = a11y.world_radius()
		_assert(a11y.set_world_radius(1.0), "the reach can be narrowed for the leg")
		var beyond: int = 0
		var honest: bool = true
		var rows: Array = _driver.observe().get("actions", [])
		for r in rows:
			if bool((r as Dictionary).get("beyond_reach", false)):
				beyond += 1
				if not bool((r as Dictionary).get("disabled", false)):
					honest = false
		_assert(beyond > 0, "a narrowed reach signs out-of-reach bodies instead of going silent")
		_assert(honest, "every out-of-reach row is published disabled, so both lanes agree")
		a11y.set_world_radius(was)
		print("    [reach] signed=%d" % beyond)


func _leg_move() -> void:
	var before: Vector3 = _player.global_position
	var r: Dictionary = _driver.act("move", {"forward": 1.0})
	_assert(bool(r.get("ok", false)), "act(move forward) accepted")
	# Walk for a few frames, then stop.
	for i in range(30):
		await process_frame
	_driver.act("stop", {})
	var after: Vector3 = _player.global_position
	var moved: float = before.distance_to(after)
	_assert(moved > 0.05, "movement rides the real input map (moved %.3f m)" % moved)
	print("    [move] travelled %.3f m" % moved)


func _leg_wait_for() -> void:
	var ok: Dictionary = await _driver.wait_for({"in_world": true}, 2000)
	_assert(bool(ok.get("ok", false)), "wait_for(in_world) resolves")
	var to: Dictionary = await _driver.wait_for({"event": "never_fires_xyz"}, 250)
	_assert(not bool(to.get("ok", true)), "wait_for times out honestly on a false predicate")
	_assert(String(to.get("reason", "")) == "timeout", "timeout carries the honest reason")
	var bad: Dictionary = await _driver.wait_for({"not_a_predicate": true}, 250)
	_assert(not bool(bad.get("ok", true)) and String(bad.get("reason", "")).begins_with("unknown predicate"), "an unknown predicate key is refused by name (N34)")
	# The gamestruct core vocabulary works against the rows this door serves.
	var obs2: Dictionary = _driver.observe()
	var rows: Array = obs2.get("actions", [])
	if rows.size() > 0:
		var first_id: String = String((rows[0] as Dictionary).get("id", ""))
		var found: Dictionary = await _driver.wait_for({"handle_present": first_id}, 2000)
		_assert(bool(found.get("ok", false)), "wait_for(handle_present) resolves on a served handle (N34)")
		var absent: Dictionary = await _driver.wait_for({"handle_absent": "ui:Definitely/Not/Here"}, 2000)
		_assert(bool(absent.get("ok", false)), "wait_for(handle_absent) resolves on an unknown handle (N34)")


## The ring must NAME every tapped signal. bind() appended the name after the
## payload, so a 2-arg signal (entity_entered_zone) landed as
## {event: "", data: {a, b, c: <name>}} and a waiter on {event} never fired.
func _leg_event_names() -> void:
	var hub = root.get_node_or_null("EventHub")
	_assert(hub != null, "EventHub present for the ring leg")
	if hub == null:
		return
	hub.entity_entered_zone.emit(_player, "zone_test_ring")
	var ring: Array = _driver.events(-1)
	var last: Dictionary = ring[ring.size() - 1]
	_assert(String(last.get("event", "")) == "entity_entered_zone", "a 2-arg signal keeps its name in the ring")
	var data: Dictionary = last.get("data", {})
	_assert(String(data.get("a", "")) == String(_player.get("entity_id")), "the ring's first payload arg is the entity")
	_assert(String(data.get("b", "")) == "zone_test_ring", "the ring's second payload arg is the zone")
	_assert(not data.has("c"), "the signal name is not folded into the payload")
	# A waiter only sees what is emitted AFTER it starts (the cursor is strict).
	_defer_zone_emit(hub)
	var hit: Dictionary = await _driver.wait_for({"event": "entity_entered_zone"}, 2000)
	_assert(bool(hit.get("ok", false)), "wait_for({event}) resolves on a world event")
	# The 5-arg signal that matched by accident must keep matching.
	hub.damage_dealt.emit(_player, _player, 7, "test", false)
	var ring2: Array = _driver.events(-1)
	_assert(String((ring2[ring2.size() - 1] as Dictionary).get("event", "")) == "damage_dealt", "a 5-arg signal keeps its name too")


func _defer_zone_emit(hub) -> void:
	await process_frame
	await process_frame
	hub.entity_entered_zone.emit(_player, "zone_test_late")


func _leg_refusals() -> void:
	var unknown: Dictionary = _driver.act("fly_to_moon", {})
	_assert(not bool(unknown.get("ok", true)), "unknown verb refused")
	var shape_refusal: Dictionary = _driver.act("player_1", {"verb": "move"})
	_assert(not bool(shape_refusal.get("ok", true)) and String(shape_refusal.get("reason", "")).contains("the verb IS the id"), "a 'verb' arg with a bare-verb id is refused in the shape's own words")
	var missing: Dictionary = _driver.act("ui:Does/Not/Exist", {})
	_assert(not bool(missing.get("ok", true)), "missing handle refused by name")
	# A real handle, when the world offers one, activates.
	var obs: Dictionary = _driver.observe()
	var acts: Array = obs.get("actions", [])
	for a in acts:
		if String(a.get("id", "")) != "":
			var r: Dictionary = _driver.act(String(a["id"]), {})
			_assert(r.has("ok"), "act() on a real handle returns a verdict")
			print("    [act] handle %s -> ok=%s" % [str(a["id"]), str(r.get("ok", false))])
			return
	print("    [act] no actionable handle surfaced in this scene (refusal legs hold)")


## The gamestruct value write: set_value on a text control lands (and shows in
## the next observe); set_value on a non-settable control or an unknown handle
## is an HONEST refusal, never a silent success. This is the class the live
## play-test caught (set_value returned ok while the field stayed empty).
func _leg_handle_verbs() -> void:
	var obs: Dictionary = _driver.observe()
	var acts: Array = obs.get("actions", [])
	var line_handle: String = ""
	for a in acts:
		if String(a.get("kind", "")) == "lineedit" and String(a.get("id", "")) != "":
			line_handle = String(a["id"])
			break
	if line_handle == "":
		print("    [set_value] no text control in this scene (refusal legs hold)")
		return
	var w: Dictionary = _driver.act(line_handle, {"verb": "set_value", "value": "agent-typed"})
	_assert(bool(w.get("ok", false)), "set_value on a text control lands")
	var after: Dictionary = _driver.observe()
	var shown: bool = false
	for a in after.get("actions", []):
		if String(a.get("id", "")) == line_handle and String(a.get("value", "")) == "agent-typed":
			shown = true
			break
	_assert(shown, "the written value is visible in the next observe")
	# A button holds no value -> honest refusal.
	var button_handle: String = ""
	for a in acts:
		if String(a.get("kind", "")) == "button" and String(a.get("id", "")) != "":
			button_handle = String(a["id"])
			break
	if button_handle != "":
		var b: Dictionary = _driver.act(button_handle, {"verb": "set_value", "value": "x"})
		_assert(not bool(b.get("ok", true)), "set_value on a button is refused honestly")
	var ghost: Dictionary = _driver.act("ui:No/Such/Field", {"verb": "set_value", "value": "x"})
	_assert(not bool(ghost.get("ok", true)), "set_value on an unknown handle is refused")


## The one-shot verbs an agent needs to actually play: jump/crouch/dodge/
## dismount and target cycling. Each returns a verdict, and the body queue is
## consumed exactly once (no leaking taps into the next frame).
func _leg_oneshot_verbs() -> void:
	for verb in ["jump", "crouch", "dodge", "dismount", "target_next", "target_previous", "target_nearest", "target_self", "clear_target"]:
		var r: Dictionary = _driver.act(verb, {})
		_assert(bool(r.get("ok", false)), "act(%s) accepted" % verb)
	_player.queue_action("jump")
	_assert(bool(_player._action_just_pressed("jump")), "a queued body action reads as a just-pressed edge")
	_assert(not bool(_player._action_just_pressed("jump")), "a queued body action is consumed exactly once")
	# A tap the body never consumed (dismount while walking) must expire, not
	# fire later when a mount appears.
	_player.queue_action("dismount")
	for i in range(5):
		await process_frame
	_assert(not bool(_player._action_just_pressed("dismount")), "an unconsumed queued action expires")

## see() is the EYES verb: capture the current frame to a PNG the agent reads
## with its own vision. The leg proves a real image lands (a sane size + PNG
## magic), and that a blank frame would be refused (the size floor).
func _leg_see() -> void:
	var r: Dictionary = _driver.act("see", {"label": "receipt"})
	if not bool(r.get("ok", false)):
		# A hard failure (no viewport, skeletal frame) is still an honest value
		# with a reason (SPEC N22) -- never a fake image.
		_assert(String(r.get("reason", "")) != "", "see() refuses honestly when blind (N22)")
		print("    [see] honest refusal: %s" % String(r.get("reason", "")))
		return
	if String(r.get("mode", "")) == "structure":
		# A blind surface still perceives: the verb answers the perception tree
		# (world + UI handles) instead of pretending it has pixels.
		_assert(String(r.get("reason", "")) != "", "the structure report says why there are no pixels")
		_assert(r.has("world") and r.has("ui"), "the structure report carries the world and UI lanes")
		_assert(int(r.get("world_total", -1)) >= 0 and int(r.get("ui_total", -1)) >= 0, "the report counts what it truncated")
		print("    [see] structure report: %d world / %d ui" % [int(r.get("world_total", 0)), int(r.get("ui_total", 0))])
		return
	_assert(true, "see() captures a frame")
	# One descriptor, whichever lane took the frame: `mode` is the discriminator
	# a client branches on (N39) and `provider` names the lane. The Node twin is
	# scripts/test_see_parity.mjs - it asserts the adapter half, so a rig frame
	# and a door frame cannot drift into two shapes.
	_assert(String(r.get("mode", "")) == "image", "the capture says it is an image (N39)")
	_assert(String(r.get("provider", "")) == "engine", "the capture names the lane that took it")
	var path: String = String(r.get("path", ""))
	_assert(path != "" and FileAccess.file_exists(path), "the capture file exists on disk")
	_assert(int(r.get("bytes", 0)) >= 1024, "the capture is a real image (not skeletal)")
	_assert(int(r.get("width", 0)) > 0 and int(r.get("height", 0)) > 0, "the capture reports its size")
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		var magic := f.get_buffer(8)
		f.close()
		_assert(magic == PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), "the capture is a real PNG (magic bytes)")
	print("    [see] %s (%d bytes, %dx%d)" % [path.get_file(), int(r.get("bytes", 0)), int(r.get("width", 0)), int(r.get("height", 0))])


func _ring_count(event: String) -> int:
	var n: int = 0
	for e in _driver.events(-1):
		if String((e as Dictionary).get("event", "")) == event:
			n += 1
	return n


func _leg_gate() -> void:
	# L2 (N35): the gate is on the ACT, so the door's /act and the in-page hook
	# cannot run what the queue would park. Every act() caller is an agent
	# transport (the human's own UI does not ride act()), so "" is still gated.
	var parked_before: int = _ring_count("approval_parked")
	var r: Dictionary = _driver.act("spend", {"amount": 5})
	_assert(not bool(r.get("ok", true)), "a gated act is refused on the act path")
	_assert(String(r.get("reason", "")) == "awaiting approval", "the refusal is N35 verbatim")
	var ap = r.get("approval", {})
	_assert(ap is Dictionary, "the refusal carries an approval block")
	var token: int = int((ap as Dictionary).get("token", 0)) if ap is Dictionary else 0
	_assert(token > 0, "the approval block carries a token (the coordinator's work_id)")
	_assert(String((ap as Dictionary).get("verb", "")) == "spend", "the approval block names the verb")
	_assert(String((ap as Dictionary).get("summary", "")) != "", "the approval block carries a summary for the decision surface")
	_assert(_ring_count("approval_parked") == parked_before + 1, "the ring carries approval_parked")
	# The token is not a bypass: only an APPROVED item runs.
	var replay: Dictionary = _driver.act("spend", {"approval": token})
	_assert(not bool(replay.get("ok", true)) and String(replay.get("reason", "")) == "awaiting approval", "an unapproved token parks again instead of running")
	# A non-gated act is untouched (the gate is not a freeze).
	var move: Dictionary = _driver.act("move", {"forward": 0.0})
	_assert(bool(move.get("ok", false)), "a non-gated act still runs")
	_driver.act("stop", {})
	# The human signs; the act re-sent with the token reaches the verb pipeline.
	var dec_before: int = _ring_count("approval")
	_assert(bool(_coord.approve("local", token, "parent-human").get("ok", false)), "approve accepts the token")
	_assert(_ring_count("approval") == dec_before + 1, "the decision is an `approval` event")
	var ran: Dictionary = _driver.act("spend", {"approval": token})
	_assert(String(ran.get("reason", "")) == "unknown verb 'spend'", "the approved act cleared the gate and reached the verb pipeline")
	var closed: bool = false
	for it in _coord.queue_of("local"):
		if int((it as Dictionary)["work_id"]) == token and String((it as Dictionary)["state"]) == "done":
			closed = true
	_assert(closed, "the claimed approval is closed as done (never stuck in `running`)")
	var spent: Dictionary = _driver.act("spend", {"approval": token})
	_assert(String(spent.get("reason", "")) == "awaiting approval", "a spent token does not buy a second act")


func _leg_wait_approval() -> void:
	# A brain waits on the DECISION, not on its own request: the park is
	# `approval_parked`, the answer is `approval` (N35's two names).
	var r: Dictionary = _driver.act("purchase", {"item": "bread"})
	var ap = r.get("approval", {})
	var token: int = int((ap as Dictionary).get("token", 0)) if ap is Dictionary else 0
	_assert(token > 0, "purchase parked with a token")
	_defer_approve(token)
	var w: Dictionary = await _driver.wait_for({"event": "approval"}, 4000)
	_assert(bool(w.get("ok", false)), "wait_for({event:'approval'}) resolves on the decision")


func _leg_approval_ring() -> void:
	# The resume model: a brain that was away keeps a cursor and reads the ring
	# from it. An approval decided in its absence must be there -- a live
	# wait_for is not the only way in.
	var cursor: int = int(_driver.observe().get("frame", -1))
	_assert(cursor >= 0, "observe() carries the ring frame (the resume token)")
	var r: Dictionary = _driver.act("sell", {"item": "trinket"})
	var ap = r.get("approval", {})
	var token: int = int((ap as Dictionary).get("token", 0)) if ap is Dictionary else 0
	_assert(token > 0, "sell parked with a token for the ring leg")
	if token <= 0:
		return
	_assert(bool(_coord.approve("local", token, "parent-human").get("ok", false)), "the human signs the parked sell")

	var seen: Dictionary = _driver.events_reply(cursor)
	var names: Array = []
	var decisions: Array = []
	for e in (seen.get("events", []) as Array):
		var ev: Dictionary = e
		var data: Dictionary = ev.get("data", {})
		if int(data.get("work_id", -1)) != token:
			continue
		names.append(String(ev.get("event", "")))
		if String(ev.get("event", "")) == "approval":
			decisions.append("%s/%s" % [String(data.get("decision", "")), String(data.get("by", ""))])
	_assert(names.has("approval_parked"), "a resumed reader sees the park that happened while it was away")
	_assert(names.has("approval"), "and the decision that resolved it")
	_assert(decisions == ["approve/parent-human"], "the decision event names the verdict and the signer (got %s)" % str(decisions))

	var next_cursor: int = int(seen.get("frame", cursor))
	_assert(next_cursor > cursor, "the read advanced the cursor past what it delivered")
	var again: Dictionary = _driver.events_reply(next_cursor)
	var repeat: int = 0
	for e in (again.get("events", []) as Array):
		if int((e as Dictionary).get("data", {}).get("work_id", -1)) == token:
			repeat += 1
	_assert(repeat == 0, "reading from the advanced cursor re-delivers nothing")

	var replay: Dictionary = _driver.events_reply(cursor)
	var replayed: int = 0
	for e in (replay.get("events", []) as Array):
		if int((e as Dictionary).get("data", {}).get("work_id", -1)) == token:
			replayed += 1
	_assert(replayed >= 2, "the same cursor replays the pair (a resume is a read, not a consume)")


func _defer_approve(token: int) -> void:
	await process_frame
	await process_frame
	_coord.approve("local", token, "parent-human")


func _leg_door() -> void:
	var port: int = _door.start(0)
	_assert(port > 0, "AgentDoor binds an ephemeral port")
	if port <= 0:
		return
	var peer := StreamPeerTCP.new()
	var err: int = peer.connect_to_host("127.0.0.1", port)
	if err != OK:
		_assert(false, "door client connects")
		return
	# Wait for the TCP handshake.
	var deadline: int = Time.get_ticks_msec() + 5000
	while peer.get_status() != StreamPeerTCP.STATUS_CONNECTED and Time.get_ticks_msec() < deadline:
		await process_frame
		peer.poll()
	_assert(peer.get_status() == StreamPeerTCP.STATUS_CONNECTED, "door client connected")
	var req: String = "GET /observe HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: keep-alive\r\n\r\n"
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
		if raw.size() > 0 and raw.get_string_from_utf8().find("\r\n\r\n") >= 0:
			var text: String = raw.get_string_from_utf8()
			var sep: int = text.find("\r\n\r\n")
			var body: String = text.substr(sep + 4)
			if body.strip_edges() != "":
				break
	var body_text: String = ""
	var full: String = raw.get_string_from_utf8()
	var s: int = full.find("\r\n\r\n")
	if s >= 0:
		body_text = full.substr(s + 4)
	var parsed = JSON.parse_string(body_text)
	_assert(parsed is Dictionary, "door /observe returns JSON")
	if parsed is Dictionary:
		_assert(bool(parsed.get("in_world", false)), "door /observe reports the live world")
		print("    [door] HTTP /observe in_world=%s actions=%d" % [
			str(parsed.get("in_world", false)), (parsed.get("actions", []) as Array).size()])
	peer.disconnect_from_host()
	_door.stop()


## A one-shot HTTP round-trip against the door (raw TCP, no client lib).
func _http(method: String, path: String, body: String = "") -> Dictionary:
	var peer := StreamPeerTCP.new()
	var err: int = peer.connect_to_host("127.0.0.1", _door.get_port())
	if err != OK:
		return {}
	var deadline: int = Time.get_ticks_msec() + 5000
	while peer.get_status() != StreamPeerTCP.STATUS_CONNECTED and Time.get_ticks_msec() < deadline:
		await process_frame
		peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return {}
	var req: String = "%s %s HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: keep-alive\r\n\r\n%s" % [
		method, path, body.to_utf8_buffer().size(), body]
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
		if raw.size() > 0:
			var t: String = raw.get_string_from_utf8()
			var sp: int = t.find("\r\n\r\n")
			if sp >= 0 and t.substr(sp + 4).strip_edges() != "":
				break
	peer.disconnect_from_host()
	var full: String = raw.get_string_from_utf8()
	var sep: int = full.find("\r\n\r\n")
	if sep < 0:
		return {}
	var parsed = JSON.parse_string(full.substr(sep + 4))
	if parsed is Dictionary:
		# The status line rides the body as _status so a leg can assert the
		# wire posture (409/408/400) and not only the payload.
		var line_end: int = full.find("\r\n")
		if line_end > 0:
			var parts: PackedStringArray = full.substr(0, line_end).split(" ")
			if parts.size() >= 2:
				parsed["_status"] = int(parts[1])
	return parsed if parsed is Dictionary else {}


## The transport's own deadline: the door waits as long as the CLIENT asked
## (a fixed 30 s cap answered 504 for a 45 s wait), and an abandoned request
## has its late answer dropped instead of parked in the driver's outbox.
func _leg_door_budget() -> void:
	var gave_up: Dictionary = _door._call(_driver, "wait_for", {"predicate": {"event": "never_xyz"}, "timeout_ms": 4000}, 250)
	_assert(not bool(gave_up.get("ok", true)) and String(gave_up.get("reason", "")).begins_with("door gave up"), "the transport's deadline says the DOOR gave up, not the driver")
	var rid: int = _driver.submit("wait_for", {"predicate": {"event": "never_xyz"}, "timeout_ms": 150})
	_driver.drop(rid)
	await create_timer(0.6).timeout
	_assert(_driver.poll(rid).is_empty(), "an abandoned request's late answer is discarded, not parked")


## The gamestruct wire: POST /act takes {id, verb, value}; /coord is the
## multi-agent extension; the generic projections (/tools, /call) are REMOVED
## (gamestruct owns them). This is the debloat receipt.
func _leg_door_wire() -> void:
	var port: int = _door.start(0)
	_assert(port > 0, "door re-binds for the wire leg")
	if port <= 0:
		return
	var moved: Dictionary = await _http("POST", "/act", JSON.stringify({"id": "move", "verb": "move", "value": {"forward": 1.0}}))
	_assert(moved.has("ok"), "POST /act {id,verb,value} answered on the gamestruct wire")
	_driver.act("stop", {})
	var coord: Dictionary = await _http("POST", "/coord", JSON.stringify({"op": "status"}))
	_assert(coord.has("ok"), "POST /coord answered (the multi-agent extension)")
	var wire_obs: Dictionary = await _http("GET", "/observe")
	_assert(bool(wire_obs.get("canSee", false)) and wire_obs.get("predicates") is Array, "GET /observe carries canSee + predicates over the wire")
	var wire_bad: Dictionary = await _http("POST", "/wait_for", JSON.stringify({"predicate": {"not_a_predicate": true}, "timeoutMs": 250}))
	_assert(int(wire_bad.get("_status", 0)) == 400, "an unknown predicate crosses the wire as 400, not a 408 timeout")
	var wire_junk: Dictionary = await _http("POST", "/wait_for", JSON.stringify({"predicate": "nonsense", "timeoutMs": 250}))
	_assert(int(wire_junk.get("_status", 0)) == 400 and String(wire_junk.get("reason", "")).begins_with("predicate must be"), "a non-object predicate is refused by name, not crashed on (N21)")
	var seen: Dictionary = await _http("POST", "/see", JSON.stringify({"label": "wire"}))
	if String(seen.get("mode", "")) == "structure":
		# A blind surface answers the perception tree over the wire too; the
		# mode is what a client branches on, never the presence of `path`.
		_assert(bool(seen.get("ok", false)) and seen.has("world"), "POST /see answers the perception tree over the wire when the surface cannot render")
	elif bool(seen.get("ok", false)):
		_assert(String(seen.get("path", "")) != "", "POST /see captures a frame over the wire")
	else:
		# Blind surface (headless): the wire still carries an honest refusal.
		_assert(String(seen.get("reason", "")) != "", "POST /see refuses honestly over the wire (N22)")
	# L2's receipt (prd-agent-lane sec 8): a gated trade on /act answers 409 +
	# a token, the human approves it, and the ring carries the park then the
	# decision -- in that order, so a waiter cannot be woken by its own request.
	var parked_before: int = _ring_count("approval_parked")
	var decided_before: int = _ring_count("approval")
	var gated: Dictionary = await _http("POST", "/act", JSON.stringify({"id": "trade", "verb": "trade", "value": {"item": "bread"}}))
	_assert(int(gated.get("_status", 0)) == 409, "a gated trade on /act crosses the wire as 409")
	_assert(String(gated.get("reason", "")) == "awaiting approval", "the 409 body carries N35's reason")
	var gap = gated.get("approval", {})
	var gtoken: int = int((gap as Dictionary).get("token", 0)) if gap is Dictionary else 0
	_assert(gtoken > 0, "the 409 body carries the approval token")
	_assert(_ring_count("approval_parked") == parked_before + 1, "the park is on the ring (approval_parked)")
	var signed: Dictionary = await _http("POST", "/coord", JSON.stringify({"op": "approve", "handle": "local", "work_id": gtoken, "by": "parent-human"}))
	_assert(bool(signed.get("ok", false)), "POST /coord {op:approve} signs the parked act")
	_assert(_ring_count("approval") == decided_before + 1, "the decision is on the ring (approval)")
	var order: Array = []
	for e in _driver.events(-1):
		var name: String = String((e as Dictionary).get("event", ""))
		if name == "approval_parked" or name == "approval":
			order.append(name)
	_assert(order.size() >= 2 and String(order[order.size() - 2]) == "approval_parked" and String(order[order.size() - 1]) == "approval", "the ring carries approval_parked then approval")
	var ran: Dictionary = await _http("POST", "/act", JSON.stringify({"id": "trade", "verb": "trade", "value": {"item": "bread"}, "approval": gtoken}))
	_assert(String(ran.get("reason", "")).begins_with("unknown verb 'trade'") and String(ran.get("reason", "")).contains("the verb IS the id"), "the approved act runs on the wire (the gate cleared), and a bare-verb id sent with a 'verb' arg is refused in the shape's own words")
	var tools: Dictionary = await _http("GET", "/tools")
	_assert(not bool(tools.get("ok", true)) and String(tools.get("reason", "")).begins_with("unknown route"), "GET /tools is GONE (projection lives in gamestruct)")
	var call: Dictionary = await _http("POST", "/call", "{}")
	_assert(not bool(call.get("ok", true)), "POST /call is GONE (MCP projection lives in gamestruct)")
	_door.stop()


## 11. THE LOOK LANE'S SEAM, and the gate it must not lower. A pixel client
## boots a level-1 hero and the dungeon gate is AUTHORED at 10, so no receipt
## frame could stand in a dungeon. `level_to` raises the HERO through its own
## experience door; the authored gate still refuses one level below.
func _leg_level_seam() -> void:
	var gw = load("res://data/gateways/dungeon_forest_depths_entrance.tres")
	_assert(gw != null, "the dungeon gateway record loads for the seam leg")
	if gw == null:
		return
	var need: int = int(gw.min_level)
	var before: int = int(_player.level)
	var up: Dictionary = _driver.act("level_to", {"level": need})
	_assert(bool(up.get("ok", false)), "level_to answered ok for the authored level %d" % need)
	_assert(int(up.get("level_before", -1)) == before, "it answers the level it started from (%d)" % before)
	_assert(int(up.get("level_after", 0)) == need, "it answers the level it reached (%d)" % need)
	_assert(int(_player.level) == need, "the BODY's own level moved to %d (not a copy)" % need)
	var seen: Dictionary = _driver.observe().get("player", {})
	_assert(int((seen as Dictionary).get("level", 0)) == need, "observe() reads the new level over the same door")
	# NEGATIVE CONTROL: the authored gate is untouched. One level below still
	# refuses, and the same body at the level may pass.
	var below: Dictionary = gw.check_requirements({"level": need - 1})
	_assert(not bool(below.get("can_use", true)), "the authored gate still refuses a level-%d body" % (need - 1))
	_assert(String(below.get("reason", "")).contains("Level %d" % need), "the refusal names the authored level (%d)" % need)
	var at: Dictionary = gw.check_requirements({"level": need})
	_assert(bool(at.get("can_use", false)), "the same body at level %d may pass the gate" % need)
	# Refusals by name: no target, above the curve's own cap.
	var bare: Dictionary = _driver.act("level_to", {})
	_assert(not bool(bare.get("ok", true)) and String(bare.get("reason", "")).contains("target level"), "level_to without a target is refused by name")
	var over: Dictionary = _driver.act("level_to", {"level": LevelCurve.max_level() + 1})
	_assert(not bool(over.get("ok", true)) and String(over.get("reason", "")).contains("cap"), "a level above the curve's cap is refused by name")
	print("    [level seam] %d -> %d (gate authored at %d)" % [before, int(_player.level), need])


## 12. THE PARTY HUD'S LIVE SEAM. PartyFrames.update_party() had no runtime
## caller and no verb could open a party, so a single-client preview could
## never draw a party card. `party_add` opens the local player's party and
## seats ONE live body through PartyService's leader-gated add_member door;
## refusals are by name, and leave cleans up.
func _leg_party_seam() -> void:
	var ps = root.get_node_or_null("PartyService")
	_assert(ps != null, "PartyService present for the party seam leg")
	if ps == null:
		return
	var es = root.get_node_or_null("EntityService")
	var me: String = String(_player.get("entity_id"))
	var member_id := ""
	for r in _driver.observe().get("actions", []):
		var rid := String((r as Dictionary).get("id", ""))
		if rid.begins_with("world:"):
			var eid := rid.substr(6)
			if eid != me and es != null and es.get_entity(eid) != null:
				member_id = eid
				break
	_assert(member_id != "", "a live world body exists to seat in the party")
	if member_id == "":
		return
	var bare: Dictionary = _driver.act("party_add", {})
	_assert(not bool(bare.get("ok", true)) and String(bare.get("reason", "")).contains("member id"), "party_add without a member is refused by name")
	var ghost: Dictionary = _driver.act("party_add", {"member": "entity_nope_xyz"})
	_assert(not bool(ghost.get("ok", true)) and String(ghost.get("reason", "")).contains("no live body"), "party_add with an unknown body is refused by name")
	var self_seat: Dictionary = _driver.act("party_add", {"member": me})
	_assert(not bool(self_seat.get("ok", true)), "party_add refuses seating the local player as its own party member")
	var added: Dictionary = _driver.act("party_add", {"member": member_id})
	_assert(bool(added.get("ok", false)), "party_add opens the party and seats %s" % member_id)
	var pid := String(added.get("party_id", ""))
	_assert(pid != "" and String(ps.get_player_party(me).get("id", "")) == pid, "the local player leads the party PartyService holds")
	_assert(ps.get_party_members(pid).has(member_id) and ps.get_party_members(pid).size() == 2, "the party holds the hero and the seated member")
	var seen_party = _driver.observe().get("party")
	_assert(seen_party is Dictionary and String(seen_party.get("party_id", "")) == pid and (seen_party.get("members", []) as Array).size() == 2, "observe() reports the open party by its real id and members")
	var again: Dictionary = _driver.act("party_add", {"member": member_id})
	_assert(not bool(again.get("ok", true)) and String(again.get("reason", "")).contains("already in a party"), "a second party_add for the same member is refused by name")
	_driver.act("party_leave", {})
	_assert(not ps.is_in_party(me), "party_leave empties the local player's party")
	_assert(_driver.observe().get("party") == null, "observe() reports no party after leaving")
	print("    [party seam] seated %s in %s" % [member_id, pid])


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % label)
	else:
		_fail += 1
		print("  [FAIL] %s" % label)


func _finish() -> void:
	print("=== AGENT DRIVER: %d passed / %d failed ===" % [_pass, _fail])
	if _globe != null and is_instance_valid(_globe):
		_globe.free()
	quit(0 if _fail == 0 else 1)
