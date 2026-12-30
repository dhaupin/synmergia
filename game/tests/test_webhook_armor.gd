extends SceneTree

## The payment webhook ARMOR receipt (webhook_payment_provider.gd). The
## transport's own once-law is pinned by test_webhook_transport; this suite
## pins the four legs the armor itself owns, each against a real order on a
## real provider board:
##   1. SIGNATURE: malformed envelope, wrong secret and a tampered body all
##      die; an uppercase hex digest is the same digest (headers lowercase).
##   2. FRESHNESS: an envelope older than the window, or from beyond it in
##      the future, dies; a non-numeric timestamp dies; an in-window one
##      passes. The window is what kills a captured transcript.
##   3. IDEMPOTENCE: the FIRST checkout.completed completes the order; a
##      DUPLICATE of the same outcome (a processor retry: same purchase_id,
##      a fresh delivery id) answers "complete" with already_processed set,
##      so a retrying processor sees success, not a refusal. A CONFLICTING
##      terminal event (cancel after paid) is still refused -- money may
##      have moved, and silence there would bury it.
##   4. COMPARE: the constant-time compare answers correctly for equal,
##      same-length-different, different-length and empty digests, and never
##      indexes past an empty buffer.
## Run:
##   godot --headless --path . --script res://tests/test_webhook_armor.gd

const PremiumPath = "res://core/services/premium_shop_service.gd"
const WebhookPath = "res://core/economy/webhook_payment_provider.gd"
const InventoryCompPath = "res://core/components/inventory_component.gd"

const TEST_SECRET := "gWTxRq_+dev~secret~fixture~Ng2qA7"  # test-only fixture value
const BUYER := "armor_probe"

var _shop: Node = null
var _webhook = null
var _wallet = null

func _initialize() -> void:
	_run.call_deferred()

func _fail(msg: String) -> void:
	push_error("FAIL: " + msg)
	quit(1)

func _ok(msg: String) -> void:
	print("[OK] " + msg)

## One signed delivery body for a purchase id.
func _envelope(purchase_id: String, event: String, ts_offset: int = 0, secret: String = TEST_SECRET, tamper: bool = false) -> Dictionary:
	var body := JSON.stringify({"purchase_id": purchase_id, "event": event})
	var ts_text := str(int(Time.get_unix_time_from_system()) + ts_offset)
	var raw: PackedByteArray = body.to_utf8_buffer()
	var signed: PackedByteArray = (ts_text + ".").to_utf8_buffer() + raw
	var digest := _hmac_hex(secret, signed)
	var delivered: PackedByteArray = raw
	if tamper:
		delivered = (body.replace(purchase_id, purchase_id + "x")).to_utf8_buffer()
	return {
		"raw": delivered,
		"headers": {"x-synmergia-signature": "t=%s,v1=%s" % [ts_text, digest]},
	}

