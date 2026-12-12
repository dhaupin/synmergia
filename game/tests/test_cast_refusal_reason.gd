## test_cast_refusal_reason.gd - the cast gate answers in words.
##
## A skill used to answer only true/false, so a HUD could say "you cannot cast
## this now" and never why. One law now answers: `Skill.cast_refusal(caster,
## target)` returns "" for a legal cast and a short sentence otherwise, and
## `can_cast` is a thin read of it. This gate pins every reason by name, the
## agreement between the two answers over the WHOLE shipped catalog, the
## target-shaped answers that only exist when a body is in hand, and the two
## cast doors of CombatSystem (code + words + one signal emission).
##
##   bash scripts/godot_test_runner.sh test_cast_refusal_reason
##
## Exit 0 = all pass.
extends SceneTree

const SkillScript = preload("res://core/combat/skill.gd")

var _pass := 0
var _fail := 0


class Body extends Node3D:
	var entity_id := "cast_probe_body"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 100
	var current_stamina := 100.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	func get_attack_power() -> int:
		return 0
	func get_spell_power() -> int:
		return 0
	func get_healing_power() -> int:
		return 0


class Stun extends Resource:
	func allows_casting() -> bool:
		return false


func _initialize() -> void:
	await process_frame
	await _run()
	print("CastRefusalReason: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _fresh() -> Skill:
	var sk := SkillScript.new()
	sk.skill_id = "cast_probe_skill"
	return sk


func _run() -> void:
	# --- 1. A legal cast answers nothing, and both readings agree -----------
	var body := Body.new()
	root.add_child(body)
	await process_frame
	var plain := _fresh()
	_assert(plain.cast_refusal(body) == "", "a legal cast answers the empty string")
	_assert(plain.can_cast(body), "and can_cast says yes")

	# --- 2. Cooldown ------------------------------------------------------
	var cooling := _fresh()
	cooling.remaining_cooldown = 2.34
	var w := cooling.cast_refusal(body)
	_assert(w.begins_with("Cooling down ("), "a cooling skill says so: %s" % w)
	_assert(w.ends_with(" s)"), "and names its unit: %s" % w)
	_assert(not w.contains("(0.0 s)"), "the words never round a running cooldown to zero: %s" % w)
	_assert(not cooling.can_cast(body), "can_cast agrees with the words")
	cooling.remaining_cooldown = 0.0

	# --- 3. Costs ---------------------------------------------------------
	var mana := _fresh()
	mana.mana_cost = 10
	body.current_mana = 5
	_assert(mana.cast_refusal(body) == "Not enough mana (10 needed).",
		"mana refused by name: %s" % mana.cast_refusal(body))
	body.current_mana = 100
	_assert(mana.cast_refusal(body) == "", "the same skill is legal with the mana")

	var stam := _fresh()
	stam.stamina_cost = 8.0
	body.current_stamina = 3.0
	_assert(stam.cast_refusal(body) == "Not enough stamina (8 needed).",
		"stamina refused by name: %s" % stam.cast_refusal(body))
	body.current_stamina = 100.0

	var life := _fresh()
	life.health_cost = 20
	body.current_health = 10
	_assert(life.cast_refusal(body) == "Not enough health (20 needed).",
		"health cost refused by name: %s" % life.cast_refusal(body))
	body.current_health = 100

	# --- 4. Level, class, role -------------------------------------------
	var gated := _fresh()
	gated.required_level = 5
	_assert(gated.cast_refusal(body) == "Needs level 5.", "level refused by number: %s" % gated.cast_refusal(body))
	body.level = 5
	_assert(gated.cast_refusal(body) == "", "the same skill is legal at that level")
	body.level = 1

	var owned := _fresh()
	owned.required_class = "akkan_attacker"
	_assert(owned.cast_refusal(body) == "Not for your class.", "class refused by name: %s" % owned.cast_refusal(body))

	var role := _fresh()
	role.required_role = 5
	_assert(role.cast_refusal(body) == "Not for your class family.",
		"role refused by name: %s" % role.cast_refusal(body))

	# --- 5. Crowd control -------------------------------------------------
	var stunned := _fresh()
	body.status_effects = [Stun.new()]
	_assert(stunned.cast_refusal(body) == "You cannot cast right now.",
		"a controlled caster is refused: %s" % stunned.cast_refusal(body))
	body.status_effects = []

	# --- 6. No body -------------------------------------------------------
	_assert(plain.cast_refusal(null) == "You have no body.", "a null caster gets words, not a crash")
	_assert(not plain.can_cast(null), "and can_cast refuses it")

	# --- 7. Target-shaped answers exist only when a body is in hand -------
	var far := Body.new()
	far.entity_id = "cast_probe_far"
	root.add_child(far)
	far.global_position = Vector3(20, 0, 0)
	await process_frame
	var shot := _fresh()
	shot.range = 5.0
	_assert(shot.cast_refusal(body) == "", "no target in hand: the range rule does not apply (same rules as before)")
	_assert(shot.can_cast(body), "and can_cast still says yes")
	var out := shot.cast_refusal(body, far)
	_assert(out.begins_with("Out of range ("), "a far target is out of range: %s" % out)
	_assert(not shot.can_cast(body, far), "can_cast with the same target agrees")

	far.global_position = Vector3(2, 0, 0)
	_assert(shot.cast_refusal(body, far) == "", "the same target in reach is legal")
	_assert(shot.cast_refusal(body, body) == "", "a self target is never out of range")

	var selfish := _fresh()
	selfish.target_type = SkillScript.TargetType.SELF
	_assert(selfish.cast_refusal(body, far) == "This skill is for you only.",
		"a self-only skill refuses a foreign target by name: %s" % selfish.cast_refusal(body, far))

	# --- 8. The doctrine: two answers, one law ----------------------------
	var solo := _fresh()
	solo.remaining_cooldown = 0.5
	_assert(solo.can_cast(body) == (solo.cast_refusal(body) == ""),
		"can_cast is a thin read of cast_refusal (cooling)")
	solo.remaining_cooldown = 0.0

	# --- 9. Every shipped skill: the two answers agree -------------------
	var ds := root.get_node_or_null("DataService")
	_assert(ds != null, "DataService is present")
	if ds != null:
		var schemas: Array = ds.get_all_skills()
		_assert(schemas.size() > 50, "the shipped catalog is loaded (%d skills)" % schemas.size())
		var shapes: Array = []
		shapes.append(_shape("human_warrior", 1, 0, 100))
		shapes.append(_shape("human_warrior", 40, 10000, 100))
		shapes.append(_shape("akkan_seer", 40, 0, 100))
		var disagreements := 0
		var refused := 0
		var legal := 0
		for schema in schemas:
			var runtime: Skill = SkillScript.from_schema(schema)
			for caster in shapes:
				var words: String = runtime.cast_refusal(caster)
				var allowed: bool = runtime.can_cast(caster)
				if allowed != (words == ""):
					disagreements += 1
					print("  MISMATCH %s (%s): can_cast=%s words=%s" % [runtime.skill_id,
						caster.character_class, str(allowed), words])
				if words == "":
					legal += 1
				else:
					refused += 1
		_assert(disagreements == 0, "no shipped skill disagrees with its own gate (%d disagreements)" % disagreements)
		_assert(refused > 0 and legal > 0, "the sweep met both answers (%d refused, %d legal)" % [refused, legal])

	# --- 10. Both cast doors speak ---------------------------------------
	var cs := root.get_node_or_null("CombatSystem")
	_assert(cs != null, "CombatSystem is present")
	if cs != null:
		var spoken: Array = []
		var listener := func(_caster, _skill, code, message): spoken.append([code, message])
		cs.skill_refused.connect(listener)
		var blocker := _fresh()
		blocker.skill_type = SkillScript.SkillType.MELEE
		blocker.damage = 0
		blocker.remaining_cooldown = 3.0
		var door: Dictionary = cs.execute_skill(body, blocker)
		_assert(not bool(door.get("success", true)), "a refused local cast does not succeed")
		_assert(str(door.get("reason", "")) == "cannot_cast", "the stable code is unchanged: %s" % str(door.get("reason", "")))
		_assert(str(door.get("refusal", "")).begins_with("Cooling down ("),
			"the door carries the words: %s" % str(door.get("refusal", "")))
		_assert(spoken.size() == 1, "one refusal, one signal (%d)" % spoken.size())
		if spoken.size() == 1:
			_assert(str(spoken[0][1]) == str(door.get("refusal", "")),
				"the signal says the same words as the return")
		var host: Dictionary = cs.apply_authoritative(body, blocker)
		_assert(str(host.get("refusal", "")).begins_with("Cooling down ("),
			"the authority door speaks too: %s" % str(host.get("refusal", "")))
		cs.skill_refused.disconnect(listener)

		var ok := _fresh()
		ok.skill_type = SkillScript.SkillType.MELEE
		ok.damage = 0
		var good: Dictionary = cs.execute_skill(body, ok)
		_assert(bool(good.get("success", false)), "a legal cast still lands")
		_assert(not good.has("refusal"), "a legal cast carries no refusal key")

	# --- 11. Negative control: one body, one reason ----------------------
	var rich := _shape("human_warrior", 40, 10000, 100)
	var classed := _fresh()
	classed.required_class = "akkan_attacker"
	_assert(classed.can_cast(rich) == false, "a rich body still fails the class gate")
	_assert(classed.cast_refusal(rich) == "Not for your class.",
		"and it is refused for its class, not for a cost it can pay: %s" % classed.cast_refusal(rich))

	body.queue_free()
	far.queue_free()


## A body of the given shape, outside the tree: the gate reads properties only.
func _shape(class_id: String, lvl: int, mana: int, hp: int) -> Body:
	var b := Body.new()
	b.entity_id = "shape_%s_%d" % [class_id, lvl]
	b.character_class = class_id
	b.level = lvl
	b.current_mana = mana
	b.current_stamina = 1000.0
	b.current_health = hp
	return b


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  PASS: %s" % msg)
	else:
		_fail += 1
		print("  FAIL: %s" % msg)
