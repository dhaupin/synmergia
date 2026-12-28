## MarketService - the player-driven market (the PRD's pillar 2: "players set
## prices").
##
## The gap this closes: the world had a vendor (prices the DESIGNER set) and a
## trade window (two players standing together, live) and nothing between. A
## player with a spare sword had no way to offer it to a stranger who was not at
## that spot, and no way to ask a price of their own. This is the board between
## them.
##
## THE RAILS, not a second set:
##  * the stock is an ITEM that has LEFT the seller's bag -- it is held here as
##    the Item's own serialized form, so nothing is duplicated (a cancel or a
##    lost listing returns the exact item, and a listing that disappears takes
##    its item with it);
##  * gold is the ONE purse (`InventoryService.modify_gold`, which is
##    InventoryComponent's own add_gold/remove_gold). No second ledger exists;
##  * the board persists through the same DictStore every other service rides
##    (`InventoryService`, `TradeService`, `TitleService` all use it), under the
##    one key `market:board`, so a restart does not lose a listing.
##
## PROCEEDS: a sale does not push gold into a seller who is offline. The buyer
## pays at once (the gold leaves their purse), the seller's share is recorded as
## PENDING, and `collect_proceeds` pays it exactly once when the seller opens the
## panel. That is the honest law for a player who is not there to be paid.
##
## EVERY REFUSAL names its cause in a code AND a sentence (the house shape every
## other service door here uses), so the panel never invents words and a test
## can grade both.
##
## ROUND 108 (the thin-market gaps named in labs/mvp-status.md):
##  * CATEGORY BROWSE -- `search(query, category)` narrows the board to one
##    `Item.item_category` (enum value; -1 = every category), so a shopper
##    looking for a weapon does not page past forty herbs;
##  * LISTING EXPIRY -- a listing is a timed offer. `post` stamps
##    `expires_at = now + listing_hours * 3600` from the market balance record
##    (`data/balance/market_balance.tres`); every door first expires what is due
##    (`_expire_due`), which takes the listing down, tries to return the held
##    item to the seller's bag, and parks it in `_returns` (persisted with the
##    board) when the seller is offline or their bag is full -- then
##    `collect_returns` hands it back. No listing and no item can be lost.
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const Item = preload("res://core/schemas/item.gd")

## The one store key. The whole board is one record: a post and its item can
## never be written on either side of a crash.
const _kv_key := "market:board"

## A listing is a price in gold, so it obeys the currency's own floor: a free
## listing (0) would be a gift with a fee-less trade window's problems, and the
## cap stops a typo from holding the board for 999 million.
const MIN_PRICE: int = 1
const MAX_PRICE: int = 1000000
const MAX_LISTINGS_PER_PLAYER: int = 20

signal market_changed()
## A listing ran out its listing_hours and left the board: (seller_id, post_id).
signal listing_expired(seller_id: String, post_id: String)
## Round 109: a seller accepted one buyer's offer on a listing.
signal offer_accepted(seller_id: String, post_id: String, bidder_id: String, amount: int)

## post_id -> {id, seller_id, seller_name, item (Item.to_dict), qty, price,
## created, expires_at}. The ITEM leaves the seller's bag and lives here, so no
## listing and no bag can hold the same units twice.
var _posts: Dictionary = {}
## seller_id -> gold a buyer has paid and the seller has not collected.
var _proceeds: Dictionary = {}
## seller_id -> Array of {item (Item.to_dict), qty, seller_name, price}: expired
## listings whose held item could not be returned at expiry (seller offline or
## bag full). Persisted with the board so a restart never eats the item.
var _returns: Dictionary = {}
## Round 109: post_id -> [{bidder_id, bidder_name, amount, at}] -- offers
## (bids) above the listing price. One offer per bidder (a higher offer
## replaces it); the seller accepts ONE offer through `accept_offer`, which
## closes the listing and drops the rest. Persisted with the board.
var _offers: Dictionary = {}
var _next_id: int = 1
## Test seam: a non-negative value pins `_now()` (Unix seconds) for expiry legs.
var _test_now: int = -1


