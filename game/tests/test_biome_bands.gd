## test_biome_bands -- the main world's paint belongs to its record.
##
## The story this file replaces: `TerrainGen` carried a `match` table mapping all
## seventeen stable `BiomeId`s to an albedo, and `world_content_main.tres`
## carried the same bands' DENSITIES and names. So a designer could retune how
## many trees grow in a savanna by editing data, and could not retune the colour
## of the savanna at all without editing the terrain law -- the one art knob the
## palette is. `BiomeBand` could not be the home (it declares radial scatter
## bands for conjured worlds, not climate bands of the planet), and a second
## schema would have put a band's rows in two files.
##
## The seam is the row that already exists: `world_content_main.tres`'s `biomes`
## rows gain `ground_color`, the main world's provider publishes them as the
## palette (`TerrainGen.set_ground_palette`) when its record resolves, and the
## law keeps the HOW (the seeded per-direction wobble) plus the built-in table as
## the fallback for a boot with no resolved record.
##
## What this gate HOLDS:
##   1 RECORDS   every code `BiomeId` can emit (0..LAST) has a row, and every row
##               authors a colour -- a band the law emits and the record omits
##               fails by id, never paints a plausible grey;
##   2 MOVE      each authored colour equals the built-in it was copied from, so
##               the relocation changed no pixel and the two tables cannot drift
##               apart silently (the built-in is the fallback, not a duplicate
##               truth);
##   3 PUBLISH   the provider publishes the record's palette when it resolves:
##               one colour per code, read back through its own door;
##   4 TUNE      retuning a row's colour and building a provider changes the
##               provider's answer for that band -- the point of the move;
##   5 BANDS     the five `data/biomes/*.tres` records are conjured-world scatter
##               bands, a DIFFERENT family, and they are not mistaken for the
##               planet's climate rows;
##   6 FALLBACK  with no palette published the law answers its built-ins, so a
##               `--script` boot or a worker before the first resolve still
##               paints the world instead of black.
##
## Fails-first: delete `ground_color` from the grassland row and RECORDS and MOVE
## both red naming code 9 (the row reads the schema's unset MAGENTA); set one
## row's colour apart from its built-in and MOVE reds naming that code.
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const WORLD_CONTENT = preload("res://core/schemas/world_content_data.gd")

const MAIN := "main"
const BAND_DIR := "res://data/biomes"

var _passes: int = 0
var _fails: Array = []


func _init() -> void:
	_run()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails.append(label)
		print("FAIL: %s -- %s" % [label, detail])


