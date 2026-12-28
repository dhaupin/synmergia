## probe_housing_frames.gd -- rendered look receipt for the T096 housing wave.
##
## Builds the REAL housing nodes through HousingService (`_build_house_node`,
## `_build_station_node`) on a daylight stage and saves frames of the three
## authored house tiers (front three-quarter view) and the four functional
## station props. Each frame is an A/B pair: the node is hidden for the first
## capture and shown for the second, so the ink delta proves the model is
## really drawn and the saved PNG is the frame a player would see.
##
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this file is a receipt, not a build gate.
##
## Run:
##   SYN_HOUSING_FRAMES_DIR=/tmp/housing_frames \
##   godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_housing_frames.gd
## Optional: SYN_HOUSING_FRAMES_ONLY=claim,cottage,hall,stations renders a subset.
## Pinned in [untriaged] in scripts/testsets.conf (needs a renderer).
extends SceneTree

const TIERS := [
	{"short": "claim", "id": "house_claim", "cam": Vector3(5.2, 2.3, 8.2), "aim": Vector3(0.0, 1.3, 0.0)},
	{"short": "cottage", "id": "house_cottage", "cam": Vector3(7.4, 3.4, 11.6), "aim": Vector3(0.0, 2.5, 0.0)},
	{"short": "hall", "id": "house_hall", "cam": Vector3(9.8, 5.0, 15.5), "aim": Vector3(0.0, 4.2, 0.0)},
]
const STATIONS := [
	{"id": "furn_anvil_iron", "fn": "blacksmith"},
	{"id": "furn_forge_coal", "fn": "crafting_forge"},
	{"id": "furn_workbench_oak", "fn": "crafting_workbench"},
	{"id": "furn_cauldron_brew", "fn": "crafting_alchemy"},
]
const FOV := 60.0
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
	_out_dir = OS.get_environment("SYN_HOUSING_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/housing_frames"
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
	_cam.name = "HousingFrameCamera"
	_cam.fov = FOV
	_cam.current = true
	root.add_child(_cam)

	var only: String = OS.get_environment("SYN_HOUSING_FRAMES_ONLY")
	var wanted: PackedStringArray = only.split(",", false) if not only.is_empty() else PackedStringArray()

	if wanted.is_empty() or wanted.has("claim") or wanted.has("cottage") or wanted.has("hall"):
		for spec in TIERS:
			var short_id: String = str(spec["short"])
			if not wanted.is_empty() and not wanted.has(short_id):
				continue
			await _shoot_tier(spec, ds, svc)
	if wanted.is_empty() or wanted.has("stations"):
		await _shoot_stations(svc)

	_finish()


func _shoot_tier(spec: Dictionary, ds, svc) -> void:
	var short_id: String = str(spec["short"])
	var id: String = str(spec["id"])
	var hdata = ds.get_house(id)
	_assert(hdata != null and str(hdata.model_path) == "res://data/models/props/%s.glb" % id,
		"%s: tier names its authored GLB" % id)
	if hdata == null:
		return
	var house: StaticBody3D = svc._build_house_node("frame_%s" % short_id, Vector3.ZERO, hdata)
	root.add_child(house)
	await process_frame
	await process_frame
	var meshes: Array = []
	_collect_meshes(house, meshes)
	_assert(house.get_node_or_null("ModelRoot") != null and meshes.size() > 0,
		"%s: built node mounts ModelRoot with %d folded mesh(es)" % [id, meshes.size()])

	_cam.global_position = spec["cam"]
	_cam.look_at(spec["aim"], Vector3.UP)
	house.visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	house.visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= INK_THRESHOLD, "%s: model draws real ink (%.2f%% of sampled pixels changed)" % [id, pct * 100.0])
	var path: String = _out_dir.path_join("housing_%s.png" % short_id)
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    %s: %.2f%% changed, %d meshes" % [id, pct * 100.0, meshes.size()])
	house.queue_free()
	await process_frame
	await process_frame


func _shoot_stations(svc) -> void:
	var row: Array = []
	for i in STATIONS.size():
		var spec: Dictionary = STATIONS[i]
		var node: StaticBody3D = svc._build_station_node(str(spec["id"]), str(spec["fn"]), i)
		root.add_child(node)
		row.append(node)
	await process_frame
	await process_frame
	var mounted := 0
	for node in row:
		var meshes: Array = []
		_collect_meshes(node, meshes)
		if (node as Node3D).get_node_or_null("ModelRoot") != null and meshes.size() > 0:
			mounted += 1
	_assert(mounted == STATIONS.size(), "stations: %d of %d placed nodes mount folded models" % [mounted, STATIONS.size()])
	_cam.global_position = Vector3(2.25, 1.9, 4.4)
	_cam.look_at(Vector3(2.25, 0.75, 0.0), Vector3.UP)
	for node in row:
		(node as Node3D).visible = false
	await process_frame
	await process_frame
	var before: Image = await _grab()
	for node in row:
		(node as Node3D).visible = true
	await process_frame
	await process_frame
	var after: Image = await _grab()
	var pct: float = _ink_delta(before, after)
	_assert(pct >= INK_THRESHOLD, "stations: models draw real ink (%.2f%% of sampled pixels changed)" % (pct * 100.0))
	var path: String = _out_dir.path_join("housing_stations.png")
	_assert(after.save_png(path) == OK, "saved %s (%dx%d)" % [path.get_file(), after.get_width(), after.get_height()])
	print("    stations: %.2f%% changed" % (pct * 100.0))
	for node in row:
		node.queue_free()
	await process_frame
	await process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _collect_meshes(n: Node, out: Array) -> void:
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
	print("HousingFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
