## test_walk_stall.gd - a walk that stops closing must go ROUND the blocker.
##
## Round 97 made a walk AIM (the door publishes `facing_deg`, `bearing_deg`,
## `distance_m`; a steered hold closes 6 m to 2.38 m). It also measured the next
## hole: a steered straight line stops at a blocker -- 11.2 m and again at
## ~4.0 m on the boot plaza -- and a homing walk cannot go round what it only
## knows the bearing of.
##
## This gate stages a KNOWN blocker and grades the three facts the rig's escape
## law stands on, so the law cannot be a guess:
##
##   A. THE STALL IS REAL: a held forward key aimed at the mark stops closing
##      while the wall is between them, and it is a STALL, not a slow walk.
##   B. THE STALL IS VISIBLE ON THE WIRE: the door's own `player.moving` and
##      `player.speed` say so, which is the signal a rig must read instead of
##      counting a timer it invented.
##   C. THE DETOUR LAW WORKS: when the gap has not fallen for N samples, turn a
##      bounded angle to one side, hold, re-aim and resume -- the walk arrives.
##      It is bounded (an attempt count and a frame budget), it alternates the
##      side, and it NEVER phases through the wall (every sample is checked
##      against the wall's own box).
##   D. UNREACHABLE FAILS BY NAME: behind a wall wide enough that the bounded
##      detour cannot go round it, the loop ends inside its budget and says
##      "timed out walking into reach (last N m)" -- it does not hang.
##
## The escape's production owner is `scripts/agent_play/session.mjs` (`approach`
## reads the wire's numbers and turns); this gate proves the WORLD and the WIRE
## permit that law, and that a bounded detour really arrives. The body is the
## REAL globe player in a booted bench world; the only synthesised things are
## the stick, the aim and the wall.
##
## Run: sh ./scripts/godot_test_runner.sh test_walk_stall
## Exit 0 = every leg passed.
extends SceneTree

const GlobeBoot = preload("res://tests/support/globe_boot.gd")
const PlayerScript = preload("res://entities/globe_player.gd")
const EntityScript = preload("res://core/entities/entity.gd")

## The mark behind the wall: far enough that the blocker is decisive, close
## enough that a detour plus the walk fits the budget.
const TARGET_M: float = 12.0
## Strike's authored reach on the band the slice casts (slot 1, 2.8 m).
const REACH_M: float = 2.8
## The wall: wide enough that a walk must go round, thin enough that the detour
## is cheap, tall enough that no step climbs it.
const WALL_M: float = 6.0
## Wide enough that `move_and_slide` cannot creep round the edge inside the
## straight-hold budget: measured round 98, a 3.2 m wall was slid past in 420
## frames (the body stopped 2 m BEYOND it), which is not a stall at all.
const WALL_WIDTH_M: float = 12.0
const WALL_HEIGHT_M: float = 2.4
const WALL_THICK_M: float = 0.5
## The control wall: wide enough that a bounded detour cannot go round it.
const WIDE_WALL_M: float = 40.0
## Sample the gap every this many physics frames.
const SAMPLE_FRAMES: int = 10
## A sample is FLAT when the gap moved less than this (m) since the last one.
const FLAT_M: float = 0.05
## This many flat samples in a row is a stall (0.5 s of holding into a wall).
const STALL_SAMPLES: int = 3
## The detour angle and hold: one bounded side-step, then re-aim.
const DETOUR_DEG: float = 55.0
const DETOUR_FRAMES: int = 40
## The bound: at most this many detours, and this many frames of physics.
const MAX_ATTEMPTS: int = 6
const MAX_FRAMES: int = 600
const CONTROL_FRAMES: int = 700
## After the last detour the walk gets this many frames to prove the detour
## failed, then it stops and says so. Without it a bounded loop would spend its
## whole budget walking into the wall, which is a hang dressed as a budget.
const GRACE_FRAMES: int = 80
## A short run must not pass as a green one.
const MIN_LEGS: int = 10

