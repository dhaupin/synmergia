## Regression test: the player market's round-108 gaps (labs/mvp-status.md).
##
##   A. CATEGORY BROWSE -- MarketService.search(query, category) narrows the
##      board to one Item.item_category enum value (-1 = all); the market panel
##      builds a category picker whose rows map to those enum values and passes
##      the pick to search().
##   B. LISTING EXPIRY -- a listing is stamped expires_at = now + listing_hours
##      * 3600 from data/balance/market_balance.tres. Once the board clock passes
##      it, the listing leaves the board and the held item goes back to the
##      seller's bag; an offline seller's item is parked in pending_returns and
##      collect_returns hands it back when the bag is there again. Nothing is
##      lost and nothing is duplicated.
##
## Run: godot --headless --path . --script res://tests/test_market_gaps.gd

extends SceneTree

const InvComp = preload("res://core/components/inventory_component.gd")
const MarketBalanceScript = preload("res://core/schemas/market_balance_data.gd")

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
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
	print("--- MARKET GAPS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _bag(pid: String, inv_svc: Node) -> InventoryComponent:
	var bag := InvComp.new()
	bag.set_owner_id(pid)
	inv_svc.register_inventory(pid, bag)
	return bag


func _run() -> void:
	var root_node := get_root()
	var ms = root_node.get_node_or_null("MarketService")
	var inv_svc = root_node.get_node_or_null("InventoryService")
	var ds = root_node.get_node_or_null("DataService")
	if ms == null or inv_svc == null or ds == null:
		_fail("an autoload is missing (MarketService=%s InventoryService=%s DataService=%s)" % [
			str(ms != null), str(inv_svc != null), str(ds != null)])
		_finish()
		return
	_ok("autoloads present (MarketService, InventoryService, DataService)")
	ms.reset_for_test()

	# --- A. the balance record is data, and refuses a bad clock -------------
	var balance = ds.get_market_balance()
	_check(balance != null and balance.is_valid() and int(balance.listing_hours) >= 1,
		"data/balance/market_balance.tres loads (listing_hours = %d)" % (int(balance.listing_hours) if balance != null else -1),
		"market balance record missing or invalid")
	var bad := MarketBalanceScript.new()
	bad.listing_hours = 0
	_check(not bad.is_valid(), "a balance record with listing_hours < 1 is refused invalid",
		"listing_hours = 0 was accepted as valid")
	if balance == null:
		_finish()
		return
	var hours: int = int(balance.listing_hours)
	var ttl: int = hours * 3600

	# --- seed two sellers with real items -----------------------------------
	var seller := "market_gaps_seller"
	var buyer := "market_gaps_buyer"
	var offline := "market_gaps_offline"
	var sbag := _bag(seller, inv_svc)
	var bbag := _bag(buyer, inv_svc)
	var obag := _bag(offline, inv_svc)
	var fitting = ds.get_item("item_brass_fitting")  # FURNISHING (7)
	var ore = ds.get_item("res_copper_ore")          # RESOURCE (4)
	if fitting == null or ore == null:
		_fail("fixture items item_brass_fitting / res_copper_ore missing from the catalog")
		_finish()
		return
	sbag.add_item(fitting, 2)
	sbag.add_item(ore, 3)
	obag.add_item(fitting, 1)
	var fitting_cat: int = int(fitting.item_category)
	var ore_cat: int = int(ore.item_category)
	_check(fitting_cat != ore_cat, "fixture items sit in different categories (%d vs %d)" % [fitting_cat, ore_cat],
		"fixture items share one category (%d)" % fitting_cat)

	# --- B. post stamps the expiry from the balance clock -------------------
	var t0: int = 1700000000
	ms.set_test_now(t0)
	var r_fit: Dictionary = ms.post(seller, "item_brass_fitting", 1, 40, "Seller One")
	var r_ore: Dictionary = ms.post(seller, "res_copper_ore", 3, 15, "Seller One")
	var r_late: Dictionary = ms.post(offline, "item_brass_fitting", 1, 99, "Offline One")
	_check(bool(r_fit.get("ok", false)) and bool(r_ore.get("ok", false)) and bool(r_late.get("ok", false)),
		"three listings posted through the real door",
		"post refused: %s / %s / %s" % [str(r_fit), str(r_ore), str(r_late)])
	var all_rows: Array = ms.search("")
	var fit_row: Dictionary = {}
	for row in all_rows:
		if str(row.get("id", "")) == str(r_fit.get("post_id", "")):
			fit_row = row
	_check(not fit_row.is_empty() and int(fit_row.get("expires_at", 0)) == t0 + ttl
			and int(fit_row.get("expires_in_sec", -1)) == ttl,
		"a listing is stamped expires_at = now + %d h * 3600 (expires_in_sec = %d)" % [hours, ttl],
		"listing expiry stamp wrong: %s" % str(fit_row))

	# --- A. category browse ---------------------------------------------------
	var in_fit: Array = ms.search("", fitting_cat)
	var in_ore: Array = ms.search("", ore_cat)
	var every: Array = ms.search("", -1)
	var names_fit: Array = []
	for r in in_fit:
		names_fit.append(str(r.get("item_id", "")))
	_check(in_fit.size() == 2 and names_fit.has("item_brass_fitting") and not names_fit.has("res_copper_ore"),
		"category browse: category %d lists only the %d brass fittings (not the ore)" % [fitting_cat, in_fit.size()],
		"category %d rows: %s" % [fitting_cat, str(names_fit)])
	_check(in_ore.size() == 1 and str(in_ore[0].get("item_id", "")) == "res_copper_ore",
		"category browse: category %d lists only the copper ore" % ore_cat,
		"category %d rows: %s" % [ore_cat, str(in_ore)])
	_check(every.size() == 3 and ms.search("", -1).size() == ms.listing_count(),
		"category -1 lists every category (3 listings)",
		"category -1 returned %d rows" % every.size())
	_check(ms.search("brass", ore_cat).is_empty() and ms.search("brass", fitting_cat).size() == 2,
		"query and category combine (\"brass\" in ore category is empty, in furnishing category is 2)",
		"query+category combination wrong")
	_check(ms.search("", 9999).is_empty(),
		"an empty category lists nothing (no fallback to all)",
		"an empty category fell back to the whole board")

	# --- the panel builds the category picker from the enum ------------------
	var PanelScript = load("res://ui/components/market_ui.gd")
	var panel = PanelScript.new() if PanelScript != null else null
	if panel != null:
		root_node.add_child(panel)
		await process_frame
		panel.open_market(seller)
		await process_frame
		await process_frame
		var category_enum: Dictionary = load("res://core/schemas/item.gd").ItemCategory
		var enum_count := 0
		for key in category_enum.keys():
			enum_count += 1
		_check(panel.category_count() == 1 + enum_count,
			"market panel builds the category picker: All + one row per item category (%d)" % panel.category_count(),
			"category picker rows=%d, expected %d" % [panel.category_count(), 1 + enum_count])
		_check(panel.selected_category() == -1 and panel.row_count() == 3,
			"market panel opens on All categories and lists all 3 rows",
			"panel default category=%d rows=%d" % [panel.selected_category(), panel.row_count()])
		var pick: OptionButton = panel.find_child("CategoryPick", true, false) as OptionButton
		var fit_index := -1
		if pick != null:
			for i in range(pick.item_count):
				if pick.get_item_text(i) == str(category_enum.find_key(fitting_cat)).capitalize():
					fit_index = i
		_check(pick != null and fit_index > 0,
			"CategoryPick row for %s exists at index %d" % [str(category_enum.find_key(fitting_cat)), fit_index],
			"CategoryPick row not found (pick=%s index=%d)" % [str(pick != null), fit_index])
		if pick != null and fit_index > 0:
			pick.select(fit_index)
			pick.item_selected.emit(fit_index)
			await process_frame
			_check(panel.selected_category() == fitting_cat and panel.row_count() == 2,
				"picking a category narrows the panel to its 2 rows",
				"after pick: category=%d rows=%d" % [panel.selected_category(), panel.row_count()])
		panel.queue_free()
		await process_frame

	# --- B. expiry returns the held item to an online seller ---------------
	# The offline seller's bag is unregistered BEFORE the clock passes expiry, so
	# their listing is due while nobody holds their bag.
	inv_svc.unregister_inventory(offline)
	var expired: Array = []
	var on_exp := func(sid, post_id): expired.append("%s:%s" % [str(sid), str(post_id)])
	ms.listing_expired.connect(on_exp)
	var ore_qty_before: int = int(sbag.count_item("res_copper_ore"))
	ms.advance_test_clock(ttl - 1)
	_check(ms.has_listing(str(r_ore.get("post_id", ""))) and ms.search("", ore_cat).size() == 1,
		"one second before expiry the listing is still on the board",
		"listing expired early")
	ms.advance_test_clock(1)
	# The next board read expires what is due (every door calls _refresh_clock).
	_check(not ms.has_listing(str(r_ore.get("post_id", ""))) and not ms.has_listing(str(r_fit.get("post_id", ""))),
		"at expires_at both online listings leave the board",
		"a due listing is still on the board")
	if ms.listing_expired.is_connected(on_exp):
		ms.listing_expired.disconnect(on_exp)
	_check(expired.size() == 3, "listing_expired fired once per expired listing (%s)" % str(expired),
		"listing_expired fired %d time(s): %s" % [expired.size(), str(expired)])
	# Before expiry the seller's bag held 0 ore (3 posted) and 1 fitting (1 of 2
	# posted); both expired listings return their held units.
	_check(int(sbag.count_item("res_copper_ore")) == ore_qty_before + 3
			and int(sbag.count_item("item_brass_fitting")) == 2,
		"the held items went straight back to the online seller's bag (bag now 3 ore, 2 fittings)",
		"seller bag after expiry: ore=%d fitting=%d" % [
			int(sbag.count_item("res_copper_ore")), int(sbag.count_item("item_brass_fitting"))])
	_check(ms.pending_returns(seller).is_empty() and ms.search("").is_empty(),
		"nothing is parked for the online seller and the board is empty",
		"board/parked mismatch after online expiry")

	# --- the buyer cannot buy an expired listing -----------------------------
	var late_buy: Dictionary = ms.buy(buyer, str(r_late.get("post_id", "")))
	_check(str(late_buy.get("reason", "")) == "gone",
		"buying an expired listing is refused \"gone\"",
		"buying an expired listing returned %s" % str(late_buy))

	# --- B2. an offline seller's item is parked, not eaten ------------------
	var late_item_seen: bool = false
	var parked: Array = ms.pending_returns(offline)
	late_item_seen = parked.size() == 1 and str((parked[0] as Dictionary).get("item", {}).get("id", "")) == "item_brass_fitting"
	_check(late_item_seen,
		"an offline seller's expired item is parked in pending_returns (1 brass fitting)",
		"pending_returns(offline)=%s" % str(parked))
	_check(str(ms.collect_returns(offline).get("reason", "")) == "no_purse",
		"collect_returns with no bag is refused \"no_purse\" and keeps the item parked",
		"collect_returns without a bag returned %s" % str(ms.collect_returns(offline)))
	inv_svc.register_inventory(offline, obag)
	var collected: Dictionary = ms.collect_returns(offline)
	_check(bool(collected.get("ok", false)) and int(collected.get("count", 0)) == 1
			and int(obag.count_item("item_brass_fitting")) == 1 and ms.pending_returns(offline).is_empty(),
		"collect_returns hands the parked fitting back into the seller's bag",
		"collect_returns: %s bag=%d parked=%d" % [str(collected),
			int(obag.count_item("item_brass_fitting")), ms.pending_returns(offline).size()])
	_check(str(ms.collect_returns(offline).get("reason", "")) == "nothing",
		"a second collect_returns has nothing left to hand back",
		"second collect_returns: %s" % str(ms.collect_returns(offline)))

	# --- the parked return survives a restart (same DictStore board) --------
	# Park one more item for the offline seller, then read the board through a
	# fresh MarketService instance: the parked return is still there.
	obag.add_item(fitting, 1)
	ms.post(offline, "item_brass_fitting", 1, 77, "Offline One")
	inv_svc.unregister_inventory(offline)
	ms.advance_test_clock(ttl)
	var restart_script = load("res://core/services/market_service.gd")
	var restart = restart_script.new()
	restart.name = "MarketGapsRestart"
	root_node.add_child(restart)
	restart.set_test_now(ms._test_now)
	var parked_after_restart: Array = restart.pending_returns(offline)
	_check(parked_after_restart.size() == 1
			and str((parked_after_restart[0] as Dictionary).get("item", {}).get("id", "")) == "item_brass_fitting",
		"a parked expired item survives a restart (persisted with the board)",
		"parked after restart: %s" % str(parked_after_restart))
	root_node.remove_child(restart)
	restart.free()
	inv_svc.register_inventory(offline, obag)
	ms.reset_for_test()

	for pid in [seller, buyer, offline]:
		inv_svc.unregister_inventory(pid)
	_finish()
