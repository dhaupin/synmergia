## VendorService - Handles all NPC vendor buy/sell transactions.
##
## Players buy items from vendors and sell items back.
## Pricing: buy = item.buy_price * sell_multiplier * price_multiplier * location_mod
##           sell = item.sell_price * buy_multiplier * location_mod
##
## Stock is tracked in-memory per offering instance. Limited-stock vendors
## track remaining qty per item. Unlimited vendors skip tracking.
##
## Restock: triggered when player closes shop (restock_trigger == "close").
## Location modifiers come from NPCData.location_type.
extends Node

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

func _faction_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FactionManager")) if tree and tree.root else null

## Singleton instance
static var _instance = null
static func singleton():
	if _instance == null:
		_instance = load("res://core/services/vendor_service.gd").new()
		# No _ready() call: this script defines none (the old call crashed
		# every ShopUI open with "Nonexistent function '_ready'") and the
		# node is not in the tree, so _ready would not fire anyway. Stock
		# state is lazily built in ensure_stock().
		_instance._load_state()
	return _instance

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const _kv_prefix := "vendor:"

## The named store this service's rows live in (T0G0F9-SYN-GKV0M).
## A vendor's once-claimed row is the record that a one-time purchase or
## reward was taken; losing it re-arms the claim.
## The unnamed "default" store is plain memory on a memory backend, so a row
## written there died with the client process -- the bag/vault defect one round
## over.
const STORE_NAME: String = "trade_history"

