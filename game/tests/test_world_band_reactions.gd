# test_world_band_reactions.gd - THE BAND-REACTIVE LINE AND SEEN MARK RECEIPT (T131):
#
#   A. THE ROWS: every underworld and moon band has its own band-reactive
#      variant row through last_band (five underworld bands on the Deep
#      Warden, three moon bands on the Village Elder). Each names a real band
#      lore row and the speaker's zone, and its text carries {lore_detail}
#      without copying the detail.
#   B. ONLY AFTER THE VISIT: standing in the speaker's zone before the band is
#      walked shows the zone-lore line (or base line). After the shared visit
#      ledger records that band as the last walked place, the same node shows
#      the reactive line, resolved from the band's own overview. Walking a zone
#      afterward or a different band clears the reaction, and a speaker
#      outside the band lesson keeps its authored base line.
#   C. THE SEEN MARK (Chronicle): every walked place title in "Places You Have
#      Walked" carries the one "[seen]" mark, once per walked place, and an
#      unwalked place is neither listed nor marked. A second refresh adds no
#      duplicate mark.
#   D. THE WEB LEDGER PAYLOAD: the ledger JSON is the visited-place list in
#      visit order, last_visited_place_id answers the newest place, and the
#      browser script writes the pinned storage key the web Codex reads.
#
# Receipt-lore: script-mode law -- services are read from root; the player is
# a real body claimed by the real ZoneManager; lines run through DialogService.
extends SceneTree

const PLAYER_ID := "band_reaction_probe"
const OTHER_ZONE := "zone_sundered_sea"
const BAND_ROWS := [
	{"id": "variant_warden_band_crag", "band": "biome_underworld_crag_ring", "zone": "zone_deep_root_camp",
		"tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden",
		"text": "You came back through the crag ring. The record says {lore_detail}. I count every slab on my rounds, and now you have walked them too."},
	{"id": "variant_warden_band_grove", "band": "biome_underworld_dead_grove", "zone": "zone_deep_root_camp",
		"tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden",
		"text": "You walked the dead grove. The record says {lore_detail}. I count those trunks on every circuit, and you have counted them now."},
	{"id": "variant_warden_band_mycelium", "band": "biome_underworld_mycelium_field", "zone": "zone_deep_root_camp",
		"tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden",
		"text": "You walked the mycelium field. The record says {lore_detail}. The caps brighten for a steady step, and you carried one through them."},
	{"id": "variant_warden_band_stalagmite", "band": "biome_underworld_stalagmite_runs", "zone": "zone_deep_root_camp",
		"tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden",
		"text": "You came back from the stalagmite runs. The record says {lore_detail}. Mind the lanes; the tall ones I mark myself, and you passed them clean."},
	{"id": "variant_warden_band_grasses", "band": "biome_underworld_odd_grasses", "zone": "zone_deep_root_camp",
		"tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden",
		"text": "You crossed the dark meadow. The record says {lore_detail}. It is the one soft stretch down here, and you walked it without a stumble."},
	{"id": "variant_elder_band_regolith", "band": "biome_moon_regolith", "zone": "zone_village_center",
		"tree": "village_elder_greeting", "node": 4, "speaker": "Village Elder",
		"text": "You have set foot on the pale stone. The record says {lore_detail}. The landing flat is only the start of it, young one."},
	{"id": "variant_elder_band_crater", "band": "biome_moon_crater", "zone": "zone_village_center",
		"tree": "village_elder_greeting", "node": 4, "speaker": "Village Elder",
		"text": "You went down into the moon's bowl? The record says {lore_detail}. Cold water at the bottom, and you climbed back out."},
	{"id": "variant_elder_band_rim", "band": "biome_moon_rim", "zone": "zone_village_center",
		"tree": "village_elder_greeting", "node": 4, "speaker": "Village Elder",
		"text": "You have been up on the moon's rim? The record says {lore_detail}. The old roads reach farther than Haven's fence, young one, and you have walked one to its edge."},
]
const ZONE_ROW := {
	"zone_deep_root_camp": {"id": "variant_warden_lore_camp", "tree": "deep_warden_greeting", "node": 4,
		"text": "You are standing on {lore_detail}. The rest is what I keep."},
	"zone_village_center": {"id": "variant_elder_lore_haven", "tree": "village_elder_greeting", "node": 4,
		"text": "The record of this village says it plainly: {lore_detail}. We only keep it standing."},
}
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const STORAGE_KEY := "synmergia.visitedPlaces"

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


