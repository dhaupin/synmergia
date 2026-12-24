## WebInputBridge - Reads input from JS buffer when running in web browser
## Polls window.SynmergiaInput.drain() each frame and pushes events into
## Godot's input system.
##
## Event contract (mirrored by web/shared/input.js):
##   type 1 mouseDown  / 2 mouseUp  : x,y canvas coords, data = button
##             (0 left, 1 right, 2 middle)
##   type 3 mouseMove               : x,y canvas coords
##   type 4 wheel                   : data = 3 (up) / 4 (down); stateless,
##             no synthetic release is emitted
##   type 5 touchStart / 6 touchMove / 7 touchEnd
##                                  : x,y canvas coords, data = touch index
##   type 8 keyDown  / 9 keyUp      : x = JS keyCode, y = modifier bitmask
##             (1 shift, 2 ctrl, 4 alt), data = unicode char code (0 if none)
##   type 10 resize                 : x,y = new window size
##   type 11 gamepadButton          : x = device, y = button, data = pressed
##   type 12 gamepadAxis            : x = device, y = axis, data = int16 value
extends Node

var _poll_timer: float = 0.0
var _poll_interval: float = 0.016  # ~60fps
# Retained Godot-side for the bridge's lifetime: a create_callback
# result that is not held in a member gets collected, leaving a dead
# function object on window (typeof "function", invocation silently
# no-ops -- live-verified on wasm, R40).
var _a11y_dump_cb = null
# Retained agent hooks (same collection law as _a11y_dump_cb above).
var _agent_observe_cb = null
var _agent_act_cb = null
var _agent_events_cb = null
var _agent_see_cb = null
var _agent_revision_cb = null
var _agent_submit_cb = null
var _agent_poll_cb = null
var _agent_drop_cb = null
var _agent_perf_cb = null

func _ready() -> void:
	# Agent-only hook (prd-accessibility.md sec 8, F13 disposition):
	# window.__synA11yDump() forces an A11yService.dump() -- reachable
	# from the JS console by agents/probes, never a human hotkey (the
	# F13 keycode mapping below stays, forward-compatible, unconsumed).
	if OS.has_feature("web"):
		_a11y_dump_cb = JavaScriptBridge.create_callback(_js_a11y_dump)
		JavaScriptBridge.get_interface("window").__synA11yDump = _a11y_dump_cb
		_install_agent_hooks()

