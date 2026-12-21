## AchievementUI - Achievement display and progress tracking
extends "res://ui/components/ui_panel.gd"
class_name AchievementUI

const AchievementData = preload("res://core/schemas/achievement_data.gd")

## The category stops are tap targets: the authored floor or the live tap
## floor, whichever is taller (the bank/guild tab law).
const TAB_MIN: float = 44.0

var _achievement_defs = {}  # Array of AchievementData (untyped: service may return Array)
var _current_category: int = -1  # -1 = all categories
var _tab_row: HBoxContainer
var _scroll: ScrollContainer
var _empty: CenterContainer

func _ready() -> void:
	super._ready()
	set_title("Achievements")
	set_panel_size(Vector2(500, 450))
	_seat_in_canvas()
	# Build FIRST, then name. The hook used to run before the build, so it had
	# no controls to name and its `pass` body never showed: the panel and its
	# whole filter row reached a screen reader with no name at all.
	_setup_accessibility()
	_bind_signals()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)

## The panel's own accessibility pass, run after its controls exist. A hook
## that returns `pass` is a claim the surface has been handled; this one names
## the two things a keyboard/screen-reader player meets here -- the category
## filters and the list they filter.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	var filter_bar := get_node_or_null("Panel/Main/FilterBar") as Control
	if filter_bar != null:
		UIStyles.apply_accessibility(filter_bar, "%s filters" % _display_title(),
			"Category filters. Tab reaches each one; Enter selects it.", filter_bar.focus_mode)
		for child in filter_bar.get_children():
			var row := child as Control
			if row == null:
				continue
			for stop in row.get_children():
				var btn := stop as Button
				if btn != null:
					UIStyles.apply_accessibility(btn, "Show %s achievements" % btn.text,
						"Filters the achievement list by category.", btn.focus_mode)
	var list := get_node_or_null("Panel/Main/AchievementScroll/AchievementList") as Control
	if list != null:
		UIStyles.apply_accessibility(list, "Achievement list",
			"Each achievement is one entry; its progress is read with it.", list.focus_mode)

func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return

	# The base _ensure_panel() only creates "Panel"; every social panel
	# builds its own "Main" body container (see party_ui/guild_ui). Create
	# it here or the panel renders as an empty frame.
	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		main = VBoxContainer.new()
		main.name = "Main"
		main.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_child(main)
	main.add_theme_constant_override("separation", UIStyles.space("sm"))

	# Stats: the player's standing, in the caption ink the other panels use for
	# a summary line, and a polite live region so a filter change is spoken.
	var stats := Label.new()
	stats.name = "Stats"
	stats.text = "Unlocked: 0 / 0"
	stats.theme_type_variation = "CaptionLabel"
	UIStyles.set_live_region(stats)
	main.add_child(stats)

	# Category filter buttons
	var filter_hbox := HBoxContainer.new()
	filter_hbox.name = "FilterBar"
	filter_hbox.focus_mode = Control.FOCUS_ALL
	filter_hbox.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	main.add_child(filter_hbox)

	# "All" is the panel's own pseudo-category; every real one is the schema's,
	# with the schema's display name (the list here used to re-spell them).
	var categories := [{"id": -1, "name": "All"}]
	for category in AchievementData.categories():
		categories.append({"id": category, "name": AchievementData.category_label(category)})

	# One tab row. This bar used to leave every pressed tab lit: the handler
	# only refreshed the list and nothing un-pressed the previous category.
	_tab_row = UIStyles.create_tab_row(categories, _on_category_selected)
	# A stop's floor width comes from the spacing rungs (24 + 24 + 12 = 60),
	# so a short category name never draws a narrower tab than its neighbour.
	var stop_w := float(UIStyles.space("xl") * 2 + UIStyles.space("md"))
	for child in _tab_row.get_children():
		if child is Button:
			child.custom_minimum_size.x = stop_w
	filter_hbox.add_child(_tab_row)
	_refresh_floor_sizes()

	# Scroll area
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "AchievementScroll"
	scroll.custom_minimum_size.y = 350
	scroll.focus_mode = Control.FOCUS_ALL
	scroll.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	main.add_child(scroll)
	_scroll = scroll

	var list := VBoxContainer.new()
	list.name = "AchievementList"
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(list)

	# Empty state: a blank scroll under the filter bar read as a broken board.
	# One card under the scroll speaks for both cases -- no definitions loaded,
	# or a category with nothing in it.
	_empty = _make_empty_state("No achievements yet",
		"Achievements appear here as you play the world.")
	_empty.name = "AchievementEmpty"
	_empty.visible = false
	main.add_child(_empty)

