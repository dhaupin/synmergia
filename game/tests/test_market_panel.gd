## test_market_panel.gd - the Market board's honest gates and its polish.
##
## The service law lives in test_market_ui; this gate grades the PANEL as the
## player meets it, on a themed 1280x720 canvas:
##
##   A. THE SELL GATE.  A gold "List it" button that cannot work is disabled and
##      says why on screen (SellHint), on hover (tooltip) and to a screen reader
##      (accessibility_description): an empty bag, or only bound items.
##   B. THE PICKER'S SEAT.  The picker opens on the first item you CAN list (a
##      bound item at index 0 used to be the default), and picking a bound row
##      closes the gate again.
##   C. THE QUANTITY CEILING.  Qty's max is what the picked stack holds, so the
##      box cannot be set to 999 for a stack of three.
##   D. THE COLLECT GATE.  With no proceeds the Collect button is disabled and
##      names the state instead of a silent grey box.
##   E. THE EMPTY CARDS.  The buy list and "Your listings" carry different
##      words (two identical "No listings yet" cards read as one state twice),
##      are named ResultsEmpty / MineEmpty, and a no-match search says what it
##      searched for.
##   F. THE ROW.  A listing's seller column reads "by <name>" with a full-name
##      tooltip.
##   G. THE STATUS LINE.  The result sentence is a polite live region, and a
##      fresh open starts on the neutral sentence and ink (the last green or
##      red sentence used to survive a close).
##
## Run: godot --headless --path game --script res://tests/test_market_panel.gd
extends SceneTree

const ITEM_PATH := "res://data/items/item_brass_fitting.tres"
const BOUND_PATH := "res://data/items/item_ancient_coin.tres"
const FREE_PATH := "res://data/items/item_event_xp_token.tres"
const PANEL_PATH := "res://ui/components/market_ui.gd"
const SERVICE_PATH := "res://core/services/market_service.gd"
const INV_PATH := "res://core/services/inventory_service.gd"
const UIStyle = preload("res://ui/components/ui_styles.gd")
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")
const MIN_CHECKS: int = 20

const EMPTY_REASON: String = "Your bag is empty. Nothing to list."
const BOUND_REASON: String = "Bound items cannot be sold."
const COLLECT_REASON: String = "No gold is waiting for you yet."
const STATUS_DEFAULT: String = "Choose something to buy, or list a spare."

