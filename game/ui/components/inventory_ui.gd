## InventoryUI - Player inventory panel
## Migrated onto UIPanel base class.
extends "res://ui/components/ui_panel.gd"
class_name InventoryUI

const GameTier = preload("res://core/schemas/game_tier.gd")
const SlotDrag = preload("res://ui/components/slot_drag.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const Item = preload("res://core/schemas/item.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")


const COLS: int = 5
const ROWS: int = 6
## THE TAP FLOOR (round 108). A cell is a pressed box, and at 800x450 an
## authored 50-unit cell drew 31 PHYSICAL px while the law asks 44; the frame
## measured 30. The authored size is the smallest the cell may look and the
## floor wins on a small glass -- never a canvas literal alone.
const SLOT_MIN: float = 50.0

## The drawn cell size, measured on the glass this bag is on.
static func cell_size() -> float:
	return maxf(SLOT_MIN, UIStyles.tap_floor())

## THE ROW PITCH: one cell plus the grid's own gap, as ONE number. The gap is the
## `xs` rung (the theme's default GridContainer separation was a literal 4 that
## no rule owned), so the drawn gap and the whole-row cut can never disagree.
static func row_pitch() -> float:
	return cell_size() + float(UIStyles.space("xs"))

## THE DOCK: the bag is a right-docked sheet with a stated width and a height
## that is clamped to the frame, so its action row is always on screen.
const BAG_W: float = 440.0
const BAG_H: float = 520.0
const DOCK_MARGIN: float = 12.0
## The smallest sheet worth showing on a narrow or short frame.
const BAG_MIN_W: float = 280.0
const BAG_MIN_H: float = 240.0
## The grid body's floor before the whole-row cut: three rows are reachable on
## the shortest frame the sheet fits in.
const SCROLL_FLOOR: float = 60.0

var _grid: GridContainer
## The grid rides a scroll box: on a short frame the cells scroll instead of
## pushing the action row past the panel's bottom edge.
var _scroll: ScrollContainer
## How many cells the bag currently draws. The grid's minimum height reads
## whole rows from THIS count: a 24-slot bag (5 rows) kept a 6-row floor, so
## the scroll box could scroll into one blank row below the last item row.
var _shown_slots: int = COLS * ROWS
var _docked_size := Vector2(BAG_W, BAG_H)
var _slots: Array = []
var _selected_slot: int = -1
var _slot_drag: Dictionary = {}
var _drag_handlers_cache: Dictionary = {}
var _dragging: bool = false
var _drag_source_index: int = -1
var _drag_preview: Control = null
var _info_label: Label
var _info_panel: HBoxContainer
## The menu-bar dock edge is re-derived after the bar's own layout settles:
## the Menu chip changes width with the tap floor, and the bar's HBox sorts
## it a frame later, so reading its rect in the resize frame reads the OLD
## chip (a bag left at x 136 on a 1280 glass after a small-window resize).
var _dock_queued: bool = false
var _gold_label: Label
var _ledger_label: Label
var _status_label: Label
var _hint_label: Label
var _empty_label: Label
var _btn_row: HBoxContainer
var _use_btn: Button
var _equip_btn: Button
var _drop_btn: Button
## The authored type size per label, captured ONCE at build. The settings pass
## multiplies these, never the current size (2x twice used to be 4x).
var _base_fonts: Dictionary = {}
## The component this panel is listening to, so a re-open never double-binds.
var _bound_comp = null
var _refreshing: bool = false

signal item_selected(slot_index: int, item_id: String)
signal item_used(slot_index: int, item_id: String)
signal item_dropped(slot_index: int, item_id: String)

var _inv_bind_done := false

func _ready() -> void:
	super._ready()
	_setup_accessibility()
	# EVERY door re-docks. The dock is a function of the frame and the map, and
	# `_on_open` is only the `UIPanel.open()` door: the menu manager makes a
	# panel visible by setting `visible` directly, so a bag opened from the menu
	# never asked the law again (measured: it stayed at the right dock from
	# build time, when the map was not on screen yet).
	visibility_changed.connect(_on_visibility_changed)

func _on_visibility_changed() -> void:
	if visible:
		_refresh_cell_sizes()
		_dock_panel(get_panel())

## THE TAP FLOOR IS LIVE, NOT BAKED. The cells and the action row were sized
## once at build time from `UIStyles.tap_floor()`; a bag built while the window
## was phone-sized kept 108 px cells and 108 px buttons after the window grew
## to 1280x720, so the 5-column grid overflowed its 440 px sheet. The base
## calls this on every root resize, canvas zoom and open.
func refresh_floor_chip_sizes() -> void:
	super.refresh_floor_chip_sizes()
	_refresh_cell_sizes()
	# The resize frame can run before the MenuBar has applied its own frame
	# law: ask for one deferred dock so the settled chip is the one read.
	_on_menu_bar_geometry_changed()

func _refresh_cell_sizes() -> void:
	var cell: float = cell_size()
	for slot in _slots:
		if slot != null and is_instance_valid(slot):
			slot.custom_minimum_size = Vector2(cell, cell)
	if _grid != null and is_instance_valid(_grid):
		_grid.custom_minimum_size = Vector2(_grid_floor_width(), _grid_floor_height())
	var floor_y: float = UIStyles.tap_floor()
	if _btn_row != null and is_instance_valid(_btn_row):
		_btn_row.custom_minimum_size.y = floor_y
	for btn in [_use_btn, _equip_btn, _drop_btn]:
		if btn != null and is_instance_valid(btn):
			btn.custom_minimum_size.y = floor_y
	if visible:
		_dock_panel(get_panel())

## The grid's height floor: whole rows of the cells the bag actually draws.
func _grid_floor_height() -> float:
	var rows: int = maxi(1, ceili(float(maxi(_shown_slots, 1)) / float(COLS)))
	return float(rows) * cell_size()

## The grid's width floor: one full row of cells and their gaps. The scroll
## body shrinks to the grid and centres it in the sheet, so a bag with no
## visible cells yet (no component bound) must still ask for the full row or
## the grid collapses to zero width.
func _grid_floor_width() -> float:
	return float(COLS) * cell_size() + float(COLS - 1) * float(UIStyles.space("xs"))

func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	# Apply default accessibility settings via the settings updater.
	update_accessibility_settings(false, 1.0, false)
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# Every label this panel OWNS scales from its authored rung, so a second
	# pass lands on the same size instead of squaring the first (the old law
	# multiplied the current size and ignored `text_scale` entirely). The
	# labels it used to look for -- ItemName / StackCount / Equipped -- were
	# never built by this panel.
	var scale: float = text_scale if text_scale > 0.0 else 1.0
	var owned := {"ItemInfo": _info_label, "BagStatus": _status_label, "EmptyState": _empty_label, "ControlsHint": _hint_label}
	for key in owned:
		var label: Label = owned[key]
		if label == null or not is_instance_valid(label) or not _base_fonts.has(key):
			continue
		label.add_theme_font_size_override("font_size", maxi(1, int(round(float(_base_fonts[key]) * scale))))

	# Update focus styles for grid slots
	if _grid:
		for child in _grid.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var style: StyleBoxFlat = child.get_theme_stylebox("panel")
				if style:
					style.bg_color = cell_fill(high_contrast)
					# The border is the item's rarity when a cell holds one; a high
					# contrast pass must not erase that. An empty cell keeps the
					# plain border.
					var index: int = _grid.get_children().find(child)
					style.border_color = _slot_border(index, false, high_contrast)

				# The count badge scales with the rest of the panel.
				var count: Label = child.get_node_or_null("Count")
				if count and _base_fonts.has("Count"):
					count.add_theme_font_size_override("font_size", maxi(1, int(round(float(_base_fonts["Count"]) * scale))))

## Runtime autoload lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent).
func _inv_svc() -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	var tree := ml as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree.root else null

func _bind_service_signals() -> void:
	var svc := _inv_svc()
	if _inv_bind_done or svc == null or not is_instance_valid(svc):
		return
	_inv_bind_done = true
	svc.item_transferred.connect(_on_inventory_changed)
	svc.gold_transferred.connect(_on_inventory_changed)

func _on_inventory_changed(_from_id: String = "", _to_id: String = "", _item = null, _qty: int = 0, _amount: int = 0) -> void:
	# Connected to item_transferred(from, to, item, qty) and
	# gold_transferred(from, to, amount); extra default args let one
	# handler accept both signals.
	_refresh_inventory()

func _setup_panel() -> void:
	set_title("Inventory")
	set_panel_size(Vector2(BAG_W, BAG_H))

func _setup_base_panel() -> PanelContainer:
	var panel := super()
	# The sheet is the DARK panel, so a raised cell has something to rise from.
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 2, "lg", "lg"))
	_dock_panel(panel)
	return panel

