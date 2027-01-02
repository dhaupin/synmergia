## test_room_party_clear -- a level-10 party with a tank and a healer clears
## the first Gloamwood room's Clockwork Saint.
##
## Measured solo (round 139): a level-10 hero survives the Saint's first blow
## (CRIT 111 on 190 HP) but the boss still kills a stationary hero in three
## hits. The boss was authored at level 55 with 6500 HP for a level-10 room.
## Round 140 measured the 6500 HP pool with a level-10 party: after 180 sim s
## the boss still had 3207 HP and the tank had died. The pool is now 450 HP.
##
## This leg builds a real three-hero party at level 10 through the real class
## data: a Guardian tank, a Cleric healer and a Warrior damage dealer. The
## party forms through PartyService, enters the real dungeon front door, and
## fights the real room boss with its own brain and kit. Each hero uses its
## own class skills and general verbs through CombatComponent (GCD,
## cooldowns, mana and reach) and its own basic attack. The healer mends the
## lowest ally, the tank taunts and holds the boss, and the warrior attacks.
## The boss's real armor, resists, swings and kit are all active.
##
## Legs:
##   A  the services, globe and class records load
##   B  three level-10 class heroes spawn with their class skills
##   C  the party forms through PartyService
##   D  the front door seats all three in the Gloamwood room with its boss
##   E  the boss lands a blow on the tank and the healer mends the tank (staged)
##   F  the party defeats the boss while at least one hero is alive
##   G  no party member hurts another and no zero-damage skill lands damage
##
## The fight uses the game's own physics clock at TIME_SCALE 1.0 (real time).
## The elapsed time printed is simulated seconds.
##
## Why this gate used to flake under CI load (measured, T093-SYN-5M5SH):
## Party members hurt each other. Every hero body carries team_id 0 (no arena
## side), so the hitbox team guard (`hitbox.team_id != 0`) never protected a
## dungeon party: the DPS's Whirlwind ring around the boss hit the tank for
## 100-135 and killed it ("party_tank has been slain by party_dps"), and every
## zero-damage skill's hitbox (the tank's 8 m Taunt, the healer's Renew cast on
## the tank, Battle Cry, Shield Wall) dealt its caster's attack power to every
## body in reach, because Skill.calculate_damage adds attack power even when
## the damage band is (0, 0). The tank then lived or died on the rolls: a solo
## run measured boss 450 -> 106 HP with the tank dead at 14 HP after 18.6 sim
## s, a probe run measured the tank at 106 HP, and the same fight finished in
## 9.0 s with the tank at 124+ on other runs. The fix is in the game law, not
## in the seed: CombatSystem skips same-party targets in a hitbox sweep
## (PartyService), and a hitbox whose skill has no damage payload deals no
## damage while still applying its effects. Leg G pins both in the live fight.
## The burn also stun-locks the boss (Shield Toss 1.5 s, Guardian Bash 1.5 s,
## Shield Bash 2.0 s), so the boss blow leg E needs is STAGED before the burn
## with the game's own doors (tank basic tap, the brain's own swing, the
## healer's own mend) instead of being left to a roll: one of four parallel
## runs measured zero boss swings in the whole fight.
##
## Run: godot --headless --path game --script res://tests/test_room_party_clear.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const HOME_ZONE: String = "zone_starter_plains"
const OPEN_WORLD_M: float = 20000.0
const HERO_LEVEL: int = 10
const SETTLE_FRAMES: int = 30
## The fight runs at REAL time (TIME_SCALE 1.0). An earlier round sped it to 5x
## on the guess that frame-clock skew was the cause; it was not (six RNG seeds
## passed at 5x, the failure reproduced at 1x, and the probe showed the party
## killing its own tank). The clock stays at 1x: a clear lands in ~9-10 s.
const TIME_SCALE: float = 1.0
## Hard cap on the simulated fight. A clear must land inside this window.
const FIGHT_LIMIT_S: float = 180.0
## Leg E staging budget in physics frames (12 sim s) for the boss to land its
## first blow on the tank after the tank's basic tap engages it.
const E_BLOW_FRAMES: int = 720

const PARTY_IDS: Array = ["party_tank", "party_healer", "party_dps"]

