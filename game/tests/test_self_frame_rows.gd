## test_self_frame_rows - every row of the self frame shows a value, and an
## EMPTY row still reads as a bar.
##
## Round 65's rendered local frame read Health `100 / 100` and Mana `100 / 100`
## beside a BLANK Experience readout. The label was kept visible and empty on
## purpose, only so the row kept its 62 px column, but a blank label beside two
## numbers reads as a missing value, not as a decision. The law this gate pins:
##
##   * all three rows publish a non-empty value whenever the body has the
##     quantity;
##   * the experience value is the same shape as health (`12 / 140`), never
##     `0 / 0`, because a `0 / 0` reads as a full bar of nothing;
##   * a body with a total but no next-level threshold shows the total;
##   * a body with no experience at all shows the defined placeholder;
##   * an empty row is a SLOT: its trough carries the row's own hue and is
##     visible on the panel (round 67 read the 0 / 1000 Experience row as a
##     flat grey slab, 1.41:1, so it looked disabled).
extends SceneTree

const FRAME_SCRIPT := "res://ui/hud/self_frame.gd"
const STAGE := Vector2(1280.0, 720.0)

## The empty-bar law, as numbers. WCAG 1.4.11 asks 3.0 for a component
## boundary; 2.0 is the floor here because the trough sits INSIDE a panel that
## already carries a 3.33:1 border, and the old grey measured 1.41.
const SLOT_MIN_CONTRAST := 2.0
## A hued trough, not a grey one: the old grey measured 0.036 of chroma.
const SLOT_MIN_CHROMA := 0.10
## The trough must stay clear of its own fill, so a part-filled bar shows an edge.
const SLOT_MIN_STEP := 1.8
## A SLOT, not a dim fill (round 77). The old 0.45-mix gold slot carried 0.43 of
## chroma -- nearly the fill's 0.80 -- so a 0 / 1000 row read as a full bar. The
## slot may carry at most this much chroma, and at most this share of its fill's.
const SLOT_MAX_CHROMA := 0.24
const SLOT_MAX_FILL_CHROMA_SHARE := 0.40
## The fill must stand this far clear of its slot, so empty and full never look
## like the same bar at two brightnesses.
const SLOT_MIN_FILL_STEP := 2.6

var _passed := 0
var _failed := 0


## A body shaped like the shared PlayerBase fields `_refresh()` reads.
class FakeBody:
	extends Node
	var in_world := true
	var display_name := "Hero"
	var level := 3
	var max_health := 140
	var current_mana := 42
	var max_mana := 90
	var experience := 12
	var experience_to_next_level := 140

	func _init(seed_value: int = 0) -> void:
		if seed_value == 1:
			# A body with a total but no threshold.
			experience_to_next_level = 0
		elif seed_value == 2:
			# A brand-new body: nothing earned yet, a real threshold above it.
			level = 1
			experience = 0
			experience_to_next_level = 1000


