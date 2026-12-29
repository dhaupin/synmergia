## test_prop_biome_dress.gd -- round 15: biome flora dress for the under-dressed
## biomes (dry bunch-grass, broadleaf understory, dwarf conifer sapling).
##
##   D1  the three decorative kinds exist at ids 20..22 (old ids untouched);
##       every target biome's ladder sweep carries its kind with records in
##       range, and unrelated biomes carry none of the three;
##   D2  pure size laws: dry-grass stalk height 0.43-1.08 m, broadleaf leaf
##       length 0.41-1.17 m, conifer tier radius narrows with tier; the batch
##       builders read those one owners and seat through detail_seat_radial;
##   D3  paint contrast: every paint stop of all three kinds separates from its
##       biome ground and the grass carpet by luminance OR channel delta >= 0.25;
##   D4  the drift pass: savanna/steppe/badlands grow dry grass, jungle/swamp
##       broadleaf, taiga pinesapling at their authored rates; two-kind biomes
##       (savanna, steppe) emit both kinds at the summed density; unrelated
##       biomes grow none of the new kinds; records are legal and deterministic;
##   D5  border cell: a cell whose centre probe is a no-drift desert still
##       grows its taiga pinesapling drift from the quadrant probes;
##   D6  snow/road refusal law unchanged: new kinds are refused under snow and
##       road, lichen remains the one snow-legal drift kind;
##   D7  budget law: a sliced drift stage resumes to the identical records as
##       the synchronous pass; the streaming path consumes the staged prep;
##       prefetch warms through the staged drift step inside its budget.
## Run: godot --headless --path game --script res://tests/test_prop_biome_dress.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const LIFT: float = 0.52
const NEW_KINDS: Array = [PropLayer.KIND_DRYGRASS, PropLayer.KIND_BROADLEAF,
	PropLayer.KIND_PINESAPLING]


## A pinned-biome provider: every site is dry land of one biome at h = 12 m.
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


## A refusal provider: every site is biome `bi` and scatter_refusal returns
## `reason` for the detail family ("snow", "road", ...).
class RefusalBiome:
	var bi: int = 0
	var reason: String = "snow"
	func biome_id(_d: Vector3) -> int:
		return bi
	func detail_density(_b: int) -> float:
		return 20.0
	func ground_height(_d: Vector3) -> float:
		return 12.0
	func sea_level() -> float:
		return 0.0
	func scatter_refusal(_d: Vector3, _family: String) -> String:
		return reason


## A border cell: desert only at the chunk centre, taiga everywhere else.
class BorderBiome:
	var center: Vector3 = Vector3.RIGHT
	func biome_id(d: Vector3) -> int:
		return TerrainGen.BiomeId.DESERT if d.angle_to(center) < 0.002 else TerrainGen.BiomeId.TAIGA
	func detail_density(_b: int) -> float:
		return 20.0
	func ground_height(_d: Vector3) -> float:
		return 12.0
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


static func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


## Separation of a paint from a ground colour: the larger of the luminance
## gap and the biggest single-channel gap.
static func _sep(a: Color, b: Color) -> float:
	var ld: float = absf(_lum(a) - _lum(b))
	var cd: float = maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
	return maxf(ld, cd)


func _kind_records(out: Dictionary, kind: int) -> Array:
	var got: Array = []
	for rec in out.get("instances", []):
		if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
			continue
		if int(rec.get("kind", -1)) == kind:
			got.append(rec)
	return got


