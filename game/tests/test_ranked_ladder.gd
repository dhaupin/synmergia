## test_ranked_ladder.gd - a bout leaves a STANDING behind, and the standing
## follows the authored curve.
##
## The gap this gate closes (the product audit): bouts paid XP and gold and
## rated nobody, so a duel had no consequence beyond the purse. The rating is
## now Elo on data/balance/bout_ratings.tres, owned by BoutHostService.
##
##   A. THE RECORD     the authored ladder resolves through DataService, and its
##                     curve is the one the service uses (even = even_gain).
##   B. THE CURVE      an even match moves each side by the authored amount; a
##                     win over a STRONGER opponent pays more; a win over a
##                     weaker one pays less; a LOSS to a weaker one costs more.
##   C. THE DRAW       the clock running out is recorded and moves NEITHER
##                     rating (a decision, not an oversight -- no zero-sum rule).
##   D. THE REFUSALS   a bout that never started, a trial bout, and a one-fighter
##                     room each rate NOBODY and NAME their reason.
##   E. THE RESULT     the result line names BOTH fighters' new ratings, so a
##                     player reads the consequence of one bout in one sentence.
##   F. THE LADDER     a rating is read back through the store after the memory
##                     copy is dropped (a restart keeps the ladder), the stands
##                     are ordered high to low, and the room board renders the
##                     service's own read.
##
## Run headless (the runner takes the name without `.gd`):
##   sh ./scripts/godot_test_runner.sh test_ranked_ladder -j 1
##
## Exit 0 = every leg passed. Any FAIL line exits 1.
extends SceneTree

const MIN_CHECKS: int = 14

