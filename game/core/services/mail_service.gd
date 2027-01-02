## MailService - durable player mail, parcels, cash on delivery and expiry
## (T130-SYN-FTCCZ; named durable store T159-SYN-N168D).
##
## Built on the receipt pattern from housing (T127-SYN-1RD7A): every mailbox,
## every mail record and every receipt lives in ONE DictStore, so a send, a
## claim or an expiry is written on one side of a crash. Refusals write a
## durable receipt (readable by both parties) and never change a mailbox,
## a purse or a bag.
##
## The store is the NAMED "mail" store, not the unnamed "default" one: the
## default store is plain memory on the memory backend, so a mailbox written
## there died with the client process. The whole book travels in ONE
## `save_batch` per event (mailboxes + receipts), which is one snapshot write.
##
## A mailbox is named by the player id (the mailbox read is `list_mailbox(id)`),
## holds a letter, an attached item parcel, an optional cash amount and an
## optional cash-on-delivery price. Unclaimed mail returns to the sender after
## EXPIRY_DAYS days with the parcel and the cash intact, and both parties get
## one receipt.
##
## Commands: /mail, /sendmail, /claimmail, /mailreceipt (routed in ChatService;
## this service exposes `handle_mail_command`).
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## One key for the whole mailbox book: player_id -> Array of mail records.
const MAILBOXES_KEY: String = "mail:mailboxes"
## One key for the receipt book (newest last), kept apart so a refusal never
## touches a mailbox record.
const RECEIPTS_KEY: String = "mail:receipts"
## Once-only book for authored post deliveries: player_id -> [delivery_id].
const DELIVERIES_KEY: String = "mail:post_deliveries"
## The named store the two keys live in (registered durable in BackendFactory).
const STORE_NAME: String = "mail"
const MAX_RECEIPTS: int = 200
## The most unclaimed mail one mailbox can hold. A returned parcel always comes
## back, so a return may stand one over the cap rather than drop a thing.
const MAX_MAILBOX: int = 10
## The most items one parcel can hold (sum of quantities).
const MAX_PARCEL_ITEMS: int = 10
## The cash and COD ceilings, the same band as a market/sale price.
const MAX_GOLD_AMOUNT: int = 1000000
## Unclaimed mail returns to the sender after this many days.
const EXPIRY_DAYS: int = 7
const EXPIRY_SECONDS: int = EXPIRY_DAYS * 86400

signal mail_sent(from_id: String, to_id: String, mail_id: int)
signal mail_claimed(holder_id: String, mail_id: int, gold_moved: int)
signal mail_returned(sender_id: String, mail_id: int)
signal post_delivered(player_id: String, post_id: String, mail_id: int)

## The words a player reads for every refused mail action. One table, so the
## panel, the chat verb and a receipt cannot say two different things.
const MAIL_WORDS: Dictionary = {
	"invalid_player": "Only a body standing in the world can send or claim mail.",
	"unknown_recipient": "No player is known under that name.",
	"empty_mail": "Write a letter or attach a parcel.",
	"parcel_too_large": "A parcel can hold at most 10 items.",
	"invalid_parcel": "The parcel names an item that does not exist.",
	"invalid_amount": "Name an amount between 0 and 1000000 gold.",
	"cod_requires_parcel": "Cash on delivery needs a parcel.",
	"insufficient_gold": "You cannot afford this.",
	"mailbox_full": "The recipient's mailbox is full.",
	"parcel_missing": "You are not carrying the items in this parcel.",
	"no_inventory": "Your bag cannot hold this.",
	"bag_full": "The receiver's bag is full.",
	"unknown_mail": "No mail is known under that number.",
	"not_recipient": "This mail is not in your mailbox.",
	"already_claimed": "This mail was already claimed.",
	"sender_unavailable": "The sender has no purse to receive the payment.",
	"no_purse": "The receiver has no purse to take the cash.",
	"transfer_failed": "The gold transfer failed, so the mail did not move.",
	"quest_required": "That letter is not ready yet -- finish the task it follows first.",
}

## player_id -> Array of mail records (oldest first).
var _mailboxes: Dictionary = {}
var _next_mail_id: int = 1
var _receipts: Array = []
var _post_deliveries: Dictionary = {}
var _next_receipt_id: int = 1
var _test_now: int = -1
var _test_overrides: Dictionary = {}

func _ready() -> void:
	_load_all()
	process_expiry()
	GameLog.info("MailService ready (%d mailbox(es), %d receipt(s))" % [_mailboxes.size(), _receipts.size()])


## ------------------------------------------------------------------
## SERVICE RESOLUTION (lazy; test seams)
## ------------------------------------------------------------------

func _svc(service_name: String):
	if _test_overrides.has(service_name):
		return _test_overrides[service_name]
	return get_node_or_null(NodePath("/root/" + service_name))

## Test seam: force a service dependency to a stub.
func set_service_override(service_name: String, node) -> void:
	_test_overrides[service_name] = node

## Test seam: wipe all runtime state.
func clear_test_state() -> void:
	_mailboxes.clear()
	_receipts.clear()
	_post_deliveries.clear()
	_next_mail_id = 1
	_next_receipt_id = 1
	_test_overrides.clear()
	_test_now = -1

## The mail clock in Unix seconds; `set_test_now` pins it for a receipt.
func _now() -> int:
	if _test_now >= 0:
		return _test_now
	return int(Time.get_unix_time_from_system())

func set_test_now(unix_now: int) -> void:
	_test_now = unix_now

func advance_test_clock(seconds: int) -> void:
	if _test_now < 0:
		_test_now = int(Time.get_unix_time_from_system())
	_test_now += seconds

func expiry_days() -> int:
	return EXPIRY_DAYS

func mailbox_capacity() -> int:
	return MAX_MAILBOX

func parcel_limit() -> int:
	return MAX_PARCEL_ITEMS

## The words for one refused mail action, so a panel can state a refusal
## before a press.
func refusal_words(code: String) -> String:
	return str(MAIL_WORDS.get(code, "The mail action was refused."))


## ------------------------------------------------------------------
## STORAGE
## ------------------------------------------------------------------

func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

## ONE write per event: the mailbox book and the receipt book travel in one
## batched write, so a send, a claim or an expiry lands whole or not at all.
func _commit() -> void:
	_store().save_batch({MAILBOXES_KEY: _mailboxes, RECEIPTS_KEY: _receipts, DELIVERIES_KEY: _post_deliveries})

func _normalize_parcel(raw) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for entry in (raw as Array):
		if entry is Dictionary:
			var e: Dictionary = entry
			var item_id := str(e.get("item_id", "")).strip_edges()
			var qty := maxi(1, int(e.get("quantity", 1)))
			if item_id != "":
				out.append({"item_id": item_id, "quantity": qty})
		elif entry is String and str(entry).strip_edges() != "":
			out.append({"item_id": str(entry).strip_edges(), "quantity": 1})
	return out

