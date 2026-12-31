## test_meadow_depth_t144 -- the T144 meadow-depth laws (round 3 look work).
##
## Closes the five gaps from the T143 report:
##   D  near-field coverage at MEDIUM (tier budgets, GRASS_PER_CHUNK_CAP),
##      the face-diagonal cut-cell fold (grass_point) and the mixed-cell
##      exact-read flags
##   P  plants that read as plants at 20 m: 17-blade lush/gold clumps, 9-blade
##      reeds, 3-stalk feathered seed plumes, 3-head flowers with stems and an
##      8-petal daisy face, a bigger red accent, and the pink / purple flower
##      drifts (drift_roll, bloom_kind, _bloom_tone_color)
##   F  distant meadow blend in the terrain splat shader (u_meadow_far), bound
##      from the tier's grass stop radius, driven by the grass law's own
##      weights (grass channel, wetness, tint, dry/lush patch), zero samplers
##   W  reeds wading in visible shallow water (wade law, soft shore edge,
##      sand-floored pond bed, the 0.35 m water-sheet clearance rule)
##   T  real-provider streaming: spawn chunk and band counts, wading reeds at
##      the lake, split-derive determinism
## Run: godot --headless --path . --script res://tests/test_meadow_depth_t144.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const QualityTier = preload("res://core/world/quality_tier.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const GlobeClipmap = preload("res://scenes/worlds/globe_clipmap.gd")

const RADIUS: float = 20000.0
const SHADER_PATH := "res://data/shaders/terrain_splat.gdshader"
const LAKE_SHORE_WORLD := Vector3(-29.07, 1077.93, 0.0)

var _pass: int = 0
var _fail: int = 0


class ProbeLayer extends PropLayer:
	var by_key: Dictionary = {}

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		if key >= 0:
			by_key[key] = blades.duplicate(true)
		return super._build_grass_batch(blades, node, key)


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS %s" % label)
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _site(fields: Dictionary = {}) -> Dictionary:
	var g := {"grass": 1.0, "dirt": 0.0, "rock": 0.0, "sand": 0.0, "litter": 0.0,
		"scree": 0.0, "snow": 0.0, "wet": 0.50, "tr": 0.81, "tg": 1.16, "tb": 0.65,
		"sea_gap": 30.0, "water_gap": 99.0, "moisture": 0.80}
	for k in fields:
		g[k] = fields[k]
	return g


func _make_layer(provider) -> ProbeLayer:
	var layer := ProbeLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(provider, RADIUS, parent, 6)
	return layer


func _drain(layer, key: int, budget: float, guard_max: int = 6000) -> void:
	var guard: int = 0
	while layer._grass_jobs.has(key) and guard < guard_max:
		layer._grass_advance(budget)
		guard += 1


