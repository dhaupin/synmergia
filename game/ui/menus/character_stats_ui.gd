## CharacterStatsUI - In-game character stats panel
## Shows all stats, allocated points, and allows allocation.
##
## One authored board: a summary card (available points and the class's focal
## stats) over a drag-scroll list -- Primary Stats (the canonical six, each a
## label / value / allocation / tier / stepper grid row) and Derived Stats (the
## live body's pools). A character with no sheet shows ONE empty card instead
## of a wall of dashes.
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

## One authored board: the columns need room for the name, value, "+N",
## tier mark and two tap-floor steppers. The base viewport clamp shrinks the
## board to the 92% box on 800x450 (414 px tall); the list rides a DragScroll,
## so the authored height scrolls there instead of forcing the plate taller.
const PANEL_W: float = 420.0
const PANEL_H: float = 600.0
## The wrap floor for a wrapping label inside a VBox (never a zero-width box).
const WRAP_FLOOR: float = 200.0
## One stepper column: every Minus/Plus button shares this width; its height is
## the row floor (see _row_floor).
const _STEP_MIN_W: float = 40.0
## The header strip height and the derived-line pitch.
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
## The sheet body (summary card + scrolling list) and the empty card shown in
## its place when there is no sheet. Exactly one of them is visible.
var _body: VBoxContainer
var _empty_state: CenterContainer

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

## The tap floor for the +/- verbs: the authored 36 px minimum or the live tap
## floor, whichever is taller (the channel settings row law).
func _row_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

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
	# The pane is built while the world boots, often before the window has its
	# final size, so the tap floor baked into the +/- verbs can be stale.
	# Re-read it on every open and resize (the channel settings row law).
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_apply_floor_sizes()
	# Seat through the one seat law (the box centred in the viewport), not a
	# bare CENTER anchor: the anchor resolves against a parent rect that may
	# still be stale on open, which left the board low and cut at the bottom.
	seat_board(Vector2(PANEL_W, PANEL_H))
	_open_impl(_player_id)

func _on_viewport_resized() -> void:
	if not visible:
		return
	_apply_floor_sizes()

func _on_close() -> void:
	# The next open re-reads the entity's sheet. Keeping the old one across a
	# close is how a panel ends up showing the previous character's stats -- and
	# dropping the data without clearing the WIDGETS left the same numbers on
	# screen, so a body with no sheet opened to the last character's values.
	_character_data = null
	_paint_empty()


## Every number on the sheet belongs to ONE character. This is the state before
## (or without) one: an em dash, no tier marks, no allocation buttons, and the
## empty card in place of the list.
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
	_show_empty(true)

## One state, one face: the sheet body or the empty card. Never both.
func _show_empty(is_empty: bool) -> void:
	if _body != null and is_instance_valid(_body):
		_body.visible = not is_empty
	if _empty_state != null and is_instance_valid(_empty_state):
		_empty_state.visible = is_empty

func _setup_panel() -> void:
	set_title("Character Stats")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