## THE MAP LAW: a panel yields to the disk.
## The bag is a 440 px sheet and the minimap owns the same right edge, so a
## right dock landed ON the map -- measured at all three window classes before
## the fix: 800x450 bag 348..788 over map 600..790, 1280x720 bag 828..1268 over
## map 1080..1270, 1920x1080 bag 1468..1908 over map 1720..1910. A context menu
## may cover the map (it is transient and follows the pointer); a panel stays
## off it. So the sheet takes the right edge only while the map does not hold
## it, and mirrors to the left edge when it does. Pure math, so a gate can ask
## it at every window class without a HUD.
## `bottom_limit` is the y a left-docked sheet must stop ABOVE -- the top of
## the bottom-left HUD stack (self frame, chat dock). 0 means the frame's own
## edge is the only limit, which is the case on a tall window. Measured at
## 800x450 before the height law: the sheet ran 12..438 down the left edge and
## covered the self frame (322..414) and the chat bar (414..442).
static func dock_rect(frame: Vector2, wanted: Vector2, map: Rect2, bottom_limit: float = 0.0, left_inset: float = 0.0) -> Rect2:
	var width: float = minf(wanted.x, maxf(BAG_MIN_W, frame.x - DOCK_MARGIN * 2.0))
	var bottom: float = frame.y - DOCK_MARGIN
	if bottom_limit > 0.0:
		bottom = minf(bottom, bottom_limit - DOCK_MARGIN)
	var height: float = minf(wanted.y, maxf(BAG_MIN_H, bottom - DOCK_MARGIN))
	var size := Vector2(width, height)
	var right := Rect2(Vector2(frame.x - width - DOCK_MARGIN, DOCK_MARGIN), size)
	if map.size.x <= 0.0 or map.size.y <= 0.0 or not right.intersects(map):
		return right
	# Mirroring to the left starts to the RIGHT of the menu button in the
	# top-left corner: at y 12 the sheet used to cover the Menu button. If
	# that shift would push the sheet off the frame, the edge wins instead.
	var left_x: float = maxf(DOCK_MARGIN, left_inset)
	if left_x + width > frame.x - DOCK_MARGIN:
		left_x = DOCK_MARGIN
	return Rect2(Vector2(left_x, DOCK_MARGIN), size)

