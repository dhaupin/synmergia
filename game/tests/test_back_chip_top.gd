extends SceneTree

## test_back_chip_top - the Back chip draws above the panels it closes, and a
## real press at its centre pops the stack.
##
## Round 81 restacked panels by stack depth (z 500 + depth, capped at 508) so the
## newest panel draws on top. The Back chip was left at z 0, and it lives at the
## BOTTOM CENTRE -- which a centred modal's plate covers. Measured at 1280x720
## with the bag and settings open: the chip's rect (570, 570) 140x56 lay inside
## the settings plate (337.5, 170) 700x550, and a real press at its centre
## (640, 598) left the stack unchanged. So the one door out of a nested stack
## was both hidden and deaf.
##
## The law, and what this gate holds it to. The chip is MEANT to sit over a plate
## (bottom centre is not a free column on a 720 px canvas), so this is not a
## keep-out law: the chip is TOPMOST while it is shown, in both of the orders
## Godot keeps. DRAWING follows z_index, so its z is the stack's top + 1.
## PICKING follows TREE ORDER between siblings of one CanvasLayer and ignores z
## -- measured on this HUD, the chip at z 700 still lost to a panel's inner
## HBox, and only `move_to_front()` made it the hovered control. So the gate
## reads both: the z against every open panel, and the Control the viewport
## actually hovers at the chip's centre. A real press there must close the
## TOPMOST panel only. The chip's rect inside a plate is printed as a NOTE.
##
## Run: godot --headless --path . --script res://tests/test_back_chip_top.gd

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("BACK_CHIP_TOP: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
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

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

## The Control the viewport reports under a canvas point. This is the engine's
## own pick answer, so it proves the tree-order half of the law without asking
## any of our code.
func _hover_at(point: Vector2) -> Control:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion)
	await process_frame
	return root.gui_get_hovered_control()

## A real LEFT press and release at a canvas point. The viewport routes it to
## the topmost Control at that point, which is exactly what a finger does -- a
## direct call to the handler would prove nothing about the chip being on top.
func _press_at(point: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.pressed = true
	ev.position = point
	ev.global_position = point
	root.push_input(ev)
	await process_frame
	var up: InputEventMouseButton = ev.duplicate()
	up.pressed = false
	up.button_mask = 0
	root.push_input(up)
	await _frames(2)

## A panel's PLATE is its `Panel` child: the panel node's own rect is (0,0,0,0)
## under a CanvasLayer, so a keep-out read from the parent answers nothing.
func _plate_rect(panel: Control) -> Rect2:
	if panel == null:
		return Rect2()
	var plate := panel.get_node_or_null("Panel")
	if plate is Control:
		return (plate as Control).get_global_rect()
	return panel.get_global_rect()

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var hud: Node = load("res://ui/hud/hud_layer.tscn").instantiate()
	root.add_child(hud)
	await _frames(4)
	var mm = hud.get_node_or_null("MenuManager")
	_check(mm != null, "the HUD carries a MenuManager")
	if mm == null:
		return
	var back: Button = mm.get("_back_button")
	_check(back != null and is_instance_valid(back), "the manager owns a Back chip")
	if back == null:
		return

	# The chip is for NESTED ui: one panel keeps its own X (round 78).
	mm.open_menu("inventory")
	await _frames(2)
	_check(not back.visible, "a single panel at the root hides the Back chip")

	mm.open_menu("settings")
	await _frames(3)
	_check(back.visible, "two panels show the Back chip")
	var stack: Array = mm.get_open_panels()
	_check(stack.size() == 2, "the stack holds two panels (%s)" % str(stack))

	# Draw order: above every panel on the stack, below the dashboards.
	var top_z: int = -1
	var chip_inside_a_plate := false
	var chip_rect := back.get_global_rect()
	for id in stack:
		var panel: Control = mm.get_panel_node(String(id))
		if panel == null:
			continue
		top_z = maxi(top_z, panel.z_index)
		if _plate_rect(panel).encloses(chip_rect):
			chip_inside_a_plate = true
	_check(top_z >= 500, "the stack carries the round-81 panel z (%d)" % top_z)
	_check(back.z_index > top_z,
		"the Back chip draws above every panel (chip z %d, top panel z %d)" % [back.z_index, top_z])
	# One chip, one law: the z follows the TOP of the stack, so re-opening a
	# panel cannot leave the chip behind.
	mm.close_menu("settings")
	await _frames(2)
	mm.open_menu("settings")
	await _frames(3)
	var reopened_top: int = 0
	for id in mm.get_open_panels():
		var p: Control = mm.get_panel_node(String(id))
		if p != null:
			reopened_top = maxi(reopened_top, p.z_index)
	_check(back.z_index > reopened_top,
		"re-opening a panel leaves the chip above the stack (chip z %d, top %d)" % [back.z_index, reopened_top])
	if chip_inside_a_plate:
		print("NOTE: the chip's rect %s sits inside a panel plate, by design (bottom centre)." % str(chip_rect))

	# PICK order: the engine's own answer for "what would a finger touch here".
	var hovered: Control = await _hover_at(back.get_global_rect().get_center())
	_check(hovered == back,
		"the viewport hovers the Back chip at its centre (%s)" % (hovered.name if hovered != null else "none"))

	# The press: a finger on the chip's centre pops the topmost panel only.
	var centre := back.get_global_rect().get_center()
	var before: Array = mm.get_open_panels().duplicate()
	await _press_at(centre)
	var after: Array = mm.get_open_panels()
	_check(after.size() == before.size() - 1,
		"a real press at the chip's centre (%s) closes one panel (%s -> %s)" % [str(centre), str(before), str(after)])
	_check(not after.has("settings") and after.has("inventory"),
		"the press closed the TOPMOST panel only")
	_check(not back.visible, "back at the root hides the chip again")

	# Negative control: a press off the chip does not pop the stack. The point
	# must lie INSIDE the top panel's plate: a press outside it lands on the
	# scrim, and closing the modal is what a scrim press is for (round 82
	# measured that: an off-plate press at (20,20) closed the settings panel and
	# the control read it as the chip firing). A plate rect is the `Panel`
	# child -- the panel node's own rect is (0,0,0,0), which is why the first
	# version of this leg checked a point against nothing.
	mm.open_menu("settings")
	await _frames(3)
	var top_plate := _plate_rect(mm.get_panel_node("settings"))
	var chip_now := back.get_global_rect()
	var off := top_plate.position + Vector2(24.0, 24.0)
	while chip_now.has_point(off) or not top_plate.has_point(off):
		off.x += 8.0
	var keep: Array = mm.get_open_panels().duplicate()
	await _press_at(off)
	var held: Array = mm.get_open_panels()
	_check(held.size() == keep.size() and held.has("settings"),
		"a press inside the top panel, off the chip at %s, leaves the stack alone (%s)" % [str(off), str(held)])

	hud.queue_free()
	await _frames(2)
