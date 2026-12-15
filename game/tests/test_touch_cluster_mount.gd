## test_touch_cluster_mount.gd - WHY a rig has no touch controls, and that the
## cluster works the moment the gate is open.
##
## The open item said "the touch cluster never mounts on the native rig, so a
## phone hand has no stick and no action pad". The cause is a GATE, not a broken
## mount: `InputManager.should_mount_touch_hud()` asks the HARDWARE
## (`touch_hud_capable()` -> `_has_touchscreen()`), the preference only narrows
## it among capable devices, and `SYN_TOUCH_HUD=1` (or the Settings toggle,
## which routes through `set_touch_ui_visible(true)`) is the named way in. The
## look rig is a desktop with a mouse, so the gate says no -- on purpose, and it
## says so in words (`touch_hud_gate()["reason"]`).
##
## What this gate pins, on the REAL autoloads:
##   A. THE ANSWER IS NAMED: the mount gate reports capable/override/mounted/
##      visible/reason, and its reason is a sentence, never an empty string.
##   B. A DESKTOP THAT CANNOT USE TOUCH BUILDS NOTHING, AND SAYS WHY: with no
##      override and no touchscreen the HUD is absent, no touch control is on the
##      a11y surface, and the reason names the way in.
##   C. THE NAMED OPT-IN MOUNTS IT: `set_touch_ui_visible(true)` (the Settings
##      toggle's own call) builds the cluster with all eleven buttons plus the
##      editor's two, and every drawn button has a spoken name.
##   D. THE STICK REACHES THE BODY'S INPUT: a press and a drag in the floating
##      stick's zone answer a non-zero move vector from the InputManager -- the
##      cluster is wired to the SAME input a keyboard feeds. This is the leg a
##      phone hand needs and the only one that runs without a device.
##   E. YIELDING: a panel opens -> no move vector (the HUD stops capturing),
##      the panel closes -> the stick answers again.
##
## Run: sh ./scripts/godot_test_runner.sh test_touch_cluster_mount
## Exit 0 = every leg passed.
extends SceneTree