func _init() -> void:
	await _test_all_rows_show_values()
	await _test_xp_without_threshold()
	await _test_xp_without_experience()
	await _test_empty_row_is_a_slot()
	await _test_empty_reads_empty()
	_test_the_law_can_fail()
	_test_the_slot_law_can_fail()
	print("test_self_frame_rows: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## A value a player can act on: not blank, and never the `0 / 0` that a missing
## maximum produces. This is the law, written once, so the negative control at
## the bottom tests the SAME predicate the rows are judged by.
func _value_is_honest(text: String) -> bool:
	return text.strip_edges() != "" and text != "0 / 0"


func _mount(body: Node) -> Control:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = STAGE
	root.add_child(stage)
	body.add_to_group("players")
	stage.add_child(body)
	var script: Script = load(FRAME_SCRIPT)
	_check("self_frame.gd loads", script != null)
	if script == null:
		return null
	var frame: Control = script.new()
	frame.name = "SelfFrame"
	stage.add_child(frame)
	frame._refresh()
	return frame


func _readout(frame: Control, row_name: String) -> String:
	var row := frame.find_child(row_name, true, false)
	if row == null:
		return ""
	var label := row.find_child("Readout", false, false) as Label
	return "" if label == null else label.text


func _row_texts(frame: Control) -> Array:
	return [_readout(frame, "HPBarRow"), _readout(frame, "MPBarRow"), _readout(frame, "XPBarRow")]


## The frame finds its body by the `players` group, and a `queue_free()`d node
## stays in the group until the deferred free runs. Detach it first, or the
## NEXT leg reads this one's numbers and passes for the wrong body.
func _unmount(frame: Control, body: Node) -> void:
	body.remove_from_group("players")
	var stage: Node = frame.get_parent()
	stage.queue_free()
	await process_frame


func _test_all_rows_show_values() -> void:
	var body := FakeBody.new()
	var frame := _mount(body)
	if frame == null:
		return
	await process_frame
	var texts: Array = _row_texts(frame)
	_check("health shows its pair", texts[0] == "0 / 140", str(texts[0]))
	_check("mana shows its pair", texts[1] == "42 / 90", str(texts[1]))
	_check("experience shows its pair", texts[2] == "12 / 140", str(texts[2]))
	for i in range(3):
		_check("row %d is not blank" % i, _value_is_honest(str(texts[i])), str(texts[i]))
	_check("all three rows read as the same shape",
		str(texts[0]).contains(" / ") and str(texts[1]).contains(" / ")
		and str(texts[2]).contains(" / "),
		"%s | %s | %s" % [texts[0], texts[1], texts[2]])
	await _unmount(frame, body)


func _test_xp_without_threshold() -> void:
	var body := FakeBody.new(1)
	var frame := _mount(body)
	if frame == null:
		return
	await process_frame
	var text: String = _readout(frame, "XPBarRow")
	_check("a body with no threshold still shows its total", text == "12 XP", text)
	_check("...and never `12 / 0`", not text.contains("/ 0"), text)
	_check("...and the value is honest", _value_is_honest(text), text)
	await _unmount(frame, body)


func _test_xp_without_experience() -> void:
	var bare := Node.new()
	bare.name = "BareBody"
	var frame := _mount(bare)
	if frame == null:
		return
	await process_frame
	var text: String = _readout(frame, "XPBarRow")
	_check("a body with no experience shows the placeholder",
		text == HudSelfFrame.XP_NO_DATA and text != "", text)
	_check("the placeholder is not blank", _value_is_honest(text), text)
	var health: String = _readout(frame, "HPBarRow")
	_check("health still shows a real pair beside it", health.contains(" / "), health)
	await _unmount(frame, bare)


## The predicate itself: an empty label and a `0 / 0` must BOTH fail, or the
## legs above would pass on a frame that shows nothing.
func _test_the_law_can_fail() -> void:
	_check("the law rejects a blank readout", not _value_is_honest(""), "\"\"")
	_check("the law rejects 0 / 0", not _value_is_honest("0 / 0"), "0 / 0")
	_check("the law accepts a real pair", _value_is_honest("12 / 140"), "12 / 140")


## --- the empty-row slot law -------------------------------------------------

## sRGB -> linear, so contrast is a real WCAG-style ratio and not a subtraction
## of byte values.
func _lin(c: float) -> float:
	return pow((c + 0.055) / 1.055, 2.4) if c > 0.04045 else c / 12.92


func _lum(col: Color) -> float:
	return 0.2126 * _lin(col.r) + 0.7152 * _lin(col.g) + 0.0722 * _lin(col.b)


func _contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


## How far a colour is from grey. A trough with none is a disabled-looking slab.
func _chroma(c: Color) -> float:
	return maxf(maxf(c.r, c.g), c.b) - minf(minf(c.r, c.g), c.b)


func _slot_is_legible(trough: Color, fill: Color, panel: Color) -> bool:
	if _chroma(trough) < SLOT_MIN_CHROMA:
		return false
	if _contrast(trough, panel) < SLOT_MIN_CONTRAST:
		return false
	if _contrast(fill, trough) < SLOT_MIN_STEP:
		return false
	return true


## The colour a bar is actually painted with, read off the mounted node, so the
## gate judges what the frame SET, not what it meant to set.
func _bar_colour(frame: Control, bar_name: String, key: String) -> Color:
	var bar := frame.find_child(bar_name, true, false) as Range
	if bar == null:
		return Color(0, 0, 0, 0)
	var box := bar.get_theme_stylebox(key)
	if box is StyleBoxFlat:
		return (box as StyleBoxFlat).bg_color
	return Color(0, 0, 0, 0)


## A level-1 body at 0 / 1000 experience: the row the round-67 frame showed as a
## grey slab. Its trough must carry the row's hue and be visible on the panel.
func _test_empty_row_is_a_slot() -> void:
	var body := FakeBody.new(2)
	var frame := _mount(body)
	if frame == null:
		return
	await process_frame
	var panel: Color = UIStyles.COLORS.background_dark
	var rows := [
		["HPBar", UIStyles.COLORS.error],
		["MPBar", UIStyles.COLORS.info],
		["XPBar", UIStyles.COLORS.accent_gold],
	]
	var troughs: Array = []
	for row in rows:
		var bar_name: String = str(row[0])
		var fill_token: Color = row[1]
		var trough := _bar_colour(frame, bar_name, "background")
		var fill := _bar_colour(frame, bar_name, "fill")
		troughs.append(trough)
		_check("%s paints its palette fill" % bar_name, fill.is_equal_approx(fill_token),
			str(fill))
		_check("%s trough is hued, not grey" % bar_name,
			_chroma(trough) >= SLOT_MIN_CHROMA, "chroma %.2f" % _chroma(trough))
		_check("%s trough is visible on the panel" % bar_name,
			_contrast(trough, panel) >= SLOT_MIN_CONTRAST,
			"%.2f:1" % _contrast(trough, panel))
		_check("%s trough stays clear of its fill" % bar_name,
			_contrast(fill, trough) >= SLOT_MIN_STEP, "%.2f:1" % _contrast(fill, trough))
		_check("%s empty row is a slot" % bar_name,
			_slot_is_legible(trough, fill, panel))
	_check("the three troughs are told apart",
		not troughs[0].is_equal_approx(troughs[1])
		and not troughs[1].is_equal_approx(troughs[2])
		and not troughs[0].is_equal_approx(troughs[2]))
	var text: String = _readout(frame, "XPBarRow")
	_check("a fresh body reads 0 / 1000", text == "0 / 1000", text)
	_check("...and that value is painted, not blank", _value_is_honest(text), text)
	_check("the frame's trough law is the one that was painted",
		_bar_colour(frame, "XPBar", "background").is_equal_approx(
			UIStyles.bar_trough(UIStyles.COLORS.accent_gold, panel)),
		str(_bar_colour(frame, "XPBar", "background")))
	await _unmount(frame, body)


## An EMPTY row must not read as a dim FILL -- the round-77 rendered frame read
## the 0 / 1000 Experience row as a filled bar of muted gold.
func _test_empty_reads_empty() -> void:
	var body := FakeBody.new(2)
	var frame := _mount(body)
	if frame == null:
		return
	await process_frame
	var panel: Color = UIStyles.COLORS.background_dark
	var rows := [
		["HPBar", UIStyles.COLORS.error],
		["MPBar", UIStyles.COLORS.info],
		["XPBar", UIStyles.COLORS.accent_gold],
	]
	for row in rows:
		var bar_name: String = str(row[0])
		var fill_token: Color = row[1]
		var trough := _bar_colour(frame, bar_name, "background")
		var fill := _bar_colour(frame, bar_name, "fill")
		_check("%s slot is a slot, not a dim fill" % bar_name,
			_chroma(trough) <= SLOT_MAX_CHROMA, "chroma %.2f" % _chroma(trough))
		_check("%s slot carries a fraction of its fill's chroma" % bar_name,
			_chroma(trough) <= _chroma(fill) * SLOT_MAX_FILL_CHROMA_SHARE,
			"%.2f of %.2f" % [_chroma(trough), _chroma(fill)])
		_check("%s fill stands clear of its own slot" % bar_name,
			_contrast(fill, trough) >= SLOT_MIN_FILL_STEP,
			"%.2f:1" % _contrast(fill, trough))
		_check("%s slot stays visible on the panel" % bar_name,
			_contrast(trough, panel) >= SLOT_MIN_CONTRAST,
			"%.2f:1" % _contrast(trough, panel))
	var xp := frame.find_child("XPBar", true, false) as Range
	var empty_detail := "no bar"
	if xp != null:
		empty_detail = "%s / %s" % [xp.value, xp.max_value]
	_check("an empty row paints no fill at all",
		xp != null and xp.value == 0.0 and xp.max_value == 1000.0, empty_detail)
	# A part-filled row: the fill covers half the track and the slot is unchanged.
	body.experience = 500
	frame._refresh()
	await process_frame
	var half := frame.find_child("XPBar", true, false) as Range
	var half_trough := _bar_colour(frame, "XPBar", "background")
	var half_detail := "no bar"
	if half != null:
		half_detail = "%s / %s" % [half.value, half.max_value]
	_check("a half-filled row is half a bar",
		half != null and is_equal_approx(half.value / half.max_value, 0.5), half_detail)
	_check("...and its slot does not move with the value",
		half_trough.is_equal_approx(_bar_colour(frame, "XPBar", "background"))
		and half_trough.is_equal_approx(UIStyles.bar_trough(UIStyles.COLORS.accent_gold, panel)),
		str(half_trough))
	await _unmount(frame, body)


## The slot law must FAIL the shapes this round replaced, or the legs above
## would pass on any dark box.
func _test_the_slot_law_can_fail() -> void:
	var panel: Color = UIStyles.COLORS.background_dark
	var gold: Color = UIStyles.COLORS.accent_gold
	var old_grey: Color = UIStyles.COLORS.border.darkened(0.55)
	_check("the old grey trough fails the slot law", not _slot_is_legible(old_grey, gold, panel),
		"%s, chroma %.2f, %.2f:1" % [str(old_grey), _chroma(old_grey), _contrast(old_grey, panel)])
	_check("a trough equal to the panel fails", not _slot_is_legible(panel, gold, panel))
	_check("a trough equal to its fill fails", not _slot_is_legible(gold, gold, panel))
	_check("a hued but near-black trough fails on contrast",
		not _slot_is_legible(gold.darkened(0.92), gold, panel),
		"%.2f:1" % _contrast(gold.darkened(0.92), panel))
	# The round-77 defect itself: the old 0.45-mix gold slot read as a dim fill.
	var old_slot: Color = gold.lerp(panel, 0.45)
	_check("the old dim-fill slot fails the slot bound",
		_chroma(old_slot) > SLOT_MAX_CHROMA,
		"chroma %.2f of the fill's %.2f" % [_chroma(old_slot), _chroma(gold)])

	_check("the real trough law passes for all three rows",
		_slot_is_legible(UIStyles.bar_trough(UIStyles.COLORS.error, panel),
			UIStyles.COLORS.error, panel)
		and _slot_is_legible(UIStyles.bar_trough(UIStyles.COLORS.info, panel),
			UIStyles.COLORS.info, panel)
		and _slot_is_legible(UIStyles.bar_trough(gold, panel), gold, panel))
