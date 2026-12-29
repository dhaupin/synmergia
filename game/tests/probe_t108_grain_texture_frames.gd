## probe_t108_grain_texture_frames.gd -- T108-SYN-PMQH4: rendered look +
## VRAM receipt for the model/prop grain texture import policy.
##
## The 10 grain tiles (4 village albedo + 4 village normals 256x256, plus the
## stone_grain albedo/normal pair the marker material reads) imported lossless
## as RGBA8 with no mipmaps (10 x 262,144 B = 2.500 MB of VRAM). This round
## tracks their `*.png.import` files with the R4 terrain policy: VRAM
## compressed + mipmaps (DXT1/BC1 for the opaque albedo tiles, RGTC_RG/BC5
## for the `*_n` normals), cutting the same textures to 0.625 MB.
##
## What this probe checks and renders:
##   * data (headless too): all 10 tiles load 256x256 compressed with mipmaps
##     (DXT1 albedo, RGTC_RG normals); the real builder materials
##     (`StarterVillage._STUCCO/_TIMBER/_STONE/_TERRA`, `MarkerMaterial.build`)
##     carry the compressed textures; prints the VRAM estimate beside the
##     lossless RGBA8 baseline;
##   * rendered (Xvfb + Vulkan lavapipe only): five 1 m cubes wearing the REAL
##     grain materials -- plaster, wood, stone, roof and the marker stone
##     grain -- from a player eye at 4.2 m, plus 4x nearest crops of the
##     plaster and marker faces so BC1/BC5 blocking and seams can be judged
##     by eye;
##   * renderer counters: RenderingServer RENDERING_INFO_TEXTURE_MEM_USED and
##     Performance.RENDER_VIDEO_MEM_USED after the grain materials are live.
##
## Needs a real renderer for the PNGs; `--headless` draws nothing, so this
## file is a pixel/VRAM receipt, not a build gate.
##
## Run (staged root at /tmp/glstage/root, see /tmp/glstage/ns_run.sh):
##   SYN_LOOK_FRAMES_DIR=<abs dir> godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_t108_grain_texture_frames.gd
## Output names are prefixed T108-SYN-PMQH4-. Pinned in [untriaged] in
## scripts/testsets.conf (needs a GL stack).
extends SceneTree

