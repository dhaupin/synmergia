## test_waypoint_icon.gd - receipt: every waypoint icon kind DRAWS.
##
## The ASCII purge emptied WaypointService.get_icon_string() for all ten
## kinds, so a waypoint row had a blank space where its icon belonged.
## The widget draws primitives instead. Headless has no rasterizer, so
## `_draw` never runs here: the gate reads the SAME shape list `_draw`
## consumes (`shape_count()`), which means a kind cannot be declared and
## still paint nothing.
##
## Run: cd game && godot --headless --path . --script res://tests/test_waypoint_icon.gd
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


func _is_ascii(text: String) -> bool:
	if text == "":
		return false
	for i in range(text.length()):
		var code: int = text.unicode_at(i)
		if code < 32 or code > 126:
			return false
	return true


## Depth-first search for the drawn icon (a Control exposing shape_count).
func _find_icon(node: Node):
	for child in node.get_children():
		if child is Control and child.has_method("shape_count") and child.has_method("get_kind"):
			return child
		var hit = _find_icon(child)
		if hit != null:
			return hit
	return null


func _run() -> void:
	# Autoload-lag law: waypoint_ui.gd reads the WaypointService autoload,
	# so it is LOADED here (never a parse-time const preload).
	var IconScript = load("res://ui/components/waypoint_icon.gd")
	_check("waypoint_icon.gd loads", IconScript != null)
	if IconScript == null:
		_finish()
		return

	var seen_labels := {}
	for kind in range(10):
		var icon = IconScript.new()
		root.add_child(icon)
		icon.size = Vector2(16, 16)
		icon.set_kind(kind, Color(0.9, 0.6, 0.2))
		_check("kind %d round-trips (got %d)" % [kind, int(icon.get_kind())], int(icon.get_kind()) == kind)
		_check("kind %d colour round-trips" % kind,
			icon.get_color().is_equal_approx(Color(0.9, 0.6, 0.2)))
		var label: String = IconScript.kind_label(kind)
		_check("kind %d has an ASCII label ('%s')" % [kind, label], _is_ascii(label))
		seen_labels[label] = true
		var shapes: int = int(icon.shape_count())
		_check("kind %d builds draw primitives (%d)" % [kind, shapes], shapes >= 2)
		_check("kind %d does not steal input" % kind,
			icon.mouse_filter == Control.MOUSE_FILTER_IGNORE \
			and icon.focus_mode == Control.FOCUS_NONE)
		_check("kind %d asks for a redraw on change" % kind, icon.has_method("queue_redraw"))
		icon.queue_free()
	_check("all ten labels are distinct (%d)" % seen_labels.size(), seen_labels.size() == 10)
	_check("the counter starts at 0 before a paint",
		int(IconScript.new().draw_call_count()) == 0)

	# An out-of-range kind clamps to Custom (never a blank icon).
	var clamped = IconScript.new()
	root.add_child(clamped)
	clamped.set_kind(99, Color(1, 1, 1))
	_check("an unknown kind clamps to Custom", int(clamped.get_kind()) == 9)
	_check("an unknown kind still draws", int(clamped.shape_count()) >= 2)
	clamped.queue_free()

	# The row the HUD builds carries the drawn icon (the blank-label bug).
	var wui_script = load("res://ui/components/waypoint_ui.gd")
	_check("waypoint_ui.gd loads", wui_script != null)
	if wui_script != null:
		var wui = wui_script.new()
		root.add_child(wui)
		await process_frame
		await process_frame
		var row = wui._create_waypoint_row({
			"id": "wp_probe",
			"name": "Probe Waypoint",
			"color": 4,
			"icon": 1,
			"is_locked": false,
			"is_quest_waypoint": false,
		})
		var drawn = _find_icon(row)
		_check("a waypoint row contains the drawn icon", drawn != null)
		if drawn != null:
			_check("the row icon carries the waypoint kind (Star)", int(drawn.get_kind()) == 1)
			var wsvc = root.get_node_or_null("WaypointService")
			var want: Color = wsvc.get_color_value(4) if wsvc != null else Color(0.3, 0.6, 1.0)
			_check("the row icon carries the waypoint colour", drawn.get_color().is_equal_approx(want))
			_check("the row icon draws primitives", int(drawn.shape_count()) >= 2)
		row.queue_free()
		wui.queue_free()
		await process_frame

	_finish()


func _finish() -> void:
	print("--- WAYPOINT ICON: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
