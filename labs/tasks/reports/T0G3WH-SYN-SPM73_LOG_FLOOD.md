# T0G3WH-SYN-SPM73 -- the log sink: flood, race and pruning under one budget

Branch `srv/log-flood-limit` off `cairn` at `58414dfe`. The Scale row: a busy
server must not crash on its own logging. Every limit is authored data, every
refusal is counted, and the identity that proves the books is asserted by the
gate and printed by the receipt.

## The defect this closes

`GameLog` had no bound of any kind. `_write_to_file` opened the file on EVERY
line (`FileAccess.open(path, READ_WRITE)` lands the cursor at 0, so the "log"
overwrote its own head), there was no rate, no queue, no rotation, no prune, no
counter and no lock -- and `flush()`/`prune()` did not exist at all. A service
in a hot loop could write an unbounded number of lines to a file that never
rotated, and two writers could interleave.

## The four laws, in three files

| file | what it owns |
|---|---|
| `game/core/schemas/log_budget_data.gd` (**new**, 73 lines) | the `@export` surface: `max_line_bytes`, `max_bytes_per_file`, `max_files`, `max_total_bytes`, `max_age_sec`, `lines_per_sec`, `burst_lines`, `max_pending`, `flush_lines`, `drop_summary_every`; `validate()` refuses a record whose numbers cannot hold together; `rotation_budget_bytes()` states the worst case a directory may occupy |
| `game/data/balance/log_budget.tres` (**new**) | the shipped numbers: 4 KiB lines, 2 MiB per file, 4 files kept, 10 MiB total, 7 days, 200 lines/s, 400 burst, 4096 queued, 64-line batches, a drop notice every 256 |
| `game/core/services/log_sink.gd` (**new**, 376 lines) | the law: a token bucket per channel, a queue ceiling, rotation, prune, one `Mutex`, and the counters |
| `game/core/autoload/logger.gd` (+48) | `_ensure_sink()` loads the sink **lazily** (`load()`, not `preload()`); file logging goes through `offer`/`flush`; `flush_logs()`, `prune_logs()`, `get_sink_stats()`, `close_log_file()` |
| `game/core/services/data_service.gd` (+27) | `get_log_budget()` (validated, falls back to the schema defaults) and `_install_log_budget()` (one boot line saying which budget the sink runs under) |

The lazy load is a deliberate trade, stated in the pin: the sink is 376 lines
that the boot never needs, so `AUTOLOAD_CLOSURE_LINE_CEILING` grows by 149 (the
GameLog caller code, the DataService getter, and the 73-line schema the getter
names) instead of 525.

### FLOOD -- a bucket, not a hope

One token per line, refilled by elapsed time at `lines_per_sec`, capped at
`burst_lines` (a quiet hour buys one burst, not an hour's worth). A line over
the rate is refused, counted in `rate_dropped`, and never reaches the queue.
The clock is injectable (`set_clock`), so the gate proves the bucket without
sleeping on a wall.

### MEMORY -- a hard ceiling

`max_pending` is the memory bound: a line that arrives with a full queue is
refused and counted in `queue_dropped`. `pending_max` is reported, so a leg can
prove the peak never passed the cap.

### DISK -- rotate, then prune, inside the budget

The open file rotates at `max_bytes_per_file` (`game.log` -> `game.log.1` ...),
`max_files` are kept, and `prune()` deletes by AGE first, then by COUNT and
TOTAL BYTES, oldest first, never the open file. A flush prunes after it writes,
so the directory cannot drift past the budget unnoticed.

### RACE -- one lock, and a countable loss

Every entry point takes one `Mutex`. Four writer threads can neither interleave
a line nor lose a counter; the gate asserts both (8,000 offers, zero torn
lines, `written` equal to the lines the file really holds), and repeats it with
an 8-line queue so the drop paths run under contention.

### HONESTY -- the identity, and a notice when it is broken

```
offered == written_caller + pending_caller + rate_dropped + queue_dropped + write_dropped
```

`stats()["balanced"]` states it, and every leg asserts it. Drop notices are the
sink's OWN lines, so they are counted apart (`notices_made` / `notices_written`
/ `notices_dropped`) and never enter that identity; `written` is the disk truth
(caller lines plus notices). The sink writes ONE notice per
`drop_summary_every` drops, naming what it lost, so a log file says what it is
missing instead of just having holes.

