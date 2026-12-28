## MarketUI - the player market board (the panel MarketService was missing).
##
## A vendor sells what the DESIGNER priced; a trade window needs both players
## standing together. This is the third door: a player lists a spare item at
## their own price, a stranger anywhere buys it, and the seller collects the
## gold the next time they open the board.
##
## Nothing here invents a number or a word: every row is `MarketService`'s own
## read (`search`, `my_posts`, `bag_list`, `proceeds_for`) and every press calls
## the service's own verb, whose refusal is what the status line shows.
##
## Opening: the `market` panel id (the menu bar's row, or the key KeybindLaw
## binds to `open_market`), which lands in `open()` -> `_on_open()` -> refresh.
extends "res://ui/components/ui_panel.gd"

class_name MarketUI

const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")
const ItemScript = preload("res://core/schemas/item.gd")

## Runtime lookups only: a bare autoload identifier does not compile in a
## `--script` run (the house rule every panel here follows).
func _market() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("MarketService")) if tree and tree.root else null


## The board's authored box. Named, because the SEAT below is graded against it.
## 560 (was 540): the SellHint gate line adds one caption row to the empty
## board, which pushed the proceeds row 7 px past the body and opened a
## scrollbar on a board that fits. The extra 20 px keeps the empty state whole.
const PANEL_W: float = 620.0
## 560 -> 600 when pass 13 raised the board's controls to the 44 px tap floor:
## the empty board must still show its gate hint and proceeds row with no
## scrollbar (test_market_panel's fit leg).
const PANEL_H: float = 650.0

## The sell gate (pass-6 law: a gold action that cannot work is disabled and
## says why, instead of answering the press with a red refusal). One reason
## per cause, shown on the hint line and the button's tooltip.
const SELL_EMPTY_REASON: String = "Your bag is empty. Nothing to list."
const NO_LISTABLE_TEXT: String = "No listable items"
const SELL_BOUND_REASON: String = "Bound items cannot be sold."
const COLLECT_EMPTY_REASON: String = "No gold is waiting for you yet."
const STATUS_DEFAULT: String = "Choose something to buy, or list a spare."
const LIST_ACCESSIBLE: String = "Offer the chosen item at this price"
const COLLECT_ACCESSIBLE: String = "Take the gold your sales have earned"
const LIST_READY_DESC: String = "Lists the picked item at the chosen price."
const COLLECT_READY_DESC: String = "Takes the gold your sales have earned."
## A control the market builds takes the live tap floor. The meta marks it so
## the resize pass re-reads the floor without touching unrelated controls.
const TAP_TARGET_META: String = "market_tap_target"


func _ready() -> void:
	super._ready()
	set_title("Market")
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	_seat_in_canvas()
	_inherit_window_theme()


## THE SEAT: the pane's own root must BE the canvas.
##
## Measured cause (probe, round 106): every panel is mounted on `MenuManager`, a
## `CanvasLayer`, and a plain `Control` child of a CanvasLayer has NO box -- it
## measured `rect 0x0`. Two things followed from that one box:
##   * the `Panel` inside it is anchored CENTER, so it centred on a 0x0 parent
##     (offset -290,-235) and `UIPanel._clamp_panel_to_viewport` shifted the
##     escaped rect back inside -- to exactly (0,0). The 800x450 frame showed the
##     board's border AS the frame's first pixel, with housing at x 225 and the
##     character panel at x 213.
##   * the `Overlay` scrim is a PRESET_FULL_RECT child of the same 0x0 root, so it
##     drew nothing: no panel behind the board was dimmed.
## Anchoring the root to the full rect gives both a real canvas to centre in, and
## the centring itself is `UIPanel.seat_board()` -- the one implementation of the
## board seat housing already follows. Anchors maintain the box on a resize.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))


## The theme crossing is the BASE's: `UIPanel._inherit_window_theme()` takes the
## window's theme OBJECT onto every pane, because the one theme does not cross a
## CanvasLayer (round 107). A second copy in this file was drift -- one owner per
## law.

