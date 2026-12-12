# test_hud_edges.gd - the HUD's own words fit, and they name ONE zone.
#
# Round 95 read a real 800x450 frame of the native client. Three defects came
# out of it, and this gate carries them:
#
#   A. TWO ZONE READS, TWO RULES. The minimap plaque said `Dark Highlands`
#      while the tracker read `STARTER PLAINS` in the SAME frame. The row had
#      two writers: `hud_integrator._get_current_zone` built a display name and
#      fell back to a MADE-UP place when nothing resolved, and
#      `hud_services._on_player_entered_zone` wrote `?` for a record with no
#      display name. The words now come from ONE resolver, `ZoneLabelLaw`, and
#      the doors hand over a zone ID.
#
#   B. A CUT WORD. The plaque's nearest-place row was `clip_text` in a ~110 px
#      box, so a long name read `Quest: General Mea` -- a word cut with no sign
#      that anything was missing. It trims with an explicit ellipsis now, and
#      the whole line stays readable through `focus_text()`.
#
#   C. A TITLE THAT PAINTED PAST ITS BOX. A Label draws its whole text even
#      when that is wider than its box, and the tracker sits in the top-right
#      column, so a long quest name ran past the panel and off the frame edge.
#      The title trims with an ellipsis now, and the full name is still in the
#      data.
#
# WHAT THIS FILE CANNOT BUILD, AND WHY THAT IS STATED: a `--script` run cannot
# instantiate the minimap. Its preloads (the pin classes under `core/world`)
# name the `PlayerManager` autoload, so the script fails to compile outside a
# booted tree. The minimap's own legs are therefore SOURCE LAWS here, and the
# live surface (labels built, plaque painted) is `test_minimap_live`. The
# tracker half is a real node: quest_ui.gd compiles in script mode.
#
# The 800x450 rect law is asked here as a guard, not a new claim:
# `HudLayout.solve` already keeps the column inside the viewport (its own gate
# is test_quest_tracker), and this file asks it at BOTH window classes so a
# future change cannot pass by moving the readout out of frame.
#
# Run:
#   godot --headless --path game --script res://tests/test_hud_edges.gd
# Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const TRACKER_SCRIPT := "res://ui/components/quest_ui.gd"
const MINIMAP_SCRIPT := "res://ui/components/minimap.gd"
const INTEGRATOR_SCRIPT := "res://ui/hud/hud_integrator.gd"
const ZoneLabels = preload("res://core/world/zone_label_law.gd")
## QuestUI.Mode.TRACKER. The mode is read by `_ready`, so it is set BEFORE the
## node enters the tree (the scene sets it the same way).
const TRACKER_MODE := 1
## The tracker's authored box in the scene: offsets -340..-10 on the 1280x720
## canvas, y 12..310. Both numbers are the scene's; the law only moves them.
const TRACKER_BOX := Vector2(330.0, 298.0)
const SMALL := Vector2(800, 450)
const WIDE := Vector2(1280, 720)
## A quest name longer than any authored one. It is over the tracker's inner
## width on purpose: the leg is worthless if the title would fit.
const LONG_TITLE := "The Awakening of the Concord Vanguard: Chapter Two"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _test_tracker_title()
	_test_column_rects()
	_test_zone_law()
	_test_minimap_source()
	_test_no_invented_place()
	print("HUD_EDGES: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _source(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


## Comments explain the OLD defect, so a source law that greps for a retired
## word must not read them (the same trap test_ui_service_calls documents).
func _code_only(source: String) -> String:
	var out := ""
	for line in source.split("\n"):
		var hash: int = line.find("#")
		out += (line if hash < 0 else line.substr(0, hash)) + "\n"
	return out


func _tracker() -> Node:
	var script: GDScript = load(TRACKER_SCRIPT)
	if script == null:
		return null
	var tracker: Node = script.new()
	tracker.mode = TRACKER_MODE
	root.add_child(tracker)
	await process_frame
	await process_frame
	return tracker


## What the glyphs need, measured with the font the label would draw with. A
## bare `--script` tree has no UI theme applied, so the engine's fallback font
## stands in -- the same glyph set, the same question.
func _drawn_width(label: Label, text: String) -> float:
	var font: Font = label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	if font == null:
		return 0.0
	var font_size: int = label.get_theme_font_size("font_size")
	if font_size <= 0:
		font_size = ThemeDB.fallback_font_size
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


# --- C. the tracker's title -------------------------------------------------
func _test_tracker_title() -> void:
	var tracker = await _tracker()
	_check(tracker != null and tracker.has_method("get_panel") and tracker.get_panel() != null,
		"tracker -- a tracker-mode readout builds its own panel")
	if tracker == null or tracker.get_panel() == null:
		return
	tracker.size = TRACKER_BOX
	await process_frame
	await process_frame
	var title: Label = tracker.get("_tracker_title")
	_check(title != null, "tracker -- the title label exists")
	if title == null:
		return
	title.text = LONG_TITLE
	await process_frame
	var box: float = tracker.get_panel().get_global_rect().size.x
	var wanted: float = _drawn_width(title, LONG_TITLE)
	# The control that makes the defect worth a law: the title needs more room
	# than the box it is drawn in, and a Label does not clip itself.
	_check(wanted > box,
		"tracker -- the long title really needs more room than its box (title %.1f px > box %.1f px)"
			% [wanted, box])
	_check(title.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING,
		"tracker -- a title wider than its box trims with a marker, never a cut word (overrun %d)"
			% int(title.text_overrun_behavior))
	# The DATA keeps the whole name: the law is about the DRAWN row, not the
	# quest's own words.
	_check(title.text == LONG_TITLE,
		"tracker -- the full quest name is still in the label for a reader who asks")
	# The build's own words are whole (an empty hero is named, not truncated).
	var view: Dictionary = tracker.tracker_view("")
	_check(str(view.get("title", "")) == "Quests" and str(view.get("body", "")) != "",
		"tracker -- the no-hero readout says what it is ('%s' / '%s')"
			% [str(view.get("title", "")), str(view.get("body", ""))])
	tracker.queue_free()
	await process_frame


# --- the 800x450 / 1280x720 column guard ------------------------------------
func _test_column_rects() -> void:
	for size in [SMALL, WIDE]:
		var vp: Vector2 = size
		var right: float = vp.x - 10.0
		var minimap := Rect2(Vector2(right - 190.0, 12.0), Vector2(190.0, 276.0))
		var tracker := Rect2(Vector2(right - TRACKER_BOX.x, 12.0), TRACKER_BOX)
		var buff := Rect2(Vector2(400.0, 82.0), Vector2(180.0, 60.0))
		var target := Rect2(Vector2(vp.x / 2.0 - 90.0, 40.0), Vector2(180.0, 80.0))
		var solved: Dictionary = HudLayout.solve(vp, minimap, tracker, buff, target, true)
		var track: Rect2 = solved["tracker"]
		var disk: Rect2 = solved["minimap"]
		_check(HudLayout.inside(track, vp) and HudLayout.inside(disk, vp),
			"column -- at %dx%d the tracker and the disk both sit inside the frame (tracker %s, disk %s)"
				% [int(vp.x), int(vp.y), str(track), str(disk)])
		_check(not track.intersects(disk),
			"column -- at %dx%d the tracker does not cover the disk"
				% [int(vp.x), int(vp.y)])


# --- A. one zone, one resolver ---------------------------------------------
func _test_zone_law() -> void:
	_check(ZoneLabels.text("zone_starter_plains", "Starter Plains") == "Starter Plains",
		"zone law -- the catalog's own display name wins")
	_check(ZoneLabels.text("zone_starter_plains") == "Starter Plains",
		"zone law -- a bare id still reads as its place ('%s')" % ZoneLabels.text("zone_starter_plains"))
	# The two rules now agree, which is the whole fix: the door that builds a
	# display name and the door that holds only an id cannot disagree.
	_check(ZoneLabels.text("zone_starter_plains", "Starter Plains") == ZoneLabels.text("zone_starter_plains"),
		"zone law -- a display name and a bare id resolve to ONE string")
	_check(ZoneLabels.text("") == ZoneLabels.NO_ZONE_TEXT,
		"zone law -- no zone says '%s', never an invented place" % ZoneLabels.NO_ZONE_TEXT)
	_check(ZoneLabels.text("zone_dark_highlands") == "Dark Highlands",
		"zone law -- a second id reads as its own place ('%s')" % ZoneLabels.text("zone_dark_highlands"))


# --- B. the minimap's rows (source laws; see the header) -------------------
func _test_minimap_source() -> void:
	var source := _source(MINIMAP_SCRIPT)
	_check(not source.is_empty(), "minimap -- the script reads")
	if source.is_empty():
		return
	var trims: int = source.count("text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS")
	_check(trims >= 2,
		"minimap -- both plaque rows trim with an ellipsis, never from one end or both (found %d)" % trims)
	# `clip_text` on a CENTERED label cuts from both ends (`TARTER PLAIN`), and
	# on a left one it cuts a word with no marker. Neither row may use it.
	_check(not source.contains("clip_text = true"),
		"minimap -- no plaque row clips its own text")
	_check(source.contains("func set_zone_id(") and source.contains("ZoneLabels.text("),
		"minimap -- the zone row takes an ID and resolves it through the one law")
	_check(source.contains("func focus_text()") and source.contains("_focus_full"),
		"minimap -- the whole focus line stays readable beside the drawn one")


# --- the fabricated place name is gone --------------------------------------
func _test_no_invented_place() -> void:
	var source := _source(INTEGRATOR_SCRIPT)
	_check(not source.is_empty(), "integrator -- the script reads")
	if source.is_empty():
		return
	var code := _code_only(source)
	_check(not code.contains("Meadowhaven"),
		"integrator -- no HUD door invents a place name when no zone resolves")
	_check(code.contains("set_zone_id"),
		"integrator -- the zone row is fed an ID, so the minimap owns the words")
