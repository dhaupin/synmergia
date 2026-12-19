## test_hydro_sea_gate.gd -- the standing-water law never fills the sea.
##
## Round 13: `hydro_water_surface` reported the water table even where the
## carved ground was at or below the sea line. In the open ocean the wet
## climate lifts that table up to ~19 m above the sea, so the clipmap drew a
## flat standing-water sheet 11 m ABOVE the ocean around the Sun Pans (seen
## from the atoll rim as a pale "picket fence" band at the horizon).
##
##   H1  no standing-water surface over submerged ground: any direction whose
##       carved ground is at/below the sea reports -1e9 (no sheet), across a
##       planet-wide sweep and the ocean ring around the Sun Pans;
##   H2  the gate does not kill real inland water: an above-sea wet direction
##       (ground above the sea, sheet above the ground) still resolves;
##   H3  the atoll's ocean ring: before the gate the 580..600 m ring around
##       the Sun Pans returned a surface at ~15.3 m; now every submerged
##       sample returns none.
## Run: godot --headless --path . --script res://tests/test_hydro_sea_gate.gd
extends SceneTree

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
	var TG = load("res://scenes/worlds/terrain_gen.gd")
	var sb: PackedByteArray = TG.world_seed_bytes()
	var sea: float = TG.sea_level(sb)

	# H1: planet-wide sweep.
	var submerged: int = 0
	var bad: int = 0
	var land_wet: int = 0
	var worst_bad_h: float = 0.0
	for i in range(600):
		var th: float = TAU * float(i) * 0.61803398875
		var ph: float = asin(-1.0 + 2.0 * fposmod(float(i) * 0.7548776662, 1.0))
		var d: Vector3 = Vector3(cos(ph) * cos(th), sin(ph), cos(ph) * sin(th)).normalized()
		var h: float = TG.terrain_height(d, sb)
		var ws: float = TG.hydro_water_surface(d, sb)
		if h <= sea:
			submerged += 1
			if ws > -1.0e8:
				bad += 1
				worst_bad_h = maxf(worst_bad_h, ws)
		elif ws > -1.0e8 and ws > h + 0.35:
			land_wet += 1
	_check("H1 submerged ground never reports a standing-water surface (%d under sea, %d bad, worst %.2f m)" % [submerged, bad, worst_bad_h],
		submerged > 0 and bad == 0)

	# H2: real inland water survives the gate.
	var wet_found: int = 0
	for i in range(600):
		var th2: float = TAU * float(i) * 0.61803398875
		var ph2: float = asin(-1.0 + 2.0 * fposmod(float(i) * 0.7548776662, 1.0))
		var d2: Vector3 = Vector3(cos(ph2) * cos(th2), sin(ph2), cos(ph2) * sin(th2)).normalized()
		var h2: float = TG.terrain_height(d2, sb)
		var ws2: float = TG.hydro_water_surface(d2, sb)
		if h2 > sea and ws2 > -1.0e8 and ws2 > h2 + 0.35 and ws2 > sea:
			wet_found += 1
	_check("H2 above-sea standing water still resolves (land wet samples %d, land wet or dry count %d)" % [land_wet, wet_found],
		wet_found > 0)

	# H3: the ocean ring around the Sun Pans (the observed 15.3 m sheet).
	var pans: Vector3 = TG.sun_pans_dir().normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(pans).normalized()
	var n2: Vector3 = pans.cross(east).normalized()
	var ring_n: int = 0
	var ring_bad: int = 0
	var ring_ws_max: float = -1.0e9
	for di in range(29, 31):
		var dist: float = float(di) * 20.0
		for k in range(48):
			var ang: float = TAU * float(k) / 48.0
			var side: Vector3 = east * cos(ang) + n2 * sin(ang)
			var d3: Vector3 = (pans + side * (dist / 20000.0)).normalized()
			var h3: float = TG.terrain_height(d3, sb)
			if h3 > sea:
				continue
			ring_n += 1
			var ws3: float = TG.hydro_water_surface(d3, sb)
			ring_ws_max = maxf(ring_ws_max, ws3)
			if ws3 > -1.0e8:
				ring_bad += 1
	_check("H3 the Sun Pans ocean ring reports no standing water (%d submerged samples, %d bad, max ws %.1f)" % [ring_n, ring_bad, ring_ws_max],
		ring_n > 0 and ring_bad == 0)

	print("test_hydro_sea_gate: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
