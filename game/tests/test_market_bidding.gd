## Regression test: market bidding (round 109).
##
##   A. OFFERS ABOVE THE LISTING PRICE -- MarketService.place_offer takes a
##      buyer's offer only when it is strictly above the listing price; one
##      offer per bidder (a higher offer replaces it, a lower/equal one is
##      refused "bid_too_low"); the bidder must be able to pay ("no_gold");
##      the seller cannot bid on their own listing ("own_post").
##   B. THE SELLER ACCEPTS ONE OFFER -- accept_offer closes the listing, moves
##      the item to the winning bidder's bag, debits the offer amount from
##      their purse and credits the seller's proceeds; a bidder who can no
##      longer pay refuses "no_gold" and leaves the listing up; a second accept
##      is refused "gone"; the other offers are dropped.
##   C. OFFERS DROP WITH THE LISTING -- buy, cancel and expiry clear a
##      listing's offers; offers persist with the board across a restart.
##   D. CHAT VERBS -- /marketoffer, /marketoffers, /marketwithdraw and
##      /marketaccept drive the same doors through ChatService.
##
## Run: godot --headless --path . --script res://tests/test_market_bidding.gd

extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")

var _passed: int = 0
var _failed: int = 0
var _said: Array = []


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _check(cond: bool, ok_msg: String, fail_msg: String) -> void:
	if cond:
		_ok(ok_msg)
	else:
		_fail(fail_msg)


