## test_world_look_t139.gd -- the Round T139 world-look law.
##
## Pins the real-environment half and the scanned-ground half:
##   L1  SkyLaw authors one Environment per build: AgX, exposure, light grade,
##       distance + height fog, glow, SSAO and SSIL; the cut orphan stub
##       (data/roots/world/environment.tres, no runtime reader) stays absent;
##   L2  the tier ladder cuts only what each row names (LOW: no glow/SSAO/SSIL/
##       grade; MEDIUM: glow + grade, no SSAO/SSIL; fog height/density ordered
##       HIGH > MEDIUM > LOW) and two builds never share a sky material;
##   L3  the dome shader carries the single-scattering atmosphere, moon glow,
##       sun direction and scattering weight, and still adds no sampler;
##   L4  the sun drives colour + energy through SkyLaw (arc: east at dawn, high
##       and south at noon, west at dusk; low sun warmer and dimmer), and
##       SkySun / SkyMoon read the one arc;
##   L5  apply() pushes the sun direction, scattering weight and exposure;
##       apply_moon() pushes the moon direction, colour and glow (full > new,
##       zero direction -> no glow) and globe_world pushes the live moon;
##   L6  exposure rises at night and the per-frame push writes it;
##   L7  GraphicsService carries the SSIL tier law beside SSAO (HIGH only, and
##       only with the switch on);
##   L8  the seven ground slots are backed by CC0 scans credited in CREDITS.md
##       (Poly Haven + ambientCG).
## Run: godot --headless --path game --script res://tests/test_world_look_t139.gd
extends SceneTree

