# test_equip_pane_rows.gd - the Equipment tab draws a row for every slot the
# DATA can fill, and a worn item is READABLE (name, words, rung).
#
# The defect (measured 2026-12-13 on a live door run, then read in a frame):
# `character_panel.gd`'s `EQUIP_SLOTS` held TEN rows while `Item.EquipSlot` has
# 30 values and the authored records use 0..16. Five real slots had no row at
# all (SHOULDERS, ARMS, CLOAK, BELT, BREATHER) and the TABLET -- the one item
# EVERY hero wears, granted and equipped by `StarterKitService` -- had none, so
# the sheet read `[Empty]` on all ten rows beside a hero carrying a world ward.
# The rows also painted only on a bag SIGNAL, so a panel opened after creation
# showed `[Empty]` until something else equipped.
#
# What is pinned here:
#   A  EVERY SLOT THE ENUM HAS, that data can fill, has a row -- enumerated from
#      `Item.EquipSlot` itself, never from a list in this file.
#   B  THE CAPACITY LANES ARE NAMED, NOT FORGOTTEN: every value in
#      `CAPACITY_LANES` IS an `EquipSlot`, and NO authored record claims one (so
#      the exclusion is measured, and the day a record does, this fails).
#   C  NO RECORD IS ORPHANED: every distinct `equip_slot` the data authors has a
#      row.
#   D  THE PANEL BUILDS ONE ROW PER SLOT, named for its slot, with no duplicate.
#   E  A WORN TABLET READS ITS NAME, and its announced name names the slot.
#   F  AN EMPTY SLOT STILL SAYS EMPTY, in the panel's own words.
#   G  The row's type size is a THEME RUNG (text scale, not a literal).
#   H  THE EQUIP TAB REPAINTS WHEN SHOWN, through the live service path -- the
#      leg that was red on HEAD (the tab painted only on a bag signal).
#   I  THE LAST ROW IS REACHABLE: sixteen rows are taller than the tab body, so
#      the tab scrolls, and after scrolling to the end the LAST row is inside
#      the PANEL BOX. (A round-98 frame showed the last row cut at the panel's
#      bottom edge; the measurement says the scroll was already sound and the
#      cut row was mid-scroll. The leg exists so a real clip cannot come back.)
#   J  ONE DIALOG: the HUD scene ships no `DialogUI` node -- the panel lives in
#      `MenuManager`'s registry -- and no other scene may add a second copy.
#   M  A ROW IS NEVER HALF DRAWN, and a row is a TAP TARGET (round 104). A
#      800x450 confirmation frame read the 10th row cut mid-row at the body's
#      bottom edge. The body's height is snapped to a whole number of rows, and
#      a row is raised to the tap floor, so both laws agree about the pitch.
#   N  THE WHOLE-ROW CUT IS ONE LAW (round 109). It lives on `UIStyles`, the
#      character body delegates to it, and a real InventoryUI's scroll body is
#      a whole number of cell rows -- the bag was the second body with the
#      same sliver at its scroll end.
#
# Run:
#   godot --headless --path game --script res://tests/test_equip_pane_rows.gd
#
# Two measured traps in leg I, both of which made it read EMPTY geometry: a
# root-less Control lays out at ZERO, and `UIPanel._ready` sets `visible = false`,
# so a HIDDEN panel never lays its children out at all. The probe opens the
# panel and sizes it before it measures a rect.
#
# Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const PanelScript := preload("res://ui/components/character_panel.gd")
const ItemScript := preload("res://core/schemas/item.gd")
const InvScript := preload("res://core/components/inventory_component.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

const TABLET_PATH := "res://data/accessories/acc_tablet_wayfarer.tres"
const DATA_ROOT := "res://data"
const HUD_SCENE_PATH := "res://ui/hud/hud_layer.tscn"
const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const EMPTY_TEXT := "[Empty]"

var _checks: int = 0
var _fails: int = 0


## A body a screen reader / a panel can read by id. PlayerManager answers the
## local player id from `local_player.entity_id`, and the panel's inventory
## resolver asks it first, so the gate drives the SAME door the HUD does.
class ProbeBody extends Node:
	var entity_id: String = ""


func _initialize() -> void:
	# Autoload lag law: the autoload set is live on the first idle frame.
	_run.call_deferred()


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label + ((" -- " + detail) if detail != "" else ""))


func _row_ids() -> Array:
	var out: Array = []
	for slot_data in PanelScript.EQUIP_SLOTS:
		out.append(int(slot_data.id))
	return out


