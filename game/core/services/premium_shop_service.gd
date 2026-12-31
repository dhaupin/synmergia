## PremiumShopService - the real-money front door for Concord Sigils.
##
## The seam law: no real-money talk ever lives in gameplay code. This
## service renders the payment provider REGISTRY's catalog, opens and
## cancels checkout through the provider, and grants the wallet ONLY on
## a provider-reported "complete". The provider is swappable at the
## registry seam; this file never names a concrete processor.
##
## Wallet law: sigils ride the ONE purse (the player's mounted
## InventoryComponent, via InventoryService) through
## comp.add_currency(CURRENCY_ID, N) -- the unified ledger emits
## currency_changed, which is the ONE speak lane the HUD rows ride.
extends Node

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

func _data_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

## Script-mode-safe GameLog voice.
func _glog():
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

## Singleton instance (the VendorService dialect: one instance per
## process, lazily built, no _ready state).
static var _instance = null
static func singleton():
	if _instance == null:
		_instance = load("res://core/services/premium_shop_service.gd").new()
	return _instance

const CURRENCY_ID := "currency_concord_sigil"

## Fired when a purchase completes and the purse is credited.
signal purchase_completed(player_id: String, sku_id: String, sigils: int)
## Fired when a purchase is refused/cancelled by the buyer or provider.
signal purchase_failed(player_id: String, sku_id: String, reason: String)
## Fired on every honest state change of an open order (pending ->
## complete/cancelled), so the panel refreshes on truth.
signal purchase_state_changed(player_id: String, purchase_id: String, status: String)

## The named store this service's rows live in (T167-SYN-12TKW). An open
## checkout is the BUYER's own row: the row says what was quoted, and the
## GRANT is decided by the provider on poll (`poll_purchase` refuses an id its
## own book does not know), never by the row. So the row is safe to snapshot --
## and until this name existed the REBOOT LAW below was a claim the store could
## not keep: the unnamed "default" store is plain memory.
const STORE_NAME := "premium_orders"

## player_id -> {purchase_id, sku_id, provider_id}. REBOOT LAW: open
## orders ride the named "premium_orders" book, so a reboot hydrates them
## back -- a checkout mid-flight survives the process and can still be
## fulfilled honestly after (the provider's own book must survive too, or the
## next poll closes the order as cancelled rather than paying it out).
var _open_orders := {}
const KV_ORDER_PREFIX := "premium:order:"

## The ONE door to this service's rows.
func _store():
	return DictStore.new(STORE_NAME)

func _init() -> void:
	_hydrate_orders()

func _hydrate_orders() -> void:
	var store = _store()
	var loaded: Dictionary = store.load_prefix(KV_ORDER_PREFIX)
	for key in loaded:
		var order = loaded[key]
		if order is Dictionary and not order.is_empty():
			_open_orders[key.substr(KV_ORDER_PREFIX.length())] = order

func _persist_open_order(player_id: String) -> void:
	var store = _store()
	var order: Dictionary = _open_orders.get(player_id, {})
	if order.is_empty():
		store.erase(KV_ORDER_PREFIX + player_id)
	else:
		store.set_value(KV_ORDER_PREFIX + player_id, order)

## The plugin board (lazy; seeded with the manual processor).
var _board = null

func _provider():
	var board = registry()
	if board == null:
		return null
	return board.get_default_provider()

## The plugin board (the ONE seam callers register processors on).
## Owned by this service instance so the shop path never depends on
## statics or the global class cache -- script-mode receipts and
## swappable adapters reach the same board through here.
func registry():
	if _board == null:
		var reg_script: GDScript = load("res://core/economy/payment_provider_registry.gd")
		if reg_script == null or not reg_script.can_instantiate():
			return null
		_board = reg_script.new()
	return _board

## The SKU rows the default provider sells (rendered by the panel).
func get_skus(player_id: String) -> Array:
	var provider = _provider()
	if provider == null:
		return []
	return provider.get_catalog(player_id)

