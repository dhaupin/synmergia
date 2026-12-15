## test_walk_stall.gd - a blocked walk goes ROUND the blocker, and the DOOR is
## the only owner of that law.
##
## Round 97 measured the hole: a steered straight walk stops at a blocker (11.2 m
## and again at ~4.0 m on the boot plaza), and a homing walk cannot go round what
## it only knows the bearing of. Round 109 closed it with one verb -- the door's
## `walk_to` -- but the law then lived in THREE places: the door, this gate (a
## private `_steered_walk` with its own FLAT_M / STALL_SAMPLES / DETOUR_FRAMES)
## and `scripts/agent_play/session.mjs` (`approach`, with its own STALL_*
## constants and a second side-step loop). Three copies of one law disagree by
## construction; measured, the flat-sample count was 6 in the door, 3 here and 2
## in the session.
##
## This gate now drives the OWNER. It stages the same world and grades:
##
##   A. THE STALL IS REAL: a single held stick aimed at the mark does not close
##      while the wall is between them -- a control, with NO side-step in it,
##      because that is precisely what the owner's law has to beat.
##   B. THE STALL IS VISIBLE ON THE WIRE: the door's own `player.moving` and
##      `player.speed` say so, so a client reads a value instead of counting a
##      timer it invented.
##   C. THE DOOR'S OWN WALK ARRIVES: `walk_to` gets round the same wall and
##      answers `arrived: true`, inside the bound the door itself declares
##      (`WALK_MAX_DETOURS`), and never passes through the wall.
##   D. UNREACHABLE FAILS BY NAME: behind a wall wide enough that the bounded
##      side-step cannot go round it, the walk ends inside its budget, says
##      `stalled` or `timed out`, releases the stick, and never claims arrival.
##   E. THE 12 m WALL IS MEASURED, not assumed: on C's own flat line, with one
##      number changed (12 m wide instead of 3), the walk ends inside its budget
##      and either arrives or refuses WITH A NAME, spends no more side-steps than
##      the door declares, and never walks through the wall. Round 113 measured
##      ~1.1 m of lateral travel per side-step here, so the 25 s ceiling carries
##      ~5.5 m -- just short of this wall's 6 m half-width -- and the leg pins
##      that shape rather than a verdict, so a better law may clear it.
##
## The body is the REAL globe player in a booted bench world; the only
## synthesised things are the stick (leg A's control), the aim and the wall.
##
## Run: sh ./scripts/godot_test_runner.sh test_walk_stall
## Exit 0 = every leg passed.
extends SceneTree

const GlobeBoot = preload("res://tests/support/globe_boot.gd")
const PlayerScript = preload("res://entities/globe_player.gd")
const EntityScript = preload("res://core/entities/entity.gd")

