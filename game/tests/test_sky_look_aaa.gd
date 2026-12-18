## test_sky_look_aaa.gd -- the Round 10 sky look law.
##
## Pins the visual half of the sky pass (the clock laws are untouched):
##   K1  the dome shader keeps every old uniform and carries the new look
##       weights (dusk band, horizon haze, star richness), a two-layer cloud
##       pass (belly shading + cirrus wisps) and a galactic dust band, with
##       no texture sampler added;
##   K2  SkyLaw drives the new uniforms (cloud drift per tier, dusk weight,
##       haze) and the sun paint warms toward amber at the dusk band, while
##       apply() stays idempotent;
##   K3  SkySun builds a SunDisc with a billboarded additive SunHalo whose
##       atmosphere is a radial gradient, and keeps its light nodes;
##   K4  SkyMoon's terminator shader has procedural maria, limb darkening,
##       a rim and a warm terminator while keeping lit_gain/night_floor;
##   K5  ParentSky paints a procedural world (oceans/land/clouds/atmosphere)
##       and feeds the shader the sun arc from the epoch.
## Run: godot --headless --path . --script res://tests/test_sky_look_aaa.gd
extends SceneTree

const SkyLaw = preload("res://core/world/sky_law.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# --- K1: the dome shader ------------------------------------------------
	var sh: Shader = load("res://data/shaders/sky_dome.gdshader")
	var code: String = sh.code if sh != null else ""
	_check("K1 dome shader loads", sh != null and code.length() > 100)
	for u in ["u_top_color", "u_horizon_color", "u_ground_horizon_color", "u_ground_bottom_color",
			"u_sun_color", "u_cloud_color", "u_cloud_shade", "u_day", "u_night", "u_clouds", "u_cloud_speed"]:
		_check("K1 dome keeps uniform %s" % u, code.contains("uniform") and code.contains(u))
	for u in ["u_dusk", "u_haze", "u_star_richness"]:
		_check("K1 dome declares new uniform %s" % u, code.contains(u))
	_check("K1 dome paints two cloud layers (belly shading + cirrus wisps)",
		code.contains("belly") and code.contains("wcover") and code.contains("wuv"))
	_check("K1 dome adds a dusk wash, horizon haze and a star dust band",
		code.contains("low = pow(sun_dot") and code.contains("haze_col") and code.contains("band"))
	_check("K1 dome adds no texture sampler", not code.contains("sampler2D") and not code.contains("samplerCube"))

	# --- K2: SkyLaw drives it ----------------------------------------------
	var high: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	var low: Environment = SkyLaw.build_environment(QualityTier.LOW)
	var hm = high.sky.sky_material
	var lm = low.sky.sky_material
	_check("K2 HIGH cloud drift > 0, LOW pays none",
		float(hm.get_shader_parameter("u_cloud_speed")) > 0.0
		and float(lm.get_shader_parameter("u_cloud_speed")) == 0.0)
	_check("K2 haze uniform set", float(hm.get_shader_parameter("u_haze")) > 0.1)
	_check("K2 dusk weight starts at 0", absf(float(hm.get_shader_parameter("u_dusk"))) < 0.001)
	SkyLaw.apply(high, 0.45)
	var dusk_w: float = float(hm.get_shader_parameter("u_dusk"))
	var dusk_sun: Color = hm.get_shader_parameter("u_sun_color")
	_check("K2 the dusk band fires at phase 0.45 (%.2f)" % dusk_w, dusk_w > 0.6)
	_check("K2 sun paint warms at dusk (r-b %.2f)" % (dusk_sun.r - dusk_sun.b),
		(dusk_sun.r - dusk_sun.b) > 0.25)
	SkyLaw.apply(high, 0.25)
	var noon_sun: Color = hm.get_shader_parameter("u_sun_color")
	var noon_w: float = float(hm.get_shader_parameter("u_dusk"))
	_check("K2 noon sun is the day gold and dusk weight folds to 0",
		noon_sun.is_equal_approx(SkyLaw.SUN_PAINT_DAY) and absf(noon_w) < 0.001)
	_check("K2 apply() is idempotent for the new uniforms",
		absf(float(hm.get_shader_parameter("u_dusk")) - noon_w) < 0.0001
		and (hm.get_shader_parameter("u_sun_color") as Color).is_equal_approx(noon_sun))
	SkyLaw.apply(high, 0.75)
	_check("K2 deep night keeps the dusk band off", absf(float(hm.get_shader_parameter("u_dusk"))) < 0.2)
	_check("K2 sun_paint_color / cloud_speed pure helpers agree",
		SkyLaw.sun_paint_color(0.25).is_equal_approx(SkyLaw.SUN_PAINT_DAY)
		and SkyLaw.cloud_speed(QualityTier.LOW) == 0.0
		and SkyLaw.cloud_speed(QualityTier.HIGH) > 0.0)

	# --- K3: SkySun halo + light nodes -------------------------------------
	var SunScript: GDScript = load("res://entities/sky_sun.gd")
	var sun: Node3D = SunScript.new()
	root.add_child(sun)
	await process_frame
	await process_frame
	var disc: MeshInstance3D = sun.get_node_or_null("SunDisc") as MeshInstance3D
	var halo: MeshInstance3D = sun.get_node_or_null("SunDisc/SunHalo") as MeshInstance3D
	var sun_light: DirectionalLight3D = sun.get_node_or_null("SunLight") as DirectionalLight3D
	var bounce: DirectionalLight3D = sun.get_node_or_null("BounceLight") as DirectionalLight3D
	_check("K3 SunDisc, SunLight and BounceLight still exist", disc != null and sun_light != null and bounce != null)
	_check("K3 SunHalo hangs off the disc", halo != null)
	var hmat: StandardMaterial3D = halo.material_override as StandardMaterial3D if halo != null else null
	if hmat == null and halo != null and halo.mesh is QuadMesh:
		hmat = (halo.mesh as QuadMesh).material as StandardMaterial3D
	_check("K3 halo is an unshaded additive billboard with depth draw off",
		hmat != null and hmat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
		and hmat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD
		and hmat.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED
		and hmat.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED)
	_check("K3 halo is a radial gradient texture",
		hmat != null and hmat.albedo_texture is GradientTexture2D
		and (hmat.albedo_texture as GradientTexture2D).fill == GradientTexture2D.FILL_RADIAL)
	var sun_src: String = FileAccess.get_file_as_string("res://entities/sky_sun.gd")
	_check("K3 SkySun warms its paint through SkyLaw.dusk_factor",
		sun_src.contains("SkyLaw.dusk_factor") and sun_src.contains("SUN_PAINT_DUSK"))
	_check("K3 SkySun direction law untouched (dawn east, noon high)",
		sun.call("_direction_for_phase", 0.0).x > 0.8
		and sun.call("_direction_for_phase", 0.25).y > 0.8)
	sun.queue_free()

	# --- K4: SkyMoon terminator shader -------------------------------------
	var MoonScript: GDScript = load("res://entities/sky_moon.gd")
	var moon: Node3D = MoonScript.new()
	root.add_child(moon)
	await process_frame
	await process_frame
	var mdisc: MeshInstance3D = moon.get_node_or_null("MoonDisc") as MeshInstance3D
	var mlight: DirectionalLight3D = moon.get_node_or_null("MoonLight") as DirectionalLight3D
	_check("K4 MoonDisc and MoonLight still built", mdisc != null and mlight != null)
	var mmat: ShaderMaterial = (mdisc.mesh as SphereMesh).material as ShaderMaterial if mdisc != null and mdisc.mesh is SphereMesh else null
	var mcode: String = mmat.shader.code if mmat != null and mmat.shader != null else ""
	_check("K4 the terminator shader carries maria, limb, rim and warmth",
		mcode.contains("regolith_strength") and mcode.contains("_maria(")
		and mcode.contains("limb_darken") and mcode.contains("rim_strength")
		and mcode.contains("terminator_warmth") and mcode.contains("CAMERA_POSITION_WORLD"))
	_check("K4 the new shader uniforms are set on the material",
		mmat != null and mmat.get_shader_parameter("regolith_strength") != null
		and mmat.get_shader_parameter("limb_darken") != null
		and mmat.get_shader_parameter("rim_strength") != null
		and mmat.get_shader_parameter("terminator_warmth") != null)
	moon.call("_apply_phase_shading", 0.75)
	_check("K4 the phase dials still own brightness (lit_gain 2.2, night_floor in 0.14..0.20)",
		mmat != null and is_equal_approx(float(mmat.get_shader_parameter("lit_gain")), 2.2)
		and float(mmat.get_shader_parameter("night_floor")) >= 0.14
		and float(mmat.get_shader_parameter("night_floor")) <= 0.20)
	moon.queue_free()

	# --- K5: ParentSky planet shader ---------------------------------------
	var ParentScript: GDScript = load("res://entities/parent_sky.gd")
	var parent: Node3D = ParentScript.new()
	parent.set("world_id", "moon")
	root.add_child(parent)
	await process_frame
	await process_frame
	var pdisc: MeshInstance3D = parent.get_node_or_null("ParentDisc") as MeshInstance3D
	_check("K5 ParentDisc still hung in the sky", pdisc != null and pdisc.visible and pdisc.position.length() > 7000.0)
	var pmat: ShaderMaterial = pdisc.mesh.material as ShaderMaterial if pdisc != null and pdisc.mesh != null else null
	var pcode: String = pmat.shader.code if pmat != null and pmat.shader != null else ""
	_check("K5 the parent disc paints oceans/land/clouds/atmosphere procedurally",
		pcode.contains("ocean_color") and pcode.contains("land_color")
		and pcode.contains("cloud_color") and pcode.contains("atmo_color")
		and pcode.contains("_n3(") and pcode.contains("CAMERA_POSITION_WORLD"))
	_check("K5 the parent disc receives a unit sun direction from the clock",
		pmat != null and pmat.get_shader_parameter("sun_dir") is Vector3
		and (pmat.get_shader_parameter("sun_dir") as Vector3).length() > 0.9)
	var psrc: String = FileAccess.get_file_as_string("res://entities/parent_sky.gd")
	_check("K5 ParentSky feeds the sun arc every tick",
		psrc.contains("_update_terminator(epoch)"))
	parent.queue_free()
	await process_frame

	print("test_sky_look_aaa: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
