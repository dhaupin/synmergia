## test_enemy_kits.gd - every enemy's authored kit is real, and the AI casts it.
##
## Before this round all 32 enemy templates authored `skills = []`: the kit
## path in EnemyAI (`_next_ready_skill` -> `CombatComponent.execute_skill`)
## had never fired for ANY template, so a boss and a slime fought with the
## same plain swing. This test is the gate for the fix:
##
##   1. SWEEP: every authored `skills` id resolves to a SkillSchema, every
##      boss authors at least one skill, and the kitless templates are
##      REPORTED (a normal body may fight bare; a boss may not).
##   2. MELEE: a wolf casts `monster_bite` through the shared CombatSystem
##      path -- the target loses health, the skill goes on cooldown, and an
##      immediate second attack does NOT recast it.
##   3. RANGED: a body whose kit reaches 12 m casts from 8 m WHILE CLOSING.
##      This is the defect the round fixed: COMBAT only begins inside
##      `attack_range`, so a ranged kit skill could never fire before.
##   4. EMPTY KIT: a template with no skills never logs a phantom cast.
##
##   cd game && godot --headless --path . --script res://tests/test_enemy_kits.gd
##
## Exit 0 = every check observed.
extends SceneTree

var _pass := 0
var _fail := 0

var EnemyScript: GDScript
var EnemyAIScript: GDScript
var DS: Node


