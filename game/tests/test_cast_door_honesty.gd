## test_cast_door_honesty -- a slot the body cannot cast is not offered, and the
## agent's attack verb says what happened.
##
## Round 87 measured two defects on one press path and fixed neither:
##
##   1. THE BAR OFFERED A SKILL THE BODY COULD NOT CAST. A level-1 Warrior's
##      slot 1 is Shield Bash, whose own sentence is "Needs level 10."; the
##      slot's description said so, but the chip stayed a LIVE press. Six casts
##      produced no cast, no damage and no refusal -- the press vanished.
##   2. THE ATTACK VERB ANSWERED ok:true FOR A CAST THAT NEVER STARTED.
##      `AgentDriver._verb_attack` called `player.use_skill(slot)` and returned
##      `{ok: true, reach_m: N}` without reading anything back. Twelve presses
##      answered ok:true and two executed (a 3 s cooldown on sim time).
##
## The two legs are the same law seen from two seats: the skill's own
## `cast_refusal` is the reason, and neither surface may invent another.
##   Leg A (the bar)   -- a refused slot is DISABLED, and the reason it is
##                        disabled is still on the row and the tooltip.
##   Leg B (the verb)  -- a press the law refuses answers ok:false with that
##                        sentence, a ready press answers ok:true, and a refused
##                        press never reaches the body.
##
## Run: godot --headless --path game --script res://tests/test_cast_door_honesty.gd
extends SceneTree

const BAR_SCRIPT := "res://ui/hud/skill_bar.gd"
const DRIVER_SCRIPT := "res://core/services/agent_driver.gd"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## The body the bar draws: the skills, and a record of which index a press asks
## to cast. `use_skill` answers `answer` when the test sets one, which is how a
## body that refuses the press in its own words is staged.
class Body extends Node3D:
	var skillbar: Array = []
	var level: int = 1
	var character_class: String = "human_warrior"
	var current_mana: int = 500
	var current_stamina: int = 500
	var current_health: int = 500
	var last_slot: int = -1
	var answer: Variant = null

	func use_skill(slot: int) -> Variant:
		last_slot = slot
		return answer


## The two skills the bar and the verb both read. `words` is what the skill's
## own law says, so the test never states a reason the game does not own.
class GatedSkill extends RefCounted:
	var skill_id := "human_shield_bash"
	var skill_name := "Shield Bash"
	var cooldown := 0.0
	var remaining := 0.0
	var range := 2.8
	var words := "Needs level 10."

	func _init(refusal: String = "Needs level 10.", left: float = 0.0) -> void:
		words = refusal
		remaining = left

	func get_cooldown_remaining() -> float:
		return remaining

	func cast_refusal(_caster, _target = null) -> String:
		return words

	func can_cast(caster, target = null) -> bool:
		return cast_refusal(caster, target) == ""


class ReadySkill extends RefCounted:
	var skill_id := "human_strike"
	var skill_name := "Strike"
	var cooldown := 3.0
	var remaining := 0.0
	var range := 2.8

	func get_cooldown_remaining() -> float:
		return remaining

	func cast_refusal(_caster, _target = null) -> String:
		return ""

	func can_cast(caster, target = null) -> bool:
		return cast_refusal(caster, target) == ""


func _run() -> void:
	print("=== CAST DOOR HONESTY: a refused press is not a cast ===")
	await _leg_bar_does_not_offer_a_refused_skill()
	await _leg_verb_answers_what_happened()
	await _leg_slot_act_answers_the_cast()
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _stage() -> Control:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = Vector2(1280, 720)
	root.add_child(stage)
	return stage


func _desc(slot: Control) -> String:
	if "accessibility_description" in slot:
		return str(slot.get("accessibility_description"))
	return ""


# == Leg A: the bar ======================================================

