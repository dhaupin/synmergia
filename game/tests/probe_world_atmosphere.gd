## probe_world_atmosphere -- the world's SKY, HAZE and SHADOW law.
## Run: godot --headless --path . --script res://tests/probe_world_atmosphere.gd
##
## The world had a flat background colour and nothing else: no dome, no aerial
## perspective, no exposure curve, no tuned shadow cascades. Nothing here needs a
## GPU -- an Environment is a data object and SkyLaw is a pure function of the
## sky phase, so every claim is checkable headlessly.
##
##   S1  the dome      a Sky with SkyLaw's own sky shader, sky-lit ambient and
##                     sky reflections (a flat BG_COLOR background is the bug).
##   S2  the haze      exponential fog, tuned so the near view stays clear and
##                     the horizon reads as air (numeric, not vibes).
##   S3  the clock     one day curve: noon is brighter than night, dusk is warm,
##                     and apply() is idempotent (no per-frame drift).
##   S4  the tiers     LOW carries no glow/SSAO/shadow atlas cost; HIGH does.
##   S5  the sun       the shadow footprint is the planet law (4 cascades, 180 m,
##                     non-zero bias), not Godot's 100 m default.
##   S6  the wiring    globe_world builds its Environment from SkyLaw and no
##                     longer sets a flat BG_COLOR; SkySun configures its light.
##
## Exit 0 = every claim holds. Exit 1 = at least one does not.

extends SceneTree

