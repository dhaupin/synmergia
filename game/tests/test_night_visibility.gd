## Smoke test: the night fill (round 33, THE PIXELS SAID THE NIGHT WAS BLACK).
##
## The first pixel play session (2026-12-08, 21:00 UTC) put a body in the Haven
## village and every structure rendered as a solid black cutout: the Environment
## took ALL its ambient from the sky (AMBIENT_SOURCE_SKY), so the night fill was
## NIGHT_BG (0.055) * NIGHT_AMBIENT (0.32) ~ 0.018 linear.
##
## This test pins the LAW, in numbers, on both sides of the clock:
##   - at high day the sky still owns the ambient (contribution exactly 1.0) and
##     the lamp is exactly 0.0 -- the daylight path is untouched;
##   - at deep night the moon colour owns it (contribution exactly 0.0) and the
##     fill is many times the old black-sky floor;
##   - dusk sits strictly between the two, so there is no pop;
##   - the lamp burns only at night, at the law's own reach, on the live body,
##     and a respawned body takes the SAME lamp.
##
## Run: godot --headless --path . --script res://tests/test_night_visibility.gd
extends SceneTree

const SkyLaw = preload("res://core/world/sky_law.gd")

## 0.25 = noon on the one sky clock, 0.75 = deep night, 0.5 = dusk.
const DAY_PHASE: float = 0.25
const NIGHT_PHASE: float = 0.75
const DUSK_PHASE: float = 0.5

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("--- NIGHT VISIBILITY TEST ---")
	_test_night_weight()
	_test_ambient_fill_law()
	_test_day_path_untouched()
	_test_lamp_law()
	_test_refusals_by_name()
	_test_lamp_seat_clears_the_body()
	_test_the_body_lamp()
	_test_moon_fill_law()
	_test_moon_fill_points_at_the_moon()
	_test_the_moon_light_node()
	_test_idle_lights()
	_finish()


## The night weight is the day curve upside down, and it never leaves [0, 1].
func _test_night_weight() -> void:
	var night: float = SkyLaw.night_factor(NIGHT_PHASE)
	_assert("deep night weighs %.3f (>= 0.99)" % night, night >= 0.99)
	_assert("deep night never exceeds 1.000 (%.3f)" % night, night <= 1.0)
	_assert("high day weighs 0.000 (%.3f)" % SkyLaw.night_factor(DAY_PHASE),
		SkyLaw.night_factor(DAY_PHASE) == 0.0)


## The fill's source: the moon colour at night, the sky at day, blended by one
## continuous value.
func _test_ambient_fill_law() -> void:
	var night_c: float = SkyLaw.ambient_sky_contribution(NIGHT_PHASE)
	var day_c: float = SkyLaw.ambient_sky_contribution(DAY_PHASE)
	var dusk_c: float = SkyLaw.ambient_sky_contribution(DUSK_PHASE)
	_assert("night ambient comes from the moon, not the sky (contribution %.3f)" % night_c,
		night_c == 0.0)
	_assert("day ambient comes from the sky (contribution %.3f)" % day_c, day_c == 1.0)
	_assert("dusk sits strictly between (%.3f)" % dusk_c, dusk_c > 0.0 and dusk_c < 1.0)
	# THE DEFECT, in one comparison: the old fill was the sky's own colour.
	var sky_only: float = SkyLaw.NIGHT_BG.r * SkyLaw.NIGHT_AMBIENT
	var moon_fill: float = SkyLaw.MOON_AMBIENT.r * SkyLaw.NIGHT_AMBIENT
	_assert("the old black-sky fill was %.4f linear (< 0.02, reads as black)" % sky_only,
		sky_only < 0.02)
	_assert("the moon fill is %.4f linear (>= 5x the sky floor)" % moon_fill,
		moon_fill >= 5.0 * sky_only)
	_assert("the moon fill clears 0.09 linear (%.4f)" % moon_fill, moon_fill > 0.09)


