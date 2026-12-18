## test_sea_water -- the sea shader contract (labs/prd-terrain-aaa.md 3.7).
##
## Holds:
##   1 the shader parses and exposes the uniform set the clipmap lane binds
##     (shallow_color, deep_color, sky_color, foam_color, sun_color, sun_dir,
##     u_alpha, u_local_sheet, u_wave_scale, u_foam_width, u_foam_pulse,
##     u_wave_detail);
##   2 the WebGL2 gate: no depth/screen texture, no bound texture, one pass;
##   3 WaterKit.build_sea_shell with the shader flag returns a MeshInstance3D
##     whose surface material is a ShaderMaterial with the volume colours
##     bound and u_local_sheet == 0 (the shell is deep everywhere);
##   4 the fallback path (no shader flag) keeps the StandardMaterial look;
##   5 a local-sheet material (u_local_sheet == 1) and a sun_dir override
##     bind through sea_shader_material;
##   6 THE LIVE SEA SUN: WaterKit.push_sea_sun updates the shell AND a local
##     sheet when the sun moved, does nothing when it did not (cache), the
##     clipmap writes its existing sheet material in place (no material copy),
##     and globe_world wires the push into _process before the env
##     early-return.
extends SceneTree

const SHADER_PATH := "res://data/shaders/sea_water.gdshader"
const VOLUME_PATH := "res://data/oceans/ocean_sundered_sea.tres"
const WaterKitRef = preload("res://core/world/water_kit.gd")

const WANT_UNIFORMS: Array = ["shallow_color", "deep_color", "sky_color", "foam_color",
	"sun_color", "sun_dir", "u_alpha", "u_local_sheet", "u_wave_scale", "u_foam_width",
	"u_foam_pulse", "u_wave_detail"]