## THE DOCK LAW. A Control under a CanvasLayer has no parent rect, so the old
## `set_anchors_preset(PRESET_CENTER_RIGHT)` plus one `offset_left` computed the
## box from a stale size: at 1280x720 the bag landed at y -949 with a 1669 px
## body, so the grid rows drew ABOVE the screen and a player saw an empty plate
## (round-78 pixel receipt). All four anchors are stated here and the box comes
## from `dock_rect`, so the position and the map keep-out are ONE answer.
func _dock_panel(panel: PanelContainer) -> void:
	if panel == null:
		return
	_bind_menu_bar()
	var rect: Rect2 = dock_rect(_frame_size(), Vector2(BAG_W, BAG_H), _map_rect(), _bottom_limit(), _menu_button_edge())
	# A left-docked sheet also yields to the top-centre avatar chip: the Hero
	# / Level plate sat over the bag's top-right corner and its Close X (seen
	# at 1280x720). Slide the sheet below the plate and keep its bottom edge.
	if rect.position.x < _frame_size().x * 0.5:
		var bar := _hud_control("MainMenuBar")
		var plate: Control = null
		if bar != null:
			plate = bar.find_child("avatar_button", true, false) as Control
		if plate != null:
			var plate_rect: Rect2 = plate.get_global_rect()
			if plate_rect.size.x > 0.0 and plate_rect.size.y > 0.0 \
					and rect.position.y < plate_rect.end.y + DOCK_MARGIN \
					and plate_rect.end.x > rect.position.x and plate_rect.position.x < rect.end.x \
					and rect.end.y - (plate_rect.end.y + DOCK_MARGIN) >= 280.0:
				var new_top: float = plate_rect.end.y + DOCK_MARGIN
				var new_h: float = maxf(BAG_MIN_H, rect.end.y - new_top)
				rect = Rect2(Vector2(rect.position.x, new_top), Vector2(rect.size.x, new_h))
	_docked_size = rect.size
	# TOP-LEFT anchors and an explicit rect: the parent is a CanvasLayer, which
	# hands a Control no parent rect, so a right/bottom anchor resolves against
	# zero. A CanvasLayer's transform is the identity, so a parent-space
	# position IS a frame position.
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		panel.set_anchor(side, 0.0)
	panel.custom_minimum_size = _docked_size
	panel.size = _docked_size
	panel.position = rect.position
	# ONE deferred pass, because a fresh panel has not laid its content out yet:
	# the first size is the grid's unfinished minimum (measured at 800x450: a
	# 572 px plate on a 426 px dock), so the box grew past the frame and the
	# action row left the screen. The scroll box takes the difference, which is
	# what it is for.
	panel.set_deferred("size", _docked_size)
	# The grid body is cut to whole rows after the box has laid out.
	_snap_grid_body()

## THE WHOLE-ROW CUT, applied to the bag (round 109): the scroll body is a whole
## number of cell rows, so the scroll END never shows a sliver of the next row.
## The law is `UIStyles.snap_body_height` -- the same one the character body
## uses. A body snapped for a smaller glass regrows here first, so the snap is a
## function of the glass and never a ratchet.
func _snap_grid_body() -> void:
	if _scroll == null or not is_instance_valid(_scroll) or not is_inside_tree():
		return
	var pitch: float = row_pitch()
	if pitch <= 0.0:
		return
	# Regrow: the floor and the expand flag are reset, then the box lays out.
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = SCROLL_FLOOR
	await get_tree().process_frame
	if _scroll == null or not is_instance_valid(_scroll):
		return
	var available: float = _scroll.size.y
	var snapped: float = UIStyles.snap_body_height(available, pitch)
	if snapped <= 0.0 or snapped >= available - 0.5:
		return
	_scroll.custom_minimum_size.y = snapped
	# Fill, never expand: an expanding body is stretched back to the sliver the
	# snap just removed (the character body's own lesson).
	_scroll.size_flags_vertical = Control.SIZE_FILL

## The minimap's DRAWN rect, or an empty rect when there is no map at all.
## The disk is a HUD child (not a service). Its RECT is the keep-out, not its
## `visible` flag: the flag is false until the world hands the widget a body
## position, while the column is already reserved (measured in the HUD fixture:
## a real 190x276 rect on a node reporting not visible). Hiding the map from the
## settings menu therefore keeps the sheet on the same edge -- one place, always
## -- instead of moving the bag when a toggle flips.
func _map_rect() -> Rect2:
	var map := _hud_control("Minimap")
	return Rect2() if map == null else map.get_global_rect()

## The top of the bottom-left HUD stack, or 0 when nothing is there. The sheet
## yields to it so a short frame still shows its action row.
func _bottom_limit() -> float:
	var top: float = 0.0
	for node_name in ["SelfFrame", "ChatUI"]:
		var node := _hud_control(node_name)
		if node == null:
			continue
		var rect: Rect2 = node.get_global_rect()
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		if top <= 0.0 or rect.position.y < top:
			top = rect.position.y
	return top

## The right edge of the Menu button plus one margin, or 0 when the bar is
## absent. A left-mirrored sheet starts there so the button stays reachable.
##
## The width is the chip the bar ASKS for (`custom_minimum_size` and the
## button's own text minimum), not the laid-out rect size. The MenuBar's HBox
## sorts its children a frame after it applies a new tap floor, so the rect
## still answers the previous window's chip (116 units at 485 px wide, 48 at
## 1280) during the resize frame. Reading the asked width docks the bag at
## x 68 at 1280 and x 136 on the small glass, exactly where the button is.
func _menu_button_edge() -> float:
	var bar := _hud_control("MainMenuBar")
	if bar == null:
		return 0.0
	var btn := bar.find_child("menu_button", true, false) as Control
	if btn == null:
		return 0.0
	var rect: Rect2 = btn.get_global_rect()
	var asked: float = maxf(btn.custom_minimum_size.x, btn.get_minimum_size().x)
	var width: float = asked if asked > 0.0 else rect.size.x
	if width <= 0.0:
		return 0.0
	return rect.position.x + width + DOCK_MARGIN

