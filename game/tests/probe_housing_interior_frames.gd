## probe_housing_interior_frames.gd -- rendered look receipt for the T105
## housing interior wave (task T105-SYN-H33YF).
##
## T100 left the house interior, the plot door and the placed furnishing boxes
## unviewed; T105 mounts the seven decorative furnishing GLBs folded inside
## the room and T106 replaces the flat-coloured room boxes with the authored
## sculta interior shells (interior_claim / interior_cottage / interior_hall).
## This probe builds the REAL nodes through HousingService
## (`_build_interior_node`, `_build_furnishing_node`, `_build_house_node`) on a
## daylight stage and saves three frames at 1280 x 720:
##   interior_front  the hall room seen from the back-left corner toward the
##                   exit door (coat rack, chair, potted megaseed, exit door)
##   interior_back   the hall room seen from the front-right corner toward the
##                   back wall (fireplace, bookshelf, plank bed, lantern post)
##   door_front      the cottage front wall with its HouseDoor (dark timber)
## Each frame is an A/B pair: the furnishing nodes (or the door) are hidden
## for the first capture and shown for the second, so the ink delta proves the
## mounted models really draw; the saved PNG is the frame a player would see.
##
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this file is a receipt, not a build gate. Pinned in [untriaged].
##
## Run:
##   SYN_HOUSING_INTERIOR_DIR=/tmp/housing_interior \
##   godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_housing_interior_frames.gd
extends SceneTree

const TIER := "house_hall"
const DOOR_TIER := "house_cottage"
## [id, x, z] metres from the room centre; all inside the hall clear floor
## (x 3.3 / z 2.8) and clear of the doorway path.
const LAYOUT := [
	["furn_bookshelf", -2.3, -2.25],
	["furn_fireplace_stone", 0.35, -2.25],
	["furn_lantern_post", 2.8, -2.25],
	["furn_potted_megaseed", 2.75, -1.0],
	["furn_plank_bed", -2.25, -0.1],
	["furn_coat_rack", 2.75, 1.0],
	["furn_wooden_chair", 1.0, 0.4],
]
const INTERIOR_FRAMES := [
	{"name": "interior_front", "cam": Vector3(-2.4, 2.3, -1.2), "aim": Vector3(0.8, 1.2, 2.4), "fov": 75.0, "min_ink": 0.02},
	{"name": "interior_back", "cam": Vector3(2.9, 2.0, 2.3), "aim": Vector3(-0.5, 1.0, -2.4), "fov": 72.0, "min_ink": 0.02},
]
const DOOR_CAM := Vector3(3.4, 2.4, 7.4)
const DOOR_AIM := Vector3(0.2, 1.4, 2.8)
const STRIDE := 4
const INK_THRESHOLD := 0.05

var _out_dir := ""
var _pass := 0
var _fail := 0
var _cam: Camera3D = null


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
	_out_dir = OS.get_environment("SYN_HOUSING_INTERIOR_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/housing_interior"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("HousingService")
	_assert(ds != null and svc != null, "DataService and HousingService autoloads present")
	if ds == null or svc == null:
		_finish()
		return
	if not ds._loaded:
		ds.load_all_data()

	# Stage: daylight sky, grass ground, the sun and a front fill light.
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.56, 0.72)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.66, 0.76)
	env.ambient_light_energy = 0.55
	world_env.environment = env
	root.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 20.0, 0.0)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.light_cull_mask = 0xFFFFF
	root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
	fill.light_energy = 0.45
	fill.shadow_enabled = false
	fill.light_cull_mask = 0xFFFFF
	root.add_child(fill)

	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(160.0, 160.0)
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.30, 0.36, 0.26)
	ground_mat.roughness = 1.0
	ground_mesh.material = ground_mat
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = ground_mesh
	root.add_child(ground)

	_cam = Camera3D.new()
	_cam.name = "HousingInteriorFrameCamera"
	_cam.fov = 60.0
	_cam.current = true
	root.add_child(_cam)

	await _shoot_interior(ds, svc)
	await _shoot_door(ds, svc)
	_finish()


