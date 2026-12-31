# test_world_lore_reader.gd - THE WORLD LORE READER RECEIPT (T125):
#
#   A. EVERY STANDABLE REGION RESOLVES: every ZoneData record and every
#      BiomeBand record (the moon's three bands and the underworld's five outer
#      bands) resolves to its own lore row through DataService, and the total
#      is pinned at 27 places with unique ids.
#   B. THE ARRIVAL READOUT: entering a zone raises the arrival card with that
#      zone's authored lore title and first-sight line; a second arrival in the
#      same zone this session does not raise it again; a new zone does.
#   C. THE ALMANAC AND THE CODEX AGREE: the Chronicle's Places list shows the
#      full text of the zones the player has walked, and every string equals
#      the Codex mirror (src/data/godot_data.json) for two known zones.
#
# Receipt-lore: script-mode law -- records read through DataService, the
# arrival card is the real SplashBanner, the reader is the real ChronicleUI.
extends SceneTree

const PLAYER_ID := "lore_reader_probe"
const PLACES_TOTAL := 28
const ZONE_COUNT := 20
const MOON_BANDS := 3
const UNDERWORLD_BANDS := 5
const ZONE_A := "zone_starter_plains"
const ZONE_B := "zone_forest_meadow"
const LORE_FIELDS := ["title", "overview", "people", "first_sight", "history", "hook"]
const PROSE_FIELDS := ["overview", "people", "first_sight", "history", "hook"]

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS " + label + ("" if detail == "" else " (" + detail + ")"))
	else:
		_fail += 1
		print("  FAIL " + label + ("" if detail == "" else " (" + detail + ")"))


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)


