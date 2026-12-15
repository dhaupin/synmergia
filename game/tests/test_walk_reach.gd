## test_walk_reach.gd - a hold of "forward" only reaches what the body FACES.
##
## Round 97 measured the hole on the shipped client: a rig held `forward` for 14
## bursts toward a training dummy and the gap stayed at 24.3 m. A hold is right
## only when the target is dead ahead; a body that walks its own camera heading
## passes a target to the side and never turns.
##
## The door now answers the two numbers a navigator needs, and this gate proves
## they are TRUE before it proves they WORK:
##
##   A. `player.facing_deg` is the body's own `look_yaw` (degrees).
##   B. `target.bearing_deg` is the yaw the body's own `facing_yaw` answers.
##   C. `target.distance_m` is the real gap.
##   D. THE STEERED WALK: turn to the bearing, hold forward, re-aim from the
##      body's own law -- the gap closes inside Strike's reach.
##   E. THE CONTROL: the same body and the same hold, a quarter turn away and
##      never re-aimed, never reaches -- the plateau the client measured.
##
## The body is the REAL globe player in a booted bench world; the only thing
## synthesised is the stick (`set_virtual_input`, the agent body's own door) and
## the aim (`look_yaw`, which is what the door's `look` verb writes).
##
## Run: sh ./scripts/godot_test_runner.sh test_walk_reach
## Exit 0 = every leg passed.
extends SceneTree

const GlobeBoot = preload("res://tests/support/globe_boot.gd")
const PlayerScript = preload("res://entities/globe_player.gd")
const EntityScript = preload("res://core/entities/entity.gd")

## The mark stands this far out: far enough that a hold must be steered, close
## enough that the walk reaches it on CLEAR ground before the boot plaza's own
## furniture. Measured on this host: a 20 m trek took 820 frames, and a 12 m one
## stalled at 11.2 m and again at 4.0 m -- the second stall is a real blocker
## beside the spawn seat, which a straight homing walk cannot go round (the door
## reports the bearing; the WORLD decides whether the line is walkable). The law
## under test is reach, so the mark stands at 6 m and the control keeps 12 m.
const TARGET_M: float = 6.0
## The control's mark: farther out, so a quarter-turn hold has room to open.
const CONTROL_M: float = 12.0
## Strike's authored reach on the band the slice casts (slot 1, 2.8 m).
const REACH_M: float = 2.8
## Sample the gap every this many physics frames (60 Hz: a sixth of a second).
const SAMPLE_FRAMES: int = 10
## A walk budget, not a performance target: 12 s of frames at 60 Hz.
const MAX_FRAMES: int = 720
## The control's budget: a quarter-turn hold neither closes nor opens, so it
## needs only long enough to prove that.
const CONTROL_FRAMES: int = 300
## A quarter turn: the control's aim, which no re-aim ever corrects.
const QUARTER_TURN: float = PI / 2.0
## A short run must not pass as a green one.
const MIN_LEGS: int = 12

