## CharacterPanel - Unified in-game character management
## Tabs: Inventory | Equipment | Stats | Skills
## Uses UIStyles for consistent theming
extends "res://ui/components/ui_panel.gd"
class_name CharacterPanel

const CharacterData = preload("res://core/schemas/character_data.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const Item = preload("res://core/schemas/item.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const StatId = preload("res://core/schemas/stat_id.gd")


## Tab definitions
enum Tab { INVENTORY, EQUIP, STATS, SKILLS, TITLES }
var _current_tab: Tab = Tab.INVENTORY

## Equipment slots. The ID is the CANONICAL `Item.EquipSlot` value -- this
## panel used to keep a private enum (HEAD=0, HANDS=2, WEAPON=5, RING1=7,
## ...) whose numbers are not the bag's, so every row asked about a
## different slot than its own label: the sword showed under "Ring", the
## weapon row showed GLOVES, and the Head row asked slot 0 (NONE) and could
## never fill. The name is presentation; the id is identity (round 72).
## The list is one row per CANONICAL slot the data can fill: authored items use
## slots 0..16 today, so every one of them has a row. It used to hold ten rows
## and five of the data's own slots had none -- SHOULDERS, ARMS, CLOAK, BELT and
## BREATHER were equipped and INVISIBLE, and the guaranteed TABLET (the one item
## every hero wears) had no row at all, so a hero carrying a world ward read
## `[Empty]` on all ten rows beside it (round 98).
##
## The order is presentation; the id is identity. `_find_equip_row` matches a
## slot by its position in THIS list, so the list and the built rows can never
## disagree.
const EQUIP_SLOTS: Array = [
	{"id": Item.EquipSlot.HEAD, "name": "Head", "icon": "helmet"},
	{"id": Item.EquipSlot.SHOULDERS, "name": "Shoulders", "icon": "armor"},
	{"id": Item.EquipSlot.CHEST, "name": "Chest", "icon": "armor"},
	{"id": Item.EquipSlot.ARMS, "name": "Bracers", "icon": "gloves"},
	{"id": Item.EquipSlot.GLOVES, "name": "Hands", "icon": "gloves"},
	{"id": Item.EquipSlot.LEGS, "name": "Legs", "icon": "boots"},
	{"id": Item.EquipSlot.FEET, "name": "Feet", "icon": "boots"},
	{"id": Item.EquipSlot.CLOAK, "name": "Cloak", "icon": "cloak"},
	{"id": Item.EquipSlot.BELT, "name": "Belt", "icon": "belt"},
	{"id": Item.EquipSlot.MAIN_HAND, "name": "Main Hand", "icon": "weapon"},
	{"id": Item.EquipSlot.OFF_HAND, "name": "Off Hand", "icon": "shield"},
	{"id": Item.EquipSlot.RING_1, "name": "Ring", "icon": "ring"},
	{"id": Item.EquipSlot.RING_2, "name": "Ring", "icon": "ring"},
	{"id": Item.EquipSlot.NECKLACE, "name": "Amulet", "icon": "amulet"},
	{"id": Item.EquipSlot.TABLET, "name": "Tablet", "icon": "accessory"},
	{"id": Item.EquipSlot.BREATHER, "name": "Breather", "icon": "accessory"},
	{"id": Item.EquipSlot.GLIDER, "name": "Glider", "icon": "cloak"}
]

## The appended CAPACITY lanes of `Item.EquipSlot` (ring 3..10, necklace 2/3,
## belt 2/3, cloak 2/3). They are real enum values, and NO authored item claims
## one today -- measured, `game/data/**` uses equip_slot 0..16 only -- so the
## panel draws no row for a lane nothing can fill. `test_equip_pane_rows` proves
## both halves: every value here IS an `EquipSlot`, and no record names one. The
## day an item does, that test fails and the row arrives with it.
const CAPACITY_LANES: Array = [
	Item.EquipSlot.RING_3, Item.EquipSlot.RING_4, Item.EquipSlot.RING_5,
	Item.EquipSlot.RING_6, Item.EquipSlot.RING_7, Item.EquipSlot.RING_8,
	Item.EquipSlot.RING_9, Item.EquipSlot.RING_10,
	Item.EquipSlot.NECKLACE_2, Item.EquipSlot.NECKLACE_3,
	Item.EquipSlot.BELT_2, Item.EquipSlot.BELT_3,
	Item.EquipSlot.CLOAK_2, Item.EquipSlot.CLOAK_3
]

## Components
var _bound_bag: Node = null
var _tab_bar: HBoxContainer
var _tab_contents: Dictionary = {}
var _equipped_items: Dictionary = {}  # slot -> item_data
var _selected_equip_slot: int = -1

## Tab buttons
var _tab_buttons: Array = []
var _char_data: CharacterData = null
## Buttons that take the live tap floor (bag Sort/Organize, Titles Change).
## Built once, re-read on open and on every canvas resize like the tab row.
var _floor_buttons: Array = []
## The bag tab's action row, whose height follows the floor too.
var _bag_actions: HBoxContainer = null
## The authored font size per control, captured ONCE so a settings pass scales
## from the rung instead of squaring the previous override (2x twice was 4x).
var _base_fonts: Dictionary = {}

## The sheet's authored board. On a tall canvas (the 500-wide web preview) a
## fixed 600x550 board scales down to a postage stamp and pushes Max Mana
## below the fold, so the board grows to fill most of a tall view while a
## landscape window keeps the authored width and only takes spare height.
const PANEL_BOX := Vector2(600, 550)
const TALL_ASPECT_MAX: float = 0.80
const TALL_VIEW_FRAC: float = 0.86
const PANEL_HEIGHT_MAX: float = 640.0

func _fitted_panel_size() -> Vector2:
	var vp := Vector2.ZERO
	if is_inside_tree():
		vp = get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return PANEL_BOX
	if vp.x / vp.y < TALL_ASPECT_MAX:
		return Vector2(minf(vp.x * TALL_VIEW_FRAC, 1180.0), minf(vp.y * TALL_VIEW_FRAC, 1500.0))
	return Vector2(minf(PANEL_BOX.x, vp.x * 0.92), minf(maxf(PANEL_BOX.y, vp.y * TALL_VIEW_FRAC), PANEL_HEIGHT_MAX))

func _ready() -> void:
	super._ready()
	set_title("Character")
	set_panel_size(_fitted_panel_size())
	_setup_accessibility()

	_setup_tabs()
	_show_tab(Tab.INVENTORY)

func open(player_id: String) -> void:
	set_panel_size(_fitted_panel_size())
	super.open(player_id)


## Populate on open (play-test round 6, item 5: every tab rendered
## empty). hud_services pushes character data on state changes, but a
## panel opened before that push (or in single-player contexts where
## the push never fires) rendered only skeletons. Self-resolve here:
## GameManager's selected character when the panel holds none, then
## refresh every tab so there is always real content on screen.
## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _gmanager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null

func _inv_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

func _title_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TitleService")) if tree and tree.root else null

func _on_open() -> void:
	# The box first: `UIPanel.open()` clamps the size and re-centers through a
	# zero-area parent (a Control under a CanvasLayer has no parent rect), so
	# this panel drew at (0,0) at every window size -- `test_panel_bounds`.
	# Then a window that changes while the panel is open places it again.
	QuestUI.place_modal(get_panel(), get_viewport_rect().size)
	_refresh_tab_floor()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_canvas_resized):
		vp.size_changed.connect(_on_canvas_resized)
	var _tree := Engine.get_main_loop() as SceneTree
	var game_manager := _tree.root.get_node_or_null(NodePath("GameManager")) if _tree and _tree.root else null
	if _char_data == null and game_manager and "selected_character_data" in game_manager:
		var data = game_manager.selected_character_data
		if data != null:
			_char_data = data
	refresh_inventory()
	refresh_stats()
	refresh_skills()
	refresh_titles()
	_apply_equip_row_height()


func _on_canvas_resized() -> void:
	_refresh_tab_floor()
	if visible:
		QuestUI.place_modal(get_panel(), get_viewport_rect().size)
		_apply_equip_row_height()

func _refresh_tab_floor() -> void:
	var floor_h: float = maxf(40.0, UIStyles.tap_floor())
	if _tab_bar != null and is_instance_valid(_tab_bar):
		_tab_bar.custom_minimum_size.y = floor_h
	if _bag_actions != null and is_instance_valid(_bag_actions):
		_bag_actions.custom_minimum_size.y = floor_h
	for btn in _floor_buttons:
		if btn != null and is_instance_valid(btn):
			(btn as Control).custom_minimum_size.y = floor_h


func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	# Apply default accessibility settings via the settings updater.
	update_accessibility_settings(false, 1.0, false)
## Scale one control's text from its authored size. The base is captured the
## first time the control is seen, so repeated settings broadcasts land on
## `base * scale` and can never compound (2x twice used to be 4x, and the old
## code read `UIStyles.get_text_scale()` instead of the argument it was given).
func _apply_text_scale(ctrl: Control, scale: float) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	var key: int = ctrl.get_instance_id()
	if not _base_fonts.has(key):
		var current: int = ctrl.get_theme_font_size("font_size")
		if current <= 0:
			current = UIStyles.font_rung("body")
		_base_fonts[key] = current
	ctrl.add_theme_font_size_override("font_size", maxi(1, int(round(float(_base_fonts[key]) * scale))))

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	var scale: float = text_scale if text_scale > 0.0 else 1.0
	# Update tab buttons
	for btn in _tab_buttons:
		if btn and is_instance_valid(btn):
			btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			_apply_text_scale(btn, scale)
	# The floor-tracked action buttons (Sort/Organize, Titles Change)
	for btn in _floor_buttons:
		if btn and is_instance_valid(btn):
			btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			_apply_text_scale(btn, scale)

	# Update equipment slot buttons through the row cache (the old path named a
	# node layout this sheet no longer builds, so the loop never ran).
	for row in _equip_row_cache.values():
		if row == null or not is_instance_valid(row):
			continue
		var slot_btn: Button = (row as Node).get_node_or_null("SlotButton") as Button
		if slot_btn != null:
			slot_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			_apply_text_scale(slot_btn, scale)

	# Update content panels
	if _tab_contents:
		for content in _tab_contents.values():
			if content and is_instance_valid(content):
				for child in content.get_children():
					if child is Button:
						child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
						_apply_text_scale(child, scale)
					elif child is PanelContainer:
						child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
						var style: StyleBoxFlat = child.get_theme_stylebox("panel")
						if style:
							if high_contrast:
								style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
								style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
							else:
								style.bg_color = UIStyles.COLORS.background_dark
								style.border_color = UIStyles.COLORS.border


