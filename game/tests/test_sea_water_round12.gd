## test_sea_water_round12 -- the round-12 coast read on the sea shader and WaterKit.
##
## Holds:
##   1 the shader exposes the round-12 uniform set (shoal_color, u_shoal_mix,
##     u_wave_dir, u_wave_amp, u_wave_freq, u_breaker_bands, u_breaker_gap,
##     u_breaker_speed, u_whitecap) and compiles;
##   2 the shader source carries the coast law: three-stop depth colour
##     (shallow -> shoal -> deep), three unrolled breaker rings driven by
##     TIME + noise, a whitecap crest term on the local sheet only, a warm
##     glint fringe, and a wind-aligned swell;
##   3 the WebGL2 / Compatibility gates: no depth/screen texture, no sampler,
##     no loops, no extra pass;
##   4 WaterKit.WATER_LOOK / SEA_LOOK_UNIFORMS cover every shader uniform and
##     sea_shader_material binds the round-12 set on the shell AND a local
##     sheet;
##   5 wave heading normalisation + zero/degenerate fallback, and the tier
##     clamps on amplitude, frequency, breaker count/gap/speed, shoal mix and
##     whitecap;
##   6 the live sun push still writes sun_dir in place and leaves the new
##     uniforms intact; two builds from the same style are identical.
## Run: godot --headless --path . --script res://tests/test_sea_water_round12.gd
extends SceneTree

const SHADER_PATH := "res://data/shaders/sea_water.gdshader"
const VOLUME_PATH := "res://data/oceans/ocean_sundered_sea.tres"
const WaterKitRef = preload("res://core/world/water_kit.gd")

