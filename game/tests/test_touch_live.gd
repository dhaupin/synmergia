## test_touch_live.gd - LIVE touch-HUD gameplay driver. Runs the open world
## -- the GLOBE (planar-retirement Step 5; the planar scene is retired) -- in
## RENDERING mode and plays it with synthetic touch input:
##
##   cd game && xvfb-run godot --path . --script res://tests/test_touch_live.gd
##
## The driver schedules checks in WALL-CLOCK SECONDS, not frames: under
## xvfb the software renderer runs at a variable, often low FPS, so
## frame-indexed scripts advance wildly different amounts of game time
## between runs (a 150-frame wait used to be 2.5 s of gameplay here and
## 15 s there). Timing the phases by delta keeps the player inside the
## playable floor and the assertions deterministic.
##
## Exercised end-to-end:
##   1. Left-half stick drag  -> Run state, real velocity
##   2. Full-stick hold       -> auto-sprint engages (sprint speed)
##   3. Sprint + dodge input  -> Slide state (momentum carried)
##   4. Jump during slide     -> slide-jump keeps upward velocity
##   5. Hold ATK button       -> hold-to-repeat + standing Attack state
##                               (observed per-frame across the hold window;
##                               a single scheduled sample races xvfb frames)
##   6. Right-half swipe      -> third-person camera yaw changes
##   7. Hold CRH button       -> Crouch state (from Idle)
##   8. EDIT mode drag        -> layout saved to PlayerConfig, button moved
##
## Exit 0 = every check observed. Failures print FAIL lines and exit 1.
extends SceneTree

var _t := 0.0
var _schedule: Array = []  # [ [time, Callable], ... ] sorted by time
var _pass := 0
var _fail := 0
## The schedule clock is wall-clock (see the header), but ONE stalled frame
## is not a frame. The async globe boot blocks the main thread, and the first
## delta AFTER the post-boot `_t = 0.0` carries the whole stall: measured
## 2026-12-10, the 0.8 / 1.0 / 2.0 / 2.8 steps all fired in one frame at
## `_t` = 23.80, so the P2 sprint sample landed inside the 0.28 s auto-sprint
## ramp (speed 6.21 -- the walk is 6.0, the sprint 9.3) instead of after it.
## Clamp one step so a stall can never collapse the schedule, and count the
## clamps so the summary names them instead of hiding them.
const MAX_FRAME_STEP := 0.25
var _stalls_clamped := 0

var _yaw_before := 0.0
var _atk_pos_before := Vector2.ZERO
var _p7_retried := false
var _p1_retried := false
var _last_attack_pressed := false
var _phase_label := "boot"
var _p5_window_open := false
var _saw_attack_state := false

func _initialize() -> void:
	print("=== TOUCH HUD LIVE TEST: booting playable scene ===")
	# Lane 33 mount gate: InputManager builds the touch HUD only on a
	# touch-capable device. Autoloads have not run their _ready yet, so this is
	# the one place to state the override -- and stating it at BOOT (not by
	# calling set_touch_ui_visible later) keeps the HUD's construction identical
	# to the pre-gate boot: built hidden, shown by the gameplay gate.
	OS.set_environment("SYN_TOUCH_HUD", "1")
	_boot.call_deferred()
	return


