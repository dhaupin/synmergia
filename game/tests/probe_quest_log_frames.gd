## probe_quest_log_frames.gd -- rendered journal receipt for Round 22.
##
## Mounts the REAL QuestUI journal at 1280x720 over the window theme and dark
## backdrop, drives the real Haven chain through QuestService, and saves two
## frames a player sees:
##   round22_quest_log_active.png     ACTIVE tab, the middle step of the Haven
##                                    chain in progress (2/4 Timber) selected
##   round22_quest_log_completed.png  COMPLETE tab, the finished chain with
##                                    the final quest selected and its giver
##                                    reaction line visible
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing,
## so this is a pixel receipt pinned in [untriaged], not a set member.
##
## Run:
##   SYN_QUEST_FRAME_DIR=.../round22_frames \
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_quest_log_frames.gd
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")
const PID := "round22_frame_player"
var _out_dir := ""
var _pass := 0
var _fail := 0
var _qs: Node = null
var _pm: Node = null
var _ui = null
var _fake = null
var _prev_local = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO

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

func _texts(node: Node, out: Array) -> Array:
	if node == null:
		return out
	if node is Label:
		out.append(str((node as Label).text))
	elif node is RichTextLabel:
		out.append(str((node as RichTextLabel).text))
	for c in node.get_children():
		_texts(c, out)
	return out

func _any_contains(lines: Array, needle: String) -> bool:
	for line in lines:
		if str(line).find(needle) >= 0:
			return true
	return false

func _run() -> void:
	_out_dir = OS.get_environment("SYN_QUEST_FRAME_DIR")
	if _out_dir.is_empty():
		_out_dir = "res://captures/agent/round22_frames"
	if _out_dir.begins_with("res://"):
		_out_dir = ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	await process_frame
	await process_frame
	_qs = root.get_node_or_null("QuestService")
	_pm = root.get_node_or_null("PlayerManager")
	var ds = root.get_node_or_null("DataService")
	_assert(_qs != null and _pm != null and ds != null, "QuestService, PlayerManager and DataService are present")
	if _qs == null or _pm == null or ds == null:
		_finish()
		return
	for qid in ["quest_haven_rib_line", "quest_haven_rib_timber", "quest_haven_rib_watch"]:
		_assert(ds.get_quest(qid) != null, "Haven quest record %s resolves" % qid)

	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	_fake = load("res://core/entities/entity.gd").new()
	_fake.entity_id = PID
	if "level" in _fake:
		_fake.level = 5
	_prev_local = _pm.local_player
	_pm.local_player = _fake

	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	var backdrop_layer := CanvasLayer.new()
	backdrop_layer.name = "QuestLogBackdrop"
	backdrop_layer.layer = -5
	root.add_child(backdrop_layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.09, 0.11, 0.15)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop_layer.add_child(backdrop)
	await process_frame

	var layer := CanvasLayer.new()
	layer.name = "QuestLogFrameLayer"
	root.add_child(layer)
	var script: Script = load("res://ui/components/quest_ui.gd")
	_assert(script != null, "quest_ui.gd loads")
	if script == null:
		_finish()
		return
	_ui = script.new()
	_ui.name = "QuestJournalFrame"
	layer.add_child(_ui)
	await _frames(2)

	# Step 1 done, middle step active (2/4 Timber), for the ACTIVE frame.
	_assert(bool(_qs.accept_quest(PID, "quest_haven_rib_line")), "Haven step 1 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.TALK, "npc_blacksmith_village", 1)
	_assert(bool(_qs.turn_in_quest(PID, "quest_haven_rib_line")), "Haven step 1 turns in")
	_assert(bool(_qs.accept_quest(PID, "quest_haven_rib_timber")), "Haven step 2 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.COLLECT, "res_timber", 2)
	_ui.open(PID)
	await _frames(4)
	_ui._on_tab_clicked(0)
	await _frames(1)
	_ui._on_quest_selected("quest_haven_rib_timber")
	await _frames(6)
	var active_texts: Array = _texts(_ui._quest_detail, [])
	_assert(_ui._current_tab == 0, "ACTIVE tab is selected for the active-chain frame")
	_assert(_any_contains(active_texts, "Timber for the Rib Seam"), "active frame detail draws the active quest name")
	_assert(_any_contains(active_texts, "2/4"), "active frame detail draws the live step progress 2/4")
	var active_img: Image = await _grab()
	var active_path: String = _out_dir.path_join("round22_quest_log_active.png")
	_assert(active_img.save_png(active_path) == OK, "saved %s (%dx%d)" % [active_path.get_file(), active_img.get_width(), active_img.get_height()])

	# Finish the chain for the COMPLETE frame.
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.COLLECT, "res_timber", 2)
	_assert(bool(_qs.turn_in_quest(PID, "quest_haven_rib_timber")), "Haven step 2 turns in")
	_assert(bool(_qs.accept_quest(PID, "quest_haven_rib_watch")), "Haven step 3 accepts")
	_qs.update_quest_progress(PID, QuestData.ObjectiveType.KILL, "wolf", 3)
	_assert(bool(_qs.turn_in_quest(PID, "quest_haven_rib_watch")), "Haven step 3 turns in")
	var watch_data = ds.get_quest("quest_haven_rib_watch")
	var reaction := str(watch_data.completion_reaction) if watch_data != null else ""
	_ui._on_tab_clicked(1)
	await _frames(1)
	_ui._on_quest_selected("quest_haven_rib_watch")
	await _frames(6)
	var done_texts: Array = _texts(_ui._quest_detail, [])
	var reaction_node: Node = null
	for child in _ui._quest_detail.get_children():
		if str(child.name) == "QuestReaction":
			reaction_node = child
	_assert(_ui._current_tab == 1, "COMPLETE tab is selected for the completed-chain frame")
	_assert(reaction_node != null and str((reaction_node as Label).text) == reaction and reaction != "",
		"completed frame detail draws the giver reaction line")
	_assert(_any_contains(done_texts, "Teeth at the Lower Rib"), "completed frame detail draws the final quest name")
	var list_names: Array = []
	if _ui._quest_list != null:
		for child in _ui._quest_list.get_children():
			if child is Button:
				list_names.append(str((child as Button).text))
	_assert(_any_contains(list_names, "Timber for the Rib Seam") and _any_contains(list_names, "Teeth at the Lower Rib"),
		"COMPLETE tab lists the finished Haven chain")
	var done_img: Image = await _grab()
	var done_path: String = _out_dir.path_join("round22_quest_log_completed.png")
	_assert(done_img.save_png(done_path) == OK, "saved %s (%dx%d)" % [done_path.get_file(), done_img.get_width(), done_img.get_height()])

	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	_pm.local_player = _prev_local
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	if layer != null and is_instance_valid(layer):
		layer.queue_free()
	if backdrop_layer != null and is_instance_valid(backdrop_layer):
		backdrop_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await _frames(2)
	_finish()

func _finish() -> void:
	print("QuestLogFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