func _run() -> void:
	_test_enum_coverage()
	_test_capacity_lanes_are_named()
	_test_no_record_is_orphaned()
	await _test_rows_build()
	await _test_worn_tablet_reads()
	await _test_empty_reads_empty()
	_test_font_is_a_rung()
	await _test_repaint_on_show()
	await _test_last_row_is_reachable()
	await _test_whole_rows()
	await _test_scroll_affordance()
	await _test_no_bracketed_placeholder()
	_test_one_dialog()
	_finish()


## K. THE OVERFLOW IS VISIBLE (round 104). A frame proved the player could not
##    TELL that the Equipment body had more rows: the tab's scroll bar was 8 px
##    wide (5 physical px at 800x450) and wore the stock theme's grey on a dark
##    panel, so it read as nothing at all. The scroll WORKED -- leg I proves the
##    last row is reachable -- but a scroll nobody can see is a scroll nobody
##    uses. The bar now has an authored width and palette colours.
func _test_scroll_affordance() -> void:
	var panel: Node = await _build_panel()
	panel.visible = true
	panel.size = Vector2(420, 440)
	panel._show_tab(PanelScript.Tab.EQUIP)
	await process_frame
	await process_frame
	var container: ScrollContainer = panel.get("_tab_contents").get(PanelScript.Tab.EQUIP)
	var bar: VScrollBar = container.get_v_scroll_bar() if container != null else null
	_check("the Equipment body keeps its scroll bar", bar != null)
	if bar == null:
		panel.queue_free()
		return
	_check("the scroll bar is DRAWN (visible on an overflowing body)",
		bar.visible and bar.max_value > container.size.y,
		"visible=%s max=%.0f body=%.0f" % [str(bar.visible), bar.max_value, container.size.y])
	_check("the scroll bar is wide enough to see and to hit",
		bar.custom_minimum_size.x >= float(PanelScript.SCROLLBAR_WIDTH),
		"width=%.0f authored=%d" % [bar.custom_minimum_size.x, PanelScript.SCROLLBAR_WIDTH])
	var grabber := bar.get_theme_stylebox("grabber")
	_check("the grabber is painted with a palette colour, not the stock grey",
		grabber is StyleBoxFlat and (grabber as StyleBoxFlat).bg_color == UIStyles.COLORS.border,
		"grabber=%s" % str(grabber))
	var before: int = container.scroll_vertical
	container.scroll_vertical = int(bar.max_value)
	await process_frame
	_check("the bar's VALUE moves when the body scrolls (it is a real affordance)",
		container.scroll_vertical > before,
		"scroll %d -> %d" % [before, container.scroll_vertical])
	panel.queue_free()
	await process_frame


## L. NO BRACKETED PLACEHOLDER A PLAYER CAN READ (round 104). The bottom of the
##    sheet read `[Character Preview]` in a 200x300 hole: a promise nobody kept.
##    `[Empty]` is the authored empty state and is the ONE bracketed string a
##    player may meet in this panel.
func _test_no_bracketed_placeholder() -> void:
	var panel: Node = await _build_panel()
	panel.visible = true
	panel.size = Vector2(420, 440)
	var found: Array = []
	_walk_text(panel, found)
	var bad: Array = []
	for text in found:
		var clean: String = str(text).strip_edges()
		if clean.begins_with("[") and clean != EMPTY_TEXT:
			bad.append(clean.replace("\n", " "))
	_check("no bracketed placeholder is left in the character sheet", bad.is_empty(),
		"found=%s (scanned %d texts)" % [str(bad), found.size()])
	panel.queue_free()
	await process_frame


