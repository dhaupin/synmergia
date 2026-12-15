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


## The shape the bar reads: the runtime Skill's own clock, plus an authored
## cooldown and the shared can_cast entry point.
class FakeCooldownSkill:
	extends RefCounted
	var skill_id := ""
	var skill_name := ""
	var cooldown := 0.0
	var remaining := 0.0

	func _init(id: String, display: String, authored: float, left: float) -> void:
		skill_id = id
		skill_name = display
		cooldown = authored
		remaining = left

	func get_cooldown_remaining() -> float:
		return remaining

	func can_cast(_caster) -> bool:
		return remaining <= 0.0


## A skill the body cannot cast right now (no mana, stunned, wrong level).
## Declared with its own fields so the test never leans on inner-class
## inheritance, which the parser resolves differently from a file-level type.
class FakeRefusedSkill:
	extends RefCounted
	var skill_id := "skill_delta"
	var skill_name := "Delta"
	var cooldown := 0.0
	var remaining := 0.0

	func _init(id: String, display: String, authored: float, left: float) -> void:
		skill_id = id
		skill_name = display
		cooldown = authored
		remaining = left

	func get_cooldown_remaining() -> float:
		return remaining

	func can_cast(_caster) -> bool:
		return false


## Round 71: the runtime Skill answers WHY in words (`cast_refusal`), and the
## slot must show that sentence rather than a generic one. The skill carries
## both methods, the way the real one does.
class FakeWordsSkill:
	extends RefCounted
	var skill_id := "skill_zeta"
	var skill_name := "Zeta"
	var cooldown := 0.0
	var remaining := 0.0
	var words := "Not enough mana (10 needed)."

	func _init(id: String, display: String, refusal: String) -> void:
		skill_id = id
		skill_name = display
		words = refusal

	func get_cooldown_remaining() -> float:
		return remaining

	func can_cast(_caster) -> bool:
		return words == ""

	func cast_refusal(_caster, _target = null) -> String:
		return words


func _init() -> void:
	await _test_self_frame_rows_align()
	await _test_skill_bar_is_centred(CANVAS, "1280x720 canvas")
	await _test_skill_bar_is_centred(NARROW, "800x450 canvas")
	await _test_skill_cooldown_readout()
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


