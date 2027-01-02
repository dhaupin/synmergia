## ParcelTradeUI - the parcel-trade panel (T0G2YG-SYN-CPTEN).
##
## ParcelTradeService settles an exchange; this is the sheet a player STARTS
## one from. One board: name a counterparty, put items and gold into YOUR
## side, watch THEIR side appear as they deposit, confirm ONCE, and read the
## receipt the service writes. Every word and every refusal is the service's
## own (`sentence` / `refusal_words`): the pane writes no second copy of the
## law, so a refusal here reads exactly as `/ptrade` would answer.
##
## The gates, in the order one click passes them:
##   1. the `ptrade` id in MenuManager.LAZY_PANELS -> one lazy build, z 500;
##   2. MenuManager.open_menu -> the open-panel stack, the z-stack and
##      `open(player_id)` (the local body's id, never a pane-local guess);
##   3. no live body or no service -> the sheet NAMES it and every verb stays
##      disabled, so no click is answered with a refusal it could predict;
##   4. a verb is disabled until its own precondition holds (a counterparty
##      named, something to deposit, nothing already confirmed), reason on
##      the tooltip;
##   5. the service refuses by name (self trade, unknown counterparty, closed
##      trade, double confirm) and that sentence is what the sheet shows.
##
## The door: `/ptrade` with no argument (chat) or the menu bar's row. The
## verbs (`/ptrade open|deposit|confirm|cancel|list`) stay for scripts.
extends "res://ui/components/ui_panel.gd"
class_name ParcelTradeUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")

const PANEL_W: float = 560.0
const PANEL_MAX_H: float = 620.0
const LIST_MIN_H: float = 88.0
const STATUS_HINT: String = "Name a counterparty, then Open a trade."

var _service: Node = null
var _body: Node = null
var _trade_id: int = 0
var _my_id: String = ""
## The parcel staged for the next deposit: [{item_id, quantity}]. It is a
## DRAFT; the deposit is the service's (the held rows come back from the row).
var _staged: Array = []

var _counterparty_input: LineEdit
var _open_btn: Button
var _bag_list: ItemList
var _add_btn: Button
var _parcel_list: ItemList
var _gold: QuantityStepper
var _deposit_btn: Button
var _cancel_btn: Button
var _their_list: ItemList
var _their_gold: Label
var _confirm_btn: Button
var _status: Label
var _receipt: Label


## --- service seams (the gate's other half) ----------------------------------

func _trade_service() -> Node:
	if _service != null and is_instance_valid(_service):
		return _service
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("ParcelTradeService")) if tree and tree.root else null


func _player_body() -> Node:
	if _body != null and is_instance_valid(_body):
		return _body
	return _get_local_player()


func _inventory_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null


func _data_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null


## Tell the pane which trade service to read (the test's seam, and the
## same shape `MailUI.set_mail_service` uses).
func set_trade_service(service: Node) -> void:
	_service = service


func set_player_body(body: Node) -> void:
	_body = body


func _my_id_of() -> String:
	var body := _player_body()
	if body != null and is_instance_valid(body) and "entity_id" in body:
		return str(body.entity_id)
	return ""


## --- the base's two hooks ---------------------------------------------------

func _setup_panel() -> void:
	set_title("Parcel Trade")
	set_panel_size(Vector2(PANEL_W, PANEL_MAX_H))


func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# A wrapped label with no authored width measures one line per character
	# before layout, so pin the text column from the rung ladder.
	var text_col: float = float(UIStyles.space("xl") * 10)

	var desc := Label.new()
	desc.name = "Description"
	desc.text = "Both sides deposit, then both confirm: the parcels move in one step."
	desc.theme_type_variation = "CaptionLabel"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = text_col
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(desc)

	# ONE drag-scroll body: the whole form scrolls on a small canvas, so the
	# Confirm button and the receipt line never leave the plate.
	var body_scroll := DragScroll.new()
	body_scroll.name = "BodyScroll"
	body_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 6)
	main.add_child(body_scroll)

	var body := VBoxContainer.new()
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UIStyles.space("sm"))
	body_scroll.set_content(body)

	_build_counterparty_row(body)
	_build_my_side(body)
	_build_their_side(body)
	_build_actions(body)

	_status = Label.new()
	_status.name = "StatusLabel"
	_status.theme_type_variation = "CaptionLabel"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = text_col
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text = STATUS_HINT
	main.add_child(_status)

	# The receipt is the point of the round: it stays OUTSIDE the scroll so a
	# settled trade's line can never be scrolled away.
	_receipt = Label.new()
	_receipt.name = "ReceiptLabel"
	_receipt.theme_type_variation = "CaptionLabel"
	_receipt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_receipt.custom_minimum_size.x = text_col
	_receipt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_receipt.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	main.add_child(_receipt)


