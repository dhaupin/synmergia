## TitleUI - earned titles and the prefix/suffix picker.
extends "res://ui/components/ui_panel.gd"
class_name TitleUI

const TitleData = preload("res://core/schemas/title_data.gd")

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
var _prefix_color_btn: Button
var _suffix_color_btn: Button
## Unequip is a real action only while that slot wears a title; with nothing
## equipped the button used to stay enabled and toast "Prefix title unequipped".
var _prefix_unequip_btn: Button
var _suffix_unequip_btn: Button
var _titles_list: ItemList
var _titles_scroll: Control
var _titles_empty: CenterContainer
var _preview_label: Label

func _ready() -> void:
	super._ready()
	set_title("Titles")
	set_panel_size(Vector2(500, 450))
	_refresh()

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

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

func _create_preview_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = "PreviewSection"

	var title := Label.new()
	title.text = "Preview"
	title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	section.add_child(title)

	_preview_label = Label.new()
	_preview_label.name = "PreviewLabel"
	_preview_label.text = UIStyles.PREVIEW_BASE_NAME
	_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# A long prefix+suffix name wraps inside the pane instead of running past
	# the board's right edge.
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	section.add_child(_preview_label)

	return section

func _create_equipped_section() -> HBoxContainer:
	var section := HBoxContainer.new()
	section.name = "EquippedSection"

	# Prefix slot
	var prefix_box := VBoxContainer.new()
	prefix_box.name = "PrefixBox"
	var prefix_title := Label.new()
	prefix_title.text = "Prefix"
	prefix_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	prefix_box.add_child(prefix_title)

	_equipped_prefix_label = Label.new()
	_equipped_prefix_label.name = "PrefixLabel"
	_equipped_prefix_label.text = UIStyles.EMPTY_TEXT
	_equipped_prefix_label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	prefix_box.add_child(_equipped_prefix_label)

	_prefix_color_btn = Button.new()
	_prefix_color_btn.text = "Color"
	_prefix_color_btn.pressed.connect(_on_prefix_color_clicked)
	prefix_box.add_child(_prefix_color_btn)

	_prefix_unequip_btn = Button.new()
	_prefix_unequip_btn.text = "Unequip"
	_prefix_unequip_btn.disabled = true
	_prefix_unequip_btn.pressed.connect(_on_unequip_prefix)
	prefix_box.add_child(_prefix_unequip_btn)

	section.add_child(prefix_box)

	# Spacer
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(spacer)

	# Suffix slot
	var suffix_box := VBoxContainer.new()
	suffix_box.name = "SuffixBox"
	var suffix_title := Label.new()
	suffix_title.text = "Suffix"
	suffix_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	suffix_box.add_child(suffix_title)

	_equipped_suffix_label = Label.new()
	_equipped_suffix_label.name = "SuffixLabel"
	_equipped_suffix_label.text = UIStyles.EMPTY_TEXT
	_equipped_suffix_label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	suffix_box.add_child(_equipped_suffix_label)

	_suffix_color_btn = Button.new()
	_suffix_color_btn.text = "Color"
	_suffix_color_btn.pressed.connect(_on_suffix_color_clicked)
	suffix_box.add_child(_suffix_color_btn)

	_suffix_unequip_btn = Button.new()
	_suffix_unequip_btn.text = "Unequip"
	_suffix_unequip_btn.disabled = true
	_suffix_unequip_btn.pressed.connect(_on_unequip_suffix)
	suffix_box.add_child(_suffix_unequip_btn)

	section.add_child(suffix_box)

	return section

func _create_titles_list_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.name = "TitlesListSection"
	section.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var list_title := Label.new()
	list_title.text = "Unlocked Titles"
	list_title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	section.add_child(list_title)

	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	section.add_child(scroll)
	_titles_scroll = scroll

	_titles_list = ItemList.new()
	_titles_list.name = "TitlesList"
	_titles_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titles_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_titles_list.item_selected.connect(_on_title_selected)
	scroll.add_child(_titles_list)

	# An empty roster says so instead of leaving a blank dark list; the hint
	# tells a new hero how titles are earned.
	_titles_empty = CenterContainer.new()
	_titles_empty.name = "TitlesEmpty"
	_titles_empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_titles_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_titles_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var empty_lbl := Label.new()
	empty_lbl.text = "No titles unlocked yet. Earn titles through deeds and achievements."
	empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A wrapped label with width 0 collapses to one glyph per line inside a
	# CenterContainer; give it the section's real text width.
	empty_lbl.custom_minimum_size.x = 360.0
	empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	empty_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_titles_empty.add_child(empty_lbl)
	_titles_empty.visible = false
	section.add_child(_titles_empty)

	return section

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
	if _player_id.is_empty():
		_player_id = _titleservice().get_local_player_id()

	if _player_id.is_empty():
		return
	# _setup_content bails early when the panel is not ready yet; the refresh
	# helpers below dereference its nodes, so they must be guarded too.
	if _titles_list == null or _preview_label == null:
		return

	# Load unlocked titles
	_unlocked_titles = _titleservice().get_unlocked_titles(_player_id)

	# Update UI
	_update_equipped_display()
	_update_titles_list()
	_update_preview()

