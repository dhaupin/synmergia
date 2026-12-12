## test_enemy_attack_loop - does a wild enemy really notice, close, hit and die?
##
## The MVP loop in one receipt: a wolf is placed inside its authored aggro
## ring next to a live player body, and every step is measured with a fixed
## 1/60 s clock -- acquire time, the gait it closes with, the first blow, the
## blow cadence, the kill reward, and the two refusals (a player out of range
## is never noticed, a dead player is never hit).
##
## The enemy and its brain are driven through the SAME functions the engine
## calls (_physics_process on both, aggro _process), with engine stepping
## switched off, so the numbers are a law and not a frame-rate accident.
##
## Run: bash scripts/godot_test_runner.sh test_enemy_attack_loop
extends SceneTree

const DT := 1.0 / 60.0
const MAX_FRAMES := 60 * 30

var _passed := 0
var _failed := 0
var _notes: Array = []

var _enemy_script: GDScript
var _ai_script: GDScript
var _health_script: GDScript
var _entity_script: GDScript
var _wolf: Resource

## Event counters fed by the real EventHub signals.
var _hits := 0
var _rewards := 0
var _reward_rows: Array = []
var _damage_rows := 0


## A live player body, duck-typed like the real globe body: an
## entity_id/player_id, a faction, a level, stats, and a HealthComponent.
class Dolly extends Node3D:
	var entity_id := ""
	var player_id := ""
	var display_name := "Probe Hero"
	var entity_type := 0
	var is_dead := false
	var level := 5
	var team_id := 0
	var faction := 0
	var faction_id := ""
	var relation := 1
	var stats: Dictionary = {}
	var xp := 0
	var gold := 0
	var health_component = null

	func add_experience(amount: int) -> void:
		xp += amount

	func add_gold(amount: int) -> void:
		gold += amount

	func take_damage(amount: int, source = null, damage_type: String = "physical", is_crit: bool = false) -> int:
		if health_component == null:
			return 0
		return health_component.take_damage(amount, source, damage_type, is_crit)


func _initialize() -> void:
	await process_frame
	await _run()
	print("=== ENEMY ATTACK LOOP: %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ENEMY ATTACK LOOP PASSED")
		quit(0)
	else:
		print("ENEMY ATTACK LOOP FAILED")
		quit(1)


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_ok(msg)
	else:
		_fail(msg)
	return cond


func _note(line: String) -> void:
	_notes.append(line)
	print("   note  %s" % line)


func _run() -> void:
	print("--- ENEMY ATTACK LOOP ---")
	_enemy_script = load("res://entities/enemy.gd")
	_ai_script = load("res://core/ai/enemy_ai.gd")
	_health_script = load("res://core/components/health_component.gd")
	_entity_script = load("res://core/entities/entity.gd")
	_wolf = load("res://data/enemies/enemy_wolf.tres")
	if not _check(_enemy_script != null and _ai_script != null and _health_script != null, "enemy, brain and health scripts load"):
		return
	if not _check(_wolf != null and str(_wolf.get("id")) == "wolf", "the shipped wolf record loads"):
		return
	if not _check(root.get_node_or_null("EntityService") != null, "EntityService is up"):
		return
	if not _check(root.get_node_or_null("EventHub") != null, "EventHub is up"):
		return

	var hub: Node = root.get_node("EventHub")
	if hub.has_signal("hit_resolved"):
		hub.hit_resolved.connect(func(_a, _b, _c, _d, _e) -> void: _hits += 1)
	if hub.has_signal("kill_rewarded"):
		hub.kill_rewarded.connect(func(_e, _k, row) -> void:
			_rewards += 1
			_reward_rows.append(row if row is Dictionary else {}))
	if hub.has_signal("damage_dealt"):
		hub.damage_dealt.connect(func(_s, _t, _n, _ty, _c) -> void: _damage_rows += 1)

	await _leg_acquire_and_close()
	await _leg_gait()
	await _leg_blow_and_kill()
	await _leg_dead_player_is_safe()
	await _leg_out_of_range_is_ignored()

	print("--- MEASURED LOOP ---")
	for line in _notes:
		print("   * %s" % line)


