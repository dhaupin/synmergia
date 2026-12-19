## SettingsPanel - Game settings UI
## Categories: Graphics, Audio, Controls, Gameplay, Accessibility, Social
## Keybind remapping with conflict detection, UI scale, colorblind shaders
## Wired to PlayerConfig for persistent settings.
extends "res://ui/components/ui_panel.gd"
class_name SettingsPanel

enum Category {
	GRAPHICS = 0,
	AUDIO = 1,
	CONTROLS = 2,
	GAMEPLAY = 3,
	ACCESSIBILITY = 4,
	SOCIAL = 5
}

## THE TAP FLOOR (round 108). A setting row IS the box a finger presses, and
## the footer, the tabs and a keybind chip are boxes too: at 800x450 the pane
## drew 36-unit rows and a 40-unit footer, i.e. 22 and 25 PHYSICAL px, while
## the law asks 44. The authored minimum is the smallest the pane is allowed to
## look; the floor wins where the glass is small.
const SETTING_ROW_MIN: float = 36.0
const FOOTER_ROW_MIN: float = 40.0
const KEYBIND_MIN_Y: float = 28.0

## One row height for every pressed box in this pane, measured on the glass.
static func setting_row_height() -> float:
	return maxf(SETTING_ROW_MIN, UIStyles.tap_floor())
## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null

func _event_hub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null

func _input_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InputManager")) if tree and tree.root else null

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null


const MenuManagerScript = preload("res://ui/components/menu_manager.gd")
## The one binding table. A rebind asks it whether a key is already taken
## before it writes anything (KeybindLaw.owner_of_key).
const KeybindLaw = preload("res://core/input/keybind_law.gd")

## The ONE record for every preset-backed Graphics dropdown (resolution sizes,
## window modes, quality / shadow tiers, anti-aliasing modes). The panel used to
## hardcode BOTH the labels and what an index meant, so the meaning of "2" was
## authored here and nowhere a service could read it.
##
## Resolved through the SCRIPT PATH, never the bare `GraphicsPresetsData`
## class_name: this panel must still parse in --script mode and on a tree whose
## class cache predates the record. A missing record does not fall back to a
## private copy of the list -- the row REFUSES by name (see
## _create_preset_refusal_row).
const GRAPHICS_PRESETS_PATH := "res://core/schemas/graphics_presets_data.gd"

## One preset list's option labels, or [] when the record is missing. "" is
## never a valid answer here: an absent list and an empty list are the same
## refusal, and the caller names it.
static func _preset_labels(list_name: String) -> PackedStringArray:
	if not ResourceLoader.exists(GRAPHICS_PRESETS_PATH):
		return PackedStringArray()
	var script = load(GRAPHICS_PRESETS_PATH)
	if script == null:
		return PackedStringArray()
	return script.labels(list_name)

var _current_category: Category = Category.GRAPHICS
var _category_containers: Dictionary = {}
## The one page scroller (CategoryScroll/Scroll) and the stack it carries.
var _category_scroll: ScrollContainer = null
var _category_stack: VBoxContainer = null
var _floor_tab_bar: HBoxContainer = null
var _floor_tab_buttons: Array = []
var _floor_footer_row: HBoxContainer = null
var _floor_footer_buttons: Array = []

var _setting_controls: Dictionary = {}
var _setting_keys: Array = []

## The seven chat-channel rows are not settings of their own: they read and
## write ONE authored dictionary (`channel_toggles`), so they are tracked here
## instead of in `_setting_controls` (which is keyed by one setting per row).
var _channel_controls: Dictionary = {}
## The On/Off readout beside each channel toggle, keyed by channel.
var _channel_value_labels: Dictionary = {}

## Keybind remapping state
var _keybind_actions: Dictionary = {}
var _remapping_action: String = ""
var _remap_button: Button = null

## The pane's authored board. One constant, because the seat and the size were
## the same two numbers written three times.
const PANEL_BOX := Vector2(700, 550)
## A tall/narrow canvas (the 500-wide web preview is 1280 x 1654) keeps the
## fixed 700x550 board small while the touch floor makes every row tall, so
## the list showed one row at a time. On such a canvas the board grows to
## most of the view, which gives the scrolling list room for many rows.
const TALL_ASPECT_MAX: float = 1.25
const TALL_VIEW_FRAC: float = 0.86
const PANEL_HEIGHT_MAX: float = 640.0

## The board size that fits the CURRENT canvas. Landscape keeps the authored
## width and grows only as tall as the canvas allows; a tall canvas fills
## most of the height and width. Never exceeds 86-92% of the viewport.
func _fitted_panel_size() -> Vector2:
	var vp := Vector2.ZERO
	if is_inside_tree():
		vp = get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return PANEL_BOX
	if vp.x / vp.y < TALL_ASPECT_MAX:
		return Vector2(minf(vp.x * TALL_VIEW_FRAC, 1180.0), minf(vp.y * TALL_VIEW_FRAC, 1500.0))
	return Vector2(minf(PANEL_BOX.x, vp.x * 0.92), minf(maxf(PANEL_BOX.y, vp.y * TALL_VIEW_FRAC), PANEL_HEIGHT_MAX))

func _setup_panel() -> void:
	set_title("Settings")
	set_panel_size(_fitted_panel_size())

func open(player_id: String) -> void:
	var board := _fitted_panel_size()
	set_panel_size(board)
	seat_board(board)
	_refresh_floor_sizes()
	super.open(player_id)

## Re-measure every floored row, tab and footer button on the current glass.
## Panels are built once at boot; when the window changes size the floor
## changes with it, and controls frozen at the old value read oversized.
func _refresh_floor_sizes() -> void:
	var row_h: float = setting_row_height()
	var footer_h: float = maxf(FOOTER_ROW_MIN, UIStyles.tap_floor())
	if _floor_tab_bar != null and is_instance_valid(_floor_tab_bar):
		_floor_tab_bar.custom_minimum_size.y = row_h
	for btn in _floor_tab_buttons:
		if btn is Button and is_instance_valid(btn):
			btn.custom_minimum_size.y = row_h
	if _floor_footer_row != null and is_instance_valid(_floor_footer_row):
		_floor_footer_row.custom_minimum_size.y = footer_h
	for btn in _floor_footer_buttons:
		if btn is Button and is_instance_valid(btn):
			btn.custom_minimum_size.y = footer_h
	for node in find_children("*", "Control", true, false):
		var ctrl := node as Control
		if ctrl == null or not ctrl.has_meta("settings_floor_row"):
			continue
		match str(ctrl.get_meta("settings_floor_row")):
			"row": ctrl.custom_minimum_size.y = row_h
			"option": ctrl.custom_minimum_size.y = row_h
			"keybind": ctrl.custom_minimum_size.y = maxf(KEYBIND_MIN_Y, UIStyles.tap_floor())

