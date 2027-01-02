## test_clipmap_near_cover.gd -- the near detail patch leaves NO hole at its edge.
##
## Round 13: the near patch replaces a square of the base clipmap (core +
## conform margin). The base triangles it cuts were chosen by CENTROID, so a
## cut triangle could reach past the patch's covered square and leave a
## wedge-shaped hole between the patch edge and the next base rows. At the
## Sun Pans (steep rim, low camera) the sky showed through those holes as
## blue slivers 72..100 m from the player.
##
##   N1  the cut law is a corner test: a base triangle that reaches past the
##       patch's covered square is NOT cut; one fully inside IS cut;
##   N2  drawn coverage: every 2 m sample in the annulus 30..135 m around
##       the snapped centre falls inside a drawn ground triangle (cap, ring 0
##       or the near patch). Before the fix 1602 of 50188 1 m samples were
##       uncovered (80..124.5 m out); after it the grid has none.
## Run: godot --headless --path . --script res://tests/test_clipmap_near_cover.gd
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


func _tan(d: Vector3, a: Dictionary, R: float) -> Vector2:
	var delta: Vector3 = (d - a["dir"]) * R
	return Vector2(delta.dot(a["east"]), delta.dot(a["north"]))


func _in2(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1: float = (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
	var d2: float = (p.x - c.x) * (b.y - c.y) - (b.x - c.x) * (p.y - c.y)
	var d3: float = (p.x - a.x) * (c.y - a.y) - (c.x - a.x) * (p.y - a.y)
	var neg: bool = (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var pos: bool = (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (neg and pos)


func _run() -> void:
	var TG = load("res://scenes/worlds/terrain_gen.gd")
	var Prov = load("res://scenes/worlds/terrain_provider.gd")
	var Clip = load("res://scenes/worlds/globe_clipmap.gd")
	var R: float = 20000.0
	var world := Node3D.new()
	root.add_child(world)
	var prov = Prov.new()
	var cm = Clip.new()
	cm.configure(R, 7.0, world, prov, 0.52)
	cm.terrain_on = true
	var pans: Vector3 = TG.sun_pans_dir().normalized()
	cm.update(pans * (R + 100.0))
	cm.build_all()
	var a: Dictionary = cm._detail[cm._near_index]
	var cover: float = float(a["half_x"]) + int(a["m"]) * float(a["cell"])
	var gz0: float = float(a["z_lo"]) - int(a["m"]) * float(a["cell"])
	var gz1: float = float(a["z_hi"]) + int(a["m"]) * float(a["cell"])
	_check("N0 the near patch's covered square is the cut square (%.1f m)" % cover,
		absf(cover - (float(a["half_x"]) + float(a.get("cut_pad", 0.0)))) < 0.01
		and absf(gz0 - (float(a["z_lo"]) - float(a.get("cut_pad", 0.0)))) < 0.01)

	# N1: the cut law on the cap lattice triangles around the patch edge.
	var base_inside: int = 0
	var base_straddle_kept: int = 0
	var base_straddle_bad: int = 0
	var cap_rows: Array = cm.CAP_ROW_FRAC
	for k in range(1, cap_rows.size()):
		var r_hi: float = float(cm._cap_row_radius(k))
		if r_hi > cover + 45.0:
			break
		var r_lo: float = float(cm._cap_row_radius(k - 1)) if k >= 2 else 0.0
		for ci in range(0, cm.SEG, 3):
			var cj: int = (ci + 1) % cm.SEG
			var ang0: float = TAU * float(ci) / float(cm.SEG)
			var ang1: float = TAU * float(cj) / float(cm.SEG)
			var v_hi0: Dictionary = {"d": cm._ring_dir(ang0, r_hi)}
			var v_hi1: Dictionary = {"d": cm._ring_dir(ang1, r_hi)}
			var v_lo0: Dictionary = {"d": cm._ring_dir(ang0, r_lo) if r_lo > 0.0 else a["dir"]}
			var v_lo1: Dictionary = {"d": cm._ring_dir(ang1, r_lo) if r_lo > 0.0 else a["dir"]}
			var tris: Array = [[v_hi0, v_hi1, v_lo1], [v_lo0, v_lo1, v_hi1]]
			for tri in tris:
				var all_in: bool = true
				for v in tri:
					var t: Vector2 = _tan(v["d"], a, R)
					if absf(t.x) > cover or t.y < gz0 or t.y > gz1:
						all_in = false
				var cut: bool = cm._in_detail_core(tri[0], tri[1], tri[2])
				if all_in:
					if cut:
						base_inside += 1
				else:
					if cut:
						base_straddle_bad += 1
					else:
						base_straddle_kept += 1
	_check("N1 base triangles straddling the patch edge are kept, never cut (%d kept, %d cut by mistake)" % [base_straddle_kept, base_straddle_bad],
		base_straddle_bad == 0 and base_straddle_kept > 0)
	_check("N1 base triangles fully inside the covered square are cut (%d)" % base_inside,
		base_inside > 0)

	# N2: drawn coverage around the snapped centre (2 m grid, annulus 30..135 m).
	var meshes: Array = []
	if cm._cap_mesh != null:
		meshes.append(cm._cap_mesh)
	for lvl in range(cm._ring_meshes.size()):
		if cm._ring_meshes[lvl] != null:
			meshes.append(cm._ring_meshes[lvl])
	for mi in cm._detail_meshes:
		if mi != null:
			meshes.append(mi)
	var B: float = 4.0
	var buckets: Dictionary = {}
	for mi2 in meshes:
		if mi2.mesh == null or mi2.mesh.get_surface_count() == 0:
			continue
		var arr: Array = mi2.mesh.surface_get_arrays(0)
		# R39: a ring wholly under the sea draws nothing (the round 38 coast
		# law drops the sea side), so its ground surface has no vertex array.
		# An empty surface contributes no triangles to the coverage sample.
		if arr[Mesh.ARRAY_VERTEX] == null:
			continue
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for ti in range(int(v.size() / 3)):
			var p0: Vector2 = _tan(v[ti * 3].normalized(), a, R)
			var p1: Vector2 = _tan(v[ti * 3 + 1].normalized(), a, R)
			var p2: Vector2 = _tan(v[ti * 3 + 2].normalized(), a, R)
			var lo := Vector2(minf(p0.x, minf(p1.x, p2.x)), minf(p0.y, minf(p1.y, p2.y)))
			var hi := Vector2(maxf(p0.x, maxf(p1.x, p2.x)), maxf(p0.y, maxf(p1.y, p2.y)))
			if hi.x < -140.0 or lo.x > 140.0 or hi.y < -140.0 or lo.y > 140.0:
				continue
			for bx in range(int(floor(lo.x / B)), int(floor(hi.x / B)) + 1):
				for bz in range(int(floor(lo.y / B)), int(floor(hi.y / B)) + 1):
					var key: Vector2i = Vector2i(bx, bz)
					if not buckets.has(key):
						buckets[key] = []
					(buckets[key] as Array).append([p0, p1, p2])
	var tested: int = 0
	var holes: int = 0
	var worst_r: float = 0.0
	for ix in range(-135, 136, 2):
		for iz in range(-135, 136, 2):
			var r2: int = ix * ix + iz * iz
			if r2 < 30 * 30 or r2 > 135 * 135:
				continue
			tested += 1
			var pt := Vector2(float(ix), float(iz))
			var key2: Vector2i = Vector2i(int(floor(pt.x / B)), int(floor(pt.y / B)))
			var hit: bool = false
			if buckets.has(key2):
				for tri in buckets[key2]:
					if _in2(pt, tri[0], tri[1], tri[2]):
						hit = true
						break
			if not hit:
				holes += 1
				worst_r = maxf(worst_r, pt.length())
	_check("N2 no hole around the near patch: %d/%d 2 m samples uncovered (worst %.1f m out)" % [holes, tested, worst_r],
		holes == 0 and tested > 5000)

	# N3: the coarse base (cap + rings, detail patches excluded) is CLIPPED to
	# the outside of the near patch's covered square. The old corner cut kept
	# straddling base triangles and relied on the margin to hide them; on a
	# steep hill the coarse cap stood up to 1.3 m ABOVE the blending margin and
	# poked through as flat slivers (the pinned 0.13 far-hillside wedges).
	var base_buckets: Dictionary = {}
	var base_meshes: Array = []
	if cm._cap_mesh != null:
		base_meshes.append(cm._cap_mesh)
	for lvl in range(cm._ring_meshes.size()):
		if cm._ring_meshes[lvl] != null:
			base_meshes.append(cm._ring_meshes[lvl])
	for mi3 in base_meshes:
		if mi3.mesh == null or mi3.mesh.get_surface_count() == 0:
			continue
		var arr3: Array = mi3.mesh.surface_get_arrays(0)
		if arr3[Mesh.ARRAY_VERTEX] == null:
			continue
		var v3: PackedVector3Array = arr3[Mesh.ARRAY_VERTEX]
		for ti in range(int(v3.size() / 3)):
			var b0: Vector2 = _tan(v3[ti * 3].normalized(), a, R)
			var b1: Vector2 = _tan(v3[ti * 3 + 1].normalized(), a, R)
			var b2: Vector2 = _tan(v3[ti * 3 + 2].normalized(), a, R)
			var blo := Vector2(minf(b0.x, minf(b1.x, b2.x)), minf(b0.y, minf(b1.y, b2.y)))
			var bhi := Vector2(maxf(b0.x, maxf(b1.x, b2.x)), maxf(b0.y, maxf(b1.y, b2.y)))
			if bhi.x < -cover - B or blo.x > cover + B or bhi.y < -cover - B or blo.y > cover + B:
				continue
			for bx in range(int(floor(blo.x / B)), int(floor(bhi.x / B)) + 1):
				for bz in range(int(floor(blo.y / B)), int(floor(bhi.y / B)) + 1):
					var key3: Vector2i = Vector2i(bx, bz)
					if not base_buckets.has(key3):
						base_buckets[key3] = []
					(base_buckets[key3] as Array).append([b0, b1, b2])
	var sq_tested: int = 0
	var sq_base: int = 0
	var sq_ground: int = 0
	var step: int = 2
	var lim: int = int(floor(cover - 0.05))
	for ix in range(-lim, lim + 1, step):
		for iz in range(-lim, lim + 1, step):
			sq_tested += 1
			var pt2 := Vector2(float(ix), float(iz))
			var key4: Vector2i = Vector2i(int(floor(pt2.x / B)), int(floor(pt2.y / B)))
			if base_buckets.has(key4):
				for tri2 in base_buckets[key4]:
					if _in2(pt2, tri2[0], tri2[1], tri2[2]):
						sq_base += 1
						break
			if buckets.has(key4):
				for tri3 in buckets[key4]:
					if _in2(pt2, tri3[0], tri3[1], tri3[2]):
						sq_ground += 1
						break
	_check("N3 base triangles never overlap the near patch square (no poke-through wedges): %d/%d samples covered by base" % [sq_base, sq_tested],
		sq_base == 0 and sq_tested > 2000)
	_check("N3 the near patch still covers the whole square: %d/%d samples covered by drawn ground" % [sq_ground, sq_tested],
		sq_ground == sq_tested)

	print("test_clipmap_near_cover: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
