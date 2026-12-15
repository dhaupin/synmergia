## test_skill_cooldown_live.gd - a learned upgrade must change the cast, and
## the cooldown must stay on the instance the caller (and the HUD) holds.
##
## Two defects met here. `CombatComponent._apply_skill_upgrade_deltas` looked
## for `upgradable`/`id` on the LIVE Skill, which has neither (`skill_id`
## only), so it returned the same instance and every Skill Academy upgrade was
## inert at cast time: an upgraded Shield Toss still cooled 8.0 s, not the
## authored 0.9x of 7.2 s. And once the walk does return a copy, a cast that
## runs on that copy starts its cooldown THERE: the tracked, ticking, HUD-read
## instance stays at 0.0 and the skill is free to spam.
##
##   cd game && godot --headless --path . --script res://tests/test_skill_cooldown_live.gd
##
## Exit 0 = all pass.
extends SceneTree

const SkillScript = preload("res://core/combat/skill.gd")
const CombatComponentScript = preload("res://core/components/combat_component.gd")

## A real record with upgrade_tiers (cooldown_mult 0.9 at level 2).
const RECORD_ID := "human_shield_toss"

var _pass := 0
var _fail := 0
var _emitted: Array = []


class FakeCharacter extends Resource:
	var levels: Dictionary = {}
	func set_level(skill_id: String, level: int) -> void:
		levels[skill_id] = level
	func get_skill_upgrade_level(skill_id: String) -> int:
		return int(levels.get(skill_id, 0))


class Caster extends Node3D:
	var entity_id := "cooldown_live_caster"
	var level := 60
	var character_class := "human_guardian"
	var current_mana := 500
	var current_stamina := 500.0
	var current_health := 500
	var stats := {}
	func get_attack_power() -> int:
		return 100
	func get_spell_power() -> int:
		return 100
	func get_healing_power() -> int:
		return 100


func _initialize() -> void:
	await process_frame
	await _run()
	print("SkillCooldownLive: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var gm = root.get_node_or_null("GameManager")
	var cs = root.get_node_or_null("CombatSystem")
	_assert(ds != null and gm != null and cs != null, "DataService, GameManager and CombatSystem are up")
	if ds == null or gm == null or cs == null:
		return

	var record = ds.get_skill(RECORD_ID)
	_assert(record != null, "the shipped record %s resolves" % RECORD_ID)
	if record == null:
		return

	var caster := Caster.new()
	root.add_child(caster)
	var cc = CombatComponentScript.new()
	caster.add_child(cc)
	await process_frame
	cc.skill_finished.connect(func(skill): _emitted.append(skill))

	# --- 1. Baseline: no learned level -> the authored cooldown -------------
	var live = SkillScript.from_schema(record)
	_assert(is_equal_approx(float(live.cooldown), 8.0), "Shield Toss is authored 8.0 s (%.2f)" % float(live.cooldown))
	cc.gcd_remaining = 0.0
	_assert(cc.execute_skill(live), "the un-upgraded cast lands")
	var authored_cd: float = float(live.remaining_cooldown)
	# The caster's own cooldown reduction (a DD goodie) shaves every cooldown at
	# the one set point, so the baseline is measured, never assumed.
	_assert(authored_cd > 0.0 and authored_cd <= 8.0,
		"with no learned level the cooldown is the authored 8.0 s less the caster's reduction (%.3f)" % authored_cd)
	_assert(not cc.can_use_skill(live), "the component refuses a second use while it cools")

	# --- 2. One learned level (2): the upgrade really applies ---------------
	var fake := FakeCharacter.new()
	fake.set_level(RECORD_ID, 2)
	gm.selected_character_data = fake
	var upgraded = SkillScript.from_schema(record)
	cc.gcd_remaining = 0.0
	_emitted.clear()
	_assert(cc.execute_skill(upgraded), "the upgraded cast lands")
	var deltas: Dictionary = record.get_upgrade_deltas(2)
	var expected_cd: float = authored_cd * float(deltas.get("cooldown_mult", 1.0))
	var got_cd: float = float(upgraded.remaining_cooldown)
	_assert(absf(got_cd - expected_cd) <= 0.05,
		"the level-2 cooldown is the upgraded %.2f s, held by the CALLER's instance (got %.3f)" % [expected_cd, got_cd])
	_assert(got_cd > 0.0 and got_cd < authored_cd,
		"the upgrade shortened the cooldown below the baseline %.2f s (%.3f)" % [authored_cd, got_cd])
	_assert(not cc.can_use_skill(upgraded), "the upgraded instance is refused while it cools")
	_assert(cs._cooling_skills.has(upgraded),
		"the caller's instance is the one CombatSystem ticks (no ghost copy)")
	_assert(_emitted.size() == 1, "one cast, one skill_finished (got %d)" % _emitted.size())
	if _emitted.size() == 1:
		var fired = _emitted[0]
		var expected_range: float = 15.0 * float(deltas.get("range_mult", 1.0))
		_assert(absf(float(fired.range) - expected_range) <= 0.05,
			"the fired copy carries the upgraded range %.2f m (got %.2f)" % [expected_range, float(fired.range)])
		_assert(int(fired.upgrade_level) == 2, "the fired copy is marked level 2 (%d)" % int(fired.upgrade_level))

	# The instance the bar reads must come off cooldown on its own clock.
	var before: float = float(upgraded.remaining_cooldown)
	await physics_frame
	await physics_frame
	_assert(float(upgraded.remaining_cooldown) < before,
		"the caller's cooldown ticks down (%.3f -> %.3f)" % [before, float(upgraded.remaining_cooldown)])

	# --- 3. A CHANNEL cast with a charge window -----------------------------
	# The charge walk duplicates the skill too, so the same law must hold.
	var channelled = SkillScript.new()
	channelled.skill_id = "cooldown_live_channel"
	channelled.skill_type = SkillScript.SkillType.CHANNEL
	channelled.cooldown = 2.0
	channelled.cast_time = 0.05
	channelled.charge_time_max = 0.5
	channelled.damage = 10
	cc.gcd_remaining = 0.0
	_assert(cc.execute_skill(channelled), "the channel cast starts")
	var cooled := await _wait_for_cooldown(channelled, 1.0)
	_assert(cooled, "the channelled instance cools after the cast finishes (%.3f s)" % float(channelled.remaining_cooldown))
	_assert(float(channelled.remaining_cooldown) > 0.0,
		"the cooldown did not land on a throwaway charge copy")

	# --- 4. Negative control: no authored cooldown, two casts in a row ------
	var free_skill = SkillScript.new()
	free_skill.skill_id = "cooldown_live_free"
	free_skill.skill_type = SkillScript.SkillType.INSTANT
	free_skill.cooldown = 0.0
	free_skill.cast_time = 0.0
	cc.gcd_remaining = 0.0
	_assert(cc.execute_skill(free_skill), "a skill with no cooldown casts once")
	cc.gcd_remaining = 0.0
	_assert(cc.execute_skill(free_skill), "and again straight away")
	_assert(is_zero_approx(float(free_skill.remaining_cooldown)), "a zero-cooldown skill stays at 0.0 s")

	gm.selected_character_data = null
	caster.queue_free()


## Poll physics frames until the instance's cooldown starts, or the limit runs out.
func _wait_for_cooldown(skill, limit_s: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(limit_s * 1000.0):
		if float(skill.remaining_cooldown) > 0.0:
			return true
		await physics_frame
	return float(skill.remaining_cooldown) > 0.0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  PASS: %s" % msg)
	else:
		_fail += 1
		print("  FAIL: %s" % msg)