func _run() -> void:
	OS.set_environment("PAYMENT_WEBHOOK_SECRET", TEST_SECRET)
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	if inv_svc == null or not inv_svc.has_method("register_inventory"):
		_fail("InventoryService.register_inventory not reachable in script mode")
		return
	_wallet = load(InventoryCompPath).new()
	inv_svc.call("register_inventory", BUYER, _wallet)
	_shop = load(PremiumPath).new()
	_webhook = load(WebhookPath).new()
	_shop.registry().register(_webhook, true)

	# 1. SIGNATURE.
	var pid := _open_order("sigil_100")
	if pid == "":
		return
	var malformed: Dictionary = _webhook.handle_webhook(_envelope(pid, "checkout.completed").raw, {"x-synmergia-signature": "garbage"})
	if str(malformed.get("status")) != "refused":
		_fail("a malformed signature envelope was not refused: " + str(malformed))
		return
	var wrong: Dictionary = _envelope(pid, "checkout.completed", 0, "not-the-secret")
	var wrong_verdict: Dictionary = _webhook.handle_webhook(wrong.raw, wrong.headers)
	if str(wrong_verdict.get("status")) != "refused":
		_fail("a wrong-secret envelope was not refused: " + str(wrong_verdict))
		return
	var tampered: Dictionary = _envelope(pid, "checkout.completed", 0, TEST_SECRET, true)
	var tampered_verdict: Dictionary = _webhook.handle_webhook(tampered.raw, tampered.headers)
	if str(tampered_verdict.get("status")) != "refused":
		_fail("a tampered body was not refused: " + str(tampered_verdict))
		return
	# Uppercase hex is the same digest: headers arrive lowercased by the
	# transport, and the armor lowercases too, so a processor that
	# uppercases its digest still authenticates.
	var good := _envelope(pid, "checkout.completed")
	var upper: Dictionary = good.headers.duplicate()
	var sig := str(upper["x-synmergia-signature"])
	var parts: PackedStringArray = sig.split(",v1=")
	upper["x-synmergia-signature"] = parts[0] + ",v1=" + parts[1].to_upper()
	var upper_verdict: Dictionary = _webhook.handle_webhook(good.raw, upper)
	if str(upper_verdict.get("status")) != "complete":
		_fail("an uppercase hex digest did not authenticate: " + str(upper_verdict))
		return
	_ok("signature: malformed, wrong secret and tampered bodies die; uppercase hex authenticates")

	# 2. FRESHNESS. (Order is already complete from leg 1's uppercase
	# delivery, so a fresh order is opened for each stale probe.)
	var pid2 := _open_order("sigil_100")
	if pid2 == "":
		return
	var stale := _envelope(pid2, "checkout.completed", -301)
	var stale_verdict: Dictionary = _webhook.handle_webhook(stale.raw, stale.headers)
	if str(stale_verdict.get("status")) != "refused" or not str(stale_verdict.get("reason")).to_lower().contains("stale"):
		_fail("a 301 s old envelope was not refused as stale: " + str(stale_verdict))
		return
	var future := _envelope(pid2, "checkout.completed", 301)
	var future_verdict: Dictionary = _webhook.handle_webhook(future.raw, future.headers)
	if str(future_verdict.get("status")) != "refused":
		_fail("an envelope 301 s in the future was not refused: " + str(future_verdict))
		return
	# A non-numeric t is signed (so the HMAC matches) but must still die.
	var body := JSON.stringify({"purchase_id": pid2, "event": "checkout.completed"})
	var raw_bad_ts: PackedByteArray = body.to_utf8_buffer()
	var signed_bad_ts: PackedByteArray = ("not-a-number.").to_utf8_buffer() + raw_bad_ts
	var bad_ts_verdict: Dictionary = _webhook.handle_webhook(raw_bad_ts, {
		"x-synmergia-signature": "t=not-a-number,v1=%s" % _hmac_hex(TEST_SECRET, signed_bad_ts),
	})
	if str(bad_ts_verdict.get("status")) != "refused":
		_fail("a non-numeric timestamp was not refused: " + str(bad_ts_verdict))
		return
	var fresh := _envelope(pid2, "checkout.completed", -10)
	var fresh_verdict: Dictionary = _webhook.handle_webhook(fresh.raw, fresh.headers)
	if str(fresh_verdict.get("status")) != "complete":
		_fail("a 10 s old envelope was refused (the window is too tight): " + str(fresh_verdict))
		return
	_ok("freshness: -301 s and +301 s die, a non-numeric t dies, -10 s passes")

	# 3. IDEMPOTENCE + RETRY. pid2 is now complete. A processor retry is
	# the SAME outcome in a FRESH delivery: same body, re-signed now.
	var retry := _envelope(pid2, "checkout.completed")
	var retry_verdict: Dictionary = _webhook.handle_webhook(retry.raw, retry.headers)
	if str(retry_verdict.get("status")) != "complete":
		_fail("a duplicate checkout.completed was not answered as complete (a retrying processor would loop): " + str(retry_verdict))
		return
	if not bool(retry_verdict.get("already_processed", false)):
		_fail("a duplicate completion did not say it was already processed: " + str(retry_verdict))
		return
	# The books never move twice: the poll leg pays the order exactly once.
	var paid: Dictionary = _shop.poll_purchase(BUYER)
	if str(paid.get("status")) != "complete" or int(paid.get("sigils", 0)) != 100:
		_fail("the poll leg did not pay exactly one order: " + str(paid))
		return
	if int(_wallet.call("get_currency_amount", "currency_concord_sigil")) != 100:
		_fail("the purse took a second grant: %d" % int(_wallet.call("get_currency_amount", "currency_concord_sigil")))
		return
	# A CONFLICTING terminal event is not a retry: a cancel after a paid
	# order must still be refused, or the money would be buried.
	var conflict := _envelope(pid2, "checkout.cancelled")
	var conflict_verdict: Dictionary = _webhook.handle_webhook(conflict.raw, conflict.headers)
	if str(conflict_verdict.get("status")) != "refused":
		_fail("a cancel after payment was not refused (the money would be buried): " + str(conflict_verdict))
		return
	# An unknown purchase id is not an idempotent repeat either.
	var unknown := _envelope("pay_does_not_exist", "checkout.completed")
	var unknown_verdict: Dictionary = _webhook.handle_webhook(unknown.raw, unknown.headers)
	if str(unknown_verdict.get("status")) != "refused":
		_fail("an unknown purchase id was not refused: " + str(unknown_verdict))
		return
	_ok("idempotence: a duplicate completion answers complete+already_processed, the purse stays 100, a conflict still refuses")

	# 4. COMPARE.
	if not _webhook._constant_time_equal("", ""):
		_fail("two empty digests compared unequal")
		return
	if not _webhook._constant_time_equal("abc123", "abc123"):
		_fail("equal digests compared unequal")
		return
	if _webhook._constant_time_equal("abc123", "abc124"):
		_fail("same-length different digests compared equal")
		return
	if _webhook._constant_time_equal("abc123", "abc12"):
		_fail("different-length digests compared equal")
		return
	if _webhook._constant_time_equal("", "abc123") or _webhook._constant_time_equal("abc123", ""):
		_fail("an empty digest compared equal to a non-empty one (or crashed)")
		return
	_ok("compare: equal, same-length-different, different-length and empty all answer correctly")

	OS.set_environment("PAYMENT_WEBHOOK_SECRET", "")
	inv_svc.call("unregister_inventory", BUYER)
	print("WEBHOOK-ARMOR-ALL-OK")
	quit(0)

## Opens one pending order for the probe buyer and returns its id ("" on a
## refusal, after reporting it).
func _open_order(sku_id: String) -> String:
	var existing: Dictionary = _shop.get_open_order(BUYER)
	if not existing.is_empty():
		_shop.cancel_purchase(BUYER)
	var checkout: Dictionary = _shop.begin_purchase(BUYER, sku_id)
	if not bool(checkout.get("success", false)):
		_fail("the armor probe checkout was refused: " + str(checkout.get("value")))
		return ""
	return str(_shop.get_open_order(BUYER).get("purchase_id", ""))

func _hmac_hex(secret: String, bytes: PackedByteArray) -> String:
	var hmac := HMACContext.new()
	hmac.start(HashingContext.HASH_SHA256, secret.to_utf8_buffer())
	hmac.update(bytes)
	return hmac.finish().hex_encode()