func _walk_text(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	for child in node.get_children():
		_walk_text(child, out)


## A. Every enum value that is not NONE and not a named capacity lane has a row.
func _test_enum_coverage() -> void:
	print("-- A enum coverage")
	var ids := _row_ids()
	var lanes: Array = PanelScript.CAPACITY_LANES
	var missing: Array = []
	var covered := 0
	var lane_seen := 0
	for name in ItemScript.EquipSlot:
		var value: int = int(ItemScript.EquipSlot[name])
		if value == int(ItemScript.EquipSlot.NONE):
			continue
		if lanes.has(value):
			lane_seen += 1
			continue
		if ids.has(value):
			covered += 1
		else:
			missing.append(name)
	_check("every fillable EquipSlot has a row (%d rows, %d enum values covered, %d capacity lanes)" % [
			ids.size(), covered, lane_seen], missing.is_empty(), "missing=" + str(missing))
	_check("the row list covers more than half the enum, so the leg is not vacuous",
		covered >= 15, "covered=%d" % covered)
	_check("the row list has no duplicate slot", _unique_count(ids) == ids.size(),
		"%d rows, %d unique" % [ids.size(), _unique_count(ids)])


## B. The capacity lanes are real enum values, and nothing authors one.
func _test_capacity_lanes_are_named() -> void:
	print("-- B capacity lanes")
	var enum_values: Array = []
	for name in ItemScript.EquipSlot:
		enum_values.append(int(ItemScript.EquipSlot[name]))
	var lanes: Array = PanelScript.CAPACITY_LANES
	var bad: Array = []
	for lane in lanes:
		if not enum_values.has(int(lane)):
			bad.append(int(lane))
	_check("every CAPACITY_LANES value is a real EquipSlot (%d lanes)" % lanes.size(),
		bad.is_empty(), "not a slot=" + str(bad))
	_check("the capacity lane list is not empty, so the exclusion names something",
		lanes.size() >= 10, "%d lanes" % lanes.size())
	var used := _authored_slots()
	var claimed: Array = []
	for value in used:
		if lanes.has(int(value)):
			claimed.append(int(value))
	_check("no authored record claims a capacity lane (%d distinct authored slots: %s)" % [
			used.size(), str(used)], claimed.is_empty(), "claimed=" + str(claimed))


## C. Every distinct slot the data authors has a row.
func _test_no_record_is_orphaned() -> void:
	print("-- C no record is orphaned")
	var used := _authored_slots()
	var ids := _row_ids()
	var orphans: Array = []
	for value in used:
		if int(value) == int(ItemScript.EquipSlot.NONE):
			continue
		if not ids.has(int(value)):
			orphans.append(int(value))
	_check("the scan read real records (%d distinct equip_slot values authored)" % used.size(),
		used.size() >= 10, str(used))
	_check("every authored equip_slot has a row", orphans.is_empty(),
		"orphans=" + str(orphans))


## D. The panel builds one row per slot, named for its slot.
func _test_rows_build() -> void:
	print("-- D the rows")
	var panel = await _build_panel()
	if panel == null:
		_check("the panel builds its Equipment tab", false, "panel could not be built")
		return
	var area: Node = _equip_area(panel)
	_check("the Equipment tab builds an EquipArea", area != null)
	if area == null:
		return
	var slots: Array = PanelScript.EQUIP_SLOTS
	_check("one row per slot (%d rows for %d slots)" % [area.get_child_count(), slots.size()],
		area.get_child_count() == slots.size())
	var unnamed: Array = []
	var buttons := 0
	for i in range(mini(area.get_child_count(), slots.size())):
		var row: Node = area.get_child(i)
		var expected := "Equip_%d" % int(slots[i].id)
		if str(row.name) != expected:
			unnamed.append("%s != %s" % [str(row.name), expected])
		if row.get_node_or_null("SlotButton") != null:
			buttons += 1
	_check("every row is named for its slot", unnamed.is_empty(), str(unnamed))
	_check("every row owns one SlotButton", buttons == slots.size(),
		"%d of %d" % [buttons, slots.size()])


## E. A worn tablet reads its own name, and the slot is in the announced words.
func _test_worn_tablet_reads() -> void:
	print("-- E a worn tablet")
	var tablet: Resource = load(TABLET_PATH)
	_check("the starter tablet record loads", tablet != null, TABLET_PATH)
	if tablet == null:
		return
	var panel = await _build_panel()
	if panel == null:
		return
	var tablet_slot: int = int(ItemScript.EquipSlot.TABLET)
	panel.call("_paint_equip_rows", {tablet_slot: tablet})
	var btn: Button = _row_button(panel, tablet_slot)
	_check("the TABLET row exists", btn != null, "slot=%d" % tablet_slot)
	if btn == null:
		return
	var item_name := str(tablet.get("display_name"))
	_check("the worn tablet reads its name on its row (%s)" % item_name, btn.text == item_name,
		"text='%s' expected='%s'" % [btn.text, item_name])
	var spoken := str(btn.get("accessibility_name"))
	_check("the announced name names the SLOT and the item ('%s')" % spoken,
		spoken.contains("Tablet") and spoken.contains(item_name), spoken)
	_check("the row is not left saying %s" % EMPTY_TEXT, btn.text != EMPTY_TEXT, btn.text)
	panel.queue_free()


## F. An empty slot still says empty, in the panel's own words.
func _test_empty_reads_empty() -> void:
	print("-- F an empty slot")
	var panel = await _build_panel()
	if panel == null:
		return
	panel.call("_paint_equip_rows", {})
	var head_btn: Button = _row_button(panel, int(ItemScript.EquipSlot.HEAD))
	var tablet_btn: Button = _row_button(panel, int(ItemScript.EquipSlot.TABLET))
	var head_text := str(head_btn.text) if head_btn != null else "<no row>"
	_check("an empty row keeps the panel's own empty word (%s)" % EMPTY_TEXT,
		head_btn != null and head_text == EMPTY_TEXT, head_text)
	_check("an empty row's announced name says the slot and Empty ('%s')" % (
			str(tablet_btn.get("accessibility_name")) if tablet_btn != null else ""),
		tablet_btn != null and str(tablet_btn.get("accessibility_name")).contains("Tablet")
			and str(tablet_btn.get("accessibility_name")).contains("Empty"))
	panel.queue_free()


## G. The row's type size is a theme rung, not a literal.
func _test_font_is_a_rung() -> void:
	print("-- G the rung")
	# The rung is read without the tree: UIStyles.font_rung answers from the
	# authored record (or the documented default) with no node involved.
	var want: int = UIStyles.font_rung("body")
	_check("the row rung resolves above the caption floor", want >= 12, "%d px" % want)
	_check("the rung is on the type scale (snap_font is stable)", UIStyles.snap_font(want) == want,
		"snap(%d)=%d" % [want, UIStyles.snap_font(want)])


## H. SHOWN is painted: the live service path, through the same door the HUD uses.
func _test_repaint_on_show() -> void:
	print("-- H the tab repaints when shown")
	var invs: Node = root.get_node_or_null(NodePath("InventoryService"))
	var pm: Node = root.get_node_or_null(NodePath("PlayerManager"))
	_check("the real InventoryService and PlayerManager are present",
		invs != null and pm != null)
	if invs == null or pm == null:
		return
	var tablet: Resource = load(TABLET_PATH)
	if tablet == null:
		return
	var pid := "equip_pane_probe"
	var bag = InvScript.new()
	root.add_child(bag)
	invs.call("register_inventory", pid, bag)
	var body := ProbeBody.new()
	body.entity_id = pid
	root.add_child(body)
	var previous = pm.get("local_player")
	pm.set("local_player", body)
	var tablet_slot: int = int(ItemScript.EquipSlot.TABLET)
	var worn: bool = bool(bag.equip_direct(tablet, tablet_slot))
	_check("the probe bag wears the tablet", worn and bag.get_equipped(tablet_slot) != null)
	var panel = PanelScript.new()
	panel.name = "EquipPaneProbe"
	root.add_child(panel)
	await process_frame
	await process_frame
	var btn: Button = _row_button(panel, tablet_slot)
	var before := str(btn.text) if btn != null else ""
	panel.call("_show_tab", PanelScript.Tab.EQUIP)
	await process_frame
	var after := str(btn.text) if btn != null else ""
	var item_name := str(tablet.get("display_name"))
	_check("the row was %s before the tab was shown" % before, before == EMPTY_TEXT, before)
	_check("showing the Equipment tab paints the worn tablet (%s)" % after, after == item_name,
		"after='%s' expected='%s'" % [after, item_name])
	pm.set("local_player", previous)
	panel.queue_free()
	body.queue_free()
	await process_frame


## I. The last of sixteen rows is reachable by the tab's own scroll.
func _test_last_row_is_reachable() -> void:
	print("-- I the last row is reachable")
	var panel = await _build_panel()
	if panel == null:
		_check("the panel builds its Equipment tab for the scroll leg", false)
		return
	# TWO measured traps, both of which made this section read empty geometry:
	# a root-less Control lays out at ZERO (body 548x0, panel 0x0, rows at 0,0),
	# and `UIPanel._ready` sets `visible = false`, so a HIDDEN panel never lays
	# its children out at all. The panel has to be OPEN, which is the state the
	# player reads it in.
	panel.size = Vector2(620.0, 550.0)
	panel.position = Vector2.ZERO
	panel.visible = true
	panel.call("_show_tab", PanelScript.Tab.EQUIP)
	await process_frame
	await process_frame
	await process_frame
	var container: ScrollContainer = panel.get("_tab_contents").get(PanelScript.Tab.EQUIP)
	var area: Node = _equip_area(panel)
	_check("the Equipment tab body is a ScrollContainer", container != null)
	if container == null or area == null or area.get_child_count() < 2:
		_check("the Equipment tab has rows to scroll through", false)
		panel.queue_free()
		return
	var first: Control = area.get_child(0)
	var last: Control = area.get_child(area.get_child_count() - 1)
	var body: Rect2 = container.get_global_rect()
	var frame: Rect2 = panel.get_global_rect()
	# Where a row may be READ: the tab body AND the panel both have to hold it.
	var first_top_in: bool = body.encloses(first.get_global_rect())
	var last_top_in: bool = body.encloses(last.get_global_rect())
	var bar: VScrollBar = container.get_v_scroll_bar()
	_check("sixteen rows are taller than the tab body, so the tab SCROLLS (%d rows, body %.0f px, content %.0f px)" % [
			area.get_child_count(), body.size.y, bar.max_value],
		bar.max_value > body.size.y,
		"max=%.1f body=%.1f" % [bar.max_value, body.size.y])
	_check("at the top the FIRST row is inside the tab body", first_top_in,
		"first=%s body=%s" % [str(first.get_global_rect()), str(body)])
	_check("at the top the LAST row is NOT yet visible (the leg can fail)", not last_top_in,
		"last=%s body=%s" % [str(last.get_global_rect()), str(body)])
	container.scroll_vertical = int(ceil(bar.max_value))
	await process_frame
	await process_frame
	var last_end: Rect2 = last.get_global_rect()
	_check("after scrolling to the end the LAST row (%s) is inside the tab body" % str(last.name),
		container.get_global_rect().encloses(last_end), "last=%s body=%s" % [str(last_end),
			str(container.get_global_rect())])
	# The rect a player sees is the PANEL BOX (the centered PanelContainer), not
	# the modal Control that holds it: the Control covers the window.
	var box: Control = panel.get_panel()
	var box_rect: Rect2 = box.get_global_rect()
	_check("the LAST row is also inside the PANEL BOX (not cut by its edge)",
		box_rect.encloses(last_end), "last=%s body=%s box=%s control=%s" % [str(last_end),
			str(container.get_global_rect()), str(box_rect), str(frame)])
	panel.queue_free()
	await process_frame


## M. A row that a finger can hit, and a list that ends on a row edge.
func _test_whole_rows() -> void:
	print("-- M whole rows, tap floor")
	# The law first, with no panel: a 800x360 window turns 48 canvas units into 30
	# physical px, so the row must ASK the tap floor rather than use a literal.
	var floor_canvas: float = UIStyles.tap_floor_canvas(Vector2(800, 360), UIStyles.BASE_CANVAS)
	_check("the tap floor at 800x360 is 44 physical px in canvas units (%.1f units)" % floor_canvas,
		absf(floor_canvas - 70.4) <= 0.1, "%.3f" % floor_canvas)
	var small_row: float = PanelScript.equip_row_height_for(Vector2(800, 360), UIStyles.BASE_CANVAS)
	_check("a row asks the tap floor of a SMALL window, not a literal (%.1f units)" % small_row,
		small_row >= floor_canvas - 0.01, "%.2f" % small_row)
	var big_row: float = PanelScript.equip_row_height_for(Vector2(1280, 720), UIStyles.BASE_CANVAS)
	_check("a 1280x720 window keeps the authored row height, above the floor (%.1f units)" % big_row,
		big_row >= PanelScript.EQUIP_ROW_MIN - 0.01 and big_row <= PanelScript.EQUIP_ROW_MIN + 0.01,
		"%.2f" % big_row)

	# THE FLOOR IS MEASURED ON THE GLASS (round 106). A live 800x450 rig answered
	# `DisplayServer.window_get_size()` = (1920, 1080) -- the whole screen -- while
	# the canvas was 1280x720 and one unit was 0.625 px, so `tap_floor()` said 29.3
	# units and a 48-unit row drew 30 physical px on the frame. These legs grade
	# PIXELS at the shipped canvases, not units at one.
	var glass_450: Vector2 = PanelScript.glass_size_for(UIStyles.BASE_CANVAS, 0.625)
	_check("an 800x450 glass over a 1280x720 canvas is (800, 450) physical px",
		glass_450.is_equal_approx(Vector2(800, 450)), str(glass_450))
	var row_450: float = PanelScript.equip_row_height_for_glass(UIStyles.BASE_CANVAS, 0.625)
	_check("a row at 800x450 is at least 44 PHYSICAL px (%.1f units x 0.625 = %.1f px)" % [
			row_450, row_450 * 0.625], row_450 * 0.625 >= UIStyles.TAP_FLOOR_PX - 0.01,
		"row=%.2f px=%.2f" % [row_450, row_450 * 0.625])
	# 800x360 with `stretch/aspect=expand` gives a WIDER canvas (1600x720), so the
	# floor there is 88 units -- not the 70.4 an x-only ratio answers, and not the
	# 48 this row used to keep.
	var row_360: float = PanelScript.equip_row_height_for_glass(Vector2(1600, 720), 0.5)
	_check("a row at 800x360 (1600x720 canvas under expand) is at least 44 physical px (%.1f units x 0.5 = %.1f px)" % [
			row_360, row_360 * 0.5], row_360 * 0.5 >= UIStyles.TAP_FLOOR_PX - 0.01,
		"row=%.2f px=%.2f" % [row_360, row_360 * 0.5])
	# The live pair must come from the RENDERER's transform, never from an OS size
	# call: the rig's (1920,1080) would answer 29.3 units for a 1280x720 canvas and
	# the row would keep its 48-unit minimum -- the 30 px frame.
	var live_sizes: Array = PanelScript.live_glass_sizes()
	var live_row: float = PanelScript.equip_row_height()
	var live_scale: float = PanelScript.drawable_scale(root)
	_check("the live glass is the canvas times the renderer's own scale (%s x %.3f)" % [
			str(live_sizes[1]), live_scale],
		live_sizes.size() == 2 and (live_sizes[0] as Vector2).is_equal_approx((live_sizes[1] as Vector2) * live_scale),
		"live=%s scale=%.3f" % [str(live_sizes), live_scale])
	_check("the live row is the floor for the live glass and meets 44 px on it (%.1f units, ds=%s)" % [
			live_row, str(DisplayServer.window_get_size())],
		absf(live_row - PanelScript.equip_row_height_for(live_sizes[0], live_sizes[1])) <= 0.01
			and live_row * live_scale >= UIStyles.TAP_FLOOR_PX - 0.01,
		"row=%.2f scale=%.3f px=%.2f" % [live_row, live_scale, live_row * live_scale])
	# The snap law on its own: 434 px of body over a 48 px pitch is nine rows, and
	# 434 px of body that ends on nine rows is 432 px.
	var snapped: float = PanelScript.snapped_body_height(434.0, 48.0)
	_check("a 434 px body over a 48 px pitch snaps to nine whole rows (%.0f px)" % snapped,
		absf(snapped - 432.0) <= 0.01, "%.2f" % snapped)
	_check("a body already on a row edge is not shortened",
		absf(PanelScript.snapped_body_height(432.0, 48.0) - 432.0) <= 0.01)
	_check("the snap never returns more than it was given",
		PanelScript.snapped_body_height(100.0, 48.0) <= 100.0)

	var panel = await _build_panel()
	if panel == null:
		_check("the panel builds its Equipment tab for the whole-row leg", false)
		return
	panel.size = Vector2(620.0, 550.0)
	panel.position = Vector2.ZERO
	panel.visible = true
	panel.call("_show_tab", PanelScript.Tab.EQUIP)
	await process_frame
	await process_frame
	await process_frame
	var container: ScrollContainer = panel.get("_tab_contents").get(PanelScript.Tab.EQUIP)
	var area: Node = _equip_area(panel)
	if container == null or area == null or area.get_child_count() < 2:
		_check("the Equipment tab has rows to measure", false)
		panel.queue_free()
		return
	var pitch: float = PanelScript.equip_row_height()
	_check("the list has zero separation, so the pitch IS the row height",
		area.get_theme_constant("separation") == 0, "separation=%d" % area.get_theme_constant("separation"))
	var short_rows: Array = []
	var weak_buttons: Array = []
	# The panel's law, read off the panel: it takes the glass pair itself, so a
	# row can never pass a floor measured on a different screen (round 108 made
	# `UIStyles.tap_floor()` take the same glass, and this leg stays on the
	# panel's own number because that is what the rows are built with).
	var floor_live: float = PanelScript.live_tap_floor()
	for child in area.get_children():
		var row: Control = child as Control
		if row == null:
			continue
		if row.custom_minimum_size.y < floor_live - 0.01:
			short_rows.append("%s=%.1f" % [str(row.name), row.custom_minimum_size.y])
		var btn: Button = row.get_node_or_null("SlotButton") as Button
		if btn != null and btn.custom_minimum_size.y < floor_live - 0.01:
			weak_buttons.append("%s=%.1f" % [str(btn.get_parent().name), btn.custom_minimum_size.y])
	_check("every row is at least the live tap floor (%.1f units)" % floor_live,
		short_rows.is_empty(), str(short_rows))
	_check("every slot button is at least the live tap floor",
		weak_buttons.is_empty(), str(weak_buttons))
	_check("the live pitch is the authored row height or the floor, whichever is bigger",
		absf(pitch - PanelScript.equip_row_height()) <= 0.01 and pitch >= PanelScript.EQUIP_ROW_MIN - 0.01,
		"pitch=%.2f" % pitch)

	var body: Rect2 = container.get_global_rect()
	var rows_fit: float = body.size.y / pitch
	_check("the body ends on a row edge (%.1f rows fit, body %.1f px, pitch %.1f px)" % [
			rows_fit, body.size.y, pitch],
		absf(rows_fit - roundf(rows_fit)) <= 0.02 or body.size.y < pitch,
		"rows_fit=%.3f body=%.2f" % [rows_fit, body.size.y])
	var clipped: Array = []
	var whole := 0
	for child in area.get_children():
		var row: Control = child as Control
		if row == null:
			continue
		var r: Rect2 = row.get_global_rect()
		if body.encloses(r):
			whole += 1
		elif body.intersects(r):
			clipped.append("%s=%s" % [str(row.name), str(r)])
	_check("no row is cut by the body's bottom edge (%d whole, %d clipped)" % [whole, clipped.size()],
		clipped.is_empty(), str(clipped))
	_check("the leg is not vacuous: several rows are fully visible (%d)" % whole, whole >= 6,
		"whole=%d body=%.1f pitch=%.1f" % [whole, body.size.y, pitch])
	# A ROW BUILT ONCE IS RE-MEASURED (round 106): shrink one by hand, ask the
	# panel to re-apply after a canvas change, and it must come back to the live
	# pitch (a phone that opens the panel after a resize keeps its own floor).
	var first_row: Control = area.get_child(0) as Control
	if first_row != null:
		first_row.custom_minimum_size.y = 10.0
		panel.call("_apply_equip_row_height")
		await process_frame
		_check("a canvas change re-measures every row (row back to %.1f units)" % pitch,
			absf(first_row.custom_minimum_size.y - pitch) <= 0.01,
			"row=%.2f" % first_row.custom_minimum_size.y)
	panel.queue_free()
	await process_frame

	# THE LAW IS ONE SOURCE (round 109). Moving it off this pane is what stops
	# the NEXT scroll body repeating the sliver, and the bag is that body. A
	# second copy in the panel would pass every number above, so this grades the
	# SOURCE, not the answer.
	var panel_src: String = FileAccess.get_file_as_string("res://ui/components/character_panel.gd")
	_check("the whole-row cut lives on UIStyles, not in this pane",
		panel_src.contains("UIStyles.snap_body_height(")
			and not panel_src.contains("floorf((available + 0.5) / pitch)"),
		"delegates=%s" % str(panel_src.contains("UIStyles.snap_body_height(")))
	_check("the shared law answers the pane's own number (434 over 48 is 432)",
		absf(UIStyles.snap_body_height(434.0, 48.0)
			- PanelScript.snapped_body_height(434.0, 48.0)) <= 0.01)
	# The 800x450 glass as NUMBERS: a bag cell is the tap floor there (70.4
	# units) and the pitch adds the `xs` gap, so a 450-unit body is six rows
	# (446.4) instead of five rows and a 6-unit sliver of the sixth.
	var bag_cell_450: float = maxf(50.0,
		UIStyles.tap_floor_canvas(Vector2(800, 450), UIStyles.BASE_CANVAS))
	var bag_pitch_450: float = bag_cell_450 + float(UIStyles.space("xs"))
	var bag_snap_450: float = UIStyles.snap_body_height(450.0, bag_pitch_450)
	_check("a 450-unit body at 800x450 cuts to six whole rows (%.1f units of a %.1f pitch)" % [
		bag_snap_450, bag_pitch_450],
		absf(bag_cell_450 - 70.4) <= 0.1
			and absf(bag_snap_450 - 6.0 * bag_pitch_450) <= 0.01
			and bag_snap_450 <= 450.0,
		"cell=%.2f pitch=%.2f snap=%.2f" % [bag_cell_450, bag_pitch_450, bag_snap_450])

	# THE BAG WEARS IT (round 109): a real InventoryUI's scroll body is a whole
	# number of cell rows, so the scroll END never shows a sliver of the next row.
	var bag_script: Script = load("res://ui/components/inventory_ui.gd")
	var bag = bag_script.new()
	root.add_child(bag)
	await process_frame
	bag.open("bag_row_probe")
	for _i in range(6):
		await process_frame
	var bag_pitch: float = bag_script.row_pitch()
	var scroll: ScrollContainer = bag.get("_scroll")
	_check("the bag builds a scroll body and one row pitch (%.2f units)" % bag_pitch,
		scroll != null and bag_pitch > 0.0, "pitch=%.2f" % bag_pitch)
	if scroll != null and bag_pitch > 0.0:
		var bag_body: float = scroll.size.y
		var bag_rows: float = bag_body / bag_pitch
		_check("the bag's body ends on a row edge (%.3f rows, body %.1f, pitch %.1f)" % [
			bag_rows, bag_body, bag_pitch],
			absf(bag_rows - roundf(bag_rows)) <= 0.02 or bag_body < bag_pitch,
			"rows=%.3f body=%.2f" % [bag_rows, bag_body])
		_check("the bag leg is not vacuous: the body is at least one row tall",
			bag_body >= bag_pitch - 0.5, "body=%.2f pitch=%.2f" % [bag_body, bag_pitch])
	bag.queue_free()
	await process_frame


## J. One dialog pane, owned by the registry -- never by the scene.
func _test_one_dialog() -> void:
	print("-- J one dialog")
	var scene := FileAccess.get_file_as_string(HUD_SCENE_PATH)
	_check("the HUD scene loads as text (%d chars)" % scene.length(), scene.length() > 1000)
	_check("the HUD scene ships no DialogUI node", scene.find("name=\"DialogUI\"") < 0,
		"(MenuManager owns the one panel)")
	# No OTHER scene may ship one either: a second copy is a second panel.
	var others: Array = []
	_walk_scenes("res://ui", others)
	_walk_scenes("res://scenes", others)
	_check("no other scene ships a DialogUI node (%d scenes read)" % others.size(),
		others.is_empty(), str(others))
	var mgr := FileAccess.get_file_as_string(MENU_MANAGER_PATH)
	_check("MenuManager builds exactly one dialog pane",
		mgr.count("ui/components/dialog_ui.gd") == 1,
		"%d registrations" % mgr.count("ui/components/dialog_ui.gd"))
	_check("MenuManager's registry resolves the \"dialog\" id to that pane",
		mgr.find("\"dialog\": return _dialog_panel") >= 0)


## Every .tscn under `dir_path` that names a DialogUI node.
func _walk_scenes(dir_path: String, out: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var path := dir_path.path_join(entry)
		if dir.current_is_dir():
			_walk_scenes(path, out)
		elif entry.ends_with(".tscn"):
			# The scan keeps only the scenes that really ship one.
			if path != HUD_SCENE_PATH \
					and FileAccess.get_file_as_string(path).find("name=\"DialogUI\"") >= 0:
				out.append(path)
		entry = dir.get_next()
	dir.list_dir_end()


func _finish() -> void:
	print("=== EQUIP PANE ROWS: %d passed, %d failed ===" % [_checks - _fails, _fails])
	if _checks == 0:
		quit(2)
		return
	quit(0 if _fails == 0 else 1)


## --- helpers -------------------------------------------------------------

func _unique_count(values: Array) -> int:
	var seen: Dictionary = {}
	for value in values:
		seen[int(value)] = true
	return seen.size()


## Every distinct `equip_slot` an authored record names, read from the files.
## The scan is text-level on purpose: a schema change cannot make it silently
## pass, and a new record with an unshown slot is exactly what this catches.
func _authored_slots() -> Array:
	var out: Dictionary = {}
	_walk(DATA_ROOT, out)
	var values: Array = out.keys()
	values.sort()
	return values


func _walk(dir_path: String, out: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var path := dir_path.path_join(entry)
		if dir.current_is_dir():
			_walk(path, out)
		elif entry.ends_with(".tres"):
			for line in FileAccess.get_file_as_string(path).split("\n"):
				var clean := line.strip_edges()
				if clean.begins_with("equip_slot = "):
					var value := clean.trim_prefix("equip_slot = ").strip_edges()
					if value.is_valid_int():
						out[int(value)] = true
		entry = dir.get_next()
	dir.list_dir_end()


func _build_panel() -> Node:
	var panel = PanelScript.new()
	panel.name = "EquipPaneProbe"
	root.add_child(panel)
	await process_frame
	await process_frame
	return panel


func _equip_area(panel: Node) -> Node:
	var contents: Dictionary = panel.get("_tab_contents")
	var container: Node = contents.get(PanelScript.Tab.EQUIP)
	if container == null:
		return null
	return container.find_child("EquipArea", true, false)


func _row_button(panel: Node, slot_id: int) -> Button:
	var row: Node = panel.find_child("Equip_%d" % slot_id, true, false)
	if row == null:
		return null
	return row.get_node_or_null("SlotButton") as Button