## Resize / zoom re-seat: the base repeats the authored size, so this panel
## recomputes the fitted size first (it changes when the aspect flips).
func _apply_reseat() -> void:
	_reseat_queued = false
	if not is_inside_tree() or not _is_open or not _seated:
		return
	_refresh_floor_sizes()
	var board := _fitted_panel_size()
	set_panel_size(board)
	seat_board(board, _seat_cap)

func _ready() -> void:
	super._ready()
	set_title("Settings")
	set_panel_size(_fitted_panel_size())
	if _player_config():
		_load_from_config()
	_apply_current_settings()
	_adopt_into_menu_manager()

## Z-STACK LAW (round-5): this panel is scene-placed in hud_layer
## (CanvasLayer 10) -- BELOW the touch HUD (layer 18 when engaged) and
## every MenuManager widget (layer 20). A full-screen panel under
## mobile buttons is unreadable. Re-parent into MenuManager's layer
## (20) at panel depth (z 500), keeping the node name so every
## get_node("SettingsPanel") consumer keeps working (lookups go
## through HudLayer._resolve_settings_panel()).
##
## DEFERRED one frame and written WITHOUT ternaries: the first cut
## used a nested ternary over /root/MenuManager (a path that does not
## exist -- MenuManager is scene-placed under HudLayer), and in the
## headless probe the block was never even reached because an unguarded
## PlayerConfig read in _apply_current_settings aborted _ready first.
## Explicit ifs + a one-frame wait make the adoption deterministic.
func _adopt_into_menu_manager() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var mm = MenuManagerScript.instance
	if mm == null or not is_instance_valid(mm):
		return
	if get_parent() == mm:
		var board := _fitted_panel_size()
		set_panel_size(board)
		seat_board(board)
		return
	get_parent().remove_child(self)
	mm.add_child(self)
	z_index = 500
	# BACK-STACK LAW: register with the one panel registry so ESC /
	# Android back / web back close settings BEFORE the exit confirm
	# (MenuManager._get_panel("settings")). Unregistered, ESC closed
	# nothing and dropped the "Leave the world?" dialog with the panel
	# still up (the "weird exit button on settings open" report).
	if mm.has_method("register_settings_panel"):
		mm.call("register_settings_panel", self)
	# THE SEAT (round 108): this pane is a bare Control mounted on a
	# CanvasLayer, so its CENTER-anchored board resolved against a 0x0 parent
	# and the keep-in-view shift parked it at the glass's bottom edge -- a
	# 700x550 board in a 1280x720 canvas drew y 104..449 with 0 px below it.
	# `seat_board` is the one seat the market and housing already use, so this
	# pane centres with even margins instead of picking its own.
	var adopted_board := _fitted_panel_size()
	set_panel_size(adopted_board)
	seat_board(adopted_board)

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		var content_vbox := VBoxContainer.new()
		content_vbox.name = "Main"
		content_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_child(content_vbox)
		main = content_vbox

	## Tab bar
	var tab_bar := HBoxContainer.new()
	tab_bar.name = "TabBar"
	tab_bar.custom_minimum_size.y = setting_row_height()
	tab_bar.add_theme_constant_override("separation", UIStyles.space("xs"))
	main.add_child(tab_bar)
	_floor_tab_bar = tab_bar

	# One row per category: the tab label AND the function that fills it. The
	# tab bar, the containers and the population all read this table, so a new
	# category is one row -- it used to be three edits (the list, a container
	# loop and a six-line populate ladder), and a half-done one left a tab that
	# opened onto nothing. The Callables are checked at parse time, so a row
	# cannot name a populate function that does not exist.
	var categories := [
		{"id": Category.GRAPHICS, "name": "Graphics", "populate": _populate_graphics_settings},
		{"id": Category.AUDIO, "name": "Audio", "populate": _populate_audio_settings},
		{"id": Category.CONTROLS, "name": "Controls", "populate": _populate_controls_settings},
		{"id": Category.GAMEPLAY, "name": "Gameplay", "populate": _populate_gameplay_settings},
		{"id": Category.ACCESSIBILITY, "name": "Accessibility", "populate": _populate_accessibility_settings},
		{"id": Category.SOCIAL, "name": "Social", "populate": _populate_social_settings}
	]

	# One tab row: TabButton stops in one ButtonGroup, first category on.
	var row := UIStyles.create_tab_row(categories, _on_category_clicked)
	var tab_index: int = 0
	for child in row.get_children():
		if child is Button:
			child.custom_minimum_size = Vector2(84, setting_row_height())
			var cat_name: String = str(categories[tab_index]["name"]) if tab_index < categories.size() else ""
			if cat_name != "":
				child.tooltip_text = "Show %s settings." % cat_name
				UIStyles.apply_accessibility(child as Control, cat_name,
					"Show the %s settings tab." % cat_name)
			_floor_tab_buttons.append(child)
			tab_index += 1
	tab_bar.add_child(row)

	## Content stack (one container per category). Wrapped in a
	## ScrollFrame: Controls keybinds alone overflow a 550px panel, and
	## low-res devices must scroll with a visible hint (play-day #5b).
	var ScrollFrame = preload("res://ui/components/scroll_frame.gd")
	var scroll_frame: VBoxContainer = ScrollFrame.new()
	scroll_frame.name = "CategoryScroll"
	scroll_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll_frame)
	var gutter := MarginContainer.new()
	gutter.name = "CategoryGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	scroll_frame.set_content(gutter)
	var stack := VBoxContainer.new()
	stack.name = "CategoryStack"
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gutter.add_child(stack)
	_category_stack = stack
	_category_scroll = scroll_frame.get_node_or_null("Scroll") as ScrollContainer

	for cat in categories:
		var container := VBoxContainer.new()
		container.name = "Category_%s" % cat.name
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		container.visible = (cat.id == Category.GRAPHICS)
		container.add_theme_constant_override("separation", UIStyles.space("sm"))
		_category_containers[cat.id] = container
		stack.add_child(container)

	## Populate each category, from the same table the tabs were built from
	for cat in categories:
		var populate: Callable = cat["populate"]
		populate.call(_category_containers[cat["id"]])

	## Button row
	var btn_row := HBoxContainer.new()
	btn_row.custom_minimum_size.y = maxf(FOOTER_ROW_MIN, UIStyles.tap_floor())
	btn_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(btn_row)
	_floor_footer_row = btn_row

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)

	var defaults_btn := Button.new()
	defaults_btn.text = "Defaults"
	defaults_btn.custom_minimum_size = Vector2(100, maxf(FOOTER_ROW_MIN, UIStyles.tap_floor()))
	defaults_btn.pressed.connect(_on_defaults)
	btn_row.add_child(defaults_btn)
	_floor_footer_buttons.append(defaults_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.theme_type_variation = "GhostButton"
	cancel_btn.custom_minimum_size = Vector2(100, maxf(FOOTER_ROW_MIN, UIStyles.tap_floor()))
	cancel_btn.pressed.connect(_on_cancel)
	btn_row.add_child(cancel_btn)
	_floor_footer_buttons.append(cancel_btn)

	var save_btn := Button.new()
	save_btn.text = "Save"
	save_btn.theme_type_variation = "PrimaryButton"
	save_btn.custom_minimum_size = Vector2(100, maxf(FOOTER_ROW_MIN, UIStyles.tap_floor()))
	save_btn.pressed.connect(_on_save)
	btn_row.add_child(save_btn)
	_floor_footer_buttons.append(save_btn)

func _on_category_clicked(cat_id: int) -> void:
	_current_category = cat_id
	for cat_id_key in _category_containers:
		_category_containers[cat_id_key].visible = (cat_id_key == cat_id)
	# Every tab starts at its heading. Without this, switching from a long tab
	# (Controls) to a short one left the shared page scrolled past its content.
	if _category_scroll != null and is_instance_valid(_category_scroll):
		_category_scroll.scroll_vertical = 0
		if _category_stack != null and is_instance_valid(_category_stack):
			_category_stack.queue_sort()

func _create_setting_row(label_text: String, tooltip: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = setting_row_height()
	row.set_meta("settings_floor_row", "row")
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not tooltip.is_empty():
		lbl.tooltip_text = tooltip
	row.add_child(lbl)
	return row

## The row's visible label IS the control's spoken name. The label sits in a
## SIBLING node, so an unnamed CheckButton/Slider/OptionButton announced its
## auto-generated node name ("@CheckButton@800") to a screen reader -- every
## toggle and slider on this panel, the biggest surface in the game.
func _name_setting_control(control: Control, label_text: String, tooltip: String = "") -> void:
	UIStyles.apply_accessibility(control, label_text, tooltip)


## A percent slider stores 0.0..1.0 (AudioService and ChatUI read those units)
## but must READ as a percentage: 0.8 is 80%, not `1%` (which the old direct
## `"%.0f%%" % 0.8` printed). One formatter for build, load and live drag so
## the three can never disagree.
static func format_slider_value(format: String, value: float) -> String:
	if format.contains("%%"):
		return format % (value * 100.0)
	return format % value

func _create_slider_row(setting_key: String, label_text: String, min_val: float, max_val: float, default_val: float, step: float = 0.01, format: String = "%.2f", tooltip: String = "") -> HBoxContainer:
	var row := _create_setting_row(label_text, tooltip)
	var slider := HSlider.new()
	slider.min_value = min_val
	slider.max_value = max_val
	# Hydrate from PlayerConfig so the panel shows the SAVED value, not
	# the hardcoded default (a saved 2.5 sensitivity used to render 1.0).
	var saved: Variant = _player_config().get_account_setting(setting_key, default_val) if _player_config() else default_val
	slider.value = clampf(float(saved), min_val, max_val)
	slider.step = step
	slider.custom_minimum_size.x = 200
	# SIZE_FILL, not the Range default EXPAND_FILL: the label is the expanding
	# column, so the slider keeps the 200 px of the dropdowns and its value
	# column lines up with theirs on the right edge (it used to stretch to a
	# different width and start mid-row).
	slider.size_flags_horizontal = Control.SIZE_FILL
	slider.focus_mode = Control.FOCUS_ALL
	slider.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4))
	slider.value_changed.connect(_on_slider_changed.bind(setting_key))
	_name_setting_control(slider, label_text, tooltip)
	row.add_child(slider)

	var value_label := Label.new()
	value_label.text = format_slider_value(format, slider.value)
	value_label.custom_minimum_size.x = 64
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)

	_setting_controls[setting_key] = {"type": "slider", "control": slider, "label": value_label, "format": format}
	_setting_keys.append(setting_key)
	return row

