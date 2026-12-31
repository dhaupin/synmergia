# test_biome_sites.gd - ROUND 15 WORLD-BUILD SITES: five named places in
# under-served biomes, each grounded in the REAL biome map of the shipped seed.
#
# Each site is an atlas landmark (data/landmarks/landmark_biome_<slug>.tres)
# plus its own safe zone record (data/zones/zone_biome_<slug>.tres). The
# zone seat is the site direction and the landmark dir is the same point, so
# the name, the ground and the map cannot drift apart.
#
#   A. THE FIVE SITES RESOLVE: id, name, description, main world, unit dir.
#   B. GROUNDED IN THE BIOME MAP: the climate law at dir answers the claimed
#      biome, the ground stands at least 2 m above the sea line, and the site
#      sits on ground some zone owns by biome (the harvest-zone law still has
#      ONE owner per biome -- these place zones claim no biome of their own).
#   C. ZONES: the landmark's zone resolves, carries the site as its seat, is a
#      safe open main-world zone, and its display name matches the landmark.
#   D. ATLAS LAW: gateway_id stays empty (travel lives on gateways), and the
#      minimap resolves the zone's name through the atlas to the same record.
#   E. SPACING: every site is more than 2 km from the spawn plaza, and the
#      five sites stand more than 1 km apart from each other.
#
# Run: cd game && godot --headless --path . --script res://tests/test_biome_sites.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const ProviderScript = preload("res://scenes/worlds/terrain_provider.gd")

const PLANET_M: float = 20000.0
const MIN_SPAWN_ARC_M: float = 2000.0
const MIN_PAIR_ARC_M: float = 1000.0
const MIN_ABOVE_SEA_M: float = 2.0

## The five round-15 sites: landmark id, zone id, claimed biome, slug.
const SITES := [
	["landmark_biome_badlands_arch", "zone_biome_badlands_arch", TerrainGen.BiomeId.BADLANDS],
	["landmark_biome_jungle_shrine", "zone_biome_jungle_shrine", TerrainGen.BiomeId.JUNGLE],
	["landmark_biome_taiga_stela", "zone_biome_taiga_stela", TerrainGen.BiomeId.TAIGA],
	["landmark_biome_savanna_totem", "zone_biome_savanna_totem", TerrainGen.BiomeId.SAVANNA],
	["landmark_biome_tundra_cairn", "zone_biome_tundra_cairn", TerrainGen.BiomeId.TUNDRA],
	["landmark_biome_swamp_causeway", "zone_biome_swamp_causeway", TerrainGen.BiomeId.SWAMP],
]

var _fails: int = 0
var _checks: int = 0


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


