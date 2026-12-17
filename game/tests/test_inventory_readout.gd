## test_inventory_readout.gd - the bag panel a player opens with I.
##
## The use/drop/drag laws have their own gates (`test_inventory_use_button`,
## `test_gear_visible_law`). This one grades what the bag READS: can a player
## tell what they carry, how many, how good it is, and that it changed?
##
## Each leg fails first on the tree that shipped the panel:
##   1 A CELL HAD NO NAME. The grid cells carried an icon and a count only --
##     no `accessibility_name`, so a screen reader (and `A11yService`) read a
##     column of unnamed controls. Every other HUD component names itself.
##   2 RARITY WAS DEAD CODE. `_get_rarity_color()` had zero callers: every slot
##     painted the same grey border whatever it held.
##   3 NOBODY SAID HOW FULL THE BAG WAS. There was no "used / total" line;
##     a player could not see that the bag was one drop from full.
##   4 AN EMPTY BAG SAID NOTHING. A brand-new character opened an empty grid
##     with no words at all.
##   5 THE OPEN BAG DID NOT FOLLOW THE BAG. Only `item_transferred` and
##     `gold_transferred` were connected, so a loot pickup (an `item_added` on
##     the component) left the open panel stale.
##   6 THE TEXT SCALE COMPOUNDED. The settings pass multiplied the CURRENT font
##     size (2x twice = 4x), ignored its own `text_scale` argument, and looked
##     for `ItemName`/`StackCount`/`Equipped` labels this panel never built.
##
## Run:
##   godot --headless --path game --script res://tests/test_inventory_readout.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const GameTier = preload("res://core/schemas/game_tier.gd")
const Item = preload("res://core/schemas/item.gd")

const PLAYER := "bag_readout_probe"
const PANEL_W := 440.0
## A name long enough to overflow a 440 px panel on one line.
const LONG_NAME := "Pearl-Hafted Concord Longsword of the Ninth Dawn, Marked for the Wardens of the Eastern Reach"

var _pass: int = 0
var _fail: int = 0
var _done: bool = false
var _ds = null
var _svc = null
var _inv = null
var _bag = null


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fail += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _finish() -> void:
	if _done:
		return
	_done = true
	if _bag != null and is_instance_valid(_bag):
		_bag.queue_free()
	if _inv != null and is_instance_valid(_inv):
		_inv.queue_free()
	if _svc != null and _svc.has_method("unregister_inventory"):
		_svc.unregister_inventory(PLAYER)
	var receipts = load("res://tests/support/test_receipts.gd")
	receipts.finish(_pass, _fail, "test_inventory_readout")


## A cell is FILLED when it was dressed for an item, i.e. it carries a spoken
## name. The icon alone is not enough: before this round the grid was never
## repainted at all after a pickup, so every cell looked empty.
func _filled_cells() -> int:
	var found := 0
	for slot in _bag._slots:
		if _spoken(slot) != "":
			found += 1
	return found


func _cell_with_text(text: String) -> int:
	var slots: Array = _bag._slots
	for i in range(slots.size()):
		var lbl: Label = slots[i].get_node_or_null("Count")
		if lbl != null and lbl.visible and lbl.text == text:
			return i
	return -1


func _spoken(slot: Control) -> String:
	if "accessibility_name" in slot:
		return str(slot.get("accessibility_name"))
	return ""


## WCAG relative luminance, so a palette claim is a number and not a taste.
func _luminance(c: Color) -> float:
	var out := 0.0
	var weights := [0.2126, 0.7152, 0.0722]
	var parts := [c.r, c.g, c.b]
	for i in range(3):
		var v: float = parts[i]
		if v <= 0.03928:
			v = v / 12.92
		else:
			v = pow((v + 0.055) / 1.055, 2.4)
		out += float(weights[i]) * v
	return out


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _border(slot: Control) -> Color:
	var style := slot.get_theme_stylebox("panel")
	if style is StyleBoxFlat:
		return (style as StyleBoxFlat).border_color
	return Color(0, 0, 0, 0)


func _texts(node: Node, out: Array) -> Array:
	if node == null:
		return out
	if node is Label:
		out.append(str((node as Label).text))
	for child in node.get_children():
		_texts(child, out)
	return out


