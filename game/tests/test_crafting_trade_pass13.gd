## test_crafting_trade_pass13.gd - AAA UI pass 13 gates for the crafting and
## trade boards: the Workbench, the Smithy, the Market board and the Bank.
##
## What is pinned, each fail-first on the tree that shipped it:
##
##   1 THE MARKET'S CONTROLS DREW UNDER THE FINGER FLOOR. Search, List it,
##     Collect, Buy, Take down, the search field and the two spin boxes were
##     31 px tall at 1280x720 against the 44 px tap floor, and nothing re-read
##     the live floor on a resize. They take the live floor now (PANEL_H grew
##     from 560 to 600 so the empty board still fits without a scrollbar).
##   2 THE SMITHY'S FORGE PICKERS WERE 23 PX TALL. Target, Sacrifice and Ore
##     had no minimum height and no focus ring; they take the live floor and
##     the shared focus style. A disabled picker, Repair All and Forge now
##     carry the gate reason in their spoken description too, and the forge
##     answer is a polite live region.
##   3 THE SMITHY'S DISCOUNT BADGE LIED. It was a fixed "10% OFF!" built once
##     at setup; it now reads the repair pricing record and the live preview:
##     "10% OFF 5+ items" in muted ink until the threshold is met, then
##     "10% OFF applied" in the success ink, and nothing when no offer is made.
##   4 THE MARKET KEPT A STALE SPOKEN REASON. Disabling List it or Collect
##     wrote the reason into the description, and re-enabling left the old
##     reason there. Enabled buttons get their action sentence back.
##   5 THE MARKET'S EMPTY CARDS USED AUTOWRAP. A fresh autowrap Label is 0
##     wide and reports a huge minimum height; the cards clip one line with
##     an ellipsis, as the smithy and workbench cards do. A rule now separates
##     "Your listings" from the sell form.
##   6 THE BANK HAD A NAMELESS, UNEXPLAINED EXPAND CHIP AND A DEAD WITHDRAW
##     GATE. Expand is named, described, on the tap floor and refreshed on
##     resize; Withdraw says why it is disabled on hover and to a reader; the
##     status line is a polite live region; the Guild tab says why it is shut;
##     the guild and account empty states carry the next step.
##   7 THE WORKBENCH BAKED ITS BOOT FLOOR AND ITS DISABLED CRAFT READ READY.
##     Close and the Craft buttons re-read the live floor on open and resize;
##     a gated Craft leads its spoken description with the missing-bill reason;
##     recipe names take the label radius of the type scale, and the buttons
##     carry the shared focus ring.
##
## Run: godot --headless --path game --script res://tests/test_crafting_trade_pass13.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const RepairBalanceData := preload("res://core/schemas/repair_balance_data.gd")
const RecipeData := preload("res://core/schemas/recipe_data.gd")
const InventoryComponent := preload("res://core/components/inventory_component.gd")
const WorkbenchUI := preload("res://ui/components/workbench_ui.gd")
const BlacksmithUI := preload("res://ui/components/blacksmith_ui.gd")
const MarketUI := preload("res://ui/components/market_ui.gd")
const BankUI := preload("res://ui/components/bank_ui.gd")
const QuantityStepper := preload("res://ui/components/quantity_stepper.gd")

