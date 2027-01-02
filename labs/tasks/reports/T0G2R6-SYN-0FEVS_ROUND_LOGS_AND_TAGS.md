# T0G2R6-SYN-0FEVS -- a round is a file, and a key can carry the work lane

Receipt for the two board asks approved 2027-01-01: per-round log files with a
generated day index, and lane-tagged task keys.

## 1. The log: one file per round, one generated index per day

**Measured first.** One round of rebases conflicted four times, and every
conflict was one of three files:

```
CONFLICT (content): labs/tasks/log/2027-01-01.md   <- the treadmill
CONFLICT (content): labs/tasks/SYN.md
CONFLICT (content): labs/tasks/README.md
```

`labs/tasks/log/<date>.md` was one append-per-date file: two lanes appending a
section append at the same end-of-file line, so git has no merge to make. The
other two are tables -- a row lands on its own line, so their merges are usually
clean.

**The shape** is `labs/prd-task-logs.md`'s design (T166-SYN-9WZCJ) with the file
keyed by the ROUND rather than the work lane, because every task key in this
store is lane `SYN`: a per-lane file would have put every round back in one
file.

```
labs/tasks/log/2027-01-01.md          <- GENERATED index (do not edit)
labs/tasks/log/2027-01-01/
  T0G2MM-SYN-TVBTF.md                 <- one round, written once
  T0G2Q2-SYN-98ZH3.md
```

A round file is never appended to and never rewritten, so two branches cannot
touch the same bytes. The index is derived, so it is regenerated instead of
merged.

**The conversion, verified.** 41 dated files -> 573 round files. Checked against
`HEAD` line by line:

| leg | result |
| --- | --- |
| `## ` headings surviving as exactly one `# ` heading | 573 / 573, 0 lost |
| body lines (multiset, headings excluded) | 0 lost across all 41 days |
| days with any loss | 0 |

**The gate owns the index.** `scripts/tasks_gate.sh` runs
`tasks_log.py index --all --check`; on a miss it regenerates and warns, then the
CLI's `check --strict` runs as before. Both directions proven: with a probe
round file added, the gate printed
`log indexes regenerated from the round files -- commit labs/tasks/log/<date>.md`
and still reported `tasks: PASS (52 task(s), 3 open, 0 error(s))`.

## 2. Keys: the work lane is a tag

`T0G2XX-SYN-SCALE-ABCDE` is lane `SYN`, tag `SCALE`, nonce `ABCDE` -- the shape
`LANE_PATH_RE` already parses, with the tag a WORD and never a hex chunk. The
tag is the word the title already leads with (`SCALE:`, `ART:`, `SECURITY:`,
`EXP:`, `ENG:`, `UX:`), so a filter and a reader agree.

Verified against the pinned CLI (`@creadev.org/tasks@0.5.0`):

```
T0G2MM-SYN-TVBTF        -> lane SYN        nonce TVBTF   ok
T0G2MM-SYN-SCALE-TVBTF  -> lane SYN-SCALE   nonce TVBTF   parses
T0G2MM-SYN-SCALE-OXOXO  -> REFUSED (the nonce is five characters)
```

One rule still blocks it in the store: `store.js` refuses a row whose key lane
differs from the file's lane, so `T0G2MM-SYN-SCALE-TVBTF` in `SYN.md` reports
`wrong-lane`. That comparison must be against the ROOT lane, and it must keep
the truncated-nonce net (`T052-PAY-EJ2D` in `PAY.md` is a typo, not a lane) --
carried as a change in `dhaupin/appstruct` rather than patched around here.

Repo-side, `scripts/task_ids.py` now accepts the tagged form (lane is a path,
the trailing five characters are the nonce) and reads mentions from
`log/<date>/<round>.md` as well as `log/<date>.md`, which the conversion made
necessary. Two tests pin both (`tests/test_task_ids.py`).

## What is left upstream

`dhaupin/appstruct`: the `wrong-lane` root comparison, and the CLI-side log
pieces (`log --lane <slug>`, `index --logs`, and the lane-file header's
`log/<date>.md` line) that dhaupin/appstruct#138 already tracks. Until a release
carries them, `creadev-tasks log` writes the OLD path and must not be used --
`scripts/tasks_log.py append` is the door.