## Round 69: a pressed skill showed nothing about its cooldown. The state lives
## on the skill (`get_cooldown_remaining`), so the bar must read it every tick
## and say which of the three states the slot is in -- ready, cooling, refused.
func _test_skill_cooldown_readout() -> void:
	var stage := _stage(CANVAS)
	var body := Node.new()
	body.name = "FakeBody"
	body.add_to_group("players")
	stage.add_child(body)
	var script: Script = load("res://ui/hud/skill_bar.gd")
	_check("skill_bar.gd loads for the cooldown legs", script != null)
	if script == null:
		return
	var bar: Control = script.new()
	bar.name = "SkillBar"
	stage.add_child(bar)
	await process_frame

	var cooling := FakeCooldownSkill.new("skill_alpha", "Alpha", 5.0, 3.0)
	var ready := FakeCooldownSkill.new("skill_beta", "Beta", 5.0, 0.0)
	var instant := FakeCooldownSkill.new("skill_gamma", "Gamma", 0.0, 0.0)
	var refused := FakeRefusedSkill.new("skill_delta", "Delta", 4.0, 0.0)
	var bare := FakeSkill.new("skill_epsilon", "Epsilon")
	var worded := FakeWordsSkill.new("skill_zeta", "Zeta", "Not enough mana (10 needed).")
	bar._rebuild([cooling, ready, instant, refused, bare, worded])
	await process_frame
	bar._update_readouts(body)
	await process_frame

	var slot_cool := bar.find_child("SkillSlot_0", true, false) as Control
	var slot_ready := bar.find_child("SkillSlot_1", true, false) as Control
	var slot_instant := bar.find_child("SkillSlot_2", true, false) as Control
	var slot_refused := bar.find_child("SkillSlot_3", true, false) as Control
	var slot_bare := bar.find_child("SkillSlot_4", true, false) as Control
	var slot_worded := bar.find_child("SkillSlot_5", true, false) as Control
	_check("six slots are laid out for the cooldown legs", slot_cool != null
		and slot_ready != null and slot_instant != null and slot_refused != null
		and slot_bare != null and slot_worded != null)
	if slot_cool == null or slot_ready == null or slot_instant == null \
			or slot_refused == null or slot_bare == null or slot_worded == null:
		stage.queue_free()
		return

	# COOLING: a veil plus the seconds left.
	var veil := slot_cool.find_child("CooldownVeil", false, false) as Control
	var clock := slot_cool.find_child("CooldownTime", false, false) as Label
	_check("a cooling slot shows a veil", veil != null and veil.visible)
	_check("a cooling slot shows the seconds left", clock != null and clock.visible
		and clock.text == "3.0", "null" if clock == null else "text=%s" % clock.text)
	if veil != null:
		var alpha: float = veil.modulate.a
		_check("the veil is a partial dim, not a black box", alpha > 0.05 and alpha <= 0.65,
			"alpha %.2f" % alpha)
		var style := veil.get_theme_stylebox("panel") as StyleBoxFlat
		_check("the veil paints the palette's own dark", style != null
			and style.bg_color.is_equal_approx(UIStyles.COLORS.background_dark),
			"null" if style == null else str(style.bg_color))
		_check("the veil stays inside the slot", veil.get_global_rect().size.x
			<= slot_cool.get_global_rect().size.x + 0.5,
			"veil %.1f slot %.1f" % [veil.get_global_rect().size.x, slot_cool.get_global_rect().size.x])
	_check("the cooling description names the state", _desc(slot_cool).contains("Cooling"),
		_desc(slot_cool))
	_check("the description reads as sentences, not a stutter",
		not _desc(slot_cool).contains(".."), _desc(slot_cool))

	# READY: no veil, no clock, full brightness, and the words say so. A skill
	# with NO authored cooldown is ready too -- there is no ready flag to keep.
	for pair in [[slot_ready, "a ready skill"], [slot_instant, "a skill with no cooldown"],
			[slot_bare, "a skill with no cooldown clock at all"]]:
		var slot: Control = pair[0]
		var what: String = pair[1]
		var v := slot.find_child("CooldownVeil", false, false) as Control
		var t := slot.find_child("CooldownTime", false, false) as Control
		_check("%s shows no veil" % what, v != null and not v.visible)
		_check("%s shows no seconds" % what, t != null and not t.visible)
		_check("%s is not dimmed" % what, is_equal_approx(slot.modulate.a, 1.0),
			"alpha %.2f" % slot.modulate.a)
		_check("%s says Ready" % what, _desc(slot).contains("Ready"), _desc(slot))

	# REFUSED: no cooldown running, and can_cast says no. The chip dims and the
	# description says why it reads as unavailable -- not a second cooldown.
	_check("a refused slot is dimmed", slot_refused.modulate.a < 1.0,
		"alpha %.2f" % slot_refused.modulate.a)
	var refused_clock := slot_refused.find_child("CooldownTime", false, false) as Control
	_check("a refused slot shows no seconds", refused_clock != null and not refused_clock.visible)
	_check("the refusal is stated in words", _desc(slot_refused).contains("cannot cast"),
		_desc(slot_refused))

	# Round 71: a skill that answers WHY must be shown its own sentence, in the
	# row and in the tooltip, and the generic line must not appear beside it.
	_check("a refused slot shows the skill's own reason",
		_desc(slot_worded).contains("Not enough mana (10 needed)"), _desc(slot_worded))
	_check("the generic refusal is replaced, not appended",
		not _desc(slot_worded).contains("cannot cast"), _desc(slot_worded))
	_check("the tooltip carries the same reason",
		str(slot_worded.tooltip_text).contains("Not enough mana (10 needed)"),
		str(slot_worded.tooltip_text))
	_check("a ready slot's tooltip carries no refusal",
		not str(slot_ready.tooltip_text).contains("Not enough"), str(slot_ready.tooltip_text))
	# A skill whose words become empty is castable again: the bar must follow the
	# law, not remember the previous sentence.
	worded.words = ""
	bar._update_readouts(body)
	await process_frame
	_check("a skill that can cast again reads Ready", _desc(slot_worded).contains("Ready"),
		_desc(slot_worded))
	_check("its tooltip drops the old reason",
		not str(slot_worded.tooltip_text).contains("Not enough"), str(slot_worded.tooltip_text))
	worded.words = "Not enough mana (10 needed)."
	bar._update_readouts(body)

	# The clock is rounded UP, so a cooling slot never reads 0.0 while it still
	# refuses the cast, and the veil shrinks as it nears ready.
	cooling.remaining = 0.04
	bar._update_readouts(body)
	await process_frame
	var near_clock := slot_cool.find_child("CooldownTime", false, false) as Label
	_check("a nearly-done cooldown never reads 0.0", near_clock != null and near_clock.text != "0.0"
		and near_clock.text != "", "null" if near_clock == null else "text=%s" % near_clock.text)
	cooling.remaining = 1.0
	bar._update_readouts(body)
	var near_alpha: float = (slot_cool.find_child("CooldownVeil", false, false) as Control).modulate.a
	cooling.remaining = 4.0
	bar._update_readouts(body)
	var far_alpha: float = (slot_cool.find_child("CooldownVeil", false, false) as Control).modulate.a
	_check("the veil thins as the cooldown runs out", far_alpha > near_alpha,
		"1.0 s %.2f vs 4.0 s %.2f" % [near_alpha, far_alpha])

	# The poll speeds up ONLY while something is cooling: a 1 s cooldown must not
	# fall between two half-second polls, and an idle bar must not tick at 10 Hz.
	var timer := bar.get_node_or_null("SkillBarTimer") as Timer
	_check("the bar reads a cooling clock 10x faster", timer != null
		and is_equal_approx(timer.wait_time, 0.1), "null" if timer == null else "%.2f" % timer.wait_time)
	cooling.remaining = 0.0
	bar._update_readouts(body)
	_check("an idle bar returns to the half-second poll", timer != null
		and is_equal_approx(timer.wait_time, 0.5), "null" if timer == null else "%.2f" % timer.wait_time)
	stage.queue_free()


func _desc(slot: Control) -> String:
	if "accessibility_description" in slot:
		return str(slot.get("accessibility_description"))
	return ""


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
