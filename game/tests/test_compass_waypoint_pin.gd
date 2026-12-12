## test_compass_waypoint_pin.gd - receipt: the heading tape's waypoint pin
## paints, sits where the bearing says, and clamps to the tape's own window.
##
## THE TWO DEFECTS THIS PINS:
##   1. the pin was a bare `Control` with a "panel" stylebox override -- only a
##      Panel paints that box, so the pin itself drew no ink at all;
##   2. the bearing was mapped -180..180 across the whole strip and then placed
##      inside a CENTRE-anchored container, so a waypoint dead ahead landed
##      half a strip to the right of the screen centre.
## The pin's icon is drawn (WaypointIcon): the ASCII purge emptied
## WaypointService.get_icon_string(), so a font glyph was a blank space.
##
##   P1. a pin exists for an active waypoint
##   P2. it is a PANEL (so the stylebox paints) with the panel override set
##   P3. dead ahead = the strip's centre (the old law put it at +640)
##   P4. the pin sits on the labels' top edge, clear of the bearing letters
##   P5. it carries a DRAWN icon of the waypoint's kind and colour
##   P6. the distance caption reads the real distance
##   P7. a bearing past the window clamps to the tape edge, both sides
##   P8. one pin at a time; clearing removes it
##
## Run: godot --headless --path game --script res://tests/test_compass_waypoint_pin.gd
extends SceneTree

const STRIP_WIDTH: float = 1280.0

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _pin(box: Node) -> Control:
	if box == null or box.get_child_count() == 0:
		return null
	return box.get_child(0) as Control


func _pin_centre_x(pin: Control) -> float:
	return pin.position.x + pin.size.x * 0.5


