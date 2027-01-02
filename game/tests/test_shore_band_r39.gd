## test_shore_band_r39.gd -- the wet shore band is metres along the ground.
##
## Round 39: the cove's beach is a flat shelf ~0.9 m above the sea line and
## ~30 m wide. The terrain splat shader measured its wet sand band, foam
## lace and surf lip in HEIGHT above the sea (u_shore_wet_m 1.8 m, foam 0.45
## m), so on that level shelf the whole terrace fell inside the band and
## read as one pale lapping sheet tens of metres deep (the round 39 eye-level
## frames). The height contour became a broad painted ribbon.
##
##   S1  the shore wet-zone law is in the shader: the height above the sea is
##       turned into the run along the ground on the local slope (`slope` is
##       1 - cos(theta)), and the wet band, foam line and surf lip all read
##       that run (shore_m), not the height; the dry beach strip stays a
##       height band;
##   S2  geometry: along sixteen transects at the cove, measure the wet-band
##       run from the waterline under the old height law and under the new
##       shore-run law. On this terrain the old law paints a mean 52.7 m /
##       worst 87 m band; the new law gives a mean 4.1 m / worst 8 m band.
## Run: godot --headless --path . --script res://tests/test_shore_band_r39.gd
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


func _smooth(e0: float, e1: float, x: float) -> float:
	var t: float = clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _run() -> void:
	var shader: String = FileAccess.get_file_as_string("res://data/shaders/terrain_splat.gdshader")
	var cm_src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_clipmap.gd")
	var nc_src: String = FileAccess.get_file_as_string("res://tests/test_clipmap_near_cover.gd")
	_check("S1 shore wet-zone law present: the height above the sea becomes the ground run on the local slope",
		shader.contains("float shore_cos = 1.0 - slope;")
		and shader.contains("float shore_tan = max(sqrt(max(2.0 * slope - slope * slope, 0.0)) / max(shore_cos, 0.05), 0.02);")
		and shader.contains("float shore_m = above / shore_tan;"))
	_check("S1 wet band, foam line and surf lip read the ground run (shore_m), not the height",
		shader.contains("float wet_band = (1.0 - smoothstep(0.0, band_top, shore_m)) * smoothstep(-0.06, 0.10, above) * u_shore_mix * shore_dry;")
		and shader.contains("float foam_band = (1.0 - smoothstep(0.0, foam_top, abs(shore_m - foam_top * 0.35))) * (1.0 - smoothstep(0.06, 0.22, slope));")
		and shader.contains("float surf_lip = (1.0 - smoothstep(0.0, 0.20 + 0.10 * lap, shore_m)) * smoothstep(-0.07, 0.015, above);")
		and shader.contains("if (above > -0.10 && shore_m < u_shore_wet_m * 1.4) {"))
	_check("S1 the dry beach strip stays a height band above the wet zone",
		shader.contains("(1.0 - smoothstep(u_beach_strip_m * 0.50, u_beach_strip_m, above)) * smoothstep(-0.20, 0.02, above)"))
	_check("S1 clipmap: an all-sea ring adds no empty ground surface (r38 close-out)",
		cm_src.contains("var has_ground: bool = ga.size() > Mesh.ARRAY_VERTEX and ga[Mesh.ARRAY_VERTEX] != null \\")
		and cm_src.contains("if has_ground:")
		and cm_src.contains("_ring_tris[level] = int((gv_count as PackedVector3Array).size()) / 3 if gv_count != null else 0"))
	_check("S1 near-cover test skips a mesh surface with no vertex array (an all-sea ring draws nothing)",
		nc_src.contains("if arr[Mesh.ARRAY_VERTEX] == null:") and nc_src.contains("if arr3[Mesh.ARRAY_VERTEX] == null:"))

	# S2 geometry: sixteen transects at the cove, 1 m steps from -140 to +140 m.
	var TG = load("res://scenes/worlds/terrain_gen.gd")
	var sb: PackedByteArray = TG.world_seed_bytes()
	var a: Vector3 = Vector3(19970.71, 1214.704, 0.0).normalized()
	var R: float = 20000.0
	var east: Vector3 = Vector3(0, 1, 0).cross(a).normalized()
	var north: Vector3 = a.cross(east).normalized()
	var sea: float = TG.sea_level(sb)
	var worst_b: float = 0.0
	var worst_a: float = 0.0
	var sum_b: float = 0.0
	var sum_a: float = 0.0
	var n: int = 0
	for step in range(16):
		var ang: float = TAU * float(step) / 16.0
		var tan_v: Vector3 = east * cos(ang) + north * sin(ang)
		var h_at: Array = []
		for m in range(-140, 141):
			var d: Vector3 = (a + tan_v * (float(m) / R)).normalized()
			h_at.append(float(TG.terrain_height(d, sb)) - sea)
		var run_b: float = 0.0
		var run_a: float = 0.0
		var crossed: bool = false
		var prev_h: float = 99.0
		for i in range(1, h_at.size() - 1):
			var above: float = float(h_at[i])
			var tslope: float = absf(float(h_at[i + 1]) - float(h_at[i - 1])) / 2.0
			if above > 0.0 and prev_h <= 0.0:
				crossed = true
			prev_h = above
			if not crossed or above <= 0.0:
				continue
			# The shader's slope is 1 - cos(theta); tan(theta) recovers the run.
			var s: float = 1.0 - 1.0 / sqrt(1.0 + tslope * tslope)
			var shore_tan: float = maxf(sqrt(maxf(2.0 * s - s * s, 0.0)) / maxf(1.0 - s, 0.05), 0.02)
			var shore_m: float = above / shore_tan
			var wb: float = (1.0 - _smooth(0.0, 1.8, above)) * _smooth(-0.06, 0.10, above)
			var wa: float = (1.0 - _smooth(0.0, 1.8, shore_m)) * _smooth(-0.06, 0.10, above)
			if wb > 0.2:
				run_b += 1.0
			if wa > 0.2:
				run_a += 1.0
		if run_b > 0.0:
			worst_b = maxf(worst_b, run_b)
			worst_a = maxf(worst_a, run_a)
			sum_b += run_b
			sum_a += run_a
			n += 1
	var mean_b: float = sum_b / float(maxi(n, 1))
	var mean_a: float = sum_a / float(maxi(n, 1))
	print("S2 measured: %d land transects; height law mean %.1f m / worst %.1f m; ground-run law mean %.1f m / worst %.1f m" % [n, mean_b, worst_b, mean_a, worst_a])
	_check("S2 the height law really smears the wet band on the cove terrace (mean %.1f m, worst %.1f m; shows the defect)" % [mean_b, worst_b],
		n >= 6 and mean_b >= 10.0 and worst_b >= 20.0)
	_check("S2 the ground-run law keeps the wet band at swash width (mean %.1f m, worst %.1f m; ceiling mean 6 m, worst 10 m)" % [mean_a, worst_a],
		mean_a <= 6.0 and worst_a <= 10.0 and mean_a <= mean_b * 0.2)
	print("test_shore_band_r39: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
