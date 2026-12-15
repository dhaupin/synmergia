## test_dungeon_second_beat.gd - the Forest Depths run has a second beat, it pays
## once, and a beat that cannot stand refuses BY NAME.
##
## THE DEFECT THIS GATE WAS WRITTEN FOR (round 42): a dungeon room could not
## hold a second encounter. `HordeEventService._spawn_boss` adopted the room's
## own boss for EVERY wave boss, so a mid-run champion killed the room's boss on
## beat two, cleared the room, and the run's last beat had nothing left to
## fight. A beat whose body failed to spawn completed the horde as a SUCCESS,
## paying for a fight nobody had.
##
## The gate holds, in order:
##   1. DATA: the depths run authors three beats, beat two is a NAMED champion
##      that authors its own kit, and `to_config()` carries the beat.
##   2. LIVE ROOM: beat two stands as its OWN body on the wave ring, the room's
##      boss is still standing, and the room is NOT cleared by beat two.
##   3. THE RUN PAYS ONCE: the finale adopts the room's own boss, its death
##      clears the room, and exactly one purse is distributed.
##   4. A BEAT THAT CANNOT STAND REFUSES BY NAME: an unauthored champion ends
##      the run as a failure, pays nothing, and the notice names the template.
##   5. A CLEARED ROOM DOES NOT RE-ARM through the horde path either.
##
## Run: sh ./scripts/godot_test_runner.sh test_dungeon_second_beat -j 1
## Exit 0 = every check observed.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const CONFIG: String = "vault_seal"
const CHAMPION: String = "depths_thornhide"
const OWNER: String = "beat_room_owner"
const PROBE_ZONE: String = "beat_probe_zone"
const HERO_ID: String = "beat_hero"

var _pass: int = 0
var _fail: int = 0
var _completed: Array = []
var _rewards: Array = []
var _notes: Array = []
var _hero: Node = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


## Member methods, not lambdas: these autoloads outlive this SceneTree, and a
## lambda connected to one is the crash pattern two rounds have already paid for.
func _on_completed(horde_id: String, success: bool) -> void:
	_completed.append([horde_id, success])


func _on_rewards(horde_id: String, report: Dictionary) -> void:
	_rewards.append([horde_id, report])


func _on_notification(_recipient, notification) -> void:
	if notification is Dictionary:
		_notes.append(str(notification.get("message", "")))
	else:
		_notes.append(str(notification))


