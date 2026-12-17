## FactionUI - faction standing, allegiance and the faction roster.
extends "res://ui/components/ui_panel.gd"
class_name FactionUI

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _factionmanager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FactionManager")) if tree and tree.root else null

## FactionUI - Faction reputation and war status display
## Shows player's faction standings, reputation, and war declarations
var _factions: Array = []
var _selected_faction: Dictionary = {}

func _ready() -> void:
	super._ready()
	set_title("Factions")
	set_panel_size(Vector2(500, 400))
	_seat_in_canvas()

## Centre the board in the canvas through the base's one seat. Without this
## the pane sat flush in the top-left corner over the HUD.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(500, 400))

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

	# Faction list (scrollable)
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "FactionScroll"
	scroll.custom_minimum_size.y = 300
	main.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "FactionList"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", UIStyles.space("xs"))
	scroll.add_child(list)

func _on_open() -> void:
	_seat_in_canvas()
	_refresh_factions()

func _refresh_factions() -> void:
	var list: VBoxContainer = get_node_or_null("Panel/Main/FactionScroll/FactionList")
	if not list:
		return

	# Clear existing
	for child in list.get_children():
		child.queue_free()

	if not _factionmanager():
		list.add_child(_empty_state("Factions unavailable",
			"Faction records cannot be read right now."))
		return

	# Load all factions
	_factions = _factionmanager().get_all_factions()

	if _factions.is_empty():
		list.add_child(_empty_state("No factions yet",
			"Faction standing will appear here once records load."))
		return

	for faction in _factions:
		var row := _create_faction_row(faction)
		list.add_child(row)

## An empty roster says so in a titled card instead of leaving a blank dark
## body: the same shape Market, Container, Party and Guild use.
func _empty_state(title_text: String, hint_text: String) -> Control:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyState"
	card.theme_type_variation = "CardPanel"
	# Pin the wrap width inside the 500-wide board: a wrapped Label with no
	# authored width reports one character per line as its minimum height.
	card.custom_minimum_size.x = 300.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return center

func _create_faction_row(faction) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 50
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(hbox)

	# Faction name. The Faction schema field is display_name (reading
	# "name" rendered a column of "?" -- round-12 screenshot). Fall
	# back hard so a row can never be anonymous again.
	var name_lbl := Label.new()
	var faction_name: String = _field(faction, "display_name", "")
	if faction_name == "":
		faction_name = _field(faction, "name", "")
	if faction_name == "":
		faction_name = _field(faction, "id", "Unknown faction")
	name_lbl.text = faction_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(name_lbl)

	# Reputation badge
	var rep_lbl := Label.new()
	var player_rep: int = 0
	if _player_id != "" and _factionmanager():
		player_rep = _factionmanager().get_reputation(_player_id, _field(faction, "id", ""))
	rep_lbl.text = "Rep: %d" % player_rep
	rep_lbl.add_theme_color_override("font_color", _get_rep_color(player_rep))
	hbox.add_child(rep_lbl)

	# War indicator
	if _factionmanager() and _factionmanager().get_faction_wars(_field(faction, "id", "")).size() > 0:
		var war_lbl := Label.new()
		war_lbl.text = " [AT WAR]"
		war_lbl.add_theme_color_override("font_color", UIStyles.COLORS.error)
		hbox.add_child(war_lbl)

	return panel

func _get_rep_color(rep: int) -> Color:
	if rep >= 10000:
		return UIStyles.COLORS.accent_gold
	elif rep >= 5000:
		return UIStyles.COLORS.success
	elif rep >= 1000:
		return UIStyles.COLORS.info
	elif rep >= 0:
		return UIStyles.COLORS.text_primary
	else:
		return UIStyles.COLORS.warning

func set_player_id(player_id: String) -> void:
	_player_id = player_id
	if visible:
		_refresh_factions()


## Resource.get(key, default) lost its default arg in 4.7.2; factions may
## arrive as Dictionary or Resource, so read defensively through either.
func _field(obj, key: String, default_val) -> Variant:
	if obj is Dictionary:
		return obj.get(key, default_val)
	if obj != null and key in obj:
		var v = obj.get(key)
		if v != null:
			return v
	return default_val
