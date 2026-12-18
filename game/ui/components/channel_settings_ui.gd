## ChannelSettingsUI - the channel-mute consumer (MenuManager panel)
## The incoming-lines volume knob. Every chat channel can hide its
## live lines in YOUR view only (receive-side; your own sends ride
## the normal pipeline). System stays unmuteable: it is the game's
## error and announcement voice. The panel reads and writes
## ChatService.set_channel_muted/is_channel_muted, the persisted
## settings row (chat:settings:<viewer>) survives reboots, and the
## panel re-renders on the service's own channel_settings_changed
## signal -- the signal's consumer is real, so the emit is too.
##
## Shell law: builds inside UIPanel's standard "Panel/Main" content
## box with an idempotent synchronous build (the ContainerUI lesson),
## the same shell the IgnoreBookUI rides.

extends "res://ui/components/ui_panel.gd"

class_name ChannelSettingsUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")

signal settings_changed()

## One authored board: wide enough for the longest channel name beside its
## state word and verb. The rows sit in a DragScroll, so the board takes its
## authored 656 px on 1280x720 and the base viewport clamp shrinks it to the
## 92% box on 800x450 (the rows scroll instead of forcing the board taller).
const PANEL_W: float = 460.0
const PANEL_H: float = 656.0
## One verb column: every Mute/Unmute button shares this width.
const _TOGGLE_MIN_X: float = 88.0
const _STATE_MIN_X: float = 72.0
## The hint sentence is trimmed to fit the board (it carries the full words in
## its tooltip); the old long copy wrapped and grew the plate past the clamp.
const HINT_TEXT: String = "Mute hides a channel's lines in your view only. /mute <channel> also works."

## Build-once content refs (inside the base Panel/Main shell).
var _rows_box: VBoxContainer
var _rows_scroll: ScrollContainer
var _hint_label: Label

## The row's state word: same column, right-aligned, on the CaptionLabel
## variation (caption rung, secondary ink) so "shown"/"hidden" never competes
## with the channel name and never paints a colour of its own.
func _row_state(text: String) -> Label:
	var state := Label.new()
	state.name = "RowState"
	state.text = text
	state.theme_type_variation = "CaptionLabel"
	state.custom_minimum_size.x = _STATE_MIN_X
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return state

## The tap floor for a row verb. The button box alone draws 39 px at
## 1280x720, under the 44 px finger floor every other panel's actions take.
func _row_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

## Guard against double-connections (the shell can re-_ready the
## same instance when the funnel re-opens it).
var _signals_bound: bool = false

## The panel's identity is set at _ready through the base hook, so an
## unopened panel still has a name, a spoken title and a size.
func _setup_panel() -> void:
	set_title("Channel Settings")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it. Without this the 400x608 plate drew at the glass
## corner (measured at 1280x720: rect (0,0)).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## Content builds LAZILY here, not in _setup_content: the base shell is
## deferred behind _ready, so a synchronous open right after add_child would
## hit a half-built panel. This is why the class overrides no hook with a
## `pass` body (the shell law every MenuManager panel follows).
func _ensure_content() -> void:
	if _rows_box != null:
		return
	if not has_node("Panel/Main"):
		_setup_base_panel()
	var main := get_node("Panel/Main") as VBoxContainer
	# Find by NAME: the rows ride inside the DragScroll body, so their path is
	# Panel/Main/RowsScroll/ChannelRows, not a direct child of Main.
	var existing := main.find_child("ChannelRows", true, false) as VBoxContainer
	if existing == null:
		_build_ui(main)
	else:
		_rows_box = existing
		_rows_scroll = main.find_child("RowsScroll", true, false) as ScrollContainer
		_hint_label = main.find_child("Hint", true, false) as Label
	_bind_service_signals()

func _build_ui(shell: VBoxContainer) -> void:
	_rows_box = VBoxContainer.new()
	_rows_box.name = "ChannelRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	# The rows ride ONE drag-scroll body (the shared law), so a small canvas
	# scrolls them instead of growing the board past the viewport clamp.
	_rows_scroll = DragScroll.new()
	_rows_scroll.name = "RowsScroll"
	_rows_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 5)
	_rows_scroll.set_content(_rows_box)
	shell.add_child(_rows_scroll)

	# The hint is metadata: the CaptionLabel variation owns its size and muted
	# ink, and it stays one ellipsis-trimmed line with the full sentence in its
	# tooltip (a wrapped hint grew the plate past the 1280x720 clamp).
	_hint_label = Label.new()
	_hint_label.name = "Hint"
	_hint_label.text = HINT_TEXT
	_hint_label.theme_type_variation = "CaptionLabel"
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint_label.clip_text = true
	_hint_label.custom_minimum_size.x = 0
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.tooltip_text = HINT_TEXT
	shell.add_child(_hint_label)

func _bind_service_signals() -> void:
	if _signals_bound:
		return
	var svc := _chat_svc()
	if svc != null and svc.has_user_signal("channel_settings_changed"):
		svc.channel_settings_changed.connect(_on_service_settings_changed)
		_signals_bound = true

## The service's own signal drives this panel's refresh -- not a
## private re-read, the exact loop the no-void law asks for.
func _on_service_settings_changed(_viewer_id: String, _channel: int) -> void:
	_refresh()
	settings_changed.emit()

