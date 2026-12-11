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
	ToastType.LOOT: Color(1.0, 0.85, 0.1),
	ToastType.ACHIEVEMENT: Color(0.8, 0.3, 1.0)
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
## The measured height of the last toast (the law's one real input).
var _last_toast_height: float = FALLBACK_TOAST_H
## An explicit size for the law. The viewport's own size_changed signal sets
## it, so a headless gate can ask the same door without a display server.
var _size_override: Vector2 = Vector2.ZERO
## One named reason is logged once, not once per toast.
var _refusal_logged: String = ""
var _notification_center: Control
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
	apply_viewport_size(_viewport_size())


func _on_viewport_resized() -> void:
	_size_override = Vector2.ZERO
	apply_viewport_size(_viewport_size())

func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	# Apply default accessibility settings via the settings updater.
	update_accessibility_settings(false, 1.0, false)
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# Update toast stack children
	if _toast_stack:
		for child in _toast_stack.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var style: StyleBoxFlat = child.get_theme_stylebox("panel")
				if style:
					if high_contrast:
						style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
						style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
					else:
						style.bg_color = UIStyles.COLORS.background_dark
						style.border_color = UIStyles.COLORS.border

			# Update text sizes
			var scale = UIStyles.get_text_scale()
			for label_name in ["Message", "ProgressBar"]:
				var label: Label = child.get_node_or_null(label_name)
				if label:
					var current_size: int = label.get_theme_font_size("font_size")
					if current_size > 0:
						label.add_theme_font_size_override("font_size", int(current_size * scale))

	# Update notification center
	if _notification_center and is_instance_valid(_notification_center):
		_notification_center.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		for child in _notification_center.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var style: StyleBoxFlat = child.get_theme_stylebox("panel")
				if style:
					if high_contrast:
						style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
						style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
			elif child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var scale = UIStyles.get_text_scale()
				var current_size: int = child.get_theme_font_size("font_size")
				if current_size > 0:
					child.add_theme_font_size_override("font_size", int(current_size * scale))
			elif child is Label:
				var scale = UIStyles.get_text_scale()
				var current_size: int = child.get_theme_font_size("font_size")
				if current_size > 0:
					child.add_theme_font_size_override("font_size", int(current_size * scale))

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

func _create_notification_center() -> Control:
	var panel := PanelContainer.new()
	panel.name = "NotificationCenter"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -250
	panel.offset_top = -200
	panel.offset_right = 250
	panel.offset_bottom = 200
	panel.focus_mode = Control.FOCUS_ALL
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.accent_gold, 2, "lg", "md"))
	panel.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(vbox)

	# Header
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = 40
	vbox.add_child(header)

	var title := Label.new()
	title.text = "Notification Center"
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "[X]"
	close_btn.custom_minimum_size = Vector2(30, 30)
	close_btn.focus_mode = Control.FOCUS_ALL
	close_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	close_btn.pressed.connect(_close_notification_center)
	header.add_child(close_btn)

	var clear_all_btn := Button.new()
	clear_all_btn.text = "Clear All"
	clear_all_btn.custom_minimum_size = Vector2(80, 30)
	clear_all_btn.focus_mode = Control.FOCUS_ALL
	clear_all_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	# Clear All clears; the [X] only closes (it used to be wired to both,
	# so closing the center wiped the history and Clear All did nothing).
	clear_all_btn.pressed.connect(_clear_all_notifications)
	header.add_child(clear_all_btn)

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
		_refresh_history_list()
		_notification_center.grab_focus()
	notification_center_toggled.emit(_center_visible)

func _close_notification_center() -> void:
	_center_visible = false
	_notification_center.visible = false
	notification_center_toggled.emit(false)

func _clear_all_notifications() -> void:
	_notification_history.clear()
	_refresh_history_list()
	history_cleared.emit()