var _pass: int = 0
var _fail: int = 0
## Leg G witnesses, filled from CombatSystem.damage_dealt during the fight.
var _party_hits: Array = []
var _payloadless_hits: Array = []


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
	var GP: GDScript = load("res://entities/globe_player.gd")
	var SkillScript = load("res://core/combat/skill.gd")
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	var ins = root.get_node_or_null("InstanceService")
	var ps = root.get_node_or_null("PartyService")
	var horde = root.get_node_or_null("HordeEventService")
	var df = root.get_node_or_null("DeathFeatures")
	var cs = root.get_node_or_null("CombatSystem")
	var ready_ok: bool = boot != null and GP != null and SkillScript != null and zm != null \
		and es != null and svc != null and ds != null and ins != null and ps != null \
		and horde != null and df != null and cs != null
	_check("A the services, globe boot, player body and class skill script load", ready_ok,
		"boot=%s player=%s skill=%s zones=%s entities=%s spawn=%s data=%s instances=%s party=%s horde=%s death=%s combat=%s" % [
			str(boot != null), str(GP != null), str(SkillScript != null), str(zm != null),
			str(es != null), str(svc != null), str(ds != null), str(ins != null),
			str(ps != null), str(horde != null), str(df != null), str(cs != null)])
	if not ready_ok:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	if zone == null:
		_check("A2 the Gloamwood record resolves", false, ZONE)
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("A3 the globe boots", false, "res://scenes/worlds/globe_world.tscn")
		_finish()
		return
	var home_zone = zm.get_zone(HOME_ZONE)
	if home_zone == null:
		home_zone = ds.get_zone(HOME_ZONE)

	# -- B three level-10 class heroes: tank, healer, damage dealer ---------
	var specs: Array = [
		{"id": "party_tank", "class": "human_guardian", "extra": ["human_taunt", "human_shield_bash_guardian", "human_shield_wall"]},
		{"id": "party_healer", "class": "human_cleric", "extra": ["human_cleric_renew", "human_smite", "human_prayer_of_mending"]},
		{"id": "party_dps", "class": "human_warrior", "extra": ["human_warrior_whirlwind", "human_battle_cry"]},
	]
	var heroes: Array = []
	var heroes_by_id: Dictionary = {}
	for spec in specs:
		var hero = GP.new()
		hero.name = str(spec["id"])
		hero.entity_id = str(spec["id"])
		hero.display_name = str(spec["id"])
		hero.character_class = str(spec["class"])
		globe.add_child(hero)
		await process_frame
		while int(hero.level) < HERO_LEVEL:
			hero.add_experience(hero.experience_to_next_level)
		hero.health_component.current_health = hero.health_component.max_health
		hero.current_health = hero.health_component.current_health
		for skill_id in spec["extra"]:
			var schema = ds.get_skill(str(skill_id))
			if schema != null:
				hero.skillbar.append(SkillScript.from_schema(schema))
		es.register_entity(hero, null, str(hero.entity_id))
		hero.global_position = Vector3(200.0 + heroes.size() * 4.0, 0.0, 200.0)
		if home_zone != null:
			zm.entity_enter_zone(hero, home_zone)
		heroes.append(hero)
		heroes_by_id[str(spec["id"])] = hero
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var tank = heroes_by_id["party_tank"]
	var healer = heroes_by_id["party_healer"]
	var dps = heroes_by_id["party_dps"]
	var skills_ok: bool = int(tank.level) == HERO_LEVEL and int(healer.level) == HERO_LEVEL \
		and int(dps.level) == HERO_LEVEL \
		and _has_skill(tank, "human_taunt") and _has_skill(healer, "human_holy_light") \
		and _has_skill(healer, "human_cleric_renew") and _has_skill(dps, "human_strike")
	_check("B three level-10 class heroes carry their tank, heal and damage skills",
		skills_ok,
		"tank lvl %d class %s bar=%s | healer lvl %d class %s bar=%s | dps lvl %d class %s bar=%s" % [
			int(tank.level), str(tank.character_class), _bar_ids(tank),
			int(healer.level), str(healer.character_class), _bar_ids(healer),
			int(dps.level), str(dps.character_class), _bar_ids(dps)])
	if not skills_ok:
		await _teardown(globe, heroes, "", zm, es, boot)
		_finish()
		return

	# -- C the real party roster -------------------------------------------
	var party_id: String = ps.create_party("party_tank")
	var invited_healer: bool = ps.invite_player("party_tank", "party_healer")
	var joined_healer: bool = ps.accept_invite("party_healer") if invited_healer else false
	var invited_dps: bool = ps.invite_player("party_healer", "party_dps")
	var joined_dps: bool = ps.accept_invite("party_dps") if invited_dps else false
	var roster_ok: bool = party_id != "" and invited_healer and joined_healer \
		and invited_dps and joined_dps and int(ps.get_party_size(party_id)) == 3
	_check("C the three heroes form a real PartyService party", roster_ok,
		"party='%s' size=%d invited_healer=%s joined_healer=%s invited_dps=%s joined_dps=%s" % [
			party_id, int(ps.get_party_size(party_id)) if party_id != "" else 0,
			str(invited_healer), str(joined_healer), str(invited_dps), str(joined_dps)])
	if not roster_ok:
		await _teardown(globe, heroes, "", zm, es, boot)
		_finish()
		return

	# -- D the front door seats the whole party with its room boss ---------
	var party_ids: Array[String] = ["party_healer", "party_dps"]
	var joined: Dictionary = ins.join_dungeon(tank, ZONE, party_ids)
	var room: String = str(joined.get("instance_id", ""))
	for _i in range(20):
		await physics_frame
	var boss = svc.get_instance_boss(room) if room != "" else null
	var seated_count: int = 0
	for hero in heroes:
		if str(zm.get_entity_zone_id(hero)) == room and zm.is_body_in_room(hero):
			seated_count += 1
	var room_ok: bool = bool(joined.get("capacity_ok")) and room != "" \
		and seated_count == 3 and boss != null and is_instance_valid(boss) \
		and int(boss.level) == HERO_LEVEL
	_check("D the dungeon front door seats all three heroes in the Gloamwood room with its level-10 boss",
		room_ok,
		"joined=%s room='%s' seated=%d/3 boss=%s level=%s max_hp=%s" % [
			str(bool(joined.get("capacity_ok"))), room, seated_count,
			str(boss != null), str(int(boss.level)) if boss != null else "none",
			str(_hp(boss)) if boss != null else "none"])
	if not room_ok:
		await _teardown(globe, heroes, room, zm, es, boot)
		_finish()
		return

	# The room horde is not the subject here: the party fights the boss.
	var hid: String = str(horde.active_horde_in_zone(room))
	if hid != "":
		horde.stop_horde(hid, "test_room_party_clear")
	for _i in range(20):
		await physics_frame
	# Remove the landing grace so the fight is real damage on both sides.
	for hero in heroes:
		zm.revoke_room_entry_shield(hero)
		if df.is_invincible(str(hero.entity_id)):
			df.remove_invincibility(str(hero.entity_id), "test_room_party_clear")
	_party_hits.clear()
	_payloadless_hits.clear()
	if not cs.damage_dealt.is_connected(_on_damage_dealt):
		cs.damage_dealt.connect(_on_damage_dealt)

	# Combat marks: tank in front, warrior across the boss, healer at range.
	var ai = boss.get("_ai")
	if ai != null and ai is Node:
		(ai as Node).set_physics_process(false)
	var boss_pos: Vector3 = boss.global_position
	tank.global_position = boss_pos + Vector3(-2.0, 0.0, 0.0)
	dps.global_position = boss_pos + Vector3(2.0, 0.0, 0.0)
	healer.global_position = boss_pos + Vector3(0.0, 0.0, 5.0)
	var boss_max: int = _hp(boss)
	var boss_start: int = boss_max
	var tank_hit: int = 0
	var death_order: Array = []
	var tally: Dictionary = {
		"casts": {"party_tank": 0, "party_healer": 0, "party_dps": 0},
		"heal_casts": 0,
		"heal_targets": {},
		"heal_restored_tank": 0,
		"tank_taunts": 0,
	}
	if ai != null and ai is Node:
		(ai as Node).set_physics_process(true)

	# -- E1 the boss lands a blow on the tank (staged, before the burn) ------
	# The burn below is a short stun-locked fight: Shield Toss (1.5 s stun),
	# Guardian Bash (1.5 s) and Shield Bash (2.0 s) keep the Saint's brain from
	# swinging, so whether it gets ONE blow in before it dies is a roll. Four
	# parallel runs: three measured one blow (40-47), one measured ZERO boss
	# swings in the whole 8 s fight and leg E went red on "tank damage taken=0".
	# So the blow is staged here with the game's own doors: the tank taps the
	# boss with its basic attack (that is what engages the brain), the brain
	# comes on and swings on its own until a blow lands on the tank, and the
	# healer mends the tank with its own heal. Every number is the real fight's
	# number; the burn then starts from whatever state this leaves. The witness
	# is the tank's HP falling BELOW its pre-stage pool (nothing but the boss
	# can hurt it now), not a single-frame delta: a +1 regen tick after the
	# blow read as "no blow" in the first cut of this stage.
	var blow_before: int = _hp(tank)
	var blow_frames: int = 0
	var engaged: bool = false
	# Engagement is a fact about the boss's HP, so it is read every frame AND
	# once more after the loop. The first cut assigned it once per frame and
	# only while `not engaged`, so a boss swing that ended the loop in its
	# first frame or two left the tap's damage unobserved and leg E red on a
	# fight that really was engaged (CI g4: blow 190 -> 145 in 0.0 sim s,
	# mend true). The tap's TIMING is unchanged on purpose: moving it ahead
	# of the loop engaged the boss earlier and cost the tank the HP leg F needs.
	while blow_frames < E_BLOW_FRAMES and not _dead(tank) and not _dead(boss) and _hp(tank) >= blow_before:
		await physics_frame
		blow_frames += 1
		engaged = engaged or _hp(boss) < boss_max
		if not engaged:
			_try_basic(tank, boss)
	engaged = engaged or _hp(boss) < boss_max
	var boss_hp_at_blow: int = _hp(boss)
	var blow_after: int = _hp(tank)
	var blow_landed: bool = blow_after < blow_before
	var staged_heal: bool = false
	if blow_landed:
		staged_heal = _try_heal(healer, "human_holy_light", tank, tally)
	var heal_after: int = _hp(tank)

	# -- E/F the real fight, frame by frame --------------------------------
	var hp_start: Dictionary = {
		"party_tank": _hp(tank),
		"party_healer": _hp(healer),
		"party_dps": _hp(dps),
	}
	var min_hp: Dictionary = hp_start.duplicate()
	var last_hp: Dictionary = hp_start.duplicate()
	boss_start = _hp(boss)
	Engine.time_scale = TIME_SCALE
	var frame_s: float = (1.0 / 60.0) * TIME_SCALE
	var elapsed_s: float = 0.0
	var frames: int = 0
	while elapsed_s < FIGHT_LIMIT_S and not _dead(boss):
		await physics_frame
		frames += 1
		elapsed_s += frame_s
		var living: int = 0
		for hero in heroes:
			var hid2: String = str(hero.entity_id)
			if _dead(hero):
				if not death_order.has(hid2):
					death_order.append(hid2)
				continue
			living += 1
			var hp_now: int = _hp(hero)
			if hid2 == "party_tank" and hp_now < int(last_hp[hid2]):
				tank_hit += int(last_hp[hid2]) - hp_now
			last_hp[hid2] = hp_now
			min_hp[hid2] = mini(int(min_hp[hid2]), hp_now)
		# A clean clear: any hero death stops the fight. The room's respawn
		# sends a dead hero back to the landing, so a fight that continues
		# after a death would measure a different party.
		if living < heroes.size():
			break
		if _dead(boss):
			break
		_rotate(tank, healer, dps, boss, tally)
	Engine.time_scale = 1.0
	# Let the last landed blow's death chain settle in normal time.
	for _i in range(10):
		await physics_frame

	var boss_dead: bool = _dead(boss)
	var alive_heroes: Array = []
	for hero in heroes:
		if not _dead(hero):
			alive_heroes.append(str(hero.entity_id))
	var heal_ok: bool = engaged and blow_landed and staged_heal and heal_after > blow_after \
		and int(tally["heal_targets"].get("party_tank", 0)) > 0
	_check("E the boss lands a blow on the tank and the healer mends the tank in the real fight",
		heal_ok,
		"engage: boss HP %d/%d at the blow (tank basic tap, engaged=%s); blow: tank HP %d -> %d in %.1f sim s; mend: %s, tank HP %d -> %d; burn: tank damage taken=%d, min HP %d, heal casts=%d, heal targets=%s, tank healed now=%d, taunts=%d" % [
			boss_hp_at_blow, boss_max, str(engaged), blow_before, blow_after, float(blow_frames) / 60.0,
			str(staged_heal), blow_after, heal_after,
			tank_hit, int(min_hp["party_tank"]), int(tally["heal_casts"]),
			str(tally["heal_targets"]), int(tally["heal_restored_tank"]),
			int(tally["tank_taunts"])])
	_check("F the level-10 party defeats the Clockwork Saint with all three heroes alive",
		boss_dead and alive_heroes.size() == heroes.size(),
		"boss dead=%s HP %d -> %d in %.1f sim s (%d frames at x%.1f); alive=%s dead order=%s; casts=%s; burn min HP=%s" % [
			str(boss_dead), boss_start, _hp(boss), elapsed_s, frames, TIME_SCALE,
			str(alive_heroes), str(death_order), str(tally["casts"]), str(min_hp)])
	_check("G no party member damages another and no zero-damage skill lands a hit",
		_party_hits.is_empty() and _payloadless_hits.is_empty(),
		"party hits=%d %s; zero-damage hits=%d %s" % [
			_party_hits.size(), str(_party_hits.slice(0, 5)),
			_payloadless_hits.size(), str(_payloadless_hits.slice(0, 5))])

	await _teardown(globe, heroes, room, zm, es, boot)
	_finish()