## The mark behind the wall: far enough that the blocker is decisive, close
## enough that a detour plus the walk fits the door's budget. Six metres out on
## the flat part of the bench: measured, a 12 m line crosses a 2.5 m drop, and a
## three-dimensional gap that includes a fall grades the terrain, not the walk.
const TARGET_M: float = 6.0
## Strike's authored reach on the band the slice casts (slot 1, 2.8 m).
const REACH_M: float = 2.8
## The wall: wide enough that a walk must go round, thin enough that the door's
## bounded detour clears it.
const WALL_M: float = 3.0
const WALL_WIDTH_M: float = 12.0
const WALL_HEIGHT_M: float = 2.4
const WALL_THICK_M: float = 0.5
## The control wall: ten side-steps of WALK_DETOUR_M cannot travel round its
## half-width (20 m). Measured before round 113 it was a 180 m box, but a 180 m
## CHORD on a 100 m globe does not lie on the curved ground: the body could pass
## beside it, so the leg graded the terrain. 40 m is still far too wide to round
## and stands on the ground it blocks.
const WIDE_WALL_M: float = 40.0
## The MEASURED wall: the width round-110's probe could not clear inside the
## door's budget, on the SAME flat line and the same 6 m of ground as C (so the
## two stages differ only by the wall). Its half-width (6 m) is ~5.5 side-steps
## at the measured ~1.1 m of lateral travel per cycle.
const LONG_WALL_M: float = 12.0
## Leg A's control: how many physics frames a plain held stick is ALLOWED, and
## how many flat samples of proven stall make it stop (a person stops pushing a
## wall too). The trail is the measurement, so the numbers are not a law.
const HOLD_FRAMES: int = 300
## A sample every this many physics frames (leg A's trail, and the wall check
## both walks share).
const SAMPLE_FRAMES: int = 10
## This many samples that agree within FLAT_M are a stall, as a MEASUREMENT of
## leg A's control -- not a copy of the door's detector.
const STALL_WINDOW: int = 3
## After this many flat samples in a row the control lets go: 0.8 s of holding
## into a wall with no progress is the stall leg B reads on the wire.
const HOLD_FLAT_SAMPLES: int = 8
const FLAT_M: float = 0.05
## The door's own ceiling: `walk_to` clamps `timeout_ms` to 25 s.
const WALK_MS: int = 25000
const WALK_BUDGET_MS: int = 28000
## A successful walk must keep this many of the door's side-steps UNSPENT. The
## first folded run spent 10 of 10 -- the ceiling, on a bench that is not slow
## -- because a side-step restarted itself every stall window; a host half this
## speed would have crossed it and failed a law that was working. The measured
## run after that fix spent 3, so four legs of headroom is a bound a slower host
## still meets, while a walk that is back on the ceiling fails here by name.
const DETOUR_HEADROOM: int = 4
## A short run must not pass as a green one.
const MIN_LEGS: int = 26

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
	_check("the bench world boots with a body in it", _globe != null, "globe=%s" % str(_globe != null))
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
	_drv.set_enabled(true)
	var up: Vector3 = _player.planet_up()
	_check("the body stands on the shell with its own up",
		up.length() > 0.5 and absf(up.length() - 1.0) < 0.001,
		"up=%s radius=%.2f m" % [str(up), _player.planet_distance()])

	# --- the stage: a mark, and a wall between ---------------------------
	# The tangent hint is world +X: the direction this bench's ground was
	# measured flat along (a spawn-forward line crosses a slope and the body
	# slides off it, which is a property of the bench, not of the walk).
	var seat: Vector3 = _player.global_position
	var tangent: Vector3 = _tangent_of(up, Vector3(1, 0, 0))
	var mark := Node3D.new()
	mark.name = "StallMark"
	root.add_child(mark)
	mark.global_position = seat + tangent * TARGET_M
	var wall := _build_wall(seat + tangent * WALL_M, up, tangent, WALL_WIDTH_M)
	var gap0: float = _player.global_position.distance_to(mark.global_position)
	_check("the mark stands %.1f m behind a %.1f m wall" % [TARGET_M, WALL_WIDTH_M],
		absf(gap0 - TARGET_M) < 0.2 and wall != null,
		"gap=%.2f m wall=%s" % [gap0, str(wall != null)])
	# A stage the body can walk THROUGH is not a blocker: the first folded run
	# measured a body crossing a 12 m wall, so its "stall" was the ground under
	# it. Pin the collision first, or every leg after this one grades nothing.
	_check("the wall stands on a layer the body collides with",
		wall != null and (wall.collision_layer & _player.collision_mask) != 0,
		"wall layer=%d body mask=%d" % [wall.collision_layer if wall != null else -1, _player.collision_mask])
	await process_frame
	_tm.set_target("stall_mark", "enemy", "Stall Mark", mark.global_position, mark,
		_target_type())
	await process_frame

	# --- A. the straight hold STALLS (the control, no side-step) ---------
	var straight: Dictionary = await _straight_hold(mark, wall)
	var s_trail: Array = straight.get("trail", [])
	var s_best: float = float(straight.get("best", 1e9))
	var s_stall: int = int(straight.get("stall_samples", 0))
	_check("A a held stick aimed at the mark does NOT reach it",
		not bool(straight.get("reached", true)) and s_best > REACH_M,
		"best=%.2f m over %d frames trail=%s" % [s_best, int(straight.get("frames", 0)), str(s_trail)])
	_check("A the control STALLS (the closing stopped for %d samples while the stick was held)"
		% HOLD_FLAT_SAMPLES,
		s_stall >= HOLD_FLAT_SAMPLES,
		"flat run=%d trail tail=%s" % [s_stall, str(s_trail.slice(maxi(0, s_trail.size() - HOLD_FLAT_SAMPLES - 1)))])
	_check("A the control never passed THROUGH the wall",
		int(straight.get("inside", 0)) == 0,
		"samples inside the wall=%d of %d" % [int(straight.get("inside", 0)), int(straight.get("samples", 0))])
	# Hand the body back the way the door must find it: a human body reading
	# Input, not one left on a virtual stick by the control.
	if _player.has_method("clear_virtual_input"):
		_player.clear_virtual_input()
	var settle: int = 0
	while _player.velocity.length() > 0.2 and settle < 90:
		await physics_frame
		settle += 1
	_check("A the control handed the body back to the keyboard (no virtual stick left)",
		not _player.has_virtual_input(),
		"has_virtual_input=%s speed=%.2f after %d frames" % [str(_player.has_virtual_input()), _player.velocity.length(), settle])

	# --- B. the WIRE says it --------------------------------------------
	# The sample was taken WHILE the stick was still held into the wall (the
	# third flat sample), so this is the stall speaking, not a stopped body.
	var pb: Dictionary = straight.get("wire", {}) if straight.get("wire") is Dictionary else {}
	var wire_moving = pb.get("moving", null)
	var wire_speed: float = float(pb.get("speed", -1.0))
	_check("B the door reports the body as NOT moving while it pushes the wall",
		wire_moving != null and (wire_moving == false or wire_speed < 0.15),
		"moving=%s speed=%.3f" % [str(wire_moving), wire_speed])
	_check("B the wire answers the fields the rig reads (no invented timer)",
		pb.has("moving") and pb.has("speed") and pb.has("facing_deg"),
		"keys=%s" % str(pb.keys()))

	# --- C. the DOOR's own walk goes round it ---------------------------
	# The body is still against the wall from leg A; start from there, which is
	# exactly the state a client is in when its walk has to go round something.
	var escape: Dictionary = await _walk(
		{"at": _point(mark.global_position), "stand": REACH_M, "timeout_ms": WALK_MS},
		WALK_BUDGET_MS, wall)
	print("  C walk diag: speed=%s virtual_frames=%d" % [str(escape.get("speeds", [])), int(escape.get("virtual_frames", -1))])
	print("  C walk path (x,z): %s" % str(escape.get("path", [])))
	var detours: int = int(escape.get("detours", -1))
	# The bound is READ from the owner, not declared here: a copy of the number
	# is exactly what this gate exists to stop keeping.
	var door_consts: Dictionary = _drv.get_script().get_script_constant_map()
	var door_bound: int = int(door_consts.get("WALK_MAX_DETOURS", -1))
	_check("C the door's walk_to gets round the same wall and answers ARRIVED",
		bool(escape.get("arrived", false)),
		"answer=%s" % str(escape))
	_check("C the arrival took at least one bounded side-step (%d allowed by the door)"
		% door_bound,
		detours >= 1 and detours <= door_bound,
		"detours=%d bound=%d" % [detours, door_bound])
	_check("C the arrival keeps %d side-steps in reserve (a slower host must not meet the ceiling)"
		% DETOUR_HEADROOM,
		detours <= door_bound - DETOUR_HEADROOM,
		"detours=%d bound=%d reserve=%d" % [detours, door_bound, door_bound - detours])
	_check("C the door's walk never passed THROUGH the wall",
		int(escape.get("inside", 0)) == 0,
		"samples inside=%d of %d" % [int(escape.get("inside", 0)), int(escape.get("wall_samples", 0))])
	var final_gap: float = _player.global_position.distance_to(mark.global_position)
	_check("C the body ENDED in reach of the mark (the law is arrival, not motion)",
		final_gap <= REACH_M + 0.05,
		"final=%.2f m reach=%.1f m" % [final_gap, REACH_M])
	_check("C the door restored the body's input source after the walk",
		not _player.has_virtual_input(),
		"has_virtual_input=%s" % str(_player.has_virtual_input()))

	# --- E. the 12 m wall (MEASURED) --------------------------------------
	# Round 110's probe could not clear a 12 m wall inside `WALK_MAX_DETOURS`, so
	# the gate staged a 3 m wall only. This stage is the SAME stage as C -- the
	# same flat line, the same seat, the same 6 m of ground -- with one number
	# changed: the wall is 12 m wide instead of 3, so it is an A/B of the wall
	# and not of the terrain. C's furniture is cleared first: a wall left
	# standing behind the body makes the next stage a test of THAT wall
	# (measured once: the body crept 1.1 m in 25 s and never reached its own).
	wall.queue_free()
	mark.queue_free()
	wall = null
	mark = null
	await process_frame
	var up3: Vector3 = _player.planet_up()
	var tangent3: Vector3 = tangent
	var seat3: Vector3 = _player.global_position
	var lat3: Vector3 = up3.cross(tangent3).normalized()
	var long_mark := Node3D.new()
	long_mark.name = "LongMark"
	root.add_child(long_mark)
	long_mark.global_position = seat3 + tangent3 * TARGET_M
	var long_wall := _build_wall(seat3 + tangent3 * WALL_M, up3, tangent3, LONG_WALL_M)
	await process_frame
	_tm.set_target("long_mark", "enemy", "Long Mark", long_mark.global_position, long_mark,
		_target_type())
	await process_frame
	var long_start := Time.get_ticks_msec()
	var long_walk: Dictionary = await _walk(
		{"at": _point(long_mark.global_position), "stand": REACH_M, "timeout_ms": WALK_MS},
		WALK_BUDGET_MS, long_wall)
	var long_took: int = Time.get_ticks_msec() - long_start
	var lateral3: Vector3 = up3.cross(tangent3).normalized()
	var side3: float = absf((_player.global_position - seat3).dot(lateral3))
	var long_detours: int = int(long_walk.get("detours", -1))
	var long_reason := str(long_walk.get("reason", ""))
	var long_arrived: bool = bool(long_walk.get("arrived", false))
	print("  E 12 m wall: took=%d ms detours=%d inside=%d gap=%.2f m lateral=%.2f m" % [
		long_took, long_detours, int(long_walk.get("inside", -1)),
		_player.global_position.distance_to(long_mark.global_position), side3])
	# WHAT THE 12 m WALL MEASURES, named rather than guessed. On this bench the
	# law spends the whole 25 s ceiling: ~5 side-steps of 2.5 m at 55 deg buy
	# about 1.1 m of lateral travel each, so the budget carries roughly 5.5 m of
	# lateral room against this wall's 6 m half-width. The leg therefore pins the
	# SHAPE of the answer, not a verdict on the wall (a better law would clear
	# it, and must not fail here): it ends inside its budget, by name, it spends
	# bounded side-steps, and it never walks through the wall.
	_check("E the 12 m walk ends inside the door's budget (arrived, or by name)",
		long_arrived or long_reason != "",
		"arrived=%s reason='%s' took=%d ms" % [str(long_arrived), long_reason, long_took])
	_check("E a 12 m wall that is NOT reached is refused BY NAME, not by silence",
		long_arrived or long_reason.contains("stalled") or long_reason.contains("timed out"),
		"reason='%s'" % long_reason)
	_check("E the 12 m walk spends bounded side-steps (%d allowed by the door)" % door_bound,
		long_detours >= 0 and long_detours <= door_bound,
		"detours=%d bound=%d" % [long_detours, door_bound])
	_check("E the 12 m walk never passed THROUGH its wall",
		int(long_walk.get("inside", 0)) == 0,
		"samples inside=%d of %d" % [int(long_walk.get("inside", 0)), int(long_walk.get("wall_samples", 0))])
	print("  E answer=%s" % str(long_walk))
	print("  E path (x,z): %s" % str(long_walk.get("path", [])))
	print("  E gaps (m): %s" % str(long_walk.get("gaps", [])))
	print("  E marks: %s" % str(long_walk.get("marks", [])))
	# D's stage needs open ground too, and a line of its own: free this wall and
	# take the perpendicular tangent.
	long_wall.queue_free()
	long_mark.queue_free()
	await process_frame

	# --- D. unreachable fails BY NAME -----------------------------------
	# A wall 40 m wide cannot be gone round by the door's bounded detours, so the
	# walk must end inside its budget with a sentence -- not hang, and not claim
	# it arrived.
	var up2: Vector3 = _player.planet_up()
	# The SAME line E measured: a wall on the body's own bearing is what the body
	# can actually meet (a fresh tangent could point at ground it cannot walk and
	# grade the bench instead of the law).
	var tangent2: Vector3 = tangent

	var far_mark := Node3D.new()
	far_mark.name = "FarMark"
	root.add_child(far_mark)
	far_mark.global_position = _player.global_position + tangent2 * TARGET_M
	var wide := _build_wall(_player.global_position + tangent2 * WALL_M, up2, tangent2, WIDE_WALL_M)
	await process_frame
	_tm.set_target("far_mark", "enemy", "Far Mark", far_mark.global_position, far_mark,
		_target_type())
	await process_frame
	var stuck: Dictionary = await _walk(
		{"at": _point(far_mark.global_position), "stand": REACH_M, "timeout_ms": WALK_MS},
		WALK_BUDGET_MS, wide)
	var reason := str(stuck.get("reason", ""))
	_check("D a wall too wide for the bounded detour is NOT reached",
		not bool(stuck.get("arrived", true)),
		"answer=%s" % str(stuck))
	_check("D the walk fails BY NAME inside its budget (it does not hang)",
		reason.contains("stalled") or reason.contains("timed out"),
		"reason='%s'" % reason)
	# The stick is released at the answer, and the body COASTS to a stop: the
	# residual velocity belongs to the last held frame, not to the walk.
	var coast: int = 0
	while _player.velocity.length() > 1.0 and coast < 60:
		await physics_frame
		coast += 1
	_check("D the unreachable walk released the stick and restored the keyboard",
		not _player.has_virtual_input() and _player.velocity.length() < 1.0,
		"has_virtual_input=%s speed=%.2f after %d frames" % [
			str(_player.has_virtual_input()), _player.velocity.length(), coast])
	_check("D the unreachable walk never passed through its wall",
		int(stuck.get("inside", 0)) == 0,
		"samples inside=%d of %d" % [int(stuck.get("inside", 0)), int(stuck.get("wall_samples", 0))])

	_player.set_virtual_input(Vector2.ZERO, false)
	for node in [wall, wide, mark, far_mark]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	await GlobeBoot.teardown(_globe, self)
	_finish()