func _finish() -> void:
	print("--- MARKET BIDDING: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _bag(pid: String, inv_svc: Node) -> InventoryComponent:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	inv_svc.register_inventory(pid, bag)
	return bag


func _on_notified(_pid, n) -> void:
	if n is Dictionary:
		_said.append(str(n.get("message", "")))
	else:
		_said.append(str(n))


func _heard(needle: String) -> bool:
	for line in _said:
		if str(line).contains(needle):
			return true
	return false


func _run() -> void:
	var root_node := get_root()
	var ms = root_node.get_node_or_null("MarketService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	var ds = root_node.get_node_or_null("DataService")
	var chat = root_node.get_node_or_null("ChatService")
	var ns = root_node.get_node_or_null("NotificationService")
	if ms == null or inv_svc == null or ds == null or chat == null:
		_fail("an autoload is missing (MarketService/InventoryService/DataService/ChatService)")
		_finish()
		return
	ms.reset_for_test()
	_ok("autoloads present (MarketService, InventoryService, DataService, ChatService)")

	var seller := "bid_seller"
	var buyer := "bid_buyer"
	var alt := "bid_alt"
	var sbag := _bag(seller, inv_svc)
	var bbag := _bag(buyer, inv_svc)
	var abag := _bag(alt, inv_svc)
	var fitting = ds.get_item("item_brass_fitting")
	if fitting == null:
		_fail("fixture item item_brass_fitting missing from the catalog")
		_finish()
		return
	sbag.add_item(fitting, 6)
	inv_svc.modify_gold(buyer, 80)
	inv_svc.modify_gold(alt, 100)
	var balance = ds.get_market_balance()
	var ttl: int = int(balance.listing_hours) * 3600 if balance != null else 72 * 3600
	var t0: int = 1700000000
	ms.set_test_now(t0)

	var posted: Dictionary = ms.post(seller, "item_brass_fitting", 1, 40, "Seller One")
	var post_id := str(posted.get("post_id", ""))
	_check(bool(posted.get("ok", false)) and post_id != "",
		"seller lists one brass fitting at 40 gold (%s)" % post_id,
		"post returned %s" % str(posted))

	# --- A. offers above the listing price ------------------------------------
	var at_price: Dictionary = ms.place_offer(buyer, post_id, 40, "Buyer One")
	var below: Dictionary = ms.place_offer(buyer, post_id, 39, "Buyer One")
	_check(str(at_price.get("reason", "")) == "below_listing" and str(below.get("reason", "")) == "below_listing"
			and str(at_price.get("message", "")).contains("above the listing price") and ms.offers_for(post_id).is_empty(),
		"an offer at or below the 40 gold listing price is refused \"below_listing\" and records nothing",
		"at=%s below=%s offers=%s" % [str(at_price), str(below), str(ms.offers_for(post_id))])
	var own: Dictionary = ms.place_offer(seller, post_id, 50, "Seller One")
	_check(str(own.get("reason", "")) == "own_post" and ms.offers_for(post_id).is_empty(),
		"the seller cannot bid on their own listing (refused \"own_post\")",
		"seller offer: %s" % str(own))
	var bid1: Dictionary = ms.place_offer(buyer, post_id, 50, "Buyer One")
	var list1: Array = ms.offers_for(post_id)
	_check(bool(bid1.get("ok", false)) and list1.size() == 1 and int(list1[0].get("amount", 0)) == 50
			and str(list1[0].get("bidder_id", "")) == buyer and str(list1[0].get("bidder_name", "")) == "Buyer One",
		"buyer offers 50 gold above the 40 gold listing; offers_for names the bidder and amount",
		"offer=%s offers=%s" % [str(bid1), str(list1)])
	var bid2: Dictionary = ms.place_offer(alt, post_id, 45, "Alt Two")
	var list2: Array = ms.offers_for(post_id)
	_check(bool(bid2.get("ok", false)) and list2.size() == 2 and int(list2[0].get("amount", 0)) == 50
			and int(list2[1].get("amount", 0)) == 45,
		"a second buyer's 45 gold offer is accepted above the listing price; offers_for lists highest first (50, 45)",
		"second offer=%s offers=%s" % [str(bid2), str(list2)])
	var lower_own: Dictionary = ms.place_offer(alt, post_id, 42, "Alt Two")
	var equal_own: Dictionary = ms.place_offer(buyer, post_id, 50, "Buyer One")
	_check(str(lower_own.get("reason", "")) == "bid_too_low" and str(equal_own.get("reason", "")) == "bid_too_low",
		"a bidder cannot lower or repeat their own offer (refused \"bid_too_low\")",
		"lower=%s equal=%s" % [str(lower_own), str(equal_own)])
	var raised: Dictionary = ms.place_offer(buyer, post_id, 60, "Buyer One")
	var list3: Array = ms.offers_for(post_id)
	var buyer_rows := 0
	for row in list3:
		if str(row.get("bidder_id", "")) == buyer:
			buyer_rows += 1
	_check(bool(raised.get("ok", false)) and list3.size() == 2 and buyer_rows == 1
			and int(list3[0].get("amount", 0)) == 60 and str(list3[0].get("bidder_id", "")) == buyer,
		"raising an offer replaces that bidder's own offer (still 2 offers, buyer at 60)",
		"raised=%s offers=%s" % [str(raised), str(list3)])
	var poor: Dictionary = ms.place_offer(buyer, post_id, 90, "Buyer One")
	_check(str(poor.get("reason", "")) == "no_gold" and int(ms.offers_for(post_id)[0].get("amount", 0)) == 60,
		"an offer above the buyer's purse is refused \"no_gold\" and leaves the top offer at 60",
		"poor offer=%s offers=%s" % [str(poor), str(ms.offers_for(post_id))])

	# --- withdraw -------------------------------------------------------------
	var withdrew: Dictionary = ms.withdraw_offer(alt, post_id)
	var withdrew_again: Dictionary = ms.withdraw_offer(alt, post_id)
	var list4: Array = ms.offers_for(post_id)
	_check(bool(withdrew.get("ok", false)) and list4.size() == 1 and str(list4[0].get("bidder_id", "")) == buyer
			and str(withdrew_again.get("reason", "")) == "no_offer",
		"withdraw_offer removes the bidder's own offer; a second withdraw is refused \"no_offer\"",
		"withdraw=%s again=%s offers=%s" % [str(withdrew), str(withdrew_again), str(list4)])

	# --- B. the seller accepts one offer --------------------------------------
	var wrong_seller: Dictionary = ms.accept_offer(alt, post_id, buyer)
	var no_offer: Dictionary = ms.accept_offer(seller, post_id, "bid_nobody")
	_check(str(wrong_seller.get("reason", "")) == "not_yours" and str(no_offer.get("reason", "")) == "no_offer",
		"accept_offer is refused \"not_yours\" for a non-seller and \"no_offer\" for a buyer with no offer",
		"wrong_seller=%s no_offer=%s" % [str(wrong_seller), str(no_offer)])
	# The bidder's purse no longer covers the offer: refused, listing stays up.
	inv_svc.modify_gold(buyer, -30)
	var cannot_pay: Dictionary = ms.accept_offer(seller, post_id, buyer)
	_check(str(cannot_pay.get("reason", "")) == "no_gold" and ms.has_listing(post_id)
			and int(bbag.count_item("item_brass_fitting")) == 0 and int(inv_svc.get_gold(buyer)) == 50,
		"accept_offer with a bidder who can only pay 50 of 60 gold is refused \"no_gold\"; the listing stays up",
		"accept=%s listing=%s buyer bag=%d purse=%d" % [str(cannot_pay), str(ms.has_listing(post_id)),
			int(bbag.count_item("item_brass_fitting")), int(inv_svc.get_gold(buyer))])
	inv_svc.modify_gold(buyer, 30)
	var accepted_events: Array = []
	var on_accepted := func(sid, pid, bid, amount): accepted_events.append("%s:%s:%s:%d" % [str(sid), str(pid), str(bid), int(amount)])
	ms.offer_accepted.connect(on_accepted)
	var accepted: Dictionary = ms.accept_offer(seller, post_id, buyer)
	if ms.offer_accepted.is_connected(on_accepted):
		ms.offer_accepted.disconnect(on_accepted)
	_check(bool(accepted.get("ok", false)) and str(accepted.get("item_id", "")) == "item_brass_fitting"
			and int(accepted.get("amount", 0)) == 60 and str(accepted.get("bidder_id", "")) == buyer
			and accepted_events == ["%s:%s:%s:60" % [seller, post_id, buyer]],
		"the seller accepts the buyer's 60 gold offer; offer_accepted fired once with seller, post, bidder, amount",
		"accept=%s events=%s" % [str(accepted), str(accepted_events)])
	_check(not ms.has_listing(post_id) and ms.offers_for(post_id).is_empty()
			and int(bbag.count_item("item_brass_fitting")) == 1 and int(inv_svc.get_gold(buyer)) == 20
			and int(ms.proceeds_for(seller)) == 60 and int(inv_svc.get_gold(seller)) == 0,
		"the item is in the bidder's bag, 60 gold left their purse (20 left), the seller's 60 wait in proceeds",
		"listing=%s offers=%s bag=%d purse=%d proceeds=%d" % [str(ms.has_listing(post_id)), str(ms.offers_for(post_id)),
			int(bbag.count_item("item_brass_fitting")), int(inv_svc.get_gold(buyer)), int(ms.proceeds_for(seller))])
	var second_accept: Dictionary = ms.accept_offer(seller, post_id, buyer)
	_check(str(second_accept.get("reason", "")) == "gone" and int(bbag.count_item("item_brass_fitting")) == 1,
		"a second accept on the same listing is refused \"gone\" (one offer accepted, nothing duplicated)",
		"second accept=%s bag=%d" % [str(second_accept), int(bbag.count_item("item_brass_fitting"))])
	var collected: Dictionary = ms.collect_proceeds(seller)
	_check(bool(collected.get("ok", false)) and int(collected.get("amount", 0)) == 60 and int(inv_svc.get_gold(seller)) == 60,
		"the seller collects the accepted 60 gold through collect_proceeds",
		"collect=%s seller gold=%d" % [str(collected), int(inv_svc.get_gold(seller))])

	# --- C. offers drop with buy, cancel and expiry ---------------------------
	inv_svc.modify_gold(buyer, 100)
	var p_buy := str(ms.post(seller, "item_brass_fitting", 1, 50, "Seller One").get("post_id", ""))
	_check(bool(ms.place_offer(buyer, p_buy, 70, "Buyer One").get("ok", false)) and ms.offers_for(p_buy).size() == 1,
		"second listing carries a 70 gold offer", "offer on second listing failed")
	var bought_direct: Dictionary = ms.buy(alt, p_buy)
	_check(bool(bought_direct.get("ok", false)) and ms.offers_for(p_buy).is_empty() and not ms.has_listing(p_buy),
		"buying a listing outright drops its offers (offers_for empty)",
		"buy=%s offers=%s" % [str(bought_direct), str(ms.offers_for(p_buy))])
	var p_cancel := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	ms.place_offer(buyer, p_cancel, 35, "Buyer One")
	var cancelled: Dictionary = ms.cancel(seller, p_cancel)
	_check(bool(cancelled.get("ok", false)) and ms.offers_for(p_cancel).is_empty() and not ms.has_listing(p_cancel),
		"taking a listing down drops its offers", "cancel=%s offers=%s" % [str(cancelled), str(ms.offers_for(p_cancel))])
	var p_exp := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	ms.place_offer(buyer, p_exp, 35, "Buyer One")
	ms.advance_test_clock(ttl)
	_check(not ms.has_listing(p_exp) and ms.offers_for(p_exp).is_empty(),
		"an expired listing drops its offers too (listing gone, offers empty)",
		"expired listing still=%s offers=%s" % [str(ms.has_listing(p_exp)), str(ms.offers_for(p_exp))])

	# --- offers persist with the board across a restart -----------------------
	var p_save := str(ms.post(seller, "item_brass_fitting", 1, 25, "Seller One").get("post_id", ""))
	ms.place_offer(buyer, p_save, 35, "Buyer One")
	ms.place_offer(alt, p_save, 40, "Alt Two")
	var restart_script = load("res://core/services/market_service.gd")
	var restart = restart_script.new()
	restart.name = "MarketBidRestart"
	root_node.add_child(restart)
	restart.set_test_now(ms._test_now)
	var restarted: Array = restart.offers_for(p_save)
	_check(restarted.size() == 2 and str(restarted[0].get("bidder_id", "")) == alt and int(restarted[0].get("amount", 0)) == 40
			and str(restarted[1].get("bidder_id", "")) == buyer and int(restarted[1].get("amount", 0)) == 35,
		"offers persist with the market board: a restarted service reads both offers, highest first (40, 35)",
		"restarted offers=%s" % str(restarted))
	var restart_accept: Dictionary = restart.accept_offer(seller, p_save, alt)
	_check(bool(restart_accept.get("ok", false)) and int(restart_accept.get("amount", 0)) == 40
			and int(abag.count_item("item_brass_fitting")) == 2,
		"the restarted service accepts the persisted 40 gold offer into the bidder's bag",
		"restart accept=%s alt bag=%d" % [str(restart_accept), int(abag.count_item("item_brass_fitting"))])
	root_node.remove_child(restart)
	restart.free()

	# --- D. the chat verbs drive the same doors -------------------------------
	if ns != null:
		ns.notification_sent.connect(_on_notified)
	sbag.add_item(fitting, 2)
	inv_svc.modify_gold(alt, 100)
	var p_chat := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	_said.clear()
	var h1: bool = chat._handle_command(buyer, 9, "marketoffer %s 45" % p_chat, "")
	await process_frame
	var said_offer := _heard("[market] Offered 45 gold")
	var h2: bool = chat._handle_command(alt, 9, "marketoffer %s 55" % p_chat, "")
	await process_frame
	var h3: bool = chat._handle_command(seller, 9, "marketoffers %s" % p_chat, "")
	await process_frame
	var said_offers := _heard("55 g") and _heard("45 g")
	var h4: bool = chat._handle_command(alt, 9, "marketwithdraw %s" % p_chat, "")
	await process_frame
	var said_withdraw := _heard("Withdrew your offer")
	var h5: bool = chat._handle_command(seller, 9, "marketaccept %s %s" % [p_chat, buyer], "")
	await process_frame
	var said_accept := _heard("Accepted")
	_check(h1 and h2 and h3 and h4 and h5 and said_offer and said_offers and said_withdraw and said_accept,
		"/marketoffer, /marketoffers, /marketwithdraw and /marketaccept drive the service through ChatService",
		"handled=%s/%s/%s/%s/%s said offer=%s offers=%s withdraw=%s accept=%s" % [str(h1), str(h2), str(h3), str(h4), str(h5),
			str(said_offer), str(said_offers), str(said_withdraw), str(said_accept)])
	_check(not ms.has_listing(p_chat) and ms.offers_for(p_chat).is_empty()
			and int(bbag.count_item("item_brass_fitting")) == 2,
		"the chat accept closed the listing and moved the item to the buyer's bag",
		"listing=%s offers=%s buyer bag=%d" % [str(ms.has_listing(p_chat)), str(ms.offers_for(p_chat)), int(bbag.count_item("item_brass_fitting"))])
	if ns != null and ns.notification_sent.is_connected(_on_notified):
		ns.notification_sent.disconnect(_on_notified)

	# --- clean up -------------------------------------------------------------
	ms.reset_for_test()
	DictStore.new().set_kv("market:board", {})
	for pid in [seller, buyer, alt]:
		inv_svc.unregister_inventory(pid)
	_finish()