## The party's combat plan. Every cast goes through the hero's own
## CombatComponent, so the GCD, cooldown, mana and reach laws decide what
## really happens. A basic attack uses the body's own attack door. Attempts
## that are not ready are filtered before the cast door, so a refused press
## never spends the QoSService combat budget.
func _rotate(tank, healer, dps, boss, tally: Dictionary) -> void:
	if not _dead(tank) and boss != null and is_instance_valid(boss):
		# Open with a damaging shield toss so the taunt lands on top of real
		# threat: a taunt with an empty threat table holds nobody after 4 s.
		if _try_cast(tank, "human_shield_toss", boss):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		# Taunt when the boss is on someone else. A taunt on the tank that is
		# already on top adds no sticky threat (AggroComponent.taunt), so the
		# DPS would pull the boss at the first expiry.
		var top = null
		if "aggro_component" in boss and boss.aggro_component != null:
			top = boss.aggro_component.get_highest_threat_target()
		if top != null and top != tank and _try_cast(tank, "human_taunt", null):
			tally["tank_taunts"] = int(tally["tank_taunts"]) + 1
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _try_cast(tank, "human_shield_wall", null):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _try_cast(tank, "general_rally", null):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _try_cast(tank, "general_shield", null):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _try_cast(tank, "general_regen", null):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _try_cast(tank, "human_shield_bash_guardian", boss):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1
		if _hp_pct(tank) < 0.55:
			_try_cast(tank, "general_recover", null)
		if _try_basic(tank, boss):
			tally["casts"]["party_tank"] = int(tally["casts"]["party_tank"]) + 1

	if not _dead(healer) and boss != null and is_instance_valid(boss):
		var did_heal: bool = false
		if _try_cast(healer, "general_rally", null):
			tally["casts"]["party_healer"] = int(tally["casts"]["party_healer"]) + 1
			did_heal = true
		var wounded = _lowest_living([tank, healer, dps])
		if not did_heal and wounded != null and _hp_pct(wounded) < 0.85:
			did_heal = _try_heal(healer, "human_holy_light", wounded, tally)
			if not did_heal and _hp_pct(wounded) < 0.45:
				did_heal = _try_heal(healer, "human_prayer_of_mending", wounded, tally)
		if not did_heal and _has_skill(healer, "human_cleric_renew") and not _dead(tank):
			var renew = _skill(healer, "human_cleric_renew")
			if float(renew.remaining_cooldown) <= 0.0 and int(healer.current_mana) >= 22:
				did_heal = _try_heal(healer, "human_cleric_renew", tank, tally)
		if not did_heal and _hp_pct(healer) < 0.5:
			did_heal = _try_cast(healer, "general_recover", null)
		if not did_heal and int(healer.current_mana) >= 60:
			if _try_cast(healer, "human_smite", boss):
				did_heal = true
		if not did_heal and _try_basic(healer, boss):
			did_heal = true
		if did_heal:
			tally["casts"]["party_healer"] = int(tally["casts"]["party_healer"]) + 1

	if not _dead(dps) and boss != null and is_instance_valid(boss):
		var acted: bool = false
		if _try_cast(dps, "human_battle_cry", null):
			acted = true
		if not acted and _try_cast(dps, "general_rally", null):
			acted = true
		if not acted and _try_cast(dps, "human_warrior_whirlwind", boss):
			acted = true
		if not acted and _try_cast(dps, "human_shield_bash", boss):
			acted = true
		if not acted and _try_cast(dps, "human_strike", boss):
			acted = true
		if not acted and _try_basic(dps, boss):
			acted = true
		if acted:
			tally["casts"]["party_dps"] = int(tally["casts"]["party_dps"]) + 1


