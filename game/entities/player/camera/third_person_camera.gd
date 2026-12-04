## ThirdPersonCamera - COD Mobile-style 3rd person follow camera.
## Shoulder offset, mouse/touch orbit, wheel/pinch zoom, and a GUI-hover
## guard so a drag starting on HUD controls never spins the camera.
extends Camera3D
class_name ThirdPersonCamera

@export var distance: float = 5.5
@export var height: float = 1.7
@export var shoulder_offset: float = 0.9  # right-side over-the-shoulder frame
@export var rotation_speed: float = 0.003
@export var follow_smoothness: float = 12.0
@export var min_pitch: float = -55.0
@export var max_pitch: float = 70.0
@export var min_distance: float = 2.5
@export var max_distance: float = 10.0
@export var aim_distance: float = 3.0
@export var aim_height: float = 1.55
@export var aim_shoulder: float = 0.55
@export var aim_fov: float = 55.0

var target: Node3D
var yaw: float = 0.0
var pitch: float = 18.0
var current_distance: float = 6.0
var is_aiming: bool = false

# User settings (PlayerConfig-backed; live-updated via setting_changed).
# sensitivity is the "Camera Rotation Speed" slider (0.5..3.0).
var sensitivity: float = 1.0
## The mouse's OWN multiplier (Settings > Controls > Mouse Sensitivity,
## 0.1..3.0, 1.0 neutral). Two sliders both claimed look speed with no stated
## relationship, so one silently overrode the other: the look path is now
## `rotation_speed * sensitivity * mouse_sensitivity`. rotation_speed stays the
## base rad/px constant, `sensitivity` is the rotation-speed slider, and this
## is the mouse multiplier. All three compose; 1.0 is neutral for both sliders.
var mouse_sensitivity: float = 1.0
var invert_x: bool = false
var invert_y: bool = false

## The three authored camera frames (Settings > Controls > Camera Mode).
## Each one is a real, reachable framing of the SAME camera -- no mode swaps
## the camera out, and an unknown index refuses to FOLLOW BY NAME instead of
## silently becoming a fourth mode.
const CAMERA_MODE_FOLLOW: int = 0    # over-the-shoulder, smoothed, zoomable
const CAMERA_MODE_ACTION: int = 1    # centred behind the body, snappier
const CAMERA_MODE_FIXED: int = 2     # rigid frame: no smoothing, no zoom,
                                     # aiming does not reframe it
const CAMERA_MODE_NAMES: Array = ["follow", "action", "fixed"]
var camera_mode: int = CAMERA_MODE_FOLLOW
## Why the last camera_mode was refused ("" = it was a known frame). Named,
## so a bad saved row reports itself instead of looking like a fourth mode.
var last_mode_refusal: String = ""

## Screen shake: the ONE gate the camera's shake uses (Settings >
## Accessibility > Screen Shake). A shake is asked for in METRES of wobble;
## off means add_shake() refuses and any shake in flight is dropped.
const SHAKE_DECAY: float = 6.0
var screen_shake_enabled: bool = true
var _shake_amount: float = 0.0
var _shake_time: float = 0.0

var _dragging: bool = false
var _last_mouse: Vector2 = Vector2.ZERO
var _default_fov: float = 70.0
var _wheel_accum: float = 0.0

## Runtime autoload lookups (script-mode-safe; the bare identifiers fail
## compile when autoloads are absent -- script mode has no autoloads, and this
## script is preloaded by the camera probe there).
func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _ready() -> void:
	target = get_parent()
	if not target:
		if _glog() != null:
			_glog().warn("ThirdPersonCamera: No target (parent) found")
	_default_fov = fov
	current_distance = distance
	_apply_user_settings()
	var pc := _player_config()
	if pc != null and not pc.is_connected("setting_changed", _on_setting_changed):
		pc.connect("setting_changed", _on_setting_changed)

## Pull the saved camera settings. rotation_speed stays the base rad/px
## constant; the slider (0.5..3.0, default 1.0) scales both the mouse
## path and the touch bridge in world_playable.
##
## FOV + distance were read nowhere before: the sliders saved values
## that the camera silently ignored. FOV maps to the camera's base
## (_default_fov, used whenever not aiming); distance maps to
## current_distance and widens max_distance so a saved 30.0 is
## reachable again after zooming.
func _apply_user_settings() -> void:
	var pc := _player_config()
	if pc == null:
		return
	sensitivity = float(pc.get_account_setting("camera_rotation_speed", 1.0))
	mouse_sensitivity = clampf(float(pc.get_account_setting("mouse_sensitivity", 1.0)), 0.1, 3.0)
	camera_mode = resolve_camera_mode(int(pc.get_account_setting("camera_mode", CAMERA_MODE_FOLLOW)))
	screen_shake_enabled = bool(pc.get_account_setting("screen_shake", true))
	invert_x = bool(pc.get_account_setting("invert_x_axis", false))
	invert_y = bool(pc.get_account_setting("invert_y_axis", false))
	var saved_fov: Variant = pc.get_account_setting("camera_fov", 0)
	if saved_fov != null and int(saved_fov) > 0:
		_default_fov = float(clampf(int(saved_fov), 60, 110))
		fov = _default_fov
	var saved_dist: Variant = pc.get_account_setting("camera_distance", 0.0)
	if saved_dist != null and float(saved_dist) > 0.0:
		current_distance = clampf(float(saved_dist), min_distance, 30.0)
		max_distance = maxf(max_distance, current_distance)
	follow_smoothness = 12.0 if bool(pc.get_account_setting("camera_smoothing", true)) else 4.0

