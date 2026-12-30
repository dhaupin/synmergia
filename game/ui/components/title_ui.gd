## TitleUI - earned titles and the prefix/suffix picker.
extends "res://ui/components/ui_panel.gd"
class_name TitleUI

const TitleData = preload("res://core/schemas/title_data.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")

## The empty state, one title and one next step (the same words the character
## sheet's Titles tab uses, split the way every other empty card is).
const EMPTY_TITLES_TITLE := "No titles unlocked yet"
const EMPTY_TITLES_HINT := "Earn titles through deeds and achievements."
## The one status line's neutral sentence. The empty card owns the empty
## words, so the bottom line stays quiet until there is an action to prompt.
const STATUS_PICK := "Select Equip on a title to wear it as a prefix or a suffix."

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _titleservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TitleService")) if tree and tree.root else null

## TitleUI - Title management panel
## Allows players to view unlocked titles and equip/unequip prefix/suffix titles

## State (inherits _player_id from UIPanel)
var _unlocked_titles: Array[TitleData] = []

## THE COLOUR IS NOT THIS PANE'S TO KEEP (round 115). It lived in
## `_selected_color`, a pane-local variable seeded from a private table of raw
## colours: picking a swatch repainted this pane, closing and reopening it read
## the seed again, and nothing was ever stored or shown in the world. The key
## lives in `TitleService` now and the swatches come from the one palette.
func _color_key() -> String:
	if _player_id.is_empty(): return ""
	var svc := _titleservice()
	if svc == null or not svc.has_method("get_title_color_key"): return ""
	return str(svc.call("get_title_color_key", _player_id))

func _ink() -> Color:
	return UIStyles.title_color(_color_key())

## UI Components
var _equipped_prefix_label: Label
var _equipped_suffix_label: Label
## The painted title icon beside each slot readout (icons/titles/<name>.png).
## Hidden while the slot is empty or the record has no icon that resolves.
var _prefix_icon: TextureRect
var _suffix_icon: TextureRect
var _prefix_color_btn: Button
var _suffix_color_btn: Button
## Unequip is a real action only while that slot wears a title; with nothing
## equipped the button used to stay enabled and toast "Prefix title unequipped".
var _prefix_unequip_btn: Button
var _suffix_unequip_btn: Button
## The unlocked titles are row buttons inside one DragScroll body. They used to
## be an ItemList wrapped in a DragScroll: an inner list that owns its own
## scrollbar inside a scroll body is a nested scroller (the character sheet's
## Titles tab named the same defect), and an ItemList row cannot carry the
## caption or the tap-floor Equip button the other panes' rows carry.
var _titles_rows: VBoxContainer
var _titles_scroll: Control
var _titles_empty: CenterContainer
var _preview_label: Label
var _status_label: Label
## The unlocked-count caption beside the list heading.
var _titles_count: Label = null

## The live tap floor, never below the 36 px minimum the inputs law names.
func _floor_h() -> float:
	return maxf(36.0, UIStyles.tap_floor())

func _ready() -> void:
	super._ready()
	set_title("Titles")
	set_panel_size(Vector2(520, 460))
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor_sizes):
		vp.size_changed.connect(_refresh_floor_sizes)
	_refresh()
	_refresh_floor_sizes()

## Re-read the live tap floor on the slot buttons and the list rows. Built
## once at boot, the four slot buttons kept the boot glass's floor (a small
## portrait window left 113 px buttons on a 1280x720 canvas; the combat HUD
## and Journal had the same stale-floor defect).
func _refresh_floor_sizes() -> void:
	var h: float = _floor_h()
	for btn in [_prefix_color_btn, _suffix_color_btn, _prefix_unequip_btn, _suffix_unequip_btn]:
		if btn != null and is_instance_valid(btn):
			btn.custom_minimum_size.y = h
	if _titles_rows != null and is_instance_valid(_titles_rows):
		for child in _titles_rows.get_children():
			for node in child.find_children("Equip_*", "Button", true, false):
				var equip := node as Button
				if equip != null:
					equip.custom_minimum_size.y = h

