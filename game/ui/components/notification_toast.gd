## NotificationToast - Toast notification system
## Stacks from top-right, slide animations, 6 types, progress bar, click actions, Notification Center
extends Control
class_name NotificationToast
const UIStyles = preload("res://ui/components/ui_styles.gd")
const GameTier = preload("res://core/schemas/game_tier.gd")

## Toast types with colors
enum ToastType {
	INFO = 0,        # Blue
	WARNING = 1,     # Yellow
	ERROR = 2,       # Red
	SUCCESS = 3,     # Green
	LOOT = 4,        # Gold
	ACHIEVEMENT = 5  # Purple
}

## Bare enum members do not resolve inside const-dict literals (GDScript
## const-context scoping); keys must be ToastType-qualified or the whole
## script fails to parse and the toast face silently dies.
const TOAST_COLORS: Dictionary = {
	ToastType.INFO: UIStyles.COLORS.info,
	ToastType.WARNING: UIStyles.COLORS.warning,
	ToastType.ERROR: UIStyles.COLORS.error,
	ToastType.SUCCESS: UIStyles.COLORS.success,
	ToastType.LOOT: UIStyles.COLORS.text_gold,
	ToastType.ACHIEVEMENT: UIStyles.COLORS.school_magical
}

const TOAST_ICONS: Dictionary = {
	ToastType.INFO: "[i]",
	ToastType.WARNING: "[!]",
	ToastType.ERROR: "[X]",
	ToastType.SUCCESS: "[+]",
	ToastType.LOOT: "[*]",
	ToastType.ACHIEVEMENT: "[A]"
}

## Configuration
##
## THE STACK LAW (round 34, one 800x450 frame on 2026-12-08). Five spawn
## toasts were stacked from y 150 down through the middle of the frame, so the
## world the player was walking in was covered by announcements. Nothing
## bounded the stack's HEIGHT: `MAX_VISIBLE_TOASTS` was a count, and a count
## of 50-70 px cards is 250-350 px of screen whatever the window is.
##
## The law is `solve(viewport, toast_height)`: the stack takes the band with
## room, and its visible count is derived from the band's measured height.
## A WIDE window uses the top-right column under the minimap (y 150); a
## COMPACT window uses the top-left band, because at 800 px the right column
## (345 wide from x 455) crosses the middle third of the frame. In compact
## mode the stack is at most three one-line cards: a 230 px column of more
## than three announcements reads as a wall, and the fourth goes to the queue
## with the "N more" row saying so.
const MAX_VISIBLE_TOASTS: int = 5
## A compact window shows at most this many cards (see the law above).
const COMPACT_VISIBLE_MAX: int = 3
## The stack's own margins.
const STACK_EDGE: float = 10.0
const STACK_TOP: float = 8.0
## Where a COMPACT stack starts. Measured on round 59's 800x450 frame
## (artifacts/play/world/03-spawn-800.png): the menu bar's hero card and its
## star stop at canvas y 64, and the compact band at y 8 painted the zone
## banner ON TOP of the hero card. The top-left bar is a full-rect Control, so
## its own rect cannot be a keep-out; its measured height is.
const STACK_TOP_COMPACT: float = 72.0
## The wide column starts under the minimap (x -215..-10, y 12..288 in
## hud_layer.tscn), which is why it does not start at the top edge.
const STACK_TOP_WIDE: float = 150.0
const STACK_WIDTH: float = 345.0
const STACK_WIDTH_COMPACT: float = 230.0
## A window narrower than this, or shorter than this, is compact.
const COMPACT_BELOW_W: float = 1000.0
const COMPACT_BELOW_H: float = 600.0
## The gap the law keeps between the stack and a HUD panel it must not cover.
const KEEP_OUT_GAP: float = 8.0
## The narrowest a band may be squeezed before it stops shrinking.
const MIN_BAND_W: float = 120.0
## The band stops above the bottom furniture (bar, chat dock) and never
## below two thirds of the frame -- the world's centre stays readable.
const BOTTOM_RESERVE: float = 90.0
## The height the law assumes before a toast has been measured.
const FALLBACK_TOAST_H: float = 64.0
const MIN_TOAST_H: float = 36.0
## The card's own furniture, out of the band it was placed in: panel padding
## (sm = 8 top + 8 bottom), the lifetime bar (4) and the content's three xs
## separations (12). A message is clamped to what is left of the band after
## this, so a card can never be taller than the band that holds it.
const CARD_CHROME_H: float = 44.0
## The same furniture along the WIDTH: panel padding (sm = 8 + 8), the type
## icon (24) and the row's md separation (12). A card's minimum width is
## derived from its band minus this, so a card can never be WIDER than the
## band that holds it. Measured round 65 at 1920x1080: the quest tracker
## narrowed the band to 284 px, a flat 280 px minimum built a 332 px card,
## and that card hung over the minimap (`toast_attempt_slow.png`).
const CARD_CHROME_W: float = 52.0
## The most lines a message may ever show, whatever the band. A 1300-character
## sentence is a page, not a toast; the rest lives in the tooltip and the
## spoken a11y text.
const CARD_MAX_LINES: int = 24
## The "N more" row's height, reserved out of the band while it shows.
const MORE_ROW_H: float = 20.0
const DEFAULT_DURATION: float = 5.0
const SLIDE_DURATION: float = 0.3
const FADE_DURATION: float = 0.25

## Components
var _toast_stack: VBoxContainer
## The "N more announcements" row: a crowded stack says how many are waiting
## instead of dropping them behind the world.
var _more_row: Label = null
## The last law answer, kept so a resize re-solves from the measured height.
var _plan: Dictionary = {}
## Re-entry guard. `_reflow` used to call itself through a card's `resized`
## signal: a card TALLER than the band measured, the law answered
## `max_visible = 0`, the card was popped back to the queue, and the outer
## while-loop pulled it straight back in -- the same frame looped forever and
## the HUD froze (measured 2026-12-11: a 1300-character message made a
## 24,220 px card). A re-entrant pass now returns; the outer pass finishes.
var _reflowing: bool = false
## The measured height of the last toast (the law's one real input).
var _last_toast_height: float = FALLBACK_TOAST_H
## An explicit size for the law. The viewport's own size_changed signal sets
## it, so a headless gate can ask the same door without a display server.
var _size_override: Vector2 = Vector2.ZERO
## One named reason is logged once, not once per toast.
var _refusal_logged: String = ""
var _notification_center: Control
## The header's Clear All chip: disabled while the history is empty.
var _clear_all_btn: Button = null
## The history rows' box. Held directly: its parents are auto-named, so the
## old "VBoxContainer/ScrollContainer/HistoryContainer" lookup never resolved
## and the center always opened empty.
var _history_container: VBoxContainer
var _center_visible: bool = false

## State
var _active_toasts: Array[Control] = []
var _toast_queue: Array[Dictionary] = []
var _notification_history: Array[Dictionary] = []
var _max_history: int = 100

## Signals
signal toast_clicked(toast_data: Dictionary)
signal notification_center_toggled(visible: bool)
signal history_cleared()

