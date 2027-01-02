## MainMenuBar - In-game menu bar for mobile/desktop panel access
## Provides hamburger menu, user avatar, settings button
## Expands to show all panel shortcuts (inventory, character, guild, etc.)
extends Control
class_name MainMenuBar

const UIStyles = preload("res://ui/components/ui_styles.gd")
## Play-day feedback #5b: the expanded menu must scroll on low-res
## devices, with an arrow hint when content overflows.
const ScrollFrame = preload("res://ui/components/scroll_frame.gd")
## THE key table. A row never writes its own key: it asks this law, so a rebind
## cannot leave the bar printing a key that no longer opens the pane.
const KeybindLaw = preload("res://core/input/keybind_law.gd")
## THE GLASS LAW (round 107): the size a finger really touches. A tap floor fed
## `DisplayServer.window_get_size()` measured the SCREEN (1920x1080 on a
## 800x450 rig) instead of the canvas the renderer draws (1280x720 at 0.625), so
## the floor answered 29.3 units and a 48-unit row drew 30 physical px.
const PointerLaw = preload("res://core/input/pointer_law.gd")

## Two row ids are NOT the law's panel id. `MenuManager` holds the same two as
## ROUTING aliases ("skills" -> skill_academy, "achievements" -> achievement);
## these rows keep their historic id because `test_ui_alive` presses them by
## node name. This table exists only so the KEY law can be asked about the id a
## row actually emits -- it never routes anything.
const ROW_PANEL_ALIASES: Dictionary = {
	"skills": "skill_academy",
	"achievements": "achievement",
}

var _menu_button: Button
var _avatar_button: Button
## The avatar chip's class badge: a REAL class icon, never a keycap glyph.
var _class_icon: TextureRect = null
var _settings_button: Button
var _expanded_panel: PanelContainer
## The scroll wrapper around the rows: its width follows the widest row.
var _expanded_scroll: VBoxContainer = null
var _menu_items: VBoxContainer
var _is_expanded: bool = false
var _mm: Node
var _hud: Node
var _player_id: String = ""
var _is_admin_or_mod: bool = false
var _is_dev_mode: bool = false
var _last_focused_item: Control = null
## The authored rung sizes, captured ONCE. The accessibility pass used to
## multiply the CURRENT size by the scale, so two passes at 2x made a 4x row
## (the same defect the combat log had).
var _base_chip_font: int = 0
var _base_row_font: int = 0
## Guards `_apply_frame_law` against the RESIZED notification it causes itself.
var _applying_frame: bool = false
## The open/close tween of the expanded panel. One owner: a second open or
## close (M, then Escape inside 0.15 s) kills the old tween first, or the stale
## open tween keeps writing `offset_top` after the close and the panel rests on
## the open seat while closed.
var _panel_tween: Tween = null

## A row is one 48 px touch target (the same floor the bar's chips use).
##
## Round 104: 48 is CANVAS units, and the project stretches a 1280x720 canvas
## into the window, so at an 800x360 window a 48-unit row draws 24 PHYSICAL px --
## under the 44 px a finger needs. The authored 48 stays the FLOOR; the live
## tap floor (`UIStyles.tap_floor`) raises it, and every seat below reads the
## live number instead of this constant. At 1280x720 the floor answers 44 canvas
## units, so nothing grows: a desktop sees exactly today's bar.
const ROW_HEIGHT: float = 48.0
## A bar chip's authored square, raised by the same live floor.
const CHIP_MIN: float = 48.0
## The bar strip's own top edge today (zero safe inset).
const BAR_TOP: float = 8.0
## Air above and below the chip row inside the strip (8 + 48 + 12 = 68, today's
## bottom edge).
const BAR_UPSHIFT: float = 12.0
## The expanded panel's left seat today (zero safe inset).
const PANEL_INSET: float = 8.0
## The gap between the bar's bottom edge and the panel's top edge (68 + 8 = 76).
const PANEL_GAP: float = 8.0
## The narrowest a menu panel may be, in canvas units.
const MIN_MENU_W: float = 220.0
## Room the vertical scrollbar takes inside the list; a row as wide as the
## panel clips its last glyph without it.
const SCROLLBAR_ALLOWANCE: float = 16.0
## The share of the canvas the list may use before the whole-row snap. At
## 1280x720 this is 626 px: thirteen whole rows, which puts Bank/Vault inside
## the first view instead of below the fold (the ScrollFrame arrows take the
## tap floor each, so ten rows still read at the top). The frame's own bottom
## edge still bounds the cap on shorter canvases.
const MENU_CANVAS_SHARE: float = 0.87

signal panel_requested(panel_id: String)

func _ready() -> void:
	_setup_ui()
	_setup_touch()
	_setup_accessibility()
	_check_permissions()
	_refresh_admin_debug_visibility()
	hide_expanded()
	# The safe inset and the tap floor are LIVE numbers (a phone's notch, a
	# small window), so the bar seats itself after its children exist.
	_apply_frame_law()
	# A resized window changes BOTH numbers (round 107: the scale is the
	# renderer's, and it changes with the glass), so the bar re-seats on the
	# same notification every other responsive widget listens to.
	get_viewport().size_changed.connect(_apply_frame_law)

func _setup_touch() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS


## ============================================================================
## THE TAP-FLOOR LAW (round 104). One law for "a finger can hit this row".
##
## A size in canvas units is not a size a finger feels: the canvas is stretched
## into the window, so the SAME 48-unit row is 48 px at 1280x720 and 24 px at
## 800x360. The two statics below take the window and the canvas explicitly so a
## gate can ask about a phone without owning one, and the two instance methods
## read the live window so the bar's own seats cannot drift from the law.
## ============================================================================

## The row height a window of `window_px` (drawing a `canvas_px` canvas) needs.
static func row_height_for(window_px: Vector2, canvas_px: Vector2) -> float:
	return maxf(ROW_HEIGHT, UIStyles.tap_floor_canvas(window_px, canvas_px))

## The live row height, measured against the GLASS this game is on (round 107).
func row_height() -> float:
	return maxf(ROW_HEIGHT, live_floor_canvas())


## The tap floor in canvas units for the live glass: the SAME conversion
## (`UIStyles.tap_floor_canvas`), fed the renderer's own scale instead of an OS
## call. One expression, no second formula.
static func live_floor_canvas() -> float:
	var sizes: Array = PointerLaw.glass_sizes()
	return UIStyles.tap_floor_canvas(sizes[0], sizes[1])


