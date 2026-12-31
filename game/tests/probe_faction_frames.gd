## probe_faction_frames.gd -- rendered receipt for Round 25 faction consequences.
##
## Mounts the REAL FactionUI, ShopUI, DialogUI and NoticeBoardUI over the real
## services and saves:
##   round25_factions_before.png   FactionUI with Human Alliance at Trusted (100)
##   round25_factions_after.png    FactionUI after promotion to Honoured (250)
##   round25_quartermaster_rank_locked.png  ShopUI at the Haven quartermaster
##                                  with the Honoured-locked Canon Shield selected
##   round25_giver_refused.png     Tamsin's gated offer refusal line below rank
##   round25_giver_offer_after_promotion.png  same offer hub above rank
##   round25_giver_accepted.png    ack node after the gated quest is accepted
##   round25_notice_board_locked.png  Dark Highlands board with greyed gated rows
## Needs a real renderer (Mesa lavapipe under Xvfb); --headless draws nothing.
##
## Run:
##   SYN_FRAME_DIR=$PWD/game/captures/agent/round25_frames \
##   xvfb-run -a -s "-screen 0 1280x720x24" \
##     godot --path game --rendering-driver vulkan --resolution 1280x720 \
##     --script res://tests/probe_faction_frames.gd
extends SceneTree

const DialogueData = preload("res://core/schemas/dialogue_data.gd")
const QuestData = preload("res://core/schemas/quest_data.gd")
const NoticeBoardUI = preload("res://ui/components/notice_board_ui.gd")
const DialogUI = preload("res://ui/components/dialog_ui.gd")
const FACTION_UI: String = "res://ui/social/faction_ui.gd"
const InventoryComponent = preload("res://core/components/inventory_component.gd")

const PID := "round25_frame_player"

var _out_dir := ""
var _pass: int = 0
var _fail: int = 0
var _ds: Node = null
var _qs: Node = null
var _dlg: Node = null
var _fsvc: Node = null
var _es: Node = null
var _inv_svc: Node = null
var _pm: Node = null
var _theme_before: Theme = null
var _size_before := Vector2i.ZERO
var _backdrop: CanvasLayer = null
var _hero = null
var _prev_local = null
var _comp = null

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
	_backdrop.name = "FactionBackdrop"
	_backdrop.layer = -5
	root.add_child(_backdrop)
	var rect := ColorRect.new()
	rect.color = Color(0.09, 0.11, 0.15)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(rect)

func _reset_limit() -> void:
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		qos._rate_limit_buckets.erase(PID)

func _visible_choices() -> Array:
	var raw: Array = _dlg._visible_choices(int(_dlg._current_node))
	return raw

func _root_choice_containing(part: String) -> int:
	var node: Dictionary = _dlg._present_current_node()
	var choices: Array = node.get("choices", [])
	for i in range(choices.size()):
		if choices[i] is Dictionary and str(choices[i].get("text", "")).contains(part):
			return i
	return -1

func _action_choice_index(action_type: int, quest_id: String = "", source_id: String = "") -> int:
	var raw: Array = _visible_choices()
	for i in range(raw.size()):
		var c: Dictionary = raw[i]
		if int(c.get("action_type", 0)) != action_type:
			continue
		var ad: Dictionary = c.get("action_data", {})
		if quest_id != "" and str(ad.get("quest_id", "")) != quest_id:
			continue
		if source_id != "" and str(ad.get("source_id", "")) != source_id:
			continue
		return i
	return -1

