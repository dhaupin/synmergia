

## CharacterStatsUI - In-game character stats panel
## Shows all stats, allocated points, and allows allocation
extends "res://ui/components/ui_panel.gd"
class_name CharacterStatsUI

const CharacterData = preload("res://core/schemas/character_data.gd")
const GameTier = preload("res://core/schemas/game_tier.gd")
## The six rows are the ONE stat vocabulary, never a private list. This panel
## used to spell the six names twice (build and refresh); a stat added to
## StatId.PRIMARY would have had to be remembered in both places, and the two
## could drift apart silently.
const StatId = preload("res://core/schemas/stat_id.gd")
const STAT_ORDER: Array = StatId.PRIMARY

## Runtime autoload lookup (script-mode-safe; the bare identifier fails to
## compile when autoloads are absent -- script mode has no autoloads).
func _entity_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null


## The panel is a real UIPanel member. open/close/toggle/is_open and the
## Panel/Main accessors are the BASE's: one implementation owns `visible`, the
## open flag, the touch-HUD yield, the viewport clamp, the focus grab and the
## close law. This class used to shadow nine of them with a facade -- close()
## was `pass`, is_open() returned false forever, toggle() and set_title() did
## nothing, get_panel()/get_content() returned null -- while base._ready() had
## already set `visible = false`. So the NPC menu's Character Stats leg opened
## a panel nobody could see, and nothing could close it. The only thing this
## panel adds is WHO it is showing.
func _on_open() -> void:
	# Opened from an NPC: the globe body parents this panel to a 3D node, so it
	# has no Control or CanvasLayer host and its anchors resolved against a
	# zero-size box -- the board sat in the screen's top-left corner and the
	# scrim never dimmed the world. Give the root the viewport and re-seat the
	# box centred in it, like every other panel.
	if get_parent() != null and not (get_parent() is Control):
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Seat through the one seat law (the box centred in the viewport), not a
	# bare CENTER anchor: the anchor resolves against a parent rect that may
	# still be stale on open, which left the board low and cut at the bottom.
	seat_board(Vector2(380, 600))
	_open_impl(_player_id)

func _on_close() -> void:
	# The next open re-reads the entity's sheet. Keeping the old one across a
	# close is how a panel ends up showing the previous character's stats -- and
	# dropping the data without clearing the WIDGETS left the same numbers on
	# screen, so a body with no sheet opened to the last character's values.
	_character_data = null
	_paint_empty()


## Every number on the sheet belongs to ONE character. This is the state before
## (or without) one: an em dash, no tier marks, no allocation buttons.
func _paint_empty() -> void:
	if _focal_label:
		_focal_label.text = "Focal Stats: -"
	if _stat_points_label:
		_stat_points_label.text = "Available Points: -"
	_missing_stats.clear()
	for stat_name in _stat_rows:
		var row_data: Dictionary = _stat_rows[stat_name]
		if row_data.has("value_lbl"):
			row_data["value_lbl"].text = "-"
		if row_data.has("alloc_lbl"):
			row_data["alloc_lbl"].text = ""
		if row_data.has("tier_lbl"):
			row_data["tier_lbl"].text = ""
		if row_data.has("focal_lbl"):
			row_data["focal_lbl"].text = ""
		if row_data.has("plus_btn"):
			row_data["plus_btn"].disabled = true
		if row_data.has("minus_btn"):
			row_data["minus_btn"].disabled = true

const HEADER_HEIGHT: int = 40
const ROW_HEIGHT: int = 32

# Thresholds and colours both come from the canonical ladder
# (core/schemas/game_tier.gd) -- nothing tier-shaped is re-authored here.
const TIER_THRESHOLDS: Dictionary = GameTier.TIER_STAT_THRESHOLD

## The canonical palette -- the same colours the inventory border and the
## loot toast use, so a stat tier reads the same colour everywhere.
const TIER_COLORS: Dictionary = GameTier.COLORS


