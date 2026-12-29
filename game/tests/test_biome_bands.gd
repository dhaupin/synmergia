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
##               paints the world instead of black;
##   7 PALETTE   the AAA palette pass: all 17 main bands carry distinct colours,
##               the climate families separate by temperature (warm sand/rust,
##               cool stone/water, green turf) instead of one flat wash;
##   8 BUDGET    every land band scatters detail and grass, the water bands
##               author zero, the unbatched families stay under the web ceiling
##               and the loud families keep their authored order;
##   9 CONJURED  the moon and underworld surface tables stay distinct and dim,
##               and the five band palettes keep accent above dark, dark dim,
##               energy in 0..1, and the glow families glowing.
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
	var moon_bands: Array = []
	var underworld_bands: Array = []
	for f in bands:
		if str(f).ends_with(".tres"):
			var bid_name: String = str(f).get_basename()
			band_ids.append(bid_name)
			var band_rec = load("%s/%s.tres" % [BAND_DIR, bid_name])
			if band_rec != null:
				if str(band_rec.world_id) == "moon":
					moon_bands.append(bid_name)
				elif str(band_rec.world_id) == "underworld":
					underworld_bands.append(bid_name)
	_check("biome -- the conjured scatter bands are a separate family (5 underworld scatter bands + 3 moon band identities, no climate rows)",
		band_tres == 8 and underworld_bands.size() == 5 and moon_bands.size() == 3
			and not band_ids.has("biome_grassland") and published.size() == codes.size(),
		"bands=%d underworld=%d moon=%d climate_rows=%d ids=%s" % [band_tres, underworld_bands.size(), moon_bands.size(), published.size(), str(band_ids)])

	# --- 7. PALETTE CONTRAST ---------------------------------------------
	# The AAA palette pass: every band carries its own colour, and the climate
	# families separate by temperature (warm sand and rust, cool stone and
	# water, green turf) instead of one flat wash.
	var closest_pair: String = ""
	var closest_gap: float = 9.0
	for i in range(codes.size()):
		for j in range(i + 1, codes.size()):
			var row_a: Dictionary = record.biome_row(codes[i])
			var row_b: Dictionary = record.biome_row(codes[j])
			var gap: float = _channel_gap(row_a["ground_color"], row_b["ground_color"])
			if gap < closest_gap:
				closest_gap = gap
				closest_pair = "%s/%s" % [str(row_a["name"]), str(row_b["name"])]
	_check("biome -- the 17 main bands carry distinct ground colours",
		closest_gap >= 0.05, "closest pair %s gap %.3f" % [closest_pair, closest_gap])
	var warm_ids: Array = [TerrainGen.BiomeId.DESERT, TerrainGen.BiomeId.SAVANNA, TerrainGen.BiomeId.BADLANDS]
	var cool_ids: Array = [TerrainGen.BiomeId.ALPINE, TerrainGen.BiomeId.TAIGA, TerrainGen.BiomeId.LAKE, TerrainGen.BiomeId.OCEAN_SHELF]
	var warm_bad: Array = []
	for bid in warm_ids:
		var wrow: Dictionary = record.biome_row(bid)
		var wcol: Color = wrow["ground_color"]
		if wcol.r - wcol.b < 0.20:
			warm_bad.append("%s r-b=%.2f" % [str(wrow["name"]), wcol.r - wcol.b])
	var cool_bad: Array = []
	for bid in cool_ids:
		var crow: Dictionary = record.biome_row(bid)
		var ccol: Color = crow["ground_color"]
		if ccol.b - ccol.r < 0.03:
			cool_bad.append("%s b-r=%.2f" % [str(crow["name"]), ccol.b - ccol.r])
	_check("biome -- warm bands read warm and cool bands read cool",
		warm_bad.is_empty() and cool_bad.is_empty(),
		"warm_bad=%s cool_bad=%s" % [str(warm_bad), str(cool_bad)])
	var green_ids: Array = [TerrainGen.BiomeId.FOREST, TerrainGen.BiomeId.JUNGLE, TerrainGen.BiomeId.GRASSLAND]
	var green_bad: Array = []
	for bid in green_ids:
		var grow: Dictionary = record.biome_row(bid)
		var gcol: Color = grow["ground_color"]
		if not (gcol.g > gcol.r + 0.10 and gcol.g > gcol.b + 0.10):
			green_bad.append(str(grow["name"]))
	_check("biome -- forest, jungle and grassland read green over both other channels",
		green_bad.is_empty(), "bad=%s" % str(green_bad))

	# --- 8. DENSITY BUDGET -----------------------------------------------
	# Every land band scatters detail and grass; the water bands author zero
	# on purpose. The unbatched families (detail, trunks) stay under the
	# web-client ceiling, and the loud families keep their authored order.
	var water_ids: Array = [TerrainGen.BiomeId.OCEAN_DEEP, TerrainGen.BiomeId.OCEAN_SHELF, TerrainGen.BiomeId.LAKE, TerrainGen.BiomeId.RIVER]
	var land_bad: Array = []
	var water_bad: Array = []
	var max_detail: float = 0.0
	var max_tree: float = 0.0
	for bid in codes:
		var drow: Dictionary = record.biome_row(bid)
		var dname: String = str(drow["name"])
		if water_ids.has(bid):
			if float(drow["detail_km2"]) != 0.0 or float(drow["grass_km2"]) != 0.0 \
					or float(drow["tree_km2"]) != 0.0 or float(drow["stone_km2"]) != 0.0:
				water_bad.append(dname)
			continue
		if float(drow["detail_km2"]) <= 0.0 or float(drow["grass_km2"]) <= 0.0:
			land_bad.append(dname)
		max_detail = maxf(max_detail, float(drow["detail_km2"]))
		max_tree = maxf(max_tree, float(drow["tree_km2"]))
	_check("biome -- every land band scatters detail and grass; water bands author zero",
		land_bad.is_empty() and water_bad.is_empty(),
		"land_bad=%s water_bad=%s" % [str(land_bad), str(water_bad)])
	_check("biome -- unbatched scatter stays under the web ceiling (detail <= 340, trees <= 200)",
		max_detail <= 340.0 and max_tree <= 200.0, "max_detail=%.0f max_tree=%.0f" % [max_detail, max_tree])
	var forest_row: Dictionary = record.biome_row(TerrainGen.BiomeId.FOREST)
	var savanna_row: Dictionary = record.biome_row(TerrainGen.BiomeId.SAVANNA)
	var alpine_row: Dictionary = record.biome_row(TerrainGen.BiomeId.ALPINE)
	var grassland_row: Dictionary = record.biome_row(TerrainGen.BiomeId.GRASSLAND)
	var desert_row: Dictionary = record.biome_row(TerrainGen.BiomeId.DESERT)
	var jungle_row: Dictionary = record.biome_row(TerrainGen.BiomeId.JUNGLE)
	var taiga_row: Dictionary = record.biome_row(TerrainGen.BiomeId.TAIGA)
	var ordered: bool = float(forest_row["tree_km2"]) > float(savanna_row["tree_km2"]) \
			and float(savanna_row["tree_km2"]) > 0.0 \
			and float(alpine_row["stone_km2"]) > float(grassland_row["stone_km2"]) \
			and float(forest_row["grass_km2"]) > float(desert_row["grass_km2"]) \
			and float(jungle_row["tree_km2"]) >= float(taiga_row["tree_km2"])
	_check("biome -- the loud families keep their order (forest > savanna trunks, alpine > grassland stone, forest > desert grass, jungle >= taiga trunks)",
		ordered, "forest_tree=%.0f savanna_tree=%.0f alpine_stone=%.0f grassland_stone=%.0f" % [
			float(forest_row["tree_km2"]), float(savanna_row["tree_km2"]),
			float(alpine_row["stone_km2"]), float(grassland_row["stone_km2"])])

	# --- 9. CONJURED SURFACES --------------------------------------------
	# The moon and the Deep Root paint from their own surface tables, and the
	# five band declarations carry the props' palettes. The pass keeps every
	# row distinct, the shelf dim, and the glow energies bounded.
	var moon = ds.get_world_content("moon") if ds != null and ds.has_method("get_world_content") else null
	var under = ds.get_world_content("underworld") if ds != null and ds.has_method("get_world_content") else null
	_check("biome -- the moon and the underworld surface tables load", moon != null and under != null,
		"moon=%s underworld=%s" % [str(moon != null), str(under != null)])
	if moon != null and under != null:
		var moon_gap: float = _min_row_gap(moon)
		_check("biome -- the three moon bands carry distinct ground colours", moon_gap >= 0.05, "min gap %.3f" % moon_gap)
		var mr: Color = moon.biome_row(0)["ground_color"]
		var mc: Color = moon.biome_row(1)["ground_color"]
		var mrim: Color = moon.biome_row(2)["ground_color"]
		_check("biome -- moon: warm regolith dust, cool crater bowl, pale rim ejecta",
			mr.r > mr.b and mc.b > mc.r and _luma(mrim) > _luma(mr) and _luma(mr) > _luma(mc),
			"regolith r-b=%.2f crater b-r=%.2f luma rim/regolith/crater=%.2f/%.2f/%.2f" % [
				mr.r - mr.b, mc.b - mc.r, _luma(mrim), _luma(mr), _luma(mc)])
		var under_gap: float = _min_row_gap(under)
		_check("biome -- the six underworld bands carry distinct ground colours", under_gap >= 0.05, "min gap %.3f" % under_gap)
		var under_bounds: Array = []
		var under_grass: Array = []
		var under_loudest: int = -1
		var under_loudest_detail: float = -1.0
		for bid in [0, 1, 2, 3, 4, 5]:
			var urow: Dictionary = under.biome_row(bid)
			var ucol: Color = urow["ground_color"]
			if maxf(ucol.r, maxf(ucol.g, ucol.b)) > 0.40 or _luma(ucol) < 0.12:
				under_bounds.append("%s %s" % [str(urow["name"]), str(ucol)])
			if float(urow["grass_km2"]) > 0.0:
				under_grass.append(bid)
			if float(urow["detail_km2"]) > under_loudest_detail:
				under_loudest_detail = float(urow["detail_km2"])
				under_loudest = bid
		_check("biome -- underworld rows stay dim shelf paint (channel <= 0.40, luma >= 0.12)",
			under_bounds.is_empty(), "bad=%s" % str(under_bounds))
		_check("biome -- underworld: only the odd-grasses band grows blades, and it is the loudest scatter band",
			under_grass == [5] and under_loudest == 5,
			"grass_rows=%s loudest=%d detail=%.0f" % [str(under_grass), under_loudest, under_loudest_detail])
		var decl_ids: Array = ["biome_underworld_crag_ring", "biome_underworld_dead_grove",
			"biome_underworld_mycelium_field", "biome_underworld_odd_grasses", "biome_underworld_stalagmite_runs"]
		var band_bad: Array = []
		var glow_ids: Array = []
		var darks: Array = []
		for decl_id in decl_ids:
			var band_rec = load("%s/%s.tres" % [BAND_DIR, decl_id])
			if band_rec == null:
				band_bad.append("%s missing" % decl_id)
				continue
			var dark: Color = band_rec.get("palette_dark")
			var accent: Color = band_rec.get("palette_accent")
			var emission: Color = band_rec.get("palette_emission")
			var energy: float = float(band_rec.get("emission_energy"))
			darks.append(dark)
			if not (_luma(accent) > _luma(dark) + 0.04):
				band_bad.append("%s accent not lighter than dark" % decl_id)
			if _luma(dark) > 0.60:
				band_bad.append("%s dark palette washes out (luma %.2f)" % [decl_id, _luma(dark)])
			if energy < 0.0 or energy > 1.0:
				band_bad.append("%s energy %.2f outside 0..1" % [decl_id, energy])
			if energy > 0.0:
				glow_ids.append(decl_id)
				if _luma(emission) < 0.45:
					band_bad.append("%s emission too dim (luma %.2f)" % [decl_id, _luma(emission)])
		_check("biome -- the five band palettes keep accent above dark, dark dim, and energy in 0..1",
			band_bad.is_empty() and darks.size() == 5, "bad=%s" % str(band_bad))
		_check("biome -- the crag veins, mycelium caps and odd grasses glow; the dead grove and stalagmites stay unlit",
			glow_ids.size() == 3 and not glow_ids.has("biome_underworld_dead_grove") \
				and not glow_ids.has("biome_underworld_stalagmite_runs"),
			"glow=%s" % str(glow_ids))
		var dark_gap: float = 9.0
		for i in range(darks.size()):
			for j in range(i + 1, darks.size()):
				dark_gap = minf(dark_gap, _channel_gap(darks[i], darks[j]))
		_check("biome -- the five band dark palettes are distinct", dark_gap >= 0.04, "min gap %.3f" % dark_gap)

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


func _luma(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b


func _channel_gap(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


## Smallest channel gap across every pair of a record's biome ground colours.
func _min_row_gap(record) -> float:
	var rows: Array = record.biome_plan()
	var gap: float = 9.0
	for i in range(rows.size()):
		for j in range(i + 1, rows.size()):
			gap = minf(gap, _channel_gap(rows[i]["ground_color"], rows[j]["ground_color"]))
	return gap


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
