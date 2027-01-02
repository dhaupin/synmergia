## WorldMap - the full-screen world map: a spinnable globe with waypoints.
##
## OPENED FROM: the minimap (left click / map button), the menu bar's
## "World Map" item (hotkey M), and the minimap context menu's "Open
## world map". All three land on toggle() / show_map().
##
## THE VIEW LAW (round-3 map rework):
##   - GLOBE is the default view: an orthographic disk of the visible
##     cap, centered on the player until the player spins it. Drag
##     spins (lat/lon), the wheel / +/- zoom (1x = a full hemisphere,
##     4x = a 22.5 deg cap), "Center on me" snaps back to the body.
##   - FLAT is the equirect chart, pan/zoom kept from the old map.
##   - Clicking the globe drops a waypoint (or activates the one you
##     clicked). The interaction is the SAME WaypointService law the
##     minimap ping uses: create -> activate -> beacon + compass tape.
##
## THE CHART LAW: every pixel is `TerrainGen` (height -> band colour).
## The chart is baked once and SHIPPED (WorldChart), so a normal open
## paints nothing and is instant; a seed with no shipped bake is
## generated row-chunked and cached on disk.
extends Control
class_name WorldMap

const UIStyles = preload("res://ui/components/ui_styles.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const WorldChart = preload("res://ui/components/world_chart.gd")
const Spherical = preload("res://core/frame/math/spherical.gd")
const WaypointIcon = preload("res://ui/components/waypoint_icon.gd")
## Quest objectives -> pins. ONE projection, shared with the minimap disk.
const QuestMapPins = preload("res://core/world/quest_map_pins.gd")
## Your own places (house plot) and the one gateway placement law.
const WorldAnchorPins = preload("res://core/world/world_anchor_pins.gd")
## Sky roads (updraft columns + ancient launchers) -> pins, shared with the disk.
const SkyRoadPins = preload("res://core/world/sky_road_pins.gd")
## The REGIONAL overlays: a territory is a planet-chart point (the atlas's
## own dir * radius frame) and a world boss is a live body.
const RegionPins = preload("res://core/world/region_pins.gd")
## THE ONE TARGET BOOK: what the compass follows after you tap a pin here.
const TrackedDestination = preload("res://core/world/tracked_destination.gd")
## Marker kinds this map paints (see _marker_color / _apply_marker_visibility).
const MARKER_QUEST: int = 3
## A territory's place on the globe (always shown: regional politics has no
## chip of its own and hiding it would make the overlay a lie).
const MARKER_TERRITORY: int = 22

## Emitted when a tap changes the tracked destination (marker id, tracking).
signal pin_tracked(marker_id: String, tracking: bool)

## Singleton (the minimap and the HUD find the open map through it).
static var instance: WorldMap

signal waypoint_clicked(position: Vector3)
signal map_clicked(position: Vector3)

const CHART_SIZE: int = WorldChart.SIZE
const FALLBACK_SIZE: int = WorldChart.FALLBACK_SIZE
## Fold resolutions: a live preview while the player spins, the full
## disk when the camera settles.
const GLOBE_FULL: int = 512
const GLOBE_PREVIEW: int = 160
const GLOBE_ROWS_PER_CHUNK: int = 16

const ZOOM_MIN: float = 1.0
## 4x = a 22.5 deg cap (~7,800 km across on the 20 km planet): the chart
## still holds up there, and the MINIMAP is the metre-scale instrument.
const ZOOM_MAX: float = 4.0
const ZOOM_STEP: float = 1.6
const WHEEL_STEP: float = 1.25
const SETTLE_SECONDS: float = 0.35
## A touch tap carries a few px of jitter; below this a press is a TAP
## (drop a waypoint), above it a SPIN. 6 px made an ordinary finger tap
## spin the globe instead of dropping the pin.
const DRAG_CLICK_PX: float = 10.0
const MARKER_HIT_PX: float = 12.0

const MARKER_WAYPOINT: int = 10
## A place you OWN (your house plot). Above the landmark range 10..17 so
## a future landmark kind cannot collide with it.
const MARKER_HOUSE: int = 18
## A sky road (updraft column or ancient launcher). Above the house kind
## for the same reason the house sits above the landmark range.
const MARKER_SKY: int = 19
## Bodies you know, by relation (the disk's crests, in THIS map's
## numbering). The HUD used to hand this map the disk's numbers with a
## hardcoded 1 for every player, so a guildmate drew as a stranger.
const MARKER_PARTY: int = 20
const MARKER_GUILD: int = 21
const MINIMAP_SIZE: Vector2 = Vector2(150, 150)
## The waypoint panel's authored place (top-left, under the title block).
## Its bottom edge is re-clamped on resize (see _fit_waypoint_panel) so the
## panel never runs under the bottom control bar on a short canvas.
const WAYPOINT_PANEL_LEFT: float = 16.0
const WAYPOINT_PANEL_TOP: float = 96.0
const WAYPOINT_PANEL_RIGHT: float = 372.0
const WAYPOINT_PANEL_BOTTOM: float = 364.0
const WAYPOINT_PANEL_MIN_H: float = 176.0
## Clearance kept between the waypoint panel and the top of the bottom bar.
const BAR_CLEARANCE: float = 8.0

## --- chart state (names kept for the pack-freshness probes) ----------
var _canvas_image: Image = null
var _canvas_texture: ImageTexture = null
var _generating: bool = false
var _chart_sig: String = ""
var _chart_source: String = ""
## True while the texture is the flat 32x32 placeholder, so the pane can say
## "not a map yet" and a chart that lands can clear that warning.
var _placeholder_active: bool = false
var _seed_bytes: PackedByteArray = PackedByteArray()
var _sea: float = 0.0
var _bake_size: int = WorldChart.FALLBACK_SIZE
var _status_gen: int = 0

## --- view state ------------------------------------------------------
var _minimap_mode: bool = true
var _globe_mode: bool = true
var _globe_lat: float = 0.0
var _globe_lon: float = 0.0
var _globe_zoom: float = 1.0
var _follow_player: bool = true
var _globe_image: Image = null
var _globe_texture: ImageTexture = null
var _globe_generating: bool = false
var _globe_gen: int = 0
var _globe_dirty: bool = false
var _globe_dirty_full: bool = false
var _globe_folded := Vector3(999.0, 0.0, 0.0)
var _flat_zoom: float = 1.0
var _flat_pan: Vector2 = Vector2.ZERO

## --- nodes -----------------------------------------------------------
var _map_view: Control
var _map_texture: TextureRect
var _marker_container: Control
var _player_marker: Panel
var _controls: Control
var _globe_toggle_btn: Button
## Layer chips are toggles too: a pressed chip fills with its accent, so a
## hidden layer reads as OFF instead of looking like a dead button.
var _home_btn: Button
var _sky_btn: Button
var _waypoint_btn: Button
var _zoom_label: Label
var _chart_label: Label
var _zone_label: Label
## The zone the header would show on its own, kept beside the seam line so a
## body that walks back into a region gets its name back without a re-load.
var _base_zone_name: String = "Zone"
var _gap_line: String = ""
var _waypoint_panel: PanelContainer
var _waypoint_list: VBoxContainer
var _waypoint_count: Label

## --- markers / input / bookkeeping -----------------------------------
var _entity_markers: Dictionary = {}
var _waypoints: Array = []
var _last_waypoint_hit: Dictionary = {}
var _dragging: bool = false
var _pan_dragging: bool = false
var _drag_moved: float = 0.0
var _player_lat: float = 999.0
var _player_lon: float = 0.0
var _player_pos: Vector3 = Vector3.ZERO
var _registered: bool = false

## Marker layer filters (kept from the old map; the waypoint layer has
## its own toggle on the map bar).
var _show_players: bool = true
var _show_npcs: bool = true
var _show_quests: bool = true
var _show_enemies: bool = true
var _show_waypoints: bool = true
var _show_home: bool = true
var _show_sky: bool = true

## THE PIN A11Y LAYER: a marker is drawn ink (a Panel), so a screen reader
## could hear its label and never activate it. One transparent, focusable
## Button per visible pin carries the same track verb a tap reaches -- the
## same proxy law WorldA11yLayer uses for world bodies, so the native tree
## and the pointer drive one code path.
var _pin_a11y: Control = null
var _pin_proxies: Dictionary = {}


func _ready() -> void:
	instance = self
	_setup_ui()
	_set_minimap_mode()
	_bind_zone_signals()
	_bind_waypoint_signals()
	# The map can be opened after quests were accepted, before the HUD's
	# poll next ticks: draw the book it can see right now.
	refresh_quest_pins()
	refresh_anchor_pins()
	refresh_region_pins()
	resized.connect(_on_resized)
	hide()


func _bind_zone_signals() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var zone_manager: Node = tree.root.get_node_or_null(NodePath("ZoneManager")) if tree and tree.root else null
	if zone_manager != null and zone_manager.has_signal("zone_loaded"):
		if not zone_manager.zone_loaded.is_connected(_on_zone_loaded):
			zone_manager.zone_loaded.connect(_on_zone_loaded)


func _on_zone_loaded(zone_data) -> void:
	sync_landmark_markers()
	if zone_data:
		_apply_zone_record(zone_data)


## Paint one zone record on the pill: the territory service may rename the
## zone, so both the signal path and the open-time seed read it here.
func _apply_zone_record(zone_data) -> void:
	if zone_data == null:
		return
	var zone_name: String = str(zone_data.display_name) if "display_name" in zone_data else "Zone"
	var zone_id: String = str(zone_data.id) if "id" in zone_data else ""
	var territory_service := _territory_service()
	if territory_service and zone_id != "":
		zone_name = territory_service.zone_label(zone_id, zone_name)
	set_zone_name(zone_name)


## Zone registration can run before the HUD builds this pane, so the map seed
## reads the local body's live zone when it opens instead of waiting for a
## zone_loaded signal that already passed. The pill stays "Zone" otherwise.
func _seed_zone_from_body() -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var pm: Node = (ml as SceneTree).root.get_node_or_null(NodePath("PlayerManager"))
	var zm := _zone_manager()
	if pm == null or zm == null or not zm.has_method("get_entity_zone"):
		return
	var body: Variant = pm.get("local_player")
	if body == null or not is_instance_valid(body):
		return
	var zone_data: Variant = zm.call("get_entity_zone", body)
	if zone_data != null:
		_apply_zone_record(zone_data)


func _territory_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("TerritoryService"))


func _zone_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("ZoneManager"))


## ============================================================================
## UI
## ============================================================================

func _setup_ui() -> void:
	name = "WorldMap"

	var container := Control.new()
	container.name = "Container"
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(container)

	var backdrop := ColorRect.new()
	backdrop.name = "MapBackdrop"
	backdrop.color = UIStyles.COLORS.background_dark
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(backdrop)

	_map_view = Control.new()
	_map_view.name = "MapView"
	_map_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(_map_view)

	_map_texture = TextureRect.new()
	_map_texture.name = "MapTexture"
	_map_texture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_map_texture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_map_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_view.add_child(_map_texture)

	_marker_container = Control.new()
	_marker_container.name = "MarkerContainer"
	_marker_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_view.add_child(_marker_container)

	_pin_a11y = Control.new()
	_pin_a11y.name = "PinA11yLayer"
	_pin_a11y.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pin_a11y.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_view.add_child(_pin_a11y)

	_player_marker = _create_marker("Player", UIStyles.COLORS.accent_gold)
	_player_marker.custom_minimum_size = Vector2(12, 12)
	_player_marker.size = Vector2(12, 12)
	_marker_container.add_child(_player_marker)

	_zone_label = Label.new()
	_zone_label.name = "ZoneName"
	_zone_label.text = "Zone"
	_zone_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	# A centred band above the bottom control bar (the bar owns 88 px at the
	# foot of the frame). The old zero-width rect resolved to the screen's
	# bottom-right corner (measured at 1280x720: position (640, 720), below
	# the frame), so the zone name never showed and a long seam line ran off
	# the right edge. Explicit offsets make the band real and centred.
	# A pill-shaped band, not a bare 800 px line: map pin labels under it
	# showed through the zone name and the two texts overlapped at 1280x720.
	_zone_label.offset_left = -240
	_zone_label.offset_right = 240
	_zone_label.offset_top = -128
	_zone_label.offset_bottom = -98
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zone_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_zone_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_zone_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	_zone_label.add_theme_stylebox_override("normal", UIStyles.create_overlay_button_style(UIStyles.COLORS.border, 1, "round", "xs"))
	container.add_child(_zone_label)

	_controls = Control.new()
	_controls.name = "Controls"
	_controls.set_anchors_preset(Control.PRESET_FULL_RECT)
	_controls.visible = false
	container.add_child(_controls)

	_setup_map_bar()
	_setup_waypoint_panel()