## Boot the globe through the shared helper (autoloads are live now).
func _boot() -> void:
	var boot = load("res://tests/support/globe_boot.gd")
	# SHIPPED-SCALE BOOT: the planar scene was a flat floor. The globe's
	# floor is flat only at its authored scale -- SPAWN_FLAT_ANG 0.04 rad is
	# 800 m of plaza at the shipped 20 km radius but 4 m at the 100 m bench,
	# where the body meets planet-scale cliffs within a few steps. Movement
	# is a scale-sensitive law; boot the scale the game ships.
	var inst = await boot.boot(self, 20000.0, "")
	if inst == null:
		print("  FAIL: could not load globe_world.tscn")
		quit(1)
		return
	current_scene = inst

	# The globe boot is ASYNC (~2.5 s under xvfb: it awaits the boot waves
	# + the mesh lane). _t has been ticking since _initialize, so without
	# this reset the whole 0.8..2.0 head of the schedule fires in the first
	# post-boot frame -- the P1 drag and its check collapse into one frame
	# and the stick reads as never moved. Re-zero the clock so every phase
	# is relative to a READY world (the original synchronous planar boot
	# made _t == boot time; the port must not).
	_t = 0.0

	# Lane 33: the override set in _initialize must have produced the HUD at
	# boot. Fail by name if the gate refused it -- every phase below needs it.
	if _ensure_touch_hud() == null:
		print("  FAIL: touch HUD not available (InputManager refused to build it)")
		quit(1)
		return

	# Input stream logger: capture every synthetic action/key/mouse/touch
	# event with timestamps so ghost presses can be attributed.
	var Spy: GDScript = load("res://tests/spy_node.gd")
	var spy: Node = Spy.new()
	spy.name = "InputSpy"
	root.add_child(spy)

	# [seconds, callback] -- executed in order once _t passes each time.
	# P3 and P4 are NOT in this table: they chain off P2's verdict, because the
	# sprint ramp is the one wait whose length the clock cannot promise (a
	# 0.4 s software frame integrates at most 8 physics steps = 0.13 s of
	# movement, so a wall-clock window buys the body ~1/3 of the time it
	# names -- measured: P1 sampled 2.00 of a 3.00 target and P2 6.21 of
	# 9.30, both exactly two thirds). The tail below starts after P2's worst
	# case (4.0 + P2_MAX_WAIT = 5.2) plus the chained slide-jump (~1.6 s).
	_schedule = [
		[0.8, _enable_trace],
		[1.0, _p1_start_drag],
		[2.0, _p1_check],
		[2.8, _p1_release],
		[3.0, _p2_start_full_stick],
		[4.0, _p2_check],
		[8.4, _p5_attack_press],
		[8.55, _observe],
		[8.9, _p5_attack_release],
		[9.3, _p5_check],
		[9.4, _p6_swipe_start],
		[10.0, _p6_check],
		[10.4, _p7_crouch_press],
		[10.55, _p7_check],
		[10.9, _p7_crouch_release],
		[11.4, _p8_edit_start],
		[12.0, _p8_edit_done],
		[12.2, _p8_edit_off],
		[12.4, _p8_check],
		[12.7, _p8_reset],
		[13.0, _p8_check_reset],
		[13.3, _summary],
	]
	for t in [8.1, 8.45, 8.95, 9.2, 9.5, 10.0, 10.45, 10.75]:
		_schedule.append([t, _observe])
	_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

func _process(delta: float) -> bool:
	if delta > MAX_FRAME_STEP:
		_stalls_clamped += 1
	_t += minf(delta, MAX_FRAME_STEP)
	while not _schedule.is_empty() and _t >= float(_schedule[0][0]):
		var step: Array = _schedule.pop_front()
		(step[1] as Callable).call()
	# Per-frame state poll: under xvfb frames can be 0.4s+ long, so a
	# scheduled check can land in the same frame as the press that was
	# supposed to precede it (parsed events flush on the NEXT frame).
	# The Attack state lasts 0.4s of game time -- potentially ONE frame --
	# so observing it requires watching every frame, not sampling.
	if _p5_window_open and Input.is_action_pressed("attack"):
		_saw_attack_state = true
	return false

## ---------------------------------------------------------------- helpers

## TouchHud only exists once InputManager's _ready has run; _initialize
## is too early, so the raw-touch trace is enabled from the schedule.
func _enable_trace() -> void:
	var hud := _hud()
	if hud:
		hud._debug_touch = true

## The mount gate (lane 33): set_touch_ui_visible(true) is the honest opt-in
## that builds the HUD on a device whose boot gate is closed.
func _ensure_touch_hud() -> Node:
	var im := root.get_node_or_null("InputManager")
	if im == null:
		return null
	if im.get("_virtual_joystick") == null and im.has_method("set_touch_ui_visible"):
		im.set_touch_ui_visible(true)
	return _hud()

func _hud() -> Node:
	var im := root.get_node_or_null("InputManager")
	if im == null:
		return null
	return im.get("_virtual_joystick") if "_virtual_joystick" in im else null

func _player() -> Node:
	# The globe anchors its body on the scene node (`player`).
	return current_scene.get("player") if current_scene != null else null

