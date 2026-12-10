## test_splash_to_play.gd - LIVE splash-to-play journey test.
## Boots the game exactly as a player would (project main scene =
## main_menu.tscn), then drives the real account flow:
##
##   main_menu -> [Start] -> login/register -> lobby [Create]
##   -> character_select -> [species] -> [class] -> [Enter World]
##   -> lobby auto-plays -> GameManager.PLAYING -> globe
##
## The shared live_journey helper addresses every control by its A11yService
## stable handle and waits on bounded predicates, not fixed timestamps.
## Guest play is retired; registration is email-bound.
##
## Then verifies the playing state end-to-end:
##   - game state == PLAYING, current scene is the globe
##   - player registered, camera + touch HUD alive
##   - camera sensitivity setting round-trips (slider -> orbit)
##   - movement input still drives the player after the full journey
##
##   cd game && xvfb-run godot --path . --script res://tests/test_splash_to_play.gd
##
## Exit 0 = every checkpoint observed. Failures print FAIL and exit 1.
extends SceneTree

const LiveJourney = preload("res://tests/support/live_journey.gd")

var _pass := 0
var _fail := 0

var _yaw_before_sens := 0.0
var _yaw_after_sens := 0.0

func _initialize() -> void:
	print("=== SPLASH-TO-PLAY JOURNEY TEST ===")
	_run.call_deferred()

func _run() -> void:
	var journey: Dictionary = await LiveJourney.enter_world(self, "planar")
	var trace: Array = journey.get("trace", [])
	_ok("main menu reached", trace.has("main_menu"))
	_ok("login reached via Start", trace.has("login"))
	_ok("lobby reached via email registration", trace.has("lobby"))
	_ok("character select reached", trace.has("character_select"))
	_ok("game state CHARACTER_SELECT", bool(journey.get("character_select_state", false)))
	if not bool(journey.get("ok", false)):
		_ok("journey reached the world", false, "(%s)" % String(journey.get("reason", "")))
		_c_summary()
		return
	_ok("journey reached the world", true)
	_c_world_loaded()
	_c_player_registered()
	_c_hud_alive()
	_c_sensitivity_set()
	await _wait_frames(30)
	_c_sensitivity_effect()
	_c_move_input()
	# Sample WHILE the key is held: the body decelerates inside one physics
	# frame of the release, so reading velocity after letting go measured
	# 0.00 m/s on a body that had really walked.
	var peak := 0.0
	for i in range(100):
		await process_frame
		peak = maxf(peak, _speed())
	_c_move_check(peak)
	_c_summary()

func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])

func _scene() -> Node:
	return current_scene

## -------------------------------------------------------------- checkpoints

func _c_world_loaded() -> void:
	print("--- journey: entering world ---")
	var s := _scene()
	# Shape-aware: the shipped default is the spherical globe
	# (synmergia/world/shape); the classic planar world is the fallback.
	var in_world: bool = s != null and s.name == "GlobeWorld"
	_ok("world scene loaded (globe)", in_world, "(scene %s)" % (s.name if s else "null"))
	var gm := root.get_node_or_null("GameManager")
	_ok("game state PLAYING",
		gm and gm.current_state == gm.GameState.PLAYING,
		"(state %s)" % gm.GameState.keys()[gm.current_state] if gm else "(no gm)")

func _c_player_registered() -> void:
	var player: Node = _player()
	_ok("player node exists in world", player != null,
		"(name %s)" % (player.name if player else "null"))
	var es := root.get_node_or_null("EntityService")
	var registered: bool = false
	var entity_count := -1
	if es and player and "entity_id" in player:
		var all = es.get_all_entities() if es.has_method("get_all_entities") else []
		entity_count = all.size() if all != null else 0
		registered = entity_count > 0
	# Shape-aware: the globe scene keeps entities planet-side (not in
	# EntityService's registry), so accept the planar registry OR a
	# stamped globe entity id.
	var globe_stamp: bool = player != null and "entity_id" in player \
		and str(player.entity_id) != ""
	_ok("player registered (EntityService or globe stamp)", registered or globe_stamp,
		"(entities %d, entity_id %s)" % [entity_count, str(player.entity_id) if player and "entity_id" in player else "?"])
	var cam_rig: bool = false
	if player != null:
		cam_rig = player.get_node_or_null("CameraPivot/Camera3D") != null \
			or ("camera_pivot" in player and player.camera_pivot.get_child_count() > 0) \
			or player.get_node_or_null("CameraPivot") != null
	_ok("camera rig present", cam_rig)

## The touch HUD follows the MOUNT GATE, not the platform: a device that
## cannot use touch controls draws none of the eleven buttons over its world
## (feedback #1). This leg asserts both halves -- a closed gate mounts nothing
## and names why, and the documented live opt-in (what a desktop player's
## Settings toggle does) mounts the HUD the rest of this journey then drives.
func _c_hud_alive() -> void:
	var hud: Node = _scene().get_node_or_null("HudLayer") if _scene() else null
	_ok("HudLayer present", hud != null)
	var im := root.get_node_or_null("InputManager")
	if im == null or not im.has_method("get_virtual_joystick"):
		_ok("InputManager exposes the touch HUD", false)
		return
	var gate: Dictionary = im.touch_hud_gate() if im.has_method("touch_hud_gate") else {}
	_ok("the touch HUD gate names its decision", String(gate.get("reason", "")) != "",
		"(capable %s, mounted %s: %s)" % [gate.get("capable"), gate.get("mounted"), gate.get("reason")])
	var mounted_at_boot: bool = im.get_virtual_joystick() != null
	var gate_wants_it: bool = bool(gate.get("capable", false)) or int(gate.get("override", -1)) == 1
	_ok("the HUD is mounted exactly when the gate wants it",
		mounted_at_boot == gate_wants_it,
		"(mounted %s, gate wants %s)" % [mounted_at_boot, gate_wants_it])
	if not mounted_at_boot:
		# The opt-in a desktop player uses (Settings > touch controls). It
		# mounts on demand and is remembered for the session, which is why
		# the gameplay gate above must not hide it again.
		im.set_touch_ui_visible(true)
	var joystick: Node = im.get_virtual_joystick()
	_ok("touch HUD instance alive", joystick != null,
		"(mode %s)" % str(im.input_mode) if "input_mode" in im else "")