## Leg A's control: aim ONCE at the mark, then hold the stick. No side-step, no
## stall response -- that is the whole point of a negative control. Every sample
## is checked against the wall's own box, so "the walker did not phase through
## it" is measured, and the trail is what proves the closing stopped. The wire
## block is captured on the third flat sample, while the stick is still held,
## and the hold ends after HOLD_FLAT_SAMPLES flat samples.
func _straight_hold(mark: Node3D, wall: Node3D) -> Dictionary:
	var trail: Array = []
	var samples: int = 0
	var inside: int = 0
	var best: float = 1e9
	var flat_run: int = 0
	var stall_samples: int = 0
	var wire: Dictionary = {}
	var last: float = -1.0
	var frames: int = 0
	var up: Vector3 = _player.planet_up()
	_player.look_yaw = float(PlayerScript.facing_yaw(up, mark.global_position - _player.global_position))
	await physics_frame
	_player.set_virtual_input(Vector2(0, 1), false)
	for i in range(HOLD_FRAMES):
		await physics_frame
		frames = i + 1
		if i % SAMPLE_FRAMES != SAMPLE_FRAMES - 1:
			continue
		var d: float = _player.global_position.distance_to(mark.global_position)
		samples += 1
		trail.append(snappedf(d, 0.01))
		best = minf(best, d)
		if wall != null and is_instance_valid(wall) and _inside_wall(wall, _player.global_position, 0.10):
			inside += 1
		flat_run = flat_run + 1 if last >= 0.0 and absf(d - last) < FLAT_M else 0
		last = d
		stall_samples = flat_run
		if flat_run == STALL_WINDOW and wire.is_empty():
			# The stall is speaking NOW: read the door's own word for it.
			var obs0: Dictionary = _drv.observe()
			wire = obs0.get("player", {}) if obs0.get("player") is Dictionary else {}
		if flat_run >= HOLD_FLAT_SAMPLES:
			break
	_player.set_virtual_input(Vector2.ZERO, false)
	return {"trail": trail, "best": best, "inside": inside, "samples": samples,
		"stall_samples": stall_samples, "wire": wire, "frames": frames,
		"reached": best <= REACH_M}


