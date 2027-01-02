## T0G391-SYN-3KGF4 -- a PR's wall is its slowest group, so deal tests by cost

The ask for this row was two changes: **50-test Godot groups** instead of 100,
and **skip the web export when no web file changed**. Both were already in the
tree, so the honest work was to measure them -- and the measurement found the
next lever, which is what this round ships.

### What was already in (checked first, as asked)

| ask | where it lives | landed |
|---|---|---|
| 50-test groups on the fast tier | `godot-ci.yml` plan step: `PER_GROUP_FAST=50`, `PER_GROUP_FULL=100`, `MAX_GROUPS=8` | `d2b3fda5f`, 2027-01-02 |
| skip the wasm export unless the diff owes it | `web-ci.yml` step "Is the full wasm export owed by this diff?" (`steps.owed.outputs.wasm`) | `9d41ed0c7`, 2026-12-30 |

So the group size is 50 on a PR and 100 only on a promote; the export runs only
when the diff touches `game/export_presets.cfg`, `game/project.godot`, `web/`,
the export scripts or the workflow itself.

### Measured on three recent PRs, before and after the 50-test split

`Godot Tests`, three successful PR runs either side of `d2b3fda5f` (created at
07:20Z on 2027-01-02), same runner type, the wall is the run's own
`created_at -> updated_at`:

| when | PR | groups | slowest group | run wall |
|---|---|---|---|---|
| before | `art/T0G2WA-SYN-9PF5E-gear-pipe` (`53261454237`) | 2 | 289 s | 5m23s |
| before | `net/tick-ladder-row-shape` (`53262924098`) | 1 | 334 s | 6m10s |
| before | `experiences/T184-SYN-E43R5` (`53263627386`) | 4 | 359 s | 6m46s |
| after | `freebuff/data-r24` (`53275304572`) | 8 | 208 s | 4m12s |
| after | `experiences/T186-SYN-NCKZQ` (`53277213805`) | 8 | 229 s | 4m22s |
| after | `experiences/T186-SYN-NCKZQ` (`53275633922`) | 8 | 255 s | 4m42s |

**Wall: 5m23s-6m46s -> 4m12s-4m42s.** Half of the ask landed and it is
measurable.

### The web half, proved two ways

Ten consecutive game PRs (`08:42Z-09:32Z`) each ran the owed check and
**skipped** `Export Web Game (full wasm bundle)`; those jobs finished in
106-189 s. A PR that does owe it -- `#577`
(`experiences/T177-SYN-F7N1Y`, 03:27Z), whose diff includes
`game/project.godot` -- ran it, 215 s. And a docs-only PR does not start the
workflow at all: `docs/T0G2W6-SYN-C3KPJ-conflict-marker-gate` and
`docs/wire-bytes-law` carry `Docs Link Gate`, `Godot Tests`, `Security Sweep`
and `Task Keys`, and **no** `Web PCK & Validation CI` run exists for either
(`web-ci.yml` triggers on `game/**`, `web/**`, `functions/**` and its own
scripts).

### What the measurement then found: 8 groups, 96 s to 208 s

The 50-test split bought parallelism, but the DEAL was still round-robin by
**count**, which is only fair when every test costs the same. On
`53275633922` the eight 50-test groups ran (job wall, ~47 s of setup in each):

| g1 | g2 | g3 | g4 | g5 | g6 | g7 | g8 |
|---|---|---|---|---|---|---|---|
| 229 | 209 | **255** | 143 | 206 | 174 | 212 | 215 |

The run paid 255 s to cover a 205 s average, and `g3` alone (208 s of tests)
was twice `g4` (100 s of tests). A run's wall is its slowest group, so the
question "how many groups" was answered and "how are they dealt" was not.

### The change

- **`scripts/godot_test_runner.sh` prints each test's seconds**
  (`[runner]    PASS test_foo 12s`), so a cost table is a receipt from a real
  run rather than an estimate. Nothing parsed that line before, and the CI
  failure namer reads only the `FAIL <name>` prefix.
