## probe_boards_lore_frames.gd -- rendered receipt for Round 24 boards and lore.
##
## Mounts the REAL NoticeBoardUI, LoreUI and DialogUI over the real
## DataService / QuestService / LoreService / DialogService and saves:
##   round24_board_<zone>.png       one frame per hub board (11 hubs; the
##                                  Nexus Central frame is the empty-board state)
##   round24_lore_panel.png         one readable lore source opened (read)
##   round24_lore_shelf.png         the Lore shelf with [READ]/[UNREAD] rows
##   round24_highlands_offer.png    new Dark Highlands chain step 1 offer node
##   round24_highlands_turnin.png   same chain step 1 turn-in reaction node
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing.
##
## Run:
##   SYN_FRAME_DIR=$PWD/game/captures/agent/round24_frames \
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_boards_lore_frames.gd
extends SceneTree

const DialogueData = preload("res://core/schemas/dialogue_data.gd")
const QuestData = preload("res://core/schemas/quest_data.gd")
const NoticeBoardUI = preload("res://ui/components/notice_board_ui.gd")
const LoreUI = preload("res://ui/components/lore_ui.gd")
const DialogUI = preload("res://ui/components/dialog_ui.gd")

const PID := "round24_frame_player"
const BOARDS := [
	["zone_village_center", "haven"],
	["zone_starter_plains", "meadowhaven"],
	["zone_forest_meadow", "gloamwood"],
	["zone_gull_island", "gull_island"],
	["zone_sundered_sea", "sundered_sea"],
	["zone_nexus_central", "nexus_central"],
	["zone_dark_highlands", "dark_highlands"],
	["zone_biome_jungle_shrine", "verdant_shrine"],
	["zone_biome_savanna_totem", "golden_veldt"],
	["zone_biome_taiga_stela", "frostpine_stela"],
	["zone_deep_root_camp", "root_camp"],
]

var _out_dir := ""
var _pass: int = 0
var _fail: int = 0
var _ds: Node = null
var _qs: Node = null
var _ls: Node = null
var _dlg: Node = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO
var _backdrop: CanvasLayer = null

func _initialize() -> void:
	call_deferred("_run")

func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s" % msg)

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _save(img: Image, file_name: String) -> void:
	var path: String = _out_dir.path_join(file_name)
	_assert(img.save_png(path) == OK, "saved %s (%dx%d)" % [file_name, img.get_width(), img.get_height()])

