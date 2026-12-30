## HousingUI - the plot board (the surface HousingService never had).
##
## The gap this closes: a deed could be bought only by typing `/buyplot` while
## standing on a ring a SCENE had registered, and nothing anywhere listed a plot,
## a price or an owner. The catalog is data (`data/balance/housing_catalog.tres`)
## and this pane is its one surface: every AUTHORED plot, its zone, its price,
## its state, and a Buy button for the ones that are free.
##
## Nothing here invents a number or a word: the rows are the service's own read
## (`authored_plots()` / `owned_by()`) and every press calls `buy_plot`, whose
## `sentence` is what the status line shows -- including every refusal.
##
## Three things a live 800x450 frame proved (round 104) and this file now holds:
##
##   1. The pane listed a SCENE's own ring (`plot_haven_1`, a 50000-gold
##      default) beside the three authored plots, under its raw id. The board is
##      the catalog's surface, so it lists `authored_plots()` and adds ONE muted
##      line saying how many world plots are sold at their ring instead. No name
##      is invented for a plot that has none.
##   2. The zone column printed raw ids (`zone_starter_plains`). It reads
##      `ZoneLabelLaw` -- the one resolver the minimap uses -- with the zone
##      record's own display name when there is a DataService.
##   3. The deed and status lines drew no pixels: the scroll claimed the whole
##      body (DragScroll is SIZE_EXPAND_FILL) and the two labels were pushed out
##      of the panel. The scroll is now bounded, the panel has room for every
##      row, and the gate asserts both rects are INSIDE the panel.
##
## Opening: the `housing` panel id (the menu bar's row, or the key KeybindLaw
## binds to `open_housing`), which lands in `open()` -> `_on_open()` -> refresh.
extends "res://ui/components/ui_panel.gd"

class_name HousingUI

const ZoneLabelLaw = preload("res://core/world/zone_label_law.gd")
const Modal = preload("res://ui/components/interaction_modal.gd")

## The board's authored width, and the list's height band: the list is exactly
## as tall as its rows until it would crowd the pane, then it scrolls. A list
## SHORTER than its rows cuts the last row mid-glyph -- the round-104b frame
## showed the third plot's zone and upkeep unreadable for exactly that reason.
const PANEL_W: float = 560.0
const LIST_MIN_H: float = 120.0
const LIST_MAX_H: float = 260.0
## The tallest the pane may stand. A panel sized by its CONTENT is a board; a
## panel stretched to the canvas is a slab with 250 px of dead space under it.
const PANEL_MAX_H: float = 620.0
## The idle sentence the status line shows before any press (and again on
## every fresh open): muted ink, a hint -- never last visit's answer.
const STATUS_HINT: String = "Choose a plot and press Buy."


## The service this pane reads. Injected by a gate (`set_housing_service`), else
## resolved at runtime: a bare autoload identifier does not compile in a
## `--script` run (the house rule every panel here follows).
var _service: Node = null


func _housing() -> Node:
	if _service != null and is_instance_valid(_service):
		return _service
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("HousingService")) if tree and tree.root else null


## The gate's seam. A `--script` run cannot rename a node to an autoload's name
## (Godot renames the newcomer), so a panel under test must be TOLD which
## service to read -- the same shape `set_player_body` uses for the purse.
func set_housing_service(service: Node) -> void:
	_service = service


func _data_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null


## The authored size, set BEFORE the base builds the panel. `_setup_panel()`
## runs first in the base's `_ready`, so the panel exists with a real width by
## the time the wrapping labels are measured -- measured cause: the hint was
## measured at width 0, its wrapped minimum height came out ~2900 units, the
## PanelContainer grew to 2955 and never shrank (the round-104b frame's slab).
func _setup_panel() -> void:
	set_panel_size(Vector2(PANEL_W, PANEL_MAX_H))


func _ready() -> void:
	super._ready()
	set_title("Housing")
	set_panel_size(Vector2(PANEL_W, PANEL_MAX_H))
	set_interior_art("res://ui/textures/interiors/interior_dwelling.webp")
	_fit_panel_size.call_deferred()
	# A canvas that changes size (a rotated phone, a resized browser, a test that
	# sets the window) must re-centre and re-cap the board; otherwise it keeps a
	# position computed for the old box and can sit half below the canvas.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_canvas_resized):
		vp.size_changed.connect(_on_canvas_resized)


