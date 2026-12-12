## test_zone_containment_arc -- a zone on a globe is an ARC, not a height.
##
## Measured (round 74/75): `ZoneData.contains_position` compared a Euclidean
## distance from the PLANET CENTRE. That measures how HIGH a body stands, not
## where it stands. The village elder's authored seat is 26.1 m of ground arc
## from the plaza, but the body's radius carries ~60 m of terrain relief, so it
## read 20,060 m from the centre and fell OUTSIDE the 150 m Haven disc -- while
## the 250 m gull-island disc, a different place, claimed it. Five shipped town
## NPCs and the hero's own boot re-assert were re-homed that way.
##
## The fix is two laws that cannot drift apart:
##
##   * the DATA states each globe zone's SEAT DIRECTION (`zone_seat_dir`),
##     derived from the record's own planar seat by `tools/gen_zone_seats.gd`
##     through the plaza tangent frame `ZoneSpawner.planar_to_surface` uses;
##   * `ZoneData.contains_surface(position, planet_radius)` answers containment
##     as ground ARC (angle to the seat times the radius), and
##     `ZoneManager._zone_holds` is the ONE door every claim path asks.
##
## Negative controls ride in the file: the OLD centre-distance law must say NO
## to every seat the new law says YES to (so a law that always answers yes
## cannot make this gate green), a body 2 m beyond the radius must be refused,
## the antipode must be in no zone, and a planar position must keep the planar
## answer.
extends SceneTree

const ZONE_DIR := "res://data/zones/"
## The shipped world radius the zone seams and the seat directions use.
const PLANET_R := 20000.0
## Terrain relief above the bare shell at the plaza (measured ~60 m on the
## 20 km world; the defect is the same at every radius because the discs are
## far smaller than the relief).
const RELIEF_M := 60.0
const CONTENT := "res://data/world_content/world_content_main.tres"
const VILLAGE := "res://data/zones/zone_village_center.tres"

## The globe zones: a record that is not an instance room and not a subworld.
const GLOBE_ZONE_IDS := [
	"zone_village_center", "zone_nexus_central", "zone_starter_plains",
	"zone_forest_meadow", "zone_gull_island", "zone_sun_pans",
	"zone_sundered_sea", "zone_dark_highlands",
]
## Zones that hold their own frame and must NOT author a seat direction.
const PLANAR_ZONE_IDS := [
	"zone_arena_coliseum", "zone_arena_sandpit", "zone_royale_valley",
	"zone_dungeon_forest_depths", "zone_dungeon_sunken_vault",
	"zone_deep_root_camp",
]

var _pass: int = 0