func _setup_content() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var main := add_content_to_panel(panel)
	var header := main.get_node_or_null("Header") as Control
	if header:
		header.custom_minimum_size.y = HEADER_HEIGHT
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# The sheet body: summary card over the scrolling list. It hides as a
	# whole when there is no sheet, so the empty card speaks alone.
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(_body)

	# Summary card: the points still to spend and the class's focal stats, the
	# two facts an allocating player checks before touching a row.
	var summary := PanelContainer.new()
	summary.name = "Summary"
	summary.theme_type_variation = "CardPanel"
	_body.add_child(summary)

	var summary_box := VBoxContainer.new()
	summary_box.name = "SummaryBox"
	summary_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	summary.add_child(summary_box)

	var points_box := HBoxContainer.new()
	points_box.name = "PointsBox"
	summary_box.add_child(points_box)

	_stat_points_label = Label.new()
	_stat_points_label.name = "StatPointsLabel"
	_stat_points_label.text = "Available Points: --"
	_stat_points_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stat_points_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stat_points_label.custom_minimum_size.x = WRAP_FLOOR
	_stat_points_label.add_theme_color_override("font_color", UIStyles.COLORS.points_available)
	UIStyles.set_live_region(_stat_points_label)
	points_box.add_child(_stat_points_label)

	_focal_label = Label.new()
	_focal_label.name = "FocalLabel"
	_focal_label.text = ""
	_focal_label.theme_type_variation = "CaptionLabel"
	_focal_label.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	_focal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_focal_label.custom_minimum_size.x = WRAP_FLOOR
	_focal_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_box.add_child(_focal_label)

	# Stats scroll area
	# THE CANONICAL DRAG-SCROLL LAW: one handler (DragScroll) owns this
	# surface; the hand-patched per-tab tweak this comment used to carry
	# predated the canonical class.
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# A minimum body so the list keeps a usable view under the 800x450 clamp.
	scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 6)
	# Touch drag scrolling (play-day pass 2: scrolling worked via drag in
	# the char equips tab but not reliably as a general UX between tabs
	# and on phone -- this is Godot's ScrollContainer's own touch law).
	# DragScroll's _ready then re-dresses the body through dress_scrollbar,
	# which turns the vertical bar to AUTO so an overflowing sheet shows the
	# palette bar; sideways stays off.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = true
	_body.add_child(scroll)

	var content := VBoxContainer.new()
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", UIStyles.space("xs"))
	scroll.add_child(content)

	content.add_child(_section_heading("Primary Stats", "StatsHeader"))

	# Stats: the canonical six, in the vocabulary's own order.
	for stat in STAT_ORDER:
		var row := _build_stat_row(str(stat))
		content.add_child(row)

	# Derived stats section
	content.add_child(HSeparator.new())
	content.add_child(_section_heading("Derived Stats", "DerivedHeader"))

	var derived := ["max_health", "max_mana", "max_stamina"]
	for stat in derived:
		var row := _build_derived_row(stat)
		content.add_child(row)

	# Academy hint
	var academy_box := HBoxContainer.new()
	academy_box.name = "AcademyBox"
	academy_box.alignment = BoxContainer.ALIGNMENT_CENTER

	var hint_lbl := Label.new()
	hint_lbl.name = "AcademyHint"
	hint_lbl.text = "Visit the Skill Academy to respec stats"
	hint_lbl.theme_type_variation = "CaptionLabel"
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.custom_minimum_size.x = WRAP_FLOOR
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	legend_lbl.theme_type_variation = "CaptionLabel"
	legend_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend_lbl.custom_minimum_size.x = WRAP_FLOOR
	legend_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend_box.add_child(legend_lbl)
	content.add_child(legend_box)

	# Empty state: a centred card (gold title over a muted hint), the shape the
	# other boards use. A body with no sheet used to open to a full grid of
	# dashes; now the card names the state in one place.
	_empty_state = CenterContainer.new()
	_empty_state.name = "EmptyState"
	_empty_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_state.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_state.visible = false
	main.add_child(_empty_state)

	var empty_card := PanelContainer.new()
	empty_card.name = "EmptyCard"
	empty_card.theme_type_variation = "CardPanel"
	empty_card.custom_minimum_size.x = float(UIStyles.space("xl") * 11 + UIStyles.space("sm"))
	empty_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_state.add_child(empty_card)

	var empty_box := VBoxContainer.new()
	empty_box.name = "EmptyBox"
	empty_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	empty_card.add_child(empty_box)

	var empty_title := Label.new()
	empty_title.name = "EmptyTitle"
	empty_title.text = "No character sheet"
	UIStyles.apply_panel_title(empty_title)
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(empty_title)

	var empty_hint := Label.new()
	empty_hint.name = "EmptyHint"
	empty_hint.text = "Stats appear here when this character has a sheet to show."
	empty_hint.theme_type_variation = "CaptionLabel"
	empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_hint.custom_minimum_size.x = WRAP_FLOOR
	empty_box.add_child(empty_hint)

	# Start in the empty state so an unopened board never paints the "--" build
	# placeholders as if they were data.
	_paint_empty()

## A section heading, the same gold and rung the other boards' headings use
## (character panel, room board).
func _section_heading(text: String, node_name: String) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	lbl.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return lbl