func _on_canvas_resized() -> void:
	_fit_panel_size.call_deferred()


var _rows: VBoxContainer
var _scroll: ScrollContainer
var _status: Label
var _owned_line: Label
var _note: Label
## The body whose gold pays. Resolved from the id the open funnel carries, so a
## panel opened for another body still spends the right purse.
var _body: Node = null
## plot_id -> the Buy button this refresh built, so affordability can be read.
var _buy_buttons: Dictionary = {}
## T127-SYN-1RD7A: ownership-policy controls and the modals the frame probe reads.
var _sell_buttons: Dictionary = {}
var _demolish_buttons: Dictionary = {}
var _buy_deed_buttons: Dictionary = {}
var _unlist_buttons: Dictionary = {}
var _receipt_btn: Button = null
var _last_sale_modal: Control = null
var _last_receipt_modal: Control = null
var _last_demolish_modal: Control = null


func set_player_body(body: Node) -> void:
	_body = body


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return

	# The command is ONE token and must survive the wrap whole. The round-105
	# frame showed the sentence breaking AFTER the slash (`... on it with /` /
	# `buildhouse.`) because a WORD_SMART wrap may split at punctuation. The
	# sentence is also shorter now: a hint that wraps at all is a hint that can
	# split a word, and every extra word is one more chance to.
	var hint := _wrapped("HousingHint",
		"A deed is yours to keep. Buy a plot, then type /buildhouse on it.")
	# The hint is guidance, not content: the theme's MutedLabel vocabulary
	# (body rung, secondary ink) instead of the primary ink a plot name wears.
	hint.theme_type_variation = "MutedLabel"
	main.add_child(hint)

	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "PlotScroll"
	scroll.custom_minimum_size = Vector2(0, LIST_MIN_H)
	main.add_child(scroll)
	_scroll = scroll
	# DragScroll's OWN `_ready` sets SIZE_EXPAND_FILL, so this line must come
	# AFTER the add: an expanding scroll hands the VBox an unbounded height, the
	# PanelContainer grows past the frame to fit it (measured 2955 px for a 520
	# px panel) and the deed and status lines end up below the visible box -- the
	# round-104 frame showed neither. FILL keeps the authored height and lets the
	# rows scroll inside 150 px.
	scroll.size_flags_vertical = Control.SIZE_FILL
	_rows = VBoxContainer.new()
	_rows.name = "Plots"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(_rows)

	_note = _wrapped("WorldPlotNote", "")
	_note.visible = false
	_note.theme_type_variation = "MutedLabel"
	main.add_child(_note)

	_owned_line = _wrapped("OwnedLine", "You hold no deed.")
	main.add_child(_owned_line)

	# T127-SYN-1RD7A: both parties of a sale can read its receipt here.
	_receipt_btn = create_accessible_button("Last receipt", "Show your latest housing receipt")
	_receipt_btn.name = "LastReceipt"
	_receipt_btn.theme_type_variation = "GhostButton"
	_receipt_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_receipt_btn.custom_minimum_size = Vector2(120.0, maxf(36.0, UIStyles.tap_floor()))
	_receipt_btn.visible = false
	_receipt_btn.pressed.connect(_on_receipt_button_pressed)
	main.add_child(_receipt_btn)

	_status = _wrapped("HousingStatus", STATUS_HINT)
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	# A status line that answers a press is a live region: a blind player hears
	# the service's refusal or deed sentence when it lands, not only when they
	# navigate back to the label.
	UIStyles.set_live_region(_status, UIStyles.LIVE_ASSERTIVE)
	main.add_child(_status)


## A wrapping label with an AUTHORED minimum width. A wrapped Label measured at
## width 0 reports the height of a one-pixel column, which is how a 300-unit
## sentence became a 2900-unit panel.
func _wrapped(label_name: String, text: String) -> Label:
	var label := Label.new()
	label.name = label_name
	label.text = text
	# WORDS, never WORD_SMART: a smart wrap may break INSIDE a token (at a
	# slash, a hyphen, a period), and this pane's hint carries a command.
	# WORD moves the whole token to the next line instead.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.custom_minimum_size = Vector2(PANEL_W - UIStyles.space("lg") * 4.0, 0)
	return label


