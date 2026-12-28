## test_market_bid_panel.gd - the Market board's bid controls (T103-SYN-16HN6).
##
## The escrow and offer law lives in test_market_bidding; this gate grades the
## panel as the player meets it on a themed 1280x720 canvas:
##
##   A. THE BID FORM.  With another seller's listing up, the bid section shows:
##      a listing picker, a bid stepper whose floor is the listing price + 1
##      (and whose opening value clears a standing top offer by 1) and an Offer
##      button. The bid form is HIDDEN when the board has no other seller's
##      listing (empty board, or the viewer's own listings only), so the empty
##      board keeps its fit receipt.
##   B. PLACE A BID.  The Offer button places the offer through
##      MarketService.place_offer: the gold is held at once, the status line
##      says so, the listing draws a bid line ("1 bid so far, top 55 g") and a
##      Withdraw button for the viewer's own offer.
##   C. WITHDRAW REFUNDS.  The Withdraw button calls withdraw_offer: the held
##      gold returns, the bid line disappears and the status line reports it.
##   D. THE SELLER ACCEPTS FROM THE BOARD.  Opened as the seller, a listing of
##      their own draws one Accept row per offer ("<name> offers <n> g") and no
##      bid form; Accept calls accept_offer, closing the listing, moving the
##      item to the bidder's bag and leaving the bidder's held gold in the
##      seller's proceeds without a second debit.
##
## Run: godot --headless --path game --script res://tests/test_market_bid_panel.gd
extends SceneTree

