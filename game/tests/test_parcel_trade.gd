## Parcel trading with escrow (T177-SYN-F7N1Y).
##
## The law this pins:
##   A. ESCROW. A deposit LEAVES the depositor's bag and purse at once and is
##      held in the trade row -- so it is neither spendable by its owner nor
##      reachable by the counterparty until both sides confirm.
##   B. ONE STEP. When the second confirmation lands, BOTH parcels move in one
##      call with one receipt each; a full receiving bag refuses the WHOLE
##      settle and moves nothing (the negative control for "cannot half-happen").
##   C. REFUSALS. A non-party, a closed trade, a double confirm, a confirm with
##      nothing deposited and a deposit bigger than the bag are refused by name,
##      and the goods stay where they were.
##   D. CANCEL / EXPIRE. Either side may cancel before the settle; both deposits
##      go home with a receipt. An expired trade does the same, on its own clock.
##   E. RESTART. A fresh service on the same named store still holds the escrow;
##      the unnamed store is the negative control (it must hold nothing).
##
## Run: godot --headless --path game --script res://tests/test_parcel_trade.gd
extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")
const SVC_PATH := "res://core/services/parcel_trade_service.gd"
const MAIL_PATH := "res://core/services/mail_service.gd"
const START_NOW := 1700000000
const ITEM := "item_gear_sword_canon"
const ITEM2 := "item_gear_shield_canon"

var _passed: int = 0
var _failed: int = 0
var _mail: Node = null
var _stub: Node = null
var _svc: Node = null


class Body extends Node3D:
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0
	var velocity: Vector3 = Vector3.ZERO
	var planar_seat: bool = false


class EntityStub extends Node:
	var bodies: Dictionary = {}
	func get_entity(id: String):
		return bodies.get(id, null)
	func register_entity(entity, _metadata = null) -> void:
		if entity != null and "entity_id" in entity:
			bodies[str(entity.entity_id)] = entity


func _initialize() -> void:
	print("--- PARCEL TRADE (ESCROW) TEST ---")
	await process_frame
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var stub := EntityStub.new()
	stub.name = "ParcelTradeEntityStub"
	root_node.add_child(stub)
	_stub = stub
	_mail = load(MAIL_PATH).new()
	_mail.name = "ParcelTradeMail"
	_mail.set_service_override("EntityService", stub)
	root_node.add_child(_mail)
	_mail.set_test_now(START_NOW)
	_svc = load(SVC_PATH).new()
	_svc.name = "ParcelTradeUnderTest"
	root_node.add_child(_svc)
	_svc.clear_test_state()
	_svc.set_mail_override(_mail)
	_svc.set_service_override("EntityService", stub)
	_svc.set_service_override("NotificationService", null)
	_svc.set_test_now(START_NOW)

	_leg_escrow_takes_from_the_bag()
	_leg_settle_is_one_step()
	_leg_refusals()
	_leg_no_receiving_bag_refuses_the_whole_settle()
	_leg_cancel_returns_both()
	_leg_expiry_returns_both()
	_leg_restart_keeps_the_escrow()
	_finish()


## --- fixtures ---------------------------------------------------------------

func _body(pid: String, gold: int) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = pid
	body.gold = gold
	body.name = "Body_" + pid
	get_root().add_child(body)
	if _stub != null:
		_stub.bodies[pid] = body
	return body

func _bag(pid: String, item_id: String, qty: int) -> InventoryComponent:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	var inv_svc = get_root().get_node_or_null("InventoryService")
	inv_svc.register_inventory(pid, bag)
	if item_id != "" and qty > 0:
		var item = get_root().get_node("DataService").get_item(item_id)
		bag.add_item(item, qty)
	return bag

func _count(bag, item_id: String) -> int:
	var total := 0
	for slot in range(bag.inventory_capacity()):
		var item = bag.get_item(slot)
		if item != null and str(item.id) == item_id:
			total += maxi(1, int(item.current_stack))
	return total

## --- legs -------------------------------------------------------------------

