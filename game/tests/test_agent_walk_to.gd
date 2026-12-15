## test_agent_walk_to.gd - the door's ONE walk law (`walk_to`).
##
## Round 108 shipped the six theme-touched panes, but two of them were never
## framed: the vault sits behind `MenuManager._banker_gate` (a banker within
## 14 m) and the vendor opens only from an NPC dialog, and the body stands
## 21-25 m away. The door could hold a stick (`move`) and turn (`look`), so a
## rig had to close the homing loop itself over HTTP -- and never did.
##
## This gate grades the law that closes it, on the REAL globe body:
##
##   A. ARRIVAL: `walk_to {at: ...}` walks there and answers `arrived: true`
##      with the gap it closed, not `ok:true` over a body that moved 0.00 m.
##   B. THE KEYBOARD COMES BACK: the human body reads Input again after the
##      walk (a plain `stop` leaves it on virtual input -- a silent dead
##      keyboard), and it really stands inside the stand radius.
##   C. REFUSALS BY NAME: an unknown npc id, and a walk with no target, each
##      answer a sentence -- never a timeout that blames the world.
##   D. NO CHANNEL, NO WALK: a direct `act()` (no request to answer to) is
##      refused, so a caller cannot start a walk nobody hears about.
##   E. BLOCKED IS BOUNDED: a wall wide enough that the bounded side-step
##      cannot clear it ends the walk by NAME inside its budget, releases the
##      stick, and the body is NOT in reach.
##   F. A HANDLE IS A TARGET: `walk_to {handle: ...}` aims at that body. The
##      seat reader used to claim the same `handle` arg, so a live dungeon
##      walk answered "unknown principal 'world:entity_45'". A miss now names
##      the TARGET, and a live body's handle is walkable.
##
## Run: sh ./scripts/godot_test_runner.sh test_agent_walk_to
## Exit 0 = every leg passed.
extends SceneTree

const GlobeBoot = preload("res://tests/support/globe_boot.gd")

## The mark the walk must reach, and the stand radius it answers with. The
## direction is the direction the boot already FACES the village in: measured
## on the bench, the plaza's paved lip is 0.9 m along world +Z while the
## spawn-forward line is open past 9 m, and a walk into the lip stalls on a
## seam (which is why leg E stages its own wall instead of trusting a bearing).
const MARK_M: float = 7.0
const STAND_M: float = 2.0
## The blocker: wide enough that six bounded side-steps cannot go round it.
const WIDE_WALL_M: float = 40.0
const WALL_HEIGHT_M: float = 2.4
const WALL_THICK_M: float = 0.5
## A short run must not pass as a green one.
const MIN_LEGS: int = 14

