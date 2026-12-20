## test_trade_panel -- the trade window, from BOTH sides.
##
## The panel was written as if it only ever had one user: the player who
## opened the trade. Every service call passed `_initiator_id`, the item
## columns were hardcoded `player1_items`/`player2_items`, and resuming a live
## trade read `active["trade_id"]` from a record keyed `"id"` -- so the id was
## always empty and every action on a resumed trade silently did nothing.
##
## This receipt drives the side the old code could not: player2.
##
##   1. a live trade resumes from the id the panel was OPENED for (not from
##      PlayerManager's idea of "local", which a server-side client has not got)
##   2. gold added from this panel lands on THIS player's side
##   3. an item added from this panel lands in THIS player's column, by name
##   4. confirming from this panel confirms THIS player, not the initiator
##   5. both confirmations do NOT complete the trade in the panel -- the
##      service's countdown owns completion, and the panel closes on ITS signal
##
## Run: godot --headless --path game --script res://tests/test_trade_panel.gd
## Exit 0 = all pass.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0
var _completed := 0

var _ts: Node
var _trade_id := ""


func _initialize() -> void:
	await process_frame
	await _run()
	print("trade_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _on_completed(_a: String, _b: String) -> void:
	_completed += 1


## How many Labels with exactly this text sit on the root right now. The
## panel's notification fallback (no HUD face in a headless run) mounts a
## Label on the root, so an unintended toast leaves a node behind.
func _root_label(text: String) -> int:
	var n := 0
	for child in root.get_children():
		if child is Label and (child as Label).text == text:
			n += 1
	return n


func _run() -> void:
	_ts = root.get_node_or_null("TradeService")
	var es := root.get_node_or_null("EntityService")
	var inv_svc := root.get_node_or_null("InventoryService")
	_check(_ts != null and es != null and inv_svc != null,
		"TradeService, EntityService and InventoryService are live")
	if _ts == null or es == null or inv_svc == null:
		return

	# Two bodies standing together: accept_trade re-checks range.
	for pid in ["probe_trade_p1", "probe_trade_p2"]:
		var body = load("res://core/entities/entity.gd").new()
		body.entity_id = pid
		root.add_child(body)
		body.global_position = Vector3.ZERO
		es.register_entity(body, null, pid)
	await process_frame

	# p2 owns one sword, so add_item's ownership check is the real one.
	var inv = load("res://core/components/inventory_component.gd").new()
	var sword = load("res://core/schemas/item.gd").new()
	sword.id = "wep_iron_sword"
	sword.display_name = "Iron Sword"
	inv.add_item(sword)
	inv_svc.register_inventory("probe_trade_p2", inv)
	_check(inv.find_item("wep_iron_sword") >= 0, "the probe inventory holds the sword")

	# The exchange is refused outright if either side has no inventory at
	# all, and p2 is paying gold, so both sides need one and p2 needs funds.
	inv_svc.register_inventory("probe_trade_p1",
		load("res://core/components/inventory_component.gd").new())
	inv_svc.modify_gold("probe_trade_p2", 100)

	_check(_ts.request_trade("probe_trade_p1", "probe_trade_p2"), "p1's trade request is accepted")
	_trade_id = _ts.accept_trade("probe_trade_p2")
	_check(_trade_id != "", "p2 accepting starts the trade", _trade_id)
	if _trade_id == "":
		return

	# --- the panel, as player2 ------------------------------------------------
	var panel = load("res://ui/social/trade_ui.gd").new()
	root.add_child(panel)
	await process_frame
	panel.open("probe_trade_p2")
	await process_frame

	_check(str(panel.get("_trade_id")) == _trade_id,
		"a live trade resumes with its id (the record key is 'id')",
		str(panel.get("_trade_id")))
	_check(str(panel.get("_my_id")) == "probe_trade_p2",
		"the panel acts for the id it was opened for", str(panel.get("_my_id")))
	_check(str(panel.call("_partner_id")) == "probe_trade_p1",
		"the partner is the OTHER party", str(panel.call("_partner_id")))
	var their_gold: Label = panel.get("_their_gold_label")
	_check(their_gold != null and their_gold.text == "Gold: 0",
		"the partner's gold reads 0, not a placeholder dash",
		their_gold.text if their_gold != null else "")
	var confirm_btn: Button = panel.get("_confirm_btn")
	_check(confirm_btn != null and confirm_btn.theme_type_variation == "PrimaryButton",
		"the forward trade action is the primary variation",
		confirm_btn.theme_type_variation if confirm_btn != null else "")
	# A live trade un-gates every stop on the sheet.
	var live_item: Button = panel.get("_add_item_btn")
	var live_gold: Button = panel.get("_add_gold_btn")
	var live_hint: Label = panel.get("_hint_label")
	_check(live_item != null and not live_item.disabled and live_item.tooltip_text == "",
		"+ Item is live inside a trade")
	_check(live_gold != null and not live_gold.disabled and live_gold.tooltip_text == "",
		"+ Gold is live inside a trade")
	_check(live_hint != null and not live_hint.visible,
		"the empty-sheet hint hides inside a trade")
	_check(confirm_btn != null and not confirm_btn.disabled and confirm_btn.text == "Confirm Trade",
		"the forward stop reads Confirm Trade and is live inside a trade",
		"%s disabled=%s" % [confirm_btn.text if confirm_btn != null else "",
			str(confirm_btn.disabled) if confirm_btn != null else ""])

	# --- gold lands on MY side ------------------------------------------------
	panel.call("_set_gold_from_text", "25")
	var trade: Dictionary = _ts.get_trade(_trade_id)
	_check(int(trade.get("player2_gold", 0)) == 25,
		"gold added by p2 lands on p2's side", "p1=%d p2=%d" % [
			int(trade.get("player1_gold", 0)), int(trade.get("player2_gold", 0))])
	_check(int(trade.get("player1_gold", 0)) == 0, "and not on the initiator's")

	# --- an item lands in MY column, by name ----------------------------------
	panel.call("_add_picker_item", {"slot": 0, "item": sword})
	trade = _ts.get_trade(_trade_id)
	_check(trade.get("player2_items", []).size() == 1,
		"the item p2 adds is on p2's side", str(trade.get("player2_items", [])))
	_check(trade.get("player1_items", []).size() == 0, "and not on the initiator's")
	panel.call("_refresh_items")
	var my_list: ItemList = panel.get("_initiator_items")
	var their_list: ItemList = panel.get("_target_items")
	_check(my_list.item_count == 1 and my_list.get_item_text(0) == "Iron Sword",
		"my column shows the catalog name", my_list.get_item_text(0) if my_list.item_count else "")
	_check(their_list.item_count == 1 and their_list.get_item_text(0) == "(No items)",
		"their column keeps the (No items) row", their_list.get_item_text(0) if their_list.item_count else "")
	var their_empty: Control = panel.get("_their_empty")
	var your_empty: Control = panel.get("_your_empty")
	_check(their_empty != null and their_empty.visible and not their_list.visible,
		"their empty column shows its card instead of the list")
	_check(your_empty != null and not your_empty.visible and my_list.visible,
		"a column with a real row shows the list, not the card")

	# --- confirming confirms ME ----------------------------------------------
	await panel.call("_on_toggle_confirm")
	trade = _ts.get_trade(_trade_id)
	_check(bool(trade.get("player2_confirmed", false)), "p2's confirm confirms p2")
	_check(not bool(trade.get("player1_confirmed", false)),
		"and leaves p1's confirmation alone")
	_check(confirm_btn.disabled and confirm_btn.text == "Confirmed" and confirm_btn.tooltip_text != "",
		"confirming disables the forward stop and says it waits on the partner",
		"%s / %s" % [confirm_btn.text, confirm_btn.tooltip_text])
	_check(live_item != null and not live_item.disabled,
		"the offer stops stay live after this side confirms")

	# --- completion is the service's -----------------------------------------
	panel.trade_completed.connect(_on_completed)
	# p1 confirms on their own client; the service starts its countdown.
	_ts.confirm_trade(_trade_id, "probe_trade_p1")
	await process_frame
	_check(bool(panel.call("is_open")), "the panel stays open while the countdown runs")
	_check(_completed == 0, "and announces nothing before the service does")

	var waited := 0.0
	while _completed == 0 and waited < 8.0:
		await create_timer(0.1).timeout
		waited += 0.1
	_check(_completed == 1, "the service's completion reaches the panel exactly once",
		"%d after %.1fs" % [_completed, waited])
	_check(not bool(panel.call("is_open")), "and closes it")

	panel.queue_free()
	await process_frame

	# --- no trade in progress: the stops are gated, not error machines ------
	# The common open is the main-menu Trade row and the F6 key with no
	# partner. Before this the sheet said "No trade in progress" while every
	# stop answered a click with nothing or with a red error toast.
	var idle = load("res://ui/social/trade_ui.gd").new()
	root.add_child(idle)
	await process_frame
	idle.open("probe_trade_nobody")
	await process_frame
	var idle_status: Label = idle.get("_status_value")
	var idle_hint: Label = idle.get("_hint_label")
	var idle_confirm: Button = idle.get("_confirm_btn")
	var idle_item: Button = idle.get("_add_item_btn")
	var idle_gold: Button = idle.get("_add_gold_btn")
	var idle_your_gold: Label = idle.get("_gold_label")
	_check(idle_status != null and idle_status.text == "No trade in progress",
		"an empty sheet says no trade is in progress",
		idle_status.text if idle_status != null else "")
	_check(idle_hint != null and idle_hint.visible
			and idle_hint.text == "Ask another player to trade with you.",
		"and gives one plain hint where to start one",
		idle_hint.text if idle_hint != null else "")
	_check(idle_item != null and idle_item.disabled and idle_item.tooltip_text != "",
		"+ Item is gated on an empty sheet and says why",
		idle_item.tooltip_text if idle_item != null else "")
	_check(idle_gold != null and idle_gold.disabled and idle_gold.tooltip_text != "",
		"+ Gold is gated on an empty sheet and says why",
		idle_gold.tooltip_text if idle_gold != null else "")
	_check(idle_confirm != null and idle_confirm.disabled
			and idle_confirm.tooltip_text == "No trade in progress.",
		"Accept Trade is gated on an empty sheet and says why",
		idle_confirm.tooltip_text if idle_confirm != null else "")
	_check(idle_confirm != null and idle_confirm.text == "Accept Trade",
		"the gated forward stop keeps its plain name",
		idle_confirm.text if idle_confirm != null else "")
	# A direct call to a gated stop is a quiet no-op: no red toast, no gold
	# painted on an empty sheet.
	idle.call("_on_add_item")
	idle.call("_set_gold_from_text", "25")
	idle.call("_on_add_gold")
	await process_frame
	_check(idle_your_gold != null and idle_your_gold.text == "Gold: 0",
		"gold typed on an empty sheet stays at zero",
		idle_your_gold.text if idle_your_gold != null else "")
	_check(_root_label("Cannot add items right now") == 0 and _root_label("Invalid gold amount") == 0,
		"and the gated stops raise no error toast")
	# Cancel with nothing open is just a close.
	var idle_cancelled := [0]
	idle.trade_canceled.connect(func() -> void: idle_cancelled[0] += 1)
	idle.call("_on_cancel")
	await process_frame
	_check(not bool(idle.call("is_open")), "Cancel with no trade closes the sheet")
	_check(idle_cancelled[0] == 0, "and does not announce a trade cancellation")
	_check(_root_label("Trade canceled") == 0, "nor raise a cancel toast")

	# --- proposing a trade: the forward stop sends the request --------------
	idle.open_trade("probe_trade_p1", "probe_trade_p2")
	await process_frame
	_check(str(idle.get("_trade_state")) == str(load("res://ui/social/trade_ui.gd").TradeState.PROPOSING),
		"open_trade() keeps the sheet in the proposing state")
	_check(idle_status != null and idle_status.text == "Trade request ready for probe_trade_p2",
		"a proposing sheet says the request is ready",
		idle_status.text if idle_status != null else "")
	_check(idle_confirm != null and idle_confirm.text == "Send Trade Request" and not idle_confirm.disabled,
		"the forward stop offers to send the request",
		"%s disabled=%s" % [idle_confirm.text if idle_confirm != null else "",
			str(idle_confirm.disabled) if idle_confirm != null else ""])
	_check(idle_item != null and idle_item.disabled and idle_gold != null and idle_gold.disabled,
		"the offer stops stay gated until the trade starts")
	_check(idle_hint != null and idle_hint.visible
			and idle_hint.text == "Send the trade request to open the trade.",
		"and the hint says the next step", idle_hint.text if idle_hint != null else "")
	idle.call("_on_cancel")
	await process_frame
	_check(idle_cancelled[0] == 1, "cancelling a pending request announces it once")
	_check(not bool(idle.call("is_open")), "and closes the proposing sheet")
	# Built on a small boot glass, the offer strip kept the boot floor: + Item
	# and + Gold drew 112 px tall on a 1280x720 board. A refresh returns the
	# strip, the spacer and both buttons to the live floor.
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var offer_row := idle.find_child("OfferButtons", true, false) as HBoxContainer
	var right_spacer := idle.find_child("RightSpacer", true, false) as Control
	if offer_row != null:
		offer_row.custom_minimum_size.y = 112.0
	if right_spacer != null:
		right_spacer.custom_minimum_size.y = 112.0
	if idle_item != null:
		idle_item.custom_minimum_size.y = 112.0
	if idle_gold != null:
		idle_gold.custom_minimum_size.y = 112.0
	idle.call("_refresh_floor_sizes")
	_check(offer_row != null and right_spacer != null
			and is_equal_approx(offer_row.custom_minimum_size.y, floor_h)
			and is_equal_approx(right_spacer.custom_minimum_size.y, floor_h)
			and idle_item != null and is_equal_approx(idle_item.custom_minimum_size.y, floor_h)
			and idle_gold != null and is_equal_approx(idle_gold.custom_minimum_size.y, floor_h),
		"a stale boot floor on the offer strip returns to the live floor",
		"row=%.1f spacer=%.1f floor=%.1f" % [
			offer_row.custom_minimum_size.y if offer_row != null else -1.0,
			right_spacer.custom_minimum_size.y if right_spacer != null else -1.0, floor_h])
	idle.queue_free()
	await process_frame
