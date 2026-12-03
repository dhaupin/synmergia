## test_panel_tab_ring - Tab inside an in-game panel walks its controls.
##
## The ring asked the panel for its own "." node (the panel itself, never a
## ring member), so `idx` never moved off 0 and every Tab press re-grabbed the
## first focusable child -- the header X. The rest of a panel was unreachable
## by keyboard. It also ignored the `shift` it was handed and queried the live
## key state instead, and it collected hidden controls as stops.
##
## Run: godot --headless --path . --script res://tests/test_panel_tab_ring.gd
extends SceneTree

const UIPanelScript = preload("res://ui/components/ui_panel.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("test_panel_tab_ring: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	var panel: Control = UIPanelScript.new()
	panel.name = "ProbePanel"
	root.add_child(panel)
	panel.visible = true  # panels ship closed; the ring walks what is on screen
	# The panel's own chrome (its header X) is a ring member, so the walk is
	# asserted against whatever the panel actually collected, in order.
	var box: Node = panel.get_node("Panel")
	for label in ["Take", "Drop"]:
		var b := Button.new()
		b.name = label
		b.text = label
		box.add_child(b)
	await process_frame
	await process_frame

	var ring: Array = panel.call("_get_focusable_children", box)
	_check("the ring collects the panel's controls", ring.size() >= 3, "%d stops" % ring.size())

	# 1. forward: every stop exactly once, then wrap
	var first: Control = ring[0]
	first.grab_focus()
	var forward_ok := true
	for i in range(1, ring.size()):
		panel.call("_on_tab_pressed", false)
		if not (ring[i] as Control).has_focus():
			forward_ok = false
			break
	_check("Tab steps through every stop in order", forward_ok, _focus_name())
	panel.call("_on_tab_pressed", false)
	_check("Tab wraps from the last stop to the first", first.has_focus(), _focus_name())

	# 2. backward: the shift the caller resolved, not a live key query
	panel.call("_on_tab_pressed", true)
	_check("Shift+Tab wraps the first stop to the last", (ring[-1] as Control).has_focus(), _focus_name())
	panel.call("_on_tab_pressed", true)
	_check("Shift+Tab steps the last stop backwards", (ring[-2] as Control).has_focus(), _focus_name())

	# 3. a hidden control is not a stop
	(ring[1] as Control).visible = false
	await process_frame
	first.grab_focus()
	panel.call("_on_tab_pressed", false)
	_check("Tab skips a hidden control", (ring[2] as Control).has_focus(), _focus_name())
	(ring[1] as Control).visible = true
	await process_frame

	# 4. focus is outside the panel (the HUD, a menu): the first Tab enters the
	# ring at its first stop, Shift+Tab at its last, so neither press is a
	# no-op that leaves the player stuck outside.
	var outside := Button.new()
	outside.name = "Outside"
	root.add_child(outside)
	outside.grab_focus()
	panel.call("_on_tab_pressed", false)
	_check("Tab enters the ring at its first stop", first.has_focus(), _focus_name())
	outside.grab_focus()
	panel.call("_on_tab_pressed", true)
	_check("Shift+Tab enters the ring at its last stop", (ring[-1] as Control).has_focus(), _focus_name())
	outside.queue_free()

	panel.queue_free()
	await process_frame


func _focus_name() -> String:
	var f := root.gui_get_focus_owner()
	return String(f.name) if f != null else "<none>"