## Follow the Menu chip: a chip resize or a changed minimum (text "Menu"
## becomes "X", the tap floor changes) re-docks a visible bag once the frame
## settles. Idempotent and cheap; the bar is a HUD sibling that outlives us.
func _bind_menu_bar() -> void:
	var bar := _hud_control("MainMenuBar")
	if bar == null:
		return
	if not bar.resized.is_connected(_on_menu_bar_geometry_changed):
		bar.resized.connect(_on_menu_bar_geometry_changed)
	var btn := bar.find_child("menu_button", true, false) as Control
	if btn == null:
		return
	if not btn.resized.is_connected(_on_menu_bar_geometry_changed):
		btn.resized.connect(_on_menu_bar_geometry_changed)
	if not btn.minimum_size_changed.is_connected(_on_menu_bar_geometry_changed):
		btn.minimum_size_changed.connect(_on_menu_bar_geometry_changed)

func _on_menu_bar_geometry_changed() -> void:
	if not visible or not is_inside_tree() or _dock_queued:
		return
	_dock_queued = true
	_apply_queued_dock.call_deferred()

func _apply_queued_dock() -> void:
	_dock_queued = false
	if not visible or not is_inside_tree():
		return
	_dock_panel(get_panel())

## A HUD panel by node name. The HUD is a sibling of this panel (a Control
## under a CanvasLayer), not a service, so it is found by name.
func _hud_control(node_name: String) -> Control:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	var root := (ml as SceneTree).root
	if root == null:
		return null
	return root.find_child(node_name, true, false) as Control

## The frame the HUD draws in. A Control under a CanvasLayer anchors against
## the viewport; before the first layout the answer is zero, and the authored
## canvas is the honest fallback.
func _frame_size() -> Vector2:
	var frame := get_viewport_rect().size
	if frame.x <= 0.0 or frame.y <= 0.0:
		return Vector2(1280, 720)
	return frame

## The fill of a cell: one law for the build pass and the high-contrast pass,
## so a settings change can never paint a second colour here.
static func cell_fill(high_contrast: bool = false) -> Color:
	if high_contrast:
		return UIStyles.HIGH_CONTRAST_COLORS.background
	return UIStyles.COLORS.surface_raised

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())

	_scroll = ScrollContainer.new()
	_scroll.name = "GridScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The sheet is 440 px wide and the grid is five whole cells wide, so the
	# scroll body shrinks to the grid and the sheet's own VBox centres it.
	# Cells keep their measured size (stretching them turns squares into
	# rectangles); the old left-aligned grid left a dead column on the right.
	_scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# A scroll floor, not the grid's own height: on a short frame the cells
	# scroll instead of forcing the panel past its own bottom edge. The floor
	# is the panel's own shrink room -- a PanelContainer can never be shorter
	# than its content, so a 120 px floor put the sheet's minimum at 336 px and
	# a 450 px frame had 298 px to give (measured: the bag covered the self
	# frame). 60 px keeps three rows reachable and lets the sheet fit.
	_scroll.custom_minimum_size.y = SCROLL_FLOOR
	main.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.name = "Grid"
	_grid.columns = COLS
	_grid.custom_minimum_size = Vector2(_grid_floor_width(), _grid_floor_height())
	# The gap is the `xs` rung, the same one `row_pitch()` adds: the cells and
	# the pitch are one law, not a theme default plus a guess.
	_grid.add_theme_constant_override("h_separation", int(UIStyles.space("xs")))
	_grid.add_theme_constant_override("v_separation", int(UIStyles.space("xs")))
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# THE BAR A FINGER CAN FIND (round 108): the bag's own bar drew a 5 px
	# hairline on an 800x450 glass. The width and boxes are the one law's.
	UIStyles.dress_scrollbar(_scroll)
	_scroll.add_child(_grid)

	for i in range(COLS * ROWS):
		var slot := _create_slot(i)
		_grid.add_child(slot)
		_slots.append(slot)

	# ONE fixed-height line under the grid: it carries the selection readout
	# (hint, item name, refusal) when the bag holds something, and the empty
	# message when it does not. Both labels share the row and only one shows,
	# so the sheet never changes height when the first item arrives.
	var info_panel := HBoxContainer.new()
	info_panel.name = "ItemInfoRow"
	info_panel.custom_minimum_size.y = 60
	main.add_child(info_panel)
	_info_panel = info_panel

	_info_label = Label.new()
	_info_label.name = "ItemInfo"
	_info_label.text = "Select an item"
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	UIStyles.set_live_region(_info_label, UIStyles.LIVE_POLITE)
	info_panel.add_child(_info_label)
	_base_fonts["ItemInfo"] = UIStyles.font_rung("body")

	# An empty bag says so: a bare grid reads as a broken panel. ONE line and
	# no auto-wrap: an auto-wrapping label in a VBox reports a minimum HEIGHT
	# computed at a 1 px width, and that exploded the panel to 1469 px tall
	# (round-78 probe: `EmptyState min (1, 917)`).
	_empty_label = Label.new()
	_empty_label.name = "EmptyState"
	_empty_label.text = "Your bag is empty."
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_empty_label.custom_minimum_size.y = 20.0
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_empty_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info_panel.add_child(_empty_label)
	_base_fonts["EmptyState"] = UIStyles.font_rung("body")

	# How full the bag is. Without this line a player cannot see that one
	# more drop will be refused. Centred under the state line, so the count
	# belongs to the bag instead of floating at the sheet's right edge.
	# The fill line and the key hint share ONE row: the bag has taken arrow keys
	# and Enter since round 111 and had no visible way to learn them. One row
	# keeps the sheet's height unchanged on a short glass.
	var status_row := HBoxContainer.new()
	status_row.name = "StatusRow"
	status_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(status_row)

	_status_label = Label.new()
	_status_label.name = "BagStatus"
	_status_label.text = ""
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	status_row.add_child(_status_label)
	_base_fonts["BagStatus"] = UIStyles.font_rung("small")

	_hint_label = Label.new()
	_hint_label.name = "ControlsHint"
	_hint_label.text = "Arrows move. Enter selects. Drag to swap."
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_hint_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_hint_label.tooltip_text = "Arrow keys move the selection. Enter selects the cell. Drag an item onto another cell to swap them."
	status_row.add_child(_hint_label)
	_base_fonts["ControlsHint"] = UIStyles.font_rung("small")

	var btn_row := HBoxContainer.new()
	# The action row is the sheet's biggest target and it drew 29 PHYSICAL px
	# on an 800x450 glass (round-108 frame); a finger is owed 44.
	btn_row.custom_minimum_size.y = UIStyles.tap_floor()
	btn_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(btn_row)
	_btn_row = btn_row

	var use_btn := Button.new()
	use_btn.text = "Use"
	use_btn.theme_type_variation = "PrimaryButton"
	use_btn.custom_minimum_size.y = UIStyles.tap_floor()
	use_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	use_btn.focus_mode = Control.FOCUS_ALL
	use_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	use_btn.tooltip_text = "Use the selected item"
	use_btn.pressed.connect(_on_use_item)
	btn_row.add_child(use_btn)
	_use_btn = use_btn

	var equip_btn := Button.new()
	equip_btn.text = "Equip"
	equip_btn.theme_type_variation = "GoldButton"
	equip_btn.custom_minimum_size.y = UIStyles.tap_floor()
	equip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equip_btn.focus_mode = Control.FOCUS_ALL
	equip_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	equip_btn.tooltip_text = "Equip the selected item"
	equip_btn.pressed.connect(_on_equip_item)
	btn_row.add_child(equip_btn)
	_equip_btn = equip_btn

	var drop_btn := Button.new()
	drop_btn.text = "Drop"
	drop_btn.custom_minimum_size.y = UIStyles.tap_floor()
	drop_btn.theme_type_variation = "DangerButton"
	drop_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drop_btn.focus_mode = Control.FOCUS_ALL
	drop_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	drop_btn.tooltip_text = "Drop the selected item"
	drop_btn.pressed.connect(_on_drop_item)
	btn_row.add_child(drop_btn)
	_drop_btn = drop_btn
	# Nothing is selected on an open bag, so the three verbs start disabled and
	# wake only for a cell that holds an item. A live button that silently did
	# nothing was the old read.
	_refresh_action_state()

