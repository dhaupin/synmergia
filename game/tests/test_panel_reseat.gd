## test_panel_reseat.gd - an OPEN pane follows the canvas when the window
## changes size.
##
## The gap (rounds 110/111, labs/TASKS.md): a board is seated once, on open, in
## the canvas box that existed then. A window resize changes that box (the
## project stretches a 1280x720 canvas with `aspect = expand`, so a taller
## window gives a taller canvas, and the Interface Scale zoom shrinks it), and
## an open pane kept its old seat -- off-centre at best, off the frame when the
## canvas shrinks. The one fix lives in `UIPanel`: it remembers the seat a pane
## applied and applies the SAME seat again when the root window reports a new
## size. This gate stages a real pane, resizes the real root window, and grades
## the board against the canvas each time.
##
##   A. THE PANE SEATS on open, inside the canvas with a margin.
##   B. THE RESIZE IS REAL: the canvas rect changes (the stage grades something).
##   C. THE BOARD IS RE-SEATED for the NEW canvas: centred in it, inside it.
##   D. THE NEGATIVE CONTROL: with the one hook disconnected the same resize
##      leaves the board at its OLD seat -- so leg C measures the re-seat and
##      not layout gravity.
##   E. RE-CONNECTED, the next resize seats it again (the hook is the fix).
##   F. A CLOSED pane is not seated by a resize (the law is for open panes).
##   G. ONE HOOK PER PANE: the root window carries a single connection from it.
##   H. THE ZOOM IS A SECOND KIND OF NEW BOX: GraphicsService's Interface
##      Scale re-seats the open board too.
##   I. THE REAL BANK PANE follows the resize, and the same resize without the
##      hook leaves its OLD seat (the negative control).
##   J. THE REAL SHOP PANE follows the resize and the zoom, with the same
##      negative control.
##
## Run: sh ./scripts/godot_test_runner.sh test_panel_reseat
## Exit 0 = every leg passed.
extends SceneTree

const PANEL_W: float = 480.0
const PANEL_H: float = 580.0
## The seat's own cap, repeated here only to compute the expected board: the
## board is min(authored, canvas * cap). A copy of the number would be a second
## law, so the test reads it from the pane's remembered seat instead.
const MIN_LEGS: int = 20
## A pixel of slack for layout rounding.
const TOL: float = 1.5

var _pass: int = 0
var _fail: int = 0
var _old_size: Vector2i = Vector2i.ZERO
var _host: CanvasLayer = null
var _pane: Control = null