func _path_to(tree_res, target: int) -> Array:
	if target == 0:
		return []
	var queue: Array = [[0, []]]
	var seen := {0: true}
	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var at: int = int(item[0])
		var path: Array = item[1]
		var choices: Array = tree_res.get_choices(at)
		for ci in range(choices.size()):
			var ch: Dictionary = choices[ci]
			var nxt: int = int(ch.get("next_node", -1))
			if nxt < 0 or nxt >= tree_res.nodes.size():
				continue
			var atype: int = int(ch.get("action_type", 0))
			if atype in [6, 7, 17]:
				continue
			var np: Array = path.duplicate()
			np.append(ci)
			if nxt == target:
				return np
			if not seen.has(nxt):
				seen[nxt] = true
				queue.append([nxt, np])
	return []


## Walk a dialogue tree to `target` and return the spoken line at that node.
func _line_at(dlg, tree_id: String, target: int) -> String:
	var tree_res = dlg.get_dialogue(tree_id)
	if tree_res == null:
		return "<no tree %s>" % tree_id
	# The test talks faster than the dialogue QoS window allows; clear the
	# test player's own bucket and gate admission so the line, not the window,
	# is what is under test.
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PLAYER_ID)
	var gate = root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(PLAYER_ID, "qos", "dialogue")
	dlg.reset_talk_memory()
	if not dlg.start_dialogue(str(tree_res.npc_id), tree_id):
		return "<start failed %s>" % tree_id
	for ci in _path_to(tree_res, target):
		dlg.select_choice(int(ci))
	var text := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	return text


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)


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

	# --- A. THE ROWS --------------------------------------------------------
	var band_rows := {}
	var bad_rows: Array = []
	for row in ds.get_all_dialogue_variants():
		var lb := str(row.get("last_band"))
		if lb == "":
			continue
		band_rows[str(row.id)] = row
	_check(band_rows.size() == BAND_ROWS.size(),
		"every underworld and moon band has its own reaction row", "%d rows" % band_rows.size())
	var seen_bands: Array = []
	for rid in band_rows:
		seen_bands.append(str(band_rows[rid].get("last_band")))
	var want_bands: Array = ["biome_underworld_crag_ring", "biome_underworld_dead_grove",
		"biome_underworld_mycelium_field", "biome_underworld_stalagmite_runs",
		"biome_underworld_odd_grasses", "biome_moon_regolith", "biome_moon_crater",
		"biome_moon_rim"]
	seen_bands.sort()
	want_bands.sort()
	_check(seen_bands == want_bands,
		"every underworld and moon band is covered by at least one reaction, with no band left out",
		"bands=%s" % str(seen_bands))
	for spec in BAND_ROWS:
		var rid := str(spec["id"])
		var row = band_rows.get(rid)
		if row == null:
			bad_rows.append("%s missing" % rid)
			continue
		var band := str(spec["band"])
		var band_detail: String = str(ds.get_lore_detail(band)) if ds.has_method("get_lore_detail") else ""
		var band_overview := str(ds.get_lore_for_place(band).get("overview", ""))
		if str(row.get("last_band")) != band or str(row.get("lore_zone")) != str(spec["zone"]):
			bad_rows.append("%s condition" % rid)
		if (str(row.get("dialogue_id")) != str(spec["tree"]) or int(row.get("node_index")) != int(spec["node"])
				or str(row.get("speaker")) != str(spec["speaker"])):
			bad_rows.append("%s wiring" % rid)
		if str(row.text) != str(spec["text"]):
			bad_rows.append("%s text" % rid)
		if band_detail == "" or band_overview.to_lower().find(band_detail.to_lower()) < 0:
			bad_rows.append("%s detail=%s" % [band, band_detail])
		if str(row.text).find("{lore_detail}") < 0 or str(row.text).find(band_detail) >= 0:
			bad_rows.append("%s copied detail" % rid)
		if not _ascii(str(row.text)) or not _voice_hits(str(row.text)).is_empty():
			bad_rows.append("%s voice" % rid)
		if int(row.get("priority")) <= 0:
			bad_rows.append("%s priority does not outrank the zone lore line" % rid)
	_check(bad_rows.is_empty(),
		"every band-reactive row names a real band and zone, draws {lore_detail} from the band, and is ASCII in voice",
		str(bad_rows))

	# --- B. ONLY AFTER THE VISIT -------------------------------------------
	var zone_ids := ["zone_deep_root_camp", "zone_village_center", OTHER_ZONE, "zone_starter_plains"]
	for zid in zone_ids:
		if zm.get_zone(zid) == null:
			zm.register_zone(ds.get_zone(zid))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Band Reaction Probe"
	body.level = 60
	body.name = "BandReactionProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")

	var bad_reaction: Array = []
	for spec in BAND_ROWS:
		var rid := str(spec["id"])
		var band := str(spec["band"])
		var zone := str(spec["zone"])
		var tree_id := str(spec["tree"])
		var node_idx: int = int(spec["node"])
		var band_row = band_rows[rid]
		var zspec: Dictionary = ZONE_ROW[zone]
		var band_detail := str(ds.get_lore_detail(band))
		var zone_detail := str(ds.get_lore_detail(zone))
		var want_band := str(band_row.resolved_text(band_detail))
		var want_zone := str(ds.get_all_dialogue_variants().filter(
			func(r): return str(r.get("id")) == str(zspec["id"]))[0].resolved_text(zone_detail))

		# Before the band: standing in the speaker's zone shows the zone line.
		zm.clear_session_visits(PLAYER_ID)
		zm.entity_enter_zone(body, zm.get_zone(zone))
		await process_frame
		var before := _line_at(dlg, tree_id, node_idx)
		if before != want_zone or before == want_band:
			bad_reaction.append("%s before=%s" % [rid, before.substr(0, 40)])

		# The visit ledger records the band as the last walked place.
		var added: bool = zm.note_place_visit(band, PLAYER_ID)
		var after := _line_at(dlg, tree_id, node_idx)
		if not added or after != want_band or after.find(band_detail) < 0 or after == before:
			bad_reaction.append("%s after=%s" % [rid, after.substr(0, 40)])
		if str(band_row.text).find(band_detail) >= 0:
			bad_reaction.append("%s row copied its detail" % rid)

		# Walking another zone afterward clears the band reaction.
		zm.note_place_visit("zone_starter_plains", PLAYER_ID)
		var after_zone := _line_at(dlg, tree_id, node_idx)
		if after_zone != want_zone:
			bad_reaction.append("%s after zone=%s" % [rid, after_zone.substr(0, 40)])

		# A different band's visit does not trigger this speaker's line.
		zm.clear_session_visits(PLAYER_ID)
		zm.entity_enter_zone(body, zm.get_zone(zone))
		await process_frame
		var wrong_band := "biome_moon_rim" if zone == "zone_deep_root_camp" else "biome_underworld_crag_ring"
		zm.note_place_visit(wrong_band, PLAYER_ID)
		var after_wrong := _line_at(dlg, tree_id, node_idx)
		if after_wrong != want_zone or after_wrong == want_band:
			bad_reaction.append("%s wrong band=%s" % [rid, after_wrong.substr(0, 40)])
	_check(bad_reaction.is_empty(),
		"each reactive line appears only after its band is the last walked place, and clears after a zone or another band",
		str(bad_reaction))

	# A speaker outside the band lesson keeps its authored base line.
	zm.clear_session_visits(PLAYER_ID)
	zm.entity_enter_zone(body, zm.get_zone("zone_village_center"))
	await process_frame
	zm.note_place_visit("biome_moon_crater", PLAYER_ID)
	var plain_tree = dlg.get_dialogue("blacksmith_village_intro")
	var base_want := ""
	if plain_tree != null and plain_tree.nodes.size() > 0:
		base_want = str(plain_tree.nodes[0].get("text", ""))
	var base_line := _line_at(dlg, "blacksmith_village_intro", 0)
	var crater_detail := str(ds.get_lore_detail("biome_moon_crater"))
	_check(base_want != "" and base_line == base_want and base_line.find(crater_detail) < 0,
		"a speaker outside the band lesson still uses its base line after a band walk",
		"base=%s" % base_line.substr(0, 40))

	# --- C. THE SEEN MARK IN THE CHRONICLE ----------------------------------
	var lorem := zm.get_node_or_null("/root/PlayerManager")  # keep autoload lookups simple below
	zm.clear_session_visits(PLAYER_ID)
	zm.entity_enter_zone(body, zm.get_zone("zone_deep_root_camp"))
	await process_frame
	zm.note_place_visit("biome_underworld_crag_ring", PLAYER_ID)
	zm.note_place_visit("biome_moon_rim", PLAYER_ID)
	zm.entity_enter_zone(body, zm.get_zone("zone_starter_plains"))
	await process_frame
	var walked: Array = zm.visited_place_ids(PLAYER_ID)
	var expected_seen: Array = []
	for pid in walked:
		var row: Dictionary = ds.get_lore_for_place(str(pid))
		if not row.is_empty():
			expected_seen.append("%s [seen]" % str(row.get("title", "")))
	var sign_svc = root.get_node_or_null("SignService")
	var acts_svc = root.get_node_or_null("ActsService")
	if sign_svc != null and sign_svc.has_method("ensure_initialized"):
		sign_svc.ensure_initialized()
	if acts_svc != null and acts_svc.has_method("ensure_initialized"):
		acts_svc.ensure_initialized()
	var chronicle: Control = load("res://ui/components/chronicle_ui.gd").new()
	chronicle.name = "BandReactionChronicle"
	root.add_child(chronicle)
	await _frames(2)
	chronicle.open(PLAYER_ID)
	await _frames(2)
	var labels: Array = []
	_collect_labels(chronicle._sections, labels)
	var bad_mark: Array = []
	var seen_labels: Array = []
	for lbl in labels:
		var text := str(lbl)
		if text.find("[seen]") >= 0:
			seen_labels.append(text)
			if text.count("[seen]") != 1:
				bad_mark.append("double mark in %s" % text)
	for want in expected_seen:
		var hits := 0
		for lbl in labels:
			if str(lbl) == str(want):
				hits += 1
		if hits != 1:
			bad_mark.append("%s x%d" % [str(want), hits])
	if seen_labels.size() != expected_seen.size():
		bad_mark.append("seen labels=%d expected=%d" % [seen_labels.size(), expected_seen.size()])
	_check(expected_seen.size() == walked.size() and expected_seen.size() == 4 and bad_mark.is_empty(),
		"every walked place title carries the seen mark once and only walked places are listed",
		"walked=%s seen=%s bad=%s" % [str(walked), str(seen_labels), str(bad_mark)])
	# A second refresh leaves the same single mark per walked place.
	chronicle.refresh()
	await _frames(1)
	var labels2: Array = []
	_collect_labels(chronicle._sections, labels2)
	var seen_again := 0
	for lbl in labels2:
		if str(lbl).find("[seen]") >= 0:
			seen_again += 1
	_check(seen_again == expected_seen.size(),
		"a second refresh keeps one seen mark per walked place", "%d marks" % seen_again)
	var unwalked: Dictionary = ds.get_lore_for_place("zone_sun_pans")
	var unwalked_seen := false
	for lbl in labels2:
		if str(lbl).find(str(unwalked.get("title", ""))) >= 0:
			unwalked_seen = true
	_check(not unwalked.is_empty() and not unwalked_seen,
		"negative control: an unwalked place is not listed or marked in the Chronicle")

	# --- D. THE WEB LEDGER PAYLOAD ------------------------------------------
	zm.clear_session_visits(PLAYER_ID)
	zm.note_place_visit("zone_deep_root_camp", PLAYER_ID)
	zm.note_place_visit("biome_underworld_dead_grove", PLAYER_ID)
	zm.note_place_visit("biome_moon_rim", PLAYER_ID)
	var payload: String = zm.visit_ledger_json(PLAYER_ID)
	var expected_json := JSON.stringify(zm.visited_place_ids(PLAYER_ID))
	var zm_script = zm.get_script()
	var script: String = zm_script.web_ledger_script(payload)
	_check(str(zm.last_visited_place_id(PLAYER_ID)) == "biome_moon_rim",
		"the ledger answers the last walked place", str(zm.last_visited_place_id(PLAYER_ID)))
	_check(payload == expected_json and payload.find("biome_moon_rim") >= 0,
		"the ledger JSON is the visited place list in visit order", payload)
	_check(str(zm_script.VISITED_STORAGE_KEY) == STORAGE_KEY
			and str(zm.VISITED_STORAGE_KEY) == STORAGE_KEY,
		"the browser storage key is pinned for the web Codex", STORAGE_KEY)
	_check(script == "window.localStorage.setItem(%s, %s);" % [JSON.stringify(STORAGE_KEY), JSON.stringify(payload)],
		"the web bridge writes the ledger under the shared storage key", script)

	# --- CLEANUP ------------------------------------------------------------
	pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(PLAYER_ID)
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")
	chronicle.queue_free()
	body.queue_free()
	await _frames(2)
	_finish()


func _finish() -> void:
	print("--- WORLD BAND REACTIONS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
