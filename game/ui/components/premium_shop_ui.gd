## PremiumShopUI - the Concord Sigil vault panel (MenuManager "premium").
##
## The premium-interaction surface: shows the wallet's sigil balance
## (read live from the ONE purse through InventoryService), renders the
## payment provider's SKU catalog, and opens/cancels checkout through
## PremiumShopService. The panel never names a processor; it reads
## the registry truth the service hands it, so a swap is invisible to
## this file. Sigils land ONLY through the provider-reported "complete"
## leg -- the war-law: nothing here and nothing in the service mints
## without the processor's say.
extends "res://ui/components/ui_panel.gd"

class_name PremiumShopUI

const PremiumShopServiceScript = preload("res://core/services/premium_shop_service.gd")
const BlackMarketServiceScript = preload("res://core/services/black_market_service.gd")
const SigilSinkServiceScript = preload("res://core/services/sigil_sink_service.gd")
const NotifKindScript = preload("res://core/notifications/notification_kind.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

## The authored board. The vault keeps this seat on 1280x720; on a smaller
## viewport the seat law shrinks it and the ONE scroll body absorbs the rows.
const PANEL_W: float = 460.0
const PANEL_H: float = 520.0
## Authored minimum widths for wrapping text. A wrapped Label measured at
## width 0 reports a one-character column's height (the empty card once grew a
## panel to 2900 px), so every wrapped line names the column it really lives
## in before the first layout pass.
const ROW_LABEL_MIN_W: float = 180.0
const CARD_LABEL_MIN_W: float = 200.0
const STATUS_MIN_W: float = PANEL_W - 64.0

## Build-once content refs (inside the base Panel/Main shell).
var _rows_box: VBoxContainer
var _status_label: Label
var _sigil_label: Label
var _rolls_box: VBoxContainer
var _sinks_box: VBoxContainer
## The list body. Packs, deep rolls and sinks share one column, so without a
## scroll body the board grew to 1179 px on a 1280x720 canvas and every row
## past the fold was unreachable.
var _scroll: ScrollContainer

func _setup_panel() -> void:
	set_panel_size(Vector2(PANEL_W, PANEL_H))
	set_title("Concord Sigil Vault")

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it (a bare Control under the CanvasLayer is 0x0, which
## drew the board at the glass corner and left the Overlay scrim with nothing
## to dim).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## Content builds lazily here (the ContainerUI law): the shell is deferred
## behind _ready, so a synchronous open right after add_child would hit a
## half-built panel; idempotent one-shot build on first use instead. That is
## why no hook is overridden with a `pass` body.
func _ensure_content() -> void:
	if _rows_box != null:
		return
	if not has_node("Panel/Main"):
		_setup_base_panel()
	var main := get_node("Panel/Main") as VBoxContainer
	if main.find_child("WalletCard", true, false) == null:
		_build_ui(main)
	else:
		_sigil_label = main.find_child("Sigils", true, false) as Label
		_status_label = main.find_child("Status", true, false) as Label
		_scroll = main.find_child("VaultScroll", true, false) as ScrollContainer
		_rows_box = main.find_child("Rows", true, false) as VBoxContainer
		_rolls_box = main.find_child("RollsBox", true, false) as VBoxContainer
		_sinks_box = main.find_child("SinksBox", true, false) as VBoxContainer
	# The vault interior sits behind the sigil shelf (same backdrop as the
	# Bank panel): the Panel exists now, so the attach can land.
	set_interior_art("res://ui/textures/interiors/interior_vault.webp")
	_watch_service()

## One build: the wallet card, the status line, then ONE scroll body holding
## three titled sections. The rows are cards with a name, a caption line and
## one verb, so a gated ware, a price and a "where sigils go" door all read as
## one family instead of loose labels on the plate.
func _build_ui(main: VBoxContainer) -> void:
	var card := PanelContainer.new()
	card.name = "WalletCard"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(card)
	var wallet := VBoxContainer.new()
	wallet.name = "Wallet"
	wallet.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(wallet)
	var caption := Label.new()
	caption.name = "WalletCaption"
	caption.text = "Concord Sigils"
	caption.theme_type_variation = "CaptionLabel"
	wallet.add_child(caption)
	_sigil_label = Label.new()
	_sigil_label.name = "Sigils"
	_sigil_label.theme_type_variation = "TitleLabel"
	wallet.add_child(_sigil_label)

	_status_label = Label.new()
	_status_label.name = "Status"
	_status_label.theme_type_variation = "CaptionLabel"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.x = STATUS_MIN_W
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(_status_label)

	# THE SCROLL LAW: the vault keeps its authored 460x520 board and the list
	# scrolls inside it. The body's floor is one rung x5, small enough that the
	# combined minimum never pushes the board past the seat (the old floor of
	# 180 plus a 511 px wide row grew the board past 460 wide).
	_scroll = DragScroll.new()
	_scroll.name = "VaultScroll"
	_scroll.custom_minimum_size = Vector2(0.0, float(UIStyles.space("xl") * 5))
	main.add_child(_scroll)
	# Reserve the scrollbar's lane so long rows do not clip under the bar.
	var gutter := MarginContainer.new()
	gutter.name = "VaultGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	_scroll.add_child(gutter)
	var body := VBoxContainer.new()
	body.name = "VaultBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	gutter.add_child(body)
	_rows_box = _section_box("Rows")
	body.add_child(_rows_box)
	_rolls_box = _section_box("RollsBox")
	body.add_child(_rolls_box)
	_sinks_box = _section_box("SinksBox")
	body.add_child(_sinks_box)

func _section_box(node_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = node_name
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	return box

## One heading style for the three vault sections (the gold label rung Market
## uses for its three), so they read as a family.
func _add_heading(box: VBoxContainer, text: String, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	box.add_child(label)
	return label

## A compact centered card for a section with nothing to list: the shared empty
## shape (gold title, caption hint), never a lone muted sentence.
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
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = CARD_LABEL_MIN_W
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = CARD_LABEL_MIN_W
	box.add_child(hint)
	return card

## One list row: the shared card surface, an expanding word column on the left
## and at most ONE verb (or state word) on the right.
func _make_card_row(node_name: String) -> PanelContainer:
	var row := PanelContainer.new()
	row.name = node_name
	row.theme_type_variation = "CardPanel"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row

func _row_line(row: PanelContainer) -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.name = "Row"
	hbox.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	row.add_child(hbox)
	return hbox

func _row_words(hbox: HBoxContainer) -> VBoxContainer:
	var words := VBoxContainer.new()
	words.name = "Words"
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	hbox.add_child(words)
	return words

## A wrapping label with the row column's authored width. A long ware name or
## refusal sentence must wrap inside the card instead of widening the board,
## and its height must be measured at the real width, not at a one-pixel
## column before the first layout pass.
func _wrapped_label(node_name: String, text: String, variation: String = "") -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	if variation != "":
		label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = ROW_LABEL_MIN_W
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

## The house tap floor held against the authored 44 px minimum: `tap_floor()`
## alone drops below 36 canvas px on a window wider than the 1280 canvas.
func _tap_floor() -> float:
	return maxf(UIStyles.TAP_FLOOR_PX, UIStyles.tap_floor())

## A row verb: the tap floor, centred on the row, named for a screen reader.
func _row_button(text: String, node_name: String, accessible_name: String, detail: String, variation: String) -> Button:
	var btn := create_accessible_button(text, detail)
	btn.name = node_name
	btn.theme_type_variation = variation
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(0.0, _tap_floor())
	UIStyles.apply_accessibility(btn, accessible_name, detail)
	return btn

## Remove the old rows NOW, then free: queue_free alone leaves them in the box
## for a frame, so a synchronous re-read saw every row twice.
func _clear_box(box: VBoxContainer) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

## The service is a runtime singleton (not an autoload): refresh rides
## its own state-change signal so a fulfillment done elsewhere (admin
## tool, webhook) updates the open panel with no private re-reads.
func _watch_service() -> void:
	var svc = PremiumShopServiceScript.singleton()
	if svc == null or not is_instance_valid(svc):
		return
	if not svc.purchase_state_changed.is_connected(_on_purchase_state_changed):
		svc.purchase_state_changed.connect(_on_purchase_state_changed)

func _on_purchase_state_changed(_player_id: String, _purchase_id: String, _status: String) -> void:
	_refresh()

## UIPanel open path (menu_manager's _open_panel calls open(pid)).
func _on_open() -> void:
	_ensure_content()
	_seat_in_canvas()
	if _scroll != null:
		_scroll.scroll_vertical = 0
	_refresh()

func _refresh() -> void:
	if _rows_box == null:
		return
	_clear_box(_rows_box)
	_clear_box(_rolls_box)
	_clear_box(_sinks_box)
	_add_heading(_rows_box, "Sigil Packs", "PacksHeading")
	var shop = PremiumShopServiceScript.singleton()
	if shop == null:
		if _status_label:
			_status_label.text = "The vault ledger is closed (service unavailable)."
		_rows_box.add_child(_make_empty_card("The vault is closed",
			"The vault ledger is closed (service unavailable)."))
		return
	# The id the panel was OPENED for is the buyer (the `open(player_id)`
	# contract); PlayerManager is only the fallback for a panel opened
	# without one. Reading the local player first showed another buyer's
	# level lock on an explicitly-opened id.
	var pm := get_node_or_null("/root/PlayerManager")
	var player_id := str(_player_id)
	if player_id == "" and pm != null and pm.has_method("get_local_player_id"):
		player_id = str(pm.get_local_player_id())
	if player_id == "" and pm != null:
		var lp = pm.get("local_player")
		if lp != null and is_instance_valid(lp) and "entity_id" in lp:
			player_id = str(lp.get("entity_id"))
	# The balance lives in the ONE purse (InventoryService wallet).
	_sigil_label.text = "%d" % int(shop.get_sigil_balance(player_id))
	var order = _open_order_for(shop, player_id)
	if not order.is_empty():
		_refresh_pending(shop, player_id, order)
		return
	_status_label.text = "Checkout answers to: %s" % shop.get_provider_display_name()
	var skus: Array = shop.get_skus(player_id)
	for sku in skus:
		_add_sku_row(shop, player_id, sku)
	if skus.is_empty():
		_rows_box.add_child(_make_empty_card("No packs on the shelf",
			"The vault lists no sigil packs for this account right now."))
	_refresh_rolls(player_id)
	_refresh_sinks(player_id)

func _open_order_for(shop, player_id: String) -> Dictionary:
	if shop == null or not shop.has_method("get_open_order"):
		return {}
	var order: Variant = shop.call("get_open_order", player_id)
	return order if order is Dictionary else {}

func _refresh_pending(shop, player_id: String, order: Dictionary) -> void:
	if _status_label:
		_status_label.text = "Order %s is with the processor (%s). Fulfill it from the operator seam, or cancel here.\nNothing has been granted yet." \
			% [str(order.get("purchase_id", "")), shop.get_provider_display_name()]
	var row := HBoxContainer.new()
	row.name = "PendingOrder"
	row.alignment = BoxContainer.ALIGNMENT_END
	var cancel := _row_button("Cancel order", "CancelOrder", "Cancel the pending order",
		"The order closes empty. No sigils are granted.", "GhostButton")
	cancel.pressed.connect(func(): shop.cancel_purchase(player_id); _refresh())
	row.add_child(cancel)
	_rows_box.add_child(row)

func _add_sku_row(shop, player_id: String, sku: Dictionary) -> void:
	var sku_id := str(sku.get("sku_id", ""))
	var display_name := str(sku.get("display_name", sku_id if sku_id != "" else "?"))
	var price_line := "%d sigils - %s" % [int(sku.get("sigils", 0)), str(sku.get("price_label", ""))]
	var row := _make_card_row("Sku_%s" % sku_id)
	var hbox := _row_line(row)
	var words := _row_words(hbox)
	words.add_child(_wrapped_label("Name", display_name))
	words.add_child(_wrapped_label("Price", price_line, "CaptionLabel"))
	# THE LOCK CHIP, the vendor shelf's own variation: a gated ware must not
	# draw like a buyable one and then fail at the till. The service owns the
	# answer (the schema owns the sentence); the row only renders it. The
	# reason is VISIBLE text on the row too (a touch player gets no hover),
	# and the chip keeps it as its tooltip so the chip and the till match.
	var lock: Dictionary = shop.lock_for(player_id, sku)
	if bool(lock.get("locked", false)):
		var reason := str(lock.get("reason", ""))
		var chip := Label.new()
		chip.name = "Lock"
		chip.text = "Locked"
		chip.theme_type_variation = "CaptionLabel"
		chip.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		chip.tooltip_text = reason
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(chip)
		row.tooltip_text = reason
		if reason != "":
			var why := _wrapped_label("LockReason", reason, "CaptionLabel")
			why.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			words.add_child(why)
		_rows_box.add_child(row)
		return
	var buy := _row_button("Purchase", "Purchase", "Purchase %s" % display_name,
		"%s. %s" % [price_line, "Checkout opens at the processor."], "PrimaryButton")
	buy.pressed.connect(func():
		var result: Dictionary = shop.begin_purchase(player_id, sku_id)
		_notify_checkout(result)
		_refresh())
	hbox.add_child(buy)
	_rows_box.add_child(row)

func _notify_checkout(result: Dictionary) -> void:
	var ns := get_node_or_null("/root/NotificationService")
	if ns == null:
		return
	var NotifKind = NotifKindScript.NotifKind
	# The dedupe key carries the MESSAGE, not a fixed name: a fixed key
	# lets the 5s window swallow the next checkout's honest answer.
	ns.notify(
		NotifKind.CUSTOM,
		str(result.get("value", "Checkout opened.")),
		"PremiumShopUI",
		"premium_checkout_%s" % str(result.get("value", "")).hash(),
		{},
		_player_id_for_toast()
	)

## THE DEEP ROLLS: the fixer's gamble surface rides into the same
## panel (sigils in, one weighted draw out of a real LootTable). The
## client sends only a roll_id; weights, item ids and amounts all stay
## server truth in BlackMarketService.
func _refresh_rolls(player_id: String) -> void:
	if _rolls_box == null:
		return
	_clear_box(_rolls_box)
	_add_heading(_rolls_box, "Deep Rolls", "RollsHeading")
	var market = BlackMarketServiceScript.singleton()
	if market == null or not is_instance_valid(market):
		_rolls_box.add_child(_wrapped_label("RollsClosed",
			"The deep rolls are closed (market unavailable).", "CaptionLabel"))
		return
	if not market.roll_granted.is_connected(_on_roll_refresh):
		market.roll_granted.connect(_on_roll_refresh)
	for option in market.get_roll_options():
		_add_roll_row(market, player_id, option)

func _add_roll_row(market, player_id: String, option: Dictionary) -> void:
	var roll_id := str(option.get("roll_id", ""))
	var label := str(option.get("label", "?"))
	var sigils := int(option.get("sigils", 0))
	var description := str(option.get("description", ""))
	var row := _make_card_row("Roll_%s" % roll_id)
	var hbox := _row_line(row)
	var words := _row_words(hbox)
	var title := _wrapped_label("Name", "%s - %d sigils" % [label, sigils])
	title.tooltip_text = description
	words.add_child(title)
	if description != "":
		var hint := _wrapped_label("Hint", description, "CaptionLabel")
		hint.tooltip_text = description
		words.add_child(hint)
	var roll := _row_button("Roll", "Roll", "Roll %s" % label,
		"%s. One weighted draw, %d sigils." % [label, sigils], "GoldButton")
	roll.pressed.connect(func():
		var result: Dictionary = market.roll_deep(player_id, roll_id)
		_notify_roll(result)
		var shop = PremiumShopServiceScript.singleton()
		if shop != null:
			_refresh())
	hbox.add_child(roll)
	_rolls_box.add_child(row)

func _on_roll_refresh(_player_id: String, _roll_id: String, _item_id: String, _rarity: String) -> void:
	var shop = PremiumShopServiceScript.singleton()
	if shop != null:
		_refresh()

func _notify_roll(result: Dictionary) -> void:
	var ns := get_node_or_null("/root/NotificationService")
	if ns == null:
		return
	var NotifKind = NotifKindScript.NotifKind
	ns.notify(
		NotifKind.CUSTOM,
		str(result.get("message", "")),
		"BlackMarketUI",
		"black_market_roll_%s" % str(result.get("message", "")).hash(),
		{},
		_player_id_for_toast()
	)

func _player_id_for_toast() -> String:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null or not pm.has_method("get_local_player_id"):
		return ""
	return str(pm.get_local_player_id())

## THE CONCORD SINKS: the mirror door of the vault -- where sigils LEAVE.
## Rows read the real books (owned state comes from RideService's stable
## and TitleService's register at read time), buys are honest debit-then-
## grant with refunds, and refresh rides the sink service's own signal.
func _refresh_sinks(player_id: String) -> void:
	if _sinks_box == null:
		return
	_clear_box(_sinks_box)
	# The heading stays INSIDE the sink box: the sink catalog receipt counts
	# this box's children as the surface (heading + one card per sink).
	_add_heading(_sinks_box, "Where Sigils Go", "SinksHeading")
	var sinks = SigilSinkServiceScript.singleton()
	if sinks == null or not is_instance_valid(sinks):
		_sinks_box.add_child(_wrapped_label("SinksClosed",
			"The sink catalog is closed (service unavailable).", "CaptionLabel"))
		return
	if not sinks.sink_purchased.is_connected(_on_sink_refresh):
		sinks.sink_purchased.connect(_on_sink_refresh)
	for sink in sinks.get_catalog(player_id):
		_add_sink_row(sinks, player_id, sink)

func _add_sink_row(sinks, player_id: String, sink: Dictionary) -> void:
	var sink_id := str(sink.get("offer_id", sink.get("sink_id", "")))
	var display_name := str(sink.get("display_name", sink_id if sink_id != "" else "?"))
	var cost := int(sink.get("sigils", 0))
	var detail := str(sink.get("detail", ""))
	var owned: bool = bool(sink.get("owned", false))
	var row := _make_card_row("Sink_%s" % sink_id)
	var hbox := _row_line(row)
	var words := _row_words(hbox)
	words.add_child(_wrapped_label("Name", display_name))
	var price := _wrapped_label("Price", "%d sigils%s" % [cost, " - owned" if owned else ""], "CaptionLabel")
	price.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	words.add_child(price)
	if detail != "":
		var hint := _wrapped_label("Detail", detail, "CaptionLabel")
		hint.tooltip_text = detail
		words.add_child(hint)
	if owned:
		# An owned sink stays a visible, DISABLED verb: the state word is the
		# button itself ("Owned"), never a live Buy that answers a refusal.
		var done := Button.new()
		done.name = "Buy"
		done.text = "Owned"
		done.theme_type_variation = "GhostButton"
		done.disabled = true
		done.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		done.custom_minimum_size = Vector2(0.0, _tap_floor())
		UIStyles.apply_accessibility(done, "%s is already owned" % display_name)
		hbox.add_child(done)
	else:
		var buy := _row_button("Buy", "Buy", "Buy %s" % display_name,
			"%d sigils. %s" % [cost, detail], "GoldButton")
		buy.pressed.connect(func():
			var result: Dictionary = sinks.buy_sink(player_id, sink_id)
			_notify_sink(result)
			_refresh())
		hbox.add_child(buy)
	_sinks_box.add_child(row)

func _on_sink_refresh(_player_id: String, _sink_id: String, _sigils: int) -> void:
	_refresh()

func _notify_sink(result: Dictionary) -> void:
	var ns := get_node_or_null("/root/NotificationService")
	if ns == null:
		return
	var NotifKind = NotifKindScript.NotifKind
	var ok: bool = bool(result.get("success", false))
	var message: String = "The Concord accepts your sigils." if ok else str(result.get("reason", ""))
	ns.notify(
		NotifKind.CUSTOM,
		message,
		"PremiumShopUI",
		"sigil_sink_%s" % str(message).hash(),
		{},
		_player_id_for_toast()
	)
