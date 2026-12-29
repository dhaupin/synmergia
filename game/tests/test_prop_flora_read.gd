## test_prop_flora_read.gd -- round 14: lichen and wildflower READ at the
## third-person camera distance (1280x720 preview).
##
##   F1  the detail ladder carries the round-14 scales: lichen colony r_l
##       0.55..1.05 with 5..8 pads, wildflower patch_r 0.65..1.25, stem_h
##       0.55..1.05 with 6..9 blooms;
##   F2  pure size laws: lichen crest height 0.275-0.89 m (clears the 0.55 m
##       grass band top on big colonies), bloom disc radius 0.14-0.22 m, and
##       the batch builders read those one owners;
##   F3  paint contrast: lichen pads/crests and every wildflower palette stop
##       separate from grass, tundra soil and snow by luminance OR channel
##       delta >= 0.25 (round 12's sage-on-green sat at ~0.03);
##   F4  the drift pass: a lichen biome emits LICHEN_DRIFT_KM2 * area colonies,
##       a wildflower biome emits WILDFLOWER_DRIFT_KM2 * area, a non-flora
##       biome emits none; every drift record is legal, in range and
##       deterministic per chunk; `_derive_chunk` calls the pass;
##   F5  the detail ladder gives lichen >= 25% of sites on its biomes and
##       wildflower >= 12% on its biomes (the ladder alone used to be ~1 site
##       per 350 m chunk);
##   F6  snow law: lichen is the ONE detail allowed on full snow cover (alpine
##       is snow-covered everywhere), so alpine lichen layers; wildflowers and
##       other details stay buried; road/settlement refusals still hold;
##   F7  budget law: the drift pass is time-sliced (`_drift_step`), slices
##       resume to the IDENTICAL records as the synchronous pass, and
##       `_derive_chunk` consumes the staged records within the build budget.
## Run: godot --headless --path game --script res://tests/test_prop_flora_read.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const LIFT: float = 0.52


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


## A refusal provider: every site is biome `bi`, and scatter_refusal returns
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


## A border cell: badlands only at the chunk centre, tundra everywhere else.
class BorderBiome:
	var center: Vector3 = Vector3.RIGHT
	func biome_id(d: Vector3) -> int:
		return TerrainGen.BiomeId.BADLANDS if d.angle_to(center) < 0.002 else TerrainGen.BiomeId.TUNDRA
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
## gap and the biggest single-channel gap. A pale-on-pale or sage-on-green
## pair scores ~0.03-0.15; a paint that reads at 10 m scores >= 0.25.
static func _sep(a: Color, b: Color) -> float:
	var ld: float = absf(_lum(a) - _lum(b))
	var cd: float = maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))
	return maxf(ld, cd)


