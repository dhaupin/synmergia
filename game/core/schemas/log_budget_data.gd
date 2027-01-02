## LogBudgetData - the authored resource budget of the game's log sink.
##
## A busy server writes log lines faster than a disk drains them, so the limits
## that keep a flood from becoming an outage are DATA: line size, file size,
## file count, total bytes, age, an ingest rate (token bucket) and a ceiling on
## lines waiting to be written. `LogSink` consumes the record; nothing in the
## sink hardcodes one.
##
## `validate()` refuses a record whose numbers cannot hold together -- a total
## smaller than one file, a burst of zero, a pending queue smaller than a batch
## -- and the sink then keeps the schema defaults. A bad record costs the law
## its TUNING, never its BOUND.
extends Resource
class_name LogBudgetData

const DATA_ID := "log_budget"
## A truncated line must still carry a timestamp, a level and some words.
const MIN_LINE_BYTES := 128

@export var id: String = DATA_ID
## Hard cap on one line. A longer line is cut, counted, and the cut is visible.
@export var max_line_bytes: int = 4096
## Rotate when the open file would pass this.
@export var max_bytes_per_file: int = 4194304
## Files kept beside the open one (game.log.N). The oldest is pruned.
@export var max_files: int = 4
## Budget for the whole directory. Pruning starts when it is passed.
@export var max_total_bytes: int = 16777216
## A file older than this is pruned whatever the counts say.
@export var max_age_sec: int = 604800
## Sustained ingest, per channel, in lines per second.
@export var lines_per_sec: int = 200
## The bucket: how many lines may arrive back-to-back before the rate bites.
@export var burst_lines: int = 400
## Lines waiting to be written. The ceiling is the memory bound of the sink.
@export var max_pending: int = 4096
## Write a batch when this many lines are waiting.
@export var flush_lines: int = 64
## After this many dropped lines the sink writes ONE line saying how many.
@export var drop_summary_every: int = 256

## Every reason a record is refused, in one list so a designer reads the whole
## answer instead of the first problem.
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if max_line_bytes < MIN_LINE_BYTES:
		problems.append("max_line_bytes < %d (a cut line cannot keep its header)" % MIN_LINE_BYTES)
	if max_bytes_per_file < max_line_bytes:
		problems.append("max_bytes_per_file < max_line_bytes (a file must hold one line)")
	if max_files < 1:
		problems.append("max_files < 1")
	if max_total_bytes < max_bytes_per_file:
		problems.append("max_total_bytes < max_bytes_per_file (the budget cannot hold the open file)")
	if max_age_sec < 60:
		problems.append("max_age_sec < 60")
	if lines_per_sec < 1:
		problems.append("lines_per_sec < 1 (a zero rate is a mute log)")
	if burst_lines < 1:
		problems.append("burst_lines < 1")
	if max_pending < 1:
		problems.append("max_pending < 1")
	if flush_lines < 1:
		problems.append("flush_lines < 1")
	if flush_lines > max_pending:
		problems.append("flush_lines > max_pending (a batch that cannot ever fill)")
	if drop_summary_every < 1:
		problems.append("drop_summary_every < 1")
	return problems

## The directory a rotation may occupy at worst: the open file plus every kept
## file, which the prune law refuses to exceed.
func rotation_budget_bytes() -> int:
	return max_bytes_per_file * (max_files + 1)
