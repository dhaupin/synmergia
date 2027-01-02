## SkyLaw -- the world's ATMOSPHERE, as one law.
##
## The world had a flat background colour and nothing else: no sky dome, no
## horizon haze, no aerial perspective, no exposure curve. At planet scale that
## reads as a shaded heightfield floating in a void -- the "primitive" half of
## "the math is rich, the world is not visible".
##
## Everything here is a pure function of the ONE sky clock
## (SignService.sky_epoch_days, the same epoch SkySun/SkyMoon/SignService read)
## and the installed QualityTier. No per-frame accumulation, no second clock:
## admin time travel moves the sky, and a test can evaluate any phase without
## running a frame.
##
## Static reader (no autoload, no class_name) so script-mode probes preload it,
## the same shape as QualityTier / ScopeBand.
extends RefCounted

const QualityTierRef = preload("res://core/world/quality_tier.gd")
const BodyFinishRef = preload("res://core/world/body_finish.gd")
const SKY_SHADER = preload("res://data/shaders/sky_dome.gdshader")

## The day ramps. Night is a deep starlight blue, never a void: the Concord
## sky is machinery, and a black sheet reads as a bug (prd-psy).
const NIGHT_BG: Color = Color(0.055, 0.085, 0.16)
## Day horizon: a pale, slightly warm haze instead of a saturated blue sheet.
## The sky also owns the day ambient (contribution 1.0), so a paler horizon is
## what lifts the shaded slopes out of cold blue-black.
const DAY_BG: Color = Color(0.46, 0.62, 0.78)
## The warm low band the day horizon blends toward: the air near the ground
## catches the sun's warmth, so the hill line meets a soft warm haze instead of
## a hard blue edge.
const DAY_HAZE: Color = Color(0.80, 0.72, 0.60)
const DUSK_BG: Color = Color(0.52, 0.24, 0.18)
const NIGHT_AMBIENT: float = 0.32
## Raised from 0.60: the audit frame at high noon measured the hillside at
## (9, 30, 29) against boulders at (159, 154, 157) -- a slope facing away from
## the sun was lit only by the cold blue sky fill.
const DAY_AMBIENT: float = 0.64

## MOONLIGHT: the night is not the sky's own (near-zero) radiance.
##
## The Environment took ALL of its ambient from the sky
## (AMBIENT_SOURCE_SKY, sky contribution 1.0), and a night sky is almost black
## (NIGHT_BG 0.055, zenith 0.02). Ambient energy 0.32 multiplied that colour, so
## the night fill was ~0.018 linear: every house and tree rendered as a SOLID
## BLACK CUTOUT and the village could not be navigated (first pixel play
## session, 2026-12-08, `artifacts/play/world-spawn.png`).
##
## The night fill is the law's, and it is continuous so dusk cannot pop:
##   - ambient colour at night is MOON_AMBIENT, not the sky (the sky still owns
##     the day, via `ambient_sky_contribution`);
##   - the player carries one lamp (`globe_world` hangs it on the live body) and
##     this law decides when it burns, how far and how strong.
## At high day the contribution is exactly 1.0 and the lamp's energy is exactly
## 0.0, so the daylight path is unchanged.
const MOON_AMBIENT: Color = Color(0.34, 0.42, 0.60)
## The practical light: a warm, short-reach lamp above the boots, so the ground
## the player is about to walk on reads even with no moon.
const LAMP_COLOR: Color = Color(1.0, 0.82, 0.55)
const LAMP_ENERGY: float = 1.6
const LAMP_RANGE_M: float = 16.0
const LAMP_ATTENUATION: float = 1.2
## Where the light hangs, relative to the body it rides. Round 33 hung it at
## (0, 1.4, 0) -- INSIDE the body's own torso -- and the first merged frame
## showed the player as a BLACK DOME: a light inside a closed mesh reaches only
## the surfaces that face INWARD, so the camera-facing half of the body was
## unlit while the plaza around it was warm.
##
## The lamp therefore sits OUTSIDE the body's measured bounds: above its top,
## and on the camera side. Every body in this game faces -Z, so body-local +Z is
## the side a third-person camera looks at -- the side that has to be lit.
const LAMP_CLEAR_M: float = 0.35
const LAMP_BACK_M: float = 0.9
## The documented fallback top when the body draws no meshes at all (a
## placeholder body, or a model that has not mounted yet). A named refusal says
## the lamp is guessing; it never guesses quietly.
const LAMP_FALLBACK_TOP_M: float = 1.8
## The lamp ramps in over this slice of the night weight, so it is a dusk glow
## rather than a switch that snaps on at the last degree of sunset.
const LAMP_RAMP_LO: float = 0.15
const LAMP_RAMP_HI: float = 0.75

## MOONLIGHT FILL: the directional light that draws a wall, not just a lawn.
##
## The lamp is a POINT light on the body and the ambient is flat, so at night a
## house wall facing the sky got nothing but the flat fill and read as a black
## shape (round 36's frame: whole-frame mean 20.9/255, walls 16-22 against
## grass 20.6). The moon's own light existed (`entities/sky_moon.gd`) but was a
## pure MULTIPLE of the synodic phase -- no floor, so a new moon lit nothing --
## and its rotation was never assigned, so it did not ride the moon at all.
##
## This is the one law for that fill: the energy keeps a floor (a navigable
## night is not a reward for the moon's phase), the direction is the moon's
## own, and both are pure functions of the phase so a test can read them.
const MOON_FILL_MAX: float = 0.45
## The share of MOON_FILL_MAX that stays at a NEW moon. A fully unlit moon is
## astronomy; a village you cannot walk through is a bug.
const MOON_FILL_FLOOR: float = 0.30
const MOON_FILL_COLOR: Color = Color(0.62, 0.70, 0.88)
## The fill ramps in with the night weight. At high day it is exactly 0.0.
const FILL_RAMP_HI: float = 0.35