func _on_setting_changed(_cat: int, key: String, value: Variant) -> void:
	match key:
		"camera_rotation_speed":
			sensitivity = float(value)
		"mouse_sensitivity":
			mouse_sensitivity = clampf(float(value), 0.1, 3.0)
		"camera_mode":
			camera_mode = resolve_camera_mode(int(value))
		"screen_shake":
			screen_shake_enabled = bool(value)
			if not screen_shake_enabled:
				_shake_amount = 0.0
		"invert_x_axis":
			invert_x = bool(value)
		"invert_y_axis":
			invert_y = bool(value)
		"camera_fov":
			var v := float(clampf(int(value), 60, 110))
			_default_fov = v
			fov = v
		"camera_distance":
			var d := clampf(float(value), min_distance, 30.0)
			current_distance = d
			max_distance = maxf(max_distance, d)
		"camera_smoothing":
			# Slider semantics: higher = snappier follow. The toggle saves a
			# bool; map it to the canonical smoothing presets (off = loose
			# 4.0, on = default 12.0) instead of being ignored.
			follow_smoothness = 12.0 if bool(value) else 4.0

func _input(event: InputEvent) -> void:
	if not is_instance_valid(target):
		return

	# Mouse orbit (right-button drag), with a GUI guard: when the press
	# starts over a Control, the camera must ignore the whole drag.
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				if not _is_mouse_over_gui(event.position):
					_dragging = true
					_last_mouse = event.position
			else:
				_dragging = false
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_wheel_accum -= 0.5
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel_accum += 0.5
		_apply_zoom()

	if event is InputEventMouseMotion and _dragging:
		var rel: Vector2 = event.position - _last_mouse
		_last_mouse = event.position
		# 1.0x (not the legacy *60) keeps the mouse path at the same
		# rad/px as the touch bridge; both scale by the composed look scale.
		orbit(rel * rotation_speed * look_scale())

	# Aim mode (right mouse button hold).
	is_aiming = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	# Touch orbit is owned by the TouchHud (which routes right-half drags
	# through InputManager -> world_playable bridge into orbit()); this
	# camera must NOT also consume ScreenDrag or every swipe rotates twice.

	# Touch pinch zoom (two-finger gesture reported by the viewport). The
	# FIXED frame holds its distance, so a zoom gesture is refused there too.
	if event is InputEventMagnifyGesture and zoom_allowed():
		current_distance = clampf(
			current_distance / event.factor, min_distance, max_distance)

func _is_mouse_over_gui(pos: Vector2) -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var over: Control = vp.gui_get_hovered_control()
	if over == null:
		# Hover tracking can lag the press by a frame; fall back to a
		# focus check so clicks inside a text field never spin the view.
		over = vp.gui_get_focus_owner()
	return over != null

func orbit(delta: Vector2) -> void:
	var dx: float = -delta.x if invert_x else delta.x
	var dy: float = -delta.y if invert_y else delta.y
	yaw -= dx
	pitch -= dy
	pitch = clampf(pitch, min_pitch, max_pitch)

func _apply_zoom() -> void:
	if _wheel_accum == 0.0:
		return
	if not zoom_allowed():
		_wheel_accum = 0.0
		return
	current_distance = clampf(current_distance + _wheel_accum, min_distance, max_distance)
	_wheel_accum = 0.0

## The composed look multiplier the mouse path scales by. One expression, so
## the two sliders' relationship is stated in a single place.
func look_scale() -> float:
	return sensitivity * mouse_sensitivity

## Only the FIXED frame refuses zoom; the other two follow the saved distance.
func zoom_allowed() -> bool:
	return bool(frame_for_mode(camera_mode).get("zoom", true))

## A known camera-mode index, or FOLLOW with the refusal named. A saved row
## can be an index a future build retired, and "3" is not a fourth framing.
func resolve_camera_mode(raw: int) -> int:
	if raw >= 0 and raw < CAMERA_MODE_NAMES.size():
		last_mode_refusal = ""
		return raw
	last_mode_refusal = "camera_mode %d is not a frame (0 follow, 1 action, 2 fixed)" % raw
	if _glog() != null:
		_glog().warn("ThirdPersonCamera: %s; using follow" % last_mode_refusal)
	return CAMERA_MODE_FOLLOW

