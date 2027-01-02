## The parcel-trade NOTE (T184-SYN-E43R5).
##
## The escrow could move goods and gold between two players and tell the other
## side only through a TOAST -- which is a live body's courtesy and nothing
## else. A player who was away when a deposit landed learned nothing, ever: the
## trade waited on someone who never knew it existed. `ParcelTradeService._notify`
## is the ONE helper every step already calls, so the fix is one predicate there:
##
##   N1. ONLINE. A live body gets the toast through NotificationService and NO
##       letter -- the two channels never double up.
##   N2. AWAY. A player with no body gets a LETTER in their mailbox for every
##       step (open, deposit), and the letter names the trade and the deposit.
##   N3. THE LETTER IS COMMITTED. The note is in the named "mail" store's
##       mailbox book, not just in the service's RAM (a real restart receipt is
##       game/tests/durable_restart.gd; this pins the write door).
##   N4. A FULL BOX MUST NOT FAIL THE STEP. The deposit still lands and the
##       trade still advances when the note cannot be delivered.
##   N5. THE ACTOR IS NEVER NOTED. Your own press is answered on your own sheet;
##       a note about your own action is noise.
##
## Run: godot --headless --path game --script res://tests/test_parcel_trade_notice.gd
extends SceneTree

const InvComp = preload("res://core/components/inventory_component.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const SVC_PATH := "res://core/services/parcel_trade_service.gd"
const MAIL_PATH := "res://core/services/mail_service.gd"
const START_NOW := 1700000000
const ITEM := "item_gear_sword_canon"
const BOX_KEY := "mail:mailboxes"

var _passed: int = 0
var _failed: int = 0
var _mail: Node = null
var _svc: Node = null
var _spy: Node = null


class Body extends Node3D:
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0


class EntityStub extends Node:
	var bodies: Dictionary = {}
	func get_entity(id: String):
		return bodies.get(id, null)
	func register_entity(entity, _metadata = null) -> void:
		if entity != null and "entity_id" in entity:
			bodies[str(entity.entity_id)] = entity


## The toast channel, recorded. NotificationService is an autoload the service
## reaches through its own seam, so this stands in for it without a HUD.
class NotifySpy extends Node:
	var calls: Array = []
	func notify(kind, message: String, source: String, dedupe: String = "",
			payload: Dictionary = {}, recipient: String = "") -> bool:
		calls.append({"kind": kind, "message": message, "source": source,
				"dedupe": dedupe, "payload": payload, "to": recipient})
		return true
	func sent_to(player_id: String) -> Array:
		var out: Array = []
		for call in calls:
			if str((call as Dictionary).get("to", "")) == player_id:
				out.append(call)
		return out


func _initialize() -> void:
	print("--- PARCEL TRADE NOTE TEST ---")
	await process_frame
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var stub := EntityStub.new()
	stub.name = "ParcelNoteEntityStub"
	root_node.add_child(stub)
	_spy = NotifySpy.new()
	_spy.name = "ParcelNoteNotifySpy"
	root_node.add_child(_spy)
	_mail = load(MAIL_PATH).new()
	_mail.name = "ParcelNoteMail"
	_mail.set_service_override("EntityService", stub)
	root_node.add_child(_mail)
	_mail.set_test_now(START_NOW)
	_svc = load(SVC_PATH).new()
	_svc.name = "ParcelNoteTradeService"
	root_node.add_child(_svc)
	_svc.clear_test_state()
	_svc.set_mail_override(_mail)
	_svc.set_service_override("EntityService", stub)
	_svc.set_service_override("NotificationService", _spy)
	_svc.set_test_now(START_NOW)

	_leg_online_gets_the_toast()
	_leg_away_gets_the_letter()
	_leg_the_letter_is_committed()
	_leg_a_full_box_never_fails_the_step()
	_leg_the_actor_is_never_noted()
	_finish()


## --- fixtures ---------------------------------------------------------------

func _body(pid: String, gold: int = 1000) -> Body:
	var body := Body.new()
	body.entity_id = pid
	body.display_name = pid
	body.gold = gold
	body.name = "Body_" + pid
	get_root().add_child(body)
	var stub = get_root().get_node("ParcelNoteEntityStub")
	stub.bodies[pid] = body
	return body


## A player who is KNOWN but has no body: exactly the away case the escrow
## must still reach.
func _away_player(pid: String) -> void:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	get_root().get_node("InventoryService").register_inventory(pid, bag)
	var item = get_root().get_node("DataService").get_item(ITEM)
	if item != null:
		bag.add_item(item, 2)


## A bag with the parcel item in it, for the body that DEPOSITS.
func _bag(pid: String, item_id: String, qty: int) -> void:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	get_root().get_node("InventoryService").register_inventory(pid, bag)
	var item = get_root().get_node("DataService").get_item(item_id)
	if item != null:
		bag.add_item(item, qty)


func _notes_for(pid: String) -> Array:
	return _mail.list_mailbox(pid)


## --- N1: a live body is toasted, never lettered -----------------------------

func _leg_online_gets_the_toast() -> void:
	var actor := _body("nt_actor")
	var other := _body("nt_live")
	var opened: Dictionary = _svc.open_trade(actor, "nt_live")
	if not bool(opened.get("ok", false)):
		_fail("N1: the trade must open (got '%s')" % str(opened.get("reason", "")))
		return
	var told: Array = _spy.sent_to("nt_live")
	if told.is_empty():
		_fail("N1: a live counterparty must hear about the trade on the toast channel")
		return
	if not str((told[0] as Dictionary).get("message", "")).contains("opened a parcel trade"):
		_fail("N1: the toast must say what happened (got '%s')" % str((told[0] as Dictionary).get("message", "")))
		return
	if not _notes_for("nt_live").is_empty():
		_fail("N1: a live body must NOT also get a letter -- the channels never double up")
		return
	_ok("N1: a live counterparty gets the toast and no letter")


## --- N2: an away player gets the letter -------------------------------------

func _leg_away_gets_the_letter() -> void:
	var actor := _body("nt_sender")
	_bag("nt_sender", ITEM, 2)
	_away_player("nt_away")
	var opened: Dictionary = _svc.open_trade(actor, "nt_away")
	if not bool(opened.get("ok", false)):
		_fail("N2: the trade must open (got '%s')" % str(opened.get("reason", "")))
		return
	var trade_id := int(opened.get("trade_id", 0))
	var deposited: Dictionary = _svc.deposit(actor, trade_id, [{"item_id": ITEM, "quantity": 1}], 25)
	if not bool(deposited.get("ok", false)):
		_fail("N2: the deposit must land (got '%s')" % str(deposited.get("reason", "")))
		return
	var notes: Array = _notes_for("nt_away")
	if notes.size() != 2:
		_fail("N2: the away player must have a letter for the open AND the deposit (got %d)" % notes.size())
		return
	var subjects: Array = []
	for note in notes:
		subjects.append(str((note as Dictionary).get("subject", "")))
	if not subjects.has("Parcel trade"):
		_fail("N2: the letters must carry the trade subject (got %s)" % str(subjects))
		return
	var letters := ""
	for note in notes:
		letters += str((note as Dictionary).get("letter", "")) + " "
	if not letters.contains("deposited") or not letters.contains("25 gold"):
		_fail("N2: the deposit letter must name the deposit and the gold (got '%s')" % letters)
		return
	if not _spy.sent_to("nt_away").is_empty():
		_fail("N2: an away player must not be toasted -- there is no HUD to toast")
		return
	_ok("N2: an away player gets a letter per step, naming the trade and the deposit")


## --- N3: the note is committed, not just remembered -------------------------

func _leg_the_letter_is_committed() -> void:
	var book: Dictionary = DictStore.new("mail").get_many([BOX_KEY])
	var boxes = book.get(BOX_KEY, null)
	if not (boxes is Dictionary) or not (boxes as Dictionary).has("nt_away"):
		_fail("N3: the note must reach the named 'mail' store's mailbox book")
		return
	var rows: Array = (boxes as Dictionary).get("nt_away", [])
	if rows.size() != 2:
		_fail("N3: the store must hold both letters (got %d)" % rows.size())
		return
	_ok("N3: the letters are in the named store's mailbox book (one commit)")


## --- N4: a full box never fails the step ------------------------------------

func _leg_a_full_box_never_fails_the_step() -> void:
	_away_player("nt_full")
	var box_max: int = _mail.mailbox_capacity()
	for i in range(box_max):
		_mail.system_note("nt_full", "Filler", "filler %d" % i)
	if _notes_for("nt_full").size() != box_max:
		_fail("N4: the box must be full before the deposit (got %d of %d)" % [_notes_for("nt_full").size(), box_max])
		return
	var actor := _body("nt_full_sender")
	var opened: Dictionary = _svc.open_trade(actor, "nt_full")
	if not bool(opened.get("ok", false)):
		_fail("N4: a full mailbox must not refuse the OPEN (got '%s')" % str(opened.get("reason", "")))
		return
	var trade_id := int(opened.get("trade_id", 0))
	var deposited: Dictionary = _svc.deposit(actor, trade_id, [], 10)
	if not bool(deposited.get("ok", false)):
		_fail("N4: a full mailbox must not refuse the DEPOSIT (got '%s')" % str(deposited.get("reason", "")))
		return
	var row: Dictionary = _svc.get_trade(trade_id)
	var side: Dictionary = (row.get("sides", {}) as Dictionary).get("nt_full_sender", {})
	if int(side.get("gold", 0)) != 10:
		_fail("N4: the deposit must still be held in the escrow")
		return
	if _notes_for("nt_full").size() != box_max:
		_fail("N4: a full box must not grow past its capacity")
		return
	_ok("N4: a full mailbox loses the note and never the deposit")


## --- N5: the actor is never noted ------------------------------------------

func _leg_the_actor_is_never_noted() -> void:
	for pid in ["nt_actor", "nt_sender", "nt_full_sender"]:
		if not _notes_for(pid).is_empty():
			_fail("N5: %s acted and must not be lettered about their own press" % pid)
			return
	var opened_by_actor: Array = _spy.sent_to("nt_actor")
	if not opened_by_actor.is_empty():
		_fail("N5: the opener must not be toasted about their own open")
		return
	_ok("N5: the actor is answered on their own sheet and never noted")


## --- harness ----------------------------------------------------------------

func _ok(what: String) -> void:
	_passed += 1
	print("PASS  " + what)


func _fail(what: String) -> void:
	_failed += 1
	print("FAIL  " + what)


func _finish() -> void:
	print("--- %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
