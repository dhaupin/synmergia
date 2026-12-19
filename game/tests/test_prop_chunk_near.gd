## test_prop_chunk_near.gd -- the near/far split measures the chunk BOUNDS.
##
## Round 13: the new round-12 flora (lichen, wildflowers, marisco, pan scrub)
## and the trunk colliders were dropped in the chunk the player stood in
## whenever that chunk's CENTRE sat past NEAR_RADIUS_M (220 m): at depth 6 a
## cell is ~350 m wide on the 20 km planet, so its centre can be ~250 m from
## an interior point. A wildflower site 7 m from the player vanished because
## its chunk centre was 256 m away and the chunk was emitted as a far
## silhouette batch (FarDetail blobs only; no WildflowerStem, no lichen).
## The split now uses `chunk_edge_dist_m` (gap to the cell triangle; 0 inside).
##   N0  a point inside the cell is 0 m from the cell; round-trips to the key;
##   N1  a point just outside a cell edge is ~that far from the cell (not the
##       centre distance), so the measurement is geometric, not a constant;
##   N2  the regression: every sampled flora site sits in a chunk whose
##       centre is past NEAR_RADIUS_M; the edge distance is 0 and the layer
##       flags it NEAR; the near build carries the WildflowerStem batch, while
##       a viewer 300 m outside the cell gets the far build;
##   N3  a viewer 5 m outside the cell edge is still NEAR; 260 m outside is
##       FAR (the radius law is kept, measured to the bounds).
## Run: godot --headless --path . --script res://tests/test_prop_chunk_near.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")

const RADIUS: float = 20000.0
const DEPTH: int = 6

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


func _tangent_out(d: Vector3) -> Vector3:
	var t: Vector3 = Vector3(0.31, -0.57, 0.76)
	t = (t - d * t.dot(d)).normalized()
	return t