## The row height for a canvas of `canvas_px` the renderer scales by `scale`.
## Pure, so a gate can ask about a phone without owning one, and so the wrong
## pair (a screen size, not the glass) can be compared against it.
static func row_height_for_glass(canvas_px: Vector2, scale: float) -> float:
	return maxf(ROW_HEIGHT, UIStyles.tap_floor_canvas(
		PointerLaw.glass_size_for(canvas_px, scale), canvas_px))

## The bar chip size a window of `window_px` needs.
static func chip_size_for(window_px: Vector2, canvas_px: Vector2) -> float:
	return maxf(CHIP_MIN, UIStyles.tap_floor_canvas(window_px, canvas_px))

## The live chip size, against the same live glass.
func chip_size() -> float:
	return maxf(CHIP_MIN, live_floor_canvas())

## The bar strip's four offsets for a safe inset and a chip size, in the order
## the Control wants them: (left, top, right-negative, bottom). A zero inset
## answers exactly the numbers the bar shipped with: (0, 8, 0, 68).
static func bar_offsets(inset: Vector4, chip: float) -> Vector4:
	var top: float = BAR_TOP + inset.y
	return Vector4(inset.x, top, -inset.z, top + chip + BAR_UPSHIFT)

## The expanded panel's seat: the bar's bottom edge plus the gap, inset on the
## left. A zero inset answers today's (8, 76).
static func panel_seat(inset: Vector4, chip: float) -> Vector2:
	var offsets: Vector4 = bar_offsets(inset, chip)
	return Vector2(PANEL_INSET + inset.x, offsets.w + PANEL_GAP)

## The bar's inner row seat: inset on BOTH sides by the display's safe area, so
## the Setup chip never sits under a landscape notch. The old expression
## `view - left + right - 16` started at a flat 8 and ADDED the right inset to
## the width (a 10 px side notch pushed the row 10 px past the safe edge).
static func row_seat(inset: Vector4, view_w: float, chip: float) -> Rect2:
	var x: float = PANEL_INSET + inset.x
	var w: float = maxf(280.0, view_w - inset.x - inset.z - PANEL_INSET * 2.0)
	return Rect2(x, 0.0, w, chip)

## Apply the two laws to this bar: the safe inset on every side and the tap
## floor on every chip and row. Idempotent, and a no-op before the tree.
func _apply_frame_law() -> void:
	if not is_inside_tree() or _applying_frame:
		return
	_applying_frame = true
	var inset: Vector4 = UIStyles.safe_insets()
	var chip: float = chip_size()
	var offsets: Vector4 = bar_offsets(inset, chip)
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_left = offsets.x
	offset_top = offsets.y
	offset_right = offsets.z
	offset_bottom = offsets.w
	if _menu_button != null and is_instance_valid(_menu_button):
		_menu_button.custom_minimum_size = Vector2(chip, chip)
	if _settings_button != null and is_instance_valid(_settings_button):
		_settings_button.custom_minimum_size = Vector2(chip, chip)
	if _avatar_button != null and is_instance_valid(_avatar_button):
		_avatar_button.custom_minimum_size = Vector2(maxf(150.0, chip), chip)
	if _expanded_panel != null and is_instance_valid(_expanded_panel):
		var seat: Vector2 = panel_seat(inset, chip)
		_expanded_panel.offset_left = seat.x
		_expanded_panel.offset_top = seat.y
		_refit_rows()
	# The inner row must span the bar, or the two expanding spacers collapse:
	# the avatar sits next to Menu and Setup stops at the left cluster instead
	# of reaching the right edge. Seating it here keeps it true on every resize.
	var row_node: Control = get_node_or_null("MainMenuBar") as Control
	if row_node != null:
		var row_box: Rect2 = row_seat(inset, get_viewport_rect().size.x, chip)
		# The minimap is a keep-out: its disk starts 4 px below the bar, so a
		# full-width row parked the Setup chip on the disk's top-right rim
		# (live 1280x720 frame). When the minimap is on screen, the row stops
		# one gap left of it and the Setup chip sits clear of the widget.
		var keepout: float = _minimap_keepout()
		if keepout > row_box.position.x + 280.0:
			row_box.size.x = minf(row_box.size.x, keepout - row_box.position.x)
		row_node.position = row_box.position
		row_node.size = row_box.size
	_applying_frame = false

## The right keep-out edge the sibling minimap needs, or 0 when no minimap is
## on screen. Measured in viewport (canvas) pixels.
func _minimap_keepout() -> float:
	var host: Node = get_parent()
	if host == null:
		return 0.0
	var map := host.get_node_or_null("Minimap") as Control
	if map == null or not map.visible or map.size.x <= 1.0:
		return 0.0
	return map.get_global_rect().position.x - UIStyles.space("sm")

func _setup_accessibility() -> void:
	# Enable focus for keyboard navigation
	UIStyles.apply_accessibility(self, "Menu bar", "Your character, settings and every panel, in one bar.")
	# High contrast mode will be applied in _apply_high_contrast()

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# ONE base read, then scale from it: a second pass must not compound.
	var scale: float = UIStyles.get_text_scale()
	if _base_chip_font <= 0 and _menu_button != null:
		_base_chip_font = _menu_button.get_theme_font_size("font_size")
	if _base_row_font <= 0 and _menu_items != null:
		for child in _menu_items.get_children():
			if child is Button:
				_base_row_font = (child as Button).get_theme_font_size("font_size")
				break

	# Update main buttons
	for btn in [_menu_button, _avatar_button, _settings_button]:
		if btn and is_instance_valid(btn):
			btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			if _base_chip_font > 0:
				btn.add_theme_font_size_override("font_size", int(round(_base_chip_font * scale)))

	# Update expanded panel menu items
	if _menu_items:
		for child in _menu_items.get_children():
			if child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				if _base_row_font > 0:
					(child as Button).add_theme_font_size_override(
						"font_size", int(round(_base_row_font * scale)))
	# A bigger rung makes a wider label; the rows and the panel must follow it
	# or the last glyph is clipped (round 77 pixel frame).
	_refit_rows()


## ============================================================================
## THE ROW FIT LAW. One law for a menu that never clips a glyph.
##
## Round 77's engine frame showed the list's bottom edge cutting a row (the
## label under `Bank/Vault [B]` was half a glyph) and a row whose width was a
## guessed 200 px. Both are now arithmetic a test can ask with no renderer:
## a row is AT LEAST as wide as its own label plus the stylebox padding, the
## panel is the widest row plus the scrollbar, and the list's height is a
## whole number of rows so the cut lands in a gap, never in a letter.
## ============================================================================