func _setup_tabs() -> void:
	var panel := get_panel()
	if not panel:
		return

	# Find main container
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

	# Create tab bar
	var tabs := [
		{"id": Tab.INVENTORY, "name": "Inventory", "key": KEY_I},
		{"id": Tab.EQUIP, "name": "Equipment", "key": KEY_E},
		{"id": Tab.STATS, "name": "Stats", "key": KEY_S},
		{"id": Tab.SKILLS, "name": "Skills", "key": KEY_K},
			{"id": Tab.TITLES, "name": "Titles", "key": KEY_T}
	]

	# The row owns the exclusive group and the TabButton variation; the panel
	# only tracks the buttons for shortcut switching.
	_tab_bar = UIStyles.create_tab_row(tabs, _on_tab_clicked)
	# Same tab height as Settings at the 1280x720 canvas (and never under the
	# live tap floor on a smaller glass).
	_tab_bar.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	main.add_child(_tab_bar)
	for child in _tab_bar.get_children():
		if child is Button:
			_tab_buttons.append(child)

	# Create separator
	var sep := Control.new()
	sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_bar.add_child(sep)

	# Create tab content containers. Tab is an enum (a Dictionary of
	# NAME -> int); iterating it directly yields the String names, which
	# broke both the "TabContent_%d" format and _show_tab()'s int lookup.
	# Play-day feedback #6: the containers EXPAND FILL horizontally too
	# -- ScrollContainers default to a 0-width fit, which left the tab
	# bodies invisible even where content existed.
	for tab in Tab.values():
		var container := preload("res://ui/components/drag_scroll.gd").new()
		container.name = "TabContent_%d" % tab
		container.visible = false
		container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		main.add_child(container)
		_tab_contents[tab] = container

	# Setup each tab content
	_setup_inventory_tab()
	_setup_equip_tab()
	_setup_stats_tab()
	_setup_skills_tab()
	_setup_titles_tab()
	# Every floor-tracked button now exists: stamp the row and the actions.
	_refresh_tab_floor()

func _on_tab_clicked(tab_id: int) -> void:
	_show_tab(tab_id)


func _show_tab(tab_id: int) -> void:
	_current_tab = tab_id

	# Update tab buttons
	for i in range(_tab_buttons.size()):
		var btn: Button = _tab_buttons[i]
		# The group unpresses the others; the TabButton variation paints the
		# active stop, so no colour is overridden here.
		btn.button_pressed = (i == tab_id)

	# Show/hide tab contents. Iterate Tab.values() (ints) -- _tab_contents
	# is keyed by those same ints from _setup_tabs. Iterating the enum
	# itself yields the String NAMES, every lookup missed, and NO tab
	# body was ever shown: tabs painted, body blank (play-test round 11
	# screenshot -- the R6 fix note even called this lookup out, but only
	# the _setup_tabs half got fixed).
	for tab in Tab.values():
		var container: Control = _tab_contents.get(tab)
		if container:
			container.visible = (tab == tab_id)

	# Live re-render: the panel can stay open through equip/unequip and
	# level-ups, so the stats/skills bodies re-read their books every
	# time they come back on screen (issue #21's stale-truth law).
	# The EQUIP tab is on that list too: it is the one body whose rows are
	# read as truth by a player deciding what to wear, and it used to paint
	# only on a bag signal -- so a panel opened after creation showed the
	# hero's worn tablet as `[Empty]` until something else equipped.
	if tab_id == Tab.STATS:
		refresh_stats()
	elif tab_id == Tab.SKILLS:
		refresh_skills()
	elif tab_id == Tab.EQUIP:
		_refresh_equipment_display()
		_apply_equip_row_height()
	elif tab_id == Tab.TITLES:
		refresh_titles()

## ============================================================================
## INVENTORY TAB
## ============================================================================

## The bag cell is sized from the NAME it must show, not from a magic 50 px.
## The 2026-12-08 play frame showed caption-rung (10 px) labels in 50 px cells
## with three wrapped lines spilling into the row below. The rung is `small`
## (the readable floor), the box is the font's own measure of the widest WORD
## (a wrapped name breaks at a space, never mid-word) and two lines of height.
## The panel's ONE word for an empty state. `[Empty]` was already the slot
## button's text; the Titles tab said `[None]` for a title part, so the same
## sheet used two words for one idea (round 104 named it: the sheet must not
## read a bracketed word that is not its empty state).
const EMPTY_TEXT: String = UIStyles.EMPTY_TEXT

## The equipment body's scroll bar, in canvas units. 8 px is what Godot gives a
## bar with no authored width; at an 800x450 window that is 5 physical px, under
## any tap floor, and a frame read it as "no bar at all".
## The bar's width is the ONE law's now (`UIStyles.dress_scrollbar`); this alias
## exists so a caller that already names the panel's label keeps compiling.
const SCROLLBAR_WIDTH: int = UIStyles.SCROLLBAR_WIDTH
## The equipment row's authored height, and the pad a row leaves around its own
## button. A row IS a button, so it obeys the touch law: a 48-unit row lands on
## 30 PHYSICAL px at an 800x450 glass and a finger misses it, so
## `equip_row_height` answers what the window needs (`max(EQUIP_ROW_MIN,
## tap_floor)`), measured against the GLASS the finger touches.
const EQUIP_ROW_MIN: float = 48.0
const EQUIP_ROW_PAD: float = 8.0
const SLOT_NAME_RUNG: String = "small"
const SLOT_NAME_LINES: int = 2
const SLOT_PAD: int = 8
const SLOT_MIN_SIZE: float = 56.0
## Grid width used for the column count before the first layout pass has given
## the grid a real width (the panel content is 600 wide by default).
const GRID_MEASURE_WIDTH: float = 380.0

