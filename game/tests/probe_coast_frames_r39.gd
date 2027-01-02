## probe_coast_frames_r39.gd -- round 39 eye-level frames for the coast work.
##
## Two receipts in one probe on the live globe world:
##   <tag>_savanna_coast.png  the savanna coast from the high veldt shoulder
##                            (the round 38 savanna probe camera, eye 1.8 m
##                            above the walk surface). ROUND 39: the probe
##                            camera's far clip is 60000 m, not 4000 m -- at
##                            4000 m the sea shell was cut before the horizon
##                            and the frame read pale, hiding the true coast.
##   <tag>_beach_{overlook,waterline,far_shore}.png  the round 38 cove spots.
##
## Env: SYN_FRAMES_DIR (default res://captures/agent/round39_frames),
##      SYN_FRAMES_TAG (default "r39"), SYN_FRAMES_FAR (default 60000),
##      SYN_FRAMES_ONLY (comma list of slugs).
## Needs Xvfb + Vulkan lavapipe (like probe_biome_hub_frames):
##   sh scripts/shot_scene.sh --probe probe_coast_frames_r39
## Pinned in [untriaged] in scripts/testsets.conf.
extends SceneTree

const WORLD := "res://scenes/worlds/globe_world.tscn"
const SeatLawScript = preload("res://core/world/seat_law.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WIDTH := 1280
const HEIGHT := 720
const TILE_LIFT := 0.52
const SAVANNA := Vector3(0.94071, 0.22700, -0.25205)

var _out_dir := "res://captures/agent/round39_frames"
var _tag := "r39"
var _far := 60000.0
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
	if DisplayServer.get_name() == "headless":
		print("DiagFrames: headless draws nothing")
		quit(0)
		return
	var env_tag: String = OS.get_environment("SYN_FRAMES_TAG")
	if not env_tag.is_empty():
		_tag = env_tag
	var env_dir: String = OS.get_environment("SYN_FRAMES_DIR")
	if not env_dir.is_empty():
		_out_dir = env_dir
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	var env_far: String = OS.get_environment("SYN_FRAMES_FAR")
	if not env_far.is_empty():
		_far = float(env_far)
	var only_raw: String = OS.get_environment("SYN_FRAMES_ONLY")
	if not only_raw.is_empty():
		for slug in only_raw.split(","):
			_only[slug.strip_edges()] = true
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await _render_leg()
	print("DiagFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _settle(globe: Node3D, clip) -> void:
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


func _shoot(cam: Camera3D, slug: String) -> void:
	cam.current = true
	await process_frame
	cam.current = true
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var fname: String = "%s_%s.png" % [_tag, slug]
	var path: String = _out_dir.path_join(fname)
	if img != null:
		img.save_png(path)
		print("saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	_assert(img != null and img.get_width() == WIDTH and img.get_height() == HEIGHT,
		"saved %s" % fname)


func _render_leg() -> void:
	print("-- booting the real globe world --")
	var packed: PackedScene = load(WORLD)
	_assert(packed != null, "globe_world.tscn loads")
	if packed == null:
		return
	var globe: Node3D = packed.instantiate()
	root.add_child(globe)
	var deadline: int = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var built: Dictionary = globe.get("biome_landmarks")
		if built.has("landmark_biome_swamp_causeway") and built.has("landmark_biome_badlands_arch"):
			break
	var clip = globe.get("clipmap")
	var player = globe.get("player")
	_assert(clip != null and player != null, "the live world has a clipmap and a local player body")
	if clip == null or player == null:
		return
	var radius: float = float(globe.get("planet_radius"))
	var sea: float = float(clip.provider.sea_level())
	var cam := Camera3D.new()
	cam.name = "DiagFramesCamera"
	cam.fov = 65.0
	cam.near = 0.1
	cam.far = _far
	root.add_child(cam)
	print("camera far=%.0f" % cam.far)

	# The savanna coast from the high veldt shoulder, the same camera the
	# round 38 savanna probe used (eye 1.8 m above the walk surface).
	if _only.is_empty() or _only.has("savanna_coast"):
		var center: Vector3 = globe.get("planet_center")
		var anchor: Vector3 = SAVANNA.normalized()
		var cam_dir: Vector3 = Vector3(18504.6, 5737.496, -6643.523).normalized()
		var tgt_dir: Vector3 = Vector3(17898.6, 6815.819, -5783.444).normalized()
		var gh: float = float(clip.walk_surface_h(cam_dir))
		player.global_position = center + anchor * (radius + TILE_LIFT + float(clip.walk_surface_h(anchor)) + 1.0)
		player.velocity = Vector3.ZERO
		await _settle(globe, clip)
		center = globe.get("planet_center")
		var up: Vector3 = cam_dir
		var eye_pos: Vector3 = center + cam_dir * (radius + TILE_LIFT + gh) + up * 1.8
		var target: Vector3 = center + tgt_dir * (radius + TILE_LIFT + sea) + up * 1.5
		cam.position = eye_pos
		_assert(bool(SeatLawScript.aim(cam, target, up)), "savanna_coast camera aimed on the radial up")
		print("view savanna_coast cam_dir=%s target_dir=%s gh=%.2f sea=%.2f cam_r=%.1f dist=%.0f" % [cam_dir, tgt_dir, gh, sea, eye_pos.distance_to(center), eye_pos.distance_to(target)])
		await _shoot(cam, "savanna_coast")

	# The round 38 cove spots (same world-space points that produced the
	# round 38 frames; positions are planet-centred at boot).
	var SPOTS := [
		{"slug": "beach_overlook", "cam": Vector3(19984.79, 1166.407, 0.0), "target": Vector3(19967.43, 1210.505, 0.0)},
		{"slug": "beach_waterline", "cam": Vector3(19970.71, 1214.704, 0.0), "target": Vector3(19968.66, 1205.969, 0.0)},
		{"slug": "beach_far_shore", "cam": Vector3(19971.2, 1209.722, 0.0), "target": Vector3(19961.21, 1333.151, 0.0)},
	]
	for spot in SPOTS:
		var slug := str(spot["slug"])
		if not _only.is_empty() and not _only.has(slug):
			continue
		var cpos: Vector3 = spot["cam"]
		var cam_dir: Vector3 = cpos.normalized()
		var center2: Vector3 = globe.get("planet_center")
		var gh2: float = float(clip.walk_surface_h(cam_dir))
		player.global_position = center2 + cam_dir * (radius + TILE_LIFT + gh2 + 1.0)
		player.velocity = Vector3.ZERO
		await _settle(globe, clip)
		center2 = globe.get("planet_center")
		var up2: Vector3 = cam_dir
		var eye2: Vector3 = center2 + cam_dir * (radius + TILE_LIFT + maxf(gh2, sea)) + up2 * 1.8
		var tdir: Vector3 = (spot["target"] as Vector3).normalized()
		var target2: Vector3 = center2 + tdir * (radius + TILE_LIFT + sea) + up2 * 6.0
		cam.position = eye2
		_assert(bool(SeatLawScript.aim(cam, target2, up2)), "%s camera aimed on the radial up" % slug)
		print("view %s cam_dir=%s target_dir=%s gh=%.2f" % [slug, cam_dir, tdir, gh2])
		await _shoot(cam, slug)

	cam.queue_free()
	globe.queue_free()
	await process_frame
