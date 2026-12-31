## test_grass_carpet_t143 -- the T143 grass-carpet laws and builders.
##
## The round adds the real grass carpet: splat-gated placement (grass only
## where the terrain's own splat says grass), per-biome species and colour
## (lush / olive / golden / reeds) read from the splat weights and wetness,
## a distance falloff that stops at each tier's own radius, sparse seed-head,
## wildflower and red-accent layers, one TIME-driven wind with a travelling
## gust front shared with the base carpet, and a zero-texture WebGL2-safe
## material with a flatter LOW-tier look.
##   L  tier profiles: own budget, radius, detail; LOW flat, MEDIUM/HIGH not
##   S  splat gate: rock / sand / snow / scree / litter / dirt refused
##   P  species: lush / olive / gold / reed from splat weights + wetness
##   F  distance falloff: full near, smooth taper, exactly 0 at the radius
##   W  sparse layers: seed heads, wildflower mix, red accents, determinism
##   M  materials + shader: zero samplers, TIME, one wind, flat variant
##   G  meshes: one surface, ground normal, colour gradient, deterministic
##   B  builders: six layers, species partition, flat tier, no stacking
##   T  streaming: legacy stub path, real-provider splat gate + radius,
##      near-water reed line, split-derive determinism
## Run: godot --headless --path . --script res://tests/test_grass_carpet_t143.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const GrassCarpet = preload("res://core/world/grass_carpet.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const GroundProvider = preload("res://core/world/ground_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const SHADER_PATH := "res://data/shaders/grass_blade.gdshader"
## The lake shore found north of spawn (world offset from spawn, scan
## 2026-12-30): a real waterline where the grass meets the lake.
const LAKE_SHORE_WORLD := Vector3(-29.07, 1077.93, 0.0)

var _pass: int = 0
var _fail: int = 0


class StubProvider extends GroundProvider:
	func ground_height(_dir: Vector3) -> float:
		return 10.0

	func biome_id(_dir: Vector3) -> int:
		return TerrainGen.BiomeId.GRASSLAND

	func sea_level() -> float:
		return -1.0e9

	func tree_density(_bid: int) -> float:
		return 0.0

	func detail_density(_bid: int) -> float:
		return 0.0

	func grass_density(_bid: int) -> float:
		return 90000.0

	func seed_bytes() -> PackedByteArray:
		return PackedByteArray([7, 3, 5, 9])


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


func _make_layer(provider):
	var layer = PropLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(provider, RADIUS, parent, 6)
	return layer


func _drain(layer, key: int, budget: float, guard_max: int = 800) -> int:
	var guard: int = 0
	while layer._grass_jobs.has(key) and guard < guard_max:
		layer._grass_advance(budget)
		guard += 1
	return guard