## The cell box a list of names needs. Static so the readability gate can hold
## the law without a live bag or a live panel.
static func slot_box_for(names: Array) -> Vector2:
	var f: Font = ThemeDB.fallback_font
	var size: int = UIStyles.font_rung(SLOT_NAME_RUNG)
	var widest: float = SLOT_MIN_SIZE - float(SLOT_PAD * 2)
	for raw in names:
		for word in String(raw).split(" ", false):
			widest = maxf(widest, f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	var height: float = f.get_height(size) * float(SLOT_NAME_LINES) + float(SLOT_PAD)
	return Vector2(widest + float(SLOT_PAD * 2), maxf(SLOT_MIN_SIZE, height))

## The one name-label law: a readable rung, two lines at most, an ellipsis past
## that. The slot itself carries the FULL name (tooltip, long-press panel and
## the announced name), so a trimmed name is never the only way to learn it.
static func apply_slot_name_law(lbl: Label) -> void:
	lbl.add_theme_font_size_override("font_size", UIStyles.font_rung(SLOT_NAME_RUNG))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.max_lines_visible = SLOT_NAME_LINES
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.clip_text = true

## How many measured cells fit across a grid this wide (never more than five:
## the bag's authored columns).
static func columns_for(width: float, cell_w: float, separation: float) -> int:
	if cell_w <= 0.0:
		return 1
	var fit: int = int(floor((width + separation) / (cell_w + separation)))
	return clampi(fit, 1, 5)

## The equipment row's height for a GIVEN window: the authored minimum, or the
## tap floor in canvas units when the window is small enough to need it. Static so
## the gate can hold the law at 800x360 without building a panel.
static func equip_row_height_for(window_px: Vector2, canvas_px: Vector2) -> float:
	return maxf(EQUIP_ROW_MIN, UIStyles.tap_floor_canvas(window_px, canvas_px))


## THE GLASS SIZE: how many physical px a canvas of `canvas_px` covers when the
## renderer scales it by `scale`. `DisplayServer.window_get_size()` is NOT that
## answer -- a live 800x450 rig answered (1920, 1080), the whole screen, while the
## canvas was 1280x720 and one unit was 0.625 px, so the floor came out 29.3
## units and a 48-unit row drew 30 physical px. The renderer's own
## `get_final_transform()` is the factor a finger feels; multiply by it.
static func glass_size_for(canvas_px: Vector2, scale: float) -> Vector2:
	return PointerLaw.glass_size_for(canvas_px, scale)


## The row's height when the canvas is scaled by `scale`: the same tap-floor law,
## fed the size the finger sees instead of the size an OS call reports.
static func equip_row_height_for_glass(canvas_px: Vector2, scale: float) -> float:
	return equip_row_height_for(glass_size_for(canvas_px, scale), canvas_px)


## The canvas -> glass factor the renderer is using for `win`. 1.0 when a host
## has no glass at all (a headless run: one canvas unit IS one px, the 1:1
## fallback `UIStyles.canvas_scale_for` documents), so the floor never collapses
## to nothing and never balloons (a headless root's transform answered 0.05,
## which made a 48-unit row 880).
static func drawable_scale(win: Window) -> float:
	return PointerLaw.drawable_scale(win)


## [glass_px, canvas_px] for the window this game is running in: the canvas the
## layout draws in, and the physical px that canvas covers.
static func live_glass_sizes() -> Array:
	var sizes: Array = PointerLaw.glass_sizes()
	if (sizes[0] as Vector2) == Vector2.ZERO:
		var base: Vector2 = UIStyles.BASE_CANVAS
		return [base, base]
	return sizes


## The tap floor in canvas units for the GLASS this game is on: the same pair
## `equip_row_height` reads, so a row and its button can never disagree about
## what a finger needs.
static func live_tap_floor() -> float:
	var sizes: Array = live_glass_sizes()
	return UIStyles.tap_floor_canvas(sizes[0], sizes[1])


## The same law for the window this game is running in.
static func equip_row_height() -> float:
	var sizes: Array = live_glass_sizes()
	return equip_row_height_for(sizes[0], sizes[1])


## THE WHOLE-ROW CUT: how tall the list body may be so it ends on a row edge.
## The law is `UIStyles.snap_body_height` -- ONE source for every scroll body
## (round 109 moved it off this pane, because the bag kept the same sliver).
## Kept as a named delegate so a caller that reads the panel's own law still
## reads the same number.
static func snapped_body_height(available: float, pitch: float) -> float:
	return UIStyles.snap_body_height(available, pitch)

func _setup_inventory_tab() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.INVENTORY)
	if not container:
		return

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The scroll bar draws over the body's right strip; reserve its width so
	# the last grid column and the right-aligned Weight readout are never cut
	# behind the bar.
	var body := MarginContainer.new()
	body.name = "InvBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("margin_right", SCROLLBAR_WIDTH + int(UIStyles.space("xs")))
	container.add_child(body)
	body.add_child(vbox)

	# Inventory grid
	var grid := GridContainer.new()
	grid.name = "InventoryGrid"
	grid.columns = 5
	grid.custom_minimum_size.y = 300
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", UIStyles.space("sm"))
	grid.add_theme_constant_override("v_separation", UIStyles.space("sm"))
	vbox.add_child(grid)
	# The column count is measured from the grid's real width. On first open the
	# panel is still hidden (width 0), so the grid measured from a 380 px
	# fallback and came up as three oversized columns until a bag signal
	# refreshed it. Re-measure whenever the grid's own width changes instead.
	if not grid.resized.is_connected(_on_inventory_grid_resized):
		grid.resized.connect(_on_inventory_grid_resized)

	# Create 20 inventory slots
	for i in range(20):
		var slot := _create_inventory_slot(i)
		grid.add_child(slot)

	# The bag summary sits on its own rule, like the derived-stats block.
	var rule := HSeparator.new()
	vbox.add_child(rule)

	# Gold display
	var gold_row := HBoxContainer.new()
	gold_row.custom_minimum_size.y = 30
	vbox.add_child(gold_row)

	var gold_label := Label.new()
	gold_label.text = "Gold: 0"
	gold_label.name = "GoldLabel"
	gold_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gold_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_label.tooltip_text = "Gold carried"
	gold_row.add_child(gold_label)

	# Stats summary, aligned to the far edge so the row reads as two columns.
	var stats_label := Label.new()
	stats_label.text = "Weight: 0/100"
	stats_label.name = "WeightLabel"
	stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stats_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stats_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	stats_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	stats_label.tooltip_text = "Weight carried out of capacity"
	gold_row.add_child(stats_label)

	# The actions anchor to the foot of the sheet so the lower half of the bag
	# tab does not end in a dead block of panel.
	var push := Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(push)

	# Quick actions. Both are real touch targets at the LIVE tap floor (they were
	# bare GhostButtons at the theme's 36 px minimum) and share the row.
	var actions := HBoxContainer.new()
	actions.name = "BagActions"
	actions.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	actions.add_theme_constant_override("separation", UIStyles.space("sm"))
	vbox.add_child(actions)
	_bag_actions = actions

	var sort_btn := Button.new()
	sort_btn.name = "SortButton"
	sort_btn.text = "Sort"
	sort_btn.theme_type_variation = "GhostButton"
	sort_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sort_btn.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	sort_btn.tooltip_text = "Sort items A to Z"
	sort_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	sort_btn.pressed.connect(_on_sort_inventory)
	actions.add_child(sort_btn)
	_floor_buttons.append(sort_btn)

	var organize_btn := Button.new()
	organize_btn.name = "OrganizeButton"
	organize_btn.text = "Organize"
	organize_btn.theme_type_variation = "GhostButton"
	organize_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	organize_btn.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	organize_btn.tooltip_text = "Group items by category"
	organize_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	organize_btn.pressed.connect(_on_organize_inventory)
	actions.add_child(organize_btn)
	_floor_buttons.append(organize_btn)

func _create_inventory_slot(index: int) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(SLOT_MIN_SIZE, SLOT_MIN_SIZE)
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.name = "Slot_%d" % index

	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "none", "xs"))

	# Slot number, in the BOTTOM-LEFT corner. A PanelContainer lays its child
	# out itself, so the anchor preset alone did nothing and the caption sat at
	# the top-left; the expand flag plus bottom alignment is what puts it at
	# the foot of the cell where it was meant to read.
	var num := Label.new()
	num.text = str(index + 1)
	num.size_flags_vertical = Control.SIZE_EXPAND_FILL
	num.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	num.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	num.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	slot.add_child(num)

	return slot

## Sort / Organize used to be dead buttons that only toasted "sorted" while
## the bag stayed in the same order. Both now reorder the REAL bag through the
## bag's own slot swap: Sort is alphabetical by name, Organize groups by item
## category first. Occupied slots are compacted to the front in both.
func _on_inventory_grid_resized() -> void:
	if not is_visible_in_tree():
		return
	_refresh_inventory_grid()


func _on_sort_inventory() -> void:
	if _apply_bag_order(false):
		show_notification("Inventory sorted")
	else:
		show_notification("Inventory is already in order")

func _on_organize_inventory() -> void:
	if _apply_bag_order(true):
		show_notification("Inventory organized")
	else:
		show_notification("Inventory is already organized")

func _apply_bag_order(by_category: bool) -> bool:
	var inv = _resolve_inventory()
	if inv == null or not inv.has_method("swap_bag_slots"):
		return false
	var raw = inv.get("_inventory")
	if not (raw is Array):
		return false
	var items: Array = []
	for slot in range(raw.size()):
		if raw[slot] != null:
			items.append(raw[slot])
	items.sort_custom(func(a, b) -> bool:
		if by_category and int(a.item_category) != int(b.item_category):
			return int(a.item_category) < int(b.item_category)
		var na: String = _item_label(a).to_lower()
		var nb: String = _item_label(b).to_lower()
		if na != nb:
			return na < nb
		return a.get_instance_id() < b.get_instance_id())
	var moved := false
	for i in range(items.size()):
		if raw[i] == items[i]:
			continue
		var j: int = -1
		for k in range(i + 1, raw.size()):
			if raw[k] == items[i]:
				j = k
				break
		if j >= 0 and inv.swap_bag_slots(i, j):
			moved = true
	return moved

## ============================================================================
## EQUIPMENT TAB
## ============================================================================

func _setup_equip_tab() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.EQUIP)
	if not container:
		return

	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(hbox)

	# Equipment slots (left side)
	var equip_area := VBoxContainer.new()
	equip_area.name = "EquipArea"
	equip_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(equip_area)

	for slot_data in EQUIP_SLOTS:
		var row := _create_equip_slot_row(slot_data)
		equip_area.add_child(row)

	# THE PREVIEW PLACEHOLDER IS GONE (round 104). A 800x450 frame read
	# `[Character\nPreview]` as a bracketed hole in the middle of the sheet: a
	# placeholder a player READS is worse than no row, and this one named nothing
	# it could become. A real preview is a second body: `PlayerBodyModel` mounts
	# the hero's GLB and its gear MESHES onto the LIVE world body, so a copy in a
	# 2D panel would need a second skeleton and a second gear mount -- two
	# sources of truth for what the hero wears, which is the drift AGENTS.md
	# warns about. The column it held now carries the equipment STATS, which are
	# real numbers read off the same `equipped` ledger the rows above show.
	# A gutter between the worn-slot rows and the stats column: without it the
	# longest stat name ("Intelligence:") almost touched the slot buttons.
	var gutter := Control.new()
	gutter.name = "StatsGutter"
	gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gutter.custom_minimum_size.x = float(UIStyles.space("sm"))
	hbox.add_child(gutter)

	var stats_area := VBoxContainer.new()
	stats_area.name = "EquipStats"
	stats_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(stats_area)

	var stats_title := Label.new()
	stats_title.name = "EquipStatsTitle"
	stats_title.text = "Equipment Stats"
	stats_title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	stats_title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	stats_area.add_child(stats_title)

	var stats_list := VBoxContainer.new()
	stats_list.name = "StatsList"
	stats_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	stats_area.add_child(stats_list)
	_equip_stat_list = stats_list
	_equip_stat_rows.clear()

	# The worn gear's REAL bonuses: one row per canonical primary (plus any
	# other stat a record grants, added on refresh). These used to be six static
	# "+0" rows that no refresh ever touched, so the column lied about every
	# equipped item -- and their right-aligned values were clipped behind the
	# scroll bar.
	for key in StatId.PRIMARY:
		var row := _create_equip_stat_row(str(key))
		stats_list.add_child(row)

	# The vertical scroll bar draws over the content's right strip; reserve its
	# width so the right-aligned Equipment Stats values are never under it.
	var bar_pad := Control.new()
	bar_pad.name = "ScrollBarPad"
	bar_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_pad.custom_minimum_size.x = float(SCROLLBAR_WIDTH) + float(UIStyles.space("xs"))
	hbox.add_child(bar_pad)

	# SIXTEEN ROWS ARE TALLER THAN THE TAB BODY, and a frame proved the player
	# could not TELL (an 8 px grabber at the panel's edge, dark on dark, read as
	# nothing). The scroll was sound -- the accessibility was not.
	_dress_scroll_affordance(container)

	# A ROW IS NEVER HALF DRAWN (round 104). The next confirmation frame read the
	# 10th row cut mid-row at the body's bottom edge. Zero separation makes the
	# pitch exactly the row height, and the body is snapped to a whole number of
	# rows so the list can only end on a row edge.
	equip_area.add_theme_constant_override("separation", 0)
	_snap_equip_body(container)
	if not container.resized.is_connected(_on_equip_body_resized):
		container.resized.connect(_on_equip_body_resized)