## Title, hint, chart status, the bottom control bar and the close stop.
func _setup_map_bar() -> void:
	var title_lbl := Label.new()
	title_lbl.name = "MapTitle"
	title_lbl.text = "World Map"
	title_lbl.position = Vector2(16, 12)
	UIStyles.apply_panel_title(title_lbl)
	title_lbl.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	title_lbl.add_theme_constant_override("outline_size", 4)
	_controls.add_child(title_lbl)

	# The helper line is metadata: the CaptionLabel variation owns its rung
	# and muted ink. The shadow outline stays so it reads over bright terrain.
	var hint_lbl := Label.new()
	hint_lbl.name = "MapHint"
	hint_lbl.text = "Drag to spin - wheel / +- to zoom - click to drop a waypoint - M or Esc closes"
	hint_lbl.position = Vector2(16, 40)
	hint_lbl.theme_type_variation = "CaptionLabel"
	hint_lbl.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	hint_lbl.add_theme_constant_override("outline_size", 3)
	_controls.add_child(hint_lbl)

	_chart_label = Label.new()
	_chart_label.name = "ChartStatus"
	_chart_label.text = ""
	_chart_label.position = Vector2(16, 64)
	_chart_label.theme_type_variation = "CaptionLabel"
	_chart_label.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	_chart_label.add_theme_constant_override("outline_size", 3)
	_chart_label.visible = false
	_controls.add_child(_chart_label)

	# Bottom bar: zoom, recenter, view toggle, waypoint panel.
	var bar := HBoxContainer.new()
	bar.name = "MapBar"
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	# 540 px, not 520: the eighth stop (the sky layer) needs the room, and
	# an HBox that outgrows its rect silently widens off-centre instead.
	bar.offset_left = -270
	bar.offset_right = 270
	# 48 px tall: the chips are a finger's 44 px floor, so a 24 px bar let
	# them overflow past the frame's bottom edge. Lifted 16 px so the chat
	# dock (layer 20) does not cover the left end of the bar.
	bar.offset_top = -88
	bar.offset_bottom = -40
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", UIStyles.space("sm"))
	_controls.add_child(bar)

	var zoom_out := _bar_chip("Zoom out", "-", UIStyles.COLORS.text_secondary)
	zoom_out.pressed.connect(_on_zoom_out)
	bar.add_child(zoom_out)

	_zoom_label = Label.new()
	_zoom_label.name = "ZoomLabel"
	_zoom_label.text = "1.0x"
	_zoom_label.custom_minimum_size = Vector2(48, 0)
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zoom_label.theme_type_variation = "CaptionLabel"
	_zoom_label.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	_zoom_label.add_theme_constant_override("outline_size", 3)
	bar.add_child(_zoom_label)

	var zoom_in := _bar_chip("Zoom in", "+", UIStyles.COLORS.text_secondary)
	zoom_in.pressed.connect(_on_zoom_in)
	bar.add_child(zoom_in)

	var center_btn := _bar_chip("Center the map on your body", "Center on me", UIStyles.COLORS.accent_gold)
	center_btn.pressed.connect(center_on_player)
	bar.add_child(center_btn)

	_globe_toggle_btn = _bar_chip("Switch between globe and flat chart", "Flat", UIStyles.COLORS.info)
	_globe_toggle_btn.pressed.connect(_toggle_globe_mode)
	bar.add_child(_globe_toggle_btn)

	_waypoint_btn = _bar_chip("Show or hide the waypoint list", "Waypoints", UIStyles.COLORS.success, true)
	_waypoint_btn.pressed.connect(_toggle_waypoint_panel)
	bar.add_child(_waypoint_btn)

	# Home layer. A one-glyph stop: the bar is 520 px and already holds
	# six chips, so a word here would push the row past its own rect.
	_home_btn = _bar_chip("Show or hide your house plot", "H", _marker_color(MARKER_HOUSE, Color.TRANSPARENT), true)
	_home_btn.button_pressed = _show_home
	_home_btn.pressed.connect(toggle_home)
	bar.add_child(_home_btn)

	# Sky-road layer. Another one-glyph stop for the same reason: the bar
	# has no room for a word, and an updraft column is a place, not a label.
	_sky_btn = _bar_chip("Show or hide updraft columns and ancient launchers", "S", _marker_color(MARKER_SKY, Color.TRANSPARENT), true)
	_sky_btn.button_pressed = _show_sky
	_sky_btn.pressed.connect(toggle_sky)
	bar.add_child(_sky_btn)

	# Close: below the web shell's EDIT chip so it is always tappable. The
	# stop wears the bar's overlay chip family at the finger floor (44 px),
	# not the stock button box it used to draw.
	var close_btn := Button.new()
	close_btn.name = "CloseButton"
	close_btn.text = "X"
	close_btn.focus_mode = Control.FOCUS_ALL
	close_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close_btn.offset_left = -56
	close_btn.offset_top = 62
	close_btn.offset_right = -10
	close_btn.offset_bottom = 106
	UIStyles.apply_overlay_button(close_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	close_btn.pressed.connect(_on_close_pressed)
	UIStyles.apply_accessibility(close_btn, "Close world map", "Returns to the game")
	_controls.add_child(close_btn)


func _bar_chip(tooltip: String, text: String, accent: Color, toggle: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.tooltip_text = tooltip
	btn.focus_mode = Control.FOCUS_ALL
	btn.toggle_mode = toggle
	# Every chip meets the finger floor (44 px at 1280x720): the 48 px bar
	# was authored around exactly that height.
	btn.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	UIStyles.apply_overlay_button(btn, accent, 1, "sm", "md")
	# A glyph stop ("+", "-") cannot announce itself: the accessible
	# name is the tooltip's words, not the glyph (panel-a11y gate).
	UIStyles.apply_accessibility(btn, tooltip, tooltip)
	return btn


func _setup_waypoint_panel() -> void:
	_waypoint_panel = PanelContainer.new()
	_waypoint_panel.name = "WaypointPanel"
	_waypoint_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# 356 px wide and 268 px tall: the old 256 px plate could not hold a
	# waypoint row (measured at 1280x720: the rows were 281-371 px wide and
	# drew their Track and X stops outside the panel, over the map).
	_waypoint_panel.offset_left = WAYPOINT_PANEL_LEFT
	_waypoint_panel.offset_top = WAYPOINT_PANEL_TOP
	_waypoint_panel.offset_right = WAYPOINT_PANEL_RIGHT
	_waypoint_panel.offset_bottom = WAYPOINT_PANEL_BOTTOM
	_waypoint_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "md", "md"))
	_controls.add_child(_waypoint_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	_waypoint_panel.add_child(vbox)

	_waypoint_count = Label.new()
	_waypoint_count.name = "WaypointTitle"
	_waypoint_count.text = "Waypoints"
	UIStyles.apply_panel_title(_waypoint_count)
	vbox.add_child(_waypoint_count)

	# The rows ride ONE drag-scroll body (the shared law), so a long list
	# scrolls by wheel, finger or pointer drag instead of growing the panel.
	var scroll: ScrollContainer = DragScroll.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 4)
	vbox.add_child(scroll)

	_waypoint_list = VBoxContainer.new()
	_waypoint_list.name = "WaypointList"
	_waypoint_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_waypoint_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	scroll.set_content(_waypoint_list)

	var hint := Label.new()
	hint.name = "WaypointHint"
	hint.text = "Click the map to drop a waypoint here."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.theme_type_variation = "CaptionLabel"
	vbox.add_child(hint)
	# The panel exists now, so the toggle chip can show its real state.
	if _waypoint_btn != null:
		_waypoint_btn.set_pressed_no_signal(_waypoint_panel.visible)


## Two pins can stand on one ground (the capital strand carries two
## territories). The DOT stays exactly where the project put it -- moving it
## would be a second, fake projection -- but two labels on one line are
## unreadable, so the labels fan by a fixed step, ordered by marker id.
## A lone pin keeps the authored offset.
const LABEL_BASE: Vector2 = Vector2(12, -6)
const LABEL_STEP_PX: float = 13.0
## Screen cells this wide are treated as "the same place" for the fan.
const LABEL_CELL_PX: float = 14.0
## The bottom control bar owns the band from 88 px above the foot (48 px
## tall). A pin label stays above that band and clear of the chat dock, so
## it never draws under the bar.
const BAR_FOOT_OFFSET: float = 88.0
const LABEL_BAR_GAP: float = 6.0
const LABEL_FRAME_PAD: float = 4.0
## The Zone pill band above the bottom bar (offset_top -128, offset_bottom
## -98). Pin labels stay above its top edge instead of peeking out below it.
const ZONE_PILL_TOP_OFFSET: float = 128.0


## A dot/label that actually DRAWS: the old marker was a bare Control
## with a "panel" stylebox override -- Control has no panel item, so
## every full-map marker (and the player dot) rendered as nothing.
func _create_marker(marker_name: String, color: Color) -> Panel:
	var marker := Panel.new()
	marker.name = marker_name
	marker.custom_minimum_size = Vector2(8, 8)
	# A bare Panel child of a Control is sized 0x0: the size has to be
	# SET or the dot is invisible even though its stylebox exists.
	marker.size = marker.custom_minimum_size
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_theme_stylebox_override("panel", UIStyles.create_solid_style(color, "round"))
	return marker


func _set_minimap_mode() -> void:
	_minimap_mode = true
	z_index = 0
	custom_minimum_size = MINIMAP_SIZE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -160
	offset_top = 60
	offset_right = -10
	offset_bottom = 210
	if _controls != null:
		_controls.visible = false
	# A minimized map is not on screen: its proxies leave the a11y tree.
	_sync_pin_proxies()


func _set_fullmap_mode() -> void:
	_minimap_mode = false
	# Above every HUD sibling (menu bar, compass, self frame, chat, minimap):
	# the full map is a full-screen surface, not a plate under the HUD.
	z_index = 600
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0
	offset_top = 0
	offset_right = 0
	offset_bottom = 0
	custom_minimum_size = Vector2.ZERO
	if _controls != null:
		_controls.visible = true


## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> WorldMap:
	return instance


func toggle() -> void:
	if visible:
		minimize_to_minimap()
	else:
		expand_to_fullscreen()


func show_map() -> void:
	sync_landmark_markers()
	expand_to_fullscreen()


## Open the map looking at a world position (the minimap context menu's
## "Open world map"). `position` is a world-space surface point.
func show_position(position: Vector3) -> void:
	if position.length_squared() > 1.0:
		var ll: Vector2 = Spherical.cartesian_to_spherical(position, _world_radius())
		_globe_lat = clampf(ll.x, -85.0, 85.0)
		_globe_lon = wrapf(ll.y, -180.0, 180.0)
		_follow_player = false
		_globe_folded = Vector3(999.0, 0.0, 0.0)
	expand_to_fullscreen()