func _run() -> void:
	_test_tiers()
	_test_splat_gate()
	_test_species()
	_test_falloff()
	_test_layers()
	_test_materials()
	_test_meshes()
	await _test_batches()
	await _test_streaming()
	print("--- GRASS CARPET T143: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _test_tiers() -> void:
	var low: Dictionary = GrassCarpet.tier_profile("low")
	var med: Dictionary = GrassCarpet.tier_profile("medium")
	var high: Dictionary = GrassCarpet.tier_profile("high")
	_check("L1 three tiers, each with its own stop radius (%.0f < %.0f < %.0f m)" % [
		float(low["radius_m"]), float(med["radius_m"]), float(high["radius_m"])],
		float(low["radius_m"]) < float(med["radius_m"]) and float(med["radius_m"]) < float(high["radius_m"]))
	_check("L2 three tiers, each with its own site budget (%.0f < %.0f < %.0f per km2)" % [
		float(low["sites_km2"]), float(med["sites_km2"]), float(high["sites_km2"])],
		float(low["sites_km2"]) < float(med["sites_km2"]) and float(med["sites_km2"]) < float(high["sites_km2"]))
	_check("L3 LOW is the flat tier (no sparse layers); MEDIUM and HIGH are full",
		bool(low["flat"]) and not bool(med["flat"]) and not bool(high["flat"])
		and float(low["detail"]) < float(med["detail"]) and float(med["detail"]) < float(high["detail"]))
	var area: float = PropChunk.chunk_area_km2(RADIUS, 6)
	# T144 raised the MEDIUM/HIGH site budgets past 250k; T146 raised them again
	# to 1.1M / 1.15M sites/km2, so the ordering probe reads a field between the
	# two (1.12M) where the tier sites budget itself still separates MEDIUM from
	# HIGH instead of both clamping to the same number (or the cap alone).
	var n_low: int = GrassCarpet.blade_target(1120000.0, area, "low")
	var n_med: int = GrassCarpet.blade_target(1120000.0, area, "medium")
	var n_high: int = GrassCarpet.blade_target(1120000.0, area, "high")
	var n_low_fixed: int = GrassCarpet.blade_target(1120000.0, area, "low")
	_check("L4 per-chunk budgets are distinct and ordered (low %d, medium %d, high %d)" % [n_low, n_med, n_high],
		n_low > 0 and n_low < n_med and n_med < n_high)
	_check("L4 each tier honours its own cap and zero density grows nothing",
		n_high <= int(high["cap"]) and GrassCarpet.blade_target(0.0, area, "high") == 0
		and n_low == n_low_fixed)
	_check("L5 an unknown tier id falls back to the high profile",
		GrassCarpet.tier_id("bogus") == "high" and GrassCarpet.tier_profile("bogus")["radius_m"] == high["radius_m"])
	# The band always covers the viewer's own chunk centre, whatever the tier.
	var worst_centre_m: float = 250.0
	var ok_band: bool = true
	for t in ["low", "medium", "high"]:
		var r: float = float(GrassCarpet.tier_profile(t)["radius_m"])
		var band: float = GrassCarpet.band_m(r)
		if band < r or band < worst_centre_m or GrassCarpet.keep_m(band) <= band:
			ok_band = false
	_check("L6 every tier's chunk band covers the stop radius and the viewer's own chunk centre", ok_band)


func _test_splat_gate() -> void:
	_check("S1 pure grassland passes the gate", GrassCarpet.splat_ok(_site()))
	var refused: Array = [
		["rock", _site({"grass": 0.40, "rock": 0.45})],
		["sand", _site({"grass": 0.40, "sand": 0.50})],
		["snow", _site({"snow": 0.30})],
		["scree", _site({"grass": 0.40, "scree": 0.40})],
		["litter", _site({"litter": 0.60})],
		["dirt", _site({"dirt": 0.45})],
		["bare", _site({"grass": 0.20, "dirt": 0.80})],
	]
	var bad: Array = []
	for pair in refused:
		if GrassCarpet.splat_ok(pair[1]):
			bad.append(pair[0])
	_check("S2 rock, sand, snow, scree, litter, dirt and bare ground are refused %s" % str(bad), bad.is_empty())
	_check("S3 a dry savanna (grass 0.55, sand 0.46) still grows grass, thinner than pure turf",
		GrassCarpet.splat_ok(_site({"grass": 0.55, "sand": 0.46}))
		and GrassCarpet.density_w(_site({"grass": 0.55, "sand": 0.46})) < GrassCarpet.density_w(_site())
		and GrassCarpet.density_w(_site()) <= 1.0 and GrassCarpet.density_w(_site({"grass": 0.55, "sand": 0.46})) >= 0.30)


func _test_species() -> void:
	var lush := _site()
	var gold := _site({"grass": 0.55, "sand": 0.46, "tr": 1.23, "tg": 1.02, "tb": 0.60, "wet": 0.33, "moisture": 0.49})
	var shore := _site({"water_gap": 0.10})
	var shore_bad := _site({"water_gap": 3.0})
	_check("P1 a wet green field reads lush (dry base %.2f)" % GrassCarpet.dry_base(lush),
		GrassCarpet.dry_base(lush) < 0.10 and GrassCarpet.species_for(lush, 0.0) == GrassCarpet.SPECIES_LUSH)
	_check("P2 a warm dry field reads golden (dry base %.2f)" % GrassCarpet.dry_base(gold),
		GrassCarpet.dry_base(gold) > 0.80 and GrassCarpet.species_for(gold, 0.9) == GrassCarpet.SPECIES_GOLD)
	_check("P3 the middle band reads olive", GrassCarpet.species_for(gold, 0.40) == GrassCarpet.SPECIES_OLIVE)
	_check("P4 at the waterline the species is reed; 3 m away it is not",
		GrassCarpet.species_for(shore, 0.0) == GrassCarpet.SPECIES_REED
		and GrassCarpet.species_for(shore_bad, 0.0) != GrassCarpet.SPECIES_REED)
	_check("P5 near-water wetness keeps a warm site from going golden",
		GrassCarpet.dry_base(_site({"tr": 1.23, "tg": 1.02, "tb": 0.60, "wet": 0.72, "moisture": 0.49}))
		< GrassCarpet.dry_base(gold) * 0.20)
	# Biomes measured on the real provider: grassland lush, savanna golden.
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) > 0.0:
		var g_grass: Dictionary = prov.grass_ground(TerrainGen.SPAWN_CENTER)
		_check("P6 the real spawn ground is pure grass and classifies lush",
			g_grass["grass"] > 0.9 and GrassCarpet.splat_ok(g_grass)
			and GrassCarpet.species_for(g_grass, GrassCarpet.dry_factor(g_grass, 0.5)) == GrassCarpet.SPECIES_LUSH)
	else:
		_check("P6 the real provider has no world content in this mode (informational)", true)
	_check("P7 dry-species paint runs olive -> wheat -> tan as dry rises",
		PropLayer._gold_tone_color(0.5, 0.25).b > PropLayer._gold_tone_color(0.5, 0.95).b
		and PropLayer._gold_tone_color(0.5, 0.95).r > PropLayer._gold_tone_color(0.5, 0.25).r)


