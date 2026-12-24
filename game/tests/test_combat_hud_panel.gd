## test_combat_hud_panel -- AAA UI pass 10 gates for the combat log, the boss
## health bar and the horde bar.
##
## Measured defects these legs carry:
##
##   A. THE COMBAT LOG WAS OFF SCREEN. The root anchored BOTTOM_LEFT with
##      POSITIVE top offsets, so on a 1280x720 HUD its rect was (10, 730) --
##      ten pixels below the canvas. It now sits in the top-left HUD column
##      (10, 108) 340x340, inside both the 1280x720 and 800x450 canvases and
##      clear of the minimap, buff row, quest tracker, target frame, compass,
##      chat dock and self frame.
##   B. THE EMPTY STATE LIED. A log with history that a filter or a search
##      hides drew "Nothing yet", and the search matched the raw BBCode colour
##      tags ("color" matched every coloured row). Entries that exist now draw
##      a no-match hint, and the search reads the words a player reads.
##   C. THE LOG'S HEADER WAS UNSTYLED. Raw font/colour overrides and 24 px
##      controls now wear the shared TitleLabel heading, the overlay-chip
##      factory and the tap floor.
##   D. THE BOSS BAR DREW 298 px WIDE AT THE TOP CENTRE. Its VBox was never
##      anchored to the root, its rect (290..990, 40..240) covered the player
##      frame, the compass, the target frame and the horde bar, and a queued
##      free doubled the phase pips for a frame. It is now a 560x140 plate
##      anchored above the horde bar, clear of the target frame, with the
##      spoken state updated on set_boss as well as on damage.
##   E. THE HORDE BAR SPILLED OUT OF ITS PLATE. The theme's 16 px card padding
##      left 32 px for 76 px of rows and the progress bar drew 4 px tall; the
##      centre-top rect sat on the target frame. It is now a 380x88 plate
##      above the skill bar, with a rung-height bar and a spoken state.
##
## Run: godot --headless --path game --script res://tests/test_combat_hud_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const LOG_PATH := "res://ui/components/combat_log.gd"
const BOSS_PATH := "res://ui/components/boss_health_bar.gd"
const HORDE_PATH := "res://ui/components/horde_bar.gd"
const HUD_SCENE := "res://ui/hud/hud_layer.tscn"