## A slot the body cannot cast is DISABLED, not merely dimmed; its reason stays
## on the description and the tooltip, so a reader still learns why.
func _leg_bar_does_not_offer_a_refused_skill() -> void:
	var stage := _stage()
	var body := Body.new()
	body.name = "FakeBody"
	body.add_to_group("players")
	stage.add_child(body)
	var script: Script = load(BAR_SCRIPT)
	_check(script != null, "skill_bar.gd loads")
	if script == null:
		stage.queue_free()
		return
	var bar: Control = script.new()
	bar.name = "SkillBar"
	stage.add_child(bar)
	await process_frame

	var bash := GatedSkill.new("Needs level 10.", 0.0)
	var strike := ReadySkill.new()
	body.skillbar = [bash, strike]
	# The bar's own entry, so the visibility law runs too: a bar with no body
	# hides itself, and a hidden Control's rows never reach the a11y walk.
	bar.set("_body", body)
	bar.call("_refresh")
	await process_frame
	bar.call("_update_readouts", body)
	await process_frame

	var refused: Control = bar.find_child("SkillSlot_0", true, false)
	var ready: Control = bar.find_child("SkillSlot_1", true, false)
	_check(refused != null and ready != null, "both slots are drawn")
	if refused == null or ready == null:
		stage.queue_free()
		return

	# THE DEFECT: on HEAD this slot was enabled, so the press was offered and
	# reached `use_skill`, which dropped it without a word.
	_check(refused is BaseButton and (refused as BaseButton).disabled,
		"a slot whose skill refuses is DISABLED (not offered as a press)",
		"disabled=%s" % str((refused as BaseButton).disabled if refused is BaseButton else "?"))
	_check(ready is BaseButton and not (ready as BaseButton).disabled,
		"a ready slot stays enabled")

	# Disabling must not hide WHY: the skill's own sentence is still the row and
	# the tooltip. This is the same `cast_refusal` answer the cast door gives.
	_check(_desc(refused).contains("Needs level 10"), "the disabled slot still states the reason",
		_desc(refused))
	_check(str(refused.tooltip_text).contains("Needs level 10"),
		"the disabled slot's tooltip states the reason", str(refused.tooltip_text))
	_check(_desc(ready).contains("Ready"), "the ready slot says Ready", _desc(ready))
	_check(not _desc(ready).contains("Needs level"), "the ready slot carries no stale reason",
		_desc(ready))

	# A cooling slot is still a legal press (the cast queues after the clock),
	# so the lock is the REFUSAL, not merely a dimmed chip.
	bash.words = ""
	bash.remaining = 2.0
	bar.call("_update_readouts", body)
	await process_frame
	_check(refused is BaseButton and not (refused as BaseButton).disabled,
		"a cooling slot stays pressable (a cooldown is a wait, not a lock)")
	# Back to the refused state the a11y leg below reads.
	bash.words = "Needs level 10."
	bash.remaining = 0.0
	bar.call("_update_readouts", body)
	await process_frame

	# The a11y row is the surface a screen reader and the agent read. It must
	# still publish the slot, and now report it as disabled.
	var a11y = root.get_node_or_null("A11yService")
	if a11y == null or not a11y.has_method("surface_rows"):
		print("  VACUOUS: no A11yService rows in this run; the row leg is not judged")
	else:
		var found: Dictionary = {}
		for row in a11y.surface_rows():
			# The exact slot row: its `Key` child label carries the same prefix.
			if row is Dictionary and String(row.get("id", "")).ends_with("SkillSlot_0"):
				found = row
		_check(not found.is_empty(), "the a11y walk still publishes the refused slot")
		if not found.is_empty():
			_check(bool(found.get("disabled", false)), "the published row reports it disabled",
				str(found.get("disabled")))
			_check(String(found.get("description", "")).contains("Needs level 10"),
				"the published row still carries the reason", String(found.get("description", "")))
	stage.queue_free()


# == Leg B: the agent's attack verb ======================================

func _verb_attack(driver, body, slot: int) -> Dictionary:
	return driver._verb_attack(body, {"skill": slot})


