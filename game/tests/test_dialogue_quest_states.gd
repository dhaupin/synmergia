# test_dialogue_quest_states.gd - THE STATE-AWARE HAND-OFF RECEIPT (round 24)
#
#   A. Every round 24 seat dialogue carries a quest_states hand-off node with
#      distinct before / read / done lines and the node's own text as before.
#   B. With the real DialogService and QuestService, the hand-off node speaks:
#        before  -- no record (not accepted) and IN_PROGRESS;
#        read    -- COMPLETE (stone read, turn-in pending);
#        done    -- REWARDED (turned in).
#      The accept choice accepts, the complete choice turns in, and the three
#      spoken lines differ from each other.
#
# Run: godot --headless --path . --script res://tests/test_dialogue_quest_states.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const PLAYER_ID := "r24_dialogue_quest_states_probe"
const BRANCH_TEXT := "What do you need of me?"
const SEATS := [
	{"seat": "Haven Shore", "npc": "npc_haven_shore_warden", "dialogue": "haven_shore_warden_talk", "quest": "quest_hook_haven_shore", "readable": "lore_haven_shore_first_stone"},
	{"seat": "Nexus Central", "npc": "npc_nexus_gate_warden", "dialogue": "nexus_gate_warden_talk", "quest": "quest_hook_nexus_central", "readable": "lore_nexus_central_gate_plaque"},
	{"seat": "Emberreach Arch", "npc": "npc_emberreach_surveyor", "dialogue": "emberreach_surveyor_talk", "quest": "quest_hook_emberreach_arch", "readable": "lore_emberreach_arch_boundary"},
	{"seat": "Golden Veldt", "npc": "npc_veldt_totem_keeper", "dialogue": "veldt_totem_keeper_talk", "quest": "quest_hook_veldt_totem", "readable": "lore_savanna_totem_paint"},
	{"seat": "Verdant Shrine", "npc": "npc_verdant_shrine_warden", "dialogue": "verdant_shrine_warden_talk", "quest": "quest_hook_verdant_shrine", "readable": "lore_jungle_shrine_foundation"},
	{"seat": "Drowned Causeway", "npc": "npc_drowned_causeway_surveyor", "dialogue": "drowned_causeway_surveyor_talk", "quest": "quest_hook_drowned_causeway", "readable": "lore_drowned_causeway_crossing"},
	{"seat": "Gull Island", "npc": "npc_gull_cairn_surveyor", "dialogue": "gull_cairn_surveyor_talk", "quest": "quest_hook_gull_island", "readable": "lore_gull_island_survey_cairn"},
	{"seat": "High Tarn", "npc": "npc_high_tarn_warden", "dialogue": "high_tarn_warden_talk", "quest": "quest_hook_high_tarn", "readable": "lore_high_tarn_spill_weir"},
	{"seat": "Taiga Stela", "npc": "npc_taiga_stela_warden", "dialogue": "taiga_stela_warden_talk", "quest": "quest_hook_taiga_stela", "readable": "lore_taiga_stela_rune"},
	{"seat": "Pale Cairn", "npc": "npc_pale_cairn_wayman", "dialogue": "pale_cairn_wayman_talk", "quest": "quest_hook_pale_cairn", "readable": "lore_tundra_cairn_traveller"},
	{"seat": "Gloamwood Meadow", "npc": "npc_gloamwood_meadow_warden", "dialogue": "gloamwood_meadow_warden_talk", "quest": "quest_hook_gloamwood_meadow", "readable": "lore_gloamwood_meadow_stile"},
	{"seat": "Novo Concord", "npc": "npc_novo_concord_strand_clerk", "dialogue": "novo_concord_strand_clerk_talk", "quest": "quest_hook_novo_concord", "readable": "lore_novo_concord_strand_ledger"},
	{"seat": "Sundered Strait", "npc": "npc_sundered_tide_keeper", "dialogue": "sundered_tide_keeper_talk", "quest": "quest_hook_sundered_strait", "readable": "lore_sundered_strait_tide_beacon"},
	{"seat": "Home Ring Saddle", "npc": "npc_home_ring_saddle_keeper", "dialogue": "home_ring_saddle_keeper_talk", "quest": "quest_home_ring_saddle_walk", "readable": "lore_home_ring_saddle_stone"},
	{"seat": "Home Ring Pass", "npc": "npc_home_ring_pass_keeper", "dialogue": "home_ring_pass_keeper_talk", "quest": "quest_home_ring_pass_walk", "readable": "lore_home_ring_pass_cairn"},
	{"seat": "Home Ring High Shoulder", "npc": "npc_home_ring_shoulder_keeper", "dialogue": "home_ring_shoulder_keeper_talk", "quest": "quest_home_ring_high_shoulder_walk", "readable": "lore_home_ring_high_shoulder_waymark"},
	{"seat": "Deep Root Hearth", "npc": "npc_deep_root_hearth_keeper", "dialogue": "deep_root_hearth_keeper_talk", "quest": "quest_deep_root_hearth_walk", "readable": "lore_root_camp_hearth_note"},
	{"seat": "Deep Root Arch", "npc": "npc_deep_root_arch_keeper", "dialogue": "deep_root_arch_keeper_talk", "quest": "quest_deep_root_arch_walk", "readable": "lore_deep_root_root_arch"},
	{"seat": "Deep Root Cistern", "npc": "npc_deep_root_cistern_keeper", "dialogue": "deep_root_cistern_keeper_talk", "quest": "quest_deep_root_cistern_walk", "readable": "lore_deep_root_cistern_rim"},
	{"seat": "Deep Root Lake", "npc": "npc_deep_root_lake_keeper", "dialogue": "deep_root_lake_keeper_talk", "quest": "quest_deep_root_lake_walk", "readable": "lore_deep_root_lake_bank"},
]

