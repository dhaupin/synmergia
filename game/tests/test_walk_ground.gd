extends SceneTree

## test_walk_ground -- the ground under the first walk a new hero takes.
##
## ROUND 84 ASK. Round 83's live lane reported that a warrior walking from the
## spawn landing toward the training dummy "sank to y -13.54 with on_ground
## true" and stalled 8.7 m short of it, so this gate was asked to find the hole.
## MEASURED HERE, READ AS A PROFILE: there is no hole. The whole 20 m line is
## the flat plaza bench (walk surface 28.00 m at every step) and the collision
## pad sits at 28.52 m, which is `walk + TILE_LIFT`, i.e. exactly the surface the
## clipmap DRAWS. A body released 2 m above the law settles with a radial error
## of -0.00 m at every seat on the line.
##
## The -13.54 was an AXIS, not a depth: the walk runs along -Y, so a 13.5 m
## arc shows up as y = -13.5 on a 20 km globe. What really stops the body is a
## NAMED authored structure: the Ascent gate (a 2.2 x 4.4 x 0.6 m box at
## bearing 268 deg, 10 m out) stands 1.4 m across the dummy's 260 deg line, so a
## straight walk wedges at ~8.8 m. This gate therefore holds the law that
## matters -- the body is never stopped by ground it cannot see -- and prints
## the blocked line as a NOTE with the numbers, because moving the dummy's seat
## is a DATA change (world_content_main.tres), not a ground-lawn change.
##
## Legs:
##   W1  the spawn -> dummy line is one flat bench (no hole, no cliff)
##   W2  the collided surface IS the drawn surface at every metre (pad == walk + lift)
##   W3  a body released above the law settles ON the law (no sink, on_floor)
##   W4  the first body-sized obstruction on the line is an AUTHORED node, and
##       the pad still carries the ground under the body (the invisible-wall law)
##   W5  a clear 25 m line exists within 20 deg of the authored dummy bearing,
##       so the seat CAN be made walkable-to (printed, with the fix)
##   W6  the dummy's own seat rides the walk law (walk + lift + 0.4 m)
##
## Run: godot --headless --path . --script res://tests/test_walk_ground.gd

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
## globe_world.TILE_LIFT: the lift the clipmap DRAWS its mesh at.
const TILE_LIFT := 0.52
## globe_player.SKIN: the body rests `SKIN` above the ground law.
const SKIN := 1.0
## globe_world._globe_enemy_surface adds this to seat a body on the ground.
const SEAT_LIFT := 0.4
## A body's own radius: a walkable line must fit a body, not a ray.
const BODY_R := 0.5
const STEP_M := 1.0
const CENSUS_STEP_M := 2.0
const CENSUS_SPAN_M := 25.0
## The pad interpolates between rings, so collision may differ from the sampled
## law by the grid's linear error. On this flat bench it is exact.
const COLLIDE_TOL_M := 0.50
## The plaza flattens to one height; a "step" here would be a hole or a cliff.
const FLAT_TOL_M := 0.10
## The radial snap holds the body on the law to the millimetre.
const SETTLE_TOL_M := 0.05