## The buyer's registered level (-1 = no body). EntityService owns the ONE
## body-level door; the premium vault reads the same answer the forge does.
func buyer_level(player_id: String) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return -1
	var es: Node = tree.root.get_node_or_null(NodePath("EntityService"))
	if es != null and es.has_method("level_of"):
		return int(es.level_of(player_id))
	return -1

## The authored payment board (the SKU rows and their lock schema).
func _payment_catalog():
	var ds := _data_svc()
	if ds != null and ds.has_method("get_payment_sku_catalog"):
		return ds.get_payment_sku_catalog()
	return null

## {locked, reason} for one SKU row. The panel renders this answer; the
## till refuses on it -- one read, so the chip and checkout cannot disagree.
## The schema owns the lock sentence; this service owns the buyer's level.
func lock_for(player_id: String, sku_row: Dictionary) -> Dictionary:
	if sku_row.is_empty():
		return {"locked": false, "reason": ""}
	var catalog = _payment_catalog()
	if catalog == null or not catalog.has_method("lock_reason"):
		# No catalog means no authored lock to read. The provider still
		# refuses an unknown SKU; this gate does not invent one.
		return {"locked": false, "reason": ""}
	var reason := str(catalog.lock_reason(sku_row, buyer_level(player_id)))
	return {"locked": reason != "", "reason": reason}

## Which processor currently answers (shown by the panel; the swap seam).
func get_provider_id() -> String:
	var provider = _provider()
	return provider.get_id() if provider != null else ""

func get_provider_display_name() -> String:
	var provider = _provider()
	return provider.get_display_name() if provider != null else ""

## THE current sigil balance of a player (0 when the purse is asleep).
func get_sigil_balance(player_id: String) -> int:
	var inv: InventoryComponent = _inventory_of(player_id)
	if inv == null:
		return 0
	return inv.get_currency_amount(CURRENCY_ID)

## The buyer's open order ({} when none) -- the panel's honest read.
func get_open_order(player_id: String) -> Dictionary:
	var order: Dictionary = _open_orders.get(player_id, {})
	return order.duplicate(true)

## Open checkout: opens a provider order; opening NEVER grants. The
## returned Dictionary carries {success, value/message}.
func begin_purchase(player_id: String, sku_id: String) -> Dictionary:
	var provider = _provider()
	if provider == null:
		return {"success": false, "value": "No payment provider is registered."}
	if _inventory_of(player_id) == null:
		return {"success": false, "value": "No wallet is mounted for that player."}
	# THE LEVEL LOCK: an authored `min_level` row refuses before an order can
	# open, so a locked SKU never reaches the processor even if a client
	# ignores the chip. The reason is the schema's own sentence.
	var sku_row: Dictionary = {}
	for sku in provider.get_catalog(player_id):
		if str(sku.get("sku_id", "")) == sku_id:
			sku_row = sku
			break
	var lock: Dictionary = lock_for(player_id, sku_row)
	if bool(lock.get("locked", false)):
		var lock_reason := str(lock.get("reason", ""))
		purchase_failed.emit(player_id, sku_id, lock_reason)
		return {"success": false, "value": lock_reason}
	var result: Dictionary = provider.begin_purchase(player_id, sku_id)
	var status := str(result.get("status", "refused"))
	if status == "refused":
		var reason := str(result.get("reason", "provider refused"))
		purchase_failed.emit(player_id, sku_id, reason)
		return {"success": false, "value": reason}
	if status == "pending":
		# The sigil figure is priced INTO the order at open time so a
		# catalog edit after checkout cannot silently change what the
		# buyer was quoted and paid for.
		var sku_sigils := 0
		for sku in provider.get_catalog(player_id):
			if str(sku.get("sku_id", "")) == sku_id:
				sku_sigils = int(sku.get("sigils", 0))
				break
		_open_orders[player_id] = {
			"purchase_id": str(result.get("purchase_id", "")),
			"sku_id": sku_id,
			"provider_id": provider.get_id(),
			"sigils": sku_sigils,
		}
		_persist_open_order(player_id)
		purchase_state_changed.emit(player_id, str(result.get("purchase_id", "")), "pending")
		return {"success": true, "value": str(result.get("message", "Checkout opened."))}
	# Any other provider status is an honest refusal to place on record.
	var fallback_reason := str(result.get("reason", "unexpected provider status"))
	purchase_failed.emit(player_id, sku_id, fallback_reason)
	return {"success": false, "value": fallback_reason}

