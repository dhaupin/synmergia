## Regression test: market bidding with escrow gold (T104-SYN-5NR9H, from T100).
##
##   A. OFFERS ABOVE THE LISTING PRICE, WITH GOLD HELD ON THE OFFER -- a bid
##      above the listing price debits the offer amount from the bidder's purse
##      at once (escrow); one offer per bidder; a higher offer replaces the
##      bidder's own and debits only the difference; lower/equal is refused
##      "bid_too_low"; the seller cannot bid on their own listing ("own_post");
##      an offer above the purse is refused "no_gold" and holds nothing.
##   B. WITHDRAW REFUNDS -- withdrawing an offer returns its held gold; a
##      second withdraw is refused "no_offer".
##   C. THE SELLER ACCEPTS ONE OFFER -- accept_offer moves the held gold into
##      the seller's proceeds (no second debit), puts the item in the bidder's
##      bag, refunds every losing bidder's escrow and emits offer_accepted once;
##      a bidder whose bag is missing refuses "no_purse" and the listing, offer
##      and held gold all stay put; a second accept is refused "gone".
##   D. EVERY LISTING ENDING REFUNDS ESCROW -- buying outright, cancelling and
##      expiry return held gold to every bidder; the held offers persist with
##      the board and a restarted service accepts one without a second debit.
##   E. CHAT VERBS -- /marketoffer, /marketoffers, /marketwithdraw and
##      /marketaccept drive the same escrow doors through ChatService.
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