func _ready() -> void:
	_load_board()
	GameLog.info("MarketService: Ready (%d listings)" % _posts.size())


## ---------- services (script-mode-safe: never a bare autoload identifier) ---

func _root() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root if tree != null else null


func _inventory_service() -> Node:
	var r := _root()
	return r.get_node_or_null(NodePath("InventoryService")) if r != null else null


func _inventory_of(player_id: String):
	var svc := _inventory_service()
	if svc == null or player_id == "":
		return null
	return svc.get_inventory(player_id) if svc.has_method("get_inventory") else null


func _purse(player_id: String) -> int:
	var svc := _inventory_service()
	if svc == null or not svc.has_method("get_gold"):
		return 0
	return int(svc.get_gold(player_id))


func _move_gold(player_id: String, amount: int) -> bool:
	var svc := _inventory_service()
	if svc == null or not svc.has_method("modify_gold"):
		return false
	return bool(svc.modify_gold(player_id, amount))


## The market balance record (listing_hours); null when it is missing/invalid.
func _market_balance():
	var r := _root()
	var ds: Node = r.get_node_or_null(NodePath("DataService")) if r != null else null
	if ds == null or not ds.has_method("get_market_balance"):
		return null
	return ds.get_market_balance()


## The board's clock in Unix seconds; `set_test_now` pins it for a receipt.
func _now() -> int:
	if _test_now >= 0:
		return _test_now
	return int(Time.get_unix_time_from_system())


## Test seam: pin the board clock to `unix_now` seconds.
func set_test_now(unix_now: int) -> void:
	_test_now = unix_now


## Test seam: move the pinned clock forward `seconds`.
func advance_test_clock(seconds: int) -> void:
	if _test_now < 0:
		_test_now = int(Time.get_unix_time_from_system())
	_test_now += seconds


## ---------- expiry --------------------------------------------------------

## Take down every listing whose `expires_at` has passed. The held item goes
## back to the seller's bag when it can; otherwise it is parked in `_returns`
## for `collect_returns`. Returns how many listings expired.
func _expire_due(now: int) -> int:
	var due: Array = []
	for post_id in _posts.keys():
		var record: Dictionary = _posts[post_id]
		var expires_at := int(record.get("expires_at", 0))
		if expires_at > 0 and expires_at <= now:
			due.append(post_id)
	if due.is_empty():
		return 0
	for post_id in due:
		var record: Dictionary = _posts[post_id]
		var seller_id := str(record.get("seller_id", ""))
		_posts.erase(post_id)
		_refund_offers(post_id)
		_return_or_hold(seller_id, record)
		listing_expired.emit(seller_id, str(post_id))
	_save_board()
	market_changed.emit()
	return due.size()


## Every door's first step: expire what is due against the board clock.
func _refresh_clock() -> void:
	_expire_due(_now())


## Hand an expired listing's held item back to the seller's bag, or park it.
func _return_or_hold(seller_id: String, record: Dictionary) -> bool:
	var inv = _inventory_of(seller_id)
	var item = _item_from(record)
	var qty: int = maxi(1, int(record.get("qty", 1)))
	if inv != null and item != null and inv.can_add(item, qty) and inv.add_item(item, qty):
		return true
	var held: Array = _returns.get(seller_id, [])
	held.append({
		"item": record.get("item", {}),
		"qty": qty,
		"seller_name": str(record.get("seller_name", "")),
		"price": int(record.get("price", 0)),
	})
	_returns[seller_id] = held
	return false


## The expired-listing items still parked for a seller (not yet back in a bag).
func pending_returns(player_id: String) -> Array:
	_refresh_clock()
	return (_returns.get(player_id, []) as Array).duplicate(true)


