# test_world_place_stories.gd - THE PLACE STORIES RECEIPT (T151 + T152 + T153 + T154):
#
#   A. LORE BEATS: fourteen beats cover the seven standable places, each place
#      with two voices on different trees and nodes, 2 to 4 lines, about a
#      place that exists as real data. Round 17 (T151) added four:
#        Deep Warden (deep_warden_greeting node 12) -> Gloamwood Depths
#        Village Elder (village_elder_greeting node 10) -> Haven Coliseum
#        Concord Herald (concord_herald_intro node 5) -> The Sundered Valley
#        Mag the Salvor (sundered_salvor_talk node 11) -> The Sunken Vault
#      Round 18 (T152) added two voices for each of the three places that were
#      still unnamed:
#        Deep Warden (deep_warden_greeting node 13) + Herbalist
#          (village_herbalist_intro node 13) -> Root Camp
#        Old Brack + Tidewright -> Gull Island (moved in round 19)
#        Concord Herald + Strand Keeper -> Dark Highlands (moved in round 19)
#      Round 19 (T153): Gull Island and Dark Highlands now each have two
#      resident NPCs standing in the zone, with the round 18 beats moved onto
#      their trees (gull_moor_keeper_talk, gull_cairn_watcher_talk,
#      highlands_gateward_talk, highlands_stair_keeper_talk), and each round 17
#      place gets a second voice on a different tree:
#        Herbalist (village_herbalist_intro node 14) -> Gloamwood Depths
#        Village Smithy (blacksmith_village_intro node 10) -> Haven Coliseum
#        Strand Keeper (strand_keeper_greeting node 8) -> The Sundered Valley
#        Village Banker (village_banker_intro node 8) -> The Sunken Vault
#      Each node carries `place_id` naming its ZoneData record. The node
#      resolves from node 0 at runtime, the ZoneData record exists, its
#      world_content lore row exists and names the same place, and the
#      DataService.get_place_detail() clause is a true trimmed part of that
#      row's overview. Existing hint nodes and choices stay in place.
#   B. THE GRAPH EDGE: relations.json declares the optional nested edge
#      `dialogues.nodes.place_id -> zones/biomes` (following the
#      dialogue_variants.lore_zone pattern), has 0 baselines, and each of the
#      fourteen beats holds a place_id that resolves to a real zone (the
#      codex graph test pins the built links).
#   C. THE CALLBACK, ONCE, WITH DETAIL: all seven hint_return "arrived"
#      callbacks (Deep Warden, Village Elder, Concord Herald, Old Brack,
#      Haven Jeweler, Mag, Haven Tidewright) fire once per choice and then
#      greet again. Each carries {hinted_detail} filled from the arrived
#      place's own lore row, so every walk-next speaker names a true detail.
#   D. UNTOUCHED: the round 16 alternates (variant_*_next_place_b) and the six
#      T138 hint rows keep their priority, visit ordinal, placeholders and
#      node wiring.
#      Round 20 (T154) adds four single-voice place stories: Shrine Keeper ->
#      The Verdant Shrine, Veldt Herder -> The Golden Veldt Totem, Stela
#      Trapper -> The Frostpine Stela, and High Tarn Stair Keeper -> The Pale
#      Cairn. The four round 19 residents also gain the walk-next hint: a
#      Where should I walk next choice, own-voice some/none rows on node 2,
#      and a hint_return arrived callback on node 0 at priority 3 that names
#      {hinted_place} and its true {hinted_detail}, firing once per choice.
#      Round 21 (T155) finishes the last eight lore places: four new local
#      residents (Haven Hull Keeper, Meadowhaven Fieldward, Gloamwood
#      Woodcutter, Wreck Diver), Veldt Herder -> The Emberreach Arch, Old
#      Brack -> The Sun Pans, Concord Herald -> Nexus Central, and Haven Hull
#      Keeper -> Haven Sandpit. The five new resident hint speakers get the
#      same some/none rows and arrived callback. All 19 lore places with a
#      zone story row now have one or two own-voice beats (26 beats).
#   E. PLACED NPC SEATS AND RESIDENT REACHABILITY: every main-world offering
#      NPC record resolves to a zone with a seat frame, is placed by the real
#      SpawnService offering sweep on bind_point + spawn_offset around the
#      zone seat direction (the waypoint landing law), stands inside its own
#      zone disc within a 40 m walk of the landing, is booked in its authored
#      zone, and a real player body walked from the landing reaches it. Each
#      resident story speaker resolves as a real NPC record in that zone's
#      npcs list, opens its dialogue through on_interact, and tells its exact
#      place story.
#
# Receipt-lore: script-mode law -- real DataService, real DialogService, real
# ZoneManager visit ledger, real player body.
extends SceneTree