## A centered empty card, the same shape the Guild and Friends panes use: the
## gold TitleLabel over a muted CaptionLabel hint inside a CardPanel.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = float(UIStyles.space("xl") * 11 + UIStyles.space("lg"))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A width of its own, so the wrap is measured against the card and not
	# against a zero-width first layout pass.
	hint.custom_minimum_size.x = float(UIStyles.space("xl") * 10)
	box.add_child(hint)
	return center

## One empty card, two states: rewrite its title and hint in place.
func _set_empty_copy(center: CenterContainer, title_text: String, hint_text: String) -> void:
	if center == null:
		return
	var title := center.find_child("EmptyTitle", true, false) as Label
	var hint := center.find_child("EmptyHint", true, false) as Label
	if title != null:
		title.text = title_text
	if hint != null:
		hint.text = hint_text

func _on_category_selected(category: int) -> void:
	_current_category = category
	_refresh_achievements()

func _bind_signals() -> void:
	var root := get_tree().root if get_tree() else null
	if root:
		var ach_inst: Node = root.get_node_or_null("AchievementService")
		if ach_inst:
			if ach_inst.has_signal("achievement_unlocked"):
				ach_inst.achievement_unlocked.connect(_on_achievement_unlocked)
			if ach_inst.has_signal("achievement_progressed"):
				ach_inst.achievement_progressed.connect(_on_achievement_progressed)

func _on_achievement_unlocked(player_id: String, achievement_id: String) -> void:
	if player_id != _player_id:
		return
	_refresh_achievements()

func _on_achievement_progressed(player_id: String, achievement_id: String, progress: float) -> void:
	if player_id != _player_id:
		return
	_refresh_achievements()

## Centre the board in the canvas through the base's one seat. Without this
## the pane sat flush in the top-left corner over the HUD.
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(500, 450))

func _on_open() -> void:
	_seat_in_canvas()
	_refresh_floor_sizes()
	_load_achievement_definitions()
	_refresh_achievements()

## Re-read the live tap floor: a pane built while the window was phone-sized
## keeps an oversized tab row after the window grows back to 1280x720.
func _refresh_floor_sizes() -> void:
	if _tab_row == null or not is_instance_valid(_tab_row):
		return
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

func _load_achievement_definitions() -> void:
	var root := get_tree().root if get_tree() else null
	if root:
		var ach_inst: Node = root.get_node_or_null("AchievementService")
		if ach_inst and ach_inst.has_method("get_all_achievements"):
			# The service returns an Array of AchievementData; re-fetch each
			# open so late-loaded defs (or reload_all) are picked up.
			var defs = ach_inst.get_all_achievements()
			_achievement_defs = defs if defs is Array else []

func _get_achievement_list() -> Array:
	var list: Array = []
	if _achievement_defs is Array:
		list = _achievement_defs.duplicate()
	elif _achievement_defs is Dictionary:
		for ach_id in _achievement_defs:
			list.append(_achievement_defs[ach_id])
	list.sort_custom(func(a, b): return a.sort_order < b.sort_order)
	return list

func _get_player_progress(achievement_id: String) -> Dictionary:
	var root := get_tree().root if get_tree() else null
	if root:
		var ach_inst: Node = root.get_node_or_null("AchievementService")
		if ach_inst and ach_inst.has_method("get_achievement_progress"):
			return ach_inst.get_achievement_progress(_player_id, achievement_id)
	return {"progress": 0.0, "unlocked": false}