var _pass: int = 0
var _fail: int = 0
var _body: Node3D = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS ", msg)
	else:
		_fail += 1
		print("  FAIL ", msg, ((" | " + detail) if detail != "" else ""))


func _finish() -> void:
	print("--- DIALOGUE QUEST STATES: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _choice_index(dlg, text: String) -> int:
	var cur: Dictionary = dlg.get_current_node()
	var choices: Array = cur.get("choices", [])
	for i in range(choices.size()):
		if str((choices[i] as Dictionary).get("text", "")) == text:
			return i
	return -1


func _choice_index_containing(dlg, part: String) -> int:
	var cur: Dictionary = dlg.get_current_node()
	var choices: Array = cur.get("choices", [])
	for i in range(choices.size()):
		if str((choices[i] as Dictionary).get("text", "")).contains(part):
			return i
	return -1


func _start(dlg, npc_id: String, dialogue_id: String) -> bool:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PLAYER_ID)
	return dlg.start_dialogue(npc_id, dialogue_id)


func _state(qs, qid: String) -> int:
	var progress: Dictionary = qs.get_quest_progress(PLAYER_ID, qid)
	if progress.is_empty():
		return -1
	return int(progress.get("state", -1))


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	var qs = root.get_node_or_null("QuestService")
	var pm = root.get_node_or_null("PlayerManager")
	if ds == null or dlg == null or qs == null or pm == null:
		_check(false, "required autoloads present (DataService/DialogService/QuestService/PlayerManager)")
		_finish()
		return
	_check(true, "required autoloads present")
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)

	var player_script := GDScript.new()
	player_script.source_code = "extends Node3D\nvar entity_id: String = 'r24_dialogue_quest_states_probe'\nvar entity_type: int = 1\nvar display_name: String = 'Quest States Probe'\nvar player_id: String = 'r24_dialogue_quest_states_probe'\nvar seed: int = 0\nvar gold: int = 0\nvar experience: int = 0\nvar level: int = 1\nfunc add_gold(a: int) -> void:\n\tgold += a\nfunc add_experience(a: int) -> void:\n\texperience += a\n"
	player_script.reload()
	_body = player_script.new()
	_body.name = "DialogueQuestStatesProbeBody"
	root.add_child(_body)
	await process_frame
	pm.set_local_player(_body)

	for spec in SEATS:
		var seat := str(spec["seat"])
		var npc_id := str(spec["npc"])
		var dialogue_id := str(spec["dialogue"])
		var quest_id := str(spec["quest"])
		var readable_id := str(spec["readable"])
		var npc = ds.get_npc(npc_id)
		var tree = dlg.get_dialogue(dialogue_id)
		var quest = ds.get_quest(quest_id)
		_check(npc != null and tree != null and quest != null,
			"%s: NPC, dialogue and quest records load" % seat)
		if npc == null or tree == null or quest == null:
			continue
		# A seat quest that closes a chain keeps its previous_quest_id gate (the
		# round 22 chain law). Seed the earlier links as turned in so this seat's
		# own before/read/done hand-off is tested the way a player reaches it.
		var chain_prev := str(quest.previous_quest_id)
		var chain_guard := 0
		while chain_prev != "" and chain_guard < 8:
			var pdata: Dictionary = qs._player_quests.get(PLAYER_ID, {})
			pdata[chain_prev] = {"state": QuestData.QuestState.REWARDED}
			qs._player_quests[PLAYER_ID] = pdata
			var prev_quest = ds.get_quest(chain_prev)
			chain_prev = str(prev_quest.previous_quest_id) if prev_quest != null else ""
			chain_guard += 1
		var handoff: Dictionary = tree.get_node(3)
		var states: Variant = handoff.get("quest_states", {})
		var before := ""
		var read_line := ""
		var done_line := ""
		if states is Dictionary:
			var st: Dictionary = states
			before = str(st.get("before", ""))
			read_line = str(st.get("read", ""))
			done_line = str(st.get("done", ""))
		_check(str(npc.display_name).find(",") > 0 and str(npc.role_title) != "" and str(npc.faction_id) != "",
			"%s: speaker is named with role and faction labels" % seat)
		_check(states is Dictionary and str((states as Dictionary).get("quest_id", "")) == quest_id
			and before != "" and read_line != "" and done_line != ""
			and before != read_line and before != done_line and read_line != done_line
			and str(handoff.get("text", "")) == before,
			"%s: quest_states holds distinct before/read/done lines and the base text is before" % seat)

		# Before (no record): the branch speaks the before line.
		_check(_start(dlg, npc_id, dialogue_id), "%s: dialogue starts before accept" % seat)
		var branch_i := _choice_index(dlg, BRANCH_TEXT)
		_check(branch_i >= 0, "%s: greeting has the errand branch" % seat)
		var before_spoken := ""
		if branch_i >= 0:
			dlg.select_choice(branch_i)
			before_spoken = str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_check(before_spoken == before, "%s: hand-off speaks the before line with no record" % seat, before_spoken)

		# Accept through the real dialogue action: IN_PROGRESS still speaks before.
		_start(dlg, npc_id, dialogue_id)
		var accept_i := _choice_index_containing(dlg, "(Accept)")
		_check(accept_i >= 0, "%s: greeting offers the accept choice" % seat)
		if accept_i >= 0:
			dlg.select_choice(accept_i)
		var accepted_text := str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_check(_state(qs, quest_id) == QuestData.QuestState.IN_PROGRESS,
			"%s: accept action moves the quest to IN_PROGRESS" % seat)
		_check(accepted_text == before, "%s: hand-off still speaks before while in progress" % seat, accepted_text)

		# Read the stone: COMPLETE speaks read, not the errand again.
		qs.update_quest_progress(PLAYER_ID, QuestData.ObjectiveType.EXPLORE, readable_id, 1)
		_check(_state(qs, quest_id) == QuestData.QuestState.COMPLETE,
			"%s: reading %s completes the quest" % [seat, readable_id])
		_start(dlg, npc_id, dialogue_id)
		var read_branch := _choice_index(dlg, BRANCH_TEXT)
		var read_spoken := ""
		if read_branch >= 0:
			dlg.select_choice(read_branch)
			read_spoken = str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_check(read_spoken == read_line and read_spoken != before,
			"%s: hand-off speaks the read line before turn-in" % seat, read_spoken)

		# Turn in through the dialogue: REWARDED speaks done, not the errand again.
		_start(dlg, npc_id, dialogue_id)
		var complete_i := _choice_index_containing(dlg, "(Complete)")
		_check(complete_i >= 0, "%s: greeting offers the complete choice" % seat)
		var done_spoken := ""
		if complete_i >= 0:
			dlg.select_choice(complete_i)
			done_spoken = str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_check(_state(qs, quest_id) == QuestData.QuestState.REWARDED,
			"%s: complete action turns the quest in to REWARDED" % seat)
		_check(done_spoken == done_line and done_spoken != read_line and done_spoken != before,
			"%s: hand-off speaks the done line after turn-in" % seat, done_spoken)

		# A later visit still speaks done.
		_start(dlg, npc_id, dialogue_id)
		var done_branch := _choice_index(dlg, BRANCH_TEXT)
		var done_again := ""
		if done_branch >= 0:
			dlg.select_choice(done_branch)
			done_again = str(dlg.get_current_node().get("text", ""))
		dlg.end_dialogue()
		_check(done_again == done_line, "%s: a later visit still speaks done" % seat, done_again)

		qs._player_quests.erase(PLAYER_ID)
		qs._persist_player_quests(PLAYER_ID)

	dlg.end_dialogue()
	qs._player_quests.erase(PLAYER_ID)
	qs._persist_player_quests(PLAYER_ID)
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(null)
	if _body != null and is_instance_valid(_body):
		root.remove_child(_body)
		_body.queue_free()
	await process_frame
	_finish()