func _ready() -> void:
	_setup_ui()
	_connect_input()
	_setup_accessibility()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	# LIVE sizes, never a stored override: on a stretched canvas the visible
	# rect is 1280x720 while the window is 800x450, and `_drawn_size()` must
	# still read the window or a small glass is called wide. Storing the
	# viewport here made the drawn size equal the canvas on every boot.
	_size_override = Vector2.ZERO
	_reflow()


func _on_viewport_resized() -> void:
	_size_override = Vector2.ZERO
	_fit_center()
	_refresh_chip_floors()
	_reflow()

func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	# Apply default accessibility settings via the settings updater.
	update_accessibility_settings(false, 1.0, false)
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# ONE scale source: the caller's number when it is real, the saved setting
	# otherwise.
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update toast stack children. The old pass looked for a "Message" child
	# that never existed (the card's labels are anonymous) and mutated the
	# shared border colour, which erased the card's type-colour stripe.
	if _toast_stack:
		for child in _toast_stack.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_restyle_toast_card(child as PanelContainer, high_contrast)
				for label in child.find_children("*", "Label", true, false):
					_apply_scaled_font(label as Control, "font_size", scale)

	# Update notification center
	if _notification_center and is_instance_valid(_notification_center):
		_notification_center.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		for child in _notification_center.find_children("*", "Control", true, false):
			if child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			if child is Button or child is Label:
				_apply_scaled_font(child as Control, "font_size", scale)


## A toast card's box from the palette: high contrast swaps surface and border,
## the default keeps the type colour on the 3 px left stripe.
func _restyle_toast_card(panel: PanelContainer, high_contrast: bool) -> void:
	var data: Dictionary = panel.get_meta("toast_data", {})
	var type_color: Color = TOAST_COLORS.get(data.get("type", 0), UIStyles.COLORS.info)
	var bg: Color = UIStyles.HIGH_CONTRAST_COLORS.background if high_contrast else UIStyles.COLORS.background_dark
	var edge: Color = UIStyles.HIGH_CONTRAST_COLORS.border if high_contrast else type_color
	var fresh := UIStyles.create_panel_style(bg, edge, 2, "md", "sm")
	fresh.border_width_left = 3
	panel.add_theme_stylebox_override("panel", fresh)


## Base size x scale, never the current size x scale: a second settings pass
## used to compound every label (1.3x twice drew 1.69x and the card outgrew
## its band).
func _apply_scaled_font(node: Control, key: String, scale: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	var base: int = int(node.get_meta("base_font_size", 0))
	if base <= 0:
		base = node.get_theme_font_size(key)
		if base > 0:
			node.set_meta("base_font_size", base)
	if base > 0:
		node.add_theme_font_size_override(key, int(round(float(base) * scale)))

func _setup_ui() -> void:
	name = "NotificationToast"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Toast stack: the LAW owns the rect (`solve`), so the stack is anchored to
	# the top-left corner and its offsets are written from the law's answer.
	# A right anchor would make the compact left band a negative arithmetic
	# trick; a left anchor reads directly.
	_toast_stack = VBoxContainer.new()
	_toast_stack.name = "ToastStack"
	_toast_stack.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_toast_stack.offset_left = STACK_EDGE
	_toast_stack.offset_top = STACK_TOP_WIDE
	_toast_stack.offset_right = STACK_EDGE + STACK_WIDTH
	_toast_stack.add_theme_constant_override("separation", UIStyles.space("sm"))
	_toast_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_stack)

	_more_row = Label.new()
	_more_row.name = "MoreRow"
	_more_row.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_more_row.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_more_row.visible = false
	_more_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_stack.add_child(_more_row)

	# Notification Center panel (hidden by default)
	_notification_center = _create_notification_center()
	_notification_center.visible = false
	add_child(_notification_center)
	_fit_center()

