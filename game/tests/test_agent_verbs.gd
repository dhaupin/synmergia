extends SceneTree

## test_agent_verbs.gd -- the door's verb answers must not lie.
##
## Round 59 measured three lies on the agent wire, and each is pinned here by
## the REASON the driver answers, not by a live body:
##
##   1. `move {back: 1}` answered ok:true while the body moved 0.00 m, because
##      the reader looked only for `forward`/`strafe` and dropped every other
##      word silently. A named direction now folds into the same stick, and a
##      word the driver does not know is a refusal BY NAME.
##   2. `attack` at 50-148 m from the target answered ok:true 30 times, while
##      the combat entry dropped every swing. The verb now asks the same reach
##      the cast asks (the skill's own `range`, else `attack_range`) and
##      refuses by distance.
##   3. `look {yaw: 0.8}` answered a bare ok:true. The wire's unit is
##      milliradians, so that is 0.05 deg -- a real turn a caller could not
##      tell from a no-op. The answer now carries the applied angle in degrees
##      and names the unit.
##
## Round 106 adds the SCROLL leg: a row inside a scrollable body publishes
## `scroll`, the verb moves the same `scroll_vertical` the wheel moves, and the
## answer says where it landed -- so a rig reaches the equipment tab's TABLET
## row (below the fold) and any long list. Red on the old tree: 9 legs.
##
## Plus the world-handle leg: `world:<id>` is the world lane's id, so a world
## act must reach the world lane. The old reader searched the control tab order
## only and called every world handle "gone or disabled"; the refusal now names
## the real cause.
##
## Run: godot --headless --path . --script res://tests/test_agent_verbs.gd
## Exit 0 = every leg held; a failed leg prints [FAIL] and exits 1.

var _pass := 0
var _fail := 0

## Strings that carry a property the driver reads. A GDScript inner class is
## the only way to give a node methods at test time.
class StubBody:
	extends Node3D
	var skillbar: Array = []
	var attack_range: float = 2.5
	var display_name: String = ""
	var virtual_move: Vector2 = Vector2.ZERO
	var last_slot: int = -1
	var applied_look_dx: float = 0.0
	func set_virtual_input(move: Vector2, _sprint: bool = false) -> void:
		virtual_move = move
	func orbit_camera(dx: float, _dy: float) -> void:
		applied_look_dx = dx
	func use_skill(slot: int) -> void:
		last_slot = slot

class StubSkill:
	extends RefCounted
	var range: float = 2.5



func _initialize() -> void:
	print("=== AGENT VERBS: the wire must not lie ===")
	_run.call_deferred()


func _run() -> void:
	var driver = load("res://core/services/agent_driver.gd").new()
	root.add_child(driver)
	# The REAL targeting seat: script mode loads the project's autoloads, so a
	# stub with the same name would be a second source (and the driver would
	# read the real one anyway -- which it did on the first run).
	var tm := root.get_node_or_null("TargetingManager")
	if tm == null:
		print("  VACUOUS: no TargetingManager autoload, attack-range leg not judged")
	else:
		_leg_attack_range(driver, tm)
	_leg_move_words(driver)
	_leg_look_answer(driver)
	_leg_world_handle(driver)
	await _leg_scroll(driver)

	driver.queue_free()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## 1. A named direction moves; an unknown word refuses by name.
func _leg_move_words(driver) -> void:
	var body := StubBody.new()
	var back: Dictionary = driver._verb_move({"back": 1.0}, body)
	_check(bool(back.get("ok", false)), "move {back:1} is accepted", str(back))
	_check(absf(float(back.get("forward", 0.0)) + 1.0) < 0.001,
		"move {back:1} sets the stick BACKWARD (forward -1)", str(back))
	_check(absf(float(body.virtual_move.y) + 1.0) < 0.001,
		"the body's own stick reads -1 forward", str(body.virtual_move))
	var right: Dictionary = driver._verb_move({"right": 1.0}, body)
	_check(absf(float(right.get("strafe", 0.0)) - 1.0) < 0.001,
		"move {right:1} strafes right", str(right))
	var left: Dictionary = driver._verb_move({"left": 2.0}, body)
	_check(absf(float(left.get("strafe", 0.0)) + 2.0) < 0.001,
		"move {left:2} strafes left", str(left))
	var bad: Dictionary = driver._verb_move({"jump": 1.0}, body)
	_check(not bool(bad.get("ok", true)), "an unknown move word is refused", str(bad))
	_check(String(bad.get("reason", "")).contains("jump"),
		"the refusal NAMES the unknown word", String(bad.get("reason", "")))
	body.free()


