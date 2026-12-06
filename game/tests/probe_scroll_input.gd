## Temporary probe: how does a scroll body react to mouse vs touch events,
## with the project's current pointing emulation settings?
extends SceneTree

const DRAG_SCROLL := preload("res://ui/components/drag_scroll.gd")
const PointerLaw = preload("res://core/input/pointer_law.gd")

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

var _scroll
var _origin := Vector2(200, 100)


func _init() -> void:
	call_deferred("_go")


func _build() -> void:
	var body := DRAG_SCROLL.new()
	body.position = _origin
	body.size = Vector2(300, 200)
	root.add_child(body)
	var content := VBoxContainer.new()
	for i in range(60):
		var l := Label.new()
		l.text = "row %d" % i
		l.custom_minimum_size.y = 20
		content.add_child(l)
	body.set_content(content)
	body.gui_input.connect(func(e: InputEvent) -> void:
		print("    gui ev %s device=%d ghost=%s scroll=%.0f" % [e.get_class(), e.device, str(PointerLaw.is_ghost(e)), body.scroll_vertical]))
	_scroll = body


func _teardown() -> void:
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.free()
	_scroll = null


func _go() -> void:
	root.size = Vector2i(1280, 720)
	print("PROBE viewport=", root.size)
	print("PROBE emulate_touch_from_mouse=", Input.emulate_touch_from_mouse)
	print("PROBE emulate_mouse_from_touch=", Input.emulate_mouse_from_touch)

	var btn := Button.new()
	btn.position = Vector2(600, 400)
	btn.size = Vector2(100, 40)
	var hit := [false]
	btn.pressed.connect(func() -> void: hit[0] = true)
	root.add_child(btn)
	await process_frame
	_push_mouse_press(Vector2(650, 420))
	_push_mouse_release(Vector2(650, 420))
	print("PROBE button received click=", hit[0])
	btn.free()

	var mouse_on: float = await _run_case("mouse drag (emulation as configured)", true)
	Input.emulate_touch_from_mouse = false
	var mouse_off: float = await _run_case("mouse drag (touch-from-mouse OFF)", true)
	Input.emulate_touch_from_mouse = true
	var touch_raw: float = await _run_case("touch drag (raw push, no emulation)", false)
	var touch_on: float = await _run_case("touch drag (through Input, mouse-from-touch ON)", false, true)
	Input.emulate_mouse_from_touch = false
	var touch_off: float = await _run_case("touch drag (through Input, mouse-from-touch OFF)", false, true)
	Input.emulate_mouse_from_touch = true
	# A ghost must not drive the body: the same 80px as an emulated mouse
	# motion (device -1) must leave the scroll where it was.
	var ghost_end: float = await _run_case("ghost mouse motion (device -1)", true, false, true)
	# One law per drag path: an 80 px drag moves exactly 80 scroll units, and
	# the ghost path moves none. Five paths, six checks, measured not wished.
	_check("mouse drag scrolls 80 units", is_equal_approx(mouse_on, 580.0), "end=%.0f" % mouse_on)
	_check("mouse drag scrolls with touch-from-mouse off", is_equal_approx(mouse_off, 580.0), "end=%.0f" % mouse_off)
	_check("raw touch drag scrolls 80 units", is_equal_approx(touch_raw, 580.0), "end=%.0f" % touch_raw)
	_check("touch drag through Input scrolls (mouse-from-touch ON)", is_equal_approx(touch_on, 580.0), "end=%.0f" % touch_on)
	_check("touch drag through Input scrolls (mouse-from-touch OFF)", is_equal_approx(touch_off, 580.0), "end=%.0f" % touch_off)
	_check("a ghost (device -1) motion moves nothing", is_equal_approx(ghost_end, 500.0), "end=%.0f" % ghost_end)
	Receipts.finish(_passes, _fails, "probe_scroll_input")


func _push_mouse_press(at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = at
	e.global_position = at
	root.push_input(e)


func _push_mouse_release(at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = at
	e.global_position = at
	root.push_input(e)


func _run_case(label: String, use_mouse: bool, via_input := false, ghost := false) -> float:
	_teardown()
	_build()
	await process_frame
	await process_frame
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	bar.value = 500.0
	print("PROBE [%s] start value=%.0f max=%.0f" % [label, bar.value, bar.max_value])
	var start := _origin + Vector2(150, 150)

	if use_mouse:
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = start
		press.global_position = start
		if ghost:
			press.device = InputEvent.DEVICE_ID_EMULATION
		root.push_input(press)
		for i in range(4):
			var m := InputEventMouseMotion.new()
			m.position = start + Vector2(0, -20 * (i + 1))
			m.global_position = m.position
			m.relative = Vector2(0, -20)
			m.button_mask = MOUSE_BUTTON_MASK_LEFT
			if ghost:
				m.device = InputEvent.DEVICE_ID_EMULATION
			root.push_input(m)
			await process_frame
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = start + Vector2(0, -80)
		up.global_position = up.position
		if ghost:
			up.device = InputEvent.DEVICE_ID_EMULATION
		root.push_input(up)
	else:
		var press := InputEventScreenTouch.new()
		press.pressed = true
		press.position = start
		_send(press, via_input)
		for i in range(4):
			var d := InputEventScreenDrag.new()
			d.position = start + Vector2(0, -20 * (i + 1))
			d.relative = Vector2(0, -20)
			d.index = 0
			_send(d, via_input)
			await process_frame
		var up := InputEventScreenTouch.new()
		up.pressed = false
		up.position = start + Vector2(0, -80)
		_send(up, via_input)
	await process_frame
	print("PROBE [%s] end value=%.0f (an 80px drag = 80 scroll units)" % [label, bar.value])
	return bar.value


func _send(event: InputEvent, via_input: bool) -> void:
	if via_input:
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	else:
		root.push_input(event)
