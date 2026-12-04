# CI for agent-opened PRs (#198)

## The bug

A PR opened (or a branch pushed) with the repository's own `GITHUB_TOKEN`
starts **no workflow runs**. GitHub suppresses events produced by that token to
prevent recursive runs. So an agent PR shows the checks of every external App
(Cloudflare Pages) and none of the repo's own workflows, and a green tick beside
such a PR means "nothing ran", not "nothing failed".

The triggers were never the problem: `godot-ci.yml` fires correctly on `push`
and `pull_request` for `game/**` and `scripts/**`, which is why `staging` always
has runs and the agent PR branches had zero.

## Why the obvious fixes are not fixes

| Idea | Why it fails |
| --- | --- |
| `workflow_dispatch` | still started by a token, and needs someone to remember to click it |
| `repository_dispatch` from the automation | same token, same suppression |
| `pull_request_target` | same suppression, and checking out untrusted PR code with a write token is a vulnerability, not a fix |
| re-adding `paths` filters | the filters already match; the event never becomes a run |

`schedule` is the one trigger that is not an event from a token, so it is the
only mechanism here that cannot be suppressed.

## What ships

`.github/workflows/pr-gate-watchdog.yml` polls every 30 minutes (and immediately
for a human-opened PR):

1. every open non-draft PR;
2. skip one that touches neither `game/**` nor `scripts/**`;
3. ask whether a run **named `Godot Tests`** exists for that PR's **current head
   SHA** (a run on another commit proves nothing about this one);
4. post one check run, `Godot Tests (a CI run exists for this head)` --
   `failure` when there is no run, `success` when there is;
5. fail the poll itself if anything was flagged, so the Actions list shows it.

It runs no tests (that would duplicate the gate and double the bill), needs no
secret, and never comments. The check is the visibility; a poller that comments
every half hour is noise. Because the same check is re-posted each poll, a red
clears itself as soon as the real run exists, so it cannot outlive the gap it
reported.

## The manual gate it points at

Until a real run exists, the reviewer runs the gate on the PR's own tree --
`scripts/test_select.sh` names the sets for a diff, and
`sh scripts/godot_test_runner.sh` alone is the smoke set -- and says in the PR
body which command was run and what it printed. That sentence is the receipt;
without it the PR is unverified no matter what colour the checks are.

## How this was verified, and what it cannot verify

The step's shell was extracted from the workflow and run against a stubbed `gh`
with three fixtures, because the real end-to-end case needs a PR opened by a
token inside Actions:

- a gated PR with no run -> one `failure` check + `::error` + job exit 1;
- a gated PR with a run -> `success` check, no error (the clearing control);
- a docs-only PR -> skipped;
- a head with only a `Godot Timings` run -> still `failure` (a run of some other
  workflow does not satisfy the gate).

The YAML parses and the step's bash passes `bash -n`. What only a real PR can
prove: that `checks: write` on `GITHUB_TOKEN` is accepted for this repository,
and that the first scheduled poll after this lands flags an actually-unverified
PR rather than finding every PR gated.
