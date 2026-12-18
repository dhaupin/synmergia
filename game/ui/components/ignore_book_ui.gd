## IgnoreBookUI - the ignore-book consumer (MenuManager panel)
## The chat moderation surface. '/ignore' existed as a bare command
## with ZERO persistent storage and ZERO listening UI (the list
## evaporated every reboot, and the typed command reported "Unknown
## command" because the chat UI's local star-match never passed it
## on). This round the loop is live: the panel reads and writes
## ChatService.ignore_player/unignore_player, the persisted list
## survives reboots (KV), and both chat surfaces drop blocked
## senders' lines at display time.
##
## Shell law: builds inside UIPanel's standard "Panel/Main" content
## box with an idempotent synchronous build (the ContainerUI lesson),
## the same shell the ChannelSettingsUI rides. The ignore rows sit in
## ONE DragScroll body, so the board keeps its authored height on
## 1280x720 and the base viewport clamp shrinks it to the 92% box on
## 800x450 while the rows scroll.
##
## Round 9 polish: the pane now seats and centres its board, wears the
## shared title/header law, shows a live count line, a centred empty
## card (not a lone "(not ignoring anyone)" line), one tap-floor
## Unignore verb per row card with its own spoken name, and a hint in
## the CaptionLabel variation.

extends "res://ui/components/ui_panel.gd"

class_name IgnoreBookUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")

signal book_changed()

## One authored board: wide enough for the longest player name beside its
## Unignore verb, and tall enough for a short list at the 1280x720 clamp.
const PANEL_W: float = 480.0
const PANEL_H: float = 460.0
## One verb column: every Unignore button shares this width.
const _UNIGNORE_MIN_X: float = 104.0
const EMPTY_TITLE: String = "No one is ignored"
const EMPTY_HINT: String = "Ignored players' chat lines stay hidden from you."
const UNAVAILABLE_TITLE: String = "Ignore book unavailable"
const UNAVAILABLE_HINT: String = "No chat service is running."
const HINT_TEXT: String = "Ignored players' chat lines stay hidden. /unignore <name> also works in chat."

## Build-once content refs (inside the base Panel/Main shell).
var _rows_box: VBoxContainer
var _rows_scroll: ScrollContainer
var _name_input: LineEdit
var _add_button: Button
var _summary_label: Label
var _hint_label: Label
var _empty_card: CenterContainer
var _empty_title: Label
var _empty_hint: Label
var _signals_bound: bool = false

## The panel's identity is set at _ready through the base hook, so an
## unopened panel still has a name, a spoken title and a size.
func _setup_panel() -> void:
	set_title("Ignore Book")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it (the ChannelSettingsUI / TitleUI law).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## Content builds LAZILY here, not in _setup_content: the base shell is
## deferred behind _ready, so a synchronous open right after add_child would
## hit a half-built panel.
func _ensure_content() -> void:
	if _rows_box != null:
		return
	if not has_node("Panel/Main"):
		_setup_base_panel()
	var main := get_node("Panel/Main") as VBoxContainer
	# Find by NAME: the rows ride inside the DragScroll body, so their path is
	# Panel/Main/RowsScroll/IgnoreRows, not a direct child of Main.
	var existing := main.find_child("IgnoreRows", true, false) as VBoxContainer
	if existing == null:
		_build_ui(main)
	else:
		_rows_box = existing
		_rows_scroll = main.find_child("RowsScroll", true, false) as ScrollContainer
		_name_input = main.find_child("NameInput", true, false) as LineEdit
		_add_button = main.find_child("AddButton", true, false) as Button
		_summary_label = main.find_child("Summary", true, false) as Label
		_hint_label = main.find_child("Hint", true, false) as Label
		_empty_card = main.find_child("EmptyState", true, false) as CenterContainer
		_empty_title = main.find_child("EmptyTitle", true, false) as Label
		_empty_hint = main.find_child("EmptyHint", true, false) as Label
	_bind_service_signals()