func _run() -> void:
	var cs = load("res://ui/components/compass.gd")
	var compass = cs.new()
	compass.size = Vector2(STRIP_WIDTH, 40.0)
	root.add_child(compass)
	await process_frame
	# This receipt drives the pin builder directly. The live tape clears a pin
	# every frame when no waypoint is active (WaypointService owns that), which
	# would erase the fixture between the call and the assertion.
	compass.set_process(false)
	var box: Node = compass.get_node_or_null("WaypointContainer")
	_check("the tape builds its waypoint container", box != null)
	if box == null:
		compass.queue_free()
		print("--- COMPASS WAYPOINT PIN: %d passed, %d failed ---" % [_checks - _fails, _fails])
		quit(1)
		return

	# ---- P1..P6: dead ahead ---------------------------------------------
	compass.call("_show_waypoint_indicator", 0.0, 123.0, {"color": 2, "icon": 1})
	var pin := _pin(box)
	_check("an active waypoint gets a pin", pin != null)
	if pin == null:
		compass.queue_free()
		print("--- COMPASS WAYPOINT PIN: %d passed, %d failed ---" % [_checks - _fails, _fails])
		quit(1)
		return
	_check("the pin is a Panel (a bare Control paints no stylebox)", pin is Panel)
	_check("the pin carries a panel stylebox override",
		pin.has_theme_stylebox_override("panel"))
	_check("a waypoint dead ahead sits on the strip's centre (x=%.1f)" % _pin_centre_x(pin),
		absf(_pin_centre_x(pin)) < 0.5)
	_check("the pin sits on the labels' top edge, clear of the letters",
		pin.position.y + pin.size.y <= 0.001)
	var icon: Control = pin.get_node_or_null("Icon")
	_check("the pin carries a DRAWN waypoint icon", icon != null and icon.has_method("shape_count"))
	_check("the icon is the waypoint's kind (1 = star) and it draws primitives",
		icon != null and int(icon.call("get_kind")) == 1 and int(icon.call("shape_count")) > 0)
	_check("the icon is inked with the waypoint's colour",
		icon != null and Color(icon.call("get_color")).is_equal_approx(cs.WAYPOINT_COLORS[2]))
	var dist: Label = pin.get_node_or_null("Distance")
	_check("the pin shows the distance (\"123m\")", dist != null and dist.text == "123m")

	# ---- P7: past the window clamps to the TAPE edge ----------------------
	# The clamp is the TAPE's edge, not the strip's. Round 66 capped the tape at
	# TAPE_MAX_WIDTH (640 px) so a bearing chip cannot draw across the target
	# frame that sits over the same band, and the pin rides that one law
	# (`_tape_offset_px`). On a 1280 px strip the edge is therefore
	# 640/2 - 40 = 280, not 1280/2 - 40 = 600. Measuring the old 600 was the
	# test's stale premise, not a misplaced pin.
	var usable: float = float(cs.TAPE_MAX_WIDTH) * 0.5 - float(cs.TAPE_EDGE_MARGIN)
	_check("the tape window is capped at %d px on a %d px strip (edge=%.1f)"
		% [int(cs.TAPE_MAX_WIDTH), int(STRIP_WIDTH), usable],
		absf(float(compass.call("_tape_offset_px", float(cs.TAPE_HALF_WINDOW_DEG))) - usable) < 0.5)
	_check("a bearing 180 deg out sits on the SAME edge as one at the window (clamped, x=%.1f)"
		% float(compass.call("_tape_offset_px", 180.0)),
		absf(float(compass.call("_tape_offset_px", 180.0)) - usable) < 0.5)
	compass.call("_show_waypoint_indicator", 90.0, 2400.0, {"color": 5, "icon": 2})
	await process_frame
	pin = _pin(box)
	_check("only one pin is alive at a time", pin != null and box.get_child_count() == 1)
	_check("a bearing 26 deg past the window clamps to the right edge (x=%.1f, edge=%.1f)"
		% [_pin_centre_x(pin), usable],
		pin != null and absf(_pin_centre_x(pin) - usable) < 0.5)
	_check("the clamped pin still shows its own distance (\"2.4km\")",
		pin != null and pin.get_node_or_null("Distance") != null
		and (pin.get_node("Distance") as Label).text == "2.4km")

	compass.call("_show_waypoint_indicator", -90.0, 30.0, {"color": 0, "icon": 3})
	await process_frame
	pin = _pin(box)
	_check("a bearing past the window on the west clamps to the left edge (x=%.1f)"
		% _pin_centre_x(pin),
		pin != null and absf(_pin_centre_x(pin) + usable) < 0.5)

	# ---- P7b: a narrower strip clamps to ITS own edge --------------------
	# The strip is authored full width but the window is the min of the strip and
	# the cap, so a 320 px strip has a 120 px edge. A pin must never leave the
	# tape at any size.
	compass.size = Vector2(320.0, 40.0)
	var narrow_edge: float = 320.0 * 0.5 - float(cs.TAPE_EDGE_MARGIN)
	_check("a 320 px strip has a %.1f px edge (x=%.1f)" % [narrow_edge,
		float(compass.call("_tape_offset_px", float(cs.TAPE_HALF_WINDOW_DEG)))],
		absf(float(compass.call("_tape_offset_px", float(cs.TAPE_HALF_WINDOW_DEG))) - narrow_edge) < 0.5)
	compass.call("_show_waypoint_indicator", 170.0, 12.0, {"color": 1, "icon": 0})
	await process_frame
	pin = _pin(box)
	_check("on a narrow strip the pin still stays inside the tape (x=%.1f)" % _pin_centre_x(pin),
		pin != null and absf(_pin_centre_x(pin)) <= narrow_edge + 0.5)
	compass.size = Vector2(STRIP_WIDTH, 40.0)

	# ---- P8: clearing ----------------------------------------------------
	compass.call("_clear_waypoint_indicators")
	await process_frame
	_check("clearing the waypoint leaves no pin", box.get_child_count() == 0)

	compass.queue_free()
	print("--- COMPASS WAYPOINT PIN: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