## window.SynmergiaAgent -- the web build's agent/companion door (parity
## with the TCP AgentDoor). A 2D companion helper on the same page calls
## these directly; a remote companion uses the HTTP door instead. Both
## reach the SAME AgentDriver verbs, so a browser agent plays by the real
## rules. observe/act/events/revision are synchronous; wait_for cannot park
## a thread in a page, so it polls revision() -- the cheap change mark
## (SPEC N40) -- and re-observes only when it moves, or on its heartbeat.
##
## MARSHALLING LAW (live-verified on wasm): a JavaScriptBridge.create_callback
## function RUNS when JS calls it, but (a) its RETURN VALUE does NOT cross back
## to JS -- every return type (int/String/Dictionary) arrives as null; and (b)
## a JS OBJECT argument arrives as an opaque JavaScriptObject, not a GDScript
## Dictionary (only primitives survive). So the hooks take a JSON STRING and
## publish their JSON result on a window global the JS facade reads back in the
## same turn (the callback runs synchronously). This is the same side-channel
## __synA11yDump already uses for window.__synA11yLast. A Dictionary that merely
## CONTAINS callbacks also does not survive the Variant->JS marshal (it landed
## as undefined), so the facade object itself is built in JS.
func _install_agent_hooks() -> void:
	var win = JavaScriptBridge.get_interface("window")
	_agent_observe_cb = JavaScriptBridge.create_callback(_js_agent_observe)
	_agent_act_cb = JavaScriptBridge.create_callback(_js_agent_act)
	_agent_events_cb = JavaScriptBridge.create_callback(_js_agent_events)
	_agent_see_cb = JavaScriptBridge.create_callback(_js_agent_see)
	_agent_revision_cb = JavaScriptBridge.create_callback(_js_agent_revision)
	_agent_submit_cb = JavaScriptBridge.create_callback(_js_agent_submit)
	_agent_poll_cb = JavaScriptBridge.create_callback(_js_agent_poll)
	_agent_drop_cb = JavaScriptBridge.create_callback(_js_agent_drop)
	_agent_perf_cb = JavaScriptBridge.create_callback(_js_agent_perf)
	win.__synAgentObserve = _agent_observe_cb
	win.__synAgentAct = _agent_act_cb
	win.__synAgentEvents = _agent_events_cb
	win.__synAgentSee = _agent_see_cb
	win.__synAgentRevision = _agent_revision_cb
	win.__synAgentSubmit = _agent_submit_cb
	win.__synAgentPoll = _agent_poll_cb
	win.__synAgentDrop = _agent_drop_cb
	win.__synAgentPerf = _agent_perf_cb
	JavaScriptBridge.eval(
		"window.__synAgentClear = function () { window.__synAgentResult = undefined; };" +
		"window.SynmergiaAgent = {" +
		"  observe: function () { window.__synAgentClear(); window.__synAgentObserve(); return window.__synAgentResult; }," +
		"  act: function (id, args) {" +
		"    var payload = (id && typeof id === 'object') ? id : { id: id, args: args || null };" +
		"    window.__synAgentClear();" +
		"    window.__synAgentAct(JSON.stringify(payload));" +
		"    return window.__synAgentResult; }," +
		"  submit: function (id, args) {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentSubmit(JSON.stringify({ id: id, args: args || null }));" +
		"    return window.__synAgentResult; }," +
		"  poll: function (rid) {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentPoll(JSON.stringify(rid));" +
		"    return window.__synAgentResult; }," +
		"  drop: function (rid) {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentDrop(JSON.stringify(rid));" +
		"    return window.__synAgentResult; }," +
		"  events: function (since) {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentEvents(JSON.stringify(since == null ? -1 : since));" +
		"    return window.__synAgentResult; }," +
		"  revision: function () {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentRevision();" +
		"    return window.__synAgentResult; }," +
		"  see: function (opts) {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentSee(JSON.stringify(opts || {}));" +
		"    return window.__synAgentResult; }," +
		"  perf: function () {" +
		"    window.__synAgentClear();" +
		"    window.__synAgentPerf();" +
		"    return window.__synAgentResult; }," +
		"};", true)

func _agent_driver() -> Node:
	return get_node_or_null("/root/AgentDriver")

## Publish a hook's JSON on window.__synAgentResult for the JS facade to read
## back in the same turn (a create_callback return value does not survive).
func _publish_agent_result(json: String) -> void:
	JavaScriptBridge.eval("window.__synAgentResult = %s;" % JSON.stringify(json), true)

## Decode a JSON string argument (a JS object does not marshal to a Dictionary).
func _json_arg(args: Array, fallback = null):
	if args.is_empty() or args[0] == null:
		return fallback
	var parsed = JSON.parse_string(String(args[0]))
	return parsed if parsed != null else fallback