const WIDTH := 1280
const HEIGHT := 720
const FOV := 70.0
const PREFIX := "T108-SYN-PMQH4-"
const VILLAGE_DIR := "res://data/textures/village/"
const TOP_DIR := "res://data/textures/"
const TILES: Array = [
	["plaster", 0], ["plaster_n", 1], ["roof", 0], ["roof_n", 1],
	["stone", 0], ["stone_n", 1], ["wood", 0], ["wood_n", 1],
	["stone_grain", 0], ["stone_grain_n", 1],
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


func _fmt_bpp(fmt: int) -> float:
	if fmt == Image.FORMAT_DXT1 or fmt == Image.FORMAT_ETC2_RGB8:
		return 0.5
	if fmt == Image.FORMAT_DXT3 or fmt == Image.FORMAT_DXT5 or fmt == Image.FORMAT_RGTC_RG or fmt == Image.FORMAT_RGTC_R:
		return 1.0
	if fmt == Image.FORMAT_RGBA8:
		return 4.0
	if fmt == Image.FORMAT_RGB8:
		return 3.0
	return 0.0


func _fmt_name(fmt: int) -> String:
	if fmt == Image.FORMAT_DXT5:
		return "DXT5 (BC3)"
	if fmt == Image.FORMAT_DXT1:
		return "DXT1 (BC1)"
	if fmt == Image.FORMAT_RGTC_RG:
		return "RGTC_RG (BC5)"
	if fmt == Image.FORMAT_RGBA8:
		return "RGBA8"
	return "fmt_%d" % fmt


func _tex_bytes(tex) -> Dictionary:
	if tex == null:
		return {"bytes": 0, "label": "null"}
	var img: Image = (tex as Texture2D).get_image()
	if img == null:
		return {"bytes": 0, "label": "no image"}
	var w: int = img.get_width()
	var h: int = img.get_height()
	var fmt: int = img.get_format()
	var mips: bool = img.has_mipmaps()
	var total: float = float(w) * float(h) * _fmt_bpp(fmt) * (4.0 / 3.0 if mips else 1.0)
	return {"bytes": int(total), "label": "%s %dx%d mips=%s" % [_fmt_name(fmt), w, h, str(mips)]}


func _run() -> void:
	var headless: bool = DisplayServer.get_name() == "headless"
	print("-- grain tile import + real builder materials (data)")
	_check_data()
	if headless:
		print("T108GrainTextureFrames: headless display draws nothing; run under Xvfb + lavapipe (see header)")
		print("T108GrainTextureFrames: %d passed, %d failed" % [_pass, _fail])
		quit(0 if _fail == 0 else 1)
		return
	_out_dir = OS.get_environment("SYN_LOOK_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/look_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	print("-- rendered grain frames (real village + marker materials)")
	await _stage_and_shoot()
	print("T108GrainTextureFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _tile_path(name: String) -> String:
	if name.begins_with("stone_grain"):
		return TOP_DIR + name + ".png"
	return VILLAGE_DIR + name + ".png"


func _check_data() -> void:
	var total: int = 0
	var bad: Array = []
	for entry in TILES:
		var name: String = str(entry[0])
		var want_fmt: int = Image.FORMAT_RGTC_RG if int(entry[1]) == 1 else Image.FORMAT_DXT1
		var t: Texture2D = load(_tile_path(name))
		if t == null:
			bad.append(name + " null")
			continue
		var img: Image = t.get_image()
		if img == null or img.get_format() != want_fmt or not img.has_mipmaps() or img.get_width() != 256:
			bad.append("%s fmt=%d mips=%s" % [name, img.get_format() if img != null else -1, str(img.has_mipmaps()) if img != null else "?"])
			continue
		var b: Dictionary = _tex_bytes(t)
		total += int(b["bytes"])
		print("    %-14s %s -> %.1f KB" % [name, str(b["label"]), float(int(b["bytes"])) / 1024.0])
	_assert(bad.is_empty(), "all 10 grain tiles load 256x256 compressed with mipmaps (DXT1 albedo, RGTC_RG normals): bad=%s" % str(bad))
	print("    grain texture VRAM estimate: %.3f MB (lossless RGBA8 baseline: 10 x 256x256x4 = 2.500 MB)" % (float(total) / 1048576.0))
	_assert(total > 0 and total < 700000, "grain tile VRAM under 0.7 MB (measured %.3f MB)" % (float(total) / 1048576.0))
	var sv: GDScript = load("res://entities/starter_village.gd")
	var mm: GDScript = load("res://core/world/marker_material.gd")
	var mats: Dictionary = {
		"plaster": sv._STUCCO, "wood": sv._TIMBER, "stone": sv._STONE, "roof": sv._TERRA,
		"marker": mm.build(Color(0.62, 0.60, 0.56), 0.9),
	}
	var bad_mat: Array = []
	for key in mats:
		var m: StandardMaterial3D = mats[key]
		var a: Image = m.albedo_texture.get_image() if m != null and m.albedo_texture != null else null
		var n: Image = m.normal_texture.get_image() if m != null and m.normal_texture != null else null
		if a == null or n == null or a.get_format() != Image.FORMAT_DXT1 or not a.has_mipmaps() \
				or n.get_format() != Image.FORMAT_RGTC_RG or not n.has_mipmaps():
			bad_mat.append(str(key))
	_assert(bad_mat.is_empty(), "real village + marker materials bind DXT1 albedo + RGTC_RG normals with mipmaps: bad=%s" % str(bad_mat))


func _stage() -> Dictionary:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.42, 0.56, 0.72)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.66, 0.76)
	env.ambient_light_energy = 0.55
	var sun := DirectionalLight3D.new()
	sun.light_cull_mask = 0xFFFFF
	sun.rotation_degrees = Vector3(-48.0, 20.0, 0.0)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	var fill := DirectionalLight3D.new()
	fill.light_cull_mask = 0xFFFFF
	fill.rotation_degrees = Vector3(-20.0, -35.0, 0.0)
	fill.light_energy = 0.45
	fill.shadow_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	root.add_child(sun)
	root.add_child(fill)
	var gm := PlaneMesh.new()
	gm.size = Vector2(80.0, 80.0)
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.27, 0.36, 0.20)
	gmat.roughness = 1.0
	gm.material = gmat
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = gm
	root.add_child(ground)
	var cam := Camera3D.new()
	cam.name = "T108GrainCamera"
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)
	return {"env": we, "sun": sun, "fill": fill, "ground": ground, "cam": cam}


