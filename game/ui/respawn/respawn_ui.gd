## RespawnUI - Death screen with respawn options
## Shows available respawn locations and allows player to choose.
##
## Round 9 polish: the board seats itself inside the canvas (420x520 on
## 1280x720, clamped to the 92% box on 800x450), wears the palette plate and
## the shared title/caption variations, puts the options in ONE DragScroll
## body so a long list never pushes the
## verbs off the board, and marks the keyboard choice with the gold button
## family beside the "> " marker (ink stays the variation's own).
extends Control
class_name RespawnUI

const UIStyles = preload("res://ui/components/ui_styles.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

const PANEL_W: float = 420.0
const PANEL_H: float = 520.0
const VIEW_CAP: float = 0.92
const SUBTITLE_TEXT: String = "Your story is not over. Choose how to return."
const INSTRUCTIONS_TEXT: String = "Up / Down: choose   Enter: confirm   Esc: Respawn now"

signal respawn_selected(mode: String, location_data: Dictionary)
signal respawn_skipped()

@export var auto_show_delay: float = 0.0  # Delay before showing UI
@export var auto_respawn_timeout: float = 0.0  # 0 = no auto-respawn

var _options: Array[Dictionary] = []
var _selected_index: int = 0
var _timer: float = 0.0
var _is_visible: bool = false
## A delayed show must not land after its reason is gone (a healer's revive,
## a quick return, a second death). Each request takes a token; the awaited
## show returns early when the token moved.
var _show_token: int = 0

var _subtitle_label: Label
var _instructions_label: Label
var _options_scroll: ScrollContainer

@onready var _panel: PanelContainer = $PanelContainer
@onready var _title_label: Label = $PanelContainer/VBox/Title
@onready var _options_container: VBoxContainer = $PanelContainer/VBox/Options
@onready var _timer_label: Label = $PanelContainer/VBox/Timer
@onready var _skip_button: Button = $PanelContainer/VBox/SkipButton

func _ready() -> void:
	visible = false
	_is_visible = false
	set_process(false)
	# The death screen is modal: the whole canvas takes the pointer, so a
	# click behind the board never reaches the world.
	mouse_filter = Control.MOUSE_FILTER_STOP
	UIStyles.ensure_theme(self)
	_dress_board()
	if _skip_button and not _skip_button.pressed.is_connected(_on_skip_pressed):
		_skip_button.pressed.connect(_on_skip_pressed)
	# A11y: the action says what it does. The old words promised a wait
	# ("Skip timer and wait it out") while the button returns you now.
	if _skip_button:
		UIStyles.apply_accessibility(_skip_button, "Respawn now",
			"Returns you to the world through the zone's default respawn")
	# Connect signals
	respawn_skipped.connect(_on_respawn_skipped)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_fit_board):
		vp.size_changed.connect(_fit_board)
	_fit_board.call_deferred()

## One-time dress of the scene's nodes. Node NAMES stay what the scene
## authored (Title, Options, Timer, SkipButton, Instructions); only Options
## moves inside its own DragScroll body.
func _dress_board() -> void:
	# No hand-built veil here: the one-veil gate (test_interaction_modal) allows
	# the shared scrim door only in ui_styles.gd, ui_panel.gd and interaction_modal.gd.
	if _panel != null:
		_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style())

	var vbox := _panel.get_node_or_null("VBox") as VBoxContainer if _panel != null else null
	if vbox == null:
		return
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))

	# Title: the shared gold title variation. The words stay the scene's
	# ("YOU HAVE DIED" is the death gate's own receipt). One line, ellipsized,
	# full text on hover: an autowrap label measures its height at width 0
	# before the first layout and grew the board past the canvas.
	UIStyles.apply_panel_title(_title_label)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.tooltip_text = _title_label.text

	if _subtitle_label == null:
		_subtitle_label = Label.new()
		_subtitle_label.name = "Subtitle"
		_subtitle_label.text = SUBTITLE_TEXT
		_subtitle_label.tooltip_text = SUBTITLE_TEXT
		_subtitle_label.theme_type_variation = "CaptionLabel"
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		vbox.add_child(_subtitle_label)
		vbox.move_child(_subtitle_label, _title_label.get_index() + 1)

	# The options ride ONE drag-scroll body (the shared law): a death that
	# offers six ways back scrolls its rows instead of pushing "Respawn Now"
	# past the board's edge, and the pane still fits the 800x450 clamp.
	if _options_scroll == null and _options_container != null:
		_options_scroll = DragScroll.new()
		_options_scroll.name = "OptionsScroll"
		_options_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 3)
		var idx: int = _options_container.get_index()
		vbox.add_child(_options_scroll)
		vbox.move_child(_options_scroll, idx)
		vbox.remove_child(_options_container)
		_options_container.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_options_scroll.set_content(_options_container)
	if _options_container != null:
		_options_container.add_theme_constant_override("separation", UIStyles.space("xs"))

	_timer_label.theme_type_variation = "CaptionLabel"
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# A live countdown is a status worth reading: the palette's warning ink.
	_timer_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)

	_skip_button.text = "Respawn Now"
	_skip_button.theme_type_variation = "PrimaryButton"
	_skip_button.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	_skip_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_instructions_label = _panel.get_node_or_null("VBox/Instructions") as Label
	if _instructions_label != null:
		# ASCII key hints (the scene came with arrow glyphs).
		_instructions_label.text = INSTRUCTIONS_TEXT
		_instructions_label.tooltip_text = INSTRUCTIONS_TEXT
		_instructions_label.theme_type_variation = "CaptionLabel"
		_instructions_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_instructions_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_instructions_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

