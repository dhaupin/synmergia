## Probe: THE SIX-LAYER BIOME SKIN AND TINT (labs/prd-terrain-aaa.md 3.1,
## 3.3). Pins the terrain AAA pass's splat-law additions:
##   - "splat2" Vector2(litter, scree) and "tint" Color(rgb around 1.0, a =
##     wetness) exist on every splat_skin / splat_skin_from answer;
##   - the six weights stay bounded in [0, 1] and the six sum never passes 1;
##   - the spawn apron and the ocean bed keep their pinned numbers;
##   - forest / taiga carry litter; desert / shore / grassland do not;
##     alpine / badlands carry scree; the tint separates biomes by hue
##     (forest green, desert warm) and wetness rises with moisture and rivers;
##   - the law is deterministic and TerrainProvider.surface_sample forwards
##     every key.
## Run: godot --headless --path . --script res://tests/probe_biome_skin.gd
extends SceneTree

const Gen = preload("res://scenes/worlds/terrain_gen.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")

var _ok := true
var _checks := 0


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_ok = false
		print("  FAIL " + label)


func _fib(i: int, n: int) -> Vector3:
	var golden: float = 2.399963229728653
	var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(n)
	var r: float = sqrt(maxf(1.0 - y * y, 0.0))
	var th: float = golden * float(i)
	return Vector3(cos(th) * r, y, sin(th) * r).normalized()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	# --- 1. keys, bounds, determinism over a sphere sweep ------------------
	var n_sweep: int = 1800
	var shape_bad: int = 0
	var bound_bad: int = 0
	var sum_bad: int = 0
	var tint_bad: int = 0
	var wet_bad: int = 0
	var first_bad: String = ""
	var by_biome: Dictionary = {}
	var dry_wet: Array = [0.0, 0, 0.0, 0]  # wet_sum, wet_n, dry_sum, dry_n
	for i in range(n_sweep):
		var d: Vector3 = _fib(i, n_sweep)
		var gs = Gen.ground_sample(d, seed_b)
		var sk: Dictionary = Gen.splat_skin_from(gs, seed_b, gs.height, 0.2)
		if not (sk.has("splat") and sk.has("aux") and sk.has("splat2") and sk.has("tint")):
			shape_bad += 1
			if first_bad == "":
				first_bad = "missing key at %s" % str(d)
			continue
		if not (sk["splat"] is Color and sk["aux"] is Vector2 and sk["splat2"] is Vector2 and sk["tint"] is Color):
			shape_bad += 1
		var sp: Color = sk["splat"]
		var sp2: Vector2 = sk["splat2"]
		var tn: Color = sk["tint"]
		var vals: Array = [sp.r, sp.g, sp.b, sp.a, sp2.x, sp2.y]
		for v in vals:
			if v < -0.00001 or v > 1.00001:
				bound_bad += 1
				if first_bad == "":
					first_bad = "weight out of [0,1]: %s at %s" % [str(vals), str(d)]
		var six: float = sp.r + sp.g + sp.b + sp.a + sp2.x + sp2.y
		if six > 1.001:
			sum_bad += 1
		if sp2.x < 0.0 or sp2.x > Gen.LAYER_EXTRA_MAX + 0.0001 or sp2.y < 0.0 or sp2.y > Gen.LAYER_EXTRA_MAX + 0.0001:
			bound_bad += 1
		for ch in [tn.r, tn.g, tn.b]:
			if ch < Gen.TINT_MIN - 0.0001 or ch > Gen.TINT_MAX + 0.0001:
				tint_bad += 1
		if tn.a < 0.0 or tn.a > 1.0:
			wet_bad += 1
		# Keep one representative per land biome (highest pure hit).
		var bid: int = gs.biome_id
		if not by_biome.has(bid):
			by_biome[bid] = {"dir": d, "height": gs.height, "splat": sp, "splat2": sp2, "tint": tn}
		# Wetness law: land directions split by moisture.
		if gs.height > gs.sea + 1.0:
			if gs.moisture > 0.65 and gs.river_channel < 0.05:
				dry_wet[0] += tn.a
				dry_wet[1] += 1
			elif gs.moisture < 0.35 and gs.river_channel < 0.05:
				dry_wet[2] += tn.a
				dry_wet[3] += 1
	# DESERT is feature-borne (the Sun Pans atoll; the seed rolls no desert
	# bands), so take its representative from the authored feature itself.
	if not by_biome.has(Gen.BiomeId.DESERT):
		var dpan: Vector3 = Gen.sun_pans_dir()
		var gpan = Gen.ground_sample(dpan, seed_b)
		var span: Dictionary = Gen.splat_skin_from(gpan, seed_b, gpan.height, 0.2)
		by_biome[gpan.biome_id] = {"dir": dpan, "height": gpan.height, "splat": span["splat"],
			"splat2": span["splat2"], "tint": span["tint"]}
	print("  biomes seen in sweep: %d" % by_biome.size())
	_check("splat keys: splat, aux, splat2, tint exist with the right types (bad=%d%s)" % [
		shape_bad, "" if first_bad == "" else " " + first_bad], shape_bad == 0)
	_check("six weights bounded in [0,1], extra layers under the cap (bad=%d)" % bound_bad, bound_bad == 0)
	_check("six weights sum to <= 1.0 at every sampled direction (over=%d)" % sum_bad, sum_bad == 0)
	_check("tint rgb inside the clamp band [%.2f, %.2f] (bad=%d)" % [Gen.TINT_MIN, Gen.TINT_MAX, tint_bad], tint_bad == 0)
	_check("tint alpha (wetness) inside [0, 1] (bad=%d)" % wet_bad, wet_bad == 0)

	# --- 2. spawn apron and ocean bed keep their pinned numbers ------------
	var spawn: Vector3 = Gen.SPAWN_CENTER.normalized()
	var sd: Dictionary = Gen.splat_skin(spawn, seed_b, 10.0, 0.0)
	var s1: Color = sd["splat"]
	var s2: Vector2 = sd["splat2"]
	_check("spawn apron: grass-dominant (r=%.3f)" % s1.r, s1.r > 0.6)
	_check("spawn apron: snow-free and full bright", sd["aux"].x < 0.01 and sd["aux"].y > 0.99)
	_check("spawn apron: no litter or scree share (litter=%.3f scree=%.3f)" % [s2.x, s2.y], s2.x < 0.01 and s2.y < 0.01)
	var steep_d: Dictionary = Gen.splat_skin(spawn, seed_b, 10.0, 0.9)
	_check("spawn steep face still reads rock (b=%.3f)" % steep_d["splat"].b, steep_d["splat"].b > 0.6)
	var sea_d: Dictionary = Gen.splat_skin((-spawn).normalized(), seed_b, -40.0, 0.0)
	_check("ocean bed reads sand and dims", sea_d["splat"].a > 0.99 and sea_d["aux"].y < 0.6)
	_check("ocean bed carries no litter or scree", sea_d["splat2"].x < 0.01 and sea_d["splat2"].y < 0.01)
	_check("spawn splat_skin is deterministic",
		sd == Gen.splat_skin(spawn, seed_b, 10.0, 0.0))
	var sd2: Dictionary = Gen.splat_skin_from(Gen.ground_sample(spawn, seed_b), seed_b, 10.0, 0.0)
	_check("splat_skin == splat_skin_from (new keys included)", sd == sd2)

	# --- 3. biome shares: litter, scree, tint ------------------------------
	var forest: Dictionary = by_biome.get(Gen.BiomeId.FOREST, {})
	var taiga: Dictionary = by_biome.get(Gen.BiomeId.TAIGA, {})
	var alpine: Dictionary = by_biome.get(Gen.BiomeId.ALPINE, {})
	var badlands: Dictionary = by_biome.get(Gen.BiomeId.BADLANDS, {})
	var desert: Dictionary = by_biome.get(Gen.BiomeId.DESERT, {})
	var shore: Dictionary = by_biome.get(Gen.BiomeId.SHORE, {})
	var grass: Dictionary = by_biome.get(Gen.BiomeId.GRASSLAND, {})
	var savanna: Dictionary = by_biome.get(Gen.BiomeId.SAVANNA, {})
	_check("sweep reached forest, taiga, alpine, badlands, desert, shore, grassland",
		not forest.is_empty() and not taiga.is_empty() and not alpine.is_empty() \
		and not badlands.is_empty() and not desert.is_empty() and not shore.is_empty() \
		and not grass.is_empty())
	if not forest.is_empty():
		var l: float = forest["splat2"].x
		_check("forest floor carries litter (litter=%.3f)" % l, l > 0.2)
	if not taiga.is_empty():
		var l: float = taiga["splat2"].x
		_check("taiga floor carries litter (litter=%.3f)" % l, l > 0.2)
	if not alpine.is_empty():
		var sc: float = alpine["splat2"].y
		_check("alpine carries scree (scree=%.3f)" % sc, sc > 0.2)
	if not badlands.is_empty():
		var sc: float = badlands["splat2"].y
		_check("badlands carries scree (scree=%.3f)" % sc, sc > 0.1)
	if not desert.is_empty():
		var d2: Vector2 = desert["splat2"]
		_check("desert carries no litter and little scree (litter=%.3f scree=%.3f)" % [d2.x, d2.y], d2.x < 0.02 and d2.y < 0.05)
	if not shore.is_empty():
		var d2: Vector2 = shore["splat2"]
		_check("shore carries no litter and no scree (litter=%.3f scree=%.3f)" % [d2.x, d2.y], d2.x < 0.02 and d2.y < 0.05)
	if not grass.is_empty():
		var d2: Vector2 = grass["splat2"]
		_check("grassland carries no litter and no scree (litter=%.3f scree=%.3f)" % [d2.x, d2.y], d2.x < 0.02 and d2.y < 0.02)
	if not savanna.is_empty():
		var d2: Vector2 = savanna["splat2"]
		_check("savanna carries no litter (litter=%.3f)" % d2.x, d2.x < 0.02)
	if not forest.is_empty() and not desert.is_empty() and not grass.is_empty():
		var tf: Color = forest["tint"]
		var td: Color = desert["tint"]
		var tg: Color = grass["tint"]
		_check("forest tint reads green (g=%.2f > r=%.2f)" % [tf.g, tf.r], tf.g > tf.r + 0.15)
		_check("desert tint reads warm (r=%.2f > b=%.2f)" % [td.r, td.b], td.r > td.b + 0.15)
		_check("forest and desert tints separate by > 0.25 in red (%.2f vs %.2f)" % [tf.r, td.r], td.r - tf.r > 0.25)
		_check("grassland tint differs from forest tint (%.2f vs %.2f in red)" % [tg.r, tf.r], absf(tg.r - tf.r) > 0.05)

	# --- 4. wetness law: wet land > dry land, rivers wetter ----------------
	if dry_wet[1] > 0 and dry_wet[3] > 0:
		var wet_mean: float = dry_wet[0] / float(dry_wet[1])
		var dry_mean: float = dry_wet[2] / float(dry_wet[3])
		_check("wet land has higher wetness than dry land (%.3f vs %.3f over %d/%d dirs)" % [
			wet_mean, dry_mean, dry_wet[1], dry_wet[3]], wet_mean > dry_mean + 0.12)
	else:
		_check("sweep found both wet and dry land directions", false)
	var river_a: Array = [0.0, 0]
	var river_d: Array = [0.0, 0]
	# River directions come from the river specs' own paths (rivers are a
	# narrow band; a coarse sweep barely hits them).
	for spec in Gen.river_specs_cached(seed_b):
		for k in range(1, spec.path.size()):
			var d: Vector3 = (spec.path[k] as Vector3).normalized()
			var gs = Gen.ground_sample(d, seed_b)
			if gs.height < gs.sea + 1.0:
				continue
			if gs.river_channel > 0.35:
				var sk: Dictionary = Gen.splat_skin_from(gs, seed_b, gs.height, 0.2)
				river_a[0] += sk["tint"].a
				river_a[1] += 1
	for i in range(600):
		var d: Vector3 = _fib(i, 600)
		var gs = Gen.ground_sample(d, seed_b)
		if gs.height < gs.sea + 2.0 or gs.moisture > 0.4 or gs.river_channel > 0.05:
			continue
		var sk: Dictionary = Gen.splat_skin_from(gs, seed_b, gs.height, 0.2)
		river_d[0] += sk["tint"].a
		river_d[1] += 1
	if river_a[1] > 0 and river_d[1] > 0:
		_check("river directions carry higher wetness than dry ground (%.3f vs %.3f)" % [
			river_a[0] / float(river_a[1]), river_d[0] / float(river_d[1])],
			river_a[0] / float(river_a[1]) > river_d[0] / float(river_d[1]) + 0.08)
	else:
		_check("river wetness check had both river and dry directions (river=%d dry=%d)" % [river_a[1], river_d[1]], false)

	# --- 5. provider forwarding --------------------------------------------
	var prov = TerrainProvider.new()
	var fwd_bad: int = 0
	var fwd_checked: int = 0
	for d in [spawn, _fib(3, 600), _fib(40, 600), _fib(111, 600), _fib(300, 600)]:
		var ss: Dictionary = prov.surface_sample(d)
		var gs2 = Gen.ground_sample(d, seed_b)
		var ref: Dictionary = Gen.splat_skin_from(gs2, seed_b, gs2.height, 0.2)
		fwd_checked += 1
		if ss.get("splat") != ref["splat"] or ss.get("splat2") != ref["splat2"] \
				or ss.get("tint") != ref["tint"] or ss.get("aux") != ref["aux"]:
			fwd_bad += 1
	_check("TerrainProvider.surface_sample forwards splat/splat2/aux/tint (%d dirs, bad=%d)" % [fwd_checked, fwd_bad], fwd_bad == 0)
	var ss_spawn: Dictionary = prov.surface_sample(spawn)
	_check("provider sample exposes splat2 and tint keys",
		ss_spawn.has("splat2") and ss_spawn["splat2"] is Vector2 and ss_spawn.has("tint") and ss_spawn["tint"] is Color)

	# --- 6. altitude rock exposure and macro ground patches ----------------
	var sea_l: float = Gen.sea_level(seed_b)
	var alt_n: int = 0
	var low_rock: float = 0.0
	var high_rock: float = 0.0
	var tint_r_min: float = 99.0
	var tint_r_max: float = -99.0
	var turf_n: int = 0
	var low_turf_scree: float = 0.0
	var high_turf_scree: float = 0.0
	for i in range(600):
		var d: Vector3 = _fib(i, 1200)
		if d.angle_to(Gen.SPAWN_CENTER) <= Gen.SPAWN_APRON_OUTER_ANG:
			continue
		var gs = Gen.ground_sample(d, seed_b)
		if gs.height <= gs.sea + 5.0:
			continue
		var lo: Dictionary = Gen.splat_skin_from(gs, seed_b, gs.sea + 10.0, 0.0)
		var hi: Dictionary = Gen.splat_skin_from(gs, seed_b, gs.sea + Gen.ROCKLINE_H_FULL, 0.0)
		if hi["splat"].r + hi["splat"].g + hi["splat"].b + hi["splat"].a > 1.001:
			continue
		alt_n += 1
		low_rock += lo["splat"].b
		high_rock += hi["splat"].b
		if lo["splat2"].y < 0.05:
			turf_n += 1
			low_turf_scree += lo["splat2"].y
			high_turf_scree += hi["splat2"].y
		var tn: Color = Gen.splat_skin_from(gs, seed_b, gs.height, 0.2)["tint"]
		tint_r_min = minf(tint_r_min, tn.r)
		tint_r_max = maxf(tint_r_max, tn.r)
	_check("altitude rock sweep hit land directions (n=%d)" % alt_n, alt_n >= 20)
	if alt_n > 0:
		var nf: float = float(alt_n)
		_check("high altitude exposes more rock (%.3f -> %.3f)" % [low_rock / nf, high_rock / nf],
			high_rock / nf > low_rock / nf + 0.05)
	if turf_n > 0:
		var nt: float = float(turf_n)
		_check("high altitude carries more scree on turf (%.3f -> %.3f, n=%d)" % [
			low_turf_scree / nt, high_turf_scree / nt, turf_n],
			high_turf_scree / nt > low_turf_scree / nt + 0.05)
	_check("land tint varies across directions (red spread=%.3f)" % (tint_r_max - tint_r_min),
		tint_r_max - tint_r_min > 0.03)
	var apron_hi: Dictionary = Gen.splat_skin(spawn, seed_b, sea_l + Gen.ROCKLINE_H_FULL, 0.0)
	_check("spawn apron stays dry-green at altitude (grass=%.3f rock=%.3f scree=%.3f)" % [
		apron_hi["splat"].r, apron_hi["splat"].b, apron_hi["splat2"].y],
		apron_hi["splat"].r > 0.6 and apron_hi["splat"].b < 0.05
		and apron_hi["splat2"].x < 0.01 and apron_hi["splat2"].y < 0.01)
	var sea_hi: Dictionary = Gen.splat_skin((-spawn).normalized(), seed_b, sea_l + Gen.ROCKLINE_H_FULL, 0.0)
	_check("ocean bed carries no rock exposure or scree at altitude (rock=%.3f scree=%.3f)" % [
		sea_hi["splat"].b, sea_hi["splat2"].y],
		sea_hi["splat"].b < 0.01 and sea_hi["splat2"].y < 0.01)
	var base_gs = Gen.ground_sample(spawn, seed_b)
	var gsp1 = Gen.GroundSample.new()
	var gsp2 = Gen.GroundSample.new()
	for g in [gsp1, gsp2]:
		g.dir = base_gs.dir
		g.sea = base_gs.sea
		g.height = base_gs.height
		g.water_surface = base_gs.water_surface
		g.moisture = base_gs.moisture
		g.river_channel = base_gs.river_channel
		g.biome_weights = base_gs.biome_weights.duplicate()
	gsp1.crag = Vector4(0.5, 0.5, 0.05, 0.5)
	gsp2.crag = Vector4(0.5, 0.5, 0.95, 0.5)
	var tp1: Color = Gen.biome_tint_from(gsp1, 10.0, 0.0, 0.0, 0.0)
	var tp2: Color = Gen.biome_tint_from(gsp2, 10.0, 0.0, 0.0, 0.0)
	_check("macro ground patches warm/cool the tint (r %.3f -> %.3f, b %.3f -> %.3f)" % [
		tp1.r, tp2.r, tp1.b, tp2.b],
		absf(tp2.r - tp1.r) > 0.06 and absf(tp2.b - tp1.b) > 0.04
		and tp1.r >= Gen.TINT_MIN and tp1.r <= Gen.TINT_MAX
		and tp2.r >= Gen.TINT_MIN and tp2.r <= Gen.TINT_MAX)

	print("probe_biome_skin: %d checks, %s" % [_checks, "ALL PASS" if _ok else "FAILED"])
	quit(0 if _ok else 1)
