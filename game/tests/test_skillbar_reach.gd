## test_skillbar_reach.gd -- a level-1 hero can attack, and no slot lies about
## which key casts it.
##
## Two defects met on one bar, both measured before this gate existed.
##
## 1. THE KIT WAS BEHIND THE KEYS. `PlayerBase._setup_starting_skills` loaded
##    the ten general verbs FIRST and the class kit after them, so a Warrior
##    carried 12 skills in the order amplify, bind, purge, rally, recover,
##    regen, shield, slow, sprint, stun, human_shield_bash, human_strike. Keys
##    1-8 (ability_1..ability_8) cast `skillbar[0..7]` in order, so the hero's
##    OWN kit sat on slots 11 and 12 -- past the keys and past the drawn row.
##    A level-1 Warrior could not cast a class skill at all; the round-80 lane
##    found it by failing to start a fight. The class kit now leads the bar.
##
## 2. TWO SLOTS PRINTED A KEY THAT DOES NOT EXIST. `ability_7` and `ability_8`
##    were declared actions with NO key event in the InputMap (measured:
##    physical keycodes 49..54 for 1..6, nothing for 7 and 8), and the bar
##    printed "7" and "8" anyway. The label now follows the BINDING
##    (`slot_has_key`), not the row, and round 82 installed the two missing
##    events from `KeybindLaw` (`InputManager._bind_internal_actions`), so the
##    digits are true again; `test_ability_keys` gates that door.
##
## What is frozen here:
##   Leg 1 -- the body: the class kit leads, every general verb survives, no id
##            is loaded twice.
##   Leg 2 -- the keys: an action with a key casts the slot whose label prints
##            that key, and a slot with no binding prints no number.
##   Leg 3 -- the bar: every loaded skill is DRAWN (eight keyed slots plus a
##            second row named "More Skills"), so nothing is reachable only by
##            a slot index nobody can press.
##   Leg 4 -- the press: each drawn slot casts its own body index, in order.
##
## Run: godot --headless --path game --script res://tests/test_skillbar_reach.gd
extends SceneTree

const PLAYER_BASE := "res://entities/player/player_base.gd"
const SKILL_BAR := "res://ui/hud/skill_bar.gd"
const WARRIOR := "human_warrior"

var _passed: int = 0
var _failed: int = 0
var _bar_script: Script = null


## A body the bar can draw: the skills, and a record of which index a press
## asks to cast. The pools exist so `Skill.cast_refusal` finds real values
## instead of reading a missing property.
class FakeBody extends Node:
	var skillbar: Array = []
	var last_slot: int = -1
	var character_class: String = WARRIOR
	var level: int = 1
	var current_mana: int = 500
	var current_stamina: int = 500
	var current_health: int = 500

	func use_skill(slot: int) -> void:
		last_slot = slot


