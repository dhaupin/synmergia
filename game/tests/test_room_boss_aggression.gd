## test_room_boss_aggression -- a room's boss engages the body its room seats.
##
## Measured live (rounds 134-135): a level-10 hero pressed Join on Gloamwood
## Depths and stood at the room's landing 7.27-7.47 m from The Clockwork Saint.
## Round 135 recorded that the boss never closed and never swung. The same
## live lane measured the opposite in round 136 (the boss closed 7 -> 3 m and
## killed the hero), so this gate measures the whole chain through the real
## doors: a real globe, a real player body, the dungeon front door, the room's
## own boss and its own brain.
##
## Legs:
##   A  the services, the globe and the player body load
##   B  the front door seats the hero in a room with its boss on its slot
##   C  the boss's own filter accepts the seated hero (space, faction, sanctuary)
##   D  the brain leaves IDLE and engages (CHASE or COMBAT)
##   E  the boss closes the gap or reaches its own swing range
##   F  a swing LANDS: the hero loses health (the blow's measured size printed)
##   G  after a kill the boss goes home, then re-acquires the respawned hero
##   H  a boss in RETURN that is struck engages at once (it used to be blind)
##   I  fails-first control: a body outside the room is still refused
##
## Run: godot --headless --path game --script res://tests/test_room_boss_aggression.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const HOME_ZONE: String = "zone_starter_plains"
const OPEN_WORLD_M: float = 20000.0
const HERO_LEVEL: int = 10
const SETTLE_FRAMES: int = 40
## Two seconds of the room's own physics (60 Hz): the brain gets a full IDLE
## pass and, at 3.0 m/s, enough time to show it is closing.
const ENGAGE_FRAMES: int = 120
## A swing after the entry shield is gone (the boss walks 3 m, swings at 0.6/s).
const SWING_FRAMES: int = 240
## Home again after a kill, then back at the respawned hero.
const RETURN_FRAMES: int = 240
## The respawn's own settle (the pattern P8e-2 uses: two seconds of physics).
const LANDING_FRAMES: int = 120

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	var ins = root.get_node_or_null("InstanceService")
	var df = root.get_node_or_null("DeathFeatures")
	var rs = root.get_node_or_null("RespawnService")
	var clock = root.get_node_or_null("RespawnClock")
	var boot = load("res://tests/support/globe_boot.gd")
	var GP: GDScript = load("res://entities/globe_player.gd")
	var ready_ok: bool = zm != null and es != null and svc != null and ds != null \
		and ins != null and df != null and rs != null and clock != null \
		and boot != null and GP != null
	_check("A the services, the globe boot and the player body load", ready_ok,
		"zones=%s entities=%s spawn=%s data=%s instances=%s death=%s respawn=%s clock=%s boot=%s player=%s" % [
			str(zm != null), str(es != null), str(svc != null), str(ds != null),
			str(ins != null), str(df != null), str(rs != null), str(clock != null),
			str(boot != null), str(GP != null)])
	if not ready_ok:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	if zone == null:
		_check("A-2 the dungeon record resolves", false, ZONE)
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("A-3 the globe boots", false, "res://scenes/worlds/globe_world.tscn")
		_finish()
		return

	var hero: Node3D = GP.new()
	hero.name = "AggroHero"
	hero.entity_id = "aggro_hero"
	hero.display_name = "AggroHero"
	hero.level = HERO_LEVEL
	globe.add_child(hero)
	await process_frame
	es.register_entity(hero, null, str(hero.entity_id))
	var hero_id: String = str(hero.entity_id)
	var home_zone = zm.get_zone(HOME_ZONE)
	if home_zone == null:
		home_zone = ds.get_zone(HOME_ZONE)
	hero.global_position = Vector3(200.0, 0.0, 200.0)
	if home_zone != null:
		zm.entity_enter_zone(hero, home_zone)
	for _i in range(SETTLE_FRAMES):
		await physics_frame

	var joined: Dictionary = ins.join_dungeon(hero, ZONE)
	var room: String = str(joined.get("instance_id", ""))
	var seated: bool = bool(joined.get("capacity_ok")) and room != "" \
		and str(zm.get_entity_zone_id(hero)) == room \
		and bool(hero.get("planar_seat"))
	var boss = svc.get_instance_boss(room) if room != "" else null
	var ai = boss.get("_ai") if boss != null else null
	_check("B the front door seats the hero in a room with its boss on its slot",
		seated and boss != null and ai != null,
		"joined=%s room='%s' zone='%s' planar_seat=%s boss=%s ai=%s at %s" % [
			str(bool(joined.get("capacity_ok"))), room, str(zm.get_entity_zone_id(hero)),
			str(hero.get("planar_seat")), str(boss != null), str(ai != null),
			str(hero.global_position)])
	if not seated or boss == null or ai == null:
		await _teardown(globe, hero, room, zm, es, boot)
		_finish()
		return

	var gap0: float = boss.global_position.distance_to(hero.global_position)
	var same: bool = zm.same_space(boss, hero)
	var hostile: bool = es.is_enemy(boss, hero)
	var sanct: bool = bool(ai._is_target_in_spawn_sanctuary(hero))
	var valid: bool = bool(ai._is_valid_target(hero))
	var nearby: Array = EntityInterest.query_players(boss.global_position, float(ai.aggro_range))
	print("  DIAG room '%s' boss '%s' at %s, hero '%s' at %s, gap %.2f m" % [
		room, str(zm.get_entity_zone_id(boss)), str(boss.global_position),
		str(zm.get_entity_zone_id(hero)), str(hero.global_position), gap0])
	print("  DIAG aggro=%.1f attack=%.1f chase=%.1f same_space=%s is_enemy=%s sanctuary=%s valid=%s query_players=%d state=%s target=%s" % [
		float(ai.aggro_range), float(ai.attack_range), float(ai.chase_range),
		str(same), str(hostile), str(sanct), str(valid), nearby.size(),
		str(int(ai.state)), str(ai._target != null)])
	print("  DIAG room anchors spawn_points=%s bind=%s -> nearest %.2f m; sanctuary radius %.0f m" % [
		str(zone.spawn_points) if "spawn_points" in zone else "none",
		str(zone.bind_point) if "bind_point" in zone else "none",
		_anchor_gap(hero, zone), float(ai.SPAWN_SANCTUARY_RADIUS)])

	_check("C the room boss's own filter accepts the hero its room seats", valid,
		"same_space=%s is_enemy=%s sanctuary=%s gap %.2f m" % [
			str(same), str(hostile), str(sanct), gap0])
	if not valid:
		await _teardown(globe, hero, room, zm, es, boot)
		_finish()
		return

	var states: Dictionary = {}
	var min_gap: float = gap0
	for _i in range(ENGAGE_FRAMES):
		await physics_frame
		if ai._target != null and is_instance_valid(ai._target):
			states[int(ai.state)] = true
			min_gap = minf(min_gap, boss.global_position.distance_to(hero.global_position))
	var engaged: bool = states.has(int(ai.AIState.CHASE)) or states.has(int(ai.AIState.COMBAT))
	_check("D the boss leaves IDLE and engages the body in its room", engaged,
		"states seen %s, final state %s, target %s, gap %.2f -> %.2f m" % [
			str(states.keys()), str(int(ai.state)), str(ai._target != null),
			gap0, min_gap])
	_check("E the boss closes the gap or reaches its own swing range",
		engaged and (min_gap < gap0 - 0.5 or min_gap <= float(ai.attack_range) + 0.1),
		"gap %.2f -> %.2f m (attack range %.2f m), state %s" % [
			gap0, min_gap, float(ai.attack_range), str(int(ai.state))])

	# -- F. the blow lands ------------------------------------------------
	# A room's grace blocks every hit for 10 s; the gate lifts the shield to
	# measure the SWING itself (not the shield) and gives the body a pool big
	# enough to read the blow's size instead of dying to it.
	df.remove_invincibility(hero_id, "test_room_boss_aggression")
	var pool = hero.health_component
	if pool != null:
		pool.max_health = 50000
		pool.current_health = 50000
	hero.max_health = 50000
	hero.current_health = 50000
	var hp_before: int = int(pool.current_health) if pool != null else int(hero.current_health)
	var hp_after: int = hp_before
	for _i in range(SWING_FRAMES):
		await physics_frame
		hp_after = int(pool.current_health) if pool != null else int(hero.current_health)
		if hp_after < hp_before:
			break
	var blow: int = hp_before - hp_after
	_check("F the boss lands a blow on the body in its room", blow > 0,
		"health %d -> %d (blow %d), state %s, gap %.2f m, boss level %d" % [
			hp_before, hp_after, blow, str(int(ai.state)),
			boss.global_position.distance_to(hero.global_position),
			int(boss.level)])

	# -- G. after a kill the boss goes home, then re-acquires --------------
	# The room death cycle (round 135) puts the hero back on the landing. A
	# brain that went home and stayed blind would be the "never closes" shape.
	clock.take_control() if clock.has_method("take_control") else null
	df.remove_invincibility(hero_id, "test_room_boss_aggression")
	var lethal: int = int(hero.take_damage(9999999, boss, "physical"))
	var died: bool = hero.health_component.is_dead()
	var fired: int = int(clock.advance(300.0)) if clock.has_method("advance") else 0
	for _i in range(LANDING_FRAMES):
		await physics_frame
	var alive_again: bool = not hero.health_component.is_dead()
	var back_gap: float = Vector2(hero.global_position.x - boss.global_position.x,
		hero.global_position.z - boss.global_position.z).length()
	# The respawn shield is the room's 10 s grace: drop it to read the swing,
	# then give the brain its own re-acquisition window.
	df.remove_invincibility(hero_id, "test_room_boss_aggression")
	var reacquired: bool = false
	for _i in range(RETURN_FRAMES):
		await physics_frame
		if ai._target != null and is_instance_valid(ai._target) \
				and int(ai.state) != int(ai.AIState.RETURN) and int(ai.state) != int(ai.AIState.IDLE):
			reacquired = true
			break
	_check("G after a kill the boss goes home and re-acquires the respawned hero",
		lethal > 0 and died and fired >= 1 and alive_again and reacquired,
		"lethal %d, dead %s, clock fired %d, alive again %s, hero back at %s (%.2f m from the boss), "
			% [lethal, str(died), fired, str(alive_again), str(hero.global_position), back_gap]
		+ "state %s, target %s" % [str(int(ai.state)), str(ai._target != null)])

	# -- H. a boss in RETURN that is struck engages at once ----------------
	# `on_damaged` only re-engaged from IDLE/PATROL, so a hero who hit a boss
	# walking home was ignored until the boss reached its post (a ranged blow
	# from past aggro range was ignored for good).
	ai.set_state(ai.AIState.RETURN)
	ai._clear_target()
	ai.on_damaged(hero)
	var engaged_on_hit: bool = ai._target == hero \
		and int(ai.state) == int(ai.AIState.CHASE)
	_check("H a boss in RETURN that is struck engages at once", engaged_on_hit,
		"state %s, target is hero=%s" % [str(int(ai.state)), str(ai._target == hero)])

	# -- I. fails-first control ---------------------------------------------
	# A body outside the room is not this boss's target, so C/D/E are the room
	# door's answer and not a filter that accepts every body.
	var outsider = GP.new()
	outsider.name = "AggroOutsider"
	outsider.entity_id = "aggro_outsider"
	outsider.display_name = "AggroOutsider"
	outsider.level = HERO_LEVEL
	globe.add_child(outsider)
	await process_frame
	es.register_entity(outsider, null, str(outsider.entity_id))
	if home_zone != null:
		zm.entity_enter_zone(outsider, home_zone)
	_check("I fails-first: a body outside the room is still refused",
		not bool(ai._is_valid_target(outsider)),
		"outsider zone '%s', valid=%s" % [str(zm.get_entity_zone_id(outsider)),
			str(bool(ai._is_valid_target(outsider)))])
	es.unregister_entity(outsider)
	outsider.queue_free()

	await _teardown(globe, hero, room, zm, es, boot)
	_finish()


func _anchor_gap(hero, zone) -> float:
	var best: float = INF
	if "spawn_points" in zone:
		for p in zone.spawn_points:
			best = minf(best, hero.global_position.distance_to(p))
	if "bind_point" in zone:
		best = minf(best, hero.global_position.distance_to(zone.bind_point))
	return best


func _teardown(globe, hero, room: String, zm, es, boot) -> void:
	if room != "" and zm != null and zm.is_room_id(room):
		zm.entity_exit_zone(hero)
		zm.destroy_instance(room)
	if es != null:
		es.unregister_entity(hero)
	if hero != null and is_instance_valid(hero):
		hero.queue_free()
	await boot.teardown(globe, self)


func _finish() -> void:
	print("ROOM BOSS AGGRESSION: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