## Poll the buyer's open order. On provider "complete" the purse is
## credited ONCE and the order closes; on "cancelled" the order closes
## empty. The grant is the only place sigils enter gameplay here.
func poll_purchase(player_id: String) -> Dictionary:
	var order: Dictionary = _open_orders.get(player_id, {})
	if order.is_empty():
		return {"status": "none", "message": "No open order."}
	var provider = _provider()
	if provider == null:
		return {"status": "none", "message": "No payment provider is registered."}
	var purchase_id := str(order.get("purchase_id", ""))
	var provider_result: Dictionary = provider.poll_purchase(purchase_id, player_id)
	var status := str(provider_result.get("status", "refused"))
	match status:
		"complete":
			# THE AMOUNT AUTHORITY. The processor is the authority for the
			# amount, not the order row and not the client: a "complete" must
			# state the sigils it authorises, and they must agree with the
			# figure the buyer was quoted at open time. A missing or different
			# figure is refused with the order LEFT OPEN -- a corrected report
			# can then settle it, and nothing is buried or overpaid.
			var quoted_sigils := int(order.get("sigils", 0))
			var authorised_sigils := int(provider_result.get("sigils", -1))
			if quoted_sigils <= 0 or authorised_sigils != quoted_sigils:
				var amount_gl = _glog()
				if amount_gl:
					amount_gl.warn("PremiumShopService: order %s reports %d sigils but %d were quoted; grant refused" % [purchase_id, authorised_sigils, quoted_sigils])
				return {
					"status": "mismatch",
					"message": "The processor's amount does not match the quoted order; nothing was granted.",
					"quoted": quoted_sigils,
					"authorised": authorised_sigils,
				}
			# GRANT BEFORE CLOSE. The old order buried a paid checkout on
			# any grant failure: the close-then-grant sequencing erased a
			# genuinely-paid order and returned "failed" with no recourse.
			# Now the order stays on the books until the purse actually
			# takes the sigils, and the next poll re-attempts (the provider
			# keeps reporting complete for a paid order). The residual
			# crash window is between add_currency and _close_order; on
			# that reboot the retry errs CREDIT-SIDE (the player may see a
			# re-credited paid order rather than a buried one).
			var granted_sigils := _grant_sigils(player_id, str(order.get("sku_id", "")), quoted_sigils)
			if granted_sigils <= 0:
				return {"status": "failed", "message": "Grant refused this pass; the paid order stays open on the books."}
			_close_order(player_id)
			purchase_completed.emit(player_id, str(order.get("sku_id", "")), granted_sigils)
			return {"status": "complete", "sigils": granted_sigils}
		"cancelled":
			_close_order(player_id)
			purchase_failed.emit(player_id, str(order.get("sku_id", "")), "Cancelled at checkout.")
			return {"status": "cancelled"}
		"pending":
			return {"status": "pending", "purchase_id": purchase_id}
		_:
			var strange_status := str(provider_result.get("reason", "provider reported %s" % status))
			_close_order(player_id)
			purchase_failed.emit(player_id, str(order.get("sku_id", "")), strange_status)
			return {"status": "cancelled", "message": strange_status}