func _run() -> void:
	# N0: interior points are 0 m from the cell and round-trip to the key.
	var inside_bad: int = 0
	var round_bad: int = 0
	var samples: int = 0
	for face in range(20):
		var key: int = PropChunk.make_key(face, 20, 20)
		for s in range(8):
			var u: float = 0.12 + float(s) * 0.1
			var v: float = 0.06 + float(s) * 0.07
			if u + v > 0.95:
				continue
			var p: Vector3 = PropChunk.cell_point(key, u, v, DEPTH)
			samples += 1
			if PropChunk.chunk_edge_dist_m(p, key, RADIUS, DEPTH) > 0.0001:
				inside_bad += 1
			if PropChunk.chunk_for_dir(p, DEPTH) != key:
				round_bad += 1
	_check("N0 inside the cell the edge distance is 0 (%d samples, %d bad) and round-trips (%d bad)"
		% [samples, inside_bad, round_bad], samples >= 80 and inside_bad == 0 and round_bad == 0)

	# N1: a point 10 m outside an edge reads ~10 m from the cell, not 200+.
	var edge_bad: int = 0
	var edge_n: int = 0
	for face in range(20):
		var key: int = PropChunk.make_key(face, 12 + face % 7, 30 - face % 5)
		var c: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
		# Midpoint of the cell edge v=0 (cell-local 0.5, 0.0).
		var m: Vector3 = PropChunk.cell_point(key, 0.5, 0.0, DEPTH)
		var away: Vector3 = (m - c * m.dot(c)).normalized()
		for gap in [10.0, 50.0]:
			var q: Vector3 = (m + away * (float(gap) / RADIUS)).normalized()
			var d: float = PropChunk.chunk_edge_dist_m(q, key, RADIUS, DEPTH)
			edge_n += 1
			if absf(d - float(gap)) > 0.08 * float(gap) + 0.5:
				edge_bad += 1
				print("    edge gap %.0f read %.2f m (key %d)" % [float(gap), d, key])
	_check("N1 just outside the cell the edge distance equals the gap (%d reads, %d bad)"
		% [edge_n, edge_bad], edge_n == 40 and edge_bad == 0)

	# N2: the regression -- flora sites in chunks whose centre is past the radius.
	var sites: Array = [
		["tundra_lichen", Vector3(0.885318, -0.379031, -0.269347)],
		["steppe_lichen", Vector3(0.940998, 0.209918, -0.265437)],
		["meadow_wildflower", Vector3(0.979653, 0.010330, 0.200433)],
		["grass_wildflower", Vector3(0.999952, 0.009468, 0.002392)],
		["shore_marisco", Vector3(0.939553, 0.336464, -0.063501)],
		["pans_scrub", Vector3(-0.580524, 0.574992, -0.576520)],
	]
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(Provider.new(), RADIUS, parent, DEPTH)
	var past: int = 0
	var near_bad: int = 0
	var far_bad: int = 0
	var grass_key: int = -1
	for s in sites:
		var up: Vector3 = (s[1] as Vector3).normalized()
		var key: int = PropChunk.chunk_for_dir(up, DEPTH)
		var centre_m: float = PropChunk.chunk_center_dir(key, DEPTH).angle_to(up) * RADIUS
		if centre_m > PropLayer.NEAR_RADIUS_M:
			past += 1
		if PropChunk.chunk_edge_dist_m(up, key, RADIUS, DEPTH) > 0.0001 or not layer._chunk_is_near(key, up):
			near_bad += 1
			print("    site %s: centre %.1f m but not near" % [String(s[0]), centre_m])
		# A viewer 300 m away from the cell edge is FAR.
		var c: Vector3 = PropChunk.chunk_center_dir(key, DEPTH)
		var m: Vector3 = PropChunk.cell_point(key, 0.5, 0.0, DEPTH)
		var away: Vector3 = (m - c * m.dot(c)).normalized()
		var far_view: Vector3 = (m + away * (300.0 / RADIUS)).normalized()
		if layer._chunk_is_near(key, far_view):
			far_bad += 1
		if String(s[0]) == "grass_wildflower":
			grass_key = key
	_check("N2a the regression precondition holds: %d of %d flora sites have chunk centre > %.0f m"
		% [past, sites.size(), PropLayer.NEAR_RADIUS_M], past >= 1)
	_check("N2b every flora site is inside its cell (edge distance 0) and flagged near (%d bad)" % near_bad,
		near_bad == 0)
	_check("N2c a viewer 300 m off the cell edge is flagged far (%d bad)" % far_bad, far_bad == 0)
	if grass_key != -1:
		var up_g: Vector3 = PropChunk.chunk_center_dir(grass_key, DEPTH)
		layer._build_chunk(grass_key, up_g)
		var gnode = layer._built.get(grass_key)
		var g_near: bool = bool(layer._near_flags.get(grass_key, false))
		var has_wf: bool = gnode != null and gnode.get_node_or_null("WildflowerStem") is MultiMeshInstance3D
		_check("N2d the wildflower chunk built near carries the WildflowerStem batch (near=%s)" % str(g_near),
			g_near and has_wf)
		layer._unload_chunk(grass_key)
		var c2: Vector3 = PropChunk.chunk_center_dir(grass_key, DEPTH)
		var m2: Vector3 = PropChunk.cell_point(grass_key, 0.5, 0.0, DEPTH)
		var away2: Vector3 = (m2 - c2 * m2.dot(c2)).normalized()
		var far_view2: Vector3 = (m2 + away2 * (300.0 / RADIUS)).normalized()
		layer._build_chunk(grass_key, far_view2)
		var fnode = layer._built.get(grass_key)
		var f_far: bool = not bool(layer._near_flags.get(grass_key, true))
		var no_wf: bool = fnode != null and fnode.get_node_or_null("WildflowerStem") == null
		_check("N2e the same chunk built from 300 m off the edge is the far batch (far=%s)" % str(f_far),
			f_far and no_wf)
	else:
		_check("N2d/N2e wildflower chunk located", false)

	# N3: the radius law, measured to the bounds.
	var key3: int = PropChunk.chunk_for_dir(TerrainConst(), DEPTH)
	var c3: Vector3 = PropChunk.chunk_center_dir(key3, DEPTH)
	var m3: Vector3 = PropChunk.cell_point(key3, 0.5, 0.0, DEPTH)
	var away3: Vector3 = (m3 - c3 * m3.dot(c3)).normalized()
	var v5: Vector3 = (m3 + away3 * (5.0 / RADIUS)).normalized()
	var v260: Vector3 = (m3 + away3 * (260.0 / RADIUS)).normalized()
	var d5: float = PropChunk.chunk_edge_dist_m(v5, key3, RADIUS, DEPTH)
	_check("N3a a viewer 5 m off the cell edge is near (edge %.2f m)" % d5,
		absf(d5 - 5.0) < 0.6 and layer._chunk_is_near(key3, v5))
	_check("N3b a viewer 260 m off the cell edge is far", not layer._chunk_is_near(key3, v260))

	print("[test_prop_chunk_near] %s (%d passed, %d failed)" % ["ALL PASS" if _fail == 0 else "FAILURES", _pass, _fail])
	quit(0 if _fail == 0 else 1)


func TerrainConst() -> Vector3:
	return Vector3(0.6, 0.4, -0.69).normalized()
