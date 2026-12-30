# test_world_place_stories.gd - THE PLACE STORIES RECEIPT (T151 + T152 + T153):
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
#   E. RESIDENT REACHABILITY: each new Gull Island / Dark Highlands resident
#      resolves as a real NPC record in that zone's npcs list, is placed by
#      the real SpawnService offering sweep at the zone seat frame, stands on
#      the sphere inside the zone disc within a short walk of the waypoint
#      landing, and a real player body walked to the body opens its dialogue
#      through on_interact and hears the place story.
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
]
const STANDABLE_PLACES := ["zone_dungeon_forest_depths", "zone_arena_coliseum", "zone_royale_valley",
	"zone_dungeon_sunken_vault", "zone_deep_root_camp", "zone_gull_island", "zone_dark_highlands"]
const RESIDENT_SPEAKERS := [
	{"npc": "npc_gull_moor_keeper", "tree": "gull_moor_keeper_talk", "zone": "zone_gull_island",
		"speaker": "Moor Keeper", "beat_node": 1, "place_id": "zone_gull_island"},
	{"npc": "npc_gull_cairn_watcher", "tree": "gull_cairn_watcher_talk", "zone": "zone_gull_island",
		"speaker": "Cairn Watcher", "beat_node": 1, "place_id": "zone_gull_island"},
	{"npc": "npc_highlands_gateward", "tree": "highlands_gateward_talk", "zone": "zone_dark_highlands",
		"speaker": "Highlands Gateward", "beat_node": 1, "place_id": "zone_dark_highlands"},
	{"npc": "npc_highlands_stair_keeper", "tree": "highlands_stair_keeper_talk", "zone": "zone_dark_highlands",
		"speaker": "High Tarn Stair Keeper", "beat_node": 1, "place_id": "zone_dark_highlands"},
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
	if place_trees.size() != STANDABLE_PLACES.size():
		bad_beats.append("story places %s != standable places %s" % [str(place_trees.keys()), str(STANDABLE_PLACES)])
	_check(bad_beats.is_empty(),
		"fourteen speakers each speak a 2-4 line beat about a real, resolved place record; every standable place has two voices in different trees and nodes",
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
		"relations.json declares dialogues.nodes.place_id -> zones/biomes and all fourteen beats resolve",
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

	# --- E. RESIDENT REACHABILITY -------------------------------------------
	var ss = root.get_node_or_null("SpawnService")
	_check(ss != null, "SpawnService present")
	var reach_bad: Array = []
	if ss != null:
		if ss.has_method("spawn_all_offering_npcs"):
			ss.spawn_all_offering_npcs()
		await process_frame
		await process_frame
		var radius: float = ZoneSpawnerRef.world_radius()
		for spec in RESIDENT_SPEAKERS:
			var npc_id := str(spec.npc)
			var tree_id := str(spec.tree)
			var zone_id := str(spec.zone)
			var npc = ds.get_npc(npc_id)
			var zone = ds.get_zone(zone_id)
			if npc == null or zone == null:
				reach_bad.append("%s missing npc/zone record" % npc_id)
				continue
			if str(npc.zone_id) != zone_id or str(npc.get("zone_anchor")) != "zone":
				reach_bad.append("%s wrong zone/anchor" % npc_id)
			if not (zone.npcs as Array).has(npc_id):
				reach_bad.append("%s missing from %s npcs" % [npc_id, zone_id])
			var has_talk := false
			for inc in npc.includes:
				if str(inc.get("type", "")) == "dialogue" and str(inc.get("dialogue_id", "")) == tree_id:
					has_talk = true
			if not has_talk:
				reach_bad.append("%s missing dialogue include %s" % [npc_id, tree_id])
			var anchor: Vector3 = zone.zone_seat_dir.normalized() * radius
			var seat: Vector3 = ZoneSpawnerRef.planar_to_surface(zone.bind_point + npc.spawn_offset, anchor, radius)
			var landing: Vector3 = ZoneSpawnerRef.planar_to_surface(zone.bind_point, anchor, radius)
			if not zone.contains_surface(seat, radius):
				reach_bad.append("%s seat outside its zone disc" % npc_id)
			var walk_m: float = landing.distance_to(seat)
			if walk_m > 40.0:
				reach_bad.append("%s landing walk %.1f m" % [npc_id, walk_m])
			var ent = ss.live_npc(npc_id) if ss.has_method("live_npc") else null
			if ent == null or not is_instance_valid(ent):
				reach_bad.append("%s has no live body after sweep" % npc_id)
				continue
			var ent_pos: Vector3 = (ent as Node3D).global_position
			if ent_pos.distance_to(seat) > 0.5:
				reach_bad.append("%s body %.2f m from seat" % [npc_id, ent_pos.distance_to(seat)])
			if str(zm.get_entity_zone_id(ent)) != zone_id:
				reach_bad.append("%s booked as %s" % [npc_id, str(zm.get_entity_zone_id(ent))])
			# Walk the real player body from the waypoint landing to the speaker.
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
			# Press the real interaction door and hear the place story.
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
				reach_bad.append("%s no beat choice from node 0" % npc_id)
			else:
				dlg.select_choice(pick)
				var heard: Dictionary = dlg.get_current_node()
				if str(heard.get("speaker", "")) != str(spec.speaker) or str(heard.get("text", "")) != want_text \
						or str(tree_res.get_node(beat_node).get("place_id", "")) != str(spec.place_id):
					reach_bad.append("%s heard wrong beat" % npc_id)
			dlg.end_dialogue()
	_check(ss != null and reach_bad.is_empty(),
		"each new resident stands in its zone and a real player walked up and heard the place story",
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
		"each of the seven hint callbacks fires once per choice and names a true detail of the arrived place",
		str(call_bad))
	_check(detail_clause.to_lower().find("wide, quiet meadow") >= 0 and detail_clause.length() < 80,
		"the callback detail clause is a short true part of the arrived place's lore row", detail_clause)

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
