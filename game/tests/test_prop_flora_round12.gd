## test_prop_flora_round12.gd -- AAA round 12 biome flora checks.
##
##   R1  four new decorative detail kinds are appended after round 10
##       (PANSCRUB 16, LICHEN 17, MARISCO 18, WILDFLOWER 19), ids untouched;
##   R2  biome gating: each new kind resolves by `_detail_kind` on its own
##       biomes and NEVER on the wrong ones, and the old rosters stay intact;
##   R3  derived records for every new kind carry their authored params in
##       range, are deterministic per chunk, and never appear off-biome;
##   R4  batch builders produce named MultiMeshes with authored counts, sit on
##       detail_seat_radial, and ride cached wind materials with distinct
##       per-batch wind phases;
##   R5  wildflower palette has four distinct petal stops and per-site hue
##       drift re-colours the bloom heads;
##   R6  the new kinds are decorative: `_register_land_harvest` ignores them;
##   R7  the wind shader carries the round-12 gust-direction + phase uniforms
##       and stays WebGL2 safe (no screen/depth reads, no new samplers);
##   R8  single-instance wrappers and the far pan-scrub proxy build cleanly.
## Run: godot --headless --path . --script res://tests/test_prop_flora_round12.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const LIFT: float = 0.52
const NEW_KINDS: Array = [PropLayer.KIND_PANSCRUB, PropLayer.KIND_LICHEN,
	PropLayer.KIND_MARISCO, PropLayer.KIND_WILDFLOWER]
const SHADER_PATH := "res://data/shaders/foliage_wind.gdshader"


## A pinned-biome provider for the record checks: every site is dry land of
## one biome, so the round-12 kind ladder can be sampled without scanning the
## whole planet for matching chunks.
class PinBiome:
	var bi: int = 0
	var h: float = 12.0
	func biome_id(_d: Vector3) -> int:
		return bi
	func detail_density(_b: int) -> float:
		return 20.0
	func ground_height(_d: Vector3) -> float:
		return h
	func sea_level() -> float:
		return 0.0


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


func _mmi(node: Node, nm: String) -> MultiMeshInstance3D:
	return node.get_node_or_null(nm) as MultiMeshInstance3D