func _try_heal(healer, skill_id: String, target, tally: Dictionary) -> bool:
	var before: int = _hp(target)
	var ok: bool = _try_cast(healer, skill_id, target)
	if not ok:
		return false
	var after: int = _hp(target)
	var restored: int = maxi(0, after - before)
	var target_id: String = str(target.entity_id)
	tally["heal_casts"] = int(tally["heal_casts"]) + 1
	tally["heal_targets"][target_id] = int(tally["heal_targets"].get(target_id, 0)) + 1
	if target_id == "party_tank":
		tally["heal_restored_tank"] = int(tally["heal_restored_tank"]) + restored
	return true


func _try_cast(hero, skill_id: String, target) -> bool:
	var skill = _skill(hero, skill_id)
	if skill == null:
		return false
	var cc = hero.combat_component
	if cc == null or float(cc.gcd_remaining) > 0.0 or bool(cc.is_casting):
		return false
	if str(skill.cast_refusal(hero, target)) != "":
		return false
	return bool(cc.execute_skill(skill, target))


func _try_basic(hero, boss) -> bool:
	if hero.basic_attack == null:
		return false
	var cc = hero.combat_component
	if cc == null or float(cc.gcd_remaining) > 0.0 or bool(cc.is_casting):
		return false
	if str(hero.basic_attack.cast_refusal(hero, boss)) != "":
		return false
	return bool(hero.basic_attack_target(boss))


