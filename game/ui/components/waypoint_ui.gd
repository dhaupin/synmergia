## WaypointUI - UI for managing player waypoints
## Handles creation, editing, deletion, and display of waypoints
##
## Round 10 polish: the bare HUD Control now wears the shared title variation
## and chip close button, the list empties into a centred gold-title card, each
## waypoint is a two-line card (tinted plate, drawn icon + name + state words on
## the top line, three equal tap-floor verbs on the bottom line, the tracked
## row framed in gold), the edit/create sheets are CardPanels that ride the
## same DragScroll body so the board keeps its authored rect, and every picker
## and field speaks its own name.
extends Control
# NOTE: WaypointService is an autoload; reference it directly.

const UIStyles = preload("res://ui/components/ui_styles.gd")
## The icon is DRAWN (no emoji/font/atlas): get_icon_string() is empty for
## every kind after the ASCII purge, so a Label showed a blank space.
const WaypointIcon = preload("res://ui/components/waypoint_icon.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

## Security: Escape text to prevent BBCode injection
static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")

# UI Elements
@onready var panel: PanelContainer
@onready var waypoint_list: VBoxContainer
@onready var create_btn: Button
@onready var clear_btn: Button
@onready var close_btn: Button

# Edit panel
@onready var edit_panel: PanelContainer
@onready var edit_name: LineEdit
@onready var edit_color: OptionButton
@onready var edit_icon: OptionButton
@onready var edit_beacon: CheckBox
@onready var edit_locked: CheckBox
@onready var save_btn: Button
@onready var cancel_btn: Button

# Create panel
@onready var create_panel: PanelContainer
@onready var create_name: LineEdit
@onready var create_color: OptionButton
@onready var create_icon: OptionButton
@onready var create_beacon: CheckBox
@onready var create_save_btn: Button
@onready var create_cancel_btn: Button

## The DragScroll body: the list and the edit/create sheets ride inside it, so
## a long list or a sheet never grows the board past its fitted rect.
var _scroll: ScrollContainer
var _scroll_body: VBoxContainer
var _btn_hbox: HBoxContainer

# State
var _editing_waypoint_id: String = ""
var _is_visible: bool = false

func _ready() -> void:
	_inherit_window_theme()
	_setup_ui()
	_connect_signals()
	visible = false
	resized.connect(_fit_panel)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)


## THE ONE THEME DOES NOT CROSS A CANVASLAYER. WaypointUI is a bare Control
## under HudLayer's CanvasLayer (not a UIPanel), so its buttons resolved
## Godot's stock theme: "+ New Waypoint" and "Clear All" drew as loose text
## with no plate. Take the window's theme OBJECT (not a copy), the same law
## UIPanel._inherit_window_theme uses, at boot and again when shown.
func _inherit_window_theme() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var root_theme: Theme = tree.root.theme
	if root_theme != null and theme != root_theme:
		theme = root_theme


## The panel's rect for a canvas and a window. TWO sizes, because the project
## stretches a 1280x720 canvas into whatever window the player has: the canvas
## is what the HUD lays out in, the window is what can be SEEN. The old panel
## was a fixed 320x580 box at the top right, so at 640x360 most of it sat off
## the frame.
static func fit_rect(canvas: Vector2, window: Vector2) -> Rect2:
	var c := canvas
	if c.x <= 0.0 or c.y <= 0.0:
		c = Vector2(1280.0, 720.0)
	var w := window
	if w.x <= 0.0 or w.y <= 0.0:
		w = c
	var k := clampf(minf(w.x / c.x, w.y / c.y), 0.05, 1.0)
	var seen: Vector2 = c * k
	var width: float = clampf(seen.x - 40.0, 220.0, 320.0)
	# Start below the compass bar (it sits at ~10-14% of the height).
	var top: float = clampf(seen.y * 0.145, 56.0, 105.0)
	# Dock on the LEFT, above the bottom-left HUD stack (self frame + chat):
	# the old right dock covered the minimap column at 1280x720.
	var bottom_limit: float = seen.y * 0.70
	var height: float = clampf(bottom_limit - top - 8.0, 140.0, 500.0)
	return Rect2(20.0, top, width, height)


