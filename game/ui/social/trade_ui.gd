## TradeUI - the two-party trade panel (offer, confirm, cancel).
extends "res://ui/components/ui_panel.gd"
class_name TradeUI

func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _tradeservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TradeService")) if tree and tree.root else null

## The player this panel acts for. `open(id)` names it; `_on_open` falls back to
## PlayerManager only when the caller did not. Everything the panel DOES is
## attributed to this id: the trade's `player1` is data, not a claim about who
## is looking, and the non-initiating side is a first-class trader.
func _my_id_of() -> String:
	if _player_id != "":
		return _player_id
	if _pm():
		var local = _pm().get_local_player()
		if local != null and is_instance_valid(local) and "entity_id" in local:
			return str(local.entity_id)
	return ""


## The other party (for status lines).
func _partner_id() -> String:
	return _target_id if _my_id == _initiator_id else _initiator_id


## An Item is a typed resource, not a dictionary: `item.get(key, default)` is a
## runtime error in 4.7.2 (Resource.get takes ONE argument), and the picker
## asked it that way -- so every row's label threw and the add never ran.
func _item_field(item, key: String) -> String:
	if item != null and key in item:
		var value = item.get(key)
		if value != null:
			return str(value)
	return ""


## An item id's display name, off the one item catalog.
func _item_name(item_id: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var data: Node = tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null
	if data and data.has_method("get_item"):
		var item = data.get_item(item_id)
		if item and "display_name" in item and str(item.display_name) != "":
			return str(item.display_name)
	return item_id


## TradeUI - Item trading panel
## Migrated onto UIPanel base class.

enum TradeState { IDLE, PROPOSING, COUNTER_OFFER, ACCEPTED, CONFIRMING, COMPLETED, CANCELED }

var _initiator_id: String = ""
var _target_id: String = ""
var _trade_id: String = ""
var _my_id: String = ""
var _initiator_items: ItemList
var _target_items: ItemList
## Titled empty cards that stand in for an offer list with no rows.
var _your_empty: CenterContainer
var _their_empty: CenterContainer
var _initiator_gold: int = 0
var _target_gold: int = 0
var _trade_state: int = TradeState.IDLE
var _status_value: Label
var _gold_label: Label
var _their_gold_label: Label
var _confirm_btn: Button
var _cancel_btn: Button
## The offer stops (+ Item, + Gold) and the hint caption under the status
## line. All of them are gated by `_apply_trade_gate()`.
var _add_item_btn: Button
var _add_gold_btn: Button
## The offer strip and the matching right-column spacer. Both reserve the tap
## floor, so a boot on a small glass left a 112 px strip on a 1280x720 board
## until they are refreshed with the buttons.
var _offer_btn_row: HBoxContainer
var _right_spacer: Control
var _hint_label: Label
var _lock_btn: Button
var _my_confirmed: bool = false
var _their_confirmed: bool = false

signal trade_completed(initiator_id: String, target_id: String)
signal trade_canceled()
signal closed()  # Alias of panel_closed for back-compat.

## The trade sheet's authored box. Seated in the canvas like the market pane so
## a CanvasLayer parent (MenuManager) cannot leave it at the 0x0 corner.
const PANEL_W: float = 600.0
const PANEL_H: float = 400.0

## The gate: what the sheet says and does when no trade is in progress.
## An opened sheet with no partner is the common case (the main menu's Trade
## row, the F6 key), and before this every control on it answered a click
## with nothing or with a red error toast.
const NO_TRADE_STATUS: String = "No trade in progress"
const NO_TRADE_HINT: String = "Ask another player to trade with you."
const PROPOSING_HINT: String = "Send the trade request to open the trade."
const PROPOSING_NO_TARGET_HINT: String = "No trade target."
const WAIT_ACCEPT_HINT: String = "Waiting for the other player to accept the trade request."
const GATE_REASON: String = "Available while a trade is in progress."

func _ready() -> void:
	super._ready()
	set_title("Trade")
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	_seat_in_canvas()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()

func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))


