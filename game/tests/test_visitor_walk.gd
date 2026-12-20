## test_visitor_walk -- a visitor WALKS over uneven terrain on the moon and in
## the Deep Root; the feet stay on the drawn ground on every frame.
##
## The seat gates (`test_moon_seat` M9/M10, `test_underworld_seat` U10) only
## prove that a body standing STILL settles flush on the drawn heightfield. A
## WALKING body is a different question: the radial snap must stay armed under
## a moving seat and follow the heightfield every frame, and the mobility law
## (slope, ford depth, perch check) must read the VISITING world's terrain.
##
## Measured while writing this gate: `globe_player._perch_height` compared the
## snap provider's walk height against the MAIN world's TerrainGen at the
## visitor's direction. On the moon that read the -0.6 m regolith as a +7.3 m
## "walk-over cap" over the main world's -7.9 m ground, so `snap_enabled`
## flipped OFF every other frame and the body rode the coarse SurfacePad
## collider instead of the snap. `_perch_height` now reads the owning world's
## `terrain_h_at` seam (the same seam the mobility law uses), and both
## conjured globes expose it.
##
## Legs:
##   W1  the moon boots; a dry, uneven walk path (>= 1 m relief over 40 m)
##       exists near the landing site
##   W2  the moon visitor carries the moon ground law and the globe's own
##       terrain seam -- the main world's TerrainGen answers a different height
##       at the same direction (the premise of the perch defect)
##   W3  the moon visitor WALKS >= 30 m along that path: on EVERY sampled frame
##       its feet sit within 0.02 m of the drawn regolith, the snap stays armed
##       on every frame, and the terrain under it rises >= 1 m
##   W4  leaving the moon restores the body's previous law
##   W5  negative control: a visitor snapped 0.15 m too high measures >= 0.14 m
##       off the drawn ground on the same walk (the measure can say NO)
##   U1  the Deep Root boots; an off-camp uneven path (>= 0.25 m relief over
##       60 m, every point >= 80 m from camp) exists outside the wilds
##   U2  the underworld visitor carries the underworld ground law and the
##       globe's own terrain seam
##   U3  the underworld visitor WALKS >= 45 m along that path: on EVERY sampled
##       frame its feet sit within 0.02 m of the drawn terrain, the snap stays
##       armed on every frame, and the terrain under it changes >= 0.25 m
##   U4  leaving the Deep Root restores the body's previous law
##   U5  negative control: a visitor snapped 0.15 m too high reads >= 0.14 m
##       off the drawn ground on the same walk
##
## Run: godot --headless --path game --script res://tests/test_visitor_walk.gd
extends SceneTree

