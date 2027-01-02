## ShopUI - NPC vendor buy/sell panel
## Opened when player interacts with a "vendor" NPC.
## Two tabs: Buy (catalog) and Sell (player inventory).
## Proximity auto-closes at 8m.
extends "res://ui/components/ui_panel.gd"
class_name ShopUI

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _notify_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null
const NPCOffering = preload("res://core/schemas/npc_offering.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const VendorService = preload("res://core/services/vendor_service.gd")
## The quantity control. A stock `SpinBox` was the round-109 vendor frame's
## last defect: engine-drawn ~8 px arrows outside the field, and no name on the
## a11y surface. One owner builds the stepper; this pane only reads its value.
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")


## Static instance -- one shop at a time
static var _instance: ShopUI = null
static func singleton() -> ShopUI:
	return _instance

## Open the shop by offering ref_id (e.g. "vendor_general").
## DialogService calls ShopUI.open_shop(shop_id); this facade loads
## the offering resource and forwards to open_for_offering().
static func open_shop(shop_id: String, player_id: String = "") -> void:
	var offering := load("res://data/npc_offerings/%s.tres" % shop_id) as NPCOffering
	if offering == null:
		push_warning("ShopUI.open_shop: no offering at res://data/npc_offerings/%s.tres" % shop_id)
		return
	open_for_offering(player_id, offering, null, Vector3.ZERO)

## Session state
var _offering: Resource = null
var _npc_data: Resource = null
var _npc_position: Vector3 = Vector3.ZERO
var _proximity_enabled: bool = false

## Tab state
enum Tab { BUY, SELL }
var _current_tab: Tab = Tab.BUY

## UI refs
var _tab_buy: Button
var _tab_sell: Button
var _tab_bar: HBoxContainer
var _qty_row: HBoxContainer
var _footer: HBoxContainer
var _leave_btn: Button
var _gold_label: Label
var _item_grid: GridContainer
var _scroll: ScrollContainer
var _sell_empty: CenterContainer
## A vendor with nothing on its shelf gets a card too, not a grid of dead
## cells. Shown only for a real vendor offering (see _refresh_grid).
var _buy_empty: CenterContainer
var _info_label: Label
## The till's own sentence when it refuses a ware. Its own line, told apart from
## the price by the caption rung, so a refusal can never push a price off the
## board (round 111: a wrapped refusal grew the pane past its seat).
var _note_label: Label
var _buy_btn: Button
var _sell_btn: Button
var _qty_stepper: QuantityStepper

## The whole-row cut's own guard (never re-enter while writing the body).
var _snapping: bool = false

## Selection state
var _catalog: Array[Dictionary] = []
var _sellable: Array[Dictionary] = []
var _selected_index: int = -1
var _selected_type: Tab = Tab.BUY

const COLS: int = 4
## THE AUTHORED MINIMUMS, and where the real number comes from. A cell, a tab
## stop and the footer row are TAP TARGETS: the number that decides is
## `UIStyles.tap_floor()` (the one physical law, measured on the GLASS this
## game is in -- 44 screen px), and these constants are only the pane's own
## floor under it. A literal here was the round-109 frame: 56-unit cells drew
## 35 px and 40-unit tabs drew 25 px beside the Guild pane's 45.
const SLOT_MIN: float = 56.0
const TAB_MIN: float = 36.0
const FOOTER_MIN: float = 44.0
## The scroll body's floor while it is MEASURED: three rows stay reachable
## even before the whole-row cut lands.
const SCROLL_FLOOR: float = 60.0
## The authored board, named ONCE: `set_panel_size` and the seat both read it.
const PANEL_W: float = 480.0
const PANEL_H: float = 580.0

## ============================================================================
## STATIC OPEN / CLOSE
## ============================================================================

static func open_for_offering(player_id: String, offering, npc_data, npc_pos: Vector3) -> void:
	if _instance == null:
		_instance = load("res://ui/components/shop_ui.gd").new()
		# A NAMED child: the panel stack is a tree other code walks by name
		# (`BankUI`, `GuildUI`, ...), so the shop is not an anonymous `@ShopUI@12`.
		_instance.name = "ShopUI"
		# add_child triggers _ready() in-tree, which builds the panel UI.
		# The previous manual _instance._ready() call ran BEFORE the node
		# was in the tree, so every get_node/absolute-path lookup inside
		# the panel build returned null (dead grid, no footer, no tabs).
		# THE HOST (round 109). The shop used to mount on the root Window, OUTSIDE
		# MenuManager's CanvasLayer, so the HUD (the character pane) drew OVER it:
		# the 800x450 frame read the vendor board underneath the Hero frame and its
		# own header. Mount it in the panel stack when that stack exists, so the
		# one z-law (HUD 100 < chat 300 < menus 350 < panels 500) holds here too.
		var host: Node = _panel_host()
		if host == null:
			return
		host.add_child(_instance)

	_instance._offering = offering
	_instance._npc_data = npc_data
	_instance._player_id = player_id
	_instance._npc_position = npc_pos
	_instance._proximity_enabled = true
	# Vendors are reachable by tap-target + long-press from well beyond
	# the 5m default, so the default threshold closed the shop the frame
	# after opening ("Moved too far" toast) whenever the player traded
	# from just outside melee range. 12m matches the practical
	# target-then-browse flow while still closing on real walk-aways.
	_instance.set_max_interact_distance(12.0)
	_instance._selected_index = -1
	_instance._current_tab = Tab.BUY
	_instance._load_catalog()
	_instance._load_sellable()
	_instance._refresh_tabs()
	_instance._refresh_grid()
	_instance._refresh_info()
	_instance.open(player_id)

static func close_shop() -> void:
	if _instance != null:
		_instance.close()
	_instance = null


## ============================================================================
## LIFECYCLE
## ============================================================================

## The node the board hangs under: the panel stack when there is one (so the
## HUD cannot draw over the shop), else the root window (script mode, a probe).
## STATIC: the open path is a static facade, and it is the only caller.
static func _panel_host() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var mm := tree.root.find_child("MenuManager", true, false)
	if mm is Node:
		return mm
	return tree.root

func _ready() -> void:
	super._ready()
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	set_title("Shop")
	set_interior_art("res://ui/textures/interiors/interior_storekeeper.webp")
	_setup_tabs()
	_setup_grid()
	_setup_footer()
	_reset_scroll_body()
	set_process(false)


## Build the base "Panel" node. UIPanel's default _setup_panel() is a
## no-op stub -- subclasses must create the named Panel themselves
## (see dialog_ui.gd). Without this, get_panel() returned null, so
## _setup_tabs() bailed and every _tab_buy/_grid/_gold_label refresh
## crashed on Nil (shop grid dead, no buy/sell possible).
func _setup_panel() -> void:
	set_title("Shop")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT (round 109). The board had no rect of its own: mounted as a
## bare Control, its 480x580 Panel centred on 0x0, so the 800x450 frame read
## the content CLIPPED at the left edge -- the subtitle drew as `TARTER
## PLAINS` (the S off-screen), prices as `749` for `1,749`, and the first item
## column sliced in half. `seat_board` is the base's ONE implementation (the
## Guild pane's seat); this pane only names its authored size. It also anchors
## the pane when its host is a CanvasLayer, which is what gives the `Overlay`
## scrim a rect (the frame showed the world undimmed behind the shop).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## ============================================================================
## SETUP
## ============================================================================

func _setup_tabs() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main := add_content_to_panel(panel)
	_tab_bar = UIStyles.create_tab_row([
		{"id": Tab.BUY, "name": "Buy"},
		{"id": Tab.SELL, "name": "Sell"}
	])
	_tab_bar.custom_minimum_size.y = _tab_height()
	main.add_child(_tab_bar)
	_tab_buy = _tab_bar.get_node("Tab0") as Button
	_tab_sell = _tab_bar.get_node("Tab1") as Button
	_tab_buy.pressed.connect(_on_tab_buy_pressed)
	_tab_sell.pressed.connect(_on_tab_sell_pressed)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_bar.add_child(spacer)

	# Gold row
	var gold_row := HBoxContainer.new()
	gold_row.name = "GoldRow"
	gold_row.custom_minimum_size.y = 28
	main.add_child(gold_row)

	var gold_lbl := Label.new()
	gold_lbl.text = "Gold: "
	gold_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	gold_row.add_child(gold_lbl)

	_gold_label = Label.new()
	_gold_label.text = "0"
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_row.add_child(_gold_label)

	# Scroll + grid
	_scroll = preload("res://ui/components/drag_scroll.gd").new()
	_scroll.name = "Scroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(_scroll)

	# An empty Sell tab is a message, not a blank shelf with scroll chrome.
	# The card swaps with the scroll body, so no empty box shows behind it.
	_sell_empty = _make_empty_state("Nothing to sell yet",
		"Items in your bag that this merchant buys will appear here.")
	_sell_empty.visible = false
	main.add_child(_sell_empty)
	# The Buy tab's own empty card: an empty shelf used to draw sixteen blank
	# cells with no word about why nothing was for sale.
	_buy_empty = _make_empty_state("No wares for sale",
		"This merchant has nothing to offer right now.", "BuyEmpty")
	_buy_empty.visible = false
	main.add_child(_buy_empty)
	# The whole-row cut rides the body's own resize: every layout that gives
	# the body a new height re-cuts it, so a row is never sliced in half.
	_scroll.resized.connect(_snap_scroll_body)

	var scroll_content := HBoxContainer.new()
	# The shelf spans the board: the row box and the grid take the scroll's
	# full width, and every cell expands sideways. Fixed 56 px square cells left
	# half the board blank and squeezed the lock chip over the item icon and the
	# stock number.
	scroll_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(scroll_content)

	_item_grid = GridContainer.new()
	_item_grid.name = "ItemGrid"
	_item_grid.columns = COLS
	# The grid's gap is STATED, not the theme default: the row pitch the
	# whole-row cut reads is the cell plus THIS gap, so the two can never
	# disagree about where a row ends.
	_item_grid.add_theme_constant_override("h_separation", UIStyles.space("xs"))
	_item_grid.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	_item_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_content.add_child(_item_grid)

	# Info label
	_info_label = Label.new()
	_info_label.name = "InfoLabel"
	_info_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_info_label.text = "Select an item"
	main.add_child(_info_label)

	# THE TILL'S OWN SENTENCE, ON ITS OWN LINE. It used to REPLACE the price, so
	# a level-1 hero could not read a price anywhere in the shop. The price and
	# total own the info line now, and the refusal follows here: one line each,
	# one caption tall, ellipsised if it is long -- the height is fixed, so a
	# refusal can never grow the board past its seat or clip the price.
	_note_label = Label.new()
	_note_label.name = "RefusalLabel"
	_note_label.theme_type_variation = "CaptionLabel"
	_note_label.visible = false
	_note_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_note_label.custom_minimum_size.y = UIStyles.font_rung("caption")
	main.add_child(_note_label)

	# The quantity row is its OWN row. The footer's three stops (Buy/Sell/Leave)
	# plus a stepper do not fit a 480-unit board beside a 4-column shelf, and a
	# squeezed stepper is exactly the stock control's defect: the round-109 frame
	# read its arrows outside the field. One row at the tap floor keeps every
	# part whole; the scroll body re-cuts itself to whole rows after the layout.
	_qty_row = HBoxContainer.new()
	_qty_row.name = "QtyRow"
	_qty_row.custom_minimum_size.y = _footer_height()
	_qty_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(_qty_row)

	var qty_lbl := Label.new()
	qty_lbl.text = "Qty"
	qty_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	qty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_qty_row.add_child(qty_lbl)

	_qty_stepper = QuantityStepper.new()
	_qty_stepper.name = "QtyStepper"
	_qty_stepper.min_value = 1
	# No ware is chosen yet, so the number has nowhere to climb: the ceiling
	# becomes the selected row's (`trade_ceiling`) on the click.
	_qty_stepper.max_value = 1
	_qty_stepper.value = 1
	_qty_stepper.value_changed.connect(_on_qty_changed)
	_qty_row.add_child(_qty_stepper)

	# Footer
	_footer = HBoxContainer.new()
	_footer.name = "Footer"
	_footer.custom_minimum_size.y = _footer_height()
	main.add_child(_footer)

	var expand := Control.new()
	expand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(expand)

	_buy_btn = Button.new()
	_buy_btn.name = "BuyButton"
	_buy_btn.text = "Buy"
	_buy_btn.theme_type_variation = "PrimaryButton"
	_buy_btn.custom_minimum_size = Vector2(90, _footer_height())
	_buy_btn.pressed.connect(_on_buy_pressed)
	_footer.add_child(_buy_btn)

	_sell_btn = Button.new()
	_sell_btn.name = "SellButton"
	_sell_btn.text = "Sell"
	_sell_btn.theme_type_variation = "GoldButton"
	_sell_btn.custom_minimum_size = Vector2(90, _footer_height())
	_sell_btn.pressed.connect(_on_sell_pressed)
	_footer.add_child(_sell_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "Leave"
	_leave_btn.theme_type_variation = "GhostButton"
	_leave_btn.custom_minimum_size = Vector2(90, _footer_height())
	_leave_btn.pressed.connect(_on_leave_pressed)
	_footer.add_child(_leave_btn)


func _setup_grid() -> void:
	# Pre-populate grid with empty slots. Skip when constructed without a
	# scene (get_panel() was null in _setup_tabs, so the grid never built).
	if _item_grid == null:
		return
	for i in range(COLS * 4):
		var slot := _make_slot(i)
		_item_grid.add_child(slot)

## Grow the slot pool to hold at least `needed` entries, in whole rows.
## The grid was fixed at COLS*4 slots and _refresh_grid silently truncated
## past that, so a by-category vendor whose shelf (armory, general store)
## exceeded 16 rows shipped a store where most stock could never be seen or
## bought. Slots are only ever added, never removed, so a click binding on
## an existing slot is never invalidated mid-session.
func _ensure_slot_count(needed: int) -> void:
	if _item_grid == null:
		return
	var have := _item_grid.get_child_count()
	if needed <= have:
		return
	var target := int(ceil(float(needed) / float(COLS))) * COLS
	for i in range(have, target):
		_item_grid.add_child(_make_slot(i))


func _setup_footer() -> void:
	pass  # handled in _setup_tabs


## ============================================================================
## TAB HANDLERS
## ============================================================================

func _on_tab_buy_pressed() -> void:
	_current_tab = Tab.BUY
	_selected_index = -1
	_selected_type = Tab.BUY
	if _qty_stepper != null:
		_qty_stepper.max_value = 1
		_qty_stepper.value = 1
	_refresh_tabs()
	_refresh_grid()
	_refresh_info()

func _on_tab_sell_pressed() -> void:
	_current_tab = Tab.SELL
	_selected_index = -1
	_selected_type = Tab.SELL
	if _qty_stepper != null:
		_qty_stepper.max_value = 1
		_qty_stepper.value = 1
	_refresh_tabs()
	_refresh_grid()
	_refresh_info()

## A centered empty card instead of a lone placeholder at the top of a blank
## shelf. The shop swaps this in for the scroll body on an empty Sell tab.
func _make_empty_state(title_text: String, hint_text: String, node_name: String = "SellEmpty") -> CenterContainer:
	var center := CenterContainer.new()
	center.name = node_name
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 280.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	# A wrapped Label with no authored width reports one character per line
	# as its minimum height (measured: 909 px on this card), so the hidden
	# empty state alone forced the 580-unit shop board past the frame. Pin the
	# wrap width to the card's inner width (280 minus the lg padding).
	hint.custom_minimum_size.x = 280.0 - float(UIStyles.space("lg")) * 2.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return center


## ============================================================================
## DATA LOADING
## ============================================================================

func _load_catalog() -> void:
	_catalog = []
	if _offering == null or _offering.type != "vendor":
		return
	var svc = VendorService.singleton()
	if svc:
		# Copy element-wise: the autoload's typed return degrades to a plain
		# Array across the service boundary, and assigning that to a typed
		# Array[Dictionary] throws "Cannot assign Array to Dictionary".
		# The BUYER goes to the shelf: without it the law answered for an
		# empty id (the level-1 rung) and every gated ware read locked for
		# a level-10 hero too.
		var raw = svc.get_catalog(_offering, _npc_data, _player_id)
		for entry in raw:
			if entry is Dictionary:
				_catalog.append(entry)
		svc.ensure_stock(_offering, _npc_data)

func _load_sellable() -> void:
	_sellable = []
	if _offering == null or _offering.type != "vendor":
		return
	var svc = VendorService.singleton()
	if svc:
		# Same cross-boundary typed-array guard as _load_catalog.
		var raw = svc.get_sellable_items(_player_id, _offering, _npc_data)
		for entry in raw:
			if entry is Dictionary:
				_sellable.append(entry)


## ============================================================================
## REFRESH
## ============================================================================

func _refresh_tabs() -> void:
	# The group unpresses the other tab; the TabButton variation paints the
	# active stop, so no colour is overridden here.
	_tab_buy.button_pressed = (_current_tab == Tab.BUY)
	_tab_sell.button_pressed = (_current_tab == Tab.SELL)

	_buy_btn.visible = (_current_tab == Tab.BUY)
	_sell_btn.visible = (_current_tab == Tab.SELL)

func _refresh_grid() -> void:
	# Clear existing items (keep slot containers)
	for i in range(_item_grid.get_child_count()):
		var slot: PanelContainer = _item_grid.get_child(i)
		var icon: TextureRect = _slot_icon(slot)
		var qty: Label = slot.get_node_or_null("Qty")
		var sel: TextureRect = slot.get_node_or_null("Selected")
		var chip: Label = slot.get_node_or_null("Lock")
		if icon:
			icon.texture = null
			icon.visible = false
		if qty:
			qty.visible = false
		if sel:
			sel.visible = false
		if chip:
			chip.visible = false
		slot.tooltip_text = ""
		# An empty cell must not keep the ware it held a refresh ago: a name
		# read off the wrong row is worse than no row at all.
		if "accessibility_name" in slot:
			slot.set("accessibility_name", "")

	var items: Array = (_catalog if _current_tab == Tab.BUY else _sellable)
	var sell_empty: bool = _current_tab == Tab.SELL and items.is_empty()
	# Gated on a real vendor offering: a pane built without one (the layout
	# probes) keeps its grid laid out, so the cell-size legs still measure it.
	var buy_empty: bool = _current_tab == Tab.BUY and items.is_empty() and _offering != null
	if _buy_empty != null:
		_buy_empty.visible = buy_empty
	if _sell_empty != null:
		_sell_empty.visible = sell_empty
	if _scroll != null:
		_scroll.visible = not (sell_empty or buy_empty)
	_ensure_slot_count(items.size())
	var slot_idx := 0
	for i in range(items.size()):
		if slot_idx >= _item_grid.get_child_count():
			break
		var entry: Dictionary = items[i]
		var item: Resource = entry.get("item")
		if item == null:
			continue

		var slot: PanelContainer = _item_grid.get_child(slot_idx)
		var icon: TextureRect = _slot_icon(slot)
		var qty: Label = slot.get_node_or_null("Qty")
		var sel: TextureRect = slot.get_node_or_null("Selected")
		var chip: Label = slot.get_node_or_null("Lock")
		# A cell is a control a finger picks, so it answers a NAME: the ware's
		# own. Without one the slot was not on the a11y surface at all (an
		# unannotated PanelContainer is not actionable), so a screen reader --
		# and a rig, which acts by the same handle -- could not pick a ware.
		UIStyles.apply_accessibility(slot, str(item.get("display_name")), "Select this ware", Control.FOCUS_NONE)

		if icon:
			icon.texture = _load_item_icon(item)
			icon.visible = true
		if _current_tab == Tab.BUY:
			# The reason is the till's own sentence; a progression gate also
			# gets the chip. An empty reason means the row is buyable now.
			var reason := str(entry.get("refusal", ""))
			if reason != "":
				slot.tooltip_text = reason
			if chip:
				chip.visible = bool(entry.get("locked", false))
		if qty:
			var stack: int = entry.get("quantity") if entry.has("quantity") else (entry.get("stock") if entry.has("stock") else 1)
			# 9999 is the unlimited-vendor sentinel, not a real count: printing
			# it on every card was noise over the icon. A finite stack still shows.
			var finite_stack: bool = stack > 1 and stack < 9999
			qty.text = str(stack) if finite_stack else ""
			qty.visible = finite_stack

		if slot.gui_input.is_connected(_on_slot_input):
			slot.gui_input.disconnect(_on_slot_input)
		slot.gui_input.connect(_on_slot_input.bind(slot_idx, _current_tab))
		slot_idx += 1
	_apply_buy_state(_selected_entry())
	# The grid just changed shape (the shelf grew a row): cut the body again
	# after this frame's layout, not against the old one.
	call_deferred("_snap_scroll_body")

## The entry the cursor is on ({} when nothing is selected or the tab moved
## past the end -- a stale index must not read another row's verdict).
func _selected_entry() -> Dictionary:
	var items: Array = (_catalog if _selected_type == Tab.BUY else _sellable)
	if _selected_index < 0 or _selected_index >= items.size():
		return {}
	return items[_selected_index]


## A row is buyable exactly when its reason is empty -- the shelf's read IS
## the till's read, so the button can never offer a purchase the till refuses.
##
## The reason is asked at the QUANTITY the stepper proposes, not at one unit:
## the till charges `unit * qty`, so a 600-gold ware at qty 2 costs 1200, and a
## hero holding 1000 used to read an ENABLED Buy and learn that only at the
## click. `_trade_refusal` is where the quantity enters the question.
func can_buy(entry: Dictionary) -> bool:
	return not entry.is_empty() and _trade_refusal(entry) == ""


## WHY the trade the stepper proposes would be refused, in the till's own words.
##
## The row's `refusal` is the service's answer for ONE unit; this escalates it
## with the quantity on the stepper. A pane with no player has no purse to read,
## so it claims nothing -- an unknown purse is not a shortfall.
func _trade_refusal(entry: Dictionary) -> String:
	if entry.is_empty():
		return ""
	var why := str(entry.get("refusal", ""))
	if why != "":
		return why
	if _player_id.is_empty():
		return ""
	var qty: int = _qty_stepper.value if _qty_stepper else 1
	var unit: int = int(entry.get("price", 0)) if entry.has("price") else 0
	var cid := str(entry.get("currency", ""))
	var have := _wallet_balance(cid)
	var need := unit * maxi(1, qty)
	if have >= need:
		return ""
	return VendorService.shortfall_sentence(need, have, cid, _currency_label(cid))


## HOW MUCH THE TRADE IS SHORT, in the ware's own currency (0 when the purse
## covers it, when the pane has no purse to read, or when the till refused for
## another reason). The Buy button states this number: a greyed stop with no
## reason reads as a broken button, and the press used to be the only way to
## learn the till said no.
func _shortfall(entry: Dictionary) -> int:
	if entry.is_empty() or _player_id.is_empty():
		return 0
	if str(entry.get("refusal", "")) != "":
		return 0
	var qty: int = _qty_stepper.value if _qty_stepper else 1
	var unit: int = int(entry.get("price", 0)) if entry.has("price") else 0
	var need := unit * maxi(1, qty)
	var have := _wallet_balance(str(entry.get("currency", "")))
	return maxi(0, need - have)

## THE MOST ONE TRADE MAY MOVE: the shelf's stock, capped by the ware's own
## `stack_size` -- the unit a purchase can actually land in (InventoryComponent
## adds at most one stack per slot). The stock alone was the round-111 frame's
## defect: an unlimited vendor stocks 9999, a ceiling no hand can reach and no
## stack can hold. Never below 1, so the number between the stops is always
## reachable; a row that is sold out is refused by the till anyway.
func trade_ceiling(entry: Dictionary) -> int:
	if entry.is_empty():
		return 1
	var stock: int = int(entry.get("quantity", 1)) if entry.has("quantity") else int(entry.get("stock", 1))
	var item: Resource = entry.get("item")
	var stack: int = 1
	if item != null and "stack_size" in item:
		stack = int(item.stack_size)
	return clampi(mini(stock, stack), 1, 9999)


func _apply_buy_state(entry: Dictionary) -> void:
	if _buy_btn == null:
		return
	_buy_btn.disabled = (_current_tab == Tab.BUY) and not can_buy(entry)
	if _current_tab == Tab.BUY:
		# THE STOP SAYS WHY. A greyed 'Buy' with no number is indistinguishable
		# from a broken button, and the press used to be the only way to hear the
		# till refuse. The label carries the shortfall, the tooltip and the
		# accessible description carry the whole sentence.
		var short := _shortfall(entry)
		var label: String = ("Need %d more" % short) if short > 0 else "Buy"
		if _buy_btn.text != label:
			_buy_btn.text = label
		_buy_btn.custom_minimum_size.x = 120.0 if short > 0 else 90.0
		var why := _trade_refusal(entry)
		_buy_btn.tooltip_text = why
		UIStyles.apply_accessibility(_buy_btn, label,
			why if why != "" else "Buy one trade of the selected ware")
	if _sell_btn != null:
		# THE STOP SAYS WHY, the way Buy does. A merchant that will not take a ware
		# used to be a lit Sell that failed at the till with a sentence the pane had
		# no room to show before the press.
		var sell_why := _sell_refusal(entry) if _current_tab == Tab.SELL else ""
		_sell_btn.disabled = (_current_tab == Tab.SELL) and (_sellable.is_empty() or sell_why != "")
		if _current_tab == Tab.SELL:
			var sell_label: String = "Won't buy" if sell_why != "" else "Sell"
			if _sell_btn.text != sell_label:
				_sell_btn.text = sell_label
			_sell_btn.custom_minimum_size.x = 120.0 if sell_why != "" else 90.0
			_sell_btn.tooltip_text = sell_why
			UIStyles.apply_accessibility(_sell_btn, sell_label,
				sell_why if sell_why != "" else "Sell the selected ware")

## WHY the merchant will not take this trade back: the service's own sentence
## (`VendorService.sell_refusal`) at the stepper's quantity, or "" when the sale
## would go through. A pane with no purse or no player claims nothing.
func _sell_refusal(entry: Dictionary) -> String:
	if entry.is_empty() or _player_id.is_empty() or _offering == null:
		return ""
	var svc = VendorService.singleton()
	if svc == null or not svc.has_method("sell_refusal"):
		return ""
	var item: Resource = entry.get("item")
	if item == null:
		return ""
	var qty: int = _qty_stepper.value if _qty_stepper else 1
	return str(svc.sell_refusal(_player_id, _offering, _npc_data, item, qty))

## The refusal line: the till's sentence, or nothing.
func _set_note(text: String) -> void:
	if _note_label == null:
		return
	_note_label.text = text
	_note_label.visible = text != ""


func _refresh_info() -> void:
	_refresh_gold()
	if _selected_index < 0:
		if _current_tab == Tab.SELL and _sellable.is_empty():
			# The empty card already says it; a second copy on the info line
			# read as a stutter.
			_info_label.text = ""
		elif _current_tab == Tab.BUY and _offering != null and _catalog.is_empty():
			# The empty card already says it; a second copy on the info line
			# read as a stutter.
			_info_label.text = ""
		else:
			_info_label.text = "Select an item"
		_set_note("")
		_apply_buy_state({})
		return

	var items: Array = (_catalog if _selected_type == Tab.BUY else _sellable)
	if _selected_index >= items.size():
		_info_label.text = "Select an item"
		_set_note("")
		_apply_buy_state({})
		return

	var entry: Dictionary = items[_selected_index]
	var item: Resource = entry.get("item")
	if item == null:
		return

	# `Resource.has()` does not exist: the old read threw a SCRIPT ERROR here
	# on every selection, so the info line never left "Select an item" and
	# the reason could not have been shown even if a row had carried one.
	var name: String = str(item.get("display_name"))
	if name == "":
		name = "Unknown"
	var price: int = int(entry.get("price", 0)) if entry.has("price") else 0
	var qty: int = _qty_stepper.value if _qty_stepper else 1
	var total: int = price * qty

	if _selected_type == Tab.BUY:
		# THE PRICE AND THE TOTAL COME FIRST, ALWAYS. A refusal used to REPLACE
		# the price, so a level-1 hero read "requires level 7" and no number at
		# all -- but the one thing a shop must say is what the ware costs and
		# what N of them cost. The refusal is still the till's own sentence,
		# kept whole AFTER the price, because it says why the number cannot be
		# paid today, not what the number is.
		var line := ""
		# Non-gold catalog entries (the ledger wares: junker scrip, concord
		# sigils) price BY the entry's own currency and quote the purse spend
		# through the unified ledger's get_currency_amount.
		var cid := str(entry.get("currency", ""))
		if cid.is_empty() or cid == "currency_gold":
			line = "%s -- %d gold each (total: %d)" % [name, price, total]
		else:
			var label := _currency_label(cid)
			var have := _wallet_balance(cid)
			line = "%s -- %d %s each (you have %d, total: %d)" % [name, price, label, have, total]
		# Quartermaster lines (round 25): the rank gate, the offer cadence
		# (one-time or repeatable) and the top-rank discount reason for the
		# different price are all in words beside the price.
		var rank_name := str(entry.get("rank_name", ""))
		if int(entry.get("min_rank", 0)) > 0 and rank_name != "":
			line += "  Rank required: %s." % rank_name
		if bool(entry.get("one_time", false)):
			line += "  One-time offering."
		elif str(entry.get("faction_id", "")) != "":
			line += "  Repeatable."
		var discount_reason := str(entry.get("discount_reason", ""))
		if discount_reason != "":
			line += "  " + discount_reason + "."
		_info_label.text = line
		# The refusal line answers the TRADE, not the single unit: at qty 2 the
		# till charges twice the unit price, so that is the sum the note judges
		# (and the sum the Buy button is gated on).
		var trade_why := _trade_refusal(entry)
		_set_note(trade_why if trade_why != "" else discount_reason)
	else:
		var owned: int = int(entry.get("quantity", 1)) if entry.has("quantity") else 1
		var sell_why := _sell_refusal(entry)
		# A REFUSED SALE QUOTES NO PRICE. The shelf stamps a soulbound ware with the
		# price the ladder would pay, but `sell_item` will never pay it -- so the line
		# promised coin the transaction refuses to fetch. The line says WHAT (no sale,
		# and how many you hold); the note says WHY, in the law's own words. A ware the
		# merchant will take keeps the price it really pays.
		if sell_why != "":
			_info_label.text = "%s -- the merchant will not buy this ware (you have %d)" % [name, owned]
		else:
			_info_label.text = "%s -- %d gold each (you have %d, total: %d)" % [name, price, owned, total]
		_set_note(sell_why)
	_apply_buy_state(entry)
	# The line and the note just changed the body's height, so the whole-row cut
	# runs again AFTER this frame's layout -- a cut measured before the note
	# appeared leaves the body a note taller than a whole number of rows.
	call_deferred("_snap_scroll_body")


func _refresh_gold() -> void:
	if _player_id.is_empty():
		_gold_label.text = "0"
		return
	var tree := Engine.get_main_loop() as SceneTree
	var inv_service := tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null
	if inv_service:
		# InventoryService is an autoload instance; call get_gold on it
		# directly (there is no .singleton() accessor on the script).
		# The ONE purse: gold is the default currency id on the wallet.
		var gold: int = _wallet_balance("")
		_gold_label.text = str(gold)
	else:
		_gold_label.text = "0"

## The unified ledger's balance for any currency ("" = gold).
func _wallet_balance(cid: String) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	var inv_service := tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null
	if inv_service == null or not inv_service.has_method("get_inventory"):
		return 0
	var inv = inv_service.get_inventory(_player_id)
	if inv == null or not is_instance_valid(inv) or not inv.has_method("get_currency_amount"):
		return 0
	return int(inv.get_currency_amount(cid))

## DataService display_name for a currency id (the id itself as fallback).
func _currency_label(cid: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var data_service := tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null
	if data_service != null and data_service.has_method("get_currency"):
		var cd = data_service.get_currency(cid)
		if cd != null and "display_name" in cd and str(cd.display_name) != "":
			return str(cd.display_name)
	return cid


## ============================================================================
## SLOT FACTORY
## ============================================================================

## A cell is a tap target: the floor decides, the authored minimum is only the
## pane's own lower bound. ONE answer, read by the cell, the icon and the row
## pitch the whole-row cut measures.
func _slot_size() -> float:
	return maxf(SLOT_MIN, UIStyles.tap_floor())

## The measured row heights: the authored floor or the live glass floor,
## whichever is taller. Read fresh everywhere a stop is sized.
func _tab_height() -> float:
	return maxf(TAB_MIN, UIStyles.tap_floor())

func _footer_height() -> float:
	return maxf(FOOTER_MIN, UIStyles.tap_floor())

## UIPanel calls this at open() and on every root resize / interface zoom.
## The tabs, footer, buttons and shelf cells used to be sized from
## tap_floor() once at boot: a window that changed after boot kept the old
## floor (a phone-sized boot froze oversized stops on the desktop canvas, and
## a shrunk window kept cells under the finger floor). Re-read the floor,
## resize every stop and re-cut the scroll body to the new row pitch.
func refresh_floor_chip_sizes() -> void:
	super.refresh_floor_chip_sizes()
	if _tab_bar != null and is_instance_valid(_tab_bar):
		_tab_bar.custom_minimum_size.y = _tab_height()
	if _qty_row != null and is_instance_valid(_qty_row):
		_qty_row.custom_minimum_size.y = _footer_height()
	if _footer != null and is_instance_valid(_footer):
		_footer.custom_minimum_size.y = _footer_height()
	for btn in [_buy_btn, _sell_btn, _leave_btn]:
		if btn != null and is_instance_valid(btn):
			btn.custom_minimum_size = Vector2(90.0, _footer_height())
	if _item_grid != null and is_instance_valid(_item_grid):
		var cell: float = _slot_size()
		for child in _item_grid.get_children():
			var slot := child as Control
			if slot == null:
				continue
			slot.custom_minimum_size = Vector2(cell, cell)
			_layout_slot(slot)
	if _scroll != null and is_instance_valid(_scroll) and _scroll.visible:
		_reset_scroll_body()
		_snap_scroll_body.call_deferred()
## The distance from one row's top to the next: the cell plus the grid's own
## stated gap. The grid's `v_separation` is set from the same rung in
## `_setup_tabs`, so a row edge is one number.
func _row_pitch() -> float:
	return _slot_size() + float(UIStyles.space("xs"))

## Put the body back to a measured floor before a cut. A body left at the last
## cut is never re-measured, so a bigger glass would keep the small pane's rows
## (the character pane's shrink-loop lesson, same shape).
func _reset_scroll_body() -> void:
	if _scroll == null:
		return
	_scroll.custom_minimum_size.y = SCROLL_FLOOR
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

## THE WHOLE-ROW CUT: the 800x450 frame read the last item row as a slice
## under `Select an item`, because the body took whatever height was left. The
## bag wears the SAME law (`UIStyles.snap_body_height`); the pitch is this
## pane's own (one number above), never a literal.
func _snap_scroll_body() -> void:
	if _scroll == null or _snapping or not _scroll.visible:
		return
	var pitch: float = _row_pitch()
	if pitch <= 0.0:
		return
	var panel := get_panel()
	if panel == null:
		return
	# THE ROOM IS READ FROM THE SEAT AND THE MINIMA, NEVER FROM THE LIVE BODY
	# HEIGHT. The body's size is a transient during a viewport change: the shop
	# is open while the glass rotates, the panel still carries the portrait
	# height for a frame, and latching THAT number (the old code read
	# `_scroll.size.y`) either grew the scroll's minimum until the board was
	# stuck ~640 tall with the footer cut off, or collapsed it to one row on a
	# brief dip, filling FILL and leaving the rest of the board blank. Both were
	# stable broken states. Here the height the board takes at this glass is
	# computed the way `seat_board` computes it (authored seat, capped), and the
	# chrome is the panel's own minimum minus the shelf's minimum -- numbers that
	# do not depend on any frame order.
	var box_h: float = size.y
	if box_h <= 0.0:
		box_h = get_viewport_rect().size.y
	if box_h <= 0.0:
		return
	var board_h: float = minf(_seat_authored.y, box_h * _seat_cap)
	# Chrome = everything on the board that is not the shelf: the panel's own
	# stylebox margins plus the content box's minimum minus the shelf's. The
	# panel's combined minimum is NOT usable here: `seat_board` pins the panel's
	# `custom_minimum_size` to the whole board, so it says 580 even when the
	# content only needs 340.
	var main_box := panel.get_node_or_null("Main") as Control
	if main_box == null:
		return
	var margins: float = 0.0
	var sheet: StyleBox = panel.get_theme_stylebox("panel")
	if sheet != null:
		margins = sheet.get_content_margin(SIDE_TOP) + sheet.get_content_margin(SIDE_BOTTOM)
	var chrome: float = margins + main_box.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
	var room: float = board_h - chrome
	var snapped: float = UIStyles.snap_body_height(room, pitch)
	if snapped < pitch or snapped >= room - 0.5:
		# A whole number of rows fits exactly (or not one row fits): keep the
		# body EXPAND at its floor and let the VBox give it the room.
		_snapping = true
		_scroll.custom_minimum_size.y = SCROLL_FLOOR
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_snapping = false
		return
	# A PARTIAL ROW: cut to whole rows and lock the body there, so the footer
	# sits right under the last whole row instead of under a sliced one.
	_snapping = true
	_scroll.custom_minimum_size.y = snapped
	# Fill, never expand: an expanding body is stretched back to the half row
	# the cut just removed, and the next resize cuts it again -- a loop.
	_scroll.size_flags_vertical = Control.SIZE_FILL
	_snapping = false

func _make_slot(index: int) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.name = "Slot_%d" % index
	var cell: float = _slot_size()
	slot.custom_minimum_size = Vector2(cell, cell)
	# Grow sideways to fill the shelf (height stays the square cell).
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	slot.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))

	# The icon lives in its own margin box so it can be centred in the space the
	# lock chip and the stock number leave free. A PanelContainer lays every
	# direct child at full rect, so a direct icon was always centred in the
	# whole cell and the top-left chip sat on its corner. The box's margins are
	# set by `_layout_slot` from the slot's real size and again on every resize.
	var icon_box := MarginContainer.new()
	icon_box.name = "IconBox"
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(icon_box)

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.visible = false
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_box.add_child(icon)

	var qty_lbl := Label.new()
	qty_lbl.name = "Qty"
	qty_lbl.visible = false
	# The slot is a PanelContainer: it lays every child out at full rect, so
	# anchors are ignored. Align the text inside that rect instead, or the
	# stock number draws over the icon's top-left corner.
	qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	qty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	# Fill the cell's inner rect: a Label's default vertical flag is
	# SHRINK_CENTER, which centred the 14 px text line in the cell instead of
	# putting it in the bottom-right corner.
	qty_lbl.size_flags_vertical = Control.SIZE_FILL
	qty_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qty_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	qty_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	slot.add_child(qty_lbl)

	# The lock chip: a compact top-left badge sized to its own text, not a bar
	# across the cell. The Label stays the named visible control the shop and
	# its readers read; a Panel behind it (`show_behind_parent`) paints the
	# chip. `_layout_slot` sizes the badge from the caption font.
	var lock_chip := Label.new()
	lock_chip.name = "Lock"
	lock_chip.visible = false
	lock_chip.text = "Locked"
	lock_chip.theme_type_variation = "CaptionLabel"
	lock_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lock_chip.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# Fill the cell's inner rect so the chip sits in the top-left CORNER (the
	# Label's default vertical flag is SHRINK_CENTER, which floated it in the
	# middle of the cell).
	lock_chip.size_flags_vertical = Control.SIZE_FILL
	lock_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A transparent padded box gives the text its inset inside the chip below.
	lock_chip.add_theme_stylebox_override("normal", UIStyles.create_panel_style(
		Color.TRANSPARENT, Color.TRANSPARENT, 0, "none", "xs"))
	slot.add_child(lock_chip)

	var lock_badge := Panel.new()
	lock_badge.name = "LockBadge"
	lock_badge.show_behind_parent = true
	lock_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock_badge.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border_highlight, 1, "sm", "xs"))
	lock_chip.add_child(lock_badge)

	var sel := TextureRect.new()
	sel.name = "Selected"
	sel.visible = false
	sel.set_anchors_preset(Control.PRESET_FULL_RECT)
	slot.add_child(sel)

	slot.resized.connect(_layout_slot.bind(slot))
	_layout_slot(slot)
	return slot