func _setup_theme_and_backdrop() -> void:
	var UITheme = load("res://ui/core/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_backdrop = CanvasLayer.new()
	_backdrop.name = "BoardsLoreBackdrop"
	_backdrop.layer = -5
	root.add_child(_backdrop)
	var rect := ColorRect.new()
	rect.color = Color(0.09, 0.11, 0.15)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(rect)

func _root_choice_to(tree, target_node: int) -> int:
	var choices: Array = tree.get_choices(0)
	for ci in range(choices.size()):
		if int((choices[ci] as Dictionary).get("next_node", -1)) == target_node:
			return ci
	return -1

func _action_node(tree, qid: String, action_type: int) -> int:
	for ni in range(tree.nodes.size()):
		var nd: Dictionary = tree.get_node(ni)
		for ch in nd.get("choices", []):
			if ch is Dictionary and int(ch.get("action_type", 0)) == action_type \
					and str((ch.get("action_data", {}) as Dictionary).get("quest_id", "")) == qid:
				return ni
	return -1

func _action_choice(tree, node_index: int, qid: String, action_type: int) -> int:
	if node_index < 0:
		return -1
	var choices: Array = tree.get_choices(node_index)
	for ci in range(choices.size()):
		var ch: Dictionary = choices[ci]
		if int(ch.get("action_type", 0)) == action_type \
				and str((ch.get("action_data", {}) as Dictionary).get("quest_id", "")) == qid:
			return ci
	return -1

func _run() -> void:
	await _frames(2)
	_out_dir = OS.get_environment("SYN_FRAME_DIR")
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://captures/agent/round24_frames")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_ds = root.get_node_or_null("DataService")
	_qs = root.get_node_or_null("QuestService")
	_ls = root.get_node_or_null("LoreService")
	_dlg = root.get_node_or_null("DialogService")
	if _ds == null or _qs == null or _ls == null or _dlg == null:
		_assert(false, "required autoloads present")
		_finish()
		return
	_ls.clear_read(PID, "")
	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	await _setup_theme_and_backdrop()

	# --- 1. Every hub board, fresh player -------------------------------------
	var board_ui = NoticeBoardUI.new()
	board_ui.name = "Round24BoardUI"
	root.add_child(board_ui)
	await _frames(2)
	for spec in BOARDS:
		var zone_id := str(spec[0])
		var short := str(spec[1])
		board_ui.open_board(zone_id, PID)
		await _frames(4)
		var entries: Array = board_ui.current_entries()
		var expected_empty := zone_id == "zone_nexus_central"
		_assert(entries.is_empty() == expected_empty,
			"board %s has %d entries (empty=%s as expected)" % [zone_id, entries.size(), str(entries.is_empty())])
		var img := await _grab()
		await _save(img, "round24_board_%s.png" % short)
		board_ui.close()
		await _frames(2)
	root.remove_child(board_ui)
	board_ui.queue_free()
	await _frames(2)

	# --- 2. One readable lore panel, read state, shelf ------------------------
	var lore_ui = LoreUI.new()
	lore_ui.name = "Round24LoreUI"
	root.add_child(lore_ui)
	await _frames(2)
	lore_ui.open_source("lore_haven_hull_notice", PID, "zone_village_center")
	await _frames(4)
	_assert(_ls.is_read(PID, "lore_haven_hull_notice"), "opening the Haven hull notice records it read")
	var lore_img := await _grab()
	await _save(lore_img, "round24_lore_panel.png")
	_ls.mark_read(PID, "lore_meadowhaven_field_notes")
	_ls.mark_read(PID, "lore_dark_highlands_gate_plaque")
	lore_ui.show_shelf()
	await _frames(4)
	_assert(_ls.read_count(PID) == 3, "three lore sources are read before the shelf frame")
	var shelf_img := await _grab()
	await _save(shelf_img, "round24_lore_shelf.png")
	lore_ui.close()
	root.remove_child(lore_ui)
	lore_ui.queue_free()
	await _frames(2)

	# --- 3. New Dark Highlands chain offer and turn-in dialogue ----------------
	var dialog_ui = DialogUI.new()
	dialog_ui.name = "Round24DialogUI"
	root.add_child(dialog_ui)
	await _frames(3)
	var giver := "npc_highlands_gateward"
	var tree_id := "highlands_gateward_talk"
	var tree = _dlg.get_dialogue(tree_id)
	var qid := "quest_highlands_cairn_count"
	var offer_node := _action_node(tree, qid, DialogueData.DialogActionType.GIVE_QUEST)
	var root_ci := _root_choice_to(tree, offer_node)
	_assert(tree != null and offer_node >= 0 and root_ci >= 0, "Highlands tree resolves its first offer node and root choice")
	_dlg.start_dialogue(giver, tree_id)
	await _frames(2)
	_dlg.select_choice(root_ci)
	await _frames(4)
	var offer_img := await _grab()
	await _save(offer_img, "round24_highlands_offer.png")
	# Complete step 1 through the real quest service, then show the turn-in node.
	_assert(bool(_qs.accept_quest(PID, qid, giver)), "accepted Highlands step 1 for the turn-in frame")
	_dlg.end_dialogue()
	await _frames(2)
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.KILL, "wolf", 3)
	await _frames(2)
	_dlg.start_dialogue(giver, tree_id)
	await _frames(2)
	_dlg.select_choice(root_ci)
	await _frames(2)
	var turn_ci := _action_choice(tree, offer_node, qid, DialogueData.DialogActionType.COMPLETE_QUEST)
	_assert(turn_ci >= 0, "Highlands offer node shows the turn-in choice once step 1 is COMPLETE")
	if turn_ci >= 0:
		_dlg.select_choice(turn_ci)
		await _frames(4)
	var turn_img := await _grab()
	await _save(turn_img, "round24_highlands_turnin.png")
	_dlg.end_dialogue()
	await _frames(2)
	root.remove_child(dialog_ui)
	dialog_ui.queue_free()
	await _frames(2)

	# --- cleanup ---------------------------------------------------------------
	_ls.clear_read(PID, "")
	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	root.theme = _theme_before
	root.size = _size_before
	_finish()

func _finish() -> void:
	print("--- ROUND 24 FRAME PROBE: %d ok, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