## The pane is as tall as its CONTENT (bounded), never the canvas. Runs after
## the content exists and after every refresh, because the rows decide it.
func _fit_panel_size() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: Control = panel.get_node_or_null("Main")
	if main == null:
		return
	# THE BOX A PLAYER SEES: the ROOT's canvas (the project stretches a
	# 1280x720 canvas into the window, so this is the box the frame shows).
	# Not the host's own rect -- a full-rect host measured 1280x1280 in a
	# `--script` run and parked the board at y 407 on a 720-tall canvas -- and not
	# `get_viewport_rect()`, which answers the same oversized window.
	var tree := get_tree()
	var box := Rect2(Vector2.ZERO, get_viewport_rect().size)
	if tree != null and tree.root != null:
		box = tree.root.get_visible_rect()
	var padding: float = UIStyles.space("lg") * 2.0
	var wanted: float = main.get_combined_minimum_size().y + padding
	var tallest: float = minf(PANEL_MAX_H, box.size.y * 0.92)
	var height: float = clampf(wanted, PANEL_MAX_H * 0.4, tallest)
	# THE SEAT is `UIPanel.seat_board()` -- ONE implementation of "centre the
	# board in the canvas at an authored size, capped at 92 % of it, TOP_LEFT
	# anchors so a later layout cannot drag it back", and it gives a boxless
	# pane the canvas so the Overlay scrim draws. This pane used to carry its own
	# copy of that maths (anchor preset, min size, centred position), which is how
	# two panes could pick two different margins on the same canvas: the 800x450
	# frame showed the market board flush at (0,0) and this one at x 225.
	seat_board(Vector2(PANEL_W, height))


## The list is exactly as tall as its rows until that would crowd the pane.
## A viewport shorter than the rows cuts the last one mid-glyph.
func _fit_list_height() -> void:
	if _scroll == null or _rows == null:
		return
	var need: float = _rows.get_combined_minimum_size().y
	_scroll.custom_minimum_size = Vector2(0, clampf(need, LIST_MIN_H, LIST_MAX_H))


## UIPanel's open funnel lands here; the catalog is data, so it re-reads. A
## fresh visit starts at the idle hint in muted ink, never last visit's green
## "yours" sentence left on the line.
func _on_open() -> void:
	_reset_status()
	refresh()


## Back to the idle hint: the sentence before any press, in secondary ink.
func _reset_status() -> void:
	if _status == null:
		return
	_status.text = STATUS_HINT
	_status.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)


func refresh() -> void:
	var svc := _housing()
	if svc == null or _rows == null:
		if _status != null:
			_status.text = "No housing service is running."
		return
	_clear(_rows)
	_buy_buttons.clear()
	_sell_buttons.clear()
	_demolish_buttons.clear()
	_buy_deed_buttons.clear()
	_unlist_buttons.clear()
	var problems: Array = svc.catalog_problems()
	if not problems.is_empty():
		_rows.add_child(_muted("The catalog cannot be read: " + str(problems[0])))
	var plots: Dictionary = svc.authored_plots() if svc.has_method("authored_plots") else svc.get_plots()
	var ids: Array = plots.keys()
	ids.sort()
	var gold := _known_gold()
	for plot_id in ids:
		_rows.add_child(_plot_row(plots[plot_id], gold))
	if ids.is_empty():
		_rows.add_child(_muted("No plot is for sale."))
	_fit_list_height()
	if _note != null:
		var world_plots := int(svc.world_plot_count()) if svc.has_method("world_plot_count") else 0
		_note.visible = world_plots > 0
		_note.text = "" if world_plots <= 0 else (
			"%d world plot%s %s sold at its own ring, not from this board." % [
				world_plots, "" if world_plots == 1 else "s", "is" if world_plots == 1 else "are"])
	var mine: Array = svc.owned_by(_player_id) if _player_id != "" else []
	if mine.is_empty():
		_owned_line.text = "You hold no deed."
	else:
		var deed: Dictionary = mine[0]
		var deed_plot_id := str(deed.get("plot_id", ""))
		var plot: Dictionary = plots.get(deed_plot_id, {})
		_owned_line.text = "Your deed: %s (%s). Upkeep %d gold." % [
			str(plot.get("display_name", deed.get("plot_id", ""))),
			_zone_words(str(plot.get("zone_id", deed.get("zone_id", "")))),
			int(plot.get("upkeep_gold", 0))]
		# Round 108: the owned line also says whether the upkeep is paid and who
		# has visited (one label, so the pane's box never grows a new row).
		if int(plot.get("upkeep_gold", 0)) > 0 and svc.has_method("upkeep_due"):
			if bool(svc.upkeep_due(deed_plot_id)):
				_owned_line.text += " Due now: %d gold (/payupkeep)." % int(plot.get("upkeep_gold", 0))
			else:
				_owned_line.text += " Paid."
		if svc.has_method("visitors_for"):
			var visitors: Array = svc.visitors_for(deed_plot_id)
			if not visitors.is_empty():
				var names: Array = []
				for v in visitors:
					names.append(str(v.get("visitor_name", v.get("visitor_id", ""))))
				_owned_line.text += " Visitors: %d (%s)." % [visitors.size(), ", ".join(names)]
		if bool(plot.get("for_sale", false)):
			_owned_line.text += " Listed for sale at %d gold." % int(plot.get("sale_price", 0))
	if _receipt_btn != null:
		var has_receipt := false
		if _player_id != "" and svc.has_method("latest_receipt_for"):
			var latest = svc.latest_receipt_for(_player_id)
			has_receipt = latest is Dictionary and not (latest as Dictionary).is_empty()
		_receipt_btn.visible = has_receipt
	_fit_panel_size.call_deferred()


