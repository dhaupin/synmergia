# test_world_next_place_speech.gd - THE SPOKEN NEXT-UNWALKED RECEIPT (T138):
#
#   A. THE ROWS: exactly twelve rows -- Deep Warden (deep_warden_greeting
#      node 11), Village Elder (village_elder_greeting node 9), Concord
#      Herald (concord_herald_intro node 4), Old Brack (sundered_ferry_talk
#      node 9) and Haven Jeweler (jeweler_haven_intro node 5), the nodes
#      reached from each opening "Where should I walk next?" choice. Each
#      speaker has one "some" row and one "none" row; Old Brack and the
#      Jeweler (T142) also have a second-walk "some" alternate
#      (visit_ordinal 1). Every row carries the next_unwalked condition, the
#      {next_unwalked} placeholder, ASCII text and the no-technology voice.
#      Priority -1 keeps every weather line ahead of them, so a storm still
#      speaks its own line. The T138 three keep their original six rows.
#   B. ONE HELPER, FOUR VOICES: for an empty ledger, a partial ledger and an
#      all-walked ledger the spoken line at each of the three speakers, the
#      arrival card hint, the Chronicle NextUnwalkedHint label and the Codex
#      hint all read DataService.next_unwalked_hint() over the same
#      ZoneManager visit ledger and name the same next place (or the clean
#      all-walked sentence).
#
# Receipt-lore: script-mode law -- real DataService, real DialogService, real
# ZoneManager ledger, real player body, real SplashBanner, real ChronicleUI.
extends SceneTree

