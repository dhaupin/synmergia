## WaypointUI - UI for managing player waypoints
## Handles creation, editing, deletion, and display of waypoints
extends Control
# NOTE: WaypointService is an autoload; reference it directly.

const UIStyles = preload("res://ui/components/ui_styles.gd")
## The icon is DRAWN (no emoji/font/atlas): get_icon_string() is empty for
## every kind after the ASCII purge, so a Label showed a blank space.
const WaypointIcon = preload("res://ui/components/waypoint_icon.gd")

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

# Confirm dialog

# State
var _editing_waypoint_id: String = ""
var _is_visible: bool = false

func _ready() -> void:
	_inherit_window_theme()
	_setup_ui()
	_connect_signals()
	visible = false
	resized.connect(_fit_panel)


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
	panel.add_child(main_vbox)

	# Header
	var header := HBoxContainer.new()
	header.name = "Header"
	var title := Label.new()
	title.text = "Waypoints"
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	close_btn = Button.new()
	close_btn.name = "CloseButton"
	close_btn.text = "X"
	UIStyles.apply_accessibility(close_btn, "Close waypoints", "Closes the waypoint panel")
	close_btn.pressed.connect(hide_panel)
	header.add_child(close_btn)
	main_vbox.add_child(header)

	var sep := HSeparator.new()
	main_vbox.add_child(sep)

	# Waypoint list scroll
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size.y = 120
	# The empty-state sentence wraps inside the 320 px board. A horizontal
	# scrollbar would let the list keep its unwrapped width, so the board
	# stayed narrow and the label wrapped one letter per line.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_vbox.add_child(scroll)

	waypoint_list = VBoxContainer.new()
	waypoint_list.name = "WaypointList"
	waypoint_list.custom_minimum_size.y = 0
	waypoint_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(waypoint_list)

	# Buttons
	var btn_hbox := HBoxContainer.new()
	btn_hbox.name = "ButtonHBox"
	create_btn = Button.new()
	create_btn.text = "+ New Waypoint"
	create_btn.theme_type_variation = "GoldButton"
	create_btn.pressed.connect(_on_create_pressed)
	btn_hbox.add_child(create_btn)
	clear_btn = Button.new()
	clear_btn.text = "Clear All"
	clear_btn.theme_type_variation = "DangerButton"
	clear_btn.pressed.connect(_on_clear_pressed)
	btn_hbox.add_child(clear_btn)
	main_vbox.add_child(btn_hbox)

	_setup_edit_panel()
	_setup_create_panel()

func _setup_edit_panel() -> void:
	edit_panel = PanelContainer.new()
	edit_panel.name = "EditPanel"
	edit_panel.visible = false
	panel.get_node("MainVBox").add_child(edit_panel)

	var edit_vbox := VBoxContainer.new()
	edit_vbox.name = "EditVBox"
	edit_panel.add_child(edit_vbox)

	var edit_header := Label.new()
	edit_header.text = "Edit Waypoint"
	edit_vbox.add_child(edit_header)

	edit_name = LineEdit.new()
	edit_name.placeholder_text = "Waypoint name"
	edit_name.max_length = 32
	edit_vbox.add_child(edit_name)

	edit_color = OptionButton.new()
	for color_name in ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "White"]:
		edit_color.add_item(color_name)
	edit_vbox.add_child(edit_color)

	edit_icon = OptionButton.new()
	for icon_name in ["Flag", "Star", "Chest", "Skull", "House", "Cave", "Quest", "Player", "Compass", "Custom"]:
		edit_icon.add_item(icon_name)
	edit_vbox.add_child(edit_icon)

	edit_beacon = CheckBox.new()
	edit_beacon.text = "Show beacon"
	edit_vbox.add_child(edit_beacon)

	edit_locked = CheckBox.new()
	edit_locked.text = "Lock waypoint"
	edit_vbox.add_child(edit_locked)

	var edit_btn_hbox := HBoxContainer.new()
	save_btn = Button.new()
	save_btn.text = "Save"
	save_btn.theme_type_variation = "PrimaryButton"
	save_btn.pressed.connect(_on_save_pressed)
	edit_btn_hbox.add_child(save_btn)
	cancel_btn = Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.theme_type_variation = "GhostButton"
	cancel_btn.pressed.connect(_on_cancel_edit)
	edit_btn_hbox.add_child(cancel_btn)
	edit_vbox.add_child(edit_btn_hbox)

