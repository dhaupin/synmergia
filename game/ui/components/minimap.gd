## Minimap - Enhanced world map component
## Interactive minimap with zoom, waypoints, markers, layer toggles, circular mask
extends Control
class_name Minimap
const UIStyles = preload("res://ui/components/ui_styles.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const SphereMath = preload("res://core/frame/math/spherical.gd")
## Quest objectives -> pins. ONE projection, shared with the full map.
const QuestMapPins = preload("res://core/world/quest_map_pins.gd")
## Your own places (house plot), who a body is to you, and the one gateway
## placement law -- the same projection the full map reads.
const WorldAnchorPins = preload("res://core/world/world_anchor_pins.gd")
## Sky roads (updraft columns + ancient launchers) -> pins. One projection,
## shared with the full map.
const SkyRoadPins = preload("res://core/world/sky_road_pins.gd")
## The disk's `*` chip speaks the LOCAL frame: authored water currents and
## live world bosses. The regional overlays that live on the planet chart
## (territories) never come here -- see RegionPins' two-frames note.
const CurrentPins = preload("res://core/world/current_pins.gd")
const RegionPins = preload("res://core/world/region_pins.gd")
## The ONE resolver for the plaque's zone words (see zone_label_law.gd).
const ZoneLabels = preload("res://core/world/zone_label_law.gd")
## The ONE law for the plaque's clock words (see clock_readout.gd): 24-hour,
## unambiguous, and never a fabricated default.
const ClockReadout = preload("res://ui/components/clock_readout.gd")
## The one planar->globe placement law: a static pin is authored in the PLANET
## frame (zone-planar metres from the zone's seat, or a shell point), and this
## turns it into the body's frame when the planet centre is not the origin.
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")

## Discrete zoom levels
const ZOOM_LEVELS: Array[float] = [0.5, 1.0, 2.0, 4.0]

## PLAYER-CENTERED VIEW LAW: the disk spans this many world meters at
## zoom 1.0 (the old law keyed scale off a fixed 2048 px map size ->
## 0.09 px/m -> a 30 m walk moved markers 2.6 px and nothing visibly
## "scrolled"). A fixed window keeps the motion readable at any world
## scale; zoom levels widen/narrow it.
const DISK_METERS: float = 512.0

## THE RADAR BAKE: the disk paints the SAME terrain law the world map
## paints, sampled on the player's local tangent plane. 128 px over 1.5
## disks is ~3 source pixels per displayed pixel at any zoom (the span
## follows the zoom), and the law costs ~3 us a sample, so a full bake
## is ~50 ms spread across ~16 frames. The old backdrop was a
## procedural noise field -- a "map" that showed nothing about the
## world, which is why the disk read as decoration.
const BAKE_PX: int = 128
const BAKE_ROWS_PER_FRAME: int = 8
const BAKE_COVERAGE: float = 1.5
## The radar's land colour (climate biome + snow) is sampled on a coarse grid
## and blended per pixel: a full per-pixel climate read tripled the bake cost,
## while biome fields are broad and the per-pixel height still draws the shore.
const RADAR_TINT_CELL: int = 8

## The widget is a disk PLUS a plaque under it (name, readout, zoom,
## layer chips). Cramming those into a 180 px circle was the cheesy
## corner: text over the map and a toggle row too wide to fit.
const DISK_SIZE: float = 180.0
## The layer strip's silhouettes. Minted by scripts/gen_hud_icons.py
## (--check in CI), so an icon is a generated artifact, not hand art.
const TOGGLE_ICON_DIR: String = "res://ui/textures/map"
const WIDGET_WIDTH: float = 190.0
const PLAQUE_HEIGHT: float = 96.0
## The layer strip's chip box. 13 chips (12 layers + the map) must fit TWO
## rows in the plaque, which has `PLAQUE_HEIGHT - 56 - 6` = 34 px for them:
## at the old 22x16 plus the xs(4) gap a row pair needed 36 px, so the 13th
## chip wrapped to a THIRD row and painted below the plaque -- the lone gold
## chip under the strip in artifacts/play/round77/crop_minimap.png. 20x15
## gives 7 chips a row (7 + 6) and exactly 34 px of height.
const CHIP_SIZE: Vector2 = Vector2(20, 15)
const CHIP_ICON_PX: int = 12
## The disk's face: the circle the minimap IS. It also doubles as the clip
## mask for everything drawn on the disk, because a Control can only clip
## to its rect -- the square radar texture and the marker layer used to
## show their corners in the world behind the rim.
const DISK_FACE: Color = Color(0.04, 0.05, 0.07, 1.0)
## The marker hues the ONE palette does not carry (the map's own inks). The
## toggle chip and the dot for a layer read the SAME constant, so a chip and
## its dot can never drift apart; palette entries are used wherever the
## palette has one (party, npcs, enemies, quests, pois, waypoints).
const TINT_VENDOR: Color = Color(0.8, 1.0, 0.4)
const TINT_GATE: Color = Color(0.65, 0.85, 1.0)
const TINT_ANKH: Color = Color(0.85, 0.7, 1.0)
const TINT_TOWN: Color = Color(0.95, 0.85, 0.5)
const TINT_HOME: Color = Color(1.0, 0.78, 0.55)
const TINT_SKY: Color = Color(0.55, 0.9, 0.95)
const TINT_PING: Color = Color(0.3, 1.0, 0.5)
const TINT_PLAYER: Color = Color(0.9, 0.95, 1.0)
const TINT_GUILD: Color = Color(0.62, 0.95, 0.78)
## The plaque's honest empty state. The zone row used to be fed a made-up
## place name when no zone resolved, so a player read a place that does not
## exist. A row with no zone says so. The words are OWNED by ZoneLabelLaw;
## this is the minimap's window onto them.
const NO_ZONE_TEXT: String = ZoneLabels.NO_ZONE_TEXT
## The full focus line, kept beside the drawn one: a long nearest-place label
## is trimmed on the plaque (an explicit ellipsis, never a cut word) and the
## whole string stays readable through `focus_text()`.
var _focus_full: String = "--"

## Components
var _disk: Control
var _clip_mask: Panel
var _map_texture: TextureRect
var _player_marker: Control
var _compass_label: Label
var _zoom_slider: HSlider
var _marker_container: Control
var _mask_texture: TextureRect
var _zone_label: Label
var _focus_label: Label
var _time_label: Label
## True once the plaque has read the live world clock (see `_seed_clock`).
var _clock_seeded: bool = false
## The words the plaque is showing. A minute tick compares against THIS and
## rewrites only when the time moved, so the readout is not rebuilt per frame.
var _clock_words: String = ""
var _layer_toggle_container: HFlowContainer
var _high_contrast: bool = false
var _context_menu: PopupMenu
var _zoom_index: int = 1  # Index into ZOOM_LEVELS (1.0 = index 1)

## State
var _player_position: Vector3 = Vector3.ZERO
## The body's facing as a world-space unit vector (the HUD's heading feed).
var _player_look: Vector3 = Vector3(0.0, 0.0, 1.0)
var _zoom_level: float = 1.0
var _minimap_size: Vector2 = Vector2(DISK_SIZE, DISK_SIZE)

## The local view basis (east/north on the player's tangent plane),
## refreshed when the body moves. Markers, clicks and the radar bake
## all read THIS frame -- a dot and the coast under it cannot disagree.
var _view_up: Vector3 = Vector3.UP
var _view_east: Vector3 = Vector3.RIGHT
var _view_north: Vector3 = Vector3.BACK
var _view_basis_pos: Vector3 = Vector3.ZERO
var _view_basis_ready: bool = false

## Radar bake state (see _bake_radar).
var _bake_origin: Vector3 = Vector3.ZERO
var _bake_east: Vector3 = Vector3.RIGHT
var _bake_north: Vector3 = Vector3.BACK
var _bake_up: Vector3 = Vector3.UP
var _bake_span: float = DISK_METERS * BAKE_COVERAGE
var _bake_busy: bool = false
var _bake_ready: bool = false
var _bake_gen: int = 0
## The planet frame the current bake was painted in (up, shell radius, centre).
## A floating-origin rebase or a teleport moves the BODY's up and radius while
## the body's world position stays near the origin, so the old position-only
## rebake test never fired and the disk kept the last region's paint (measured:
## the Sun Pans showed the Haven bake -- a flat mountain-grey disk).
var _bake_radius: float = 0.0
var _bake_center: Vector3 = Vector3.ZERO
var _bake_frame_valid: bool = false
## Coarse land-tint grid for the bake in flight (see _ensure_radar_tint).
var _radar_tint: PackedColorArray = PackedColorArray()
var _radar_tint_n: int = 0
var _radar_tint_rows: int = 0
## The CPU-side bake. Kept for the same reason world_map keeps
## _canvas_image: ImageTexture.get_image() has no rasterizer read-back
## under --headless, so a probe could not verify the face otherwise.
var _bake_image: Image = null
var _zone_texture: Texture2D = null
var _focus_accum: float = 0.0

## Layer visibility toggles
var _show_party: bool = true
var _show_npcs: bool = true
var _show_enemies: bool = true
var _show_quests: bool = true
var _show_pois: bool = true
var _show_vendors: bool = true
var _show_waypoints: bool = true
var _show_gates: bool = true
var _show_ankhs: bool = true
var _show_towns: bool = true
## The H chip: the places you own. A guildmate rides the friendly (P)
## layer instead, because a guildmate IS a friendly body.
var _show_home: bool = true
## The S chip: the sky roads (updraft columns and ancient launchers).
var _show_sky: bool = true

## Markers
var _entity_markers: Dictionary = {}  # entity_id -> marker_data

## Marker type constants
const MARKER_PARTY: int = 1
const MARKER_NPC: int = 2
const MARKER_ENEMY: int = 3
const MARKER_QUEST: int = 4
const MARKER_POI: int = 5
const MARKER_VENDOR: int = 6
const MARKER_WAYPOINT: int = 7
const MARKER_PING: int = 8
const MARKER_LOOT: int = 9
const MARKER_GATE: int = 10
const MARKER_ANKH: int = 11
const MARKER_TOWN: int = 12
## A player who is NOT in your party. `marker_type_for` used to return 0
## for them, which the HUD read as "draw nothing" -- so the disk never
## showed another player at all.
const MARKER_PLAYER: int = 13
## Your own house plot: a place you return to, not a quest.
const MARKER_HOUSE: int = 14
## A guildmate who is NOT in your party, drawn as a crest.
const MARKER_GUILD: int = 15
## A sky road: a standing updraft column or an ancient launcher.
const MARKER_SKY: int = 16

## Landmark markers synced from world data (towns/gates/ankhs):
## marker ids stay in _static_landmarks so the next zone sync can
## replace exactly this set without touching live entity markers.
var _static_landmarks: Array[String] = []

## Static pins are authored in the PLANET frame, not the body frame. A
## floating-origin rebase moves the world origin off the planet centre, so a
## pin kept in the origin frame ended up standing next to the rebased body
## (measured round 12 preview at the Sun Pans: the Haven town pin at (0,0,5)
## sat 5 m from the body near the origin and the plaque read "Haven Shore
## 5 m"). The pins are re-seated about the current planet centre whenever the
## centre or shell radius moves.
var _pin_frame_valid: bool = false
var _pin_frame_center: Vector3 = Vector3.ZERO
var _pin_frame_radius: float = 0.0
## A static pin this close to the body is the ground underfoot, not a place
## ahead: the focus line yields it to a live (quest / entity) marker.
const PIN_NEAR_EPS_M: float = 3.0

## Current zone ring (set by set_zone_id): the zone's seat direction and
## radius, drawn as a thin accent ring in the body frame and clipped to the
## disk. The north tick rides the same overlay.
var _zone_id: String = ""
var _zone_seat_dir: Vector3 = Vector3.ZERO
var _zone_radius_m: float = 0.0
## The player/view frame the radar plate was last laid out for. A stationary
## body with an unchanged view, zoom and disk needs neither a layout solve nor
## a zone-ring redraw; the marker arrow still follows the look above it.
var _marker_frame_valid: bool = false
var _marker_frame_pos: Vector3 = Vector3.ZERO
var _marker_frame_east: Vector3 = Vector3.ZERO
var _marker_frame_north: Vector3 = Vector3.ZERO
var _marker_frame_zoom: float = -1.0
var _marker_frame_size: Vector2 = Vector2.ZERO
var _marker_frame_center: Vector3 = Vector3.ZERO
var _marker_frame_radius: float = -1.0
const RING_INSET_PX: float = 4.0
const ZONE_RING_WIDTH: float = 1.5
const NORTH_TICK_LEN: float = 5.0
const NORTH_TICK_HALF_W: float = 4.0

signal waypoint_set(position: Vector3)
signal ping_sent(position: Vector3)
signal quest_track_requested(quest_id: String)
signal map_clicked(world_position: Vector3)
## Emitted when the map button is pressed (opens the full WorldMap).
## hud_layer wires this to WorldMap.toggle (round-6: the button never
## existed before -- the connect was a silent has_signal no-op).
signal map_button_pressed

func _ready() -> void:
	_setup_ui()
	_connect_signals()
	_setup_accessibility()
	# The disk draws the waypoint set too; it is not a "full map" feature.
	_sync_waypoints()
	# A HUD that boots with quests already accepted draws their pins on
	# the first frame (the integrator's poll keeps them fresh after).
	refresh_quest_pins()
	# The house plot you own is drawn from the same first frame.
	refresh_anchor_pins()
	# A hidden minimap (the show_minimap setting off) has nothing to draw:
	# visibility_changed is the one door its own visible flag uses, so the
	# per-frame marker/clock tick stops with the widget and resumes on show.
	visibility_changed.connect(_sync_visibility_process)
	_sync_visibility_process()

## The process gate of the disk: true while the widget is visible.
func _sync_visibility_process() -> void:
	set_process(visible)

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Map", "Nearby ground, pins and sky roads. M opens the full map.")
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	_high_contrast = high_contrast
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update zoom slider
	if _zoom_slider and is_instance_valid(_zoom_slider):
		_zoom_slider.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Update layer toggle buttons
	if _layer_toggle_container:
		for child in _layer_toggle_container.get_children():
			if child is Button:
				_tint_toggle_icon(child as Button)
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_apply_scaled_font(child as Control, "font_size", scale)

	# Update labels
	for label in [_compass_label, _zone_label, _focus_label, _time_label]:
		_apply_scaled_font(label, "font_size", scale)

	# Update context menu
	if _context_menu and is_instance_valid(_context_menu):
		_context_menu.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		_apply_scaled_font(_context_menu, "font_size", scale)


## Base size x scale, never the current size x scale: a second settings pass
## used to compound the minimap plaque's text (1.3x twice drew 1.69x).
func _apply_scaled_font(node: Node, key: String, scale: float) -> void:
	# Node, not Control: the context menu is a PopupMenu (a Window), which
	# carries the same font-size override API.
	if node == null or not is_instance_valid(node):
		return
	var base: int = int(node.get_meta("base_font_size", 0))
	if base <= 0:
		base = node.get_theme_font_size(key)
		if base > 0:
			node.set_meta("base_font_size", base)
	if base > 0:
		node.add_theme_font_size_override(key, int(round(float(base) * scale)))

func _setup_ui() -> void:
	name = "Minimap"
	# Placement authority is the host scene (hud_layer.tscn pins the
	# minimap top-right at y12..182). The old self-anchor moved the
	# widget DOWN 60px over the BuffBar/QuickAccessBar stack, which is
	# why the corner read as a garbled pile on the globe (feedback #4).
	# Only self-place when nothing anchored us yet (standalone/code
	# use): the scene root is a CanvasLayer, so parent-type checks do
	# not work here.
	var placed: bool = anchor_left != 0.0 or anchor_top != 0.0 or anchor_right != 0.0
	if not placed:
		set_anchors_preset(Control.PRESET_TOP_RIGHT)
		offset_left = -200
		offset_top = 12
		offset_right = -10
		offset_bottom = 12 + DISK_SIZE + PLAQUE_HEIGHT
	custom_minimum_size = Vector2(WIDGET_WIDTH, DISK_SIZE + PLAQUE_HEIGHT)

	# Main panel with circular mask
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(panel)

	# NO SLAB. This panel used to paint a 190x276 near-black box with a
	# "round" radius -- a tall pill wrapping the disk AND the plaque -- so a
	# 180 px circle sat inside a dark shape that covered that much world for
	# nothing (the reported "dark shape eating screen"). The panel still
	# exists because it stretches MapContainer, but it draws no ink: the
	# disk owns the face, the plaque rows keep their own outlines and chips.
	# The factory reads pad step "none" as the token fallback (space_md = 12),
	# NOT zero: the invisible plate pushed every plaque row 12 px down and
	# right, hung the disk 7 px past the widget's right edge and painted the
	# layer strip's second row 6 px BELOW the minimap's own rect. The panel
	# stretches MapContainer and draws no ink, so its margins are zero.
	var plate: StyleBoxFlat = UIStyles.create_panel_style(
		Color.TRANSPARENT, Color.TRANSPARENT, 0, "none", "none")
	plate.set_content_margin_all(0)
	panel.add_theme_stylebox_override("panel", plate)

	# Layout: PanelContainer stretches its direct child to the full
	# rect, so MapContainer (a plain Control) owns the whole widget and
	# places the disk + the plaque rows by hand. The disk is its own
	# clipped Control: the click inverse and the circular rim both
	# live there.
	var map_container := Control.new()
	map_container.name = "MapContainer"
	map_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(map_container)

	_disk = Control.new()
	_disk.name = "Disk"
	_disk.position = Vector2((WIDGET_WIDTH - DISK_SIZE) * 0.5, 4)
	_disk.size = Vector2(DISK_SIZE, DISK_SIZE)
	_disk.clip_contents = true
	map_container.add_child(_disk)

	# THE DISK IS A CIRCLE, AND IT CLIPS. A Panel whose stylebox is a filled
	# circle (radius "round") is used as the canvas mask: clip_children keeps
	# everything inside that circle, and because it draws as well it is also
	# the disk's face. One circle, one owner -- the face, the clip and the rim
	# cannot disagree.
	_clip_mask = Panel.new()
	_clip_mask.name = "ClipMask"
	_clip_mask.size = _minimap_size
	_clip_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip_mask.add_theme_stylebox_override("panel",
		UIStyles.create_solid_style(DISK_FACE, "round"))
	_clip_mask.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_disk.add_child(_clip_mask)

	_map_texture = TextureRect.new()
	_map_texture.name = "MapTexture"
	_map_texture.position = Vector2.ZERO
	_map_texture.size = _minimap_size
	_map_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_map_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip_mask.add_child(_map_texture)

	_marker_container = Control.new()
	_marker_container.name = "MarkerContainer"
	_marker_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The overlay (north tick + zone boundary ring) draws on the container's
	# own draw pass: above the radar face, below the markers and the arrow,
	# and clipped by the circular ClipMask like everything else on the disk.
	_marker_container.draw.connect(_draw_radar_overlay)
	_clip_mask.add_child(_marker_container)

	# Player marker (arrow with heading)
	_player_marker = _create_player_arrow()
	_player_marker.name = "PlayerMarker"
	_marker_container.add_child(_player_marker)

	# The circular rim rides ON TOP of the map and the markers: a mask
	# under the texture never showed (the texture covered it), which is
	# why the old disk read as a square with a circle painted behind.
	# Outside the circle is TRANSPARENT now (the ClipMask does the clipping),
	# so this is a rim, not a black box.
	_mask_texture = TextureRect.new()
	_mask_texture.name = "MaskTexture"
	_mask_texture.position = Vector2.ZERO
	_mask_texture.size = _minimap_size
	_mask_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mask_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_mask_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mask_texture.texture = _create_circular_mask()
	_disk.add_child(_mask_texture)

	# Compass label (N indicator)
	_compass_label = Label.new()
	_compass_label.name = "Compass"
	_compass_label.text = "N"
	_compass_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_label.offset_top = 6
	_compass_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_compass_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_compass_label.add_theme_constant_override("outline_size", 2)
	_compass_label.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
	_disk.add_child(_compass_label)

	# Zone name (plaque row 1)
	_zone_label = Label.new()
	_zone_label.name = "ZoneName"
	_zone_label.text = "Zone"
	_zone_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_zone_label.offset_top = DISK_SIZE + 6
	_zone_label.offset_bottom = DISK_SIZE + 20
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# A CENTERED label with `clip_text` loses BOTH ends of its text (it cuts
	# from each side toward the middle), which read `TARTER PLAIN` on a
	# narrow plaque. An explicit ellipsis is the one truncation a reader can
	# see and understand.
	_zone_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_zone_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_zone_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	_zone_label.add_theme_constant_override("outline_size", 1)
	_zone_label.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
	# Parented to MapContainer (a plain Control), never to the
	# PanelContainer: a container stretches every direct child to its
	# own rect, which is what buried the old rows over each other.
	map_container.add_child(_zone_label)

	# Readout (plaque row 2, left): the nearest named place and its range
	# -- or the body's lat/lon when nothing named is in range. The old
	# "X: 0, Y: 0" printed world-origin coordinates, which are shifted
	# and meaningless on a globe.
	_focus_label = Label.new()
	_focus_label.name = "FocusLabel"
	_focus_label.text = "--"
	_focus_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_focus_label.offset_left = 6
	_focus_label.offset_right = -64
	_focus_label.offset_top = DISK_SIZE + 22
	_focus_label.offset_bottom = DISK_SIZE + 36
	# `clip_text` cut a long nearest-place name mid-word (`Quest: General Mea`
	# on a real 800x450 frame). An ellipsis says "there is more" instead.
	_focus_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_focus_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_focus_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_focus_label.add_theme_constant_override("outline_size", 1)
	_focus_label.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
	map_container.add_child(_focus_label)

	# Time of day indicator (plaque row 2, right)
	_time_label = Label.new()
	_time_label.name = "TimeLabel"
	# NOT a time. The old literal `12:00` was read as the clock on a midnight
	# boot: `WorldService.time_changed` fires only on a PHASE flip, so a fresh
	# plaque kept its authored words for hours. `_seed_clock()` fills this from
	# the world's own clock as soon as the feed is connected.
	_time_label.text = ClockReadout.UNSET
	_time_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_time_label.offset_left = -62
	_time_label.offset_right = -6
	_time_label.offset_top = DISK_SIZE + 22
	_time_label.offset_bottom = DISK_SIZE + 36
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_time_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_time_label.add_theme_constant_override("outline_size", 1)
	_time_label.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
	map_container.add_child(_time_label)

	# Layer toggle buttons row. MUST live inside the map container (a
	# plain Control), never as a direct child of the PanelContainer:
	# containers stretch every child to fill their rect, which turned
	# this HBox row into a column of screen-tall color bars over the
	# map (play-day feedback #4 -- the "garbled minimap").
	# A FLOW container, not a single row: eleven 20 px chips need 240 px
	# and the widget is 190, so the tail of the row (M, the last layers)
	# used to be clipped away entirely. It wraps instead, and it lives
	# on the plaque BELOW the disk where nothing covers it.
	_layer_toggle_container = HFlowContainer.new()
	_layer_toggle_container.name = "LayerToggles"
	_layer_toggle_container.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_layer_toggle_container.offset_left = 5
	_layer_toggle_container.offset_right = -5
	_layer_toggle_container.offset_top = DISK_SIZE + 56
	_layer_toggle_container.offset_bottom = DISK_SIZE + PLAQUE_HEIGHT - 6
	_layer_toggle_container.add_theme_constant_override("h_separation", UIStyles.space("xs"))
	_layer_toggle_container.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	map_container.add_child(_layer_toggle_container)

	_build_layer_toggles()

	# World Map button (round-6, item 9): the full map had NO opener --
	# hud_layer connected a map_button_pressed signal that never existed
	# (a silent has_signal no-op). A real button emits it; hud_layer toggles
	# the WorldMap. Keyboard users have the M hotkey; this is the visible
	# (touch) path.
	#
	# It sits in the ZOOM row, not in the layer strip (round 78). As the
	# strip's 13th chip it wrapped onto a THIRD row that the plaque cannot
	# hold -- a lone gold chip painted below the plaque in
	# artifacts/play/round77/crop_minimap.png. The 12 layer chips fill two
	# rows at the measured strip width; the map is a different action, so it
	# gets its own seat beside the slider.
	var map_btn := Button.new()
	map_btn.name = "MapButton"
	map_btn.tooltip_text = "Open World Map (M)"
	UIStyles.apply_accessibility(map_btn, "Open World Map", "Opens the world map (M)")
	map_btn.focus_mode = Control.FOCUS_ALL
	map_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	map_btn.offset_left = -CHIP_SIZE.x - 6
	map_btn.offset_right = -6
	map_btn.offset_top = DISK_SIZE + 36
	map_btn.offset_bottom = DISK_SIZE + 36 + CHIP_SIZE.y
	UIStyles.apply_overlay_button(map_btn, UIStyles.COLORS.accent_gold, 1, "sm", "xs")
	_apply_toggle_icon(map_btn, "map", UIStyles.COLORS.accent_gold)
	_compact_chip(map_btn)
	map_btn.pressed.connect(func(): map_button_pressed.emit())
	map_container.add_child(map_btn)

	# Zoom slider
	_zoom_slider = HSlider.new()
	_zoom_slider.name = "ZoomSlider"
	UIStyles.apply_accessibility(_zoom_slider, "Minimap zoom", "Adjusts the minimap zoom level")
	_zoom_slider.min_value = 0
	_zoom_slider.max_value = ZOOM_LEVELS.size() - 1
	_zoom_slider.value = _zoom_index
	_zoom_slider.step = 1
	_zoom_slider.set_anchors_preset(Control.PRESET_TOP_WIDE)
	# Plaque row 3: under the readout, above the chips. Across the top of
	# the disk it sat on the compass "N" and the map itself.
	_zoom_slider.offset_top = DISK_SIZE + 38
	_zoom_slider.offset_bottom = DISK_SIZE + 50
	_zoom_slider.offset_left = 22
	# The map chip sits at this row's right end (round 78), so the slider
	# stops short of it instead of running under the chip.
	_zoom_slider.offset_right = -CHIP_SIZE.x - 12
	_zoom_slider.focus_mode = Control.FOCUS_ALL
	_zoom_slider.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, false))
	_zoom_slider.value_changed.connect(_on_zoom_changed)
	map_container.add_child(_zoom_slider)

	# Context menu for right-click
	_context_menu = PopupMenu.new()
	_context_menu.name = "MapContextMenu"
	_context_menu.add_item("Set Waypoint", 1)
	_context_menu.add_item("Ping Location", 2)
	_context_menu.add_separator()
	_context_menu.add_item("Track Quest", 3)
	_context_menu.add_item("Show on World Map", 4)
	_context_menu.id_pressed.connect(_on_context_menu_action)
	add_child(_context_menu)

	# Handle mouse input for zoom and right-click
	_disk.gui_input.connect(_on_map_gui_input)
	# The map's secondary action is a context menu on a right click. A finger
	# has no right button, so the same menu opens on a long press. (Zoom needs
	# no gesture: the ZoomSlider below is the touch path for the wheel.)
	SecondaryGesture.attach(_disk, _show_context_menu)

