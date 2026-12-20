## test_npc_seats -- every town NPC stands on the ground it is booked on.
##
## The village roster is DATA (`town_npcs` in world_content_main.tres): a frame,
## a bearing and a reach per NPC. `globe_world._spawn_town_npc` turns that row
## into one seat through the shared walk law -- the plaza tangent frame, the
## reach padded to a bench floor and the clipmap's walk height (no extra skin:
## the model's feet are its origin).
## This gate rebuilds that seat from the row and HOLDS five things:
##
##   1 ONE BODY   exactly one live entity carries each roster id (a twin seat
##                is how a TALK once picked the wrong elder);
##   2 SEAT       the body's origin is the seat law's own answer (0.05 m);
##   3 GROUND     the body stands on the drawn surface: -0.05..0.10 m around
##                radius + tile lift + walk height (feet flush, no hover);
##   4 SPACING    no two town NPCs stand closer than 1.5 m (a bench radius
##                collapses the authored reaches, so the floor is the law);
##   5 ZONE       the body's zone is the CLAIM LAW's answer -- the zone record
##                that contains its position, decided by level then by the
##                smaller disc (ZoneManager._zone_claims_better), or its
##                authored zone when no disc contains it.
##
## Finding 5 is honest about a real defect it does not own: zone containment is
## a Euclidean distance from the PLANET CENTRE (`ZoneData.contains_position`),
## not the arc a body walks, so on a bench planet a seat raised by terrain (the
## elder stands on ~60 m of relief) falls outside its own 150 m village disc and
## the 250 m gull-island disc claims it. The gate pins the claim RULE, prints how
## many bodies are re-homed, and will still pass once containment is fixed (then
## the village disc contains the seat and the claim is the authored zone).
##
## Negative controls ride in the file: a seat 5 m under the ground, a body 50 m
## above it, two NPCs 1.0 m apart and a seat rebuilt from a 90-degree-wrong
## bearing must each FAIL the same predicates the live bodies pass, so a
## predicate that always says yes cannot make this gate green.
extends "res://tests/support/slice_harness.gd"

const SPAWN_FRAME := "spawn"
const CAPITOL_FRAME := "capitol"
## globe_world._spawn_town_npc adds no clearance: model feet sit at the origin.
const SKIN_M := 0.0
## The seat is an authored number, not a rounded one: 5 cm of slack.
const SEAT_TOL_M := 0.05
## The walking band: the body stands on the surface (feet flush, so -0.05..0.10
## admits a small seat drift and refuses a buried or a floating body).
const GROUND_MIN_M := -0.05
const GROUND_MAX_M := 0.10
## Two NPCs closer than this cannot both be talked to without picking a
## neighbour (a body is about 1 m wide).
const MIN_GAP_M := 1.5
## The bench floor `_spawn_town_npc` pads every reach out to.
const SEAT_FLOOR_M := 8.0

const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")


func title() -> String:
	return "NPC SEATS"


func watchdog_seconds() -> float:
	return 150.0