const PLAYER_ID := "place_stories_probe"
const FIRST_PLACE_ID := "zone_starter_plains"
const FIRST_PLACE_TITLE := "Meadowhaven"
const HINT_CHOICE := "Where should I walk next?"
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const ZoneSpawnerRef = preload("res://core/world/zone_spawner.gd")
const INTERACT_REACH := 12.0  # UIPanel.DEFAULT_MAX_INTERACT_DISTANCE
const BEATS := [
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 12, "from": 0,
		"choice": "What grows under the Gloamwood?", "place_id": "zone_dungeon_forest_depths",
		"place_title": "Gloamwood Depths", "words": ["roots", "cavern"]},
	{"tree": "village_elder_greeting", "speaker": "Village Elder", "node": 10, "from": 0,
		"choice": "What is the ring of stone at Haven's edge?", "place_id": "zone_arena_coliseum",
		"place_title": "Haven Coliseum", "words": ["marshals", "bouts"]},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 5, "from": 0,
		"choice": "What does the Concord keep of the Sundered Valley?", "place_id": "zone_royale_valley",
		"place_title": "The Sundered Valley", "words": ["sealed", "marshals"]},
	{"tree": "sundered_salvor_talk", "speaker": "Mag", "node": 11, "from": 0,
		"choice": "What lies under the old coast road?", "place_id": "zone_dungeon_sunken_vault",
		"place_title": "The Sunken Vault", "words": ["flooded", "ledger"]},
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 13, "from": 0,
		"choice": "What is the Root Camp?", "place_id": "zone_deep_root_camp",
		"place_title": "The Root Camp", "words": ["strata-lit", "hearth", "tides"]},
	{"tree": "village_herbalist_intro", "speaker": "Herbalist", "node": 13, "from": 0,
		"choice": "What do you know of the Root Camp?", "place_id": "zone_deep_root_camp",
		"place_title": "The Root Camp", "words": ["strata-lit", "hearth", "Warden"]},
	{"tree": "gull_moor_keeper_talk", "speaker": "Moor Keeper", "node": 1, "from": 0,
		"choice": "What is Gull Island?", "place_id": "zone_gull_island",
		"place_title": "Gull Island", "words": ["volcanic", "basalt", "moor pin"]},
	{"tree": "gull_cairn_watcher_talk", "speaker": "Cairn Watcher", "node": 1, "from": 0,
		"choice": "What is Gull Island?", "place_id": "zone_gull_island",
		"place_title": "Gull Island", "words": ["volcanic", "basalt", "highest cairn"]},
	{"tree": "highlands_gateward_talk", "speaker": "Highlands Gateward", "node": 1, "from": 0,
		"choice": "Tell me about the Dark Highlands.", "place_id": "zone_dark_highlands",
		"place_title": "Dark Highlands", "words": ["cairn-marked", "Akkan", "Convergence"]},
	{"tree": "highlands_stair_keeper_talk", "speaker": "High Tarn Stair Keeper", "node": 1, "from": 0,
		"choice": "Tell me about the Dark Highlands.", "place_id": "zone_dark_highlands",
		"place_title": "Dark Highlands", "words": ["Horde's shield", "High Tarn", "Convergence"]},
	{"tree": "village_herbalist_intro", "speaker": "Herbalist", "node": 14, "from": 0,
		"choice": "What grows beneath the Gloamwood?", "place_id": "zone_dungeon_forest_depths",
		"place_title": "Gloamwood Depths", "words": ["fungus", "sealed chamber", "keepers"]},
	{"tree": "strand_keeper_greeting", "speaker": "Strand Keeper", "node": 9, "from": 0,
		"choice": "What does the ledger say of the Haven Coliseum?", "place_id": "zone_arena_coliseum",
		"place_title": "Haven Coliseum", "words": ["reclaimed arena", "twelve fighters", "unbroken sky"]},
	{"tree": "strand_keeper_greeting", "speaker": "Strand Keeper", "node": 8, "from": 0,
		"choice": "What does the ledger say of the Sundered Valley?", "place_id": "zone_royale_valley",
		"place_title": "The Sundered Valley", "words": ["boundary stones", "thirty", "last war"]},
	{"tree": "village_banker_intro", "speaker": "Village Banker", "node": 8, "from": 0,
		"choice": "What lies under the old coast road?", "place_id": "zone_dungeon_sunken_vault",
		"place_title": "The Sunken Vault", "words": ["ledger", "drowned clerks", "never collected"]},
	{"tree": "jungle_shrine_keeper_talk", "speaker": "Shrine Keeper", "node": 1, "from": 0,
		"choice": "What is the Verdant Shrine?", "place_id": "zone_biome_jungle_shrine",
		"place_title": "The Verdant Shrine", "words": ["raised", "never been abandoned", "cut stones"]},
	{"tree": "savanna_veldt_herder_talk", "speaker": "Veldt Herder", "node": 1, "from": 0,
		"choice": "What is the Golden Veldt Totem?", "place_id": "zone_biome_savanna_totem",
		"place_title": "The Golden Veldt Totem", "words": ["carved", "rate book", "rings"]},
	{"tree": "taiga_stela_trapper_talk", "speaker": "Stela Trapper", "node": 1, "from": 0,
		"choice": "What is the Frostpine Stela?", "place_id": "zone_biome_taiga_stela",
		"place_title": "The Frostpine Stela", "words": ["snowline was lower", "old boundary", "pebbles"]},
	{"tree": "highlands_stair_keeper_talk", "speaker": "High Tarn Stair Keeper", "node": 3, "from": 0,
		"choice": "What is the Pale Cairn?", "place_id": "zone_biome_tundra_cairn",
		"place_title": "The Pale Cairn", "words": ["stacked stone cairn", "adds one stone", "Akkan"]},
	{"tree": "meadowhaven_fieldward_talk", "speaker": "Meadowhaven Fieldward", "node": 1, "from": 0,
		"choice": "What is Meadowhaven?", "place_id": "zone_starter_plains",
		"place_title": "Meadowhaven", "words": ["village fence", "old roads", "wolf tracks"]},
	{"tree": "haven_hull_keeper_talk", "speaker": "Haven Hull Keeper", "node": 1, "from": 0,
		"choice": "What is Haven?", "place_id": "zone_village_center",
		"place_title": "Haven", "words": ["colossal hull", "doors", "amber windows"]},
	{"tree": "gloamwood_woodcutter_talk", "speaker": "Gloamwood Woodcutter", "node": 1, "from": 0,
		"choice": "What is Gloamwood Meadow?", "place_id": "zone_forest_meadow",
		"place_title": "Gloamwood Meadow", "words": ["misty meadow", "cleared by hand", "grey wolves"]},
	{"tree": "sundered_wreck_diver_talk", "speaker": "Wreck Diver", "node": 1, "from": 0,
		"choice": "What is Sundered Sea?", "place_id": "zone_sundered_sea",
		"place_title": "Sundered Sea", "words": ["strait", "wreck shoal", "ferry bell"]},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 6, "from": 0,
		"choice": "What is Nexus Central?", "place_id": "zone_nexus_central",
		"place_title": "Nexus Central", "words": ["Convergence", "Long Sleep", "conduit"]},
	{"tree": "sundered_ferry_talk", "speaker": "Old Brack", "node": 10, "from": 0,
		"choice": "What are the Sun Pans?", "place_id": "zone_sun_pans",
		"place_title": "The Sun Pans", "words": ["salt-pan", "far country", "salt-cutters"]},
	{"tree": "savanna_veldt_herder_talk", "speaker": "Veldt Herder", "node": 3, "from": 0,
		"choice": "What is the Emberreach Arch?", "place_id": "zone_biome_badlands_arch",
		"place_title": "The Emberreach Arch", "words": ["sandstone", "boundary", "Sun Pans"]},
	{"tree": "haven_hull_keeper_talk", "speaker": "Haven Hull Keeper", "node": 3, "from": 0,
		"choice": "What is the Haven Sandpit?", "place_id": "zone_arena_sandpit",
		"place_title": "Haven Sandpit", "words": ["practice yard", "widened", "marshals"]},
	{"tree": "swamp_causeway_warden_talk", "speaker": "Fen Warden", "node": 1, "from": 0,
		"choice": "What is the Drowned Causeway?", "place_id": "zone_biome_swamp_causeway",
		"place_title": "The Drowned Causeway", "words": ["timber causeway", "reed beds", "waymarker"]},
	{"tree": "emberreach_archward_talk", "speaker": "Archward", "node": 1, "from": 0,
		"choice": "What is the Emberreach Arch?", "place_id": "zone_biome_badlands_arch",
		"place_title": "The Emberreach Arch", "words": ["sandstone", "boundary", "Sun Pans"]},
	{"tree": "tundra_cairn_keeper_talk", "speaker": "Cairn Keeper", "node": 1, "from": 0,
		"choice": "What is the Pale Cairn?", "place_id": "zone_biome_tundra_cairn",
		"place_title": "The Pale Cairn", "words": ["stacked stone cairn", "dark ribbon", "waymark"]},
]
const STANDABLE_PLACES := ["zone_dungeon_forest_depths", "zone_arena_coliseum", "zone_royale_valley",
	"zone_dungeon_sunken_vault", "zone_deep_root_camp", "zone_gull_island", "zone_dark_highlands",
	"zone_biome_badlands_arch", "zone_biome_tundra_cairn"]