func hide_map() -> void:
	hide()


func expand_to_fullscreen() -> void:
	_set_fullmap_mode()
	_ensure_camera()
	_ensure_chart()
	_seed_zone_from_body()
	_refresh_views()
	_refresh_waypoint_list()
	_register_with_menu_manager(true)
	_set_touch_hud_yield(true)
	_set_chat_yield(true)
	show()


func minimize_to_minimap() -> void:
	_set_minimap_mode()
	_register_with_menu_manager(false)
	_set_touch_hud_yield(false)
	_set_chat_yield(false)
	hide()


## The back gesture / MenuManager funnel calls close_modal() on
## interaction-stack entries; the map must fold back, not be freed.
func close_modal() -> void:
	minimize_to_minimap()


func is_minimap() -> bool:
	return _minimap_mode


func is_globe_view() -> bool:
	return _globe_mode


func set_zone_name(zone_name: String) -> void:
	_base_zone_name = zone_name
	_apply_zone_line()


## THE SEAM LINE. A body between zones used to have a blank map: no zone
## loaded, so the header kept the last name it heard. The seam law already
## recorded the decision (`ZoneManager.seam_gap_report`), so the map reads
## that record instead of deriving a second answer -- and the line is the
## refusal's own words when the fallback could not adopt the body.
static func gap_line(report: Dictionary) -> String:
	if report.is_empty():
		return ""
	if bool(report.get("within_reach", false)):
		return "Between zones -- nearest seat '%s' is %.1f m away (within %.0f m)" % [
			str(report.get("zone", "")), float(report.get("distance", 0.0)),
			float(report.get("reach", 0.0))]
	return "Between zones -- %s" % str(report.get("refusal", "no zone holds this body"))


func set_gap_report(report: Dictionary) -> void:
	_gap_line = gap_line(report)
	_apply_zone_line()


## Ask the seam law where the local body stands and show what it says. An
## empty report (a zone region holds the body) restores the zone's name.
func refresh_gap_line(player_id: String = "") -> void:
	var pid := player_id if player_id != "" else _local_player_id()
	var zm = _zone_manager()
	if zm == null or pid == "" or not zm.has_method("seam_gap_report"):
		set_gap_report({})
		return
	set_gap_report(zm.seam_gap_report(pid))


## The text a player reads under the map (zone name, or the seam line).
func zone_line() -> String:
	return "" if _zone_label == null else _zone_label.text


func _apply_zone_line() -> void:
	if _zone_label == null:
		return
	_zone_label.text = _gap_line if _gap_line != "" else _base_zone_name


## The globe follows the body until the player spins it away.
func set_player_position(world_pos: Vector3) -> void:
	_player_pos = world_pos
	var ll: Vector2 = Spherical.cartesian_to_spherical(world_pos, _world_radius())
	_player_lat = ll.x
	_player_lon = ll.y
	if _follow_player and _globe_mode and not _minimap_mode:
		if absf(ll.x - _globe_lat) > 0.25 or absf(wrapf(ll.y - _globe_lon, -180.0, 180.0)) > 0.25:
			_globe_lat = clampf(ll.x, -85.0, 85.0)
			_globe_lon = wrapf(ll.y, -180.0, 180.0)
			_request_globe_fold(false)
	if not _minimap_mode:
		_position_player_marker()
		_position_entity_markers()
		refresh_gap_line()


## The globe truth line's lat/lon feed (2 Hz). The dot rides THIS in both
## views; the camera only follows it while `_follow_player` holds.
func set_player_lat_lon(lat: float, lon: float) -> void:
	_player_lat = lat
	_player_lon = lon
	_player_pos = Vector3.ZERO
	if _follow_player and _globe_mode:
		_globe_lat = clampf(lat, -85.0, 85.0)
		_globe_lon = wrapf(lon, -180.0, 180.0)
	if not _minimap_mode:
		_position_player_marker()
		_position_entity_markers()


## The ONE lat/lon -> UV convention shared by the chart and the marker:
## u grows EAST from lon -180; v grows SOUTH from lat +90 (row 0 is the
## north pole).
static func lat_lon_to_uv(lat: float, lon: float) -> Vector2:
	return Vector2((lon + 180.0) / 360.0, (90.0 - lat) / 180.0)


## THE PROJECTION DOOR. A world point -> the pixel the CURRENT view draws it
## at (and whether it is on the visible cap). The player dot, every marker and
## a test read this one answer, so a surface cannot project a body twice.
func project_world(world_pos: Vector3) -> Dictionary:
	if _globe_mode:
		return _globe_project(world_pos)
	var ll: Vector2 = Spherical.cartesian_to_spherical(world_pos, _world_radius())
	return {"visible": true, "pos": _flat_pixel(ll.x, ll.y)}


## THE MAP'S ZONES, from the ONE seat door (`ZoneManager.zone_seat`). The
## sync used to read `bind_point` directly, which silently drops any zone whose
## seat is DERIVED (a zone with no bind point seats on the centroid of its
## spawn points, and the seam law resolves it that way). Every authored zone
## binds its seat today, so this is a guard as much as a fix -- but a second
## derivation is exactly how the map and the seam fallback drift apart. A zone
## with no seat at all (no bind point, no spawns, and the origin every zone
## shares as its centre) is UNPLACED and draws nothing, which is honest.
func zone_pins() -> Array:
	var pins: Array = []
	var zm = _zone_manager()
	if zm == null or not zm.has_method("get_all_zones"):
		return pins
	for zone in zm.get_all_zones():
		if zone == null:
			continue
		var zid := str(zone.get("id"))
		if zid == "":
			continue
		var is_instanced_v: Variant = zone.get("is_instanced")
		var pvp_mode_v: Variant = zone.get("pvp_mode")
		if (is_instanced_v != null and bool(is_instanced_v)) \
				or (pvp_mode_v != null and int(pvp_mode_v) != 0):
			continue
		var seat: Vector3 = Vector3.ZERO
		if zm.has_method("zone_seat"):
			seat = zm.call("zone_seat", zone)
		elif "bind_point" in zone:
			seat = zone.bind_point
		if seat.is_zero_approx():
			continue
		var pin_name := str(zone.get("display_name"))
		if pin_name == "":
			pin_name = "Zone"
		pins.append({"id": zid, "name": pin_name, "position": seat})
	pins.sort_custom(func(a, b): return str((a as Dictionary).get("id", "")) < str((b as Dictionary).get("id", "")))
	return pins


## ============================================================================
## THE CHART (baked, cached, or generated once per seed)
## ============================================================================

func _ensure_chart() -> void:
	if _canvas_texture != null or _generating:
		return
	_seed_bytes = TerrainGen.world_seed_bytes()
	_sea = TerrainGen.sea_level(_seed_bytes)
	# 1. The shipped chart (what every player normally loads: a file read).
	_chart_sig = WorldChart.signature(_seed_bytes, CHART_SIZE)
	var src := {}
	var baked: Image = WorldChart.load_chart(_chart_sig, CHART_SIZE, src)
	if baked != null:
		_bake_size = CHART_SIZE
		_chart_source = str(src.get("source", "baked"))
		_install_chart(baked)
		_set_status("Chart: %s (instant)" % _chart_source, true, 2.5)
		return
	# 2. A seed with no shipped chart: a cached cheaper bake. The coarse
	#    size is a deliberate cost choice -- a terrain sample is ~135 us.
	_bake_size = FALLBACK_SIZE
	_chart_sig = WorldChart.signature(_seed_bytes, _bake_size)
	var cached: Image = WorldChart.load_chart(_chart_sig, _bake_size, src)
	if cached != null:
		_chart_source = str(src.get("source", "cache"))
		_install_chart(cached)
		_set_status("Chart: %s (instant)" % _chart_source, true, 2.5)
		return
	if _seed_bytes.size() == 0:
		_install_fallback()
		return
	# 3. Bake it now, row-chunked, and cache the result so the next open
	#    is a file read.
	_generating = true
	_install_placeholder()
	_set_status("Charting the world... 0%", true)
	_run_chart_bake()


func _run_chart_bake() -> void:
	var img := Image.create(_bake_size, _bake_size, false, Image.FORMAT_RGB8)
	# RGB8 zeroes are OPAQUE BLACK. Start from the placeholder's deep ocean so
	# an un-baked row can never read as a black hole in the map.
	img.fill(Color(0.07, 0.20, 0.30))
	_canvas_image = img
	await WorldChart.build(get_tree(), _seed_bytes, _bake_size, _on_chart_chunk, img)
	_generating = false
	if img.is_empty():
		_install_fallback()
		return
	_install_chart(img)
	_chart_source = "generated"
	if WorldChart.store_cache(img, _chart_sig):
		_chart_source = "generated + cached"
	_set_status("Chart ready (%s)" % _chart_source, true, 2.5)


func _on_chart_chunk(row: int, size: int) -> void:
	_set_status("Charting the world... %d%%" % int(100.0 * float(row) / float(size)), true)
	# Fill the flat view in live (a globe fold would read a partial chart,
	# so it waits for the finished image).
	if _globe_mode or _minimap_mode or _map_texture == null or _canvas_image == null:
		return
	if row % (WorldChart.ROWS_PER_CHUNK * 4) != 0:
		return
	_canvas_texture = ImageTexture.create_from_image(_canvas_image)
	_map_texture.texture = _canvas_texture


func _install_placeholder() -> void:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	img.fill(Color(0.07, 0.20, 0.30))
	# The map is NOT a map while this fill stands: a reader (and a retry) has to
	# be able to tell, and a chart that lands afterwards must clear the warning
	# the failed bake left up.
	_placeholder_active = true
	_canvas_image = null
	_canvas_texture = ImageTexture.create_from_image(img)
	if _map_texture != null:
		_map_texture.texture = _canvas_texture


func _install_fallback() -> void:
	_generating = false
	_install_placeholder()
	_chart_source = "fallback"
	# NO hide timer. A failed bake leaves the 32x32 flat fill in place, and a
	# flat blue square looks exactly like a map of open sea: hiding the word
	# that says it is unavailable would turn a placeholder into a lie after
	# four seconds. The label stays while the map is not a map.
	_set_status("Chart unavailable: terrain law did not answer", true)
	var glw := _glog()
	if glw:
		glw.warn("WorldMap: chart unavailable for seed tag %s" % WorldChart.seed_tag(_seed_bytes))


func _install_chart(img: Image) -> void:
	var was_placeholder: bool = _placeholder_active
	_placeholder_active = false
	_canvas_image = img
	_canvas_texture = ImageTexture.create_from_image(img)
	_sea = TerrainGen.sea_level(_seed_bytes)
	if _map_texture == null:
		return
	if _globe_mode:
		_request_globe_fold(true)
	else:
		_map_texture.texture = _canvas_texture
		_refresh_views()
	# A real chart supersedes the placeholder's warning. Without this, a bake
	# that succeeds AFTER a failed one kept the "unavailable" label up over a
	# map that was in fact ready.
	if was_placeholder:
		_set_status("Chart ready", true, 2.5)


func _set_status(text: String, visible_now: bool, hide_after: float = -1.0) -> void:
	if _chart_label == null:
		return
	_chart_label.text = text
	_chart_label.visible = visible_now
	if hide_after <= 0.0:
		return
	_status_gen += 1
	var gen: int = _status_gen
	await get_tree().create_timer(hide_after).timeout
	if gen == _status_gen and _chart_label != null:
		_chart_label.visible = false


## The palette seam the probes read: the chart, the globe detail pass and
## the minimap radar all resolve their colours through the terrain law.
func _canvas_color(h: float, sea: float) -> Color:
	return TerrainGen.map_color(h, sea)


## ============================================================================
## CAMERA / GEOMETRY
## ============================================================================