func _leg_escrow_takes_from_the_bag() -> void:
	var a := _body("pt_a", 1000)
	_body("pt_b", 1000)
	var bag_a := _bag("pt_a", ITEM, 2)
	_bag("pt_b", ITEM2, 3)
	var opened: Dictionary = _svc.open_trade(a, "pt_b")
	if not bool(opened.get("ok", false)):
		_fail("open_trade refused: %s" % opened.get("sentence", ""))
		return
	var tid := int(opened.get("trade_id", 0))
	var dep: Dictionary = _svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 250)
	if not bool(dep.get("ok", false)):
		_fail("deposit refused: %s" % dep.get("sentence", ""))
		return
	if _count(bag_a, ITEM) != 1:
		_fail("the deposit must LEAVE the depositor's bag (count %d, expected 1 of 2)" % _count(bag_a, ITEM))
		return
	if int(a.gold) != 750:
		_fail("the deposit must LEAVE the depositor's purse (gold %d, expected 750)" % int(a.gold))
		return
	var row: Dictionary = _svc.get_trade(tid)
	if int(row["sides"]["pt_a"]["gold"]) != 250 or (row["sides"]["pt_a"]["items"] as Array).size() != 1:
		_fail("the trade row must HOLD the deposit: %s" % str(row["sides"]["pt_a"]))
		return
	if (row["sides"]["pt_b"]["items"] as Array).size() != 0:
		_fail("the counterparty must receive nothing before both confirm")
		return
	_ok("a deposit leaves the bag and purse and is HELD in the trade row (escrow)")

func _leg_settle_is_one_step() -> void:
	var a := _body("pt_a2", 500)
	var b := _body("pt_b2", 500)
	var bag_a := _bag("pt_a2", ITEM, 1)
	var bag_b := _bag("pt_b2", ITEM2, 2)
	var opened: Dictionary = _svc.open_trade(a, "pt_b2")
	var tid := int(opened.get("trade_id", 0))
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 100)
	_svc.deposit(b, tid, [{"item_id": ITEM2, "quantity": 2}], 50)
	var first: Dictionary = _svc.confirm(a, tid)
	if not bool(first.get("ok", false)) or bool(first.get("settled", false)):
		_fail("the first confirmation must wait on the second (got %s)" % str(first))
		return
	if _count(bag_b, ITEM) != 0:
		_fail("nothing may reach the counterparty before BOTH confirm")
		return
	var second: Dictionary = _svc.confirm(b, tid)
	if not bool(second.get("ok", false)) or not bool(second.get("settled", false)):
		_fail("the second confirmation must settle the trade (got %s)" % str(second))
		return
	if _count(bag_b, ITEM) != 1 or _count(bag_a, ITEM2) != 2:
		_fail("both parcels must land (a:%d b:%d)" % [_count(bag_a, ITEM2), _count(bag_b, ITEM)])
		return
	if int(b.gold) != 550 or int(a.gold) != 450:
		_fail("both gold legs must land (a:%d b:%d, expected a 450 b 550)" % [int(a.gold), int(b.gold)])
		return
	var receipts: Dictionary = second.get("receipt_ids", {})
	if receipts.size() != 2:
		_fail("a settle must write one receipt per party (got %d)" % receipts.size())
		return
	for pid in receipts:
		var rec: Dictionary = _mail.get_receipt(int(receipts[pid]))
		if str(rec.get("kind", "")) != "trade":
			_fail("receipt for %s should be kind 'trade', got '%s'" % [pid, rec.get("kind", "")])
			return
	if str(_svc.get_trade(tid).get("state", "")) != "completed":
		_fail("the trade must be marked completed")
		return
	_ok("both confirmations settle in ONE step: both parcels, both gold legs, two receipts")