## THE RIM: an overlay drawn ABOVE the map and the markers -- opaque
## outside the circle, a 2 px rim, fully transparent inside. The old
## mask sat UNDER the texture (so it never showed) and the "circle"
## was really the panel's corner radius, which is why the disk read
## as a square map with a round frame painted behind it.
func _create_circular_mask() -> Texture2D:
	var size := int(_minimap_size.x)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size / 2.0, size / 2.0)
	var radius := size / 2.0 - 1.0
	# Transparent, never a fill: painting the corners here made a SQUARE
	# backdrop around the circle (the other half of the dark shape). The
	# clip lives in _clip_mask, so the only ink this texture owns is the rim.
	var outside := Color.TRANSPARENT
	var rim := UIStyles.COLORS.border
	for x in range(size):
		for y in range(size):
			var dist := Vector2(x, y).distance_to(center)
			if dist > radius:
				img.set_pixel(x, y, outside)
			elif dist > radius - 2.0:
				img.set_pixel(x, y, rim)
			else:
				img.set_pixel(x, y, Color.TRANSPARENT)
	return ImageTexture.create_from_image(img)

func _create_player_arrow() -> Control:
	var container = Control.new()
	container.custom_minimum_size = Vector2(16, 16)
	container.set_pivot_offset(Vector2(8, 8))

	var arrow := Polygon2D.new()
	arrow.name = "Arrow"
	var points = PackedVector2Array([Vector2(0, -8), Vector2(5, 4), Vector2(0, 2), Vector2(-5, 4)])
	arrow.polygon = points
	var arrow_color = UIStyles.COLORS.accent_gold
	arrow.color = arrow_color
	container.add_child(arrow)

	# Outline
	var outline := Polygon2D.new()
	outline.name = "Outline"
	var outline_points = PackedVector2Array([Vector2(0, -9), Vector2(6, 5), Vector2(0, 3), Vector2(-6, 5)])
	outline.polygon = outline_points
	outline.color = UIStyles.COLORS.shadow
	container.add_child(outline)
	outline.z_index = -1

	return container