## CHARACTER FILL: the third-person camera sits behind its body, so at noon it
## looks at the side the sun key does not reach -- the hero and every guard read
## as black boxes in front of a bright sky. The fill is a shadowless
## DirectionalLight3D whose whole light_cull_mask is the body layer
## (`BodyFinish.BODY_LAYER`), so it never touches terrain, sky or props. Its
## frame is the CAMERA's own, tilted BODY_FILL_PITCH_DEG downward: it shines
## where the camera looks, so the camera-facing side of every body gets a soft
## key from any orbit angle and a body turned away from the camera gets none.
## Energy follows the one sky clock (smoothstep on the day factor, with a small
## night floor so a body stays readable at every hour); the colour is cool
## sky-bounce by day and warms as the dusk band fires.
const BODY_FILL_PITCH_DEG: float = 16.0
const BODY_FILL_DAY: float = 0.72
const BODY_FILL_NIGHT: float = 0.22
const BODY_FILL_COLOR: Color = Color(0.86, 0.92, 1.0)
const BODY_FILL_DUSK_COLOR: Color = Color(1.0, 0.84, 0.74)

## Sky dome ramp ends. The zenith stays a deeper blue than the horizon so the
## gradient reads as air rather than a painted wall.
const ZENITH_NIGHT: Color = Color(0.02, 0.035, 0.09)
const ZENITH_DAY: Color = Color(0.22, 0.42, 0.68)
## The ground half of the dome (below the horizon): a dim lift of the horizon
## colour, so the far clipmap ring never ends against a hard edge.
const GROUND_TINT: float = 0.38

## The clouds: one shader-drawn layer in the sky dome, coverage by tier (LOW
## pays nothing for it). Day clouds are white with a cool underside; dusk warms
## them amber; night drops them to a dim starlit slate.
const CLOUD_COVERAGE: Dictionary = {
	QualityTierRef.LOW: 0.0,
	QualityTierRef.MEDIUM: 0.46,
	QualityTierRef.HIGH: 0.62,
}
const CLOUD_DAY: Color = Color(0.96, 0.97, 1.0)
const CLOUD_DUSK: Color = Color(1.0, 0.66, 0.44)
const CLOUD_NIGHT: Color = Color(0.13, 0.17, 0.26)
const CLOUD_SHADE_DAY: Color = Color(0.60, 0.67, 0.79)
const CLOUD_SHADE_NIGHT: Color = Color(0.05, 0.07, 0.12)
## Round 10 sky look: the dome's sun paint warms toward amber at the dusk band,
## the cloud drift speed is per tier (LOW paints none), and the dusk weight is
## pushed to the shader so the sun-side horizon wash and haze follow the clock.
const SUN_PAINT_DAY: Color = Color(1.0, 0.94, 0.80)
const SUN_PAINT_DUSK: Color = Color(1.0, 0.62, 0.32)
const CLOUD_SPEED: Dictionary = {
	QualityTierRef.LOW: 0.0,
	QualityTierRef.MEDIUM: 0.005,
	QualityTierRef.HIGH: 0.006,
}
const SKY_HAZE: float = 0.30

## Aerial perspective. Density is per METRE of view distance (exponential), so
## the value is tuned for a 20 km planet: at 1 km ~45% of the colour survives,
## at 6 km ~3%. That is what makes a 20 km globe read as air, and it is what
## hides the clipmap's LOD seam instead of letting it pop.
## Raised from 0.00035/0.00045/0.00055: at the old density a 300 m hill lost
## only 10% of its colour, so its silhouette met the sky as a hard edge. The
## near view stays clear (100 m: 92% visible at HIGH, the probe's floor is 90%).
const FOG_DENSITY: Dictionary = {
	QualityTierRef.LOW: 0.0010,
	QualityTierRef.MEDIUM: 0.0009,
	QualityTierRef.HIGH: 0.0008,
}
## How much the fog takes on the sky's own colour at distance (the "aerial
## perspective" flag): the honest default is strong, because a planet's air is
## lit by its sky.
const AERIAL_PERSPECTIVE: float = 0.55
const FOG_SKY_AFFECT: float = 0.35

## Exposure. FILMIC holds the highlights of a sunlit planet without clipping
## the white snowfields; white point 6 keeps the sun disc and speculars from
## blowing out to flat white.
## White point lowered from 6.0 and exposure lifted a touch: the filmic curve
## at 6.0 crushed the midtones, so the whole day frame read dark and cold.
const TONEMAP_WHITE: float = 5.4
const TONEMAP_EXPOSURE: float = 1.0

