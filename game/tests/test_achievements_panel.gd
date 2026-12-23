## test_achievements_panel - the Achievements pane tells the truth in words.
##
## Pass 8's AAA sweep of the Achievements pane found:
##   * a row's state was colour and a fill only: the plain-text icon and the
##     name's ink, and the progress bar carried no number. A countable row read
##     the same at 4 / 10 as at 0 / 10, a one-time achievement said nothing at
##     all, and the focusable row had no accessible name;
##   * the rewards column mixed the body and caption rungs, and a clipped title
##     reward had no tooltip for its full name;
##   * an empty category -- or no loaded definitions -- drew a blank scroll
##     under the filter bar instead of an empty card;
##   * two refreshes in one frame (an unlock and a progress event) left the
##     first pass's rows in the tree for a frame;
##   * the standing line was a plain label (not the caption rung, not a live
##     region), the icon / rewards / tab-floor widths were raw pixel literals,
##     and the list had no separation of its own.
##
## The gate builds the REAL pane over the REAL AchievementService.
## Run: bash scripts/godot_test_runner.sh test_achievements_panel
extends SceneTree

const ACH_UI := "res://ui/social/achievement_ui.gd"
## The service script, not the bare autoload name: a `--script` test compiles
## before autoloads are registered, so the identifier would not resolve.
const AchService = preload("res://core/services/achievement_service.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _svc: Node = null
var _player: String = "achpanel_probe"


func _initialize() -> void:
	await process_frame
	await _run()
	print("ACHIEVEMENTS_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _pick(defs: Array, predicate: Callable) -> Resource:
	for d in defs:
		if predicate.call(d):
			return d
	return null


func _row_count(list: Node) -> int:
	var count := 0
	for child in list.get_children():
		if String(child.name) != "ScrollTail":
			count += 1
	return count


func _empty_title(center: Node) -> String:
	var l := center.find_child("EmptyTitle", true, false) as Label
	return l.text if l != null else ""


func _empty_hint(center: Node) -> String:
	var l := center.find_child("EmptyHint", true, false) as Label
	return l.text if l != null else ""


func _run() -> void:
	# A fresh player id per run: a previous killed run's progress cannot leak in.
	_player = "achpanel_probe_%d" % Time.get_ticks_msec()
	_svc = root.get_node_or_null("AchievementService")
	_check("the AchievementService autoload is up", _svc != null)
	if _svc == null:
		return
	var script: Script = load(ACH_UI)
	_check("the Achievements pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await process_frame
	_ui.open(_player)
	await _frames(3)

	var defs: Array = _svc.get_all_achievements()
	_check("the service ships achievement definitions", defs.size() > 0, "count=%d" % defs.size())
	if defs.is_empty():
		_ui.queue_free()
		return
	await _leg_stats(defs)
	_leg_rows(defs)
	await _leg_state_words(defs)
	_leg_labels_and_rewards(defs)
	await _leg_empty_state(defs)
	await _leg_same_frame_refresh(defs)
	await _leg_live_unlock(defs)

	_ui.queue_free()
	await process_frame


## --- the standing line, the filter bar and the list's own rhythm -----------

func _leg_stats(defs: Array) -> void:
	var stats := _ui.get_node_or_null("Panel/Main/Stats") as Label
	_check("the standing line exists", stats != null)
	if stats == null:
		return
	_check("Stats wears the CaptionLabel variation", String(stats.theme_type_variation) == "CaptionLabel",
		String(stats.theme_type_variation))
	_check("Stats is a polite live region",
		"accessibility_live" in stats and int(stats.get("accessibility_live")) == UIStyles.LIVE_POLITE)
	_check("the standing line opens at Unlocked: 0 / %d" % defs.size(),
		stats.text.begins_with("Unlocked: 0 / %d" % defs.size()), stats.text)
	var bar: Node = _ui.get_node_or_null("Panel/Main/FilterBar/TabBar")
	_check("the filter bar is the shared tab row", bar != null)
	if bar != null:
		var stop_w := float(UIStyles.space("xl") * 2 + UIStyles.space("md"))
		var first := bar.get_child(0) as Button
		_check("a category stop's floor width comes from the spacing rungs",
			first != null and first.custom_minimum_size.x == stop_w,
			"%s vs %s" % [str(first.custom_minimum_size.x) if first else "none", str(stop_w)])
		_check("the tab stops keep the tap-floor height",
			(bar as Control).custom_minimum_size.y >= 44.0,
			str((bar as Control).custom_minimum_size.y))
	var list := _ui.get_node_or_null("Panel/Main/AchievementScroll/AchievementList") as VBoxContainer
	_check("the row list carries its own separation from the sm rung",
		list != null and list.get_theme_constant("separation") == UIStyles.space("sm"),
		str(list.get_theme_constant("separation")) if list != null else "")


func _leg_rows(defs: Array) -> void:
	var list := _ui.get_node_or_null("Panel/Main/AchievementScroll/AchievementList") as VBoxContainer
	_check("the list holds one row per definition",
		list != null and _row_count(list) == defs.size(),
		"%d vs %d" % [_row_count(list) if list != null else -1, defs.size()])
	var tail := list.get_node_or_null("ScrollTail") as Control if list != null else null
	_check("the list ends with a scroll tail so the last row clears the edge",
		tail != null and tail.custom_minimum_size.y >= float(UIStyles.space("sm")),
		str(tail.custom_minimum_size.y) if tail != null else "<none>")
	if list == null or list.get_child_count() == 0:
		return
	var row := list.get_child(0) as Control
	_check("each row is a focusable card with a focus ring",
		row != null and row.focus_mode == Control.FOCUS_ALL and row.has_theme_stylebox_override("focus"))
	_check("each row carries an accessible name",
		row != null and str(row.get("accessibility_name")) != "",
		str(row.get("accessibility_name")) if row != null else "")


## --- the state of a row, in words ------------------------------------------

func _leg_state_words(defs: Array) -> void:
	var progress_def: Resource = _pick(defs, func(d): return d.achievement_type != AchievementData.AchievementType.GLOBAL and int(d.target) > 1)
	var global_def: Resource = _pick(defs, func(d): return d.achievement_type == AchievementData.AchievementType.GLOBAL)
	_check("the corpus carries a countable achievement and a one-time one",
		progress_def != null and global_def != null)
	if progress_def == null or global_def == null:
		return

	# --- a countable row in flight -------------------------------------------
	var want_state := "Progress: 4 / %d" % int(progress_def.target)
	var row: Control = _ui._create_achievement_row(progress_def, {"progress": 4.0, "unlocked": false})
	var state := row.find_child("StateLabel", true, false) as Label
	_check("a countable row says how far along it is in words",
		state != null and state.text == want_state, state.text if state != null else "<no StateLabel>")
	_check("the in-flight state line paints the info ink",
		state != null and state.has_theme_color_override("font_color")
			and state.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.info),
		str(state.get_theme_color("font_color")) if state != null else "")
	_check("the state line wears the CaptionLabel variation",
		state != null and String(state.theme_type_variation) == "CaptionLabel",
		String(state.theme_type_variation) if state != null else "")
	var bar := row.find_child("ProgressBar", true, false) as ProgressBar
	_check("a countable achievement still draws its bar", bar != null)
	if bar != null:
		_check("the bar's height comes from the sm rung",
			bar.custom_minimum_size.y == float(UIStyles.space("sm")), str(bar.custom_minimum_size.y))
		_check("the bar carries the state sentence for a screen reader",
			str(bar.get("accessibility_description")) == want_state, str(bar.get("accessibility_description")))
	_check("the row's accessible name carries the name and the state",
		str(row.get("accessibility_name")) == "%s - %s" % [progress_def.display_name, want_state],
		str(row.get("accessibility_name")))
	var icon := row.find_child("Icon", true, false) as Label
	_check("a locked row's icon is the plain-text lock glyph", icon != null and icon.text == "--")
	_check("the icon column width comes from the spacing rungs",
		icon != null and icon.custom_minimum_size.x == float(UIStyles.space("xl") + UIStyles.space("xs")),
		str(icon.custom_minimum_size.x) if icon != null else "")

	# --- the same row at zero -------------------------------------------------
	var zero_row: Control = _ui._create_achievement_row(progress_def, {"progress": 0.0, "unlocked": false})
	var zero_state := zero_row.find_child("StateLabel", true, false) as Label
	_check("a row at 0 reads differently from one at 4",
		zero_state != null and zero_state.text == "Progress: 0 / %d" % int(progress_def.target)
			and zero_state.text != want_state,
		zero_state.text if zero_state != null else "")
	_check("a row at 0 leaves its state line in the muted caption ink",
		zero_state != null and not zero_state.has_theme_color_override("font_color"))

	# --- a one-time achievement, locked ---------------------------------------
	var locked_row: Control = _ui._create_achievement_row(global_def, {"progress": 0.0, "unlocked": false})
	var locked_state := locked_row.find_child("StateLabel", true, false) as Label
	_check("a one-time achievement that is not earned reads Locked",
		locked_state != null and locked_state.text == "Locked",
		locked_state.text if locked_state != null else "")
	_check("a one-time achievement draws no progress bar",
		locked_row.find_child("ProgressBar", true, false) == null)
	var locked_name := locked_row.find_child("NameLabel", true, false) as Label
	_check("a locked row's name dims to the secondary ink",
		locked_name != null and locked_name.has_theme_color_override("font_color")
			and locked_name.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.text_secondary))

	# --- an earned row --------------------------------------------------------
	var done_row: Control = _ui._create_achievement_row(progress_def, {"progress": float(progress_def.target), "unlocked": true})
	var done_state := done_row.find_child("StateLabel", true, false) as Label
	_check("an earned achievement reads Unlocked",
		done_state != null and done_state.text == "Unlocked", done_state.text if done_state != null else "")
	_check("the Unlocked line paints the success ink",
		done_state != null and done_state.has_theme_color_override("font_color")
			and done_state.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.success),
		str(done_state.get_theme_color("font_color")) if done_state != null else "")
	var done_icon := done_row.find_child("Icon", true, false) as Label
	_check("an earned row's icon is the plain-text done glyph, painted gold",
		done_icon != null and done_icon.text == "OK"
			and done_icon.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold))
	var done_name := done_row.find_child("NameLabel", true, false) as Label
	_check("an earned row's name takes the theme's primary ink (no override)",
		done_name != null and not done_name.has_theme_color_override("font_color"))
	await process_frame


