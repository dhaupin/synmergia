## test_swamp_biome - round 15: SWAMP's reachable body (the lowland marsh law).
##
## SWAMP used to be a dead band (0/24000): the basin-ring wetness needed a
## gated water table under a bank, and the hydrology never puts one under
## dry ground. climate_swamp_wetness now also stands on its own lowland
## law: wet lowland (moisture > SWAMP_T), LOW (a few metres above the sea),
## GENTLE (a slope fade read from the same ground law the walk uses) and
## PATCHY (an independent-seed "marsh" covey noise). The homeland plains
## belt is exempt so the spawn stays dry.
##
## This receipt pins the shape of that body:
##   1. SWAMP resolves on the shipped seed (>= MIN_SWAMP_HITS on 12000);
##   2. purity: biome, wetness, hollow and slope answer the same twice;
##   3. every SWAMP hit is low + warm + wet (above the shore ring, inside
##      the marsh height band, moisture > SWAMP_T, temperature >= ALPINE_T);
##   4. the spawn plaza, apron and whole homeland belt never resolve SWAMP;
##   5. edges: a SWAMP sample only borders marsh/shore/green/water bands --
##      never ocean shelf/deep, alpine, tundra, desert or badlands -- and
##      the marsh stands in coherent districts (no salt-and-pepper);
##   6. the world_content_main SWAMP row resolves with non-zero densities.
##
## Run: godot --headless --path . --script res://tests/test_swamp_biome.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const SAMPLES := 12000
const MIN_SWAMP_HITS := 8

const NAMES := {
	TerrainGen.BiomeId.OCEAN_DEEP: "OCEAN_DEEP",
	TerrainGen.BiomeId.OCEAN_SHELF: "OCEAN_SHELF",
	TerrainGen.BiomeId.SHORE: "SHORE",
	TerrainGen.BiomeId.ALPINE: "ALPINE",
	TerrainGen.BiomeId.TUNDRA: "TUNDRA",
	TerrainGen.BiomeId.DESERT: "DESERT",
	TerrainGen.BiomeId.SWAMP: "SWAMP",
	TerrainGen.BiomeId.TAIGA: "TAIGA",
	TerrainGen.BiomeId.FOREST: "FOREST",
	TerrainGen.BiomeId.GRASSLAND: "GRASSLAND",
	TerrainGen.BiomeId.ALPINE_MEADOW: "ALPINE_MEADOW",
	TerrainGen.BiomeId.LAKE: "LAKE",
	TerrainGen.BiomeId.RIVER: "RIVER",
	TerrainGen.BiomeId.JUNGLE: "JUNGLE",
	TerrainGen.BiomeId.SAVANNA: "SAVANNA",
	TerrainGen.BiomeId.STEPPE: "STEPPE",
	TerrainGen.BiomeId.BADLANDS: "BADLANDS",
}

## The bands a SWAMP sample may border at one small step: marsh, the shore
## ring, the green ladder and standing water. Never open ocean, alpine
## stone, tundra, desert or broken dry country.
const SWAMP_BORDER_OK := [
	TerrainGen.BiomeId.SWAMP,
	TerrainGen.BiomeId.SHORE,
	TerrainGen.BiomeId.JUNGLE,
	TerrainGen.BiomeId.FOREST,
	TerrainGen.BiomeId.GRASSLAND,
	TerrainGen.BiomeId.TAIGA,
	TerrainGen.BiomeId.LAKE,
	TerrainGen.BiomeId.RIVER,
]

var _ok: bool = true
var _checks: int = 0


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_ok = false
		print("  FAIL " + label)
		push_error("FAIL: " + label)


func _init() -> void:
	call_deferred("_run")


func _tangent_frame(d: Vector3) -> Array:
	var east: Vector3 = Vector3(0.0, 1.0, 0.0).cross(d)
	if east.length() < 0.01:
		east = Vector3(1.0, 0.0, 0.0)
	east = east.normalized()
	var north: Vector3 = d.cross(east).normalized()
	return [east, north, -east, -north]