func _codex_lore(codex: Dictionary, zone_id: String) -> Dictionary:
	var wc: Variant = codex.get("world_content", {})
	if not (wc is Dictionary):
		return {}
	for rec in (wc as Dictionary).values():
		if not (rec is Dictionary):
			continue
		var rows: Variant = (rec as Dictionary).get("lore", [])
		if not (rows is Array):
			continue
		for row in (rows as Array):
			if row is Dictionary and str((row as Dictionary).get("zone_id", "")) == zone_id:
				return row as Dictionary
	return {}


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	_check(ds != null and zm != null, "DataService and ZoneManager autoloads are present")
	if ds == null or zm == null:
		_finish()
		return

	# --- A. EVERY STANDABLE REGION RESOLVES ---------------------------------
	ds.load_zones()
	var zones: Array = ds.get_all_zones()
	var missing: Array = []
	var seen_ids: Dictionary = {}
	for z in zones:
		var zid := str(z.id)
		var row: Dictionary = ds.get_lore_for_zone(zid)
		if row.is_empty() or str(row.get("id", "")) != "lore_" + zid or str(row.get("title", "")) == "":
			missing.append(zid)
		elif str(row.get("zone_id", "")) != zid:
			missing.append(zid + " scope")
		else:
			seen_ids[str(row["id"])] = true
	_check(zones.size() == ZONE_COUNT and missing.is_empty(),
		"every one of the %d zones resolves to its own lore row" % ZONE_COUNT, str(missing))

	var band_files: Array = DirAccess.get_files_at("res://data/biomes")
	var moon_bands: Array = []
	var underworld_bands: Array = []
	var bad_bands: Array = []
	for f in band_files:
		if not str(f).ends_with(".tres"):
			continue
		var band = load("res://data/biomes/" + str(f))
		if band == null:
			bad_bands.append(str(f) + " load")
			continue
		var bid := str(band.id)
		match str(band.world_id):
			"moon":
				moon_bands.append(bid)
			"underworld":
				underworld_bands.append(bid)
		var row: Dictionary = ds.get_lore_for_band(bid)
		if row.is_empty() or str(row.get("id", "")) != "lore_" + bid or str(row.get("band_id", "")) != bid \
				or str(row.get("title", "")) == "":
			bad_bands.append(bid)
		elif not str(row.get("zone_id", "")) == "":
			bad_bands.append(bid + " both scopes")
		elif seen_ids.has(str(row["id"])):
			bad_bands.append(bid + " duplicate id")
		else:
			seen_ids[str(row["id"])] = true
		if ds.get_lore_for_place(bid).is_empty():
			bad_bands.append(bid + " place")
	_check(moon_bands.size() == MOON_BANDS and underworld_bands.size() == UNDERWORLD_BANDS,
		"the moon has %d bands and the underworld has %d outer bands" % [MOON_BANDS, UNDERWORLD_BANDS],
		"moon=%s underworld=%s" % [str(moon_bands), str(underworld_bands)])
	_check(bad_bands.is_empty(),
		"every moon band and underworld outer band resolves to its own lore row", str(bad_bands))
	_check(zones.size() + moon_bands.size() + underworld_bands.size() == PLACES_TOTAL and seen_ids.size() == PLACES_TOTAL,
		"all %d standable regions resolve to a unique lore row" % PLACES_TOTAL,
		"%d regions, %d rows" % [zones.size() + moon_bands.size() + underworld_bands.size(), seen_ids.size()])
	_check(ds.get_all_lore().size() == PLACES_TOTAL,
		"the lore table carries exactly %d rows" % PLACES_TOTAL, str(ds.get_all_lore().size()))
	_check(ds.get_lore_for_place("zone_new_thing").is_empty()
		and ds.get_lore_for_place("biome_new_thing").is_empty(),
		"negative control: an invented place resolves to no lore row")

	# --- B. THE ARRIVAL READOUT ---------------------------------------------
	var lore_a: Dictionary = ds.get_lore_for_zone(ZONE_A)
	var lore_b: Dictionary = ds.get_lore_for_zone(ZONE_B)
	_check(not lore_a.is_empty() and not lore_b.is_empty(),
		"both known zones carry authored lore rows")
	if lore_a.is_empty() or lore_b.is_empty():
		_finish()
		return
	for zid in [ZONE_A, ZONE_B]:
		if zm.get_zone(zid) == null:
			zm.register_zone(ds.get_zone(zid))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Lore Reader"
	body.level = 60
	body.name = "LoreReaderProbeBody"
	root.add_child(body)
	await process_frame
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(body)
	zm.clear_session_visits(PLAYER_ID)

	var layer := CanvasLayer.new()
	layer.name = "LoreReaderSplashLayer"
	root.add_child(layer)
	var banner: Control = load("res://ui/components/splash_banner.gd").new()
	banner.name = "LoreReaderSplash"
	layer.add_child(banner)
	banner.size = Vector2(1280, 720)
	await _frames(3)

	var entered_a: bool = zm.entity_enter_zone(body, zm.get_zone(ZONE_A))
	await process_frame
	_check(entered_a and banner.is_showing() and banner.current_key() == ZONE_A,
		"arriving in a zone raises the arrival readout", "showing=%s key=%s" % [str(banner.is_showing()), banner.current_key()])
	_check(banner._title.text == str(lore_a.get("title", "")),
		"the readout title is the zone's own lore title", banner._title.text)
	_check(banner._sub.text == str(lore_a.get("first_sight", "")),
		"the readout line is the zone's own first-sight line", banner._sub.text)
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame
	_check(not banner.is_showing(), "the arrival readout hides after its hold")

	# A second arrival in the same zone this session: no second readout.
	var entered_a2: bool = zm.entity_enter_zone(body, zm.get_zone(ZONE_A))
	await process_frame
	_check(entered_a2 and not banner.is_showing(),
		"a second arrival in the same zone this session does not raise the readout again")

	# A new zone: its own title and first-sight line.
	var entered_b: bool = zm.entity_enter_zone(body, zm.get_zone(ZONE_B))
	await process_frame
	_check(entered_b and banner.is_showing() and banner.current_key() == ZONE_B,
		"arriving in a new zone raises its readout", banner.current_key())
	_check(banner._title.text == str(lore_b.get("title", "")) and banner._sub.text == str(lore_b.get("first_sight", "")),
		"the new zone's readout carries its own title and first-sight line",
		"%s / %s" % [banner._title.text, banner._sub.text])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame
	var visited: Array = zm.visited_zone_ids(PLAYER_ID)
	_check(visited == [ZONE_A, ZONE_B],
		"the session ledger lists the walked zones in visit order", str(visited))

	# --- C. THE ALMANAC AND THE CODEX AGREE ---------------------------------
	var sign_svc = root.get_node_or_null("SignService")
	var acts_svc = root.get_node_or_null("ActsService")
	if sign_svc != null and sign_svc.has_method("ensure_initialized"):
		sign_svc.ensure_initialized()
	if acts_svc != null and acts_svc.has_method("ensure_initialized"):
		acts_svc.ensure_initialized()
	var chronicle: Control = load("res://ui/components/chronicle_ui.gd").new()
	chronicle.name = "LoreReaderChronicle"
	root.add_child(chronicle)
	await _frames(2)
	chronicle.open(PLAYER_ID)
	await _frames(2)
	var labels: Array = []
	_collect_labels(chronicle._sections, labels)
	_check(labels.has("Places You Have Walked"), "the Chronicle lists the places you have walked")
	_check(labels.has("%s [seen]" % str(lore_a.get("title", ""))) and labels.has("%s [seen]" % str(lore_b.get("title", ""))),
		"the Chronicle lists both walked places by their lore titles with the seen mark")

	var codex_path := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir().path_join("src/data/godot_data.json")
	var codex_raw := FileAccess.get_file_as_string(codex_path)
	var parsed: Variant = JSON.parse_string(codex_raw)
	_check(parsed is Dictionary, "the Codex mirror parses", codex_path)
	var codex: Dictionary = parsed if parsed is Dictionary else {}
	for zid in [ZONE_A, ZONE_B]:
		var game_row: Dictionary = ds.get_lore_for_zone(zid)
		var codex_row: Dictionary = _codex_lore(codex, zid)
		var mismatched: Array = []
		for field in LORE_FIELDS:
			if str(game_row.get(field, "")) != str(codex_row.get(field, "")):
				mismatched.append(field)
		_check(codex_row.size() > 0 and mismatched.is_empty(),
			"the game and the Codex carry the same strings for %s" % zid, str(mismatched))
		var absent: Array = []
		for field in PROSE_FIELDS:
			var text := str(codex_row.get(field, ""))
			if text != "" and not labels.has(text):
				absent.append(field)
		_check(codex_row.size() > 0 and absent.is_empty(),
			"the Chronicle shows the Codex's full text for %s" % zid, str(absent))

	# Negative control: an unwalked place is not in the Places list.
	var unwalked: Dictionary = ds.get_lore_for_zone("zone_sun_pans")
	_check(not unwalked.is_empty() and not labels.has(str(unwalked.get("title", ""))),
		"negative control: an unwalked place is not listed in the Chronicle")

	# --- CLEANUP ------------------------------------------------------------
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(PLAYER_ID)
	chronicle.queue_free()
	layer.queue_free()
	body.queue_free()
	await _frames(2)
	_finish()


func _finish() -> void:
	print("--- WORLD LORE READER RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
