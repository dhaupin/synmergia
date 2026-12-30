# test_world_next_place_more_speakers.gd - THE NEXT-PLACE MORE SPEAKERS RECEIPT (T150):
#
#   A. THE ROWS: Mag the Salvor (sundered_salvor_talk node 9) and Haven
#      Tidewright (tidewright_fenwick_intro node 5) gain the opening
#      "Where should I walk next?" choice and one small node with a some row
#      and a none row. Both gain a hint_return "arrived" callback on node 0 at
#      priority 3 with {hinted_place}. Deep Warden (node 11), Village Elder
#      (node 9) and Concord Herald (node 4) each gain a second-talk some
#      alternate (visit_ordinal 1). Every row is ASCII and keeps the
#      no-technology voice. Mag's tree also carries the T150 lore beat: node
#      10 reached from node 2 offers the headland lamp (purple crystal and a
#      lantern) in Mag's own voice.
#   B. EMPTY, PARTIAL, ALL-WALKED: with an empty, partial and all-walked visit
#      ledger over the real ZoneManager, Mag and Tidewright each speak their
#      some row naming the shared next-unwalked sentence from
#      DataService.next_unwalked_hint(), and the clean all-walked line when
#      every place is walked.
#   C. ALTERNATES: asking the Deep Warden, Village Elder or Concord Herald a
#      second time on the same unwalked ledger gives that speaker's alternate
#      hint line (different from the first, naming the same place).
#   D. THE CALLBACK, ONCE: for Mag and Tidewright the opening stays the
#      greeting before the hint and while the hinted place is unwalked,
#      becomes the speaker's callback naming {hinted_place} once it is walked,
#      and returns to the greeting on the next talk.
#
# Receipt-lore: script-mode law -- real DataService, real DialogService, real
# ZoneManager visit ledger, real player body.
extends SceneTree

