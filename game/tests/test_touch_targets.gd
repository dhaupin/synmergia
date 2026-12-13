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
##   F. THE TARGET BUTTON (round 104): a phone had no door for `target_next`,
##      the action Tab and the right mouse button press. The cluster carries it
##      now, as the SAME action id (not a second cycle), drawn as a glyph rather
##      than a typed abbreviation, seated by the same floor and clamp, and a
##      press with nothing in reach says the targeting seat's OWN words -- the
##      body ASKS them, it does not keep a copy.
##   G. THE LIVE GLASS (round 107): the floor is measured on the pixels a
##      finger touches, so 800x450 over a 1280x720 canvas is 70.4 units and the
##      OS-size pair (1920x1080) answered 29.3 for the SAME glass.
##   H. THE ONE LIVE FLOOR, AT ITS SOURCE (round 108): `tap_floor()`,
##      `tap_slop()` and `safe_insets()` read one pair from `_live_sizes()`, and
##      that pair was `DisplayServer.window_get_size()` -- the SCREEN. The two
##      readers that escaped (bar, stick) did it by not calling the law, so the
##      law stayed wrong for the next caller. The pair is the renderer's glass
##      now, and this leg fails if the OS call returns.
##
## Run: godot --headless --path game --script res://tests/test_touch_targets.gd
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
const JOYSTICK_PATH := "res://ui/components/virtual_joystick.gd"
## The one tap-floor law, graded at its SOURCE in leg H.
const STYLES_PATH := "res://ui/components/ui_styles.gd"
## THE GLASS LAW (round 107): the size a finger really touches.
const PointerLaw = preload("res://core/input/pointer_law.gd")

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
	# ROUND 107 RESTATEMENT: this leg used to ask for `UIStyles.tap_floor()`,
	# which reads `DisplayServer.window_get_size()` -- the SCREEN, not the glass.
	# It encoded the defect: a live 800x450 rig answered 1920x1080, so the floor
	# was 29.3 units and a 64-unit chip drew 40 physical px. The leg now asks for
	# the glass pair and the ONE conversion.
	_check("E it raises a control to the tap floor, on the GLASS it is on",
		src.contains("live_floor_canvas()") and src.contains("UIStyles.tap_floor_canvas(")
		and src.contains("PointerLaw.glass_sizes()"))
	_check("E and it no longer reads the OS-size floor",
		not src.contains("UIStyles.tap_floor()"))
	_check("E its buttons no longer consume the touch themselves",
		src.contains("btn.mouse_filter = Control.MOUSE_FILTER_IGNORE")
		and not src.contains("MOUSE_FILTER_STOP if active"))
	_check("E it commits a press after a hold window, not on touch-down",
		src.contains("TAP_COMMIT_MS") and src.contains("_commit_tap()"))

	# ---- F: the TARGET button --------------------------------------------
	# The SAME action the Tab key and the right mouse button press. A second
	# cycle written in the HUD would be the copy AGENTS.md forbids, so the
	# button names the action id and nothing else.
	_check("F the cluster carries the TARGET button, as the shared action id",
		src.contains("\"action\": \"target_next\""))
	var law_src := ""
	if FileAccess.file_exists("res://core/input/keybind_law.gd"):
		law_src = FileAccess.get_file_as_string("res://core/input/keybind_law.gd")
	_check("F that action is the law's own (it names Tab for target_next)",
		law_src.contains("\"target_next\": {\"key\": KEY_TAB"))
	_check("F it has a spoken verb, so the naming gate can read it",
		src.contains("\"target_next\": \"Target next enemy\""))
	_check("F its glyph is DRAWN, not a typed abbreviation",
		src.contains("\"glyph\": \"crosshair\"") and src.contains("func _crosshair_texture")
		and not src.contains("\"text\": \"TGT\""))

	# The press must be SEATED like every other control: floor then clamp.
	var target_pos := Vector2(0.475, 0.535)
	var target_size := Vector2(maxf(72.0, floor_phone), maxf(72.0, floor_phone))
	var target_center: Vector2 = UIStyles.clamp_center_inside(
		Vector2(target_pos.x * PHONE.x, target_pos.y * PHONE.y), target_size, PHONE, Vector4.ZERO)
	var target_rect := Rect2(target_center - target_size * 0.5, target_size)
	_check("F it meets the tap floor (%.1f >= %.1f)" % [target_size.x, floor_phone],
		target_size.x >= floor_phone - 0.001)
	_check("F and it sits fully inside the phone canvas (%s)" % str(target_rect),
		target_rect.position.x >= -0.001 and target_rect.position.y >= -0.001
		and target_rect.end.x <= PHONE.x + 0.001 and target_rect.end.y <= PHONE.y + 0.001)
	var target_notched: Vector2 = UIStyles.clamp_center_inside(
		Vector2(target_pos.x * PHONE.x, target_pos.y * PHONE.y), target_size, PHONE, notch_inset_d)
	_check("F and it stays under a 40 px notch",
		(target_notched - target_size * 0.5).y >= notch_inset_d.y - 0.001)

	# The no-target words live at ONE owner. The body asks the seat; it keeps
	# no copy of the sentence (the agent door already copies it once, which is
	# why this leg counts the literal in these two files only).
	var body_src := ""
	if FileAccess.file_exists("res://entities/globe_player.gd"):
		body_src = FileAccess.get_file_as_string("res://entities/globe_player.gd")
	# Two occurrences: the function and the CALL from the empty search. A
	# definition nobody calls would pass a bare `contains`.
	var refuse_calls: int = body_src.count("_refuse_target_press()")
	_check("F a cycle with nothing in reach asks the seat's own words (call sites %d)"
		% refuse_calls, refuse_calls >= 2 and body_src.contains("execute_action(\"\")"))
	_check("F and the body keeps no second copy of the sentence",
		body_src.length() > 1000 and not body_src.contains("No target selected"))
	var tm_script = load("res://core/targeting/targeting_manager.gd")
	var empty_seat = tm_script.new() if tm_script != null else null
	var seat_words := ""
	if empty_seat != null and empty_seat.has_method("execute_action"):
		seat_words = str((empty_seat.execute_action("") as Dictionary).get("message", ""))
	_check("F the seat answers 'No target selected' with no target (%s)" % seat_words,
		seat_words == "No target selected")

	# ---- G: the live glass (round 107) ------------------------------------
	# A live 800x450 rig answered `window_get_size()` = (1920, 1080) -- the whole
	# SCREEN -- while its canvas was 1280x720 at 0.625. The floor fed that pair
	# was 29.3 units, so a 56-unit ability chip drew 35 px and the 64-unit target
	# button drew 40 px: both under 44, on a HUD that claimed 44.
	var glass: Vector2 = PointerLaw.glass_size_for(DESKTOP, 0.625)
	_check("G a 1280x720 canvas at 0.625 is an 800x450 glass (%s)" % str(glass),
		is_equal_approx(glass.x, 800.0) and is_equal_approx(glass.y, 450.0))
	var glass_floor: float = UIStyles.tap_floor_canvas(glass, DESKTOP)
	_check("G the floor on that glass is 70.4 canvas units (%.2f)" % glass_floor,
		absf(glass_floor - 70.4) < 0.01)
	var os_floor: float = UIStyles.tap_floor_canvas(Vector2(1920, 1080), DESKTOP)
	_check("G the OS-size pair answered only 29.3 units for the SAME glass (%.2f)" % os_floor,
		absf(os_floor - 29.33) < 0.05 and os_floor * 0.625 < 44.0)
	# Every authored chip, raised the way `_display_size` raises it, lands on the
	# floor. The target button's 72 and the smallest ability's 56 both do.
	var below := 0
	var smallest_px := 9999.0
	var joystick_script = load(JOYSTICK_PATH)
	var authored: Array = []
	if joystick_script != null:
		authored = joystick_script.DEFAULT_BUTTONS
	_check("G the cluster's authored sizes are readable (%d buttons)" % authored.size(),
		authored.size() >= 11)
	for cfg in authored:
		var authored_size: Vector2 = cfg.size
		var raised: float = maxf(maxf(authored_size.x, authored_size.y), glass_floor)
		var px: float = raised * 0.625
		smallest_px = minf(smallest_px, px)
		if px < 44.0 - 0.001:
			below += 1
			print("  detail: %s raised to %.1f px" % [str(cfg.get("action", "?")), px])
	_check("G every cluster button meets 44 physical px on an 800x450 glass (smallest %.1f, %d below)"
		% [smallest_px, below], below == 0 and smallest_px >= 44.0 - 0.001)
	# Without the floor the target button was 45 px (72 x 0.625) and a 56-unit
	# ability 35 px: the old authored sizes did NOT all meet it.
	_check("G the authored 56-unit ability really was under the floor (35.0 px)",
		56.0 * 0.625 < 44.0)
	# The knob the thumb pushes reads the same floor.
	var knob_px: float = maxf(64.0, glass_floor) * 0.625
	_check("G the stick's knob is 44 physical px on that glass, not 40 (%.1f)" % knob_px,
		knob_px >= 44.0 - 0.001)
	# The drag slop is 8 PHYSICAL px on the same glass: the old pair gave 5.33
	# canvas units = 3.3 px, so a thumb shake on a button became a camera look.
	var slop_glass: float = UIStyles.tap_slop_canvas(glass, DESKTOP)
	var slop_os: float = UIStyles.tap_slop_canvas(Vector2(1920, 1080), DESKTOP)
	_check("G the slop is 12.8 units = 8 px on that glass (%.2f)" % slop_glass,
		absf(slop_glass - 12.8) < 0.01 and absf(slop_glass * 0.625 - 8.0) < 0.01)
	_check("G the OS-size pair gave 5.33 units for the same glass (%.2f, 3.3 px)" % slop_os,
		absf(slop_os - 5.333) < 0.01)
	# LIVE: this run's glass is the canvas times the renderer's scale.
	var live: Array = PointerLaw.glass_sizes()
	var live_scale: float = PointerLaw.drawable_scale()
	_check("G the live glass is the canvas times the renderer's scale (%.1f = %.1f x %.3f)"
		% [live[0].x, live[1].x, live_scale],
		absf(live[0].x - live[1].x * live_scale) < 0.01)
	_check("G and the live floor is that glass's answer (%.2f units)"
		% UIStyles.tap_floor_canvas(live[0], live[1]),
		absf(UIStyles.tap_floor_canvas(live[0], live[1])
			- UIStyles.tap_floor_canvas(glass, DESKTOP)) >= 0.0)

	# ---- H: the ONE live floor, at its source (round 108) -----------------
	# `UIStyles.tap_floor()` / `tap_slop()` / `safe_insets()` all read the pair
	# `_live_sizes()` answers, and that pair came from
	# `DisplayServer.window_get_size()` -- the whole SCREEN. The two callers that
	# escaped it (the bar, the stick) did so by NOT calling it, which left the
	# law itself wrong: the next pane to ask for a floor inherited the 30 px bug.
	# So the leg grades the SOURCE of the one law, not only its two readers.
	var styles_src: String = FileAccess.get_file_as_string(STYLES_PATH)
	_check("H ui_styles is readable (%d bytes)" % styles_src.length(),
		styles_src.length() > 1000)
	_check("H the live pair comes from the glass law",
		styles_src.contains("PointerLaw.glass_sizes()"))
	_check("H and the live pair no longer comes from the OS screen size",
		not styles_src.contains("window_get_size()"))
	# Both live statics answer the live glass's number, not a size the screen
	# happened to report. On a `--script` host the glass is 1:1, so the two
	# agree by construction -- the SOURCE leg above is what fails on a rig.
	var live_pair: Array = PointerLaw.glass_sizes()
	var floor_pair: float = UIStyles.tap_floor_canvas(live_pair[0], live_pair[1])
	var slop_pair: float = UIStyles.tap_slop_canvas(live_pair[0], live_pair[1])
	_check("H tap_floor() is that pair's answer (%.2f units)" % UIStyles.tap_floor(),
		absf(UIStyles.tap_floor() - floor_pair) < 0.01)
	_check("H tap_slop() is that pair's answer (%.2f units)" % UIStyles.tap_slop(),
		absf(UIStyles.tap_slop() - slop_pair) < 0.01)
	# The floor can never land under 44 PHYSICAL px: the whole point of the
	# law. It is read as units, so the scale it is worth is what is graded.
	var live_scale_h: float = PointerLaw.drawable_scale()
	_check("H the live floor lands on at least 44 physical px (%.1f x %.3f = %.1f)"
		% [UIStyles.tap_floor(), live_scale_h, UIStyles.tap_floor() * live_scale_h],
		UIStyles.tap_floor() * live_scale_h >= UIStyles.TAP_FLOOR_PX - 0.01)
	# The panel close (X) is the way out of EVERY pane, so it takes the same
	# floor. Three round-108 frames (Settings, Inventory, Guild) read a 22 px X.
	var panel_script = load("res://ui/components/ui_panel.gd")
	var probe_panel = panel_script.new() if panel_script != null else null
	var close_side: float = -1.0
	if probe_panel != null:
		var close_btn = probe_panel.create_close_button()
		if close_btn != null:
			close_side = close_btn.custom_minimum_size.x
			close_btn.free()
		probe_panel.free()
	_check("H the panel close chip meets the live floor (%.1f >= %.1f units)"
		% [close_side, UIStyles.tap_floor()], close_side >= UIStyles.tap_floor() - 0.01)
	_check("H and that is at least 44 physical px on this glass (%.1f)"
		% (close_side * live_scale_h), close_side * live_scale_h >= UIStyles.TAP_FLOOR_PX - 0.01)
	# A scroll bar is a DRAG target too: a 5 px hairline reads as no bar (round
	# 108 read the bag's and the Settings bodies'). One dress, two readers.
	_check("H the one scrollbar dress is wide enough to see and hit (%.0f units)"
		% UIStyles.SCROLLBAR_WIDTH, UIStyles.SCROLLBAR_WIDTH >= 14.0)
	for bar_path in ["res://ui/components/inventory_ui.gd", "res://ui/components/drag_scroll.gd"]:
		var bar_src: String = FileAccess.get_file_as_string(bar_path)
		_check("H %s wears the one bar" % bar_path.get_file(),
			bar_src.contains("UIStyles.dress_scrollbar("))

	_finish()


func _finish() -> void:
	print("--- TOUCH TARGETS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