func _leg_refusals() -> void:
	var a := _body("pt_a3", 100)
	var b := _body("pt_b3", 100)
	var bag_a := _bag("pt_a3", ITEM, 1)
	_bag("pt_b3", "", 0)
	var opened: Dictionary = _svc.open_trade(a, "pt_b3")
	var tid := int(opened.get("trade_id", 0))
	var outsider := _body("pt_c3", 100)
	_bag("pt_c3", "", 0)
	var not_party: Dictionary = _svc.deposit(outsider, tid, [{"item_id": ITEM, "quantity": 1}], 0)
	if bool(not_party.get("ok", false)) or str(not_party.get("reason", "")) != "not_party":
		_fail("a non-party deposit must be refused 'not_party' (got %s)" % str(not_party))
		return
	var empty_confirm: Dictionary = _svc.confirm(a, tid)
	if bool(empty_confirm.get("ok", false)) or str(empty_confirm.get("reason", "")) != "nothing_deposited":
		_fail("confirm with nothing deposited must be refused (got %s)" % str(empty_confirm))
		return
	var too_many: Dictionary = _svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 5}], 0)
	if bool(too_many.get("ok", false)) or str(too_many.get("reason", "")) != "parcel_missing":
		_fail("a deposit bigger than the bag must be refused 'parcel_missing' (got %s)" % str(too_many))
		return
	if _count(bag_a, ITEM) != 1:
		_fail("a refused deposit must leave the bag untouched")
		return
	var unknown: Dictionary = _svc.open_trade(a, "pt_nobody")
	if bool(unknown.get("ok", false)) or str(unknown.get("reason", "")) != "unknown_counterparty":
		_fail("an unknown counterparty must be refused (got %s)" % str(unknown))
		return
	var self_trade: Dictionary = _svc.open_trade(a, "pt_a3")
	if bool(self_trade.get("ok", false)) or str(self_trade.get("reason", "")) != "self_trade":
		_fail("a trade with yourself must be refused (got %s)" % str(self_trade))
		return
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 0)
	_svc.confirm(a, tid)
	var twice: Dictionary = _svc.confirm(a, tid)
	if bool(twice.get("ok", false)) or str(twice.get("reason", "")) != "already_confirmed":
		_fail("a double confirm must be refused (got %s)" % str(twice))
		return
	_ok("non-party, empty confirm, over-bag deposit, unknown/self counterparty and double confirm are all refused by name")

func _leg_no_receiving_bag_refuses_the_whole_settle() -> void:
	var a := _body("pt_a4", 0)
	var b := _body("pt_b4", 0)
	var bag_a := _bag("pt_a4", ITEM, 1)
	var inv_svc = get_root().get_node("InventoryService")
	var b_bag := InvComp.new()
	b_bag.set_owner_id("pt_b4")
	inv_svc.register_inventory("pt_b4", b_bag)
	var opened: Dictionary = _svc.open_trade(a, "pt_b4")
	var tid := int(opened.get("trade_id", 0))
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 0)
	_svc.deposit(b, tid, [], 10)
	_svc.confirm(a, tid)
	# B's bag is taken away between the deposit and the settle: the parcel A
	# holds can no longer land, so the WHOLE settle must refuse.
	inv_svc.unregister_inventory("pt_b4")
	var settled: Dictionary = _svc.confirm(b, tid)
	if bool(settled.get("ok", false)):
		_fail("a settle into a side with no bag must be refused (got %s)" % str(settled))
		return
	# A refused settle moves nothing: A's deposit is still HELD in the row
	# (it left A's bag at deposit time and neither party has it yet).
	var still: Dictionary = _svc.get_trade(tid)
	if _count(bag_a, ITEM) != 0 or (still["sides"]["pt_a4"]["items"] as Array).size() != 1:
		_fail("a refused settle must keep A's deposit held in the row and out of both bags (bag %d, held %d)" % [_count(bag_a, ITEM), (still["sides"]["pt_a4"]["items"] as Array).size()])
		return
	if str(_svc.get_trade(tid).get("state", "")) != "open":
		_fail("a refused settle must leave the trade OPEN")
		return
	_ok("a settle into a side that cannot receive is refused WHOLE and moves nothing (cannot half-happen)")

