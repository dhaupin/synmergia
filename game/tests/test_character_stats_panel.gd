## test_character_stats_panel - the Character Stats sheet's layout law.
##
## The pass-9 review of the character sheet found the board reading as a raw
## build placeholder:
##
##   * a body without a sheet opened to a whole grid of "--" dashes and no
##     explanation (no empty card);
##   * stat rows were loose labels with hand-picked widths, default-family
##     "-"/"+" buttons under the tap floor, no vertical centring and no
##     section headings (the "Derived Stats" line was a bare muted Label);
##   * a class with no focal stats printed "Focal Stats:  + ".
##
## This gate builds the REAL panel against a real EntityService body and
## reads the nodes, sizes, variations and names the player gets. It also
## proves the board's content fits the 800x450 92% clamp (414 px tall) because
## the list rides a scroll body.
## Run: godot --headless --path game --script res://tests/test_character_stats_panel.gd
extends SceneTree

const PANEL := "res://ui/menus/character_stats_ui.gd"
const CHARACTER_DATA := "res://core/schemas/character_data.gd"
const CHARACTER_CLASS := "res://core/schemas/character_class.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("character_stats_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the panel did not build)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)

	# --- source guards: one palette, one style-file law --------------------
	var src := FileAccess.get_file_as_string(PANEL)
	_check(not src.contains("StyleBoxFlat.new("), "the panel authors no raw StyleBoxFlat")
	_check(not src.contains("Color("), "the panel paints no raw colour literal")
	_check(not src.contains("Color.WHITE") and not src.contains("Color.BLACK"),
		"the panel uses no named colour literal")

	var es := root.get_node_or_null("EntityService")
	_check(es != null, "EntityService is live for the sheet")
	if es == null:
		return

	var cd = load(CHARACTER_DATA).new()
	var cls = load(CHARACTER_CLASS).new()
	cls.focal_stat_1 = "strength"
	cls.focal_stat_2 = "wisdom"
	cd.class_data = cls
	cd.level = 3
	cd.allocated_stats = {"strength": 1, "agility": 0, "intelligence": 0,
		"vitality": 0, "endurance": 0, "wisdom": 0}
	var body = load("res://core/entities/entity.gd").new()
	body.entity_id = "probe_stats_panel"
	body.character_data = cd
	root.add_child(body)
	await process_frame
	_check(str(es.register_entity(body, null, "probe_stats_panel")) == "probe_stats_panel",
		"the probe body registers under its entity_id")

	var script: Script = load(PANEL)
	_check(script != null, "the Character Stats panel script loads")
	if script == null:
		body.queue_free()
		return
	var ui: Control = script.new()
	root.add_child(ui)
	await _frames(2)

	# --- 1. the empty state is the first face ------------------------------
	var body_box := ui.find_child("Body", true, false) as Control
	var empty := ui.find_child("EmptyState", true, false) as Control
	_check(body_box != null and empty != null, "the board builds the sheet body and the empty card")
	if body_box == null or empty == null:
		ui.queue_free()
		body.queue_free()
		return
	_check(empty.visible and not body_box.visible,
		"an unopened board shows the empty card, not the '--' build placeholders")
	var empty_title := ui.find_child("EmptyTitle", true, false) as Label
	var empty_hint := ui.find_child("EmptyHint", true, false) as Label
	_check(empty_title != null and empty_title.text != ""
		and String(empty_title.theme_type_variation) == "TitleLabel",
		"the empty card has a gold TitleLabel heading", empty_title.text if empty_title else "<none>")
	_check(empty_hint != null and empty_hint.text != ""
		and String(empty_hint.theme_type_variation) == "CaptionLabel",
		"the empty card has a muted CaptionLabel hint", empty_hint.text if empty_hint else "<none>")

	# --- 2. opening a live sheet seats the board and swaps the face --------
	ui.call("open", "probe_stats_panel")
	await _frames(3)
	var panel := ui.get_node_or_null("Panel") as PanelContainer
	_check(panel != null, "the pane builds its standard Panel shell")
	if panel == null:
		ui.queue_free()
		body.queue_free()
		return
	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var rect: Rect2 = panel.get_global_rect()
	_check(canvas.encloses(rect), "the board sits inside the 1280x720 canvas", "rect=%s" % str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the board is centred in the canvas", "centre=%s" % str(rect.get_center()))
	_check(body_box.visible and not empty.visible, "a live sheet shows the body and hides the empty card")

	# --- 3. the content fits the 800x450 92% clamp (414 px tall) -----------
	var main := ui.get_node_or_null("Panel/Main") as Control
	var need := main.get_combined_minimum_size()
	_check(need.y <= 414.0, "the board's content fits the 800x450 92% clamp (<= 414 px)",
		"min_height=%.1f" % need.y)
	var scroll := ui.find_child("Scroll", true, false) as ScrollContainer
	_check(scroll != null, "the list rides a DragScroll body")
	_check(scroll != null and scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO
		and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED,
		"the scroll body shows the palette bar on overflow and never scrolls sideways")

	# --- 4. the summary card ----------------------------------------------
	var summary := ui.find_child("Summary", true, false) as PanelContainer
	_check(summary != null and String(summary.theme_type_variation) == "CardPanel",
		"the points + focal summary is a CardPanel")
	var points_label := ui.find_child("StatPointsLabel", true, false) as Label
	var available: int = cd.get_available_stat_points()
	_check(available > 0, "the probe sheet has points to spend", "available=%d" % available)
	_check(points_label != null and points_label.text == "Available Points: %d" % available,
		"the summary names the available points", points_label.text if points_label else "<none>")
	var focal_label := ui.find_child("FocalLabel", true, false) as Label
	_check(focal_label != null and focal_label.text == "Focal Stats: Strength + Wisdom",
		"the summary names the class's focal stats", focal_label.text if focal_label else "<none>")
	_check(focal_label != null and String(focal_label.theme_type_variation) == "CaptionLabel",
		"the focal line wears the CaptionLabel variation")

	# --- 5. section headings and the scrolled grid ------------------------
	var stats_head := ui.find_child("StatsHeader", true, false) as Label
	var derived_head := ui.find_child("DerivedHeader", true, false) as Label
	_check(stats_head != null and stats_head.text == "Primary Stats"
		and derived_head != null and derived_head.text == "Derived Stats",
		"both sections carry a heading")
	var head_size: int = UIStyles.font_rung("label")
	_check(stats_head != null and stats_head.get_theme_font_size("font_size") == head_size
		and stats_head.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
		and derived_head != null and derived_head.get_theme_font_size("font_size") == head_size
		and derived_head.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
		"section headings use the shared gold label rung")

	var rows: Dictionary = ui.get("_stat_rows")
	_check(rows.size() == 9, "the sheet holds six primary rows and three derived rows",
		"%d rows" % rows.size())
	var strength_row := rows["strength"]["row"] as Control
	_check(scroll != null and scroll.is_ancestor_of(stats_head)
		and scroll.is_ancestor_of(strength_row),
		"the section headings and rows live inside the scroll body")

	# --- 6. the primary grid: aligned cells, ghost steppers above the floor -
	var align_ok := true
	var align_detail := ""
	var ghost_ok := true
	var floor_ok := true
	var floor_detail := ""
	var a11y_ok := true
	var a11y_detail := ""
	var value_width: float = float(UIStyles.space("xl") * 2)
	for stat_name in ["strength", "agility", "intelligence", "vitality", "endurance", "wisdom"]:
		var rd: Dictionary = rows.get(stat_name, {})
		if rd.is_empty():
			align_ok = false
			align_detail = "%s: no row" % stat_name
			continue
		var value_lbl := rd["value_lbl"] as Label
		var minus_btn := rd["minus_btn"] as Button
		var plus_btn := rd["plus_btn"] as Button
		if (value_lbl.horizontal_alignment != HORIZONTAL_ALIGNMENT_RIGHT
				or value_lbl.custom_minimum_size.x != value_width
				or value_lbl.vertical_alignment != VERTICAL_ALIGNMENT_CENTER):
			align_ok = false
			align_detail = "%s: value %s" % [stat_name, str(value_lbl.custom_minimum_size)]
		if (String(minus_btn.theme_type_variation) != "GhostButton"
				or String(plus_btn.theme_type_variation) != "GhostButton"):
			ghost_ok = false
		if (minus_btn.custom_minimum_size.y < 36.0 or plus_btn.custom_minimum_size.y < 36.0
				or minus_btn.custom_minimum_size.x < 40.0 or plus_btn.custom_minimum_size.x < 40.0):
			floor_ok = false
			floor_detail = "%s: %s" % [stat_name, str(plus_btn.custom_minimum_size)]
		var minus_name := str(minus_btn.get("accessibility_name"))
		var plus_name := str(plus_btn.get("accessibility_name"))
		if minus_name == "" or minus_name == "-" or plus_name == "" or plus_name == "+":
			a11y_ok = false
			a11y_detail = "%s: minus='%s' plus='%s'" % [stat_name, minus_name, plus_name]
	_check(align_ok, "every value cell is right-aligned and centred on the same width", align_detail)
	_check(ghost_ok, "every +/- verb wears the GhostButton family")
	_check(floor_ok, "every +/- verb meets the row floor (>= 36 px tall, >= 40 px wide)", floor_detail)
	_check(a11y_ok, "every +/- verb speaks its stat name, not its glyph", a11y_detail)

	# --- 7. the values: totals, focal marks, tiers, derived pools ----------
	var totals: Dictionary = cd.get_all_stats_with_allocated()
	_check(str(rows["strength"]["value_lbl"].text) == str(totals.get("strength", -1)),
		"the strength row shows the sheet's total (%s vs %s)" % [str(rows["strength"]["value_lbl"].text), str(totals.get("strength", -1))])
	_check(str(rows["strength"]["focal_lbl"].text) == "*" and str(rows["wisdom"]["focal_lbl"].text) == "*"
		and str(rows["agility"]["focal_lbl"].text) == "",
		"the focal column marks the two focal stats only")
	_check(str(rows["strength"]["alloc_lbl"].text) == "+1", "the allocated column names the spent point",
		str(rows["strength"]["alloc_lbl"].text))
	_check(str(rows["strength"]["tier_lbl"].text) != "", "every primary row shows its tier mark",
		str(rows["strength"]["tier_lbl"].text))
	_check(str(rows["max_health"]["value_lbl"].text) == str(body.max_health),
		"the derived health row reads the live body (%s vs %d)" % [str(rows["max_health"]["value_lbl"].text), body.max_health])
	_check(rows["max_health"].has("row") and rows["max_health"]["row"] is HBoxContainer,
		"the derived line is a real row")

	# --- 8. the stepper drives a real allocation and a live repaint --------
	var plus_btn := rows["strength"]["plus_btn"] as Button
	var minus_btn := rows["strength"]["minus_btn"] as Button
	var before_alloc: int = cd.get_allocated_points("strength")
	_check(not plus_btn.disabled, "with points to spend, Strength's + is live")
	plus_btn.emit_signal("pressed")
	await process_frame
	_check(cd.get_allocated_points("strength") == before_alloc + 1,
		"pressing + spends a point on Strength",
		"%d -> %d" % [before_alloc, cd.get_allocated_points("strength")])
	_check(str(rows["strength"]["alloc_lbl"].text) == "+%d" % (before_alloc + 1),
		"the allocated column repaints after the spend", str(rows["strength"]["alloc_lbl"].text))
	_check(points_label.text == "Available Points: %d" % (available - 1),
		"the summary repaints the available points", points_label.text)
	_check(not minus_btn.disabled, "with a point spent, Strength's - is live")
	minus_btn.emit_signal("pressed")
	await process_frame
	_check(cd.get_allocated_points("strength") == before_alloc,
		"pressing - returns the point", "%d" % cd.get_allocated_points("strength"))
	_check(points_label.text == "Available Points: %d" % available,
		"the summary returns to the original count", points_label.text)

	# --- 9. a class with no focal stats names none, not " + " --------------
	cls.focal_stat_1 = ""
	cls.focal_stat_2 = ""
	ui.call("refresh")
	await process_frame
	_check(focal_label.text == "Focal Stats: none",
		"a class with no focal stats says none, not ' + '", focal_label.text)
	cls.focal_stat_1 = "strength"
	cls.focal_stat_2 = "wisdom"

	# --- 10. a body with no sheet goes back to the empty card --------------
	ui.call("open", "probe_nobody")
	await _frames(2)
	_check(empty.visible and not body_box.visible,
		"a body with no sheet shows the empty card again")
	_check(str(rows["strength"]["value_lbl"].text) == "-"
		and str(rows["max_health"]["value_lbl"].text) == "-",
		"the rows clear to dashes behind the card")
	_check(points_label.text == "Available Points: -" and focal_label.text == "Focal Stats: -",
		"the summary clears to dashes too", "%s / %s" % [points_label.text, focal_label.text])

	# --- 11. reopening a live sheet comes back to the body -----------------
	ui.call("open", "probe_stats_panel")
	await _frames(2)
	_check(body_box.visible and not empty.visible,
		"reopening a live sheet shows the body again")

	ui.queue_free()
	body.queue_free()
	await process_frame
