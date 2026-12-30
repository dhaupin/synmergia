# test_world_next_place_return.gd - THE NEXT-PLACE CALLBACK RECEIPT (T142):
#
#   A. THE ROWS: Old Brack (sundered_ferry_talk node 9) and Haven Jeweler
#      (jeweler_haven_intro node 5) gain the opening "Where should I walk
#      next?" choice and one small node with a some row, a second-walk
#      alternate (visit_ordinal 1) and a none row. Five speakers (Deep
#      Warden, Village Elder, Concord Herald, Old Brack, Haven Jeweler) gain
#      a hint_return "arrived" callback on their opening node 0 at priority 3
#      with the {hinted_place} placeholder; Old Brack and the Jeweler also
#      carry a second-walk callback alternate (visit_ordinal 1). Every row is
#      ASCII and keeps the no-technology voice.
#   B. THE RECEIPT, ONCE: for each of the five speakers the opening line is
#      the authored greeting before the hint, stays the greeting after the
#      hint while the place is unwalked, turns into that speaker's own
#      callback naming {hinted_place} after the hinted place is walked, and
#      returns to the greeting on the next talk -- the callback fires once
#      per choice. The callback is consumed on show and reset_talk_memory()
#      clears any pending hint.
#   C. SECOND WALK: asking Old Brack or the Jeweler a second time gives the
#      alternate hint line, and walking that second hint gives the alternate
#      callback line -- no word-for-word repeat on the touched beats. The
#      T138 six hint rows are untouched (priority -1, visit_ordinal 0).
#   D. WEATHER: with no pending hint a weather line still wins on the
#      opening node; with an arrived pending hint the callback speaks first
#      and the weather line returns once it is consumed.
#
# Receipt-lore: script-mode law -- real DataService, real DialogService, real
# ZoneManager visit ledger, real player body.
extends SceneTree

