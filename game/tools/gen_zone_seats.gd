## gen_zone_seats -- print each zone's GLOBE seat direction, from its own data.
##
## WHY: a zone's authored coordinates are metres in a PLANAR frame (x east,
## z north of the world's plaza). On the globe that frame is meaningless, so
## `ZoneData.contains_position` measured a Euclidean distance from the PLANET
## CENTRE: a body standing on the surface at radius + relief was judged by how
## HIGH it stood, not where it stood (round 75). A zone's globe disc is an ARC
## around a SEAT DIRECTION, and that direction is data -- this tool derives it
## from the record's own seat (`bind_point`, else `zone_center`) through the
## SAME law `ZoneSpawner.planar_to_surface` uses (plaza tangent frame, reach =
## metres / planet radius), so the authored number cannot drift from the law.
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


## The unit seat direction for a planar point on the plaza frame.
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
	for n in names:
		var zone = load(ZONE_DIR + n + ".tres")
		if zone == null:
			printerr("gen_zone_seats: %s does not load" % n)
			continue
		var seat: Vector3 = zone.get("bind_point")
		if seat == Vector3.ZERO:
			seat = zone.get("zone_center")
		if is_globe_zone(zone):
			var d: Vector3 = seat_dir_for(seat, PLANET_RADIUS_M)
			n_globe += 1
			print("%-28s radius=%6.1f seat=%s seat_dir=Vector3(%.9f, %.9f, %.9f)" % [
				str(zone.get("id")), float(zone.get("zone_radius")), str(seat), d.x, d.y, d.z])
		else:
			n_planar += 1
			print("%-28s PLANAR frame (instanced/subworld) -- no seat dir" % str(zone.get("id")))
	# The roster seats, measured against the authored zones: the census the gate pins.
	var content = load("res://data/world_content/world_content_main.tres")
	if content != null:
		var rows: Array = content.get("town_npcs")
		var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
		var Ds = load("res://core/schemas/zone_data.gd")
		var capitol_dir: Vector3 = TerrainGen.capitol_plaza_dir()
		print("\nroster (17 rows):")
		for row in rows:
			var npc_id := str(row.get("npc_id", ""))
			var npc = load("res://data/npc/%s.tres" % npc_id)
			if npc == null:
				print("  %-30s NO NPCDATA" % npc_id)
				continue
			var up: Vector3 = capitol_dir if str(row.get("frame", "")) == "capitol" else PLAZA_UP
			# The row's own bearing + reach on its plaza frame, so the dir is honest.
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
			if zone != null:
				var sd: Vector3 = seat_dir_for(zone.get("bind_point") if zone.get("bind_point") != Vector3.ZERO else zone.get("zone_center"), PLANET_RADIUS_M)
				arc = npc_dir.angle_to(sd) * PLANET_RADIUS_M
				contained = arc <= float(zone.get("zone_radius"))
			print("  %-30s frame=%-7s zone=%-24s arc_to_seat=%8.1f m  contained=%s" % [
				npc_id, str(row.get("frame", "")), zone_id, arc, str(contained)])
	print("\n%d globe zones, %d planar-frame zones" % [n_globe, n_planar])
	quit(0)