var _search_edit: LineEdit
## Category browse (round 108): index 0 is "All categories" (-1); every later
## index maps to one `Item.item_category` enum value through `_category_ids`.
var _category_pick: OptionButton
var _category_ids: Array = []
var _results: VBoxContainer
var _status: Label
var _bag_pick: OptionButton
var _qty: QuantityStepper
var _price: QuantityStepper
var _bag_rows: Array = []
var _my_posts: VBoxContainer
var _results_head: Label
var _mine_head: Label
var _proceeds: Label
var _collect_btn: Button
var _list_btn: Button
var _sell_hint: Label
var _search_btn: Button
## T104-SYN-5NR9H: the bid form and its listing picker. Visible only while
## someone else has a listing up, so an empty board keeps its old footprint.
var _bid_section: VBoxContainer
var _bid_head: Label
var _bid_pick: OptionButton
var _bid_stepper: QuantityStepper
var _bid_btn: Button
var _bid_posts: Array = []


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return

	# ONE scrolling body, bounded by the panel.
	#
	# Measured on the 800x450 frame (round 104): the market drew its hint, its
	# search row and the empty-results line, then a 330 px void -- the SELL
	# form, "Your listings" and the proceeds row were painted below the frame.
	# The cause was an unbounded body: the results `DragScroll` set
	# SIZE_EXPAND_FILL in its own `_ready`, and inside this VBox it grew from
	# its 150 px minimum to **2675 px**, so the PanelContainer followed it to
	# **3021 px** -- 4.2 screens tall, with every section after the list outside
	# the 720 px canvas.
	#
	# The fix is the shape the other menus already use: the panel keeps its
	# authored height and ONE `DragScroll` owns the body, so a long list scrolls
	# inside the pane instead of pushing the pane off the screen. `page` holds
	# every section in reading order, which also means a section can never be
	# "below" the panel: it is either visible or one drag away.
	var body := preload("res://ui/components/drag_scroll.gd").new()
	body.name = "MarketBody"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2(0, 300)
	main.add_child(body)
	# Reserve the vertical scrollbar's lane: the bar is drawn at the body's right
	# edge, so content that fills the full width had its rightmost buttons and
	# text clipped under the bar on a narrow canvas (measured at 500 px).
	var gutter := MarginContainer.new()
	gutter.name = "MarketGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	body.add_child(gutter)
	var page := VBoxContainer.new()
	page.name = "MarketPage"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", UIStyles.space("sm"))
	gutter.add_child(page)

	var hint := Label.new()
	hint.name = "MarketHint"
	hint.theme_type_variation = "CaptionLabel"
	hint.text = "Sell a spare to anyone, at your own price. The gold is held until you collect it."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hint)

	# --- search -----------------------------------------------------------
	var search_row := HBoxContainer.new()
	search_row.name = "SearchRow"
	search_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	page.add_child(search_row)
	_search_edit = LineEdit.new()
	_search_edit.name = "SearchEdit"
	_search_edit.placeholder_text = "Search by item name"
	_search_edit.custom_minimum_size = Vector2(120, maxf(36.0, UIStyles.tap_floor()))
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fit_tap_target(_search_edit)
	UIStyles.apply_accessibility(_search_edit, "Search items",
		"Type part of an item name, then press Search.")
	_search_edit.text_submitted.connect(_on_search_submitted)
	search_row.add_child(_search_edit)
	# Category browse: narrow the board to one item category (or all of them).
	_category_pick = OptionButton.new()
	_category_pick.name = "CategoryPick"
	_category_pick.fit_to_longest_item = false
	_category_pick.clip_text = true
	_category_pick.custom_minimum_size = Vector2(128, 0)
	_category_pick.tooltip_text = "Show only one kind of item."
	_category_pick.add_item("All categories")
	_category_ids = [-1]
	for key in ItemScript.ItemCategory.keys():
		_category_pick.add_item(str(key).capitalize())
		_category_ids.append(int(ItemScript.ItemCategory[key]))
	_category_pick.select(0)
	UIStyles.apply_accessibility(_category_pick, "Category",
		"Show only one kind of item, or every category.")
	_category_pick.item_selected.connect(_on_category_selected)
	_fit_tap_target(_category_pick)
	search_row.add_child(_category_pick)
	_search_btn = create_accessible_button("Search", "List every market listing that matches")
	_search_btn.name = "SearchButton"
	_fit_tap_target(_search_btn)
	_search_btn.pressed.connect(refresh)
	search_row.add_child(_search_btn)

	# The results list is a plain column INSIDE the one body scroll. It used to
	# be a second scroll of its own, which is both the blowout above and a drag
	# that fights the outer one on a phone.
	_results_head = Label.new()
	_results_head.name = "ResultsHead"
	_results_head.text = "For sale"
	_style_section_heading(_results_head)
	page.add_child(_results_head)
	_results = VBoxContainer.new()
	_results.name = "Results"
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results.add_theme_constant_override("separation", UIStyles.space("xs"))
	page.add_child(_results)

	# --- bids (T104-SYN-5NR9H) --------------------------------------------
	# Hidden while the board has no other seller's listing: the empty board's
	# fit receipt (test_market_panel) stays exactly as it was.
	_bid_section = VBoxContainer.new()
	_bid_section.name = "BidSection"
	_bid_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bid_section.add_theme_constant_override("separation", UIStyles.space("xs"))
	_bid_section.visible = false
	page.add_child(_bid_section)
	_bid_head = Label.new()
	_bid_head.name = "BidHead"
	_bid_head.text = "Make an offer"
	_style_section_heading(_bid_head)
	_bid_section.add_child(_bid_head)
	var bid_row := HFlowContainer.new()
	bid_row.name = "BidRow"
	bid_row.add_theme_constant_override("h_separation", UIStyles.space("sm"))
	bid_row.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	_bid_section.add_child(bid_row)
	_bid_pick = OptionButton.new()
	_bid_pick.name = "BidPostPick"
	_bid_pick.fit_to_longest_item = false
	_bid_pick.clip_text = true
	_bid_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bid_pick.custom_minimum_size = Vector2(140, 0)
	_bid_pick.tooltip_text = "The listing you want to bid on."
	UIStyles.apply_accessibility(_bid_pick, "Listing to bid on",
		"Pick a listing from another seller to make an offer on it.")
	_bid_pick.item_selected.connect(_on_bid_post_selected)
	_fit_tap_target(_bid_pick)
	bid_row.add_child(_bid_pick)
	_bid_stepper = _stepper(1, 1000000, 1, "Bid in gold",
		"How much gold to offer for the chosen listing.",
		"Lower bid", "Lower the bid by one gold",
		"Raise bid", "Raise the bid by one gold")
	_bid_stepper.name = "BidStepper"
	bid_row.add_child(_labeled_stepper("Bid (g)", _bid_stepper))
	_bid_btn = create_accessible_button("Offer", "Offer that gold for the chosen listing")
	_bid_btn.name = "OfferButton"
	_bid_btn.theme_type_variation = "GoldButton"
	_fit_tap_target(_bid_btn)
	_bid_btn.pressed.connect(_on_offer_pressed)
	bid_row.add_child(_bid_btn)

	_status = Label.new()
	_status.name = "MarketStatus"
	_status.text = STATUS_DEFAULT
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	# The status line IS the result sentence (bought, listed, refused): mark it
	# a polite live region so a screen reader hears what the service answered.
	UIStyles.set_live_region(_status, UIStyles.LIVE_POLITE)
	UIStyles.apply_accessibility(_status, "Market status",
		"The market's answer to your search, listing, sale or collection.", Control.FOCUS_NONE)
	page.add_child(_status)

	page.add_child(HSeparator.new())

	# --- sell -------------------------------------------------------------
	var sell_head := Label.new()
	sell_head.name = "SellHead"
	sell_head.text = "Sell from your bag"
	_style_section_heading(sell_head)
	page.add_child(sell_head)

	# The sell form is TWO rows, never one four-child line: the bag picker owns
	# the first row beside the forward action, and the two steppers own the
	# second. Measured at 1280x720, one row left the picker ~115 px wide and
	# clipped its item name; this keeps the picker readable at every bag name
	# and still fits the 800x450 board without wrapping mid-form.
	var sell_row := VBoxContainer.new()
	sell_row.name = "SellRow"
	sell_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	page.add_child(sell_row)
	var sell_item_row := HBoxContainer.new()
	sell_item_row.name = "SellItemRow"
	sell_item_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	sell_row.add_child(sell_item_row)
	_bag_pick = OptionButton.new()
	_bag_pick.name = "BagPick"
	_bag_pick.fit_to_longest_item = false
	_bag_pick.clip_text = true
	_bag_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_pick.tooltip_text = "The bag item you are offering at your price."
	UIStyles.apply_accessibility(_bag_pick, "Item to sell",
		"The bag item you are offering at your price.")
	_bag_pick.item_selected.connect(_on_bag_selected)
	_fit_tap_target(_bag_pick)
	sell_item_row.add_child(_bag_pick)
	_list_btn = create_accessible_button("List it", LIST_ACCESSIBLE)
	_list_btn.name = "ListButton"
	_list_btn.theme_type_variation = "GoldButton"
	_fit_tap_target(_list_btn)
	_list_btn.pressed.connect(_on_list_pressed)
	sell_item_row.add_child(_list_btn)
	var sell_value_row := HBoxContainer.new()
	sell_value_row.name = "SellValueRow"
	sell_value_row.add_theme_constant_override("separation", UIStyles.space("lg"))
	sell_row.add_child(sell_value_row)
	_qty = _stepper(1, 999, 1, "Quantity",
		"How many of the picked item you are offering.",
		"Fewer", "Offer one fewer item", "More", "Offer one more item")
	_qty.name = "QtyStepper"
	sell_value_row.add_child(_labeled_stepper("Qty", _qty))
	_price = _stepper(1, 1000000, 25, "Price in gold",
		"Price in gold for the whole listing.",
		"Lower price", "Lower the price by one gold",
		"Raise price", "Raise the price by one gold")
	_price.name = "PriceStepper"
	sell_value_row.add_child(_labeled_stepper("Price (g)", _price))
	# The gate's sentence: visible only while the sell form cannot work, so the
	# disabled gold button always has a reason on screen (a tooltip alone is a
	# mouse-only answer, and a touch player never sees one).
	_sell_hint = Label.new()
	_sell_hint.name = "SellHint"
	_sell_hint.theme_type_variation = "CaptionLabel"
	_sell_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sell_hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_sell_hint.visible = false
	page.add_child(_sell_hint)

	# --- your listings ----------------------------------------------------
	var mine_rule := HSeparator.new()
	mine_rule.name = "MineRule"
	page.add_child(mine_rule)
	_mine_head = Label.new()
	_mine_head.name = "MineHead"
	_mine_head.text = "Your listings"
	_style_section_heading(_mine_head)
	page.add_child(_mine_head)
	_my_posts = VBoxContainer.new()
	_my_posts.name = "MyPosts"
	_my_posts.add_theme_constant_override("separation", UIStyles.space("xs"))
	page.add_child(_my_posts)

	# Same flow law: "Market proceeds waiting: N gold." plus a Collect button can
	# exceed the pane at a narrow canvas.
	var proceeds_row := HFlowContainer.new()
	proceeds_row.name = "ProceedsRow"
	proceeds_row.add_theme_constant_override("h_separation", UIStyles.space("sm"))
	proceeds_row.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	page.add_child(proceeds_row)
	_proceeds = Label.new()
	_proceeds.name = "Proceeds"
	_proceeds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_proceeds.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	proceeds_row.add_child(_proceeds)
	_collect_btn = create_accessible_button("Collect", COLLECT_ACCESSIBLE)
	_collect_btn.name = "CollectButton"
	_collect_btn.theme_type_variation = "GoldButton"
	_fit_tap_target(_collect_btn)
	_collect_btn.pressed.connect(_on_collect_pressed)
	proceeds_row.add_child(_collect_btn)