func _run() -> void:
	QualityTier.install(QualityTier.MEDIUM, {"grass": 0.7})
	_test_depth_law()
	_test_cut_fold()
	_test_mixed_flags()
	_test_plant_meshes()
	_test_bloom_drifts()
	_test_far_meadow()
	_test_wade_law()
	await _test_streaming()
	print("--- MEADOW DEPTH T144: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


# ---- D: depth law ----------------------------------------------------------


func _test_depth_law() -> void:
	var low: Dictionary = GrassCarpet.tier_profile("low")
	var med: Dictionary = GrassCarpet.tier_profile("medium")
	var high: Dictionary = GrassCarpet.tier_profile("high")
	_check("D1 tier ordering kept (sites %.0f < %.0f < %.0f, caps %d < %d, %d)" % [
		float(low["sites_km2"]), float(med["sites_km2"]), float(high["sites_km2"]),
		int(low["cap"]), int(med["cap"]), int(high["cap"])],
		float(low["sites_km2"]) < float(med["sites_km2"]) and float(med["sites_km2"]) < float(high["sites_km2"])
		and int(low["cap"]) < int(med["cap"]) and int(high["cap"]) > 32000)
	var area: float = PropChunk.chunk_area_km2(RADIUS, 6)
	var med_cell: int = GrassCarpet.blade_target(float(med["sites_km2"]), area * 2.0, "medium")
	var high_cell: int = GrassCarpet.blade_target(float(high["sites_km2"]), area * 2.0, "high")
	# T146: MEDIUM cell 55.9k -> 82k (capped from an 83.1k ask; was 55.9k),
	# HIGH 62k -> 88k (86.9k... full ask 124k under the 88k cap, was 82.1k), and
	# GRASS_PER_CHUNK_CAP 64k -> 90k so neither tier is clipped by it.
	_check("D2 MEDIUM cell budget rose from 17.8k to %d (cap %d), HIGH %d (cap %d), GRASS_PER_CHUNK_CAP %d >= HIGH" % [
		med_cell, int(med["cap"]), high_cell, int(high["cap"]), PropLayer.GRASS_PER_CHUNK_CAP],
		med_cell >= 80000 and med_cell <= int(med["cap"]) and high_cell >= 80000 and high_cell <= int(high["cap"])
		and PropLayer.GRASS_PER_CHUNK_CAP >= int(high["cap"]) and PropLayer.GRASS_PER_CHUNK_CAP == 90000)
	_check("D3 the per-frame derive budget is still 3.0 ms and the lattice is finer (LAT_N %d, was 9)" % GrassCarpet.LAT_N,
		PropLayer.GRASS_BUDGET_MS == 3.0 and GrassCarpet.LAT_N >= 13)
	# The effective field density (sites_km2 x tier mult): MEDIUM 518k (was
	# 164k), HIGH 760k (+47% over MEDIUM where T143 had +70%).
	var med_eff: float = float(med["sites_km2"]) * 0.7
	var high_eff: float = float(high["sites_km2"]) * 1.0
	_check("D4 effective field density: MEDIUM %.0f sites/km2 (was 164k), HIGH %.0f (+%d%% over MEDIUM where T143 had +70%%)" % [
		med_eff, high_eff, int(round((high_eff / med_eff - 1.0) * 100.0))],
		med_eff >= 500000.0 and high_eff > med_eff * 1.40 and high_eff < med_eff * 1.55
		and is_equal_approx(float(med["mult"]), 0.7))


# ---- D: face-diagonal cut-cell fold ---------------------------------------


func _test_cut_fold() -> void:
	var n: int = PropChunk.cells_per_edge(6)
	var face: int = 18
	var cut_key: int = PropChunk.make_key(face, 20, n - 1 - 20)
	var full_key: int = PropChunk.make_key(face, 20, 20)
	_check("D5 cut cell identified (i + j == n - 1) and full cell not", 
		20 + (n - 1 - 20) == n - 1 and PropChunk.cell_of(cut_key) == Vector2i(20, n - 1 - 20))
	# An interior over-diagonal point: the old cell_point bends it onto the
	# face diagonal (bary sum == 1), grass_point folds it back inside.
	var old_a: Vector3 = PropChunk.cell_point(cut_key, 0.8, 0.8, 6)
	var new_a: Vector3 = GrassCarpet.grass_point(cut_key, 0.8, 0.8, 6)
	var new_b: Vector3 = GrassCarpet.grass_point(cut_key, 0.2, 0.2, 6)
	var old_z: float = PropChunk._barycentric(old_a, face).z
	var new_z: float = PropChunk._barycentric(new_a, face).z
	_check("D6 old cell_point still piles (0.8,0.8) onto the face diagonal (bary z %.5f); grass_point folds it onto (0.2,0.2) inside (bary z %.4f)" % [old_z, new_z],
		old_z < 1e-4 and new_z > 0.005 and new_a.is_equal_approx(new_b))
	var same_full: bool = true
	for p in [[0.0, 0.0], [1.0, 1.0], [0.3, 0.8], [0.9, 0.2]]:
		if not GrassCarpet.grass_point(full_key, p[0], p[1], 6).is_equal_approx(PropChunk.cell_point(full_key, p[0], p[1], 6)):
			same_full = false
	_check("D7 full square cells are unchanged (grass_point == PropChunk.cell_point)", same_full)
	# Uniform density over the cut cell's REAL triangle: bending the over-
	# diagonal half back gives P(u+v <= t) = t^2 (the old collapse piled half
	# the cell onto the hypotenuse: u+v == 1).
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC07044
	var bands := [0, 0, 0, 0]
	var samples: int = 6000
	var inside_ok: bool = true
	var sum_max: float = 0.0
	for i in range(samples):
		var u: float = rng.randf()
		var v: float = rng.randf()
		var d: Vector3 = GrassCarpet.grass_point(cut_key, u, v, 6)
		var bc: Vector3 = PropChunk._barycentric(d, face)
		var bu: float = bc.x * float(n) - 20.0
		var bv: float = bc.y * float(n) - float(n - 1 - 20)
		if bu < -1e-4 or bv < -1e-4 or bu > 1.0 + 1e-4 or bv > 1.0 + 1e-4 or bu + bv > 1.0 + 1e-4:
			inside_ok = false
		sum_max = maxf(sum_max, bu + bv)
		var s: float = bu + bv
		if s < 0.25:
			bands[0] += 1
		elif s < 0.55:
			bands[1] += 1
		elif s < 0.85:
			bands[2] += 1
		else:
			bands[3] += 1
	var expect: Array = [0.0625, 0.24, 0.42, 0.2775]
	var band_ok: bool = true
	var band_txt: String = ""
	for i in range(4):
		var f: float = float(bands[i]) / float(samples)
		band_txt += "%.3f/%.3f " % [f, float(expect[i])]
		if absf(f - float(expect[i])) > 0.035:
			band_ok = false
	_check("D8 cut-cell mapping covers the real triangle (max u+v %.4f, all inside) with uniform area density [%s]" % [sum_max, band_txt.trim_suffix(" ")],
		inside_ok and sum_max > 0.95 and sum_max <= 1.0001 and band_ok)


# ---- D: mixed-cell exact-read flags ---------------------------------------


func _lat_buf(fill: Callable) -> PackedFloat32Array:
	var n: int = GrassCarpet.LAT_N
	var stride: int = GrassCarpet.LAT_STRIDE
	var buf := PackedFloat32Array()
	buf.resize(n * n * stride)
	for k in range(n * n):
		var g: Dictionary = fill.call(k)
		for f in range(GrassCarpet.LAT_FIELDS.size()):
			buf[k * stride + f] = float(g.get(GrassCarpet.LAT_FIELDS[f], 0.0))
	return buf


func _test_mixed_flags() -> void:
	var n: int = GrassCarpet.LAT_N
	var pure: Dictionary = _site()
	var buf_pure: PackedFloat32Array = _lat_buf(func(_k): return pure)
	var near_pure: PackedByteArray = GrassCarpet.lattice_near_water(buf_pure)
	var mixed_pure: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf_pure, near_pure)
	var any_mixed: bool = false
	for i in range(n * n):
		if mixed_pure[i] != 0:
			any_mixed = true
	_check("D9 a pure lush grassland lattice has no mixed cells and no near-water nodes", not any_mixed and near_pure.count(1) == 0)
	# One savanna corner (0.55 grass / 0.46 sand -> density 0.79) makes its
	# adjoining cells mixed; the far corner stays pure.
	var sav: Dictionary = _site({"grass": 0.55, "sand": 0.46})
	var corner_k: int = 5 * n + 5
	var buf_sav: PackedFloat32Array = _lat_buf(func(k): return sav if k == corner_k else pure)
	var near_sav: PackedByteArray = GrassCarpet.lattice_near_water(buf_sav)
	var mixed_sav: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf_sav, near_sav)
	_check("D10 a density-weight drop (pure 1.0 vs savanna 0.79) flags the adjoining cells only (node %d flagged, far node %d clear)" % [corner_k, n * n - 1],
		GrassCarpet.lattice_cell_flag(mixed_sav, 5.4 / float(n - 1), 5.4 / float(n - 1))
		and not GrassCarpet.lattice_cell_flag(mixed_sav, 1.2 / float(n - 1), 1.2 / float(n - 1))
		and GrassCarpet.lattice_cell_flag(mixed_sav, 5.6 / float(n - 1), 5.6 / float(n - 1)))
	# A splat gate flip: one sand corner (grass 0).
	var sand: Dictionary = _site({"grass": 0.0, "sand": 1.0})
	var buf_gate: PackedFloat32Array = _lat_buf(func(k): return sand if k == corner_k else pure)
	var mixed_gate: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf_gate, GrassCarpet.lattice_near_water(buf_gate))
	_check("D11 a splat gate flip (one refused sand corner) flags the adjoining cells",
		GrassCarpet.lattice_cell_flag(mixed_gate, 5.4 / float(n - 1), 5.4 / float(n - 1))
		and not GrassCarpet.lattice_cell_flag(mixed_gate, 1.2 / float(n - 1), 1.2 / float(n - 1)))
	# A species change at the same weight: one dry gold corner.
	var gold: Dictionary = _site({"tr": 1.23, "tg": 1.02, "tb": 0.60, "wet": 0.33, "moisture": 0.49})
	var buf_sp: PackedFloat32Array = _lat_buf(func(k): return gold if k == corner_k else pure)
	var mixed_sp: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf_sp, GrassCarpet.lattice_near_water(buf_sp))
	_check("D12 a species change (lush vs gold at equal weight) flags the adjoining cells",
		GrassCarpet.lattice_cell_flag(mixed_sp, 5.4 / float(n - 1), 5.4 / float(n - 1)))
	# Near-water nodes are folded into the same flag array.
	var near_one := PackedByteArray()
	near_one.resize(n * n)
	near_one[corner_k] = 1
	var mixed_near: PackedByteArray = GrassCarpet.lattice_mixed_flags(buf_pure, near_one)
	_check("D13 near-water nodes are folded into the mixed flag array",
		GrassCarpet.lattice_cell_flag(mixed_near, 5.4 / float(n - 1), 5.4 / float(n - 1)))