## One catalog row: the name, the zone, the price, the state, and a Buy button.
## A row the purse cannot pay is DISABLED and carries the service's own refusal
## words, because a button that looks live and does nothing is the defect.
func _plot_row(plot: Dictionary, gold: int) -> Control:
	var plot_id := str(plot.get("id", ""))
	var price := int(plot.get("price", 0))
	var line := HBoxContainer.new()
	line.name = "Plot_%s" % plot_id
	line.add_theme_constant_override("separation", UIStyles.space("sm"))

	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.name = "Name"
	title.text = _plot_name(plot)
	# CLIP, do not widen: an unwrapped Label's minimum width is its whole text,
	# so a long plot name asked for more width than the scroll's viewport, which
	# has horizontal scrolling disabled -- the words would shear off mid-glyph.
	# The metadata line below already wraps; the title ellipsises and keeps the
	# whole name in its tooltip.
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.tooltip_text = title.text
	words.add_child(title)
	var sub := Label.new()
	sub.name = "Sub"
	var owner := str(plot.get("owner_id", ""))
	var for_sale := bool(plot.get("for_sale", false))
	var sale_price := int(plot.get("sale_price", 0))
	var state := "For sale"
	if owner != "":
		state = "Yours" if owner == _player_id else "Owned"
		if for_sale:
			state += " | listed at %d gold" % sale_price
	sub.text = "%s | %s | upkeep %d gold" % [_zone_words(str(plot.get("zone_id", ""))), state,
		int(plot.get("upkeep_gold", 0))]
	# Metadata line: the theme's MutedLabel vocabulary (body rung, secondary
	# ink), not a private colour override beside the primary-ink title.
	sub.theme_type_variation = "MutedLabel"
	# WRAP: an unwrapped Label's minimum width is its whole line, so a long
	# zone + state + upkeep row was wider than the scroll's viewport, which has
	# horizontal scrolling disabled -- the frame showed the words sheared off
	# mid-glyph. Wrapping makes the label's minimum a WORD, so it fits.
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(sub)
	line.add_child(words)

	var price_label := Label.new()
	price_label.name = "Price"
	price_label.text = "%d g" % price
	price_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	price_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(price_label)

	if owner == "":
		var buy := create_accessible_button("Buy",
			"Buy %s for %d gold" % [_plot_name(plot), price])
		buy.name = "Buy_%s" % plot_id
		# The row's forward verb wears the theme's PrimaryButton plate, the same
		# one Market's Buy and Shop's Buy wear (a raw default Button read as a
		# form field beside the gold price).
		buy.theme_type_variation = "PrimaryButton"
		# A compact button centred on the row: stretching it to the three-line
		# row height drew a tall narrow slab beside the price. The height is the
		# tap floor: the default plate drew 39 px on the 1280x720 canvas.
		buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# The finger floor, with the 36 px canvas minimum every other pane uses:
		# on a window much larger than the canvas the raw floor drops under it.
		buy.custom_minimum_size = Vector2(72.0, maxf(36.0, UIStyles.tap_floor()))
		buy.pressed.connect(_on_buy_pressed.bind(plot_id))
		# Known-short purse: the button says so before a press, in the service's
		# own words (no second copy of the sentence).
		if gold >= 0 and price > gold:
			var shortage := _refusal_words("insufficient_gold")
			buy.disabled = true
			buy.tooltip_text = shortage
			UIStyles.apply_accessibility(buy, "Buy %s, locked" % _plot_name(plot), shortage)
			# A locked control has to LOOK like one. The round-105 frame showed
			# this button as bare grey text with no box, so only the red reason
			# line told a player it could not be pressed. The plate is the theme's
			# own panel factory over the dim rung -- a control's shape, in colours
			# that say "not now" -- and its label takes the disabled text colour.
			buy.add_theme_stylebox_override("disabled",
				UIStyles.create_panel_style(UIStyles.COLORS.background_dark,
					UIStyles.COLORS.border, 1, "sm", "xs"))
			buy.add_theme_color_override("font_disabled_color", UIStyles.COLORS.text_disabled)
			# The reason is VISIBLE text on the row, not only a tooltip: a touch
			# player gets no hover, and a disabled button answers nothing at all.
			var locked := Label.new()
			locked.name = "Locked"
			locked.text = shortage
			locked.autowrap_mode = TextServer.AUTOWRAP_WORD
			locked.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			words.add_child(locked)
		# The button belongs to the ROW, not to the locked branch: it used to be
		# added only inside `if price > gold`, so an AFFORDABLE plot drew a price
		# and no Buy at all (the pane's whole point, missing).
		line.add_child(buy)
		_buy_buttons[plot_id] = buy
	elif owner == _player_id:
		# T127-SYN-1RD7A: your own deed. Sell (price modal) / Unlist, and a
		# Demolish button that always asks first.
		if for_sale:
			var unlist := _row_action("Unlist", "Unlist_%s" % plot_id,
				"Take %s off the sale board" % _plot_name(plot), "GhostButton")
			unlist.pressed.connect(_on_unlist_pressed.bind(plot_id))
			line.add_child(unlist)
			_unlist_buttons[plot_id] = unlist
		else:
			var sell := _row_action("Sell", "Sell_%s" % plot_id,
				"Put %s up for sale at a price you name" % _plot_name(plot), "PrimaryButton")
			sell.pressed.connect(_on_sell_pressed.bind(plot_id))
			line.add_child(sell)
			_sell_buttons[plot_id] = sell
		var demolish := _row_action("Demolish", "Demolish_%s" % plot_id,
			"Demolish the deed for %s" % _plot_name(plot), "DangerButton")
		demolish.pressed.connect(_on_demolish_pressed.bind(plot_id))
		line.add_child(demolish)
		_demolish_buttons[plot_id] = demolish
	elif for_sale:
		# Another player's listed deed: buy it at their price.
		var buy_deed := _row_action("Buy deed", "BuyDeed_%s" % plot_id,
			"Buy %s for %d gold" % [_plot_name(plot), sale_price], "PrimaryButton")
		if gold >= 0 and sale_price > gold:
			var shortage := _refusal_words("insufficient_gold")
			buy_deed.disabled = true
			buy_deed.tooltip_text = shortage
			UIStyles.apply_accessibility(buy_deed, "Buy %s, locked" % _plot_name(plot), shortage)
		buy_deed.pressed.connect(_on_buy_deed_pressed.bind(plot_id))
		line.add_child(buy_deed)
		_buy_deed_buttons[plot_id] = buy_deed
	return line