func _refresh_achievements() -> void:
	var list: VBoxContainer = get_node_or_null("Panel/Main/AchievementScroll/AchievementList")
	if not list:
		return

	# Leave the tree before queueing the free: two refreshes in one frame (an
	# unlock and a progress event) used to leave the old rows as children for
	# the rest of the frame, so the list drew both sets.
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()

	var all_achievements: Array = _get_achievement_list()
	var unlocked_count := 0
	var visible: Array = []

	# The filter narrows the LIST, not the score: "Unlocked: 3 / 40" is the
	# player's standing, so a category tab must not silently turn it into
	# "3 / 5" (which is what counting only the visible rows did).
	for ach in all_achievements:
		var progress: Dictionary = _get_player_progress(ach.id)
		if bool(progress.get("unlocked", false)):
			unlocked_count += 1
		if _current_category >= 0 and ach.category != _current_category:
			continue
		visible.append([ach, progress])

	for pair in visible:
		list.add_child(_create_achievement_row(pair[0], pair[1]))
	# A small tail keeps the last row clear of the scroll edge when the list is
	# scrolled to the end instead of cutting the card at the plate edge.
	if not visible.is_empty():
		var tail := Control.new()
		tail.name = "ScrollTail"
		tail.custom_minimum_size.y = float(UIStyles.space("sm"))
		tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		list.add_child(tail)

	# The empty card stands in for the scroll: no rows, no blank frame.
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.visible = not visible.is_empty()
	if _empty != null and is_instance_valid(_empty):
		_empty.visible = visible.is_empty()
		if visible.is_empty():
			if all_achievements.is_empty():
				_set_empty_copy(_empty, "No achievements yet",
					"Achievements appear here as you play the world.")
			else:
				_set_empty_copy(_empty, "Nothing in this category",
					"Pick All to see every achievement.")

	_update_stats(unlocked_count, all_achievements.size(), visible.size())

## What the row says under the name. A hidden, locked achievement shows the
## author's hint (`secret_description`) instead of a bare "???": the schema
## has carried that field since the mystery law was written and nothing read
## it, so an authored hint never reached a player. "???" stays the honest
## default for a secret nobody wrote a hint for.
func _describe(ach: AchievementData, is_unlocked: bool) -> String:
	if is_unlocked or not ach.hidden:
		return ach.description
	var hint := ach.secret_description.strip_edges()
	return hint if hint != "" else "???"


## The state a player reads for a row, in WORDS: unlocked, locked, or how far
## along a countable achievement is. The bar alone was colour and a fill; the
## row carried no number, so a progress achievement read the same at 1 / 10 as
## at 0 / 10, and a screen reader got no sentence at all.
func _state_text(ach: AchievementData, progress: Dictionary, is_unlocked: bool) -> String:
	if is_unlocked:
		return "Unlocked"
	if ach.achievement_type == AchievementData.AchievementType.GLOBAL:
		return "Locked"
	var current: int = int(progress.get("progress", 0))
	if ach.target > 0:
		return "Progress: %d / %d" % [mini(current, ach.target), ach.target]
	return "Progress: %d%%" % int(round(ach.get_progress_percentage(current) * 100.0))


