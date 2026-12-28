## probe_perf_look_frames.gd -- rendered look receipts for the T097 perf changes
## that were count-checked only (T098-SYN-K40VK).
##
## Three receipts, each rendered at 1280x720 on the real node/mesh/material:
##   1. T098-SYN-K40VK-wildflower.png + -wildflower-crop.png
##      The real PropLayer wildflower batch (`_batch_wildflower_details`: the
##      8-tri octahedron bloom `_wildflower_bloom_mesh` + the 6-tri 3-sided open
##      stem `_wildflower_stem_mesh`, the real FoliageWindShader material,
##      per-instance colours) staged as a clump on a grass ground. The crop is
##      a 4x nearest-neighbour blow-up of one bloom + stem (x4).
##   2. T098-SYN-K40VK-stars.png + -stars-side.png
##      The real `entities/sky_sign_renderer.gd` (one MultiMeshInstance3D named
##      `Stars`, 12 instances, one billboard material) against a night sky:
##      straight-on, then the camera moved 45 deg sideways without re-aiming
##      (a billboard still faces the camera; an un-billboarded quad would
##      foreshorten ~0.71x).
##   3. T098-SYN-K40VK-actor_<name>_switch.png, -actor_<name>_ab.png and
##      -actor_<name>_close.png for two T097 actor LOD chains
##      (`npc_merchant_general`, `enemy_bandit`): base GLB and its `_lod1.glb`
##      side by side at the record's declared switch distance (base left,
##      lod1 right), a 4x A/B strip cropped from that switch frame, and a
##      closer 6 m pair (a close-up, NOT the switch distance).
##
## Needs a real renderer: Mesa lavapipe (Vulkan) under Xvfb; `--headless`
## draws nothing, so this file is a pixel receipt, not a build gate.
##
## Run (staged root at /tmp/t096gl/root; see scripts/play_native.sh):
##   /tmp/t096gl/root/usr/bin/Xvfb :97 -screen 0 1280x720x24 -nolisten tcp &
##   DISPLAY=:97 LD_LIBRARY_PATH=/tmp/t096gl/root/usr/lib/x86_64-linux-gnu \
##     VK_ICD_FILENAMES=/tmp/t096gl/root/usr/share/vulkan/icd.d/lvp_icd.json \
##     VK_DRIVER_FILES=/tmp/t096gl/root/usr/share/vulkan/icd.d/lvp_icd.json \
##     LIBGL_ALWAYS_SOFTWARE=1 SYN_LOOK_FRAMES_DIR=<abs dir> \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##       --script res://tests/probe_perf_look_frames.gd
## Output names are prefixed T098-SYN-K40VK-. Pinned in [untriaged] in
## scripts/testsets.conf (needs a GL stack).
extends SceneTree

const WIDTH := 1280
const HEIGHT := 720
const FOV := 70.0
const EYE_HEIGHT := 1.8
const PREFIX := "T098-SYN-K40VK-"