## The daylight path: build_environment and apply() leave the sky in charge.
func _test_day_path_untouched() -> void:
	var e: Environment = SkyLaw.build_environment("high")
	_assert("the environment starts sky-ambient", e.ambient_light_source == Environment.AMBIENT_SOURCE_SKY)
	_assert("the built environment keeps the sky at contribution 1.000",
		is_equal_approx(e.ambient_light_sky_contribution, 1.0))
	_assert("the built environment's fallback colour is the moon fill",
		e.ambient_light_color.is_equal_approx(SkyLaw.MOON_AMBIENT))
	SkyLaw.apply(e, DAY_PHASE)
	_assert("noon: the sky owns the ambient (%.3f)" % e.ambient_light_sky_contribution,
		is_equal_approx(e.ambient_light_sky_contribution, 1.0))
	_assert("noon: the ambient energy is the day energy (%.3f)" % e.ambient_light_energy,
		is_equal_approx(e.ambient_light_energy, SkyLaw.DAY_AMBIENT))
	SkyLaw.apply(e, NIGHT_PHASE)
	_assert("night: the moon owns the ambient (%.3f)" % e.ambient_light_sky_contribution,
		is_equal_approx(e.ambient_light_sky_contribution, 0.0))
	_assert("night: the ambient energy is the night energy (%.3f)" % e.ambient_light_energy,
		is_equal_approx(e.ambient_light_energy, SkyLaw.NIGHT_AMBIENT))
	e = null


## The practical light: dark all day, full at deep night, and a soft ramp at
## the edge (no snap).
func _test_lamp_law() -> void:
	_assert("the lamp is dark at noon (%.3f)" % SkyLaw.lamp_energy(DAY_PHASE),
		SkyLaw.lamp_energy(DAY_PHASE) == 0.0)
	var night_e: float = SkyLaw.lamp_energy(NIGHT_PHASE)
	_assert("the lamp burns at deep night (%.3f of %.1f)" % [night_e, SkyLaw.LAMP_ENERGY],
		night_e > 0.0 and night_e <= SkyLaw.LAMP_ENERGY)
	var ramp_e: float = SkyLaw.lamp_energy(0.02)
	_assert("the dusk ramp is softer than deep night (%.3f < %.3f)" % [ramp_e, night_e],
		ramp_e < night_e)
	_assert("the lamp reaches the law's own range (%.1f m)" % SkyLaw.LAMP_RANGE_M,
		SkyLaw.LAMP_RANGE_M >= 10.0 and SkyLaw.LAMP_RANGE_M <= 30.0)


## A light that cannot exist says why, by name.
func _test_refusals_by_name() -> void:
	var no_env: String = SkyLaw.night_light_refusal(null, null)
	var no_body: String = SkyLaw.night_light_refusal(SkyLaw.build_environment("high"), null)
	var ok_reason: String = SkyLaw.night_light_refusal(SkyLaw.build_environment("high"), Node3D.new())
	_assert("no environment is refused by name (%s)" % no_env, no_env.contains("environment"))
	_assert("no live body is refused by name (%s)" % no_body, no_body.contains("body"))
	_assert("a world and a body are lit (no reason: '%s')" % ok_reason, ok_reason.is_empty())


