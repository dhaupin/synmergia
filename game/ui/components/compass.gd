## Compass - Directional indicator for waypoints and points of interest
## Shows waypoints in a horizontal arc around the player
extends Control

const UIStyles = preload("res://ui/components/ui_styles.gd")
const Spherical = preload("res://core/frame/math/spherical.gd")
const WaypointIcon = preload("res://ui/components/waypoint_icon.gd")
## THE ONE TARGET BOOK: a pin you tapped on a map outranks the service's
## active waypoint, so the tape can follow a quest giver, a sky road, a
## boss -- not only a waypoint.
const TrackedDestination = preload("res://core/world/tracked_destination.gd")
## The tape's pure law (cardinal words, degree readout, band rect).
const CompassTape = preload("res://ui/components/compass_tape.gd")
# NOTE: WaypointService is an autoload; reference it directly.


# Configuration
const INDICATOR_COUNT: int = 9  # Number of indicator slots
const INDICATOR_SPACING: float = 15.0  # Degrees per slot
const MAX_WAYPOINT_DISTANCE: float = 1000.0  # Max distance to show waypoints
const WAYPOINT_MIN_DISTANCE: float = 20.0  # Min distance to show (don't show right at player)

# Heading tape window: bearings further than this from dead-ahead are hidden.
const TAPE_HALF_WINDOW_DEG: float = 64.0
const TAPE_EDGE_MARGIN: float = 40.0
## A bearing with no chip under it is litter: on the round-65 frame the only
## visible label was "E", floating on the world with no chip, tick or word, so
## it read as a stray glyph rather than as the heading instrument it is. Each
## VISIBLE bearing now carries a chip and a tick, so one letter still reads as
## a graduated tape.
##
## It is a chip per bearing, not one full-width band: the target frame is
## centre-anchored over the same top band (y 40..120), and a 640 px trough
## drew across it. A chip keeps the old footprint of the letter it labels.
const TAPE_MAX_WIDTH: float = 640.0
## The chip/letter row's top, inside the 40 px strip the scene authored.
const TAPE_ROW_TOP: float = 16.0
const TAPE_CHIP_SIZE: Vector2 = Vector2(44.0, 20.0)
## THE BAND. A row of floating chips reads as stray glyphs on a dark sky: the
## round-95 frame (800x450, night) shows `W` and `NW` as two detached plates
## with a bare tick between them and nothing behind either letter. One
## continuous strip behind the marks makes the row read as an instrument.
##
## It does NOT live in the HUD's own layer. The target frame is centre-anchored
## over the same top band (keys y 40..120 in `hud_layer.tscn`), and the Compass
## is a LATER sibling of TargetFrame, so a band drawn as a HUD child paints
## OVER the frame's name and health rows -- the reason the chip-per-bearing
## shape existed at all. The band rides its own CanvasLayer just UNDER the HUD
## layer, so the frame still wins its middle while every bearing letter (a HUD
## child) still reads on top.
const TAPE_BAND_LAYER: int = 9
const TAPE_BAND_PAD: float = 0.0
## The degree readout stands ON the band, in a cell the band itself carries on
## its LEFT end. The round-98 frame showed it OUTSIDE the strip (x 222 on a
## 1280 canvas), small and dim, with no degree sign: a number floating beside an
## instrument reads as unrelated text. The cell is LEFT of the centre-anchored
## target frame, so the frame still covers nothing it needs, and the marks keep
## their own span because the cell is added to the band, not to the tape.
const HEADING_LABEL_WIDTH: float = 92.0
## The cell's own width plus the gap that keeps it off the first mark.
const HEADING_LEAD: float = HEADING_LABEL_WIDTH + 8.0
## `small` (12 px), not `caption` (10): the frame showed the number was hard to
## read at 800x450. Both are authored rungs of the one type scale.
const HEADING_FONT_STEP: String = "small"
## A bearing's tick mark: short, above its letter.
const TICK_SIZE: Vector2 = Vector2(2.0, 6.0)
## The waypoint pin: a chip the height of the tape labels, sitting on the
## strip's top edge so it never covers the bearing letters.
const PIN_SIZE: Vector2 = Vector2(20.0, 20.0)