func _fit_panel() -> void:
	if panel == null:
		return
	var win := Vector2.ZERO
	var host := get_window()
	if host != null:
		win = Vector2(host.size)
	var rect := fit_rect(get_viewport_rect().size, win)
	# The scroll body gives way, not the verbs: size its floor to what the
	# fitted rect has left after the header, separator, button row, the VBox
	# gaps and the plate margins, so the panel's own minimum never grows past
	# the rect on a small window (640x360 used to spill the buttons off-frame).
	if _scroll != null and _scroll_body != null:
		var main_vbox := panel.get_node_or_null("MainVBox") as VBoxContainer
		if main_vbox != null:
			var chrome: float = 0.0
			for child in main_vbox.get_children():
				if child == _scroll:
					continue
				chrome += (child as Control).get_combined_minimum_size().y
			var gap: float = float(main_vbox.get_theme_constant("separation"))
			chrome += gap * maxf(0.0, float(main_vbox.get_child_count() - 1))
			var plate: StyleBox = panel.get_theme_stylebox("panel")
			if plate != null:
				chrome += plate.get_minimum_size().y
			_scroll.custom_minimum_size.y = maxf(48.0, rect.size.y - chrome)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = rect.position
	panel.size = rect.size


## Escape closes the panel. The close button was the only way out, and a
## keyboard player had no key for it.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	var cancel := event.is_action_pressed("ui_cancel")
	if not cancel and event is InputEventKey:
		var key := event as InputEventKey
		cancel = key.pressed and not key.echo and key.keycode == KEY_ESCAPE
	if cancel:
		hide_panel()
		get_viewport().set_input_as_handled()

func _tap_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

## Tag one control that stands at the live tap floor. Built once on a small
## boot glass, the footer verbs kept a 112 px floor on a 1280x720 canvas; the
## tag lets `_refresh_floor_sizes` shrink them back when the glass changes.
func _set_floor(ctrl: Control) -> void:
	ctrl.set_meta("wp_floor", true)
	ctrl.custom_minimum_size.y = _tap_floor()

func _refresh_floor_sizes() -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var h: float = _tap_floor()
	for node in panel.find_children("*", "Control", true, false):
		var ctrl := node as Control
		if ctrl != null and ctrl.has_meta("wp_floor"):
			ctrl.custom_minimum_size.y = h

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()
	_fit_panel()