## Hand every parked expired-listing item back into the seller's bag. Items
## that still do not fit stay parked (and the sentence says so).
func collect_returns(player_id: String) -> Dictionary:
	_refresh_clock()
	var held: Array = _returns.get(player_id, [])
	if held.is_empty():
		return _no("nothing", "You have no expired listings waiting to come back.")
	var inv = _inventory_of(player_id)
	if inv == null:
		return _no("no_purse", "You have no bag to take them back into.")
	var left: Array = []
	var returned := 0
	var full_name := ""
	for entry in held:
		var raw: Variant = entry.get("item", {})
		var item = Item.from_dict(raw as Dictionary) if raw is Dictionary and not (raw as Dictionary).is_empty() else null
		var qty: int = maxi(1, int(entry.get("qty", 1)))
		if item != null:
			item.current_stack = qty
		if item != null and inv.can_add(item, qty) and inv.add_item(item, qty):
			returned += 1
		else:
			left.append(entry)
			if full_name == "" and item != null:
				full_name = str(item.display_name)
	if left.is_empty():
		_returns.erase(player_id)
	else:
		_returns[player_id] = left
	_save_board()
	market_changed.emit()
	if returned == 0:
		return _no("bag_full", "%s would not fit back in your bag." % full_name)
	var msg := "Took %d expired listing(s) back into your bag." % returned
	if not left.is_empty():
		msg += " %d still wait for room." % left.size()
	return {"ok": true, "reason": "", "message": msg, "count": returned}


## ---------- posting -------------------------------------------------------

## Take `qty` of `item_id` out of the seller's bag and hold it at `price`.
## Returns {ok, reason, message, post_id}.
func post(player_id: String, item_id: String, qty: int, price: int, seller_name: String = "") -> Dictionary:
	_refresh_clock()
	if player_id == "":
		return _no("no_player", "Nobody is holding that bag.")
	var inv = _inventory_of(player_id)
	if inv == null:
		return _no("no_purse", "You have no bag to sell from.")
	var balance = _market_balance()
	if balance == null:
		return _no("no_balance", "The market clock is not set, so listing is closed.")
	if price < MIN_PRICE or price > MAX_PRICE:
		return _no("bad_price", "A price must be between %d and %d gold." % [MIN_PRICE, MAX_PRICE])
	if qty <= 0:
		return _no("bad_qty", "A listing must offer at least one item.")
	if item_id == "":
		return _no("no_item", "No item was chosen to sell.")
	var carried: int = inv.count_item(item_id)
	if carried < qty:
		return _no("not_in_bag", "You are carrying %d of that item, not %d." % [carried, qty])
	if _listings_by(player_id) >= MAX_LISTINGS_PER_PLAYER:
		return _no("too_many", "You already have %d listings up; take one down first." % MAX_LISTINGS_PER_PLAYER)
	var slot: int = inv.find_item(item_id)
	if slot < 0:
		return _no("not_in_bag", "That item is not in your bag.")
	var bag_item = inv.get_item(slot)
	if bag_item == null:
		return _no("not_in_bag", "That item is not in your bag.")
	if bool(bag_item.soulbound) or bool(bag_item.is_bound):
		return _no("bound", "%s is bound to you and cannot be sold." % str(bag_item.display_name))
	# The HELD copy is taken BEFORE the bag is touched: a partial take mutates
	# the bag's own stack, so a copy made afterwards would hold the remainder.
	var held = Item.from_dict(bag_item.to_dict())
	held.current_stack = qty
	var removed = inv.remove_item(slot, qty)
	if removed == null:
		return _no("not_in_bag", "That item is not in your bag.")
	var post_id := "market_%d" % _next_id
	_next_id += 1
	var created: int = _now()
	var record := {
		"id": post_id,
		"seller_id": player_id,
		"seller_name": seller_name.strip_edges() if seller_name.strip_edges() != "" else player_id,
		"item": held.to_dict(),
		"qty": qty,
		"price": price,
		"created": created,
		"expires_at": created + int(balance.listing_hours) * 3600,
	}
	_posts[post_id] = record
	_save_board()
	market_changed.emit()
	return {
		"ok": true,
		"reason": "",
		"message": "%s listed for %d gold." % [str(held.display_name), price],
		"post_id": post_id,
		"item_id": item_id,
		"price": price,
	}