# Waypoint indicator colors (matching minimap)
const WAYPOINT_COLORS: Array[Color] = [
	Color(1.0, 0.3, 0.3),   # Red = 0
	Color(1.0, 0.6, 0.2),   # Orange = 1
	Color(1.0, 0.9, 0.3),   # Yellow = 2
	Color(0.3, 1.0, 0.3),   # Green = 3
	Color(0.3, 0.6, 1.0),   # Blue = 4
	Color(0.8, 0.3, 1.0),   # Purple = 5
	Color(1.0, 0.4, 0.7),   # Pink = 6
	Color(1.0, 1.0, 1.0)    # White = 7
]

# State
var _indicators: Array[Control] = []
## The body's facing, as a WORLD-SPACE unit vector (get_look_direction).
## The tape used to be fed a scalar `atan2(look.x, look.z)` and rebuilt a
## plane-only `(sin, 0, cos)` from it -- on a globe that rebuilt vector is not
## the body's facing, so every bearing was off by up to 90 deg by latitude.
var _player_look: Vector3 = Vector3(0.0, 0.0, 1.0)
var _player_position: Vector3 = Vector3.ZERO
var _is_visible: bool = false
## Bearing of each direction label on the tape (N, NE, E, ... in 45 deg steps).
var _direction_bearings: Array[float] = []

# UI Elements
var _chips: Control = null
var _chip_marks: Array[Control] = []
## The band (one Panel, one stylebox) and the degree readout.
var _band_layer: CanvasLayer = null
var _band: Panel = null
var _heading: Label = null
var _heading_text: String = ""
var _ticks: Control = null
var _tick_marks: Array[Control] = []
@onready var center_marker: Control = get_node_or_null("CenterMarker")
@onready var direction_labels: Control = get_node_or_null("DirectionLabels")
@onready var waypoint_container: Control = get_node_or_null("WaypointContainer")

func _ready() -> void:
	_setup_ui()
	# THE TAPE IS A HEADING INSTRUMENT, NOT A WAYPOINT ACCESSORY. It used
	# to appear only while a waypoint was active (show_compass from
	# waypoint_activated), so plain walking had no heading indicator at
	# all. It is always on now; the waypoint PIN is the optional part.
	visible = true
	_is_visible = true
	# A full-width strip must never eat a world drag: nothing here is
	# interactive.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A hidden tape ticks nothing: visibility_changed and the show/hide
	# doors below are the only writers of `visible`, so the heading update
	# runs exactly while the tape is on screen.
	visibility_changed.connect(_sync_visibility_process)
	_sync_visibility_process()
	_apply_band_visibility()

	# Connect to WaypointService
	if WaypointService:
		WaypointService.waypoint_activated.connect(_on_waypoint_activated)
		WaypointService.waypoint_deactivated.connect(_on_waypoint_deactivated)