const VJ := "res://ui/components/virtual_joystick.gd"
## The button counts are READ from the HUD's own authored cluster (one more for
## the EDIT chip, two more for the editor's DONE/RESET), so adding a verb to
## `DEFAULT_BUTTONS` moves this gate with it instead of failing it.
## A short run must not pass as a green one.
const MIN_LEGS: int = 15

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	await process_frame
	root.size = Vector2i(1280, 720)
	await process_frame
	print("=== TOUCH CLUSTER MOUNT ===")
	var im := root.get_node_or_null("InputManager")
	_check("the input manager is live", im != null)
	if im == null:
		_finish()
		return
	var hud_script = load(VJ)
	_check("the touch HUD script loads", hud_script != null)

	# --- A. the gate answers in words -----------------------------------
	OS.set_environment("SYN_TOUCH_HUD", "")
	var gate: Dictionary = im.call("touch_hud_gate")
	_check("A the mount gate reports capable/override/mounted/visible/reason",
		gate.has("capable") and gate.has("override") and gate.has("mounted")
		and gate.has("visible") and gate.has("reason"),
		"keys=%s" % str(gate.keys()))
	_check("A the gate names a reason in words, never an empty string",
		String(gate.get("reason", "")).strip_edges() != "",
		"reason='%s'" % gate.get("reason"))

	# --- B. a device that cannot use touch builds nothing ---------------
	var capable: bool = bool(gate.get("capable"))
	if not capable:
		_check("B a device with no touchscreen mounts no touch cluster",
			im.call("get_virtual_joystick") == null and not bool(gate.get("mounted")),
			"mounted=%s" % str(gate.get("mounted")))
		_check("B the reason names the way in (the env override or Settings)",
			String(gate.get("reason", "")).contains("SYN_TOUCH_HUD")
			or String(gate.get("reason", "")).contains("Settings"),
			"reason='%s'" % gate.get("reason"))
	else:
		_check("B this device reports a touchscreen, so the cluster is mounted at boot",
			im.call("get_virtual_joystick") != null, "capable=true")

	# --- C. the Settings toggle's own call mounts it --------------------
	im.call("set_touch_ui_visible", true)
	await process_frame
	await process_frame
	var hud: Node = im.call("get_virtual_joystick")
	_check("C set_touch_ui_visible(true) builds the cluster on this device", hud != null)
	if hud == null:
		_finish()
		return
	hud.call("show_joystick")
	await process_frame
	var buttons: Dictionary = hud.get("_buttons")
	var authored: int = int(hud.get_script().get_script_constant_map()["DEFAULT_BUTTONS"].size())
	_check("C the cluster carries %d actions plus the EDIT chip" % authored,
		buttons.size() == authored + 1, "buttons=%d authored=%d" % [buttons.size(), authored])
	var drawn: Array = hud.find_children("*", "Button", true, false)
	var unnamed: int = 0
	for b in drawn:
		var spoken = (b as Button).get("accessibility_name")
		if spoken == null or String(spoken).strip_edges().length() < 2:
			unnamed += 1
	_check("C the cluster draws %d buttons (EDIT + DONE + RESET) and every one has a spoken name"
		% (authored + 3),
		drawn.size() == authored + 3 and unnamed == 0,
		"drawn=%d unnamed=%d" % [drawn.size(), unnamed])
	var rows_before: int = _touch_rows()
	_check("C a visible cluster is on the a11y surface a rig reads",
		rows_before >= 10, "rows=%d" % rows_before)

	# --- D. the stick reaches the body's input --------------------------
	var spot: Vector2 = hud.call("_default_stick_spot")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = spot
	down.global_position = spot
	root.push_input(down, true)
	await process_frame
	# A mouse wears MOUSE_TAP_INDEX (-2) as its pseudo finger; -1 means nobody
	# owns the stick.
	var armed: int = int(hud.get("_joystick_touch_id"))
	_check("D a press on empty ground spawns the floating stick",
		armed != -1 and bool(hud.get("_stick_visible")),
		"id=%d visible=%s spot=%s" % [armed, str(hud.get("_stick_visible")), str(spot)])
	var drag := InputEventMouseMotion.new()
	drag.position = spot + Vector2(70, 0)
	drag.global_position = drag.position
	root.push_input(drag, true)
	await process_frame
	var move: Vector2 = im.call("get_movement_input")
	_check("D a stick DRAG answers a non-zero move vector from the InputManager",
		move.length() > 0.2, "move=%s offset=%s" % [str(move), str(hud.get("_stick_offset"))])
	# A hand LIFTS. One pointer cannot own the stick and the look half at once,
	# so a stage that never releases would grade the stick's branch twice and
	# leave the camera leg with nothing to press.
	_push_release(spot + Vector2(70, 0))
	await process_frame

	# --- E. a panel makes it yield, closing it restores the stick -------
	# A panel is not read through a sticky offset (the wheel that was already
	# held keeps feeding the body): the honest fact is that a panel refuses a
	# NEW press, and closing it accepts one again.
	hud.call("set_panels_open", true)
	await process_frame
	_push_press(spot)
	_push_drag(spot + Vector2(-70, 0))
	await process_frame
	_check("E a panel opened over the HUD refuses a new stick press",
		int(hud.get("_joystick_touch_id")) == -1,
		"id=%d" % int(hud.get("_joystick_touch_id")))
	hud.call("set_panels_open", false)
	await process_frame
	_push_press(spot)
	_push_drag(spot + Vector2(0, -70))
	await process_frame
	var again: Vector2 = im.call("get_movement_input")
	_check("E a closed panel gives the stick back", again.length() > 0.2,
		"move=%s" % str(again))
	_push_release(spot + Vector2(0, -70))
	await process_frame

	# --- F. the same law for the look half ------------------------------
	# A mouse press on the right half owns the camera, and its drag used to be
	# dropped for the same reason the stick's was (`_tap_index` only). This leg
	# is the second symptom of the one defect.
	# High on the right half: clear of the action arc (its top row starts at
	# 0.395 of the canvas height), so the press arms the camera, not a button.
	var look_spot: Vector2 = Vector2(root.get_visible_rect().size.x * 0.60,
		root.get_visible_rect().size.y * 0.20)
	_push_press(look_spot)
	await process_frame
	_push_drag(look_spot + Vector2(60, 10))
	await process_frame
	var look: Vector2 = im.call("get_camera_input")
	_check("F a mouse drag on the look half turns the camera", look.length() > 0.5,
		"look=%s" % str(look))

	# Release the finger so the HUD is not left holding a stick.
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = spot
	up.global_position = spot
	root.push_input(up, true)
	await process_frame
	im.call("set_touch_ui_visible", false)
	await process_frame
	_finish()


## A left-button press at a canvas point, as a mouse (or an emulated touch) sends.
func _push_press(at: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	down.global_position = at
	root.push_input(down, true)


## Lift the pointer: a real hand does, and one pointer cannot hold the stick
## and the look half at the same time.
func _push_release(at: Vector2) -> void:
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = at
	up.global_position = at
	root.push_input(up, true)


## A drag to a canvas point while the same finger is down.
func _push_drag(at: Vector2) -> void:
	var drag := InputEventMouseMotion.new()
	drag.position = at
	drag.global_position = at
	root.push_input(drag, true)


## How many of the cluster's own rows a screen reader (and a rig) sees.
func _touch_rows() -> int:
	var a11y := root.get_node_or_null("A11yService")
	if a11y == null or not a11y.has_method("surface_rows"):
		return -1
	var n := 0
	for row in a11y.call("surface_rows"):
		var id := String(row.get("id", ""))
		if id.contains("InputManager/"):
			n += 1
	return n


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, ("  [%s]" % detail) if detail != "" else ""])


func _finish() -> void:
	var ran: int = _pass + _fail
	if ran < MIN_LEGS:
		_fail += 1
		print("FAIL: the suite ran %d of at least %d legs" % [ran, MIN_LEGS])
	print("TOUCH_CLUSTER_MOUNT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
