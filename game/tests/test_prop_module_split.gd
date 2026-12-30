## test_prop_module_split -- T108: the authored prop layout law was extracted
## from core/world/prop_layer.gd into core/world/prop_layout.gd with NO
## behaviour change (the R6 pattern, after scenes/worlds/terrain_layout.gd).
##
## What this pins:
##   1. the module exists and loads, and is a distinct script from prop_layer;
##   2. PropLayer still EXPOSES every extracted function (static or instance,
##      thin wrappers) and re-exports every moved constant unchanged;
##   3. the facade answers IDENTICALLY to the module (exact `==`, floats and
##      colours included) across every tree species and crown variant, every
##      family for the cull reach, every BiomeId for the drift palette, a
##      seeded _pick_drift_kind sequence and detail_record for all 23 kinds;
##   4. pinned values (TREE_SHAPE lobes, cull reaches, drift densities, a
##      detail record default) so a changed table fails even if facade and
##      module drift together;
##   5. prop_layer.gd keeps the facade preload of prop_layout.gd.
##
## Run: godot --headless --path game --script res://tests/test_prop_module_split.gd
extends SceneTree

const LAYER_PATH := "res://core/world/prop_layer.gd"
const MODULE_PATH := "res://core/world/prop_layout.gd"
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
## The extracted functions (the public facade PropLayer must keep).
const STATIC_FUNCS: Array = ["_tree_lobes", "_tree_max_dy", "_tree_variant",
	"_tree_variant_lobes", "_tree_lobe_color", "_tree_lobe_vertex_color",
	"_tree_base_color", "cull_reach_m", "detail_record"]