const PLAYER_ID := "next_place_return_probe"
const FIRST_PLACE_ID := "zone_starter_plains"
const FIRST_PLACE_TITLE := "Meadowhaven"
const SECOND_PLACE_ID := "zone_village_center"
const SECOND_PLACE_TITLE := "Haven"
const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]
const HINT_CHOICE := "Where should I walk next?"
const SPEAKERS := [
	{"tree": "deep_warden_greeting", "speaker": "Deep Warden", "node": 11,
		"some": "variant_warden_next_place", "none": "variant_warden_next_place_done",
		"back": "variant_warden_hint_back", "back_b": ""},
	{"tree": "village_elder_greeting", "speaker": "Village Elder", "node": 9,
		"some": "variant_elder_next_place", "none": "variant_elder_next_place_done",
		"back": "variant_elder_hint_back", "back_b": ""},
	{"tree": "concord_herald_intro", "speaker": "Concord Herald", "node": 4,
		"some": "variant_herald_next_place", "none": "variant_herald_next_place_done",
		"back": "variant_herald_hint_back", "back_b": ""},
	{"tree": "sundered_ferry_talk", "speaker": "Old Brack", "node": 9,
		"some": "variant_ferryman_next_place", "some_b": "variant_ferryman_next_place_b",
		"none": "variant_ferryman_next_place_done",
		"back": "variant_ferryman_hint_back", "back_b": "variant_ferryman_hint_back_b"},
	{"tree": "jeweler_haven_intro", "speaker": "Haven Jeweler", "node": 5,
		"some": "variant_jeweler_next_place", "some_b": "variant_jeweler_next_place_b",
		"none": "variant_jeweler_next_place_done",
		"back": "variant_jeweler_hint_back", "back_b": "variant_jeweler_hint_back_b"},
	{"tree": "sundered_salvor_talk", "speaker": "Mag", "node": 9,
		"some": "variant_salvor_next_place", "none": "variant_salvor_next_place_done",
		"back": "variant_salvor_hint_back", "back_b": ""},
	{"tree": "tidewright_fenwick_intro", "speaker": "Haven Tidewright", "node": 5,
		"some": "variant_tidewright_next_place", "none": "variant_tidewright_next_place_done",
		"back": "variant_tidewright_hint_back", "back_b": ""},
	{"tree": "gull_moor_keeper_talk", "speaker": "Moor Keeper", "node": 2,
		"some": "variant_moor_keeper_next_place", "none": "variant_moor_keeper_next_place_done",
		"back": "variant_moor_keeper_hint_back", "back_b": ""},
	{"tree": "gull_cairn_watcher_talk", "speaker": "Cairn Watcher", "node": 2,
		"some": "variant_cairn_watcher_next_place", "none": "variant_cairn_watcher_next_place_done",
		"back": "variant_cairn_watcher_hint_back", "back_b": ""},
	{"tree": "highlands_gateward_talk", "speaker": "Highlands Gateward", "node": 2,
		"some": "variant_gateward_next_place", "none": "variant_gateward_next_place_done",
		"back": "variant_gateward_hint_back", "back_b": ""},
	{"tree": "highlands_stair_keeper_talk", "speaker": "High Tarn Stair Keeper", "node": 2,
		"some": "variant_stair_keeper_next_place", "none": "variant_stair_keeper_next_place_done",
		"back": "variant_stair_keeper_hint_back", "back_b": ""},
	{"tree": "haven_hull_keeper_talk", "speaker": "Haven Hull Keeper", "node": 2,
		"some": "variant_haven_hull_keeper_next_place", "none": "variant_haven_hull_keeper_next_place_done",
		"back": "variant_haven_hull_keeper_hint_back", "back_b": ""},
	{"tree": "meadowhaven_fieldward_talk", "speaker": "Meadowhaven Fieldward", "node": 2,
		"some": "variant_meadowhaven_fieldward_next_place", "none": "variant_meadowhaven_fieldward_next_place_done",
		"back": "variant_meadowhaven_fieldward_hint_back", "back_b": ""},
	{"tree": "gloamwood_woodcutter_talk", "speaker": "Gloamwood Woodcutter", "node": 2,
		"some": "variant_gloamwood_woodcutter_next_place", "none": "variant_gloamwood_woodcutter_next_place_done",
		"back": "variant_gloamwood_woodcutter_hint_back", "back_b": ""},
	{"tree": "sundered_wreck_diver_talk", "speaker": "Wreck Diver", "node": 2,
		"some": "variant_wreck_diver_next_place", "none": "variant_wreck_diver_next_place_done",
		"back": "variant_wreck_diver_hint_back", "back_b": ""},
	{"tree": "savanna_veldt_herder_talk", "speaker": "Veldt Herder", "node": 2,
		"some": "variant_veldt_herder_next_place", "none": "variant_veldt_herder_next_place_done",
		"back": "variant_veldt_herder_hint_back", "back_b": ""},
]
const T142_ROWS := [
	"variant_ferryman_next_place", "variant_ferryman_next_place_b", "variant_ferryman_next_place_done",
	"variant_jeweler_next_place", "variant_jeweler_next_place_b", "variant_jeweler_next_place_done",
	"variant_warden_hint_back", "variant_elder_hint_back", "variant_herald_hint_back",
	"variant_ferryman_hint_back", "variant_ferryman_hint_back_b",
	"variant_jeweler_hint_back", "variant_jeweler_hint_back_b",
]
const T138_HINT_ROWS := [
	"variant_warden_next_place", "variant_elder_next_place", "variant_herald_next_place",
	"variant_warden_next_place_done", "variant_elder_next_place_done", "variant_herald_next_place_done",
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


func _speaker_spec(speaker: String) -> Dictionary:
	for spec in SPEAKERS:
		if str(spec.speaker) == speaker:
			return spec
	return {}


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
	for rid in T142_ROWS:
		if not rows_by_id.has(rid):
			missing.append(rid)
	_check(missing.is_empty(), "all 13 T142 rows load", str(missing))
	var hint_back_rows: Array = []
	for row in ds.get_all_dialogue_variants():
		if str(row.get("hint_return")) != "":
			hint_back_rows.append(row)
	_check(hint_back_rows.size() == 18, "exactly eighteen rows carry the hint_return condition",
		"%d rows" % hint_back_rows.size())
	var bad_rows: Array = []
	for rid in T142_ROWS:
		if not rows_by_id.has(rid):
			continue
		var row = rows_by_id[rid]
		var txt := str(row.get("text"))
		if txt.strip_edges() == "" or not _ascii(txt) or not _voice_hits(txt).is_empty():
			bad_rows.append("%s text/voice" % rid)
		var back := str(row.get("hint_return"))
		if back != "":
			if back != "arrived":
				bad_rows.append("%s hint_return=%s" % [rid, back])
			if txt.find("{hinted_place}") < 0:
				bad_rows.append("%s no {hinted_place}" % rid)
			if int(row.get("node_index")) != 0 or int(row.get("priority")) != 3:
				bad_rows.append("%s callback wiring" % rid)
		else:
			if txt.find("{next_unwalked}") < 0:
				bad_rows.append("%s no {next_unwalked}" % rid)
			if int(row.get("node_index")) <= 0 or int(row.get("priority")) != -1:
				bad_rows.append("%s hint wiring" % rid)
	var wiring_bad: Array = []
	for spec in SPEAKERS:
		for key in ["some", "none", "back"]:
			var rid := str(spec.get(key, ""))
			var row = rows_by_id.get(rid)
			if row == null:
				wiring_bad.append("%s missing" % rid)
				continue
			if str(row.get("speaker")) != str(spec.speaker) or str(row.get("dialogue_id")) != str(spec.tree):
				wiring_bad.append("%s speaker/tree" % rid)
			if key == "back":
				if int(row.get("node_index")) != 0 or str(row.get("hint_return")) != "arrived":
					wiring_bad.append("%s callback node/condition" % rid)
			else:
				var want_state := "some" if key == "some" else "none"
				if int(row.get("node_index")) != int(spec.node) or str(row.get("next_unwalked")) != want_state:
					wiring_bad.append("%s node/state" % rid)
		for key in ["some_b", "back_b"]:
			var alt_id := str(spec.get(key, ""))
			var alt_row = rows_by_id.get(alt_id) if alt_id != "" else null
			if alt_id != "":
				if alt_row == null or int(alt_row.get("visit_ordinal")) != 1:
					wiring_bad.append("%s alternate" % alt_id)
				elif str(alt_row.get("speaker")) != str(spec.speaker) or str(alt_row.get("dialogue_id")) != str(spec.tree):
					wiring_bad.append("%s alternate speaker/tree" % alt_id)
	_check(bad_rows.is_empty(), "every T142 row carries its condition, placeholder and clean ASCII voice", str(bad_rows))
	_check(wiring_bad.is_empty(), "every listed speaker owns its hint, callback and alternate rows on the right nodes", str(wiring_bad))
	var t138_ok := true
	for rid in T138_HINT_ROWS:
		var row = rows_by_id.get(rid)
		if row == null or int(row.get("priority")) != -1 or int(row.get("visit_ordinal")) != 0:
			t138_ok = false
	_check(t138_ok, "the six T138 hint rows stay intact (priority -1, no alternate added)")
	var trees_ok := true
	for spec in SPEAKERS:
		var tree_res = dlg.get_dialogue(str(spec.tree))
		if tree_res == null or _choice_index(tree_res, HINT_CHOICE) < 0:
			trees_ok = false
			continue
		if int(spec.node) >= tree_res.nodes.size():
			trees_ok = false
			continue
		var node: Dictionary = tree_res.get_node(int(spec.node))
		if str(node.get("speaker", "")) != str(spec.speaker):
			trees_ok = false
		if str(spec.tree) in ["sundered_ferry_talk", "jeweler_haven_intro", "sundered_salvor_talk", "tidewright_fenwick_intro"]:
			if (node.get("choices", []) as Array).is_empty():
				trees_ok = false
	_check(trees_ok, "all %d trees offer Where should I walk next and reach their hint node with the right speaker" % SPEAKERS.size())

	# --- Setup the local player body and ledger -----------------------------
	if zm.get_zone(FIRST_PLACE_ID) == null:
		zm.register_zone(ds.get_zone(FIRST_PLACE_ID))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Next Place Return Probe"
	body.level = 60
	body.name = "NextPlaceReturnProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")

	# --- B. THE RECEIPT, ONCE -----------------------------------------------
	var receipt_bad: Array = []
	for spec in SPEAKERS:
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var base_text := str(tree_res.get_node(0).get("text", ""))
		var hint_ci := _choice_index(tree_res, HINT_CHOICE)
		zm.clear_session_visits(PLAYER_ID)
		dlg.reset_talk_memory()
		# Before the hint: the authored greeting.
		if not _start(dlg, tree) or str(dlg.get_current_node().get("text", "")) != base_text:
			receipt_bad.append("%s greeting before hint" % tree)
			dlg.end_dialogue()
			continue
		dlg.end_dialogue()
		# Ask where to walk: the shared hint, recorded as pending.
		if not _start(dlg, tree):
			receipt_bad.append("%s start for hint" % tree)
			continue
		dlg.select_choice(hint_ci)
		var hint_line := str(dlg.get_current_node().get("text", ""))
		var some_row = rows_by_id[str(spec.some)]
		var want_hint := str(some_row.resolved_text("", "Next unwalked: " + FIRST_PLACE_TITLE))
		if hint_line != want_hint:
			receipt_bad.append("%s hint line '%s'" % [tree, hint_line.substr(0, 40)])
		var pending: Dictionary = dlg.pending_hint_choice(tree)
		if str(pending.get("place_id", "")) != FIRST_PLACE_ID or str(pending.get("title", "")) != FIRST_PLACE_TITLE:
			receipt_bad.append("%s pending=%s" % [tree, str(pending)])
		dlg.end_dialogue()
		# Still unwalked: greeting stays, nothing consumed.
		if not _start(dlg, tree) or str(dlg.get_current_node().get("text", "")) != base_text:
			receipt_bad.append("%s greeting before walk" % tree)
		dlg.end_dialogue()
		# Walk the hinted place and arrive back at the speaker.
		zm.note_place_visit(FIRST_PLACE_ID, PLAYER_ID)
		var back_row = rows_by_id[str(spec.back)]
		var want_back := str(back_row.resolved_text("", "", FIRST_PLACE_TITLE, ds.get_place_detail(FIRST_PLACE_ID)))
		if not _start(dlg, tree):
			receipt_bad.append("%s start for callback" % tree)
			continue
		var back_line := str(dlg.get_current_node().get("text", ""))
		if back_line != want_back or back_line.find(FIRST_PLACE_TITLE) < 0 or back_line.find("{") >= 0 \
				or back_line == base_text:
			receipt_bad.append("%s callback line '%s'" % [tree, back_line.substr(0, 40)])
		dlg.end_dialogue()
		if not dlg.pending_hint_choice(tree).is_empty():
			receipt_bad.append("%s pending not consumed" % tree)
		# Next talk: the callback does not fire a second time.
		if not _start(dlg, tree):
			receipt_bad.append("%s start after callback" % tree)
			continue
		var after_line := str(dlg.get_current_node().get("text", ""))
		if after_line != base_text:
			receipt_bad.append("%s callback fired twice '%s'" % [tree, after_line.substr(0, 40)])
		dlg.end_dialogue()
		# The reset clears a pending hint.
		dlg.reset_talk_memory()
		dlg.note_hint_choice(tree, FIRST_PLACE_ID, FIRST_PLACE_TITLE)
		dlg.reset_talk_memory()
		if not dlg.pending_hint_choice(tree).is_empty():
			receipt_bad.append("%s reset leaves pending" % tree)
	_check(receipt_bad.is_empty(),
		"each speaker greets, hints, stays greeting before the walk, gives one callback naming the hinted place, then greets again",
		str(receipt_bad))

	# --- C. SECOND WALK -----------------------------------------------------
	var second_bad: Array = []
	for spec in SPEAKERS:
		var alt_some := str(spec.get("some_b", ""))
		if alt_some == "":
			continue
		var tree := str(spec.tree)
		var tree_res = dlg.get_dialogue(tree)
		var hint_ci := _choice_index(tree_res, HINT_CHOICE)
		var base_text := str(tree_res.get_node(0).get("text", ""))
		zm.clear_session_visits(PLAYER_ID)
		dlg.reset_talk_memory()
		# First hint and walk.
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var first_hint := str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		zm.note_place_visit(FIRST_PLACE_ID, PLAYER_ID)
		_start(dlg, tree)
		var first_back := str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		# Second ask: the alternate hint line names the second unwalked place.
		_start(dlg, tree)
		dlg.select_choice(hint_ci)
		var second_hint := str(dlg.get_current_node().get("text", ""))
		var alt_some_row = rows_by_id[alt_some]
		var want_second_hint := str(alt_some_row.resolved_text("", "Next unwalked: " + SECOND_PLACE_TITLE))
		if second_hint != want_second_hint or second_hint == first_hint:
			second_bad.append("%s second hint '%s'" % [tree, second_hint.substr(0, 40)])
		dlg.end_dialogue()
		# Walk the second hinted place: the alternate callback line.
		zm.note_place_visit(SECOND_PLACE_ID, PLAYER_ID)
		_start(dlg, tree)
		var second_back := str(dlg.get_current_node().get("text", ""))
		var want_second_back := str(rows_by_id[str(spec.back_b)].resolved_text("", "", SECOND_PLACE_TITLE, ds.get_place_detail(SECOND_PLACE_ID)))
		if second_back != want_second_back or second_back == first_back or second_back.find(SECOND_PLACE_TITLE) < 0:
			second_bad.append("%s second callback '%s'" % [tree, second_back.substr(0, 40)])
		dlg.end_dialogue()
		_start(dlg, tree)
		if str(dlg.get_current_node().get("text", "")) != base_text:
			second_bad.append("%s callback after second walk repeats" % tree)
		dlg.end_dialogue()
	_check(second_bad.is_empty(),
		"a second walk of the branch repeats no touched line word for word (hint alternate and callback alternate)",
		str(second_bad))

	# --- D. WEATHER ---------------------------------------------------------
	zm.clear_session_visits(PLAYER_ID)
	dlg.reset_talk_memory()
	dlg.set_weather_band_override("cloudy")
	dlg.set_weather_event_override("fog_mystery")
	var brack_res = dlg.get_dialogue("sundered_ferry_talk")
	var brack_hint_ci := _choice_index(brack_res, HINT_CHOICE)
	_start(dlg, "sundered_ferry_talk")
	var cloudy_row = rows_by_id["variant_ferryman_cloudy"]
	var cloudy_line := str(dlg.get_current_node().get("text", ""))
	_check(cloudy_line == str(cloudy_row.get("text")),
		"with no pending hint a weather line still speaks on the opening node", cloudy_line.substr(0, 40))
	dlg.select_choice(brack_hint_ci)
	dlg.end_dialogue()
	zm.note_place_visit(FIRST_PLACE_ID, PLAYER_ID)
	_start(dlg, "sundered_ferry_talk")
	var callback_line := str(dlg.get_current_node().get("text", ""))
	var want_callback := str(rows_by_id["variant_ferryman_hint_back"].resolved_text("", "", FIRST_PLACE_TITLE, ds.get_place_detail(FIRST_PLACE_ID)))
	_check(callback_line == want_callback and callback_line != cloudy_line,
		"an arrived callback speaks ahead of the weather line, then the weather line returns",
		callback_line.substr(0, 40))
	dlg.end_dialogue()
	_start(dlg, "sundered_ferry_talk")
	var cloudy_b = rows_by_id["variant_ferryman_cloudy_b"]
	_check(str(dlg.get_current_node().get("text", "")) == str(cloudy_b.get("text")),
		"after the callback is consumed the weather line returns (its second-talk row)")
	dlg.end_dialogue()
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")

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
	print("--- WORLD NEXT PLACE RETURN RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