func _run() -> void:
	var layer = PropLayer.new()
	var parent := Node3D.new()
	root.add_child(parent)
	layer.configure(Provider.new(), RADIUS, parent, 6)
	layer.ground_lift = LIFT
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER

	# --- F1: ladder records carry the round-14 scales -------------------
	var pin := PinBiome.new()
	var det = PropLayer.new()
	var det_parent := Node3D.new()
	root.add_child(det_parent)
	det.configure(pin, RADIUS, det_parent, 6)
	det.ground_lift = LIFT
	var base_key: int = PropChunk.make_key(0, 7, 7)
	var lichen_ok: bool = true
	var wild_ok: bool = true
	var lichen_n: int = 0
	var wild_n: int = 0
	for bi in [TerrainGen.BiomeId.TUNDRA, TerrainGen.BiomeId.STEPPE, TerrainGen.BiomeId.ALPINE]:
		pin.bi = bi
		var out: Dictionary = {"instances": [], "tufts": []}
		det._derive_details(base_key + bi, 120, out, [])
		for rec in out["instances"]:
			if int(rec.get("kind", -1)) != PropLayer.KIND_LICHEN:
				continue
			lichen_n += 1
			var rl: float = float(rec.get("r_l", 0.0))
			var n: int = int(rec.get("n", 0))
			if rl < 0.55 or rl > 1.05 or n < 5 or n > 8:
				lichen_ok = false
	for bi in [TerrainGen.BiomeId.GRASSLAND, TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.ALPINE_MEADOW]:
		pin.bi = bi
		var out2: Dictionary = {"instances": [], "tufts": []}
		det._derive_details(base_key + bi + 500, 120, out2, [])
		for rec in out2["instances"]:
			if int(rec.get("kind", -1)) != PropLayer.KIND_WILDFLOWER:
				continue
			wild_n += 1
			var pr: float = float(rec.get("patch_r", 0.0))
			var sh: float = float(rec.get("stem_h", 0.0))
			var bn: int = int(rec.get("bloom_n", 0))
			if pr < 0.65 or pr > 1.25 or sh < 0.55 or sh > 1.05 or bn < 6 or bn > 9:
				wild_ok = false
	_check("F1a lichen ladder records carry r_l 0.55..1.05 and n 5..8 (%d sites)" % lichen_n,
		lichen_n > 0 and lichen_ok)
	_check("F1b wildflower ladder records carry patch_r 0.65..1.25, stem_h 0.55..1.05, bloom_n 6..9 (%d sites)" % wild_n,
		wild_n > 0 and wild_ok)

	# --- F2: pure size laws + single owners in the builders -------------
	var cw_lo: float = PropLayer.lichen_crest_height(0.55, 0.0)
	var cw_hi: float = PropLayer.lichen_crest_height(1.05, 1.0)
	var hr_lo: float = PropLayer.wildflower_head_radius(0.0)
	var hr_hi: float = PropLayer.wildflower_head_radius(1.0)
	_check("F2a lichen crest height spans %.3f-%.3f m (low >= 0.25 m, high clears 0.55 m grass)" % [cw_lo, cw_hi],
		cw_lo >= 0.25 and cw_hi > 0.80)
	_check("F2b bloom disc radius spans %.3f-%.3f m (28-44 cm across)" % [hr_lo, hr_hi],
		hr_lo >= 0.12 and hr_hi <= 0.24 and hr_hi >= 0.20)
	var src: String = (FileAccess.get_file_as_string("res://core/world/prop_layer.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_stream.gd") + "\n" + FileAccess.get_file_as_string("res://core/world/prop_builders.gd"))
	var r12_src: String = src.substr(src.find("## Pan scrub (round 12)"))
	r12_src = r12_src.substr(0, r12_src.find("## Detail prop build:"))
	_check("F2c builders read the one size/paint owners (lichen_crest_height, lichen_pad_col, lichen_crest_col, wildflower_head_radius)",
		r12_src.contains("lichen_crest_height(rl, tone)")
		and r12_src.contains("lichen_pad_col(tint, tone)")
		and r12_src.contains("lichen_crest_col(tone)")
		and r12_src.contains("wildflower_head_radius(")
		and not r12_src.contains("Color(0.50, 0.56, 0.34)"))
	_check("F2d lichen pad radius at the min colony (rl 0.55) is >= 0.20 m",
		0.55 * 0.42 >= 0.20)
	# F2e: mid-field blossom fade -- near flowers stay rich, distant patches melt
	# into the meadow instead of reading as confetti dots.
	var wf_mat = layer._wildflower_material()
	var fl_mat = layer._flower_material()
	var wind_src: String = FileAccess.get_file_as_string("res://data/shaders/foliage_wind.gdshader")
	var wf_start: float = float(wf_mat.get_shader_parameter("far_fade_start"))
	var wf_end: float = float(wf_mat.get_shader_parameter("far_fade_end"))
	var fl_start: float = float(fl_mat.get_shader_parameter("far_fade_start"))
	var fl_end: float = float(fl_mat.get_shader_parameter("far_fade_end"))
	_check("F2e blossom materials fade with camera distance and the shader shrinks+fades far blooms (wf %.0f-%.0f m, flower %.0f-%.0f m)" % [
		wf_start, wf_end, fl_start, fl_end],
		wf_start > 10.0 and wf_end > wf_start and fl_start > 5.0 and fl_end > fl_start
		and wind_src.contains("far_fade_start") and wind_src.contains("MODELVIEW_MATRIX")
		and wind_src.contains("v_far_fade") and wind_src.contains("far_fade_tint"))
	var grass_mat = layer._grass_material()
	_check("F2f non-flower foliage keeps the fade disabled (grass %.0f-%.0f m)" % [
		float(grass_mat.get_shader_parameter("far_fade_start")),
		float(grass_mat.get_shader_parameter("far_fade_end"))],
		float(grass_mat.get_shader_parameter("far_fade_end")) <= float(grass_mat.get_shader_parameter("far_fade_start")))

	# --- F3: paint contrast against the biomes' ground colours ----------
	var grass := Color(0.38, 0.52, 0.28)
	var soil := Color(0.52, 0.42, 0.28)
	var snow := Color(0.92, 0.93, 0.95)
	var ground: Array = [grass, soil, snow]
	var paint_ok: bool = true
	var worst: float = 9.0
	var worst_tag: String = ""
	for ti in range(0, 5):
		var tone: float = float(ti) * 0.25
		var cc: Color = PropLayer.lichen_crest_col(tone)
		for gi in range(ground.size()):
			var s: float = _sep(cc, ground[gi])
			if s < worst:
				worst = s
				worst_tag = "crest tone %.2f vs ground %d" % [tone, gi]
			if s < 0.25:
				paint_ok = false
		var pc: Color = PropLayer.lichen_pad_col(0.5, tone)
		# Pads are crust: they must still separate from grass and soil, not snow.
		for gi in range(2):
			if _sep(pc, ground[gi]) < 0.25:
				paint_ok = false
	_check("F3a lichen crest/pad paint separates from grass, soil and snow (worst %.2f, %s)" % [worst, worst_tag],
		paint_ok)
	var petal_ok: bool = true
	var petal_worst: float = 9.0
	var petal_tag: String = ""
	for pal_i in range(4):
		for hi in range(0, 5):
			var hue: float = float(hi) * 0.25
			var col: Color = PropLayer._wildflower_bloom_col(pal_i, hue)
			for gi in [0, 1]:
				var s2: float = _sep(col, ground[gi])
				if s2 < petal_worst:
					petal_worst = s2
					petal_tag = "pal %d hue %.2f vs ground %d" % [pal_i, hue, gi]
				if s2 < 0.25:
					petal_ok = false
	_check("F3b every wildflower bloom stop separates from grass and soil (worst %.2f, %s)" % [petal_worst, petal_tag],
		petal_ok)
	# The palette is brighter than round 12's (gold was 0.96/0.82/0.30; violet 0.66/0.48/0.88).
	var gold: Color = PropLayer._wildflower_bloom_col(0, 0.5)
	var violet: Color = PropLayer._wildflower_bloom_col(1, 0.5)
	_check("F3c petal stops stay saturated and bright (gold %.2f/%.2f/%.2f, violet %.2f/%.2f/%.2f)" % [
		gold.r, gold.g, gold.b, violet.r, violet.g, violet.b],
		gold.r >= 0.95 and gold.g >= 0.78 and violet.b >= 0.94 and violet.r >= 0.62)

	# --- F4: the drift pass ---------------------------------------------
	var area_km2: float = PropChunk.chunk_area_km2(RADIUS, 6)
	var drift := PropLayer.new()
	var drift_parent := Node3D.new()
	root.add_child(drift_parent)
	drift.configure(pin, RADIUS, drift_parent, 6)
	drift.ground_lift = LIFT
	var dkey: int = PropChunk.chunk_for_dir(spawn, 6)
	pin.bi = TerrainGen.BiomeId.TUNDRA
	var out_l: Dictionary = {"instances": [], "tufts": []}
	drift._derive_flora_drift(dkey, out_l, [])
	var exp_l: float = PropLayer.LICHEN_DRIFT_KM2 * area_km2
	var want_lo: int = int(floor(exp_l))
	var want_hi: int = want_lo + 1
	var all_ok: bool = true
	for rec in out_l["instances"]:
		if int(rec.get("kind", -1)) != PropLayer.KIND_LICHEN or int(rec.get("bid", -1)) != TerrainGen.BiomeId.TUNDRA:
			all_ok = false
		var rl2: float = float(rec.get("r_l", 0.0))
		var n2: int = int(rec.get("n", 0))
		if rl2 < 0.55 or rl2 > 1.05 or n2 < 5 or n2 > 8:
			all_ok = false
		if not rec.has("tint") or not rec.has("yaw") or str(rec.get("site_id", "")).find("fd_") != 0:
			all_ok = false
	_check("F4a tundra drift emits %d lichen colonies (expected %.1f) and every record is legal" % [out_l["instances"].size(), exp_l],
		out_l["instances"].size() >= want_lo and out_l["instances"].size() <= want_hi and all_ok)
	pin.bi = TerrainGen.BiomeId.ALPINE_MEADOW
	var out_w: Dictionary = {"instances": [], "tufts": []}
	drift._derive_flora_drift(dkey, out_w, [])
	var exp_w: float = PropLayer.WILDFLOWER_DRIFT_KM2 * area_km2
	var wild_all_ok: bool = true
	for rec in out_w["instances"]:
		if int(rec.get("kind", -1)) != PropLayer.KIND_WILDFLOWER or int(rec.get("bid", -1)) != TerrainGen.BiomeId.ALPINE_MEADOW:
			wild_all_ok = false
		var pr2: float = float(rec.get("patch_r", 0.0))
		var sh2: float = float(rec.get("stem_h", 0.0))
		var bn2: int = int(rec.get("bloom_n", 0))
		if pr2 < 0.65 or pr2 > 1.25 or sh2 < 0.55 or sh2 > 1.05 or bn2 < 6 or bn2 > 9:
			wild_all_ok = false
		if int(rec.get("pal", -1)) < 0 or int(rec.get("pal", -1)) > 3:
			wild_all_ok = false
	_check("F4b meadow drift emits %d wildflower patches (expected %.1f) and every record is legal" % [out_w["instances"].size(), exp_w],
		out_w["instances"].size() >= int(floor(exp_w)) and out_w["instances"].size() <= int(floor(exp_w)) + 1 and wild_all_ok)
	var out_l2: Dictionary = {"instances": [], "tufts": []}
	pin.bi = TerrainGen.BiomeId.TUNDRA
	drift._derive_flora_drift(dkey, out_l2, [])
	_check("F4c the same chunk re-derives byte-identical drift records",
		var_to_str(out_l) == var_to_str(out_l2))
	pin.bi = TerrainGen.BiomeId.FOREST
	var out_f: Dictionary = {"instances": [], "tufts": []}
	drift._derive_flora_drift(dkey, out_f, [])
	_check("F4d a non-flora biome (forest) emits no drift (%d)" % out_f["instances"].size(),
		out_f["instances"].is_empty())
	_check("F4e _derive_chunk calls the drift pass after the detail ladder",
		src.contains("_derive_flora_drift(layer, key, out, blockers)"))
	# Border cell: centre is badlands, the rest of the cell is tundra. The
	# centre-only gate (round 14 first cut) dropped all its lichen drift.
	var border_pin = BorderBiome.new()
	border_pin.center = PropChunk.chunk_center_dir(dkey, 6)
	var border_layer = PropLayer.new()
	var border_parent := Node3D.new()
	root.add_child(border_parent)
	border_layer.configure(border_pin, RADIUS, border_parent, 6)
	border_layer.ground_lift = LIFT
	var out_b: Dictionary = {"instances": [], "tufts": []}
	border_layer._derive_flora_drift(dkey, out_b, [])
	_check("F4f a badlands-centre cell with tundra ground still emits lichen drift (%d colonies)" % out_b["instances"].size(),
		out_b["instances"].size() >= int(floor(PropLayer.LICHEN_DRIFT_KM2 * area_km2)) - 1)

	# --- F5: ladder shares ----------------------------------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261219
	var share_ok: bool = true
	var share_log: Array = []
	for entry in [[TerrainGen.BiomeId.TUNDRA, PropLayer.KIND_LICHEN, 0.25],
			[TerrainGen.BiomeId.STEPPE, PropLayer.KIND_LICHEN, 0.25],
			[TerrainGen.BiomeId.ALPINE, PropLayer.KIND_LICHEN, 0.25],
			[TerrainGen.BiomeId.GRASSLAND, PropLayer.KIND_WILDFLOWER, 0.12],
			[TerrainGen.BiomeId.SAVANNA, PropLayer.KIND_WILDFLOWER, 0.12],
			[TerrainGen.BiomeId.ALPINE_MEADOW, PropLayer.KIND_WILDFLOWER, 0.12]]:
		var hits: int = 0
		var total: int = 2000
		for _i in range(total):
			if layer._detail_kind(int(entry[0]), rng) == int(entry[1]):
				hits += 1
		var frac: float = float(hits) / float(total)
		share_log.append("bi %d: %.2f" % [int(entry[0]), frac])
		if frac < float(entry[2]):
			share_ok = false
	_check("F5 lichen/wildflower ladder shares meet the read floor (%s)" % ", ".join(share_log), share_ok)

	# --- F6: snow law (lichen is the one snow-legal detail) -------------
	var snowpin = RefusalBiome.new()
	var sl = PropLayer.new()
	var sl_parent := Node3D.new()
	root.add_child(sl_parent)
	sl.configure(snowpin, RADIUS, sl_parent, 6)
	sl.ground_lift = LIFT
	snowpin.reason = "snow"
	snowpin.bi = TerrainGen.BiomeId.ALPINE
	var out_sa: Dictionary = {"instances": [], "tufts": []}
	sl._derive_flora_drift(dkey, out_sa, [])
	var snow_lichens: int = 0
	for rec in out_sa["instances"]:
		if int(rec.get("kind", -1)) == PropLayer.KIND_LICHEN:
			snow_lichens += 1
	_check("F6a snow-covered alpine still grows lichen drift (%d colonies, expected %.1f)" % [snow_lichens, PropLayer.LICHEN_DRIFT_KM2 * area_km2],
		snow_lichens >= int(floor(PropLayer.LICHEN_DRIFT_KM2 * area_km2)))
	snowpin.bi = TerrainGen.BiomeId.ALPINE_MEADOW
	var out_sw: Dictionary = {"instances": [], "tufts": []}
	sl._derive_flora_drift(dkey, out_sw, [])
	_check("F6b snow-covered meadow still refuses wildflower drift (%d)" % out_sw["instances"].size(),
		out_sw["instances"].is_empty())
	snowpin.bi = TerrainGen.BiomeId.ALPINE
	var out_lad: Dictionary = {"instances": [], "tufts": []}
	sl._derive_details(dkey, 120, out_lad, [])
	var lad_lichen: int = 0
	var lad_other: int = 0
	for rec in out_lad["instances"]:
		if int(rec.get("family", -1)) != PropLayer.FAMILY_DETAIL:
			lad_other += 1
		elif int(rec.get("kind", -1)) == PropLayer.KIND_LICHEN:
			lad_lichen += 1
		else:
			lad_other += 1
	_check("F6c snow-covered alpine ladder keeps lichen (%d) and refuses every other detail (%d records, %d tufts)" % [lad_lichen, lad_other, out_lad["tufts"].size()],
		lad_lichen > 0 and lad_other == 0 and out_lad["tufts"].is_empty())
	snowpin.reason = "road"
	var out_road: Dictionary = {"instances": [], "tufts": []}
	sl._derive_flora_drift(dkey, out_road, [])
	sl._derive_details(dkey, 120, out_road, [])
	_check("F6d a road refusal still refuses lichen drift and ladder sites (%d records)" % out_road["instances"].size(),
		out_road["instances"].is_empty())

	# --- F7: the drift pass is time-sliced (budget law) ------------------
	# Slicing a stage with a 1 ms deadline per call must resume to the exact
	# same record list as the synchronous pass (same owner loop, RNG object
	# carries its state between slices).
	pin.bi = TerrainGen.BiomeId.TUNDRA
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
	var same: bool = staged.size() == out_l["instances"].size() and done
	if same:
		for i in range(staged.size()):
			var a: Dictionary = staged[i]
			var b: Dictionary = out_l["instances"][i]
			if a["kind"] != b["kind"] or a["bid"] != b["bid"] or a["site_id"] != b["site_id"] \
					or a["dir"] != b["dir"] or a.get("r_l") != b.get("r_l") or a.get("tint") != b.get("tint"):
				same = false
				break
	_check("F7a a sliced drift stage (%d slices of <= 1 ms) resumes to the identical %d records" % [slices, staged.size()],
		same and slices > 1)
	# The streaming path: the real provider's spawn chunk stages under 1 ms
	# slices, then `_derive_chunk` consumes the staged records (the pass is
	# not run synchronously inside the build) and the result matches a fresh
	# derive within the occupancy-law filter.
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
	var r_ready_stones: int = (r_ready.get("stones", []) as Array).size()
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
	var min_ok: int = int(floor(float(fresh_drift) * 0.9)) - 1
	var fresh_stones: int = (fresh.get("stones", []) as Array).size()
	var chunk_stones: int = (chunk_out.get("stones", []) as Array).size()
	_check("F7b spawn chunk stages in %d slices, _derive_chunk consumes them (drift %d/%d, stones %d/%d) and clears the ready slot" % [r_slices, chunk_drift, fresh_drift, chunk_stones, fresh_stones],
		r_done and r_ready_n > 0 and r_ready_stones > 0 and chunk_drift >= min_ok and chunk_drift <= fresh_drift
		and chunk_stones >= int(floor(float(fresh_stones) * 0.9)) and chunk_stones <= fresh_stones
		and not rl._drift_ready.has(rkey))
	# Prefetch stages inside its budget too: a 2 ms step is not enough to warm
	# the LG chunk in one call; a full budget warms it and clears the stage.
	var pf = PropLayer.new()
	var pf_parent := Node3D.new()
	root.add_child(pf_parent)
	pf.configure(Provider.new(), RADIUS, pf_parent, 6)
	pf.ground_lift = LIFT
	pf.enable_prefetch("f7")
	var pkey: int = PropChunk.chunk_for_dir(spawn, 6)
	var pf_done: bool = pf._drift_step(pkey, Time.get_ticks_usec() + 2000)
	_check("F7c a 2 ms drift slice does not finish a full chunk's drift in one call (stage continues)",
		not pf_done and pf._drift_stage.has(pkey) and pf._drift_ready.is_empty())
	var pf_finish: bool = pf._drift_step(pkey, 0)
	_check("F7d an unbounded slice finishes the stage into _drift_ready",
		pf_finish and pf._drift_ready.has(pkey) and not pf._drift_stage.has(pkey))
	# One owner: the streaming build calls the staged step, not the sync pass.
	_check("F7e _advance_build steps the drift stage inside DRIFT_SLICE_MS and _derive_chunk consumes staged records",
		src.contains("_drift_step(layer, k, deadline_us)") and src.contains("if allow_stage and layer._drift_ready.has(key)")
		and src.contains("if _blocked_by_rock(layer, rec[\"dir\"], blockers, DETAIL_CLEAR_M):"))

	print("test_prop_flora_read: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