## One heading style for the three markets sections, so they read as a family.
func _style_section_heading(label: Label) -> void:
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)


## A compact centered card for an empty list. The title names the state and
## the hint gives the next step, the same shape Guild and Party use. Both
## lines clip with an ellipsis, never autowrap: a fresh autowrap Label is 0
## wide and reports its minimum height for that width, so "No listings yet"
## measured hundreds of px tall inside the scrolling page before the first
## layout pass (the smithy and workbench empty cards carry the same law).
func _make_empty_card(title_text: String, hint_text: String, node_name: String = "EmptyState") -> PanelContainer:
	var card := PanelContainer.new()
	card.name = node_name
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(hint)
	return card


## A stepper with a visible caption. Without one the player sees two bare
## numbers and cannot tell quantity from price.
func _labeled_stepper(text: String, box: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "%sField" % text.replace(" ", "").replace("(", "").replace(")", "")
	row.add_theme_constant_override("separation", UIStyles.space("xs"))
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "CaptionLabel"
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(label)
	row.add_child(box)
	return row


func _stepper(low: int, high: int, value: int, subject: String, value_hint: String,
		fewer_name: String, fewer_hint: String,
		more_name: String, more_hint: String) -> QuantityStepper:
	var box := QuantityStepper.new()
	box.min_value = low
	box.max_value = high
	box.configure_spoken(subject, value_hint, fewer_name, fewer_hint, more_name, more_hint)
	box.value = value
	_fit_tap_target(box)
	# The row itself speaks the whole control too, the contract the old box had.
	UIStyles.apply_accessibility(box, subject, value_hint)
	return box


## Mark a control the market builds as one that takes the live tap floor.
func _fit_tap_target(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.set_meta(TAP_TARGET_META, true)
	ctrl.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())


## Re-read the live tap floor on every control the market owns. They drew
## 31 px at 1280x720 (Search, List it, Collect, Buy, Take down): under the
## 44 px finger floor, and a small boot glass would bake even more.
func _refresh_floor_sizes() -> void:
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	for child in find_children("*", "Control", true, false):
		var ctrl := child as Control
		if ctrl != null and ctrl.has_meta(TAP_TARGET_META):
			ctrl.custom_minimum_size.y = floor_h


## UIPanel's open funnel lands here; the board is live, so it re-reads.
func _on_open() -> void:
	# The HUD applies the window theme in its own `_ready`; a pane built before
	# that (or a second boot) picks it up here, so no frame opens with the stock
	# theme's boxless controls.
	_inherit_window_theme()
	_seat_in_canvas()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor_sizes):
		vp.size_changed.connect(_refresh_floor_sizes)
	_reset_status()
	refresh()
	_refresh_floor_sizes()
	# The refreshed rows decide the body's minimum height, so the board is re-seated
	# once the content exists (a deferred seat, the shape the list panes use).
	seat_board.call_deferred(Vector2(PANEL_W, PANEL_H))


