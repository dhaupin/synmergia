# T0G2R6-SYN-0FEVS -- a round is a file, the day index is generated, and a key can carry the work lane as a tag

Follow-up to the merge races in the T0G2MM round: four rebases in one day, and
every conflict landed in `labs/tasks/log/2027-01-01.md`, `labs/tasks/SYN.md` or
`labs/tasks/README.md`. The log was the treadmill -- every lane appended its
section at the same end-of-file line, so git could never merge two.

The shape is `labs/prd-task-logs.md`'s design (T166-SYN-9WZCJ) with the file
keyed by the ROUND instead of the work lane: every task key in this repo is lane
`SYN`, so a per-lane file would have put every round back in one file. A round
is now one file under `log/<date>/`, written once, and `log/<date>.md` is the
GENERATED index of that day's rounds.

The conversion: 41 dated files -> 573 round files. Verified line by line -- every
`## ` heading survives as exactly one `# ` heading, and the multiset of body
lines is unchanged (0 headings lost, 0 body lines lost across all 41 days).

The gate owns the index: `scripts/tasks_gate.sh` runs `tasks_log.py index --all
--check` and regenerates on a miss with a warning, so a forgotten regeneration
is bookkeeping rather than a conflict. Proved both ways: a probe round file made
the gate print the regeneration line and still PASS.

Keys: `T0G2R6-SYN-0FEVS` here, and the lane-tagged shape is
`T0G2XX-SYN-SCALE-ABCDE` (lane `SYN`, tag `SCALE`, nonce `ABCDE`) -- the same
shape the CLI already parses, with the tag a WORD. The store's own check still
refuses a tagged key in `SYN.md` as `wrong-lane` on the pinned 0.5.0, so rows
switch when the appstruct rule lands (a key's lane may be its file's lane plus a
declared tag). `scripts/task_ids.py` already accepts the tagged form.
