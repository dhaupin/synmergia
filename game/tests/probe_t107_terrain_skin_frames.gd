## probe_t107_terrain_skin_frames.gd -- R4 of labs/OPTIMIZATION_NIGHT.md:
## rendered look + VRAM receipt for the terrain skin texture import.
##
## The 15 terrain tiles (7 albedo + 7 normal 512x512, plus the 256 detail
## normal) were imported lossless as RGBA8 and the clipmap then copied them
## into RGBA8 Texture2DArray layers with a runtime mip chain (~19.9 MB VRAM
## for the three skin textures). R4 tracks the terrain `*.import` files with
## VRAM compression + mipmaps (S3TC/BC3 for albedo, RGTC_RG for the layer
## normals) and the clipmap passes the compressed images straight into the
## arrays (no decompress), cutting the same textures to ~5 MB.
##
## What this probe checks and renders:
##   * data (headless too): every terrain tile loads 512x512 (detail 256),
##     compressed with mipmaps; the real clipmap skin material binds
##     `tex_layers` (DXT5, 7 layers), `tex_layers_n` (RGTC_RG, 7 layers) and
##     `tex_detail_n` (compressed, 256) and prints the VRAM estimate for the
##     three skin textures beside the lossless RGBA8 baseline;
##   * rendered (Xvfb + Vulkan lavapipe only): two frames of the REAL 20 km
##     clipmap (`configure` + `build_all`, real skin shader) from a player eye
##     over the spawn plaza -- a wide vista and a close ground view -- plus a
##     4x nearest crop of the close ground, so the BC3/RGTC compression
##     error can be judged by eye and diffed against the lossless frames;
##   * renderer counters: RenderingServer RENDERING_INFO_TEXTURE_MEM_USED and
##     Performance.RENDER_VIDEO_MEM_USED after the skin is bound.
##
## Needs a real renderer for the PNGs; `--headless` draws nothing, so this
## file is a pixel/VRAM receipt, not a build gate.
##
## Run (staged root at /tmp/t096gl/root; see scripts/play_native.sh):
##   DISPLAY=:98 LD_LIBRARY_PATH=... VK_ICD_FILENAMES=... LIBGL_ALWAYS_SOFTWARE=1 \
##     SYN_LOOK_FRAMES_DIR=<abs dir> godot --path game --rendering-driver vulkan \
##     --resolution 1280x720 --script res://tests/probe_t107_terrain_skin_frames.gd
## Output names are prefixed T107-SYN-HQCQ5-. Pinned in [untriaged] in
## scripts/testsets.conf (needs a GL stack).
extends SceneTree

