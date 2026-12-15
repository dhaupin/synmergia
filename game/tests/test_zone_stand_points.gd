extends SceneTree

## Zone stand points: every zone must name a place a body can actually stand.
##
## `WorldAnchorPins.zone_stand_point` honours an authored `bind_point`, else
## derives the centroid of the zone's non-origin spawn points, else refuses by
## name. Six of the ten zone records authored `bind_point = Vector3(0, 0, 0)`
## -- the floating-origin default, the one answer that law must never give --
## so each of them named a place that is not there.
##
## This gate holds four things:
##   1. Every authored bind point is a real place: non-origin, and inside the
##      zone's own radius. Swept over the whole catalog, so a NEW zero fails.
##   2. The eight zones that own non-origin spawn points bind the arithmetic
##      centroid of those points, computed HERE from the record -- not read
##      back through the law, because a law that reads its own answer proves
##      nothing.
##   3. The depths author one origin spawn point and a spawn-table shelf, so
##      its place is the shelf's centroid -- the same point its instance boss
##      floor derives -- and the two must agree.
##   4. The capitol pair: its travel door authors a destination inside the
##      capitol in the frame the door actually uses, and its pier is a stone
##      that moves nobody. Round 83 measured that frame: `use_gateway` assigns
##      the authored point to `entity.global_position` AS IT STANDS, so the
##      door uses the zone's PLANAR metres as world metres. On the globe that
##      lands a whole radius away from the seat, and the NOTE below prints the
##      number. The fix belongs to `WorldService.use_gateway` (convert through
##      the destination zone's frame); a globe point in this zone-local field
##      would break every planar room, so the data stays as authored.
##
## Run: godot --headless --path . --script res://tests/test_zone_stand_points.gd

const PINS = preload("res://core/world/world_anchor_pins.gd")
const ZS = preload("res://core/world/zone_spawner.gd")

const ZONE_DIR: String = "data/zones"
const TOL: float = 0.01

## Law 4's pair (round 83). Named here so a rename is loud.
const CAPITOL_ZONE: String = "zone_nexus_central"
const NEXUS_DOOR_PATH: String = "res://data/gateways/waypoint_nexus_central.tres"
const PIER_PATH: String = "res://data/gateways/waypoint_capitol_pier.tres"

## Zones whose bind point is the centroid of their own non-origin spawn
## points. Named so a rename is loud; leg 1's sweep covers new zones.
const CENTROID_ZONES: Array = [
	"zone_dark_highlands",
	"zone_forest_meadow",
	"zone_nexus_central",
	"zone_starter_plains",
	"zone_village_center",
	# The three that authored nothing until the ring rule gave their spawn
	# tables real camps: bear+order preserved, camps at evenly spaced fractions
	# of the zone's own radius.
	"zone_gull_island",
	"zone_sun_pans",
	"zone_sundered_sea",
]