var _pass: int = 0
var _fail: int = 0
var _globe: Node = null
var _player: Node = null
var _tm: Node = null
var _drv: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== WALK STALL ===")
	_globe = await GlobeBoot.boot(self, 100.0, "bench")
	_check("the bench world boots with a body in it", _globe != null, "globe=%s" % str(_globe))
	if _globe == null:
		_finish()
		return
	_player = GlobeBoot.player(_globe)
	await process_frame
	_check("the booted globe holds a local player body",
		_player != null and is_instance_valid(_player),
		"player=%s" % (str(_player.entity_id) if _player != null and "entity_id" in _player else "<null>"))
	if _player == null:
		_finish()
		return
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
	var up: Vector3 = _player.planet_up()
	_check("the body stands on the shell with its own up",
		up.length() > 0.5 and absf(up.length() - 1.0) < 0.001,
		"up=%s radius=%.2f m" % [str(up), _player.planet_distance()])

	# --- the stage: a mark, and a wall between ---------------------------
	var seat: Vector3 = _player.global_position
	var tangent: Vector3 = _tangent_of(up, Vector3(1, 0, 0))
	var mark := Node3D.new()
	mark.name = "StallMark"
	root.add_child(mark)
	mark.global_position = seat + tangent * TARGET_M
	var wall := _build_wall(seat + tangent * WALL_M, up, tangent, WALL_WIDTH_M)
	var gap0: float = _player.global_position.distance_to(mark.global_position)
	_check("the mark stands %.1f m behind a %.1f m wall"
		% [TARGET_M, WALL_WIDTH_M],
		absf(gap0 - TARGET_M) < 0.2 and wall != null,
		"gap=%.2f m wall=%s" % [gap0, str(wall != null)])
	await process_frame
	_tm.set_target("stall_mark", "enemy", "Stall Mark", mark.global_position, mark,
		_target_type())
	await process_frame

	# --- A. the straight hold STALLS -------------------------------------
	var straight: Dictionary = await _steered_walk(mark, 300, false, wall)
	var s_trail: Array = straight.get("trail", [])
	var s_frames: int = int(straight.get("frames", 0))
	var s_last: float = float(straight.get("last", 1e9))
	var s_best: float = float(straight.get("best", 1e9))
	var s_stalls: int = int(straight.get("stalls", 0))
	_check("A a steered hold into the wall does NOT reach the mark",
		not bool(straight.get("reached", true)) and s_last > REACH_M and s_best > REACH_M,
		"best=%.2f m last=%.2f m over %d frames" % [s_best, s_last, s_frames])
	# The rig's own detector, not a distance guess: the gap stopped falling for
	# STALL_SAMPLES samples in a row while the stick was held.
	_check("A the hold STALLS (the gap stopped closing while the stick was held)",
		s_stalls >= 1, "stall detections=%d trail=%s" % [s_stalls, str(s_trail)])

	# --- B. the WIRE says it --------------------------------------------
	var obs: Dictionary = _drv.observe()
	var pb: Dictionary = obs.get("player", {}) if obs.get("player") is Dictionary else {}
	var wire_moving = pb.get("moving", null)
	var wire_speed: float = float(pb.get("speed", -1.0))
	_check("B the door reports the body as NOT moving while it pushes the wall",
		wire_moving != null and (wire_moving == false or wire_speed < 0.15),
		"moving=%s speed=%.3f" % [str(wire_moving), wire_speed])
	_check("B the wire answers the fields the rig reads (no invented timer)",
		pb.has("moving") and pb.has("speed") and pb.has("facing_deg"),
		"keys=%s" % str(pb.keys()))

	# --- C. the bounded detour arrives ----------------------------------
	# The body is still against the wall from leg A; start the escape from here,
	# which is exactly the state the rig is in when its stall counter fires.
	var escape: Dictionary = await _steered_walk(mark, MAX_FRAMES, true, wall)
	print("  escape trail (m): %s" % str(escape.get("trail", [])))
	var e_frames: int = int(escape.get("frames", 0))
	var e_attempts: int = int(escape.get("attempts", 0))
	var e_last: float = float(escape.get("last", 1e9))
	_check("C a stalled walk escapes round the wall and into reach",
		bool(escape.get("reached", false)),
		"last=%.2f m attempts=%d frames=%d" % [e_last, e_attempts, e_frames])
	_check("C the escape is bounded (it used at most %d detours of %d frames)"
		% [MAX_ATTEMPTS, MAX_FRAMES],
		e_attempts <= MAX_ATTEMPTS and e_frames <= MAX_FRAMES,
		"attempts=%d frames=%d" % [e_attempts, e_frames])
	_check("C the escape took at least one detour (the wall was really in the way)",
		e_attempts >= 1, "attempts=%d" % e_attempts)
	_check("C the walk never passed THROUGH the wall",
		int(escape.get("inside", 0)) == 0,
		"samples inside the wall=%d of %d" % [int(escape.get("inside", 0)), int(escape.get("samples", 0))])
	_check("C the body ENDED in reach of the mark (the law is arrival, not motion)",
		_player.global_position.distance_to(mark.global_position) <= REACH_M + 0.05,
		"final=%.2f m reach=%.1f m" % [_player.global_position.distance_to(mark.global_position), REACH_M])

	# --- D. unreachable fails BY NAME -----------------------------------
	# A wall 40 m wide cannot be gone round by six bounded detours, so the loop
	# must end inside its budget with a sentence -- not hang, and not claim it
	# arrived.
	var up2: Vector3 = _player.planet_up()
	var tangent2: Vector3 = _tangent_of(up2, Vector3(0, 0, 1))
	var far_mark := Node3D.new()
	far_mark.name = "FarMark"
	root.add_child(far_mark)
	far_mark.global_position = _player.global_position + tangent2 * TARGET_M
	var wide := _build_wall(_player.global_position + tangent2 * WALL_M, up2, tangent2, WIDE_WALL_M)
	await process_frame
	_tm.set_target("far_mark", "enemy", "Far Mark", far_mark.global_position, far_mark,
		_target_type())
	await process_frame
	var stuck: Dictionary = await _steered_walk(far_mark, CONTROL_FRAMES, true, wide)
	print("  stuck trail (m): %s" % str(stuck.get("trail", [])))
	var reason := str(stuck.get("reason", ""))
	_check("D a wall too wide for the bounded detour is NOT reached",
		not bool(stuck.get("reached", true)),
		"last=%.2f m attempts=%d" % [float(stuck.get("last", 1e9)), int(stuck.get("attempts", 0))])
	_check("D the loop fails by NAME inside its budget (it does not hang)",
		reason.contains("timed out walking into reach") and int(stuck.get("frames", 0)) <= CONTROL_FRAMES,
		"reason='%s' frames=%d" % [reason, int(stuck.get("frames", 0))])
	_check("D the unreachable walk still never passed through its wall",
		int(stuck.get("inside", 0)) == 0,
		"samples inside=%d" % int(stuck.get("inside", 0)))

	_player.set_virtual_input(Vector2.ZERO, false)
	wall.queue_free()
	wide.queue_free()
	mark.queue_free()
	far_mark.queue_free()
	await GlobeBoot.teardown(_globe, self)
	_finish()