func _shoot_interior(ds, svc) -> void:
	var hdata = ds.get_house(TIER)
	_assert(hdata != null, "%s: HouseData resolves" % TIER)
	if hdata == null:
		return
	var interior: Node3D = svc._build_interior_node("frame_plot", hdata)
	root.add_child(interior)
	# Stage only: lift the room 5 cm off the stage ground plane so the floor's
	# top face does not z-fight the ground (in the game the room floats 400 m up).
	interior.position.y = 0.05
	# Warm room lights: the closed shell blocks the sun, so the interior is
	# lit the way a lit house is (no shadows on the fill lamps).
	for spec in [[Vector3(0.0, 3.9, 0.0), 1.5], [Vector3(-2.0, 3.8, -1.5), 1.2], [Vector3(2.0, 3.8, 1.2), 1.2]]:
		var lamp := OmniLight3D.new()
		lamp.position = spec[0]
		lamp.omni_range = 10.0
		lamp.light_energy = spec[1]
		lamp.light_color = Color(1.0, 0.92, 0.80)
		lamp.shadow_enabled = false
		lamp.light_cull_mask = 0xFFFFF
		interior.add_child(lamp)
	var furn_nodes: Array = []
	for i in LAYOUT.size():
		var row: Array = LAYOUT[i]
		var node: StaticBody3D = svc._build_furnishing_node("frame_plot", {
			"uid": i + 1, "furnishing_id": str(row[0]),
			"x": float(row[1]), "z": float(row[2]),
		})
		interior.add_child(node)
		node.position = Vector3(float(row[1]), float(node.get_meta("half_height", 0.5)), float(row[2]))
		furn_nodes.append(node)
	await process_frame
	await process_frame
	var mounted := 0
	for node in furn_nodes:
		var meshes: Array = []
		_collect_meshes((node as Node3D).get_node_or_null("ModelRoot"), meshes)
		if (node as Node3D).get_node_or_null("ModelRoot") != null and meshes.size() > 0:
			mounted += 1
	_assert(mounted == LAYOUT.size(), "interior: %d of %d placed furnishings mount folded models" % [mounted, LAYOUT.size()])
	var exit_door: Node = interior.get_node_or_null("ExitDoor")
	_assert(exit_door != null and exit_door.is_in_group("house_doors"), "interior: the exit HouseDoor rides the room shell")

	for spec in INTERIOR_FRAMES:
		_cam.fov = float(spec["fov"])
		_cam.global_position = spec["cam"]
		_cam.look_at(spec["aim"], Vector3.UP)
		for node in furn_nodes:
			(node as Node3D).visible = false
		await process_frame
		await process_frame
		var before: Image = await _grab()
		for node in furn_nodes:
			(node as Node3D).visible = true
		await process_frame
		await process_frame
		var after: Image = await _grab()
		var pct: float = _ink_delta(before, after)
		var frame_name: String = str(spec["name"])
		_assert(pct >= float(spec["min_ink"]),
			"%s: furnishing models draw real ink (%.2f%% of sampled pixels changed)" % [frame_name, pct * 100.0])
		var path: String = _out_dir.path_join("housing_%s.png" % frame_name)
		_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
		print("    %s: %.2f%% changed" % [frame_name, pct * 100.0])

	interior.queue_free()
	await process_frame
	await process_frame


func _shoot_door(ds, svc) -> void:
	var hdata = ds.get_house(DOOR_TIER)
	_assert(hdata != null, "%s: HouseData resolves" % DOOR_TIER)
	if hdata == null:
		return
	var house: StaticBody3D = svc._build_house_node("frame_door", Vector3.ZERO, hdata)
	root.add_child(house)
	await process_frame
	await process_frame
	var door: Node3D = house.get_node_or_null("HouseDoor") as Node3D
	_assert(door != null and door.is_in_group("house_doors"), "door: the built house carries its HouseDoor on the front wall")
	if door == null:
		house.queue_free()
		return
	_cam.fov = 60.0
	_cam.global_position = DOOR_CAM
	_cam.look_at(DOOR_AIM, Vector3.UP)
	door.visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	door.visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= 0.008, "door_front: the HouseDoor panel draws real ink (%.2f%% of sampled pixels changed)" % (pct * 100.0))
	var path: String = _out_dir.path_join("housing_door_front.png")
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    door_front: %.2f%% changed" % (pct * 100.0))
	house.queue_free()
	await process_frame
	await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _collect_meshes(n: Node, out: Array) -> void:
	if n == null:
		return
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


## Fraction of sampled pixels that changed by more than INK_THRESHOLD between
## the hidden baseline and the shown frame.
func _ink_delta(a: Image, b: Image) -> float:
	var w: int = mini(a.get_width(), b.get_width())
	var h: int = mini(a.get_height(), b.get_height())
	var changed: int = 0
	var total: int = 0
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			var d: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			if d > INK_THRESHOLD:
				changed += 1
			total += 1
			x += STRIDE
		y += STRIDE
	return float(changed) / float(maxi(total, 1))


func _finish() -> void:
	print("HousingInteriorFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
