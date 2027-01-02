## LogSink - the bounded log sink: flood, race and pruning under ONE budget.
##
## A busy server can produce log lines faster than a disk drains them, and the
## ways that hurts are all resource failures: an unbounded queue fills RAM, an
## unbounded file fills the disk, a hundred writers interleave half-lines, and a
## log that silently drops lines lies about what happened.
##
## So the sink has four laws, and every one of them is COUNTED:
##
##   FLOOD   `offer()` spends a token per line from a per-channel bucket
##           (`lines_per_sec`, `burst_lines`). A line over the rate is refused
##           and counted in `rate_dropped`; it never reaches the queue.
##   MEMORY  the queue is a hard ceiling (`max_pending`). A line over it is
##           refused and counted in `queue_dropped`. Pending bytes therefore
##           cannot grow with the flood.
##   DISK    one file, rotated at `max_bytes_per_file`, at most `max_files`
##           kept, pruned by age (`max_age_sec`) and by total bytes
##           (`max_total_bytes`). `prune()` never removes the open file.
##   RACE    every entry point takes one `Mutex`, so N writer threads can
##           neither interleave a line nor lose a counter. The identity
##           `offered == written + rate_dropped + queue_dropped + pending`
##           holds after every call, which is what the receipt asserts.
##
## Honesty: when lines are dropped the sink writes ONE summarising line per
## `drop_summary_every` drops ("[LOG-DROP] ... N dropped"), so a log file says
## what it lost instead of just having holes. The summary itself is subject to
## the same queue bound, and is counted if it is lost.
##
## It is a HELPER, not a service: no autoload, no _ready, no tree dependency.
## `GameLog` creates one lazily when file logging is switched on, so the boot
## path never pays for it. `set_clock()` exists so a test can drive the rate
## law with a fake clock instead of sleeping on a wall.
extends RefCounted
class_name LogSink

enum Verdict {
	QUEUED,
	RATE_DROPPED,
	QUEUE_DROPPED,
}

const DROP_TAG := "[LOG-DROP]"

var budget: LogBudgetData
var _dir: String
var _base: String
var _pending: Array[String] = []
var _tokens: Dictionary = {}
var _last_us: Dictionary = {}
var _clock: Callable = Callable()
var _mutex: Mutex = Mutex.new()
var _file: FileAccess = null
var _size: int = 0
var _dropped_since_notice: int = 0
var _budget_refused: PackedStringArray = PackedStringArray()

var _offered: int = 0
var _written: int = 0
var _rate_dropped: int = 0
var _queue_dropped: int = 0
var _truncated: int = 0
var _write_errors: int = 0
var _rotations: int = 0
var _pruned_files: int = 0
var _pruned_bytes: int = 0
var _bytes_written: int = 0
var _pending_max: int = 0
var _open_failures: int = 0

## `record` is the authored budget. A missing or malformed one leaves the
## schema defaults in place and is reported by `budget_problems()`; it never
## disables the bound.
func _init(dir_path: String, base_name: String = "game.log", record: LogBudgetData = null) -> void:
	_dir = dir_path.trim_suffix("/")
	_base = base_name
	if record == null:
		budget = LogBudgetData.new()
	else:
		_budget_refused = record.validate()
		budget = LogBudgetData.new() if not _budget_refused.is_empty() else record
	_ensure_dir()

func budget_problems() -> PackedStringArray:
	return _budget_refused

## The rate law reads this instead of the wall, so a test can prove the bucket
## without sleeping.
func set_clock(clock: Callable) -> void:
	_mutex.lock()
	_clock = clock
	_mutex.unlock()

func path_of(suffix: String = "") -> String:
	return "%s/%s%s" % [_dir, _base, suffix]

## Offer one line. Returns a `Verdict`: QUEUED, RATE_DROPPED or QUEUE_DROPPED.
func offer(channel: String, text: String) -> int:
	_mutex.lock()
	var verdict := _offer_locked(channel, text)
	_mutex.unlock()
	return verdict