func _build_ui(shell: VBoxContainer) -> void:
	shell.add_theme_constant_override("separation", UIStyles.space("sm"))

	# The count line: one neutral caption sentence, a polite live region so a
	# change of the list is spoken.
	_summary_label = Label.new()
	_summary_label.name = "Summary"
	_summary_label.text = "No one ignored."
	_summary_label.theme_type_variation = "CaptionLabel"
	UIStyles.set_live_region(_summary_label)
	shell.add_child(_summary_label)

	# The add row: a name field beside the one forward verb, both at the tap
	# floor and in the theme's families (the button used to be a bare
	# Button.new() with no accessible hint).
	var add_row := HBoxContainer.new()
	add_row.name = "AddRow"
	add_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	shell.add_child(add_row)

	_name_input = LineEdit.new()
	_name_input.name = "NameInput"
	_name_input.placeholder_text = "Player name..."
	_name_input.max_length = 48
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	_name_input.text_submitted.connect(_on_name_submitted)
	UIStyles.apply_accessibility(_name_input, "Player name to ignore",
		"Type the exact name of the player whose chat lines you want hidden.")
	add_row.add_child(_name_input)

	_add_button = create_accessible_button("Ignore",
		"Hide this player's chat lines in your view.")
	_add_button.name = "AddButton"
	_add_button.theme_type_variation = "PrimaryButton"
	_add_button.custom_minimum_size = Vector2(_UNIGNORE_MIN_X, maxf(36.0, UIStyles.tap_floor()))
	_add_button.pressed.connect(_on_add_pressed)
	add_row.add_child(_add_button)

	# The rows ride ONE drag-scroll body (the shared law), so a small canvas
	# scrolls them instead of growing the board past the viewport clamp.
	_rows_scroll = DragScroll.new()
	_rows_scroll.name = "RowsScroll"
	_rows_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 3)
	shell.add_child(_rows_scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "IgnoreRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	_rows_scroll.set_content(_rows_box)

	# Empty state: the shared centred card (gold title, caption hint), not a
	# lone "(not ignoring anyone)" line.
	_empty_card = CenterContainer.new()
	_empty_card.name = "EmptyState"
	_empty_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyCard"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 300.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_card.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	_empty_title = Label.new()
	_empty_title.name = "EmptyTitle"
	_empty_title.text = EMPTY_TITLE
	# Single-line labels (ellipsis + tooltip): an autowrap label measures its
	# height at width 0 before the first layout and seats the board past its
	# authored size.
	UIStyles.apply_panel_title(_empty_title)
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_empty_title.tooltip_text = EMPTY_TITLE
	box.add_child(_empty_title)
	_empty_hint = Label.new()
	_empty_hint.name = "EmptyHint"
	_empty_hint.text = EMPTY_HINT
	_empty_hint.tooltip_text = EMPTY_HINT
	_empty_hint.theme_type_variation = "CaptionLabel"
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(_empty_hint)
	_empty_card.visible = false
	shell.add_child(_empty_card)

	# The hint is metadata: the CaptionLabel variation owns its size and muted
	# ink, and it stays one ellipsis-trimmed line with the full sentence in its
	# tooltip (a wrapped hint grew the plate past the clamp).
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = HINT_TEXT
	_hint_label.theme_type_variation = "CaptionLabel"
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint_label.clip_text = true
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.tooltip_text = HINT_TEXT
	shell.add_child(_hint_label)

## The service's own signals drive a refresh of an open book, so /ignore and
## /unignore typed in chat show up here without closing the pane.
func _bind_service_signals() -> void:
	if _signals_bound:
		return
	var svc := _chat_svc()
	if svc == null:
		return
	if svc.has_signal("player_chat_ignored"):
		svc.player_chat_ignored.connect(_on_service_book_changed)
	if svc.has_signal("player_chat_unignored"):
		svc.player_chat_unignored.connect(_on_service_book_changed)
	_signals_bound = true

func _on_service_book_changed(_ignorer_id: String = "", _ignored_id: String = "") -> void:
	if visible:
		_refresh()

func _on_open() -> void:
	_ensure_content()
	_seat_in_canvas()
	if _rows_scroll != null:
		_rows_scroll.scroll_vertical = 0
	_refresh()

func is_showing() -> bool:
	return visible

## Is this panel handling that name right now (receipt convenience)?
func shows_entry(target: String) -> bool:
	if _rows_box == null:
		return false
	for node in _rows_box.find_children("RowName", "Label", true, false):
		if str((node as Label).text) == target:
			return true
	return false

func _on_name_submitted(_text: String) -> void:
	_on_add_pressed()

func _refresh() -> void:
	if _rows_box == null:
		return
	for child in _rows_box.get_children():
		# Leave the box NOW, then free: queue_free alone left the old rows in
		# the tree for a frame, so a refresh stood beside its own old rows.
		_rows_box.remove_child(child)
		child.queue_free()

	var svc_ok: bool = _chat_svc() != null
	var ignored: Array = _chat_ignored_list()
	var has_rows: bool = svc_ok and not ignored.is_empty()
	if _rows_scroll != null and is_instance_valid(_rows_scroll):
		_rows_scroll.visible = has_rows
	if _empty_card != null and is_instance_valid(_empty_card):
		_empty_card.visible = not has_rows
		if _empty_title != null:
			_empty_title.text = EMPTY_TITLE if svc_ok else UNAVAILABLE_TITLE
			_empty_title.tooltip_text = _empty_title.text
		if _empty_hint != null:
			_empty_hint.text = EMPTY_HINT if svc_ok else UNAVAILABLE_HINT
			_empty_hint.tooltip_text = _empty_hint.text
	if _hint_label != null:
		_hint_label.visible = svc_ok
	if _add_button != null:
		_add_button.disabled = not svc_ok
	if _summary_label != null:
		if not svc_ok:
			_summary_label.text = "Chat service unavailable."
		elif has_rows:
			_summary_label.text = "%d %s hidden from your view." % [ignored.size(),
				"player" if ignored.size() == 1 else "players"]
		else:
			_summary_label.text = "No one ignored."
	if not has_rows:
		return
	if _rows_scroll != null and is_instance_valid(_rows_scroll):
		_rows_scroll.scroll_vertical = 0
	for target in ignored:
		_add_row(str(target))

## One ignored player as a row card: the name (one line, ellipsized, full name
## on hover) and one tap-floor GhostButton verb with its own spoken name.
func _add_row(target: String) -> void:
	var card := PanelContainer.new()
	card.name = "Row_%s" % target
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_child(card)

	var row := HBoxContainer.new()
	row.name = "RowBody"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	card.add_child(row)

	var name_label := Label.new()
	name_label.name = "RowName"
	name_label.text = target
	name_label.tooltip_text = target
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	row.add_child(name_label)

	var unignore_btn := create_accessible_button("Unignore",
		"Stop hiding this player's chat lines.")
	unignore_btn.name = "RowButton"
	unignore_btn.theme_type_variation = "GhostButton"
	unignore_btn.custom_minimum_size = Vector2(_UNIGNORE_MIN_X, maxf(36.0, UIStyles.tap_floor()))
	UIStyles.apply_accessibility(unignore_btn, "Unignore %s" % target,
		"Stop hiding this player's chat lines in your view.")
	unignore_btn.pressed.connect(_on_unignore_pressed.bind(target))
	row.add_child(unignore_btn)

func _chat_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("ChatService")) if tree and tree.root else null

func _local_player_id() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var mgr: Node = tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null
	if mgr == null:
		return ""
	var lp: Variant = mgr.get("local_player")
	if lp != null and is_instance_valid(lp):
		return str(lp.get("entity_id"))
	if mgr.has_method("get_local_player_id"):
		return str(mgr.call("get_local_player_id"))
	return ""

func _chat_ignored_list() -> Array:
	var svc := _chat_svc()
	if svc == null or not svc.has_method("get_ignored_players"):
		return []
	return svc.get_ignored_players(_local_player_id())

func _on_add_pressed() -> void:
	var svc := _chat_svc()
	if svc == null or not svc.has_method("ignore_player"):
		return
	var target := str(_name_input.text).strip_edges()
	if target.is_empty():
		return
	_name_input.clear()
	var result: Dictionary = svc.ignore_player(_local_player_id(), target)
	_refresh()
	book_changed.emit()
	# The service's own notify pipeline answers the common failures
	# (self-ignore, duplicates); the command half mirrors them.

func _on_unignore_pressed(target: String) -> void:
	var svc := _chat_svc()
	if svc == null or not svc.has_method("unignore_player"):
		return
	svc.unignore_player(_local_player_id(), target)
	_refresh()
	book_changed.emit()