func _normalize_mail(raw: Dictionary) -> Dictionary:
	var mail: Dictionary = raw.duplicate(true)
	mail["id"] = int(raw.get("id", 0))
	mail["sender_id"] = str(raw.get("sender_id", ""))
	mail["sender_name"] = str(raw.get("sender_name", ""))
	mail["recipient_id"] = str(raw.get("recipient_id", ""))
	mail["recipient_name"] = str(raw.get("recipient_name", ""))
	mail["holder_id"] = str(raw.get("holder_id", raw.get("recipient_id", "")))
	mail["subject"] = str(raw.get("subject", ""))
	mail["letter"] = str(raw.get("letter", ""))
	mail["parcel"] = _normalize_parcel(raw.get("parcel", []))
	mail["cash"] = int(raw.get("cash", 0))
	mail["cod"] = bool(raw.get("cod", false))
	mail["cod_price"] = int(raw.get("cod_price", 0))
	mail["sent_at"] = int(raw.get("sent_at", 0))
	mail["expires_at"] = int(raw.get("expires_at", 0))
	mail["status"] = str(raw.get("status", "unclaimed"))
	mail["returned"] = bool(raw.get("returned", false))
	mail["returned_at"] = int(raw.get("returned_at", 0))
	mail["claimed_at"] = int(raw.get("claimed_at", 0))
	mail["sent_receipt_id"] = int(raw.get("sent_receipt_id", 0))
	mail["claim_receipt_id"] = int(raw.get("claim_receipt_id", 0))
	mail["expiry_receipt_id"] = int(raw.get("expiry_receipt_id", 0))
	return mail

## ONE batched read: the key list and one get_many, mirroring _commit.
func _load_all() -> void:
	var bag: Dictionary = _store().get_many([MAILBOXES_KEY, RECEIPTS_KEY, DELIVERIES_KEY])
	_load_mailboxes(bag.get(MAILBOXES_KEY, null))
	_load_receipts(bag.get(RECEIPTS_KEY, null))
	_load_post_deliveries(bag.get(DELIVERIES_KEY, null))

func _load_post_deliveries(raw: Variant) -> void:
	_post_deliveries.clear()
	if raw is Dictionary:
		raw = (raw as Dictionary).get("deliveries", raw)
	if not (raw is Dictionary):
		return
	for holder in (raw as Dictionary):
		var arr = (raw as Dictionary)[holder]
		if not (arr is Array):
			continue
		var clean: Array = []
		for entry in (arr as Array):
			var did := str(entry).strip_edges()
			if did != "" and not clean.has(did):
				clean.append(did)
		if not clean.is_empty():
			_post_deliveries[str(holder)] = clean

func _load_mailboxes(raw: Variant) -> void:
	_mailboxes.clear()
	_next_mail_id = 1
	if raw is Dictionary and (raw as Dictionary).has("mailboxes"):
		raw = (raw as Dictionary)["mailboxes"]
	if not (raw is Dictionary):
		return
	for holder in (raw as Dictionary):
		var arr = (raw as Dictionary)[holder]
		if not (arr is Array):
			continue
		var list: Array = []
		for entry in (arr as Array):
			if entry is Dictionary:
				var mail := _normalize_mail(entry as Dictionary)
				if int(mail["id"]) > 0:
					list.append(mail)
					_next_mail_id = maxi(_next_mail_id, int(mail["id"]) + 1)
		_mailboxes[str(holder)] = list

func _load_receipts(raw: Variant) -> void:
	_receipts.clear()
	_next_receipt_id = 1
	if raw is Dictionary:
		raw = (raw as Dictionary).get("receipts", [])
	if not (raw is Array):
		return
	for entry in (raw as Array):
		if entry is Dictionary and int((entry as Dictionary).get("id", 0)) > 0:
			var rec: Dictionary = (entry as Dictionary).duplicate(true)
			rec["id"] = int(rec.get("id", 0))
			for key in ["at", "mail_id", "parcel_items", "cash", "cod_price", "gold_moved", "trade_id", "gold"]:
				if rec.has(key):
					rec[key] = int(rec.get(key, 0))
			rec["ok"] = bool(rec.get("ok", false))
			rec["cod"] = bool(rec.get("cod", false))
			rec["returned"] = bool(rec.get("returned", false))
			rec["parcel"] = _normalize_parcel(rec.get("parcel", []))
			_receipts.append(rec)
			_next_receipt_id = maxi(_next_receipt_id, int(rec["id"]) + 1)


## ------------------------------------------------------------------
## IDENTITY, GOLD AND BAGS (body purse or the one InventoryService purse)
## ------------------------------------------------------------------

func _live_body(player_id: String):
	if player_id == "":
		return null
	var es = _svc("EntityService")
	if es != null and es.has_method("get_entity"):
		var body = es.get_entity(player_id)
		if body != null and is_instance_valid(body):
			return body
	return null

func _shows_gold(body) -> bool:
	return body != null and ("gold" in body)

func _read_gold(player_id: String, body) -> int:
	if _shows_gold(body):
		return int(body.gold)
	var inv = _svc("InventoryService")
	if inv != null and inv.has_method("get_gold"):
		return int(inv.get_gold(player_id))
	return -1

func _debit_gold(player_id: String, body, amount: int) -> bool:
	if amount <= 0:
		return true
	if _shows_gold(body):
		if int(body.gold) < amount:
			return false
		body.gold = int(body.gold) - amount
		if "gold_changed" in body and body.gold_changed is Signal:
			body.gold_changed.emit(body.gold)
		return true
	var inv = _svc("InventoryService")
	if inv != null and inv.has_method("modify_gold"):
		return bool(inv.modify_gold(player_id, -amount))
	return false

func _credit_gold(player_id: String, body, amount: int) -> bool:
	if amount <= 0:
		return true
	if _shows_gold(body):
		body.gold = int(body.gold) + amount
		if "gold_changed" in body and body.gold_changed is Signal:
			body.gold_changed.emit(body.gold)
		return true
	var inv = _svc("InventoryService")
	if inv != null and inv.has_method("modify_gold"):
		return bool(inv.modify_gold(player_id, amount))
	return false

func _has_purse(player_id: String, body) -> bool:
	if _shows_gold(body):
		return true
	var inv = _svc("InventoryService")
	return inv != null and inv.has_method("modify_gold") and inv.has_method("get_inventory") and inv.get_inventory(player_id) != null

func _bag_of(player_id: String):
	var inv = _svc("InventoryService")
	if inv == null or not inv.has_method("get_inventory"):
		return null
	return inv.get_inventory(player_id)

func _bag_count(bag, item_id: String) -> int:
	if bag == null or item_id == "":
		return 0
	var total := 0
	var cap: int = int(bag.inventory_capacity()) if bag.has_method("inventory_capacity") else 0
	for slot in range(cap):
		var item = bag.get_item(slot)
		if item != null and str(item.id) == item_id:
			total += maxi(1, int(item.current_stack))
	return total

