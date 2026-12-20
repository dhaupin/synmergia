## test_prop_flora_round10.gd -- AAA round 10 flora and ground-paint checks.
##
##   F1  the two round-10 detail kinds exist (KIND_BERRY, KIND_TALLGRASS),
##       are appended after the round-9 roster and resolve by biome;
##   F2  berry shrubs and tall-grass clumps batch into their named MultiMeshes
##       (BerryBush/Berries, TallGrass/SeedHeads) with the authored counts, and
##       the per-instance builders wrap them in Berry<N> / TallGrass<N> nodes;
##   F3  per-tree crown variants (0..3) keep the lobe count and change the
##       cluster, variant 0 equals the authored lobes, and each species owns
##       its own bark, trunk-height and crown multipliers;
##   F4  the round-10 clump paint drifts toward sun-cured gold as `dry` rises
##       and varies with `tone`; `_clump_dry` is deterministic in [0, 1);
##   F5  moss cap colour varies by direction, is deterministic and cached per
##       quantised colour;
##   F6  the foliage wind shader carries the round-10 second gust swell and
##       blade shimmer (still reading the wind uniforms).
## Run: godot --headless --path . --script res://tests/test_prop_flora_round10.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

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


func _mmi_counts(node: Node) -> Dictionary:
	var got: Dictionary = {}
	for ch in node.get_children():
		if ch is MultiMeshInstance3D and ch.multimesh != null:
			got[String(ch.name)] = int(ch.multimesh.instance_count)
	return got


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	root.add_child(parent)
	layer.configure(Provider.new(), 20000.0, parent, 6)
	layer.ground_lift = 0.52
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER

	# --- F1: the round-10 kinds are appended and reachable by biome --------
	_check("F1a round-10 kinds are appended after STUMP (berry %d, tallgrass %d, stumps %d)" % [
		PropLayer.KIND_BERRY, PropLayer.KIND_TALLGRASS, PropLayer.KIND_STUMP],
		PropLayer.KIND_BERRY > PropLayer.KIND_STUMP
		and PropLayer.KIND_TALLGRASS > PropLayer.KIND_BERRY
		and PropLayer.KIND_BERRY != PropLayer.KIND_TALLGRASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var counts: Dictionary = {}
	for bi in [TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.GRASSLAND,
			TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.SAVANNA]:
		counts[bi] = {}
		for _i in range(2500):
			var kd: int = layer._detail_kind(bi, rng)
			counts[bi][kd] = int(counts[bi].get(kd, 0)) + 1
	for bi in [TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.GRASSLAND,
			TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.SAVANNA]:
		var want_berry: bool = bi != TerrainGen.BiomeId.TUNDRA
		var n_berry: int = int(counts[bi].get(PropLayer.KIND_BERRY, 0))
		var n_tall: int = int(counts[bi].get(PropLayer.KIND_TALLGRASS, 0))
		_check("F1b biome %d carries tall grass (%d) and berry shrubs (%d)" % [int(bi), n_tall, n_berry],
			n_tall > 0 and (n_berry > 0 or not want_berry))
	var desert_berry: int = 0
	var desert_tall: int = 0
	for _i in range(2000):
		var kd2: int = layer._detail_kind(TerrainGen.BiomeId.DESERT, rng)
		if kd2 == PropLayer.KIND_BERRY:
			desert_berry += 1
		elif kd2 == PropLayer.KIND_TALLGRASS:
			desert_tall += 1
	_check("F1c desert keeps its own roster (berry %d, tallgrass %d)" % [desert_berry, desert_tall],
		desert_berry == 0 and desert_tall == 0)

	# --- F2: batch builders and per-instance wrappers ----------------------
	var bh := Node3D.new()
	root.add_child(bh)
	layer._build_detail_batch([
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_BERRY, "dir": spawn,
			"h": 5.0, "bid": 1, "site_id": "t_berry", "r_b": 0.5, "h_b": 0.8,
			"berry_n": 7, "tint": 0.4, "yaw": 0.2},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_TALLGRASS, "dir": spawn,
			"h": 5.0, "bid": 1, "site_id": "t_tall", "h_t": 0.9, "n": 5,
			"tint": 0.3, "yaw": 0.5},
	], bh)
	var got: Dictionary = _mmi_counts(bh)
	_check("F2a berry batch parts + counts (BerryBush=%d Berries=%d)" % [
		int(got.get("BerryBush", 0)), int(got.get("Berries", 0))],
		int(got.get("BerryBush", 0)) == 1 and int(got.get("Berries", 0)) == 7)
	_check("F2b tall-grass batch parts + counts (TallGrass=%d SeedHeads=%d)" % [
		int(got.get("TallGrass", 0)), int(got.get("SeedHeads", 0))],
		int(got.get("TallGrass", 0)) == 5 and int(got.get("SeedHeads", 0)) == 5)
	var bh2 := Node3D.new()
	root.add_child(bh2)
	# The per-instance berry/tall-grass builders were a second copy of the batch
	# law and are gone; a lone detail now paints through the same batch (F2a/F2b
	# pin the chunk path, this pins the single-detail path).
	layer._build_detail_batch([
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_BERRY,
			"dir": spawn, "h": 5.0, "r_b": 0.4, "h_b": 0.7, "berry_n": 4, "tint": 0.6,
			"yaw": 0.1},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_TALLGRASS,
			"dir": spawn, "h": 5.0, "h_t": 0.8, "n": 3, "tint": 0.5, "yaw": 0.3},
	], bh2)
	var got2: Dictionary = _mmi_counts(bh2)
	_check("F2c a lone berry + tall-grass detail paints through the batch law",
		int(got2.get("BerryBush", 0)) == 1 and int(got2.get("Berries", 0)) == 4
		and int(got2.get("TallGrass", 0)) == 3 and int(got2.get("SeedHeads", 0)) == 3)

	# --- F3: tree crown variants and species bark paint -------------------
	var broad: Dictionary = PropLayer.TREE_SHAPE[TerrainGen.TreeSpecies.BROADLEAF]
	var base_lobes: Array = layer._tree_lobes(broad)
	var v0: Array = layer._tree_variant_lobes(broad, 0)
	_check("F3a variant 0 equals the authored lobes", v0.size() == base_lobes.size()
		and v0[0][1] == base_lobes[0][1] and v0[0][3] == base_lobes[0][3])
	var seen_frac: Dictionary = {}
	var varied: bool = false
	var same_count: bool = true
	for v in range(4):
		var lobes: Array = layer._tree_variant_lobes(broad, v)
		if lobes.size() != base_lobes.size():
			same_count = false
		if v > 0 and (absf(float(lobes[0][0]) - float(v0[0][0])) > 0.001
				or absf(float(lobes[0][3]) - float(v0[0][3])) > 0.001
				or absf(float(lobes[0][1]) - float(v0[0][1])) > 0.001):
			varied = true
		var vi: int = layer._tree_variant({"yaw": 0.3 + 0.5 * float(v), "tint_r": 0.2})
		seen_frac[fposmod(float(vi), 4.0)] = true
	_check("F3b variants keep the lobe count and reshape the cluster", same_count and varied)
	var t0: int = layer._tree_variant({"yaw": 0.1, "tint_r": 0.2})
	var t1: int = layer._tree_variant({"yaw": 2.4, "tint_r": 0.7})
	_check("F3c tree variant is deterministic in 0..3 and varies per tree (%d, %d)" % [t0, t1],
		t0 >= 0 and t0 <= 3 and t1 >= 0 and t1 <= 3 and t0 != t1
		and layer._tree_variant({"yaw": 0.1, "tint_r": 0.2}) == t0)
	var species_ok: bool = true
	var bark_set: Dictionary = {}
	var bmat_set: Dictionary = {}
	for sp in PropLayer.TREE_SHAPE.keys():
		var sh: Dictionary = PropLayer.TREE_SHAPE[sp]
		if not sh.has("bark") or not sh.has("trunk_mul") or not sh.has("crown_mul"):
			species_ok = false
			continue
		bark_set[sh["bark"]] = true
		var m: StandardMaterial3D = layer._bark_material_for(sh)
		if m == null:
			species_ok = false
		else:
			bmat_set[m] = true
			# Bucket paint quantises to 1/16, so allow one step of slack.
			var bc: Color = sh["bark"]
			var off_r: bool = absf(m.albedo_color.r - bc.r) > 0.07
			var off_g: bool = absf(m.albedo_color.g - bc.g) > 0.07
			if off_r or off_g:
				species_ok = false
	_check("F3d every species owns bark/trunk/crown multipliers (%d species, %d barks)" % [
		PropLayer.TREE_SHAPE.size(), bark_set.size()],
		species_ok and PropLayer.TREE_SHAPE.size() >= 6 and bark_set.size() >= 5)
	_check("F3e bark materials are per-species buckets (%d distinct of %d barks)" % [
		bmat_set.size(), bark_set.size()],
		bmat_set.size() >= 5 and bmat_set.size() <= bark_set.size()
		and layer._bark_material_for(broad) == layer._bark_material_for(broad))

	# --- F4: clump paint and dry law --------------------------------------
	var g00: Color = layer._grass_tone_color(0.0, 0.0)
	var g10: Color = layer._grass_tone_color(1.0, 0.0)
	var g01: Color = layer._grass_tone_color(0.0, 0.2)
	var g11: Color = layer._grass_tone_color(0.0, 1.0)
	_check("F4a grass tone varies with tone (r %.3f vs %.3f) and is dry-stable below 0.72" % [
		g00.r, g10.r], absf(g00.r - g10.r) > 0.05 and g00.is_equal_approx(g01))
	_check("F4b dry grass drifts toward sun-cured gold (r %.3f -> %.3f, g %.3f -> %.3f)" % [
		g00.r, g11.r, g00.g, g11.g], g11.r > g00.r + 0.03 and g11.b < g00.b - 0.02)
	var u00: Color = layer._tuft_tone_color(0.0, 0.0)
	var u10: Color = layer._tuft_tone_color(1.0, 0.0)
	var u11: Color = layer._tuft_tone_color(0.0, 1.0)
	_check("F4c tuft tone varies with tone and dry (r %.3f, %.3f, %.3f)" % [u00.r, u10.r, u11.r],
		not u00.is_equal_approx(u10) and not u00.is_equal_approx(u11)
		and u11.r > u00.r and u11.b < u00.b)
	var d1: float = layer._clump_dry(spawn, 0.4)
	var d2: float = layer._clump_dry(spawn, 0.4)
	var d3: float = layer._clump_dry(Vector3(0.3, 0.2, -0.9).normalized(), 0.4)
	_check("F4d clump dry factor is deterministic in [0, 1) and varies by site (%.3f, %.3f)" % [
		d1, d3], d1 >= 0.0 and d1 < 1.0 and d1 == d2 and d1 != d3)

	# --- F5: moss colour variety ------------------------------------------
	var m1: Vector3 = Vector3(0.3, 0.2, 0.9).normalized()
	var m2: Vector3 = Vector3(-0.6, 0.4, 0.5).normalized()
	var mc1: Color = layer._moss_color_for(m1)
	var mc2: Color = layer._moss_color_for(m2)
	_check("F5a moss colour is deterministic and varies by direction",
		mc1.is_equal_approx(layer._moss_color_for(m1)) and not mc1.is_equal_approx(mc2)
		and mc1.g > mc1.r and mc1.g > mc1.b)
	var mm1: StandardMaterial3D = layer._moss_material_for(m1)
	var mm1b: StandardMaterial3D = layer._moss_material_for(m1)
	_check("F5b moss material is cached per direction", mm1 != null and mm1 == mm1b)

	# --- F6: foliage wind shader round-10 harmonics -----------------------
	var f: FileAccess = FileAccess.open("res://data/shaders/foliage_wind.gdshader", FileAccess.READ)
	var src: String = f.get_as_text() if f != null else ""
	_check("F6a foliage wind shader carries the second gust swell and shimmer",
		src.find("gust_b") >= 0 and src.find("shimmer") >= 0
		and src.find("gust_a") >= 0 and src.find("sin(t * 3.3") >= 0)
	_check("F6b foliage wind shader still reads wind_dir/wind_speed/wind_strength uniforms",
		src.find("wind_dir") >= 0 and src.find("wind_speed") >= 0 and src.find("wind_strength") >= 0)

	print("test_prop_flora_round10: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
