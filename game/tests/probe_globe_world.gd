## Globe island probe (prd-spherical-mvp.md S3)
## Run headless:   godot --headless --path . --script res://tests/probe_globe_world.gd
## Run rendered:   GODOT_PROBE_XVFB=1 xvfb-run -a godot --path . --script res://tests/probe_globe_world.gd
##   -> writes /tmp/play/globe_stage{1,2,3}.png
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const WALK_SECONDS: float = 30.0
const WALK_DISTANCE_METERS: float = 250.0
const CELLS_TO_SAMPLE: int = 20

var _globe: Node3D
var _shots := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# PROTOTYPE-SCALE CONTRACT: this probe pins the 100 m globe
	# explicitly (the shipped game boots 20 km; the prototype shell
	# walk/glue laws are what's under test here, not the terrain arc).
	ProjectSettings.set_setting("synmergia/world/planet_radius", 100.0)
	var ok := true
	# Running mode: real physics frames drive _physics_process. The
	# waiting-in-_init script-mode trap (engine would sleep forever) is
	# avoided by constructing physics nodes without SceneTree auto-advance.
	var packed: PackedScene = load(GLOBE_SCENE)
	if packed == null or not packed.can_instantiate():
		push_error("FAIL: globe scene did not load")
		quit(1)
		return
	_globe = packed.instantiate()
	root.add_child(_globe)

	# get() returns null instead of aborting on a scriptless root
	# (a parse error upstream must end in quit(1), not a hung tree).
	var player = _globe.get("player")
	if player == null or player.get_script() == null:
		push_error("FAIL: globe script missing or player missing (parse error upstream?)")
		quit(1)
		return

	# Let one physics tick run so the controller's first normal update
	# lands (pre-tick the surface normal still holds its default).
	await root.get_tree().physics_frame
	await root.get_tree().physics_frame

	# Stage 1: spawn sanity.
	ok = _check("spawned glued to shell", player.is_glued(0.2)) and ok
	ok = _check("initial surface normal == radial", \
		(player.get_surface_normal() - player.global_position.normalized()).length() < 0.01) and ok
	_shoot("globe_stage1")

	# Stage 2: walk ~250 m along the equator (real physics ticks).
	# auto_walk follows the CAMERA heading (the camera-relative walk),
	# and the default pivot faces north -- at the bench radius 250 m is
	# past the pole (90 deg = ~157 m), so the blind walk stalls in the
	# pole's degenerate frame. Aim the walk EAST along the equator (the
	# documented path) with the auto_walk_yaw offset.
	player.begin_loop()
	player.auto_walk_yaw = -PI / 2.0
	player.auto_walk = true
	var elapsed: float = 0.0
	var dt: float = 1.0 / 60.0
	while player.path_walked < WALK_DISTANCE_METERS and elapsed < WALK_SECONDS * 4.2:
		await root.get_tree().physics_frame
		elapsed += dt
	player.auto_walk = false
	player.auto_walk_yaw = 0.0
	var walked: float = player.path_walked
	ok = _check("walked ~250 m (got %.1f)" % walked, abs(walked - WALK_DISTANCE_METERS) < 30.0) and ok

	# Still on the shell, normal still radial, no escape velocity.
	ok = _check("glued after walk", player.is_glued(0.5)) and ok
	ok = _check("normal radial after walk", \
		(player.get_surface_normal() - player.global_position.normalized()).length() < 0.01) and ok
	# A single instant is not a measurement on a loaded host: measured at two
	# cores, one sample caught the walk's own ground snap mid-fall
	# (|v_rad| = 4.93 m/s) on a walk that had settled on an idle host. Wait on
	# the STATE instead -- the body must come to rest inside the bound within a
	# bounded number of PHYSICS FRAMES, which is load-independent in count. A
	# body that is really falling never settles, so the law keeps its teeth.
	var radial_speed: float = player.velocity.dot(player.global_position.normalized())
	var settle_frames: int = 0
	while settle_frames < 180 and abs(radial_speed) >= 1.5:
		await root.get_tree().physics_frame
		radial_speed = player.velocity.dot(player.global_position.normalized())
		settle_frames += 1
	ok = _check("no radial drift (|v_rad|=%.2f after %d settle frames)" % [radial_speed, settle_frames],
		abs(radial_speed) < 1.5) and ok

	# Curvature signature: 250 m of arc on the ~101 m walking shell is
	# theta = 2.475 rad (141.8 deg); chord = 2*R*sin(theta/2) = 191 m,
	# so the true ratio is 250/191 = 1.31. Flat walking gives 1.0.
	# Threshold 1.2 keeps margin without asserting wrong arithmetic.
	var ratio: float = player.walked_curvature_ratio()
	ok = _check("curvature ratio > 1.2 (got %.2f)" % ratio, ratio > 1.2) and ok

	# Markers: north pole marker stays up in local space while east
	# marker recedes - the tangent frame did not tumble.
	var cam: Camera3D = player.get_node("CameraPivot/Camera3D")
	var cam_xform: Transform3D = cam.global_transform
	var up_dot: float = cam_xform.basis.y.dot(player.get_surface_normal())
	ok = _check("camera up tracks local up (%.3f)" % up_dot, up_dot > 0.99) and ok
	_shoot("globe_stage2")

	# Stage 3: addressing - live position -> Icosahedral cell.
	var Ico = load("res://core/frame/math/icosahedral.gd").new()
	var pos: Vector3 = player.global_position
	var cell: int = Ico.position_to_cell(pos, _globe.planet_radius)
	ok = _check("cell resolved (got %d)" % cell, cell >= 0 and cell < 12) and ok
	var center: Vector3 = Ico.cell_center(cell)
	var near_center: Vector3 = (center.normalized() * _globe.planet_radius) - pos.normalized() * _globe.planet_radius
	ok = _check("player within ~6300 m of cell center (got %.0f)" % near_center.length(), \
		near_center.length() < _globe.planet_radius * 1.2) and ok
	# Neighbors of the resolved cell exist (adjacency live).
	var nbrs: PackedInt32Array = Ico.neighbors(cell)
	ok = _check("neighbors resolved (%d)" % nbrs.size(), nbrs.size() > 0) and ok
	# Sampling sweep: every probe position on the walk maps somewhere valid.
	var sweep_ok := true
	for i in range(CELLS_TO_SAMPLE):
		var f: float = float(i) / float(CELLS_TO_SAMPLE)
		var a: Vector3 = player._loop_start.normalized()
		var b: Vector3 = pos.normalized()
		var probe_pos: Vector3 = a.slerp(b, f).normalized() * _globe.planet_radius
		var c: int = Ico.position_to_cell(probe_pos, _globe.planet_radius)
		if c < 0 or c >= 12:
			sweep_ok = false
			break
	ok = _check("position->cell sweep valid", sweep_ok) and ok
	_shoot("globe_stage3")

	# Stage 4 (S14-web): the playable HUD rides the globe. The scene
	# must instantiate hud_layer.tscn (menus, bars, combat log) and the
	# player must expose orbit_camera for the touch HUD's camera-look.
	var globe_hud: Node = _globe.get("hud")
	ok = _check("HUD CanvasLayer installed in the globe scene", \
		globe_hud != null and globe_hud.is_inside_tree()) and ok
	if globe_hud != null:
		var mm: Node = globe_hud.get_node_or_null("MenuManager")
		ok = _check("MenuManager present (menus exist in-world)", mm != null) and ok
		var widgets := ["CombatLog", "Minimap", "ActionBar", "QuickAccessBar"]
		for w in widgets:
			ok = _check("HUD widget present: %s" % w, \
				globe_hud.get_node_or_null(w) != null) and ok
	var has_orbit: bool = player.has_method("orbit_camera")
	ok = _check("player exposes orbit_camera (touch-look target)", has_orbit) and ok
	if has_orbit:
		# The orbit must actually move the view: yaw 90 deg rotates the
		# camera's forward off true north.
		var cam2: Camera3D = player.get_node("CameraPivot/Camera3D")
		var fwd_before: Vector3 = -cam2.global_transform.basis.z
		player.orbit_camera(-PI / 2.0, 0.0)
		await root.get_tree().physics_frame
		await root.get_tree().physics_frame
		var fwd_after: Vector3 = -cam2.global_transform.basis.z
		var turned: float = rad_to_deg(fwd_before.angle_to(fwd_after))
		ok = _check("orbit_camera turns the view (yaw 90 deg -> %.0f deg)" % turned, \
			turned > 60.0) and ok
		player.look_yaw = 0.0
		player.look_pitch = 0.0
		await root.get_tree().physics_frame

	# Stage 5 (S14-web): the touch pipeline exists and merges with WASD.
	# Script mode boots with autoloads, so InputManager is live here.
	# The HUD follows the MOUNT GATE, not the platform: headless has no
	# touchscreen, so nothing mounts until the documented live opt-in asks
	# for it (the Settings > Controls toggle, or a test). Poking
	# `_joystick_active` with no HUD was a dead write -- the merge reads
	# `_touch_hud_live()` (mounted AND visible), which is null-safe by design.
	var im: Node = root.get_node_or_null("InputManager")
	ok = _check("InputManager exposes the touch HUD", \
		im != null and im.has_method("get_virtual_joystick")) and ok
	ok = _check("movement input merges joystick + keyboard", \
		im != null and im.has_method("get_movement_input")) and ok
	# Drive the real touch path: mount through the gate's own opt-in, enter
	# TOUCH, push the stick against the real keyboard merge, then restore
	# both the mount state and the mode (the opt-in is remembered for the
	# session, so a later test in the same process family must not inherit it).
	if im != null:
		var gate: Dictionary = im.touch_hud_gate() if im.has_method("touch_hud_gate") else {}
		ok = _check("the touch HUD gate names its decision (%s)" \
			% str(gate.get("reason", "")), String(gate.get("reason", "")) != "") and ok
		var mounted_at_boot: bool = im.get_virtual_joystick() != null
		if not mounted_at_boot:
			im.set_touch_ui_visible(true)
		ok = _check("the touch HUD is alive for the drive (mounted at boot %s)" \
			% str(mounted_at_boot), im.get_virtual_joystick() != null) and ok
		# (the above _check signature carries no detail slot: label-only)
		var prev_mode: int = im.get_input_mode()
		im.set_input_mode(im.InputMode.TOUCH)
		im._joystick_active = true
		im._joystick_offset = Vector2(0, -1) * im._joystick_max_radius
		var merged: Vector2 = im.get_movement_input()
		ok = _check("touch stick drives movement input (forward %.2f)" % merged.y, \
			merged.y <= -0.9) and ok
		im._joystick_active = false
		im._joystick_offset = Vector2.ZERO
		im.set_input_mode(prev_mode)
		im.set_touch_ui_visible(false)

	# Restore the shipped planet scale (the canon 20 km) for any test
	# that runs after this one in the same process family.
	ProjectSettings.set_setting("synmergia/world/planet_radius", 20000.0)
	if not ok:
		push_error("GLOBE PROBE FAILED")
	quit(0 if ok else 1)


func _check(label: String, cond: bool) -> bool:
	print("  %s %s" % ["PASS" if cond else "FAIL", label])
	return cond


func _shoot(stage: String) -> void:
	_shots += 1
	if OS.get_environment("GODOT_PROBE_XVFB") == "":
		return
	# Guarantee a presented frame, else early shots capture the
	# pre-draw cleared buffer (all black) even with correct transforms.
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		push_error("no screenshot for %s" % stage)
		return
	var dir: String = "/tmp/play"
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png("%s/%s.png" % [dir, stage])
	print("  shot: %s/%s.png" % [dir, stage])