func _leg_verb_answers_what_happened() -> void:
	var driver = load(DRIVER_SCRIPT).new()
	root.add_child(driver)
	var body := Body.new()
	body.name = "VerbBody"
	root.add_child(body)
	await process_frame

	# A cooling skill: the law's own sentence, not ok:true. (Round 87: twelve
	# presses answered ok:true and two executed.)
	body.skillbar = [GatedSkill.new("Cooling down (3.0 s).", 3.0)]
	var cooling: Dictionary = _verb_attack(driver, body, 0)
	_check(not bool(cooling.get("ok", true)), "a press on a cooling skill is NOT ok:true", str(cooling))
	_check(String(cooling.get("reason", "")).contains("Cooling down"),
		"the refusal is the skill's own sentence", String(cooling.get("reason", "")))
	_check(body.last_slot == -1, "a refused press never reaches use_skill()", str(body.last_slot))

	# A level-gated skill: the same sentence the slot shows.
	body.skillbar = [GatedSkill.new("Needs level 10.", 0.0)]
	var gated: Dictionary = _verb_attack(driver, body, 0)
	_check(not bool(gated.get("ok", true)), "a press on a level-locked skill is NOT ok:true", str(gated))
	_check(String(gated.get("reason", "")) == "Needs level 10.",
		"the refusal is word for word the skill's law", String(gated.get("reason", "")))
	_check(body.last_slot == -1, "the level-locked press never reaches use_skill()", str(body.last_slot))

	# A ready skill: the swing is accepted and the body is asked for that slot.
	body.skillbar = [ReadySkill.new()]
	var ready: Dictionary = _verb_attack(driver, body, 0)
	_check(bool(ready.get("ok", false)), "a ready press answers ok:true", str(ready))
	_check(body.last_slot == 0, "the ready press reaches use_skill(0)", str(body.last_slot))

	# A body that ANSWERS the press is believed: the answer is the refusal.
	var strike: ReadySkill = body.skillbar[0]
	body.answer = "Not enough mana (10 needed)."
	var answered: Dictionary = _verb_attack(driver, body, 0)
	_check(not bool(answered.get("ok", true)), "a body that refuses the press is not ok:true", str(answered))
	_check(String(answered.get("reason", "")).contains("Not enough mana"),
		"the body's own words are carried through", String(answered.get("reason", "")))
	body.answer = null

	# A slot the body does not hold is the cast door's own sentence, never a
	# silent ok:true for an index nothing casts.
	body.skillbar = [strike]
	var missing: Dictionary = _verb_attack(driver, body, 6)
	_check(not bool(missing.get("ok", true)), "a press on a missing slot is NOT ok:true", str(missing))
	_check(String(missing.get("reason", "")) == "You have no skill.",
		"the missing slot answers the cast door's own words", String(missing.get("reason", "")))

	driver.queue_free()
	body.queue_free()


# == Leg C: the skill-slot act =============================================

## The agent door's `act` on a HUD skill slot is a CAST: a body that refuses
## the press (the GCD gate's "You cannot cast right now.") must answer ok:false
## with that sentence, never ok:true (round 125 live: Rally and Regen).
func _leg_slot_act_answers_the_cast() -> void:
	var a11y = root.get_node_or_null("A11yService")
	_check(a11y != null and a11y.has_method("snapshot"), "A11yService present for the slot-act leg")
	if a11y == null or not a11y.has_method("snapshot"):
		return
	var stage := _stage()
	var body := Body.new()
	body.name = "SlotActBody"
	body.add_to_group("players")
	stage.add_child(body)
	var script: Script = load(BAR_SCRIPT)
	_check(script != null, "skill_bar.gd loads for the slot-act leg")
	if script == null:
		stage.queue_free()
		return
	var bar: Control = script.new()
	bar.name = "SkillBar"
	stage.add_child(bar)
	await process_frame
	body.skillbar = [ReadySkill.new()]
	bar.set("_body", body)
	bar.call("_refresh")
	await process_frame
	bar.call("_update_readouts", body)
	await process_frame
	var driver = load(DRIVER_SCRIPT).new()
	root.add_child(driver)
	await process_frame
	var slot_id := ""
	for row in a11y.snapshot(body):
		if row is Dictionary and String(row.get("id", "")).ends_with("SkillSlot_0"):
			slot_id = String(row.get("id", ""))
			break
	_check(slot_id != "", "the skill slot publishes a ui: handle", slot_id)
	if slot_id == "":
		driver.queue_free()
		stage.queue_free()
		return
	# A refused press (the GCD gate): the cast did not start.
	body.answer = "You cannot cast right now."
	body.last_slot = -1
	var refused: Dictionary = driver._act_handle(slot_id, "activate", null, body)
	_check(not bool(refused.get("ok", true)), "a refused slot act is NOT ok:true", str(refused))
	_check(String(refused.get("reason", "")) == "You cannot cast right now.",
		"the slot act carries the body's own refusal sentence", String(refused.get("reason", "")))
	_check(body.last_slot == 0, "the refused act still pressed the slot (the bar's press path ran)",
		str(body.last_slot))
	# A ready press: the cast started and the act answers ok:true.
	body.answer = null
	body.last_slot = -1
	var ready: Dictionary = driver._act_handle(slot_id, "activate", null, body)
	_check(bool(ready.get("ok", false)), "a ready slot act answers ok:true", str(ready))
	_check(body.last_slot == 0, "the ready act pressed slot 0", str(body.last_slot))
	driver.queue_free()
	stage.queue_free()