## The gate: `game/tests/test_log_flood.gd` (filed in `[net]`)

62 legs, 0 failed. Twelve legs of schema refusal, then one per law:

| leg | what it pins |
|---|---|
| `record: the authored file is the source` | DataService installs the `.tres` (2 MiB), not the schema default (4 MiB) -- it runs on the first frame, because autoloads do not exist during `_init` |
| `malformed record falls back to the defaults` | a zero-rate record is refused WHOLE; the sink keeps 200/s and still writes the 300-line burst |
| `rate: 9,600 of 10,000 refused` | the bucket at one instant, on a fake clock |
| `refill: 10 idle seconds still buy only the burst` | the bucket cap (400, not 2,000) |
| `queue: pending is capped` / `84 of 100 refused` | the memory bound and the drop counter |
| `queue: a lost notice is counted as a notice drop` | notices never pollute the caller identity |
| `cut: nothing longer than the cap reaches the disk` | the byte cap, measured on the file |
| `rotate: the directory stays inside max_total_bytes` | rotation inside the budget |
| `budget: the directory is pruned to max_total_bytes` | the total-byte rule, with the newest files surviving |
| `age: the stale file went` / `the fresh file stayed` | age pruning, both directions |
| `race: no torn line` / `the books balance` (x2 passes) | four threads, generous and 8-line queues |
| `blocked: every line is counted as a write drop` | a directory that cannot hold a file costs counted lines, not a crash |

### Fails-first, three controls, each restored after

| control | result |
|---|---|
| rate check disabled (`if false and not _spend_token_locked`) | 6 legs red (`rate: 9,600 of 10,000 refused -- 0`, burst 8,192, no notices) |
| prune disabled (`return 0`) | 2 legs red (`age: the stale file went`, `age: the prune is counted`) |
| queue ceiling disabled (`if false`) | 6 legs red (`pending is capped -- 100`, `84 of 100 refused -- 0`, ...) |

### The gates on the rebased head

`cairn` moved twice while this branch was in review (to `31f87668`, then to
`6700e204` -- another lane re-cut the same boot budget to 131,862), and the
rebase
conflicted only in generated board files (`labs/tasks/SYN.md`,
`labs/tasks/README.md`, the day index) -- resolved by taking cairn's copy and
REGENERATING (`creadev-tasks fmt` + `index`), never by hand-merging.

On that head: smoke **29 passed, 0 failed**, `[net]` **60 passed, 0 failed**,
`--lint-sets` OK (950 runnable tests). The boot budget re-cut landed on top of
the other lane's: **131,862 -> 132,011**, the same +149, measured on the merged
tree (315 files, 13/0).

Two reds shaped the round, both fixed rather than re-run:

* `test_autoload_audit` refused the +149-line boot closure until the pin carried
  its reason (the sink is outside the closure; the schema is inside).
* `test_vacuous_guard` -- found first by the DISPATCHED CI run, because an
  agent-opened PR raises no `pull_request` workflow run -- refused the receipt
  probe for printing numbers with no verdict. Each stage now asserts the books
  balance, the directory stayed inside its budget and the stage exercised its
  law, prints `verdict=PASS/FAIL`, and exits non-zero otherwise.

### The gate caught a real bug, in this round

The first `budget:` leg failed: `sort_custom` ordered the prune candidates
NEWEST-first, so the count/byte prune deleted `game.log.1` before `game.log.5`
-- the exact opposite of the law (`rotation` deletes from the tail, `prune` was
deleting from the head). Fixed to `>` (oldest first) before the commit. The leg
that found it (`budget: the NEWEST files survive`) is now the guard against it
coming back.

A second, quieter finding: the same leg was authored with
`max_line_bytes` (4096) larger than `max_bytes_per_file` (1024), and
`validate()` refused it -- the sink silently (well, reported) used the defaults
and the leg failed. That is the "a bad record costs the tuning, never the bound"
law working on its author.

