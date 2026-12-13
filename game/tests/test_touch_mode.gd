## test_touch_mode - the mode follows the HARDWARE, and a touch player can send.
##
## Two defects this pins (round 100 audit, labs/TASKS.md section 2026-12-13a):
##
## 1. `touch_hud_capable()` was `touchscreen AND (web OR mobile)`, so a Windows
##    or Linux 2-in-1 with a real touchscreen was classed INCAPABLE: no stick,
##    no buttons, and the Settings toggle was the only way in. The capability
##    question is the hardware, so the OS half is gone.
##
## 2. The mode was "set once at boot, and only an explicit set or a pad changes
##    it". `_detect_input_type` swallowed EVERY mouse event while the mode was
##    TOUCH (that guard was meant for the ghost mouse Godot forges from a
##    finger), so a desktop that had once seen a touch could never go back to
##    its keyboard, and a 2-in-1 stayed on touch controls with a mouse in hand.
##    The ghost test is PointerLaw's (`device == DEVICE_ID_EMULATION`), so a
##    REAL event names the hardware and a ghost never does.
##
## 3. Chat had no send button on touch: Enter was the only way to send a line.
##    The dock's input row carries a `ChatSend` chip that calls the SAME door
##    Enter does.
##
## Run: godot --headless --path game --script res://tests/test_touch_mode.gd
extends SceneTree

## A spy that overrides the one send door, so the gate can see WHICH door the
## chip and the keyboard both reach, without needing a live chat service.
class SpyChat:
	extends "res://ui/components/chat_ui.gd"
	var seen: Array = []
	func _on_message_submitted(text: String) -> void:
		seen.append(text)

## The number of legs this gate prints. A missing method ABORTS `_run()` and
## the engine still exits 0, so `_pass == 0` is not enough to catch a script
## that died at the second check: measured on the round-99 tree, the run stopped
## after `InputManager autoload is live` (1 pass) and the runner printed PASS.
## A shortfall against this count is the red.
const MIN_CHECKS: int = 24

var _pass := 0
var _fail := 0
var _emits: Array = []


func _initialize() -> void:
	await _run()
	print("touch_mode: %d passed, %d failed" % [_pass, _fail])
	if _pass < MIN_CHECKS:
		print("FAIL: only %d of %d legs ran (the script aborted early -- read the log)" % [_pass, MIN_CHECKS])
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _im() -> Node:
	return root.get_node_or_null("InputManager")


## A real gesture: the device id is the hardware's own (>= 0). A ghost is the
## emulation's copy and carries DEVICE_ID_EMULATION (-1).
func _touch(pressed: bool = true, ghost: bool = false) -> InputEventScreenTouch:
	var ev := InputEventScreenTouch.new()
	ev.pressed = pressed
	ev.position = Vector2(120, 200)
	ev.device = InputEvent.DEVICE_ID_EMULATION if ghost else 1
	return ev


func _mouse_click(ghost: bool = false) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(140, 210)
	ev.device = InputEvent.DEVICE_ID_EMULATION if ghost else 1
	return ev