func _on_open() -> void:
	_ensure_content()
	_seat_in_canvas()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	if _rows_scroll != null:
		_rows_scroll.scroll_vertical = 0
	_refresh_floor_sizes()
	_refresh()

## The pane is built while the world boots, often before the window has its
## final size, so the tap floor baked into the row verbs can be stale. Re-read
## it on every open and resize (the guild pane's law).
func _refresh_floor_sizes() -> void:
	if _rows_box == null:
		return
	var floor_h: float = _row_floor()
	for child in _rows_box.get_children():
		var btn := child.get_node_or_null("RowButton") as Button
		if btn != null and is_instance_valid(btn):
			btn.custom_minimum_size.y = floor_h

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

func is_showing() -> bool:
	return visible

## Is this panel presenting a mute row for that channel label right
## now (receipt convenience)?
func shows_channel(channel_label: String) -> bool:
	if _rows_box == null:
		return false
	for child in _rows_box.get_children():
		if child is HBoxContainer:
			for entry in child.get_children():
				if entry is Label and str(entry.name) == "RowName" and str(entry.text) == channel_label:
					return true
	return false

## A centered titled card for the one state with no rows: the same empty card
## every other board shows (gold title, caption hint), not a lone warning line.
func _make_empty_card(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.name = "EmptyState"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 280.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return center

func _refresh() -> void:
	if _rows_box == null:
		return
	for child in _rows_box.get_children():
		# Leave the box NOW, then free: queue_free alone left the old rows in
		# the tree for a frame, so the fresh twin was renamed Row_Trade2 and
		# the accessibility tree saw every channel twice.
		_rows_box.remove_child(child)
		child.queue_free()

	var catalog := _channel_catalog()
	if catalog.is_empty():
		# No chat service, no rows: name the refusal in the shared empty card
		# instead of an empty pane.
		_rows_box.add_child(_make_empty_card("Channels unavailable",
			"No chat service is running."))
		if _hint_label != null:
			_hint_label.visible = false
		return
	if _hint_label != null:
		_hint_label.visible = true
	for channel in catalog:
		_add_row(channel)
	_refresh_floor_sizes()

## The channels this panel offers one row each: every current chat
## channel except System, which is appended last, protected, with the
## reason on the label. The enum is the service's own truth (read
## through the instance so the panel never re-derives channel ids).
func _channel_catalog() -> Array:
	var svc := _chat_svc()
	var catalog: Array = []
	if svc == null or not svc.has_method("get_channel_name"):
		return catalog
	var ch_enum: Dictionary = svc.Channel
	for channel in ch_enum.values():
		if channel == ch_enum.SYSTEM:
			continue
		catalog.append({"channel": channel, "label": str(svc.get_channel_name(channel))})
	catalog.append({"channel": ch_enum.SYSTEM, "label": "System (always shown)"})
	return catalog

func _add_row(entry: Dictionary) -> void:
	var channel: int = entry.get("channel", 0)
	var label := str(entry.get("label", ""))
	var row := HBoxContainer.new()
	row.name = "Row_%s" % label
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	_rows_box.add_child(row)

	var name_label := Label.new()
	name_label.name = "RowName"
	name_label.text = label
	# Name left, state and verb right: the old rows packed all three against
	# the left edge, so the buttons did not line up down the column.
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.tooltip_text = label
	row.add_child(name_label)

	var svc := _chat_svc()
	if svc == null or not svc.has_method("is_channel_muted"):
		return
	if channel == svc.Channel.SYSTEM:
		var state := _row_state("protected")
		row.add_child(state)
		# Keep the verb column the same width as every other row's button.
		var pad := Control.new()
		pad.name = "RowPad"
		pad.custom_minimum_size.x = _TOGGLE_MIN_X
		row.add_child(pad)
		return

	var muted: bool = svc.is_channel_muted(_local_player_id(), channel)
	var state := _row_state("hidden" if muted else "shown")
	row.add_child(state)

	# ONE family for both states: the quiet row verb. They used to switch
	# from the default button to GhostButton on mute, so the row jumped
	# between two button families the moment a channel was muted.
	var toggle_btn := Button.new()
	toggle_btn.name = "RowButton"
	toggle_btn.text = "Unmute" if muted else "Mute"
	toggle_btn.theme_type_variation = "GhostButton"
	toggle_btn.custom_minimum_size = Vector2(_TOGGLE_MIN_X, _row_floor())
	toggle_btn.tooltip_text = ("Show %s lines in your view again." % label) if muted \
		else ("Hide %s lines in your view only." % label)
	# The button's own label is "Mute" on every row; the spoken name names the
	# channel so a screen reader never reads two identical verbs.
	UIStyles.apply_accessibility(toggle_btn,
		("Unmute %s" if muted else "Mute %s") % label, toggle_btn.tooltip_text)
	toggle_btn.pressed.connect(_on_toggle_pressed.bind(channel, not muted))
	row.add_child(toggle_btn)

func _on_toggle_pressed(channel: int, muted: bool) -> void:
	var svc := _chat_svc()
	if svc == null or not svc.has_method("set_channel_muted"):
		return
	svc.set_channel_muted(_local_player_id(), channel, muted)
	_refresh()
	settings_changed.emit()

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