func _run() -> void:
	# Autoloads (DataService among them) come up with the first frames.
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	_check("biome -- DataService resolves the main world's record",
		ds != null and ds.has_method("get_world_content"),
		"DataService=%s" % str(ds != null))
	var record = ds.get_world_content(MAIN) if ds != null and ds.has_method("get_world_content") else null
	_check("biome -- world_content_main.tres loads", record != null,
		"path=%s" % WORLD_CONTENT.record_path(MAIN))
	if record == null:
		_finish()
		return

	# --- 1. RECORDS --------------------------------------------------------
	# Every code the law can emit has a row, and the row carries a colour.
	var codes: Array = []
	for bid in range(TerrainGen.BiomeId.LAST + 1):
		codes.append(bid)
	var missing_rows: Array = []
	var missing_color: Array = []
	for bid in codes:
		var row: Dictionary = record.biome_row(bid)
		if row.is_empty():
			missing_rows.append(str(bid))
		elif not (row.get("ground_color") is Color) \
				or (row.get("ground_color") as Color).is_equal_approx(Color.MAGENTA):
			# MAGENTA is the schema's scream for "unauthored": a row that lost its
			# colour reads magenta, and this leg calls that a missing colour.
			missing_color.append("%d %s" % [bid, str(row.get("ground_color"))])
	_check("biome -- every stable code has a row in the main world's record",
		missing_rows.is_empty(), "codes 0..%d rows=%d missing=%s" % [
			TerrainGen.BiomeId.LAST, record.biome_count(), str(missing_rows)])
	_check("biome -- every row authors ground_color (the albedo is data now)",
		missing_color.is_empty(), "missing_color=%s" % str(missing_color))

	# --- 2. MOVE, NOT RETUNE ----------------------------------------------
	# The authored values are the built-ins, verbatim: this was a relocation.
	var drifted: Array = []
	for bid in codes:
		var row: Dictionary = record.biome_row(bid)
		if row.is_empty() or not (row.get("ground_color") is Color):
			continue
		var authored: Color = row["ground_color"]
		var built: Color = TerrainGen.biome_builtin_color(bid)
		if not authored.is_equal_approx(built):
			drifted.append("%d %s!=%s" % [bid, str(authored), str(built)])
	_check("biome -- each authored colour equals the built-in it moved from",
		drifted.is_empty(), "drifted=%s" % str(drifted))

	# --- 3. PUBLISH --------------------------------------------------------
	var p = Provider.new()
	var published: Dictionary = p.ground_palette()
	var wrong: Array = []
	for bid in codes:
		var row: Dictionary = record.biome_row(bid)
		if row.is_empty():
			continue
		if not published.has(bid):
			wrong.append("%d unpublished" % bid)
			continue
		if not (published[bid] as Color).is_equal_approx(row["ground_color"]):
			wrong.append("%d provider=%s row=%s" % [bid, str(published[bid]), str(row["ground_color"])])
	_check("biome -- the provider publishes one colour per band",
		published.size() == codes.size() and wrong.is_empty(),
		"published=%d codes=%d wrong=%s" % [published.size(), codes.size(), str(wrong)])
	_check("biome -- the provider's own colour door answers the record's row",
		p.biome_color(TerrainGen.BiomeId.GRASSLAND).is_equal_approx(
			record.biome_row(TerrainGen.BiomeId.GRASSLAND)["ground_color"]),
		"grassland=%s" % str(p.biome_color(TerrainGen.BiomeId.GRASSLAND)))

	# --- 4. TUNE -----------------------------------------------------------
	# Change the row, build a provider, ask again. This is the whole point of
	# the move: a designer edits data and the world answers differently.
	var grass_row: Dictionary = record.biome_row(TerrainGen.BiomeId.GRASSLAND)
	var original: Color = grass_row["ground_color"]
	# Before the tune, while the published palette is still the authored one.
	var before_tune: Color = p.biome_color(TerrainGen.BiomeId.GRASSLAND)
	var tuned := Color(0.05, 0.05, 0.90, 1.0)
	_set_row_color(record, TerrainGen.BiomeId.GRASSLAND, tuned)
	var p2 = Provider.new()
	var tuned_answer: Color = p2.biome_color(TerrainGen.BiomeId.GRASSLAND)
	var tuned_published: Dictionary = p2.ground_palette()
	# The claim is about the provider's ANSWER, not about a rendered pixel: the
	# splat skin blends the band with its neighbours and the slope/snow law, so a
	# single retuned band need not dominate the vertex colour, and this file does
	# not render anything. `biome_color` + the published table are the doors a
	# consumer reads.
	_check("biome -- retuning a row's colour changes the provider's answer",
		tuned_answer.is_equal_approx(tuned) and not tuned_answer.is_equal_approx(before_tune)
			and (tuned_published.get(TerrainGen.BiomeId.GRASSLAND) as Color).is_equal_approx(tuned),
		"row=%s provider=%s before=%s published=%s" % [str(tuned), str(tuned_answer),
			str(before_tune), str(tuned_published.get(TerrainGen.BiomeId.GRASSLAND))])
	_set_row_color(record, TerrainGen.BiomeId.GRASSLAND, original)
	var p3 = Provider.new()
	_check("biome -- restoring the row restores the paint",
		p3.biome_color(TerrainGen.BiomeId.GRASSLAND).is_equal_approx(original),
		"restored=%s original=%s" % [str(p3.biome_color(TerrainGen.BiomeId.GRASSLAND)), str(original)])

	# --- 5. BANDS ----------------------------------------------------------
	# The conjured worlds' scatter bands are a different family: five records
	# under data/biomes/, keyed by string ids, and none of them is a climate row.
	var bands: Array = DirAccess.get_files_at(BAND_DIR)
	var band_tres: int = 0
	for f in bands:
		if str(f).ends_with(".tres"):
			band_tres += 1
	var band_ids: Array = []
	for f in bands:
		if str(f).ends_with(".tres"):
			band_ids.append(str(f).get_basename())
	_check("biome -- the conjured scatter bands are a separate family (not climate rows)",
		band_tres == 5 and not band_ids.has("biome_grassland") and published.size() == codes.size(),
		"bands=%d climate_rows=%d ids=%s" % [band_tres, published.size(), str(band_ids)])

	# --- 6. FALLBACK -------------------------------------------------------
	# No record published (a --script boot, a worker before the first resolve):
	# the law still paints the world with its built-ins rather than black.
	TerrainGen.set_ground_palette({})
	var fallback: Color = TerrainGen.biome_base_color(TerrainGen.BiomeId.GRASSLAND)
	_check("biome -- with no palette published the law answers its built-in",
		fallback.is_equal_approx(TerrainGen.biome_builtin_color(TerrainGen.BiomeId.GRASSLAND)),
		"fallback=%s" % str(fallback))
	# Leave the published palette as the world expects it.
	Provider.new()
	_finish()


## The record's row colour, set in place. Rows are authored Dictionaries in the
## resource's `biomes` array, which is what the provider reads -- so this is the
## same edit a designer makes in the inspector, without a file write.
func _set_row_color(record, bid: int, color: Color) -> void:
	for i in range(record.biomes.size()):
		var row: Dictionary = record.biomes[i]
		if int(row.get("biome_id", -1)) == bid:
			row["ground_color"] = color
			record.biomes[i] = row
			return


func _fib_dir(i: int, n: int) -> Vector3:
	var y: float = 1.0 - (float(i) + 0.5) * 2.0 / float(n)
	var r: float = sqrt(maxf(0.0, 1.0 - y * y))
	var phi: float = float(i) * 2.39996322972865332
	return Vector3(cos(phi) * r, y, sin(phi) * r).normalized()


func _finish() -> void:
	print("")
	if _passes == 0 and _fails.is_empty():
		print("VACUOUS: test_biome_bands ran zero checks")
		quit(2)
		return
	print("[biome_bands] %d passed, %d failed%s" % [_passes, _fails.size(),
		"" if _fails.is_empty() else ": " + str(_fails)])
	quit(0 if _fails.is_empty() else 1)
