## Regression test: durable player mail, parcels, cash on delivery and expiry
## (T130-SYN-FTCCZ).
##
##   A. SETUP. Sender and receiver bodies with purses and bags.
##   B. SEND + CLAIM. A letter with a parcel and cash: parcel leaves the sender
##      bag, mail lands in the receiver mailbox (sender, subject, attachment),
##      claim delivers the letter, parcel and cash intact; both parties can
##      read the receipt. A letter with nothing attached lists as no attachment.
##   C. REFUSALS. Unknown recipient, empty letter and parcel, more cash than the
##      sender has, parcel over the size limit and a full mailbox are refused
##      with the reason; mailboxes, gold and bags stay unchanged.
##   D. COD. The receiver pays the price out of their purse in one step and the
##      sender is paid; a short-purse claim is refused with the parcel still
##      held; a double claim is refused and moves no gold.
##   E. EXPIRY. An unclaimed mail past EXPIRY_DAYS returns to the sender with
##      the parcel and cash intact and a receipt both parties can read; the
##      sender can then claim the returned parcel and cash.
##   F. RESTART. A fresh service on the same store shows the mailbox and its
##      contents and the receipts.
##
## Run: godot --headless --path . --script res://tests/test_mail_service.gd

extends SceneTree

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const InvComp = preload("res://core/components/inventory_component.gd")
const SVC_PATH := "res://core/services/mail_service.gd"
const DurableRestart = preload("res://tests/durable_restart.gd")

const SENDER := "mail_sender"
const RECEIVER := "mail_receiver"
const PAUPER := "mail_pauper"
const FULL_TARGET := "mail_full_target"
const START_NOW := 1700000000

var _passed: int = 0
var _failed: int = 0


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