func _theta_max(zoom: float) -> float:
	return deg_to_rad(90.0) / maxf(zoom, 0.0001)


## Center-on-player law: a body fix wins; an unset body keeps the map at
## the equator/prime meridian (never a garbage center).
func _player_lat_lon() -> Vector2:
	if _player_lat <= 90.0:
		return Vector2(_player_lat, _player_lon)
	if _player_pos.length_squared() > 1.0:
		return Spherical.cartesian_to_spherical(_player_pos, _world_radius())
	return Vector2.ZERO


func _ensure_camera() -> void:
	if _follow_player:
		var ll := _player_lat_lon()
		_globe_lat = clampf(ll.x, -85.0, 85.0)
		_globe_lon = wrapf(ll.y, -180.0, 180.0)
	_update_zoom_label()


## [n, east, up] for a view centered at (lat, lon). `east` is +lon and
## `up` is north, so a bearing on the disk is a true bearing.
func _basis_for(lat: float, lon: float) -> Array[Vector3]:
	var lat_r: float = deg_to_rad(lat)
	var lon_r: float = deg_to_rad(lon)
	var n := Vector3(cos(lat_r) * cos(lon_r), sin(lat_r), cos(lat_r) * sin(lon_r))
	var e := Vector3(-sin(lon_r), 0.0, cos(lon_r))
	var up := e.cross(n).normalized()
	var out: Array[Vector3] = [n, e, up]
	return out


## The drawn (square, letterboxed) rect of the map canvas.
func _drawn_rect() -> Rect2:
	var vp := size
	var drawn: float = minf(vp.x, vp.y)
	return Rect2((vp.x - drawn) * 0.5, (vp.y - drawn) * 0.5, drawn, drawn)


## Flat-mode transform: the texture AND every marker about the drawn
## center, so the dot can never disagree with the coast under it.
func _view_point(base: Vector2) -> Vector2:
	var r := _drawn_rect()
	var c := r.position + r.size * 0.5
	return c + (base - c) * _flat_zoom + _flat_pan


func _apply_flat_transform() -> void:
	if _map_texture == null:
		return
	if _globe_mode:
		_map_texture.scale = Vector2.ONE
		_map_texture.position = Vector2.ZERO
		return
	var r := _drawn_rect()
	_map_texture.pivot_offset = r.position + r.size * 0.5
	_map_texture.scale = Vector2(_flat_zoom, _flat_zoom)
	_map_texture.position = _flat_pan


func _clamp_pan() -> void:
	var overflow := size * maxf(0.0, _flat_zoom - 1.0) * 0.5
	_flat_pan.x = clampf(_flat_pan.x, -overflow.x, overflow.x)
	_flat_pan.y = clampf(_flat_pan.y, -overflow.y, overflow.y)


## World radius the click law lands on: the body's own distance when we
## have one (correct under a floating-origin rebase), else the frame law.
func _world_radius() -> float:
	if _player_pos.length() > 1.0:
		return _player_pos.length()
	return Spherical.PLANET_RADIUS_METERS


## World position -> screen point on the globe disk. Markers past the
## limb are hidden; markers outside the zoomed cap clamp to the rim so
## their direction still reads.
func _globe_project(world_pos: Vector3) -> Dictionary:
	if world_pos.length_squared() < 1.0:
		return {"visible": false, "pos": Vector2.ZERO}
	var dir: Vector3 = world_pos.normalized()
	var basis := _basis_for(_globe_lat, _globe_lon)
	var n: Vector3 = basis[0]
	var e: Vector3 = basis[1]
	var up: Vector3 = basis[2]
	var cos_t: float = dir.dot(n)
	if cos_t <= 0.0:
		return {"visible": false, "pos": Vector2.ZERO}
	var tangent: Vector3 = dir - n * cos_t
	var sin_t: float = tangent.length()
	var sin_max: float = maxf(sin(_theta_max(_globe_zoom)), 0.000001)
	var dx: float = 0.0
	var dy: float = 0.0
	var rim: bool = false
	if sin_t > 0.000001:
		var r: float = sin_t / sin_max
		dx = (tangent.dot(e) / sin_t) * r
		dy = (tangent.dot(up) / sin_t) * r
		var mag: float = sqrt(dx * dx + dy * dy)
		if mag > 1.0:
			dx /= mag
			dy /= mag
			rim = true
	var rect := _drawn_rect()
	var center: Vector2 = rect.position + rect.size * 0.5
	var pos := center + Vector2(dx, -dy) * (rect.size.x * 0.5)
	return {"visible": true, "pos": pos, "rim": rim}


## Screen point -> unit direction on the visible cap (the exact inverse
## of `_globe_project`). Outside the disk returns ZERO.
func _globe_screen_to_dir(screen_pos: Vector2) -> Vector3:
	var rect := _drawn_rect()
	if rect.size.x <= 1.0:
		return Vector3.ZERO
	var center: Vector2 = rect.position + rect.size * 0.5
	var half: float = rect.size.x * 0.5
	var dx: float = (screen_pos.x - center.x) / half
	var dy: float = -(screen_pos.y - center.y) / half
	var r: float = sqrt(dx * dx + dy * dy)
	if r > 1.0:
		return Vector3.ZERO
	var basis := _basis_for(_globe_lat, _globe_lon)
	if r < 0.0001:
		return basis[0]
	var sin_max: float = sin(_theta_max(_globe_zoom))
	var sin_t: float = r * sin_max
	var cos_t: float = sqrt(maxf(0.0, 1.0 - sin_t * sin_t))
	var dir: Vector3 = basis[0] * cos_t + (basis[1] * dx + basis[2] * dy) * (sin_t / r)
	return dir.normalized()


## Screen point -> normalised chart UV in flat mode (-1 when off canvas).
func _flat_uv_from_screen(screen_pos: Vector2) -> Vector2:
	var rect := _drawn_rect()
	if rect.size.x <= 1.0:
		return Vector2(-1.0, -1.0)
	var center: Vector2 = rect.position + rect.size * 0.5
	var base: Vector2 = center + (screen_pos - center - _flat_pan) / maxf(_flat_zoom, 0.0001)
	if not rect.has_point(base):
		return Vector2(-1.0, -1.0)
	return Vector2((base.x - rect.position.x) / rect.size.x, (base.y - rect.position.y) / rect.size.y)


## ============================================================================
## GLOBE FOLD (orthographic cap off the chart, detail pass when zoomed)
## ============================================================================

func _request_globe_fold(full: bool) -> void:
	if not _globe_mode or _canvas_image == null or _map_texture == null:
		return
	# A runtime chart bake fills an RGB8 image row by row. Folding it before
	# the last row lands samples the un-baked rows, which RGB8 zeroes render
	# as opaque BLACK. Wait for _install_chart to request the finished fold.
	if _generating or _placeholder_active:
		return
	if _globe_generating:
		_globe_dirty = true
		_globe_dirty_full = _globe_dirty_full or full
		return
	_globe_gen += 1
	_globe_generating = true
	_globe_dirty = false
	_globe_dirty_full = false
	_fold_globe(full, _globe_gen, _globe_lat, _globe_lon, _globe_zoom)


## Paint rows [row_start, row_end) of the orthographic cap into `img`.
## Shared by the synchronous preview and the chunked full-resolution fold so
## both run the ONE projection/palette law.
func _fold_globe_rows(img: Image, px: int, row_start: int, row_end: int,
		c_lat: float, c_lon: float, zoom: float) -> void:
	var basis := _basis_for(c_lat, c_lon)
	var n: Vector3 = basis[0]
	var e: Vector3 = basis[1]
	var up: Vector3 = basis[2]
	var sin_max: float = sin(_theta_max(zoom))
	var half: float = float(px) * 0.5
	for py in range(row_start, row_end):
		var dy: float = (half - (float(py) + 0.5)) / half
		for pxi in range(px):
			var dx: float = ((float(pxi) + 0.5) - half) / half
			var r2: float = dx * dx + dy * dy
			if r2 > 1.0:
				img.set_pixel(pxi, py, Color.TRANSPARENT)
				continue
			var r: float = sqrt(r2)
			var sin_t: float = r * sin_max
			var cos_t: float = sqrt(maxf(0.0, 1.0 - sin_t * sin_t))
			var d: Vector3 = n
			if r > 0.0001:
				d = (n * cos_t + (e * dx + up * dy) * (sin_t / r)).normalized()
			var lat: float = rad_to_deg(asin(clampf(d.y, -1.0, 1.0)))
			var lon: float = rad_to_deg(atan2(d.z, d.x))
			var col: Color = WorldChart.sample(_canvas_image, (lon + 180.0) / 360.0, (90.0 - lat) / 180.0)
			# Limb shading reads the disk as a sphere, not a sticker.
			var shade: float = 0.55 + 0.45 * cos_t
			img.set_pixel(pxi, py, Color(col.r * shade, col.g * shade, col.b * shade, 1.0))


## A complete, cheap disk built in one call. It is committed as one texture so
## the map never shows a half-painted (transparent or black) disk while the
## full-resolution fold walks its rows across frames.
func _render_globe_image(px: int, c_lat: float, c_lon: float, zoom: float) -> Image:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	_fold_globe_rows(img, px, 0, px, c_lat, c_lon, zoom)
	return img


func _commit_globe_image(img: Image) -> void:
	_globe_image = img
	_globe_texture = ImageTexture.create_from_image(img)
	_map_texture.texture = _globe_texture
	_position_player_marker()
	_position_entity_markers()


func _fold_globe(full: bool, gen: int, c_lat: float, c_lon: float, zoom: float) -> void:
	if not full:
		# Preview folds are synchronous: one complete 160 px disk paints at
		# once, so spinning zooms stay readable on a slow (software WebGL) host.
		_commit_globe_image(_render_globe_image(GLOBE_PREVIEW, c_lat, c_lon, zoom))
		_globe_generating = false
		_globe_folded = Vector3(c_lat, c_lon, zoom)
		if _globe_dirty or absf(c_lat - _globe_lat) > 0.001 or absf(c_lon - _globe_lon) > 0.001 \
				or absf(zoom - _globe_zoom) > 0.001:
			_request_globe_fold(_globe_dirty_full)
		return
	# Full fold: show a complete preview first, then build the 512 px disk into
	# a private image and swap it in ONLY once every row is painted.
	var current := Vector3(c_lat, c_lon, zoom)
	if _globe_texture == null or _globe_folded.distance_to(current) > 0.001:
		var preview := _render_globe_image(GLOBE_PREVIEW, c_lat, c_lon, zoom)
		if gen != _globe_gen or not is_inside_tree():
			_globe_generating = false
			return
		_commit_globe_image(preview)
	var px: int = GLOBE_FULL
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var row: int = 0
	while row < px:
		var last: int = mini(row + GLOBE_ROWS_PER_CHUNK, px)
		_fold_globe_rows(img, px, row, last, c_lat, c_lon, zoom)
		row = last
		if gen != _globe_gen or not is_inside_tree():
			_globe_generating = false
			return
		if _minimap_mode or not _globe_mode:
			_globe_generating = false
			return
		await get_tree().process_frame
	_commit_globe_image(img)
	_globe_generating = false
	_globe_folded = Vector3(c_lat, c_lon, zoom)
	# The camera moved while this fold ran: coalesce exactly one more pass.
	if _globe_dirty or absf(c_lat - _globe_lat) > 0.001 or absf(c_lon - _globe_lon) > 0.001 \
			or absf(zoom - _globe_zoom) > 0.001:
		_request_globe_fold(full or _globe_dirty_full)


## A wheel/button zoom repaints the preview at once and the crisp disk
## once the player stops turning the wheel.
func _settle_fold() -> void:
	if not _globe_mode:
		return
	var gen: int = _globe_gen
	await get_tree().create_timer(SETTLE_SECONDS).timeout
	if gen == _globe_gen and _globe_mode and not _globe_generating:
		_request_globe_fold(true)