## The purse rides the standard header row: the base builds it (title, spacer,
## close X) and this appends the gold and ledger labels, keeping the X last.
func _setup_standard_header() -> void:
	super._setup_standard_header()
	# The base runs the header pass twice (once in _ready, once deferred); the
	# purse is added once.
	if _gold_label != null and is_instance_valid(_gold_label):
		return
	var header := get_panel().get_node_or_null("Main/Header") as HBoxContainer
	if header == null:
		return

	_gold_label = Label.new()
	_gold_label.text = "Gold: 0"
	_gold_label.name = "GoldLabel"
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_gold_label.tooltip_text = "Gold carried"
	header.add_child(_gold_label)

	# The ledger strip: every non-gold currency the purse holds, live
	# (scrip, favor, sigils). Gold keeps its own label above. It clips rather
	# than pushes the close chip off the header on a narrow glass.
	_ledger_label = Label.new()
	_ledger_label.text = ""
	_ledger_label.name = "LedgerLabel"
	_ledger_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ledger_label.clip_text = true
	_ledger_label.visible = false
	_ledger_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_ledger_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	header.add_child(_ledger_label)

	# The purse reads left of the close X the shared row already added.
	header.move_child(header.get_node("CloseButton"), -1)

func _on_open() -> void:
	# Re-dock every open: an orientation flip or a window resize while the bag
	# was closed must not leave it at a size the frame cannot show.
	_dock_panel(get_panel())
	_bind_service_signals()
	_refresh_inventory()

func _on_close() -> void:
	_selected_slot = -1

func refresh_inventory() -> void:
	_refresh_inventory()