func _item_record(item_id: String):
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_item"):
		return null
	return ds.get_item(item_id)

func _parcel_total(parcel: Array) -> int:
	var total := 0
	for entry in parcel:
		total += int((entry as Dictionary).get("quantity", 1))
	return total

func _parcel_summary(parcel: Array) -> String:
	if parcel.is_empty():
		return "none"
	var bits: Array = []
	for entry in parcel:
		var e: Dictionary = entry
		bits.append("%d x %s" % [int(e.get("quantity", 1)), str(e.get("item_id", ""))])
	return ", ".join(bits)

func _display_name(player_id: String, body) -> String:
	if body != null and "display_name" in body:
		var shown := str(body.display_name).strip_edges()
		if shown != "":
			return shown
	return player_id

func _recipient_known(player_id: String) -> bool:
	if player_id == "":
		return false
	if _live_body(player_id) != null:
		return true
	if _mailboxes.has(player_id):
		return true
	if _bag_of(player_id) != null:
		return true
	return false


## ------------------------------------------------------------------
## RECEIPTS (the housing pattern)
## ------------------------------------------------------------------

func _write_receipt(kind: String, ok: bool, reason: String, sentence: String,
		mail_id: int, actor_id: String, counterparty_id: String = "",
		sender_id: String = "", recipient_id: String = "", extra: Dictionary = {}) -> Dictionary:
	var receipt: Dictionary = {
		"id": _next_receipt_id,
		"kind": kind,
		"ok": ok,
		"reason": reason,
		"sentence": sentence,
		"at": _now(),
		"mail_id": mail_id,
		"actor_id": actor_id,
		"counterparty_id": counterparty_id,
		"sender_id": sender_id,
		"recipient_id": recipient_id,
	}
	for key in extra:
		receipt[key] = extra[key]
	_next_receipt_id += 1
	_receipts.append(receipt)
	while _receipts.size() > MAX_RECEIPTS:
		_receipts.pop_front()
	return receipt

func _refusal(code: String, kind: String, actor_id: String, counterparty_id: String = "",
		mail_id: int = 0, sender_id: String = "", recipient_id: String = "", extra: Dictionary = {}) -> Dictionary:
	var sentence := str(MAIL_WORDS.get(code, "The mail action was refused."))
	var receipt := _write_receipt(kind, false, code, sentence, mail_id, actor_id,
		counterparty_id, sender_id, recipient_id, extra)
	_commit()
	return {"ok": false, "reason": code, "sentence": sentence, "mail_id": mail_id,
		"receipt": receipt, "receipt_id": int(receipt["id"])}

func get_receipt(receipt_id: int) -> Dictionary:
	for entry in _receipts:
		if int((entry as Dictionary).get("id", -1)) == receipt_id:
			return (entry as Dictionary).duplicate(true)
	return {}

## Every receipt a player is a party to (actor, counterparty, sender or
## recipient), oldest first.
func receipts_for(player_id: String) -> Array:
	var out: Array = []
	if player_id == "":
		return out
	for entry in _receipts:
		var r: Dictionary = entry
		if str(r.get("actor_id", "")) == player_id \
				or str(r.get("counterparty_id", "")) == player_id \
				or str(r.get("sender_id", "")) == player_id \
				or str(r.get("recipient_id", "")) == player_id:
			out.append(r.duplicate(true))
	return out

func latest_receipt_for(player_id: String) -> Dictionary:
	var list: Array = receipts_for(player_id)
	return (list[list.size() - 1] as Dictionary) if not list.is_empty() else {}

func format_receipt(receipt: Dictionary) -> String:
	if receipt.is_empty():
		return ""
	var status := "Done" if bool(receipt.get("ok", false)) else "Refused"
	var lines: Array = []
	lines.append("%s (%s)" % [status, str(receipt.get("kind", "receipt"))])
	lines.append(str(receipt.get("sentence", "")))
	lines.append("Receipt #%d at %d" % [int(receipt.get("id", 0)), int(receipt.get("at", 0))])
	var mail_id := int(receipt.get("mail_id", 0))
	if mail_id > 0:
		lines.append("Mail #%d | Subject: %s" % [mail_id, str(receipt.get("subject", ""))])
	var sender_id := str(receipt.get("sender_id", ""))
	var recipient_id := str(receipt.get("recipient_id", ""))
	if sender_id != "" or recipient_id != "":
		lines.append("From: %s | To: %s" % [sender_id, recipient_id])
	var parcel: Array = receipt.get("parcel", []) if receipt.get("parcel", []) is Array else []
	if not parcel.is_empty():
		lines.append("Parcel: " + _parcel_summary(parcel))
	var cash := int(receipt.get("cash", 0))
	var cod_price := int(receipt.get("cod_price", 0))
	if cash > 0 or cod_price > 0 or bool(receipt.get("cod", false)):
		lines.append("Cash: %d gold | COD: %d gold" % [cash, cod_price])
	var gold_moved := int(receipt.get("gold_moved", 0))
	if gold_moved > 0:
		lines.append("Gold moved: %d gold" % gold_moved)
	if bool(receipt.get("returned", false)):
		lines.append("Returned to sender: yes")
	if str(receipt.get("reason", "")) != "":
		lines.append("Reason: " + str(receipt.get("reason", "")))
	return "\n".join(lines)


## ------------------------------------------------------------------
## MAILBOX
## ------------------------------------------------------------------

func _mailbox(player_id: String) -> Array:
	if player_id == "":
		return []
	if not _mailboxes.has(player_id):
		_mailboxes[player_id] = []
	return _mailboxes[player_id] as Array

func _find_mail(holder_id: String, mail_id: int) -> Dictionary:
	if not _mailboxes.has(holder_id):
		return {}
	for entry in (_mailboxes[holder_id] as Array):
		if entry is Dictionary and int((entry as Dictionary).get("id", 0)) == mail_id:
			return entry as Dictionary
	return {}

func _owner_of_mail(mail_id: int) -> String:
	for holder in _mailboxes:
		for entry in (_mailboxes[holder] as Array):
			if entry is Dictionary and int((entry as Dictionary).get("id", 0)) == mail_id:
				return str(holder)
	return ""

