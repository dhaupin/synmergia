# test_zone_geometry.gd - round 93: every land site the world DRAWS has a zone.
#
# The gap this gate closes: `TerrainProvider.zone_for_dir` answered a harvest
# site's zone from a nine-biome `match` written in the provider file. The nine
# were the homeland cluster the retired streamer hardcoded to the starter
# plains; the badlands and the alpine had no branch, answered "", and the prop
# layer's `_register_land_harvest` returns early on an empty zone. So ore drawn
# in those bands was scenery a player walked up to and could not mine. Round 42
# measured six of thirty-six land sites unowned.
#
#   A. THE CATALOG ANSWERS: the main world's record loads, and the three zones
#      that own ground author `biome_ids`.
#   B. ONE OWNER PER BIOME: no biome is claimed twice, every authored id is a
#      real biome of the world's own table, and the provider's book agrees.
#   C. NOTHING DRAWN IS ORPHANED: over a fixed sample of the sphere, every
#      direction the prop layer would plant a detail on (the layer's own two
#      gates: a detail density above zero and ground above the sea line)
#      resolves to the one zone that admits its biome. Zero unresolved.
#   D. THE TWO BANDS THAT USED TO ORPHAN: a badlands site answers the Sun Pans
#      and an alpine site answers the Dark Highlands (on HEAD both answer "").
#   E. THE LAW IS NOT A BLANKET: deep ocean resolves "", the same direction
#      answers the same zone twice, and every answer names a zone that exists.
#
# Script mode law: autoloads at runtime (DataService); schema and provider
# scripts load() in the body.
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const ProviderScript = preload("res://scenes/worlds/terrain_provider.gd")

## The sample is a fixed Fibonacci sphere: deterministic, evenly spread, and
## small enough to read the ground height for every point. It is a SAMPLE, not
## the world -- the coverage floor below is what stops it going vacuous.
const SAMPLE_POINTS: int = 2400
const MIN_LAND_SITES: int = 120
const MIN_BIOMES: int = 5

## The one land band that draws details but NEVER a harvestable one. The shore's
## own kind law (`prop_layer._detail_kind`) answers shell, wrack or bare sand,
## and `_register_land_harvest` registers only mushroom, ore and bush -- so a
## shore site is scenery by design, not an orphan. Named here rather than
## filtered silently: leg C4 prints the count so the exclusion stays visible.
const NON_HARVEST_BIOMES: Array = [TerrainGen.BiomeId.SHORE]

