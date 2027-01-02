## test_shore_split_r38.gd -- the far waterline follows the true coast.
##
## Round 38: the clipmap rings are 128 angular cells (2.8 deg, ~981 m on the
## 20 km planet) by RSUB radial cells; a ring quad that straddles the sea line
## (one corner on land, one under the sea) was drawn as two big flat
## triangles. Their chord plane crossed the sea tens to hundreds of metres
## off the real shore, so the pale hazed ground floated over the ocean as an
## apron with straight sawtooth edges -- the pale ribbon the round 37 frames
## show along the coast.
##
##   S1  the shoreline split law is in the clipmap source: a sea-straddling
##       ring quad is split COAST_SPLIT_LEVELS deep at the edge midpoints
##       (midpoints sampled from the same ground law) before it is emitted;
##   S2  geometry: along the savanna coast the drawn ring ground never floats
##       above the sea over the true seabed more than a split cell allows.
##       Measured on cairn before: peak float 54.03 m above sea over seabed
##       < -1 m, overhang 32 m offshore along the coast normal; after: peak
##       0.52 m, overhang 0 m (no ring ground over the seabed at all).
## Run: godot --headless --path . --script res://tests/test_shore_split_r38.gd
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


func _drawn_above(tris: Array, dir: Vector3, R: float, lift: float, sea: float, near_dot: float) -> float:
	var best: float = -9999.0
	for t in tris:
		var c: Vector3 = t[3]
		if dir.dot(c) < near_dot:
			continue
		var p0: Vector3 = t[0]
		var p1: Vector3 = t[1]
		var p2: Vector3 = t[2]
		var n: Vector3 = (p1 - p0).cross(p2 - p0)
		var den: float = n.dot(dir)
		if absf(den) < 1.0e-9:
			continue
		var tt: float = n.dot(p0) / den
		if tt <= 0.0:
			continue
		var hit: Vector3 = dir * tt
		var e0: Vector3 = (p1 - p0).cross(hit - p0)
		var e1: Vector3 = (p2 - p1).cross(hit - p1)
		var e2: Vector3 = (p0 - p2).cross(hit - p2)
		var d0: float = e0.dot(n)
		var d1: float = e1.dot(n)
		var d2: float = e2.dot(n)
		if (d0 >= -1.0e-6 and d1 >= -1.0e-6 and d2 >= -1.0e-6) or (d0 <= 1.0e-6 and d1 <= 1.0e-6 and d2 <= 1.0e-6):
			var h: float = tt - (R + lift + sea)
			if h > best:
				best = h
	return best


func _run() -> void:
	var src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_clipmap.gd")
	_check("S1 shoreline split law present: COAST_SPLIT_LEVELS + _emit_coast_quad, wired from _emit_quad",
		src.contains("const COAST_SPLIT_LEVELS: int = 4")
		and src.contains("func _emit_coast_quad(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary, d: Dictionary, depth: int)")
		and src.contains("_emit_coast_quad(st, upper[ci], upper[cj], lower[cj], lower[ci], 0)")
		and src.contains("_emit_coast_quad(st, a, ab, mid, da, depth + 1)")
		and src.contains("func _straddles_sea4(")
		and src.contains("func _emit_land_tri(st: SurfaceTool, p: Dictionary, q: Dictionary, r: Dictionary)")
		and src.contains("func _sea_cross(a: Dictionary, b: Dictionary, t: float)"))
	var TG = load("res://scenes/worlds/terrain_gen.gd")
	var Prov = load("res://scenes/worlds/terrain_provider.gd")
	var Clip = load("res://scenes/worlds/globe_clipmap.gd")
	var R: float = 20000.0
	var lift: float = 0.52
	var sb: PackedByteArray = TG.world_seed_bytes()
	var sea: float = TG.sea_level(sb)
	var dry: Vector3 = Vector3(0.94071, 0.22700, -0.25205).normalized()
	var tan0: Vector3 = Vector3(-0.337769, 0.558603, -0.757546).normalized()
	var tan_t: Vector3 = (tan0 - dry * tan0.dot(dry)).normalized()
	var along_t: Vector3 = dry.cross(tan_t).normalized()
	var world := Node3D.new()
	root.add_child(world)
	var prov = Prov.new()
	var cm = Clip.new()
	cm.configure(R, 7.0, world, prov, lift)
	cm.terrain_on = true
	cm.update(dry * (R + 100.0))
	cm.build_all()
	var tris: Array = []
	for lvl in range(cm._ring_meshes.size()):
		var mi = cm._ring_meshes[lvl]
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for ti in range(int(v.size() / 3)):
			var p0: Vector3 = v[ti * 3]
			var p1: Vector3 = v[ti * 3 + 1]
			var p2: Vector3 = v[ti * 3 + 2]
			tris.append([p0, p1, p2, (p0 + p1 + p2).normalized()])
	var worst_over: float = 0.0
	var worst_float: float = -999.0
	var at_best: float = 0.0
	var near_dot: float = cos(520.0 / R)
	for ai in range(-3, 4):
		var base_dir: Vector3 = (dry + tan_t * (2160.0 / R) + along_t * (float(ai) * 120.0 / R)).normalized()
		var along_shore: Vector3 = dry.cross(base_dir).normalized()
		for dd in range(0, 420, 4):
			var dir: Vector3 = (base_dir + tan_t * (float(dd) / R)).normalized()
			var true_above: float = float(TG.terrain_height(dir, sb)) - sea
			if true_above > -1.0:
				continue
			var drawn_above: float = _drawn_above(tris, dir, R, lift, sea, near_dot)
			if drawn_above > 0.25:
				if float(dd) > worst_over:
					worst_over = float(dd)
					at_best = drawn_above
				if drawn_above > worst_float:
					worst_float = drawn_above
		# keep along_shore referenced (the transects run shore-normal)
		if along_shore.length() < 0.5:
			print("bad along")
	print("S2 measured: worst floating-ground overhang %.0f m offshore (drawn %.2f m above sea over seabed < -1 m); peak float %.2f m" % [worst_over, at_best, worst_float])
	_check("S2 ring ground floats over the true seabed no more than a split cell allows (worst %.0f m offshore, peak %.2f m above sea; ceiling 45 m)" % [worst_over, worst_float],
		worst_over <= 45.0 and worst_float <= 6.0)
	print("test_shore_split_r38: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