## One summary row per mail in the player's mailbox: sender, subject, whether
## anything is attached, cash, COD, state and expiry. Oldest first.
func list_mailbox(player_id: String) -> Array:
	process_expiry()
	var out: Array = []
	if player_id == "":
		return out
	var now := _now()
	for entry in _mailbox(player_id):
		if not (entry is Dictionary):
			continue
		var mail: Dictionary = entry
		var parcel: Array = mail.get("parcel", [])
		var cash := int(mail.get("cash", 0))
		var parcel_items := _parcel_total(parcel)
		var sender_name := str(mail.get("sender_name", ""))
		out.append({
			"id": int(mail.get("id", 0)),
			"mail_id": int(mail.get("id", 0)),
			"sender_id": str(mail.get("sender_id", "")),
			"sender_name": sender_name,
			"sender": sender_name if sender_name != "" else str(mail.get("sender_id", "")),
			"recipient_id": str(mail.get("recipient_id", "")),
			"recipient_name": str(mail.get("recipient_name", "")),
			"subject": str(mail.get("subject", "")),
			"letter": str(mail.get("letter", "")),
			"has_attachment": parcel_items > 0 or cash > 0,
			"has_parcel": parcel_items > 0,
			"parcel": (parcel as Array).duplicate(true),
			"parcel_items": parcel_items,
			"cash": cash,
			"cod": bool(mail.get("cod", false)),
			"cod_price": int(mail.get("cod_price", 0)),
			"status": str(mail.get("status", "unclaimed")),
			"returned": bool(mail.get("returned", false)),
			"sent_at": int(mail.get("sent_at", 0)),
			"expires_at": int(mail.get("expires_at", 0)),
			"expires_in": maxi(0, int(mail.get("expires_at", 0)) - now),
		})
	return out

func mailbox_count(player_id: String) -> int:
	process_expiry()
	return _mailbox(player_id).size()

## A plain-text mailbox list for the chat verb and the log.
func format_mailbox(player_id: String) -> String:
	var rows: Array = list_mailbox(player_id)
	if rows.is_empty():
		return "Your mailbox is empty."
	var lines: Array = []
	for row in rows:
		var r: Dictionary = row
		var bits: Array = []
		if bool(r.get("has_parcel", false)):
			bits.append("parcel: %d item(s)" % int(r.get("parcel_items", 0)))
		if int(r.get("cash", 0)) > 0:
			bits.append("cash: %d gold" % int(r.get("cash", 0)))
		if bool(r.get("cod", false)):
			bits.append("COD: %d gold" % int(r.get("cod_price", 0)))
		var attach := ", ".join(bits) if not bits.is_empty() else "no attachment"
		var state := "claimed" if str(r.get("status", "")) == "claimed" else (
			"returned" if bool(r.get("returned", false)) else "unclaimed")
		lines.append("#%d from %s | %s | %s | %s | %d day(s) left" % [
			int(r.get("id", 0)), str(r.get("sender_id", "")), str(r.get("subject", "")),
			attach, state, int(r.get("expires_in", 0)) / 86400])
	return "\n".join(lines)


## ------------------------------------------------------------------
## EXPIRY
## ------------------------------------------------------------------

## Move every unclaimed mail past its expiry back to the sender's mailbox with
## the parcel and the cash intact, and write one receipt both parties can read.
## Returns the returned mail ids.
func process_expiry() -> Array:
	var now := _now()
	var moved: Array = []
	var changed := false
	for holder in _mailboxes.keys():
		var list: Array = _mailboxes[holder]
		var keep: Array = []
		for entry in list:
			var mail: Dictionary = entry
			if str(mail.get("status", "")) == "unclaimed" \
					and not bool(mail.get("returned", false)) \
					and int(mail.get("expires_at", 0)) > 0 \
					and int(mail.get("expires_at", 0)) <= now:
				moved.append(mail)
				changed = true
			else:
				keep.append(mail)
		_mailboxes[holder] = keep
	var returned_ids: Array = []
	for entry in moved:
		var mail: Dictionary = entry
		var sender_id := str(mail.get("sender_id", ""))
		var recipient_id := str(mail.get("recipient_id", ""))
		var mail_id := int(mail.get("id", 0))
		mail["holder_id"] = sender_id
		mail["returned"] = true
		mail["returned_at"] = now
		if not _mailboxes.has(sender_id):
			_mailboxes[sender_id] = []
		(_mailboxes[sender_id] as Array).append(mail)
		var sentence := "Mail #%d to %s expired after %d days and returned to %s with its parcel and cash intact." % [
			mail_id, recipient_id, EXPIRY_DAYS, sender_id]
		var receipt := _write_receipt("expiry", true, "", sentence, mail_id,
			sender_id, recipient_id, sender_id, recipient_id, {
				"subject": str(mail.get("subject", "")),
				"parcel": (mail.get("parcel", []) as Array).duplicate(true),
				"parcel_items": _parcel_total(mail.get("parcel", [])),
				"cash": int(mail.get("cash", 0)),
				"cod": bool(mail.get("cod", false)),
				"cod_price": int(mail.get("cod_price", 0)),
				"returned": true,
			})
		mail["expiry_receipt_id"] = int(receipt["id"])
		returned_ids.append(mail_id)
		mail_returned.emit(sender_id, mail_id)
	if changed:
		_commit()
	return returned_ids


## ------------------------------------------------------------------
## AUTHORED POST DELIVERIES (once per player, durable)
## ------------------------------------------------------------------