## Grid cell i IS bag slot i: use, equip, drop, the inspector, selection and
## the drag all pass the cell index straight to the component. Packing the
## items into the first cells broke that law once the bag had a gap (cell 1
## showed slot 2's item but Use drank slot 1), and reading only
## get_inventory_count() slots -- an item count -- hid the trailing items.
func _refresh_inventory() -> void:
	if _refreshing:
		return
	_refreshing = true
	var comp: InventoryComponent = _get_inventory_component()
	_bind_bag_signals(comp)
	var slot_count: int = comp.get_total_slots() if comp else 0
	_shown_slots = maxi(slot_count, 1)
	_ensure_grid_slots(slot_count)
	# The grid draws EXACTLY the bag's slots. It used to draw COLS*ROWS (30)
	# cells for a 24-slot bag, so six cells that a tap could never fill sat on
	# the sheet while its own status line said "0 / 24 slots" (round-108 frame).
	if _grid != null and is_instance_valid(_grid):
		_grid.custom_minimum_size.y = _grid_floor_height()
	for i in range(_slots.size()):
		var cell: Control = _slots[i]
		if cell != null:
			cell.visible = i < slot_count

	# Live gold: an open bag follows the wallet. Before this bind the
	# Gold label only refreshed on slots/gold_transferred, so vendor
	# spends and loot pays left an open panel saying "Gold: 0".
	if comp and not comp.gold_changed.is_connected(_on_gold_changed):
		comp.gold_changed.connect(_on_gold_changed)

	for slot in _slots:
		_clear_slot(slot)

	for i in range(mini(slot_count, _slots.size())):
		var item: Item = comp.get_item(i)
		if item != null:
			_set_slot_item(i, item)

	if comp and comp.has_signal("currency_changed") \
			and not comp.currency_changed.is_connected(_on_ledger_changed):
		comp.currency_changed.connect(_on_ledger_changed)

	if _gold_label:
		var gold: int = 0
		if comp:
			gold = comp.get_gold()
		_gold_label.text = "Gold: %d" % gold

	# The fill line and the empty state read the SAME component the grid does.
	var used: int = comp.get_inventory_count() if comp else 0
	if _status_label:
		_status_label.text = "%d / %d slots" % [used, slot_count]
	var idle_empty: bool = used == 0 and _selected_slot < 0
	if _empty_label:
		_empty_label.visible = idle_empty
	if _info_label:
		# The row shows ONE of the two: the empty message on an empty bag,
		# the selection readout on a carried one (or on a selected cell). A
		# stale item name or refusal must not survive the bag going empty.
		if idle_empty:
			_info_label.text = "Select an item"
		_info_label.visible = not idle_empty
	_refresh_ledger_line()
	_refresh_action_state()
	_refreshing = false

## A bag that changes while the panel is open must repaint: the panel used to
## listen only to `item_transferred`/`gold_transferred`, so a loot pickup (an
## `item_added` on the component) left the open grid stale.
func _bind_bag_signals(comp) -> void:
	if comp == null or not is_instance_valid(comp):
		return
	if _bound_comp != comp:
		_bound_comp = comp
		for sig_name in ["item_added", "item_removed", "item_swapped"]:
			if comp.has_signal(sig_name) and not comp.is_connected(sig_name, _on_bag_changed):
				comp.connect(sig_name, _on_bag_changed)

func _on_bag_changed(_a = null, _b = null) -> void:
	_refresh_inventory()

## A bag larger than the default grid grows the grid, so no slot is hidden.
func _ensure_grid_slots(count: int) -> void:
	if _grid == null:
		return
	while _slots.size() < count:
		var slot := _create_slot(_slots.size())
		_grid.add_child(slot)
		_slots.append(slot)

## True when index names a real slot of the bag (gaps included).
func _is_bag_slot(comp: InventoryComponent, index: int) -> bool:
	return comp != null and index >= 0 and index < comp.get_total_slots()

func _on_gold_changed(_amount: int) -> void:
	var comp: InventoryComponent = _get_inventory_component()
	if _gold_label:
		_gold_label.text = "Gold: %d" % int(comp.get_gold() if comp else 0)

func _on_ledger_changed(_currency_id: String, _delta: int) -> void:
	_refresh_ledger_line()

## The ledger strip reads the ONE purse's held ids through the live
## component; only currencies actually held render.
func _refresh_ledger_line() -> void:
	if _ledger_label == null:
		return
	var comp: InventoryComponent = _get_inventory_component()
	if comp == null or not comp.has_method("get_currency_ids"):
		_ledger_label.text = ""
		return
	var parts: Array[String] = []
	var ds := get_node_or_null("/root/DataService")
	for cid: String in comp.call("get_currency_ids"):
		var amount := int(comp.call("get_currency_amount", cid))
		var label := cid
		if ds != null and ds.has_method("get_currency"):
			var cd = ds.get_currency(cid)
			if cd != null and "display_name" in cd and str(cd.display_name) != "":
				label = str(cd.display_name)
		parts.append("%s %d" % [label, amount])
	_ledger_label.text = " - ".join(parts)
	_ledger_label.visible = not parts.is_empty()
	_ledger_label.tooltip_text = _ledger_label.text

func _get_inventory_component() -> InventoryComponent:
	var svc := _inv_svc()
	if svc == null or _player_id == "":
		return null
	return svc.get_inventory(_player_id)

func _create_slot(index: int) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(cell_size(), cell_size())
	slot.focus_mode = Control.FOCUS_ALL
	slot.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	# A cell is a RAISED surface: painted with the panel's own background a
	# cell was invisible, so an empty grid read as one flat plate.
	# TWO pixels, not one: the client draws the 1280x720 canvas into a smaller
	# window at about 0.5, and a 1 px border rounds away there (the round-78
	# frame measured a cell edge at (27,28,40), i.e. no border at all).
	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(cell_fill(),
		UIStyles.COLORS.border,
		2,
		"sm",
		"xs"))

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.name = "Icon"
	slot.add_child(icon)

	var count := Label.new()
	count.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# Wide enough for a three-digit stack at the small rung instead of clipping
	# the leading digit at -25.
	count.offset_left = -36
	count.offset_right = -4
	count.offset_top = -20
	count.offset_bottom = -4
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	count.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	count.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	count.name = "Count"
	count.visible = false
	slot.add_child(count)
	_base_fonts["Count"] = UIStyles.font_rung("small")

	slot.gui_input.connect(func(e: InputEvent) -> void: _on_slot_input(index, e))
	return slot

func _clear_slot(slot: PanelContainer) -> void:
	var icon: TextureRect = slot.get_node_or_null("Icon")
	if icon:
		icon.texture = null
	var count: Label = slot.get_node_or_null("Count")
	if count:
		count.visible = false
	# An empty cell is unnamed and carries the plain border, whatever the
	# last item in it was.
	if "accessibility_name" in slot:
		slot.set("accessibility_name", "")
	var clear_style := slot.get_theme_stylebox("panel")
	if clear_style is StyleBoxFlat:
		(clear_style as StyleBoxFlat).border_color = UIStyles.COLORS.border
	# An empty slot has nothing to inspect: drop the provider, or the previous
	# item's tooltip would still answer the gesture.
	slot.remove_meta(TooltipManager.META_PROVIDER)
	slot.tooltip_text = ""