## True when a record carries the kind's authored params in range.
func _rec_in_range(rec: Dictionary, kind: int) -> bool:
	if kind == PropLayer.KIND_DRYGRASS:
		if not rec.has("h_d") or not rec.has("n") or not rec.has("tint") or not rec.has("yaw"):
			return false
		return float(rec["h_d"]) >= 0.60 and float(rec["h_d"]) <= 1.10 \
			and int(rec["n"]) >= 5 and int(rec["n"]) <= 8 \
			and float(rec["tint"]) >= 0.0 and float(rec["tint"]) <= 1.0
	if kind == PropLayer.KIND_BROADLEAF:
		if not rec.has("h_bl") or not rec.has("leaf_n") or not rec.has("tint") or not rec.has("yaw"):
			return false
		return float(rec["h_bl"]) >= 0.70 and float(rec["h_bl"]) <= 1.30 \
			and int(rec["leaf_n"]) >= 6 and int(rec["leaf_n"]) <= 9 \
			and float(rec["tint"]) >= 0.0 and float(rec["tint"]) <= 1.0
	if kind == PropLayer.KIND_PINESAPLING:
		if not rec.has("h_p") or not rec.has("tier_n") or not rec.has("tint") or not rec.has("yaw"):
			return false
		return float(rec["h_p"]) >= 0.80 and float(rec["h_p"]) <= 1.40 \
			and int(rec["tier_n"]) >= 4 and int(rec["tier_n"]) <= 6 \
			and float(rec["tint"]) >= 0.0 and float(rec["tint"]) <= 1.0
	return false


