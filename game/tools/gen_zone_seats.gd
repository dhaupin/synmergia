## gen_zone_seats -- print each zone's GLOBE seat direction, and say which FRAME
## the number belongs to.
##
## WHY: a zone's authored coordinates are metres in a PLANAR frame (x east,
## z north of the frame's anchor). On the globe that frame is meaningless, so
## `ZoneData.contains_position` measured a Euclidean distance from the PLANET
## CENTRE: a body standing on the surface at radius + relief was judged by how
## HIGH it stood, not where it stood (round 75). A zone's globe disc is an ARC
## around a SEAT DIRECTION, and the direction the claim law reads is the
## field `zone_seat_dir`.
##
## THE TRAP THIS TOOL NOW NAMES (round 83): the frame is not always the plaza.
## `SpawnService` converts a zone's planar point on that ZONE'S OWN island
## anchor, so a zone whose landmark stands far from the plaza measures its
## points from there. An earlier version of this tool derived every seat from
## the PLAZA and printed it as the answer, so the capitol census read 937-1005 m
## of arc for nine seats that stand 34 m from their own seat -- a passing number
## that was wrong by a whole frame. Each line now prints the AUTHORED
## `zone_seat_dir` (the claim law's field), the plaza derivation, and the arc
## between them, so a frame disagreement is printed by name instead of hidden.
##
## A record whose seat is its own frame (an instance room, the underworld camp)
## gets no seat direction: those zones keep the planar law.
##
## Run:  godot --headless --path game --script res://tools/gen_zone_seats.gd
extends SceneTree

const ZONE_DIR := "res://data/zones/"
## The shipped world radius the planar seats were authored against.
const PLANET_RADIUS_M := 20000.0
## The plaza the planar frame is centred on (globe_world SPAWN_LAT/LON 0, 0).
const PLAZA_UP := Vector3(1.0, 0.0, 0.0)
## An authored seat dir within this many metres of arc of a derivation belongs
## to that frame. Exact maths would be 0; this is the printed precision of a
## nine-decimal unit vector on a 20 km planet.
const FRAME_TOL_M := 1.0


## The unit seat direction for a planar point on a tangent frame's up vector.
static func seat_dir_for(planar: Vector3, planet_radius: float, up: Vector3 = PLAZA_UP) -> Vector3:
	var u: Vector3 = up.normalized()
	var flat := Vector2(planar.x, planar.z)
	var reach: float = flat.length() / maxf(planet_radius, 1.0)
	if reach <= 0.000001:
		return u
	var east: Vector3 = Vector3(0, 1, 0).cross(u)
	if east.length_squared() < 0.000001:
		east = Vector3(1, 0, 0).cross(u)
	east = east.normalized()
	var north: Vector3 = u.cross(east).normalized()
	var bearing: float = atan2(planar.z, planar.x)
	return (u + east * (reach * cos(bearing)) + north * (reach * sin(bearing))).normalized()


## Is this zone a globe disc at all? An instance room and a subworld camp hold
## their own local coordinates and must not be measured on the shell.
static func is_globe_zone(zone) -> bool:
	if zone == null:
		return false
	if bool(zone.get("is_instanced")):
		return false
	var wid := str(zone.get("world_id"))
	return wid.is_empty() or wid == "main"


## The field the claim law reads, or the plaza derivation when the record
## authors none. The second answer is printed as DERIVED so a reader knows the
## number was not authored.
static func seat_of(zone) -> Dictionary:
	var authored: Vector3 = zone.get("zone_seat_dir")
	if authored.length_squared() > 0.25:
		return {"dir": authored.normalized(), "authored": true}
	var seat: Vector3 = zone.get("bind_point")
	if seat == Vector3.ZERO:
		seat = zone.get("zone_center")
	return {"dir": seat_dir_for(seat, PLANET_RADIUS_M), "authored": false}


