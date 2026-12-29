# test_world_band_reactions.gd - THE BAND-REACTIVE LINE, SECOND VOICE, SEEN MARK AND
# NEXT-UNWALKED RECEIPT (T131, T134):
#
#   A. THE ROWS: every underworld and moon band has TWO band-reactive variant
#      rows through last_band, on different speakers and different dialogue
#      nodes. Round 10/11 first voices are the Deep Warden (five underworld
#      bands) and Village Elder (three moon bands) at node 4; the T134 second
#      voices are the Concord Herald at node 3. Each names a real band lore row
#      and the speaker's zone, and its text carries {lore_detail} without
#      copying the detail.
#   B. ONLY AFTER THE VISIT: standing in the speaker's zone before the band is
#      walked shows the zone-lore line (or base line). After the shared visit
#      ledger records that band as the last walked place, the same node shows
#      the reactive line, resolved from the band's own overview. Walking a zone
#      afterward or a different band clears the reaction to the zone line or
#      the other band's own row, and a speaker outside the band lesson keeps
#      its authored base line.
#   C. THE SEEN MARK (Chronicle): every walked place title in "Places You Have
#      Walked" carries the one "[seen]" mark, once per walked place, and an
#      unwalked place is neither listed nor marked. A second refresh adds no
#      duplicate mark.
#   D. THE NEXT-UNWALKED HINT (Chronicle + Codex): the Chronicle shows the same
#      "Next unwalked: <title>" / "Every place here is walked." wording as the
#      Codex above "Places You Have Walked", driven by the same visit ledger
#      and the same authored place order. The web Codex uses the same storage
#      key and all-place ledger, so both name the same next place.
#   E. THE WEB LEDGER PAYLOAD: the ledger JSON is the visited-place list in
#      visit order, last_visited_place_id answers the newest place, and the
#      browser script writes the pinned storage key the web Codex reads.
#
# Receipt-lore: script-mode law -- services are read from root; the player is
# a real body claimed by the real ZoneManager; lines run through DialogService.
extends SceneTree

