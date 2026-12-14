## test_room_id_law.gd - one answer to "is this id a room?".
##
## A room id and a zone id are both strings. `ZoneManager.get_zone()` answers
## null for either kind of mistake, and the horde made it: it asked
## `get_zone("instance_1")`, got null, and spawned a second "Vault Warden" at
## the world origin beside the room's own boss. That call site was fixed, but
## nothing stopped the next service from guessing -- so the question has ONE
## home now (`resolve_zone_or_room`), and this gate holds it:
##
##   a zone   -> kind "zone",  the zone, its authored seat + radius
##   a room   -> kind "room",  its BASE zone, the shelf-derived seat + radius
##   neither  -> kind "",      a refusal that names the id
##
## The last section sweeps `game/core` for the defect class itself: a
## `get_zone(...)` call handed an instance id.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const OPEN_ZONE: String = "zone_starter_plains"
const OWNER: String = "room_law_owner"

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


func _finish() -> void:
	# A test that asserted nothing has not passed; it has failed to run.
	if _pass + _fail == 0:
		printerr("test_room_id_law: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== room id law: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== room id law: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SpawnService")
	_check(zm != null and ds != null and svc != null,
		"ZoneManager + DataService + SpawnService are up")
	if zm == null or ds == null or svc == null:
		_finish()
		return
	_check(zm.has_method("resolve_zone_or_room") and zm.has_method("is_room_id"),
		"ZoneManager answers 'what is this id?' through one door")
	if not zm.has_method("resolve_zone_or_room"):
		_finish()
		return

	# A --script boot has no persisted zone store; register the two records the
	# laws are about, the same way the instance gates do.
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))
	zm.register_zone(load("res://data/zones/%s.tres" % OPEN_ZONE))

	# --- 1. a zone id is a zone ----------------------------------------------
	var open_zone = ds.get_zone(OPEN_ZONE)
	var open_answer: Dictionary = zm.resolve_zone_or_room(OPEN_ZONE)
	_check(str(open_answer.get("kind", "")) == "zone" and open_answer.get("zone", null) == open_zone,
		"a zone id resolves to its own zone (kind='%s')" % str(open_answer.get("kind", "")))
	_check(str(open_answer.get("base_zone_id", "")) == OPEN_ZONE,
		"and names itself as its base zone")
	var authored_seat: Vector3 = open_zone.bind_point
	_check(open_answer.get("seat", Vector3.ZERO).is_equal_approx(authored_seat)
			and not (open_answer.get("seat", Vector3.ZERO) as Vector3).is_zero_approx(),
		"its seat is the authored bind point, not the origin (%s)" % str(open_answer.get("seat", Vector3.ZERO)))
	_check(float(open_answer.get("radius", 0.0)) == float(open_zone.zone_radius)
			and float(open_answer.get("radius", 0.0)) > 0.0,
		"its radius is the authored one (%.1f)" % float(open_answer.get("radius", 0.0)))
	_check(zm.is_room_id(OPEN_ZONE) == false, "and a zone is not a room")

	# --- 2. a room id is a room, seated on its own shelf ---------------------
	var room: String = zm.create_instance(ZONE, OWNER)
	_check(room != "", "a depths room mints (%s)" % room)
	if room == "":
		_finish()
		return
	var room_answer: Dictionary = zm.resolve_zone_or_room(room)
	_check(str(room_answer.get("kind", "")) == "room", "the room id resolves as a room")
	var base_zone = ds.get_zone(ZONE)
	var expected_seat: Dictionary = svc.instance_boss_position(base_zone)
	# A room stands in its OWN space: the shelf floor dropped by the depth the
	# zone record authors (`instance_room_depth`). The number is DATA, so the
	# same dungeon answers the same floor line on every visit.
	var depth: float = float(base_zone.instance_room_depth)
	var expected_pos: Vector3 = zm.room_space_point(
		expected_seat.get("position", Vector3.ZERO), depth)
	_check(depth > 0.0 and expected_pos.y <= expected_seat.get("position", Vector3.ZERO).y - 100.0,
		"the dungeon record authors its own room floor depth (%.1f m)" % depth)
	_check(str(room_answer.get("base_zone_id", "")) == ZONE,
		"and answers its BASE zone ('%s')" % str(room_answer.get("base_zone_id", "")))
	_check(room_answer.get("zone", null) == base_zone,
		"with the base zone record, not null")
	_check((room_answer.get("seat", Vector3.ZERO) as Vector3).is_equal_approx(expected_pos)
			and not expected_pos.is_zero_approx(),
		"its seat is the shelf floor in the room's own space (room=%s boss=%s)" % [
			str(room_answer.get("seat", Vector3.ZERO)), str(expected_pos)])
	_check(float(room_answer.get("radius", 0.0)) == float(base_zone.zone_radius),
		"its radius is the base zone's (%.1f)" % float(room_answer.get("radius", 0.0)))
	_check(zm.is_room_id(room), "and it IS a room")
	# A ROOM'S HEIGHT IS THE RECORD'S, NOT A COUNT. The room used to stand one
	# storey per live instance (the global id counter), so the same dungeon moved
	# on every visit. A second visit must answer the very same floor line.
	var revisit: String = str(zm.create_instance(ZONE, OWNER + "_revisit"))
	var revisit_seat: Vector3 = Vector3.ZERO
	if revisit != "":
		revisit_seat = zm.resolve_zone_or_room(revisit).get("seat", Vector3.ZERO)
	_check(revisit != "" and revisit_seat.is_equal_approx(expected_pos),
		"a second visit to the same dungeon stands on the SAME floor (%s vs %s)" % [
			str(revisit_seat), str(expected_pos)])
	if revisit != "":
		zm.destroy_instance(revisit)
	# One floor line serves both rooms, so the geometry is shared: the room that
	# leaves must not take the floor from the room still standing on it.
	var kept_slab = zm._room_floors.get(room)
	_check(kept_slab != null and is_instance_valid(kept_slab) \
			and not (kept_slab as Node).is_queued_for_deletion(),
		"the first room keeps its floor after the second visit leaves")

	# --- 3. the horde asks the door, and rings the room's own seat -----------
	var horde = root.get_node_or_null("HordeEventService")
	if horde != null and horde.has_method("_zone_center_radius"):
		var ring: Array = horde._zone_center_radius(room)
		_check(ring.size() == 2 and (ring[0] as Vector3).is_equal_approx(expected_pos),
			"the horde rings a room at its derived seat, not the origin (%s)" % str(ring[0] if ring.size() > 0 else null))
		# An open zone's RING centre is its authored `zone_center`, which the
		# plains authors as the origin -- that is a legitimate area centre. The
		# law this gate holds is that a ROOM's centre is never the origin by
		# omission: a zone may name it, a room must derive it.
		var open_ring: Array = horde._zone_center_radius(OPEN_ZONE)
		_check(open_ring.size() == 2 and (open_ring[0] as Vector3).is_equal_approx(open_zone.zone_center),
			"and an open zone still rings at its authored centre (%s)" % str(open_ring[0] if open_ring.size() > 0 else null))
	else:
		_check(false, "HordeEventService is up and its ring resolver is reachable")

	# --- 4. an unknown id refuses by name ------------------------------------
	var unknown: Dictionary = zm.resolve_zone_or_room("zone_absent_from_the_catalog")
	_check(str(unknown.get("kind", "")) == "" and str(unknown.get("refusal", "")).contains("zone_absent_from_the_catalog"),
		"an unknown id refuses and names it ('%s')" % str(unknown.get("refusal", "")))
	var empty: Dictionary = zm.resolve_zone_or_room("")
	_check(str(empty.get("refusal", "")) == "no id to resolve",
		"an empty id refuses with its own reason ('%s')" % str(empty.get("refusal", "")))
	_check(not zm.is_room_id("instance_absent_x"), "and a dead/unknown room id is not a room")

	# A room whose base zone is not authored must refuse rather than fall back
	# to the world origin. Injected as a record because create_instance refuses
	# an unauthored base zone long before a seat would be asked for.
	var ghost := "instance_room_law_ghost"
	zm._instances[ghost] = {"base_zone_id": "zone_absent_base_x", "owner_id": "ghost_owner"}
	var ghost_answer: Dictionary = zm.resolve_zone_or_room(ghost)
	_check(str(ghost_answer.get("kind", "")) == "room"
			and str(ghost_answer.get("refusal", "")).contains("zone_absent_base_x")
			and (ghost_answer.get("seat", Vector3.ZERO) as Vector3).is_zero_approx(),
		"a room whose base zone is missing refuses instead of seating it (%s)" % str(ghost_answer.get("refusal", "")))
	zm._instances.erase(ghost)

	# --- 5. the sweep: no get_zone(...) call is handed an instance id --------
	# The exact defect class, source-text only (a comment is not a call). This
	# is deliberately narrow: it does not judge every get_zone() argument, it
	# judges the one that has already shipped a bug twice.
	var offenders: Array = []
	_sweep(ProjectSettings.globalize_path("res://core"), offenders)
	_check(offenders.is_empty(),
		"no call in game/core hands an instance id to get_zone() (%d offenders)" % offenders.size())
	for line in offenders:
		printerr("  ", line)

	zm.destroy_instance(room)
	_finish()


## Every non-comment line in `dir` that calls `get_zone(` with an instance-flavoured
## argument. A comment mentioning the defect is documentation, not a call site.
func _sweep(dir_path: String, offenders: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full: String = dir_path.path_join(name)
		if dir.current_is_dir():
			if not name.begins_with("."):
				_sweep(full, offenders)
		elif name.ends_with(".gd"):
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				var n := 0
				while not f.eof_reached():
					var line := f.get_line()
					n += 1
					var stripped := line.strip_edges()
					if stripped.begins_with("#"):
						continue
					if line.contains("get_zone(") and line.to_lower().contains("instance"):
						offenders.append("%s:%d %s" % [full.get_file(), n, stripped])
		name = dir.get_next()
	dir.list_dir_end()