## One compact row action at the tap floor.
func _row_action(text: String, node_name: String, tooltip: String, variation: String) -> Button:
	var btn := create_accessible_button(text, tooltip)
	btn.name = node_name
	btn.theme_type_variation = variation
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.custom_minimum_size = Vector2(72.0, maxf(36.0, UIStyles.tap_floor()))
	return btn


## The plot's own name. An authored plot always carries one; a scene ring has
## none, and it is not listed here at all -- so the only fallback is the id made
## readable, never a made-up place name.
func _plot_name(plot: Dictionary) -> String:
	var named := str(plot.get("display_name", "")).strip_edges()
	if not named.is_empty():
		return named
	return str(plot.get("id", "")).replace("_", " ").capitalize()


## A zone row a player reads. `ZoneLabelLaw` is the one resolver (round 96); the
## catalog's own display name wins when a DataService is running, and the law's
## id-made-readable answer is the fallback -- never `zone_...` on a screen.
func _zone_words(zone_id: String) -> String:
	var display := ""
	var ds := _data_service()
	if ds != null and ds.has_method("get_zone"):
		var record = ds.get_zone(zone_id)
		if record != null and "display_name" in record:
			display = str(record.display_name)
	return ZoneLabelLaw.text(zone_id, display)


## The gold this panel can SEE, or -1 when it cannot. Only a known-short purse
## disables a row: a body with no gold surface is left to the service, which
## answers its own refusal.
func _known_gold() -> int:
	var body := _player_body()
	if body == null or not ("gold" in body):
		return -1
	return int(body.gold)