const SkyLaw = preload("res://core/world/sky_law.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const GraphicsServiceRef = preload("res://core/services/graphics_service.gd")

var _fails: int = 0


func _init() -> void:
	# Synchronous on purpose: an Environment is a Resource and SkyLaw is a pure
	# function, so nothing here needs a frame -- and a probe that defers is a
	# probe that hangs the whole tree when a script error aborts the deferred
	# call (the first run of this file did exactly that: 240 s of tick spam).
	_run()


func _run() -> void:
	var e: Environment = SkyLaw.build_environment(QualityTier.HIGH)

	# S1: the dome.
	var sky: Sky = e.sky
	var mat = sky.sky_material if sky != null else null
	_check("S1 background is the SKY (not a flat colour)",
			e.background_mode == Environment.BG_SKY)
	_check("S1 the dome carries SkyLaw's sky shader",
			mat is ShaderMaterial and mat.shader == SkyLaw.SKY_SHADER)
	_check("S1 ambient + reflections are sky-lit",
			e.ambient_light_source == Environment.AMBIENT_SOURCE_SKY \
			and e.reflected_light_source == Environment.REFLECTION_SOURCE_SKY)
	var high_clouds: Variant = mat.get_shader_parameter("u_clouds") if mat is ShaderMaterial else null
	var low_mat: ShaderMaterial = SkyLaw.build_environment(QualityTier.LOW).sky.sky_material
	_check("S1 HIGH paints clouds, LOW pays nothing for them (%.2f vs %.2f)" % [
			float(high_clouds) if high_clouds != null else -1.0, float(low_mat.get_shader_parameter("u_clouds"))],
			high_clouds != null and float(high_clouds) > 0.2 \
			and float(low_mat.get_shader_parameter("u_clouds")) == 0.0)
	_check("S1 the sky radiance refreshes incrementally, not every frame (process_mode %d)" % sky.process_mode,
			sky.process_mode == Sky.PROCESS_MODE_INCREMENTAL \
			and sky.process_mode != Sky.PROCESS_MODE_REALTIME)

	# S2: the haze, as numbers. Transmittance = exp(-density * metres).
	var d: float = e.fog_density
	var near_t: float = exp(-d * 100.0)
	var far_t: float = exp(-d * 5000.0)
	_check("S2 fog is on and exponential", e.fog_enabled \
			and e.fog_mode == Environment.FOG_MODE_EXPONENTIAL)
	_check("S2 the near view stays clear (100 m: %.0f%% visible)" % (near_t * 100.0), near_t > 0.9)
	_check("S2 the horizon reads as air (5 km: %.0f%% visible)" % (far_t * 100.0), far_t < 0.3)
	_check("S2 fog takes the sky's colour at distance (aerial perspective %.2f)" % e.fog_aerial_perspective,
			e.fog_aerial_perspective > 0.3)

	# S3: one clock, and it moves.
	var noon: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	SkyLaw.apply(noon, 0.25)
	var night: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	SkyLaw.apply(night, 0.75)
	var dusk: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	SkyLaw.apply(dusk, 0.5)
	var noon_mat = noon.sky.sky_material
	var night_mat = night.sky.sky_material
	_check("S3 noon is brighter than night (ambient %.2f > %.2f)" % [
			noon.ambient_light_energy, night.ambient_light_energy],
			noon.ambient_light_energy > night.ambient_light_energy + 0.2)
	_check("S3 the zenith follows the same ramp",
			(noon_mat.get_shader_parameter("u_top_color") as Color).get_luminance() \
			> (night_mat.get_shader_parameter("u_top_color") as Color).get_luminance() + 0.1)
	var dusk_h: Color = dusk.sky.sky_material.get_shader_parameter("u_horizon_color")
	var noon_h: Color = noon_mat.get_shader_parameter("u_horizon_color")
	_check("S3 dusk is warmer than noon (r-b %.2f vs %.2f)" % [dusk_h.r - dusk_h.b, noon_h.r - noon_h.b],
			(dusk_h.r - dusk_h.b) > (noon_h.r - noon_h.b))
	# The clock's sunset band peaks where dusk_factor does (~0.47), between high
	# day and the night: a sunset cloud keeps its amber, deep night goes slate.
	var sunset: Environment = SkyLaw.build_environment(QualityTier.HIGH)
	SkyLaw.apply(sunset, 0.47)
	var sunset_cloud: Color = sunset.sky.sky_material.get_shader_parameter("u_cloud_color")
	var night_cloud: Color = night.sky.sky_material.get_shader_parameter("u_cloud_color")
	_check("S3 cloud paint follows the same ramp (sunset amber %.2f > blue %.2f, night slate %.2f)" % [
			sunset_cloud.r, sunset_cloud.b, night_cloud.r],
			sunset_cloud.r > sunset_cloud.b and sunset_cloud.r > night_cloud.r + 0.3)
	SkyLaw.apply(noon, 0.25)
	_check("S3 apply() is idempotent (no per-frame drift)",
			(noon_mat.get_shader_parameter("u_top_color") as Color).is_equal_approx(noon_mat.get_shader_parameter("u_top_color")) \
			and absf(float(noon_mat.get_shader_parameter("u_night")) - SkyLaw.night_factor(0.25)) < 0.0001 \
			and absf(noon.ambient_light_energy - SkyLaw.ambient_energy(0.25)) < 0.0001)
	_check("S3 the day curve is a curve (noon %.2f, night %.2f)" % [
			SkyLaw.day_factor(0.25), SkyLaw.day_factor(0.75)],
			SkyLaw.day_factor(0.25) > 0.9 and SkyLaw.day_factor(0.75) < 0.05)

	# S4: the tiers decide what exists at all.
	var low: Environment = SkyLaw.build_environment(QualityTier.LOW)
	_check("S4 LOW carries no glow and no SSAO", not low.glow_enabled and not low.ssao_enabled)
	_check("S4 HIGH carries glow and SSAO", e.glow_enabled and e.ssao_enabled)
	# MEDIUM is the 720p-1080p web band: bloom stays (it is the shipped web
	# look), SSAO is HIGH only, and the sky radiance is cheap on every band.
	var medium: Environment = SkyLaw.build_environment(QualityTier.MEDIUM)
	_check("S4 MEDIUM keeps bloom and skips SSAO", medium.glow_enabled and not medium.ssao_enabled)
	_check("S4 MEDIUM sky refreshes incrementally too",
			medium.sky.process_mode == Sky.PROCESS_MODE_INCREMENTAL)
	_check("S4 LOW fog is denser than HIGH (cheaper draw distance, more air)",
			low.fog_density > e.fog_density)
	# S7: the settings service agrees with the tier look. SkyLaw authors what a
	# band carries; GraphicsService's player switches must never turn a pass
	# back on that the band left out.
	for tier_name in [QualityTier.LOW, QualityTier.MEDIUM, QualityTier.HIGH]:
		var built: Environment = SkyLaw.build_environment(tier_name)
		_check("S7 %s: the settings glow/SSAO law matches the built Environment" % tier_name,
			GraphicsServiceRef.glow_setting_for(tier_name, true) == built.glow_enabled \
				and GraphicsServiceRef.ssao_setting_for(tier_name, true) == built.ssao_enabled)
	_check("S7 the player switch still turns glow/SSAO off on a band that carries them",
			not GraphicsServiceRef.glow_setting_for(QualityTier.HIGH, false) \
				and not GraphicsServiceRef.ssao_setting_for(QualityTier.HIGH, false))
	var gfx_src: String = _read("res://core/services/graphics_service.gd")
	_check("S7 the service applies the tier glow law in _apply_environment_flags",
			gfx_src.contains("glow_setting_for(tier, _bloom)") \
				and gfx_src.contains("ssao_setting_for(tier, _ambient_occlusion)"))

	# S5: the sun's shadow footprint.
	var light := DirectionalLight3D.new()
	SkyLaw.configure_sun(light, QualityTier.HIGH)
	_check("S5 four shadow cascades", light.shadow_enabled \
			and light.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	_check("S5 the footprint is the planet law (%.0f m, not Godot's 100)" % light.directional_shadow_max_distance,
			absf(light.directional_shadow_max_distance - SkyLaw.SHADOW_MAX_DISTANCE) < 0.01 \
			and light.directional_shadow_max_distance > 100.0)
	# The footprint shortens by tier: MEDIUM (the 720p-1080p web band) stops the
	# far cascade at 120 m, LOW at 80 m and pays no shadow pass at all.
	var medium_light := DirectionalLight3D.new()
	SkyLaw.configure_sun(medium_light, QualityTier.MEDIUM)
	_check("S5 MEDIUM shortens the footprint to %.0f m (< HIGH %.0f m)" % [
			medium_light.directional_shadow_max_distance, light.directional_shadow_max_distance],
			medium_light.shadow_enabled \
			and absf(medium_light.directional_shadow_max_distance - SkyLaw.SHADOW_MAX_DISTANCE_MEDIUM) < 0.01 \
			and medium_light.directional_shadow_max_distance < light.directional_shadow_max_distance)
	_check("S5 the tier table is ordered (HIGH > MEDIUM > LOW)",
			SkyLaw.shadow_distance(QualityTier.HIGH) > SkyLaw.shadow_distance(QualityTier.MEDIUM) \
			and SkyLaw.shadow_distance(QualityTier.MEDIUM) > SkyLaw.shadow_distance(QualityTier.LOW) \
			and SkyLaw.shadow_distance(QualityTier.LOW) > 0.0)
	medium_light.free()
	_check("S5 bias is tuned (no acne, no peter-panning)",
			light.shadow_bias > 0.0 and light.shadow_normal_bias > 0.0)
	# The atlas is a RenderingServer allocation, not a DirectionalLight3D field.
	# Assigning it on the light was a phantom property (a script error every sun
	# build, and no size change); this leg fails if it comes back as a field.
	_check("S5 the shadow atlas is not a light property (RenderingServer owns it)",
			light.get("directional_shadow_atlas_size") == null)
	var low_light := DirectionalLight3D.new()
	SkyLaw.configure_sun(low_light, QualityTier.LOW)
	_check("S5 LOW pays no shadow cost (light off)",
			not low_light.shadow_enabled)
	light.free()
	low_light.free()

	# S6: the wiring. A law nothing calls is a document, not a renderer.
	var world_src: String = _read("res://scenes/worlds/globe_world.gd")
	var sun_src: String = _read("res://entities/sky_sun.gd")
	_check("S6 globe_world builds its Environment from SkyLaw",
			world_src.contains("SkyLaw.build_environment") and world_src.contains("SkyLaw.apply"))
	_check("S6 globe_world no longer paints a flat background",
			not world_src.contains("BG_COLOR"))
	_check("S6 SkySun configures its light through the shadow law",
			sun_src.contains("SkyLaw.configure_sun"))

	if _fails > 0:
		push_error("[probe_world_atmosphere] FAILURES (%d fails)" % _fails)
		quit(1)
		return
	print("[probe_world_atmosphere] all checks passed")
	quit(0)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _check(label: String, cond: bool) -> void:
	if cond:
		print("  [OK] %s" % label)
	else:
		_fails += 1
		push_error("  [FAIL] %s" % label)