var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	if _pass + _fail == 0:
		printerr("test_zone_containment_arc: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== zone containment arc: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== zone containment arc: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _zone(id: String):
	var z = load(ZONE_DIR + id + ".tres")
	return z


## The row's own direction on its plaza frame (the same math the globe uses).
func _row_dir(row: Dictionary, plaza_up: Vector3) -> Vector3:
	var up: Vector3 = plaza_up.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length_squared() < 0.000001:
		east = Vector3(1, 0, 0).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	var bearing: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var reach: float = float(row.get("reach_rad", 0.0))
	return (up + east * (reach * cos(bearing)) + north * (reach * sin(bearing))).normalized()


## The OLD law, restated here so a negative control can prove the difference.
func _centre_distance_holds(zone, position: Vector3) -> bool:
	if float(zone.get("zone_radius")) > 0.0:
		return position.distance_to(zone.get("zone_center")) <= float(zone.get("zone_radius"))
	return false


func _claims_better(a, b) -> bool:
	if int(a.get("level_requirement")) != int(b.get("level_requirement")):
		return int(a.get("level_requirement")) > int(b.get("level_requirement"))
	return float(a.get("zone_radius")) < float(b.get("zone_radius"))


func _run() -> void:
	# --- 1. the DATA states every globe seat, and no planar zone does --------
	var globe: Array = []
	for id in GLOBE_ZONE_IDS:
		var z = _zone(id)
		if z == null:
			_check(false, "zone %s loads" % id)
			continue
		globe.append(z)
		var seat: Vector3 = z.get("zone_seat_dir")
		_check(seat.length_squared() > 0.25,
			"a globe zone authors a seat direction: %s" % id,
			"seat_dir=%s" % str(seat))
	for id in PLANAR_ZONE_IDS:
		var z = _zone(id)
		if z == null:
			_check(false, "zone %s loads" % id)
			continue
		var seat: Vector3 = z.get("zone_seat_dir")
		_check(seat.length_squared() < 0.25,
			"a room/subworld zone carries NO seat direction (its own frame): %s" % id,
			"seat_dir=%s" % str(seat))

	# --- 2. the roster's authored seats, measured on the shell ---------------
	var content = load(CONTENT)
	_check(content != null, "the world content record loads")
	var rows: Array = content.get("town_npcs") if content != null else []
	_check(rows.size() == 17, "the town roster names 17 seats", "%d rows" % rows.size())
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	var plaza_up := Vector3(1.0, 0.0, 0.0)  # globe_world SPAWN_LAT/LON 0, 0
	var capitol_up: Vector3 = TerrainGen.capitol_plaza_dir()
	var village_rows := 0
	var capitol_rows := 0
	for row in rows:
		var npc_id := str(row.get("npc_id", ""))
		var frame := str(row.get("frame", ""))
		var up: Vector3 = capitol_up if frame == "capitol" else plaza_up
		var dir: Vector3 = _row_dir(row, up)
		var pos: Vector3 = dir * (PLANET_R + RELIEF_M)
		var npc = load("res://data/npc/%s.tres" % npc_id)
		_check(npc != null, "npc record resolves: %s" % npc_id)
		if npc == null:
			continue
		var authored_id := str(npc.get("zone_id"))
		var authored = _zone(authored_id)
		_check(authored != null, "%s names a zone that exists" % npc_id, authored_id)
		if authored == null:
			continue
		if frame != "capitol":
			village_rows += 1
			# The MEASURED defect: the old law says NO to a seat 26-60 m from
			# the plaza, because the body stands 60 m high.
			_check(not _centre_distance_holds(authored, pos),
				"the old centre-distance law REFUSES %s (the defect)" % npc_id,
				"|pos|=%.1f m vs radius %.1f m" % [pos.length(), float(authored.get("zone_radius"))])
			_check(authored.contains_surface(pos, PLANET_R),
				"the arc law CONTAINS %s in its authored zone" % npc_id,
				"%s" % authored_id)
			_check(not authored.contains_position(pos),
				"and the planar law is still refused (the frame is stated, not guessed): %s" % npc_id)
			# The claim census: apply the rules the manager applies.
			var best = null
			for z in globe:
				if z.contains_surface(pos, PLANET_R):
					if best == null or _claims_better(z, best):
						best = z
			_check(best != null and str(best.get("id")) == authored_id,
				"the claim rule lands %s in its authored zone" % npc_id,
				"claimed=%s" % ("none" if best == null else str(best.get("id"))))
		else:
			capitol_rows += 1
			# ROUND 81 flipped this leg. It used to read "a capitol seat is
			# outside every globe disc": the capitol strand stands 979 m of arc
			# from the plaza, and the nexus record's seat direction was the
			# PLAZA's (derived from its planar bind point), so all nine capitol
			# seats fell outside their own 250 m disc and only the seat fallback
			# kept them. The record now states the capitol strand as its seat,
			# so the arc law contains every capitol seat in its authored zone.
			_check(authored.contains_surface(pos, PLANET_R),
				"the arc law CONTAINS the capitol seat in its authored zone: %s" % npc_id,
				"arc=%.1f m vs radius %.0f m" % [pos.normalized().angle_to(authored.get("zone_seat_dir").normalized()) * PLANET_R,
					float(authored.get("zone_radius"))])
			var best = null
			for z in globe:
				if z.contains_surface(pos, PLANET_R):
					if best == null or _claims_better(z, best):
						best = z
			_check(best != null and str(best.get("id")) == authored_id,
				"the claim rule lands the capitol seat in its authored zone: %s" % npc_id,
				"claimed=%s" % ("none" if best == null else str(best.get("id"))))
	_check(village_rows == 8, "the village roster holds 8 seats", "%d" % village_rows)
	_check(capitol_rows == 9, "the capitol roster holds 9 seats", "%d" % capitol_rows)

	# --- 3. the radius is the law: 2 m past the edge is outside -------------
	var village = _zone("zone_village_center")
	var seat: Vector3 = village.get("zone_seat_dir").normalized()
	var radius: float = float(village.get("zone_radius"))
	var north := Vector3(0, 1, 0)
	for arc_m in [radius - 2.0, radius + 2.0]:
		var angle: float = arc_m / PLANET_R
		var dir: Vector3 = (seat * cos(angle) + north * sin(angle)).normalized()
		var pos: Vector3 = dir * (PLANET_R + RELIEF_M)
		var inside: bool = village.contains_surface(pos, PLANET_R)
		_check(inside == (arc_m < radius),
			"an arc of %.1f m is %s the %.0f m disc" % [arc_m, "inside" if inside else "outside", radius],
			"inside=%s" % str(inside))

	# --- 4. negative controls ------------------------------------------------
	var antipode: Vector3 = -seat * (PLANET_R + RELIEF_M)
	var any_claim := false
	for z in globe:
		if z.contains_surface(antipode, PLANET_R):
			any_claim = true
	_check(not any_claim, "the antipode of the plaza is in no globe zone")
	# A planar position keeps the planar answer: 50 m north of the planar
	# origin is inside the 150 m Haven disc on a PLANE, and nowhere near its
	# seat on a 20 km shell.
	var planar_pos := Vector3(0, 0, 50)
	_check(village.contains_surface(planar_pos, 0.0),
		"planet_radius 0 keeps the planar law (a flat 50 m position is inside Haven)")
	_check(not village.contains_surface(planar_pos, PLANET_R),
		"the same position on a 20 km shell is 90 degrees off the seat, so outside",
		"arc=%.0f m" % (planar_pos.normalized().angle_to(seat) * PLANET_R))
	# A room zone has no seat: the shell radius changes nothing for it.
	var coliseum = _zone("zone_arena_coliseum")
	var room_pos := Vector3(0, 1, -40)
	_check(coliseum.contains_surface(room_pos, PLANET_R) == coliseum.contains_position(room_pos),
		"a room zone ignores the shell radius (its own frame rules)")


	# --- 5. the wiring: one door, and no stale call site ---------------------
	var src := FileAccess.get_file_as_string("res://core/services/zone_manager.gd")
	_check(src != "", "the zone manager source reads")
	var doors := src.count("_zone_holds(")
	var stale := src.count(".contains_position(")
	_check(doors >= 7, "every claim path asks _zone_holds", "%d call sites" % doors)
	_check(stale == 0, "no claim path still asks the planar law", "%d stale call(s)" % stale)
	var schema := FileAccess.get_file_as_string("res://core/schemas/zone_data.gd")
	_check(schema.contains("func contains_surface("), "the schema states the arc law")
	# The gateway landing check was the last caller outside the manager: it must
	# ask the ONE door, not the planar law, or a globe landing warns falsely.
	var world_src := FileAccess.get_file_as_string("res://core/services/world_service.gd")
	_check(world_src.count("holds_position(") >= 1, "the gateway landing asks the one containment door")
	_check(world_src.count(".contains_position(") == 0, "the gateway landing carries no planar copy")
	_check(src.contains("func holds_position("), "the manager states a public read of the door")

	_finish()