func _bind_service_signals() -> void:
	if not _tradeservice():
		return
	var sigs := {
		"trade_started": _on_trade_started,
		"trade_completed": _on_trade_completed,
		"trade_cancelled": _on_trade_cancelled,
		"trade_expired": _on_trade_expired,
		"item_added_to_trade": _on_item_added_to_trade,
		"item_removed_from_trade": _on_item_removed_from_trade,
		"gold_added_to_trade": _on_gold_added_to_trade,
		"gold_removed_from_trade": _on_gold_removed_from_trade,
		"trade_confirmed": _on_trade_confirmed,
		"trade_unconfirmed": _on_trade_unconfirmed,
		"confirmation_countdown_tick": _on_countdown_tick,
	}
	for sig_name in sigs:
		if _tradeservice().has_signal(sig_name):
			var handler = sigs[sig_name]
			if not _tradeservice().get(sig_name).is_connected(handler):
				_tradeservice().get(sig_name).connect(handler)



func _on_trade_started(trade_id: String, player1: String, player2: String) -> void:
	# Sync trade state when trade actually begins (both players accepted).
	_trade_id = trade_id
	_initiator_id = player1
	_target_id = player2
	_trade_state = TradeState.ACCEPTED
	_my_confirmed = false
	_their_confirmed = false
	_update_confirm_button()
	_update_status("Trade started with %s" % _partner_id())

func _on_item_added_to_trade(trade_id: String, player_id: String, item_id: String, quantity: int) -> void:
	if _trade_id == trade_id and is_open():
		_refresh_items()

func _on_item_removed_from_trade(trade_id: String, player_id: String, item_id: String, quantity: int) -> void:
	if _trade_id == trade_id and is_open():
		_refresh_items()

func _on_gold_added_to_trade(trade_id: String, player_id: String, amount: int) -> void:
	if _trade_id == trade_id and is_open():
		_refresh_gold()
		_unconfirm_if_needed(player_id)

func _on_gold_removed_from_trade(trade_id: String, player_id: String, amount: int) -> void:
	if _trade_id == trade_id and is_open():
		_refresh_gold()
		_unconfirm_if_needed(player_id)

func _refresh_gold() -> void:
	if not _tradeservice() or _trade_id.is_empty():
		return
	var trade: Dictionary = _tradeservice().get_trade(_trade_id)
	if trade.is_empty():
		return
	var my_id := _my_id
	var is_p1: bool = trade.get("player1") == my_id
	var my_gold: int = trade.get("player1_gold", 0) if is_p1 else trade.get("player2_gold", 0)
	var their_gold: int = trade.get("player2_gold", 0) if is_p1 else trade.get("player1_gold", 0)
	_initiator_gold = my_gold
	_target_gold = their_gold
	_update_gold_labels()

func _on_trade_confirmed(trade_id: String, player_id: String) -> void:
	if _trade_id == trade_id and is_open():
		var my_id := _my_id
		if player_id == my_id:
			_my_confirmed = true
			_update_confirm_button()
		else:
			_their_confirmed = true
		_update_status("Your partner confirmed. Waiting..." if player_id != my_id else "You confirmed. Waiting...")
		_update_confirm_visual()

func _on_trade_unconfirmed(trade_id: String, player_id: String) -> void:
	if _trade_id == trade_id and is_open():
		var my_id := _my_id
		if player_id == my_id:
			_my_confirmed = false
			_update_confirm_button()
		else:
			_their_confirmed = false
		_update_status("Your partner unconfirmed." if player_id != my_id else "Waiting for both to confirm...")
		_update_confirm_visual()

func _on_countdown_tick(trade_id: String, seconds_remaining: float) -> void:
	if _trade_id == trade_id and is_open():
		_update_status("Confirm in %.0fs..." % seconds_remaining)

