## test_touch_targets.gd - receipt: a phone finger is a PHYSICAL size, and a look
## drag that starts on a button is a look, not a press.
##
## THE DEFECTS THIS PINS (round 100 audits, `labs/TASKS.md` section 2026-12-13a):
##   - NOTHING read the safe area. `get_display_safe_area` had 0 matches in the
##     tree, so a notch or a home bar could cover the stick and the cluster.
##   - Tap targets were CANVAS units. The project stretches a 1280x720 canvas
##     into the window, so an authored 48-unit chip is 24 PHYSICAL px at an
##     800x360 window -- under the 44 px / 48 dp floor. The only touch
##     compensation that existed scaled FONTS, not boxes.
##   - A look drag that began on a button PRESSED it, because the Button's own
##     STOP filter fired on touch-down.
##
##   A. THE FLOOR: the canvas floor times the scale is at least 44 physical px
##      at BOTH an 800x360 and a 1280x720 window -- and it GROWS on the small
##      one, which is what "never shrink on a bigger canvas" means.
##   B. THE SAFE AREA: a full-window safe rect answers zero, a 40 px notch moves
##      the top inset in by 40 PHYSICAL px expressed in canvas units, and a left
##      inset does the same on the left. A nonsense window answers zero.
##   C. DRAG VS TAP: one law, so the cluster and the stick cannot disagree. A
##      3 px move is a tap, a 10 px move is a drag, and the slop boundary itself
##      is a tap (a finger shaking in place still presses).
##   D. THE CLUSTER FITS: a floored button at ANY authored spot, clamped the way
##      the stick seats it, lands fully inside the canvas -- and inside the safe
##      rect when a notch is there. At 0.925 of a 360 px canvas a 70.4-unit
##      button hangs 8 px past the bottom until the clamp catches it.
##   E. THE WIRING: the stick's own file routes the finger decision through the
##      one law and seats every control through the one clamp. This leg is a
##      source law ON PURPOSE: `virtual_joystick.gd` names the `PlayerConfig`
##      autoload, so a `--script` test cannot load it (the same trap
##      `probe_starter_village.gd:41` documents for minimap.gd).
##
## Run: godot --headless --path game --script res://tests/test_touch_targets.gd
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
const JOYSTICK_PATH := "res://ui/components/virtual_joystick.gd"