# ---- P: plant meshes and drifts -------------------------------------------


func _test_plant_meshes() -> void:
	var layer = _make_layer(TerrainProvider.new())
	var meshes: Array = [
		["tall lush clump (17 blades)", layer._shared_grass_lush_mesh(), 102, 0.9, 1.25],
		["gold clump (17 blades)", layer._shared_grass_gold_mesh(), 102, 0.9, 1.25],
		["reed stand (9 blades)", layer._shared_reed_mesh(), 54, 1.0, 1.4],
		["seed plume clump", layer._shared_seed_head_mesh(), 126, 0.85, 1.0],
		["blossom head clump", layer._shared_blossom_mesh(), 216, 0.55, 0.80],
		["red accent plant", layer._shared_red_accent_mesh(), 120, 0.45, 0.70],
	]
	for row in meshes:
		var mesh: Mesh = row[1]
		var arr: Array = mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var off_n: int = 0
		var lo: float = 9.0
		var hi: float = -9.0
		var max_y: float = 0.0
		var min_x: float = 9.0
		var max_x: float = -9.0
		var min_z: float = 9.0
		var max_z: float = -9.0
		for c in cols:
			lo = minf(lo, c.get_luminance())
			hi = maxf(hi, c.get_luminance())
		for nn in nrm:
			if nn.normalized().distance_to(Vector3.UP) > 0.002:
				off_n += 1
		for v in verts:
			max_y = maxf(max_y, v.y)
			min_x = minf(min_x, v.x)
			max_x = maxf(max_x, v.x)
			min_z = minf(min_z, v.z)
			max_z = maxf(max_z, v.z)
		var spread: float = maxf(max_x - min_x, max_z - min_z)
		_check("P %s: %d verts, %d tris, ground normals (%d off), colour gradient %.2f, height %.2f m, spread %.2f m, one surface" % [
			row[0], verts.size(), verts.size() / 3, off_n, hi - lo, max_y, spread],
			mesh.get_surface_count() == 1 and verts.size() == int(row[2]) and cols.size() == verts.size()
			and off_n == 0 and hi - lo >= 0.08 and max_y >= float(row[3]) and max_y <= float(row[4])
			and spread >= 0.18)
	_check("P the pinned base lush clump is untouched (42 verts)",
		(layer._shared_grass_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 42)
	# Blossom head width: the widest head must read at 20 m (>= 0.22 m across).
	var b_verts: PackedVector3Array = layer._shared_blossom_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var widest: float = 0.0
	for i in range(0, b_verts.size(), 3):
		var cen: Vector3 = (b_verts[i] + b_verts[i + 1] + b_verts[i + 2]) / 3.0
		for j in range(0, b_verts.size(), 3):
			var cen2: Vector3 = (b_verts[j] + b_verts[j + 1] + b_verts[j + 2]) / 3.0
			if absf(cen.y - cen2.y) < 0.12:
				widest = maxf(widest, Vector2(cen.x - cen2.x, cen.z - cen2.z).length())
	_check("P blossom heads are >= 0.22 m across (widest pair %.2f m) so a drift reads at 20 m" % widest, widest >= 0.22)


func _test_bloom_drifts() -> void:
	var dr_lo: float = 1.0
	var dr_hi: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xD21F7
	for i in range(500):
		var d: Vector3 = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var r: float = GrassCarpet.drift_roll(d)
		dr_lo = minf(dr_lo, r)
		dr_hi = maxf(dr_hi, r)
	_check("P1 drift_roll spans patches and gaps (%.2f .. %.2f)" % [dr_lo, dr_hi], dr_lo < 0.25 and dr_hi > 0.80)
	# In a drift the bloom rate is much higher and the mix is daisy / pink /
	# purple / butter; between drifts the old daisy-dominant mix stays.
	var lush: Dictionary = _site()
	var in_drift: int = 0
	var in_gap: int = 0
	var in_kinds := {}
	var gap_kinds := {}
	var n: int = 3000
	for i in range(n):
		var roll: float = float(i) / float(n)
		var pick: float = fposmod(float(i) * 0.37, 1.0)
		var k_in: int = GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, roll, pick, 1.0, 1.0)
		var k_gap: int = GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, roll, pick, 1.0, 0.0)
		if k_in != GrassCarpet.BLOOM_NONE:
			in_drift += 1
			in_kinds[k_in] = int(in_kinds.get(k_in, 0)) + 1
		if k_gap != GrassCarpet.BLOOM_NONE:
			in_gap += 1
			gap_kinds[k_gap] = int(gap_kinds.get(k_gap, 0)) + 1
	_check("P2 a drift opens a dense bloom patch (%.1f%% of sites) against %.1f%% between drifts" % [100.0 * in_drift / n, 100.0 * in_gap / n],
		in_drift > in_gap * 2 and in_drift > n * 0.10 and in_gap > 0)
	_check("P3 the drift mix carries daisy, pink, purple and butter (kinds %s); between drifts the old daisy mix" % str(in_kinds.keys()),
		in_kinds.has(GrassCarpet.BLOOM_DAISY) and in_kinds.has(GrassCarpet.BLOOM_PINK)
		and in_kinds.has(GrassCarpet.BLOOM_PURPLE) and in_kinds.has(GrassCarpet.BLOOM_BUTTER)
		and int(in_kinds[GrassCarpet.BLOOM_PURPLE]) > 30 and int(in_kinds[GrassCarpet.BLOOM_PINK]) > 30
		and gap_kinds.has(GrassCarpet.BLOOM_DAISY) and not gap_kinds.has(GrassCarpet.BLOOM_PURPLE))
	_check("P4 drift pick law: pick 0.30 daisy, 0.50 pink, 0.70 butter, 0.90 purple",
		GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.30, 1.0, 1.0) == GrassCarpet.BLOOM_DAISY
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.50, 1.0, 1.0) == GrassCarpet.BLOOM_PINK
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.70, 1.0, 1.0) == GrassCarpet.BLOOM_BUTTER
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.90, 1.0, 1.0) == GrassCarpet.BLOOM_PURPLE)
	var pink: Color = PropLayer._bloom_tone_color(GrassCarpet.BLOOM_PINK, 0.3)
	var purple: Color = PropLayer._bloom_tone_color(GrassCarpet.BLOOM_PURPLE, 0.5)
	var daisy: Color = PropLayer._bloom_tone_color(GrassCarpet.BLOOM_DAISY, 0.5)
	_check("P5 pink reads pink (r %.2f b %.2f), purple reads purple (b %.2f r %.2f), daisy is white; all four kinds differ" % [pink.r, pink.b, purple.b, purple.r],
		pink.r > pink.b and pink.r > pink.g and purple.b > purple.r and purple.b > purple.g
		and daisy.r > 0.95 and daisy.g > 0.95 and daisy.b > 0.9
		and not pink.is_equal_approx(purple) and not pink.is_equal_approx(daisy)
		and not PropLayer._bloom_tone_color(GrassCarpet.BLOOM_HEATH, 0.3).is_equal_approx(purple))
	# classify over a real-ish field: all five kinds appear, red stays sparse.
	var kinds := {}
	var reds: int = 0
	var blooms: int = 0
	var seeds: int = 0
	for i in range(4000):
		var dir: Vector3 = Vector3(0.1 + float(i) * 0.0007, 0.5, 0.3 - float(i) * 0.0004).normalized()
		var c: Dictionary = GrassCarpet.classify(dir, lush, float(i) * 0.37, 1.0)
		if int(c["bloom"]) != GrassCarpet.BLOOM_NONE:
			blooms += 1
			kinds[int(c["bloom"])] = int(kinds.get(int(c["bloom"]), 0)) + 1
		if bool(c["red"]):
			reds += 1
		if bool(c["seed"]):
			seeds += 1
	_check("P6 classify field: blooms %d in %d kinds %s, seeds %d, red accents sparse (%d)" % [blooms, kinds.size(), str(kinds.keys()), seeds, reds],
		blooms > 150 and seeds > 200 and kinds.has(GrassCarpet.BLOOM_DAISY) and kinds.has(GrassCarpet.BLOOM_PINK)
		and kinds.has(GrassCarpet.BLOOM_PURPLE) and reds > 0 and reds < blooms / 4)


