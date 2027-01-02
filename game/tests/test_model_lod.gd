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
	# dropped record is what this leg exists to catch). 41 -> 49 when the gear
	# catalog replaced the two prototype gear records with ten authored parts;
	# 49 -> 50 with the paired boots the mirror law made authorable; 50 -> 52
	# with two records that landed without a bump (the 50 pin had drifted):
	# `enemy_vault_warden` (the body a room's finale spawns) and
	# `gear_harness_canon` (the sixth authored set piece). The census is now
	# 1 block + 32 enemies + 12 gear + 5 npc + 6 player bodies; 52 -> 56 with
	# the four bespoke NPC bodies round 43 authored (guard, village elder,
	# merchant general, academy trainer) -- Blender is installed now, so these
	# are generated, not reused player bodies. 56 -> 60 with the four more
	# bespoke NPC bodies round 49 authored (herbalist, ferryman, tidewright,
	# deep warden). 60 -> 63 with the three marker BODIES round 68 authored
	# (ancient door, concord stone, moon gate) -- they landed without a bump, so
	# this leg had been red for that whole stretch. 63 -> 68 with the five
	# capitol bodies round 83 authored (armory keeper, banker, Concord herald,
	# capitol elder, capitol merchant), all from one PROFILES table in
	# scripts/gen_capital_npc_models.py. 68 -> 72 with the last four bodies
	# round 84 authored (underdeck fixer, village banker, haven jeweler, the
	# salvor), again one PROFILES table: scripts/gen_trade_npc_models.py. No
	# NPC record wears a player species body any more. 72 -> 73 with the
	# waystone prop (game/data/art/src/waystone/waystone.sculta ->
	# game/data/models/props/waystone.glb via scripts/model_import.sh), the
	# first kind = PROP record built with sculta. 73 -> 84 with the eleven
	# furnishing props (furn_* in props/, built with sculta from
	# game/data/art/src/furn_*/furn_*.sculta); the 11 furnishing items now name
	# them in model_path and their painted icon in thumbnail_path. 84 -> 87
	# with the three authored house-tier props (house_claim, house_cottage,
	# house_hall in props/, built with sculta; HouseData.model_path names
	# them). 87 -> 101 with the fourteen sculta-authored gear models T097
	# added (gear_mace, gear_spear, gear_lance, gear_scythe, gear_bow,
	# gear_crossbow, gear_wand, gear_relic, gear_legs, gear_bracers,
	# gear_amulet, gear_bracelet, gear_breather, gear_tablet in gear/;
	# gate: probe_gear_library). 101 -> 104 with the three authored interior
	# shell props (interior_claim, interior_cottage, interior_hall in props/,
	# built with sculta from game/data/art/src/interior_*/interior_*.sculta;
	# HouseData.interior_model_path names them). 104 -> 103 with the round-10
	# dead-reader cut of the unused block_ref_cube calibration block
	# (T141-SYN-M8BQZ; the Blender smoke test now stages its cube outside
	# data/models). 103 -> 114 with the eleven mount models (mount_* in
	# mounts/, art/models round 1: sculta-authored, MountData.model_path
	# names each one through the mounts path edge). 114 -> 120 with the six
	# glider models (glider_* in gliders/, art/models round 2: sculta-authored,
	# MountData.model_path names each one through the same edge).
	# 120 -> 121 with the longsword (gear_sword_longsword in gear/, the
	# model-import door proof for the image-to-3D round; wep_iron_sword wears it).
	_assert(records.size() == 125, "registry holds the 125 shipped records (got %d)" % records.size())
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
	# A `_lod<n>.glb` file is a VARIANT named by a record's chain (#196), not a
	# model with a record of its own; the base GLBs still all need one.
	var base_glbs := []
	var variant_glbs := []
	for g in glbs:
		if _is_lod_variant(g):
			variant_glbs.append(g)
		else:
			base_glbs.append(g)
	var missing_records := []
	for g in base_glbs:
		if not ResourceLoader.exists(g.get_basename() + ".tres"):
			missing_records.append(g)
	_assert(base_glbs.size() >= 41, "the registry directory ships %d base GLBs" % base_glbs.size())
	_assert(missing_records.is_empty(), "every shipped .glb has a record %s" % str(missing_records))
	var named_variants := {}
	for m in records:
		for p in m.lod_asset_paths:
			named_variants[p] = m.id
	var orphan_variants := []
	for v in variant_glbs:
		if not named_variants.has(v):
			orphan_variants.append(v)
	_assert(orphan_variants.is_empty(), "every _lod<n>.glb variant is named by a record chain %s" % str(orphan_variants))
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
	var npc_src := FileAccess.get_file_as_string("res://core/entities/npc_entity.gd")
	_assert(npc_src.contains("_mount_lod_chain(") and npc_src.contains("lod_for_distance("),
		"npc_entity.gd mounts the record's chain and asks the record for the level (T097)")
	_assert(not npc_src.contains("LOD_DISTANCE"), "npc_entity.gd carries no distance literal either")

	# --- 6. the swap on a MOUNTED body ----------------------------------
	# Sections 2 and 5 prove the law and that the source names it. Neither
	# can tell a working flip from a hidden one, so this drives the real
	# mount: a bare enemy body, a camera, and a record whose chain names two
	# shipped assets.
	print("-- 6. mounted swap")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_position = Vector3.ZERO
	cam.current = true
	var enemy_script: GDScript = load("res://entities/enemy.gd")
	_assert(enemy_script != null, "enemy.gd loads as a script")
	if enemy_script != null:
		var body = enemy_script.new()
		body.display_name = "LOD Probe Body"
		root.add_child(body)
		var rec := _rec("probe_lod_body", WOLF)
		rec.install_lod(PackedStringArray([SLIME]), PackedFloat32Array([30.0]))
		body._model_data_cache = rec
		_assert(body._mount_base_model(rec), "level 0 mounts from the record's asset")
		body._mount_lod_chain(rec)
		_assert(body._model_lod_roots.size() == 1, "the chain mounted its one variant")
		var base_root: Node = body.get_node_or_null("ModelRoot")
		_assert(base_root != null, "level 0 has a ModelRoot")

		body.global_position = Vector3(2, 0, 0)
		body._apply_model_lod()
		_assert(body.current_model_lod_level() == 0, "2 m from the camera is level 0 (full detail)")
		_assert(base_root != null and base_root.visible, "level 0 root is visible at 2 m")

		body.global_position = Vector3(45, 0, 0)
		body._apply_model_lod()
		_assert(body.current_model_lod_level() == 1, "45 m is the authored variant (level 1)")
		var lod_root: Node = body.get_node_or_null("ModelRootLOD1")
		_assert(lod_root != null and lod_root.visible, "level 1 root is visible at 45 m")
		_assert(base_root != null and not base_root.visible, "full detail is hidden at 45 m")

		body.global_position = Vector3(5, 0, 0)
		body._apply_model_lod()
		_assert(body.current_model_lod_level() == 0, "walking back in restores full detail")
		_assert(base_root != null and base_root.visible, "level 0 root is visible again")

		# No chain: today's behaviour, at any range (the no-regression case).
		var plain_body = enemy_script.new()
		plain_body.display_name = "Plain Probe Body"
		root.add_child(plain_body)
		var plain_rec := _rec("probe_lod_plain", WOLF)
		plain_body._model_data_cache = plain_rec
		_assert(plain_body._mount_base_model(plain_rec), "a plain record mounts its asset")
		plain_body._mount_lod_chain(plain_rec)
		plain_body.global_position = Vector3(2000, 0, 0)
		plain_body._apply_model_lod()
		_assert(plain_body.current_model_lod_level() == 0, "a record with no chain is level 0 at 2 km")
		var plain_root: Node = plain_body.get_node_or_null("ModelRoot")
		_assert(plain_root != null and plain_root.visible, "a plain record still draws its mesh at 2 km")

		# A variant whose asset vanished costs that level, never the mount.
		var hole_body = enemy_script.new()
		hole_body.display_name = "Hole Probe Body"
		root.add_child(hole_body)
		var hole_rec := _rec("probe_lod_hole", WOLF)
		hole_rec.install_lod(PackedStringArray([MODELS_ROOT + "enemies/enemy_there_is_no_such.glb"]), PackedFloat32Array([30.0]))
		hole_body._model_data_cache = hole_rec
		_assert(hole_body._mount_base_model(hole_rec), "a holey record still mounts level 0")
		hole_body._mount_lod_chain(hole_rec)
		_assert(hole_body._model_lod_roots.is_empty(), "a missing variant mounts nothing (warned, not crashed)")
		hole_body.global_position = Vector3(45, 0, 0)
		hole_body._apply_model_lod()
		_assert(hole_body.current_model_lod_level() == 0, "a holey chain falls back to the nearest mounted level")

		# T097: an NPC body mounts its record's chain and switches by distance,
		# and the skinned variant plays the base body's idle clip.
		var npc_script: GDScript = load("res://core/entities/npc_entity.gd")
		var npc_data_script: GDScript = load("res://core/schemas/npc_data.gd")
		_assert(npc_script != null and npc_data_script != null, "NPC entity + data scripts load")
		if npc_script != null and npc_data_script != null:
			var npc = npc_script.new()
			npc.npc_data = npc_data_script.new()
			npc.npc_data.id = "lod_probe_npc"
			npc.npc_data.model_id = "npc_guard_village"
			root.add_child(npc)
			npc.global_position = Vector3(2, 0, 0)
			npc._apply_model_lod()
			var npc_base: Node = npc.get_node_or_null("ModelRoot")
			_assert(npc._model_lod_roots.size() == 1, "the NPC mount built its one variant")
			_assert(npc.current_model_lod_level() == 0 and npc_base != null and npc_base.visible,
				"the NPC at 2 m shows level 0")
			npc.global_position = Vector3(400, 0, 0)
			npc._apply_model_lod()
			var npc_lod: Node = npc.get_node_or_null("ModelRootLOD1")
			_assert(npc.current_model_lod_level() == 1, "the NPC at 400 m is the authored variant")
			_assert(npc_lod != null and npc_lod.visible and not npc_base.visible,
				"the NPC variant is drawn and full detail is hidden")
			var npc_lod_anim: AnimationPlayer = npc._lod_anims.get(1)
			_assert(npc_lod_anim != null and npc_lod_anim.current_animation == "idle",
				"the NPC variant plays the base body's idle clip")
			npc.global_position = Vector3(2, 0, 0)
			npc._apply_model_lod()
			_assert(npc.current_model_lod_level() == 0 and npc_base.visible and not npc_lod.visible,
				"the NPC walking back in restores full detail")
			npc.free()
		print("ModelLod: %d passed, %d failed" % [_pass, _fail])

	# --- 7. shipped chains (#196) -----------------------------------------
	# The law above is proven with synthetic chains. This leg reads the
	# records shipped on disk: each one that carries a chain must switch at
	# ITS declared distance, and its `_lod1` asset must draw fewer triangles
	# than level 0.
	print("-- 7. shipped chains")
	var chained := 0
	for m in records:
		if not m.has_lod():
			continue
		chained += 1
		var d: float = m.lod_distances[0]
		_assert(m.lod_distances.size() == 1 and m.lod_asset_paths.size() == 1,
			"%s: one variant at one declared distance" % m.id)
		_assert(m.lod_for_distance(0.0) == 0, "%s: 0 m -> level 0" % m.id)
		_assert(m.lod_for_distance(d - 0.01) == 0,
			"%s: %.2f m (below %.1f m) -> level 0" % [m.id, d - 0.01, d])
		_assert(m.lod_for_distance(d) == 1,
			"%s: %.1f m (the declared distance) -> level 1" % [m.id, d])
		_assert(m.lod_for_distance(d + 0.01) == 1, "%s: %.2f m -> level 1" % [m.id, d + 0.01])
		var t0 := _scene_tris(m.asset_path)
		var t1 := _scene_tris(m.lod_asset_for(1))
		_assert(t1 > 0 and t1 < t0,
			"%s: _lod1 draws fewer triangles than level 0 (%d -> %d)" % [m.id, t0, t1])
		print("    %s: LOD1 at %.0f m, tris %d -> %d (-%.1f%%)" % [m.id, d, t0, t1, 100.0 * (t0 - t1) / maxf(float(t0), 1.0)])
	# 3 marker monoliths (T095) + every NPC and enemy actor body (T097: 18 NPCs
	# + 32 enemy bodies, the skinned box-kit bodies and the static dummy). The
	# player bodies stay single-level: 276 tris each and always beside the camera.
	_assert(chained == 53, "53 shipped records carry a LOD chain (got %d)" % chained)
	print("ModelLod: %d passed, %d failed" % [_pass, _fail])


## True for a decimated variant file (`<name>_lod<n>.glb`), false for a model.
func _is_lod_variant(path: String) -> bool:
	var re := RegEx.new()
	re.compile("_lod[0-9]+\\.glb$")
	return re.search(path) != null


## Triangles drawn by a packed model scene: sum of every MeshInstance3D mesh's
## faces (3 vertices per face).
func _scene_tris(path: String) -> int:
	var packed = load(path) as PackedScene
	if packed == null:
		return -1
	var inst: Node = packed.instantiate()
	var t := 0
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mesh: Mesh = (n as MeshInstance3D).mesh
			if mesh != null:
				t += mesh.get_faces().size() / 3
		for c in n.get_children():
			stack.append(c)
	inst.free()
	return t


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