## THE BLACK DOME (round 34). Round 33 hung the lamp at (0, 1.4, 0), inside
## the body's own torso, so the merged 800x450 frame drew the player as a black
## dome while the plaza around it was lit. The seat is now MEASURED: above the
## body's top and on the camera side, outside its own bounds.
func _test_lamp_seat_clears_the_body() -> void:
	var body := CharacterBody3D.new()
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	# A 1.63 m body whose origin is at the feet, the globe's own convention.
	box.size = Vector3(0.5, 1.63, 0.3)
	mesh_inst.mesh = box
	mesh_inst.position = Vector3(0, 0.815, 0)
	body.add_child(mesh_inst)
	var bounds: AABB = SkyLaw.body_bounds(body)
	_assert("the body's own bounds are measured from its meshes (h %.2f m)" % bounds.size.y,
		absf(bounds.size.y - 1.63) < 0.01)
	var seat: Vector3 = SkyLaw.lamp_offset(body)
	_assert("the lamp sits ABOVE the body's top (%.2f > %.2f)" % [seat.y, bounds.end.y],
		seat.y > bounds.end.y)
	_assert("the lamp sits on the camera side of the body (%.2f > %.2f)" % [seat.z, bounds.end.z],
		seat.z > bounds.end.z)
	_assert("the lamp's seat is OUTSIDE the body's bounds (%s)" % str(seat),
		not bounds.has_point(seat))
	_assert("a measured body needs no fallback reason ('%s')" % SkyLaw.lamp_offset_refusal(body),
		SkyLaw.lamp_offset_refusal(body) == "")
	# A taller body must still clear itself: the law measures, it does not assume.
	box.size = Vector3(0.5, 1.8, 0.3)
	mesh_inst.position = Vector3(0, 0.9, 0)
	var tall_bounds: AABB = SkyLaw.body_bounds(body)
	var tall_seat: Vector3 = SkyLaw.lamp_offset(body)
	_assert("a 1.80 m body is cleared too (%.2f > %.2f)" % [tall_seat.y, tall_bounds.end.y],
		tall_seat.y > tall_bounds.end.y and not tall_bounds.has_point(tall_seat))
	# A body that draws nothing gets the DOCUMENTED fallback and says why.
	var bare := CharacterBody3D.new()
	var fallback: Vector3 = SkyLaw.lamp_offset(bare)
	var reason: String = SkyLaw.lamp_offset_refusal(bare)
	_assert("a meshless body keeps the documented fallback (%.2f m)" % fallback.y,
		is_equal_approx(fallback.y, SkyLaw.LAMP_FALLBACK_TOP_M))
	_assert("a meshless body refuses by name (%s)" % reason, reason.contains("meshes"))
	_assert("no body is refused by name (%s)" % SkyLaw.lamp_offset_refusal(null),
		SkyLaw.lamp_offset_refusal(null).contains("body"))
	body.free()
	bare.free()


## The globe hangs ONE lamp on the live body, at the law's seat, and a
## respawned body takes that same lamp instead of leaving a twin behind.
func _test_the_body_lamp() -> void:
	var world_script: GDScript = load("res://scenes/worlds/globe_world.gd")
	if world_script == null:
		_assert("globe_world.gd loads", false)
		return
	var world: Node = world_script.new()
	if world == null or not world.has_method("_night_lamp_for"):
		_assert("the world owns _night_lamp_for", false)
		if world != null:
			world.free()
		return
	var body := CharacterBody3D.new()
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 1.63, 0.3)
	mesh_inst.mesh = box
	mesh_inst.position = Vector3(0, 0.815, 0)
	body.add_child(mesh_inst)
	var lamp: OmniLight3D = world._night_lamp_for(body)
	_assert("the lamp hangs on the live body", lamp != null and lamp.get_parent() == body)
	if lamp == null:
		body.free()
		world.free()
		return
	_assert("the lamp burns the law's colour", lamp.light_color.is_equal_approx(SkyLaw.LAMP_COLOR))
	_assert("the lamp keeps the law's reach (%.1f m)" % lamp.omni_range,
		is_equal_approx(lamp.omni_range, SkyLaw.LAMP_RANGE_M))
	var bounds: AABB = SkyLaw.body_bounds(body)
	_assert("the lamp rides at the law's measured seat (y %.2f, z %.2f)" % [lamp.position.y, lamp.position.z],
		lamp.position.is_equal_approx(SkyLaw.lamp_offset(body)))
	_assert("the lamp the world built is outside the body (%s)" % str(lamp.position),
		not bounds.has_point(lamp.position))
	_assert("the lamp costs no shadow pass", lamp.shadow_enabled == false)
	var respawned := CharacterBody3D.new()
	var moved: OmniLight3D = world._night_lamp_for(respawned)
	_assert("a respawned body takes the SAME lamp", moved == lamp and lamp.get_parent() == respawned)
	var orphans := 0
	for c in body.get_children():
		if c is OmniLight3D:
			orphans += 1
	_assert("the old body holds no orphan light (found %d)" % orphans, orphans == 0)
	world.free()
	body.free()
	respawned.free()