func _init() -> void:
	# A child of DurableRestart runs ONE scenario and quits; the suite only runs
	# in the parent, so a two-process receipt cannot recurse.
	var scenario := DurableRestart.child_scenario()
	if not scenario.is_empty():
		call_deferred("_run_child", scenario)
		return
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
	print("--- MAIL SERVICE: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _body(root_node: Node, pid: String, shown: String, gold: int) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = shown
	body.gold = gold
	body.name = "Body_" + pid
	root_node.add_child(body)
	return body


func _bag(pid: String, inv_svc: Node) -> InventoryComponent:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	inv_svc.register_inventory(pid, bag)
	return bag


func _bag_count(bag, item_id: String) -> int:
	var total := 0
	for slot in range(bag.inventory_capacity()):
		var item = bag.get_item(slot)
		if item != null and str(item.id) == item_id:
			total += maxi(1, int(item.current_stack))
	return total


func _mailboxes_snapshot(store_name: String) -> String:
	return str(DictStore.new(store_name).get_kv("mail:mailboxes", {}))


func _find_row(rows: Array, mail_id: int) -> Dictionary:
	for row in rows:
		if int((row as Dictionary).get("id", -1)) == mail_id:
			return row as Dictionary
	return {}


## One scenario, run in a child process by DurableRestart: `write` sends a mail
## into the named durable store, `read` looks for it in a LATER process, and the
## `-default` pair is the negative control (the same two processes, the unnamed
## store -- which is plain memory and must lose the row).
func _run_child(scenario: Array) -> void:
	OS.set_environment("SYN_DURABLE", "1")
	var root_node := get_root()
	var bf = root_node.get_node_or_null("BackendFactory")
	if bf == null:
		DurableRestart.child_answer({"error": "no BackendFactory autoload"})
		quit(1)
		return
	# The autoloads may have booted before the env was read; boot again so the
	# named stores open their snapshot in THIS process.
	bf.boot_defaults()
	var mode := str(scenario[0])
	var nonce := str(scenario[1]) if scenario.size() > 1 else ""
	var Svc = load(SVC_PATH)
	var subject := "Restart receipt " + nonce
	if mode == "write-default" or mode == "read-default":
		var plain := DictStore.new()
		if mode == "write-default":
			plain.set_kv("mail:probe", subject)
			DurableRestart.child_answer({"mode": mode, "nonce": nonce, "snapshots": _snapshots_on("default")})
			quit(0)
			return
		var seen: Variant = plain.get_kv("mail:probe", null)
		DurableRestart.child_answer({"mode": mode, "nonce": nonce, "found": seen != null,
			"subject": str(seen), "snapshots": _snapshots_on("default")})
		quit(0)
		return
	var stub := EntityStub.new()
	stub.name = "MailChildStub"
	root_node.add_child(stub)
	var svc = Svc.new()
	svc.name = "MailChildSvc"
	svc.set_service_override("EntityService", stub)
	root_node.add_child(svc)
	var sender := _body(root_node, SENDER, "Sender One", 1000)
	var receiver := _body(root_node, RECEIVER, "Receiver Two", 500)
	stub.bodies[SENDER] = sender
	stub.bodies[RECEIVER] = receiver
	if mode == "write":
		var sent: Dictionary = svc.send_mail(sender, RECEIVER, subject, "Written by one process.", [], 25)
		DurableRestart.child_answer({"mode": mode, "nonce": nonce, "sent": bool(sent.get("ok", false)),
			"mail_id": int(sent.get("mail_id", 0)), "receipt_id": int(sent.get("receipt_id", 0)),
			"snapshots": _snapshots_on()})
		quit(0 if bool(sent.get("ok", false)) else 1)
		return
	var hit: Dictionary = {}
	for row in svc.list_mailbox(RECEIVER):
		if str((row as Dictionary).get("subject", "")) == subject:
			hit = row as Dictionary
	var receipt: Dictionary = svc.latest_receipt_for(RECEIVER)
	DurableRestart.child_answer({"mode": mode, "nonce": nonce, "found": not hit.is_empty(),
		"subject": str(hit.get("subject", "")), "cash": int(hit.get("cash", 0)),
		"receipt_id": int(receipt.get("id", 0)), "receipt_kind": str(receipt.get("kind", "")),
		"snapshots": _snapshots_on()})
	quit(0 if not hit.is_empty() else 1)


## Did THIS child ride the snapshotting store (not plain memory)?
func _snapshots_on(store_name: String = "mail") -> Dictionary:
	return DurableRestart.snapshots_on(store_name, get_root())


func _run() -> void:
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var Svc = load(SVC_PATH)
	if Svc == null:
		_fail("mail_service.gd did not load")
		_finish()
		return
	var store_name := str(Svc.STORE_NAME)
	DictStore.new(store_name).set_kv("mail:mailboxes", {})
	DictStore.new(store_name).set_kv("mail:receipts", [])
	var stub := EntityStub.new()
	stub.name = "MailEntityStub"
	root_node.add_child(stub)
	var svc = Svc.new()
	svc.name = "MailTestSvc"
	svc.set_service_override("EntityService", stub)
	root_node.add_child(svc)
	await process_frame
	await process_frame
	svc.clear_test_state()
	svc.set_service_override("EntityService", stub)
	svc.set_test_now(START_NOW)
	_ok("mail service instance up")

	# --- A. setup -------------------------------------------------------------
	var sender := _body(root_node, SENDER, "Sender One", 1000)
	var receiver := _body(root_node, RECEIVER, "Receiver Two", 500)
	var pauper := _body(root_node, PAUPER, "Pauper Three", 50)
	var full_target := _body(root_node, FULL_TARGET, "Full Box", 100)
	for b in [sender, receiver, pauper, full_target]:
		stub.bodies[b.entity_id] = b
	var sender_bag := _bag(SENDER, inv_svc)
	var receiver_bag := _bag(RECEIVER, inv_svc)
	var pauper_bag := _bag(PAUPER, inv_svc)
	_bag(FULL_TARGET, inv_svc)
	var anvil = ds.get_item("furn_anvil_iron")
	var bed = ds.get_item("furn_plank_bed")
	if anvil == null or bed == null:
		_fail("fixture items missing from the catalog")
		_finish()
		return
	sender_bag.add_item(bed, 1)
	sender_bag.add_item(bed, 1)
	sender_bag.add_item(bed, 1)
	sender_bag.add_item(anvil, 1)
	sender_bag.add_item(anvil, 1)
	sender_bag.add_item(anvil, 1)
	_check(_bag_count(sender_bag, "furn_plank_bed") == 3 and _bag_count(sender_bag, "furn_anvil_iron") == 3,
		"sender carries 3 beds and 3 anvils", "bag not seeded")

	# --- B. send + claim with parcel and letter intact ------------------------
	var letter_text := "Here is a bed and an anvil for your new hall."
	var sent: Dictionary = svc.send_mail(sender, RECEIVER, "Care package", letter_text,
		[{"item_id": "furn_plank_bed", "quantity": 1}, {"item_id": "furn_anvil_iron", "quantity": 1}], 40, 0)
	var mail_id := int(sent.get("mail_id", 0))
	var send_ok: bool = bool(sent.get("ok", false)) and mail_id > 0 \
		and int(sender.gold) == 960 \
		and _bag_count(sender_bag, "furn_plank_bed") == 2 \
		and _bag_count(sender_bag, "furn_anvil_iron") == 2
	_check(send_ok,
		"send takes 40 gold and the two parcel items from the sender (gold 1000 -> 960) and writes mail #%d" % mail_id,
		"sent=%s gold=%d beds=%d anvils=%d" % [str(sent), int(sender.gold),
			_bag_count(sender_bag, "furn_plank_bed"), _bag_count(sender_bag, "furn_anvil_iron")])
	var letter_only: Dictionary = svc.send_mail(sender, RECEIVER, "Hello there", "Just a note, nothing attached.")
	var letter_only_id := int(letter_only.get("mail_id", 0))
	var rows: Array = svc.list_mailbox(RECEIVER)
	var row := _find_row(rows, mail_id)
	var letter_row := _find_row(rows, letter_only_id)
	_check(bool(letter_only.get("ok", false)) and not row.is_empty() \
			and str(row.get("sender_id", "")) == SENDER \
			and str(row.get("subject", "")) == "Care package" \
			and bool(row.get("has_attachment", false)) \
			and int(row.get("parcel_items", 0)) == 2 \
			and int(row.get("cash", 0)) == 40 \
			and not bool(row.get("cod", false)) \
			and not letter_row.is_empty() and not bool(letter_row.get("has_attachment", true)) \
			and str(letter_row.get("subject", "")) == "Hello there",
		"the mailbox list shows sender, subject and whether anything is attached (%d mail)" % rows.size(),
		"rows=%s" % str(rows))
	var sender_gold_before_claim := int(sender.gold)
	var receiver_gold_before_claim := int(receiver.gold)
	var claim: Dictionary = svc.claim_mail(receiver, mail_id)
	var claim_receipt: Dictionary = claim.get("receipt", {})
	var claim_ok: bool = bool(claim.get("ok", false)) \
		and int(receiver.gold) == receiver_gold_before_claim + 40 \
		and int(sender.gold) == sender_gold_before_claim \
		and _bag_count(receiver_bag, "furn_plank_bed") == 1 \
		and _bag_count(receiver_bag, "furn_anvil_iron") == 1 \
		and str(_find_row(svc.list_mailbox(RECEIVER), mail_id).get("status", "")) == "claimed"
	_check(claim_ok,
		"claim delivers the letter, both parcel items and the 40 gold cash intact; the mail reads claimed",
		"claim=%s receiver_gold=%d beds=%d anvils=%d" % [str(claim), int(receiver.gold),
			_bag_count(receiver_bag, "furn_plank_bed"), _bag_count(receiver_bag, "furn_anvil_iron")])
	var claim_mail: Dictionary = claim.get("mail", {})
	_check(str(claim_mail.get("letter", "")) == letter_text \
			and str(claim_mail.get("subject", "")) == "Care package" \
			and (claim_mail.get("parcel", []) as Array).size() == 2,
		"the claimed mail keeps the letter text, subject and parcel record intact",
		"mail=%s" % str(claim_mail))
	var rid := int(claim.get("receipt_id", 0))
	var sender_sees: bool = svc.receipts_for(SENDER).any(func(r): return int(r.get("id", -1)) == rid)
	var receiver_sees: bool = svc.receipts_for(RECEIVER).any(func(r): return int(r.get("id", -1)) == rid)
	var receipt_text: String = svc.format_receipt(claim_receipt)
	_check(rid > 0 and sender_sees and receiver_sees \
			and str(claim_receipt.get("kind", "")) == "claim" \
			and receipt_text.contains("From: " + SENDER) \
			and receipt_text.contains("To: " + RECEIVER) \
			and receipt_text.contains("Parcel: 1 x furn_plank_bed") \
			and receipt_text.contains("Cash: 40 gold"),
		"one claim receipt #%d is readable by both sender and receiver and names the parcel and cash" % rid,
		"rid=%d sender=%s receiver=%s text=%s" % [rid, str(sender_sees), str(receiver_sees), receipt_text])

	# --- C. clean refusals ----------------------------------------------------
	var boxes_before := _mailboxes_snapshot(str(Svc.STORE_NAME))
	var sender_gold_ref := int(sender.gold)
	var sender_bed_ref := _bag_count(sender_bag, "furn_plank_bed")
	var unknown_rec: Dictionary = svc.send_mail(sender, "nobody_known", "Hi", "Hello?")
	var empty_rec: Dictionary = svc.send_mail(sender, RECEIVER, "Empty", "   ", [])
	var over_cash: Dictionary = svc.send_mail(sender, RECEIVER, "Too rich", "Cash I do not have.", [], sender_gold_ref + 1, 0)
	var too_big: Dictionary = svc.send_mail(sender, RECEIVER, "Big parcel", "Too many things.",
		[{"item_id": "furn_plank_bed", "quantity": svc.parcel_limit() + 1}], 0, 0)
	var refusals_ok: bool = str(unknown_rec.get("reason", "")) == "unknown_recipient" \
		and str(empty_rec.get("reason", "")) == "empty_mail" \
		and str(over_cash.get("reason", "")) == "insufficient_gold" \
		and str(too_big.get("reason", "")) == "parcel_too_large" \
		and not bool(unknown_rec.get("ok", true)) and not bool(empty_rec.get("ok", true)) \
		and not bool(over_cash.get("ok", true)) and not bool(too_big.get("ok", true)) \
		and str(unknown_rec.get("sentence", "")) != "" and str(empty_rec.get("sentence", "")) != "" \
		and str(over_cash.get("sentence", "")) != "" and str(too_big.get("sentence", "")) != "" \
		and str(unknown_rec.get("receipt", {}).get("reason", "")) == "unknown_recipient" \
		and not bool(unknown_rec.get("receipt", {}).get("ok", true))
	_check(refusals_ok,
		"unknown recipient, empty letter+parcel, short purse and oversized parcel are refused with their reason and a receipt",
		"unknown=%s empty=%s cash=%s big=%s" % [str(unknown_rec.get("reason")), str(empty_rec.get("reason")),
			str(over_cash.get("reason")), str(too_big.get("reason"))])
	var boxes_after_refusals := _mailboxes_snapshot(str(Svc.STORE_NAME))
	_check(boxes_after_refusals == boxes_before and int(sender.gold) == sender_gold_ref \
			and _bag_count(sender_bag, "furn_plank_bed") == sender_bed_ref,
		"the four refusals left the mailboxes, the gold and the sender bag byte-for-byte unchanged",
		"boxes changed or gold/bag moved")
	# A full mailbox refuses the next send without touching the box.
	var filled := 0
	for i in range(svc.mailbox_capacity()):
		var fill: Dictionary = svc.send_mail(sender, FULL_TARGET, "Note %d" % i, "Filling the mailbox.")
		if bool(fill.get("ok", false)):
			filled += 1
	var full_before := _mailboxes_snapshot(str(Svc.STORE_NAME))
	var full_gold_before := int(sender.gold)
	var full_rec: Dictionary = svc.send_mail(sender, FULL_TARGET, "One too many", "No room.")
	_check(filled == svc.mailbox_capacity() and str(full_rec.get("reason", "")) == "mailbox_full" \
			and not bool(full_rec.get("ok", true)) and svc.mailbox_count(FULL_TARGET) == svc.mailbox_capacity() \
			and _mailboxes_snapshot(str(Svc.STORE_NAME)) == full_before and int(sender.gold) == full_gold_before,
		"a full mailbox (%d mails) refuses the next send (mailbox_full); the box and gold stay unchanged" % svc.mailbox_capacity(),
		"filled=%d answer=%s count=%d" % [filled, str(full_rec), svc.mailbox_count(FULL_TARGET)])
	# --- D. cash on delivery --------------------------------------------------
	var sender_gold_cod := int(sender.gold)
	var receiver_gold_cod := int(receiver.gold)
	var cod_sent: Dictionary = svc.send_mail(sender, RECEIVER, "COD bed", "Pay on delivery.",
		[{"item_id": "furn_plank_bed", "quantity": 1}], 0, 250)
	var cod_id := int(cod_sent.get("mail_id", 0))
	var cod_row := _find_row(svc.list_mailbox(RECEIVER), cod_id)
	_check(bool(cod_sent.get("ok", false)) and bool(cod_row.get("cod", false)) \
			and int(cod_row.get("cod_price", 0)) == 250 \
			and int(sender.gold) == sender_gold_cod and int(receiver.gold) == receiver_gold_cod,
		"a parcel marked COD for 250 gold sits unclaimed; no gold moves at send",
		"sent=%s row=%s" % [str(cod_sent.get("ok")), str(cod_row)])
	var cod_claim: Dictionary = svc.claim_mail(receiver, cod_id)
	var cod_receipt: Dictionary = cod_claim.get("receipt", {})
	var cod_ok: bool = bool(cod_claim.get("ok", false)) \
		and int(receiver.gold) == receiver_gold_cod - 250 \
		and int(sender.gold) == sender_gold_cod + 250 \
		and int(cod_claim.get("gold_moved", 0)) == 250 \
		and int(receiver.gold) + int(sender.gold) == receiver_gold_cod + sender_gold_cod \
		and int(cod_receipt.get("gold_moved", 0)) == 250 \
		and _bag_count(receiver_bag, "furn_plank_bed") == 2
	_check(cod_ok,
		"the COD claim moves 250 gold from the receiver (%d -> %d) to the sender (%d -> %d) in one step; the parcel lands" % [
			receiver_gold_cod, int(receiver.gold), sender_gold_cod, int(sender.gold)],
		"answer=%s receiver=%d sender=%d bag_beds=%d" % [str(cod_claim.get("ok")), int(receiver.gold),
			int(sender.gold), _bag_count(receiver_bag, "furn_plank_bed")])
	var cod_rid := int(cod_claim.get("receipt_id", 0))
	_check(cod_rid > 0 \
			and svc.receipts_for(SENDER).any(func(r): return int(r.get("id", -1)) == cod_rid) \
			and svc.receipts_for(RECEIVER).any(func(r): return int(r.get("id", -1)) == cod_rid) \
			and str(cod_receipt.get("kind", "")) == "claim" \
			and int(cod_receipt.get("cod_price", 0)) == 250,
		"the COD claim writes receipt #%d readable by both parties" % cod_rid,
		"rid=%d receipt=%s" % [cod_rid, str(cod_receipt)])
	# Short purse: a COD parcel the pauper cannot afford stays held.
	var pauper_gold_before := int(pauper.gold)
	var sender_gold_short := int(sender.gold)
	var pauper_anvil_before := _bag_count(pauper_bag, "furn_anvil_iron")
	var short_sent: Dictionary = svc.send_mail(sender, PAUPER, "COD anvil", "Pay 400 on delivery.",
		[{"item_id": "furn_anvil_iron", "quantity": 1}], 0, 400)
	var short_id := int(short_sent.get("mail_id", 0))
	var short_claim: Dictionary = svc.claim_mail(pauper, short_id)
	var short_row := _find_row(svc.list_mailbox(PAUPER), short_id)
	_check(bool(short_sent.get("ok", false)) and str(short_claim.get("reason", "")) == "insufficient_gold" \
			and not bool(short_claim.get("ok", true)) and int(pauper.gold) == pauper_gold_before \
			and int(sender.gold) == sender_gold_short \
			and _bag_count(pauper_bag, "furn_anvil_iron") == pauper_anvil_before \
			and not short_row.is_empty() and str(short_row.get("status", "")) == "unclaimed" \
			and str(short_row.get("subject", "")) == "COD anvil",
		"a COD claim the receiver cannot afford (50 < 400) is refused (insufficient_gold); the parcel is still held and no gold moves",
		"claim=%s pauper_gold=%d sender_gold=%d row=%s" % [str(short_claim), int(pauper.gold),
			int(sender.gold), str(short_row)])
	# Double claim: the claimed COD mail refuses a second claim and moves nothing.
	var receiver_gold_double := int(receiver.gold)
	var sender_gold_double := int(sender.gold)
	var beds_double := _bag_count(receiver_bag, "furn_plank_bed")
	var double_claim: Dictionary = svc.claim_mail(receiver, cod_id)
	_check(str(double_claim.get("reason", "")) == "already_claimed" \
			and not bool(double_claim.get("ok", true)) \
			and str(double_claim.get("receipt", {}).get("reason", "")) == "already_claimed" \
			and int(receiver.gold) == receiver_gold_double and int(sender.gold) == sender_gold_double \
			and _bag_count(receiver_bag, "furn_plank_bed") == beds_double,
		"a double claim is refused (already_claimed) and moves no gold and no item",
		"answer=%s receiver=%d sender=%d beds=%d" % [str(double_claim), int(receiver.gold),
			int(sender.gold), _bag_count(receiver_bag, "furn_plank_bed")])

	# --- E. expiry returns the parcel and the cash intact ---------------------
	var sender_gold_exp := int(sender.gold)
	var receiver_anvil_exp := _bag_count(receiver_bag, "furn_anvil_iron")
	var exp_sent: Dictionary = svc.send_mail(sender, RECEIVER, "Return to sender", "This will expire.",
		[{"item_id": "furn_anvil_iron", "quantity": 1}], 30, 0)
	var exp_id := int(exp_sent.get("mail_id", 0))
	_check(bool(exp_sent.get("ok", false)) and int(sender.gold) == sender_gold_exp - 30 \
			and _find_row(svc.list_mailbox(RECEIVER), exp_id).size() > 0,
		"an unclaimed mail #%d with one anvil and 30 gold cash waits in the receiver mailbox" % exp_id,
		"sent=%s" % str(exp_sent))
	# Before the deadline it stays put.
	svc.advance_test_clock((svc.expiry_days() - 1) * 86400)
	var none_yet: Array = svc.process_expiry()
	_check(none_yet.is_empty() and _find_row(svc.list_mailbox(RECEIVER), exp_id).size() > 0,
		"one day before the deadline nothing has expired",
		"returned=%s" % str(none_yet))
	svc.advance_test_clock(2 * 86400)
	var returned_ids: Array = svc.process_expiry()
	var sender_row := _find_row(svc.list_mailbox(SENDER), exp_id)
	var receiver_still := _find_row(svc.list_mailbox(RECEIVER), exp_id)
	_check(returned_ids.has(exp_id) and receiver_still.is_empty() and not sender_row.is_empty() \
			and bool(sender_row.get("returned", false)) \
			and str(sender_row.get("subject", "")) == "Return to sender" \
			and bool(sender_row.get("has_attachment", false)) \
			and int(sender_row.get("parcel_items", 0)) == 1 \
			and int(sender_row.get("cash", 0)) == 30,
		"after %d days the unclaimed mail leaves the receiver box and returns to the sender with its parcel and 30 gold cash intact" % svc.expiry_days(),
		"returned=%s sender_row=%s receiver_row=%s" % [str(returned_ids), str(sender_row), str(receiver_still)])
	var exp_receipts: Array = svc.receipts_for(SENDER).filter(func(r): return int(r.get("mail_id", -1)) == exp_id and str(r.get("kind", "")) == "expiry")
	var rec_sees_exp: bool = svc.receipts_for(RECEIVER).any(func(r): return int(r.get("mail_id", -1)) == exp_id and str(r.get("kind", "")) == "expiry")
	var exp_receipt: Dictionary = exp_receipts[exp_receipts.size() - 1] if not exp_receipts.is_empty() else {}
	var exp_text: String = svc.format_receipt(exp_receipt)
	_check(not exp_receipt.is_empty() and bool(exp_receipt.get("ok", false)) \
			and bool(exp_receipt.get("returned", false)) and rec_sees_exp \
			and int(exp_receipt.get("parcel_items", 0)) == 1 and int(exp_receipt.get("cash", 0)) == 30 \
			and exp_text.contains("Returned to sender: yes") \
			and exp_text.contains("Parcel: 1 x furn_anvil_iron"),
		"expiry writes one receipt both sender and receiver can read, naming the returned parcel and cash",
		"receipt=%s receiver=%s text=%s" % [str(exp_receipt), str(rec_sees_exp), exp_text])
	# The sender claims the returned mail: parcel and cash come back intact.
	var sender_gold_claim_back := int(sender.gold)
	var sender_anvil_back := _bag_count(sender_bag, "furn_anvil_iron")
	var back_claim: Dictionary = svc.claim_mail(sender, exp_id)
	_check(bool(back_claim.get("ok", false)) and int(sender.gold) == sender_gold_claim_back + 30 \
			and _bag_count(sender_bag, "furn_anvil_iron") == sender_anvil_back + 1 \
			and int(back_claim.get("gold_moved", -1)) == 0 \
			and _bag_count(receiver_bag, "furn_anvil_iron") == receiver_anvil_exp,
		"the sender claims the returned mail and gets the anvil and the 30 gold cash back intact",
		"claim=%s sender_gold=%d anvils=%d" % [str(back_claim), int(sender.gold),
			_bag_count(sender_bag, "furn_anvil_iron")])

	# --- F. restart shows the mailbox and its contents ------------------------
	var keep_sent: Dictionary = svc.send_mail(sender, RECEIVER, "Keep after restart", "Still here tomorrow.",
		[{"item_id": "furn_plank_bed", "quantity": 1}], 15, 0)
	var keep_id := int(keep_sent.get("mail_id", 0))
	_check(bool(keep_sent.get("ok", false)), "a fresh unclaimed mail #%d is sent before the restart" % keep_id,
		"sent=%s" % str(keep_sent))
	svc.clear_test_state()
	await process_frame
	await process_frame
	var stub2 := EntityStub.new()
	stub2.name = "MailEntityStub2"
	stub2.bodies[SENDER] = sender
	stub2.bodies[RECEIVER] = receiver
	root_node.add_child(stub2)
	var restart = Svc.new()
	restart.name = "MailTestRestart"
	restart.set_service_override("EntityService", stub2)
	# Pin the clock BEFORE _ready runs: an unpinned restart reads the wall
	# clock and would expire the fresh unclaimed mail on boot.
	restart.set_test_now(START_NOW + 8 * 86400 + 60)
	root_node.add_child(restart)
	await process_frame
	await process_frame
	await process_frame
	var r_rows: Array = restart.list_mailbox(RECEIVER)
	var r_keep := _find_row(r_rows, keep_id)
	var r_claim := _find_row(r_rows, mail_id)
	var r_letter := _find_row(restart.list_mailbox(SENDER), letter_only_id)
	var r_ok: bool = not r_keep.is_empty() \
		and str(r_keep.get("sender_id", "")) == SENDER \
		and str(r_keep.get("subject", "")) == "Keep after restart" \
		and str(r_keep.get("letter", "")) == "Still here tomorrow." \
		and bool(r_keep.get("has_attachment", false)) \
		and int(r_keep.get("parcel_items", 0)) == 1 \
		and int(r_keep.get("cash", 0)) == 15 \
		and not r_claim.is_empty() and str(r_claim.get("status", "")) == "claimed" \
		and not r_letter.is_empty() and bool(r_letter.get("returned", false)) \
		and not bool(r_letter.get("has_attachment", true))
	_check(r_ok,
		"a restarted service shows the mailbox and its contents: the unclaimed parcel+letter+cash and the claimed mail (the expired letter-only note is back with the sender)",
		"keep=%s rows=%s" % [str(r_keep), str(r_rows)])
	var r_sender_rows: Array = restart.list_mailbox(SENDER)
	var r_back := _find_row(r_sender_rows, exp_id)
	_check(not r_back.is_empty() and str(r_back.get("status", "")) == "claimed" \
			and bool(r_back.get("returned", false)),
		"the restarted service still shows the returned-then-claimed mail in the sender mailbox",
		"back=%s" % str(r_back))
	var r_rids_sender: Array = restart.receipts_for(SENDER).map(func(r): return int(r.get("id", -1)))
	var r_rids_receiver: Array = restart.receipts_for(RECEIVER).map(func(r): return int(r.get("id", -1)))
	_check(r_rids_sender.has(rid) and r_rids_sender.has(cod_rid) \
			and r_rids_receiver.has(rid) and r_rids_receiver.has(cod_rid) \
			and not restart.get_receipt(rid).is_empty() \
			and not restart.get_receipt(int(exp_receipt.get("id", 0))).is_empty(),
		"the claim, COD and expiry receipts survive the restart and both parties still read them",
		"sender_rids=%s receiver_rids=%s" % [str(r_rids_sender), str(r_rids_receiver)])

	# --- G. a REAL second process: the only proof of durability ---------------
	# The legs above build a second SERVICE in this process, which only proves
	# the load path. A client close kills the process, so the receipt spawns the
	# engine twice: process 1 sends, process 2 looks for the mail.
	var nonce := "%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var snap_root := "user://durable_receipts/mail_%s" % nonce
	var w := DurableRestart.run("res://tests/test_mail_service.gd", ["write", nonce], snap_root)
	var r := DurableRestart.run("res://tests/test_mail_service.gd", ["read", nonce], snap_root)
	var w_res: Dictionary = w.get("result", {})
	var r_res: Dictionary = r.get("result", {})
	_check(bool(w_res.get("sent", false)) and int(w_res.get("mail_id", 0)) > 0,
		"process %d sent mail #%d and committed it to the named store" % [int(w.get("pid", -1)), int(w_res.get("mail_id", 0))],
		"write=%s" % str(w.get("lines", [])))
	_check(bool(r_res.get("found", false)) and str(r_res.get("subject", "")) == "Restart receipt " + nonce \
			and int(r_res.get("cash", 0)) == 25 and int(r_res.get("receipt_id", 0)) > 0,
		"process %d read that mail back, cash and receipt included -- a real restart" % int(r.get("pid", -1)),
		"read=%s" % str(r.get("lines", [])))
	_check(int(w.get("pid", -1)) > 0 and int(r.get("pid", -1)) > 0 \
			and int(w.get("pid", -1)) != int(r.get("pid", -1)) \
			and int(r.get("pid", -1)) != OS.get_process_id(),
		"the writer and the reader are different processes from this one",
		"writer=%s reader=%s this=%s" % [str(w.get("pid")), str(r.get("pid")), str(OS.get_process_id())])
	_check(bool(w_res.get("snapshots", {}).get("enabled", false)) and bool(r_res.get("snapshots", {}).get("enabled", false)),
		"both children rode the SNAPSHOTTING 'mail' store, not plain memory",
		"write=%s read=%s" % [str(w_res.get("snapshots")), str(r_res.get("snapshots"))])
	# Negative control: the SAME two processes on the unnamed store must lose it.
	var cw := DurableRestart.run("res://tests/test_mail_service.gd", ["write-default", nonce], snap_root)
	var cr := DurableRestart.run("res://tests/test_mail_service.gd", ["read-default", nonce], snap_root)
	_check(not bool(cr.get("result", {}).get("found", true)),
		"negative control: the unnamed \"default\" store lost the row across the same two processes",
		"control=%s" % str(cr.get("lines", [])))
	_check(not bool(cw.get("result", {}).get("snapshots", {}).get("enabled", true)),
		"negative control: the \"default\" store really is the non-snapshotting one",
		"control=%s" % str(cw.get("result", {}).get("snapshots")))

	# --- clean up -------------------------------------------------------------
	svc.clear_test_state()
	restart.clear_test_state()
	await process_frame
	await process_frame
	root_node.remove_child(restart)
	restart.free()
	root_node.remove_child(svc)
	svc.free()
	root_node.remove_child(stub)
	stub.free()
	root_node.remove_child(stub2)
	stub2.free()
	for pid in [SENDER, RECEIVER, PAUPER, FULL_TARGET]:
		inv_svc.unregister_inventory(pid)
	for n in [sender, receiver, pauper, full_target]:
		if n != null and is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.free()
	DictStore.new(store_name).set_kv("mail:mailboxes", {})
	DictStore.new(store_name).set_kv("mail:receipts", [])
	_finish()