func _create_toggle_row(setting_key: String, label_text: String, default_val: bool, tooltip: String = "") -> HBoxContainer:
	var row := _create_setting_row(label_text, tooltip)
	var toggle := CheckButton.new()
	toggle.button_pressed = bool(_player_config().get_account_setting(setting_key, default_val)) if _player_config() else default_val
	toggle.toggled.connect(_on_toggle_changed.bind(setting_key))
	_name_setting_control(toggle, label_text, tooltip)
	row.add_child(toggle)
	# A switch's knob position is not a word. Every toggle row ends with the
	# same right-aligned On/Off readout the sliders and dropdowns give their
	# value, so a row reads "Bloom Effects ... On" at a glance.
	var state_label := _make_toggle_value()
	_paint_toggle_value(state_label, toggle.button_pressed)
	row.add_child(state_label)
	_setting_controls[setting_key] = {"type": "toggle", "control": toggle, "value_label": state_label}
	_setting_keys.append(setting_key)
	return row

## The right-hand value column for a toggle row: the same caption size and the
## same right edge every other row's value column shares.
func _make_toggle_value() -> Label:
	var state_label := Label.new()
	state_label.name = "ToggleValue"
	state_label.custom_minimum_size.x = float(UIStyles.space("xl") * 2)
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	return state_label

## One painter for the readout: the on state takes the success ink, the off
## state the muted ink, and the spoken description carries the same word.
func _paint_toggle_value(state_label: Label, on: bool) -> void:
	if state_label == null or not is_instance_valid(state_label):
		return
	state_label.text = "On" if on else "Off"
	state_label.tooltip_text = state_label.text
	state_label.add_theme_color_override("font_color",
		UIStyles.COLORS.success if on else UIStyles.COLORS.text_secondary)

## A dropdown whose option list is the graphics preset record's. An unresolved
## record REFUSES the row by name instead of rendering an empty OptionButton
## (which reads like a broken dropdown, not a missing record).
func _add_preset_dropdown(content: VBoxContainer, list_name: String, setting_key: String, label_text: String, default_idx: int, tooltip: String = "") -> void:
	var labels := _preset_labels(list_name)
	if labels.is_empty():
		content.add_child(_create_preset_refusal_row(label_text, list_name))
		return
	var options: Array = Array(labels)
	content.add_child(_create_dropdown_row(setting_key, label_text, options, default_idx, tooltip))

## A row for a setting this build cannot honour. A named refusal beats a
## control that saves a value nothing reads: the row says why, and registers no
## setting, so `_setting_keys`, the save path and the dead-write gate all skip
## it. (The value, if one was saved before, is left alone for the day the
## feature lands.)
func _create_unavailable_row(label_text: String, reason: String) -> HBoxContainer:
	var row := _create_setting_row(label_text)
	var note := Label.new()
	note.name = "Unavailable"
	note.text = "unavailable: %s" % reason
	note.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	note.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	# Long refusals used to run off the right edge and get cut mid-word. The
	# note takes the free width and wraps; the row grows to fit it.
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.custom_minimum_size.x = 0
	row.add_child(note)
	return row