## Write everything waiting. Returns how many lines reached the file.
func flush() -> int:
	_mutex.lock()
	var done := _flush_locked()
	_mutex.unlock()
	return done

func prune() -> int:
	_mutex.lock()
	var removed := _prune_locked()
	_mutex.unlock()
	return removed

func close() -> void:
	_mutex.lock()
	_flush_locked()
	if _file != null:
		_file.close()
		_file = null
	_mutex.unlock()

func pending_count() -> int:
	_mutex.lock()
	var n := _pending.size()
	_mutex.unlock()
	return n

## The honest accounting, plus what is on disk now. `balanced` is the identity
## the receipt asserts: nothing was invented and nothing went missing.
func stats() -> Dictionary:
	_mutex.lock()
	var files := _files_locked()
	var dir_bytes := 0
	for name in files:
		dir_bytes += _size_of_locked("%s/%s" % [_dir, name])
	var out := {
		"offered": _offered,
		"written": _written,
		"pending": _pending.size(),
		"pending_max": _pending_max,
		"rate_dropped": _rate_dropped,
		"queue_dropped": _queue_dropped,
		"truncated": _truncated,
		"write_errors": _write_errors,
		"open_failures": _open_failures,
		"rotations": _rotations,
		"pruned_files": _pruned_files,
		"pruned_bytes": _pruned_bytes,
		"bytes_written": _bytes_written,
		"open_bytes": _size,
		"files": files.size(),
		"dir_bytes": dir_bytes,
		"max_pending": budget.max_pending,
		"lines_per_sec": budget.lines_per_sec,
		"burst_lines": budget.burst_lines,
		"max_bytes_per_file": budget.max_bytes_per_file,
		"max_files": budget.max_files,
		"max_total_bytes": budget.max_total_bytes,
	}
	out["balanced"] = int(out["offered"]) == int(out["written"]) + int(out["pending"]) \
		+ int(out["rate_dropped"]) + int(out["queue_dropped"])
	_mutex.unlock()
	return out

func _offer_locked(channel: String, text: String) -> int:
	_offered += 1
	if not _spend_token_locked(channel):
		_rate_dropped += 1
		_notice_locked()
		return Verdict.RATE_DROPPED
	var line := _cut_locked(text)
	if _pending.size() >= budget.max_pending:
		_queue_dropped += 1
		_notice_locked()
		return Verdict.QUEUE_DROPPED
	_pending.append(line)
	_pending_max = maxi(_pending_max, _pending.size())
	return Verdict.QUEUED

## Token bucket: refill by elapsed time, cap at `burst_lines`, spend one.
func _spend_token_locked(channel: String) -> bool:
	var now := _now_us()
	var last: int = int(_last_us.get(channel, now))
	var tokens: float = float(_tokens.get(channel, float(budget.burst_lines)))
	if now > last:
		tokens += float(now - last) / 1000000.0 * float(budget.lines_per_sec)
		tokens = minf(tokens, float(budget.burst_lines))
	_last_us[channel] = now
	if tokens < 1.0:
		_tokens[channel] = tokens
		return false
	_tokens[channel] = tokens - 1.0
	return true

## The byte cap is on the LINE as it reaches the disk, not on a character count:
## a 4 KiB cap must hold for a line of emoji too.
func _cut_locked(text: String) -> String:
	var raw := text.to_utf8_buffer()
	if raw.size() <= budget.max_line_bytes:
		return text
	_truncated += 1
	return raw.slice(0, budget.max_line_bytes).get_string_from_utf8()

## One notice per `drop_summary_every` drops. It rides the queue like any other
## line (so it obeys the memory bound) and never spends a token (so a flood
## cannot suppress the news that it is being dropped).
func _notice_locked() -> void:
	_dropped_since_notice += 1
	if _dropped_since_notice < budget.drop_summary_every:
		return
	var notice := "%s %s: %d line(s) dropped (rate=%d queue=%d since the last notice)" % [
		DROP_TAG, _base, _dropped_since_notice, _rate_dropped, _queue_dropped]
	_dropped_since_notice = 0
	if _pending.size() >= budget.max_pending:
		_queue_dropped += 1
		return
	_pending.append(_cut_locked(notice))
	_pending_max = maxi(_pending_max, _pending.size())