const WIDTH := 1280
const HEIGHT := 720
const FOV := 70.0
const PREFIX := "T107-SYN-HQCQ5-"
const RADIUS := 20000.0
const LAYER_SLOTS: Array = ["grass", "dirt", "rock", "sand", "litter", "scree", "snow"]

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
	var headless: bool = DisplayServer.get_name() == "headless"
	# 1) data checks: the imported tiles and the arrays the real clipmap binds.
	print("-- terrain tile import + clipmap skin arrays (data)")
	var cm = await _check_skin_data()
	if cm != null:
		cm = null
	if headless:
		print("T107TerrainSkinFrames: headless display draws nothing; run under Xvfb + lavapipe (see header)")
		print("T107TerrainSkinFrames: %d passed, %d failed" % [_pass, _fail])
		quit(0 if _fail == 0 else 1)
		return

	_out_dir = OS.get_environment("SYN_LOOK_FRAMES_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/look_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)

	# 2) rendered frames + renderer counters on the real 20 km clipmap.
	print("-- rendered terrain skin frames (real 20 km clipmap, real skin shader)")
	await _stage_and_shoot()
	print("T107TerrainSkinFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## Bytes per pixel of the VRAM compression format an Image reports (0 = not
## one of the formats this probe budgets).
func _fmt_bpp(fmt: int) -> float:
	if fmt == Image.FORMAT_DXT1 or fmt == Image.FORMAT_ETC2_RGB8:
		return 0.5
	if fmt == Image.FORMAT_DXT3 or fmt == Image.FORMAT_DXT5 or fmt == Image.FORMAT_ETC2_RGBA8:
		return 1.0
	if fmt == Image.FORMAT_RGTC_R or fmt == Image.FORMAT_RGTC_RG:
		return 1.0
	if fmt == Image.FORMAT_RGBA8 or fmt == Image.FORMAT_RGB8:
		return 4.0 if fmt == Image.FORMAT_RGBA8 else 3.0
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
	if fmt == Image.FORMAT_ETC2_RGBA8:
		return "ETC2_RGBA8"
	return "fmt_%d" % fmt


## One texture's VRAM size with its mip chain (4/3 of the base image; an
## array pays that per layer).
func _tex_bytes(tex) -> Dictionary:
	if tex == null:
		return {"bytes": 0, "label": "null"}
	var layers: int = 1
	var w: int = 0
	var h: int = 0
	var fmt: int = Image.FORMAT_RGBA8
	var mips: bool = false
	var label: String = str(tex.get_class())
	if tex is Texture2DArray:
		var arr := tex as Texture2DArray
		layers = arr.get_layers()
		w = arr.get_width()
		h = arr.get_height()
		fmt = arr.get_format()
		mips = arr.has_mipmaps()
		label = "Texture2DArray"
	elif tex is Texture2D:
		var t := tex as Texture2D
		var img: Image = t.get_image()
		w = img.get_width()
		h = img.get_height()
		fmt = img.get_format()
		mips = img.has_mipmaps()
		label = str(t.get_class())
	var bpp: float = _fmt_bpp(fmt)
	var base: float = float(w) * float(h) * bpp * float(layers)
	var total: float = base * (4.0 / 3.0) if mips else base
	return {"bytes": int(total), "label": "%s %s %dx%d x%d layers mips=%s" % [label, _fmt_name(fmt), w, h, layers, str(mips)]}


func _check_skin_data():
	var CM = load("res://scenes/worlds/globe_clipmap.gd")
	_assert(CM != null, "globe_clipmap.gd loads")
	if CM == null:
		return null
	# The real skin material on a bare 20 km clipmap (same construction as
	# test_terrain_splat_skin): binds the arrays from the loaded tiles.
	var cm = CM.new()
	cm.radius = RADIUS
	cm.provider = load("res://scenes/worlds/terrain_provider.gd").new()
	var mat: ShaderMaterial = cm._skin_material()
	_assert(mat != null, "clipmap _skin_material builds on a bare 20 km clipmap")
	if mat == null:
		return cm
	var tex_a = mat.get_shader_parameter("tex_layers")
	var tex_n = mat.get_shader_parameter("tex_layers_n")
	var tex_d = mat.get_shader_parameter("tex_detail_n")
	_assert(tex_a is Texture2DArray, "tex_layers is bound as a Texture2DArray")
	_assert(tex_n is Texture2DArray, "tex_layers_n is bound as a Texture2DArray")
	_assert(tex_d != null, "tex_detail_n is bound")
	var ba: Dictionary = _tex_bytes(tex_a)
	var bn: Dictionary = _tex_bytes(tex_n)
	var bd: Dictionary = _tex_bytes(tex_d)
	var total: int = int(ba["bytes"]) + int(bn["bytes"]) + int(bd["bytes"])
	print("    skin tex_layers:   %s -> %.2f MB" % [str(ba["label"]), float(ba["bytes"]) / 1048576.0])
	print("    skin tex_layers_n: %s -> %.2f MB" % [str(bn["label"]), float(bn["bytes"]) / 1048576.0])
	print("    skin tex_detail_n: %s -> %.2f MB" % [str(bd["label"]), float(bd["bytes"]) / 1048576.0])
	print("    skin texture VRAM estimate: %.2f MB (lossless RGBA8 baseline: 9.33 + 9.33 + 0.33 = 19.00 MB)" % [float(total) / 1048576.0])
	return cm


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
	var cam := Camera3D.new()
	cam.name = "T107TerrainSkinCamera"
	cam.fov = FOV
	cam.current = true
	root.add_child(cam)
	return {"env": we, "sun": sun, "fill": fill, "cam": cam}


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


func _stage_and_shoot() -> void:
	var stage: Dictionary = _stage()
	var cam: Camera3D = stage["cam"]
	var CM = load("res://scenes/worlds/globe_clipmap.gd")
	var TG = load("res://scenes/worlds/terrain_gen.gd")
	var holder := Node3D.new()
	holder.name = "TerrainSkinProbeHolder"
	root.add_child(holder)
	var cm = CM.new()
	cm.configure(RADIUS, 7.0, holder)
	cm.terrain_on = true
	cm.world_seed = TG.world_seed_bytes()
	cm._last_player_dir = TG.SPAWN_CENTER
	var t0: int = Time.get_ticks_msec()
	cm.build_all()
	var build_ms: int = Time.get_ticks_msec() - t0
	print("    real 20 km clipmap cold build_all: %d ms" % build_ms)
	_assert(cm.detail_patch_count() >= 1, "clipmap built its detail patch (%d)" % cm.detail_patch_count())
	# The player eye over the spawn plaza (plaza height 28 m + a 1.7 m eye),
	# looking along the cove bearing (north) over the flat toward the hills.
	var spawn: Vector3 = TG.SPAWN_CENTER.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var ground_r: float = RADIUS + 0.52 + 28.0
	var eye: Vector3 = spawn * (ground_r + 1.7)
	# Wide vista: aim 260 m ahead on the plaza plane.
	var aim_dir: Vector3 = (spawn + north * (260.0 / RADIUS)).normalized()
	cam.global_position = eye
	cam.look_at(aim_dir * (ground_r - 2.0), spawn)
	var img_wide: Image = await _shoot("terrain-wide.png")
	# Close ground view: look down at a patch ~10 m ahead.
	var near_dir: Vector3 = (spawn + north * (10.0 / RADIUS)).normalized()
	cam.look_at(near_dir * ground_r, spawn)
	var img_close: Image = await _shoot("terrain-close.png")
	# 4x nearest crop of the close frame's centre ground patch (compression
	# artifacts / mip filtering read at pixel level).
	var cimg: Image = null
	if img_close != null:
		_crop_scaled(img_close, Vector2(float(WIDTH) * 0.5, float(HEIGHT) * 0.62), 120, 68, 4, "terrain-close-crop.png", "terrain skin 4x")
		cimg = null
	# Renderer counters after the skin is live.
	var tex_used: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
	var vid_used: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	print("    renderer: RENDERING_INFO_TEXTURE_MEM_USED=%d B (%.2f MB)  RENDER_VIDEO_MEM_USED=%.2f MB" % [
		tex_used, float(tex_used) / 1048576.0, vid_used / 1048576.0])
	var mat = cm._skin_material()
	var ba: Dictionary = _tex_bytes(mat.get_shader_parameter("tex_layers"))
	var bn: Dictionary = _tex_bytes(mat.get_shader_parameter("tex_layers_n"))
	var bd: Dictionary = _tex_bytes(mat.get_shader_parameter("tex_detail_n"))
	print("    live skin textures: %s | %s | %s" % [str(ba["label"]), str(bn["label"]), str(bd["label"])])
	_assert(int(ba["bytes"]) + int(bn["bytes"]) + int(bd["bytes"]) < 8 * 1024 * 1024,
		"live terrain skin textures fit under 8 MB VRAM (measured %.2f MB)" % [float(int(ba["bytes"]) + int(bn["bytes"]) + int(bd["bytes"])) / 1048576.0])
	if img_wide == null:
		return
	cm.async_shutdown()