## A chat-channel row bound to the ONE authored `channel_toggles` dictionary.
## The panel used to author a flat `chat_channel_<name>` key per channel -- a
## second source for a concept AccountSettingsData already declares (with its
## own validator) and one that nothing read.
func _create_channel_toggle_row(channel: String, label_text: String, default_val: bool) -> HBoxContainer:
	var row := _create_setting_row(label_text)
	var toggle := CheckButton.new()
	toggle.button_pressed = bool(_channel_toggles().get(channel, default_val))
	toggle.toggled.connect(_on_channel_toggle_changed.bind(channel))
	_name_setting_control(toggle, label_text)
	row.add_child(toggle)
	var state_label := _make_toggle_value()
	_paint_toggle_value(state_label, toggle.button_pressed)
	row.add_child(state_label)
	_channel_controls[channel] = toggle
	_channel_value_labels[channel] = state_label
	return row

func _channel_toggles() -> Dictionary:
	if _player_config() == null:
		return {}
	var value: Variant = _player_config().get_account_setting("channel_toggles", {})
	return value if value is Dictionary else {}

## One dictionary, one write: the toggle is a channel INSIDE the record, so it
## is re-read as a whole rather than stored as its own setting.
func _on_channel_toggle_changed(value: bool, channel: String) -> void:
	_paint_toggle_value(_channel_value_labels.get(channel), value)
	if _player_config() == null:
		return
	var toggles := _channel_toggles()
	toggles[channel] = value
	_player_config().set_account_setting("channel_toggles", toggles, false)

## Defaults / cancel re-read: the channel rows are not in `_setting_keys`, so
## the standard pass cannot refresh them.
func _load_channel_toggles() -> void:
	var toggles := _channel_toggles()
	for channel in _channel_controls:
		var toggle = _channel_controls[channel]
		if toggle is CheckButton:
			var on: bool = bool(toggles.get(channel, true))
			(toggle as CheckButton).button_pressed = on
			_paint_toggle_value(_channel_value_labels.get(channel), on)

func _create_preset_refusal_row(label_text: String, list_name: String) -> HBoxContainer:
	var row := _create_setting_row(label_text)
	var note := Label.new()
	note.name = "PresetRefusal"
	note.text = "unavailable: the graphics preset record has no '%s' list" % list_name
	note.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	note.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.custom_minimum_size.x = 0
	row.add_child(note)
	return row

func _create_dropdown_row(setting_key: String, label_text: String, options: Array, default_idx: int, tooltip: String = "") -> HBoxContainer:
	var row := _create_setting_row(label_text, tooltip)
	var dropdown := OptionButton.new()
	for opt in options:
		dropdown.add_item(opt)
	# Hydrate from PlayerConfig so the panel shows the SAVED choice, not
	# the hardcoded default (sliders/toggles already did this; dropdowns
	# always rendered default_idx until reopened via _load_from_config,
	# and never hydrate if that key has no saved value).
	var saved: Variant = _player_config().get_account_setting(setting_key, default_idx) if _player_config() else default_idx
	var sel := int(saved) if saved != null else default_idx
	dropdown.selected = clampi(sel, 0, maxi(options.size() - 1, 0))
	dropdown.custom_minimum_size = Vector2(200, setting_row_height())
	dropdown.set_meta("settings_floor_row", "option")
	dropdown.item_selected.connect(_on_dropdown_changed.bind(setting_key))
	_name_setting_control(dropdown, label_text, tooltip)
	row.add_child(dropdown)
	_setting_controls[setting_key] = {"type": "dropdown", "control": dropdown, "options": options}
	_setting_keys.append(setting_key)
	return row

func _create_keybind_row(setting_key: String, label_text: String, default_key: int, action_name: String, tooltip: String = "") -> HBoxContainer:
	var row := _create_setting_row(label_text, tooltip)
	var btn := Button.new()
	btn.name = "Keybind_%s" % setting_key
	btn.text = _keycode_to_string(default_key)
	btn.custom_minimum_size = Vector2(120, maxf(KEYBIND_MIN_Y, UIStyles.tap_floor()))
	btn.set_meta("settings_floor_row", "keybind")
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_ALL
	_name_keybind(btn, action_name, _keycode_to_string(default_key))
	btn.tooltip_text = tooltip if tooltip != "" else "Rebind %s" % action_name
	btn.pressed.connect(_start_keybind_remap.bind(setting_key, action_name, btn))
	row.add_child(btn)

	var conflict_label := Label.new()
	conflict_label.text = ""
	# "Page Down is already open friends" is a whole sentence: a fixed 100 px
	# clip cut it mid-word, so the refusal wraps in its own right-hand column.
	conflict_label.custom_minimum_size.x = 190
	conflict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	conflict_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	conflict_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	conflict_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	conflict_label.visible = false
	row.add_child(conflict_label)

	_keybind_actions[setting_key] = {
		"action_name": action_name,
		"button": btn,
		"conflict_label": conflict_label,
		"default_key": default_key,
		"current_key": default_key
	}
	_setting_controls[setting_key] = {"type": "keybind", "control": btn, "conflict_label": conflict_label}
	_setting_keys.append(setting_key)
	return row

func _keycode_to_string(keycode: int) -> String:
	match keycode:
		KEY_ESCAPE: return "Escape"
		KEY_TAB: return "Tab"
		KEY_SPACE: return "Space"
		KEY_ENTER: return "Enter"
		KEY_SHIFT: return "Shift"
		KEY_CTRL: return "Ctrl"
		KEY_ALT: return "Alt"
		KEY_BACKSPACE: return "Backspace"
		KEY_DELETE: return "Delete"
		KEY_INSERT: return "Insert"
		KEY_HOME: return "Home"
		KEY_END: return "End"
		KEY_PAGEUP: return "Page Up"
		KEY_PAGEDOWN: return "Page Down"
		KEY_UP: return "Up"
		KEY_DOWN: return "Down"
		KEY_LEFT: return "Left"
		KEY_RIGHT: return "Right"
		KEY_F1: return "F1"
		KEY_F2: return "F2"
		KEY_F3: return "F3"
		KEY_F4: return "F4"
		KEY_F5: return "F5"
		KEY_F6: return "F6"
		KEY_F7: return "F7"
		KEY_F8: return "F8"
		KEY_F9: return "F9"
		KEY_F10: return "F10"
		KEY_F11: return "F11"
		KEY_F12: return "F12"
		KEY_0: return "0"
		KEY_1: return "1"
		KEY_2: return "2"
		KEY_3: return "3"
		KEY_4: return "4"
		KEY_5: return "5"
		KEY_6: return "6"
		KEY_7: return "7"
		KEY_8: return "8"
		KEY_9: return "9"
		KEY_A: return "A"
		KEY_B: return "B"
		KEY_C: return "C"
		KEY_D: return "D"
		KEY_E: return "E"
		KEY_F: return "F"
		KEY_G: return "G"
		KEY_H: return "H"
		KEY_I: return "I"
		KEY_J: return "J"
		KEY_K: return "K"
		KEY_L: return "L"
		KEY_M: return "M"
		KEY_N: return "N"
		KEY_O: return "O"
		KEY_P: return "P"
		KEY_Q: return "Q"
		KEY_R: return "R"
		KEY_S: return "S"
		KEY_T: return "T"
		KEY_U: return "U"
		KEY_V: return "V"
		KEY_W: return "W"
		KEY_X: return "X"
		KEY_Y: return "Y"
		KEY_Z: return "Z"
		KEY_MINUS: return "-"
		KEY_EQUAL: return "="
		KEY_BRACKETLEFT: return "["
		KEY_BRACKETRIGHT: return "]"
		KEY_BACKSLASH: return "\\"
		KEY_SEMICOLON: return ";"
		KEY_APOSTROPHE: return "'"
		KEY_COMMA: return ","
		KEY_PERIOD: return "."
		KEY_SLASH: return "/"
		KEY_QUOTELEFT: return "`"
		KEY_CAPSLOCK: return "CapsLock"
		KEY_SCROLLLOCK: return "ScrollLock"
		KEY_NUMLOCK: return "NumLock"
		KEY_PRINT: return "Print"
		KEY_PAUSE: return "Pause"
		KEY_KP_0: return "Numpad 0"
		KEY_KP_1: return "Numpad 1"
		KEY_KP_2: return "Numpad 2"
		KEY_KP_3: return "Numpad 3"
		KEY_KP_4: return "Numpad 4"
		KEY_KP_5: return "Numpad 5"
		KEY_KP_6: return "Numpad 6"
		KEY_KP_7: return "Numpad 7"
		KEY_KP_8: return "Numpad 8"
		KEY_KP_9: return "Numpad 9"
		KEY_KP_PERIOD: return "Numpad ."
		KEY_KP_DIVIDE: return "Numpad /"
		KEY_KP_MULTIPLY: return "Numpad *"
		KEY_KP_SUBTRACT: return "Numpad -"
		KEY_KP_ADD: return "Numpad +"
		KEY_KP_ENTER: return "Numpad Enter"
		_: return "Key(%d)" % keycode