func _setup_ui() -> void:
	# Main panel
	panel = PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -320
	panel.offset_top = 50
	panel.offset_right = -20
	panel.offset_bottom = 600
	add_child(panel)

	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "lg", "md"))

	# Main VBox
	var main_vbox := VBoxContainer.new()
	main_vbox.name = "MainVBox"
	main_vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(main_vbox)

	# Header: the shared gold title variation beside the chip close button.
	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", UIStyles.space("xs"))
	main_vbox.add_child(header)
	var title := Label.new()
	title.name = "Title"
	title.text = "Waypoints"
	UIStyles.apply_panel_title(title)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	close_btn = Button.new()
	close_btn.name = "CloseButton"
	close_btn.text = "X"
	close_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	UIStyles.apply_overlay_button(close_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(close_btn, "Close waypoints", "Closes the waypoint panel")
	close_btn.tooltip_text = "Close waypoints (Esc)"
	close_btn.pressed.connect(hide_panel)
	header.add_child(close_btn)

	var sep := HSeparator.new()
	main_vbox.add_child(sep)

	# One drag-scroll body: the waypoint list and the edit/create sheets share
	# it, so a long list or an open sheet scrolls instead of growing the board.
	_scroll = DragScroll.new()
	_scroll.name = "Scroll"
	_scroll.custom_minimum_size.y = 120
	# The empty-state sentence wraps inside the 320 px board. A horizontal
	# scrollbar would let the list keep its unwrapped width, so the board
	# stayed narrow and the label wrapped one letter per line.
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_vbox.add_child(_scroll)

	_scroll_body = VBoxContainer.new()
	_scroll_body.name = "ScrollBody"
	_scroll_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_body.add_theme_constant_override("separation", UIStyles.space("xs"))
	_scroll.add_child(_scroll_body)

	waypoint_list = VBoxContainer.new()
	waypoint_list.name = "WaypointList"
	waypoint_list.custom_minimum_size.y = 0
	waypoint_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	waypoint_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	_scroll_body.add_child(waypoint_list)

	_setup_edit_panel()
	_setup_create_panel()

	# Footer verbs: two equal-width themed actions, both named.
	_btn_hbox = HBoxContainer.new()
	_btn_hbox.name = "ButtonHBox"
	_btn_hbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	main_vbox.add_child(_btn_hbox)
	create_btn = Button.new()
	create_btn.name = "NewButton"
	create_btn.text = "+ New Waypoint"
	create_btn.theme_type_variation = "GoldButton"
	create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(create_btn)
	UIStyles.apply_accessibility(create_btn, "New waypoint",
		"Creates a waypoint at your current location")
	create_btn.tooltip_text = "Mark your current location"
	create_btn.pressed.connect(_on_create_pressed)
	_btn_hbox.add_child(create_btn)
	clear_btn = Button.new()
	clear_btn.name = "ClearButton"
	clear_btn.text = "Clear All"
	clear_btn.theme_type_variation = "DangerButton"
	clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(clear_btn)
	UIStyles.apply_accessibility(clear_btn, "Clear all waypoints",
		"Deletes all waypoints you are allowed to remove")
	clear_btn.tooltip_text = "Delete all non-locked waypoints"
	clear_btn.pressed.connect(_on_clear_pressed)
	_btn_hbox.add_child(clear_btn)

	# A full button row plus the header must always fit the smallest fitted
	# rect (140 px at 640x360), so the scroll body gives way, not the verbs.
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

## One field label for the sheets (a caption above its control).
func _sheet_title(text: String) -> Label:
	var header := Label.new()
	header.text = text
	UIStyles.apply_panel_title(header)
	return header

## Fill one option picker with the authored colour / icon names.
func _fill_picker(picker: OptionButton, names: Array, accessible_name: String, hint: String) -> void:
	_set_floor(picker)
	picker.focus_mode = Control.FOCUS_ALL
	picker.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	for entry in names:
		picker.add_item(str(entry))
	UIStyles.apply_accessibility(picker, accessible_name, hint)
	picker.tooltip_text = accessible_name

## Style one checkbox in the shared themes and name it for the screen reader.
func _dress_check(box: CheckBox, accessible_name: String, hint: String) -> void:
	box.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(box, accessible_name, hint)
	box.tooltip_text = hint

func _setup_edit_panel() -> void:
	edit_panel = PanelContainer.new()
	edit_panel.name = "EditPanel"
	edit_panel.visible = false
	edit_panel.theme_type_variation = "CardPanel"
	edit_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_body.add_child(edit_panel)

	var edit_vbox := VBoxContainer.new()
	edit_vbox.name = "EditVBox"
	edit_vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	edit_panel.add_child(edit_vbox)

	edit_vbox.add_child(_sheet_title("Edit Waypoint"))

	edit_name = LineEdit.new()
	edit_name.name = "EditName"
	edit_name.placeholder_text = "Waypoint name"
	edit_name.max_length = 32
	_set_floor(edit_name)
	edit_name.focus_mode = Control.FOCUS_ALL
	edit_name.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(edit_name, "Waypoint name", "Up to 32 characters")
	edit_vbox.add_child(edit_name)

	edit_color = OptionButton.new()
	edit_color.name = "EditColor"
	_fill_picker(edit_color, ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "White"],
		"Waypoint colour", "Colour of this waypoint's marker")
	edit_vbox.add_child(edit_color)

	edit_icon = OptionButton.new()
	edit_icon.name = "EditIcon"
	_fill_picker(edit_icon, ["Flag", "Star", "Chest", "Skull", "House", "Cave", "Quest", "Player", "Compass", "Custom"],
		"Waypoint icon", "Icon drawn on the map and the list row")
	edit_vbox.add_child(edit_icon)

	edit_beacon = CheckBox.new()
	edit_beacon.name = "EditBeacon"
	edit_beacon.text = "Show beacon"
	_dress_check(edit_beacon, "Show beacon", "Draw a light beam over this waypoint in the world")
	edit_vbox.add_child(edit_beacon)

	edit_locked = CheckBox.new()
	edit_locked.name = "EditLocked"
	edit_locked.text = "Lock waypoint"
	_dress_check(edit_locked, "Lock waypoint", "Protect this waypoint from edits and deletion")
	edit_vbox.add_child(edit_locked)

	var edit_btn_hbox := HBoxContainer.new()
	edit_btn_hbox.name = "EditButtons"
	edit_btn_hbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	edit_vbox.add_child(edit_btn_hbox)
	save_btn = Button.new()
	save_btn.name = "SaveButton"
	save_btn.text = "Save"
	save_btn.theme_type_variation = "PrimaryButton"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(save_btn)
	UIStyles.apply_accessibility(save_btn, "Save waypoint", "Apply these changes to the waypoint")
	save_btn.pressed.connect(_on_save_pressed)
	edit_btn_hbox.add_child(save_btn)
	cancel_btn = Button.new()
	cancel_btn.name = "CancelButton"
	cancel_btn.text = "Cancel"
	cancel_btn.theme_type_variation = "GhostButton"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(cancel_btn)
	UIStyles.apply_accessibility(cancel_btn, "Cancel edit", "Close the edit sheet without saving")
	cancel_btn.pressed.connect(_on_cancel_edit)
	edit_btn_hbox.add_child(cancel_btn)