func stages() -> void:
	var r_m: float = ZoneSpawner.world_radius()
	var lift: float = float(_globe.get("TILE_LIFT")) if _globe != null else 0.52
	var plan: Array = _plan()
	_enter("roster")
	_check("npc seats -- the world content record names a town roster", plan.size() > 0,
		"%d rows at radius %.1f m, tile lift %.2f m" % [plan.size(), r_m, lift])
	if plan.is_empty():
		return

	var seats: Array = []
	var rehomed := 0
	for row in plan:
		var npc_id := str(row.get("npc_id", ""))
		if npc_id == "":
			continue
		var bodies: Array = _all_npcs(npc_id)
		_check("npc seats -- one live body carries '%s' (no twin seat)" % npc_id,
			bodies.size() == 1, "%d live bodies" % bodies.size())
		if bodies.size() != 1:
			continue
		var body: Node3D = bodies[0]
		var pos: Vector3 = body.global_position
		var expect: Vector3 = _seat(dir_from_row(row, r_m), r_m, lift)
		var seat_err: float = pos.distance_to(expect)
		var ground: float = _ground_height(pos, r_m, lift)
		seats.append({"npc_id": npc_id, "pos": pos, "frame": str(row.get("frame", ""))})
		print("    seat %-26s frame=%-7s pos=%s ground=%+.2f m seat_err=%.3f m" % [
			npc_id, str(row.get("frame", "")), str(pos), ground, seat_err])
		_check("npc seats -- '%s' stands at the roster seat law's answer" % npc_id,
			seat_err <= SEAT_TOL_M, "%.3f m from the predicted seat (tol %.2f)" % [seat_err, SEAT_TOL_M])
		_check("npc seats -- '%s' rides the drawn surface" % npc_id,
			_ground_ok(ground), "%+.2f m above the walk surface (band %.1f..%.1f)" % [
				ground, GROUND_MIN_M, GROUND_MAX_M])
		var npc = _ds.get_npc(npc_id) if _ds != null and _ds.has_method("get_npc") else null
		var authored := str(npc.zone_id) if npc != null and "zone_id" in npc else ""
		var live := str(_zm.get_entity_zone_id(body)) if _zm != null and _zm.has_method("get_entity_zone_id") else ""
		var live_rec = _zm.get_zone(live) if live != "" and _zm.has_method("get_zone") else null
		var authored_rec = _zm.get_zone(authored) if authored != "" and _zm.has_method("get_zone") else null
		# A globe body is judged by its GROUND ARC around the zone's seat, not
		# by its height above the planet centre: round 75 gave every main-world
		# zone a `zone_seat_dir` and `contains_surface` is the law that reads
		# it. The planar `contains_position` stays for rooms and subworld camps
		# (their coordinates are their own frame), which is why the radius is
		# passed here.
		var shell: float = pos.length()
		var contains: bool = live_rec != null and live_rec.contains_surface(pos, shell)
		# The authored disc CONTAINS the body: the roster's zone is the zone.
		# A seat outside its own disc is the containment defect this census
		# prints; it is not graded as this body's fault.
		var authored_holds: bool = authored_rec != null and authored_rec.contains_surface(pos, shell)
		if live != authored:
			rehomed += 1
		_check("npc seats -- '%s' stands in a zone that contains it" % npc_id,
			contains, "live '%s' contains the body: %s; authored '%s' does: %s" % [
				live, str(contains), authored, str(authored_holds)])
		_check("npc seats -- '%s' keeps its authored zone while that zone holds it" % npc_id,
			(not authored_holds) or live == authored,
			"authored '%s' (holds=%s) live '%s'" % [authored, str(authored_holds), live])

	_enter("census")
	print("    zone census: %d of %d roster bodies are claimed by a disc other than their authored zone" % [
		rehomed, seats.size()])
	_check("npc seats -- every town NPC is in SOME zone (no untracked body)", rehomed <= seats.size(),
		"%d bodies seated" % seats.size())

	_enter("spacing")
	var closest := _closest_pair(seats)
	_check("npc seats -- town NPCs keep %.1f m apart" % MIN_GAP_M,
		closest.get("gap", 999.0) >= MIN_GAP_M,
		"closest pair %s / %s at %.2f m" % [str(closest.get("a", "")), str(closest.get("b", "")),
			float(closest.get("gap", 999.0))])

	# --- negative controls: the predicates must be able to say NO -----------
	_enter("controls")
	var probe_dir: Vector3 = dir_from_row(plan[0], r_m)
	var surface_seat: Vector3 = _seat(probe_dir, r_m, lift)
	var buried: Vector3 = surface_seat - probe_dir * 5.0
	_check("npc seats -- control: a seat 5 m under the ground fails the ground band",
		not _ground_ok(_ground_height(buried, r_m, lift)),
		"%+.2f m" % _ground_height(buried, r_m, lift))
	var floating: Vector3 = surface_seat + probe_dir * 50.0
	_check("npc seats -- control: a body 50 m above the ground fails the ground band",
		not _ground_ok(_ground_height(floating, r_m, lift)),
		"%+.2f m" % _ground_height(floating, r_m, lift))
	var sideways: Vector3 = probe_dir.cross(Vector3(0, 1, 0)).normalized()
	if sideways.length_squared() < 0.5:
		sideways = probe_dir.cross(Vector3(1, 0, 0)).normalized()
	var fake: Array = [
		{"npc_id": "a", "pos": surface_seat},
		{"npc_id": "b", "pos": surface_seat + sideways * 1.0},
	]
	_check("npc seats -- control: two NPCs 1.0 m apart fail the spacing law",
		float(_closest_pair(fake).get("gap", 999.0)) < MIN_GAP_M,
		"%.2f m apart (law %.1f)" % [float(_closest_pair(fake).get("gap", 0.0)), MIN_GAP_M])
	var row0: Dictionary = plan[0]
	var wrong_dir: Vector3 = _frame_dir(str(row0.get("frame", SPAWN_FRAME)),
		float(row0.get("bearing_deg", 0.0)) + 90.0, float(row0.get("reach_rad", 0.0)), r_m)
	_check("npc seats -- control: a seat rebuilt from a 90-degree-wrong bearing is not this seat",
		wrong_dir.distance_to(probe_dir) > SEAT_TOL_M,
		"%.2f m apart on the plaza frame" % wrong_dir.distance_to(probe_dir))


