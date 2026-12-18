## StormBar - ROYALE fog-wall HUD widget (S13).
##
## Sits under HudLayer (name: StormBar) next to HordeBar: shows the
## storm phase ("Phase 2 / 5"), the closing safe radius, and whether
## the wall is armed. Hidden outside a live ROYALE bout. Wire-only:
## driven by ArenaRoomService storm signals via set_storm_state()
## (tests drive it without the service). ASCII copy only; the wall's
## damage is the room's job, this just tells the truth about it.
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")

var _title_label: Label
var _phase_label: Label
var _radius_bar: ProgressBar
var _radius_label: Label

var _instance_id: String = ""
var _phase: int = 0
var _total_phases: int = 5
var _radius: float = 0.0
var _room_half: float = 200.0
var _armed: bool = false

## The calm radius label's ink: the palette's primary text, never a literal.
const INK_RADIUS: String = "text_primary"
## The fog-bite ink: the palette's error red (the same ink the sea's drowning
## flash uses), never a literal Color(1.0, 0.35, 0.3).
const INK_BITE: String = "error"
const STORM_W: float = 360.0
const STORM_H: float = 64.0
## Top edge of the chip under the centre-top target frame. SeaBar sits one
## gap under this chip (see sea_bar.gd STORM_CLEAR_Y).
const STORM_TOP_Y: float = 192.0

func _ready() -> void:
	_setup_ui()
	_setup_accessibility()
	visible = false

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Storm", "The fog wall: phase, safe ring radius and fog bites.")

## One spoken sentence for the current state (name = what changed). A blind
## player hears the phase and the safe ring, not just "Storm".
func _spoken_state() -> String:
	return "%s. %s. %s" % [_title_label.text, _phase_label.text, _radius_label.text]

func _set_ink(label: Label, key: String) -> void:
	if label != null and is_instance_valid(label):
		label.add_theme_color_override("font_color", UIStyles.COLORS[key])

## ---------------------------------------------------------------------------
## Public API (ArenaRoomService relay / tests)
## ---------------------------------------------------------------------------

## The bout opened: show the chip before the wall arms (the countdown
## is part of the tension). room_half drives the radius bar's scale.
func show_storm(instance_id: String, total_phases: int, room_half: float) -> void:
	_instance_id = instance_id
	_total_phases = maxi(total_phases, 1)
	_room_half = maxf(room_half, 1.0)
	_phase = 0
	_radius = _room_half
	_armed = false
	_refresh()
	visible = true

## A shrink started (storm_phase_advanced relay).
func show_phase_advanced(radius: float, phase_index: int) -> void:
	_armed = true
	_phase = phase_index
	_radius = radius
	_refresh()
	visible = true

## Per-bite feedback (storm_damage_applied relay): flash the radius
## label so standing in the fog FEELS like a mistake.
func show_fog_bite() -> void:
	if _radius_label != null:
		_radius_label.text = "THE FOG BITES - get inside the ring"
		_set_ink(_radius_label, INK_BITE)
		set("accessibility_name", "The fog bites. Get inside the ring.")

## The bout closed.
func hide_storm() -> void:
	visible = false
	_instance_id = ""
	_phase = 0
	_radius = 0.0
	_armed = false

func active_instance_id() -> String:
	return _instance_id

## ---------------------------------------------------------------------------
## UI
## ---------------------------------------------------------------------------

func _refresh() -> void:
	if _title_label == null:
		return
	_title_label.text = "LAST LIGHT - THE FOG"
	if _armed:
		_phase_label.text = "Phase %d / %d" % [_phase + 1, _total_phases]
	else:
		_phase_label.text = "The fog waits... (%d phases)" % _total_phases
	_radius_bar.max_value = _room_half
	_radius_bar.value = _radius
	_radius_label.text = "Safe ring: %.0f m" % _radius
	_set_ink(_radius_label, INK_RADIUS)
	set("accessibility_name", _spoken_state())

func _setup_ui() -> void:
	# Anchors carry the centring: offsets are written against the anchor, so
	# the chip is centred at ANY canvas width. Setting `position` after the
	# preset wrote the raw value against the parent's top-left instead, which
	# put the chip at x -180 (half off a 1280 canvas) in a bare frame.
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	custom_minimum_size = Vector2(STORM_W, STORM_H)
	offset_left = -STORM_W * 0.5
	offset_right = STORM_W * 0.5
	offset_top = STORM_TOP_Y
	offset_bottom = STORM_TOP_Y + STORM_H

	# Plate: the one panel factory, the same dialect HordeBar wears (caption
	# padding keeps four rows inside the 64 px chip), with the palette's info
	# border because the fog is the sea's own warning hue.
	var panel := PanelContainer.new()
	panel.name = "Plate"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.info, 1, "md", "sm"))
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.name = "StormTitle"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	vbox.add_child(_title_label)

	_phase_label = Label.new()
	_phase_label.name = "PhaseLabel"
	_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	vbox.add_child(_phase_label)

	_radius_bar = ProgressBar.new()
	_radius_bar.name = "RadiusBar"
	_radius_bar.min_value = 0.0
	_radius_bar.max_value = 100.0
	_radius_bar.show_percentage = false
	_radius_bar.custom_minimum_size.y = float(UIStyles.space("sm") + UIStyles.space("xs"))
	vbox.add_child(_radius_bar)
	UIStyles.apply_bar_styles(_radius_bar, UIStyles.COLORS.info)

	_radius_label = Label.new()
	_radius_label.name = "RadiusLabel"
	_radius_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_radius_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	vbox.add_child(_radius_label)