## The name buyers see on a listing: the hero's name, not the raw account id.
## Falls back to the id when no live hero names the seat (headless tests).
func _seller_display_name() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var pm = tree.root.get_node_or_null("PlayerManager")
		if pm != null:
			var shown := str(pm.character_name)
			if shown != "" and shown != "Player":
				return shown
	return _player_id


func open_market(player_id: String) -> void:
	if not _is_open:
		open(player_id)
	else:
		_player_id = player_id
		refresh()


## The category filter the picker currently selects (-1 = all categories).
func selected_category() -> int:
	if _category_pick == null or _category_pick.selected < 0 \
			or _category_pick.selected >= _category_ids.size():
		return -1
	return int(_category_ids[_category_pick.selected])


## Test read path: how many category rows the picker offers (All + one per enum).
func category_count() -> int:
	return _category_pick.item_count if _category_pick != null else 0


## One read of the service, one row per listing. `row_count()` is the test's
## read path -- it is the same list the panel renders, not a copy.
func refresh() -> void:
	var svc := _market()
	if svc == null or _results == null:
		if _status != null:
			_status.text = "No market service is running."
		return
	_clear(_results)
	_clear(_my_posts)
	var query := _search_edit.text if _search_edit != null else ""
	var category: int = selected_category()
	var rows: Array = svc.search(query, category)
	if _results_head != null:
		if rows.is_empty():
			_results_head.text = "For sale"
		else:
			_results_head.text = "For sale (%d)" % rows.size()
	if rows.is_empty():
		var search_text := query.strip_edges()
		if search_text.is_empty() and category < 0:
			_results.add_child(_make_empty_card("No listings yet",
				"Spare items listed by players show up below.", "ResultsEmpty"))
		elif search_text.is_empty():
			_results.add_child(_make_empty_card("No matches",
				"Nothing for sale in this category yet. Try All categories.", "ResultsEmpty"))
		else:
			_results.add_child(_make_empty_card("No matches",
				"Nothing for sale matches \"%s\". Try another name." % search_text, "ResultsEmpty"))
	for row in rows:
		_results.add_child(_listing_row(row))
		var bid_line := _listing_bid_row(svc, row)
		if bid_line != null:
			_results.add_child(bid_line)
	_refresh_bids(svc, rows)
	var mine: Array = svc.my_posts(_player_id)
	if _mine_head != null:
		if mine.is_empty():
			_mine_head.text = "Your listings"
		else:
			_mine_head.text = "Your listings (%d)" % mine.size()
	if mine.is_empty():
		# A different title from the buy list's card: two identical "No listings
		# yet" cards stacked read as one state repeated, not two empty lists.
		_my_posts.add_child(_make_empty_card("You have no listings",
			"Items you list with the form above show up here.", "MineEmpty"))
	for row in mine:
		_my_posts.add_child(_mine_row(row))
		for offer_line in _mine_offer_rows(svc, row):
			_my_posts.add_child(offer_line)
	var owed: int = int(svc.proceeds_for(_player_id))
	if _proceeds != null:
		if owed > 0:
			_proceeds.text = "Market proceeds waiting: %d gold." % owed
			_proceeds.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		else:
			_proceeds.text = "No market proceeds waiting."
			_proceeds.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	if _collect_btn != null:
		_collect_btn.disabled = owed <= 0
		# A disabled Collect says why on hover and to a screen reader: the empty
		# purse is a state, not a press that failed.
		var collect_reason: String = "" if owed > 0 else COLLECT_EMPTY_REASON
		_collect_btn.tooltip_text = collect_reason
		# A disabled Collect reads the reason; an enabled one gets its action
		# sentence back, never the stale reason from the last disabled pass.
		UIStyles.apply_accessibility(_collect_btn, COLLECT_ACCESSIBLE,
			collect_reason if collect_reason != "" else COLLECT_READY_DESC,
			_collect_btn.focus_mode)
	_refresh_bag(svc)


