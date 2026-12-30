## test_room_afk_damage -- the 90 s AFK window starts at a landed hit, not at
## the join, and The Clockwork Saint cannot one-shot a level-10 hero.
##
## Measured live (round 139): a level-10 hero joined Gloamwood Depths, took a
## 190-damage hit from the level-55 Clockwork Saint, and died 12 s after the
## rejoin. The old template had 102-138 body damage, a two-handed maul, 2.164x
## crit and 2.35x level power, so one blow exceeded the hero's 190 HP.
##
## Legs, on the real globe boot, the real dungeon front door, the real room
## boss and the real AFK clock:
##   A  the services and the globe load
##   B  the room's boss data is level-10 content and its worst single blow
##      (crit included) stays under a level-10 hero's 190 HP
##   C  a level-10 hero joins the room and gets the real boss
##   D  one real boss blow lands, is non-lethal, and does not move the hero
##   E  at the 90 s mark the sweep keeps the hero in (the hit reset the clock)
##   F  after 90 s of no further activity the sweep returns the hero home and
##      closes the room (no movement input at any point after the hit)
##
## The 90 s idle is the service's own AFK clock (`_age_dungeon_session`, the
## probe seam the other dungeon gates use), not 90 wall-clock seconds.
##
## Run: godot --headless --path game --script res://tests/test_room_afk_damage.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const OPEN_WORLD_M: float = 20000.0
const HERO_LEVEL: int = 10
## The AFK kick window in InstanceContract for this zone.
const AFK_WINDOW_S: float = 90.0
## Simulated idle beyond the window, so a sweep cannot land on the boundary.
const PAST_WINDOW_S: float = 90.5
## How long the room's boss may take to land its first blow.
const HIT_WAIT_FRAMES: int = 600
## After the boss AI is paused, no second blow may arrive in this window.
const QUIET_FRAMES: int = 60
## A test body seated on the landing: the boss stops at its 3 m attack range.
const MOVE_TOL_M: float = 0.05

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
	var boot = load("res://tests/support/globe_boot.gd")
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	var ins = root.get_node_or_null("InstanceService")
	var horde = root.get_node_or_null("HordeEventService")
	var df = root.get_node_or_null("DeathFeatures")
	var CombatMath = load("res://core/services/combat_math.gd")
	var ready_ok: bool = boot != null and zm != null and es != null and svc != null \
		and ds != null and ins != null and horde != null and df != null and CombatMath != null
	_check("A the globe boot, the room, the boss, the horde and the AFK services load", ready_ok,
		"boot=%s zones=%s entities=%s spawn=%s data=%s instances=%s horde=%s death=%s combat=%s" % [
			str(boot != null), str(zm != null), str(es != null), str(svc != null),
			str(ds != null), str(ins != null), str(horde != null), str(df != null),
			str(CombatMath != null)])
	if not ready_ok:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	if zone == null:
		_check("A2 the Gloamwood record resolves", false, ZONE)
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M)
	var hero = boot.player(globe) if globe != null else null
	_check("A3 the globe boots with its own player body", globe != null and hero != null,
		"globe=%s player=%s" % [str(globe != null), str(hero != null)])
	if globe == null or hero == null:
		_finish()
		return

	# -- B the authored boss is level-10 content and cannot one-shot the hero
	while int(hero.level) < HERO_LEVEL:
		hero.add_experience(hero.experience_to_next_level)
	hero.health_component.current_health = hero.health_component.max_health
	hero.current_health = hero.health_component.current_health
	var hero_hp: int = int(hero.health_component.max_health)
	var saint = ds.get_enemy("clockwork_saint")
	var saint_ok: bool = saint != null and int(saint.level) == int(zone.level_requirement) \
		and int(saint.level) == HERO_LEVEL
	var band: Vector2i = saint.get_raw_damage_range() if saint != null else Vector2i.ZERO
	# The worst basic blow: the top body roll plus the equipped maul, forced
	# to crit, through the same two combat-math doors the live hit uses.
	var crit_outcome: Dictionary = {
		"hit_result": CombatMath.HitResult.HIT,
		"is_crit": true,
		"damage_multiplier": 1.5 + float(saint.crit_damage) + 0.164 if saint != null else 1.0,
		"blessing_multiplier": 1.0,
	}
	var weapon_top: int = 0
	if saint != null:
		for item_id in saint.equipment_ids:
			var item = ds.get_item(str(item_id))
			if item != null and item.equip_slot == 7:
				weapon_top = maxi(weapon_top, int(item.weapon_damage_max))
	var raw_top: int = band.y + weapon_top
	var worst_basic: int = CombatMath.calculate_damage(raw_top, crit_outcome)
	# Level power is the other multiplier; a level-10 boss and a level-10 hero
	# are equal, so it is 1.0 and the measured ceiling is the real one.
	var worst_basic_after_level: int = CombatMath.apply_level_power(worst_basic, saint, hero)
	# The two authored kit skills add their own base to the same attack power.
	var skill_bases: Dictionary = {"monster_slam": 30, "monster_void_bolt": 34}
	var worst_skill: int = 0
	var worst_skill_name: String = ""
	for sid in skill_bases:
		var base: int = int(skill_bases[sid]) + raw_top
		var hit: int = CombatMath.calculate_damage(base, crit_outcome)
		hit = CombatMath.apply_level_power(hit, saint, hero)
		if hit > worst_skill:
			worst_skill = hit
			worst_skill_name = str(sid)
	_check("B the room's Clockwork Saint is level-10 content and its worst single blow stays under the hero's HP",
		saint_ok and hero_hp == 190 and worst_basic_after_level < hero_hp and worst_skill < hero_hp,
		"saint level=%s (zone needs %d), hero level=%d HP=%d, body band=%s + maul %d = %d raw, crit x%.3f -> basic %d (leveled %d), worst skill '%s' %d" % [
			str(saint.level) if saint != null else "missing", int(zone.level_requirement),
			int(hero.level), hero_hp, str(band), weapon_top, raw_top,
			float(crit_outcome["damage_multiplier"]), worst_basic, worst_basic_after_level,
			worst_skill_name, worst_skill])

	es.register_entity(hero, null, str(hero.entity_id))
	var hero_id: String = str(hero.entity_id)
	for _i in range(30):
		await physics_frame

	# -- C the level-10 hero joins the real Gloamwood room and meets its boss
	var joined: Dictionary = ins.join_dungeon(hero, ZONE)
	var room: String = str(joined.get("instance_id", ""))
	for _i in range(30):
		await physics_frame
	var boss = svc.get_instance_boss(room) if room != "" else null
	var in_room: bool = bool(joined.get("capacity_ok")) and room != "" \
		and str(zm.get_entity_zone_id(hero)) == room and zm.is_body_in_room(hero)
	_check("C a level-10 hero joins the Gloamwood room and gets its real boss",
		in_room and boss != null and is_instance_valid(boss),
		"joined=%s room='%s' zone='%s' boss=%s at %s" % [
			str(bool(joined.get("capacity_ok"))), room, str(zm.get_entity_zone_id(hero)),
			str(boss != null), str(hero.global_position)])
	if not in_room or boss == null:
		await _teardown(globe, hero, room, zm, es, boot)
		_finish()
		return

	# The room horde's slimes are not the subject of this leg: stop them so the
	# one blow measured is the Clockwork Saint's own.
	var hid: String = str(horde.active_horde_in_zone(room))
	if hid != "":
		horde.stop_horde(hid, "test_room_afk_damage")
	for _i in range(30):
		await physics_frame

	# The landing's entry shield is a shield, not a hit: take it back so the
	# blow is a real damage event through the body's own door.
	zm.revoke_room_entry_shield(hero)
	if df != null and df.is_invincible(hero_id):
		df.remove_invincibility(hero_id, "test_room_afk_damage")

	# -- D/E/F one real blow, then 90 s of idling without any movement input
	# Age the session to 90.5 s idle BEFORE the blow: at this point a sweep
	# would return the hero. The blow is the only thing that resets the clock.
	# Pause the service's own 1 s sweep timer for the blow window: on a loaded
	# CI runner wall time outruns the fixed physics frames, so the timer fired
	# and returned the hero (121 m home, boss freed) before the boss landed its
	# first blow. The manual sweeps in E and F still exercise the same clock.
	var sweep_timer: Timer = null
	for ch in ins.get_children():
		if ch is Timer and (ch as Timer).timeout.is_connected(Callable(ins, "_sweep_dungeon_sessions")):
			sweep_timer = ch
	if sweep_timer != null:
		sweep_timer.stop()
	ins._age_dungeon_session(room, 0.0, PAST_WINDOW_S)
	var hp_before: int = int(hero.health_component.current_health)
	var pos_before: Vector3 = hero.global_position
	var hit_frames: int = 0
	var hit: bool = false
	while hit_frames < HIT_WAIT_FRAMES:
		await physics_frame
		hit_frames += 1
		if int(hero.health_component.current_health) < hp_before:
			hit = true
			break
	var ai = boss.get("_ai") if boss != null else null
	if ai != null and ai is Node:
		(ai as Node).set_physics_process(false)
	if sweep_timer != null:
		sweep_timer.start()
	var hp_after: int = int(hero.health_component.current_health)
	var dealt: int = hp_before - hp_after
	# Let any already-spent blow settle, but no second blow may land.
	for _i in range(QUIET_FRAMES):
		await physics_frame
	var hp_quiet: int = int(hero.health_component.current_health)
	var moved: float = hero.global_position.distance_to(pos_before)
	var boss_level_txt: String = str(int(boss.level)) if is_instance_valid(boss) else "freed"
	var boss_state_txt: String = str(int(ai.state)) if is_instance_valid(ai) and "state" in ai else "none"
	_check("D the real Clockwork Saint lands one non-lethal blow and does not move the hero",
		hit and dealt > 0 and hp_after > 0 and not hero.health_component.is_dead() \
			and hp_quiet >= hp_after and moved <= MOVE_TOL_M,
		"hit after %d frames, dealt %d (HP %d -> %d of %d), quiet HP %d, moved %.3f m, boss level %s, boss state %s" % [
			hit_frames, dealt, hp_before, hp_after, hero_hp, hp_quiet, moved,
			boss_level_txt, boss_state_txt])
	if not hit or dealt <= 0 or hp_after <= 0:
		await _teardown(globe, hero, room, zm, es, boot)
		_finish()
		return

	# At the 90 s mark the sweep must KEEP the hit hero in the room.
	ins._sweep_dungeon_sessions()
	var kept_at_90: bool = ins._dungeon_sessions.has(room) \
		and (ins._dungeon_sessions[room].get("members", []) as Array).has(hero_id) \
		and str(zm.get_entity_zone_id(hero)) == room
	_check("E at the 90 s mark the sweep keeps the hit hero (the landed blow reset the AFK clock)",
		kept_at_90,
		"session kept=%s, zone='%s', moved since hit %.3f m" % [
			str(kept_at_90), str(zm.get_entity_zone_id(hero)),
			hero.global_position.distance_to(pos_before)])
	if sweep_timer != null:
		sweep_timer.paused = false

	# 89 s after the hit: still inside the window.
	ins._age_dungeon_session(room, 0.0, AFK_WINDOW_S - 1.0)
	ins._sweep_dungeon_sessions()
	var kept_at_89: bool = ins._dungeon_sessions.has(room) \
		and (ins._dungeon_sessions[room].get("members", []) as Array).has(hero_id)
	# 91 s after the hit: the window has passed, so the sweep returns the hero.
	ins._age_dungeon_session(room, 0.0, PAST_WINDOW_S)
	ins._sweep_dungeon_sessions()
	for _i in range(20):
		await physics_frame
	var home_again: String = str(zm.get_entity_zone_id(hero))
	var room_gone: bool = zm.get_instance(room).is_empty() and not zm.is_room_id(room)
	var horde_stopped: bool = str(horde.active_horde_in_zone(room)) == ""
	_check("F after 90 s of no further activity the sweep returns the hero and closes the room",
		kept_at_89 and not zm.is_body_in_room(hero) and home_again != "" \
			and not zm.is_room_id(home_again) and room_gone and horde_stopped,
		"kept at 89 s=%s, home zone '%s' at %s, room gone=%s, horde stopped=%s" % [
			str(kept_at_89), home_again, str(hero.global_position),
			str(room_gone), str(horde_stopped)])

	await _teardown(globe, hero, room, zm, es, boot)
	_finish()


func _teardown(globe, hero, room: String, zm, es, boot) -> void:
	if room != "" and zm != null and zm.is_room_id(room):
		if hero != null and is_instance_valid(hero) and zm.is_body_in_room(hero):
			zm.entity_exit_zone(hero)
		zm.destroy_instance(room)
	if es != null and hero != null:
		es.unregister_entity(hero)
	if hero != null and is_instance_valid(hero):
		if "health_component" in hero and hero.health_component != null:
			hero.queue_free()
		else:
			hero.queue_free()
	await boot.teardown(globe, self)


func _finish() -> void:
	print("ROOM AFK DAMAGE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