## --- T139: the real atmosphere -------------------------------------------------
## SkyLaw is the ONE author of the world's Environment: build_environment()
## writes the HIGH look from the constants below, apply()/apply_moon() drive the
## clock half (sky, fog, exposure, grade, moon) every frame. The old
## data/roots/world/environment.tres stub had no runtime reader (the runtime
## Environment was always built here) and T140 cut it as an orphan; nothing
## loads that path now.
## AgX holds the sunlit snow and the sun disc without the filmic curve's hard
## shoulder: white point and contrast are the AgX dials (ignored by FILMIC).
const TONEMAP_MODE: int = Environment.TONE_MAPPER_AGX
const AGX_WHITE: float = 16.0
const AGX_CONTRAST: float = 1.12
## Exposure follows the one clock: 1.12 at high day (AgX holds midtones a
## touch low against the old filmic curve), 1.2 at night so the moonlit ground
## stays readable without washing the sky.
const EXPOSURE_DAY: float = 1.12
const EXPOSURE_NIGHT: float = 1.2
## Light grade (brightness / contrast / saturation) on the rendered frame.
## AgX desaturates highlights; a small saturation lift keeps the meadow and
## the trail colours alive without tinting the whole world.
const GRADE_BRIGHTNESS: float = 1.0
const GRADE_CONTRAST: float = 1.04
const GRADE_SATURATION: float = 1.10

## Height fog: ground mist that pools in valleys and thins on the hill line
## (Godot's fog_height / fog_height_density, exponential fog mode). The height
## is in world Y metres of the globe's local frame (spawn plaza is y = 0).
## Distance fog still does the aerial perspective; height fog adds the low
## layer the eye reads as air near the ground. The density is a gentle low
## mist: at 0.008 a path 2.5 m below fog_height adds under 1% per 10 m, so
## the near view stays crisp and only hollows and sea-level distance soften.
const FOG_HEIGHT: Dictionary = {
	QualityTierRef.LOW: 2.0,
	QualityTierRef.MEDIUM: 2.5,
	QualityTierRef.HIGH: 3.0,
}
const FOG_HEIGHT_DENSITY: Dictionary = {
	QualityTierRef.LOW: 0.006,
	QualityTierRef.MEDIUM: 0.008,
	QualityTierRef.HIGH: 0.010,
}
## Fog warms toward the sun: the low sun scatters in the haze on its side.
const FOG_SUN_SCATTER: float = 0.12
## The fog's dusk light: the amber hour the physical sky paints near the
## horizon, so the far ridge sinks into warm air instead of cold blue.
const FOG_DUSK: Color = Color(0.86, 0.50, 0.30)

## The sun's arc: one day per phase, dawn east at 0.0, noon at 0.25 (high,
## tilted south), dusk west at 0.5, night below the horizon. The tilt is about
## the EAST-WEST axis, so the horizon crossings stay at phase 0.0 and 0.5.
const ARC_TILT_DEG: float = 28.0
## The sun light: energy and colour are the scattering's own story -- the
## floor and noon ceiling are unchanged from the old sun, the low sun loses
## energy and warms to amber as its light crosses more air.
const SUN_LIGHT_NIGHT: float = 0.18
const SUN_LIGHT_DAY: float = 1.20
const SUN_LIGHT_DAY_COLOR: Color = Color(1.0, 0.955, 0.87)
const SUN_LIGHT_LOW_COLOR: Color = Color(1.0, 0.60, 0.32)

## The moon's paint in the sky: a silver-blue halo and a broad lift on the
## moon's half of the night sky, driven by the same fill energy the moon light
## rides (a new moon keeps a floor, so the night sky is never dead black).
const MOON_SKY_COLOR: Color = Color(0.62, 0.72, 0.95)
const MOON_SKY_FLOOR: float = 0.22
const MOON_SKY_RAMP_HI: float = 0.45

## The sun's shadow footprint. The clipmap's near ring is ~180 m, so a 4-split
## cascade ending there spends every shadow texel where the player can see the
## ground; beyond it the terrain is a lit heightfield, which at that distance
## is indistinguishable. HIGH keeps that planet law; MEDIUM and LOW (a web
## client at 720-1080p, phones) end the far cascade sooner, so the shadow pass
## draws less of the view and the far cascades stay dense instead of covering
## sub-pixel shadows. One reader: `shadow_distance()`.
const SHADOW_MAX_DISTANCE: float = 180.0
const SHADOW_MAX_DISTANCE_MEDIUM: float = 120.0
const SHADOW_MAX_DISTANCE_LOW: float = 80.0
const SHADOW_SPLIT_1: float = 0.10
const SHADOW_SPLIT_2: float = 0.25
const SHADOW_SPLIT_3: float = 0.50
const SHADOW_BIAS: float = 0.03
const SHADOW_NORMAL_BIAS: float = 1.5
const SHADOW_BLUR: float = 1.0
const SHADOW_ATLAS_HIGH: int = 4096
const SHADOW_ATLAS_MEDIUM: int = 2048
const SHADOW_ATLAS_LOW: int = 1024


## The day factor in [0, 1]: 0 at deep night, 1 at high day. ONE curve, read by
## the background, the ambient, the sun light and the disc, so nothing drifts.
static func day_factor(phase: float) -> float:
	return clampf(sin(fposmod(phase, 1.0) * TAU) * 1.6 + 0.08, 0.0, 1.0)


## The dusk weight in [0, 1]: the amber band that fires mid-ramp only.
static func dusk_factor(day: float) -> float:
	return smoothstep(0.0, 0.45, day) * (1.0 - smoothstep(0.45, 0.95, day))