func _sample_counts(layer, bi: int, rng: RandomNumberGenerator, n: int = 2500) -> Dictionary:
	var counts: Dictionary = {}
	for _i in range(n):
		var kd: int = layer._detail_kind(bi, rng)
		counts[kd] = int(counts.get(kd, 0)) + 1
	return counts


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	root.add_child(parent)
	layer.configure(Provider.new(), RADIUS, parent, 6)
	layer.ground_lift = LIFT
	var provider = layer.provider
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER

	# --- R1: constants ------------------------------------------------
	_check("R1a round-12 kinds are 16..19, appended after TALLGRASS (%d)" % PropLayer.KIND_TALLGRASS,
		PropLayer.KIND_TALLGRASS == 15
		and PropLayer.KIND_PANSCRUB == 16 and PropLayer.KIND_LICHEN == 17
		and PropLayer.KIND_MARISCO == 18 and PropLayer.KIND_WILDFLOWER == 19)
	_check("R1b old ids untouched (TUFT 0, FLOWER 1, STUMP 13, BERRY 14)",
		PropLayer.KIND_TUFT == 0 and PropLayer.KIND_FLOWER == 1
		and PropLayer.KIND_STUMP == 13 and PropLayer.KIND_BERRY == 14)

	# --- R2: biome gating (right biome > 0, wrong biome == 0) ---------
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261212
	var gate_ok: bool = true
	var gate_log: Array = []
	var right_map: Dictionary = {
		PropLayer.KIND_PANSCRUB: [TerrainGen.BiomeId.DESERT, TerrainGen.BiomeId.BADLANDS],
		PropLayer.KIND_LICHEN: [TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.STEPPE, TerrainGen.BiomeId.ALPINE],
		PropLayer.KIND_MARISCO: [TerrainGen.BiomeId.SHORE],
		PropLayer.KIND_WILDFLOWER: [TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.ALPINE_MEADOW],
	}
	var all_biomes: Array = [TerrainGen.BiomeId.SHORE, TerrainGen.BiomeId.ALPINE,
		TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.DESERT, TerrainGen.BiomeId.SWAMP,
		TerrainGen.BiomeId.TAIGA, TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.GRASSLAND,
		TerrainGen.BiomeId.ALPINE_MEADOW, TerrainGen.BiomeId.JUNGLE,
		TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.STEPPE, TerrainGen.BiomeId.BADLANDS]
	var per_biome: Dictionary = {}
	for bi in all_biomes:
		per_biome[bi] = _sample_counts(layer, bi, rng)
	for kind in NEW_KINDS:
		var allowed: Array = right_map[kind]
		for bi in all_biomes:
			var n: int = int(per_biome[bi].get(kind, 0))
			if allowed.has(bi):
				if n <= 0:
					gate_ok = false
					gate_log.append("kind %d missing on biome %d" % [kind, bi])
			elif n > 0:
				gate_ok = false
				gate_log.append("kind %d leaked on biome %d (%d)" % [kind, bi, n])
	_check("R2a every new kind resolves on its own biomes and nowhere else %s" % str(gate_log), gate_ok)
	var shore_c: Dictionary = per_biome[TerrainGen.BiomeId.SHORE]
	var tundra_c: Dictionary = per_biome[TerrainGen.BiomeId.TUNDRA]
	var desert_c: Dictionary = per_biome[TerrainGen.BiomeId.DESERT]
	var grass_c: Dictionary = per_biome[TerrainGen.BiomeId.GRASSLAND]
	var savanna_c: Dictionary = per_biome[TerrainGen.BiomeId.SAVANNA]
	var forest_c: Dictionary = per_biome[TerrainGen.BiomeId.FOREST]
	_check("R2b old shore roster intact (shell %d, wrack %d, reed %d, bare %d)" % [
		int(shore_c.get(PropLayer.KIND_SHELL, 0)), int(shore_c.get(PropLayer.KIND_WRACK, 0)),
		int(shore_c.get(PropLayer.KIND_REED, 0)), int(shore_c.get(-1, 0))],
		int(shore_c.get(PropLayer.KIND_SHELL, 0)) > 0 and int(shore_c.get(PropLayer.KIND_WRACK, 0)) > 0
		and int(shore_c.get(PropLayer.KIND_REED, 0)) > 0 and int(shore_c.get(-1, 0)) > 0)
	_check("R2c desert keeps cactus/tuft/ore and no berry or tallgrass (cactus %d, tuft %d, ore %d)" % [
		int(desert_c.get(PropLayer.KIND_CACTUS, 0)), int(desert_c.get(PropLayer.KIND_TUFT, 0)),
		int(desert_c.get(PropLayer.KIND_ORE, 0))],
		int(desert_c.get(PropLayer.KIND_CACTUS, 0)) > 0 and int(desert_c.get(PropLayer.KIND_TUFT, 0)) > 0
		and int(desert_c.get(PropLayer.KIND_ORE, 0)) > 0
		and int(desert_c.get(PropLayer.KIND_BERRY, 0)) == 0
		and int(desert_c.get(PropLayer.KIND_TALLGRASS, 0)) == 0)
	_check("R2d tundra keeps tuft/tallgrass/ore (tallgrass %d)" % int(tundra_c.get(PropLayer.KIND_TALLGRASS, 0)),
		int(tundra_c.get(PropLayer.KIND_TALLGRASS, 0)) > 0 and int(tundra_c.get(PropLayer.KIND_TUFT, 0)) > 0
		and int(tundra_c.get(PropLayer.KIND_ORE, 0)) > 0)
	_check("R2e grassland and savanna keep flower/log/stump/berry/tallgrass/bush",
		int(grass_c.get(PropLayer.KIND_FLOWER, 0)) > 0 and int(grass_c.get(PropLayer.KIND_LOG, 0)) > 0
		and int(grass_c.get(PropLayer.KIND_STUMP, 0)) > 0 and int(grass_c.get(PropLayer.KIND_BERRY, 0)) > 0
		and int(grass_c.get(PropLayer.KIND_TALLGRASS, 0)) > 0 and int(grass_c.get(PropLayer.KIND_BUSH, 0)) > 0
		and int(savanna_c.get(PropLayer.KIND_FLOWER, 0)) > 0 and int(savanna_c.get(PropLayer.KIND_BERRY, 0)) > 0
		and int(savanna_c.get(PropLayer.KIND_TALLGRASS, 0)) > 0)
	_check("R2f forest keeps berry/tallgrass and no round-12 kinds (berry %d, tallgrass %d)" % [
		int(forest_c.get(PropLayer.KIND_BERRY, 0)), int(forest_c.get(PropLayer.KIND_TALLGRASS, 0))],
		int(forest_c.get(PropLayer.KIND_BERRY, 0)) > 0 and int(forest_c.get(PropLayer.KIND_TALLGRASS, 0)) > 0
		and int(forest_c.get(PropLayer.KIND_PANSCRUB, 0)) == 0 and int(forest_c.get(PropLayer.KIND_LICHEN, 0)) == 0
		and int(forest_c.get(PropLayer.KIND_MARISCO, 0)) == 0 and int(forest_c.get(PropLayer.KIND_WILDFLOWER, 0)) == 0)

	# R2g: the same biome seed gives the same ladder sequence (pure per call).
	var ra := RandomNumberGenerator.new()
	ra.seed = 9911
	var rb := RandomNumberGenerator.new()
	rb.seed = 9911
	var same_seq: bool = true
	for _i in range(400):
		if layer._detail_kind(TerrainGen.BiomeId.DESERT, ra) != layer._detail_kind(TerrainGen.BiomeId.DESERT, rb):
			same_seq = false
			break
	_check("R2g kind ladder is deterministic for a seeded rng", same_seq)

	# --- R3: derived records: params, biomes, determinism ----------------
	# Drive `_derive_details` directly with a pinned-biome provider: every site
	# is dry land of one biome, so one 90-site sweep samples its whole ladder.
	var det_layer = PropLayer.new()
	var det_parent := Node3D.new()
	root.add_child(det_parent)
	var pin := PinBiome.new()
	det_layer.configure(pin, RADIUS, det_parent, 6)
	det_layer.ground_lift = LIFT
	var sweep_key: int = PropChunk.chunk_for_dir(spawn, 6)
	var sweep_bottom: int = PropChunk.make_key(0, 7, 7)
	var seen_kinds: Dictionary = {}
	var bad_params: Array = []
	var off_biome: Array = []
	var sample_biomes: Array = [TerrainGen.BiomeId.DESERT, TerrainGen.BiomeId.BADLANDS,
		TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.STEPPE, TerrainGen.BiomeId.ALPINE,
		TerrainGen.BiomeId.SHORE, TerrainGen.BiomeId.GRASSLAND,
		TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.ALPINE_MEADOW]
	var sweep_cache: Dictionary = {}
	for bi in sample_biomes:
		pin.bi = bi
		var out: Dictionary = {"instances": [], "tufts": []}
		det_layer._derive_details(sweep_bottom + bi, 90, out, [])
		sweep_cache[bi] = out
		for rec in out.get("instances", []):
			if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
				continue
			var kd: int = int(rec.get("kind", -1))
			if not NEW_KINDS.has(kd):
				continue
			seen_kinds[kd] = int(seen_kinds.get(kd, 0)) + 1
			var allowed: Array = right_map[kd]
			if not allowed.has(int(rec.get("bid", -1))) or int(rec.get("bid", -1)) != bi:
				off_biome.append("kind %d on biome %d" % [kd, int(rec.get("bid", -1))])
			if kd == PropLayer.KIND_PANSCRUB:
				if not rec.has("r_b") or not rec.has("h_b") or not rec.has("tint") or not rec.has("tip_n") or not rec.has("yaw"):
					bad_params.append("panscrub missing key")
				elif float(rec["r_b"]) < 0.30 or float(rec["r_b"]) > 0.62 or float(rec["h_b"]) < 0.45 \
						or float(rec["h_b"]) > 0.85 or int(rec["tip_n"]) < 4 or int(rec["tip_n"]) > 8:
					bad_params.append("panscrub range")
			elif kd == PropLayer.KIND_LICHEN:
				if not rec.has("r_l") or not rec.has("tint") or not rec.has("n") or not rec.has("yaw"):
					bad_params.append("lichen missing key")
				elif float(rec["r_l"]) < 0.55 or float(rec["r_l"]) > 1.05 or int(rec["n"]) < 5 or int(rec["n"]) > 8:
					bad_params.append("lichen range")
			elif kd == PropLayer.KIND_MARISCO:
				if not rec.has("h_m") or not rec.has("tint") or not rec.has("n") or not rec.has("yaw"):
					bad_params.append("marisco missing key")
				elif float(rec["h_m"]) < 0.85 or float(rec["h_m"]) > 1.50 or int(rec["n"]) < 4 or int(rec["n"]) > 7:
					bad_params.append("marisco range")
			elif kd == PropLayer.KIND_WILDFLOWER:
				if not rec.has("patch_r") or not rec.has("stem_h") or not rec.has("bloom_n") \
						or not rec.has("pal") or not rec.has("hue") or not rec.has("yaw"):
					bad_params.append("wildflower missing key")
				elif float(rec["patch_r"]) < 0.65 or float(rec["patch_r"]) > 1.25 \
						or float(rec["stem_h"]) < 0.55 or float(rec["stem_h"]) > 1.05 \
						or int(rec["bloom_n"]) < 6 or int(rec["bloom_n"]) > 9 \
						or int(rec["pal"]) < 0 or int(rec["pal"]) > 3:
					bad_params.append("wildflower range")
	_check("R3a derived records for all four new kinds were observed (%s)" % str(seen_kinds),
		seen_kinds.size() == NEW_KINDS.size())
	_check("R3b every new record has its authored params in range %s" % str(bad_params), bad_params.is_empty())
	_check("R3c no new kind ever derives off its biomes %s" % str(off_biome), off_biome.is_empty())
	# Wrong-biome sweeps: each pinned biome carries exactly the new kinds the
	# right-biome map allows there and zero of the others (desert -> panscrub
	# only, tundra -> lichen only, shore -> marisco only, grassland ->
	# wildflower only; badlands/steppe/alpine/meadow follow the same map).
	var cross_ok: bool = true
	var cross_log: Array = []
	for bi in sample_biomes:
		for kind in NEW_KINDS:
			var n_on: int = 0
			for rec in (sweep_cache[bi] as Dictionary).get("instances", []):
				if int(rec.get("kind", -1)) == int(kind):
					n_on += 1
			var allowed_here: bool = (right_map[kind] as Array).has(bi)
			if (allowed_here and n_on <= 0) or (not allowed_here and n_on > 0):
				cross_ok = false
				cross_log.append("bi %d kind %d n %d" % [bi, kind, n_on])
	_check("R3d each pinned sweep carries exactly its allowed new kinds %s" % str(cross_log), cross_ok)
	pin.bi = TerrainGen.BiomeId.DESERT
	var again: Dictionary = {"instances": [], "tufts": []}
	det_layer._derive_details(sweep_bottom + TerrainGen.BiomeId.DESERT, 90, again, [])
	_check("R3e re-deriving the same pinned sweep is byte-identical (deterministic records)",
		var_to_str(sweep_cache[TerrainGen.BiomeId.DESERT]) == var_to_str(again))

	# --- R4: batch builders, counts, seat law, wind phases --------------
	var holder := Node3D.new()
	root.add_child(holder)
	var recs: Array = [
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_PANSCRUB, "dir": spawn,
			"h": 5.0, "bid": 5, "site_id": "t_pan", "r_b": 0.5, "h_b": 0.7,
			"tint": 0.4, "tip_n": 6, "yaw": 0.2},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_LICHEN, "dir": spawn,
			"h": 5.0, "bid": 4, "site_id": "t_lichen", "r_l": 0.24, "tint": 0.3,
			"n": 5, "yaw": 0.4},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_MARISCO, "dir": spawn,
			"h": 5.0, "bid": 2, "site_id": "t_marisco", "h_m": 1.2, "tint": 0.6,
			"n": 4, "yaw": 0.7},
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_WILDFLOWER, "dir": spawn,
			"h": 5.0, "bid": 9, "site_id": "t_wild", "patch_r": 0.28, "stem_h": 0.26,
			"bloom_n": 4, "pal": 2, "hue": 0.5, "yaw": 0.1},
	]
	layer._build_detail_batch(recs, holder)
	var got: Dictionary = _mmi_counts(holder)
	_check("R4a pan scrub batch parts + counts (PanScrub=%d PanCrystal=%d)" % [
		int(got.get("PanScrub", 0)), int(got.get("PanCrystal", 0))],
		int(got.get("PanScrub", 0)) == 1 and int(got.get("PanCrystal", 0)) == 6)
	_check("R4b lichen batch parts + counts (Lichen=%d LichenCrest=%d)" % [
		int(got.get("Lichen", 0)), int(got.get("LichenCrest", 0))],
		int(got.get("Lichen", 0)) == 5 and int(got.get("LichenCrest", 0)) == 5)
	_check("R4c marisco batch parts + counts (Marisco=%d MariscoHead=%d)" % [
		int(got.get("Marisco", 0)), int(got.get("MariscoHead", 0))],
		int(got.get("Marisco", 0)) == 4 and int(got.get("MariscoHead", 0)) == 4)
	_check("R4d wildflower batch parts + counts (WildflowerStem=%d Wildflower=%d)" % [
		int(got.get("WildflowerStem", 0)), int(got.get("Wildflower", 0))],
		int(got.get("WildflowerStem", 0)) == 4 and int(got.get("Wildflower", 0)) == 4)
	# Headless MultiMesshes do not keep per-instance buffers, so the seat law
	# is pinned from the builder source: every new builder seats through
	# detail_seat_radial and raises its stems/crests with _y_scaled_basis.
	var pl_src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var r12_src: String = pl_src.substr(pl_src.find("## Pan scrub (round 12)"))
	r12_src = r12_src.substr(0, r12_src.find("## Detail prop build:"))
	_check("R4e every round-12 builder seats through detail_seat_radial and no raw radius + lift",
		r12_src.contains("detail_seat_radial(") and not r12_src.contains("radius_m + ground_lift")
		and r12_src.contains("Transform3D(frame.scaled(") and r12_src.contains("Transform3D(_y_scaled_basis("))
	_check("R4f round-12 builder source carries all four batch builders",
		r12_src.contains("func _batch_panscrub_details(")
		and r12_src.contains("func _batch_lichen_details(")
		and r12_src.contains("func _batch_marisco_details(")
		and r12_src.contains("func _batch_wildflower_details("))
	# Materials: wind ShaderMaterials with distinct, bound phase values.
	var phases: Array = []
	var mats: Array = [layer._panscrub_material(), layer._lichen_material(),
		layer._marisco_material(), layer._wildflower_material()]
	var sh: Shader = load(SHADER_PATH) as Shader
	var mat_ok: bool = true
	for m in mats:
		if not (m is ShaderMaterial) or m.shader != sh:
			mat_ok = false
			continue
		var ph: float = float(m.get_shader_parameter("wind_phase"))
		if ph <= 0.0 or phases.has(ph):
			mat_ok = false
		phases.append(ph)
		if not (m.get_shader_parameter("wind_gust_dir") is Vector2):
			mat_ok = false
	_check("R4g new batch materials are wind ShaderMaterials with distinct bound phases %s" % str(phases),
		mat_ok and phases.size() == 4)
	_check("R4h new materials are cached (same instance on second call)",
		layer._panscrub_material() == mats[0] and layer._marisco_material() == mats[2]
		and layer._wildflower_material() == mats[3])
	var detail_mats_ok: bool = true
	for nm in ["PanScrub", "PanCrystal", "Lichen", "LichenCrest", "Marisco", "MariscoHead", "WildflowerStem", "Wildflower"]:
		var mmi: MultiMeshInstance3D = _mmi(holder, nm)
		if mmi == null or not (mmi.material_override is ShaderMaterial) or mmi.material_override.shader != sh:
			detail_mats_ok = false
	_check("R4i every new batch part rides the foliage wind shader", detail_mats_ok)
	# R4j (T097 clipmap primitive audit): the wildflower parts stay on their
	# cheap dedicated meshes -- an 8-tri bloom and a 6-tri open stem tube. The
	# family used to ride the 70-tri stone sphere and the 36-tri capped
	# cylinder: 18,955 blooms made those two parts 96% of the whole globe
	# MultiMesh triangle bill (2.01M of 2.10M).
	var wf_head: MultiMeshInstance3D = _mmi(holder, "Wildflower")
	var wf_stem: MultiMeshInstance3D = _mmi(holder, "WildflowerStem")
	var wf_ht: int = -1
	var wf_st: int = -1
	if wf_head != null and wf_head.multimesh != null and wf_head.multimesh.mesh != null:
		wf_ht = wf_head.multimesh.mesh.get_faces().size() / 3
	if wf_stem != null and wf_stem.multimesh != null and wf_stem.multimesh.mesh != null:
		wf_st = wf_stem.multimesh.mesh.get_faces().size() / 3
	_check("R4j wildflower parts ride the cheap dedicated meshes (bloom=%d stem=%d tris; bloom<=8 stem<=6)" % [wf_ht, wf_st],
		wf_ht >= 1 and wf_ht <= 8 and wf_st >= 1 and wf_st <= 6)
	_check("R4j the wildflower part meshes are cached (same instance on second call)",
		wf_head != null and wf_stem != null
		and layer._wildflower_bloom_mesh() == wf_head.multimesh.mesh
		and layer._wildflower_stem_mesh() == wf_stem.multimesh.mesh)

	# --- R5: wildflower palette and hue drift ---------------------------
	var pal: Array = layer._wildflower_palette()
	var distinct: bool = pal.size() == 4
	for i in range(pal.size()):
		for j in range(i + 1, pal.size()):
			var ca: Color = pal[i]
			var cb: Color = pal[j]
			var d: float = Vector3(ca.r - cb.r, ca.g - cb.g, ca.b - cb.b).length()
			if d < 0.12:
				distinct = false
	_check("R5a wildflower palette has four distinct petal stops (%d)" % pal.size(), distinct)
	var hc0: Color = PropLayer._wildflower_bloom_col(0, 0.1)
	var hc1: Color = PropLayer._wildflower_bloom_col(0, 0.9)
	var hc0b: Color = PropLayer._wildflower_bloom_col(0, 0.1)
	var hc3: Color = PropLayer._wildflower_bloom_col(3, 0.5)
	_check("R5b site hue drifts bloom paint (%s vs %s) and is deterministic" % [str(hc0), str(hc1)],
		not hc0.is_equal_approx(hc1) and hc0.is_equal_approx(hc0b))
	_check("R5c palette stops paint differently (gold %s vs white %s)" % [str(hc0), str(hc3)],
		absf(hc0.r - hc3.r) + absf(hc0.g - hc3.g) + absf(hc0.b - hc3.b) > 0.10)
	var r4m := Node3D.new()
	root.add_child(r4m)
	layer._build_detail_batch([
		{"family": PropLayer.FAMILY_DETAIL, "kind": PropLayer.KIND_WILDFLOWER, "dir": spawn,
			"h": 5.0, "bid": 9, "site_id": "w_a", "patch_r": 0.25, "stem_h": 0.25,
			"bloom_n": 3, "pal": 0, "hue": 0.1, "yaw": 0.0},
	], r4m)
	_check("R5d wildflower builder emits the stem + petal batches for a single site",
		int(_mmi_counts(r4m).get("WildflowerStem", 0)) == 3 and int(_mmi_counts(r4m).get("Wildflower", 0)) == 3)

	# --- R6: decorative compatibility (never harvested) -----------------
	var before_reg: int = layer._land_registered.size()
	for rec2 in recs:
		layer._register_land_harvest(rec2)
	_check("R6 new kinds are decorative and register NO harvest node (%d -> %d)" % [
		before_reg, layer._land_registered.size()], layer._land_registered.size() == before_reg)
	var src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var harvest_src: String = src.substr(src.find("func _register_land_harvest(layer,"))
	var hcut: int = harvest_src.find("\nfunc ", 10)
	if hcut < 0:
		hcut = harvest_src.find("\nstatic func ", 10)
	harvest_src = harvest_src.substr(0, hcut)
	_check("R6b harvest law still lists only MUSHROOM/ORE/BUSH",
		harvest_src.contains("KIND_MUSHROOM") and harvest_src.contains("KIND_ORE")
		and harvest_src.contains("KIND_BUSH")
		and not harvest_src.contains("KIND_PANSCRUB") and not harvest_src.contains("KIND_LICHEN")
		and not harvest_src.contains("KIND_MARISCO") and not harvest_src.contains("KIND_WILDFLOWER"))

	# --- R7: wind shader round-12 uniforms + WebGL2 safety --------------
	var f: FileAccess = FileAccess.open(SHADER_PATH, FileAccess.READ)
	var sh_src: String = f.get_as_text() if f != null else ""
	var uniform_names: Array = []
	if sh != null:
		for u in sh.get_shader_uniform_list():
			uniform_names.append(str(u["name"]))
	_check("R7a shader exposes wind_gust_dir and wind_phase uniforms",
		sh != null and uniform_names.has("wind_gust_dir") and uniform_names.has("wind_phase"))
	_check("R7b shader drives the gust swell along the gust bearing and phase",
		sh_src.contains("gdir") and sh_src.contains("gpos")
		and sh_src.contains("wind_gust_dir") and sh_src.contains("wind_phase"))
	_check("R7c round-10 harmonics preserved (gust_a, gust_b, shimmer, sin(t * 3.3)",
		sh_src.contains("gust_a") and sh_src.contains("gust_b")
		and sh_src.contains("shimmer") and sh_src.find("sin(t * 3.3") >= 0)
	_check("R7d shader stays WebGL2 safe and LIT (no samplers/screen reads, no unshaded)",
		not sh_src.contains("uniform sampler") and not sh_src.contains("hint_screen_texture")
		and not sh_src.contains("hint_depth_texture") and not sh_src.contains("SCREEN_TEXTURE")
		and not sh_src.contains("unshaded") and sh_src.contains("cull_disabled")
		and not sh_src.contains("INSTANCE_CUSTOM"))

	# --- R8: single-instance wrappers + far proxy -----------------------
	var wrap := Node3D.new()
	root.add_child(wrap)
	for rec3 in recs:
		layer._build_detail(rec3, wrap)
	var pan_n: Node = wrap.get_node_or_null("PanScrub0")
	var lich_n: Node = wrap.get_node_or_null("Lichen1")
	var mar_n: Node = wrap.get_node_or_null("Marisco2")
	var wfl_n: Node = wrap.get_node_or_null("Wildflower3")
	_check("R8a per-instance wrappers build PanScrub0/Lichen1/Marisco2/Wildflower3",
		pan_n != null and int(_mmi_counts(pan_n).get("PanCrystal", 0)) == 6
		and lich_n != null and int(_mmi_counts(lich_n).get("Lichen", 0)) == 5
		and mar_n != null and int(_mmi_counts(mar_n).get("MariscoHead", 0)) == 4
		and wfl_n != null and int(_mmi_counts(wfl_n).get("Wildflower", 0)) == 4)
	var far_h := Node3D.new()
	root.add_child(far_h)
	layer._build_far_detail_batch([recs[0], recs[1]], far_h)
	var far_pan: MultiMeshInstance3D = far_h.get_node_or_null("FarDetail%d" % PropLayer.KIND_PANSCRUB) as MultiMeshInstance3D
	var far_ok: bool = far_pan != null and far_pan.multimesh != null \
		and far_pan.multimesh.instance_count == 1 and far_pan.multimesh.use_colors \
		and far_pan.material_override is StandardMaterial3D \
		and (far_pan.material_override as StandardMaterial3D).vertex_color_use_as_albedo
	_check("R8b far batch carries a pan-scrub proxy (FarDetail16, coloured vertex albedo)",
		far_ok and far_h.get_node_or_null("FarDetail17") == null)

	print("test_prop_flora_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
