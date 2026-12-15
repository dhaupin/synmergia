## test_revive_cast_law.gd - a corpse may not cast, and revive still works.
##
## `cast_refusal` (core/combat/skill.gd) used to judge cooldown, costs, level,
## class and range but never DEATH, so the skill bar, a tooltip and the AI could
## call a corpse's skill castable while the cast door refused it. The death law
## now sits at the TOP of `cast_refusal` and asks the door's own
## `CombatSystem.dead_refusal`, so there is one answer in one place.
##
## The risk of that law is a skill authored to be cast BY a dead body (a
## self-revive). This gate measures the shipped catalog instead of assuming:
##
##   - every shipped revive skill is cast by a LIVE body at another body,
##   - a dead caster is refused with the door's own words, on both doors,
##   - the dead answer wins over a cooling answer (the order of the law),
##   - `can_cast` never disagrees with `cast_refusal` (whole catalog, two
##     caster shapes),
##   - negative controls: a live body and a bare probe (no health surface)
##     still cast, and a null caster keeps its own words.
##
##   bash scripts/godot_test_runner.sh test_revive_cast_law
##
## Exit 0 = all pass.
extends SceneTree

const SkillScript = preload("res://core/combat/skill.gd")

var _pass := 0
var _fail := 0


## A player-shaped live body: `is_dead()` on the body itself.
class Body extends Node3D:
	var entity_id := "revive_probe"
	var display_name := "Revive Probe"
	var level := 20
	var character_class := "human_cleric"
	var current_mana := 10000
	var current_stamina := 10000.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	var downed := false
	var health_component = null
	func is_dead() -> bool:
		return downed


## A bare probe: no health surface at all. Must stay castable.
class PlainBody extends Node3D:
	var entity_id := "revive_probe_plain"
	var level := 20
	var character_class := "human_cleric"
	var current_mana := 10000
	var current_stamina := 10000.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}


## An entity-shaped ally: `is_alive()` is the method, `is_dead` a field.
class Ally extends Node3D:
	var entity_id := "revive_ally"
	var health := 0
	var is_dead := true
	func is_alive() -> bool:
		return health > 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("ReviveCastLaw: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: ", label)
	else:
		_fail += 1
		push_error("FAIL: " + label)


func _fresh() -> Skill:
	var sk := SkillScript.new()
	sk.skill_id = "revive_probe_skill"
	sk.skill_type = SkillScript.SkillType.MELEE
	sk.range = 5.0
	sk.damage = 0
	return sk


