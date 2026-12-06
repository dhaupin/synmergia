## test_arena_cover_records - the arena's cover pattern is CONTENT, not code.
##
## `arena_instance.gd` carried `COVER_LAYOUT` and `ELIM_COVER_LAYOUT` (two
## eight-spot arrays) and a per-mode `rock_size` vector. #192 lists arena cover
## as world content that belongs in a record; this is that move, and this is the
## gate that keeps it moved.
##
## Legs:
##   1. both arena zones resolve a WorldContentData record through DataService,
##      each validates, and each covers the mode its own zone authors;
##   2. the room the zone BUILDS carries exactly the record's spots, at the
##      record's offsets times the room's half-extent, with the record's box --
##      a row edited into the .tres reaches the drawn room;
##   3. the literals are GONE from the scene (no `COVER_LAYOUT`, no per-mode
##      rock-size literal), so there is no second copy to drift;
##   4. a zone with no record builds NO cover and names the missing record;
##   5. a mode the record does not cover refuses by name (an arena asking for a
##      pattern nobody authored is a content hole, not a default);
##   6. a ROYALE room stays bare and is not a refusal -- that mode draws no
##      cover by design.
##
## Run: godot --headless --path game --script res://tests/test_arena_cover_records.gd
extends SceneTree

const ARENA_SCENE := "res://scenes/instances/arena_instance.gd"
const ELIM_ZONE: String = "zone_arena_coliseum"      # instance_mode 0
const TDM_ZONE: String = "zone_arena_sandpit"        # instance_mode 1
const ROYALE_ZONE: String = "zone_royale_valley"     # instance_mode 2
const WORLD_CONTENT := preload("res://core/schemas/world_content_data.gd")
const SOURCE := "res://scenes/instances/arena_instance.gd"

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
	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	_check(ds != null and zm != null, "DataService + ZoneManager are up")
	if ds == null or zm == null:
		_finish()
		return
	zm.load_zones()

	# --- 1. the records are data, and they validate ------------------------
	var elim_rec = ds.get_world_content(ELIM_ZONE)
	var tdm_rec = ds.get_world_content(TDM_ZONE)
	_check(elim_rec != null, "the coliseum's cover record loads (%s)" % WORLD_CONTENT.record_path(ELIM_ZONE))
	_check(tdm_rec != null, "the sandpit's cover record loads (%s)" % WORLD_CONTENT.record_path(TDM_ZONE))
	if elim_rec == null or tdm_rec == null:
		_finish()
		return
	_check(elim_rec.is_valid(), "the coliseum record validates (cover alone is a room)")
	_check(tdm_rec.is_valid(), "the sandpit record validates")
	_check((elim_rec.get("arena_covers") as Array).size() == 1
			and (tdm_rec.get("arena_covers") as Array).size() == 1,
		"each record authors exactly one row (one pattern per mode)")
	_check(elim_rec.arena_cover_refusal(0) == "", "the coliseum covers mode 0 (ELIMINATION) by name")
	_check(tdm_rec.arena_cover_refusal(1) == "", "the sandpit covers mode 1 (TEAM_DEATHMATCH) by name")

	# --- 2. the built room carries the record's spots ----------------------
	var elim_room = await _build(zm, ELIM_ZONE)
	var tdm_room = await _build(zm, TDM_ZONE)
	_check(elim_room != null and tdm_room != null, "both arena rooms build from their zone records")
	if elim_room != null and tdm_room != null:
		_check_room_matches(elim_room, elim_rec, 0, "coliseum")
		_check_room_matches(tdm_room, tdm_rec, 1, "sandpit")
		_check(elim_room.cover_refusal == "", "the coliseum room reports no cover refusal")
		_check(tdm_room.cover_refusal == "", "the sandpit room reports no cover refusal")
		elim_room.queue_free()
		tdm_room.queue_free()
		await process_frame

	# --- 3. the literals are gone ------------------------------------------
	var src := FileAccess.get_file_as_string(SOURCE)
	_check(src != "", "the arena scene's source is readable (the gone-leg has teeth)")
	_check(not src.contains("COVER_LAYOUT"), "no COVER_LAYOUT literal remains in the scene")
	_check(not src.contains("Vector3(3, 7, 3)") and not src.contains("Vector3(6, 5, 3)"),
		"no per-mode rock-size literal remains in the scene")

	# --- 4. a zone with no record builds no cover, and says which record ---
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	var orphan = ZoneDataScript.new()
	orphan.id = "zone_arena_no_record"
	orphan.zone_radius = 100.0
	orphan.instance_mode = 1
	var orphan_room = await _build_from(orphan)
	_check(orphan_room != null, "a room still builds for a zone whose cover record is missing")
	if orphan_room != null:
		_check(_rock_count(orphan_room) == 0, "and it stands BARE rather than inventing a pattern")
		_check(orphan_room.cover_refusal.contains("no cover record")
				and orphan_room.cover_refusal.contains(orphan.id),
			"naming the missing record: '%s'" % orphan_room.cover_refusal)
		orphan_room.queue_free()
		await process_frame

	# --- 5. a mode the record does not cover refuses by name ---------------
	var why: String = elim_rec.arena_cover_refusal(1)
	_check(why != "" and why.contains("no arena cover row for mode 1"),
		"a mode with no row refuses by name: '%s'" % why)

	# --- 6. ROYALE stays bare on purpose ----------------------------------
	var roy = await _build(zm, ROYALE_ZONE)
	if roy != null:
		_check(_rock_count(roy) == 0, "the royale room stays bare (terrain cover is the valley's)")
		roy.queue_free()
		await process_frame
	_finish()