const STALE_FLOOR: float = 112.6
const FITTING_PATH: String = "res://data/items/item_brass_fitting.tres"
const BENCH_PID: String = "p13_bench_crafter"
const SMITH_PID: String = "p13_smith_probe"
const BUYER_PID: String = "p13_market_buyer"
const SELLER_PID: String = "p13_market_seller"
const BANK_PID: String = "p13_bank_probe"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("CRAFTING_TRADE_PASS13: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _desc(ctrl: Control) -> String:
	if ctrl != null and "accessibility_description" in ctrl:
		return str(ctrl.get("accessibility_description"))
	return ""


func _name_of(ctrl: Control) -> String:
	if ctrl != null and "accessibility_name" in ctrl:
		return str(ctrl.get("accessibility_name"))
	return ""


func _non_ascii(text: String) -> int:
	var n := 0
	for i in range(text.length()):
		var c := text.unicode_at(i)
		if c > 126 or (c < 32 and c != 9 and c != 10):
			n += 1
	return n


func _find_bench_row(panel: Node, title: String) -> PanelContainer:
	var list: VBoxContainer = panel.get("_recipe_list")
	if list == null:
		return null
	for child in list.get_children():
		if child.is_queued_for_deletion():
			continue
		var name_lbl := child.find_child("ItemName", true, false) as Label
		if name_lbl != null and name_lbl.text == title:
			return child as PanelContainer
	return null


func _register_bag(inv_svc: Node, pid: String, gold: int, items: Array) -> InventoryComponent:
	var bag := InventoryComponent.new()
	bag.name = "Pass13Bag_%s" % pid
	bag.set_owner_id(pid)
	bag.set_gold(gold)
	for entry in items:
		var item = load(str(entry[0])).duplicate()
		if bool(entry[2]):
			item.soulbound = true
		bag.add_item(item, int(entry[1]))
	root.add_child(bag)
	inv_svc.register_inventory(pid, bag)
	return bag


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_leg_sources()
	await _leg_workbench()
	await _leg_blacksmith()
	await _leg_market()
	await _leg_bank()


## --- 0. the four files stay ASCII only --------------------------------------
func _leg_sources() -> void:
	for path in ["res://ui/components/workbench_ui.gd", "res://ui/components/blacksmith_ui.gd",
			"res://ui/components/market_ui.gd", "res://ui/components/bank_ui.gd"]:
		var src := FileAccess.get_file_as_string(path)
		_check("source %s is ASCII only" % path.get_file(), not src.is_empty() and _non_ascii(src) == 0,
			"non-ascii=%d" % _non_ascii(src))


## --- 1 + 7. the Workbench ---------------------------------------------------
func _leg_workbench() -> void:
	var inv_svc := root.get_node_or_null("InventoryService")
	var cs := root.get_node_or_null("CraftingService")
	_check("workbench: the crafting and purse services mount", inv_svc != null and cs != null)
	if inv_svc == null or cs == null:
		return
	var floor_h: float = maxf(44.0, UIStyles.tap_floor())
	var CrafterBody = load("res://tests/support/crafter_body.gd")
	CrafterBody.spawn(root, BENCH_PID, 5)
	var layer := CanvasLayer.new()
	layer.name = "Pass13BenchLayer"
	root.add_child(layer)
	var panel: WorkbenchUI = WorkbenchUI.new()
	panel.name = "Pass13Workbench"
	layer.add_child(panel)
	await _frames(2)
	var bag := InventoryComponent.new()
	bag.name = "Pass13BenchBag"
	bag.set_owner_id(BENCH_PID)
	root.add_child(bag)
	inv_svc.register_inventory(BENCH_PID, bag)
	await _frames(1)
	panel.set_inventory(bag)
	panel.open_for_player(BENCH_PID, RecipeData.Station.WORKBENCH)
	await _frames(5)

	var kite_row := _find_bench_row(panel, "Sew a Weaver's Kite")
	_check("workbench: the kite recipe row draws", kite_row != null)
	if kite_row == null:
		panel.queue_free()
		layer.queue_free()
		bag.queue_free()
		await _frames(2)
		return
	var name_lbl := kite_row.find_child("ItemName", true, false) as Label
	_check("workbench: a recipe name takes the label rung of the type scale",
		name_lbl != null and name_lbl.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"size=%d want=%d" % [name_lbl.get_theme_font_size("font_size") if name_lbl != null else -1,
			UIStyles.font_rung("label")])
	var craft_btn := kite_row.find_child("Craft", true, false) as Button
	var reason_bill: String = str(WorkbenchUI.REASON_TEXT.get("missing_inputs", ""))
	_check("workbench: the Craft button is drawn", craft_btn != null)
	if craft_btn != null:
		_check("workbench: a gated Craft leads its spoken description with the missing-bill reason",
			craft_btn.disabled and _desc(craft_btn).begins_with(reason_bill)
				and _desc(craft_btn).contains(WorkbenchUI.CRAFT_DESC),
			"desc='%s'" % _desc(craft_btn))
		_check("workbench: the Craft button carries the shared focus ring",
			craft_btn.focus_mode == Control.FOCUS_ALL
				and craft_btn.has_theme_stylebox_override("focus"))
	var close_btn := panel.find_child("CloseFooterButton", true, false) as Button
	_check("workbench: the footer Close carries the shared focus ring",
		close_btn != null and close_btn.has_theme_stylebox_override("focus"))
	var actions := panel.find_child("Actions", true, false) as Control
	var vp: Viewport = panel.get_viewport()
	_check("workbench: the bench listens for the window resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(panel, "_refresh_floor_sizes")))
	_check("workbench: Close, Actions and Craft draw at the live tap floor",
		close_btn != null and actions != null and craft_btn != null
			and close_btn.size.y >= floor_h - 0.5 and actions.size.y >= floor_h - 0.5
			and craft_btn.size.y >= floor_h - 0.5,
		"close=%.1f actions=%.1f craft=%.1f floor=%.1f" % [
			close_btn.size.y if close_btn != null else -1.0,
			actions.size.y if actions != null else -1.0,
			craft_btn.size.y if craft_btn != null else -1.0, floor_h])
	# A stale portrait floor returns to the live one on the resize/open pass.
	if close_btn != null:
		close_btn.custom_minimum_size.y = STALE_FLOOR
	if actions != null:
		actions.custom_minimum_size.y = STALE_FLOOR
	if craft_btn != null:
		craft_btn.custom_minimum_size.y = STALE_FLOOR
	panel._refresh_floor_sizes()
	_check("workbench: a stale 113 px floor returns to the live floor",
		close_btn != null and actions != null and craft_btn != null
			and absf(close_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(actions.custom_minimum_size.y - floor_h) <= 0.5
			and absf(craft_btn.custom_minimum_size.y - floor_h) <= 0.5,
		"close=%.1f actions=%.1f craft=%.1f want=%.1f" % [
			close_btn.custom_minimum_size.y if close_btn != null else -1.0,
			actions.custom_minimum_size.y if actions != null else -1.0,
			craft_btn.custom_minimum_size.y if craft_btn != null else -1.0, floor_h])

	panel.queue_free()
	layer.queue_free()
	bag.queue_free()
	await _frames(2)


## --- 2 + 3. the Smithy ------------------------------------------------------
func _leg_blacksmith() -> void:
	var floor_h: float = maxf(44.0, UIStyles.tap_floor())
	var ds := root.get_node_or_null("DataService")
	_check("smithy: DataService and BlacksmithService mount",
		ds != null and root.get_node_or_null("BlacksmithService") != null)
	if ds == null:
		return
	var layer := CanvasLayer.new()
	layer.name = "Pass13SmithLayer"
	root.add_child(layer)
	var panel: BlacksmithUI = BlacksmithUI.new()
	panel.name = "Pass13Smith"
	layer.add_child(panel)
	await _frames(2)
	var bag := InventoryComponent.new()
	bag.name = "Pass13SmithBag"
	root.add_child(bag)
	panel.set_inventory(bag)
	panel.open_for_player(SMITH_PID)
	await _frames(4)

	var repair_btn: Button = panel.get("_repair_btn")
	var close_btn: Button = panel.get("_close_btn")
	var forge_btn: Button = panel.get("_forge_btn")
	var target_pick: OptionButton = panel.get("_target_pick")
	var sacrifice_pick: OptionButton = panel.get("_sacrifice_pick")
	var ore_pick: OptionButton = panel.get("_ore_pick")
	var hint: Label = panel.get("_forge_hint")
	var answer_lbl: Label = panel.get("_forge_answer")
	var badge: Label = panel.get("_discount_badge")
	_check("smithy: the buttons, forge pickers, hint, answer and badge draw",
		repair_btn != null and close_btn != null and forge_btn != null
			and target_pick != null and sacrifice_pick != null and ore_pick != null
			and hint != null and answer_lbl != null and badge != null)
	if repair_btn == null or target_pick == null or ore_pick == null or badge == null:
		panel.queue_free()
		layer.queue_free()
		bag.queue_free()
		await _frames(2)
		return

	# --- the forge pickers take the tap floor and the focus ring ------------
	for pick in [target_pick, sacrifice_pick, ore_pick]:
		var p := pick as OptionButton
		_check("smithy: %s is a tap target at the live floor" % String(p.name),
			p.custom_minimum_size.y >= floor_h - 0.01 and p.size.y >= floor_h - 0.5,
			"min=%.1f drawn=%.1f floor=%.1f" % [p.custom_minimum_size.y, p.size.y, floor_h])
		_check("smithy: %s is focusable with the shared focus ring" % String(p.name),
			p.focus_mode == Control.FOCUS_ALL and p.has_theme_stylebox_override("focus"))

	# --- every disabled verb says WHY, on hover and to a reader -------------
	var empty_reason: String = hint.text
	_check("smithy: an empty bag names everything the forge lacks",
		empty_reason == "No weapon, armor or ore in your bag.", empty_reason)
	_check("smithy: every disabled picker reads the gate reason as its description",
		_desc(target_pick) == empty_reason and _desc(sacrifice_pick) == empty_reason
			and _desc(ore_pick) == empty_reason,
		"%s / %s / %s" % [_desc(target_pick), _desc(sacrifice_pick), _desc(ore_pick)])
	_check("smithy: a disabled Forge reads the gate reason",
		forge_btn != null and forge_btn.disabled and _desc(forge_btn) == empty_reason,
		_desc(forge_btn))
	_check("smithy: a disabled Repair All reads the empty-list reason",
		repair_btn.disabled and _desc(repair_btn) == "Nothing needs repair right now.",
		_desc(repair_btn))
	_check("smithy: the forge answer is a polite live region",
		int(answer_lbl.get("accessibility_live")) == UIStyles.LIVE_POLITE,
		str(answer_lbl.get("accessibility_live")))

	# --- the bulk-discount badge follows the pricing record and the preview --
	var record = RepairBalanceData.current()
	_check("smithy: the repair pricing record is installed", record != null)
	if record != null:
		var pct: int = int(round(float(record.bulk_discount) * 100.0))
		var need: int = int(record.bulk_threshold)
		_check("smithy: an unmet bulk offer reads as the real threshold, never a flat 10%% OFF!",
			badge.text == "%d%% OFF %d+ items" % [pct, need] and badge.visible
				and badge.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"text='%s' offer=%d%% at %d" % [badge.text, pct, need])
		panel._update_discount_badge({"discount_applied": true})
		_check("smithy: a met bulk offer says it applied in the success ink",
			badge.text == "%d%% OFF applied" % pct
				and badge.get_theme_color("font_color") == UIStyles.COLORS.success,
			badge.text)
		panel._offers_discount = false
		panel._update_discount_badge({})
		_check("smithy: a smithy that offers no discount shows no badge",
			not badge.visible and badge.text == "", "visible=%s text='%s'" % [str(badge.visible), badge.text])
		panel._offers_discount = true
		panel._update_discount_badge({})

	# --- real stock restores the enabled sentences and gates what is missing -
	var sword = ds.get_item("wep_iron_sword") if ds.has_method("get_item") else null
	var ore_item = ds.get_item("res_iron_ore") if ds.has_method("get_item") else null
	_check("smithy: the probe sword and ore templates resolve", sword != null and ore_item != null)
	if sword != null and ore_item != null:
		bag.add_item(sword.duplicate(), 1)
		bag.add_item(ore_item.duplicate(), 1)
		panel.set_inventory(bag)
		await _frames(3)
		_check("smithy: an enabled picker restores its own action sentence",
			_desc(target_pick) == str(BlacksmithUI.PICKER_DESC["ForgeTarget"])
				and _desc(sacrifice_pick) == str(BlacksmithUI.PICKER_DESC["ForgeSacrifice"])
				and _desc(ore_pick) == str(BlacksmithUI.PICKER_DESC["ForgeOre"]),
			"%s / %s" % [_desc(target_pick), _desc(ore_pick)])
		_check("smithy: an enabled Forge restores its action sentence and empty tooltip",
			forge_btn != null and not forge_btn.disabled and forge_btn.tooltip_text == ""
				and _desc(forge_btn) == BlacksmithUI.FORGE_BTN_DESC,
			"disabled=%s tip='%s' desc='%s'" % [str(forge_btn.disabled) if forge_btn != null else "?",
				forge_btn.tooltip_text if forge_btn != null else "-", _desc(forge_btn)])

		var gear_only := InventoryComponent.new()
		gear_only.name = "Pass13SmithGearOnly"
		root.add_child(gear_only)
		gear_only.add_item(sword.duplicate(), 1)
		panel.set_inventory(gear_only)
		await _frames(2)
		_check("smithy: gear without ore reads the ore gate on the shut picker only",
			_desc(ore_pick) == "No ore in your bag."
				and _desc(target_pick) == str(BlacksmithUI.PICKER_DESC["ForgeTarget"])
				and ore_pick.disabled and not target_pick.disabled,
			"ore='%s' target='%s'" % [_desc(ore_pick), _desc(target_pick)])
		gear_only.queue_free()
		await _frames(1)

	# --- the live tap floor returns on resize --------------------------------
	var actions := panel.find_child("Actions", true, false) as Control
	var vp: Viewport = panel.get_viewport()
	_check("smithy: the smithy listens for the window resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(panel, "_refresh_floor_sizes")))
	for btn in [repair_btn, close_btn, forge_btn]:
		if btn != null:
			btn.custom_minimum_size.y = STALE_FLOOR
	if actions != null:
		actions.custom_minimum_size.y = STALE_FLOOR
	for pick in [target_pick, sacrifice_pick, ore_pick]:
		pick.custom_minimum_size.y = STALE_FLOOR
	panel._refresh_floor_sizes()
	_check("smithy: a stale 113 px floor returns to the live floor on every button and picker",
		repair_btn != null and close_btn != null and forge_btn != null and actions != null
			and absf(repair_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(close_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(forge_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(actions.custom_minimum_size.y - floor_h) <= 0.5
			and absf(target_pick.custom_minimum_size.y - floor_h) <= 0.5
			and absf(sacrifice_pick.custom_minimum_size.y - floor_h) <= 0.5
			and absf(ore_pick.custom_minimum_size.y - floor_h) <= 0.5,
		"pick=%.1f want=%.1f" % [target_pick.custom_minimum_size.y, floor_h])

	panel.close()
	panel.queue_free()
	layer.queue_free()
	bag.queue_free()
	await _frames(2)


## --- 4 + 5. the Market board ------------------------------------------------
func _leg_market() -> void:
	var mkt := root.get_node_or_null("MarketService")
	var inv_svc := root.get_node_or_null("InventoryService")
	_check("market: the market and purse services mount", mkt != null and inv_svc != null)
	if mkt == null or inv_svc == null:
		return
	mkt.reset_for_test()
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	_register_bag(inv_svc, BUYER_PID, 100, [])
	_register_bag(inv_svc, SELLER_PID, 100, [[FITTING_PATH, 2, false]])
	var layer := CanvasLayer.new()
	layer.name = "Pass13MarketLayer"
	root.add_child(layer)
	var panel: MarketUI = MarketUI.new()
	panel.name = "Pass13Market"
	layer.add_child(panel)
	await _frames(2)
	panel.open_market(BUYER_PID)
	await _frames(4)

	var search_btn := panel.find_child("SearchButton", true, false) as Button
	var search_edit := panel.find_child("SearchEdit", true, false) as LineEdit
	var list_btn := panel.find_child("ListButton", true, false) as Button
	var collect_btn := panel.find_child("CollectButton", true, false) as Button
	var qty_spin := panel.find_child("QtyStepper", true, false) as QuantityStepper
	var price_spin := panel.find_child("PriceStepper", true, false) as QuantityStepper
	var status := panel.find_child("MarketStatus", true, false) as Label
	_check("market: the search, sell and collect controls draw",
		search_btn != null and search_edit != null and list_btn != null and collect_btn != null
			and qty_spin != null and price_spin != null and status != null)
	if search_btn == null or list_btn == null or collect_btn == null or status == null:
		panel.queue_free()
		layer.queue_free()
		await _frames(2)
		return

	# --- every control takes the live tap floor ------------------------------
	_check("market: Search, List it, Collect, the search field and both spins draw at the tap floor",
		search_btn.size.y >= floor_h - 0.5 and list_btn.size.y >= floor_h - 0.5
			and collect_btn.size.y >= floor_h - 0.5 and search_edit != null and search_edit.size.y >= floor_h - 0.5
			and qty_spin != null and qty_spin.size.y >= floor_h - 0.5
			and price_spin != null and price_spin.size.y >= floor_h - 0.5,
		"search=%.1f list=%.1f collect=%.1f edit=%.1f qty=%.1f price=%.1f floor=%.1f" % [
			search_btn.size.y, list_btn.size.y, collect_btn.size.y,
			search_edit.size.y if search_edit != null else -1.0,
			qty_spin.size.y if qty_spin != null else -1.0,
			price_spin.size.y if price_spin != null else -1.0, floor_h])

	# --- the empty board still fits the taller controls without a scrollbar ---
	var body := panel.find_child("MarketBody", true, false) as Control
	var proceeds := panel.find_child("ProceedsRow", true, false) as Control
	var pane := panel.get_panel() as Control
	_check("market: the empty board shows the gate hint and proceeds row with no scrollbar",
		body != null and proceeds != null and pane != null
			and body.get_global_rect().encloses(proceeds.get_global_rect())
			and Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(pane.get_global_rect()),
		"body=%s proceeds=%s pane=%s" % [
			str(body.get_global_rect()) if body != null else "<null>",
			str(proceeds.get_global_rect()) if proceeds != null else "<null>",
			str(pane.get_global_rect()) if pane != null else "<null>"])

	# --- the empty cards clip one line, never autowrap -----------------------
	var empty_card := panel.find_child("ResultsEmpty", true, false) as PanelContainer
	var card_ok := false
	var card_detail := "no card"
	if empty_card != null and empty_card.get_child_count() > 0:
		var box := empty_card.get_child(0)
		if box != null and box.get_child_count() >= 2:
			var title_lbl := box.get_child(0) as Label
			var hint_lbl := box.get_child(1) as Label
			card_ok = (title_lbl != null and hint_lbl != null
				and title_lbl.clip_text and hint_lbl.clip_text
				and title_lbl.autowrap_mode == TextServer.AUTOWRAP_OFF
				and hint_lbl.autowrap_mode == TextServer.AUTOWRAP_OFF
				and title_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)
			card_detail = "title_clip=%s hint_clip=%s wrap=%d/%d" % [
				str(title_lbl.clip_text) if title_lbl != null else "?",
				str(hint_lbl.clip_text) if hint_lbl != null else "?",
				title_lbl.autowrap_mode if title_lbl != null else -1,
				hint_lbl.autowrap_mode if hint_lbl != null else -1]
	_check("market: empty cards clip one line with an ellipsis instead of autowrapping", card_ok, card_detail)

	# --- the listings section gets its own rule -----------------------------
	var rule := panel.find_child("MineRule", true, false) as Node
	var mine_head := panel.find_child("MineHead", true, false) as Node
	_check("market: a rule separates Your listings from the sell form",
		rule is HSeparator and mine_head != null and rule.get_index() < mine_head.get_index(),
		"rule=%s index=%d head=%d" % [str(rule), rule.get_index() if rule != null else -1,
			mine_head.get_index() if mine_head != null else -1])

	# --- the status line is named and a polite live region ------------------
	_check("market: the status line is a named polite live region",
		int(status.get("accessibility_live")) == UIStyles.LIVE_POLITE
			and _name_of(status) == "Market status" and _desc(status) != "",
		"name='%s' live=%s" % [_name_of(status), str(status.get("accessibility_live"))])
	_check("market: the steppers describe what they count",
		_desc(qty_spin) == "How many of the picked item you are offering."
			and _desc(price_spin) == "Price in gold for the whole listing.",
		"%s / %s" % [_desc(qty_spin), _desc(price_spin)])

	# --- the disabled gates read their reason --------------------------------
	_check("market: an empty bag disables List it with its reason in the description",
		list_btn.disabled and _desc(list_btn) == MarketUI.SELL_EMPTY_REASON,
		"desc='%s'" % _desc(list_btn))
	_check("market: no proceeds disables Collect with its reason in the description",
		collect_btn.disabled and _desc(collect_btn) == MarketUI.COLLECT_EMPTY_REASON,
		"desc='%s'" % _desc(collect_btn))

	# --- a stale floor returns on resize -------------------------------------
	var vp: Viewport = panel.get_viewport()
	_check("market: the board listens for the window resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(panel, "_refresh_floor_sizes")))
	search_btn.custom_minimum_size.y = STALE_FLOOR
	list_btn.custom_minimum_size.y = STALE_FLOOR
	collect_btn.custom_minimum_size.y = STALE_FLOOR
	if search_edit != null:
		search_edit.custom_minimum_size.y = STALE_FLOOR
	if qty_spin != null:
		qty_spin.custom_minimum_size.y = STALE_FLOOR
	panel._refresh_floor_sizes()
	_check("market: a stale 113 px floor returns to the live floor on every control",
		absf(search_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(list_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(collect_btn.custom_minimum_size.y - floor_h) <= 0.5
			and search_edit != null and absf(search_edit.custom_minimum_size.y - floor_h) <= 0.5
			and qty_spin != null and absf(qty_spin.custom_minimum_size.y - floor_h) <= 0.5,
		"list=%.1f edit=%.1f qty=%.1f want=%.1f" % [
			list_btn.custom_minimum_size.y,
			search_edit.custom_minimum_size.y if search_edit != null else -1.0,
			qty_spin.custom_minimum_size.y if qty_spin != null else -1.0, floor_h])

	# --- a real sale: enabled buttons restore their action sentences ---------
	var posted: Dictionary = mkt.post(SELLER_PID, "item_brass_fitting", 1, 10)
	var post_id := str(posted.get("post_id", ""))
	# A second listing stays open so the Buy and Take down row buttons are
	# drawn after the first one is bought (buy takes the whole post).
	var kept: Dictionary = mkt.post(SELLER_PID, "item_brass_fitting", 1, 15)
	_check("market: the seller can post two listings through the service",
		bool(posted.get("ok", false)) and post_id != "" and bool(kept.get("ok", false)),
		"%s / %s" % [str(posted), str(kept)])
	if bool(posted.get("ok", false)) and bool(kept.get("ok", false)):
		var bought: Dictionary = mkt.buy(BUYER_PID, post_id)
		_check("market: the buyer buys the first listing through the service", bool(bought.get("ok", false)), str(bought))
		panel.refresh()
		await _frames(3)
		_check("market: an enabled List it gets its action sentence back, not the stale reason",
			not list_btn.disabled and list_btn.tooltip_text == ""
				and _desc(list_btn) == MarketUI.LIST_READY_DESC,
			"disabled=%s tip='%s' desc='%s'" % [str(list_btn.disabled), list_btn.tooltip_text, _desc(list_btn)])
		_check("market: Collect keeps its disabled reason after the refresh",
			collect_btn.disabled and _desc(collect_btn) == MarketUI.COLLECT_EMPTY_REASON,
			"disabled=%s desc='%s'" % [str(collect_btn.disabled), _desc(collect_btn)])
		var buy_btn: Button = null
		for child in panel.find_children("Buy_*", "Button", true, false):
			buy_btn = child as Button
			break
		_check("market: a Buy row button draws at the live tap floor",
			buy_btn != null and buy_btn.size.y >= floor_h - 0.5,
			"size=%.1f floor=%.1f" % [buy_btn.size.y if buy_btn != null else -1.0, floor_h])
		# As the seller: the bag is empty again, proceeds are waiting, and the
		# Take down button on the remaining listing is a tap target too.
		panel.open_market(SELLER_PID)
		await _frames(3)
		_check("market: the seller's empty bag puts the stale reason back on the disabled List it",
			list_btn.disabled and _desc(list_btn) == MarketUI.SELL_EMPTY_REASON,
			"disabled=%s desc='%s'" % [str(list_btn.disabled), _desc(list_btn)])
		_check("market: a seller with proceeds gets Collect live, with its action sentence and no tooltip",
			not collect_btn.disabled and collect_btn.tooltip_text == ""
				and _desc(collect_btn) == MarketUI.COLLECT_READY_DESC,
			"disabled=%s tip='%s' desc='%s'" % [str(collect_btn.disabled), collect_btn.tooltip_text, _desc(collect_btn)])
		var cancel_btn: Button = null
		for child in panel.find_children("Cancel_*", "Button", true, false):
			cancel_btn = child as Button
			break
		_check("market: a Take down row button draws at the live tap floor",
			cancel_btn != null and cancel_btn.size.y >= floor_h - 0.5,
			"size=%.1f floor=%.1f" % [cancel_btn.size.y if cancel_btn != null else -1.0, floor_h])

	panel.queue_free()
	layer.queue_free()
	await _frames(2)
	mkt.reset_for_test()


## --- 6. the Bank ------------------------------------------------------------
func _leg_bank() -> void:
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var panel: BankUI = BankUI.new()
	panel.name = "Pass13Bank"
	root.add_child(panel)
	await _frames(2)
	panel.open(BANK_PID)
	await _frames(2)
	panel._vault_data = {"size": 100, "gold": 25, "slots": [
		{},
		{"id": "item_probe_sword", "quantity": 2, "data": {"name": "Iron Sword"}},
	]}
	panel._populate_grid()
	panel._update_gold_display()
	panel._update_slot_display()
	await _frames(2)

	var expand_btn := panel.find_child("ExpandButton", true, false) as Button
	_check("bank: the Expand chip is named and described for a reader",
		expand_btn != null and _name_of(expand_btn) == "Expand vault"
			and _desc(expand_btn) == BankUI.EXPAND_DESC and expand_btn.tooltip_text == BankUI.EXPAND_DESC,
		"name='%s' desc='%s' tip='%s'" % [_name_of(expand_btn),
			_desc(expand_btn) if expand_btn != null else "-",
			expand_btn.tooltip_text if expand_btn != null else "-"])
	_check("bank: the Expand chip draws at the live tap floor",
		expand_btn != null and expand_btn.custom_minimum_size.y >= floor_h - 0.01
			and expand_btn.size.y >= floor_h - 0.5,
		"min=%.1f drawn=%.1f floor=%.1f" % [
			expand_btn.custom_minimum_size.y if expand_btn != null else -1.0,
			expand_btn.size.y if expand_btn != null else -1.0, floor_h])

	var deposit_btn: Button = panel.get("_deposit_btn")
	var withdraw_btn: Button = panel.get("_withdraw_btn")
	_check("bank: Deposit is named and described for a reader",
		deposit_btn != null and _name_of(deposit_btn) == "Deposit"
			and _desc(deposit_btn) == BankUI.DEPOSIT_DESC,
		"desc='%s'" % _desc(deposit_btn))
	_check("bank: a disabled Withdraw says WHY on hover and to a reader",
		withdraw_btn != null and withdraw_btn.disabled
			and withdraw_btn.tooltip_text == BankUI.WITHDRAW_GATE_REASON
			and _desc(withdraw_btn) == BankUI.WITHDRAW_GATE_REASON,
		"disabled=%s tip='%s' desc='%s'" % [str(withdraw_btn.disabled) if withdraw_btn != null else "?",
			withdraw_btn.tooltip_text if withdraw_btn != null else "-", _desc(withdraw_btn)])
	panel._on_slot_clicked(1)
	await _frames(1)
	_check("bank: picking a filled slot enables Withdraw and restores its action sentence",
		withdraw_btn != null and not withdraw_btn.disabled and withdraw_btn.tooltip_text == ""
			and _desc(withdraw_btn) == BankUI.WITHDRAW_DESC,
		"disabled=%s tip='%s' desc='%s'" % [str(withdraw_btn.disabled) if withdraw_btn != null else "?",
			withdraw_btn.tooltip_text if withdraw_btn != null else "-", _desc(withdraw_btn)])

	var status: Label = panel.get("_status_label")
	_check("bank: the status line is a named polite live region",
		status != null and int(status.get("accessibility_live")) == UIStyles.LIVE_POLITE
			and _name_of(status) == "Vault status" and _desc(status) != "",
		"name='%s' live=%s" % [_name_of(status), str(status.get("accessibility_live")) if status != null else "-"])

	# --- the guild tab says why it is shut, and empty states carry the step --
	panel._update_tabs(int(BankUI.VaultTab.PERSONAL))
	await _frames(1)
	var guild_tab: Button = panel.get("_tab_buttons")[1] if (panel.get("_tab_buttons") as Array).size() > 1 else null
	var can_guild: bool = bool(panel._can_access_guild_vault())
	_check("bank: the guild vault is shut without a guild and says why",
		not can_guild and guild_tab != null and guild_tab.disabled
			and guild_tab.tooltip_text == BankUI.GUILD_TAB_REASON
			and _desc(guild_tab) == BankUI.GUILD_TAB_REASON,
		"can_guild=%s disabled=%s tip='%s'" % [str(can_guild),
			str(guild_tab.disabled) if guild_tab != null else "-",
			guild_tab.tooltip_text if guild_tab != null else "-"])
	panel._current_tab = BankUI.VaultTab.GUILD
	var guild_empty: String = panel._empty_vault_text()
	panel._current_tab = BankUI.VaultTab.ACCOUNT
	var account_empty: String = panel._empty_vault_text()
	panel._current_tab = BankUI.VaultTab.PERSONAL
	_check("bank: the guild and account empty states name the next step",
		guild_empty.contains("Use Deposit to store items from your bag.")
			and account_empty.contains("Use Deposit to store items from your bag."),
		"%s / %s" % [guild_empty, account_empty])

	# --- the live floor returns on resize ------------------------------------
	panel._refresh_floor_sizes()
	var actions := panel.find_child("Actions", true, false) as HBoxContainer
	var tab_bar := panel.find_child("TabBar", true, false) as HBoxContainer
	var vp: Viewport = panel.get_viewport()
	_check("bank: the bank listens for the window resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(panel, "_on_viewport_resized")))
	if expand_btn != null:
		expand_btn.custom_minimum_size.y = STALE_FLOOR
	if deposit_btn != null:
		deposit_btn.custom_minimum_size.y = STALE_FLOOR
	if withdraw_btn != null:
		withdraw_btn.custom_minimum_size.y = STALE_FLOOR
	if actions != null:
		actions.custom_minimum_size.y = STALE_FLOOR
	if tab_bar != null:
		tab_bar.custom_minimum_size.y = STALE_FLOOR
	panel._refresh_floor_sizes()
	_check("bank: a stale 113 px floor returns to the live floor on Expand, actions and tabs",
		expand_btn != null and deposit_btn != null and withdraw_btn != null
			and actions != null and tab_bar != null
			and absf(expand_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(deposit_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(withdraw_btn.custom_minimum_size.y - floor_h) <= 0.5
			and absf(actions.custom_minimum_size.y - floor_h) <= 0.5
			and absf(tab_bar.custom_minimum_size.y - floor_h) <= 0.5,
		"expand=%.1f deposit=%.1f withdraw=%.1f actions=%.1f tabs=%.1f want=%.1f" % [
			expand_btn.custom_minimum_size.y if expand_btn != null else -1.0,
			deposit_btn.custom_minimum_size.y if deposit_btn != null else -1.0,
			withdraw_btn.custom_minimum_size.y if withdraw_btn != null else -1.0,
			actions.custom_minimum_size.y if actions != null else -1.0,
			tab_bar.custom_minimum_size.y if tab_bar != null else -1.0, floor_h])

	panel.close()
	panel.queue_free()
	await _frames(2)