func _setup_ui() -> void:
	# THE BAND first, so it exists before anything asks for its rect. It is a
	# single Panel in its own layer (see TAPE_BAND_LAYER): one stylebox, one
	# strip, under every HUD child including the target frame.
	_band_layer = CanvasLayer.new()
	_band_layer.name = "TapeBandLayer"
	_band_layer.layer = TAPE_BAND_LAYER
	add_child(_band_layer)
	_band = Panel.new()
	_band.name = "TapeBand"
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_band.focus_mode = Control.FOCUS_NONE
	_band.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(UIStyles.scrim(0.5), "sm"))
	_band_layer.add_child(_band)

	# The bearing chips next, so they draw BEHIND the letters they label.
	# They stay: while the band is the tape's surface, a chip is what keeps one
	# letter legible where the band is not (the band sits under the HUD layer,
	# so the target frame paints over it at the centre).
	_chips = Control.new()
	_chips.name = "TapeChips"
	_chips.set_anchors_preset(Control.PRESET_FULL_RECT)
	_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(8):
		var chip := Panel.new()
		chip.name = "Chip%d" % i
		chip.custom_minimum_size = TAPE_CHIP_SIZE
		chip.size = TAPE_CHIP_SIZE
		chip.visible = false
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel",
			UIStyles.create_solid_style(UIStyles.scrim(0.5), "sm"))
		_chips.add_child(chip)
		_chip_marks.append(chip)
	add_child(_chips)

	# Create center marker (player's current direction)
	# A Panel, not a bare Control: only a Panel draws a "panel" stylebox, so
	# the dead-ahead tick never appeared at all before.
	center_marker = Panel.new()
	center_marker.name = "CenterMarker"
	center_marker.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(UIStyles.COLORS.text_primary, "sm"))
	center_marker.custom_minimum_size = Vector2(4, 20)
	center_marker.size = Vector2(4, 20)
	center_marker.set_anchors_preset(Control.PRESET_CENTER)
	center_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_marker)

	# Dashboard, not a row of text: the labels are placed by BEARING every
	# frame (a real heading tape), so they live in a plain Control. The old
	# HBoxContainer could only be "turned" by rotating the whole row, which
	# spun the letters instead of scrolling the tape.
	direction_labels = Control.new()
	direction_labels.name = "DirectionLabels"
	# The letter row lives INSIDE the band (top 6, 34 tall), not below the
	# strip: a bottom-anchored row put every letter under the band's edge.
	direction_labels.set_anchors_preset(Control.PRESET_TOP_WIDE)
	direction_labels.offset_top = TAPE_ROW_TOP
	direction_labels.offset_bottom = TAPE_ROW_TOP + TAPE_CHIP_SIZE.y
	direction_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var directions := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	_direction_bearings.clear()
	for i in range(8):
		var label := Label.new()
		label.text = directions[i]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.custom_minimum_size = Vector2(44, 20)
		label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
		label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		direction_labels.add_child(label)
		_direction_bearings.append(float(i) * 45.0)

	add_child(direction_labels)

	# THE DEGREE READOUT. The frame showed no number at all: a heading tape a
	# player reads as `W ... | ... NW` never said where they were pointing.
	# It reads `312 NW`, left of the band and clear of the target frame.
	_heading = Label.new()
	_heading.name = "HeadingLabel"
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_heading.custom_minimum_size = Vector2(HEADING_LABEL_WIDTH, TAPE_CHIP_SIZE.y)
	_heading.size = Vector2(HEADING_LABEL_WIDTH, TAPE_CHIP_SIZE.y)
	_heading.add_theme_font_size_override("font_size", UIStyles.font_rung(HEADING_FONT_STEP))
	_heading.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heading.focus_mode = Control.FOCUS_NONE
	add_child(_heading)

	# One tick per bearing, placed with its letter every frame. They live in
	# their own container: `_update_tape` walks `direction_labels` BY INDEX
	# against `_direction_bearings`, so a tick added there would be read as a
	# bearing letter.
	_ticks = Control.new()
	_ticks.name = "TapeTicks"
	_ticks.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ticks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(8):
		var tick := Panel.new()
		tick.name = "Tick%d" % i
		tick.custom_minimum_size = TICK_SIZE
		tick.size = TICK_SIZE
		tick.visible = false
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.add_theme_stylebox_override("panel",
			UIStyles.create_solid_style(UIStyles.COLORS.text_secondary, "none"))
		_ticks.add_child(tick)
		_tick_marks.append(tick)
	add_child(_ticks)

	# Create waypoint indicator container
	waypoint_container = Control.new()
	waypoint_container.name = "WaypointContainer"
	waypoint_container.set_anchors_preset(Control.PRESET_CENTER)
	waypoint_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(waypoint_container)