func _build_counterparty_row(parent: VBoxContainer) -> void:
	var heading := Label.new()
	heading.name = "CounterpartyHeading"
	heading.text = "Counterparty"
	heading.theme_type_variation = "CaptionLabel"
	parent.add_child(heading)

	var row := HBoxContainer.new()
	row.name = "CounterpartyRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	parent.add_child(row)

	_counterparty_input = LineEdit.new()
	_counterparty_input.name = "CounterpartyInput"
	_counterparty_input.placeholder_text = "player id"
	_counterparty_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_counterparty_input, "Counterparty",
			"The player who receives your parcel and offers theirs.")
	_counterparty_input.text_changed.connect(func(_text: String) -> void: _update_verbs())
	row.add_child(_counterparty_input)

	_open_btn = Button.new()
	_open_btn.name = "OpenTradeButton"
	_open_btn.text = "Open trade"
	_open_btn.theme_type_variation = "PrimaryButton"
	UIStyles.apply_accessibility(_open_btn, "Open trade",
			"Open a parcel trade with the named counterparty.")
	_open_btn.pressed.connect(_on_open_pressed)
	row.add_child(_open_btn)


func _build_my_side(parent: VBoxContainer) -> void:
	var heading := Label.new()
	heading.name = "MySideHeading"
	heading.text = "Your side"
	heading.theme_type_variation = "CaptionLabel"
	parent.add_child(heading)

	var bag_row := HBoxContainer.new()
	bag_row.name = "BagRow"
	bag_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	parent.add_child(bag_row)

	_bag_list = ItemList.new()
	_bag_list.name = "BagList"
	_bag_list.custom_minimum_size.y = LIST_MIN_H
	_bag_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bag_list.select_mode = ItemList.SELECT_SINGLE
	_bag_list.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	UIStyles.apply_accessibility(_bag_list, "Your bag",
			"Pick an item to add to the parcel you are offering.")
	bag_row.add_child(_bag_list)

	_add_btn = Button.new()
	_add_btn.name = "AddToParcelButton"
	_add_btn.text = "Add"
	UIStyles.apply_accessibility(_add_btn, "Add to parcel",
			"Move the selected bag item into the parcel you are offering.")
	_add_btn.pressed.connect(_on_add_pressed)
	bag_row.add_child(_add_btn)

	_parcel_list = ItemList.new()
	_parcel_list.name = "ParcelList"
	_parcel_list.custom_minimum_size.y = LIST_MIN_H
	_parcel_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_parcel_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_parcel_list.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	UIStyles.apply_accessibility(_parcel_list, "Your parcel",
			"What you have put into this trade: ready to deposit, or held by the trade.")
	parent.add_child(_parcel_list)

	var gold_row := HBoxContainer.new()
	gold_row.name = "GoldRow"
	gold_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	parent.add_child(gold_row)

	var gold_label := Label.new()
	gold_label.name = "GoldLabel"
	gold_label.text = "Gold"
	gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gold_row.add_child(gold_label)

	_gold = QuantityStepper.new()
	_gold.name = "GoldInput"
	_gold.min_value = 0
	_gold.max_value = 1000000
	_gold.step = 10
	_gold.configure_spoken("Gold to offer",
			"Gold your counterparty receives when the trade settles.",
			"Less gold", "Offer 10 fewer gold",
			"More gold", "Offer 10 more gold")
	_gold.value = 0
	_gold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gold.value_changed.connect(func(_value: int) -> void: _update_verbs())
	gold_row.add_child(_gold)


