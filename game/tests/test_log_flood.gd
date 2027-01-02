## test_log_flood - the bounded log sink: flood, race and pruning under budget.
##
## A busy server must not crash on its own logging. These legs pin the four laws
## (rate, memory, disk, race) and, just as importantly, the ACCOUNTING: after a
## flood every line the sink was given is either written, waiting, or counted as
## dropped for a named reason, and `stats()["balanced"]` says so. The rate law
## runs on an injected clock, so no leg sleeps on a wall.
extends SceneTree

const ROOT := "user://logs_test"
const BUDGET_BYTES_PER_FILE := 2097152

var _passes: int = 0
var _failures: int = 0
var _notes: int = 0

func _init() -> void:
	_rm_rf(ROOT)
	_leg_budget_validation()
	_leg_malformed_record_keeps_the_bound()
	_leg_flood_is_rate_limited()
	_leg_bucket_refills_and_caps()
	_leg_queue_is_bounded()
	_leg_long_line_is_cut()
	_leg_rotation_and_total_budget()
	_leg_prune_by_age()
	_leg_prune_by_budget()
	_leg_race_cannot_interleave_or_lose()
	_leg_unwritable_dir_is_counted()

## Autoloads exist only once the main loop starts, so the leg that asks
## DataService for the authored record runs on the first frame.
func _process(_delta: float) -> bool:
	_leg_record_is_the_source()
	_rm_rf(ROOT)
	print("--- RESULT: %d passed, %d failed, %d skipped ---" % [_passes, _failures, _notes])
	quit(0 if _failures == 0 else 1)
	return true

# --- legs ---------------------------------------------------------------

## Every limit is data, so an impossible record must be refused, not obeyed.
func _leg_budget_validation() -> void:
	var problems := LogBudgetData.new().validate()
	_ok("the shipped defaults validate", problems.is_empty(), ", ".join(problems))
	var impossible := {
		"max_line_bytes": 64,
		"max_bytes_per_file": 100,
		"max_files": 0,
		"max_total_bytes": 1024,
		"max_age_sec": 5,
		"lines_per_sec": 0,
		"burst_lines": 0,
		"max_pending": 0,
		"flush_lines": 99999,
		"drop_summary_every": 0,
	}
	for key in impossible:
		var b := LogBudgetData.new()
		b.set(key, impossible[key])
		var why := b.validate()
		_ok("refused: %s=%s" % [key, impossible[key]], not why.is_empty(), "record was accepted")

## The shipped .tres must be the source of the numbers, not the schema default.
func _leg_record_is_the_source() -> void:
	var ds := root.get_node_or_null("DataService")
	if ds == null or not ds.has_method("get_log_budget"):
		_note("record: DataService absent in this run mode")
		return
	ds.load_all_data()
	var rec = ds.get_log_budget()
	if rec == null:
		_ok("record: DataService answers a budget", false, "null")
		return
	_ok("record: the authored file is the source", rec.max_bytes_per_file == BUDGET_BYTES_PER_FILE,
		"got %d (the schema default is %d)" % [rec.max_bytes_per_file, LogBudgetData.new().max_bytes_per_file])
	_ok("record: the authored record validates", rec.validate().is_empty(), ", ".join(rec.validate()))

## A bad record costs the law its tuning, never its bound: the sink keeps the
## defaults and still refuses the flood.
func _leg_malformed_record_keeps_the_bound() -> void:
	var bad := LogBudgetData.new()
	bad.lines_per_sec = 0
	bad.max_pending = 0
	var sink := _sink("malformed", {}, bad)
	_ok("malformed record is reported", not sink.budget_problems().is_empty(), "no problems reported")
	_ok("malformed record falls back to the defaults", sink.budget.lines_per_sec == 200,
		"rate %d" % sink.budget.lines_per_sec)
	for i in range(300):
		sink.offer("game", "line %d" % i)
	sink.flush()
	var s := sink.stats()
	_ok("300 lines under a 400 burst are written", int(s["written"]) == 300, str(s["written"]))
	sink.close()