## The one section heading (the Market and Blacksmith law): the accent gold at
## the label rung. "Preview" and "Unlocked Titles" used to paint the gold on a
## bare default-size label, so a section title read at body size.
func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return label

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# Preview section
	var preview_section := _create_preview_section()
	main.add_child(preview_section)

	# Equipped titles section
	var equipped_section := _create_equipped_section()
	main.add_child(equipped_section)

	# Separator
	var sep := HSeparator.new()
	sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(sep)

	# Unlocked titles list
	var list_section := _create_titles_list_section()
	main.add_child(list_section)

	# The status line (the Market / Bank / Housing law): one sentence that says
	# what to do, what just happened, or why it did not. A toast was the only
	# answer before, and a toast is gone before a slow reader sees it.
	_status_label = _make_status_line()
	main.add_child(_status_label)
	_set_status("")

func _create_preview_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = "PreviewSection"
	section.add_theme_constant_override("separation", UIStyles.space("xs"))
	section.add_child(_heading("Preview"))

	# The sample name rides a CardPanel: the same raised plate the empty cards
	# and the Market rows sit on, so the preview reads as a nameplate sample
	# rather than a loose line of text.
	var card := PanelContainer.new()
	card.name = "PreviewCard"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	section.add_child(card)

	_preview_label = Label.new()
	_preview_label.name = "PreviewLabel"
	_preview_label.text = UIStyles.PREVIEW_BASE_NAME
	_preview_label.tooltip_text = UIStyles.PREVIEW_BASE_NAME
	_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# One line, ellipsized, full name on hover. An autowrap label measures its
	# height at width 0 before the first layout pass (the Blacksmith board's
	# 777 px first-paint blowup); a nameplate sample must never grow the board.
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preview_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	card.add_child(_preview_label)

	return section

func _create_equipped_section() -> HBoxContainer:
	var section := HBoxContainer.new()
	section.name = "EquippedSection"
	section.add_theme_constant_override("separation", UIStyles.space("md"))
	section.add_child(_create_slot_box("prefix"))
	section.add_child(_create_slot_box("suffix"))
	return section

## One worn-title slot: a caption, the equipped value (or the one empty word)
## and the two buttons in one tap-floor row. The buttons used to be bare
## `Button.new()` in the default style, one above the other; now they are the
## ghost family from the theme, each with an own accessible name and tooltip.
func _create_slot_box(slot: String) -> VBoxContainer:
	var is_prefix: bool = slot == "prefix"
	var cap_text: String = "Prefix" if is_prefix else "Suffix"
	var box := VBoxContainer.new()
	box.name = "PrefixBox" if is_prefix else "SuffixBox"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", UIStyles.space("xs"))

	var caption := Label.new()
	caption.text = cap_text
	caption.theme_type_variation = "CaptionLabel"
	box.add_child(caption)

	var value_row := HBoxContainer.new()
	value_row.name = "PrefixValueRow" if is_prefix else "SuffixValueRow"
	value_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	box.add_child(value_row)

	# The worn title's painted icon, beside its name. 24 px, not the 32 px
	# row icon: the slot row must stay at the value label's own height, or the
	# Titles content minimum grows past the 800x450 floor's 92% clamp
	# (test_settings_title_ferry_pass13). Empty slot -> hidden.
	var slot_icon := TextureRect.new()
	slot_icon.name = "PrefixIcon" if is_prefix else "SuffixIcon"
	slot_icon.custom_minimum_size = Vector2(24, 24)
	slot_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	slot_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_icon.visible = false
	value_row.add_child(slot_icon)

	var value := Label.new()
	value.name = "PrefixLabel" if is_prefix else "SuffixLabel"
	value.text = UIStyles.EMPTY_TEXT
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	value.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	value_row.add_child(value)

	var row := HBoxContainer.new()
	row.name = "PrefixActions" if is_prefix else "SuffixActions"
	row.add_theme_constant_override("separation", UIStyles.space("xs"))
	box.add_child(row)

	var color_btn := create_accessible_button("Color", "Pick the colour your title shows in.")
	color_btn.name = "PrefixColorBtn" if is_prefix else "SuffixColorBtn"
	color_btn.theme_type_variation = "GhostButton"
	color_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_btn.custom_minimum_size.y = _floor_h()
	UIStyles.apply_accessibility(color_btn, "%s title colour" % cap_text,
		"Pick the colour your title shows in.")
	if is_prefix:
		color_btn.pressed.connect(_on_prefix_color_clicked)
	else:
		color_btn.pressed.connect(_on_suffix_color_clicked)
	row.add_child(color_btn)

	var unequip_btn := create_accessible_button("Unequip", "No %s title is equipped." % slot)
	unequip_btn.name = "PrefixUnequipBtn" if is_prefix else "SuffixUnequipBtn"
	unequip_btn.theme_type_variation = "GhostButton"
	unequip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unequip_btn.custom_minimum_size.y = _floor_h()
	unequip_btn.disabled = true
	if is_prefix:
		unequip_btn.pressed.connect(_on_unequip_prefix)
	else:
		unequip_btn.pressed.connect(_on_unequip_suffix)
	row.add_child(unequip_btn)

	if is_prefix:
		_equipped_prefix_label = value
		_prefix_color_btn = color_btn
		_prefix_unequip_btn = unequip_btn
		_prefix_icon = slot_icon
	else:
		_equipped_suffix_label = value
		_suffix_color_btn = color_btn
		_suffix_unequip_btn = unequip_btn
		_suffix_icon = slot_icon
	return box