func _create_achievement_row(ach: AchievementData, progress: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.name = "Row_%s" % ach.id
	panel.custom_minimum_size.y = 80
	panel.focus_mode = Control.FOCUS_ALL
	panel.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(hbox)

	var is_unlocked: bool = progress.get("unlocked", false)
	var desc_text: String = _describe(ach, is_unlocked)
	var state_text: String = _state_text(ach, progress, is_unlocked)
	# The row speaks for itself: the name and the state are its accessible
	# name, the description its detail.
	UIStyles.apply_accessibility(panel, "%s - %s" % [ach.display_name, state_text], desc_text)

	# Icon: plain-text glyph (no UTF-8 per code standards), caption rung, gold
	# when unlocked and the disabled ink while locked.
	var icon := Label.new()
	icon.name = "Icon"
	icon.text = "OK" if is_unlocked else "--"
	icon.theme_type_variation = "CaptionLabel"
	icon.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold if is_unlocked else UIStyles.COLORS.text_disabled)
	icon.custom_minimum_size.x = float(UIStyles.space("xl") + UIStyles.space("xs"))
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(icon)

	# Info section
	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	hbox.add_child(info_vbox)

	# Name: the primary ink is the theme's Label default; a locked row dims to
	# the secondary ink beside its "--" icon and "Locked" state line.
	var name_lbl := Label.new()
	name_lbl.name = "NameLabel"
	name_lbl.text = ach.display_name
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not is_unlocked:
		name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info_vbox.add_child(name_lbl)

	# Description: wrap inside the info column so a long line never runs
	# under the rewards column or past the panel border. The caption variation
	# carries the rung and the muted ink (the two overrides this label used to
	# carry by hand).
	var desc_lbl := Label.new()
	desc_lbl.name = "DescLabel"
	desc_lbl.text = desc_text
	desc_lbl.theme_type_variation = "CaptionLabel"
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_child(desc_lbl)

	# Progress bar (for non-GLOBAL achievements)
	if ach.achievement_type != AchievementData.AchievementType.GLOBAL:
		var progress_bar := ProgressBar.new()
		progress_bar.name = "ProgressBar"
		progress_bar.min_value = 0
		progress_bar.max_value = 100
		progress_bar.step = 1
		progress_bar.show_percentage = false
		# The bar's fill is a STYLEBOX, not a colour: the old "fill" colour
		# override was a dead write and every bar stayed gold. Give the one
		# factory the completion colour instead.
		UIStyles.apply_bar_styles(progress_bar,
			UIStyles.COLORS.success if is_unlocked else UIStyles.COLORS.info)

		var progress_val: float = progress.get("progress", 0.0)
		var percentage: float = ach.get_progress_percentage(int(progress_val))
		progress_bar.value = percentage * 100

		progress_bar.custom_minimum_size.y = float(UIStyles.space("sm"))
		progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UIStyles.apply_accessibility(progress_bar, "Progress", state_text, Control.FOCUS_NONE)
		info_vbox.add_child(progress_bar)

	# State in words under the bar: "Unlocked" / "Locked" / "Progress: 4 / 10".
	var state_lbl := Label.new()
	state_lbl.name = "StateLabel"
	state_lbl.text = state_text
	state_lbl.theme_type_variation = "CaptionLabel"
	if is_unlocked:
		state_lbl.add_theme_color_override("font_color", UIStyles.COLORS.success)
	elif ach.achievement_type != AchievementData.AchievementType.GLOBAL and int(progress.get("progress", 0)) > 0:
		state_lbl.add_theme_color_override("font_color", UIStyles.COLORS.info)
	info_vbox.add_child(state_lbl)

	# Rewards section (right side), only when the achievement pays something.
	# Wide enough for "Title: <name>" so the row never grows wider than the
	# scroll body and gets clipped by its right edge.
	var reward_w := float(UIStyles.space("xl") * 5 + UIStyles.space("sm"))
	if ach.gold_reward > 0 or ach.xp_reward > 0 or ach.title_reward != "":
		var rewards_vbox := VBoxContainer.new()
		rewards_vbox.name = "Rewards"
		rewards_vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
		rewards_vbox.custom_minimum_size.x = reward_w
		hbox.add_child(rewards_vbox)

		if ach.gold_reward > 0:
			var gold_lbl := Label.new()
			gold_lbl.text = "Gold: %d" % ach.gold_reward
			gold_lbl.theme_type_variation = "CaptionLabel"
			gold_lbl.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
			rewards_vbox.add_child(gold_lbl)

		if ach.xp_reward > 0:
			var xp_lbl := Label.new()
			xp_lbl.text = "%d XP" % ach.xp_reward
			xp_lbl.theme_type_variation = "CaptionLabel"
			rewards_vbox.add_child(xp_lbl)

		if ach.title_reward != "":
			var title_text := _title_reward_name(ach.title_reward)
			var title_lbl := Label.new()
			title_lbl.text = "Title: %s" % title_text
			title_lbl.tooltip_text = "Title: %s" % title_text
			title_lbl.custom_minimum_size.x = reward_w
			title_lbl.clip_text = true
			title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			title_lbl.theme_type_variation = "CaptionLabel"
			title_lbl.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			rewards_vbox.add_child(title_lbl)

	return panel

## A title reward is shown by the name the Titles pane uses ("Bloodletter"),
## not its raw id ("first_blood"). The saved id is the lookup key; a title this
## host cannot resolve falls back to the id with underscores turned into spaces
## so the row still reads as words.
func _title_reward_name(title_id: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var ts: Node = tree.root.get_node_or_null("TitleService")
		if ts != null and ts.has_method("get_title"):
			var data = ts.get_title(title_id)
			if data != null and str(data.get("display_name")) != "":
				return str(data.get("display_name"))
	return title_id.replace("_", " ")

func _update_stats(unlocked: int, total: int, shown: int = -1) -> void:
	var stats: Label = get_node_or_null("Panel/Main/Stats")
	if stats == null:
		return
	var text := "Unlocked: %d / %d" % [unlocked, total]
	if shown >= 0 and shown != total:
		text += "   (showing %d)" % shown
	stats.text = text