## ============================================================================
## POSITIONING
## ============================================================================

func _refresh_views() -> void:
	if _minimap_mode:
		return
	_apply_flat_transform()
	_position_player_marker()
	_position_entity_markers()


func _marker_pixel_size() -> Vector2:
	var s: Vector2 = _player_marker.size if _player_marker != null else Vector2.ZERO
	if s.x <= 0.0:
		s = Vector2(12, 12)
	return s


func _position_player_marker() -> void:
	if _player_marker == null or _marker_container == null:
		return
	var world: Vector3 = _player_pos
	if world.length_squared() < 1.0 and _player_lat <= 90.0:
		world = Spherical.spherical_to_cartesian(_player_lat, _player_lon, 0.0, _world_radius())
	if world.length_squared() < 1.0:
		_player_marker.visible = false
		return
	var pixel := Vector2.ZERO
	if _globe_mode:
		var proj := _globe_project(world)
		_player_marker.visible = bool(proj.visible)
		pixel = proj.get("pos", Vector2.ZERO)
	else:
		var ll: Vector2 = Spherical.cartesian_to_spherical(world, _world_radius())
		pixel = _flat_pixel(ll.x, ll.y)
		_player_marker.visible = true
	_player_marker.position = pixel - _marker_pixel_size() * 0.5


func _flat_pixel(lat: float, lon: float) -> Vector2:
	var uv: Vector2 = lat_lon_to_uv(lat, lon)
	var rect := _drawn_rect()
	var base := Vector2(rect.position.x + uv.x * rect.size.x, rect.position.y + uv.y * rect.size.y)
	return _view_point(base)


## Put every registered marker where the CURRENT view draws its place.
func _position_entity_markers() -> void:
	if _minimap_mode or _marker_container == null:
		return
	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Panel = data.get("marker")
		if marker == null or not is_instance_valid(marker):
			continue
		if str(entity_id) == "Player":
			continue
		var pos: Vector3 = data.get("position", Vector3.ZERO)
		if pos == Vector3.ZERO:
			marker.visible = false
			data["_in_view"] = false
			continue
		var in_view := true
		var rim := false
		var pixel := Vector2.ZERO
		if _globe_mode:
			var proj := _globe_project(pos)
			in_view = bool(proj.get("visible", false))
			rim = bool(proj.get("rim", false))
			pixel = proj.get("pos", Vector2.ZERO)
		else:
			var ll: Vector2 = Spherical.cartesian_to_spherical(pos, _world_radius())
			pixel = _flat_pixel(ll.x, ll.y)
		data["_in_view"] = in_view
		data["_rim"] = rim
		marker.position = pixel - marker.custom_minimum_size * 0.5
		marker.modulate = Color(1, 1, 1, 0.65) if rim else Color.WHITE
		_apply_marker_visibility(marker, int(data.get("type", 0)), in_view)
	_declutter_labels()
	_sync_pin_proxies()


## Fan the LABELS of pins that share a screen cell, so two places on one
## ground both read. The dot is never moved (that would be a second, fake
## projection); a lone pin keeps its authored offset.
func _declutter_labels() -> void:
	var groups: Dictionary = {}
	var order: Array = []
	for entity_id in _entity_markers.keys():
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Panel = data.get("marker")
		if marker == null or not is_instance_valid(marker) or not marker.visible:
			continue
		var lbl: Label = marker.get_node_or_null("MarkerLabel") as Label
		if lbl == null:
			continue
		# A label hidden by a crowded pass returns next time the pins move
		# (zoom, drag, panel toggle) so it can try for a clear spot again.
		if lbl.has_meta("declutter_hidden"):
			lbl.visible = true
			lbl.remove_meta("declutter_hidden")
		if not lbl.visible:
			continue
		var cell := "%d:%d" % [int(round(marker.position.x / LABEL_CELL_PX)),
			int(round(marker.position.y / LABEL_CELL_PX))]
		if not groups.has(cell):
			groups[cell] = []
			order.append(cell)
		(groups[cell] as Array).append({"id": str(entity_id), "label": lbl})
	for cell in order:
		var rows: Array = groups[cell]
		rows.sort_custom(func(a, b): return str(a["id"]) < str(b["id"]))
		for i in range(rows.size()):
			var lbl: Label = rows[i]["label"]
			lbl.position = Vector2(LABEL_BASE.x, LABEL_BASE.y + LABEL_STEP_PX * float(i))
	# Second pass: keep every label inside the frame, clear of the pin dots,
	# the title/hint band and the waypoint panel, and off every label placed
	# before it. The search tries a nearby column of spots so a label stays
	# near its pin; a label with no clear spot hides instead of drawing on
	# top of another label.
	var vp: Vector2 = get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var placed: Array = []
	for entity_id in _entity_markers.keys():
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Panel = data.get("marker")
		if marker == null or not is_instance_valid(marker) or not marker.visible:
			continue
		var dot: Vector2 = marker.custom_minimum_size
		if dot.x <= 0.0 or dot.y <= 0.0:
			dot = marker.size
		if dot.x <= 0.0 or dot.y <= 0.0:
			dot = Vector2(8, 8)
		placed.append(Rect2(marker.position - Vector2(1, 1), dot + Vector2(2, 2)))
	# UI keep-outs only exist on the real full-screen surface: a bare probe
	# that shows the pane without seating it at full size has no title/hint
	# or panel drawn over its tiny marker field.
	var full_map: bool = _controls != null and _controls.visible \
		and size.x >= 640.0 and size.y >= 360.0
	var ui_keepouts: Array = []
	if full_map:
		for ctrl_name in ["MapTitle", "MapHint", "ChartStatus"]:
			var ctrl := _controls.get_node_or_null(NodePath(str(ctrl_name))) as Control
			if ctrl != null and ctrl.visible and ctrl.size.x > 0.0 and ctrl.size.y > 0.0:
				ui_keepouts.append(Rect2(ctrl.position, ctrl.size).grow(4.0))
	var has_panel: bool = full_map and _waypoint_panel != null and is_instance_valid(_waypoint_panel) \
		and _waypoint_panel.visible
	var panel_rect := Rect2()
	if has_panel:
		panel_rect = Rect2(
			Vector2(_waypoint_panel.offset_left, _waypoint_panel.offset_top),
			Vector2(_waypoint_panel.offset_right - _waypoint_panel.offset_left,
				_waypoint_panel.offset_bottom - _waypoint_panel.offset_top)).grow(4.0)
	var ids: Array = _entity_markers.keys()
	ids.sort_custom(func(a, b): return str(a) < str(b))
	for entity_id in ids:
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Panel = data.get("marker")
		if marker == null or not is_instance_valid(marker) or not marker.visible:
			continue
		var lbl: Label = marker.get_node_or_null("MarkerLabel") as Label
		if lbl == null or not lbl.visible:
			continue
		var sz: Vector2 = lbl.get_minimum_size()
		# A freshly built label can report a zero minimum before its first
		# layout pass; measure the text itself so clamp and overlap work.
		var font: Font = lbl.get_theme_font("font")
		if font != null:
			var fs: int = lbl.get_theme_font_size("font_size")
			var measured: Vector2 = font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			sz = Vector2(maxf(sz.x, measured.x), maxf(sz.y, measured.y + 4.0))
		if sz.x <= 0.0 or sz.y <= 0.0:
			sz = lbl.size
		var max_x: float = maxf(LABEL_FRAME_PAD, vp.x - sz.x - LABEL_FRAME_PAD)
		var base_x: float = clampf(marker.position.x + lbl.position.x, LABEL_FRAME_PAD, max_x)
		# Keep the label above the bottom control bar and the Zone pill, not
		# half-clipped behind either of them.
		var zone_floor: float = vp.y - ZONE_PILL_TOP_OFFSET - LABEL_FRAME_PAD - sz.y
		var bar_floor: float = vp.y - BAR_FOOT_OFFSET - LABEL_BAR_GAP - sz.y
		var floor_y: float = maxf(LABEL_FRAME_PAD, minf(bar_floor, zone_floor))
		var start_y: float = clampf(marker.position.y + lbl.position.y, LABEL_FRAME_PAD, floor_y)
		# One pitch per label: step by the label's own height, not 13 px, so
		# two stacked labels never overlap by a few pixels.
		var pitch: float = maxf(LABEL_STEP_PX, sz.y + 2.0)
		var x_options: Array = [base_x]
		if has_panel:
			var panel_x: float = panel_rect.end.x + LABEL_FRAME_PAD
			if panel_x > base_x and panel_x <= max_x:
				x_options.append(panel_x)
		var chosen_x: float = base_x
		var chosen_y: float = start_y
		var found := false
		for k in range(8):
			var cands: Array = [start_y]
			if k > 0:
				cands = [start_y + pitch * float(k), start_y - pitch * float(k)]
			for cand_y in cands:
				var cy: float = float(cand_y)
				if cy < LABEL_FRAME_PAD or cy > floor_y:
					continue
				for cand_x in x_options:
					var rect := Rect2(Vector2(float(cand_x), cy), sz)
					if has_panel and rect.intersects(panel_rect):
						continue
					var hit := false
					for other in placed:
						var other_rect: Rect2 = other
						if rect.intersects(other_rect):
							hit = true
							break
					if not hit:
						for keepout in ui_keepouts:
							var keep_rect: Rect2 = keepout
							if rect.intersects(keep_rect):
								hit = true
								break
					if not hit:
						chosen_x = float(cand_x)
						chosen_y = cy
						placed.append(rect)
						found = true
						break
				if found:
					break
			if found:
				break
		if not found:
			lbl.visible = false
			lbl.set_meta("declutter_hidden", true)
			continue
		lbl.position = Vector2(chosen_x, chosen_y) - marker.position


## One focusable proxy per VISIBLE pin (never the player dot): the drawn
## marker stays ink and the native tree gets the verb a tap reaches. The
## proxy rides the SAME marker book, so a swept pin takes its proxy with
## it. Positions are refreshed every pass (the globe re-folds in chunks);
## only the id set adds and frees nodes.
func _sync_pin_proxies() -> void:
	if _pin_a11y == null:
		return
	_pin_a11y.visible = not _minimap_mode
	var tracked_id := ""
	var tracked: Dictionary = TrackedDestination.get_tracked(TrackedDestination.local_player_id())
	if not tracked.is_empty():
		tracked_id = str(tracked.get("id", ""))
	var seen := {}
	for entity_id in _entity_markers.keys():
		var mid := str(entity_id)
		if _minimap_mode or mid == "Player":
			continue
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Panel = data.get("marker")
		if marker == null or not is_instance_valid(marker) or not marker.visible:
			continue
		var label := str(data.get("label", ""))
		if label == "":
			# An unnamed pin cannot be spoken: an id is not a name.
			continue
		seen[mid] = true
		var proxy: Button = _pin_proxies.get(mid, null)
		if proxy == null or not is_instance_valid(proxy):
			proxy = Button.new()
			proxy.name = "Pin_" + mid
			proxy.flat = true
			proxy.focus_mode = Control.FOCUS_ALL
			# Drawn nowhere (the marker IS the ink), but the Control stays
			# visible so it joins the native traversal.
			proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
			proxy.modulate = Color(1.0, 1.0, 1.0, 0.0)
			proxy.pressed.connect(_on_pin_proxy_pressed.bind(mid))
			_pin_a11y.add_child(proxy)
			_pin_proxies[mid] = proxy
		var following: bool = mid == tracked_id
		proxy.accessibility_name = ("Stop following " if following else "Follow ") + label
		proxy.accessibility_description = "Points the compass at this pin; follow it again to stop."
		proxy.position = marker.position - Vector2(6, 6)
		proxy.size = marker.custom_minimum_size + Vector2(12, 12)
		proxy.show()
	for id in _pin_proxies.keys():
		if seen.has(id):
			continue
		var stale: Control = _pin_proxies[id]
		_pin_proxies.erase(id)
		if is_instance_valid(stale):
			stale.queue_free()


