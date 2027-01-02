## test_dialog_seat -- where the NPC dialogue pane lands, measured under the HUD
## that really hosts it.
##
## The screen audit (probe_ui_screens) stages each pane as a lone Control and
## forces it to FULL_RECT, which is an approximation: it models "the panel's host
## layer fills the screen". For the dialogue that approximation is WRONG, because
## DialogUI authors its own seat in `_setup_panel` -- bottom-wide, 50 px side
## margins, 320 tall, 160 above the bottom edge (it sits over the action bar, the
## self frame, the chat dock and the Back chip). A staged rect that clobbered that
## preset would report a pane a player never sees.
##
## So this gate measures the REAL seat: a full-rect host (what MenuManager's layer
## is), the real script, the real `_ready`. Legs:
##
##   A. THE LAW IS READ FROM THE PANE. The three constants are the pane's, not a
##      copy here, so a retune of the seat cannot pass a stale test.
##   B. THE SEAT IS THE LAW at the player's canvas: x = margin, y = canvas - gap -
##      height, w = canvas - 2*margin, h = height, and the pane is inside it.
##   C. THE AUDIT'S STAGING DOES NOT MOVE IT. Adding the pane and then forcing
##      FULL_RECT (what probe_ui_screens does to every scripted screen) leaves the
##      seat alone -- so the number the audit printed (1180x320 @ (50, 240)) IS the
##      authored seat, not an artefact of staging.
##   D. 800x450 IS THE SAME CANVAS, NOT A RE-FLOW. The project stretches one
##      1280x720 canvas into the window (`canvas_items`), so a 16:9 glass shows the
##      same layout scaled. The leg pins the setting AND the rect.
##   E. THE CLASS FIRES. Staged on a re-flowed 800x450 canvas the same pane lands
##      at y = -30, i.e. its top is off the screen -- the defect this law exists to
##      prevent, and the reason the stretch setting is part of the law.
##   F. THE PANE CLEARS THE BOTTOM BAND. Its bottom edge is `gap` above the canvas
##      bottom, and the gap holds the HUD band it was authored to clear.
##   G. THE SEAT RIDES THE BOTTOM EDGE, NOT A HARDCODED Y. On a TALLER canvas
##      (`aspect = expand` gives a 4:3 glass a 1280x960 canvas) the pane moves down
##      with the edge and keeps its gap; on the SHORTEST canvas that still fits
##      (1280x480) it sits flush at y = 0. A seat that only worked at 720 would
##      pass F and fail here.
##
## Run: sh ./scripts/godot_test_runner.sh test_dialog_seat
## Exit 0 = every leg passed.
extends SceneTree

const DIALOG := "res://ui/components/dialog_ui.gd"
const CANVAS_W := 1280.0
const CANVAS_H := 720.0

var _checks := 0
var _fails := 0


func _init() -> void:
	_run()


func _run() -> void:
	var ok := true
	ok = _test_law_is_the_pane_s() and ok
	ok = await _test_seat_at_the_canvas() and ok
	ok = await _test_audit_staging_keeps_it() and ok
	ok = await _test_small_window_is_the_same_canvas() and ok
	ok = await _test_the_class_fires() and ok
	ok = await _test_clears_the_bottom_band() and ok
	ok = await _test_seat_rides_the_bottom_edge() and ok
	print("dialog_seat: %d passed, %d failed" % [_checks - _fails, _fails])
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


## The pane's own constants, never a copy in this file.
func _law() -> Dictionary:
	var script := load(DIALOG)
	if script == null:
		return {}
	return script.get_script_constant_map()


## Stage the pane the way the game does: a FULL-RECT host (MenuManager's layer),
## the real script, the real _ready. `force_full` repeats what the audit does.
func _stage(host: Node, force_full: bool) -> Control:
	var script := load(DIALOG)
	if script == null:
		return null
	var pane: Control = script.new()
	if pane == null:
		return null
	pane.name = "DialogUI"
	host.add_child(pane)
	if force_full:
		pane.set_anchors_preset(Control.PRESET_FULL_RECT)
	await _wait_frames(4)
	return pane