## Ask the OWNER: submit the walk the way the door does and poll for the parked
## answer. This is the same two calls `agent_door._call` makes, so a green here
## is the wire's own path, not a private second walk law. While the answer is
## pending, every SAMPLE_FRAMES physics frames the body is checked against the
## wall's box, so the "never phased through" leg is measured during the walk.
func _walk(args: Dictionary, budget_ms: int, wall: Node3D) -> Dictionary:
	var rid: int = _drv.submit("act", {"id": "walk_to", "args": args})
	var deadline: int = Time.get_ticks_msec() + budget_ms
	var inside: int = 0
	var wall_samples: int = 0
	var frame: int = 0
	# The body's own motion while the door owns the stick: how much of the wait
	# the walk was actually WALKING. A walk that answers "closed 2.8 m" after
	# 20 s and held the stick for 20 s is a slow body; one that held it for half
	# a second is a walk that stopped ticking.
	var speeds: Array = []
	var path: Array = []
	var gaps: Array = []
	var marks: Array = []
	var virtual_frames: int = 0
	var target_point: Vector3 = Vector3(args.get("at", {}).get("x", 0.0), args.get("at", {}).get("y", 0.0), args.get("at", {}).get("z", 0.0))
	while Time.get_ticks_msec() < deadline:
		var resp: Dictionary = _drv.poll(rid)
		if not resp.is_empty():
			resp["inside"] = inside
			resp["wall_samples"] = wall_samples
			resp["speeds"] = speeds
			resp["path"] = path
			resp["gaps"] = gaps
			resp["marks"] = marks
			resp["virtual_frames"] = virtual_frames
			return resp
		await physics_frame
		frame += 1
		if _player.has_virtual_input():
			virtual_frames += 1
		if frame % 30 == 0:
			speeds.append(snappedf(_player.velocity.length(), 0.01))
			path.append(Vector2(snappedf(_player.global_position.x, 0.01), snappedf(_player.global_position.z, 0.01)))
			gaps.append(snappedf(_player.global_position.distance_to(target_point), 0.01))
			# What the walk is AIMING at, and how much of its travel was along
			# and across the stage's own line: the two numbers that separate
			# "the law aimed wrong" from "the ground would not carry it".
			marks.append("yaw=%.0f v=%.1f" % [rad_to_deg(float(_player.get("look_yaw"))), _player.velocity.length()])
		if frame % SAMPLE_FRAMES != 0:
			continue
		wall_samples += 1
		if wall != null and is_instance_valid(wall) and _inside_wall(wall, _player.global_position, 0.10):
			inside += 1
	if _drv.has_method("drop"):
		_drv.drop(rid)
	return {"ok": false, "arrived": false, "inside": inside, "wall_samples": wall_samples,
		"reason": "the test's own budget ran out waiting for walk_to"}


## A wall stands on the shell: its local X is lateral, Y is the body's up, Z is
## the walk direction, so its thickness faces the walker.
func _build_wall(seat: Vector3, up: Vector3, tangent: Vector3, width_m: float) -> Node3D:
	# Right-handed: local X lateral, local Y the body's up, local Z the walk
	# direction, so `size.z` is the thickness that faces the walker.
	var lateral: Vector3 = up.cross(tangent).normalized()
	var wall := StaticBody3D.new()
	wall.name = "WalkWall"
	var layers = load("res://core/schemas/layer_profile.gd")
	# The stage stands on a layer the BODY collides with, whatever this bench's
	# layer profile calls it: a wall the body can walk through grades nothing.
	wall.collision_layer = _player.collision_mask if _player != null and _player.collision_mask != 0 else layers.layer_bit("solid")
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


func _point(p: Vector3) -> Dictionary:
	return {"x": p.x, "y": p.y, "z": p.z}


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