var _stat_rows: Dictionary = {}
## Primaries the sheet could not name on the last refresh. Empty is normal; a
## name here is a data fault (the sheet is missing a canonical stat), and the
## row shows "-" instead of a confident 0.
var _missing_stats: Array = []
var _stat_points_label: Label
var _focal_label: Label
var _academy_hint_label: Label
var _character_data: CharacterData = null

static func get_stat_tier(stat_value: int) -> Dictionary:
	if stat_value >= TIER_THRESHOLDS["mythic"]:
		return {"name": "mythic", "color": TIER_COLORS["mythic"], "label": "[M]"}
	elif stat_value >= TIER_THRESHOLDS["legendary"]:
		return {"name": "legendary", "color": TIER_COLORS["legendary"], "label": "[L]"}
	elif stat_value >= TIER_THRESHOLDS["epic"]:
		return {"name": "epic", "color": TIER_COLORS["epic"], "label": "[E]"}
	elif stat_value >= TIER_THRESHOLDS["rare"]:
		return {"name": "rare", "color": TIER_COLORS["rare"], "label": "[R]"}
	else:
		return {"name": "common", "color": TIER_COLORS["common"], "label": "[C]"}

func _setup_panel() -> void:
	set_title("Character Stats")
	# Tall enough that the derived rows and the tier legend are on the board at
	# 1280x720 without scrolling (the old 420 cut the page at "Derived Stats").
	set_panel_size(Vector2(380, 600))

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	var header := main.get_node_or_null("Header") as Control
	if header:
		header.custom_minimum_size.y = HEADER_HEIGHT

	# Stats scroll area
	# THE CANONICAL DRAG-SCROLL LAW: one handler (DragScroll) owns this
	# surface; the hand-patched per-tab tweak this comment used to carry
	# predated the canonical class.
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Touch drag scrolling (play-day pass 2: scrolling worked via drag in
	# the char equips tab but not reliably as a general UX between tabs
	# and on phone — this is Godot's ScrollContainer's own touch law).
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = true
	main.add_child(scroll)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)

	# Points available
	var points_box := HBoxContainer.new()
	points_box.name = "PointsBox"
	points_box.custom_minimum_size.y = 40

	_stat_points_label = Label.new()
	_stat_points_label.name = "StatPointsLabel"
	_stat_points_label.text = "Available Points: --"
	_stat_points_label.add_theme_color_override("font_color", UIStyles.COLORS.points_available)
	points_box.add_child(_stat_points_label)

	content.add_child(points_box)

	# Focal stats info
	_focal_label = Label.new()
	_focal_label.name = "FocalLabel"
	_focal_label.text = ""
	_focal_label.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	content.add_child(_focal_label)

	# Stats: the canonical six, in the vocabulary's own order.
	for stat in STAT_ORDER:
		var row := _build_stat_row(str(stat))
		content.add_child(row)

	# Derived stats section
	var derived_header := Label.new()
	derived_header.text = "Derived Stats"
	derived_header.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	content.add_child(derived_header)

	var derived := ["max_health", "max_mana", "max_stamina"]
	for stat in derived:
		var row := _build_derived_row(stat)
		content.add_child(row)

	# Academy hint
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 10
	content.add_child(spacer)

	var academy_box := HBoxContainer.new()
	academy_box.name = "AcademyBox"
	academy_box.alignment = BoxContainer.ALIGNMENT_CENTER

	var hint_lbl := Label.new()
	hint_lbl.name = "AcademyHint"
	hint_lbl.text = "Visit the Skill Academy to respec stats"
	hint_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	hint_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	academy_box.add_child(hint_lbl)
	content.add_child(academy_box)
	_academy_hint_label = hint_lbl

	# Tier legend
	var legend_box := HBoxContainer.new()
	legend_box.name = "LegendBox"
	legend_box.alignment = BoxContainer.ALIGNMENT_CENTER

	var legend_lbl := Label.new()
	legend_lbl.name = "Legend"
	legend_lbl.text = "[C]Common  [R]Rare  [E]Epic  [L]Legendary  [M]Mythic"
	legend_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	legend_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	legend_box.add_child(legend_lbl)
	content.add_child(legend_box)

