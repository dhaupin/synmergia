## HousingUI - the plot board (the surface HousingService never had).
##
## The gap this closes: a deed could be bought only by typing `/buyplot` while
## standing on a ring a SCENE had registered, and nothing anywhere listed a plot,
## a price or an owner. The catalog is data (`data/balance/housing_catalog.tres`)
## and this pane is its one surface: every authored plot, its zone, its price,
## its state, and a Buy button for the ones that are free.
##
## Nothing here invents a number or a word: the rows are the service's own read
## (`get_plots()` / `owned_record()`) and every press calls `buy_plot`, whose
## `sentence` is what the status line shows -- including every refusal.
##
## Opening: the `housing` panel id (the menu bar's row, or the key KeybindLaw
## binds to `open_housing`), which lands in `open()` -> `_on_open()` -> refresh.
extends "res://ui/components/ui_panel.gd"

class_name HousingUI


## Runtime lookup only: a bare autoload identifier does not compile in a
## `--script` run (the house rule every panel here follows).
func _housing() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("HousingService")) if tree and tree.root else null


func _ready() -> void:
	super._ready()
	set_title("Housing")
	set_panel_size(Vector2(560, 430))


var _rows: VBoxContainer
var _status: Label
var _owned_line: Label
## The body whose gold pays. Resolved from the id the open funnel carries, so a
## panel opened for another body still spends the right purse.
var _body: Node = null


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
	scroll.custom_minimum_size = Vector2(0, 230)
	main.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.name = "Plots"
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(_rows)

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
	var plots: Dictionary = svc.get_plots()
	var problems: Array = svc.catalog_problems()
	if not problems.is_empty():
		_rows.add_child(_muted("The catalog cannot be read: " + str(problems[0])))
	var ids: Array = plots.keys()
	ids.sort()
	for plot_id in ids:
		_rows.add_child(_plot_row(plots[plot_id]))
	if ids.is_empty():
		_rows.add_child(_muted("No plot is for sale."))
	var mine: Array = svc.owned_by(_player_id) if _player_id != "" else []
	if mine.is_empty():
		_owned_line.text = "You hold no deed."
	else:
		var deed: Dictionary = mine[0]
		var plot: Dictionary = plots.get(str(deed.get("plot_id", "")), {})
		_owned_line.text = "Your deed: %s (%s). Upkeep %d gold." % [
			str(plot.get("display_name", deed.get("plot_id", ""))),
			str(plot.get("zone_id", deed.get("zone_id", ""))),
			int(plot.get("upkeep_gold", 0))]


## One catalog row: the name, the zone, the price, the state, and a Buy button
## only when the plot is free. A row with no button still SAYS why.
func _plot_row(plot: Dictionary) -> Control:
	var line := HBoxContainer.new()
	line.name = "Plot_%s" % str(plot.get("id", ""))
	line.add_theme_constant_override("separation", UIStyles.space("sm"))

	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = str(plot.get("display_name", plot.get("id", "")))
	words.add_child(title)
	var sub := Label.new()
	var owner := str(plot.get("owner_id", ""))
	var state := "For sale"
	if owner != "":
		state = "Yours" if owner == _player_id else "Owned by %s" % owner
	sub.text = "%s | %s | upkeep %d gold" % [str(plot.get("zone_id", "")), state,
		int(plot.get("upkeep_gold", 0))]
	sub.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	words.add_child(sub)
	line.add_child(words)

	var price := Label.new()
	price.text = "%d g" % int(plot.get("price", 0))
	price.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	line.add_child(price)

	if owner == "":
		var buy := create_accessible_button("Buy",
			"Buy %s for %d gold" % [str(plot.get("display_name", "")), int(plot.get("price", 0))])
		buy.name = "Buy_%s" % str(plot.get("id", ""))
		buy.pressed.connect(_on_buy_pressed.bind(str(plot.get("id", ""))))
		line.add_child(buy)
	return line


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


## The test's read paths: they read the same rows the panel renders.
func row_count() -> int:
	return _rows.get_child_count() if _rows != null else -1


func status_line() -> String:
	return _status.text if _status != null else ""


func owned_line() -> String:
	return _owned_line.text if _owned_line != null else ""