## A keybind button's spoken name carries the ACTION and the current key: a
## reader that hears only "Shift" cannot tell which of a dozen rows it is on,
## and the label alone never says what pressing it does.
func _name_keybind(button: Button, action_name: String, key_text: String) -> void:
	UIStyles.apply_accessibility(button, "%s: %s" % [action_name, key_text],
			"Press to rebind %s" % action_name)

func _announce_keybind(text: String) -> void:
	var a11y := get_node_or_null("/root/A11yService")
	if a11y != null and a11y.has_method("announce"):
		a11y.announce(text, UIStyles.LIVE_POLITE, "keybind")

func _start_keybind_remap(setting_key: String, action_name: String, button: Button) -> void:
	if _remapping_action != "":
		return

	_remapping_action = setting_key
	_remap_button = button
	# A refusal from an earlier attempt is stale the moment a new one starts.
	_clear_conflict_labels()
	button.text = "Press key..."
	_name_keybind(button, action_name, "waiting for a key")
	button.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	button.grab_focus()
	_announce_keybind("Rebinding %s. Press a key, or Escape to cancel." % action_name)

func _input(event: InputEvent) -> void:
	if _remapping_action != "" and event is InputEventKey and event.pressed and not event.echo:
		var new_key: int = (event as InputEventKey).keycode
		if new_key == KEY_ESCAPE:
			_cancel_keybind_remap()
			return

		_apply_keybind_remap(new_key)

## The action that already owns `new_key`, or "" when the key is free. The LAW
## answers (KeybindLaw.owner_of_key), not this panel: the panel used to compare
## only its own rows, so a rebind onto a body action (dodge on W) or onto a HUD
## stop was saved with a warning beside it and then did nothing in play.
func _conflict_owner(new_key: int) -> String:
	var saved: Dictionary = {}
	for key in _keybind_actions:
		saved[String(key)] = int(_keybind_actions[key].current_key)
	return KeybindLaw.owner_of_key(new_key, _remapping_action, saved)

func _apply_keybind_remap(new_key: int) -> void:
	var owner_action := _conflict_owner(new_key)
	if owner_action != "":
		_refuse_keybind(new_key, owner_action)
		return
	var data: Dictionary = _keybind_actions[_remapping_action]
	var key_text := _keycode_to_string(new_key)
	data.current_key = new_key
	data.button.text = key_text
	data.button.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	data.button.button_pressed = false
	_name_keybind(data.button, data.action_name, key_text)

	if _player_config():
		_player_config().set_account_setting(_remapping_action, new_key, false)

	_announce_keybind("%s is now %s." % [data.action_name, key_text])

	_remapping_action = ""
	_remap_button = null

## A key that already means something is REFUSED, not saved. The row keeps its
## old key, the label says which action owns the key, and the refusal is spoken
## -- a blind player must hear why the key did not change.
func _refuse_keybind(new_key: int, owner_action: String) -> void:
	var data: Dictionary = _keybind_actions[_remapping_action]
	var key_text := _keycode_to_string(new_key)
	var old_text := _keycode_to_string(int(data.current_key))
	data.button.text = old_text
	data.button.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	data.button.button_pressed = false
	_name_keybind(data.button, String(data.action_name), old_text)
	# The owner is named by its action id with the underscores opened up
	# ("open_friends" -> "open friends"): the law owns the ids, and a second
	# table of friendly names here would be a second source.
	var owner_text: String = owner_action.replace("_", " ")
	var label: Label = data.conflict_label
	label.text = "%s is already %s" % [key_text, owner_text]
	label.visible = true
	_announce_keybind("%s is already %s. %s stays %s." % [
		key_text, owner_text, String(data.action_name), old_text])
	_remapping_action = ""
	_remap_button = null

func _clear_conflict_labels() -> void:
	for key in _keybind_actions:
		var label: Label = _keybind_actions[key].conflict_label
		label.text = ""
		label.visible = false

func _cancel_keybind_remap() -> void:
	if _remapping_action == "":
		return
	var data: Dictionary = _keybind_actions[_remapping_action]
	var key_text := _keycode_to_string(data.current_key)
	data.button.text = key_text
	data.button.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	data.button.button_pressed = false
	_name_keybind(data.button, data.action_name, key_text)
	_announce_keybind("Rebinding cancelled. %s is still %s." % [data.action_name, key_text])
	_remapping_action = ""
	_remap_button = null