## The icon of a shelf cell. It lives under `IconBox` (a margin box), not
## directly under the slot, so every reader goes through this one lookup.
func _slot_icon(slot: Control) -> TextureRect:
	if slot == null or not is_instance_valid(slot):
		return null
	return slot.find_child("Icon", true, false) as TextureRect


## Lay a shelf cell out from its real size: the lock chip is sized to its own
## text in the top-left corner, the stock number keeps the bottom-right
## corner, and the icon is centred in the space those two leave free -- right
## of the chip and left of the stock number, or below the chip and left of the
## stock number, whichever gives the larger icon. Runs on every slot resize,
## so a window change or a flex column width re-reads the same law.
func _layout_slot(slot: Control) -> void:
	if slot == null or not is_instance_valid(slot):
		return
	var chip := slot.get_node_or_null("Lock") as Label
	var badge := chip.get_node_or_null("LockBadge") as Control if chip != null else null
	var box := slot.get_node_or_null("IconBox") as MarginContainer
	if chip == null or badge == null or box == null:
		return
	var pad: float = float(UIStyles.space("xs"))
	var chip_font: Font = chip.get_theme_font("font")
	var chip_size: int = chip.get_theme_font_size("font_size")
	var text_w: float = chip_font.get_string_size(chip.text, HORIZONTAL_ALIGNMENT_LEFT, -1, chip_size).x if chip_font != null else 0.0
	var chip_w: float = ceilf(text_w) + pad * 2.0
	var chip_h: float = float(UIStyles.font_rung("small") + UIStyles.space("sm"))
	badge.position = Vector2.ZERO
	badge.size = Vector2(chip_w, chip_h)
	var qty := slot.get_node_or_null("Qty") as Label
	var qty_font: Font = qty.get_theme_font("font") if qty != null else null
	var qty_size: int = qty.get_theme_font_size("font_size") if qty != null else UIStyles.font_rung("caption")
	var qty_w: float = qty_font.get_string_size("000", HORIZONTAL_ALIGNMENT_LEFT, -1, qty_size).x if qty_font != null else float(qty_size) * 2.0
	var qty_reserve: float = ceilf(qty_w) + pad
	var inner_w: float = slot.size.x - pad * 2.0
	var inner_h: float = slot.size.y - pad * 2.0
	if inner_w <= 0.0 or inner_h <= 0.0:
		box.add_theme_constant_override("margin_left", 0)
		box.add_theme_constant_override("margin_top", 0)
		box.add_theme_constant_override("margin_right", 0)
		box.add_theme_constant_override("margin_bottom", 0)
		return
	var side_free: float = inner_w - chip_w - qty_reserve
	var under_free: float = minf(inner_w - qty_reserve, inner_h - chip_h)
	if side_free >= under_free:
		box.add_theme_constant_override("margin_left", int(ceilf(chip_w)))
		box.add_theme_constant_override("margin_top", 0)
		box.add_theme_constant_override("margin_right", int(ceilf(qty_reserve)))
		box.add_theme_constant_override("margin_bottom", 0)
	else:
		box.add_theme_constant_override("margin_left", 0)
		box.add_theme_constant_override("margin_top", int(ceilf(chip_h)))
		box.add_theme_constant_override("margin_right", int(ceilf(qty_reserve)))
		box.add_theme_constant_override("margin_bottom", 0)