func _update_equipped_display() -> void:
	# Labels are built lazily; this can run before they exist.
	if _equipped_prefix_label == null or _equipped_suffix_label == null:
		return
	var prefix: TitleData = _titleservice().get_equipped_prefix(_player_id)
	var suffix: TitleData = _titleservice().get_equipped_suffix(_player_id)

	if prefix != null:
		_equipped_prefix_label.text = "[%s]" % prefix.prefix_form
		_equipped_prefix_label.add_theme_color_override("font_color", _ink())
	else:
		_equipped_prefix_label.text = UIStyles.EMPTY_TEXT
		_equipped_prefix_label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)

	if suffix != null:
		_equipped_suffix_label.text = suffix.suffix_form
		_equipped_suffix_label.add_theme_color_override("font_color", _ink())
	else:
		_equipped_suffix_label.text = UIStyles.EMPTY_TEXT
		_equipped_suffix_label.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)

	if _prefix_unequip_btn != null and is_instance_valid(_prefix_unequip_btn):
		_prefix_unequip_btn.disabled = prefix == null
	if _suffix_unequip_btn != null and is_instance_valid(_suffix_unequip_btn):
		_suffix_unequip_btn.disabled = suffix == null

func _update_titles_list() -> void:
	_titles_list.clear()

	for title: TitleData in _unlocked_titles:
		var display := title.display_name
		if title.has_prefix():
			display += " (Prefix)"
		if title.has_suffix():
			display += " (Suffix)"
		_titles_list.add_item(display)

	var has_titles: bool = not _unlocked_titles.is_empty()
	if _titles_empty != null and is_instance_valid(_titles_empty):
		_titles_empty.visible = not has_titles
	if _titles_scroll != null and is_instance_valid(_titles_scroll):
		_titles_scroll.visible = has_titles

func _update_preview() -> void:
	var base_name := UIStyles.PREVIEW_BASE_NAME
	var prefix: TitleData = _titleservice().get_equipped_prefix(_player_id)
	var suffix: TitleData = _titleservice().get_equipped_suffix(_player_id)

	var full_name := base_name
	if prefix != null:
		full_name = "[%s] %s" % [prefix.prefix_form, full_name]
	if suffix != null:
		full_name = "%s, %s" % [full_name, suffix.suffix_form]

	_preview_label.text = full_name
	_preview_label.add_theme_color_override("font_color", _ink())

## ============================================================================
## EVENT HANDLERS
## ============================================================================

func _on_title_selected(index: int) -> void:
	if index < 0 or index >= _unlocked_titles.size():
		return

	var title: TitleData = _unlocked_titles[index]
	_show_equip_dialog(title)

func _show_equip_dialog(title: TitleData) -> void:
	InteractionModal.show_content(self, title.display_name, title.description,
		func(content: VBoxContainer, modal: Control) -> void:
			var equip_hbox := HBoxContainer.new()
			content.add_child(equip_hbox)
			if title.has_prefix():
				var prefix_btn := Button.new()
				prefix_btn.text = "Equip as Prefix"
				prefix_btn.custom_minimum_size = Vector2(0, 44)
				prefix_btn.pressed.connect(func() -> void:
					modal.close_modal()
					_equip_title(title.id, "prefix")
				)
				equip_hbox.add_child(prefix_btn)
			if title.has_suffix():
				var suffix_btn := Button.new()
				suffix_btn.text = "Equip as Suffix"
				suffix_btn.custom_minimum_size = Vector2(0, 44)
				suffix_btn.pressed.connect(func() -> void:
					modal.close_modal()
					_equip_title(title.id, "suffix")
				)
				equip_hbox.add_child(suffix_btn),
		"", false)

func _equip_title(title_id: String, slot: String) -> void:
	if _titleservice().equip(_player_id, title_id, slot):
		show_notification("Title equipped!")
		_refresh()
	else:
		show_notification("Failed to equip title", false)

func _on_unequip_prefix() -> void:
	# Only a slot that wears a title can clear it; the button is disabled while
	# empty and this guard covers a stale press too.
	if _titleservice().get_equipped_prefix(_player_id) == null:
		return
	_titleservice().unequip(_player_id, "prefix")
	show_notification("Prefix title unequipped")
	_refresh()

func _on_unequip_suffix() -> void:
	if _titleservice().get_equipped_suffix(_player_id) == null:
		return
	_titleservice().unequip(_player_id, "suffix")
	show_notification("Suffix title unequipped")
	_refresh()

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
		return
	if not bool(svc.call("set_title_color_key", _player_id, key)):
		show_notification("Could not save the title colour", false)
		return
	show_notification("Title colour saved")
	_refresh()