func _finish() -> void:
	print("--- BIOME SITES: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)


func _arc_m(a: Vector3, b: Vector3) -> float:
	return a.normalized().angle_to(b.normalized()) * PLANET_M


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check("DataService autoload present", ds != null)
	if ds == null:
		_finish()
		return
	ds.load_all_data()
	ds.load_landmarks()
	if ds.has_method("load_zones"):
		ds.load_zones()

	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var sea: float = TerrainGen.sea_level(seed_b)
	var spawn_dir: Vector3 = TerrainGen.SPAWN_CENTER
	var provider = ProviderScript.new()
	var dirs: Array = []
	var ids: Array = []

	for row in SITES:
		var lid: String = str(row[0])
		var zid: String = str(row[1])
		var want_bid: int = int(row[2])
		var lm = ds.get_landmark(lid)
		_check("%s resolves" % lid, lm != null)
		if lm == null:
			continue
		ids.append(lid)
		# A. identity + position law
		_check("%s names the place and describes it" % lid,
			str(lm.display_name) != "" and str(lm.description) != "",
			str(lm.display_name))
		_check("%s lives on the main world" % lid, str(lm.world_id) == "main",
			str(lm.world_id))
		_check("%s carries a unit direction" % lid,
			lm.has_position() and absf(lm.dir.length() - 1.0) <= 0.001,
			"len=%.5f" % lm.dir.length())
		if not lm.has_position():
			continue
		var dir: Vector3 = lm.dir_normalized()
		dirs.append(dir)
		# B. grounded in the biome map
		var bid: int = TerrainGen.climate_biome_id(dir, seed_b)
		_check("%s stands in biome %d" % [lid, want_bid], bid == want_bid,
			"got %d" % bid)
		var above: float = TerrainGen.terrain_height(dir, seed_b) - sea
		_check("%s stands on dry ground (>= %.1f m above sea)" % [lid, MIN_ABOVE_SEA_M],
			above >= MIN_ABOVE_SEA_M, "%.2f m" % above)
		var owner: String = provider.zone_for_dir(dir)
		_check("%s stands on ground some zone owns by biome" % lid,
			owner != "" and owner != zid,
			"owner='%s'" % owner)
		# C. its own named zone
		_check("%s names its zone '%s'" % [lid, zid], str(lm.zone_id) == zid,
			str(lm.zone_id))
		var zone = ds.get_zone(zid)
		_check("%s zone '%s' resolves" % [lid, zid], zone != null)
		if zone != null:
			_check("%s zone display name matches the landmark" % lid,
				str(zone.display_name) == str(lm.display_name),
				"'%s' vs '%s'" % [str(zone.display_name), str(lm.display_name)])
			_check("%s zone seat is the site direction" % lid,
				zone.zone_seat_dir.length_squared() > 0.25
					and _arc_m(zone.zone_seat_dir, dir) <= 1.0,
				"%.2f m apart" % _arc_m(zone.zone_seat_dir, dir))
			_check("%s zone is a safe, open main-world place" % lid,
				int(zone.pvp_mode) == 0 and not bool(zone.is_instanced)
					and str(zone.world_id) == "main" and float(zone.zone_radius) > 0.0,
				"pvp=%d instanced=%s world='%s' radius=%.0f" % [
					int(zone.pvp_mode), str(zone.is_instanced),
					str(zone.world_id), float(zone.zone_radius)])
			_check("%s zone claims no biome (one harvest owner per biome)" % lid,
				not zone.admits_biome(want_bid))
		# D. atlas law
		_check("%s is identity, not travel (no gateway)" % lid,
			str(lm.gateway_id) == "" and not lm.is_travel_point())
		# E. spacing from the spawn plaza
		var spawn_arc: float = _arc_m(dir, spawn_dir)
		_check("%s is > %.0f m from the spawn plaza" % [lid, MIN_SPAWN_ARC_M],
			spawn_arc > MIN_SPAWN_ARC_M, "%.0f m" % spawn_arc)

	_check("all six sites resolved (%d)" % ids.size(), ids.size() == SITES.size())
	# E (pairwise). Every pair stands more than 1 km apart.
	var too_close: Array = []
	for i in range(dirs.size()):
		for j in range(i + 1, dirs.size()):
			var arc: float = _arc_m(dirs[i], dirs[j])
			if arc <= MIN_PAIR_ARC_M:
				too_close.append("%s<->%s %.0f m" % [
					str(ids[i]) if i < ids.size() else str(i),
					str(ids[j]) if j < ids.size() else str(j), arc])
	_check("every pair of sites stands > %.0f m apart" % MIN_PAIR_ARC_M,
		too_close.is_empty(), ", ".join(too_close))

	# D (minimap). The minimap names the zone through the atlas.
	var mm_script = load("res://ui/components/minimap.gd")
	_check("minimap script loads", mm_script != null)
	if mm_script != null:
		var mm = mm_script.new()
		var bad_names: Array = []
		for row in SITES:
			var mm_lm = mm._atlas_landmark_for_zone(str(row[1]))
			if mm_lm == null or str(mm_lm.get("id")) != str(row[0]):
				bad_names.append(str(row[1]))
		_check("the minimap atlas resolves every site zone to its landmark",
			bad_names.is_empty(), ", ".join(bad_names))
		mm.free()

	_finish()