## One label/value grid row per primary: Name | focal mark | Value | "+N" |
## tier mark | Minus | Plus. Every column has a fixed width (except the name,
## which takes the rest and trims with an ellipsis), so values and verbs line
## up from row to row.
func _build_stat_row(stat_name: String) -> HBoxContainer:
	var floor_h: float = _row_floor()
	var row := HBoxContainer.new()
	row.name = stat_name.capitalize() + "Row"
	row.add_theme_constant_override("separation", UIStyles.space("xs"))

	# Stat name
	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat_name.capitalize()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.clip_text = true
	row.add_child(name_lbl)

	# Focal mark: the class's two focal stats carry '*', the rest an empty cell
	# of the same width (so the value column never shifts between rows).
	var focal_lbl := Label.new()
	focal_lbl.name = "Focal"
	focal_lbl.text = ""
	focal_lbl.tooltip_text = "Focal stat for this class"
	focal_lbl.custom_minimum_size.x = float(UIStyles.space("lg"))
	focal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	focal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	focal_lbl.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	row.add_child(focal_lbl)

	# Value
	var value_lbl := Label.new()
	value_lbl.name = "Value"
	value_lbl.text = "--"
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 2)
	value_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	value_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	row.add_child(value_lbl)

	# Allocated indicator
	var alloc_lbl := Label.new()
	alloc_lbl.name = "Allocated"
	alloc_lbl.text = ""
	alloc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	alloc_lbl.custom_minimum_size.x = float(UIStyles.space("xl") + UIStyles.space("md"))
	alloc_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	alloc_lbl.add_theme_color_override("font_color", UIStyles.COLORS.points_available)
	row.add_child(alloc_lbl)

	# Tier indicator
	var tier_lbl := Label.new()
	tier_lbl.name = "Tier"
	tier_lbl.text = "[C]"
	tier_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tier_lbl.custom_minimum_size.x = float(UIStyles.space("xl") + UIStyles.space("sm"))
	tier_lbl.add_theme_color_override("font_color", TIER_COLORS["common"])
	row.add_child(tier_lbl)

	# Minus button
	var minus_btn := Button.new()
	minus_btn.name = "Minus"
	minus_btn.text = "-"
	minus_btn.theme_type_variation = "GhostButton"
	minus_btn.custom_minimum_size = Vector2(maxf(_STEP_MIN_W, floor_h), floor_h)
	UIStyles.apply_accessibility(minus_btn, "Decrease %s" % stat_name.capitalize(), "Takes a point out of %s" % stat_name)
	minus_btn.pressed.connect(func(): _on_stat_minus(stat_name))
	row.add_child(minus_btn)

	# Plus button
	var plus_btn := Button.new()
	plus_btn.name = "Plus"
	plus_btn.text = "+"
	plus_btn.theme_type_variation = "GhostButton"
	plus_btn.custom_minimum_size = Vector2(maxf(_STEP_MIN_W, floor_h), floor_h)
	UIStyles.apply_accessibility(plus_btn, "Increase %s" % stat_name.capitalize(), "Puts a point into %s" % stat_name)
	plus_btn.pressed.connect(func(): _on_stat_plus(stat_name))
	row.add_child(plus_btn)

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

## The steppers are tap targets: a window resize after build must re-read the
## live floor (the buttons share its height and take the wider of it and the
## authored column width).
func _apply_floor_sizes() -> void:
	var floor_h: float = _row_floor()
	var btn_w: float = maxf(_STEP_MIN_W, floor_h)
	for stat_name in STAT_ORDER:
		var row_data: Dictionary = _stat_rows.get(stat_name, {})
		if row_data.is_empty():
			continue
		for key in ["minus_btn", "plus_btn"]:
			var btn := row_data.get(key) as Button
			if btn != null and is_instance_valid(btn):
				btn.custom_minimum_size = Vector2(btn_w, floor_h)

## One derived-stat line: muted name on the left, live pool on the right.
func _build_derived_row(stat_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = stat_name + "Row"
	row.custom_minimum_size.y = ROW_HEIGHT
	row.add_theme_constant_override("separation", UIStyles.space("xs"))

	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat_name.replace("_", " ").capitalize()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(name_lbl)

	var value_lbl := Label.new()
	value_lbl.name = "Value"
	value_lbl.text = "--"
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_lbl.custom_minimum_size.x = float(UIStyles.space("xl") * 2 + UIStyles.space("md"))
	value_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	row.add_child(value_lbl)

	_stat_rows[stat_name] = {"row": row, "value_lbl": value_lbl}

	return row

func _refresh() -> void:
	if _character_data == null:
		_paint_empty()
		return

	# A sheet is loaded: the body takes the board back from the empty card.
	_show_empty(false)

	var cls := _character_data.class_data
	var focal1 := cls.focal_stat_1 if cls else ""
	var focal2 := cls.focal_stat_2 if cls else ""

	# Update focal label. A class with no focal stats (or no class at all)
	# used to print "Focal Stats:  + " from two empty names.
	var focal_names: Array = []
	if focal1 != "":
		focal_names.append(focal1.capitalize())
	if focal2 != "":
		focal_names.append(focal2.capitalize())
	if focal_names.is_empty():
		_focal_label.text = "Focal Stats: none"
	else:
		_focal_label.text = "Focal Stats: %s" % " + ".join(focal_names)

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