## The width a row must have to draw its whole label.
static func row_fit_width(btn: Button) -> float:
	if btn == null:
		return 0.0
	var px: int = btn.get_theme_font_size("font_size")
	if px <= 0:
		px = UIStyles.font_rung("body")
	var font: Font = btn.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var text_w: float = 0.0
	if font != null:
		text_w = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var pad: float = 0.0
	var style: StyleBox = btn.get_theme_stylebox("normal")
	if style != null:
		pad = style.get_content_margin(SIDE_LEFT) + style.get_content_margin(SIDE_RIGHT)
	if pad <= 0.0:
		pad = UIStyles.space("md") * 2.0
	return ceilf(text_w + pad)

## The panel's own content padding on ONE side: the same rung its stylebox is
## built with (`create_panel_style(..., "xs")`), so the declared width and the
## drawn width are one number, never 4 px apart.
static func panel_pad() -> float:
	return UIStyles.space("xs")

## The panel's width for a set of rows: the widest row plus the scrollbar plus
## the panel's own padding on both sides. `rows` is a list of Buttons.
static func panel_width_for(rows: Array) -> float:
	var widest: float = 0.0
	for row in rows:
		if row is Button:
			widest = maxf(widest, row_fit_width(row as Button))
	if widest <= 0.0:
		return MIN_MENU_W
	return maxf(MIN_MENU_W, widest + SCROLLBAR_ALLOWANCE + panel_pad() * 2.0)

## The scroll frame's width: the panel's width less its padding on both sides.
## The ONLY place that subtraction lives, so the panel and the box inside it
## cannot disagree by a padding again.
static func scroll_width_for(rows: Array) -> float:
	return maxf(0.0, panel_width_for(rows) - panel_pad() * 2.0)

## The height a list may use: the canvas share, never past the frame's own
## bottom edge. The old `maxf(300, ...)` floor claimed 300 px under a bar at
## y 76 on a 360 px canvas, i.e. 16 px off the frame.
## `row_h` is the LIVE row height (the tap floor may raise it above 48); the
## floor of the cap is one row, so a floored row always has a seat.
static func menu_cap(viewport_h: float, top: float, row_h: float = ROW_HEIGHT) -> float:
	var one_row: float = maxf(row_h, 1.0)
	var below: float = maxf(one_row, viewport_h - top - UIStyles.space("md"))
	return maxf(one_row, minf(viewport_h * MENU_CANVAS_SHARE, below))

## Where the expanded panel REALLY sits: the seat law above, never the live
## `offset_top` (which the open/close tween is moving). The list cap read the
## live offset: the closed seat is 8 px higher, so a notched display solved a
## different list height closed than open.
func _panel_seat_y() -> float:
	return panel_seat(UIStyles.safe_insets(), chip_size()).y

## The row buttons the list DRAWS. A hidden row (Admin/Debug for a normal
## player) is not a child the container lays out, so it must not widen the
## panel or count toward the list's height.
func _visible_rows() -> Array:
	var rows: Array = []
	if _menu_items == null or not is_instance_valid(_menu_items):
		return rows
	for child in _menu_items.get_children():
		if child is Button and (child as Button).visible:
			rows.append(child)
	return rows

## The heights, in order, of every child the list draws (rows AND separators).
func _visible_child_heights() -> Array:
	var heights: Array = []
	if _menu_items == null or not is_instance_valid(_menu_items):
		return heights
	for child in _menu_items.get_children():
		if child is Control and (child as Control).visible:
			heights.append((child as Control).get_combined_minimum_size().y)
	return heights

## The full drawn height of the list's visible children, gaps included.
func _list_content_height() -> float:
	var heights: Array = _visible_child_heights()
	var total: float = 0.0
	for h in heights:
		total += float(h)
	if heights.size() > 1:
		total += float(heights.size() - 1) * UIStyles.space("xs")
	return total

## A scrolling list's height: the bottom edge of the last child that fits
## ENTIRELY under the cap, plus the gap below it while more children wait.
## `heights` are the VISIBLE children's own heights in order. The old law
## snapped to whole multiples of the row height: with the rows' 4 px xs
## separation, a 1024x600 canvas cut 12 px into the ninth row and drew a sliver
## of the next control at the list's bottom edge. Walking the real heights ends
## the cut in a gap or on the exact bottom edge of a row, never inside one.
## A list shorter than the cap keeps its own height (no invented gap); a first
## child taller than the cap is clipped to the cap, so one card still shows.
static func list_height_for(heights: Array, gap: float, cap: float) -> float:
	var limit: float = maxf(0.0, cap)
	if heights.is_empty():
		return 0.0
	var gap_v: float = maxf(0.0, gap)
	var y: float = 0.0
	var bottom: float = 0.0
	var more: bool = false
	for i in heights.size():
		var h: float = maxf(0.0, float(heights[i]))
		if i > 0:
			y += gap_v
		if y + h <= limit + 0.001:
			bottom = y + h
			y = bottom
			more = i + 1 < heights.size()
		else:
			more = true
			break
	if bottom <= 0.0:
		return minf(maxf(0.0, float(heights[0])), limit)
	if more:
		bottom = minf(bottom + gap_v, limit)
	return bottom

## Re-size every built row and the panel from their own labels.
func _refit_rows() -> void:
	if _menu_items == null or not is_instance_valid(_menu_items):
		return
	var rows: Array = []
	var height: float = row_height()
	for child in _menu_items.get_children():
		if child is Button:
			var btn: Button = child as Button
			var fit: float = row_fit_width(btn)
			btn.custom_minimum_size = Vector2(fit, height)
			btn.clip_text = false
			if btn.visible:
				rows.append(btn)
	var w: float = panel_width_for(rows)
	if _expanded_panel != null and is_instance_valid(_expanded_panel):
		_expanded_panel.custom_minimum_size = Vector2(w, _expanded_panel.custom_minimum_size.y)
	if _expanded_scroll != null and is_instance_valid(_expanded_scroll):
		_expanded_scroll.custom_minimum_size = Vector2(scroll_width_for(rows), _expanded_scroll.custom_minimum_size.y)
	_apply_list_cap()

## Re-solve the list's height for the CURRENT frame: a resized window or a
## larger text rung must not leave the list hanging off the bottom edge.
func _apply_list_cap() -> void:
	if _menu_items == null or not is_instance_valid(_menu_items):
		return
	if _expanded_scroll == null or not is_instance_valid(_expanded_scroll):
		return
	if _expanded_panel == null or not is_instance_valid(_expanded_panel):
		return
	if not is_inside_tree():
		return
	var cap: float = menu_cap(get_viewport_rect().size.y, _panel_seat_y(), row_height())
	_expanded_scroll.custom_minimum_size.y = list_height_for(
		_visible_child_heights(), UIStyles.space("xs"), cap)