- **`--groups N` deals longest-first** (`scripts/test_costs.py pack`): each
  test goes to the group with the least weight so far, weights from
  `scripts/testcosts.conf`. A test with no entry costs the table's MEDIAN, so
  a new test is treated as typical, never as free. No table, or no `python3`,
  falls back to the round-robin it replaced.
- **`scripts/testcosts.conf`** -- 868 measured entries, built by
  `python3 scripts/test_costs.py from-log <log>`, from a real CI run of this
  branch (`workflow_dispatch`, `sets=all groups=8`, run `53283273521`). It is
  a WEIGHT LIST: a stale entry mis-balances a group, it never fails a run, and
  a test missing from it is not an error -- so it is not a new per-PR edit and
  no gate fails on drift.
- **`--self-test`** pins the splitter's laws (even dealing, a monster test
  standing alone, the median default, every test exactly once, no empty group,
  determinism, `g1..gN`), and the plan job runs it in milliseconds.

### Measured after the change

Three fast-tier runs of this branch (`workflow_dispatch`, the same eight sets a
PR pays, the same 8 groups):

| run | group walls (s) | slowest | run wall |
|---|---|---|---|
| `53286853371` | 129 137 142 152 158 185 192 198 | 198 | 3m47s |
| `53287499158` | 126 144 144 152 160 178 180 191 | 191 | 3m39s |
| `53288104815` | 125 129 132 145 145 154 179 206 | 206 | 4m13s |
| `53288792824` | 118 121 130 145 168 173 185 190 | 190 | 3m55s |

against the round-robin runs above (slowest group 208/219/255 s, wall
4m12s/4m22s/4m42s): the wall moves **4m12s-4m42s -> 3m39s-4m13s** (median 4m22s -> 3m55s), and
the slowest group **208-255 s -> 190-206 s**.

### The honest part: a static table cannot control a slow runner

The model that predicted the -19% was the SUM of the group's weights, and run
`53288104815` falsified it: every group carried the same predicted weight
(528-536 s) yet their actual test time came out 419 s to 712 s -- `g3` at 0.79x
the prediction, `g7` at 1.35x. The disagreement is not per test (each test is
within a few seconds of its own entry) but per GROUP, and it moves between
runs, which is the signature of a shared runner that is simply slower for that
job's lifetime, not of a bad deal.

So the deal buys what it can buy: it removes the *avoidable* half (a group that
is 2x another by count), roughly 15-20% off the slowest group, and it is free
-- no extra job, no dropped test, no raised `MAX_GROUPS`. It cannot remove the
tail, because at eight jobs the run's wall is the slowest of eight draws from
that jitter, and that is ~3m40s on this tree.

What would close the last ~20 s: `MAX_GROUPS` 8 -> 10-12 (each job 40-50 tests
of work, so the same jitter costs less absolute seconds) or a narrower fast
tier. Both were outside this row's bounds -- "not past what runs in parallel
now" -- so they are the owner's call, not a silent change here.

### Honest limits

- The dispatch that produced the table was red on ONE test,
  `probe_playtest_r12` (`ui` set, full tier): "A11 canvas is north-up, not
  mirrored (6/14 discriminating samples match the law)". It is unrelated to
  this change -- grouping cannot alter a test's outcome, every test is its own
  Godot process -- and it does not run on a PR (`ui` is a full-tier set), but
  it is a real red in the full sweep on cairn and wants its own row.
- A table entry is whole seconds, so a 3 s and a 4 s test are the same weight.
  That granularity is fine for a table whose median is 8 s; it is not a
  stopwatch.
- The target is 3-3.5 minutes and this lands 3m39s-4m13s, so it is met at the
  good end and missed at the bad end. Two levers remain, both named above and
  both outside the row's stated bounds: 10-12 groups instead of 8, and a
  narrower fast tier. The per-group setup (~45 s: checkout 5-8 s, runtime libs
  0 s since the guard, two caches 6-7 s, class-cache warm 0-14 s, post-cache
  3-7 s) is the third, and it is already down to the cache restores.