func _run() -> void:
	await process_frame
	var horde = root.get_node_or_null("HordeEventService")
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	_check(horde != null and es != null and zm != null and svc != null and ds != null,
		"the horde, entity, zone, spawn and data services are up")
	if horde == null or es == null or zm == null or svc == null or ds == null:
		return _finish()

	horde.horde_completed.connect(_on_completed)
	horde.horde_rewards_distributed.connect(_on_rewards)
	var ns = root.get_node_or_null("NotificationService")
	if ns != null and ns.has_signal("notification_sent"):
		ns.notification_sent.connect(_on_notification)

	# The damage path needs a real player body: participation and the credited
	# share are read from what the shared combat path reports, never invented.
	var player_script = load("res://entities/player/player_base.gd")
	_hero = player_script.new()
	_hero.display_name = "BeatHero"
	_hero.entity_id = HERO_ID
	root.add_child(_hero)
	await process_frame
	es.register_entity(_hero, null, HERO_ID)

	# --- 1. THE DATA: three beats, and the second is a named champion --------
	var cfg = load("res://data/hordes/horde_%s.tres" % CONFIG)
	_check(cfg != null and cfg.waves.size() == 3,
		"the depths run authors three beats (found %d)" %
			(int(cfg.waves.size()) if cfg != null else -1))
	var beat_two: Dictionary = {}
	if cfg != null and cfg.waves.size() > 1 and cfg.waves[1] is Dictionary:
		beat_two = cfg.waves[1]
	_check(str(beat_two.get("boss_template_id", "")) == CHAMPION,
		"beat two is the named champion '%s' (found '%s')" %
			[CHAMPION, str(beat_two.get("boss_template_id", ""))])
	_check(str(beat_two.get("boss_name", "")) != "",
		"beat two carries its own name ('%s')" % str(beat_two.get("boss_name", "")))
	var champ_data = ds.get_enemy(CHAMPION)
	var champ_kit: Array = champ_data.skills if champ_data != null else []
	_check(champ_data != null and not champ_kit.is_empty(),
		"the champion authors its own kit (%d skills)" % champ_kit.size())
	var flat: Dictionary = cfg.to_config() if cfg != null else {}
	var defs: Array = flat.get("wave_defs", [])
	var flat_champion := ""
	if defs.size() > 1 and defs[1] is Dictionary:
		flat_champion = str((defs[1] as Dictionary).get("boss_template_id", ""))
	_check(defs.size() == 3 and flat_champion == CHAMPION,
		"to_config() carries the champion beat into the runtime config")

	# --- 2. THE LIVE ROOM: beat two is its own body --------------------------
	var record: Resource = load("res://data/zones/%s.tres" % ZONE)
	zm.register_zone(record)
	var iid: String = zm.create_instance(ZONE, OWNER)
	_check(iid != "", "the depths room opens (%s)" % iid)
	if iid == "":
		return _finish()
	await process_frame
	await process_frame
	var room_boss = svc.get_instance_boss(iid)
	_check(room_boss != null, "the room starts with its own boss standing")
	var room_boss_id := ""
	if room_boss != null:
		room_boss_id = str(room_boss.entity_id)

	var hid: String = horde.start_horde_from_config(CONFIG, iid)
	_check(hid != "", "the depths run begins in the room (%s)" % hid)
	if hid == "":
		return _finish()

	var ok: bool = await _wait_fighting(horde, hid, 6, 30000)
	_check(ok, "beat one reaches the floor (6 slimes)")
	await _kill_wave(es, horde, hid)
	ok = await _wait_wave_number(horde, hid, 2, 30000)
	_check(ok, "beat two begins")
	ok = await _wait_fighting(horde, hid, 3, 30000)
	_check(ok, "beat two opens with its retinue (3 bandits)")
	await _kill_wave(es, horde, hid)
	var beat_ok: bool = await _wait_boss(horde, hid, 30000)
	var st: Dictionary = horde.get_horde_status(hid)
	var beat_id := str(st.get("boss_id", ""))
	_check(beat_ok and beat_id != "" and beat_id != room_boss_id,
		"beat two stands as its OWN body, not the room's boss")
	_check(_template_of(es.get_entity(beat_id)) == CHAMPION,
		"and that body is the authored champion (%s)" % _template_of(es.get_entity(beat_id)))
	_check(svc.get_instance_boss(iid) != null and not zm.is_instance_cleared(iid),
		"the room's own boss still stands and the room is still live")

	# --- 3. THE RUN PAYS ONCE ------------------------------------------------
	var champion = es.get_entity(beat_id)
	if champion != null and is_instance_valid(champion):
		champion.take_damage(999999, _hero)
	var finale_ok: bool = await _wait_boss_id(horde, hid, room_boss_id, 30000)
	_check(finale_ok, "the finale hands the last beat to the room's own boss")
	_check(not zm.is_instance_cleared(iid),
		"the champion's death does NOT clear the room")
	if room_boss != null and is_instance_valid(room_boss):
		room_boss.take_damage(999999, _hero)
	var done: bool = await _wait_teardown(horde, 30000)
	_check(done, "the run tears down after the finale")
	_check(zm.is_instance_cleared(iid), "and the finale clears the room")
	_check(_success_for(hid) == true, "the run completes as a success")
	_check(_rewards_for(hid) == 1,
		"exactly one purse is distributed for the run (found %d)" % _rewards_for(hid))
	_check(_report_gold(hid) == 3600,
		"the champion beat and the finale pay one purse of 3600 gold (found %d)" % _report_gold(hid))

	# --- 4. A BEAT THAT CANNOT STAND REFUSES BY NAME -------------------------
	var zone_script = load("res://core/schemas/zone_data.gd")
	var probe = zone_script.new()
	probe.id = PROBE_ZONE
	# BEYOND THE SEAM FALLBACK REACH (gap_claim_reach_m 5000 m). This probe is a
	# fabricated non-instanced zone; at (3000, 0, 3000) it sat 4242.6 m from the
	# untracked test hero at the origin, so the seam fallback adopted the hero
	# into it. Every later blow from the hero to a room mob was then a cross-room
	# hit and the room-door law rightly refused it (section 5's slime stayed at
	# 30 HP and the horde never reached its finale). At (6000, 0, 6000) it is
	# 8485.3 m away: outside the fallback reach, so the hero stays the untracked
	# stub sections 2-5 stage it as, and the probe still proves its own claim.
	probe.zone_center = Vector3(6000, 0, 6000)
	probe.zone_radius = 60.0
	zm.register_zone(probe)
	var purses_before: int = _rewards.size()
	_notes.clear()
	var probe_cfg := {
		"waves": 2,
		"instance_scope": "dungeon",
		"boss_template_id": "void_lord",
		"wave_defs": [
			{
				"spawns": [{"template_id": "slime", "count": 1}],
				"boss_template_id": "",
				"boss_name": "",
				"reward_gold": -1,
				"reward_xp": -1,
			},
			{
				"spawns": [],
				"boss_template_id": "no_such_champion",
				"boss_name": "The Missing Warden",
				"reward_gold": -1,
				"reward_xp": -1,
			},
		],
	}
	var hid2: String = horde.start_horde(PROBE_ZONE, probe_cfg)
	_check(hid2 != "", "a probe run starts outside any room")
	if hid2 != "":
		await _wait_fighting(horde, hid2, 1, 20000)
		await _kill_wave(es, horde, hid2)
		var ended: bool = await _wait_teardown(horde, 30000)
		_check(ended and _success_for(hid2) == false,
			"a champion that cannot stand ends the run as a FAILURE")
		_check(_rewards.size() == purses_before,
			"and the skipped beat pays nothing (%d purses)" % (_rewards.size() - purses_before))
		_check(_note_names("no_such_champion"),
			"the refusal names the template the player never fought")

	# --- 5. A CLEARED ROOM DOES NOT RE-ARM THROUGH THE HORDE PATH -----------
	var rearm_before: int = _rewards.size()
	var rearm_cfg := {
		"waves": 1,
		"instance_scope": "dungeon",
		"boss_template_id": "void_lord",
		"mobs_per_wave": 1,
		"template_id": "slime",
	}
	var hid3: String = horde.start_horde(iid, rearm_cfg)
	_check(hid3 != "", "a second run opens in the cleared room")
	if hid3 != "":
		await _wait_fighting(horde, hid3, 1, 20000)
		await _kill_wave(es, horde, hid3)
		var ended3: bool = await _wait_teardown(horde, 30000)
		_check(ended3 and _success_for(hid3) == false,
			"the cleared room refuses a fresh finale")
		_check(_rewards.size() == rearm_before, "and pays no second purse")
		_check(svc.get_instance_boss(iid) == null, "no boss stands in the cleared room")

	# --- 6. THE SECOND DUNGEON: the Sunken Vault runs a gauntlet, not a
	# mirror of one boss. The Depths law is data-shaped, so the same check runs
	# over the vault's config: three beats, a NAMED mid-run champion that is not
	# the room's boss and carries a kit, and a finale that IS the room's boss.
	_check_vault_gauntlet(ds)

	_finish()