func _load_from_config() -> void:
	for key in _setting_keys:
		var info: Dictionary = _setting_controls.get(key, {})
		var ctrl = info.get("control")
		if not ctrl:
			continue
		var val = _player_config().get_account_setting(key)
		if val == null:
			continue
		match info.get("type"):
			"slider":
				if ctrl is HSlider:
					ctrl.value = val
					var fmt: String = info.get("format", "%.2f")
					var lbl: Variant = info.get("label")
					if lbl is Label:
						lbl.text = format_slider_value(fmt, float(val))
			"toggle":
				if ctrl is CheckButton:
					ctrl.button_pressed = val
					_paint_toggle_value(info.get("value_label"), bool(val))
			"dropdown":
				if ctrl is OptionButton:
					# Saved values can be an int index (the panel always stores
					# indices) or a legacy string ("language" defaults to
					# "en"). Coerce strings via the stored options list; out-of
					# -range or missing values fall back to the current build
					# hydration instead of crashing the whole _ready chain.
					if val is int:
						ctrl.selected = clampi(int(val), 0, ctrl.item_count - 1 if ctrl.item_count > 0 else 0)
					elif val is String:
						var opts: Array = info.get("options", [])
						var idx := opts.find(val)
						ctrl.selected = idx if idx >= 0 else ctrl.selected
						# Persist the coerced index so the next load is clean.
						if idx >= 0 and _player_config():
							_player_config().set_account_setting(key, idx, true)
			"keybind":
				if ctrl is Button:
					var kb_data: Dictionary = _keybind_actions.get(key, {})
					kb_data.current_key = val
					ctrl.text = _keycode_to_string(val)
					_name_keybind(ctrl, String(kb_data.get("action_name", "")), ctrl.text)

func _apply_current_settings() -> void:
	# `ui_scale` is NOT applied here any more: GraphicsService owns the one
	# engine write (the root window's content_scale_factor) and applies it at
	# boot and on setting_changed. Two appliers for one concept is how a panel
	# and a service disagree about the same setting.
	_apply_text_scale()
	_apply_reduce_motion()
	_apply_high_contrast()
	if _player_config():
		apply_nameplates(get_tree(), bool(_player_config().get_account_setting("player_nameplates", true)))

## Make the nameplate toggle take effect on the plates that already exist.
##
## Measured defect (round 76): `FloatingName.ensure()` read the account setting
## only when it STAMPED a plate, and nothing listened to `setting_changed`, so a
## plate drawn before the toggle stayed visible after "Show Name Plates" went
## off -- the write reached the record and no reader acted on it until each
## host restamped. One pass over the live plates closes it; `FloatingName` still
## owns what a plate IS (its text, tint, size and lift), so this is an APPLY, not
## a second law. Static and tree-passed so a gate can measure it with no panel.
static func apply_nameplates(tree: SceneTree, enabled: bool) -> int:
	if tree == null or tree.root == null:
		return 0
	var touched := 0
	for node in tree.root.find_children("NameLabel", "Label3D", true, false):
		var label := node as Label3D
		if label == null:
			continue
		label.visible = enabled
		touched += 1
	return touched

func _on_slider_changed(value: float, key: String) -> void:
	var info: Dictionary = _setting_controls.get(key, {})
	var fmt: String = info.get("format", "%.2f")
	# Whole-number rows (%d: Max FPS, Field of View, Chat Font Size) write an
	# INT: the account record types them TYPE_INT and a slider only speaks
	# floats, so the saved value used to change type on first drag.
	var stored: Variant = float(value)
	if fmt == "%d":
		stored = int(round(value))
	if _player_config():
		_player_config().set_account_setting(key, stored, false)
	var lbl = info.get("label")
	if lbl is Label:
		lbl.text = format_slider_value(fmt, value)

	if key == "ui_text_scale":
		_apply_text_scale()
	# `ui_scale` needs no branch: GraphicsService listens to setting_changed.

func _on_toggle_changed(value: bool, key: String) -> void:
	var info: Dictionary = _setting_controls.get(key, {})
	_paint_toggle_value(info.get("value_label"), value)
	if _player_config():
		_player_config().set_account_setting(key, value, false)

	if key == "reduce_motion":
		_apply_reduce_motion()
	elif key == "high_contrast":
		_apply_high_contrast()
	elif key == "screen_shake":
		_apply_screen_shake()
	elif key == "touch_controls":
		# Live-apply: show/hide the touch HUD immediately.
		if _input_manager():
			_input_manager().set_touch_ui_visible(value)
	elif key == "player_nameplates":
		apply_nameplates(get_tree(), value)

func _on_dropdown_changed(index: int, key: String) -> void:
	if _player_config():
		_player_config().set_account_setting(key, index, false)
	# No per-key branch: every dropdown's reader listens to setting_changed, the
	# colour-blind filter included (A11yService owns that filter now).

## The interface scale's engine write lives in GraphicsService (autoload): the
## root window's content_scale_factor, applied at boot and on every settings
## change. This panel used to be the ONLY writer, so a saved scale was lost on
## restart until the player reopened Settings -- and the panel was a second
## source for a value the service now owns.
func _apply_text_scale() -> void:
	if _player_config() == null:
		return
	var scale: float = _player_config().get_account_setting("ui_text_scale", 1.0)
	if scale < 0.8:
		scale = 0.8
	elif scale > 1.5:
		scale = 1.5

	# Broadcast text scale change to all UI components
	# Components that listen for this will update themselves
	if _event_hub():
		_event_hub().emit_signal("accessibility_text_scale_changed", scale)

func _apply_reduce_motion() -> void:
	if _player_config() == null:
		return
	var enabled: bool = _player_config().get_account_setting("reduce_motion", false)
	if enabled:
		_glog().info("Reduce motion: Enabled (disabling UI animations)")
	else:
		_glog().info("Reduce motion: Disabled")

	# Broadcast reduce motion change to all UI components
	if _event_hub():
		_event_hub().emit_signal("accessibility_reduce_motion_changed", enabled)

func _apply_high_contrast() -> void:
	if _player_config() == null:
		return
	var enabled: bool = _player_config().get_account_setting("high_contrast", false)
	if enabled:
		_glog().info("High contrast: Enabled")
	else:
		_glog().info("High contrast: Disabled")

	# Broadcast high contrast change to all UI components
	if _event_hub():
		_event_hub().emit_signal("accessibility_high_contrast_changed", enabled)

func _apply_screen_shake() -> void:
	if _player_config() == null:
		return
	var enabled: bool = _player_config().get_account_setting("screen_shake", true)
	_glog().info("Screen shake: %s" % ("Enabled" if enabled else "Disabled"))

## The ONE page body for a category. CategoryScroll is the only scroll frame;
## adding a second DragScroll inside each category nested two scrollers, hid the
## page's overflow arrows, and made the wheel fight whichever box caught it.
func _make_category_content(parent: VBoxContainer) -> VBoxContainer:
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", UIStyles.space("sm"))
	parent.add_child(content)
	return content

## One section heading for every tab: the same gold at the label rung the
## Market and Blacksmith section headings use. The Controls tab used to paint
## "Touch Controls" and "Keybinds" in `info` blue, so one pane carried two
## heading colours. It sat at the body rung, so a section title read as one
## more row label.
func _add_section_heading(content: VBoxContainer, text: String) -> void:
	var section := Label.new()
	section.text = text
	section.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	section.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	content.add_child(section)

## A sub-heading inside a long tab (Movement, Combat, UI & Menus).
func _add_sub_heading(content: VBoxContainer, text: String) -> void:
	var section := Label.new()
	section.text = text
	section.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	section.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	content.add_child(section)