func _create_titles_list_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = "TitlesListSection"
	section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", UIStyles.space("xs"))

	# The heading and the count share one row: the heading keeps the same gold
	# label rung, the count reads how much of the catalog is earned.
	var head_row := HBoxContainer.new()
	head_row.name = "TitlesListHeader"
	head_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	head_row.add_child(_heading("Unlocked Titles"))
	_titles_count = Label.new()
	_titles_count.name = "TitlesCount"
	_titles_count.theme_type_variation = "CaptionLabel"
	_titles_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titles_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_titles_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_titles_count.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head_row.add_child(_titles_count)
	section.add_child(head_row)

	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "TitlesScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 72.0
	section.add_child(scroll)
	_titles_scroll = scroll

	_titles_rows = VBoxContainer.new()
	_titles_rows.name = "TitlesList"
	_titles_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titles_rows.add_theme_constant_override("separation", UIStyles.space("xs"))
	# Reserve the vertical scrollbar's lane (the Market gutter law): the bar is
	# drawn at the scroll body's right edge, so a row that filled the full width
	# had the right end of its Equip button clipped under the bar. Measured on
	# the T106 Titles pane frame: row right edge 884, bar lane 870..884.
	var gutter := MarginContainer.new()
	gutter.name = "TitlesListGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	gutter.add_child(_titles_rows)
	scroll.set_content(gutter)

	# An empty roster says so in a centred card instead of leaving a blank dark
	# list; the hint tells a new hero how titles are earned.
	_titles_empty = CenterContainer.new()
	_titles_empty.name = "TitlesEmpty"
	_titles_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titles_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_titles_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var empty_card := PanelContainer.new()
	empty_card.name = "EmptyCard"
	empty_card.theme_type_variation = "CardPanel"
	empty_card.custom_minimum_size.x = 380.0
	empty_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_titles_empty.add_child(empty_card)
	var empty_box := VBoxContainer.new()
	empty_box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	empty_card.add_child(empty_box)
	# Single-line labels (ellipsis + tooltip): an autowrap label measures its
	# height at width 0 before the first layout and seats the board at the 92%
	# cap instead of its authored size.
	var empty_title := Label.new()
	empty_title.name = "EmptyTitle"
	empty_title.text = EMPTY_TITLES_TITLE
	empty_title.tooltip_text = EMPTY_TITLES_TITLE
	UIStyles.apply_panel_title(empty_title)
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	empty_box.add_child(empty_title)
	var empty_hint := Label.new()
	empty_hint.name = "EmptyHint"
	empty_hint.text = EMPTY_TITLES_HINT
	empty_hint.tooltip_text = EMPTY_TITLES_HINT
	empty_hint.theme_type_variation = "CaptionLabel"
	empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	empty_box.add_child(empty_hint)
	_titles_empty.visible = false
	section.add_child(_titles_empty)

	return section

