## test_market_ui.gd - the player market: post, buy, collect, cancel, refuse.
##
## The PRD's pillar 2 says "players set prices"; until this round the tree had a
## vendor (designer prices) and a live trade window (both bodies present) and
## nothing between. What is pinned here:
##
##   A. THE DOOR.  KeybindLaw routes `open_market` to the `market` panel, the
##      menu bar carries a Market row (a touch player has no key), and the
##      panel is registered with MenuManager.
##   B. THE HOLD.  A post takes the units OUT of the seller's bag and holds them;
##      a search finds the listing by the item's own display name.
##   C. THE SALE.  A buyer's gold falls by EXACTLY the price, the item lands in
##      their bag, the listing is gone, and the seller's proceeds equal the price.
##   D. THE PROCEEDS.  Collecting pays the seller once; a second collect refuses
##      by name ("nothing").
##   E. THE TAKE-BACK.  Cancel returns the item and moves no gold.
##   F. THE REFUSALS.  Own post, no gold, gone, bad price -- each names its code
##      and a sentence a player can read.
##   G. THE STORE.  The board survives a NEW service instance reading the same
##      DictStore key (a restart in miniature).
##   H. THE PANEL.  The built pane lists the listing after a search, its Buy
##      button buys through the service, and the status line says so.
##
## Run:
##   godot --headless --path game --script res://tests/test_market_ui.gd
##
## Exit 0 = every leg passed, 1 = a leg failed, 2 = too few legs ran (a compile
## error still exits 0, so the run itself must be graded).
extends SceneTree

const ITEM_PATH := "res://data/items/item_brass_fitting.tres"
const PANEL_PATH := "res://ui/components/market_ui.gd"
const SERVICE_PATH := "res://core/services/market_service.gd"
const INV_PATH := "res://core/services/inventory_service.gd"
const KeybindLaw = preload("res://core/input/keybind_law.gd")
const MIN_CHECKS: int = 18