# ---- F: distant meadow blend ----------------------------------------------


func _test_far_meadow() -> void:
	var src: String = FileAccess.get_file_as_string(SHADER_PATH)
	var tex_uniforms: int = 0
	for line in src.split("\n"):
		if line.strip_edges().begins_with("uniform sampler"):
			tex_uniforms += 1
	_check("F1 terrain_splat.gdshader declares the meadow blend uniforms and no new sampler (%d sampler uniforms)" % tex_uniforms,
		tex_uniforms == 3 and src.contains("uniform float u_meadow_far : hint_range(0.0, 1.0) = 0.0;")
		and src.contains("uniform float u_meadow_far_start") and src.contains("uniform float u_meadow_far_end"))
	# T146: the far blend covers EVERY layer (grass, gravel, stone, earth) and
	# breaks its hand-over along the slow field; the per-biome palette is
	# driven by the same wetness/warmth/patch/high-ground inputs as before.
	_check("F2 the blend is driven by the grass law's weights: grass channel, wetness->moisture, grass tint warmth, dry/lush patch",
		src.contains("float far_w = smoothstep(u_meadow_far_start, u_meadow_far_end, cam_m + far_break);")
		and src.contains("float far_k = far_w * (1.0 - snow_cover_w) * (1.0 - trail_cover) * u_meadow_far;")
		and src.contains("float bm_moist = clamp((bm_wet - 0.08) / 0.50, 0.0, 1.0);")
		and src.contains("float bm_warm = (v_tint.r - 0.78 * v_tint.g) / 0.30;")
		and src.contains("if (bm_moist >= 0.68) {")
		and src.contains("bm_dry = clamp(bm_dry * (1.0 - clamp((bm_wet - 0.55) / 0.20, 0.0, 1.0)) + (patch - 0.5) * 0.30, 0.0, 1.0);"))
	_check("F3 the blend mixes the ground albedo toward the biome palette over ALL layers after the far hill form (grass lush -> olive -> gold; warm gravel; cold stone; earth)",
		src.contains("vec3 m_grass = mix(m_lush, m_olive, smoothstep(0.24, 0.58, bm_dry));")
		and src.contains("m_grass = mix(m_grass, m_gold, smoothstep(0.58, 0.86, bm_dry));")
		and src.contains("float w_gravel = w.a + w2.x;")
		and src.contains("vec3 m_far = (m_grass * w_grass + m_gravel * w_gravel + m_stone * w_stone + m_earth * w_earth) / w_sum;")
		and src.contains("albedo.rgb = mix(albedo.rgb, m_far, far_k);")
		and src.find("albedo.rgb *= mix(1.0, 1.0 - 0.42 * hill_form, far_mix);") < src.find("float far_w = smoothstep(u_meadow_far_start, u_meadow_far_end, cam_m + far_break);")
		and src.find("albedo.rgb = mix(albedo.rgb, m_far, far_k);") < src.find("albedo.rgb *= u_ground_gain;"))
	var sh: Shader = load(SHADER_PATH) as Shader
	var names: Array = []
	if sh != null:
		for u in sh.get_shader_uniform_list():
			names.append(str(u["name"]))
	_check("F4 the shader parses and exposes u_meadow_far, u_meadow_far_start, u_meadow_far_end, u_ground_mix",
		sh != null and names.has("u_meadow_far") and names.has("u_meadow_far_start") and names.has("u_meadow_far_end") and names.has("u_ground_mix"))
	# Clipmap binding rides the tier's own grass stop radius.
	var cm = GlobeClipmap.new()
	cm.radius = RADIUS
	cm.provider = TerrainProvider.new()
	var mat: ShaderMaterial = cm._skin_material()
	var mf = mat.get_shader_parameter("u_meadow_far") if mat != null else null
	var ms = mat.get_shader_parameter("u_meadow_far_start") if mat != null else null
	var me = mat.get_shader_parameter("u_meadow_far_end") if mat != null else null
	_check("F5 MEDIUM skin material binds u_meadow_far %.2f, band %.1f .. %.1f m (0.85x / 1.6x of the 130 m stop radius)" % [
		float(mf) if mf != null else -1.0, float(ms) if ms != null else -1.0, float(me) if me != null else -1.0],
		mf != null and float(mf) > 0.5 and ms != null and is_equal_approx(float(ms), 130.0 * 0.85)
		and me != null and is_equal_approx(float(me), 130.0 * 1.60))
	QualityTier.install(QualityTier.LOW, {"grass": 0.35})
	var cm_lo = GlobeClipmap.new()
	cm_lo.radius = RADIUS
	cm_lo.provider = TerrainProvider.new()
	var mat_lo: ShaderMaterial = cm_lo._skin_material()
	var ms_lo = mat_lo.get_shader_parameter("u_meadow_far_start") if mat_lo != null else null
	QualityTier.install(QualityTier.HIGH, {"grass": 1.0})
	var cm_hi = GlobeClipmap.new()
	cm_hi.radius = RADIUS
	cm_hi.provider = TerrainProvider.new()
	var mat_hi: ShaderMaterial = cm_hi._skin_material()
	var ms_hi = mat_hi.get_shader_parameter("u_meadow_far_start") if mat_hi != null else null
	_check("F6 LOW binds the 70 m band (%.1f m) and HIGH the 210 m band (%.1f m)" % [
		float(ms_lo) if ms_lo != null else -1.0, float(ms_hi) if ms_hi != null else -1.0],
		ms_lo != null and is_equal_approx(float(ms_lo), 70.0 * 0.85)
		and ms_hi != null and is_equal_approx(float(ms_hi), 210.0 * 0.85))
	QualityTier.install(QualityTier.MEDIUM, {"grass": 0.7})