const MOON_SCENE := "res://scenes/worlds/globe_moon.tscn"
const UNDER_SCENE := "res://scenes/worlds/globe_underworld.tscn"
const VISITOR_SCRIPT := "res://entities/globe_player.gd"
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## Draw lifts (mirror globe_moon.TILE_LIFT / globe_underworld.TILE_LIFT).
const MOON_LIFT := 0.52
const UNDER_LIFT := 0.0
const MOON_MIN_SPAN := 1.0
const UNDER_MIN_SPAN := 0.25
const MOON_POINTS := 21          # 40 m path (2 m steps)
const MOON_STEP_M := 2.0
const UNDER_POINTS := 25         # 60 m path (2.5 m steps)
const UNDER_STEP_M := 2.5
const MOON_WALK_FRAMES := 420    # 7 s at 6 m/s -> ~40 m
const UNDER_WALK_FRAMES := 620   # ~10 s at 6 m/s -> ~60 m
const CONTROL_FRAMES := 120
## The feet sit SKIN above the body root's seat by law; the WALK tolerance is
## the worst |root radius - drawn radius - SKIN| allowed on ANY frame.
const FEET_TOL_M := 0.02
const CONTROL_OFFSET_M := 0.15
const UNDER_CAMP_CLEAR_M := 80.0
const SETTLE_FRAMES := 45

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	await _leg_moon()
	await _leg_underworld()
	print("VISITOR WALK: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## -- shared geometry helpers ---------------------------------------------

func _tangent_frame(dir: Vector3) -> Array:
	var up: Vector3 = dir.normalized()
	var pole: Vector3 = Vector3(0, 1, 0)
	if absf(up.dot(pole)) > 0.999:
		pole = Vector3(0, 0, -1)
	var north: Vector3 = (pole - up * pole.dot(up)).normalized()
	var east: Vector3 = north.cross(up)
	return [up, north, east]


func _dir_along(up: Vector3, heading: Vector3, metres: float, radius: float) -> Vector3:
	return up.rotated(up.cross(heading).normalized(), metres / radius).normalized()


func _heading(up: Vector3, az: float) -> Vector3:
	var fr: Array = _tangent_frame(up)
	return ((fr[1] as Vector3) * cos(az) + (fr[2] as Vector3) * sin(az)).normalized()


## Scan candidate paths from `seeds` and answer the widest one:
##   {dir, az, span, hmin, hmax, h0} or {} when none is legal.
## `dry_ok` drops any path that touches the moon's crater pool; `min_camp_m`
## drops any path that comes closer than that to the Deep Root's camp, and
## `outward_ok` keeps the Deep Root path heading AWAY from the camp (an inward
## path runs into the flat apron and the wilds' colliders).
func _pick_path(provider, radius: float, seeds: Array, points: int, step_m: float,
		dry_ok: bool = false, min_camp_m: float = 0.0, outward_ok: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for sd in seeds:
		var up: Vector3 = (sd as Vector3).normalized()
		if min_camp_m > 0.0 and up.angle_to(Vector3(0, 1, 0)) * radius < min_camp_m:
			continue
		# The tangent that points away from the camp pole.
		var away: Vector3 = (up * up.dot(Vector3(0, 1, 0)) - Vector3(0, 1, 0)).normalized()
		for hi in range(16):
			var az: float = TAU * float(hi) / 16.0
			var heading: Vector3 = _heading(up, az)
			if outward_ok and heading.dot(away) < 0.5:
				continue
			var hs: Array = []
			var legal: bool = true
			for k in range(points):
				var d: Vector3 = _dir_along(up, heading, step_m * float(k), radius)
				var h: float = float(provider.walk_height(d))
				hs.append(h)
				if dry_ok and (d.angle_to(provider.crater_dir()) < float(provider.crater_pool_ang()) + 0.03 or h < -6.0):
					legal = false
					break
				if min_camp_m > 0.0 and d.angle_to(Vector3(0, 1, 0)) * radius < min_camp_m:
					legal = false
					break
			if not legal:
				continue
			var span: float = float(hs.max()) - float(hs.min())
			if best.is_empty() or span > float(best["span"]):
				best = {"dir": up, "az": az, "span": span, "hmin": float(hs.min()),
					"hmax": float(hs.max()), "h0": float(hs[0])}
	return best


func _new_visitor(globe: Node3D, world_root: Node3D, body_name: String) -> CharacterBody3D:
	var VisitorScript = load(VISITOR_SCRIPT)
	var visitor: CharacterBody3D = VisitorScript.new()
	visitor.name = body_name
	visitor.entity_id = body_name.to_lower()
	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var shape := SphereShape3D.new()
	shape.radius = 1.0
	col.shape = shape
	visitor.add_child(col)
	# The hero's camera rig (globe_world builds the same pivot + camera): a
	# body with no CameraPivot ignores look_yaw and walks local north, so the
	# gate could not steer it along the picked path.
	var pivot := Node3D.new()
	pivot.name = "CameraPivot"
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position = visitor.CAMERA_SEAT
	cam.rotation.x = deg_to_rad(visitor.CAMERA_PITCH_DEG)
	pivot.add_child(cam)
	visitor.add_child(pivot)
	world_root.add_child(visitor)
	globe.receive_visitor(visitor)
	return visitor


## Walk `frames` physics frames along `start_dir` heading `az`, reading the
## feet's offset from the DRAWN ground after every frame. Answers the measured
## curve: arc, feet offsets, terrain span, snap-off frame count.
func _walk_measured(globe: Node3D, visitor: CharacterBody3D, center: Vector3, radius: float,
		provider, tile_lift: float, start_dir: Vector3, az: float, frames: int) -> Dictionary:
	var skin: float = float(visitor.get("SKIN"))
	visitor.global_position = center + start_dir * (radius + tile_lift + float(provider.walk_height(start_dir)) + skin)
	if "velocity" in visitor:
		visitor.set("velocity", Vector3.ZERO)
	# The body's camera-relative forward is `north.rotated(up, look_yaw)` ==
	# north cos(look_yaw) - east sin(look_yaw), so the heading `az` authored
	# as north cos(az) + east sin(az) is driven by look_yaw = -az.
	visitor.set("look_yaw", -az)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	visitor.set_virtual_input(Vector2(0.0, 1.0), false)
	var prev: Vector3 = visitor.global_position
	var arc: float = 0.0
	var worst: float = 0.0
	var min_off: float = 99.0
	var max_off: float = -99.0
	var snap_off: int = 0
	var hmin: float = 99.0
	var hmax: float = -99.0
	var at_start: float = 0.0
	for f in range(frames):
		await physics_frame
		var d: Vector3 = (visitor.global_position - center).normalized()
		var drawn: float = radius + tile_lift + float(provider.walk_height(d))
		var rr: float = (visitor.global_position - center).length()
		var feet: float = rr - drawn - skin
		if f == 0:
			at_start = feet
		arc += visitor.global_position.distance_to(prev)
		prev = visitor.global_position
		hmin = minf(hmin, float(provider.walk_height(d)))
		hmax = maxf(hmax, float(provider.walk_height(d)))
		worst = maxf(worst, absf(feet))
		min_off = minf(min_off, feet)
		max_off = maxf(max_off, feet)
		if not bool(visitor.get("snap_enabled")):
			snap_off += 1
	visitor.clear_virtual_input()
	return {"arc": arc, "worst": worst, "min_off": min_off, "max_off": max_off,
		"at_start": at_start, "snap_off": snap_off, "hmin": hmin, "hmax": hmax, "frames": frames}


## Negative control: the same visitor with the same snap provider but a snap
## target 0.15 m too high. The gate's own measure must read that error back.
func _run_control(globe: Node3D, world_root: Node3D, center: Vector3, radius: float, provider,
		tile_lift: float, start_dir: Vector3, az: float) -> Dictionary:
	var control: CharacterBody3D = _new_visitor(globe, world_root, "WalkControl")
	control.set("ground_offset", tile_lift + CONTROL_OFFSET_M)
	var measured: Dictionary = await _walk_measured(globe, control, center, radius, provider,
		tile_lift, start_dir, az, CONTROL_FRAMES)
	world_root.remove_child(control)
	control.queue_free()
	return measured


## -- the moon visitor walks over the regolith ----------------------------

func _leg_moon() -> void:
	var packed: PackedScene = load(MOON_SCENE)
	_check("W1a the moon scene loads", packed != null)
	if packed == null:
		return
	var moon: Node3D = packed.instantiate()
	root.add_child(moon)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var radius: float = float(moon.get("planet_radius"))
	var center: Vector3 = moon.get("planet_center")
	var provider = moon.get("_provider")
	var world_root: Node3D = moon.get("world_root") as Node3D
	if world_root == null or provider == null:
		_check("W1b the moon has a world root and a ground law", false)
		moon.queue_free()
		return

	# -- W1: a dry, uneven walk path near the landing site ------------------
	var landing: Vector3 = provider.landing_dir().normalized()
	var seeds: Array = []
	for ai in range(16):
		var out_dir: Vector3 = _heading(landing, TAU * float(ai) / 16.0)
		for oi in range(8):
			seeds.append(_dir_along(landing, out_dir, (0.01 + 0.012 * float(oi)) * radius, radius))
	var path: Dictionary = _pick_path(provider, radius, seeds, MOON_POINTS, MOON_STEP_M, true)
	_check("W1 the landing site has a dry, uneven 40 m walk path (>= %.1f m relief)" % MOON_MIN_SPAN,
		not path.is_empty() and float(path["span"]) >= MOON_MIN_SPAN,
		("dir %s az %.3f, terrain %+.2f..%+.2f (span %.2f m)" % [
			str(path.get("dir", Vector3.ZERO)), float(path.get("az", 0.0)),
			float(path.get("hmin", 0.0)), float(path.get("hmax", 0.0)), float(path.get("span", 0.0))])
		if not path.is_empty() else "no path")
	if path.is_empty():
		moon.queue_free()
		return
	var start_dir: Vector3 = path["dir"]
	var az: float = float(path["az"])

	# -- W2: the moon's own terrain seam answers, the main world's does not --
	var start_pos: Vector3 = center + start_dir * (radius + MOON_LIFT + float(provider.walk_height(start_dir)))
	var moon_h: float = float(moon.terrain_h_at(start_pos))
	var main_h: float = TerrainGen.terrain_height(start_dir, TerrainGen.world_seed_bytes())
	var want_h: float = float(provider.walk_height(start_dir))
	_check("W2 the moon's terrain seam is its own heightfield, not the main world's",
		moon.has_method("terrain_h_at") and absf(moon_h - want_h) < 0.01 and absf(main_h - want_h) > 1.0,
		"moon terrain_h_at %+.3f, provider walk %+.3f, main TerrainGen %+.3f (the perch law used to read the last one)" % [
			moon_h, want_h, main_h])

	var visitor: CharacterBody3D = _new_visitor(moon, world_root, "MoonWalkVisitor")
	var prov_raw = visitor.get("snap_height_provider")
	var prov: Callable = prov_raw if prov_raw is Callable else Callable()
	_check("W2b the walking visitor carries the moon ground law",
		absf(float(visitor.get("ground_offset")) - MOON_LIFT) < 0.001 and prov.is_valid(),
		"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(prov.is_valid())])

	# -- W3: walk the path, measure every frame ------------------------------
	var m: Dictionary = await _walk_measured(moon, visitor, center, radius, provider,
		MOON_LIFT, start_dir, az, MOON_WALK_FRAMES)
	var terrain_span: float = float(m["hmax"]) - float(m["hmin"])
	_check("W3a the moon visitor walked the path (>= 30 m of real ground)",
		float(m["arc"]) >= 30.0,
		"arc %.2f m over %d frames (terrain %+.3f..%+.3f, span %.3f m)" % [
			float(m["arc"]), int(m["frames"]), float(m["hmin"]), float(m["hmax"]), terrain_span])
	_check("W3b the moon terrain under the walk is uneven (>= %.1f m span)" % MOON_MIN_SPAN,
		terrain_span >= MOON_MIN_SPAN,
		"terrain %+.3f..%+.3f m along the walked path" % [float(m["hmin"]), float(m["hmax"])])
	_check("W3c on EVERY moon walk frame the feet stay on the drawn regolith (<= %.3f m)" % FEET_TOL_M,
		float(m["worst"]) <= FEET_TOL_M,
		"feet %+.4f..%+.4f m, worst |%.4f| over %d frames (want %.1f = SKIN above drawn)" % [
			float(m["min_off"]), float(m["max_off"]), float(m["worst"]), int(m["frames"]), float(visitor.get("SKIN"))])
	_check("W3d the moon visitor's snap stays armed for the whole walk (no perch flip)",
		int(m["snap_off"]) == 0,
		"%d of %d frames with snap_enabled false" % [int(m["snap_off"]), int(m["frames"])])

	# -- W5: the measure can say NO (before the last visitor leaves: the moon
	# folds back into derivation the moment its visitor list empties) --------
	var ctl: Dictionary = await _run_control(moon, world_root, center, radius, provider,
		MOON_LIFT, start_dir, az)
	_check("W5 negative control: a moon visitor snapped %.2f m too high reads the error back" % CONTROL_OFFSET_M,
		absf(float(ctl["worst"]) - CONTROL_OFFSET_M) <= 0.02,
		"worst feet offset |%.4f| m over %d frames (expected %.2f)" % [
			float(ctl["worst"]), int(ctl["frames"]), CONTROL_OFFSET_M])

	# -- W4: leaving restores the previous law -------------------------------
	world_root.remove_child(visitor)
	root.add_child(visitor)
	var after_raw = visitor.get("snap_height_provider")
	var after_prov: Callable = after_raw if after_raw is Callable else Callable()
	_check("W4 leaving the moon restores the body's previous ground law",
		absf(float(visitor.get("ground_offset"))) < 0.001 and not after_prov.is_valid(),
		"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(after_prov.is_valid())])
	visitor.queue_free()

	moon.queue_free()
	await process_frame


## -- the underworld visitor walks off the camp flat ----------------------

func _leg_underworld() -> void:
	var packed: PackedScene = load(UNDER_SCENE)
	_check("U1a the Deep Root scene loads", packed != null)
	if packed == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	for _i in range(SETTLE_FRAMES):
		await physics_frame
	var radius: float = float(globe.get("planet_radius"))
	var center: Vector3 = globe.get("planet_center")
	var provider = globe.get("_provider")
	var world_root: Node3D = globe.get("world_root") as Node3D
	if world_root == null or provider == null:
		_check("U1b the Deep Root has a world root and a ground law", false)
		globe.queue_free()
		return

	# -- U1: an off-camp uneven walk path, clear of the wilds ----------------
	# The camp relief apron is flat to 90 m and fades to full relief by 140 m;
	# the authored wilds end at 70 m. The path lives in that fade ring and out,
	# never closer than 80 m to the camp.
	var seeds: Array = []
	for ai in range(16):
		var out_dir: Vector3 = _heading(Vector3(0, 1, 0), TAU * float(ai) / 16.0)
		for oi in range(6):
			seeds.append(_dir_along(Vector3(0, 1, 0), out_dir, (0.045 + 0.008 * float(oi)) * radius, radius))
	var path: Dictionary = _pick_path(provider, radius, seeds, UNDER_POINTS, UNDER_STEP_M,
		false, UNDER_CAMP_CLEAR_M, true)
	_check("U1 off the camp flat there is an uneven %d m walk path (>= %.2f m relief, >= %.0f m from camp)" % [
		int(float(UNDER_POINTS - 1) * UNDER_STEP_M), UNDER_MIN_SPAN, UNDER_CAMP_CLEAR_M],
		not path.is_empty() and float(path["span"]) >= UNDER_MIN_SPAN,
		("dir %s az %.3f, terrain %+.3f..%+.3f (span %.3f m)" % [
			str(path.get("dir", Vector3.ZERO)), float(path.get("az", 0.0)),
			float(path.get("hmin", 0.0)), float(path.get("hmax", 0.0)), float(path.get("span", 0.0))])
		if not path.is_empty() else "no path")
	if path.is_empty():
		globe.queue_free()
		return
	var start_dir: Vector3 = path["dir"]
	var az: float = float(path["az"])

	# -- U2: the underworld's own terrain seam -------------------------------
	var start_pos: Vector3 = center + start_dir * (radius + UNDER_LIFT + float(provider.walk_height(start_dir)))
	var under_h: float = float(globe.terrain_h_at(start_pos))
	var want_h: float = float(provider.walk_height(start_dir))
	_check("U2 the Deep Root's terrain seam is its own heightfield, not the main world's",
		globe.has_method("terrain_h_at") and absf(under_h - want_h) < 0.01,
		"globe terrain_h_at %+.3f, provider walk %+.3f" % [under_h, want_h])

	var visitor: CharacterBody3D = _new_visitor(globe, world_root, "UnderWalkVisitor")
	var prov_raw = visitor.get("snap_height_provider")
	var prov: Callable = prov_raw if prov_raw is Callable else Callable()
	_check("U2b the walking visitor carries the Deep Root ground law",
		absf(float(visitor.get("ground_offset")) - UNDER_LIFT) < 0.001 and prov.is_valid(),
		"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(prov.is_valid())])

	# -- U3: walk the path, measure every frame ------------------------------
	var m: Dictionary = await _walk_measured(globe, visitor, center, radius, provider,
		UNDER_LIFT, start_dir, az, UNDER_WALK_FRAMES)
	var terrain_span: float = float(m["hmax"]) - float(m["hmin"])
	_check("U3a the underworld visitor walked the path (>= 45 m of real ground)",
		float(m["arc"]) >= 45.0,
		"arc %.2f m over %d frames (terrain %+.3f..%+.3f, span %.3f m)" % [
			float(m["arc"]), int(m["frames"]), float(m["hmin"]), float(m["hmax"]), terrain_span])
	_check("U3b the underworld terrain under the walk is uneven (>= %.2f m span)" % UNDER_MIN_SPAN,
		terrain_span >= UNDER_MIN_SPAN,
		"terrain %+.3f..%+.3f m along the walked path" % [float(m["hmin"]), float(m["hmax"])])
	_check("U3c on EVERY underworld walk frame the feet stay on the drawn terrain (<= %.3f m)" % FEET_TOL_M,
		float(m["worst"]) <= FEET_TOL_M,
		"feet %+.4f..%+.4f m, worst |%.4f| over %d frames (want %.1f = SKIN above drawn)" % [
			float(m["min_off"]), float(m["max_off"]), float(m["worst"]), int(m["frames"]), float(visitor.get("SKIN"))])
	_check("U3d the underworld visitor's snap stays armed for the whole walk",
		int(m["snap_off"]) == 0,
		"%d of %d frames with snap_enabled false" % [int(m["snap_off"]), int(m["frames"])])

	# -- U5: the measure can say NO (before the last visitor leaves) ---------
	var ctl: Dictionary = await _run_control(globe, world_root, center, radius, provider,
		UNDER_LIFT, start_dir, az)
	_check("U5 negative control: an underworld visitor snapped %.2f m too high reads the error back" % CONTROL_OFFSET_M,
		absf(float(ctl["worst"]) - CONTROL_OFFSET_M) <= 0.02,
		"worst feet offset |%.4f| m over %d frames (expected %.2f)" % [
			float(ctl["worst"]), int(ctl["frames"]), CONTROL_OFFSET_M])

	# -- U4: leaving restores the previous law -------------------------------
	world_root.remove_child(visitor)
	root.add_child(visitor)
	var after_raw = visitor.get("snap_height_provider")
	var after_prov: Callable = after_raw if after_raw is Callable else Callable()
	_check("U4 leaving the Deep Root restores the body's previous ground law",
		absf(float(visitor.get("ground_offset"))) < 0.001 and not after_prov.is_valid(),
		"ground_offset=%.2f snap_provider_valid=%s" % [float(visitor.get("ground_offset")), str(after_prov.is_valid())])
	visitor.queue_free()

	globe.queue_free()
	await process_frame
