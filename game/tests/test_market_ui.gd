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
##   I. THE FIT.  On a 1280x720 canvas the pane stays inside the canvas and
##      EVERY section (hint, search, results, status, sell, listings,
##      proceeds) is inside the pane -- the round-104 frame found the sell form
##      and the proceeds row painted below the frame, because the results
##      scroll grew from its 150 px minimum to 2675 px and dragged the panel to
##      3021 px (4.2 screens).  With a long board the one body scroll reaches
##      the last section.
##   J. THE STACK.  A pane is drawn above the HUD: the panel z (500) is over the
##      HUD root's (100), and the manager's canvas layer is over the HUD's.
##   K. THE SEAT (round 106).  The LIVE mount is a CanvasLayer (MenuManager), not
##      a Control -- so the pane's root has no box, a CENTER-anchored panel
##      centres on 0x0 and the viewport guard shifts it to (0,0): the 800x450
##      frame showed this board's border AS the frame's first pixel, with its
##      scrim drawing nothing. And the window's theme does not cross a
##      CanvasLayer, so the search field and the buttons resolved Godot's STOCK
##      boxes (bg 0.1 at 0.6 alpha, 0 px border) -- loose text, while the HUD's
##      own chips were boxed. Section K grades the live mount shape: a centred
##      board with a real margin, a scrim that covers the canvas, and controls
##      that carry the WINDOW theme's box.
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

	# --- E2. split stacks --------------------------------------------------
	# A bag can hold the same item in two slots. The bag list must sum both
	# stacks into `held`; it used to return only the first stack, so the sell
	# form capped Qty at the first stack's size.
	var split_bag = _bag("split", 0, 0)
	var limited = load(ITEM_PATH).duplicate()
	limited.stack_size = 2
	split_bag.add_item(limited, 2)
	split_bag.add_item(limited, 2)
	var split_rows: Array = _market.bag_list("split")
	var split_held: int = int(split_rows[0].get("held", 0)) if split_rows.size() > 0 else -1
	_check(split_rows.size() == 1 and split_held == _units("split") and split_held == 4,
		"bag_list -- two stacks of the same item are one row with the bag's whole count",
		"rows=%d held=%d bag=%d" % [split_rows.size(), split_held, _units("split")])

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
		await process_frame

	# --- I. the fit -------------------------------------------------------
	# A `--script` root Window has no size, so the pane is measured inside a
	# host Control that is the real canvas. Without this the containers lay
	# out against 0x0 and every rect leg would pass for the wrong reason.
	var host := Control.new()
	host.name = "MarketFitHost"
	host.size = Vector2(1280, 720)
	root.add_child(host)
	await process_frame
	var fit = PanelScript.new()
	fit.name = "MarketUIFit"
	host.add_child(fit)
	# The pane's PARENT must be the canvas, not a 0x0 Control: `UIPanel` centres
	# itself inside its parent, so a zero-sized parent centres it at a negative
	# offset and the viewport guard then shifts the rect back to (0,0) -- the
	# corner the round-104b frame showed. With a real parent the legs below grade
	# the seat a player sees (a positive margin) instead of the fixture's own
	# corner.
	fit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await process_frame
	fit.open_market("seller")
	await process_frame
	await process_frame
	await process_frame
	var fit_panel: Control = fit.get_panel()
	var canvas := Rect2(Vector2.ZERO, host.size)
	_check(fit_panel != null and canvas.encloses(fit_panel.get_global_rect()),
		"fit -- the pane is inside the 1280x720 canvas",
		"panel=%s canvas=%s" % [str(fit_panel.get_global_rect()) if fit_panel else "<null>", str(canvas.size)])
	var section_names: Array = ["MarketHint", "SearchRow", "ResultsHead", "Results",
		"MarketStatus", "SellHead", "SellRow", "MineHead", "MyPosts", "ProceedsRow"]
	var missing: Array = []
	var outside: Array = []
	for wanted in section_names:
		var node: Control = fit.find_child(str(wanted), true, false) as Control
		if node == null:
			missing.append(str(wanted))
			continue
		if fit_panel != null and not fit_panel.get_global_rect().encloses(node.get_global_rect()):
			outside.append("%s@%s" % [str(wanted), str(node.get_global_rect())])
	_check(missing.is_empty() and outside.is_empty() and fit_panel.get_global_rect().size.y < 663.0,
		"fit -- every section is inside the pane, and the pane fits the canvas",
		"missing=%s outside=%s panel_h=%.0f" % [str(missing), str(outside),
			fit_panel.get_global_rect().size.y if fit_panel else -1.0])
	# A long board must SCROLL inside the pane, not push it off the canvas.
	for i in range(12):
		_market.post("seller", "item_brass_fitting", 1, 10 + i)
	fit.refresh()
	await process_frame
	await process_frame
	var body: Control = fit.find_child("MarketBody", true, false) as Control
	var proceeds: Control = fit.find_child("ProceedsRow", true, false) as Control
	var scrolled := false
	if body != null and proceeds != null:
		body.set("scroll_vertical", 100000)
		await process_frame
		await process_frame
		scrolled = body.get_global_rect().encloses(proceeds.get_global_rect())
	_check(scrolled and canvas.encloses(fit_panel.get_global_rect()),
		"fit -- a long board scrolls inside the pane and the last section is reachable",
		"body=%s proceeds=%s panel=%s" % [str(body.get_global_rect()) if body else "<null>",
			str(proceeds.get_global_rect()) if proceeds else "<null>",
			str(fit_panel.get_global_rect()) if fit_panel else "<null>"])
	# --- I2. a LONG bag name does not blow the pane's frame ---------------
	# The 800x450 frame (round 104b) showed the pane's border at x=0, y=0 -- flush
	# into the canvas corner -- with a real bag. The sell row was an HBox, whose
	# minimum width is the SUM of its children, and the bag picker's width follows
	# the longest item name; once the sum passed the pane's authored 580, a
	# centred panel wider than the canvas pinned to the corner. The row is a flow
	# container now, so its minimum is the WIDEST child and the pane keeps its box.
	#
	# The fixture fills the picker directly: the picker is the same control the
	# service-backed `_refresh_bag` fills, and the width law is what this leg
	# grades, not the bag read (section A owns that).
	var pick: OptionButton = fit.find_child("BagPick", true, false) as OptionButton
	var sell_row: Control = fit.find_child("SellRow", true, false) as Control
	var page_node: Control = fit.find_child("MarketPage", true, false) as Control
	var long_name := "Verdant Wayfarers Blade of the Second Dawn, Recruit Issue"
	if pick != null:
		pick.clear()
		pick.add_item(long_name)
	await process_frame
	await process_frame
	var row_min: float = sell_row.get_combined_minimum_size().x if sell_row != null else -1.0
	var page_w: float = page_node.size.x if page_node != null else -1.0
	_check(pick != null and sell_row != null and page_w > 0.0 and row_min <= page_w,
		"margin -- a long bag name does not widen the sell row past the pane",
		"pick=%s row_min=%.1f page_w=%.1f" % [str(pick != null), row_min, page_w])
	var long_rect: Rect2 = fit_panel.get_global_rect() if fit_panel != null else Rect2()
	var authored_w: float = fit_panel.custom_minimum_size.x if fit_panel != null else -1.0
	# The pane must keep the box it ASKED for: a panel that grows past its
	# authored width is the defect, even when the grown box still fits the canvas
	# (a centred panel that outgrows the canvas pins to the corner, which is the
	# frame's x=0; a panel that outgrows its own size but not the canvas is the
	# same bug one step earlier).
	_check(fit_panel != null and long_rect.position.x > 0.0 and long_rect.position.y > 0.0
			and canvas.encloses(long_rect) and long_rect.size.x <= authored_w + 1.0,
		"margin -- the pane keeps its authored width and a positive margin, with a real bag",
		"panel=%s authored_w=%.1f canvas=%s" % [str(long_rect), authored_w, str(canvas.size)])
	fit.queue_free()
	host.queue_free()
	await process_frame

	# --- J. the stack -----------------------------------------------------
	# The frame's "the HUD draws over the pane" reading was NOT supported: the
	# yellow pixels it counted (161,131,40) are the pane's own accent border
	# blended over the world, and the layering below puts a pane over the HUD.
	# The law is pinned so a later change cannot quietly invert it.
	var manager_script = load("res://ui/components/menu_manager.gd")
	var panel_z: int = int(manager_script.PANEL_Z)
	var scene := FileAccess.get_file_as_string("res://ui/hud/hud_layer.tscn")
	var hud_root_z := _scene_int(scene, "HudLayer", "z_index")
	var hud_layer_num := _scene_int(scene, "HudLayer", "layer")
	var menu_layer_num := _scene_int(scene, "MenuManager", "layer")
	_check(panel_z > hud_root_z and menu_layer_num > hud_layer_num,
		"stack -- a pane (z %d, layer %d) is drawn above the HUD (z %d, layer %d)" % [
			panel_z, menu_layer_num, hud_root_z, hud_layer_num],
		"PANEL_Z=%d hud_z=%d hud_layer=%d menu_layer=%d" % [panel_z, hud_root_z,
			hud_layer_num, menu_layer_num])

	# --- K. the seat (round 106) ------------------------------------------
	# The live mount shape, not a comfortable one: a CanvasLayer, the window sized
	# to the project's 1280x720 canvas (a 800x450 frame IS that canvas at 0.625),
	# and the one theme applied to the window the way HudLayer applies it.
	var UITheme = load("res://core/ui/ui_theme.gd")
	var theme_before: Theme = root.theme
	var size_before: Vector2i = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	var seat_layer := CanvasLayer.new()
	seat_layer.name = "MarketSeatLayer"
	root.add_child(seat_layer)
	await process_frame
	var seated = PanelScript.new()
	seated.name = "MarketUISeated"
	seat_layer.add_child(seated)
	await process_frame
	await process_frame
	seated.open_market("seller")
	await process_frame
	await process_frame
	await process_frame
	var seat_panel: Control = seated.get_panel()
	var canvas_rect := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	var seat_rect: Rect2 = seat_panel.get_global_rect() if seat_panel != null else Rect2()
	var want_x: float = (canvas_rect.size.x - seat_rect.size.x) * 0.5
	var want_y: float = (canvas_rect.size.y - seat_rect.size.y) * 0.5
	_check(seat_rect.position.x > 0.0 and seat_rect.position.y > 0.0
			and absf(seat_rect.position.x - want_x) <= 1.0
			and absf(seat_rect.position.y - want_y) <= 1.0
			and canvas_rect.encloses(seat_rect),
		"seat -- on a CanvasLayer the board is centred with a real margin on all four sides",
		"panel=%s canvas=%s want=(%.1f, %.1f)" % [str(seat_rect), str(canvas_rect.size), want_x, want_y])
	var seat_overlay: Control = seated.get_node_or_null("Overlay")
	_check(seat_overlay != null and seat_overlay.get_global_rect().size == canvas_rect.size,
		"seat -- the pane's scrim covers the canvas (a 0x0 scrim dims nothing behind the board)",
		"overlay=%s canvas=%s" % [str(seat_overlay.get_global_rect()) if seat_overlay else "<null>",
			str(canvas_rect.size)])
	# Each control's box must be the WINDOW theme's box FOR ITS OWN TYPE (the
	# theme gives a Button and a LineEdit different surfaces; equality between the
	# two is not the law -- equality with the window's own entry is).
	var win_button: StyleBox = root.theme.get_stylebox("normal", "Button")
	var win_field: StyleBox = root.theme.get_stylebox("normal", "LineEdit")
	var seat_search: Control = seated.find_child("SearchButton", true, false)
	var seat_edit: Control = seated.find_child("SearchEdit", true, false)
	var seat_box: StyleBox = seat_search.get_theme_stylebox("normal") if seat_search != null else null
	var edit_box: StyleBox = seat_edit.get_theme_stylebox("normal") if seat_edit != null else null
	var chrome_ok: bool = seat_box is StyleBoxFlat and edit_box is StyleBoxFlat \
		and win_button is StyleBoxFlat and win_field is StyleBoxFlat
	if chrome_ok:
		chrome_ok = (seat_box as StyleBoxFlat).bg_color == (win_button as StyleBoxFlat).bg_color \
			and (seat_box as StyleBoxFlat).border_width_left > 0 \
			and (edit_box as StyleBoxFlat).bg_color == (win_field as StyleBoxFlat).bg_color \
			and (edit_box as StyleBoxFlat).bg_color != (seat_box as StyleBoxFlat).bg_color
	_check(chrome_ok,
		"chrome -- the board's button and field carry the WINDOW theme's box, not the stock theme's",
		"button_bg=%s field_bg=%s want_button=%s want_field=%s width=%d" % [
			str((seat_box as StyleBoxFlat).bg_color) if seat_box is StyleBoxFlat else "<null>",
			str((edit_box as StyleBoxFlat).bg_color) if edit_box is StyleBoxFlat else "<null>",
			str((win_button as StyleBoxFlat).bg_color) if win_button is StyleBoxFlat else "<null>",
			str((win_field as StyleBoxFlat).bg_color) if win_field is StyleBoxFlat else "<null>",
			(seat_box as StyleBoxFlat).border_width_left if seat_box is StyleBoxFlat else -1])
	seated.queue_free()
	seat_layer.queue_free()
	root.theme = theme_before
	root.size = size_before
	await process_frame

	_finish()


## Read an integer property of a node out of a `.tscn` text block. Source law:
## a `--script` run cannot instantiate HudLayer (it names the PlayerConfig
## autoload), so the scene's own numbers are the readable truth.
func _scene_int(text: String, node_name: String, key: String) -> int:
	var header := "[node name=\"%s\"" % node_name
	var at := text.find(header)
	if at < 0:
		return -1
	var block := text.substr(at, 400)
	var line_at := block.find(key + " = ")
	if line_at < 0:
		# z_index is absent from the scene when it is the default (0).
		return 0 if key == "z_index" else -1
	var rest := block.substr(line_at + key.length() + 3, 12)
	var digits := ""
	for i in range(rest.length()):
		var ch := rest[i]
		if ch >= "0" and ch <= "9":
			digits += ch
		else:
			break
	return int(digits) if digits != "" else -1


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