func _refresh_bag(svc: Node) -> void:
	if _bag_pick == null:
		return
	_bag_pick.clear()
	_bag_rows = svc.bag_list(_player_id)
	if _bag_rows.is_empty():
		# The SellHint line beside List it owns the empty-bag reason. The picker
		# only names its own state, so the same sentence is not printed twice.
		_bag_pick.add_item(NO_LISTABLE_TEXT)
		_bag_pick.set_item_disabled(0, true)
		_bag_pick.select(0)
		_bag_pick.tooltip_text = "Nothing in your bag can be listed."
		_apply_sell_gate()
		return
	# The picker opens on the first item you CAN list: a bound item at index 0
	# used to be the default selection, so the form offered it and the press
	# answered with a bound refusal.
	var first_listable: int = -1
	for i in range(_bag_rows.size()):
		var row: Dictionary = _bag_rows[i]
		var label_text := "%s x%d" % [str(row["name"]), int(row["held"])]
		_bag_pick.add_item(label_text)
		if bool(row.get("bound", false)):
			_bag_pick.set_item_disabled(i, true)
		elif first_listable < 0:
			first_listable = i
	if first_listable >= 0:
		_bag_pick.select(first_listable)
		# select() does not emit item_selected, so the ceiling is set here too.
		_on_bag_selected(first_listable)
	else:
		_bag_pick.tooltip_text = "No listable items in your bag."
		_apply_sell_gate()