## The horizon colour at a phase: night blue -> day blue, warmed through dusk.
static func horizon_color(phase: float) -> Color:
	var day: float = day_factor(phase)
	var base: Color = NIGHT_BG.lerp(DAY_BG, day).lerp(DUSK_BG, dusk_factor(day) * 0.55)
	return base.lerp(DAY_HAZE, day * 0.15)


## The zenith colour at a phase (always deeper than the horizon).
static func zenith_color(phase: float) -> Color:
	var day: float = day_factor(phase)
	return ZENITH_NIGHT.lerp(ZENITH_DAY, day)


## Ambient energy at a phase.
static func ambient_energy(phase: float) -> float:
	return NIGHT_AMBIENT + (DAY_AMBIENT - NIGHT_AMBIENT) * day_factor(phase)


## The night weight in [0, 1]: 1 at deep night, 0 through the day.
static func night_factor(phase: float) -> float:
	return 1.0 - day_factor(phase)


## How much of the ambient comes from the SKY. 1.0 at high day (the sky is the
## world's light and the day path is untouched), 0.0 at deep night (the moon
## colour is the fill, because a night sky is a black sheet). Continuous in
## between, so dusk fades rather than switching source.
static func ambient_sky_contribution(phase: float) -> float:
	# T139: the window reaches higher than the old 0.35 so a low golden-hour sun
	# (day 0.38) blends toward the moon-blue fill instead of handing the ground
	# the full, now physically bright, twilight sky radiance; noon is still 1.0.
	return smoothstep(0.02, 0.55, day_factor(phase))


## The practical lamp's energy at a phase: exactly 0.0 through the day (a dark
## lamp costs nothing and changes nothing), ramping up as the night comes on.
static func lamp_energy(phase: float) -> float:
	var night: float = night_factor(phase)
	if night <= LAMP_RAMP_LO:
		return 0.0
	return LAMP_ENERGY * smoothstep(LAMP_RAMP_LO, LAMP_RAMP_HI, night)


## The directional fill's energy at a phase and a synodic phase fraction
## (0 = new moon, 1 = full). Exactly 0.0 through the day, and never 0.0 at
## night: the floor is what a new moon keeps.
static func moon_fill_energy(phase: float, lit_fraction: float) -> float:
	var night: float = night_factor(phase)
	if night <= 0.0:
		return 0.0
	var lit: float = clampf(lit_fraction, 0.0, 1.0)
	var shape: float = MOON_FILL_FLOOR + (1.0 - MOON_FILL_FLOOR) * lit
	return MOON_FILL_MAX * shape * smoothstep(0.0, FILL_RAMP_HI, night)


## The character fill light's basis for a camera frame: the camera's own
## orientation tilted BODY_FILL_PITCH_DEG downward, so the light shines where
## the camera looks (local -Z of a DirectionalLight3D) from slightly above.
static func body_fill_basis(cam_basis: Basis) -> Basis:
	return cam_basis.orthonormalized() * Basis(Vector3.RIGHT, -deg_to_rad(BODY_FILL_PITCH_DEG))


## The character fill's energy at a phase: day strength, a small floor at night
## (the moon fill and the lamp own the dark), smooth through dusk so it never
## pops. Never 0.0: a body must stay readable at every hour.
static func body_fill_energy(phase: float) -> float:
	var day: float = day_factor(phase)
	return BODY_FILL_NIGHT + (BODY_FILL_DAY - BODY_FILL_NIGHT) * smoothstep(0.0, 0.4, day)


## The character fill's colour at a phase: cool sky bounce by day, warmer as
## the dusk band fires.
static func body_fill_color(phase: float) -> Color:
	return BODY_FILL_COLOR.lerp(BODY_FILL_DUSK_COLOR, dusk_factor(day_factor(phase)))


## Configure a body fill light: the body layer only, no shadows, no second
## shadow pass. Built once by the world that owns the bodies.
static func configure_body_fill(light: DirectionalLight3D) -> void:
	if light == null:
		return
	light.name = "BodyFillLight"
	light.light_cull_mask = BodyFinishRef.BODY_LAYER
	light.shadow_enabled = false
	light.light_specular = 0.35


## Drive the body fill for a camera frame and a sky phase. Cheap and
## idempotent: energy, colour and basis only, safe per frame.
static func push_body_fill(light: DirectionalLight3D, cam_basis: Basis, phase: float) -> void:
	if light == null:
		return
	light.light_energy = body_fill_energy(phase)
	light.light_color = body_fill_color(phase)
	light.basis = body_fill_basis(cam_basis)


## A decorative omni lamp's useful reach IS its `omni_range` (attenuation is
## zero there); distance fade drops the lamp out of the clustered light list
## once the camera is past that reach instead of keeping every harbor, forge,
## portal and shrine lamp active world-wide (T097 idle lights). `begin_m` < 0
## uses the light's own range; `length_m` < 0 uses half the range. The output
## inside the range is untouched: the fade starts where attenuation reaches 0.
static func fade_omni(light: OmniLight3D, begin_m: float = -1.0, length_m: float = -1.0) -> void:
	if light == null:
		return
	var r: float = maxf(light.omni_range, 0.01)
	light.distance_fade_enabled = true
	light.distance_fade_begin = r if begin_m < 0.0 else begin_m
	light.distance_fade_length = (r * 0.5) if length_m < 0.0 else length_m


