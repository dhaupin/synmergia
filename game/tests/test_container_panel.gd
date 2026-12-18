## test_container_panel.gd - the Container pane pass 9 receipt: a storage
## surface a player opens from a chest, vault door, or loot bag.
##
## Pass 9's AAA sweep found what the pane still lacked:
##
##   * an opened panel with no store yet drew a blank body (no empty card);
##   * a stored item was two bare labels: no icon cell, no rarity frame, and an
##     "x1" count column on every single item;
##   * the count line was text only: a nearly full or full store had no meter
##     and no "full" state;
##   * the empty card sat at the top of the body instead of centred, and a
##     reopened store kept the previous store's scroll position.
##
## The gate mounts the REAL pane on a 1280x720 canvas under the window theme,
## on a CanvasLayer (MenuManager's shape), drives the REAL SlotService, and
## reads what the player gets. Run:
##   godot --headless --path game --script res://tests/test_container_panel.gd
extends SceneTree

const PANEL_PATH := "res://ui/components/container_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const OWNER := "cpanel_p9_a"
const OWNER_EMPTY := "cpanel_p9_b"
const OWNER_FULL := "cpanel_p9_c"
const OWNER_SHOP := "cpanel_p9_d"
const BANK := 1
const LOOT := 6
const SHOP := 7