## The whole law for "there is more below": one styled, wrist-width bar on the
## body's own right edge. Measured before (round 104): visible, 8 px wide,
## `COLORS.border` is never applied, so it painted the stock theme's grey on a
## dark panel. A bar a player can SEE and DRAG is the affordance; the wheel and
## a finger keep working.
##
## Every stylebox comes from `UIStyles.create_solid_style` (a factory), never a
## hand-built box, so `test_ui_buttons` stays green.
func _dress_scroll_affordance(container: ScrollContainer) -> void:
	# ONE dress (round 108): the width and the boxes live in `UIStyles`, so the
	# bag and every menu body cannot drift from this bar.
	UIStyles.dress_scrollbar(container)


## THE SNAP IS IDEMPOTENT: a body already ending on a row edge is left alone, so
## the `resized` signal cannot feed itself into a shrinking loop (the guard and
## the `SIZE_FILL` below are both part of that).
var _snapping_equip: bool = false


func _on_equip_body_resized() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.EQUIP)
	if container == null:
		return
	_snap_equip_body(container)


## A WINDOW CAN CHANGE under a row that is built once: the row height is a
## PHYSICAL law, so the rows are re-measured when the glass changes (the canvas
## resize the panel already listens to, and every tab switch). Without this a
## panel built on a phone kept laptop rows, and vice versa.
func _apply_equip_row_height() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.EQUIP)
	if container == null:
		return
	var area: Node = container.find_child("EquipArea", true, false)
	if area == null:
		return
	var pitch: float = equip_row_height()
	var floor_units: float = live_tap_floor()
	for child in area.get_children():
		var row: Control = child as Control
		if row == null:
			continue
		row.custom_minimum_size.y = pitch
		var btn: Button = row.get_node_or_null("SlotButton") as Button
		if btn != null:
			btn.custom_minimum_size.y = maxf(floor_units, pitch - EQUIP_ROW_PAD)
	_snap_equip_body(container)


func _snap_equip_body(container: ScrollContainer) -> void:
	if container == null or _snapping_equip:
		return
	var pitch: float = equip_row_height()
	var available: float = container.size.y
	if available <= 0.0 or pitch <= 0.0:
		return
	var snapped: float = snapped_body_height(available, pitch)
	if snapped <= 0.0 or snapped >= available - 0.5:
		return
	_snapping_equip = true
	container.custom_minimum_size.y = snapped
	# Fill, never expand: an expanding body is stretched back to the half row the
	# snap just removed, and the next resize snaps it again -- a shrink loop.
	container.size_flags_vertical = Control.SIZE_FILL
	_snapping_equip = false