## --- labels and rewards ------------------------------------------------------

func _leg_labels_and_rewards(defs: Array) -> void:
	var titled: Resource = _pick(defs, func(d): return str(d.title_reward) != "")
	_check("the corpus carries an achievement that pays a title", titled != null)
	if titled == null:
		return
	var row: Control = _ui._create_achievement_row(titled, {"progress": 0.0, "unlocked": false})
	var desc_lbl := row.find_child("DescLabel", true, false) as Label
	_check("the description wears the CaptionLabel variation, not private overrides",
		desc_lbl != null and String(desc_lbl.theme_type_variation) == "CaptionLabel"
			and not desc_lbl.has_theme_font_size_override("font_size")
			and not desc_lbl.has_theme_color_override("font_color"),
		String(desc_lbl.theme_type_variation) if desc_lbl != null else "")
	var rewards := row.find_child("Rewards", true, false) as VBoxContainer
	_check("a paid achievement draws its rewards column", rewards != null)
	if rewards != null:
		var title_lbl: Label = null
		var xp_lbl: Label = null
		for child in rewards.get_children():
			var l := child as Label
			if l == null:
				continue
			if l.text.begins_with("Title: "):
				title_lbl = l
			elif l.text.ends_with(" XP"):
				xp_lbl = l
		# The reward names the title as the Titles pane does, not its raw id
		# ("Bloodletter", not "first_blood"); a title this host cannot resolve
		# falls back to the id with underscores turned into spaces.
		var expected_title: String = str(titled.title_reward).replace("_", " ")
		var ts_root: Node = root.get_node_or_null("TitleService")
		if ts_root != null and ts_root.has_method("get_title"):
			var titledef = ts_root.get_title(str(titled.title_reward))
			if titledef != null and str(titledef.get("display_name")) != "":
				expected_title = str(titledef.get("display_name"))
		_check("the title reward names the title, not its raw id",
			title_lbl != null and title_lbl.text == "Title: %s" % expected_title
				and not title_lbl.text.contains("_"),
			title_lbl.text if title_lbl != null else "<none>")
		_check("the title reward carries its full name in a tooltip",
			title_lbl != null and title_lbl.tooltip_text == "Title: %s" % expected_title,
			title_lbl.tooltip_text if title_lbl != null else "<none>")
		_check("a long title reward clips with an ellipsis",
			title_lbl != null and title_lbl.clip_text
				and title_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)
		_check("the title reward wears the warning ink on the caption variation",
			title_lbl != null and String(title_lbl.theme_type_variation) == "CaptionLabel"
				and title_lbl.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.warning),
			String(title_lbl.theme_type_variation) if title_lbl != null else "")
		if int(titled.xp_reward) > 0:
			_check("the XP reward wears the caption variation like its neighbours",
				xp_lbl != null and String(xp_lbl.theme_type_variation) == "CaptionLabel",
				String(xp_lbl.theme_type_variation) if xp_lbl != null else "<none>")

	# --- an achievement that pays nothing --------------------------------------
	var bare: Resource = _pick(defs, func(d): return int(d.gold_reward) <= 0 and int(d.xp_reward) <= 0 and str(d.title_reward) == "")
	_check("the corpus carries an achievement with no reward", bare != null)
	if bare != null:
		var bare_row: Control = _ui._create_achievement_row(bare, {"progress": 0.0, "unlocked": false})
		_check("an achievement with no reward leaves no empty rewards column",
			bare_row.find_child("Rewards", true, false) == null)