func _update_confirm_button() -> void:
	if not _confirm_btn:
		return
	# The forward stop says what it will DO in the state the sheet is in:
	# a sheet opened to propose a trade sends the request, a live trade
	# confirms, and a sheet with no trade at all reads "Accept Trade" and is
	# disabled by the gate.
	var label: String = "Confirm Trade"
	if _my_confirmed:
		label = "Confirmed"
	elif not _has_live_trade():
		if _trade_state == TradeState.PROPOSING and _target_id != "":
			label = "Send Trade Request"
		elif _trade_state == TradeState.COUNTER_OFFER:
			label = "Request Sent"
		else:
			label = "Accept Trade"
	_confirm_btn.text = label
	# The spoken name follows the visible label; a fixed name would announce
	# "Accept Trade" while the button reads "Confirmed".
	var spoken_desc: String = _gate_reason()
	if spoken_desc == "":
		spoken_desc = PROPOSING_HINT if not _has_live_trade() else "Confirm the offers to finish the trade."
	UIStyles.apply_accessibility(_confirm_btn, label, spoken_desc, _confirm_btn.focus_mode)
	# The confirmed state is a button VARIATION, never an in-place edit of the
	# theme box: `get_theme_stylebox("normal")` returns the shared theme box, so
	# mutating it would restyle every default Button in the game.
	# The forward verb keeps PrimaryButton in both states: a disabled primary
	# already paints the neutral box, so "Confirmed" reads as spent, not gone.
	_confirm_btn.theme_type_variation = "PrimaryButton"
	_apply_trade_gate()


## True when a live trade holds offers. `_trade_id` is set by _on_open (resume)
## or by trade_started; a sheet opened with no partner has none.
func _has_live_trade() -> bool:
	return _trade_id != ""


## True when the forward stop may act: a proposing sheet sends its request, a
## live trade confirms while this side has not confirmed yet.
func _can_accept() -> bool:
	if _my_confirmed:
		return false
	if not _has_live_trade():
		return _trade_state == TradeState.PROPOSING and _target_id != ""
	return _trade_state == TradeState.ACCEPTED or _trade_state == TradeState.CONFIRMING


## The sentence that tells the player why the offer or forward stops are off.
func _gate_reason() -> String:
	if _my_confirmed:
		return "You confirmed. Waiting for the other player."
	if not _has_live_trade():
		if _trade_state == TradeState.PROPOSING:
			return "" if _target_id != "" else PROPOSING_NO_TARGET_HINT
		if _trade_state == TradeState.COUNTER_OFFER:
			return WAIT_ACCEPT_HINT
		return "No trade in progress."
	return ""


## The caption under the status line: one plain reason in the states where a
## stop is off, nothing while a live trade is open (the status line speaks).
func _hint_for_state() -> String:
	if _has_live_trade():
		return ""
	if _trade_state == TradeState.PROPOSING:
		return PROPOSING_HINT if _target_id != "" else PROPOSING_NO_TARGET_HINT
	if _trade_state == TradeState.COUNTER_OFFER:
		return WAIT_ACCEPT_HINT
	return NO_TRADE_HINT


## ONE gate pass over every stop that needs a live trade. A disabled stop
## carries its reason as a tooltip, the caption repeats it in plain text, and
## Cancel stays live (with no trade it just closes the sheet).
func _apply_trade_gate() -> void:
	var live: bool = _has_live_trade()
	if _add_item_btn != null:
		_add_item_btn.disabled = not live
		_add_item_btn.tooltip_text = "" if live else GATE_REASON
	if _add_gold_btn != null:
		_add_gold_btn.disabled = not live
		_add_gold_btn.tooltip_text = "" if live else GATE_REASON
	if _confirm_btn != null:
		_confirm_btn.disabled = not _can_accept()
		_confirm_btn.tooltip_text = _gate_reason()
	if _hint_label != null:
		var hint: String = _hint_for_state()
		_hint_label.text = hint
		_hint_label.visible = hint != ""

