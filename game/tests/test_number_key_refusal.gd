## test_number_key_refusal -- a NUMBER KEY on a refused slot says why.
##
## Measured before this round: the skill bar DISABLES a slot the law refuses
## (round 88) and the agent's attack verb asks `Skill.cast_refusal` before it
## presses (round 88), but the keyboard path does `player.use_skill(slot)`
## directly -- and `PlayerBase.use_skill` returned NOTHING and dropped the press
## without a word. So a level-1 Warrior pressing key 1 (Shield Bash, "Needs
## level 10.") got no cast, no damage, no log row and no sentence: the third
## door was the one that stayed mute.
##
## The legs grade the DOOR, not a copy of it:
##   1. a level-locked slot ANSWERS with the skill's own sentence and emits
##      `CombatSystem.skill_refused` exactly once, so the bridge's existing
##      listener writes the row, plays the buzz and speaks the line
##   2. a cooling slot answers with its cooldown sentence (same one signal)
##   3. a ready slot is NOT refused -- the press reaches the cast entry point
##   4. the KEYBOARD path (`_on_player_input("ability_1", ...)`) gets the same
##      answer, because that is the caller the defect was measured on
##
## The ready leg grades FORWARDING, not damage: a swing's number is
## `test_hit_table` / `test_combat_pipeline` territory, and this file would
## otherwise need the net and the world to stand up.
extends SceneTree

const PB := preload("res://entities/player/player_base.gd")
const GP := preload("res://entities/globe_player.gd")
const SkillScript := preload("res://core/combat/skill.gd")

var _pass: int = 0
var _fail: int = 0
var _door: Node = null
var _signals: Array = []


## A cast entry point that RECORDS the press instead of resolving it.
class RecordingComponent extends Node:
	var casts: Array = []

	func can_use_skill(_skill) -> bool:
		return true

	func execute_skill(skill, _target = null, _ground: Vector3 = Vector3.ZERO) -> bool:
		casts.append(skill)
		return true


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


## The one signal shape: (caster, skill, code, message). Recorded so a leg can
## name BOTH what was said and how many times.
func _on_refused(caster, skill, code: String, message: String) -> void:
	_signals.append({"caster": caster, "skill": skill, "code": code, "message": message})


func _run() -> void:
	print("=== NUMBER KEY REFUSAL: a refused press says why ===")
	_door = root.get_node_or_null("CombatSystem")
	if not _check(_door != null and _door.has_signal("skill_refused"),
			"CombatSystem carries skill_refused"):
		_finish()
		return
	_door.skill_refused.connect(_on_refused)
	await _leg_level_locked()
	await _leg_cooling()
	await _leg_ready_forwards()
	await _leg_keyboard_path()
	_door.skill_refused.disconnect(_on_refused)
	_finish()


func _finish() -> void:
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## A real Skill record: the sentence must come from the shipped law, not from
## this file. `cast_refusal` reads cooldown BEFORE level, so a leg that means
## "level" leaves the cooldown at 0.
func _skill(skill_id: String, required_level: int, cooling: float) -> Skill:
	var sk: Skill = SkillScript.new()
	sk.skill_id = skill_id
	sk.skill_name = skill_id
	sk.required_level = required_level
	sk.remaining_cooldown = cooling
	sk.cooldown = 3.0
	sk.range = 2.8
	return sk


## A real player body with its real combat component (the GCD gate) and its real
## health surface, so `cast_refusal`'s death law is asked, not mocked.
func _body(skills: Array) -> Node:
	var body: Node = PB.new()
	body._ensure_health_component()
	body._ensure_effect_stack(true)
	body.level = 1
	body.skillbar = skills
	return body


func _leg_level_locked() -> void:
	var body := _body([_skill("skill_shield_bash", 10, 0.0)])
	var answer: Variant = body.call("use_skill", 0)
	_check(str(answer) == "Needs level 10.",
		"a level-locked key answers the skill's own sentence", str(answer))
	_check(_signals.size() == 1,
		"the refused key emits skill_refused ONCE", str(_signals.size()))
	if not _signals.is_empty():
		_check(str(_signals[0].get("message", "")) == "Needs level 10.",
			"the emitted sentence is the one the player reads",
			str(_signals[0].get("message", "")))
		_check(_signals[0].get("caster", null) == body,
			"the refusal names the caster that pressed")
	body.free()


func _leg_cooling() -> void:
	_signals.clear()
	var body := _body([_skill("skill_strike", 1, 3.0)])
	var answer: Variant = body.call("use_skill", 0)
	_check(str(answer) == "Cooling down (3.0 s)",
		"a cooling key answers its cooldown sentence", str(answer))
	_check(_signals.size() == 1,
		"a cooling key emits skill_refused ONCE", str(_signals.size()))
	body.free()


func _leg_ready_forwards() -> void:
	_signals.clear()
	var body := _body([_skill("skill_strike", 1, 0.0)])
	var recorder := RecordingComponent.new()
	body.add_child(recorder)
	body.combat_component = recorder
	var answer: Variant = body.call("use_skill", 0)
	_check(str(answer) == "", "a ready key is not refused", str(answer))
	_check(_signals.is_empty(),
		"a ready key emits no refusal", str(_signals.size()))
	_check(recorder.casts.size() == 1,
		"a ready key reaches the cast entry point", str(recorder.casts.size()))
	body.free()


func _leg_keyboard_path() -> void:
	_signals.clear()
	var body: Node = GP.new()
	body._ensure_health_component()
	body._ensure_effect_stack(true)
	body.level = 1
	body.skillbar = [_skill("skill_shield_bash", 10, 0.0)]
	body.is_local_player = true
	body.call("_on_player_input", "ability_1", true)
	_check(_signals.size() == 1,
		"key 1 on a locked slot emits one refusal", str(_signals.size()))
	if not _signals.is_empty():
		_check(str(_signals[0].get("message", "")) == "Needs level 10.",
			"key 1 speaks the level sentence",
			str(_signals[0].get("message", "")))
	body.free()
