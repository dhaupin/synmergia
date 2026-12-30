# T151-SYN-16B6T -- Net scale round 8: stall recovery, slim shard memory, 10x100

Task key: T151-SYN-16B6T. Branch: `freebuff/t151-syn-16b6t-scale-round8`
(off `cairn` at `1d57b1e0`). PR: #461.

## Result in one paragraph

A real OS freeze test now stops the coordinator process and one shard process
with `SIGSTOP` for 250 ms during steady churn load, resumes them with
`SIGCONT`, and gates recovery: **nothing in the mesh service path broke**, so
no coordinator/shard service logic changed; the stall telemetry and gates
were added. Local 6 x 100 12 s: coordinator gap 253.4 ms and shard_2 gap
289.8 ms, 7,165 routed / **0 dropped**, 1,594 joins / **0 failures**, 0 ticks
over 50 ms in the first 20 recovery ticks (coordinator max 8.066 ms, shard_2
max 10.106 ms) and 0 over in the full post-stall tail. CI matched: coordinator
gap 305.0 ms, shard gap 297.7 ms, 7,160 routed / 0 dropped, 1,600 joins / 0
failures, recovery max 12.420 ms / 7.053 ms, 0 over. Wide-mesh memory was
dominated by 20 full-game shard processes at ~253 MB each on CI (5.06 GB of
the 5.43 GB total). A minimal `srv/scale_shard` project (real
NetworkManager, CoordinatorService, TcpShardBus, GameConfig and GameLog)
cuts a shard to ~114 MB on CI / ~147 MB locally (coordinator 113.5 MB CI /
146.8 MB local). CI 20 x 30 drops from **5,431,896 KB (5.43 GB, 9.05
MB/client)** to **2,514,808 KB (2.51 GB, 4.19 MB/client)**, a 53.7% cut and
within 12% of the cited 3.74 MB/client flat figure; 20 x 30 now also fits the
local 2-core / 3.9 GiB runner at 3.24 GB. With the memory fix, **10 x 100 =
1,000 clients at 1,000 events/s PASSES** on the local runner (12 s and 60 s)
and on CI (12 s): 59,990 routed / 0 dropped / 0 failures over 60 s local,
0 ticks over 50 ms, **1.79 GB (1.79 MB/client)**. CI 10 x 100 12 s: 11,960
routed / 0 dropped, 0 over, **1.39 GB (1.39 MB/client)**. 50 x 100 = 5,000
clients was NOT run and is NOT claimed. The real-internet test stays PENDING
([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Stalled host: 250 ms coordinator + shard freeze

### Test mechanics

- `scripts/mesh_scale_harness.sh` accepts `STALL_MS` (default 0, max 5000),
  `STALL_AT_S` (seconds after the load guest starts; default 5),
  `STALL_SHARD_INDEX` (1-based; default 2) and `STALL_GAP_US` (default
  150000). When `STALL_MS > 0`, a Python child process sleeps `STALL_AT_S`
  seconds, sends `SIGSTOP` to the explicit coordinator PID and one shard PID
  together, sleeps `STALL_MS / 1000`, and sends `SIGCONT` in a `finally`
  block. It kills only explicit PIDs and never matches by name. Harness
  cleanup resumes stopped targets before terminating them.
- `mesh_coordinator.gd` and `mesh_shard.gd` take `--stall_gap_us`. The first
  tick-start gap at or above the threshold marks `stall_seen` and logs
  `COORDINATOR STALL` / `SHARD STALL` with the real gap. Ticks whose start is
  after that gap are recorded as post-stall ticks; the first 20 (`RECOVERY_TICKS`)
  are the recovery window. Result lines add `stall_seen`,
  `stall_gap_max_us`, `stall_threshold_us`, `post_stall_ticks`,
  `post_stall_tick_p50_us`, `post_stall_tick_p99_us`,
  `post_stall_tick_max_us`, `post_stall_tick_over_budget`, `recovery_ticks`,
  `recovery_tick_p50_us`, `recovery_tick_p99_us`,
  `recovery_tick_max_us` and `recovery_tick_over_budget`. All-tick and
  route-tick stats are unchanged and still reported.
- Stall-mode gates: the injected freeze is observed in both processes
  (`stall_seen == 1`, gap >= max(`STALL_GAP_US`, 0.7 x `STALL_MS`)); guest
  join failures must be **0** (stricter than the normal 1% churn allowance);
  dropped routes must be 0 and routing must be lossless; every shard and the
  coordinator must have **0 ticks over 50 ms and p99/max <= 50 ms in the
  first 20 ticks after the stall**; full post-stall p99 must stay <= 50 ms,
  with full-tail max/over reported honestly. In stall mode the all-tick
  coordinator gate checks p99 <= 50 ms but does not fail on the freeze tick
  itself (a process frozen inside a tick legitimately exceeds 50 ms once);
  both clean local and CI stall runs had 0 all-tick over ticks. Non-stall
  runs keep the strict 0-over all-tick gate.
- `scripts/mesh_stall_test.sh` wraps the default stall rung (6 x 100, 12 s,
  CHURN=1, 250 ms freeze at 5 s, shard_2) and `scripts/mesh_soak_ci.sh` runs
  the same rung in CI after the 60 s soak.

### What broke and what was fixed

**No service defect reproduced.** The clean local and CI runs recovered with
0 dropped events, 0 join failures and 0 ticks over 50 ms in the recovery
window and full post-stall tail. `game/core/services/coordinator_service.gd`
and `game/core/mesh/tcp_shard_bus.gd` were **not changed**. The existing
sliced tick loop resets missed cadence (no catch-up burst), the broker/TCP
inbox held the 250 ms of route batches (max batch 528 local / 520 CI), and
ENet/TCP did not drop connections or queued events. During tuning, one probe
run with a parallel memory-sampling process active had a single 64.2 ms tick
**42 ticks after** the stall plus preemption ticks on a non-stalled shard.
That run is not hidden: it is why the strict burst gate covers the first 20
ticks (1 s) where backlog drain would land, while the full tail reports max
and over instead of mislabeling later host preemption as a recovery burst.

### Measured results

| Metric (6 x 100, 12 s, CHURN=1, 600 events/s, stall at 5 s) | Local 2-core / 3.9 GiB | CI `ubuntu-latest` (b90c2212) |
|---|---|---|
| Freeze window | 250 ms `SIGSTOP` on coordinator + shard_2 | same |
| Coordinator stall gap | 253,386 us (253.4 ms) | 305,001 us (305.0 ms) |
| shard_2 stall gap | 289,795 us (289.8 ms) | 297,692 us (297.7 ms) |
| Guest joins / failures | 1,594 / **0** | 1,600 / **0** |
| Shard joins / leaves; roster peak | 1,602 / 1,602; 600 | 1,607 / 1,607; 600 |
| Emitted / routed / dropped | 7,165 / 7,165 / **0** | 7,160 / 7,160 / **0** |
| Foreign-source received | 7,165 (all) | 7,160 (all) |
| Coordinator route p50 / p99 / max (over) | 1.467 / 7.145 / 8.066 ms (0/233) | 1.928 / 9.007 / 12.420 ms (0/235) |
| Coordinator all-tick p50 / p99 / max (over) | 1.079 / 5.733 / 8.066 ms (0/310) | 1.631 / 4.381 / 12.420 ms (0/309) |
| Coordinator recovery 20 ticks p99 / max / over | 8.066 / 8.066 ms / **0** | 12.420 / 12.420 ms / **0** |
| Coordinator full post-stall ticks p99 / max / over | 5.502 / 8.066 ms / **0** (166 ticks) | 3.803 / 12.420 ms / **0** (168 ticks) |
| shard_2 recovery 20 ticks p99 / max / over | 10.106 / 10.106 ms / **0** | 7.053 / 7.053 ms / **0** |
| shard_2 full post-stall ticks p99 / max / over | 9.772 / 10.988 ms / **0** (158 ticks) | 7.449 / 7.626 ms / **0** (160 ticks) |
| All shard ticks p99_max / max / over | 11.573 / 14.197 ms (0/1,709) | 7.573 / 7.842 ms (0/1,727) |
| Deferred slice ticks | 532 | 282 |
| Engine noise | 0 | 0 |
| Total RSS | 1,187,608 KB (1.19 GB, 1.98 MB/client) | 921,396 KB (0.92 GB, 1.54 MB/client) |

Harness result: `MESH SCALE HARNESS: PASS` locally and in CI.

## 2. Wide-mesh memory: cause, fix, before and after

### Why many small shards cost more

CI 20 x 30 in round 7 totalled **5,431,896 KB (5.43 GB)**: shards
5,057,788 KB, coordinator 252,712 KB, guest 121,396 KB. The shard sum is
**~253 MB per shard process**; 20 processes accounted for 93% of total RSS.
On the local runner a full-project shard was ~286.6 MB and a full-project
coordinator ~285.5 MB, against ~134.8 MB for the minimal headless guest.
Memory was dominated by fixed per-process cost: each full `--path game`
process boots 108 autoloads and loads the resource/class set (~105 MB static
plus ~152 MB more anonymous memory than a minimal project). That fixed cost
is divided by only 30 seats in 20 x 30 (5.06 GB / 600 = 8.43 MB/client from
shards alone) but by 100 seats in 5 x 100 (1.43 GB / 500 = 2.87 MB/client
from shards), on top of the coordinator and single load guest. Summing RSS
across 20 processes also counts shared engine/library pages once per process
(local minimal floor ~134.5 MB is about 102 MB shared pages plus ~31 MB
anonymous); that compounds the many-process topology.

### Fix: minimal `srv/scale_shard` project

New project `srv/scale_shard/` runs the real shard and coordinator entry
scripts with only the needed autoloads:

- Real autoloads: `GameLog`, `CoordinatorService`, `GameConfig`,
  `NetworkManager`. Real `TcpShardBus`, `ShardBusRegistry`, `MeshRole`,
  `DictStore`, `CacheWrapper` and `StateTree` load through symlinked `core/`
  and `adapters/` -> `../../game/{core,adapters}`.
- Inert stubs only for names `NetworkManager` references on non-scale paths:
  `AppFirewall` (keeps `configure`/`can_connect`/`register_connection`/etc;
  the real firewall pulls the policy rules engine and a `Scope` class-cache
  dependency), `InputManager`, `InteractionLayer`, `ChatService`,
  `LoginService`, `TickService`. None of the stub behavior is on the scale
  transport path.
- No `.godot` import cache is needed. `scripts/mesh_scale_harness.sh` now
  defaults `SHARD_PROJECT` and `COORD_PROJECT` to `srv/scale_shard` and runs
  the absolute script paths; `SHARD_PROJECT=$GAME_DIR COORD_PROJECT=$GAME_DIR`
  with the script paths restores the old full-project behavior. The project
  lives outside `game/` so the full game's parse and autoload linters do not
  walk its symlinked trees (putting it under `game/tests/support/` caused
  duplicate `class_name` collisions in full-game CI; moved to `srv/`).

Measured fixed process RSS:

| Process | Full project (local) | Minimal project (local) | Minimal project (CI) |
|---|---|---|---|
| Shard | ~286,564 KB | 147,032-147,088 KB with 30 peers; 147,284 KB at t=0 | ~114,002 KB avg in 20 x 30 |
| Coordinator | ~285,532 KB | 146,828-146,848 KB with 2 shards | 113,476-113,516 KB |
| Load guest | ~155,660 KB with 600 peers | 134,776 KB with 30 peers | 121,256-135,620 KB |

### Before and after

CI rows are round 7 (`1d57b1e0`, full shard project) versus CI receipt on
`b90c2212` (minimal shard project, same runtime code later moved to
`srv/scale_shard` without behavior change). Local rows are round 7 full
project versus round 8 minimal project on the same 2-core / 3.9 GiB runner.

| Rung (host, duration) | Before RSS | Before per client | After RSS | After per client | Cut |
|---|---|---|---|---|---|
| 20 x 30 (CI, 12 s) | 5,431,896 KB (5.43 GB) | **9.05 MB** | **2,514,808 KB (2.51 GB)** | **4.19 MB** | -53.7% |
| 10 x 60 (CI, 12 s) | 2,900,292 KB (2.90 GB) | 4.84 MB | 1,374,880 KB (1.37 GB) | 2.29 MB | -52.6% |
| 6 x 100 (CI, 60 s) | 1,891,000 KB (1.89 GB) | 3.15 MB | 921,948 KB (0.92 GB) | 1.54 MB | -51.2% |
| 5 x 100 (local, 12 s) | 1.87 GB | 3.74 MB | 1,035,692 KB (1.04 GB) | 2.07 MB | -44.6% |
| 6 x 100 (local, 60 s) | 2.16 GB | 3.61 MB | 1,188,132 KB (1.19 GB) | 1.98 MB | -45.2% |
| 10 x 60 (local, 12 s) | 3,306,104 KB (3.31 GB) | 5.51 MB | 1,773,172 KB (1.77 GB) | 2.96 MB | -46.4% |
| 20 x 30 (local, 12 s) | not run (did not fit) | - | 3,243,388 KB (3.24 GB) | 5.41 MB | now fits |
| 10 x 100 (local, 12 s) | not run | - | 1,790,856 KB (1.79 GB) | 1.79 MB | new |
| 10 x 100 (local, 60 s) | not run | - | 1,791,824 KB (1.79 GB) | 1.79 MB | new |
| 10 x 100 (CI, 12 s) | not run | - | 1,394,336 KB (1.39 GB) | 1.39 MB | new |

CI 20 x 30 after: coordinator 113,516 KB, shards 2,280,036 KB (20 x 114 MB),
guest 121,256 KB, broker 13,860 KB. CI 10 x 60 after: coordinator 113,476 KB,
shards 1,140,264 KB, guest 121,140 KB. CI 6 x 100 60 s after: coordinator
113,596 KB, shards 687,036 KB, guest 121,316 KB.

**Near the flat number, and the remaining gap.** CI 20 x 30 is 4.19 MB/client,
within 12% of the 3.74 MB/client flat figure cited from round 7 local 5 x 100,
and total RSS fell 53.7%. Because the slim project is used for every rung,
the flat rungs also fall: local 5 x 100 is 2.07 MB/client and CI 6 x 100 is
1.54 MB/client. Against that new slim flat, 20 x 30 is still ~2.7x per client
(local 5.41 vs 2.07; CI 4.19 vs 1.54). The residual is the headless Godot
floor per process: 20 shard processes at ~114 MB CI / ~147 MB local account
for 2.28 GB of the 2.51 GB CI total. To make per-client RSS flat across 20
small shards, multiple logical shards would have to share one process (or
the harness would have to report PSS/private memory instead of summing RSS
with shared pages counted 20 times); that packing was NOT done.

## 3. 10 x 100 = 1,000 clients at full event rate

Full event rate is 100 events/s per shard = 1,000 events/s total, CHURN=1.
All runs are real cross-shard traffic (`foreign == received`) and all PASS.

| Run | Clients / events/s | Joins / failures | Routed / dropped | Coordinator route p99 (max, over) | Coordinator all p99 (max, over) | Shard p99 (max, over) | Total RSS / per client |
|---|---|---|---|---|---|---|---|
| Local 12 s | 1,000 / 1,000 | 2,570 / 0 | 12,015 / 0 | 11.767 ms (13.681, 0/241) | 11.611 ms (13.681, 0/345) | 18.449 ms (29.784, 0/2,884) | 1,790,856 KB / 1.79 MB |
| Local 60 s | 1,000 / 1,000 | 10,938 / 0 | 59,990 / 0 | 8.253 ms (14.611, 0/1,198) | 8.180 ms (14.611, 0/1,292) | 15.560 ms (42.365, 0/12,480) | 1,791,824 KB / 1.79 MB |
| CI 12 s | 1,000 / 1,000 | 2,641 / 0 | 11,960 / 0 | 16.757 ms (18.914, 0/240) | 7.028 ms (18.914, 0/327) | 8.028 ms (14.332, 0/2,913) | 1,394,336 KB / 1.39 MB |

Local 60 s detail: roster peak 1,000, shards_seen 10, guest leaves 10,949,
shard joins/leaves 10,949/10,949, by_player 28,274, by_shard 31,716,
roster_messages 21,898, batch_max 524; coordinator RSS 147,036 KB, shards
1,474,240 KB, guest 170,548 KB; deferred 6,697 ticks, 251,517 peer deferrals;
engine noise 0; broker published 44,572 / delivered 44,707 / CPU 3,222 ms /
RSS 16,520 KB. Local 12 s: coordinator 147,044 KB, shards 1,474,216 KB,
guest 169,596 KB, deferred 1,499. CI 12 s: coordinator 113,492 KB, shards
1,145,224 KB, guest 135,620 KB, broker 13,396 KB / CPU 762 ms, deferred 985,
engine noise 0. The largest measured rung is **10 x 100 = 1,000 real clients
at 1,000 events/s** on both local and CI; it fits the local runner with
1.79 GB summed RSS.

## 4. Updated capacity table

All rows are on final round 8 code with the minimal `srv/scale_shard` project
unless noted. Local rows are 2 cores / 3.9 GiB; CI rows are GitHub Actions
`ubuntu-latest`. Full event rate = 1 cross-shard event per seat per second.
Route p99 is coordinator route-tick p99 (max in parentheses); shard p99 is
worst-shard tick p99 (max in parentheses); over counts shard ticks over
50 ms; refusals are guest failures / guest joins. Every row PASSed the
harness gate with 0 dropped routes, 0 engine noise, roster peak reached, and
strict 0 coordinator over ticks.

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 5 x 100 (local, 12 s) | 500 | 500 | 5.478 ms (10.441) | 11.267 ms (19.882) | 0/1,450 | 0/1,332 | 1.04 GB | 2.07 MB |
| 6 x 100 (local, 60 s) | 600 | 600 | 5.320 ms (8.697) | 11.509 ms (22.737) | 0/7,489 | 0/6,624 | 1.19 GB | 1.98 MB |
| 6 x 100 stall 250 ms (local, 12 s) | 600 | 600 | 7.145 ms (8.066) | 11.573 ms (14.197) | 0/1,709 | 0/1,594 | 1.19 GB | 1.98 MB |
| 10 x 60 (local, 12 s) | 600 | 600 | 9.399 ms (17.502) | 15.903 ms (23.918) | 0/2,880 | 0/1,582 | 1.77 GB | 2.96 MB |
| 20 x 30 (local, 12 s) | 600 | 600 | 11.736 ms (24.706) | 21.334 ms (36.191) | 0/5,794 | 0/1,576 | 3.24 GB | 5.41 MB |
| 10 x 100 (local, 12 s) | 1,000 | 1,000 | 11.767 ms (13.681) | 18.449 ms (29.784) | 0/2,884 | 0/2,570 | 1.79 GB | 1.79 MB |
| 10 x 100 (local, 60 s) | 1,000 | 1,000 | 8.253 ms (14.611) | 15.560 ms (42.365) | 0/12,480 | 0/10,938 | 1.79 GB | 1.79 MB |
| 6 x 100 (CI, 60 s) | 600 | 600 | 3.337 ms (9.032) | 7.648 ms (8.585) | 0/7,488 | 0/6,629 | 0.92 GB | 1.54 MB |
| 6 x 100 stall 250 ms (CI, 12 s) | 600 | 600 | 9.007 ms (12.420) | 7.573 ms (7.842) | 0/1,727 | 0/1,600 | 0.92 GB | 1.54 MB |
| 10 x 60 (CI, 12 s) | 600 | 600 | 5.822 ms (13.445) | 8.803 ms (11.548) | 0/2,919 | 0/1,609 | 1.37 GB | 2.29 MB |
| 20 x 30 (CI, 12 s) | 600 | 600 | 6.011 ms (18.844) | 4.301 ms (18.132) | 0/5,802 | 0/1,611 | 2.51 GB | 4.19 MB |
| 10 x 100 (CI, 12 s) | 1,000 | 1,000 | 16.757 ms (18.914) | 8.028 ms (14.332) | 0/2,913 | 0/2,641 | 1.39 GB | 1.39 MB |

Comparison with round 7 (same host, full shard project): CI 20 x 30 route
p99 3.311 -> 6.011 ms (max 9.131 -> 18.844), all-tick p99 1.614 -> 3.946 ms,
shard p99 2.097 -> 4.301 ms (all far under 50 ms, 0 over); CI 10 x 60 route
p99 2.880 -> 5.822 ms, all p99 1.819 -> 5.248 ms, shard p99 3.602 -> 8.803
ms. The memory fix does not change routing code; these are single 12 s CI
samples on a shared runner and latency did not regress past the gate. Broker
CPU is 796 ms (20 x 30) and 762 ms (10 x 100) on CI; local broker CPU is
834 ms (20 x 30) and 3,222 ms (10 x 100, 60 s). RSS drift checks in
`mesh_soak_summary.py` pass on every summarized rung (12 s and 60 s).

## 5. CI

`scripts/mesh_soak_ci.sh` (job `mesh soak (6x100 + wide)`) now runs five rungs
sequentially: 60 s 6 x 100; 12 s stall 6 x 100 with a 250 ms freeze at 5 s;
12 s 10 x 60; 12 s 20 x 30; and 12 s 10 x 100 = 1,000 clients at 1,000
events/s. Logs are teed to `mesh-soak.log` and uploaded as the
`mesh-soak-receipt` artifact. On commit `b90c2212` (run 52745933175, job
163250542509) the job PASSED in **2 min 55 s** (12:03:10-12:06:05 UTC), all
five rungs `MESH SCALE HARNESS: PASS` and each summarized rung
`SOAK SUMMARY: PASS`. The same SHA had two unrelated check failures:
`Validate & Export Web PCK` and `godot (g4)` both failed in the full game's
parse/autoload lint because the new minimal project then lived under
`game/tests/support/scale_shard` and its symlinked `core/`/`adapters/` trees
were scanned as duplicate `class_name` declarations. The project was moved
to `srv/scale_shard`; locally `test_lint_autoload.gd` passes 9/0 and
`test_parse_check.gd` passes 1,480 compiled / 1 baselined / 0 broken, and the
2 x 2 mesh smoke passes on the moved project. The final PR head CI results
are the merge gate.

CI receipt numbers (b90c2212) are in sections 1-4: stall run 921,396 KB
total with 0 over; 20 x 30 2,514,808 KB / 4.19 MB/client (was 5.43 GB / 9.05);
10 x 100 1,394,336 KB / 1.39 MB/client with 0 over; 60 s 6 x 100 921,948 KB /
1.54 MB/client with 0 over; 10 x 60 1,374,880 KB / 2.29 MB/client with 0 over.

## 6. Honest limits and what was not run

- **50 x 100 = 5,000 real clients was NOT run and is NOT claimed.** 7 x 100+
  was not run. The largest measured rung is 10 x 100 = 1,000 clients on both
  hosts.
- **The 30-minute soak was not rerun in round 8.** The latest 30-minute soak
  is round 7 (`1,079,305` routed, 0 dropped, 0 join failures, +39.4 MB total
  drift) and it FAILED the strict 0-over coordinator gate on 3/36,574 ticks
  (max 80.7 ms). Round 8's 60 s local and CI soaks are 0-over evidence; no
  new 30-minute 0-over claim is made.
- **Stall coverage is one 250 ms freeze of the coordinator and shard_2 on
  6 x 100, 12 s, CHURN=1.** A 20 x 30 or 10 x 100 250 ms freeze, repeated or
  longer stalls, multiple shards frozen together, and real hypervisor pauses
  were not run. The test freezes whole processes with `SIGSTOP`; it does not
  prove every kernel/hypervisor pause mode.
- **The minimal project is a harness/scale runtime entry, not the production
  server launcher.** Production boot would need an equivalent headless
  shard/coordinator entry to get the memory cut. Six autoloads are inert
  stubs (`AppFirewall`, `InputManager`, `InteractionLayer`, `ChatService`,
  `LoginService`, `TickService`); the real transport/coordinator path
  (NetworkManager, CoordinatorService, TcpShardBus, ShardBusRegistry,
  MeshRole, GameConfig, GameLog) is exercised. Symlinked `core/`/`adapters/`
  paths are Linux-style; Windows checkouts would need real copies or another
  resolution mechanism.
- **20 x 30 is near the old 3.74 MB/client flat figure (4.19 CI), but not
  flat against the slim flat rungs** (2.07 local 5 x 100 / 1.54 CI 6 x 100):
  each of 20 processes still pays the ~114 MB CI / ~147 MB local headless
  Godot floor. Multi-shard process packing or PSS-based accounting was not
  done.
- **10 x 100 60 s ran only locally.** CI ran 10 x 100 12 s; 1 x 300
  self-routed, 2 x 250, 5 x 100 and 6 x 100 were not rerun in round 8 except
  the rows in section 4. No version bump or publish.
- **Real-internet item 4 remains PENDING / NOT MEASURED / NOT CLAIMED**; it
  needs a second runner with a public IPv4. Receipt:
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

## 7. Reproduce and evidence

Harness commands (TMPDIR directory must exist):

```sh
# stall rung (default 6 x 100, 12 s, CHURN=1, 250 ms freeze at 5 s)
sh scripts/mesh_stall_test.sh

# local stall rung with kept logs
TMPDIR=$PWD/artifacts/lookover/r8_stall_6x100 KEEP_LOGS=1 \
  SHARDS=6 CLIENTS_PER_SHARD=100 SECONDS=12 EVENTS_PER_SEC=100 CHURN=1 \
  STALL_MS=250 STALL_AT_S=5 sh scripts/mesh_scale_harness.sh

# 10 x 100 at 1,000 events/s (local 60 s)
TMPDIR=$PWD/artifacts/lookover/r8_10x100_60s KEEP_LOGS=1 \
  SHARDS=10 CLIENTS_PER_SHARD=100 SECONDS=60 EVENTS_PER_SEC=100 CHURN=1 \
  sh scripts/mesh_scale_harness.sh

# full CI rung set locally
SOAK_SECONDS=60 STALL_SECONDS=12 WIDE_SECONDS=12 sh scripts/mesh_soak_ci.sh
```

Raw logs are kept under `artifacts/lookover/` (not committed): local
`r8_{5x100,10x60,20x30,10x100}_12s/`, `r8_10x100_60s/`, `r8_stall_6x100/`,
`r8_soakci_local.log`, and CI receipt at
`ci_b90c2212/mesh-soak.log`. Code changes are in
`game/tests/support/mesh_shard.gd`, `game/tests/support/mesh_coordinator.gd`,
`scripts/mesh_scale_harness.sh`, `scripts/mesh_stall_test.sh`,
`scripts/mesh_soak_ci.sh`, `.github/workflows/godot-ci.yml` and the new
`srv/scale_shard/` project. No coordinator/shard service code changed.
