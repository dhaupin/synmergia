# CI gate wiring: the web mirror, the watchdog, and a `|| true` audit

> **UPDATE 2026-12-30 (T162-SYN-8FVFD).** This note is history: it describes the
> 2026-12-04 wiring, and commit `5fc2c986` ("Remove timing machinery, walk
> probes and bloated CI before the world reseed", 2026-12-19) removed both
> `pr-gate-watchdog.yml` and `tres-ci.yml` -- so the mirror gate and the #198
> poller described below are NOT running today.
>
> What is current now lives in
> [`labs/reports/T162-SYN-8FVFD_CI_SPEED.md`](./reports/T162-SYN-8FVFD_CI_SPEED.md):
>
> - `pr-gate-rescue.yml` + `scripts/pr_gate_rescue.py` replace the poller, and
>   they RUN the gate instead of only flagging it (schedule-only trigger, so no
>   token can suppress it; same-repo heads only).
> - The heavy tier (mesh soak, full wasm export, `[all-heavy]`) moved to
>   `ci-nightly.yml` (schedule + `workflow_dispatch`).
> - `godot-ci.yml` now measures the diff against the PR's own base branch, which
>   is what made every `cairn` PR run the whole 831-test suite.
> - `godot-ci.yml` ends in a `gate` job named **`Godot Tests`** -- the ONE name a
>   branch rule may require. The per-group names are sized by the diff, and the
>   `pull_request` trigger is no longer path-filtered, so the gate always posts.
> - The mesh work is nightly: `ci-nightly.yml` runs the soak rungs AND the two
>   checks #477 added (`scripts/mesh_bug_broker_test.py`,
>   `scripts/check_mesh_prod_profile.py`). The PR gate keeps a step-gated soak
>   that is owed by a promote (mode `full`) or by a dispatch that asks for it
>   (`soak: on`), never by an ordinary PR -- see T0G33M-SYN-0YQ22.
>
> The `|| true` audit table below is still worth reading; two of its rows name
> line numbers that have since moved.

Written 2026-12-04 alongside the `feat/wild-1204` round. Three things lived here:
a real gate nobody called, a poller that watched one workflow when there were
two, and one step that could not fail.

## 1. `npm run check:data` now runs in CI

`scripts/sync_godot_data.ts` reads every `game/data/**/*.tres` and writes the
tracked `src/data/godot_data.json` that the site and the codex viewer read.
`--check` (exposed as `npm run check:data`) re-reads the tree and fails **by
name**, ignoring only `lastSyncedAt`.

The mirror had been three days stale: none of the #180/#182/#183/#184/#185
balance records, and none of the containers / landmarks / water records, had
ever reached the web. No workflow mentioned the mirror at all, so nothing could
have noticed.

**Where it went, and why there.** `tres-ci.yml` ("Tres Relation Gate") is the
data lane: it already triggers on `game/data/**` and `game/core/data/*`, it
already carries the same drift-gate shape for `relations.json` (regenerate, then
`git diff --exit-code`), and it already sets up node once. The mirror is derived
from exactly the tree that lane owns, so the check belongs beside the relation
gate rather than in a new workflow. Its trigger paths now include
`src/data/godot_data.json` and `scripts/sync_godot_data.ts` as well, so editing
the mirror or its generator also makes the gate owed.

The job is `web-data-mirror` / step "The web mirror is current", and it runs
`npm run check:data` -- the script package.json already defines, so a developer
and CI run the same command.

**The tsx choice.** `check:data` runs under `tsx`, which is a devDependency, and
this job must not install the whole tree (react, vite, tailwind) to read `.tres`
files. The generator imports `fs` and `path` and nothing else, so the job
installs only `tsx`, at the exact version `package.json` pins, read out of
package.json at run time (`node -p ...devDependencies.tsx`) rather than written
into the workflow as a second pin. An unreachable install is a named refusal
(`::error::` + `exit 1`), not a skip: a gate that quietly does nothing when it
cannot install is the silent pass this lane exists to prevent.

**Proof it can fail.** On this tree, mid-round, a sibling lane added
`game/data/balance/sigil_sink_catalog.tres`; the very next `npm run check:data`
said

```
[sync:check] FAIL 3 drifting categories in src/data/godot_data.json:
  balance: +sigil_sink_catalog
  counts: ~balance
  vocab: ~enums
```

and exited 1. That is the guard catching real drift, not a fixture. **The mirror
must be re-synced (`npm run sync:data`) once that record lands** -- the check
names whatever drifts.

## 2. The watchdog watches both gates

`pr-gate-watchdog.yml` exists because GitHub starts no workflow for a PR opened
by the repo's own `GITHUB_TOKEN` (see its header, issue #198). It watched one
workflow name, `Godot Tests`. A data-only PR owes no Godot run, so the mirror
gate could go unverified behind a green check.

It now iterates a list of `<workflow name>::<path regex>` and posts one check run
per gate, judged only on that gate's own paths:

| gate | paths |
| --- | --- |
| `Godot Tests` | `game/**`, `scripts/**` |
| `Tres Relation Gate` | `game/data/**`, `game/core/data/relation_families.gd`, `src/data/godot_data.json`, `scripts/sync_godot_data.ts` |

A `for` list of `"<name>::<regex>"` strings is used rather than a here-doc so a
workflow name with a space needs no delimiter trick and no trimming, and the
counters stay in the same shell (a `printf | while read` loop would subshell
them). No sync logic is duplicated: the poller only asks whether a run exists.

**Proven against a stubbed `gh`**, four fixtures: a mirror-only PR flags only
the data gate; a `game/core/**` PR flags only Godot; a docs-only PR is skipped;
and a `game/data/**` PR whose only run is a *different* workflow still fails
both, so the name match is exact. The success path was proven too: with a real
`Godot Tests` run for that head the check posts `conclusion=success` and the job
exits 0.

## 3. A gate that could not fail

`web-ci.yml` "Full Test Suite (parallel)" ended in `sh
./scripts/godot_test_runner.sh --all -j 4 || true`, on the reasoning that the
failure still lived in the run log. A person who dispatches a full suite is
asking for a verdict, and a red log behind a green check reads as green -- the
same "gate that cannot fail" defect this repo keeps filing. The `|| true` is
gone; the step fails the job now.

The remaining `|| true` sites were read and left alone, each for a stated
reason:

| site | why it stays |
| --- | --- |
| `godot-ci.yml:84-85` | base-ref fetch fallback; an empty base is handled right below by the explicit `sets="all"` (never guess narrow) |
| `artifact-cleanup.yml:46,54` | housekeeping; a failed delete must not fail the sweep |
| `web-ci.yml:203` | `git pull --rebase` race guard after the bot commit; a lost race self-heals on the next content push, as its comment says |
| `web-ci.yml:306` | the audio worklet files are optional in the stock shell export |

## What only a real run can prove

- That `checks: write` on `GITHUB_TOKEN` is accepted for the second check-run
  name on this repo (the same permission already posts the first one).
- That `npm install --no-save tsx@<pin>` resolves on a clean `ubuntu-24.04`
  runner (it does here on node 24; CI uses node 22).
- That the tres-ci trigger paths fire for a mirror-only PR.

Nothing in this note was validated with an engine or a browser.
