## test_quest_ui_readout.gd - the journal panel a player opens with J.
##
## The tracker has its own gate (`test_quest_tracker`). This one grades the
## FULL journal: the row in the list, the detail column behind it, and the
## honesty of both. Four defects are pinned here, each fail-first on the tree
## that shipped them:
##
##   1 THE REWARD WAS NEVER SHOWN. `QuestData.get_reward_summary()` had zero
##     callers and the detail drew only title, type, description, objectives and
##     buttons -- a player could not see what a quest pays before accepting it,
##     though the panel's own accessibility text promised "objectives, rewards".
##     The row must also match what the turn-in actually PAYS: Wolf Hunt authors
##     gold/experience BOTH in the structured `rewards` array and in the scalar
##     `gold_reward`/`xp_reward` exports, and the service pays the array with
##     the scalars as a fallback. A naive summary fold prints "150 XP" twice.
##   2 THE LIST NEVER HEARD THE SERVICE LEAVE. `quest_reset` (a repeatable's
##     cadence elapsed) and `quest_failed` (a half-done one expired) had no
##     journal listener, so a quest the service had erased kept its row.
##   3 THE REPAINT STACKED. `_show_quest_detail` cleared with `queue_free()`
##     alone, so the old rows and the new ones lived in the box together until
##     the frame ended.
##   4 THE TEXT SCALE COMPOUNDED. The settings pass multiplied the CURRENT font
##     size instead of a captured base (2x twice = 4x) and ignored its own
##     `text_scale` argument.
##
## Run:
##   godot --headless --path game --script res://tests/test_quest_ui_readout.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const QuestData = preload("res://core/schemas/quest_data.gd")

const QUEST_ID := "quest_wolves_hunt"
const QUEST_NAME := "Wolf Hunt"
const PLAYER := "quest_ui_readout_player"

var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _qs = null
var _ds = null
var _pm = null
var _ui = null
var _prev_local = null
var _paid: Array = []


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _finish() -> void:
	if _done:
		return
	_done = true
	if _qs != null:
		_qs._player_quests.erase(PLAYER)
		_qs._persist_player_quests(PLAYER)
	if _pm != null:
		_pm.local_player = _prev_local
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_quest_ui_readout")


## A box's direct child by node name (the detail column is rebuilt, so a lookup
## per read is honest).
func _child_named(parent: Node, wanted: String) -> Node:
	if parent == null:
		return null
	for child in parent.get_children():
		if str(child.name) == wanted:
			return child
	return null


## Every label-ish text in a subtree, so a leg can ask "is this string drawn?"
func _texts(node: Node, out: Array) -> Array:
	if node == null:
		return out
	if node is Label:
		out.append(str((node as Label).text))
	elif node is RichTextLabel:
		out.append(str((node as RichTextLabel).text))
	elif node is Button:
		out.append(str((node as Button).text))
	for child in node.get_children():
		_texts(child, out)
	return out


func _any_contains(lines: Array, needle: String) -> bool:
	for line in lines:
		if str(line).contains(needle):
			return true
	return false


func _count_contains(lines: Array, needle: String) -> int:
	var found := 0
	for line in lines:
		if str(line).contains(needle):
			found += 1
	return found


func _quest_buttons() -> Array:
	var out: Array = []
	if _ui == null or _ui._quest_list == null:
		return out
	for child in _ui._quest_list.get_children():
		# A row that is on its way out must not count (that is leg 3).
		if child is Button and not child.is_queued_for_deletion():
			out.append(child)
	return out