func _setup_create_panel() -> void:
	create_panel = PanelContainer.new()
	create_panel.name = "CreatePanel"
	create_panel.visible = false
	panel.get_node("MainVBox").add_child(create_panel)

	var create_vbox := VBoxContainer.new()
	create_vbox.name = "CreateVBox"
	create_panel.add_child(create_vbox)

	var create_header := Label.new()
	create_header.text = "Create Waypoint Here"
	create_vbox.add_child(create_header)

	create_name = LineEdit.new()
	create_name.placeholder_text = "Waypoint name"
	create_name.max_length = 32
	create_vbox.add_child(create_name)

	create_color = OptionButton.new()
	for color_name in ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "White"]:
		create_color.add_item(color_name)
	create_color.selected = 4  # Blue default
	create_vbox.add_child(create_color)

	create_icon = OptionButton.new()
	for icon_name in ["Flag", "Star", "Chest", "Skull", "House", "Cave", "Quest", "Player", "Compass", "Custom"]:
		create_icon.add_item(icon_name)
	create_vbox.add_child(create_icon)

	create_beacon = CheckBox.new()
	create_beacon.text = "Show beacon"
	create_beacon.button_pressed = true
	create_vbox.add_child(create_beacon)

	var create_btn_hbox := HBoxContainer.new()
	create_save_btn = Button.new()
	create_save_btn.text = "Create"
	create_save_btn.theme_type_variation = "PrimaryButton"
	create_save_btn.pressed.connect(_on_create_save_pressed)
	create_btn_hbox.add_child(create_save_btn)
	create_cancel_btn = Button.new()
	create_cancel_btn.text = "Cancel"
	create_cancel_btn.theme_type_variation = "GhostButton"
	create_cancel_btn.pressed.connect(_on_cancel_create)
	create_btn_hbox.add_child(create_cancel_btn)
	create_vbox.add_child(create_btn_hbox)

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
	_fit_panel()
	_refresh_waypoint_list()
	if close_btn != null:
		close_btn.grab_focus()

func hide_panel() -> void:
	visible = false
	_is_visible = false
	edit_panel.visible = false
	create_panel.visible = false

func toggle_panel() -> void:
	if visible:
		hide_panel()
	else:
		show_panel()

func _refresh_waypoint_list() -> void:
	# Clear existing. remove_child FIRST: queue_free defers the removal, so a
	# refresh added the new rows beside the old ones for a frame (a doubled
	# list on every signal).
	for child in waypoint_list.get_children():
		waypoint_list.remove_child(child)
		child.queue_free()

	if not PlayerManager or not WaypointService:
		return

	var player_id := str(PlayerManager.get_local_player_id())
	var waypoints: Array = WaypointService.get_waypoints(player_id)

	if waypoints.is_empty():
		var empty := Label.new()
		empty.text = "No waypoints.\nClick 'New Waypoint' to create one at your current location."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# The sentence is wider than the 320 px board. Without wrapping its
		# minimum width grew the PanelContainer past the right edge of a
		# 1280x720 frame (the empty state was cut off mid-sentence).
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		waypoint_list.add_child(empty)
		return

	for wp_data in waypoints:
		var row := _create_waypoint_row(wp_data)
		waypoint_list.add_child(row)