const PLAYER_ID := "more_speakers_probe"
const FIRST_PLACE_ID := "zone_starter_plains"
const FIRST_PLACE_TITLE := "Meadowhaven"
const SECOND_PLACE_ID := "zone_village_center"
const SECOND_PLACE_TITLE := "Haven"
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const HINT_CHOICE := "Where should I walk next?"
const LORE_CHOICE := "What is the lamp on the headland?"
const SPEAKERS := [
	{"tree": "sundered_salvor_talk", "speaker": "Mag", "node": 9,
		"some": "variant_salvor_next_place", "none": "variant_salvor_next_place_done",
		"back": "variant_salvor_hint_back"},
	{"tree": "tidewright_fenwick_intro", "speaker": "Haven Tidewright", "node": 5,
		"some": "variant_tidewright_next_place", "none": "variant_tidewright_next_place_done",
		"back": "variant_tidewright_hint_back"},
]
const ALTERNATES := [
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 11,
		"base": "variant_warden_next_place", "alt": "variant_warden_next_place_b"},
	{"tree": "village_elder_greeting", "speaker": "Village Elder", "node": 9,
		"base": "variant_elder_next_place", "alt": "variant_elder_next_place_b"},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 4,
		"base": "variant_herald_next_place", "alt": "variant_herald_next_place_b"},
]
const T150_ROWS := [
	"variant_salvor_next_place", "variant_salvor_next_place_done", "variant_salvor_hint_back",
	"variant_tidewright_next_place", "variant_tidewright_next_place_done", "variant_tidewright_hint_back",
	"variant_warden_next_place_b", "variant_elder_next_place_b", "variant_herald_next_place_b",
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


func _choice_index(tree_res, label: String) -> int:
	var choices: Array = tree_res.get_choices(0)
	for ci in range(choices.size()):
		if str((choices[ci] as Dictionary).get("text", "")) == label:
			return ci
	return -1


func _all_place_ids(ds) -> Array:
	var out: Array = []
	for row in ds.get_all_lore():
		var pid := str(row.get("zone_id", ""))
		if pid == "":
			pid = str(row.get("band_id", ""))
		if pid != "":
			out.append(pid)
	return out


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
	for row in ds.get_all_dialogue_variants():
		rows_by_id[str(row.id)] = row
	var missing: Array = []
	for rid in T150_ROWS:
		if not rows_by_id.has(rid):
			missing.append(rid)
	_check(missing.is_empty(), "all nine T150 rows load", str(missing))
	var bad_rows: Array = []
	for rid in T150_ROWS:
		if not rows_by_id.has(rid):
			continue
		var row = rows_by_id[rid]
		var txt := str(row.get("text"))
		if txt.strip_edges() == "" or not _ascii(txt) or not _voice_hits(txt).is_empty():
			bad_rows.append("%s text/voice" % rid)
		if str(row.get("next_unwalked")) != "":
			if txt.find("{next_unwalked}") < 0:
				bad_rows.append("%s no {next_unwalked}" % rid)
			if int(row.get("priority")) != -1:
				bad_rows.append("%s priority" % rid)
		else:
			if str(row.get("hint_return")) != "arrived" or txt.find("{hinted_place}") < 0:
				bad_rows.append("%s callback condition/placeholder" % rid)
			if int(row.get("node_index")) != 0 or int(row.get("priority")) != 3:
				bad_rows.append("%s callback wiring" % rid)
	var wiring_bad: Array = []
	for spec in SPEAKERS:
		for key in ["some", "none", "back"]:
			var rid := str(spec[key])
			var row = rows_by_id.get(rid)
			if row == null:
				wiring_bad.append("%s missing" % rid)
				continue
			if str(row.get("speaker")) != str(spec.speaker) or str(row.get("dialogue_id")) != str(spec.tree):
				wiring_bad.append("%s speaker/tree" % rid)
			if key == "back":
				if str(row.get("hint_return")) != "arrived":
					wiring_bad.append("%s callback condition" % rid)
			else:
				var want_state := "some" if key == "some" else "none"
				if int(row.get("node_index")) != int(spec.node) or str(row.get("next_unwalked")) != want_state:
					wiring_bad.append("%s node/state" % rid)
		var tree_res = dlg.get_dialogue(str(spec.tree))
		if tree_res == null or _choice_index(tree_res, HINT_CHOICE) < 0:
			wiring_bad.append("%s tree choice" % str(spec.tree))
		elif int(spec.node) >= tree_res.nodes.size() or str(tree_res.get_node(int(spec.node)).get("speaker", "")) != str(spec.speaker):
			wiring_bad.append("%s tree hint node" % str(spec.tree))
	_check(bad_rows.is_empty(), "every T150 row carries its condition, placeholder and clean ASCII voice", str(bad_rows))
	_check(wiring_bad.is_empty(), "Mag and Haven Tidewright own their hint and callback rows on the right nodes", str(wiring_bad))
	var alt_bad: Array = []
	for spec in ALTERNATES:
		var alt_row = rows_by_id.get(str(spec.alt))
		var base_row = rows_by_id.get(str(spec.base))
		if alt_row == null or base_row == null:
			alt_bad.append("%s missing" % str(spec.alt))
			continue
		if int(alt_row.get("visit_ordinal")) != 1 or int(alt_row.get("priority")) != -1:
			alt_bad.append("%s ordinal/priority" % str(spec.alt))
		if str(alt_row.get("next_unwalked")) != "some":
			alt_bad.append("%s state" % str(spec.alt))
		if int(alt_row.get("node_index")) != int(spec.node) or str(alt_row.get("speaker")) != str(spec.speaker) \
				or str(alt_row.get("dialogue_id")) != str(spec.tree):
			alt_bad.append("%s wiring" % str(spec.alt))
		if str(alt_row.get("text")) == str(base_row.get("text")):
			alt_bad.append("%s repeats the first line" % str(spec.alt))
	_check(alt_bad.is_empty(), "Deep Warden, Village Elder and Concord Herald each carry a second-talk some alternate", str(alt_bad))
	# The lore beat: Mag's node 10, reached from node 2, names the headland lamp.
	var mag_res = dlg.get_dialogue("sundered_salvor_talk")
	var lore_ok := false
	var lore_text := ""
	if mag_res != null and mag_res.nodes.size() == 12:
		var node2_choices: Array = mag_res.get_choices(2)
		for ci in range(node2_choices.size()):
			if str((node2_choices[ci] as Dictionary).get("text", "")) == LORE_CHOICE \
					and int((node2_choices[ci] as Dictionary).get("next_node", -1)) == 10:
				lore_ok = true
		var lore_node: Dictionary = mag_res.get_node(10)
		lore_text = str(lore_node.get("text", ""))
		lore_ok = lore_ok and str(lore_node.get("speaker", "")) == "Mag" \
			and lore_text.find("lantern") >= 0 and lore_text.find("purple crystal") >= 0 \
			and not (lore_node.get("choices", []) as Array).is_empty() \
			and _ascii(lore_text) and _voice_hits(lore_text).is_empty()
	_check(lore_ok, "Mag's tree has the lore beat node 10 (the headland lamp with purple crystal)", lore_text.substr(0, 40))

	# --- Setup the local player body and ledger -----------------------------
	if zm.get_zone(FIRST_PLACE_ID) == null:
		zm.register_zone(ds.get_zone(FIRST_PLACE_ID))
	if zm.get_zone(SECOND_PLACE_ID) == null:
		zm.register_zone(ds.get_zone(SECOND_PLACE_ID))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "More Speakers Probe"
	body.level = 60
	body.name = "MoreSpeakersProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")

	# --- B. EMPTY, PARTIAL, ALL-WALKED --------------------------------------
	var all_ids := _all_place_ids(ds)
	var states := [
		{"name": "empty", "ids": [], "state": "some", "want": "Next unwalked: " + FIRST_PLACE_TITLE},
		{"name": "partial", "ids": [FIRST_PLACE_ID], "state": "some", "want": "Next unwalked: " + SECOND_PLACE_TITLE},
		{"name": "all-walked", "ids": all_ids, "state": "none", "want": "Every place here is walked."},
	]
	var state_bad: Array = []
	for st in states:
		zm.clear_session_visits(PLAYER_ID)
		for pid in st["ids"]:
			zm.note_place_visit(str(pid), PLAYER_ID)
		var ledger: Array = zm.visited_place_ids(PLAYER_ID)
		var want := str(ds.next_unwalked_hint(ledger))
		if want != str(st["want"]):
			state_bad.append("%s helper='%s'" % [st["name"], want])
		for spec in SPEAKERS:
			var tree := str(spec.tree)
			var tree_res = dlg.get_dialogue(tree)
			var hint_ci := _choice_index(tree_res, HINT_CHOICE)
			zm.clear_session_visits(PLAYER_ID)
			for pid in st["ids"]:
				zm.note_place_visit(str(pid), PLAYER_ID)
			dlg.reset_talk_memory()
			if not _start(dlg, tree):
				state_bad.append("%s %s start" % [st["name"], tree])
				continue
			dlg.select_choice(hint_ci)
			var line := str(dlg.get_current_node().get("text", ""))
			var row = rows_by_id[str(spec[st["state"]])]
			var want_line := str(row.resolved_text("", want))
			if line != want_line or line.find(want) < 0 or line.find("{") >= 0:
				state_bad.append("%s %s line='%s'" % [st["name"], str(spec.speaker), line.substr(0, 48)])
			dlg.end_dialogue()
	_check(state_bad.is_empty(),
		"Mag and Haven Tidewright speak the shared hint over empty, partial and all-walked ledgers", str(state_bad))

	# --- C. THE THREE ALTERNATES --------------------------------------------
	var alt_run_bad: Array = []
	zm.clear_session_visits(PLAYER_ID)
	var want_empty := str(ds.next_unwalked_hint(zm.visited_place_ids(PLAYER_ID)))
	for spec in ALTERNATES:
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var hint_ci := _choice_index(tree_res, HINT_CHOICE)
		dlg.reset_talk_memory()
		if hint_ci < 0:
			alt_run_bad.append("%s no hint choice" % tree)
			continue
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var first_line := str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var second_line := str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		var want_first := str(rows_by_id[str(spec.base)].resolved_text("", want_empty))
		var want_second := str(rows_by_id[str(spec.alt)].resolved_text("", want_empty))
		if first_line != want_first:
			alt_run_bad.append("%s first='%s'" % [tree, first_line.substr(0, 40)])
		if second_line != want_second or second_line == first_line or second_line.find(want_empty) < 0:
			alt_run_bad.append("%s second='%s'" % [tree, second_line.substr(0, 40)])
	_check(alt_run_bad.is_empty(),
		"a second ask gives the Deep Warden, Village Elder and Concord Herald their alternate hint line", str(alt_run_bad))

	# --- D. THE CALLBACK, ONCE ----------------------------------------------
	var call_bad: Array = []
	for spec in SPEAKERS:
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var base_text := str(tree_res.get_node(0).get("text", ""))
		var hint_ci := _choice_index(tree_res, HINT_CHOICE)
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
		var want_back := str(rows_by_id[str(spec.back)].resolved_text("", "", FIRST_PLACE_TITLE, ds.get_place_detail(FIRST_PLACE_ID)))
		_start(dlg, tree)
		var back_line := str(dlg.get_current_node().get("text", ""))
		if back_line != want_back or back_line.find(FIRST_PLACE_TITLE) < 0 or back_line.find("{") >= 0 or back_line == base_text:
			call_bad.append("%s callback='%s'" % [tree, back_line.substr(0, 40)])
		dlg.end_dialogue()
		if not dlg.pending_hint_choice(tree).is_empty():
			call_bad.append("%s pending not consumed" % tree)
		_start(dlg, tree)
		if str(dlg.get_current_node().get("text", "")) != base_text:
			call_bad.append("%s callback fired twice" % tree)
		dlg.end_dialogue()
	_check(call_bad.is_empty(),
		"Mag and Haven Tidewright each give one callback naming the hinted place, then greet again", str(call_bad))

	# --- CLEANUP ------------------------------------------------------------
	pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(PLAYER_ID)
	dlg.reset_talk_memory()
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")
	body.queue_free()
	await _frames(2)
	_finish()


func _finish() -> void:
	print("--- WORLD NEXT PLACE MORE SPEAKERS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