## A picked bag row sets the quantity ceiling to what you HOLD: the box used to
## stay at 999 whatever the stack was, so the only feedback was a refusal.
func _on_bag_selected(index: int) -> void:
	if _qty != null and index >= 0 and index < _bag_rows.size():
		var held: int = maxi(1, int(_bag_rows[index].get("held", 1)))
		_qty.max_value = held
		_qty.value = clampi(_qty.value, 1, held)
	if _bag_pick != null and index >= 0 and index < _bag_rows.size():
		_bag_pick.tooltip_text = "Sell %s x%d" % [str(_bag_rows[index].get("name", "item")),
			maxi(1, int(_bag_rows[index].get("held", 1)))]
	_apply_sell_gate()


## The one reader of the sell gate. A disabled gold action always carries its
## reason in the hint line (on screen), the tooltip and the spoken description.
func _apply_sell_gate() -> void:
	var reason: String = ""
	if _bag_rows.is_empty():
		reason = SELL_EMPTY_REASON
	else:
		var index: int = _bag_pick.selected if _bag_pick != null else -1
		if index < 0 or index >= _bag_rows.size() or bool(_bag_rows[index].get("bound", false)):
			reason = SELL_BOUND_REASON
	if _list_btn != null:
		_list_btn.disabled = reason != ""
		_list_btn.tooltip_text = reason
		UIStyles.apply_accessibility(_list_btn, LIST_ACCESSIBLE,
			reason if reason != "" else LIST_READY_DESC, _list_btn.focus_mode)
	if _sell_hint != null:
		_sell_hint.text = reason
		_sell_hint.visible = reason != ""


## One BUY row: name, quantity, price, seller, and a button that buys.
func _listing_row(row: Dictionary) -> Control:
	var line := HBoxContainer.new()
	line.name = "Listing_%s" % str(row["id"])
	line.add_theme_constant_override("separation", UIStyles.space("sm"))

	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = "%s x%d" % [str(row["item_name"]), int(row["qty"])]
	line.add_child(label)

	var price := Label.new()
	price.text = "%d g" % int(row["price"])
	# A FIXED price column: at 56 the label grew with its own digits, so a
	# 1,000,000 g row pushed the seller and Buy button right while a 25 g row
	# left them left -- a jagged column. 88 fits seven digits and the unit.
	price.custom_minimum_size.x = 88.0
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	line.add_child(price)

	var seller := Label.new()
	seller.text = "by %s" % str(row["seller_name"])
	seller.clip_text = true
	seller.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	seller.custom_minimum_size.x = 120.0
	seller.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seller.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	# A bare name beside a price read as a second item column; "by" names the
	# column, and the tooltip carries the full name the 72 px box may clip.
	seller.mouse_filter = Control.MOUSE_FILTER_PASS
	seller.tooltip_text = "Sold by %s" % str(row["seller_name"])
	line.add_child(seller)

	var buy_btn := create_accessible_button("Buy", "Buy %s for %d gold" % [str(row["item_name"]), int(row["price"])])
	buy_btn.name = "Buy_%s" % str(row["id"])
	buy_btn.theme_type_variation = "PrimaryButton"
	_fit_tap_target(buy_btn)
	buy_btn.pressed.connect(_on_buy_pressed.bind(str(row["id"])))
	line.add_child(buy_btn)
	return line