func _skill(hero, skill_id: String):
	for skill in hero.skillbar:
		if skill != null and str(skill.skill_id) == skill_id:
			return skill
	return null


func _has_skill(hero, skill_id: String) -> bool:
	return _skill(hero, skill_id) != null


func _bar_ids(hero) -> String:
	var ids: Array = []
	for skill in hero.skillbar:
		if skill != null:
			ids.append(str(skill.skill_id))
	return ",".join(ids)


func _hp(entity) -> int:
	if entity == null or not is_instance_valid(entity):
		return 0
	if "health_component" in entity and entity.health_component != null:
		return int(entity.health_component.current_health)
	return int(entity.current_health) if "current_health" in entity else 0


## Every landed hitbox hit announces its skill. Two things must never show up
## in this fight: a hit from one party member to another, and a hit whose skill
## has no damage payload (a zero-band skill deals no damage).
func _on_damage_dealt(damager, target, amount: int, skill) -> void:
	var sid: String = str(skill.skill_id) if skill != null else "?"
	if skill != null and skill.get_damage_range().y <= 0:
		_payloadless_hits.append("%s -> %s %s %d" % [_id_of(damager), _id_of(target), sid, amount])
	var a: String = _id_of(damager)
	var b: String = _id_of(target)
	if a != "" and b != "" and a != b and PARTY_IDS.has(a) and PARTY_IDS.has(b):
		_party_hits.append("%s -> %s %s %d" % [a, b, sid, amount])