## ---------- buying --------------------------------------------------------

## Buy a listing. Gold leaves the buyer once; the seller's share is PENDING.
## Returns {ok, reason, message, item_id, item_name, price}.
func buy(buyer_id: String, post_id: String) -> Dictionary:
	_refresh_clock()
	if buyer_id == "":
		return _no("no_player", "Nobody is buying.")
	var record: Dictionary = _posts.get(post_id, {})
	if record.is_empty():
		return _no("gone", "That listing is gone.")
	var seller_id := str(record.get("seller_id", ""))
	if seller_id == buyer_id:
		return _no("own_post", "That is your own listing; take it down instead.")
	var price := int(record.get("price", 0))
	var purse := _purse(buyer_id)
	if purse < price:
		return _no("no_gold", "You need %d gold (you have %d)." % [price, purse])
	var inv = _inventory_of(buyer_id)
	if inv == null:
		return _no("no_purse", "You have no bag to receive it.")
	var item = _item_from(record)
	if item == null:
		return _no("bad_record", "That listing's item could not be read. (bad record)")
	if not inv.can_add(item, int(record.get("qty", 1))):
		return _no("bag_full", "%s would not fit in your bag." % str(item.display_name))
	# Debit, grant, and refund anything that fails in between: the books never
	# hold the gold without handing over the item.
	if not _move_gold(buyer_id, -price):
		return _no("no_gold", "The purse refused the debit; the purchase stays closed.")
	if not inv.add_item(item, int(record.get("qty", 1))):
		_move_gold(buyer_id, price)
		return _no("bag_full", "%s would not fit in your bag." % str(item.display_name))
	_posts.erase(post_id)
	_refund_offers(post_id)
	_proceeds[seller_id] = int(_proceeds.get(seller_id, 0)) + price
	_save_board()
	market_changed.emit()
	return {
		"ok": true,
		"reason": "",
		"message": "Bought %s for %d gold." % [str(item.display_name), price],
		"item_id": str(item.id),
		"item_name": str(item.display_name),
		"price": price,
	}


## ---------- cancelling ----------------------------------------------------

## Take a listing back. The held item returns to the seller's bag.
func cancel(player_id: String, post_id: String) -> Dictionary:
	_refresh_clock()
	var record: Dictionary = _posts.get(post_id, {})
	if record.is_empty():
		return _no("gone", "That listing is gone.")
	if str(record.get("seller_id", "")) != player_id:
		return _no("not_yours", "That listing belongs to someone else.")
	var inv = _inventory_of(player_id)
	if inv == null:
		return _no("no_purse", "You have no bag to take it back into.")
	var item = _item_from(record)
	if item == null:
		return _no("bad_record", "That listing's item could not be read. (bad record)")
	if not inv.can_add(item, int(record.get("qty", 1))):
		return _no("bag_full", "%s would not fit back in your bag." % str(item.display_name))
	if not inv.add_item(item, int(record.get("qty", 1))):
		return _no("bag_full", "%s would not fit back in your bag." % str(item.display_name))
	_posts.erase(post_id)
	_refund_offers(post_id)
	_save_board()
	market_changed.emit()
	return {"ok": true, "reason": "", "message": "Took %s down." % str(item.display_name),
		"item_id": str(item.id)}


## ---------- offers (bids, round 109; escrow T104-SYN-5NR9H) ----------------