func _check_permissions() -> void:
	if GameManager and GameManager.selected_character_data:
		var cd = GameManager.selected_character_data
		# CharacterData exposes character_id (not id); guard for the field
		# so malformed data cannot error every world entry.
		_player_id = str(cd.character_id) if "character_id" in cd else str(cd.get("id"))
		if PermissionManager:
			_is_admin_or_mod = PermissionManager.has_permission(_player_id, PermissionManager.Level.MOD)
			_is_dev_mode = PermissionManager.has_permission(_player_id, PermissionManager.Level.ADMIN) \
				or (GameConfig and GameConfig.Debug.ALLOW_CHEATS)

func _refresh_admin_debug_visibility() -> void:
	if not _menu_items:
		return

	for child in _menu_items.get_children():
		if child.name.begins_with("menu_item_admin") or child.name.begins_with("menu_item_debug"):
			child.visible = _is_admin_or_mod if child.name.begins_with("menu_item_admin") else _is_dev_mode
	# The rows that just hid or appeared change the drawn height AND the widest
	# drawn row: re-fit so the cap and the panel follow the real list.
	_refit_rows()

func _setup_ui() -> void:
	var bar := HBoxContainer.new()
	bar.name = "MainMenuBar"
	bar.anchors_preset = Control.PRESET_TOP_WIDE
	bar.offset_top = 8
	bar.offset_bottom = 68
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_theme_constant_override("separation", UIStyles.space("sm"))
	# The strip is a layout box, not a surface: clicks that miss a chip (the
	# map's close X sits at y 64..106 under the strip's foot, a minimap tap at
	# the top-right) fall through to the world and the full map below it.
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Left: menu button
	_menu_button = _create_icon_button("Menu", "menu_button", "Open Main Menu (M)")
	_menu_button.pressed.connect(_on_menu_button_pressed)
	_menu_button.focus_mode = Control.FOCUS_ALL
	bar.add_child(_menu_button)

	# Center spacer (pushes avatar to center-ish, settings to right)
	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(left_spacer)

	# Center: User avatar button (shows character name/level)
	_avatar_button = _create_avatar_button()
	_avatar_button.pressed.connect(_on_avatar_pressed)
	_avatar_button.focus_mode = Control.FOCUS_ALL
	bar.add_child(_avatar_button)

	# Right spacer
	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(right_spacer)

	# Right: Settings button
	_settings_button = _create_icon_button("Setup", "settings_button", "Settings (O)")
	_settings_button.pressed.connect(_on_settings_pressed)
	_settings_button.focus_mode = Control.FOCUS_ALL
	bar.add_child(_settings_button)

	add_child(bar)

	# Expanded menu panel (initially hidden)
	_create_expanded_panel()

	# The strip's own seat (anchors, safe inset, chip height). `_ready` also
	# applies it, after the rows exist; this call keeps a builder test honest
	# before the tree.
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_top = BAR_TOP
	offset_bottom = BAR_TOP + CHIP_MIN + BAR_UPSHIFT

func _create_icon_button(text: String, name: String, tooltip: String) -> Button:
	var btn := Button.new()
	btn.name = name
	btn.text = text
	UIStyles.apply_accessibility(btn, tooltip, "", Control.FOCUS_ALL)
	# The authored 48-unit chip, raised to the live tap floor (a phone needs
	# 70.4 canvas units at 800x360 for the same 44 physical px).
	var chip: float = chip_size()
	btn.custom_minimum_size = Vector2(chip, chip)
	btn.toggle_mode = false
	btn.focus_mode = Control.FOCUS_ALL

	# A menu-bar stop is a HUD chip over the world: one factory, one alpha.
	UIStyles.apply_overlay_button(btn, UIStyles.COLORS.border, 1, "sm", "xs")
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	btn.clip_text = true
	btn.add_theme_color_override("font_color", _get_color("text_primary", UIStyles.COLORS.text_primary))
	btn.add_theme_color_override("font_focus_color", _get_color("accent_gold", UIStyles.COLORS.accent_gold))
	btn.tooltip_text = tooltip

	return btn

func _create_avatar_button() -> Button:
	var btn := Button.new()
	btn.name = "avatar_button"
	UIStyles.apply_accessibility(btn, "Character sheet", "Opens your character sheet", Control.FOCUS_ALL)
	var chip: float = chip_size()
	btn.custom_minimum_size = Vector2(maxf(150.0, chip), chip)
	btn.toggle_mode = false
	btn.focus_mode = Control.FOCUS_ALL
	btn.clip_contents = true
	# The gold-bordered chip: the avatar is the identity stop of the same bar.
	UIStyles.apply_overlay_button(btn, UIStyles.COLORS.accent_gold, 1, "sm", "xs")

	# Avatar content: icon + name + level
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.focus_mode = Control.FOCUS_NONE

	# Character class badge: the class's OWN icon. The old placeholder was the
	# literal "[C]", which a player reads as "press C" and which drew OVER the
	# chip's border (a Button does not lay out its children). A class with no
	# icon shows no badge: a bare glyph is worse than nothing.
	_class_icon = TextureRect.new()
	_class_icon.name = "class_icon"
	_class_icon.custom_minimum_size = Vector2(32, 32)
	_class_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_class_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_class_icon.visible = false
	_class_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_class_icon.focus_mode = Control.FOCUS_NONE
	hbox.add_child(_class_icon)

	# Name and level: no gap between the two rows. The chip's inner box is
	# 40 px tall (48 minus the xs padding), and the body + small rungs with a
	# gap need 41: the vbox overflowed the padding by one pixel and carried
	# the 32 px badge with it. Stacked flush, both rows and the badge fit.
	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.focus_mode = Control.FOCUS_NONE
	vbox.add_theme_constant_override("separation", 0)
	var name_label := Label.new()
	name_label.name = "name_label"
	name_label.text = "Player"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	name_label.add_theme_color_override("font_color", _get_color("text_primary", UIStyles.COLORS.text_primary))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.focus_mode = Control.FOCUS_NONE
	vbox.add_child(name_label)

	var level_label := Label.new()
	level_label.name = "level_label"
	level_label.text = "Level 1"
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	level_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	level_label.add_theme_color_override("font_color", _get_color("accent_gold", UIStyles.COLORS.accent_gold))
	level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_label.focus_mode = Control.FOCUS_NONE
	vbox.add_child(level_label)

	hbox.add_child(vbox)
	btn.add_child(hbox)
	_inset_to_padding(btn, hbox)

	return btn


