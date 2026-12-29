# test_world_lore_speakers.gd - THE LORE-AWARE SPEAKER RECEIPT (T126):
#
#   A. THE ROWS: four lore_zone variant rows exist, one per chosen zone, each
#      naming a real zone with an NPC, a real dialogue node and that node's
#      speaker. Their text carries {lore_detail} and does not copy the detail
#      into the row.
#   B. THE CONDITION: with the local player standing in the zone (real
#      ZoneManager claim, no override), each speaker's line is the resolved
#      template with the detail taken from that zone's world_content overview.
#      Outside the zone the same node keeps its authored base line.
#   C. THE VOICE: every resolved line is ASCII and keeps the no-technology
#      voice.
#
# Receipt-lore: script-mode law -- rows through DataService, the condition
# through the real ZoneManager claim, lines through DialogService.
extends SceneTree

const SPEAKERS := [
	{"zone": "zone_village_center", "tree": "village_elder_greeting", "node": 4, "speaker": "Village Elder"},
	{"zone": "zone_deep_root_camp", "tree": "deep_warden_greeting", "node": 4, "speaker": "Deep Warden"},
	{"zone": "zone_nexus_central", "tree": "concord_herald_intro", "node": 3, "speaker": "Concord Herald"},
	{"zone": "zone_sundered_sea", "tree": "sundered_salvor_talk", "node": 3, "speaker": "Mag"},
]
const OTHER_ZONE := "zone_starter_plains"
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]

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
	var lore_rows: Array = []
	var zones_seen := {}
	var bad_rows: Array = []
	for row in ds.get_all_dialogue_variants():
		var lz := str(row.get("lore_zone"))
		# Pure zone-lore rows only: band-reactive rows also carry lore_zone
		# (their detail source is last_band) and are covered by T131's receipt.
		if lz == "" or str(row.get("last_band")) != "":
			continue
		lore_rows.append(row)
		if zones_seen.has(lz):
			bad_rows.append("%s duplicate zone %s" % [str(row.id), lz])
		zones_seen[lz] = true
		if ds.get_zone(lz) == null:
			bad_rows.append("%s missing zone %s" % [str(row.id), lz])
		if str(row.text).find("{lore_detail}") < 0:
			bad_rows.append("%s no placeholder" % str(row.id))
	_check(lore_rows.size() == SPEAKERS.size() and zones_seen.size() == SPEAKERS.size() and bad_rows.is_empty(),
		"four lore-aware rows, one per chosen zone", "%d rows, bad=%s" % [lore_rows.size(), str(bad_rows)])
	var rows_by_zone := {}
	for row in lore_rows:
		rows_by_zone[str(row.get("lore_zone"))] = row

	var detail_by_zone := {}
	var bad_detail: Array = []
	for spec in SPEAKERS:
		var zone := str(spec["zone"])
		var detail: String = str(ds.get_lore_detail(zone)) if ds.has_method("get_lore_detail") else ""
		detail_by_zone[zone] = detail
		var overview := str(ds.get_lore_for_place(zone).get("overview", ""))
		if detail == "" or overview.to_lower().find(detail.to_lower()) < 0:
			bad_detail.append("%s=%s" % [zone, detail])
		var row = rows_by_zone.get(zone)
		if row == null:
			bad_detail.append("%s no row" % zone)
		else:
			if str(row.text).find(detail) >= 0:
				bad_detail.append("%s detail copied into template" % zone)
			if str(row.get("dialogue_id")) != str(spec["tree"]) or int(row.get("node_index")) != int(spec["node"]) \
					or str(row.get("speaker")) != str(spec["speaker"]):
				bad_detail.append("%s row wiring" % zone)
	_check(bad_detail.is_empty(),
		"every detail is drawn from the zone's own overview and not written into the row", str(bad_detail))

	# --- B. THE CONDITION ---------------------------------------------------
	var other = ds.get_zone(OTHER_ZONE)
	if other != null and zm.get_zone(OTHER_ZONE) == null:
		zm.register_zone(other)
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = "lore_speaker_probe"
	body.display_name = "Lore Speaker Probe"
	body.level = 60
	body.name = "LoreSpeakerProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")

	var bad_in_zone: Array = []
	var bad_voice: Array = []
	var received: Array = []
	for spec in SPEAKERS:
		var zone := str(spec["zone"])
		if zm.get_zone(zone) == null:
			zm.register_zone(ds.get_zone(zone))
		zm.clear_session_visits(str(body.entity_id))
		zm.entity_enter_zone(body, zm.get_zone(zone))
		await process_frame
		var row = rows_by_zone[zone]
		var tree_res = dlg.get_dialogue(str(spec["tree"]))
		var npc_id := str(tree_res.npc_id)
		dlg.reset_talk_memory()
		if not dlg.start_dialogue(npc_id, str(spec["tree"])):
			bad_in_zone.append("%s start" % zone)
			continue
		for ci in _path_to(tree_res, int(spec["node"])):
			dlg.select_choice(int(ci))
		var seen: Dictionary = dlg.get_current_node()
		var expected: String = str(row.resolved_text(str(detail_by_zone[zone])))
		var text := str(seen.get("text", ""))
		if text != expected:
			bad_in_zone.append("%s text=%s" % [zone, text.substr(0, 40)])
		if text.find(str(detail_by_zone[zone])) < 0:
			bad_in_zone.append("%s missing detail" % zone)
		if str(seen.get("speaker", "")) != str(spec["speaker"]):
			bad_in_zone.append("%s speaker" % zone)
		received.append(text)
		if not _ascii(text) or not _voice_hits(text).is_empty():
			bad_voice.append(zone)
		dlg.end_dialogue()
	_check(bad_in_zone.is_empty(),
		"each lore-aware speaker's line is present when its zone condition holds", str(bad_in_zone))
	_check(bad_voice.is_empty(), "every resolved speaker line is ASCII in the no-technology voice", str(bad_voice))

	# Outside its zone the same node keeps its authored base line.
	var bad_outside: Array = []
	zm.entity_enter_zone(body, zm.get_zone(OTHER_ZONE))
	await process_frame
	for spec in SPEAKERS:
		var zone := str(spec["zone"])
		var tree_res = dlg.get_dialogue(str(spec["tree"]))
		dlg.reset_talk_memory()
		if not dlg.start_dialogue(str(tree_res.npc_id), str(spec["tree"])):
			bad_outside.append("%s start" % zone)
			continue
		for ci in _path_to(tree_res, int(spec["node"])):
			dlg.select_choice(int(ci))
		var text := str(dlg.get_current_node().get("text", ""))
		var base := str(tree_res.get_node(int(spec["node"])).get("text", ""))
		if text != base or text == str(rows_by_zone[zone].resolved_text(str(detail_by_zone[zone]))):
			bad_outside.append("%s text=%s" % [zone, text.substr(0, 40)])
		dlg.end_dialogue()
	_check(bad_outside.is_empty(),
		"outside its zone each speaker keeps the authored base line", str(bad_outside))

	# --- CLEANUP ------------------------------------------------------------
	pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(str(body.entity_id))
	dlg.set_local_place_override("")
	body.queue_free()
	await _frames(2)
	_finish()


func _finish() -> void:
	print("--- WORLD LORE SPEAKERS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