## Refund one bidder's held offer gold through the one purse.
func _refund_escrow(bidder_id: String, amount: int) -> bool:
	if bidder_id == "" or amount <= 0:
		return false
	if not _move_gold(bidder_id, amount):
		GameLog.warn("MarketService: could not refund %d gold escrow to %s" % [amount, bidder_id])
		return false
	return true


## Refund and drop every offer on a post, except `keep_bidder_id` when given
## (the winning bidder of an accepted offer already paid into proceeds).
## Escrow-marked offers return their held gold; legacy offers (saved before
## escrow existed) hold nothing and are only dropped.
func _refund_offers(post_id: String, keep_bidder_id: String = "") -> void:
	var list: Array = _offers.get(post_id, [])
	for entry in list:
		if not (entry is Dictionary):
			continue
		if keep_bidder_id != "" and str(entry.get("bidder_id", "")) == keep_bidder_id:
			continue
		if bool(entry.get("escrow", false)):
			_refund_escrow(str(entry.get("bidder_id", "")), int(entry.get("amount", 0)))
	_offers.erase(post_id)


## Make an offer above the listing price. One offer per bidder: a higher
## offer replaces the bidder's own; a lower or equal one is refused
## "bid_too_low". The offer amount is HELD AT OFFER TIME: the bidder's purse
## is debited now (a raised offer debits only the difference), and the held
## gold returns when the offer is withdrawn, loses to an accepted offer, or
## the listing is bought outright, cancelled or expires. The seller's accept
## moves the held gold into proceeds and the item into the bidder's bag.
## Offers saved before escrow (`escrow` false/absent) keep the old
## pay-at-accept path. Returns {ok, reason, message, post_id, amount}.
func place_offer(bidder_id: String, post_id: String, amount: int, bidder_name: String = "") -> Dictionary:
	_refresh_clock()
	if bidder_id == "":
		return _no("no_player", "Nobody is making that offer.")
	var record: Dictionary = _posts.get(post_id, {})
	if record.is_empty():
		return _no("gone", "That listing is gone.")
	var seller_id := str(record.get("seller_id", ""))
	if seller_id == bidder_id:
		return _no("own_post", "You cannot bid on your own listing.")
	var price := int(record.get("price", 0))
	if amount <= price:
		return _no("below_listing", "An offer must be above the listing price (%d gold)." % price)
	var list: Array = _offers.get(post_id, [])
	var existing_index := -1
	for i in range(list.size()):
		if str(list[i].get("bidder_id", "")) == bidder_id:
			existing_index = i
			break
	if existing_index >= 0 and amount <= int(list[existing_index].get("amount", 0)):
		return _no("bid_too_low", "Your offer is already %d gold; make a higher one."
			% int(list[existing_index].get("amount", 0)))
	# A raised offer already holds its old amount; only the difference is new.
	var already_held := 0
	if existing_index >= 0 and bool(list[existing_index].get("escrow", false)):
		already_held = int(list[existing_index].get("amount", 0))
	var need := amount - already_held
	var purse := _purse(bidder_id)
	if purse < need:
		return _no("no_gold", "You need %d gold to hold that offer (you have %d)." % [need, purse])
	if need > 0 and not _move_gold(bidder_id, -need):
		return _no("no_gold", "Your purse refused to hold the %d gold offer." % need)
	var shown := bidder_name.strip_edges()
	if shown == "":
		shown = bidder_id
	var entry := {"bidder_id": bidder_id, "bidder_name": shown, "amount": amount, "at": _now(), "escrow": true}
	if existing_index >= 0:
		list[existing_index] = entry
	else:
		list.append(entry)
	_offers[post_id] = list
	_save_board()
	market_changed.emit()
	var item_name := str(record.get("item", {}).get("display_name", "item"))
	return {"ok": true, "reason": "", "post_id": post_id, "amount": amount, "held": need,
		"message": "Offered %d gold for %s." % [amount, item_name]}