func _setup_create_panel() -> void:
	create_panel = PanelContainer.new()
	create_panel.name = "CreatePanel"
	create_panel.visible = false
	create_panel.theme_type_variation = "CardPanel"
	create_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_body.add_child(create_panel)

	var create_vbox := VBoxContainer.new()
	create_vbox.name = "CreateVBox"
	create_vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	create_panel.add_child(create_vbox)

	create_vbox.add_child(_sheet_title("Create Waypoint Here"))

	create_name = LineEdit.new()
	create_name.name = "CreateName"
	create_name.placeholder_text = "Waypoint name"
	create_name.max_length = 32
	_set_floor(create_name)
	create_name.focus_mode = Control.FOCUS_ALL
	create_name.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(create_name, "Waypoint name", "Up to 32 characters")
	create_vbox.add_child(create_name)

	create_color = OptionButton.new()
	create_color.name = "CreateColor"
	_fill_picker(create_color, ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "White"],
		"Waypoint colour", "Colour of this waypoint's marker")
	create_color.selected = 4  # Blue default
	create_vbox.add_child(create_color)

	create_icon = OptionButton.new()
	create_icon.name = "CreateIcon"
	_fill_picker(create_icon, ["Flag", "Star", "Chest", "Skull", "House", "Cave", "Quest", "Player", "Compass", "Custom"],
		"Waypoint icon", "Icon drawn on the map and the list row")
	create_vbox.add_child(create_icon)

	create_beacon = CheckBox.new()
	create_beacon.name = "CreateBeacon"
	create_beacon.text = "Show beacon"
	create_beacon.button_pressed = true
	_dress_check(create_beacon, "Show beacon", "Draw a light beam over this waypoint in the world")
	create_vbox.add_child(create_beacon)

	var create_btn_hbox := HBoxContainer.new()
	create_btn_hbox.name = "CreateButtons"
	create_btn_hbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	create_vbox.add_child(create_btn_hbox)
	create_save_btn = Button.new()
	create_save_btn.name = "CreateButton"
	create_save_btn.text = "Create"
	create_save_btn.theme_type_variation = "PrimaryButton"
	create_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(create_save_btn)
	UIStyles.apply_accessibility(create_save_btn, "Create waypoint", "Marks this spot and closes the sheet")
	create_save_btn.pressed.connect(_on_create_save_pressed)
	create_btn_hbox.add_child(create_save_btn)
	create_cancel_btn = Button.new()
	create_cancel_btn.name = "CreateCancelButton"
	create_cancel_btn.text = "Cancel"
	create_cancel_btn.theme_type_variation = "GhostButton"
	create_cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(create_cancel_btn)
	UIStyles.apply_accessibility(create_cancel_btn, "Cancel new waypoint", "Close the sheet without creating")
	create_cancel_btn.pressed.connect(_on_cancel_create)
	create_btn_hbox.add_child(create_cancel_btn)

func _connect_signals() -> void:
	if WaypointService:
		WaypointService.waypoint_created.connect(_on_waypoint_created)
		WaypointService.waypoint_updated.connect(_on_waypoint_updated)
		WaypointService.waypoint_deleted.connect(_on_waypoint_deleted)
		WaypointService.waypoints_cleared.connect(_on_waypoints_cleared)

