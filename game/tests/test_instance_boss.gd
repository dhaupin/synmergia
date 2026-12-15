## test_instance_boss.gd - #254 option 2: the Clockwork Saint is spawned WITH
## its instance, not by a globe timer.
##
## Round 1 landed the refusal half: `SpawnService.world_boss_schedule_refusal`
## reads the ZONE's own `is_instanced` field, so the depths schedule never arms
## on the open globe. This gate drives the other half through the REAL lifecycle
## (`ZoneManager.create_instance` / `destroy_instance` and the signals they
## emit), not through a mock of it.
##
## The placement law inside an instance reads the ZONE RECORD's own content: a
## non-origin `spawn_points[0]` (an arena authors its team spawns), else the
## centroid of the zone's spawn-table shelf (`SpawnService.instance_boss_position`,
## pinned by `test_instance_floor_point`). A zone is a floating-origin FRAME, so
## its `(0,0,0)` is not a place; a zone with neither source refuses BY NAME
## instead of silently placing at the origin.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const BOUT_ZONE: String = "zone_arena_sandpit"
const SPEC_TEMPLATE: String = "clockwork_saint"
const BOSS_NAME: String = "The Clockwork Saint"

const ZoneDataScript = preload("res://core/schemas/zone_data.gd")

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check(svc != null and zm != null and ds != null,
		"SpawnService + ZoneManager + DataService are up")
	if svc == null or zm == null or ds == null:
		_finish()
		return

	# --- A. the refused record is kept as the instance's own spec ----------
	var spec: Dictionary = svc.world_boss_spec_for_zone(ZONE)
	_check(not spec.is_empty(),
		"the depths record is kept even though its globe schedule is refused")
	_check(str(spec.get("boss_template_id", "")) == SPEC_TEMPLATE,
		"and it names the template '%s'" % SPEC_TEMPLATE)
	var refusal: String = str(svc.call("world_boss_schedule_refusal", spec))
	_check(refusal != "" and refusal.contains("instanced"),
		"the same verdict that kept it off the globe routes it to the instance")
	_check(not svc.get_world_boss_schedule_ids().has(str(spec.get("spec_id", ""))),
		"and boot still arms nothing for it (%s)" % str(svc.get_world_boss_schedule_ids()))
	_check(svc.world_boss_spec_for_zone(BOUT_ZONE).is_empty(),
		"an instanced arena with no boss record has no spec")

	# --- B. the placement law: authored point, else the shelf, else refusal --
	var zone = ds.get_zone(ZONE)
	_check(zone != null and "is_instanced" in zone and bool(zone.is_instanced),
		"the depths zone is instanced (data, not a name)")
	var placed: Dictionary = svc.instance_boss_position(zone)
	# The zone now AUTHORS its shelf-derived seat (data owns the number); the
	# leg keeps refusing a literal by requiring the authored point to be the one
	# the derivation reproduces.
	var authored_seat: Vector3 = zone.spawn_points[0]
	_check(str(placed.get("refusal", "")) == "",
		"the depths zone resolves a floor point for its instance")
	_check(not authored_seat.is_zero_approx(),
		"the depths zone authors a real seat %s, not the floating origin" % str(authored_seat))
	var seat: Vector3 = placed.get("position", Vector3.ZERO)
	_check(not seat.is_zero_approx(),
		"the instance place is NOT the origin: it is derived from the zone's shelf (%s)" % str(seat))
	_check(seat.length() <= float(zone.zone_radius),
		"and it stands inside the room (%s within radius %.1f m)" % [str(seat), float(zone.zone_radius)])

	var synth = ZoneDataScript.new()
	synth.id = "zone_synthetic_instance_boss"
	var distinctive: Array[Vector3] = [Vector3(1.5, 0.25, -7.5)]
	synth.spawn_points = distinctive
	var read_back: Dictionary = svc.instance_boss_position(synth)
	_check(read_back.get("position") == Vector3(1.5, 0.25, -7.5),
		"a distinctive authored point is the one used (read, not defaulted)")
	var authored_none: Array[Vector3] = []
	synth.spawn_points = authored_none
	var nothing: Dictionary = svc.instance_boss_position(synth)
	_check(nothing.get("position") == Vector3.ZERO
			and str(nothing.get("refusal", "")).contains("no non-origin spawn point"),
		"a zone with neither source refuses by name: '%s'" % str(nothing.get("refusal", "")))

	# --- C. the real lifecycle: create -> boss, announced into the room ----
	# ZoneManager registers zones from its persisted state store, which a fresh
	# server (and a --script boot) does not have; the live game has the base zone
	# registered because the party travelled there. Register the authored records
	# the same way test_instance_contract does, then drive the real create.
	var depths_record: Resource = load("res://data/zones/%s.tres" % ZONE)
	var bout_record: Resource = load("res://data/zones/%s.tres" % BOUT_ZONE)
	_check(depths_record != null and bout_record != null,
		"the authored zone records load (they are the base of every instance)")
	zm.register_zone(depths_record)
	zm.register_zone(bout_record)
	var iid: String = zm.create_instance(ZONE)
	_check(iid != "", "ZoneManager created a depths instance (%s)" % iid)
	await process_frame
	await process_frame
	var boss = svc.get_instance_boss(iid)
	var room_frame: Dictionary = zm.resolve_zone_or_room(iid)
	var boss_seat: Vector3 = room_frame.get("boss_seat", room_frame.get("seat", seat))
	_check(boss != null, "the Clockwork Saint spawned WITH the instance")
	if boss != null:
		_check(str(boss.display_name) == BOSS_NAME, "its name is the authored one")
		_check(boss.global_position == boss_seat, "it stands on the room's resolved boss floor point %s" % str(boss_seat))
		_check(zm.get_entity_zone_id(boss) == iid,
			"it belongs to the INSTANCE zone, not the base zone")
		_check(zm.get_enemies_in_zone(iid).has(boss), "the instance lists it as an enemy")
		var md = null
		var es = root.get_node_or_null("EntityService")
		if es != null and es.has_method("get_entity_metadata"):
			md = es.get_entity_metadata(str(boss.entity_id))
		_check(md != null and md.notification_enabled, "the arrival is announced")
		if md != null and md.notification_enabled:
			var scopes: Array = md.notification_scopes
			_check(scopes.size() == 1 and str(scopes[0].zone_id) == iid,
				"the announcement is scoped to the room, not the shard")
	# Re-entry: the same live instance must not get a second Saint.
	var enemy_count: int = zm.get_enemies_in_zone(iid).size()
	zm.instance_created.emit(iid, zm.get_zone(iid))
	await process_frame
	_check(zm.get_enemies_in_zone(iid).size() == enemy_count,
		"a repeated create signal spawns no second boss (%d in the room)" % enemy_count)

	# --- D. a second instance gets its own --------------------------------
	var iid2: String = zm.create_instance(ZONE)
	await process_frame
	await process_frame
	var boss2 = svc.get_instance_boss(iid2)
	_check(boss2 != null and boss2 != boss, "a second instance gets its own Saint")
	_check(zm.get_enemies_in_zone(iid2).size() == 1, "and exactly one of it")

	# --- E. teardown takes the boss with it -------------------------------
	zm.destroy_instance(iid2)
	await process_frame
	await process_frame
	_check(svc.get_instance_boss(iid2) == null, "destroying the instance clears its boss")
	_check(boss2 == null or not is_instance_valid(boss2) or boss2.is_queued_for_deletion(),
		"and the node is despawned")
	_check(zm.get_enemies_in_zone(iid2).is_empty(), "the torn-down instance holds no enemies")
	_check(svc.get_instance_boss(iid) != null,
		"the first instance's Saint survives the second's teardown")

	zm.destroy_instance(iid)
	await process_frame
	await process_frame
	_check(svc.get_instance_boss(iid) == null, "and its own teardown clears it too")

	# --- F. no record, no boss --------------------------------------------
	var iid3: String = zm.create_instance(BOUT_ZONE)
	await process_frame
	await process_frame
	_check(iid3 != "", "an instanced arena still creates (%s)" % iid3)
	_check(svc.get_instance_boss(iid3) == null,
		"an instanced zone with no boss record spawns none")
	zm.destroy_instance(iid3)

	_finish()


func _finish() -> void:
	print("InstanceBoss: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