## The tape's width: a bearing further out than this would sit at the window
## edge with nothing under it.
func _tape_width() -> float:
	return minf(size.x, TAPE_MAX_WIDTH)

## The process gate of the tape: true while it is visible on screen.
func _sync_visibility_process() -> void:
	set_process(visible and _is_visible)
	_apply_band_visibility()


## The band rides its own CanvasLayer, which does not inherit the HUD
## CanvasLayer's visibility. When the HUD is hidden (menu, loading, cutscene,
## bare world boot) the band used to stay as an empty dark top-centre strip
## over the world. A band is only visible while its whole canvas chain is.
func _canvas_chain_visible() -> bool:
	if not visible or not _is_visible:
		return false
	var n: Node = get_parent()
	while n != null:
		if n is CanvasItem and not (n as CanvasItem).visible:
			return false
		if n is CanvasLayer and not (n as CanvasLayer).visible:
			return false
		n = n.get_parent()
	return true


func _apply_band_visibility() -> void:
	if _band_layer != null:
		_band_layer.visible = _canvas_chain_visible()


func _process(_delta: float) -> void:
	# The band rides another layer, so hiding the compass or the HUD canvas
	# must hide it too.
	_apply_band_visibility()
	if not visible or not _is_visible:
		return

	_update_tape()
	_update_compass()

func _update_compass() -> void:
	if not WaypointService or not PlayerManager:
		return

	var player_id := str(PlayerManager.get_local_player_id())
	var target := _target_for(player_id)

	if target.is_empty():
		_clear_waypoint_indicators()
		return

	# Get the target's place (both paths hand back this one shape)
	var wp_pos: Vector3 = target.get("position", Vector3.ZERO)

	# A tracked TERRITORY rides the planet chart while every other pin rides
	# the local body frame, so it is AIMED instead of subtracted: the bearing
	# comes from the body's own up and the distance is the ground arc to that
	# direction. Subtracting the two frames put every territory ~20 km away --
	# past MAX_WAYPOINT_DISTANCE -- and the arrow vanished on the tap.
	var globe_kind: bool = TrackedDestination.is_globe_kind(str(target.get("kind", "")))
	var to_waypoint: Vector3
	var distance: float
	if globe_kind:
		var up: Vector3 = _local_up()
		var direction: Vector3 = Vector3.ZERO
		if wp_pos.length_squared() > 0.000001:
			direction = wp_pos.normalized()
		var flat_pin: Vector3 = direction - up * direction.dot(up)
		if flat_pin.length_squared() < 0.000001:
			# Standing on it: the direction has no bearing to draw.
			_clear_waypoint_indicators()
			return
		to_waypoint = flat_pin.normalized()
		distance = TrackedDestination.globe_arc_meters(wp_pos, up)
	else:
		to_waypoint = wp_pos - _player_position
		distance = to_waypoint.length()

	# Don't show if too close or too far. The far bound is a LOCAL-pin rule: a
	# territory is meant to be kilometres away, and the player chose it.
	if distance < WAYPOINT_MIN_DISTANCE:
		_clear_waypoint_indicators()
		return
	if not globe_kind and distance > MAX_WAYPOINT_DISTANCE:
		_clear_waypoint_indicators()
		return

	# Bearings in the LOCAL east/north frame -- the same law the minimap
	# arrow uses (Spherical.tangent_east_north). Flattening y and comparing
	# against a Vector3.UP-rotated forward is a plane-only answer: on a
	# globe world +Z is not north, so the pin drifted with latitude.
	var basis: Array[Vector3] = Spherical.tangent_east_north(_local_up())
	var east: Vector3 = basis[0]
	var north: Vector3 = basis[1]
	var forward_bearing: float = _facing_bearing()
	var waypoint_bearing: float = atan2(to_waypoint.dot(east), to_waypoint.dot(north))

	# Angle between the player's facing and the waypoint, signed.
	var angle := rad_to_deg(wrapf(waypoint_bearing - forward_bearing, -PI, PI))

	# Show indicator at angle position
	_show_waypoint_indicator(angle, distance, target)