## The Sunken Vault's own data: `zone_dungeon_sunken_vault` authors
## `horde_config_id = "boss_gauntlet"`, and the room's boss is the config's own
## `boss_template_id`. A gauntlet whose three waves all name `void_lord` is one
## boss fought three times, not three beats -- that is what this leg forbids.
func _check_vault_gauntlet(ds) -> void:
	var cfg = ds.get_horde("boss_gauntlet") if ds != null and ds.has_method("get_horde") else null
	_check(cfg != null, "the vault's gauntlet config resolves")
	if cfg == null:
		return
	var waves: Array = cfg.waves
	_check(waves.size() == 3, "the vault gauntlet authors three beats (found %d)" % waves.size())
	if waves.size() != 3:
		return
	var room_boss := str(cfg.boss_template_id)
	var first: Dictionary = waves[0]
	var second: Dictionary = waves[1]
	var finale: Dictionary = waves[2]
	_check((first.get("spawns", []) as Array).size() > 0
			and str(first.get("boss_template_id", "")) == "",
		"beat one is a body wave, not a boss")
	var champion := str(second.get("boss_template_id", ""))
	_check(champion != "", "beat two names a champion")
	_check(champion != room_boss,
		"beat two's champion is NOT the room's boss (%s vs %s)" % [champion, room_boss])
	_check(str(second.get("boss_name", "")) != "", "beat two's champion has a name")
	var champion_data = ds.get_enemy(champion) if ds.has_method("get_enemy") else null
	_check(champion_data != null, "beat two's champion template resolves")
	if champion_data != null:
		_check(not (champion_data.skills as Array).is_empty(),
			"beat two's champion fights with an authored kit")
	_check(int(second.get("reward_gold", 0)) > 0 and int(second.get("reward_xp", 0)) > 0,
		"beat two authors its own purse")
	_check((finale.get("spawns", []) as Array).is_empty()
			and str(finale.get("boss_template_id", "")) == room_boss,
		"the last beat is the room's own boss (finale)")


