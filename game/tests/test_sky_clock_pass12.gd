## test_sky_clock_pass12.gd - AAA UI pass 12 for the sky / clock chrome group.
##
## Defects this pins:
##   A. SkyTotem carried four private Color() literals (a second palette that
##      high contrast never reached), an em dash in its affordance copy, four
##      anonymous labels, no spoken state, a fixed 84 px box that a larger text
##      scale spills out of, and no empty-mystery guard on the countdown call.
##   B. ClockReadout.is_time accepted signed / whitespace digits (" 1:00",
##      "+1:00", "-1:30") as real 24-hour readings because is_valid_int does.
##   C. SkyAlmanacUI rebuilt its act / moon / sailing lists with queue_free()
##      only, so two refreshes in one frame left two sets of rows in the tree.
##
## Run: godot --headless --path game --script res://tests/test_sky_clock_pass12.gd
## Exit 0 = every leg passed.
extends SceneTree

const ALMANAC := "res://ui/components/sky_almanac_ui.gd"
const TOTEM := "res://ui/components/sky_totem.gd"
const ClockReadout = preload("res://ui/components/clock_readout.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		print("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	await process_frame
	await _leg_totem_dress()
	_leg_clock_is_time()
	await _leg_almanac_refresh()
	_finish()


func _leg_totem_dress() -> void:
	var script = load(TOTEM)
	_check(script != null, "sky_totem.gd loads")
	if script == null:
		return
	var src: String = FileAccess.get_file_as_string(TOTEM)
	var code_color_literals: int = 0
	for line in src.split("\n"):
		var code: String = line.split("#")[0]
		if code.contains("Color("):
			code_color_literals += 1
	_check(code_color_literals == 0, "sky_totem.gd carries no private Color() literal in code",
		"lines=%d" % code_color_literals)
	var non_ascii: int = 0
	for i in src.length():
		if src.unicode_at(i) > 127:
			non_ascii += 1
	_check(non_ascii == 0, "sky_totem.gd source is ASCII only", "non_ascii=%d" % non_ascii)

	var totem: Control = script.new()
	root.add_child(totem)
	await process_frame
	var plate := totem.find_child("Plate", true, false) as PanelContainer
	var body := totem.find_child("Body", true, false) as VBoxContainer
	var title := totem.find_child("TitleLabel", true, false) as Label
	var mystery := totem.find_child("MysteryLabel", true, false) as Label
	var countdown := totem.find_child("CountdownLabel", true, false) as Label
	var affordance := totem.find_child("AffordanceLabel", true, false) as Label
	for pair in [["Plate", plate], ["Body", body], ["TitleLabel", title], ["MysteryLabel", mystery],
			["CountdownLabel", countdown], ["AffordanceLabel", affordance]]:
		_check(pair[1] != null, "the totem names its %s node" % str(pair[0]))
	if plate == null or title == null or countdown == null or affordance == null:
		totem.queue_free()
		return
	_check(affordance.text == "LOOK UP - and answer while it burns",
		"the affordance uses an ASCII hyphen", "\"" + affordance.text + "\"")
	_check(not _has_non_ascii(affordance.text), "the affordance carries no em dash")

	# --- one palette, high contrast aware ------------------------------------
	var colors: Dictionary = UIStyles.COLORS
	var sb := plate.get_theme_stylebox("panel") as StyleBoxFlat
	_check(sb != null and sb.bg_color.is_equal_approx(colors.background)
		and sb.border_color.is_equal_approx(colors.success),
		"the plate paints with the UIStyles palette",
		"%s / %s" % [str(sb.bg_color) if sb != null else "no style", str(sb.border_color) if sb != null else ""])
	_check(title.get_theme_color("font_color").is_equal_approx(colors.success),
		"the title wears the palette's success ink")
	_check(affordance.get_theme_color("font_color").is_equal_approx(colors.text_secondary),
		"the affordance wears the palette's secondary ink")

	# --- spoken state ---------------------------------------------------------
	_check(totem.focus_mode == Control.FOCUS_NONE,
		"the non-interactive totem keeps out of the tab ring")
	_check(String(totem.get("accessibility_name")).contains("Sky writing"),
		"the totem publishes a spoken name", String(totem.get("accessibility_name")))
	totem.show_window("mystery_the_first_vault")
	await process_frame
	await process_frame
	_check(totem.visible and String(totem.get("accessibility_name")).contains("first vault"),
		"the spoken state names the lit mystery", String(totem.get("accessibility_name")))
	totem.set_window_remaining("mystery_the_first_vault", 125.0, 1800.0)
	await process_frame
	var cd_text: String = countdown.text
	_check(cd_text.begins_with("window closes in 2:0"),
		"the countdown paints on the call that sets the remaining time", cd_text)
	_check(String(totem.get("accessibility_name")).contains(cd_text),
		"the spoken state carries the countdown", String(totem.get("accessibility_name")))
	totem.set_window_remaining("", 10.0, 60.0)
	await process_frame
	_check(not totem.visible and totem.active_mystery() == "",
		"an empty mystery id hides the totem instead of drawing a fallback")

	# --- the plate is content-tall at a larger text scale ---------------------
	totem.show_window("mystery_the_first_vault")
	await process_frame
	await process_frame
	var base_need: float = maxf(84.0, plate.get_combined_minimum_size().y)
	var base_h: float = totem.size.y
	_check(absf(base_h - base_need) <= 0.5,
		"at 1.0x the plate is as tall as its rows (>= the 84 px floor)",
		"h=%.1f need=%.1f" % [base_h, base_need])
	totem.update_accessibility_settings(false, 1.5, false)
	await process_frame
	await process_frame
	_check(title.get_theme_font_size("font_size") > int(UIStyles.font_rung("label")),
		"the text scale raises the title rung",
		"%d vs %d" % [title.get_theme_font_size("font_size"), int(UIStyles.font_rung("label"))])
	var need: float = plate.get_combined_minimum_size().y
	_check(totem.size.y >= need - 0.5,
		"the plate grows to its rows at 1.5x", "h=%.1f need=%.1f" % [totem.size.y, need])
	_check(totem.size.y > base_h + 0.5, "a larger text scale grows the plate past its 1.0x height",
		"h=%.1f base=%.1f" % [totem.size.y, base_h])
	var frame_rect: Rect2 = totem.get_global_rect()
	var inside: bool = true
	var spill: Array = []
	for lab in [title, mystery, countdown, affordance]:
		if lab == null:
			continue
		var lr: Rect2 = (lab as Control).get_global_rect()
		if not frame_rect.grow(1.0).encloses(lr):
			inside = false
			spill.append("%s %s" % [(lab as Control).name, str(lr)])
	_check(inside, "every label stays inside the plate at 1.5x", str(spill))
	# A second pass at the same scale must not compound the font size.
	totem.update_accessibility_settings(false, 1.5, false)
	await process_frame
	_check(title.get_theme_font_size("font_size") == int(round(float(UIStyles.font_rung("label")) * 1.5)),
		"a second 1.5x pass does not compound the title size",
		"%d" % title.get_theme_font_size("font_size"))

	# --- high contrast reaches the plate and the inks -------------------------
	totem.update_accessibility_settings(true, 1.0, false)
	await process_frame
	await process_frame
	var hc: Dictionary = UIStyles.get_effective_colors(true)
	var sb_hc := plate.get_theme_stylebox("panel") as StyleBoxFlat
	_check(sb_hc != null and sb_hc.bg_color.is_equal_approx(hc.background),
		"high contrast repaints the plate background")
	_check(title.get_theme_color("font_color").is_equal_approx(hc.success),
		"high contrast repaints the title ink")
	totem.update_accessibility_settings(false, 1.0, false)
	await process_frame
	await process_frame
	_check(absf(totem.size.y - base_h) <= 0.5,
		"back at 1.0x the plate returns to its authored height", "h=%.1f base=%.1f" % [totem.size.y, base_h])
	totem.queue_free()
	await process_frame
	await process_frame


func _has_non_ascii(text: String) -> bool:
	for i in text.length():
		if text.unicode_at(i) > 127:
			return true
	return false


func _leg_clock_is_time() -> void:
	_check(ClockReadout.is_time("00:00"), "midnight is a time")
	_check(ClockReadout.is_time("23:59"), "the last minute of the day is a time")
	_check(not ClockReadout.is_time("24:00"), "24:00 is not a 24-hour reading")
	_check(not ClockReadout.is_time(" 1:00"), "a leading space is not a time (' 1:00')")
	_check(not ClockReadout.is_time("1 :00"), "a space before the colon is not a time")
	_check(not ClockReadout.is_time("+1:00"), "a signed hour is not a time ('+1:00')")
	_check(not ClockReadout.is_time("-1:30"), "a negative hour is not a time ('-1:30')")
	_check(not ClockReadout.is_time("01:+5"), "a signed minute is not a time ('01:+5')")
	_check(not ClockReadout.is_time("01: 5"), "a padded minute is not a time ('01: 5')")
	_check(not ClockReadout.is_time(ClockReadout.UNSET), "the placeholder is still not a time")
	var round_trip: String = ClockReadout.words(7, 5)
	_check(ClockReadout.is_time(round_trip), "the law's own words are always a time", round_trip)


func _leg_almanac_refresh() -> void:
	var sign_svc = root.get_node_or_null("SignService")
	_check(sign_svc != null, "SignService is up")
	if sign_svc == null:
		return
	var script = load(ALMANAC)
	_check(script != null, "sky_almanac_ui.gd loads")
	if script == null:
		return
	var panel = script.new()
	root.add_child(panel)
	for i in range(4):
		await process_frame
	var acts: VBoxContainer = panel.get("_acts_rows")
	var moon: VBoxContainer = panel.get("_moon_rows")
	var sail: VBoxContainer = panel.get("_sail_rows")
	var rows: VBoxContainer = panel.get("_rows")
	_check(acts != null and moon != null and sail != null and rows != null,
		"the almanac builds its four lists")
	if acts == null or moon == null or sail == null or rows == null:
		root.remove_child(panel)
		panel.free()
		return
	var n_acts: int = acts.get_child_count()
	var n_moon: int = moon.get_child_count()
	var n_sail: int = sail.get_child_count()
	var n_rows: int = rows.get_child_count()
	_check(n_acts >= 1 and n_moon >= 1 and n_sail >= 1 and n_rows == 4,
		"one refresh draws one set of page rows",
		"acts=%d moon=%d sail=%d rows=%d" % [n_acts, n_moon, n_sail, n_rows])

	# Two refreshes in the SAME frame: the panel_opened signal plus a Watch press
	# used to append a second copy behind the queued rows.
	panel.refresh()
	panel.refresh()
	_check(acts.get_child_count() == n_acts and moon.get_child_count() == n_moon
		and sail.get_child_count() == n_sail and rows.get_child_count() == n_rows,
		"two refreshes in one frame leave one set of rows",
		"acts=%d/%d moon=%d/%d sail=%d/%d rows=%d/%d" % [acts.get_child_count(), n_acts,
			moon.get_child_count(), n_moon, sail.get_child_count(), n_sail,
			rows.get_child_count(), n_rows])
	var stale: int = 0
	for box in [acts, moon, sail, rows]:
		for child in box.get_children():
			if child.is_queued_for_deletion():
				stale += 1
	_check(stale == 0, "no stale queued row remains in a rebuilt list", "stale=%d" % stale)
	await process_frame
	await process_frame
	_check(acts.get_child_count() == n_acts and moon.get_child_count() == n_moon
		and sail.get_child_count() == n_sail and rows.get_child_count() == n_rows,
		"the row counts hold once the frame settles",
		"acts=%d moon=%d sail=%d rows=%d" % [acts.get_child_count(), moon.get_child_count(),
			sail.get_child_count(), rows.get_child_count()])
	# An empty act shelf keeps saying so after a later refresh (the old queued
	# placeholder was still counted, so the empty shelf drew a bare heading).
	var acts_svc = root.get_node_or_null("ActsService")
	if acts_svc != null and acts.get_child_count() >= 1:
		var first_text: String = ""
		var first: Node = acts.get_child(0)
		if first is Label:
			first_text = (first as Label).text
		_check(first_text != "" and not first.is_queued_for_deletion(),
			"the act list's first row is a live row after the refresh", first_text.substr(0, 40))
	root.remove_child(panel)
	panel.free()


func _finish() -> void:
	print("")
	if _fail == 0:
		print("=== SKY CLOCK PASS12: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== SKY CLOCK PASS12: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)
