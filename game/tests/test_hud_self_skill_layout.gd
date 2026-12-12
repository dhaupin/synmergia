## test_hud_self_skill_layout - the two HUD surfaces round 61 added sit where
## they claim to sit, at two canvas widths.
##
## Round 61 shipped a self frame (health/mana/experience of the local body) and
## an always-on skill bar, and read no frame that round. A pixel pass at
## 800x450 found three layout defects that no state probe could see:
##
##   * the skill bar's Control had a ZERO-WIDTH rect at the centre anchor, so a
##     plain Control (which does not take its child's minimum size) let the
##     panel overflow to the RIGHT of the screen centre -- the bar began at the
##     centre and ran to within 61 px of the window edge;
##   * the experience row hid its readout, and a hidden child is dropped from an
##     HBoxContainer's layout, so the XP bar was 70 px wider than the two bars
##     above it;
##   * a 34 px caption column could not hold "Experience", so that bar started
##     13 px right of the Health and Mana bars.
##
## This gate pins all three as RECTS, not as pixels: the three rows share one
## rect, the bar is centred and its panel never outgrows it. The pixel receipt
## is a PNG from `scripts/play_native.sh`.
extends SceneTree

const CANVAS := Vector2(1280.0, 720.0)
const NARROW := Vector2(800.0, 450.0)
const SLOT_W := 64.0
const GAP := 4.0
const PAD_XS := 4.0

var _passed := 0
var _failed := 0


class FakeSkill:
	extends RefCounted
	var skill_id := ""
	var skill_name := ""

	func _init(id: String, display: String) -> void:
		skill_id = id
		skill_name = display