func _create_equip_slot_row(slot_data: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Equip_%d" % int(slot_data.id)
	var row_h: float = equip_row_height()
	row.custom_minimum_size.y = row_h

	# Slot name
	var name_lbl := Label.new()
	name_lbl.name = "SlotName"
	name_lbl.text = slot_data.name
	name_lbl.custom_minimum_size.x = 80
	name_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(name_lbl)

	# Slot button. The announced name is written at every paint (see
	# `_paint_equip_rows`): a screen reader hears the SLOT and what fills it, so
	# a row never reads as a bare "[Empty]" button with no owner.
	var slot_btn := Button.new()
	slot_btn.name = "SlotButton"
	slot_btn.text = EMPTY_TEXT
	# The button keeps the tap floor too: the row's pad may not eat its target.
	slot_btn.custom_minimum_size = Vector2(120, maxf(live_tap_floor(), row_h - EQUIP_ROW_PAD))
	# The button fills the rest of the row instead of ending at 120 px and
	# leaving a dead gap before the Equipment Stats column.
	slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	slot_btn.accessibility_name = "%s: Empty" % str(slot_data.name)
	slot_btn.pressed.connect(_on_equip_slot_clicked.bind(slot_data.id))
	row.add_child(slot_btn)

	return row

## One row of the Equipment tab's stats column, named by its canonical stat
## key so the refresh can find it. The name label expands, the value hugs the
## column's right edge.
func _create_equip_stat_row(key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "EquipStat_" + key
	row.custom_minimum_size.y = 30
	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = key.replace("_", " ").capitalize() + ":"
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(name_lbl)
	var val_lbl := Label.new()
	val_lbl.name = "Value"
	val_lbl.text = "+0"
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	val_lbl.add_theme_color_override("font_color", UIStyles.COLORS.success)
	row.add_child(val_lbl)
	_equip_stat_rows[key] = {"row": row, "value": val_lbl}
	return row


static func _format_stat_bonus(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return "+%d" % int(roundf(v))
	return "+%.2f" % v


## Paint the Equipment tab's stats column from the live gear totals: the same
## `get_equipment_stats()` the Stats tab adds onto each primary. The primaries
## always show (+0 when bare); any other stat gets a row only while non-zero.
func _refresh_equip_stats(inv) -> void:
	if _equip_stat_list == null or not is_instance_valid(_equip_stat_list):
		return
	var gear: Dictionary = {}
	if inv != null and inv.has_method("get_equipment_stats"):
		gear = inv.get_equipment_stats()
	for key in _equip_stat_rows:
		var entry: Dictionary = _equip_stat_rows[key]
		var row: Control = entry["row"]
		var val_lbl: Label = entry["value"]
		if row == null or not is_instance_valid(row):
			continue
		var v: float = float(gear.get(key, 0.0))
		val_lbl.text = _format_stat_bonus(v)
		if not StatId.PRIMARY.has(key):
			row.visible = not is_zero_approx(v)
	for raw_key in gear:
		var key: String = str(raw_key)
		if _equip_stat_rows.has(key):
			continue
		var row := _create_equip_stat_row(key)
		_equip_stat_list.add_child(row)
		_equip_stat_rows[key]["value"].text = _format_stat_bonus(float(gear[raw_key]))


func _on_equip_slot_clicked(slot_id: int) -> void:
	_selected_equip_slot = slot_id

	var panel_tree := Engine.get_main_loop() as SceneTree
	var inv_service := panel_tree.root.get_node_or_null(NodePath("InventoryService")) if panel_tree and panel_tree.root else null
	if not inv_service:
		show_notification("InventoryService unavailable", false)
		return

	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var inv: InventoryComponent = inv_service.get_inventory(player_id)
	if inv == null:
		show_notification("Could not load inventory", false)
		return

	var equipped: Item = inv.get_equipped(slot_id)
	if equipped != null:
		_show_equipped_item_menu(equipped, slot_id)
	else:
		_show_empty_slot_menu(slot_id)

func _show_equipped_item_menu(item: Item, slot_id: int) -> void:
		InteractionModal.show_content(self, _item_label(item),
		"What would you like to do?",
		func(content: VBoxContainer, modal: Control) -> void:
			var unequip_btn := _modal_action("Unequip")
			unequip_btn.pressed.connect(func() -> void:
				modal.close_modal()
				_unequip_item(slot_id)
			)
			content.add_child(unequip_btn)
			var info_btn := _modal_action("View Details")
			info_btn.pressed.connect(func() -> void:
				modal.close_modal()
				_show_item_details(item)
			)
			content.add_child(info_btn),
		"", false)


## A full-width row for a content modal: the row IS the action, so it must be
## a themed, named, focusable touch target at the live tap floor. Callers
## pass a CTA variation when the action is a forward verb (equipping a title);
## list rows and secondary verbs stay the GhostButton family.
func _modal_action(text: String, variation: String = "GhostButton",
		spoken: String = "", description: String = "") -> Button:
	var btn := Button.new()
	btn.text = text
	btn.theme_type_variation = variation
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(0, maxf(44.0, UIStyles.tap_floor()))
	UIStyles.apply_accessibility(btn, spoken if spoken != "" else text,
		description if description != "" else "Runs this action in this dialog.", btn.focus_mode)
	return btn

func _show_empty_slot_menu(slot_id: int) -> void:
	_show_equip_item_picker(slot_id)

func _show_equip_item_picker(slot_id: int) -> void:
	var panel_tree := Engine.get_main_loop() as SceneTree
	var inv_service := panel_tree.root.get_node_or_null(NodePath("InventoryService")) if panel_tree and panel_tree.root else null
	if not inv_service:
		show_notification("InventoryService unavailable", false)
		return

	var player_id := str(_pm().get_local_player_id()) if _pm() else ""
	if player_id.is_empty():
		return

	var inv: InventoryComponent = inv_service.get_inventory(player_id)
	if inv == null:
		show_notification("Could not load inventory", false)
		return

	# Get slot name for display
	var slot_name := _get_slot_name(slot_id)

	# Find items that can be equipped in this slot. The bag's store is
	# index-addressed `_inventory` -- `_items` was never a member, so
	# this list always came back empty and every picker said "No
	# equippable items" forever (same dead key the probe caught).
	var equippable: Array[Item] = []
	for slot in range(inv._inventory.size()):
		var item: Item = inv._inventory[slot]
		if item and item.equip_slot == slot_id and item.can_equip():
			equippable.append(item)

	if equippable.is_empty():
		show_notification("No equippable items for %s slot" % slot_name)
		return

	# The rows ARE the dialog: clicking one equips it.
	InteractionModal.show_content(self, "Equip Item - %s" % slot_name, "",
		func(content: VBoxContainer, modal: Control) -> void:
			var scroll := preload("res://ui/components/drag_scroll.gd").new()
			scroll.custom_minimum_size = Vector2(300, 240)
			content.add_child(scroll)
			var item_list := VBoxContainer.new()
			item_list.name = "ItemList"
			scroll.add_child(item_list)
			var floor_h: float = maxf(44.0, UIStyles.tap_floor())
			for item: Item in equippable:
				var row := HBoxContainer.new()
				row.custom_minimum_size.y = floor_h
				var icon := TextureRect.new()
				icon.custom_minimum_size = Vector2(32, 32)
				icon.texture = IconResolver.get_item_icon(item)
				row.add_child(icon)
				var name_lbl := Label.new()
				name_lbl.text = _item_label(item)
				name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(name_lbl)
				var equip_btn := Button.new()
				equip_btn.text = "Equip"
				equip_btn.theme_type_variation = "PrimaryButton"
				equip_btn.focus_mode = Control.FOCUS_ALL
				equip_btn.custom_minimum_size.y = floor_h
				equip_btn.tooltip_text = "Equip %s" % name_lbl.text
				UIStyles.apply_accessibility(equip_btn, "Equip %s" % name_lbl.text,
					"Equips %s in the %s slot." % [name_lbl.text, slot_name], Control.FOCUS_ALL)
				equip_btn.pressed.connect(func() -> void:
					modal.close_modal()
					_equip_item_from_picker(inv, item, slot_id)
				)
				row.add_child(equip_btn)
				item_list.add_child(row),
		"", false)

## An item's spoken/written name, from the ONE field that carries it. A
## loaded `.tres` has no Resource `name` at all, so `item.name` raised
## `Invalid access to property 'name'` and the equip menu never painted its
## title (round 72). `display_name` first, then the id, then a plain
## placeholder -- never the Resource's file name.
func _item_label(item: Item) -> String:
	if item == null:
		return "Unknown Item"
	if not str(item.display_name).is_empty():
		return str(item.display_name)
	if not str(item.id).is_empty():
		return str(item.id)
	return "Unknown Item"


func _get_slot_name(slot_id: int) -> String:
	for slot_data in EQUIP_SLOTS:
		if int(slot_data.id) == int(slot_id):
			return str(slot_data.name)
	# Any other legal slot (belt, cloak, shoulder, breather, tablet) still
	# gets a readable name from the canonical vocabulary.
	var raw := String(Item.EquipSlot.keys()[slot_id]) if slot_id >= 0 and slot_id < Item.EquipSlot.keys().size() else ""
	if raw.is_empty():
		return "Unknown"
	return raw.capitalize().replace("_", " ")

func _equip_item_from_picker(inv: InventoryComponent, item: Item, slot_id: int) -> void:
	# Find the inventory slot containing this item (index-addressed
	# `_inventory` -- `_items` was never a member, so this lookup always
	# fell through to "Could not find item in inventory").
	var inv_slot: int = -1
	for slot in range(inv._inventory.size()):
		if inv._inventory[slot] == item:
			inv_slot = slot
			break

	if inv_slot < 0:
		show_notification("Could not find item in inventory", false)
		return

	# Equip the item
	if inv.equip_item(inv_slot):
		show_notification("Equipped %s" % _item_label(item))
		_refresh_equipment_display()
		refresh_stats()
	else:
		show_notification("Failed to equip item", false)

func _unequip_item(slot_id: int) -> void:
	# One resolver for both doors: the service lookup alone returned null in a
	# single-player body context, so "Unequip" did nothing and said nothing.
	var inv: InventoryComponent = _resolve_inventory()
	if inv == null:
		show_notification("Could not load inventory", false)
		return

	if inv.unequip_item(slot_id):
		show_notification("Item unequipped and added to inventory")
		_refresh_equipment_display()
		refresh_stats()
	else:
		show_notification("Failed to unequip - inventory may be full", false)

func _show_item_details(item: Item) -> void:
	# Item is a typed Resource (ItemSchema); use its exported fields
	# directly instead of Dictionary-style get(key, default) calls
	# (removed in 4.7.2).
	var stats_text := ""
	if item.description != "":
		stats_text = "\n%s" % item.description

	InteractionModal.show_content(self,
		item.display_name if item.display_name != "" else "Item Details",
		"Type: %s\nRarity: %s%s" % [
			Item.ItemCategory.keys()[item.item_category] if item.item_category != Item.ItemCategory.MISC else "Misc",
			Item.Rarity.keys()[item.rarity] if item.rarity != Item.Rarity.COMMON else "Common",
			stats_text
		], Callable(), "Close", false)

## ============================================================================
## STATS TAB
## ============================================================================

func _setup_stats_tab() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.STATS)
	if not container:
		return

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(vbox)

	# Character info header
	var char_header := HBoxContainer.new()
	char_header.custom_minimum_size.y = 50
	vbox.add_child(char_header)

	var char_name := Label.new()
	char_name.name = "CharName"
	char_name.text = "Level 1 Character"
	char_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	char_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	char_name.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	char_header.add_child(char_name)

	# Stats grid (3 columns x 2 rows): six cards fill the sheet's width instead
	# of leaving the right half of the board empty.
	var stats_grid := GridContainer.new()
	stats_grid.name = "GridContainer"
	stats_grid.columns = 3
	stats_grid.custom_minimum_size.y = 132
	stats_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_grid.add_theme_constant_override("h_separation", UIStyles.space("sm"))
	stats_grid.add_theme_constant_override("v_separation", UIStyles.space("sm"))
	vbox.add_child(stats_grid)

	var stats := [
		{"name": "Strength", "key": "str"},
		{"name": "Intelligence", "key": "int"},
		{"name": "Wisdom", "key": "wis"},
		{"name": "Agility", "key": "agi"},
		{"name": "Vitality", "key": "vit"},
		{"name": "Endurance", "key": "end"}
	]

	for stat in stats:
		var stat_card := _create_stat_card(stat)
		stat_card.name = "Stat_" + stat.key
		stats_grid.add_child(stat_card)

	# Derived stats
	vbox.add_child(HSeparator.new())
	var derived_label := Label.new()
	derived_label.text = "Derived Stats"
	derived_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	derived_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	vbox.add_child(derived_label)

	var derived := [
		{"name": "Max Health", "key": "max_health", "value": "--"},
		{"name": "Max Mana", "key": "max_mana", "value": "--"},
		{"name": "Physical Attack", "key": "p_attack", "value": "--"},
		{"name": "Magic Attack", "key": "m_attack", "value": "--"},
		{"name": "Physical Defense", "key": "p_defense", "value": "--"},
		{"name": "Magic Defense", "key": "m_defense", "value": "--"}
	]

	for stat in derived:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 30
		# The refresh pass finds these rows by name (Derived_<key> + a
		# child Label named "Value") -- without the names the loop never
		# matched and every derived stat stayed at "--" forever.
		row.name = "Derived_" + stat.key

		var stat_name := Label.new()
		stat_name.text = stat.name
		stat_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		stat_name.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		row.add_child(stat_name)

		var val := Label.new()
		val.name = "Value"
		val.text = stat.value
		val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(val)

		vbox.add_child(row)

func _create_stat_card(stat: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(150, 60)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var style := UIStyles.create_panel_style(UIStyles.COLORS.background_dark,
		UIStyles.COLORS.border,
		1,
		"sm",
		"sm")
	card.add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	# The refresh pass reads stat_card.get_node("HBox/VBox/Value") --
	# both containers must carry their names or the lookup misses and
	# the cards freeze at their birth text forever.
	hbox.name = "HBox"
	card.add_child(hbox)

	var info := VBoxContainer.new()
	# The refresh pass reads stat_card.get_node("VBox/Value") -- the
	# inner VBox was never NAMED "VBox", so every stat value lookup
	# missed and the six cards froze at their birth text forever.
	info.name = "VBox"
	hbox.add_child(info)

	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat.name
	name_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info.add_child(name_lbl)

	# The value reads at `small`: the full "50 (+5 pts, +3 gear)" breakdown fits
	# the 3-card column at that rung, where the body rung clipped its tail.
	var val_lbl := Label.new()
	val_lbl.text = "10"
	val_lbl.name = "Value"
	val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	val_lbl.add_theme_color_override("font_color", UIStyles.COLORS.success)
	info.add_child(val_lbl)

	return card

## ============================================================================
## SKILLS TAB
## ============================================================================

func _setup_skills_tab() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.SKILLS)
	if not container:
		return

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.add_child(vbox)

	# Skill points lead the tab: it is the number a player opens this page to
	# read, and it used to sit under four placeholder grids (below the fold on
	# a short glass). The refresh still finds it by name.
	var points_label := Label.new()
	points_label.text = "Available Skill Points: 0"
	points_label.name = "SkillPoints"
	points_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	points_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	vbox.add_child(points_label)
	vbox.add_child(HSeparator.new())

	# Skill categories
	var categories := ["Combat", "Magic", "Utility", "Crafting"]

	for cat in categories:
		var cat_label := Label.new()
		cat_label.text = cat
		cat_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
		cat_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		vbox.add_child(cat_label)

		var skill_grid := GridContainer.new()
		skill_grid.columns = 4
		skill_grid.custom_minimum_size.y = 64
		skill_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skill_grid.add_theme_constant_override("h_separation", UIStyles.space("sm"))
		skill_grid.add_theme_constant_override("v_separation", UIStyles.space("sm"))
		vbox.add_child(skill_grid)

		# Add placeholder skill slots
		for i in range(4):
			var skill_slot := _create_skill_slot(i, cat)
			skill_grid.add_child(skill_slot)

func _create_skill_slot(index: int, category: String) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(50, 64)
	# Four cells share the sheet width instead of hugging the left edge.
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 0, "sm", "xs"))

	# The sheet says its ONE empty word here too, not a bare "+" glyph that a
	# reader cannot interpret. The cell is announced with its category and index.
	var label := Label.new()
	label.name = "SlotState"
	label.text = EMPTY_TEXT
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	slot.add_child(label)
	UIStyles.apply_accessibility(slot, "%s skill slot %d" % [category, index + 1],
		"No skill assigned. Spend skill points at the Skill Academy.", Control.FOCUS_NONE)

	return slot

## ============================================================================
## PUBLIC METHODS
## ============================================================================

func _bind_bag_signals() -> void:
	var inv = _resolve_inventory()
	if inv != null and inv == _bound_bag:
		return
	if _bound_bag != null and is_instance_valid(_bound_bag) and _bound_bag.has_signal("item_equipped"):
		if _bound_bag.item_equipped.is_connected(_on_bag_equipment_changed):
			_bound_bag.item_equipped.disconnect(_on_bag_equipment_changed)
	_bound_bag = inv
	if inv != null and inv.has_signal("item_equipped"):
		if not inv.item_equipped.is_connected(_on_bag_equipment_changed):
			inv.item_equipped.connect(_on_bag_equipment_changed)
	for sig_name in ["item_added", "item_removed", "gold_changed", "weight_changed"]:
		if inv != null and inv.has_signal(sig_name):
			if not inv.is_connected(sig_name, _on_bag_inventory_changed):
				inv.connect(sig_name, _on_bag_inventory_changed)