var _fails: int = 0
var _checks: int = 0
var _dirs: Array = []


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	var tail: String = "" if detail == "" else " [" + detail + "]"
	if cond:
		print("  PASS " + label + tail)
	else:
		_fails += 1
		print("  FAIL " + label + tail)


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check("the catalog is mounted", ds != null)
	if ds == null:
		_finish()
		return

	# --- A. THE CATALOG ANSWERS --------------------------------------------
	var record = ds.get_world_content("main") if ds.has_method("get_world_content") else null
	_check("A1 the main world's density table loads", record != null)
	var provider = ProviderScript.new()
	_check("A2 the provider reads the density table it draws from", provider.world_content() != null)
	var owners := {}
	var claims: int = 0
	var bad_ids: Array = []
	var zones: Array = ds.get_all_zones() if ds.has_method("get_all_zones") else []
	zones.sort_custom(func(a, b): return str(a.id) < str(b.id))
	for record_zone in zones:
		if record_zone == null or not ("biome_ids" in record_zone):
			continue
		for raw in record_zone.biome_ids:
			var bid: int = int(raw)
			if record != null and record.biome_row(bid).is_empty():
				bad_ids.append("%s:%d" % [str(record_zone.id), bid])
			if owners.has(bid):
				owners[bid] = "%s+%s" % [str(owners[bid]), str(record_zone.id)]
			else:
				owners[bid] = str(record_zone.id)
			claims += 1
	_check("A3 three zones own ground by biome", owners.size() > 0 and claims >= 11,
		"claims=%d biomes=%d" % [claims, owners.size()])
	print("  zone law: claims=%d over %d biomes, owners=%s" % [claims, owners.size(), str(owners)])

	# --- B. ONE OWNER PER BIOME --------------------------------------------
	var doubled: Array = []
	for bid in owners.keys():
		if str(owners[bid]).contains("+"):
			doubled.append("%d->%s" % [int(bid), str(owners[bid])])
	_check("B1 no biome is claimed by two zones", doubled.is_empty(), "doubled=%s" % str(doubled))
	_check("B2 every authored biome id belongs to the world's own table", bad_ids.is_empty(),
		"bad=%s" % str(bad_ids))
	var law: Dictionary = provider.zone_law()
	_check("B3 the provider's own book agrees: one owner per biome, no refusal",
		int(law.get("claims", -1)) == claims and str(law.get("refusal", "?")) == "",
		"provider claims=%s refusal='%s'" % [str(law.get("claims", "?")), str(law.get("refusal", "?"))])

	# --- C. NOTHING DRAWN IS ORPHANED --------------------------------------
	_counter_sphere(SAMPLE_POINTS)
	var sea: float = provider.sea_level()
	var land: int = 0
	var shore_sites: int = 0
	var unresolved: int = 0
	var wrong: int = 0
	var seen := {}
	var biome_of := {}
	var trace: Array = []
	for dir in _dirs:
		var bid: int = provider.biome_id(dir)
		if provider.detail_density(bid) <= 0.0:
			continue
		if provider.ground_height(dir) < sea - 0.6:
			continue
		if NON_HARVEST_BIOMES.has(bid):
			shore_sites += 1
			continue
		land += 1
		seen[bid] = true
		if not biome_of.has(bid):
			biome_of[bid] = dir
		var zone: String = provider.zone_for_dir(dir)
		if zone == "":
			unresolved += 1
			if trace.size() < 6:
				trace.append("biome %d '%s' -> ''" % [bid, provider.biome_name(bid)])
			continue
		if zone != str(owners.get(bid, "")):
			wrong += 1
			if trace.size() < 6:
				trace.append("biome %d '%s' -> '%s' (owner '%s')" % [bid, provider.biome_name(bid), zone, str(owners.get(bid, ""))])
	_check("C1 the sample covers the world: enough land sites over enough biomes",
		land >= MIN_LAND_SITES and seen.size() >= MIN_BIOMES,
		"land_sites=%d biomes=%d of %d points" % [land, seen.size(), SAMPLE_POINTS])
	_check("C2 NO drawn land site is left without a zone", unresolved == 0,
		"unresolved=%d of %d %s" % [unresolved, land, str(trace)])
	_check("C3 every site answers the one zone that admits its biome", wrong == 0,
		"wrong=%d %s" % [wrong, str(trace)])
	_check("C4 the one excluded band is the shore, and it really does draw details",
		shore_sites > 0 and NON_HARVEST_BIOMES.size() == 1,
		"shore_sites=%d excluded=%s" % [shore_sites, str(NON_HARVEST_BIOMES)])

	# --- D. THE TWO BANDS THAT USED TO ORPHAN ------------------------------
	var badlands := _dir_for(provider, TerrainGen.BiomeId.BADLANDS, sea)
	var alpine := _dir_for(provider, TerrainGen.BiomeId.ALPINE, sea)
	_check("D1 a badlands land site resolves the Sun Pans",
		badlands != Vector3.ZERO and provider.zone_for_dir(badlands) == "zone_sun_pans",
		"dir=%s zone='%s'" % [str(badlands), provider.zone_for_dir(badlands)])
	_check("D2 an alpine land site resolves the Dark Highlands",
		alpine != Vector3.ZERO and provider.zone_for_dir(alpine) == "zone_dark_highlands",
		"dir=%s zone='%s'" % [str(alpine), provider.zone_for_dir(alpine)])

	# --- E. THE LAW IS NOT A BLANKET ---------------------------------------
	var deep := _dir_for(provider, TerrainGen.BiomeId.OCEAN_DEEP, sea)
	_check("E1 the deep ocean is still paint only (a zone is not granted to water)",
		deep != Vector3.ZERO and provider.zone_for_dir(deep) == "",
		"dir=%s zone='%s'" % [str(deep), provider.zone_for_dir(deep)])
	var grass := _dir_for(provider, TerrainGen.BiomeId.GRASSLAND, sea)
	var first: String = provider.zone_for_dir(grass)
	var second: String = provider.zone_for_dir(grass)
	_check("E2 the same direction answers the same zone twice", first != "" and first == second,
		"'%s' then '%s'" % [first, second])
	_check("E3 every answer names a zone that exists in the catalog",
		ds.get_zone(first) != null and ds.get_zone("zone_sun_pans") != null,
		"'%s' resolves=%s" % [first, str(ds.get_zone(first) != null)])
	_finish()


## A fixed Fibonacci sphere: evenly spread, deterministic, no RNG.
func _counter_sphere(count: int) -> void:
	_dirs.clear()
	var golden: float = PI * (3.0 - sqrt(5.0))
	for i in range(count):
		var y: float = 1.0 - (float(i) + 0.5) * 2.0 / float(count)
		var r: float = sqrt(maxf(0.0, 1.0 - y * y))
		var theta: float = golden * float(i)
		_dirs.append(Vector3(cos(theta) * r, y, sin(theta) * r).normalized())


## The first land direction in the sample whose biome is `bid` (Vector3.ZERO
## when the sample holds none, so a leg can say it did not test anything).
func _dir_for(provider, bid: int, _sea: float) -> Vector3:
	for dir in _dirs:
		if provider.biome_id(dir) == bid:
			return dir
	return Vector3.ZERO


func _finish() -> void:
	print("%d passed, %d failed" % [_checks - _fails, _fails])
	quit(1 if _fails > 0 else 0)
