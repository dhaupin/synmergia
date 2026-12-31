# T151-SYN-16B6T -- Net scale round 10: production shard memory cut, 50 ms shard tick budget, 30-minute soak

Task key: T151-SYN-16B6T. Branch: `freebuff/t151-syn-16b6t-scale-round10`
(off `cairn` at `5291af43`, merged forward with `cairn` at `733d6bc9` and then `b9927770`). PR: #466.

## Result in one paragraph

**The production shard memory gap is closed.** The full production `game/`
project booted 114 autoloads and 902 resources (286,904 KB RSS local) even
though the mesh shard path only needs the five transport autoloads
(`GameLog`, `CoordinatorService`, `GameConfig`, `AppFirewall`,
`NetworkManager`). New `scripts/mesh_prod_shard_project.sh` stages a
production shard boot profile from the real `game/` tree with an
`override.cfg` that keeps those five autoloads real and replaces the other
109 with inert stubs (the five NetworkManager hook stubs plus
`srv/scale_shard/stub_noop.gd`). Staged boot is **150,220 KB RSS, 29.3 MB
static, 35 resources** (full production: 286,904 KB / 100.5 MB / 902
resources). Local production 6 x 100 60 s now costs **1,207,860 KB (1.15 GB)
/ 1.966 MB per client** vs slim 1,188,752 KB / 1.935 MB (shards average
150,837 vs 147,692 KB, **+3.1 MB/shard**; round 9 was +139.3 MB/shard,
3.37 MB/client). Production 10 x 100 60 s costs **1,825,992 KB (1.74 GB) /
1.783 MB per client** vs slim 1,794,672 KB / 1.753 MB (+3.1 MB/shard), with
0 drops and 0 join refusals. **Shard tick work is now capped at 50 ms.**
Both `mesh_shard.gd` and `mesh_packed_shard.gd` use the shared
`game/core/mesh/shard_tick_budget.gd` helper and a bounded
`TcpShardBus.poll(topic, budget_us)`: broadcast slices, routed messages and
route emission stop at the 50 ms deadline and carry to the next tick in FIFO
order. The deterministic probe
(`scripts/mesh_tick_budget_test.sh`) passes 9/9: 600 ordered updates, 100
peers and 150 emitted routes drain to the same entities, peer views, ordered
route sequence and digest
(`d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`) with
and without a 500 ms injected stall, max tick work 49.5 / 49.6 ms, 0 pending
at exit. Real hard-stall rungs pass with 0 drops, 0 join failures and 0 ticks
over 50 ms in every recovery window (10 x 100 has 0/4,054 all-tick over;
packed 20 x 30 has one freeze-tick over, max 508.944 ms, reported). The
30-minute 10 x 100 soak result is in section 4 below. **CI:** on code commit
`3e3d5b54` (run 52775835199, job 163351995932) the `mesh soak (6x100 + wide)`
job passed in 3 min 48 s with the probe and all eight rungs, including the
new staged production 6 x 100 rung; final PR head checks are re-run after
the docs commit. 50 x 100 = 5,000 clients was NOT run and is NOT claimed. The
real-internet test stays PENDING
([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Production shard memory gap: what the mesh does not need

### Boot profile measurements (local, headless, empty shard boot)

| Boot profile | RSS | Static | Resources | Autoloads | Notes |
|---|---:|---:|---:|---:|---|
| Full production `game/` | 286,904 KB | 100.5 MB | 902 | 114 | Round 9 production shard cost |
| Staged production shard (`mesh_prod_shard_project.sh`) | **150,220 KB** | **29.3 MB** | **35** | 114 (5 real, 109 stubs) | Same `project.godot`, `override.cfg` trims autoloads |
| Slim `srv/scale_shard` | 146,900 KB | 27.5 MB | 28 | 10 | Minimal harness project, six inert stubs |

Profiling isolated the load: keeping the five real transport autoloads plus
stub nodes for the other 109 boots at about 150.1 MB, close to the slim
floor. Adding any one heavy game autoload raises the boot by about 43-46 MB
because they share a preload graph: core + real `ChatService` 196,460 KB,
core + real `DataService` 196,928 KB, core + real `TickService` 193,444 KB,
core + `ChatService` + `DataService` 197,740 KB, full 286,904 KB.
`DataService` alone boots its data categories (about 140 resources); the
production `TickService` runs its timer/diff/persistence work; the other
gameplay, UI, audio and client services are not used by the shard transport
path. Switching renderer to `gl_compatibility` plus low-processor mode
measured 150,176 KB and did not close the gap.

### Fix: optional shard boot profile for the real production tree

`scripts/mesh_prod_shard_project.sh <outdir>` creates a staging project that
symlinks the real `game/` tree (including `.godot`), copies the production
`project.godot`, and writes `override.cfg`:

- Real production autoloads: `GameLog`, `CoordinatorService`, `GameConfig`,
  `AppFirewall`, `NetworkManager`. The shard runs the real production
  `NetworkManager`, `TcpShardBus`, scoped broadcast, firewall and config.
- Hook stubs (names `NetworkManager` references; same minimal stubs as slim):
  `ChatService`, `InputManager`, `InteractionLayer`, `LoginService`,
  `TickService`.
- Every other autoload: inert `srv/scale_shard/stub_noop.gd` Node.
- `MESH_PROD_KEEP_TICK=1` restores the real `TickService` diagnostics only.

The production `game/project.godot` and client boot are unchanged. This makes
the unused autoloads optional in shard mode; it is not a lazy loader inside
the full client. A shard that later needs another real service must add it
to the keep list or make that service lazy. Local staged smoke: 2 x 10, 5 s,
CHURN=1 PASS, 100/100 routed, 0 drops, 0 guest failures, 0 engine noise,
shard RSS 150,648 / 150,688 KB, boot 150,220 KB.

### Production 6 x 100 and 10 x 100 (local 2 cores / 3.9 GiB, 60 s, CHURN=1)

All four runs used the slim coordinator and guest; only the shard project
changed (`artifacts/lookover/r10_prod_project` vs `srv/scale_shard`).
Production rows use the staged production profile.

| Metric (60 s, CHURN=1) | Production 6 x 100 | Slim 6 x 100 | Production 10 x 100 | Slim 10 x 100 |
|---|---:|---:|---:|---:|
| Routed / dropped | 36,005 / **0** | 35,835 / **0** | 60,015 / **0** | 60,025 / **0** |
| Guest joins / refusals | 6,588 / **0** | 6,528 / **0** | 10,735 / **0** | 10,645 / **0** |
| Coordinator route p99 / max (over) | 7.051 / 24.834 ms (0/1,183) | 12.123 / 62.701 (1/1,116) | 9.642 / 21.802 (0/1,199) | 11.777 / 86.806 (1/1,184) |
| Coordinator all-tick p99 / max (over) | 7.003 / 24.834 (0/1,291) | 11.839 / 62.701 (1/1,297) | 9.490 / 21.802 (0/1,321) | 11.505 / 86.806 (1/1,319) |
| Worst shard tick p99 / max (over) | 13.759 / 37.689 ms (0/7,512) | 31.215 / 193.287 (31/7,478) | 22.404 / 96.605 (6/12,529) | 31.349 / 127.658 (26/12,514) |
| Shard process RSS avg | 150,837 KB | 147,692 KB | 150,853 KB | 147,707 KB |
| Total RSS / per client | **1,207,860 KB / 1.966 MB** | 1,188,752 KB / 1.935 MB | **1,825,992 KB / 1.783 MB** | 1,794,672 KB / 1.753 MB |
| RSS drift (total) | +0.2 MB (+0.01%) | +0.1 MB (+0.01%) | +0.6 MB (+0.03%) | +0.5 MB (+0.03%) |

Production now costs only +3,185 KB/shard (+3.1 MB) at 6 x 100 and +3,132
KB/shard (+3.1 MB) at 10 x 100, +0.031 / +0.030 MB per client (+1.6% /
+1.7%). Round 9 production 6 x 100 was 2,023,480 KB / 3.37 MB per client;
the staged profile cuts **815,620 KB (-0.78 GB) and -1.40 MB/client
(-41.7%)** vs that full-boot row. Traffic, refusals, engine noise and RSS
drift are clean in all four runs; all summaries pass. Wall shard ticks above
50 ms are reported honestly (6/12,529 in production 10 x 100, max 96.605 ms;
host scheduling pauses landed inside ticks; the code budget did not drop or
lose work, pending ends stay 0). A draft harness gate that required zero
wall-clock shard overruns on local 2-core runs was removed because host
pauses made it flaky; the final gate keeps the round 9 shard p99 gate plus
the new budget/pending checks. Production 6 x 100 v2 had 0/7,512 wall
over ticks.

## 2. Hard 50 ms per-shard-tick work budget with carry

### What changed

- `game/core/mesh/shard_tick_budget.gd` (new, shared by both shard scripts
  and the probe): 50,000 us default budget, 1 ms epilogue reserve,
  monotonic clock abstraction, deferred-tick counter, and FIFO carry queues
  for routed messages and route emission.
- `game/tests/support/mesh_shard.gd` and `mesh_packed_shard.gd`: accept
  `--tick_budget_us` (default 50000, clamped 1000..50000, env fallback).
  Each tick checks the deadline before the broadcast bundle, caps the
  broadcast slice by the remaining budget, leaves the existing
  `slice_state` cursor intact when the deadline is hit, queues polled routed
  messages and drains them under budget, and leaves unbuilt route credit for
  the next tick. A tick that hits the budget marks deferred; work is never
  dropped or reordered. New result fields: `tick_budget_us`,
  `tick_budget_deferred_ticks`, `tick_pending_routed_max`,
  `tick_pending_routed_end`, `tick_pending_emit_end`,
  `tick_bus_rx_deferred_max`.
- `game/core/mesh/tcp_shard_bus.gd`: `poll(topic, budget_us=0)` optional
  budget. With a budget the receive/line parser stops at the deadline after
  progress, at a line boundary, keeps unparsed bytes in `_rx_buf` for the
  next poll and exposes deferred-byte debug fields. Default 0 preserves the
  old unbounded behavior for the coordinator and other callers.
- `scripts/mesh_scale_harness.sh`: passes `TICK_BUDGET_US` (default 50000,
  validated 1000..50000) to flat and packed shards, gates the reported
  budget and 0 pending routed/emit at exit, and prints deferred ticks,
  pending max, and deferred bus bytes. `scripts/mesh_soak_summary.py` prints
  and gates the same telemetry on summarized rungs. `scripts/mesh_soak_ci.sh`
  runs the probe before the eight live rungs.

### World-state correctness proof (same final state with and without a stall)

`scripts/mesh_tick_budget_test.sh` runs
`game/tests/support/mesh_tick_budget_probe.gd` under `srv/scale_shard`. The
probe drives a fixed order-sensitive simulated shard world through the same
`shard_tick_budget.gd` carry queues used by the shard scripts: 100 entities,
600 ordered inbound updates, 150 ordered route emissions, final broadcast to
100 peers, virtual clock. Baseline run has no stall; stalled run injects a
500 ms external clock gap while work is pending and continues in 50 ms
chunks. Result: **9 passed / 0 failed**:

- baseline / stalled: 12 ticks, 11 deferred ticks each, max tick work
  49,500 / 49,600 us, pending routed max 300 / 320, stall 500,000 us.
- all carry queues drained: pending routed/emit 0/0 in both runs.
- final world entities identical; final broadcast peer state identical;
  ordered emitted route sequence identical (150 routes).
- `FINAL STATE SAME digest=d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`.

### Real hard-stall rungs (local, 18 s, CHURN=1, 3 x 500 ms freezes)

| Metric | 10 x 100 unpacked (freeze shards 2,3) | 20 x 30 packed 5/proc (freeze indexes 2,7 = 10 logical shards) |
|---|---:|---:|
| Routed / dropped | 17,655 / **0** | 10,332 / **0** |
| Guest joins / refusals | 3,522 / **0** | 2,204 / **0** |
| Coordinator gap / stalls | 551,663 us / 3 | 547,558 us / 3 |
| Coordinator recovery windows | 3/3 complete, worst max 43.678 ms, **0 over** | 3/3 complete, worst max 19.754 ms, **0 over** |
| Coordinator post-stall p99 / max / over | 18.208 / 43.678 ms / **0** | 9.122 / 19.754 ms / **0** |
| Target shard recovery windows | 2 stalled shards, 3/3 each, worst max 21.450 ms, **0 over** | 10 logical shards, 3/3 each, worst max 19.285 ms, **0 over** |
| All shard tick p99 / max / over | 23.597 / 49.044 ms / **0/4,054** | 13.647 / 508.944 ms / **1/7,931** (freeze tick shard_5) |
| Budget-deferred ticks / pending at exit | 0 / 0 | 1 / 0 |
| Total RSS / per client | 1,793,584 KB / 1.752 MB | 897,400 KB / 1.461 MB |
| Route tick p99 / max (over) | 18.208 / 43.678 ms (0/329) | 9.981 / 19.754 ms (0/331) |

The packed freeze tick that landed inside a tick measures 508.944 ms because
SIGSTOP outside the process cannot be preempted; every 20-tick recovery
window and every post-stall tick stays under 50 ms. Unpacked 10 x 100 had 0
wall ticks over 50 ms across all 4,054 shard ticks.

## 3. Final capacity table (all local round 10 measured rungs)

Event rate is the configured aggregate event rate (shards x events/s per
shard). Route tick p99 is the coordinator route-tick p99; shard tick p99 is
the worst per-shard p99. RSS is coordinator + deduped shard process RSS +
guests; MB per client is total RSS / clients. Local 2 cores / 3.9 GiB.

| Rung | Clients | Event rate | Route tick p99 | Shard tick p99 | Drops | Join refusals | RSS | MB per client |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Production shard 6 x 100 (60 s) | 600 | 600/s | 7.051 ms | 13.759 ms | 0 | 0 / 6,588 | 1,207,860 KB (1.15 GB) | **1.966 MB** |
| Slim shard 6 x 100 (60 s) | 600 | 600/s | 12.123 ms | 31.215 ms | 0 | 0 / 6,528 | 1,188,752 KB (1.13 GB) | 1.935 MB |
| Production shard 10 x 100 (60 s) | 1,000 | 1,000/s | 9.642 ms | 22.404 ms | 0 | 0 / 10,735 | 1,825,992 KB (1.74 GB) | **1.783 MB** |
| Slim shard 10 x 100 (60 s) | 1,000 | 1,000/s | 11.777 ms | 31.349 ms | 0 | 0 / 10,645 | 1,794,672 KB (1.71 GB) | 1.753 MB |
| Packed 10 x 60, 5/proc (12 s) | 600 | 600/s | 6.666 ms | 10.657 ms | 0 | 0 / 1,593 | 606,016 KB (0.58 GB) | **0.986 MB** |
| Packed 20 x 30, 5/proc (12 s) | 600 | 600/s | 8.734 ms | 11.232 ms | 0 | 0 / 1,576 | 897,288 KB (0.86 GB) | **1.460 MB** |
| Slim shard 10 x 100 (12 s) | 1,000 | 1,000/s | 14.854 ms | 23.530 ms | 0 | 0 / 2,436 | 1,793,204 KB (1.71 GB) | 1.751 MB |
| Hard stall 10 x 100, 3 x 500 ms (18 s) | 1,000 | 1,000/s | 18.208 ms | 23.597 ms | 0 | 0 / 3,522 | 1,793,584 KB (1.71 GB) | 1.752 MB |
| Packed 20 x 30 hard stall, 3 x 500 ms (18 s) | 600 | 600/s | 9.981 ms | 13.647 ms | 0 | 0 / 2,204 | 897,400 KB (0.86 GB) | 1.461 MB |
| 10 x 100 churn soak (30 min) | 1,000 | 1,000/s | 11.170 ms | 25.027 ms | 0 | 0 / 308,658 | 1,825,432 KB (1.74 GB) | **1.783 MB** |

## 4. 30-minute 10 x 100 churn soak with the tick budget

Unpacked 10 x 100 (1,000 clients / 1,000 aggregate events/s, CHURN=1,
`SECONDS=1800`, local 2 cores / 3.9 GiB) ran wall **1,808 s (30 min 8 s)**:
1,799,710 emitted / routed / **0 dropped** / 0 publish failures; by_player
828,030 / by_shard 971,680 / roster_messages 617,364 / batch_max 540; all
1,799,710 foreign-source; guest joins 308,658 / leaves 308,682 / **0
failures** (0.000% refusal); shard joins/leaves 308,682/308,682; roster
adds/removes 308,682/308,682; roster peak 1,000; shards_seen 10; final
registered 0; guest join p50 165 / p99 624 / max 1,852 ms, close p99 174 ms /
0 close timeouts; engine noise 0.

**Strict 0-over coordinator gate FAILED.** Coordinator 36,113 ticks: p50
2.967 / p99 11.127 / **max 63.104 ms**, **1/36,113 all ticks over 50 ms**;
route 35,670 ticks: p50 2.983 / p99 11.170 / max 63.104 ms, **1/35,670 over**.
Harness and soak summary both exit FAIL with exactly 2 failed checks
(coordinator route-tick 0-over and all-tick 0-over); all other checks pass.
The single over tick 26094 (63.104 ms) spent 11.675 ms ingest (11.569 ms
parse for 26 lines / 19,734 bytes), 19.334 ms poll (1 line / 225 bytes),
0.737 ms route, 7.911 ms publish (87 batch / 75 routed / 0 dropped), with the
rest between phases; coordinator phase maxima are ingest 27.318 ms, poll
19.334 ms, route 33.141 ms, publish 41.128 ms, tick gap max 89.297 ms. The
small-batch stalled phases are consistent with host scheduling pauses on 2
cores, not load-proportional work. Against round 9, coordinator over ticks
fell from 23/36,112 to **1/36,113** and max from 136.244 to 63.104 ms;
strict 0-over is still NOT met.

**Shard tick budget telemetry.** Shards 360,474 ticks: p50_max 8.514 /
p99_max 25.027 / **max 163.802 ms**, 442/360,474 wall ticks over 50 ms
(round 9: 2,420/358,021, max 561.980 ms); the p99 gate passed at 25.027 ms.
397 ticks hit the 50 ms budget and carried work; pending routed max 35,
pending routed/emit at exit 0/0, bus deferred bytes max 4,195; broadcast
slice deferred 267,094 ticks / 99 peers max / 11,168,729 peer deferrals /
8,552,392 processed. All 442 over-50 wall ticks are reported; 364 of those
also hit the budget (work carried), 78 did not because a host pause landed
between deadline checks inside a phase. Top shard tick 26454 (163.802 ms)
shows poll 150.298 ms with broadcast 12.829 ms, visited 2, deferred 59;
tick 26460 shows bundle 125.529 ms with visited 0; pauses, not backlog work
(pending ends 0, max queue 35).

**RSS drift (summary t>=30 s).** Coordinator 146,908 -> 149,016 KB **+2.1 MB
(+1.43%)**; shards 1,476,152 -> 1,484,928 KB **+8.8 MB (+0.59%)** (max
process 148,580); guests 170,272 -> 191,488 KB **+21.2 MB (+12.46%)**; total
1,793,332 -> 1,825,392 KB **+32.1 MB (+1.79%)**; all four drift checks PASS
(32/64/32/64 MB). Final harness sample 1,825,432 KB (1.74 GB) / **1.783 MB
per client**; broker 1,295,754 published / 1,295,889 delivered / CPU
127,376 ms / RSS 17,508 KB. The soak does not meet strict 0-over wall ticks;
routing, refusals, noise, drift, budget and pending checks all pass.

## 5. CI and final head

- On code commit `3e3d5b54` (PR merge head `b631a804`), run 52775835199,
  job 163351995932 (`mesh soak (6x100 + wide)`) passed in 3 min 48 s. It
  ran the tick-budget world-state probe first, then all eight rungs: 60 s
  6 x 100, 250 ms stall 6 x 100, packed 10 x 60, packed 20 x 30, hard stall
  10 x 100, hard stall packed 20 x 30, 12 s 10 x 100, and the new production
  profile 6 x 100 12 s with RSS summary. Log ended
  `[ci-soak] all requested mesh rungs PASS`.
- Final PR head checks are the merge gate; all checks passed before merge (see the final task message for the conclusion set).

## 6. Honest limits and evidence

- **Memory scope:** production client boot is unchanged (still 114 autoloads
  and 287 MB RSS); the fix is an optional staged shard boot profile using the
  real five transport autoloads from `game/`. Packed and slim rows use
  `srv/scale_shard`; packed production-profile shards were not run.
  Production runs use the slim coordinator and guest with only the shard
  project changed; full production coordinator/guest were not tested.
- **Wall ticks vs work budget:** the budget stops new work and carries it at
  the 50 ms deadline; an external OS/hypervisor pause inside a tick can still
  make measured wall time exceed 50 ms. The deterministic probe bounds work
  at 49.5/49.6 ms; real runs report every over-50 wall tick and max honestly.
  The 30-minute soak result in section 4 says plainly whether the strict
  coordinator 0-over gate held. SIGSTOP freeze ticks (packed 20 x 30
  508.944 ms) cannot be interrupted inside the process; recovery windows are
  the burst gate.
- **Scale:** 50 x 100 = 5,000 real clients was NOT run and is NOT claimed.
  Hard stalls are 3 x 500 ms local + CI, not real hypervisor pauses or more
  than two frozen shard processes.
- **Real-internet item 4 remains PENDING / NOT MEASURED / NOT CLAIMED**; it
  needs a second runner with a public IPv4. Receipt:
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
  No version bump or publish.

### Reproduce

```sh
# deterministic world-state proof (same state with and without a 500 ms stall)
sh scripts/mesh_tick_budget_test.sh

# production shard boot profile (real transport autoloads, 109 stubs)
sh scripts/mesh_prod_shard_project.sh artifacts/lookover/r10_prod_project

# production 6 x 100 and 10 x 100 (60 s, CHURN=1)
TMPDIR=$PWD/artifacts/lookover/r10_prod_6x100_60s_v2 KEEP_LOGS=1 \
  SHARDS=6 CLIENTS_PER_SHARD=100 EVENTS_PER_SEC=100 SECONDS=60 CHURN=1 \
  SHARD_PROJECT=$PWD/artifacts/lookover/r10_prod_project \
  SHARD_SCRIPT=$PWD/game/tests/support/mesh_shard.gd \
  COORD_PROJECT=$PWD/srv/scale_shard \
  COORD_SCRIPT=$PWD/game/tests/support/mesh_coordinator.gd \
  sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir artifacts/lookover/r10_prod_6x100_60s_v2

# 30-minute 10 x 100 churn soak with the 50 ms tick budget
TMPDIR=$PWD/artifacts/lookover/r10_soak_10x100_30m KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=1800 \
  EVENTS_PER_SEC=100 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir artifacts/lookover/r10_soak_10x100_30m
```

Raw logs are kept under `artifacts/lookover/` (not committed): local
`r10_prod_6x100_60s_v2/`, `r10_prod_10x100_60s_v2/`, `r10_slim_*`,
`r10_packed_*`, `r10_hard_*`, `r10_soak_10x100_30m/`; earlier production
runs `r10_prod_6x100_60s/` and `r10_prod_10x100_60s/` are the same code
before the draft wall-gate removal. New code:
`game/core/mesh/shard_tick_budget.gd`,
`game/core/mesh/tcp_shard_bus.gd` (budgeted poll),
`game/tests/support/mesh_shard.gd`, `mesh_packed_shard.gd`,
`mesh_tick_budget_probe.gd`, `scripts/mesh_prod_shard_project.sh`,
`scripts/mesh_tick_budget_test.sh`, `srv/scale_shard/stub_noop.gd`,
`scripts/mesh_scale_harness.sh`, `scripts/mesh_soak_summary.py`,
`scripts/mesh_soak_ci.sh`, `.github/workflows/godot-ci.yml`.
