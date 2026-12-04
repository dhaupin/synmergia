## test_camera_settings - the four Controls/Gameplay settings that used to be
## dead writes, proved on the REAL camera and the REAL targeting manager.
##
## The defect class: the settings panel authored the row, nothing read the key,
## so the control saved a value and changed nothing.
##   mouse_sensitivity -> the player camera's mouse-look scale (composed with
##                        the Camera Rotation Speed slider, not overriding it)
##   camera_mode       -> three authored frames of the one camera, with an
##                        out-of-range index refused to FOLLOW BY NAME
##   screen_shake      -> the ONE gate on add_shake() and the drawn wobble
##   auto_attack       -> the nearest-hostile acquisition an untargeted attack
##                        asks for, through the existing nearest path
## Every write uses save=false so a test run cannot leave a dirty account.
##
##   sh ./scripts/godot_test_runner.sh test_camera_settings -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const CameraScript = preload("res://entities/player/camera/third_person_camera.gd")
const TargetingScript = preload("res://core/targeting/targeting_manager.gd")
const Entity = preload("res://core/entities/entity.gd")

var _pass := 0
var _fail := 0
var _pc: Node = null


func _initialize() -> void:
	print("=== CAMERA SETTINGS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("PlayerConfig autoload present", _pc != null)
	if _pc == null:
		_finish()
		return
	await _test_mouse_sensitivity()
	await _test_camera_mode()
	await _test_screen_shake()
	await _test_auto_attack()
	await _finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write_setting(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


## A camera under its own body, so two cameras can be compared without one
## moving the other's target.
func _make_camera(body_name: String) -> Dictionary:
	var body := Node3D.new()
	body.name = body_name
	root.add_child(body)
	var cam = CameraScript.new()
	body.add_child(cam)
	return {"body": body, "camera": cam}


## --- mouse_sensitivity -----------------------------------------------------

## The look path is rotation_speed * sensitivity * mouse_sensitivity. Both
## sliders compose: neither silently overrides the other, and a drag of the
## same pixel distance turns twice as far at 2.0 as at 1.0.
func _test_mouse_sensitivity() -> void:
	print("--- mouse_sensitivity -> ThirdPersonCamera ---")
	_write_setting("camera_rotation_speed", 1.0)
	_write_setting("mouse_sensitivity", 1.0)
	var rig := _make_camera("SensitivityBody")
	await process_frame
	var cam = rig["camera"]
	_ok("a fresh camera boots at the authored 1.0x",
		absf(float(cam.mouse_sensitivity) - 1.0) < 0.001,
		"mouse_sensitivity=%s" % str(cam.mouse_sensitivity))

	_write_setting("mouse_sensitivity", 1.0)
	cam._on_setting_changed(0, "mouse_sensitivity", 1.0)
	var slow: float = _drag_yaw_delta(cam, 40.0)
	_write_setting("mouse_sensitivity", 2.0)
	cam._on_setting_changed(0, "mouse_sensitivity", 2.0)
	var fast: float = _drag_yaw_delta(cam, 40.0)
	_ok("the mouse slider doubles the same drag", absf(fast - slow * 2.0) < 0.0001,
		"1.0x=%s 2.0x=%s" % [str(slow), str(fast)])

	# The composition leg: the rotation-speed slider and the mouse slider are
	# multipliers on the same product, so 1.5 * 2.0 is 3.0 -- not "the last one
	# written wins".
	_write_setting("camera_rotation_speed", 1.5)
	_write_setting("mouse_sensitivity", 2.0)
	cam._on_setting_changed(0, "camera_rotation_speed", 1.5)
	cam._on_setting_changed(0, "mouse_sensitivity", 2.0)
	_ok("the two look sliders compose, not override", absf(float(cam.look_scale()) - 3.0) < 0.001,
		"look_scale=%s" % str(cam.look_scale()))

	_write_setting("camera_rotation_speed", 1.0)
	_write_setting("mouse_sensitivity", 1.0)
	rig["body"].queue_free()
	await process_frame


## One synthetic right-drag of `pixels` on a stationary camera; returns how far
## yaw moved. The camera must be in the dragging state for _input to orbit.
func _drag_yaw_delta(cam, pixels: float) -> float:
	cam.reset_rotation()
	cam.set("_dragging", true)
	cam.set("_last_mouse", Vector2.ZERO)
	var evt := InputEventMouseMotion.new()
	evt.position = Vector2(pixels, 0.0)
	var before: float = float(cam.get_yaw())
	cam._input(evt)
	cam.set("_dragging", false)
	return absf(float(cam.get_yaw()) - before)


## --- camera_mode -----------------------------------------------------------

## Three real frames of the same camera, each distinct, and an index the build
## does not know refuses to FOLLOW with the reason named.
func _test_camera_mode() -> void:
	print("--- camera_mode -> ThirdPersonCamera ---")
	_write_setting("camera_mode", 0)
	var rig := _make_camera("ModeBody")
	await process_frame
	var cam = rig["camera"]
	_ok("a fresh camera boots in follow", int(cam.camera_mode) == int(cam.CAMERA_MODE_FOLLOW),
		"camera_mode=%d" % int(cam.camera_mode))

	var follow: Dictionary = cam.frame_for_mode(cam.CAMERA_MODE_FOLLOW)
	var action: Dictionary = cam.frame_for_mode(cam.CAMERA_MODE_ACTION)
	var fixed: Dictionary = cam.frame_for_mode(cam.CAMERA_MODE_FIXED)
	_ok("follow is the over-the-shoulder frame", float(follow["shoulder"]) > 0.0,
		"shoulder=%s" % str(follow["shoulder"]))
	_ok("action is the centred frame", absf(float(action["shoulder"])) < 0.001)
	_ok("follow and action are not the same framing", follow != action)
	_ok("fixed is rigid", bool(fixed["rigid"]) and float(fixed["smoothing_mult"]) == 0.0)
	_ok("fixed refuses zoom", not bool(fixed["zoom"]))
	_ok("fixed keeps its frame while aiming", not bool(fixed["aim_framing"]))
	_ok("the three frames are three distinct dictionaries",
		follow != action and action != fixed and follow != fixed)

	# The behavioural leg: the SAME camera under the SAME body lands somewhere
	# else in action than in follow, because the shoulder offset is the frame.
	_write_setting("camera_mode", 0)
	cam._on_setting_changed(0, "camera_mode", 0)
	for i in range(4):
		cam._update_camera(0.05)
	var follow_pos: Vector3 = cam.global_position
	_write_setting("camera_mode", 1)
	cam._on_setting_changed(0, "camera_mode", 1)
	for i in range(4):
		cam._update_camera(0.05)
	var action_pos: Vector3 = cam.global_position
	_ok("switching to action actually reframes the camera",
		follow_pos.distance_to(action_pos) > 0.2,
		"follow=%s action=%s" % [str(follow_pos), str(action_pos)])

	# FIXED holds its distance: a wheel step is refused there and honoured in
	# follow (the negative control -- the same call, one mode apart).
	_write_setting("camera_mode", 2)
	cam._on_setting_changed(0, "camera_mode", 2)
	cam.current_distance = 5.0
	cam.set("_wheel_accum", 1.0)
	cam._apply_zoom()
	_ok("fixed refuses a wheel zoom", absf(float(cam.current_distance) - 5.0) < 0.001,
		"distance=%s" % str(cam.current_distance))
	_write_setting("camera_mode", 0)
	cam._on_setting_changed(0, "camera_mode", 0)
	cam.current_distance = 5.0
	cam.set("_wheel_accum", 1.0)
	cam._apply_zoom()
	_ok("follow honours the same wheel step", absf(float(cam.current_distance) - 6.0) < 0.001,
		"distance=%s" % str(cam.current_distance))

	# An index the build does not know is a NAMED refusal, not a fourth mode.
	_write_setting("camera_mode", 7)
	cam._on_setting_changed(0, "camera_mode", 7)
	_ok("an unknown index falls back to follow", int(cam.camera_mode) == int(cam.CAMERA_MODE_FOLLOW))
	_ok("and the refusal is named", String(cam.last_mode_refusal) != "",
		"refusal=%s" % String(cam.last_mode_refusal))
	cam._on_setting_changed(0, "camera_mode", 0)
	_ok("a known index clears the refusal", String(cam.last_mode_refusal) == "")

	_write_setting("camera_mode", 0)
	rig["body"].queue_free()
	await process_frame


## --- screen_shake ----------------------------------------------------------

## Off is a refusal (nothing queued, any shake in flight dropped) and on is a
## real offset in the drawn position -- measured against a twin camera that
## followed the identical path with shake off.
func _test_screen_shake() -> void:
	print("--- screen_shake -> ThirdPersonCamera ---")
	# Two twins off ONE store. PlayerConfig broadcasts a change to every
	# connected camera, so the disabled twin is switched off directly (not by
	# a write) while the store still says on -- that keeps the live-broadcast
	# legs later on an actual change instead of a no-op re-write.
	_write_setting("screen_shake", true)
	var on_rig := _make_camera("ShakeOnBody")
	var off_rig := _make_camera("ShakeOffBody")
	await process_frame
	var on_cam = on_rig["camera"]
	var off_cam = off_rig["camera"]
	_ok("shake boots enabled from the authored setting", bool(on_cam.screen_shake_enabled))
	_ok("both twins boot from the same setting", bool(off_cam.screen_shake_enabled))

	off_cam._on_setting_changed(0, "screen_shake", false)
	_ok("a camera told it is off refuses", not bool(off_cam.screen_shake_enabled))

	_ok("a disabled shake is refused", not off_cam.add_shake(0.2),
		"add_shake returned false")
	_ok("a disabled shake stays refused in flight", not off_cam.is_shaking())
	_ok("an enabled shake is granted", on_cam.add_shake(0.2))
	_ok("and it is in flight", on_cam.is_shaking())

	on_cam._update_camera(0.016)
	off_cam._update_camera(0.016)
	var gap: float = on_cam.global_position.distance_to(off_cam.global_position)
	_ok("the shake moves the drawn camera", gap > 0.001, "gap=%s" % str(gap))

	# Off mid-flight must drop what is already shaking. The broadcast alone is
	# the delivery path here -- no manual call -- so this leg also proves the
	# live setting_changed hook the panel relies on.
	_write_setting("screen_shake", false)
	_ok("turning it off drops the shake in flight", not on_cam.is_shaking())
	# And a camera built while it is off boots off (the boot half of the same
	# setting, on a fresh instance).
	var late_rig := _make_camera("ShakeLateBody")
	await process_frame
	_ok("a camera built while it is off boots off",
		not bool(late_rig["camera"].screen_shake_enabled))
	late_rig["body"].queue_free()

	# And it decays on its own rather than sitting at a permanent offset.
	_write_setting("screen_shake", true)
	on_cam.add_shake(0.2)
	for i in range(20):
		on_cam._update_camera(0.05)
	_ok("a granted shake decays to rest", not on_cam.is_shaking())

	_write_setting("screen_shake", true)
	on_rig["body"].queue_free()
	off_rig["body"].queue_free()
	await process_frame


## --- auto_attack -----------------------------------------------------------

## An untargeted attack asks acquire_nearest_hostile_for_attack(). Off answers
## null no matter what is standing in reach; on answers the NEAREST hostile
## through the existing nearest path; nothing in reach answers null either way.
func _test_auto_attack() -> void:
	print("--- auto_attack -> TargetingManager ---")
	var tm = TargetingScript.new()
	tm.name = "CameraSettingsTargeting"
	root.add_child(tm)
	await process_frame

	var near_body := Node3D.new()
	near_body.name = "NearWolf"
	root.add_child(near_body)
	near_body.global_position = Vector3(3, 0, 0)
	var far_body := Node3D.new()
	far_body.name = "FarBear"
	root.add_child(far_body)
	far_body.global_position = Vector3(9, 0, 0)
	tm.register_targetable("enemy_near", "enemy", near_body, "Wolf",
		Vector3(3, 0, 0), Entity.EntityType.ENEMY)
	tm.register_targetable("enemy_far", "enemy", far_body, "Bear",
		Vector3(9, 0, 0), Entity.EntityType.ENEMY)

	_write_setting("auto_attack", false)
	_ok("off reads off", not tm.auto_attack_enabled())
	_ok("off refuses to acquire, with a hostile in reach",
		tm.acquire_nearest_hostile_for_attack(Vector3.ZERO) == null)

	_write_setting("auto_attack", true)
	_ok("on reads on", tm.auto_attack_enabled())
	var acquired = tm.acquire_nearest_hostile_for_attack(Vector3.ZERO)
	_ok("on acquires the nearest hostile", acquired != null and acquired.id == "enemy_near",
		"id=%s" % (acquired.id if acquired != null else "<none>"))

	# The distance is real, not a table walk: from beyond the reach nothing is
	# returned even with the switch on.
	_ok("nothing in reach refuses even when on",
		tm.acquire_nearest_hostile_for_attack(Vector3(200, 0, 0)) == null)
	var close = tm.acquire_nearest_hostile_for_attack(Vector3(8, 0, 0), 3.0)
	_ok("the nearest IN REACH wins from another spot",
		close != null and close.id == "enemy_far",
		"id=%s" % (close.id if close != null else "<none>"))

	_write_setting("auto_attack", false)
	near_body.queue_free()
	far_body.queue_free()
	tm.queue_free()
	await process_frame


func _finish() -> void:
	# Leave the account store clean for whatever runs next.
	if _pc != null:
		_write_setting("camera_rotation_speed", 1.0)
		_write_setting("mouse_sensitivity", 1.0)
		_write_setting("camera_mode", 0)
		_write_setting("screen_shake", true)
		_write_setting("auto_attack", false)
	print("=== CAMERA SETTINGS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
