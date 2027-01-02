## test_panel_seat_box -- a pane is seated in the box it is LAID OUT in.
##
## Measured on cairn, headless, by the screen audit: `09_quest_log` printed its
## 500x450 pane at `(390, 415)` on a 1280x720 canvas -- 145 px below the bottom
## edge -- and nothing in the audit could say whether that was a real off-canvas
## pane or an artefact of the staging. It was an artefact with a real cause:
## `UIPanel.seat_board` centres a pane in its OWN box and, when that box is still
## zero (the first seat runs before the layout gives the pane a size), it fell
## back to `get_tree().root.get_visible_rect()`. A headless root's canvas is
## SQUARE (1280x1280), so `(1280 - 450) / 2 = 415` -- a number no player can see,
## printed as if it were one.
##
## The law: the fallback is the viewport the pane LIVES IN (`get_viewport_rect()`),
## the same reader `_clamp_panel_to_viewport` already uses. In production the
## pane's viewport IS the root window, so nothing moves; a pane staged in a
## 1280x720 host is now seated in 1280x720, so the audit measures the pane a
## player would get.
##
## Legs:
##   A. In a 1280x720 host the journal's pane is centred in the canvas and wholly
##      inside it (the height is the content's, so the leg reads the centre law,
##      not a literal y).
##   B. The control: in a 1280x1280 host the same pane seats at (390, 415) -- the
##      square box the old fallback used, and the audit's old number.
##   C. One box, two laws: the seat and the clamp read the same viewport reader.
##
## Run: sh ./scripts/godot_test_runner.sh test_panel_seat_box
## Exit 0 = every leg passed.
extends SceneTree

const QUEST := "res://ui/components/quest_ui.gd"
const PANEL := "res://ui/components/ui_panel.gd"

var _checks := 0
var _fails := 0


func _init() -> void:
	_run()


func _run() -> void:
	var ok := true
	ok = await _test_seat_at_the_layout_box() and ok
	ok = await _test_the_square_box_is_the_old_number() and ok
	ok = _test_one_box_two_laws() and ok
	print("panel_seat_box: %d passed, %d failed" % [_checks - _fails, _fails])
	quit(0 if ok and _fails == 0 else 1)


func _check(label: String, cond: bool, detail: String = "") -> bool:
	_checks += 1
	if not cond:
		_fails += 1
	var line := "  %s %s" % ["PASS" if cond else "FAIL", label]
	if not detail.is_empty():
		line += "  <" + detail + ">"
	print(line)
	return cond


func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame


## Stage the journal the way the audit does: a canvas-sized host, a full-rect
## layer, the real script, then FULL_RECT on the pane root.
func _stage(canvas: Vector2, fill: bool) -> Control:
	var vp := SubViewport.new()
	vp.size = Vector2i(int(canvas.x), int(canvas.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.add_child(layer)
	var pane: Control = load(QUEST).new()
	pane.name = "QuestUI"
	layer.add_child(pane)
	pane.set_anchors_preset(Control.PRESET_FULL_RECT)
	await _wait_frames(3)
	if fill:
		if pane.has_method("open"):
			pane.call("open", "")
		if pane.has_method("refresh"):
			pane.call("refresh")
		await _wait_frames(6)
	return pane


func _pane_rect(pane: Control) -> Rect2:
	if pane == null:
		return Rect2()
	var box := pane.get_node_or_null("Panel") as Control
	return box.get_global_rect() if box != null else Rect2()


func _drop(pane: Control) -> void:
	if pane != null and is_instance_valid(pane):
		var vp := pane.get_viewport()
		if vp != null and vp != root:
			vp.queue_free()


## A. the seat is the layout box
func _test_seat_at_the_layout_box() -> bool:
	var canvas := Vector2(1280.0, 720.0)
	var pane: Control = await _stage(canvas, true)
	var rect := _pane_rect(pane)
	var want_x := (canvas.x - rect.size.x) * 0.5
	var want_y := (canvas.y - rect.size.y) * 0.5
	var ok := _check("A the journal is centred in a 1280x720 canvas",
		absf(rect.position.x - want_x) <= 1.0 and absf(rect.position.y - want_y) <= 1.0,
		"rect=%s want=(%.0f, %.0f)" % [str(rect), want_x, want_y])
	ok = _check("A the pane is wholly inside the canvas it was laid out in",
		rect.size.y > 0.0 and rect.position.y >= 0.0 and rect.end.y <= canvas.y + 0.5,
		"rect=%s canvas=%s" % [str(rect), str(canvas)]) and ok
	_drop(pane)
	return ok


## B. the control: the square root box is where 415 came from
func _test_the_square_box_is_the_old_number() -> bool:
	var pane: Control = await _stage(Vector2(1280.0, 1280.0), false)
	var rect := _pane_rect(pane)
	var ok := _check("B a 1280x1280 box seats the same pane at (390, 415)",
		absf(rect.position.x - 390.0) <= 1.0 and absf(rect.position.y - 415.0) <= 1.0,
		"rect=%s" % str(rect))
	_drop(pane)
	return ok


## C. one box, two laws
func _test_one_box_two_laws() -> bool:
	var script := load(PANEL)
	var src := ""
	if script != null:
		src = script.source_code
	var ok := _check("C the seat and the clamp read the SAME viewport reader",
		src.contains("get_viewport_rect()") and not src.contains("tree.root.get_visible_rect()"),
		"seat/clamp readers")
	return ok
