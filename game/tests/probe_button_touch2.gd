## Temporary probe: does a Button answer a raw ScreenTouch with emulation off?
extends SceneTree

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
	Input.emulate_mouse_from_touch = false
	Input.emulate_touch_from_mouse = false

	var btn := Button.new()
	btn.position = Vector2(200, 200)
	btn.size = Vector2(160, 48)
	var hits := [0]
	btn.pressed.connect(func() -> void: hits[0] += 1)
	root.add_child(btn)
	await process_frame

	var at := Vector2(280, 224)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = at
	root.push_input(press)
	await process_frame
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = at
	root.push_input(up)
	await process_frame
	print("PROBE button pressed by raw touch (emulation off)=", hits[0])
	var by_touch_push := int(hits[0])

	hits[0] = 0
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await process_frame
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await process_frame
	print("PROBE button pressed by raw touch via Input=", hits[0])
	var by_touch_input := int(hits[0])

	hits[0] = 0
	var mp := InputEventMouseButton.new()
	mp.button_index = MOUSE_BUTTON_LEFT
	mp.pressed = true
	mp.position = at
	mp.global_position = at
	root.push_input(mp)
	var mu := InputEventMouseButton.new()
	mu.button_index = MOUSE_BUTTON_LEFT
	mu.pressed = false
	mu.position = at
	mu.global_position = at
	root.push_input(mu)
	await process_frame
	print("PROBE button pressed by mouse=", hits[0])
	var by_mouse := int(hits[0])
	_check("a raw ScreenTouch press reaches a Button", by_touch_push == 1, "presses=%d" % by_touch_push)
	_check("a ScreenTouch through Input reaches a Button", by_touch_input == 1, "presses=%d" % by_touch_input)
	_check("a mouse press reaches a Button", by_mouse == 1, "presses=%d" % by_mouse)
	Receipts.finish(_passes, _fails, "probe_button_touch2")