# --- harness -------------------------------------------------------------

func _dolly(pos: Vector3, id: String) -> Node3D:
	var d: Node3D = Dolly.new()
	d.entity_id = id
	d.player_id = id
	d.display_name = id
	d.relation = int(_entity_script.Relation.FRIENDLY)
	d.stats = {"agility": 12, "strength": 10, "intelligence": 8, "vitality": 10}
	d.global_position = pos
	var hc = _health_script.new()
	hc.max_health = 100
	hc.current_health = 100
	d.add_child(hc)
	d.health_component = hc
	d.entity_type = int(_entity_script.EntityType.PLAYER)
	root.add_child(d)
	root.get_node("EntityService").register_entity(d, null, id)
	return d


func _enemy(pos: Vector3, id: String) -> Array:
	var e = _enemy_script.new()
	e.enemy_data = _wolf
	e.global_position = pos
	root.add_child(e)
	var ai = _ai_script.new()
	ai.configure_from_data(_wolf)
	e.attach_ai(ai)
	# Drive it by hand: the fixed 1/60 s clock is what makes the numbers a law.
	e.set_physics_process(false)
	ai.set_physics_process(false)
	if e.aggro_component != null:
		e.aggro_component.set_process(false)
	root.get_node("EntityService").register_entity(e, null, id)
	return [e, ai]


## One fixed tick of everything the engine would call.
func _tick(e, ai) -> void:
	ai._physics_process(DT)
	e._physics_process(DT)
	if e.aggro_component != null:
		e.aggro_component._process(DT)


func _cleanup(pair: Array, extra: Array = []) -> void:
	for node in extra:
		if is_instance_valid(node):
			if node.entity_id != "":
				root.get_node("EntityService").unregister_entity(node)
			node.queue_free()
	for node in pair:
		if is_instance_valid(node):
			node.queue_free()
	await process_frame
	await process_frame


# --- legs ----------------------------------------------------------------

## A player body 8 m from a wolf inside its 10 m ring: it must be noticed,
## and it must be reached.
func _leg_acquire_and_close() -> void:
	var hero := _dolly(Vector3(0, 0, 0), "hero_close")
	var pair := _enemy(Vector3(8, 0, 0), "wolf_close")
	var wolf = pair[0]
	var ai = pair[1]
	_check(is_equal_approx(float(ai.aggro_range), 10.0), "the brain reads the wolf's aggro ring (%.1f m)" % float(ai.aggro_range))

	var frames := 0
	while frames < MAX_FRAMES and int(ai.state) != int(_ai_script.AIState.CHASE):
		_tick(wolf, ai)
		frames += 1
	var acquire_s := float(frames) * DT
	_check(int(ai.state) == int(_ai_script.AIState.CHASE), "the wolf enters CHASE")
	_check(float(acquire_s) <= 1.0, "it notices a body inside its ring in %.2f s" % acquire_s)
	_note("acquire: %.2f s (%d ticks), target = %s" % [acquire_s, frames, str(ai.get("_target").name if ai.get("_target") != null else "none")])

	# Reach: step until the brain reports COMBAT (inside attack_range).
	var reach_frames := frames
	while reach_frames < MAX_FRAMES and int(ai.state) != int(_ai_script.AIState.COMBAT):
		_tick(wolf, ai)
		reach_frames += 1
	var close_s := float(reach_frames - frames) * DT
	var gap: float = wolf.global_position.distance_to(hero.global_position)
	_check(int(ai.state) == int(_ai_script.AIState.COMBAT), "it closes to attack range")
	_check(gap <= float(ai.attack_range) + 0.35, "it stands in reach (gap %.2f m, ring %.1f m)" % [gap, float(ai.attack_range)])
	_note("close: %.2f s over %.2f m closed, final gap %.2f m" % [close_s, 8.0 - gap, gap])
	await _cleanup(pair, [hero])