func show_panel() -> void:
	_inherit_window_theme()
	visible = true
	_is_visible = true
	edit_panel.visible = false
	create_panel.visible = false
	_show_list(true)
	_refresh_floor_sizes()
	_fit_panel()
	_refresh_waypoint_list()
	if close_btn != null:
		close_btn.grab_focus()

func hide_panel() -> void:
	visible = false
	_is_visible = false
	edit_panel.visible = false
	create_panel.visible = false
	_show_list(true)

func toggle_panel() -> void:
	if visible:
		hide_panel()
	else:
		show_panel()

## The list gives way while a sheet is open: one face in the scroll body.
func _show_list(on: bool) -> void:
	if waypoint_list != null and is_instance_valid(waypoint_list):
		waypoint_list.visible = on
	if on and _scroll != null and is_instance_valid(_scroll):
		_scroll.scroll_vertical = 0

func _refresh_waypoint_list() -> void:
	# Clear existing. remove_child FIRST: queue_free defers the removal, so a
	# refresh added the new rows beside the old ones for a frame (a doubled
	# list on every signal).
	for child in waypoint_list.get_children():
		waypoint_list.remove_child(child)
		child.queue_free()

	if not PlayerManager or not WaypointService:
		if clear_btn != null and is_instance_valid(clear_btn):
			clear_btn.disabled = true
		return

	var player_id := str(PlayerManager.get_local_player_id())
	var waypoints: Array = WaypointService.get_waypoints(player_id)
	if clear_btn != null and is_instance_valid(clear_btn):
		var none_left: bool = waypoints.is_empty()
		clear_btn.disabled = none_left
		clear_btn.tooltip_text = "No waypoints to clear." if none_left else "Delete all non-locked waypoints"
		UIStyles.apply_accessibility(clear_btn, "Clear all waypoints",
			"No waypoints to clear." if none_left else "Deletes all waypoints you are allowed to remove")

	if waypoints.is_empty():
		waypoint_list.add_child(_make_empty_card())
		return

	for wp_data in waypoints:
		var row := _create_waypoint_row(wp_data)
		waypoint_list.add_child(row)

## The shared centred empty card (gold title, caption hint) instead of a lone
## centred sentence. The hint carries two authored lines: an autowrap label at
## width 0 measures one word per line and grows the card before layout.
func _make_empty_card() -> CenterContainer:
	var center := CenterContainer.new()
	center.name = "EmptyState"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyCard"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 236.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.name = "EmptyBody"
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = "No waypoints"
	title.tooltip_text = "No waypoints"
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = "Mark your current spot with\n+ New Waypoint."
	hint.tooltip_text = "Click New Waypoint to create one at your current location."
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	return center

