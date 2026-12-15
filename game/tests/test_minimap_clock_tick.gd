# test_minimap_clock_tick.gd - the minimap's clock is a TIME, and it moves.
#
# The defect (measured 2026-12-12 in a live 800x450 frame, then in the code):
# the plaque's label was the authored literal `12:00`, and `WorldService`
# announces a change only when the PHASE flips (dawn / day / dusk / night).
# The round-99 fix made the words a pure law (`clock_readout.gd`) and SEEDED
# them from the world clock once. Seeding once is still not a clock: inside one
# phase the plaque could lag the world by up to an hour.
#
# What is pinned here, on a REAL minimap built in this run:
#   A  the plaque builds, and its words are seeded from the WORLD's hour and
#      minute (not a literal, not the UNSET placeholder).
#   B  A MINUTE MOVES IT, WITH NO PHASE SIGNAL. The world is set forward inside
#      one phase; the plaque follows, and `time_changed` never fires -- so the
#      leg proves the tick, not a lucky signal.
#   C  ONE MORE MINUTE MOVES IT AGAIN.
#   D  THE WORDS ARE THE LAW'S WORDS: the label equals `ClockReadout.words()`
#      for the live clock, and `ClockReadout.is_time()` accepts it.
#   E  NO FABRICATED TIME: an out-of-range hour is CLAMPED by the law, never
#      wrapped into a plausible one.
#
# Run:
#   godot --headless --path game --script res://tests/test_minimap_clock_tick.gd
#
# Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

## NO `preload` of the minimap: its body names the `PlayerManager` autoload, and
## a parse-time preload resolves identifiers before the autoloads exist, so the
## whole test fails to compile (measured: `Identifier not found: PlayerManager`,
## then the run hangs because the coroutine never reaches `quit`). It is
## `load()`ed at RUNTIME instead, where the autoloads are live.
const ClockReadout := preload("res://ui/components/clock_readout.gd")

## The readout tick is 2 Hz (0.5 s). A leg waits this long, which is one whole
## tick plus a frame of slack -- the readout is a label, not a per-frame string.
const TICK_WAIT_S: float = 0.8

var _checks: int = 0
var _fails: int = 0
var _phase_events: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label + ((" -- " + detail) if detail != "" else ""))


func _run() -> void:
	var ws: Node = root.get_node_or_null(NodePath("WorldService"))
	_check("the world clock service is live", ws != null)
	if ws == null:
		_finish()
		return
	var original := int(ws.get("world_time_minutes"))

	# --- A. the plaque seeds from the world's own hour + minute ---------------
	print("-- A it reads the world clock")
	ws.call("set_world_time", 60 * 3 + 30)
	var minimap_script = load("res://ui/components/minimap.gd")
	_check("the minimap script loads at runtime", minimap_script != null)
	if minimap_script == null:
		_finish()
		return
	var minimap = minimap_script.new()
	minimap.name = "ClockTickProbe"
	root.add_child(minimap)
	await create_timer(TICK_WAIT_S).timeout
	var label: Label = minimap.get("_time_label")
	_check("the plaque builds a TimeLabel", label != null)
	if label == null:
		_finish()
		return
	var hour: int = int(ws.call("get_current_hour"))
	var minute: int = int(ws.get("world_time_minutes")) % 60
	var expected := ClockReadout.words(hour, minute)
	_check("the words are seeded from the world clock (%s, hour %d minute %d)" % [
		label.text, hour, minute], label.text == expected,
		"shown='%s' expected='%s'" % [label.text, expected])
	_check("the plaque no longer shows the authored literal 12:00", label.text != "12:00", label.text)
	_check("the words name a real 24-hour time", ClockReadout.is_time(label.text), label.text)

	# --- B. ONE MINUTE MOVES IT, WITH NO PHASE SIGNAL ------------------------
	print("-- B a minute moves it, with no phase signal")
	_phase_events = 0
	if ws.has_signal("time_changed"):
		ws.connect("time_changed", _on_phase)
	# 03:30 -> 03:31 is the SAME phase (night), so the phase signal is silent.
	ws.call("set_world_time", 60 * 3 + 31)
	await create_timer(TICK_WAIT_S).timeout
	_check("the world really moved one minute", int(ws.get("world_time_minutes")) % 60 == 31,
		"minute=%d" % (int(ws.get("world_time_minutes")) % 60))
	_check("no phase signal fired for the change (so this is the TICK)", _phase_events == 0,
		"%d phase events" % _phase_events)
	_check("the plaque followed the minute (03:30 -> %s)" % label.text, label.text == "03:31",
		"shown='%s'" % label.text)

	# --- C. one more minute, and the words are the law's --------------------
	print("-- C the next minute")
	ws.call("set_world_time", 60 * 3 + 32)
	await create_timer(TICK_WAIT_S).timeout
	var want := ClockReadout.words(int(ws.call("get_current_hour")),
		int(ws.get("world_time_minutes")) % 60)
	_check("the plaque follows again (%s)" % label.text, label.text == want,
		"shown='%s' expected='%s'" % [label.text, want])
	_check("the words still agree with the law's own formatter", label.text == want)

	# --- D. a phase change still lands (the original wire must not be lost) --
	print("-- D the phase wire still lands")
	ws.call("set_world_time", 60 * 12)  # noon: a real phase flip
	await create_timer(TICK_WAIT_S).timeout
	_check("noon reads 12:00 through the world clock (not the literal)", label.text == "12:00",
		label.text)

	# --- E. no fabricated time: out-of-range input is clamped ----------------
	print("-- E the law clamps, it never wraps")
	minimap.call("write_clock", 25, 70)
	_check("hour 25 becomes 23, minute 70 becomes 59", label.text == "23:59", label.text)
	minimap.call("write_clock", 0, 5)
	_check("a real reading still paints normally", label.text == "00:05", label.text)

	# --- tidy: leave the world where it was ---------------------------------
	if ws.has_signal("time_changed") and ws.is_connected("time_changed", _on_phase):
		ws.disconnect("time_changed", _on_phase)
	ws.call("set_world_time", original)
	minimap.queue_free()
	await process_frame
	_finish()


func _on_phase(_time_of_day, _hour) -> void:
	_phase_events += 1


func _finish() -> void:
	print("=== MINIMAP CLOCK TICK: %d passed, %d failed ===" % [_checks - _fails, _fails])
	if _checks == 0:
		quit(2)
		return
	quit(0 if _fails == 0 else 1)
