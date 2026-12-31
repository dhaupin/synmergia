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

	_check("the visible tape ticks its heading every frame", compass.is_processing())
	compass.call("hide_compass")
	_check("an explicit hide still hides it", not compass.visible)
	_check("a hidden tape stops its per-frame tick", not compass.is_processing())
	var band_layer: Node = compass.get_node_or_null("TapeBandLayer")
	_check("a hidden tape hides its band layer at once (no frame needed)",
		band_layer == null or not (band_layer as CanvasLayer).visible)
	compass.call("show_compass")
	_check("an explicit show brings it back", compass.visible)
	_check("showing the tape restarts its tick", compass.is_processing())
	compass.call("toggle_compass")
	_check("toggle_compass hides a shown tape and stops its tick",
		not compass.visible and not compass.is_processing())
	compass.call("toggle_compass")
	_check("a second toggle shows it and ticks again",
		compass.visible and compass.is_processing())

	compass.call("_on_waypoint_deactivated", "", "")
	_check("deactivating a waypoint leaves the tape up", compass.visible)

	# C6: the band follows the HUD canvas when a parent CanvasLayer hides
	# (menu / loading / bare world boot) -- no empty dark top-centre bar.
	var parent_canvas := CanvasLayer.new()
	root.add_child(parent_canvas)
	var child = cs.new()
	parent_canvas.add_child(child)
	await process_frame
	var child_band: CanvasLayer = child.get_node_or_null("TapeBandLayer") as CanvasLayer
	_check("C6 a visible compass band is shown under a visible HUD canvas",
		child_band != null and child_band.visible)
	parent_canvas.visible = false
	child.call("_process", 0.0)
	_check("C6 hiding the HUD canvas hides the band layer",
		child_band != null and not child_band.visible)
	parent_canvas.visible = true
	child.call("_process", 0.0)
	_check("C6 showing the HUD canvas brings the band back",
		child_band != null and child_band.visible)
	parent_canvas.queue_free()
	compass.queue_free()
	print("--- COMPASS ALWAYS ON: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