## --- the empty card -----------------------------------------------------------

func _leg_empty_state(defs: Array) -> void:
	var empty := _ui.get_node_or_null("Panel/Main/AchievementEmpty") as CenterContainer
	var scroll := _ui.get_node_or_null("Panel/Main/AchievementScroll") as Control
	_check("the empty card exists under the scroll", empty != null and scroll != null)
	if empty == null or scroll == null:
		return
	_check("with rows loaded the empty card stays hidden", not empty.visible and scroll.visible)

	# --- no definitions loaded -------------------------------------------------
	var saved = _ui._achievement_defs
	_ui._current_category = -1
	_ui._achievement_defs = []
	_ui._refresh_achievements()
	await _frames(2)
	_check("no definitions: the empty card stands in for the scroll", empty.visible and not scroll.visible)
	_check("no definitions: the card says there is nothing to show yet",
		_empty_title(empty) == "No achievements yet", _empty_title(empty))
	_check("no definitions: the hint names the next step",
		_empty_hint(empty).contains("as you play"), _empty_hint(empty))

	# --- one definition in another category ------------------------------------
	_ui._achievement_defs = [defs[0]]
	_ui._current_category = (int(defs[0].category) + 1) % AchievementData.Category.size()
	_ui._refresh_achievements()
	await _frames(2)
	_check("an empty category: the card says so",
		empty.visible and not scroll.visible and _empty_title(empty) == "Nothing in this category",
		_empty_title(empty))
	_check("an empty category: the hint says how to get back",
		_empty_hint(empty) == "Pick All to see every achievement.", _empty_hint(empty))

	# --- restore -----------------------------------------------------------------
	_ui._achievement_defs = saved
	_ui._current_category = -1
	_ui._refresh_achievements()
	await _frames(2)
	_check("with rows back the scroll returns and the card hides", not empty.visible and scroll.visible)