## A pane that seats itself on open, the way the bank, the market and the shop
## do. Nothing here is the law under test: the seat and the re-seat are the
## base's.
class SeatPane:
	extends "res://ui/components/ui_panel.gd"

	func _setup_panel() -> void:
		set_panel_size(Vector2(480, 580))

	func _on_open() -> void:
		seat_board(Vector2(480, 580))


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== PANEL RESEAT ===")
	_old_size = root.size
	print("  boot: window=%s canvas=%s" % [str(root.size), str(root.get_visible_rect())])
	_host = CanvasLayer.new()
	_host.name = "ReseatHost"
	root.add_child(_host)
	_pane = SeatPane.new()
	_pane.name = "ReseatPane"
	_host.add_child(_pane)
	await process_frame
	await process_frame
	await process_frame
	_pane.open("")
	await process_frame
	await process_frame

	var frame0: Rect2 = root.get_visible_rect()
	_check("A the canvas has a box to seat in", frame0.size.x > 0.0 and frame0.size.y > 0.0,
		"canvas=%s" % str(frame0))
	var board0: Rect2 = _board()
	_check("A the open pane seats inside the canvas with a margin",
		_inside(board0, frame0), "board=%s canvas=%s" % [str(board0), str(frame0)])
	var seat0: Vector2 = board0.position

	# --- B/C. a real resize re-seats the open board ----------------------
	# 900x700 is taller than the base aspect, so the canvas grows taller (995)
	# and a board left where it was would sit high in it.
	root.size = Vector2i(900, 700)
	await _settle()
	var frame1: Rect2 = root.get_visible_rect()
	_check("B the resize changes the canvas rect (the stage is real)",
		not _near(frame1.size, frame0.size),
		"was %s now %s" % [str(frame0.size), str(frame1.size)])
	var board1: Rect2 = _board()
	var expect1: Vector2 = _expected_seat(frame1)
	print("  stage 1: canvas=%s board=%s expected pos=%s" % [str(frame1.size), str(board1), str(expect1)])
	_check("C the open board is SEATED for the new canvas (centred and inside it)",
		_near(board1.position, expect1) and _inside(board1, frame1),
		"board pos=%s expected=%s canvas=%s" % [str(board1.position), str(expect1), str(frame1)])

	# --- D. the negative control -----------------------------------------
	# Disconnect the ONE hook the base installed. The same kind of resize must
	# now leave the board at its old seat: if it moves anyway, leg C is grading
	# layout, not the fix.
	var hook := Callable(_pane, "_on_root_resized")
	var had_hook: bool = root.size_changed.is_connected(hook)
	_check("D the base installed exactly one resize hook on this pane",
		had_hook, "connected=%s" % str(had_hook))
	if had_hook:
		root.size_changed.disconnect(hook)
	root.size = Vector2i(1100, 800)
	await _settle()
	var frame2: Rect2 = root.get_visible_rect()
	var board2: Rect2 = _board()
	var expect2: Vector2 = _expected_seat(frame2)
	print("  control: canvas=%s board=%s old seat=%s new seat would be %s" % [
		str(frame2.size), str(board2), str(board1.position), str(expect2)])
	_check("D WITHOUT the hook the board keeps its OLD seat (the control fails by name)",
		_near(board2.position, board1.position) and not _near(board2.position, expect2),
		"board pos=%s old=%s new=%s" % [str(board2.position), str(board1.position), str(expect2)])

	# --- E. the hook is the fix ------------------------------------------
	if had_hook:
		root.size_changed.connect(hook)
	root.size = Vector2i(1200, 750)
	await _settle()
	var frame3: Rect2 = root.get_visible_rect()
	var board3: Rect2 = _board()
	var expect3: Vector2 = _expected_seat(frame3)
	_check("E WITH the hook the next resize seats the board again",
		_near(board3.position, expect3) and _inside(board3, frame3),
		"board pos=%s expected=%s canvas=%s" % [str(board3.position), str(expect3), str(frame3)])

	# --- F. a closed pane is not re-seated -------------------------------
	_pane.close()
	await process_frame
	var closed_at: Vector2 = _board().position
	root.size = Vector2i(1000, 650)
	await _settle()
	_check("F a CLOSED pane is not re-seated by a resize",
		_near(_board().position, closed_at),
		"closed seat=%s after resize=%s" % [str(closed_at), str(_board().position)])

	# --- G. one hook, not a pile -----------------------------------------
	var count: int = 0
	for c in root.size_changed.get_connections():
		if c.get("callable") == hook:
			count += 1
	_check("G the pane holds ONE connection to the window's resize", count <= 1,
		"connections=%d" % count)

	# --- H. the Interface Scale zoom is a SECOND kind of new box ---------
	# `content_scale_factor` changes the CANVAS without changing the window's
	# pixel size, so the window's own `size_changed` never fires for a zoom.
	# GraphicsService emits `canvas_scale_applied` from the one place that
	# applies it, and the pane must re-seat for the zoomed box.
	_pane.open("")
	await _settle()
	var gs = root.get_node_or_null("GraphicsService")
	_check("H the service that applies the Interface Scale is live", gs != null)
	if gs != null:
		var before_scale: float = root.content_scale_factor
		gs.call("apply_graphics_settings", {"ui_scale": 1.3})
		await _settle()
		var zoom_frame: Rect2 = root.get_visible_rect()
		var zoom_board: Rect2 = _board()
		var zoom_expect: Vector2 = _expected_seat(zoom_frame)
		print("  zoom: canvas=%s board=%s expected pos=%s" % [str(zoom_frame.size), str(zoom_board), str(zoom_expect)])
		_check("H the zoom re-seats the open board for the zoomed canvas",
			absf(root.content_scale_factor - 1.3) < 0.001 and _near(zoom_board.position, zoom_expect)
			and _inside(zoom_board, zoom_frame),
			"scale=%.2f canvas=%s board pos=%s expected=%s" % [
				root.content_scale_factor, str(zoom_frame), str(zoom_board.position), str(zoom_expect)])
		gs.call("apply_graphics_settings", {"ui_scale": before_scale})
		await _settle()

	# --- I/J. THE REAL PANES: mounted on a CanvasLayer as MenuManager does,
	# opened through their own open(). The base already installs the one
	# re-seat hook on every UIPanel, so the Bank and the Shop must follow the
	# same law Guild does -- and each fails its control without the hook.
	await _grade_real_pane("I", "Bank pane", "res://ui/components/bank_ui.gd",
		Vector2(480.0, 580.0))
	await _grade_real_pane("J", "Shop pane", "res://ui/components/shop_ui.gd",
		Vector2(480.0, 580.0))

	root.size = _old_size
	await _settle()
	_host.queue_free()
	_pane = null
	_host = null
	_finish()


