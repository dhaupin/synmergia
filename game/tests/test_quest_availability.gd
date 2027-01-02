## Regression test: quest availability (QuestService.get_available_quests /
## _get_available_quest_ids).
##
## Round 20 fixed two live defects here:
##  1. DataService.get_all_quests() returns the VALUES (Array[QuestData]),
##     but the code indexed the array BY the value (`all_quests[quest_id]`),
##     an invalid index that aborted the function.
##  2. `quest.get("min_level", 1)` used Resource.get's default argument,
##     which 4.7.2 removed -> runtime "Expected 1 argument(s)".
##
## The contract these functions must honor: iterate the values, key by the
## resource's own `id`, and read exports directly. This test fails on the
## old code (the call aborts and returns null / drops the entry) and passes
## on the fixed code.
##
## Run: godot --headless --path . --script res://tests/test_quest_availability.gd

extends SceneTree

## Preloaded type (a variable cannot be used as a `is` type in GDScript).
const QuestDataScript = preload("res://core/schemas/quest_data.gd")

var _passed: int = 0
var _failed: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var root_node := get_root()
	var qs = root_node.get_node_or_null("QuestService")
	var ds = root_node.get_node_or_null("DataService")
	if qs == null:
		_fail("QuestService autoload missing")
		_finish()
		return
	if ds == null:
		_fail("DataService autoload missing")
		_finish()
		return
	_ok("QuestService + DataService present")

	var all_quests: Array = ds.get_all_quests()
	if all_quests.is_empty():
		_fail("no quests loaded from data/quests")
		_finish()
		return
	_ok("data/quests loaded (%d quests)" % all_quests.size())

	# Locate a level-1 quest and a level-gated quest from the real catalog
	# so the test does not hardcode content.
	var low = null
	var high = null
	for q in all_quests:
		if not (q is QuestDataScript):
			continue
		# Round 25: a faction-gated quest (required_faction set) is not open to a
		# fresh neutral player by law; pick an ungated level-1 quest here and let
		# test_world_factions own the gated-chain receipts.
		if int(q.min_level) <= 1 and str(q.get("required_faction")) == "" and low == null:
			low = q
		elif int(q.min_level) > 1 and high == null:
			high = q
	if low == null:
		_fail("no level-1 quest found to exercise availability")
		_finish()
		return

	var pid := "quest_avail_tester"
	var ids = qs._get_available_quest_ids(pid)
	if not (ids is Array):
		_fail("_get_available_quest_ids did not return an Array (call aborted)")
		_finish()
		return
	_ok("_get_available_quest_ids returned %d ids" % ids.size())

	# Every returned id must be a String that resolves to a real QuestData.
	# The old value-as-key bug appended QuestData objects here instead.
	var all_ids_ok := true
	for id in ids:
		if not (id is String) or ds.get_quest(id) == null:
			all_ids_ok = false
			_fail("returned id is not a resolvable String: %s" % str(id))
			break
	if all_ids_ok:
		_ok("every available id is a String resolving through DataService.get_quest")

	if ids.has(str(low.id)):
		_ok("level-1 quest '%s' is available to a level-1 player" % str(low.id))
	else:
		_fail("level-1 quest '%s' missing from availability" % str(low.id))
	if high != null:
		if not ids.has(str(high.id)):
			_ok("gated quest '%s' (min_level %d) excluded for a level-1 player" % [str(high.id), int(high.min_level)])
		else:
			_fail("gated quest '%s' wrongly available to a level-1 player" % str(high.id))

	# The dict form must carry id/name/description/min_level with the right
	# shapes (the old Resource.get path errored before the dict was built).
	var available = qs.get_available_quests(pid)
	if not (available is Array) or available.is_empty():
		_fail("get_available_quests returned nothing")
		_finish()
		return
	var entry_found := false
	for entry in available:
		if not (entry is Dictionary):
			_fail("get_available_quests entry is not a Dictionary")
			break
		if entry.get("id", null) == str(low.id):
			entry_found = true
			var fields_ok: bool = entry.get("name", "") is String \
				and entry.get("description", "") is String \
				and entry.get("min_level", null) is int \
				and str(entry.get("id")) == str(low.id)
			if fields_ok:
				_ok("dict form carries String id/name/description + int min_level")
			else:
				_fail("dict form has wrong field shapes: %s" % str(entry))
	if not entry_found:
		_fail("level-1 quest '%s' missing from get_available_quests" % str(low.id))

	# The live UI consumer: QuestUI.refresh_quest_list iterates the three
	# tabs' results and feeds each element to a String-typed button
	# builder. The AVAILABLE tab yields Dictionaries, so the UI must
	# normalize to an id -- passing one straight through is a runtime
	# "Cannot convert Dictionary to String" error that leaves the list
	# empty. Assert the tab actually renders buttons.
	var pm = root_node.get_node_or_null("PlayerManager")
	if pm == null:
		_fail("PlayerManager autoload missing (cannot exercise QuestUI)")
		_finish()
		return
	qs._player_quests[pid] = {}
	var fake_player = load("res://core/entities/entity.gd").new()
	fake_player.entity_id = pid
	pm.local_player = fake_player
	# quest_ui.gd references autoload globals, so load() it at RUNTIME
	# (a parse-time preload cannot resolve QuestService in --script mode).
	var qui_script = load("res://ui/components/quest_ui.gd")
	if qui_script == null:
		_fail("quest_ui.gd failed to load")
		_finish()
		return
	var qui = qui_script.new()
	root_node.add_child(qui)
	await process_frame
	qui._current_tab = qui_script.Tab.AVAILABLE
	qui.refresh_quest_list()
	var buttons := 0
	for child in qui._quest_list.get_children():
		if child is Button:
			buttons += 1
	if buttons > 0:
		_ok("QuestUI AVAILABLE tab rendered %d quest buttons" % buttons)
	else:
		_fail("QuestUI AVAILABLE tab rendered no buttons (dict->id normalization broken)")

	# The list button must show the quest's display NAME, not its raw id.
	# _get_quest_name looked up get_quest_progress("", quest_id) -- an empty
	# player id -- so the progress lookup always missed and every tab listed
	# raw ids ("quest_arena_trial") instead of display names.
	var named := false
	for child in qui._quest_list.get_children():
		if child is Button and str(low.display_name) in str(child.text):
			named = true
	if named:
		_ok("QuestUI list button shows the quest display name")
	else:
		_fail("QuestUI list button shows the raw id, not '%s'" % str(low.display_name))

	# Selecting an AVAILABLE quest must show its detail with an Accept button.
	# The quest is not in _player_quests yet, so get_quest_progress() returns
	# {} and the detail used to fall through to the empty state -- the player
	# could see the quest listed but never accept it from the journal.
	qui._show_quest_detail(str(low.id))
	var accept_btn := false
	var giver_row := ""
	var detail_has_title := false
	var stack: Array = [qui._quest_detail]
	while not stack.is_empty():
		var node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
			if child is Button and str(child.text) == "Accept Quest":
				accept_btn = true
			if child is Label and str(child.name) == "QuestGiverRow":
				giver_row = str(child.text)
			if child is Label and str(child.text) == str(low.display_name):
				detail_has_title = true
	# Round 75: the journal does not know which body the hero stands in front
	# of, so a quest with an authored giver is NAMED, never offered as a button
	# (the dialogue door refuses a body that is not the giver). A giverless
	# quest keeps its button.
	var law: String = qui.journal_action(low, QuestDataScript.QuestState.AVAILABLE)
	if law.begins_with("giver:"):
		if detail_has_title and giver_row != "" and not accept_btn:
			_ok("AVAILABLE quest detail shows the title and names the giver")
		else:
			_fail("AVAILABLE quest detail wrong for a givered quest (giver_row='%s' accept=%s title=%s)" % [giver_row, str(accept_btn), str(detail_has_title)])
	elif law == "accept":
		if accept_btn and detail_has_title:
			_ok("AVAILABLE quest detail shows the title + Accept button")
		else:
			_fail("AVAILABLE quest detail missing (accept=%s title=%s)" % [str(accept_btn), str(detail_has_title)])
	else:
		_fail("AVAILABLE quest detail asks for nothing (law='%s')" % law)

	# A wrapped giver/turn-in line in the action row must EXPAND to the detail
	# column: without SIZE_EXPAND_FILL it measured 1 px wide and 231 px tall at
	# 1280x720 (every word on its own line).
	await process_frame
	var action_line_found := false
	var action_line_expands := true
	for child in qui._quest_detail.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Label and str(sub.name) in ["QuestGiverRow", "QuestTurnInRow"]:
					action_line_found = true
					if ((sub as Control).size_flags_horizontal & Control.SIZE_EXPAND_FILL) != Control.SIZE_EXPAND_FILL:
						action_line_expands = false
	if action_line_found:
		if action_line_expands:
			_ok("the wrapped giver/turn-in line expands to the detail column")
		else:
			_fail("the wrapped giver/turn-in line does not expand (a wrapping Label in an HBox collapses to 1 px)")

	# Objectives must render as readable text, not literal BBCode. Two bugs
	# stacked here: (1) the _esc() helpers did
	#     text.replace("[","[lb]").replace("]","[rb]")
	# which corrupted their own "[lb]" tokens ("[lb]" -> "[lb[rb]"), and
	# (2) QuestUI re-escaped the service's already-formatted BBCode and
	# prefixed an invalid "[bullet]" tag. Both leaked "[lb]color=..." into
	# the journal. Assert no objective label carries escape/tag garbage.
	qui._show_quest_detail("quest_intro_core_npcs")
	await process_frame
	var obj_labels := 0
	var obj_clean := true
	var obj_readable := false
	var ostack: Array = [qui._quest_detail]
	while not ostack.is_empty():
		var onode = ostack.pop_back()
		for ochild in onode.get_children():
			ostack.append(ochild)
			if ochild is RichTextLabel:
				obj_labels += 1
				var raw_text: String = str(ochild.text)
				var parsed: String = str(ochild.get_parsed_text())
				if raw_text.contains("[lb") or parsed.contains("[lb") \
						or parsed.contains("[color=") or parsed.contains("[bullet]"):
					obj_clean = false
					_fail("objective label leaks BBCode: %s" % parsed)
				if parsed.contains("Talk to"):
					obj_readable = true
	if obj_labels > 0 and obj_clean:
		_ok("quest objectives render readable text (no [lb]/[color=]/[bullet] leakage)")
	elif obj_labels == 0:
		_fail("no objective RichTextLabels rendered for quest_intro_core_npcs")
	if obj_readable:
		_ok("objective line reads 'Talk to <npc>' in the journal")
	else:
		_fail("objective line did not render readable 'Talk to ...' text")

	# Complete tab must include TURNED-IN (REWARDED) quests, not just
	# objectives-done (COMPLETE). Filtering only COMPLETE made every
	# turned-in quest vanish from the journal entirely.
	qs._player_quests[pid]["quest_wolves_hunt"] = {"state": qs.QuestData.QuestState.REWARDED, "objectives": []}
	qs._player_quests[pid]["quest_intro_core_npcs"] = {"state": qs.QuestData.QuestState.COMPLETE, "objectives": []}
	# Clear the list immediately (refresh_quest_list's queue_free is deferred,
	# so stale AVAILABLE buttons would still be children during iteration and
	# mask a dropped REWARDED quest).
	for child in qui._quest_list.get_children():
		child.free()
	qui._current_tab = qui_script.Tab.COMPLETE
	qui.refresh_quest_list()
	var completed_names := {}
	for child in qui._quest_list.get_children():
		if child is Button:
			completed_names[str(child.text).strip_edges()] = true
	if completed_names.has("Wolf Hunt") and completed_names.has("Meet the People Doing the Work"):
		_ok("Complete tab lists both awaiting-turn-in and turned-in quests")
	else:
		_fail("Complete tab dropped a turned-in quest (saw %s)" % str(completed_names.keys()))
	# The PEARL CHAIN (pearl-industry round): quest_tideline_kelp requires
	# quest_pearl_dive. A level-12 tester with an empty book must see the
	# dive in the roster (its only gate up here is level) while the kelp
	# daily stays chain-locked; after the dive reads REWARDED, the chain
	# gate opens and the kelp daily joins the roster in its place.
	fake_player.level = 12
	qs._player_quests[pid] = {}
	var chain_before: Array = qs._get_available_quest_ids(pid)
	if chain_before.has("quest_pearl_dive") and not chain_before.has("quest_tideline_kelp"):
		_ok("pearl dive available at level 12 while the kelp daily stays chain-locked")
	else:
		_fail("pearl chain availability wrong at level 12: %s" % str(chain_before))
	qs._player_quests[pid]["quest_pearl_dive"] = {"state": qs.QuestData.QuestState.REWARDED, "objectives": []}
	var chain_after: Array = qs._get_available_quest_ids(pid)
	if chain_after.has("quest_tideline_kelp") and not chain_after.has("quest_pearl_dive"):
		_ok("finishing the dive opens the tideline daily in the roster")
	else:
		_fail("tideline chain gate did not open after the dive: %s" % str(chain_after))
	fake_player.level = 1

	qui.queue_free()

	_finish()

func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)

func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)

func _finish() -> void:
	print("--- QUEST AVAILABILITY: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