func _host(size: Vector2) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = "Host"
	vp.size = Vector2i(int(size.x), int(size.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var layer := Control.new()
	layer.name = "Layer"
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.add_child(layer)
	return vp


func _drop(vp: Node) -> void:
	if vp != null and is_instance_valid(vp):
		vp.queue_free()


## A. the law is the pane's
func _test_law_is_the_pane_s() -> bool:
	var law := _law()
	var ok := _check("A the pane declares its own seat constants",
		law.has("DIALOG_SIDE_MARGIN") and law.has("DIALOG_HEIGHT") and law.has("DIALOG_BOTTOM_GAP"),
		str(law.keys()))
	ok = _check("A the authored seat is 50 / 320 / 160",
		float(law.get("DIALOG_SIDE_MARGIN", 0.0)) == 50.0
			and float(law.get("DIALOG_HEIGHT", 0.0)) == 320.0
			and float(law.get("DIALOG_BOTTOM_GAP", 0.0)) == 160.0,
		"margin=%s height=%s gap=%s" % [str(law.get("DIALOG_SIDE_MARGIN")),
			str(law.get("DIALOG_HEIGHT")), str(law.get("DIALOG_BOTTOM_GAP"))]) and ok
	return ok


## B. the seat is the law at the player's canvas
func _test_seat_at_the_canvas() -> bool:
	var law := _law()
	var margin := float(law.get("DIALOG_SIDE_MARGIN", 0.0))
	var height := float(law.get("DIALOG_HEIGHT", 0.0))
	var gap := float(law.get("DIALOG_BOTTOM_GAP", 0.0))
	var vp := _host(Vector2(CANVAS_W, CANVAS_H))
	var pane: Control = await _stage(vp.get_node("Layer"), false)
	var rect: Rect2 = pane.get_global_rect() if pane != null else Rect2()
	var want := Rect2(margin, CANVAS_H - gap - height, CANVAS_W - 2.0 * margin, height)
	var ok := _check("B the dialogue lands on the authored seat at 1280x720",
		pane != null and rect.is_equal_approx(want),
		"got=%s want=%s" % [str(rect), str(want)])
	ok = _check("B the pane is inside the canvas (nothing above the top edge)",
		rect.position.y >= 0.0 and rect.end.y <= CANVAS_H + 0.5
			and rect.position.x >= 0.0 and rect.end.x <= CANVAS_W + 0.5,
		"rect=%s" % str(rect)) and ok
	_drop(vp)
	return ok


## C. the audit's staging does not move it
func _test_audit_staging_keeps_it() -> bool:
	var vp := _host(Vector2(CANVAS_W, CANVAS_H))
	var pane: Control = await _stage(vp.get_node("Layer"), true)
	var rect: Rect2 = pane.get_global_rect() if pane != null else Rect2()
	var ok := _check("C forcing FULL_RECT (the audit's staging) leaves the authored seat",
		pane != null and rect.position.y > 0.0 and rect.size.y < CANVAS_H - 1.0,
		"rect=%s" % str(rect))
	ok = _check("C the staged pane is the pane the audit measured",
		absf(rect.size.y - 320.0) < 0.5 and absf(rect.position.y - 240.0) < 0.5,
		"rect=%s" % str(rect)) and ok
	_drop(vp)
	return ok


## D. 800x450 is the same canvas, not a re-flow
func _test_small_window_is_the_same_canvas() -> bool:
	var mode := str(ProjectSettings.get_setting("display/window/stretch/mode", ""))
	var ok := _check("D the project stretches one canvas into the window",
		mode == "canvas_items", "stretch/mode=%s" % mode)
	var vw := int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var vh := int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	ok = _check("D the canvas is 1280x720 whatever the glass is",
		vw == 1280 and vh == 720, "viewport=%dx%d" % [vw, vh]) and ok
	# An 800x450 glass is the same 16:9 shape, so the canvas is not re-flowed: the
	# pane keeps the rect it has at 1280x720, drawn 0.625x smaller.
	var vp := _host(Vector2(CANVAS_W, CANVAS_H))
	var pane: Control = await _stage(vp.get_node("Layer"), false)
	var rect: Rect2 = pane.get_global_rect() if pane != null else Rect2()
	ok = _check("D at 800x450 the pane keeps its canvas rect (scaled, not re-flowed)",
		absf(rect.size.y - 320.0) < 0.5 and absf(rect.position.y - 240.0) < 0.5,
		"rect=%s" % str(rect)) and ok
	_drop(vp)
	return ok


## E. the class fires on a re-flowed small canvas
func _test_the_class_fires() -> bool:
	var vp := _host(Vector2(800.0, 450.0))
	var pane: Control = await _stage(vp.get_node("Layer"), false)
	var rect: Rect2 = pane.get_global_rect() if pane != null else Rect2()
	var ok := _check("E on a RE-FLOWED 800x450 canvas the pane's top leaves the screen",
		pane != null and rect.position.y < 0.0,
		"rect=%s (320 + 160 = 480 > 450)" % str(rect))
	_drop(vp)
	return ok


## F. the pane clears the bottom band
func _test_clears_the_bottom_band() -> bool:
	var law := _law()
	var height := float(law.get("DIALOG_HEIGHT", 0.0))
	var gap := float(law.get("DIALOG_BOTTOM_GAP", 0.0))
	var ok := _check("F the authored gap holds the HUD band the pane clears (>= 160 px)",
		gap >= 160.0, "gap=%s" % str(gap))
	var vp := _host(Vector2(CANVAS_W, CANVAS_H))
	var pane: Control = await _stage(vp.get_node("Layer"), false)
	var rect: Rect2 = pane.get_global_rect() if pane != null else Rect2()
	ok = _check("F the pane's bottom edge is exactly the authored gap above the canvas bottom",
		pane != null and absf((CANVAS_H - rect.end.y) - gap) < 0.5,
		"bottom=%s gap=%s" % [str(rect.end.y), str(gap)]) and ok
	ok = _check("F the pane's height is the authored height",
		pane != null and absf(rect.size.y - height) < 0.5,
		"h=%s law=%s" % [str(rect.size.y), str(height)]) and ok
	_drop(vp)
	return ok


## G. the seat rides the bottom edge, not a hardcoded y
func _test_seat_rides_the_bottom_edge() -> bool:
	var law := _law()
	var margin := float(law.get("DIALOG_SIDE_MARGIN", 0.0))
	var height := float(law.get("DIALOG_HEIGHT", 0.0))
	var gap := float(law.get("DIALOG_BOTTOM_GAP", 0.0))
	# A 4:3 glass under `expand` shows a TALLER canvas, not a squeezed one.
	var tall := _host(Vector2(CANVAS_W, 960.0))
	var tall_pane: Control = await _stage(tall.get_node("Layer"), false)
	var tall_rect: Rect2 = tall_pane.get_global_rect() if tall_pane != null else Rect2()
	var ok := _check("G a taller canvas (1280x960) moves the pane down with the edge",
		tall_pane != null and absf(tall_rect.position.y - (960.0 - gap - height)) < 0.5
			and absf((960.0 - tall_rect.end.y) - gap) < 0.5,
		"rect=%s" % str(tall_rect))
	ok = _check("G the side margins are the law on the taller canvas too",
		tall_pane != null and absf(tall_rect.position.x - margin) < 0.5
			and absf(tall_rect.size.x - (CANVAS_W - 2.0 * margin)) < 0.5,
		"rect=%s" % str(tall_rect)) and ok
	_drop(tall)
	# The shortest canvas the seat still fits: 320 + 160 = 480.
	var short := _host(Vector2(CANVAS_W, 480.0))
	var short_pane: Control = await _stage(short.get_node("Layer"), false)
	var short_rect: Rect2 = short_pane.get_global_rect() if short_pane != null else Rect2()
	ok = _check("G the shortest fitting canvas (1280x480) seats the pane flush at y = 0",
		short_pane != null and absf(short_rect.position.y) < 0.5
			and absf((480.0 - short_rect.end.y) - gap) < 0.5,
		"rect=%s" % str(short_rect)) and ok
	_drop(short)
	return ok