func _run() -> void:
	await process_frame
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var sea: float = TerrainGen.sea_level(seed_b)
	var golden: float = 2.399963229728653

	# --- 1. the band resolves on the shipped seed -------------------------
	var swamps: Array = []
	for i in range(SAMPLES):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(SAMPLES)
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = golden * float(i)
		var d := Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
		if TerrainGen.climate_biome_id(d, seed_b) == TerrainGen.BiomeId.SWAMP:
			swamps.append(d)
	_check("sweep: SWAMP resolves on the shipped seed (>= %d of %d, got %d)" % [
		MIN_SWAMP_HITS, SAMPLES, swamps.size()], swamps.size() >= MIN_SWAMP_HITS)
	if swamps.is_empty():
		_finish()
		return

	# --- 2. purity --------------------------------------------------------
	var d0: Vector3 = swamps[0]
	var h0: float = TerrainGen.terrain_height(d0, seed_b)
	var t0: float = TerrainGen.climate_temperature(d0, seed_b)
	var m0: float = TerrainGen.climate_moisture(d0, seed_b)
	var surf0: float = TerrainGen.hydro_water_surface(d0, seed_b)
	var wet_a: float = TerrainGen.climate_swamp_wetness(d0, seed_b, h0, surf0)
	var wet_b: float = TerrainGen.climate_swamp_wetness(d0, seed_b, h0, surf0)
	var hol_a: float = TerrainGen.marsh_hollow(d0, seed_b)
	var hol_b: float = TerrainGen.marsh_hollow(d0, seed_b)
	var slp_a: float = TerrainGen.marsh_slope(d0, seed_b, h0)
	var slp_b: float = TerrainGen.marsh_slope(d0, seed_b, h0)
	_check("purity: biome identical twice", TerrainGen.climate_biome_id(d0, seed_b) == TerrainGen.BiomeId.SWAMP)
	_check("purity: wetness identical twice", wet_a == wet_b)
	_check("purity: hollow identical twice", hol_a == hol_b)
	_check("purity: slope identical twice", slp_a == slp_b)

	# --- 3. the marsh body: low + warm + wet + gentle ---------------------
	var rel0: float = h0 - sea
	print("  swamp sample %s: rel=%.2f m t=%.3f m=%.3f slope=%.4f hollow=%.3f wetness=%.3f" % [
		str(d0), rel0, t0, m0, slp_a, hol_a, wet_a])
	_check("law: the sample is low (1.0 < rel %.2f < %.1f m)" % [rel0, TerrainGen.MARSH_LOW_FADE_M],
		rel0 > 1.0 and rel0 < TerrainGen.MARSH_LOW_FADE_M)
	_check("law: the sample is warm (t %.3f >= ALPINE_T %.2f)" % [t0, TerrainGen.ALPINE_T],
		t0 >= TerrainGen.ALPINE_T)
	_check("law: the sample is wet (m %.3f > SWAMP_T %.2f)" % [m0, TerrainGen.SWAMP_T],
		m0 > TerrainGen.SWAMP_T)
	_check("law: the sample is gentle (slope %.4f < %.2f)" % [slp_a, TerrainGen.MARSH_SLOPE_FADE],
		slp_a < TerrainGen.MARSH_SLOPE_FADE)
	_check("law: the wetness law clears the biome gate (%.3f > 0.5)" % wet_a, wet_a > 0.5)

	var bad_body: Array = []
	for d in swamps:
		var h: float = TerrainGen.terrain_height(d, seed_b)
		var t: float = TerrainGen.climate_temperature(d, seed_b)
		var m: float = TerrainGen.climate_moisture(d, seed_b)
		if h - sea <= 1.0 or h - sea >= TerrainGen.MARSH_LOW_FADE_M \
				or m <= TerrainGen.SWAMP_T or t < TerrainGen.ALPINE_T:
			bad_body.append("%s rel=%.1f t=%.2f m=%.2f" % [str(d), h - sea, t, m])
	_check("law: every SWAMP hit is low + warm + wet, never shore/ocean/alpine (%d bad%s)" % [
		bad_body.size(), "" if bad_body.is_empty() else " e.g. " + bad_body[0]], bad_body.is_empty())

	# --- 4. the spawn stays dry -------------------------------------------
	var spawn_bad: int = 0
	var spawn_checks: int = 0
	if TerrainGen.climate_biome_id(TerrainGen.SPAWN_CENTER, seed_b) == TerrainGen.BiomeId.SWAMP:
		spawn_bad += 1
	for b in range(8):
		var bearing: float = TAU * float(b) / 8.0
		var east_s: Vector3 = Vector3(0.0, 1.0, 0.0).cross(TerrainGen.SPAWN_CENTER).normalized()
		var north_s: Vector3 = TerrainGen.SPAWN_CENTER.cross(east_s).normalized()
		for k in range(1, 25):
			var ang: float = TerrainGen.HOMELAND_PLAINS_ANG * float(k) / 24.0
			var ds: Vector3 = (TerrainGen.SPAWN_CENTER \
				+ (east_s * cos(bearing) + north_s * sin(bearing)) * tan(ang)).normalized()
			spawn_checks += 1
			if TerrainGen.climate_biome_id(ds, seed_b) == TerrainGen.BiomeId.SWAMP:
				spawn_bad += 1
	_check("spawn: plaza, apron and homeland belt never resolve SWAMP (%d/%d bad)" % [
		spawn_bad, spawn_checks], spawn_bad == 0)

	# --- 5. edges + districts ---------------------------------------------
	var bad_edge: Array = []
	var bad_edges: int = 0
	var best_cluster: int = 0
	for d in swamps:
		for dd in _tangent_frame(d):
			for k in range(1, 4):
				var dn: Vector3 = (d + dd * (0.002 * float(k))).normalized()
				var bid: int = TerrainGen.climate_biome_id(dn, seed_b)
				if not SWAMP_BORDER_OK.has(bid):
					bad_edges += 1
					if bad_edge.size() < 4:
						bad_edge.append("%s -> %s" % [str(d), NAMES.get(bid, str(bid))])
		var near: int = 0
		for other in swamps:
			if d.angle_to(other) < 0.10:
				near += 1
		if near > best_cluster:
			best_cluster = near
	_check("edges: SWAMP only borders marsh/shore/green/water bands (%d bad%s)" % [
		bad_edges, "" if bad_edge.is_empty() else " e.g. " + ", ".join(bad_edge)], bad_edges == 0)
	_check("districts: the marsh stands in coherent coveys (largest cluster %d hits within 0.10 rad)" % best_cluster,
		best_cluster >= 4)

	# --- 6. the world content row -----------------------------------------
	var ds: Node = root.get_node_or_null("DataService")
	_check("DataService autoload present", ds != null)
	if ds != null:
		ds.load_all_data()
		var record = ds.get_world_content("main")
		_check("world_content 'main' resolves", record != null)
		if record != null:
			var row: Dictionary = record.biome_row(TerrainGen.BiomeId.SWAMP)
			var refusal: String = record.biome_refusal(TerrainGen.BiomeId.SWAMP)
			_check("world_content SWAMP row exists (refusal '%s')" % refusal, not row.is_empty())
			if not row.is_empty():
				_check("world_content SWAMP row is named 'swamp' (%s)" % str(row.get("name", "")),
					str(row.get("name", "")) == "swamp")
				_check("world_content SWAMP row carries non-zero densities (grass %.0f, tree %.0f, detail %.0f, stone %.0f)" % [
					float(row.get("grass_km2", 0.0)), float(row.get("tree_km2", 0.0)),
					float(row.get("detail_km2", 0.0)), float(row.get("stone_km2", 0.0))],
					float(row.get("grass_km2", 0.0)) > 0.0 and float(row.get("tree_km2", 0.0)) > 0.0 \
					and float(row.get("detail_km2", 0.0)) > 0.0 and float(row.get("stone_km2", 0.0)) > 0.0)
				_check("world_content SWAMP ground_color is a Color", row.get("ground_color", null) is Color)

	# --- 7. Drowned Causeway marsh basin (round 31) ----------------------
	var site: Vector3 = TerrainGen.SWAMP_SITE_DIR
	var frame_b: Basis = TerrainGen.swamp_site_basis()
	var pond_dir: Vector3 = (site + frame_b.x * (12.0 / 20000.0)).normalized()
	var ws_site: float = TerrainGen.hydro_water_surface(site, seed_b)
	var h_site: float = TerrainGen.terrain_height(site, seed_b)
	var h_pond: float = TerrainGen.terrain_height(pond_dir, seed_b)
	var ws_pond: float = TerrainGen.hydro_water_surface(pond_dir, seed_b)
	var mud_site: float = TerrainGen.swamp_site_mud_weight(site, seed_b, h_site)
	var sk: Dictionary = TerrainGen.splat_skin(site, seed_b, h_site, 0.0)
	_check("marsh: the Causeway seat stays SWAMP on a dry pad above its own water (h %.2f, ws %.2f)" % [h_site, ws_site],
		TerrainGen.climate_biome_id(site, seed_b) == TerrainGen.BiomeId.SWAMP
		and ws_site > -1.0e8 and h_site > ws_site + 0.15)
	_check("marsh: standing water fills the basin around the structure (pond h %.2f, ws %.2f)" % [h_pond, ws_pond],
		ws_pond > -1.0e8 and ws_pond > h_pond + 0.25)
	_check("marsh: the basin paints mud + high wetness (mud %.2f, wet %.2f)" % [mud_site, (sk["tint"] as Color).a],
		mud_site > 0.6 and float((sk["splat"] as Color).g) > float((sk["splat"] as Color).r)
		and (sk["tint"] as Color).a > 0.75)

	_finish()


func _finish() -> void:
	if _ok:
		print("swamp biome: %d checks, ALL PASS" % _checks)
	quit(0 if _ok else 1)
