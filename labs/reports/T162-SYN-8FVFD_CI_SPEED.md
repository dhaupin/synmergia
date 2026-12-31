# CI speed and honesty for PRs into `cairn` (T162-SYN-8FVFD)

Written 2026-12-30. Everything below was measured, not estimated, except where
a line says "estimate" -- those are arithmetic on the measured per-test cost.

## 0. The short version

- A PR's `Godot Tests` run was **752 s median / 822 s p90 / 1122 s max** over the
  last 7 days. The median PR wall was ~12.5 min, the tail ~14 min, and the lanes
  also pay the same run again on every push.
- **The dominant cost was not a slow test. It was the wrong diff base.** The
  plan step diffed against `origin/staging`'s merge-base, so a PR based on
  `cairn` carried every commit `cairn` has and staging lacks. On one real PR
  that was **449 changed files**, which selected `all` -- **831 tests** -- for a
  change of a few files. Diffing the PR's own base selects its real area.
- Two heavy jobs also ran on every PR while adding no wall time (they ran in
  parallel): the **mesh soak** (225 s median, 604 s max) and the **full wasm
  export** (~800 MB of templates plus a whole-tree pack).
- After this change a typical PR runs its **area** set instead of the whole
  suite, the matrix is sized from the test **count**, and the soak and the wasm
  export run only when the diff can move them -- otherwise nightly.

## 1. How this was measured

| Source | What it gives |
| --- | --- |
| `GET /repos/dhaupin/synmergia/actions/runs` (3 pages, 300 runs, ~40 min of a busy repo) | per-workflow PR wall: 163 PR runs |
| `GET /actions/runs/{id}/jobs` for the 25 most recent PR `Godot Tests` runs | per-job wall |
| `GET /actions/workflows/{wf}/runs?created=>=2026-12-23` | 7-day distribution: 286 Godot runs, 288 Web runs |
| `gh api .../branches/{b}` | protection state (see section 7) |
| Local runs on this box (4 cores, 15 GiB, Godot 4.7.2) | parity of pass counts at different concurrency; the plan step's own shell |

Job logs are not readable with a read-scoped token (`403 Resource not
accessible by integration`), so the selected set per PR was reconstructed from
the branches themselves with `scripts/test_select.sh`.

## 2. BEFORE -- every workflow that ran on a PR into `cairn`

| Workflow | Job (check name) | What it runs | Median | p90 | Max |
| --- | --- | --- | --- | --- | --- |
| Task Keys | `check` | `task_ids.py check --legacy` + allocator pytest | 20 s | 31 s | 39 s |
| Docs Link Gate | `links` | `check_docs_links.py` + `check_data_graph_docs.mjs` | 18 s | 36 s | 50 s |
| Godot Tests | `plan` | icon drift gates, set-coverage lint, set selection, matrix plan | 17 s | 21 s | 23 s |
| Godot Tests | `godot (g1..g4)` | the selected sets, 4 groups round-robin, 4 boots each | 554 / 592 / 525 / 519 s | 720 s | 827 s |
| Godot Tests | `mesh soak (6x100 + wide)` | `scripts/mesh_soak_ci.sh`: 6x100, 10x60, 20x30, 1,000-client, prod-shard and 2,500/5,000-client rungs | 225 s | 480 s | 604 s |
| Web PCK & Validation CI | `Validate & Export Web PCK` | shell gates, import, charset/syntax lint, parse, PCK export, **full wasm export**, artifact | 169 s | 201 s | 209 s (7-day max 459 s) |
| Cloudflare Pages | (external App, not Actions) | site build + deploy preview | ~1-2 min | -- | -- |

Whole-run walls: `Godot Tests` **752 s median / 822 s p90 / 1122 s max**
(7-day, n=286); `Web PCK` 153 s / 192 s / 459 s. Runner queue was 0 s at the
median, so the wall is work, not waiting.

Workflows that did **not** run on a PR into `cairn` (gaps, now closed where
cheap): Lane CI (gamestruct) and Web Lockfile Guard both listed
`branches: [staging, main]` only, so a `web/**` or `bun.lock` change on `cairn`
ran neither.

### 2.1 Where the ~40 minutes actually went

Three causes, in order of size:

1. **The wrong diff base selected `all`.** `plan` computed
   `git merge-base HEAD origin/staging`. For a PR based on `cairn` that base is
   an ancestor of everything `cairn` has added since the last promotion, so the
   "PR diff" was the whole integration branch. Measured on three real branches:

   | branch | files vs `staging` | sets vs `staging` | sets vs `cairn` |
   | --- | --- | --- | --- |
   | `freebuff/t159-syn-experiences-round4` (#475) | 449 | `smoke frame net all world data economy ui instances` | `smoke` (already merged) |
   | `feat/T154-SYN-7YV9P` | 472 | `smoke frame net all world data economy ui` | `smoke world data economy` |
   | `security/T160-SYN-0P5QA-payment-identity` | -- | `smoke all world data economy net ui` | `smoke all net economy` (it really does touch `core/autoload` + `core/services`) |

   `all` is 831 tests. At the measured CI cost (~11.5 s per 4-boot wave, so
   ~2.9 s/test) that is ~10 min of Godot for one group of 208, which is exactly
   the 519-592 s per-group median.

2. **The mesh soak and the wasm export ran on every PR** while sitting in
   parallel, so they bought no wall time but cost two runners for 4 min and a
   800 MB template cache on changes that cannot touch either.

3. **The matrix was sized by "did the selection contain `all`"**, not by the
   amount of work. An area set that grew (world is 211 tests, ui 261) ran as ONE
   group and became the critical path -- 211 tests in one job is ~10 min.

The 40 min the owner sees is the lane's experience: a push run plus a PR run
(12-14 min each) plus one rerun after a fix, on the same content twice.

## 3. AFTER -- what a PR into `cairn` runs

| Workflow | Job (name unchanged) | What changed | Expected wall |
| --- | --- | --- | --- |
| Task Keys | `check` | unchanged | ~20 s |
| Docs Link Gate | `links` | unchanged (path-filtered) | ~18 s |
| Godot Tests | `plan` | diffs the **PR's own base** (`base.sha` / push `before`); matrix sized from `--count` at **<=100 tests per group, max 8**; emits `mesh` | ~20 s |
| Godot Tests | `godot (g1..gN)` | 1-8 groups, N = ceil(tests/100) | area set ~2-5 min; `all` ~6 min |
| Godot Tests | `mesh soak (6x100 + wide)` | runs only when the diff touches `game/core/frame`, `game/core/net`, `core/services/coordinator*`, `game/adapters`, `srv/`, `scripts/mesh_*`, `scale_guest` | ~15 s when not owed, ~4 min when owed |
| Web PCK & Validation CI | `Validate & Export Web PCK` | shell gates, import, lint, parse and PCK export unchanged; **full wasm export** only when the diff touches `game/project.godot`, `game/export_presets.cfg`, `web/**` or the export scripts | ~2 min; +2-4 min when owed |
| Lane CI (gamestruct) | lane receipt | now also on `cairn` (path-filtered, was missing) | ~60-90 s |
| Web Lockfile Guard | `bun install --frozen-lockfile` | now also on `cairn` (path-filtered, was missing) | ~60 s |
| PR Gate Rescue | `run the gate for PRs whose events were suppressed` | new; scheduled, runs the gate for PRs with no run (section 5) | 0 when nothing is owed |

**Wall for a typical PR: ~5-7 min** (`Godot Tests` is the critical path). The
worked example is a real branch, `feat/T154-SYN-7YV9P`, run through the new plan
step's own shell on this box:

```
[select] game/core/world/prop_stream.gd -> world
[select] game/data/shaders/*.gdshader -> data economy
[ci] 341 tests -> 4 group(s) of <=100
[ci] sets: smoke world data economy -> 4 group(s)
[ci] mesh soak owed: false
```

341 tests instead of 831, 4 groups of ~85 instead of 4 groups of 208, and no
soak. Estimate at the measured 2.9 s/test: 85/4 = 21 waves x 11.5 s = ~4 min
plus ~1 min of setup.

The worst case is unchanged in shape and still bounded: a PR that touches
`game/core/services/**` (engine-wide by the selector's law) selects `all`, 831
tests, now in **8 groups of ~104**.

**Measured on this PR -- the worst case, green:**

| job | wall |
| --- | --- |
| plan | 15 s |
| mesh soak (6x100 + wide) | **5 s** (step-gated: the diff does not owe it) |
| godot (g4) | 3m41s |
| godot (g1) | 4m01s |
| godot (g8) | 4m12s |
| godot (g7) | 4m26s |
| godot (g3) | 4m37s |
| godot (g2) | 4m56s |
| godot (g6) | 5m14s |
| godot (g5) | 5m36s |
| **run, created to completed** | **8m12s** (831 tests, 16 checks) |

The gap between the slowest group (5m36s) and the run (8m12s) is GitHub
queueing the eight jobs, not work: the last group started 2m16s after the
first. The old shape ran the same 831 tests in 4 groups of 208 -- a per-group
median of 519-592 s on its own, i.e. ~10 min of group work before queueing --
and it could not go under that without a wider matrix.

Honest note on the estimate above: I projected ~6 min for the worst case and
the measurement is 8m12s. The projection assumed the groups all start together;
they do not. A typical PR (341 tests, 4 groups) is unaffected by that gap.

### 3.1 Parity: more groups, same tests, same verdicts

`--groups N` is a round-robin split of the SAME resolved list, so it cannot
change what runs. Proved on this box:

```
groups=1: 1 group,  831 names, unique=831, covers-all=True, dupes=0
groups=4: 4 groups, 831 names, unique=831, covers-all=True, dupes=0, sizes=[208,208,208,207]
groups=8: 8 groups, 831 names, unique=831, covers-all=True, dupes=0, sizes=[104,104,104,104,104,104,104,103]
```

**The concurrency lever was tested, and more BOOTS per runner is a NULL
result.** Same selection, same box (4 vCPU), two boot counts:

| boots | wall | passed | failed |
| --- | --- | --- | --- |
| `-j 4` | 148 s | 59 | 0 |
| `-j 8` | 149 s | 59 | 0 |

Identical pass counts -- and no speedup at all. The box has 4 cores, so eight
Godot boots time-share the same four CPUs and the wall is unchanged. A
GitHub-hosted runner is also 4 cores, so raising `JOBS` inside a job would buy
nothing there either; it would only raise the RAM bill (~1.5 GiB per boot) and
the flake risk.

That is exactly why the fix is **more groups (more runners), not more boots**.
The measured per-wave cost is ~10 s locally and ~11.5 s on CI for 4 concurrent
boots, and it is a WAVE cost, not a per-test cost: 208 tests in 4 boots is 52
waves (~10 min), 104 tests in 4 boots is 26 waves (~5 min). Splitting across
separate runners divides the waves without dividing the cores, which is the one
lever that works. Reported honestly: the hypothesis I started with (more boots
= faster) was falsified by this measurement, and the shipped change does not
rely on it.

## 4. The nightly / manual tier

New workflow `.github/workflows/ci-nightly.yml` ("CI Nightly (heavy tier)"):

| Job | What it runs | Why it is not a PR gate |
| --- | --- | --- |
| `full sweep (all-heavy)` | `--set all-heavy` (842 tests: `all` + `[world-slow]` + `[perf]`) | the slow boots and host-sensitive perf probes |
| `mesh soak (nightly)` | every `mesh_soak_ci.sh` rung, longer: 120 s soak, 20 s wide/stall/prod/scale | a scale benchmark; 4 min of runner per PR bought no wall time |
| `web wasm export (nightly)` | `scripts/export_web_wasm.sh` + the 800 MB templates | the engine binary only moves with the engine pin or an export setting |

Triggers: `schedule: 0 6 * * *` (the slot the old `godot-ci` schedule held) and
`workflow_dispatch` with `groups` and `soak_seconds` inputs.

**How a failure is noticed and who fixes it.** A nightly red is a red run of
`CI Nightly (heavy tier)` in the Actions list, and its logs are uploaded as
artifacts (`nightly-full-sweep`, `nightly-mesh-soak`, `nightly-web-wasm`, 7-day
retention) so the failing test or rung is named without admin log access. The
owner (dhaupin) reads it the next working day and hands the failing area to the
lane that last touched it; the same rule as any red on `cairn`.

**Registration caveat (owner action, section 7).** GitHub only *schedules*
workflows that exist on the repository's DEFAULT branch, which is `main`. Until
this file is promoted, `workflow_dispatch` works and the cron does not fire.
That was already true of the old `godot-ci` schedule: it fired because that file
is on `main`.

Nothing was deleted: `godot-ci.yml` keeps `plan`, `test` and `mesh-soak` with
the same names, `web-ci.yml` keeps its one job, and every script and receipt the
heavy work used is still the one owner of that work
(`scripts/mesh_soak_ci.sh`, `scripts/export_web_wasm.sh`,
`scripts/install_web_templates.sh`).

## 5. Issue #198: agent-opened PRs get no `Godot Tests` run

**Cause.** GitHub starts no workflow for an event caused by the repository's own
`GITHUB_TOKEN` (its recursion guard). A branch pushed and a PR opened with that
token therefore shows external App checks and none of the repo's. The triggers
were never wrong -- measured today, `freebuff-web[bot]` and `dhaupin` runs fire
normally, which is why the bug is total on some PRs and invisible on others.

**Fix.** `.github/workflows/pr-gate-rescue.yml` + `scripts/pr_gate_rescue.py`.
`schedule` is the one trigger that is not an event from a token, so it cannot be
suppressed. Every 30 minutes the lane asks which open PRs into `cairn` have no
`Godot Tests` run for their **exact head SHA**, and for each one it:

1. checks the head out (`refs/pull/N/head`),
2. runs the same `test_select.sh` + `godot_test_runner.sh` the PR gate runs,
3. posts a `Godot Tests` check run on that SHA with the verdict and the pass
   counts.

A PR that already has a run is never touched, so the lane cannot double the
bill. It is a single job with a loop rather than a dynamic matrix, because an
empty matrix is an error in Actions and "nothing to rescue" is the normal
answer.

**Safety.** No `pull_request_target`, no secret, `contents: read` +
`checks: write` + `pull-requests: read`. Because `checks: write` is a write
scope, the lane only ever checks out a head that lives in **this** repository;
the detector refuses a fork head by name.

**Proof it bites** (`python3 scripts/pr_gate_rescue.py --self-test`, runs with no
network and no token, six fixtures):

```
[rescue] #1 RESCUE: no Godot Tests run for head aaa
[rescue] #2 skip: Godot Tests already has 1 run(s) for this head
[rescue] #3 skip: draft
[rescue] #4 skip: fork head (not rescued by a write-scoped lane)
[rescue] #5 skip: touches neither game/ nor scripts/
[rescue] #6 RESCUE: no Godot Tests run for head fff
[self-test] OK: rescued [1, 6], skipped the rest (6 cases)
```

Fixture 6 is the subtle one: a run of some OTHER workflow on the head does not
satisfy the gate, because the run query is per-workflow.

The negative control that matters most is fixture 2: a PR that already has a run
is never rescued, or the lane would re-run the gate forever.

This PR is the live control: it is opened from an agent session, and its
`Godot Tests` check is present and green (section 8).

## 6. What a PR could now merge without being caught

Honest list, with where the gap gets caught instead:

| Risk | Caught by |
| --- | --- |
| A shard-mesh regression on a PR that does not touch the mesh paths | the nightly soak, up to 24 h later |
| A wasm-export-only breakage (pck export still passes) | the nightly wasm export, up to 24 h later |
| A `[world-slow]` or `[perf]` regression | the nightly full sweep |
| A selector that under-selects because a path is unclassified | unchanged law: an unknown path under `game/` still selects `all` |
| A PR whose events were suppressed AND whose head is a fork | nothing automated; the reviewer's manual gate (documented in `CONTRIBUTING.md`) still applies |
| Anything at all, if a lane merges red | branch protection enforces **no** required checks today (section 7) -- the merge gate is convention, not a setting |

What did **not** change: the selector's conservative law (unknown path -> `all`),
the `smoke` gate on every PR, the set-coverage lint (`--lint-sets`), the parse
gate, the data and naming lints, the icon drift gates, the docs link gate, the
task-key gate, and the PCK export. No test was weakened, skipped or shrunk.

## 7. What needs the owner (dhaupin)

1. **Nothing is required today.** `GET /branches/{cairn,staging,main}` reports
   `required_status_checks: []`, `enforcement_level: off` on all three. So no
   check name can break -- and nothing mechanically blocks a red merge either.
   **Set exactly one required check: `Godot Tests`.** Settings -> Branches ->
   branch protection for `cairn` (and `staging`) -> Require status checks to
   pass before merging -> add `Godot Tests`. Nothing else. Section 8 explains
   what that job is and why the other names are wrong (section 9).
2. **Scheduled workflows register from the default branch.** `main` is the
   default branch, so `ci-nightly.yml` and `pr-gate-rescue.yml` will not run on
   their crons until they are promoted. `workflow_dispatch` works immediately
   from `cairn`. If you want the rescue lane live before the next promotion,
   the choice is either to promote these two files or to point the schedules at
   `cairn` (a repository setting, not a file).
3. **Workflow permission.** `pr-gate-rescue.yml` asks for `checks: write`. If the
   repository's Actions settings pin the default token to read-only *and* the
   organisation forbids the per-workflow override, the check-run POST will 403.
   The workflow's `permissions:` block is the request; the repo setting is the
   grant.
4. **Nightly failures have a human owner, not a lane.** The nightly tier only
   works if somebody reads it; the run list is the surface, and the artifacts
   name the failing test.

## 8. Receipts

- `python3 scripts/pr_gate_rescue.py --self-test` -- 6 cases, passes, no network.
- Plan step executed for real branches (section 2.1, section 3).
- Group split parity at 1/4/8 groups (section 3.1).
- Concurrency parity `-j 4` vs `-j 8` on `[data]` (section 3.1).
- `sh scripts/godot_test_runner.sh --count --set all` -> `831`.
- Every workflow file parses (`python3 -c 'yaml.safe_load(...)'`).
- The local smoke set: 26 passed, 0 failed.
- This PR's own `Godot Tests` run: present and green (the #198 live control).

## Appendix: the first run of this PR's own gate found a real flake

The first `Godot Tests` run of this PR (8 groups, 831 tests, worst case) went
red on exactly one test: `test_combat_feedback_bridge`, `godot (g5)`,
`103 passed, 1 failed`:

```
FAIL  a whiff against the hero writes one log row
      (rows=10 ["miss Training Dummy's attack (Miss vs Training Dummy)",
                "heal you 1", "heal you 1", ... x9])
```

Not caused by this PR -- and not a mystery either. Leg 4 damages the hero to
prove a heal row is written, and a hero below full health regenerates **one
point per tick**, which is a `heal you 1` row. Leg 5 clears the log and asserts
`_row_count() == 1` after a single `await process_frame` -- but one frame is not
one tick: on a loaded 2-core runner the frame spanned nine ticks and the window
counted nine heals. The file already states this law two legs earlier ("the hero
also regenerates every tick, so the check counts the row under test").

**Reproduced deterministically, then fixed.** Widening the window to 0.5 s on
the UNCHANGED test reproduces the CI message byte for byte (`rows=10`, nine
heals). With the fix (top the hero up first -- full health writes no heal row)
the same widened window passes. The one-frame window passes 3/3 before and
after, which is why this was invisible locally.

This is the honest-gate problem in miniature: a gate that fails at random
teaches lanes to re-run until green. The fix removes environmental noise from a
window; it does not weaken the assertion (it is the same `== 1`).

## Appendix 2: the second run found a second real race, with a proven mechanism

The re-run (after the whiff fix) went red on a *different* group and a
*different* test -- `test_room_afk_damage`, `godot (g4)`, `103 passed, 1
failed`:

```
FAIL: D the real Clockwork Saint lands one non-lethal blow and does not move
the hero -- hit after 600 frames, dealt 0 (HP 190 -> 190 of 190), quiet HP 190,
moved 121.000 m, boss level freed, boss state none
```

`boss level freed` is the tell: the boss was **destroyed**, so no blow could
land. Leg D deliberately ages the dungeon session PAST the 90 s window before
the blow that is supposed to reset it, and `InstanceService`'s sweep is a **5 s
wall Timer**. On a loaded runner the boss's 600 physics frames take far longer
than 5 s of wall, so the sweep fires inside the armed window, closes the room,
frees the boss, and the remaining ~590 frames are spent swinging at nothing;
`moved 121.000 m` is the sweep's return-home, not a push.

**Proven, not inferred.** Shortening that Timer to 0.05 s reproduces the CI line
byte for byte on the unchanged test. With the fix (pause the Timer for the armed
window, resume after leg E asks the sweep directly) the SAME harness passes.
Locally the blow lands in under a second, which is why 3/3 isolated runs were
green -- the race needs the wall clock to be slow relative to the boss's
approach.

Two runs, two different load-sensitive tests, both proven and both fixed
without weakening an assertion. That is the shape of the "merge with weaker
evidence" problem this lane exists to fix: an `all`-selection gate on a 2-core
runner was red at random, so re-running until green was the rational response.

## 9. Round 2: the one required name (`Godot Tests`)

The per-group names cannot be required: they are sized by the diff (a 341-test
PR posts `g1..g4`, an 831-test one posts `g1..g8`), so a rule naming `g5` holds
that merge at "Expected" forever. `godot-ci.yml` now ends in one aggregator:

```yaml
gate:
  name: Godot Tests
  needs: [plan, test, mesh-soak]
  if: always()
```

- It passes only when every group passed. `plan`, `test` (the matrix) and
  `mesh-soak` must each be `success`, and `skipped` counts as pass for the
  matrix and the soak -- a skipped group means there was nothing to run, and a
  failure is never reported as "skipped".
- `if: always()` is load-bearing: without it the job is SKIPPED when a group
  fails, so the required name never reports and the merge is blocked instead of
  failed. It is also what posts when the matrix is empty.
- The six states were run through the step's own shell (not reasoned about):
  all-green 0, one group red 1, soak red 1, plan red 1, nothing-to-run 0, group
  cancelled 1.

**The other half of a required check is that it always posts, so
`pull_request` is no longer path-filtered.** A path-filtered workflow posts no
check run for a diff outside its paths -- which is exactly the "no `Godot
Tests` run" that #198 is about, seen from the other side (this PR demonstrated
it: a docs-only commit on its branch left the head with no `Godot Tests`). The
selector now decides what to run instead, and a diff that touches no game or
script path gets `smoke` (`scripts/test_select.sh`'s law): ~2 min, and it
proves the tree still boots. Pushes to `cairn`/`staging` stay path-filtered --
they are not the merge gate.

### The mesh work moved with the soak

PR #477 (scale round 11) added two steps to the soak job in `godot-ci.yml`:
`python3 scripts/mesh_bug_broker_test.py` and
`python3 scripts/check_mesh_prod_profile.py`. Both live in `ci-nightly.yml`
now, next to the soak rungs and AFTER Godot is on PATH (the profile check boots
the staged project). The rebase left them in the PR gate, un-gated, which would
have run them on every PR -- the opposite of the nightly split. Nothing was
dropped and nothing stays in the PR gate.

### Measured with the gate in place (831 tests, 8 groups, worst case)

| job | wall |
| --- | --- |
| plan | 17 s |
| mesh soak (6x100 + wide) | 7 s (step-gated, still posted) |
| godot (g7) | 3m56s |
| godot (g8) | 4m14s |
| godot (g6) | 4m28s |
| godot (g2) | 4m45s |
| godot (g1) | 4m56s |
| godot (g3) | 5m24s |
| godot (g4) | 6m27s |
| godot (g5) | 7m39s |
| **Godot Tests** (the gate) | **4 s** |
| **run, created to completed** | **8m31s**, 18 checks, all pass |

The gate is 4 s of a runner and it is the only name a rule needs.

### An unrelated red found on the way (`test_meadow_depth_t144`, leg T9)

`godot (g3)` failed once on `test_meadow_depth_t144`:

```
FAIL T9 a 4912-clump carpet split over 3 ms slices (249 slices) is byte-identical to one 50 ms pass
```

It is not this branch's code, and it is not a re-run-to-green. The evidence:

- `cairn`'s own head (`7d584189`) ran the same test green in `g3` in the same
  hour, so it is load/machine dependent.
- Here it passes 6/6, including four CONCURRENT runs; the clump count is 5094
  every time and only the slice count varies (163-179).
- CI derived **4912** clumps for the same chunk. The check's label prints the
  REFERENCE count, so the derived carpet for one chunk is machine-dependent --
  the slice boundary is not the suspect (`_grass_lattice_step` advances a prefix
  index and the blade loop keeps its rng/blades/attempts in the job dict).

That belongs to the terrain/grass lane: filed as
[#483](https://github.com/dhaupin/synmergia/issues/483), with the numbers and
the next diagnostic step. This lane did not re-run the group for a pass; the
branch was rebased onto the newer `cairn`, which re-runs everything.

### Housekeeping this round

- The task key moved `T160-SYN-DNRZP` -> `T162-SYN-8FVFD`: the security lane
  holds `T160-SYN-0P5QA` on `cairn` and `scripts/task_ids.py check` allows one
  task per base (`T160-SYN`). The BRANCH keeps its round-1 name so PR #478 is
  not orphaned; every doc, the report and the changelog carry the new key.
- `AGENTS.md` gained "Lane working rules" (push before you gate; one set at a
  time with `JOBS=2`; no full sweep on a lane box; never re-run a flaky red;
  stop a hung command), because a lane lost a round to a dead sandbox.