func _build(zm, zone_id: String):
	return await _build_from(zm.get_zone(zone_id))


func _build_from(zone):
	if zone == null:
		_check(false, "zone record resolves for the room under test")
		return null
	var ArenaScene = load(ARENA_SCENE)
	var room = ArenaScene.new()
	room.zone_data = zone
	root.add_child(room)
	await process_frame
	return room


## Every covered spot the room built must equal the row it came from, scaled by
## the room's own half-extent, with the row's box.
func _check_room_matches(room, record, mode: int, label: String) -> void:
	var row: Dictionary = record.arena_cover(mode)
	var spots: Array = row.get("layout", [])
	var box: Vector3 = row.get("rock_size", Vector3.ZERO)
	var zone = room.zone_data
	var half: float = float(zone.zone_radius) * 0.5
	var built: Array = _rock_positions(room)
	_check(built.size() == spots.size(),
		"%s room built %d cover piece(s) for %d authored row(s)" % [label, built.size(), spots.size()])
	var all_match := built.size() == spots.size()
	for i in mini(built.size(), spots.size()):
		var want: Vector3 = Vector3(spots[i].x * half, 0.0, spots[i].y * half)
		if not (built[i] as Vector3).is_equal_approx(want):
			all_match = false
			printerr("   spot %d: built %s, record wants %s" % [i, str(built[i]), str(want)])
	_check(all_match, "%s cover spots are EXACTLY the record's offsets x its half-extent (%.1f m)" % [label, half])
	_check(_rock_size(room).is_equal_approx(box),
		"%s cover box is the record's %.1f x %.1f x %.1f m" % [label, box.x, box.y, box.z])


func _rock_positions(room) -> Array:
	var out: Array = []
	for c in room.get_children():
		if String(c.name).begins_with("CoverRock_"):
			out.append(c.position)
	return out


func _rock_count(room) -> int:
	var n := 0
	for c in room.get_children():
		if String(c.name).begins_with("CoverRock_"):
			n += 1
	return n


func _rock_size(room) -> Vector3:
	for c in room.get_children():
		if String(c.name).begins_with("CoverRock_"):
			for k in c.get_children():
				var col := k as CollisionShape3D
				if col != null and col.shape is BoxShape3D:
					return (col.shape as BoxShape3D).size
	return Vector3.ZERO


func _finish() -> void:
	print("--- ARENA COVER RECORDS: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