## The target law: a tracked destination wins, the service's active waypoint
## is the fallback, and with neither there is no pin. Both paths return the
## shape the pin builder reads, so the tape has one arrow and one caption.
func _target_for(player_id: String) -> Dictionary:
	var tracked: Dictionary = TrackedDestination.get_tracked(player_id)
	if not tracked.is_empty():
		var tracked_pos: Variant = tracked.get("position")
		if tracked_pos is Vector3:
			return {
				"position": tracked_pos,
				"icon": TrackedDestination.icon_for(str(tracked.get("kind", ""))),
				"color": int(tracked.get("color", 4)),
				"label": str(tracked.get("label", "")),
				"kind": str(tracked.get("kind", "")),
			}
	if WaypointService == null:
		return {}
	var active_v: Variant = WaypointService.get_active_waypoint(player_id)
	if not (active_v is Dictionary):
		return {}
	var active_wp: Dictionary = active_v
	if active_wp.is_empty():
		return {}
	return {
		"position": Vector3(
			float(active_wp.get("position_x", 0.0)),
			float(active_wp.get("position_y", 0.0)),
			float(active_wp.get("position_z", 0.0))),
		"icon": int(active_wp.get("icon", 0)),
		"color": int(active_wp.get("color", 4)),
		"label": str(active_wp.get("name", "")),
		"kind": "waypoint",
	}

## The waypoint pin. TWO defects used to hide it completely:
##  1. a bare `Control` cannot paint a "panel" stylebox (only a Panel can),
##     so the pin itself drew no ink; and
##  2. it was placed by mapping -180..180 across the whole strip and then
##     positioning that offset inside a container anchored to the CENTRE,
##     so a waypoint dead ahead landed half a screen to the right.
## The pin now rides the SAME window as the bearing labels (one law, one
## number: TAPE_HALF_WINDOW_DEG), and its icon is DRAWN -- the ASCII purge
## emptied get_icon_string(), so a font glyph was a blank space.
func _show_waypoint_indicator(angle: float, distance: float, wp_data: Dictionary) -> void:
	_clear_waypoint_indicators()
	if waypoint_container == null:
		return

	var color_idx: int = int(wp_data.get("color", 4))
	if color_idx < 0 or color_idx >= WAYPOINT_COLORS.size():
		color_idx = 4
	var color: Color = WAYPOINT_COLORS[color_idx]

	var pin := Panel.new()
	pin.name = "WaypointIndicator"
	pin.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(UIStyles.scrim(0.5), "sm"))
	pin.custom_minimum_size = PIN_SIZE
	pin.size = PIN_SIZE
	pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The container is CENTRE-anchored, so x is a signed offset from the
	# middle of the strip; y puts the chip on the labels' top edge, clear of
	# the bearing letters.
	pin.position = Vector2(_tape_offset_px(angle) - PIN_SIZE.x * 0.5, -PIN_SIZE.y)
	waypoint_container.add_child(pin)

	var icon := WaypointIcon.new()
	icon.name = "Icon"
	icon.set_kind(int(wp_data.get("icon", 0)), color)
	icon.position = (PIN_SIZE - Vector2(WaypointIcon.ICON_SIZE, WaypointIcon.ICON_SIZE)) * 0.5
	pin.add_child(icon)

	# The distance rides BELOW the chip on the band, centred on it. Above the
	# chip it was drawn at compass-local y -14..0 (global 46..60), which put
	# the caption on top of the avatar chip in the menu bar; the band is the
	# strip's own dark surface and stays inside the compass rect (60..100).
	var dist_label := Label.new()
	dist_label.name = "Distance"
	dist_label.text = _format_distance(distance)
	dist_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dist_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	dist_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	dist_label.size = Vector2(56.0, 14.0)
	dist_label.position = Vector2(PIN_SIZE.x * 0.5 - 28.0, PIN_SIZE.y)
	pin.add_child(dist_label)