func _refusal_words(code: String) -> String:
	var svc := _housing()
	if svc != null and svc.has_method("refusal_words"):
		return str(svc.refusal_words(code))
	return "You cannot afford this deed."


func _on_buy_pressed(plot_id: String) -> void:
	var svc := _housing()
	if svc == null:
		return
	var body := _player_body()
	if body == null:
		_show({"ok": false, "sentence": "No body is standing in the world to sign a deed."})
		return
	_show(svc.buy_plot(body, plot_id))
	refresh()


## ---------- ownership-policy doors (T127-SYN-1RD7A) -----------------------

func sell_button(plot_id: String) -> Button:
	var b = _sell_buttons.get(plot_id, null)
	return b if b is Button else null

func unlist_button(plot_id: String) -> Button:
	var b = _unlist_buttons.get(plot_id, null)
	return b if b is Button else null

func buy_deed_button(plot_id: String) -> Button:
	var b = _buy_deed_buttons.get(plot_id, null)
	return b if b is Button else null

func demolish_button(plot_id: String) -> Button:
	var b = _demolish_buttons.get(plot_id, null)
	return b if b is Button else null

func sale_modal() -> Control:
	return _last_sale_modal if _last_sale_modal != null and is_instance_valid(_last_sale_modal) else null

func receipt_modal() -> Control:
	return _last_receipt_modal if _last_receipt_modal != null and is_instance_valid(_last_receipt_modal) else null

func demolish_modal() -> Control:
	return _last_demolish_modal if _last_demolish_modal != null and is_instance_valid(_last_demolish_modal) else null

func latest_receipt_button() -> Button:
	return _receipt_btn

## Seller pressed Sell on an owned plot: open the sale panel (a price field).
func _on_sell_pressed(plot_id: String) -> void:
	var svc := _housing()
	if svc == null or _player_body() == null:
		_show({"ok": false, "sentence": "No body is standing in the world to sell a deed."})
		return
	var plot: Dictionary = svc.get_plot(plot_id) if svc.has_method("get_plot") else {}
	var plot_name := _plot_name(plot) if not plot.is_empty() else plot_id
	_last_sale_modal = Modal.show_modal(self, "Sell %s" % plot_name,
		"Name a price in gold. The buyer pays you in one step, and the whole deed moves: every plot, the house, furnishings, stations, guard and ankh.",
		"List for sale", true, Callable(self, "_on_sale_price_confirmed").bind(plot_id), false,
		"Price in gold")

func _on_sale_price_confirmed(text: String, plot_id: String) -> void:
	var svc := _housing()
	var body := _player_body()
	if svc == null or body == null:
		_show({"ok": false, "sentence": "No body is standing in the world to sell a deed."})
		return
	var price := int(text) if text.strip_edges().is_valid_int() else 0
	var answer: Dictionary = svc.list_plot_for_sale(body, plot_id, price)
	_show(answer)
	if bool(answer.get("ok", false)):
		refresh()

func _on_unlist_pressed(plot_id: String) -> void:
	var svc := _housing()
	var body := _player_body()
	if svc == null or body == null:
		return
	var answer: Dictionary = svc.unlist_plot(body, plot_id)
	_show(answer)
	refresh()