func _test_falloff() -> void:
	var r: float = 130.0
	_check("F1 full density at the viewer and still high close by (%.2f, %.2f)" % [
		GrassCarpet.falloff(0.0, r), GrassCarpet.falloff(0.1 * r, r)],
		is_equal_approx(GrassCarpet.falloff(0.0, r), 1.0) and GrassCarpet.falloff(0.1 * r, r) > 0.80)
	var prev: float = 1.0
	var monotone: bool = true
	for i in range(1, 21):
		var v: float = GrassCarpet.falloff(r * float(i) / 20.0, r)
		if v > prev + 0.0001 or v < 0.0:
			monotone = false
		prev = v
	_check("F2 the falloff never rises with distance and stops at the radius (%.3f at 0.9 r)" % GrassCarpet.falloff(0.9 * r, r),
		monotone and is_equal_approx(GrassCarpet.falloff(r, r), 0.0)
		and GrassCarpet.falloff(r * 0.9, r) > 0.0 and GrassCarpet.falloff(r * 0.9, r) < 0.15)
	_check("F3 nothing is placed past the stop radius",
		GrassCarpet.falloff(r + 0.01, r) == 0.0 and GrassCarpet.falloff(500.0, r) == 0.0)
	_check("F4 a wider tier radius carries density further out",
		GrassCarpet.falloff(70.0, 130.0) > 0.3 and GrassCarpet.falloff(70.0, 210.0) > GrassCarpet.falloff(70.0, 130.0))


func _test_layers() -> void:
	var gold := _site({"grass": 0.55, "sand": 0.46, "tr": 1.23, "tg": 1.02, "tb": 0.60, "wet": 0.33, "moisture": 0.49})
	var lush := _site()
	var shore := _site({"water_gap": 0.10})
	var n: int = 4000
	var seeds := {"gold": 0, "lush": 0, "reed": 0}
	var blooms := {"daisy": 0, "butter": 0, "heath": 0, "reed": 0}
	var reds := {"gold": 0, "lush": 0, "reed": 0}
	var species_seen := {}
	var deterministic: bool = true
	for i in range(n):
		var dir: Vector3 = Vector3(0.1 + float(i) * 0.0007, 0.5, 0.3 - float(i) * 0.0004).normalized()
		var yaw: float = float(i) * 0.37
		for pair in [["gold", gold], ["lush", lush], ["reed", shore]]:
			var g: Dictionary = pair[1]
			var c: Dictionary = GrassCarpet.classify(dir, g, yaw, 1.0)
			var c2: Dictionary = GrassCarpet.classify(dir, g, yaw, 1.0)
			if c != c2:
				deterministic = false
			species_seen[int(c["species"])] = true
			var tag: String = pair[0]
			if bool(c["seed"]):
				seeds[tag] += 1
			if int(c["bloom"]) == GrassCarpet.BLOOM_DAISY:
				blooms["daisy"] += 1
			elif int(c["bloom"]) == GrassCarpet.BLOOM_BUTTER:
				blooms["butter"] += 1
			elif int(c["bloom"]) == GrassCarpet.BLOOM_HEATH:
				blooms["heath"] += 1
			elif tag == "reed" and int(c["bloom"]) != GrassCarpet.BLOOM_NONE:
				blooms["reed"] += 1
			if bool(c["red"]):
				reds[tag] += 1
	_check("W1 classify is deterministic", deterministic)
	_check("W2 seed heads are sparse but present on every species (gold %d, lush %d, reed %d of %d)" % [
		seeds["gold"], seeds["lush"], seeds["reed"], n],
		seeds["gold"] > 0 and seeds["lush"] > 0 and seeds["reed"] > 0
		and seeds["gold"] < n / 3 and seeds["reed"] > seeds["lush"])
	_check("W3 wildflowers mix white daisies (majority), butter yellow and pink/purple (d %d, y %d, h %d)" % [
		blooms["daisy"], blooms["butter"], blooms["heath"]],
		blooms["daisy"] > blooms["butter"] + blooms["heath"]
		and blooms["butter"] > 0 and blooms["heath"] > 0 and blooms["reed"] == 0)
	_check("W4 red accents are rare but real on land, never on reeds (gold %d, lush %d, reed %d)" % [
		reds["gold"], reds["lush"], reds["reed"]],
		reds["gold"] > 0 and reds["lush"] > 0 and reds["reed"] == 0
		and reds["lush"] < blooms["daisy"] / 2)
	var flat: Dictionary = GrassCarpet.classify(Vector3(0.3, 0.4, 0.5).normalized(), lush, 0.5, 0.0)
	_check("W5 the flat tier (detail 0) builds no sparse layers",
		not bool(flat["seed"]) and int(flat["bloom"]) == GrassCarpet.BLOOM_NONE and not bool(flat["red"]))
	_check("W6 the bloom mix is daisy-dominant by law",
		GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.30, 1.0) == GrassCarpet.BLOOM_DAISY
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.70, 1.0) == GrassCarpet.BLOOM_BUTTER
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_LUSH, 0.0, 0.90, 1.0) == GrassCarpet.BLOOM_HEATH
		and GrassCarpet.bloom_kind(GrassCarpet.SPECIES_REED, 0.0, 0.10, 1.0) == GrassCarpet.BLOOM_NONE)