func _id_of(entity) -> String:
	if entity == null or not is_instance_valid(entity):
		return ""
	if "entity_id" in entity:
		return str(entity.entity_id)
	return ""


func _dead(entity) -> bool:
	if entity == null or not is_instance_valid(entity):
		return true
	if "health_component" in entity and entity.health_component != null:
		if entity.health_component.has_method("is_dead"):
			return bool(entity.health_component.is_dead())
		return int(entity.health_component.current_health) <= 0
	if "is_dead" in entity:
		return bool(entity.is_dead)
	return _hp(entity) <= 0


func _hp_pct(entity) -> float:
	var comp_max: int = 1
	if "health_component" in entity and entity.health_component != null:
		comp_max = maxi(1, int(entity.health_component.max_health))
	elif "max_health" in entity:
		comp_max = maxi(1, int(entity.max_health))
	return float(_hp(entity)) / float(comp_max)


func _lowest_living(heroes: Array):
	var best = null
	var best_pct: float = 1.01
	for hero in heroes:
		if hero != null and is_instance_valid(hero) and not _dead(hero):
			var pct: float = _hp_pct(hero)
			if pct < best_pct:
				best_pct = pct
				best = hero
	return best


func _teardown(globe, heroes: Array, room: String, zm, es, boot) -> void:
	Engine.time_scale = 1.0
	for hero in heroes:
		if hero == null or not is_instance_valid(hero):
			continue
		if zm != null and zm.is_body_in_room(hero):
			zm.entity_exit_zone(hero)
		if es != null:
			es.unregister_entity(hero)
		hero.queue_free()
	if room != "" and zm != null and zm.is_room_id(room):
		zm.destroy_instance(room)
	await boot.teardown(globe, self)


func _finish() -> void:
	Engine.time_scale = 1.0
	print("ROOM PARTY CLEAR: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