func _unconfirm_if_needed(player_id: String) -> void:
	# If the OTHER party changes their offer, unconfirm them
	var trade: Dictionary = _tradeservice().get_trade(_trade_id) if _tradeservice() else {}
	if trade.is_empty():
		return
	var my_id := _my_id
	var is_p1: bool = trade.get("player1") == my_id
	if player_id != my_id:
		if is_p1:
			trade["player2_confirmed"] = false
		else:
			trade["player1_confirmed"] = false
		_their_confirmed = false
	_update_confirm_visual()

func _update_confirm_visual() -> void:
	# Update UI to show confirm status
	var trade: Dictionary = _tradeservice().get_trade(_trade_id) if _tradeservice() else {}
	if trade.is_empty():
		return
	var my_id := _my_id
	var is_p1: bool = trade.get("player1") == my_id
	var p1_conf: bool = trade.get("player1_confirmed", false)
	var p2_conf: bool = trade.get("player2_confirmed", false)
	var my_conf: bool = p1_conf if is_p1 else p2_conf
	var their_conf: bool = p2_conf if is_p1 else p1_conf

	if my_conf and their_conf:
		# Completion is the SERVICE's: its confirmation countdown owns it and
		# emits trade_completed. Announcing it here closed the panel and toasted
		# "Trade completed!" before that countdown had run.
		_update_status("Both confirmed. Finalizing...")

func _on_trade_completed(_trade_id: String, _trades: Dictionary) -> void:
	trade_completed.emit(_initiator_id, _target_id)
	close()


func _on_trade_cancelled(_trade_id: String, _cancelled_by: String) -> void:
	trade_canceled.emit()
	close()


func _on_trade_expired(_trade_id: String) -> void:
	trade_canceled.emit()
	close()

func _setup_panel() -> void:
	set_title("Trade")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## The sheet is one shade darker than the base; re-style the base box
## rather than building a second one.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