func _init() -> void:
	await _test_self_frame_rows_align()
	await _test_skill_bar_is_centred(CANVAS, "1280x720 canvas")
	await _test_skill_bar_is_centred(NARROW, "800x450 canvas")
	print("test_hud_self_skill_layout: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## A parent Control at the canvas size: the widgets anchor to their parent, so
## a headless run gets the same rects the game computes.
func _stage(size: Vector2) -> Control:
	var parent := Control.new()
	parent.name = "Stage"
	parent.size = size
	root.add_child(parent)
	return parent


func _test_self_frame_rows_align() -> void:
	var stage := _stage(CANVAS)
	var script: Script = load("res://ui/hud/self_frame.gd")
	_check("self_frame.gd loads", script != null)
	if script == null:
		return
	var frame: Control = script.new()
	frame.name = "SelfFrame"
	stage.add_child(frame)
	# The frame hides itself with no local body, and a hidden Control's
	# containers never sort -- the first draft measured three 1 px bars and
	# "passed" for the wrong reason. A body in the `players` group makes it
	# visible, so the rects below are the ones a player sees.
	var body := Node.new()
	body.name = "FakeBody"
	body.add_to_group("players")
	stage.add_child(body)
	frame._refresh()
	await process_frame
	await process_frame
	_check("the frame shows while a body exists", frame.visible)

	var hp := frame.find_child("HPBar", true, false) as Control
	var mp := frame.find_child("MPBar", true, false) as Control
	var xp := frame.find_child("XPBar", true, false) as Control
	_check("the three bars exist", hp != null and mp != null and xp != null)
	if hp == null or mp == null or xp == null:
		stage.queue_free()
		return

	var rh: Rect2 = hp.get_global_rect()
	var rm: Rect2 = mp.get_global_rect()
	var rx: Rect2 = xp.get_global_rect()
	_check("health and mana share a rect", is_equal_approx(rh.position.x, rm.position.x)
		and is_equal_approx(rh.size.x, rm.size.x),
		"hp x %.1f w %.1f / mp x %.1f w %.1f" % [rh.position.x, rh.size.x, rm.position.x, rm.size.x])
	_check("experience shares the same rect", is_equal_approx(rx.position.x, rh.position.x)
		and is_equal_approx(rx.size.x, rh.size.x),
		"xp x %.1f w %.1f vs hp x %.1f w %.1f" % [rx.position.x, rx.size.x, rh.position.x, rh.size.x])
	_check("the bars have a real width", rh.size.x > 40.0, "hp w %.1f" % rh.size.x)

	# An EMPTY bar must read as a bar. The theme's ProgressBar background is
	# `surface.darkened(0.2)`, which measured (22,22,26) on a (20,20,25) panel:
	# the level-1 experience row looked like a caption with nothing beside it.
	var trough := xp.get_theme_stylebox("background")
	var flat := trough as StyleBoxFlat
	_check("the experience bar has a visible trough", flat != null,
		"StyleBoxFlat" if flat != null else str(trough))
	if flat != null:
		var bg: Color = UIStyles.COLORS.background_dark
		var delta: float = maxf(absf(flat.bg_color.r - bg.r),
			maxf(absf(flat.bg_color.g - bg.g), absf(flat.bg_color.b - bg.b)))
		_check("the trough separates from the panel background", delta >= 0.08,
			"delta %.3f" % delta)

	# The XP row keeps its readout COLUMN, so the bar does not grow into it: a
	# hidden child is dropped from an HBoxContainer's layout. Round 66 made the
	# value non-empty: a blank label read as a missing number beside Health and
	# Mana. A bare body has no experience key, so it shows the placeholder.
	var readout := xp.get_parent().find_child("Readout", false, false) as Label
	_check("the experience readout is present and not blank", readout != null
		and readout.visible and readout.text != "",
		"null" if readout == null else "visible=%s text=%s" % [readout.visible, readout.text])

	var frect: Rect2 = frame.get_global_rect()
	_check("the frame does not leave the canvas", frect.end.x <= CANVAS.x and frect.position.x >= 0.0,
		"x %.1f..%.1f" % [frect.position.x, frect.end.x])
	stage.queue_free()


func _test_skill_bar_is_centred(size: Vector2, label: String) -> void:
	var stage := _stage(size)
	var script: Script = load("res://ui/hud/skill_bar.gd")
	_check("[%s] skill_bar.gd loads" % label, script != null)
	if script == null:
		return
	var bar: Control = script.new()
	bar.name = "SkillBar"
	stage.add_child(bar)
	await process_frame

	var skills: Array = []
	for i in range(8):
		skills.append(FakeSkill.new("skill_%d" % i, "Skill %d" % i))
	bar._rebuild(skills)
	await process_frame
	await process_frame

	var ready_w: float = 8.0 * SLOT_W + 7.0 * GAP + PAD_XS * 2.0
	_check("[%s] the bar's rect is its content" % label,
		absf(bar.size.x - ready_w) <= 1.0,
		"w %.1f, want %.1f" % [bar.size.x, ready_w])

	var rect: Rect2 = bar.get_global_rect()
	var centre: float = rect.position.x + rect.size.x * 0.5
	_check("[%s] the bar is centred" % label,
		absf(centre - size.x * 0.5) <= 1.0,
		"centre %.1f, want %.1f" % [centre, size.x * 0.5])
	_check("[%s] the bar stays on the canvas" % label,
		rect.position.x >= 0.0 and rect.end.x <= size.x,
		"x %.1f..%.1f of %.0f" % [rect.position.x, rect.end.x, size.x])

	var panel := bar.get_node_or_null("Panel") as Control
	_check("[%s] the panel is the bar's own rect" % label,
		panel != null and is_equal_approx(panel.size.x, bar.size.x),
		"panel %s vs bar %.1f" % ["null" if panel == null else "%.1f" % panel.size.x, bar.size.x])

	var slots := bar.find_child("Slots", true, false) as Control
	var first := bar.find_child("SkillSlot_0", true, false) as Control
	var last := bar.find_child("SkillSlot_7", true, false) as Control
	_check("[%s] eight slots are laid out" % label, slots != null and first != null and last != null)
	if first != null and last != null:
		_check("[%s] the slots sit inside the panel" % label,
			first.get_global_rect().position.x >= rect.position.x
				and last.get_global_rect().end.x <= rect.end.x + 0.5,
			"slots %.1f..%.1f in %.1f..%.1f" % [first.get_global_rect().position.x,
				last.get_global_rect().end.x, rect.position.x, rect.end.x])
	stage.queue_free()