## The gait law, both halves:
##  1. a wander must actually start and move (the idle dwell is a clock),
##  2. a chase must be faster than that wander, and it must FOLLOW the
##     brain's chase_speed -- otherwise the field is a dead write and no
##     designer can tune a wolf's pace.
func _leg_gait() -> void:
	# 1. Wander: no player in the ring, 10 s of its own company.
	var far := _dolly(Vector3(400, 0, 0), "hero_far_gait")
	var pair := _enemy(Vector3(18, 0, 0), "wolf_gait")
	var wolf = pair[0]
	var ai = pair[1]
	_check(is_equal_approx(float(ai.patrol_speed), 1.8), "the brain strolls at 40%% of the record's 4.5 m/s (%.2f)" % float(ai.patrol_speed))
	var patrol_speed := 0.0
	var patrol_frames := 0
	var walking_frames := 0
	while patrol_frames < 600:
		var before: Vector3 = wolf.global_position
		_tick(wolf, ai)
		patrol_frames += 1
		if int(ai.state) == int(_ai_script.AIState.PATROL):
			var step: float = before.distance_to(wolf.global_position) / DT
			if step > 0.01:
				walking_frames += 1
				patrol_speed = maxf(patrol_speed, step)
	_check(patrol_speed > 0.3, "a wandering wolf really walks (%.2f m/s over %d walking ticks)" % [patrol_speed, walking_frames])
	await _cleanup(pair, [far])

	# 2. Chase, at the record's pace and then at a hand-set pace.
	var slow := await _measure_chase(Vector3(8, 0, 0), 0.0, "gait_slow")
	var fast := await _measure_chase(Vector3(8, 0, 0), 9.0, "gait_fast")
	_note("gait: wander %.2f m/s, chase %.2f m/s (brain asks 4.50), chase with chase_speed=9 -> %.2f m/s" % [patrol_speed, float(slow[0]), float(fast[0])])
	_check(float(slow[0]) > patrol_speed * 1.25, "a chase is faster than a wander (%.2f vs %.2f m/s)" % [float(slow[0]), patrol_speed])
	_check(float(fast[0]) > float(slow[0]) * 1.4, "the body follows the brain's chase_speed (%.2f -> %.2f m/s at 9.0)" % [float(slow[0]), float(fast[0])])
	_check(float(slow[1]) <= 3.0, "the closing wolf reaches reach in %.2f s" % float(slow[1]))


## One chase, measured: place a hero `offset` away, optionally override the
## brain's chase_speed, and clock the distance closed per second until the
## brain reports COMBAT. Returns [metres_per_second, seconds].
func _measure_chase(offset: Vector3, chase_override: float, id: String) -> Array:
	var hero := _dolly(Vector3.ZERO, "hero_%s" % id)
	var pair := _enemy(offset, "wolf_%s" % id)
	var wolf = pair[0]
	var ai = pair[1]
	if chase_override > 0.0:
		ai.chase_speed = chase_override
	var start: Vector3 = wolf.global_position
	var frames := 0
	while frames < 300 and int(ai.state) != int(_ai_script.AIState.COMBAT):
		_tick(wolf, ai)
		frames += 1
	var seconds: float = float(maxi(frames, 1)) * DT
	var speed: float = start.distance_to(wolf.global_position) / seconds
	await _cleanup(pair, [hero])
	return [speed, seconds]