## The bag's ONE equipment signal covers equip, unequip, a forced strip and a
## load, so the open panel follows every door -- not only its own buttons.
func _on_bag_equipment_changed(_item = null, _slot_name: String = "", _equipped: bool = true) -> void:
	_refresh_equipment_display()


func _on_bag_inventory_changed(_a = null, _b = null, _c = null) -> void:
	if visible:
		refresh_inventory()
		refresh_stats()


func _exit_tree() -> void:
	if _bound_bag != null and is_instance_valid(_bound_bag) and _bound_bag.has_signal("item_equipped"):
		if _bound_bag.item_equipped.is_connected(_on_bag_equipment_changed):
			_bound_bag.item_equipped.disconnect(_on_bag_equipment_changed)
	_bound_bag = null


func refresh_inventory() -> void:
	# No _char_data gate: the grid and equipment rows read the LIVE bag,
	# which exists before any character data is pushed (the globe
	# single-player world never sets selected_character_data, so the old
	# gate made the tab refuse to hydrate exactly where it was blank).
	# Stats/skills keep their gate -- they genuinely need _char_data.
	_refresh_inventory_grid()
	_refresh_equipment_display()
	_bind_bag_signals()

## Fill the Inventory tab grid from the player's InventoryComponent
## (play-test round 6, item 5: all tabs rendered empty -- refresh_inventory
## only ever called a `pass` stub). Falls back to the character's starter
## kit definition when no live inventory exists yet (menu-adjacent
## contexts, single-player pre-spawn), so the tab always shows content.
func _refresh_inventory_grid() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.INVENTORY)
	if not container:
		return
	# find_child(pattern, recursive, owned=false): the tab content is
	# built at runtime (no editor ownership), and get_node has no glob
	# paths -- find_child is the portable way to reach named nodes
	# regardless of the anonymous container nesting.
	var grid: GridContainer = container.find_child("InventoryGrid", true, false) as GridContainer
	if grid == null:
		return

	# Untyped on purpose: _resolve_inventory() returns a Variant that
	# may be null; := inference is a parse error on it (4.7.2).
	var inv = _resolve_inventory()
	# Zip by INDEX against the raw slot array (InventoryComponent slots
	# are index-addressed; get_all_items() skips nulls and would
	# misalign the grid).
	var items: Array = []
	if inv != null:
		var raw = inv.get("_inventory")
		if raw is Array:
			items = raw
	var gold := 0
	var weight := 0.0
	var max_weight := 100.0
	if inv != null:
		gold = inv.get_gold()
		weight = inv.get_current_weight()
		max_weight = inv.get_max_weight()

	# One cell box for the whole grid, measured from the names the bag holds.
	var names: Array = []
	for it in items:
		if it != null:
			names.append(str(it.display_name))
	var box: Vector2 = slot_box_for(names)
	var sep: float = float(grid.get_theme_constant("h_separation"))
	var grid_w: float = grid.size.x
	if grid_w <= 0.0:
		grid_w = GRID_MEASURE_WIDTH
	grid.columns = columns_for(grid_w, box.x, sep)

	# One cell per bag slot the bag can hold, never fewer than the authored 20.
	# Twenty was a fixed ceiling: a 24/30-slot bag silently hid every item past
	# the twentieth on this sheet while the standalone bag showed them all.
	_ensure_inventory_slots(grid, maxi(20, items.size()))

	var shown := 0
	for slot in grid.get_children():
		var idx := int(String(slot.name).trim_prefix("Slot_"))
		var item: Item = items[idx] if idx < items.size() else null
		if slot.custom_minimum_size != box:
			slot.custom_minimum_size = box
		var lbl: Label = slot.get_node_or_null("ItemLabel")
		if lbl == null:
			lbl = Label.new()
			lbl.name = "ItemLabel"
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
			apply_slot_name_law(lbl)
			slot.add_child(lbl)
		if item != null:
			lbl.text = item.display_name
			lbl.visible = true
			# A name longer than two lines is trimmed, so the FULL name rides the
			# slot too: the hover/long-press panel and the announced name.
			slot.tooltip_text = item.display_name
			UIStyles.apply_accessibility(slot, "Slot %d: %s" % [idx + 1, item.display_name],
				"bag slot holding %s" % item.display_name)
			TooltipManager.attach(slot,
				func() -> Dictionary: return item.tooltip_data(), "item")
			shown += 1
		else:
			lbl.text = ""
			lbl.visible = false
			slot.tooltip_text = ""
			slot.remove_meta(TooltipManager.META_PROVIDER)
			slot.accessibility_name = "Slot %d: %s" % [idx + 1, EMPTY_TEXT]

	var gold_lbl: Label = container.find_child("GoldLabel", true, false) as Label
	if gold_lbl:
		gold_lbl.text = "Gold: %d" % gold
	var weight_lbl: Label = container.find_child("WeightLabel", true, false) as Label
	if weight_lbl:
		weight_lbl.text = "Weight: %d/%d" % [int(weight), int(max_weight)]
	# A live bag can be empty too. The hint follows "no items on screen", not
	# "no inventory object", so a fresh hero sees why the grid has no names.
	if shown == 0:
		var hint: Label = container.find_child("EmptyHint", true, false) as Label
		if hint == null:
			hint = Label.new()
			hint.name = "EmptyHint"
			hint.text = "Inventory is empty. Items you pick up appear here."
			hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hint.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
			hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
			UIStyles.set_live_region(hint, UIStyles.LIVE_POLITE)
			var vbox := grid.get_parent() as VBoxContainer
			if vbox != null:
				vbox.add_child(hint)
				# Keep the hint under the grid, where the empty cells are, not
				# after the Sort/Organize actions at the bottom of the sheet.
				vbox.move_child(hint, grid.get_index() + 1)
	else:
		# The hint is sticky: an open that ran before the bag registered
		# leaves it behind even after a live bag hydrates (round 11). A
		# hint plus visible items is a lie -- retire it.
		var stale_hint: Label = container.find_child("EmptyHint", true, false) as Label
		if stale_hint != null:
			stale_hint.get_parent().remove_child(stale_hint)
			stale_hint.queue_free()

## Grow the bag grid to hold `count` cells; every new cell is the same measured
## slot the first twenty are.
func _ensure_inventory_slots(grid: GridContainer, count: int) -> void:
	while grid.get_child_count() < count:
		var next_slot := _create_inventory_slot(grid.get_child_count())
		grid.add_child(next_slot)

## Resolve the player's live inventory component. Tries the typed
## _inv_service() path first, then a defensive InventoryComponent
## lookup on the player node (the single-player scene wires the
## component directly on the player).
func _resolve_inventory():
	var player_id := ""
	if _pm() and _pm().has_method("get_local_player_id"):
		player_id = str(_pm().get_local_player_id())
	if player_id.is_empty() and _gmanager() and "selected_character_data" in _gmanager():
		var cd = _gmanager().selected_character_data
		if cd != null and "character_id" in cd:
			player_id = str(cd.character_id)
	if _inv_service() and not player_id.is_empty():
		var inv = _inv_service().get_inventory(player_id)
		if inv != null:
			return inv
	var player := _get_local_player()
	if player != null:
		# The planar controller and the globe body both name their bag
		# inventory_component (a registered InventoryComponent child).
		if "inventory_component" in player:
			var comp = player.get("inventory_component")
			if comp is InventoryComponent:
				return comp
		# Defensive: a bag child node works too.
		var bag = player.get_node_or_null("InventoryComponent")
		if bag is InventoryComponent:
			return bag
	return null

func refresh_stats() -> void:
	if _char_data == null:
		return
	_refresh_stats_display()

func refresh_skills() -> void:
	if _char_data == null:
		return
	_refresh_skills_display()