func _create_notification_center() -> Control:
	var panel := PanelContainer.new()
	panel.name = "NotificationCenter"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.focus_mode = Control.FOCUS_ALL
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.accent_gold, 2, "lg", "md"))
	panel.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(panel, "Notification Center",
		"Your recent announcements. Press N or Escape to close.")

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UIStyles.space("sm"))
	vbox.add_child(header)

	var title := Label.new()
	title.text = "Notification Center"
	UIStyles.apply_panel_title(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	# The glyph keeps its short label ([X], pinned by test_notification_center);
	# its spoken NAME says what it closes, at the live finger floor.
	var close_btn := _make_chip("[X]", "Close notifications",
		"Close the notification center. Press N to open it again.", true)
	close_btn.pressed.connect(_close_notification_center)
	header.add_child(close_btn)

	var clear_all_btn := _make_chip("Clear All", "Clear all notifications",
		"Remove every announcement from the list.")
	# Clear All clears; the [X] only closes (it used to be wired to both,
	# so closing the center wiped the history and Clear All did nothing).
	clear_all_btn.pressed.connect(_clear_all_notifications)
	header.add_child(clear_all_btn)
	_clear_all_btn = clear_all_btn

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = "Press N or Escape to close. Announcements stay here until you clear them."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	UIStyles.apply_accessibility(hint, "Notification center help", hint.text, Control.FOCUS_NONE)
	vbox.add_child(hint)

	# History list
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var history_container := VBoxContainer.new()
	history_container.name = "HistoryContainer"
	history_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_container.add_theme_constant_override("separation", UIStyles.space("xs"))
	scroll.add_child(history_container)
	_history_container = history_container

	return panel

func _connect_input() -> void:
	# N key toggles notification center (InputMap law: register the
	# action once; Input has no static map_action). The _input() handler
	# below still reads the raw keycode, so the action is only here for
	# other UI consumers to query.
	if not InputMap.has_action("toggle_notifications"):
		InputMap.add_action("toggle_notifications")
		var ev := InputEventKey.new()
		ev.keycode = KEY_N
		InputMap.action_add_event("toggle_notifications", ev)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		# Escape is the way out of every panel; the center had no key but N.
		if event.keycode == KEY_ESCAPE and _center_visible:
			_close_notification_center()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_N and not event.ctrl_pressed and not event.shift_pressed and not event.alt_pressed:
			# _input runs ahead of the GUI: an "n" typed into chat is text,
			# not the hotkey. Toggling here also grabbed focus for the center,
			# so the rest of the line went nowhere.
			var focus := get_viewport().gui_get_focus_owner()
			if focus is LineEdit or focus is TextEdit:
				return
			_toggle_notification_center()

func _toggle_notification_center() -> void:
	_center_visible = not _center_visible
	_notification_center.visible = _center_visible
	if _center_visible:
		_fit_center()
		_refresh_chip_floors()
		_refresh_history_list()
		_notification_center.grab_focus()
	notification_center_toggled.emit(_center_visible)


## The live finger floor for a center chip: max(36, UIStyles.tap_floor()) canvas
## px. Re-read on open and on every viewport resize so a chip built on a small
## boot glass shrinks back on a 1280x720 board.
func _chip_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


## One center chip: a GhostButton variation at the live floor, with its own
## spoken name (a glyph is never the name) and a focus ring. `square` chips
## (the close [X]) take the floor on both axes.
func _make_chip(text: String, accessible_name: String, description: String = "", square: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.theme_type_variation = "GhostButton"
	btn.focus_mode = Control.FOCUS_ALL
	btn.set_meta("chip_floor", square)
	var h: float = _chip_floor()
	btn.custom_minimum_size = Vector2(h, h) if square else Vector2(0.0, h)
	btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(btn, accessible_name, description)
	return btn


## Re-read the live floor into every center chip (the header and each history
## row's Read and Remove buttons).
func _refresh_chip_floors() -> void:
	if _notification_center == null or not is_instance_valid(_notification_center):
		return
	var h: float = _chip_floor()
	for child in _notification_center.find_children("*", "Button", true, false):
		var btn := child as Button
		if btn == null or not btn.has_meta("chip_floor"):
			continue
		var square: bool = bool(btn.get_meta("chip_floor"))
		btn.custom_minimum_size = Vector2(h, h) if square else Vector2(0.0, h)


## Keep the center inside the live canvas: the fixed 500x400 offsets hung off
## a narrow phone canvas and could not be reached.
func _fit_center() -> void:
	if _notification_center == null or not is_instance_valid(_notification_center):
		return
	var vp_size := _viewport_size()
	if vp_size.x < 1.0 or vp_size.y < 1.0:
		return
	var gap: float = float(UIStyles.space("md"))
	var w: float = clampf(vp_size.x - 2.0 * gap, 240.0, 500.0)
	var h: float = clampf(vp_size.y - 2.0 * gap, 200.0, 400.0)
	_notification_center.custom_minimum_size = Vector2(w, h)
	_notification_center.offset_left = -w * 0.5
	_notification_center.offset_right = w * 0.5
	_notification_center.offset_top = -h * 0.5
	_notification_center.offset_bottom = h * 0.5

func _close_notification_center() -> void:
	_center_visible = false
	_notification_center.visible = false
	notification_center_toggled.emit(false)

func _clear_all_notifications() -> void:
	_notification_history.clear()
	_refresh_history_list()
	history_cleared.emit()

## Clear All is a real action only while something is listed: with an empty
## history the chip is disabled and says why.
func _update_clear_all_state() -> void:
	if _clear_all_btn == null or not is_instance_valid(_clear_all_btn):
		return
	var empty: bool = _notification_history.is_empty()
	_clear_all_btn.disabled = empty
	_clear_all_btn.tooltip_text = "Nothing to clear." if empty else "Remove every announcement from the list."

func _refresh_history_list() -> void:
	var container := _history_container
	if container == null or not is_instance_valid(container):
		return

	for child in container.get_children():
		# Remove first: a queued-for-deletion child stays in the tree for a
		# frame and its name would force the new empty-state label to be
		# auto-renamed.
		container.remove_child(child)
		child.queue_free()

	_update_clear_all_state()
	if _notification_history.is_empty():
		# An empty list read as a broken panel; say there is nothing yet in the
		# same centred card every other pane uses for its empty state.
		var center := CenterContainer.new()
		center.name = "HistoryEmpty"
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var card := PanelContainer.new()
		card.name = "EmptyCard"
		card.theme_type_variation = "CardPanel"
		card.custom_minimum_size.x = 300.0
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", UIStyles.space("xs"))
		card.add_child(box)
		var empty := Label.new()
		empty.name = "EmptyHistory"
		empty.text = "No notifications yet."
		UIStyles.apply_panel_title(empty)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UIStyles.apply_accessibility(empty, "No notifications yet",
			"Announcements you receive will be listed here.", Control.FOCUS_NONE)
		box.add_child(empty)
		var hint := Label.new()
		hint.name = "EmptyHint"
		hint.text = "Announcements appear here when something happens."
		hint.theme_type_variation = "CaptionLabel"
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(hint)
		container.add_child(center)
		return

	for i in range(_notification_history.size() - 1, -1, -1):
		var entry = _notification_history[i]
		var item = _create_history_item(entry, i)
		container.add_child(item)

func _create_history_item(entry: Dictionary, index: int) -> Control:
	var item := PanelContainer.new()
	item.custom_minimum_size.y = 60
	item.mouse_filter = Control.MOUSE_FILTER_PASS
	item.focus_mode = Control.FOCUS_ALL
	item.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# One palette: the row used a private hard-coded background literal.
	item.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.surface_raised, UIStyles.COLORS.border, 1, "sm", "xs"))
	var entry_title: String = str(entry.get("title", "Notification"))
	var entry_message: String = str(entry.get("message", ""))
	UIStyles.apply_accessibility(item, "Notification: %s" % entry_title,
		entry_message if entry_message != "" else entry_title)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	item.add_child(hbox)

	var type_color: Color = TOAST_COLORS.get(entry.get("type", 0), UIStyles.COLORS.text_primary)
	var icon_text: String = TOAST_ICONS.get(entry.get("type", 0), "[*]")

	var icon := Label.new()
	icon.text = icon_text
	icon.custom_minimum_size = Vector2(30, 30)
	icon.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
	icon.add_theme_color_override("font_color", type_color)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(icon)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(vbox)

	var title_lbl := Label.new()
	title_lbl.text = entry.get("title", "Notification")
	title_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	title_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(title_lbl)

	var msg_lbl := Label.new()
	msg_lbl.text = entry.get("message", "")
	msg_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	msg_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(msg_lbl)

	var time_lbl := Label.new()
	var timestamp: int = entry.get("timestamp", 0)
	if timestamp > 0:
		var elapsed = Time.get_ticks_msec() - timestamp
		var seconds = elapsed / 1000
		if seconds < 60:
			time_lbl.text = "%ds ago" % int(seconds)
		elif seconds < 3600:
			time_lbl.text = "%dm ago" % int(seconds / 60)
		else:
			time_lbl.text = "%dh ago" % int(seconds / 3600)
	else:
		time_lbl.text = ""
	time_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	time_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	hbox.add_child(time_lbl)

	var read_state: bool = bool(entry.get("read", false))
	var read_btn := _make_chip("Read" if read_state else "Mark Read",
		"Notification already read" if read_state else "Mark %s as read" % entry_title,
		"Mark this announcement as read.")
	read_btn.disabled = read_state
	read_btn.pressed.connect(func(): _mark_history_read(index))
	hbox.add_child(read_btn)

	var delete_btn := _make_chip("X", "Remove %s" % entry_title,
		"Remove this announcement from the list.", true)
	delete_btn.add_theme_color_override("font_color", UIStyles.COLORS.error)
	delete_btn.pressed.connect(func(): _remove_history_item(index))
	hbox.add_child(delete_btn)

	item.gui_input.connect(func(e): _on_history_item_click(e, entry))
	return item

func _on_history_item_click(event: InputEvent, entry: Dictionary) -> void:
	var activate := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		activate = true
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE):
		# A focused history row was a dead tab stop for a keyboard user.
		activate = true
	if activate and entry.has("action") and entry.action != "":
		toast_clicked.emit(entry)

func _mark_history_read(index: int) -> void:
	var actual_index = _notification_history.size() - 1 - index
	if actual_index >= 0 and actual_index < _notification_history.size():
		_notification_history[actual_index].read = true
		_refresh_history_list()