func _on_buy_deed_pressed(plot_id: String) -> void:
	var svc := _housing()
	var body := _player_body()
	if svc == null or body == null:
		_show({"ok": false, "sentence": "No body is standing in the world to sign a deed."})
		return
	var answer: Dictionary = svc.buy_listed_plot(body, plot_id)
	_show(answer)
	refresh()
	if bool(answer.get("ok", false)):
		_open_receipt_modal(answer.get("receipt", {}), "Transfer receipt")

func _on_demolish_pressed(plot_id: String) -> void:
	var svc := _housing()
	if svc == null or _player_body() == null:
		_show({"ok": false, "sentence": "No body is standing in the world to demolish a deed."})
		return
	var plot: Dictionary = svc.get_plot(plot_id) if svc.has_method("get_plot") else {}
	var plot_name := _plot_name(plot) if not plot.is_empty() else plot_id
	_last_demolish_modal = Modal.show_modal(self, "Demolish %s?" % plot_name,
		"This destroys the whole deed. The plot, house, furnishings, stations, house guard and ankh are removed. This cannot be undone.",
		"Demolish", false, Callable(self, "_on_demolish_confirmed").bind(plot_id), true)

func _on_demolish_confirmed(_text: String, plot_id: String) -> void:
	var svc := _housing()
	var body := _player_body()
	if svc == null or body == null:
		return
	var answer: Dictionary = svc.demolish_plot(body, plot_id)
	_show(answer)
	refresh()
	if bool(answer.get("ok", false)):
		_open_receipt_modal(answer.get("receipt", {}), "Demolish receipt")

func _on_receipt_button_pressed() -> void:
	var svc := _housing()
	if svc == null or _player_id == "" or not svc.has_method("latest_receipt_for"):
		return
	var receipt = svc.latest_receipt_for(_player_id)
	if receipt is Dictionary and not (receipt as Dictionary).is_empty():
		_open_receipt_modal(receipt, "Housing receipt")

func _open_receipt_modal(receipt: Dictionary, title_text: String) -> Control:
	if receipt.is_empty():
		return null
	var svc := _housing()
	var text := str(receipt.get("sentence", ""))
	if svc != null and svc.has_method("format_receipt"):
		text = str(svc.format_receipt(receipt))
	# A receipt is read and closed: one Close door, no Cancel twin beside it.
	_last_receipt_modal = Modal.show_content(self, title_text, text, Callable(), "Close", false, false, Callable(), false)
	return _last_receipt_modal


## The body whose purse pays: the one the panel was opened for, else the local
## player's own body. One resolver, so a test can hand a body in.
func _player_body() -> Node:
	if _body != null and is_instance_valid(_body):
		return _body
	if _player_id == "":
		return null
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var es = tree.root.get_node_or_null(NodePath("EntityService"))
	if es != null and es.has_method("get_entity"):
		var body = es.get_entity(_player_id)
		if body != null and is_instance_valid(body):
			_body = body
			return body
	var pm = tree.root.get_node_or_null(NodePath("PlayerManager"))
	if pm != null and "local_player" in pm and pm.local_player != null:
		_body = pm.local_player
		return _body
	return null


