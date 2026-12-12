## test_self_frame_rows - every row of the self frame shows a value.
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
##   * a body with no experience at all shows the defined placeholder.
extends SceneTree

const FRAME_SCRIPT := "res://ui/hud/self_frame.gd"
const STAGE := Vector2(1280.0, 720.0)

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


func _init() -> void:
	await _test_all_rows_show_values()
	await _test_xp_without_threshold()
	await _test_xp_without_experience()
	_test_the_law_can_fail()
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