## 2. A swing beyond the skill's reach is refused with the distance.
func _leg_attack_range(driver, tm) -> void:
	var body := StubBody.new()
	var target := StubBody.new()
	target.name = "FarTarget"
	target.display_name = "Wolf"
	root.add_child(body)
	root.add_child(target)
	var skill := StubSkill.new()
	body.skillbar = [skill]
	body.global_position = Vector3.ZERO
	target.global_position = Vector3(0, 0, -50)
	# The shared seat's own setter, the same call `target` and the HUD use.
	tm.set_target("probe_far_wolf", "type_entity", "Wolf", target.global_position, target, 2, {})

	var far: Dictionary = driver._verb_attack(body, {"skill": 0})
	_check(not bool(far.get("ok", true)), "attack at 50 m does NOT answer ok:true", str(far))
	_check(String(far.get("reason", "")).contains("50.0 m"),
		"the refusal gives the measured distance", String(far.get("reason", "")))
	_check(body.last_slot == -1, "the refused swing never reached use_skill()", str(body.last_slot))

	target.global_position = Vector3(0, 0, -1.5)
	var near: Dictionary = driver._verb_attack(body, {"skill": 0})
	_check(bool(near.get("ok", false)), "attack at 1.5 m is accepted", str(near))
	_check(body.last_slot == 0, "the accepted swing reached use_skill(0)", str(body.last_slot))

	# No authored reach and no target: an ordinary swing into the air stays legal.
	tm.clear_target()
	var air: Dictionary = driver._verb_attack(body, {"skill": 0})
	_check(bool(air.get("ok", false)), "a swing with no target stays ok:true", str(air))
	body.free()
	target.free()


## 3. look answers the angle it applied, in degrees, and names the unit.
func _leg_look_answer(driver) -> void:
	var body := StubBody.new()
	root.add_child(body)
	var small: Dictionary = driver._verb_look({"yaw": 0.8}, body)
	_check(bool(small.get("ok", false)), "look {yaw:0.8} is ok:true", str(small))
	_check(absf(float(small.get("yaw_deg", 99.0)) - rad_to_deg(0.0008)) < 0.001,
		"look reports the applied angle (0.8 mrad = 0.046 deg)", str(small))
	var big: Dictionary = driver._verb_look({"yaw": 900}, body)
	_check(absf(float(big.get("yaw_deg", 0.0)) - 51.566) < 0.01,
		"look {yaw:900} reports 51.6 deg", str(big))
	_check(String(big.get("units", "")) != "", "the answer names the unit", str(big))
	body.free()


## 4. A world handle reaches the WORLD lane, and a dead one is named as such.
func _leg_world_handle(driver) -> void:
	var a11y = root.get_node_or_null("A11yService")
	if a11y == null:
		print("  VACUOUS: no A11yService in this run (script mode), world-handle leg not judged")
		return
	driver.set_enabled(true)
	_check(a11y.has_method("activate_world_id"),
		"A11yService exposes activate_world_id (an act by entity id, not by row)")
	var dead: Dictionary = driver.act("world:no_such_body", {"verb": "activate"})
	_check(not bool(dead.get("ok", true)), "a dead world handle is refused", str(dead))
	var reason := String(dead.get("reason", ""))
	_check(reason.contains("no live body"), "the refusal names the cause (no live body)", reason)
	_check(not reason.contains("gone or disabled"),
		"the refusal no longer merges 'gone' and 'disabled' into one answer", reason)
	var wrong: Dictionary = driver.act("world:no_such_body", {"verb": "explode"})
	_check(not bool(wrong.get("ok", true)), "an unknown verb on a world handle is refused", str(wrong))
	_check(String(wrong.get("reason", "")).contains("explode"),
		"the unknown-verb refusal names the verb", String(wrong.get("reason", "")))


