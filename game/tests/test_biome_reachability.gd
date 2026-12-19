## Biome reachability gate (the terrain arc's dead-band class).
##
## A climate band is content: a palette, a tree density, a detail density,
## and a step in every consumer's match. A band the law can never return is
## silently dead -- it still costs a branch, a palette entry and a density
## row, and it makes the biome map lie. Three were dead on the shipped seed
## before this gate existed: OCEAN_SHELF (its 4.5 m line sat 0.4 mm below
## the shallowest ocean sample), TAIGA (its `else` needed t <= ALPINE_T,
## but the freeze ladder had already returned every t < ALPINE_T) and SWAMP
## (the hydrology never put a table under dry ground).
##
## Round 15 gave SWAMP its reachable body: the lowland marsh law in
## climate_swamp_wetness (low + wet + gentle seeded coveys, its own
## "marsh" salt, homeland belt exempt). SWAMP left the allowlist and is
## required like any other band; test_swamp_biome pins its shape.
##
## This test resolves every BiomeId over a Fibonacci sweep and:
##   1. requires each band to appear MIN_HITS times, except the
##      feature-borne ones (below);
##   2. checks DESERT on its authored feature (the Sun Pans atoll) -- the
##      seed rolls no desert bands (labs/prd-terrain.md);
##   3. checks any band still on the allowlist is STILL dead (the canary:
##      the list is empty today -- a new dead band must be named here with
##      its measured blocker, and a band that revives must leave the list);
##   4. checks the weights law sums to 1.0 +- 0.03 (its own contract).
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const SAMPLES := 12000
const MIN_HITS := 3
## Known dead, with the reason. Keep this list EMPTY unless a band has an
## authored owner elsewhere or a measured blocker. SWAMP left the list in
## round 15 (lowland marsh law in climate_swamp_wetness); the canary leg
## below still runs over whatever the list holds.
const ALLOWED_DEAD := {}
## Carried by an authored feature, not by the climate ladder.
const FEATURE_BORNE := {TerrainGen.BiomeId.DESERT: "sun_pans_dir"}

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

var _ok: bool = true


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var counts: Dictionary = {}
	var bad_sum: Array = []
	var worst: float = 0.0
	var golden: float = 2.399963229728653
	for i in range(SAMPLES):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(SAMPLES)
		var rad: float = sqrt(maxf(1.0 - y * y, 0.0))
		var th: float = golden * float(i)
		var d := Vector3(cos(th) * rad, y, sin(th) * rad).normalized()
		var gs = TerrainGen.ground_sample(d, seed_b)
		counts[gs.biome_id] = int(counts.get(gs.biome_id, 0)) + 1
		if i % 10 == 0:
			var total: float = 0.0
			for bid in gs.biome_weights:
				total += float(gs.biome_weights[bid])
			var err: float = absf(total - 1.0)
			if err > worst:
				worst = err
			if err > 0.03 and bad_sum.size() < 5:
				bad_sum.append("bid=%d sum=%.3f" % [gs.biome_id, total])
	_check_reach(counts)
	_check_feature_borne(seed_b)
	_check_allowlist_still_dead(counts)
	_check_weights(bad_sum, worst)
	if _ok:
		print("biome reachability: 4 checks, ALL PASS")
	quit(0 if _ok else 1)


func _keep(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS " + msg)
	else:
		print("  FAIL " + msg)
		push_error("FAIL: " + msg)
		_ok = false


## Every band the ladder owns must resolve on the shipped seed.
func _check_reach(counts: Dictionary) -> void:
	var dead: Array = []
	for bid in NAMES.keys():
		if ALLOWED_DEAD.has(bid) or FEATURE_BORNE.has(bid):
			continue
		var c: int = int(counts.get(bid, 0))
		if c < MIN_HITS:
			dead.append("%s=%d" % [NAMES[bid], c])
	_keep(dead.is_empty(), "every climate band resolves (>= %d hits)%s" % [
		MIN_HITS, "" if dead.is_empty() else " -- DEAD: " + ", ".join(dead)])


## DESERT is the atoll's own band: the seed rolls none.
func _check_feature_borne(seed_b: PackedByteArray) -> void:
	var at_pans: int = TerrainGen.climate_biome_id(TerrainGen.sun_pans_dir(), seed_b)
	_keep(at_pans == TerrainGen.BiomeId.DESERT,
		"the Sun Pans atoll resolves DESERT (got %s)" % NAMES.get(at_pans, str(at_pans)))


## The allowlist is a canary: a band listed here must still be dead.
func _check_allowlist_still_dead(counts: Dictionary) -> void:
	for bid in ALLOWED_DEAD.keys():
		var c: int = int(counts.get(bid, 0))
		_keep(c == 0, "%s is still dead (%s) -- if it now resolves, drop it from ALLOWED_DEAD" % [
			NAMES[bid], ALLOWED_DEAD[bid]])


## The weights law's own contract: sum to 1.0 +- 0.03.
func _check_weights(bad_sum: Array, worst: float) -> void:
	_keep(bad_sum.is_empty(), "biome weights sum to 1.0 +- 0.03 (worst error %.4f)%s" % [
		worst, "" if bad_sum.is_empty() else " -- " + ", ".join(bad_sum)])
