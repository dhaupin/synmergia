extends SceneTree

## test_health_frame.gd -- the door's `frame` must be a clock that cannot lie.
##
## Round 62 found the lie: GET /health answered `frame` from the EVENT RING
## cursor (`_ring_frame`), which only moves when something is recorded. In a
## quiet world it froze while the render loop ran at 60 fps, so a client that
## waited on `frame` read a live game as wedged -- and the reverse reading (a
## frozen counter is proof of a wedge) was equally false.
##
## The fix separates the two clocks and names the third state:
##   `frame`       -- the render clock: advances every frame the world advances
##   `event_frame` -- the ring cursor /events pairs with (a different clock)
##   `paused`      -- true when a still `frame` means "paused", not "wedged"
##
## A paused tree also used to STOP the driver's _process, so the door's
## submit/poll round-trip ran out its whole 30 s budget and answered 504 while
## the game was alive. The driver now runs under a pause, answers liveness, and
## keeps every mutating verb queued until the resume.
##
## Run: godot --headless --path game --script res://tests/test_health_frame.gd
## Exit 0 = every leg held; a failed leg prints [FAIL] and exits 1.

var _pass := 0
var _fail := 0

var _driver: Node = null
var _door: Node = null

func _initialize() -> void:
	print("=== HEALTH FRAME: a frozen frame must mean a frozen game ===")
	_run.call_deferred()

func _run() -> void:
	var root := get_root()
	_driver = root.get_node_or_null("/root/AgentDriver")
	_check(_driver != null, "the AgentDriver autoload is present")
	if _driver == null:
		_report()
		quit(1)
		return
	var was_enabled: bool = _driver.is_enabled()

	# The door resolves its driver in _ready. It is added while the driver is
	# still in its boot posture, so no TCP listener is bound in a test run; the
	# driver is enabled afterwards, for the route only.
	_door = load("res://core/services/agent_door.gd").new()
	root.add_child(_door)
	_driver.set_enabled(true)

	var a: Dictionary = await _health()
	_check(bool(a.get("ok", false)), "/health answers ok:true", str(a))
	_check(a.has("frame"), "/health keeps its `frame` field (the wire shape stays stable)")
	_check(a.has("event_frame"), "/health names the ring cursor as `event_frame`")
	_check(a.has("paused"), "/health says whether the tree is paused")

	var f0: int = int(a.get("frame", -1))
	var e0: int = int(a.get("event_frame", -1))
	_check(f0 >= 0, "`frame` is a non-negative integer", str(f0))
	_check(e0 >= 0, "`event_frame` is a non-negative integer", str(e0))

	# THE DEFECT: with no event in the ring the old /health answered the ring
	# cursor, so `frame` did not move while the loop ran. The render clock must.
	await _advance(12)
	var b: Dictionary = await _health()
	var f1: int = int(b.get("frame", -1))
	_check(bool(b.get("ok", false)), "/health still answers after 12 frames")
	_check(f1 - f0 >= 5, "`frame` advances over 12 real frames with NO event fired", "%d -> %d" % [f0, f1])
	_check(not bool(b.get("paused", true)), "an unpaused tree says paused:false")

	# A pause is legitimate (GameManager pauses the tree for a load). /health
	# must still ANSWER, name the pause, and NOT advance the world clock.
	paused = true
	await _advance(8)
	var c: Dictionary = await _health()
	var f2: int = int(c.get("frame", -1))
	_check(bool(c.get("ok", false)), "the door answers /health while the tree is PAUSED")
	_check(bool(c.get("paused", false)), "the payload names the pause (paused:true)")
	_check(f2 == f1, "a paused tree does not advance `frame` (the world is not moving)", "%d -> %d" % [f1, f2])

	paused = false
	await _advance(6)
	var d: Dictionary = await _health()
	var f3: int = int(d.get("frame", -1))
	_check(bool(d.get("ok", false)), "the door answers /health after the pause")
	_check(not bool(d.get("paused", true)), "a resumed tree says paused:false")
	_check(f3 > f2, "`frame` resumes after the pause", "%d -> %d" % [f2, f3])

	_driver.set_enabled(was_enabled)
	_door.queue_free()
	_report()
	quit(1 if _fail > 0 else 0)

## GET /health through the REAL route, on a worker thread the way the door
## serves it (the submit/poll round-trip must not run on the main thread).
func _health() -> Dictionary:
	var box: Array = []
	var th := Thread.new()
	th.start(func() -> void:
		box.append(_door._route("GET", "/health", ""))
	)
	var guard: int = 0
	while th.is_alive() and guard < 4000:
		await process_frame
		guard += 1
	th.wait_to_finish()
	if box.is_empty():
		return {"ok": false, "reason": "the door never answered (30 s round-trip)"}
	return box[0]

func _advance(n: int) -> void:
	for i in n:
		await process_frame

func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  [ok]   %s" % what)
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])

func _report() -> void:
	print("=== HEALTH FRAME: %d passed, %d failed ===" % [_pass, _fail])