const INSTANCE_FUNCS: Array = ["_drift_kinds", "_drift_kind_for",
	"_drift_total_km2", "_drift_density_km2", "_pick_drift_kind"]

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	var abs_module: String = ProjectSettings.globalize_path(MODULE_PATH)
	_check("module file exists on disk (%s)" % MODULE_PATH, FileAccess.file_exists(abs_module))
	var Layer = load(LAYER_PATH)
	var Mod = load(MODULE_PATH)
	_check("prop_layer.gd loads", Layer != null)
	_check("prop_layout.gd loads", Mod != null)
	if Layer == null or Mod == null:
		_finish()
		return
	_check("module and facade are distinct scripts", Layer != Mod)
	var layer = Layer.new()

	# -- 1. the facade exposes every extracted function ---------------------
	var static_names: Dictionary = {}
	for m in Layer.get_script_method_list():
		static_names[str(m.get("name", ""))] = true
	var missing: Array = []
	for fn in STATIC_FUNCS + INSTANCE_FUNCS:
		if not static_names.has(str(fn)):
			missing.append(fn)
	_check("PropLayer exposes all %d extracted functions (missing=%s)" % [STATIC_FUNCS.size() + INSTANCE_FUNCS.size(), str(missing)],
		missing.is_empty())
	var mod_names: Dictionary = {}
	for m in Mod.get_script_method_list():
		mod_names[str(m.get("name", ""))] = true
	var mod_missing: Array = []
	for fn in STATIC_FUNCS + INSTANCE_FUNCS:
		if not mod_names.has(str(fn)):
			mod_missing.append(fn)
	_check("prop_layout.gd defines all %d extracted functions (missing=%s)" % [STATIC_FUNCS.size() + INSTANCE_FUNCS.size(), str(mod_missing)],
		mod_missing.is_empty() and Mod.get_script_method_list().size() > 0)

	# -- 2. moved constants are re-exported with the same values ------------
	_check("family re-exports: TREE/ROCK/BOULDER/DETAIL/DEEP = 0/1/2/3/4",
		Layer.FAMILY_TREE == 0 and Layer.FAMILY_ROCK == 1 and Layer.FAMILY_BOULDER == 2
			and Layer.FAMILY_DETAIL == 3 and Layer.FAMILY_DEEP == 4
			and Mod.FAMILY_TREE == 0 and Mod.FAMILY_DETAIL == 3 and Mod.FAMILY_DEEP == 4)
	var kind_pins: Dictionary = {
		"KIND_TUFT": 0, "KIND_FLOWER": 1, "KIND_MUSHROOM": 2, "KIND_MYCELIUM": 3,
		"KIND_SHELL": 4, "KIND_WRACK": 5, "KIND_CATTAIL": 6, "KIND_BUSH": 7,
		"KIND_ORE": 8, "KIND_CACTUS": 9, "KIND_FERN": 10, "KIND_LOG": 11,
		"KIND_REED": 12, "KIND_STUMP": 13, "KIND_BERRY": 14, "KIND_TALLGRASS": 15,
		"KIND_PANSCRUB": 16, "KIND_LICHEN": 17, "KIND_MARISCO": 18, "KIND_WILDFLOWER": 19,
		"KIND_DRYGRASS": 20, "KIND_BROADLEAF": 21, "KIND_PINESAPLING": 22,
	}
	var lc: Dictionary = Layer.get_script_constant_map()
	var mc: Dictionary = Mod.get_script_constant_map()
	var bad_kinds: Array = []
	for kn in kind_pins:
		if int(lc.get(kn, -1)) != int(kind_pins[kn]) or int(mc.get(kn, -1)) != int(kind_pins[kn]):
			bad_kinds.append(kn)
	_check("kind re-exports: KIND_TUFT..KIND_PINESAPLING = 0..22 in both scripts (bad=%s)" % str(bad_kinds), bad_kinds.is_empty())
	_check("drift + cull const re-exports",
		Layer.LICHEN_DRIFT_KM2 == 5500.0 and Layer.WILDFLOWER_DRIFT_KM2 == 11500.0
			and Layer.DRYGRASS_DRIFT_KM2 == 6500.0 and Layer.BROADLEAF_DRIFT_KM2 == 4200.0
			and Layer.PINESAPLING_DRIFT_KM2 == 3200.0
			and Mod.LICHEN_DRIFT_KM2 == 5500.0 and Mod.WILDFLOWER_DRIFT_KM2 == 11500.0
			and Layer.DETAIL_CULL_M == 120.0 and Layer.STONE_CULL_M == 260.0
			and Layer.TREE_CULL_M == 320.0 and Layer.DEEP_CULL_M == 200.0
			and Layer.CULL_END_MARGIN_M == 15.0 and Mod.TREE_CULL_M == 320.0)
	_check("TREE_SHAPE re-export is the module table (same 7 species, same lobes)",
		Layer.TREE_SHAPE.size() == 7 and Layer.TREE_SHAPE == Mod.TREE_SHAPE
			and (Layer.TREE_SHAPE[TerrainGen.TreeSpecies.BROADLEAF]["lobes"] as Array).size() == 6
			and (Layer.TREE_SHAPE[TerrainGen.TreeSpecies.PALM]["lobes"] as Array).size() == 9)

	# -- 3. facade == module, EXACT ----------------------------------------
	var shapes: Dictionary = Layer.TREE_SHAPE
	var insts: Array = [
		{"yaw": 0.0, "tint_r": 0.2, "gval": 0.4},
		{"yaw": 0.5, "tint_r": 0.2, "gval": 0.4},
		{"yaw": 2.25, "tint_r": 0.37, "gval": 0.55},
	]
	var tree_eq: bool = true
	for species in shapes:
		var shape: Dictionary = shapes[species]
		if Layer._tree_lobes(shape) != Mod._tree_lobes(shape):
			tree_eq = false
		var lobes: Array = Layer._tree_lobes(shape)
		var max_dy: float = Layer._tree_max_dy(lobes)
		if max_dy != Mod._tree_max_dy(lobes):
			tree_eq = false
		for v in range(5):
			if Layer._tree_variant_lobes(shape, v) != Mod._tree_variant_lobes(shape, v):
				tree_eq = false
		for inst in insts:
			if Layer._tree_variant(inst) != Mod._tree_variant(inst):
				tree_eq = false
			if Layer._tree_base_color(inst, shape) != Mod._tree_base_color(inst, shape):
				tree_eq = false
		for dy in [0.0, 0.35, 0.9, 2.0]:
			if Layer._tree_lobe_vertex_color(float(dy), max_dy) != Mod._tree_lobe_vertex_color(float(dy), max_dy):
				tree_eq = false
			for inst in insts:
				if Layer._tree_lobe_color(inst, shape, float(dy), max_dy) != Mod._tree_lobe_color(inst, shape, float(dy), max_dy):
					tree_eq = false
	_check("tree law facade == module (7 species x lobes, max_dy, variants 0..4, base/lobe colours)", tree_eq)
	var cull_eq: bool = true
	for fam in [-1, 0, 1, 2, 3, 4, 5, 99]:
		if Layer.cull_reach_m(int(fam)) != Mod.cull_reach_m(int(fam)):
			cull_eq = false
	_check("cull_reach_m facade == module for every family (+ unknown -> 0.0)", cull_eq
		and Layer.cull_reach_m(-1) == 0.0 and Layer.cull_reach_m(99) == 0.0)
	# TerrainGen.BiomeId codes are 0..16 (OCEAN_DEEP .. BADLANDS); scan 0..19 so
	# an unknown code (no drift, -1) is covered too.
	var biome_ids: Array = []
	for bid in range(20):
		biome_ids.append(bid)
	var drift_eq: bool = true
	for bid in biome_ids:
		if layer._drift_kinds(int(bid)) != Mod._drift_kinds(int(bid)):
			drift_eq = false
		if layer._drift_kind_for(int(bid)) != Mod._drift_kind_for(int(bid)):
			drift_eq = false
		if layer._drift_total_km2(int(bid)) != Mod._drift_total_km2(int(bid)):
			drift_eq = false
		var kinds: Array = Mod._drift_kinds(int(bid))
		var r1 := RandomNumberGenerator.new()
		r1.seed = 12345 + int(bid) * 7
		var r2 := RandomNumberGenerator.new()
		r2.seed = 12345 + int(bid) * 7
		for _i in range(40):
			if layer._pick_drift_kind(kinds, r1) != Mod._pick_drift_kind(kinds, r2):
				drift_eq = false
	for kind in range(23):
		if layer._drift_density_km2(kind) != Mod._drift_density_km2(kind):
			drift_eq = false
	_check("drift palette facade == module (biome codes 0..19 x kinds/kind_for/total/40 picks; 23 kinds density)", drift_eq)
	var rec_eq: bool = true
	var dirs: Array = [TerrainGen.SPAWN_CENTER, Vector3(0.0, 1.0, 0.0), Vector3(0.3, 0.5, -0.8).normalized()]
	for kind in range(23):
		for d in dirs:
			var a: Dictionary = Layer.detail_record(kind, d, 1.5)
			var b: Dictionary = Mod.detail_record(kind, d, 1.5)
			if a != b:
				rec_eq = false
		if Layer.detail_record(kind, TerrainGen.SPAWN_CENTER, 0.0, {"yaw": 1.25, "pal": 3}) != Mod.detail_record(kind, TerrainGen.SPAWN_CENTER, 0.0, {"yaw": 1.25, "pal": 3}):
			rec_eq = false
	_check("detail_record facade == module for all 23 kinds (dirs, heights, overrides; dicts equal)", rec_eq)

	# -- 4. pinned values (a drifted table fails even if both drift) --------
	_check("pin: _tree_variant({yaw 0.5, tint_r 0.2}) = 3; _tree_lobe_vertex_color(0.5, 1.0) = (0.93, 0.93, 0.97)",
		Layer._tree_variant({"yaw": 0.5, "tint_r": 0.2}) == 3
			and Layer._tree_lobe_vertex_color(0.5, 1.0).is_equal_approx(Color(0.93, 0.93, 0.97)))
	_check("pin: cull reaches DETAIL 120, ROCK/BOULDER 260, TREE 320, DEEP 200, batched family 0",
		Layer.cull_reach_m(Layer.FAMILY_DETAIL) == 120.0
			and Layer.cull_reach_m(Layer.FAMILY_ROCK) == 260.0
			and Layer.cull_reach_m(Layer.FAMILY_BOULDER) == 260.0
			and Layer.cull_reach_m(Layer.FAMILY_TREE) == 320.0
			and Layer.cull_reach_m(Layer.FAMILY_DEEP) == 200.0
			and Layer.cull_reach_m(-1) == 0.0)
	_check("pin: steppe palette = lichen 5500 + drygrass 6500 (total 12000); savanna = wildflower 11500 + drygrass 6500 (total 18000)",
		layer._drift_total_km2(TerrainGen.BiomeId.STEPPE) == 12000.0
			and layer._drift_total_km2(TerrainGen.BiomeId.SAVANNA) == 18000.0
			and layer._drift_kind_for(TerrainGen.BiomeId.STEPPE) == Layer.KIND_LICHEN
			and layer._drift_kind_for(TerrainGen.BiomeId.SAVANNA) == Layer.KIND_WILDFLOWER
			and layer._drift_kind_for(TerrainGen.BiomeId.DESERT) == -1)
	var fl: Dictionary = Layer.detail_record(Layer.KIND_FLOWER, TerrainGen.SPAWN_CENTER)
	_check("pin: detail_record(KIND_FLOWER) defaults stem_h 0.30, r_h 0.06, family DETAIL; overrides win",
		absf(float(fl.get("stem_h", 0.0)) - 0.30) < 0.0001 and absf(float(fl.get("r_h", 0.0)) - 0.06) < 0.0001
			and int(fl.get("family", -1)) == Layer.FAMILY_DETAIL
			and float(Layer.detail_record(Layer.KIND_FLOWER, TerrainGen.SPAWN_CENTER, 0.0, {"stem_h": 0.9}).get("stem_h", 0.0)) == 0.9)

	# -- 5. the facade keeps the module preload ------------------------------
	var src: String = FileAccess.get_file_as_string(LAYER_PATH)
	_check("prop_layer.gd keeps the facade preload of prop_layout.gd",
		src.contains("const PropLayout = preload(\"res://core/world/prop_layout.gd\")"))

	# -- 6. T109: streaming + builders modules ------------------------------
	var STREAM_PATH := "res://core/world/prop_stream.gd"
	var BUILDERS_PATH := "res://core/world/prop_builders.gd"
	var Stream = load(STREAM_PATH)
	var Builders = load(BUILDERS_PATH)
	_check("T109 modules exist and load (%s, %s)" % [STREAM_PATH, BUILDERS_PATH],
		Stream != null and Builders != null
			and FileAccess.file_exists(ProjectSettings.globalize_path(STREAM_PATH))
			and FileAccess.file_exists(ProjectSettings.globalize_path(BUILDERS_PATH)))
	_check("T109 modules are distinct from the facade and from each other",
		Stream != Layer and Builders != Layer and Stream != Builders)
	if Stream != null and Builders != null:
		var facade_names: Dictionary = {}
		for m in Layer.get_script_method_list():
			facade_names[str(m.get("name", ""))] = true
		var t109_missing: Array = []
		var t109_total: int = 0
		for pair in [[Stream, "stream"], [Builders, "builders"]]:
			for m in (pair[0] as Script).get_script_method_list():
				var mn: String = str(m.get("name", ""))
				if mn == "":
					continue
				t109_total += 1
				if not facade_names.has(mn):
					t109_missing.append(str(pair[1]) + ":" + mn)
		_check("T109 PropLayer exposes a facade method for every module function (%d checked, missing=%s)" % [t109_total, str(t109_missing)],
			t109_missing.is_empty() and t109_total > 150)
		var lsrc: String = FileAccess.get_file_as_string(LAYER_PATH)
		var lcount: int = lsrc.split("\n").size() - 1
		var scount: int = FileAccess.get_file_as_string(STREAM_PATH).split("\n").size() - 1
		var bcount: int = FileAccess.get_file_as_string(BUILDERS_PATH).split("\n").size() - 1
		_check("T109 prop_layer.gd preloads both modules and stays a small facade (%d lines; stream %d, builders %d; was 5,130)" % [lcount, scount, bcount],
			lsrc.contains("const PropStream = preload(\"res://core/world/prop_stream.gd\")")
				and lsrc.contains("const PropBuilders = preload(\"res://core/world/prop_builders.gd\")")
				and lcount <= 1200 and scount > 1000 and bcount > 1000)
		var inst2 = Layer.new()
		var dir_t: Vector3 = Vector3(0.3, 0.5, -0.8).normalized()
		var st_eq: bool = Layer.lichen_pad_col(0.4, 0.6) == Builders.lichen_pad_col(0.4, 0.6) \
			and Layer.drygrass_stalk_height(0.8, 0.3) == Builders.drygrass_stalk_height(0.8, 0.3) \
			and Layer.broadleaf_leaf_len(1.1, 0.2) == Builders.broadleaf_leaf_len(1.1, 0.2) \
			and Layer.pinesapling_tier_radius(1.4, 0.5) == Builders.pinesapling_tier_radius(1.4, 0.5) \
			and Layer._q64(3.14159) == Builders._q64(3.14159) \
			and inst2._tangent_basis(dir_t, 0.7) == Builders._tangent_basis(inst2, dir_t, 0.7) \
			and inst2.detail_seat_radial(10.0, 0.5) == Stream.detail_seat_radial(inst2, 10.0, 0.5)
		_check("T109 facade answers identically to the modules (static colour/size law + instance basis/seat law)", st_eq)
		inst2 = null
		# Every non-script constant a moved function still reads must stay
		# reachable as `PropLayer.<NAME>` (probe_scatter_ground_law reads
		# PropLayer.WATER_MARGIN; subclasses inherit the facade constants).
		var lconsts: Dictionary = Layer.get_script_constant_map()
		var missing_consts: Array = []
		for pair in [[Stream, "stream"], [Builders, "builders"]]:
			var mconsts: Dictionary = (pair[0] as Script).get_script_constant_map()
			for cn in mconsts:
				var v: Variant = mconsts[cn]
				if v is Script or v is StringName:
					continue
				if not lconsts.has(cn):
					missing_consts.append(str(pair[1]) + ":" + str(cn))
				elif lconsts[cn] != v:
					missing_consts.append(str(pair[1]) + ":" + str(cn) + "(value)")
		_check("T109 every module constant is re-exported by PropLayer with the same value (missing/mismatch=%s)" % str(missing_consts),
			missing_consts.is_empty() and Layer.WATER_MARGIN == 0.08
				and Layer.TREE_CLEAR_M == 0.55 and Layer.DETAIL_CLEAR_M == 0.20
				and Layer.STONE_CLEAR_M == 0.05
				and Layer.ROCK_DETAIL_SHADER_PATH == "res://data/shaders/rock_detail.gdshader")

	layer = null
	_finish()



func _check(label: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("PASSED: %s" % label)
	else:
		_failed += 1
		print("FAILED: %s" % label)


func _finish() -> void:
	print("")
	print("--- RESULTS: %d passed, %d failed (%s) ---" % [_passed, _failed, "OK" if _failed == 0 else "FAILED"])
	quit(0 if _failed == 0 and _passed > 0 else 1)