func _shoot(file: String) -> Image:
	for _i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = img.save_png(path)
	_assert(err == OK and not img.is_empty(), "saved %s (%dx%d)" % [path.get_file(), img.get_width(), img.get_height()])
	return img


func _crop_scaled(img: Image, center: Vector2, half_w: int, half_h: int, scale: int, file: String, label: String) -> void:
	var w := int(img.get_width())
	var h := int(img.get_height())
	var cx := clampi(int(round(center.x)), 0, w - 1)
	var cy := clampi(int(round(center.y)), 0, h - 1)
	var x0 := clampi(cx - half_w, 0, w - 1)
	var y0 := clampi(cy - half_h, 0, h - 1)
	var x1 := clampi(cx + half_w, 0, w)
	var y1 := clampi(cy + half_h, 0, h)
	var region: Image = img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
	_assert(region != null and not region.is_empty(), "%s crop of %s" % [label, file])
	if region == null or region.is_empty():
		return
	region.resize(region.get_width() * scale, region.get_height() * scale, Image.INTERPOLATE_NEAREST)
	var path: String = _out_dir.path_join(PREFIX + file)
	var err: int = region.save_png(path)
	_assert(err == OK, "saved %s (%dx%d, %dx nearest)" % [path.get_file(), region.get_width(), region.get_height(), scale])


func _add_cube(parent: Node3D, x: float, mat: Material, label: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Cube_" + label
	var bm := BoxMesh.new()
	bm.size = Vector3(1.0, 1.0, 1.0)
	bm.material = mat
	mi.mesh = bm
	mi.position = Vector3(x, 0.5, 0.0)
	parent.add_child(mi)


func _stage_and_shoot() -> void:
	var stage: Dictionary = _stage()
	var cam: Camera3D = stage["cam"]
	var sv: GDScript = load("res://entities/starter_village.gd")
	var mm: GDScript = load("res://core/world/marker_material.gd")
	var holder := Node3D.new()
	holder.name = "GrainProbeCubes"
	root.add_child(holder)
	_add_cube(holder, -2.2, sv._STUCCO, "plaster")
	_add_cube(holder, -1.1, sv._TIMBER, "wood")
	_add_cube(holder, 0.0, sv._STONE, "stone")
	_add_cube(holder, 1.1, sv._TERRA, "roof")
	_add_cube(holder, 2.2, mm.build(Color(0.62, 0.60, 0.56), 0.9), "marker")
	cam.global_position = Vector3(0.0, 1.10, 4.2)
	cam.look_at(Vector3(0.0, 0.48, 0.0), Vector3.UP)
	var img: Image = await _shoot("grain.png")
	if img != null:
		# The vertical FOV is 70 deg at 16:9, so the five 1 m cubes span x ~265..1015
		# px with their faces centred near y 375: crop the plaster (first) and
		# marker (last) faces square-on.
		_crop_scaled(img, Vector2(float(WIDTH) * 0.266, float(HEIGHT) * 0.52), 55, 48, 4, "grain-plaster-crop.png", "plaster 4x")
		_crop_scaled(img, Vector2(float(WIDTH) * 0.734, float(HEIGHT) * 0.52), 55, 48, 4, "grain-marker-crop.png", "marker 4x")
	var tex_used: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
	var vid_used: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	print("    renderer: RENDERING_INFO_TEXTURE_MEM_USED=%d B (%.2f MB)  RENDER_VIDEO_MEM_USED=%.2f MB" % [
		tex_used, float(tex_used) / 1048576.0, vid_used / 1048576.0])