func _refresh_stats_display() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.STATS)
	if not container:
		return

	# Find the main VBoxContainer
	var vbox: VBoxContainer = null
	for child in container.get_children():
		if child is VBoxContainer:
			vbox = child
			break
	if not vbox:
		return

	# THE LIVE-TRUTH LAW (issue #21): these cards render the character
	# AS THEY ARE, not as they were born. The book totals ride the LIVE
	# level (a restored progress level can outpace the creation-time
	# CharacterData resource) and the gear delta the live bag currently
	# applies (the SAME book InventoryComponent pushes onto the player
	# with _apply_equipment_stats -- reading it directly, so the panel
	# invents no parallel write and never diverges from the player).
	var live_level: int = _char_data.level
	var player := _get_local_player()
	if player != null and "level" in player:
		live_level = int(player.level)
	var gear: Dictionary = {}
	var inv = _resolve_inventory()
	if inv != null and inv.has_method("get_equipment_stats"):
		gear = inv.get_equipment_stats()

	# Level-aware totals per stat (The blessing's +5 effective level
	# rides inside get_stat_total; no parallel formula here).
	var stat_keys := ["strength", "intelligence", "wisdom", "agility", "vitality", "endurance"]
	var totals: Dictionary = {}
	for _sk in stat_keys:
		var _k: String = _sk
		totals[_k] = _char_data.get_stat_total(_k, live_level)

	# Update character name/level header
	var char_header: HBoxContainer = null
	for child in vbox.get_children():
		if child is HBoxContainer and child.has_node("CharName"):
			char_header = child
			break
	if char_header:
		var name_lbl: Label = char_header.get_node("CharName")
		var species_name := _char_data.species_id.capitalize()
		# class_id is species-prefixed ("human_marksman"), so capitalizing
		# it printed the species twice ("Human Human Marksman"). Prefer
		# the class .tres display_name ("Marksman"); only fall back to the
		# raw id when the class data cannot load.
		var char_class_name := _char_data.class_id.capitalize()
		var cls_data: CharacterClass = _char_data.class_data
		if cls_data == null:
			cls_data = CharacterData.load_class(_char_data.class_id)
		if cls_data and cls_data.display_name != "":
			char_class_name = cls_data.display_name
		name_lbl.text = "%s %s - Level %d" % [species_name, char_class_name, live_level]

	# Update stat cards (str, int, wis, agi, vit, end)
	var display_keys := ["str", "int", "wis", "agi", "vit", "end"]

	for i in range(stat_keys.size()):
		# Untyped Array elements: explicit annotations required (4.7.2).
		var stat_key: String = stat_keys[i]
		var disp_key: String = display_keys[i]
		var stat_card: PanelContainer = vbox.get_node_or_null("GridContainer/Stat_" + disp_key)
		if stat_card:
			var val_lbl: Label = stat_card.get_node_or_null("HBox/VBox/Value")
			if val_lbl:
				var total: int = int(totals.get(stat_key, 10))
				var allocated: int = _char_data.get_allocated_points(stat_key)
				var gear_bonus: int = int(gear.get(stat_key, 0))
				total += gear_bonus
				var display := str(total)
				if gear_bonus > 0 and allocated > 0:
					display = "%d (+%d pts, +%d gear)" % [total, allocated, gear_bonus]
				elif gear_bonus > 0:
					display = "%d (+%d gear)" % [total, gear_bonus]
				elif allocated > 0:
					display = "%d (+%d)" % [total, allocated]
				val_lbl.text = display

	# Update derived stats using CharacterData's centralized calculation
	# with the SAME live totals (gear-adjusted) so the formulas stay the
	# one source of truth, no forked math. The merged book carries ALL
	# keys -- get_derived_stats pads missing keys at 10, so dropping an
	# untouched stat would silently rewrite it to the floor.
	var merged: Dictionary = {}
	for stat_key in stat_keys:
		var gear_bonus2: int = int(gear.get(stat_key, 0))
		merged[stat_key] = int(totals.get(stat_key, 10)) + gear_bonus2
	var derived_keys := _char_data.get_derived_stats(merged)
	# The pools the body really fights with are the LIVE body's, not a
	# creation-time estimate: the HUD (SelfFrame) reads the same fields, so
	# the sheet and the HUD cannot disagree (Max Health 200 vs 100/100).
	# A probe body without these fields keeps the estimate above.
	if player != null:
		var comp = player.get("health_component") if "health_component" in player else null
		if comp != null and is_instance_valid(comp) and "max_health" in comp:
			derived_keys["max_health"] = int(comp.get("max_health"))
		elif "max_health" in player:
			derived_keys["max_health"] = int(player.get("max_health"))
		if "max_mana" in player:
			derived_keys["max_mana"] = int(player.get("max_mana"))

	for child in vbox.get_children():
		if child is HBoxContainer and child.name.begins_with("Derived_"):
			var key := child.name.replace("Derived_", "")
			if derived_keys.has(key):
				var val_lbl: Label = child.get_node_or_null("Value")
				if val_lbl:
					val_lbl.text = str(derived_keys[key])

func _refresh_skills_display() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.SKILLS)
	if not container:
		return

	var vbox: VBoxContainer = null
	for child in container.get_children():
		if child is VBoxContainer:
			vbox = child
			break
	if not vbox:
		return

	# Update skill points label
	var points_lbl: Label = vbox.get_node_or_null("SkillPoints")
	if points_lbl:
		var earned := _char_data.get_earned_skill_points()
		var available := maxi(_char_data.get_available_skill_points(), 0)
		var spent := maxi(earned - available, 0)
		# available is already earned minus spent, so derive spent from the
		# same pair. The old line subtracted spent a second time and used an
		# ambiguous slash ("32 / 0 spent").
		points_lbl.text = "Skill Points: %d available, %d spent" % [available, spent]

	# Update skill slots based on skill_upgrades
	# This would require mapping skill IDs to the skill slots
	# For now, the UI just shows the points count

func _refresh_equipment_display() -> void:
	# Paint every equip slot button from the live inventory (round-6
	# item 5: this was a `pass` stub, so Equipment showed only rows of
	# [Empty] forever). Defensive: no inventory -> slots stay [Empty].
	var container: ScrollContainer = _tab_contents.get(Tab.EQUIP)
	if not container:
		return
	var inv = _resolve_inventory()
	var equipped: Dictionary = {}
	if inv != null:
		equipped = inv.get_all_equipment()
	_paint_equip_rows(equipped)
	_refresh_equip_stats(inv)


## Paint the rows from a slot -> Item map. Split out of the refresh so the
## panel's own words can be read without a live service (the gate paints a real
## tablet this way), and so ONE loop writes both the button text and the
## announced name -- a row whose text said "Wayfarer's Tablet" while its
## accessibility name still said "Empty" is exactly the drift this avoids.
func _paint_equip_rows(equipped: Dictionary) -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.EQUIP)
	if not container:
		return
	for slot_data in EQUIP_SLOTS:
		var row := _find_equip_row(container, slot_data.id)
		if row == null:
			continue
		var btn: Button = row.get_node_or_null("SlotButton")
		if btn == null:
			continue
		var item: Item = equipped.get(slot_data.id)
		var filled: bool = item != null and str(item.display_name) != ""
		btn.text = str(item.display_name) if filled else EMPTY_TEXT
		btn.accessibility_name = "%s: %s" % [str(slot_data.name),
			(str(item.display_name) if filled else "Empty")]

## The equip rows were never named, but they were appended in
## EQUIP_SLOTS order -- match by position and cache (tab layout is
## static after setup).
var _equip_row_cache: Dictionary = {}
## The Equipment tab's stats column: the list box and one entry per stat key
## ({"row": HBoxContainer, "value": Label}).
var _equip_stat_list: VBoxContainer = null
var _equip_stat_rows: Dictionary = {}

func _find_equip_row(container: ScrollContainer, slot_id: int) -> HBoxContainer:
	if _equip_row_cache.has(slot_id) and is_instance_valid(_equip_row_cache[slot_id]):
		return _equip_row_cache[slot_id]
	var area := container.find_child("EquipArea", true, false)
	if area == null:
		return null
	var idx := -1
	for i in range(EQUIP_SLOTS.size()):
		if EQUIP_SLOTS[i].id == slot_id:
			idx = i
			break
	if idx < 0 or area.get_child_count() <= idx:
		return null
	var row: HBoxContainer = area.get_child(idx) as HBoxContainer
	if row != null:
		_equip_row_cache[slot_id] = row
	return row

func set_character_data(data: CharacterData) -> void:
	_char_data = data
	refresh_inventory()
	refresh_stats()
	refresh_skills()

## ============================================================================
## TITLES TAB
## ============================================================================

func _setup_titles_tab() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.TITLES)
	if not container:
		return

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	container.add_child(vbox)

	# Preview section
	var preview_box := VBoxContainer.new()
	preview_box.name = "TitlePreview"
	vbox.add_child(preview_box)

	var preview_title := Label.new()
	preview_title.text = "Name Preview"
	preview_title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	preview_box.add_child(preview_title)

	var preview_label := Label.new()
	preview_label.name = "PreviewLabel"
	preview_label.text = UIStyles.PREVIEW_BASE_NAME
	preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# A long prefix+suffix name wraps inside the page instead of running off
	# the board's right edge (the page scrolls vertically only, so an over-wide
	# label was simply clipped).
	preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	preview_box.add_child(preview_label)

	# Equipped section
	var equipped_box := HBoxContainer.new()
	equipped_box.name = "EquippedSection"
	vbox.add_child(equipped_box)

	# Prefix slot
	var prefix_box := VBoxContainer.new()
	prefix_box.name = "PrefixBox"
	var prefix_lbl := Label.new()
	prefix_lbl.text = "Prefix:"
	prefix_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	prefix_box.add_child(prefix_lbl)
	var prefix_val := Label.new()
	prefix_val.name = "PrefixValue"
	prefix_val.text = EMPTY_TEXT
	prefix_box.add_child(prefix_val)
	var prefix_btn := Button.new()
	prefix_btn.name = "PrefixChangeButton"
	prefix_btn.text = "Change"
	prefix_btn.theme_type_variation = "GhostButton"
	prefix_btn.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	prefix_btn.tooltip_text = "Choose the title shown before your name"
	prefix_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(prefix_btn, "Change prefix title",
		"Choose the title shown before your name.", Control.FOCUS_ALL)
	prefix_btn.pressed.connect(_on_change_prefix_title)
	prefix_box.add_child(prefix_btn)
	_floor_buttons.append(prefix_btn)
	equipped_box.add_child(prefix_box)

	# Spacer
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipped_box.add_child(spacer)

	# Suffix slot
	var suffix_box := VBoxContainer.new()
	suffix_box.name = "SuffixBox"
	var suffix_lbl := Label.new()
	suffix_lbl.text = "Suffix:"
	suffix_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	suffix_box.add_child(suffix_lbl)
	var suffix_val := Label.new()
	suffix_val.name = "SuffixValue"
	suffix_val.text = EMPTY_TEXT
	suffix_box.add_child(suffix_val)
	var suffix_btn := Button.new()
	suffix_btn.name = "SuffixChangeButton"
	suffix_btn.text = "Change"
	suffix_btn.theme_type_variation = "GhostButton"
	suffix_btn.custom_minimum_size.y = maxf(40.0, UIStyles.tap_floor())
	suffix_btn.tooltip_text = "Choose the title shown after your name"
	suffix_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(suffix_btn, "Change suffix title",
		"Choose the title shown after your name.", Control.FOCUS_ALL)
	suffix_btn.pressed.connect(_on_change_suffix_title)
	suffix_box.add_child(suffix_btn)
	_floor_buttons.append(suffix_btn)
	equipped_box.add_child(suffix_box)

	# Color section. Round 115: a free `ColorPickerButton` was a lie in three
	# ways -- it repainted only this tab, the value was gone on reopen, and no
	# colour ever reached the world (the service had no field and no reader).
	# The row is the ONE swatch builder, the same one the Titles pane offers,
	# and a pick is saved to `TitleService` and shown on the nameplate.
	var color_box := VBoxContainer.new()
	color_box.name = "ColorSection"
	vbox.add_child(color_box)

	var color_lbl := Label.new()
	color_lbl.text = "Title Color:"
	color_box.add_child(color_lbl)

	color_box.add_child(UIStyles.create_swatch_row(_title_color_key_now(), _on_title_color_picked))

	# Unlock titles section
	var unlocked_lbl := Label.new()
	unlocked_lbl.text = "Unlocked Titles"
	unlocked_lbl.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	vbox.add_child(unlocked_lbl)

	# The tab body is already a ScrollContainer. A second drag-scroll around
	# the list nested two scrollers and stole the wheel from the page; let the
	# list own its own scrollbar beside the page.
	var titles_list := ItemList.new()
	titles_list.name = "TitlesList"
	titles_list.custom_minimum_size.y = 160
	titles_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(titles_list, "Unlocked titles",
		"Pick a title to equip it in the prefix or suffix slot.", Control.FOCUS_ALL)
	titles_list.item_selected.connect(_on_title_item_selected)
	vbox.add_child(titles_list)

	# A new hero owns no titles: say so instead of drawing an empty dark list
	# (the same words the standalone Titles pane uses).
	var titles_empty := Label.new()
	titles_empty.name = "TitlesEmpty"
	titles_empty.text = "No titles unlocked yet. Earn titles through deeds and achievements."
	titles_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	titles_empty.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	titles_empty.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	titles_empty.visible = false
	vbox.add_child(titles_empty)

