## Regression test: market panel bid controls (round 110).
##
## The user's ask: "Market bids need a control in the market panel. A player
## should see the offers on a listing, make an offer and withdraw it there,
## without typing a chat verb."
##
##   A. A LISTING SHOWS ITS OFFERS.  Every For-sale entry carries an offer
##      summary ("No offers yet." -> "1 offer, top 60 g" -> "2 offers, top
##      70 g") and the offer list, highest first.
##   B. MAKE AN OFFER IN THE PANEL.  The Offer stepper's floor is the listing
##      price + 1; pressing Offer calls MarketService.place_offer (gold leaves
##      nothing at offer time, the service records the bid) and the status
##      line shows the service's own sentence.
##   C. WITHDRAW IN THE PANEL.  Withdraw is disabled (and says why) until the
##      player has an offer; pressing it calls MarketService.withdraw_offer and
##      the offer leaves the listing.
##   D. THE SELLER ACCEPTS IN THE PANEL.  "Your listings" shows the offers with
##      an Accept button per bid; pressing Accept calls accept_offer: the
##      listing closes, the bidder pays and receives the item, the seller's
##      proceeds hold the offer amount.
##   E. AN OWN LISTING IN "FOR SALE" OFFERS NO BID CONTROLS (you cannot bid on
##      your own listing; the service refuses "own_post").
##
## Run: godot --headless --path game --script res://tests/test_market_panel_bids.gd
extends SceneTree

const InvComp = preload("res://core/components/inventory_component.gd")
const PANEL_PATH := "res://ui/components/market_ui.gd"
const MIN_CHECKS: int = 18