## Every offer on a listing, highest first (copies). [] when none or gone.
func offers_for(post_id: String) -> Array:
	_refresh_clock()
	var list: Array = (_offers.get(post_id, []) as Array).duplicate(true)
	list.sort_custom(func(a, b): return int(a.get("amount", 0)) > int(b.get("amount", 0)))
	return list


## Take your own offer off a listing; held offer gold is refunded.
func withdraw_offer(bidder_id: String, post_id: String) -> Dictionary:
	_refresh_clock()
	if not _posts.has(post_id):
		return _no("gone", "That listing is gone.")
	var list: Array = _offers.get(post_id, [])
	var kept: Array = []
	var removed := false
	var refunded := 0
	for entry in list:
		if str(entry.get("bidder_id", "")) == bidder_id and not removed:
			removed = true
			if bool(entry.get("escrow", false)):
				var held := int(entry.get("amount", 0))
				if _refund_escrow(bidder_id, held):
					refunded = held
			continue
		kept.append(entry)
	if not removed:
		return _no("no_offer", "You have no offer on that listing.")
	if kept.is_empty():
		_offers.erase(post_id)
	else:
		_offers[post_id] = kept
	_save_board()
	market_changed.emit()
	return {"ok": true, "reason": "", "post_id": post_id, "refunded": refunded,
		"message": "Withdrew your offer on that listing."}


## The seller accepts ONE offer: the listing closes, the held offer gold moves
## into the seller's proceeds, the item goes to the bidder's bag and every
## other bidder's held gold is refunded. A bidder whose bag cannot take the
## item refuses by name and the listing, offers and held gold all stay as they
## were. A legacy offer (saved without escrow) keeps the old pay-at-accept
## path: the bidder's purse is checked and debited now.
func accept_offer(seller_id: String, post_id: String, bidder_id: String) -> Dictionary:
	_refresh_clock()
	var record: Dictionary = _posts.get(post_id, {})
	if record.is_empty():
		return _no("gone", "That listing is gone.")
	if str(record.get("seller_id", "")) != seller_id:
		return _no("not_yours", "That listing belongs to someone else.")
	var list: Array = _offers.get(post_id, [])
	var offer: Dictionary = {}
	for entry in list:
		if str(entry.get("bidder_id", "")) == bidder_id:
			offer = entry
			break
	if offer.is_empty():
		return _no("no_offer", "That buyer has no offer on this listing.")
	var amount := int(offer.get("amount", 0))
	var escrowed := bool(offer.get("escrow", false))
	if not escrowed:
		var purse := _purse(bidder_id)
		if purse < amount:
			return _no("no_gold", "The buyer can only pay %d of %d gold." % [purse, amount])
	var inv = _inventory_of(bidder_id)
	if inv == null:
		return _no("no_purse", "The buyer has no bag to receive it.")
	var item = _item_from(record)
	if item == null:
		return _no("bad_record", "That listing's item could not be read. (bad record)")
	var qty: int = maxi(1, int(record.get("qty", 1)))
	if not inv.can_add(item, qty):
		return _no("bag_full", "%s would not fit in the buyer's bag." % str(item.display_name))
	if not escrowed:
		if not _move_gold(bidder_id, -amount):
			return _no("no_gold", "The buyer's purse refused the debit.")
	if not inv.add_item(item, qty):
		if not escrowed:
			_move_gold(bidder_id, amount)
		return _no("bag_full", "%s would not fit in the buyer's bag." % str(item.display_name))
	_posts.erase(post_id)
	# The winner's held gold becomes the seller's proceeds; losers are refunded.
	_refund_offers(post_id, bidder_id)
	_proceeds[seller_id] = int(_proceeds.get(seller_id, 0)) + amount
	_save_board()
	market_changed.emit()
	offer_accepted.emit(seller_id, post_id, bidder_id, amount)
	var bidder_name := str(offer.get("bidder_name", bidder_id))
	return {"ok": true, "reason": "", "post_id": post_id, "bidder_id": bidder_id,
		"item_id": str(item.id), "item_name": str(item.display_name), "amount": amount,
		"message": "Accepted %s's offer of %d gold for %s." % [bidder_name, amount, str(item.display_name)]}