var _pass: int = 0
var _fail: int = 0
var _seq: int = 0
var _host = null
var _zone = null
var _arena_scene: GDScript = null
var _record = null


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var host = root.get_node_or_null("BoutHostService")
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	await process_frame
	_check("the bout host, the zone manager and the data service are present",
		host != null and zm != null and ds != null)
	if host == null or zm == null or ds == null:
		return _finish()
	_host = host
	_arena_scene = load("res://scenes/instances/arena_instance.gd")
	if _arena_scene == null:
		_check("the arena room script loads", false)
		return _finish()
	ds.load_balance()
	_record = ds.get_bout_ratings() if ds.has_method("get_bout_ratings") else null
	_check("the rating record resolves through DataService", _record != null and _record.is_valid())
	if _record == null:
		return _finish()
	_check("the record's curve is the service's own (an even match pays even_gain each way)",
		int(_record.delta(1200, 1200, true)) == int(_record.even_gain)
			and int(_record.delta(1200, 1200, false)) == -int(_record.even_gain))
	_check("the service resolves the SAME record (no second ladder in code)",
		_host._rating_data() == _record)
	zm.load_zones()
	_zone = zm.get_zone("zone_arena_coliseum")
	_check("the coliseum zone loads (bouts are hosted in a real zone)", _zone != null)
	if _zone == null:
		return _finish()

	for pid in ["ladder_a", "ladder_b", "ladder_far"]:
		_host.reset_rating(pid)

	# --- A. even match -----------------------------------------------------
	_host.set_rating("ladder_a", int(_record.starting_rating))
	_host.set_rating("ladder_b", int(_record.starting_rating))
	var even := await _rate({"ladder_a": 0, "ladder_b": 1}, 0)
	var even_ok: bool = bool(even.get("rated", false))
	var even_a: int = int(even.get("deltas", {}).get("ladder_a", 0))
	var even_b: int = int(even.get("deltas", {}).get("ladder_b", 0))
	_check("an even match moves each side by the authored even_gain",
		even_ok and even_a == int(_record.even_gain) and even_b == -int(_record.even_gain)
			and int(even.get("ratings", {}).get("ladder_a", 0)) == int(_record.starting_rating) + int(_record.even_gain)
			and int(even.get("ratings", {}).get("ladder_b", 0)) == int(_record.starting_rating) - int(_record.even_gain),
		"a %+d b %+d (even_gain %d)" % [even_a, even_b, int(_record.even_gain)])

	# --- B1. beating a STRONGER opponent pays more -------------------------
	_host.reset_rating("ladder_a")
	_host.reset_rating("ladder_b")
	_host.set_rating("ladder_a", 1200)
	_host.set_rating("ladder_b", 1400)
	var strong := await _rate({"ladder_a": 0, "ladder_b": 1}, 0)
	var gain_strong: int = int(strong.get("deltas", {}).get("ladder_a", 0))
	_check("beating a stronger opponent pays MORE than an even win",
		bool(strong.get("rated", false)) and gain_strong > int(_record.even_gain),
		"a 1200 beat b 1400 for %+d (even is %+d)" % [gain_strong, int(_record.even_gain)])
	_check("the stronger opponent LOSES more than an even loss",
		int(strong.get("deltas", {}).get("ladder_b", 0)) < -int(_record.even_gain),
		"b 1400 lost %+d" % int(strong.get("deltas", {}).get("ladder_b", 0)))

	# --- B2. beating a WEAKER opponent pays less (but still pays) ----------
	_host.reset_rating("ladder_a")
	_host.reset_rating("ladder_b")
	_host.set_rating("ladder_a", 1200)
	_host.set_rating("ladder_b", 1000)
	var weak := await _rate({"ladder_a": 0, "ladder_b": 1}, 0)
	var gain_weak: int = int(weak.get("deltas", {}).get("ladder_a", 0))
	_check("beating a weaker opponent pays LESS than an even win, and still pays",
		bool(weak.get("rated", false)) and gain_weak < int(_record.even_gain)
			and gain_weak >= int(_record.min_gain),
		"a 1200 beat b 1000 for %+d (min_gain %d)" % [gain_weak, int(_record.min_gain)])

	# --- B3. a LOSS to a weaker opponent costs more ------------------------
	_host.reset_rating("ladder_a")
	_host.reset_rating("ladder_b")
	_host.set_rating("ladder_a", 1200)
	_host.set_rating("ladder_b", 1000)
	var upset := await _rate({"ladder_a": 0, "ladder_b": 1}, 1)
	_check("a LOSS to a weaker opponent costs MORE than an even loss",
		bool(upset.get("rated", false))
			and int(upset.get("deltas", {}).get("ladder_a", 0)) < -int(_record.even_gain),
		"a 1200 lost to b 1000 for %+d" % int(upset.get("deltas", {}).get("ladder_a", 0)))

	# --- C. the draw moves neither ----------------------------------------
	_host.reset_rating("ladder_a")
	_host.reset_rating("ladder_b")
	_host.set_rating("ladder_a", 1300)
	_host.set_rating("ladder_b", 1250)
	var draw := await _rate({"ladder_a": 0, "ladder_b": 1}, -1)
	var draw_line: String = str(draw.get("lines", {}).get("ladder_a", ""))
	_check("a DRAW is recorded and moves NEITHER rating",
		bool(draw.get("rated", false))
			and int(draw.get("deltas", {}).get("ladder_a", -1)) == 0
			and int(draw.get("deltas", {}).get("ladder_b", -1)) == 0
			and int(draw.get("ratings", {}).get("ladder_a", 0)) == 1300
			and int(draw.get("ratings", {}).get("ladder_b", 0)) == 1250,
		"a %d b %d line='%s'" % [
			int(draw.get("ratings", {}).get("ladder_a", 0)),
			int(draw.get("ratings", {}).get("ladder_b", 0)), draw_line])
	_check("the draw's line says that no rating moved",
		draw_line.to_lower().contains("no rating moves"), "line='%s'" % draw_line)

	# --- D. the refusals ---------------------------------------------------
	_host.reset_rating("ladder_a")
	host.set_rating("ladder_a", 1200)
	var aborted := await _rate({"ladder_a": 0, "ladder_b": 1}, 0, false, false)
	_check("a bout that never STARTED rates nobody, and names it",
		not bool(aborted.get("rated", true))
			and str(aborted.get("reason", "")).contains("never started")
			and _host.rating_for("ladder_a") == 1200,
		"reason='%s' rating=%d" % [str(aborted.get("reason", "")), _host.rating_for("ladder_a")])
	_host.reset_rating("ladder_a")
	_host.set_rating("ladder_a", 1200)
	var trial := await _rate({"ladder_a": 0, "ladder_b": 1}, 0, true, true)
	_check("a TRIAL bout rates nobody, and names it",
		not bool(trial.get("rated", true))
			and str(trial.get("reason", "")).contains("trial")
			and _host.rating_for("ladder_a") == 1200,
		"reason='%s' rating=%d" % [str(trial.get("reason", "")), _host.rating_for("ladder_a")])
	_host.reset_rating("ladder_a")
	_host.set_rating("ladder_a", 1200)
	var solo := await _rate({"ladder_a": 0}, 0)
	_check("a one-fighter room rates nobody, and names it",
		not bool(solo.get("rated", true))
			and str(solo.get("reason", "")).contains("one fighter")
			and _host.rating_for("ladder_a") == 1200,
		"reason='%s' rating=%d" % [str(solo.get("reason", "")), _host.rating_for("ladder_a")])

	# --- E. the result line names BOTH new ratings -------------------------
	_host.reset_rating("ladder_a")
	_host.reset_rating("ladder_b")
	_host.set_rating("ladder_a", 1200)
	_host.set_rating("ladder_b", 1350)
	var duel := await _rate({"ladder_a": 0, "ladder_b": 1}, 0)
	var line: String = str(duel.get("lines", {}).get("ladder_a", ""))
	var new_a: int = int(duel.get("ratings", {}).get("ladder_a", 0))
	var new_b: int = int(duel.get("ratings", {}).get("ladder_b", 0))
	_check("the result line names BOTH fighters' new ratings",
		line.contains("ladder_a") and line.contains("ladder_b")
			and line.contains(str(new_a)) and line.contains(str(new_b)),
		"line='%s' (a %d, b %d)" % [line, new_a, new_b])
	_check("the same line reaches both fighters (one sentence, no per-side copy)",
		str(duel.get("lines", {}).get("ladder_b", "")) == line,
		"b's line equals a's: %s" % str(str(duel.get("lines", {}).get("ladder_b", "")) == line))

	# --- F. the ladder survives the memory copy ----------------------------
	_host._ratings.erase("ladder_a")
	var reread: int = _host.rating_for("ladder_a")
	_check("a rating is read back through the store after the memory copy is dropped",
		reread == new_a, "stored %d, re-read %d" % [new_a, reread])
	var stands: Array = _host.standings(5)
	var top_pid: String = str(stands[0].get("player_id", "")) if not stands.is_empty() else ""
	var ordered := true
	for i in range(1, stands.size()):
		if int(stands[i].get("rating", 0)) > int(stands[i - 1].get("rating", 0)):
			ordered = false
	_check("the stands are ordered high to low and hold the rated fighters",
		not stands.is_empty() and ordered
			and _has_pid(stands, "ladder_a") and _has_pid(stands, "ladder_b"),
		"top=%s rows=%d" % [top_pid, stands.size()])

	# The room board renders the service's own read (no second bookkeeping copy).
	var board = load("res://ui/components/room_board_ui.gd")
	if board == null:
		_check("the room board script loads so its standings row can be read", false)
	else:
		var panel = board.new()
		root.add_child(panel)
		await process_frame
		await process_frame
		panel.refresh()
		await process_frame
		var board_line: String = str(panel.standings_line())
		_check("the room board's bout row shows the ladder the service reports",
			board_line.contains("ladder_a") or board_line.contains("ladder_b"),
			"board='%s'" % board_line)
		panel.queue_free()
		await process_frame

	for pid in ["ladder_a", "ladder_b", "ladder_far"]:
		_host.reset_rating(pid)
	_finish()