const PLAYER_ID := "next_place_speech_probe"
const ZONE_A := "zone_starter_plains"
const STORAGE_KEY := "synmergia.visitedPlaces"
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const SPEAKERS := [
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 11,
		"some": "variant_warden_next_place", "none": "variant_warden_next_place_done"},
	{"tree": "village_elder_greeting", "speaker": "Village Elder", "node": 9,
		"some": "variant_elder_next_place", "none": "variant_elder_next_place_done"},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 4,
		"some": "variant_herald_next_place", "none": "variant_herald_next_place_done"},
	{"tree": "sundered_ferry_talk", "speaker": "Old Brack", "node": 9,
		"some": "variant_ferryman_next_place", "none": "variant_ferryman_next_place_done"},
	{"tree": "jeweler_haven_intro", "speaker": "Haven Jeweler", "node": 5,
		"some": "variant_jeweler_next_place", "none": "variant_jeweler_next_place_done"},
	{"tree": "sundered_salvor_talk", "speaker": "Mag", "node": 9,
		"some": "variant_salvor_next_place", "none": "variant_salvor_next_place_done"},
	{"tree": "tidewright_fenwick_intro", "speaker": "Haven Tidewright", "node": 5,
		"some": "variant_tidewright_next_place", "none": "variant_tidewright_next_place_done"},
	{"tree": "gull_moor_keeper_talk", "speaker": "Moor Keeper", "node": 2,
		"some": "variant_moor_keeper_next_place", "none": "variant_moor_keeper_next_place_done"},
	{"tree": "gull_cairn_watcher_talk", "speaker": "Cairn Watcher", "node": 2,
		"some": "variant_cairn_watcher_next_place", "none": "variant_cairn_watcher_next_place_done"},
	{"tree": "highlands_gateward_talk", "speaker": "Highlands Gateward", "node": 2,
		"some": "variant_gateward_next_place", "none": "variant_gateward_next_place_done"},
	{"tree": "highlands_stair_keeper_talk", "speaker": "High Tarn Stair Keeper", "node": 2,
		"some": "variant_stair_keeper_next_place", "none": "variant_stair_keeper_next_place_done"},
	{"tree": "haven_hull_keeper_talk", "speaker": "Haven Hull Keeper", "node": 2,
		"some": "variant_haven_hull_keeper_next_place", "none": "variant_haven_hull_keeper_next_place_done"},
	{"tree": "meadowhaven_fieldward_talk", "speaker": "Meadowhaven Fieldward", "node": 2,
		"some": "variant_meadowhaven_fieldward_next_place", "none": "variant_meadowhaven_fieldward_next_place_done"},
	{"tree": "gloamwood_woodcutter_talk", "speaker": "Gloamwood Woodcutter", "node": 2,
		"some": "variant_gloamwood_woodcutter_next_place", "none": "variant_gloamwood_woodcutter_next_place_done"},
	{"tree": "sundered_wreck_diver_talk", "speaker": "Wreck Diver", "node": 2,
		"some": "variant_wreck_diver_next_place", "none": "variant_wreck_diver_next_place_done"},
	{"tree": "savanna_veldt_herder_talk", "speaker": "Veldt Herder", "node": 2,
		"some": "variant_veldt_herder_next_place", "none": "variant_veldt_herder_next_place_done"},
]
const NEXT_ROWS := [
	"variant_warden_next_place", "variant_warden_next_place_b", "variant_warden_next_place_done",
	"variant_elder_next_place", "variant_elder_next_place_b", "variant_elder_next_place_done",
	"variant_herald_next_place", "variant_herald_next_place_b", "variant_herald_next_place_done",
	"variant_ferryman_next_place", "variant_ferryman_next_place_b", "variant_ferryman_next_place_done",
	"variant_jeweler_next_place", "variant_jeweler_next_place_b", "variant_jeweler_next_place_done",
	"variant_salvor_next_place", "variant_salvor_next_place_done",
	"variant_tidewright_next_place", "variant_tidewright_next_place_done",
	"variant_moor_keeper_next_place", "variant_moor_keeper_next_place_done",
	"variant_cairn_watcher_next_place", "variant_cairn_watcher_next_place_done",
	"variant_gateward_next_place", "variant_gateward_next_place_done",
	"variant_stair_keeper_next_place", "variant_stair_keeper_next_place_done",
	"variant_haven_hull_keeper_next_place", "variant_haven_hull_keeper_next_place_done",
	"variant_meadowhaven_fieldward_next_place", "variant_meadowhaven_fieldward_next_place_done",
	"variant_gloamwood_woodcutter_next_place", "variant_gloamwood_woodcutter_next_place_done",
	"variant_wreck_diver_next_place", "variant_wreck_diver_next_place_done",
	"variant_veldt_herder_next_place", "variant_veldt_herder_next_place_done",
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


func _all_place_ids(ds) -> Array:
	var out: Array = []
	for row in ds.get_all_lore():
		var pid := str(row.get("zone_id", ""))
		if pid == "":
			pid = str(row.get("band_id", ""))
		if pid != "":
			out.append(pid)
	return out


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


func _line_at(dlg, tree_id: String, target: int) -> String:
	var tree_res = dlg.get_dialogue(tree_id)
	if tree_res == null:
		return "<no tree %s>" % tree_id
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


func _new_banner():
	var layer := CanvasLayer.new()
	layer.name = "SpeechSplashLayer"
	root.add_child(layer)
	var b: Control = load("res://ui/components/splash_banner.gd").new()
	b.name = "SpeechSplash"
	layer.add_child(b)
	b.size = Vector2(1280, 720)
	return b


func _free_banner(b: Node) -> void:
	var layer := b.get_parent()
	if layer != null:
		layer.queue_free()
	await _frames(2)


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
	var rows_by_id := {}
	var next_rows: Array = []
	for row in ds.get_all_dialogue_variants():
		if str(row.get("next_unwalked")) != "":
			next_rows.append(row)
			rows_by_id[str(row.id)] = row
	_check(next_rows.size() == NEXT_ROWS.size(),
		"exactly %d rows carry the next_unwalked condition" % NEXT_ROWS.size(), "%d rows" % next_rows.size())
	var bad_rows: Array = []
	for rid in NEXT_ROWS:
		if not rows_by_id.has(rid):
			bad_rows.append("%s missing" % rid)
			continue
		var row = rows_by_id[rid]
		var txt := str(row.get("text"))
		if txt.find("{next_unwalked}") < 0:
			bad_rows.append("%s no placeholder" % rid)
		if str(row.get("next_unwalked")) not in ["some", "none"]:
			bad_rows.append("%s state=%s" % [rid, str(row.get("next_unwalked"))])
		if int(row.get("node_index")) <= 0:
			bad_rows.append("%s node=%d" % [rid, int(row.get("node_index"))])
		if int(row.get("priority")) != -1:
			bad_rows.append("%s priority=%d" % [rid, int(row.get("priority"))])
		if not _ascii(txt) or not _voice_hits(txt).is_empty():
			bad_rows.append("%s voice" % rid)
	var speaker_bad: Array = []
	for spec in SPEAKERS:
		for state in ["some", "none"]:
			var rid := str(spec[state])
			if not rows_by_id.has(rid):
				speaker_bad.append("%s missing" % rid)
				continue
			var row = rows_by_id[rid]
			if str(row.get("speaker")) != str(spec.speaker) \
					or str(row.get("dialogue_id")) != str(spec.tree) \
					or int(row.get("node_index")) != int(spec.node) \
					or str(row.get("next_unwalked")) != state:
				speaker_bad.append("%s wiring" % rid)
	_check(speaker_bad.is_empty(),
		"the %d named speakers each own one some row and one none row on their Where should I walk next node" % SPEAKERS.size(), str(speaker_bad))
	_check(bad_rows.is_empty(),
		"every row carries the condition, the shared placeholder and clean ASCII voice", str(bad_rows))

	# --- B. ONE HELPER, FOUR VOICES -----------------------------------------
	if zm.get_zone(ZONE_A) == null:
		zm.register_zone(ds.get_zone(ZONE_A))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Next Place Speech Probe"
	body.level = 60
	body.name = "NextPlaceSpeechProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")
	zm.clear_session_visits(PLAYER_ID)

	var sign_svc = root.get_node_or_null("SignService")
	var acts_svc = root.get_node_or_null("ActsService")
	if sign_svc != null and sign_svc.has_method("ensure_initialized"):
		sign_svc.ensure_initialized()
	if acts_svc != null and acts_svc.has_method("ensure_initialized"):
		acts_svc.ensure_initialized()
	var chronicle: Control = load("res://ui/components/chronicle_ui.gd").new()
	chronicle.name = "SpeechChronicle"
	root.add_child(chronicle)
	await _frames(2)
	chronicle.open(PLAYER_ID)
	await _frames(2)

	var repo_root := ProjectSettings.globalize_path("res://").path_join("..")
	var codex_ts := FileAccess.get_file_as_string(repo_root.path_join("src/lib/codex.ts"))
	var codex_page := FileAccess.get_file_as_string(repo_root.path_join("src/pages/CodexPage.tsx"))
	var codex_wired: bool = codex_ts.find("VISITED_PLACES_KEY = 'synmergia.visitedPlaces'") >= 0 \
		and codex_ts.find("Next unwalked: ${next.title}") >= 0 \
		and codex_ts.find("'Every place here is walked.'") >= 0 \
		and codex_page.find("nextUnwalkedHint(allPlaces)") >= 0

	var all_ids := _all_place_ids(ds)
	var states := [
		{"name": "empty", "ids": [], "state": "some", "want": "Next unwalked: Meadowhaven"},
		{"name": "partial", "ids": [ZONE_A], "state": "some", "want": "Next unwalked: Haven"},
		{"name": "all-walked", "ids": all_ids, "state": "none", "want": "Every place here is walked."},
	]
	var bad_all: Array = []
	for st in states:
		zm.clear_session_visits(PLAYER_ID)
		for pid in st["ids"]:
			zm.note_place_visit(str(pid), PLAYER_ID)
		var ledger: Array = zm.visited_place_ids(PLAYER_ID)
		var want := str(ds.next_unwalked_hint(ledger))
		if want != str(st["want"]):
			bad_all.append("%s helper='%s'" % [st["name"], want])
		# Three spoken lines.
		for spec in SPEAKERS:
			var rid := str(spec[st["state"]])
			var row = rows_by_id.get(rid)
			var line := _line_at(dlg, str(spec["tree"]), int(spec["node"]))
			var expected := str(row.resolved_text("", want)) if row != null else "<no row>"
			if line != expected or line.find(want) < 0 or line.find("{") >= 0:
				bad_all.append("%s %s line='%s'" % [st["name"], str(spec["speaker"]), line.substr(0, 48)])
		# The arrival card hint.
		var banner = _new_banner()
		await _frames(3)
		var card_line := str(banner.next_unwalked_hint_line())
		var shown: bool = banner.show_zone(ZONE_A, "Meadowhaven")
		await process_frame
		var hint_label := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
		if card_line != want or not shown or hint_label == null or hint_label.text != want:
			bad_all.append("%s card='%s' label='%s'" % [st["name"], card_line,
				hint_label.text if hint_label != null else "<none>"])
		banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
		await process_frame
		await _free_banner(banner)
		# The Chronicle hint.
		chronicle.refresh()
		await _frames(1)
		var chron_label := chronicle._sections.get_node_or_null("NextUnwalkedHint") as Label
		if chron_label == null or chron_label.text != want:
			bad_all.append("%s chronicle='%s'" % [st["name"],
				chron_label.text if chron_label != null else "<none>"])
		# The Codex wording and key agree with the same sentence.
		if not codex_wired or want.find("Every place here is walked.") < 0 and want.find("Next unwalked: ") < 0:
			bad_all.append("%s codex" % st["name"])
	_check(bad_all.is_empty(),
		"spoken line, card hint, Chronicle hint and Codex hint all equal DataService.next_unwalked_hint() for empty, partial and all-walked ledgers",
		str(bad_all))

	# Weather still wins over the low-priority next-place row.
	zm.clear_session_visits(PLAYER_ID)
	dlg.set_weather_band_override("rain")
	dlg.set_weather_event_override("storm_pack")
	var rain_line := _line_at(dlg, "village_elder_greeting", 0)
	var rain_row = ds.get_all_dialogue_variants().filter(
		func(r): return str(r.get("id")) == "variant_elder_rain")[0]
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	_check(rain_line == str(rain_row.resolved_text("", "")),
		"a weather line still wins over the next-place row", rain_line.substr(0, 40))
	_check(str(zm.get_script().VISITED_STORAGE_KEY) == STORAGE_KEY,
		"one visit ledger key is shared by every voice", STORAGE_KEY)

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
	print("--- WORLD NEXT PLACE SPEECH RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
