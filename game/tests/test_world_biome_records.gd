## test_world_biome_records - the conjured worlds' biome surface tables are
## DATA, not literals (#192 follow-up).
##
## The moon and the underworld carried their scatter densities and ground
## albedo as const Dictionaries in their providers (`BIOME_DETAIL_KM2`,
## `BIOME_GRASS_KM2`, `BIOME_COLOR`): authored content wearing code's clothes.
## They are rows in ONE WorldContentData record per world now, resolved through
## DataService, the same registry the main world's roster lives in.
##
## Legs:
##   1. both records load through `DataService.get_world_content()` and validate;
##   2. every biome each ground law can emit has a row, and the law's reads
##      (detail density, grass density, ground albedo) equal the record's -- so
##      a value edited into the .tres reaches the drawn world;
##   3. the literal tables are GONE from both providers, not shadowed by a copy;
##   4. a world with no record refuses by name, a biome with no row refuses by
##      name, and a biome-only record is a valid world (not an empty roster),
##      while a record with NO rows anywhere is still refused.
##
## Run: godot --headless --path game --script res://tests/test_world_biome_records.gd
extends SceneTree

const MOON_PROVIDER := "res://scenes/worlds/moon_provider.gd"
const UNDER_PROVIDER := "res://scenes/worlds/underworld_provider.gd"
const LITERALS := ["const BIOME_DETAIL_KM2", "const BIOME_GRASS_KM2", "const BIOME_COLOR"]
const WORLD_CONTENT := preload("res://core/schemas/world_content_data.gd")

var _passed := 0
var _failed := 0