## Stage one hosted bout and end it. The room is real, the book is the host's
## own shape, and every rating is set by the test before the blow.
func _rate(teams: Dictionary, winner_team: int, started: bool = true,
		trial: bool = false) -> Dictionary:
	_seq += 1
	var iid: String = "ladder_%d" % _seq
	var room = _arena_scene.new()
	room.zone_data = _zone
	room.instance_id = iid
	root.add_child(room)
	var pids: Array = []
	for pid in teams.keys():
		room.spawn_fighter(str(pid), int(teams[pid]))
		pids.append(str(pid))
	var book: Dictionary = {
		"zone_id": str(_zone.id),
		"room": room,
		"participants": pids,
		"started": started,
	}
	if trial:
		book["trial"] = true
	_host._hosted[iid] = book
	_host._on_bout_ended(winner_team, {}, iid)
	await process_frame
	await process_frame
	return _host.last_rating_result()


func _has_pid(rows: Array, pid: String) -> bool:
	for row in rows:
		if str(row.get("player_id", "")) == pid:
			return true
	return false


func _finish() -> void:
	# A script that aborts still exits 0, so a short run is a FAIL, not a pass.
	var total: int = _pass + _fail
	if total < MIN_CHECKS:
		_fail += 1
		print("  FAIL the gate ran only %d legs (minimum %d)" % [total, MIN_CHECKS])
	print("")
	if _fail == 0:
		print("RankedLadder: %d passed, 0 failed" % _pass)
		quit(0)
	else:
		print("RankedLadder: %d passed, %d failed" % [_pass, _fail])
		quit(1)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label + ("" if detail == "" else "  (" + detail + ")"))