## A steered walk, with the rig's own escape law when `allow_escape` is true.
##
## It re-aims every sample from the body's own `facing_yaw` (what a client does
## with `observe` + `look`) and, after STALL_SAMPLES flat samples, turns
## DETOUR_DEG to one side, holds DETOUR_FRAMES, then resumes the bearing and
## alternates the side on the next stall. Every sample is checked against the
## wall's own box, so "the walker did not phase through it" is measured.
func _steered_walk(mark: Node3D, budget: int, allow_escape: bool, wall: Node3D) -> Dictionary:
	var trail: Array = []
	var frames: int = 0
	var attempts: int = 0
	var samples: int = 0
	var inside: int = 0
	var stalls: int = 0
	var last: float = -1.0
	var flat: int = 0
	var best: float = 1e9
	var grace: int = -1
	var side: float = 1.0
	# Aim first, then hold: the first sample must be of a walk that is aimed.
	var up0: Vector3 = _player.planet_up()
	_player.look_yaw = float(PlayerScript.facing_yaw(up0, mark.global_position - _player.global_position))
	await physics_frame
	_player.set_virtual_input(Vector2(0, 1), false)
	while frames < budget:
		await physics_frame
		frames += 1
		if frames % SAMPLE_FRAMES != 0:
			continue
		var d: float = _player.global_position.distance_to(mark.global_position)
		samples += 1
		trail.append(snappedf(d, 0.01))
		best = minf(best, d)
		if wall != null and _inside_wall(wall, _player.global_position, 0.10):
			inside += 1
		if d <= REACH_M:
			_player.set_virtual_input(Vector2.ZERO, false)
			return {"reached": true, "last": d, "best": best, "frames": frames,
				"attempts": attempts, "trail": trail, "samples": samples, "inside": inside,
				"stalls": stalls, "reason": ""}
		if grace >= 0 and frames - grace > GRACE_FRAMES:
			# The last detour did not work: stop and SAY so instead of walking
			# into the wall until the budget runs out.
			break
		if last >= 0.0 and absf(d - last) < FLAT_M:
			flat += 1
		else:
			flat = 0
		last = d
		if flat >= STALL_SAMPLES:
			stalls += 1
		if allow_escape and flat >= STALL_SAMPLES and attempts < MAX_ATTEMPTS:
			attempts += 1
			flat = 0
			if attempts == MAX_ATTEMPTS:
				grace = frames
			var up_d: Vector3 = _player.planet_up()
			var base: float = float(PlayerScript.facing_yaw(up_d,
				mark.global_position - _player.global_position))
			_player.look_yaw = base + deg_to_rad(DETOUR_DEG) * side
			for i in range(DETOUR_FRAMES):
				if frames >= budget:
					break
				await physics_frame
				frames += 1
			side = -side
			var up_r: Vector3 = _player.planet_up()
			_player.look_yaw = float(PlayerScript.facing_yaw(up_r,
				mark.global_position - _player.global_position))
			continue
		var up_step: Vector3 = _player.planet_up()
		_player.look_yaw = float(PlayerScript.facing_yaw(up_step,
			mark.global_position - _player.global_position))
	_player.set_virtual_input(Vector2.ZERO, false)
	return {"reached": false, "last": last, "best": best, "frames": frames,
		"attempts": attempts, "trail": trail, "samples": samples, "inside": inside,
		"stalls": stalls,
		"reason": "timed out walking into reach (last %.2f m)" % last}


