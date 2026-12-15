## test_a11y_click_point.gd - a synthesized click must land at the CONTROL'S
## POINT, not at wherever the human's mouse happens to hover.
##
## Round 111 could not select a shop cell through the door. The hit-test guard in
## `A11yService._synthesize_click` asked `gui_get_hovered_control()`, which is the
## control under the POINTER, and refused every target that was not that one: on
## the vendor the first cell selected and every other cell did nothing. The fix
## pushes a mouse MOTION at the point first -- what a real pointer does before it
## clicks -- so the guard judges the click's own point.
##
## Two legs, one law each:
##   A. THE CLICK LANDS WHERE IT POINTS: with the pointer resting on cell A,
##      activating cell B runs B's handler and not A's.
##   B. THE GUARD STILL BITES: a full-rect overlay drawn over a cell swallows the
##      click (the R36 law the guard exists for: an invisible overlay must not be
##      clickable through).
##
## Run: sh ./scripts/godot_test_runner.sh test_a11y_click_point
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")

## A short run must not pass as a green one.
const MIN_LEGS: int = 5

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	# A real canvas: a point outside it can never be hovered, and script mode
	# otherwise boots a window small enough to put every control off it.
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	var svc = root.get_node_or_null("A11yService")
	_check("the a11y service is live", svc != null)
	if svc == null:
		_finish()
		return

	var hits: Dictionary = {"a": 0, "b": 0}
	var cell_a := _cell("CellA", "Alpha Ware", Vector2(0, 0), hits, "a")
	var cell_b := _cell("CellB", "Beta Ware", Vector2(200, 0), hits, "b")
	# A plain Control, NOT a Container: a Container lays both cells out on the
	# same rect, the second one wins the hover, and the leg would grade nothing.
	var sheet := Control.new()
	sheet.name = "ClickSheet"
	sheet.position = Vector2(100, 100)
	sheet.size = Vector2(400, 120)
	root.add_child(sheet)
	sheet.add_child(cell_a)
	sheet.add_child(cell_b)
	await process_frame
	await process_frame

	# The pointer rests on cell A. This is the state that broke the door.
	var motion := InputEventMouseMotion.new()
	motion.position = cell_a.get_global_rect().get_center()
	motion.global_position = motion.position
	root.push_input(motion, true)
	await process_frame
	var hover: Control = root.gui_get_hovered_control()
	_check("the pointer rests on the FIRST cell", hover == cell_a,
		"hover=%s" % (hover.name if hover != null else "<null>"))

	# --- A. the click lands where it points -----------------------------
	var b_handle := _handle_for(svc, "Beta Ware")
	_check("the second cell is a handle on the a11y surface", b_handle != "",
		"handle=%s" % b_handle)
	if b_handle != "":
		svc.activate_by_id(b_handle)
		await process_frame
	_check("A activating the SECOND cell runs its handler while the pointer is on the first",
		int(hits["b"]) == 1 and int(hits["a"]) == 0,
		"a=%d b=%d" % [int(hits["a"]), int(hits["b"])])

	# --- B. an overlay still swallows the click -------------------------
	var cover := ColorRect.new()
	cover.name = "ProbeCover"
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cell_a.add_child(cover)
	await process_frame
	var a_handle := _handle_for(svc, "Alpha Ware")
	if a_handle != "":
		svc.activate_by_id(a_handle)
		await process_frame
	_check("B an overlay drawn over the cell swallows the synthesized click",
		int(hits["a"]) == 0,
		"a=%d handle=%s" % [int(hits["a"]), a_handle])

	sheet.queue_free()
	await process_frame
	_finish()


## One annotated cell: a PanelContainer a finger can pick, with a handler that
## counts left-button presses.
func _cell(node_name: String, spoken: String, at: Vector2, hits: Dictionary, key: String) -> PanelContainer:
	var cell := PanelContainer.new()
	cell.name = node_name
	cell.position = at
	cell.size = Vector2(180, 100)
	UIStyles.apply_accessibility(cell, spoken, "Select this ware", Control.FOCUS_NONE)
	cell.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hits[key] = int(hits[key]) + 1)
	return cell


## The handle the door would read for a spoken name.
func _handle_for(svc, spoken: String) -> String:
	for e in svc.snapshot():
		if String(e.get("action", "")) == spoken:
			return String(e.get("id", ""))
	return ""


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
	print("A11Y_CLICK_POINT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