## The tap floor for every action (the forward stop, Cancel and the two offer
## stops): the theme box alone draws below the 44 px finger floor.
func _action_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _setup_content() -> void:
	var main := HBoxContainer.new()
	main.name = "TradeBody"
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", UIStyles.space("md"))
	add_content_to_panel(get_panel()).add_child(main)

	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.name = "YourOffer"
	main.add_child(left_vbox)

	var your_label := Label.new()
	your_label.text = "Your Offer"
	your_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	left_vbox.add_child(your_label)

	_your_empty = _make_offer_empty("No items yet", "Add an item or gold to offer.")
	_your_empty.visible = false
	left_vbox.add_child(_your_empty)

	_initiator_items = ItemList.new()
	_initiator_items.name = "YourOfferList"
	_initiator_items.custom_minimum_size.y = 180
	_initiator_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_initiator_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_initiator_items, "Your offer items",
		"Items you have put into this trade.", _initiator_items.focus_mode)
	left_vbox.add_child(_initiator_items)

	_gold_label = Label.new()
	_gold_label.text = "Gold: 0"
	_gold_label.name = "GoldLabel"
	left_vbox.add_child(_gold_label)

	var left_btns := HBoxContainer.new()
	# Same height as the button row, so the right column can reserve the
	# same strip: both offer lists then end on one line and the two Gold
	# labels stay level (before, the right list and its Gold line ran 50 px
	# lower than the left column's).
	var action_h: float = _action_floor()
	left_btns.custom_minimum_size.y = action_h
	left_btns.name = "OfferButtons"
	left_btns.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	left_vbox.add_child(left_btns)
	_offer_btn_row = left_btns

	var add_item_btn := Button.new()
	add_item_btn.text = "+ Item"
	add_item_btn.theme_type_variation = "GhostButton"
	add_item_btn.custom_minimum_size.y = action_h
	add_item_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_item_btn.pressed.connect(_on_add_item)
	UIStyles.apply_accessibility(add_item_btn, "Add item",
		"Add an item from your bag to your offer.")
	left_btns.add_child(add_item_btn)
	_add_item_btn = add_item_btn

	var add_gold_btn := Button.new()
	add_gold_btn.text = "+ Gold"
	add_gold_btn.theme_type_variation = "GhostButton"
	add_gold_btn.custom_minimum_size.y = action_h
	add_gold_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_gold_btn.pressed.connect(_on_add_gold)
	UIStyles.apply_accessibility(add_gold_btn, "Add gold",
		"Offer gold to the trade.")
	left_btns.add_child(add_gold_btn)
	_add_gold_btn = add_gold_btn

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_stretch_ratio = 0.9
	center.name = "Center"
	main.add_child(center)

	var status_label := Label.new()
	status_label.text = "Trade Status"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	center.add_child(status_label)

	_status_value = Label.new()
	_status_value.text = NO_TRADE_STATUS
	_status_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Word wrap inside the centre column: a single line like "Trade in
	# progress with offline_419509" is wider than the column and used to draw
	# across the Your Offer list and into Their Offer.
	_status_value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_value.name = "StatusValue"
	UIStyles.set_live_region(_status_value, UIStyles.LIVE_POLITE)
	center.add_child(_status_value)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.theme_type_variation = "CaptionLabel"
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	center.add_child(_hint_label)

	var center_spacer := Control.new()
	center_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(center_spacer)

	var accept_btn := Button.new()
	accept_btn.text = "Accept Trade"
	accept_btn.theme_type_variation = "PrimaryButton"
	accept_btn.custom_minimum_size.y = action_h
	accept_btn.pressed.connect(_on_accept)
	UIStyles.apply_accessibility(accept_btn, "Accept Trade", "No trade in progress.")
	center.add_child(accept_btn)
	_confirm_btn = accept_btn

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.theme_type_variation = "GhostButton"
	cancel_btn.custom_minimum_size.y = action_h
	cancel_btn.pressed.connect(_on_cancel)
	UIStyles.apply_accessibility(cancel_btn, "Cancel",
		"Close the trade sheet or cancel the trade.")
	center.add_child(cancel_btn)
	_cancel_btn = cancel_btn

	var right_vbox := VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.name = "TheirOffer"
	main.add_child(right_vbox)

	var their_label := Label.new()
	their_label.text = "Their Offer"
	their_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	right_vbox.add_child(their_label)

	_their_empty = _make_offer_empty("No items yet", "Their items and gold will appear here.")
	_their_empty.visible = false
	right_vbox.add_child(_their_empty)

	_target_items = ItemList.new()
	_target_items.name = "TheirOfferList"
	_target_items.custom_minimum_size.y = 180
	_target_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_target_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(_target_items, "Their offer items",
		"Items the other player has put into this trade.", _target_items.focus_mode)
	right_vbox.add_child(_target_items)

	_their_gold_label = Label.new()
	_their_gold_label.text = "Gold: 0"
	_their_gold_label.name = "TheirGoldLabel"
	right_vbox.add_child(_their_gold_label)

	var right_spacer := Control.new()
	right_spacer.name = "RightSpacer"
	right_spacer.custom_minimum_size.y = action_h
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_vbox.add_child(right_spacer)
	_right_spacer = right_spacer
	# The sheet is born with no trade: gate its stops before the first open.
	_apply_trade_gate()
	_refresh_floor_sizes()