## The direction a lamp must TRAVEL to look like moonlight: from the moon in
## the sky (`moon_dir`, ground -> moon) down onto the world. Godot's
## DirectionalLight3D shines along its own local -Z, so the basis that carries
## the fill is the one whose +Z points AT the moon.
static func moon_fill_basis(moon_dir: Vector3) -> Basis:
	if moon_dir.length_squared() <= 0.000001:
		return Basis()
	return Basis.looking_at(-moon_dir.normalized(), Vector3.UP)


## Why the moon fill cannot point anywhere, BY NAME; "" when it can.
static func moon_fill_refusal(moon_dir: Vector3) -> String:
	if moon_dir.length_squared() <= 0.000001:
		return "no moon in the sky: the night fill has no direction to ride"
	return ""


## Why the night light cannot exist right now, BY NAME; "" when it can. The
## globe logs this once per distinct reason instead of lighting nothing quietly
## (a dark village must never look like a law that is working).
static func night_light_refusal(env: Environment, body: Node) -> String:
	if env == null:
		return "no environment: the sky law has no world to light"
	if body == null:
		return "no live body: the lamp has nothing to hang on"
	return ""


## The body's own bounds in BODY-LOCAL space (the body's origin is at the
## feet), merged from every MeshInstance3D under it. An empty AABB means the
## body draws nothing -- not that it stands at the origin.
static func body_bounds(body: Node3D) -> AABB:
	if body == null:
		return AABB()
	return _bounds_under(body, body)


## Recursive half of body_bounds. A degenerate box is skipped: a real mesh has
## volume, and an empty AABB is how the law says "nothing is drawn here".
static func _bounds_under(node: Node, body: Node3D) -> AABB:
	var out := AABB()
	var has := false
	if node is MeshInstance3D and node.mesh != null:
		var mi: MeshInstance3D = node
		var xf: Transform3D = body.global_transform.affine_inverse() * mi.global_transform
		out = _transformed_aabb(mi.get_aabb(), xf)
		has = out.size.length_squared() > 0.0
	for c in node.get_children():
		var b: AABB = _bounds_under(c, body)
		if b.size.length_squared() <= 0.0:
			continue
		if not has:
			out = b
			has = true
		else:
			out = out.merge(b)
	return out


## One box moved by one transform, corner by corner: the body can be yawed, and
## an axis-aligned box around a rotated mesh must be measured, not assumed.
static func _transformed_aabb(box: AABB, xf: Transform3D) -> AABB:
	var p0: Vector3 = box.position
	var p1: Vector3 = box.end
	var out := AABB(xf * p0, Vector3.ZERO)
	for i in range(8):
		var c := Vector3(
			p1.x if (i & 1) != 0 else p0.x,
			p1.y if (i & 2) != 0 else p0.y,
			p1.z if (i & 4) != 0 else p0.z)
		var w: Vector3 = xf * c
		out = out.expand(w)
	return out


## The lamp's body-local seat: above the body's measured top, on the camera side.
## A body that draws nothing gets the documented fallback -- never a position
## inside its own silhouette, which is what the black dome was.
static func lamp_offset(body: Node3D) -> Vector3:
	var b: AABB = body_bounds(body)
	if b.size.length_squared() <= 0.0:
		return Vector3(0.0, LAMP_FALLBACK_TOP_M, LAMP_BACK_M)
	return Vector3(0.0, b.end.y + LAMP_CLEAR_M, b.end.z + LAMP_BACK_M)


## Why the lamp's seat is a fallback, BY NAME; "" when the body was measured.
static func lamp_offset_refusal(body: Node3D) -> String:
	if body == null:
		return "no live body: the lamp has nothing to hang on"
	if body_bounds(body).size.length_squared() <= 0.0:
		return "no body meshes: the lamp uses the %.1f m fallback instead of measured bounds" % LAMP_FALLBACK_TOP_M
	return ""