func _refresh_history_list() -> void:
	var container := _history_container
	if container == null or not is_instance_valid(container):
		return

	for child in container.get_children():
		child.queue_free()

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

	item.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		Color(0.1, 0.1, 0.15, 0.8), UIStyles.COLORS.border, 1, "sm", "xs"))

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

	var read_btn := Button.new()
	read_btn.text = "Read" if entry.get("read", false) else "Mark Read"
	read_btn.custom_minimum_size = Vector2(70, 24)
	read_btn.disabled = entry.get("read", false)
	read_btn.focus_mode = Control.FOCUS_ALL
	read_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	read_btn.pressed.connect(func(): _mark_history_read(index))
	hbox.add_child(read_btn)

	var delete_btn := Button.new()
	delete_btn.text = "[X]"
	delete_btn.custom_minimum_size = Vector2(24, 24)
	delete_btn.add_theme_color_override("font_color", UIStyles.COLORS.error)
	delete_btn.focus_mode = Control.FOCUS_ALL
	delete_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	delete_btn.pressed.connect(func(): _remove_history_item(index))
	hbox.add_child(delete_btn)

	item.gui_input.connect(func(e): _on_history_item_click(e, entry))
	return item

func _on_history_item_click(event: InputEvent, entry: Dictionary) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if entry.has("action") and entry.action != "":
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
	if rect.size.x <= 0.0:
		# Not one whole card fits clear of the centre: keep the band above the
		# centre as the waiting row's place and say that nothing can be shown.
		var w: float = minf(STACK_WIDTH_COMPACT, maxf(80.0, viewport.x - 2.0 * STACK_EDGE))
		var gate: float = minf(limit, centre.position.y - KEEP_OUT_GAP)
		rect = Rect2(STACK_EDGE, STACK_TOP_COMPACT, w, maxf(0.0, gate - STACK_TOP_COMPACT))
		placed_compact = true

	var room: float = maxf(0.0, rect.size.y - maxf(0.0, reserved))
	var by_room: int = int(floor(room / card_h))
	var max_visible: int = mini(cap, by_room)
	if placed_compact:
		max_visible = mini(max_visible, COMPACT_VISIBLE_MAX)
	if rect.size.x < MIN_BAND_W:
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
	var parent := get_parent()
	if parent == null:
		return out
	for panel_name in ["Minimap", "QuestTracker", "TargetFrame"]:
		var panel := parent.get_node_or_null(NodePath(panel_name)) as Control
		if panel == null or not panel.visible:
			continue
		if panel.size.x < 1.0 or panel.size.y < 1.0:
			continue
		out.append(panel.get_global_rect())
	return out


## The one resize door. The viewport's `size_changed` signal calls it with the
## real size; a headless gate calls it with the size it wants to judge.
func apply_viewport_size(viewport: Vector2) -> void:
	_size_override = viewport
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
		return
	_refusal_logged = ""
	_plan = plan
	var rect: Rect2 = plan["rect"]
	_toast_stack.offset_left = rect.position.x
	_toast_stack.offset_top = rect.position.y
	_toast_stack.offset_right = rect.position.x + rect.size.x
	_toast_stack.custom_minimum_size.x = rect.size.x
	var limit: int = int(plan["max_visible"])
	while _active_toasts.size() > limit:
		var panel: Control = _active_toasts.pop_back()
		var data: Dictionary = panel.get_meta("toast_data", {})
		if not data.is_empty():
			_toast_queue.push_front(data)
		panel.queue_free()
	while _active_toasts.size() < limit and not _toast_queue.is_empty():
		_create_and_show_toast(_toast_queue.pop_front())
	_update_more_row()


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
		msg_lbl.custom_minimum_size = Vector2(280, 0)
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
	var progress := ProgressBar.new()
	progress.name = "ProgressBar"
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
	var slide_from := Vector2(420.0 if not bool(_plan.get("compact", false)) else 40.0, 0.0)
	var start_pos = panel.position + slide_from
	panel.position = start_pos

	var tween: Tween = UIStyles.create_accessible_tween(panel, slide_dur)
	tween.parallel().tween_property(panel, "modulate:a", 1.0, fade_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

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

func _on_toast_click(event: InputEvent, panel: Control) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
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
	if bool(plan.get("ok", false)) and int(plan["max_visible"]) != before:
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