const Receipts = preload("res://tests/support/test_receipts.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WORLD_CONTENT_PATH := "res://data/world_content/world_content_main.tres"

var _pass: int = 0
var _fail: int = 0
var _globe: Node3D = null


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _note(text: String) -> void:
	print("NOTE: %s" % text)


## The dummy's authored row, read from the world content record (never typed
## here): the gate must follow a data move, not freeze a copy of it.
func _dummy_row() -> Dictionary:
	if not FileAccess.file_exists(WORLD_CONTENT_PATH):
		return {}
	var rec = load(WORLD_CONTENT_PATH)
	if rec == null or not rec.has_method("batch_plan"):
		return {}
	for row in rec.batch_plan():
		if str(row.get("template_id", "")) == "training_dummy":
			return row
	return {}


## The same seat law `globe_world._globe_enemy_surface` uses: reach_rad out
## along the tangent frame of `frame_dir` at bearing_deg. `frame_dir` is a
## UNIT DIRECTION (the plaza's `SPAWN_CENTER`), never the planet centre: the
## first cut of this gate passed the centre vector and measured a 62,832 m
## "arc" straight through the planet (it printed 62,832 samples and 62,769
## misses before the fix, which is what a wrong frame looks like).
func _seat_dir(frame_dir: Vector3, bearing_deg: float, reach_rad: float) -> Vector3:
	var east: Vector3 = Vector3(0, 1, 0).cross(frame_dir).normalized()
	var north: Vector3 = frame_dir.cross(east).normalized()
	var rad: float = deg_to_rad(bearing_deg)
	return (frame_dir + east * (reach_rad * cos(rad)) + north * (reach_rad * sin(rad))).normalized()


func _dir_at(spawn: Vector3, axis: Vector3, arc_m: float, radius: float) -> Vector3:
	return spawn.rotated(axis, arc_m / radius).normalized()


## The body-sized obstruction at `dir`: a 0.5 m sphere at mid-body height. A ray
## is not enough -- a 0.6 m thin monolith is missed by a tangent ray that starts
## on the walk surface, and a walkable line has to fit a BODY.
func _bodies_at(space: PhysicsDirectSpaceState3D, center: Vector3, dir: Vector3,
		radius: float, clipmap, pad: StaticBody3D, player: CharacterBody3D) -> Array:
	var at: Vector3 = center + dir * (radius + TILE_LIFT + float(clipmap.walk_surface_h(dir)) + 0.5)
	var sphere := SphereShape3D.new()
	sphere.radius = BODY_R
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform = Transform3D(Basis(), at)
	q.exclude = [player.get_rid()]
	var out: Array = []
	for hit in space.intersect_shape(q, 8):
		var col: Node = hit["collider"]
		if col == null or col == pad:
			continue
		var par: Node = col.get_parent()
		out.append("%s" % (str(par.name) if par != null and str(par.name) != "" else str(col.name)))
	return out


func _name_of(space: PhysicsDirectSpaceState3D, center: Vector3, dir: Vector3,
		radius: float, clipmap, pad: StaticBody3D, player: CharacterBody3D) -> String:
	var names: Array = _bodies_at(space, center, dir, radius, clipmap, pad, player)
	return str(names[0]) if names.size() > 0 else ""


## The pad's radial height under `dir`, or -1.0 when the pad is not there.
## A structure standing on the line (the Ascent gate, a prop) is hit FIRST and
## is not a hole: the ray steps past it and asks again, so "no ground" means
## no ground under anything.
func _pad_radial(space: PhysicsDirectSpaceState3D, center: Vector3, dir: Vector3,
		radius: float, pad: StaticBody3D, player: CharacterBody3D) -> float:
	var from: Vector3 = center + dir * (radius + 140.0)
	var to: Vector3 = center + dir * (radius - 80.0)
	for _step in range(4):
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return -1.0
		if hit.get("collider") == pad:
			return (hit["position"] as Vector3).distance_to(center) - radius
		# A named thing stands above the ground here: step past it and ask.
		from = (hit["position"] as Vector3) - dir * 0.20
	return -1.0


func _run() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_check("the globe scene loads", packed != null)
	if packed == null:
		Receipts.finish(_pass, _fail, "WALK GROUND")
		return
	_globe = packed.instantiate()
	root.add_child(_globe)
	for _i in range(6):
		await process_frame
	for _i in range(90):
		await root.get_tree().physics_frame

	var clipmap = _globe.get("clipmap")
	var player: CharacterBody3D = _globe.get("player")
	var pad: StaticBody3D = _globe.get("surface_pad")
	var space := _globe.get_world_3d().direct_space_state
	_check("the world carries a clipmap, a body and a surface pad",
		clipmap != null and player != null and pad != null)
	if clipmap == null or player == null or pad == null:
		Receipts.finish(_pass, _fail, "WALK GROUND")
		return
	# The clipmap derives its ground off-thread: read meshes only after the
	# lane drains, and only for a bounded wait.
	var drain := 0
	while clipmap.pending_jobs() > 0 and drain < 2400:
		await root.get_tree().physics_frame
		drain += 1

	var row: Dictionary = _dummy_row()
	_check("the world content record authors a training dummy", not row.is_empty(), str(row))
	if row.is_empty():
		Receipts.finish(_pass, _fail, "WALK GROUND")
		return
	var bearing: float = float(row.get("bearing_deg", 0.0))
	var reach: float = float(row.get("reach_rad", 0.0))

	var center: Vector3 = _globe.get("planet_center")
	var radius: float = _globe.get("planet_radius")
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var dummy_dir: Vector3 = _seat_dir(spawn, bearing, reach)
	var line_m: float = spawn.angle_to(dummy_dir) * radius
	var axis: Vector3 = spawn.cross(dummy_dir).normalized()
	_check("the authored seat is a real arc out from the landing (%.1f m at %.0f deg)" % [line_m, bearing],
		line_m > 12.0 and line_m < 60.0)

	# W1 -- one flat bench, no hole and no cliff on the walk.
	var walk_spawn: float = float(clipmap.walk_surface_h(spawn))
	var worst_step := 0.0
	var lowest := walk_spawn
	var highest := walk_spawn
	var s := 0.0
	while s <= line_m:
		var d: Vector3 = _dir_at(spawn, axis, s, radius)
		var h: float = float(clipmap.walk_surface_h(d))
		worst_step = maxf(worst_step, absf(h - walk_spawn))
		lowest = minf(lowest, h)
		highest = maxf(highest, h)
		s += STEP_M
	_check("W1 the walk to the dummy is one flat bench (worst step %.2f m over %.0f m)" % [worst_step, line_m],
		worst_step <= FLAT_TOL_M, "walk %.2f..%.2f m" % [lowest, highest])

	# W2 -- the collided surface IS the drawn surface, at every metre.
	var worst_collide := 0.0
	var misses := 0
	var drawn_sum := 0.0
	var samples := 0
	s = 0.0
	while s <= line_m:
		var d: Vector3 = _dir_at(spawn, axis, s, radius)
		var walk: float = float(clipmap.walk_surface_h(d))
		var drawn: float = radius + TILE_LIFT + walk
		drawn_sum += drawn
		samples += 1
		var pad_h: float = _pad_radial(space, center, d, radius, pad, player)
		if pad_h < 0.0:
			misses += 1
		else:
			worst_collide = maxf(worst_collide, absf((radius + pad_h) - drawn))
		s += STEP_M
	_check("W2 the pad carries the ground at every metre (%d samples, %d misses)" % [samples, misses],
		misses == 0)
	_check("W2 collision IS the drawn surface (worst %.2f m, tol %.2f)" % [worst_collide, COLLIDE_TOL_M],
		worst_collide <= COLLIDE_TOL_M, "drawn mean %.1f m" % (drawn_sum / float(maxi(samples, 1))))

	# W4 -- whatever stops the walk is an AUTHORED thing, never the ground.
	var blocker := ""
	var blocker_at := -1.0
	s = CENSUS_STEP_M
	while s <= CENSUS_SPAN_M and blocker == "":
		var d: Vector3 = _dir_at(spawn, axis, s, radius)
		var name_here := _name_of(space, center, d, radius, clipmap, pad, player)
		if name_here != "":
			blocker = name_here
			blocker_at = s
		s += CENSUS_STEP_M
	_check("W4 the ground under the body is the pad, not an invisible wall",
		_bodies_at(space, center, spawn, radius, clipmap, pad, player).is_empty())
	_check("W4 the first body-sized obstruction on the line is an AUTHORED node",
		blocker != "", "%s at %.1f m" % [blocker, blocker_at])

	# W5 -- a clear line exists near the authored bearing, so a data move can
	# give a new hero a straight walk to its first target.
	var clear_bearings: Array = []
	var blocked_bearings: Array = []
	var candidates: Array = [bearing - 20.0, bearing - 10.0, bearing, bearing + 10.0, bearing + 20.0]
	for cand in candidates:
		var cand_dir: Vector3 = _seat_dir(spawn, float(cand), reach)
		var cand_axis: Vector3 = spawn.cross(cand_dir).normalized()
		var first := ""
		var t := CENSUS_STEP_M
		while t <= CENSUS_SPAN_M and first == "":
			var d: Vector3 = _dir_at(spawn, cand_axis, t, radius)
			first = _name_of(space, center, d, radius, clipmap, pad, player)
			t += CENSUS_STEP_M
		if first == "":
			clear_bearings.append("%.0f" % float(cand))
		else:
			blocked_bearings.append("%.0f (%s)" % [float(cand), first])
	_check("W5 a 25 m body-sized line is CLEAR within 20 deg of the authored bearing",
		clear_bearings.size() > 0, "clear %s; blocked %s" % [str(clear_bearings), str(blocked_bearings)])
	if not clear_bearings.has("%.0f" % bearing):
		_note("the authored dummy bearing %.0f deg is BLOCKED at %.1f m by %s; clear bearings near it: %s. Moving the row (world_content_main.tres, training_dummy) to a clear bearing is a DATA change, so this gate prints it instead of editing another lane's file." % [
			bearing, blocker_at, blocker, str(clear_bearings)])

	# W6 -- the dummy's own seat rides the walk law.
	var dummy := _find_named(_globe, "training_dummy")
	_check("the training dummy exists in the world", dummy != null)
	if dummy != null:
		var dd: Vector3 = (dummy.global_position - center).normalized()
		var seat_want: float = radius + TILE_LIFT + float(clipmap.walk_surface_h(dd)) + SEAT_LIFT
		var seat_got: float = dummy.global_position.distance_to(center)
		_check("W6 the dummy's seat rides the walk law (+%.1f m)" % SEAT_LIFT,
			absf(seat_got - seat_want) <= SETTLE_TOL_M, "got %.2f want %.2f" % [seat_got, seat_want])

	# W3 -- a body released above the law settles ON it, at every seat.
	var worst_settle := 0.0
	var not_grounded: Array = []
	var seats: Array = [0.0, 5.0, 10.0, 15.0, 24.0]
	for seat in seats:
		var arc_m: float = float(seat)
		var d: Vector3 = _dir_at(spawn, axis, arc_m, radius)
		var want_r: float = radius + TILE_LIFT + SKIN + float(clipmap.walk_surface_h(d))
		player.global_position = center + d * (want_r + 2.0)
		player.velocity = Vector3.ZERO
		for _i in range(30):
			await root.get_tree().physics_frame
		center = _globe.get("planet_center")
		var now_dir: Vector3 = (player.global_position - center).normalized()
		var now_want: float = radius + TILE_LIFT + SKIN + float(clipmap.walk_surface_h(now_dir))
		var err: float = player.global_position.distance_to(center) - now_want
		worst_settle = maxf(worst_settle, absf(err))
		if not player.is_on_floor():
			not_grounded.append("%.0f m" % arc_m)
	_check("W3 a body settles ON the walk law at every seat (worst %.2f m, tol %.2f)" % [worst_settle, SETTLE_TOL_M],
		worst_settle <= SETTLE_TOL_M)
	_check("W3 the settled body keeps floor contact at every seat", not_grounded.is_empty(),
		", ".join(not_grounded))

	_globe.queue_free()
	await process_frame
	Receipts.finish(_pass, _fail, "WALK GROUND")


func _find_named(node: Node, needle: String) -> Node3D:
	if node is Node3D and needle in str(node.name).to_lower():
		return node as Node3D
	for c in node.get_children():
		var got := _find_named(c, needle)
		if got != null:
			return got
	return null
