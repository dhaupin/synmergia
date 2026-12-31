# test_world_lore_receipt.gd - THE WORLD LORE RECEIPT (T123):
#
#   A. THE LORE TABLE: every existing zone has one authored lore row in the
#      world content family, with a stable id (lore_<zone_id>), a real zone
#      wiring (zone_id resolves through DataService.get_zone), and all five
#      prose fields (overview, people, first_sight, history, hook) plus title.
#      Counts per record and per zone are pinned, and the copy is ASCII and
#      keeps the no-technology voice.
#   B. THE TREES: the three remaining short capital vendor trees grew one
#      second-tier pass (armory, master trainer, strand keeper -> 8 nodes each).
#   C. THE HERALD DEEP DEED: the Herald's deeper answers (nodes 1 and 2) change
#      while the local player holds a sealed deed and return to the authored
#      lines when the deed is gone.
#
# Receipt-lore: script-mode law -- records read through DataService, dialogue
# through DialogService, the deed sealed through the real HousingService door.
extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const DictStore = preload("res://adapters/persistence/dict_store.gd")

## A local body for the deed receipt: the housing door and DialogService both
## need a local player entity id (and the purse needs gold + gold_changed).
class DeedBody:
	extends Node
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0


## The 19 zones that exist today and their authored lore ids / titles.
const LORE_PINS := {
	"zone_starter_plains": ["lore_zone_starter_plains", "Meadowhaven"],
	"zone_village_center": ["lore_zone_village_center", "Haven"],
	"zone_forest_meadow": ["lore_zone_forest_meadow", "Gloamwood Meadow"],
	"zone_dark_highlands": ["lore_zone_dark_highlands", "Dark Highlands"],
	"zone_sun_pans": ["lore_zone_sun_pans", "The Sun Pans"],
	"zone_sundered_sea": ["lore_zone_sundered_sea", "Sundered Sea"],
	"zone_gull_island": ["lore_zone_gull_island", "Gull Island"],
	"zone_nexus_central": ["lore_zone_nexus_central", "Nexus Central"],
	"zone_royale_valley": ["lore_zone_royale_valley", "The Sundered Valley"],
	"zone_biome_badlands_arch": ["lore_zone_biome_badlands_arch", "The Emberreach Arch"],
	"zone_biome_jungle_shrine": ["lore_zone_biome_jungle_shrine", "The Verdant Shrine"],
	"zone_biome_savanna_totem": ["lore_zone_biome_savanna_totem", "The Golden Veldt Totem"],
	"zone_biome_taiga_stela": ["lore_zone_biome_taiga_stela", "The Frostpine Stela"],
	"zone_biome_tundra_cairn": ["lore_zone_biome_tundra_cairn", "The Pale Cairn"],
	"zone_biome_swamp_causeway": ["lore_zone_biome_swamp_causeway", "The Drowned Causeway"],
	"zone_dungeon_forest_depths": ["lore_zone_dungeon_forest_depths", "Gloamwood Depths"],
	"zone_dungeon_sunken_vault": ["lore_zone_dungeon_sunken_vault", "The Sunken Vault"],
	"zone_arena_sandpit": ["lore_zone_arena_sandpit", "Haven Sandpit"],
	"zone_arena_coliseum": ["lore_zone_arena_coliseum", "Haven Coliseum"],
	"zone_deep_root_camp": ["lore_zone_deep_root_camp", "The Root Camp"],
}

## The 8 BiomeBand records (T125) that are standable places too: the moon's
## three bands and the underworld's five outer bands.
const BAND_PINS := {
	"biome_moon_regolith": ["lore_biome_moon_regolith", "The Regolith"],
	"biome_moon_crater": ["lore_biome_moon_crater", "The Crater"],
	"biome_moon_rim": ["lore_biome_moon_rim", "The Rim"],
	"biome_underworld_crag_ring": ["lore_biome_underworld_crag_ring", "The Crag Ring"],
	"biome_underworld_dead_grove": ["lore_biome_underworld_dead_grove", "The Dead Grove"],
	"biome_underworld_mycelium_field": ["lore_biome_underworld_mycelium_field", "The Mycelium Field"],
	"biome_underworld_stalagmite_runs": ["lore_biome_underworld_stalagmite_runs", "The Stalagmite Runs"],
	"biome_underworld_odd_grasses": ["lore_biome_underworld_odd_grasses", "The Dark Meadow"],
}

