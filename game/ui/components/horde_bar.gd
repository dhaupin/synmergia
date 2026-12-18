## HordeBar - wave/encounter HUD widget for horde events.
##
## Sits under HudLayer (name: HordeBar) next to BossHealthBar: shows the
## active horde's zone, wave progress ("Wave 2 / 3"), and living enemies
## remaining. Hidden when no horde is running. Wire-only: driven by
## HordeEventService signals via set_horde_state() (tests can drive it
## without the service).
##
## LAYOUT LAW: bottom-centre, directly above the skill bar's two rows and
## directly under the boss health bar. The old authored centre-top rect
## (460..820, 120..184) sat on the target frame (440..840, 108..308); and the
## plate carried the theme's 16 px card padding, so 76 px of rows spilled out
## of a 64 px box and the progress bar drew 4 px tall. Anchored to the bottom
## edge this 380x88 board is inside both a 1280x720 and an 800x450 canvas.
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")

const PANEL_W: float = 380.0
const PANEL_H: float = 88.0
## Skill bar bottom inset (44) + two skill rows (116) + gap (8) = 168.
## 720 - 168 = 552 bottom edge; 88 tall -> top 464, 8 px under the boss bar.
const BOTTOM_INSET: float = 168.0

var _title_label: Label
var _wave_label: Label
var _remaining_bar: ProgressBar
var _remaining_label: Label

var _horde_id: String = ""
var _zone_id: String = ""
var _wave_number: int = 0
var _total_waves: int = 0
var _remaining: int = -1

func _ready() -> void:
	_setup_ui()
	UIStyles.apply_accessibility(self, "Horde", "Wave progress and living enemies remaining.")
	visible = false

## ---------------------------------------------------------------------------
## Public API (service signals / tests)
## ---------------------------------------------------------------------------

func set_horde_state(state: Dictionary) -> void:
	if state.is_empty():
		# An empty state ends the encounter: hide through the same door as
		# hide_horde so active_horde_id() does not keep answering the old id
		# for a bar no player can see.
		hide_horde()
		return
	_horde_id = str(state.get("horde_id", _horde_id))
	_zone_id = str(state.get("zone_id", _zone_id))
	_wave_number = int(state.get("wave_number", _wave_number))
	_total_waves = int(state.get("total_waves", _total_waves))
	_remaining = int(state.get("remaining", _remaining))
	_refresh()

func show_horde_started(horde_id: String, zone_id: String, total_waves: int) -> void:
	_horde_id = horde_id
	_zone_id = zone_id
	_wave_number = 0
	_total_waves = total_waves
	_remaining = -1
	_refresh()
	visible = true

func show_wave_started(wave_number: int, total_waves: int) -> void:
	_wave_number = wave_number
	_total_waves = total_waves
	_remaining = -1
	_refresh()
	visible = true

func show_wave_progress(remaining: int) -> void:
	_remaining = remaining
	_refresh()
	visible = true

func show_wave_cleared() -> void:
	_remaining = 0
	_refresh()
	visible = true

func show_boss() -> void:
	_wave_number = _total_waves
	_remaining = -1
	_refresh()
	visible = true

func hide_horde() -> void:
	visible = false
	_horde_id = ""
	_zone_id = ""
	_wave_number = 0
	_total_waves = 0
	_remaining = -1

func active_horde_id() -> String:
	return _horde_id

## ---------------------------------------------------------------------------
## UI
## ---------------------------------------------------------------------------

func _refresh() -> void:
	if _title_label == null:
		return
	_title_label.text = "HORDE - %s" % (_zone_name() if _zone_id != "" else "INCOMING")
	_title_label.tooltip_text = _title_label.text
	_wave_label.text = "Wave %d / %d" % [_wave_number, _total_waves] if _total_waves > 0 else "Incoming..."
	if _remaining >= 0:
		_remaining_bar.visible = true
		_remaining_label.visible = true
		_remaining_bar.max_value = 100.0
		_remaining_bar.value = 100.0
		_remaining_label.text = "%d remaining" % _remaining
	else:
		_remaining_bar.visible = false
		_remaining_label.visible = false
	# The spoken state travels with the visible one: a screen reader hears the
	# zone, the wave and the count, not just "Horde".
	set("accessibility_name", _spoken_state())

## One spoken sentence for the current encounter (name = what changed).
func _spoken_state() -> String:
	var parts: Array = [_title_label.text]
	parts.append(_wave_label.text)
	if _remaining >= 0:
		parts.append("%d remaining" % _remaining)
	return ". ".join(parts)

## The zone's own NAME, never the raw id. A live bar read "HORDE - INSTANCE_0"
## because it upper-cased the record id; a player reads places, not ids. One
## read of the zone the encounter is in, with the id only as a last resort.
func _zone_name() -> String:
	var zm = get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_zone"):
		var zone = zm.get_zone(_zone_id)
		if zone != null and "display_name" in zone and str(zone.display_name) != "":
			return str(zone.display_name)
	return _zone_id.to_upper()


func _setup_ui() -> void:
	# Anchored to the bottom edge: the offsets centre the 380 px board at any
	# canvas width and keep it above the skill bar at any canvas height.
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -PANEL_W * 0.5
	offset_right = PANEL_W * 0.5
	offset_bottom = -BOTTOM_INSET
	offset_top = -BOTTOM_INSET - PANEL_H
	custom_minimum_size = Vector2(PANEL_W, PANEL_H)

	# Plate: the one panel factory with caption padding (the theme's default
	# PanelContainer padding is two rungs larger and overflowed the board).
	var panel := PanelContainer.new()
	panel.name = "Plate"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.error, 1, "md", "sm"))
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	panel.add_child(vbox)

	# Title row: the encounter's name (the shared gold heading) and the wave
	# count on the right. One line each; a long zone name trims with an
	# ellipsis and keeps the full words on hover.
	var top_row := HBoxContainer.new()
	top_row.name = "TopRow"
	top_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	vbox.add_child(top_row)

	_title_label = Label.new()
	_title_label.name = "HordeTitle"
	_title_label.text = ""
	UIStyles.apply_panel_title(_title_label)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(_title_label)

	_wave_label = Label.new()
	_wave_label.name = "WaveLabel"
	_wave_label.theme_type_variation = "CaptionLabel"
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wave_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(_wave_label)

	# Remaining-enemies bar: a real height from the rung table (8 + 4 = 12 px),
	# the pool-bar law's red fill.
	_remaining_bar = ProgressBar.new()
	_remaining_bar.name = "RemainingBar"
	_remaining_bar.min_value = 0.0
	_remaining_bar.max_value = 100.0
	_remaining_bar.show_percentage = false
	_remaining_bar.custom_minimum_size.y = float(UIStyles.space("sm") + UIStyles.space("xs"))
	vbox.add_child(_remaining_bar)
	UIStyles.apply_bar_styles(_remaining_bar, UIStyles.COLORS.error)

	_remaining_label = Label.new()
	_remaining_label.name = "RemainingLabel"
	_remaining_label.theme_type_variation = "CaptionLabel"
	_remaining_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vbox.add_child(_remaining_label)