const ITEM_PATH := "res://data/items/item_brass_fitting.tres"
const PANEL_PATH := "res://ui/components/market_ui.gd"
const SERVICE_PATH := "res://core/services/market_service.gd"
const INV_PATH := "res://core/services/inventory_service.gd"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const MIN_CHECKS: int = 12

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
		print("=== MARKET BID PANEL: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== MARKET BID PANEL: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== MARKET BID PANEL: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _bag(player_id: String, gold: int, units: int) -> Node:
	var Comp = load("res://core/components/inventory_component.gd")
	var bag = Comp.new()
	bag.set_owner_id(player_id)
	bag.set_gold(gold)
	if units > 0:
		bag.add_item(load(ITEM_PATH), units)
	_inv.register_inventory(player_id, bag)
	return bag


func _gold(player_id: String) -> int:
	return int(_inv.get_gold(player_id))


func _units(player_id: String) -> int:
	var bag = _inv.get_inventory(player_id)
	return int(bag.count_item("item_brass_fitting")) if bag != null else -1


func _node(panel: Node, node_name: String) -> Node:
	return panel.find_child(node_name, true, false)


func _text_of(node: Node) -> String:
	if node == null:
		return ""
	if "text" in node:
		return str(node.get("text"))
	for child in node.get_children():
		var found := _text_of(child)
		if found != "":
			return found
	return ""


func _run() -> void:
	await process_frame
	_market = root.get_node_or_null("MarketService")
	if _market == null:
		_market = load(SERVICE_PATH).new()
		_market.name = "MarketService"
		root.add_child(_market)
		await process_frame
	_inv = root.get_node_or_null("InventoryService")
	if _inv == null:
		_inv = load(INV_PATH).new()
		_inv.name = "InventoryService"
		root.add_child(_inv)
		await process_frame
	_check(_market != null and _inv != null,
		"the market and the purse service are up", "market=%s inv=%s" % [str(_market), str(_inv)])
	if _market == null or _inv == null:
		_finish()
		return
	DictStore.new().set_kv("market:board", {})
	_market.reset_for_test()
	_market.set_test_now(1700000000)

	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_layer = CanvasLayer.new()
	_layer.name = "MarketBidPanelLayer"
	root.add_child(_layer)
	await process_frame

	var seller := "bidui_seller"
	var buyer := "bidui_buyer"
	var alt := "bidui_alt"
	_bag(seller, 0, 3)
	_bag(buyer, 150, 0)
	_bag(alt, 120, 0)
	var posted: Dictionary = _market.post(seller, "item_brass_fitting", 1, 40, "Seller Ui")
	var post_id := str(posted.get("post_id", ""))
	_check(bool(posted.get("ok", false)) and post_id != "",
		"seller lists one fitting at 40 gold", "post=%s" % str(posted))

	# --- A. the bid form on a board with another seller's listing -------------
	var PanelScript = load(PANEL_PATH)
	var panel = PanelScript.new()
	panel.name = "MarketBidPanel"
	_layer.add_child(panel)
	await process_frame
	panel.open_market(buyer)
	await process_frame
	await process_frame
	await process_frame
	var section: Control = _node(panel, "BidSection") as Control
	var pick: OptionButton = _node(panel, "BidPostPick") as OptionButton
	var stepper = _node(panel, "BidStepper")
	var offer_btn: Button = _node(panel, "OfferButton") as Button
	_check(section != null and section.visible and pick != null and stepper != null and offer_btn != null,
		"bid form -- the bid section is shown with a listing picker, a bid stepper and an Offer button",
		"section=%s pick=%s stepper=%s offer=%s" % [str(section != null), str(pick != null), str(stepper != null), str(offer_btn != null)])
	if section == null or pick == null or stepper == null or offer_btn == null:
		_finish()
		return
	_check(pick.item_count == 1 and stepper.min_value == 41 and stepper.value == 41
			and offer_btn.custom_minimum_size.y >= 36.0 and pick.custom_minimum_size.y >= 36.0,
		"bid form -- the picker lists the 40 gold listing; the stepper floors at 41 gold (price + 1) and the controls meet the tap floor",
		"count=%d min=%d value=%d offer_h=%.0f pick_h=%.0f" % [pick.item_count, stepper.min_value, stepper.value,
			offer_btn.custom_minimum_size.y, pick.custom_minimum_size.y])
	_check(_node(panel, "Bids_%s" % post_id) == null,
		"bid form -- a listing with no offers draws no bid line", "bid line exists unexpectedly")

	# --- B. place a bid through the Offer button ------------------------------
	stepper.value = 55
	offer_btn.pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var offers_after_offer: Array = _market.offers_for(post_id)
	var bid_line: Control = _node(panel, "Bids_%s" % post_id) as Control
	var withdraw_btn: Button = _node(panel, "Withdraw_%s" % post_id) as Button
	var summary_id := ""
	if bid_line != null:
		for child in bid_line.get_children():
			if child is Label:
				summary_id += str(child.text) + " | "
	_check(offers_after_offer.size() == 1 and int(offers_after_offer[0].get("amount", 0)) == 55
			and str(offers_after_offer[0].get("bidder_id", "")) == buyer and _gold(buyer) == 95
			and panel.status_line().contains("Offered 55 gold"),
		"offer -- the Offer button places a 55 gold bid through the service: gold held at once (150 -> 95) and the status names it",
		"offers=%s buyer gold=%d status='%s'" % [str(offers_after_offer), _gold(buyer), panel.status_line()])
	_check(bid_line != null and summary_id.contains("top 55 g") and withdraw_btn != null,
		"offer -- the listing draws its bid line (top 55 g) and a Withdraw button for the viewer's own offer",
		"bid_line=%s labels='%s' withdraw=%s" % [str(bid_line != null), summary_id, str(withdraw_btn != null)])

	# --- C. withdraw refunds the held gold ------------------------------------
	if withdraw_btn != null:
		withdraw_btn.pressed.emit()
		await process_frame
		await process_frame
		await process_frame
	_check(_market.offers_for(post_id).is_empty() and _gold(buyer) == 150
			and panel.status_line().contains("Withdrew") and _node(panel, "Bids_%s" % post_id) == null,
		"withdraw -- the Withdraw button refunds the held 55 gold (95 -> 150), clears the bid line and reports it",
		"offers=%s buyer gold=%d status='%s'" % [str(_market.offers_for(post_id)), _gold(buyer), panel.status_line()])

	# Put a fresh 50 gold offer on the board for the seller-side legs.
	stepper = _node(panel, "BidStepper")
	if stepper != null:
		stepper.value = 50
	offer_btn = _node(panel, "OfferButton") as Button
	if offer_btn != null:
		offer_btn.pressed.emit()
		await process_frame
		await process_frame
		await process_frame
	_check(_market.offers_for(post_id).size() == 1 and int(_market.offers_for(post_id)[0].get("amount", 0)) == 50
			and _gold(buyer) == 100,
		"offer -- a second bid of 50 gold through the panel is held (150 -> 100)",
		"offers=%s buyer gold=%d" % [str(_market.offers_for(post_id)), _gold(buyer)])

	# --- D. the seller accepts from the board ----------------------------------
	panel.open_market(seller)
	await process_frame
	await process_frame
	await process_frame
	section = _node(panel, "BidSection") as Control
	var offer_row: Control = _node(panel, "Offer_%s_%s" % [post_id, buyer]) as Control
	var accept_btn: Button = _node(panel, "AcceptOffer_%s_%s" % [post_id, buyer]) as Button
	_check(section != null and not section.visible,
		"seller view -- the bid form is hidden when the board carries only the viewer's own listing",
		"section_visible=%s" % str(section.visible if section != null else "<null>"))
	_check(offer_row != null and accept_btn != null and _text_of(offer_row).contains("bidui_buyer")
			and _text_of(offer_row).contains("50 g"),
		"seller view -- the listing draws one offer row naming the bidder and the 50 gold offer, with an Accept button",
		"row=%s text='%s' accept=%s" % [str(offer_row != null), _text_of(offer_row), str(accept_btn != null)])
	var buyer_units_before := _units(buyer)
	var buyer_gold_before := _gold(buyer)
	if accept_btn != null:
		accept_btn.pressed.emit()
		await process_frame
		await process_frame
		await process_frame
	_check(not _market.has_listing(post_id) and _market.offers_for(post_id).is_empty()
			and _units(buyer) == buyer_units_before + 1 and _gold(buyer) == buyer_gold_before
			and int(_market.proceeds_for(seller)) == 50 and panel.status_line().contains("Accepted"),
		"seller view -- Accept closes the listing, moves the item to the bidder's bag, keeps the held 50 gold (no second debit) in proceeds and reports it",
		"listing=%s units %d -> %d buyer gold %d -> %d proceeds=%d status='%s'" % [str(_market.has_listing(post_id)),
			buyer_units_before, _units(buyer), buyer_gold_before, _gold(buyer), int(_market.proceeds_for(seller)), panel.status_line()])

	# --- the bid form hides again once no other seller has a listing ----------
	panel.open_market(buyer)
	await process_frame
	await process_frame
	section = _node(panel, "BidSection") as Control
	_check(section != null and not section.visible and _node(panel, "Offer_%s_%s" % [post_id, buyer]) == null,
		"empty board -- with no listing left the bid form is hidden again",
		"section_visible=%s" % str(section.visible if section != null else "<null>"))

	# --- clean up -------------------------------------------------------------
	if panel != null:
		panel.queue_free()
		await process_frame
	if _layer != null:
		_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await process_frame
	_market.reset_for_test()
	DictStore.new().set_kv("market:board", {})
	for pid in [seller, buyer, alt]:
		_inv.unregister_inventory(pid)
	_finish()
