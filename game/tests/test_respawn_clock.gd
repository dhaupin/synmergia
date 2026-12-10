## test_respawn_clock.gd - the one clock every "the body comes back" family reads.
##
## Run: sh ./scripts/godot_test_runner.sh test_respawn_clock -j 1
##
## What this gate holds:
##   - the families are DATA (data/balance/respawn_families.json): each one has
##     a label, the field its seconds are authored in, a default inside its own
##     bounds, and a policy; `instance_rearm` has no interval by design;
##   - one door answers the interval (`interval_for`), clamped to the family's
##     floor and ceiling, with -1 and a named refusal for an unknown family;
##   - one door schedules (`schedule`) and refuses a 'never' family, an unknown
##     family and a missing callable BY NAME;
##   - the pending list fires oldest-first when the line moves, cancel works and
##     a cancelled return never fires;
##   - and the line is the ONLY source of a return: with the clock taken by a
##     test, real time passing returns nobody, and `advance` does. That is the
##     leg that stops the suite from replacing a real wait with a flag.
##
## Nothing here waits for a game's respawn interval: the point of the clock is
## that a test moves it.
extends SceneTree

var _pass := 0
var _fail := 0
var _clock = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== RESPAWN CLOCK TEST ===")
	_clock = root.get_node_or_null("RespawnClock")
	_assert(_clock != null, "the clock is an autoload")
	if _clock == null:
		_finish()
		return

	# --- A. families are data ------------------------------------------------
	var families: Array = _clock.families()
	# The count is the TABLE's, not a literal: a family added to
	# respawn_families.json must not need this file edited, and a family the
	# clock failed to load must not slip through.
	var authored: Array = _authored_family_ids()
	_assert(families.size() == authored.size(),
		"every authored family is loaded (%d of %d)" % [families.size(), authored.size()])
	for expected in ["enemy_wildlife", "guard", "player_death", "arena_respawn", "instance_rearm",
			"quest_daily", "quest_weekly"]:
		_assert(_clock.has_family(expected), "family '%s' exists" % expected)
	var sorted_ok := true
	var previous := ""
	for id in families:
		if previous != "" and str(id) < previous:
			sorted_ok = false
		previous = str(id)
	_assert(sorted_ok, "the family list is sorted (a report reads in a stable order)")

	for row in _clock.describe():
		var id: String = str(row["id"])
		var policy: String = str(row["policy"])
		_assert(str(row["label"]) != "", "%s has a label" % id)
		_assert(str(row["source"]) != "", "%s names where its seconds are authored" % id)
		_assert(policy in ["timed", "never"], "%s has a known policy ('%s')" % [id, policy])
		if policy == "timed":
			var lo: float = float(row["min_seconds"])
			var hi: float = float(row["max_seconds"])
			var dflt: float = float(row["default_seconds"])
			_assert(dflt >= lo and dflt <= hi,
				"%s default %.1fs sits inside [%.1f..%.1f]" % [id, dflt, lo, hi])
	_assert(str(_clock.family("instance_rearm")["policy"]) == "never",
		"instance_rearm authors no interval (a cleared room stays cleared)")

	# --- B. the interval door clamps ----------------------------------------
	_assert(is_equal_approx(_clock.interval_for("enemy_wildlife", 2.0), 2.0),
		"an authored 2s wildlife interval is honoured")
	_assert(is_equal_approx(_clock.interval_for("enemy_wildlife"), 60.0),
		"an unauthored interval falls to the family default (60s)")
	_assert(is_equal_approx(_clock.interval_for("enemy_wildlife", 0.2), 1.0),
		"0.2s is lifted to the wildlife floor (1s)")
	_assert(is_equal_approx(_clock.interval_for("guard", 999999.0), 3600.0),
		"a pathological guard delay is clamped to its ceiling (3600s)")
	_assert(is_equal_approx(_clock.interval_for("player_death", 0.0), 0.0),
		"a zero-second death return keeps its floor of zero")
	_assert(is_equal_approx(_clock.interval_for("no_such_family", 5.0), -1.0),
		"an unknown family has no interval")
	_assert(str(_clock.last_refusal).contains("no_such_family"),
		"the unknown-family refusal names the family asked for")
	_assert(_clock.family("no_such_family").is_empty(), "an unknown family resolves to nothing")

	# --- C. the schedule door refuses by name -------------------------------
	var nothing := func() -> void: pass
	_assert(_clock.schedule("no_such_family", 1.0, nothing) == -1,
		"scheduling an unknown family is refused")
	_assert(str(_clock.last_refusal).contains("known:"),
		"the refusal lists the known families")
	_assert(_clock.schedule("instance_rearm", 1.0, nothing) == -1,
		"scheduling a 'never' family is refused (a cleared room does not re-arm)")
	_assert(str(_clock.last_refusal).contains("instance_rearm")
			and str(_clock.last_refusal).contains("no interval"),
		"the 'never' refusal names the family and the missing interval")
	_assert(_clock.schedule("enemy_wildlife", 1.0, Callable()) == -1,
		"a schedule with no callable is refused")

	# --- D. firing order, cancel, zero --------------------------------
	_clock.take_control()
	_assert(_clock.is_controlled(), "the test owns the clock")
	var order: Array[String] = []
	_clock.pending()
	var h_slow: int = _clock.schedule("guard", 5.0, func() -> void: order.append("slow"), "guard")
	var h_fast: int = _clock.schedule("enemy_wildlife", 3.0, func() -> void: order.append("fast"), "wolf")
	_assert(h_slow > 0 and h_fast > 0 and h_slow != h_fast,
		"two returns get two distinct handles")
	_assert(_clock.pending() == 2, "two returns are pending")
	_assert(_clock.advance(2.9) == 0, "2.9s fires nobody")
	_assert(order.is_empty(), "no callback ran before its time")
	_assert(_clock.advance(0.2) == 1, "3.1s fires exactly one")
	_assert(order.size() == 1 and order[0] == "fast",
		"the earlier return fires first, whatever the schedule order")
	_assert(_clock.pending() == 1, "one return remains")
	_assert(_clock.advance(5.0) == 1, "the later return fires on its own time")
	_assert(order.size() == 2 and order[1] == "slow", "the later return followed")

	var h_cancel: int = _clock.schedule("player_death", 4.0, func() -> void: order.append("cancelled"), "hero")
	_assert(_clock.cancel(h_cancel), "a pending return can be cancelled")
	_assert(not _clock.cancel(h_cancel), "cancelling twice is refused")
	_clock.advance(10.0)
	_assert(order.size() == 2, "a cancelled return never fires")

	var zero_fired: Array[int] = []
	_clock.schedule("player_death", 0.0, func() -> void: zero_fired.append(1), "hero")
	_clock.advance(0.0)
	_assert(zero_fired.size() == 1, "a zero-second return fires as soon as the line is read")

	# --- E. frozen clock: real time is not what returns a body -------------
	var wall_fired: Array[int] = []
	_clock.schedule("enemy_wildlife", 1.0, func() -> void: wall_fired.append(1), "frozen")
	await create_timer(0.4).timeout
	await process_frame
	_assert(wall_fired.is_empty() and _clock.pending("enemy_wildlife") == 1,
		"with the clock controlled, 400 ms of real time returns nobody")
	_assert(_clock.advance(1.0) == 1, "advancing the clock is what returns the body")
	_assert(wall_fired.size() == 1, "the frozen return ran when the line moved")
	_clock.release()
	_assert(not _clock.is_controlled(), "the clock is handed back to real time")

	# --- F. no family bypasses the clock with a private timer --------------
	var bypass := _scan_for_bypassing_timers()
	_assert(bypass.is_empty(), "no respawn path schedules a private SceneTreeTimer (%s)" % str(bypass))

	_finish()