func _create_waypoint_row(wp_data: Dictionary) -> Control:
	var wp_name := str(wp_data.get("name", "Waypoint"))
	# A tinted PANEL wraps the row: an HBoxContainer paints no "panel" box, so
	# the old tint override on it was invisible.
	var row := PanelContainer.new()
	# A unique name per row: two rows sharing "WaypointRow" made Godot
	# auto-rename the second to "@PanelContainer@N", so the accessibility
	# tree could not tell one waypoint from another.
	var row_id: String = str(wp_data.get("id", ""))
	row.name = "WaypointRow_%s" % row_id if row_id != "" else "WaypointRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var color := WaypointService.get_color_value(wp_data.get("color", 4))

	# The three row actions had NO text at all (`"" if is_active else ""`), so
	# a player saw three blank buttons. Each one states what it does, in words
	# the a11y surface repeats.
	var wp_id: String = str(wp_data.get("id", ""))
	var active_id := ""
	if PlayerManager:
		active_id = str(WaypointService.get_active_waypoint(str(PlayerManager.get_local_player_id())).get("id", ""))
	var is_active: bool = wp_id != "" and active_id == wp_id

	# The colour marks the waypoint's own tint, drawn on a real panel; the
	# tracked row adds a gold frame so "which one am I following" reads at a
	# glance without relying on the verb word alone.
	var tint := Color(color.r, color.g, color.b, 0.12)
	if is_active:
		row.add_theme_stylebox_override("panel",
			UIStyles.create_panel_style(tint, UIStyles.COLORS.accent_gold, 1, "sm", "xs"))
	else:
		row.add_theme_stylebox_override("panel", UIStyles.create_solid_style(tint, "sm"))
	UIStyles.apply_accessibility(row, wp_name, "A waypoint you marked", Control.FOCUS_NONE)

	# Two lines: identity on top (icon, name, state words), verbs below.
	var body := VBoxContainer.new()
	body.name = "RowBody"
	body.add_theme_constant_override("separation", UIStyles.space("xs"))
	row.add_child(body)

	var top := HBoxContainer.new()
	top.name = "RowTop"
	top.add_theme_constant_override("separation", UIStyles.space("xs"))
	body.add_child(top)

	var icon := WaypointIcon.new()
	icon.name = "WaypointIcon"
	icon.set_kind(int(wp_data.get("icon", 0)), color)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(icon)

	var name_label := Label.new()
	name_label.name = "RowName"
	name_label.text = _esc(str(wp_data.get("name", "Waypoint")))
	name_label.tooltip_text = wp_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	# A 32-character name must not force the left-docked board wider than its
	# authored 320 px (measured: one long row asked for 468 px and pushed the
	# panel to 492). Clipping with an ellipsis keeps the label's minimum at
	# zero, so the row verbs stay whole inside the row.
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.custom_minimum_size.x = 0
	top.add_child(name_label)

	# Lock indicator
	# Words, not blank labels: the ASCII purge left both state markers empty.
	if wp_data.get("is_locked", false):
		var lock := Label.new()
		lock.name = "Locked"
		lock.text = "Locked"
		lock.theme_type_variation = "CaptionLabel"
		lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lock.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		UIStyles.apply_accessibility(lock, "Locked waypoint", "Cannot be edited or deleted", Control.FOCUS_NONE)
		top.add_child(lock)

	# Quest indicator
	if wp_data.get("is_quest_waypoint", false):
		var quest := Label.new()
		quest.name = "Quest"
		quest.text = "Quest"
		quest.theme_type_variation = "CaptionLabel"
		quest.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		quest.add_theme_color_override("font_color", UIStyles.COLORS.info)
		UIStyles.apply_accessibility(quest, "Quest waypoint", "Placed by a quest", Control.FOCUS_NONE)
		top.add_child(quest)

	var actions := HBoxContainer.new()
	actions.name = "RowActions"
	actions.add_theme_constant_override("separation", UIStyles.space("xs"))
	body.add_child(actions)

	# Activate button
	var track_btn := Button.new()
	track_btn.name = "TrackButton"
	track_btn.text = "Tracking" if is_active else "Track"
	track_btn.theme_type_variation = "GhostButton" if is_active else "PrimaryButton"
	track_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(track_btn)
	track_btn.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(track_btn,
		("Stop tracking " if is_active else "Track ") + wp_name,
		"Points the compass and the world beacon at this waypoint")
	track_btn.pressed.connect(func(): _on_activate_pressed(wp_id))
	actions.add_child(track_btn)

	# Edit button
	var edit_btn := Button.new()
	edit_btn.name = "EditButton"
	edit_btn.text = "Edit"
	edit_btn.theme_type_variation = "GhostButton"
	edit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_floor(edit_btn)
	edit_btn.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(edit_btn, "Edit " + wp_name, "Change this waypoint's name, colour or icon")
	edit_btn.pressed.connect(func(): _on_edit_pressed(wp_data))
	actions.add_child(edit_btn)

	# Delete button
	if not wp_data.get("is_locked", false) and not wp_data.get("is_quest_waypoint", false):
		var del_btn := Button.new()
		del_btn.name = "DeleteButton"
		del_btn.text = "Delete"
		del_btn.theme_type_variation = "DangerButton"
		del_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_set_floor(del_btn)
		del_btn.focus_mode = Control.FOCUS_ALL
		UIStyles.apply_accessibility(del_btn, "Delete " + wp_name, "Remove this waypoint")
		del_btn.pressed.connect(func(): _on_delete_pressed(wp_id))
		actions.add_child(del_btn)

	return row