## One CANCEL row for a listing of your own.
func _mine_row(row: Dictionary) -> Control:
	var line := HBoxContainer.new()
	line.name = "Mine_%s" % str(row["id"])
	line.add_theme_constant_override("separation", UIStyles.space("sm"))

	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = "%s x%d" % [str(row["item_name"]), int(row["qty"])]
	line.add_child(label)

	# Listing expiry (round 108): the row's own tooltip says when the offer ends.
	var ends_in: int = int(row.get("expires_in_sec", 0))
	if ends_in > 0:
		var hours_left: int = maxi(1, int(ceil(float(ends_in) / 3600.0)))
		label.tooltip_text = "Expires in about %d h" % hours_left

	var price := Label.new()
	price.text = "%d g" % int(row["price"])
	price.custom_minimum_size.x = 88.0
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	line.add_child(price)

	var cancel_btn := create_accessible_button("Take down", "Return %s to your bag" % str(row["item_name"]))
	cancel_btn.name = "Cancel_%s" % str(row["id"])
	cancel_btn.theme_type_variation = "GhostButton"
	_fit_tap_target(cancel_btn)
	cancel_btn.pressed.connect(_on_cancel_pressed.bind(str(row["id"])))
	line.add_child(cancel_btn)
	return line


## A second line under a for-sale row while it carries bids: the count and the
## top offer, plus Withdraw when the viewer holds an offer on it.
func _listing_bid_row(svc: Node, row: Dictionary) -> Control:
	var post_id := str(row.get("id", ""))
	var offers: Array = svc.offers_for(post_id)
	if offers.is_empty():
		return null
	var line := HBoxContainer.new()
	line.name = "Bids_%s" % post_id
	line.add_theme_constant_override("separation", UIStyles.space("sm"))
	var top_amount: int = int(offers[0].get("amount", 0))
	var summary := Label.new()
	summary.name = "BidSummary"
	summary.theme_type_variation = "CaptionLabel"
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.clip_text = true
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	summary.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	summary.text = "%d bid%s so far, top %d g" % [offers.size(), "" if offers.size() == 1 else "s", top_amount]
	line.add_child(summary)
	var mine: Dictionary = {}
	for entry in offers:
		if str(entry.get("bidder_id", "")) == _player_id:
			mine = entry
			break
	if mine.is_empty():
		return line
	var your_amount := int(mine.get("amount", 0))
	var yours := Label.new()
	yours.name = "YourBid"
	yours.theme_type_variation = "CaptionLabel"
	yours.clip_text = true
	yours.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	yours.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	yours.text = "Your bid: %d g" % your_amount
	line.add_child(yours)
	var withdraw := create_accessible_button("Withdraw",
		"Withdraw your %d gold offer on this listing" % your_amount)
	withdraw.name = "Withdraw_%s" % post_id
	withdraw.theme_type_variation = "GhostButton"
	_fit_tap_target(withdraw)
	withdraw.pressed.connect(_on_offer_withdraw_pressed.bind(post_id))
	line.add_child(withdraw)
	return line


## One Accept row per offer on a listing of your own, highest first.
func _mine_offer_rows(svc: Node, row: Dictionary) -> Array:
	var out: Array = []
	var post_id := str(row.get("id", ""))
	var offers: Array = svc.offers_for(post_id)
	for entry in offers:
		var bidder_id := str(entry.get("bidder_id", ""))
		var amount := int(entry.get("amount", 0))
		var bidder_name := str(entry.get("bidder_name", bidder_id))
		var offer_line := HBoxContainer.new()
		offer_line.name = "Offer_%s_%s" % [post_id, bidder_id]
		offer_line.add_theme_constant_override("separation", UIStyles.space("sm"))
		var bidder := Label.new()
		bidder.name = "Bidder"
		bidder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bidder.clip_text = true
		bidder.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		bidder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bidder.text = "%s offers %d g" % [bidder_name, amount]
		offer_line.add_child(bidder)
		var accept := create_accessible_button("Accept",
			"Accept %s's offer of %d gold" % [bidder_name, amount])
		accept.name = "AcceptOffer_%s_%s" % [post_id, bidder_id]
		accept.theme_type_variation = "GoldButton"
		_fit_tap_target(accept)
		accept.pressed.connect(_on_offer_accept_pressed.bind(post_id, bidder_id))
		offer_line.add_child(accept)
		out.append(offer_line)
	return out