func _ok(msg: String) -> void:
	_passed += 1
	print("   PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("   FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> bool:
	if cond:
		_ok(msg)
	else:
		_fail(msg)
	return cond


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- WORLD BIOME RECORD RECEIPT ---")
	await process_frame
	var ds = root.get_node_or_null("DataService")
	if not _check(ds != null, "DataService is present (both records resolve through it)"):
		_finish()
		return
	var moon = load(MOON_PROVIDER).new()
	var under = load(UNDER_PROVIDER).new()
	if not _check(moon != null and under != null, "both conjured providers construct"):
		_finish()
		return
	var moon_rec = ds.get_world_content("moon")
	var under_rec = ds.get_world_content("underworld")
	_check(moon_rec != null, "the moon's record loads through DataService (%s)" % WORLD_CONTENT.record_path("moon"))
	_check(under_rec != null, "the underworld's record loads through DataService (%s)" % WORLD_CONTENT.record_path("underworld"))
	if moon_rec != null:
		_check(moon_rec.is_valid(), "the moon's record validates (biomes alone are a world)")
		_check(moon_rec.biome_refusal(0) == "", "the moon's record covers biome 0 by name")
		_check(moon_rec.category_refusal("enemy_batches") != "", "the moon places no wildlife, and says so by name")
	if under_rec != null:
		_check(under_rec.is_valid(), "the underworld's record validates")
	if moon_rec != null and under_rec != null:
		_check_law_matches(moon, moon_rec, [0, 1, 2], "moon")
		_check_law_matches(under, under_rec, [0, 1, 2, 3, 4, 5], "underworld")
		_check(moon.content_refusal() == "", "the moon provider accepted its record (%s)" % (moon.content_refusal() if moon.content_refusal() != "" else "no refusal"))
		_check(under.content_refusal() == "", "the underworld provider accepted its record")
		_check_sweep(moon, moon_rec, "moon")
		_check_sweep(under, under_rec, "underworld")
	_check_literals_gone()
	_check_refusals(ds)
	_finish()


## Every biome id the law names carries a row, and the provider's three reads
## equal that row. The density read is the one the prop layer calls per chunk,
## so this is the leg that fails if a record edit stops reaching the world.
func _check_law_matches(prov, record, ids: Array, world: String) -> void:
	var misses: Array = []
	var drift: Array = []
	for bid in ids:
		var row: Dictionary = record.biome_row(bid)
		if row.is_empty():
			misses.append(str(bid))
			continue
		if absf(float(prov.detail_density(bid)) - float(row["detail_km2"])) > 1e-9:
			drift.append("detail(%d)" % bid)
		if prov.has_method("grass_density"):
			if absf(float(prov.grass_density(bid)) - float(row["grass_km2"])) > 1e-9:
				drift.append("grass(%d)" % bid)
		var want: Color = row["ground_color"]
		var got: Color = prov.biome_color(bid)
		if absf(want.r - got.r) > 1e-6 or absf(want.g - got.g) > 1e-6 or absf(want.b - got.b) > 1e-6:
			drift.append("color(%d)" % bid)
	_check(misses.is_empty(), "%s: every biome id the law names has a row (missing: %s)" % [world, str(misses)])
	_check(drift.is_empty(), "%s: the provider's reads equal the record's rows (drift: %s)" % [world, str(drift)])


## The ids above are a claim about the law; this walks the law itself and
## asserts every biome it actually EMITS has a row. A biome added to the
## partition without a row would paint magenta and scatter nothing.
func _check_sweep(prov, record, world: String) -> void:
	var unruly: Array = []
	for i in 4000:
		var a: float = TAU * float(i) / 4000.0
		var t: float = float((i * 37) % 4000) / 4000.0
		var d: Vector3 = Vector3(cos(a) * sqrt(t), 1.0 - t, sin(a) * sqrt(t)).normalized()
		var bid: int = int(prov.biome_id(d))
		if record.biome_row(bid).is_empty() and not unruly.has(bid):
			unruly.append(bid)
	_check(unruly.is_empty(), "%s: a direction sweep emits no biome the record lacks (bare: %s)" % [world, str(unruly)])


## The literal tables must be GONE from the providers -- a const left behind
## next to the record is a second copy waiting to disagree with it.
func _check_literals_gone() -> void:
	for path in [MOON_PROVIDER, UNDER_PROVIDER]:
		var text: String = FileAccess.get_file_as_string(path)
		var found: Array = []
		for lit in LITERALS:
			if text.contains(lit):
				found.append(lit)
		_check(found.is_empty(), "%s carries no biome literal table (found: %s)" % [path.get_file(), str(found)])


## The refusals: a world with no record, a biome with no row, and the two ends
## of the empty-record law that this category had to relax.
func _check_refusals(ds) -> void:
	var no_world: String = WORLD_CONTENT.missing_refusal("arena")
	_check(no_world.contains("arena") and no_world.contains(WORLD_CONTENT.record_path("arena")),
		"a world with no record is refused by name and path (%s)" % no_world)
	_check(ds.get_world_content("arena") == null, "DataService answers null for a world with no record")
	var rec = WORLD_CONTENT.new()
	rec.id = "test_world"
	rec.biomes = [{"biome_id": 0, "name": "only", "detail_km2": 1.0, "grass_km2": 0.0, "ground_color": Color(1, 1, 1)}]
	_check(rec.is_valid(), "a biome-only record is a valid world (no enemy roster is not an empty record)")
	_check(rec.biome_refusal(7).contains("no row for biome 7"), "a biome with no row is refused by id")
	rec.biomes = []
	_check(rec.refusal().contains("no enemy batches"), "a record with no rows at all is still refused by name")
	var bad = WORLD_CONTENT.new()
	bad.id = "bad"
	bad.biomes = [{"biome_id": 0, "name": "dup", "detail_km2": 1.0, "grass_km2": 0.0, "ground_color": Color(1, 1, 1)},
		{"biome_id": 0, "name": "dup again", "detail_km2": 2.0, "grass_km2": 0.0, "ground_color": Color(1, 1, 1)}]
	_check(bad.refusal().contains("duplicates biome 0"), "one biome id claimed twice is refused")


func _finish() -> void:
	print("=== WORLD BIOME RECORD RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("WORLD BIOME RECORD RECEIPT PASSED")
		quit(0)
	else:
		print("WORLD BIOME RECORD RECEIPT FAILED")
		quit(1)