func _create_waypoint_row(wp_data: Dictionary) -> Control:
	var wp_name := str(wp_data.get("name", "Waypoint"))
	# A tinted PANEL wraps the row: an HBoxContainer paints no "panel" box, so
	# the old tint override on it was invisible.
	var row := PanelContainer.new()
	row.name = "WaypointRow"
	row.custom_minimum_size.y = 40
	var hbox := HBoxContainer.new()
	hbox.name = "Row"
	hbox.custom_minimum_size.y = 40
	hbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	row.add_child(hbox)

	var color := WaypointService.get_color_value(wp_data.get("color", 4))

	var icon := WaypointIcon.new()
	icon.name = "WaypointIcon"
	icon.set_kind(int(wp_data.get("icon", 0)), color)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(icon)

	var name_label := Label.new()
	name_label.text = _esc(str(wp_data.get("name", "Waypoint")))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A 32-character name must not force the left-docked board wider than its
	# authored 320 px (measured: one long row asked for 468 px and pushed the
	# panel to 492). Clipping with an ellipsis keeps the label's minimum at
	# zero, so the three row verbs stay whole inside the row.
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.custom_minimum_size.x = 0
	hbox.add_child(name_label)

	# Lock indicator
	# Words, not blank labels: the ASCII purge left both state markers empty.
	if wp_data.get("is_locked", false):
		var lock := Label.new()
		lock.name = "Locked"
		lock.text = "Locked"
		UIStyles.apply_accessibility(lock, "Locked waypoint", "Cannot be edited or deleted", Control.FOCUS_NONE)
		hbox.add_child(lock)

	# Quest indicator
	if wp_data.get("is_quest_waypoint", false):
		var quest := Label.new()
		quest.name = "Quest"
		quest.text = "Quest"
		UIStyles.apply_accessibility(quest, "Quest waypoint", "Placed by a quest", Control.FOCUS_NONE)
		hbox.add_child(quest)

	# The colour marks the waypoint's own tint, drawn on a real panel.
	row.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(Color(color.r, color.g, color.b, 0.12), "sm"))
	UIStyles.apply_accessibility(row, wp_name, "A waypoint you marked", Control.FOCUS_NONE)

	# Activate button
	# The three row actions had NO text at all (`"" if is_active else ""`), so
	# a player saw three blank buttons. Each one states what it does, in words
	# the a11y surface repeats.
	var wp_id: String = str(wp_data.get("id", ""))
	var active_id := ""
	if PlayerManager:
		active_id = str(WaypointService.get_active_waypoint(str(PlayerManager.get_local_player_id())).get("id", ""))
	var is_active: bool = wp_id != "" and active_id == wp_id

	var track_btn := Button.new()
	track_btn.name = "TrackButton"
	track_btn.text = "Tracking" if is_active else "Track"
	track_btn.theme_type_variation = "GhostButton" if is_active else "PrimaryButton"
	UIStyles.apply_accessibility(track_btn,
		("Stop tracking " if is_active else "Track ") + wp_name,
		"Points the compass and the world beacon at this waypoint")
	track_btn.pressed.connect(func(): _on_activate_pressed(wp_id))
	hbox.add_child(track_btn)

	# Edit button
	var edit_btn := Button.new()
	edit_btn.name = "EditButton"
	edit_btn.text = "Edit"
	edit_btn.theme_type_variation = "GhostButton"
	UIStyles.apply_accessibility(edit_btn, "Edit " + wp_name, "Change this waypoint's name, colour or icon")
	edit_btn.pressed.connect(func(): _on_edit_pressed(wp_data))
	hbox.add_child(edit_btn)

	# Delete button
	if not wp_data.get("is_locked", false) and not wp_data.get("is_quest_waypoint", false):
		var del_btn := Button.new()
		del_btn.name = "DeleteButton"
		del_btn.text = "Delete"
		del_btn.theme_type_variation = "DangerButton"
		UIStyles.apply_accessibility(del_btn, "Delete " + wp_name, "Remove this waypoint")
		del_btn.pressed.connect(func(): _on_delete_pressed(wp_id))
		hbox.add_child(del_btn)

	return row

func _on_create_pressed() -> void:
	edit_panel.visible = false
	create_panel.visible = true
	create_name.text = ""

func _on_edit_pressed(wp_data: Dictionary) -> void:
	_editing_waypoint_id = wp_data.get("id", "")
	edit_name.text = wp_data.get("name", "")
	edit_color.selected = wp_data.get("color", 4)
	edit_icon.selected = wp_data.get("icon", 0)
	edit_beacon.button_pressed = wp_data.get("show_beacon", true)
	edit_locked.button_pressed = wp_data.get("is_locked", false)

	create_panel.visible = false
	edit_panel.visible = true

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
	_refresh_waypoint_list()

func _on_cancel_edit() -> void:
	edit_panel.visible = false
	_editing_waypoint_id = ""

func _on_create_save_pressed() -> void:
	if not PlayerManager or not WaypointService:
		return

	var name := create_name.text
	if name.is_empty():
		name = "Waypoint %d" % Time.get_unix_time_from_system()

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
	_refresh_waypoint_list()

func _on_cancel_create() -> void:
	create_panel.visible = false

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