## Cancel checkout through the provider (buyer's own seam). The
## provider's refusal is a LAW here, not a detail: a completed (paid)
## order refuses cancellation -- overriding it would flip the state to
## cancelled and bury the money before the poll leg could pay it out.
func cancel_purchase(player_id: String) -> Dictionary:
	var order: Dictionary = _open_orders.get(player_id, {})
	if order.is_empty():
		return {"success": false, "value": "No open order to cancel."}
	var provider = _provider()
	if provider != null:
		var cancelled: Dictionary = provider.cancel_purchase(str(order.get("purchase_id", "")), player_id)
		if str(cancelled.get("status", "")) == "refused":
			return {"success": false, "value": "%s Poll instead -- the grant is waiting." % str(cancelled.get("reason", "The processor refused the cancel."))}
	_close_order(player_id)
	purchase_failed.emit(player_id, str(order.get("sku_id", "")), "Cancelled at checkout.")
	return {"success": true, "value": "Order cancelled."}

## The operator-with-provider fulfilment path stays at the SEAM
## (provider.fulfill_purchase); the service only ever reloads truth
## after poll. Exposed so an admin tool can bless the manual seed
## without reaching into provider internals.
func fulfill_open_order(player_id: String) -> Dictionary:
	var order: Dictionary = _open_orders.get(player_id, {})
	if order.is_empty():
		return {"success": false, "value": "No open order to bless."}
	var provider = _provider()
	if provider == null:
		return {"success": false, "value": "No payment provider is registered."}
	return provider.fulfill_purchase(str(order.get("purchase_id", "")))

## ---------------------------------------------------------------------------

func _close_order(player_id: String) -> void:
	var order: Dictionary = _open_orders.get(player_id, {})
	if not order.is_empty():
		purchase_state_changed.emit(player_id, str(order.get("purchase_id", "")), "closed")
	_open_orders.erase(player_id)
	_persist_open_order(player_id)

## The ONE grant leg. Validates the currency (kind PREMIUM in
## DataService truth), the sigil figure (the order's priced figure,
## catalog fallback), then credits through the unified ledger. Returns
## the granted amount (0 when refused).
func _grant_sigils(player_id: String, sku_id: String, priced_sigils: int = 0) -> int:
	var sigils: int = priced_sigils
	if sigils <= 0:
		sigils = _sigils_for_sku(player_id, sku_id)
	if sigils <= 0:
		var gl = _glog()
		if gl:
			gl.warn("PremiumShopService: SKU %s carries no sigils; grant refused" % sku_id)
		return 0
	var inv: InventoryComponent = _inventory_of(player_id)
	if inv == null:
		var gl = _glog()
		if gl:
			gl.warn("PremiumShopService: no mounted wallet for %s; grant refused" % player_id)
		return 0
	var ds := _data_svc()
	if ds != null and ds.has_method("get_currency"):
		var cd = ds.get_currency(CURRENCY_ID)
		if cd != null and int(cd.kind) != CurrencyData.CurrencyKind.PREMIUM:
			var gl = _glog()
			if gl:
				gl.warn("PremiumShopService: %s is not a PREMIUM currency; grant refused" % CURRENCY_ID)
			return 0
	if not inv.add_currency(CURRENCY_ID, sigils):
		var gl = _glog()
		if gl:
			gl.warn("PremiumShopService: the ledger refused the %s grant for %s" % [sku_id, player_id])
		return 0
	var gl = _glog()
	if gl:
		gl.info("PremiumShopService: %s credited %d Concord Sigils (%s)" % [player_id, sigils, sku_id])
	return sigils

func _sigils_for_sku(player_id: String, sku_id: String) -> int:
	for sku in get_skus(player_id):
		if str(sku.get("sku_id")) == sku_id:
			return int(sku.get("sigils", 0))
	return 0

## Script-mode-safe wallet resolution through InventoryService.
func _inventory_of(player_id: String) -> InventoryComponent:
	var svc := _inv_svc()
	if svc == null or not svc.has_method("get_inventory"):
		return null
	var inv = svc.get_inventory(player_id)
	if inv == null or not is_instance_valid(inv):
		return null
	return inv