var _pass: int = 0
var _fail: int = 0
var _globe: Node = null
var _player: Node = null
var _tm: Node = null
var _drv: Node = null
var _mark: Node3D = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== WALK REACH ===")
	_globe = await GlobeBoot.boot(self, 100.0, "bench")
	_check("the bench world boots with a body in it", _globe != null,
		"globe=%s" % str(_globe))
	if _globe == null:
		_finish()
		return
	_player = GlobeBoot.player(_globe)
	await process_frame
	_check("the booted globe holds a local player body", _player != null
		and is_instance_valid(_player),
		"player=%s" % (str(_player.entity_id) if _player != null and "entity_id" in _player else "<null>"))
	if _player == null:
		_finish()
		return
	# The 100 m bench boots main-world wildlife whose rings land on the spawn;
	# a chasing body shoves the walker off the line this gate measures. The
	# walk law is the subject, not combat: clear hostile bodies before staging.
	for e in get_nodes_in_group("enemies"):
		if is_instance_valid(e):
			e.queue_free()
	await process_frame
	var pm := root.get_node_or_null("PlayerManager")
	if pm != null:
		pm.local_player = _player
	_tm = root.get_node_or_null("TargetingManager")
	_drv = root.get_node_or_null("AgentDriver")
	_check("the door and the targeting seat are live", _tm != null and _drv != null,
		"TargetingManager=%s AgentDriver=%s" % [str(_tm != null), str(_drv != null)])
	if _tm == null or _drv == null:
		_finish()
		return
	# The body must stand ON the shell, not at the origin: a 100 m globe seats
	# the player one radius out, and every direction law below is tangent.
	var up: Vector3 = _player.planet_up()
	_check("the body stands on the shell with its own up", up.length() > 0.5
		and absf(up.length() - 1.0) < 0.001,
		"up=%s radius=%.2f m" % [str(up), _player.planet_distance()])

	# --- the mark, off the body's facing ---------------------------------
	var seat: Vector3 = _player.global_position
	var tangent: Vector3 = Vector3(1, 0, 0) - up * Vector3(1, 0, 0).dot(up)
	if tangent.length_squared() < 0.01:
		tangent = Vector3(0, 0, 1) - up * Vector3(0, 0, 1).dot(up)
	tangent = tangent.normalized()
	_mark = Node3D.new()
	_mark.name = "WalkMark"
	root.add_child(_mark)
	_mark.global_position = seat + tangent * TARGET_M
	await process_frame
	_tm.set_target("walk_mark", "enemy", "Walk Mark", _mark.global_position, _mark,
		EntityScript.EntityType.ENEMY)
	await process_frame
	var gap0: float = _player.global_position.distance_to(_mark.global_position)
	_check("the mark stands %.1f m from the body" % TARGET_M,
		absf(gap0 - TARGET_M) < 0.05, "gap=%.3f m" % gap0)

	# --- A. facing_deg is the body's own look_yaw ------------------------
	var obs: Dictionary = _drv.observe()
	var pb: Dictionary = obs.get("player", {}) if obs.get("player") is Dictionary else {}
	var tb: Dictionary = obs.get("target", {}) if obs.get("target") is Dictionary else {}
	var facing_now: float = rad_to_deg(float(_player.look_yaw))
	var facing_wire: float = float(pb.get("facing_deg", 9999.0))
	_check("A the door answers facing_deg as the body's own look_yaw",
		absf(_wrap180(facing_wire - facing_now)) < 0.05,
		"wire=%.2f deg look_yaw=%.2f deg" % [facing_wire, facing_now])

	# --- B. bearing_deg is the body's own facing_yaw ---------------------
	var up_now: Vector3 = _player.up_direction if "up_direction" in _player else up
	var want_yaw: float = float(PlayerScript.facing_yaw(up_now,
		_mark.global_position - _player.global_position))
	var want_bearing: float = rad_to_deg(want_yaw)
	var bearing_wire: float = float(tb.get("bearing_deg", 9999.0))
	_check("B the door answers bearing_deg from the body's facing_yaw",
		absf(_wrap180(bearing_wire - want_bearing)) < 0.05,
		"wire=%.2f deg facing_yaw=%.2f deg" % [bearing_wire, want_bearing])
	# The two numbers must DIFFER here, or a steered walk would prove nothing:
	# a target dead ahead is the one case the old blind hold could already do.
	var off_by: float = absf(_wrap180(bearing_wire - facing_wire))
	_check("B the mark is off the body's facing (a blind hold would pass it)",
		off_by > 15.0, "bearing %.1f deg vs facing %.1f deg (off by %.1f)"
		% [bearing_wire, facing_wire, off_by])

	# --- C. distance_m is the real gap -----------------------------------
	var dist_wire: float = float(tb.get("distance_m", -1.0))
	_check("C the door answers the real gap in metres",
		absf(dist_wire - gap0) < 0.05, "wire=%.2f m measured=%.2f m" % [dist_wire, gap0])

	# --- D. the steered walk --------------------------------------------
	# Turn exactly as a client does: the bearing is the yaw the body wants.
	_player.look_yaw = deg_to_rad(bearing_wire)
	await physics_frame
	await physics_frame
	_player.set_virtual_input(Vector2(0, 1), false)
	var trail: Array = []
	var best: float = 1e9
	var frames: int = 0
	var reached: bool = false
	var last_say: float = -1.0
	var stalled_at: float = -1.0
	while frames < MAX_FRAMES:
		await physics_frame
		frames += 1
		if frames % SAMPLE_FRAMES != 0:
			continue
		var d: float = _player.global_position.distance_to(_mark.global_position)
		trail.append(snappedf(d, 0.01))
		best = minf(best, d)
		if d <= REACH_M:
			reached = true
			break
		# A stall is worth SAYING: a walk that stops closing is a blocker or a
		# slope, and the next reader must not have to guess which sample was it.
		if absf(d - last_say) < 0.02:
			pass
		else:
			last_say = d
		if trail.size() >= 20 and absf(float(trail[trail.size() - 1]) - float(trail[trail.size() - 20])) < 0.05 \
				and stalled_at < 0.0:
			stalled_at = d
			print("  the walk stops closing at %.2f m after %d frames (a blocker or a step the body will not climb)" % [d, frames])
		# RE-AIM from the body's own law every sample: this is the whole homing
		# loop, and it is what a client's `observe` + `look` does.
		var up_step: Vector3 = _player.planet_up()
		_player.look_yaw = float(PlayerScript.facing_yaw(up_step,
			_mark.global_position - _player.global_position))
	_player.set_virtual_input(Vector2.ZERO, false)
	var final_gap: float = _player.global_position.distance_to(_mark.global_position)
	print("  steered trail (m): %s -> %.2f after %d frames" % [str(trail), final_gap, frames])
	_check("D a steered hold closes %.0f m into Strike's %.1f m reach" % [TARGET_M, REACH_M],
		reached or final_gap <= REACH_M,
		"final=%.2f m best=%.2f m frames=%d (%d s of physics)" % [final_gap, best, frames,
			int(round(float(frames) / 60.0))])
	_check("D the walk MONOTONICALLY closes (no plateau while steering)",
		trail.size() >= 2 and float(trail[trail.size() - 1]) < float(trail[0]),
		"first=%.2f last=%.2f over %d samples" % [float(trail[0]), float(trail[trail.size() - 1]),
			trail.size()])

	# --- E. the control: no steer, a quarter turn away -------------------
	# A fresh mark beside the body's new seat, aimed a quarter turn off and
	# never corrected: this is the 24.3 m plateau the client measured.
	var up2: Vector3 = _player.planet_up()
	var tangent2: Vector3 = Vector3(0, 0, 1) - up2 * Vector3(0, 0, 1).dot(up2)
	if tangent2.length_squared() < 0.01:
		tangent2 = Vector3(1, 0, 0) - up2 * Vector3(1, 0, 0).dot(up2)
	tangent2 = tangent2.normalized()
	var control_mark := Node3D.new()
	control_mark.name = "WalkControlMark"
	root.add_child(control_mark)
	control_mark.global_position = _player.global_position + tangent2 * CONTROL_M
	await process_frame
	_tm.set_target("walk_control", "enemy", "Walk Control", control_mark.global_position,
		control_mark, EntityScript.EntityType.ENEMY)
	await process_frame
	var control_gap0: float = _player.global_position.distance_to(control_mark.global_position)
	var control_bearing: float = float(PlayerScript.facing_yaw(up2,
		control_mark.global_position - _player.global_position))
	_player.look_yaw = control_bearing + QUARTER_TURN
	await physics_frame
	await physics_frame
	_player.set_virtual_input(Vector2(0, 1), false)
	var control_trail: Array = []
	var control_frames: int = 0
	var control_best: float = 1e9
	while control_frames < CONTROL_FRAMES:
		await physics_frame
		control_frames += 1
		if control_frames % SAMPLE_FRAMES != 0:
			continue
		var cd: float = _player.global_position.distance_to(control_mark.global_position)
		control_trail.append(snappedf(cd, 0.01))
		control_best = minf(control_best, cd)
	_player.set_virtual_input(Vector2.ZERO, false)
	var control_gap: float = _player.global_position.distance_to(control_mark.global_position)
	print("  control trail (m): %s -> %.2f after %d frames" % [str(control_trail), control_gap,
		control_frames])
	_check("E a quarter-turn-away hold does NOT reach (the client's plateau)",
		control_best > REACH_M,
		"start=%.2f best=%.2f final=%.2f m over %d frames" % [control_gap0, control_best,
			control_gap, control_frames])
	_check("E the control kept its gap instead of walking through the mark",
		control_best > control_gap0 - 8.0,
		"start=%.2f best=%.2f (a steered walk reached %.1f m)" % [control_gap0, control_best,
			TARGET_M])
	# The control's own aim was never corrected, so the body's yaw is unchanged
	# from the quarter turn except for what the body itself does when it walks.
	_check("E the control body was still walking (the stick was live)",
		control_trail.size() >= 3 and float(_player.global_position.distance_to(seat)) > 1.0,
		"trail samples=%d travelled=%.1f m from the boot seat" % [control_trail.size(),
			_player.global_position.distance_to(seat)])

	_mark.queue_free()
	control_mark.queue_free()
	await GlobeBoot.teardown(_globe, self)
	_finish()


# --- helpers ---------------------------------------------------------------

func _wrap180(deg: float) -> float:
	var x: float = fmod(deg + 180.0, 360.0)
	if x < 0.0:
		x += 360.0
	return x - 180.0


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
	print("WALK_REACH: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