## A Button is not a Container: a child Control starts at the button's origin
## and draws over the stylebox border. The chip's own stylebox knows its
## content margin, so the content is inset by exactly that padding.
static func _inset_to_padding(btn: Button, child: Control) -> void:
	var style: StyleBox = btn.get_theme_stylebox("normal")
	if style == null:
		return
	child.offset_left = style.get_content_margin(SIDE_LEFT)
	child.offset_top = style.get_content_margin(SIDE_TOP)
	child.offset_right = -style.get_content_margin(SIDE_RIGHT)
	child.offset_bottom = -style.get_content_margin(SIDE_BOTTOM)

func _create_expanded_panel() -> void:
	_expanded_panel = PanelContainer.new()
	_expanded_panel.name = "ExpandedMenu"
	_expanded_panel.anchors_preset = Control.PRESET_TOP_LEFT
	_expanded_panel.offset_left = 8
	_expanded_panel.offset_top = 76
	# The width is the widest row plus the scrollbar, applied after the rows
	# exist (see `_refit_rows`); this floor is only what an empty menu needs.
	_expanded_panel.custom_minimum_size = Vector2(MIN_MENU_W, 0)
	_expanded_panel.focus_mode = Control.FOCUS_ALL
	# Starts CLOSED and transparent: the panel used to be born visible at
	# alpha 1 and `_ready` faded it out over 0.1 s, so the whole menu flashed on
	# screen at world entry before its first frame settled.
	_expanded_panel.visible = false
	_expanded_panel.modulate.a = 0.0
	_expanded_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		_get_color("background_dark", UIStyles.COLORS.background_dark),
		_get_color("border_highlight", UIStyles.COLORS.border_highlight), 2, "lg", "xs"))
	# Z-STACK LAW (see menu_manager._initialize_panels): the expanded
	# MENU (350) covers chat (300) and the raw HUD widgets (100); the
	# panel stack (500) covers the menu. Round-4 fix: the menu used to
	# sit at 100 -- BELOW chat, so menu items were unreadable.
	_expanded_panel.z_index = 350

	_menu_items = VBoxContainer.new()
	_menu_items.name = "MenuItems"
	_menu_items.add_theme_constant_override("separation", UIStyles.space("xs"))
	_menu_items.focus_mode = Control.FOCUS_ALL
	# Wrapped in a ScrollFrame below (after the items are built): the
	# menu is taller than most phone viewports.

	# Add all panel shortcuts. The KEY is never written here: a row asks the
	# law (`key_label_for_panel`), which is how two wrong stamps closed --
	# Quests printed Q (Q is dodge; the quest log is J) and Trade printed R
	# (R is the ultimate; the trade window is F6).
	var panels := [
		{"id": "inventory", "text": "Inventory"},
		{"id": "character", "text": "Character"},
		{"id": "skills", "text": "Skills"},
		{"id": "guild", "text": "Guild"},
		{"id": "party", "text": "Party"},
		# The instance room board was keyboard-only (F5): the bar is the touch
		# path, so a dungeon a player can see must also be one they can tap.
		{"id": "rooms", "text": "Rooms"},
		# The player market: a touch or web player has no key, and until this row
		# existed the board was reachable only from the keyboard.
		{"id": "market", "text": "Market"},
		# Housing: the plot board is data now (`data/balance/housing_catalog.tres`),
		# and a touch or web player needs a row for it (the key is not a letter).
		{"id": "housing", "text": "Housing"},
		# Mail: durable player mail, parcels and cash on delivery (T130).
		{"id": "mail", "text": "Mail"},
		# Parcel trade: the escrow exchange needs a touch/web door (T0G2YG).
		{"id": "ptrade", "text": "Parcel Trade"},
		{"id": "friends", "text": "Friends"},
		{"id": "quests", "text": "Quests"},
		# Round 24: the lore shelf (read and unread sources) is a real panel
		# door for keyboard, touch and web players alike.
		{"id": "lore", "text": "Lore"},
		{"id": "bank", "text": "Bank/Vault"},
		{"id": "mounts", "text": "Mounts"},
		{"id": "blacksmith", "text": "Blacksmith"},
		{"id": "world_map", "text": "World Map"},
		# Travel: the waypoint list had a key (F3) and no touch door.
		{"id": "waypoints", "text": "Waypoints"},
		{"id": "faction", "text": "Faction"},
		{"id": "achievements", "text": "Achievements"},
		{"id": "titles", "text": "Titles"},
		# The six panes below were keyboard-only, so a web or touch player had
		# no way to open them at all (they existed as law rows, nothing else).
		{"id": "sky_almanac", "text": "Sky Almanac"},
		{"id": "chronicle", "text": "Chronicle"},
		{"id": "voting", "text": "Vote Board"},
		{"id": "lobby", "text": "Lobby"},
		{"id": "session", "text": "Session"},
		{"id": "combat_log", "text": "Combat Log"},
		{"id": "trade", "text": "Trade"},
		{"id": "transfer", "text": "Transfer"},
		# Two panes that existed with NO door. `agents` was registered in
		# MenuManager and nothing opened it; `report` was reachable only from a
		# chip in the targeting menu. Both took the last free function keys
		# (F10, F11), and the law stamps the row.
		{"id": "agents", "text": "Agents"},
		{"id": "report", "text": "Report"},
	]

	var im := _input_manager()
	for panel in panels:
		var pid := String(panel["id"])
		var btn := _create_menu_item(pid, String(panel["text"]), key_label_for_panel(pid, im), "")
		_menu_items.add_child(btn)

	# Separator
	var sep := HSeparator.new()
	sep.add_theme_color_override("color", _get_color("border", UIStyles.COLORS.border))
	sep.focus_mode = Control.FOCUS_NONE
	_menu_items.add_child(sep)

	# Admin panel (only visible to MOD+). The key is the LAW's, like every other
	# row: this passed a literal "[A]" beside an empty key, so the row printed
	# A -- which is `move_left` -- and D for Debug, which is `move_right`. The
	# law has no key for either pane, so the honest stamp is none, and a test
	# asserts the row equals the law instead of a literal.
	var admin_btn := _create_menu_item("admin", "Admin Panel", key_label_for_panel("admin", im))
	admin_btn.name = "menu_item_admin_panel"
	admin_btn.visible = _is_admin_or_mod
	admin_btn.tooltip_text = "Admin Panel (requires Moderator+)"
	_menu_items.add_child(admin_btn)

	# Debug panel (only visible to ADMIN+ or dev mode)
	var debug_btn := _create_menu_item("debug", "Debug Panel", key_label_for_panel("debug", im))
	debug_btn.name = "menu_item_debug_panel"
	debug_btn.visible = _is_dev_mode
	debug_btn.tooltip_text = "Debug Panel (requires Admin/Dev Mode)"
	_menu_items.add_child(debug_btn)

	# Settings item. Its key comes from the law too (O today), so a rebind of
	# `key_settings` moves the stamp with the binding.
	var settings_btn := _create_menu_item("settings", "Settings", key_label_for_panel("settings", im), "[*]")
	_menu_items.add_child(settings_btn)

	# Exit to character select (play-day: "we need a way to exit back
	# to char select in menu") -- after the separator, always visible.
	var exit_btn := _create_menu_item("exit_to_select", "Exit to Character Select", "", "[<<]")
	_menu_items.add_child(exit_btn)

	# Separator
	var sep2 := HSeparator.new()
	sep2.add_theme_color_override("color", _get_color("border", UIStyles.COLORS.border))
	sep2.focus_mode = Control.FOCUS_NONE
	_menu_items.add_child(sep2)

	# Close menu item
	var close_btn := _create_menu_item("close", "Close Menu", "", "X")
	_menu_items.add_child(close_btn)

	# Scroll wrapper: cap the menu at MENU_CANVAS_SHARE of the viewport (and
	# the frame's own bottom edge) so it always fits under the bar; the frame's
	# arrows appear only when the items actually overflow (short menus stay
	# clean).
	# The cap takes the canvas share AND the frame's own bottom edge, measured
	# from the SEAT law, then ends the cut on the bottom edge of the last whole
	# child: a half row cuts a glyph (round 77 pixel frame, the row under
	# Bank/Vault) and the old whole-48 snap cut 12 px into a row once the rows'
	# xs separation was counted (1024x600).
	var heights: Array = _visible_child_heights()
	var row_h: float = row_height()
	var max_menu_h: float = menu_cap(get_viewport_rect().size.y, _panel_seat_y(), row_h)
	var scroll_frame: VBoxContainer = ScrollFrame.new()
	scroll_frame.name = "MenuScroll"
	scroll_frame.custom_minimum_size = Vector2(
		scroll_width_for(_visible_rows()),
		list_height_for(heights, UIStyles.space("xs"), max_menu_h))
	scroll_frame.set_content(_menu_items)
	_expanded_panel.add_child(scroll_frame)
	_expanded_scroll = scroll_frame
	# Rows now exist: size each to its own words and the panel to the widest.
	call_deferred("_refit_rows")
	add_child(_expanded_panel)
	# Adopt into MenuManager's layer (round-6 fix for "menu still under
	# chat z layer"): chat is a child of MenuManager's CanvasLayer 20,
	# while MainMenuBar itself is scene-placed on HudLayer's root
	# CanvasLayer 10. CanvasLayer ordering always beats z_index, so no
	# z value under layer 10 could ever cover chat's z 300. Same
	# adoption the settings panel uses; the visual position is
	# viewport-relative and unchanged.
	_adopt_expanded_into_menu_manager()