## --- two refreshes in one frame ------------------------------------------------

func _leg_same_frame_refresh(defs: Array) -> void:
	var list := _ui.get_node_or_null("Panel/Main/AchievementScroll/AchievementList") as VBoxContainer
	if list == null:
		return
	# An unlock and a progress event can land in the same frame. The first
	# pass's rows must leave the tree at once, not linger until queue_free.
	_ui._refresh_achievements()
	_ui._refresh_achievements()
	_check("two refreshes in one frame leave one set of rows",
		_row_count(list) == defs.size(), "%d vs %d" % [_row_count(list), defs.size()])
	await _frames(2)


## --- a live unlock refreshes the pane through the service signal ---------------

func _leg_live_unlock(defs: Array) -> void:
	var global_def: Resource = _pick(defs, func(d): return d.achievement_type == AchievementData.AchievementType.GLOBAL)
	if global_def == null:
		return
	var stats := _ui.get_node_or_null("Panel/Main/Stats") as Label
	var before: String = stats.text if stats != null else ""
	AchService.unlock(_player, str(global_def.id))
	await _frames(3)
	if stats != null:
		_check("a live unlock refreshes the standing line",
			stats.text.begins_with("Unlocked: 1 / %d" % defs.size()) and stats.text != before,
			"%s -> %s" % [before, stats.text])
	var list := _ui.get_node_or_null("Panel/Main/AchievementScroll/AchievementList") as VBoxContainer
	_check("the unlocked achievement shows on the list",
		list != null and _row_count(list) == defs.size())