## Deliver one hub post's authored letter/parcel into the player's mailbox.
## `delivery_id` is the once-only key: the same player checking the post again
## gets `already_delivered` and no second mail. A post with no delivery is a
## silent no-op (`no_delivery`). Quest-gated posts refuse by name until the
## quest is COMPLETE or REWARDED. Nothing here touches a purse until the
## player claims the mail through the normal `claim_mail` door.
func deliver_post(post_id: String, player_id: String) -> Dictionary:
	process_expiry()
	var pid := str(player_id).strip_edges()
	if pid == "":
		return {"ok": false, "reason": "invalid_player", "sentence": refusal_words("invalid_player")}
	var post_key := str(post_id).strip_edges()
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_mail_post"):
		return {"ok": false, "reason": "no_delivery", "sentence": ""}
	var post = ds.get_mail_post(post_key)
	if post == null or not ("delivery_id" in post) or str(post.delivery_id).strip_edges() == "":
		return {"ok": false, "reason": "no_delivery", "sentence": ""}
	var delivery_id := str(post.delivery_id).strip_edges()
	var sent_to_player: Array = _post_deliveries.get(pid, [])
	if sent_to_player.has(delivery_id):
		return {"ok": true, "delivered": false, "already": true,
			"reason": "already_delivered", "sentence": ""}
	var requires_quest := str(post.requires_quest).strip_edges() if "requires_quest" in post else ""
	if requires_quest != "":
		var qs = _svc("QuestService")
		var done := false
		if qs != null and qs.has_method("get_player_quests"):
			var pqs: Dictionary = qs.get_player_quests(pid)
			if pqs.has(requires_quest) and pqs[requires_quest] is Dictionary:
				var state := int((pqs[requires_quest] as Dictionary).get("state", -1))
				done = state == 3 or state == 4  # QuestData.QuestState.COMPLETE or REWARDED
		if not done:
			return {"ok": false, "reason": "quest_required",
				"sentence": refusal_words("quest_required"), "quest_id": requires_quest}
	if _mailbox(pid).size() >= MAX_MAILBOX:
		return {"ok": false, "reason": "mailbox_full", "sentence": refusal_words("mailbox_full")}
	var raw_parcel: Variant = post.parcel if "parcel" in post else []
	var parcel: Array = _normalize_parcel(raw_parcel)
	for entry in parcel:
		var iid := str((entry as Dictionary).get("item_id", ""))
		if _item_record(iid) == null:
			return {"ok": false, "reason": "invalid_parcel", "sentence": refusal_words("invalid_parcel")}
	var sender_name := str(post.sender_name).strip_edges() if "sender_name" in post else ""
	if sender_name == "":
		sender_name = str(post.display_name)
	var subject := str(post.subject).strip_edges() if "subject" in post else ""
	if subject == "":
		subject = str(post.display_name)
	var letter := str(post.letter) if "letter" in post else ""
	var cash := maxi(0, int(post.cash)) if "cash" in post else 0
	var now := _now()
	var sender_id := "mail_post:" + post_key
	var mail: Dictionary = {
		"id": _next_mail_id,
		"sender_id": sender_id,
		"sender_name": sender_name,
		"recipient_id": pid,
		"recipient_name": _display_name(pid, _live_body(pid)),
		"holder_id": pid,
		"subject": subject,
		"letter": letter,
		"parcel": parcel,
		"cash": cash,
		"cod": false,
		"cod_price": 0,
		"sent_at": now,
		"expires_at": 0,
		"status": "unclaimed",
		"returned": false,
		"returned_at": 0,
		"claimed_at": 0,
		"sent_receipt_id": 0,
		"claim_receipt_id": 0,
		"expiry_receipt_id": 0,
		"post_id": post_key,
		"delivery_id": delivery_id,
	}
	_next_mail_id += 1
	_mailbox(pid).append(mail)
	if not _post_deliveries.has(pid):
		_post_deliveries[pid] = []
	(_post_deliveries[pid] as Array).append(delivery_id)
	var sentence := "%s left mail for %s at %s." % [sender_name, pid, post_key]
	var receipt := _write_receipt("post_delivery", true, "", sentence, int(mail["id"]),
		pid, sender_id, sender_id, pid, {
			"post_id": post_key,
			"delivery_id": delivery_id,
			"subject": subject,
			"parcel": parcel.duplicate(true),
			"parcel_items": _parcel_total(parcel),
			"cash": cash,
		})
	mail["sent_receipt_id"] = int(receipt["id"])
	_commit()
	mail_sent.emit(sender_id, pid, int(mail["id"]))
	post_delivered.emit(pid, post_key, int(mail["id"]))
	return {"ok": true, "delivered": true, "reason": "", "sentence": sentence,
		"mail_id": int(mail["id"]), "mail": mail.duplicate(true),
		"receipt": receipt, "receipt_id": int(receipt["id"])}


## ------------------------------------------------------------------
## SENDING (one door)
## ------------------------------------------------------------------

