extends SceneTree

## Premium AMOUNT AUTHORITY receipt.
##
## The processor is the authority for the amount a purchase pays out -- not the
## order row and not the client. A "complete" answer must STATE the sigils it
## authorises, and the shop credits the quoted figure only when the two agree:
##   A. a "complete" stating MORE than the quote is refused (no credit, order
##      left open, status "mismatch", no purchase_completed signal),
##   B. a "complete" stating LESS is refused too -- a shortfall is not a
##      discount, the buyer paid for the pack they were quoted,
##   C. a "complete" with NO figure is refused (silence is not an amount),
##   D. the agreeing figure pays ONCE and closes the order (positive control),
##   E. the SHIPPED providers state their figure: the manual seed and the
##      webhook adapter both answer "complete" carrying the SKU's sigils.
## Run:
##   godot --headless --path . --script res://tests/test_premium_amount_authority.gd

const ShopPath := "res://core/services/premium_shop_service.gd"
const InvCompPath := "res://core/components/inventory_component.gd"
const ManualPath := "res://core/economy/manual_payment_provider.gd"
const WebhookPath := "res://core/economy/webhook_payment_provider.gd"

const BUYER := "amount_authority_probe"
const QUOTED := 5

var _grants: int = 0
var _completed: Array = []

## A provider whose "complete" figure the test chooses. The order is priced
## from get_catalog exactly as a real processor prices its own SKU rows.
class AmountProbe extends "res://core/economy/payment_provider.gd":
	var report_sigils: int = -1
	var state: String = "pending"
	var purchase_id: String = "probe_amount_order_1"
	var quoted: int = 5

	func get_id() -> String:
		return "probe_amount"

	func get_display_name() -> String:
		return "Amount Probe"

	func get_catalog(_player_id: String) -> Array:
		return [{"sku_id": "probe_pack", "sigils": quoted, "display_name": "Probe Pack", "price_label": "free"}]

	func begin_purchase(_player_id: String, sku_id: String) -> Dictionary:
		if sku_id != "probe_pack":
			return {"status": "refused", "reason": "Unknown SKU."}
		state = "pending"
		return {"status": "pending", "purchase_id": purchase_id, "message": "Checkout opened."}

	func poll_purchase(_purchase_id: String, _player_id: String = "") -> Dictionary:
		if state != "complete":
			return {"status": "pending", "purchase_id": purchase_id}
		var answer := {"status": "complete", "purchase_id": purchase_id}
		if report_sigils >= 0:
			answer["sigils"] = report_sigils
		return answer

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

func _on_completed(_player_id: String, sku_id: String, sigils: int) -> void:
	_grants += 1
	_completed.append([sku_id, sigils])

