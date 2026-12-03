## test_compass_always_on.gd - receipt: the heading tape is a heading
## instrument, up while WALKING, not only while a waypoint is active.
##
##   C1. visible the moment the HUD builds it
##   C2. the full-width strip never eats world input (mouse filter IGNORE)
##   C3. show_compass / hide_compass still work for an explicit caller
##   C4. deactivating a waypoint clears the PIN and leaves the tape up
##   C5. the eight bearing labels exist (the tape has something to draw)
##
## Run: godot --headless --path game --script res://tests/test_compass_always_on.gd
extends SceneTree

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


func _run() -> void:
	var cs = load("res://ui/components/compass.gd")
	var compass = cs.new()
	root.add_child(compass)
	await process_frame

	_check("the tape is visible on boot (walking has a heading)", compass.visible)
	_check("the tape reports itself visible", bool(compass.get("_is_visible")))
	_check("the strip never takes world input",
		compass.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var labels: Node = compass.get_node_or_null("DirectionLabels")
	_check("the tape builds its eight bearing labels", labels != null and labels.get_child_count() == 8)

	compass.call("hide_compass")
	_check("an explicit hide still hides it", not compass.visible)
	compass.call("show_compass")
	_check("an explicit show brings it back", compass.visible)

	compass.call("_on_waypoint_deactivated", "", "")
	_check("deactivating a waypoint leaves the tape up", compass.visible)

	compass.queue_free()
	print("--- COMPASS ALWAYS ON: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