var _pass: int = 0
var _fail: int = 0
var _market: Node = null
var _inv: Node = null
var _layer: CanvasLayer = null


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
		print("=== MARKET PANEL BIDS: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== MARKET PANEL BIDS: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== MARKET PANEL BIDS: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _bag(pid: String, gold: int, items: int, fitting) -> void:
	var bag = InvComp.new()
	bag.set_owner_id(pid)
	bag.set_gold(gold)
	if items > 0:
		bag.add_item(fitting.duplicate(), items)
	_inv.register_inventory(pid, bag)


func _gold(pid: String) -> int:
	var bag = _inv.get_inventory(pid)
	return int(bag.get_gold()) if bag != null and bag.has_method("get_gold") else -1


func _units(pid: String) -> int:
	var bag = _inv.get_inventory(pid)
	if bag == null:
		return 0
	var n := 0
	for item in bag.get_all_items():
		if item != null and str(item.id) == "item_brass_fitting":
			n += int(item.current_stack)
	return n


func _mount(pid: String) -> Node:
	var PanelScript = load(PANEL_PATH)
	var panel = PanelScript.new()
	panel.name = "MarketBidsPanel"
	_layer.add_child(panel)
	await process_frame
	panel.open_market(pid)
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


func _run() -> void:
	var root_node := get_root()
	_market = root_node.get_node_or_null("MarketService")
	_inv = root_node.get_node_or_null("InventoryService")
	var ds = root_node.get_node_or_null("DataService")
	if _market == null or _inv == null or ds == null:
		_check(false, "autoloads present (MarketService, InventoryService, DataService)")
		_finish()
		return
	_market.reset_for_test()
	var fitting = ds.get_item("item_brass_fitting")
	if fitting == null:
		_check(false, "fixture item item_brass_fitting exists")
		_finish()
		return
	var seller := "panel_seller"
	var buyer := "panel_buyer"
	var alt := "panel_alt"
	_bag(seller, 0, 3, fitting)
	_bag(buyer, 500, 0, fitting)
	_bag(alt, 500, 0, fitting)
	_layer = CanvasLayer.new()
	_layer.name = "MarketBidsLayer"
	root_node.add_child(_layer)
	await process_frame

	var posted: Dictionary = _market.post(seller, "item_brass_fitting", 2, 40, "Seller One")
	var post_id := str(posted.get("post_id", ""))
	_check(bool(posted.get("ok", false)) and post_id != "", "seller lists two brass fittings at 40 gold", post_id)

	# --- A/B/C. the buyer's panel -------------------------------------------
	var panel = await _mount(buyer)
	var summary: Label = _node(panel, "OfferSummary_%s" % post_id) as Label
	var stepper = _node(panel, "OfferStepper_%s" % post_id)
	var offer_btn: Button = _node(panel, "Offer_%s" % post_id) as Button
	var withdraw_btn: Button = _node(panel, "Withdraw_%s" % post_id) as Button
	_check(summary != null and summary.text == "No offers yet.",
		"a listing shows its offer summary (No offers yet.)",
		"text='%s'" % (summary.text if summary != null else "<missing>"))
	_check(stepper != null and offer_btn != null and withdraw_btn != null,
		"the buyer's listing carries an Offer stepper, an Offer button and a Withdraw button",
		"stepper=%s offer=%s withdraw=%s" % [str(stepper != null), str(offer_btn != null), str(withdraw_btn != null)])
	if stepper != null:
		_check(int(stepper.min_value) == 41 and int(stepper.value) == 41,
			"the offer stepper opens at listing price + 1 (41 gold) and cannot go lower",
			"min=%d value=%d" % [int(stepper.min_value), int(stepper.value)])
	_check(withdraw_btn != null and withdraw_btn.disabled \
			and withdraw_btn.tooltip_text == "You have no offer on this listing." \
			and _desc(withdraw_btn) == "You have no offer on this listing.",
		"Withdraw is disabled and names why before the player has an offer",
		"disabled=%s tip='%s'" % [str(withdraw_btn.disabled) if withdraw_btn else "?", withdraw_btn.tooltip_text if withdraw_btn else ""])

	# --- B. make an offer in the panel --------------------------------------
	if stepper != null and offer_btn != null:
		stepper.value = 60
		offer_btn.pressed.emit()
		await process_frame
		await process_frame
	var rows: Array = _market.offers_for(post_id)
	_check(rows.size() == 1 and str(rows[0].get("bidder_id", "")) == buyer and int(rows[0].get("amount", 0)) == 60,
		"pressing Offer records the buyer's 60 gold offer through MarketService",
		"offers=%s" % str(rows))
	_check(panel.status_line().contains("Offered 60 gold"),
		"the status line shows the service's own offer sentence",
		"status='%s'" % panel.status_line())
	check_buyer_after_offer(panel, post_id)
	await _unmount(panel)

	# --- C. withdraw in the panel -------------------------------------------
	panel = await _mount(buyer)
	var withdraw2: Button = _node(panel, "Withdraw_%s" % post_id) as Button
	_check(withdraw2 != null and not withdraw2.disabled, "Withdraw is live after the buyer has an offer")
	if withdraw2 != null:
		withdraw2.pressed.emit()
		await process_frame
		await process_frame
	_check(_market.offers_for(post_id).is_empty(),
		"pressing Withdraw removes the buyer's offer from the listing",
		"offers=%s" % str(_market.offers_for(post_id)))
	_check(panel.status_line().contains("Withdrew your offer"),
		"the status line shows the service's own withdraw sentence",
		"status='%s'" % panel.status_line())
	await _unmount(panel)

	# --- D. the seller sees the offers and accepts one in the panel ---------
	_market.place_offer(buyer, post_id, 50, "Buyer One")
	_market.place_offer(alt, post_id, 70, "Alt Two")
	panel = await _mount(buyer)
	var buyer_summary: Label = _node(panel, "OfferSummary_%s" % post_id) as Label
	var list: Node = _node(panel, "OfferList_%s" % post_id)
	var first_row: Node = _node(panel, "BidRow_%s_%s" % [post_id, alt])
	_check(buyer_summary != null and buyer_summary.text == "2 offers, top 70 g",
		"a buyer sees the offer count and top offer on the listing",
		"text='%s'" % (buyer_summary.text if buyer_summary != null else "<missing>"))
	_check(list != null and list.get_child_count() == 2 and first_row != null \
			and list.get_child(0) == first_row,
		"the offer list shows every offer, highest first",
		"rows=%d" % (list.get_child_count() if list != null else -1))
	_check(_node(panel, "Accept_%s_%s" % [post_id, alt]) == null,
		"a buyer's panel shows no Accept button (only the seller may accept)")
	await _unmount(panel)

	panel = await _mount(seller)
	var own_summary: Label = _node(panel, "OfferSummary_%s" % post_id) as Label
	var accept_btn: Button = _node(panel, "Accept_%s_%s" % [post_id, alt]) as Button
	_check(own_summary != null and own_summary.text == "2 offers, top 70 g",
		"the seller's own listing shows the same offer summary",
		"text='%s'" % (own_summary.text if own_summary != null else "<missing>"))
	_check(accept_btn != null, "each offer on the seller's listing carries an Accept button")
	if accept_btn != null:
		accept_btn.pressed.emit()
		await process_frame
		await process_frame
	_check(not _market.has_listing(post_id) and _gold(alt) == 430 and _units(alt) == 2,
		"Accepting Alt Two's 70 gold offer closes the listing, charges 70 gold and delivers both fittings",
		"listing=%s alt_gold=%d alt_units=%d" % [str(_market.has_listing(post_id)), _gold(alt), _units(alt)])
	_check(_gold(seller) == 0 and int(_market.proceeds_for(seller)) == 70,
		"the seller's 70 gold waits in proceeds (not paid directly)",
		"proceeds=%d" % int(_market.proceeds_for(seller)))
	_check(panel.status_line().contains("Accepted Alt Two's offer of 70 gold"),
		"the status line shows the service's own accept sentence",
		"status='%s'" % panel.status_line())
	await _unmount(panel)

	# --- E. an own listing in For sale offers no bid controls ---------------
	var second: Dictionary = _market.post(buyer, "item_brass_fitting", 1, 15, "Buyer One")
	var second_id := str(second.get("post_id", ""))
	if str(second.get("reason", "")) == "not_in_bag":
		# The buyer's bag is empty; buy one fitting back from the seller path
		# is not needed -- give the bag a fitting directly for this leg.
		var bag = _inv.get_inventory(buyer)
		if bag != null:
			bag.add_item(fitting.duplicate(), 1)
		second = _market.post(buyer, "item_brass_fitting", 1, 15, "Buyer One")
		second_id = str(second.get("post_id", ""))
	_check(bool(second.get("ok", false)) and second_id != "", "the buyer lists one fitting at 15 gold", second_id)
	panel = await _mount(buyer)
	_check(_node(panel, "OfferSummary_%s" % second_id) != null \
			and _node(panel, "Offer_%s" % second_id) == null \
			and _node(panel, "Withdraw_%s" % second_id) == null,
		"the buyer's own listing shows offers but no Offer/Withdraw controls",
		"offer=%s withdraw=%s" % [str(_node(panel, "Offer_%s" % second_id) != null),
			str(_node(panel, "Withdraw_%s" % second_id) != null)])
	await _unmount(panel)

	_layer.queue_free()
	_market.reset_for_test()
	_finish()


## After the Offer press the same panel (rebuilt) must show the bid and arm
## Withdraw; the stepper keeps the submitted amount, ready to raise it.
func check_buyer_after_offer(panel: Node, post_id: String) -> void:
	var summary: Label = _node(panel, "OfferSummary_%s" % post_id) as Label
	var withdraw_btn: Button = _node(panel, "Withdraw_%s" % post_id) as Button
	var list: Node = _node(panel, "OfferList_%s" % post_id)
	var stepper = _node(panel, "OfferStepper_%s" % post_id)
	_check(summary != null and summary.text == "1 offer, top 60 g",
		"after the press the listing reads 1 offer, top 60 g",
		"text='%s'" % (summary.text if summary != null else "<missing>"))
	_check(withdraw_btn != null and not withdraw_btn.disabled,
		"Withdraw arms as soon as the player has an offer on the listing",
		"disabled=%s" % (str(withdraw_btn.disabled) if withdraw_btn != null else "<missing>"))
	_check(list != null and list.get_child_count() == 1,
		"the offer list draws the player's own offer row",
		"rows=%d" % (list.get_child_count() if list != null else -1))
	_check(stepper != null and int(stepper.value) == 60,
		"the offer stepper keeps the submitted 60 gold amount for a raise",
		"value=%d" % (int(stepper.value) if stepper != null else -1))