func _test_materials() -> void:
	var layer = _make_layer(StubProvider.new())
	var gold: ShaderMaterial = layer._grass_gold_material()
	var reed: ShaderMaterial = layer._reed_material()
	var seedm: ShaderMaterial = layer._seed_head_material()
	var bloom: ShaderMaterial = layer._blossom_material()
	var red: ShaderMaterial = layer._red_accent_material()
	var base: ShaderMaterial = layer._grass_material()
	var sh: Shader = load(SHADER_PATH) as Shader
	_check("M1 the new grass layers use grass_blade.gdshader (zero-texture WebGL2-safe)",
		sh != null and gold is ShaderMaterial and gold.shader == sh and reed.shader == sh
		and seedm.shader == sh and bloom.shader == sh and red.shader == sh
		and layer._grass_gold_material() == gold and layer._reed_material() == reed)
	_check("M2 the base carpet keeps the pinned foliage_wind material",
		base is ShaderMaterial and base.shader != sh and float(base.get_shader_parameter("wind_strength")) > 0.0)
	_check("M3 every grass layer reads ONE wind direction and gust bearing (same as the base carpet)",
		gold.get_shader_parameter("wind_dir") == base.get_shader_parameter("wind_dir")
		and reed.get_shader_parameter("wind_dir") == base.get_shader_parameter("wind_dir")
		and seedm.get_shader_parameter("wind_gust_dir") == base.get_shader_parameter("wind_gust_dir")
		and bloom.get_shader_parameter("wind_gust_dir") == base.get_shader_parameter("wind_gust_dir"))
	var src: String = FileAccess.get_file_as_string(SHADER_PATH)
	var tex: Shader = sh
	_check("M4 grass_blade.gdshader has no texture samplers, no screen/depth reads and no unshaded/emission path",
		not src.contains("sampler") and not src.contains("hint_screen_texture") and not src.contains("hint_depth_texture")
		and not src.contains("unshaded") and not src.contains("EMISSION"))
	_check("M5 grass_blade.gdshader runs on the one global TIME with a travelling gust (gpos wave)",
		src.contains("TIME") and src.contains("wind_gust_dir") and src.contains("gpos")
		and not src.contains("wind_time") and tex != null)
	var flat_mat: ShaderMaterial = layer._grass_gold_material(true)
	_check("M6 the flat LOW-tier material is its own cached material with wind_flat 1",
		flat_mat != gold and float(flat_mat.get_shader_parameter("wind_flat")) == 1.0
		and float(gold.get_shader_parameter("wind_flat")) == 0.0
		and layer._grass_gold_material(true) == flat_mat and src.contains("wind_flat"))
	var strength_ok: bool = float(gold.get_shader_parameter("wind_strength")) > 0.0 \
		and float(reed.get_shader_parameter("wind_strength")) > 0.0 \
		and float(seedm.get_shader_parameter("wind_strength")) > 0.0 \
		and float(bloom.get_shader_parameter("wind_strength")) > 0.0
	_check("M7 every layer binds a positive sway strength and span", strength_ok
		and float(gold.get_shader_parameter("wind_height")) > 0.0
		and float(bloom.get_shader_parameter("far_fade_end")) > float(bloom.get_shader_parameter("far_fade_start")))


