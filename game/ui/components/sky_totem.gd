## SkyTotem - aurora-window HUD widget.
##
## Sits under HudLayer (name: SkyTotem) beside HordeBar: when a weather
## aurora window is open, shows the mystery it lights, a countdown, and
## the "look up" affordance ("LOOK UP - the sky writes"). Hidden when no
## window is open. Wire-only, driven by WeatherEventService signals via
## show_window()/hide_window() (tests can drive it without the service;
## the countdown advances on _process seconds).
##
## DRESS LAW (AAA UI pass 12): one palette only - the plate, border and
## label inks come from `UIStyles.get_effective_colors(high_contrast)` (no
## private Color() literals), every label carries a stable node name and the
## widget publishes one spoken sentence. The plate is as tall as its rows so
## a larger text scale grows the box instead of spilling past it.
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")

const PANEL_W: float = 320.0
const PANEL_H: float = 84.0
const TOP_Y: float = 196.0
const TITLE_RUNG: String = "label"
const BODY_RUNG: String = "small"
const AFFORDANCE_TEXT: String = "LOOK UP - and answer while it burns"

var _plate: PanelContainer
var _title_label: Label
var _mystery_label: Label
var _countdown_label: Label
var _affordance_label: Label

var _mystery_id: String = ""
var _close_at_ms: int = 0
var _total_ms: int = 1
var _high_contrast: bool = false
var _spoken: String = ""
## The countdown key the plate last painted: the tick runs every frame, but
## the text and the burn dim only move once per second.
var _last_tick_key: String = ""


func _ready() -> void:
	_setup_ui()
	visible = false
	set_process(false)


## ---------------------------------------------------------------------------
## Public API (WeatherEventService signals / tests)
## ---------------------------------------------------------------------------

func show_window(mystery_id: String) -> void:
	_mystery_id = mystery_id
	_close_at_ms = 0  # unresolved until set_window_remaining arrives
	_total_ms = 1
	_refresh()
	visible = true
	set_process(true)


## The service knows the authoritative close time; HUD just renders it.
func set_window_remaining(mystery_id: String, sec_remaining: float, sec_total: float) -> void:
	# No mystery named is not a window: an empty id used to fall through,
	# keep the plate visible and paint the "an observation margin" fallback.
	if mystery_id == "":
		hide_window()
		return
	if mystery_id != _mystery_id:
		show_window(mystery_id)
	_mystery_id = mystery_id
	_close_at_ms = Time.get_ticks_msec() + int(sec_remaining * 1000.0)
	_total_ms = maxi(1, int(sec_total * 1000.0))
	_refresh()
	visible = true
	set_process(true)


func hide_window() -> void:
	visible = false
	_mystery_id = ""
	_close_at_ms = 0
	_last_tick_key = ""
	modulate.a = 1.0
	set_process(false)


func active_mystery() -> String:
	return _mystery_id


## The player's text scale and high-contrast setting reach the plate through
## the HUD's one broadcast, like the combat log and the effect plate. Base
## sizes are read from the rung table on every pass, so a second pass cannot
## compound the scale.
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	_high_contrast = high_contrast
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	var caption: int = int(UIStyles.font_rung("caption"))
	if _title_label != null:
		_title_label.add_theme_font_size_override("font_size", maxi(caption, int(round(float(UIStyles.font_rung(TITLE_RUNG)) * scale))))
	for label in [_mystery_label, _countdown_label, _affordance_label]:
		if label != null:
			(label as Label).add_theme_font_size_override("font_size", maxi(caption, int(round(float(UIStyles.font_rung(BODY_RUNG)) * scale))))
	_apply_dress()
	_fit_plate.call_deferred()


## ---------------------------------------------------------------------------
## UI
## ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if not visible:
		return
	_tick_countdown()


func _tick_countdown() -> void:
	if _title_label == null:
		return
	if _close_at_ms <= 0:
		if _last_tick_key != "burning":
			_last_tick_key = "burning"
			_countdown_label.text = "aurora burning"
			_speak_state()
		return
	var remaining: int = maxi(0, (_close_at_ms - Time.get_ticks_msec()) / 1000)
	if remaining <= 0:
		hide_window()
		return
	var tick_key := str(remaining)
	if tick_key == _last_tick_key:
		return
	_last_tick_key = tick_key
	_countdown_label.text = "window closes in %d:%02d" % [remaining / 60, remaining % 60]
	# Dim as it burns down (the affordance fades with the sky).
	var burn_frac := float(remaining * 1000) / float(_total_ms)
	modulate.a = 0.5 + 0.5 * clampf(burn_frac, 0.0, 1.0)
	_speak_state()


