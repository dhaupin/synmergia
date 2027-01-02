## The parcel-trade PANEL (T0G2YG-SYN-CPTEN).
##
## The service settles an exchange; this pins the sheet a player starts one
## from, driven through the REAL buttons on a REAL service:
##
##   A. THE GATE. With no body (and no local player) the sheet NAMES the
##      reason and every verb is disabled -- a click is never answered with a
##      refusal the sheet could have predicted.
##   B. OPEN. Naming a counterparty and pressing Open writes a real open trade
##      in the service, and the sheet's status is the SERVICE's sentence.
##   C. DEPOSIT. A bag row added to the parcel is a DRAFT ("ready"); pressing
##      Deposit moves it into escrow: the bag loses it, the row holds it and
##      the sheet shows it as "(held)" with the draft cleared.
##   D. THEIR SIDE. The counterparty deposits through the service; the sheet's
##      TheirList gains the row on the service signal, so the leg a player
##      cannot see any other way really appears.
##   E. CONFIRM + RECEIPT. Confirm once -> waiting; the counterparty confirms
##      -> the sheet's receipt line names the MailService receipts and the
##      trade is completed.
##   F. REFUSALS ARE THE SERVICE'S. A deposit with nothing chosen and a self
##      trade both show the service's own refusal words and move nothing.
##   G. THE DOORS. The panel is registered in MenuManager's LAZY_PANELS at
##      z 500, the menu bar carries a row for it, and `_get_panel` -- the one
##      reader every door ends in -- really ANSWERS the built panel (a
##      registered id with no match case there is refused, which is a row
##      that does nothing).
##
## Run: godot --headless --path game --script res://tests/test_parcel_trade_panel.gd
extends SceneTree