## Where a bearing sits on the tape, in pixels from the strip's centre.
## The labels and the waypoint pin both come through here, so "ahead", the
## window, and the clamp at either edge can never disagree.
func _tape_offset_px(angle_deg: float) -> float:
	var half_w: float = _tape_width() * 0.5
	var usable: float = maxf(half_w - TAPE_EDGE_MARGIN, 1.0)
	var rel: float = clampf(angle_deg, -TAPE_HALF_WINDOW_DEG, TAPE_HALF_WINDOW_DEG)
	return (rel / TAPE_HALF_WINDOW_DEG) * usable

func _clear_waypoint_indicators() -> void:
	if waypoint_container == null:
		return
	for child in waypoint_container.get_children():
		child.queue_free()

func _format_distance(distance: float) -> String:
	if distance < 100:
		return "%.0fm" % distance
	elif distance < 1000:
		return "%.0fm" % distance
	else:
		return "%.1fkm" % (distance / 1000.0)

func show_compass() -> void:
	visible = true
	_is_visible = true
	_sync_visibility_process()

func hide_compass() -> void:
	visible = false
	_is_visible = false
	# _process stops with the hide, so the band (another layer) is cleared here.
	if _band_layer != null:
		_band_layer.visible = false
	_sync_visibility_process()

func toggle_compass() -> void:
	if visible:
		hide_compass()
	else:
		show_compass()

func set_player_position(position: Vector3) -> void:
	_player_position = position

## Feed the body's facing as a WORLD-SPACE vector (get_look_direction).
## Pitch is allowed and dropped by projection: a player looking at their own
## feet still faces the way the camera faces. The tape is placed by bearing
## in _update_tape(); nothing here rotates a label row.
func set_player_look(look: Vector3) -> void:
	if look.length_squared() > 0.000001:
		_player_look = look.normalized()

## The player's facing as a bearing in the local east/north frame
## (0 = north, positive = east). THE SAME law the minimap arrow uses, so
## the top tape and the disk arrow can never disagree.
func _facing_bearing() -> float:
	var up: Vector3 = _local_up()
	var flat: Vector3 = _player_look - up * _player_look.dot(up)
	if flat.length_squared() < 0.000001:
		return 0.0
	var basis: Array[Vector3] = Spherical.tangent_east_north(up)
	return atan2(flat.dot(basis[0]), flat.dot(basis[1]))

## The surface up under the player: the body's own planet_up() radial (the
## minimap's law), because under the floating-origin rebase the player's
## WORLD POSITION is near the origin and its radial is meaningless.
func _local_up() -> Vector3:
	var body: Node = PlayerManager.local_player if PlayerManager != null else null
	if body != null and is_instance_valid(body) and body.has_method("planet_up"):
		var body_up: Vector3 = body.call("planet_up")
		if body_up.length_squared() > 0.000001:
			return body_up.normalized()
	if _player_position.length_squared() > 0.000001:
		return _player_position.normalized()
	return Vector3.UP