func _refresh() -> void:
	if _title_label == null:
		return
	_last_tick_key = ""
	_title_label.text = "SKY WRITING"
	_mystery_label.text = "the aurora lights %s" % _mystery_id.replace("mystery_", "").replace("_", " ") if _mystery_id != "" else "an observation margin"
	_countdown_label.text = "aurora burning"
	modulate.a = 1.0
	# A fresh remaining time paints on the same call, not one frame late: the
	# spoken state is built after it so the two can never disagree.
	if _close_at_ms > 0:
		_tick_countdown()
	_speak_state()
	_fit_plate.call_deferred()


## One spoken sentence for the visible state: a screen reader hears the window,
## the mystery it lights and the time left, not just the widget name.
func _spoken_state() -> String:
	if _title_label == null:
		return "Sky writing"
	return "%s. %s. %s" % [_title_label.text, _mystery_label.text, _countdown_label.text]


func _speak_state() -> void:
	# Only a changed sentence is written: the countdown ticks every frame and a
	# per-frame property write would re-announce the same words to the AT layer.
	var words: String = _spoken_state()
	if words == _spoken:
		return
	_spoken = words
	set("accessibility_name", words)


## The palette dress, from the effective (high-contrast aware) palette. The
## plate used to carry four private Color() literals, so the aurora tint was a
## second palette beside UIStyles.COLORS and high contrast never reached it.
func _apply_dress() -> void:
	var colors: Dictionary = UIStyles.get_effective_colors(_high_contrast)
	if _plate != null:
		_plate.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
			colors.background, colors.success, 1, "md", "sm"))
	if _title_label != null:
		_title_label.add_theme_color_override("font_color", colors.success)
	if _mystery_label != null:
		_mystery_label.add_theme_color_override("font_color", colors.text_primary)
	if _countdown_label != null:
		_countdown_label.add_theme_color_override("font_color", colors.text_primary)
	if _affordance_label != null:
		_affordance_label.add_theme_color_override("font_color", colors.text_secondary)


## The plate is as tall as the rows it carries: 84 px is the authored floor,
## not a ceiling. A larger text scale (or a wrapped mystery line) used to spill
## past the fixed box because a plain Control does not grow to a child's need.
func _fit_plate() -> void:
	if _plate == null or not is_instance_valid(_plate):
		return
	var need: float = maxf(PANEL_H, _plate.get_combined_minimum_size().y)
	if absf(custom_minimum_size.y - need) > 0.5 or absf(offset_bottom - (offset_top + need)) > 0.5:
		custom_minimum_size = Vector2(PANEL_W, need)
		offset_bottom = offset_top + need


func _setup_ui() -> void:
	# Centre-top, the same seat shape HordeBar uses: offsets centre the 320 px
	# board at any canvas width and pin its top at TOP_Y.
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -PANEL_W * 0.5
	offset_right = PANEL_W * 0.5
	offset_top = TOP_Y
	offset_bottom = TOP_Y + PANEL_H
	custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	UIStyles.apply_accessibility(self, "Sky writing",
		"A weather aurora window is open. Look up while it burns.", Control.FOCUS_NONE)

	_plate = PanelContainer.new()
	_plate.name = "Plate"
	_plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_plate)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	_plate.add_child(vbox)

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", UIStyles.font_rung(TITLE_RUNG))
	vbox.add_child(_title_label)

	_mystery_label = Label.new()
	_mystery_label.name = "MysteryLabel"
	_mystery_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mystery_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mystery_label.add_theme_font_size_override("font_size", UIStyles.font_rung(BODY_RUNG))
	vbox.add_child(_mystery_label)

	_countdown_label = Label.new()
	_countdown_label.name = "CountdownLabel"
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.add_theme_font_size_override("font_size", UIStyles.font_rung(BODY_RUNG))
	vbox.add_child(_countdown_label)

	_affordance_label = Label.new()
	_affordance_label.name = "AffordanceLabel"
	_affordance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_affordance_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_affordance_label.add_theme_font_size_override("font_size", UIStyles.font_rung(BODY_RUNG))
	_affordance_label.text = AFFORDANCE_TEXT
	vbox.add_child(_affordance_label)

	_apply_dress()
	_fit_plate.call_deferred()