const CANVAS_720 := Rect2(0.0, 0.0, 1280.0, 720.0)
const CANVAS_450 := Rect2(0.0, 0.0, 800.0, 450.0)
## The authored target frame rect at 1280x720 (target_frame.gd PRESET_CENTER_TOP
## offsets -200..200, 108..308).
const TARGET_FRAME := Rect2(440.0, 108.0, 400.0, 200.0)
## The skill bar's two rows start at y 560 on 1280x720 (skill_bar.gd: bottom
## inset 44, one row 56, overflow row 60).
const SKILL_BAR_TOP: float = 560.0

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _set_canvas(1280, 720)
	await _run()
	print("COMBAT_HUD_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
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


## The project stretches a canvas_items window with aspect "expand": at the
## headless 64x64 window the 1280x720 content size becomes a 1280x1280 logical
## canvas, so a test must set the WINDOW and the content size together and wait
## for the visible rect to agree before it measures any anchored widget.
func _set_canvas(w: int, h: int) -> void:
	root.size = Vector2i(w, h)
	root.content_scale_size = Vector2i(w, h)
	for i in range(4):
		await process_frame


func _inside(rect: Rect2, canvas: Rect2) -> bool:
	return rect.position.x >= canvas.position.x - 0.5 \
		and rect.position.y >= canvas.position.y - 0.5 \
		and rect.end.x <= canvas.end.x + 0.5 \
		and rect.end.y <= canvas.end.y + 0.5


## Member rows in the shape the HUD integrator pushes to PartyFrames.
func _party_rows(n: int) -> Array:
	var rows: Array = []
	for i in range(n):
		rows.append({
			"player_id": "party_member_%d" % i,
			"name": "Hero %d" % (i + 1),
			"class": "warrior",
			"level": i + 1,
			"health": 100,
			"max_health": 100,
			"mana": 80,
			"max_mana": 100,
			"role": 2,
			"distance": 0.0 if i == 0 else 12.0 * float(i),
			"is_leader": i == 0,
			"online": true,
		})
	return rows


func _run() -> void:
	var us: GDScript = load("res://ui/components/ui_styles.gd")
	await _leg_combat_log(us)
	await _leg_boss(us)
	await _leg_horde(us)
	await _leg_hud_scene()
	_leg_source_laws()


## ---------------------------------------------------------------------------
## A/B/C. CombatLog
## ---------------------------------------------------------------------------

func _leg_combat_log(us: GDScript) -> void:
	var script: GDScript = load(LOG_PATH)
	var log: Control = script.new()
	log.name = "CombatLog"
	root.add_child(log)
	await _frames(2)

	var rect: Rect2 = log.get_global_rect()
	_check(_inside(rect, CANVAS_720), "the combat log sits inside the 1280x720 canvas", str(rect))
	_check(absf(rect.position.x - 10.0) <= 0.5 and absf(rect.position.y - 108.0) <= 0.5,
		"the log occupies the top-left HUD column (10, 108), not (10, 730)", str(rect))
	_check(not log.visible, "the log boots hidden so the world is clear on spawn")
	log.set_open(true)
	await _frames(2)
	_check(log.visible, "set_open(true) shows the log")

	# 800x450 canvas: top-left anchored, so the same rect still fits.
	await _set_canvas(800, 450)
	var small: Rect2 = log.get_global_rect()
	_check(_inside(small, CANVAS_450), "the log stays inside an 800x450 canvas", str(small))
	await _set_canvas(1280, 720)

	# ---- header controls -----------------------------------------------------
	var title := log.find_child("Title", true, false) as Label
	_check(title != null and String(title.theme_type_variation) == "TitleLabel",
		"the header title wears the shared TitleLabel variation",
		title.text if title != null else "<no title>")
	var search := log.find_child("SearchBox", true, false) as LineEdit
	_check(search != null and search.clear_button_enabled,
		"the search field offers its own clear X")
	_check(search != null and String(search.accessibility_name) == "Search combat log",
		"the search field speaks its name", String(search.accessibility_name) if search != null else "<none>")
	var clear_btn := log.find_child("ClearButton", true, false) as Button
	var floor_h: float = maxf(36.0, us.tap_floor())
	_check(clear_btn != null and clear_btn.custom_minimum_size.y >= floor_h - 0.01,
		"the Clear chip is at the tap floor (%.0f px)" % floor_h,
		str(clear_btn.custom_minimum_size) if clear_btn != null else "<none>")
	_check(clear_btn != null and String(clear_btn.accessibility_name) == "Clear combat log",
		"the Clear chip speaks its name")
	var close_btn := log.find_child("CloseButton", true, false) as Button
	_check(close_btn != null and String(close_btn.accessibility_name) == "Close combat log"
			and close_btn.custom_minimum_size.y >= floor_h - 0.01,
		"the header carries a close X at the tap floor with a spoken name")
	if close_btn != null:
		close_btn.pressed.emit()
		await _frames(1)
		_check(not log.visible, "the close X hides the log")
		log.set_open(true)
		await _frames(2)
	_check(search != null and search.custom_minimum_size.y >= floor_h - 0.01,
		"the search field is at the tap floor", str(search.custom_minimum_size) if search != null else "<none>")

	var bar := log.get("_filter_bar") as Control
	var chips: Dictionary = log.get("_filter_buttons")
	var short_chips: Array = []
	var unstyled: Array = []
	for t in chips:
		var b: Button = chips[t]
		if b.custom_minimum_size.y < floor_h - 0.01:
			short_chips.append("%s %s" % [b.text, str(b.custom_minimum_size)])
		if b.get_theme_stylebox("normal") == null or b.get_theme_stylebox("pressed") == null:
			unstyled.append(b.text)
	_check(bar is HFlowContainer, "the filter bar still wraps (HFlowContainer)")
	_check(chips.size() == 8, "eight filter chips are built (%d)" % chips.size())
	_check(short_chips.is_empty(), "every filter chip is at the tap floor (%s)" % str(short_chips))
	_check(unstyled.is_empty(), "every filter chip is a styled chip (%s)" % str(unstyled))

	# ---- the stack fits: header, filter bar, transcript ----------------------
	var header := log.find_child("Header", true, false) as Control
	var scroll := log.get("_scroll") as Control
	_check(header != null and bar != null and scroll != null,
		"the log builds its header, filter bar and transcript scroller")
	if header != null and bar != null and scroll != null:
		_check(header.get_global_rect().end.y <= bar.get_global_rect().position.y + 1.0,
			"the header sits above the filter bar",
			"%s / %s" % [str(header.get_global_rect()), str(bar.get_global_rect())])
		_check(bar.get_global_rect().end.y <= scroll.get_global_rect().position.y + 1.0,
			"the filter bar sits above the transcript",
			"%s / %s" % [str(bar.get_global_rect()), str(scroll.get_global_rect())])
		_check(scroll.get_global_rect().size.y >= float(us.space("xl") * 2),
			"the transcript keeps real height (%s)" % str(scroll.get_global_rect().size))
		var outside: Array = []
		for n in [title, search, clear_btn, bar]:
			if n != null and (n as Control).is_visible_in_tree():
				if not rect.grow(0.5).encloses((n as Control).get_global_rect()):
					outside.append(str(n.name))
		for c in bar.get_children():
			if c is Control and (c as Control).visible and not rect.grow(0.5).encloses((c as Control).get_global_rect()):
				outside.append(str(c.name))
		_check(outside.is_empty(), "every header and filter control sits inside the board (%s)" % str(outside))

	var rtl := log.get("_rich_label") as RichTextLabel
	_check(rtl != null, "the log builds its RichTextLabel")
	if rtl == null or bar == null:
		log.queue_free()
		await process_frame
		return
	_check(int(rtl.get_theme_constant("line_separation")) == int(us.space("xs")),
		"log rows use the rung line separation", str(rtl.get_theme_constant("line_separation")))
	_check(rtl.get_theme_font_size("normal_font_size") == us.font_rung("body"),
		"the transcript draws at the body rung", str(rtl.get_theme_font_size("normal_font_size")))

	# ---- B. empty state and the no-match hint --------------------------------
	var consts: Dictionary = script.get_script_constant_map()
	var placeholder: String = str(consts.get("PLACEHOLDER_TEXT", ""))
	var no_match: String = str(consts.get("NO_MATCH_TEXT", ""))
	_check(placeholder != "" and no_match != "" and placeholder != no_match,
		"the log owns two different empty-state lines (fresh vs filtered)")
	_check(rtl.get_parsed_text().contains(placeholder),
		"a fresh log explains itself with the empty-state line", rtl.get_parsed_text().strip_edges())

	log.log_damage("Wolf", 7, "Physical", "Hero")
	log.log_loot("Iron Ore")
	await process_frame
	_check(not log.has_placeholder(), "the first real line clears the empty state")
	_check(rtl.get_parsed_text().contains("Hero hits Wolf for 7 Physical damage"),
		"the damage row is drawn with its numbers")

	var all_kinds := ["set_show_damage", "set_show_healing", "set_show_loot", "set_show_system", "set_show_quest", "set_show_achievement", "set_show_guild", "set_show_trade"]
	for fn in all_kinds:
		log.call(fn, false)
	await process_frame
	_check(log.has_placeholder() and rtl.get_parsed_text().contains(no_match),
		"a filter that hides everything says WHY the log is empty (no-match hint)",
		rtl.get_parsed_text().strip_edges())
	_check(log.get_message_count() == 2, "the hidden rows are still in the history (2)")
	for fn in all_kinds:
		log.call(fn, true)
	await process_frame
	_check(rtl.get_parsed_text().contains("Hero hits Wolf for 7 Physical damage"),
		"turning the filters back on recovers the rows")

	# The search reads the words a player reads, not the BBCode colour tags.
	log.call("_on_search_changed", "color")
	await process_frame
	_check(log.has_placeholder() and rtl.get_parsed_text().contains(no_match),
		"a search for the BBCode tag word ('color') matches nothing",
		rtl.get_parsed_text().strip_edges())
	log.call("_on_search_changed", "iron")
	await process_frame
	_check(rtl.get_parsed_text().contains("Looted: Iron Ore")
			and not rtl.get_parsed_text().contains("Hero hits Wolf"),
		"a search for a real word shows only the matching row")
	log.call("_on_search_changed", "zzzz")
	await process_frame
	_check(rtl.get_parsed_text().contains(no_match), "an unmatched search draws the no-match hint")
	log.clear()
	await process_frame
	_check(rtl.get_parsed_text().contains(placeholder) and not rtl.get_parsed_text().contains(no_match),
		"Clear returns the fresh-log line, not the no-match hint", rtl.get_parsed_text().strip_edges())
	log.call("_on_search_changed", "")
	await process_frame

	# ---- the text scale does not compound (transcript + chips) ---------------
	var base_rtl: int = rtl.get_theme_font_size("normal_font_size")
	var btn0: Button = chips[0]
	var base_chip: int = btn0.get_theme_font_size("font_size")
	log.update_accessibility_settings(false, 2.0, false)
	var once_rtl: int = rtl.get_theme_font_size("normal_font_size")
	var once_chip: int = btn0.get_theme_font_size("font_size")
	log.update_accessibility_settings(false, 2.0, false)
	_check(once_rtl == base_rtl * 2 and once_chip == base_chip * 2,
		"a 2x text pass scales the transcript and the chips once",
		"%d->%d, %d->%d" % [base_rtl, once_rtl, base_chip, once_chip])
	_check(rtl.get_theme_font_size("normal_font_size") == once_rtl
			and btn0.get_theme_font_size("font_size") == once_chip,
		"a second 2x pass does not compound either size")
	log.update_accessibility_settings(false, 1.0, false)
	_check(rtl.get_theme_font_size("normal_font_size") == base_rtl
			and btn0.get_theme_font_size("font_size") == base_chip,
		"a 1x pass walks both sizes back to the base")

	log.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## D. BossHealthBar
## ---------------------------------------------------------------------------

func _leg_boss(us: GDScript) -> void:
	var script: GDScript = load(BOSS_PATH)
	var boss: Control = script.new()
	boss.name = "BossHealthBar"
	root.add_child(boss)
	await _frames(2)
	_check(not boss.visible, "the boss bar is hidden until a boss is set")

	boss.call("set_boss", "b1", "Vault Warden of the Deep", 1000, 300.0, 3)
	await _frames(2)
	_check(boss.visible, "set_boss shows the bar")
	var rect: Rect2 = boss.get_global_rect()
	_check(_inside(rect, CANVAS_720), "the boss bar sits inside the 1280x720 canvas", str(rect))
	_check(rect.position.y >= 308.0 and rect.end.y <= SKILL_BAR_TOP,
		"the boss bar sits below the target frame (ends 308) and above the skill bar (starts 560)", str(rect))
	_check(not rect.intersects(TARGET_FRAME), "the boss bar does not cover the target frame",
		"%s vs %s" % [str(rect), str(TARGET_FRAME)])

	var name_lbl := boss.get("_name_label") as Label
	_check(name_lbl != null and String(name_lbl.theme_type_variation) == "TitleLabel"
			and name_lbl.text == "Vault Warden of the Deep",
		"the boss name wears TitleLabel and carries the full name",
		name_lbl.text if name_lbl != null else "<none>")
	_check(name_lbl != null and name_lbl.tooltip_text == "Vault Warden of the Deep",
		"the full name stays on hover")
	_check(name_lbl != null and name_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"a long name trims with an ellipsis, not a hard cut")

	var bar := boss.find_child("HPBar", true, false) as ProgressBar
	_check(bar != null, "the HPBar node exists (the display-setting reader gates it)")
	if bar != null:
		var fill := bar.get_theme_stylebox("fill")
		_check(fill is StyleBoxFlat and (fill as StyleBoxFlat).bg_color == us.COLORS.error,
			"the health fill is the palette's error red (pool-bar law)")
		_check(bar.get_global_rect().size.x >= rect.size.x - 32.0,
			"the bar spans the board (it used to draw 298 px in a 700 px box)",
			str(bar.get_global_rect()))

	boss.call("update_health", 250, 1000)
	await process_frame
	var hp_label := boss.get("_hp_label") as Label
	var phase_lbl := boss.get("_phase_label") as Label
	_check(hp_label != null and hp_label.text == "25%" and int(boss.get("_phase")) == 2,
		"the readout and the phase advance (25 percent, phase 2)",
		"%s / phase %d" % [hp_label.text if hp_label != null else "<none>", int(boss.get("_phase"))])
	_check(phase_lbl != null and phase_lbl.text == "Phase 2 / 3"
			and String(phase_lbl.theme_type_variation) == "CaptionLabel",
		"the phase word reads 'Phase 2 / 3' as a CaptionLabel",
		phase_lbl.text if phase_lbl != null else "<none>")
	var spoken: String = str(boss.get("accessibility_name"))
	_check(spoken.contains("Vault Warden") and spoken.contains("25"),
		"the boss bar speaks the name and the percentage", spoken)

	# The phase pips: exactly max_phases children IMMEDIATELY after a rebuild
	# (a queued free used to leave both generations in the row for a frame).
	boss.call("set_phase", 3)
	await process_frame
	var pips := boss.get("_phase_indicators") as HBoxContainer
	_check(pips != null and pips.get_child_count() == 3,
		"three phase pips, never doubled by a queued free",
		str(pips.get_child_count()) if pips != null else "<none>")

	# Mechanics: icons at the rung size, a warning with full words on hover,
	# and the whole row inside the board.
	boss.call("set_boss", "b1", "Vault Warden of the Deep", 1000, 300.0, 3)
	await process_frame
	var mechs: Array[String] = ["SPREAD", "STACK", "INTERRUPT", "DODGE"]
	boss.call("add_mechanic_icons", mechs)
	await _frames(2)
	var icons := boss.find_child("MechanicsIcons", true, false) as HBoxContainer
	_check(icons != null and icons.get_child_count() == 4,
		"four mechanic icons are built", str(icons.get_child_count()) if icons != null else "<none>")
	if icons != null and icons.get_child_count() > 0:
		var icon0 := icons.get_child(0) as Control
		_check(icon0 != null and icon0.custom_minimum_size == Vector2(float(us.space("xl")), float(us.space("xl"))),
			"mechanic icons take the xl spacing rung as their size",
			str(icon0.custom_minimum_size) if icon0 != null else "<none>")
	var mech_box := boss.get("_mechanics_container") as Control
	_check(mech_box != null and mech_box.visible, "the mechanics row shows while a mechanic is live")
	boss.call("show_mechanics_warning", "Spread out from the raid", 5.0)
	await _frames(2)
	var warn := boss.find_child("MechanicsWarning", true, false) as Label
	_check(warn != null and warn.text == "Spread out from the raid"
			and warn.tooltip_text == "Spread out from the raid",
		"the warning carries its words and the same words on hover",
		warn.text if warn != null else "<none>")
	_check(warn != null and warn.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"a long warning trims with an ellipsis instead of growing the board")
	var outside: Array = []
	for n in [name_lbl, bar, boss.find_child("InfoRow", true, false), icons, warn]:
		if n != null and (n as Control).is_visible_in_tree():
			if not rect.grow(0.5).encloses((n as Control).get_global_rect()):
				outside.append("%s %s" % [str(n.name), str((n as Control).get_global_rect())])
	_check(outside.is_empty(), "every visible part of the boss bar fits inside its 560x140 board (%s)" % str(outside))

	# 800x450 canvas (bottom-anchored: the offsets re-centre it on the edge).
	await _set_canvas(800, 450)
	var small: Rect2 = boss.get_global_rect()
	_check(_inside(small, CANVAS_450), "the boss bar fits inside an 800x450 canvas", str(small))
	await _set_canvas(1280, 720)

	# A new boss starts with a clean mechanics row.
	boss.call("set_boss", "b2", "Second Boss", 500)
	await process_frame
	_check(mech_box != null and not mech_box.visible and icons != null and icons.get_child_count() == 0,
		"a new boss starts with a clean mechanics row, not the last boss's icons",
		"visible=%s icons=%d" % [str(mech_box.visible) if mech_box != null else "?", icons.get_child_count() if icons != null else -1])

	# The text scale does not compound.
	var base_hp: int = hp_label.get_theme_font_size("font_size") if hp_label != null else 0
	boss.call("update_accessibility_settings", false, 2.0, false)
	var first_hp: int = hp_label.get_theme_font_size("font_size") if hp_label != null else 0
	boss.call("update_accessibility_settings", false, 2.0, false)
	var second_hp: int = hp_label.get_theme_font_size("font_size") if hp_label != null else 0
	_check(base_hp > 0 and first_hp == base_hp * 2 and second_hp == first_hp,
		"the boss readout scales from its base and never compounds (%d->%d->%d)" % [base_hp, first_hp, second_hp])
	boss.call("update_accessibility_settings", false, 1.0, false)
	_check(hp_label != null and hp_label.get_theme_font_size("font_size") == base_hp,
		"a 1x pass walks the readout back to the base")

	boss.call("clear_boss")
	_check(not boss.visible and not bool(boss.call("is_active")) and str(boss.call("get_boss_id")) == "",
		"clear_boss hides the bar and clears the id")
	boss.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## E. HordeBar
## ---------------------------------------------------------------------------

func _leg_horde(us: GDScript) -> void:
	var script: GDScript = load(HORDE_PATH)
	var hb: Control = script.new()
	hb.name = "HordeBar"
	root.add_child(hb)
	await _frames(2)
	_check(not hb.visible, "the horde bar is hidden when no horde runs")

	hb.call("show_horde_started", "h1", "", 3)
	await _frames(2)
	_check(hb.visible, "show_horde_started shows the bar")
	var rect: Rect2 = hb.get_global_rect()
	_check(_inside(rect, CANVAS_720), "the horde bar sits inside the 1280x720 canvas", str(rect))
	_check(not rect.intersects(TARGET_FRAME), "the horde bar no longer covers the target frame",
		"%s vs %s" % [str(rect), str(TARGET_FRAME)])
	_check(rect.end.y <= SKILL_BAR_TOP, "the horde bar sits above the skill bar's rows (which start at 560)", str(rect))

	hb.call("show_wave_started", 2, 3)
	await process_frame
	var title := hb.find_child("HordeTitle", true, false) as Label
	var wave := hb.find_child("WaveLabel", true, false) as Label
	var rem := hb.find_child("RemainingLabel", true, false) as Label
	var rbar := hb.find_child("RemainingBar", true, false) as ProgressBar
	_check(title != null and String(title.theme_type_variation) == "TitleLabel"
			and title.text == "HORDE - INCOMING",
		"the horde title wears TitleLabel and names the incoming horde",
		title.text if title != null else "<none>")
	_check(title != null and title.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and title.tooltip_text == title.text,
		"a long zone name trims with an ellipsis and keeps the full title on hover")
	_check(wave != null and String(wave.theme_type_variation) == "CaptionLabel"
			and wave.text == "Wave 2 / 3",
		"the wave readout is a CaptionLabel reading 'Wave 2 / 3'",
		wave.text if wave != null else "<none>")
	_check(rem != null and String(rem.theme_type_variation) == "CaptionLabel",
		"the remaining readout is a CaptionLabel")
	_check(rbar != null and rbar.get_theme_stylebox("fill") is StyleBoxFlat
			and (rbar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color == us.COLORS.error,
		"the remaining bar is filled with the palette's error red")
	_check(rbar != null and rbar.custom_minimum_size.y >= float(us.space("sm")),
		"the bar is taller than the old 4 px hairline (%.0f px)" % rbar.custom_minimum_size.y if rbar != null else "<none>")

	hb.call("show_wave_progress", 7)
	await _frames(2)
	_check(rem != null and rem.text == "7 remaining" and rbar != null and rbar.visible,
		"show_wave_progress shows the bar and the count",
		rem.text if rem != null else "<none>")
	var spoken: String = str(hb.get("accessibility_name"))
	_check(spoken.contains("Wave 2 / 3") and spoken.contains("7 remaining"),
		"the horde bar speaks the wave and the count", spoken)

	var outside: Array = []
	for n in [title, wave, rbar, rem]:
		if n != null and (n as Control).is_visible_in_tree():
			if not rect.grow(0.5).encloses((n as Control).get_global_rect()):
				outside.append("%s %s" % [str(n.name), str((n as Control).get_global_rect())])
	_check(outside.is_empty(), "every visible row of the horde bar fits inside its 380x88 board (%s)" % str(outside))

	# The service-shaped door drives the same rows.
	hb.call("set_horde_state", {"horde_id": "h2", "zone_id": "", "wave_number": 1, "total_waves": 4, "remaining": 12})
	await process_frame
	_check(str(hb.call("active_horde_id")) == "h2" and wave != null and wave.text == "Wave 1 / 4"
			and rem != null and rem.text == "12 remaining",
		"set_horde_state drives the same rows", "%s / %s" % [wave.text if wave != null else "?", rem.text if rem != null else "?"])
	hb.call("set_horde_state", {})
	_check(not hb.visible, "an empty state hides the bar")
	hb.call("show_boss")
	hb.call("show_wave_cleared")
	await process_frame
	_check(hb.visible and rem != null and rem.text == "0 remaining",
		"the boss and cleared transitions stay visible", rem.text if rem != null else "<none>")

	await _set_canvas(800, 450)
	var small: Rect2 = hb.get_global_rect()
	_check(_inside(small, CANVAS_450), "the horde bar fits inside an 800x450 canvas", str(small))
	await _set_canvas(1280, 720)

	hb.call("hide_horde")
	_check(not hb.visible and str(hb.call("active_horde_id")) == "",
		"hide_horde hides the bar and clears the id")
	hb.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## The real HUD: the three widgets on screen, clear of their neighbours
## ---------------------------------------------------------------------------

func _leg_hud_scene() -> void:
	var packed: PackedScene = load(HUD_SCENE)
	_check(packed != null, "the HUD scene loads")
	if packed == null:
		return
	var hud: Node = packed.instantiate()
	hud.name = "HudLayer"
	root.add_child(hud)
	# The scene boots hidden (the world shows it), and a hidden HUD's
	# containers do not sort their children: show it before measuring inner
	# layout such as the docked combat log's header and transcript.
	(hud as CanvasLayer).show()
	await _frames(6)
	if hud.has_method("_apply_hud_layout"):
		hud.call("_apply_hud_layout")
	await _frames(2)

	var log := hud.find_child("CombatLog", true, false) as Control
	var boss := hud.find_child("BossHealthBar", true, false) as Control
	var horde := hud.find_child("HordeBar", true, false) as Control
	_check(log != null and boss != null and horde != null,
		"the HUD builds the combat log, the boss bar and the horde bar")
	if log == null or boss == null or horde == null:
		hud.queue_free()
		await _frames(2)
		return

	_check(not log.visible, "the live HUD combat log starts hidden")
	log.call("set_open", true)
	await _frames(2)
	var lr: Rect2 = log.get_global_rect()
	_check(_inside(lr, CANVAS_720), "the live HUD combat log is ON SCREEN at 1280x720 (it used to sit at y 730)", str(lr))
	var hotkeys := hud.get_node_or_null("HudHotkeys")
	_check(hotkeys != null and hotkeys.has_method("_handle_escape"),
		"the live HUD carries its key dispatcher")
	if hotkeys != null and hotkeys.has_method("_handle_escape"):
		hotkeys.call("_handle_escape")
		await _frames(2)
		_check(not log.visible, "Escape closes the open combat log when it is the top surface")
		log.call("set_open", true)
		await _frames(2)
	var collisions: Array = []
	for nm in ["Minimap", "BuffBar", "QuestTracker", "TargetFrame", "ChatUI", "SelfFrame", "Compass", "MainMenuBar"]:
		var n := hud.find_child(nm, true, false) as Control
		if n != null and n.visible and lr.intersects(n.get_global_rect()):
			collisions.append("%s %s" % [nm, str(n.get_global_rect())])
	_check(collisions.is_empty(),
		"the combat log stays clear of the minimap, buffs, tracker, target frame, chat dock and chrome (%s)" % str(collisions))

	# --- the party frames column: the log docks under it -------------------
	# The party column is written over the log's own slot, and the log used to
	# paint straight across the party cards. With a party on screen the log now
	# docks under the column, above the self frame. The rows are pushed through
	# PartyFrames.update_party -- the shape HudIntegrator feeds from
	# PartyService -- and the column is only as tall as the rows it shows, so the
	# dock sits right under the cards (a fixed 5-row height left a hole between
	# a two-member party and its log).
	#
	# The HUD is live, so HudIntegrator's 2 Hz party poll also runs and pushes
	# its own rows from PartyService (none here: this leg injects its rows
	# straight into the column). A tick that lands between a push and its check
	# clears the column, un-docks the log and fails the enclosure check below --
	# the one intermittent failure this test had in CI. Hold the poll while the
	# leg owns the column, then hand it back.
	var party := hud.find_child("PartyFrames", true, false) as Control
	var self_frame := hud.find_child("SelfFrame", true, false) as Control
	_check(party != null and self_frame != null, "the HUD carries the party column and the self frame")
	if party != null and self_frame != null:
		var integrator := hud.get_node_or_null("HudIntegrator")
		var held_poll: bool = integrator != null \
				and integrator.get("_party_frames") == party
		if held_poll:
			integrator.set("_party_frames", null)
		party.call("update_party", _party_rows(2))
		await _frames(3)
		var dr: Rect2 = log.get_global_rect()
		var pr: Rect2 = party.get_global_rect()
		var sr: Rect2 = self_frame.get_global_rect()
		_check(party.visible, "a pushed party makes the party column visible")
		_check(pr.end.y < 60.0 + 340.0 - 0.5,
			"the party column is only as tall as its rows (bottom %.1f)" % pr.end.y)
		_check(not dr.intersects(pr),
			"with a party on screen the combat log clears the party frames (log %s, party %s)" % [str(dr), str(pr)])
		_check(absf(dr.position.y - (pr.end.y + 8.0)) <= 1.0,
			"the log docks right under the party cards (log top %.1f, party bottom %.1f)" % [dr.position.y, pr.end.y])
		_check(dr.end.y <= sr.position.y - 7.5,
			"the docked log clears the self frame's top edge (log bottom %.1f, frame top %.1f)" % [dr.end.y, sr.position.y])
		_check(_inside(dr, CANVAS_720), "the docked log stays inside the 1280x720 canvas", str(dr))
		_check(absf(dr.size.y - 340.0) <= 0.5,
			"a two-member party leaves room for the full-height log under it (height %.1f)" % dr.size.y)
		# Five members fill the column: the room above the self frame is less
		# than the authored height, so the log becomes the compact strip.
		party.call("update_party", _party_rows(5))
		await _frames(3)
		dr = log.get_global_rect()
		pr = party.get_global_rect()
		_check(pr.end.y > 60.0 + 250.0, "five member rows grow the column (bottom %.1f)" % pr.end.y)
		_check(not dr.intersects(pr) and absf(dr.position.y - (pr.end.y + 8.0)) <= 1.0,
			"the log follows the taller column (log top %.1f, party bottom %.1f)" % [dr.position.y, pr.end.y])
		_check(dr.end.y <= sr.position.y - 7.5,
			"the docked log clears the self frame's top edge (log bottom %.1f, frame top %.1f)" % [dr.end.y, sr.position.y])
		_check(_inside(dr, CANVAS_720), "the docked log stays inside the 1280x720 canvas", str(dr))
		_check(dr.size.y >= 120.0 and dr.size.y < 240.0,
			"the docked strip keeps a usable compact height (%.1f)" % dr.size.y)
		var compact_search := log.find_child("SearchBox", true, false) as Control
		var compact_bar := log.find_child("FilterBar", true, false) as Control
		var filters_btn := log.find_child("FiltersButton", true, false) as Button
		_check(compact_search != null and not compact_search.visible,
			"the docked strip folds away the search field")
		_check(compact_bar != null and not compact_bar.visible,
			"the docked strip folds away the chip rows")
		_check(filters_btn != null and filters_btn.visible,
			"the docked strip offers its Filter chip")
		var log_scroll := log.get("_scroll") as Control
		_check(log_scroll != null and log_scroll.get_global_rect().size.y >= 48.0,
			"the docked strip keeps a transcript (>= 2 xl rungs)",
			str(log_scroll.get_global_rect().size) if log_scroll != null else "<none>")
		if filters_btn != null:
			filters_btn.button_pressed = true
			await _frames(2)
			_check(compact_bar != null and compact_bar.visible, "the Filter chip opens the chip rows")
			_check(compact_bar != null and dr.grow(0.5).encloses(compact_bar.get_global_rect()),
				"the opened chip rows sit inside the docked log (log %s, bar %s, header %s)"
					% [str(dr), str(compact_bar.get_global_rect()) if compact_bar != null else "<none>",
						str(log.find_child("Header", true, false).get_global_rect())])
			filters_btn.button_pressed = false
			await _frames(1)
		party.call("update_party", [])
		await _frames(3)
		_check(not party.visible, "an empty party hides the party column")
		var restored: Rect2 = log.get_global_rect()
		_check(absf(restored.position.y - 108.0) <= 0.5 and absf(restored.size.y - 340.0) <= 0.5,
			"with the party gone the log returns to its authored slot (10, 108) 340x340", str(restored))
		_check(compact_search != null and compact_search.visible
				and compact_bar != null and compact_bar.visible,
			"the full-height log brings back the search field and the chip rows")
		if held_poll and integrator != null and is_instance_valid(integrator):
			integrator.set("_party_frames", party)

	# --- the effects plate stays inside its HUD band ----------------------
	var hud_buffs := hud.find_child("BuffBar", true, false) as Control
	if hud_buffs != null:
		hud_buffs.call("add_buff", "buff_hud_check", null, 60.0, 1, false, true)
		hud_buffs.call("add_buff", "debuff_hud_check", null, 10.0, 1, true, false)
		await _frames(2)
		var plate := hud_buffs.find_child("Surface", true, false) as Control
		var band: Rect2 = hud_buffs.get_global_rect()
		_check(plate != null and plate.visible,
			"the effects bar draws its plate with buffs and debuffs up")
		if plate != null:
			var plate_rect: Rect2 = plate.get_global_rect()
			_check(plate_rect.position.y >= band.position.y - 0.5 and plate_rect.end.y <= band.end.y + 0.5,
				"the tallest effects plate stays inside the HUD BuffBar band (plate %s, band %s)"
					% [str(plate_rect), str(band)])
		hud_buffs.call("remove_buff", "buff_hud_check")
		hud_buffs.call("remove_buff", "debuff_hud_check")
		await _frames(1)

	boss.call("set_boss", "hud_boss", "The Clockwork Saint", 5000, 120.0, 3)
	horde.call("show_horde_started", "hud_horde", "", 3)
	horde.call("show_wave_started", 1, 3)
	horde.call("show_wave_progress", 9)
	await _frames(3)
	var br: Rect2 = boss.get_global_rect()
	var hr: Rect2 = horde.get_global_rect()
	_check(_inside(br, CANVAS_720), "the live HUD boss bar sits inside the canvas", str(br))
	_check(_inside(hr, CANVAS_720), "the live HUD horde bar sits inside the canvas", str(hr))
	_check(not br.intersects(hr), "the boss bar and the horde bar stack without overlap (%s vs %s)" % [str(br), str(hr)])
	_check(not br.intersects(lr), "the boss bar clears the combat log")
	_check(not hr.intersects(lr), "the horde bar clears the combat log")
	var target := hud.find_child("TargetFrame", true, false) as Control
	_check(target != null and not br.intersects(target.get_global_rect())
			and not hr.intersects(target.get_global_rect()),
		"the boss bar and the horde bar both clear the target frame",
		str(target.get_global_rect()) if target != null else "<none>")
	_check(br.end.y <= SKILL_BAR_TOP and hr.end.y <= SKILL_BAR_TOP,
		"both bars stay above the skill bar's rows (y 560)", "%s / %s" % [str(br), str(hr)])

	# --- the tap floor follows the live glass -----------------------------
	# Measured live on a 500x648 portrait window: the 1280x720 canvas drew at
	# 0.39x, so the finger floor was 112 canvas px and the log baked that into
	# its search, clear and filter chips. Back at 1280x720 the tall controls
	# kept the whole panel (header 113 px, chips 113 px each) and the transcript
	# got 0 px. Headless reports a 1:1 glass, so the receipt writes the measured
	# portrait numbers and asserts the resize law restores the 44 px floor.
	var search_box := log.find_child("SearchBox", true, false) as Control
	var clear_btn := log.find_child("ClearButton", true, false) as Control
	var filter_damage := log.find_child("FilterDamage", true, false) as Control
	_check(search_box != null and clear_btn != null and filter_damage != null,
		"the log carries its search, clear and filter controls")
	var header_row := log.find_child("Header", true, false) as Control
	for ctrl in [search_box, clear_btn, filter_damage, header_row]:
		if ctrl != null:
			(ctrl as Control).custom_minimum_size.y = 112.6
	await _frames(2)
	var log_scroll_stale := log.get("_scroll") as Control
	_check(log_scroll_stale != null and log_scroll_stale.get_global_rect().size.y < 48.0,
		"a stale 112 px floor pushes the transcript out of the panel (the live defect)",
		str(log_scroll_stale.get_global_rect().size) if log_scroll_stale != null else "<none>")
	var vp := log.get_viewport()
	_check(vp != null and vp.size_changed.is_connected(Callable(log, "_refresh_floor")),
		"the log listens for the window's resize to re-read its floor")
	_check(log.resized.is_connected(Callable(log, "_refresh_floor")),
		"the log re-reads its floor on its own resize")
	log.size = Vector2(340.0, 341.0)
	await _frames(3)
	_check(search_box != null and absf(search_box.custom_minimum_size.y - 44.0) <= 0.5,
		"the search field returns to the 44 px floor", str(search_box.custom_minimum_size) if search_box != null else "<none>")
	_check(clear_btn != null and absf(clear_btn.custom_minimum_size.y - 44.0) <= 0.5,
		"the clear chip returns to the 44 px floor")
	_check(filter_damage != null and absf(filter_damage.custom_minimum_size.y - 44.0) <= 0.5,
		"the filter chips return to the 44 px floor")
	var log_scroll_full := log.get("_scroll") as Control
	_check(log_scroll_full != null and log_scroll_full.get_global_rect().size.y >= 120.0,
		"the full log keeps its transcript after the floor refresh",
		str(log_scroll_full.get_global_rect().size) if log_scroll_full != null else "<none>")
	_check(header_row != null and absf(header_row.get_global_rect().size.y - 44.0) <= 0.5,
		"the log header is one tap-floor row tall after the floor refresh",
		str(header_row.get_global_rect().size) if header_row != null else "<none>")
	_check(search_box != null and absf(search_box.get_global_rect().size.y - 44.0) <= 0.5,
		"the search field draws 44 px tall, not only its minimum",
		str(search_box.get_global_rect().size) if search_box != null else "<none>")
	log.size = Vector2(340.0, 340.0)
	await _frames(2)
	hud.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## Source laws: the house style on the three files
## ---------------------------------------------------------------------------

func _leg_source_laws() -> void:
	var raw_boxes: Array = []
	var raw_colours: Array = []
	for path in [LOG_PATH, BOSS_PATH, HORDE_PATH]:
		var src := FileAccess.get_file_as_string(path)
		if src.contains("StyleBoxFlat.new("):
			raw_boxes.append(path.get_file())
		if src.contains("Color("):
			raw_colours.append(path.get_file())
	_check(raw_boxes.is_empty(), "no hand-built StyleBoxFlat in the three HUD files (%s)" % str(raw_boxes))
	_check(raw_colours.is_empty(), "no raw Color(...) literal in the three HUD files (%s)" % str(raw_colours))