## The flood: 10,000 lines at one instant is 400 through the bucket and 9,600
## refused BY NAME, and the books still balance.
func _leg_flood_is_rate_limited() -> void:
	var sink := _sink("flood", {"max_pending": 8192, "flush_lines": 1024})
	for i in range(10000):
		sink.offer("game", "line %d" % i)
	var before := sink.stats()
	_ok("rate: 9,600 of 10,000 refused", int(before["rate_dropped"]) == 9600, str(before["rate_dropped"]))
	_ok("rate: the burst is the only allowance", int(before["pending_caller"]) == 400, str(before["pending_caller"]))
	_ok("rate: the notices ride beside it, counted apart",
		int(before["pending"]) == 400 + int(before["notices_made"]),
		"pending %d vs 400 + %d notices" % [int(before["pending"]), int(before["notices_made"])])
	_ok("rate: the books balance before the flush", bool(before["balanced"]), str(before))
	sink.flush()
	var after := sink.stats()
	_ok("rate: the burst reached the disk", int(after["written_caller"]) == 400, str(after["written_caller"]))
	_ok("rate: the books balance after the flush", bool(after["balanced"]), str(after))
	_ok("rate: a drop notice explains the hole", int(after["notices_written"]) >= 1,
		str(after["notices_written"]))
	var lines := _read(sink.path_of())
	var notices := 0
	for line in lines:
		if line.begins_with(LogSink.DROP_TAG):
			notices += 1
	_ok("rate: the notice is IN the file, not just a counter", notices == int(after["notices_written"]),
		"%d in file vs %d counted" % [notices, int(after["notices_written"])])
	var claimed := _notice_deltas(lines)
	_ok("rate: the notices name what they lost, and the claims add up",
		int(claimed["lines"]) == 9600 - (9600 % 256), "%d claimed of 9600 dropped" % int(claimed["lines"]))
	_ok("rate: the last notice states the running total", int(claimed["rate"]) >= 9000, str(claimed["rate"]))
	sink.close()

## A quiet hour buys one burst, not an hour's worth: the bucket caps at
## `burst_lines`.
func _leg_bucket_refills_and_caps() -> void:
	var sink := _sink("refill", {"max_pending": 8192})
	var clock := _clock(sink)
	_ok("refill: the burst is spent", _offer_count(sink, 500) == 400, "burst")
	clock["us"] = int(clock["us"]) + 10000000
	var queued := _offer_count(sink, 10000)
	_ok("refill: 10 idle seconds still buy only the burst", queued == 400, "queued %d" % queued)
	sink.close()

## The queue ceiling is the memory bound: pending can never pass it, and what
## was refused is counted as QUEUE drops (distinct from RATE drops).
func _leg_queue_is_bounded() -> void:
	var sink := _sink("queue", {"lines_per_sec": 1000000, "burst_lines": 1000000,
		"max_pending": 16, "flush_lines": 16, "drop_summary_every": 8})
	for i in range(100):
		sink.offer("game", "line %d" % i)
	var s := sink.stats()
	_ok("queue: pending is capped", int(s["pending"]) <= 16, str(s["pending"]))
	_ok("queue: the peak never passed the cap", int(s["pending_max"]) <= 16, str(s["pending_max"]))
	_ok("queue: 84 of 100 refused", int(s["queue_dropped"]) == 84, str(s["queue_dropped"]))
	_ok("queue: the books balance with a full queue", bool(s["balanced"]), str(s))
	_ok("queue: a notice was attempted", int(s["notices_made"]) >= 1, str(s["notices_made"]))
	_ok("queue: a lost notice is counted as a notice drop, not a caller drop",
		int(s["notices_dropped"]) >= 1 and int(s["queue_dropped"]) == 84,
		"%d notices dropped" % int(s["notices_dropped"]))
	sink.flush()
	var after := sink.stats()
	_ok("queue: the surviving 16 reached the disk", int(after["written"]) == 16, str(after["written"]))
	_ok("queue: the books still balance", bool(after["balanced"]), str(after))
	sink.close()

## A single enormous line is cut at the byte cap and counted, so one caller
## cannot spend the file's budget in one call.
func _leg_long_line_is_cut() -> void:
	var sink := _sink("cut", {"max_line_bytes": 512})
	var huge := "x".repeat(10000)
	_ok("cut: the line is accepted", sink.offer("game", huge) == LogSink.Verdict.QUEUED, "verdict")
	sink.flush()
	var s := sink.stats()
	_ok("cut: the cut is counted", int(s["truncated"]) == 1, str(s["truncated"]))
	var lines := _read(sink.path_of())
	var longest := 0
	for line in lines:
		longest = maxi(longest, line.to_utf8_buffer().size())
	_ok("cut: nothing longer than the cap reaches the disk", longest <= 512, "longest %d" % longest)
	sink.close()