## A wall stands on the shell: its local X is lateral, Y is the body's up, Z is
## the walk direction, so its thickness faces the walker.
func _build_wall(seat: Vector3, up: Vector3, tangent: Vector3, width_m: float) -> Node3D:
	var lateral: Vector3 = tangent.cross(up).normalized()
	var wall := StaticBody3D.new()
	wall.name = "WalkWall"
	wall.collision_layer = 0
	var layers = load("res://core/schemas/layer_profile.gd")
	wall.collision_layer = layers.layer_bit("solid")
	wall.collision_mask = 0
	wall.transform = Transform3D(Basis(lateral, up, tangent), seat + up * (WALL_HEIGHT_M * 0.5))
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width_m, WALL_HEIGHT_M, WALL_THICK_M)
	col.name = "WallShape"
	col.shape = shape
	wall.add_child(col)
	root.add_child(wall)
	return wall


## Is `point` inside the wall's own box (inflated by `margin`)?
func _inside_wall(wall: Node3D, point: Vector3, margin: float) -> bool:
	if wall == null or not is_instance_valid(wall):
		return false
	var local: Vector3 = wall.global_transform.affine_inverse() * point
	var half: Vector3 = Vector3(WALL_WIDTH_M, WALL_HEIGHT_M, WALL_THICK_M) * 0.5
	# The wide control wall is the same body with a wider box; read the shape.
	var col := wall.get_node_or_null("WallShape")
	if col != null and col.shape is BoxShape3D:
		half = (col.shape as BoxShape3D).size * 0.5
	return absf(local.x) <= half.x + margin and absf(local.y) <= half.y + margin \
		and absf(local.z) <= half.z + margin


func _tangent_of(up: Vector3, hint: Vector3) -> Vector3:
	var t: Vector3 = hint - up * hint.dot(up)
	if t.length_squared() < 0.01:
		t = Vector3(0, 0, 1) - up * Vector3(0, 0, 1).dot(up)
	return t.normalized()


func _target_type() -> int:
	return EntityScript.EntityType.ENEMY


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
	print("WALK_STALL: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