## Build the world's Environment. Call once at world build; drive it with
## `apply()`/`apply_moon()`. Every call builds a fresh Environment with its own
## Sky and ShaderMaterial, so two worlds never share shader uniforms. The HIGH
## row is authored here in full (AgX + exposure, light grade, distance + height
## fog, glow, SSAO and SSIL); the cheaper bands take only the cuts their row
## names: fog density and height by tier, glow and grade off on LOW, SSAO and
## SSIL only on HIGH (Forward+; the web's Compatibility client never enables
## them).
static func build_environment(tier: String = "") -> Environment:
	var t: String = tier if not tier.is_empty() else QualityTierRef.id()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = authored_sky(t)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# The colour the sky-contribution blend falls back to at night; high day
	# keeps contribution 1.0, so this is the moon fill, not a day tint.
	e.ambient_light_color = MOON_AMBIENT
	e.ambient_light_sky_contribution = 1.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Tone curve: AgX holds the sunlit snowfield and the sun disc without the
	# filmic shoulder's cut. Exposure is pushed per frame (SkyLaw.apply).
	e.tonemap_mode = TONEMAP_MODE
	e.tonemap_white = TONEMAP_WHITE
	e.tonemap_exposure = EXPOSURE_DAY
	e.tonemap_agx_white = AGX_WHITE
	e.tonemap_agx_contrast = AGX_CONTRAST
	# Light grade: a small contrast and saturation lift (AgX is gentle).
	e.adjustment_enabled = true
	e.adjustment_brightness = GRADE_BRIGHTNESS
	e.adjustment_contrast = GRADE_CONTRAST
	e.adjustment_saturation = GRADE_SATURATION
	# Aerial perspective + height fog: the far clipmap ring fades into the sky
	# it sits under, and low ground mist pools below fog_height.
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_density = float(FOG_DENSITY.get(t, FOG_DENSITY[QualityTierRef.HIGH]))
	e.fog_light_color = fog_light_color(0.25)
	e.fog_light_energy = 1.0
	e.fog_aerial_perspective = AERIAL_PERSPECTIVE
	e.fog_sky_affect = FOG_SKY_AFFECT
	e.fog_height = float(FOG_HEIGHT.get(t, FOG_HEIGHT[QualityTierRef.HIGH]))
	e.fog_height_density = float(FOG_HEIGHT_DENSITY.get(t, FOG_HEIGHT_DENSITY[QualityTierRef.HIGH]))
	e.fog_sun_scatter = FOG_SUN_SCATTER
	if t != QualityTierRef.LOW:
		# Bloom: the sun, the moon and every emissive prop read as light rather
		# than as painted colour. Cheap (a few mip passes), so MEDIUM carries it.
		e.glow_enabled = true
		e.glow_intensity = 0.35
		e.glow_bloom = 0.04
		e.glow_hdr_threshold = 1.0
		e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	else:
		# LOW: no bloom and no grade pass.
		e.glow_enabled = false
		e.adjustment_enabled = false
	if t == QualityTierRef.HIGH:
		# Grounding: a rock or a trunk sits IN the terrain instead of on it.
		e.ssao_enabled = true
		e.ssao_radius = 1.6
		e.ssao_intensity = 1.8
		e.ssao_power = 1.5
		e.ssao_detail = 0.5
		e.ssao_horizon = 0.06
		e.ssao_light_affect = 0.12
		# SSIL: one bounce of indirect colour off the lit ground and walls, so
		# shade picks up the meadow instead of pure blue sky fill.
		e.ssil_enabled = true
		e.ssil_radius = 3.0
		e.ssil_intensity = 1.0
		e.ssil_sharpness = 0.98
		e.ssil_normal_rejection = 1.0
	# Seed the clock uniforms at noon so the built Environment carries concrete
	# values from frame zero (globe_world calls apply() on the same frame).
	apply(e, 0.25)
	return e