func _populate_graphics_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Display")

	# Every option list below is the ONE graphics preset record's, not a private
	# literal: the index a dropdown saves is only meaningful to the service that
	# reads the same record.
	_add_preset_dropdown(content, "resolutions", "resolution", "Resolution:", 0)
	_add_preset_dropdown(content, "quality_tiers", "graphics_quality", "Quality:", 2)
	_add_preset_dropdown(content, "window_modes", "window_mode", "Window Mode:", 0)
	content.add_child(_create_toggle_row("vsync_enabled", "VSync", true))
	content.add_child(_create_slider_row("max_fps", "Max FPS:", 30, 240, 60, 30, "%d"))
	content.add_child(_create_toggle_row("show_fps_counter", "Show FPS Counter", false))

	_add_section_heading(content, "Effects")

	content.add_child(_create_toggle_row("bloom_effects", "Bloom Effects", true))
	content.add_child(_create_toggle_row("particle_effects", "Particle Effects", true))
	content.add_child(_create_toggle_row("ambient_occlusion", "Ambient Occlusion", true))
	_add_preset_dropdown(content, "shadow_tiers", "shadow_quality", "Shadow Quality:", 2)
	_add_preset_dropdown(content, "aa_modes", "antialiasing", "Anti-aliasing:", 1)

	_add_section_heading(content, "UI")

	# TWO different concepts, and they must not share a name: `ui_scale` scales
	# the WHOLE interface (layout and text together, the root window's
	# content_scale_factor); `ui_text_scale` on the Accessibility tab multiplies
	# text inside that layout. Both were labelled "UI Text Scale" -- a player
	# could not tell which slider did what.
	# Play-day pass 2: the old 0.75 floor read as "broken tiny text" and
	# the top only helped some labels; 0.9..1.4 is the sane band.
	content.add_child(_create_slider_row("ui_scale", "Interface Scale:", 0.9, 1.4, 1.0, 0.05, "%.2fx", "Scales the whole interface - layout and text - and applies immediately"))
	content.add_child(_create_toggle_row("show_damage_numbers", "Show Damage Numbers", true))
	content.add_child(_create_toggle_row("player_nameplates", "Show Name Plates", true))
	content.add_child(_create_toggle_row("show_health_bars", "Show Health Bars", true))

func _populate_audio_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Volume")

	content.add_child(_create_slider_row("master_volume", "Master Volume:", 0.0, 1.0, 0.8, 0.05, "%.0f%%", "Overall volume"))
	content.add_child(_create_slider_row("music_volume", "Music Volume:", 0.0, 1.0, 0.7, 0.05, "%.0f%%"))
	content.add_child(_create_slider_row("sfx_volume", "SFX Volume:", 0.0, 1.0, 0.8, 0.05, "%.0f%%"))
	# Named refusals: this tree has no voice path at all (AudioService says so
	# itself), so these rows used to save a value no reader could honour.
	content.add_child(_create_unavailable_row("Voice Volume:", "no voice path in this build"))
	content.add_child(_create_slider_row("ambient_volume", "Ambient Volume:", 0.0, 1.0, 0.7, 0.05, "%.0f%%"))

	_add_section_heading(content, "Options")

	content.add_child(_create_toggle_row("enable_music", "Enable Music", true))
	content.add_child(_create_toggle_row("ui_sounds", "UI Sounds", true))
	content.add_child(_create_toggle_row("mute_on_focus_loss", "Mute on Focus Loss", false))
	content.add_child(_create_unavailable_row("Enable Voice Chat", "no voice path in this build"))

func _populate_controls_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Mouse & Camera")

	content.add_child(_create_slider_row("mouse_sensitivity", "Mouse Sensitivity:", 0.1, 3.0, 1.0, 0.1, "%.1f"))
	content.add_child(_create_toggle_row("invert_y_axis", "Invert Y Axis", false))
	content.add_child(_create_toggle_row("invert_x_axis", "Invert X Axis", false))
	content.add_child(_create_dropdown_row("camera_mode", "Camera Mode:", ["Follow", "Action", "Fixed"], 0))
	content.add_child(_create_slider_row("camera_distance", "Camera Distance:", 5.0, 30.0, 10.0, 1.0, "%.1f"))

	_add_section_heading(content, "Touch Controls")

	content.add_child(_create_toggle_row("touch_controls", "On-screen Controls (touch HUD)", _input_manager().is_mobile() if _input_manager() else false))

	var touch_hint := Label.new()
	touch_hint.text = "COD-style stick (left half), camera look (right half), action cluster with editable layout. Hold the attack button to auto-repeat; hold full stick to auto-sprint."
	touch_hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	touch_hint.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	touch_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	touch_hint.custom_minimum_size = Vector2(0, 30)
	content.add_child(touch_hint)

	_add_section_heading(content, "Keybinds")

	var keybind_info := Label.new()
	keybind_info.text = "Click a button and press a new key. A key another action already uses is refused."
	keybind_info.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	keybind_info.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	keybind_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	content.add_child(keybind_info)

	## Movement
	_add_sub_heading(content, "Movement")

	content.add_child(_create_keybind_row("key_move_forward", "Move Forward", KEY_W, "move_forward"))
	content.add_child(_create_keybind_row("key_move_backward", "Move Backward", KEY_S, "move_backward"))
	content.add_child(_create_keybind_row("key_move_left", "Move Left", KEY_A, "move_left"))
	content.add_child(_create_keybind_row("key_move_right", "Move Right", KEY_D, "move_right"))
	content.add_child(_create_keybind_row("key_jump", "Jump", KEY_SPACE, "jump"))
	content.add_child(_create_keybind_row("key_dodge", "Dodge/Roll", KEY_Q, "dodge"))

	## Combat
	_add_sub_heading(content, "Combat")

	# The default comes from the LAW, not a literal: this row passed -1 ("mouse
	# bound") and printed no key while a keyboard player had no way to swing.
	# Z is the law's attack key now, so the row reads it like every other row.
	content.add_child(_create_keybind_row("key_attack", "Basic Attack",
		KeybindLaw.default_for("key_attack"), "attack"))
	content.add_child(_create_keybind_row("key_interact", "Interact", KEY_E, "interact"))
	content.add_child(_create_keybind_row("key_ability_1", "Ability 1", KEY_1, "ability_1"))
	content.add_child(_create_keybind_row("key_ability_2", "Ability 2", KEY_2, "ability_2"))
	content.add_child(_create_keybind_row("key_ability_3", "Ability 3", KEY_3, "ability_3"))
	content.add_child(_create_keybind_row("key_ability_4", "Ability 4", KEY_4, "ability_4"))
	content.add_child(_create_keybind_row("key_ability_5", "Ability 5", KEY_5, "ability_5"))
	content.add_child(_create_keybind_row("key_ability_6", "Ability 6", KEY_6, "ability_6"))
	content.add_child(_create_keybind_row("key_ultimate", "Ultimate", KEY_R, "ultimate"))

	## UI
	_add_sub_heading(content, "UI & Menus")

	content.add_child(_create_keybind_row("key_inventory", "Inventory", KEY_I, "inventory"))
	content.add_child(_create_keybind_row("key_character", "Character", KEY_C, "character"))
	content.add_child(_create_keybind_row("key_skills", "Skills", KEY_K, "skills"))
	content.add_child(_create_keybind_row("key_quest_log", "Quest Log", KEY_J, "quest_log"))
	content.add_child(_create_keybind_row("key_map", "Map", KEY_M, "map"))
	content.add_child(_create_keybind_row("key_social", "Social", KEY_F, "open_friends"))
	content.add_child(_create_keybind_row("key_settings", "Settings", KEY_O, "open_settings"))