## Rows carried by each record in the world content family.
const LORE_PER_RECORD := {
	"main": 17,
	"moon": 3,
	"underworld": 6,
	"zone_arena_sandpit": 1,
	"zone_arena_coliseum": 1,
}
const LORE_TOTAL := 28
const LORE_FIELDS := ["title", "overview", "people", "first_sight", "history", "hook"]
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const TREE_NODES := {
	"armory_capital_intro": 8,
	"master_trainer_intro": 8,
	"strand_keeper_greeting": 10,
}
const HERALD_BASE_N1 := "A ledger that happens to be made of stone. Steed deeds and degree stakes are sealed at this pillar - proof you did the thing, not a promise that you will. The sigils the webhook armor delivers go out from here. Never bartered. Never buried."
const HERALD_BASE_N2 := "The Concord keeps attention, not verdicts. A clean sheet is a record too - we file those the same as the rest. If you want meaning, wait for the lock to come back. If you want a record, do the work and I will write it down."
const HERALD_DEEP_N1 := "A ledger that happens to be made of stone. Steed deeds and degree stakes are sealed at this pillar, and your Hearthstone Meadow deed sits on the page by the market road. Proof you did the thing, not a promise that you will."
const HERALD_DEEP_N2 := "The Concord keeps attention, not verdicts. Your name on the Hearthstone Meadow page means I will read that page first when you come back with the next thing worth writing. A deed is a record of staying; we file it the same as the rest."

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 127:
			return false
	return true


func _voice_hits(s: String) -> Array:
	var low := " " + s.to_lower() + " "
	var hits: Array = []
	for tok in VOICE_FORBIDDEN:
		if low.find(tok) >= 0:
			hits.append(tok.strip_edges())
	return hits