func _build_layer_toggles() -> void:
	var layers = [
		{"key": "party", "tooltip": "Party Members", "color": UIStyles.COLORS.info, "default": true},
		{"key": "npcs", "tooltip": "NPCs", "color": UIStyles.COLORS.success, "default": true},
		{"key": "enemies", "tooltip": "Enemies", "color": UIStyles.COLORS.error, "default": true},
		{"key": "quests", "tooltip": "Quest Objectives", "color": UIStyles.COLORS.warning, "default": true},
		{"key": "pois", "tooltip": "Points of Interest", "color": UIStyles.COLORS.accent_gold, "default": true},
		{"key": "vendors", "tooltip": "Vendors", "color": TINT_VENDOR, "default": true},
		{"key": "waypoints", "tooltip": "Waypoints", "color": UIStyles.COLORS.accent_gold, "default": true},
		{"key": "gates", "tooltip": "Gates & Stones", "color": TINT_GATE, "default": true},
		{"key": "ankhs", "tooltip": "Ankhs", "color": TINT_ANKH, "default": true},
		{"key": "towns", "tooltip": "Towns", "color": TINT_TOWN, "default": true},
		{"key": "home", "tooltip": "Your House", "color": TINT_HOME, "default": true},
		{"key": "sky", "tooltip": "Sky Roads", "color": TINT_SKY, "default": true},
	]

	for layer in layers:
		var btn := Button.new()
		btn.name = "Toggle_%s" % layer.key
		UIStyles.apply_accessibility(btn, layer.tooltip, "Minimap layer")
		btn.toggle_mode = true
		btn.button_pressed = layer.default
		btn.custom_minimum_size = Vector2(CHIP_SIZE.x, CHIP_SIZE.y)
		btn.tooltip_text = layer.tooltip
		btn.focus_mode = Control.FOCUS_ALL
		# A layer toggle wears its layer's colour; the pressed state fills it,
		# so ON is legible without a second stylebox. The factory runs BEFORE
		# the icon tint, because the ON mark's ink is picked from that fill.
		UIStyles.apply_overlay_button(btn, layer.color, 1, "sm", "xs")
		_apply_toggle_icon(btn, layer.key, layer.color)
		_compact_chip(btn)

		btn.toggled.connect(_on_layer_toggled.bind(layer.key))
		_layer_toggle_container.add_child(btn)

## One chip, one silhouette: the icon is the label, the spoken name comes from
## apply_accessibility. The tint is the layer's own colour, so the strip still
## reads as ten meanings rather than ten identical marks; high contrast trades
## those hues for the palette's text colour, which is what that mode is for.
func _apply_toggle_icon(btn: Button, icon_name: String, layer_color: Color) -> void:
	var tex: Texture2D = load("%s/%s.png" % [TOGGLE_ICON_DIR, icon_name])
	if tex == null:
		var log := get_node_or_null("/root/GameLog")
		if log != null:
			log.warn("Minimap: no icon for layer %s" % icon_name)
		return
	btn.icon = tex
	btn.expand_icon = true
	# icon_max_width is a THEME CONSTANT on Button, not a property; assigning it
	# errors and silently skips the tint below.
	btn.add_theme_constant_override("icon_max_width", int(CHIP_ICON_PX))
	btn.set_meta("layer_color", layer_color)
	_tint_toggle_icon(btn)

## Re-read the layer's colour from the chip itself: the accessibility pass has
## only the button, and tinting from the CURRENT icon colour would make the
## high-contrast hue sticky once it had been applied.
func _tint_toggle_icon(btn: Button) -> void:
	var layer_color: Color = btn.get_meta("layer_color", UIStyles.COLORS.text_primary)
	var tint: Color = layer_color
	if _high_contrast:
		tint = UIStyles.get_effective_colors(true).get("text_primary", layer_color)
	# OFF: the layer's hue on the dark chip. ON: the chip FILLS with that same
	# hue (`apply_overlay_button` paints the pressed state `accent.darkened(
	# 0.35)`), so a same-hue glyph sinks into its own fill -- a 640x360 frame
	# showed thirteen chips as plain coloured squares with no readable mark
	# (round 78). The pressed glyph takes a PALETTE ink, picked as the one
	# farther from the fill it sits on.
	for state in ["normal", "hover", "focus"]:
		btn.add_theme_color_override("icon_%s_color" % state, tint)
	btn.add_theme_color_override("icon_pressed_color", _on_chip_ink(_chip_fill(btn, layer_color)))


## The pressed fill a chip really paints, read off the stylebox the factory
## gave it -- never a second copy of `accent.darkened(0.35)`.
func _chip_fill(btn: Button, fallback: Color) -> Color:
	var box: StyleBox = btn.get_theme_stylebox("pressed")
	if box is StyleBoxFlat:
		return (box as StyleBoxFlat).bg_color
	return fallback


## The ON mark's ink: the palette ink farther from the chip's filled surface.
## A layer hue is mid-tone once darkened, so one palette ink is always clear of
## it; a same-hue glyph never is.
func _on_chip_ink(fill: Color) -> Color:
	var dark: Color = UIStyles.COLORS.background_dark
	var light: Color = UIStyles.COLORS.text_primary
	if _high_contrast:
		var hc: Dictionary = UIStyles.get_effective_colors(true)
		dark = hc.get("background", dark)
		light = hc.get("text_primary", light)
	return dark if _lum_gap(dark, fill) >= _lum_gap(light, fill) else light


static func _lum_gap(a: Color, b: Color) -> float:
	return absf(_luminance(a) - _luminance(b))