func _build_stat_row(stat_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = stat_name.capitalize() + "Row"
	row.custom_minimum_size.y = ROW_HEIGHT

	# Stat name
	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat_name.capitalize()
	name_lbl.custom_minimum_size.x = 90
	row.add_child(name_lbl)

	# Value
	var value_lbl := Label.new()
	value_lbl.name = "Value"
	value_lbl.text = "--"
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_lbl.custom_minimum_size.x = 70
	row.add_child(value_lbl)

	# Allocated indicator
	var alloc_lbl := Label.new()
	alloc_lbl.name = "Allocated"
	alloc_lbl.text = ""
	alloc_lbl.add_theme_color_override("font_color", UIStyles.COLORS.points_available)
	alloc_lbl.custom_minimum_size.x = 40
	row.add_child(alloc_lbl)

	# Minus button
	var minus_btn := Button.new()
	minus_btn.name = "Minus"
	minus_btn.text = "-"
	minus_btn.custom_minimum_size.x = 28
	UIStyles.apply_accessibility(minus_btn, "Decrease %s" % stat_name.capitalize(), "Takes a point out of %s" % stat_name)
	minus_btn.pressed.connect(func(): _on_stat_minus(stat_name))
	row.add_child(minus_btn)

	# Plus button
	var plus_btn := Button.new()
	plus_btn.name = "Plus"
	plus_btn.text = "+"
	plus_btn.custom_minimum_size.x = 28
	UIStyles.apply_accessibility(plus_btn, "Increase %s" % stat_name.capitalize(), "Puts a point into %s" % stat_name)
	plus_btn.pressed.connect(func(): _on_stat_plus(stat_name))
	row.add_child(plus_btn)

	# Tier indicator
	var tier_lbl := Label.new()
	tier_lbl.name = "Tier"
	tier_lbl.text = "[C]"
	tier_lbl.add_theme_color_override("font_color", TIER_COLORS["common"])
	tier_lbl.custom_minimum_size.x = 30
	row.add_child(tier_lbl)

	# Focal indicator
	var focal_lbl := Label.new()
	focal_lbl.name = "Focal"
	focal_lbl.text = ""
	focal_lbl.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	row.add_child(focal_lbl)

	_stat_rows[stat_name] = {
		"row": row,
		"value_lbl": value_lbl,
		"alloc_lbl": alloc_lbl,
		"plus_btn": plus_btn,
		"minus_btn": minus_btn,
		"tier_lbl": tier_lbl,
		"focal_lbl": focal_lbl
	}

	return row

func _build_derived_row(stat_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = stat_name + "Row"
	row.custom_minimum_size.y = ROW_HEIGHT

	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat_name.replace("_", " ").capitalize()
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(name_lbl)

	var value_lbl := Label.new()
	value_lbl.name = "Value"
	value_lbl.text = "--"
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.custom_minimum_size.x = 60
	value_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	row.add_child(value_lbl)

	_stat_rows[stat_name] = {"value_lbl": value_lbl}

	return row

func _refresh() -> void:
	if _character_data == null:
		_paint_empty()
		return

	var cls := _character_data.class_data
	var focal1 := cls.focal_stat_1 if cls else ""
	var focal2 := cls.focal_stat_2 if cls else ""

	# Update focal label
	_focal_label.text = "Focal Stats: %s + %s" % [focal1.capitalize(), focal2.capitalize()]

	# Update available points
	var available := _character_data.get_available_stat_points()
	_stat_points_label.text = "Available Points: %d" % available

	# Update stats
	var all_stats: Dictionary = _character_data.get_all_stats_with_allocated()
	_missing_stats.clear()
	for stat_name in STAT_ORDER:
		var row_data: Dictionary = _stat_rows.get(stat_name)
		if not row_data:
			continue

		if not all_stats.has(stat_name):
			# A sheet that cannot name a primary is a data fault. Painting 0
			# would report a real strength of 10 as zero; say so by name.
			row_data["value_lbl"].text = "-"
			row_data["alloc_lbl"].text = ""
			row_data["tier_lbl"].text = ""
			row_data["focal_lbl"].text = ""
			row_data["plus_btn"].disabled = true
			row_data["minus_btn"].disabled = true
			_missing_stats.append(stat_name)
			continue

		var total: int = all_stats.get(stat_name, 0)
		var allocated: int = _character_data.get_allocated_points(stat_name)

		row_data["value_lbl"].text = str(total)
		row_data["alloc_lbl"].text = "+%d" % allocated if allocated > 0 else ""

		# Update tier indicator
		var tier: Dictionary = get_stat_tier(total)
		row_data["tier_lbl"].text = tier["label"]
		row_data["tier_lbl"].add_theme_color_override("font_color", tier["color"])

		# Focal indicator. This was `"" if is_focal else ""` -- both branches
		# empty, so the column could never light for any character.
		var is_focal: bool = stat_name == focal1 or stat_name == focal2
		row_data["focal_lbl"].text = "*" if is_focal else ""

		# Button states
		row_data["plus_btn"].disabled = available <= 0
		row_data["minus_btn"].disabled = allocated <= 0

	if not _missing_stats.is_empty():
		push_warning("CharacterStatsUI: sheet for '%s' has no %s" % [_player_id, ", ".join(_missing_stats)])

	# Update derived stats
	# The derived rows read the LIVE body, so they must not keep their last
	# values when the body is gone (a dead or despawned actor).
	var entity: Node3D = _get_entity()
	for derived in ["max_health", "max_mana", "max_stamina"]:
		if not _stat_rows.has(derived):
			continue
		var text := "-"
		if entity:
			match derived:
				"max_health":
					text = str(entity.max_health)
				"max_mana":
					text = str(entity.max_mana)
				"max_stamina":
					text = str(int(entity.max_stamina))
		_stat_rows[derived]["value_lbl"].text = text

## The primaries the last refresh could not paint (- rendered). A door for the
## gate and for a future diagnostics row; empty is the healthy answer.
func get_missing_stats() -> Array:
	return _missing_stats.duplicate()

func _on_stat_plus(stat_name: String) -> void:
	if _character_data == null:
		return

	if _character_data.allocate_stat_point(stat_name):
		_refresh()
		_notify_change()

func _on_stat_minus(stat_name: String) -> void:
	if _character_data == null:
		return

	if _character_data.deallocate_stat_point(stat_name):
		_refresh()
		_notify_change()

func _notify_change() -> void:
	var entity: Node3D = _get_entity()
	if entity and entity.has_method("on_stats_changed"):
		entity.on_stats_changed()

## The body this sheet is showing. `EntityService` is the one registry of
## entities by id (the panel used to ask `GameManager.get_player_entity`, a
## method no service has ever had -- so every lookup errored, returned null, and
## the sheet could never leave its empty state).
func _get_entity():
	if _player_id == "":
		return null
	var svc := _entity_service()
	if svc == null or not svc.has_method("get_entity"):
		return null
	var entity = svc.get_entity(_player_id)
	if entity == null or not is_instance_valid(entity):
		return null
	return entity

func _open_impl(player_id: String) -> void:
	_player_id = player_id
	_character_data = null

	# Read the sheet without assuming the entity HAS a `character_data` field:
	# the globe body (GlobeWorldPlayer) carries none, so `entity.character_data`
	# raised "Invalid access to property or key 'character_data'" and the live
	# panel opened empty ("Available Points: --", every stat "-"). The sheet
	# lives on GameManager's selected character; the body's own accessor and a
	# plain entity field (the test bodies) are read too.
	var entity = _get_entity()
	if entity != null:
		if "character_data" in entity and entity.character_data != null:
			_character_data = entity.character_data
		elif entity.has_method("_get_character_data"):
			var sheet = entity.call("_get_character_data")
			if sheet != null:
				_character_data = sheet
	if _character_data == null:
		var tree := Engine.get_main_loop() as SceneTree
		var gm = tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null
		if gm != null and "selected_character_data" in gm and is_instance_valid(gm.selected_character_data):
			_character_data = gm.selected_character_data

	_refresh()

func refresh() -> void:
	_refresh()