## ============================================================================
## SLOT INPUT
## ============================================================================

func _on_slot_input(event: InputEvent, slot_idx: int, tab: Tab) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select_slot(slot_idx, tab)


func _select_slot(index: int, tab: Tab) -> void:
	# Deselect old
	if _selected_index >= 0:
		var old_slot: PanelContainer = _item_grid.get_child(_selected_index)
		if old_slot:
			var old_sel: TextureRect = old_slot.get_node_or_null("Selected")
			if old_sel:
				old_sel.visible = false
			var style: StyleBoxFlat = old_slot.get_theme_stylebox("panel")
			if style:
				style.border_color = UIStyles.COLORS.border

	_selected_index = index
	_selected_type = tab

	# Highlight new
	var items: Array = (_catalog if tab == Tab.BUY else _sellable)
	if index >= items.size():
		return
	var slot: PanelContainer = _item_grid.get_child(index)
	if slot:
		var sel: TextureRect = slot.get_node_or_null("Selected")
		if sel:
			sel.visible = true
			# ONE overlay child per cell: the old code added a fresh ColorRect
			# on every selection (the chosen cell stacked translucent copies)
			# and the rect took pointer input, so a selected cell could not be
			# picked again. The tint is the palette's own info blue at 0.3.
			var overlay := sel.get_node_or_null("SelOverlay") as ColorRect
			if overlay == null:
				overlay = ColorRect.new()
				overlay.name = "SelOverlay"
				overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
				overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
				sel.add_child(overlay)
			var info: Color = UIStyles.COLORS.info
			overlay.color = Color(info.r, info.g, info.b, 0.3)
		var style: StyleBoxFlat = slot.get_theme_stylebox("panel")
		if style:
			style.border_color = UIStyles.COLORS.accent

	# The row's stock AND the ware's own stack are the stepper's ceiling. The
	# stepper clamps on both ends itself, so a stale maximum cannot put the
	# number past the shelf or past one stack.
	var entry: Dictionary = items[index]
	var max_qty: int = trade_ceiling(entry) if tab == Tab.BUY else int(entry.get("quantity", 1) if entry.has("quantity") else 1)
	if _qty_stepper:
		_qty_stepper.max_value = max_qty
		_qty_stepper.value = mini(_qty_stepper.value, max_qty)

	_refresh_info()