## Seat the board inside the current canvas: the authored 420x520 on 1280x720,
## clamped to the 92% box on a small glass (800x450) and centred.
func _fit_board() -> void:
	if _panel == null or not is_inside_tree():
		return
	var box: Vector2 = size
	if box.x <= 0.0 or box.y <= 0.0:
		var tree := get_tree()
		if tree != null and tree.root != null:
			box = tree.root.get_visible_rect().size
	if box.x <= 0.0 or box.y <= 0.0:
		return
	var board := Vector2(minf(PANEL_W, box.x * VIEW_CAP), minf(PANEL_H, box.y * VIEW_CAP))
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	_panel.custom_minimum_size = board
	_panel.size = board
	_panel.position = Vector2(
		maxf(0.0, (box.x - board.x) * 0.5),
		maxf(0.0, (box.y - board.y) * 0.5))

## Drop any delayed show that has not landed yet.
func cancel_pending_show() -> void:
	_show_token += 1

func show_respawn_options(options: Array[Dictionary]) -> void:
	_show_token += 1
	var token: int = _show_token
	_options = options
	_selected_index = 0
	_timer = auto_respawn_timeout

	# Populate options UI
	_populate_options()

	# Show/hide based on config
	if GameConfig.Respawn.ALLOW_SKIP_RESPAWN_UI:
		_skip_button.visible = true
		if auto_respawn_timeout > 0:
			_timer_label.visible = true
			_timer_label.text = "Auto-respawn in: %.0f" % _timer
		else:
			_timer_label.visible = false
	else:
		_skip_button.visible = false
		_timer_label.visible = false

	# Delay show if configured. Cancelable: a screen that appears after the
	# player already respawned is worse than a screen that never appears.
	if auto_show_delay > 0:
		await get_tree().create_timer(auto_show_delay).timeout
		if token != _show_token:
			return

	visible = true
	_is_visible = true
	set_process(true)
	_fit_board()
	_fit_board.call_deferred()
	_update_selection()

func _populate_options() -> void:
	# Clear existing options. remove_child BEFORE queue_free: a queued child
	# is still a child until the frame ends, so the new rows stood beside
	# the old ones and the selection marker landed on the wrong row.
	for child in _options_container.get_children():
		_options_container.remove_child(child)
		child.queue_free()

	# Add option buttons: one tap-floor row each, left aligned, one line
	# (ellipsized with the full label on hover -- an autowrap button measured
	# its height at width 0 before the first layout).
	for i in range(_options.size()):
		var option: Dictionary = _options[i]
		var button := Button.new()
		button.name = "Option_%d" % i
		var label: String = _get_option_display(option)
		button.text = label
		button.tooltip_text = label
		button.theme_type_variation = "GhostButton"
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.clip_text = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
		button.pressed.connect(_on_option_selected.bind(i))
		# A11y: the death screen must be navigable by every reader and
		# agent -- name the destination, detail the consequence.
		var mode: String = option.get("mode", "unknown")
		UIStyles.apply_accessibility(
			button,
			"Respawn: %s" % label,
			"Returns you to the world via %s" % ("your bound Ankh" if mode == "ankh" else ("the closest Ankh" if mode == "nearest_ankh" else ("the death spot, faster" if mode == "near_corpse" else ("the death spot, instantly -- one Soulbinder's Ticket is spent" if mode == "soulbind" else "the zone's respawn rules"))))
		)
		_options_container.add_child(button)
	if _options_scroll != null:
		_options_scroll.scroll_vertical = 0