static func _luminance(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

## The overlay chip's default padding is sized for a HUD bar, not for an
## eleven-glyph strip: at that padding each chip is ~30 px tall, so two
## rows overflowed the plaque. One glyph needs one glyph's box.
func _compact_chip(btn: Button) -> void:
	if btn == null:
		return
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	for state in ["normal", "hover", "pressed", "focus"]:
		var box: StyleBox = btn.get_theme_stylebox(state)
		if box is StyleBoxFlat:
			(box as StyleBoxFlat).set_content_margin_all(1)

func _on_layer_toggled(key: String, pressed: bool) -> void:
	match key:
		"party": _show_party = pressed
		"npcs": _show_npcs = pressed
		"enemies": _show_enemies = pressed
		"quests": _show_quests = pressed
		"pois": _show_pois = pressed
		"vendors": _show_vendors = pressed
		"waypoints": _show_waypoints = pressed
		"gates": _show_gates = pressed
		"ankhs": _show_ankhs = pressed
		"towns": _show_towns = pressed
		"home": _show_home = pressed
		"sky": _show_sky = pressed
	_update_visible_markers()

func _on_zoom_changed(value: float) -> void:
	_set_zoom_index(int(value))

## ONE zoom setter: the slider, the wheel and set_zoom all land here, so
## the level, the slider and the rebake can never disagree.
func _set_zoom_index(index: int) -> void:
	_zoom_index = clampi(index, 0, ZOOM_LEVELS.size() - 1)
	_zoom_level = ZOOM_LEVELS[_zoom_index]
	if _zoom_slider != null and int(_zoom_slider.value) != _zoom_index:
		_zoom_slider.value = _zoom_index
	_update_marker_positions()
	# The bake covers 1.5 disks, and a disk is DISK_METERS * zoom wide:
	# at a new zoom the window is the wrong size, so repaint it.
	if _zone_texture == null:
		_bake_ready = false
		_start_radar_bake()

func _on_map_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom_index(_zoom_index + 1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom_index(_zoom_index - 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_show_context_menu(event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_handle_left_click(event.position)

func _handle_left_click(local_pos: Vector2) -> void:
	if _disk == null:
		return
	var world_pos := draw_position_to_world(local_pos)
	map_clicked.emit(world_pos)
	# THE DISK IS A LENS, NOT AN EDITOR: a left click opens the full map
	# looking at that spot. Right-click keeps the waypoint/ping menu, so
	# the disk no longer swallows taps that went nowhere (nothing listened
	# to map_clicked, so the click was dead).
	if WorldMap.instance != null and WorldMap.instance.has_method("show_position"):
		WorldMap.instance.show_position(world_pos)

func _show_context_menu(local_pos: Vector2) -> void:
	if _disk == null:
		return
	var world_pos := draw_position_to_world(local_pos)

	# Place it where the gesture happened, not where the mouse is: on touch
	# the mouse is wherever the last touch left it.
	_context_menu.global_position = _disk.get_global_rect().position + local_pos
	_context_menu.popup()
	_context_menu.set_meta("world_pos", world_pos)

func _on_context_menu_action(item_id: int) -> void:
	var world_pos: Vector3 = _context_menu.get_meta("world_pos", Vector3.ZERO)
	match item_id:
		1: waypoint_set.emit(world_pos)
		2: ping_sent.emit(world_pos)
		3: _open_quest_tracker(world_pos)
		4: _open_world_map(world_pos)


## Map click law: a waypoint_set click creates + activates a waypoint
## through WaypointService, which lights the world beacon (the sky
## pillar) and refreshes the active-waypoint map marker.
func _on_waypoint_set(world_pos: Vector3) -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var ws: Node = (ml as SceneTree).root.get_node_or_null("WaypointService")
	if ws == null or PlayerManager == null:
		return
	var pid := str(PlayerManager.get_local_player_id()) if PlayerManager.has_method("get_local_player_id") else ""
	if pid == "":
		return
	var created: Dictionary = ws.call("create_waypoint", pid, "Marker", world_pos, "")
	if not bool(created.get("success", false)):
		_created_failed_toast(pid, str(created.get("message", "Waypoint failed")))
		return
	var wpid := str(created.get("waypoint", {}).get("id", ""))
	if wpid != "" and ws.has_method("activate_waypoint"):
		ws.call("activate_waypoint", pid, wpid)
	# Landmark sync law: the active waypoint's map marker refreshes
	# immediately (the next zone sync repacks the whole list).
	if not _static_landmarks.has("LANDMARK_active_waypoint"):
		_static_landmarks.append("LANDMARK_active_waypoint")
	add_marker("LANDMARK_active_waypoint", world_pos, MARKER_WAYPOINT, "Marker")


## The creation failure needs to surface even when the service's own
## notify misses (rate-limit returns a message, not a toast).
func _created_failed_toast(_pid: String, text: String) -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var notif: Node = (ml as SceneTree).root.get_node_or_null("NotificationService")
	if notif != null and notif.has_method("notify"):
		# Kind 0 = INFO (NotificationService.NotificationType.INFO, kept
		# numeric so a missing autoload cannot poison script boots).
		notif.notify(0, text, "Minimap", "waypoint_fail", {})

func _open_quest_tracker(position: Vector3) -> void:
	var _tree := Engine.get_main_loop() as SceneTree
	var quest_service := _tree.root.get_node_or_null(NodePath("QuestService")) if _tree and _tree.root else null
	if quest_service and quest_service.has_method("get_quests_near_position"):
		var quests = quest_service.get_quests_near_position(position, 50.0)
		if quests.size() > 0:
			quest_track_requested.emit(quests[0].get("id", ""))

func _open_world_map(position: Vector3) -> void:
	# WorldMap is a class_name singleton (static instance), not an autoload.
	if WorldMap.instance and WorldMap.instance.has_method("show_position"):
		WorldMap.instance.show_position(position)

func _connect_signals() -> void:
	# Map-click waypoint law: clicks own the waypoint set flow.
	if not waypoint_set.is_connected(_on_waypoint_set):
		waypoint_set.connect(_on_waypoint_set)
	# WAYPOINT MARKERS: WaypointService owns the data, the disk mirrors it
	# (create/delete/re-colour/activate all re-sync through this one hook).
	var wsvc := _waypoint_service()
	if wsvc != null:
		for sig_name in ["waypoint_created", "waypoint_updated", "waypoint_deleted",
				"waypoints_cleared", "waypoint_activated", "waypoint_deactivated"]:
			if not wsvc.has_signal(sig_name):
				continue
			var wp_cb := Callable(self, "_on_waypoints_changed")
			if not wsvc.is_connected(sig_name, wp_cb):
				wsvc.connect(sig_name, wp_cb)
	var _tree := Engine.get_main_loop() as SceneTree
	var zone_manager := _tree.root.get_node_or_null(NodePath("ZoneManager")) if _tree and _tree.root else null
	# NO early return: a HUD booted without ZoneManager still needs the
	# time and entity feeds below (the old `return` here silently left
	# the minimap with no markers and no clock on such a boot).
	if zone_manager != null:
		if zone_manager.has_signal("zone_loaded"):
			if not zone_manager.zone_loaded.is_connected(_on_zone_loaded):
				zone_manager.zone_loaded.connect(_on_zone_loaded)
		if zone_manager.has_signal("player_entered_zone"):
			if not zone_manager.player_entered_zone.is_connected(_on_player_entered_zone):
				zone_manager.player_entered_zone.connect(_on_player_entered_zone)

	# Time of day comes from WorldService (no TimeOfDay service exists).
	var world_service := _tree.root.get_node_or_null(NodePath("WorldService")) if _tree and _tree.root else null
	if world_service and world_service.has_signal("time_changed"):
		if not world_service.time_changed.is_connected(_on_time_changed):
			world_service.time_changed.connect(_on_time_changed)
	# A phase signal is not a clock: seed the words from the live hour now, so
	# the plaque is never the UNSET placeholder while the world has a time.
	_seed_clock()

	var entity_service := _tree.root.get_node_or_null(NodePath("EntityService")) if _tree and _tree.root else null
	if entity_service and entity_service.has_signal("entity_spawned"):
		entity_service.entity_spawned.connect(_on_entity_spawned)
	# The despawn-side signal is entity_unregistered(entity, metadata)
	# -- EntityService has no "entity_despawned" signal, so the old
	# guarded connect silently never fired and markers piled up.
	if entity_service and entity_service.has_signal("entity_unregistered"):
		if not entity_service.entity_unregistered.is_connected(_on_entity_despawned):
			entity_service.entity_unregistered.connect(_on_entity_despawned)

func _on_zone_loaded(zone_data) -> void:
	_apply_zone_backdrop(zone_data)
	_sync_waypoints()

func _on_player_entered_zone(_player, zone) -> void:
	_apply_zone_backdrop(zone)

## Shared backdrop + landmark sync for both zone-entry routes.
## The zone argument is retained for the caller's signature, but every
## marker now comes from its owner's book (zones from ZoneManager, gates
## from WorldAnchorPins.gateway_pins), so nothing here reads the record.
func _sync_static_landmarks(_zone_data) -> void:
	if not _marker_container:
		return
	for lid in _static_landmarks:
		remove_marker(lid)
	_static_landmarks.clear()
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var tree := ml as SceneTree
	var root := tree.root
	# Window has no get_nodes_in_group -- the GROUPS live on the
	# SceneTree itself (the root-node call threw on every sync).
	var seen := {}

	# Towns: safe, non-instanced zones with a bind point read as
	# settlements. Name rides the marker label.
	if ZoneManager != null and ZoneManager.has_method("get_all_zones"):
		for zone in ZoneManager.get_all_zones():
			if zone == null:
				continue
			var zid := str(zone.get("id"))
			if zid == "":
				continue
			# Two-arg Resource.get() throws in 4.7 (single-arg only).
			var is_instanced_v: Variant = zone.get("is_instanced")
			var pvp_mode_v: Variant = zone.get("pvp_mode")
			if (is_instanced_v != null and bool(is_instanced_v)) \
					or (pvp_mode_v != null and int(pvp_mode_v) != 0):
				continue
			var bind: Vector3 = Vector3.ZERO
			if "bind_point" in zone:
				bind = zone.bind_point
			if bind == Vector3.ZERO:
				continue
			var tm_name: String = "Town"
			if "display_name" in zone:
				tm_name = str(zone.display_name)
			var tm_lm = _atlas_landmark_for_zone(zid)
			if tm_lm != null:
				tm_name = str(tm_lm.get("display_name"))
			var key := "LANDMARK_town_" + zid
			if seen.has(key):
				continue
			seen[key] = true
			_add_static_pin(key, bind, zid, MARKER_TOWN, tm_name)
			_static_landmarks.append(key)

	# Gates: the ONE gateway book (WorldAnchorPins.gateway_pins) -- the
	# placement law, the atlas name and the refusal all live there. This loop
	# used to walk DataService itself, filter by the current zone id and
	# rename the gate from the atlas, so the disk said "Haven Shore" where
	# the full map said "Village Center Waypoint" for the same gate. The disk
	# projects markers by DISTANCE, so a zone filter only hid a gate whose
	# zone record was stale.
	for gate_pin_v in WorldAnchorPins.gateway_pins():
		if not (gate_pin_v is Dictionary):
			continue
		var gate_pin: Dictionary = gate_pin_v
		var gkey := str(gate_pin.get("id", ""))
		var gpos: Variant = gate_pin.get("position")
		if gkey == "" or not (gpos is Vector3) or seen.has(gkey):
			continue
		seen[gkey] = true
		_add_static_pin(gkey, gpos, str(gate_pin.get("zone_id", "")), MARKER_GATE, str(gate_pin.get("label", "")))
		_static_landmarks.append(gkey)

	# Ankhs: live respawn anchors in the running scene.
	for ankh in tree.get_nodes_in_group("ankhs"):
		if ankh == null or not is_instance_valid(ankh):
			continue
		var ak_id: String = str(ankh.ankh_id) if "ankh_id" in ankh else ankh.name
		var ak_name: String = str(ankh.display_name) if "display_name" in ankh else "Ankh"
		var akey := "LANDMARK_ankh_" + ak_id
		if seen.has(akey):
			continue
		seen[akey] = true
		_add_static_pin(akey, ankh.global_position, "", MARKER_ANKH, ak_name, ankh)
		_static_landmarks.append(akey)

	# The active waypoint rides the waypoint layer, BotW-style.
	if WaypointService != null and PlayerManager != null:
		var pid := str(PlayerManager.get_local_player_id()) if PlayerManager.has_method("get_local_player_id") else ""
		var active: Dictionary = WaypointService.get_active_waypoint(pid) if pid != "" else {}
		if not active.is_empty():
			var wpos := Vector3(float(active.get("position_x", 0.0)), float(active.get("position_y", 0.0)), float(active.get("position_z", 0.0)))
			add_marker("LANDMARK_active_waypoint", wpos, MARKER_WAYPOINT, str(active.get("name", "Waypoint")))
			_static_landmarks.append("LANDMARK_active_waypoint")


## ATLAS LAW (labs/prd-world.md sec. 2.1): the minimap is a player-centred
## radar, so it does not plot sphere directions -- but the NAME on a zone
## or gateway marker comes from the atlas when one exists, so a place is
## never labelled two different ways by two systems.
func _atlas_landmark_for_zone(zid: String):
	if zid == "" or DataService == null or not DataService.has_method("get_all_landmarks"):
		return null
	for lm in DataService.get_all_landmarks():
		if lm != null and str(lm.get("zone_id")) == zid:
			return lm
	return null

## A ROOM IS ITS OWN MAP. A dungeon room is not a patch of the globe: its floor
## line is authored in the room's own frame and lies on the village's surface
## in world coordinates. The world map painted around the body therefore drew
## the village meadow inside the room (round-137 pixel receipt), and the
## world's own landmarks sat on the room's plate. A room gets its own plate --
## the room's ink, no terrain, no world landmarks -- and the world map comes
## back when the body leaves.
func _is_room_record(zone_data) -> bool:
	if zone_data == null or not ("id" in zone_data):
		return false
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree) or (ml as SceneTree).root == null:
		return false
	var zm = (ml as SceneTree).root.get_node_or_null(NodePath("ZoneManager"))
	if zm == null or not zm.has_method("is_room_id"):
		return false
	return bool(zm.is_room_id(str(zone_data.id)))


## The room's own plate: a dark grid in the room's ink, sized to the disk.
func _paint_room_plate(zone_data) -> void:
	if _map_texture == null:
		return
	var ink: Color = UIStyles.COLORS.background_dark
	if zone_data != null and "ambient_light_color" in zone_data:
		ink = (zone_data.ambient_light_color as Color).lightened(0.20).darkened(0.35)
	var px: int = 64
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	for y in range(px):
		for x in range(px):
			var c: Color = ink.lightened(0.08) if (x % 16 == 0 or y % 16 == 0) else ink
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_bake_gen += 1
	_bake_busy = false
	_bake_ready = false
	_zone_texture = tex
	_map_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_map_texture.texture = tex
	_map_texture.position = Vector2.ZERO
	_map_texture.size = _minimap_size


func _apply_zone_backdrop(zone_data) -> void:
	# A ROOM IS ITS OWN MAP (see _paint_room_plate): no world terrain, no world
	# landmarks; the room's own plate and the room's own bodies.
	if _is_room_record(zone_data):
		_paint_room_plate(zone_data)
		for lid in _static_landmarks:
			remove_marker(lid)
		_static_landmarks.clear()
		_zone_id = ""
		_zone_seat_dir = Vector3.ZERO
		_zone_radius_m = 0.0
		if _marker_container != null and is_instance_valid(_marker_container):
			_marker_container.queue_redraw()
		return
	# A zone that ships a real minimap texture (the planar maps) keeps
	# it; the globe zones ship none, so the radar paints the terrain
	# law around the player.
	_zone_texture = null
	if zone_data != null and "minimap_texture" in zone_data:
		_zone_texture = zone_data.minimap_texture
	if _zone_texture != null:
		_bake_ready = false
		_map_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_map_texture.texture = _zone_texture
		_map_texture.position = Vector2.ZERO
		_map_texture.size = _minimap_size
	else:
		_start_radar_bake()
	_sync_static_landmarks(zone_data)

## WorldService.time_changed emits (time_of_day: String, hour: int);
## the local set_time_of_day(hour, minute) path reuses this slot. Both
## args arrive as Variant here and are coerced, so one slot serves both
## callers without the String->int conversion error seen in full boot.
func _on_time_changed(_time_of_day, hour) -> void:
	if _time_label == null:
		return
	write_clock(int(hour), _world_minute())


## THE MINUTE TICK (round 100). `time_changed` fires only when the PHASE flips
## (dawn / day / dusk / night), so a plaque that listened to it alone could read
## 03:00 at 03:59 -- measured: up to one hour of lag inside a single phase. The
## 2 Hz readout tick re-reads the world's OWN minute and passes it here; this
## writer is the one place the plaque's words change, and it does nothing when
## the time has not moved (no per-frame string rebuild).
func write_clock(hour: int, minute: int) -> void:
	if _time_label == null:
		return
	var words: String = ClockReadout.words(hour, minute)
	if words == _clock_words and _time_label.text == words:
		return
	_clock_words = words
	_time_label.text = words


## Read the world clock once and hand it to `write_clock`. A body with no clock
## keeps the UNSET placeholder rather than a fabricated 00:00.
func _tick_clock() -> void:
	var ws := _world_service()
	if ws == null or not ws.has_method("get_current_hour"):
		return
	write_clock(int(ws.get_current_hour()), _world_minute())


## The world's own minute. `time_changed` carries the hour only (the phase is
## the signal's granularity), so the minutes come from the ONE clock owner
## (`WorldService.world_time_minutes`) instead of a second UI timer that would
## drift from the sky.
func _world_minute() -> int:
	var ws := _world_service()
	if ws == null or not ("world_time_minutes" in ws):
		return 0
	return int(ws.get("world_time_minutes")) % 60


## Seed the plaque from the live clock. Called when the feed connects and again
## on the first `_process`, so a HUD built before the world clock exists still
## reads the right hour once (and never shows the UNSET placeholder after).
func _seed_clock() -> void:
	if _time_label == null:
		return
	var ws := _world_service()
	if ws == null or not ws.has_method("get_current_hour"):
		return
	write_clock(int(ws.get_current_hour()),
		(int(ws.get("world_time_minutes")) if "world_time_minutes" in ws else 0) % 60)
	_clock_seeded = ClockReadout.is_time(_time_label.text)


## The service, resolved the way the connect block does (no autoload name).
func _world_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("WorldService"))

func _on_entity_spawned(entity, _metadata) -> void:
	if not is_instance_valid(entity):
		return
	var marker_type := marker_type_for(entity)
	if marker_type == 0:
		return
	add_marker(entity.entity_id, entity.global_position, marker_type, entity.get("display_name", ""))

## THE ONE CLASSIFIER. Every marker source routes through here (the
## minimap's EntityService hook and the HUD integrator's player_joined
## hook), so a loot drop can never draw as a quest "!", and a player
## outside the party can never draw as a party dot. 0 = no marker.
func marker_type_for(entity) -> int:
	if entity == null or not is_instance_valid(entity):
		return 0
	var entity_type: Variant = entity.get("entity_type")
	match entity_type:
		Entity.EntityType.PLAYER:
			# The relation law is shared (WorldAnchorPins.player_relation);
			# this disk only decides which glyph a relation wears. A
			# guildmate is a friendly body -- it rides the P layer.
			var relation: int = WorldAnchorPins.player_relation(str(entity.entity_id))
			if relation == WorldAnchorPins.RELATION_PARTY:
				return MARKER_PARTY
			if relation == WorldAnchorPins.RELATION_GUILD:
				return MARKER_GUILD
			return MARKER_PLAYER
		Entity.EntityType.NPC:
			return _npc_marker_type(entity)
		Entity.EntityType.ENEMY:
			return MARKER_ENEMY
	return 0

func _on_entity_despawned(entity, _metadata = null) -> void:
	# Payload is (entity Node, SpawnMetadata): pull the marker key off
	# the node, not a bare id string.
	if entity == null or not ("entity_id" in entity):
		return
	remove_marker(entity.entity_id)

func _process(delta: float) -> void:
	# A clock built before the world clock existed keeps the UNSET placeholder
	# until the feed lands; one flag stops the per-frame retry once it has.
	if not _clock_seeded:
		_seed_clock()
	_update_player_marker()
	_update_marker_positions()
	# The readout is a 2 Hz label, not a per-frame string rebuild. The clock
	# rides the same tick: a phase signal is not a minute hand.
	_focus_accum += delta
	if _focus_accum >= 0.5:
		_focus_accum = 0.0
		_update_focus_label()
		_tick_clock()

func _update_player_marker() -> void:
	if not _player_marker:
		return
	var center := _minimap_size / 2.0
	var next_pos := center - Vector2(8, 8)
	if _player_marker.position != next_pos:
		_player_marker.position = next_pos
	# NORTH-UP law: the disk never rotates, the arrow does. The HUD feeds the
	# body's look as a VECTOR; project it onto the LOCAL tangent plane and read
	# the bearing there. The old law took a scalar atan2(look.x, look.z) and
	# rebuilt (sin, 0, cos) from it, which drops the look's vertical component
	# -- on a globe that rebuilt vector is NOT the body's facing, so the arrow
	# sat up to 90 deg off by latitude.
	_ensure_view_basis()
	var look: Vector3 = _player_look
	var flat: Vector3 = look - _view_up * look.dot(_view_up)
	var east_m := flat.dot(_view_east)
	var north_m := flat.dot(_view_north)
	if absf(east_m) + absf(north_m) > 0.0001:
		var next_rot: float = atan2(east_m, north_m)
		if not is_equal_approx(_player_marker.rotation, next_rot):
			_player_marker.rotation = next_rot
	var frame_center := _body_planet_center()
	var frame_radius := _planet_radius()
	var frame_changed: bool = not _marker_frame_valid \
		or _marker_frame_pos != _player_position \
		or _marker_frame_east != _view_east \
		or _marker_frame_north != _view_north \
		or _marker_frame_zoom != _zoom_level \
		or _marker_frame_size != _minimap_size \
		or _marker_frame_center != frame_center \
		or not is_equal_approx(_marker_frame_radius, frame_radius)
	if not frame_changed:
		return
	_marker_frame_valid = true
	_marker_frame_pos = _player_position
	_marker_frame_east = _view_east
	_marker_frame_north = _view_north
	_marker_frame_zoom = _zoom_level
	_marker_frame_size = _minimap_size
	_marker_frame_center = frame_center
	_marker_frame_radius = frame_radius
	_layout_radar_texture()
	# The zone ring is anchored to the body frame, so it scrolls with the player.
	if _marker_container != null and is_instance_valid(_marker_container) and _zone_radius_m > 0.0:
		_marker_container.queue_redraw()

## The disk's world-to-pixel scale (player-centered view law).
func _disk_scale() -> float:
	return (_minimap_size.x / DISK_METERS) * _zoom_level

## Screen position -> world position. The exact inverse of the marker
## law: screen x grows east, screen y grows SOUTH (so north is -y).
## The old inverse added the pixel delta to the world XZ -- a click 100
## px up "set a waypoint" north-west of where the player saw it.
func draw_position_to_world(local_pos: Vector2) -> Vector3:
	_ensure_view_basis()
	var center := _minimap_size / 2.0
	var rel := (local_pos - center) / maxf(_disk_scale(), 0.0001)
	return _player_position + _view_east * rel.x - _view_north * rel.y

## THE ROOM IN WHICH THE LOCAL BODY STANDS, or "" on the globe. ONE read of
## "is the body in a room" for the minimap's room rules (the plate and the
## markers), so the two can never disagree.
func _local_room_zone() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return ""
	var zm = tree.root.get_node_or_null(NodePath("ZoneManager"))
	if zm == null or not zm.has_method("is_room_id") or not zm.has_method("get_entity_zone_id"):
		return ""
	var body: Node = PlayerManager.local_player if PlayerManager != null else null
	if body == null or not is_instance_valid(body) or not ("entity_id" in body):
		return ""
	var zid: String = str(zm.get_entity_zone_id(body))
	if zid == "" or not zm.is_room_id(zid):
		return ""
	return zid


## A room's map shows the room's own bodies: a marker of an entity tracked
## somewhere else (the village's NPCs, its ankhs, its gates) is not there.
func _marker_shown_in_room(entity_id: String, room_id: String) -> bool:
	if room_id == "":
		return true
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return true
	var zm = tree.root.get_node_or_null(NodePath("ZoneManager"))
	var es = tree.root.get_node_or_null(NodePath("EntityService"))
	if zm == null or es == null or not es.has_method("get_entity"):
		return false
	var ent = es.get_entity(entity_id)
	if ent == null or not is_instance_valid(ent):
		return false
	return str(zm.get_entity_zone_id(ent)) == room_id


## Does a layer toggle show this marker kind? ONE rule, read by the toggles
## and by the room's own filter.
func _layer_shows(marker_type: int) -> bool:
	match marker_type:
		MARKER_PARTY: return _show_party
		MARKER_NPC: return _show_npcs
		MARKER_ENEMY: return _show_enemies
		MARKER_QUEST: return _show_quests
		MARKER_POI: return _show_pois
		MARKER_VENDOR: return _show_vendors
		MARKER_WAYPOINT: return _show_waypoints
		MARKER_PLAYER: return _show_party
		MARKER_GATE: return _show_gates
		MARKER_ANKH: return _show_ankhs
		MARKER_TOWN: return _show_towns
		MARKER_HOUSE: return _show_home
		MARKER_SKY: return _show_sky
		MARKER_GUILD: return _show_party
		MARKER_PING: return true
	return true


func _update_marker_positions() -> void:
	if not _marker_container:
		return
	_ensure_view_basis()
	_refresh_static_pin_frames()
	var center := _minimap_size / 2.0
	var map_scale := _disk_scale()
	var rim := _minimap_size.x / 2.0 - 6.0
	var room_id: String = _local_room_zone()

	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Control = data.get("marker")
		var world: Vector3 = data.get("position", Vector3.ZERO)

		if not marker or not is_instance_valid(marker):
			continue
		if room_id != "":
			marker.visible = _layer_shows(int(data.get("type", 0))) \
				and _marker_shown_in_room(str(entity_id), room_id)

		# PLAYER-RELATIVE on the local tangent plane: the disk is
		# north-up, so screen y is -north. Body, radar bake and clicks
		# all read this same basis.
		var rel := _local_meters(world)
		var marker_pos := center + Vector2(rel.x, -rel.y) * map_scale
		var dist := marker_pos.distance_to(center)
		if dist > rim:
			marker_pos = center + (marker_pos - center).normalized() * rim

		# A Control position write marks the item dirty; with the player
		# standing still every marker is already where it belongs.
		var next := marker_pos - marker.custom_minimum_size / 2.0
		if marker.position != next:
			marker.position = next

## THE LOCAL FRAME, from the body's own up vector (planet_up). Anchoring
## the basis to the body keeps it right through a floating-origin rebase
## and at the poles, where the old (x, z) difference maths collapsed
## to a dot that never moved.
func _ensure_view_basis() -> void:
	var body: Node = PlayerManager.local_player if PlayerManager != null else null
	var up := Vector3.UP
	if body != null and is_instance_valid(body) and body.has_method("planet_up"):
		var body_up: Vector3 = body.call("planet_up")
		if body_up.length_squared() > 0.000001:
			up = body_up.normalized()
	elif _player_position.length_squared() > 0.000001:
		up = _player_position.normalized()
	# Same position is not the same seat after a rebase: re-derive when the
	# body's up moved too, not only when its world position did.
	if _view_basis_ready and _view_basis_pos.distance_squared_to(_player_position) < 0.0625 \
			and _view_up.dot(up) > 0.9998:
		return
	_view_up = up
	# One tangent-basis law for the arrow, the markers, the click inverse
	# and the compass strip (see Spherical.tangent_east_north).
	var basis: Array[Vector3] = SphereMath.tangent_east_north(up)
	_view_east = basis[0]
	_view_north = basis[1]
	_view_basis_pos = _player_position
	_view_basis_ready = true

## World point -> local tangent-plane meters (east, north).
func _local_meters(world: Vector3) -> Vector2:
	var d := world - _player_position
	return Vector2(d.dot(_view_east), d.dot(_view_north))

## The planet radius the bake folds onto: the body's own distance from
## the planet center (correct under a rebase), else the frame constant.
func _planet_radius() -> float:
	var body: Node = PlayerManager.local_player if PlayerManager != null else null
	if body != null and is_instance_valid(body) and body.has_method("planet_distance"):
		var r: float = float(body.call("planet_distance"))
		if r > 1.0:
			return r
	var l := _player_position.length()
	return l if l > 1.0 else SphereMath.PLANET_RADIUS_METERS


## The body's planet centre (world-space), else the origin. Paired with
## `_planet_radius` so a rebase that moves the centre is seen as a frame move.
func _body_planet_center() -> Vector3:
	var body: Node = PlayerManager.local_player if PlayerManager != null else null
	if body != null and is_instance_valid(body) and "planet_center" in body:
		var c: Variant = body.get("planet_center")
		if c is Vector3:
			return c as Vector3
	return Vector3.ZERO

## Paint the real terrain law around the player. The span follows the
## zoom so the source/destination ratio stays ~3 px, and the rows are
## spread across frames (~3 ms each) so the bake never hitches a walk.
func _start_radar_bake() -> void:
	if _zone_texture != null or _map_texture == null:
		return
	_bake_gen += 1
	_bake_span = DISK_METERS * _zoom_level * BAKE_COVERAGE
	_bake_origin = _player_position
	_ensure_view_basis()
	_bake_up = _view_up
	_bake_east = _view_east
	_bake_north = _view_north
	_bake_radius = _planet_radius()
	_bake_center = _body_planet_center()
	_bake_frame_valid = true
	_bake_busy = true
	_map_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_bake_radar(_bake_gen)

func _bake_radar(gen: int) -> void:
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var has_law := seed_b.size() > 0
	var sea: float = TerrainGen.sea_level(seed_b) if has_law else 0.0
	var radius := _planet_radius()
	var img := Image.create(BAKE_PX, BAKE_PX, false, Image.FORMAT_RGBA8)
	var tint_n: int = int(ceil(float(BAKE_PX) / float(RADAR_TINT_CELL))) + 2
	_radar_tint = PackedColorArray()
	_radar_tint.resize(tint_n * tint_n)
	_radar_tint_n = tint_n
	_radar_tint_rows = 0
	var row := 0
	while row < BAKE_PX:
		var last: int = mini(row + BAKE_ROWS_PER_FRAME, BAKE_PX)
		if has_law:
			_ensure_radar_tint(int(ceil(float(last) / float(RADAR_TINT_CELL))) + 1, radius, seed_b, sea)
		for py in range(row, last):
			var oy: float = (0.5 - (float(py) + 0.5) / float(BAKE_PX)) * _bake_span
			var fcy: float = (float(py) + 0.5) / float(RADAR_TINT_CELL) - 0.5
			var iy: int = clampi(int(floor(fcy)), 0, _radar_tint_n - 2)
			var ty: float = clampf(fcy - float(iy), 0.0, 1.0)
			for px in range(BAKE_PX):
				if not has_law:
					# No seed law: a flat water face beats a noise field.
					img.set_pixel(px, py, TerrainGen.map_color(-100.0, 0.0))
					continue
				var ox: float = ((float(px) + 0.5) / float(BAKE_PX) - 0.5) * _bake_span
				var d: Vector3 = (_bake_up * radius + _bake_east * ox + _bake_north * oy).normalized()
				var h: float = TerrainGen.terrain_height(d, seed_b)
				if h < sea + 1.5:
					img.set_pixel(px, py, TerrainGen.map_color(h, sea))
					continue
				var fcx: float = (float(px) + 0.5) / float(RADAR_TINT_CELL) - 0.5
				var ix: int = clampi(int(floor(fcx)), 0, _radar_tint_n - 2)
				var tx: float = clampf(fcx - float(ix), 0.0, 1.0)
				var i00: int = iy * _radar_tint_n + ix
				var c0: Color = _radar_tint[i00].lerp(_radar_tint[i00 + 1], tx)
				var c1: Color = _radar_tint[i00 + _radar_tint_n].lerp(_radar_tint[i00 + _radar_tint_n + 1], tx)
				img.set_pixel(px, py, c0.lerp(c1, ty))
		row = last
		# Paint the partial bake: the disk fills in live instead of
		# holding a blank face for a second.
		_bake_ready = true
		_bake_image = img
		_map_texture.texture = ImageTexture.create_from_image(img)
		_layout_radar_texture()
		await get_tree().process_frame
		if gen != _bake_gen or not is_inside_tree():
			return
	_bake_ready = true
	_bake_image = img
	_map_texture.texture = ImageTexture.create_from_image(img)
	_layout_radar_texture()
	_bake_busy = false

## Fill the coarse land-tint grid up to `rows` rows (one `land_map_color` per
## RADAR_TINT_CELL-pixel cell, spread across bake frames).
func _ensure_radar_tint(rows: int, radius: float, seed_b: PackedByteArray, sea: float) -> void:
	while _radar_tint_rows < rows and _radar_tint_rows < _radar_tint_n:
		var cy: int = _radar_tint_rows
		var cell: float = float(RADAR_TINT_CELL)
		var oy: float = (0.5 - (float(cy) * cell + cell * 0.5) / float(BAKE_PX)) * _bake_span
		for cx in range(_radar_tint_n):
			var ox: float = ((float(cx) * cell + cell * 0.5) / float(BAKE_PX) - 0.5) * _bake_span
			var d: Vector3 = (_bake_up * radius + _bake_east * ox + _bake_north * oy).normalized()
			_radar_tint[cy * _radar_tint_n + cx] = TerrainGen.land_map_color(d, seed_b, sea)
		_radar_tint_rows += 1


## Place the baked square so its center sits on the bake origin and the
## world scrolls under the player (north-up: -north on screen y).
func _layout_radar_texture() -> void:
	if _map_texture == null:
		return
	if _zone_texture != null or not _bake_ready:
		return
	var scale := _disk_scale()
	var side := _bake_span * scale
	var delta := _player_position - _bake_origin
	var rel := Vector2(delta.dot(_bake_east), delta.dot(_bake_north))
	var next_size := Vector2(side, side)
	var next_pos := _minimap_size / 2.0 + Vector2(rel.x, -rel.y) * scale - next_size / 2.0
	# A Control write marks the canvas dirty; with the player standing still
	# the radar is already where it belongs.
	if _map_texture.size != next_size:
		_map_texture.size = next_size
	if _map_texture.position != next_pos:
		_map_texture.position = next_pos

## The plaque readout: the nearest NAMED place inside the disk and its
## range, else the body's lat/lon. One line replaces the per-marker
## 100 px labels that used to overlap into an unreadable pile.
func _update_focus_label() -> void:
	if _focus_label == null:
		return
	_ensure_view_basis()
	_refresh_static_pin_frames()
	var range_m := DISK_METERS * _zoom_level * 0.5
	var live_name := ""
	var live_d := INF
	var pin_name := ""
	var pin_d := INF
	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		var marker: Control = data.get("marker")
		var label := str(data.get("label", ""))
		if label == "" or marker == null or not is_instance_valid(marker) or not marker.visible:
			continue
		var world: Vector3 = data.get("position", Vector3.ZERO)
		# Body-frame range: a static pin resolved about the planet centre,
		# a live marker already in the body's world frame.
		var d := world.distance_to(_player_position)
		if d > range_m:
			continue
		if bool(data.get("static", false)):
			if d < pin_d:
				pin_d = d
				pin_name = label
		elif d < live_d:
			live_d = d
			live_name = label
	# FOCUS-LINE SANITY: a live quest/entity marker always wins over a static
	# pin the body is standing on (within PIN_NEAR_EPS_M): a gate or town pin
	# at your feet is the ground you stand on, not the place the plaque
	# should send you toward. With no live marker in range, the pin still
	# reads -- standing at the Haven gate still names it.
	var best_name := ""
	var best_d := INF
	if live_name != "":
		if pin_name == "" or pin_d < PIN_NEAR_EPS_M or live_d <= pin_d:
			best_name = live_name
			best_d = live_d
		else:
			best_name = pin_name
			best_d = pin_d
	elif pin_name != "":
		best_name = pin_name
		best_d = pin_d
	if best_name != "":
		_focus_full = "%s  %d m" % [best_name, int(round(best_d))]
		_focus_label.text = _focus_full
		_focus_label.tooltip_text = _focus_full
		return
	var ll: Vector2 = SphereMath.cartesian_to_spherical(
		_view_up * SphereMath.PLANET_RADIUS_METERS, SphereMath.PLANET_RADIUS_METERS)
	_focus_full = "lat %.1f  lon %.1f" % [ll.x, ll.y]
	_focus_label.text = _focus_full
	_focus_label.tooltip_text = _focus_full

func set_player_position(position: Vector3) -> void:
	_player_position = position
	if _zone_texture != null:
		return
	# Bake on first fix, then repaint once the body has walked a
	# quarter of the baked window (always keeps a half-disk of margin).
	if not _bake_ready and not _bake_busy:
		_start_radar_bake()
		return
	if _bake_busy:
		return
	if _radar_frame_moved() or _bake_origin.distance_to(_player_position) > _bake_span * 0.25:
		_start_radar_bake()


## True when the body's planet frame moved since the bake in flight: a rebase
## or teleport changes up, shell radius or centre while the local position
## stays near the origin (that is a seat move, not a walk).
func _radar_frame_moved() -> bool:
	_ensure_view_basis()
	if not _bake_frame_valid:
		return false
	return _bake_up.angle_to(_view_up) > deg_to_rad(2.0) \
		or absf(_planet_radius() - _bake_radius) > 1.0 \
		or _body_planet_center().distance_to(_bake_center) > 0.5

## Feed the body's facing as a WORLD-SPACE vector (get_look_direction). The
## component along `up` is projection noise on a globe, so it is dropped here
## rather than anywhere upstream: this disk only ever asks for a bearing.
func set_player_look(look: Vector3) -> void:
	if look.length_squared() > 0.000001:
		_player_look = look.normalized()

## ONE OWNER for the plaque's zone row: a caller hands over a zone ID and the
## minimap resolves the words. Before this, the row was written by two doors
## with two different rules (`hud_integrator._get_current_zone` built a display
## name and fell back to a made-up "Meadowhaven"; `hud_services` wrote "?" for
## a record with no display name), so the minimap could name a different zone
## from the one the player stood in -- a real 800x450 frame read `Dark
## Highlands` while the hero was on the starter plains.
func set_zone_id(zone_id: String) -> void:
	var clean := zone_id.strip_edges()
	var display := ""
	var next_seat := Vector3.ZERO
	var next_radius := 0.0
	if not clean.is_empty():
		var zone = _zone_record(clean)
		if zone != null:
			if "display_name" in zone:
				display = str(zone.display_name)
			if "zone_seat_dir" in zone:
				var sd: Variant = zone.get("zone_seat_dir")
				if sd is Vector3 and (sd as Vector3).length_squared() >= 0.25:
					next_seat = (sd as Vector3).normalized()
			if "zone_radius" in zone:
				next_radius = maxf(float(zone.get("zone_radius")), 0.0)
	if clean != _zone_id or next_seat != _zone_seat_dir or next_radius != _zone_radius_m:
		_zone_id = clean
		_zone_seat_dir = next_seat
		_zone_radius_m = next_radius
		if _marker_container != null and is_instance_valid(_marker_container):
			_marker_container.queue_redraw()
	set_zone_name(ZoneLabels.text(clean, display))


## A zone record through its runtime owner, else the data book. Duck-typed:
## a probe may run without either service.
func _zone_record(zone_id: String):
	if zone_id == "":
		return null
	var tree := Engine.get_main_loop() as SceneTree
	var zm = tree.root.get_node_or_null(NodePath("ZoneManager")) if tree and tree.root else null
	if zm != null and zm.has_method("get_zone"):
		var zone = zm.get_zone(zone_id)
		if zone != null:
			return zone
	if DataService != null and DataService.has_method("get_zone"):
		return DataService.get_zone(zone_id)
	return null


## Register a static pin (town, gate, ankh) whose authored position is in the
## PLANET frame. The live body-frame world position is resolved now and again
## whenever the planet centre or shell radius moves (see
## `_refresh_static_pin_frames`). `anchor_node`, when given, is a live scene
## node whose global_position already follows the world shift (an ankh).
func _add_static_pin(entity_id: String, authored: Vector3, zone_id: String,
		marker_type: int, label: String, anchor_node: Node = null) -> void:
	var world: Vector3 = _static_pin_world(authored, zone_id, _body_planet_center())
	if anchor_node != null and is_instance_valid(anchor_node) and anchor_node is Node3D:
		world = (anchor_node as Node3D).global_position
	add_marker(entity_id, world, marker_type, label)
	var data: Dictionary = _entity_markers.get(entity_id, {})
	if data.is_empty():
		return
	data["static"] = true
	data["authored"] = authored
	data["zone_id"] = zone_id
	if anchor_node != null:
		data["anchor_node"] = anchor_node
	_pin_frame_valid = false


## Authored static pin (PLANET frame) -> body-frame world position.
## A zone-planar offset (metres from the zone's own seat) runs the one
## placement law `ZoneSpawner.planar_to_surface` on the world's own planet
## radius (NOT the body's shell radius: the law adds the terrain height to
## the radius it is handed, so a shell radius would lift the pin by a second
## height); a full shell point (a few old gates author one) stays as
## authored; both are translated by the current planet centre so a
## floating-origin rebase carries them with the world. A zone with no globe
## seat (a planar room, legacy metres) keeps the authored metres raw,
## exactly as before.
func _static_pin_world(authored: Vector3, zone_id: String, center: Vector3) -> Vector3:
	if authored.is_zero_approx():
		return center
	var seat_dir := Vector3.ZERO
	var zone = _zone_record(zone_id)
	if zone != null and "zone_seat_dir" in zone:
		var sd: Variant = zone.get("zone_seat_dir")
		if sd is Vector3:
			seat_dir = sd as Vector3
	var base_r: float = maxf(float(ZoneSpawner.world_radius()), 1.0)
	var on_shell: bool = authored.length() > base_r * 0.5
	if seat_dir.length_squared() >= 0.25:
		if on_shell:
			return center + authored
		return center + ZoneSpawner.planar_to_surface(authored, seat_dir.normalized() * base_r, base_r)
	return (center + authored) if on_shell else authored


## Re-seat every static pin when the body's planet frame moved. Cache key is
## the planet centre (a walk leaves it put; a teleport or a floating-origin
## rebase moves it) and the world's planet radius.
func _refresh_static_pin_frames() -> void:
	var center: Vector3 = _body_planet_center()
	var base_r: float = maxf(float(ZoneSpawner.world_radius()), 1.0)
	if _pin_frame_valid and _pin_frame_center.distance_squared_to(center) < 0.0001 \
			and absf(_pin_frame_radius - base_r) < 0.01:
		return
	_pin_frame_valid = true
	_pin_frame_center = center
	_pin_frame_radius = base_r
	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		if not bool(data.get("static", false)):
			continue
		var node: Variant = data.get("anchor_node")
		if node != null and is_instance_valid(node) and node is Node3D:
			data["position"] = (node as Node3D).global_position
			continue
		var authored: Vector3 = data.get("authored", Vector3.ZERO)
		data["position"] = _static_pin_world(authored, str(data.get("zone_id", "")), center)


## The zone boundary ring in disk pixels, in the body frame. The ring is
## anchored to the zone's SEAT (its tangent-plane offset from the body), not
## to the disk centre, and its radius is the zone radius at the disk's
## metres-per-pixel scale. It is clipped to the disk: a ring wholly outside
## the disk, or one whose interior already contains the whole disk (the body
## stands deep inside its zone), is not visible; a radius wider than the disk
## is reported clipped and clamped to the rim for any reader that draws
## inside the face.
func _zone_ring_px(seat_world: Vector3, zone_radius_m: float) -> Dictionary:
	var mid: Vector2 = _minimap_size * 0.5
	var rim: float = _minimap_size.x * 0.5 - RING_INSET_PX
	if zone_radius_m <= 0.0 or seat_world.length_squared() <= 0.000001:
		return {"center": mid, "radius": 0.0, "clip_radius": 0.0, "visible": false, "clipped": false}
	var scale: float = _disk_scale()
	var rel: Vector2 = _local_meters(seat_world)
	var c_px: Vector2 = mid + Vector2(rel.x, -rel.y) * scale
	var r_px: float = zone_radius_m * scale
	var dist: float = c_px.distance_to(mid)
	var visible: bool = r_px > 0.0 and (r_px - dist) < rim and (dist - r_px) <= rim
	return {
		"center": c_px,
		"radius": r_px,
		"clip_radius": clampf(r_px, 0.0, rim),
		"visible": visible,
		"clipped": r_px > rim,
	}


## The ring for the zone the plaque names: seat world position = planet centre
## + zone_seat_dir * shell radius (the body frame, not the origin frame).
func _zone_ring_for_current() -> Dictionary:
	if _zone_id == "" or _zone_radius_m <= 0.0 or _zone_seat_dir.length_squared() < 0.25:
		return {"center": _minimap_size * 0.5, "radius": 0.0, "clip_radius": 0.0, "visible": false, "clipped": false}
	_ensure_view_basis()
	var radius: float = _planet_radius()
	var seat_world: Vector3 = _body_planet_center() + _zone_seat_dir * radius
	return _zone_ring_px(seat_world, _zone_radius_m)


## Overlay ink on the disk: a subtle gold North tick under the N, and the
## current zone's boundary ring (both clipped by the circular ClipMask).
func _draw_radar_overlay() -> void:
	if _marker_container == null or not is_instance_valid(_marker_container):
		return
	var cx: float = _minimap_size.x * 0.5
	var accent: Color = UIStyles.COLORS.accent_gold
	var tick := Color(accent.r, accent.g, accent.b, 0.8)
	_marker_container.draw_line(Vector2(cx, 1.0), Vector2(cx, 1.0 + NORTH_TICK_LEN), tick, 2.0, true)
	_marker_container.draw_line(Vector2(cx - NORTH_TICK_HALF_W, 3.0), Vector2(cx + NORTH_TICK_HALF_W, 3.0),
		Color(accent.r, accent.g, accent.b, 0.45), 1.0, true)
	# A zone's own plate (a room) has no world zone ring.
	if _zone_texture != null:
		return
	var ring: Dictionary = _zone_ring_for_current()
	if not bool(ring.get("visible", false)):
		return
	var r: float = float(ring.get("radius", 0.0))
	if r <= 0.0:
		return
	var cc: Vector2 = ring.get("center", _minimap_size * 0.5)
	_marker_container.draw_arc(cc, r, 0.0, TAU, 72, Color(accent.r, accent.g, accent.b, 0.55), ZONE_RING_WIDTH, true)


## The words the plaque shows, so a gate reads the same door the label does.
func zone_text_now() -> String:
	return "" if _zone_label == null else _zone_label.text


func focus_text() -> String:
	return _focus_full


## The settled plaque row. Kept separate from `set_zone_id` so the FULL MAP
## (which already owns a resolved display name) has one sink and never a
## second resolver.
func set_zone_name(name: String) -> void:
	if _zone_label:
		_zone_label.text = name

## Classify an NPC marker from its REAL vendor truth (NPCEntity.is_vendor,
## resolved from the offering model). An entity without the method is a plain
## NPC -- never assume a vendor.
func _npc_marker_type(entity) -> int:
	if entity != null and entity.has_method("is_vendor") and entity.is_vendor():
		return MARKER_VENDOR
	return MARKER_NPC


func add_marker(entity_id: String, position: Vector3, marker_type: int, label: String = "",
		color_override: Color = Color.TRANSPARENT) -> void:
	if _entity_markers.has(entity_id):
		var data: Dictionary = _entity_markers[entity_id]
		var old_color: Color = data.get("color", Color.TRANSPARENT)
		# A TYPE OR COLOUR CHANGE REBUILDS THE GLYPH. An NPC is
		# reclassified the moment its offering model resolves (plain ->
		# vendor); the old bookkeeping swapped the stored type but kept
		# the old shape, so the new layer filter hid or showed the wrong
		# dot. A waypoint re-coloured in the panel had the same problem.
		if int(data.get("type", 0)) != marker_type or old_color != color_override:
			var old_marker: Control = data.get("marker")
			if old_marker != null and is_instance_valid(old_marker):
				old_marker.queue_free()
			var fresh := _create_marker(marker_type, label, color_override)
			fresh.name = "Marker_%s" % entity_id
			_marker_container.add_child(fresh)
			data["marker"] = fresh
			data["type"] = marker_type
			data["color"] = color_override
		data["position"] = position
		data["label"] = label
		_update_visible_markers()
		return

	var marker = _create_marker(marker_type, label, color_override)
	marker.name = "Marker_%s" % entity_id
	_marker_container.add_child(marker)

	_entity_markers[entity_id] = {
		"marker": marker,
		"position": position,
		"type": marker_type,
		"label": label,
		"color": color_override
	}
	_update_visible_markers()

func _create_marker(marker_type: int, label: String, color_override: Color = Color.TRANSPARENT) -> Control:
	var marker = Control.new()
	var size: Vector2
	var color: Color
	var shape: String = "circle"

	match marker_type:
		MARKER_PARTY:
			size = Vector2(10, 10)
			color = UIStyles.COLORS.info
		MARKER_NPC:
			size = Vector2(8, 8)
			color = UIStyles.COLORS.success
		MARKER_ENEMY:
			size = Vector2(8, 8)
			color = UIStyles.COLORS.error
			shape = "diamond"
		MARKER_QUEST:
			size = Vector2(12, 12)
			color = UIStyles.COLORS.warning
			shape = "exclamation"
		MARKER_POI:
			size = Vector2(10, 10)
			color = UIStyles.COLORS.accent_gold
			shape = "star"
		MARKER_VENDOR:
			size = Vector2(10, 10)
			color = TINT_VENDOR
			shape = "coin"
		MARKER_WAYPOINT:
			size = Vector2(12, 12)
			color = UIStyles.COLORS.accent_gold
			shape = "flag"
		MARKER_PING:
			size = Vector2(16, 16)
			color = TINT_PING
			shape = "pulse"
		MARKER_LOOT:
			size = Vector2(8, 8)
			color = UIStyles.COLORS.text_gold
			shape = "loot"
		MARKER_GATE:
			size = Vector2(10, 10)
			color = TINT_GATE
			shape = "gate"
		MARKER_ANKH:
			size = Vector2(10, 10)
			color = TINT_ANKH
			shape = "ankh"
		MARKER_TOWN:
			size = Vector2(12, 12)
			color = TINT_TOWN
			shape = "town"
		MARKER_PLAYER:
			size = Vector2(8, 8)
			color = TINT_PLAYER
		MARKER_GUILD:
			size = Vector2(10, 10)
			color = TINT_GUILD
			shape = "shield"
		MARKER_HOUSE:
			size = Vector2(12, 12)
			color = TINT_HOME
			shape = "town"
		MARKER_SKY:
			size = Vector2(10, 10)
			color = TINT_SKY
			shape = "updraft"
		_:
			size = Vector2(8, 8)
			color = UIStyles.COLORS.info

	# The WAYPOINT's own colour wins: a map waypoint is blue/green/purple
	# by the player's choice, and the disk dot must match the full map.
	if color_override.a > 0.0:
		color = color_override

	marker.custom_minimum_size = size

	var visual = _create_marker_visual(shape, size, color, label)
	marker.add_child(visual)

	return marker

func _create_marker_visual(shape: String, size: Vector2, color: Color, label: String) -> Control:
	var container = Control.new()
	container.custom_minimum_size = size
	container.set_pivot_offset(size / 2.0)

	match shape:
		"circle":
			var circle := TextureRect.new()
			circle.custom_minimum_size = size
			circle.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			circle.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var img := Image.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
			var center = Vector2(size.x / 2.0, size.y / 2.0)
			var radius = min(size.x, size.y) / 2.0
			for x in range(int(size.x)):
				for y in range(int(size.y)):
					if Vector2(x, y).distance_to(center) <= radius:
						img.set_pixel(x, y, color)
					else:
						img.set_pixel(x, y, Color.TRANSPARENT)
			circle.texture = ImageTexture.create_from_image(img)
			container.add_child(circle)

		"diamond":
			var diamond := Polygon2D.new()
			var s = min(size.x, size.y) / 2.0
			diamond.polygon = PackedVector2Array([Vector2(0, -s), Vector2(s, 0), Vector2(0, s), Vector2(-s, 0)])
			diamond.color = color
			container.add_child(diamond)

		"exclamation":
			var vbox := VBoxContainer.new()
			vbox.custom_minimum_size = size
			vbox.alignment = BoxContainer.ALIGNMENT_CENTER
			var exclaim := Label.new()
			exclaim.text = "!"
			exclaim.add_theme_font_size_override("font_size", int(size.y * 0.8))
			exclaim.add_theme_color_override("font_color", color)
			exclaim.add_theme_constant_override("outline_size", 2)
			exclaim.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
			exclaim.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vbox.add_child(exclaim)
			container.add_child(vbox)

		"star":
			var star := Polygon2D.new()
			var s = min(size.x, size.y) / 2.0
			var points = PackedVector2Array()
			for i in range(10):
				var angle = deg_to_rad(i * 36 - 90)
				var r = s if i % 2 == 0 else s * 0.4
				points.append(Vector2(cos(angle) * r, sin(angle) * r))
			star.polygon = points
			star.color = color
			container.add_child(star)

		"coin":
			var circle := TextureRect.new()
			circle.custom_minimum_size = size
			circle.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			circle.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var img := Image.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
			var center = Vector2(size.x / 2.0, size.y / 2.0)
			var radius = min(size.x, size.y) / 2.0
			for x in range(int(size.x)):
				for y in range(int(size.y)):
					if Vector2(x, y).distance_to(center) <= radius:
						img.set_pixel(x, y, color)
					else:
						img.set_pixel(x, y, Color.TRANSPARENT)
			circle.texture = ImageTexture.create_from_image(img)
			container.add_child(circle)

			var dollar := Label.new()
			dollar.text = "$"
			dollar.custom_minimum_size = size
			dollar.add_theme_font_size_override("font_size", int(size.y * 0.7))
			dollar.add_theme_color_override("font_color", UIStyles.COLORS.background)
			dollar.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			dollar.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			container.add_child(dollar)

		"flag":
			var vbox := VBoxContainer.new()
			vbox.custom_minimum_size = size
			vbox.alignment = BoxContainer.ALIGNMENT_CENTER
			var flag := Label.new()
			flag.text = "W"
			flag.add_theme_font_size_override("font_size", int(size.y * 0.9))
			flag.add_theme_color_override("font_color", color)
			flag.add_theme_constant_override("outline_size", 2)
			flag.add_theme_color_override("outline_color", UIStyles.COLORS.shadow)
			flag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vbox.add_child(flag)
			container.add_child(vbox)

		"pulse":
			var pulse := TextureRect.new()
			pulse.custom_minimum_size = size
			pulse.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pulse.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var img := Image.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
			var center = Vector2(size.x / 2.0, size.y / 2.0)
			var radius = min(size.x, size.y) / 2.0
			for x in range(int(size.x)):
				for y in range(int(size.y)):
					var d = Vector2(x, y).distance_to(center)
					if d <= radius:
						var alpha = 1.0 - (d / radius)
						img.set_pixel(x, y, Color(color.r, color.g, color.b, alpha))
					else:
						img.set_pixel(x, y, Color.TRANSPARENT)
			pulse.texture = ImageTexture.create_from_image(img)
			container.add_child(pulse)

			# Respect reduce motion setting
			if not UIStyles.is_reduce_motion_enabled():
				# ui-motion-exempt: looping pulse, gated on reduce motion above
				var tween = container.create_tween()
				tween.set_loops()
				tween.tween_property(pulse, "modulate:a", 0.3, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				tween.tween_property(pulse, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		"loot":
			var loot := Polygon2D.new()
			var s = min(size.x, size.y) / 2.0
			# 4-point star: a loot glint.
			var points = PackedVector2Array()
			for i in range(8):
				var angle = deg_to_rad(i * 45 - 90)
				var r = s if i % 2 == 0 else s * 0.35
				points.append(Vector2(cos(angle) * r, sin(angle) * r))
			loot.polygon = points
			loot.color = color
			container.add_child(loot)

		"gate":
			# An arch: two pillars + a lintel bar.
			var s_g: float = min(size.x, size.y) / 2.0
			var pillars := Polygon2D.new()
			pillars.color = color
			pillars.polygon = PackedVector2Array([
				Vector2(-s_g * 0.7, -s_g), Vector2(-s_g * 0.3, -s_g),
				Vector2(-s_g * 0.3, s_g), Vector2(-s_g * 0.7, s_g),
				Vector2(s_g * 0.3, -s_g), Vector2(s_g * 0.7, -s_g),
				Vector2(s_g * 0.7, s_g), Vector2(s_g * 0.3, s_g),
			])
			container.add_child(pillars)
			var lintel := Polygon2D.new()
			lintel.color = color
			lintel.polygon = PackedVector2Array([
				Vector2(-s_g * 0.8, -s_g), Vector2(s_g * 0.8, -s_g),
				Vector2(s_g * 0.8, -s_g * 0.5), Vector2(-s_g * 0.8, -s_g * 0.5),
			])
			container.add_child(lintel)

		"ankh":
			# A looped cross, the classic ankh sign.
			var a_s: float = min(size.x, size.y) / 2.0
			var stem := Polygon2D.new()
			stem.color = color
			stem.polygon = PackedVector2Array([
				Vector2(-a_s * 0.18, 0), Vector2(a_s * 0.18, 0),
				Vector2(a_s * 0.18, a_s), Vector2(-a_s * 0.18, a_s),
			])
			stem.position = Vector2(0, -a_s * 0.5)
			container.add_child(stem)
			var arms := Polygon2D.new()
			arms.color = color
			arms.polygon = PackedVector2Array([
				Vector2(-a_s * 0.6, 0), Vector2(a_s * 0.6, 0),
				Vector2(a_s * 0.6, a_s * 0.36), Vector2(-a_s * 0.6, a_s * 0.36),
			])
			arms.position = Vector2(0, -a_s * 0.9)
			container.add_child(arms)

		"town":
			# A little house: base + roof + door.
			var t_s: float = min(size.x, size.y) / 2.0
			var base := Polygon2D.new()
			base.color = color
			base.polygon = PackedVector2Array([
				Vector2(-t_s * 0.7, 0), Vector2(t_s * 0.7, 0),
				Vector2(t_s * 0.7, t_s), Vector2(-t_s * 0.7, t_s),
			])
			container.add_child(base)
			var roof := Polygon2D.new()
			roof.color = color
			roof.polygon = PackedVector2Array([
				Vector2(-t_s * 0.9, 0), Vector2(t_s * 0.9, 0), Vector2(0, -t_s * 0.9),
			])
			roof.position = Vector2(0, 0)
			container.add_child(roof)

		"updraft":
			# Two rising chevrons: a column lifting what is inside it.
			var u_s: float = min(size.x, size.y) / 2.0
			for row in range(2):
				var chevron := Polygon2D.new()
				chevron.color = color
				var top: float = -u_s * 0.9 + float(row) * u_s * 0.9
				chevron.polygon = PackedVector2Array([
					Vector2(-u_s * 0.8, top), Vector2(0.0, top - u_s * 0.5),
					Vector2(u_s * 0.8, top), Vector2(0.0, top - u_s * 0.1),
				])
				container.add_child(chevron)

		"shield":
			# A crest: a broad top tapering to a point (a guildmate).
			var sh_s: float = min(size.x, size.y) / 2.0
			var shield := Polygon2D.new()
			shield.color = color
			shield.polygon = PackedVector2Array([
				Vector2(-sh_s * 0.8, -sh_s * 0.9), Vector2(sh_s * 0.8, -sh_s * 0.9),
				Vector2(sh_s * 0.8, sh_s * 0.1), Vector2(0, sh_s),
				Vector2(-sh_s * 0.8, sh_s * 0.1),
			])
			container.add_child(shield)

		_:
			var circle := TextureRect.new()
			circle.custom_minimum_size = size
			circle.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			circle.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			var img := Image.create(int(size.x), int(size.y), false, Image.FORMAT_RGBA8)
			var center = Vector2(size.x / 2.0, size.y / 2.0)
			var radius = min(size.x, size.y) / 2.0
			for x in range(int(size.x)):
				for y in range(int(size.y)):
					if Vector2(x, y).distance_to(center) <= radius:
						img.set_pixel(x, y, color)
					else:
						img.set_pixel(x, y, Color.TRANSPARENT)
			circle.texture = ImageTexture.create_from_image(img)
			container.add_child(circle)

	# NO PER-MARKER TEXT. Every named marker used to carry a 100 px wide
	# centred label, so a town + a gate + the waypoint inside a 180 px
	# disk stacked into an unreadable block of overlapping words. The
	# name now lives on the plaque readout (nearest place + range).
	return container

func remove_marker(entity_id: String) -> void:
	if not _entity_markers.has(entity_id):
		return

	var data: Dictionary = _entity_markers[entity_id]
	var marker: Control = data.get("marker")
	if marker:
		marker.queue_free()

	_entity_markers.erase(entity_id)


## --- Waypoint markers -------------------------------------------------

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


func _on_waypoints_changed(_a: Variant = null, _b: Variant = null) -> void:
	_sync_waypoints()


## Mirror the service's waypoint book onto the disk: one dot per waypoint
## in the waypoint's OWN colour, the active one labelled so the rim clamp
## reads as "the beacon is that way".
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
	for wp in svc.call("get_waypoints", pid):
		if not (wp is Dictionary):
			continue
		var wp_id := str((wp as Dictionary).get("id", ""))
		if wp_id == "":
			continue
		var key := "WAYPOINT_" + wp_id
		keep[key] = true
		var pos := Vector3(
			float((wp as Dictionary).get("position_x", 0.0)),
			float((wp as Dictionary).get("position_y", 0.0)),
			float((wp as Dictionary).get("position_z", 0.0)))
		var col: Color = svc.call("get_color_value", int((wp as Dictionary).get("color", 4)))
		var label := str((wp as Dictionary).get("name", "Waypoint"))
		if wp_id == active_id:
			label = "* " + label
		add_marker(key, pos, MARKER_WAYPOINT, label, col)
	for marker_id in _entity_markers.keys():
		if str(marker_id).begins_with("WAYPOINT_") and not keep.has(str(marker_id)):
			remove_marker(str(marker_id))

## Mirror a quest book onto the disk. The Q layer chip and the MARKER_QUEST
## glyph existed with no producer, so "Quest Objectives" toggled an empty
## set. The pins come from core/world/quest_map_pins.gd (the same book the
## full map draws), and removal is keyed on that module's prefix so a live
## entity marker can never be swept by a quest sync.
func set_quest_pins(pins: Array) -> void:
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
		add_marker(key, pos, MARKER_QUEST, str(pin.get("label", "")),
			QuestMapPins.marker_color(str(pin.get("marker", ""))))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(QuestMapPins.PIN_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_quest_pins() -> void:
	set_quest_pins(QuestMapPins.pins_for_local_player())


## Mirror the places you OWN onto the disk (your house plot). Same shape as
## the quest sync: an upsert keyed on WorldAnchorPins.HOME_PREFIX, and a
## sweep that only removes that prefix.
func set_anchor_pins(pins: Array) -> void:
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
		add_marker(key, pos, MARKER_HOUSE, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(WorldAnchorPins.HOME_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_anchor_pins() -> void:
	set_anchor_pins(WorldAnchorPins.pins_for_local_player())


## Mirror the sky roads onto the disk (updrafts and ancient launchers).
## Same upsert-and-sweep shape as the other two projections: keyed on
## SkyRoadPins.SKY_PREFIX, and the sweep only removes that prefix.
func set_sky_pins(pins: Array) -> void:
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
		add_marker(key, pos, MARKER_SKY, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if mid.begins_with(SkyRoadPins.SKY_PREFIX) and not keep.has(mid):
			remove_marker(mid)


func refresh_sky_pins() -> void:
	set_sky_pins(SkyRoadPins.pins_for_local_player())


## Mirror the local POIs onto the disk: a water body's authored current
## anchor and a live world boss. Both are already in the disk's own frame,
## so nothing is converted here; the `*` chip had no producer until this.
func set_poi_pins(pins: Array) -> void:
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
		add_marker(key, pos, MARKER_POI, str(pin.get("label", "")))
	for marker_id in _entity_markers.keys():
		var mid := str(marker_id)
		if (mid.begins_with(CurrentPins.CURRENT_PREFIX) or mid.begins_with(RegionPins.REGION_PREFIX)) \
				and not keep.has(mid):
			remove_marker(mid)


func refresh_poi_pins() -> void:
	var pins: Array = []
	pins.append_array(CurrentPins.pins_for_local_player())
	pins.append_array(RegionPins.boss_pins())
	set_poi_pins(pins)


func update_marker_position(entity_id: String, position: Vector3) -> void:
	if not _entity_markers.has(entity_id):
		return

	_entity_markers[entity_id].position = position

func set_zoom(level: float) -> void:
	# Snap to the nearest discrete zoom level (one setter, one rebake).
	var closest_index := 0
	var closest_diff: float = abs(ZOOM_LEVELS[0] - level)
	for i in range(1, ZOOM_LEVELS.size()):
		var diff: float = abs(ZOOM_LEVELS[i] - level)
		if diff < closest_diff:
			closest_diff = diff
			closest_index = i
	_set_zoom_index(closest_index)

func get_zoom() -> float:
	return _zoom_level

func toggle_party() -> void:
	_show_party = not _show_party
	_update_layer_button("party", _show_party)
	_update_visible_markers()

func toggle_npcs() -> void:
	_show_npcs = not _show_npcs
	_update_layer_button("npcs", _show_npcs)
	_update_visible_markers()

func toggle_enemies() -> void:
	_show_enemies = not _show_enemies
	_update_layer_button("enemies", _show_enemies)
	_update_visible_markers()

func toggle_quests() -> void:
	_show_quests = not _show_quests
	_update_layer_button("quests", _show_quests)
	_update_visible_markers()

func toggle_pois() -> void:
	_show_pois = not _show_pois
	_update_layer_button("pois", _show_pois)
	_update_visible_markers()

func toggle_vendors() -> void:
	_show_vendors = not _show_vendors
	_update_layer_button("vendors", _show_vendors)
	_update_visible_markers()

func toggle_waypoints() -> void:
	_show_waypoints = not _show_waypoints
	_update_layer_button("waypoints", _show_waypoints)
	_update_visible_markers()

func _update_layer_button(key: String, pressed: bool) -> void:
	var btn: Button = _layer_toggle_container.get_node_or_null("Toggle_%s" % key)
	if btn:
		btn.button_pressed = pressed

func set_markers_visible(party: bool, npcs: bool, enemies: bool, quests: bool, pois: bool, vendors: bool, waypoints: bool,
		gates: bool = true, ankhs: bool = true, towns: bool = true, home: bool = true, sky: bool = true) -> void:
	_show_party = party
	_show_npcs = npcs
	_show_enemies = enemies
	_show_quests = quests
	_show_pois = pois
	_show_vendors = vendors
	_show_waypoints = waypoints
	_show_gates = gates
	_show_ankhs = ankhs
	_show_towns = towns
	_show_home = home
	_show_sky = sky

	_update_layer_button("party", party)
	_update_layer_button("npcs", npcs)
	_update_layer_button("enemies", enemies)
	_update_layer_button("quests", quests)
	_update_layer_button("pois", pois)
	_update_layer_button("vendors", vendors)
	_update_layer_button("waypoints", waypoints)
	_update_layer_button("gates", gates)
	_update_layer_button("ankhs", ankhs)
	_update_layer_button("towns", towns)
	_update_layer_button("home", home)
	_update_layer_button("sky", sky)

	_update_visible_markers()

func get_visible_markers() -> Dictionary:
	return {
		"party": _show_party,
		"npcs": _show_npcs,
		"enemies": _show_enemies,
		"quests": _show_quests,
		"pois": _show_pois,
		"vendors": _show_vendors,
		"waypoints": _show_waypoints,
		"gates": _show_gates,
		"ankhs": _show_ankhs,
		"towns": _show_towns,
		"home": _show_home,
		"sky": _show_sky
	}

func _update_visible_markers() -> void:
	for entity_id in _entity_markers:
		var data: Dictionary = _entity_markers[entity_id]
		var marker_type: int = data.get("type", 0)
		var marker: Control = data.get("marker")

		if not marker or not is_instance_valid(marker):
			continue

		marker.visible = true

		match marker_type:
			MARKER_PARTY: marker.visible = _show_party
			MARKER_NPC: marker.visible = _show_npcs
			MARKER_ENEMY: marker.visible = _show_enemies
			MARKER_QUEST: marker.visible = _show_quests
			MARKER_POI: marker.visible = _show_pois
			MARKER_VENDOR: marker.visible = _show_vendors
			MARKER_WAYPOINT: marker.visible = _show_waypoints
			MARKER_PLAYER: marker.visible = _show_party
			MARKER_GATE: marker.visible = _show_gates
			MARKER_ANKH: marker.visible = _show_ankhs
			MARKER_TOWN: marker.visible = _show_towns
			MARKER_HOUSE: marker.visible = _show_home
			MARKER_SKY: marker.visible = _show_sky
			MARKER_GUILD: marker.visible = _show_party
			MARKER_PING: marker.visible = true

func add_ping(position: Vector3, duration: float = 5.0) -> void:
	var ping_id = "ping_%d" % Time.get_ticks_msec()
	add_marker(ping_id, position, MARKER_PING, "")

	var ping_marker = _entity_markers[ping_id].marker
	if ping_marker:
		# ui-motion-exempt: the ping's lifetime, not decoration
		var tween = ping_marker.create_tween()
		tween.tween_interval(duration)
		tween.tween_callback(func(): remove_marker(ping_id))

		# Pulse animation for ping (respect reduce motion)
		if not UIStyles.is_reduce_motion_enabled():
			# ui-motion-exempt: looping pulse, gated on reduce motion above
			var pulse_tween = ping_marker.create_tween()
			pulse_tween.set_loops()
			pulse_tween.tween_property(ping_marker, "modulate:a", 0.3, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			pulse_tween.tween_property(ping_marker, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func set_time_of_day(hour: int, minute: int) -> void:
	# Signature-compatible shim over the WorldService slot; minute is
	# display-rounded here (time_of_day granularity is the hour).
	_on_time_changed("", hour)