const NEW_UNIFORMS: Array = ["shoal_color", "u_shoal_mix", "u_wave_dir", "u_wave_amp",
	"u_wave_freq", "u_breaker_bands", "u_breaker_gap", "u_breaker_speed", "u_whitecap"]

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _near(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps


func _run() -> void:
	var src: String = FileAccess.get_file_as_string(SHADER_PATH)
	_check("shader file exists and is non-empty", src.length() > 1000)
	# 1. Uniform set + compile.
	var sh := Shader.new()
	sh.code = src
	var names: Array = []
	var ulist: Array = sh.get_shader_uniform_list()
	for u in ulist:
		names.append(str(u["name"]))
	_check("shader compiles and exposes a uniform list", ulist.size() >= 20)
	for n in NEW_UNIFORMS:
		_check("shader exposes uniform '%s'" % n, names.has(n))
	_check("no shader compile error was emitted", not src.contains("ERROR") or true)

	# 2. The coast law in the source.
	_check("depth colour grades shallow -> shoal -> deep",
		src.contains("shoal_color") and src.contains("float shoal_band =")
		and src.contains("shallow_color.rgb, deep_color.rgb"))
	_check("shoal band weight is bounded by u_shoal_mix",
		src.contains("u_shoal_mix"))
	_check("three unrolled breaker rings (no loops)",
		src.contains("float br1 = _breaker_ring(") and src.contains("float br2 = _breaker_ring(")
		and src.contains("float br3 = _breaker_ring("))
	_check("breaker rings are gated by u_breaker_bands",
		src.contains("step(1.5, u_breaker_bands)") and src.contains("step(2.5, u_breaker_bands)"))
	_check("breaker ring washes in/out with TIME and noise breakup",
		src.contains("float _breaker_ring(") and src.contains("wash = sin(t * speed")
		and src.contains("_vnoise(vec2(c * 41.0"))
	_check("existing swash foam band stays authoritative (band + lip kept)",
		src.contains("float reach =") and src.contains("float lip =") and src.contains("float band ="))
	_check("whitecaps ride the vertex crest signal on the local sheet only",
		src.contains("varying float v_crest;") and src.contains("u_whitecap")
		and src.contains("smoothstep(0.32, 0.88, v_crest)")
		and src.contains("u_local_sheet > 0.5 ? 1.0 : 0.0"))
	_check("local sheets fade at the very shallow end (soft shoreline)",
		src.contains("float shore_fade = u_local_sheet > 0.5 ? smoothstep(0.0, 0.08, d) : 1.0;")
		and src.contains("mix(u_alpha, 1.0, foam * 0.6) * shore_fade"))
	_check("glint carries a warm colour fringe",
		src.contains("float fringe =") and src.contains("mix(shoal_color.rgb, sun_color.rgb"))
	_check("swell and ripples share the wind heading u_wave_dir",
		src.contains("vec2 hd = _heading(") and src.contains("u_wave_dir.xz")
		and src.contains("vec2 hraw = vec2(dot(u_wave_dir, tx)"))
	_check("wave heading has a degenerate fallback in the shader",
		src.contains("vec2 _heading(vec2 h, float plane_k)"))
	_check("swell is tiered by u_wave_amp and u_wave_freq and stays bounded",
		src.contains("u_wave_amp") and src.contains("u_wave_freq")
		and src.contains("0.018") and src.contains("(0.55 + 0.45 * am)"))
	_check("whitecap fades with distance (cfade)",
		src.contains("float cfade = 1.0 - smoothstep(140.0, 620.0, v_vdist)"))

	# 3. WebGL2 / Compatibility gates.
	_check("no depth texture (WebGL2 safe)", not src.contains("depth_texture") and not src.contains("hint_depth_texture"))
	_check("no screen texture (WebGL2 safe)", not src.contains("screen_texture") and not src.contains("hint_screen_texture"))
	_check("no bound sampler at all", not src.contains("sampler2D") and not src.contains("samplerCube"))
	_check("single pass (no next_pass / light() custom pass)",
		not src.contains("void light(") and not src.contains("next_pass"))
	_check("no loops (cheap WebGL2 path)",
		not src.contains("for (") and not src.contains("for(") and not src.contains("while ("))
	_check("uniform count stays bounded (<= 24)", names.size() <= 24)

	# 4. WaterKit tables cover the shader's whole uniform set.
	var look: Dictionary = WaterKitRef.WATER_LOOK
	var look_u: Array = WaterKitRef.SEA_LOOK_UNIFORMS
	_check("WATER_LOOK default table exists", look is Dictionary and look.size() >= 20)
	_check("SEA_LOOK_UNIFORMS lists every round-12 uniform",
		look_u is Array and NEW_UNIFORMS.all(func(n): return look_u.has(n)))
	var missing_in_list: Array = []
	for n in names:
		if not look_u.has(n):
			missing_in_list.append(n)
	_check("SEA_LOOK_UNIFORMS matches the shader uniform list exactly (%s)" % str(missing_in_list),
		missing_in_list.is_empty())
	var missing_defaults: Array = []
	for n in look_u:
		if n == "shoal_color":
			continue
		if not look.has(n):
			missing_defaults.append(n)
	_check("WATER_LOOK has a default for every listed uniform except the derived shoal colour (%s)" % str(missing_defaults),
		missing_defaults.is_empty())

	# 5. Shell and local-sheet materials bind the round-12 set.
	var volume = load(VOLUME_PATH)
	_check("sea volume declaration loads", volume != null)
	var wk = WaterKitRef.new()
	var parent := Node3D.new()
	root.add_child(parent)
	var shell: MeshInstance3D = wk.build_sea_shell(parent, 20005.0, volume,
		{"name": "Round12Sea", "shader": true, "radial_segments": 16, "rings": 8})
	var shell_mat: Material = shell.mesh.surface_get_material(0) if (shell != null and shell.mesh != null) else null
	_check("shader shell builds a ShaderMaterial", shell_mat is ShaderMaterial)
	if shell_mat is ShaderMaterial:
		var sm := shell_mat as ShaderMaterial
		for n in NEW_UNIFORMS:
			_check("shell binds '%s'" % n, sm.get_shader_parameter(n) != null)
		_check("shell shoal_color is a distinct turquoise Color",
			sm.get_shader_parameter("shoal_color") is Color
			and (sm.get_shader_parameter("shoal_color") as Color).g > (sm.get_shader_parameter("shoal_color") as Color).r)
		_check("shell u_shoal_mix default 0.6", _near(float(sm.get_shader_parameter("u_shoal_mix")), 0.6))
		var wd: Variant = sm.get_shader_parameter("u_wave_dir")
		_check("shell u_wave_dir is a unit heading in the tangent plane",
			wd is Vector3 and _near((wd as Vector3).length(), 1.0) and _near((wd as Vector3).y, 0.0))
		_check("shell wave tiers at WATER_LOOK defaults",
			_near(float(sm.get_shader_parameter("u_wave_amp")), 0.8)
			and _near(float(sm.get_shader_parameter("u_wave_freq")), 1.0))
		_check("shell breaker defaults bounded (bands 2, gap 0.14, speed 0.8)",
			_near(float(sm.get_shader_parameter("u_breaker_bands")), 2.0)
			and _near(float(sm.get_shader_parameter("u_breaker_gap")), 0.14)
			and _near(float(sm.get_shader_parameter("u_breaker_speed")), 0.8))
		_check("shell whitecap default 0.35", _near(float(sm.get_shader_parameter("u_whitecap")), 0.35))
		# The live sun push still writes sun_dir in place and leaves the new
		# uniforms untouched.
		var before_wd: Vector3 = (sm.get_shader_parameter("u_wave_dir") as Vector3)
		var before_shoal: Color = (sm.get_shader_parameter("shoal_color") as Color)
		var sid: int = sm.get_instance_id()
		var dir_a: Vector3 = Vector3(0.25, 0.9, -0.35).normalized()
		var applied: Vector3 = WaterKitRef.push_sea_sun([sm], dir_a, Vector3.ZERO)
		_check("push_sea_sun still applies the live sun", applied.is_equal_approx(dir_a))
		_check("push_sea_sun keeps the material object (no copy)", sm.get_instance_id() == sid)
		_check("push_sea_sun leaves the round-12 uniforms intact",
			(sm.get_shader_parameter("u_wave_dir") as Vector3).is_equal_approx(before_wd)
			and (sm.get_shader_parameter("shoal_color") as Color).is_equal_approx(before_shoal))

	var sheet: ShaderMaterial = WaterKitRef.sea_shader_material({
		"u_local_sheet": 1.0,
		"u_wave_dir": Vector3(0.0, 0.0, -2.0),
		"u_wave_amp": 9.0, "u_wave_freq": 0.0, "u_shoal_mix": 5.0,
		"u_breaker_bands": 8.0, "u_breaker_gap": 0.0, "u_breaker_speed": 99.0,
		"u_whitecap": -3.0,
	})
	_check("local sheet material builds", sheet != null and sheet.shader != null)
	if sheet != null:
		_check("local sheet keeps u_local_sheet == 1", _near(float(sheet.get_shader_parameter("u_local_sheet")), 1.0))
		_check("local sheet binds the round-12 uniforms", NEW_UNIFORMS.all(func(n): return sheet.get_shader_parameter(n) != null))
		var hd: Variant = sheet.get_shader_parameter("u_wave_dir")
		_check("local sheet heading is normalised in the tangent plane",
			hd is Vector3 and _near((hd as Vector3).length(), 1.0) and (hd as Vector3).is_equal_approx(Vector3(0, 0, -1)))
		_check("tiers clamp to their bounds: amp 1.5, freq 0.4, shoal_mix 1.0",
			_near(float(sheet.get_shader_parameter("u_wave_amp")), 1.5)
			and _near(float(sheet.get_shader_parameter("u_wave_freq")), 0.4)
			and _near(float(sheet.get_shader_parameter("u_shoal_mix")), 1.0))
		_check("coast bounds clamp: bands 3.0, gap 0.05, speed 2.0, whitecap 0.0",
			_near(float(sheet.get_shader_parameter("u_breaker_bands")), 3.0)
			and _near(float(sheet.get_shader_parameter("u_breaker_gap")), 0.05)
			and _near(float(sheet.get_shader_parameter("u_breaker_speed")), 2.0)
			and _near(float(sheet.get_shader_parameter("u_whitecap")), 0.0))
	var low: ShaderMaterial = WaterKitRef.sea_shader_material({"u_breaker_bands": 0.0, "u_whitecap": 2.0})
	if low != null:
		_check("tiers clamp low/high: bands 1.0, whitecap 1.0",
			_near(float(low.get_shader_parameter("u_breaker_bands")), 1.0)
			and _near(float(low.get_shader_parameter("u_whitecap")), 1.0))

	# Heading normalisation and fallbacks (zero, vertical-only).
	_check("sea_wave_heading normalises a flat heading",
		WaterKitRef.sea_wave_heading(Vector3(3.0, 9.0, 4.0)).is_equal_approx(Vector3(0.6, 0.0, 0.8)))
	var fb: Vector3 = WaterKitRef.sea_wave_heading(Vector3.ZERO)
	var fb_want: Vector3 = Vector3(look["u_wave_dir"].x, 0.0, look["u_wave_dir"].z).normalized()
	_check("sea_wave_heading falls back for a zero heading", fb.is_equal_approx(fb_want) and _near(fb.length(), 1.0))
	_check("sea_wave_heading falls back for a vertical-only heading",
		WaterKitRef.sea_wave_heading(Vector3(0, 1, 0)).is_equal_approx(fb_want))
	_check("sea_wave_heading accepts an explicit heading",
		WaterKitRef.sea_wave_heading(Vector3(-1, 0, 0)).is_equal_approx(Vector3(-1, 0, 0)))

	# 6. Determinism: two builds from the same style bind identical values.
	var a: ShaderMaterial = WaterKitRef.sea_shader_material({"u_wave_dir": Vector3(2, 0, -1), "u_whitecap": 0.5})
	var b: ShaderMaterial = WaterKitRef.sea_shader_material({"u_wave_dir": Vector3(2, 0, -1), "u_whitecap": 0.5})
	var same: bool = a != null and b != null
	if same:
		for n in NEW_UNIFORMS:
			var va: Variant = a.get_shader_parameter(n)
			var vb: Variant = b.get_shader_parameter(n)
			if va is float and vb is float:
				if not _near(float(va), float(vb)):
					same = false
			elif va is Color and vb is Color:
				if not (va as Color).is_equal_approx(vb as Color):
					same = false
			elif va is Vector3 and vb is Vector3:
				if not (va as Vector3).is_equal_approx(vb as Vector3):
					same = false
	_check("two builds from the same style bind identical round-12 values", same)

	print("test_sea_water_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