func _set_slot_item(index: int, item: Item) -> void:
	if index >= _slots.size() or item == null:
		return

	var slot: PanelContainer = _slots[index]

	var icon: TextureRect = slot.get_node_or_null("Icon")
	if icon:
		icon.texture = _get_item_icon(item)

	var stack_size: int = item.current_stack if item.current_stack > 0 else item.stack_size
	var count: Label = slot.get_node_or_null("Count")
	if count and stack_size > 1:
		count.text = str(stack_size)
		count.visible = true

	# RARITY: the panel owned a rarity colour and never read it, so every
	# cell looked the same. The border now states the item's tier, and the
	# spoken name states the item, its tier and its count -- the cell used to
	# carry no name at all, so a screen reader heard unnamed controls.
	var style := slot.get_theme_stylebox("panel")
	if style is StyleBoxFlat:
		(style as StyleBoxFlat).border_color = _rarity_border(item)
	var spoken := "%s, %s" % [item.display_name, GameTier.name_of(item.rarity)]
	if stack_size > 1:
		spoken += " x%d" % stack_size
	UIStyles.apply_accessibility(slot, spoken, "Use, equip or drop this item")

	# Inspect: hover on a pointer, long-press on a finger -- one attach, both
	# modes (TooltipManager.attach). The native tooltip_text string it replaces
	# was hover-only, so on touch an item's stats were unreachable.
	TooltipManager.attach(slot,
			func() -> Dictionary: return item.tooltip_data(),
			"item",
			{"label": "Use", "callable": func() -> void: _use_item(index)})

func _rarity_name(rarity: int) -> String:
	return GameTier.name_of(rarity)

func _get_rarity_color(rarity: int) -> Color:
	return GameTier.color_of(rarity)

## The border colour a cell states: the item's tier, or the plain border when
## the cell is empty. Selection paints over it, and unselecting restores it.
func _rarity_border(item) -> Color:
	if item == null:
		return UIStyles.COLORS.border
	return _get_rarity_color(item.rarity)

func _slot_border(index: int, selected: bool, high_contrast: bool = false) -> Color:
	if selected:
		return UIStyles.COLORS.accent_gold
	if high_contrast:
		return UIStyles.HIGH_CONTRAST_COLORS.border
	return _rarity_border(_bag_item(index))

func _get_item_icon(item: Item) -> Texture2D:
	return IconResolver.get_item_icon(item)

func _on_slot_input(slot_index: int, event: InputEvent) -> void:
	# KEYBOARD: a focused cell must be usable without a pointer. Before this a
	# finger or a mouse could select, but Tab reached Use/Equip/Drop while they
	# all acted on a `_selected_slot` a keyboard could not move -- so a keyboard
	# player could focus the bag and do nothing with it. Accept selects (the
	# same act a press performs) and the arrows step the grid.
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.is_action_pressed("ui_accept"):
			_select_slot(slot_index)
			get_viewport().set_input_as_handled()
			return
		var step := 0
		if key.is_action_pressed("ui_left"):
			step = -1
		elif key.is_action_pressed("ui_right"):
			step = 1
		elif key.is_action_pressed("ui_up"):
			step = -COLS
		elif key.is_action_pressed("ui_down"):
			step = COLS
		if step != 0:
			_step_slot_focus(slot_index, step)
			get_viewport().set_input_as_handled()
			return
	# Selection is the PRESS, and the drag law needs that same press to learn
	# where a drag began -- so select first, then let the law consume it.
	if SlotDrag.is_press(event):
		_select_slot(slot_index)
	if SlotDrag.feed(event, slot_index, _slots, _slot_drag, _drag_handlers()):
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		# The right-click "use" is ALSO a button in the slot's inspect panel
		# (TooltipManager.attach's action), which is the touch path.
		_use_item(slot_index)


## Rearranging the bag used to be impossible on a phone: the drag was
## mouse-motion only. SlotDrag owns both devices, and the swap is a pure
## slot-to-slot move (InventoryComponent.swap_bag_slots).
func _drag_handlers() -> Dictionary:
	if _drag_handlers_cache.is_empty():
		_drag_handlers_cache = {
			"can_drag": func(local_index: int) -> bool: return _bag_item(local_index) != null,
			"started": func(local_index: int, at: Vector2) -> void: _start_drag(local_index, at),
			"moved": _update_drag_preview,
			"dropped": _on_slot_dropped,
		}
	return _drag_handlers_cache


func _on_slot_dropped(from_index: int, to_index: int) -> void:
	var comp: InventoryComponent = _get_inventory_component()
	_dragging = false
	_clear_drag_preview()
	if comp != null and to_index >= 0 and comp.swap_bag_slots(from_index, to_index):
		_refresh_inventory()
	_drag_source_index = -1


func _bag_item(index: int) -> Item:
	var comp: InventoryComponent = _get_inventory_component()
	if comp == null:
		return null
	return comp.get_item(index)


