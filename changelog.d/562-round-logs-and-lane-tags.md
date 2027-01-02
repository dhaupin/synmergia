### A round is a file, the day index is generated, and a key can carry the work lane as a tag

The task store's log was one append-per-date file, so every lane that finished a
round appended at the same end-of-file line and git could never merge two of
them (one round conflicted four times in a day). A round is now one file under
`labs/tasks/log/<date>/<round>.md`, written once by one branch, and
`labs/tasks/log/<date>.md` is the generated index of that day's rounds.

- `scripts/tasks_log.py`: `append` (write a round + regenerate its day index),
  `index` (regenerate or `--check` every day index), `split` (the one-shot
  conversion).
- `scripts/tasks_gate.sh` regenerates a stale day index with a warning instead
  of blocking a merge; the CLI's own `check --strict` still runs last.
- The conversion moved 41 dated files into 573 round files with every heading
  and body line verified present.
- `scripts/task_ids.py` accepts a lane-tagged key (`T0G2XX-SYN-SCALE-ABCDE`: lane
  `SYN`, tag `SCALE`, nonce `ABCDE`) and reads mentions from the day
  directories. The store's own check refuses the tagged form in `SYN.md` on the
  pinned CLI (`wrong-lane`); the rule that a key may sit in its root lane's file
  is carried upstream in `dhaupin/appstruct`.

A round moved one directory deeper, so every relative link inside it did too: 131 of them broke across 121 round files (`Docs Link Gate`). `split` now shifts links as it writes and `relink` repairs what is on disk, so `Markdown links OK (1129 files)`.