## THE MOON FILL (round 37). The night had a lamp and no directional light, so
## a house wall facing the sky got only the flat ambient and read as a black
## shape (round 36 frame: whole-frame mean 20.9/255, walls 16-22 against grass
## 20.6). The moon's light existed but was a pure multiple of the synodic phase
## (exactly 0 at a new moon) -- this pins the floor and the ceiling.
func _test_moon_fill_law() -> void:
	_assert("the fill is exactly dark at noon (%.3f)" % SkyLaw.moon_fill_energy(DAY_PHASE, 1.0),
		SkyLaw.moon_fill_energy(DAY_PHASE, 1.0) == 0.0)
	var new_moon: float = SkyLaw.moon_fill_energy(NIGHT_PHASE, 0.0)
	var full_moon: float = SkyLaw.moon_fill_energy(NIGHT_PHASE, 1.0)
	var half_moon: float = SkyLaw.moon_fill_energy(NIGHT_PHASE, 0.5)
	_assert("a NEW moon still lights the village (%.3f > 0)" % new_moon, new_moon > 0.0)
	_assert("the new moon keeps the law's floor (%.3f == %.2f * %.2f)" % [new_moon, SkyLaw.MOON_FILL_MAX, SkyLaw.MOON_FILL_FLOOR],
		is_equal_approx(new_moon, SkyLaw.MOON_FILL_MAX * SkyLaw.MOON_FILL_FLOOR))
	_assert("a full moon reaches the ceiling (%.3f == %.2f)" % [full_moon, SkyLaw.MOON_FILL_MAX],
		is_equal_approx(full_moon, SkyLaw.MOON_FILL_MAX))
	_assert("the fill climbs with the lit fraction (%.3f < %.3f < %.3f)" % [new_moon, half_moon, full_moon],
		new_moon < half_moon and half_moon < full_moon)
	_assert("the full moon is never sun-strength (%.2f < 1.0)" % full_moon, full_moon < 1.0)
	# The ramp is the night weight's, not the moon's: a LOW night (phase 0.08,
	# night 0.15) is dimmer than deep night at the same full moon.
	var low_night: float = SkyLaw.night_factor(0.08)
	var ramp: float = SkyLaw.moon_fill_energy(0.08, 1.0)
	_assert("a low night (%.2f) ramps the fill in, not on (%.3f < %.3f)" % [low_night, ramp, full_moon],
		ramp > 0.0 and ramp < full_moon)


## The direction: the light must TRAVEL from the moon, i.e. its own -Z must be
## the moon direction reversed. Before this the rotation was never assigned and
## the fill shone down its default -Z whatever the moon was doing.
func _test_moon_fill_points_at_the_moon() -> void:
	var dir := Vector3(0.35, 0.82, -0.45).normalized()
	var basis: Basis = SkyLaw.moon_fill_basis(dir)
	_assert("the light's +Z points at the moon (%s)" % str(basis.z),
		basis.z.is_equal_approx(dir))
	_assert("so its -Z travels FROM the moon (%s)" % str(-basis.z),
		(-basis.z).is_equal_approx(-dir))
	var light := DirectionalLight3D.new()
	light.basis = basis
	_assert("a light with that basis shines down the moon's ray (%s)" % str(-light.basis.z),
		(-light.basis.z).is_equal_approx(-dir))
	light.free()
	_assert("a sky with no moon is refused by name (%s)" % SkyLaw.moon_fill_refusal(Vector3.ZERO),
		SkyLaw.moon_fill_refusal(Vector3.ZERO).contains("moon"))
	_assert("a real moon needs no refusal ('%s')" % SkyLaw.moon_fill_refusal(dir),
		SkyLaw.moon_fill_refusal(dir) == "")