const SINGLE_VOICE_PLACES := ["zone_biome_jungle_shrine", "zone_biome_savanna_totem",
	"zone_biome_taiga_stela", "zone_biome_swamp_causeway",
	"zone_starter_plains",
	"zone_village_center", "zone_forest_meadow", "zone_sundered_sea", "zone_nexus_central",
	"zone_sun_pans", "zone_arena_sandpit"]
const RESIDENT_SPEAKERS := [
	{"npc": "npc_gull_moor_keeper", "tree": "gull_moor_keeper_talk", "zone": "zone_gull_island",
		"speaker": "Moor Keeper", "beat_node": 1, "place_id": "zone_gull_island"},
	{"npc": "npc_gull_cairn_watcher", "tree": "gull_cairn_watcher_talk", "zone": "zone_gull_island",
		"speaker": "Cairn Watcher", "beat_node": 1, "place_id": "zone_gull_island"},
	{"npc": "npc_highlands_gateward", "tree": "highlands_gateward_talk", "zone": "zone_dark_highlands",
		"speaker": "Highlands Gateward", "beat_node": 1, "place_id": "zone_dark_highlands"},
	{"npc": "npc_highlands_stair_keeper", "tree": "highlands_stair_keeper_talk", "zone": "zone_dark_highlands",
		"speaker": "High Tarn Stair Keeper", "beat_node": 1, "place_id": "zone_dark_highlands"},
	{"npc": "npc_highlands_stair_keeper", "tree": "highlands_stair_keeper_talk", "zone": "zone_dark_highlands",
		"speaker": "High Tarn Stair Keeper", "beat_node": 3, "place_id": "zone_biome_tundra_cairn"},
	{"npc": "npc_jungle_shrine_keeper", "tree": "jungle_shrine_keeper_talk", "zone": "zone_biome_jungle_shrine",
		"speaker": "Shrine Keeper", "beat_node": 1, "place_id": "zone_biome_jungle_shrine"},
	{"npc": "npc_savanna_veldt_herder", "tree": "savanna_veldt_herder_talk", "zone": "zone_biome_savanna_totem",
		"speaker": "Veldt Herder", "beat_node": 1, "place_id": "zone_biome_savanna_totem"},
	{"npc": "npc_taiga_stela_trapper", "tree": "taiga_stela_trapper_talk", "zone": "zone_biome_taiga_stela",
		"speaker": "Stela Trapper", "beat_node": 1, "place_id": "zone_biome_taiga_stela"},
	{"npc": "npc_swamp_causeway_warden", "tree": "swamp_causeway_warden_talk", "zone": "zone_biome_swamp_causeway",
		"speaker": "Fen Warden", "beat_node": 1, "place_id": "zone_biome_swamp_causeway"},
	{"npc": "npc_haven_hull_keeper", "tree": "haven_hull_keeper_talk", "zone": "zone_village_center",
		"speaker": "Haven Hull Keeper", "beat_node": 1, "place_id": "zone_village_center"},
	{"npc": "npc_meadowhaven_fieldward", "tree": "meadowhaven_fieldward_talk", "zone": "zone_starter_plains",
		"speaker": "Meadowhaven Fieldward", "beat_node": 1, "place_id": "zone_starter_plains"},
	{"npc": "npc_gloamwood_woodcutter", "tree": "gloamwood_woodcutter_talk", "zone": "zone_forest_meadow",
		"speaker": "Gloamwood Woodcutter", "beat_node": 1, "place_id": "zone_forest_meadow"},
	{"npc": "npc_sundered_wreck_diver", "tree": "sundered_wreck_diver_talk", "zone": "zone_sundered_sea",
		"speaker": "Wreck Diver", "beat_node": 1, "place_id": "zone_sundered_sea"},
	{"npc": "npc_concord_herald", "tree": "concord_herald_intro", "zone": "zone_nexus_central",
		"speaker": "Concord Herald", "beat_node": 6, "place_id": "zone_nexus_central"},
	{"npc": "npc_ferryman_sundered", "tree": "sundered_ferry_talk", "zone": "zone_sundered_sea",
		"speaker": "Old Brack", "beat_node": 10, "place_id": "zone_sun_pans"},
	{"npc": "npc_savanna_veldt_herder", "tree": "savanna_veldt_herder_talk", "zone": "zone_biome_savanna_totem",
		"speaker": "Veldt Herder", "beat_node": 3, "place_id": "zone_biome_badlands_arch"},
	{"npc": "npc_haven_hull_keeper", "tree": "haven_hull_keeper_talk", "zone": "zone_village_center",
		"speaker": "Haven Hull Keeper", "beat_node": 3, "place_id": "zone_arena_sandpit"},
	{"npc": "npc_emberreach_archward", "tree": "emberreach_archward_talk", "zone": "zone_biome_badlands_arch",
		"speaker": "Archward", "beat_node": 1, "place_id": "zone_biome_badlands_arch"},
	{"npc": "npc_tundra_cairn_keeper", "tree": "tundra_cairn_keeper_talk", "zone": "zone_biome_tundra_cairn",
		"speaker": "Cairn Keeper", "beat_node": 1, "place_id": "zone_biome_tundra_cairn"},
]
const HINT_SPEAKERS := [
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 11,
		"back": "variant_warden_hint_back", "detail": true},
	{"tree": "village_elder_greeting", "speaker": "Village Elder", "node": 9,
		"back": "variant_elder_hint_back", "detail": true},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 4,
		"back": "variant_herald_hint_back", "detail": true},
	{"tree": "sundered_ferry_talk", "speaker": "Old Brack", "node": 9,
		"back": "variant_ferryman_hint_back", "detail": true},
	{"tree": "jeweler_haven_intro", "speaker": "Haven Jeweler", "node": 5,
		"back": "variant_jeweler_hint_back", "detail": true},
	{"tree": "sundered_salvor_talk", "speaker": "Mag", "node": 9,
		"back": "variant_salvor_hint_back", "detail": true},
	{"tree": "tidewright_fenwick_intro", "speaker": "Haven Tidewright", "node": 5,
		"back": "variant_tidewright_hint_back", "detail": true},
	{"tree": "gull_moor_keeper_talk", "speaker": "Moor Keeper", "node": 2,
		"back": "variant_moor_keeper_hint_back", "detail": true,
		"some": "variant_moor_keeper_next_place", "none": "variant_moor_keeper_next_place_done"},
	{"tree": "gull_cairn_watcher_talk", "speaker": "Cairn Watcher", "node": 2,
		"back": "variant_cairn_watcher_hint_back", "detail": true,
		"some": "variant_cairn_watcher_next_place", "none": "variant_cairn_watcher_next_place_done"},
	{"tree": "highlands_gateward_talk", "speaker": "Highlands Gateward", "node": 2,
		"back": "variant_gateward_hint_back", "detail": true,
		"some": "variant_gateward_next_place", "none": "variant_gateward_next_place_done"},
	{"tree": "highlands_stair_keeper_talk", "speaker": "High Tarn Stair Keeper", "node": 2,
		"back": "variant_stair_keeper_hint_back", "detail": true,
		"some": "variant_stair_keeper_next_place", "none": "variant_stair_keeper_next_place_done"},
	{"tree": "haven_hull_keeper_talk", "speaker": "Haven Hull Keeper", "node": 2,
		"back": "variant_haven_hull_keeper_hint_back", "detail": true,
		"some": "variant_haven_hull_keeper_next_place", "none": "variant_haven_hull_keeper_next_place_done"},
	{"tree": "meadowhaven_fieldward_talk", "speaker": "Meadowhaven Fieldward", "node": 2,
		"back": "variant_meadowhaven_fieldward_hint_back", "detail": true,
		"some": "variant_meadowhaven_fieldward_next_place", "none": "variant_meadowhaven_fieldward_next_place_done"},
	{"tree": "gloamwood_woodcutter_talk", "speaker": "Gloamwood Woodcutter", "node": 2,
		"back": "variant_gloamwood_woodcutter_hint_back", "detail": true,
		"some": "variant_gloamwood_woodcutter_next_place", "none": "variant_gloamwood_woodcutter_next_place_done"},
	{"tree": "sundered_wreck_diver_talk", "speaker": "Wreck Diver", "node": 2,
		"back": "variant_wreck_diver_hint_back", "detail": true,
		"some": "variant_wreck_diver_next_place", "none": "variant_wreck_diver_next_place_done"},
	{"tree": "savanna_veldt_herder_talk", "speaker": "Veldt Herder", "node": 2,
		"back": "variant_veldt_herder_hint_back", "detail": true,
		"some": "variant_veldt_herder_next_place", "none": "variant_veldt_herder_next_place_done"},
]
const ROUND16_ALTERNATES := [
	{"rid": "variant_warden_next_place_b", "tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 11},
	{"rid": "variant_elder_next_place_b", "tree": "village_elder_greeting", "speaker": "Village Elder", "node": 9},
	{"rid": "variant_herald_next_place_b", "tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 4},
]
const T138_HINT_ROWS := [
	{"rid": "variant_warden_next_place", "node": 11, "state": "some"},
	{"rid": "variant_warden_next_place_done", "node": 11, "state": "none"},
	{"rid": "variant_elder_next_place", "node": 9, "state": "some"},
	{"rid": "variant_elder_next_place_done", "node": 9, "state": "none"},
	{"rid": "variant_herald_next_place", "node": 4, "state": "some"},
	{"rid": "variant_herald_next_place_done", "node": 4, "state": "none"},
]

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


func _ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 127:
			return false
	return true


func _voice_hits(desc: String) -> Array:
	var low := " " + desc.to_lower() + " "
	var hits: Array = []
	for tok in VOICE_FORBIDDEN:
		if low.find(tok) >= 0:
			hits.append(tok.strip_edges())
	return hits


func _sentence_count(s: String) -> int:
	var count := 0
	for i in s.length():
		if s.unicode_at(i) == 46:
			count += 1
	return count


func _reset_limit() -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PLAYER_ID)
	var gate = root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(PLAYER_ID, "qos", "dialogue")


func _start(dlg, tree_id: String) -> bool:
	_reset_limit()
	var tree_res = dlg.get_dialogue(tree_id)
	if tree_res == null:
		return false
	return dlg.start_dialogue(str(tree_res.npc_id), tree_id)


func _choice_index_for(tree_res, node_index: int, label: String) -> int:
	var choices: Array = tree_res.get_choices(node_index)
	for ci in range(choices.size()):
		if str((choices[ci] as Dictionary).get("text", "")) == label:
			return ci
	return -1


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	_check(ds != null and dlg != null and zm != null and pm != null,
		"DataService, DialogService, ZoneManager and PlayerManager present")
	if ds == null or dlg == null or zm == null or pm == null:
		_finish()
		return

	# --- A. LORE BEATS RESOLVE THEIR PLACE RECORDS --------------------------
	var bad_beats: Array = []
	var place_trees := {}
	for spec in BEATS:
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var beat_node := int(spec.node)
		if tree_res == null or beat_node >= tree_res.nodes.size():
			bad_beats.append("%s missing node %d" % [tree, beat_node])
			continue
		var node: Dictionary = tree_res.get_node(beat_node)
		var text := str(node.get("text", ""))
		if str(node.get("speaker", "")) != str(spec.speaker):
			bad_beats.append("%s speaker" % tree)
		if str(node.get("place_id", "")) != str(spec.place_id):
			bad_beats.append("%s place_id" % tree)
		if (node.get("choices", []) as Array).is_empty():
			bad_beats.append("%s no choices" % tree)
		if not _ascii(text) or not _voice_hits(text).is_empty() or text.find("!") >= 0 or text.find("{") >= 0:
			bad_beats.append("%s text/voice" % tree)
		var sentences := _sentence_count(text)
		if sentences < 2 or sentences > 4 or not text.ends_with("."):
			bad_beats.append("%s sentence count %d" % [tree, sentences])
		if text.find(str(spec.place_title)) < 0:
			bad_beats.append("%s does not name the place" % tree)
		for word in spec.words:
			if text.to_lower().find(str(word).to_lower()) < 0:
				bad_beats.append("%s missing '%s'" % [tree, str(word)])
		var zone = ds.get_zone(str(spec.place_id))
		if zone == null or str(zone.display_name) != str(spec.place_title):
			bad_beats.append("%s zone record" % tree)
		var lore: Dictionary = ds.get_lore_for_place(str(spec.place_id))
		var overview := str(lore.get("overview", ""))
		var detail: String = str(ds.get_place_detail(str(spec.place_id)))
		if overview == "" or detail == "":
			bad_beats.append("%s lore/detail empty" % tree)
		elif overview.to_lower().find(detail.to_lower()) < 0 or detail.length() >= overview.length():
			bad_beats.append("%s detail not a trimmed true part of overview" % tree)
		if str(spec.place_id) == str(spec.tree):
			bad_beats.append("%s place_id is a tree" % tree)
		if not place_trees.has(str(spec.place_id)):
			place_trees[str(spec.place_id)] = []
		(place_trees[str(spec.place_id)] as Array).append("%s@%d" % [tree, beat_node])
		# The beat is reached from the speaker's existing tree at runtime.
		var from_ci := _choice_index_for(tree_res, int(spec.from), str(spec.choice))
		if from_ci < 0:
			bad_beats.append("%s no choice on node %d" % [tree, int(spec.from)])
		else:
			zm.clear_session_visits(PLAYER_ID)
			dlg.reset_talk_memory()
			if not _start(dlg, tree):
				bad_beats.append("%s start failed" % tree)
			else:
				dlg.select_choice(from_ci)
				var cur: Dictionary = dlg.get_current_node()
				if str(cur.get("speaker", "")) != str(spec.speaker) or str(cur.get("text", "")) != text:
					bad_beats.append("%s runtime beat mismatch" % tree)
				dlg.end_dialogue()
		print("  BEAT %s: %s" % [str(spec.speaker), text])
	for pid in STANDABLE_PLACES:
		var entries: Array = place_trees.get(str(pid), [])
		if entries.size() != 2:
			bad_beats.append("%s has %d beats (want 2)" % [str(pid), entries.size()])
		elif str(entries[0]) == str(entries[1]) or str(entries[0]).split("@")[0] == str(entries[1]).split("@")[0]:
			bad_beats.append("%s needs two different trees/nodes" % str(pid))
	for pid in SINGLE_VOICE_PLACES:
		var entries: Array = place_trees.get(str(pid), [])
		if entries.size() != 1:
			bad_beats.append("%s has %d beats (want 1)" % [str(pid), entries.size()])
	if place_trees.size() != STANDABLE_PLACES.size() + SINGLE_VOICE_PLACES.size():
		bad_beats.append("story places %s != expected seven plus thirteen" % str(place_trees.keys()))
	_check(bad_beats.is_empty(),
		"twenty-nine speakers each speak a 2-4 line beat about a real, resolved place record; every two-voice place has two voices in different trees and every single-voice place has one",
		str(bad_beats))

	# --- B. THE GRAPH EDGE --------------------------------------------------
	var edge_ok := false
	var baselines_ok := false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/relations.json"))
	if parsed is Dictionary:
		var decl: Dictionary = parsed
		baselines_ok = (decl.get("baselines", []) as Array).is_empty()
		for e in decl.get("edges", []):
			if str(e.get("family", "")) == "dialogues" and str(e.get("field", "")) == "nodes.place_id":
				var target: Variant = e.get("target", "")
				edge_ok = str(e.get("kind", "")) == "nested" and not bool(e.get("required", true)) \
					and target is Array and (target as Array).has("zones") and (target as Array).has("biomes")
	var resolved_edges: Array = []
	for spec in BEATS:
		var tree_res = dlg.get_dialogue(str(spec.tree))
		if tree_res != null and int(spec.node) < tree_res.nodes.size():
			var pid := str((tree_res.get_node(int(spec.node)) as Dictionary).get("place_id", ""))
			if pid != "" and ds.get_zone(pid) != null:
				resolved_edges.append("%s->%s" % [str(spec.tree), pid])
	_check(edge_ok and baselines_ok and resolved_edges.size() == BEATS.size(),
		"relations.json declares dialogues.nodes.place_id -> zones/biomes and all twenty-nine beats resolve",
		str(resolved_edges))

	# --- Setup the local player body and ledger -----------------------------
	if zm.get_zone(FIRST_PLACE_ID) == null:
		if zm.has_method("load_zones"):
			zm.load_zones()
		if zm.get_zone(FIRST_PLACE_ID) == null:
			zm.register_zone(ds.get_zone(FIRST_PLACE_ID))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Place Stories Probe"
	body.level = 60
	body.name = "PlaceStoriesProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")

	var rows_by_id := {}
	for row in ds.get_all_dialogue_variants():
		rows_by_id[str(row.id)] = row
	var detail_clause: String = str(ds.get_place_detail(FIRST_PLACE_ID))

	# --- E. PLACED NPC SEATS AND RESIDENT REACHABILITY ----------------------
	var ss = root.get_node_or_null("SpawnService")
	_check(ss != null, "SpawnService present")
	var reach_bad: Array = []
	var placed_npcs: Array = []
	for npc in ds.get_all_npcs():
		if npc == null or npc.includes.is_empty():
			continue
		var nzone = ds.get_zone(str(npc.zone_id))
		if nzone == null:
			continue
		var nworld := str(nzone.get("world_id"))
		if not nworld.is_empty() and nworld != "main":
			continue
		placed_npcs.append(npc)
	_check(placed_npcs.size() == 58,
		"fifty-eight offering NPC records belong to main-world zones", "%d records" % placed_npcs.size())
	var resident_specs := {}
	for spec in RESIDENT_SPEAKERS:
		var rid := str(spec.npc)
		if not resident_specs.has(rid):
			resident_specs[rid] = []
		(resident_specs[rid] as Array).append(spec)
	if ss != null:
		if ss.has_method("spawn_all_offering_npcs"):
			ss.spawn_all_offering_npcs()
		await process_frame
		await process_frame
		var radius: float = ZoneSpawnerRef.world_radius()
		for npc in placed_npcs:
			var npc_id := str(npc.id)
			var zone_id := str(npc.zone_id)
			var zone = ds.get_zone(zone_id)
			if zone == null:
				reach_bad.append("%s missing zone %s" % [npc_id, zone_id])
				continue
			if zone.zone_seat_dir.length_squared() <= 0.25:
				reach_bad.append("%s zone %s has no seat frame" % [npc_id, zone_id])
				continue
			var anchor: Vector3 = zone.zone_seat_dir.normalized() * radius
			var seat: Vector3 = ZoneSpawnerRef.planar_to_surface(zone.bind_point + npc.spawn_offset, anchor, radius)
			var landing: Vector3 = ZoneSpawnerRef.planar_to_surface(zone.bind_point, anchor, radius)
			if not zone.contains_surface(seat, radius):
				reach_bad.append("%s seat outside %s disc" % [npc_id, zone_id])
			var walk_m: float = landing.distance_to(seat)
			if walk_m > 40.0:
				reach_bad.append("%s landing walk %.1f m" % [npc_id, walk_m])
			var ent = ss.live_npc(npc_id) if ss != null and ss.has_method("live_npc") else null
			if ent == null or not is_instance_valid(ent):
				reach_bad.append("%s has no live body after sweep" % npc_id)
				continue
			var ent_pos: Vector3 = (ent as Node3D).global_position
			if ent_pos.distance_to(seat) > 0.5:
				reach_bad.append("%s body %.2f m from seat" % [npc_id, ent_pos.distance_to(seat)])
			if str(zm.get_entity_zone_id(ent)) != zone_id:
				reach_bad.append("%s booked as %s" % [npc_id, str(zm.get_entity_zone_id(ent))])
			# Walk the real player body from the waypoint landing to the body.
			body.global_position = landing
			var steps := 0
			while body.global_position.distance_to(ent_pos) > 1.5 and steps < 400:
				var gap: Vector3 = ent_pos - body.global_position
				var step: float = minf(1.0, gap.length())
				body.global_position = body.global_position + gap.normalized() * step
				steps += 1
			var gap_m: float = body.global_position.distance_to(ent_pos)
			if gap_m > 1.5 or gap_m > INTERACT_REACH:
				reach_bad.append("%s unreachable, gap %.2f m" % [npc_id, gap_m])
				continue
			for spec in resident_specs.get(npc_id, []):
				var tree_id := str(spec.tree)
				var zone_spec = ds.get_zone(str(spec.zone))
				if str(npc.zone_id) != str(spec.zone) or zone_spec == null or not (zone_spec.npcs as Array).has(npc_id):
					reach_bad.append("%s missing from %s npcs" % [npc_id, str(spec.zone)])
				var has_talk := false
				for inc in npc.includes:
					if str(inc.get("type", "")) == "dialogue" and str(inc.get("dialogue_id", "")) == tree_id:
						has_talk = true
				if not has_talk:
					reach_bad.append("%s missing dialogue include %s" % [npc_id, tree_id])
				# Press the real interaction door and hear the place story.
				_reset_limit()
				dlg.reset_talk_memory()
				if ent.has_method("on_interact"):
					ent.on_interact(body)
				var cur: Dictionary = dlg.get_current_node()
				var tree_res = dlg.get_dialogue(tree_id)
				if str(cur.get("speaker", "")) != str(spec.speaker) or tree_res == null:
					reach_bad.append("%s interaction did not open %s" % [npc_id, tree_id])
					dlg.end_dialogue()
					continue
				var beat_node := int(spec.beat_node)
				var want_text := str(tree_res.get_node(beat_node).get("text", ""))
				var pick := -1
				for ci in range(tree_res.get_choices(0).size()):
					if int((tree_res.get_choices(0)[ci] as Dictionary).get("next_node", -1)) == beat_node:
						pick = ci
				if pick < 0:
					reach_bad.append("%s no beat choice from node 0 for %s" % [npc_id, tree_id])
				else:
					dlg.select_choice(pick)
					var heard: Dictionary = dlg.get_current_node()
					if str(heard.get("speaker", "")) != str(spec.speaker) or str(heard.get("text", "")) != want_text \
							or str(tree_res.get_node(beat_node).get("place_id", "")) != str(spec.place_id):
						reach_bad.append("%s heard wrong beat %s" % [npc_id, tree_id])
				dlg.end_dialogue()
	_check(ss != null and reach_bad.is_empty(),
		"every placed offering NPC stands inside its zone disc and a real player walked from the landing to it; every resident speaker opens its tree and tells its exact place beat",
		str(reach_bad))

	# --- C. THE CALLBACK, ONCE, WITH DETAIL ---------------------------------
	var call_bad: Array = []
	for spec in HINT_SPEAKERS:
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var back_row = rows_by_id.get(str(spec.back))
		if tree_res == null or back_row == null:
			call_bad.append("%s missing tree/row" % tree)
			continue
		var base_text := str(tree_res.get_node(0).get("text", ""))
		var hint_ci := _choice_index_for(tree_res, 0, HINT_CHOICE)
		if hint_ci < 0:
			call_bad.append("%s no hint choice" % tree)
			continue
		if hint_ci >= 0 and int(spec.node) < tree_res.nodes.size():
			if str(tree_res.get_node(int(spec.node)).get("speaker", "")) != str(spec.speaker):
				call_bad.append("%s hint node moved" % tree)
		var row_text := str(back_row.get("text"))
		var wants_detail := bool(spec.detail)
		if row_text.find("{hinted_place}") < 0:
			call_bad.append("%s no hinted_place" % tree)
		if wants_detail and row_text.find("{hinted_detail}") < 0:
			call_bad.append("%s no hinted_detail" % tree)
		if not wants_detail and row_text.find("{hinted_detail}") >= 0:
			call_bad.append("%s unexpected hinted_detail" % tree)
		zm.clear_session_visits(PLAYER_ID)
		dlg.reset_talk_memory()
		if not _start(dlg, tree) or str(dlg.get_current_node().get("text", "")) != base_text:
			call_bad.append("%s greeting before hint" % tree)
			dlg.end_dialogue()
			continue
		dlg.end_dialogue()
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		dlg.end_dialogue()
		if not _start(dlg, tree) or str(dlg.get_current_node().get("text", "")) != base_text:
			call_bad.append("%s greeting before walk" % tree)
		dlg.end_dialogue()
		zm.note_place_visit(FIRST_PLACE_ID, PLAYER_ID)
		var want_back := str(back_row.resolved_text("", "", FIRST_PLACE_TITLE, detail_clause))
		_start(dlg, tree)
		var back_line := str(dlg.get_current_node().get("text", ""))
		if back_line != want_back or back_line.find(FIRST_PLACE_TITLE) < 0 or back_line.find("{") >= 0 \
				or back_line == base_text:
			call_bad.append("%s callback='%s'" % [tree, back_line.substr(0, 40)])
		if wants_detail:
			if detail_clause == "" or back_line.find(detail_clause) < 0 or back_line.find(" -- " + detail_clause) < 0:
				call_bad.append("%s callback lacks the place detail" % tree)
		dlg.end_dialogue()
		if not dlg.pending_hint_choice(tree).is_empty():
			call_bad.append("%s pending not consumed" % tree)
		_start(dlg, tree)
		if str(dlg.get_current_node().get("text", "")) != base_text:
			call_bad.append("%s callback fired twice" % tree)
		dlg.end_dialogue()
	_check(call_bad.is_empty(),
		"each of the sixteen hint callbacks fires once per choice and names a true detail of the arrived place",
		str(call_bad))
	_check(detail_clause.to_lower().find("wide, quiet meadow") >= 0 and detail_clause.length() < 80,
		"the callback detail clause is a short true part of the arrived place's lore row", detail_clause)

	# The four round 19 residents speak their own some and none hint rows, and
	# the line matches DataService.next_unwalked_hint() for empty and all-walked.
	var hint_bad: Array = []
	for spec in HINT_SPEAKERS:
		if not spec.has("some"):
			continue
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		if tree_res == null:
			hint_bad.append("%s missing tree" % tree)
			continue
		var some_row = rows_by_id.get(str(spec.some))
		var none_row = rows_by_id.get(str(spec.none))
		if some_row == null or none_row == null:
			hint_bad.append("%s missing some/none row" % tree)
			continue
		if str(some_row.get("speaker")) != str(spec.speaker) or str(none_row.get("speaker")) != str(spec.speaker) \
				or str(some_row.get("dialogue_id")) != tree or str(none_row.get("dialogue_id")) != tree \
				or int(some_row.get("node_index")) != int(spec.node) or int(none_row.get("node_index")) != int(spec.node) \
				or int(some_row.get("priority")) != -1 or int(none_row.get("priority")) != -1 \
				or str(some_row.get("next_unwalked")) != "some" or str(none_row.get("next_unwalked")) != "none":
			hint_bad.append("%s some/none wiring" % tree)
		var hint_ci := _choice_index_for(tree_res, 0, HINT_CHOICE)
		if hint_ci < 0:
			hint_bad.append("%s no hint choice" % tree)
			continue
		zm.clear_session_visits(PLAYER_ID)
		dlg.reset_talk_memory()
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var some_line := str(dlg.get_current_node().get("text", ""))
		var want_some := str(ds.next_unwalked_hint(zm.visited_place_ids(PLAYER_ID)))
		if some_line != str(some_row.resolved_text("", want_some)) or some_line.find(want_some) < 0 \
				or some_line.find("Next unwalked: Meadowhaven") < 0:
			hint_bad.append("%s some line '%s'" % [tree, some_line.substr(0, 48)])
		dlg.end_dialogue()
		zm.clear_session_visits(PLAYER_ID)
		for row in ds.get_all_lore():
			var pid := str(row.get("zone_id", ""))
			if pid == "":
				pid = str(row.get("band_id", ""))
			if pid != "":
				zm.note_place_visit(pid, PLAYER_ID)
		dlg.reset_talk_memory()
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var none_line := str(dlg.get_current_node().get("text", ""))
		var want_none := str(ds.next_unwalked_hint(zm.visited_place_ids(PLAYER_ID)))
		if want_none != "Every place here is walked." \
				or none_line != str(none_row.resolved_text("", want_none)) or none_line.find(want_none) < 0:
			hint_bad.append("%s none line '%s'" % [tree, none_line.substr(0, 48)])
		dlg.end_dialogue()
	_check(hint_bad.is_empty(),
		"each resident with own hint rows speaks a some and a none line that equals DataService.next_unwalked_hint()",
		str(hint_bad))

	# --- D. ROUND 16 ALTERNATES AND T138 SIX ROWS UNTOUCHED -----------------
	var old_bad: Array = []
	for spec in ROUND16_ALTERNATES:
		var row = rows_by_id.get(str(spec.rid))
		if row == null:
			old_bad.append("%s missing" % str(spec.rid))
			continue
		if int(row.get("visit_ordinal")) != 1 or int(row.get("priority")) != -1 \
				or str(row.get("next_unwalked")) != "some" \
				or int(row.get("node_index")) != int(spec.node) \
				or str(row.get("speaker")) != str(spec.speaker) \
				or str(row.get("dialogue_id")) != str(spec.tree):
			old_bad.append("%s changed" % str(spec.rid))
	for spec in T138_HINT_ROWS:
		var row = rows_by_id.get(str(spec.rid))
		if row == null:
			old_bad.append("%s missing" % str(spec.rid))
			continue
		if int(row.get("visit_ordinal")) != 0 or int(row.get("priority")) != -1 \
				or str(row.get("next_unwalked")) != str(spec.state) \
				or int(row.get("node_index")) != int(spec.node) \
				or str(row.get("text")).find("{next_unwalked}") < 0:
			old_bad.append("%s changed" % str(spec.rid))
	for spec in HINT_SPEAKERS:
		var tree_res = dlg.get_dialogue(str(spec.tree))
		if tree_res == null or _choice_index_for(tree_res, 0, HINT_CHOICE) < 0:
			old_bad.append("%s hint choice gone" % str(spec.tree))
		elif int(spec.node) >= tree_res.nodes.size() \
				or str(tree_res.get_node(int(spec.node)).get("speaker", "")) != str(spec.speaker):
			old_bad.append("%s hint node gone" % str(spec.tree))
	_check(old_bad.is_empty(),
		"the round 16 alternates and the six T138 hint rows stay untouched; every hint choice and node stays in place",
		str(old_bad))

	# --- CLEANUP ------------------------------------------------------------
	pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(PLAYER_ID)
	dlg.reset_talk_memory()
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")
	body.queue_free()
	await process_frame
	await process_frame
	_finish()


func _finish() -> void:
	print("--- WORLD PLACE STORIES RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
