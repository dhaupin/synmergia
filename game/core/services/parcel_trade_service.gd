## ParcelTradeService - player-to-player parcel trading with escrow (T177-SYN-F7N1Y)
##
## The gap this closes: mail is one-directional (send, then the other side
## claims), and an in-person trade needs both players online and within
## TRADE_RANGE. A parcel trade is the two-way version of a mail parcel -- each
## side deposits an item and gold into ONE held trade, both confirm, and the two
## deposits move in a single step with a receipt for each side.
##
## Two laws:
##  1. ESCROW. A deposit LEAVES the depositor's bag and purse at once and is
##     held in the trade row, so neither side can spend it twice while the other
##     side thinks. Nothing reaches the counterparty until both sides confirm.
##  2. ONE STEP. Completion hands BOTH parcels over in one call with one commit
##     (MailService.settle_exchange), so a trade cannot half-happen.
##
## The bag, purse and receipt laws belong to MailService (one owner); this
## service composes its escrow doors rather than copying them. Rows ride the
## named, durable "parcel_trades" store, so a held trade survives a restart.
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

const STORE_NAME: String = "parcel_trades"
const TRADES_KEY: String = "parcel_trade:trades"
const NEXT_KEY: String = "parcel_trade:next_id"

## A side's held goods are bounded the way a mail parcel is.
const MAX_STACKS: int = 8
const MAX_ITEMS: int = 40
const MAX_GOLD: int = 1000000
const MAX_OPEN_PER_PLAYER: int = 5
const EXPIRY_SECONDS: int = 3 * 86400

const TRADE_WORDS: Dictionary = {
	"invalid_player": "That trade has no player behind it.",
	"unknown_counterparty": "No such player to trade with.",
	"self_trade": "A trade needs two different players.",
	"too_many_open": "You already have too many trades open.",
	"unknown_trade": "No such trade.",
	"not_party": "That trade is not yours.",
	"trade_closed": "That trade is already closed.",
	"already_confirmed": "You have already confirmed this trade.",
	"nothing_deposited": "Put an item or gold in before confirming.",
	"empty_deposit": "A deposit needs an item or gold.",
	"too_many_stacks": "That is more item stacks than one side may hold.",
	"too_many_items": "That is more items than one side may hold.",
	"too_much_gold": "That is more gold than one side may hold.",
	"parcel_missing": "You do not have that item in your bag.",
	"insufficient_gold": "You do not have that much gold.",
	"bag_full": "The receiving bag is full.",
	"no_inventory": "The receiving bag cannot be opened.",
	"no_purse": "The receiving purse cannot be opened.",
	"invalid_parcel": "That item cannot be traded.",
	"counterparty_busy": "That player is already in a trade with someone else.",
}

signal trade_opened(trade_id: int, from_id: String, to_id: String)
signal trade_deposited(trade_id: int, player_id: String, items: int, gold: int)
signal trade_confirmed(trade_id: int, player_id: String)
signal trade_completed(trade_id: int, a_id: String, b_id: String, receipt_ids: Dictionary)
signal trade_cancelled(trade_id: int, by_id: String)
signal trade_expired(trade_id: int)

var _trades: Dictionary = {}   # trade_id (int) -> row
var _next_id: int = 1
var _test_now: int = -1
var _mail_override: Node = null
var _test_overrides: Dictionary = {}

## ============================================================================
## LIFECYCLE
## ============================================================================

func _ready() -> void:
	_load_all()
	GameLog.info("ParcelTradeService: %d trade(s) on the book" % _trades.size())

func _process(_delta: float) -> void:
	process_expiry()

## The escrow doors this service composes. One owner for bag/purse/receipts.
func _mail() -> Node:
	if _mail_override != null and is_instance_valid(_mail_override):
		return _mail_override
	return get_node_or_null("/root/MailService")

func set_mail_override(node: Node) -> void:
	_mail_override = node

func _svc(service_name: String):
	if _test_overrides.has(service_name):
		return _test_overrides[service_name]
	return get_node_or_null(NodePath("/root/" + service_name))