const PLAYER_ID := "band_reaction_probe"
const OTHER_ZONE := "zone_sundered_sea"
const FIRST_NODE := 4
const SECOND_NODE := 3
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
const SECOND_ROWS := [
	{"id": "variant_herald_band_crag", "band": "biome_underworld_crag_ring", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "The Concord keeps a ledger of walked ground, and yours has a new line. It says {lore_detail}. The Warden counts the slabs on his rounds; I write the count down."},
	{"id": "variant_herald_band_grove", "band": "biome_underworld_dead_grove", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "Word came up from the camp with your name on it. The ledger says {lore_detail}. The Warden walks those trunks on every circuit, and your step is recorded beside his."},
	{"id": "variant_herald_band_mycelium", "band": "biome_underworld_mycelium_field", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "A walk through the pale caps is now on the pillar's page. It says {lore_detail}. The caps answer a steady step, and the Concord answers a steady walk."},
	{"id": "variant_herald_band_stalagmite", "band": "biome_underworld_stalagmite_runs", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "The record has you in the stone lanes. It says {lore_detail}. The tall ones keep a walker honest, and you came back to have it written."},
	{"id": "variant_herald_band_grasses", "band": "biome_underworld_odd_grasses", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "The Concord writes down every path, even the soft ones. This line says {lore_detail}. A dark meadow with no harvest is still ground worth crossing."},
	{"id": "variant_herald_band_regolith", "band": "biome_moon_regolith", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "You have walked the pale stone, and the ledger has the line. It says {lore_detail}. The dust keeps no road, but the record keeps your track."},
	{"id": "variant_herald_band_crater", "band": "biome_moon_crater", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "The record shows a path down into the moon's bowl. It says {lore_detail}. Cold water at the bottom and a long climb out, and the Concord writes both."},
	{"id": "variant_herald_band_rim", "band": "biome_moon_rim", "zone": "zone_nexus_central",
		"tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald",
		"text": "You stood on the moon's rim, and the pillar has the line. It says {lore_detail}. The old roads reach far; the record reaches with them."},
]
const ZONE_ROW := {
	"zone_deep_root_camp": {"id": "variant_warden_lore_camp", "tree": "deep_warden_greeting", "node": 4,
		"text": "You are standing on {lore_detail}. The rest is what I keep."},
	"zone_village_center": {"id": "variant_elder_lore_haven", "tree": "village_elder_greeting", "node": 4,
		"text": "The record of this village says it plainly: {lore_detail}. We only keep it standing."},
	"zone_nexus_central": {"id": "variant_herald_lore_nexus", "tree": "concord_herald_intro", "node": 3,
		"text": "The pillar's record names this place plainly: {lore_detail}. We only keep the ledger."},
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


func _direct_index(node: Node, text: String) -> int:
	if node == null:
		return -1
	for i in node.get_child_count():
		var child := node.get_child(i)
		if child is Label and (child as Label).text == text:
			return i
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

	var all_specs: Array = []
	all_specs.append_array(BAND_ROWS)
	all_specs.append_array(SECOND_ROWS)

	# --- A. THE ROWS --------------------------------------------------------
	var band_rows := {}
	var bad_rows: Array = []
	for row in ds.get_all_dialogue_variants():
		var lb := str(row.get("last_band"))
		if lb == "":
			continue
		band_rows[str(row.id)] = row
	_check(band_rows.size() == all_specs.size(),
		"every underworld and moon band has two reaction rows (16 in total)",
		"%d rows" % band_rows.size())
	var want_bands: Array = ["biome_underworld_crag_ring", "biome_underworld_dead_grove",
		"biome_underworld_mycelium_field", "biome_underworld_stalagmite_runs",
		"biome_underworld_odd_grasses", "biome_moon_regolith", "biome_moon_crater",
		"biome_moon_rim"]
	var by_band := {}
	for rid in band_rows:
		var b := str(band_rows[rid].get("last_band"))
		if not by_band.has(b):
			by_band[b] = []
		by_band[b].append(rid)
	var pair_bad: Array = []
	for b in want_bands:
		var ids: Array = by_band.get(b, [])
		if ids.size() != 2:
			pair_bad.append("%s rows=%d" % [b, ids.size()])
			continue
		var r0 = band_rows[str(ids[0])]
		var r1 = band_rows[str(ids[1])]
		if str(r0.get("speaker")) == str(r1.get("speaker")):
			pair_bad.append("%s same speaker" % b)
		if str(r0.get("dialogue_id")) == str(r1.get("dialogue_id")) \
				and int(r0.get("node_index")) == int(r1.get("node_index")):
			pair_bad.append("%s same node" % b)
		var first = r0 if int(r0.get("node_index")) == FIRST_NODE else r1
		var second = r1 if first == r0 else r0
		if int(second.get("node_index")) != SECOND_NODE or int(second.get("node_index")) == FIRST_NODE:
			pair_bad.append("%s second node=%s" % [b, str(second.get("node_index"))])
		if str(second.get("speaker")) == str(first.get("speaker")):
			pair_bad.append("%s second speaker repeats first" % b)
		if str(second.get("dialogue_id")) == str(first.get("dialogue_id")) \
				and int(second.get("node_index")) == int(first.get("node_index")):
			pair_bad.append("%s second repeats first node" % b)
	_check(by_band.size() == want_bands.size() and pair_bad.is_empty(),
		"each of the eight bands has two reactions on different speakers and different dialogue nodes",
		"bands=%d bad=%s" % [by_band.size(), str(pair_bad)])
	for spec in all_specs:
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
	var zone_ids := ["zone_deep_root_camp", "zone_village_center", "zone_nexus_central", OTHER_ZONE, "zone_starter_plains"]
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
	for spec in all_specs:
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

		# A different band's visit does not trigger this row: it shows the
		# zone line when that band has no row on this speaker, or the other
		# band's own row when it does.
		zm.clear_session_visits(PLAYER_ID)
		zm.entity_enter_zone(body, zm.get_zone(zone))
		await process_frame
		var wrong_band := "biome_moon_crater" if band != "biome_moon_crater" else "biome_moon_rim"
		var wrong_expected := want_zone
		for ospec in all_specs:
			if str(ospec["band"]) == wrong_band and str(ospec["tree"]) == tree_id \
					and int(ospec["node"]) == node_idx and str(ospec["zone"]) == zone:
				var orow = band_rows[str(ospec["id"])]
				wrong_expected = str(orow.resolved_text(str(ds.get_lore_detail(wrong_band))))
		zm.note_place_visit(wrong_band, PLAYER_ID)
		var after_wrong := _line_at(dlg, tree_id, node_idx)
		if after_wrong != wrong_expected or after_wrong == want_band:
			bad_reaction.append("%s wrong band=%s" % [rid, after_wrong.substr(0, 40)])
	_check(bad_reaction.is_empty(),
		"each reactive line appears only after its band is the last walked place, and clears after a zone or switches to another band",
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

	# --- D. THE NEXT-UNWALKED HINT (Chronicle + Codex) ---------------------
	var hint_label := chronicle._sections.get_node_or_null("NextUnwalkedHint") as Label
	var want_hint := str(ds.next_unwalked_hint(walked))
	var want_title := str(ds.next_unwalked_place(walked).get("title", ""))
	var hint_idx := _direct_index(chronicle._sections, want_hint)
	var places_idx := _direct_index(chronicle._sections, "Places You Have Walked")
	_check(hint_label != null and hint_label.text == want_hint and want_hint == "Next unwalked: Haven" \
			and want_title == "Haven" and hint_idx >= 0 and places_idx >= 0 and hint_idx < places_idx,
		"the Chronicle shows the next unwalked place hint above Places You Have Walked",
		"hint='%s' at %d, places heading at %d" % [hint_label.text if hint_label != null else "<none>", hint_idx, places_idx])

	# Empty ledger: hint matches the Codex's first place (Meadowhaven).
	zm.clear_session_visits(PLAYER_ID)
	chronicle.refresh()
	await _frames(1)
	var empty_hint := chronicle._sections.get_node_or_null("NextUnwalkedHint") as Label
	var empty_text := str(ds.next_unwalked_hint([]))
	_check(empty_hint != null and empty_hint.text == empty_text and empty_text == "Next unwalked: Meadowhaven",
		"an empty ledger names the first place, word for word the Codex hint",
		empty_hint.text if empty_hint != null else "<none>")

	# Every place walked: hint matches the Codex's all-walked wording.
	for lore_row in ds.get_all_lore():
		var place_id := str(lore_row.get("zone_id", ""))
		if place_id == "":
			place_id = str(lore_row.get("band_id", ""))
		if place_id != "":
			zm.note_place_visit(place_id, PLAYER_ID)
	chronicle.refresh()
	await _frames(1)
	var done_hint := chronicle._sections.get_node_or_null("NextUnwalkedHint") as Label
	var done_text := str(ds.next_unwalked_hint(ds.get_all_lore().map(
		func(r): return str(r.get("zone_id", "")) if str(r.get("zone_id", "")) != "" else str(r.get("band_id", "")))))
	_check(done_hint != null and done_hint.text == done_text and done_text == "Every place here is walked.",
		"when every place is walked the Chronicle matches the Codex all-walked wording",
		done_hint.text if done_hint != null else "<none>")

	# The Codex and the Chronicle read one ledger and use one wording.
	var repo_root := ProjectSettings.globalize_path("res://").path_join("..")
	var codex_ts := FileAccess.get_file_as_string(repo_root.path_join("src/lib/codex.ts"))
	var codex_page := FileAccess.get_file_as_string(repo_root.path_join("src/pages/CodexPage.tsx"))
	var codex_ledger_ok: bool = codex_ts.find("VISITED_PLACES_KEY = 'synmergia.visitedPlaces'") >= 0 \
		and codex_ts.find("Next unwalked: ${next.title}") >= 0 \
		and codex_ts.find("'Every place here is walked.'") >= 0 \
		and codex_page.find("nextUnwalkedPlace(allPlaces)") >= 0 \
		and codex_page.find("nextUnwalkedHint(allPlaces)") >= 0
	_check(codex_ledger_ok and str(zm.get_script().VISITED_STORAGE_KEY) == STORAGE_KEY \
			and want_hint == "Next unwalked: Haven" and empty_text == "Next unwalked: Meadowhaven" \
			and done_text == "Every place here is walked.",
		"the Codex and the Chronicle read the same visit ledger and give the same next unwalked place",
		"key=%s empty='%s' walked='%s' done='%s'" % [STORAGE_KEY, empty_text, want_hint, done_text])

	# --- E. THE WEB LEDGER PAYLOAD ------------------------------------------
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