## Keep the bid form in step with the board: one picker row per listing from
## another seller; hidden when none exists. The stepper floor is the listing
## price + 1 (or the current top offer + 1, whichever is higher).
func _refresh_bids(svc: Node, rows: Array) -> void:
	if _bid_section == null or _bid_pick == null:
		return
	var prev := ""
	if _bid_pick.selected >= 0 and _bid_pick.selected < _bid_posts.size():
		prev = str(_bid_posts[_bid_pick.selected].get("id", ""))
	_bid_pick.clear()
	_bid_posts = []
	for row in rows:
		if str(row.get("seller_id", "")) == _player_id:
			continue
		_bid_posts.append(row)
		_bid_pick.add_item("%s x%d (%d g)" % [str(row.get("item_name", "")), int(row.get("qty", 1)), int(row.get("price", 0))])
	_bid_section.visible = not _bid_posts.is_empty()
	if _bid_posts.is_empty():
		return
	var pick_index := 0
	for i in range(_bid_posts.size()):
		if str(_bid_posts[i].get("id", "")) == prev:
			pick_index = i
			break
	_bid_pick.select(pick_index)
	_on_bid_post_selected(pick_index)


## A picked listing sets the bid floor to its price + 1 and starts at the top
## offer + 1 when a higher bid already stands.
func _on_bid_post_selected(index: int) -> void:
	if _bid_stepper == null or index < 0 or index >= _bid_posts.size():
		return
	var row: Dictionary = _bid_posts[index]
	var price := int(row.get("price", 0))
	var top_offer := int(row.get("top_offer", 0))
	var floor_price: int = price + 1
	var ceiling: int = maxi(1000000, floor_price)
	_bid_stepper.min_value = floor_price
	_bid_stepper.max_value = ceiling
	_bid_stepper.value = clampi(maxi(floor_price, top_offer + 1), floor_price, ceiling)
	if _bid_pick != null:
		_bid_pick.tooltip_text = "Bid on %s: listing price %d gold." % [str(row.get("item_name", "item")), price]


func _clear(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


## ---------- presses -------------------------------------------------------

func _on_search_submitted(_text: String) -> void:
	refresh()


func _on_category_selected(_index: int) -> void:
	refresh()


func _on_buy_pressed(post_id: String) -> void:
	var svc := _market()
	if svc == null:
		return
	_show(svc.buy(_player_id, post_id))
	refresh()


func _on_cancel_pressed(post_id: String) -> void:
	var svc := _market()
	if svc == null:
		return
	_show(svc.cancel(_player_id, post_id))
	refresh()


func _on_list_pressed() -> void:
	var svc := _market()
	if svc == null:
		return
	var index: int = _bag_pick.selected if _bag_pick != null else -1
	if index < 0 or index >= _bag_rows.size():
		_show({"ok": false, "message": "Choose an item from your bag first."})
		return
	var row: Dictionary = _bag_rows[index]
	var units: int = _qty.value if _qty != null else 1
	var price: int = _price.value if _price != null else 1
	_show(svc.post(_player_id, str(row["item_id"]), units, price, _seller_display_name()))
	refresh()


func _on_collect_pressed() -> void:
	var svc := _market()
	if svc == null:
		return
	_show(svc.collect_proceeds(_player_id))
	refresh()


func _on_offer_pressed() -> void:
	var svc := _market()
	if svc == null:
		return
	var index: int = _bid_pick.selected if _bid_pick != null else -1
	if index < 0 or index >= _bid_posts.size():
		_show({"ok": false, "message": "Choose a listing to bid on first."})
		return
	var row: Dictionary = _bid_posts[index]
	var amount: int = _bid_stepper.value if _bid_stepper != null else 0
	_show(svc.place_offer(_player_id, str(row.get("id", "")), amount, _seller_display_name()))
	refresh()


func _on_offer_withdraw_pressed(post_id: String) -> void:
	var svc := _market()
	if svc == null:
		return
	_show(svc.withdraw_offer(_player_id, post_id))
	refresh()


func _on_offer_accept_pressed(post_id: String, bidder_id: String) -> void:
	var svc := _market()
	if svc == null:
		return
	_show(svc.accept_offer(_player_id, post_id, bidder_id))
	refresh()


func _show(answer: Dictionary) -> void:
	if _status == null:
		return
	_status.text = str(answer.get("message", ""))
	var ok := bool(answer.get("ok", false))
	_status.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)


## A fresh open starts on the neutral sentence and the muted ink: the last
## action's green or red sentence used to survive a close and greet the next
## open as if it had just happened.
func _reset_status() -> void:
	if _status == null:
		return
	_status.text = STATUS_DEFAULT
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)


## The test's read path: the row count the panel currently shows.
func row_count() -> int:
	return _results.get_child_count() if _results != null else -1


func my_row_count() -> int:
	return _my_posts.get_child_count() if _my_posts != null else -1


func status_line() -> String:
	return _status.text if _status != null else ""