func _on_create_pressed() -> void:
	edit_panel.visible = false
	create_panel.visible = true
	create_name.text = ""
	_show_list(false)

func _on_edit_pressed(wp_data: Dictionary) -> void:
	_editing_waypoint_id = wp_data.get("id", "")
	edit_name.text = wp_data.get("name", "")
	edit_color.selected = wp_data.get("color", 4)
	edit_icon.selected = wp_data.get("icon", 0)
	edit_beacon.button_pressed = wp_data.get("show_beacon", true)
	edit_locked.button_pressed = wp_data.get("is_locked", false)

	create_panel.visible = false
	edit_panel.visible = true
	_show_list(false)

## Track / stop tracking: a second press on the tracked row deactivates it, so
## the button's word matches what the press will do.
func _on_activate_pressed(waypoint_id: String) -> void:
	if not PlayerManager or not WaypointService:
		return
	var player_id := str(PlayerManager.get_local_player_id())
	if str(WaypointService.get_active_waypoint(player_id).get("id", "")) == waypoint_id:
		WaypointService.deactivate_waypoint(player_id)
	else:
		WaypointService.activate_waypoint(player_id, waypoint_id)
	_refresh_waypoint_list()

func _on_delete_pressed(waypoint_id: String) -> void:
	if not PlayerManager or not WaypointService:
		return
	WaypointService.delete_waypoint(str(PlayerManager.get_local_player_id()), waypoint_id)

func _on_clear_pressed() -> void:
	InteractionModal.show_modal(self, "Clear Waypoints",
		"Delete all non-locked waypoints?", "Delete", false,
		func(_text: String) -> void: _on_confirm_clear(), true)

func _on_confirm_clear() -> void:
	if not PlayerManager or not WaypointService:
		return
	WaypointService.clear_waypoints(str(PlayerManager.get_local_player_id()))

func _on_save_pressed() -> void:
	if not PlayerManager or not WaypointService or _editing_waypoint_id.is_empty():
		return

	var updates := {
		"name": edit_name.text,
		"color": edit_color.selected,
		"icon": edit_icon.selected,
		"show_beacon": edit_beacon.button_pressed,
		"is_locked": edit_locked.button_pressed
	}

	WaypointService.update_waypoint(str(PlayerManager.get_local_player_id()), _editing_waypoint_id, updates)
	edit_panel.visible = false
	_editing_waypoint_id = ""
	_show_list(true)
	_refresh_waypoint_list()

func _on_cancel_edit() -> void:
	edit_panel.visible = false
	_editing_waypoint_id = ""
	_show_list(true)

func _on_create_save_pressed() -> void:
	if not PlayerManager or not WaypointService:
		return

	var name := create_name.text.strip_edges()
	if name.is_empty():
		# An unnamed waypoint used to save as "Waypoint 1797812255" (a Unix
		# timestamp). Number it from the player's current list instead.
		var pid := str(PlayerManager.get_local_player_id())
		var used := {}
		for wp in WaypointService.get_waypoints(pid):
			used[str(wp.get("name", ""))] = true
		var next_index := 1
		while used.has("Waypoint %d" % next_index):
			next_index += 1
		name = "Waypoint %d" % next_index

	var updates := {
		"color": create_color.selected,
		"icon": create_icon.selected,
		"show_beacon": create_beacon.button_pressed
	}

	# Create waypoint at current position
	var result := WaypointService.create_waypoint_here(str(PlayerManager.get_local_player_id()), name)
	if result.get("success", false):
		# Apply additional settings
		var wp_id: String = result.waypoint.get("id", "")
		if not wp_id.is_empty():
			WaypointService.update_waypoint(str(PlayerManager.get_local_player_id()), wp_id, updates)

	create_panel.visible = false
	_show_list(true)
	_refresh_waypoint_list()

func _on_cancel_create() -> void:
	create_panel.visible = false
	_show_list(true)

func _on_waypoint_created(player_id: String, waypoint: Dictionary) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		_refresh_waypoint_list()

func _on_waypoint_updated(player_id: String, waypoint: Dictionary) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		_refresh_waypoint_list()

func _on_waypoint_deleted(player_id: String, waypoint_id: String) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		_refresh_waypoint_list()

func _on_waypoints_cleared(player_id: String, count: int) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		_refresh_waypoint_list()
