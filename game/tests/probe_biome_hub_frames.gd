## probe_biome_hub_frames.gd -- round 30 in-world frames for two biome hubs.
##
## The live checks kept getting skipped, so this probe boots the REAL globe
## world (`res://scenes/worlds/globe_world.tscn`, real terrain clipmap, real
## scatter/dress, real sky and lighting), teleports the local body to the zone
## seat, lets the clipmap cold-build around the site, then stands a receipt
## camera on the walk surface and saves PNGs of:
##   <tag>_drowned_causeway_{wide,eye,rear}.png
##   <tag>_emberreach_arch_{wide,eye,rear}.png
##   <tag>_<lake>_{wide,eye}.png for the standing-water sites in WATER_SITES
## (`SYN_BIOME_FRAMES_TAG`, default "round34"; the hub seats match round 31).
##
## It is a visual receipt, not a build gate: `--headless` runs the data leg and
## exits 0 without drawing. Run under Xvfb + Vulkan lavapipe:
##   SYN_BIOME_FRAMES_DIR=<abs dir> godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_biome_hub_frames.gd
## Pinned in [untriaged] in scripts/testsets.conf.
extends SceneTree

const WORLD := "res://scenes/worlds/globe_world.tscn"
const SeatLawScript = preload("res://core/world/seat_law.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WIDTH := 1280
const HEIGHT := 720
const TILE_LIFT := 0.52
const PLAYER_SKIN := 1.0
const SITES := [
	{
		"landmark": "landmark_biome_swamp_causeway",
		"zone": "zone_biome_swamp_causeway",
		"slug": "drowned_causeway",
		"title": "The Drowned Causeway",
		"views": [
			{"slug": "wide", "angle_deg": -28.0, "dist": 18.0, "eye": 3.8, "look": 3.0},
			{"slug": "eye", "angle_deg": 12.0, "dist": 10.5, "eye": 1.8, "look": 2.8},
			{"slug": "rear", "angle_deg": 158.0, "dist": 17.0, "eye": 4.0, "look": 3.0},
		],
	},
	{
		"landmark": "landmark_biome_badlands_arch",
		"zone": "zone_biome_badlands_arch",
		"slug": "emberreach_arch",
		"title": "The Emberreach Arch",
		"views": [
			{"slug": "wide", "angle_deg": -30.0, "dist": 23.0, "eye": 5.0, "look": 5.5},
			{"slug": "eye", "angle_deg": 14.0, "dist": 14.0, "eye": 1.8, "look": 5.0},
			{"slug": "rear", "angle_deg": 155.0, "dist": 23.0, "eye": 5.0, "look": 5.5},
		],
	},
]

## Round 33: standing-water seats across the main world. Each dir is a deep
## point of one lake/pond body (found by scanning the world water law); the
## probe walks outward along the view tangent to the first dry shore and stands
## the receipt camera there, looking back across the water. The Drowned
## Causeway stays in SITES above.
const WATER_SITES := [
	{
		"slug": "lake_heart",
		"dir": Vector3(0.858112693, 0.253382087, 0.446587294),
		"views": [
			{"slug": "wide", "angle_deg": 18.0, "eye": 4.0, "back": 8.0, "inward": 44.0},
			{"slug": "eye", "angle_deg": 0.0, "eye": 1.8, "back": 4.0, "inward": 18.0},
		],
	},
	{
		"slug": "lake_north",
		"dir": Vector3(0.846969128, 0.415428340, -0.331757039),
		"views": [
			{"slug": "wide", "angle_deg": 18.0, "eye": 4.0, "back": 8.0, "inward": 44.0},
			{"slug": "eye", "angle_deg": 0.0, "eye": 1.8, "back": 4.0, "inward": 18.0},
		],
	},
	{
		"slug": "pond_tarn",
		"dir": Vector3(0.766676068, -0.274575680, 0.580358565),
		"views": [
			{"slug": "wide", "angle_deg": 18.0, "eye": 4.0, "back": 8.0, "inward": 24.0},
			{"slug": "eye", "angle_deg": 0.0, "eye": 1.8, "back": 4.0, "inward": 12.0},
		],
	},
	{
		"slug": "lake_ridge",
		"dir": Vector3(0.867826283, -0.496853262, 0.003795511),
		"views": [
			{"slug": "wide", "angle_deg": 18.0, "eye": 4.0, "back": 8.0, "inward": 44.0},
			{"slug": "eye", "angle_deg": 0.0, "eye": 1.8, "back": 4.0, "inward": 18.0},
		],
	},
	{
		"slug": "lake_south",
		"dir": Vector3(0.893741190, -0.396408021, -0.209969968),
		"avoid_wall": true,
		"views": [
			{"slug": "wide", "angle_deg": 18.0, "eye": 4.0, "back": 8.0, "inward": 40.0},
			{"slug": "eye", "angle_deg": 0.0, "eye": 1.8, "back": 4.0, "inward": 16.0},
		],
	},
]

var _out_dir := ""
var _tag := "round34"
var _only: Dictionary = {}
var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)


