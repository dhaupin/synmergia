## NoticeBoardUI -- the readable panel for a settlement notice board (round 24).
##
## Lists every quest offered or ready to turn in in the board's zone, by
## giver name, one short line and the reward. Accepting stays with the giver's
## dialogue. Refreshes live from QuestService signals (accept, complete,
## reward, unlock, fail, reset), so a quest that becomes available or is
## turned in updates an open board without reopening it.
extends "res://ui/components/ui_panel.gd"

class_name NoticeBoardUI

const NoticeBoardLaw = preload("res://core/world/notice_board_law.gd")
const PANEL_W: float = 580.0
const PANEL_H: float = 580.0

var _zone_id: String = ""
var _entries: Array = []
var _board: Resource = null
var _entries_box: VBoxContainer = null
var _scroll: ScrollContainer = null
var _intro_label: Label = null
var _empty_label: Label = null
var _hint_label: Label = null
var _signals_wired: bool = false


func _ready() -> void:
	super._ready()
	_wire_quest_signals()


func _setup_panel() -> void:
	set_title("Notice Board")
	set_panel_size(Vector2(PANEL_W, PANEL_H))


func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	if main == null:
		return
	main.add_theme_constant_override("separation", UIStyles.space("sm"))
	_intro_label = Label.new()
	_intro_label.name = "NoticeBoardIntro"
	_intro_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_intro_label.theme_type_variation = "MutedLabel"
	main.add_child(_intro_label)
	_scroll = ScrollContainer.new()
	_scroll.name = "NoticeBoardScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(PANEL_W - 48.0, 360.0)
	main.add_child(_scroll)
	_entries_box = VBoxContainer.new()
	_entries_box.name = "NoticeBoardEntries"
	_entries_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entries_box.add_theme_constant_override("separation", UIStyles.space("sm"))
	_scroll.add_child(_entries_box)
	_empty_label = Label.new()
	_empty_label.name = "NoticeBoardEmpty"
	_empty_label.text = "No work is posted here right now."
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.theme_type_variation = "MutedLabel"
	main.add_child(_empty_label)
	_hint_label = Label.new()
	_hint_label.name = "NoticeBoardHint"
	_hint_label.text = "Ask the giver named above to take the work. The board only keeps the list."
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.theme_type_variation = "MutedLabel"
	main.add_child(_hint_label)
	_refresh()


func _svc(node_name: String) -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))


func _wire_quest_signals() -> void:
	if _signals_wired:
		return
	var qs := _svc("QuestService")
	if qs == null:
		return
	_signals_wired = true
	for spec in [
		["quest_accepted", 2], ["quest_updated", 4], ["quest_completed", 2],
		["quest_rewarded", 3], ["quest_failed", 3], ["quest_reset", 2],
		["quest_unlocked", 2],
	]:
		var sig := str(spec[0])
		if not qs.has_signal(sig):
			continue
		var argc: int = int(spec[1])
		match argc:
			2:
				qs.connect(sig, func(_a, _b): _on_quest_changed())
			3:
				qs.connect(sig, func(_a, _b, _c): _on_quest_changed())
			4:
				qs.connect(sig, func(_a, _b, _c, _d): _on_quest_changed())


func _on_quest_changed() -> void:
	if _is_open and visible:
		_refresh()


## The zone whose work this board lists.
func set_board_zone(zone_id: String) -> void:
	_zone_id = zone_id


func current_entries() -> Array:
	return _entries.duplicate(true)


func open_board(zone_id: String, player_id: String) -> void:
	_zone_id = zone_id
	open(player_id)


func _on_open() -> void:
	_wire_quest_signals()
	_refresh()


func _refresh() -> void:
	if _entries_box == null:
		return
	for child in _entries_box.get_children():
		_entries_box.remove_child(child)
		child.queue_free()
	_board = NoticeBoardLaw.board_for_zone(_zone_id)
	var board_title := "Notice Board"
	if _board != null:
		board_title = str(_board.display_name)
		if _intro_label != null:
			_intro_label.text = str(_board.intro)
	set_title(board_title)
	_entries = NoticeBoardLaw.entries_for(_zone_id, _player_id)
	for entry in _entries:
		_entries_box.add_child(_make_row(entry))
	if _empty_label != null:
		_empty_label.visible = _entries.is_empty()
	if _scroll != null:
		_scroll.visible = not _entries.is_empty()


func _make_row(entry: Dictionary) -> PanelContainer:
	var row := PanelContainer.new()
	row.name = "NoticeBoardRow"
	row.set_meta("quest_id", str(entry.get("quest_id", "")))
	row.set_meta("giver_id", str(entry.get("giver_id", "")))
	row.set_meta("kind", str(entry.get("kind", "")))
	var gated: bool = bool(entry.get("gated", false))
	row.set_meta("gated", gated)
	if gated:
		row.modulate = UIStyles.COLORS.dim
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", UIStyles.space("xs"))
	row.add_child(col)
	var head := HBoxContainer.new()
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(head)
	var title := Label.new()
	title.name = "QuestTitle"
	title.text = str(entry.get("title", ""))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	title.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled if gated else UIStyles.COLORS.accent_gold)
	head.add_child(title)
	var badge := Label.new()
	badge.name = "BoardBadge"
	if gated:
		badge.text = "Locked"
	else:
		badge.text = "Turn in" if str(entry.get("kind", "")) == "turn_in" else "Available"
	badge.theme_type_variation = "MutedLabel"
	head.add_child(badge)
	var giver := Label.new()
	giver.name = "GiverName"
	giver.text = "Giver: " + str(entry.get("giver_name", ""))
	giver.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	giver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(giver)
	var line := Label.new()
	line.name = "BoardLine"
	line.text = str(entry.get("line", ""))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.theme_type_variation = "MutedLabel"
	col.add_child(line)
	var reward := Label.new()
	reward.name = "BoardReward"
	reward.text = str(entry.get("reward", ""))
	reward.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reward.add_theme_color_override("font_color", UIStyles.COLORS.accent_green)
	col.add_child(reward)
	if gated:
		var reason := Label.new()
		reason.name = "BoardReason"
		reason.text = str(entry.get("reason", ""))
		reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reason.theme_type_variation = "MutedLabel"
		col.add_child(reason)
	return row