func _remove_history_item(index: int) -> void:
	var actual_index = _notification_history.size() - 1 - index
	if actual_index >= 0 and actual_index < _notification_history.size():
		_notification_history.remove_at(actual_index)
		_refresh_history_list()

## Public API

## The face's own book of toasts it has been handed (the notification center
## renders this list). Public so a gate can prove a reason REACHED the surface
## without reproducing the face's internals -- a queued toast is one the
## player will see as the visible slots free up.
func shown_messages() -> Array[String]:
	var out: Array[String] = []
	for row in _notification_history:
		if row is Dictionary:
			out.append(str(row.get("message", "")))
	return out


## Is this window too small for the wide top-right column? One predicate, so
## the law, the labels and a gate cannot disagree about what "compact" is.
static func is_compact_view(viewport: Vector2) -> bool:
	return viewport.x < COMPACT_BELOW_W or viewport.y < COMPACT_BELOW_H


## Does this keep-out share the band's vertical span? A panel entirely above
## the band's top or below its limit cannot be covered by it.
static func _spans(rect: Rect2, top: float, limit: float) -> bool:
	return rect.end.y > top and rect.position.y < limit


## The band the player is LOOKING AT: the middle third of the frame on both
## axes, in the same space as the stack rect (the canvas).
##
## ROUND 38 (three real 800x450 frames: toastface, resume, trackerheight). The
## window reported 1280x720, so the law called it WIDE; the keep-out walk then
## moved the 345 px column left of the minimap and the tracker and landed it at
## canvas x 587..932 = frame x 367..583 -- four to five `Entered: ...` cards in
## the exact middle of the world. Round 34's law said the centre is never
## covered; the keep-out walk had no such term. The centre band is now its own
## keep-out, and the ladder below never picks a band that intersects it.
static func centre_band(size: Vector2) -> Rect2:
	return Rect2(Vector2(size.x / 3.0, size.y / 3.0),
		Vector2(size.x / 3.0, size.y / 3.0))


## A candidate is usable when one card fits, it is inside the canvas, and it
## covers neither a HUD panel nor the centre band.
static func _band_ok(rect: Rect2, keep_out: Array, centre: Rect2, viewport: Vector2,
		card_h: float) -> bool:
	if rect.size.x < MIN_BAND_W or rect.size.y < card_h:
		return false
	if not Rect2(Vector2.ZERO, viewport).encloses(rect):
		return false
	if rect.intersects(centre):
		return false
	for k in keep_out:
		if k is Rect2 and rect.intersects(k):
			return false
	return true


## Walk a band DOWN past any panel that still shares its span. The band keeps
## its x and width; only its top moves, and its bottom (the limit) stays.
## Bounded by the panel count, so this can never loop.
static func _drop_below(rect: Rect2, keep_out: Array) -> Rect2:
	var out: Rect2 = rect
	var guard: int = 0
	while guard < keep_out.size() + 1:
		guard += 1
		var moved := false
		for k in keep_out:
			if not (k is Rect2) or not _spans(k, out.position.y, out.end.y):
				continue
			if out.intersects(k):
				out.position.y = k.end.y + KEEP_OUT_GAP
				out.size.y = maxf(0.0, rect.end.y - out.position.y)
				moved = true
				break
		if not moved:
			break
	return out


## The wide column: hugged to the right edge, walked left past the panels it
## would cover (round 36's behaviour), then -- if that walk landed it inside the
## centre -- a second chance hugging the centre band's RIGHT edge, so a big
## window keeps a column at its own edge. An empty Rect2 means "no fit".
static func _wide_column(viewport: Vector2, keep_out: Array, centre: Rect2,
		limit: float, card_h: float) -> Rect2:
	var width: float = minf(STACK_WIDTH, maxf(80.0, viewport.x - 2.0 * STACK_EDGE))
	var top: float = STACK_TOP_WIDE
	var x: float = maxf(STACK_EDGE, viewport.x - STACK_EDGE - width)
	var guard: int = 0
	while guard < keep_out.size() + 1:
		guard += 1
		var moved := false
		for k in keep_out:
			if not (k is Rect2) or not _spans(k, top, limit):
				continue
			if Rect2(x, top, width, limit - top).intersects(k):
				x = k.position.x - KEEP_OUT_GAP - width
				moved = true
				break
		if not moved:
			break
	var rect := Rect2(x, top, width, maxf(0.0, limit - top))
	if _band_ok(rect, keep_out, centre, viewport, card_h):
		return rect
	# Right of the centre band, never crossing it: narrow to the leftmost panel
	# that starts inside the column (a 1920 window keeps its 345 px column),
	# then drop below anything still in the way.
	var right_x: float = centre.end.x + KEEP_OUT_GAP
	var right_w: float = minf(width, maxf(0.0, viewport.x - STACK_EDGE - right_x))
	for k in keep_out:
		if not (k is Rect2) or not _spans(k, top, limit):
			continue
		if k.position.x > right_x and k.position.x < right_x + right_w:
			right_w = maxf(0.0, k.position.x - KEEP_OUT_GAP - right_x)
	var right := Rect2(right_x, top, right_w, maxf(0.0, limit - top))
	right = _drop_below(right, keep_out)
	if _band_ok(right, keep_out, centre, viewport, card_h):
		return right
	# Last chance on the right: a full column at the frame edge dropped BELOW
	# the panels that block it. On a 1280x720 HUD the minimap and buff bar leave
	# only a sliver beside the centre, so without this the ladder fell to the
	# left column and covered the Combat Log header.
	var below := Rect2(maxf(STACK_EDGE, viewport.x - STACK_EDGE - width), top,
		width, maxf(0.0, limit - top))
	below = _drop_below(below, keep_out)
	if _band_ok(below, keep_out, centre, viewport, card_h):
		return below
	return Rect2()


## The left band: narrowed by any panel that starts inside it, then dropped
## below the panels. Tries the authored compact width, then narrower bands, so
## a narrow window shows fewer cards instead of covering the world.
static func _left_column(viewport: Vector2, keep_out: Array, centre: Rect2,
		limit: float, card_h: float) -> Rect2:
	for w in [STACK_WIDTH_COMPACT, 200.0, 160.0, MIN_BAND_W]:
		var width: float = minf(float(w), maxf(80.0, viewport.x - 2.0 * STACK_EDGE))
		if width < MIN_BAND_W:
			continue
		var top: float = STACK_TOP_COMPACT
		for k in keep_out:
			if not (k is Rect2) or not _spans(k, top, limit):
				continue
			if k.position.x > STACK_EDGE and k.position.x < STACK_EDGE + width:
				width = maxf(MIN_BAND_W, k.position.x - STACK_EDGE - KEEP_OUT_GAP)
		var rect := Rect2(STACK_EDGE, top, width, maxf(0.0, limit - top))
		rect = _drop_below(rect, keep_out)
		if _band_ok(rect, keep_out, centre, viewport, card_h):
			return rect
	return Rect2()


