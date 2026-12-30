## SkySun -- the playable world's sun (play-day feedback #8).
## PLACEHOLDER GEOMETRY, HONEST CLOCK: the disc hangs where the sky
## clock says the sun is, so direction sense works today and the
## end-game sun replaces the disc without changing the math.
##
## Sky principles this hooks into (the one-clock law):
##   - Position is a PURE FUNCTION of SignService.sky_epoch_days()
##     (the same epoch the moon orbits, the windows open on, and the
##     Deep Root's glow tides read). No per-frame accumulation, no
##     drift, admin time-travel moves the sun.
##   - One arc per day: phase 0.0 = dawn (east horizon), 0.25 = noon
##     (overhead), 0.5 = dusk (west horizon), night below. The arc
##     plane is tilted so the noon sun sits south of overhead -- a
##     shadow-bearing direction, like every compass world expects.
##   - The DirectionalLight tracks the disc and dims to moonless-night
##     floor at night; the disc's emission fades with it.
##
## The disc is a small sphere at fixed distance on the current
## direction (never a skybox: it must parallax like a real body --
## the same reason the moon's earthrise is a ParentSky disc).
##
## Autoloads resolve lazily (script-mode safe). Tabs, no class_name.
extends Node3D

const SUN_DISTANCE: float = 260.0
const SkyLaw = preload("res://core/world/sky_law.gd")
# Clarity pass (the "sun isn't clear" report): 9 m at 260 m distances
# ~2 deg -- a coin. 14 m reads as an unmistakable sky-body (3.1 deg,
# ~6x the real sun, the same honesty trade the moon disc already
# declared). Emission already saturates the disc at midday.
const SUN_RADIUS: float = 14.0
## Round 10 halo: a soft additive corona billboard around the disc (about 2.6x
## the disc radius) so the sun reads as a light source, not a painted coin.
const SUN_HALO_RADIUS: float = 36.0
## Arc tilt: degrees the sun's daily plane tips south of zenith. The law owns
## the arc now (SkyLaw.sun_direction); this is the old constant's name kept as
## an alias for readers of this file.
const ARC_TILT_DEG: float = SkyLaw.ARC_TILT_DEG
## Ambient floor at deep night (never pure black; the Concord sky
## glows faintly -- prd-psy: the sky is machinery, not void).
const NIGHT_LIGHT_ENERGY: float = SkyLaw.SUN_LIGHT_NIGHT
const DAY_LIGHT_ENERGY: float = SkyLaw.SUN_LIGHT_DAY
## WARM BOUNCE FILL: the sun sits near overhead at noon, so a steep hillside
## facing away from its slight horizontal offset got no sun term at all and
## read as a dark cold wall. A shadowless warm light from the side opposite
## the sun stands in for light bounced off the ground and the far slope; it
## fades to zero at night so the night law is unchanged.
const BOUNCE_ENERGY: float = 0.22
const BOUNCE_COLOR: Color = Color(1.0, 0.84, 0.66)

var _disc: MeshInstance3D = null
var _disc_mat: StandardMaterial3D = null
var _halo: MeshInstance3D = null
var _halo_mat: StandardMaterial3D = null
var _light: DirectionalLight3D = null
var _bounce: DirectionalLight3D = null
var _sun_dir: Vector3 = Vector3(0, 1, 0)


func _ready() -> void:
	_build_disc()
	_build_light()


func _process(_delta: float) -> void:
	var phase := _day_phase()
	_sun_dir = _direction_for_phase(phase)
	# CELESTIAL FRAME: the disc is "infinitely far" -- at planet scale
	# (floating origin) the world slides under the player, and a disc
	# fixed to the world origin swung across the sky with every step
	# (round-5: "the sun is tracking across the sky like the planet is
	# still 100"). The parent scene re-anchors this node under the
	# PLAYER (it re-parents/re-positions at build time); the disc rides
	# the direction at fixed distance from the PLAYER, so the sun is
	# stable the way a real star is.
	position = _sun_dir * SUN_DISTANCE
	if _disc_mat != null:
		# Day factor: smooth dawn/dusk ramp (phase distance from the
		# horizon). 1.0 at high day, 0.0 through the night half.
		var day := clampf(sin(phase * TAU) * 1.6 + 0.08, 0.0, 1.0)
		# THE NIGHT GHOST LAW (web round 18): below the horizon the disc
		# still rendered at its emission floor — at night the player saw
		# a glowing ball stuck to the ground in the dark ("terrain moon").
		# A real sun stops existing for the walk when it is under the
		# horizon: same law the moon uses (_disc.visible = dir above
		# ground). Fade the disc out as the arc dips below the horizon
		# plane (y <= -0.06: dawn/dusk ramps keep the rise/set visible).
		_disc.visible = _sun_dir.y > -0.06
		# Round 10 paint: day gold warms to amber through the dusk band (the
		# same dusk weight the sky dome's horizon wash reads).
		var dusk: float = SkyLaw.dusk_factor(day)
		var paint: Color = SkyLaw.SUN_PAINT_DAY.lerp(SkyLaw.SUN_PAINT_DUSK, dusk * 0.9)
		_disc_mat.albedo_color = paint
		_disc_mat.emission = paint
		_disc_mat.emission_energy_multiplier = 0.4 + 3.2 * day
		if _halo != null and _halo_mat != null:
			_halo.visible = _disc.visible
			var hcol: Color = paint.lerp(SkyLaw.SUN_PAINT_DUSK, 0.30)
			_halo_mat.albedo_color = Color(hcol.r, hcol.g, hcol.b,
				clampf(0.42 + 0.22 * day + 0.26 * dusk, 0.0, 0.95))
			var hs: float = 1.0 + 0.35 * dusk
			_halo.scale = Vector3(hs, hs, hs)
	if _light != null:
		_light.position = global_position + _sun_dir * SUN_DISTANCE
		_light.look_at_from_position(_light.position, global_position, Vector3.UP)
		# T139: the light's energy and colour are the scattering law's: the old
		# day curve, warmed to amber and trimmed as the sun crosses more air.
		_light.light_energy = SkyLaw.sun_light_energy(phase)
		_light.light_color = SkyLaw.sun_light_color(phase)
	if _bounce != null:
		var day_b := clampf(sin(phase * TAU) * 1.6 + 0.08, 0.0, 1.0)
		var bounce_energy: float = BOUNCE_ENERGY * day_b
		_bounce.light_energy = bounce_energy
		# Parked at night: a zero-energy fill has no reason to stay in the
		# active light list (T097 idle lights).
		_bounce.visible = bounce_energy > 0.0
		var travel := Vector3(-_sun_dir.x, -0.35, -_sun_dir.z)
		if travel.length_squared() > 0.0001:
			_bounce.basis = Basis.looking_at(travel.normalized(), Vector3.UP)