func _muted(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "MutedLabel"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	# An authored column width: a wrapped Label measured at width 0 reports one
	# word per line as its minimum height and can grow the board.
	label.custom_minimum_size.x = PANEL_W - UIStyles.space("lg") * 4.0
	return label


func _clear(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _show(answer: Dictionary) -> void:
	if _status == null:
		return
	_status.text = str(answer.get("sentence", ""))
	var ok := bool(answer.get("ok", false))
	_status.add_theme_color_override("font_color",
		UIStyles.COLORS.success if ok else UIStyles.COLORS.error)


## ------------------------------------------------------------------
## THE TEST'S READ PATHS: they read the same rows the panel renders.
## ------------------------------------------------------------------

## Only the PLOT rows count; the muted note ("N world plots ... at its ring") is
## a sentence about the board, not a plot for sale.
func row_count() -> int:
	if _rows == null:
		return -1
	var n := 0
	for child in _rows.get_children():
		if str(child.name).begins_with("Plot_"):
			n += 1
	return n


func status_line() -> String:
	return _status.text if _status != null else ""


func owned_line() -> String:
	return _owned_line.text if _owned_line != null else ""


func note_line() -> String:
	return _note.text if _note != null and _note.visible else ""


func _row_node(plot_id: String) -> Control:
	if _rows == null:
		return null
	return _rows.get_node_or_null(NodePath("Plot_" + plot_id)) as Control


func row_title_text(plot_id: String) -> String:
	var row := _row_node(plot_id)
	if row == null:
		return ""
	var label := row.get_node_or_null(NodePath("VBoxContainer/Name")) as Label
	if label == null:
		label = _first_label(row, "Name")
	return label.text if label != null else ""


func row_sub_text(plot_id: String) -> String:
	var label := row_sub_label(plot_id)
	return label.text if label != null else ""


## The row's metadata Label itself, so a gate can read the vocabulary it wears.
func row_sub_label(plot_id: String) -> Label:
	var row := _row_node(plot_id)
	if row == null:
		return null
	return _first_label(row, "Sub")


func row_price_text(plot_id: String) -> String:
	var row := _row_node(plot_id)
	if row == null:
		return ""
	var label := _first_label(row, "Price")
	return label.text if label != null else ""


func buy_button(plot_id: String) -> Button:
	var button = _buy_buttons.get(plot_id, null)
	return button if button is Button else null


func _first_label(row: Node, label_name: String) -> Label:
	for child in row.get_children():
		if child is Control and str(child.name) == label_name and child is Label:
			return child
		if child is Node:
			var found := child.get_node_or_null(NodePath(label_name))
			if found is Label:
				return found
	return null


## The layout receipt: the panel and the two lines a frame showed MISSING. The
## gate asserts each rect sits inside the panel's.
func panel_rect() -> Rect2:
	var panel := get_panel()
	if panel == null:
		return Rect2()
	return panel.get_global_rect()


## The list's own viewport. A row is cut when its rect leaves this one.
func scroll_rect() -> Rect2:
	return _scroll.get_global_rect() if _scroll != null else Rect2()


func row_rect(plot_id: String) -> Rect2:
	var row := _row_node(plot_id)
	return row.get_global_rect() if row != null else Rect2()


func row_sub_rect(plot_id: String) -> Rect2:
	var row := _row_node(plot_id)
	if row == null:
		return Rect2()
	var label := _first_label(row, "Sub")
	return label.get_global_rect() if label != null else Rect2()


## The VISIBLE reason a locked Buy cannot be pressed, or "" when the row is
## buyable. A tooltip alone is no answer on a touch screen.
func locked_reason_text(plot_id: String) -> String:
	var label := _locked_label(plot_id)
	return label.text if label != null and label.visible else ""


func locked_reason_rect(plot_id: String) -> Rect2:
	var label := _locked_label(plot_id)
	return label.get_global_rect() if label != null and label.visible else Rect2()


func _locked_label(plot_id: String) -> Label:
	var row := _row_node(plot_id)
	if row == null:
		return null
	var words := row.get_node_or_null(NodePath("VBoxContainer")) as Control
	if words == null:
		for child in row.get_children():
			if child is VBoxContainer:
				words = child
				break
	if words == null:
		return null
	var label := words.get_node_or_null(NodePath("Locked"))
	return label as Label


## The hint, so a gate can measure the one sentence that carries a command.
func hint_label() -> Label:
	var panel := get_panel()
	if panel == null:
		return null
	return panel.find_child("HousingHint", true, false) as Label


## EVERY wrapping label in the pane: a word is never split in this board, and
## the gate walks all of them rather than the one a frame happened to show.
func wrapped_labels() -> Array:
	var out: Array = []
	var panel := get_panel()
	if panel == null:
		return out
	var stack: Array = [panel]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
			if child is Label and (child as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
				out.append(child)
	return out


## The panel's own fill. The theme authors ONE surface (`COLORS.background`,
## alpha 0.98) and every panel takes it; a pane that picked its own alpha would
## be a second law. `Color.TRANSPARENT` means no stylebox at all (never a flaw
## with 0,0,0,0 -- the theme lint reads that literal as a clear colour).
func panel_fill() -> Color:
	var panel := get_panel()
	if panel == null:
		return Color.TRANSPARENT
	var style := panel.get_theme_stylebox("panel")
	return style.bg_color if style is StyleBoxFlat else Color.TRANSPARENT


func owned_rect() -> Rect2:
	return _owned_line.get_global_rect() if _owned_line != null else Rect2()


func status_rect() -> Rect2:
	return _status.get_global_rect() if _status != null else Rect2()
