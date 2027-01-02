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

### Predicted, from the measured table

The fast tier a PR pays is 395 tests; 8 groups; weights from the table above:

| deal | group weights (s of test time) | critical path |
|---|---|---|
| round-robin by count | 589 517 **657** 443 492 528 501 522 | 657 |
| longest-first (the committed table, live plan) | 530 530 534 529 531 529 529 529 | **534** |

**-19% on the critical path**, which at 4-wide inside a group plus ~47 s of
setup is ~211 s -> ~180 s of group wall, i.e. a Godot run of ~3m20s instead of
~4m. The counts per group stay 49-50, so the 50-a-group contract is untouched.
The model checks out against the measurement above: 657/4 + 47 = 211 s against
the measured 208 s of `g3`.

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
- The target is 3-3.5 minutes. This change lands the Godot half near 3m20s on
  the fast tier; the run's total also carries the ~17 s `plan` job and the
  web job (106-189 s, in parallel, so not the critical path). If the wall
  still misses after this, the next lever is the ~47 s of per-group setup
  (checkout 8 s, runtime libs 6 s, two caches 7 s, warm class cache 14 s,
  post-cache 7 s), not more groups -- `MAX_GROUPS=8` is the current parallel
  width and this round did not raise it.
