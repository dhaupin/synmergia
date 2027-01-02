## test_shop_pane.gd - the vendor pane's seat, its tap targets and its rows.
##
## A fresh 800x450 frame (round 109) of the real vendor pane proved three
## things this gate pins on the built panel, not on a picture:
##
##   A. THE BOARD HAS A RECT AND A MARGIN. It was a bare Control whose Panel
##      centred on 0x0, so the frame read the content CLIPPED at the left edge:
##      the subtitle drew as `TARTER PLAINS` (the S off-screen), prices as
##      `749`, and the first item column was sliced. Every content child must
##      now lie INSIDE the board, and the board inside the frame.
##   B. EVERY TAP TARGET TAKES THE FLOOR. The frame read 35 px cells, 25 px
##      tabs and a 24 px footer; the floor is `UIStyles.tap_floor()`.
##   C. THE SCROLL BODY IS A WHOLE NUMBER OF ROWS. The frame read the last
##      item row as a slice under `Select an item`; the body now wears the one
##      whole-row law (`UIStyles.snap_body_height`) on this pane's own pitch.
##
## Round 109b added the quantity control's own facts, because the 800x450 frame
## showed the stock `SpinBox`'s up/down arrows drawn OUTSIDE its field at ~8 px
## and answering no name:
##
##   D. NO STOCK SPINBOX: the pane holds none (its arrows are engine-drawn and
##      cannot be sized from the theme).
##   E. EVERY PART IS WHOLE: each stop of the stepper takes the tap floor and
##      lies inside the stepper's own rect and inside the board.
##   F. EVERY PART IS NAMED: the two stops and the value answer
##      `accessibility_name`, the field the a11y service reads.
##   G. THE VALUE MOVES AND CLAMPS: `+` raises, `-` lowers, neither leaves
##      min/max, the pane's own handler runs on each press, and the info line
##      follows.
##   H. A WARE CELL IS A NAMED CONTROL: a filled cell answers the ware's own
##      name, and that name makes it a row on the a11y surface (an unannotated
##      PanelContainer is not actionable) -- the handle a rig or a reader uses
##      to pick the ware whose stock is the stepper's ceiling. An emptied cell
##      answers nothing, so a stale name can never select the wrong ware.
##   I. THE PRICE SURVIVES A REFUSAL: a row the till refuses still prints what
##      the ware costs and what N of them cost, and the refusal sits on its own
##      line whole. The refusal used to REPLACE the price, so a level-1 hero
##      could not read a price anywhere in the shop.
##   J. THE CEILING IS REACHABLE: one trade moves at most ONE STACK, so the
##      stepper's maximum is the smaller of the shelf's stock and the ware's
##      `stack_size`. The shelf alone was the round-111 frame's defect: an
##      unlimited vendor stocks 9999, a number no hand reaches and no stack
##      holds.
##   M. THE TILL'S ANSWER IS THE TRADE'S ANSWER. The row's `refusal` is the
##      service's answer for ONE unit; the till charges `unit * qty`. A hero
##      holding 20 gold on a 12-gold ware could raise the stepper to 2, read an
##      ENABLED Buy, and learn at the click that 24 was needed. The button and
##      the refusal line now judge the trade the stepper proposes.
##   N. AN UNKNOWN PURSE CLAIMS NOTHING. A pane opened with no player has no
##      purse to read, so it states no shortfall -- a staged frame must not read
##      as a shop that refuses everything.
##
## Run: sh ./scripts/godot_test_runner.sh test_shop_pane
## Exit 0 = every leg passed.
extends SceneTree

const ShopScript = preload("res://ui/components/shop_ui.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")

## A short run must not pass as a green one.
const MIN_LEGS: int = 34