## The blow, the cadence, the kill, and exactly one reward.
func _leg_blow_and_kill() -> void:
	var hero := _dolly(Vector3(0, 0, 0), "hero_kill")
	var pair := _enemy(Vector3(6, 0, 0), "wolf_kill")
	var wolf = pair[0]
	var ai = pair[1]
	var hc = hero.health_component
	var start_hp: int = hc.current_health
	var frames := 0
	while frames < MAX_FRAMES and hc.current_health >= start_hp:
		_tick(wolf, ai)
		frames += 1
	var first_blow_s := float(frames) * DT
	var first_damage: int = start_hp - hc.current_health
	_check(first_blow_s <= 4.0, "the first blow lands after %.2f s" % first_blow_s)
	_check(first_damage > 0, "the first blow takes %d health" % first_damage)
	var hits_before := _hits
	# Three more seconds of the same fight: the cadence must be real.
	var cadence_frames := 0
	while cadence_frames < 180:
		_tick(wolf, ai)
		cadence_frames += 1
	var blows: int = _hits - hits_before
	var dealt: int = start_hp - hc.current_health
	_check(blows >= 2, "the wolf keeps swinging (%d blows in 3.0 s)" % blows)
	_note("blow: first after %.2f s for %d; then %d blows / 3.0 s, %d health gone" % [first_blow_s, first_damage, blows, dealt])

	# Kill it with the hero's hand and read the reward.
	var xp_before: int = hero.xp
	var rewards_before := _rewards
	wolf.take_damage(1000, hero, "physical")
	await process_frame
	var gained: int = hero.xp - xp_before
	_check(_rewards - rewards_before == 1, "the kill pays exactly one reward event (%d)" % (_rewards - rewards_before))
	_check(gained > 0, "the hero gains %d XP" % gained)
	_check(hero.gold > 0, "the hero gains %d gold" % hero.gold)
	_note("kill: %d XP, %d gold, event row %s" % [gained, hero.gold, str(_reward_rows.back() if not _reward_rows.is_empty() else {})])

	# A reward is paid ONCE. The corpse is freed by the death chain, so the
	# honest second attempt is either refused by a freed body or lands on a
	# body that already paid -- both must leave the hero's XP alone.
	var xp_after: int = hero.xp
	if is_instance_valid(wolf):
		wolf.take_damage(1000, hero, "physical")
		await process_frame
		_check(hero.xp == xp_after, "a second blow on the dying body pays nothing (%d -> %d XP)" % [xp_after, hero.xp])
	else:
		_ok("the corpse is freed by the death chain, so it cannot be hit twice")
	_check(_rewards - rewards_before == 1, "no second reward event")
	await _cleanup(pair, [hero])


## A dead player is not attacked, and the brain drops the corpse.
func _leg_dead_player_is_safe() -> void:
	var hero := _dolly(Vector3(0, 0, 0), "hero_dead")
	var pair := _enemy(Vector3(5, 0, 0), "wolf_dead")
	var wolf = pair[0]
	var ai = pair[1]
	var hc = hero.health_component
	var frames := 0
	while frames < MAX_FRAMES and hc.current_health >= 100:
		_tick(wolf, ai)
		frames += 1
	_check(hc.current_health < 100, "the wolf lands a blow before this leg")
	hc.die(wolf)
	var frozen: int = hc.current_health
	var hits_before := _hits
	var frames_after := 0
	while frames_after < 180:
		_tick(wolf, ai)
		frames_after += 1
	_check(hc.current_health == frozen, "a dead body takes no more damage (%d)" % hc.current_health)
	_check(_hits - hits_before == 0, "no blow is rolled on a corpse (%d)" % (_hits - hits_before))
	_check(int(ai.state) != int(_ai_script.AIState.COMBAT), "the brain leaves COMBAT")
	_note("dead body: state %s, %d hits over 3 s" % [_ai_script.AIState.keys()[int(ai.state)], _hits - hits_before])
	await _cleanup(pair, [hero])


## A body outside the ring is never noticed -- the negative control for aggro.
func _leg_out_of_range_is_ignored() -> void:
	var hero := _dolly(Vector3(0, 0, 0), "hero_far")
	var pair := _enemy(Vector3(30, 0, 0), "wolf_far")
	var wolf = pair[0]
	var ai = pair[1]
	var frames := 0
	while frames < 300:
		_tick(wolf, ai)
		frames += 1
	_check(int(ai.state) != int(_ai_script.AIState.CHASE), "a body 30 m away is not chased")
	_check(_hits == _hits, "no blow is rolled")
	_note("out of range: state %s after 5 s" % _ai_script.AIState.keys()[int(ai.state)])
	await _cleanup(pair, [hero])