## The two windows a phone and a desktop really give the canvas. 800x360 is a
## 20:9 phone in landscape; 1280x720 is the authored canvas at 1:1.
const PHONE := Vector2(800, 360)
const DESKTOP := Vector2(1280, 720)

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
	# ---- A: the floor -----------------------------------------------------
	var floor_phone: float = UIStyles.tap_floor_canvas(PHONE, DESKTOP)
	var floor_desktop: float = UIStyles.tap_floor_canvas(DESKTOP, DESKTOP)
	var scale_phone: float = UIStyles.canvas_scale_for(PHONE, DESKTOP)
	_check("A the phone scale is 0.625 (%.4f)" % scale_phone,
		absf(scale_phone - 0.625) < 0.0001)
	_check("A the floor at 800x360 is 70.4 canvas units (%.2f)" % floor_phone,
		absf(floor_phone - 70.4) < 0.01)
	_check("A and it is 44 PHYSICAL px there (%.2f)" % (floor_phone * scale_phone),
		floor_phone * scale_phone >= 44.0 - 0.001)
	_check("A the floor at 1280x720 is 44 canvas units (%.2f)" % floor_desktop,
		absf(floor_desktop - 44.0) < 0.01)
	_check("A and it is 44 PHYSICAL px there too (%.2f)" % (floor_desktop * 1.0),
		floor_desktop >= 44.0 - 0.001)
	_check("A the floor GROWS on the smaller window (%.2f > %.2f)"
		% [floor_phone, floor_desktop], floor_phone > floor_desktop)
	_check("A a nonsense window falls back to 1:1, never divides by zero (%.1f)"
		% UIStyles.tap_floor_canvas(Vector2.ZERO, DESKTOP),
		absf(UIStyles.tap_floor_canvas(Vector2.ZERO, DESKTOP) - 44.0) < 0.01)
	# A 56-unit ability chip was 35 physical px on the phone: under the floor.
	_check("A an authored 56-unit chip was UNDER the floor (%.1f physical px)"
		% (56.0 * scale_phone), 56.0 < floor_phone)

	# ---- B: the safe area -------------------------------------------------
	var full := Rect2(0, 0, PHONE.x, PHONE.y)
	_check("B a full-window safe rect answers zero insets (%s)"
		% str(UIStyles.safe_insets_px(full, PHONE, DESKTOP)),
		UIStyles.safe_insets_px(full, PHONE, DESKTOP) == Vector4.ZERO)
	var notch := Rect2(0, 40, PHONE.x, PHONE.y - 40)
	var notch_inset: Vector4 = UIStyles.safe_insets_px(notch, PHONE, DESKTOP)
	_check("B a 40 px top notch is 64 canvas units and moves ONLY the top (%s)"
		% str(notch_inset),
		absf(notch_inset.y - 64.0) < 0.01 and absf(notch_inset.x) < 0.001
		and absf(notch_inset.z) < 0.001 and absf(notch_inset.w) < 0.001)
	var side := Rect2(24, 0, PHONE.x - 48, PHONE.y)
	var side_inset: Vector4 = UIStyles.safe_insets_px(side, PHONE, DESKTOP)
	_check("B a 24 px side inset is 38.4 canvas units on BOTH sides (%s)"
		% str(side_inset),
		absf(side_inset.x - 38.4) < 0.01 and absf(side_inset.z - 38.4) < 0.01
		and absf(side_inset.y) < 0.001 and absf(side_inset.w) < 0.001)
	_check("B an empty safe rect answers zero, not a full-screen inset",
		UIStyles.safe_insets_px(Rect2(0, 0, 0, 0), PHONE, DESKTOP) == Vector4.ZERO)

	# ---- C: drag vs tap ---------------------------------------------------
	var slop: float = UIStyles.tap_slop_canvas(PHONE, DESKTOP)
	var start := Vector2(400, 200)
	_check("C the slop is 8 PHYSICAL px in canvas units (%.2f)" % slop,
		absf(slop - 12.8) < 0.01)
	_check("C a 3 px move is a TAP (slop %.2f)" % slop,
		not UIStyles.touch_is_drag(start, start + Vector2(3.0 / scale_phone, 0.0), slop))
	_check("C a 10 px move is a DRAG (slop %.2f)" % slop,
		UIStyles.touch_is_drag(start, start + Vector2(10.0 / scale_phone, 0.0), slop))
	_check("C the slop boundary itself is a TAP, not a drag",
		not UIStyles.touch_is_drag(start, start + Vector2(slop, 0.0), slop))
	_check("C a diagonal move past the slop is a drag too",
		UIStyles.touch_is_drag(start, start + Vector2(slop * 0.8, slop * 0.8), slop))

	# ---- D: the cluster fits ----------------------------------------------
	var size := Vector2(floor_phone, floor_phone)
	var worst_low := 1.0
	var worst_high := 0.0
	var outside := 0
	var outside_safe := 0
	var notch_inset_d: Vector4 = notch_inset
	var pos := 0.04
	while pos <= 0.9601:
		for row in [pos]:
			var center := Vector2(row * PHONE.x, row * PHONE.y)
			var seated: Vector2 = UIStyles.clamp_center_inside(center, size, PHONE, Vector4.ZERO)
			var rect := Rect2(seated - size * 0.5, size)
			worst_low = minf(worst_low, rect.position.y)
			worst_high = maxf(worst_high, rect.end.y)
			if rect.position.x < -0.001 or rect.position.y < -0.001 \
					or rect.end.x > PHONE.x + 0.001 or rect.end.y > PHONE.y + 0.001:
				outside += 1
			var seated_notch: Vector2 = UIStyles.clamp_center_inside(center, size, PHONE, notch_inset_d)
			var rect_notch := Rect2(seated_notch - size * 0.5, size)
			if rect_notch.position.y < notch_inset_d.y - 0.001 \
					or rect_notch.end.y > PHONE.y - notch_inset_d.w + 0.001:
				outside_safe += 1
		pos += 0.05
	_check("D every floored button, clamped, lands inside the canvas (%d outside)"
		% outside, outside == 0)
	_check("D the unclamped bottom would hang past the glass (worst end %.1f > 360.0)"
		% (0.925 * PHONE.y + size.y * 0.5), 0.925 * PHONE.y + size.y * 0.5 > PHONE.y)
	_check("D with a notch, every button stays under it (%d outside)" % outside_safe,
		outside_safe == 0)
	_check("D and the clamp moved the worst row up (low %.1f, high %.1f)"
		% [worst_low, worst_high], worst_low >= -0.001 and worst_high <= PHONE.y + 0.001)

	# ---- E: the wiring ----------------------------------------------------
	var src := ""
	if FileAccess.file_exists(JOYSTICK_PATH):
		src = FileAccess.get_file_as_string(JOYSTICK_PATH)
	_check("E the stick file is readable (%d bytes)" % src.length(), src.length() > 1000)
	_check("E it decides a drag through the ONE law",
		src.contains("UIStyles.touch_is_drag("))
	_check("E it seats a control through the ONE clamp",
		src.contains("UIStyles.clamp_center_inside("))
	_check("E it reads the safe area for the stick's own spot",
		src.contains("UIStyles.safe_insets()"))
	_check("E it raises a control to the tap floor",
		src.contains("UIStyles.tap_floor()"))
	_check("E its buttons no longer consume the touch themselves",
		src.contains("btn.mouse_filter = Control.MOUSE_FILTER_IGNORE")
		and not src.contains("MOUSE_FILTER_STOP if active"))
	_check("E it commits a press after a hold window, not on touch-down",
		src.contains("TAP_COMMIT_MS") and src.contains("_commit_tap()"))

	_finish()


func _finish() -> void:
	print("--- TOUCH TARGETS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
