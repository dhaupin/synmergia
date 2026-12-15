## test_dungeon_portal.gd - Portal -> dungeon -> horde loop, live.
## Run headless:
##
##   cd game && godot --headless --path . --script res://tests/test_dungeon_portal.gd
##
## Covers the closed loop:
##   1. Authored gateway .tres loads (data/gateways/, guard-cache lesson).
##   2. Dungeon zone carries horde_config_id="vault_seal" (ZoneData).
##   3. DataService.get_horde catalog + resolver agree.
##   4. use_gateway through the REAL WorldService path opens the dungeon's
##      real instanced room (the same door the Rooms panel presses), and
##      seats the player inside it.
##   5. Room entry auto-starts the vault_seal horde (instance-scoped).
##   6. Horde mobs + the entering player pin to /world/instances/dungeon.
##   7. Re-entry does not double-start; plain zones never auto-start.
##
## Exit 0 = all pass.
extends SceneTree

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	quit(0 if _fail == 0 else 1)

func _run() -> void:
	var horde = root.get_node_or_null("HordeEventService")
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	var proj = root.get_node_or_null("WorldStateProjection")
	var ws = root.get_node_or_null("WorldService")
	var ds = root.get_node_or_null("DataService")
	_assert(horde != null, "HordeEventService present")
	_assert(es != null and zm != null and pm != null, "core services present")
	_assert(proj != null and ws != null and ds != null, "projection/world/data present")
	if horde == null or es == null or zm == null or pm == null or proj == null or ws == null or ds == null:
		return _finish()

	# --- 1. Authored gateway .tres -------------------------------------------
	var gateway = load("res://data/gateways/dungeon_forest_depths_entrance.tres")
	_assert(gateway != null, "authored gateway .tres loads")
	if gateway == null:
		return _finish()
	_assert(str(gateway.destination_zone_id) == "zone_dungeon_forest_depths",
			"gateway destination is the dungeon zone")

	# --- 2. Dungeon zone carries the horde trigger ---------------------------
	var dungeon: Resource = ds.get_zone("zone_dungeon_forest_depths")
	_assert(dungeon != null, "dungeon zone in the catalog")
	if dungeon != null:
		_assert("horde_config_id" in dungeon and str(dungeon.horde_config_id) == "vault_seal",
				"dungeon zone declares horde_config_id=vault_seal")

	# --- 3. Catalog + resolver agree ------------------------------------------
	var a = ds.get_horde("vault_seal")
	var b = load("res://core/schemas/horde_data_resolver.gd").load_config("vault_seal")
	_assert(a != null and b != null and a == b, "catalog and resolver return the SAME instance")

	# --- Player ----------------------------------------------------------------
	var PlayerScript = load("res://entities/player/player_base.gd")
	var player: Node = PlayerScript.new()
	player.display_name = "PortalHero"
	player.entity_id = "portal_char"
	# Dungeon gates at level 10; the hero skips the queue for the test.
	player.level = 12
	root.add_child(player)
	await process_frame
	es.register_entity(player, null, "portal_char")
	pm.set_local_player(player)
	await process_frame

	# --- 4. Gateway walk through the REAL WorldService path -------------------
	# Register the same runtime record world_playable._setup_portal builds.
	var gateway_id: String = ws.register_gateway({
		"display_name": str(gateway.display_name),
		"position": Vector3(27, 0, 0),
		"from_zone": "portal_test_zone",
		"to_zone": str(gateway.destination_zone_id),
		"to_position": gateway.destination_position,
		"required_level": int(gateway.min_level),
		"radius": 5.0,
		"activation_radius": 6.0,
	})
	_assert(gateway_id != "", "gateway record registered")
	# Load zone defs like the production login path does so the dungeon
	# destination resolves (the lazy-load fallback in use_gateway also
	# covers this; loading here keeps the test on the happy path).
	if zm.has_method("load_zones"):
		zm.load_zones()
	# Put the player in the source zone first (entry uses entity_exit_zone).
	# Source zone sits AWAY from the dungeon (dungeon: center 0,0,0 r200)
	# so the seamless detector cannot re-claim a zone-less player back
	# into it mid-teleport.
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	var source_zone = ZoneDataScript.new()
	source_zone.id = "portal_test_zone"
	source_zone.zone_center = Vector3(400, 0, 400)
	source_zone.zone_radius = 60.0
	zm.register_zone(source_zone)
	# Stand the body IN the source zone before entering it: the place law
	# (WorldService use_gateway -> GatewayRecord.place_refusal) refuses a
	# door you are not standing in, and the seamless detector claims a body
	# by position -- a hero left at the world origin is in whatever zone
	# owns that circle, not the one this harness just made.
	player.global_position = Vector3(400, 0, 400)
	zm.entity_exit_zone(player)
	await process_frame
	zm.entity_enter_zone(player, source_zone)
	await process_frame
	_assert(str(zm.get_entity_zone_id(player)) == "portal_test_zone",
		"the harness stands the hero in the portal's own zone")

	var dest: Dictionary = ws.use_gateway(gateway_id, player)
	_assert(not dest.is_empty(), "use_gateway opens the dungeon room")
	_assert(str(dest.get("zone_id", "")) == "zone_dungeon_forest_depths",
			"destination zone is the dungeon")
	var room: String = str(dest.get("instance_id", ""))
	var room_data: Dictionary = zm.get_instance(room) if room != "" else {}
	_assert(room != "" and str(room_data.get("base_zone_id", "")) == "zone_dungeon_forest_depths",
			"the doorway opens a real room instance of the dungeon (instance '%s')" % room)
	_assert(str(zm.get_entity_zone_id(player)) == room,
			"the hero is seated inside the room (zone '%s')" % str(zm.get_entity_zone_id(player)))
	await process_frame
	await process_frame

	# --- 5. Room entry auto-started the horde ---------------------------------
	var horde_id: String = horde.active_horde_in_zone(room)
	_assert(horde_id != "", "room entry auto-started the vault_seal horde")
	if horde_id == "":
		return _finish()
	_assert(str(horde._hordes[horde_id]["instance_scope"]) == "dungeon",
			"auto horde is instance-scoped")

	# --- 6. Mobs + player pin to the instance scope ---------------------------
	# Wait for wave 1 to finish spawning (6 slimes at MAX_SPAWNS_PER_FRAME/tick).
	var ok := await _wait_fighting(horde, horde_id, 6, 30000)
	_assert(ok, "wave 1 reaches fighting (6 slimes)")
	proj.flush(true)
	await process_frame
	var mob_ids: Array = horde._hordes[horde_id]["mobs_spawned_ids"]
	var pinned := true
	for eid in mob_ids:
		if str(proj.get_entity_scope_override(str(eid))) != "instance:dungeon":
			pinned = false
	_assert(pinned and mob_ids.size() > 0, "all auto-horde mobs pinned to instance:dungeon")
	_assert(str(proj.get_entity_scope_override("portal_char")) == "instance:dungeon",
			"entering player pinned to the instance scope")
	var snap: Array = proj.snapshot_for_instance("dungeon")
	_assert(not snap.is_empty(), "instance snapshot reads the dungeon subtree")

	# --- 7. Re-entry safety ----------------------------------------------------
	# Entering the room again must not start a second horde in it. The old
	# bare-zone path used the zone record; the room is the live entry now.
	zm.entity_enter_zone(player, zm.get_zone(room))
	await process_frame
	_assert(horde.active_horde_in_zone(room) == horde_id,
			"re-entry does not double-start")

	horde.stop_horde(horde_id, "portal test done")
	await process_frame
	_assert(str(proj.get_entity_scope_override("portal_char")) == "",
			"sweep releases the player pin")
	await process_frame

	# --- 8. Each dungeon door names the zone the world CLAIMS at its place ---
	# Measured defect (pixel round, 2026-12-14): every body was refused at the
	# dungeon portal. The shipped zone discs are CONCENTRIC on the world origin
	# and the claim law picks the level fit and then the SMALLER region, so a
	# hero standing at the portal is tracked as `zone_village_center` (measured,
	# portal at (-0.601562, 1.047381, 11.97162), 12 m off the plaza centre) while
	# the door authored `zone_forest_meadow`. The place law then refused by name
	# ("'gateway_...' is in 'zone_forest_meadow'; you are in 'zone_village_center'") and
	# moved nobody. A door's authored source must be the zone its own point
	# really claims, or the door is dead data that only a test can open.
	var stander_script = load("res://entities/player/player_base.gd")
	for door_id in ["dungeon_forest_depths_entrance", "dungeon_sunken_vault_entrance"]:
		var record = ws.get_gateway(door_id)
		_assert(record != null, "the door '%s' is registered with the world" % door_id)
		if record == null:
			continue
		var stander: Node = stander_script.new()
		stander.entity_id = "place_law_%s" % door_id
		stander.display_name = str(stander.entity_id)
		# High enough that a level-gated zone cannot refuse the CLAIM itself.
		stander.level = 60
		root.add_child(stander)
		await process_frame
		es.register_entity(stander, null, str(stander.entity_id))
		stander.global_position = record.position
		zm.call("_detect_zone_entries_fallback", [stander])
		var claimed: String = str(zm.get_entity_zone_id(stander))
		var refusal: String = str(record.place_refusal(claimed))
		_assert(refusal == "" and claimed == str(record.from_zone_id),
			"'%s' admits a body at its own point (claimed '%s', authored '%s'%s)" % [
				door_id, claimed, str(record.from_zone_id),
				"" if refusal == "" else ", refused: " + refusal])
		es.unregister_entity(stander)
		stander.queue_free()
		await process_frame
	_finish()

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

func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)

func _finish() -> void:
	print("---")
	print("test_dungeon_portal: %d passed, %d failed" % [_pass, _fail])
