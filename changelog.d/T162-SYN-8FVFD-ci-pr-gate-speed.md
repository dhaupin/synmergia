### Changed

- **A PR gate measures the diff against the branch it targets, and sizes its
  matrix from the test count (T162-SYN-8FVFD).** `godot-ci.yml` diffed against
  the merge-base with `staging`, so a `cairn`-based PR carried every commit
  `cairn` has and staging lacks -- 449-472 changed files on real PRs, which
  selected `all` (831 tests, ~10 min of Godot) for a change of a few files. It
  now uses `pull_request.base.sha` (or a push's `before`), and the matrix is
  `ceil(tests / 100)` groups capped at 8, so a grown area set fans out instead
  of becoming the critical path. Measured over the previous 7 days a PR's
  `Godot Tests` run was 752 s median / 1122 s max; a typical PR now runs its
  area set (one real branch: 341 tests in 4 groups of ~85 instead of 831 in 4
  of 208).

- **The heavy tier moved to `ci-nightly.yml` (schedule + dispatch).** The
  multi-shard mesh soak (225 s median, 604 s max on every PR) and the full wasm
  export (~800 MB of templates plus a whole-tree pack) ran on every PR while
  sitting in parallel, so they bought no wall time and cost a runner each. A PR
  now runs the soak only when its diff touches the mesh surface
  (`game/core/frame`, `game/core/net`, `core/services/coordinator*`,
  `game/adapters`, `srv/`, `scripts/mesh_*`, `scale_guest`) and the wasm export
  only when it touches `game/project.godot`, `game/export_presets.cfg`,
  `web/**` or the export scripts. Both gates are STEP gates, not job gates, so
  the check still reports on every PR -- a path-skipped job leaves a required
  check unreported and blocks a merge instead of passing it.

- **One owner for the export, and one for the templates.**
  `scripts/export_web_wasm.sh` and `scripts/install_web_templates.sh` are called
  by both `web-ci.yml` and `ci-nightly.yml`, so the PR lane and the nightly lane
  cannot drift. `godot_test_runner.sh` gained `--count` so CI sizes its matrix
  from the selection instead of guessing.

- **Lane CI (gamestruct) and the Web Lockfile Guard now trigger on `cairn`.**
  Both listed `branches: [staging, main]`, so a `web/**` or `bun.lock` change on
  the integration branch ran neither.

### Fixed

- **A PR whose events GitHub suppressed now gets its gate RUN (issue #198).**
  GitHub starts no workflow for an event caused by the repository's own
  `GITHUB_TOKEN`, so a bot- or agent-opened PR could show only `Cloudflare
  Pages` and no `Godot Tests`; the triggers were never wrong. `schedule` is the
  one trigger a token cannot suppress, so `pr-gate-rescue.yml` (every 30
  minutes, plus dispatch) asks `scripts/pr_gate_rescue.py` which open PRs into
  `cairn` have no `Godot Tests` run for their exact head SHA, runs the same
  selection and runner for each, and posts a `Godot Tests` check run on that
  head with the verdict. A PR that already has a run is never touched, so the
  lane cannot double the bill. It holds `checks: write`, so it only ever checks
  out a head in THIS repository and refuses a fork head by name. The detector
  carries `--self-test`: six fixtures, including the negative controls (a PR
  with a run, a draft, a fork, a docs-only PR, and a head whose only run is a
  DIFFERENT workflow) run with no network and no token.

- **One required check name: `Godot Tests`.** `godot-ci.yml` ends in a `gate`
  job with that name; it depends on the plan, every test group and the mesh
  soak, and passes only when all of them passed. The per-group names
  (`godot (g1)` ... `godot (gN)`) are sized by the diff -- a 341-test PR posts
  `g1..g4`, an 831-test one posts `g1..g8` -- so they can never be required. The
  `pull_request` trigger is no longer path-filtered, because a path-skipped
  workflow posts no check run at all and leaves a required check at "Expected";
  the selector decides what runs, and a docs-only diff gets smoke (~2 min).

- **The mesh work is all nightly.** PR #477's two checks
  (`scripts/mesh_bug_broker_test.py`, `scripts/check_mesh_prod_profile.py`) moved
  out of the PR gate's soak job into `ci-nightly.yml`, next to the soak rungs and
  after Godot is on PATH. Nothing was dropped; the PR gate keeps only the
  step-gated soak for diffs that touch the mesh surface.