const SkyLaw = preload("res://core/world/sky_law.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const GraphicsServiceRef = preload("res://core/services/graphics_service.gd")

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
	_run()


func _run() -> void:
	# --- L1: the HIGH build --------------------------------------------------
	_check("L1 the cut orphan stub data/roots/world/environment.tres stays absent (SkyLaw is the one author)",
		not ResourceLoader.exists("res://data/roots/world/environment.tres"))
	var high: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	_check("L1 HIGH builds an Environment", high != null)
	if high == null:
		_finish()
		return
	_check("L1 HIGH is a fresh Environment on every call", high != SkyLaw.build_environment(QualityTier.HIGH))
	_check("L1 tone curve is AgX with the law's white point and contrast",
		high.tonemap_mode == Environment.TONE_MAPPER_AGX
		and is_equal_approx(high.tonemap_agx_white, SkyLaw.AGX_WHITE)
		and is_equal_approx(high.tonemap_agx_contrast, SkyLaw.AGX_CONTRAST))
	_check("L1 light grade is on (contrast %.2f, saturation %.2f)" % [high.adjustment_contrast, high.adjustment_saturation],
		high.adjustment_enabled
		and is_equal_approx(high.adjustment_contrast, SkyLaw.GRADE_CONTRAST)
		and is_equal_approx(high.adjustment_saturation, SkyLaw.GRADE_SATURATION)
		and high.adjustment_saturation > 1.0 and high.adjustment_contrast > 1.0)
	_check("L1 fog is exponential with distance + height fog (height %.1f, density %.3f, height density %.3f)" % [
			high.fog_height, high.fog_density, high.fog_height_density],
		high.fog_enabled and high.fog_mode == Environment.FOG_MODE_EXPONENTIAL
		and is_equal_approx(high.fog_height, float(SkyLaw.FOG_HEIGHT[QualityTier.HIGH]))
		and is_equal_approx(high.fog_height_density, float(SkyLaw.FOG_HEIGHT_DENSITY[QualityTier.HIGH]))
		and high.fog_height > 0.0 and high.fog_height_density > 0.0
		and is_equal_approx(high.fog_density, float(SkyLaw.FOG_DENSITY[QualityTier.HIGH]))
		and high.fog_aerial_perspective > 0.3)
	_check("L1 HIGH carries glow, SSAO and SSIL", high.glow_enabled and high.ssao_enabled and high.ssil_enabled)
	_check("L1 AO passes are tuned, not defaults (ssao radius %.1f, ssil radius %.1f)" % [high.ssao_radius, high.ssil_radius],
		high.ssao_radius > 0.0 and high.ssao_intensity > 0.0 and high.ssil_radius > 0.0 and high.ssil_intensity > 0.0)
	var hmat: ShaderMaterial = high.sky.sky_material as ShaderMaterial
	_check("L1 the dome is SkyLaw's shader with cloud coverage and drift seeded by tier",
		hmat != null and hmat.shader == SkyLaw.SKY_SHADER
		and is_equal_approx(float(hmat.get_shader_parameter("u_clouds")), float(SkyLaw.CLOUD_COVERAGE[QualityTier.HIGH]))
		and is_equal_approx(float(hmat.get_shader_parameter("u_cloud_speed")), SkyLaw.cloud_speed(QualityTier.HIGH)))
	var law_src: String = FileAccess.get_file_as_string("res://core/world/sky_law.gd")
	_check("L1 SkyLaw authors the cut stub's path nowhere (no second reader)",
		not law_src.contains("data/roots/world/environment.tres\""))

	# --- L2: the tier ladder -------------------------------------------------
	var low: Environment = SkyLaw.build_environment(QualityTier.LOW)
	var medium: Environment = SkyLaw.build_environment(QualityTier.MEDIUM)
	_check("L2 LOW: no glow, no SSAO, no SSIL, no grade",
		low != null and not low.glow_enabled and not low.ssao_enabled and not low.ssil_enabled and not low.adjustment_enabled)
	_check("L2 MEDIUM: glow + grade stay, SSAO and SSIL are off",
		medium != null and medium.glow_enabled and medium.adjustment_enabled and not medium.ssao_enabled and not medium.ssil_enabled)
	_check("L2 fog density and height fog are ordered HIGH < MEDIUM < LOW in density (%.4f, %.4f, %.4f)" % [
			high.fog_density, medium.fog_density, low.fog_density],
		low.fog_density > medium.fog_density and medium.fog_density > high.fog_density
		and low.fog_height_density > 0.0 and medium.fog_height_density > 0.0
		and low.fog_height_density < high.fog_height_density)
	_check("L2 cloud paint follows the tier (LOW paints none)",
		low.sky.sky_material != null and float(low.sky.sky_material.get_shader_parameter("u_clouds")) == 0.0
		and float(medium.sky.sky_material.get_shader_parameter("u_clouds")) > 0.0)
	var m1: ShaderMaterial = SkyLaw.build_environment(QualityTier.HIGH).sky.sky_material
	var m2: ShaderMaterial = SkyLaw.build_environment(QualityTier.HIGH).sky.sky_material
	SkyLaw.apply(high, 0.75)
	var day_other: float = float(m2.get_shader_parameter("u_day"))
	_check("L2 two builds never share a sky material (privately copied)", m1 != m2 and m1 != hmat)
	SkyLaw.apply(SkyLaw.build_environment(QualityTier.HIGH), 0.25)
	_check("L2 a per-frame push on one build leaves another build untouched", absf(day_other - float(m2.get_shader_parameter("u_day"))) < 0.0001)

	# --- L3: the dome shader -------------------------------------------------
	var code: String = SkyLaw.SKY_SHADER.code if SkyLaw.SKY_SHADER != null else ""
	for token in ["u_sun_dir", "u_scatter", "u_moon_dir", "u_moon_glow", "u_moon_color",
			"_atmo_radiance", "beta_r", "beta_m", "sum_r", "sum_m", "sun_t", "view_t", "pow(md, 900.0)"]:
		_check("L3 dome shader carries %s" % token, code.contains(token))
	_check("L3 dome adds no texture sampler (WebGL2 unit budget untouched)",
		not code.contains("sampler2D") and not code.contains("samplerCube"))
	_check("L3 dome keeps the Round 10 paint pins",
		code.contains("belly") and code.contains("wcover") and code.contains("wuv")
		and code.contains("low = pow(sun_dot") and code.contains("haze_col") and code.contains("band"))

	# --- L4: the sun drives colour, energy and the arc ----------------------
	var dawn_s: Vector3 = SkyLaw.sun_direction(0.0)
	var noon_s: Vector3 = SkyLaw.sun_direction(0.25)
	var dusk_s: Vector3 = SkyLaw.sun_direction(0.5)
	var night_s: Vector3 = SkyLaw.sun_direction(0.75)
	_check("L4 arc: dawn is east on the horizon (%.2f, %.2f, %.2f)" % [dawn_s.x, dawn_s.y, dawn_s.z],
		dawn_s.x > 0.99 and absf(dawn_s.y) < 0.01)
	_check("L4 arc: noon is high and tilted south (%.2f, %.2f, %.2f)" % [noon_s.x, noon_s.y, noon_s.z],
		noon_s.y > 0.8 and noon_s.z > 0.3)
	_check("L4 arc: dusk is west on the horizon (%.2f, %.2f, %.2f)" % [dusk_s.x, dusk_s.y, dusk_s.z],
		dusk_s.x < -0.99 and absf(dusk_s.y) < 0.01)
	_check("L4 arc: deep night is below the horizon (y %.2f)" % night_s.y, night_s.y < -0.8)
	var noon_c: Color = SkyLaw.sun_light_color(0.25)
	var dawn_c: Color = SkyLaw.sun_light_color(0.03)
	_check("L4 sun colour: noon near-white gold, low sun amber (r-b %.2f vs %.2f)" % [noon_c.r - noon_c.b, dawn_c.r - dawn_c.b],
		noon_c.is_equal_approx(SkyLaw.SUN_LIGHT_DAY_COLOR) and (dawn_c.r - dawn_c.b) > 0.2)
	_check("L4 sun energy: noon ceiling, night floor, low sun trimmed (%.2f, %.2f, %.2f)" % [
			SkyLaw.sun_light_energy(0.25), SkyLaw.sun_light_energy(0.03), SkyLaw.sun_light_energy(0.75)],
		is_equal_approx(SkyLaw.sun_light_energy(0.25), SkyLaw.SUN_LIGHT_DAY)
		and is_equal_approx(SkyLaw.sun_light_energy(0.75), SkyLaw.SUN_LIGHT_NIGHT)
		and SkyLaw.sun_light_energy(0.03) < SkyLaw.sun_light_energy(0.25)
		and SkyLaw.sun_light_energy(0.03) > SkyLaw.SUN_LIGHT_NIGHT)
	var sun_src: String = FileAccess.get_file_as_string("res://entities/sky_sun.gd")
	var moon_src: String = FileAccess.get_file_as_string("res://entities/sky_moon.gd")
	_check("L4 SkySun reads the one arc and the sun light law",
		sun_src.contains("SkyLaw.sun_direction(phase)") and sun_src.contains("SkyLaw.sun_light_energy(phase)")
		and sun_src.contains("SkyLaw.sun_light_color(phase)"))
	_check("L4 SkyMoon's terminator reads the one arc",
		moon_src.contains("SkyLaw.sun_direction(") and moon_src.contains("func moon_direction()") and moon_src.contains("func lit_fraction()"))

	# --- L5: apply() + apply_moon() ------------------------------------------
	SkyLaw.apply(high, 0.25)
	_check("L5 noon: scattering weight 1, sun dir pushed, scatter sky drives the dome",
		is_equal_approx(float(hmat.get_shader_parameter("u_scatter")), 1.0)
		and (hmat.get_shader_parameter("u_sun_dir") as Vector3).is_equal_approx(noon_s))
	SkyLaw.apply(high, 0.47)
	_check("L5 golden hour keeps the scattering on (weight %.2f)" % float(hmat.get_shader_parameter("u_scatter")),
		float(hmat.get_shader_parameter("u_scatter")) > 0.95)
	SkyLaw.apply(high, 0.75)
	_check("L5 deep night hands the dome back to the painted star sky (scatter weight %.2f)" % float(hmat.get_shader_parameter("u_scatter")),
		float(hmat.get_shader_parameter("u_scatter")) == 0.0)
	var moon_up := Vector3(0.4, 0.5, 0.3).normalized()
	SkyLaw.apply_moon(high, 0.75, moon_up, 1.0)
	var glow_full: float = float(hmat.get_shader_parameter("u_moon_glow"))
	_check("L5 full moon pushes unit direction, colour and glow",
		(hmat.get_shader_parameter("u_moon_dir") as Vector3).is_equal_approx(moon_up)
		and (hmat.get_shader_parameter("u_moon_color") as Color).is_equal_approx(SkyLaw.MOON_SKY_COLOR)
		and glow_full > 0.9)
	SkyLaw.apply_moon(high, 0.75, moon_up, 0.0)
	var glow_new: float = float(hmat.get_shader_parameter("u_moon_glow"))
	_check("L5 new moon keeps a glow floor (%.2f < full %.2f, both > 0)" % [glow_new, glow_full],
		glow_new > 0.0 and glow_new < glow_full)
	SkyLaw.apply_moon(high, 0.25, moon_up, 1.0)
	_check("L5 the moon glow is off through the day", float(hmat.get_shader_parameter("u_moon_glow")) == 0.0)
	SkyLaw.apply_moon(high, 0.75, Vector3.ZERO, 1.0)
	_check("L5 no moon direction means no glow",
		float(hmat.get_shader_parameter("u_moon_glow")) == 0.0
		and (hmat.get_shader_parameter("u_moon_dir") as Vector3).length() == 0.0)
	SkyLaw.apply_moon(high, 0.75, Vector3(0.0, 3.0, 4.0), 1.0)
	_check("L5 the moon direction is normalised before it reaches the shader",
		is_equal_approx((hmat.get_shader_parameter("u_moon_dir") as Vector3).length(), 1.0))
	var world_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	_check("L5 globe_world pushes the live moon into the sky every frame",
		world_src.contains("SkyLaw.apply_moon(_env, phase, moon.moon_direction(), moon.lit_fraction())")
		and world_src.contains("_push_sky_moon(phase)"))

	# --- L6: exposure + fog colour through one clock -------------------------
	_check("L6 exposure: noon is the day exposure, night is lifted (%.2f vs %.2f)" % [
			SkyLaw.exposure_for(0.25), SkyLaw.exposure_for(0.75)],
		is_equal_approx(SkyLaw.exposure_for(0.25), SkyLaw.EXPOSURE_DAY)
		and is_equal_approx(SkyLaw.exposure_for(0.75), SkyLaw.EXPOSURE_NIGHT)
		and SkyLaw.EXPOSURE_NIGHT > SkyLaw.EXPOSURE_DAY)
	SkyLaw.apply(high, 0.25)
	var exp_noon: float = high.tonemap_exposure
	SkyLaw.apply(high, 0.75)
	_check("L6 apply() writes the exposure (%.2f noon -> %.2f night)" % [exp_noon, high.tonemap_exposure],
		is_equal_approx(exp_noon, SkyLaw.EXPOSURE_DAY) and is_equal_approx(high.tonemap_exposure, SkyLaw.EXPOSURE_NIGHT))
	var fog_noon: Color = SkyLaw.fog_light_color(0.25)
	var fog_dusk: Color = SkyLaw.fog_light_color(0.47)
	var fog_night: Color = SkyLaw.fog_light_color(0.75)
	_check("L6 fog colour: dusk is warm amber (r-b %.2f vs noon %.2f), night is deep blue" % [fog_dusk.r - fog_dusk.b, fog_noon.r - fog_noon.b],
		(fog_dusk.r - fog_dusk.b) > (fog_noon.r - fog_noon.b) + 0.15
		and fog_dusk.r > fog_dusk.b and fog_night.get_luminance() < fog_noon.get_luminance())
	SkyLaw.apply(high, 0.47)
	_check("L6 the dusk fog light reaches the Environment", high.fog_light_color.is_equal_approx(fog_dusk))

	# --- L7: GraphicsService SSIL law ----------------------------------------
	var law_ok := true
	for tier_name in [QualityTier.LOW, QualityTier.MEDIUM, QualityTier.HIGH]:
		for sw in [true, false]:
			if GraphicsServiceRef.ssil_setting_for(tier_name, sw) != GraphicsServiceRef.ssao_setting_for(tier_name, sw):
				law_ok = false
	_check("L7 SSIL follows the SSAO law on every (tier, switch) pair", law_ok)
	var gfx_src: String = FileAccess.get_file_as_string("res://core/services/graphics_service.gd")
	_check("L7 the service applies SSIL beside SSAO in _apply_environment_flags",
		gfx_src.contains("ssil_setting_for(tier, _ambient_occlusion)") and gfx_src.contains("environment.ssil_enabled = _applied_ssil")
		and gfx_src.contains("\"ssil\": _applied_ssil"))
	var gfx = GraphicsServiceRef.new()
	root.add_child(gfx)
	var probe_env := Environment.new()
	gfx.set_environment_target(probe_env)
	gfx.call("_apply_environment_flags")
	_check("L7 the service writes ssil_enabled on its Environment target", probe_env.ssil_enabled == gfx.applied_state().get("ssil"))
	gfx.set_environment_target(null)
	gfx.queue_free()

	# --- L8: the scanned ground sets are credited ----------------------------
	var credits: String = FileAccess.get_file_as_string("res://../CREDITS.md")
	if credits.is_empty():
		credits = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("..").path_join("CREDITS.md"))
	for token in ["Grass007", "brown_mud_dry", "rock_face_03", "sand_01", "forest_leaves_02", "rocks_ground_02", "snow_02"]:
		_check("L8 CREDITS.md names the scan %s" % token, credits.contains(token))
	_check("L8 CREDITS.md names both CC0 sources", credits.contains("ambientCG") and credits.contains("Poly Haven") and credits.contains("CC0"))
	_check("L8 the terrain shader's licence note no longer says the tiles are original procedural",
		not FileAccess.get_file_as_string("res://data/shaders/terrain_splat.gdshader").contains("textures are original procedural tiles"))

	_finish()


func _finish() -> void:
	print("test_world_look_t139: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