func _js_agent_observe(_args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		# N21: a missing driver is an honest refusal, never an empty snapshot
		# that an agent would read as "in the world with nothing to do".
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	_publish_agent_result(JSON.stringify(d.observe()))

func _js_agent_act(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	var payload = _json_arg(args, {})
	# The wire body is {id, verb, value}; fold it through the SAME function the
	# HTTP door uses, so a set_value from the page is a value write and not an
	# activate. Accepts a bare id string and the legacy {id, args} shape.
	var body: Dictionary = {}
	if payload is String:
		body = {"id": String(payload)}
	elif payload is Dictionary:
		body = payload
	var folded: Dictionary = AgentDriver.fold_act_body(body)
	var action_id: String = String(folded.get("id", ""))
	if action_id == "":
		_publish_agent_result('{"ok":false,"reason":"act needs an action id"}')
		return
	_publish_agent_result(JSON.stringify(d.act(action_id, folded.get("args", {}))))

## A verb that answers LATER than one frame (`walk_to`) parks its answer on the
## driver's request channel, which a synchronous `act` cannot wait for: the page
## would read `{"__parked": true}` and no arrival. The two calls the TCP door
## already makes are on the facade instead -- `submit(verb, payload)` answers an
## id, and `poll(id)` answers `{ok, pending, reply}`. That is how the browser
## client reaches the SAME one walk law a native rig reaches, instead of growing
## its own homing loop.
func _js_agent_submit(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	var payload = _json_arg(args, {})
	if not (payload is Dictionary):
		_publish_agent_result('{"ok":false,"reason":"submit needs {id, args}"}')
		return
	var verb: String = String(payload.get("id", "act"))
	var body = payload.get("args", {})
	if not (body is Dictionary):
		body = {}
	var rid: int = d.submit(verb, body)
	_publish_agent_result(JSON.stringify({"ok": true, "id": rid}))

## One read of a submitted request. `reply` is empty until it lands, so an
## "arrived" is never confused with "not answered yet".
func _js_agent_poll(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	var rid: int = int(_json_arg(args, -1))
	if rid < 0:
		_publish_agent_result('{"ok":false,"reason":"poll needs a request id"}')
		return
	var reply: Dictionary = d.poll(rid)
	_publish_agent_result(JSON.stringify({"ok": true, "pending": reply.is_empty(), "reply": reply}))

## Abandon a request the page stopped waiting for, so a late answer has nowhere
## to sit (the same `drop` the HTTP transport calls).
func _js_agent_drop(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	var rid: int = int(_json_arg(args, -1))
	if rid < 0:
		_publish_agent_result('{"ok":false,"reason":"drop needs a request id"}')
		return
	d.drop(rid)
	_publish_agent_result('{"ok":true}')

func _js_agent_events(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		# events() is a BARE ARRAY in both transports (an object would
		# make a consumer's for...of throw). Door-down is signalled by
		# observe(), which refuses honestly.
		_publish_agent_result("[]")
		return
	_publish_agent_result(JSON.stringify(d.events_reply(int(_json_arg(args, -1)))))

## The CHEAP change mark (SPEC N40): one integer, so a page's wait_for can
## poll this instead of rebuilding the whole snapshot every 25 ms. The page
## re-observes when it moves, and on its heartbeat either way -- a value that
## drifts without an event still lands, one heartbeat later.
func _js_agent_revision(_args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		# A door that is down is a mark that does not move; observe() is where
		# the refusal is spoken, so the wait's answer stays an honest one.
		_publish_agent_result('{"rev":0}')
		return
	_publish_agent_result('{"rev":%d}' % d.revision())

## The receipt, in-page: the page's renderer is REAL (WebGL2), so this is where
## draw_calls / primitives / video_mem are meaningful -- a headless host runs the
## dummy driver and reports 0 for all three. Same table as the HTTP door's
## /health (`PerfReceipt.block`), never a second copy.
func _js_agent_perf(_args: Array) -> void:
	_publish_agent_result(JSON.stringify(PerfReceipt.block()))

## The eyes, in-page: the descriptor carries the PNG as base64 (a virtual
## file cannot be fetched back), so the page has pixels without a door.
func _js_agent_see(args: Array) -> void:
	var d := _agent_driver()
	if d == null:
		_publish_agent_result('{"ok":false,"reason":"driver missing"}')
		return
	var opts = _json_arg(args, {})
	if not (opts is Dictionary):
		opts = {}
	opts["inline"] = true
	_publish_agent_result(JSON.stringify(d._verb_see(opts)))


func _js_a11y_dump(args: Array) -> void:
	A11yService.dump()
	# The print bridge can swallow or indefinitely delay lines issued
	# from inside a JS callback (live-verified on wasm: forced dumps
	# never surfaced through console while frame-context auto-dumps
	# did), so also hand the snapshot to JS directly -- agents read
	# window.__synA11yLast in the same JS turn they called the hook.
	var snap: Array = A11yService.snapshot()
	var parts: PackedStringArray = []
	for entry in snap:
		parts.append(JSON.stringify(entry))
	JavaScriptBridge.eval("window.__synA11yLast = [%s];" % ",".join(parts), true)

func _process(delta: float) -> void:
	if not OS.has_feature("web"):
		return
	_poll_timer += delta
	if _poll_timer < _poll_interval:
		return
	_poll_timer = 0.0
	_poll_js_buffer()

func _poll_js_buffer() -> void:
	var events = JavaScriptBridge.eval("window.SynmergiaInput.drain()", true)
	if not (events is Array) or events.is_empty():
		return
	for evt in events:
		if not (evt is Dictionary):
			continue
		var ev = _convert_event(evt)
		if ev:
			Input.parse_input_event(ev)

func _convert_event(evt: Dictionary) -> InputEvent:
	var type: int = int(evt.get("type", -1))
	var x: int = int(evt.get("x", 0))
	var y: int = int(evt.get("y", 0))
	var data: int = int(evt.get("data", 0))

	match type:
		1:  # mouse down
			var e := InputEventMouseButton.new()
			e.button_index = _map_mouse_button(data)
			e.pressed = true
			e.position = Vector2(x, y)
			e.global_position = Vector2(x, y)
			return e
		2:  # mouse up
			var e := InputEventMouseButton.new()
			e.button_index = _map_mouse_button(data)
			# Wheel "buttons" are stateless impulses; a synthetic release
			# would double-fire zoom in the camera.
			if e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				return null
			e.pressed = false
			e.position = Vector2(x, y)
			e.global_position = Vector2(x, y)
			return e
		3:  # mouse move
			var e := InputEventMouseMotion.new()
			e.position = Vector2(x, y)
			e.global_position = Vector2(x, y)
			e.relative = Vector2.ZERO
			return e
		4:  # wheel (data 3 = up, 4 = down, per contract)
			var e := InputEventMouseButton.new()
			e.button_index = _map_mouse_button(data)
			e.pressed = true
			e.position = Vector2(x, y)
			e.global_position = Vector2(x, y)
			return e
		5:  # touch start
			var e := InputEventScreenTouch.new()
			e.index = data
			e.pressed = true
			e.position = Vector2(x, y)
			return e
		6:  # touch move
			var e := InputEventScreenDrag.new()
			e.index = data
			e.position = Vector2(x, y)
			e.relative = Vector2.ZERO
			return e
		7:  # touch end
			var e := InputEventScreenTouch.new()
			e.index = data
			e.pressed = false
			e.position = Vector2(x, y)
			return e
		8:  # key down
			return _make_key_event(x, y, data, true)
		9:  # key up
			return _make_key_event(x, y, data, false)
		10:  # resize
			var vp = get_viewport()
			if vp:
				vp.size = Vector2i(x, y)
			return null
		11:  # gamepad_button: x=device_index, y=button_index, data=pressed(1/0)
			var e := InputEventJoypadButton.new()
			e.device = x
			e.button_index = y
			e.pressed = bool(data)
			e.pressure = 1.0 if data else 0.0
			return e
		12:  # gamepad_axis: x=device_index, y=axis_index, data=value(-32768..32767)
			var e := InputEventJoypadMotion.new()
			e.device = x
			e.axis = y
			e.axis_value = data / 32767.0
			return e
	return null

## Build an InputEventKey from the JS key contract:
## x = JS keyCode, y = modifier bitmask (1 shift, 2 ctrl, 4 alt),
## data = unicode char code for printable keys (0 otherwise).
func _make_key_event(key_code: int, mods: int, unicode: int, pressed: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = _map_keycode(key_code)
	e.keycode = e.physical_keycode
	e.pressed = pressed
	e.shift_pressed = (mods & 1) != 0
	e.ctrl_pressed = (mods & 2) != 0
	e.alt_pressed = (mods & 4) != 0
	if unicode > 0:
		e.unicode = unicode
	return e

static func _map_mouse_button(button: int) -> int:
	match button:
		0: return MOUSE_BUTTON_LEFT
		1: return MOUSE_BUTTON_RIGHT
		2: return MOUSE_BUTTON_MIDDLE
		3: return MOUSE_BUTTON_WHEEL_UP
		4: return MOUSE_BUTTON_WHEEL_DOWN
		5: return MOUSE_BUTTON_WHEEL_LEFT
		6: return MOUSE_BUTTON_WHEEL_RIGHT
	return button

static func _map_keycode(keycode: int) -> int:
	# JS keyCode values mapped to Godot physical keycodes
	# Uses e.code where possible (keyCode is deprecated)
	match keycode:
		8: return KEY_BACKSPACE
		9: return KEY_TAB
		13: return KEY_ENTER
		16: return KEY_SHIFT
		17: return KEY_CTRL
		18: return KEY_ALT
		19: return KEY_PAUSE
		20: return KEY_CAPSLOCK
		27: return KEY_ESCAPE
		32: return KEY_SPACE
		33: return KEY_PAGEUP
		34: return KEY_PAGEDOWN
		35: return KEY_END
		36: return KEY_HOME
		37: return KEY_LEFT
		38: return KEY_UP
		39: return KEY_RIGHT
		40: return KEY_DOWN
		44: return KEY_PRINT
		45: return KEY_INSERT
		46: return KEY_DELETE
		48: return KEY_0
		49: return KEY_1
		50: return KEY_2
		51: return KEY_3
		52: return KEY_4
		53: return KEY_5
		54: return KEY_6
		55: return KEY_7
		56: return KEY_8
		57: return KEY_9
		65: return KEY_A
		66: return KEY_B
		67: return KEY_C
		68: return KEY_D
		69: return KEY_E
		70: return KEY_F
		71: return KEY_G
		72: return KEY_H
		73: return KEY_I
		74: return KEY_J
		75: return KEY_K
		76: return KEY_L
		77: return KEY_M
		78: return KEY_N
		79: return KEY_O
		80: return KEY_P
		81: return KEY_Q
		82: return KEY_R
		83: return KEY_S
		84: return KEY_T
		85: return KEY_U
		86: return KEY_V
		87: return KEY_W
		88: return KEY_X
		89: return KEY_Y
		90: return KEY_Z
		91: return KEY_META
		92: return KEY_META
		93: return KEY_MENU
		96: return KEY_KP_0
		97: return KEY_KP_1
		98: return KEY_KP_2
		99: return KEY_KP_3
		100: return KEY_KP_4
		101: return KEY_KP_5
		102: return KEY_KP_6
		103: return KEY_KP_7
		104: return KEY_KP_8
		105: return KEY_KP_9
		106: return KEY_KP_MULTIPLY
		107: return KEY_KP_ADD
		108: return KEY_KP_ENTER
		109: return KEY_KP_SUBTRACT
		110: return KEY_KP_PERIOD
		111: return KEY_KP_DIVIDE
		112: return KEY_F1
		113: return KEY_F2
		114: return KEY_F3
		115: return KEY_F4
		116: return KEY_F5
		117: return KEY_F6
		118: return KEY_F7
		119: return KEY_F8
		120: return KEY_F9
		121: return KEY_F10
		122: return KEY_F11
		123: return KEY_F12
		124: return KEY_F13
		125: return KEY_F14
		126: return KEY_F15
		127: return KEY_F16
		128: return KEY_F17
		129: return KEY_F18
		130: return KEY_F19
		131: return KEY_F20
		132: return KEY_F21
		133: return KEY_F22
		134: return KEY_F23
		135: return KEY_F24
		136: return KEY_F25
		137: return KEY_F26
		138: return KEY_F27
		139: return KEY_F28
		140: return KEY_F29
		141: return KEY_F30
		142: return KEY_F31
		143: return KEY_F32
		144: return KEY_NUMLOCK
		145: return KEY_SCROLLLOCK
		160: return KEY_SHIFT
		161: return KEY_SHIFT
		162: return KEY_CTRL
		163: return KEY_CTRL
		164: return KEY_ALT
		165: return KEY_ALT
	return KEY_UNKNOWN