## Read the four files that used to own a private timer and refuse a respawn
## scheduled off the tree's own clock. `globe_world.gd` legitimately awaits a
## half-second timer somewhere else; a line that mentions a respawn may not.
func _scan_for_bypassing_timers() -> Array[String]:
	var offenders: Array[String] = []
	var owners := {
		"guard": "res://entities/guard.gd",
		"respawn_service": "res://core/services/respawn_service.gd",
		"arena_instance": "res://scenes/instances/arena_instance.gd",
		"globe_world": "res://scenes/worlds/globe_world.gd",
	}
	for owner in owners.keys():
		var path: String = owners[owner]
		if not FileAccess.file_exists(path):
			offenders.append("%s: missing file %s" % [owner, path])
			continue
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line: String = lines[i]
			if not line.contains("create_timer"):
				continue
			if owner == "globe_world" and not line.to_lower().contains("respawn"):
				continue  # an unrelated await, not a return
			offenders.append("%s:%d %s" % [owner, i + 1, line.strip_edges()])
	return offenders


## The family ids the data file authors, read once so the count cannot drift.
func _authored_family_ids() -> Array:
	var out: Array = []
	var path := "res://data/balance/respawn_families.json"
	if not FileAccess.file_exists(path):
		return out
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return out
	var rows: Variant = (parsed as Dictionary).get("families", {})
	if rows is Dictionary:
		for id in (rows as Dictionary).keys():
			out.append(str(id))
	return out


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % label)
	else:
		_fail += 1
		print("FAIL: %s" % label)


func _finish() -> void:
	if _clock != null and _clock.is_controlled():
		_clock.release()
	print("TestRespawnClock: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