func _run() -> void:
	var root_node := get_root()
	_ds = root_node.get_node_or_null("DataService")
	_qs = root_node.get_node_or_null("QuestService")
	_pm = root_node.get_node_or_null("PlayerManager")
	_check("the quest services mount (Data, Quest, PlayerManager)",
		_ds != null and _qs != null and _pm != null,
		"data=%s quest=%s player_manager=%s" % [str(_ds), str(_qs), str(_pm)])
	if _ds == null or _qs == null or _pm == null:
		_finish()
		return
	if not _ds._loaded:
		_ds.load_all_data()
	var data: QuestData = _ds.get_quest(QUEST_ID)
	_check("the shipped starter quest resolves", data != null, "%s -> %s" % [QUEST_ID, str(data)])
	if data == null:
		_finish()
		return

	# --- a hero the panel can see -------------------------------------------
	var fake = load("res://core/entities/entity.gd").new()
	fake.entity_id = PLAYER
	if "level" in fake:
		fake.level = 5
	_prev_local = _pm.local_player
	_pm.local_player = fake
	_qs._player_quests.erase(PLAYER)
	_qs.quest_rewarded.connect(func(pid, _qid, rewards):
		if str(pid) == PLAYER:
			_paid.append(rewards))

	# The panel references autoload globals, so it is loaded at RUNTIME: a
	# parse-time preload cannot resolve them in --script mode.
	var ui_script = load("res://ui/components/quest_ui.gd")
	_check("quest_ui.gd loads", ui_script != null)
	if ui_script == null:
		_finish()
		return
	_ui = ui_script.new()
	root_node.add_child(_ui)
	await process_frame
	await process_frame
	_check("the journal mounts in JOURNAL mode with a tab row and a list",
		_ui.mode == ui_script.Mode.JOURNAL and _ui._tab_bar != null and _ui._quest_list != null,
		"mode=%d tabs=%s list=%s" % [int(_ui.mode), str(_ui._tab_bar), str(_ui._quest_list)])
	_check("the panel sees the local hero", str(_ui._local_entity_id()) == PLAYER,
		"local_entity_id='%s'" % str(_ui._local_entity_id()))

	# --- 1. the list and the detail ----------------------------------------
	var accepted: bool = bool(_qs.accept_quest(PLAYER, QUEST_ID))
	_check("the quest is accepted through the real service", accepted)
	if not accepted:
		_finish()
		return
	_qs.update_quest_progress(PLAYER, QuestData.ObjectiveType.KILL, "Wolf", 3)
	await process_frame
	_ui._current_tab = ui_script.Tab.ACTIVE
	_ui.refresh_quest_list()
	await process_frame
	var names: Array = []
	for btn in _quest_buttons():
		names.append(str(btn.text))
	_check("the ACTIVE tab lists the quest by its display name",
		_any_contains(names, QUEST_NAME), "rows=%s" % str(names))

	_ui._show_quest_detail(QUEST_ID)
	await process_frame
	var detail_texts: Array = _texts(_ui._quest_detail, [])
	_check("the detail draws the quest title",
		_any_contains(detail_texts, QUEST_NAME), "lines=%s" % str(detail_texts))
	_check("the detail draws the objective with its live progress (3/10)",
		_any_contains(detail_texts, "3/10"), "lines=%s" % str(detail_texts))

	# The reward row: present, counted once per form, and naming real items.
	var rewards_row := _child_named(_ui._quest_detail, "QuestRewards")
	var reward_text: String = str(rewards_row.text) if rewards_row != null and rewards_row is Label else ""
	_check("the detail draws a reward row", rewards_row != null and reward_text.strip_edges() != "",
		"row=%s text='%s'" % [str(rewards_row), reward_text])
	var xp_mentions := reward_text.count("150 XP")
	var gold_mentions := reward_text.count("100 Gold")
	_check("the reward row states each form ONCE (the array wins, the scalars fall back)",
		xp_mentions == 1 and gold_mentions == 1,
		"xp_mentions=%d gold_mentions=%d text='%s'" % [xp_mentions, gold_mentions, reward_text])
	var cloak = _ds.get_item("item_gear_cloak_canon")
	var cloak_name: String = str(cloak.display_name) if cloak != null and "display_name" in cloak else ""
	_check("the reward row names the item it pays, not its id",
		reward_text.contains("Item:") and cloak_name != "" and reward_text.contains(cloak_name)
			and not reward_text.contains("item_gear_cloak_canon"),
		"cloak='%s' text='%s'" % [cloak_name, reward_text])
	var in_progress_actions: Array = _texts(_ui._quest_detail, [])
	_check("an in-progress quest offers Abandon",
		_any_contains(in_progress_actions, "Abandon"), "lines=%s" % str(in_progress_actions))

	# --- 3. the repaint does not stack ------------------------------------
	_ui._show_quest_detail(QUEST_ID)
	# No frame yet: a clear that only queues the free leaves the OLD rows in the
	# box, so the same box would hold two titles and two reward rows.
	var titles_now := 0
	for child in _ui._quest_detail.get_children():
		if str(child.name) == "QuestTitle":
			titles_now += 1
	_check("a repaint clears the detail box in the same frame (no stacked rows)",
		titles_now == 1, "titles_in_box=%d children=%d" % [titles_now, _ui._quest_detail.get_child_count()])
	await process_frame

	# --- a long title stays inside the column ------------------------------
	var kept_name: String = str(data.display_name)
	data.display_name = "Wolf Hunt of the Long Meadow " + "Banner ".repeat(14)
	_ui._show_quest_detail(QUEST_ID)
	await process_frame
	var title_label := _child_named(_ui._quest_detail, "QuestTitle") as Control
	var panel_width: float = float(_ui.get_panel().size.x)
	var title_min: float = float(title_label.get_minimum_size().x) if title_label != null else -1.0
	_check("a long quest name wraps instead of pushing the column wider",
		title_label != null and title_min <= panel_width + 1.0,
		"title_min=%.1f panel=%.1f autowrap=%d" % [title_min, panel_width,
			int(title_label.autowrap_mode) if title_label != null else -1])
	data.display_name = kept_name

	# --- 4. the text scale is the argument, and it does not compound --------
	if not _ui._tab_buttons.is_empty():
		var base: int = (_ui._tab_buttons[0] as Button).get_theme_font_size("font_size")
		_ui.update_accessibility_settings(false, 2.0, false)
		_ui.update_accessibility_settings(false, 2.0, false)
		var after_twice: int = (_ui._tab_buttons[0] as Button).get_theme_font_size("font_size")
		_check("two settings passes at 2x draw 2x, not 4x",
			base > 0 and after_twice == int(round(float(base) * 2.0)),
			"base=%d after_two_passes=%d want=%d" % [base, after_twice, int(round(float(base) * 2.0))])
		_ui.update_accessibility_settings(false, 1.5, false)
		var after_half: int = (_ui._tab_buttons[0] as Button).get_theme_font_size("font_size")
		_check("the panel honours its text_scale ARGUMENT, not the global setting",
			after_half == int(round(float(base) * 1.5)),
			"base=%d after_1_5=%d want=%d" % [base, after_half, int(round(float(base) * 1.5))])
		_ui.update_accessibility_settings(false, 1.0, false)
	else:
		_check("the journal builds a tab row to scale", false)

	# --- turn in: what the panel promised is what the hero is PAID ----------
	_qs.update_quest_progress(PLAYER, QuestData.ObjectiveType.KILL, "Wolf", 7)
	await process_frame
	var state: int = int(_qs.get_quest_progress(PLAYER, QUEST_ID).get("state", -1))
	_check("ten wolves complete the quest objectives",
		state == QuestData.QuestState.COMPLETE, "state=%d" % state)
	_ui._show_quest_detail(QUEST_ID)
	await process_frame
	var complete_actions: Array = _texts(_ui._quest_detail, [])
	# Round 75: a quest with an authored turn-in body is paid AT that body, so
	# the journal names it and offers no button that would bypass the giver law
	# of the dialogue door.
	_check("a completed quest names the body that takes it back",
		_any_contains(complete_actions, "Ready to hand in to Village Elder"),
		"lines=%s" % str(complete_actions))
	_check("a completed quest offers no Turn In button",
		not _any_contains(complete_actions, "Turn In"), "lines=%s" % str(complete_actions))
	var complete_rewards := _child_named(_ui._quest_detail, "QuestRewards")
	_check("the reward row survives the completed state",
		complete_rewards != null, "row=%s" % str(complete_rewards))

	var paid_ok: bool = bool(_qs.turn_in_quest(PLAYER, QUEST_ID))
	await process_frame
	_check("the turn-in is accepted", paid_ok and not _paid.is_empty(),
		"paid_events=%d" % _paid.size())
	var paid: Dictionary = _paid[0] if not _paid.is_empty() else {}
	var paid_xp: int = int(paid.get("experience", -1))
	var paid_gold: int = int(paid.get("gold", -1))
	_check("the panel's '150 XP' is the experience the turn-in paid",
		paid_xp == 150 and reward_text.contains("%d XP" % paid_xp),
		"paid_experience=%d row='%s'" % [paid_xp, reward_text])
	_check("the panel's '100 Gold' is the gold the turn-in paid",
		paid_gold == 100 and reward_text.contains("%d Gold" % paid_gold),
		"paid_gold=%d row='%s'" % [paid_gold, reward_text])
	var paid_items: Array = paid.get("items", [])
	_check("the paid summary carries the cloak the row named",
		not paid_items.is_empty() and str(paid_items[0].get("id", "")) == "item_gear_cloak_canon",
		"paid_items=%s" % str(paid_items))

	# --- 2. the list hears the service leave -------------------------------
	_ui._current_tab = ui_script.Tab.COMPLETE
	_ui.refresh_quest_list()
	await process_frame
	var complete_rows: Array = []
	for btn in _quest_buttons():
		complete_rows.append(str(btn.text))
	_check("the turned-in quest is in the Complete tab",
		_any_contains(complete_rows, QUEST_NAME), "rows=%s" % str(complete_rows))

	# The service's own reset law: erase, then announce. This is exactly what
	# QuestService._on_reset_due does when a repeatable's cadence elapses.
	_qs._player_quests.get(PLAYER, {}).erase(QUEST_ID)
	_qs.quest_reset.emit(PLAYER, QUEST_ID)
	await process_frame
	var after_reset: Array = []
	for btn in _quest_buttons():
		after_reset.append(str(btn.text))
	_check("a quest that leaves the service leaves the list with no reopen",
		not _any_contains(after_reset, QUEST_NAME), "rows=%s" % str(after_reset))

	# --- the empty states name themselves ---------------------------------
	_ui.refresh_quest_list()
	await process_frame
	var empty_rows: Array = _texts(_ui._list_empty_host, [])
	_check("an empty tab says so",
		_any_contains(empty_rows, "No quests"), "lines=%s" % str(empty_rows))
	# ONE empty state at a time. The detail's card says "pick a quest on the
	# left", so it is only true while the list has something to pick: with an
	# empty tab the journal drew both cards at once and the detail pointed at a
	# column with nothing in it (1280x720 frame, no hero / no quests).
	_ui._show_empty_detail()
	await process_frame
	var empty_detail: Array = _texts(_ui._detail_empty_host, [])
	_check("an empty list draws NO detail card (one empty state at a time)",
		not _any_contains(empty_detail, "Select a quest"), "lines=%s" % str(empty_detail))

	# ...and the card returns the moment there IS something to select, so the
	# suppression above is about the LIST being empty, not about the card dying.
	var re_accepted: bool = bool(_qs.accept_quest(PLAYER, QUEST_ID))
	_check("the quest is accepted again for the unselected-detail leg", re_accepted)
	_ui._current_tab = ui_script.Tab.ACTIVE
	_ui.refresh_quest_list()
	await process_frame
	_ui._show_empty_detail()
	await process_frame
	var back_detail: Array = _texts(_ui._detail_empty_host, [])
	_check("an unselected detail says so while the list has a quest",
		_any_contains(back_detail, "Select a quest"), "lines=%s" % str(back_detail))


	# THE EMPTY CARD FILLS ITS COLUMN. The detail's card was built in a
	# CenterContainer, which sizes a child to the child's own minimum, so a 220 px
	# card floated in a ~900 px empty pane (1280x720 frame) and read as a stray
	# note. The card spans the column now; the measure is the CARD's width against
	# the COLUMN's, after a layout pass.
	# THE EMPTY CARD FILLS ITS COLUMN, and this leg reads the SHAPE because a
	# --script run has no laid-out rect (the panel is added to the root with no
	# size, so every child measures 0). The detail's card used to be built in a
	# CenterContainer, which sizes a child to the child's own minimum: a 220 px
	# card floating in a ~900 px pane (1280x720 frame). It now sits between two
	# expand spacers and stretches, so the WIDTH comes from the column.
	var hosts: Array = _ui._detail_empty_host.get_children()
	var host: Node = hosts[hosts.size() - 1] if not hosts.is_empty() else null
	var card: Control = null
	if host != null and host.get_child_count() == 3:
		card = host.get_child(1) as Control
	_check("the detail's empty card is hosted between two expand spacers",
		host is VBoxContainer and card is PanelContainer,
		"host=%s children=%d" % [str(host), host.get_child_count() if host else -1])
	_check("the detail's empty card takes its width from the column",
		card != null and card.size_flags_horizontal == Control.SIZE_EXPAND_FILL
			and card.custom_minimum_size.x == 0.0,
		"flags=%d min_x=%.1f" % [int(card.size_flags_horizontal) if card else -1,
			card.custom_minimum_size.x if card else -1.0])
	_check("the card is centred vertically by both spacers",
		host != null and host.get_child_count() == 3
			and (host.get_child(0) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL
			and (host.get_child(2) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL,
		"host=%s" % str(host))
	_check("the card is centred vertically by both spacers",
		host != null and host.get_child_count() == 3
			and (host.get_child(0) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL
			and (host.get_child(2) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL,
		"host=%s" % str(host))
	_check("the card is centred vertically by both spacers",
		host != null and host.get_child_count() == 3
			and (host.get_child(0) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL
			and (host.get_child(2) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL,
		"host=%s" % str(host))
	_check("the card is centred vertically by both spacers",
		host != null and host.get_child_count() == 3
			and (host.get_child(0) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL
			and (host.get_child(2) as Control).size_flags_vertical == Control.SIZE_EXPAND_FILL,
		"host=%s" % str(host))
	# AN EMPTY COLUMN SHOWS ITS CARD INSTEAD OF ITS SCROLL. The card used to be built
	# inside the column's ScrollContainer, which sizes a child to the child's MINIMUM, so
	# the card's expand spacers had nothing to expand into (measured on the real 500x450
	# pane: a 101 px host at the top of a 322 px column). The card is a SIBLING of the
	# scroller now, and the two swap.
	_ui._show_empty_detail()
	await process_frame
	_check("an empty detail column shows its card instead of its scroll",
		not _ui._detail_scroll.visible and _ui._detail_empty_host.visible,
		"scroll=%s host=%s" % [str(_ui._detail_scroll.visible), str(_ui._detail_empty_host.visible)])
	_ui._show_quest_detail(QUEST_ID)
	await process_frame
	_check("a filled detail column scrolls again",
		_ui._detail_scroll.visible and not _ui._detail_empty_host.visible,
		"scroll=%s host=%s" % [str(_ui._detail_scroll.visible), str(_ui._detail_empty_host.visible)])
	# The list column follows the same law, read off `_list_selectable`.
	_ui._list_selectable = false
	_ui._sync_column_fill()
	_check("an empty list column shows its card instead of its scroll",
		not _ui._list_scroll.visible and _ui._list_empty_host.visible,
		"scroll=%s host=%s" % [str(_ui._list_scroll.visible), str(_ui._list_empty_host.visible)])
	_ui._list_selectable = true
	_ui._sync_column_fill()
	_check("a list with rows scrolls again",
		_ui._list_scroll.visible and not _ui._list_empty_host.visible,
		"scroll=%s host=%s" % [str(_ui._list_scroll.visible), str(_ui._list_empty_host.visible)])
	_finish()