## The proxy's verb is the tap's verb: the same book, the same refusal, the
## same "tap it again to stop" toggle.
func _on_pin_proxy_pressed(marker_id: String) -> void:
	var data: Dictionary = _entity_markers.get(marker_id, {})
	if data.is_empty():
		return
	_track_hit({
		"marker_id": marker_id,
		"type": int(data.get("type", 0)),
		"label": str(data.get("label", "")),
		"position": data.get("position", Vector3.ZERO),
	})


func _apply_marker_visibility(marker: Panel, marker_type: int, in_view: bool) -> void:
	if marker == null or not is_instance_valid(marker):
		return
	var shown := in_view
	match marker_type:
		1:
			shown = shown and _show_players
		2:
			shown = shown and _show_npcs
		3:
			shown = shown and _show_quests
		4:
			shown = shown and _show_enemies
		10, 11, 12, 13, 14, 15, 16, 17:
			shown = shown and _show_waypoints
		18:
			shown = shown and _show_home
		19:
			shown = shown and _show_sky
		20, 21:
			shown = shown and _show_players
	marker.visible = shown


func _on_resized() -> void:
	_fit_waypoint_panel()
	_refresh_views()


## Keep the waypoint panel inside the map and clear of the bottom bar: the
## authored 364 px bottom fits 1280x720, and on a short canvas (800x450 the
## bar's top sits at 362 px) the panel ends above the bar and its rows scroll.
func _fit_waypoint_panel() -> void:
	if _waypoint_panel == null or _minimap_mode or size.y <= 0.0:
		return
	var room: float = size.y - BAR_FOOT_OFFSET - BAR_CLEARANCE
	var bottom: float = clampf(room, WAYPOINT_PANEL_TOP + WAYPOINT_PANEL_MIN_H, WAYPOINT_PANEL_BOTTOM)
	_waypoint_panel.offset_bottom = bottom


func _update_zoom_label() -> void:
	if _zoom_label == null:
		return
	if _globe_mode:
		_zoom_label.text = "%.1fx" % _globe_zoom
	else:
		_zoom_label.text = "%.1fx" % _flat_zoom


## ============================================================================
## ZOOM / SPIN / CENTER
## ============================================================================

func _on_zoom_in() -> void:
	_zoom_by(ZOOM_STEP)


func _on_zoom_out() -> void:
	_zoom_by(1.0 / ZOOM_STEP)


func _zoom_by(factor: float) -> void:
	if _globe_mode:
		_globe_zoom = clampf(_globe_zoom * factor, ZOOM_MIN, ZOOM_MAX)
		_request_globe_fold(false)
		_settle_fold()
	else:
		_flat_zoom = clampf(_flat_zoom * factor, ZOOM_MIN, ZOOM_MAX)
		_clamp_pan()
		_refresh_views()
	_update_zoom_label()


func center_on_player() -> void:
	_follow_player = true
	var ll := _player_lat_lon()
	_globe_lat = clampf(ll.x, -85.0, 85.0)
	_globe_lon = wrapf(ll.y, -180.0, 180.0)
	_globe_zoom = ZOOM_MIN
	_flat_pan = Vector2.ZERO
	_globe_folded = Vector3(999.0, 0.0, 0.0)
	if _globe_mode:
		_request_globe_fold(true)
	else:
		_refresh_views()
	_update_zoom_label()


## Drag spin: the cap's angular width maps onto the drawn width, so a
## drag moves the terrain under the finger at about 1:1.
func _spin_by(relative: Vector2) -> void:
	var rect := _drawn_rect()
	var deg_per_px: float = rad_to_deg(_theta_max(_globe_zoom) * 2.0) / maxf(rect.size.x, 1.0)
	_globe_lon = wrapf(_globe_lon - relative.x * deg_per_px, -180.0, 180.0)
	_globe_lat = clampf(_globe_lat + relative.y * deg_per_px, -85.0, 85.0)
	_follow_player = false
	_request_globe_fold(false)


func _toggle_globe_mode() -> void:
	_globe_mode = not _globe_mode
	if _globe_toggle_btn != null:
		_globe_toggle_btn.text = "Flat" if _globe_mode else "Globe"
	if _globe_mode:
		_request_globe_fold(true)
	else:
		if _map_texture != null:
			_map_texture.texture = _canvas_texture
		_refresh_views()
	_update_zoom_label()


func _toggle_waypoint_panel() -> void:
	if _waypoint_panel == null:
		return
	_waypoint_panel.visible = not _waypoint_panel.visible
	if _waypoint_btn != null:
		_waypoint_btn.set_pressed_no_signal(_waypoint_panel.visible)
	if _waypoint_panel.visible:
		_refresh_waypoint_list()
	# The panel is a label keep-out: showing or hiding it changes which spots
	# are clear, so re-place the labels now instead of waiting for a pan.
	_declutter_labels()


## ============================================================================
## MARKERS
## ============================================================================

func _marker_color(marker_type: int, override: Color) -> Color:
	if override.a > 0.0:
		return override
	match marker_type:
		20:
			return UIStyles.COLORS.info
		21:
			return Color(0.62, 0.95, 0.78)
		1:
			return UIStyles.COLORS.success
		2:
			return UIStyles.COLORS.accent_gold
		3:
			return UIStyles.COLORS.warning
		4:
			return UIStyles.COLORS.error
		6:
			return Color(0.65, 0.85, 1.0)  # gate
		7:
			return Color(0.85, 0.7, 1.0)  # ankh
		8:
			return Color(0.95, 0.85, 0.5)  # town
		10:
			return UIStyles.COLORS.info  # waypoint
		18:
			return Color(1.0, 0.78, 0.55)  # your house
		19:
			return Color(0.55, 0.9, 0.95)  # a sky road
		22:
			return Color(0.9, 0.62, 1.0)  # a territory
		_:
			return UIStyles.COLORS.info


## Idempotent: a marker that already exists is MOVED and re-coloured,
## never duplicated (the zone sync and the waypoint sync both re-run).
func add_marker(entity_id: String, world_pos: Vector3, marker_type: int, label: String = "",
		color_override: Color = Color.TRANSPARENT) -> void:
	var color := _marker_color(marker_type, color_override)
	var existing: Dictionary = _entity_markers.get(entity_id, {})
	var marker: Panel = existing.get("marker")
	if marker != null and is_instance_valid(marker):
		existing["position"] = world_pos
		existing["type"] = marker_type
		existing["label"] = label
		marker.add_theme_stylebox_override("panel", UIStyles.create_solid_style(color, "round"))
		var lbl: Label = marker.get_node_or_null("MarkerLabel") as Label
		if lbl != null:
			lbl.text = label
			lbl.visible = label != ""
			lbl.add_theme_color_override("font_color", color)
		elif label != "":
			marker.add_child(_marker_label(label, color))
	else:
		marker = _create_marker(entity_id, color)
		marker.custom_minimum_size = Vector2(10, 10)
		marker.size = Vector2(10, 10)
		_marker_container.add_child(marker)
		if label != "":
			marker.add_child(_marker_label(label, color))
		_entity_markers[entity_id] = {
			"marker": marker,
			"position": world_pos,
			"type": marker_type,
			"label": label
		}
	if not _minimap_mode:
		_position_entity_markers()


func _marker_label(text: String, color: Color) -> Label:
	var lbl := Label.new()
	lbl.name = "MarkerLabel"
	lbl.text = text
	lbl.position = LABEL_BASE
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", UIStyles.COLORS.shadow)
	lbl.add_theme_constant_override("outline_size", 3)
	return lbl


func remove_marker(entity_id: String) -> void:
	if not _entity_markers.has(entity_id):
		return
	var marker: Panel = _entity_markers[entity_id].get("marker")
	if marker != null and is_instance_valid(marker):
		marker.queue_free()
	_entity_markers.erase(entity_id)
	# A swept pin takes its a11y proxy with it, even when the sweep is the
	# last thing a sync call does (no re-position pass follows it).
	_sync_pin_proxies()