func _create_menu_item(panel_id: String, text: String, hotkey: String, icon: String = "", is_special: bool = false) -> Button:
	var btn := Button.new()
	btn.name = "menu_item_%s" % panel_id
	# 48dp minimum height for touch; the WIDTH is the row's own label (the
	# fit law below), never a guessed 200 px that a longer word overflows.
	btn.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	btn.toggle_mode = false
	btn.focus_mode = Control.FOCUS_ALL
	btn.flat = false

	# ONE shortcut stamp. The icon for a plain panel IS the bracketed hotkey
	# ("[I]" for Inventory), so composing icon + hotkey printed the key twice:
	# round 59's frame read "[I] Inventory  [I]". A hotkey owns the one stamp;
	# a special row with no hotkey falls back to its own glyph.
	var display_text := text
	if hotkey != "":
		display_text = "%s  [%s]" % [text, hotkey]
	elif icon != "":
		display_text = "%s %s" % [icon, text]
	btn.text = display_text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.tooltip_text = "%s (Hotkey: %s)" % [text, hotkey] if hotkey != "" else text

	# A row INSIDE the expanded panel is a secondary action: the GhostButton
	# variation already means "flat until hover, then filled".
	btn.theme_type_variation = "GhostButton"

	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	btn.add_theme_color_override("font_color", _get_color("text_primary", UIStyles.COLORS.text_primary))
	btn.add_theme_color_override("font_focus_color", _get_color("accent_gold", UIStyles.COLORS.accent_gold))
	# The row is as wide as its own words. clip_text stays off, so a row can
	# never silently cut a letter; the panel is sized from these widths.
	btn.clip_text = false
	btn.custom_minimum_size.x = row_fit_width(btn)

	btn.pressed.connect(func(): _on_menu_item_pressed(panel_id))
	btn.focus_entered.connect(func(): _on_menu_item_focused(btn))
	# The row remembers what it SAYS and what it OPENS, so a rebind can rewrite
	# the stamp without rebuilding the menu (see `refresh_hotkeys`).
	btn.set_meta("panel_id", panel_id)
	btn.set_meta("row_text", text)
	btn.set_meta("row_icon", icon)

	return btn

func _get_color(key: String, fallback: Color) -> Color:
	if UIStyles and UIStyles.COLORS.has(key):
		return UIStyles.COLORS[key]
	return fallback


## The law action that opens `panel_id`, or "" when no key opens it. Reads the
## three halves of KeybindLaw in the order that makes a rebindable row win over
## the same panel named twice.
static func action_for_panel(panel_id: String) -> String:
	var pid: String = String(ROW_PANEL_ALIASES.get(panel_id, panel_id))
	for setting_key in KeybindLaw.setting_keys():
		var action: String = KeybindLaw.action_for(String(setting_key))
		if KeybindLaw.panel_for(action) == pid:
			return action
	# The HUD children (map, settings, combat log, waypoints) are not panels, so
	# the law names them in HUD_SPECIAL_ACTIONS instead.
	for action in KeybindLaw.HUD_SPECIAL_ACTIONS:
		if String(KeybindLaw.HUD_SPECIAL_ACTIONS[action]) == pid:
			return String(action)
	for action in KeybindLaw.other_actions():
		if KeybindLaw.panel_for(String(action)) == pid:
			return String(action)
	return ""


