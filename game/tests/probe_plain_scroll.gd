## Temporary probe: does a plain ScrollContainer drag-scroll with the mouse?
extends SceneTree

var _scroll

const Receipts = preload("res://tests/support/test_receipts.gd")
var _passes: int = 0
var _fails: int = 0


## A census is only useful if it says whether what it counted is right, so
## every probe here asserts the invariant it measures and exits non-zero when
## it does not hold. `Receipts.finish` also refuses a run with zero checks.
func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	root.size = Vector2i(1280, 720)
	var body := ScrollContainer.new()
	body.position = Vector2(200, 100)
	body.size = Vector2(300, 200)
	root.add_child(body)
	var content := VBoxContainer.new()
	for i in range(60):
		var l := Label.new()
		l.text = "row %d" % i
		l.custom_minimum_size.y = 20
		content.add_child(l)
	body.add_child(content)
	_scroll = body
	await process_frame
	await process_frame
	var bar: VScrollBar = body.get_v_scroll_bar()
	bar.value = 500.0
	print("PROBE plain ScrollContainer start=%.0f" % bar.value)
	var start := Vector2(350, 250)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = start
	press.global_position = start
	root.push_input(press)
	for i in range(4):
		var m := InputEventMouseMotion.new()
		m.position = start + Vector2(0, -20 * (i + 1))
		m.global_position = m.position
		m.relative = Vector2(0, -20)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(m)
		await process_frame
	print("PROBE plain ScrollContainer after mouse drag=%.0f" % bar.value)
	# This is WHY drag_scroll.gd exists: the stock container ignores a mouse
	# drag, so a UI that relies on it silently cannot be scrolled.
	_check("a plain ScrollContainer ignores a mouse drag", is_equal_approx(bar.value, 500.0),
		"before=500 after=%.0f" % bar.value)
	Receipts.finish(_passes, _fails, "probe_plain_scroll")
