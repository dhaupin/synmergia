## probe_kelp_bed_frames -- rendered receipt for the T0G06T-SYN-BGNAZ kelp bed
## (caustics, ripple refraction, generated weed texture) on the still-water
## sheet. A self-contained stage (no world boot): a weed-textured bed, a few
## kelp ribbons, and the real still_water sheet, shot from above through the
## water. Two frames: off (caustics/refraction/weed mix zeroed) and on.
## Needs a real renderer; --headless draws nothing, so this file is a receipt,
## not a build gate. Pinned in [untriaged].
##
## Run:
##   SYN_KELP_FRAMES_DIR=/tmp/kelp_frames \
##   xvfb-run -a godot --path game --rendering-driver vulkan \
##     --resolution 960x540 --script res://tests/probe_kelp_bed_frames.gd
extends SceneTree

const WATER_SHADER := "res://data/shaders/still_water.gdshader"
const WEED_TEX := "res://data/textures/kelp/weed.png"
const WC := preload("res://core/world/water_clarity.gd")

var _out: String = ""
var _sheet: MeshInstance3D = null


func _init() -> void:
	_out = OS.get_environment("SYN_KELP_FRAMES_DIR")
	if _out == "":
		_out = "/tmp/kelp_frames"
	DirAccess.make_dir_recursive_absolute(_out)
	_run()


func _run() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 1.25
	root3d.add_child(sun)
	var bed := MeshInstance3D.new()
	var bm := PlaneMesh.new()
	bm.size = Vector2(14, 14)
	bed.mesh = bm
	bed.position = Vector3(0, -1.6, 0)
	var bmat := StandardMaterial3D.new()
	# bed left plain so the water shader owns the weed texture + caustics (A/B isolates it)
	bmat.albedo_color = Color(0.30, 0.52, 0.28)
	bmat.uv1_scale = Vector3(4, 4, 1)
	bed.material_override = bmat
	root3d.add_child(bed)
	for i in range(7):
		var k := MeshInstance3D.new()
		var km := BoxMesh.new()
		km.size = Vector3(0.10, 1.3, 0.03)
		k.mesh = km
		k.position = Vector3(-1.8 + float(i) * 0.6, -0.95, 0.0)
		var kmat := StandardMaterial3D.new()
		kmat.albedo_color = Color(0.30, 0.56, 0.22)
		k.material_override = kmat
		root3d.add_child(k)
	_sheet = MeshInstance3D.new()
	_sheet.mesh = _sheet_mesh(14.0, 1.6)
	root3d.add_child(_sheet)
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 0.62, 2.3)
	cam.look_at_from_position(cam.position, Vector3(0.0, -1.0, -0.3), Vector3.UP)
	cam.fov = 55.0
	root3d.add_child(cam)
	cam.current = true
	_go()


func _go() -> void:
	_sheet.material_override = _water_mat(0.0)
	var off: Image = await _grab()
	if off != null:
		off.save_png(_out.path_join("kelp_bed_off.png"))
	_sheet.material_override = _water_mat(1.0)
	var on: Image = await _grab()
	if on != null:
		on.save_png(_out.path_join("kelp_bed_on.png"))
	print("[kelp_frames] wrote %s/kelp_bed_off.png and kelp_bed_on.png" % _out)
	quit(0)


func _grab() -> Image:
	for i in range(4):
		await process_frame
	await RenderingServer.frame_post_draw
	return get_root().get_texture().get_image()


func _sheet_mesh(size: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = size * 0.5
	var corners := [Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)]
	for tri in [[0, 1, 2], [0, 2, 3]]:
		for idx in tri:
			st.set_normal(Vector3.UP)
			st.set_color(WC.TEAL_TINT)
			st.set_uv(Vector2(depth, 0.0))
			st.add_vertex(corners[idx])
	return st.commit()


func _water_mat(effect: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = load(WATER_SHADER) as Shader
	sm.set_shader_parameter("u_min_depth", float(WC.SHEET_MIN_DEPTH))
	sm.set_shader_parameter("u_clear_depth", float(WC.CLEAR_DEPTH))
	sm.set_shader_parameter("u_deep_depth", float(WC.DEEP_DEPTH))
	sm.set_shader_parameter("u_clear_alpha", float(WC.CLEAR_ALPHA))
	sm.set_shader_parameter("u_deep_alpha", float(WC.DEEP_ALPHA))
	sm.set_shader_parameter("u_alpha_power", float(WC.ALPHA_POWER))
	sm.set_shader_parameter("u_teal_tint", WC.TEAL_TINT)
	sm.set_shader_parameter("u_deep_tint", WC.DEEP_TINT)
	sm.set_shader_parameter("u_foam_depth_m", float(WC.FOAM_DEPTH_M))
	sm.set_shader_parameter("u_under_alpha_add", float(WC.UNDER_ALPHA_ADD))
	sm.set_shader_parameter("u_under_deep_mix", float(WC.UNDER_DEEP_MIX))
	sm.set_shader_parameter("u_weed_uv", float(WC.WEED_UV_SCALE))
	sm.set_shader_parameter("u_weed_mix", float(WC.WEED_MIX) * effect)
	sm.set_shader_parameter("u_refract", float(WC.REFRACT) * effect)
	sm.set_shader_parameter("u_caustics", float(WC.CAUSTICS) * effect)
	sm.set_shader_parameter("u_caustic_tint", WC.CAUSTIC_TINT)
	sm.set_shader_parameter("weed_tex", load(WEED_TEX) as Texture2D)
	return sm