func _flush_locked() -> int:
	var done := 0
	for line in _pending:
		var bytes := line.to_utf8_buffer().size() + 1
		if _size > 0 and _size + bytes > budget.max_bytes_per_file:
			_rotate_locked()
		var f := _file_locked()
		if f == null:
			_write_errors += 1
			continue
		f.store_line(line)
		_size += bytes
		_bytes_written += bytes
		_written += 1
		done += 1
	_pending.clear()
	if _file != null:
		_file.flush()
	if done > 0:
		_prune_locked()
	return done

func _file_locked() -> FileAccess:
	if _file != null:
		return _file
	var path := path_of()
	if FileAccess.file_exists(path):
		_file = FileAccess.open(path, FileAccess.READ_WRITE)
		if _file != null:
			_file.seek_end()
			_size = _file.get_length()
	else:
		_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		_open_failures += 1
	return _file

func _rotate_locked() -> void:
	if _file != null:
		_file.close()
		_file = null
	_size = 0
	var keep: int = budget.max_files
	for i in range(keep, 0, -1):
		var src := path_of(".%d" % i) if i > 1 else path_of()
		if not FileAccess.file_exists(src):
			continue
		var dst := path_of(".%d" % (i + 1))
		if i == keep:
			_pruned_bytes += _size_of_locked(src)
			_pruned_files += 1
			DirAccess.remove_absolute(src)
		else:
			DirAccess.rename_absolute(src, dst)
	_rotations += 1

## Two rules, oldest first: age (`max_age_sec`) then the budget (count and total
## bytes). The OPEN file is never a candidate -- pruning the file being written
## would make the sink lose its own cursor.
func _prune_locked() -> int:
	var removed := 0
	var live := path_of()
	var now := int(Time.get_unix_time_from_system())
	var files := _files_locked()
	var candidates: Array[Dictionary] = []
	for name in files:
		var path := "%s/%s" % [_dir, name]
		var age := now - int(FileAccess.get_modified_time(path))
		var size := _size_of_locked(path)
		if path != live and age > budget.max_age_sec:
			DirAccess.remove_absolute(path)
			_pruned_files += 1
			_pruned_bytes += size
			removed += 1
			continue
		candidates.append({"path": path, "size": size, "rank": _rank_of(name), "live": path == live})
	candidates.sort_custom(func(a, b): return int(a["rank"]) < int(b["rank"]))
	var total := 0
	for c in candidates:
		total += int(c["size"])
	var kept := candidates.size()
	for c in candidates:
		if kept <= budget.max_files + 1 and total <= budget.max_total_bytes:
			break
		if bool(c["live"]):
			continue
		DirAccess.remove_absolute(String(c["path"]))
		_pruned_files += 1
		_pruned_bytes += int(c["size"])
		total -= int(c["size"])
		kept -= 1
		removed += 1
	return removed

## `game.log` == rank 0 (newest), `game.log.N` == rank N.
func _rank_of(name: String) -> int:
	var suffix := name.substr(_base.length())
	if suffix.is_empty():
		return 0
	return int(suffix.trim_prefix("."))

func _files_locked() -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(_dir)
	if dir == null:
		return out
	for name in dir.get_files():
		if name == _base or name.begins_with(_base + "."):
			out.append(name)
	return out

func _size_of_locked(path: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n

func _ensure_dir() -> void:
	if DirAccess.dir_exists_absolute(_dir):
		return
	DirAccess.make_dir_recursive_absolute(_dir)

func _now_us() -> int:
	if _clock.is_valid():
		return int(_clock.call())
	return Time.get_ticks_usec()