## ============================================================================
## ACTIONS
## ============================================================================

func _on_buy_pressed() -> void:
	if _selected_index < 0 or _selected_type != Tab.BUY:
		show_notification("Select an item to buy", false)
		return
	if _offering == null:
		show_notification("Shop unavailable", false)
		return
	var svc = VendorService.singleton()
	if svc == null:
		show_notification("Shop unavailable", false)
		return

	var entry: Dictionary = _catalog[_selected_index]
	var item: Resource = entry.get("item")
	if item == null:
		return
	if not can_buy(entry):
		# THE TILL'S OWN SENTENCE, not a generic line: a shortfall's reason lives in
		# `_trade_refusal`, never in the row's `refusal` (which is empty for it).
		var why := _trade_refusal(entry)
		show_notification(why if why != "" else "That ware cannot be bought", false)
		return

	var qty: int = _qty_stepper.value if _qty_stepper else 1
	var result: Dictionary = svc.buy_item(_player_id, _offering, _npc_data, item.id, qty)
	if result.get("success"):
		show_notification(result.get("message") if result.has("message") else "Purchased!")
		_load_catalog()
		_refresh_grid()
		_refresh_info()
	else:
		show_notification(result.get("message") if result.has("message") else "Purchase failed", false)


func _on_sell_pressed() -> void:
	if _selected_index < 0 or _selected_type != Tab.SELL:
		show_notification("Select an item to sell", false)
		return
	if _offering == null:
		show_notification("Shop unavailable", false)
		return
	var svc = VendorService.singleton()
	if svc == null:
		show_notification("Shop unavailable", false)
		return

	var entry: Dictionary = _sellable[_selected_index]
	var item: Resource = entry.get("item")
	if item == null:
		return

	# REFUSED AT THE PRESS, not only at the till: the stop is greyed on the same
	# sentence, so this door is the keyboard/scripted path and it must say the same
	# words rather than a generic "Sale failed".
	var refuse := _sell_refusal(entry)
	if refuse != "":
		show_notification(refuse, false)
		_refresh_info()
		return

	var qty: int = _qty_stepper.value if _qty_stepper else 1
	var slot: int = entry.get("slot") if entry.has("slot") else 0
	var result: Dictionary = svc.sell_item(_player_id, _offering, _npc_data, item.id, slot, qty)
	if result.get("success"):
		show_notification(result.get("message") if result.has("message") else "Sold!")
		_load_sellable()
		if _selected_index >= _sellable.size():
			_selected_index = -1
		_refresh_grid()
		_refresh_info()
	else:
		show_notification(result.get("message") if result.has("message") else "Sale failed", false)