var _pass: int = 0
var _fail: int = 0
var _globe: Node = null
var _player: Node = null
var _drv: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== AGENT WALK TO ===")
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
	var pm := root.get_node_or_null("PlayerManager")
	if pm != null:
		pm.local_player = _player
	_drv = root.get_node_or_null("AgentDriver")
	_check("the door is live", _drv != null, "AgentDriver=%s" % str(_drv != null))
	if _drv == null:
		_finish()
		return
	_drv.set_enabled(true)

	# --- A. a mark 9 m away: the walk arrives ------------------------------
	var up: Vector3 = _player.planet_up()
	var tangent: Vector3 = _tangent_of(up, -_player.global_transform.basis.z)
	var mark := Node3D.new()
	mark.name = "WalkMark"
	root.add_child(mark)
	mark.global_position = _player.global_position + tangent * MARK_M
	var start_gap: float = _player.global_position.distance_to(mark.global_position)
	var a: Dictionary = await _walk({"at": _point(mark.global_position), "stand": STAND_M, "timeout_ms": 12000})
	_check("A walk_to answers on ARRIVAL, not on a set stick",
		bool(a.get("arrived", false)),
		"answer=%s" % str(a))
	_check("A the answer carries the gap and the stand radius the door used",
		a.has("distance_m") and a.has("stand_m") and float(a.get("stand_m", 0.0)) == STAND_M,
		"distance_m=%s stand_m=%s" % [str(a.get("distance_m")), str(a.get("stand_m"))])
	_check("A the answer names the gap the body closed (it started %.1f m away)"
		% start_gap,
		absf(float(a.get("started_m", -1.0)) - start_gap) < 0.5,
		"started_m=%s" % str(a.get("started_m")))
	_check("A the body really stands inside the stand radius",
		_player.global_position.distance_to(mark.global_position) <= STAND_M + 0.05,
		"final=%.2f m" % _player.global_position.distance_to(mark.global_position))
	_check("A the answer came back through submit/poll (the door's parked path)",
		int(a.get("__status", 0)) == 0 and a.has("samples"),
		"keys=%s" % str(a.keys()))
	_check("B the human body reads the keyboard again after the walk",
		not _player.has_virtual_input(),
		"has_virtual_input=%s" % str(_player.has_virtual_input()))

	# --- C. refusals by name ---------------------------------------------
	var b: Dictionary = await _walk({"npc": "npc_does_not_exist"})
	_check("C an unknown npc id is refused BY NAME",
		not bool(b.get("ok", true)) and String(b.get("reason", "")).contains("no live body answers"),
		"reason='%s'" % String(b.get("reason", "")))
	var c: Dictionary = await _walk({})
	_check("C a walk with no target is refused BY NAME, and names all three ways",
		not bool(c.get("ok", true)) and String(c.get("reason", "")).contains("'npc'")
		and String(c.get("reason", "")).contains("'handle'") and String(c.get("reason", "")).contains("'at'"),
		"reason='%s'" % String(c.get("reason", "")))
	# --- D. no request channel, no walk ----------------------------------
	var d: Dictionary = _drv.act("walk_to", {"at": _point(mark.global_position)})
	_check("D a direct act (no request to answer to) is refused, not silently started",
		not bool(d.get("ok", true)) and String(d.get("reason", "")).contains("request channel"),
		"reason='%s'" % String(d.get("reason", "")))

	# --- E. blocked is bounded, and says so ------------------------------
	var up2: Vector3 = _player.planet_up()
	var tangent2: Vector3 = _tangent_of(up2, -_player.global_transform.basis.z)
	var blocked := Node3D.new()
	blocked.name = "BlockedMark"
	root.add_child(blocked)
	blocked.global_position = _player.global_position + tangent2 * MARK_M
	var wall := _build_wall(_player.global_position + tangent2 * 3.0, up2, tangent2, WIDE_WALL_M)
	var e: Dictionary = await _walk({"at": _point(blocked.global_position), "stand": STAND_M, "timeout_ms": 15000}, 17000)
	var e_reason: String = String(e.get("reason", ""))
	_check("E a blocked walk ends BY NAME inside its budget (stalled, or timed out)",
		not bool(e.get("ok", true)) and (e_reason.contains("stalled") or e_reason.contains("timed out")),
		"reason='%s'" % e_reason)
	_check("E the blocked walk did NOT claim arrival", not bool(e.get("arrived", false)),
		"arrived=%s" % str(e.get("arrived", "absent")))
	# The stick is released at the answer, and the body COASTS to a stop: the
	# residual velocity of the last held frame is the body's, not the walk's, so
	# the leg waits for the coast instead of reading a speed at the instant of
	# the answer.
	var coast: int = 0
	while _player.velocity.length() > 1.0 and coast < 60:
		await physics_frame
		coast += 1
	_check("E the blocked walk released the stick and the body coasted to a stop",
		not _player.has_virtual_input() and _player.velocity.length() < 1.0,
		"has_virtual_input=%s speed=%.2f after %d frames" % [str(_player.has_virtual_input()), _player.velocity.length(), coast])

	# --- F. a handle is a TARGET, not a seat -----------------------------
	var f: Dictionary = await _walk({"handle": "world:no_such_body"})
	_check("F a handle target is read as a TARGET, not as a principal seat",
		not bool(f.get("ok", true))
		and String(f.get("reason", "")).contains("world handle 'no_such_body'")
		and not String(f.get("reason", "")).contains("principal"),
		"reason='%s'" % String(f.get("reason", "")))
	var f2: Dictionary = await _walk({"handle": "world:" + str(_player.entity_id), "stand": 3.0, "timeout_ms": 6000})
	_check("F and a live body's handle is walkable (never 'unknown principal')",
		not String(f2.get("reason", "")).contains("principal"),
		"answer=%s" % str(f2))

	wall.queue_free()
	mark.queue_free()
	blocked.queue_free()
	await GlobeBoot.teardown(_globe, self)
	_finish()


## Submit the walk the way the door does and poll for the parked answer. This is
## the same two calls `agent_door._call` makes, so a green here is the wire's
## own path, not a private one.
func _walk(args: Dictionary, budget_ms: int = 26000) -> Dictionary:
	var rid: int = _drv.submit("act", {"id": "walk_to", "args": args})
	var deadline: int = Time.get_ticks_msec() + budget_ms
	while Time.get_ticks_msec() < deadline:
		var resp: Dictionary = _drv.poll(rid)
		if not resp.is_empty():
			return resp
		await physics_frame
	if _drv.has_method("drop"):
		_drv.drop(rid)
	return {"ok": false, "reason": "the test's own budget ran out waiting for walk_to"}


func _point(p: Vector3) -> Dictionary:
	return {"x": p.x, "y": p.y, "z": p.z}


## A wall stands on the shell: its local X is lateral, Y is the body's up, Z is
## the walk direction, so its thickness faces the walker.
func _build_wall(seat: Vector3, up: Vector3, tangent: Vector3, width_m: float) -> Node3D:
	var lateral: Vector3 = tangent.cross(up).normalized()
	var wall := StaticBody3D.new()
	wall.name = "WalkWall"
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


func _tangent_of(up: Vector3, hint: Vector3) -> Vector3:
	var t: Vector3 = hint - up * hint.dot(up)
	if t.length_squared() < 0.01:
		t = Vector3(0, 0, 1) - up * Vector3(0, 0, 1).dot(up)
	return t.normalized()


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
	print("AGENT_WALK_TO: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