## ---------------------------------------------------------------------------
## Reads
## ---------------------------------------------------------------------------

func _template_of(body) -> String:
	if body == null or not is_instance_valid(body):
		return ""
	if "enemy_data" in body and body.enemy_data != null:
		return str(body.enemy_data.id)
	return ""


func _success_for(horde_id: String):
	for pair in _completed:
		if str(pair[0]) == horde_id:
			return bool(pair[1])
	return null


func _rewards_for(horde_id: String) -> int:
	var n := 0
	for pair in _rewards:
		if str(pair[0]) == horde_id:
			n += 1
	return n


func _report_gold(horde_id: String) -> int:
	for pair in _rewards:
		if str(pair[0]) != horde_id:
			continue
		var report: Dictionary = pair[1]
		var total := 0
		for pid in report:
			total += int((report[pid] as Dictionary).get("gold", 0))
		return total
	return -1


func _note_names(needle: String) -> bool:
	for message in _notes:
		if str(message).find(needle) != -1:
			return true
	return false


## ---------------------------------------------------------------------------
## Waits and drives
## ---------------------------------------------------------------------------

func _wait_fighting(horde, horde_id: String, expected_alive: int, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var st: Dictionary = horde.get_horde_status(horde_id)
		if st.is_empty():
			return false
		if str(st.get("state", "")) == "fighting" and int(st.get("remaining", -1)) == expected_alive:
			return true
	return false


func _wait_wave_number(horde, horde_id: String, wave: int, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var st: Dictionary = horde.get_horde_status(horde_id)
		if st.is_empty():
			return false
		if int(st.get("wave_number", -1)) >= wave:
			return true
	return false


func _wait_boss(horde, horde_id: String, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var st: Dictionary = horde.get_horde_status(horde_id)
		if st.is_empty():
			return false
		if str(st.get("state", "")) == "boss" and str(st.get("boss_id", "")) != "":
			return true
	return false


func _wait_boss_id(horde, horde_id: String, boss_id: String, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var st: Dictionary = horde.get_horde_status(horde_id)
		if st.is_empty():
			return false
		if str(st.get("state", "")) == "boss" and str(st.get("boss_id", "")) == boss_id:
			return true
	return false


func _wait_teardown(horde, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if horde._hordes.is_empty():
			return true
	return false


## Kill every living mob of the current wave through the real damage path,
## batching per frame so signals and unregistrations settle.
func _kill_wave(es, horde, horde_id: String) -> void:
	for _round in range(200):
		if not horde._hordes.has(horde_id):
			return
		var ids: Array = horde._hordes[horde_id].get("mobs_spawned_ids", [])
		var killed_any := false
		for eid in ids:
			var mob = es.get_entity(str(eid))
			if mob != null and is_instance_valid(mob) and not bool(mob.is_dead):
				mob.take_damage(99999, _hero)
				killed_any = true
		if not killed_any:
			return
		for _i in range(4):
			await process_frame


func _finish() -> void:
	if _hero != null and is_instance_valid(_hero):
		var es = root.get_node_or_null("EntityService")
		if es != null and es.has_method("unregister_entity"):
			es.unregister_entity(_hero, "beat_test_done")
		_hero.queue_free()
	print("---")
	print("test_dungeon_second_beat: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 or _pass == 0 else 0)