func _run() -> void:
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	if inv_svc == null or not inv_svc.has_method("register_inventory"):
		_fail("InventoryService.register_inventory not reachable in script mode")
		return
	var wallet = load(InvCompPath).new()
	wallet.name = "AmountPurse"
	root.add_child(wallet)
	inv_svc.call("register_inventory", BUYER, wallet)

	var shop = load(ShopPath).new()
	root.add_child(shop)
	shop.purchase_completed.connect(_on_completed)
	var probe := AmountProbe.new()
	probe.quoted = QUOTED
	shop.registry().register(probe, true)

	var checkout: Dictionary = shop.begin_purchase(BUYER, "probe_pack")
	if not bool(checkout.get("success", false)):
		_fail("the probe checkout was refused: " + str(checkout.get("value")))
		return
	var order: Dictionary = shop.get_open_order(BUYER)
	if int(order.get("sigils", -1)) != QUOTED:
		_fail("the order did not price the quote at open time: " + str(order))
		return
	_ok("checkout opens quoting %d sigils" % QUOTED)

	probe.state = "complete"

	# A. MORE than the quote is refused.
	probe.report_sigils = QUOTED + 45
	var over: Dictionary = shop.poll_purchase(BUYER)
	if str(over.get("status", "")) != "mismatch":
		_fail("an over-stated amount was not refused: " + str(over))
		return
	if int(shop.get_sigil_balance(BUYER)) != 0 or _grants != 0:
		_fail("the over-stated amount still moved the purse: balance %d, grants %d" % [int(shop.get_sigil_balance(BUYER)), _grants])
		return
	if shop.get_open_order(BUYER).is_empty():
		_fail("a mismatch closed the order (the money would be buried)")
		return
	_ok("an over-stated amount is refused: nothing credited, the order stays open")

	# B. LESS than the quote is refused too.
	probe.report_sigils = QUOTED - 2
	var under: Dictionary = shop.poll_purchase(BUYER)
	if str(under.get("status", "")) != "mismatch":
		_fail("an under-stated amount was not refused: " + str(under))
		return
	if int(shop.get_sigil_balance(BUYER)) != 0 or _grants != 0:
		_fail("the under-stated amount still moved the purse")
		return
	_ok("an under-stated amount is refused: a shortfall is not a discount")

	# C. NO figure at all is refused (silence is not an amount).
	probe.report_sigils = -1
	var silent: Dictionary = shop.poll_purchase(BUYER)
	if str(silent.get("status", "")) != "mismatch":
		_fail("a figureless complete was not refused: " + str(silent))
		return
	if int(shop.get_sigil_balance(BUYER)) != 0 or _grants != 0:
		_fail("a figureless complete still moved the purse")
		return
	_ok("a complete with no amount is refused")

	# D. The agreeing figure pays once and closes the order.
	probe.report_sigils = QUOTED
	var paid: Dictionary = shop.poll_purchase(BUYER)
	if str(paid.get("status", "")) != "complete":
		_fail("the agreeing amount did not pay: " + str(paid))
		return
	if int(shop.get_sigil_balance(BUYER)) != QUOTED or _grants != 1:
		_fail("the agreeing amount credited %d (grants %d), expected %d/1" % [int(shop.get_sigil_balance(BUYER)), _grants, QUOTED])
		return
	if str(shop.poll_purchase(BUYER).get("status", "")) != "none":
		_fail("the paid order did not close (double-grant risk)")
		return
	_ok("the agreeing amount pays exactly once and closes the order")

	# E. The shipped providers state their figure on every complete answer.
	var manual = load(ManualPath).new()
	var opened: Dictionary = manual.begin_purchase(BUYER, "sigil_pack_pouch")
	var manual_pid := str(opened.get("purchase_id", ""))
	var manual_quote := 0
	for sku in manual.get_catalog(BUYER):
		if str(sku.get("sku_id", "")) == "sigil_pack_pouch":
			manual_quote = int(sku.get("sigils", 0))
	var blessed: Dictionary = manual.fulfill_purchase(manual_pid)
	if str(blessed.get("status", "")) != "complete" or int(blessed.get("sigils", -1)) != manual_quote:
		_fail("the manual provider's complete did not state its amount: %s (quote %d)" % [str(blessed), manual_quote])
		return
	var manual_poll: Dictionary = manual.poll_purchase(manual_pid)
	if int(manual_poll.get("sigils", -1)) != manual_quote:
		_fail("the manual provider's poll lost its amount: " + str(manual_poll))
		return

	var webhook = load(WebhookPath).new()
	var hosted: Dictionary = webhook.begin_purchase(BUYER, "sigil_100")
	var web_pid := str(hosted.get("purchase_id", ""))
	var web_quote := 0
	for sku in webhook.get_catalog(BUYER):
		if str(sku.get("sku_id", "")) == "sigil_100":
			web_quote = int(sku.get("sigils", 0))
	var web_blessed: Dictionary = webhook.fulfill_purchase(web_pid)
	if str(web_blessed.get("status", "")) != "complete" or int(web_blessed.get("sigils", -1)) != web_quote:
		_fail("the webhook provider's complete did not state its amount: %s (quote %d)" % [str(web_blessed), web_quote])
		return
	var web_poll: Dictionary = webhook.poll_purchase(web_pid)
	if int(web_poll.get("sigils", -1)) != web_quote:
		_fail("the webhook provider's poll lost its amount: " + str(web_poll))
		return
	_ok("both shipped providers state the amount they authorise (%d / %d sigils)" % [manual_quote, web_quote])

	print("[OK] the processor is the authority for the amount: over/under/silent all refused, agreement pays once")
	quit(0)