## The framing a mode authors. Pure (no state written), so a caller and a test
## can ask what a mode MEANS without running a physics frame.
##   shoulder       view-space side offset in metres
##   height         pivot height above the body origin
##   smoothing_mult follow-smoothing multiplier (0.0 = rigid)
##   rigid          snap instead of lerp (no smoothing at all)
##   aim_framing    whether aiming narrows the frame (distance + eye + FOV)
##   zoom           whether wheel/pinch may change distance
func frame_for_mode(mode: int) -> Dictionary:
	match mode:
		CAMERA_MODE_ACTION:
			return {
				"shoulder": 0.0, "height": height, "smoothing_mult": 1.35,
				"rigid": false, "aim_framing": true, "zoom": true,
			}
		CAMERA_MODE_FIXED:
			return {
				"shoulder": 0.0, "height": height + 0.25, "smoothing_mult": 0.0,
				"rigid": true, "aim_framing": false, "zoom": false,
			}
		_:
			return {
				"shoulder": shoulder_offset, "height": height, "smoothing_mult": 1.0,
				"rigid": false, "aim_framing": true, "zoom": true,
			}

## Ask for a screen shake of `amount` metres of wobble. FALSE is the honest
## answer when the player switched shake off: nothing is queued, and a shake
## already in flight is dropped the moment the toggle lands.
func add_shake(amount: float) -> bool:
	if not screen_shake_enabled or amount <= 0.0:
		return false
	_shake_amount = clampf(_shake_amount + amount, 0.0, 0.5)
	return true

func is_shaking() -> bool:
	return _shake_amount > 0.0

func _physics_process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	_update_camera(delta)

func _update_camera(delta: float) -> void:
	var pitch_rad := deg_to_rad(pitch)
	var yaw_rad := deg_to_rad(yaw)

	# The frame this mode authors, and whether the aim narrowing applies.
	var frame := frame_for_mode(camera_mode)
	var aim_frame: bool = is_aiming and bool(frame.get("aim_framing", true))
	var frame_height := float(frame.get("height", height))

	# Orbit offset around the pivot.
	var offset := Vector3.ZERO
	offset.x = sin(yaw_rad) * cos(pitch_rad)
	offset.y = sin(pitch_rad)
	offset.z = -cos(yaw_rad) * cos(pitch_rad)
	offset = offset.normalized()

	# Pivot at the player's upper body; camera keeps a level horizon
	# reference so the shoulder offset is applied in view space.
	var pivot := target.global_position + Vector3(0, frame_height, 0)
	var shoulder := aim_shoulder if aim_frame else float(frame.get("shoulder", shoulder_offset))
	var dist := aim_distance if aim_frame else current_distance
	var eye_height := aim_height if aim_frame else frame_height

	# Shift the pivot sideways in view space for the over-the-shoulder frame.
	var right := Vector3(cos(yaw_rad), 0.0, sin(yaw_rad))
	pivot += right * shoulder

	var desired_position := pivot + offset * dist
	desired_position.y = maxf(desired_position.y, pivot.y - dist * 0.25 + eye_height * 0.5)

	# Tighter follow while aiming; smooth otherwise. A rigid frame snaps.
	var smooth: float = follow_smoothness * float(frame.get("smoothing_mult", 1.0)) * (2.0 if aim_frame else 1.0)
	var follow: float = 1.0 if bool(frame.get("rigid", false)) else clampf(smooth * delta, 0.0, 1.0)
	global_position = global_position.lerp(desired_position, follow)

	# The one place a camera shake is drawn, and the one place it is gated.
	if _shake_amount > 0.0:
		_shake_time += delta
		global_position += Vector3(
			sin(_shake_time * 92.0),
			sin(_shake_time * 71.0 + 1.3),
			0.0) * _shake_amount
		_shake_amount = maxf(0.0, _shake_amount - SHAKE_DECAY * _shake_amount * delta)
		# Exponential decay never reaches zero exactly; a 1 mm remainder is
		# not a shake, and leaving it would hold a permanent sub-pixel offset
		# (and make "at rest" unanswerable).
		if _shake_amount < 0.001:
			_shake_amount = 0.0

	var look_target := pivot
	look_target.y += (eye_height - frame_height) * 0.5
	look_at(look_target)

	var target_fov := aim_fov if aim_frame else _default_fov
	fov = lerpf(fov, target_fov, clampf(8.0 * delta, 0.0, 1.0))

func set_target(new_target: Node3D) -> void:
	target = new_target

func set_yaw(new_yaw: float) -> void:
	yaw = new_yaw

func set_pitch(new_pitch: float) -> void:
	pitch = clampf(new_pitch, min_pitch, max_pitch)

func get_yaw() -> float:
	return yaw

func get_pitch() -> float:
	return pitch

func get_look_direction() -> Vector3:
	return -global_transform.basis.z

func get_forward_direction() -> Vector3:
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0
	return forward.normalized()

func get_right_direction() -> Vector3:
	var right := global_transform.basis.x
	right.y = 0
	return right.normalized()

func reset_rotation() -> void:
	yaw = 0.0
	pitch = 18.0