func _get_option_display(option: Dictionary) -> String:
	var mode: String = option.get("mode", "unknown")
	var name: String = option.get("name", "Unknown")
	var details: String = option.get("details", "")

	match mode:
		"ankh":
			return "[ANKH] %s" % name
		"nearest_ankh":
			return "[NEAREST ANKH] %s" % name
		"near_corpse":
			return "[CORPSE] Near death location"
		"soulbind":
			return "[SOULBIND] %s" % name
		"gateway":
			return "[GATEWAY] %s" % name
		"safe_zone":
			return "[SAFE ZONE] Arena safe area"
		"timed":
			return "[TIMED] Standard respawn (%.0fs)" % option.get("time", 30)
		"revive":
			return "[AWAITING REVIVE] Waiting for rescue..."
		_:
			return "%s" % name

func _on_option_selected(index: int) -> void:
	if index >= 0 and index < _options.size():
		_selected_index = index
		var option: Dictionary = _options[index]
		respawn_selected.emit(option.get("mode", "unknown"), option)
		_hide()

func _on_skip_pressed() -> void:
	# Skip to default respawn (usually ankh or timed)
	var default_option := _get_default_respawn_option()
	if default_option.size() > 0:
		respawn_selected.emit(default_option.get("mode", "timed"), default_option)
	respawn_skipped.emit()
	_hide()

func _on_respawn_skipped() -> void:
	_hide()

func _get_default_respawn_option() -> Dictionary:
	# Find the best available option
	for option in _options:
		var mode: String = option.get("mode", "")
		if mode == "ankh":
			return option
		if mode == "safe_zone":
			return option
	return {"mode": "timed", "time": 30.0} if _options.size() > 0 else {}

func _process(delta: float) -> void:
	if not _is_visible:
		return
	# A screen with no option cannot be navigated: wrapi(x, 0, 0) is an
	# engine error, and Enter would select nothing anyway.
	if _options.is_empty():
		return

	# Handle keyboard navigation
	if Input.is_action_just_pressed("ui_up"):
		_selected_index = wrapi(_selected_index - 1, 0, _options.size())
		_update_selection()
	elif Input.is_action_just_pressed("ui_down"):
		_selected_index = wrapi(_selected_index + 1, 0, _options.size())
		_update_selection()
	elif Input.is_action_just_pressed("ui_accept"):
		_on_option_selected(_selected_index)
	elif Input.is_action_just_pressed("ui_cancel"):
		if GameConfig.Respawn.ALLOW_SKIP_RESPAWN_UI:
			_on_skip_pressed()

	# Auto-respawn countdown
	if auto_respawn_timeout > 0 and _timer > 0:
		_timer -= delta
		var timer_words := "Auto-respawn in: %.0f" % max(0, _timer)
		if _timer_label.text != timer_words:
			_timer_label.text = timer_words
		if _timer <= 0:
			_on_skip_pressed()

func _update_selection() -> void:
	if _options_container == null:
		return
	# The selection wears the gold family (GoldButton) beside the "> " marker;
	# the other rows stay in the GhostButton family of the death screen's
	# verbs. The variation owns every ink, so the gold plate keeps its dark
	# text and a selected row never paints a colour of its own.
	for i in range(_options_container.get_child_count()):
		var button := _options_container.get_child(i) as Button
		if button == null:
			continue
		var selected: bool = i == _selected_index
		button.theme_type_variation = "GoldButton" if selected else "GhostButton"
		if selected:
			if not button.text.begins_with("> "):
				button.text = "> " + button.text
		else:
			if button.text.begins_with("> "):
				button.text = button.text.substr(2)

func _hide() -> void:
	# A hide also cancels a delayed show: the reason is gone.
	_show_token += 1
	visible = false
	_is_visible = false
	set_process(false)
