## LoreUI -- the readable lore panel and the player's Lore shelf (round 24).
##
## One panel, two views:
##   * read view: one hub lore source (book, plaque, shipped log, notice or
##     note) in the world's voice. Opening a source records it as read through
##     LoreService (persisted per player).
##   * shelf view: every lore source in the world, marked READ or UNREAD, with
##     a button per source to reopen it. The shelf is the list a player can
##     reopen from the Main Menu ("Lore") or from any readable object.
extends "res://ui/components/ui_panel.gd"

class_name LoreUI

const PANEL_W: float = 600.0
const PANEL_H: float = 560.0

var _mode: String = "shelf"
var _source_id: String = ""
var _zone_id: String = ""
var _source: Resource = null
var _kind_label: Label = null
var _body_label: Label = null
var _status_label: Label = null
var _shelf_button: Button = null
var _shelf_box: VBoxContainer = null
var _shelf_scroll: ScrollContainer = null
var _back_button: Button = null


func _setup_panel() -> void:
	set_title("Lore")
	set_panel_size(Vector2(PANEL_W, PANEL_H))


func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	if main == null:
		return
	main.add_theme_constant_override("separation", UIStyles.space("sm"))
	_kind_label = Label.new()
	_kind_label.name = "LoreKind"
	_kind_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kind_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kind_label.theme_type_variation = "MutedLabel"
	main.add_child(_kind_label)
	_body_label = Label.new()
	_body_label.name = "LoreBody"
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	main.add_child(_body_label)
	_status_label = Label.new()
	_status_label.name = "LoreReadStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_green)
	main.add_child(_status_label)
	_back_button = Button.new()
	_back_button.name = "LoreBackButton"
	_back_button.text = "Back to Lore Shelf"
	_back_button.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	_back_button.pressed.connect(show_shelf)
	main.add_child(_back_button)
	_shelf_button = Button.new()
	_shelf_button.name = "LoreShelfButton"
	_shelf_button.text = "Open Lore Shelf (read and unread)"
	_shelf_button.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	_shelf_button.pressed.connect(show_shelf)
	main.add_child(_shelf_button)
	_shelf_scroll = ScrollContainer.new()
	_shelf_scroll.name = "LoreShelfScroll"
	_shelf_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shelf_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shelf_scroll.custom_minimum_size = Vector2(PANEL_W - 48.0, 360.0)
	main.add_child(_shelf_scroll)
	_shelf_box = VBoxContainer.new()
	_shelf_box.name = "LoreShelfRows"
	_shelf_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shelf_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	_shelf_scroll.add_child(_shelf_box)


func _svc(node_name: String) -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))


func _on_open() -> void:
	if _mode == "read" and _source_id != "":
		var lore := _svc("LoreService")
		if lore != null and lore.has_method("mark_read"):
			lore.mark_read(_player_id, _source_id)
	else:
		_mode = "shelf"
	_refresh()


## Open one lore source by id. Records it as read through LoreService.
func open_source(source_id: String, player_id: String, zone_id: String = "") -> void:
	_source_id = source_id
	_zone_id = zone_id
	_mode = "read"
	open(player_id)


## Show the read/unread shelf (the default view of the "lore" panel).
func show_shelf() -> void:
	_mode = "shelf"
	if _is_open:
		_refresh()


func current_mode() -> String:
	return _mode


func _refresh() -> void:
	if _shelf_box == null:
		return
	var ds := _svc("DataService")
	if ds == null:
		return
	if _mode == "read":
		_source = ds.get_lore_source(_source_id)
		if _source == null:
			_mode = "shelf"
	if _mode == "read" and _source != null:
		_show_read(ds)
	else:
		_show_shelf(ds)


func _show_read(ds) -> void:
	set_title(str(_source.display_name))
	var zone_name := _zone_label(ds, str(_source.zone_id))
	_kind_label.visible = true
	_kind_label.text = "%s  -  %s" % [str(_source.kind).capitalize(), zone_name]
	_body_label.visible = true
	_body_label.text = str(_source.body)
	_status_label.visible = true
	var lore := _svc("LoreService")
	var is_read := false
	if lore != null and lore.has_method("is_read"):
		is_read = bool(lore.is_read(_player_id, str(_source.id)))
	var count := 0
	var total := int(ds.get_all_lore_sources().size())
	if lore != null and lore.has_method("read_count"):
		count = int(lore.read_count(_player_id))
	if is_read:
		_status_label.text = "Read. Recorded in your lore shelf (%d of %d)." % [count, total]
	else:
		_status_label.text = "Unread."
	_shelf_scroll.visible = false
	_shelf_button.visible = true
	_back_button.visible = false


func _show_shelf(ds) -> void:
	set_title("Lore Shelf")
	for child in _shelf_box.get_children():
		_shelf_box.remove_child(child)
		child.queue_free()
	_kind_label.visible = false
	_body_label.visible = false
	_status_label.visible = false
	_shelf_button.visible = false
	_back_button.visible = false
	_shelf_scroll.visible = true
	var lore := _svc("LoreService")
	var items: Array = ds.get_all_lore_sources()
	items.sort_custom(func(a, b):
		var za := str(a.zone_id)
		var zb := str(b.zone_id)
		if za != zb:
			return za < zb
		return str(a.id) < str(b.id)
	)
	var read_n := 0
	for src in items:
		if src == null:
			continue
		var sid := str(src.id)
		var is_read := false
		if lore != null and lore.has_method("is_read"):
			is_read = bool(lore.is_read(_player_id, sid))
		if is_read:
			read_n += 1
		var row := Button.new()
		row.name = "LoreShelfRow"
		row.set_meta("source_id", sid)
		row.set_meta("read", is_read)
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
		row.text = "%s  %s  -  %s (%s)" % [
			"[READ]" if is_read else "[UNREAD]",
			str(src.display_name), _zone_label(ds, str(src.zone_id)), str(src.kind),
		]
		row.add_theme_color_override("font_color",
			UIStyles.COLORS.accent_green if is_read else UIStyles.COLORS.text_secondary)
		var target_id := sid
		var target_zone := str(src.zone_id)
		row.pressed.connect(func(): open_source(target_id, _player_id, target_zone))
		_shelf_box.add_child(row)
	_status_label.visible = true
	_status_label.text = "Lore sources read: %d of %d." % [read_n, items.size()]


func _zone_label(ds, zone_id: String) -> String:
	if ds != null and ds.has_method("get_zone"):
		var zone = ds.get_zone(zone_id)
		if zone != null and str(zone.get("display_name")) != "":
			return str(zone.get("display_name"))
	return zone_id