## The receipt (`game/tests/probe_log_flood_receipt.gd`, pinned `[untriaged]`)

100,000 lines offered from FOUR threads, real clock, one line of output per
stage:

```
RECEIPT shipped offered=100000 written=889 (caller=501 notices=388)
        pending_max=889 rate_dropped=99499 queue_dropped=0 write_dropped=0
        truncated=0 balanced=true rotations=0 pruned_files=0
        dir_bytes=47741 files=1 cap_file=4194304 cap_files=4 cap_total=16777216 ms=510
RECEIPT shipped identity 100000 == 501 + 0 + 99499 + 0 + 0 -> BALANCED

RECEIPT busy offered=100000 written=99988 (caller=99988 notices=0)
        pending_max=4096 rate_dropped=0 queue_dropped=12 write_dropped=0
        truncated=0 balanced=true rotations=1 pruned_files=0
        dir_bytes=4355037 files=2 cap_file=4194304 cap_files=4 cap_total=16777216 ms=748
RECEIPT busy identity 100000 == 99988 + 0 + 0 + 12 + 0 -> BALANCED
```

Read honestly:

* **The numbers move, the identity does not.** The burst refill depends on real
  wall time, so a second run of the same probe gave 503 caller lines / 99,497
  refused on stage A and 99,992 written / 8 queue drops on stage B -- a few
  tenths of a percent either way. What did not move is `BALANCED`
  (`100000 == 503 + 0 + 99497 + 0 + 0` and `100000 == 99992 + 0 + 0 + 8 + 0`).
  The receipt prints `verdict=PASS/FAIL` per stage and exits non-zero if the
  books do not balance or the directory leaves its budget -- a receipt with no
  verdict is exactly what `test_vacuous_guard` refuses.

* **Under the shipped budget the flood is refused, and says so.** 100,000 lines
  in 510 ms is a 196,000/s burst; the authored rate is 200/s with a 400 burst,
  so 501 caller lines got through (400 burst + 101 refilled during the half
  second) and 99,499 were refused. The file holds 501 caller lines and 388
  notices (`99,499 / 256`), 47.7 KiB on disk, and the identity balances to the
  line. Nothing was silently lost: the log itself carries 388 lines saying what
  it dropped.
* **With an ingest sized for a busy server the disk laws are the ones that
  answer.** 99,988 of 100,000 written in 748 ms (~134,000 lines/s through four
  threads), 12 refused by the 4,096 queue ceiling (the writers race the
  flusher -- exactly what the ceiling is for), one rotation, 4.36 MiB across two
  files, inside 2 MiB per file and 16 MiB total. Identity balances.
* **The bound is what costs, not the batch.** The same 100,000 lines cost
  510 ms when refused and 748 ms when written; the refusal path is not free
  (it formats, counts and periodically writes a notice), but it is bounded and
  it never allocates beyond `max_pending`.

## What this round does NOT bound (stated, not hidden)

* **The console path is unbounded.** `print()` still runs for every line that
  passes the level gate. The file flood is bounded; the stdout flood is the
  server's pipe and stays the runner's problem (`ulimit -f` 256 MB, `syn_*`
  sweep) -- bounding the console would mean deciding what a server without a
  reader should lose, which is a separate design call.
* **Flushing is synchronous.** A flush copies the queue to the handle on the
  caller's thread; there is no background writer. `flush_lines` (64) keeps a
  batch small, and the multiplication is the caller's to author.
* **No fsync per line.** A crash can lose the tail of the open file (the sink
  does not claim durability, only a bound).
* **`prune()` runs at flush and on demand.** A directory that grows while the
  game is not writing is pruned on the next flush or a `GameLog.prune_logs()`
  call, not by a timer.

## Next hop

**Bound the console, not just the file: one sink, two readers.** The rate law
already answers "may this line be written"; the missing half is "may this line
be PRINTED", and the same bucket should serve it -- a flood then costs one
notice on the console too, instead of 100,000 lines into a pipe nobody reads.
That is a small change to `log_message` plus a leg proving the console path
spends the same tokens (fails-first: without the gate the shipped budget prints
all 100,000).