## Test seam: force a service dependency to a stub.
func set_service_override(service_name: String, node) -> void:
	_test_overrides[service_name] = node

func _now() -> int:
	if _test_now >= 0:
		return _test_now
	return int(Time.get_unix_time_from_system())

func set_test_now(unix_now: int) -> void:
	_test_now = unix_now

func advance_test_clock(seconds: int) -> void:
	_test_now = _now() + seconds

func clear_test_state() -> void:
	_trades.clear()
	_next_id = 1
	_test_now = -1
	_mail_override = null
	_test_overrides.clear()

func refusal_words(code: String) -> String:
	return str(TRADE_WORDS.get(code, "The trade was refused."))

## ============================================================================
## STORAGE
## ============================================================================

func _store() -> DictStore:
	return DictStore.new(STORE_NAME)

## ONE write per event: the whole book and its counter travel together.
func _commit() -> void:
	_store().save_batch({TRADES_KEY: _trades, NEXT_KEY: _next_id})

## ONE batched read, mirroring _commit.
func _load_all() -> void:
	var bag: Dictionary = _store().get_many([TRADES_KEY, NEXT_KEY])
	_trades.clear()
	var next_raw: Variant = bag.get(NEXT_KEY, 1)
	_next_id = maxi(1, int(next_raw) if next_raw != null else 1)
	var raw = bag.get(TRADES_KEY, null)
	if raw is Dictionary:
		for key in (raw as Dictionary):
			var row = (raw as Dictionary)[key]
			if not (row is Dictionary):
				continue
			var trade := _normalize_trade(row as Dictionary)
			if int(trade["id"]) > 0:
				_trades[int(trade["id"])] = trade
				_next_id = maxi(_next_id, int(trade["id"]) + 1)

func _normalize_trade(raw: Dictionary) -> Dictionary:
	var trade: Dictionary = raw.duplicate(true)
	trade["id"] = int(raw.get("id", 0))
	trade["opened_by"] = str(raw.get("opened_by", ""))
	trade["opened_for"] = str(raw.get("opened_for", ""))
	trade["state"] = str(raw.get("state", "open"))
	trade["created_at"] = int(raw.get("created_at", 0))
	trade["expires_at"] = int(raw.get("expires_at", 0))
	trade["closed_at"] = int(raw.get("closed_at", 0))
	trade["close_reason"] = str(raw.get("close_reason", ""))
	trade["receipt_ids"] = {}
	var receipts = raw.get("receipt_ids", {})
	if receipts is Dictionary:
		for pid in (receipts as Dictionary):
			trade["receipt_ids"][str(pid)] = int((receipts as Dictionary)[pid])
	var sides: Dictionary = {}
	var raw_sides = raw.get("sides", {})
	if raw_sides is Dictionary:
		for pid in (raw_sides as Dictionary):
			var side = (raw_sides as Dictionary)[pid]
			if not (side is Dictionary):
				continue
			sides[str(pid)] = _normalize_side(side as Dictionary)
	trade["sides"] = sides
	return trade

func _normalize_side(raw: Dictionary) -> Dictionary:
	var side: Dictionary = {"items": [], "gold": int(raw.get("gold", 0)), "confirmed": bool(raw.get("confirmed", false))}
	var items = raw.get("items", [])
	if items is Array:
		for entry in (items as Array):
			if entry is Dictionary:
				var item_id := str((entry as Dictionary).get("item_id", "")).strip_edges()
				if item_id != "":
					side["items"].append({"item_id": item_id, "quantity": maxi(1, int((entry as Dictionary).get("quantity", 1)))})
	return side

## ============================================================================
## READ
## ============================================================================

func get_trade(trade_id: int) -> Dictionary:
	if not _trades.has(trade_id):
		return {}
	return (_trades[trade_id] as Dictionary).duplicate(true)

func list_trades(player_id: String) -> Array:
	var out: Array = []
	for id in _trades:
		var row: Dictionary = _trades[id]
		if _is_party(row, player_id):
			out.append((row as Dictionary).duplicate(true))
	out.sort_custom(func(a, b): return int(a["id"]) < int(b["id"]))
	return out