## Last resort for a frame too narrow to hold a column beside the centre: the
## band ABOVE the middle third, which is not part of the centre band.
static func _top_band(viewport: Vector2, keep_out: Array, centre: Rect2,
		card_h: float) -> Rect2:
	var limit: float = centre.position.y - KEEP_OUT_GAP
	var width: float = minf(STACK_WIDTH_COMPACT, maxf(80.0, viewport.x - 2.0 * STACK_EDGE))
	var rect := Rect2(STACK_EDGE, STACK_TOP_COMPACT, width, maxf(0.0, limit - STACK_TOP_COMPACT))
	rect = _drop_below(rect, keep_out)
	if _band_ok(rect, keep_out, centre, viewport, card_h):
		return rect
	return Rect2()


## Where the stack goes and how many cards it can show, for a window size and
## a measured card height. Pure static math: a gate can ask it with no renderer
## and no display server.
##
## TWO SIZES, TWO JOBS (round 36, measured on a live 800x450 boot): the project
## stretches a 1280x720 canvas into the window (`canvas_items` + `expand`), so
## `get_visible_rect().size` answers 1280x720 while the frame the player sees is
## 800x450. The old law read only the canvas, called 800x450 "wide", and put
## the column at canvas x 925..1270 -- frame x 578..794, on top of the minimap.
## `viewport` is the CANVAS (where Control offsets live); `drawn` is the window
## (what the player sees) and it alone decides compact vs wide.
##
## `keep_out` is the list of HUD rects the stack must not cover, in canvas
## space. The face reads them from its own siblings (Minimap, QuestTracker,
## TargetFrame); a gate passes its own. The law never guesses a panel's rect,
## and it never covers the centre band either (round 38).
##
## Returns {"ok": bool, "reason": String, "compact": bool, "rect": Rect2,
## "max_visible": int, "centre": Rect2}. A window with no size is REFUSED BY
## NAME; the caller keeps its previous bound rather than dividing by zero.
static func solve(viewport: Vector2, toast_height: float,
		cap: int = MAX_VISIBLE_TOASTS, reserved: float = 0.0,
		keep_out: Array = [], drawn: Vector2 = Vector2.ZERO) -> Dictionary:
	if viewport.x < 1.0 or viewport.y < 1.0:
		return {"ok": false, "compact": false, "rect": Rect2(), "max_visible": 0,
			"reason": "no viewport size (%.0fx%.0f): the toast stack cannot be measured" % [viewport.x, viewport.y]}
	var seen: Vector2 = drawn if drawn.x >= 1.0 and drawn.y >= 1.0 else viewport
	var compact: bool = is_compact_view(seen)
	var card_h: float = maxf(MIN_TOAST_H, toast_height)
	var limit: float = minf(viewport.y * 2.0 / 3.0, viewport.y - BOTTOM_RESERVE)
	var centre: Rect2 = centre_band(viewport)

	# The ladder, in preference order. A step that would cover the centre band
	# is not a step: the next one is asked instead.
	var rect := Rect2()
	var placed_compact: bool = compact
	if compact:
		rect = _left_column(viewport, keep_out, centre, limit, card_h)
	else:
		rect = _wide_column(viewport, keep_out, centre, limit, card_h)
		if rect.size.x > 0.0:
			placed_compact = false
		else:
			rect = _left_column(viewport, keep_out, centre, limit, card_h)
			placed_compact = true
	if rect.size.x <= 0.0:
		rect = _top_band(viewport, keep_out, centre, card_h)
		placed_compact = true
	var last_resort: bool = false
	if rect.size.x <= 0.0:
		# Not one whole card fits clear of the centre. On a window this narrow
		# (a 360 px phone at 300 px tall was measured empty) a notice the player
		# NEEDS beats a band that shows nothing: narrow the band to the centre's
		# LEFT edge -- it touches the centre and never crosses it -- and take
		# one card's height. A window too short even for that keeps the old
		# "nothing can be shown" answer.
		last_resort = true
		var w: float = minf(STACK_WIDTH_COMPACT, maxf(80.0, viewport.x - 2.0 * STACK_EDGE))
		var gate: float = minf(limit, centre.position.y - KEEP_OUT_GAP)
		var above: float = maxf(0.0, gate - STACK_TOP_COMPACT)
		var card_room: float = minf(limit - STACK_TOP_COMPACT, card_h)
		if above < card_h and card_room >= MIN_TOAST_H:
			var narrow_w: float = clampf(centre.position.x - STACK_EDGE - KEEP_OUT_GAP, 60.0, w)
			rect = Rect2(STACK_EDGE, STACK_TOP_COMPACT, narrow_w, card_room)
		else:
			rect = Rect2(STACK_EDGE, STACK_TOP_COMPACT, w, above)
		placed_compact = true

	var room: float = maxf(0.0, rect.size.y - maxf(0.0, reserved))
	var by_room: int = int(floor(room / card_h))
	var max_visible: int = mini(cap, by_room)
	if placed_compact:
		max_visible = mini(max_visible, COMPACT_VISIBLE_MAX)
	if rect.size.x < MIN_BAND_W and not last_resort:
		max_visible = 0
	return {"ok": true, "reason": "", "compact": placed_compact,
		"rect": rect, "max_visible": max_visible, "centre": centre}


## The size the law measures for GEOMETRY: the canvas the Control offsets live
## in (the viewport's visible rect), or the explicit one a resize (or a gate)
## handed in.
func _viewport_size() -> Vector2:
	if _size_override != Vector2.ZERO:
		return _size_override
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return size


## The size the player actually SEES: the window, not the stretch canvas. This
## is the only input to compact vs wide, because a 1280x720 canvas drawn into
## an 800x450 window is a small screen whatever the canvas says.
func _drawn_size() -> Vector2:
	if _size_override != Vector2.ZERO:
		return _size_override
	var w := get_window()
	if w != null and w.size.x >= 1.0 and w.size.y >= 1.0:
		return Vector2(w.size)
	return _viewport_size()


## The HUD panels the stack must not cover, read from the face's own siblings
## (hud_layer.tscn puts Minimap, QuestTracker and TargetFrame beside it). A
## panel that is hidden or has no size is not a keep-out -- a hidden map must
## not push announcements down.
func _keep_out_rects() -> Array:
	var out: Array = []
	# Compass and BuffBar join the column: the full-width compass strip and
	# the effects plate both sit inside the band the fallback used to pick.
	for panel_name in ["Minimap", "QuestTracker", "TargetFrame", "BuffBar", "Compass"]:
		var panel: Control = _find_panel(String(panel_name))
		if panel == null or not panel.visible:
			continue
		if panel.size.x < 1.0 or panel.size.y < 1.0:
			continue
		var rect: Rect2 = panel.get_global_rect()
		if not out.has(rect):
			out.append(rect)
	return out


## Resolve one HUD panel for the keep-out law. The direct sibling is the real
## HUD (hud_layer.tscn). A face mounted on another layer saw NO panels at all
## and put its column straight over the minimap (round 65 frame: a wide
## window with the column at the minimap's own x), so the search climbs the
## ancestors and only then falls back to the tree. First match wins: the
## nearest HUD is the one whose pixels the player is looking at.
func _find_panel(panel_name: String) -> Control:
	var node := get_parent()
	while node != null:
		var found := node.get_node_or_null(NodePath(panel_name)) as Control
		if found != null:
			return found
		node = node.get_parent()
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.find_child(panel_name, true, false) as Control


