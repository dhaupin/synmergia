## test_model_lod.gd - the model record's LOD chain, its one validator, and
## the player-body reference (#194/#196).
##
## Run headless:
##
##   scripts/godot_test_runner.sh test_model_lod -j 1
##
## Covers:
##   1. Registry integrity: every record validates, id == filename, every
##      shipped .glb has a record.
##   2. The LOD selection law: level for a distance, asset for a level,
##      clamping, and that a record with NO chain is one level (the
##      no-regression case for the seven shipped assets).
##   3. validate(): every refusal is NAMED (empty id/asset/license, an asset
##      outside res://data/models/, a missing file, a ragged chain,
##      non-ascending distances, a zero distance).
##   4. Player bodies: SpeciesData carries model_id (never a GLB path) and an
##      authored id resolves to an ACTOR record; the count of species that
##      have a body today is REPORTED, not faked.
##   5. The consumer reads the record: enemy.gd calls lod_for_distance and
##      carries no distance literal of its own.
##
## Exit 0 = all pass.
extends SceneTree

const MODELS_ROOT := "res://data/models/"
const SPECIES_ROOT := "res://data/species/"
## A shipped asset, used as a stand-in "variant" so the chain tests exercise
## real files on disk rather than invented paths.
const WOLF := MODELS_ROOT + "enemies/enemy_wolf.glb"
const SLIME := MODELS_ROOT + "enemies/enemy_slime.glb"
const BANDIT := MODELS_ROOT + "enemies/enemy_bandit.glb"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("ModelLod: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		push_error("  [FAIL] %s" % msg)
		print("  [FAIL] %s" % msg)


## A record with everything a model needs except the fields a test varies.
func _rec(id: String, asset: String = WOLF) -> ModelData:
	var m := ModelData.new()
	m.id = id
	m.display_name = id
	m.asset_path = asset
	m.license = "MIT"
	return m


func _run() -> void:
	# --- 1. registry integrity -------------------------------------------
	print("-- 1. registry")
	var records := _load_records()
	_assert(not records.is_empty(), "model records loaded from %s" % MODELS_ROOT)
	# The count is a pinned gate on the registry, not a target: it moves when a
	# model family lands (7 -> 10 with the three player species bodies, #194;
	# 10 -> 36 with the 26 enemy bodies the roster build shipped, #193 -- a
	# dropped record is what this leg exists to catch).
	_assert(records.size() == 36, "registry holds the 36 shipped records (got %d)" % records.size())
	var bad := 0
	for m in records:
		var errs: PackedStringArray = m.validate()
		if not errs.is_empty():
			bad += 1
			print("    record %s: %s" % [m.id, ", ".join(errs)])
	_assert(bad == 0, "every shipped record validates (ModelData.validate)")
	var mismatched := []
	for m in records:
		if m.id != m.resource_path.get_file().get_basename():
			mismatched.append("%s != %s" % [m.id, m.resource_path])
	_assert(mismatched.is_empty(), "id == filename stem for every record %s" % str(mismatched))
	var outside := []
	for m in records:
		if not m.resource_path.begins_with(MODELS_ROOT):
			outside.append(m.resource_path)
	_assert(outside.is_empty(), "every record lives under res://data/models/ %s" % str(outside))
	var glbs := _walk_glbs()
	var missing_records := []
	for g in glbs:
		if not ResourceLoader.exists(g.get_basename() + ".tres"):
			missing_records.append(g)
	_assert(glbs.size() >= 36, "the registry directory ships %d GLBs" % glbs.size())
	_assert(missing_records.is_empty(), "every shipped .glb has a record %s" % str(missing_records))
	# DataService's registry is the reader every actor uses; it must agree.
	var ds = root.get_node_or_null("DataService")
	if ds != null and ds.has_method("get_all_models"):
		var live: Dictionary = ds.get_all_models()
		_assert(live.size() == records.size(),
			"DataService's registry agrees with disk (%d vs %d)" % [live.size(), records.size()])
		var unresolved := []
		for id in live.keys():
			if live[id] == null:
				unresolved.append(id)
		_assert(unresolved.is_empty(), "no null record in the registry %s" % str(unresolved))

	# --- 2. the LOD selection law ---------------------------------------
	print("-- 2. LOD selection")
	var plain := _rec("test_plain")
	_assert(plain.lod_level_count() == 1, "a record with no chain is ONE level")
	_assert(not plain.has_lod(), "a record with no chain has_lod() false")
	_assert(plain.lod_for_distance(0.0) == 0, "no chain: level 0 at 0 m")
	_assert(plain.lod_for_distance(100000.0) == 0, "no chain: level 0 at 100 km (no regression)")
	_assert(plain.lod_asset_for(7) == WOLF, "no chain: any level returns the authored asset")

	var two := _rec("test_two")
	two.install_lod(PackedStringArray([SLIME]), PackedFloat32Array([30.0]))
	_assert(two.lod_level_count() == 2, "a 1-variant chain is two levels")
	_assert(two.has_lod(), "a 1-variant chain has_lod() true")
	_assert(two.lod_for_distance(0.0) == 0, "2 levels: 0 m -> level 0")
	_assert(two.lod_for_distance(29.9) == 0, "2 levels: 29.9 m -> level 0")
	_assert(two.lod_for_distance(30.0) == 1, "2 levels: 30 m -> level 1 (the declared distance)")
	_assert(two.lod_for_distance(9999.0) == 1, "2 levels: 10 km -> level 1")
	_assert(two.lod_asset_for(0) == WOLF, "2 levels: level 0 asset is asset_path")
	_assert(two.lod_asset_for(1) == SLIME, "2 levels: level 1 asset is the authored variant")

	var three := _rec("test_three")
	three.install_lod(PackedStringArray([SLIME, BANDIT]), PackedFloat32Array([20.0, 80.0]))
	_assert(three.lod_for_distance(19.0) == 0, "3 levels: 19 m -> level 0")
	_assert(three.lod_for_distance(20.0) == 1, "3 levels: 20 m -> level 1")
	_assert(three.lod_for_distance(79.0) == 1, "3 levels: 79 m -> level 1")
	_assert(three.lod_for_distance(80.0) == 2, "3 levels: 80 m -> level 2")
	_assert(three.lod_for_distance(5000.0) == 2, "3 levels: 5 km -> level 2 (clamped cheap)")
	_assert(three.lod_asset_for(2) == BANDIT, "3 levels: level 2 asset as authored")
	_assert(three.lod_asset_for(9) == BANDIT, "an out-of-range level clamps to the CHEAPEST variant")

	# The answer comes from the record, not a constant in the reader.
	var retuned := _rec("test_retuned")
	retuned.install_lod(PackedStringArray([SLIME]), PackedFloat32Array([5.0]))
	_assert(retuned.lod_for_distance(25.0) == 1, "a retuned distance moves the switch (5 m, not 30 m)")
	_assert(two.lod_for_distance(25.0) == 0, "and the other record is unchanged by it")

	# --- 3. validate() names every refusal -------------------------------
	print("-- 3. validator")
	_assert(_rec("test_ok").validate().is_empty(), "a complete record validates clean")
	_assert(_has_err(_rec(""), "id is empty"), "empty id names 'id is empty'")
	var no_lic := _rec("test_nolic")
	no_lic.license = ""
	_assert(_has_err(no_lic, "license is empty"), "empty license refuses by name")
	var no_scale := _rec("test_noscale")
	no_scale.scale = 0.0
	_assert(_has_err(no_scale, "scale must be > 0"), "scale <= 0 refuses by name")
	var no_asset := _rec("test_noasset", "")
	_assert(_has_err(no_asset, "asset_path is empty"), "empty asset_path refuses by name")
	var wrong_tree := _rec("test_wrongtree", "res://models/enemies/enemy_wolf.glb")
	_assert(_has_err(wrong_tree, "must live under res://data/models/"), "an asset outside data/models/ refuses by name")
	var phantom := _rec("test_phantom", MODELS_ROOT + "enemies/no_such_model.glb")
	_assert(_has_err(phantom, "does not exist"), "a phantom asset refuses by name")
	var ragged := _rec("test_ragged")
	ragged.install_lod(PackedStringArray([SLIME, BANDIT]), PackedFloat32Array([20.0]))
	_assert(_has_err(ragged, "LOD chain is ragged"), "a ragged chain (2 assets, 1 distance) refuses by name")
	var backwards := _rec("test_backwards")
	backwards.install_lod(PackedStringArray([SLIME, BANDIT]), PackedFloat32Array([80.0, 20.0]))
	_assert(_has_err(backwards, "strictly ascend"), "non-ascending distances refuse by name")
	var zero_dist := _rec("test_zerodist")
	zero_dist.install_lod(PackedStringArray([SLIME]), PackedFloat32Array([0.0]))
	_assert(_has_err(zero_dist, "must be > 0"), "a zero distance refuses by name")
	var phantom_lod := _rec("test_phantomlod")
	phantom_lod.install_lod(PackedStringArray([MODELS_ROOT + "enemies/no_such_lod.glb"]), PackedFloat32Array([10.0]))
	_assert(_has_err(phantom_lod, "lod_asset_paths[0] does not exist"), "a phantom LOD asset names the level that is missing")
	var ok_chain := _rec("test_okchain")
	ok_chain.install_lod(PackedStringArray([SLIME, BANDIT]), PackedFloat32Array([20.0, 80.0]))
	_assert(ok_chain.validate().is_empty(), "a well-formed chain validates clean (both directions)")

	# --- 4. player bodies (#194) ----------------------------------------
	print("-- 4. player bodies")
	var species_files := _walk(SPECIES_ROOT, "tres")
	_assert(species_files.size() == 3, "three species ship (got %d)" % species_files.size())
	var with_path := []
	var with_body := 0
	var unresolved := []
	for path in species_files:
		var sp = load(path)
		if sp == null:
			_assert(false, "species record loads: %s" % path)
			continue
		_assert("model_id" in sp, "%s carries model_id (not a GLB path)" % path.get_file())
		if "model_path" in sp:
			with_path.append(path.get_file())
		var mid: String = str(sp.model_id)
		if mid.ends_with(".glb"):
			with_path.append("%s carries a GLB path" % path.get_file())
		if not mid.is_empty():
			with_body += 1
			var ds2 = root.get_node_or_null("DataService")
			var m = ds2.get_model(mid) if ds2 != null and ds2.has_method("get_model") else null
			if m == null:
				unresolved.append("%s -> %s" % [path.get_file(), mid])
			elif m.kind != ModelData.Kind.ACTOR:
				unresolved.append("%s -> %s is not an ACTOR record" % [path.get_file(), mid])
	_assert(with_path.is_empty(), "no species carries a dead model_path or a GLB path %s" % str(with_path))
	_assert(unresolved.is_empty(), "every authored species model_id resolves to an ACTOR record %s" % str(unresolved))
	# Report the gap instead of pretending: 0 is the honest count today, and
	# the day a body ships this line changes with no code edit.
	print("    species with a body model: %d of %d (art needed: 3 player GLBs, #194)" % [with_body, species_files.size()])
	_assert(with_body <= species_files.size(), "body count is a subset of the species")

	# --- 5. the consumer reads the record --------------------------------
	print("-- 5. consumer")
	var src := FileAccess.get_file_as_string("res://entities/enemy.gd")
	_assert(not src.is_empty(), "enemy.gd readable")
	_assert(src.contains("_mount_lod_chain("), "the mount builds the record's chain")
	_assert(src.contains("lod_for_distance("), "the swap asks the RECORD for the level")
	_assert(src.contains("_apply_model_lod()"), "the swap runs")
	_assert(not src.contains("LOD_DISTANCE"), "no distance literal of its own (the record owns the numbers)")
	print("ModelLod: %d passed, %d failed" % [_pass, _fail])


func _has_err(m: ModelData, needle: String) -> bool:
	for err in m.validate():
		if str(err).contains(needle):
			return true
	return false


func _load_records() -> Array:
	var out := []
	for path in _walk(MODELS_ROOT, "tres"):
		var m = load(path)
		if m != null and m is ModelData:
			out.append(m)
	return out


## Recursive walk. `ext` is matched without the dot.
func _walk(root_dir: String, ext: String) -> Array:
	var out := []
	for f in DirAccess.get_files_at(root_dir):
		if f.get_extension() == ext:
			out.append(root_dir.path_join(f))
	for d in DirAccess.get_directories_at(root_dir):
		out.append_array(_walk(root_dir.path_join(d), ext))
	return out


func _walk_glbs() -> Array:
	return _walk(MODELS_ROOT, "glb")