## Rotation and the directory budget: many lines, one file at a time, and the
## whole directory never passes `max_total_bytes`.
func _leg_rotation_and_total_budget() -> void:
	var sink := _sink("rotate", {"max_bytes_per_file": 2048, "max_files": 3,
		"max_total_bytes": 8192, "max_line_bytes": 256, "max_pending": 4096,
		"lines_per_sec": 1000000, "burst_lines": 1000000, "flush_lines": 512})
	var last := ""
	for i in range(400):
		last = "rotate line %03d %s" % [i, "y".repeat(40)]
		sink.offer("game", last)
		if sink.pending_count() >= 64:
			sink.flush()
	sink.flush()
	var s := sink.stats()
	_ok("rotate: files rotated", int(s["rotations"]) >= 1, str(s["rotations"]))
	_ok("rotate: the kept files stay inside max_files + the open one", int(s["files"]) <= 4, str(s["files"]))
	_ok("rotate: the directory stays inside max_total_bytes", int(s["dir_bytes"]) <= 8192,
		"%d bytes on disk" % int(s["dir_bytes"]))
	var open_lines := _read(sink.path_of())
	_ok("rotate: the newest line is in the open file", open_lines.size() > 0 and open_lines[open_lines.size() - 1] == last,
		"last line of the open file: %s" % (open_lines[open_lines.size() - 1] if open_lines.size() > 0 else "<none>"))
	_ok("rotate: the books balance across rotations", bool(s["balanced"]), str(s))
	sink.close()

## The total-byte rule is the one rotation cannot satisfy: files already on disk
## (a budget that shrank, a crash before a rotate) are pruned oldest-first until
## the directory fits, and the newest files are the ones that survive.
func _leg_prune_by_budget() -> void:
	var sink := _sink("budget_prune", {"max_bytes_per_file": 1024, "max_line_bytes": 256,
		"max_files": 10, "max_total_bytes": 2048})
	for i in range(1, 6):
		_write(sink.path_of(".%d" % i), "z".repeat(1000) + "\n")
	var removed := sink.prune()
	var s := sink.stats()
	_ok("budget: the directory is pruned to max_total_bytes", int(s["dir_bytes"]) <= 2048,
		"%d bytes on disk" % int(s["dir_bytes"]))
	_ok("budget: the prunes are counted", removed >= 3 and int(s["pruned_files"]) >= 3,
		"%d removed" % removed)
	_ok("budget: the NEWEST files survive", FileAccess.file_exists(sink.path_of(".1"))
		and not FileAccess.file_exists(sink.path_of(".5")), "pruned from the wrong end")
	sink.close()

## Age pruning deletes a stale file and keeps a fresh one, whatever the counts.
func _leg_prune_by_age() -> void:
	var sink := _sink("age", {"max_files": 10, "max_total_bytes": 1048576, "max_age_sec": 604800})
	var stale := sink.path_of(".7")
	var fresh := sink.path_of(".8")
	_write(stale, "old\n")
	_write(fresh, "new\n")
	var touch := OS.execute("touch", ["-d", "30 days ago", ProjectSettings.globalize_path(stale)], [], true)
	if touch != 0:
		_note("age: `touch` unavailable, stale mtime not set")
		sink.close()
		return
	var removed := sink.prune()
	var s := sink.stats()
	_ok("age: the stale file went", not FileAccess.file_exists(stale), "still on disk")
	_ok("age: the fresh file stayed", FileAccess.file_exists(fresh), "pruned a live file")
	_ok("age: the prune is counted", removed >= 1 and int(s["pruned_files"]) >= 1, str(removed))
	sink.close()