# ---- W: wading reeds and the water sheet ----------------------------------


func _test_wade_law() -> void:
	_check("W1 wade band: 5 cm too shallow, 0.10-1.00 m wades, 1.2 m too deep",
		not GrassCarpet.wade_ok(_site({"water_gap": -0.05}))
		and GrassCarpet.wade_ok(_site({"water_gap": -0.10}))
		and GrassCarpet.wade_ok(_site({"water_gap": -0.60}))
		and GrassCarpet.wade_ok(_site({"water_gap": -1.00}))
		and not GrassCarpet.wade_ok(_site({"water_gap": -1.20}))
		and not GrassCarpet.wade_ok(_site({"water_gap": 0.0})))
	_check("W2 the sea is never waded (sea_gap <= 0 refuses) and sand-floored ponds pass wade_ok with grass 0",
		not GrassCarpet.wade_ok(_site({"water_gap": -0.5, "sea_gap": 0.0}))
		and GrassCarpet.wade_ok(_site({"grass": 0.0, "sand": 1.0, "water_gap": -0.5, "sea_gap": 30.0})))
	var w0: float = GrassCarpet.wade_weight(_site({"water_gap": -0.10}))
	var wm: float = GrassCarpet.wade_weight(_site({"water_gap": -0.55}))
	var w1: float = GrassCarpet.wade_weight(_site({"water_gap": -1.00}))
	_check("W3 soft water edge: wade density falls from %.2f at the edge to %.2f mid to %.2f at the deep line" % [w0, wm, w1],
		is_equal_approx(w0, 1.0) and wm < w0 and w1 < wm and w1 >= 0.149 and w1 <= 0.151)
	var wade_site: Dictionary = _site({"grass": 0.0, "sand": 1.0, "water_gap": -0.5, "sea_gap": 30.0, "moisture": 0.8, "wet": 0.9})
	var c: Dictionary = GrassCarpet.classify(Vector3(0.3, 0.4, 0.5).normalized(), wade_site, 0.7, 0.65)
	_check("W4 a wading site classifies as REED (green, no blooms, no red) even on the sand-floored bed",
		int(c["species"]) == GrassCarpet.SPECIES_REED and int(c["bloom"]) == GrassCarpet.BLOOM_NONE
		and not bool(c["red"]) and float(c["dry"]) <= 0.36 + 0.001
		and GrassCarpet.species_for(wade_site, 0.9) == GrassCarpet.SPECIES_REED)
	# Soft land edge: reed-band density rises toward the waterline.
	var dw_far: float = GrassCarpet.density_w(_site({"water_gap": 1.0}))
	var dw_mid: float = GrassCarpet.density_w(_site({"water_gap": 0.5}))
	var dw_line: float = GrassCarpet.density_w(_site({"water_gap": 0.0}))
	var dw_dry: float = GrassCarpet.density_w(_site({"water_gap": 30.0}))
	_check("W5 soft land edge: reed density %.2f at 1.0 m from water, %.2f at 0.5 m, %.2f at the line; dry grass stays %.2f" % [dw_far, dw_mid, dw_line, dw_dry],
		dw_far < dw_mid and dw_mid < dw_line and dw_line <= 1.0 and dw_far > 0.4 and is_equal_approx(dw_dry, 1.0))
	# Lattice shore-grass read: a wading reed needs a grass-splat corner in
	# its own cell.
	var n: int = GrassCarpet.LAT_N
	var stride: int = GrassCarpet.LAT_STRIDE
	var sand: Dictionary = _site({"grass": 0.0, "sand": 1.0, "water_gap": -0.5})
	var lake_only: PackedFloat32Array = _lat_buf(func(_k): return sand)
	var pure: Dictionary = _site()
	var shore_corner: int = 6 * n + 4
	var shore_buf: PackedFloat32Array = _lat_buf(func(k): return pure if k == shore_corner else sand)
	var u_c: float = 4.5 / float(n - 1)
	var v_c: float = 6.5 / float(n - 1)
	var u_open: float = 1.5 / float(n - 1)
	_check("W6 lattice_shore_grass: 0 in open water cells, %.2f in the cell touching grass-splat shore" % GrassCarpet.lattice_shore_grass(shore_buf, u_c, v_c),
		GrassCarpet.lattice_shore_grass(lake_only, u_c, v_c) == 0.0
		and GrassCarpet.lattice_shore_grass(shore_buf, u_c, v_c) >= GrassCarpet.SPLAT_MIN_GRASS
		and GrassCarpet.lattice_shore_grass(shore_buf, u_open, v_c) == 0.0)