const ACTORS := [
	{"short": "npc_merchant_general", "rec": "res://data/models/npcs/npc_merchant_general.tres"},
	{"short": "enemy_bandit", "rec": "res://data/models/enemies/enemy_bandit.tres"},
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
	if DisplayServer.get_name() == "headless":
		print("PerfLookFrames: headless display draws nothing; run under Xvfb + lavapipe (see header)")
		quit(0)
		return
	_out_dir = OS.get_environment("SYN_LOOK_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/look_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	print("-- wildflower (8-tri bloom + 6-tri stem, real PropLayer batch)")
	await _stage_wildflower()
	print("-- star billboard (one MultiMesh, real sky_sign_renderer.gd)")
	await _stage_stars()
	for spec in ACTORS:
		print("-- actor LOD (real base GLB vs _lod1.glb)")
		await _stage_actor(str(spec["short"]), str(spec["rec"]))
	print("PerfLookFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## ---------------------------------------------------------------------------
## Helpers


func _mesh_tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var t := 0
	for i in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(i)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and idx.size() > 0:
			t += int(idx.size()) / 3
		else:
			var vt = arr[Mesh.ARRAY_VERTEX]
			if vt != null:
				t += int(vt.size()) / 3
	return t


func _subtree_tris(node: Node) -> int:
	var t := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		t += _mesh_tris((node as MeshInstance3D).mesh)
	for c in node.get_children():
		t += _subtree_tris(c)
	return t


func _count_mesh_instances(node: Node) -> int:
	var n := 1 if node is MeshInstance3D else 0
	for c in node.get_children():
		n += _count_mesh_instances(c)
	return n


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c in node.get_children():
		var ap: AnimationPlayer = _find_anim_player(c)
		if ap != null:
			return ap
	return null


## Combined AABB of every MeshInstance3D under `node`, expressed in `base`'s
## local space (pre-skinning mesh bounds transformed through the node chain).
func _local_aabb(node: Node, base: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var to_base: Transform3D = base.global_transform.affine_inverse()
	for mi in _mesh_instances(node):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var xf: Transform3D = to_base * m.global_transform
		var box: AABB = xf * m.get_aabb()
		if first:
			out = box
			first = false
		else:
			out = out.merge(box)
	return out


func _mesh_instances(node: Node) -> Array:
	var out: Array = []
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		out.append_array(_mesh_instances(c))
	return out


## Play the idle clip (or the first clip) at a fixed time and pause, so base and
## lod1 are posed identically. No-op when the GLB has no AnimationPlayer.
func _rest_pose(node: Node, label: String) -> void:
	var ap: AnimationPlayer = _find_anim_player(node)
	if ap == null:
		print("    %s: no AnimationPlayer (bind pose)" % label)
		return
	var names: PackedStringArray = ap.get_animation_list()
	var pick := ""
	for n in names:
		if str(n).to_lower().find("idle") != -1:
			pick = str(n)
			break
	if pick.is_empty() and names.size() > 0:
		pick = str(names[0])
	print("    %s: clips %s, posed on '%s' @0.2 s" % [label, str(names), pick])
	if pick.is_empty():
		return
	ap.play(pick)
	ap.seek(0.2, true)
	ap.pause()


func _shoot(file: String) -> Image:
	for _i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = img.save_png(path)
	_assert(err == OK and not img.is_empty(), "saved %s (%dx%d)" % [path.get_file(), img.get_width(), img.get_height()])
	return img


## Crop a rect of half extents (half_w, half_h) px around `center` (clamped to
## the image) and blow it up `scale`x nearest-neighbour.
func _crop_scaled(img: Image, center: Vector2, half_w: int, half_h: int, scale: int) -> Image:
	var w := int(img.get_width())
	var h := int(img.get_height())
	var cx := clampi(int(round(center.x)), 0, w - 1)
	var cy := clampi(int(round(center.y)), 0, h - 1)
	var x0 := clampi(cx - half_w, 0, w - 1)
	var y0 := clampi(cy - half_h, 0, h - 1)
	var x1 := clampi(cx + half_w, 0, w)
	var y1 := clampi(cy + half_h, 0, h)
	var region: Image = img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
	if region == null or region.is_empty():
		return null
	region.resize(region.get_width() * scale, region.get_height() * scale, Image.INTERPOLATE_NEAREST)
	return region


## Side-by-side strip: left image, a 6 px dark gap, right image.
func _save_strip(left: Image, right: Image, file: String) -> void:
	if left == null or right == null:
		_assert(false, "strip %s has both crops" % file)
		return
	var gap := 6
	var w: int = left.get_width() + gap + right.get_width()
	var h: int = maxi(left.get_height(), right.get_height())
	var out: Image = Image.create(w, h, false, left.get_format())
	out.fill(Color(0.05, 0.05, 0.06, 1.0))
	out.blit_rect(left, Rect2i(0, 0, left.get_width(), left.get_height()), Vector2i(0, 0))
	out.blit_rect(right, Rect2i(0, 0, right.get_width(), right.get_height()), Vector2i(left.get_width() + gap, 0))
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = out.save_png(path)
	_assert(err == OK, "saved %s (%dx%d; left=base, right=lod1)" % [path.get_file(), w, h])


## A daylit stage: sky-coloured environment, sun + fill (cull mask all layers so
## body-layer meshes are lit), a grass ground plane and a 70-degree camera.
func _daylight_stage(with_ground: bool = true) -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.56, 0.72)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.66, 0.76)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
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
	var ground: MeshInstance3D = null
	if with_ground:
		var ground_mesh := PlaneMesh.new()
		ground_mesh.size = Vector2(160.0, 160.0)
		var ground_mat := StandardMaterial3D.new()
		ground_mat.albedo_color = Color(0.27, 0.36, 0.20)
		ground_mat.roughness = 1.0
		ground_mesh.material = ground_mat
		ground = MeshInstance3D.new()
		ground.name = "Ground"
		ground.mesh = ground_mesh
		root.add_child(ground)
	var cam := Camera3D.new()
	cam.name = "LookFrameCamera"
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)
	return {"env": we, "sun": sun, "fill": fill, "ground": ground, "cam": cam}


func _free_nodes(nodes: Array) -> void:
	for n in nodes:
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	for _i in 3:
		await process_frame


## ---------------------------------------------------------------------------
## 1. Wildflower: the real PropLayer batch (8-tri bloom, 6-tri stem)


func _stage_wildflower() -> void:
	var pl_script: GDScript = load("res://core/world/prop_layer.gd")
	_assert(pl_script != null, "core/world/prop_layer.gd loads")
	if pl_script == null:
		return
	var layer = pl_script.new()
	layer.radius_m = 0.0
	layer.ground_lift = 0.0
	var bloom: Mesh = layer._wildflower_bloom_mesh()
	var stem: Mesh = layer._wildflower_stem_mesh()
	_assert(bloom != null and stem != null, "PropLayer builds the wildflower bloom and stem meshes")
	if bloom == null or stem == null:
		return
	var bloom_tris: int = _mesh_tris(bloom)
	var stem_tris: int = _mesh_tris(stem)
	_assert(bloom_tris == 8, "bloom mesh is 8 tris (got %d; the old shared stone sphere was 70)" % bloom_tris)
	_assert(stem_tris == 6, "stem mesh is 6 tris (got %d; the old capped cylinder was 36)" % stem_tris)

	# Footprints: the octahedron keeps the old unit-sphere bounds (radius 1), the
	# 3-sided tube keeps the old unit-cylinder bounds (radius 1, height 1) and
	# carries no caps (every normal horizontal).
	var ref_sphere := SphereMesh.new()
	ref_sphere.radius = 1.0
	ref_sphere.height = 2.0
	var sph_box: AABB = ref_sphere.get_aabb()
	var bloom_box: AABB = bloom.get_aabb()
	_assert(bloom_box.size.distance_to(sph_box.size) < 0.01 and bloom_box.position.distance_to(sph_box.position) < 0.01,
		"bloom AABB %s matches the unit SphereMesh AABB %s" % [str(bloom_box), str(sph_box)])
	var ref_cyl := CylinderMesh.new()
	ref_cyl.top_radius = 1.0
	ref_cyl.bottom_radius = 1.0
	ref_cyl.height = 1.0
	var cyl_box: AABB = ref_cyl.get_aabb()
	var stem_box: AABB = stem.get_aabb()
	_assert(absf(stem_box.size.y - cyl_box.size.y) < 0.001 and absf(stem_box.position.y - cyl_box.position.y) < 0.001,
		"stem AABB %s keeps the unit cylinder height band %s" % [str(stem_box), str(cyl_box)])
	var stem_max_r: float = maxf(maxf(absf(stem_box.position.x), absf(stem_box.end.x)), maxf(absf(stem_box.position.z), absf(stem_box.end.z)))
	_assert(absf(stem_max_r - 1.0) < 0.01, "stem radius reaches the unit cylinder radius (max |x|,|z| = %.3f)" % stem_max_r)
	var s_arr: Array = stem.surface_get_arrays(0)
	var s_verts: PackedVector3Array = s_arr[Mesh.ARRAY_VERTEX]
	var s_norms: PackedVector3Array = s_arr[Mesh.ARRAY_NORMAL]
	var cap_normals := 0
	for n in s_norms:
		if absf(n.y) > 0.001:
			cap_normals += 1
	_assert(s_verts.size() == 18 and cap_normals == 0, "stem is an open 3-sided tube: 18 verts, 0 cap normals (got %d verts, %d cap normals)" % [s_verts.size(), cap_normals])

	# Stage: a clump of real batch nodes on a grass ground.
	var stage: Dictionary = _daylight_stage(true)
	var cam: Camera3D = stage["cam"]
	var spec_clumps := [
		{"pos": Vector3(0.0, 0.0, 0.0), "yaw": 0.0, "hue": 0.50, "pal": 0, "stem_h": 0.62, "patch_r": 0.50, "bloom_n": 6},
		{"pos": Vector3(-0.85, 0.0, -0.30), "yaw": 1.1, "hue": 0.25, "pal": 1, "stem_h": 0.78, "patch_r": 0.62, "bloom_n": 7},
		{"pos": Vector3(0.80, 0.0, -0.45), "yaw": 2.3, "hue": 0.80, "pal": 2, "stem_h": 0.70, "patch_r": 0.58, "bloom_n": 6},
		{"pos": Vector3(-0.35, 0.0, -1.25), "yaw": 0.6, "hue": 0.65, "pal": 3, "stem_h": 0.88, "patch_r": 0.66, "bloom_n": 8},
		{"pos": Vector3(0.55, 0.0, -1.35), "yaw": 3.0, "hue": 0.10, "pal": 0, "stem_h": 0.95, "patch_r": 0.70, "bloom_n": 8},
	]
	var nodes: Array = [stage["env"], stage["sun"], stage["fill"], stage["ground"], cam]
	var first_head := Vector3.ZERO
	var have_head := false
	var total_heads := 0
	for i in range(spec_clumps.size()):
		var s: Dictionary = spec_clumps[i]
		var g := Node3D.new()
		g.name = "Clump%d" % i
		g.position = s["pos"]
		root.add_child(g)
		nodes.append(g)
		var rec: Dictionary = layer.detail_record(pl_script.KIND_WILDFLOWER, Vector3.UP, 0.0, {
			"yaw": float(s["yaw"]), "hue": float(s["hue"]), "pal": int(s["pal"]),
			"stem_h": float(s["stem_h"]), "patch_r": float(s["patch_r"]), "bloom_n": int(s["bloom_n"]),
		})
		layer._batch_wildflower_details([rec], g)
		var head_mmi: MultiMeshInstance3D = g.get_node_or_null("Wildflower") as MultiMeshInstance3D
		var stem_mmi: MultiMeshInstance3D = g.get_node_or_null("WildflowerStem") as MultiMeshInstance3D
		if i == 0:
			_assert(head_mmi != null and stem_mmi != null, "batch adds Wildflower + WildflowerStem MultiMeshes under the clump node")
			if head_mmi != null and stem_mmi != null:
				_assert(head_mmi.multimesh.mesh == bloom and stem_mmi.multimesh.mesh == stem, "both batches use the 8-tri bloom and the 6-tri stem")
				_assert(head_mmi.multimesh.instance_count == int(s["bloom_n"]) and stem_mmi.multimesh.instance_count == int(s["bloom_n"]),
					"batch holds %d bloom + %d stem instances (one pair per bloom)" % [head_mmi.multimesh.instance_count, stem_mmi.multimesh.instance_count])
				_assert(head_mmi.multimesh.use_colors and stem_mmi.multimesh.use_colors, "instances carry per-bloom petal / stem colours")
				var mat: Material = head_mmi.material_override
				_assert(mat is ShaderMaterial, "bloom material is the real foliage ShaderMaterial")
				if mat is ShaderMaterial:
					var sh: Shader = (mat as ShaderMaterial).shader
					var has_cull: bool = sh != null and sh.code.find("cull_disabled") != -1
					_assert(has_cull, "foliage shader is cull_disabled (double-sided: the open stem reads from both sides)")
				var gold: Color = (head_mmi.multimesh.get_instance_color(0) as Color)
				print("    palette check: bloom 0 colour (%.2f, %.2f, %.2f), stem 0 colour (%.2f, %.2f, %.2f)" % [
					gold.r, gold.g, gold.b,
					(stem_mmi.multimesh.get_instance_color(0) as Color).r, (stem_mmi.multimesh.get_instance_color(0) as Color).g, (stem_mmi.multimesh.get_instance_color(0) as Color).b])
		if head_mmi != null:
			total_heads += head_mmi.multimesh.instance_count
			if not have_head:
				var t0: Transform3D = head_mmi.multimesh.get_instance_transform(0)
				first_head = g.global_transform * t0.origin
				have_head = true
	_assert(total_heads >= 30, "staged clump holds %d wildflower heads over %d patches" % [total_heads, spec_clumps.size()])

	cam.global_position = Vector3(0.42, 0.88, 1.78)
	cam.look_at(Vector3(0.0, 0.46, 0.0), Vector3.UP)
	for _i in 3:
		await process_frame
	var img: Image = await _shoot("wildflower.png")
	if have_head and img != null:
		var sp: Vector2 = cam.unproject_position(first_head)
		var gsp: Vector2 = cam.unproject_position(Vector3(first_head.x, 0.0, first_head.z))
		var mid := Vector2(sp.x, (sp.y + gsp.y) * 0.5)
		var half_w: int = 62
		var half_h: int = maxi(int(absf(gsp.y - sp.y) * 0.5) + 24, 60)
		print("    head 0 at %s, ground %s -> crop centre %s half (%d, %d) px" % [str(sp), str(gsp), str(mid), half_w, half_h])
		var crop: Image = _crop_scaled(img, mid, half_w, half_h, 4)
		_assert(crop != null, "wildflower crop of the front bloom + stem")
		if crop != null:
			var cpath: String = _out_dir.path_join(PREFIX + "wildflower-crop.png")
			var cerr: int = crop.save_png(cpath)
			_assert(cerr == OK, "saved %s (%dx%d, 4x nearest)" % [cpath.get_file(), crop.get_width(), crop.get_height()])
	await _free_nodes(nodes)


## ---------------------------------------------------------------------------
## 2. Stars: the one-MultiMesh sky sign renderer against a night sky


func _stage_stars() -> void:
	var had_radius: bool = ProjectSettings.has_setting("synmergia/world/planet_radius")
	var old_radius: Variant = ProjectSettings.get_setting("synmergia/world/planet_radius") if had_radius else null
	# Prototype scale: planet_radius 100 -> _sky_scale() = 1 -> 46 m up, 30 m
	# back, 1.2 m star quads. The real shipped scale is the same law at 40x.
	ProjectSettings.set_setting("synmergia/world/planet_radius", 100.0)
	var ssn: GDScript = load("res://entities/sky_sign_renderer.gd")
	_assert(ssn != null, "entities/sky_sign_renderer.gd loads")
	if ssn == null:
		return
	var r = ssn.new()
	r.name = "SkySignsProbe"
	root.add_child(r)
	r.set_process(false)  # _process reads the SignService autoload, absent in --script runs
	await process_frame

	var sky_scale: float = r._sky_scale()
	var mm: MultiMesh = r._stars_mm.multimesh if r._stars_mm != null else null
	_assert(r._stars_mm != null and r._stars_mm is MultiMeshInstance3D and r._stars_mm.name == "Stars",
		"star pool is ONE MultiMeshInstance3D named Stars")
	_assert(r.get_child_count() == 1 and _count_mesh_instances(r) == 0,
		"renderer subtree: 1 child, 0 MeshInstance3D nodes (got %d children, %d MeshInstance3D)" % [r.get_child_count(), _count_mesh_instances(r)])
	_assert(mm != null and mm.transform_format == MultiMesh.TRANSFORM_3D, "Stars multimesh is TRANSFORM_3D")
	if mm == null:
		await _free_nodes([r])
		return
	_assert(mm.instance_count == 12 and int(r.STAR_POOL) == 12, "pool holds 12 instances (the largest constellation is 10)")
	_assert(r._stars_mesh is QuadMesh and (r._stars_mesh as QuadMesh).size.is_equal_approx(Vector2(1.2, 1.2) * sky_scale),
		"star mesh is a QuadMesh %s at sky scale %.1f" % [str((r._stars_mesh as QuadMesh).size), sky_scale])
	var mat: StandardMaterial3D = r._stars_mesh.material as StandardMaterial3D
	_assert(mat != null and mat.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED, "star material has BILLBOARD_ENABLED")
	_assert(mat != null and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and mat.emission_enabled, "star material is unshaded + emissive")
	_assert(r._stars_mm.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Stars casts no shadow")

	# Lay out the revealed (figure) constellation with the renderer's own
	# `_star_position` law and the revealed scale, the same thing `_arrange`
	# writes once SignService answers the window.
	var count: int = 7
	var sc: float = float(r.STAR_SCALE_REVEALED)
	var basis := Basis().scaled(Vector3(sc, sc, sc))
	var seed_hash := 20261228
	for i in count:
		var p: Vector3 = r._star_position(i, count, seed_hash, true)
		mm.set_instance_transform(i, Transform3D(basis, p))
	mm.visible_instance_count = count
	var tint := Color(0.70, 0.80, 1.0)
	r._stars_mat.albedo_color = tint
	r._stars_mat.emission = tint
	r._stars_mat.emission_energy_multiplier = 1.6
	_assert(mm.visible_instance_count == 7 and mm.instance_count == 12, "revealed layout shows 7 of 12 instances")

	# Night stage: dark navy sky, low ambient, no sun, no ground.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.018, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.03, 0.04, 0.09)
	env.ambient_light_energy = 0.35
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var cam := Camera3D.new()
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)
	await process_frame
	var centre: Vector3 = r.global_position
	print("    constellation centre %s, stars up to 14 m wide, quads %.2f m" % [str(centre), 1.2 * sky_scale * sc])

	# Frame 1: straight-on, 24 m in front of the constellation.
	cam.global_position = centre + Vector3(0.0, 0.0, 24.0)
	cam.look_at(centre, Vector3.UP)
	var img1: Image = await _shoot("stars.png")
	# Frame 2: the camera slides 24 m sideways WITHOUT re-aiming. A billboard
	# quad still turns to face the camera; an un-billboarded quad would be seen
	# at ~45 degrees (0.71x width).
	cam.global_position = centre + Vector3(24.0, 0.0, 24.0)
	var img2: Image = await _shoot("stars-side.png")
	if img1 != null and img2 != null:
		var bright1: int = _count_bright_px(img1)
		var bright2: int = _count_bright_px(img2)
		print("    lit star pixels (r+g+b > 1.5): straight-on %d, side-on %d" % [bright1, bright2])
		_assert(bright1 > 20 and bright2 > 10, "the constellation is drawn in both frames (%d / %d lit pixels)" % [bright1, bright2])
	await _free_nodes([we, cam, r])
	if had_radius:
		ProjectSettings.set_setting("synmergia/world/planet_radius", old_radius)
	else:
		ProjectSettings.set_setting("synmergia/world/planet_radius", 20000.0)


func _count_bright_px(img: Image) -> int:
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c: Color = img.get_pixel(x, y)
			if c.r + c.g + c.b > 1.5:
				n += 1
	return n


## ---------------------------------------------------------------------------
## 3. Actor LOD: base GLB vs _lod1.glb at the record's switch distance


func _stage_actor(short_id: String, rec_path: String) -> void:
	var rec: ModelData = load(rec_path)
	_assert(rec != null and rec.has_lod(), "%s record carries a LOD chain" % short_id)
	if rec == null or not rec.has_lod():
		return
	var d: float = rec.lod_distances[0]
	var lod_path: String = rec.lod_asset_paths[0]
	_assert(lod_path.ends_with("_lod1.glb"), "%s LOD1 path is a _lod1.glb (%s)" % [short_id, lod_path.get_file()])
	var base_scene: PackedScene = load(rec.asset_path)
	var lod_scene: PackedScene = load(lod_path)
	_assert(base_scene != null and lod_scene != null, "%s base GLB and _lod1.glb both load" % short_id)
	if base_scene == null or lod_scene == null:
		return

	var stage: Dictionary = _daylight_stage(true)
	var cam: Camera3D = stage["cam"]
	var base_h := Node3D.new()
	base_h.name = "BaseHolder"
	root.add_child(base_h)
	var lod_h := Node3D.new()
	lod_h.name = "Lod1Holder"
	root.add_child(lod_h)
	var base: Node3D = base_scene.instantiate() as Node3D
	var lod: Node3D = lod_scene.instantiate() as Node3D
	_assert(base != null and lod != null, "%s base and lod1 scenes instantiate as Node3D" % short_id)
	if base == null or lod == null:
		await _free_nodes([stage["env"], stage["sun"], stage["fill"], stage["ground"], cam, base_h, lod_h])
		return
	base_h.add_child(base)
	lod_h.add_child(lod)
	var body_scale: float = maxf(rec.scale, 0.001)
	base.scale = Vector3.ONE * body_scale
	lod.scale = Vector3.ONE * body_scale
	_rest_pose(base, short_id + " base")
	_rest_pose(lod, short_id + " lod1")
	await process_frame
	await process_frame

	var base_tris: int = _subtree_tris(base)
	var lod_tris: int = _subtree_tris(lod)
	_assert(base_tris > lod_tris and lod_tris > 0, "%s tris fall base -> _lod1: %d -> %d (-%.1f%%)" % [
		short_id, base_tris, lod_tris, 100.0 * float(base_tris - lod_tris) / maxf(float(base_tris), 1.0)])
	var box: AABB = _local_aabb(base, base_h)
	var height: float = maxf(box.size.y, 0.5)
	var centre_y: float = box.position.y + box.size.y * 0.5
	print("    %s: switch distance d=%.0f m, base %d tris / lod1 %d tris, body box h=%.2f m centre_y=%.2f m (scale %.2f)" % [
		short_id, d, base_tris, lod_tris, height, centre_y, body_scale])

	var nodes: Array = [stage["env"], stage["sun"], stage["fill"], stage["ground"], cam, base_h, lod_h]
	# --- The real switch distance: base left, lod1 right, camera at eye height.
	base_h.position = Vector3(-0.9, 0.0, -d)
	lod_h.position = Vector3(0.9, 0.0, -d)
	cam.global_position = Vector3(0.0, EYE_HEIGHT, 0.0)
	cam.look_at(Vector3(0.0, centre_y, -d), Vector3.UP)
	for _i in 6:
		await process_frame
	var b_top: Vector2 = cam.unproject_position(Vector3(-0.9, centre_y + height * 0.5, -d))
	var b_bot: Vector2 = cam.unproject_position(Vector3(-0.9, centre_y - height * 0.5, -d))
	var body_px: float = absf(b_bot.y - b_top.y)
	print("    %s switch frame: body ~%d px tall at %.0f m" % [short_id, int(round(body_px)), d])
	var img_switch: Image = await _shoot("actor_%s_switch.png" % short_id)
	if img_switch != null:
		var half_h: int = int(round(body_px * 0.5)) + 6
		var half_w: int = int(round(body_px * 0.45)) + 6
		var pb: Vector2 = cam.unproject_position(Vector3(-0.9, centre_y, -d))
		var pl: Vector2 = cam.unproject_position(Vector3(0.9, centre_y, -d))
		print("    %s A/B strip: base at %s, lod1 at %s, crop half (%d, %d) px x4" % [short_id, str(pb), str(pl), half_w, half_h])
		var cb: Image = _crop_scaled(img_switch, pb, half_w, half_h, 4)
		var cl: Image = _crop_scaled(img_switch, pl, half_w, half_h, 4)
		await _save_strip(cb, cl, "actor_%s_ab.png" % short_id)

	# --- Close-up pair at 6 m (a close-up, NOT the switch distance).
	base_h.position = Vector3(-0.65, 0.0, -6.0)
	lod_h.position = Vector3(0.65, 0.0, -6.0)
	cam.global_position = Vector3(0.0, EYE_HEIGHT, 0.0)
	cam.look_at(Vector3(0.0, centre_y, -6.0), Vector3.UP)
	for _i in 6:
		await process_frame
	await _shoot("actor_%s_close.png" % short_id)
	await _free_nodes(nodes)