const Item = preload("res://core/schemas/item.gd")
const NPCOffering = preload("res://core/schemas/npc_offering.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const NPCDataSchema = preload("res://core/schemas/npc_data.gd")
const VendorBalanceData = preload("res://core/schemas/vendor_balance_data.gd")

## In-memory stock: offering_id -> {item_id -> qty}
var _stock: Dictionary = {}

## Buyback items: player_id -> [{item, qty, price}]
## Temporarily held items the player can buy back immediately after selling.
var _buyback: Dictionary = {}

## One-time quartermaster claims: player_id -> {"<offering_id>|<item_id>": true}.
## Persisted through DictStore under "vendor:once:<player_id>" (round 25).
var _once_claimed: Dictionary = {}

## ============================================================================
## PUBLIC API
## ============================================================================

## Get the catalog of items a vendor sells to the player.
## Returns Array[Dictionary] with {item, price, stock, unlimited, currency,
## required_level, locked, refusal}.
##
## `buyer_id` is the hero standing at the counter. It used to be absent and the
## shelf asked the law with an EMPTY id, so every gated ware was locked for a
## level-10 hero too (the id defaulted to the level-1 rung). The row's `refusal`
## is `shelf_refusal`, i.e. the TILL's own verdict at qty 1, and `locked` is the
## item's progression gate only (a purse refusal is not a lock).
func get_catalog(offering, npc_data, buyer_id: String = "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if offering.type != "vendor":
		return result

	var items := _resolve_catalog_items(offering, npc_data)
	for item_res in items:
		var item: Item = item_res
		if item == null:
			continue
		var price := _calculate_buy_price(item, offering, npc_data, buyer_id)
		if price < 0:
			# A vendor that cannot price does not advertise (#185).
			continue
		var stock := _get_stock_remaining(offering, item.id)
		var gate := purchase_refusal(buyer_id, item)
		var rank_why := rank_refusal(buyer_id, offering, item.id)
		var once_why := one_time_refusal(buyer_id, offering, item.id)
		var entry := _catalog_entry(offering, item.id)
		var min_rank: int = int(entry.get("min_rank", 0))
		var rank_name := ""
		var fres = _offering_faction(offering)
		if min_rank > 0 and fres != null and fres.has_method("sorted_ranks"):
			var rs: Array = fres.sorted_ranks()
			if min_rank < rs.size():
				rank_name = str(rs[min_rank].get("name", ""))
		var one_time: bool = bool(entry.get("one_time", false))
		var purchased: bool = _is_once_claimed(buyer_id, offering, item.id)
		result.append({
			"item": item,
			"price": price,
			"stock": stock,
			"unlimited": offering.unlimited_stock,
			"currency": _entry_currency(item, offering),
			"required_level": int(item.required_level),
			"locked": gate != "" or rank_why != "" or (one_time and purchased),
			"refusal": shelf_refusal(buyer_id, offering, npc_data, item),
			"faction_id": str(offering.faction_id) if "faction_id" in offering else "",
			"min_rank": min_rank,
			"rank_name": rank_name,
			"rank_locked": rank_why != "",
			"one_time": one_time,
			"purchased": purchased,
			"offer_mode": "one_time" if one_time else "repeatable",
			"discount_reason": _discount_reason(offering, buyer_id)
		})
	return result


## Get the player's sellable items -- inventory filtered by what vendor buys.
func get_sellable_items(player_id: String, offering, npc_data) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if offering.type != "vendor":
		return result

	if not offering.buy_categories.is_empty():
		var inv: InventoryComponent = _get_player_inventory(player_id)
		if inv != null:
			# Walk the REAL bag slots: "slot" is what sell_item reads back
			# through get_item(). get_all_items() skips empty slots, so its
			# index drifts from the slot after any gap (the first sale
			# makes one) and every later sale refused "Item not in that slot".
			for i in range(inv.get_total_slots()):
				var item: Item = inv.get_item(i)
				if item == null:
					continue
				var qty: int = item.current_stack
				if qty <= 0:
					continue
				if offering.buy_categories.has(item.item_category):
					var price := _calculate_sell_price(item, offering, npc_data)
					if price < 0:
						continue
					result.append({
						"item": item,
						"quantity": qty,
						"price": price,
						"slot": i,
						# The till's own verdict at one unit, so the pane can name the reason
						# BEFORE the press (a soulbound ware is listed, not hidden).
						"refusal": sell_refusal(player_id, offering, npc_data, item, 1)
					})
	return result


## The currency a catalog entry is priced in ("" = the default wallet
## / gold). The black-market ledger prices its wares in junker scrip
## and concord sigils; every other vendor keeps gold.
func _entry_currency(item: Item, offering) -> String:
	var cid := ""
	if "catalog_items" in offering and offering.catalog_items != null:
		for entry: Dictionary in offering.catalog_items:
			if str(entry.get("item_id", "")) == item.id:
				cid = str(entry.get("currency_id", ""))
				break
	return cid


## Buy an item from the vendor.
## Returns {success: bool, message: String, item: Item}
func buy_item(player_id: String, offering, npc_data, item_id: String, qty: int) -> Dictionary:
	if offering.type != "vendor":
		return _fail("Not a vendor")

	if qty <= 0:
		return _fail("Invalid quantity")

	var item: Item = _find_item(item_id)
	if item == null:
		return _fail("Item not found: %s" % item_id)

	# Every gate between the ware and this hero, at the QUANTITY asked for:
	# the shelf, the pane and this door ask one function, so a button can never
	# offer a trade the till refuses (the price of N is not the price of one).
	var why: String = trade_refusal(player_id, offering, npc_data, item, qty)
	if why != "":
		return _fail(why)

	var entry := _catalog_entry(offering, item_id)
	var price: int = _calculate_buy_price(item, offering, npc_data, player_id) * qty

	# Currency: catalog entries carry their own purse ("" = gold). The ONE
	# ledger (InventoryComponent) owns every balance either way; the gold path
	# rides remove_gold, every other currency rides remove_currency.
	var cid: String = _entry_currency(item, offering)
	var is_gold: bool = cid.is_empty() or cid == "currency_gold"

	# Verify player has inventory space
	var inv: InventoryComponent = _get_player_inventory(player_id)
	var empty_slots: int = _count_empty_slots(inv)
	if empty_slots < 1:
		return _fail("Inventory full")

	# Execute transaction
	if is_gold:
		_remove_player_gold(player_id, price)
	elif inv != null:
		if not inv.remove_currency(cid, price):
			return _fail("Could not take the payment (ledger refused)")
	# The bag's add is all-or-nothing (slots + weight); a refusal hands the
	# payment back instead of keeping coin for goods that never arrived.
	if not _add_item_to_player_inventory(player_id, item, qty):
		if is_gold:
			_add_player_gold(player_id, price)
		elif inv != null:
			inv.add_currency(cid, price)
		return _fail("Inventory full")

	# Decrement stock
	if not offering.unlimited_stock:
		_decrement_stock(offering, item_id, qty)

	# One-time quartermaster claim: recorded only after the sale succeeded.
	if bool(entry.get("one_time", false)):
		_mark_once_claimed(player_id, offering, item_id)

	return _ok("Purchased %s" % item.display_name, item)


## WHY a buyer cannot take this item: "" means the till may proceed.
##
## The requirement is the ITEM's own law (`required_level`, and `required_class`
## when the hero exposes one), asked once for every vendor -- a per-vendor gate
## is how a second shop forgets it. The buyer's level comes from a ladder so a
## headless till still answers:
##   1. the live hero `EntityService.get_entity(player_id)` (the real path);
##   2. `PlayerManager`'s mirror when it is the local player (menus, brief
##      windows where the body is being replaced);
##   3. level 1, the state a hero starts in.
## The last rung can only REFUSE, never grant, so an unresolved buyer is safe;
## and `Item.can_use` is still the final gate at equip time.
func purchase_refusal(player_id: String, item: Item) -> String:
	if item == null:
		return "That item is not in the book"
	var need: int = int(item.required_level)
	if need <= 1:
		return ""
	var hero := _hero_for(player_id)
	var level: int = buyer_level(player_id)
	if level < need:
		return "%s requires level %d, hero is %d" % [item.display_name, need, level]
	var need_class: String = str(item.required_class)
	if need_class != "" and hero != null and "character_class" in hero:
		var has: String = str(hero.get("character_class"))
		if has != "" and has != need_class:
			return "%s requires the %s class, hero is %s" % [item.display_name, need_class, has]
	return ""


## WHY the till would refuse a TRADE of `qty` units for this buyer RIGHT NOW --
## the one read the shelf, the pane and the buy door all use, in the buy door's
## own order and words.
##
## A shop row that renders `locked` alone is a dead row: the level gate, the
## missing price ladder, an empty shelf slot and an empty purse all read the
## same. This asks the SAME law the till asks, in the SAME order, with the SAME
## strings, so `row.refusal == buy_item(...).message` is an invariant and not a
## coincidence.
##
## `qty` is the rest of it: the till charges `unit * qty`, so a row judged at one
## unit is a button that offers a purchase the purse cannot pay for. The shop and
## the stable both did exactly that -- a hero with 1000 gold raised the stepper
## to 2 on a 600-gold ware, read an ENABLED Buy, and learned the price of the
## trade only after the click. `shelf_refusal` is this function at qty 1.
func trade_refusal(player_id: String, offering, npc_data, item: Item, qty: int = 1) -> String:
	if item == null:
		return "That item is not in the book"
	var units: int = maxi(1, qty)
	var gate: String = purchase_refusal(player_id, item)
	if gate != "":
		return gate
	var rank_why: String = rank_refusal(player_id, offering, item.id)
	if rank_why != "":
		return rank_why
	var once_why: String = one_time_refusal(player_id, offering, item.id)
	if once_why != "":
		return once_why
	var entry := _catalog_entry(offering, item.id)
	if bool(entry.get("one_time", false)) and units != 1:
		return "This is a one-time offering: buy it one at a time"
	var unit_price: int = _calculate_buy_price(item, offering, npc_data, player_id)
	if unit_price < 0:
		return "This vendor cannot price that item (no location ladder)"
	if not offering.unlimited_stock:
		var remaining: int = _get_stock_remaining(offering, item.id)
		if remaining < units:
			return "Not enough stock (only %d remaining)" % remaining
	return afford_refusal(player_id, unit_price * units, _entry_currency(item, offering))


## WHY the shelf would refuse this ware at qty 1 -- the row's own read, which is
## `trade_refusal` at one unit and nothing else.
func shelf_refusal(player_id: String, offering, npc_data, item: Item) -> String:
	return trade_refusal(player_id, offering, npc_data, item, 1)


## WHY this vendor will not take this item back: "" means the till may proceed.
##
## ONE law, asked by the shelf (`get_sellable_items`), the pane's Sell stop and
## the till (`sell_item`), so a row can never offer a sale the door refuses -- the
## same invariant the buy side keeps. A soulbound ware is LISTED with this
## sentence rather than hidden, because the question a hero asks is "why can I
## not sell this?", and an empty grid answers it with silence.
func sell_refusal(player_id: String, offering, npc_data, item: Item, qty: int = 1) -> String:
	if offering == null or item == null:
		return ""
	if offering.type != "vendor":
		return "Not a vendor"
	if qty <= 0:
		return "Invalid quantity"
	# A soulbound item has no market copy. This is the starter tablet rule, and it
	# applies to every bound item the schema exposes.
	if item.is_loss_protected():
		return "%s is soulbound and cannot be sold" % item.display_name
	if item.current_stack < qty:
		return "Not enough items to sell"
	if not offering.buy_categories.is_empty():
		if not offering.buy_categories.has(item.item_category):
			return "This vendor does not buy %s items" % Item.ItemCategory.keys()[item.item_category]
	if _calculate_sell_price(item, offering, npc_data) < 0:
		return "This vendor cannot price that item (no location ladder)"
	return ""

## == Quartermaster rank gates, one-time offers and top-rank discount =======

func _catalog_entry(offering, item_id: String) -> Dictionary:
	if offering == null or not ("catalog_items" in offering) or offering.catalog_items == null:
		return {}
	for entry: Dictionary in offering.catalog_items:
		if str(entry.get("item_id", "")) == item_id:
			return entry
	return {}

func _offering_faction(offering):
	if offering == null or not ("faction_id" in offering):
		return null
	var fid: String = str(offering.faction_id)
	if fid == "":
		return null
	var ds := _data_svc()
	if ds == null or not ds.has_method("get_faction"):
		return null
	return ds.get_faction(fid)

## Why the buyer's faction standing does not open this ware right now, or "".
func rank_refusal(player_id: String, offering, item_id: String) -> String:
	var entry := _catalog_entry(offering, item_id)
	var min_rank: int = int(entry.get("min_rank", 0))
	if min_rank <= 0:
		return ""
	var fid: String = str(offering.faction_id) if "faction_id" in offering else ""
	var fres = _offering_faction(offering)
	if fid == "" or fres == null:
		return "Requires an unknown faction rank"
	var fsvc := _faction_svc()
	if fsvc == null:
		return "Faction standing is unavailable right now"
	var rs: Array = fres.sorted_ranks() if fres.has_method("sorted_ranks") else []
	if min_rank >= rs.size():
		return "Requires %s rank %d (rank list has %d rungs)" % [str(fres.display_name), min_rank, rs.size()]
	var rep: int = int(fsvc.get_reputation(player_id, fid))
	var cur_name: String = str(fres.rank_for(rep)) if fres.has_method("rank_for") else "Neutral"
	var cur_idx: int = int(fsvc.rank_index(fid, rep)) if fsvc.has_method("rank_index") else 0
	if cur_idx >= min_rank:
		return ""
	return "Requires %s rank %s (you are %s)" % [str(fres.display_name), str(rs[min_rank].get("name", "")), cur_name]

func _once_key(offering, item_id: String) -> String:
	return "%s|%s" % [str(offering.id) if offering != null and "id" in offering else "", item_id]

func _is_once_claimed(player_id: String, offering, item_id: String) -> bool:
	if not _once_claimed.has(player_id):
		return false
	return bool((_once_claimed[player_id] as Dictionary).get(_once_key(offering, item_id), false))

## Why a one-time offering cannot be claimed again, or "".
func one_time_refusal(player_id: String, offering, item_id: String) -> String:
	var entry := _catalog_entry(offering, item_id)
	if not bool(entry.get("one_time", false)):
		return ""
	if _is_once_claimed(player_id, offering, item_id):
		return "This one-time offering has already been claimed"
	return ""

func _mark_once_claimed(player_id: String, offering, item_id: String) -> void:
	if not _once_claimed.has(player_id):
		_once_claimed[player_id] = {}
	_once_claimed[player_id][_once_key(offering, item_id)] = true
	_persist_once(player_id)

## The buyer's top-rank discount reason, or "" when they do not hold it.
## Only an offering that names a faction gives its discount, and only at
## that faction's TOP rank (round 25).
func _discount_reason(offering, buyer_id: String) -> String:
	var fres = _offering_faction(offering)
	if fres == null or buyer_id == "":
		return ""
	var pct: float = float(fres.shop_discount) if "shop_discount" in fres else 0.0
	if pct <= 0.0:
		return ""
	var fsvc := _faction_svc()
	if fsvc == null:
		return ""
	var fid: String = str(offering.faction_id)
	var rep: int = int(fsvc.get_reputation(buyer_id, fid))
	if not fsvc.is_top_rank(fid, rep):
		return ""
	var rank_name: String = str(fres.rank_for(rep)) if fres.has_method("rank_for") else "top"
	return "%s rank: %d%% quartermaster discount" % [rank_name, int(round(pct * 100.0))]


## "" when the purse covers `price`, else the till's own refusal sentence.
## The balance ladder is the ONE ledger's (`get_currency_amount`, "" = gold);
## a missing inventory is an empty purse, never a silent pass.
func afford_refusal(player_id: String, price: int, cid: String) -> String:
	var inv: InventoryComponent = _get_player_inventory(player_id)
	var balance: int = inv.get_currency_amount(cid) if inv != null else 0
	if balance >= price:
		return ""
	return shortfall_sentence(price, balance, cid, _currency_label(cid))


## The shortfall sentence itself, so a caller holding a balance but no
## InventoryComponent (a pane reading the ledger, a test) cannot invent a second
## wording for the same fact.
static func shortfall_sentence(need: int, have: int, cid: String, label: String = "") -> String:
	if cid.is_empty() or cid == "currency_gold":
		return "Not enough gold (need %d, have %d)" % [need, have]
	return "Not enough %s (need %d, have %d)" % [label, need, have]


## A currency's display name, or its id when no sheet answers: the word a
## shortfall sentence uses.
func _currency_label(cid: String) -> String:
	if cid.is_empty() or cid == "currency_gold":
		return "gold"
	var ds = _data_svc()
	var cd = ds.get_currency(cid) if ds != null and ds.has_method("get_currency") else null
	return str(cd.display_name) if cd != null and "display_name" in cd else cid


## The live hero behind a player id, when one is in the tree.
func _hero_for(player_id: String) -> Node:
	if player_id == "":
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var es: Node = tree.root.get_node_or_null(NodePath("EntityService"))
	if es == null or not es.has_method("get_entity"):
		return null
	var e = es.get_entity(player_id)
	if e != null and is_instance_valid(e) and "level" in e:
		return e
	return null


## The level a buyer is treated as (see the ladder on `purchase_refusal`).
func buyer_level(player_id: String) -> int:
	var hero := _hero_for(player_id)
	if hero != null:
		return int(hero.get("level"))
	var tree := Engine.get_main_loop() as SceneTree
	var pm: Node = tree.root.get_node_or_null(NodePath("PlayerManager")) if tree != null and tree.root != null else null
	if pm != null and pm.has_method("get_local_player_id") \
			and str(pm.call("get_local_player_id")) == player_id and "level" in pm:
		return int(pm.get("level"))
	return 1


## Sell an item to the vendor.
## Returns {success: bool, message: String, gold_earned: int}
func sell_item(player_id: String, offering, npc_data, item_id: String, slot_key: int, qty: int) -> Dictionary:
	if offering.type != "vendor":
		return _fail("Not a vendor")

	if qty <= 0:
		return _fail("Invalid quantity")

	# Find item in player inventory by slot index
	var inv: InventoryComponent = _get_player_inventory(player_id)
	if inv == null:
		return _fail("Cannot access inventory")

	var item: Item = inv.get_item(slot_key)
	if item == null or item.id != item_id:
		return _fail("Item not in that slot")

	# Every gate between the ware and the till is ONE law: the shelf, the pane's
	# Sell stop and this door ask `sell_refusal`, so a row can never offer a sale
	# this refuses (and the sentence the pane shows is the sentence this returns).
	var why: String = sell_refusal(player_id, offering, npc_data, item, qty)
	if why != "":
		return _fail(why)

	var sell_price: int = _calculate_sell_price(item, offering, npc_data) * qty

	# Execute transaction
	_remove_item_from_inventory(player_id, slot_key, qty)
	_add_player_gold(player_id, sell_price)

	# Add to buyback
	_add_buyback(player_id, item, qty, sell_price)

	return _ok_sell("Sold %s for %d gold" % [item.display_name, sell_price], sell_price)


## Get the player's buyback list for a vendor session.
func get_buyback(player_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _buyback.has(player_id):
		# _buyback[player_id] is an untyped Array; returning it directly from an
		# Array[Dictionary] function is a runtime conversion error, so copy
		# element-by-element into the typed result.
		for entry in _buyback[player_id]:
			result.append(entry)
	return result


## Clear buyback for a player.
func clear_buyback(player_id: String) -> void:
	_buyback.erase(player_id)
	_persist_buyback(player_id)


## Trigger restock for an offering. Called when shop closes.
func restock(offering) -> void:
	if offering.unlimited_stock:
		return
	if offering.restock_trigger == "close":
		_full_restock(offering)


## Initialize stock for an offering if not already initialized.
func ensure_stock(offering, npc_data) -> void:
	if offering.unlimited_stock:
		return
	var offering_id: String = offering.id
	if not _stock.has(offering_id):
		_initialize_stock(offering, npc_data)


## ============================================================================
## INTERNAL -- CATALOG RESOLUTION
## ============================================================================

func _resolve_catalog_items(offering, npc_data) -> Array:
	var items: Array = []
	match offering.stock_mode:
		"by_category":
			items = _get_items_by_categories(offering.sell_categories)
		"by_item_id":
			items = _get_items_by_id_list(offering.catalog_items)
		"mixed":
			var by_cat: Array = _get_items_by_categories(offering.sell_categories)
			var by_ids: Array = _get_items_by_id_list(offering.catalog_items)
			for itm in by_ids:
				if not items.has(itm):
					items.append(itm)
			for itm in by_cat:
				if not items.has(itm):
					items.append(itm)
	return items


func _get_items_by_categories(categories: Array[int]) -> Array:
	var result: Array = []
	var all_items: Array = _data_svc().get_all_items() if _data_svc() else []
	for item in all_items:
		if item != null and categories.has(item.item_category):
			result.append(item)
	return result


func _get_items_by_id_list(catalog_items: Array[Dictionary]) -> Array:
	var result: Array = []
	for entry: Dictionary in catalog_items:
		var item_id: String = entry.get("item_id", "")
		if item_id.is_empty():
			continue
		var item: Item = _data_svc().get_item(item_id) if _data_svc() else null
		if item != null:
			result.append(item)
	return result


## ============================================================================
## INTERNAL -- PRICING
## ============================================================================

func _calculate_buy_price(item: Item, offering, npc_data, buyer_id: String = "") -> int:
	var base: float = float(item.buy_price)
	if base <= 0:
		base = float(item.sell_price) * 2.0  # fallback

	var sell_mult: float = 1.0
	if npc_data and "sell_multiplier" in npc_data:
		sell_mult = npc_data.sell_multiplier

	var offering_mult: float = offering.price_multiplier if "price_multiplier" in offering else 1.0
	var location_mult: float = _get_location_multiplier(npc_data)
	if location_mult < 0.0:
		return -1

	var total := base * sell_mult * offering_mult * location_mult
	# Top-rank quartermaster discount (round 25): only on an offering that
	# names its faction, only while the buyer holds that faction's top rank.
	if buyer_id != "" and _discount_reason(offering, buyer_id) != "":
		var fres = _offering_faction(offering)
		if fres != null and "shop_discount" in fres:
			total *= maxf(0.0, 1.0 - float(fres.shop_discount))
	return maxi(1, int(total))


func _calculate_sell_price(item: Item, offering, npc_data) -> int:
	var base: float = float(item.sell_price)
	if base <= 0:
		base = 1.0

	var buy_mult: float = 0.5
	if npc_data and "buy_multiplier" in npc_data:
		buy_mult = npc_data.buy_multiplier

	var location_mult: float = _get_location_multiplier(npc_data)
	if location_mult < 0.0:
		return -1

	var total := base * buy_mult * location_mult
	return maxi(1, int(total))


## The location price multiplier, from the AUTHORED ladder
## (`data/balance/vendor_balance.tres`, installed by DataService).
##
## -1.0 means REFUSE: the record is missing/malformed, or the NPC names a
## location the ladder does not author. It is not a 1.0 fallback -- a silent
## town price for a dungeon is the bug #185 exists to kill. An NPC with no
## location data keeps TOWN, which is the documented default location, read
## from the record like every other rung.
func _get_location_multiplier(npc_data) -> float:
	var record = VendorBalanceData.current()
	if record == null:
		return -1.0
	var loc_type: int = NPCDataSchema.LocationType.TOWN
	if npc_data != null and "location_type" in npc_data:
		loc_type = int(npc_data.location_type)
	return record.multiplier_for(loc_type)


## ============================================================================
## INTERNAL -- STOCK
## ============================================================================

func _initialize_stock(offering, npc_data) -> void:
	var offering_id: String = offering.id
	_stock[offering_id] = {}

	if offering.stock_mode == "by_item_id" or offering.stock_mode == "mixed":
		for entry: Dictionary in offering.catalog_items:
			var item_id: String = entry.get("item_id", "")
			var qty: int = entry.get("qty", offering.stock_qty)
			if not item_id.is_empty():
				_stock[offering_id][item_id] = qty
	else:
		# BY_CATEGORY: initialize all matching items
		var items: Array = _resolve_catalog_items(offering, npc_data)
		for item_res in items:
			var item: Item = item_res
			if item != null:
				_stock[offering_id][item.id] = offering.stock_qty


func _get_stock_remaining(offering, item_id: String) -> int:
	if offering.unlimited_stock:
		return 9999
	var offering_id: String = offering.id
	if not _stock.has(offering_id):
		return offering.stock_qty
	return _stock[offering_id].get(item_id, 0)


func _decrement_stock(offering, item_id: String, qty: int) -> void:
	if offering.unlimited_stock:
		return
	var offering_id: String = offering.id
	if not _stock.has(offering_id):
		return
	var current: int = _stock[offering_id].get(item_id, 0)
	_stock[offering_id][item_id] = maxi(0, current - qty)


func _full_restock(offering) -> void:
	if offering.unlimited_stock:
		return
	var offering_id: String = offering.id
	if not _stock.has(offering_id):
		return
	for item_id in _stock[offering_id]:
		_stock[offering_id][item_id] = offering.stock_qty


## ============================================================================
## INTERNAL -- INVENTORY BRIDGE
## ============================================================================

func _get_player_inventory(player_id: String) -> InventoryComponent:
	if _inv_svc() == null:
		return null
	return _inv_svc().get_inventory(player_id)


func _get_player_gold(player_id: String) -> int:
	if _inv_svc() == null:
		return 0
	return _inv_svc().get_gold(player_id)


func _add_player_gold(player_id: String, amount: int) -> void:
	if _inv_svc() == null:
		return
	var inv: InventoryComponent = _inv_svc().get_inventory(player_id)
	if inv:
		inv.add_gold(amount)


func _remove_player_gold(player_id: String, amount: int) -> void:
	if _inv_svc() == null:
		return
	var inv: InventoryComponent = _inv_svc().get_inventory(player_id)
	if inv:
		inv.remove_gold(amount)


## Deliver exactly qty units (add_item spreads them over as many slots as
## the stack size needs). The old single instance clamped to stack_size,
## so 3 swords or 25 of a 20-stack were paid in full and arrived as 1 / 20.
func _add_item_to_player_inventory(player_id: String, item: Item, qty: int) -> bool:
	if _inv_svc() == null:
		return false
	var inv: InventoryComponent = _inv_svc().get_inventory(player_id)
	if inv == null:
		return false
	var instance := item.duplicate()
	instance.current_stack = 1
	return inv.add_item(instance, qty)


func _remove_item_from_inventory(player_id: String, slot: int, qty: int) -> void:
	if _inv_svc() == null:
		return
	var inv: InventoryComponent = _inv_svc().get_inventory(player_id)
	if inv:
		inv.remove_item(slot, qty)


func _count_empty_slots(inv: InventoryComponent) -> int:
	if inv == null:
		return 0
	return inv.get_free_slot_count()


func _find_item(item_id: String) -> Item:
	if _data_svc() and _data_svc().has_method("get_item"):
		return _data_svc().get_item(item_id)
	return null


## ============================================================================
## INTERNAL -- BUYBACK
## ============================================================================

func _add_buyback(player_id: String, item: Item, qty: int, price: int) -> void:
	if not _buyback.has(player_id):
		_buyback[player_id] = []
	# Keep last 10 buyback items
	if _buyback[player_id].size() >= 10:
		_buyback[player_id].pop_front()
	_buyback[player_id].append({
		"item": item,
		"quantity": qty,
		"price": price
	})
	_persist_buyback(player_id)


## ============================================================================
## INTERNAL -- RESULT HELPERS
## ============================================================================

func _ok(msg: String, item: Item = null) -> Dictionary:
	return {"success": true, "message": msg, "item": item}

func _ok_sell(msg: String, gold: int) -> Dictionary:
	return {"success": true, "message": msg, "gold_earned": gold}

func _fail(msg: String) -> Dictionary:
	return {"success": false, "message": msg, "item": null}

## == Persistence ============================================================

## The ONE door to this service's rows. Every reader and writer goes through
## it, so a row can never be written into a different book than it is read from.
func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

func _load_state() -> void:
	var store := _store()
	_buyback = {}
	_once_claimed = {}
	var loaded: Dictionary = store.load_prefix(_kv_prefix + "buyback:")
	for key in loaded:
		var player_id = key.substr(_kv_prefix.length() + 8)
		_buyback[player_id] = loaded[key]
	var once: Dictionary = store.load_prefix(_kv_prefix + "once:")
	for key in once:
		_once_claimed[key.substr(_kv_prefix.length() + 5)] = once[key]

func _persist_once(player_id: String) -> void:
	var store := _store()
	if _once_claimed.has(player_id):
		store.set_kv(_kv_prefix + "once:" + player_id, _once_claimed[player_id])
	else:
		store.erase(_kv_prefix + "once:" + player_id)

func _persist_buyback(player_id: String) -> void:
	var store := _store()
	if _buyback.has(player_id):
		store.set_kv(_kv_prefix + "buyback:" + player_id, _buyback[player_id])
	else:
		store.erase(_kv_prefix + "buyback:" + player_id)
