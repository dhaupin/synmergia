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