## Four threads, 2,000 lines each: no torn line, no lost counter. The second
## pass runs with a tiny queue so the drop paths are exercised under contention.
func _leg_race_cannot_interleave_or_lose() -> void:
	for pass_index in range(2):
		var tight := pass_index == 1
		var sink := _sink("race_%d" % pass_index, {
			"lines_per_sec": 1000000, "burst_lines": 1000000,
			"max_pending": 8 if tight else 8192, "flush_lines": 8 if tight else 4096,
			"drop_summary_every": 1024})
		var writers: Array[Thread] = []
		for t in range(4):
			var thread := Thread.new()
			writers.append(thread)
			thread.start(func() -> void:
				for i in range(2000):
					sink.offer("game", "client=%d seq=%d payload" % [t, i]))
		for thread in writers:
			thread.wait_to_finish()
		sink.flush()
		var s := sink.stats()
		var label := "race%s" % (" (tight queue)" if tight else "")
		_ok("%s: the books balance" % label, bool(s["balanced"]), str(s))
		_ok("%s: all 8,000 offers are accounted for" % label, int(s["offered"]) == 8000, str(s["offered"]))
		var torn := 0
		var written := 0
		for line in _read_all(sink):
			if line.begins_with(LogSink.DROP_TAG):
				continue
			written += 1
			if not line.begins_with("client=") or line.count(" ") != 2:
				torn += 1
		_ok("%s: no torn line" % label, torn == 0, "%d torn" % torn)
		_ok("%s: the file holds exactly the caller lines counted" % label, written == int(s["written_caller"]),
			"%d in file vs %d counted" % [written, int(s["written_caller"])])
		if tight:
			_ok("%s: contention still drops by the two named reasons" % label,
				int(s["queue_dropped"]) > 0 and int(s["rate_dropped"]) == 0,
				"queue=%d rate=%d" % [int(s["queue_dropped"]), int(s["rate_dropped"])])
		sink.close()

## A directory that cannot hold a file must cost counted lines, not a crash.
func _leg_unwritable_dir_is_counted() -> void:
	_rm_rf(ROOT)
	DirAccess.make_dir_recursive_absolute(ROOT)
	var blocked := "%s/not_a_dir" % ROOT
	_write(blocked, "i am a file\n")
	var sink := LogSink.new(blocked, "game.log", LogBudgetData.new())
	for i in range(50):
		sink.offer("game", "line %d" % i)
	sink.flush()
	var s := sink.stats()
	_ok("blocked: the open is counted", int(s["open_failures"]) >= 1, str(s["open_failures"]))
	_ok("blocked: every line is counted as a write drop", int(s["write_dropped"]) == 50, str(s["write_dropped"]))
	_ok("blocked: the books still balance", bool(s["balanced"]), str(s))
	sink.close()

# --- helpers ------------------------------------------------------------

func _ok(name: String, cond: bool, detail: String = "") -> void:
	if cond:
		_passes += 1
		print("PASS: ", name)
	else:
		_failures += 1
		print("FAIL: ", name, " -- ", detail)

func _note(text: String) -> void:
	_notes += 1
	print("SKIP: ", text)

## A sink in its own directory with a fake clock the leg can move.
func _sink(name: String, overrides: Dictionary = {}, record: LogBudgetData = null) -> LogSink:
	var dir := "%s/%s" % [ROOT, name]
	_rm_rf(dir)
	var b := record
	if b == null:
		b = LogBudgetData.new()
		for key in overrides:
			b.set(key, overrides[key])
	var sink := LogSink.new(dir, "game.log", b)
	sink.set_clock(func() -> int: return 0)
	return sink

## The fake clock hands its mutable dictionary back so a leg can advance time
## without sleeping.
func _clock(sink: LogSink) -> Dictionary:
	var clock := {"us": 0}
	sink.set_clock(func() -> int: return int(clock["us"]))
	return clock

func _offer_count(sink: LogSink, n: int) -> int:
	var queued := 0
	for i in range(n):
		if sink.offer("game", "line %d" % i) == LogSink.Verdict.QUEUED:
			queued += 1
	return queued

func _notice_deltas(lines: Array) -> Dictionary:
	var out := {"lines": 0, "rate": 0}
	var re := RegEx.new()
	re.compile("(\\d+) line\\(s\\) dropped \\(rate=(\\d+)")
	for line in lines:
		if not line.begins_with(LogSink.DROP_TAG):
			continue
		var m := re.search(line)
		if m == null:
			continue
		out["lines"] = int(out["lines"]) + int(m.get_string(1))
		out["rate"] = int(m.get_string(2))
	return out

func _read(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var line := f.get_line()
		if not line.is_empty():
			out.append(line)
	f.close()
	return out

## Every file the sink owns, newest first, so a leg can count what the rotation
## actually left behind.
func _read_all(sink: LogSink) -> Array:
	var out: Array = []
	var dir := DirAccess.open(sink.path_of().get_base_dir())
	if dir == null:
		return out
	for name in dir.get_files():
		if name == "game.log" or name.begins_with("game.log."):
			out.append_array(_read("%s/%s" % [sink.path_of().get_base_dir(), name]))
	return out

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()

func _rm_rf(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for name in dir.get_files():
		DirAccess.remove_absolute("%s/%s" % [path, name])
	for name in dir.get_directories():
		_rm_rf("%s/%s" % [path, name])
	DirAccess.remove_absolute(path)