func _build_their_side(parent: VBoxContainer) -> void:
	var heading := Label.new()
	heading.name = "TheirSideHeading"
	heading.text = "Their side"
	heading.theme_type_variation = "CaptionLabel"
	parent.add_child(heading)

	_their_list = ItemList.new()
	_their_list.name = "TheirList"
	_their_list.custom_minimum_size.y = LIST_MIN_H
	_their_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_their_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_their_list.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	UIStyles.apply_accessibility(_their_list, "Their parcel",
			"What the counterparty has deposited into this trade.")
	parent.add_child(_their_list)

	_their_gold = Label.new()
	_their_gold.name = "TheirGoldLabel"
	_their_gold.theme_type_variation = "CaptionLabel"
	_their_gold.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_their_gold.text = "Nothing deposited yet."
	parent.add_child(_their_gold)


func _build_actions(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.name = "ActionRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	parent.add_child(row)

	_deposit_btn = Button.new()
	_deposit_btn.name = "DepositButton"
	_deposit_btn.text = "Deposit"
	_deposit_btn.theme_type_variation = "PrimaryButton"
	UIStyles.apply_accessibility(_deposit_btn, "Deposit",
			"Put your parcel and gold into the trade. They leave your bag now.")
	_deposit_btn.pressed.connect(_on_deposit_pressed)
	row.add_child(_deposit_btn)

	_confirm_btn = Button.new()
	_confirm_btn.name = "ConfirmButton"
	_confirm_btn.text = "Confirm"
	_confirm_btn.theme_type_variation = "PrimaryButton"
	UIStyles.apply_accessibility(_confirm_btn, "Confirm trade",
			"Confirm once. When both sides confirm, both parcels move in one step.")
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	row.add_child(_confirm_btn)

	_cancel_btn = Button.new()
	_cancel_btn.name = "CancelButton"
	_cancel_btn.text = "Cancel"
	_cancel_btn.theme_type_variation = "DangerButton"
	UIStyles.apply_accessibility(_cancel_btn, "Cancel trade",
			"Close the trade. Both deposits go home with a receipt.")
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	row.add_child(_cancel_btn)


## --- the open path ----------------------------------------------------------

func _on_open() -> void:
	_my_id = _my_id_of()
	_trade_id = 0
	_staged.clear()
	if _gold != null:
		_gold.value = 0
	_receipt.text = ""
	_bind_service_signals()
	var svc := _trade_service()
	if svc == null:
		_enter_no_trade("ParcelTradeService is not running on this shard.")
		return
	if _player_body() == null or _my_id == "":
		_enter_no_trade("No body is standing in the world to trade from.")
		return
	# Resume the newest open trade this player is already a party to, so a
	# panel reopened after a deposit lands on the same trade rather than a
	# second one (the service allows five, and a stale id is a silent refusal).
	var open_rows: Array = svc.open_trades_for(_my_id)
	if not open_rows.is_empty():
		var newest: Dictionary = open_rows[open_rows.size() - 1]
		_trade_id = int(newest.get("id", 0))
		_counterparty_input.text = _other_side(newest)
	_refresh_all()


func _enter_no_trade(reason: String) -> void:
	_trade_id = 0
	_bag_list.clear()
	_parcel_list.clear()
	_their_list.clear()
	_their_gold.text = "Nothing deposited yet."
	_say(reason, true)
	_update_verbs()


func _bind_service_signals() -> void:
	var svc := _trade_service()
	if svc == null:
		return
	for sig in ["trade_opened", "trade_deposited", "trade_confirmed",
			"trade_completed", "trade_cancelled", "trade_expired"]:
		if not svc.has_signal(sig):
			continue
		var cb := Callable(self, "_on_trade_event")
		if not svc.is_connected(sig, cb):
			svc.connect(sig, cb)


## Any service event about any trade refreshes an OPEN sheet: the
## counterparty's deposit is the leg a player cannot see any other way.
func _on_trade_event(_a = null, _b = null, _c = null, _d = null) -> void:
	if is_open():
		_refresh_all()


## --- refresh ----------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_bag()
	_refresh_trade()
	_update_verbs()


func _refresh_bag() -> void:
	_bag_list.clear()
	var inv := _inventory_service()
	if inv == null or not inv.has_method("get_inventory") or _my_id == "":
		return
	var bag = inv.get_inventory(_my_id)
	if bag == null:
		return
	for slot in range(int(bag.inventory_capacity())):
		var item = bag.get_item(slot)
		if item == null:
			continue
		var qty: int = maxi(1, int(item.current_stack))
		_bag_list.add_item("%s x%d" % [str(item.display_name), qty])
		_bag_list.set_item_metadata(_bag_list.item_count - 1,
				{"item_id": str(item.id), "quantity": qty})


## Your side shows BOTH halves honestly: what the trade already HOLDS (it left
## your bag) and what is still a DRAFT in this sheet.
func _refresh_trade() -> void:
	_parcel_list.clear()
	_their_list.clear()
	_their_gold.text = "Nothing deposited yet."
	var svc := _trade_service()
	if svc == null or _trade_id == 0:
		return
	var row: Dictionary = svc.get_trade(_trade_id)
	if row.is_empty():
		_trade_id = 0
		return
	var other := _other_side(row)
	var sides: Dictionary = row.get("sides", {})
	var mine: Dictionary = sides.get(_my_id, {})
	var theirs: Dictionary = sides.get(other, {})
	for entry in (mine.get("items", []) as Array):
		_parcel_list.add_item("%s x%d (held)" % [
				_item_name(str(entry.get("item_id", ""))), int(entry.get("quantity", 1))])
	var held_gold := int(mine.get("gold", 0))
	if held_gold > 0:
		_parcel_list.add_item("%d gold (held)" % held_gold)
	for entry in _staged:
		_parcel_list.add_item("%s x%d (ready)" % [
				_item_name(str(entry.get("item_id", ""))), int(entry.get("quantity", 1))])
	if _staged.is_empty() and int(_gold.value) > 0:
		_parcel_list.add_item("%d gold (ready)" % int(_gold.value))
	for entry in (theirs.get("items", []) as Array):
		_their_list.add_item("%s x%d" % [
				_item_name(str(entry.get("item_id", ""))), int(entry.get("quantity", 1))])
	var their_gold := int(theirs.get("gold", 0))
	if their_gold > 0:
		_their_list.add_item("%d gold" % their_gold)
	if str(row.get("state", "")) == "completed":
		_receipt.text = _receipt_line(row)
	if bool(theirs.get("confirmed", false)):
		_their_gold.text = "%s has confirmed and is waiting on you." % other
	elif _their_list.item_count > 0:
		_their_gold.text = "%s deposited; their confirmation settles it." % other
	elif bool(mine.get("confirmed", false)):
		_their_gold.text = "You confirmed; waiting on %s to deposit and confirm." % other


func _update_verbs() -> void:
	var has_body := _player_body() != null and _my_id != ""
	var svc := _trade_service()
	var row: Dictionary = {}
	if svc != null and _trade_id != 0:
		row = svc.get_trade(_trade_id)
	var open := not row.is_empty() and str(row.get("state", "")) == "open"
	var mine: Dictionary = (row.get("sides", {}) as Dictionary).get(_my_id, {}) if open else {}
	var confirmed := bool(mine.get("confirmed", false))
	var has_something := (not _staged.is_empty() or int(_gold.value) > 0)

	var no_body := "No body is standing in the world to trade from."
	_set_verb(_open_btn, has_body, no_body)
	_set_verb(_add_btn, has_body, no_body)
	_set_verb(_deposit_btn, has_body and open and has_something and not confirmed,
			"Open a trade and put something in your side first." if not open
			else ("You confirmed this trade; its deposits are locked." if confirmed
			else "Pick an item or gold to deposit."))
	_set_verb(_confirm_btn, has_body and open and not confirmed and _has_deposit(mine),
			"Open a trade first." if not open
			else ("You already confirmed; waiting on the other side." if confirmed
			else "Deposit something before you confirm."))
	_set_verb(_cancel_btn, has_body and open, "Open a trade first.")


func _has_deposit(side: Dictionary) -> bool:
	return not (side.get("items", []) as Array).is_empty() or int(side.get("gold", 0)) > 0


func _set_verb(btn: Button, enabled: bool, reason: String) -> void:
	if btn == null:
		return
	btn.disabled = not enabled
	btn.tooltip_text = "" if enabled else reason


## --- the verbs (every answer is the service's) -------------------------------

func _on_open_pressed() -> void:
	var svc := _trade_service()
	var body := _player_body()
	if svc == null or body == null:
		_say("No body is standing in the world to trade from.", true)
		return
	var other := _counterparty_input.text.strip_edges()
	if other == "":
		_say("Name a counterparty first.", true)
		return
	var res: Dictionary = svc.open_trade(body, other)
	if bool(res.get("ok", false)):
		_trade_id = int(res.get("trade_id", 0))
		_say(str(res.get("sentence", "")), false)
	else:
		_say(svc.refusal_words(str(res.get("reason", ""))), true)
	_refresh_all()


func _on_add_pressed() -> void:
	var picked := _bag_list.get_selected_items()
	if picked.is_empty():
		_say("Pick an item in your bag first.", true)
		return
	_stage(_bag_list.get_item_metadata(picked[0]))
	_refresh_all()


## The bag row's quantity IS the ceiling: adding the same stack twice can
## never stage more than the bag holds, so the service is never handed a
## parcel it must refuse for a reason the sheet could have known.
func _stage(meta: Dictionary) -> void:
	var item_id := str(meta.get("item_id", ""))
	var stack := maxi(1, int(meta.get("quantity", 1)))
	if item_id == "":
		return
	for entry in _staged:
		if str(entry.get("item_id", "")) == item_id:
			entry["quantity"] = mini(int(entry.get("quantity", 1)) + stack, stack)
			return
	_staged.append({"item_id": item_id, "quantity": stack})


func _on_deposit_pressed() -> void:
	var svc := _trade_service()
	var body := _player_body()
	if svc == null or body == null or _trade_id == 0:
		_say("Open a trade first.", true)
		return
	var res: Dictionary = svc.deposit(body, _trade_id, _staged.duplicate(true), int(_gold.value))
	_apply_result(svc, res, true)


func _on_confirm_pressed() -> void:
	var svc := _trade_service()
	var body := _player_body()
	if svc == null or body == null or _trade_id == 0:
		_say("Open a trade first.", true)
		return
	_apply_result(svc, svc.confirm(body, _trade_id), false)


func _on_cancel_pressed() -> void:
	var svc := _trade_service()
	var body := _player_body()
	if svc == null or body == null or _trade_id == 0:
		_say("Open a trade first.", true)
		return
	_apply_result(svc, svc.cancel(body, _trade_id), true)


## One place a service answer becomes a line. A successful deposit clears the
## draft (its goods are the trade's now); a refusal clears NOTHING, so the
## player keeps what they had assembled.
func _apply_result(svc: Node, res: Dictionary, clear_draft: bool) -> void:
	if bool(res.get("ok", false)):
		_say(str(res.get("sentence", "Done.")), false)
		if clear_draft:
			_staged.clear()
			if _gold != null:
				_gold.value = 0
		if str(res.get("trade", {}).get("state", "")) == "cancelled" \
				or str(res.get("trade", {}).get("state", "")) == "completed":
			_trade_id = 0
	else:
		_say(svc.refusal_words(str(res.get("reason", ""))), true)
	_refresh_all()


## The receipt line, read off the ROW: the ids MailService wrote, so a player
## can quote them at a vendor or a moderator. The row is the source on
## purpose -- a settle that lands while this sheet is open (the
## counterparty's confirmation) arrives through the refresh, never through a
## button answer this pane could miss.
func _receipt_line(row: Dictionary) -> String:
	var ids: Dictionary = row.get("receipt_ids", {})
	var sentence := "Trade #%d completed; both parcels moved in one step." % int(row.get("id", 0))
	if ids.is_empty():
		return sentence
	var parts: Array = []
	for pid in ids:
		parts.append("#%s (%s)" % [str(ids[pid]), str(pid)])
	return "Receipt: %s Mail receipts %s." % [sentence, ", ".join(parts)]


func _say(message: String, is_refusal: bool) -> void:
	if _status == null:
		return
	_status.text = message
	_status.add_theme_color_override("font_color",
			UIStyles.COLORS.error if is_refusal else UIStyles.COLORS.text_secondary)
	announce_for_screen_reader(message)


## --- helpers ----------------------------------------------------------------

func _other_side(row: Dictionary) -> String:
	if row.is_empty():
		return ""
	var by := str(row.get("opened_by", ""))
	return str(row.get("opened_for", "")) if by == _my_id else by


func _item_name(item_id: String) -> String:
	if item_id == "":
		return "item"
	var ds := _data_service()
	if ds != null and ds.has_method("get_item"):
		var item = ds.get_item(item_id)
		if item != null and "display_name" in item:
			return str(item.display_name)
	return item_id