# ---- T: real-provider streaming -------------------------------------------


func _test_streaming() -> void:
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		_check("T streaming legs skipped: no world content in this mode (informational)", true)
		return
	var layer = _make_layer(prov)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	layer._grass_viewer = dir
	var prof: Dictionary = GrassCarpet.tier_profile()
	var radius: float = float(prof["radius_m"])
	var band: float = GrassCarpet.band_m(radius)
	var keys: Array = PropChunk.chunks_in_radius(dir, band / RADIUS, 6)
	var totals := {}
	var chunk_grass := {}
	var chunks: int = 0
	var spawn_key: int = PropChunk.chunk_for_dir(dir, 6)
	var band_t0: int = Time.get_ticks_usec()
	for k in keys:
		if PropChunk.chunk_center_dir(k, 6).angle_to(dir) * RADIUS > band:
			continue
		if PropChunk.chunk_edge_dist_m(dir, k, RADIUS, 6) > radius + 1.0:
			continue
		var cnode := Node3D.new()
		get_root().add_child(cnode)
		layer._grass_enqueue(k, cnode)
		_drain(layer, k, 50.0)
		chunks += 1
		for ch in cnode.get_children():
			if ch is MultiMeshInstance3D:
				totals[ch.name] = int(totals.get(ch.name, 0)) + ch.multimesh.instance_count
				if ch.name == "Grass":
					chunk_grass[k] = ch.multimesh.instance_count
	var band_ms: float = (Time.get_ticks_usec() - band_t0) / 1000.0
	var grass_n: int = int(totals.get("Grass", 0))
	var total_n: int = 0
	for kk in totals:
		total_n += int(totals[kk])
	_check("T1 MEDIUM spawn band (%d chunks): %d base clumps, %d instances in %.0f ms derive CPU [was 6,856 clumps / 14,480 instances, control 37,791]" % [
		chunks, grass_n, total_n, band_ms],
		chunks >= 3 and grass_n > 18000 and grass_n < 37791 and grass_n > 6856 * 2
		and int(totals.get("GrassLush", 0)) == grass_n
		and int(totals.get("GrassSeeds", 0)) > 500 and int(totals.get("GrassBlooms", 0)) > 400
		and int(totals.get("GrassRed", 0)) > 20)
	# SPAWN_CENTER sits on the corner where four chunk cells meet on two faces,
	# so the disc is split four ways; report the fullest chunk as well as the
	# band total (21.4k).
	var best_key: int = spawn_key
	var best_n: int = 0
	for kk in chunk_grass:
		if int(chunk_grass[kk]) > best_n:
			best_n = int(chunk_grass[kk])
			best_key = kk
	var spawn_blades: Array = layer.by_key.get(best_key, [])
	var spawn_clumps: int = 0
	var kinds := {}
	var seeds: int = 0
	var reds: int = 0
	var blooms: int = 0
	var lush_only: bool = true
	for b in spawn_blades:
		if int(b.get("species", -1)) != GrassCarpet.SPECIES_LUSH:
			lush_only = false
		if bool(b.get("seed", false)):
			seeds += 1
		if int(b.get("bloom", 0)) != 0:
			blooms += 1
			kinds[int(b["bloom"])] = int(kinds.get(int(b["bloom"]), 0)) + 1
		if bool(b.get("red", false)):
			reds += 1
	spawn_clumps = spawn_blades.size()
	_check("T2 fullest spawn-band chunk at MEDIUM: %d clumps (round-2 whole band was 6,856; band now %d), all lush; seeds %d, blooms %d in %d kinds %s, red %d" % [
		spawn_clumps, grass_n, seeds, blooms, kinds.size(), str(kinds.keys()), reds],
		spawn_clumps > 9000 and spawn_clumps < 12500 and lush_only
		and seeds > 300 and blooms > 150 and kinds.size() >= 3
		and kinds.has(GrassCarpet.BLOOM_DAISY) and (kinds.has(GrassCarpet.BLOOM_PINK) or kinds.has(GrassCarpet.BLOOM_PURPLE))
		and reds > 10 and reds < blooms / 3)
	var spawn_far: float = 0.0
	var outside: int = 0
	var gate_ok: bool = true
	for b in spawn_blades:
		var dist: float = (b["dir"] as Vector3).angle_to(dir) * RADIUS
		spawn_far = maxf(spawn_far, dist)
		if dist > radius + 0.01:
			outside += 1
	_check("T3 every spawn blade stops at the 130 m radius (max %.1f m, %d outside) and stands where the splat says grass" % [spawn_far, outside],
		outside == 0 and spawn_far > radius * 0.8 and spawn_far <= radius + 0.01)
	var sample_ok: bool = true
	for i in range(0, spawn_blades.size(), maxi(1, spawn_blades.size() / 40)):
		if not GrassCarpet.splat_ok(prov.grass_ground(spawn_blades[i]["dir"])):
			sample_ok = false
	_check("T4 sampled spawn blades (40) stand on grass-splat ground", sample_ok)

	# Lake chunk: wading reeds in the shallow pond beside grass-splat shore.
	var lake_dir: Vector3 = (TerrainGen.SPAWN_CENTER * RADIUS + LAKE_SHORE_WORLD).normalized()
	var lake_key: int = PropChunk.chunk_for_dir(lake_dir, 6)
	layer._grass_viewer = lake_dir
	var lake_node := Node3D.new()
	get_root().add_child(lake_node)
	layer._grass_enqueue(lake_key, lake_node)
	_drain(layer, lake_key, 50.0)
	var lake_blades: Array = layer.by_key.get(lake_key, [])
	var reeds: Array = []
	var lake_lush: int = 0
	for b in lake_blades:
		var spn: int = int(b.get("species", -1))
		if spn == GrassCarpet.SPECIES_REED:
			reeds.append(b)
		elif spn == GrassCarpet.SPECIES_LUSH:
			lake_lush += 1
	var wade_n: int = 0
	var land_n: int = 0
	var wade_sand: int = 0
	var d_min: float = 99.0
	var d_max: float = 0.0
	var bad: int = 0
	for rb in reeds:
		var g: Dictionary = prov.grass_ground(rb["dir"])
		if GrassCarpet.wade_ok(g):
			wade_n += 1
			var dd: float = GrassCarpet.wade_depth(g)
			d_min = minf(d_min, dd)
			d_max = maxf(d_max, dd)
			# Reeds only: a sand-floored pond bed (the splat gate refuses it
			# to field grass) still takes wading reeds when the cell touches
			# grass-splat shore.
			if not GrassCarpet.splat_ok(g):
				wade_sand += 1
		elif GrassCarpet.splat_ok(g) and GrassCarpet.shore_k(g) >= GrassCarpet.REED_SHORE_MIN:
			land_n += 1
		else:
			bad += 1
	_check("T5 lake chunk: %d reeds (%d wading %.2f-%.2f m deep, %d of them on refused sand-floored bed, %d on the land reed band, %d bad) beside %d lush clumps" % [
		reeds.size(), wade_n, d_min if wade_n > 0 else 0.0, d_max, wade_sand, land_n, bad, lake_lush],
		reeds.size() > 300 and wade_n >= reeds.size() / 2 and land_n > 0 and bad == 0 and wade_sand > 0
		and d_min >= GrassCarpet.REED_WADE_MIN_M - 0.001 and d_max <= GrassCarpet.REED_WADE_MAX_M + 0.001 and lake_lush > 200)
	var lake_nodes: Dictionary = layer._chunk_nodes.get(lake_key, {})
	_check("T6 lake chunk builds GrassReeds and reed plumes (%s)" % str(lake_nodes.keys()),
		lake_nodes.has("GrassReeds") and lake_nodes["GrassReeds"].multimesh.instance_count == reeds.size()
		and lake_nodes.has("GrassSeeds") and lake_nodes["GrassSeeds"].multimesh.instance_count > 0)

	# Drawn water sheet beside the reeds: the 0.35 m clearance rule is intact.
	var cm = GlobeClipmap.new()
	cm.radius = RADIUS
	cm.provider = prov
	cm._sea = prov.sea_level()
	cm.terrain_on = true
	var ref := Vector3.UP if absf(lake_dir.y) < 0.9 else Vector3.RIGHT
	var ex: Vector3 = ref.cross(lake_dir).normalized()
	var ey: Vector3 = lake_dir.cross(ex)
	var pond_dir := Vector3.ZERO
	var pond_ws: float = 0.0
	for iy in range(-12, 13):
		for ix in range(-12, 13):
			var w: Vector3 = ((lake_dir * RADIUS + ex * (float(ix) * 4.0) + ey * (float(iy) * 4.0)) / RADIUS).normalized()
			var g: Dictionary = prov.grass_ground(w)
			if float(g["water_gap"]) <= -0.55 and float(g["sea_gap"]) > 5.0:
				pond_dir = w
				pond_ws = float(g["height"]) - float(g["water_gap"])
				break
		if pond_dir != Vector3.ZERO:
			break
	if pond_dir == Vector3.ZERO:
		_check("T7 pond scan: no >= 0.55 m deep pond within 48 m of the lake shore (informational)", false)
	else:
		var tri: Array = [
			((pond_dir * RADIUS + ex * 1.2) / RADIUS).normalized(),
			((pond_dir * RADIUS - ex * 0.6 + ey * 1.0) / RADIUS).normalized(),
			((pond_dir * RADIUS - ex * 0.6 - ey * 1.0) / RADIUS).normalized(),
		]
		var surf: Array = []
		for td in tri:
			surf.append(prov.water_surface(td))
		var deep_g: Array = [float(surf[0]) - 0.60, float(surf[1]) - 0.60, float(surf[2]) - 0.60]
		var shal_g: Array = [float(surf[0]) - 0.60, float(surf[1]) - 0.60, float(surf[2]) - 0.05]
		var edge_g: Array = [float(surf[0]) - 0.60, float(surf[1]) - 0.60, float(surf[2]) - 0.12]
		var r_deep: Array = cm._water_arrays_for(tri, deep_g)
		var r_shal: Array = cm._water_arrays_for(tri, shal_g)
		var r_edge: Array = cm._water_arrays_for(tri, edge_g)
		# T146: the sheet's shallow line dropped 0.35 -> 0.10 m (= the wading
		# reed line, WaterClarity.SHEET_MIN_DEPTH) so the 0.10-0.35 m fringe
		# the reeds stand in is drawn water, not bare wet ground.
		_check("T7 drawn water sheet: a 0.60 m pond triangle draws (tris %d), a 0.05 m corner is refused, a 0.12 m corner draws (shallow line = %.2f m)" % [
			int(r_deep[1]), GlobeClipmap.WATER_BEACH_MIN],
			int(r_deep[1]) == 1 and r_deep[0] != null and int(r_shal[1]) == 0 and r_shal[0] == null
			and int(r_edge[1]) == 1 and is_equal_approx(GlobeClipmap.WATER_BEACH_MIN, 0.10)
			and is_equal_approx(GlobeClipmap.WATER_BEACH_MIN, GrassCarpet.REED_WADE_MIN_M))
		# The reeds beside that pond: every wading reed (depth >= 0.10 m) now
		# stands inside drawn water, and some stand in the old 0.10-0.35 band.
		var in_sheet: int = 0
		for rb in reeds:
			var gg: Dictionary = prov.grass_ground(rb["dir"])
			var dep: float = GrassCarpet.wade_depth(gg)
			if GrassCarpet.wade_ok(gg) and dep >= GrassCarpet.REED_WADE_MIN_M:
				in_sheet += 1
		_check("T8 wading reeds stand in drawn water (depth > %.2f m: %d of %d wading reeds)" % [GlobeClipmap.WATER_BEACH_MIN, in_sheet, wade_n],
		wade_n > 0 and in_sheet == wade_n)

	# Split-derive determinism at the new MEDIUM density: 3 ms slices (the
	# shipped GRASS_BUDGET_MS) are byte-identical to the 50 ms pass above.
	var layer_b = _make_layer(prov)
	layer_b._grass_viewer = dir
	var chunk_b := Node3D.new()
	get_root().add_child(chunk_b)
	layer_b._grass_enqueue(spawn_key, chunk_b)
	var slices: int = 0
	while layer_b._grass_jobs.has(spawn_key) and slices < 20000:
		layer_b._grass_advance(PropLayer.GRASS_BUDGET_MS)
		slices += 1
	var blades_b: Array = layer_b.by_key.get(spawn_key, [])
	var blades_a: Array = layer.by_key.get(spawn_key, [])
	var same: bool = blades_b.size() == blades_a.size() and blades_a.size() > 0
	if same:
		for i in range(blades_a.size()):
			if blades_a[i] != blades_b[i]:
				same = false
				break
	_check("T9 a %d-clump carpet split over 3 ms slices (%d slices) is byte-identical to one 50 ms pass" % [blades_a.size(), slices],
		same and slices > 5)