var _pass: int = 0
var _fail: int = 0
var _slot: Node = null
var _keys: Array[String] = []
var _layer: CanvasLayer = null
var _pane: Control = null
var _theme_before: Theme = null
var _size_before: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	await process_frame
	await _run()
	print("CONTAINER_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	var slot_script: GDScript = load("res://core/services/slot_service.gd")
	_check(slot_script != null and slot_script.can_instantiate(),
		"the SlotService script loads")
	if slot_script == null or not slot_script.can_instantiate():
		return
	_slot = slot_script.singleton()

	var script: Script = load(PANEL_PATH)
	_check(script != null, "the Container pane script loads")
	if script == null:
		return

	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_layer = CanvasLayer.new()
	_layer.name = "ContainerPanelLayer"
	root.add_child(_layer)
	await process_frame

	_pane = script.new()
	_pane.name = "ContainerPanelTest"
	_layer.add_child(_pane)
	await process_frame

	await _leg_no_store()
	await _leg_populated()
	await _leg_empty_store()
	await _leg_full_store()
	await _leg_no_capacity()

	_cleanup()
	if _pane != null and is_instance_valid(_pane):
		_pane.queue_free()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _node(node_name: String) -> Node:
	return _pane.find_child(node_name, true, false)


func _node_in(page: Node, node_name: String) -> Node:
	return page.find_child(node_name, true, false)


func _make_item(id: String, display_name: String, stack: int, rarity: int = 0) -> Resource:
	var script: GDScript = load("res://core/schemas/item.gd")
	var item: Resource = script.new()
	item.id = id
	item.display_name = display_name
	item.stack_size = stack
	item.rarity = rarity
	return item


func _open(key: String, container_type: int) -> void:
	_pane.show_container(key, container_type)
	_pane.open("cpanel_viewer")
	await _frames(4)


func _rows() -> Array:
	var rows: Array = []
	var box := _node("Rows")
	if box == null:
		return rows
	for child in box.get_children():
		# Sibling rows share the name "ItemRow" (Godot suffixes the copies).
		if child is HBoxContainer:
			rows.append(child)
	return rows


func _cleanup() -> void:
	for key in _keys:
		if _slot != null and _slot.has_method("delete_container"):
			_slot.call("delete_container", key)
	_keys.clear()


func _leg_no_store() -> void:
	_pane.open("cpanel_viewer")
	await _frames(4)
	_pane.call("_refresh")
	await _frames(2)

	# Fit at 1280x720: the board is inside the canvas and centred.
	var plate: Control = _pane.get_panel() as Control
	var canvas := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	_check(plate != null and canvas.encloses(plate.get_global_rect()),
		"fit -- the plate sits inside the 1280x720 canvas",
		"plate=%s canvas=%s" % [str(plate.get_global_rect()) if plate else "?", str(canvas)])
	if plate != null:
		var rect: Rect2 = plate.get_global_rect()
		_check(absf(rect.get_center().x - canvas.size.x * 0.5) <= 2.0
				and absf(rect.get_center().y - canvas.size.y * 0.5) <= 2.0,
			"fit -- the board is centred in the canvas",
			"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])

	# Fit on the 800x450 floor: the CONTENT minimum fits the 92% clamp.
	if plate != null:
		var main_box: Control = _node("Main") as Control
		var box_style: StyleBox = plate.get_theme_stylebox("panel")
		var pad := Vector2.ZERO
		if box_style != null:
			pad = Vector2(box_style.content_margin_left + box_style.content_margin_right,
				box_style.content_margin_top + box_style.content_margin_bottom)
		var content_min: Vector2 = (main_box.get_combined_minimum_size()
			if main_box != null else Vector2.ZERO) + pad
		_check(content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
			"fit -- the content minimum fits the 800x450 floor's 92% clamp",
			"content min=%s floor=(736, 414)" % str(content_min))

	# No store yet: the body names the state in the shared empty card.
	var empty := _node("EmptyState")
	_check(empty is CenterContainer, "an opened pane with no store still draws its empty card")
	var title := _node("EmptyTitle") as Label
	_check(title != null and title.text == "No container open",
		"the no-store card says 'No container open'",
		title.text if title != null else "<no title>")
	var hint := _node("EmptyHint") as Label
	_check(hint != null and hint.text != "" and hint.theme_type_variation == "CaptionLabel",
		"the no-store card carries a caption hint")
	var card := _node("EmptyCard") as PanelContainer
	_check(card != null and String(card.theme_type_variation) == "CardPanel",
		"the empty card is painted with the shared CardPanel variation")
	var summary := _node("Summary") as Label
	_check(summary != null and not summary.visible,
		"the count line stays hidden with no store open")
	var fill := _node("FillBar") as ProgressBar
	_check(fill != null and not fill.visible,
		"the capacity meter stays hidden with no store open")


func _leg_populated() -> void:
	var opened: Dictionary = _slot.open_container(OWNER, BANK)
	_check(bool(opened.get("success", false)), "the probe bank opens through SlotService",
		str(opened.get("error", "")))
	if not bool(opened.get("success", false)):
		return
	var key := str(opened.get("key", ""))
	_keys.append(key)

	var sword := _make_item("wep_iron_sword", "Iron Sword", 1, 1)
	var long_name := "Notched Longsword of the Ashen Vanguard"
	var longsword := _make_item("wep_long_sword", long_name, 1, 3)
	var added_a: Dictionary = _slot.add_item(key, sword)
	_check(bool(added_a.get("success", false)), "the bank takes the sword", str(added_a))
	# add_item clamps a stack to the container's max stack; a stack-20 item stays 20.
	var stack_item := _make_item("use_healing_potion", "Healing Potion", 20, 0)
	var added_b: Dictionary = _slot.add_item(key, stack_item)
	_check(bool(added_b.get("success", false)), "the bank takes the potion stack", str(added_b))
	var added_c: Dictionary = _slot.add_item(key, longsword)
	_check(bool(added_c.get("success", false)), "the bank takes the long-named sword", str(added_c))

	await _open(key, BANK)

	# Header: one title, in the TitleLabel variation, and the bank's own mark.
	var header_title: Label = _pane.get_node_or_null("Panel/Main/Header/Title") as Label
	_check(header_title != null and header_title.text == "Bank"
			and String(header_title.theme_type_variation) == "TitleLabel",
		"header -- the panel title is the shared TitleLabel heading 'Bank'",
		header_title.text if header_title != null else "<no title>")
	_check(_node("EmptyState") == null, "a populated store shows no empty card")

	# Count line and capacity meter.
	var summary := _node("Summary") as Label
	_check(summary != null and summary.visible and summary.text == "3 / 100 slots used",
		"the count line states the fill", summary.text if summary != null else "<no summary>")
	_check(summary != null and not summary.has_theme_color_override("font_color"),
		"a store that is not full keeps the CaptionLabel ink")
	var fill := _node("FillBar") as ProgressBar
	_check(fill != null and fill.visible and int(fill.max_value) == 100 and int(fill.value) == 3
			and not fill.show_percentage,
		"the capacity meter is visible at 3 of 100 with no percent label",
		"visible=%s value=%s/%s" % [str(fill.visible) if fill else "?", str(fill.value) if fill else "?", str(fill.max_value) if fill else "?"])

	# Rows: icon cell, rarity frame, name, count only on a stack.
	var rows := _rows()
	_check(rows.size() == 3, "one row per stored item", "rows=%d" % rows.size())
	var rows_box := _node("Rows") as Control
	_check(rows_box != null and rows_box.get_parent() is ScrollContainer
			and rows_box.get_parent().has_method("set_content"),
		"the rows ride the one drag-scroll body (DragScroll)")
	if rows_box != null and rows_box.get_parent() is ScrollContainer:
		_check((rows_box.size_flags_vertical & Control.SIZE_EXPAND_FILL) != 0,
			"the rows box expands vertically so an empty card centres")

	var by_name: Dictionary = {}
	for row in rows:
		var name_lbl := row.find_child("ItemName", true, false) as Label
		if name_lbl != null:
			by_name[name_lbl.text] = row

	_check(by_name.size() == 3, "every stored item has an ItemName label",
		"names=%s" % str(by_name.keys()))

	for expected_name in ["Iron Sword", "Healing Potion", long_name]:
		var row: HBoxContainer = by_name.get(expected_name, null)
		if row == null:
			continue
		var frame := row.find_child("ItemIconFrame", true, false) as PanelContainer
		var icon := row.find_child("ItemIcon", true, false) as TextureRect
		_check(frame != null and icon != null and icon.texture != null,
			"row has an icon cell with a texture -- %s" % expected_name)
		var expect_tip: String = "Healing Potion x20" if expected_name == "Healing Potion" else expected_name
		_check(row.tooltip_text == expect_tip,
			"row tooltip carries the full name (and count on a stack) -- %s" % expected_name, row.tooltip_text)

	var sword_row: HBoxContainer = by_name.get("Iron Sword", null)
	if sword_row != null:
		var frame := sword_row.find_child("ItemIconFrame", true, false) as PanelContainer
		var rarity_color: Color = sword.get_rarity_color()
		var style := frame.get_theme_stylebox("panel") if frame != null else null
		_check(style is StyleBoxFlat and (style as StyleBoxFlat).border_color == rarity_color,
			"the icon frame border is the item's rarity colour (rare blue)",
			str((style as StyleBoxFlat).border_color) if style is StyleBoxFlat else "<no style>")
		var qty := sword_row.find_child("ItemQty", true, false) as Label
		_check(qty != null and not qty.visible,
			"a single item shows no x1 count column")

	var potion_row: HBoxContainer = by_name.get("Healing Potion", null)
	if potion_row != null:
		var qty := potion_row.find_child("ItemQty", true, false) as Label
		_check(qty != null and qty.visible and qty.text == "x20",
			"a stack shows its count in the gold ink",
			qty.text if qty != null else "<no qty>")
		if qty != null:
			_check(qty.get_theme_color("font_color") == UIStyles.COLORS.text_gold,
				"the count uses the text_gold token")

	var long_row: HBoxContainer = by_name.get(long_name, null)
	if long_row != null:
		var name_lbl := long_row.find_child("ItemName", true, false) as Label
		_check(name_lbl != null and name_lbl.clip_text
				and name_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"a long item name ellipsises instead of overflowing")

	# The count line fits the floor clamp even with rows in the body.
	var plate: Control = _pane.get_panel() as Control
	if plate != null:
		var main_box: Control = _node("Main") as Control
		var box_style: StyleBox = plate.get_theme_stylebox("panel")
		var pad := Vector2.ZERO
		if box_style != null:
			pad = Vector2(box_style.content_margin_left + box_style.content_margin_right,
				box_style.content_margin_top + box_style.content_margin_bottom)
		var content_min: Vector2 = (main_box.get_combined_minimum_size()
			if main_box != null else Vector2.ZERO) + pad
		_check(content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
			"fit -- the populated board's content minimum fits the 800x450 clamp",
			"content min=%s floor=(736, 414)" % str(content_min))


func _leg_empty_store() -> void:
	var opened: Dictionary = _slot.open_container(OWNER_EMPTY, BANK)
	if not bool(opened.get("success", false)):
		_check(false, "the empty probe bank opens", str(opened.get("error", "")))
		return
	var key := str(opened.get("key", ""))
	_keys.append(key)
	await _open(key, BANK)

	var empty := _node("EmptyState") as CenterContainer
	_check(empty != null, "an empty store shows the empty card")
	var title := _node("EmptyTitle") as Label
	_check(title != null and title.text == "This container is empty",
		"the empty store card says 'This container is empty'",
		title.text if title != null else "<no title>")
	var hint := _node("EmptyHint") as Label
	_check(hint != null and hint.text == "Items stored here will appear in this list.",
		"the empty store card carries the next-step hint",
		hint.text if hint != null else "<no hint>")
	var summary := _node("Summary") as Label
	_check(summary != null and summary.visible and summary.text == "0 / 100 slots used",
		"an empty store still states 0 of 100", summary.text if summary != null else "<no summary>")
	var fill := _node("FillBar") as ProgressBar
	_check(fill != null and fill.visible and int(fill.value) == 0,
		"the capacity meter reads empty at 0 of 100")

	# The empty card sits in the middle of the scroll body, not at its top.
	await _frames(2)
	var scroll := _node("ContainerScroll") as Control
	var card := _node("EmptyCard") as Control
	if scroll != null and card != null:
		var scroll_rect: Rect2 = scroll.get_global_rect()
		var card_rect: Rect2 = card.get_global_rect()
		var dy: float = absf(card_rect.get_center().y - scroll_rect.get_center().y)
		_check(dy <= 4.0, "the empty card is centred in the body",
			"scroll centre y=%.1f card centre y=%.1f" % [scroll_rect.get_center().y, card_rect.get_center().y])


func _leg_full_store() -> void:
	# LOOT holds 24 single items and never stacks: fill every slot.
	var opened: Dictionary = _slot.open_container(OWNER_FULL, LOOT)
	if not bool(opened.get("success", false)):
		_check(false, "the probe loot container opens", str(opened.get("error", "")))
		return
	var key := str(opened.get("key", ""))
	_keys.append(key)
	var capacity: int = int(_slot.get_container_size(key))
	var filled: int = 0
	for i in range(capacity):
		if i == 20:
			# set_slot is rate limited to 20 operations per second.
			await create_timer(1.1).timeout
		var item := _make_item("loot_coin_%d" % i, "Loot Trinket %d" % (i + 1), 1, 0)
		if bool(_slot.set_slot(key, i, item)):
			filled += 1
	_check(filled == capacity and capacity == 24,
		"the loot container fills every slot through the store", "filled=%d/%d" % [filled, capacity])

	await _open(key, LOOT)

	var rows := _rows()
	_check(rows.size() == capacity, "one row per filled slot", "rows=%d" % rows.size())
	var summary := _node("Summary") as Label
	_check(summary != null and summary.text == "24 / 24 slots used - full",
		"a full store says so on the count line", summary.text if summary != null else "<no summary>")
	_check(summary != null and summary.get_theme_color("font_color") == UIStyles.COLORS.caution,
		"the full count line turns the caution ink")
	var fill := _node("FillBar") as ProgressBar
	_check(fill != null and fill.visible and int(fill.value) == 24 and int(fill.max_value) == 24,
		"the capacity meter is full", "value=%s/%s" % [str(fill.value) if fill else "?", str(fill.max_value) if fill else "?"])
	if fill != null:
		var fill_style := fill.get_theme_stylebox("fill")
		_check(fill_style is StyleBoxFlat and (fill_style as StyleBoxFlat).bg_color == UIStyles.COLORS.caution,
			"the full meter fill turns the caution colour",
			str((fill_style as StyleBoxFlat).bg_color) if fill_style is StyleBoxFlat else "<no fill style>")
		var trough := fill.get_theme_stylebox("background")
		_check(trough is StyleBoxFlat,
			"the meter trough comes from the shared pool-bar law", str(trough is StyleBoxFlat))
	var title: Label = _pane.get_node_or_null("Panel/Main/Header/Title") as Label
	_check(title != null and title.text == "Loot",
		"the header names the loot container", title.text if title != null else "<no title>")

	# A full store scrolls its rows inside the drag-scroll body instead of
	# growing the board past the canvas.
	await _frames(2)
	var scroll := _node("ContainerScroll") as Control
	var box := _node("Rows") as Control
	if scroll != null and box != null:
		_check(box.size.y > scroll.size.y + 1.0,
			"a full store's rows are taller than the body and scroll",
			"rows=%.1f body=%.1f" % [box.size.y, scroll.size.y])
		var plate: Control = _pane.get_panel() as Control
		var canvas := Rect2(Vector2.ZERO, root.get_visible_rect().size)
		_check(plate != null and canvas.encloses(plate.get_global_rect()),
			"a full store's plate still sits inside the 1280x720 canvas",
			str(plate.get_global_rect()) if plate != null else "?")

	# Reopening a fresh store starts at the top of the list, not at the old
	# scroll position.
	if scroll is ScrollContainer:
		(scroll as ScrollContainer).scroll_vertical = 120
		await _frames(2)
		var opened_b: Dictionary = _slot.open_container(OWNER_EMPTY, BANK)
		if bool(opened_b.get("success", false)):
			var key_b := str(opened_b.get("key", ""))
			_pane.show_container(key_b, BANK)
			await _frames(2)
			_check((scroll as ScrollContainer).scroll_vertical == 0,
				"opening another store resets the scroll position",
				"scroll=%d" % (scroll as ScrollContainer).scroll_vertical)
		else:
			_check(false, "reopening the empty bank for the scroll-reset leg")


func _leg_no_capacity() -> void:
	# SHOP reports no slot count (capacity 0): the pane states the item total
	# and hides the capacity meter instead of drawing an empty bar.
	var opened: Dictionary = _slot.open_container(OWNER_SHOP, SHOP)
	if not bool(opened.get("success", false)):
		_check(false, "the probe shop store opens", str(opened.get("error", "")))
		return
	var key := str(opened.get("key", ""))
	_keys.append(key)
	_check(int(_slot.get_container_size(key)) == 0,
		"the shop container reports no capacity", "capacity=%d" % int(_slot.get_container_size(key)))
	await _open(key, SHOP)

	var summary := _node("Summary") as Label
	_check(summary != null and summary.visible and summary.text == "0 items",
		"a store with no capacity states the item total",
		summary.text if summary != null else "<no summary>")
	var fill := _node("FillBar") as ProgressBar
	_check(fill != null and not fill.visible,
		"a store with no capacity hides the capacity meter")
	# Even with a non-zero count the hidden-meter rule holds.
	_pane.call("_set_fill", 3, 0)
	_check(fill != null and not fill.visible,
		"the meter stays hidden when the store has no capacity",
		"visible=%s" % str(fill.visible if fill != null else "?"))