func _run() -> void:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var dkey: int = PropChunk.chunk_for_dir(spawn, 6)
	var area_km2: float = PropChunk.chunk_area_km2(RADIUS, 6)

	# --- D1: constants + ladder records --------------------------------
	_check("D1a round-15 kinds are 20..22, appended after WILDFLOWER (19)",
		PropLayer.KIND_WILDFLOWER == 19 and PropLayer.KIND_DRYGRASS == 20
		and PropLayer.KIND_BROADLEAF == 21 and PropLayer.KIND_PINESAPLING == 22)
	_check("D1b old ids untouched (TUFT 0, LICHEN 17, WILDFLOWER 19)",
		PropLayer.KIND_TUFT == 0 and PropLayer.KIND_LICHEN == 17
		and PropLayer.KIND_WILDFLOWER == 19)

	var pin = PinBiome.new()
	var det = PropLayer.new()
	var det_parent := Node3D.new()
	root.add_child(det_parent)
	det.configure(pin, RADIUS, det_parent, 6)
	det.ground_lift = LIFT
	var base_key: int = PropChunk.make_key(0, 7, 7)
	var targets: Array = [
		[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_DRYGRASS],
		[TerrainGen.BiomeId.STEPPE, PropLayer.KIND_DRYGRASS],
		[TerrainGen.BiomeId.BADLANDS, PropLayer.KIND_DRYGRASS],
		[TerrainGen.BiomeId.JUNGLE, PropLayer.KIND_BROADLEAF],
		[TerrainGen.BiomeId.SWAMP, PropLayer.KIND_BROADLEAF],
		[TerrainGen.BiomeId.TAIGA, PropLayer.KIND_PINESAPLING],
	]
	var ladder_ok: bool = true
	var ladder_log: Array = []
	var bad_recs: int = 0
	for entry in targets:
		var bi: int = int(entry[0])
		var kind: int = int(entry[1])
		pin.bi = bi
		var out: Dictionary = {"instances": [], "tufts": []}
		det._derive_details(base_key + bi, 200, out, [])
		var got: Array = _kind_records(out, kind)
		ladder_log.append("bi %d kind %d: %d" % [bi, kind, got.size()])
		if got.is_empty():
			ladder_ok = false
		for rec in got:
			if not _rec_in_range(rec, kind):
				bad_recs += 1
	_check("D1c every target biome's ladder sweep carries its new kind %s" % ", ".join(ladder_log),
		ladder_ok)
	_check("D1d every new-kind ladder record carries its params in range (%d bad)" % bad_recs,
		bad_recs == 0)

	# Wrong-biome sweeps: unrelated biomes carry none of the three kinds.
	var wrong_biomes: Array = [TerrainGen.BiomeId.DESERT, TerrainGen.BiomeId.TUNDRA,
		TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.SHORE, TerrainGen.BiomeId.ALPINE]
	var leak: Array = []
	for bi in wrong_biomes:
		pin.bi = int(bi)
		var out_w: Dictionary = {"instances": [], "tufts": []}
		det._derive_details(base_key + 100 + int(bi), 200, out_w, [])
		for kind in NEW_KINDS:
			if not _kind_records(out_w, int(kind)).is_empty():
				leak.append("kind %d on biome %d" % [int(kind), int(bi)])
	# Cross-biome: the new kinds never trade places.
	var cross: Array = [
		[TerrainGen.BiomeId.JUNGLE, PropLayer.KIND_PINESAPLING],
		[TerrainGen.BiomeId.JUNGLE, PropLayer.KIND_DRYGRASS],
		[TerrainGen.BiomeId.TAIGA, PropLayer.KIND_BROADLEAF],
		[TerrainGen.BiomeId.TAIGA, PropLayer.KIND_DRYGRASS],
		[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_BROADLEAF],
		[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_PINESAPLING],
		[TerrainGen.BiomeId.BADLANDS, PropLayer.KIND_BROADLEAF],
	]
	for entry in cross:
		pin.bi = int(entry[0])
		var out_x: Dictionary = {"instances": [], "tufts": []}
		det._derive_details(base_key + 300 + int(entry[0]), 200, out_x, [])
		if not _kind_records(out_x, int(entry[1])).is_empty():
			leak.append("kind %d on biome %d" % [int(entry[1]), int(entry[0])])
	_check("D1e unrelated biomes carry none of the three kinds %s" % str(leak), leak.is_empty())

	# --- D2: pure size laws + single owners ----------------------------
	var dg_lo: float = PropLayer.drygrass_stalk_height(0.60, 0.0)
	var dg_hi: float = PropLayer.drygrass_stalk_height(1.10, 1.0)
	_check("D2a dry-grass stalk height spans %.3f-%.3f m (low >= 0.40, high >= 1.0, monotonic)" % [dg_lo, dg_hi],
		dg_lo >= 0.40 and dg_hi >= 1.0
		and PropLayer.drygrass_stalk_height(1.10, 0.0) > PropLayer.drygrass_stalk_height(0.60, 0.0))
	var bl_lo: float = PropLayer.broadleaf_leaf_len(0.70, 0.0)
	var bl_hi: float = PropLayer.broadleaf_leaf_len(1.30, 1.0)
	_check("D2b broadleaf leaf length spans %.3f-%.3f m (low >= 0.35, high >= 1.10, monotonic)" % [bl_lo, bl_hi],
		bl_lo >= 0.35 and bl_hi >= 1.10
		and PropLayer.broadleaf_leaf_len(1.30, 0.0) > PropLayer.broadleaf_leaf_len(0.70, 0.0))
	var ps_wide: float = PropLayer.pinesapling_tier_radius(1.40, 0.0)
	var ps_narrow: float = PropLayer.pinesapling_tier_radius(1.40, 1.0)
	var ps_small: float = PropLayer.pinesapling_tier_radius(0.80, 1.0)
	_check("D2c conifer tier radius narrows with tier (wide %.3f m, narrow %.3f m, small %.3f m)" % [ps_wide, ps_narrow, ps_small],
		ps_wide >= 0.40 and ps_narrow <= 0.25 and ps_narrow >= 0.10 and ps_small >= 0.08
		and ps_narrow < ps_wide)
	var src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var r15_src: String = src.substr(src.find("## Dry bunch-grass (round 15)"))
	r15_src = r15_src.substr(0, r15_src.find("## Detail prop build:"))
	_check("D2d builders read the one size/paint owners and seat through detail_seat_radial",
		r15_src.contains("drygrass_stalk_height(") and r15_src.contains("drygrass_stalk_col(")
		and r15_src.contains("drygrass_plume_col(") and r15_src.contains("broadleaf_leaf_len(")
		and r15_src.contains("broadleaf_leaf_col(") and r15_src.contains("broadleaf_stem_col(")
		and r15_src.contains("pinesapling_tier_radius(") and r15_src.contains("pinesapling_needle_col(")
		and r15_src.contains("pinesapling_frost_col(")
		and r15_src.contains("detail_seat_radial(")
		and not r15_src.contains("radius_m + ground_lift"))

	# --- D3: paint contrast vs biome ground + grass --------------------
	var g_grass := Color(0.38, 0.52, 0.28)
	var g_savanna := Color(0.62, 0.55, 0.26)
	var g_steppe := Color(0.52, 0.52, 0.32)
	var g_badlands := Color(0.55, 0.34, 0.26)
	var g_jungle := Color(0.14, 0.38, 0.18)
	var g_swamp := Color(0.38, 0.40, 0.24)
	var g_taiga := Color(0.26, 0.42, 0.32)
	# Dry grass: stalk + plume against savanna/steppe/badlands ground + grass.
	var dg_ok: bool = true
	var dg_worst: float = 9.0
	var dg_tag: String = ""
	for ti in range(5):
		var tone: float = float(ti) * 0.25
		var cols: Array = [PropLayer.drygrass_stalk_col(tone), PropLayer.drygrass_plume_col(tone)]
		for ci in range(cols.size()):
			for gi in [[g_savanna, "savanna"], [g_steppe, "steppe"], [g_badlands, "badlands"], [g_grass, "grass"]]:
				var s: float = _sep(cols[ci], gi[0])
				if s < dg_worst:
					dg_worst = s
					dg_tag = "c%d tone %.2f vs %s" % [ci, tone, String(gi[1])]
				if s < 0.25:
					dg_ok = false
	_check("D3a dry-grass paint separates from savanna/steppe/badlands ground and grass (worst %.2f, %s)" % [dg_worst, dg_tag],
		dg_ok)
	# Broadleaf: leaf + stem against jungle/swamp ground + grass.
	var bl_ok: bool = true
	var bl_worst: float = 9.0
	var bl_tag: String = ""
	for ti in range(5):
		var tone2: float = float(ti) * 0.25
		for ci2 in range(5):
			var tint: float = float(ci2) * 0.25
			var cols2: Array = [PropLayer.broadleaf_leaf_col(tint, tone2), PropLayer.broadleaf_stem_col(tint)]
			for k2 in range(cols2.size()):
				for gi2 in [[g_jungle, "jungle"], [g_swamp, "swamp"], [g_grass, "grass"]]:
					var s2: float = _sep(cols2[k2], gi2[0])
					if s2 < bl_worst:
						bl_worst = s2
						bl_tag = "c%d tint %.2f tone %.2f vs %s" % [k2, tint, tone2, String(gi2[1])]
					if s2 < 0.25:
						bl_ok = false
	_check("D3b broadleaf paint separates from jungle/swamp ground and grass (worst %.2f, %s)" % [bl_worst, bl_tag],
		bl_ok)
	# Pinesapling: needle + frost against taiga ground + grass.
	var ps_ok: bool = true
	var ps_worst: float = 9.0
	var ps_tag: String = ""
	for ti in range(5):
		var tone3: float = float(ti) * 0.25
		for ci3 in range(5):
			var tint3: float = float(ci3) * 0.25
			var cols3: Array = [PropLayer.pinesapling_needle_col(tint3, tone3), PropLayer.pinesapling_frost_col(tone3)]
			for k3 in range(cols3.size()):
				for gi3 in [[g_taiga, "taiga"], [g_grass, "grass"]]:
					var s3: float = _sep(cols3[k3], gi3[0])
					if s3 < ps_worst:
						ps_worst = s3
						ps_tag = "c%d tint %.2f tone %.2f vs %s" % [k3, tint3, tone3, String(gi3[1])]
					if s3 < 0.25:
						ps_ok = false
	_check("D3c pinesapling paint separates from taiga ground and grass (worst %.2f, %s)" % [ps_worst, ps_tag],
		ps_ok)

	# --- D4: drift rates, palette, determinism -------------------------
	var drift = PropLayer.new()
	var drift_parent := Node3D.new()
	root.add_child(drift_parent)
	drift.configure(pin, RADIUS, drift_parent, 6)
	drift.ground_lift = LIFT
	var single: Array = [
		[TerrainGen.BiomeId.BADLANDS, PropLayer.KIND_DRYGRASS, PropLayer.DRYGRASS_DRIFT_KM2],
		[TerrainGen.BiomeId.JUNGLE, PropLayer.KIND_BROADLEAF, PropLayer.BROADLEAF_DRIFT_KM2],
		[TerrainGen.BiomeId.SWAMP, PropLayer.KIND_BROADLEAF, PropLayer.BROADLEAF_DRIFT_KM2],
		[TerrainGen.BiomeId.TAIGA, PropLayer.KIND_PINESAPLING, PropLayer.PINESAPLING_DRIFT_KM2],
	]
	for entry in single:
		var bi: int = int(entry[0])
		var kind: int = int(entry[1])
		pin.bi = bi
		var out: Dictionary = {"instances": [], "tufts": []}
		drift._derive_flora_drift(dkey, out, [])
		var exp_n: float = float(entry[2]) * area_km2
		var legal: bool = true
		for rec in out["instances"]:
			if int(rec.get("kind", -1)) != kind or int(rec.get("bid", -1)) != bi:
				legal = false
			if str(rec.get("site_id", "")).find("fd_") != 0:
				legal = false
			if not _rec_in_range(rec, kind):
				legal = false
		_check("D4%s biome %d drift emits %d kind-%d records (expected %.1f) and every record is legal"
			% ["a" if bi == TerrainGen.BiomeId.BADLANDS else ("b" if bi == TerrainGen.BiomeId.JUNGLE else ("c" if bi == TerrainGen.BiomeId.SWAMP else "d")), bi, out["instances"].size(), kind, exp_n],
			out["instances"].size() >= int(floor(exp_n)) and out["instances"].size() <= int(floor(exp_n)) + 1
			and legal)
	# Two-kind biomes: savanna (wildflower + dry grass) and steppe (lichen + dry grass).
	var mixed: Array = [
		[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_WILDFLOWER, PropLayer.KIND_DRYGRASS,
			PropLayer.WILDFLOWER_DRIFT_KM2 + PropLayer.DRYGRASS_DRIFT_KM2],
		[TerrainGen.BiomeId.STEPPE, PropLayer.KIND_LICHEN, PropLayer.KIND_DRYGRASS,
			PropLayer.LICHEN_DRIFT_KM2 + PropLayer.DRYGRASS_DRIFT_KM2],
	]
	for entry in mixed:
		var bi2: int = int(entry[0])
		var k_a: int = int(entry[1])
		var k_b: int = int(entry[2])
		pin.bi = bi2
		var out_m: Dictionary = {"instances": [], "tufts": []}
		drift._derive_flora_drift(dkey, out_m, [])
		var exp_m: float = float(entry[3]) * area_km2
		var n_a: int = _kind_records(out_m, k_a).size()
		var n_b: int = _kind_records(out_m, k_b).size()
		_check("D4%s biome %d drift emits %d records at the summed density (expected %.1f; kind %d: %d, kind %d: %d)"
			% ["e" if bi2 == TerrainGen.BiomeId.SAVANNA else "f", bi2, out_m["instances"].size(), exp_m, k_a, n_a, k_b, n_b],
			out_m["instances"].size() >= int(floor(exp_m)) and out_m["instances"].size() <= int(floor(exp_m)) + 1
			and n_a > 0 and n_b > 0 and n_a + n_b == out_m["instances"].size())
	# Unrelated biomes grow none of the new kinds.
	# [biome, expected count]: 0 = no drift at all, -1 = non-empty with the
	# round-14 kinds only (none of the round-15 three).
	var unre: Array = [
		[TerrainGen.BiomeId.DESERT, 0],
		[TerrainGen.BiomeId.FOREST, 0],
		[TerrainGen.BiomeId.GRASSLAND, -1],
		[TerrainGen.BiomeId.TUNDRA, -1],
		[TerrainGen.BiomeId.ALPINE, -1],
		[TerrainGen.BiomeId.ALPINE_MEADOW, -1],
	]
	var unre_ok: bool = true
	var unre_log: Array = []
	for entry in unre:
		pin.bi = int(entry[0])
		var out_u: Dictionary = {"instances": [], "tufts": []}
		drift._derive_flora_drift(dkey, out_u, [])
		var want_c: int = int(entry[1])
		var got_c: int = out_u["instances"].size()
		if (want_c == 0 and got_c != 0) or (want_c < 0 and got_c <= 0):
			unre_ok = false
			unre_log.append("bi %d count %d (want %d)" % [int(entry[0]), got_c, want_c])
		for kind in NEW_KINDS:
			if not _kind_records(out_u, int(kind)).is_empty():
				unre_ok = false
				unre_log.append("kind %d leaked on bi %d" % [int(kind), int(entry[0])])
	_check("D4g desert/forest grow no drift and grassland/tundra/alpine/meadow grow none of the new kinds %s"
		% str(unre_log), unre_ok)
	pin.bi = TerrainGen.BiomeId.SAVANNA
	var out_d1: Dictionary = {"instances": [], "tufts": []}
	var out_d2: Dictionary = {"instances": [], "tufts": []}
	drift._derive_flora_drift(dkey, out_d1, [])
	drift._derive_flora_drift(dkey, out_d2, [])
	_check("D4h the same savanna chunk re-derives byte-identical drift records",
		var_to_str(out_d1) == var_to_str(out_d2))
	_check("D4i the drift palette owner answers the primary kind and total density",
		drift._drift_kind_for(TerrainGen.BiomeId.TAIGA) == PropLayer.KIND_PINESAPLING
		and absf(drift._drift_total_km2(TerrainGen.BiomeId.SAVANNA)
			- (PropLayer.WILDFLOWER_DRIFT_KM2 + PropLayer.DRYGRASS_DRIFT_KM2)) < 0.001
		and drift._drift_kind_for(TerrainGen.BiomeId.DESERT) == -1)

	# --- D5: border cell (desert centre, taiga ground) ------------------
	var border = BorderBiome.new()
	border.center = PropChunk.chunk_center_dir(dkey, 6)
	var blayer = PropLayer.new()
	var bparent := Node3D.new()
	root.add_child(bparent)
	blayer.configure(border, RADIUS, bparent, 6)
	blayer.ground_lift = LIFT
	var out_b: Dictionary = {"instances": [], "tufts": []}
	blayer._derive_flora_drift(dkey, out_b, [])
	var b_ps: int = _kind_records(out_b, PropLayer.KIND_PINESAPLING).size()
	var b_exp: float = PropLayer.PINESAPLING_DRIFT_KM2 * area_km2
	_check("D5 a desert-centre cell with taiga ground still emits pinesapling drift (%d of %d records, expected %.1f)"
		% [b_ps, out_b["instances"].size(), b_exp],
		b_ps >= int(floor(b_exp)) - 1 and b_ps == out_b["instances"].size())

	# --- D6: snow / road refusal law unchanged -------------------------
	var snowpin = RefusalBiome.new()
	var sl = PropLayer.new()
	var sl_parent := Node3D.new()
	root.add_child(sl_parent)
	sl.configure(snowpin, RADIUS, sl_parent, 6)
	sl.ground_lift = LIFT
	snowpin.reason = "snow"
	var snow_refused: bool = true
	var snow_log: Array = []
	for entry in [[TerrainGen.BiomeId.TAIGA, PropLayer.KIND_PINESAPLING],
			[TerrainGen.BiomeId.JUNGLE, PropLayer.KIND_BROADLEAF],
			[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_DRYGRASS],
			[TerrainGen.BiomeId.BADLANDS, PropLayer.KIND_DRYGRASS]]:
		snowpin.bi = int(entry[0])
		var out_s: Dictionary = {"instances": [], "tufts": []}
		sl._derive_flora_drift(dkey, out_s, [])
		if not out_s["instances"].is_empty():
			snow_refused = false
			snow_log.append("bi %d drift %d" % [int(entry[0]), out_s["instances"].size()])
		var out_sl: Dictionary = {"instances": [], "tufts": []}
		sl._derive_details(dkey, 160, out_sl, [])
		var n_new: int = 0
		for kind in NEW_KINDS:
			n_new += _kind_records(out_sl, int(kind)).size()
		if n_new > 0:
			snow_refused = false
			snow_log.append("bi %d ladder new kinds %d" % [int(entry[0]), n_new])
	_check("D6a snow-covered biomes refuse every new kind (drift + ladder) %s" % str(snow_log), snow_refused)
	snowpin.bi = TerrainGen.BiomeId.TUNDRA
	var out_st: Dictionary = {"instances": [], "tufts": []}
	sl._derive_flora_drift(dkey, out_st, [])
	_check("D6b snow-covered tundra still grows lichen drift (the one snow-legal kind, %d colonies)" % out_st["instances"].size(),
		_kind_records(out_st, PropLayer.KIND_LICHEN).size() >= int(floor(PropLayer.LICHEN_DRIFT_KM2 * area_km2)))
	snowpin.bi = TerrainGen.BiomeId.ALPINE
	var out_sa: Dictionary = {"instances": [], "tufts": []}
	sl._derive_details(dkey, 160, out_sa, [])
	var sa_new: int = 0
	for kind in NEW_KINDS:
		sa_new += _kind_records(out_sa, int(kind)).size()
	_check("D6c snow-covered alpine ladder keeps lichen (%d) and refuses every new kind (%d)"
		% [_kind_records(out_sa, PropLayer.KIND_LICHEN).size(), sa_new],
		_kind_records(out_sa, PropLayer.KIND_LICHEN).size() > 0 and sa_new == 0)
	snowpin.reason = "road"
	snowpin.bi = TerrainGen.BiomeId.TAIGA
	var out_r: Dictionary = {"instances": [], "tufts": []}
	sl._derive_flora_drift(dkey, out_r, [])
	sl._derive_details(dkey, 160, out_r, [])
	_check("D6d a road refusal still refuses pinesapling drift and ladder sites (%d records)" % out_r["instances"].size(),
		out_r["instances"].is_empty())

	# --- D7: budget law (sliced stage, consume, prefetch) --------------
	pin.bi = TerrainGen.BiomeId.TAIGA
	var out_sync: Dictionary = {"instances": [], "tufts": []}
	drift._derive_flora_drift(dkey, out_sync, [])
	var stg = PropLayer.new()
	var stg_parent := Node3D.new()
	root.add_child(stg_parent)
	stg.configure(pin, RADIUS, stg_parent, 6)
	stg.ground_lift = LIFT
	var slices: int = 0
	var done: bool = false
	while slices < 5000 and not done:
		slices += 1
		done = stg._drift_step(dkey, Time.get_ticks_usec() + 1000)
	var staged_b: Dictionary = stg._drift_ready.get(dkey, {})
	var staged: Array = staged_b.get("drift", [])
	var same: bool = done and staged.size() == out_sync["instances"].size() and not staged.is_empty()
	if same:
		for i in range(staged.size()):
			var a: Dictionary = staged[i]
			var b: Dictionary = out_sync["instances"][i]
			if a["kind"] != b["kind"] or a["bid"] != b["bid"] or a["site_id"] != b["site_id"] \
					or a["dir"] != b["dir"] or a.get("h_p") != b.get("h_p") or a.get("tint") != b.get("tint"):
				same = false
				break
	_check("D7a a sliced pinesapling drift stage (%d slices of <= 1 ms) resumes to the identical %d records"
		% [slices, staged.size()], same and slices > 1)
	# The streaming path: the real provider's spawn chunk stages under 1 ms
	# slices, `_derive_chunk` consumes the staged records, and the result
	# matches a fresh derive within the occupancy-law filter.
	var rl = PropLayer.new()
	var rl_parent := Node3D.new()
	root.add_child(rl_parent)
	rl.configure(Provider.new(), RADIUS, rl_parent, 6)
	rl.ground_lift = LIFT
	var rkey: int = PropChunk.chunk_for_dir(spawn, 6)
	var r_slices: int = 0
	var r_done: bool = false
	while r_slices < 5000 and not r_done:
		r_slices += 1
		r_done = rl._drift_step(rkey, Time.get_ticks_usec() + 1000)
	var r_ready: Dictionary = rl._drift_ready.get(rkey, {})
	var r_ready_n: int = (r_ready.get("drift", []) as Array).size()
	var fresh: Dictionary = rl.derive_fresh(rkey)
	var chunk_out: Dictionary = rl._derive_chunk(rkey, true)
	var fresh_drift: int = 0
	for rec in fresh.get("instances", []):
		if str(rec.get("site_id", "")).begins_with("fd_"):
			fresh_drift += 1
	var chunk_drift: int = 0
	for rec in chunk_out.get("instances", []):
		if str(rec.get("site_id", "")).begins_with("fd_"):
			chunk_drift += 1
	_check("D7b spawn chunk stages in %d slices, _derive_chunk consumes them (drift %d/%d) and clears the ready slot"
		% [r_slices, chunk_drift, fresh_drift],
		r_done and r_ready_n > 0 and chunk_drift >= int(floor(float(fresh_drift) * 0.9)) - 1
		and chunk_drift <= fresh_drift and not rl._drift_ready.has(rkey))
	# Prefetch warms through the staged drift step inside its budget, and a
	# 2 ms slice does not finish a full chunk (the stage continues, then an
	# unbounded step completes it into _drift_ready).
	var pf = PropLayer.new()
	var pf_parent := Node3D.new()
	root.add_child(pf_parent)
	pf.configure(Provider.new(), RADIUS, pf_parent, 6)
	pf.ground_lift = LIFT
	pf.enable_prefetch("d7")
	var mid_done: bool = pf._drift_step(rkey, Time.get_ticks_usec() + 2000)
	var mid_ok: bool = (not mid_done and pf._drift_stage.has(rkey) and pf._drift_ready.is_empty()) \
		or (mid_done and pf._drift_ready.has(rkey))
	var fin: bool = pf._drift_step(rkey, 0)
	_check("D7c a 2 ms drift slice leaves a resumable stage (or complete ready slot) and an unbounded step finishes into _drift_ready",
		mid_ok and fin and pf._drift_ready.has(rkey) and not pf._drift_stage.has(rkey))
	var pf2 = PropLayer.new()
	var pf2_parent := Node3D.new()
	root.add_child(pf2_parent)
	pf2.configure(Provider.new(), RADIUS, pf2_parent, 6)
	pf2.ground_lift = LIFT
	pf2.enable_prefetch("d7b")
	var base := Vector3(0.3, 0.4, 0.5).normalized()
	for i in range(10):
		pf2._prefetch_step((base + Vector3(0.01 * i, 0.0, 0.0)).normalized(), 1000.0)
	var warmed_ok: bool = not pf2._prefetched.is_empty()
	for k in pf2._prefetched.keys():
		if not pf2._cache.has(k):
			warmed_ok = false
	_check("D7d prefetch warms predicted cells through the staged drift step (warmed %d, all cached)"
		% pf2._prefetched.size(), warmed_ok)
	_check("D7e _prefetch_step defaults to PREFETCH_DRIFT_MS and awaits the staged drift before deriving",
		src.contains("budget_ms: float = float(PREFETCH_DRIFT_MS)")
		and src.contains("if not _drift_step(layer, target, Time.get_ticks_usec() + int(budget_ms * 1000.0)):"))

	print("test_prop_biome_dress: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