## The one status line (the Bank pane's VaultStatus): a muted body-rung line
## under the list, one sentence for the state, ellipsis-trimmed with the full
## words in its tooltip, announced politely to screen readers.
func _make_status_line() -> Label:
	var label := Label.new()
	label.name = "TitlesStatus"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	UIStyles.set_live_region(label, UIStyles.LIVE_POLITE)
	return label

func _set_status(text: String, tone: String = "neutral") -> void:
	if _status_label == null or not is_instance_valid(_status_label):
		return
	_status_label.text = text
	_status_label.tooltip_text = text
	# The empty card already carries the message. A second line under it was
	# the same hint twice and left a dead gap at the bottom of the pane.
	_status_label.visible = not text.is_empty()
	var ink: Color = UIStyles.COLORS.text_secondary
	if tone == "ok":
		ink = UIStyles.COLORS.success
	elif tone == "error":
		ink = UIStyles.COLORS.error
	_status_label.add_theme_color_override("font_color", ink)

## One unlocked title as a row: the name and what form it can wear on the left,
## a Worn badge when the title is equipped right now, and an Equip button at
## the tap floor on the right (the Housing and Mounts row shape). The button
## opens the equip dialog; a title with no form at all is disabled and says why.
func _make_title_row(title: TitleData, worn_text: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "TitleRow_%s" % title.id
	row.add_theme_constant_override("separation", UIStyles.space("sm"))

	var forms: Array[String] = []
	if title.has_prefix():
		forms.append("prefix")
	if title.has_suffix():
		forms.append("suffix")

	# The title's painted icon (icons/titles/<name>.png), leading the row like
	# the other list rows' icons. A record with no resolvable icon hides it and
	# the text still carries the row.
	var icon := TextureRect.new()
	icon.name = "TitleIcon"
	icon.custom_minimum_size = Vector2(32, 32)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_path: String = str(title.icon_path) if title != null else ""
	icon.texture = IconResolver.try_icon(icon_path) if icon_path != "" else null
	icon.visible = icon.texture != null
	row.add_child(icon)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.add_theme_constant_override("separation", 0)
	row.add_child(text_col)

	var name_label := Label.new()
	name_label.name = "TitleName"
	name_label.text = title.display_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	text_col.add_child(name_label)

	var hint := Label.new()
	hint.name = "TitleForms"
	hint.theme_type_variation = "CaptionLabel"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.text = _forms_caption(forms)
	hint.tooltip_text = title.description if title.description != "" else hint.text
	text_col.add_child(hint)

	# Which slot wears this title right now, in the success ink. The list used
	# to look identical whether a title was worn or not; a player had to read
	# the two slot boxes above to learn it.
	var worn_badge := Label.new()
	worn_badge.name = "WornBadge"
	worn_badge.theme_type_variation = "CaptionLabel"
	worn_badge.text = worn_text
	worn_badge.visible = worn_text != ""
	worn_badge.tooltip_text = worn_text
	worn_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	worn_badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	worn_badge.add_theme_color_override("font_color", UIStyles.COLORS.success)
	row.add_child(worn_badge)

	var equip_btn := UIStyles.create_accessible_button("Equip",
		"Equip %s" % title.display_name,
		title.description if title.description != "" else "Choose this title as a prefix or a suffix.")
	equip_btn.name = "Equip_%s" % title.id
	equip_btn.theme_type_variation = "PrimaryButton"
	equip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	equip_btn.custom_minimum_size.y = _floor_h()
	if forms.is_empty():
		equip_btn.disabled = true
		equip_btn.tooltip_text = "This title has no prefix or suffix form."
		UIStyles.apply_accessibility(equip_btn, "Equip %s" % title.display_name, equip_btn.tooltip_text)
	equip_btn.pressed.connect(_on_title_row_pressed.bind(title))
	row.add_child(equip_btn)
	return row

func _forms_caption(forms: Array[String]) -> String:
	if forms.is_empty():
		return "No prefix or suffix form."
	if forms.size() == 2:
		return "Prefix and suffix title"
	return "Prefix title" if forms[0] == "prefix" else "Suffix title"

## The worn line for one title row, or "" when the title is not worn. One
## owner for the two slots so the badge can never disagree with the boxes.
static func _worn_caption(title: TitleData, prefix: TitleData, suffix: TitleData) -> String:
	if title == null:
		return ""
	var wears_prefix: bool = prefix != null and prefix.id == title.id
	var wears_suffix: bool = suffix != null and suffix.id == title.id
	if wears_prefix and wears_suffix:
		return "Worn as prefix and suffix"
	if wears_prefix:
		return "Worn as prefix"
	if wears_suffix:
		return "Worn as suffix"
	return ""

## ============================================================================
## PUBLIC API
## ============================================================================

func set_player(player_id: String) -> void:
	_player_id = player_id
	_refresh()

## ============================================================================
## REFRESH
## ============================================================================

func _on_open() -> void:
	_refresh()

func _refresh() -> void:
	var svc := _titleservice()
	if _player_id.is_empty() and svc != null:
		_player_id = svc.get_local_player_id()

	if _player_id.is_empty() or svc == null:
		return
	# _setup_content bails early when the panel is not ready yet; the refresh
	# helpers below dereference its nodes, so they must be guarded too.
	if _titles_rows == null or _preview_label == null:
		return

	# Load unlocked titles
	_unlocked_titles = svc.get_unlocked_titles(_player_id)

	# Update UI
	_update_equipped_display()
	_update_titles_list()
	_update_preview()
	_set_status(STATUS_PICK if not _unlocked_titles.is_empty() else "")

func _update_equipped_display() -> void:
	# Labels are built lazily; this can run before they exist.
	if _equipped_prefix_label == null or _equipped_suffix_label == null:
		return
	var svc := _titleservice()
	if svc == null:
		return
	var prefix: TitleData = svc.get_equipped_prefix(_player_id)
	var suffix: TitleData = svc.get_equipped_suffix(_player_id)
	_show_slot(_equipped_prefix_label, _prefix_unequip_btn, prefix, "prefix")
	_show_slot(_equipped_suffix_label, _suffix_unequip_btn, suffix, "suffix")

## One slot's readout, its ink (the saved title colour) and the Unequip gate:
## the button is disabled while the slot is empty and its tooltip says why.
func _show_slot(value: Label, unequip: Button, title: TitleData, slot: String) -> void:
	var worn: bool = title != null
	var shown: String = UIStyles.EMPTY_TEXT
	if title != null:
		shown = ("[%s]" % title.prefix_form) if slot == "prefix" else title.suffix_form
	value.text = shown
	value.tooltip_text = shown if worn else ""
	value.add_theme_color_override("font_color", _ink() if worn else UIStyles.COLORS.text_disabled)
	var slot_icon: TextureRect = _prefix_icon if slot == "prefix" else _suffix_icon
	if slot_icon != null and is_instance_valid(slot_icon):
		var icon_path: String = str(title.icon_path) if worn else ""
		var icon_tex: Texture2D = IconResolver.try_icon(icon_path) if icon_path != "" else null
		slot_icon.texture = icon_tex
		slot_icon.visible = icon_tex != null
	if unequip == null or not is_instance_valid(unequip):
		return
	unequip.disabled = not worn
	var why: String = ("Clear the equipped %s title." % slot) if worn else ("No %s title is equipped." % slot)
	unequip.tooltip_text = why
	UIStyles.apply_accessibility(unequip, "Unequip %s title" % slot, why)

func _update_titles_list() -> void:
	if _titles_rows == null or not is_instance_valid(_titles_rows):
		return
	for child in _titles_rows.get_children():
		_titles_rows.remove_child(child)
		child.queue_free()

	var svc := _titleservice()
	var prefix: TitleData = svc.get_equipped_prefix(_player_id) if svc != null else null
	var suffix: TitleData = svc.get_equipped_suffix(_player_id) if svc != null else null
	for title: TitleData in _unlocked_titles:
		_titles_rows.add_child(_make_title_row(title, _worn_caption(title, prefix, suffix)))

	if _titles_count != null and is_instance_valid(_titles_count):
		var total: int = 0
		if svc != null and svc.has_method("get_all_titles"):
			var catalog: Variant = svc.call("get_all_titles")
			if catalog is Array:
				total = (catalog as Array).size()
		var counted: String = "%d of %d unlocked" % [_unlocked_titles.size(), total] if total > 0 \
			else "%d unlocked" % _unlocked_titles.size()
		_titles_count.text = counted
		_titles_count.tooltip_text = counted

	var has_titles: bool = not _unlocked_titles.is_empty()
	if _titles_empty != null and is_instance_valid(_titles_empty):
		_titles_empty.visible = not has_titles
	if _titles_scroll != null and is_instance_valid(_titles_scroll):
		_titles_scroll.visible = has_titles

func _update_preview() -> void:
	if _preview_label == null:
		return
	var svc := _titleservice()
	var base_name := UIStyles.PREVIEW_BASE_NAME
	var full_name := base_name
	if svc != null:
		var prefix: TitleData = svc.get_equipped_prefix(_player_id)
		var suffix: TitleData = svc.get_equipped_suffix(_player_id)
		if prefix != null:
			full_name = "[%s] %s" % [prefix.prefix_form, full_name]
		if suffix != null:
			full_name = "%s, %s" % [full_name, suffix.suffix_form]

	_preview_label.text = full_name
	_preview_label.tooltip_text = full_name
	_preview_label.add_theme_color_override("font_color", _ink())
	_refresh_floor_sizes()

## ============================================================================
## EVENT HANDLERS
## ============================================================================

func _on_title_row_pressed(title: TitleData) -> void:
	if title == null:
		return
	_show_equip_dialog(title)

func _show_equip_dialog(title: TitleData) -> void:
	if title == null:
		return
	InteractionModal.show_content(self, title.display_name, title.description,
		_build_equip_dialog.bind(title), "", false)

## Put the title's painted icon on an equip-dialog action button, capped at
## 24 px (the slot icon's rung) by the Button's icon_max_width constant so a
## painted source never grows the CTA row. No resolvable icon -> no icon; the
## button text still carries the action.
func _apply_action_icon(btn: Button, tex: Texture2D) -> void:
	if btn == null:
		return
	btn.icon = tex
	if tex != null:
		btn.expand_icon = false
		btn.add_theme_constant_override("icon_max_width", 24)

## The equip dialog's rows: the title's painted icon and form caption lead,
## then one button per form the title can wear (green for the prefix, gold for
## the suffix -- both in the theme's CTA families and at the tap floor, each
## carrying the title's own icon) or a caption saying the title wears no form.
func _build_equip_dialog(content: VBoxContainer, modal: Control, title: TitleData) -> void:
	var icon_path: String = str(title.icon_path) if title != null else ""
	var icon_tex: Texture2D = IconResolver.try_icon(icon_path) if icon_path != "" else null
	var forms: Array[String] = []
	if title.has_prefix():
		forms.append("prefix")
	if title.has_suffix():
		forms.append("suffix")
	# The dialog's leading row: the same 32 px painted icon the unlocked row
	# carries (hidden when the record has no icon that resolves), beside the
	# form caption. The modal already shows the name and description above.
	var head_row := HBoxContainer.new()
	head_row.name = "EquipTitleRow"
	head_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	content.add_child(head_row)
	var head_icon := TextureRect.new()
	head_icon.name = "EquipTitleIcon"
	head_icon.custom_minimum_size = Vector2(32, 32)
	head_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	head_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_icon.texture = icon_tex
	head_icon.visible = icon_tex != null
	head_row.add_child(head_icon)
	var forms_label := Label.new()
	forms_label.name = "EquipForms"
	forms_label.text = _forms_caption(forms)
	forms_label.theme_type_variation = "CaptionLabel"
	forms_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forms_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	forms_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head_row.add_child(forms_label)

	var equip_hbox := HBoxContainer.new()
	equip_hbox.name = "EquipActions"
	equip_hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	content.add_child(equip_hbox)
	if title.has_prefix():
		var prefix_btn := UIStyles.create_accessible_button("Equip as Prefix",
			"Equip %s as your prefix title" % title.display_name,
			"Your name shows as [%s] %s." % [title.prefix_form, UIStyles.PREVIEW_BASE_NAME])
		prefix_btn.name = "EquipPrefixAction"
		prefix_btn.theme_type_variation = "PrimaryButton"
		prefix_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prefix_btn.custom_minimum_size.y = UIStyles.tap_floor()
		_apply_action_icon(prefix_btn, icon_tex)
		prefix_btn.pressed.connect(func() -> void:
			modal.close_modal()
			_equip_title(title.id, "prefix")
		)
		equip_hbox.add_child(prefix_btn)
	if title.has_suffix():
		var suffix_btn := UIStyles.create_accessible_button("Equip as Suffix",
			"Equip %s as your suffix title" % title.display_name,
			"Your name shows as %s, %s." % [UIStyles.PREVIEW_BASE_NAME, title.suffix_form])
		suffix_btn.name = "EquipSuffixAction"
		suffix_btn.theme_type_variation = "GoldButton"
		suffix_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		suffix_btn.custom_minimum_size.y = UIStyles.tap_floor()
		_apply_action_icon(suffix_btn, icon_tex)
		suffix_btn.pressed.connect(func() -> void:
			modal.close_modal()
			_equip_title(title.id, "suffix")
		)
		equip_hbox.add_child(suffix_btn)
	if not title.has_prefix() and not title.has_suffix():
		var no_forms := Label.new()
		no_forms.name = "NoForms"
		no_forms.text = "This title has no prefix or suffix form to equip."
		no_forms.theme_type_variation = "CaptionLabel"
		no_forms.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		equip_hbox.add_child(no_forms)

func _equip_title(title_id: String, slot: String) -> void:
	var svc := _titleservice()
	if svc == null or not svc.equip(_player_id, title_id, slot):
		show_notification("Failed to equip title", false)
		_set_status("Could not equip that title.", "error")
		return
	var title: TitleData = svc.get_title(title_id)
	var shown: String = title.display_name if title != null else title_id
	show_notification("Title equipped!")
	_refresh()
	_set_status("Equipped %s as your %s title." % [shown, slot], "ok")

func _on_unequip_prefix() -> void:
	# Only a slot that wears a title can clear it; the button is disabled while
	# empty and this guard covers a stale press too.
	var svc := _titleservice()
	if svc == null or svc.get_equipped_prefix(_player_id) == null:
		return
	svc.unequip(_player_id, "prefix")
	show_notification("Prefix title unequipped")
	_refresh()
	_set_status("Prefix title unequipped.", "ok")

func _on_unequip_suffix() -> void:
	var svc := _titleservice()
	if svc == null or svc.get_equipped_suffix(_player_id) == null:
		return
	svc.unequip(_player_id, "suffix")
	show_notification("Suffix title unequipped")
	_refresh()
	_set_status("Suffix title unequipped.", "ok")

func _on_prefix_color_clicked() -> void:
	_show_color_picker("prefix")

func _on_suffix_color_clicked() -> void:
	_show_color_picker("suffix")


## One picker for both slots, because the colour is the PLAYER's, not a slot's
## (the service stores one key). The row is the shared swatch builder, so this
## pane and the character sheet cannot offer different colours.
func _show_color_picker(_slot: String) -> void:
	InteractionModal.show_content(self, "Title Color",
		"Your title shows in this colour, to every player who can read your nameplate.",
		func(content: VBoxContainer, modal: Control) -> void:
			content.add_child(UIStyles.create_swatch_row(_color_key(),
				func(key: String) -> void:
					_apply_color_key(key)
					modal.close_modal()
			)),
		"", false)


## Store the pick and re-read it: `_refresh` redraws from the service, so this
## pane is showing what a reopen would show.
func _apply_color_key(key: String) -> void:
	var svc := _titleservice()
	if svc == null or not svc.has_method("set_title_color_key"):
		show_notification("Could not save the title colour", false)
		_set_status("Could not save the title colour.", "error")
		return
	if not bool(svc.call("set_title_color_key", _player_id, key)):
		show_notification("Could not save the title colour", false)
		_set_status("Could not save the title colour.", "error")
		return
	show_notification("Title colour saved")
	_refresh()
	_set_status("Title colour saved.", "ok")