func _run() -> void:
	await process_frame
	await _data_leg()
	if DisplayServer.get_name() == "headless":
		print("BiomeHubFrames: headless display draws nothing; run under Xvfb + lavapipe (see header)")
		print("BiomeHubFrames: %d passed, %d failed" % [_pass, _fail])
		quit(0 if _fail == 0 else 1)
		return
	var env_tag: String = OS.get_environment("SYN_BIOME_FRAMES_TAG")
	if not env_tag.is_empty():
		_tag = env_tag
	var only_raw: String = OS.get_environment("SYN_BIOME_FRAMES_ONLY")
	if not only_raw.is_empty():
		for slug in only_raw.split(","):
			_only[slug.strip_edges()] = true
	_out_dir = OS.get_environment("SYN_BIOME_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/biome_hub_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await _render_leg()
	print("BiomeHubFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _data_leg() -> void:
	var ds = root.get_node_or_null("DataService")
	_assert(ds != null, "DataService present")
	if ds == null:
		return
	if not ds._loaded:
		ds.load_all_data()
	ds.load_landmarks()
	for site in SITES:
		var lm = ds.get_landmark(str(site["landmark"]))
		_assert(lm != null and lm.has_position() and lm.dir_normalized() != Vector3.ZERO,
			"%s landmark resolves with a world direction" % str(site["landmark"]))
	var seed_bytes: PackedByteArray = TerrainGen.world_seed_bytes()
	for ws_site in WATER_SITES:
		var wdir: Vector3 = (ws_site["dir"] as Vector3).normalized()
		var surf: float = TerrainGen.hydro_water_surface(wdir, seed_bytes)
		var ground: float = TerrainGen.terrain_height(wdir, seed_bytes)
		_assert(surf > -1.0e8 and surf - ground >= 0.3,
			"%s standing water resolves (depth %.2f m)" % [str(ws_site["slug"]), surf - ground])


func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _render_leg() -> void:
	print("-- booting the real globe world --")
	var packed: PackedScene = load(WORLD)
	_assert(packed != null, "globe_world.tscn loads")
	if packed == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	# The content builder awaits one frame per family; wait until both biome
	# landmarks have been built into the live world.
	var deadline: int = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var built: Dictionary = globe.get("biome_landmarks")
		if built.has("landmark_biome_swamp_causeway") and built.has("landmark_biome_badlands_arch"):
			break
	var landmarks: Dictionary = globe.get("biome_landmarks")
	_assert(landmarks.has("landmark_biome_swamp_causeway") and landmarks.has("landmark_biome_badlands_arch"),
		"both biome landmarks are built in the live world")
	var clip = globe.get("clipmap")
	var player = globe.get("player")
	_assert(clip != null and player != null, "the live world has a clipmap and a local player body")
	if clip == null or player == null:
		return
	var radius: float = float(globe.get("planet_radius"))
	var cam := Camera3D.new()
	cam.name = "BiomeHubReceiptCamera"
	cam.fov = 65.0
	cam.near = 0.1
	# R39: 4000 m cut the sea shell before the horizon and the sea read pale
	# (the savanna probe frames); 60000 m reaches the full planet horizon.
	cam.far = 60000.0
	root.add_child(cam)

	for site in SITES:
		if not _only.is_empty() and not _only.has(str(site["slug"])):
			continue
		var lm_id := str(site["landmark"])
		var lm_node: Node3D = landmarks.get(lm_id)
		if lm_node == null or not is_instance_valid(lm_node):
			_assert(false, "%s is a live landmark node" % lm_id)
			continue
		var lm = root.get_node("DataService").get_landmark(lm_id)
		var dir: Vector3 = lm.dir_normalized()
		var basis0: Basis = lm_node.global_transform.basis.orthonormalized()
		var front: Vector3 = basis0.z
		front = (front - dir * front.dot(dir)).normalized()
		# Teleport the local body 40 m in front of the structure so the
		# clipmap centres its cold build on the site and the body stays out of
		# the hero frame.
		var seat_dir: Vector3 = (dir + front * (40.0 / radius)).normalized()
		var center: Vector3 = globe.get("planet_center")
		var gh: float = float(clip.walk_surface_h(seat_dir))
		player.global_position = center + seat_dir * (radius + TILE_LIFT + gh + PLAYER_SKIN)
		player.velocity = Vector3.ZERO
		# The HUD is hidden outside play; the compass band lives on its own
		# CanvasLayer and must follow the HUD canvas (no empty top-centre bar).
		var comp_node = root.get_node_or_null("HudLayer/Compass")
		if comp_node != null:
			var band_layer = comp_node.get_node_or_null("TapeBandLayer") as CanvasLayer
			var hud_canvas = root.get_node_or_null("HudLayer") as CanvasLayer
			if band_layer != null and hud_canvas != null and not hud_canvas.visible:
				_assert(not band_layer.visible, "the compass band hides with the hidden HUD canvas (no empty top bar)")
		var shift0: int = int(globe.get("scene_shift_count"))
		var guard := 0
		while int(globe.get("scene_shift_count")) == shift0 and guard < 12:
			await physics_frame
			guard += 1
		# Let the clipmap cold build start, then wait for it to finish.
		await _wait_frames(2)
		var t0: int = Time.get_ticks_msec()
		while bool(clip.get("_cold_pending")) and Time.get_ticks_msec() - t0 < 180000:
			await physics_frame
		# Fixed settle for the budgeted near prop chunks and detail scatter,
		# then wait for the async build queue to drain so the frame is not a
		# half-streamed receipt (round 30 captured at prop_pending 69/72).
		for i in range(36):
			await physics_frame
		var t_settle: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_settle < 60000:
			await physics_frame
			var pl = clip.prop_layer() if clip.has_method("prop_layer") else null
			if pl == null or int(pl.pending_build()) <= 0:
				break
		for i in range(8):
			await physics_frame
		center = globe.get("planet_center")
		lm_node = landmarks.get(lm_id)
		var lm_pos: Vector3 = lm_node.global_position
		var up: Vector3 = (lm_pos - center).normalized()
		var lm_basis: Basis = lm_node.global_transform.basis.orthonormalized()
		var part_count := _count_meshes(lm_node)
		print("SITE %s landmark_meshes=%d clip_face=%d prop_pending=%d" % [
			lm_id, part_count, int(clip.get("current_face")),
			int(clip.prop_layer().pending_build()) if clip.has_method("prop_layer") else -1])
		_assert(part_count > 0, "%s has drawn mesh parts in the live world" % lm_id)
		for view in site["views"]:
			var theta: float = deg_to_rad(float(view["angle_deg"]))
			var tangent: Vector3 = lm_basis.z * cos(theta) + lm_basis.x * sin(theta)
			tangent = (tangent - up * tangent.dot(up)).normalized()
			var dist: float = float(view["dist"])
			var cam_dir: Vector3 = (dir + tangent * (dist / radius)).normalized()
			var cam_gh: float = float(clip.walk_surface_h(cam_dir))
			var eye_pos: Vector3 = center + cam_dir * (radius + TILE_LIFT + cam_gh) + up * float(view["eye"])
			var target: Vector3 = lm_pos + up * float(view["look"])
			cam.position = eye_pos
			_assert(bool(SeatLawScript.aim(cam, target, up)),
				"%s/%s camera aimed on the radial up" % [str(site["slug"]), str(view["slug"])])
			cam.current = true
			await process_frame
			# The globe re-makes the player's pivot camera current in physics;
			# re-assert on the frame that actually draws.
			cam.current = true
			await RenderingServer.frame_post_draw
			var img: Image = root.get_texture().get_image()
			var fname: String = "%s_%s_%s.png" % [_tag, str(site["slug"]), str(view["slug"])]
			var path: String = _out_dir.path_join(fname)
			if img != null:
				img.save_png(path)
			_assert(img != null and img.get_width() == WIDTH and img.get_height() == HEIGHT,
				"saved %s (%s)" % [fname, ("%dx%d" % [img.get_width(), img.get_height()]) if img != null else "null"])
			if img != null:
				var spread: float = _luma_spread(img)
				_assert(spread > 3.0, "%s is a drawn frame (luma spread %.1f)" % [fname, spread])
	await _render_water_sites(globe, clip, player, cam, radius)
	# Leave the world cleanly.
	cam.queue_free()
	globe.queue_free()
	await process_frame


func _surface_basis(dir: Vector3) -> Basis:
	var up: Vector3 = dir.normalized()
	var ref: Vector3 = Vector3(0, 1, 0)
	if absf(ref.dot(up)) > 0.98:
		ref = Vector3(1, 0, 0)
	var east: Vector3 = ref.cross(up).normalized()
	var zref: Vector3 = east.cross(up).normalized()
	return Basis(east, up, zref)


## Pick a bearing across each lake where the standing-water sheet is continuous
## and near the anchor's own level. The standing-water table can vary sharply
## near a basin rim; an open-water seat avoids looking up at a neighbouring
## sloped sheet from a dry pocket.
func _pick_water_bearing(prov, anchor: Vector3, anchor_ws: float, basis: Basis, radius: float, avoid_wall: bool = false) -> Vector3:
	var base_tan: Vector3 = basis.z
	base_tan = (base_tan - anchor * base_tan.dot(anchor)).normalized()
	var best_tan: Vector3 = base_tan
	var best_score: int = -1
	var best_elev: float = 99.0
	for step in range(24):
		var ang: float = TAU * float(step) / 24.0
		var tan_c: Vector3 = base_tan * cos(ang) + basis.x * sin(ang)
		tan_c = (tan_c - anchor * tan_c.dot(anchor)).normalized()
		var score: int = 0
		for m in [8.0, 24.0, 48.0, 80.0, 120.0]:
			var d: Vector3 = (anchor + tan_c * (m / radius)).normalized()
			var ws: float = float(prov.water_surface(d))
			if ws <= -1.0e8:
				continue
			if absf(ws - anchor_ws) > 2.5:
				continue
			if ws - float(prov.ground_height(d)) > 0.12:
				score += 1
		var elev: float = -99.0
		if avoid_wall:
			# Sample a cone across the camera FOV, not just the centre ray: a
			# steep rim can sit in the right or left third of the frame.
			for off in [-0.95, -0.75, -0.55, -0.35, -0.15, 0.0, 0.15, 0.35, 0.55, 0.75, 0.95]:
				var tc: Vector3 = tan_c * cos(off) + basis.x * sin(off)
				tc = (tc - anchor * tc.dot(anchor)).normalized()
				for m2 in [60.0, 120.0, 240.0, 480.0, 900.0, 1600.0]:
					var dh: Vector3 = (anchor + tc * (m2 / radius)).normalized()
					elev = maxf(elev, (float(prov.ground_height(dh)) - anchor_ws) / m2)
		if score > best_score or (avoid_wall and score == best_score and elev < best_elev):
			best_score = score
			best_tan = tan_c
			best_elev = elev
	return best_tan


func _render_water_sites(globe: Node3D, clip, player, cam: Camera3D, radius: float) -> void:
	var prov = clip.provider
	for site in WATER_SITES:
		if not _only.is_empty() and not _only.has(str(site["slug"])):
			continue
		var anchor: Vector3 = (site["dir"] as Vector3).normalized()
		var anchor_ws: float = float(prov.water_surface(anchor))
		var seat_basis: Basis = _surface_basis(anchor)
		var center: Vector3 = globe.get("planet_center")
		# Put the local body over the water anchor so the clipmap cold-builds
		# around the lake, then stand the receipt camera just above the surface.
		var seat_gh: float = maxf(float(prov.ground_height(anchor)), anchor_ws)
		player.global_position = center + anchor * (radius + TILE_LIFT + seat_gh + PLAYER_SKIN)
		player.velocity = Vector3.ZERO
		var shift0: int = int(globe.get("scene_shift_count"))
		var guard := 0
		while int(globe.get("scene_shift_count")) == shift0 and guard < 12:
			await physics_frame
			guard += 1
		await _wait_frames(2)
		var t0: int = Time.get_ticks_msec()
		while bool(clip.get("_cold_pending")) and Time.get_ticks_msec() - t0 < 180000:
			await physics_frame
		for i in range(36):
			await physics_frame
		var t_settle: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t_settle < 60000:
			await physics_frame
			var pl = clip.prop_layer() if clip.has_method("prop_layer") else null
			if pl == null or int(pl.pending_build()) <= 0:
				break
		for i in range(8):
			await physics_frame
		center = globe.get("planet_center")
		var bearing: Vector3 = _pick_water_bearing(prov, anchor, anchor_ws, seat_basis, radius, bool(site.get("avoid_wall", false)))
		var cam_dir: Vector3 = (anchor + bearing * (4.0 / radius)).normalized()
		print("WATER_SITE %s anchor_ws=%.2f depth=%.2f" % [
			str(site["slug"]), anchor_ws, anchor_ws - float(prov.ground_height(anchor))])
		_assert(anchor_ws > -1.0e8 and anchor_ws - float(prov.ground_height(anchor)) >= 0.3,
			"%s anchor is standing water" % str(site["slug"]))
		for view in site["views"]:
			var up: Vector3 = cam_dir
			var cam_ws: float = float(prov.water_surface(cam_dir))
			if cam_ws <= -1.0e8:
				cam_ws = anchor_ws
			var eye_pos: Vector3 = center + cam_dir * (radius + TILE_LIFT + cam_ws) + up * float(view["eye"])
			var dist: float = float(view["inward"])
			var look_dir: Vector3 = (anchor + bearing * ((dist + 4.0) / radius)).normalized()
			var target_ws: float = float(prov.water_surface(look_dir))
			if target_ws <= -1.0e8 or absf(target_ws - anchor_ws) > 4.0:
				target_ws = anchor_ws
			var target: Vector3 = center + look_dir * (radius + TILE_LIFT + target_ws) + up * 0.10
			cam.position = eye_pos
			_assert(bool(SeatLawScript.aim(cam, target, up)),
				"%s/%s camera aimed on the radial up" % [str(site["slug"]), str(view["slug"])])
			cam.current = true
			await process_frame
			cam.current = true
			await RenderingServer.frame_post_draw
			var img: Image = root.get_texture().get_image()
			var fname: String = "%s_%s_%s.png" % [_tag, str(site["slug"]), str(view["slug"])]
			var path: String = _out_dir.path_join(fname)
			if img != null:
				img.save_png(path)
			_assert(img != null and img.get_width() == WIDTH and img.get_height() == HEIGHT,
				"saved %s (%s)" % [fname, ("%dx%d" % [img.get_width(), img.get_height()]) if img != null else "null"])
			if img != null:
				var spread: float = _luma_spread(img)
				_assert(spread > 3.0, "%s is a drawn frame (luma spread %.1f)" % [fname, spread])
			print("  water view %s cam_ws=%.2f target_ws=%.2f" % [str(view["slug"]), cam_ws, target_ws])


func _count_meshes(n: Node) -> int:
	var count: int = 1 if n is MeshInstance3D else 0
	for c in n.get_children():
		count += _count_meshes(c)
	return count


## Sample luma over a grid and return max-min so an all-black/blank frame fails.
func _luma_spread(img: Image) -> float:
	var lo: float = 1e9
	var hi: float = -1e9
	var step_x: int = maxi(1, img.get_width() / 24)
	var step_y: int = maxi(1, img.get_height() / 14)
	for y in range(0, img.get_height(), step_y):
		for x in range(0, img.get_width(), step_x):
			var c: Color = img.get_pixel(x, y)
			var l: float = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			lo = minf(lo, l)
			hi = maxf(hi, l)
	return (hi - lo) * 255.0