const InvComp = preload("res://core/components/inventory_component.gd")
const PANEL_PATH := "res://ui/social/parcel_trade_ui.gd"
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
var _panel: Node = null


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
	print("--- PARCEL TRADE PANEL TEST ---")
	await process_frame
	var root_node := get_root()
	var ds = root_node.get_node_or_null("DataService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	if ds == null or inv_svc == null:
		_fail("DataService or InventoryService autoload missing")
		_finish()
		return
	var stub := EntityStub.new()
	stub.name = "ParcelPanelEntityStub"
	root_node.add_child(stub)
	_stub = stub
	_mail = load(MAIL_PATH).new()
	_mail.name = "ParcelPanelMail"
	_mail.set_service_override("EntityService", stub)
	root_node.add_child(_mail)
	_mail.set_test_now(START_NOW)
	_svc = load(SVC_PATH).new()
	_svc.name = "ParcelPanelTradeService"
	root_node.add_child(_svc)
	_svc.clear_test_state()
	_svc.set_mail_override(_mail)
	_svc.set_service_override("EntityService", stub)
	_svc.set_service_override("NotificationService", null)
	_svc.set_test_now(START_NOW)

	_leg_gate_without_a_body()
	_leg_open_from_the_sheet()
	_leg_deposit_escrows_the_draft()
	_leg_their_side_appears()
	_leg_confirm_and_receipt()
	_leg_refusals_are_the_services()
	_leg_doors()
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
	get_root().get_node("InventoryService").register_inventory(pid, bag)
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


func _make_panel(body) -> Node:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	_panel = load(PANEL_PATH).new()
	_panel.name = "ParcelTradeUIPanel"
	get_root().add_child(_panel)
	_panel.set_trade_service(_svc)
	if body != null:
		_panel.set_player_body(body)
	return _panel


func _btn(panel: Node, node_name: String) -> Button:
	return panel.find_child(node_name, true, false) as Button


func _list(panel: Node, node_name: String) -> ItemList:
	return panel.find_child(node_name, true, false) as ItemList


func _label(panel: Node, node_name: String) -> Label:
	return panel.find_child(node_name, true, false) as Label


func _rows(list: ItemList) -> Array:
	var out: Array = []
	for i in range(list.item_count):
		out.append(list.get_item_text(i))
	return out


## --- A: the gate ------------------------------------------------------------

func _leg_gate_without_a_body() -> void:
	var panel := _make_panel(null)
	panel.open("")
	var status := _label(panel, "StatusLabel")
	if status == null or status.text.strip_edges() == "":
		_fail("A: an empty sheet must NAME why it is empty")
		return
	if not status.text.contains("No body"):
		_fail("A: the empty sheet's reason must name the body (got '%s')" % status.text)
		return
	for verb in ["OpenTradeButton", "AddToParcelButton", "DepositButton",
			"ConfirmButton", "CancelButton"]:
		var btn := _btn(panel, verb)
		if btn == null:
			_fail("A: %s is missing" % verb)
			return
		if not btn.disabled:
			_fail("A: %s must be disabled with no body" % verb)
			return
	_ok("A: no body -> the sheet names it and every verb is disabled")


## --- B: open ----------------------------------------------------------------

func _leg_open_from_the_sheet() -> void:
	var a := _body("pp_a", 1000)
	_body("pp_b", 1000)
	_bag("pp_a", ITEM, 2)
	_bag("pp_b", ITEM2, 3)
	var panel := _make_panel(a)
	panel.open("pp_a")
	var field := panel.find_child("CounterpartyInput", true, false) as LineEdit
	if field == null:
		_fail("B: CounterpartyInput is missing")
		return
	field.text = "pp_b"
	# text_changed fires for a real keypress; a test sets .text, so the sheet's
	# own listener must be poked the same way a keystroke would.
	field.text_changed.emit("pp_b")
	var open_btn := _btn(panel, "OpenTradeButton")
	if open_btn == null or open_btn.disabled:
		_fail("B: Open must be enabled once a counterparty is named")
		return
	open_btn.pressed.emit()
	var rows: Array = _svc.open_trades_for("pp_a")
	if rows.size() != 1:
		_fail("B: pressing Open must write ONE open trade in the service (got %d)" % rows.size())
		return
	var status := _label(panel, "StatusLabel")
	if not status.text.contains("opened"):
		_fail("B: the status must be the service's sentence (got '%s')" % status.text)
		return
	var deposit_btn := _btn(panel, "DepositButton")
	if deposit_btn == null or not deposit_btn.disabled:
		_fail("B: Deposit stays disabled until something is in your side")
		return
	_ok("B: Open writes a real trade and the sheet shows the service's sentence")


## --- C: deposit -------------------------------------------------------------

func _leg_deposit_escrows_the_draft() -> void:
	var a = _stub.bodies.get("pp_a", null)
	var bag_a = get_root().get_node("InventoryService").get_inventory("pp_a")
	var panel := _panel
	var bag_list := _list(panel, "BagList")
	if bag_list == null or bag_list.item_count == 0:
		_fail("C: the bag list must show the player's items")
		return
	bag_list.select(0)
	var add_btn := _btn(panel, "AddToParcelButton")
	add_btn.pressed.emit()
	var parcel := _list(panel, "ParcelList")
	if parcel.item_count != 1 or not str(_rows(parcel)[0]).contains("ready"):
		_fail("C: Add must stage a DRAFT row (got %s)" % str(_rows(parcel)))
		return
	var gold: Node = panel.find_child("GoldInput", true, false)
	gold.value = 250
	var deposit_btn := _btn(panel, "DepositButton")
	if deposit_btn.disabled:
		_fail("C: Deposit must be enabled once the draft holds something")
		return
	deposit_btn.pressed.emit()
	if _count(bag_a, ITEM) != 1:
		_fail("C: the deposit must LEAVE the bag (count %d, expected 1 of 2)" % _count(bag_a, ITEM))
		return
	if int(a.gold) != 750:
		_fail("C: the deposit must LEAVE the purse (gold %d, expected 750)" % int(a.gold))
		return
	var held := _rows(_list(panel, "ParcelList"))
	var joined := " | ".join(held)
	if not joined.contains("held"):
		_fail("C: the sheet must show the deposit as HELD (got %s)" % joined)
		return
	if joined.contains("ready"):
		_fail("C: a successful deposit must clear the draft (got %s)" % joined)
		return
	if int(gold.value) != 0:
		_fail("C: a successful deposit must zero the gold stepper (got %d)" % int(gold.value))
		return
	_ok("C: Deposit escrows the draft -- bag and purse lose it, the sheet shows it HELD")


## --- D: their side ----------------------------------------------------------

func _leg_their_side_appears() -> void:
	var b = _stub.bodies.get("pp_b", null)
	var rows: Array = _svc.open_trades_for("pp_a")
	var tid := int(rows[0].get("id", 0))
	var dep: Dictionary = _svc.deposit(b, tid, [{"item_id": ITEM2, "quantity": 2}], 50)
	if not bool(dep.get("ok", false)):
		_fail("D: the counterparty's deposit was refused: %s" % dep.get("sentence", ""))
		return
	var theirs := _rows(_list(_panel, "TheirList"))
	if theirs.size() == 0:
		_fail("D: the counterparty's deposit must APPEAR on the sheet (the signal refresh)")
		return
	if not " | ".join(theirs).contains("Shield"):
		_fail("D: their side must name what they deposited (got %s)" % str(theirs))
		return
	var line := _label(_panel, "TheirGoldLabel")
	if line == null or not line.text.contains("deposited"):
		_fail("D: the their-side line must say they deposited (got '%s')" % (line.text if line else ""))
		return
	_ok("D: the counterparty's deposit appears on the sheet through the service signal")


## --- E: confirm + receipt ---------------------------------------------------

func _leg_confirm_and_receipt() -> void:
	var b = _stub.bodies.get("pp_b", null)
	var rows: Array = _svc.open_trades_for("pp_a")
	var tid := int(rows[0].get("id", 0))
	var confirm_btn := _btn(_panel, "ConfirmButton")
	if confirm_btn == null or confirm_btn.disabled:
		_fail("E: Confirm must be enabled once your side holds a deposit")
		return
	confirm_btn.pressed.emit()
	var status := _label(_panel, "StatusLabel")
	if not status.text.contains("waiting"):
		_fail("E: the first confirmation must say it is waiting (got '%s')" % status.text)
		return
	if str(_svc.get_trade(tid).get("state", "")) != "open":
		_fail("E: one confirmation must not settle the trade")
		return
	var second: Dictionary = _svc.confirm(b, tid)
	if not bool(second.get("settled", false)):
		_fail("E: the counterparty's confirmation must settle the trade")
		return
	var receipt := _label(_panel, "ReceiptLabel")
	if receipt == null or receipt.text.strip_edges() == "":
		_fail("E: a settle must write a receipt line on the sheet")
		return
	var ids: Dictionary = second.get("receipt_ids", {})
	for pid in ids:
		if not receipt.text.contains(str(ids[pid])):
			_fail("E: the receipt line must name receipt %s for %s (got '%s')" % [str(ids[pid]), str(pid), receipt.text])
			return
	if not receipt.text.contains("completed"):
		_fail("E: the receipt line must say the trade completed (got '%s')" % receipt.text)
		return
	_ok("E: confirm once -> waiting; their confirm -> the receipt line names the receipts")


## --- F: refusals ------------------------------------------------------------

func _leg_refusals_are_the_services() -> void:
	var a = _stub.bodies.get("pp_a", null)
	_body("pp_c", 10)
	_bag("pp_c", ITEM, 1)
	var panel := _make_panel(a)
	panel.open("pp_a")
	# A fresh sheet with no trade: a deposit click cannot even fire, and the
	# tooltip says why (the gate before the service).
	var deposit_btn := _btn(panel, "DepositButton")
	if not deposit_btn.disabled:
		_fail("F: Deposit must be disabled before a trade is open")
		return
	if deposit_btn.tooltip_text.strip_edges() == "":
		_fail("F: a disabled verb must carry its reason on the tooltip")
		return
	# A self trade IS a click the sheet allows: the service must answer it.
	var field := panel.find_child("CounterpartyInput", true, false) as LineEdit
	field.text = "pp_a"
	field.text_changed.emit("pp_a")
	var open_btn := _btn(panel, "OpenTradeButton")
	open_btn.pressed.emit()
	var status := _label(panel, "StatusLabel")
	var words := str(_svc.refusal_words("self_trade"))
	if status.text != words:
		_fail("F: a self trade must show the service's own words ('%s', got '%s')" % [words, status.text])
		return
	if not _svc.open_trades_for("pp_a").is_empty():
		_fail("F: a refused open must write nothing")
		return
	_ok("F: a disabled verb names its reason, and a refused open shows the service's words")


## --- G: the doors -----------------------------------------------------------

func _leg_doors() -> void:
	var mm_src := FileAccess.get_file_as_string("res://ui/components/menu_manager.gd")
	if not mm_src.contains('"ptrade": ["res://ui/social/parcel_trade_ui.gd", "ParcelTradeUI", 500]'):
		_fail("G: the panel must be registered in LAZY_PANELS at z 500")
		return
	var bar := FileAccess.get_file_as_string("res://ui/components/main_menu_bar.gd")
	if not bar.contains('{"id": "ptrade", "text": "Parcel Trade"}'):
		_fail("G: the menu bar must carry a Parcel Trade row")
		return
	# REGISTRATION IS NOT REACHABILITY. `_get_panel` is the reader every door
	# ends in and its match ladder has a `_: return null` default, so an id in
	# LAZY_PANELS with no case there BUILDS the panel and then refuses the open
	# ("No panel named ..."). The first cut had the registry entry and the row
	# and neither door could open it.
	var mm_script: GDScript = load("res://ui/components/menu_manager.gd")
	if mm_script == null:
		_fail("G: menu_manager.gd must load")
		return
	var mm = mm_script.new()
	var panel = mm._get_panel("ptrade")
	if panel == null:
		_fail("G: _get_panel('ptrade') must answer the panel -- a LAZY_PANELS id with no match case is refused")
		return
	if not (panel is Control):
		_fail("G: the door must answer a Control")
		return
	if str(panel.name) != "ParcelTradeUI":
		_fail("G: the built panel must carry the registered node name (got '%s')" % str(panel.name))
		return
	if int(panel.z_index) != 500:
		_fail("G: the built panel must sit at z 500 (got %d)" % int(panel.z_index))
		return
	if mm._get_panel("ptrade") != panel:
		_fail("G: the lazy build is once -- a second ask must answer the same panel")
		return
	# A dead door stays dead. The first cut opened the panel from ChatService
	# through "/root/MenuManager", a path that does not exist (MenuManager is a
	# child of HudLayer with a static `instance`), so `/ptrade` silently fell
	# back to the service; and an autoload may not reach a banned UI screen by
	# class name either.
	var chat := FileAccess.get_file_as_string("res://core/services/chat_service.gd")
	if chat.contains("/root/MenuManager"):
		_fail("G: ChatService must not carry a /root/MenuManager door -- that path does not exist")
		return
	mm.free()
	_ok("G: LAZY_PANELS + the menu-bar row + _get_panel answers the panel at z 500 (built once)")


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