## Send one mail. Validates everything before touching a purse, a bag or a
## mailbox; every refusal writes a receipt and changes nothing else.
## parcel: Array of {item_id, quantity} (a plain item id string means one).
## cod_price > 0 marks the parcel cash-on-delivery for that price.
func send_mail(player, recipient_id: String, subject: String, letter: String,
		parcel: Array = [], cash: int = 0, cod_price: int = 0) -> Dictionary:
	process_expiry()
	if player == null or not ("entity_id" in player):
		return _refusal("invalid_player", "send", "")
	var sender_id := str(player.entity_id)
	var to_id := recipient_id.strip_edges()
	var extra_base: Dictionary = {
		"subject": subject,
		"parcel": _normalize_parcel(parcel),
		"parcel_items": _parcel_total(_normalize_parcel(parcel)),
		"cash": maxi(0, cash),
		"cod": cod_price > 0,
		"cod_price": maxi(0, cod_price),
	}
	if to_id == "" or not _recipient_known(to_id):
		return _refusal("unknown_recipient", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	var norm: Array = _normalize_parcel(parcel)
	var raw_entries := parcel.size()
	var clean_letter := letter
	var clean_subject := subject.strip_edges()
	if clean_subject == "":
		clean_subject = "(no subject)"
	if clean_letter.strip_edges().is_empty() and norm.is_empty():
		return _refusal("empty_mail", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	# A parcel with a malformed entry is refused, not silently trimmed.
	if raw_entries > 0 and norm.size() < raw_entries:
		return _refusal("invalid_parcel", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	var total_items := _parcel_total(norm)
	if total_items > MAX_PARCEL_ITEMS:
		return _refusal("parcel_too_large", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	if cash < 0 or cash > MAX_GOLD_AMOUNT or cod_price < 0 or cod_price > MAX_GOLD_AMOUNT:
		return _refusal("invalid_amount", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	if cod_price > 0 and norm.is_empty():
		return _refusal("cod_requires_parcel", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	# Recipient mailbox room.
	if _mailbox(to_id).size() >= MAX_MAILBOX:
		return _refusal("mailbox_full", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	# Every parcel item must exist and be in the sender's bag.
	var bag = _bag_of(sender_id)
	if not norm.is_empty():
		if bag == null:
			return _refusal("no_inventory", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
		for entry in norm:
			var item_id := str((entry as Dictionary).get("item_id", ""))
			var qty := int((entry as Dictionary).get("quantity", 1))
			if _item_record(item_id) == null:
				return _refusal("invalid_parcel", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
			if _bag_count(bag, item_id) < qty:
				return _refusal("parcel_missing", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	# The sender must be able to pay the attached cash.
	if cash > 0:
		var sender_gold := _read_gold(sender_id, player)
		if sender_gold < 0 or sender_gold < cash:
			return _refusal("insufficient_gold", "send", sender_id, to_id, 0, sender_id, to_id,
				_merge(extra_base, {"gold": sender_gold}))

	# Every check passed: apply gold, parcel, mail and receipt.
	if cash > 0 and not _debit_gold(sender_id, player, cash):
		return _refusal("transfer_failed", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
	var removed: Array = []
	if not norm.is_empty():
		for entry in norm:
			var item_id2 := str((entry as Dictionary).get("item_id", ""))
			var qty2 := int((entry as Dictionary).get("quantity", 1))
			if not bag.remove_item_by_id(item_id2, qty2):
				# Roll back the already-removed stacks and the cash.
				for taken in removed:
					var rec = _item_record(str((taken as Dictionary).get("item_id", "")))
					if rec != null and bag.has_method("add_item"):
						bag.add_item(rec, int((taken as Dictionary).get("quantity", 1)))
				if cash > 0:
					_credit_gold(sender_id, player, cash)
				return _refusal("parcel_missing", "send", sender_id, to_id, 0, sender_id, to_id, extra_base)
			removed.append({"item_id": item_id2, "quantity": qty2})
	var now := _now()
	var mail: Dictionary = {
		"id": _next_mail_id,
		"sender_id": sender_id,
		"sender_name": _display_name(sender_id, player),
		"recipient_id": to_id,
		"recipient_name": _display_name(to_id, _live_body(to_id)),
		"holder_id": to_id,
		"subject": clean_subject,
		"letter": clean_letter,
		"parcel": norm,
		"cash": cash,
		"cod": cod_price > 0,
		"cod_price": cod_price,
		"sent_at": now,
		"expires_at": now + EXPIRY_SECONDS,
		"status": "unclaimed",
		"returned": false,
		"returned_at": 0,
		"claimed_at": 0,
		"sent_receipt_id": 0,
		"claim_receipt_id": 0,
		"expiry_receipt_id": 0,
	}
	_next_mail_id += 1
	_mailbox(to_id).append(mail)
	var sentence := "%s sent mail #%d to %s." % [_display_name(sender_id, player), int(mail["id"]), to_id]
	var receipt := _write_receipt("send", true, "", sentence, int(mail["id"]),
		sender_id, to_id, sender_id, to_id, {
			"subject": clean_subject,
			"parcel": norm.duplicate(true),
			"parcel_items": total_items,
			"cash": cash,
			"cod": cod_price > 0,
			"cod_price": cod_price,
		})
	mail["sent_receipt_id"] = int(receipt["id"])
	_commit()
	mail_sent.emit(sender_id, to_id, int(mail["id"]))
	return {"ok": true, "reason": "", "sentence": sentence, "mail_id": int(mail["id"]),
		"mail": mail.duplicate(true), "receipt": receipt, "receipt_id": int(receipt["id"])}

## A SERVICE writes a note into a mailbox -- no parcel, no cash, no sender bag,
## no recipient body. The recipient is named by the record that already
## validated them (an escrow row names its counterparty), so this door does not
## re-run the send law's `_recipient_known`: a player who is AWAY has no body
## and no bag in this process, and the note is exactly for them.
##
## This is the only thing a note can be when the player is not here: a toast is
## a live body's courtesy, a letter is what survives the process. It commits
## with the rest of the row set (the named "mail" store), so the note is durable
## the moment it is written.
func system_note(recipient_id: String, subject: String, letter: String,
			sender_name: String = "Parcel Trade") -> Dictionary:
	var to_id := recipient_id.strip_edges()
	if to_id == "":
		return _refusal("unknown_recipient", "system_note", "", to_id)
	var clean_letter := letter.strip_edges()
	if clean_letter.is_empty():
		return _refusal("empty_mail", "system_note", "", to_id)
	if _mailbox(to_id).size() >= MAX_MAILBOX:
		return _refusal("mailbox_full", "system_note", "", to_id)
	var clean_subject := subject.strip_edges()
	if clean_subject == "":
		clean_subject = "(no subject)"
	var now := _now()
	var mail: Dictionary = {
		"id": _next_mail_id, "sender_id": "system", "sender_name": sender_name,
		"recipient_id": to_id, "recipient_name": _display_name(to_id, _live_body(to_id)),
		"holder_id": to_id, "subject": clean_subject, "letter": clean_letter,
		"parcel": [], "cash": 0, "cod": false, "cod_price": 0,
		"sent_at": now, "expires_at": now + EXPIRY_SECONDS, "status": "unclaimed",
		"returned": false, "returned_at": 0, "claimed_at": 0,
		"sent_receipt_id": 0, "claim_receipt_id": 0, "expiry_receipt_id": 0,
	}
	_next_mail_id += 1
	_mailbox(to_id).append(mail)
	var sentence := "%s left a note for %s." % [sender_name, to_id]
	var receipt := _write_receipt("system_note", true, "", sentence, int(mail["id"]),
			"system", to_id, "system", to_id, {"subject": clean_subject})
	mail["sent_receipt_id"] = int(receipt["id"])
	_commit()
	mail_sent.emit("system", to_id, int(mail["id"]))
	return {"ok": true, "reason": "", "sentence": sentence, "mail_id": int(mail["id"]),
			"mail": mail.duplicate(true), "receipt": receipt, "receipt_id": int(receipt["id"])}


func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var out: Dictionary = a.duplicate(true)
	for key in b:
		out[key] = b[key]
	return out


## ------------------------------------------------------------------
## CLAIMING (one door; COD moves gold in one step)
## ------------------------------------------------------------------

## Claim a mail from your own mailbox. A COD mail costs cod_price from the
## claimer's purse, paid to the sender in the same step. Refusals leave the
## mail, the parcel, the cash and both purses unchanged.
func claim_mail(player, mail_id: int) -> Dictionary:
	process_expiry()
	if player == null or not ("entity_id" in player):
		return _refusal("invalid_player", "claim", "")
	var holder_id := str(player.entity_id)
	var mail := _find_mail(holder_id, mail_id)
	if mail.is_empty():
		var owner := _owner_of_mail(mail_id)
		if owner != "":
			var other: Dictionary = _find_mail(owner, mail_id)
			return _refusal("not_recipient", "claim", holder_id, owner, mail_id,
				str(other.get("sender_id", "")), str(other.get("recipient_id", "")))
		return _refusal("unknown_mail", "claim", holder_id, "", mail_id)
	var sender_id := str(mail.get("sender_id", ""))
	var recipient_id := str(mail.get("recipient_id", ""))
	var returned := bool(mail.get("returned", false))
	var parcel: Array = mail.get("parcel", [])
	var cash := int(mail.get("cash", 0))
	var cod := bool(mail.get("cod", false)) and not returned
	var cod_price := int(mail.get("cod_price", 0)) if cod else 0
	var extra_base: Dictionary = {
		"subject": str(mail.get("subject", "")),
		"parcel": (parcel as Array).duplicate(true),
		"parcel_items": _parcel_total(parcel),
		"cash": cash,
		"cod": cod,
		"cod_price": cod_price,
		"returned": returned,
	}
	var counterparty := recipient_id if returned else sender_id
	if str(mail.get("status", "")) == "claimed":
		return _refusal("already_claimed", "claim", holder_id, counterparty, mail_id,
			sender_id, recipient_id, extra_base)
	# COD: the claimer must be able to pay and the sender must have a purse.
	if cod and cod_price > 0:
		var holder_gold := _read_gold(holder_id, player)
		if holder_gold < 0 or holder_gold < cod_price:
			return _refusal("insufficient_gold", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, _merge(extra_base, {"gold": holder_gold}))
		var sender_body = _live_body(sender_id)
		if not _has_purse(sender_id, sender_body):
			return _refusal("sender_unavailable", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, extra_base)
	# The receiver needs a purse for attached cash, and a bag for the parcel.
	if cash > 0 and not _has_purse(holder_id, player):
		return _refusal("no_purse", "claim", holder_id, counterparty, mail_id,
			sender_id, recipient_id, extra_base)
	var bag = _bag_of(holder_id)
	if not parcel.is_empty():
		if bag == null:
			return _refusal("no_inventory", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, extra_base)
		for entry in parcel:
			var item_id := str((entry as Dictionary).get("item_id", ""))
			var qty := int((entry as Dictionary).get("quantity", 1))
			var item = _item_record(item_id)
			if item == null:
				return _refusal("invalid_parcel", "claim", holder_id, counterparty, mail_id,
					sender_id, recipient_id, extra_base)
			if not bag.can_add(item, qty):
				return _refusal("bag_full", "claim", holder_id, counterparty, mail_id,
					sender_id, recipient_id, extra_base)

	# Every check passed: move gold, parcel and cash, mark claimed, write receipt.
	var sender_body2 = _live_body(sender_id)
	var gold_moved := 0
	if cod and cod_price > 0:
		if not _debit_gold(holder_id, player, cod_price):
			return _refusal("insufficient_gold", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, extra_base)
		if not _credit_gold(sender_id, sender_body2, cod_price):
			_credit_gold(holder_id, player, cod_price)
			return _refusal("transfer_failed", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, extra_base)
		gold_moved = cod_price
	if cash > 0 and not _credit_gold(holder_id, player, cash):
		if gold_moved > 0:
			_debit_gold(holder_id, player, gold_moved)
			_credit_gold(sender_id, sender_body2, gold_moved)
		return _refusal("transfer_failed", "claim", holder_id, counterparty, mail_id,
			sender_id, recipient_id, extra_base)
	if not parcel.is_empty():
		var added: Array = []
		var parcel_ok := true
		for entry in parcel:
			var item_id2 := str((entry as Dictionary).get("item_id", ""))
			var qty2 := int((entry as Dictionary).get("quantity", 1))
			var item2 = _item_record(item_id2)
			if item2 == null or not bag.add_item(item2, qty2):
				parcel_ok = false
				break
			added.append({"item_id": item_id2, "quantity": qty2})
		if not parcel_ok:
			for put in added:
				bag.remove_item_by_id(str((put as Dictionary).get("item_id", "")), int((put as Dictionary).get("quantity", 1)))
			if cash > 0:
				_debit_gold(holder_id, player, cash)
			if gold_moved > 0:
				_debit_gold(holder_id, player, gold_moved)
				_credit_gold(sender_id, sender_body2, gold_moved)
			return _refusal("bag_full", "claim", holder_id, counterparty, mail_id,
				sender_id, recipient_id, extra_base)
	# Keep the parcel/cash fields on the claimed record for the read-back.
	mail["status"] = "claimed"
	mail["claimed_at"] = _now()
	var sentence := "%s claimed mail #%d from %s%s." % [
		_display_name(holder_id, player), mail_id, sender_id,
		(" and paid %d gold" % gold_moved) if gold_moved > 0 else ""]
	var receipt := _write_receipt("claim", true, "", sentence, mail_id,
		holder_id, counterparty, sender_id, recipient_id,
		_merge(extra_base, {"gold_moved": gold_moved}))
	mail["claim_receipt_id"] = int(receipt["id"])
	_commit()
	mail_claimed.emit(holder_id, mail_id, gold_moved)
	return {"ok": true, "reason": "", "sentence": sentence, "mail_id": mail_id,
		"mail": mail.duplicate(true), "gold_moved": gold_moved,
		"receipt": receipt, "receipt_id": int(receipt["id"])}


## ------------------------------------------------------------------
## ESCROW DOORS (T177-SYN-F7N1Y)
##
## A parcel TRADE holds goods between two players. It composes these doors
## instead of re-implementing the bag, purse and receipt laws, so this service
## stays their only owner: a deposit takes goods out, a settle puts them in, and
## every row a player reads comes from the one receipt book.
## ------------------------------------------------------------------

## Take `parcel` + `gold` OUT of a player's bag and purse (a deposit into a held
## trade). All-or-nothing: a short bag or a short purse moves nothing.
func take_goods(player_id: String, player, parcel: Array, gold: int) -> Dictionary:
	var norm: Array = _normalize_parcel(parcel)
	if norm.size() < (parcel as Array).size():
		return {"ok": false, "reason": "invalid_parcel"}
	var body = player if player != null else _live_body(player_id)
	var bag = _bag_of(player_id)
	if not norm.is_empty():
		if bag == null:
			return {"ok": false, "reason": "no_inventory"}
		for entry in norm:
			var item_id := str((entry as Dictionary).get("item_id", ""))
			var qty := int((entry as Dictionary).get("quantity", 1))
			if _item_record(item_id) == null:
				return {"ok": false, "reason": "invalid_parcel"}
			if _bag_count(bag, item_id) < qty:
				return {"ok": false, "reason": "parcel_missing"}
	if gold > 0:
		var held := _read_gold(player_id, body)
		if held < 0 or held < gold:
			return {"ok": false, "reason": "insufficient_gold"}
	var removed: Array = []
	for entry in norm:
		var item_id2 := str((entry as Dictionary).get("item_id", ""))
		var qty2 := int((entry as Dictionary).get("quantity", 1))
		if not bag.remove_item_by_id(item_id2, qty2):
			for taken in removed:
				var rec = _item_record(str((taken as Dictionary).get("item_id", "")))
				if rec != null and bag.has_method("add_item"):
					bag.add_item(rec, int((taken as Dictionary).get("quantity", 1)))
			return {"ok": false, "reason": "parcel_missing"}
		removed.append({"item_id": item_id2, "quantity": qty2})
	if gold > 0 and not _debit_gold(player_id, body, gold):
		for taken in removed:
			var rec2 = _item_record(str((taken as Dictionary).get("item_id", "")))
			if rec2 != null and bag.has_method("add_item"):
				bag.add_item(rec2, int((taken as Dictionary).get("quantity", 1)))
		return {"ok": false, "reason": "insufficient_gold"}
	return {"ok": true, "reason": "", "parcel": norm, "gold": gold}

## Can this player receive `parcel` + `gold` right now? "" when they can.
func can_receive(player_id: String, player, parcel: Array, gold: int) -> String:
	var body = player if player != null else _live_body(player_id)
	if gold > 0 and not _has_purse(player_id, body):
		return "no_purse"
	var norm: Array = _normalize_parcel(parcel)
	if norm.is_empty():
		return ""
	var bag = _bag_of(player_id)
	if bag == null:
		return "no_inventory"
	for entry in norm:
		var item = _item_record(str((entry as Dictionary).get("item_id", "")))
		if item == null:
			return "invalid_parcel"
		if not bag.can_add(item, int((entry as Dictionary).get("quantity", 1))):
			return "bag_full"
	return ""

## Put `parcel` + `gold` INTO a player's bag and purse. All-or-nothing.
func give_goods(player_id: String, player, parcel: Array, gold: int) -> Dictionary:
	var refusal := can_receive(player_id, player, parcel, gold)
	if refusal != "":
		return {"ok": false, "reason": refusal}
	var body = player if player != null else _live_body(player_id)
	var bag = _bag_of(player_id)
	var norm: Array = _normalize_parcel(parcel)
	var added: Array = []
	for entry in norm:
		var item_id := str((entry as Dictionary).get("item_id", ""))
		var qty := int((entry as Dictionary).get("quantity", 1))
		var item = _item_record(item_id)
		if item == null or not bag.add_item(item, qty):
			for put in added:
				bag.remove_item_by_id(str((put as Dictionary).get("item_id", "")), int((put as Dictionary).get("quantity", 1)))
			return {"ok": false, "reason": "bag_full"}
		added.append({"item_id": item_id, "quantity": qty})
	if gold > 0 and not _credit_gold(player_id, body, gold):
		for put in added:
			bag.remove_item_by_id(str((put as Dictionary).get("item_id", "")), int((put as Dictionary).get("quantity", 1)))
		return {"ok": false, "reason": "transfer_failed"}
	return {"ok": true, "reason": ""}

## BOTH directions in ONE step: A's held goods to B and B's to A, one receipt
## per party, one commit. Nothing moves unless BOTH sides can receive, and a
## failed second leg undoes the first, so a settle cannot half-happen.
func settle_exchange(a_id: String, a_body, a_parcel: Array, a_gold: int,
		b_id: String, b_body, b_parcel: Array, b_gold: int, trade_id: int) -> Dictionary:
	var a_refusal := can_receive(a_id, a_body, b_parcel, b_gold)
	if a_refusal != "":
		return {"ok": false, "reason": a_refusal, "side": a_id}
	var b_refusal := can_receive(b_id, b_body, a_parcel, a_gold)
	if b_refusal != "":
		return {"ok": false, "reason": b_refusal, "side": b_id}
	var to_b: Dictionary = give_goods(b_id, b_body, a_parcel, a_gold)
	if not bool(to_b.get("ok", false)):
		return to_b
	var to_a: Dictionary = give_goods(a_id, a_body, b_parcel, b_gold)
	if not bool(to_a.get("ok", false)):
		var back: Dictionary = take_goods(b_id, b_body, a_parcel, a_gold)
		if not bool(back.get("ok", false)):
			return {"ok": false, "reason": "settle_rollback_failed"}
		return to_a
	var receipt_a := _write_receipt("trade", true, "",
			"%s received %s and %d gold from %s in trade #%d." % [
				a_id, _parcel_summary(b_parcel), b_gold, b_id, trade_id],
			0, a_id, b_id, "", "",
			{"trade_id": trade_id, "parcel": (b_parcel as Array).duplicate(true), "gold": b_gold})
	var receipt_b := _write_receipt("trade", true, "",
			"%s received %s and %d gold from %s in trade #%d." % [
				b_id, _parcel_summary(a_parcel), a_gold, a_id, trade_id],
			0, b_id, a_id, "", "",
			{"trade_id": trade_id, "parcel": (a_parcel as Array).duplicate(true), "gold": a_gold})
	_commit()
	return {"ok": true, "reason": "", "receipt_ids": {a_id: int(receipt_a["id"]), b_id: int(receipt_b["id"])}}

## A receipt row in the ONE receipt book, for a trade deposit, return or refusal.
func escrow_receipt(kind: String, ok: bool, reason: String, sentence: String,
		actor_id: String, counterparty_id: String, trade_id: int, extra: Dictionary = {}) -> Dictionary:
	var body: Dictionary = extra.duplicate(true)
	body["trade_id"] = trade_id
	var receipt := _write_receipt(kind, ok, reason, sentence, 0, actor_id, counterparty_id, "", "", body)
	_commit()
	return receipt

## ------------------------------------------------------------------
## CHAT COMMANDS (/mail /sendmail /claimmail /mailreceipt)
## ------------------------------------------------------------------

func handle_mail_command(sender_id: String, command: String, args: Array) -> bool:
	var player = _live_body(sender_id)
	if player == null:
		return false
	match command:
		"mail":
			_notify(sender_id, format_mailbox(sender_id))
			return true
		"claimmail":
			if args.is_empty() or not str(args[0]).strip_edges().is_valid_int():
				_notify(sender_id, "Usage: claimmail <mail_id>")
				return true
			var answer := claim_mail(player, int(str(args[0]).strip_edges()))
			_notify(sender_id, str(answer.get("sentence", "")))
			return true
		"mailreceipt":
			return _cmd_mail_receipt(sender_id, args)
		"sendmail":
			return _cmd_sendmail(sender_id, player, args)
		_:
			return false

func _cmd_sendmail(sender_id: String, player, args: Array) -> bool:
	if args.size() < 2:
		_notify(sender_id, "Usage: sendmail <to> <subject> <letter> [cash=N] [cod=N] [parcel=item_id:qty,...]")
		return true
	var to_id := str(args[0]).strip_edges()
	var subject := str(args[1]).strip_edges()
	var words: Array = []
	var parcel: Array = []
	var cash := 0
	var cod := 0
	for i in range(2, args.size()):
		var tok := str(args[i]).strip_edges()
		if tok.begins_with("cash="):
			var cs := tok.substr(5)
			cash = int(cs) if cs.is_valid_int() else -1
		elif tok.begins_with("cod="):
			var ps := tok.substr(4)
			cod = int(ps) if ps.is_valid_int() else -1
		elif tok.begins_with("parcel="):
			for part in tok.substr(7).split(",", false):
				var bits := part.split(":")
				var qty := int(bits[1]) if bits.size() > 1 and bits[1].is_valid_int() else 1
				parcel.append({"item_id": bits[0].strip_edges(), "quantity": qty})
		else:
			words.append(tok)
	var answer := send_mail(player, to_id, subject, " ".join(words), parcel, cash, cod)
	_notify(sender_id, str(answer.get("sentence", "")))
	return true

func _cmd_mail_receipt(sender_id: String, args: Array) -> bool:
	if args.is_empty():
		var latest := latest_receipt_for(sender_id)
		if latest.is_empty():
			_notify(sender_id, "No mail receipts yet.")
		else:
			_notify(sender_id, format_receipt(latest))
		return true
	if not str(args[0]).strip_edges().is_valid_int():
		_notify(sender_id, "Usage: mailreceipt [n]")
		return true
	var receipt := get_receipt(int(str(args[0]).strip_edges()))
	if receipt.is_empty() or not receipts_for(sender_id).any(func(r): return int(r.get("id", -1)) == int(receipt.get("id", -2))):
		_notify(sender_id, "No receipt with that number belongs to you.")
		return true
	_notify(sender_id, format_receipt(receipt))
	return true

func _notify(player_id: String, message: String) -> void:
	var ns = _svc("NotificationService")
	if ns != null and ns.has_method("notify"):
		ns.notify(NotifKind.AUTO_ACTION, message, "MailService",
			"mail:%s:%s" % [player_id, message.hash()], {}, player_id)
	else:
		GameLog.info("MailService [%s]: %s" % [player_id, message])