## A compact centered card for an offer column with no rows, the same shape
## Market, Container and Party use. It takes the list's place while empty.
func _make_offer_empty(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.custom_minimum_size.y = 180.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 156.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return center

## One offer column shows its rows or its empty card, never both. The list keeps
## its "(No items)" row (a screen reader and the trade gate read it); it is just
## hidden while the card stands in.
func _show_offer_empty(list: ItemList, empty: CenterContainer, is_empty: bool) -> void:
	if list != null:
		list.visible = not is_empty
	if empty != null:
		empty.visible = is_empty


func _refresh_floor_sizes() -> void:
	var floor_h: float = _action_floor()
	for btn in [_add_item_btn, _add_gold_btn, _confirm_btn, _cancel_btn]:
		if btn != null and is_instance_valid(btn):
			(btn as Button).custom_minimum_size.y = floor_h
	if _offer_btn_row != null and is_instance_valid(_offer_btn_row):
		_offer_btn_row.custom_minimum_size.y = floor_h
	if _right_spacer != null and is_instance_valid(_right_spacer):
		_right_spacer.custom_minimum_size.y = floor_h


func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()


func _on_open() -> void:
	# Re-seat at open time: the canvas may have changed since ready.
	_seat_in_canvas()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_refresh_floor_sizes()
	# Resuming an active trade. The id the panel was OPENED for wins over
	# PlayerManager's idea of "local" (a server-side or pre-ready client has
	# none), and the record's key is "id" -- reading "trade_id" left _trade_id
	# empty, so every action on a resumed trade silently did nothing.
	_my_id = _my_id_of()
	if _tradeservice() == null or _my_id == "":
		_enter_no_trade()
		return
	var active: Dictionary = _tradeservice().get_player_trade(_my_id)
	if active.is_empty():
		# open_trade() opened this sheet to SEND a request (no trade exists
		# yet): keep its state so the forward stop reads "Send Trade
		# Request". Any other open with no active trade has nothing to offer.
		if _trade_state == TradeState.PROPOSING and _target_id != "":
			_trade_id = ""
			_my_confirmed = false
			_their_confirmed = false
			_reset_offers()
			_update_status("Trade request ready for %s" % _target_id)
			_update_confirm_button()
			return
		_enter_no_trade()
		return
	_trade_id = str(active.get("id", ""))
	_initiator_id = str(active.get("player1", ""))
	_target_id = str(active.get("player2", ""))
	_trade_state = TradeState.ACCEPTED
	_my_confirmed = false
	_their_confirmed = false
	_update_confirm_button()
	_update_status("Trade in progress with %s" % _partner_id())
	_refresh_items()
	_refresh_gold()

## The sheet opened with nothing to trade: no partner, no live trade. The
## status says so, the gold counters read zero, and the gate locks the offer
## and forward stops so none of them answers a click with a red error toast.
func _enter_no_trade() -> void:
	_trade_id = ""
	_trade_state = TradeState.IDLE
	_my_confirmed = false
	_their_confirmed = false
	_reset_offers()
	_update_status(NO_TRADE_STATUS)
	_update_confirm_button()

## Both offer columns back to the empty card and both gold rows to zero. A
## reopened sheet must not keep the previous trade's gold on its labels.
func _reset_offers() -> void:
	_initiator_gold = 0
	_target_gold = 0
	_update_gold_labels()
	# Placeholders rather than two blank dark boxes (the old frame showed
	# empty list plates with no rows at all).
	_refresh_items()

func open_trade(initiator_id: String, target_id: String) -> void:
	_initiator_id = initiator_id
	_target_id = target_id
	_trade_state = TradeState.PROPOSING
	_trade_id = ""
	if target_id == "":
		_update_status("No trade target")
	else:
		_update_status("Trade request ready for %s" % target_id)
	# Use UIPanel's open with initiator_id; that sets _player_id and shows us.
	open(initiator_id)

func _on_close() -> void:
	_trade_state = TradeState.IDLE
	_initiator_id = ""
	_target_id = ""
	_trade_id = ""
	_my_confirmed = false
	_their_confirmed = false
	_initiator_gold = 0
	_target_gold = 0
	_update_gold_labels()

func _update_status(message: String) -> void:
	if _status_value == null:
		return
	_status_value.text = message
	# A live or pending trade speaks in the primary ink; an empty sheet is
	# muted so "No trade in progress" reads as an idle state, not an alarm.
	var active: bool = _has_live_trade() or _trade_state == TradeState.PROPOSING or _trade_state == TradeState.COUNTER_OFFER
	_status_value.add_theme_color_override("font_color",
		UIStyles.COLORS.text_primary if active else UIStyles.COLORS.text_secondary)

func _refresh_items() -> void:
	_initiator_items.clear()
	_target_items.clear()

	var trade: Dictionary = _tradeservice().get_trade(_trade_id) if _tradeservice() else {}
	if trade.is_empty():
		_initiator_items.add_item("(No items)")
		_target_items.add_item("(No items)")
		_show_offer_empty(_initiator_items, _your_empty, true)
		_show_offer_empty(_target_items, _their_empty, true)
		return

	# Which column is MINE is the party I am, not the party that opened the
	# trade: a player2 client used to see player1's items in its own column.
	var my_key := "player1_items" if trade.get("player1") == _my_id else "player2_items"
	var their_key := "player2_items" if my_key == "player1_items" else "player1_items"
	var mine: int = _fill_item_list(_initiator_items, trade.get(my_key, []))
	var theirs: int = _fill_item_list(_target_items, trade.get(their_key, []))
	_show_offer_empty(_initiator_items, _your_empty, mine == 0)
	_show_offer_empty(_target_items, _their_empty, theirs == 0)


## The service stores {item_id, quantity}; the row shows the catalog's name
## (reading `name` off that record showed "Unknown Item" for every trade).
## Returns how many real rows were added (0 when the "(No items)" row stands in).
func _fill_item_list(list: ItemList, items: Array) -> int:
	if items.is_empty():
		list.add_item("(No items)")
		return 0
	for entry: Dictionary in items:
		var item_name := _item_name(str(entry.get("item_id", "")))
		var qty := int(entry.get("quantity", 1))
		list.add_item(item_name if qty <= 1 else "%s x%d" % [item_name, qty])
	return items.size()

func _on_add_item() -> void:
	# Check if locked (confirmed)
	if _my_confirmed:
		show_notification("Trade is locked. Unconfirm first.", false)
		return
	# The gate disables this stop until a live trade holds offers; a direct
	# call says the same thing without a red error toast.
	if not _has_live_trade():
		_apply_trade_gate()
		return

	if _inv_svc():
		var inv = _inv_svc().get_inventory(_my_id)
		if inv:
			var available := _get_available_items(inv)
			if available.is_empty():
				show_notification("No items to trade", false)
				return
			_show_item_selection_dialog(available)
			return
	show_notification("Cannot add items right now", false)

func _get_available_items(inv) -> Array:
	# Get non-equipped, tradeable items from inventory
	var available: Array = []
	if "_inventory" in inv:
		var slots: Array = inv._inventory
		for i in range(slots.size()):
			var item = slots[i]
			if item != null and "id" in item:
				available.append({"slot": i, "item": item})
	return available

func _show_item_selection_dialog(items: Array) -> void:
	# One row per tradeable bag slot: the row adds it.
	InteractionModal.show_content(self, "Add Item to Trade", "",
		func(content: VBoxContainer, modal: Control) -> void:
			var scroll := preload("res://ui/components/drag_scroll.gd").new()
			scroll.custom_minimum_size = Vector2(340, 240)
			content.add_child(scroll)
			var list := VBoxContainer.new()
			scroll.add_child(list)
			for i in range(items.size()):
				var item = items[i].get("item")
				var label := _item_field(item, "display_name")
				if label == "":
					label = _item_field(item, "id")
				if label == "":
					label = "item"
				var qty := _item_field(item, "quantity")
				if qty == "":
					qty = "1"
				var rarity := _item_field(item, "rarity")
				var btn := Button.new()
				btn.text = "%s (x%s)%s" % [label, qty, "" if rarity == "" else " [%s]" % rarity]
				btn.custom_minimum_size.y = 44
				btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
				btn.pressed.connect(func() -> void:
					modal.close_modal()
					_add_picker_item(items[i])
				)
				list.add_child(btn),
		"", false)


func _add_picker_item(entry: Dictionary) -> void:
	var slot_idx: int = entry.get("slot", -1)
	var item = entry.get("item")
	if slot_idx < 0 or item == null or not _tradeservice():
		show_notification("No items available to trade", false)
		return
	var display_name := _item_field(item, "display_name")
	if display_name == "":
		display_name = "item"
	var success: bool = _tradeservice().add_item(_trade_id, _my_id, _item_field(item, "id"), 1)
	if success:
		show_notification("Added %s to trade" % display_name)
		_refresh_items()
	else:
		show_notification("Failed to add item", false)

func _on_add_gold() -> void:
	# Check if locked (confirmed)
	if _my_confirmed:
		show_notification("Trade is locked. Unconfirm first.", false)
		return
	# The gate disables this stop until a live trade holds offers.
	if not _has_live_trade():
		_apply_trade_gate()
		return

	InteractionModal.show_modal(self, "Add Gold", "Enter gold amount",
		"Add", true, _set_gold_from_text)


func _set_gold_from_text(gold_text: String) -> void:
	# No trade holds the gold: never paint "Gold: 25" on an empty sheet.
	if not _has_live_trade():
		_apply_trade_gate()
		return
	if gold_text.is_valid_int():
		_initiator_gold = gold_text.to_int()
		_update_gold_labels()
		# Also update _tradeservice()
		if _tradeservice():
			_tradeservice().add_gold(_trade_id, _my_id, _initiator_gold)
	else:
		show_notification("Invalid gold amount", false)

func _update_gold_labels() -> void:
	if _gold_label:
		_gold_label.text = "Gold: %d" % _initiator_gold
	if _their_gold_label:
		_their_gold_label.text = "Gold: %d" % _target_gold

func _on_accept() -> void:
	# The gate disables this stop in every state it cannot act in (no trade,
	# request already sent, this side already confirmed). A direct call is a
	# quiet no-op, never a silent success.
	if not _can_accept():
		_apply_trade_gate()
		return
	if _trade_state == TradeState.PROPOSING:
		# Send the trade request
		if _tradeservice():
			var ok: bool = _tradeservice().request_trade(_my_id, _target_id)
			if not ok:
				show_notification("Failed to send trade request", false)
				return
		_trade_state = TradeState.COUNTER_OFFER
		_update_status("Waiting for %s to accept..." % _target_id)
		_update_confirm_button()
		show_notification("Trade offer sent!")
	elif _trade_state == TradeState.ACCEPTED:
		# Confirm/lock the trade
		if _tradeservice() and _trade_id:
			var ok2: bool = await _tradeservice().confirm_trade(_trade_id, _my_id)
			if ok2:
				_my_confirmed = true
				_update_confirm_button()
				_update_status("Trade confirmed! Waiting for %s..." % _partner_id())
			else:
				show_notification("Failed to confirm trade", false)
	elif _trade_state == TradeState.CONFIRMING:
		# Already confirming, just toggle
		await _on_toggle_confirm()

func _on_toggle_confirm() -> void:
	# Confirm/unconfirm only exists inside a live trade. A direct call on an
	# empty sheet does nothing.
	if not _has_live_trade():
		_apply_trade_gate()
		return
	# Toggle confirmation state
	if _my_confirmed:
		# Unconfirm
		_my_confirmed = false
		if _tradeservice() and _trade_id:
			_tradeservice().unconfirm_trade(_trade_id, _my_id)
		_update_confirm_button()
		_update_status("Select items and confirm when ready")
	else:
		# Confirm
		if _tradeservice() and _trade_id:
			var ok: bool = await _tradeservice().confirm_trade(_trade_id, _my_id)
			if ok:
				_my_confirmed = true
				_update_confirm_button()
				_update_status("Trade confirmed! Waiting for %s..." % _partner_id())

func _on_cancel() -> void:
	# Cancel is always live. With nothing open (no trade and no request sent)
	# it is just a close: no signal, no toast. With a live trade or a sent
	# request it ends that and says so once, as an ordinary notice.
	var has_trade: bool = _has_live_trade()
	var pending: bool = _trade_state == TradeState.PROPOSING or _trade_state == TradeState.COUNTER_OFFER
	if not has_trade and not pending:
		close()
		return
	_trade_state = TradeState.CANCELED
	trade_canceled.emit()
	if has_trade:
		show_notification("Trade canceled")
	close()