## The one resize door. The viewport's `size_changed` signal calls it with the
## real size; a headless gate calls it with the size it wants to judge.
func apply_viewport_size(viewport: Vector2) -> void:
	_size_override = viewport
	_fit_center()
	_refresh_chip_floors()
	_reflow()


func queued_count() -> int:
	return _toast_queue.size()


func visible_count() -> int:
	return _active_toasts.size()


## The "N more" row's words (empty while nothing waits). Public so a gate can
## prove a crowded stack SAYS how many are waiting.
func waiting_text() -> String:
	return _more_row.text if _more_row != null else ""


func _update_more_row() -> void:
	if _more_row == null or not is_instance_valid(_more_row):
		return
	var waiting := _toast_queue.size()
	_more_row.visible = waiting > 0
	if waiting <= 0:
		_more_row.text = ""
		return
	_more_row.text = "%d more announcement%s waiting" % [waiting, "" if waiting == 1 else "s"]
	# The row speaks the count; it is not a second live region (the toast
	# itself is the announcement). A crowded stack must not be a silent pile
	# of cards a screen reader never hears about.
	UIStyles.apply_accessibility(_more_row,
		"%d more announcements are waiting; open the Notification Center with N" % waiting,
		"Queued announcements beyond the visible stack", Control.FOCUS_NONE)
	# Always the last child: the row reads as the tail of the column.
	_toast_stack.move_child(_more_row, -1)


## Re-solve the band and make the visible cards match it: too many visible
## frees the newest back to the QUEUE (front, so order is kept), too few pulls
## from the queue. A resize therefore moves cards, it never loses them.
func _reflow() -> void:
	if _toast_stack == null or not is_instance_valid(_toast_stack):
		return
	if _reflowing:
		return
	_reflowing = true
	var reserved: float = MORE_ROW_H if not _toast_queue.is_empty() else 0.0
	var plan: Dictionary = solve(_viewport_size(), _last_toast_height,
		MAX_VISIBLE_TOASTS, reserved, _keep_out_rects(), _drawn_size())
	if not bool(plan.get("ok", false)):
		var reason := String(plan.get("reason", "the toast stack cannot be measured"))
		if _refusal_logged != reason:
			_refusal_logged = reason
			var gl := _glog()
			if gl != null:
				gl.warn("NotificationToast: %s" % reason)
		_reflowing = false
		return
	_refusal_logged = ""
	var prev_rect: Rect2 = _plan.get("rect", Rect2())
	_plan = plan
	var rect: Rect2 = plan["rect"]
	# The minimum width is written BEFORE the offsets: a Control never shrinks
	# below its current minimum, so setting the offsets first left the stack at
	# the previous band's width (345 px over the minimap after a wide solve
	# narrowed the band to 211 px). The bottom offset makes the stack's own
	# rect the solved band instead of a zero-height box.
	_toast_stack.custom_minimum_size.x = rect.size.x
	_toast_stack.offset_left = rect.position.x
	_toast_stack.offset_top = rect.position.y
	_toast_stack.offset_right = rect.position.x + rect.size.x
	_toast_stack.offset_bottom = rect.position.y + rect.size.y
	var limit: int = int(plan["max_visible"])
	# THE LIMIT IS STICKY UNLESS THE BAND MOVED (round 63). A card's height is
	# measured by the container, and the same stack can report 60 px for one
	# card and 220 px for three (a narrow sort pass widens the wrap). The law
	# then answered 3 -> 1 -> 3 -> 1 every pass: cards were evicted to the queue
	# and pulled straight back, the frame never finished, and the HUD froze
	# (measured on a 3-card burst, 2026-12-11). A re-measure may now show MORE
	# cards but never fewer, unless the band itself changed -- which is what a
	# resize does, and a resize SHOULD evict.
	if prev_rect == rect:
		limit = maxi(limit, _active_toasts.size())
	while _active_toasts.size() > limit:
		var panel: Control = _active_toasts.pop_back()
		var data: Dictionary = panel.get_meta("toast_data", {})
		if not data.is_empty():
			_toast_queue.push_front(data)
		panel.queue_free()
	while _active_toasts.size() < limit and not _toast_queue.is_empty():
		var next: Dictionary = _toast_queue.pop_front()
		_create_and_show_toast(next)
		# The card may measure taller than the law predicted; the guard stops
		# the inner pass from emptying the queue again, and this keeps the
		# outer pass from re-adding in a loop it cannot leave.
		if _toast_queue.is_empty():
			break
	_update_more_row()
	_reflowing = false


## Tree-safe logger (script-mode-safe: the bare autoload fails when absent).
func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null


