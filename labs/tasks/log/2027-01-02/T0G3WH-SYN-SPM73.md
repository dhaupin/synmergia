# T0G3WH-SYN-SPM73 -- the log sink: flood, race and pruning, with limits it cannot argue with

Branch `srv/log-flood-limit` off `cairn` at `58414dfe`. Scale row: a busy
server must not crash on its own logging. Report:
[reports/T0G3WH-SYN-SPM73_LOG_FLOOD.md](../../reports/T0G3WH-SYN-SPM73_LOG_FLOOD.md).

## Why

`GameLog` had no bound at all: `_write_to_file` opened the file per line (with
the cursor at 0, so it overwrote its own head), and there was no rate, no queue,
no rotation, no prune, no counter and no lock. A service in a hot loop could
fill a disk it never rotated, and two writers could tear a line.

## What

* `core/schemas/log_budget_data.gd` + `data/balance/log_budget.tres` (**new**):
  the limits as data -- 4 KiB lines, 2 MiB per file, 4 files, 10 MiB total,
  7 days, 200 lines/s, 400 burst, 4096 queued, 64-line batches, a notice every
  256 drops -- and `validate()` refuses numbers that cannot hold together (a
  total smaller than one file, a zero rate, a burst of none).
* `core/services/log_sink.gd` (**new**): the law. A per-channel token bucket
  (`lines_per_sec`, capped at `burst_lines`) refuses the flood; `max_pending`
  bounds the memory; rotation plus prune-by-age/count/bytes bounds the disk;
  one `Mutex` bounds the race. Every refusal is counted, and the identity
  `offered == written + pending + rate + queue + write_dropped` is what
  `stats()["balanced"]` asserts.
* `core/autoload/logger.gd`: `_ensure_sink()` loads the sink **lazily** so the
  boot never pays for it; file logging rides `offer`/`flush`; `flush_logs`,
  `prune_logs`, `get_sink_stats` are the doors.
* `core/services/data_service.gd`: `get_log_budget()` (validated, defaults on a
  bad record) and one install line so a boot log says which budget is running.

## The accounting is the point

Under the shipped budget, 100,000 lines from four threads gave 501 written,
99,499 refused by name, 388 notices IN the file saying what was dropped, and
`100000 == 501 + 0 + 99499 + 0 + 0`. Under a busy ingest the same 100,000 gave
99,988 written, 12 refused by the queue ceiling, one rotation, 4.36 MiB on disk
inside a 16 MiB budget -- and the same identity. A log that drops lines now says
so, in the log, with the number.

## Proof

* `test_log_flood` (filed `[net]`): **62 legs, 0 failed** -- schema refusal,
  the bucket on an injected clock, the queue ceiling, the byte cut, rotation
  inside the budget, count/bytes prune with the newest files surviving, age
  prune both ways, four writer threads (no torn line, no lost counter, twice),
  and a directory that cannot hold a file costing counted lines instead of a
  crash.
* Fails-first, three controls restored after: rate disabled -> 6 legs red;
  prune disabled -> 2 red; queue ceiling disabled -> 6 red.
* The gate caught the round's own bug: the count/bytes prune sorted candidates
  NEWEST-first and deleted `game.log.1` before `game.log.5`. Fixed, and the leg
  that found it stays.
* `[net]` **60 passed, 0 failed**; smoke **29 passed, 0 failed** on the rebased
  head. Two reds caught and FIXED (never re-run):
  `test_autoload_audit`'s boot budget re-cut 131,846 -> 131,995 (unchanged by
  the rebase: 315 files, 131,995 lines), and `test_vacuous_guard` -- which the
  DISPATCHED CI run found first -- because the receipt probe printed numbers
  with no verdict; it now prints `verdict=PASS/FAIL` per stage and exits
  non-zero when the books or the budget do not hold.
* `--lint-sets` OK, 950 runnable tests (the receipt probe is pinned
  `[untriaged]` with its reason).
* Receipt: `probe_log_flood_receipt` (one line per stage, never per line).
* Rebased onto `31f87668` (cairn moved while this branch was in review). The
  only conflicts were generated board files (`SYN.md`, `README.md`, the day
  index), resolved by taking cairn's copy and REGENERATING
  (`creadev-tasks fmt` + `index`), never by hand-merging;
  `scripts/tasks_gate.sh` passes on the result.