func _on_change_prefix_title() -> void:
	_show_title_selection_popup("prefix")

func _on_change_suffix_title() -> void:
	_show_title_selection_popup("suffix")

## The saved key, read the one way every reader reads it.
func _title_color_key_now() -> String:
	var title_service := _title_service()
	if title_service == null:
		return ""
	var player_id: String = title_service.get_local_player_id()
	if player_id.is_empty():
		return ""
	return String(title_service.get_title_color_key(player_id))


## Store the pick, then re-read: the preview and both equipped labels are
## redrawn from the service, so the sheet shows what a reopen would show.
func _on_title_color_picked(key: String) -> void:
	var title_service := _title_service()
	if title_service == null:
		return
	var player_id: String = title_service.get_local_player_id()
	if player_id.is_empty():
		return
	if title_service.set_title_color_key(player_id, key):
		show_notification("Title colour saved")
	else:
		show_notification("Could not save the title colour", false)
	refresh_titles()

func _show_title_selection_popup(slot: String) -> void:
	var title_service := _title_service()
	if title_service == null:
		return
	var player_id: String = title_service.get_local_player_id()
	var titles: Array = title_service.get_unlocked_titles(player_id)

	if titles.is_empty():
		show_notification("No titles unlocked yet")
		return

	# One row per unlocked title: the row equips it. "Unequip" stays a separate
	# action so the dialog still has a way to clear the slot.
	InteractionModal.show_content(self, "Select %s Title" % slot.capitalize(), "",
		func(content: VBoxContainer, modal: Control) -> void:
			var any := false
			for title in titles:
				var label := ""
				if slot == "prefix" and title.has_prefix():
					label = "[%s] %s" % [title.prefix_form, title.display_name]
				elif slot == "suffix" and title.has_suffix():
					label = "%s [%s]" % [title.display_name, title.suffix_form]
				else:
					continue
				any = true
				var row := _modal_action(label)
				row.pressed.connect(func() -> void:
					modal.close_modal()
					title_service.equip(player_id, title.id, slot)
					refresh_titles()
					show_notification("Title equipped!")
				)
				content.add_child(row)
			if not any:
				var no_title_lbl := Label.new()
				no_title_lbl.text = "No titles available for %s slot" % slot
				content.add_child(no_title_lbl)
			var unequip_btn := _modal_action("Unequip")
			unequip_btn.pressed.connect(func() -> void:
				modal.close_modal()
				title_service.unequip(player_id, slot)
				refresh_titles()
				show_notification("Title unequipped")
			)
			content.add_child(unequip_btn),
		"", false)

## A click on a row of the Unlocked Titles list equips THAT title. It used to
## open the prefix picker for every row, so clicking a suffix-only title offered
## "No titles available for prefix slot". A title that fits both slots asks
## which one to use; a single-slot title equips straight away.
func _on_title_item_selected(index: int) -> void:
	var title_service := _title_service()
	if title_service == null:
		return
	var player_id: String = title_service.get_local_player_id()
	if player_id.is_empty():
		return
	var titles: Array = title_service.get_unlocked_titles(player_id)
	if index < 0 or index >= titles.size():
		return
	var title = titles[index]
	var can_prefix: bool = title.has_prefix()
	var can_suffix: bool = title.has_suffix()
	if not can_prefix and not can_suffix:
		show_notification("This title cannot be equipped", false)
		return
	if can_prefix and can_suffix:
		_show_title_equip_dialog(title, player_id, title_service)
		return
	_equip_title_from_sheet(title, player_id, title_service, "prefix" if can_prefix else "suffix")

func _equip_title_from_sheet(title, player_id: String, title_service: Node, slot: String) -> void:
	if title_service.equip(player_id, title.id, slot):
		refresh_titles()
		show_notification("Title equipped!")
	else:
		show_notification("Failed to equip title", false)

func _show_title_equip_dialog(title, player_id: String, title_service: Node) -> void:
	InteractionModal.show_content(self, str(title.display_name), str(title.description),
		func(content: VBoxContainer, modal: Control) -> void:
			if title.has_prefix():
				var prefix_btn := _modal_action("Equip as Prefix", "PrimaryButton",
					"Equip %s as your prefix title" % title.display_name,
					"Your name shows as [%s] %s." % [title.prefix_form, UIStyles.PREVIEW_BASE_NAME])
				prefix_btn.pressed.connect(func() -> void:
					modal.close_modal()
					_equip_title_from_sheet(title, player_id, title_service, "prefix")
				)
				content.add_child(prefix_btn)
			if title.has_suffix():
				var suffix_btn := _modal_action("Equip as Suffix", "GoldButton",
					"Equip %s as your suffix title" % title.display_name,
					"Your name shows as %s, %s." % [title.suffix_form, UIStyles.PREVIEW_BASE_NAME])
				suffix_btn.pressed.connect(func() -> void:
					modal.close_modal()
					_equip_title_from_sheet(title, player_id, title_service, "suffix")
				)
				content.add_child(suffix_btn),
		"", false)

func refresh_titles() -> void:
	var container: ScrollContainer = _tab_contents.get(Tab.TITLES)
	if not container:
		return

	var title_service := _title_service()
	if title_service == null:
		return
	var player_id: String = title_service.get_local_player_id()
	if player_id.is_empty():
		return

	# THE READOUT IS A GRANDCHILD. `_setup_titles_tab` adds one VBox to the tab's
	# ScrollContainer and builds the preview, the equipped row and the list
	# INSIDE it -- so `container.get_node_or_null("TitlePreview")` answered null
	# and every refresh silently did nothing: the name, both equipped slots and
	# the saved COLOUR stayed as built. `find_child(name, true, false)` searches
	# the tab's own tree, and `false` keeps it out of any nested editable node.
	# Update preview
	var preview_box: VBoxContainer = container.find_child("TitlePreview", true, false) as VBoxContainer
	if preview_box:
		var preview_lbl: Label = preview_box.find_child("PreviewLabel", true, false) as Label
		if preview_lbl:
			var base_name := UIStyles.PREVIEW_BASE_NAME
			var full_name: String = title_service.get_display_name(player_id, base_name)
			preview_lbl.text = full_name
			# The preview shows the SAVED colour: it used to keep the palette's
			# default ink forever, so the sheet never showed the player's pick.
			preview_lbl.add_theme_color_override("font_color", UIStyles.title_color(_title_color_key_now()))

	# Update equipped labels (same grandchild path as the preview). The equipped
	# parts wear the saved title ink and an empty part reads disabled, the same
	# way the standalone Titles pane paints them.
	var shown_ink: Color = UIStyles.title_color(_title_color_key_now())
	var equipped_box: HBoxContainer = container.find_child("EquippedSection", true, false) as HBoxContainer
	if equipped_box:
		var prefix_box: VBoxContainer = equipped_box.find_child("PrefixBox", true, false) as VBoxContainer
		if prefix_box:
			var prefix_val: Label = prefix_box.find_child("PrefixValue", true, false) as Label
			if prefix_val:
				var prefix: TitleData = title_service.get_equipped_prefix(player_id)
				prefix_val.text = "[%s]" % prefix.prefix_form if prefix else EMPTY_TEXT
				prefix_val.add_theme_color_override("font_color", shown_ink if prefix else UIStyles.COLORS.text_disabled)

		var suffix_box: VBoxContainer = equipped_box.find_child("SuffixBox", true, false) as VBoxContainer
		if suffix_box:
			var suffix_val: Label = suffix_box.find_child("SuffixValue", true, false) as Label
			if suffix_val:
				var suffix: TitleData = title_service.get_equipped_suffix(player_id)
				suffix_val.text = suffix.suffix_form if suffix else EMPTY_TEXT
				suffix_val.add_theme_color_override("font_color", shown_ink if suffix else UIStyles.COLORS.text_disabled)

	# Update titles list
	var titles_list: ItemList = container.find_child("TitlesList", true, false) as ItemList
	if titles_list:
		titles_list.clear()
		var titles: Array = title_service.get_unlocked_titles(player_id)
		for title in titles:
			var display: String = str(title.display_name)
			if title.has_prefix():
				display += " (Prefix)"
			if title.has_suffix():
				display += " (Suffix)"
			titles_list.add_item(display)
		titles_list.visible = not titles.is_empty()
		var titles_empty: Label = container.find_child("TitlesEmpty", true, false) as Label
		if titles_empty != null:
			titles_empty.visible = titles.is_empty()