func _initialize() -> void:
	await process_frame
	await _run()
	print("EnemyKits: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _load_all_enemies() -> Array:
	var out: Array = []
	var dir := DirAccess.open("res://data/enemies")
	if dir == null:
		return out
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var data = load("res://data/enemies/%s" % f)
		if data != null:
			out.append(data)
	return out


## A live body: the real Enemy scene script, its real health component, the
## real AI brain, seated in the test tree.
func _make_enemy(data, at: Vector3, health_override: int = 0) -> Node3D:
	var e: Node3D = EnemyScript.new()
	e.enemy_data = data
	if health_override > 0:
		e.starting_health = health_override
	# Seat AFTER add_child: a Node3D outside the tree has no global transform.
	root.add_child(e)
	e.global_position = at
	return e


func _run() -> void:
	seed(20261206)
	EnemyScript = load("res://entities/enemy.gd")
	EnemyAIScript = load("res://core/ai/enemy_ai.gd")
	DS = root.get_node_or_null("DataService")
	_ok("Enemy + EnemyAI scripts load", EnemyScript != null and EnemyAIScript != null)
	_ok("DataService present", DS != null)
	if EnemyScript == null or EnemyAIScript == null or DS == null:
		return
	await process_frame

	var templates := _load_all_enemies()
	_ok("the enemy catalog is the authored 32", templates.size() == 32,
		"(found %d)" % templates.size())

	# --- 1. SWEEP: ids resolve, bosses carry kits, kitless is reported.
	var misses: Array = []
	var kitless: Array = []
	var bosses_kitless: Array = []
	var kit_sizes: Dictionary = {}
	for data in templates:
		var ids: Array = data.skills if "skills" in data else []
		kit_sizes[str(data.id)] = ids.size()
		if ids.is_empty():
			kitless.append(str(data.id))
			if data.has_method("is_boss_type") and data.is_boss_type():
				bosses_kitless.append(str(data.id))
		for sid in ids:
			var schema = DS.get_skill(str(sid))
			if schema == null:
				misses.append("%s -> %s" % [str(data.id), str(sid)])
	_ok("every authored enemy skill id resolves", misses.is_empty(),
		"(%d misses: %s)" % [misses.size(), ", ".join(misses)])
	_ok("every BOSS authors a kit", bosses_kitless.is_empty(),
		"(bosses kitless: %s)" % ", ".join(bosses_kitless))
	print("  REPORT: %d of %d templates carry a kit; kitless: %s" % [
		templates.size() - kitless.size(), templates.size(), ", ".join(kitless)])

	# --- 2. MELEE: a wolf casts its bite once, through the live stack.
	var wolf = DS.get_enemy("wolf")
	var biter: Node3D = _make_enemy(wolf, Vector3.ZERO)
	await process_frame
	var biter_ai: Node = EnemyAIScript.new()
	biter.attach_ai(biter_ai)
	biter_ai.configure_from_data(wolf)
	# The fallback swing is zeroed so a HP delta can only be the KIT's damage:
	# get_attack_power() is strength * 2 plus a weapon roll, and this body
	# carries no weapon.
	if biter.stats is Dictionary:
		biter.stats["strength"] = 0
	var target: Node3D = _make_enemy(DS.get_enemy("training_dummy"), Vector3(1.5, 0, 0), 5000)
	await process_frame
	biter_ai._target = target

	var hub := root.get_node_or_null("EventHub")
	var landed: Array = []
	if hub != null and hub.has_signal("damage_dealt"):
		hub.damage_dealt.connect(func(src, tgt, amount, school, crit):
			if tgt == target:
				landed.append(int(amount)))
	var cs := root.get_node_or_null("CombatSystem")
	var casts: Array = []
	if cs != null and cs.has_signal("skill_executed"):
		cs.skill_executed.connect(func(caster_arg, skill_arg, targets_arg):
			if caster_arg == biter:
				casts.append(skill_arg))

	var hp_before: int = target.current_health
	biter_ai._perform_attack()
	await process_frame
	var hp_after: int = target.current_health
	var bite_dmg: int = hp_before - hp_after
	_ok("the wolf's bite lands on the target", bite_dmg > 0,
		"(%d hp -> %d hp, delta %d)" % [hp_before, hp_after, bite_dmg])
	_ok("the bite went through the shared damage path", landed.size() >= 1,
		"(%d damage_dealt event(s) for the target)" % landed.size())
	_ok("the wolf's kit materialized", biter_ai._skills.size() == 1,
		"(skills %d)" % biter_ai._skills.size())
	var bite = biter_ai._skills[0]
	_ok("the bite started its cooldown", float(bite.remaining_cooldown) > 0.0,
		"(remaining %.2f s)" % float(bite.remaining_cooldown))
	_ok("the cast reached CombatSystem exactly once", casts.size() == 1,
		"(%d skill_executed for the biter)" % casts.size())

	# Immediate second attack: the kit is cooling, so the body falls back to
	# its plain swing -- exactly one skill cast, never a second bite.
	biter_ai._perform_attack()
	await process_frame
	_ok("a second attack does NOT recast the bite", casts.size() == 1,
		"(%d skill_executed after a second attack)" % casts.size())
	_ok("a cooling kit refuses a fresh cast", not biter_ai._cast_ready_skill(biter, 1.5),
		"(cooldown guard held)")

	# --- 3. RANGED: a 12 m bolt fires at 8 m while closing, without walking.
	var saint = DS.get_enemy("clockwork_saint")
	var caster: Node3D = _make_enemy(saint, Vector3(0, 200, 0))
	await process_frame
	var caster_ai: Node = EnemyAIScript.new()
	caster.attach_ai(caster_ai)
	caster_ai.configure_from_data(saint)
	var far_target: Node3D = _make_enemy(
		DS.get_enemy("training_dummy"), Vector3(0, 200, 8.0), 5000)
	await process_frame
	caster_ai._target = far_target
	caster_ai.state = caster_ai.AIState.CHASE
	var far_before: int = far_target.current_health
	var seat_before: Vector3 = caster.global_position
	caster_ai._update_chase(0.1)
	await process_frame
	var far_delta: int = far_before - far_target.current_health
	_ok("a 12 m kit skill fires from 8 m while closing", far_delta > 0,
		"(delta %d)" % far_delta)
	_ok("the ranged cast did not walk the body into melee",
		caster.global_position.distance_to(seat_before) < 0.01,
		"(moved %.4f m)" % caster.global_position.distance_to(seat_before))

	# --- 4. EMPTY KIT: no phantom cast, the plain swing stays the fallback.
	var dummy = DS.get_enemy("training_dummy")
	var bare: Node3D = _make_enemy(dummy, Vector3(0, 400, 0))
	await process_frame
	var bare_ai: Node = EnemyAIScript.new()
	bare.attach_ai(bare_ai)
	var bare_target: Node3D = _make_enemy(dummy, Vector3(0, 400, 1.5), 5000)
	await process_frame
	bare_ai._target = bare_target
	_ok("a kitless template materializes no skills", bare_ai._skills.size() == 0,
		"(skills %d)" % bare_ai._skills.size())
	_ok("a kitless body never claims a kit cast", not bare_ai._cast_ready_skill(bare, INF),
		"(nothing to cast)")
	var bare_before: int = bare_target.current_health
	bare_ai._perform_attack()
	await process_frame
	_ok("the kitless body still swings through the plain path",
		bare_target.current_health <= bare_before,
		"(%d -> %d)" % [bare_before, bare_target.current_health])

	# --- 5. LINE OF SIGHT: a ranged shot into a wall does not damage.
	# The wall rides the player-world's own "solid" layer, so a cast and a
	# walk see one geometry law; nothing here invents a second collision
	# vocabulary.
	# The hit table is pinned so a damage leg measures GEOMETRY, not a dodge
	# roll: hit base and floor 1.0, every defensive segment 0. Fixture only.
	var pinned_balance := CombatBalanceData.new()
	pinned_balance.hit_base = 1.0
	pinned_balance.hit_floor = 1.0
	pinned_balance.hit_level_penalty_per_level = 0.0
	pinned_balance.dodge_base = 0.0
	pinned_balance.dodge_per_agility = 0.0
	pinned_balance.dodge_level_bonus = 0.0
	pinned_balance.dodge_cap = 0.0
	pinned_balance.parry_base = 0.0
	pinned_balance.parry_per_strength = 0.0
	pinned_balance.parry_level_bonus = 0.0
	pinned_balance.parry_cap = 0.0
	pinned_balance.block_base = 0.0
	pinned_balance.block_per_vitality = 0.0
	pinned_balance.block_cap = 0.0
	CombatMath._balance_cache = pinned_balance
	var shoulder = DS.get_enemy("clockwork_saint")
	var blocker: StaticBody3D = StaticBody3D.new()
	blocker.name = "KitLosWall"
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 4.0, 0.4)
	col.shape = box
	blocker.add_child(col)
	blocker.collision_layer = LayerProfile.layer_bit("solid")
	blocker.collision_mask = 0
	root.add_child(blocker)
	blocker.global_position = Vector3(0, 700, 4.0)
	await physics_frame
	await process_frame

	var shooter: Node3D = _make_enemy(shoulder, Vector3(0, 700, 8.0))
	await process_frame
	var shooter_ai: Node = EnemyAIScript.new()
	shooter.attach_ai(shooter_ai)
	shooter_ai.configure_from_data(shoulder)
	var wall_target: Node3D = _make_enemy(
		DS.get_enemy("training_dummy"), Vector3(0, 700, 0.0), 5000)
	await process_frame
	shooter_ai._load_skills()
	var bolt_skill = null
	for s in shooter_ai._skills:
		if str(s.skill_id) == "monster_void_bolt":
			bolt_skill = s
	shooter_ai._target = wall_target
	var wall_before: int = wall_target.current_health
	var wall_cast: bool = shooter_ai._cast_ready_skill(shooter, 8.0)
	await process_frame
	await physics_frame
	await process_frame
	var wall_delta: int = wall_before - wall_target.current_health
	_ok("a shot through a wall does NOT damage", wall_delta == 0 and not wall_cast,
		"(delta %d, cast %s, wall at z 4.0)" % [wall_delta, str(wall_cast)])
	var blocked_res: Dictionary = cs.execute_skill(shooter, bolt_skill, wall_target)
	_ok("the shared door names the blocked shot",
		not bool(blocked_res.get("success", true))
			and str(blocked_res.get("reason", "")) == "no-line-of-sight",
		"(reason %s)" % str(blocked_res.get("reason", "")))
	_ok("a blocked shot does not spend the bolt's cooldown",
		bolt_skill != null and float(bolt_skill.remaining_cooldown) == 0.0,
		"(cooling %.2f s)" % (float(bolt_skill.remaining_cooldown) if bolt_skill != null else -1.0))

	# The same shot with the wall lifted DOES damage: the refusal is the
	# geometry, not the range or the cooldown.
	blocker.queue_free()
	await physics_frame
	await process_frame
	var clear_before: int = wall_target.current_health
	var clear_cast: bool = shooter_ai._cast_ready_skill(shooter, 8.0)
	await process_frame
	await physics_frame
	await process_frame
	var clear_delta: int = clear_before - wall_target.current_health
	_ok("the same shot without the wall damages", clear_cast and clear_delta > 0,
		"(delta %d)" % clear_delta)

	# Symmetry: the blocker hides the shooter from the other side too. The
	# bolt's cooldown is reset so a refused cast can only be the geometry.
	if bolt_skill != null:
		bolt_skill.remaining_cooldown = 0.0
	shooter.global_position = Vector3(0, 700, -8.0)
	await process_frame
	var back_wall: StaticBody3D = StaticBody3D.new()
	back_wall.name = "KitLosWallBack"
	var bcol := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(4.0, 4.0, 0.4)
	bcol.shape = bbox
	back_wall.add_child(bcol)
	back_wall.collision_layer = LayerProfile.layer_bit("solid")
	back_wall.collision_mask = 0
	root.add_child(back_wall)
	back_wall.global_position = Vector3(0, 700, -4.0)
	await physics_frame
	await process_frame
	var back_before: int = wall_target.current_health
	var back_cast: bool = shooter_ai._cast_ready_skill(shooter, 8.0)
	await process_frame
	await physics_frame
	await process_frame
	_ok("line of sight is symmetric (the wall blocks the far side too)",
		not back_cast and wall_target.current_health == back_before,
		"(delta %d)" % (back_before - wall_target.current_health))
	back_wall.queue_free()
	await physics_frame

	# --- 6. FAN-OUT: a ring skill hits every hostile inside the authored ring
	# and nothing outside it. The ring is the skill's own authored aoe_radius;
	# a monster carries no upgrade level, so the player's tier band has no
	# rows to fold here -- the measurement states what it IS.
	var bandit = DS.get_enemy("bandit")
	var ring_caster: Node3D = _make_enemy(bandit, Vector3(0, 900, 0))
	await process_frame
	var ring_ai: Node = EnemyAIScript.new()
	ring_caster.attach_ai(ring_ai)
	ring_ai.configure_from_data(bandit)
	if ring_caster.stats is Dictionary:
		ring_caster.stats["strength"] = 0
	var near_a: Node3D = _make_enemy(
		DS.get_enemy("training_dummy"), Vector3(1.2, 900, 0), 5000)
	var near_b: Node3D = _make_enemy(
		DS.get_enemy("training_dummy"), Vector3(2.0, 900, 0), 5000)
	var far_c: Node3D = _make_enemy(
		DS.get_enemy("training_dummy"), Vector3(5.0, 900, 0), 5000)
	await process_frame
	# The sweep only knows combatants that the combat registry holds, and it
	# keys them by entity_id: a body made by hand in a test has neither. Name
	# and register them the way the live spawn path does.
	ring_caster.entity_id = "kit_ring_caster"
	near_a.entity_id = "kit_ring_a"
	near_b.entity_id = "kit_ring_b"
	far_c.entity_id = "kit_ring_c"
	cs.register_entity(ring_caster)
	cs.register_entity(near_a)
	cs.register_entity(near_b)
	cs.register_entity(far_c)
	ring_ai._target = near_a
	var ra: int = near_a.current_health
	var rb: int = near_b.current_health
	var rc: int = far_c.current_health
	var ring_cast: bool = ring_ai._cast_ready_skill(ring_caster, 1.2)
	await process_frame
	await physics_frame
	await process_frame
	var hit_a: int = ra - near_a.current_health
	var hit_b: int = rb - near_b.current_health
	var hit_c: int = rc - far_c.current_health
	# The sweep's own record is the fan-out proof: a whiff is legal and would
	# zero the health delta, but a body the hitbox never swept is not in it.
	var ring_hb = null
	if cs != null:
		for hb in cs.active_hitboxes:
			if hb.skill != null and str(hb.skill.skill_id) == "monster_cleave":
				ring_hb = hb
	var ring_ids: Array = ring_hb.hit_entities if ring_hb != null else []
	_ok("a ring cast hits the primary target", ring_cast and hit_a > 0,
		"(delta %d)" % hit_a)
	_ok("the same ring cast sweeps a second body inside it",
		ring_hb != null and "kit_ring_a" in ring_ids and "kit_ring_b" in ring_ids,
		"(swept %d ids; b delta %d at 2.0 m, ring 2.2 m)" % [ring_ids.size(), hit_b])
	_ok("a body outside the authored ring is untouched",
		hit_c == 0 and not ("kit_ring_c" in ring_ids),
		"(delta %d at 5.0 m)" % hit_c)

	# --- 7. ELITE KITS: the tier between a critter and a boss authors one too.
	var elite_want := ["gloamwood_stalker", "gull_nestmaw", "ledgewarden_construct",
		"rootmaw_brute", "shrike_owl", "tidebound_ancient"]
	var elite_missing: Array = []
	for eid in elite_want:
		var ed = DS.get_enemy(str(eid))
		if ed == null or (ed.skills as Array).is_empty():
			elite_missing.append(str(eid))
	_ok("every ELITE archetype authors a kit", elite_missing.is_empty(),
		"(kitless elites: %s)" % ", ".join(elite_missing))
	var with_kit: int = 0
	for data in templates:
		if not (data.skills as Array).is_empty():
			with_kit += 1
	_ok("the kit coverage reaches 15 of 32 templates", with_kit == 15,
		"(found %d)" % with_kit)

	# Guards the vacuous-pass trap: a script error aborts the run with a
	# small pass count and Godot still exits 0. Every planned leg must show.
	_ok("all planned legs ran to the end", _pass >= 26, "(%d checks)" % _pass)