var _checks: int = 0
var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	# 1. The shader source and its uniform set.
	_check("shader file exists", ResourceLoader.exists(SHADER_PATH))
	var src: String = FileAccess.get_file_as_string(SHADER_PATH)
	var sh := Shader.new()
	sh.code = src
	var names: Array = []
	for u in sh.get_shader_uniform_list():
		names.append(str(u["name"]))
	for n in WANT_UNIFORMS:
		_check("shader exposes uniform '%s'" % n, names.has(n))
	_check("shader is spatial and transparent (blend_mix)", src.contains("shader_type spatial") and src.contains("blend_mix"))
	_check("shader reads TIME for its ripples", src.contains("TIME"))
	_check("shader mixes shallow -> deep -> sky and adds foam and sun",
		src.contains("shallow_color") and src.contains("deep_color") and src.contains("sky_color")
		and src.contains("foam_color") and src.contains("sun_color") and src.contains("sun_dir"))
	_check("shader has a local-sheet swell branch bounded to centimetres",
		src.contains("u_local_sheet > 0.5") and src.contains("0.018"))
	_check("shader animates a swash foam pulse and near-field detail wave",
		src.contains("u_foam_pulse") and src.contains("u_wave_detail")
		and src.contains("float reach =") and src.contains("float dfade ="))
	_check("shader adds a shallow shimmer and sharp glint sparkle",
		src.contains("shimmer") and src.contains("spec2"))

	# 2. WebGL2 / Compatibility gate: no depth texture, no screen texture,
	# no bound sampler, no extra pass.
	_check("no depth texture (WebGL2 safe)", not src.contains("depth_texture"))
	_check("no screen texture (WebGL2 safe)", not src.contains("screen_texture"))
	_check("no bound sampler at all", not src.contains("sampler2D") and not src.contains("samplerCube"))
	_check("single pass (no next_pass / light() custom pass)", not src.contains("void light("))
	_check("no per-pixel loops (cheap WebGL2 path)",
		not src.contains("for (") and not src.contains("for(") and not src.contains("while ("))

	# 3. The shell in the shader path.
	var volume = load(VOLUME_PATH)
	_check("sea volume declaration loads", volume != null)
	var wk = WaterKitRef.new()
	var parent := Node3D.new()
	root.add_child(parent)
	var shell: MeshInstance3D = wk.build_sea_shell(parent, 20005.0, volume,
		{"name": "TestSea", "shader": true, "radial_segments": 16, "rings": 8})
	_check("shader shell builds", shell != null and shell.mesh is SphereMesh)
	var mat: Material = shell.mesh.surface_get_material(0) if shell != null else null
	_check("shell material is a ShaderMaterial", mat is ShaderMaterial)
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		_check("shell uses the sea_water shader", sm.shader == sh or (sm.shader != null and sm.shader.resource_path == SHADER_PATH))
		_check("shell u_local_sheet == 0 (deep everywhere)", is_equal_approx(float(sm.get_shader_parameter("u_local_sheet")), 0.0))
		var col: Color = volume.surface_color
		_check("shell u_alpha comes from the volume alpha", absf(float(sm.get_shader_parameter("u_alpha")) - clampf(col.a, 0.0, 1.0)) < 0.001)
		_check("shell deep_color is bound (a Color)", sm.get_shader_parameter("deep_color") is Color)
		_check("shell shallow_color is bound (a Color)", sm.get_shader_parameter("shallow_color") is Color)
		_check("shell sky/foam/sun colours are bound", sm.get_shader_parameter("sky_color") is Color
			and sm.get_shader_parameter("foam_color") is Color and sm.get_shader_parameter("sun_color") is Color)
		var sd = sm.get_shader_parameter("sun_dir")
		_check("shell sun_dir is a unit vector", sd is Vector3 and absf((sd as Vector3).length() - 1.0) < 0.001)
		_check("shallow is lighter than deep",
			(sm.get_shader_parameter("shallow_color") as Color).get_luminance() > (sm.get_shader_parameter("deep_color") as Color).get_luminance())
		_check("shell binds u_foam_pulse and u_wave_detail defaults",
			absf(float(sm.get_shader_parameter("u_foam_pulse")) - 0.35) < 0.001
			and absf(float(sm.get_shader_parameter("u_wave_detail")) - 0.6) < 0.001)

	# 4. The fallback path keeps the StandardMaterial look.
	var plain: MeshInstance3D = wk.build_sea_shell(parent, 20005.0, volume,
		{"name": "PlainSea", "radial_segments": 16, "rings": 8})
	var pmat: Material = plain.mesh.surface_get_material(0) if plain != null else null
	_check("fallback shell material is StandardMaterial3D", pmat is StandardMaterial3D)
	if pmat is StandardMaterial3D:
		var pstd := pmat as StandardMaterial3D
		_check("fallback keeps the volume albedo", pstd.albedo_color.is_equal_approx(volume.surface_color))
		_check("fallback turns on alpha transparency for an alpha look", volume.surface_color.a >= 1.0 or pstd.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA)

	# 5. The local-sheet material (what the clipmap binds) and the sun override.
	var sheet: ShaderMaterial = WaterKitRef.sea_shader_material({"u_local_sheet": 1.0,
		"sun_dir": Vector3(0, 2, 0), "u_foam_pulse": 0.8, "u_wave_detail": 1.2})
	_check("sea_shader_material builds a local-sheet material", sheet != null and sheet.shader != null)
	if sheet != null:
		_check("local sheet sets u_local_sheet == 1", is_equal_approx(float(sheet.get_shader_parameter("u_local_sheet")), 1.0))
		var ssd = sheet.get_shader_parameter("sun_dir")
		_check("sun_dir override is normalized", ssd is Vector3 and (ssd as Vector3).is_equal_approx(Vector3(0, 1, 0)))
		_check("local sheet takes u_foam_pulse and u_wave_detail overrides",
			absf(float(sheet.get_shader_parameter("u_foam_pulse")) - 0.8) < 0.001
			and absf(float(sheet.get_shader_parameter("u_wave_detail")) - 1.2) < 0.001)
	var clamped: ShaderMaterial = WaterKitRef.sea_shader_material({"u_foam_pulse": 9.0, "u_wave_detail": -2.0})
	if clamped != null:
		_check("u_foam_pulse and u_wave_detail clamp to their hint ranges",
			absf(float(clamped.get_shader_parameter("u_foam_pulse")) - 1.0) < 0.001
			and absf(float(clamped.get_shader_parameter("u_wave_detail")) - 0.0) < 0.001)

	# 6. THE LIVE SEA SUN: the glint follows the day clock.
	var shell_mat: ShaderMaterial = mat as ShaderMaterial if mat is ShaderMaterial else null
	var sheet_mat: ShaderMaterial = WaterKitRef.sea_shader_material({
		"u_local_sheet": 1.0, "albedo": volume.surface_color, "sun_dir": Vector3(0, 1, 0)})
	_check("live-sun test materials exist (shell + local sheet)", shell_mat != null and sheet_mat != null)
	if shell_mat != null and sheet_mat != null:
		var dir_a: Vector3 = Vector3(0.25, 0.9, -0.35).normalized()
		var dir_b: Vector3 = Vector3(-0.6, 0.55, 0.58).normalized()
		var applied: Vector3 = WaterKitRef.push_sea_sun([shell_mat, sheet_mat], dir_a, Vector3.ZERO)
		_check("push_sea_sun applies a first sun direction", applied.is_equal_approx(dir_a))
		var sh_a = shell_mat.get_shader_parameter("sun_dir")
		var she_a = sheet_mat.get_shader_parameter("sun_dir")
		_check("the shell material sees the new sun_dir", sh_a is Vector3 and (sh_a as Vector3).is_equal_approx(dir_a))
		_check("the local sea sheet sees the new sun_dir", she_a is Vector3 and (she_a as Vector3).is_equal_approx(dir_a))
		# Same direction: the cache refuses the push (the materials keep dir_a).
		sheet_mat.set_shader_parameter("sun_dir", Vector3(0, 1, 0))
		var unchanged: Vector3 = WaterKitRef.push_sea_sun([shell_mat, sheet_mat], dir_a, dir_a)
		_check("push_sea_sun skips an unchanged sun (no push)", unchanged == Vector3.ZERO)
		var she_kept = sheet_mat.get_shader_parameter("sun_dir")
		_check("an unchanged push leaves the sheet untouched", she_kept is Vector3 and (she_kept as Vector3).is_equal_approx(Vector3(0, 1, 0)))
		# A sub-epsilon wobble is also a no-op.
		var tiny: Vector3 = (dir_a + Vector3(0.0001, 0.0, 0.0)).normalized()
		_check("push_sea_sun skips a sub-epsilon wobble", WaterKitRef.push_sea_sun([shell_mat, sheet_mat], tiny, dir_a) == Vector3.ZERO)
		# A real move updates both materials.
		var moved: Vector3 = WaterKitRef.push_sea_sun([shell_mat, sheet_mat], dir_b, dir_a)
		_check("push_sea_sun applies a moved sun", moved.is_equal_approx(dir_b))
		var sh_b = shell_mat.get_shader_parameter("sun_dir")
		var she_b = sheet_mat.get_shader_parameter("sun_dir")
		_check("the moved sun reaches the shell and the local sheet",
			sh_b is Vector3 and (sh_b as Vector3).is_equal_approx(dir_b)
			and she_b is Vector3 and (she_b as Vector3).is_equal_approx(dir_b))
		_check("push_sea_sun refuses a zero sun direction",
			WaterKitRef.push_sea_sun([shell_mat, sheet_mat], Vector3.ZERO, dir_b) == Vector3.ZERO)
		# The in-place seam: the clipmap writes the sun into its existing sheet
		# material. No fresh material is built on a sun change.
		var clip_script = load("res://scenes/worlds/globe_clipmap.gd")
		var clip = clip_script.new() if clip_script != null else null
		_check("globe_clipmap script loads for the in-place sheet test", clip != null)
		if clip != null:
			sheet_mat.set_shader_parameter("sun_dir", Vector3(0, 1, 0))
			var sheet_id: int = sheet_mat.get_instance_id()
			clip.set("_sea_sheet_mat", sheet_mat)
			var pushed: bool = clip.push_sea_sun(dir_b)
			_check("clipmap.push_sea_sun writes sun_dir into the existing sheet", pushed)
			var sheet_now = sheet_mat.get_shader_parameter("sun_dir")
			_check("the sheet keeps the same material object (no fresh copy)",
				sheet_mat.get_instance_id() == sheet_id and sheet_now is Vector3 and (sheet_now as Vector3).is_equal_approx(dir_b))
			_check("clipmap.push_sea_sun refuses a zero direction", not clip.push_sea_sun(Vector3.ZERO))

	# 6b. The world wiring: _process pushes the live sun before its _env
	# early-return, and the push updates the shell and existing sheets in place.
	var gw_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	_check("globe_world defines _push_sea_sun", gw_src.contains("func _push_sea_sun"))
	var p_idx: int = gw_src.find("func _process(")
	var p_end: int = gw_src.find("\nfunc ", p_idx + 1)
	var p_body: String = gw_src.substr(p_idx, (p_end - p_idx) if p_end > p_idx else -1)
	var call_idx: int = p_body.find("_push_sea_sun()")
	var env_idx: int = p_body.find("if _env == null")
	_check("_process calls _push_sea_sun before the _env early-return", call_idx >= 0 and (env_idx < 0 or call_idx < env_idx))
	var cs_idx: int = gw_src.find("func _push_sea_sun(")
	var cs_end: int = gw_src.find("\nfunc ", cs_idx + 1)
	var cs_body: String = gw_src.substr(cs_idx, (cs_end - cs_idx) if cs_end > cs_idx else -1)
	_check("_push_sea_sun updates the shell and existing clipmap sheet in place (no copy)",
		cs_body.contains("WaterKit.push_sea_sun") and cs_body.contains("clipmap.push_sea_sun(applied)")
		and not cs_body.contains("copy_sea_material") and not cs_body.contains("set_sea_look("))
	var clip_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_clipmap.gd")
	_check("globe_clipmap defines push_sea_sun and writes the existing sheet material",
		clip_src.contains("func push_sea_sun") and clip_src.contains("WaterKit.set_sea_sun(_sea_sheet_mat"))
	_check("globe_clipmap copies the new wave/foam uniforms into the local sheet",
		clip_src.contains("u_foam_pulse") and clip_src.contains("u_wave_detail"))
	var wk_src: String = FileAccess.get_file_as_string("res://core/world/water_kit.gd")
	_check("WaterKit has no material-copy helper (one in-place push law)", not wk_src.contains("copy_sea_material"))

	print("SEA WATER: %d checks, %d failed" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
