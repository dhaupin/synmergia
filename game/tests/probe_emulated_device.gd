## Temporary probe: does an emulated (touch->mouse) event carry a marker?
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
	Input.emulate_mouse_from_touch = true
	root.gui_embed_subwindows = true
	var log: Array = []
	var saw_emulated_mouse := [false]
	var saw_touch := [false]
	var saw_real_mouse := [false]
	root.connect("window_input", func(e: InputEvent) -> void:
		log.append("%s device=%d" % [e.get_class(), e.device])
		if e is InputEventScreenTouch or e is InputEventScreenDrag:
			saw_touch[0] = saw_touch[0] or e.device == 0
		elif e is InputEventMouseButton or e is InputEventMouseMotion:
			if e.device == InputEvent.DEVICE_ID_EMULATION:
				saw_emulated_mouse[0] = true
			else:
				saw_real_mouse[0] = true)

	var at := Vector2(400, 300)
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = at
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await process_frame
	var drag := InputEventScreenDrag.new()
	drag.position = at + Vector2(0, -10)
	drag.relative = Vector2(0, -10)
	Input.parse_input_event(drag)
	Input.flush_buffered_events()
	await process_frame
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = at + Vector2(0, -20)
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await process_frame

	var real := InputEventMouseButton.new()
	real.button_index = MOUSE_BUTTON_LEFT
	real.pressed = true
	real.position = at
	Input.parse_input_event(real)
	Input.flush_buffered_events()
	await process_frame

	for line in log:
		print("PROBE ", line)
	# The law InputManager leans on: a mouse event SYNTHESIZED from touch carries
	# DEVICE_ID_EMULATION (-1) and a real mouse does not, so an emulated click
	# can be dropped deterministically instead of racing a latch.
	_check("touch events report device 0", saw_touch[0])
	_check("a mouse event synthesized from touch carries DEVICE_ID_EMULATION",
		saw_emulated_mouse[0], "device=%d" % InputEvent.DEVICE_ID_EMULATION)
	_check("a real mouse event does NOT carry DEVICE_ID_EMULATION", saw_real_mouse[0])
	Receipts.finish(_passes, _fails, "probe_emulated_device")