var _pass: int = 0
var _fail: int = 0
var _market: Node = null
var _inv: Node = null
var _layer: CanvasLayer = null
var _theme_before: Theme = null
var _size_before: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	print("")
	if _pass + _fail < MIN_CHECKS:
		print("=== MARKET PANEL: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== MARKET PANEL: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== MARKET PANEL: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


## A detached bag: entries are [item_path, units, force_soulbound].
func _bag(player_id: String, gold: int, items: Array) -> void:
	var Comp = load("res://core/components/inventory_component.gd")
	var bag = Comp.new()
	bag.set_gold(gold)
	for entry in items:
		var item = load(str(entry[0])).duplicate()
		if bool(entry[2]):
			item.soulbound = true
		bag.add_item(item, int(entry[1]))
	_inv.register_inventory(player_id, bag)


func _mount(player_id: String) -> Node:
	var PanelScript = load(PANEL_PATH)
	var panel = PanelScript.new()
	panel.name = "MarketPanelTest"
	_layer.add_child(panel)
	await process_frame
	panel.open_market(player_id)
	await process_frame
	await process_frame
	await process_frame
	return panel


func _unmount(panel: Node) -> void:
	if panel != null and is_instance_valid(panel):
		panel.queue_free()
		await process_frame


func _node(panel: Node, node_name: String) -> Node:
	return panel.find_child(node_name, true, false)


func _desc(control: Control) -> String:
	if control != null and "accessibility_description" in control:
		return str(control.get("accessibility_description"))
	return ""


func _card_title(card: Node) -> String:
	if card == null or card.get_child_count() == 0:
		return ""
	var box: Node = card.get_child(0)
	if box == null or box.get_child_count() == 0:
		return ""
	var title: Node = box.get_child(0)
	return str(title.get("text")) if title != null else ""


func _card_hint(card: Node) -> String:
	if card == null or card.get_child_count() == 0:
		return ""
	var box: Node = card.get_child(0)
	if box == null or box.get_child_count() < 2:
		return ""
	var hint: Node = box.get_child(1)
	return str(hint.get("text")) if hint != null else ""


func _run() -> void:
	await process_frame
	_market = root.get_node_or_null("MarketService")
	if _market == null:
		var Svc = load(SERVICE_PATH)
		_market = Svc.new()
		_market.name = "MarketService"
		root.add_child(_market)
		await process_frame
	_inv = root.get_node_or_null("InventoryService")
	if _inv == null:
		var Inv = load(INV_PATH)
		_inv = Inv.new()
		_inv.name = "InventoryService"
		root.add_child(_inv)
		await process_frame
	_check(_market != null and _inv != null,
		"the market and the purse service are up", "market=%s inv=%s" % [str(_market), str(_inv)])
	if _market == null or _inv == null:
		_finish()
		return
	_market.reset_for_test()

	# The live mount: the window's theme on a 1280x720 canvas, the pane on a
	# CanvasLayer (MenuManager's shape) so its controls resolve the theme.
	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_layer = CanvasLayer.new()
	_layer.name = "MarketPanelLayer"
	root.add_child(_layer)
	await process_frame

	_bag("empty", 50, [])
	_bag("bounder", 50, [[BOUND_PATH, 2, true]])
	_bag("trader", 50, [[BOUND_PATH, 2, true], [FREE_PATH, 3, false]])

	# --- E. the empty cards (board is empty) --------------------------------
	var panel: Node = await _mount("empty")
	var list_btn: Button = _node(panel, "ListButton") as Button
	var hint: Label = _node(panel, "SellHint") as Label
	var pick: OptionButton = _node(panel, "BagPick") as OptionButton
	var qty: QuantityStepper = _node(panel, "QtyStepper") as QuantityStepper
	var price: QuantityStepper = _node(panel, "PriceStepper") as QuantityStepper
	var status: Label = _node(panel, "MarketStatus") as Label
	var collect: Button = _node(panel, "CollectButton") as Button
	_check(list_btn != null and pick != null and hint != null and qty != null and price != null
			and status != null and collect != null,
		"panel -- every sell control, the status line and Collect exist",
		"list=%s pick=%s hint=%s qty=%s price=%s status=%s collect=%s" % [str(list_btn != null),
			str(pick != null), str(hint != null), str(qty != null), str(price != null),
			str(status != null), str(collect != null)])
	if list_btn == null or pick == null or hint == null or qty == null or status == null or collect == null:
		_finish()
		return
	var results_box: Node = _node(panel, "Results")
	var mine_box: Node = _node(panel, "MyPosts")
	var results_empty: Node = results_box.get_node_or_null("ResultsEmpty") if results_box != null else null
	var mine_empty: Node = mine_box.get_node_or_null("MineEmpty") if mine_box != null else null
	var buy_title := _card_title(results_empty)
	var mine_title := _card_title(mine_empty)
	_check(results_empty != null and mine_empty != null,
		"cards -- the empty cards are named ResultsEmpty and MineEmpty",
		"results=%s mine=%s" % [str(results_empty != null), str(mine_empty != null)])
	_check(buy_title == "No listings yet" and mine_title == "You have no listings"
			and buy_title != mine_title,
		"cards -- the buy list and Your listings say different words",
		"buy='%s' mine='%s'" % [buy_title, mine_title])
	_check(_card_hint(results_empty).contains("below") and _card_hint(mine_empty).contains("above"),
		"cards -- each hint names its own direction (below / above)",
		"buy='%s' hint='%s'" % [_card_hint(results_empty), _card_hint(mine_empty)])

	# --- A. the sell gate: empty bag -----------------------------------------
	_check(list_btn.disabled and list_btn.tooltip_text == EMPTY_REASON and _desc(list_btn) == EMPTY_REASON,
		"gate -- an empty bag disables List it and names the reason on hover and to AT",
		"disabled=%s tooltip='%s' desc='%s'" % [str(list_btn.disabled), list_btn.tooltip_text, _desc(list_btn)])
	_check(hint.visible and hint.text == EMPTY_REASON,
		"gate -- the reason is on screen (SellHint), not only in a tooltip",
		"visible=%s text='%s'" % [str(hint.visible), hint.text])
	_check(pick.item_count == 1 and pick.get_item_text(0) == "No listable items" and pick.is_item_disabled(0),
		"gate -- the picker names its own state once; SellHint owns the empty-bag reason",
		"count=%d text='%s' disabled=%s" % [pick.item_count, pick.get_item_text(0) if pick.item_count > 0 else "", str(pick.is_item_disabled(0))])
	_check(pick.tooltip_text != EMPTY_REASON and hint.text == EMPTY_REASON,
		"gate -- the same empty-bag sentence is not printed in both the hint and the picker tooltip",
		"tooltip='%s' hint='%s'" % [pick.tooltip_text, hint.text])

	# --- the empty board fits without a scroll, gate hint and all -----------
	var body: Control = _node(panel, "MarketBody") as Control
	var proceeds_row: Control = _node(panel, "ProceedsRow") as Control
	var pane: Control = panel.get_panel() as Control
	var empty_fits: bool = body != null and proceeds_row != null and pane != null \
		and int(body.get("scroll_vertical")) == 0 \
		and body.get_global_rect().encloses(proceeds_row.get_global_rect()) \
		and body.get_global_rect().encloses(hint.get_global_rect()) \
		and Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(pane.get_global_rect())
	_check(empty_fits,
		"fit -- the empty board shows the gate hint and the proceeds row with no scroll, inside 1280x720",
		"body=%s hint=%s proceeds=%s panel=%s scroll=%s" % [
			str(body.get_global_rect()) if body else "<null>", str(hint.get_global_rect()),
			str(proceeds_row.get_global_rect()) if proceeds_row else "<null>",
			str(pane.get_global_rect()) if pane else "<null>",
			str(body.get("scroll_vertical")) if body else "?"])

	# --- D. the collect gate --------------------------------------------------
	_check(collect.disabled and collect.tooltip_text == COLLECT_REASON and _desc(collect) == COLLECT_REASON,
		"gate -- Collect with no proceeds is disabled and names the state",
		"disabled=%s tooltip='%s' desc='%s'" % [str(collect.disabled), collect.tooltip_text, _desc(collect)])

	# --- G. the status line ---------------------------------------------------
	_check(status.text == STATUS_DEFAULT and status.get_theme_color("font_color") == UIStyle.COLORS.text_secondary,
		"status -- a fresh open starts on the neutral sentence and the muted ink",
		"text='%s' colour=%s" % [status.text, str(status.get_theme_color("font_color"))])
	var live_value: int = int(status.get("accessibility_live")) if "accessibility_live" in status else -1
	_check(live_value == UIStyle.LIVE_POLITE,
		"status -- the result sentence is a polite live region (AT announces it)",
		"accessibility_live=%d want=%d" % [live_value, UIStyle.LIVE_POLITE])

	# --- E2. a no-match search names the query --------------------------------
	var edit: LineEdit = _node(panel, "SearchEdit") as LineEdit
	if edit != null:
		edit.text = "zzz"
		panel.refresh()
		await process_frame
		await process_frame
	var no_match: Node = results_box.get_node_or_null("ResultsEmpty") if results_box != null else null
	_check(no_match != null and _card_title(no_match) == "No matches" and _card_hint(no_match).contains("zzz"),
		"cards -- a search with no hits shows one No matches card naming the query",
		"title='%s' hint='%s'" % [_card_title(no_match), _card_hint(no_match)])
	if edit != null:
		edit.text = ""
		panel.refresh()
		await process_frame
	await _unmount(panel)

	# --- A2. the sell gate: bound items only ----------------------------------
	panel = await _mount("bounder")
	list_btn = _node(panel, "ListButton") as Button
	hint = _node(panel, "SellHint") as Label
	pick = _node(panel, "BagPick") as OptionButton
	_check(list_btn != null and list_btn.disabled and list_btn.tooltip_text == BOUND_REASON
			and _desc(list_btn) == BOUND_REASON,
		"gate -- a bag of only bound items disables List it and names the bound reason",
		"disabled=%s tooltip='%s'" % [str(list_btn.disabled) if list_btn else "<null>", list_btn.tooltip_text if list_btn else ""])
	_check(hint != null and hint.visible and hint.text == BOUND_REASON,
		"gate -- the bound reason is on screen too",
		"visible=%s text='%s'" % [str(hint.visible) if hint else "<null>", hint.text if hint else ""])
	_check(pick != null and pick.item_count == 1 and pick.is_item_disabled(0),
		"gate -- the bound item is listed in the picker but disabled",
		"count=%d disabled=%s" % [pick.item_count if pick else -1, str(pick.is_item_disabled(0)) if pick else "?"])
	await _unmount(panel)

	# --- B/C/F/G2. the trader: bound first, then three listable tokens --------
	panel = await _mount("trader")
	list_btn = _node(panel, "ListButton") as Button
	hint = _node(panel, "SellHint") as Label
	pick = _node(panel, "BagPick") as OptionButton
	qty = _node(panel, "QtyStepper") as QuantityStepper
	price = _node(panel, "PriceStepper") as QuantityStepper
	status = _node(panel, "MarketStatus") as Label
	_check(pick != null and pick.item_count == 2 and pick.is_item_disabled(0) and not pick.is_item_disabled(1),
		"picker -- lists the bound coin (disabled) and the free tokens (enabled)",
		"count=%d d0=%s d1=%s" % [pick.item_count if pick else -1, str(pick.is_item_disabled(0)) if pick else "?", str(pick.is_item_disabled(1)) if pick and pick.item_count > 1 else "?"])
	_check(pick != null and pick.selected == 1,
		"picker -- opens on the first LISTABLE item, not the bound row at index 0",
		"selected=%d" % (pick.selected if pick else -99))
	_check(list_btn != null and not list_btn.disabled and list_btn.tooltip_text == ""
			and _desc(list_btn) != BOUND_REASON and _desc(list_btn) != EMPTY_REASON,
		"gate -- a listable pick opens the gate and clears its reason",
		"disabled=%s tooltip='%s' desc='%s'" % [str(list_btn.disabled) if list_btn else "?", list_btn.tooltip_text if list_btn else "", _desc(list_btn)])
	_check(hint != null and not hint.visible,
		"gate -- the hint line hides while the form can work",
		"visible=%s" % str(hint.visible if hint else "?"))
	_check(qty != null and qty.max_value == 3,
		"qty -- the stepper's ceiling is the three tokens the bag holds",
		"max=%d" % (qty.max_value if qty else -1))
	# Picking the bound coin closes the gate and lowers the ceiling to its stack.
	if pick != null and qty != null:
		pick.select(0)
		pick.item_selected.emit(0)
		await process_frame
		qty.value = 5
		await process_frame
		_check(list_btn != null and list_btn.disabled and list_btn.tooltip_text == BOUND_REASON
				and hint != null and hint.visible and hint.text == BOUND_REASON,
			"gate -- picking the bound row closes the gate and shows the bound reason",
			"disabled=%s tooltip='%s' hint='%s'" % [str(list_btn.disabled) if list_btn else "?",
				list_btn.tooltip_text if list_btn else "", hint.text if hint else ""])
		var held_bound: int = int(_market.bag_list("trader")[0].get("held", 0))
		_check(held_bound >= 1 and qty.max_value == held_bound and qty.value <= held_bound,
			"qty -- a different pick lowers the ceiling to that stack and clamps the value",
			"held=%d max=%d value=%d" % [held_bound, qty.max_value, qty.value])
		pick.select(1)
		pick.item_selected.emit(1)
		await process_frame
		_check(list_btn != null and not list_btn.disabled and not hint.visible and qty.max_value == 3,
			"gate -- picking the free row re-opens the gate and restores the three-unit ceiling",
			"disabled=%s hint_visible=%s max=%d" % [str(list_btn.disabled) if list_btn else "?",
				str(hint.visible) if hint else "?", qty.max_value])

	# --- F2. list through the button ------------------------------------------
	if list_btn != null and price != null:
		qty.value = 3
		price.value = 25
		list_btn.pressed.emit()
		await process_frame
		await process_frame
		await process_frame
	var listings: Array = _market.search("")
	var post_id := str(listings[0].get("id", "")) if listings.size() > 0 else ""
	_check(listings.size() == 1 and int(listings[0].get("price", 0)) == 25 and int(listings[0].get("qty", 0)) == 3,
		"list -- the button lists the three tokens at 25 gold through the service",
		"rows=%d post='%s'" % [listings.size(), post_id])
	_check(status != null and status.text.contains("listed") and status.get_theme_color("font_color") == UIStyle.COLORS.success,
		"status -- the success sentence is shown in the success ink",
		"text='%s' colour=%s" % [status.text if status else "", str(status.get_theme_color("font_color")) if status else ""])
	_check(pick != null and pick.item_count == 1 and list_btn != null and list_btn.disabled
			and hint != null and hint.visible and hint.text == BOUND_REASON,
		"gate -- once only the bound coin is left the form closes itself with the bound reason",
		"pick_count=%d disabled=%s hint='%s'" % [pick.item_count if pick else -1,
			str(list_btn.disabled) if list_btn else "?", hint.text if hint else ""])
	var results_box2: Node = _node(panel, "Results")
	var mine_box2: Node = _node(panel, "MyPosts")
	_check(results_box2 != null and results_box2.get_child_count() == 1 and mine_box2 != null and mine_box2.get_child_count() == 1,
		"board -- one listing is drawn in For sale and one in Your listings",
		"results=%d mine=%d" % [results_box2.get_child_count() if results_box2 else -1, mine_box2.get_child_count() if mine_box2 else -1])
	var listing_row: Node = _node(panel, "Listing_%s" % post_id)
	var seller_label: Label = null
	var buyer_text := ""
	if listing_row != null:
		for child in listing_row.get_children():
			if child is Label:
				var words := str(child.text).split(" ")
				if words.size() > 0 and words[0] == "by":
					seller_label = child
				elif str(child.text).contains("x3"):
					buyer_text = str(child.text)
	_check(seller_label != null and seller_label.text == "by trader" and seller_label.tooltip_text == "Sold by trader",
		"row -- the seller column reads 'by <name>' with the full name on hover",
		"text='%s' tooltip='%s' item='%s'" % [seller_label.text if seller_label else "", seller_label.tooltip_text if seller_label else "", buyer_text])

	# --- G3. close and re-open: the old sentence must not greet the player ----
	panel.close()
	await process_frame
	panel.open("trader")
	await process_frame
	await process_frame
	status = _node(panel, "MarketStatus") as Label
	_check(status != null and status.text == STATUS_DEFAULT and status.get_theme_color("font_color") == UIStyle.COLORS.text_secondary,
		"status -- a re-open starts neutral again, not on the last green sentence",
		"text='%s' colour=%s" % [status.text if status else "", str(status.get_theme_color("font_color")) if status else ""])
	await _unmount(panel)

	if _layer != null:
		_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await process_frame
	_finish()