## ---------- proceeds ------------------------------------------------------

## Gold owed to a seller by sales already paid by their buyers.
func proceeds_for(player_id: String) -> int:
	return int(_proceeds.get(player_id, 0))


## Pay a seller their pending proceeds, exactly once.
func collect_proceeds(player_id: String) -> Dictionary:
	_refresh_clock()
	var amount := proceeds_for(player_id)
	if amount <= 0:
		return _no("nothing", "You have no market proceeds waiting.")
	if not _move_gold(player_id, amount):
		return _no("no_purse", "You have no purse to be paid into.")
	_proceeds.erase(player_id)
	_save_board()
	market_changed.emit()
	return {"ok": true, "reason": "", "amount": amount,
		"message": "Collected %d gold in market proceeds." % amount}


## ---------- reading -------------------------------------------------------

## Listings whose item name (or id) contains `query`, case-insensitively, and
## whose `Item.item_category` equals `category` when `category` is 0 or more
## (-1 lists every category). An empty query lists the whole board. Sorted by
## price, cheapest first, so the panel needs no sort of its own.
func search(query: String = "", category: int = -1) -> Array:
	_refresh_clock()
	var needle := query.strip_edges().to_lower()
	var rows: Array = []
	for post_id in _posts.keys():
		var record: Dictionary = _posts[post_id]
		var item = _item_from(record)
		var name_text := str(record.get("item", {}).get("display_name", ""))
		var item_id := str(record.get("item", {}).get("id", ""))
		if needle != "" and not name_text.to_lower().contains(needle) \
				and not item_id.to_lower().contains(needle):
			continue
		if category >= 0 and (item == null or int(item.item_category) != category):
			continue
		rows.append(_row(record, name_text, item_id, item))
	rows.sort_custom(func(a, b): return int(a["price"]) < int(b["price"]))
	return rows


## Every listing a player owns, newest first.
func my_posts(player_id: String) -> Array:
	_refresh_clock()
	var rows: Array = []
	for post_id in _posts.keys():
		var record: Dictionary = _posts[post_id]
		if str(record.get("seller_id", "")) != player_id:
			continue
		var name_text := str(record.get("item", {}).get("display_name", ""))
		var item_id := str(record.get("item", {}).get("id", ""))
		rows.append(_row(record, name_text, item_id, _item_from(record)))
	rows.sort_custom(func(a, b): return int(a["created"]) > int(b["created"]))
	return rows


func listing_count() -> int:
	_refresh_clock()
	return _posts.size()


func has_listing(post_id: String) -> bool:
	_refresh_clock()
	return _posts.has(post_id)


## The panel's bag picker: what a player can offer right now, one row per item
## id (units summed across stacks), with the name and the units held.
func bag_list(player_id: String) -> Array:
	var inv = _inventory_of(player_id)
	if inv == null:
		return []
	# ONE ROW PER ITEM, and `held` is the WHOLE bag's count. An item that sits
	# in two slots (a split stack) used to add the second slot's units to
	# `seen` and never to the row, so the sell form capped Qty at the first
	# stack's size.
	var row_of: Dictionary = {}  # item id -> index in `out`
	var out: Array = []
	for item in inv.get_all_items():
		if item == null:
			continue
		var key := str(item.id)
		var stack: int = maxi(1, int(item.current_stack))
		if row_of.has(key):
			var idx: int = int(row_of[key])
			out[idx]["held"] = int(out[idx]["held"]) + stack
			continue
		row_of[key] = out.size()
		out.append({
			"item_id": key,
			"name": str(item.display_name),
			"held": stack,
			"sell_price": int(item.sell_price),
			"bound": bool(item.soulbound) or bool(item.is_bound),
		})
	return out