func _initialize() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _finish() -> void:
	print("=== SKILLBAR REACH RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("SKILLBAR REACH RECEIPT PASSED")
		quit(0)
	else:
		print("SKILLBAR REACH RECEIPT FAILED")
		quit(1)


func _run() -> void:
	print("--- SKILLBAR REACH RECEIPT ---")
	await process_frame
	var ds = root.get_node_or_null("DataService")
	if ds == null:
		_fail("DataService autoload missing")
		_finish()
		return
	var pb_script: Script = load(PLAYER_BASE)
	_bar_script = load(SKILL_BAR)
	_check(pb_script != null, "player_base.gd loads")
	_check(_bar_script != null, "skill_bar.gd loads")
	if pb_script == null or _bar_script == null:
		_finish()
		return

	var body = pb_script.new()
	body.character_class = WARRIOR
	body.call("_setup_starting_skills")
	var skills: Array = body.get("skillbar")
	var ids: Array = _ids_of(skills)

	_leg_body_order(ds, ids)
	_leg_keys(ids)
	await _leg_bar_draws(ids, skills)
	await _leg_press_casts(ids, skills)
	if is_instance_valid(body):
		body.queue_free()
	_finish()


func _ids_of(skills: Array) -> Array:
	var out: Array = []
	for s in skills:
		out.append(str(s.get("skill_id")) if s != null and s is Object else "")
	return out


## Leg 1: the class kit leads, the general pool follows whole, nothing repeats.
func _leg_body_order(ds, ids: Array) -> void:
	var class_data = ds.get_character_class(WARRIOR)
	_check(class_data != null, "the warrior class record resolves")
	if class_data == null:
		return
	var kit: Array = []
	for skill_id: String in class_data.starting_skills:
		kit.append(skill_id)
	var generals: Array = []
	for gschema in ds.get_general_skills():
		generals.append(str(gschema.get("id")))

	_check(not kit.is_empty(), "the warrior authors a starting kit (%s)" % str(kit))
	_check(ids.size() == kit.size() + generals.size(),
		"the bar loads the kit and the general pool (%d = %d + %d)" % [ids.size(), kit.size(), generals.size()])

	# THE DEFECT: pre-fix, slot 1 was general_amplify and the kit sat at index 10.
	var leads := true
	for i in range(kit.size()):
		if i >= ids.size() or ids[i] != kit[i]:
			leads = false
	_check(leads, "the class kit leads the bar (%s vs %s)" % [str(ids.slice(0, kit.size())), str(kit)])
	_check(ids[0] == kit[0], "slot 1 -- the first key -- is the hero's own %s" % str(kit[0]))
	_check(ids.size() >= 1 and _index_of(ids, str(kit[0])) < 8,
		"the kit's first skill sits inside the eight keyed slots")

	var missing: Array = []
	for g in generals:
		if _index_of(ids, str(g)) < 0:
			missing.append(g)
	_check(missing.is_empty(), "every general verb survives the reorder (missing %s)" % str(missing))

	var seen := {}
	var dupes: Array = []
	for id in ids:
		if seen.has(id):
			dupes.append(id)
		seen[id] = true
	_check(dupes.is_empty(), "no skill is loaded twice (%s)" % str(dupes))


func _index_of(ids: Array, wanted: String) -> int:
	for i in range(ids.size()):
		if str(ids[i]) == wanted:
			return i
	return -1


## Leg 2: a printed number means a real key, and that key casts that slot.
func _leg_keys(ids: Array) -> void:
	var keyed: Array = []
	for i in range(8):
		var action := "ability_%d" % (i + 1)
		_check(InputMap.has_action(action), "the action %s exists" % action)
		var has_key: bool = bool(_bar_script.call("slot_has_key", i))
		var real: bool = InputMap.has_action(action) and _action_has_key(action)
		_check(has_key == real, "%s: the bar's key law matches the input map (%s)" % [action, str(real)])
		if has_key:
			keyed.append(i)
	_check(keyed.size() > 0, "at least one slot is keyed (%d of 8)" % keyed.size())
	_check(_bar_script.call("slot_has_key", 9) == false,
		"a slot past the keyed row reports no key (index 9)")
	# Round 82 bound the two slots the table named but the InputMap never
	# received, so slot 7 and slot 8 now print a digit that casts them.
	_check(_bar_script.call("slot_has_key", 6) == true,
		"slot 7 prints a number: ability_7 carries a key event")
	_check(_bar_script.call("slot_has_key", 7) == true,
		"slot 8 prints a number: ability_8 carries a key event")


func _action_has_key(action: String) -> bool:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return true
	return false


func _stage() -> Control:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = Vector2(1280, 720)
	root.add_child(stage)
	return stage


func _bar_over(stage: Control, skills: Array) -> Control:
	var body := FakeBody.new()
	body.name = "FakeBody"
	body.skillbar = skills
	stage.add_child(body)
	var bar: Control = _bar_script.new()
	bar.name = "SkillBar"
	stage.add_child(bar)
	await process_frame
	bar.set("_body", body)
	bar.call("_refresh")
	await process_frame
	return bar


## Leg 3: the bar DRAWS every skill the body carries.
func _leg_bar_draws(ids: Array, skills: Array) -> void:
	var stage := _stage()
	var bar: Control = await _bar_over(stage, skills)
	var slots: Node = bar.get_node_or_null("Panel/Stack/Slots")
	var more: Node = bar.get_node_or_null("Panel/Stack/MoreSkills")
	_check(slots != null, "the keyed row exists (Panel/Stack/Slots)")
	_check(more != null, "the second row exists and is NAMED (Panel/Stack/MoreSkills)")
	if slots == null or more == null:
		stage.queue_free()
		return
	var keyed_count: int = slots.get_child_count()
	var more_count: int = more.get_child_count()
	_check(keyed_count == mini(ids.size(), 8), "the keyed row draws eight slots (%d)" % keyed_count)
	_check(more_count == maxi(0, ids.size() - 8), "the second row draws the rest (%d)" % more_count)
	_check(keyed_count + more_count == ids.size(),
		"every loaded skill is drawn, none hidden (%d of %d)" % [keyed_count + more_count, ids.size()])
	_check(more.visible == (more_count > 0), "the second row is shown only when it holds a skill")

	# A slot's printed number must be the key that actually casts it, and a
	# slot with no binding must print nothing.
	var lies: Array = []
	for i in range(keyed_count):
		var btn: Node = slots.get_child(i)
		var label: Node = btn.get_node_or_null("Key")
		var printed: String = str(label.text) if label != null else "<no label>"
		var want: String = str(i + 1) if bool(_bar_script.call("slot_has_key", i)) else ""
		if printed != want:
			lies.append("%d prints '%s' wants '%s'" % [i, printed, want])
	_check(lies.is_empty(), "every printed number is a real key (%s)" % str(lies))

	var orphan_numbers: Array = []
	for i in range(more_count):
		var btn: Node = more.get_child(i)
		var label: Node = btn.get_node_or_null("Key")
		if label != null and str(label.text) != "":
			orphan_numbers.append(str(label.text))
	_check(orphan_numbers.is_empty(), "a slot on the second row prints no number (%s)" % str(orphan_numbers))
	stage.queue_free()


## Leg 4: a PRESSABLE drawn slot casts its OWN body index, so drawing order is
## cast order -- and a slot the skill's own law refuses does not forward its
## press. Round 87: the level-1 Warrior's slot 1 is Shield Bash, whose sentence
## is "Needs level 10.", and the press reached `use_skill` with nothing to show
## for it. The bar now asks the same sentence it paints, so a refused slot is
## not a silent no-op either.
func _leg_press_casts(ids: Array, skills: Array) -> void:
	var stage := _stage()
	var bar: Control = await _bar_over(stage, skills)
	var body: Node = bar.get("_body")
	var drawn: int = 0
	var expected: int = 0
	var forwarded: Array = []
	for i in range(ids.size()):
		var skill = skills[i] if i < skills.size() else null
		var pressable: bool = str(bar.call("_refusal_words", skill, body)) == ""
		if pressable:
			expected += 1
		if body != null:
			body.set("last_slot", -1)
		bar.call("_on_slot_pressed", i)
		if body != null and int(body.get("last_slot")) == i:
			drawn += 1
			if not pressable:
				forwarded.append(ids[i])
	_check(drawn == expected, "every PRESSABLE slot casts its own index (%d of %d)" % [drawn, expected])
	_check(forwarded.is_empty(), "a refused slot does not forward its press (%s)" % str(forwarded))
	_check(expected > 0, "at least one slot is pressable at level 1 (%d)" % expected)
	# The first pressable slot answers its own body index, so a key and a click
	# reach the same skill.
	var first_press := -1
	for i in range(ids.size()):
		var skill = skills[i] if i < skills.size() else null
		if str(bar.call("_refusal_words", skill, body)) != "":
			continue
		if body != null:
			body.set("last_slot", -1)
		bar.call("_on_slot_pressed", i)
		first_press = int(body.get("last_slot"))
		_check(first_press == i, "slot %d casts body slot %d, which is %s" % [i + 1, i, str(ids[i])])
		break
	_check(first_press >= 0, "a click always reaches a castable skill (first pressable %d)" % first_press)
	# A cast at an index past the body's list is a no-op, never a wrong cast.
	if body != null:
		body.set("last_slot", -1)
		bar.call("_on_slot_pressed", ids.size() + 4)
		_check(int(body.get("last_slot")) != ids.size() + 4,
			"a press past the body's list is dropped by the bar, not passed on")
	stage.queue_free()