func open_trades_for(player_id: String) -> Array:
	return list_trades(player_id).filter(func(row): return str(row.get("state", "")) == "open")

func is_party(trade_id: int, player_id: String) -> bool:
	return _is_party(_trades.get(trade_id, {}), player_id)

func _is_party(row: Dictionary, player_id: String) -> bool:
	if row.is_empty() or player_id == "":
		return false
	return str(row.get("opened_by", "")) == player_id or str(row.get("opened_for", "")) == player_id

func _counterparty(row: Dictionary, player_id: String) -> String:
	if str(row.get("opened_by", "")) == player_id:
		return str(row.get("opened_for", ""))
	return str(row.get("opened_by", ""))

## ============================================================================
## OPEN
## ============================================================================

## Open a trade that NAMES the other player. They do not have to be online: the
## trade waits on the book until they deposit, confirm, or it expires.
func open_trade(player, counterparty_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _refuse("invalid_player", "open", "")
	var opener := str(player.entity_id)
	var other := counterparty_id.strip_edges()
	if other == "":
		return _refuse("unknown_counterparty", "open", opener, other)
	if other == opener:
		return _refuse("self_trade", "open", opener, other)
	if not _known_player(other):
		return _refuse("unknown_counterparty", "open", opener, other)
	if open_trades_for(opener).size() >= MAX_OPEN_PER_PLAYER:
		return _refuse("too_many_open", "open", opener, other)
	for row in open_trades_for(opener):
		if _counterparty(row, opener) == other:
			return _refuse("counterparty_busy", "open", opener, other)
	var now := _now()
	var trade: Dictionary = {
		"id": _next_id,
		"opened_by": opener,
		"opened_for": other,
		"state": "open",
		"created_at": now,
		"expires_at": now + EXPIRY_SECONDS,
		"closed_at": 0,
		"close_reason": "",
		"sides": {
			opener: {"items": [], "gold": 0, "confirmed": false},
			other: {"items": [], "gold": 0, "confirmed": false},
		},
		"receipt_ids": {},
	}
	_next_id += 1
	_trades[int(trade["id"])] = trade
	_commit()
	_escrow_receipt("trade_open", true, "", "%s opened trade #%d with %s." % [opener, int(trade["id"]), other],
			opener, other, int(trade["id"]))
	_notify(other, "%s opened a parcel trade with you (#%d). Deposit and confirm to accept." % [opener, int(trade["id"])])
	trade_opened.emit(int(trade["id"]), opener, other)
	return {"ok": true, "reason": "", "sentence": "Trade #%d opened with %s." % [int(trade["id"]), other],
			"trade": trade.duplicate(true), "trade_id": int(trade["id"])}

## ============================================================================
## DEPOSIT (the escrow half)
## ============================================================================

## Put an item and/or gold into the trade. The goods LEAVE the depositor at
## once and are held in the row until both sides confirm or the trade closes.
func deposit(player, trade_id: int, parcel: Array, gold: int) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _refuse("invalid_player", "deposit", "")
	var pid := str(player.entity_id)
	var row: Dictionary = _open_row(trade_id, pid)
	if row.is_empty():
		return _refuse(_last_reason, "deposit", pid, "", trade_id)
	var side: Dictionary = row["sides"][pid]
	if bool(side.get("confirmed", false)):
		return _refuse("already_confirmed", "deposit", pid, _counterparty(row, pid), trade_id)
	var wanted: Array = _clean_parcel(parcel)
	if wanted.size() < (parcel as Array).size():
		return _refuse("invalid_parcel", "deposit", pid, _counterparty(row, pid), trade_id)
	var add_gold := maxi(0, gold)
	if wanted.is_empty() and add_gold == 0:
		return _refuse("empty_deposit", "deposit", pid, _counterparty(row, pid), trade_id)
	var held_items := _held_items(side)
	var stacks := held_items.size() + wanted.size()
	var units := _held_units(side) + _parcel_units(wanted)
	var held_gold := int(side.get("gold", 0)) + add_gold
	if stacks > MAX_STACKS:
		return _refuse("too_many_stacks", "deposit", pid, _counterparty(row, pid), trade_id)
	if units > MAX_ITEMS:
		return _refuse("too_many_items", "deposit", pid, _counterparty(row, pid), trade_id)
	if held_gold > MAX_GOLD:
		return _refuse("too_much_gold", "deposit", pid, _counterparty(row, pid), trade_id)
	var taken: Dictionary = _mail().take_goods(pid, player, wanted, add_gold)
	if not bool(taken.get("ok", false)):
		return _refuse(str(taken.get("reason", "transfer_failed")), "deposit", pid, _counterparty(row, pid), trade_id)
	side["items"] = held_items + wanted
	side["gold"] = held_gold
	row["sides"][pid] = side
	_trades[int(row["id"])] = row
	_commit()
	_escrow_receipt("trade_deposit", true, "",
			"%s deposited %s and %d gold into trade #%d." % [pid, _parcel_summary(wanted), add_gold, int(row["id"])],
			pid, _counterparty(row, pid), int(row["id"]))
	_notify(_counterparty(row, pid), "%s deposited %s and %d gold into trade #%d." % [
			pid, _parcel_summary(wanted), add_gold, int(row["id"])])
	trade_deposited.emit(int(row["id"]), pid, _parcel_units(wanted), add_gold)
	return {"ok": true, "reason": "", "sentence": "Deposited %s and %d gold into trade #%d." % [
			_parcel_summary(wanted), add_gold, int(row["id"])], "trade": row.duplicate(true), "trade_id": int(row["id"])}

## ============================================================================
## CONFIRM (both sides -> ONE step)
## ============================================================================

func confirm(player, trade_id: int) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _refuse("invalid_player", "confirm", "")
	var pid := str(player.entity_id)
	var row: Dictionary = _open_row(trade_id, pid)
	if row.is_empty():
		return _refuse(_last_reason, "confirm", pid, "", trade_id)
	var side: Dictionary = row["sides"][pid]
	if bool(side.get("confirmed", false)):
		return _refuse("already_confirmed", "confirm", pid, _counterparty(row, pid), trade_id)
	if _held_items(side).is_empty() and int(side.get("gold", 0)) == 0:
		return _refuse("nothing_deposited", "confirm", pid, _counterparty(row, pid), trade_id)
	var other := _counterparty(row, pid)
	var other_side: Dictionary = row["sides"][other]
	if not bool(other_side.get("confirmed", false)):
		side["confirmed"] = true
		row["sides"][pid] = side
		_trades[int(row["id"])] = row
		_commit()
		_escrow_receipt("trade_confirm", true, "",
				"%s confirmed trade #%d; waiting on %s." % [pid, int(row["id"]), other],
				pid, other, int(row["id"]))
		trade_confirmed.emit(int(row["id"]), pid)
		_notify(other, "%s confirmed trade #%d. Your confirmation settles it." % [pid, int(row["id"])])
		return {"ok": true, "reason": "", "settled": false,
				"sentence": "Confirmed trade #%d; waiting on %s." % [int(row["id"]), other],
				"trade": row.duplicate(true), "trade_id": int(row["id"])}
	# Both sides are in: hand BOTH parcels over in one call, one commit.
	var settled: Dictionary = _mail().settle_exchange(
			row["opened_by"], _live_body(str(row["opened_by"])), _held_items(row["sides"][row["opened_by"]]),
			int(row["sides"][row["opened_by"]].get("gold", 0)),
			row["opened_for"], _live_body(str(row["opened_for"])), _held_items(row["sides"][row["opened_for"]]),
			int(row["sides"][row["opened_for"]].get("gold", 0)),
			int(row["id"]))
	if not bool(settled.get("ok", false)):
		return _refuse(str(settled.get("reason", "transfer_failed")), "confirm", pid, other, trade_id)
	row["state"] = "completed"
	row["closed_at"] = _now()
	row["close_reason"] = "completed"
	row["receipt_ids"] = settled.get("receipt_ids", {})
	_trades[int(row["id"])] = row
	_commit()
	trade_completed.emit(int(row["id"]), str(row["opened_by"]), str(row["opened_for"]), row["receipt_ids"])
	_notify(str(row["opened_by"]), "Trade #%d completed: goods exchanged." % int(row["id"]))
	_notify(str(row["opened_for"]), "Trade #%d completed: goods exchanged." % int(row["id"]))
	return {"ok": true, "reason": "", "settled": true,
			"sentence": "Trade #%d completed; both parcels moved in one step." % int(row["id"]),
			"trade": row.duplicate(true), "trade_id": int(row["id"]), "receipt_ids": row["receipt_ids"]}

## ============================================================================
## CANCEL / EXPIRE (the escrow goes home)
## ============================================================================

func cancel(player, trade_id: int) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _refuse("invalid_player", "cancel", "")
	var pid := str(player.entity_id)
	var row: Dictionary = _open_row(trade_id, pid)
	if row.is_empty():
		return _refuse(_last_reason, "cancel", pid, "", trade_id)
	var returned := _return_deposits(row, "trade_return", "cancelled")
	if not bool(returned.get("ok", false)):
		return _refuse(str(returned.get("reason", "transfer_failed")), "cancel", pid,
				_counterparty(row, pid), trade_id)
	row["state"] = "cancelled"
	row["closed_at"] = _now()
	row["close_reason"] = "cancelled"
	_trades[int(row["id"])] = row
	_commit()
	trade_cancelled.emit(int(row["id"]), pid)
	_notify(_counterparty(row, pid), "%s cancelled trade #%d; both deposits went home." % [pid, int(row["id"])])
	return {"ok": true, "reason": "", "sentence": "Trade #%d cancelled; both deposits went home." % int(row["id"]),
			"trade": row.duplicate(true), "trade_id": int(row["id"])}

## Every open trade past its window returns both deposits, with a receipt.
func process_expiry() -> Array:
	var expired: Array = []
	var now := _now()
	for id in _trades.keys():
		var row: Dictionary = _trades[id]
		if str(row.get("state", "")) != "open":
			continue
		if now < int(row.get("expires_at", 0)):
			continue
		var returned := _return_deposits(row, "trade_expired", "expired")
		if not bool(returned.get("ok", false)):
			continue
		row["state"] = "expired"
		row["closed_at"] = now
		row["close_reason"] = "expired"
		_trades[id] = row
		expired.append(id)
		_notify(str(row.get("opened_by", "")), "Trade #%d expired; both deposits went home." % int(id))
		_notify(str(row.get("opened_for", "")), "Trade #%d expired; both deposits went home." % int(id))
		trade_expired.emit(int(id))
	if not expired.is_empty():
		_commit()
	return expired

## Hand every side's held goods back to its owner. A side whose bag cannot take
## its own goods back refuses the whole close (fail closed: nothing is lost).
func _return_deposits(row: Dictionary, kind: String, reason: String) -> Dictionary:
	var sides: Dictionary = row.get("sides", {})
	for pid in sides:
		var side: Dictionary = sides[pid]
		var items := _held_items(side)
		var gold := int(side.get("gold", 0))
		if items.is_empty() and gold == 0:
			continue
		var back: Dictionary = _mail().give_goods(str(pid), _live_body(str(pid)), items, gold)
		if not bool(back.get("ok", false)):
			return {"ok": false, "reason": str(back.get("reason", "transfer_failed")), "side": str(pid)}
	for pid in sides:
		var side: Dictionary = sides[pid]
		var items2 := _held_items(side)
		var gold2 := int(side.get("gold", 0))
		if items2.is_empty() and gold2 == 0:
			continue
		_escrow_receipt(kind, true, "",
				"%s's deposit (%s and %d gold) returned from trade #%d (%s)." % [
					str(pid), _parcel_summary(items2), gold2, int(row["id"]), reason],
				str(pid), _counterparty(row, str(pid)), int(row["id"]))
		side["items"] = []
		side["gold"] = 0
		side["confirmed"] = false
		sides[pid] = side
	row["sides"] = sides
	return {"ok": true, "reason": ""}

## ============================================================================
## HELPERS
## ============================================================================

var _last_reason: String = ""

## The open row this player may act on, or {} with _last_reason set.
func _open_row(trade_id: int, player_id: String) -> Dictionary:
	_last_reason = ""
	if not _trades.has(trade_id):
		_last_reason = "unknown_trade"
		return {}
	var row: Dictionary = _trades[trade_id]
	if not _is_party(row, player_id):
		_last_reason = "not_party"
		return {}
	if str(row.get("state", "")) != "open":
		_last_reason = "trade_closed"
		return {}
	return row

func _known_player(player_id: String) -> bool:
	if player_id == "":
		return false
	if _live_body(player_id) != null:
		return true
	var inv = _svc("InventoryService")
	if inv != null and inv.has_method("get_inventory") and inv.get_inventory(player_id) != null:
		return true
	return false

func _live_body(player_id: String):
	var es = _svc("EntityService")
	if es != null and es.has_method("get_entity"):
		var body = es.get_entity(player_id)
		if body != null and is_instance_valid(body):
			return body
	return null

func _clean_parcel(parcel: Array) -> Array:
	var out: Array = []
	for entry in parcel:
		if not (entry is Dictionary):
			continue
		var item_id := str((entry as Dictionary).get("item_id", "")).strip_edges()
		if item_id == "":
			continue
		out.append({"item_id": item_id, "quantity": maxi(1, int((entry as Dictionary).get("quantity", 1)))})
	return out

func _held_items(side: Dictionary) -> Array:
	var items = side.get("items", [])
	return (items as Array).duplicate(true) if items is Array else []

func _held_units(side: Dictionary) -> int:
	var total := 0
	for entry in _held_items(side):
		total += int((entry as Dictionary).get("quantity", 1))
	return total

func _parcel_units(parcel: Array) -> int:
	var total := 0
	for entry in parcel:
		total += int((entry as Dictionary).get("quantity", 1))
	return total

func _parcel_summary(parcel: Array) -> String:
	if parcel.is_empty():
		return "nothing"
	var bits: Array = []
	for entry in parcel:
		bits.append("%d x %s" % [int((entry as Dictionary).get("quantity", 1)), str((entry as Dictionary).get("item_id", ""))])
	return ", ".join(bits)

func _escrow_receipt(kind: String, ok: bool, reason: String, sentence: String,
		actor_id: String, counterparty_id: String, trade_id: int, extra: Dictionary = {}) -> Dictionary:
	var mail := _mail()
	if mail == null or not mail.has_method("escrow_receipt"):
		return {}
	return mail.escrow_receipt(kind, ok, reason, sentence, actor_id, counterparty_id, trade_id, extra)

func _refuse(code: String, kind: String, actor_id: String, counterparty_id: String = "",
		trade_id: int = 0) -> Dictionary:
	var sentence := refusal_words(code)
	if trade_id > 0:
		_escrow_receipt("trade_refused", false, code, sentence, actor_id, counterparty_id, trade_id)
	return {"ok": false, "reason": code, "sentence": sentence, "trade_id": trade_id}

## Tell one player about a step of the exchange -- the ONE helper every step
## already calls. A live body gets the toast; a player who is AWAY has no HUD
## to toast and no process to keep it, so they get a LETTER in their mailbox
## (durable, read on return). Without that half a deposit landed in silence
## and the escrow waited on someone who never learned it existed.
func _notify(player_id: String, message: String) -> void:
	if player_id == "":
		return
	var live = _live_body(player_id)
	var ns = _svc("NotificationService")
	if live != null:
		if ns != null and ns.has_method("notify"):
			ns.notify(NotifKind.AUTO_ACTION, message, "ParcelTradeService",
					"ptrade:%s:%s" % [player_id, message.hash()], {}, player_id)
		else:
			GameLog.info("ParcelTradeService [%s]: %s" % [player_id, message])
		return
	# Away: the letter is the note. A refused letter (a full box) must never
	# fail the step that already happened.
	var mail = _mail()
	if mail != null and mail.has_method("system_note"):
		var note: Dictionary = mail.system_note(player_id, "Parcel trade", message)
		if not bool(note.get("ok", false)):
			GameLog.info("ParcelTradeService [%s]: note refused (%s)" % [player_id, str(note.get("reason", ""))])
		return
	GameLog.info("ParcelTradeService [%s]: %s" % [player_id, message])

## ============================================================================
## CHAT DOOR (/ptrade) -- the live caller, so a trade is reachable in play
## ============================================================================

## /ptrade                       list your open trades
## /ptrade open <player>         open a trade that names the other player
## /ptrade <id> add <item> [n]   deposit an item into trade <id>
## /ptrade <id> gold <n>         deposit gold into trade <id>
## /ptrade <id> confirm          confirm your side (the second one settles)
## /ptrade <id> cancel           close the trade and send both deposits home
func handle_trade_command(sender_id: String, _command: String, args: Array) -> bool:
	var player = _live_body(sender_id)
	if player == null:
		return false
	if args.is_empty() or str(args[0]).strip_edges() == "list":
		_notify(sender_id, format_trades(sender_id))
		return true
	var head := str(args[0]).strip_edges()
	if head == "open":
		if args.size() < 2:
			_notify(sender_id, "Usage: /ptrade open <player>")
			return true
		var opened: Dictionary = open_trade(player, str(args[1]).strip_edges())
		_notify(sender_id, str(opened.get("sentence", "")))
		return true
	if not head.is_valid_int():
		_notify(sender_id, "Usage: /ptrade [list | open <player> | <id> add <item> [n] | <id> gold <n> | <id> confirm | <id> cancel]")
		return true
	var tid := int(head)
	var verb := str(args[1]).strip_edges() if args.size() > 1 else ""
	var answer: Dictionary = {}
	if verb == "add":
		if args.size() < 3:
			_notify(sender_id, "Usage: /ptrade <id> add <item_id> [quantity]")
			return true
		var qty := 1
		if args.size() > 3 and str(args[3]).strip_edges().is_valid_int():
			qty = maxi(1, int(str(args[3]).strip_edges()))
		answer = deposit(player, tid, [{"item_id": str(args[2]).strip_edges(), "quantity": qty}], 0)
	elif verb == "gold":
		if args.size() < 3 or not str(args[2]).strip_edges().is_valid_int():
			_notify(sender_id, "Usage: /ptrade <id> gold <amount>")
			return true
		answer = deposit(player, tid, [], int(str(args[2]).strip_edges()))
	elif verb == "confirm":
		answer = confirm(player, tid)
	elif verb == "cancel":
		answer = cancel(player, tid)
	else:
		_notify(sender_id, "Usage: /ptrade <id> [add <item> [n] | gold <n> | confirm | cancel]")
		return true
	_notify(sender_id, str(answer.get("sentence", "")))
	return true

func format_trades(player_id: String) -> String:
	var rows := open_trades_for(player_id)
	if rows.is_empty():
		return "No open parcel trades."
	var bits: Array = []
	for row in rows:
		var pid := player_id
		var other := _counterparty(row, pid)
		var mine: Dictionary = row["sides"][pid]
		var theirs: Dictionary = row["sides"][other]
		bits.append("#%d with %s -- yours: %s + %d gold%s | theirs: %s + %d gold%s" % [
			int(row["id"]), other, _parcel_summary(_held_items(mine)), int(mine.get("gold", 0)),
			" (confirmed)" if bool(mine.get("confirmed", false)) else "",
			_parcel_summary(_held_items(theirs)), int(theirs.get("gold", 0)),
			" (confirmed)" if bool(theirs.get("confirmed", false)) else ""])
	return "
".join(bits)