func _run() -> void:
	var door := root.get_node_or_null("CombatSystem")
	_assert(door != null, "CombatSystem is present")
	var ds := root.get_node_or_null("DataService")
	_assert(ds != null, "DataService is present")
	if door == null or ds == null:
		return

	var ally := Ally.new()
	ally.position = Vector3(5, 0, 0)
	root.add_child(ally)

	var dead := Body.new()
	dead.downed = true
	root.add_child(dead)

	var live := Body.new()
	root.add_child(live)
	await process_frame

	# --- 1. The dead answer is the door's own answer ---------------------
	var plain := _fresh()
	var dead_words: String = plain.cast_refusal(dead)
	var door_words: String = str(door.dead_refusal(dead))
	_assert(dead_words != "", "a corpse is refused by cast_refusal: '%s'" % dead_words)
	_assert(dead_words == door_words,
		"cast_refusal asks the door instead of copying it: '%s' == '%s'" % [dead_words, door_words])
	_assert(not plain.can_cast(dead), "can_cast agrees: a corpse cannot cast")

	# --- 2. Death wins over a cooling answer (the order of the law) -----
	var cooling := _fresh()
	cooling.remaining_cooldown = 3.0
	var cooling_words: String = cooling.cast_refusal(dead)
	_assert(cooling_words == door_words,
		"a cooling corpse hears the death words, not the cooldown: '%s'" % cooling_words)
	_assert(str(cooling.cast_refusal(live)).begins_with("Cooling down ("),
		"a cooling live body still hears the cooldown")

	# --- 3. Both doors agree with the law -------------------------------
	var spoken: Array = []
	var listener := func(_c, _s, code, message): spoken.append([code, message])
	door.skill_refused.connect(listener)
	var local: Dictionary = door.execute_skill(dead, _fresh(), ally)
	_assert(not bool(local.get("success", true)), "the local door refuses a corpse")
	_assert(str(local.get("reason", "")) == "dead", "the local door answers the dead code: %s" % str(local.get("reason", "")))
	_assert(str(local.get("refusal", "")) == dead_words, "the local door speaks the law's words")
	var host: Dictionary = door.apply_authoritative(dead, _fresh(), ally)
	_assert(not bool(host.get("success", true)), "the authority door refuses a corpse")
	_assert(str(host.get("refusal", "")) == dead_words, "the authority door speaks the same words")
	_assert(spoken.size() == 2, "each door signals one refusal (%d)" % spoken.size())
	door.skill_refused.disconnect(listener)

	# --- 4. The revive inventory, measured from the shipped data --------
	var revive_ids: Array = []
	var revive_live_legal := 0
	var revive_dead_refused := 0
	var revive_targets_other := 0
	for schema in ds.get_all_skills():
		if schema == null:
			continue
		var runtime: Skill = SkillScript.from_schema(schema)
		if not runtime.is_revive:
			continue
		revive_ids.append(runtime.skill_id)
		# A live body of the authored class and level, in range of a dead ally.
		var caster := Body.new()
		caster.character_class = runtime.required_class if runtime.required_class != "" else "human_cleric"
		caster.level = maxi(runtime.required_level, 1)
		root.add_child(caster)
		var target := Ally.new()
		target.position = Vector3(3, 0, 0)
		root.add_child(target)
		await process_frame
		var live_words: String = runtime.cast_refusal(caster, target)
		if live_words == "":
			revive_live_legal += 1
		else:
			print("  revive refused for a LIVE %s: %s -> %s" % [caster.character_class, runtime.skill_id, live_words])
		# The same revive skill, asked of a corpse: refused (no shipped skill
		# is authored for a dead caster).
		var corpse_words: String = runtime.cast_refusal(dead, target)
		if corpse_words == door_words:
			revive_dead_refused += 1
		# Revive reaches ANOTHER body, never the caster itself.
		if runtime.target_type != SkillScript.TargetType.SELF:
			revive_targets_other += 1
		caster.queue_free()
		target.queue_free()

	_assert(revive_ids.size() >= 3, "the catalog carries revive skills (%d: %s)" % [revive_ids.size(), str(revive_ids)])
	_assert(revive_live_legal == revive_ids.size(),
		"every revive skill still casts for a live body (%d of %d)" % [revive_live_legal, revive_ids.size()])
	_assert(revive_dead_refused == revive_ids.size(),
		"no revive skill is authored for a dead caster (%d of %d refused)" % [revive_dead_refused, revive_ids.size()])
	_assert(revive_targets_other == revive_ids.size(),
		"every revive skill reaches another body, not the caster (%d of %d)" % [revive_targets_other, revive_ids.size()])

	# --- 5. Whole-catalog agreement, live and dead ----------------------
	var disagreements := 0
	var dead_legal := 0
	var live_legal := 0
	for schema in ds.get_all_skills():
		if schema == null:
			continue
		var runtime: Skill = SkillScript.from_schema(schema)
		for body in [live, dead]:
			var words: String = runtime.cast_refusal(body)
			if runtime.can_cast(body) != (words == ""):
				disagreements += 1
				print("  MISMATCH %s: can_cast=%s words=%s" % [runtime.skill_id, str(runtime.can_cast(body)), words])
			if words == "":
				if body == dead:
					dead_legal += 1
				else:
					live_legal += 1
	_assert(disagreements == 0, "can_cast never disagrees with cast_refusal (%d disagreements)" % disagreements)
	_assert(dead_legal == 0, "no shipped skill admits a dead caster (%d legal)" % dead_legal)
	_assert(live_legal > 0, "the live sweep met a legal skill (%d legal)" % live_legal)

	# --- 6. Negative controls -------------------------------------------
	var bare := _fresh()
	_assert(bare.cast_refusal(PlainBody.new()) == "", "a body with no health surface is not banned")
	_assert(bare.cast_refusal(null) == "You have no body.", "a null caster keeps its own words")
	var ok := _fresh()
	_assert(ok.cast_refusal(live) == "", "a live body with an ordinary skill is legal")
	_assert(ok.cast_refusal(live, ally) == "", "a live body at a target in range is legal")

	# A body whose ONLY health surface is a stopped component is a corpse too
	# (the door's duck-typing falls through is_dead/is_alive to the component).
	var heart := ComponentBody.new()
	heart.health_component = _StoppedHeart.new()
	root.add_child(heart)
	await process_frame
	_assert(bare.cast_refusal(heart) == door_words,
		"a stopped health component is refused with the same words: '%s'" % bare.cast_refusal(heart))
	# The negative control: the same component still beating stays castable.
	heart.health_component.stopped = false
	_assert(bare.cast_refusal(heart) == "", "a beating health component stays castable")


## A body with no `is_dead`/`is_alive` of its own -- only a component.
class ComponentBody extends Node3D:
	var entity_id := "revive_probe_component"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 10000
	var current_stamina := 10000.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	var health_component = null


class _StoppedHeart extends Resource:
	var stopped := true
	func is_dead() -> bool:
		return stopped