func _run() -> void:
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	_check(ds != null, "DataService autoload present")
	_check(dlg != null, "DialogService autoload present")
	if ds == null or dlg == null:
		_finish()
		return

	# --- A. THE LORE TABLE ---------------------------------------------------
	ds.load_zones()
	var records: Array = ds.get_all_world_content()
	var total := 0
	var by_record: Dictionary = {}
	var rows_by_zone: Dictionary = {}
	var rows_by_band: Dictionary = {}
	var bad_id: Array = []
	var bad_wire: Array = []
	var bad_title: Array = []
	var bad_fields: Array = []
	var bad_copy: Array = []
	var bad_voice: Array = []
	var seen_ids: Dictionary = {}
	for rec in records:
		var rid := str(rec.id)
		var plan: Array = rec.lore_plan()
		by_record[rid] = plan.size()
		total += plan.size()
		for row in plan:
			var lid := str(row["id"])
			var zid := str(row["zone_id"])
			var bid := str(row["band_id"])
			if (zid == "") == (bid == ""):
				bad_id.append("%s/%s scope" % [rid, lid])
			var scope_id := zid if zid != "" else bid
			if lid != "lore_" + scope_id or seen_ids.has(lid):
				bad_id.append("%s/%s" % [rid, lid])
			seen_ids[lid] = true
			if zid != "":
				if not rows_by_zone.has(zid):
					rows_by_zone[zid] = []
				(rows_by_zone[zid] as Array).append(row)
				# wired to a real zone both ways: the zone record resolves, and the
				# row is reachable through the record's own lookup.
				if ds.get_zone(zid) == null or str(rec.lore_for_zone(zid).get("id", "")) != lid:
					bad_wire.append("%s -> %s" % [lid, zid])
			var want: Array = LORE_PINS.get(zid, []) if zid != "" else BAND_PINS.get(bid, [])
			if want.is_empty() or lid != want[0] or str(row["title"]) != want[1]:
				bad_title.append("%s (%s)" % [lid, str(row["title"])])
			if bid != "":
				if not rows_by_band.has(bid):
					rows_by_band[bid] = []
				(rows_by_band[bid] as Array).append(row)
				var band_rec = load("res://data/biomes/%s.tres" % bid)
				# wired to a real band record both ways: the BiomeBand resolves and
				# the row is reachable through the record's own band lookup.
				if band_rec == null or str(band_rec.id) != bid \
						or str(rec.lore_for_band(bid).get("id", "")) != lid:
					bad_wire.append("%s -> %s" % [lid, bid])
			for field in LORE_FIELDS:
				var val := str(row.get(field, "")).strip_edges()
				var too_short: bool = val.length() < 20 and field != "title"
				if val == "" or too_short or not _ascii(val):
					bad_fields.append("%s.%s" % [lid, field])
				var vh: Array = _voice_hits(val)
				if not vh.is_empty():
					bad_voice.append("%s.%s %s" % [lid, field, str(vh)])
			if not _ascii(lid):
				bad_copy.append(lid)
	_check(total == LORE_TOTAL, "world lore total is %d rows" % LORE_TOTAL)
	_check(by_record == LORE_PER_RECORD, "lore per record is pinned: %s" % str(by_record))
	var missing_places: Array = []
	var extra_places: Array = []
	for zid in LORE_PINS:
		if not rows_by_zone.has(zid):
			missing_places.append(zid)
		elif (rows_by_zone[zid] as Array).size() != 1:
			extra_places.append("%s x%d" % [zid, (rows_by_zone[zid] as Array).size()])
	for zid in rows_by_zone:
		if not LORE_PINS.has(zid):
			extra_places.append("unknown zone %s" % zid)
	for bid in BAND_PINS:
		if not rows_by_band.has(bid):
			missing_places.append(bid)
		elif (rows_by_band[bid] as Array).size() != 1:
			extra_places.append("%s x%d" % [bid, (rows_by_band[bid] as Array).size()])
	for bid in rows_by_band:
		if not BAND_PINS.has(bid):
			extra_places.append("unknown band %s" % bid)
	_check(missing_places.is_empty() and extra_places.is_empty(),
		"every existing zone and band has exactly one lore row (%d zones + %d bands)" % [LORE_PINS.size(), BAND_PINS.size()])
	if not missing_places.is_empty() or not extra_places.is_empty():
		print("    missing=%s extra=%s" % [str(missing_places), str(extra_places)])
	_check(bad_id.is_empty() and bad_copy.is_empty(),
		"lore ids are lore_<place_id>, unique and ASCII: %s" % str(bad_id + bad_copy))
	_check(bad_wire.is_empty(),
		"every lore row is wired to a real zone or band record: %s" % str(bad_wire))
	_check(bad_title.is_empty(),
		"every lore id and title matches its place pin: %s" % str(bad_title))
	_check(bad_fields.is_empty(),
		"every lore row fills all five prose fields (title, overview, people, first_sight, history, hook): %s" % str(bad_fields))
	_check(bad_voice.is_empty(),
		"every lore row keeps the no-technology voice: %s" % str(bad_voice))
	# Negative control: a generated id for a non-existent place is not in the pins.
	_check(not LORE_PINS.has("zone_new_thing") and ds.get_zone("zone_new_thing") == null
		and not BAND_PINS.has("biome_new_thing") and not ResourceLoader.exists("res://data/biomes/biome_new_thing.tres"),
		"negative control: an invented zone or band is not in the lore pins")

	# --- B. THE THREE TREES --------------------------------------------------
	for tree_id in TREE_NODES:
		var tree = dlg.get_dialogue(str(tree_id))
		_check(tree != null and tree.nodes.size() == int(TREE_NODES[tree_id]),
			"%s has %d nodes" % [str(tree_id), int(TREE_NODES[tree_id])])

	# --- C. THE HERALD DEEP DEED --------------------------------------------
	dlg.set_weather_band_override("clear")
	dlg.set_weather_event_override("")
	var pm = root.get_node_or_null("PlayerManager")
	var body := DeedBody.new()
	body.entity_id = "lore_herald_deed_owner"
	body.display_name = "Deed Holder"
	body.name = "LoreHeraldDeedBody"
	root.add_child(body)
	var Svc = load("res://core/services/housing_service.gd")
	var house_svc = Svc.new()
	house_svc.name = "LoreHeraldDeedHousingSvc"
	root.add_child(house_svc)
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	house_svc.clear_test_state()
	house_svc._ensure_catalog()
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(body)
	# No deed: both deep answers keep their authored text.
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var base_n1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(1)
	var base_n2 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(base_n1 == HERALD_BASE_N1, "the Herald's first deep answer keeps its authored line with no deed")
	_check(base_n2 == HERALD_BASE_N2, "the Herald's second deep answer keeps its authored line with no deed")
	body.gold = 9000
	var bought: Dictionary = house_svc.buy_plot(body, "plot_hearthstone_meadow")
	_check(bool(bought.get("ok", false)), "the housing door seals the Hearthstone Meadow deed")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var deep_n1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(1)
	var deep_n2 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(deep_n1 == HERALD_DEEP_N1 and deep_n1 != base_n1,
		"the Herald's first deep answer changes on a held deed")
	_check(deep_n2 == HERALD_DEEP_N2 and deep_n2 != base_n2,
		"the Herald's second deep answer changes on a held deed")
	# Deed lost: both answers return to the authored lines.
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var lost_n1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(1)
	var lost_n2 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(lost_n1 == base_n1 and lost_n2 == base_n2,
		"the Herald's deep answers fall back when the deed is gone")
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(null)
	house_svc.queue_free()
	body.queue_free()
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.reset_talk_memory()
	_finish()


func _finish() -> void:
	print("--- WORLD LORE RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
