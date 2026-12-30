## probe_model_lod_frames.gd -- rendered receipts for the shipped marker LOD
## chains (#196 / T095).
##
## Advances the camera across each marker's declared LOD distance (just inside
## and just beyond) and saves PNG frames of the REAL marker nodes (`moon_gate.gd`,
## `ancient_door.gd`, `concord_stone.gd`), mounted through the real
## `MarkerBody.mount` + `MarkerMaterial` + the marker's own `_process` LOD call:
##   <id>_inside.png   camera at d - 0.5 m, level 0 (full mesh)
##   <id>_beyond.png   camera at d + 0.5 m, level 1 (_lod1 mesh)
##   <id>_full_at.png  camera at d + 0.5 m, level 0 forced (same-view control)
##
## The inside/beyond pair shows the switch a player sees; the full_at frame
## isolates the mesh change at one camera so the two looks can be compared
## pixel for pixel.
##
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this file is a receipt, not a build gate.
##
## Run (with the Mesa stage `scripts/play_native.sh` uses):
##   SYN_LOD_FRAMES_DIR=/tmp/lod_frames \
##   godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_model_lod_frames.gd
## Optional: SYN_LOD_FRAMES_ONLY=moon_gate,ancient_door (short names) renders a
## subset. Pinned in [untriaged] in scripts/testsets.conf (needs a renderer).
extends SceneTree

const MarkerBody = preload("res://core/world/marker_body.gd")

const WIDTH := 1280
const HEIGHT := 720
## The third-person camera's eye height above the ground (camera pitch pivot).
const EYE_HEIGHT := 1.8
## The world camera's field of view (`globe_world.gd`).
const FOV := 70.0
## How far inside / beyond the declared distance each shot sits.
const OFFSET_M := 0.5

const MARKERS := [
	{"id": "marker_moon_gate", "script": "res://entities/moon_gate.gd", "short": "moon_gate"},
	{"id": "marker_ancient_door", "script": "res://entities/ancient_door.gd", "short": "ancient_door"},
	{"id": "marker_concord_stone", "script": "res://entities/concord_stone.gd", "short": "concord_stone"},
]

var _out_dir := ""
var _pass := 0
var _fail := 0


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
	_out_dir = OS.get_environment("SYN_LOD_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/lod_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame

	# Stage: daylight sky, a grass ground, the sun and a front fill light.
	# Marker meshes ride BodyFinish.BODY_LAYER (layer 2), so every light's
	# cull mask must include it -- a default DirectionalLight3D lights layer 1
	# only and would leave the marker black.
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

	var cam := Camera3D.new()
	cam.name = "LodFrameCamera"
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)

	var only: String = OS.get_environment("SYN_LOD_FRAMES_ONLY")
	var wanted: PackedStringArray = only.split(",", false) if not only.is_empty() else PackedStringArray()
	for spec in MARKERS:
		if not wanted.is_empty() and not wanted.has(str(spec["short"])):
			continue
		await _shoot_marker(spec, cam)

	print("ModelLodFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## Put the camera at a true distance from the marker's origin (the node the LOD
## law measures from) on the front (+Z) side, at eye height.
func _place_camera(cam: Camera3D, dist: float, aim_y: float) -> void:
	var z: float = sqrt(maxf(dist * dist - EYE_HEIGHT * EYE_HEIGHT, 0.01))
	cam.global_position = Vector3(0.0, EYE_HEIGHT, z)
	cam.look_at(Vector3(0.0, aim_y, 0.0), Vector3.UP)


func _shoot(path: String) -> void:
	for _i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var err: int = img.save_png(path)
	_assert(err == OK and not img.is_empty(), "saved %s (%dx%d)" % [path.get_file(), img.get_width(), img.get_height()])


func _shoot_marker(spec: Dictionary, cam: Camera3D) -> void:
	var id: String = str(spec["id"])
	var short_id: String = str(spec["short"])
	print("-- %s" % id)
	var rec: ModelData = load("res://data/models/markers/%s.tres" % id)
	_assert(rec != null and rec.has_lod(), "%s record carries a LOD chain" % id)
	if rec == null or not rec.has_lod():
		return
	var d: float = rec.lod_distances[0]
	var script: GDScript = load(str(spec["script"]))
	var marker: Node3D = script.new()
	marker.name = "Marker_" + short_id
	root.add_child(marker)
	await process_frame
	await process_frame

	var base_root: Node3D = marker.get_node_or_null("ModelRoot") as Node3D
	var lod_root: Node3D = marker.get_node_or_null("ModelRootLOD1") as Node3D
	_assert(base_root != null and lod_root != null, "%s mounts ModelRoot and ModelRootLOD1" % id)
	if base_root == null or lod_root == null:
		marker.queue_free()
		return
	var body_mesh: MeshInstance3D = MarkerBody._first_mesh(base_root)
	_assert(body_mesh != null and body_mesh.mesh != null, "%s base body is a real mesh" % id)
	if body_mesh == null:
		marker.queue_free()
		return
	var aim_y: float = body_mesh.position.y

	# 1. Just inside the declared distance: level 0, the full mesh.
	_place_camera(cam, d - OFFSET_M, aim_y)
	await process_frame
	await process_frame
	var lv_in: int = MarkerBody.current_lod_level(marker)
	var measured_in: float = marker.global_position.distance_to(cam.global_position)
	_assert(lv_in == 0, "%s at %.2f m (inside %.1f m): level 0 (%s)" % [id, measured_in, d, "via its own _process"])
	_assert(base_root.visible and not lod_root.visible, "%s inside: full root visible, LOD1 hidden" % id)
	await _shoot(_out_dir.path_join("lod_%s_inside.png" % short_id))

	# 2. Just beyond: level 1, the clustered _lod1 mesh.
	_place_camera(cam, d + OFFSET_M, aim_y)
	await process_frame
	await process_frame
	var lv_out: int = MarkerBody.current_lod_level(marker)
	var measured_out: float = marker.global_position.distance_to(cam.global_position)
	_assert(lv_out == 1, "%s at %.2f m (beyond %.1f m): level 1 (%s)" % [id, measured_out, d, "via its own _process"])
	_assert(not base_root.visible and lod_root.visible, "%s beyond: LOD1 root visible, full hidden" % id)
	await _shoot(_out_dir.path_join("lod_%s_beyond.png" % short_id))

	# 3. Same camera as (2), full mesh forced: the same-view A/B control.
	marker.set_process(false)
	base_root.visible = true
	lod_root.visible = false
	await _shoot(_out_dir.path_join("lod_%s_full_at.png" % short_id))
	marker.set_process(true)
	await process_frame
	await process_frame
	_assert(MarkerBody.current_lod_level(marker) == 1, "%s returns to level 1 after the control shot" % id)

	print("    %s: d=%.1f m, inside %.2f m L%d, beyond %.2f m L%d" % [
		id, d, measured_in, lv_in, measured_out, lv_out])
	marker.queue_free()
	await process_frame
	await process_frame