## The LIVE keycode for a panel stop: the player's saved rebind when there is
## one, else the law's authored default. `KeybindLaw.NO_KEY` when no key opens
## it. `im` is InputManager (passed, never read as a global, so a headless
## probe with no autoload cannot abort on it).
static func keycode_for_panel(panel_id: String, im: Node = null) -> int:
	var action := action_for_panel(panel_id)
	if action == "":
		return KeybindLaw.NO_KEY
	if im != null and is_instance_valid(im) and im.has_method("get_keybind"):
		var codes: Array = im.get_keybind(action)
		if codes.size() > 0 and int(codes[0]) > 0:
			return int(codes[0])
	var setting_key: String = KeybindLaw.setting_for(action)
	if setting_key != "":
		return KeybindLaw.default_for(setting_key)
	return KeybindLaw.other_key(action)


## The stamp a row prints, as a player reads it ("J", "F6"), or "" when the
## law binds the pane to no key.
static func key_label_for_panel(panel_id: String, im: Node = null) -> String:
	var code := keycode_for_panel(panel_id, im)
	if code <= 0:
		return ""
	return OS.get_keycode_string(code)


## Re-stamp EVERY row from the live bindings. Called when the menu opens, so a
## rebind made in Settings is true the next time the player looks.
func refresh_hotkeys() -> void:
	if _menu_items == null or not is_instance_valid(_menu_items):
		return
	var im := _input_manager()
	for child in _menu_items.get_children():
		if not (child is Button):
			continue
		var btn: Button = child as Button
		var pid: String = String(btn.get_meta("panel_id", ""))
		var base: String = String(btn.get_meta("row_text", ""))
		if pid == "" or base == "":
			continue
		var label := key_label_for_panel(pid, im)
		var icon: String = String(btn.get_meta("row_icon", ""))
		var text := base
		if label != "":
			text = "%s  [%s]" % [base, label]
		elif icon != "":
			text = "%s %s" % [icon, base]
		if text == btn.text:
			continue
		btn.text = text
		if label != "":
			btn.tooltip_text = "%s (Hotkey: %s)" % [base, label]
		else:
			btn.tooltip_text = base
	_refit_rows()


func _input_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("InputManager"))

func _on_menu_button_pressed() -> void:
	if _is_expanded:
		hide_expanded()
	else:
		show_expanded()

func _on_avatar_pressed() -> void:
	panel_requested.emit("character")
	hide_expanded()

func _on_settings_pressed() -> void:
	panel_requested.emit("settings")
	hide_expanded()

func _on_menu_item_pressed(panel_id: String) -> void:
	if panel_id == "close":
		hide_expanded()
	elif panel_id == "exit_to_select":
		# Straight out of the world: back to character select (the
		# GameManager state handles the scene swap + loading screen).
		hide_expanded()
		GameManager.change_state(GameManager.GameState.CHARACTER_SELECT)
	elif panel_id == "settings":
		panel_requested.emit("settings")
		hide_expanded()
	elif panel_id == "admin":
		panel_requested.emit("admin")
		hide_expanded()
	elif panel_id == "debug":
		panel_requested.emit("debug")
		hide_expanded()
	elif _press_hud_child(panel_id):
		# A HUD child (world map, combat log, waypoints) is not a MenuManager
		# panel: the bar presses it through the HUD's own dispatcher, the same
		# door the key takes. MenuManager already calls `_toggle_world_map`
		# this way; routing all of them here keeps ONE door.
		hide_expanded()
	else:
		panel_requested.emit(panel_id)
		hide_expanded()


## Press a HUD child through the law. False when this id is a MenuManager
## panel (or no dispatcher is mounted), so the caller can emit instead.
func _press_hud_child(panel_id: String) -> bool:
	var action := action_for_panel(panel_id)
	if action == "" or KeybindLaw.hud_special_for(action) != panel_id:
		return false
	if _hud == null or not is_instance_valid(_hud):
		return false
	var dispatcher: Node = _hud.get_node_or_null(NodePath("HudHotkeys"))
	if dispatcher == null or not dispatcher.has_method("_dispatch"):
		return false
	dispatcher.call("_dispatch", action)
	return true

func _on_menu_item_focused(item: Control) -> void:
	_last_focused_item = item
	# Keyboard focus walks the whole list, including rows below the fold: keep
	# the focused row inside the visible window so arrow/Tab navigation never
	# moves to a row the player cannot see.
	_scroll_row_into_view(item)

## The ScrollContainer inside the expanded menu's ScrollFrame, or null before
## the rows exist.
func _menu_scroll() -> ScrollContainer:
	if _expanded_scroll == null or not is_instance_valid(_expanded_scroll):
		return null
	return _expanded_scroll.find_child("Scroll", true, false) as ScrollContainer

func _scroll_row_into_view(row: Control) -> void:
	if row == null or not is_instance_valid(row):
		return
	var scroll := _menu_scroll()
	if scroll == null:
		return
	if not _is_expanded or not _expanded_panel.visible:
		return
	scroll.ensure_control_visible(row)

## Kill the panel's running open/close tween so one animation owns it at a time.
func _kill_panel_tween() -> void:
	if _panel_tween != null and _panel_tween.is_valid():
		_panel_tween.kill()
	_panel_tween = null