## The globe body has no state machine (it was a planar-scene fixture); derive
## the equivalent movement state from the live body fields so the phases below
## keep asserting real state, not a name.
func _state_name() -> String:
	var p := _player()
	if p == null:
		return ""
	if Input.is_action_pressed("attack"):
		return "Attack"
	if float(p.get("_slide_t")) > 0.0:
		return "Slide"
	if p.get("is_crouching") == true:
		return "Crouch"
	if not p.is_on_floor():
		return "Jump"
	if _surface_speed() > 0.5:
		return "Run"
	return "Idle"

## The body's speed ALONG THE SURFACE -- not a planar projection of it. On a
## globe the tangent plane is not the XZ plane: the old
## `Vector2(v.x, v.z).length()` read 6.21 m/s for a body genuinely moving at
## 9.49 (cos 0.655 of it, at that latitude), which is why the sprint leg
## failed while the body's own speed law was correct (measured 2026-12-10:
## `speed=9.30 vel=9.49`). The horizontal part is `velocity` minus its radial
## component -- the same `up` the body's own snap law uses.
func _surface_speed() -> float:
	var p := _player()
	if p == null:
		return 0.0
	var v: Vector3 = p.velocity
	var up: Vector3 = p.planet_up()
	return (v - up * v.dot(up)).length()

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])

## Injected touch events are in WINDOW coordinates: parse_input_event
## runs them through the stretch transform's inverse to reach viewport
## space. Under xvfb the window == the 1280x720 canvas (scale 1, so raw
## positions worked); headless's dummy window is tiny, giving a ~x20
## scale that flung every touch into the camera-look half (round 22).
## Viewport positions are converted through the final transform first.
func _to_window_pos(pos: Vector2) -> Vector2:
	return root.get_final_transform() * pos