func _c_sensitivity_set() -> void:
	# Round-trip: set the sensitivity value through PlayerConfig exactly
	# like SettingsPanel does, verify the live camera picks it up.
	var p := _player()
	if p == null:
		_ok("player found for sensitivity test", false)
		return
	if p.has_method("get_yaw"):
		# Planar: ThirdPersonCamera.get_yaw()
		var cam: Node = _cam()
		if cam == null:
			_ok("camera found for sensitivity test", false)
			return
		_yaw_before_sens = cam.get_yaw()
	else:
		# Globe: the body's look_yaw (orbit_camera mutates it).
		_yaw_before_sens = float(p.look_yaw) if "look_yaw" in p else 0.0
	var pc := root.get_node_or_null("PlayerConfig")
	if pc == null:
		_ok("PlayerConfig available", false)
		return
	pc.set_account_setting("camera_rotation_speed", 2.5, false)

func _c_sensitivity_effect() -> void:
	var p := _player()
	var cam := _cam()
	if p == null:
		return
	# Drive a small touch-look swipe through the same bridge the HUD uses.
	var bridge_emitted := false
	var im := root.get_node_or_null("InputManager")
	if im and im.has_method("get_virtual_joystick"):
		var joy: Node = im.get_virtual_joystick()
		if joy and joy.has_signal("camera_look"):
			joy.camera_look.emit(Vector2(80, 0))
			bridge_emitted = true
	_ok("touch-look bridge emits", bridge_emitted)
	# Where the slider lands depends on the camera family: the third-person
	# controller IS a Camera3D carrying `sensitivity`, while the globe's camera
	# is a plain Camera3D reached through the body's orbit. Reading
	# `cam.sensitivity` unconditionally threw on the globe, so the assertion
	# never ran -- a silent pass, not a check.
	if cam != null and "sensitivity" in cam:
		_ok("sensitivity applied to live camera",
			is_equal_approx(float(cam.sensitivity), 2.5), "(sens %.2f)" % float(cam.sensitivity))
	elif "look_yaw" in p:
		var moved := absf(float(p.look_yaw) - _yaw_before_sens) > 0.0001
		_ok("the slider reaches the globe camera (a swipe orbits the body)", moved,
			"(yaw %.3f -> %.3f)" % [_yaw_before_sens, float(p.look_yaw)])
	else:
		_ok("a camera owner for camera_rotation_speed is reachable", false,
			"no sensitivity property and no look_yaw")


func _c_move_input() -> void:
	# Right after the swipe, verify movement input still works (state machine
	# alive after the journey). The REAL input map is the source the body
	# polls (`test_agent_driver`'s law): one InputEventAction parsed once can be
	# gone before the next physics frame, and it is not what the body reads.
	var p: Node = _player()
	if p == null:
		_ok("player present for movement check", false)
		return
	Input.action_press("move_left")

## Shape-aware speed: the globe body moves in 3D (radial surface), the planar
## controller in 2D. Measure the horizontal plan the body actually lives in.
func _speed() -> float:
	var p := _player()
	if p == null or not ("velocity" in p):
		return 0.0
	var v: Vector3 = p.velocity
	return Vector3(v.x, 0, v.z).length() if ("look_yaw" in p) else Vector2(v.x, v.z).length()

func _c_move_check(peak: float) -> void:
	Input.action_release("move_left")
	var p := _player()
	if p == null:
		return
	var state_txt: String = p.state_machine.get_state_name() if "state_machine" in p else "globe"
	_ok("player responds to move input after journey", peak > 0.5,
		"(peak %.2f, state %s)" % [peak, state_txt])
	# Leave no touch HUD behind: the journey's opt-in was this test's, and a
	# later leg (or a rerun in the same session) must see the boot law again.
	var im := root.get_node_or_null("InputManager")
	if im != null and im.has_method("set_touch_ui_visible"):
		im.set_touch_ui_visible(false)

func _c_summary() -> void:
	print("=== JOURNEY SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)

## ------------------------------------------------------------------ helpers

func _player() -> Node:
	var s := _scene()
	if s == null:
		return null
	# Shape-aware: the globe anchors its body on the scene node (`player`);
	# older planar scenes named the child "Player".
	var p: Node = s.get_node_or_null("Player")
	if p == null:
		p = s.get("player")
	if p == null:
		p = s.get_node_or_null("GlobePlayer")
	return p

func _cam() -> Node:
	var p := _player()
	if p == null:
		return null
	if "camera_pivot" in p:
		return p.camera_pivot.get_node_or_null("Camera3D")
	return p.get_node_or_null("CameraPivot/Camera3D")