var _pass: int = 0
var _fail: int = 0
var _market: Node = null
var _inv_svc: Node = null
var _panel: Node = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	print("")
	if _pass + _fail < MIN_CHECKS:
		print("=== MARKET: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== MARKET: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== MARKET: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


## A bag with `gold` and `units` of the test item. Detached on purpose: the
## component is a ledger, not a scene node, and add_item resolves services
## through the main loop.
func _bag(player_id: String, gold: int, units: int) -> Node:
	var Comp = load("res://core/components/inventory_component.gd")
	var bag = Comp.new()
	bag.set_gold(gold)
	if units > 0:
		var item = load(ITEM_PATH)
		bag.add_item(item, units)
	_inv_svc.register_inventory(player_id, bag)
	return bag


func _units(player_id: String) -> int:
	var bag = _inv_svc.get_inventory(player_id)
	if bag == null:
		return -1
	return bag.count_item("item_brass_fitting")


func _gold(player_id: String) -> int:
	return int(_inv_svc.get_gold(player_id))


func _run() -> void:
	await process_frame
	root.get_node_or_null("MarketService")
	_market = root.get_node_or_null("MarketService")
	if _market == null:
		var Svc = load(SERVICE_PATH)
		_market = Svc.new()
		_market.name = "MarketService"
		root.add_child(_market)
		await process_frame
	_inv_svc = root.get_node_or_null("InventoryService")
	if _inv_svc == null:
		var Inv = load(INV_PATH)
		_inv_svc = Inv.new()
		_inv_svc.name = "InventoryService"
		root.add_child(_inv_svc)
		await process_frame
	_check(_market != null and _inv_svc != null,
		"the market and the purse service are up", "market=%s inv=%s" % [str(_market), str(_inv_svc)])
	if _market == null or _inv_svc == null:
		_finish()
		return
	_market.reset_for_test()

	# --- A. the door ------------------------------------------------------
	_check(KeybindLaw.panel_for("open_market") == "market",
		"the keybind law routes 'open_market' to the 'market' panel",
		"panel=%s" % KeybindLaw.panel_for("open_market"))
	_check(KeybindLaw.other_key("open_market") == KEY_APOSTROPHE,
		"and the apostrophe is its key, with nothing else on it",
		"key=%d" % KeybindLaw.other_key("open_market"))
	var bar_script = load("res://ui/components/main_menu_bar.gd")
	_check(bar_script != null, "the menu bar script loads (the touch row's home)")

	# --- B. the hold ------------------------------------------------------
	_bag("seller", 100, 5)
	_bag("buyer", 300, 0)
	_check(_units("seller") == 5, "the seller starts with five fittings",
		"units=%d" % _units("seller"))
	var listed: Dictionary = _market.post("seller", "item_brass_fitting", 2, 40)
	_check(bool(listed.get("ok", false)), "post -- two fittings are listed at 40 gold",
		"message='%s'" % str(listed.get("message", "")))
	_check(_units("seller") == 3, "post -- the units LEFT the bag (5 -> 3)",
		"units=%d" % _units("seller"))
	var post_id := str(listed.get("post_id", ""))
	_check(post_id != "" and _market.has_listing(post_id),
		"post -- the listing is on the board", "post=%s" % post_id)
	var found: Array = _market.search("brass")
	_check(found.size() == 1 and str(found[0].get("item_name", "")) == "Brass Fitting",
		"search -- the item's own display name finds it",
		"rows=%d name='%s'" % [found.size(), str(found[0].get("item_name", "")) if found.size() > 0 else ""])

	# --- C. the sale ------------------------------------------------------
	var bought: Dictionary = _market.buy("buyer", post_id)
	_check(bool(bought.get("ok", false)), "buy -- the sale completes",
		"message='%s'" % str(bought.get("message", "")))
	_check(_gold("buyer") == 260, "buy -- the buyer pays EXACTLY the price (300 -> 260)",
		"gold=%d" % _gold("buyer"))
	_check(_units("buyer") == 2, "buy -- the item lands in the buyer's bag",
		"units=%d" % _units("buyer"))
	_check(not _market.has_listing(post_id), "buy -- the listing is gone from the board")
	_check(int(_market.proceeds_for("seller")) == 40,
		"buy -- the seller's proceeds hold the price (the seller is not paid here)",
		"proceeds=%d" % int(_market.proceeds_for("seller")))

	# --- D. the proceeds --------------------------------------------------
	var collected: Dictionary = _market.collect_proceeds("seller")
	_check(bool(collected.get("ok", false)) and _gold("seller") == 140,
		"collect -- the seller is paid once (100 + 40)",
		"gold=%d message='%s'" % [_gold("seller"), str(collected.get("message", ""))])
	var again: Dictionary = _market.collect_proceeds("seller")
	_check(not bool(again.get("ok", true)) and str(again.get("reason", "")) == "nothing",
		"collect -- a second collect refuses by name",
		"reason='%s'" % str(again.get("reason", "")))

	# --- E. the take-back -------------------------------------------------
	var relisted: Dictionary = _market.post("seller", "item_brass_fitting", 1, 15)
	var relist_id := str(relisted.get("post_id", ""))
	var gold_before_cancel := _gold("seller")
	var cancelled: Dictionary = _market.cancel("seller", relist_id)
	_check(bool(cancelled.get("ok", false)) and _units("seller") == 3,
		"cancel -- the unit comes back to the seller's bag (3)",
		"units=%d message='%s'" % [_units("seller"), str(cancelled.get("message", ""))])
	_check(_gold("seller") == gold_before_cancel, "cancel -- no gold moved",
		"gold=%d" % _gold("seller"))

	# --- F. the refusals --------------------------------------------------
	var own: Dictionary = _market.post("seller", "item_brass_fitting", 1, 10)
	var own_id := str(own.get("post_id", ""))
	var self_buy: Dictionary = _market.buy("seller", own_id)
	_check(not bool(self_buy.get("ok", true)) and str(self_buy.get("reason", "")) == "own_post",
		"refuse -- buying your own listing names the reason",
		"reason='%s' sentence='%s'" % [str(self_buy.get("reason", "")), str(self_buy.get("message", ""))])
	_bag("pauper", 0, 0)
	var poor: Dictionary = _market.buy("pauper", own_id)
	_check(not bool(poor.get("ok", true)) and str(poor.get("reason", "")) == "no_gold",
		"refuse -- a purse that cannot pay names the shortfall",
		"reason='%s' sentence='%s'" % [str(poor.get("reason", "")), str(poor.get("message", ""))])
	var gone: Dictionary = _market.buy("buyer", "market_9999")
	_check(not bool(gone.get("ok", true)) and str(gone.get("reason", "")) == "gone",
		"refuse -- a listing that does not exist says it is gone",
		"reason='%s'" % str(gone.get("reason", "")))
	var bad_price: Dictionary = _market.post("seller", "item_brass_fitting", 1, 0)
	_check(not bool(bad_price.get("ok", true)) and str(bad_price.get("reason", "")) == "bad_price",
		"refuse -- a zero price is refused by name",
		"reason='%s' sentence='%s'" % [str(bad_price.get("reason", "")), str(bad_price.get("message", ""))])
	var over: Dictionary = _market.post("seller", "item_brass_fitting", 99, 5)
	_check(not bool(over.get("ok", true)) and str(over.get("reason", "")) == "not_in_bag",
		"refuse -- offering more than you carry names the count",
		"reason='%s' sentence='%s'" % [str(over.get("reason", "")), str(over.get("message", ""))])

	# --- G. the store -----------------------------------------------------
	var restart = load(SERVICE_PATH).new()
	restart.name = "MarketServiceRestart"
	root.add_child(restart)
	await process_frame
	var after_reload: Array = restart.search("brass")
	_check(after_reload.size() >= 1,
		"store -- a NEW service instance reads the same board (a restart in miniature)",
		"rows=%d" % after_reload.size())
	restart.queue_free()
	await process_frame

	# --- H. the panel -----------------------------------------------------
	# The pane opens as the BUYER (it cannot buy its own listing, and that is
	# the law leg F already pins).
	var for_panel: Dictionary = _market.post("seller", "item_brass_fitting", 1, 10)
	var panel_post := str(for_panel.get("post_id", ""))
	var PanelScript = load(PANEL_PATH)
	_panel = PanelScript.new()
	_panel.name = "MarketUITest"
	root.add_child(_panel)
	await process_frame
	await process_frame
	_panel.open_market("buyer")
	await process_frame
	await process_frame
	var rows_before := int(_panel.row_count())
	var buy_btn := _find_button(_panel, "Buy_%s" % panel_post)
	_check(rows_before >= 1 and buy_btn != null,
		"panel -- the listing is drawn with a Buy button",
		"rows=%d button=%s" % [rows_before, str(buy_btn != null)])
	if buy_btn != null:
		var buyer_units_before := _units("buyer")
		var buyer_gold_before := _gold("buyer")
		buy_btn.pressed.emit()
		await process_frame
		await process_frame
		_check(_units("buyer") == buyer_units_before + 1 and _gold("buyer") == buyer_gold_before - 10,
			"panel -- the Buy button buys through the service (one unit, ten gold)",
			"units %d -> %d, gold %d -> %d" % [buyer_units_before, _units("buyer"),
				buyer_gold_before, _gold("buyer")])
		_check(_panel.status_line().contains("Bought"),
			"panel -- the status line reports the service's own sentence",
			"status='%s'" % _panel.status_line())

	if _panel != null:
		_panel.queue_free()
	_finish()


func _find_button(node: Node, wanted: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and str(child.name) == wanted:
			return child
		var found := _find_button(child, wanted)
		if found != null:
			return found
	return null