func _on_leave_pressed() -> void:
	close()


func _on_qty_changed(_value: int) -> void:
	_refresh_info()


## ============================================================================
## OPEN / CLOSE
## ============================================================================

func _on_open() -> void:
	_seat_in_canvas()
	_reset_scroll_body()
	_load_catalog()
	_load_sellable()
	_refresh_gold()
	# The tab row and the footer verbs follow the open tab. The static vendor
	# path called this before open(); a plain open() (menu/hotkey) did not, so
	# both Buy and Sell drew at once until a tab was clicked.
	_refresh_tabs()
	_refresh_grid()
	_refresh_info()
	set_process(_proximity_enabled)


func _on_close() -> void:
	# Handle restock on close
	if _offering != null and _offering.type == "vendor":
		if _offering.restock_trigger == "close":
			var svc = VendorService.singleton()
			if svc:
				svc.restock(_offering)
	_proximity_enabled = false
	set_process(false)
	_offering = null
	_npc_data = null
	_player_id = ""
	# open_for_offering built this node on demand and parented it to the
	# root: dropping the handle without freeing it orphaned one hidden panel
	# per vendor visit. Only the handle's own node is ours to free -- a
	# scene-placed ShopUI (MenuManager's) is someone else's.
	if _instance == self:
		_instance = null
		queue_free()


## ============================================================================
## PROXIMITY (uses canonical check_interact_distance)
## ============================================================================

func _process(_delta: float) -> void:
	if not _proximity_enabled:
		set_process(false)
		return
	if not visible:
		_proximity_enabled = false
		set_process(false)
		return
	if _npc_position == Vector3.ZERO:
		return
	var player := _get_local_player()
	if player == null:
		return
	# Use canonical distance check with configurable threshold
	if not check_interact_distance(player.global_position, _npc_position):
		close()
		if _notify_svc():
			var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
			_notify_svc().notify(NotifKind.CUSTOM, "Moved too far from the shop.",
				"ShopUI", "shop_out_of_range", {}, _player_id)


## ============================================================================
## HELPERS
## ============================================================================

func _load_item_icon(item: Resource) -> Texture2D:
	return IconResolver.get_item_icon(item)