var _pass: int = 0
var _fail: int = 0
var _ui: Control = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== SHOP PANE ===")
	_ui = ShopScript.new()
	root.add_child(_ui)
	# Two frames: the panel builds in _ready, and the deferred standard header
	# pass lands after it.
	await process_frame
	await process_frame
	_check("the shop builds its Panel", _ui.get_panel() != null)
	if _ui.get_panel() == null:
		_finish()
		return

	# Open the way the vendor does (open() -> _on_open -> the seat).
	_ui.open("")
	await process_frame
	await process_frame
	await process_frame

	var panel: PanelContainer = _ui.get_panel()
	var board: Rect2 = panel.get_global_rect()
	var frame: Rect2 = root.get_visible_rect()
	print("  board=%s frame=%s floor=%.1f" % [str(board), str(frame), UIStyles.tap_floor()])

	# --- A. the board has a rect with a margin on all four sides -----------
	_check("A the board is not full-bleed (it has a margin on the left and right)",
		board.position.x >= 1.0 and board.end.x <= frame.size.x - 1.0,
		"board x %.1f..%.1f of %.1f" % [board.position.x, board.end.x, frame.size.x])
	_check("A the board is not full-bleed (it has a margin on the top and bottom)",
		board.position.y >= 1.0 and board.end.y <= frame.size.y - 1.0,
		"board y %.1f..%.1f of %.1f" % [board.position.y, board.end.y, frame.size.y])

	var main: Node = panel.get_node_or_null("Main")
	_check("A the panel has its one content box", main != null)
	if main == null:
		_finish()
		return
	var outside: Array = []
	for child in main.get_children():
		var c: Control = child as Control
		if c == null or not c.visible:
			continue
		if not board.encloses(c.get_global_rect()):
			outside.append("%s %s" % [c.name, str(c.get_global_rect())])
	_check("A every content child lies INSIDE the board (this is what the frame clipped)",
		outside.is_empty(), "outside: %s" % str(outside))

	# --- B. every tap target takes the floor ------------------------------
	var floor_units: float = UIStyles.tap_floor()
	var grid: GridContainer = _ui.get("_item_grid")
	_check("B the item cells take the tap floor", grid != null and grid.get_child_count() > 0
		and (grid.get_child(0) as Control).size.x >= floor_units - 0.5
		and (grid.get_child(0) as Control).size.y >= floor_units - 0.5,
		"cell=%s floor=%.1f" % [str((grid.get_child(0) as Control).size) if grid and grid.get_child_count() > 0 else "none", floor_units])
	var tab_bar: Control = _ui.get("_tab_buy").get_parent() as Control if _ui.get("_tab_buy") != null else null
	_check("B the tab row takes the tap floor",
		tab_bar != null and tab_bar.size.y >= floor_units - 0.5,
		"tab row=%.1f floor=%.1f" % [tab_bar.size.y if tab_bar != null else -1.0, floor_units])
	var footer: Control = main.get_node_or_null("Footer") as Control
	_check("B the footer row takes the tap floor",
		footer != null and footer.size.y >= floor_units - 0.5,
		"footer=%.1f floor=%.1f" % [footer.size.y if footer != null else -1.0, floor_units])

	# --- C. the scroll body is a whole number of rows ---------------------
	var scroll: ScrollContainer = _ui.get("_scroll")
	var pitch: float = float(_ui.call("_row_pitch"))
	var body_h: float = scroll.size.y if scroll != null else 0.0
	var rows: float = body_h / pitch if pitch > 0.0 else -1.0
	_check("C the scroll body is a whole number of rows (no sliced row at the end)",
		scroll != null and pitch > 0.0 and body_h > 0.0 and absf(rows - roundf(rows)) < 0.02,
		"body=%.1f pitch=%.1f rows=%.3f" % [body_h, pitch, rows])

	# --- D. the pane holds no stock SpinBox ------------------------------
	var spins: Array = []
	_collect_of_class(panel, "SpinBox", spins)
	_check("D the pane holds no stock SpinBox (its 8 px arrows drew outside the field)",
		spins.is_empty(), "found: %s" % str(spins))

	# --- E. every part of the quantity control is whole -------------------
	var stepper: QuantityStepper = _ui.get("_qty_stepper") as QuantityStepper
	_check("E the quantity control is a stepper with its three parts",
		stepper != null and stepper.get_child_count() >= 3, "children=%s" % str(stepper.get_child_count() if stepper != null else -1))
	if stepper == null:
		await process_frame
		_ui.queue_free()
		await process_frame
		_finish()
		return
	var stepper_rect: Rect2 = stepper.get_global_rect().grow(1.0)
	var small: Array = []
	var outside_stepper: Array = []
	var outside_board: Array = []
	for child in stepper.get_children():
		var part: Control = child as Control
		if part == null or not part.visible:
			continue
		var rect: Rect2 = part.get_global_rect()
		if not stepper_rect.encloses(rect):
			outside_stepper.append("%s %s" % [part.name, str(rect)])
		if not board.grow(1.0).encloses(rect):
			outside_board.append("%s %s" % [part.name, str(rect)])
		if part is BaseButton and (part.size.x < floor_units - 0.5 or part.size.y < floor_units - 0.5):
			small.append("%s %s" % [part.name, str(part.size)])
	_check("E every stepper stop takes the tap floor", small.is_empty(),
		"under floor %.1f: %s" % [floor_units, str(small)])
	_check("E every part lies inside the stepper's own rect and the board",
		outside_stepper.is_empty() and outside_board.is_empty(),
		"outside stepper: %s | outside board: %s" % [str(outside_stepper), str(outside_board)])


	# --- F. every part is named for a reader -----------------------------
	var unnamed: Array = []
	for child in stepper.get_children():
		var part: Control = child as Control
		if part is BaseButton and str(part.get("accessibility_name")).strip_edges() == "":
			unnamed.append(String(part.name))
	_check("F every stepper stop answers a spoken name", unnamed.is_empty(),
		"unnamed: %s" % str(unnamed))
	var value_label: Label = stepper.get_node_or_null("Quantity") as Label
	_check("F the value announces itself as a quantity",
		value_label != null and str(value_label.get("accessibility_name")) == "Quantity: 1"
		and value_label.text == "1",
		"name='%s' text='%s'" % [str(value_label.get("accessibility_name")) if value_label != null else "",
			value_label.text if value_label != null else ""])

	# --- G. the value moves and clamps -----------------------------------
	var seen: Array = []
	stepper.value_changed.connect(func(v: int) -> void: seen.append(v))
	var info: Label = _ui.get("_info_label") as Label
	stepper.min_value = 1
	stepper.max_value = 3
	stepper.value = 1
	info.text = "sentinel"
	var more: Button = stepper.get_node_or_null("MoreStop") as Button
	var fewer: Button = stepper.get_node_or_null("FewerStop") as Button
	for i in range(3):
		more.pressed.emit()
	_check("G `+` raises the value and stops at the row's maximum",
		stepper.value == 3 and seen == [2, 3],
		"value=%d seen=%s" % [stepper.value, str(seen)])
	_check("G a press reaches the pane's own handler (the info line follows)",
		info.text != "sentinel", "info='%s'" % info.text)
	for i in range(4):
		fewer.pressed.emit()
	_check("G `-` lowers the value and stops at the minimum",
		stepper.value == 1 and str(value_label.get("accessibility_name")) == "Quantity: 1",
		"value=%d name='%s'" % [stepper.value, str(value_label.get("accessibility_name"))])

	# --- H. a ware cell is a named control --------------------------------
	var ware = load("res://data/items/item_gear_boots_canon.tres")
	_check("H an item record loads for the shelf", ware != null)
	if ware != null:
		# A TYPED array: `_catalog` is `Array[Dictionary]`, and `set()` with an
		# untyped literal is refused, which leaves the shelf empty and the leg
		# grading nothing.
		var shelf: Array[Dictionary] = [{"item": ware, "price": 12, "quantity": 5, "refusal": ""}]
		_ui.set("_catalog", shelf)
		_ui.set("_selected_type", ShopScript.Tab.BUY)
		_ui.call("_refresh_grid")
		await process_frame
		var a11y := root.get_node_or_null(NodePath("A11yService"))
		var filled: Control = grid.get_child(0) as Control
		var ware_name := str(ware.get("display_name"))
		_check("H a filled cell answers the ware's own name",
			filled != null and str(filled.get("accessibility_name")) == ware_name,
			"name='%s' ware='%s'" % [str(filled.get("accessibility_name")) if filled != null else "", ware_name])
		_check("H the named cell is a row the a11y surface (and the door) offers",
			a11y != null and filled != null and bool(a11y.call("_is_actionable", filled)),
			"actionable=%s" % str(a11y != null and filled != null and bool(a11y.call("_is_actionable", filled))))
		var empty_shelf: Array[Dictionary] = []
		_ui.set("_catalog", empty_shelf)
		_ui.call("_refresh_grid")
		await process_frame
		_check("H an emptied cell answers nothing (no stale ware name)",
			str(filled.get("accessibility_name")) == "",
			"name='%s'" % str(filled.get("accessibility_name")))

	# --- I. the price survives a refusal --------------------------------
	# A duplicate: a test must not edit the shared item resource, or a later
	# leg reads this one's stack size.
	var ware2 = load("res://data/items/item_gear_boots_canon.tres").duplicate()
	ware2.stack_size = 20
	var refused_shelf: Array[Dictionary] = [{"item": ware2, "price": 12, "quantity": 40,
		"refusal": "Not enough gold (need 12, have 0)"}]
	_ui.set("_catalog", refused_shelf)
	_ui.call("_refresh_grid")
	_ui.call("_select_slot", 0, ShopScript.Tab.BUY)
	await process_frame
	var info2: Label = _ui.get("_info_label") as Label
	var note2: Label = _ui.get("_note_label") as Label
	_check("I a refused row still prints its price and its total",
		info2 != null and info2.text.contains("12 gold each") and info2.text.contains("total: 12"),
		"info='%s'" % (info2.text if info2 != null else ""))
	_check("I the refusal sits on its own line, whole (the till's own sentence)",
		note2 != null and note2.visible and note2.text.contains("Not enough gold (need 12, have 0)"),
		"note='%s' visible=%s" % [note2.text if note2 != null else "", str(note2.visible if note2 != null else false)])
	_check("I a refusal never lands inside the price line",
		info2 != null and not info2.text.contains("Not enough gold"),
		"info='%s'" % (info2.text if info2 != null else ""))
	stepper.value = 3
	_check("I the total follows the quantity on a refused row",
		info2 != null and info2.text.contains("total: 36"),
		"info='%s'" % (info2.text if info2 != null else ""))

	# --- J. the ceiling is a number a hand can reach ---------------------
	_check("J the ceiling is one stack (shelf 40, stack 20 -> 20)",
		stepper.max_value == 20, "max=%d" % stepper.max_value)
	var scant_shelf: Array[Dictionary] = [{"item": ware2, "price": 12, "quantity": 7, "refusal": ""}]
	_ui.set("_catalog", scant_shelf)
	_ui.call("_refresh_grid")
	_ui.call("_select_slot", 0, ShopScript.Tab.BUY)
	_check("J a scarcer shelf lowers the ceiling to its own stock (7)",
		stepper.max_value == 7, "max=%d" % stepper.max_value)
	var endless_shelf: Array[Dictionary] = [{"item": ware2, "price": 12, "quantity": 9999, "refusal": ""}]
	_ui.set("_catalog", endless_shelf)
	_ui.call("_refresh_grid")
	_ui.call("_select_slot", 0, ShopScript.Tab.BUY)
	_check("J an unlimited vendor's stock (9999) cannot make the ceiling one stack",
		stepper.max_value == 20, "max=%d" % stepper.max_value)

	# --- K. the empty Sell tab is a card, not a blank box ---------------
	var empty_sell: Array[Dictionary] = []
	_ui.set("_sellable", empty_sell)
	_ui.set("_current_tab", ShopScript.Tab.SELL)
	_ui.set("_selected_type", ShopScript.Tab.SELL)
	_ui.set("_selected_index", -1)
	_ui.call("_refresh_grid")
	_ui.call("_refresh_info")
	await process_frame
	var sell_empty: Control = _ui.get("_sell_empty") as Control
	_check("K an empty Sell tab shows its empty card",
		sell_empty != null and sell_empty.visible,
		"sell_empty=%s visible=%s" % [str(sell_empty != null), str(sell_empty.visible if sell_empty != null else false)])
	_check("K the empty Sell tab hides the scroll body behind it",
		scroll != null and not scroll.visible,
		"scroll_visible=%s" % str(scroll.visible if scroll != null else false))
	_check("K the empty Sell tab disables Sell and the card owns the copy (no info stutter)",
		_ui.get("_sell_btn") != null and (_ui.get("_sell_btn") as Button).disabled
			and info.text == "",
		"disabled=%s info='%s'" % [str((_ui.get("_sell_btn") as Button).disabled if _ui.get("_sell_btn") != null else "?"), info.text])

	# --- K2. an empty vendor shelf is a card too, not sixteen dead cells --
	var vendor_offering = load("res://core/schemas/npc_offering.gd").new()
	vendor_offering.type = "vendor"
	_ui.set("_offering", vendor_offering)
	var empty_buy: Array[Dictionary] = []
	_ui.set("_catalog", empty_buy)
	_ui.set("_current_tab", ShopScript.Tab.BUY)
	_ui.set("_selected_type", ShopScript.Tab.BUY)
	_ui.set("_selected_index", -1)
	_ui.call("_refresh_grid")
	_ui.call("_refresh_info")
	await process_frame
	var buy_empty: Control = _ui.get("_buy_empty") as Control
	_check("K2 an empty vendor shelf shows its empty card",
		buy_empty != null and buy_empty.visible,
		"buy_empty=%s visible=%s" % [str(buy_empty != null), str(buy_empty.visible if buy_empty != null else false)])
	_check("K2 the empty vendor shelf hides the scroll body and the info stutter",
		scroll != null and not scroll.visible and info.text == "",
		"scroll_visible=%s info='%s'" % [str(scroll.visible if scroll != null else false), info.text])
	_ui.set("_offering", null)

	# --- L. the lock chip is a compact corner badge ----------------------
	var locked_shelf: Array[Dictionary] = [{"item": ware2, "price": 12, "quantity": 3,
		"refusal": "Requires level 3", "locked": true}]
	_ui.set("_catalog", locked_shelf)
	_ui.set("_current_tab", ShopScript.Tab.BUY)
	_ui.call("_refresh_grid")
	await process_frame
	var locked_slot: PanelContainer = grid.get_child(0) as PanelContainer
	var lock_chip: Label = locked_slot.get_node_or_null("Lock") as Label
	var lock_badge: Panel = lock_chip.get_node_or_null("LockBadge") as Panel if lock_chip != null else null
	_check("L a locked slot shows its Lock label and badge",
		lock_chip != null and lock_chip.visible and lock_badge != null,
		"chip=%s badge=%s" % [str(lock_chip != null), str(lock_badge != null)])
	_check("L the lock badge is compact and stays in the top-left corner",
		lock_badge != null and lock_badge.size.x < locked_slot.size.x
			and lock_badge.size.y < locked_slot.size.y * 0.5 and lock_badge.position.y < 1.0,
		"badge=%s slot=%s" % [str(lock_badge.size) if lock_badge != null else "none", str(locked_slot.size)])
	_check("L a finite stack still sits at the bottom-right away from the badge",
		locked_slot.get_node_or_null("Qty") != null
			and (locked_slot.get_node("Qty") as Label).vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM
			and (locked_slot.get_node("Qty") as Label).horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT)

	# --- M. the till's answer is the TRADE's answer, not one unit's ----------
	# A hero holding 20 gold, a 12-gold ware: qty 1 is affordable, qty 2 (24) is
	# not. The row used to judge ONE unit, so the stepper could be raised past the
	# purse and the Buy button stayed lit until the click refused.
	var inv_svc := root.get_node_or_null(NodePath("InventoryService"))
	var InvComp = load("res://core/components/inventory_component.gd")
	var purse = InvComp.new() if inv_svc != null else null
	var trade_pid := "shop_pane_trade_purse"
	if purse != null:
		root.add_child(purse)
		purse.set_owner_id(trade_pid)
		purse.add_gold(20)
		inv_svc.register_inventory(trade_pid, purse)
		_ui.set("_player_id", trade_pid)
	var trade_ware = load("res://data/items/item_gear_boots_canon.tres").duplicate()
	trade_ware.stack_size = 20
	var trade_shelf: Array[Dictionary] = [{"item": trade_ware, "price": 12, "quantity": 40, "refusal": ""}]
	_ui.set("_catalog", trade_shelf)
	_ui.set("_current_tab", ShopScript.Tab.BUY)
	_ui.set("_selected_type", ShopScript.Tab.BUY)
	_ui.set("_selected_index", -1)
	_ui.call("_refresh_grid")
	_ui.call("_select_slot", 0, ShopScript.Tab.BUY)
	stepper.value = 1
	await process_frame
	var buy_btn: Button = _ui.get("_buy_btn") as Button
	var note: Label = _ui.get("_note_label") as Label
	_check("M one unit inside the purse is buyable, and says nothing",
		purse != null and buy_btn != null and not buy_btn.disabled
			and (note == null or not note.visible),
		"disabled=%s note='%s'" % [str(buy_btn.disabled if buy_btn != null else true),
			note.text if note != null else ""])
	stepper.value = 2
	await process_frame
	_check("M two units past the purse grey the Buy button",
		buy_btn != null and buy_btn.disabled,
		"value=%d disabled=%s" % [stepper.value, str(buy_btn.disabled if buy_btn != null else true)])
	_check("M the refusal line states the TRADE's shortfall in the till's words",
		note != null and note.visible and note.text == "Not enough gold (need 24, have 20)",
		"note='%s'" % (note.text if note != null else ""))
	_check("M the refusal never lands inside the price line (the total still reads)",
		info.text.contains("total: 24") and not info.text.contains("Not enough"),
		"info='%s'" % info.text)
	# THE STOP SAYS WHY. A greyed Buy with no number reads as a broken button,
	# and the press used to be the only way to learn the till said no.
	_check("M the greyed stop states the shortfall's number",
		buy_btn != null and buy_btn.text == "Need 4 more",
		"text='%s'" % (buy_btn.text if buy_btn != null else "") )
	var gold_before: int = purse.get_currency_amount("") if purse != null else 0
	_ui.call("_on_buy_pressed")
	await process_frame
	_check("M a greyed stop does not fire: the press leaves the purse alone",
		purse != null and purse.get_currency_amount("") == gold_before,
		"gold %d -> %d" % [gold_before, purse.get_currency_amount("") if purse != null else -1])
	stepper.value = 1
	await process_frame
	_check("M dropping back inside the purse relights the button and clears the line",
		buy_btn != null and not buy_btn.disabled and (note == null or not note.visible),
		"disabled=%s note='%s'" % [str(buy_btn.disabled if buy_btn != null else true),
			note.text if note != null else ""])
	_check("M inside the purse the stop reads plain 'Buy' again",
		buy_btn != null and buy_btn.text == "Buy",
		"text='%s'" % (buy_btn.text if buy_btn != null else "") )

	# --- N. an unknown purse claims nothing ---------------------------------
	# A pane opened with no player (a staged frame, a probe) has no purse to read.
	# It must not invent a shortfall: the row's own reason is all it can say.
	_ui.set("_player_id", "")
	stepper.value = 2
	await process_frame
	_check("N a row refusal keeps the plain label (no invented number)",
		buy_btn != null and buy_btn.text == "Buy",
		"text='%s'" % (buy_btn.text if buy_btn != null else "") )
	_check("N a pane with no purse makes no shortfall claim",
		buy_btn != null and not buy_btn.disabled and (note == null or not note.visible),
		"disabled=%s note='%s'" % [str(buy_btn.disabled if buy_btn != null else true),
			note.text if note != null else ""])
	# --- S. THE SELL STOP SAYS WHY, the way Buy does -------------------------
	# A merchant that will not take a ware used to be a LIT Sell that failed at the
	# till with a sentence the pane never showed before the press. The live case is a
	# soulbound ware: it sits in the bag, the store buys its category, and the sale is
	# refused. The pane, the stop and the till must say the SAME words.
	var svc = load("res://core/services/vendor_service.gd").singleton()
	var store = load("res://data/npc_offerings/general_store.tres")
	var soul = load("res://data/items/item_gear_boots_canon.tres").duplicate()
	soul.display_name = "Bound Boots"
	soul.soulbound = true
	var sell_btn: Button = _ui.get("_sell_btn") as Button
	if svc != null and store != null and sell_btn != null and purse != null:
		_ui.set("_player_id", trade_pid)
		_ui.set("_offering", store)
		_ui.set("_npc_data", null)
		var soul_rows: Array[Dictionary] = [{"item": soul, "quantity": 1, "price": 3, "slot": 0}]
		_ui.set("_sellable", soul_rows)
		_ui.set("_current_tab", ShopScript.Tab.SELL)
		_ui.set("_selected_type", ShopScript.Tab.SELL)
		_ui.set("_selected_index", -1)
		_ui.call("_refresh_grid")
		_ui.call("_select_slot", 0, ShopScript.Tab.SELL)
		await process_frame
		var why: String = str(svc.sell_refusal(trade_pid, store, null, soul, 1))
		_check("S the merchant's law refuses a soulbound ware, and says which",
			why.contains("soulbound"), "why='%s'" % why)
		_check("S the Sell stop is greyed on that reason", sell_btn.disabled,
			"disabled=%s" % str(sell_btn.disabled))
		_check("S the Sell stop says it in two words", sell_btn.text == "Won't buy",
			"text='%s'" % sell_btn.text)
		_check("S the note states the merchant's own sentence",
			note != null and note.visible and note.text == why,
			"note='%s'" % (note.text if note != null else ""))
		var sell_gold: int = purse.get_currency_amount("")
		_ui.call("_on_sell_pressed")
		await process_frame
		_check("S the press refuses on the same sentence and moves neither purse nor bag",
			purse.get_currency_amount("") == sell_gold and soul.current_stack == 1,
			"gold %d -> %d, stack=%d" % [sell_gold, purse.get_currency_amount(""), soul.current_stack])
		# A ware the store WILL take lights the stop again, and the pane still agrees
		# with the till -- the agreement is the law, not the one refusal.
		var plain = load("res://data/items/item_gear_boots_canon.tres").duplicate()
		var plain_rows: Array[Dictionary] = [{"item": plain, "quantity": 2, "price": 3, "slot": 0}]
		_ui.set("_sellable", plain_rows)
		_ui.call("_refresh_grid")
		_ui.call("_select_slot", 0, ShopScript.Tab.SELL)
		await process_frame
		var why2: String = str(svc.sell_refusal(trade_pid, store, null, plain, 1))
		_check("S the stop and the note agree with the till on a ware it takes",
			sell_btn.disabled == (why2 != "") and (note.text if note != null else "") == why2,
			"why='%s' disabled=%s note='%s'" % [why2, str(sell_btn.disabled), note.text if note != null else ""])
		# THE LINE PROMISES NO PRICE IT WILL NOT PAY (T186). The shelf stamps a refused
		# ware with the price the ladder WOULD pay, and the old line quoted it as
		# "3 gold each" -- coin `sell_item` never fetches. A refused row says WHAT (no
		# sale, how many you hold) and the note says WHY; a taken row keeps its price.
		var sell_info: Label = _ui.get("_info_label") as Label
		if sell_info != null:
			_ui.set("_sellable", plain_rows)
			_ui.call("_refresh_grid")
			_ui.call("_select_slot", 0, ShopScript.Tab.SELL)
			await process_frame
			var taken_line: String = sell_info.text
			_check("S a ware the merchant takes quotes the price it pays",
				taken_line.contains("gold each") and taken_line.contains("3"),
				"line='%s'" % taken_line)
			_ui.set("_sellable", soul_rows)
			_ui.call("_refresh_grid")
			_ui.call("_select_slot", 0, ShopScript.Tab.SELL)
			await process_frame
			var refused_line: String = sell_info.text
			_check("S a refused sale quotes NO price the transaction will not pay",
				not refused_line.contains("gold each") and not refused_line.contains("3 gold"),
				"line='%s'" % refused_line)
			_check("S the refused line still names the ware and how many are held",
				refused_line.contains("Bound Boots") and refused_line.contains("you have 1"),
				"line='%s'" % refused_line)
			_check("S the refused line says there is no sale, and the note says why",
				refused_line.contains("will not buy") and (note.text if note != null else "").contains("soulbound"),
				"line='%s' note='%s'" % [refused_line, note.text if note != null else ""])
	if purse != null:
		purse.queue_free()

	await process_frame
	_ui.queue_free()
	await process_frame
	_finish()


# --- helpers ---------------------------------------------------------------

## Every node of `class_name` under `node` (a SpinBox is not a BaseButton, so a
## scan for stops would never see the stock control this pane must not hold).
func _collect_of_class(node: Node, class_name_want: String, out: Array) -> void:
	if node.is_class(class_name_want):
		out.append(String(node.name))
	for child in node.get_children():
		_collect_of_class(child, class_name_want, out)

func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])


func _finish() -> void:
	var ran: int = _pass + _fail
	if ran < MIN_LEGS:
		_fail += 1
		print("FAIL: the suite ran %d of at least %d legs" % [ran, MIN_LEGS])
	print("SHOP_PANE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
