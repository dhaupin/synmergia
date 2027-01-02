## T0G34J-SYN-CN0NP -- the soak is a promote's gate, not a PR's tax

**What was wrong.** The mesh soak runs ALONGSIDE the test groups, so on a PR
that owes one it is the whole wall. T0G32F-SYN-SXYAR found it at 292 s against
a 202 s slowest group; this round measured it on a real PR and moved the law.

**The measurement, one shape, two laws.** Two throwaway PRs, both a one-comment
probe in `game/core/frame/math/test_nsc9.gd` on `cairn` at 0f0976281, both
selecting `smoke frame` -- 85 tests, 2 groups of <=50, mode `fast`. The only
difference is the workflow:

| run | PR | soak law | groups | soak job | wall |
|---|---|---|---|---|---|
| 53267120500 | #602 | owed on a mesh-path diff | g1 122 s, g2 168 s | **322 s** | **369 s (6:09)** |
| 53267123312 | #605 | owed by a promote or a dispatch | g1 132 s, g2 106 s | **9 s (skipped)** | **178 s (2:58)** |

Both green. **-191 s, -52%**, and the groups did not get faster -- the wall was
never the tests.

**The new law.** `plan.mesh` (the one flag the soak job's step gate reads) is:

- `mode = full` -- a push to main, a PR into main, the `full-ci` label. This is
  where a soak protects a promote, and it is the same tier that already pays the
  whole matrix.
- a `workflow_dispatch` input: `soak: auto|on|off` (default `auto` = the law
  above). A person can ask for the soak by name.
- otherwise NOT owed. An ordinary PR pays its tests; `ci-nightly.yml` still
  owns the soak on a schedule.

The old rule scanned the diff for the mesh surface (`game/core/frame/`,
`game/core/net/`, `srv/`, `scripts/mesh_*`, ...). That taxed exactly the PRs
that were already the slowest, and it protected the wrong moment: a mesh change
is caught by the push to main, and a lane that wants it earlier labels the PR
`full-ci`.

**What did NOT change.** The soak job still RUNS on every run -- its steps are
step-gated, so the `mesh soak` check run still posts (a path-skipped JOB would
leave a required check unreported and block the merge). A skipped soak costs
9 s of checkout.

**A trap this round hit twice.** The autoload closure ceiling is 131159 and
cairn measures 131159 -- ZERO headroom. A two-line probe in a preloaded
primitive (`math/nsc9.gd`) is a red gate (`over ceiling 131161 > 131159`), and
`git checkout -- <file>` restores from the INDEX, so it put the probe back and
the second run failed the same way. A PR that adds a line to a closure file
must re-pin the ceiling with the measured number; a test file is outside the
closure.

### Receipts

- BEFORE: run 53267120500 (PR #602) -- 369 s, soak 322 s, groups 122/168 s.
- AFTER: run 53267123312 (PR #605) -- 178 s, soak 9 s (all steps skipped),
  groups 132/106 s.
- Same tree, same 85 tests, same 2 groups, same event; one file different.