func _row(record: Dictionary, name_text: String, item_id: String, item) -> Dictionary:
	var expires_at := int(record.get("expires_at", 0))
	var offers: Array = _offers.get(str(record.get("id", "")), [])
	var top_offer := 0
	for entry in offers:
		top_offer = maxi(top_offer, int(entry.get("amount", 0)))
	var row := {
		"id": str(record.get("id", "")),
		"seller_id": str(record.get("seller_id", "")),
		"seller_name": str(record.get("seller_name", "")),
		"item_id": item_id,
		"item_name": name_text,
		"qty": int(record.get("qty", 1)),
		"price": int(record.get("price", 0)),
		"created": int(record.get("created", 0)),
		"expires_at": expires_at,
		"expires_in_sec": maxi(0, expires_at - _now()) if expires_at > 0 else 0,
		"offer_count": offers.size(),
		"top_offer": top_offer,
	}
	if item != null:
		row["rarity"] = int(item.rarity)
		row["category"] = int(item.item_category)
	return row


## Rebuild the HELD item from the record. A fresh instance every call, so two
## readers (the list and the buy) can never share one mutable Item.
func _item_from(record: Dictionary):
	var raw: Variant = record.get("item", {})
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return null
	var item = Item.from_dict(raw as Dictionary)
	item.current_stack = maxi(1, int(record.get("qty", 1)))
	return item


func _listings_by(player_id: String) -> int:
	var n := 0
	for post_id in _posts.keys():
		if str(_posts[post_id].get("seller_id", "")) == player_id:
			n += 1
	return n


func _no(code: String, message: String) -> Dictionary:
	return {"ok": false, "reason": code, "message": message}


## ---------- persistence ---------------------------------------------------

func _load_board() -> void:
	_posts = {}
	_proceeds = {}
	_returns = {}
	_offers = {}
	_next_id = 1
	var store := DictStore.new()
	var raw: Variant = store.get_kv(_kv_key)
	if not (raw is Dictionary):
		return
	var board: Dictionary = raw
	for record in board.get("posts", []):
		if not (record is Dictionary):
			continue
		var post_id := str(record.get("id", ""))
		if post_id == "":
			continue
		_posts[post_id] = record
	var saved_proceeds: Variant = board.get("proceeds", {})
	if saved_proceeds is Dictionary:
		for seller_id in saved_proceeds.keys():
			_proceeds[str(seller_id)] = int(saved_proceeds[seller_id])
	var saved_returns: Variant = board.get("returns", {})
	if saved_returns is Dictionary:
		for seller_id in saved_returns.keys():
			var rows: Variant = saved_returns[seller_id]
			if rows is Array:
				_returns[str(seller_id)] = (rows as Array).duplicate(true)
	var saved_offers: Variant = board.get("offers", {})
	if saved_offers is Dictionary:
		for post_id in saved_offers.keys():
			if not _posts.has(str(post_id)):
				continue
			var offer_rows: Variant = saved_offers[post_id]
			if offer_rows is Array:
				_offers[str(post_id)] = (offer_rows as Array).duplicate(true)
	_next_id = maxi(1, int(board.get("next_id", 1)))


func _save_board() -> void:
	var posts: Array = []
	for post_id in _posts.keys():
		posts.append(_posts[post_id])
	var store := DictStore.new()
	store.set_kv(_kv_key, {
		"posts": posts,
		"proceeds": _proceeds,
		"returns": _returns,
		"offers": _offers,
		"next_id": _next_id,
	})


## Test seam: forget everything without touching the store (a test that wants
## a clean board on a shared DictStore backend).
func reset_for_test() -> void:
	_posts = {}
	_proceeds = {}
	_returns = {}
	_offers = {}
	_next_id = 1
	_test_now = -1
