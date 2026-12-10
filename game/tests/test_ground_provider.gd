## Tests for GroundProvider / TerrainProvider (the multi-world ground seam).
## Run: godot --headless --path . --script res://tests/test_ground_provider.gd
##
## The provider's four density doors read the main world's WORLD CONTENT RECORD
## (#192 follow-up, slice 4) through DataService, so the legs that read them
## have to run once the autoloads are up. `_init` only starts the coroutine:
## before the first frame there is no DataService to resolve the record
## through, and a provider built there honestly refuses instead of reading a
## constant that no longer exists.
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const WORLD_CONTENT = preload("res://core/schemas/world_content_data.gd")

var _failures: int = 0


func _init() -> void:
	_run()


func _run() -> void:
	# Autoloads (DataService among them) come up with the first frames.
	await process_frame
	await process_frame
	_check(_test_equivalence(), "equivalence: every law read equals TerrainGen")
	_check(_test_density(), "density: forest is denser than desert, grassland scatters")
	_check(_test_densities_are_the_record(), "the four densities are the record's own rows")
	_check(_test_tables_are_gone(), "the four const tables are gone from the provider")
	_check(_test_refusals(), "a missing record and a missing field are refused by name")
	print("[ground_provider] %s" % ("ALL PASS" if _failures == 0 else "FAILURES"))
	quit(0 if _failures == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("   PASS  %s" % msg)
	else:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_equivalence() -> bool:
	var p = Provider.new()
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var dirs: Array = [Vector3(1, 0, 0), Vector3(0.3, 0.5, 0.8).normalized(),
			Vector3(-0.2, 0.9, 0.1).normalized(), Vector3(0, -1, 0)]
	for d in dirs:
		if absf(p.ground_height(d) - TerrainGen.terrain_height(d, seed)) > 1e-9:
			return false
		if p.biome_id(d) != TerrainGen.climate_biome_id(d, seed):
			return false
		if p.species_at(d) != TerrainGen.tree_species_at(d, seed):
			return false
	if absf(p.sea_level() - TerrainGen.sea_level(seed)) > 1e-9:
		return false
	return true


func _test_density() -> bool:
	var p = Provider.new()
	if p.content_refusal() != "":
		push_error("provider refused its record: %s" % p.content_refusal())
		return false
	# Forest must be denser than desert; densities are non-negative.
	if p.tree_density(TerrainGen.BiomeId.FOREST) <= p.tree_density(TerrainGen.BiomeId.DESERT):
		return false
	if p.detail_density(TerrainGen.BiomeId.GRASSLAND) <= 0.0:
		return false
	return true


## The move, proven: every band the ground law can emit reads the record's own
## number, and the four values a reader might doubt are pinned to the ones the
## retired constants held (a move, not a retune).
func _test_densities_are_the_record() -> bool:
	var p = Provider.new()
	var record: WorldContentData = p.world_content()
	if record == null:
		push_error("no record resolved (%s)" % p.content_refusal())
		return false
	if record.biome_count() != TerrainGen.BiomeId.LAST + 1:
		push_error("the record covers %d bands, the law emits %d" % [record.biome_count(), TerrainGen.BiomeId.LAST + 1])
		return false
	for bid in range(TerrainGen.BiomeId.LAST + 1):
		var row: Dictionary = record.biome_row(bid)
		if row.is_empty():
			push_error("no row for band %d" % bid)
			return false
		if absf(p.tree_density(bid) - float(row["tree_km2"])) > 1e-9:
			push_error("tree drift on band %d: %f vs %f" % [bid, p.tree_density(bid), float(row["tree_km2"])])
			return false
		if absf(p.stone_density(bid) - float(row["stone_km2"])) > 1e-9:
			return false
		if absf(p.detail_density(bid) - float(row["detail_km2"])) > 1e-9:
			return false
		if absf(p.grass_density(bid) - float(row["grass_km2"])) > 1e-9:
			return false
	# Pins: the value the old const held, read through the record now.
	if p.tree_density(TerrainGen.BiomeId.FOREST) != 160.0:
		return false
	if p.tree_density(TerrainGen.BiomeId.DESERT) != 0.0:
		return false
	if p.stone_density(TerrainGen.BiomeId.ALPINE) != 4200.0:
		return false
	if p.grass_density(TerrainGen.BiomeId.GRASSLAND) != 250000.0:
		return false
	return true


## The four tables are gone, not shadowed: a second copy is the defect, so the
## provider may mention them in prose but may not declare one.
func _test_tables_are_gone() -> bool:
	var text: String = FileAccess.get_file_as_string("res://scenes/worlds/terrain_provider.gd")
	if text == "":
		push_error("could not read terrain_provider.gd")
		return false
	for name in ["TREE_DENSITY_KM2", "DETAIL_DENSITY_KM2", "STONE_DENSITY_KM2", "GRASS_DENSITY_KM2"]:
		if text.contains("const %s" % name):
			push_error("the provider still declares const %s" % name)
			return false
	return true


## Two refusals, both by name: no record at all, and a record whose row authors
## no such density (absent is -1, and -1 is refused -- "grows no trees" is 0.0).
func _test_refusals() -> bool:
	var none: Dictionary = Provider.density_read(null, TerrainGen.BiomeId.FOREST, "tree_km2")
	if float(none["value"]) != 0.0 or not str(none["refusal"]).contains("no record for world 'main'"):
		push_error("a missing record is not refused by name: %s" % str(none["refusal"]))
		return false
	var rec = WORLD_CONTENT.new()
	rec.id = "probe"
	rec.biomes = [{"biome_id": TerrainGen.BiomeId.FOREST, "name": "forest-no-tree-row",
			"detail_km2": 240.0, "grass_km2": 190000.0}]
	var read: Dictionary = Provider.density_read(rec, TerrainGen.BiomeId.FOREST, "tree_km2")
	var why: String = str(read["refusal"])
	if float(read["value"]) != 0.0:
		return false
	if not (why.contains("authors no tree_km2") and why.contains("forest-no-tree-row")):
		push_error("an absent density is not refused by name: %s" % why)
		return false
	# The authored zero is NOT the same reading: grassland authors 60 trunks.
	var rec0 = WORLD_CONTENT.new()
	rec0.id = "probe"
	rec0.biomes = [{"biome_id": TerrainGen.BiomeId.STEPPE, "name": "steppe",
			"detail_km2": 190.0, "grass_km2": 140000.0, "tree_km2": 0.0, "stone_km2": 2000.0}]
	var zero: Dictionary = Provider.density_read(rec0, TerrainGen.BiomeId.STEPPE, "tree_km2")
	if str(zero["refusal"]) != "" or float(zero["value"]) != 0.0:
		push_error("an authored zero density was refused: %s" % str(zero["refusal"]))
		return false
	# A record with a hole in the band table is refused at construction, by id:
	# half a table would read as "this forest grows nothing".
	rec0.biomes = []
	if not rec0.biome_refusal(TerrainGen.BiomeId.STEPPE).contains("no row for biome"):
		return false
	return true