## The node that carries the fill asks the law, carries its colour, and costs
## no shadow pass. Built explicitly (a node added during `_initialize` gets its
## NOTIFICATION_READY on the next frame, and this test is synchronous -- the
## first draft read an empty child list for exactly that reason).
func _test_the_moon_light_node() -> void:
	var script: GDScript = load("res://entities/sky_moon.gd")
	if script == null:
		_assert("sky_moon.gd loads", false)
		return
	var moon: Node3D = script.new()
	moon.call("_build_light")
	var light: DirectionalLight3D = moon.get_node_or_null("MoonLight") as DirectionalLight3D
	_assert("the moon node owns one MoonLight", light != null)
	if light == null:
		moon.free()
		return
	_assert("the fill burns the law's colour", light.light_color.is_equal_approx(SkyLaw.MOON_FILL_COLOR))
	_assert("the fill costs no shadow pass", light.shadow_enabled == false)
	_assert("the fill starts dark until the sky law answers", light.light_energy == 0.0)
	# Feed it a moon and deep night through its own door, then read the light.
	var dir := Vector3(0.2, 0.9, 0.3).normalized()
	moon.set("_moon_dir", dir)
	moon.call("_apply_phase_shading", NIGHT_PHASE)
	_assert("the node asks the law for the energy (%.3f)" % light.light_energy,
		is_equal_approx(light.light_energy, SkyLaw.moon_fill_energy(NIGHT_PHASE, 0.0)))
	_assert("the node rides the moon it was handed (%s)" % str(light.basis.z),
		light.basis.z.is_equal_approx(dir))
	# T097 idle lights: the fill leaves the active light list when the law says 0.
	_assert("night: the moon fill is visible", light.visible)
	moon.call("_apply_phase_shading", DAY_PHASE)
	_assert("noon: the moon fill is parked (visible false, energy 0.0)",
		not light.visible and light.light_energy == 0.0)
	moon.free()


## T097 idle lights: a zero-energy fill is parked, and every decorative omni
## fades out past its own range so it leaves the clustered light list.
func _test_idle_lights() -> void:
	var lamp := OmniLight3D.new()
	lamp.omni_range = 9.0
	SkyLaw.fade_omni(lamp)
	_assert("fade_omni turns distance fade on (begin %.1f, length %.1f)" % [lamp.distance_fade_begin, lamp.distance_fade_length],
		lamp.distance_fade_enabled and is_equal_approx(lamp.distance_fade_begin, 9.0) and is_equal_approx(lamp.distance_fade_length, 4.5))
	var plaza := OmniLight3D.new()
	plaza.omni_range = 70.0
	SkyLaw.fade_omni(plaza, 55.0, 20.0)
	_assert("fade_omni takes explicit begin and length (%.1f / %.1f)" % [plaza.distance_fade_begin, plaza.distance_fade_length],
		is_equal_approx(plaza.distance_fade_begin, 55.0) and is_equal_approx(plaza.distance_fade_length, 20.0))
	lamp.free()
	plaza.free()
	var sun_script: GDScript = load("res://entities/sky_sun.gd")
	if sun_script == null:
		return
	var sun: Node3D = sun_script.new()
	sun.call("_build_light")
	var bounce: DirectionalLight3D = sun.get_node_or_null("BounceLight") as DirectionalLight3D
	_assert("the bounce fill starts parked (energy 0.0, visible false)",
		bounce != null and bounce.light_energy == 0.0 and not bounce.visible)
	sun.free()


func _assert(name: String, cond: bool) -> void:
	if cond:
		_pass += 1
		print("  PASS: " + name)
	else:
		_fail += 1
		print("  FAIL: " + name)


func _finish() -> void:
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