func _start_drag(index: int, at: Vector2) -> void:
	var slot: Control = _slots[index] if index < _slots.size() else null
	var item := _bag_item(index)
	if item == null or slot == null:
		return
	_dragging = true
	_drag_source_index = index
	_drag_preview = PanelContainer.new()
	_drag_preview.name = "DragPreview"
	_drag_preview.custom_minimum_size = Vector2(cell_size(), cell_size())
	_drag_preview.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.accent_gold, 2, "md", "xs"))
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(cell_size() - 12, cell_size() - 12)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _get_item_icon(item)
	_drag_preview.add_child(icon)
	get_viewport().gui_add_child(_drag_preview)
	_drag_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_preview.z_index = 1000
	_drag_preview.global_position = at - Vector2(cell_size(), cell_size()) * 0.5
	slot.modulate = UIStyles.COLORS.dim


func _update_drag_preview(at: Vector2) -> void:
	if _drag_preview and is_instance_valid(_drag_preview):
		_drag_preview.global_position = at - Vector2(cell_size(), cell_size()) * 0.5


func _clear_drag_preview() -> void:
	if _drag_preview and is_instance_valid(_drag_preview):
		_drag_preview.queue_free()
		_drag_preview = null
	if _drag_source_index >= 0 and _drag_source_index < _slots.size():
		var slot: Control = _slots[_drag_source_index]
		if slot:
			slot.modulate = Color.WHITE

func _select_slot(index: int) -> void:
	if _selected_slot >= 0 and _selected_slot < _slots.size():
		_set_slot_selected(_selected_slot, false)
	_selected_slot = index
	_set_slot_selected(index, true)

	## item_selected was declared beside item_used/item_dropped (both
	## emitted) but selection itself never announced anything. Fire it
	## so slot-selection panels can listen the same way they do for
	## use/drop.
	var comp: InventoryComponent = _get_inventory_component()
	var sel_item: Item = comp.get_item(index) if _is_bag_slot(comp, index) else null
	item_selected.emit(index, sel_item.id if sel_item else "")

	if _info_label:
		_info_label.text = sel_item.display_name if sel_item else "Empty slot"
	_refresh_action_state()

## Use/Equip/Drop act on the SELECTED cell, so they are live only while that
## cell holds an item. On an empty selection a press was a silent no-op.
func _refresh_action_state() -> void:
	var comp: InventoryComponent = _get_inventory_component()
	var has_item: bool = comp != null and _is_bag_slot(comp, _selected_slot) and comp.get_item(_selected_slot) != null
	for btn in [_use_btn, _equip_btn, _drop_btn]:
		if btn != null and is_instance_valid(btn):
			(btn as Button).disabled = not has_item

## Keyboard stepping: move focus AND the selection by `step` cells, clamped to
## the bag, and keep the cell in view. Focus and selection move together because
## every verb button below the grid acts on the SELECTION -- a focus ring on one
## cell and a Use button for another is a trap.
func _step_slot_focus(from_index: int, step: int) -> void:
	if _slots.is_empty():
		return
	var next_index: int = clampi(from_index + step, 0, _slots.size() - 1)
	var slot: Control = _slots[next_index] if _slots[next_index] is Control else null
	if slot == null or not is_instance_valid(slot):
		return
	slot.grab_focus()
	_select_slot(next_index)
	if _scroll != null and _scroll.has_method("ensure_control_visible"):
		_scroll.ensure_control_visible(slot)


func _set_slot_selected(index: int, selected: bool) -> void:
	if index >= _slots.size():
		return
	var slot: PanelContainer = _slots[index]
	var style := slot.get_theme_stylebox("panel")
	if style is StyleBoxFlat:
		(style as StyleBoxFlat).border_color = _slot_border(index, selected, _high_contrast)

func _use_item(slot_index: int) -> void:
	var comp: InventoryComponent = _get_inventory_component()
	if not comp:
		return
	if not _is_bag_slot(comp, slot_index):
		return
	var item: Item = comp.get_item(slot_index)
	if item == null:
		return
	var svc := _inv_svc()
	if svc == null:
		return
	# The use door: consumables only, ONE charge, effects applied,
	# cooldown booked. Removing the slot here deleted the whole stack
	# (and any non-consumable) without applying anything.
	var res: Dictionary = svc.use_item(_player_id, slot_index)
	if bool(res.get("ok", false)):
		item_used.emit(slot_index, item.id)
	elif _info_label:
		_info_label.text = "%s: %s" % [item.display_name, str(res.get("reason", "cannot use"))]
	_refresh_inventory()

func _on_use_item() -> void:
	if _selected_slot >= 0:
		_use_item(_selected_slot)

func _on_equip_item() -> void:
	if _selected_slot < 0:
		return
	var comp: InventoryComponent = _get_inventory_component()
	if not comp:
		return
	if _is_bag_slot(comp, _selected_slot):
		# A refusal the player cannot read is a lie of omission: the bag says
		# WHY the piece will not go on (the item's own requirement sentence),
		# in the same line the use door's refusal rides.
		var chosen: Item = comp.get_item(_selected_slot)
		var why: String = comp.wear_refusal(chosen)
		if why != "" and chosen != null:
			if _info_label:
				_info_label.text = "%s %s" % [chosen.display_name, why]
			return
		if comp.equip_item(_selected_slot):
			_refresh_inventory()

func _on_drop_item() -> void:
	if _selected_slot < 0:
		return
	var comp: InventoryComponent = _get_inventory_component()
	if not comp:
		return
	if _is_bag_slot(comp, _selected_slot):
		var item: Item = comp.get_item(_selected_slot)
		# Soulbound items have no ground copy. The tablet is protected here
		# as well as in death/vendor/trade paths -- and the refusal is spoken
		# instead of leaving Drop a silent no-op.
		if item != null and item.is_loss_protected():
			if _info_label:
				_info_label.text = "%s cannot be dropped." % item.display_name
			return
		if item and comp.remove_item(_selected_slot) != null:
			item_dropped.emit(_selected_slot, item.id)
			_refresh_inventory()