func _init() -> void:
	var names: Array = []
	var dir := DirAccess.open(ProjectSettings.globalize_path(ZONE_DIR))
	if dir == null:
		printerr("gen_zone_seats: cannot open ", ZONE_DIR)
		quit(2)
		return
	for f in dir.get_files():
		if f.ends_with(".tres"):
			names.append(f.get_basename())
	names.sort()
	var n_globe := 0
	var n_planar := 0
	var n_mismatch := 0
	for n in names:
		var zone = load(ZONE_DIR + n + ".tres")
		if zone == null:
			printerr("gen_zone_seats: %s does not load" % n)
			continue
		if not is_globe_zone(zone):
			n_planar += 1
			print("%-28s PLANAR frame (instanced/subworld) -- no seat dir" % str(zone.get("id")))
			continue
		var seat: Vector3 = zone.get("bind_point")
		if seat == Vector3.ZERO:
			seat = zone.get("zone_center")
		var plaza: Vector3 = seat_dir_for(seat, PLANET_RADIUS_M)
		var answer: Dictionary = seat_of(zone)
		var d: Vector3 = answer["dir"]
		var verdict := "AUTHORED"
		if not bool(answer["authored"]):
			verdict = "DERIVED (no authored seat dir)"
		var arc_to_plaza: float = d.angle_to(plaza) * PLANET_RADIUS_M
		if arc_to_plaza > FRAME_TOL_M:
			# The authored seat is NOT the plaza derivation. That is legal (the
			# capitol is its own landmark) but it must be printed, because a
			# reader who assumes the plaza gets a number off by this arc.
			verdict += "  FRAME DISAGREEMENT: plaza derivation is %.1f m of arc away" % arc_to_plaza
			n_mismatch += 1
		n_globe += 1
		print("%-28s radius=%6.1f seat=%s seat_dir=Vector3(%.9f, %.9f, %.9f)  %s" % [
			str(zone.get("id")), float(zone.get("zone_radius")), str(seat), d.x, d.y, d.z, verdict])
	# The roster seats, judged against the AUTHORED seat dir -- the same field
	# the claim law reads -- so the census cannot answer a different question.
	var content = load("res://data/world_content/world_content_main.tres")
	if content != null:
		var rows: Array = content.get("town_npcs")
		var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
		var capitol_dir: Vector3 = TerrainGen.capitol_plaza_dir()
		print("\nroster (%d rows), judged against the authored seat dir:" % rows.size())
		for row in rows:
			var npc_id := str(row.get("npc_id", ""))
			var npc = load("res://data/npc/%s.tres" % npc_id)
			if npc == null:
				print("  %-30s NO NPCDATA" % npc_id)
				continue
			var up: Vector3 = capitol_dir if str(row.get("frame", "")) == "capitol" else PLAZA_UP
			# The row's own bearing + reach on its frame, so the dir is honest.
			var u: Vector3 = up.normalized()
			var east: Vector3 = Vector3(0, 1, 0).cross(u).normalized()
			var north: Vector3 = u.cross(east).normalized()
			var b: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
			var reach: float = float(row.get("reach_rad", 0.0))
			var npc_dir: Vector3 = (u + east * (reach * cos(b)) + north * (reach * sin(b))).normalized()
			var zone_id := str(npc.get("zone_id"))
			var zone = load("res://data/zones/%s.tres" % zone_id)
			var arc := -1.0
			var contained := false
			var basis := "NO SEAT"
			if zone != null:
				var answer: Dictionary = seat_of(zone)
				basis = "authored" if bool(answer["authored"]) else "derived"
				arc = npc_dir.angle_to(answer["dir"]) * PLANET_RADIUS_M
				contained = arc <= float(zone.get("zone_radius"))
			print("  %-30s frame=%-7s zone=%-24s seat=%-8s arc=%8.1f m  contained=%s" % [
				npc_id, str(row.get("frame", "")), zone_id, basis, arc, str(contained)])
	print("\n%d globe zones, %d planar-frame zones, %d frame disagreement(s)" % [n_globe, n_planar, n_mismatch])
	quit(0)