## The sun's current direction (unit vector). Exposed for the minimap
## compass and any future shadow-caster alignment.
func sun_direction() -> Vector3:
	return _sun_dir


## Day phase in [0, 1): 0 = dawn, 0.25 = noon, 0.5 = dusk. The Concord
## epoch's fractional part IS the phase (one sky day = one rotation);
## admin time travel and test clocks move the sun with the calendar.
func _day_phase() -> float:
	return fposmod(_epoch_days(), 1.0)


## Direction on the daily arc: the law owns it (SkyLaw.sun_direction: dawn
## east at phase 0.0, noon high and south-tilted at 0.25, dusk west at 0.5),
## so the disc, the dome's scattering and the moon's terminator share one arc.
func _direction_for_phase(phase: float) -> Vector3:
	return SkyLaw.sun_direction(phase)


func _epoch_days() -> float:
	var svc = get_node_or_null("/root/SignService")
	if svc != null and svc.has_method("sky_epoch_days"):
		return svc.sky_epoch_days()
	return float(Time.get_unix_time_from_system()) / 86400.0


func _build_disc() -> void:
	_disc = MeshInstance3D.new()
	_disc.name = "SunDisc"
	var mesh := SphereMesh.new()
	mesh.radius = SUN_RADIUS
	mesh.height = SUN_RADIUS * 2.0
	# T099: the distant sun disc: 24x12 (624 tris, was 4,224).
	mesh.radial_segments = 24
	mesh.rings = 12
	_disc_mat = StandardMaterial3D.new()
	_disc_mat.albedo_color = Color(1.0, 0.92, 0.7)
	_disc_mat.emission_enabled = true
	_disc_mat.emission = Color(1.0, 0.88, 0.55)
	_disc_mat.emission_energy_multiplier = 3.0
	_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = _disc_mat
	_disc.mesh = mesh
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_disc)
	_build_halo()


## The halo: a radial-falloff billboard in additive blend, parented to the
## disc so it rides the same celestial anchor and hides with the night ghost.
func _build_halo() -> void:
	if _disc == null or _disc.get_node_or_null("SunHalo") != null:
		return
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.16, 0.42, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 0.97, 0.90, 0.70),
		Color(1.0, 0.90, 0.74, 0.34), Color(1.0, 0.82, 0.60, 0.12),
		Color(1.0, 0.78, 0.55, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 128
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	_halo_mat = StandardMaterial3D.new()
	_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_halo_mat.billboard_keep_scale = true
	_halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_halo_mat.disable_receive_shadows = true
	_halo_mat.albedo_texture = tex
	_halo_mat.albedo_color = Color(1.0, 0.86, 0.62, 0.55)
	var quad := QuadMesh.new()
	quad.size = Vector2(SUN_HALO_RADIUS * 2.0, SUN_HALO_RADIUS * 2.0)
	quad.material = _halo_mat
	_halo = MeshInstance3D.new()
	_halo.name = "SunHalo"
	_halo.mesh = quad
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.add_child(_halo)


func _build_light() -> void:
	_light = DirectionalLight3D.new()
	_light.name = "SunLight"
	_light.light_color = SkyLaw.SUN_LIGHT_DAY_COLOR
	_light.light_energy = DAY_LIGHT_ENERGY
	# The shadow footprint is a PLANET law, not a per-light guess: the
	# default 100 m cascade leaves every rock and trunk shadowless a stone's
	# throw from the camera. SkyLaw owns the cascades, bias and atlas size.
	SkyLaw.configure_sun(_light)
	add_child(_light)
	# The warm bounce fill: no shadows, no specular, no second sun in the sky.
	_bounce = DirectionalLight3D.new()
	_bounce.name = "BounceLight"
	_bounce.light_color = BOUNCE_COLOR
	_bounce.light_energy = 0.0
	_bounce.visible = false
	_bounce.light_specular = 0.0
	_bounce.shadow_enabled = false
	_bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(_bounce)