func _run() -> void:
	var im := _im()
	_check(im != null, "InputManager autoload is live")
	if im == null:
		return

	# -- A. the capability is the HARDWARE, not the OS ----------------------
	# A headless run reports no touchscreen, so the seam names the answer. On
	# HEAD the seam does not exist at all, and the AND answers false whatever
	# the probe says: that is this gate's red.
	im.set_touchscreen_probe_for_test(1)
	_check(bool(im.touch_hud_capable()),
		"a device with a touchscreen is capable, whatever OS it runs (was: touchscreen AND web/mobile)")
	_check(bool(im.touch_hud_gate().get("capable", false)),
		"the gate's own answer agrees with the capability")
	im.set_touchscreen_probe_for_test(0)
	_check(not bool(im.touch_hud_capable()),
		"and a device with NO touchscreen is still not capable (the negative control)")
	im.set_touchscreen_probe_for_test(1)

	# -- B. the mode follows real hardware, once per change ------------------
	OS.set_environment("SYN_TOUCH_HUD", "")
	im.set_input_mode(im.InputMode.KEYBOARD_MOUSE)
	_emits.clear()
	if not im.input_mode_changed.is_connected(_on_mode_changed):
		im.input_mode_changed.connect(_on_mode_changed)
	_check(int(im.get_input_mode()) == int(im.InputMode.KEYBOARD_MOUSE),
		"the mode starts where the gate put it (keyboard/mouse)")

	im._detect_input_type(_touch())
	_check(int(im.get_input_mode()) == int(im.InputMode.TOUCH),
		"a REAL finger switches the mode to TOUCH")
	_check(_emits.size() == 1,
		"and announces it exactly once (%d)" % _emits.size())

	im._detect_input_type(_touch())
	_check(int(im.get_input_mode()) == int(im.InputMode.TOUCH) and _emits.size() == 1,
		"a second finger in the same mode does not re-announce (%d emits)" % _emits.size())

	im._detect_input_type(_mouse_click(true))
	_check(int(im.get_input_mode()) == int(im.InputMode.TOUCH) and _emits.size() == 1,
		"a GHOST mouse (the emulation's copy of that finger) never changes the mode")

	im._detect_input_type(_mouse_click(false))
	_check(int(im.get_input_mode()) == int(im.InputMode.KEYBOARD_MOUSE),
		"a REAL mouse press switches the mode back to keyboard/mouse (HEAD: swallowed, stuck on TOUCH)")
	_check(_emits.size() == 2,
		"and that second switch is announced exactly once (%d emits total)" % _emits.size())

	im._detect_input_type(_touch(true, true))
	_check(int(im.get_input_mode()) == int(im.InputMode.KEYBOARD_MOUSE) and _emits.size() == 2,
		"a GHOST finger never drags a keyboard player onto the touch controls")

	# -- C. the override still wins -----------------------------------------
	im.set_touchscreen_probe_for_test(0)
	OS.set_environment("SYN_TOUCH_HUD", "1")
	_check(bool(im.should_mount_touch_hud()),
		"SYN_TOUCH_HUD=1 still mounts the controls on a device with no touchscreen")
	OS.set_environment("SYN_TOUCH_HUD", "0")
	_check(not bool(im.should_mount_touch_hud()),
		"and SYN_TOUCH_HUD=0 still refuses them on a capable one")
	OS.set_environment("SYN_TOUCH_HUD", "")
	im.set_touchscreen_probe_for_test(-1)

	# -- D. chat's send chip reaches the SAME door Enter does ----------------
	var spy = SpyChat.new()
	spy.name = "ChatSpy"
	root.add_child(spy)
	await process_frame
	await process_frame
	var chip: Button = spy.get("_send_chip")
	_check(chip != null and is_instance_valid(chip),
		"the chat dock builds a send chip (%s)" % ("ChatSend" if chip != null else "none"))
	if chip != null:
		_check(String(chip.name) == "ChatSend", "the chip is named ChatSend")
		_check(String(chip.text) == "Send", "the chip says Send")
		_check(chip.has_theme_stylebox_override("normal"),
			"the chip paints through the HUD chip factory (a stylebox of its own)")
		_check(String(chip.get("accessibility_name")).length() > 2,
			"the chip is named for a screen reader ('%s')" % String(chip.get("accessibility_name")))
		_check(chip.pressed.is_connected(Callable(spy, "_on_send_pressed")),
			"the chip's press is wired to the send door")
		var line_edit: LineEdit = spy.get("_chat_input")
		_check(line_edit != null, "the dock still holds its input line")
		if line_edit != null:
			line_edit.text = "hello from a finger"
			spy.call("_on_send_pressed")
			_check(spy.seen.size() == 1 and str(spy.seen[0]) == "hello from a finger",
				"the chip sends the typed line through the one door (%s)" % str(spy.seen))
			# The keyboard's own path is the same door: emitting the LineEdit's
			# submit must land in the SAME handler the chip called.
			line_edit.text = "hello from a key"
			line_edit.text_submitted.emit(line_edit.text)
			_check(spy.seen.size() == 2 and str(spy.seen[1]) == "hello from a key",
				"Enter reaches the same handler (%s)" % str(spy.seen))
			# A blank line is refused by the SHARED door, not by the chip. The spy
			# above records the call before the door decides, so this leg reads a
			# real panel: its dock must still be open after the press.
			var real = load("res://ui/components/chat_ui.gd").new()
			root.add_child(real)
			await process_frame
			real.call("expand_dock")
			await process_frame
			real.get("_chat_input").text = ""
			real.call("_on_send_pressed")
			_check(not bool(real.call("is_collapsed")),
				"an empty line sends nothing and does not fold the dock (the shared door refuses it)")
			real.queue_free()
			await process_frame
	spy.queue_free()
	await process_frame

	# -- E. a panel still stands the touch HUD down -------------------------
	# The round-88 law: a panel over the world hides the stick. A bare
	# `--script` boot may have no HUD mounted, so the leg proves the call is
	# safe either way and reads the HUD's own answer when one exists.
	var vj: Node = im.get("_virtual_joystick") if "_virtual_joystick" in im else null
	im.set_touch_hud_panels_open(true)
	if vj != null and is_instance_valid(vj):
		_check(bool(vj.get("_panels_open")),
			"a panel open stands the touch HUD down (its own flag)")
		im.set_touch_hud_panels_open(false)
		_check(not bool(vj.get("_panels_open")), "and closing the panel re-arms it")
	else:
		_check(not bool(im.touch_hud_gate().get("mounted", true)),
			"with no touch HUD mounted, the panel call is a silent no-op")


func _on_mode_changed(mode: int) -> void:
	_emits.append(mode)