## The old quest-waypoint API (minimap pings and the quest tracker use it).
## Mirror a quest book onto the full map (marker type 3 = quest). The
## projection is core/world/quest_map_pins.gd -- the disk reads the same
## one, so an objective cannot sit in two places on two surfaces.
func set_quest_pins(pins: Array) -> void:
	var keep := {}
	for pin_v in pins:
		if not (pin_v is Dictionary):
			continue
		var pin: Dictionary = pin_v
		var key := str(pin.get("id", ""))
		var pos: Variant = pin.get("position")
		if key == "" or not (pos is Vector3):
			continue
		keep[key] = true
		add_marker(key, pos, MARKER_QUEST, str(pin.get("label", "")),
			QuestMapPins.marker_color(str(pin.get("marker", ""))))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(QuestMapPins.PIN_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_quest_pins() -> void:
	set_quest_pins(QuestMapPins.pins_for_local_player())


## Mirror the places you OWN onto the full map. Same upsert-and-sweep
## shape as the quest sync, keyed on WorldAnchorPins.HOME_PREFIX.
func set_anchor_pins(pins: Array) -> void:
	var keep := {}
	for pin_v in pins:
		if not (pin_v is Dictionary):
			continue
		var pin: Dictionary = pin_v
		var key := str(pin.get("id", ""))
		var pos: Variant = pin.get("position")
		if key == "" or not (pos is Vector3):
			continue
		keep[key] = true
		add_marker(key, pos, MARKER_HOUSE, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(WorldAnchorPins.HOME_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_anchor_pins() -> void:
	set_anchor_pins(WorldAnchorPins.pins_for_local_player())


## Mirror the sky roads onto the full map. Same upsert-and-sweep shape as
## the quest and anchor syncs, keyed on SkyRoadPins.SKY_PREFIX.
func set_sky_pins(pins: Array) -> void:
	var keep := {}
	for pin_v in pins:
		if not (pin_v is Dictionary):
			continue
		var pin: Dictionary = pin_v
		var key := str(pin.get("id", ""))
		var pos: Variant = pin.get("position")
		if key == "" or not (pos is Vector3):
			continue
		keep[key] = true
		add_marker(key, pos, MARKER_SKY, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(SkyRoadPins.SKY_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_sky_pins() -> void:
	set_sky_pins(SkyRoadPins.pins_for_local_player())


func add_waypoint(quest_id: String, position: Vector3, label: String = "", icon_type: int = 0) -> void:
	var marker_color := UIStyles.COLORS.warning
	if icon_type == 1:
		marker_color = UIStyles.COLORS.error
	elif icon_type == 2:
		marker_color = UIStyles.COLORS.accent_gold
	var wp := {
		"id": quest_id,
		"position": position,
		"label": label,
		"icon_type": icon_type,
		"marker": null
	}
	add_marker(quest_id, position, 3, label, marker_color)
	wp.marker = _entity_markers[quest_id].get("marker")
	_waypoints.append(wp)


func remove_waypoint(quest_id: String) -> void:
	for i in range(_waypoints.size()):
		if str(_waypoints[i].get("id", "")) == quest_id:
			_waypoints.remove_at(i)
			break
	remove_marker(quest_id)


func clear_waypoints() -> void:
	for waypoint in _waypoints:
		remove_marker(str(waypoint.get("id", "")))
	_waypoints.clear()


func update_waypoint_position(quest_id: String, position: Vector3) -> void:
	if _entity_markers.has(quest_id):
		_entity_markers[quest_id]["position"] = position
		if not _minimap_mode:
			_position_entity_markers()


## ============================================================================
## WAYPOINTS (the service is the only owner of the data)
## ============================================================================

func _bind_waypoint_signals() -> void:
	var svc := _waypoint_service()
	if svc == null:
		return
	for sig_name in ["waypoint_created", "waypoint_updated", "waypoint_deleted",
			"waypoints_cleared", "waypoint_activated", "waypoint_deactivated"]:
		if not svc.has_signal(sig_name):
			continue
		var cb := Callable(self, "_on_waypoints_changed")
		if not svc.is_connected(sig_name, cb):
			svc.connect(sig_name, cb)


func _on_waypoints_changed(_a: Variant = null, _b: Variant = null) -> void:
	_sync_waypoints()
	_refresh_waypoint_list()


func _waypoint_service() -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath("WaypointService"))


func _local_player_id() -> String:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return ""
	var pm: Node = (ml as SceneTree).root.get_node_or_null(NodePath("PlayerManager"))
	if pm == null:
		return ""
	var lp: Variant = pm.get("local_player")
	if lp != null and is_instance_valid(lp):
		return str(lp.get("entity_id"))
	if pm.has_method("get_local_player_id"):
		return str(pm.call("get_local_player_id"))
	return ""


func _waypoint_world_pos(wp: Dictionary) -> Vector3:
	return Vector3(
		float(wp.get("position_x", 0.0)),
		float(wp.get("position_y", 0.0)),
		float(wp.get("position_z", 0.0)))


## Mirror the service's book onto the map: one marker per waypoint in
## the waypoint's OWN colour, the active one starred.
func _sync_waypoints() -> void:
	var svc := _waypoint_service()
	if svc == null or _marker_container == null:
		return
	var pid := _local_player_id()
	if pid == "":
		return
	var active_id := ""
	var active: Variant = svc.call("get_active_waypoint", pid)
	if active is Dictionary:
		active_id = str((active as Dictionary).get("id", ""))
	var keep := {}
	var list: Array = svc.call("get_waypoints", pid)
	for wp in list:
		if not (wp is Dictionary):
			continue
		var wp_id := str((wp as Dictionary).get("id", ""))
		if wp_id == "":
			continue
		var key := "WAYPOINT_" + wp_id
		keep[key] = true
		var color: Color = svc.call("get_color_value", int((wp as Dictionary).get("color", 4)))
		var label := str((wp as Dictionary).get("name", "Waypoint"))
		if wp_id == active_id:
			label = "* " + label
		add_marker(key, _waypoint_world_pos(wp as Dictionary), MARKER_WAYPOINT, label, color)
		_entity_markers[key]["waypoint_id"] = wp_id
	for key in _entity_markers.keys():
		if str(key).begins_with("WAYPOINT_") and not keep.has(str(key)):
			remove_marker(str(key))


func _activate_waypoint(waypoint_id: String) -> void:
	var svc := _waypoint_service()
	var pid := _local_player_id()
	if svc == null or pid == "" or waypoint_id == "":
		return
	svc.call("activate_waypoint", pid, waypoint_id)
	_sync_waypoints()
	_refresh_waypoint_list()


func _delete_waypoint(waypoint_id: String) -> void:
	var svc := _waypoint_service()
	var pid := _local_player_id()
	if svc == null or pid == "" or waypoint_id == "":
		return
	svc.call("delete_waypoint", pid, waypoint_id)
	_sync_waypoints()
	_refresh_waypoint_list()


## Centre the globe on one waypoint (without activating it).
func _look_at_world(world_pos: Vector3) -> void:
	var ll: Vector2 = Spherical.cartesian_to_spherical(world_pos, _world_radius())
	_globe_lat = clampf(ll.x, -85.0, 85.0)
	_globe_lon = wrapf(ll.y, -180.0, 180.0)
	_follow_player = false
	if _globe_mode:
		_request_globe_fold(true)
	else:
		_refresh_views()


func _refresh_waypoint_list() -> void:
	if _waypoint_list == null:
		return
	# Detach NOW: `queue_free()` alone leaves the old rows in the scroll for
	# the rest of the frame, so one refresh drew the old list and the new one
	# stacked (the journal's `_clear_children` law).
	for child in _waypoint_list.get_children():
		_waypoint_list.remove_child(child)
		child.queue_free()
	var svc := _waypoint_service()
	var pid := _local_player_id()
	if svc == null or pid == "":
		if _waypoint_count != null:
			_waypoint_count.text = "Waypoints"
		return
	var list: Array = svc.call("get_waypoints", pid)
	var active_id := ""
	var active: Variant = svc.call("get_active_waypoint", pid)
	if active is Dictionary:
		active_id = str((active as Dictionary).get("id", ""))
	var here: Vector3 = _player_pos
	if here.length_squared() < 1.0:
		here = Spherical.spherical_to_cartesian(_player_lat_lon().x, _player_lat_lon().y, 0.0, _world_radius())
	if _waypoint_count != null:
		_waypoint_count.text = "Waypoints (%d)" % list.size()
	if list.is_empty():
		var empty := Label.new()
		empty.name = "WaypointEmpty"
		empty.text = "No waypoints yet."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.theme_type_variation = "CaptionLabel"
		_waypoint_list.add_child(empty)
		return
	for wp in list:
		if not (wp is Dictionary):
			continue
		_waypoint_list.add_child(_waypoint_row(wp as Dictionary, active_id, here))


func _waypoint_row(wp: Dictionary, active_id: String, here: Vector3) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UIStyles.space("xs"))
	var wp_id := str(wp.get("id", ""))
	var color: Color = UIStyles.COLORS.info
	var svc := _waypoint_service()
	if svc != null:
		color = svc.call("get_color_value", int(wp.get("color", 4)))

	# The waypoint's ICON, drawn (no emoji/font atlas): the colour dot
	# said "a waypoint" and nothing about which kind.
	var icon := WaypointIcon.new()
	icon.name = "WaypointIcon"
	icon.set_kind(int(wp.get("icon", 0)), color)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)

	var row_floor: float = maxf(36.0, UIStyles.tap_floor())

	var name_btn := Button.new()
	var label := str(wp.get("name", "Waypoint"))
	if wp_id == active_id:
		label = "* " + label
	name_btn.text = label
	name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_btn.tooltip_text = "Centre the map on this waypoint"
	name_btn.custom_minimum_size.y = row_floor
	# A long waypoint name must not widen the row past the panel: clip it
	# with an ellipsis and give the name the row's free width.
	name_btn.clip_text = true
	name_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UIStyles.apply_accessibility(name_btn, "Centre map on %s" % label, "Centres the map on this waypoint")
	UIStyles.apply_overlay_button(name_btn, color, 0, "sm", "xs")
	name_btn.pressed.connect(func() -> void: _look_at_world(_waypoint_world_pos(wp)))
	row.add_child(name_btn)

	# The distance is metadata: CaptionLabel owns its rung and muted ink.
	var dist := here.distance_to(_waypoint_world_pos(wp))
	var dist_lbl := Label.new()
	dist_lbl.name = "WaypointDistance"
	dist_lbl.text = "%.1f km" % (dist / 1000.0) if dist >= 1000.0 else "%d m" % int(dist)
	dist_lbl.custom_minimum_size = Vector2(54, 0)
	dist_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dist_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dist_lbl.theme_type_variation = "CaptionLabel"
	row.add_child(dist_lbl)

	var track := Button.new()
	track.text = "Track"
	track.tooltip_text = "Activate this waypoint (beacon + compass)"
	track.custom_minimum_size.y = row_floor
	UIStyles.apply_overlay_button(track, UIStyles.COLORS.accent_gold, 1, "sm", "xs")
	UIStyles.apply_accessibility(track, "Track waypoint", "Activates this waypoint for the compass and beacon")
	track.pressed.connect(func() -> void: _activate_waypoint(wp_id))
	row.add_child(track)

	if not bool(wp.get("is_quest_waypoint", false)):
		var del := Button.new()
		del.text = "X"
		del.tooltip_text = "Delete this waypoint"
		# A bare glyph chip needs the finger floor on both edges (it was 18 px
		# wide before: a one-glyph stop is a tiny target).
		del.custom_minimum_size = Vector2(row_floor, row_floor)
		UIStyles.apply_overlay_button(del, UIStyles.COLORS.error, 1, "sm", "xs")
		# A lone glyph is not a spoken name: the screen reader says what X does.
		UIStyles.apply_accessibility(del, "Delete waypoint", "Removes this waypoint from the map and list")
		del.pressed.connect(func() -> void: _delete_waypoint(wp_id))
		row.add_child(del)

	return row


## Landmark pass (atlas + gates + ankhs + towns): re-syncs exactly its
## own marker set, keyed so a resync replaces without touching entities.
func sync_landmark_markers() -> void:
	var stale: Array[String] = []
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with("LANDMARK_") or mid.begins_with(WorldAnchorPins.GATE_PREFIX):
			stale.append(mid)
	for marker_id in stale:
		remove_marker(marker_id)

	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var tree := ml as SceneTree
	var root: Node = tree.root
	var seen := {}

	var atlas_names := {}
	## Gateway ids the atlas already draws (the atlas marker IS that place).
	var atlas_gateway_ids := {}
	if DataService != null and DataService.has_method("get_all_landmarks"):
		var radius: float = Spherical.PLANET_RADIUS_METERS
		for lm in DataService.get_all_landmarks():
			if lm == null:
				continue
			if str(lm.get("world_id")) != "main":
				continue
			if not lm.has_position():
				continue
			var lm_name := str(lm.get("display_name"))
			var key := "LANDMARK_atlas_" + str(lm.get("id"))
			if seen.has(key):
				continue
			seen[key] = true
			if lm_name != "":
				atlas_names[lm_name] = true
			var claimed_gateway := str(lm.get("gateway_id"))
			if claimed_gateway != "":
				atlas_gateway_ids[claimed_gateway] = true
			add_marker(key, lm.dir_normalized() * radius, _atlas_marker_type(lm), lm_name)

	for pin_v in zone_pins():
		var pin: Dictionary = pin_v
		var zid := str(pin.get("id", ""))
		var town_name := str(pin.get("name", "Zone"))
		if zid == "" or atlas_names.has(town_name):
			continue
		var key := "LANDMARK_town_" + zid
		if seen.has(key):
			continue
		seen[key] = true
		add_marker(key, pin.get("position", Vector3.ZERO), 8, town_name)

	# Gates: the ONE gateway book (WorldAnchorPins.gateway_pins) -- placement,
	# atlas name and refusal all live there. A gateway the atlas names is
	# already drawn as its landmark above, so the full map skips the second
	# dot; a gateway no landmark claims is drawn here at its own place.
	for gate_pin_v in WorldAnchorPins.gateway_pins():
		if not (gate_pin_v is Dictionary):
			continue
		var gate_pin: Dictionary = gate_pin_v
		var gate_key := str(gate_pin.get("id", ""))
		var gate_pos: Variant = gate_pin.get("position")
		if gate_key == "" or not (gate_pos is Vector3) or seen.has(gate_key):
			continue
		var gate_gateway_id := str(gate_pin.get("gateway_id", ""))
		if atlas_gateway_ids.has(gate_gateway_id):
			continue
		seen[gate_key] = true
		add_marker(gate_key, gate_pos, 6, str(gate_pin.get("label", "")))

	for ankh in tree.get_nodes_in_group("ankhs"):
		if ankh == null or not is_instance_valid(ankh):
			continue
		var ak_id: String = str(ankh.get("ankh_id")) if "ankh_id" in ankh else str(ankh.name)
		var ak_name := str(ankh.get("display_name")) if "display_name" in ankh else "Ankh"
		var key := "LANDMARK_ankh_" + ak_id
		if seen.has(key):
			continue
		seen[key] = true
		add_marker(key, ankh.global_position, 7, ak_name)

	_sync_waypoints()
	_refresh_waypoint_list()


## The REGIONAL overlays on the globe. A territory pin is a planet-chart
## point (the atlas's own frame) and rides its own type; a world boss is a
## live body -- the frame this map already draws players in -- so it hides
## behind the E (enemies) chip with every other hostile.
func set_region_pins(pins: Array) -> void:
	if _marker_container == null:
		return
	var keep := {}
	for pin_v in pins:
		if not (pin_v is Dictionary):
			continue
		var pin: Dictionary = pin_v
		var key := str(pin.get("id", ""))
		var pos: Variant = pin.get("position")
		if key == "" or not (pos is Vector3):
			continue
		keep[key] = true
		var marker_type: int = MARKER_TERRITORY if str(pin.get("kind", "")) == "territory" else 4
		add_marker(key, pos, marker_type, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(RegionPins.REGION_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_region_pins() -> void:
	set_region_pins(RegionPins.pins_for_local_player())


func _atlas_marker_type(lm) -> int:
	var marker := str(lm.get("map_marker")).strip_edges().to_lower()
	match marker:
		"town":
			return 8
		"gate":
			return 6
		"ankh", "shrine":
			return 7
	match int(lm.get("kind")):
		0:
			return 8
		5:
			return 6
		6:
			return 7
		_:
			return 5


## ============================================================================
## MARKER FILTERS
## ============================================================================

## THE FULL MAP'S ONE CLASSIFIER. Same relation law as the disk
## (WorldAnchorPins.player_relation), this map's own numbering -- the two
## surfaces draw different glyph sets, but "who is this body to me" is one
## answer. 0 = no marker. `local_id` is the viewer (defaults to the local
## body, exactly like WorldAnchorPins.player_relation).
func marker_type_for(entity, local_id: String = "") -> int:
	if entity == null or not is_instance_valid(entity):
		return 0
	var entity_type: Variant = entity.get("entity_type")
	match entity_type:
		Entity.EntityType.PLAYER:
			var entity_id := str(entity.get("entity_id")) if "entity_id" in entity else ""
			var relation: int = WorldAnchorPins.player_relation(entity_id, local_id)
			if relation == WorldAnchorPins.RELATION_PARTY:
				return MARKER_PARTY
			if relation == WorldAnchorPins.RELATION_GUILD:
				return MARKER_GUILD
			return 1
		Entity.EntityType.NPC:
			return 2
		Entity.EntityType.ENEMY:
			return 4
	return 0


func toggle_players() -> void:
	_show_players = not _show_players
	_position_entity_markers()


func toggle_npcs() -> void:
	_show_npcs = not _show_npcs
	_position_entity_markers()


func toggle_quests() -> void:
	_show_quests = not _show_quests
	_position_entity_markers()


func toggle_enemies() -> void:
	_show_enemies = not _show_enemies
	_position_entity_markers()


func toggle_waypoints() -> void:
	_show_waypoints = not _show_waypoints
	_position_entity_markers()


func toggle_home() -> void:
	_show_home = not _show_home
	if _home_btn != null:
		_home_btn.set_pressed_no_signal(_show_home)
	_position_entity_markers()


func toggle_sky() -> void:
	_show_sky = not _show_sky
	if _sky_btn != null:
		_sky_btn.set_pressed_no_signal(_show_sky)
	_position_entity_markers()


func set_markers_visible(players: bool, npcs: bool, quests: bool, enemies: bool = true,
		waypoints: bool = true, home: bool = true, sky: bool = true) -> void:
	_show_players = players
	_show_npcs = npcs
	_show_quests = quests
	_show_enemies = enemies
	_show_waypoints = waypoints
	_show_home = home
	_show_sky = sky
	_position_entity_markers()


func get_visible_markers() -> Dictionary:
	return {
		"players": _show_players,
		"npcs": _show_npcs,
		"quests": _show_quests,
		"enemies": _show_enemies,
		"waypoints": _show_waypoints,
		"home": _show_home,
		"sky": _show_sky
	}


## ============================================================================
## INPUT
## ============================================================================
## THREE INPUT PATHS, ONE HANDLER. Mouse and touch both arrive as
## InputEventMouseButton/Motion (Godot emulates the mouse from touch by
## default), so a tap drops a waypoint and a drag spins exactly as a
## click/drag does. There is no wheel on touch, so zoom is the +/- chips
## (each >= 44 px tall). Keyboard: every chip and the close stop are
## FOCUS_ALL with a spoken accessible name, so Tab + Enter drives the
## whole map, and M / Esc close it through hud_hotkeys and the
## interaction stack.

func _input(event: InputEvent) -> void:
	if not visible or _minimap_mode:
		return
	var pos := Vector2.ZERO
	if event is InputEventMouseButton:
		pos = event.position
		if not get_global_rect().has_point(pos):
			return
		if _pointer_over_panel(pos):
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_by(WHEEL_STEP)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_by(1.0 / WHEEL_STEP)
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_drag_moved = 0.0
			elif _dragging:
				_dragging = false
				if _drag_moved < DRAG_CLICK_PX:
					_handle_map_click(pos)
				elif _globe_mode:
					_request_globe_fold(true)
			return
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_pan_dragging = event.pressed and not _globe_mode
			return
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_moved += event.relative.length()
			if _globe_mode:
				_spin_by(event.relative)
			else:
				_flat_pan += event.relative
				_clamp_pan()
				_refresh_views()
		elif _pan_dragging:
			_flat_pan += event.relative
			_clamp_pan()
			_refresh_views()


func _pointer_over_panel(pos: Vector2) -> bool:
	if _waypoint_panel != null and _waypoint_panel.visible:
		if _waypoint_panel.get_global_rect().has_point(pos):
			return true
	return false


func _handle_map_click(screen_pos: Vector2) -> void:
	var hit := _marker_hit(screen_pos)
	_last_waypoint_hit = hit
	if not hit.is_empty():
		if hit.has("waypoint_id"):
			_activate_waypoint(str(hit.get("waypoint_id", "")))
			return
		if hit.has("marker_id"):
			_track_hit(hit)
			return
		var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
		if hit_pos != Vector3.ZERO:
			waypoint_clicked.emit(hit_pos)
			return
	var world_pos := _click_world_position(screen_pos)
	if world_pos == Vector3.ZERO:
		return
	map_clicked.emit(world_pos)


## The clicked marker (control-space hit within MARKER_HIT_PX of its
## center): a quest pin first, then any service waypoint.
func _marker_hit(screen_pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = MARKER_HIT_PX
	for waypoint in _waypoints:
		var marker: Control = waypoint.get("marker")
		if marker == null or not is_instance_valid(marker):
			continue
		var center: Vector2 = marker.position + marker.custom_minimum_size * 0.5
		var d: float = screen_pos.distance_to(center)
		if d < best_d:
			best_d = d
			best = waypoint
	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		var wp_marker: Panel = data.get("marker")
		if wp_marker == null or not is_instance_valid(wp_marker) or not wp_marker.visible:
			continue
		var wp_center: Vector2 = wp_marker.position + wp_marker.custom_minimum_size * 0.5
		var wp_d: float = screen_pos.distance_to(wp_center)
		if wp_d >= best_d:
			continue
		best_d = wp_d
		if data.has("waypoint_id"):
			best = data
		else:
			# ANY other pin is a tracking target now, not just a waypoint.
			best = {
				"marker_id": str(entity_id),
				"type": int(data.get("type", 0)),
				"label": str(data.get("label", "")),
				"position": data.get("position", Vector3.ZERO),
			}
	return best


func last_waypoint_hit() -> Dictionary:
	return _last_waypoint_hit


## A tapped pin becomes the tracked destination -- the ONE book the compass
## reads. A waypoint goes through its own activation above (beacon + tape);
## everything else (a quest giver, a sky road, your house, a boss, a
## territory) comes through here. Tapping the tracked pin again stops
## following it.
func _track_hit(hit: Dictionary) -> void:
	var pin_id := str(hit.get("marker_id", ""))
	if pin_id == "":
		return
	var pid := TrackedDestination.local_player_id()
	if TrackedDestination.is_tracked(pid, pin_id):
		TrackedDestination.clear(pid)
		pin_tracked.emit(pin_id, false)
		return
	var pin := {
		"id": pin_id,
		"label": str(hit.get("label", "")),
		"kind": _track_kind_for(int(hit.get("type", 0))),
		"position": hit.get("position", Vector3.ZERO),
	}
	if not TrackedDestination.track(pid, pin):
		return
	# THE MOST RECENT CHOICE WINS: a tracked pin drops the active beacon, so
	# the tape and the pillar of light never point at two places.
	var svc := _waypoint_service()
	if svc != null and svc.has_method("deactivate_waypoint"):
		svc.call("deactivate_waypoint", pid)
	pin_tracked.emit(pin_id, true)


## This map's marker numbering -> the tracking book's kind names (which
## decide the compass's drawn icon).
func _track_kind_for(marker_type: int) -> String:
	match marker_type:
		3:
			return "quest"
		4:
			return "boss"
		5:
			return "poi"
		18:
			return "house"
		19:
			return "sky"
		22:
			return "territory"
		_:
			return "player"


## Screen -> TRUE world position for the mode on screen: the globe's
## cap inverse or the flat equirect inverse. The old law ignored the
## globe fold, so a globe click dropped a waypoint at a flat-map guess.
func _click_world_position(screen_pos: Vector2) -> Vector3:
	if _globe_mode:
		var dir := _globe_screen_to_dir(screen_pos)
		if dir == Vector3.ZERO:
			return Vector3.ZERO
		return dir * _world_radius()
	var uv := _flat_uv_from_screen(screen_pos)
	if uv.x < 0.0:
		return Vector3.ZERO
	var lat: float = 90.0 - 180.0 * uv.y
	var lon: float = -180.0 + 360.0 * uv.x
	var world: Vector3 = Spherical.spherical_to_cartesian(lat, lon, 0.0, _world_radius())
	return world if world.is_finite() else Vector3.ZERO


## ============================================================================
## LIFECYCLE PLUMBING
## ============================================================================



func _register_with_menu_manager(active: bool) -> void:
	if active == _registered:
		return
	var script = load("res://ui/components/menu_manager.gd")
	if script == null:
		return
	var mm = script.instance
	if mm == null or not is_instance_valid(mm):
		return
	if active and mm.has_method("push_interaction"):
		mm.push_interaction(self)
		_registered = true
	elif not active and mm.has_method("pop_interaction"):
		mm.pop_interaction(self)
		_registered = false


func _set_touch_hud_yield(yield_now: bool) -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var im = (ml as SceneTree).root.get_node_or_null("InputManager")
	if im != null and im.has_method("set_touch_hud_panels_open"):
		im.set_touch_hud_panels_open(yield_now)


## The chat dock lives on the MenuManager CanvasLayer above this map, so the
## backdrop alone cannot hide it: fold it away while the full map is up and
## put it back exactly as it was when the map closes.
var _chat_hidden_by_map: bool = false
var _chat_was_visible: bool = true

func _set_chat_yield(yield_now: bool) -> void:
	var script = load("res://ui/components/menu_manager.gd")
	if script == null or not ("instance" in script):
		return
	var mm = script.instance
	if mm == null or not is_instance_valid(mm):
		return
	var chat := mm.get_node_or_null("ChatUI") as CanvasItem
	if chat == null:
		return
	if yield_now:
		if not _chat_hidden_by_map:
			_chat_was_visible = chat.visible
			_chat_hidden_by_map = true
		chat.visible = false
	elif _chat_hidden_by_map:
		chat.visible = _chat_was_visible
		_chat_hidden_by_map = false


func _on_close_pressed() -> void:
	minimize_to_minimap()


func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null
