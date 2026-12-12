## test_marker_night_floor -- a marker's BODY must read at night.
##
## Measured 2026-12-11 on the shipped local build at 21:04 UTC: the sky clock
## follows real time, so the spawn frame is deep night, and the nexus moon
## gate's 4.4 m slab (albedo 0.42, 0.44, 0.5) rendered at (4, 11, 28) while
## its own strip read (89, 102, 137) -- a black slab with a floating light
## bar. The strip was emissive; the body was not.
##
## This gate pins the one floor (MarkerMaterial), the one clock, and the
## wiring of every marker prop to both. Its negative controls are a plain
## StandardMaterial3D and a deliberately black body.
extends SceneTree

const MarkerMaterial = preload("res://core/world/marker_material.gd")

## Deep night: sin(phase * TAU) is -1, so SkyLaw.day_factor clamps to 0.
const DEEP_NIGHT := 0.75
## High day: sin is 1, so day_factor clamps to 1 and the floor must be zero.
const NOON := 0.25
## Twilight, between the two.
const TWILIGHT := 0.45

const MARKER_SCRIPTS: Array = [
	"res://entities/ancient_door.gd",
	"res://entities/moon_gate.gd",
	"res://entities/concord_stone.gd",
]

var _fails: int = 0


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("marker night floor:")
	_material_leg()
	_energy_leg()
	_clock_leg()
	_wiring_leg()
	print("test_marker_night_floor: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


## The body material: the authored look is kept, the floor is its own tint,
## and a day frame is untouched.
func _material_leg() -> void:
	var albedo := Color(0.42, 0.44, 0.5, 1)
	var mat := MarkerMaterial.build(albedo, 0.7, 0.35)
	_ok("M1 the body keeps its authored albedo", mat.albedo_color == albedo, str(mat.albedo_color))
	_ok("M2 the body keeps roughness", is_equal_approx(mat.roughness, 0.7), str(mat.roughness))
	_ok("M2b a marker body is stone, not metal (the authored 0.35 is clamped)",
		mat.metallic <= MarkerMaterial.MAX_METALLIC + 0.001, str(mat.metallic))
	_ok("M3 the floor is enabled", mat.emission_enabled)
	_ok("M4 the floor is a TINT OF THE BODY, not a second colour",
		mat.emission.r == albedo.r and mat.emission.g == albedo.g and mat.emission.b == albedo.b,
		str(mat.emission))
	_ok("M5 a freshly built body emits nothing (a day frame is unchanged)",
		is_zero_approx(mat.emission_energy_multiplier), str(mat.emission_energy_multiplier))
	_ok("M6 the body carries a night read", MarkerMaterial.has_night_floor(mat))

	# Negative controls: the predicate must be able to fail.
	var plain := StandardMaterial3D.new()
	_ok("M7 NEG a plain material has no night read", not MarkerMaterial.has_night_floor(plain))
	var black := MarkerMaterial.build(Color(0.01, 0.01, 0.01, 1), 1.0)
	_ok("M8 NEG a black body is refused (a floor cannot rescue it)",
		not MarkerMaterial.has_night_floor(black), str(black.emission))
	_ok("M9 NEG no material does not carry a floor", not MarkerMaterial.has_night_floor(null))
	# The clamp is the cause of the day-time dark slab: metal with no reflection
	# source renders black in ANY light, so a 0.9 request must not survive.
	var chrome := MarkerMaterial.build(Color(0.8, 0.8, 0.8, 1), 0.2, 0.9)
	_ok("M10 NEG a metallic request cannot make a black body",
		chrome.metallic <= MarkerMaterial.MAX_METALLIC + 0.001, str(chrome.metallic))


## The floor's strength: zero by day, the full gain at deep night, and
## monotonic through dusk.
func _energy_leg() -> void:
	_ok("E1 deep night is the full gain",
		is_equal_approx(MarkerMaterial.night_energy(DEEP_NIGHT), MarkerMaterial.NIGHT_FLOOR_GAIN),
		str(MarkerMaterial.night_energy(DEEP_NIGHT)))
	_ok("E2 high day is exactly zero", is_zero_approx(MarkerMaterial.night_energy(NOON)),
		str(MarkerMaterial.night_energy(NOON)))
	var dusk: float = MarkerMaterial.night_energy(TWILIGHT)
	var night: float = MarkerMaterial.night_energy(DEEP_NIGHT)
	_ok("E3 dusk sits between day and night", dusk > 0.0 and dusk < night,
		"dusk %.4f night %.4f" % [dusk, night])
	var mat := MarkerMaterial.build(Color(0.3, 0.3, 0.3, 1), 0.9)
	MarkerMaterial.push_night(mat, DEEP_NIGHT)
	_ok("E4 push_night raises the body at deep night", mat.emission_energy_multiplier > 0.0,
		str(mat.emission_energy_multiplier))
	MarkerMaterial.push_night(mat, NOON)
	_ok("E5 push_night clears it by day", is_zero_approx(mat.emission_energy_multiplier),
		str(mat.emission_energy_multiplier))
	MarkerMaterial.push_night(null, DEEP_NIGHT)
	_ok("E6 push_night on a null body is a no-op", true)


## One clock: the marker phase is the epoch SkyLaw's ramps already read.
func _clock_leg() -> void:
	var phase: float = MarkerMaterial.sky_phase()
	_ok("C1 the sky phase is a fraction of a day", phase >= 0.0 and phase < 1.0, "%.6f" % phase)
	var svc: Node = root.get_node_or_null("SignService")
	if svc != null and svc.has_method("sky_epoch_days"):
		var epoch: float = float(svc.sky_epoch_days())
		_ok("C2 the marker clock is SignService's epoch",
			is_equal_approx(phase, fposmod(epoch, 1.0)), "%.6f vs %.6f" % [phase, fposmod(epoch, 1.0)])
	else:
		print("  skip  C2 SignService is absent (no epoch to compare)")


## Every marker prop builds its body through the floor and pushes it per
## frame, and the atmosphere reads the same clock function.
func _wiring_leg() -> void:
	for path in MARKER_SCRIPTS:
		var text: String = _read(path)
		_ok("W1 %s builds its body through MarkerMaterial.build" % path.get_file(),
			text.contains("MarkerMaterial.build("))
		_ok("W2 %s pushes the floor every frame" % path.get_file(),
			text.contains("MarkerMaterial.push_night("))
		_ok("W3 %s no longer hand-builds its body material" % path.get_file(),
			not text.contains("slab_mat") and not text.contains("mono_mat"))
	var globe: String = _read("res://scenes/worlds/globe_world.gd")
	_ok("W4 the atmosphere reads the SAME phase function",
		globe.contains("MarkerMaterial.sky_phase("))


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()