## THE LOCAL SKY FRAME (round 36): rows mapping world -> canonical local sky
## frame (x east, y local up, z south). The world's +Y is the planet's pole;
## on the globe the eye's local up is its radial direction, so a tangent view
## would see the sky's horizon band vertical and the ground half as a slab
## without this rotation. A zero/up-parallel direction keeps the identity.
static func sky_frame(up_dir: Vector3) -> Array:
	if up_dir.length_squared() <= 0.000001:
		return [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var up: Vector3 = up_dir.normalized()
	if absf(up.dot(Vector3.UP)) > 0.999:
		return [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var east: Vector3 = Vector3.UP.cross(up).normalized()
	var south: Vector3 = east.cross(up).normalized()
	return [east, up, south]


## Drive the environment for a sky phase. Cheap and idempotent: it only writes
## the colour/energy fields, never rebuilds the sky, so it is safe per frame.
## `up_dir` is the viewer's planet-local up (world radial from the planet
## centre); zero keeps the canonical identity for flat worlds and probes.
static func apply(e: Environment, phase: float, up_dir: Vector3 = Vector3.ZERO) -> void:
	if e == null:
		return
	var horizon: Color = horizon_color(phase)
	e.ambient_light_energy = ambient_energy(phase)
	# The night fill: the moon colour at night, the sky at day, one continuous
	# blend (the reason the village is not a field of black cutouts).
	e.ambient_light_color = MOON_AMBIENT
	e.ambient_light_sky_contribution = ambient_sky_contribution(phase)
	e.fog_light_color = fog_light_color(phase)
	e.tonemap_exposure = exposure_for(phase)
	if e.sky == null or e.sky.sky_material == null:
		return
	var mat = e.sky.sky_material
	if mat is ShaderMaterial:
		mat.set_shader_parameter("u_top_color", zenith_color(phase))
		mat.set_shader_parameter("u_horizon_color", horizon)
		# The below-horizon half of the dome: a dim lift of the horizon colour so
		# the ground disc never reads as a second, darker sky.
		mat.set_shader_parameter("u_ground_horizon_color", horizon.darkened(0.25))
		mat.set_shader_parameter("u_ground_bottom_color", horizon.darkened(GROUND_TINT))
		mat.set_shader_parameter("u_day", day_factor(phase))
		mat.set_shader_parameter("u_night", night_factor(phase))
		mat.set_shader_parameter("u_cloud_color", cloud_color(phase))
		mat.set_shader_parameter("u_cloud_shade", cloud_shade_color(phase))
		mat.set_shader_parameter("u_sun_color", sun_paint_color(phase))
		mat.set_shader_parameter("u_dusk", dusk_factor(day_factor(phase)))
		# One owner for the sun direction and the scattering weight (the shader
		# needs no clock of its own).
		mat.set_shader_parameter("u_sun_dir", sun_direction(phase))
		mat.set_shader_parameter("u_scatter", scatter_weight(phase))
		mat.set_shader_parameter("u_moon_color", MOON_SKY_COLOR)
		var frame: Array = sky_frame(up_dir)
		mat.set_shader_parameter("u_sky_x", frame[0])
		mat.set_shader_parameter("u_sky_y", frame[1])
		mat.set_shader_parameter("u_sky_z", frame[2])
	elif mat is ProceduralSkyMaterial:
		mat.sky_top_color = zenith_color(phase)
		mat.sky_horizon_color = horizon
		mat.ground_horizon_color = horizon.darkened(0.25)
		mat.ground_bottom_color = horizon.darkened(GROUND_TINT)


## The fog's light colour at a phase: day blue lifted toward the warm haze,
## dusk amber (matching the scattering horizon), night deep blue. Distance fog
## takes this colour at full aerial perspective, so the far ridge always meets
## air of the same hour as the sky behind it.
static func fog_light_color(phase: float) -> Color:
	var day: float = day_factor(phase)
	var base: Color = NIGHT_BG.lerp(DAY_BG, day)
	return base.lerp(FOG_DUSK, dusk_factor(day) * 0.72).lerp(DAY_HAZE, day * 0.2)


## Push the live moon into the sky: a silver-blue halo and a broad lift on the
## moon's half of the night sky, weighted by the same fill energy the moon
## light rides (`moon_fill_energy`), so the glow is brightest at full moon and
## still present at a new moon. A zero direction means no moon is up: the glow
## drops to 0 and the stars carry the night. Idempotent and cheap.
static func apply_moon(e: Environment, phase: float, moon_dir: Vector3, lit_fraction: float) -> void:
	if e == null or e.sky == null or not (e.sky.sky_material is ShaderMaterial):
		return
	var mat: ShaderMaterial = e.sky.sky_material
	if moon_dir.length_squared() <= 0.000001:
		mat.set_shader_parameter("u_moon_dir", Vector3.ZERO)
		mat.set_shader_parameter("u_moon_glow", 0.0)
		return
	mat.set_shader_parameter("u_moon_dir", moon_dir.normalized())
	mat.set_shader_parameter("u_moon_color", MOON_SKY_COLOR)
	mat.set_shader_parameter("u_moon_glow", moon_sky_glow(phase, lit_fraction))


## The moon's weight in the night sky in [0, 1]: filled by the moon's lit
## fraction with a floor at a new moon, and ramped in with the night weight.
static func moon_sky_glow(phase: float, lit_fraction: float) -> float:
	var lit: float = clampf(lit_fraction, 0.0, 1.0)
	var shape: float = MOON_SKY_FLOOR + (1.0 - MOON_SKY_FLOOR) * lit
	return shape * smoothstep(0.0, MOON_SKY_RAMP_HI, night_factor(phase))


## The sun's direction on its daily arc (unit vector, ground -> sun). One
## owner: SkySun rides it, the dome's scattering reads it, the moon's
## terminator reads it. Dawn east at phase 0.0, noon high at 0.25 (tilted
## south by ARC_TILT_DEG about the east-west axis, so the horizon crossings
## stay at 0.0 and 0.5), dusk west at 0.5, below the horizon at night.
static func sun_direction(phase: float) -> Vector3:
	var angle: float = fposmod(phase, 1.0) * TAU
	var tilt: float = deg_to_rad(ARC_TILT_DEG)
	return Vector3(cos(angle), sin(angle) * cos(tilt), sin(angle) * sin(tilt)).normalized()


## The sun's elevation in [-1, 1] at a phase (the y of sun_direction). 0 at
## dawn and dusk, cos(ARC_TILT_DEG) at noon, negative through the night.
static func sun_elevation(phase: float) -> float:
	return sin(fposmod(phase, 1.0) * TAU) * cos(deg_to_rad(ARC_TILT_DEG))


## How warm the sun's own light is at a phase: 1 at the horizon, 0 once it is
## well up. Drives both the sun light's colour and the sky's scattering weight.
static func sun_warmth(phase: float) -> float:
	return 1.0 - smoothstep(0.06, 0.62, sun_elevation(phase))


## The sun light's colour: near-white gold at noon, amber low over the
## horizon (the same extinction that reddens a sunset).
static func sun_light_color(phase: float) -> Color:
	return SUN_LIGHT_DAY_COLOR.lerp(SUN_LIGHT_LOW_COLOR, sun_warmth(phase) * 0.9)


## The sun light's energy at a phase: the old floor/ceiling, with the low-sun
## share trimmed by air mass so a golden hour is dimmer and warmer, not the
## same white key painted orange. Noon is exactly SUN_LIGHT_DAY, night floor.
static func sun_light_energy(phase: float) -> float:
	var day: float = day_factor(phase)
	var high: float = smoothstep(0.06, 0.62, sun_elevation(phase))
	# Low sun crosses far more air: at the horizon the key keeps 35% of its
	# altitude share (~41% at golden hour), so dusk reads as failing light.
	return SUN_LIGHT_NIGHT + (SUN_LIGHT_DAY - SUN_LIGHT_NIGHT) * day * (0.35 + 0.65 * high)


## How much of the dome is the physical scattering at a phase: 1 through day
## and golden hour, 0 by the time the sun is well under the horizon (then the
## painted night sky, stars and moon take over). Continuous, never a switch.
static func scatter_weight(phase: float) -> float:
	return smoothstep(-0.14, 0.04, sun_elevation(phase))


## Exposure at a phase: EXPOSURE_DAY at high day, lifted to EXPOSURE_NIGHT at
## deep night, smooth through dusk so nothing pops.
static func exposure_for(phase: float) -> float:
	return lerpf(EXPOSURE_NIGHT, EXPOSURE_DAY, smoothstep(0.0, 0.5, day_factor(phase)))


## Cloud paint at a phase: day white, dusk amber, night slate. The amber pass
## goes LAST and holds the night weight off, so a sunset cloud stays lit.
static func cloud_color(phase: float) -> Color:
	var day: float = day_factor(phase)
	var dusk: float = dusk_factor(day)
	var night: float = night_factor(phase) * (1.0 - dusk)
	return CLOUD_DAY.lerp(CLOUD_NIGHT, night * 0.92).lerp(CLOUD_DUSK, dusk * 0.85)


## Cloud underside at a phase.
static func cloud_shade_color(phase: float) -> Color:
	var day: float = day_factor(phase)
	var dusk: float = dusk_factor(day)
	return CLOUD_SHADE_DAY.lerp(CLOUD_SHADE_NIGHT, night_factor(phase) * (1.0 - dusk))


## The dome's sun paint at a phase: day gold warms toward amber as the dusk
## band fires (the disc itself is tinted by SkySun from the same dusk weight).
static func sun_paint_color(phase: float) -> Color:
	return SUN_PAINT_DAY.lerp(SUN_PAINT_DUSK, dusk_factor(day_factor(phase)) * 0.85)


## Cloud drift speed for a quality tier (LOW paints no clouds so it pays none).
static func cloud_speed(tier: String = "") -> float:
	var t: String = tier if not tier.is_empty() else QualityTierRef.id()
	return float(CLOUD_SPEED.get(t, CLOUD_SPEED[QualityTierRef.HIGH]))


## The sky dome: SkyLaw's own shader (scattering atmosphere, sun disc + halo,
## moon glow, drifting clouds, stars). The tier decides whether clouds exist at
## all; radiance is 256 because Godot's realtime sky path only supports that
## size.
## The radiance map is refreshed INCREMENTALLY across frames instead of being
## recomputed in full every frame (PROCESS_MODE_REALTIME): the day clock and the
## cloud drift move slowly, so ambient light and reflections still follow the
## sky while the per-frame sky cost drops.
static func authored_sky(tier: String = "") -> Sky:
	var t: String = tier if not tier.is_empty() else QualityTierRef.id()
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = SKY_SHADER
	mat.set_shader_parameter("u_clouds", float(CLOUD_COVERAGE.get(t, CLOUD_COVERAGE[QualityTierRef.HIGH])))
	mat.set_shader_parameter("u_cloud_speed", cloud_speed(t))
	mat.set_shader_parameter("u_sun_color", SUN_PAINT_DAY)
	mat.set_shader_parameter("u_dusk", 0.0)
	mat.set_shader_parameter("u_haze", SKY_HAZE)
	mat.set_shader_parameter("u_star_richness", 1.0)
	mat.set_shader_parameter("u_moon_dir", Vector3.ZERO)
	mat.set_shader_parameter("u_moon_glow", 0.0)
	sky.sky_material = mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	return sky


## The sun's shadow footprint for one tier, in metres: HIGH is the authored
## planet law, MEDIUM and LOW stop the far cascade sooner (see the constants).
static func shadow_distance(tier: String = "") -> float:
	var t: String = tier if not tier.is_empty() else QualityTierRef.id()
	match t:
		QualityTierRef.MEDIUM:
			return SHADOW_MAX_DISTANCE_MEDIUM
		QualityTierRef.LOW:
			return SHADOW_MAX_DISTANCE_LOW
	return SHADOW_MAX_DISTANCE


## Configure a sun light's shadows for a planet-scale clipmap. Without this the
## default 100 m cascade leaves every rock and trunk shadowless a stone's throw
## from the camera, and a 0 bias acne-stripes the terrain.
static func configure_sun(light: DirectionalLight3D, tier: String = "") -> void:
	if light == null:
		return
	var t: String = tier if not tier.is_empty() else QualityTierRef.id()
	light.shadow_enabled = t != QualityTierRef.LOW
	if not light.shadow_enabled:
		return
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = shadow_distance(t)
	light.directional_shadow_split_1 = SHADOW_SPLIT_1
	light.directional_shadow_split_2 = SHADOW_SPLIT_2
	light.directional_shadow_split_3 = SHADOW_SPLIT_3
	light.directional_shadow_blend_splits = true
	light.shadow_bias = SHADOW_BIAS
	light.shadow_normal_bias = SHADOW_NORMAL_BIAS
	light.shadow_blur = SHADOW_BLUR
	match t:
		QualityTierRef.HIGH:
			_set_directional_shadow_atlas(SHADOW_ATLAS_HIGH)
		QualityTierRef.MEDIUM:
			_set_directional_shadow_atlas(SHADOW_ATLAS_MEDIUM)
		_:
			_set_directional_shadow_atlas(SHADOW_ATLAS_LOW)


## The shadow atlas is a RENDERER-wide allocation, not a light property:
## `DirectionalLight3D` has no `directional_shadow_atlas_size` in Godot 4.7, so
## the previous assignment raised "Invalid assignment of property" on every sun
## build and the tier silently never changed the atlas. RenderingServer owns it,
## so the last sun configured wins -- which is what one sun per viewport means
## in practice. 16-bit depth keeps the far cascade out of acne.
static func _set_directional_shadow_atlas(px: int) -> void:
	RenderingServer.directional_shadow_atlas_set_size(px, true)
