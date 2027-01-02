## T0G32F-SYN-SXYAR -- a fast run's wall is its slowest group; split the narrow tier at 50

**What was asked.** CI went from ~20 min (#573) to ~6 min (#592) and the owner
asked where the rest is. Three places were named: the fast tier's group size,
the web PCK export job, and the per-group setup cost. This round measures all
three on real runs and moves the one that is a wall.

**The law.** The groups run in PARALLEL, so a run's wall is
`plan + max(slowest group, soak) + gate` -- NOT the sum of the groups. A group
is `setup + tests`, and only the tests scale with the split.

### 1. Group size: 50 a group in the narrow tier (the change)

| run | event | PER_GROUP | groups | wall | slowest group |
|---|---|---|---|---|---|
| 53260518419 (#584) | PR, fast union, 393 tests | 100 | 4 | **416 s (6:56)** | g2 381 s |
| 53261337647 | dispatch, same 8 sets, BEFORE | 100 | 4 | 376 s (6:16) | g2 346 s |
| 53262079829 | dispatch, same 8 sets, AFTER | 50 | 8 | **318 s (5:18)** | g6 202 s |

- Group durations, BEFORE dispatch: 246 / 288 / 323 / 346 s.
- Group durations, AFTER dispatch: 119 / 127 / 133 / 150 / 168 / 187 / 194 / 202 s.
- The matrix stopped being the wall: in the AFTER dispatch the **mesh soak**
  (292 s, owed on a dispatch because there is no diff to narrow it) is the
  critical path, and the slowest group finishes 90 s earlier.
- On a real PR the soak is a step gate that is not owed for a diff that cannot
  move the shard mesh: in #584's run it took 8 s, and in the AFTER dispatch it
  ended 96 s after the slowest group. So a real PR's wall after the split is
  `plan ~20 s + slowest group ~200 s + gate ~5 s` = about **4 min**, down from
  6:56 -- the soak overhang is the only part of the 318 s a PR does not pay.
- WHY THERE IS NO "AFTER" PR RUN IN THIS TABLE. A PR opened with this sandbox's
  token raises NO workflow run (the GITHUB_TOKEN suppression AGENTS.md records
  for #178/#179), so a throwaway PR built to reproduce #584's shape produced no
  Godot Tests run at all and was closed unmerged. The dispatch pair is the
  receipt: identical tree, identical 8 sets, identical event, one line
  different. The next game-touching PR confirms the ~4 min on the PR path.

The two dispatches are the apples-to-apples pair: same tree, same 8 sets, same
event, and the ONLY difference is the one-line split -- so the -58 s (and the
-179 s on the slowest group) is the change, not variance.

### 2. Setup share of a group: 35 s of 381 s (9%)

From run 53260518419's slowest group (g2, 98 tests), step timings:

| step | seconds |
|---|---|
| checkout | 5 |
| install runtime libs | 9 |
| restore Godot binary cache | 2 |
| restore import cache + tracked sidecars | 3 |
| warm the class cache | 15 |
| **setup total** | **35** |
| run the group (98 tests) | 338 (3.45 s/test) |
| cache save (post) | 6 |

So setup is 9% of a group and the tests are 91%. The win is NOT in setup: it
is in how many tests one group carries. A cache MISS adds the Godot download
and a cold import (~60-90 s) to every group, which is why the split stops at 8:
each extra group pays the 35 s again, and 8 x 35 s = 4.7 min of runner time
buys 90 s of wall.

### 3. The web PCK export job (~2.4 min): noted, not touched

`Web PCK & Validation CI` is NOT unfiltered: it triggers on `game/**`,
`web/**`, `functions/**`, the shell gates and its own workflow file. A docs- or
CI-only PR does not run it. What it does do is build and validate the whole web
pack on every `game/**` PR -- 145 s measured (run 53260518409, 06:31:17 ->
06:33:42) -- and that is arguably correct, because a `game/**` change IS a
change to the shipped client.

It is also not on the wall today: it runs in parallel with the Godot matrix and
145 s < 200 s. The lever, if the UX/web lane wants it, is to run the export only
where it is uploaded (a push to main/staging) and keep the shell/engine checks
on a PR. Owning lane: UX/web. Left alone here.

### What changed

- `.github/workflows/godot-ci.yml`: `PER_GROUP_FAST=50`, `PER_GROUP_FULL=100`,
  chosen by `mode` after the tier decision. The promote keeps 100 (it is
  capped at `MAX_GROUPS` and runs the whole tree anyway); a dispatch uses the
  narrow value, so a manual run of a named selection splits the same way a PR
  does.
- `scripts/testtiers.conf`: the rungs comment now carries the measured
  3.4 s/test and 35 s setup, and says the wall is the slowest group.

### Receipts

- BEFORE, real PR: run 53260518419 -- 416 s, 4 groups of 98.
- BEFORE/AFTER dispatches: 53261337647 (376 s) vs 53262079829 (318 s).
- Setup share: job 53260518419's `godot (g2)` step table (35 s setup, 338 s tests).
- Web job: run 53260518409's `Validate & Export Web PCK` -- 145 s.