func _gold(inv_svc: Node, pid: String) -> int:
	return int(inv_svc.get_gold(pid))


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
	DictStore.new().set_kv("market:board", {})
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
	sbag.add_item(fitting, 12)
	inv_svc.modify_gold(buyer, 100)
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

	# --- A. offers above the listing price, escrow held at offer time ---------
	var at_price: Dictionary = ms.place_offer(buyer, post_id, 40, "Buyer One")
	var below: Dictionary = ms.place_offer(buyer, post_id, 39, "Buyer One")
	_check(str(at_price.get("reason", "")) == "below_listing" and str(below.get("reason", "")) == "below_listing"
			and str(at_price.get("message", "")).contains("above the listing price") and ms.offers_for(post_id).is_empty()
			and _gold(inv_svc, buyer) == 100,
		"an offer at or below the 40 gold listing price is refused \"below_listing\", records nothing and holds no gold",
		"at=%s below=%s gold=%d offers=%s" % [str(at_price), str(below), _gold(inv_svc, buyer), str(ms.offers_for(post_id))])
	var own: Dictionary = ms.place_offer(seller, post_id, 50, "Seller One")
	_check(str(own.get("reason", "")) == "own_post" and ms.offers_for(post_id).is_empty(),
		"the seller cannot bid on their own listing (refused \"own_post\")",
		"seller offer: %s" % str(own))
	var bid1: Dictionary = ms.place_offer(buyer, post_id, 50, "Buyer One")
	var list1: Array = ms.offers_for(post_id)
	_check(bool(bid1.get("ok", false)) and list1.size() == 1 and int(list1[0].get("amount", 0)) == 50
			and str(list1[0].get("bidder_id", "")) == buyer and str(list1[0].get("bidder_name", "")) == "Buyer One"
			and bool(list1[0].get("escrow", false)) and _gold(inv_svc, buyer) == 50
			and int(bid1.get("held", -1)) == 50,
		"buyer offers 50 gold; the 50 gold is held at once (100 -> 50) and the offer is marked escrow",
		"offer=%s offers=%s gold=%d" % [str(bid1), str(list1), _gold(inv_svc, buyer)])
	var bid2: Dictionary = ms.place_offer(alt, post_id, 45, "Alt Two")
	var list2: Array = ms.offers_for(post_id)
	_check(bool(bid2.get("ok", false)) and list2.size() == 2 and int(list2[0].get("amount", 0)) == 50
			and int(list2[1].get("amount", 0)) == 45 and _gold(inv_svc, alt) == 55,
		"a second buyer's 45 gold offer is accepted and held (100 -> 55); offers_for lists highest first (50, 45)",
		"second offer=%s offers=%s alt gold=%d" % [str(bid2), str(list2), _gold(inv_svc, alt)])
	var lower_own: Dictionary = ms.place_offer(alt, post_id, 42, "Alt Two")
	var equal_own: Dictionary = ms.place_offer(buyer, post_id, 50, "Buyer One")
	_check(str(lower_own.get("reason", "")) == "bid_too_low" and str(equal_own.get("reason", "")) == "bid_too_low"
			and _gold(inv_svc, buyer) == 50 and _gold(inv_svc, alt) == 55,
		"a bidder cannot lower or repeat their own offer (refused \"bid_too_low\", no gold moves)",
		"lower=%s equal=%s buyer gold=%d alt gold=%d" % [str(lower_own), str(equal_own), _gold(inv_svc, buyer), _gold(inv_svc, alt)])
	var raised: Dictionary = ms.place_offer(buyer, post_id, 60, "Buyer One")
	var list3: Array = ms.offers_for(post_id)
	var buyer_rows := 0
	for row in list3:
		if str(row.get("bidder_id", "")) == buyer:
			buyer_rows += 1
	_check(bool(raised.get("ok", false)) and list3.size() == 2 and buyer_rows == 1
			and int(list3[0].get("amount", 0)) == 60 and str(list3[0].get("bidder_id", "")) == buyer
			and _gold(inv_svc, buyer) == 40 and int(raised.get("held", -1)) == 10,
		"raising an offer replaces that bidder's own and holds only the 10 gold difference (50 -> 40)",
		"raised=%s offers=%s buyer gold=%d" % [str(raised), str(list3), _gold(inv_svc, buyer)])
	var poor: Dictionary = ms.place_offer(buyer, post_id, 150, "Buyer One")
	_check(str(poor.get("reason", "")) == "no_gold" and int(ms.offers_for(post_id)[0].get("amount", 0)) == 60
			and _gold(inv_svc, buyer) == 40,
		"an offer whose new hold is above the buyer's purse is refused \"no_gold\" and moves no gold",
		"poor offer=%s offers=%s buyer gold=%d" % [str(poor), str(ms.offers_for(post_id)), _gold(inv_svc, buyer)])

	# --- B. withdraw refunds the held gold ------------------------------------
	var withdrew: Dictionary = ms.withdraw_offer(alt, post_id)
	var withdrew_again: Dictionary = ms.withdraw_offer(alt, post_id)
	var list4: Array = ms.offers_for(post_id)
	_check(bool(withdrew.get("ok", false)) and int(withdrew.get("refunded", -1)) == 45 and _gold(inv_svc, alt) == 100
			and list4.size() == 1 and str(list4[0].get("bidder_id", "")) == buyer
			and str(withdrew_again.get("reason", "")) == "no_offer" and _gold(inv_svc, buyer) == 40,
		"withdraw_offer removes the bidder's own offer, refunds its 45 gold (55 -> 100) and a second withdraw is refused \"no_offer\"",
		"withdraw=%s again=%s offers=%s alt gold=%d" % [str(withdrew), str(withdrew_again), str(list4), _gold(inv_svc, alt)])

	# --- C. the seller accepts one offer; losers are refunded ------------------
	var alt_again: Dictionary = ms.place_offer(alt, post_id, 50, "Alt Two")
	_check(bool(alt_again.get("ok", false)) and _gold(inv_svc, alt) == 50 and ms.offers_for(post_id).size() == 2,
		"alt bids again at 50 gold, held (100 -> 50); the listing carries two offers (buyer 60, alt 50)",
		"alt offer=%s alt gold=%d offers=%s" % [str(alt_again), _gold(inv_svc, alt), str(ms.offers_for(post_id))])
	var wrong_seller: Dictionary = ms.accept_offer(alt, post_id, buyer)
	var no_offer: Dictionary = ms.accept_offer(seller, post_id, "bid_nobody")
	_check(str(wrong_seller.get("reason", "")) == "not_yours" and str(no_offer.get("reason", "")) == "no_offer",
		"accept_offer is refused \"not_yours\" for a non-seller and \"no_offer\" for a buyer with no offer",
		"wrong_seller=%s no_offer=%s" % [str(wrong_seller), str(no_offer)])
	# The winning bidder's bag goes missing: refused by name, escrow stays held.
	var buyer_gold_held := _gold(inv_svc, buyer)
	inv_svc.unregister_inventory(buyer)
	var no_purse_accept: Dictionary = ms.accept_offer(seller, post_id, buyer)
	_check(str(no_purse_accept.get("reason", "")) == "no_purse" and ms.has_listing(post_id)
			and ms.offers_for(post_id).size() == 2 and _gold(inv_svc, alt) == 50,
		"accept_offer with a missing bidder bag is refused \"no_purse\"; the listing, both offers and both escrows stay put",
		"accept=%s listing=%s offers=%d alt=%d" % [str(no_purse_accept), str(ms.has_listing(post_id)),
			ms.offers_for(post_id).size(), _gold(inv_svc, alt)])
	inv_svc.register_inventory(buyer, bbag)
	_check(_gold(inv_svc, buyer) == buyer_gold_held,
		"the refused accept did not release or double-debit the buyer's held 60 gold",
		"buyer gold %d, held %d" % [_gold(inv_svc, buyer), buyer_gold_held])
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
			and int(bbag.count_item("item_brass_fitting")) == 1 and _gold(inv_svc, buyer) == 40
			and _gold(inv_svc, alt) == 100 and int(ms.proceeds_for(seller)) == 60 and _gold(inv_svc, seller) == 0,
		"the item is in the buyer's bag; the buyer is not charged twice (40 left), the losing alt bidder is refunded (50 -> 100), the seller's 60 wait in proceeds",
		"listing=%s offers=%s bag=%d buyer=%d alt=%d proceeds=%d" % [str(ms.has_listing(post_id)), str(ms.offers_for(post_id)),
			int(bbag.count_item("item_brass_fitting")), _gold(inv_svc, buyer), _gold(inv_svc, alt), int(ms.proceeds_for(seller))])
	var second_accept: Dictionary = ms.accept_offer(seller, post_id, buyer)
	_check(str(second_accept.get("reason", "")) == "gone" and int(bbag.count_item("item_brass_fitting")) == 1
			and _gold(inv_svc, buyer) == 40,
		"a second accept on the same listing is refused \"gone\" (one offer accepted, nothing duplicated or debited)",
		"second accept=%s bag=%d buyer gold=%d" % [str(second_accept), int(bbag.count_item("item_brass_fitting")), _gold(inv_svc, buyer)])
	var collected: Dictionary = ms.collect_proceeds(seller)
	_check(bool(collected.get("ok", false)) and int(collected.get("amount", 0)) == 60 and _gold(inv_svc, seller) == 60,
		"the seller collects the accepted 60 gold through collect_proceeds",
		"collect=%s seller gold=%d" % [str(collected), _gold(inv_svc, seller)])

	# --- D. every listing ending refunds escrow --------------------------------
	inv_svc.modify_gold(buyer, 100)   # buyer: 40 -> 140
	inv_svc.modify_gold(alt, 100)     # alt: 100 -> 200
	var p_buy := str(ms.post(seller, "item_brass_fitting", 1, 50, "Seller One").get("post_id", ""))
	var buy_bid: Dictionary = ms.place_offer(buyer, p_buy, 70, "Buyer One")
	var buy_alt_bid: Dictionary = ms.place_offer(alt, p_buy, 55, "Alt Two")
	var held_for_buy: bool = bool(buy_bid.get("ok", false)) and bool(buy_alt_bid.get("ok", false)) \
		and _gold(inv_svc, buyer) == 70 and _gold(inv_svc, alt) == 145 and ms.offers_for(p_buy).size() == 2
	var bought_direct: Dictionary = ms.buy(alt, p_buy)
	_check(held_for_buy and bool(bought_direct.get("ok", false)) and ms.offers_for(p_buy).is_empty()
			and not ms.has_listing(p_buy) and _gold(inv_svc, buyer) == 140 and _gold(inv_svc, alt) == 150,
		"buying a listing outright refunds every held offer: buyer gets 70 back (70 -> 140) and the buying alt bidder gets 55 back (95 -> 150)",
		"held=%s buy=%s buyer=%d alt=%d offers=%s" % [str(held_for_buy), str(bought_direct), _gold(inv_svc, buyer), _gold(inv_svc, alt), str(ms.offers_for(p_buy))])
	var p_cancel := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	var cancel_bid: Dictionary = ms.place_offer(buyer, p_cancel, 35, "Buyer One")
	var held_cancel: bool = bool(cancel_bid.get("ok", false)) and _gold(inv_svc, buyer) == 105
	var cancelled: Dictionary = ms.cancel(seller, p_cancel)
	_check(held_cancel and bool(cancelled.get("ok", false)) and ms.offers_for(p_cancel).is_empty()
			and not ms.has_listing(p_cancel) and _gold(inv_svc, buyer) == 140,
		"taking a listing down refunds held offer gold (buyer 105 -> 140) and drops the offers",
		"held=%s cancel=%s buyer gold=%d offers=%s" % [str(held_cancel), str(cancelled), _gold(inv_svc, buyer), str(ms.offers_for(p_cancel))])
	var p_exp := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	var exp_bid: Dictionary = ms.place_offer(buyer, p_exp, 35, "Buyer One")
	var held_exp: bool = bool(exp_bid.get("ok", false)) and _gold(inv_svc, buyer) == 105
	ms.advance_test_clock(ttl)
	_check(held_exp and not ms.has_listing(p_exp) and ms.offers_for(p_exp).is_empty()
			and _gold(inv_svc, buyer) == 140,
		"an expired listing refunds held offer gold (buyer 105 -> 140) and drops its offers",
		"held=%s listing=%s buyer gold=%d offers=%s" % [str(held_exp), str(ms.has_listing(p_exp)), _gold(inv_svc, buyer), str(ms.offers_for(p_exp))])

	# --- held offers persist with the board and a restart accepts one ---------
	var p_save := str(ms.post(seller, "item_brass_fitting", 1, 25, "Seller One").get("post_id", ""))
	var save_bid: Dictionary = ms.place_offer(buyer, p_save, 35, "Buyer One")
	var save_alt_bid: Dictionary = ms.place_offer(alt, p_save, 40, "Alt Two")
	var held_save: bool = bool(save_bid.get("ok", false)) and bool(save_alt_bid.get("ok", false)) \
		and _gold(inv_svc, buyer) == 105 and _gold(inv_svc, alt) == 110
	var restart_script = load("res://core/services/market_service.gd")
	var restart = restart_script.new()
	restart.name = "MarketBidRestart"
	root_node.add_child(restart)
	restart.set_test_now(ms._test_now)
	var restarted: Array = restart.offers_for(p_save)
	_check(held_save and restarted.size() == 2 and str(restarted[0].get("bidder_id", "")) == alt
			and int(restarted[0].get("amount", 0)) == 40 and bool(restarted[0].get("escrow", false))
			and str(restarted[1].get("bidder_id", "")) == buyer and int(restarted[1].get("amount", 0)) == 35,
		"offers and their escrow flags persist with the market board: a restarted service reads both offers, highest first (40, 35)",
		"restarted offers=%s" % str(restarted))
	var alt_units_before_restart_accept := int(abag.count_item("item_brass_fitting"))
	var proceeds_before_restart_accept := int(restart.proceeds_for(seller))
	var restart_accept: Dictionary = restart.accept_offer(seller, p_save, alt)
	_check(bool(restart_accept.get("ok", false)) and int(restart_accept.get("amount", 0)) == 40
			and _gold(inv_svc, alt) == 110 and _gold(inv_svc, buyer) == 140
			and int(abag.count_item("item_brass_fitting")) == alt_units_before_restart_accept + 1
			and int(restart.proceeds_for(seller)) == proceeds_before_restart_accept + 40,
		"the restarted service accepts the held 40 gold offer without a second debit; the losing buyer is refunded (105 -> 140)",
		"restart accept=%s alt gold=%d buyer gold=%d alt bag %d -> %d proceeds %d -> %d" % [str(restart_accept),
			_gold(inv_svc, alt), _gold(inv_svc, buyer), alt_units_before_restart_accept, int(abag.count_item("item_brass_fitting")),
			proceeds_before_restart_accept, int(restart.proceeds_for(seller))])
	root_node.remove_child(restart)
	restart.free()

	# --- E. the chat verbs drive the same escrow doors -------------------------
	if ns != null:
		ns.notification_sent.connect(_on_notified)
	var p_chat := str(ms.post(seller, "item_brass_fitting", 1, 30, "Seller One").get("post_id", ""))
	var buyer_gold_before_chat := _gold(inv_svc, buyer)
	var alt_gold_before_chat := _gold(inv_svc, alt)
	var buyer_bag_before_chat := int(bbag.count_item("item_brass_fitting"))
	_said.clear()
	var h1: bool = chat._handle_command(buyer, 9, "marketoffer %s 45" % p_chat, "")
	await process_frame
	var said_offer := _heard("[market] Offered 45 gold") and _gold(inv_svc, buyer) == buyer_gold_before_chat - 45
	var h2: bool = chat._handle_command(alt, 9, "marketoffer %s 55" % p_chat, "")
	await process_frame
	var said_alt_offer := _gold(inv_svc, alt) == alt_gold_before_chat - 55
	var h3: bool = chat._handle_command(seller, 9, "marketoffers %s" % p_chat, "")
	await process_frame
	var said_offers := _heard("55 g") and _heard("45 g")
	var h4: bool = chat._handle_command(alt, 9, "marketwithdraw %s" % p_chat, "")
	await process_frame
	var said_withdraw := _heard("Withdrew your offer") and _gold(inv_svc, alt) == alt_gold_before_chat
	var h5: bool = chat._handle_command(seller, 9, "marketaccept %s %s" % [p_chat, buyer], "")
	await process_frame
	var said_accept := _heard("Accepted")
	var buyer_bag_now := int(bbag.count_item("item_brass_fitting"))
	var chat_ok: bool = h1 and h2 and h3 and h4 and h5 and said_offer and said_alt_offer and said_offers and said_withdraw and said_accept
	_check(chat_ok,
		"/marketoffer, /marketoffers, /marketwithdraw and /marketaccept drive the escrow doors through ChatService",
		"handled=%s/%s/%s/%s/%s said offer=%s alt_hold=%s offers=%s withdraw_refund=%s accept=%s" % [str(h1), str(h2), str(h3), str(h4), str(h5),
			str(said_offer), str(said_alt_offer), str(said_offers), str(said_withdraw), str(said_accept)])
	_check(not ms.has_listing(p_chat) and ms.offers_for(p_chat).is_empty()
			and buyer_bag_now == buyer_bag_before_chat + 1 and _gold(inv_svc, buyer) == buyer_gold_before_chat - 45
			and _gold(inv_svc, alt) == alt_gold_before_chat and int(ms.proceeds_for(seller)) == 95,
		"the chat accept closed the listing, moved the item to the buyer's bag without a second debit, refunded the other bidder and credited 45 gold proceeds (50 from the direct sale + 45 = 95)",
		"listing=%s offers=%s buyer gold=%d alt gold=%d proceeds=%d" % [str(ms.has_listing(p_chat)), str(ms.offers_for(p_chat)),
			_gold(inv_svc, buyer), _gold(inv_svc, alt), int(ms.proceeds_for(seller))])
	if ns != null and ns.notification_sent.is_connected(_on_notified):
		ns.notification_sent.disconnect(_on_notified)

	# --- clean up -------------------------------------------------------------
	ms.reset_for_test()
	DictStore.new().set_kv("market:board", {})
	for pid in [seller, buyer, alt]:
		inv_svc.unregister_inventory(pid)
	_finish()