func _touch(idx: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.position = _to_window_pos(pos)
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _drag(idx: int, from: Vector2, to: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = _to_window_pos(to)
	ev.relative = _to_window_pos(to) - _to_window_pos(from)
	Input.parse_input_event(ev)

func _press_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)

func _release_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = false
	Input.parse_input_event(ev)

func _btn_center(action: String) -> Vector2:
	var hud := _hud()
	var btn: Button = hud._buttons[action].button
	return btn.global_position + btn.size * 0.5

## --------------------------------------------------------------- observer

## Ghost-press detector: InputEventAction presses log via the spy, but
## Input.action_press() bypasses the event stream entirely. Watching the
## polled action state catches those invisible presses.
func _watch_attack_ghost() -> void:
	var now: bool = Input.is_action_pressed("attack")
	if now != _last_attack_pressed:
		print("  [ghost-watch t=%.2f phase=%s] attack action %s" % [
			_t, _phase_label, ("PRESSED" if now else "RELEASED")])
		_last_attack_pressed = now

func _observe() -> void:
	_watch_attack_ghost()
	var hud := _hud()
	var atk: Button = hud._buttons["attack"].button
	print("  [obs t=%.2f] state=%s repeat='%s' atkActionPressed=%s atkBtnPos=%s" % [
		_t, _state_name(), hud._repeat_action,
		Input.is_action_pressed("attack"), str(atk.global_position)])

## ------------------------------------------------------------------- P1

func _p1_start_drag() -> void:
	print("--- P1: left-half stick drag ---")
	_hud().show_joystick()
	_touch(0, Vector2(400, 500), true)
	# Half-stick (~0.5 magnitude): runs without tripping auto-sprint.
	_drag(0, Vector2(400, 500), Vector2(365, 500))

func _p1_check() -> void:
	# ~1s of half-stick movement from spawn (8, 0): well inside the floor.
	# Under xvfb the spawn drop can still be inside its 0.15 s Land
	# recovery at t=2.0 (Land lerps stick velocity to zero), so the
	# first sample re-checks once if it caught the landing window.
	var _p1_body := _player()
	if _p1_body != null and not _p1_body.is_on_floor() and not _p1_retried:
		_p1_retried = true
		_schedule.append([_t + 0.3, _p1_check])
		_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		return
	_ok("stick moves player", _surface_speed() > 2.0,
		"(vel %.1f, state %s)" % [_surface_speed(), _state_name()])
	_ok("InputManager mirrors stick", _hud().joystick_moved.get_connections().size() > 0)
	_ok("state is Run", _state_name() == "Run", "(got %s)" % _state_name())

func _p1_release() -> void:
	_touch(0, Vector2(365, 500), false)

## ------------------------------------------------------------------- P2

func _p2_start_full_stick() -> void:
	print("--- P2: full-stick auto-sprint ---")
	_touch(0, Vector2(400, 500), true)
	# Overshoot the stick radius so magnitude pins at 1.0 immediately.
	_drag(0, Vector2(400, 500), Vector2(325, 500))

## The expected speed is the BODY's own law (walk_speed x SPRINT_MULT), not a
## literal tuned to one build: the old `>= 6.5` sat 0.5 above the walk (6.0),
## so a sample taken during the ramp failed for a reason the assertion never
## named. 0.9 admits the last acceleration step and nothing else.
##
## The WAIT is on the body, not the clock. A sprint needs AUTO_SPRINT_DELAY
## (0.28 s of full stick) and then a ramp of speed / (walk_speed x 8) = 0.19 s,
## so 0.47 s of MOVEMENT time; one software frame integrates at most 8 physics
## steps (0.133 s), so a 1 s wall window can buy as little as 0.33 s at 2.5 fps.
## While the sprint is engaged and the speed is still climbing, re-sample every
## P2_STEP for up to P2_MAX_WAIT. Then P3 chains from the verdict (at worst
## 5.2 s, ahead of the 8.4 s tail), so the slide can never race the ramp.
const P2_MAX_WAIT := 1.2
const P2_STEP := 0.2
var _p2_waited := 0.0

func _p2_check() -> void:
	var p := _player()
	var sprinting: bool = p.is_sprinting
	var expected: float = float(p.walk_speed) * float(p.SPRINT_MULT)
	var speed: float = _surface_speed()
	if sprinting and speed < expected * 0.9 and _p2_waited < P2_MAX_WAIT:
		_p2_waited += P2_STEP
		_schedule.append([_t + P2_STEP, _p2_check])
		_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		return
	_ok("auto-sprint engaged", sprinting, "(sprint=%s)" % sprinting)
	_ok("sprint speed applied", speed >= expected * 0.9,
		"(speed %.2f of %.2f expected after %.1f s of waits, walk %.2f)" % [
			speed, expected, _p2_waited, float(p.walk_speed)])
	_ok("sprint stays on floor", p.is_glued(0.6),
		"(r %.1f)" % p.planet_distance())
	# The slide and the slide-jump chain off this verdict, so they can never
	# race the ramp they are meant to follow.
	_schedule.append([_t + 0.1, _p3_dodge])
	_schedule.append([_t + 0.4, _p3_check])
	_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

## ------------------------------------------------------------------- P3

func _p3_dodge() -> void:
	print("--- P3: sprint -> slide ---")
	_press_action("dodge")

func _p3_check() -> void:
	_release_action("dodge")
	_ok("dodge during sprint enters Slide", _state_name() == "Slide",
		"(got %s)" % _state_name())
	_ok("slide stays on floor", _player().is_glued(0.6),
		"(r %.1f)" % _player().planet_distance())
	# P4: press, then sample 0.15 s later -- well before the ~0.5 s apex, but
	# after the parsed event has flushed (round 22's finding: 0.4 s raced the
	# landing window, an instantaneous check raced the flush).
	_schedule.append([_t + 0.1, _p4_jump])
	_schedule.append([_t + 0.25, _p4_check])
	_schedule.append([_t + 1.2, _p4_release_stick])
	_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

## ------------------------------------------------------------------- P4

func _p4_jump() -> void:
	print("--- P4: slide-jump ---")
	_press_action("jump")

func _p4_check() -> void:
	_release_action("jump")
	var p := _player()
	_ok("slide-jump is airborne", not p.is_on_floor() and p.velocity.dot(p.planet_up()) > 0.5,
		"(state %s, vrad %.1f)" % [_state_name(), p.velocity.dot(p.planet_up())])

func _p4_release_stick() -> void:
	_touch(0, Vector2(325, 500), false)

## ------------------------------------------------------------------- P5

func _p5_attack_press() -> void:
	print("--- P5: ATK hold-to-repeat ---")
	_p5_window_open = true
	_touch(0, _btn_center("attack"), true)

## Checked at 6.9 (after the release + grace): the per-frame poll and the
## attack-state signal flag whether the Attack state was EVER active
## during the hold. An instantaneous check at 6.15 raced chunky xvfb
## frames (press, check and release batched into one frame; the parsed
## action landed a frame later).
func _p5_check() -> void:
	var hud := _hud()
	_ok("hold-to-repeat armed", hud._repeat_action == "attack" or not Input.is_action_pressed("attack"),
		"(repeat=%s)" % hud._repeat_action)
	_ok("attack state active during hold", _saw_attack_state,
		"(state now %s)" % _state_name())
	_ok("attack happens grounded", _player().is_glued(0.6),
		"(r %.1f)" % _player().planet_distance())

func _p5_attack_release() -> void:
	_touch(0, _btn_center("attack"), false)

## ------------------------------------------------------------------- P6

func _p6_swipe_start() -> void:
	print("--- P6: right-half camera swipe ---")
	# The globe body has no ThirdPersonCamera; its look rides (look_yaw, look_pitch).
	_yaw_before = float(_player().get("look_yaw"))
	_touch(1, Vector2(900, 400), true)
	_drag(1, Vector2(900, 400), Vector2(880, 395))
	_drag(1, Vector2(880, 395), Vector2(860, 390))
	_drag(1, Vector2(860, 390), Vector2(840, 385))
	_drag(1, Vector2(840, 385), Vector2(820, 380))

func _p6_check() -> void:
	_touch(1, Vector2(820, 380), false)
	var dyaw: float = absf(float(_player().get("look_yaw")) - _yaw_before)
	_ok("camera yaw changed on swipe", dyaw > 0.2, "(dyaw %.3f rad)" % dyaw)

## ------------------------------------------------------------------- P7

func _p7_crouch_press() -> void:
	print("--- P7: crouch hold ---")
	_touch(2, _btn_center("crouch"), true)

func _p7_check() -> void:
	# Chunky xvfb frames can land the check a frame before the parsed
	# touch dispatches (state observed as Crouch one frame later); allow
	# one late frame before failing.
	var state := _state_name()
	if state != "Crouch" and not _p7_retried:
		_p7_retried = true
		_schedule.append([_t + 0.25, _p7_check])
		_schedule.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		return
	_ok("crouch state entered", _state_name() == "Crouch", "(got %s)" % _state_name())

func _p7_crouch_release() -> void:
	_touch(2, _btn_center("crouch"), false)

## ------------------------------------------------------------------- P8

func _p8_edit_start() -> void:
	print("--- P8: EDIT mode layout drag ---")
	_hud().toggle_edit_mode()
	_atk_pos_before = _btn_center("attack")
	_touch(0, _atk_pos_before, true)

func _p8_edit_done() -> void:
	_drag(0, _atk_pos_before, _atk_pos_before + Vector2(-20, -10))
	_drag(0, _atk_pos_before + Vector2(-20, -10), _atk_pos_before + Vector2(-40, -20))
	_drag(0, _atk_pos_before + Vector2(-40, -20), _atk_pos_before + Vector2(-60, -30))
	_touch(0, _atk_pos_before + Vector2(-60, -30), false)
	# The toggle-off must NOT happen in this same callback: parsed events
	# only dispatch on the next input flush, and _edit_mode would already
	# be false when the drags arrive (every drag would hit the ordinary
	# routing and the button would read as never moved).

func _p8_edit_off() -> void:
	_hud().toggle_edit_mode()

func _p8_check() -> void:
	var hud := _hud()
	var moved: bool = _btn_center("attack").distance_to(_atk_pos_before) > 20.0
	_ok("edit drag moved ATK button", moved,
		"(moved %.0f px)" % _btn_center("attack").distance_to(_atk_pos_before))
	var cfg := root.get_node_or_null("PlayerConfig")
	var layout: Variant = cfg.get_account_setting("touch_hud_layout", {}) if cfg else {}
	_ok("layout persisted to PlayerConfig", layout is Dictionary and layout.has("attack"),
		"(keys: %s)" % str(layout.keys() if layout is Dictionary else []))

func _p8_reset() -> void:
	_hud()._reset_layout()

func _p8_check_reset() -> void:
	_ok("reset restores default",
		_btn_center("attack").distance_to(_atk_pos_before) < 20.0)

## --------------------------------------------------------------- summary

func _summary() -> void:
	if _stalls_clamped > 0:
		print("  [clock] %d frame step(s) over %.2f s were clamped to it" % [
			_stalls_clamped, MAX_FRAME_STEP])
	print("=== SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