## The instanced depths authors one origin spawn point plus a spawn-table
## shelf; its stand point is the shelf centroid its boss floor derives.
const SHELF_ZONE: String = "zone_dungeon_forest_depths"

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _finish() -> void:
	print("--- ZONE STAND POINTS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _run() -> void:
	# The catalog is read from the directory, not DataService: this is a
	# --script run, and a service asked during boot can read a null record as
	# "not set" -- a false pass the gateway lane already paid for once.
	var zones: Array = []
	for rel in _tres_files(ZONE_DIR):
		var rec = load("res://" + rel)
		if rec != null and ("bind_point" in rec):
			zones.append(rec)
	var by_id := {}
	for rec in zones:
		by_id[str(rec.id)] = rec

	if zones.size() >= 10:
		_ok("the catalog carries its zone records (%d)" % zones.size())
	else:
		_fail("expected at least 10 zone records, got %d" % zones.size())

	# Law 1: an AUTHORED bind point is a place, not the origin. `bind_point` is
	# declared on the schema, so `in rec` answers true even when the record
	# never wrote the line and the value is the script default -- the file text
	# is what distinguishes an authored place from a defaulted origin.
	var authored: Array = []
	var files: Dictionary = {}
	for rel in _tres_files(ZONE_DIR):
		var rec = load("res://" + rel)
		if rec == null or not ("bind_point" in rec):
			continue
		var text := FileAccess.get_file_as_string("res://" + rel)
		var writes_bind := false
		for line in text.split("\n"):
			if line.strip_edges().begins_with("bind_point ="):
				writes_bind = true
				break
		files[str(rec.id)] = writes_bind
		if writes_bind:
			authored.append(rec)
	var at_origin: Array = []
	var outside: Array = []
	for rec in authored:
		var bind: Vector3 = rec.bind_point
		if bind.length_squared() < 0.000001:
			at_origin.append(str(rec.id))
			continue
		var flat := Vector2(bind.x, bind.z).length()
		var radius := float(rec.zone_radius)
		if radius > 0.0 and flat > radius:
			outside.append("%s %s (radius %.0f)" % [str(rec.id), str(bind), radius])
	_check("no zone AUTHORS the world origin as its bind point (%d author one)" % authored.size(),
		at_origin.is_empty(), ", ".join(at_origin))
	_check("every authored bind point lies inside its own zone radius", outside.is_empty(), ", ".join(outside))

	# Law 2: the five centroids are the arithmetic, not a typed number.
	var wrong: Array = []
	for zid in CENTROID_ZONES:
		var rec = by_id.get(zid)
		if rec == null:
			wrong.append("%s missing" % zid)
			continue
		var sum := Vector3.ZERO
		var seats := 0
		for point in rec.spawn_points:
			if point is Vector3 and (point as Vector3).length_squared() > 0.000001:
				sum += point
				seats += 1
		if seats == 0:
			wrong.append("%s authors no non-origin spawn point" % zid)
			continue
		var centroid: Vector3 = sum / float(seats)
		var bind: Vector3 = rec.bind_point
		if not bind.is_equal_approx(centroid) and bind.distance_to(centroid) > TOL:
			wrong.append("%s bind=%s centroid=%s" % [zid, str(bind), str(centroid)])
		elif seats > 0:
			_ok("%s binds its spawn-point centroid %s (%d seats)" % [zid, str(centroid), seats])
	_check("every centroid zone binds the centroid of its own spawn points", wrong.is_empty(), ", ".join(wrong))

	# Law 3: the depths' place is its shelf centroid, the boss floor's point.
	var ds = root.get_node_or_null("DataService")
	var ss = root.get_node_or_null("SpawnService")
	var depths = by_id.get(SHELF_ZONE)
	var shelf_pos := Vector3.ZERO
	var shelf_reason := "no SpawnService in a --script run"
	if ds != null and ds.has_method("load_spawn_tables"):
		ds.load_spawn_tables()
	if ss != null and depths != null:
		var shelf: Dictionary = ss.instance_boss_position(depths)
		shelf_pos = shelf.get("position", Vector3.ZERO)
		shelf_reason = str(shelf.get("refusal", ""))
	var depths_bind: Vector3 = depths.bind_point if depths != null else Vector3.ZERO
	_check("the depths bind the shelf centroid its boss floor derives",
		depths != null and shelf_reason == "" and shelf_pos.length_squared() > 0.000001
			and depths_bind.distance_to(shelf_pos) <= TOL,
		"bind=%s shelf=%s refusal='%s'" % [str(depths_bind), str(shelf_pos), shelf_reason])

	# No zone may answer the law with a silent origin. A zone either names a
	# place, or refuses BY NAME and names itself -- the three zones that author
	# neither a bind point nor a non-origin spawn point are listed, not excused.
	var placeless: Array = []
	var silent: Array = []
	for rec in zones:
		var answer: Dictionary = PINS.zone_stand_point(rec)
		var pos: Vector3 = answer.get("position", Vector3.ZERO)
		var reason := str(answer.get("refusal", ""))
		if reason == "":
			if pos.length_squared() < 0.000001:
				silent.append("%s answered the origin with no refusal" % str(rec.id))
		else:
			if not reason.contains(str(rec.id)):
				silent.append("%s refused without naming itself" % str(rec.id))
			placeless.append(str(rec.id))
	_check("no zone answers the stand-point law with a silent origin", silent.is_empty(), ", ".join(silent))
	# The placeless set is a fact about the data, so it is stated rather than
	# hidden: these zones author no bind point and no non-origin spawn point.
	placeless.sort()
	# The set is derived, not asserted from memory: a zone is placeless when it
	# authors no bind point AND has no non-origin spawn point to fall back on.
	var derived_placeless: Array = []
	for rec in zones:
		if files.get(str(rec.id), false):
			continue
		var seats := 0
		for point in rec.spawn_points:
			if point is Vector3 and (point as Vector3).length_squared() > 0.000001:
				seats += 1
		if seats == 0:
			derived_placeless.append(str(rec.id))
	derived_placeless.sort()
	_check("the placeless set is exactly the zones that author nothing (%s)" % str(placeless),
		placeless == derived_placeless, "expected %s got %s" % [str(derived_placeless), str(placeless)])
	# Every shipped zone names a seat now: the three that refused (gull island,
	# sun pans, sundered sea) authored nothing at all, and the ring rule gave
	# their tables real camps rather than a coordinate invented here.
	_check("no shipped zone is placeless (%d zones, %d placeless)" % [zones.size(), placeless.size()],
		placeless.is_empty(), ", ".join(placeless))

	# The law's other three doors, on synthetic records.
	var authored_zone := {
		"id": "zone_authored",
		"bind_point": Vector3(0.0, 1.0, -90.0),
		"spawn_points": [Vector3(5.0, 0.0, 5.0)],
	}
	var authored_pt: Dictionary = PINS.zone_stand_point(authored_zone)
	var authored_pos: Vector3 = authored_pt.get("position", Vector3.ZERO)
	_check("an authored bind point wins over the spawn-point centroid",
		str(authored_pt.get("refusal", "")) == "" and authored_pos.is_equal_approx(Vector3(0.0, 1.0, -90.0)),
		"position=%s" % str(authored_pos))
	var cancels := {
		"id": "zone_cancels",
		"bind_point": Vector3.ZERO,
		"spawn_points": [Vector3(40.0, 0.0, 0.0), Vector3(-40.0, 0.0, 0.0)],
	}
	var cancels_pt: Dictionary = PINS.zone_stand_point(cancels)
	_check("a centroid that cancels to the origin refuses by name",
		str(cancels_pt.get("refusal", "")).contains("zone_cancels")
			and str(cancels_pt.get("refusal", "")).contains("centroid is the origin"),
		"refusal='%s'" % str(cancels_pt.get("refusal", "")))
	var nowhere := {
		"id": "zone_nowhere",
		"bind_point": Vector3.ZERO,
		"spawn_points": [Vector3.ZERO],
	}
	var nowhere_pt: Dictionary = PINS.zone_stand_point(nowhere)
	_check("a zone with nothing to derive from refuses by name",
		str(nowhere_pt.get("refusal", "")).contains("zone_nowhere")
			and str(nowhere_pt.get("refusal", "")).contains("no place a body can stand"),
		"refusal='%s'" % str(nowhere_pt.get("refusal", "")))

	# Law 4 (round 83): the capitol pair. A travel door's authored destination
	# is a point in its DESTINATION zone's planar frame, and `use_gateway`
	# assigns that point as it stands -- so the planar frame IS the frame the
	# door uses, and this leg is judged in it. The pier is a STONE, not a door
	# (`is_anchor`), so it moves nobody.
	var capitol = by_id.get(CAPITOL_ZONE)
	var door = load(NEXUS_DOOR_PATH)
	var pier = load(PIER_PATH)
	_check("the capitol has a zone record", capitol != null, CAPITOL_ZONE)
	_check("the capitol has its travel door", door != null, NEXUS_DOOR_PATH)
	_check("the capitol has its pier stone", pier != null, PIER_PATH)
	if capitol != null and door != null and pier != null:
		var radius := float(capitol.zone_radius)
		var door_dest: Vector3 = door.destination_position
		var door_flat: float = Vector2(door_dest.x, door_dest.z).length()
		_check("the door names the capitol as its destination",
			str(door.destination_zone_id) == CAPITOL_ZONE, str(door.destination_zone_id))
		_check("the door is a travel door, not an anchor",
			not bool(door.get("is_anchor")), "is_anchor=%s" % str(door.get("is_anchor")))
		_check("the door's destination lies inside the capitol in the frame the door uses",
			door_flat <= radius,
			"destination=%s flat=%.1f m radius=%.0f m" % [str(door_dest), door_flat, radius])
		var pier_dest: Vector3 = pier.destination_position
		var pier_flat: float = Vector2(pier_dest.x, pier_dest.z).length()
		_check("the pier stone is an anchor, so it moves no body",
			bool(pier.get("is_anchor")) and str(pier.source_zone_id) == str(pier.destination_zone_id),
			"is_anchor=%s %s -> %s" % [str(pier.get("is_anchor")), str(pier.source_zone_id), str(pier.destination_zone_id)])
		_check("the pier's destination also lies inside the capitol in its planar frame",
			pier_flat <= radius,
			"destination=%s flat=%.1f m radius=%.0f m" % [str(pier_dest), pier_flat, radius])
		# The gap, printed rather than hidden. The planar point is a WORLD metre
		# for the door, so on the globe it lands a whole radius from the seat:
		# 31415.9 m is pi x the planet radius, the antipode of the seat direction.
		# This number is a TOP-DOOR fix (WorldService.use_gateway must convert
		# through the destination zone's own frame), not a data edit -- a globe
		# point in a zone-local field would break every planar room.
		var r_m: float = ZS.world_radius()
		var seat: Vector3 = capitol.zone_seat_dir
		var landed: Vector3 = door_dest if not door_dest.is_zero_approx() else (capitol.bind_point as Vector3)
		var globe_arc: float = landed.normalized().angle_to(seat.normalized()) * r_m
		print("  NOTE: the travel door assigns %s to global_position as it stands, so on the globe it lands %.1f m of arc from the capitol's seat (radius %.0f m). The fix is a conversion in WorldService.use_gateway." % [str(landed), globe_arc, radius])
		_check("the door's authored point is zone-local metres, not a globe point",
			landed.length() < r_m * 0.5,
			"|destination| = %.1f m against a planet radius of %.0f m" % [landed.length(), r_m])
	_finish()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_ok("%s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail("%s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _tres_files(dir_path: String) -> Array:
	var out: Array = []
	_collect_tres(dir_path, out)
	return out


func _collect_tres(dir_path: String, out: Array) -> void:
	var dir := DirAccess.open("res://" + dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if dir.current_is_dir():
			if not entry.begins_with("."):
				_collect_tres(dir_path + "/" + entry, out)
		elif entry.ends_with(".tres"):
			out.append(dir_path + "/" + entry)
		entry = dir.get_next()
	dir.list_dir_end()