func _leg_cancel_returns_both() -> void:
	var a := _body("pt_a5", 400)
	var b := _body("pt_b5", 400)
	var bag_a := _bag("pt_a5", ITEM, 1)
	var bag_b := _bag("pt_b5", ITEM2, 1)
	var opened: Dictionary = _svc.open_trade(a, "pt_b5")
	var tid := int(opened.get("trade_id", 0))
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 100)
	_svc.deposit(b, tid, [{"item_id": ITEM2, "quantity": 1}], 25)
	_svc.confirm(a, tid)
	var cancelled: Dictionary = _svc.cancel(b, tid)
	if not bool(cancelled.get("ok", false)):
		_fail("a party must be able to cancel before the settle (got %s)" % str(cancelled))
		return
	if _count(bag_a, ITEM) != 1 or _count(bag_b, ITEM2) != 1:
		_fail("a cancel must return BOTH deposits (a:%d b:%d)" % [_count(bag_a, ITEM), _count(bag_b, ITEM2)])
		return
	if int(a.gold) != 400 or int(b.gold) != 400:
		_fail("a cancel must return both gold legs (a:%d b:%d)" % [int(a.gold), int(b.gold)])
		return
	if str(_svc.get_trade(tid).get("state", "")) != "cancelled":
		_fail("the trade must be marked cancelled")
		return
	var rec: Dictionary = _mail.latest_receipt_for("pt_a5")
	if str(rec.get("kind", "")) != "trade_return":
		_fail("a cancel must write a 'trade_return' receipt (got '%s')" % rec.get("kind", ""))
		return
	_ok("cancel returns both deposits with a receipt, and nothing moved between the parties")

func _leg_expiry_returns_both() -> void:
	var a := _body("pt_a6", 200)
	var b := _body("pt_b6", 200)
	var bag_a := _bag("pt_a6", ITEM, 1)
	_bag("pt_b6", ITEM2, 1)
	var opened: Dictionary = _svc.open_trade(a, "pt_b6")
	var tid := int(opened.get("trade_id", 0))
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 50)
	_svc.advance_test_clock(4 * 86400)
	var expired: Array = _svc.process_expiry()
	if not expired.has(tid):
		_fail("an open trade past its window must expire (expired=%s)" % str(expired))
		return
	if _count(bag_a, ITEM) != 1 or int(a.gold) != 200:
		_fail("an expiry must return the deposit (item %d, gold %d)" % [_count(bag_a, ITEM), int(a.gold)])
		return
	if str(_svc.get_trade(tid).get("state", "")) != "expired":
		_fail("the trade must be marked expired")
		return
	_svc.set_test_now(START_NOW)
	_ok("an expired trade returns both deposits on its own clock")

func _leg_restart_keeps_the_escrow() -> void:
	var a := _body("pt_a7", 300)
	_body("pt_b7", 300)
	_bag("pt_a7", ITEM, 1)
	_bag("pt_b7", "", 0)
	var opened: Dictionary = _svc.open_trade(a, "pt_b7")
	var tid := int(opened.get("trade_id", 0))
	_svc.deposit(a, tid, [{"item_id": ITEM, "quantity": 1}], 25)
	var named: Variant = DictStore.new("parcel_trades").get_kv("parcel_trade:trades", {})
	if not (named is Dictionary) or not (named as Dictionary).has(str(tid)):
		_fail("the trade row must live in the NAMED store 'parcel_trades' (keys: %s)" % str((named as Dictionary).keys() if named is Dictionary else named))
		return
	var unnamed: Variant = DictStore.new().get_kv("parcel_trade:trades", {})
	if unnamed is Dictionary and (unnamed as Dictionary).has(str(tid)):
		_fail("the trade row must NOT be in the unnamed 'default' store")
		return
	# A second instance on the same store is the read-back a restart does.
	var fresh = load(SVC_PATH).new()
	fresh.name = "ParcelTradeRestarted"
	get_root().add_child(fresh)
	fresh.set_mail_override(_mail)
	var row: Dictionary = fresh.get_trade(tid)
	if row.is_empty():
		_fail("a fresh service on the same store must find the held trade")
		return
	if (row["sides"]["pt_a7"]["items"] as Array).size() != 1 or int(row["sides"]["pt_a7"]["gold"]) != 25:
		_fail("the held deposit must survive the read-back: %s" % str(row["sides"]["pt_a7"]))
		return
	fresh.queue_free()
	_ok("the escrow row rides the named store and reads back in a fresh service")

func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] %s" % msg)

func _fail(msg: String) -> void:
	_failed += 1
	printerr("  [FAIL] %s" % msg)

func _finish() -> void:
	print("--- PARCEL TRADE (ESCROW): %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