func _populate_gameplay_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Gameplay")

	# Refused, not silently inert: auto-collect has to respect the need/greed
	# roll (a loot-table `auto_loot` field is a different concept and was the
	# only thing matching this name), and no roll path exists to hook into yet.
	content.add_child(_create_unavailable_row("Auto-loot Items", "auto-collect needs the need/greed roll path first"))
	content.add_child(_create_toggle_row("auto_attack", "Auto-target on Attack", true))
	content.add_child(_create_toggle_row("show_minimap", "Show Minimap", true))
	# Toggles, matching the shape and the one reader: PartyService / GuildService
	# accept a named invite through their manual accept path. The old 4-option
	# dropdown wrote an INDEX into a TYPE_BOOL row (a validator refusal), and the
	# two rows were also spelled `auto_accept_party` / `auto_accept_guild`, keys
	# the shape never had.
	content.add_child(_create_toggle_row("auto_accept_party_invites", "Auto-accept Party Invites", false))
	content.add_child(_create_toggle_row("auto_accept_guild_invites", "Auto-accept Guild Invites", false))
	content.add_child(_create_toggle_row("block_trade_requests", "Block Trade Requests", false))
	content.add_child(_create_unavailable_row("Add Friend on Whisper", "no friendship path is wired to a whisper yet"))

	_add_section_heading(content, "Camera")

	content.add_child(_create_slider_row("camera_rotation_speed", "Camera Rotation Speed:", 0.5, 3.0, 1.0, 0.1, "%.1f"))
	content.add_child(_create_toggle_row("camera_smoothing", "Camera Smoothing", true))
	content.add_child(_create_slider_row("camera_fov", "Field of View:", 60, 110, 90, 5, "%d"))

	_add_section_heading(content, "Chat")

	content.add_child(_create_slider_row("chat_font_size", "Chat Font Size:", 10, 24, 14, 1, "%d"))
	content.add_child(_create_slider_row("chat_opacity", "Chat Opacity:", 0.3, 1.0, 0.9, 0.1, "%.0f%%"))
	content.add_child(_create_dropdown_row("chat_timestamps", "Chat Timestamps:", ["Off", "12h", "24h"], 2))
	content.add_child(_create_toggle_row("chat_sounds", "Chat Sounds", true))
	content.add_child(_create_toggle_row("profanity_filter", "Profanity Filter", true))

func _populate_accessibility_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Visual")

	content.add_child(_create_toggle_row("colorblind_mode", "Colorblind Mode", false, "Applies color correction shader"))
	content.add_child(_create_dropdown_row("colorblind_type", "Colorblind Type:", ["Deuteranopia (Green-blind)", "Protanopia (Red-blind)", "Tritanopia (Blue-blind)"], 0))
	content.add_child(_create_toggle_row("high_contrast", "High Contrast Mode", false, "Increases contrast for readability (WCAG 4.5:1 compliant)"))
	content.add_child(_create_slider_row("ui_text_scale", "UI Text Scale:", 0.8, 1.5, 1.0, 0.05, "%.2fx", "Scales all UI text (0.8x - 1.5x)"))

	_add_section_heading(content, "Motion & Effects")

	content.add_child(_create_toggle_row("reduce_motion", "Reduce Motion", false, "Disables UI transitions, animations, and particle effects"))
	content.add_child(_create_toggle_row("screen_shake", "Screen Shake", true, "Enable camera shake effects"))
	content.add_child(_create_toggle_row("flash_effects", "Flash Effects", true, "Enable screen flash on crit/damage"))
	content.add_child(_create_toggle_row("damage_number_scale", "Scale Damage Numbers", true))

	_add_section_heading(content, "Audio & Text")

	content.add_child(_create_unavailable_row("Subtitles", "this build has no subtitle track"))
	content.add_child(_create_toggle_row("screen_reader", "Screen Reader Support", true))
	content.add_child(_create_unavailable_row("Language:", "this build ships one language (en)"))

func _populate_social_settings(parent: VBoxContainer) -> void:
	var content := _make_category_content(parent)

	_add_section_heading(content, "Privacy")

	content.add_child(_create_toggle_row("show_online_status", "Show Online Status", true))
	content.add_child(_create_toggle_row("allow_friend_requests", "Allow Friend Requests", true))
	content.add_child(_create_toggle_row("allow_guild_invites", "Allow Guild Invites", true))
	content.add_child(_create_toggle_row("receive_whispers", "Receive Whispers", true))
	content.add_child(_create_toggle_row("receive_party_invites", "Receive Party Invites", true))
	content.add_child(_create_toggle_row("show_location_to_friends", "Show Location to Friends", true))
	content.add_child(_create_unavailable_row("Profile Visibility:", "no profile read path exists in this build"))

	_add_section_heading(content, "Chat Channels")

	var channels := ["global", "zone", "party", "guild", "whisper", "trade", "system"]
	for ch in channels:
		content.add_child(_create_channel_toggle_row(ch, "Show %s Channel" % ch.capitalize(), true))

	_add_section_heading(content, "Notifications")

	content.add_child(_create_toggle_row("notify_friend_online", "Friend Online Alerts", true))
	content.add_child(_create_toggle_row("notify_guild_online", "Guild Member Online Alerts", true))
	content.add_child(_create_toggle_row("notify_party_invite", "Party Invite Alerts", true))
	content.add_child(_create_toggle_row("notify_trade_request", "Trade Request Alerts", true))
	content.add_child(_create_toggle_row("notify_quest_complete", "Quest Complete Alerts", true))
	content.add_child(_create_toggle_row("notify_achievement", "Achievement Alerts", true))

func _on_save() -> void:
	if _player_config():
		_player_config().save_account_settings()
		if _glog() != null:
			_glog().info("SettingsPanel: Settings saved to PlayerConfig")
	show_notification("Settings saved")
	close()

func _on_cancel() -> void:
	_load_from_config()
	# The channel rows are not in _setting_keys, so the standard reload never
	# touched them: Cancel used to leave a channel toggle flipped on screen and
	# in the live session setting.
	_load_channel_toggles()
	_apply_current_settings()
	close()

func _on_defaults() -> void:
	if _player_config():
		_player_config().reset_account_settings()
	_load_from_config()
	_load_channel_toggles()
	_apply_current_settings()
	show_notification("Settings reset to defaults")