## A REAL pane mounted the way MenuManager mounts it (a CanvasLayer child) and
## opened through its own `open()` must re-seat on a window resize and on an
## Interface Scale zoom. The negative control disconnects the base's ONE
## resize hook and asserts the same resize leaves the OLD seat, so the leg
## measures the re-seat law and not layout gravity.
func _grade_real_pane(tag: String, label: String, script_path: String, authored: Vector2) -> void:
	var scr: Script = load(script_path)
	_check("%s %s loads" % [tag, label], scr != null)
	if scr == null:
		return
	var pane: Control = scr.new()
	pane.name = "%sPane" % tag
	_host.add_child(pane)
	await _settle()
	pane.open("")
	await _settle()
	var board: Rect2 = _panel_rect(pane)
	var frame: Rect2 = root.get_visible_rect()
	var seat0: Vector2 = _expected_for(pane, frame, authored)
	_check("%s the open %s seats inside the canvas with a margin" % [tag, label],
		_inside(board, frame) and _near(board.position, seat0),
		"board=%s expected=%s canvas=%s" % [str(board), str(seat0), str(frame)])
	var hook := Callable(pane, "_on_root_resized")
	var hooked: bool = root.size_changed.is_connected(hook)
	_check("%s the base installed the resize hook on the %s" % [tag, label], hooked,
		"connected=%s" % str(hooked))
	# A real resize: the open board must move to the NEW seat.
	root.size = Vector2i(900, 700)
	await _settle()
	frame = root.get_visible_rect()
	board = _panel_rect(pane)
	var expect: Vector2 = _expected_for(pane, frame, authored)
	var old_seat: Vector2 = board.position
	print("  %s %s resize: canvas=%s board=%s expected=%s" % [
		tag, label, str(frame.size), str(board), str(expect)])
	_check("%s the %s is RE-SEATED for the new canvas after a resize" % [tag, label],
		_near(board.position, expect) and _inside(board, frame),
		"board pos=%s expected=%s canvas=%s" % [str(board.position), str(expect), str(frame)])
	# Negative control: without the ONE hook the same resize leaves the old seat.
	if hooked:
		root.size_changed.disconnect(hook)
	root.size = Vector2i(1100, 800)
	await _settle()
	frame = root.get_visible_rect()
	board = _panel_rect(pane)
	expect = _expected_for(pane, frame, authored)
	_check("%s WITHOUT the hook the %s keeps its OLD seat (the control fails by name)" % [tag, label],
		_near(board.position, old_seat) and not _near(board.position, expect),
		"board pos=%s old=%s new=%s" % [str(board.position), str(old_seat), str(expect)])
	if hooked:
		root.size_changed.connect(hook)
	# The zoom is the second kind of new box: the canvas changes without a
	# window resize, and GraphicsService's signal must re-seat this pane too.
	var gs = root.get_node_or_null("GraphicsService")
	if gs == null:
		_check("%s the Interface Scale service is live for the %s" % [tag, label], false)
	else:
		var before_scale: float = root.content_scale_factor
		gs.call("apply_graphics_settings", {"ui_scale": 1.3})
		await _settle()
		frame = root.get_visible_rect()
		board = _panel_rect(pane)
		expect = _expected_for(pane, frame, authored)
		_check("%s the zoom re-seats the open %s for the zoomed canvas" % [tag, label],
			absf(root.content_scale_factor - 1.3) < 0.001 and _near(board.position, expect)
			and _inside(board, frame),
			"scale=%.2f canvas=%s board pos=%s expected=%s" % [
				root.content_scale_factor, str(frame), str(board.position), str(expect)])
		gs.call("apply_graphics_settings", {"ui_scale": before_scale})
		await _settle()
	pane.close()
	await process_frame
	pane.queue_free()
	await process_frame


## Let the resize, the deferred re-seat and the container layout land.
func _settle() -> void:
	await process_frame
	await process_frame
	await process_frame


func _board() -> Rect2:
	return _panel_rect(_pane)


func _panel_rect(pane: Control) -> Rect2:
	if pane == null:
		return Rect2()
	var panel: Control = pane.call("get_panel") as Control
	return Rect2() if panel == null else panel.get_global_rect()


## Where `seat_board` puts a board of the authored size in this canvas: the
## size is min(authored, canvas * cap) and the position centres it, never
## negative. The cap is read from the pane's remembered seat, not restated.
func _expected_seat(frame: Rect2) -> Vector2:
	return _expected_for(_pane, frame, Vector2(PANEL_W, PANEL_H))


func _expected_for(pane: Control, frame: Rect2, authored: Vector2) -> Vector2:
	var cap: float = float(pane.get("_seat_cap")) if pane != null else 0.92
	var board := Vector2(minf(authored.x, frame.size.x * cap), minf(authored.y, frame.size.y * cap))
	return frame.position + Vector2(
		maxf(0.0, (frame.size.x - board.x) * 0.5),
		maxf(0.0, (frame.size.y - board.y) * 0.5))


func _inside(board: Rect2, frame: Rect2) -> bool:
	return board.size.x > 0.0 and board.size.y > 0.0 \
		and board.position.x >= frame.position.x + 1.0 \
		and board.position.y >= frame.position.y + 1.0 \
		and board.end.x <= frame.end.x - 1.0 \
		and board.end.y <= frame.end.y - 1.0


func _near(a: Vector2, b: Vector2) -> bool:
	return absf(a.x - b.x) <= TOL and absf(a.y - b.y) <= TOL


# --- helpers ---------------------------------------------------------------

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
	print("PANEL_RESEAT: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