func show_expanded() -> void:
	_is_expanded = true
	# A rebind made since the menu was built must be true the next time the
	# player looks at it.
	refresh_hotkeys()
	_kill_panel_tween()
	# The seat comes from the law, never a literal: a notched display seats the
	# panel lower than 76, and the old literal tween pulled it up over the notch.
	var seat_y: float = _panel_seat_y()
	_expanded_panel.offset_top = seat_y - PANEL_GAP
	_expanded_panel.modulate.a = 0.0
	_expanded_panel.visible = true
	_menu_button.text = "X"
	_menu_button.tooltip_text = "Close Main Menu (M)"
	# Focus first visible menu item for keyboard navigation
	call_deferred("_focus_first_menu_item")

	# Animate in
	var tween := UIStyles.create_accessible_tween(self, 0.15)
	_panel_tween = tween
	tween.tween_property(_expanded_panel, "modulate:a", 1.0, 0.15)
	tween.tween_property(_expanded_panel, "offset_top", seat_y, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _focus_first_menu_item() -> void:
	if not _menu_items or not _is_expanded:
		return
	# A reopened menu starts at its first row: the list remembers the last
	# scroll, which used to leave the focused row off-screen.
	var scroll := _menu_scroll()
	if scroll != null:
		scroll.scroll_vertical = 0
	for child in _menu_items.get_children():
		if child.visible and child is Button and child.focus_mode != Control.FOCUS_NONE:
			child.grab_focus()
			_last_focused_item = child
			break

func hide_expanded() -> void:
	# `_ready` calls this to seat a CLOSED menu. Without this guard the panel
	# faded from alpha 1 for 0.1 s at boot (a flash of the whole menu) and the
	# deferred focus grab took the keyboard from the world.
	if not _is_expanded and not _expanded_panel.visible:
		return
	_is_expanded = false
	_menu_button.text = "Menu"
	_menu_button.tooltip_text = "Open Main Menu (M)"
	# Return focus to menu button
	call_deferred("_return_focus_to_menu_button")

	_kill_panel_tween()
	var closed_y: float = _panel_seat_y() - PANEL_GAP
	var tween := UIStyles.create_accessible_tween(self, 0.1)
	_panel_tween = tween
	tween.tween_property(_expanded_panel, "modulate:a", 0.0, 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(func(): _expanded_panel.visible = false)
	tween.tween_property(_expanded_panel, "offset_top", closed_y, 0.1)

func _return_focus_to_menu_button() -> void:
	_menu_button.grab_focus()

## `class_icon` is a RES path to the class icon (a .png under ui/icons),
## never a glyph: the card shows the class's own art. `class_display` is the
## class name, spoken in the chip's tooltip because the badge is an image.
func update_character_info(name: String, level: int, class_icon: String = "",
		class_display: String = "") -> void:
	if _class_icon != null:
		var tex: Texture2D = null
		if class_icon != "" and ResourceLoader.exists(class_icon):
			tex = load(class_icon) as Texture2D
		_class_icon.texture = tex
		_class_icon.visible = tex != null
	if _avatar_button:
		var hbox = _avatar_button.get_child(0)
		if hbox and hbox.get_child_count() >= 2:
			var vbox = hbox.get_child(1)
			if vbox and vbox.get_child_count() >= 2:
				var name_label = vbox.get_child(0)
				var level_label = vbox.get_child(1)
				if name_label:
					name_label.text = name
				if level_label:
					level_label.text = "Level %d" % level
		var spoken := "Character: %s" % name
		if class_display != "":
			spoken = "Character: %s - %s" % [name, class_display]
		spoken += " (Level %d)" % level
		_avatar_button.tooltip_text = spoken



func bind(hud: Node, menu_manager: Node) -> void:
	_hud = hud
	_mm = menu_manager

	if _mm:
		panel_requested.connect(Callable(_mm, "_on_main_menu_panel_requested"))

	# Re-check permissions after bind (in case GameManager wasn't ready)
	call_deferred("_check_permissions")
	call_deferred("_refresh_admin_debug_visibility")

func _input(event: InputEvent) -> void:
	# Close expanded menu on click outside
	if _is_expanded and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var mouse_pos := get_viewport().get_mouse_position()
		if not _expanded_panel.get_global_rect().has_point(mouse_pos) and not _menu_button.get_global_rect().has_point(mouse_pos):
			hide_expanded()

	# Touch support
	if _is_expanded and event is InputEventScreenTouch and event.pressed:
		var touch_pos: Vector2 = (event as InputEventScreenTouch).position
		if not _expanded_panel.get_global_rect().has_point(touch_pos) and not _menu_button.get_global_rect().has_point(touch_pos):
			hide_expanded()

	# Keyboard navigation: Escape to close
	if _is_expanded and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide_expanded()
		accept_event()

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_apply_high_contrast()
	elif what == NOTIFICATION_RESIZED:
		# A resized window can cross the tap floor (a phone rotated, a browser
		# window dragged) and can gain or lose a safe inset, so the bar re-solves
		# its own seat AND its list cap rather than keeping its boot numbers.
		# `_apply_frame_law` re-fits the rows, which re-caps the list; the
		# `_applying_frame` guard stops the offsets it writes from re-entering.
		_apply_frame_law()
		_apply_list_cap()

func _apply_high_contrast() -> void:
	# Check if high contrast mode is enabled via PlayerConfig
	var high_contrast := false
	if PlayerConfig:
		high_contrast = PlayerConfig.get_account_setting("high_contrast", false)

	if high_contrast:
		# High contrast is a PALETTE, not a second style: re-run the same
		# factories with the high-contrast colours instead of rebuilding five
		# styleboxes per button by hand.
		for btn in [_menu_button, _avatar_button, _settings_button]:
			if btn:
				UIStyles.apply_overlay_button(btn, UIStyles.HIGH_CONTRAST_COLORS.accent_gold,
						2, "sm", "xs", true)
				btn.add_theme_color_override("font_color", UIStyles.HIGH_CONTRAST_COLORS.text_primary)
				btn.add_theme_color_override("font_focus_color", UIStyles.HIGH_CONTRAST_COLORS.accent_gold)

		# The expanded panel's rows are the GhostButton variation: it already
		# owns flat / filled / focus, so only the separator needs a colour.
		if _menu_items:
			for child in _menu_items.get_children():
				if child is Button:
					child.add_theme_color_override("font_color", UIStyles.HIGH_CONTRAST_COLORS.text_primary)
					child.add_theme_color_override("font_focus_color", UIStyles.HIGH_CONTRAST_COLORS.accent_gold)
				elif child is HSeparator:
					child.add_theme_color_override("color", UIStyles.HIGH_CONTRAST_COLORS.border)

		if _expanded_panel:
			_expanded_panel.add_theme_stylebox_override("panel",
					UIStyles.create_high_contrast_panel_style())

func update_admin_debug_visibility(is_admin_or_mod: bool, is_dev_mode: bool) -> void:
	_is_admin_or_mod = is_admin_or_mod
	_is_dev_mode = is_dev_mode
	_refresh_admin_debug_visibility()


## The expanded menu is a child of MainMenuBar (scene-placed on
## HudLayer's root CanvasLayer 10), but chat lives on MenuManager's
## CanvasLayer 20. CanvasLayer order always beats z_index, so the
## round-5 z=350 could never beat chat's z=300 (play-test round 6:
## "menu is still underneath chat z layer"). Re-parent the expanded
## panel into MenuManager's layer -- the settings-panel adoption
## pattern, deferred one frame and written without ternaries (the
## headless probe aborts _ready on an unguarded autoload read).
func _adopt_expanded_into_menu_manager() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var mm = load("res://ui/components/menu_manager.gd").instance
	if mm == null or not is_instance_valid(mm):
		return
	if _expanded_panel == null or not is_instance_valid(_expanded_panel):
		return
	if _expanded_panel.get_parent() == mm:
		return
	_expanded_panel.get_parent().remove_child(_expanded_panel)
	mm.add_child(_expanded_panel)
