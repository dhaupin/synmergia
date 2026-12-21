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
## Every refusal names its cause in a code AND a sentence (the house shape every
## other service door here uses), so the panel never invents words and a test
## can grade both.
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

## post_id -> {id, seller_id, seller_name, item (Item.to_dict), qty, price,
## created}. The ITEM leaves the seller's bag and lives here, so no listing and
## no bag can hold the same units twice.
var _posts: Dictionary = {}
## seller_id -> gold a buyer has paid and the seller has not collected.
var _proceeds: Dictionary = {}
var _next_id: int = 1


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


## ---------- posting -------------------------------------------------------

## Take `qty` of `item_id` out of the seller's bag and hold it at `price`.
## Returns {ok, reason, message, post_id}.
func post(player_id: String, item_id: String, qty: int, price: int, seller_name: String = "") -> Dictionary:
	if player_id == "":
		return _no("no_player", "Nobody is holding that bag.")
	var inv = _inventory_of(player_id)
	if inv == null:
		return _no("no_purse", "You have no bag to sell from.")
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
	var record := {
		"id": post_id,
		"seller_id": player_id,
		"seller_name": seller_name.strip_edges() if seller_name.strip_edges() != "" else player_id,
		"item": held.to_dict(),
		"qty": qty,
		"price": price,
		"created": int(Time.get_unix_time_from_system()),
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
	_save_board()
	market_changed.emit()
	return {"ok": true, "reason": "", "message": "Took %s down." % str(item.display_name),
		"item_id": str(item.id)}


## ---------- proceeds ------------------------------------------------------

## Gold owed to a seller by sales already paid by their buyers.
func proceeds_for(player_id: String) -> int:
	return int(_proceeds.get(player_id, 0))


## Pay a seller their pending proceeds, exactly once.
func collect_proceeds(player_id: String) -> Dictionary:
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

## Listings whose item name (or id) contains `query`, case-insensitively. An
## empty query lists the whole board. Sorted by price, cheapest first, so the
## panel needs no sort of its own.
func search(query: String = "") -> Array:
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
		rows.append(_row(record, name_text, item_id, item))
	rows.sort_custom(func(a, b): return int(a["price"]) < int(b["price"]))
	return rows


## Every listing a player owns, newest first.
func my_posts(player_id: String) -> Array:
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
	return _posts.size()


func has_listing(post_id: String) -> bool:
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
	var row := {
		"id": str(record.get("id", "")),
		"seller_id": str(record.get("seller_id", "")),
		"seller_name": str(record.get("seller_name", "")),
		"item_id": item_id,
		"item_name": name_text,
		"qty": int(record.get("qty", 1)),
		"price": int(record.get("price", 0)),
		"created": int(record.get("created", 0)),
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
	_next_id = maxi(1, int(board.get("next_id", 1)))


func _save_board() -> void:
	var posts: Array = []
	for post_id in _posts.keys():
		posts.append(_posts[post_id])
	var store := DictStore.new()
	store.set_kv(_kv_key, {
		"posts": posts,
		"proceeds": _proceeds,
		"next_id": _next_id,
	})


## Test seam: forget everything without touching the store (a test that wants
## a clean board on a shared DictStore backend).
func reset_for_test() -> void:
	_posts = {}
	_proceeds = {}
	_next_id = 1