func show_toast(message: String, toast_type: int = ToastType.INFO, title: String = "", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	var toast_data := {
		"message": message,
		"type": toast_type,
		"title": title,
		"duration": duration,
		"action": action,
		"action_data": action_data,
		"timestamp": Time.get_ticks_msec(),
		"read": false
	}

	# Add to history
	_notification_history.append(toast_data.duplicate())
	while _notification_history.size() > _max_history:
		_notification_history.pop_front()

	# Queue first, then let the law decide what is visible: a crowded window
	# keeps the rest (and says how many) instead of stacking over the world.
	_toast_queue.append(toast_data)
	_reflow()

func _create_and_show_toast(data: Dictionary) -> void:
	var toast_type: int = data.get("type", ToastType.INFO)
	var type_color: Color = TOAST_COLORS.get(toast_type, UIStyles.COLORS.info)
	var icon_text: String = TOAST_ICONS.get(toast_type, "[*]")

	var panel := PanelContainer.new()
	panel.name = "Toast_%d" % Time.get_ticks_msec()
	panel.modulate = Color(1, 1, 1, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.focus_mode = Control.FOCUS_ALL
	panel.set_meta("toast_data", data)

	# The left edge is the type stripe: a toast says what it is before it is
	# read, so that one side is heavier than the other three.
	var style := UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, type_color, 2, "md", "sm")
	style.border_width_left = 3
	panel.add_theme_stylebox_override("panel", style)
	panel.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", UIStyles.space("md"))
	panel.add_child(hbox)

	# Icon
	var icon := Label.new()
	icon.text = icon_text
	icon.custom_minimum_size = Vector2(24, 24)
	icon.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
	icon.add_theme_color_override("font_color", type_color)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(icon)

	# Content
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	hbox.add_child(vbox)

	var title_text: String = data.get("title", "")
	if title_text != "":
		var title_lbl := Label.new()
		title_lbl.text = title_text
		title_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
		title_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
		title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(title_lbl)

	var compact: bool = bool(_plan.get("compact", false))
	var msg_lbl := Label.new()
	msg_lbl.text = data.get("message", "")
	msg_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	msg_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	if compact:
		# A compact card WRAPS (round 59: "Arena lobby OPEN -- bout sta..."
		# was a one-line trim, so the player read half a sentence). The stack
		# law measures the card's real height and shows fewer cards, so a
		# taller card costs a card, never a clipped line. The tooltip and the
		# panel's a11y text still carry the whole sentence.
		msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg_lbl.tooltip_text = String(data.get("message", ""))
		msg_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		msg_lbl.custom_minimum_size = Vector2(0, 0)
	else:
		msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# The message wraps to the BAND, never to a flat width: a band the
		# law narrowed (a panel's edge cuts the right column) is the truth,
		# and a card wider than its band hangs over whatever is beside it.
		var band_w: float = _plan.get("rect", Rect2()).size.x
		if band_w <= 0.0:
			band_w = STACK_WIDTH
		msg_lbl.custom_minimum_size = Vector2(maxf(0.0, band_w - CARD_CHROME_W), 0)
	vbox.add_child(msg_lbl)

	# A toast IS the announcement (#140): its title and message are plain
	# Labels a screen reader never reaches on its own, so the panel becomes
	# the live region and speaks the whole sentence. Politeness is the
	# urgency split -- a warning or an error interrupts, loot waits its turn.
	var spoken := String(data.get("message", ""))
	if title_text != "":
		spoken = "%s. %s" % [title_text, spoken]
	UIStyles.set_live_region(panel, UIStyles.LIVE_ASSERTIVE if toast_type == ToastType.WARNING or toast_type == ToastType.ERROR else UIStyles.LIVE_POLITE)
	UIStyles.apply_accessibility(panel, spoken)

	# Progress bar
	# The card is bounded by the band it was placed in. Before this, a long
	# message made an unbounded card, the law re-solved to `max_visible = 0`,
	# and the notice never showed (and the reflow loop above froze the frame).
	var plan_rect: Rect2 = _plan.get("rect", Rect2())
	msg_lbl.set_meta("toast_message", true)
	# The waiting row is reserved even when nothing waits yet: more cards can
	# queue behind this one, and a card that only fits without the row would
	# make the measured answer flip between one card and none (round 63).
	_clamp_message(msg_lbl, maxf(0.0, plan_rect.size.y - MORE_ROW_H))

	var progress := ProgressBar.new()
	progress.name = "ProgressBar"
	# The bar is an unlabelled lifetime readout. Godot draws "58%" inside a
	# ProgressBar by default, which printed a percentage on every toast.
	progress.show_percentage = false
	progress.min_value = 0
	progress.max_value = 100
	progress.value = 100
	progress.custom_minimum_size = Vector2(0, 4)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The bar is the toast's lifetime, and an unannotated bar is an UNNAMED row
	# (a11y_service._bar_row, N32): a screen reader heard a progress bar with
	# no words where the player saw a countdown, and the surface listed it as
	# `name: ""`. Name the meaning once here rather than argue the row away:
	# the panel already speaks the announcement, the bar speaks its clock.
	UIStyles.apply_accessibility(progress, "Announcement timer",
		"Time left before this announcement closes", Control.FOCUS_NONE)

	# The lifetime readout sits ON the toast, so its trough is the scrim, not
	# the panel surface.
	UIStyles.apply_bar_styles(progress, type_color, UIStyles.scrim(0.5))

	vbox.add_child(progress)

	_toast_stack.add_child(panel)
	_active_toasts.append(panel)
	# The law's one real input is the card's measured height. A card reports
	# it once laid out; until then the documented fallback holds.
	panel.resized.connect(func(): _on_toast_resized(panel))

	# Get animation durations respecting reduce motion
	var slide_dur = UIStyles.get_animation_duration(SLIDE_DURATION)
	var fade_dur = UIStyles.get_animation_duration(FADE_DURATION)

	# Slide in from the stack's own outer edge: a compact stack hangs on the
	# LEFT, so a fixed +420 px start would fly in from off screen.
	#
	# THE OFFSET IS ANIMATED BACK (round 63): the card used to be PLACED at
	# `home + 420` with only an alpha tween, so a wide-window card sat 420 px
	# right of its band -- at 1280 that is x 1345, past the right edge, until a
	# later container sort happened to move it. Measured on a hosted face: one
	# fired notification's card rect was (1345, 150, 332, 60) on a 1280 window.
	# The slide now ends where the band put the card.
	# The card's slot is assigned by the stack's own sort, one frame AFTER it is
	# added: reading `panel.position` here answers the container's origin for
	# every card, so the old tween ended all cards at (0, 0) on top of each
	# other and no resize ever followed (measured 2026-12-11: five cards all at
	# the stack's top, `_last_toast_height` stuck at the 64 px fallback, so the
	# law answered 4 cards where 5 fit). `_slide_in` waits for the sort, then
	# slides from the stack's outer edge to the REAL slot.
	var slide_from: float = 420.0 if not bool(_plan.get("compact", false)) else 40.0
	var tween: Tween = UIStyles.create_accessible_tween(panel, slide_dur)
	tween.parallel().tween_property(panel, "modulate:a", 1.0, fade_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_slide_in(panel, slide_from)

	# Progress bar animation
	var dur = data.get("duration", DEFAULT_DURATION)
	# ui-motion-exempt: the lifetime readout drains in real time; it reports
	# how long the toast has left, so collapsing it would hide information.
	var progress_tween = progress.create_tween()
	progress_tween.tween_property(progress, "value", 0, dur).set_trans(Tween.TRANS_LINEAR)
	# THE WASM-TIMESTEP LAW (web round 18, "stuck 97% bars"): the phone's
	# wasm engine runs frames at 2-4/s, and the tween + dismiss pair
	# only advance inside process frames -- four stacked entry toasts
	# sat at ~97% visually while their cycle stretched over minutes of
	# wall time. A wall-clock TTL reader is bolted onto the bar so the
	# display always matches the actual lifetime regardless of frame
	# rate (the dismiss tween's own interval stays the authority).
	progress.set_meta("born_ms", Time.get_ticks_msec())
	progress.set_meta("dur_ms", int(dur * 1000.0))
	var ttl_reader := Timer.new()
	ttl_reader.name = "TtlReader"
	ttl_reader.wait_time = 0.25
	ttl_reader.timeout.connect(func():
		if not is_instance_valid(progress):
			return
		var born := int(progress.get_meta("born_ms", 0))
		var ttl_ms := int(progress.get_meta("dur_ms", 0))
		if ttl_ms <= 0:
			return
		var remaining := 1.0 - clampf(float(Time.get_ticks_msec() - born) / float(ttl_ms), 0.0, 1.0)
		progress.value = remaining * 100.0
	)
	progress.add_child(ttl_reader)
	ttl_reader.start()

	# Auto-dismiss
	var dismiss_tween: Tween = UIStyles.create_accessible_tween(panel, slide_dur)
	dismiss_tween.tween_interval(dur)
	dismiss_tween.tween_callback(func(): _dismiss_toast(panel))

	# Click handler
	panel.gui_input.connect(func(e): _on_toast_click(e, panel))

## Slide one card from the stack's outer edge to the slot the stack gave it.
## The target is read AFTER a frame, because the VBoxContainer assigns child
## positions in its own sort: a target captured at creation is always (0, 0).
func _slide_in(panel: Control, from_x: float) -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.process_frame
	if not is_instance_valid(panel):
		return
	# The card is fully sized by the time it enters the tree (its message
	# carries a band-width minimum), so `resized` may never fire and the law
	# kept measuring the 64 px fallback. Report the real height once here.
	_on_toast_resized(panel)
	if not is_instance_valid(panel):
		return
	var home: Vector2 = panel.position
	panel.position = home + Vector2(from_x, 0.0)
	var dur: float = UIStyles.get_animation_duration(SLIDE_DURATION)
	var tween: Tween = UIStyles.create_accessible_tween(panel, dur)
	tween.tween_property(panel, "position", home, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Keep the card inside its band: the message wraps up to the lines the band
## holds, then trims with an ellipsis. The WHOLE sentence stays readable in
## the tooltip and is what the card SPEAKS (the a11y text is set from the full
## string below), so a clamped card loses no information -- it stops covering
## the world and it stops freezing on a tall measure.
func _clamp_message(label: Label, room: float) -> void:
	if label == null or not is_instance_valid(label):
		return
	var full: String = label.text
	if full == "":
		return
	# Both window classes keep the full sentence on the hover surface.
	if label.tooltip_text == "":
		label.tooltip_text = full
	if room < MIN_TOAST_H:
		return
	var font: Font = label.get_theme_font("font")
	var px: int = label.get_theme_font_size("font_size")
	if px <= 0:
		# A face hosted outside the HUD has no theme yet; measure with the
		# authored rung rather than a 0 px font (which reported a 1 px line
		# and let a 24-line card measure 240 px in a 208 px band).
		px = UIStyles.font_rung("small")
	var line_h: float = font.get_height(px) if font != null else float(px) * 1.4
	if line_h < 6.0:
		line_h = 6.0
	var lines: int = int(floor(maxf(0.0, room - CARD_CHROME_H) / line_h))
	label.max_lines_visible = clampi(lines, 1, CARD_MAX_LINES)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


## Shrink a card that measured taller than its band by one wrapped line. The
## re-measure that follows re-solves the law; at one line the card is ~36 px,
## under any band the law can return, so this terminates.
func _fit_panel_to_band(panel: Control) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var label: Label = null
	for child in panel.find_children("*", "Label", true, false):
		if child.has_meta("toast_message"):
			label = child as Label
			break
	if label == null:
		return
	var lines: int = label.max_lines_visible
	if lines < 0:
		lines = CARD_MAX_LINES
	if lines <= 1:
		return
	label.max_lines_visible = maxi(1, lines - 1)


func _on_toast_click(event: InputEvent, panel: Control) -> void:
	var activate := false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		activate = true
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE):
		# The card is a tab stop with a focus ring; Enter or Space now runs its
		# click action instead of doing nothing.
		activate = true
	if activate:
		var data: Dictionary = panel.get_meta("toast_data", {})
		if data.has("action") and data.action != "":
			toast_clicked.emit(data)
		_dismiss_toast(panel)

func _dismiss_toast(panel: Control) -> void:
	if not is_instance_valid(panel):
		return

	var index = _active_toasts.find(panel)
	if index >= 0:
		_active_toasts.remove_at(index)

	var slide_dur = UIStyles.get_animation_duration(SLIDE_DURATION)
	var fade_dur = UIStyles.get_animation_duration(FADE_DURATION)

	var tween: Tween = UIStyles.create_accessible_tween(panel, slide_dur)
	tween.parallel().tween_property(panel, "modulate:a", 0.0, fade_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(panel.queue_free).set_delay(fade_dur)

	# The band changed: the law decides whether a queued card takes the slot.
	_reflow()


func _process_queue() -> void:
	_reflow()


func _on_toast_resized(panel: Control) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	if panel.size.y >= MIN_TOAST_H:
		_last_toast_height = panel.size.y
	var before: int = int(_plan.get("max_visible", -1))
	var plan: Dictionary = solve(_viewport_size(), _last_toast_height,
		MAX_VISIBLE_TOASTS, MORE_ROW_H if not _toast_queue.is_empty() else 0.0,
		_keep_out_rects(), _drawn_size())
	if not bool(plan.get("ok", false)) or int(plan["max_visible"]) == before:
		return
	if int(plan["max_visible"]) == 0 and panel.size.y > MIN_TOAST_H:
		# The card measured taller than its band. Evicting it here started a
		# loop: the queue handed it straight back on the next pass, the card
		# measured tall again, and the pair never settled (a frame that never
		# finished, measured 2026-12-11). Shrink the card instead: one fewer
		# line re-measures, and the loop ends at one line, which always fits.
		_fit_panel_to_band(panel)
		return
	_reflow()

## Convenience methods

func info(message: String, title: String = "Info", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.INFO, title, duration, action, action_data)

func warning(message: String, title: String = "Warning", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.WARNING, title, duration, action, action_data)

func error(message: String, title: String = "Error", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.ERROR, title, duration, action, action_data)

func success(message: String, title: String = "Success", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.SUCCESS, title, duration, action, action_data)

func loot(message: String, title: String = "Loot", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.LOOT, title, duration, action, action_data)

func achievement(message: String, title: String = "Achievement", duration: float = DEFAULT_DURATION, action: String = "", action_data: Dictionary = {}) -> void:
	show_toast(message, ToastType.ACHIEVEMENT, title, duration, action, action_data)

func show_loot(item_name: String, rarity: String = "common", quantity: int = 1) -> void:
	# The one five-rung ladder (GameTier): common..mythic. Read the
	# canonical palette so a loot toast matches the inventory border.
	var color: Color = GameTier.color(rarity) if GameTier.is_valid(rarity) else UIStyles.COLORS.text_primary
	var msg = "%s x%d" % [item_name, quantity] if quantity > 1 else item_name
	show_toast(msg, ToastType.LOOT, "[%s] %s" % [rarity.capitalize(), "Loot Received"], 6.0, "open_inventory", {"item": item_name})

func show_quest_update(quest_name: String, status: String) -> void:
	var titles = {
		"accepted": "Quest Accepted",
		"progress": "Quest Progress",
		"completed": "Quest Completed",
		"failed": "Quest Failed"
	}
	var icons = {
		"accepted": "[Q]",
		"progress": "[>]",
		"completed": "[+]",
		"failed": "[X]"
	}
	var msg = "%s %s" % [icons.get(status, ""), quest_name]
	show_toast(msg, ToastType.INFO, titles.get(status, "Quest Update"), 7.0, "open_quest_log", {"quest": quest_name})

func show_achievement(achievement_name: String, description: String = "") -> void:
	var msg = "%s\n%s" % [achievement_name, description] if description != "" else achievement_name
	show_toast(msg, ToastType.ACHIEVEMENT, "Achievement Unlocked!", 8.0, "open_achievements", {"achievement": achievement_name})

func get_history() -> Array:
	return _notification_history.duplicate()

func get_unread_count() -> int:
	var count = 0
	for entry in _notification_history:
		if not entry.get("read", false):
			count += 1
	return count

func clear_history() -> void:
	_notification_history.clear()
	_refresh_history_list()
	history_cleared.emit()

func is_center_visible() -> bool:
	return _center_visible