## 5. A row inside a scroll body can be SCROLLED by the wire.
##
## The frame that found this: the equipment tab draws 9 of 16 rows, the TABLET
## is the one item every hero wears, and a rig had no wheel and no finger -- so
## the row was unreachable on the wire while a mouse player reached it in one
## gesture. The verb publishes on the row and moves the SAME `scroll_vertical`
## the wheel moves, and the answer says where it landed (a silent no-op is the
## failure this project keeps paying for).
func _leg_scroll(driver) -> void:
	var a11y = root.get_node_or_null("A11yService")
	if a11y == null:
		print("  VACUOUS: no A11yService in this run, the scroll leg is not judged")
		return
	driver.set_enabled(true)
	# A real body: a 200-tall viewport over 16 rows of 48 (768 of content).
	var box := ScrollContainer.new()
	box.name = "ScrollProbe"
	box.size = Vector2(300, 200)
	box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(box)
	var col := VBoxContainer.new()
	col.name = "ProbeColumn"
	# Zero separation, so the PITCH is the row height and a leg can assert it.
	col.add_theme_constant_override("separation", 0)
	box.add_child(col)
	for i in range(16):
		var b := Button.new()
		b.name = "ProbeRow%d" % i
		b.text = "Probe row %d" % i
		b.custom_minimum_size = Vector2(280, 48)
		col.add_child(b)
	var outside := Button.new()
	outside.name = "ProbeOutside"
	outside.text = "Probe outside"
	root.add_child(outside)
	await process_frame
	await process_frame

	var row_id: String = _handle_of(a11y, "Probe row 0")
	var out_id: String = _handle_of(a11y, "Probe outside")
	_check(row_id != "", "a row inside a scroll body has a handle", row_id)
	_check(_verbs_of(a11y, "Probe row 0").has("scroll"),
		"the row publishes the scroll verb", str(_verbs_of(a11y, "Probe row 0")))
	_check(not _verbs_of(a11y, "Probe outside").has("scroll"),
		"a control outside a scroll body does NOT publish scroll", str(_verbs_of(a11y, "Probe outside")))
	var max_at: int = a11y.scroll_max(box)
	_check(max_at >= 500, "the probe body has travel to scroll (768 content in a 200 viewport)", str(max_at))

	var first: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"notches": 3}})
	_check(bool(first.get("ok", false)), "act scroll {notches:3} is accepted", str(first))
	_check(int(first.get("step", 0)) == 48, "one notch is the row pitch (48 px, not the viewport's fifth)", str(first))
	_check(int(first.get("moved", 0)) == 144, "three notches move three 48 px rows", str(first))
	_check(box.scroll_vertical == 144, "the BODY moved (the wheel's own variable, not a private offset)", str(box.scroll_vertical))
	_check(int(first.get("max", -1)) == max_at, "the answer reports the body's own travel", str(first))

	var end: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"to": "end"}})
	_check(int(end.get("scroll_vertical", -1)) == int(end.get("max", -2)) and bool(end.get("at_end", false)),
		"to:end reaches the end and says so", str(end))
	var again: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"to": "end"}})
	_check(bool(again.get("ok", false)) and int(again.get("moved", -1)) == 0 and bool(again.get("at_end", false)),
		"a second to:end is an honest already-at-the-end (ok, moved 0)", str(again))
	var start: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"to": "start"}})
	_check(int(start.get("scroll_vertical", -1)) == 0 and int(start.get("moved", 0)) < 0,
		"to:start returns to the top", str(start))

	var bad: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"to": "sideways"}})
	_check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")).contains("sideways"),
		"an unknown scroll word is refused and named", str(bad))
	var empty: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {}})
	_check(not bool(empty.get("ok", true)), "scroll with no distance is refused, not a silent success", str(empty))
	# THE DOOR'S OWN SHAPE: fold_act_body SPREADS a dictionary value into args,
	# so the live wire never hands `_act_handle` a `value` dict -- it was the
	# path a unit call could not see, and the first live scroll answered
	# "nothing moved" while the wire looked right. Same body a rig sends.
	var wire: Dictionary = driver.act(row_id, {"verb": "scroll", "value": {"to": "start"}})
	_check(int(wire.get("scroll_vertical", -1)) == 0, "the wire shape reaches the top", str(wire))
	var wire_driver = load("res://core/services/agent_driver.gd")
	var folded: Dictionary = wire_driver.fold_act_body({"id": row_id, "verb": "scroll", "value": {"notches": 2}})
	var via_door: Dictionary = driver.act(String(folded.get("id", "")), folded.get("args", {}))
	_check(bool(via_door.get("ok", false)) and int(via_door.get("moved", 0)) == 96,
		"fold_act_body + act (the door's exact path) moves two rows", str(via_door))
	var nowhere: Dictionary = driver.act(out_id, {"verb": "scroll", "value": {"notches": 1}})
	_check(not bool(nowhere.get("ok", true)), "scroll on a control with no body is refused", str(nowhere))
	_check(String(nowhere.get("reason", "")).contains("verbs: activate"),
		"the refusal names the verbs that handle does have", String(nowhere.get("reason", "")))
	# A TALLER viewport: a fifth of it (80) is bigger than the row (48), which
	# is the case the live equipment list hit -- the fallback won and two
	# notches moved a row and a half. The row pitch must win.
	var tall := ScrollContainer.new()
	tall.name = "ScrollProbeTall"
	tall.size = Vector2(300, 400)
	tall.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(tall)
	var tall_col := VBoxContainer.new()
	tall_col.name = "ProbeTallColumn"
	tall_col.add_theme_constant_override("separation", 0)
	tall.add_child(tall_col)
	for i in range(16):
		var t := Button.new()
		t.name = "ProbeTallRow%d" % i
		t.text = "Probe tall row %d" % i
		t.custom_minimum_size = Vector2(280, 48)
		tall_col.add_child(t)
	await process_frame
	await process_frame
	var tall_id: String = _handle_of(a11y, "Probe tall row 0")
	var tall_scroll: Dictionary = driver.act(tall_id, {"verb": "scroll", "value": {"notches": 2}})
	_check(int(tall_scroll.get("step", 0)) == 48,
		"a tall viewport does not turn one notch into a fifth of it (row pitch wins over 80)", str(tall_scroll))
	_check(int(tall_scroll.get("moved", 0)) == 96, "two notches are two rows here", str(tall_scroll))
	tall.free()
	box.free()
	outside.free()


## The handle a11y published for a label, and the verbs on it. One walk each.
func _handle_of(a11y, label: String) -> String:
	for e in a11y.snapshot():
		if String(e.get("action", "")) == label:
			return String(e.get("id", ""))
	return ""


func _verbs_of(a11y, label: String) -> Array:
	for e in a11y.snapshot():
		if String(e.get("action", "")) == label:
			return e.get("verbs", [])
	return []


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])
