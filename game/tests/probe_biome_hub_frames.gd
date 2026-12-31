## probe_biome_hub_frames.gd -- round 30 in-world frames for two biome hubs.
##
## The live checks kept getting skipped, so this probe boots the REAL globe
## world (`res://scenes/worlds/globe_world.tscn`, real terrain clipmap, real
## scatter/dress, real sky and lighting), teleports the local body to the zone
## seat, lets the clipmap cold-build around the site, then stands a receipt
## camera on the walk surface and saves PNGs of:
##   <tag>_drowned_causeway_{wide,eye,rear}.png
##   <tag>_emberreach_arch_{wide,eye,rear}.png
## (`SYN_BIOME_FRAMES_TAG`, default "round32"; the same seats as round 31).
##
## It is a visual receipt, not a build gate: `--headless` runs the data leg and
## exits 0 without drawing. Run under Xvfb + Vulkan lavapipe:
##   SYN_BIOME_FRAMES_DIR=<abs dir> godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_biome_hub_frames.gd
## Pinned in [untriaged] in scripts/testsets.conf.
extends SceneTree

const WORLD := "res://scenes/worlds/globe_world.tscn"
const SeatLawScript = preload("res://core/world/seat_law.gd")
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

var _out_dir := ""
var _tag := "round32"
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
	cam.far = 4000.0
	root.add_child(cam)

	for site in SITES:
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
	# Leave the world cleanly.
	cam.queue_free()
	globe.queue_free()
	await process_frame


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