func _test_meshes() -> void:
	var layer = _make_layer(StubProvider.new())
	var other = _make_layer(StubProvider.new())
	var meshes: Array = [
		["tall lush clump", layer._shared_grass_lush_mesh(), other._shared_grass_lush_mesh(), 0.6, 1.3],
		["gold clump", layer._shared_grass_gold_mesh(), other._shared_grass_gold_mesh(), 0.6, 1.3],
		["reed clump", layer._shared_reed_mesh(), other._shared_reed_mesh(), 0.6, 1.4],
		["seed head", layer._shared_seed_head_mesh(), other._shared_seed_head_mesh(), 0.5, 1.0],
		["blossom", layer._shared_blossom_mesh(), other._shared_blossom_mesh(), 0.4, 0.8],
		["red accent", layer._shared_red_accent_mesh(), other._shared_red_accent_mesh(), 0.2, 0.7],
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
		for c in cols:
			lo = minf(lo, c.get_luminance())
			hi = maxf(hi, c.get_luminance())
		for nn in nrm:
			if nn.normalized().distance_to(Vector3.UP) > 0.002:
				off_n += 1
		var max_y: float = 0.0
		for v in verts:
			max_y = maxf(max_y, v.y)
		var arr2: Array = (row[2] as Mesh).surface_get_arrays(0)
		var same: bool = (arr2[Mesh.ARRAY_VERTEX] as PackedVector3Array) == verts \
			and (arr2[Mesh.ARRAY_COLOR] as PackedColorArray) == cols
		_check("G %s: one surface, %d verts, ground normals (%d off), colour gradient %.2f, height %.2f m, deterministic" % [
			row[0], verts.size(), off_n, hi - lo, max_y],
			mesh.get_surface_count() == 1 and cols.size() == verts.size() and off_n == 0
			and hi - lo >= 0.08 and max_y >= float(row[3]) and max_y <= float(row[4]) and same)
	var base: Mesh = layer._shared_grass_mesh()
	_check("G the pinned lush clump is unchanged (42 verts)",
		(base.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 42)


func _blade(dir: Vector3, species: int, extra: Dictionary = {}) -> Dictionary:
	var b := {"dir": dir, "h": 12.0, "scale": 1.2, "yaw": 0.3, "tone": 0.6, "dry": 0.1,
		"species": species, "seed": false, "bloom": GrassCarpet.BLOOM_NONE, "red": false,
		"hue": 0.3, "size": 0.5, "seed_scale": 0.9, "bloom_scale": 1.0, "red_scale": 1.0, "head_yaw": 1.0}
	for k in extra:
		b[k] = extra[k]
	return b


func _grass_children(chunk: Node) -> Dictionary:
	var out: Dictionary = {}
	for cn in GrassCarpet.CHILD_NAMES:
		var n = chunk.get_node_or_null(cn)
		if n != null:
			out[cn] = n
	return out


func _test_batches() -> void:
	var layer = _make_layer(StubProvider.new())
	var chunk := Node3D.new()
	get_root().add_child(chunk)
	var dir: Vector3 = TerrainGen.SPAWN_CENTER
	# 1. A lush-only list keeps the round-12 contract: exactly one "Grass" node.
	layer._build_grass_batch([_blade(dir, GrassCarpet.SPECIES_LUSH), _blade(dir, GrassCarpet.SPECIES_LUSH)], chunk, 900)
	await process_frame
	var one: Dictionary = _grass_children(chunk)
	_check("B1 a lush-only list builds the pinned Grass node and the tall lush layer beside it",
		one.size() == 2 and one.has("Grass") and one.has("GrassLush")
		and one["Grass"].multimesh.mesh == layer._shared_grass_mesh()
		and one["Grass"].material_override == layer._grass_material() and one["Grass"].multimesh.instance_count == 2
		and one["GrassLush"].multimesh.instance_count == 2)
	# 2. A mixed list builds all seven layers with the right counts, meshes, materials.
	var mixed: Array = [
		_blade(dir, GrassCarpet.SPECIES_LUSH, {"seed": true, "bloom": GrassCarpet.BLOOM_DAISY, "red": true}),
		_blade(dir, GrassCarpet.SPECIES_GOLD, {"dry": 0.9, "seed": true, "bloom": GrassCarpet.BLOOM_BUTTER}),
		_blade(dir, GrassCarpet.SPECIES_OLIVE, {"dry": 0.4}),
		_blade(dir, GrassCarpet.SPECIES_REED, {"dry": 0.1, "seed": true}),
		_blade(dir, GrassCarpet.SPECIES_LUSH, {"bloom": GrassCarpet.BLOOM_HEATH}),
	]
	layer._build_grass_batch(mixed, chunk, 900)
	await process_frame
	var six: Dictionary = _grass_children(chunk)
	_check("B2 a mixed list builds all seven layers %s" % str(six.keys()), six.size() == 7)
	_check("B3 species partition: Grass 2 lush, GrassLush 2 lush tall, GrassGold 2 dry, GrassReeds 1 reed",
		six.has("Grass") and six["Grass"].multimesh.instance_count == 2
		and six.has("GrassLush") and six["GrassLush"].multimesh.instance_count == 2
		and six["GrassLush"].multimesh.mesh == layer._shared_grass_lush_mesh()
		and six["GrassLush"].material_override == layer._grass_lush_material()
		and six.has("GrassGold") and six["GrassGold"].multimesh.instance_count == 2
		and six.has("GrassReeds") and six["GrassReeds"].multimesh.instance_count == 1)
	_check("B4 sparse layers: Seeds 3, Blooms 3, Red 1",
		six.has("GrassSeeds") and six["GrassSeeds"].multimesh.instance_count == 3
		and six.has("GrassBlooms") and six["GrassBlooms"].multimesh.instance_count == 3
		and six.has("GrassRed") and six["GrassRed"].multimesh.instance_count == 1)
	_check("B5 each layer owns its mesh and material",
		six["GrassGold"].multimesh.mesh == layer._shared_grass_gold_mesh()
		and six["GrassGold"].material_override == layer._grass_gold_material()
		and six["GrassReeds"].multimesh.mesh == layer._shared_reed_mesh()
		and six["GrassSeeds"].multimesh.mesh == layer._shared_seed_head_mesh()
		and six["GrassBlooms"].multimesh.mesh == layer._shared_blossom_mesh()
		and six["GrassRed"].multimesh.mesh == layer._shared_red_accent_mesh()
		and six["GrassSeeds"].material_override == layer._seed_head_material()
		and six["GrassBlooms"].material_override == layer._blossom_material()
		and six["GrassRed"].material_override == layer._red_accent_material())
	var b_one: Dictionary = mixed[1]
	# Headless mode drops MultiMesh instance buffers, so the paint laws are
	# pinned directly here (the capture cards verify them on the GPU).
	_check("B6 paint laws: gold tone scales with dry; bloom and seed colours differ by kind/species",
		PropLayer._gold_tone_color(0.5, 0.95).r > PropLayer._gold_tone_color(0.5, 0.25).r
		and PropLayer._gold_tone_color(0.5, 0.95).b < PropLayer._gold_tone_color(0.5, 0.25).b
		and not PropLayer._bloom_tone_color(GrassCarpet.BLOOM_BUTTER, 0.3).is_equal_approx(PropLayer._bloom_tone_color(GrassCarpet.BLOOM_HEATH, 0.3))
		and not PropLayer._bloom_tone_color(GrassCarpet.BLOOM_DAISY, 0.3).is_equal_approx(PropLayer._bloom_tone_color(GrassCarpet.BLOOM_BUTTER, 0.3))
		and not PropLayer._seed_tone_color(GrassCarpet.SPECIES_REED, 0.6, 0.1).is_equal_approx(PropLayer._seed_tone_color(GrassCarpet.SPECIES_LUSH, 0.6, 0.1))
		and b_one.has("bloom"))
	# 3. Flat tier: three base layers only, stale sparse children removed.
	var flat_list: Array = [
		_blade(dir, GrassCarpet.SPECIES_LUSH, {"bloom": GrassCarpet.BLOOM_DAISY, "seed": true, "red": true, "flat": true}),
		_blade(dir, GrassCarpet.SPECIES_GOLD, {"dry": 0.9, "seed": true, "flat": true}),
		_blade(dir, GrassCarpet.SPECIES_REED, {"flat": true}),
	]
	layer._build_grass_batch(flat_list, chunk, 900)
	await process_frame
	var flat_nodes: Dictionary = _grass_children(chunk)
	_check("B7 the flat LOW tier builds only the four base layers %s" % str(flat_nodes.keys()),
		flat_nodes.size() == 4 and flat_nodes.has("Grass") and flat_nodes.has("GrassLush")
		and flat_nodes.has("GrassGold") and flat_nodes.has("GrassReeds")
		and not flat_nodes.has("GrassSeeds") and not flat_nodes.has("GrassBlooms") and not flat_nodes.has("GrassRed"))
	_check("B8 the flat tier uses the flat materials",
		flat_nodes["GrassLush"].material_override == layer._grass_lush_material(true)
		and flat_nodes["GrassGold"].material_override == layer._grass_gold_material(true)
		and flat_nodes["GrassReeds"].material_override == layer._reed_material(true))
	# 4. Replacing twice never stacks a layer.
	layer._build_grass_batch(mixed, chunk, 900)
	layer._build_grass_batch(mixed, chunk, 900)
	await process_frame
	var mm_count: int = 0
	for c in chunk.get_children():
		if c is MultiMeshInstance3D:
			mm_count += 1
	_check("B9 replacing a carpet twice leaves one node per layer (got %d MultiMesh nodes)" % mm_count, mm_count == 7)
	chunk.queue_free()
	await process_frame


## Records every blade list a carpet install builds (the last entry is the
## finished carpet). Headless mode drops MultiMesh instance buffers, so the
## streaming legs read the same site records the builder consumed.
class ProbeLayer extends PropLayer:
	var batches: Array = []

	func _build_grass_batch(blades: Array, node: Node3D, key: int = -1) -> Node3D:
		batches.append(blades.duplicate(true))
		return super._build_grass_batch(blades, node, key)


func _make_probe(provider) -> ProbeLayer:
	var layer := ProbeLayer.new()
	var parent := Node3D.new()
	get_root().add_child(parent)
	layer.configure(provider, RADIUS, parent, 6)
	return layer


func _test_streaming() -> void:
	# 1. Legacy stub provider (no grass_ground): the round-12 path still works.
	var stub := StubProvider.new()
	var layer_a = _make_probe(stub)
	var chunk_a := Node3D.new()
	get_root().add_child(chunk_a)
	var key: int = PropChunk.chunk_for_dir(TerrainGen.SPAWN_CENTER, 6)
	layer_a._grass_enqueue(key, chunk_a)
	_drain(layer_a, key, 50.0)
	var ga = chunk_a.get_node_or_null("Grass")
	_check("T1 a legacy provider (no grass_ground) still grows its Grass carpet",
		ga is MultiMeshInstance3D and ga.multimesh.instance_count > 0 and layer_a.batches.size() > 0)
	chunk_a.queue_free()
	await process_frame

	# 2. Real provider: splat gate, radius stop and sparse layers on the spawn chunk.
	var prov := TerrainProvider.new()
	if prov.grass_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		_check("T2 real-provider legs skipped: no world content in this mode (informational)", true)
		return
	var layer = _make_probe(prov)
	var chunk := Node3D.new()
	get_root().add_child(chunk)
	layer._grass_viewer = TerrainGen.SPAWN_CENTER
	layer._grass_enqueue(key, chunk)
	var ticks: int = _drain(layer, key, 50.0)
	var prof: Dictionary = GrassCarpet.tier_profile()
	var radius: float = float(prof["radius_m"])
	var nodes: Dictionary = _grass_children(chunk)
	var base = nodes.get("Grass")
	var blades: Array = layer.batches.back() if not layer.batches.is_empty() else []
	_check("T2 the spawn chunk grows the lush base carpet (%d clumps, %d ticks)" % [
		base.multimesh.instance_count if base != null else 0, ticks],
		base is MultiMeshInstance3D and base.multimesh.instance_count > 500
		and base.multimesh.instance_count == blades.size()
		and nodes.has("GrassLush") and nodes["GrassLush"].multimesh.instance_count == blades.size()
		and not nodes.has("GrassGold") and not nodes.has("GrassReeds"))
	_check("T3 the sparse layers are built on a full tier (%s)" % str(nodes.keys()),
		nodes.has("GrassSeeds") and nodes["GrassSeeds"].multimesh.instance_count > 0
		and nodes.has("GrassBlooms") and nodes["GrassBlooms"].multimesh.instance_count > 0
		and nodes["GrassSeeds"].multimesh.instance_count < base.multimesh.instance_count / 3
		and nodes["GrassBlooms"].multimesh.instance_count < nodes["GrassSeeds"].multimesh.instance_count + base.multimesh.instance_count / 4)
	var far_max: float = 0.0
	var gate_ok: bool = true
	var outside: int = 0
	var species_ok: bool = true
	for i in range(blades.size()):
		var d: Vector3 = blades[i]["dir"]
		var dist: float = d.angle_to(TerrainGen.SPAWN_CENTER) * RADIUS
		far_max = maxf(far_max, dist)
		if dist > radius + 0.01:
			outside += 1
		if int(blades[i].get("species", -1)) != GrassCarpet.SPECIES_LUSH:
			species_ok = false
		if i % 17 == 0:
			if not GrassCarpet.splat_ok(prov.grass_ground(d)):
				gate_ok = false
	_check("T4 every blade stops at the tier's own radius (max %.1f m of %.0f m, %d outside, %d blades)" % [far_max, radius, outside, blades.size()],
		outside == 0 and blades.size() > 0 and far_max > radius * 0.5 and far_max <= radius + 0.01)
	_check("T5 every sampled blade stands where the splat's own weights say grass", gate_ok)
	_check("T6 the wet grassland field grows the lush species only", species_ok)
	# 3. Split-derive determinism: 3 ms slices == one 50 ms pass, same sites.
	var layer_b = _make_probe(prov)
	var chunk_b := Node3D.new()
	get_root().add_child(chunk_b)
	layer_b._grass_viewer = TerrainGen.SPAWN_CENTER
	layer_b._grass_enqueue(key, chunk_b)
	_drain(layer_b, key, 3.0, 4000)
	var blades_b: Array = layer_b.batches.back() if not layer_b.batches.is_empty() else []
	var same_all: bool = blades_b.size() == blades.size() and blades.size() > 0
	if same_all:
		for i in range(blades.size()):
			if blades[i] != blades_b[i]:
				same_all = false
				break
	_check("T7 a carpet split over 3 ms slices is byte-identical to one 50 ms pass (%d blades)" % blades.size(), same_all)

	# 4. Near-water exact reads: the lake chunk grows a reed line at the waterline.
	var prov2 := TerrainProvider.new()
	var lake_dir: Vector3 = (TerrainGen.SPAWN_CENTER * RADIUS + LAKE_SHORE_WORLD).normalized()
	var lake_key: int = PropChunk.chunk_for_dir(lake_dir, 6)
	var layer_c = _make_probe(prov2)
	var chunk_c := Node3D.new()
	get_root().add_child(chunk_c)
	layer_c._grass_viewer = lake_dir
	layer_c._grass_enqueue(lake_key, chunk_c)
	_drain(layer_c, lake_key, 50.0, 4000)
	var lake_nodes: Dictionary = _grass_children(chunk_c)
	var lake_blades: Array = layer_c.batches.back() if not layer_c.batches.is_empty() else []
	var reed_dirs: Array = []
	for bl in lake_blades:
		if int(bl.get("species", -1)) == GrassCarpet.SPECIES_REED:
			reed_dirs.append(bl["dir"])
	var reed_n: int = lake_nodes["GrassReeds"].multimesh.instance_count if lake_nodes.has("GrassReeds") else 0
	_check("T8 the lake chunk grows reeds at the waterline (%d reed clumps)" % reed_n,
		reed_n > 0 and reed_n == reed_dirs.size())
	var on_line: int = 0
	var line_total: int = 0
	for i in range(0, reed_dirs.size(), maxi(1, reed_dirs.size() / 24)):
		var rg: Dictionary = prov2.grass_ground(reed_dirs[i])
		line_total += 1
		# T144: a reed stands either on the land reed band where the splat
		# says grass, or wading in the shallow standing-water band beside it.
		if (GrassCarpet.shore_k(rg) >= GrassCarpet.REED_SHORE_MIN and GrassCarpet.splat_ok(rg)) or GrassCarpet.wade_ok(rg):
			on_line += 1
	_check("T9 sampled reed clumps stand on the real waterline or wade the shallow rim beside it (%d of %d)" % [on_line, line_total],
		line_total > 0 and on_line == line_total)
	var plume_ok: bool = lake_nodes.has("GrassSeeds")
	_check("T10 the lake chunk carries reed plumes on the seed-head layer", plume_ok)
	# 5. The band frees every grass layer of a far chunk.
	layer_c._grass_free_children(lake_key)
	await process_frame
	_check("T11 freeing a chunk's grass removes every layer node", _grass_children(chunk_c).is_empty())
	chunk.queue_free()
	chunk_b.queue_free()
	chunk_c.queue_free()
	await process_frame
