## probe_log_flood_receipt - the measured receipt for the bounded log sink.
##
## Not a pass/fail gate (that is `test_log_flood`); this probe REPORTS what a
## flood actually costs, so the report carries numbers instead of adjectives.
##
## Stage A runs the SHIPPED budget (200 lines/s, burst 400, 2 MiB per file, 4
## files, 10 MiB total) against 100,000 lines from four threads: every line is
## either written, waiting, or counted as dropped for a named reason, and the
## identity `offered == written + pending + rate + queue + write_dropped` is
## printed with the numbers that prove it.
##
## Stage B runs the same flood under an ingest sized for a busy server
## (200,000 lines/s) so the DISK laws are the ones that answer, and prints the
## directory it leaves behind against the budget that was authored for it.
##
## One line per stage, never per log line.
extends SceneTree

const ROOT := "user://logs_receipt"
const THREADS := 4
const PER_THREAD := 25000

var _fails: int = 0

func _init() -> void:
	_rm_rf(ROOT)
	_stage("shipped", {}, 4096)
	_stage("busy", {"lines_per_sec": 200000, "burst_lines": 200000}, 4096)
	_rm_rf(ROOT)
	quit(0 if _fails == 0 else 1)

func _stage(name: String, overrides: Dictionary, flush_at: int) -> void:
	var budget := LogBudgetData.new()
	for key in overrides:
		budget.set(key, overrides[key])
	var dir := "%s/%s" % [ROOT, name]
	_rm_rf(dir)
	var sink := LogSink.new(dir, "game.log", budget)
	var started := Time.get_ticks_usec()
	var threads: Array[Thread] = []
	for t in range(THREADS):
		var thread := Thread.new()
		threads.append(thread)
		thread.start(func() -> void:
			for i in range(PER_THREAD):
				sink.offer("game", "thread=%d line=%d a plain server log line" % [t, i])
				if sink.pending_count() >= flush_at:
					sink.flush())
	for thread in threads:
		thread.wait_to_finish()
	sink.flush()
	var elapsed_ms := float(Time.get_ticks_usec() - started) / 1000.0
	var s := sink.stats()
	print("RECEIPT %s offered=%d written=%d (caller=%d notices=%d) pending_max=%d rate_dropped=%d queue_dropped=%d write_dropped=%d truncated=%d balanced=%s rotations=%d pruned_files=%d dir_bytes=%d files=%d cap_file=%d cap_files=%d cap_total=%d ms=%.0f lines_per_sec_authored=%d" % [
		name, int(s["offered"]), int(s["written"]), int(s["written_caller"]), int(s["notices_written"]),
		int(s["pending_max"]), int(s["rate_dropped"]), int(s["queue_dropped"]), int(s["write_dropped"]),
		int(s["truncated"]), str(s["balanced"]), int(s["rotations"]), int(s["pruned_files"]),
		int(s["dir_bytes"]), int(s["files"]), int(s["max_bytes_per_file"]), int(s["max_files"]),
		int(s["max_total_bytes"]), elapsed_ms, int(s["lines_per_sec"])])
	print("RECEIPT %s identity %d == %d + %d + %d + %d + %d -> %s" % [
		name, int(s["offered"]), int(s["written_caller"]), int(s["pending_caller"]), int(s["rate_dropped"]),
		int(s["queue_dropped"]), int(s["write_dropped"]), "BALANCED" if bool(s["balanced"]) else "BROKEN"])
	# A receipt is worth printing only if the numbers hold: the books balance,
	# the directory stayed inside its budget, and the stage really exercised the
	# law it names.
	var inside := int(s["dir_bytes"]) <= int(s["max_total_bytes"]) \
		and int(s["files"]) <= int(s["max_files"]) + 1
	var exercised := int(s["rate_dropped"]) > 0 if name == "shipped" else int(s["written"]) > 0
	var verdict: bool = bool(s["balanced"]) and inside and exercised
	if not verdict:
		_fails += 1
	print("RECEIPT %s verdict=%s balanced=%s inside_budget=%s exercised=%s" % [
		name, "PASS" if verdict else "FAIL", str(s["balanced"]), str(inside), str(exercised)])
	sink.close()

func _rm_rf(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		DirAccess.remove_absolute("%s/%s" % [path, file_name])
	for child in dir.get_directories():
		_rm_rf("%s/%s" % [path, child])
	DirAccess.remove_absolute(path)