func _run() -> void:
	await _frames(2)
	_out_dir = OS.get_environment("SYN_FRAME_DIR")
	if _out_dir == "":
		_out_dir = ProjectSettings.globalize_path("res://captures/agent/round25_frames")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_ds = root.get_node_or_null("DataService")
	_qs = root.get_node_or_null("QuestService")
	_dlg = root.get_node_or_null("DialogService")
	_fsvc = root.get_node_or_null("FactionManager")
	_es = root.get_node_or_null("EntityService")
	_inv_svc = root.get_node_or_null("InventoryService")
	_pm = root.get_node_or_null("PlayerManager")
	if _ds == null or _qs == null or _dlg == null or _fsvc == null or _es == null or _inv_svc == null or _pm == null:
		_assert(false, "required autoloads present")
		_finish()
		return
	await _setup_theme_and_backdrop()

	# Register the four real factions and clean probe state.
	_fsvc._factions.clear()
	_fsvc._player_reputations.erase(PID)
	_fsvc._source_states.erase(PID)
	_fsvc._persist_source_states(PID)
	for path in ["res://data/factions/faction_human.tres", "res://data/factions/faction_akkan.tres", "res://data/factions/faction_neutral.tres", "res://data/factions/faction_synthetic.tres"]:
		var fres = load(path)
		if fres != null:
			_fsvc.register_faction(fres)
	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)

	# Real local player body + bag so DialogService, QuestService and VendorService resolve.
	var E = load("res://core/entities/entity.gd")
	_hero = E.new()
	_hero.entity_id = PID
	_hero.display_name = "Round 25 Probe"
	_hero.entity_type = E.EntityType.PLAYER
	_hero.level = 10
	_hero.name = "Round25ProbeHero"
	root.add_child(_hero)
	_comp = InventoryComponent.new()
	_comp.name = "InventoryComponent"
	_comp.set_owner_id(PID)
	_hero.add_child(_comp)
	await _frames(1)
	if _es.has_method("register_entity"):
		_es.register_entity(_hero, null, PID)
	_inv_svc.register_inventory(PID, _comp)
	_prev_local = _pm.get_local_player() if _pm.has_method("get_local_player") else null
	if _pm.has_method("set_local_player"):
		_pm.set_local_player(_hero)
	await _frames(1)

	# --- 1. Factions pane before and after a promotion ------------------------
	_fsvc.set_reputation(PID, "faction_human", 100)
	_fsvc.set_reputation(PID, "faction_akkan", 0)
	_fsvc.set_reputation(PID, "faction_synthetic", 0)
	_fsvc.set_reputation(PID, "faction_neutral", 0)
	var faction_layer := CanvasLayer.new()
	faction_layer.name = "Round25FactionLayer"
	root.add_child(faction_layer)
	var faction_ui = load(FACTION_UI).new()
	faction_ui.name = "Round25FactionUI"
	faction_layer.add_child(faction_ui)
	await _frames(2)
	faction_ui.open(PID)
	await _frames(4)
	var before_rank := _label_text(faction_ui, "Human Alliance", "RowRank")
	var before_prog := _label_text(faction_ui, "Human Alliance", "RowProgress")
	_assert(before_rank == "Trusted" and before_prog == "Next rank: Honoured at 250 reputation (150 more).",
		"Factions pane before shows Trusted with 150 to Honoured (%s | %s)" % [before_rank, before_prog])
	await _save(await _grab(), "round25_factions_before.png")
	_fsvc.set_reputation(PID, "faction_human", 250)
	await _frames(4)
	var after_rank := _label_text(faction_ui, "Human Alliance", "RowRank")
	var after_prog := _label_text(faction_ui, "Human Alliance", "RowProgress")
	_assert(after_rank == "Honoured" and after_prog == "Next rank: Allied at 500 reputation (250 more).",
		"Factions pane after shows Honoured with 250 to Allied (%s | %s)" % [after_rank, after_prog])
	await _save(await _grab(), "round25_factions_after.png")
	faction_ui.queue_free()
	faction_layer.queue_free()
	await _frames(2)

	# --- 2. Quartermaster with a rank-locked ware selected --------------------
	_fsvc.set_reputation(PID, "faction_human", 100)
	_reset_limit()
	ShopUI.open_shop("vendor_quartermaster_human", PID)
	await _frames(4)
	var shop = root.find_child("ShopUI", true, false)
	_assert(shop != null, "ShopUI mounted for the Haven quartermaster")
	if shop != null:
		var shield_idx := -1
		for i in range(shop._catalog.size()):
			var it = shop._catalog[i].get("item")
			if it != null and str(it.id) == "item_gear_shield_canon":
				shield_idx = i
				break
		_assert(shield_idx >= 0, "the Honoured-locked Canon Shield is on the Haven shelf")
		if shield_idx >= 0:
			shop._select_slot(shield_idx, 0)
			await _frames(4)
			_assert(str(shop._info_label.text).contains("Rank required: Honoured.")
				and str(shop._note_label.text) == "Requires Human Alliance rank Honoured (you are Trusted)",
				"shop info names the rank gate and refusal (%s | %s)" % [str(shop._info_label.text), str(shop._note_label.text)])
		await _save(await _grab(), "round25_quartermaster_rank_locked.png")
	ShopUI.close_shop()
	await _frames(3)

	# --- 3. Gated offer refused at the giver below rank -----------------------
	_fsvc.set_reputation(PID, "faction_human", 0)
	_qs._player_quests.erase(PID)
	var giver := "npc_haven_hull_keeper"
	var tree_id := "haven_hull_keeper_talk"
	var dialog_ui = DialogUI.new()
	dialog_ui.name = "Round25DialogUI"
	root.add_child(dialog_ui)
	await _frames(3)
	_reset_limit()
	_assert(_dlg.start_dialogue(giver, tree_id), "Tamsin dialogue opens for the refusal frame")
	await _frames(2)
	var root_ci := _root_choice_containing("What sworn work has the Alliance for me?")
	_assert(root_ci >= 0, "Tamsin root has the sworn-work choice")
	if root_ci >= 0:
		_dlg.select_choice(root_ci)
		await _frames(3)
		var refuse_ci := _root_choice_containing("I am not yet sworn to you.")
		_assert(refuse_ci >= 0, "below rank the hub offers the refusal choice")
		if refuse_ci >= 0:
			_dlg.select_choice(refuse_ci)
			await _frames(4)
			var refusal_text := str(_dlg._present_current_node().get("text", ""))
			_assert(refusal_text.contains("Not yet") and refusal_text.contains("Trusted"),
				"giver refusal names the required rank (%s)" % refusal_text)
	await _save(await _grab(), "round25_giver_refused.png")
	_dlg.end_dialogue()
	await _frames(2)

	# --- 4. Same quest offered and accepted after promotion --------------------
	_fsvc.set_reputation(PID, "faction_human", 100)
	_reset_limit()
	_dlg.start_dialogue(giver, tree_id)
	await _frames(2)
	root_ci = _root_choice_containing("What sworn work has the Alliance for me?")
	if root_ci >= 0:
		_dlg.select_choice(root_ci)
		await _frames(4)
		_assert(_action_choice_index(DialogueData.DialogActionType.GIVE_QUEST, "quest_haven_alliance_ore") >= 0,
			"above rank the hub shows the accept choice for the gated quest")
	await _save(await _grab(), "round25_giver_offer_after_promotion.png")
	var accept_ci := _action_choice_index(DialogueData.DialogActionType.GIVE_QUEST, "quest_haven_alliance_ore")
	_assert(accept_ci >= 0, "accept choice resolves above rank")
	if accept_ci >= 0:
		_dlg.select_choice(accept_ci)
		await _frames(4)
	var accepted_state: Dictionary = _qs.get_player_quests(PID).get("quest_haven_alliance_ore", {})
	_assert(int(accepted_state.get("state", -1)) == QuestData.QuestState.IN_PROGRESS,
		"the gated quest is IN_PROGRESS after the real dialogue action")
	await _save(await _grab(), "round25_giver_accepted.png")
	_dlg.end_dialogue()
	await _frames(2)
	dialog_ui.queue_free()
	await _frames(2)

	# --- 5. Notice board with greyed gated entries (Dark Highlands) -----------
	_fsvc.set_reputation(PID, "faction_akkan", 0)
	var board_ui = NoticeBoardUI.new()
	board_ui.name = "Round25BoardUI"
	root.add_child(board_ui)
	await _frames(2)
	board_ui.open_board("zone_dark_highlands", PID)
	await _frames(4)
	var gated_rows := 0
	for ch in board_ui._entries_box.get_children():
		if ch is Control and bool(ch.get_meta("gated", false)):
			gated_rows += 1
	_assert(gated_rows >= 1, "Dark Highlands board shows %d greyed gated rows" % gated_rows)
	await _save(await _grab(), "round25_notice_board_locked.png")
	board_ui.close()
	board_ui.queue_free()
	await _frames(2)

	# --- cleanup ---------------------------------------------------------------
	_qs._player_quests.erase(PID)
	_qs._persist_player_quests(PID)
	_fsvc._player_reputations.erase(PID)
	_fsvc._source_states.erase(PID)
	_fsvc._persist_source_states(PID)
	if _hero != null and is_instance_valid(_hero):
		_hero.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	_finish()

func _label_text(root_node: Node, faction_name: String, label_name: String) -> String:
	var list = root_node.find_child("FactionList", true, false)
	if list == null:
		return ""
	for row in list.get_children():
		if not row is Control:
			continue
		var name_lbl = row.find_child("RowName", true, false)
		if name_lbl != null and str((name_lbl as Label).text) == faction_name:
			var lbl = row.find_child(label_name, true, false)
			if lbl != null:
				return str((lbl as Label).text)
	return ""

func _finish() -> void:
	print("--- ROUND 25 FRAME PROBE: %d ok, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