func _run() -> void:
	var root_node := get_root()
	_ds = root_node.get_node_or_null("DataService")
	_svc = root_node.get_node_or_null("InventoryService")
	_check(_ds != null and _svc != null, "DataService and InventoryService are live")
	if _ds == null or _svc == null:
		_finish()
		return

	_inv = load("res://core/components/inventory_component.gd").new()
	_inv.name = "BagReadoutInventory"
	root_node.add_child(_inv)
	_svc.register_inventory(PLAYER, _inv)
	await _frames(2)
	var total: int = _inv.get_total_slots()

	_bag = load("res://ui/components/inventory_ui.gd").new()
	_bag.name = "BagReadoutPanel"
	root_node.add_child(_bag)
	await _frames(2)
	_bag.open(PLAYER)
	await _frames(2)

	# --- 3 + 4: an empty bag says how full it is, and that it is empty -------
	var status: Label = _bag.get("_status_label")
	var empty: Label = _bag.get("_empty_label")
	_check(status != null and status.text == "0 / %d slots" % total,
		"an empty bag reports its fill",
		"status=%s" % (str(status.text) if status != null else "<no status>"))
	_check(empty != null and empty.visible and empty.text != "",
		"an empty bag says so in words",
		"text=%s visible=%s" % [str(empty.text) if empty != null else "<none>",
			str(empty.visible) if empty != null else "n/a"])

	# --- 5: the open bag follows the component (no manual refresh) ----------
	var sword: Item = _ds.get_item("wep_iron_sword").duplicate(true)
	sword.rarity = Item.Rarity.RARE
	_inv.add_item(sword)
	_inv.add_item(_ds.get_item("potion_health_small").duplicate(true), 3)
	await _frames(2)
	_check(_filled_cells() == 2, "a loot pickup lands in the open bag's grid",
		"cells=%d" % _filled_cells())
	_check(status != null and status.text == "2 / %d slots" % total,
		"the fill line follows the pickup",
		"status=%s" % (str(status.text) if status != null else "<none>"))
	_check(empty != null and not empty.visible,
		"the empty state leaves once an item is carried")

	# --- 1: every filled cell names what it holds ---------------------------
	var sword_cell: int = _inv.find_item("wep_iron_sword")
	var potion_cell: int = _inv.find_item("potion_health_small")
	var sword_said := _spoken(_bag._slots[sword_cell])
	var potion_said := _spoken(_bag._slots[potion_cell])
	var empty_said := _spoken(_bag._slots[_bag._slots.size() - 1])
	_check(sword_said.contains(str(sword.display_name)),
		"a filled cell is named for its item", "said '%s'" % sword_said)
	_check(sword_said.contains(GameTier.name_of(sword.rarity)),
		"the cell's name carries its rarity", "said '%s'" % sword_said)
	_check(empty_said == "", "an empty cell carries no name", "said '%s'" % empty_said)

	# --- 2: the border states the rarity (the dead colour is now read) -----
	var want_border := GameTier.color_of(sword.rarity)
	_check(_border(_bag._slots[sword_cell]) == want_border,
		"the slot border is the item's rarity colour",
		"got %s want %s" % [str(_border(_bag._slots[sword_cell])), str(want_border)])
	_check(_border(_bag._slots[_bag._slots.size() - 1]) == _bag.UIStyles.COLORS.border,
		"an empty slot keeps the plain border")

	# --- counts: a stack shows its size, a single item shows nothing ------
	_check(_cell_with_text("3") == potion_cell,
		"a stack of three says 3", "cell=%d" % _cell_with_text("3"))
	_check(_cell_with_text("0") < 0, "no cell ever says 0")
	var single: Label = _bag._slots[sword_cell].get_node_or_null("Count")
	_check(single != null and not single.visible, "a single item shows no count")

	# --- 5: a removal also reaches the open bag ---------------------------
	var sword_icon: TextureRect = _bag._slots[sword_cell].get_node_or_null("Icon")
	_check(sword_icon != null and sword_icon.texture != null,
		"a filled cell draws the item's own icon")
	_inv.remove_item(sword_cell)
	await _frames(2)
	var icon: TextureRect = _bag._slots[sword_cell].get_node_or_null("Icon")
	_check(icon != null and icon.texture == null and _spoken(_bag._slots[sword_cell]) == "",
		"a removal clears its cell without a manual refresh")
	_check(status != null and status.text == "1 / %d slots" % total,
		"the fill line follows the removal")

	# --- 6: a long name wraps instead of pushing the panel wider ---------
	var long_item: Item = _ds.get_item("wep_iron_sword").duplicate(true)
	long_item.display_name = LONG_NAME
	_inv.add_item(long_item)
	await _frames(2)
	var long_cell: int = _inv.find_item("wep_iron_sword")
	_bag._select_slot(long_cell)
	await process_frame
	var info: Label = _bag.get("_info_label")
	_check(info != null and info.text == LONG_NAME,
		"selecting a long-named item shows its whole name", "info=%s" % (str(info.text) if info != null else "<none>"))
	_check(info != null and info.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the name wraps instead of running past the frame")
	_check(info != null and info.get_minimum_size().x <= PANEL_W - 32.0,
		"the name's minimum width fits the 440 px panel",
		"min_w=%.1f" % (info.get_minimum_size().x if info != null else -1.0))

	# --- 7: the text scale never compounds and honours its argument ------
	var base: int = int(_bag.get("_base_fonts").get("ItemInfo", 0))
	_check(base > 0, "the panel remembers its authored type size", "base=%d" % base)
	_bag.update_accessibility_settings(false, 2.0, false)
	var twice: int = info.get_theme_font_size("font_size")
	_bag.update_accessibility_settings(false, 2.0, false)
	var twice_again: int = info.get_theme_font_size("font_size")
	_check(twice == base * 2 and twice_again == twice,
		"a 2x text scale lands once, not squared",
		"%d -> %d -> %d (base %d)" % [base, twice, twice_again, base])
	_bag.update_accessibility_settings(false, 1.5, false)
	_check(info.get_theme_font_size("font_size") == int(round(float(base) * 1.5)),
		"a 1.5x scale honours the argument",
		"got %d want %d" % [info.get_theme_font_size("font_size"), int(round(float(base) * 1.5))])

	# --- 8: THE DOCK -------------------------------------------------------
	# Round-78 pixel receipt (`artifacts/play/round77/03_bag.png`): at 1280x720
	# the bag landed at y -949 with a 1669 px tall body, so the grid rows drew
	# ABOVE the screen and a player saw an empty plate with "7 / 24 slots" on it.
	# The legs below are the four rects that frame named, measured on the real
	# HUD parent: a Control under a CanvasLayer has no parent rect, so the old
	# anchor arithmetic resolved against zero.
	var dock_bag = load("res://ui/components/inventory_ui.gd").new()
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	vp.add_child(dock_bag)
	await _frames(3)
	dock_bag.open(PLAYER)
	await _frames(4)
	var dock_panel: Control = dock_bag.get_panel()
	var frame_rect := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var bag_rect: Rect2 = dock_panel.get_global_rect() if dock_panel else Rect2()
	_check(bag_rect.size.x > 0.0 and frame_rect.encloses(bag_rect),
		"the whole bag is on screen at 1280x720", "rect=%s" % str(bag_rect))
	_check(bag_rect.position.x >= frame_rect.size.x * 0.5,
		"the bag docks to the RIGHT half, away from the self frame",
		"x=%.1f" % bag_rect.position.x)
	var dock_grid: Control = dock_bag.get("_grid")
	var grid_rect: Rect2 = dock_grid.get_global_rect() if dock_grid else Rect2()
	_check(bag_rect.encloses(grid_rect),
		"every cell is drawn INSIDE the bag", "grid=%s bag=%s" % [str(grid_rect), str(bag_rect)])
	_check(grid_rect.size.y >= 100.0 and grid_rect.position.y > bag_rect.position.y,
		"the grid is below the header, not above the screen", "grid=%s" % str(grid_rect))
	var drop_btn: Button = null
	for child in dock_bag.get_children():
		if child is Button and (child as Button).text == "Drop":
			drop_btn = child
	if drop_btn == null:
		var found: Array = dock_bag.find_children("*", "Button", true, false)
		for b in found:
			if b is Button and (b as Button).text == "Drop":
				drop_btn = b
	_check(drop_btn != null and bag_rect.encloses(drop_btn.get_global_rect()),
		"the Use / Equip / Drop row is inside the panel, not clipped by the edge",
		"button=%s" % (str(drop_btn.get_global_rect()) if drop_btn != null else "<none>"))
	var scroll: Control = dock_bag.get("_scroll")
	_check(scroll != null and dock_grid.get_parent() == scroll,
		"the grid scrolls, so a short frame cannot push the action row off")
	var filled_in_dock := 0
	for slot in dock_bag.get("_slots"):
		if _spoken(slot) != "":
			filled_in_dock += 1
	_check(filled_in_dock >= 2,
		"a carried item is drawn in a docked cell", "filled=%d" % filled_in_dock)
	_check(absf(grid_rect.get_center().x - bag_rect.get_center().x) <= 1.5,
		"the grid is centred in the sheet, not left-aligned with a dead column",
		"grid_cx=%.1f bag_cx=%.1f" % [grid_rect.get_center().x, bag_rect.get_center().x])

	# --- 9: a cell is a RAISED surface with a visible outline ------------
	var cell_bg: Color = dock_bag.cell_fill(false)
	var panel_bg: Color = dock_bag.UIStyles.COLORS.background_dark
	var fill_contrast := _contrast(cell_bg, panel_bg)
	var edge_contrast := _contrast(dock_bag.UIStyles.COLORS.border, panel_bg)
	_check(fill_contrast >= 1.15,
		"an empty cell's surface rises off the panel", "contrast=%.2f" % fill_contrast)
	_check(edge_contrast >= 2.5,
		"a cell's outline reads at the drawn scale", "edge contrast=%.2f" % edge_contrast)
	var cell_style: StyleBoxFlat = dock_bag.get("_slots")[0].get_theme_stylebox("panel")
	_check(cell_style != null and cell_style.border_width_left >= 2,
		"the cell border is 2 px, so a 0.5 drawn scale keeps 1 px",
		"width=%d" % (cell_style.border_width_left if cell_style != null else -1))
	dock_bag.queue_free()
	vp.queue_free()

	# --- 10: THE DOCK FOLLOWS THE MENU CHIP'S ASKED WIDTH ----------------
	# A small window raises the Menu chip to the tap floor (116 canvas units
	# at ~485 px wide). When the window grows back, the MenuBar asks for the
	# 48 px chip in the same resize frame, but its HBox sorts the button a
	# frame later. Reading the laid-out rect in that frame docked the bag at
	# 8 + 116 + 12 = 136 on a 1280 glass and left it there. The dock reads the
	# ASKED width and re-docks when the chip settles.
	var hud_bar := Control.new()
	hud_bar.name = "MainMenuBar"
	hud_bar.position = Vector2(0, 8)
	hud_bar.size = Vector2(1280, 60)
	root.add_child(hud_bar)
	var chip_row := HBoxContainer.new()
	chip_row.position = Vector2(8, 0)
	hud_bar.add_child(chip_row)
	var chip := Button.new()
	chip.name = "menu_button"
	chip.text = "Menu"
	chip.custom_minimum_size = Vector2(48, 48)
	chip_row.add_child(chip)
	var staged_map := Control.new()
	staged_map.name = "Minimap"
	staged_map.position = Vector2(1080, 12)
	staged_map.size = Vector2(190, 276)
	root.add_child(staged_map)
	var chip_bag = load("res://ui/components/inventory_ui.gd").new()
	root.add_child(chip_bag)
	await _frames(3)
	chip_bag.open(PLAYER)
	await _frames(4)
	var chip_panel: Control = chip_bag.get_panel()
	var chip_asked: float = maxf(chip.custom_minimum_size.x, chip.get_minimum_size().x)
	var chip_x: float = chip.get_global_rect().position.x
	var want_desktop: float = chip_x + chip_asked + chip_bag.DOCK_MARGIN
	_check(absf(chip_panel.position.x - want_desktop) <= 0.5,
		"the bag docks right of the Menu chip at its asked width",
		"x=%.1f want=%.1f" % [chip_panel.position.x, want_desktop])
	# Small glass: the chip really is 116 units wide and the bag follows it.
	chip.custom_minimum_size = Vector2(116, 116)
	await _frames(4)
	_check(absf(chip_panel.position.x - (chip_x + 116.0 + chip_bag.DOCK_MARGIN)) <= 0.5,
		"the bag follows a grown Menu chip instead of covering it",
		"x=%.1f chip=%s" % [chip_panel.position.x, str(chip.get_global_rect())])
	# Grow back: the resize frame asks for the small chip BEFORE the HBox
	# sorts the button. The dock must read the asked width, not the stale rect.
	chip.custom_minimum_size = Vector2(48, 48)
	chip_bag._dock_panel(chip_panel)
	_check(absf(chip_panel.position.x - want_desktop) <= 0.5,
		"a same-frame re-dock after the window grows back lands at the desktop edge",
		"x=%.1f want=%.1f (stale chip rect=%s)" % [chip_panel.position.x, want_desktop, str(chip.get_global_rect())])
	await _frames(4)
	_check(absf(chip_panel.position.x - want_desktop) <= 0.5,
		"the bag stays at the desktop edge after the MenuBar's HBox sorts",
		"x=%.1f want=%.1f" % [chip_panel.position.x, want_desktop])
	_check(chip_panel.position.x >= chip.get_global_rect().end.x + chip_bag.DOCK_MARGIN - 0.5,
		"the bag never overlaps the Menu chip",
		"bag_x=%.1f chip_end=%.1f" % [chip_panel.position.x, chip.get_global_rect().end.x])
	chip_bag.queue_free()
	hud_bar.queue_free()
	staged_map.queue_free()
	await _frames(2)

	# --- negative controls ----------------------------------------------
	var ghost := Item.new()
	ghost.id = "item_that_does_not_exist"
	ghost.current_stack = 0
	_inv.add_item(ghost)
	await _frames(2)
	_check(_cell_with_text("0") < 0, "a zero-count stack still says nothing (no '0' cell)")
	var lines: Array = _texts(_bag.get_panel(), [])
	_check(not lines.is_empty(), "the panel draws text at all (a leg that can fail)")

	_finish()
