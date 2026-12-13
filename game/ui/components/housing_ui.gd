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


func _ready() -> void:
	super._ready()
	set_title("Housing")
	# 560x520 in canvas units (the canvas is stretched to the window, so this is
	# the same box at 800x450 and 1280x720): a hint line, a bounded plot list,
	# the deed and the status. The old 430 left no room once the scroll expanded.
	set_panel_size(Vector2(560, 520))


var _rows: VBoxContainer
var _status: Label
var _owned_line: Label
var _note: Label
## The body whose gold pays. Resolved from the id the open funnel carries, so a
## panel opened for another body still spends the right purse.
var _body: Node = null
## plot_id -> the Buy button this refresh built, so affordability can be read.
var _buy_buttons: Dictionary = {}


func set_player_body(body: Node) -> void:
	_body = body


func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if main == null:
		return

	var hint := Label.new()
	hint.name = "HousingHint"
	hint.text = "A deed is yours to keep. Buy one plot, then raise a house on it with /buildhouse."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(hint)

	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "PlotScroll"
	scroll.custom_minimum_size = Vector2(0, 150)
	main.add_child(scroll)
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

	_note = Label.new()
	_note.name = "WorldPlotNote"
	_note.visible = false
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_note)

	_owned_line = Label.new()
	_owned_line.name = "OwnedLine"
	_owned_line.text = "You hold no deed."
	_owned_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(_owned_line)

	_status = Label.new()
	_status.name = "HousingStatus"
	_status.text = "Choose a plot and press Buy."
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(_status)


## UIPanel's open funnel lands here; the catalog is data, so it re-reads.
func _on_open() -> void:
	refresh()


func refresh() -> void:
	var svc := _housing()
	if svc == null or _rows == null:
		if _status != null:
			_status.text = "No housing service is running."
		return
	_clear(_rows)
	_buy_buttons.clear()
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
		var plot: Dictionary = plots.get(str(deed.get("plot_id", "")), {})
		_owned_line.text = "Your deed: %s (%s). Upkeep %d gold." % [
			str(plot.get("display_name", deed.get("plot_id", ""))),
			_zone_words(str(plot.get("zone_id", deed.get("zone_id", "")))),
			int(plot.get("upkeep_gold", 0))]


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
	words.add_child(title)
	var sub := Label.new()
	sub.name = "Sub"
	var owner := str(plot.get("owner_id", ""))
	var state := "For sale"
	if owner != "":
		state = "Yours" if owner == _player_id else "Owned"
	sub.text = "%s | %s | upkeep %d gold" % [_zone_words(str(plot.get("zone_id", ""))), state,
		int(plot.get("upkeep_gold", 0))]
	sub.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	words.add_child(sub)
	line.add_child(words)

	var price_label := Label.new()
	price_label.name = "Price"
	price_label.text = "%d g" % price
	price_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	line.add_child(price_label)

	if owner == "":
		var buy := create_accessible_button("Buy",
			"Buy %s for %d gold" % [_plot_name(plot), price])
		buy.name = "Buy_%s" % plot_id
		buy.pressed.connect(_on_buy_pressed.bind(plot_id))
		# Known-short purse: the button says so before a press, in the service's
		# own words (no second copy of the sentence).
		if gold >= 0 and price > gold:
			var shortage := _refusal_words("insufficient_gold")
			buy.disabled = true
			buy.tooltip_text = shortage
			UIStyles.apply_accessibility(buy, "Buy %s, locked" % _plot_name(plot), shortage)
		line.add_child(buy)
		_buy_buttons[plot_id] = buy
	return line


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
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	var row := _row_node(plot_id)
	if row == null:
		return ""
	var label := _first_label(row, "Sub")
	return label.text if label != null else ""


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


func owned_rect() -> Rect2:
	return _owned_line.get_global_rect() if _owned_line != null else Rect2()


func status_rect() -> Rect2:
	return _status.get_global_rect() if _status != null else Rect2()