## Scroll the direction labels by bearing: dead ahead is the centre tick,
## and a label outside the window is hidden instead of piling up at the edge.
func _update_tape() -> void:
	if direction_labels == null:
		return
	var half_w: float = _tape_width() * 0.5
	if half_w <= 1.0:
		return
	_layout_band()
	_update_heading()
	# The container spans the WHOLE strip while the tape is the narrower band
	# inside it, so every position is an offset from the container's centre.
	var centre: float = direction_labels.size.x * 0.5
	var facing_deg: float = rad_to_deg(_facing_bearing())
	var kids := direction_labels.get_children()
	for i in range(mini(kids.size(), _direction_bearings.size())):
		var label: Label = kids[i]
		var chip: Control = _chip_marks[i] if i < _chip_marks.size() else null
		var tick: Control = _tick_marks[i] if i < _tick_marks.size() else null
		var rel: float = wrapf(_direction_bearings[i] - facing_deg, -180.0, 180.0)
		if absf(rel) > TAPE_HALF_WINDOW_DEG:
			label.visible = false
			if chip != null:
				chip.visible = false
			if tick != null:
				tick.visible = false
			continue
		label.visible = true
		var x: float = centre + _tape_offset_px(rel)
		var w: float = label.get_combined_minimum_size().x
		label.position = Vector2(x - w * 0.5, 0.0)
		# A visible bearing carries its chip and its tick, so one letter on
		# the tape still reads as an instrument instead of a stray glyph.
		if chip != null:
			chip.visible = true
			chip.position = Vector2(x - TAPE_CHIP_SIZE.x * 0.5, TAPE_ROW_TOP)
		if tick != null:
			tick.visible = true
			tick.position = Vector2(x - TICK_SIZE.x * 0.5, TAPE_ROW_TOP - TICK_SIZE.y - 2.0)

## Place the band and the readout from the strip's own rect. Both are derived
## from `_tape_width()` and this control's global origin, so a window class
## change moves them together instead of needing a second set of offsets.
func _layout_band() -> void:
	var tape_w: float = _tape_width()
	# The lead cell stands LEFT of the tape. On a narrow strip (800x450: the
	# tape is 640 wide in an 800 px bar, so 80 px stand on each side) the full
	# HEADING_LEAD hung the band 20 px and the readout 14 px OFF the canvas.
	# The lead never grows past the gutter the strip gives it, so the band and
	# the readout always sit inside the compass rect.
	var gutter: float = maxf((size.x - tape_w) * 0.5, 0.0)
	var lead: float = minf(HEADING_LEAD, gutter)
	var rect: Rect2 = CompassTape.band_rect(tape_w, TAPE_ROW_TOP, CompassTape.BAND_HEIGHT, lead)
	if _band != null:
		_band.size = rect.size
		# Both layers carry the identity transform (like the HUD's), so the
		# control's global origin plus a LOCAL rect is the band's position.
		_band.position = Vector2(global_position.x + size.x * 0.5 + rect.position.x,
			global_position.y + rect.position.y)
	if _heading != null:
		# INSIDE the band's own lead cell, in this control's local frame: the
		# band's local left is `(size.x - tape_w) * 0.5 - lead`.
		var left: float = gutter - lead + 6.0
		_heading.position = Vector2(left, TAPE_ROW_TOP - 2.0)


## The readout and its accessibility name. A name is written only when the
## words CHANGE: a per-frame property write would be the same churn the theme
## rules forbid on a per-frame theme override.
func _update_heading() -> void:
	var words: String = CompassTape.heading_text(rad_to_deg(_facing_bearing()))
	if _heading != null and _heading.text != words:
		_heading.text = words
	if words == _heading_text:
		return
	_heading_text = words
	UIStyles.apply_accessibility(self, "Heading %s" % words, "", Control.FOCUS_NONE)
	if _heading != null:
		UIStyles.apply_accessibility(_heading, "Heading %s" % words, "", Control.FOCUS_NONE)


func _on_waypoint_activated(player_id: String, waypoint_id: String) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		# THE MOST RECENT CHOICE WINS: activating a waypoint (beacon + tape)
		# drops a pin tracked before it, on every path -- the map's row
		# button, the service API, a quest auto-track.
		TrackedDestination.clear(player_id)
		show_compass()

func _on_waypoint_deactivated(player_id: String, _waypoint_id: String) -> void:
	if PlayerManager and str(PlayerManager.get_local_player_id()) == player_id:
		# Clearing the pin is the whole deactivation: the heading tape
		# stays up (hide_compass() is the caller's explicit choice).
		_clear_waypoint_indicators()