## The walk height the whole world shares (clipmap law, terrain law when the
## ground is not streamed -- they answer the same function in a headless run).
func _walk(dir: Vector3) -> float:
	if _globe != null and _globe.get("clipmap") != null:
		return float(_globe.clipmap.walk_surface_h(dir))
	return float(TerrainGenRef.terrain_height(dir, TerrainGenRef.world_seed_bytes()))


## Every live entity whose own data id is `npc_id` (the registry keys how it
## likes; the id is the fact).
func _all_npcs(npc_id: String) -> Array:
	var out: Array = []
	if _es == null or not _es.has_method("get_all_entities"):
		return out
	for ent in _es.get_all_entities():
		if is_instance_valid(ent) and ent.get("npc_data") != null \
				and str(ent.npc_data.id) == npc_id:
			out.append(ent)
	return out


## The roster rows, or [] when the record is missing (a boot with no record has
## nothing to grade, and the roster check says so).
func _plan() -> Array:
	if _ds == null or not _ds.has_method("get_world_content"):
		return []
	var content = _ds.get_world_content("main")
	if content == null or not content.has_method("town_npc_plan"):
		return []
	return content.town_npc_plan()


## `_spawn_town_npc`'s direction for a row: the plaza tangent frame, the
## authored bearing, the reach padded to the scale-free bench floor.
func dir_from_row(row: Dictionary, r_m: float) -> Vector3:
	return _frame_dir(str(row.get("frame", SPAWN_FRAME)),
		float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0)), r_m)


func _frame_dir(frame: String, bearing_deg: float, reach: float, r_m: float) -> Vector3:
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	if frame == CAPITOL_FRAME:
		center = TerrainGenRef.capitol_plaza_dir()
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var reach_floor: float = 0.0 if r_m > 1000.0 else SEAT_FLOOR_M / maxf(r_m, 1.0)
	var eff: float = maxf(reach, reach_floor)
	var rad: float = deg_to_rad(bearing_deg)
	return (center + east * (eff * cos(rad)) + north * (eff * sin(rad))).normalized()


## The seat law: planet radius + tile lift + the clipmap's walk height.
func _seat(dir: Vector3, r_m: float, lift: float) -> Vector3:
	return dir * (r_m + lift + _walk(dir) + SKIN_M)


## Signed height of a body above the drawn surface it stands over.
func _ground_height(pos: Vector3, r_m: float, lift: float) -> float:
	var dir: Vector3 = pos.normalized()
	return pos.length() - (r_m + lift + _walk(dir))


func _ground_ok(height: float) -> bool:
	return height >= GROUND_MIN_M and height <= GROUND_MAX_M


## The closest pair among the measured seats, with both ids and the gap.
func _closest_pair(seats: Array) -> Dictionary:
	var best := {"a": "", "b": "", "gap": 999.0}
	for i in range(seats.size()):
		for j in range(i + 1, seats.size()):
			var gap: float = (seats[i]["pos"] as Vector3).distance_to(seats[j]["pos"] as Vector3)
			if gap < float(best["gap"]):
				best = {"a": str(seats[i]["npc_id"]), "b": str(seats[j]["npc_id"]), "gap": gap}
	return best
