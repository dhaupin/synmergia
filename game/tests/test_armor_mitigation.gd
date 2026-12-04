## test_armor_mitigation.gd - the armor floor, and where a targetless swing goes.
##
## Covers:
##   1. CombatMath.calculate_mitigation: no armor is no mitigation, real armor
##      is partial and never zero, an absurd armor value CLAMPS (never
##      inverts, never heals), and more armor is never more damage.
##   2. The real receiver: two live Enemy bodies (the class the game spawns,
##      the same take_damage pipeline a player hit reaches at its terminal
##      receiver) -- the armored one loses less health than the bare one and
##      still loses SOME.
##   3. The placement law behind play_full_flow's "0 dmg through armor": a
##      targetless hitbox is centred on Skill.body_facing(caster), so a body
##      standing in front is swept and a body 90 degrees off is not. The old
##      probe placed its dummy at world -Z and swung at the body's facing,
##      which on the globe are different directions.
##
## No engine window, no pixels: these are numbers off the real code.
## Exit 0 = all pass.

extends SceneTree

const CombatMathScript = preload("res://core/services/combat_math.gd")
const SkillScript = preload("res://core/combat/skill.gd")
const DUMMY_PATH := "res://data/enemies/enemy_training_dummy.tres"

var _probe_seq := 0
var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("  ArmorMitigation: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  [PASS] %s %s" % [label, detail])
	else:
		_fail += 1
		print("  [FAIL] %s %s" % [label, detail])


## One enemy body on the training-dummy template, with the armor value we
## want to fight. Built from the authored record, not a hand-made fixture,
## so the receiver path is the shipped one.
func _make_enemy(armor: float) -> Node:
	var data = load(DUMMY_PATH).duplicate()
	if data == null:
		return null
	data.armor = armor
	# load() at runtime, not preload: a preload of this script resolves the
	# GameLog autoload identifier at PARSE time, which fails under
	# --script (the documented trap) and silently hands back no class.
	var enemy_script = load("res://entities/enemy.gd")
	if enemy_script == null:
		return null
	var e = enemy_script.new()
	e.enemy_data = data
	e.team_id = 0
	# A unique id, because CombatSystem.registered_entities is keyed by it:
	# two bodies left at "" collapse into one registry entry and the hitbox
	# sweep can only ever see the last one. (That is how this gate first
	# failed to hit the body standing in front of it.)
	_probe_seq += 1
	e.entity_id = "armor_probe_%d" % _probe_seq
	root.add_child(e)
	return e


func _run() -> void:
	# --- 1. the mitigation matrix ---------------------------------------
	var bare: int = CombatMathScript.calculate_mitigation(100, 0.0, 1, 1)
	var plated: int = CombatMathScript.calculate_mitigation(100, 25.0, 1, 1)
	var absurd: int = CombatMathScript.calculate_mitigation(100, 1000000000.0, 1, 1)
	_ok(bare == 100, "no armor is no mitigation", "(%d of 100)" % bare)
	_ok(plated > 0, "a real armor value never zeroes a landed hit", "(%d of 100)" % plated)
	_ok(plated < bare, "armor actually mitigates", "(%d < %d)" % [plated, bare])
	_ok(absurd >= 1, "absurd armor still chips, never reaches immunity", "(%d of 100)" % absurd)
	_ok(absurd <= plated, "absurd armor is clamped toward zero, not inverted",
		"(%d <= %d)" % [absurd, plated])
	var ladder: Array = [0.0, 5.0, 25.0, 100.0, 10000.0]
	var last: int = 1 << 30
	var climbs: bool = true
	for armor in ladder:
		var applied: int = CombatMathScript.calculate_mitigation(100, armor, 1, 1)
		if applied > last:
			climbs = false
		if applied < 1:
			climbs = false
		last = applied
	_ok(climbs, "more armor never means more damage, and nothing lands below 1")

	# --- 2. the real receiver -------------------------------------------
	var bare_body := _make_enemy(0.0)
	var plated_body := _make_enemy(25.0)
	_ok(bare_body != null and plated_body != null, "two live enemy bodies built from the template")
	if bare_body == null or plated_body == null:
		return
	await process_frame
	var bare_hp: int = bare_body.health_component.current_health
	var plated_hp: int = plated_body.health_component.current_health
	# The caster is a real combatant so CombatMath reads a level off it (the
	# world level law is part of this pipeline); the bodies are peers.
	bare_body.take_damage(100, plated_body, "physical", false)
	plated_body.take_damage(100, bare_body, "physical", false)
	var bare_lost: int = bare_hp - bare_body.health_component.current_health
	var plated_lost: int = plated_hp - plated_body.health_component.current_health
	_ok(bare_lost > 0, "the bare body takes real damage", "(%d lost)" % bare_lost)
	_ok(plated_lost > 0, "the armored body still takes real damage", "(%d lost)" % plated_lost)
	_ok(plated_lost < bare_lost, "armor is what makes the difference",
		"(%d < %d)" % [plated_lost, bare_lost])

	# --- 3. where a targetless swing goes -------------------------------
	var cs = root.get_node_or_null("CombatSystem")
	_ok(cs != null, "CombatSystem is up")
	if cs == null:
		return
	var caster := _make_enemy(0.0)
	if caster == null:
		_ok(false, "caster body built")
		return
	caster.global_position = Vector3(0, 0, 0)
	caster.rotation = Vector3.ZERO
	var front := _make_enemy(25.0)
	var side := _make_enemy(25.0)
	if front == null or side == null:
		_ok(false, "target bodies built")
		return
	var facing: Vector3 = SkillScript.body_facing(caster)
	_ok(facing != Vector3.ZERO, "the body has a facing", "(%s)" % str(facing))
	var side_dir: Vector3 = facing.cross(SkillScript.body_up(caster)).normalized()
	front.global_position = caster.global_position + facing * 1.0
	side.global_position = caster.global_position + side_dir * 1.0
	for e in [caster, front, side]:
		cs.register_entity(e)
	await process_frame
	var front_hp: int = front.health_component.current_health
	var side_hp: int = side.health_component.current_health
	var skill = SkillScript.new()
	skill.skill_name = "Strike"
	skill.skill_type = SkillScript.SkillType.MELEE
	skill.damage = 20
	skill.mana_cost = 0
	skill.cast_time = 0.0
	skill.cooldown = 0.0
	skill.animation_duration = 0.4
	skill.range = 2.5
	skill.hitbox_size = 1.5
	# Ten swings, not one: the hit table can roll a miss, and a gate that
	# flakes on a dodge is worse than no gate. The SIDE body must never be
	# hit by any of them, which is the placement half of the claim.
	for i in range(10):
		cs.create_hitbox(caster, skill, null, Vector3.ZERO)
		cs._process_hitboxes(0.016)
		await process_frame
	var front_lost: int = front_hp - front.health_component.current_health
	var side_lost: int = side_hp - side.health_component.current_health
	_ok(front_lost > 0, "a targetless swing lands on the body it faces",
		"(%d dmg over 10 swings, of %d hp)" % [front_lost, front_hp])
	_ok(side_lost == 0, "and never on the body 90 degrees off the facing",
		"(%d dmg)" % side_lost)
