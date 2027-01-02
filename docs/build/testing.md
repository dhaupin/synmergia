---
permalink: /build/testing/
layout: default
title: Testing
description: The one Godot test runner, the website checks, the docs build, and what CI actually runs.
---

# Testing

There is one Godot test runner. It is already parallel, and it is the local loop to use before opening a pull request.

## The Godot runner

```bash
# The smoke set (15 tests, ~46 s), parallel. This is the local loop.
sh ./scripts/godot_test_runner.sh

# Every test_*.gd.
sh ./scripts/godot_test_runner.sh --all

# One named test.
sh ./scripts/godot_test_runner.sh test_foo

# Fully serial, when a timing-sensitive probe needs it.
JOBS=1 sh ./scripts/godot_test_runner.sh
```

The runner boots overlapping test processes, but timing-sensitive movement and terrain probes run alone first so CPU contention cannot fake a result. `GODOT_BIN` points the runner at a specific Godot binary.

Before the first run on a fresh tree, import the project once:

```bash
godot --headless --path game --import
```

## The website

```bash
npm run lint     # TypeScript
npm run build    # sync data, type-check, prerender
npm run dev      # local Vite server
```

`npm run build` also regenerates `src/data/godot_data.json` from `game/data/*.tres`. The generated file is committed; do not hand-edit it.

## The docs

```bash
npm run docs:build
```

That runs Jekyll, then freestruct with `--strict`. The docs deploy lane also runs pagefind and a freestruct audit. A broken internal docs link fails the strict build.

## What CI runs

| Workflow | What it verifies |
|---|---|
| `godot-ci.yml` | The Godot gate on PRs and pushes to `cairn`/`staging`/`main`: smoke plus the sets your diff touches, measured against the branch you are targeting, in groups of at most 100 tests |
| `web-ci.yml` | Web shell gates, the PCK export, and (when the diff can move it) the full wasm export |
| `docs-ci.yml` | Relative Markdown links across the repository |
| `docs.yml` | Jekyll, freestruct, pagefind, and the GitHub Pages artifact |
| `task-ids.yml` | Every branch and PR carries a task key |
| `ci-nightly.yml` | The heavy tier on a schedule and on demand: the whole suite including `[world-slow]` and `[perf]`, every mesh-soak rung, and the full wasm export |
| `pr-gate-rescue.yml` | Runs the Godot gate for a PR whose events GitHub suppressed (issue #198) |

**The one check to require is `Godot Tests`.** `godot-ci.yml` ends in a `gate`
job with exactly that name: it depends on the plan, every test group and the
mesh soak, and it passes only when all of them passed (a skipped group counts
as pass; a failure never does). The per-group names (`godot (g1)` ... `godot
(gN)`) are sized by the diff and must NOT be required -- a 341-test PR posts
`g1..g4` and an 831-test one posts `g1..g8`, so a required `g5` would hold that
merge at "Expected" forever. For the same reason the `pull_request` trigger is
not path-filtered: a skipped workflow posts no check at all. A PR that touches
only docs still runs smoke, which is ~2 minutes and proves the tree boots.

A PR's gate is the fast half by design: it finishes in single-digit minutes and
the slow work (the mesh soak, the wasm export, the slow and perf sets) runs
nightly instead. See
[`labs/reports/T162-SYN-8FVFD_CI_SPEED.md`](https://github.com/dhaupin/synmergia/blob/cairn/labs/reports/T162-SYN-8FVFD_CI_SPEED.md)
for the measurements and for what a PR can no longer catch.

The default Godot set is green on current staging. The full `--all` set still
includes environment-only legs (agent driver, full boot, and the web/UI probes)
that can fail outside a complete local checkout. Check
[AGENTS.md](https://github.com/dhaupin/synmergia/blob/main/AGENTS.md) before
treating one of those as your regression.

## Before you open a PR

- Run the narrowest test that covers your change.
- Run the full default set when the change crosses services or data.
- Run `npm run lint` for website changes.
- Run `npm run docs:build` for docs changes.
- Do not weaken an assertion to make a failure disappear. Fix the cause or report the failure.
