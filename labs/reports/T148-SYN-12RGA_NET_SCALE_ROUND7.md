# T148-SYN-12RGA -- Net scale round 7: tick slicing, 30-minute soak, wide mesh

Task key: T148-SYN-12RGA. Branch: `freebuff/t148-syn-12rga-scale-round7`
(off `cairn` at `27cab60f`).

## Result in one paragraph

Shard tick spikes came from per-peer scoped-broadcast work running in one
tick while six 20 Hz shard processes, a nice-10 load guest and 108 project
autoloads per shard contended on 2 cores with all ticks phase-aligned. The
fix slices peer work across ticks inside a 6 ms budget, staggers shard tick
phase across the 50 ms period, runs the load guest at nice 19 and gives idle
shard frames a 4 ms poll delay. Every local 12 s rung now has **0 ticks over
50 ms** (shard p99 12.9-23.7 ms, max 21.2-42.9 ms, versus round 6 p99
34.8-44.9 ms, max 53.5-72.3 ms and 1-8 ticks over); a 60 s 6 x 100 run has
**0/7,589** ticks over (p99 15.9 ms, max 29.6 ms) and the CI 60 s 6 x 100 run
has **0/7,540** (p99 6.4 ms, max 7.6 ms). The 30-minute 6 x 100 churn soak
had 0 join refusals, 0 dropped routes of 1,079,305, route-tick p99 6.72 ms,
shard p99 20.0 ms and total RSS drift +39.4 MB (+1.82%), but **did not pass
the strict 0-over gate**: 3/36,574 coordinator ticks (max 80.7 ms) and
143/216,301 shard ticks (0.066%, max 194.1 ms) went over 50 ms on this
shared 2-core VM. Slow lines are spread across phases and 115/143 over-50
shard ticks visited 10 or fewer peers, so the outliers are host scheduling
pauses, not peer-work blowups; work is sliced and resumed next tick, with no
drops or refusals. Wide mesh on CI: 10 x 60 and 20 x 30 both PASS with 0
over; coordinator route p99 2.88 -> 3.31 ms, all-tick p99 1.82 -> 1.61 ms
and RSS 252,612 -> 252,712 KB (flat); broker RSS 13,844 -> 13,800 KB (flat)
and CPU 459 -> 625 ms (+36%, sublinear for 2x shards; per-shard 45.9 -> 31.3
ms). 50 x 100 is NOT run and NOT claimed. The real-internet test stays
pending ([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Shard tick spikes: cause, fix, before and after

### Cause

Round 6 final rungs had shard tick p99 under 50 ms but 1-8 individual ticks
over 50 ms per 484-1,806 ticks, max 53.5-72.3 ms (1 x 300, 2 x 250, 5 x 100,
6 x 100). Three things combined under 2-core load:

- `broadcast_world_state_scoped` processed every peer in one tick. At 100
  seats the tick p50 was ~9-13 ms and every peer's view, delta and send ran
  before the tick returned.
- All shards ran the same 20 Hz loop with the same phase, so six shard ticks
  woke together on two cores; the load guest ran at nice 10, the same
  priority as shards, and every full-project shard runs 108 autoloads and
  polled ENet every 1 ms between ticks.
- Slow-tick phase logs during tuning showed many ticks with only 1-50
  visited peers yet 50-100 ms wall time: time was lost to CPU contention
  and scheduling preemption, not to peer work alone.

### Fix

- `game/core/autoload/network_manager.gd`: `broadcast_world_state_scoped`
  accepts `budget_us` and a persistent `slice_state` dictionary. It resumes
  at the first live peer at or after the saved cursor (wrapping), stops when
  the time budget is spent, updates baselines only for visited or skipped
  peers, and records `processed`, `deferred`, `slice_done` and `cursor`.
  `budget_us=0` keeps the old full-pass behavior for other callers.
- `game/tests/support/mesh_shard.gd`: accepts `--tick_slice_us` (default
  6000), `--tick_phase_us` and `--loop_delay_ms` (harness uses 4). Keeps the
  slice cursor across ticks; logs
  `SHARD SLOW tick= total_us= bundle_us= broadcast_us= poll_us= emit_us= live= visited= deferred=`
  at >= 25 ms; adds `tick_slice_budget_us`, `tick_slices_deferred`,
  `tick_peers_deferred_max`, `tick_peers_deferred_total` and
  `tick_processed_total` to `SHARD RESULT`. The tick loop adds `TICK_USEC`
  per tick and resets if more than one period behind, so a long tick does
  not trigger a catch-up burst.
- `scripts/mesh_scale_harness.sh`: defaults `TICK_SLICE_US=6000`,
  `SHARD_LOOP_DELAY_MS=4`, `GUEST_NICE=19` (shards stay nice 10) and passes
  `--tick_phase_us=(i-1)*50000/SHARDS` so shard 1..N ticks spread evenly
  over the 50 ms period. It also passes `--mem_every_ms` to the guest for
  RSS time series, stops the broker gracefully for stats, and now hard-gates
  every shard tick p99 under 50 ms while reporting the over-50 count.
- `game/tests/test_net_aoi_scope.gd`: 20 new assertions cover sliced
  broadcast equivalence, cursor wrap, resume, baseline preservation and
  deferred-peer completion (85 passed / 0 failed).
- A long tick is harmless by construction: peer work is split across ticks
  and deferred peers resume on the next tick. In the 30-minute soak 115 of
  143 over-50 shard ticks visited 10 or fewer peers, and the slow lines were
  spread over phases (top phase: bundle 48, broadcast 64, emit 11, poll 20),
  which matches host scheduling pauses rather than a single heavy loop.

### Tuning steps (all measured, 6 x 100 CHURN=1 unless noted)

| Step | Result |
|---|---|
| Slice budget 12000 us, no stagger, 1 x 300 12 s | p99 19.4 ms, max 30.0 ms, 0/474 over, 152 deferred ticks |
| Slice budget 12000 us, no stagger, 6 x 100 12 s | p99 27.8 ms, max 40.7 ms, 0/1842 over, 425 deferred ticks |
| Guest nice 19 only, 6 x 100 12 s | max 47.8 ms, 0 over (not enough headroom) |
| Stagger + guest nice 19, budget 12000, 6 x 100 12 s | p99 22.1 ms, max 26.0 ms, 0 over |
| Same, 6 x 100 60 s | 6 over, max 80.9 ms (CPU saturation) |
| Budget 6000 + stagger + guest nice 19, 60 s | p99 21.5 ms, max 49.0 ms, 0/7697 over (too close) |
| Final: budget 6000 + stagger + guest nice 19 + loop delay 4 ms, 60 s | p99 15.9 ms, max 29.6 ms, 0/7589 over, 3 ticks >= 25 ms |

### Before and after

Before values are round 6 final runs (12 s, local 2-core / 3.9 GiB runner).
After values are final-code runs on the same local runner; the 6 x 100 row
shows the final 60 s local run and the 60 s CI run. "Over" counts shard ticks
over 50 ms; p50/p99/max are the worst shard's values.

| Rung | Before p50 / p99 / max (over) | After p50 / p99 / max (over) |
|---|---|---|
| 1 x 300, self-routed, 12 s | 5.2 / 43.5 / 66.8 ms (4/484) | 4.8 / 16.6 / 24.6 ms (0/486) |
| 2 x 250, 12 s | 8.1 / 44.9 / 62.9 ms (5/1045) | 2.8 / 12.9 / 21.2 ms (0/974) |
| 5 x 100, 12 s | 10.7 / 34.8 / 53.5 ms (1/1511) | 7.1 / 23.7 / 42.9 ms (0/1566) |
| 6 x 100, 12 s -> 60 s | 13.0 / 42.2 / 72.3 ms (8/1806) | local 60 s: 7.3 / 15.9 / 29.6 ms (0/7589); CI 60 s: 4.4 / 6.4 / 7.6 ms (0/7540) |
| 10 x 60, 12 s, local | not run in round 6 | 6.8 / 14.4 / 25.9 ms (0/3001) |

The 12 s after-rungs are 0 over on 1 x 300, 2 x 250, 5 x 100 and 10 x 60;
the two 60 s 6 x 100 runs are 0 over. The 30-minute local run is the only
one with over-50 ticks, reported in section 2.

## 2. 30-minute soak at 600 clients with churn

Run on the local 2-core / 3.9 GiB runner with final code:
`SHARDS=6 CLIENTS_PER_SHARD=100 SECONDS=1800 EVENTS_PER_SEC=100 CHURN=1`
(600 events/s, 1 cross-shard event/seat/s). Wall time 1,828.9 s including
boot and drain.

| Metric | Measured |
|---|---|
| Guest joins / leaves / failures | 187,916 / 187,936 / **0** (0.000% refusals) |
| Shard joins / leaves; roster peak | 187,936 / 187,936; 600 |
| Routed / dropped / publish_fail | 1,079,305 / **0** / 0 (foreign=1,079,305) |
| Route resolution | by_player=500,648, by_shard=578,657, roster_messages=375,872 |
| Coordinator route tick | p50 1.717 ms, p99 6.722 ms, max 80.734 ms, **3/34,781 over** |
| Coordinator all tick | p50 1.682 ms, p99 6.629 ms, max 80.734 ms, **3/36,574 over** |
| Coordinator max phase | ingest 37.445 ms, poll 22.587 ms, route 55.915 ms, publish 60.667 ms |
| Shard ticks | p50_max 7.677 ms, p99_max 20.045 ms, max 194.122 ms, **143/216,301 over** (11 >= 100 ms) |
| Shard slicing | 145,263 ticks deferred, peers_deferred_max 98, 5,821,052 peer deferrals, 6,542,404 peer visits |
| Broker | published 781,296, delivered 781,341, cpu 89,580 ms, RSS 16,484 KB |
| Guest | join p50 117 ms / p99 441 ms / max 1,364 ms; close p99 79 ms, 0 close timeouts; 4,935,177 packets, 3,946,389,366 bytes; RTT p50 16 ms / p99 168 ms; ENet loss 0.00%; CPU 654,730 ms |
| Engine noise | invalid_target_peer=0, unable_to_send_packet=0 |

### RSS drift (every 5 s samples)

| Group | First | Last | Drift | Threshold | Result |
|---|---|---|---|---|---|
| Coordinator | 285,612 KB | 291,448 KB | +5.8 MB (+2.04%) | 32 MB | PASS |
| Shards (6) | 1,716,440 KB | 1,734,768 KB | +18.3 MB (+1.07%) | 64 MB | PASS |
| Guests (1) | 155,660 KB | 170,896 KB | +15.2 MB (+9.79%) | 32 MB | PASS |
| **Total** | **2,157,712 KB** | **2,197,088 KB** | **+39.4 MB (+1.82%)** | 64 MB | PASS |

Max single shard process RSS was 289,192 KB; harness final memory line was
2,197,116 KB (3,661.9 KB/client). The guest growth is probe accounting: the
load client keeps every join, connect and close latency sample in three
unbounded arrays (~563k samples over the run), not a server leak. Shards and
coordinator grew 1.07% and 2.04% over 30 minutes.

### Outcome and honesty note

**The 30-minute run did not pass the harness's strict 0-over coordinator
gate: it exited 1 with 2 failed checks.** The checks are "route-tick p50 and
p99 under 50 ms with 0 ticks over" and "all ticks ... 0 ticks over"; both
failed only on the 3 ticks over 50 ms (p99 is 6.72 ms and 6.63 ms, well under
50 ms). Shard ticks had 143 over 50 ms out of 216,301 (0.066%, p99 20.0 ms).
The outliers are consistent with host scheduling pauses on this shared VM,
not with peer work:

- 115 of the 143 over-50 shard ticks visited 10 or fewer peers; slow lines
  are spread across bundle, broadcast, emit and poll phases.
- Coordinator slow ticks (80.7, 69.4, 62.1 ms) were spread over ingest, poll,
  route and publish; `gap_max_us` was 174,919 us; guest join max was 1,364
  ms and close max 897 ms.
- `/proc/stat` showed hypervisor steal time (0.07 s stolen per 5 s idle
  probe; 2,355 s cumulative over 8.3 h VM uptime).

No join refusal, no dropped route and no engine noise occurred, and the
sliced tick loop keeps long ticks bounded: deferred peers resume next tick
and the next tick is not a catch-up burst. Still, this file does not claim
"30 minutes with 0 ticks over 50 ms"; the 60 s local and CI soaks are the
0-over evidence. A summary parser run on the soak logs also exits FAIL for
the same 2 coordinator checks; all RSS thresholds pass.

## 3. Short soak in CI

New job `mesh soak (6x100 + wide)` in `.github/workflows/godot-ci.yml` runs
`scripts/mesh_soak_ci.sh`: 60 s 6 x 100 CHURN=1 soak, 12 s 10 x 60 CHURN=1
and 12 s 20 x 30 CHURN=1. It tees output to `mesh-soak.log` and uploads it
as the `mesh-soak-receipt` artifact with `if: always()`. On final commit
`ded09393` the job succeeded in **3 min 19 s** (10:51:12 to 10:54:31 UTC,
run 52734527246).

CI 6 x 100 60 s result (PASS, 0 over, 0 engine noise): guest joins 6,630,
leaves 6,632, failures 0; routed 35,980, dropped 0 (foreign=35,980); route
tick p50/p99/max 1.243/1.837/6.834 ms 0/1,201; all tick 1.189/1.820/6.834
ms 0/1,471; shard p50/p99/max 4.353/6.407/7.637 ms 0/7,540; 9 deferred
ticks, 668,368 peer visits; coordinator RSS 252,712 KB, shards 1,516,428 KB,
guest 121,860 KB, total **1,891,000 KB (1.89 GB), 3.15 MB/client**; broker
published 27,598, delivered 27,643, CPU 1,843 ms, RSS 13,472 KB; RSS drift
+0.0 MB for every group; all 12 soak summary checks PASS.

## 4. Wide mesh: 10 x 60 and 20 x 30

Both wide rungs ran in the same CI job on the same GitHub Actions
`ubuntu-latest` host: 600 clients at 600 events/s, CHURN=1, 12 s, slice
budget 6000 us. The local 10 x 60 row is the final-code 12 s local run for
comparison; 20 x 30 needs about 5 GB of shard RSS and does not fit this
2-core / 3.9 GiB no-swap local runner, so it was run only on CI.

| Rung (host) | Route p50 / p99 / max (ms) | All-tick p99 / max (ms, over) | Shard p50 / p99 / max (ms, over) | Joins / failures | Routed / dropped | Total RSS | Per client | Coordinator RSS | Broker pub / del / cpu / RSS |
|---|---|---|---|---|---|---|---|---|---|
| 10 x 60 CI | 1.054 / 2.880 / 6.236 | 1.819 / 6.236 (0/616) | 2.530 / 3.602 / 8.000 (0/3061) | 1,603 / 0 | 7,185 / 0 | 2,900,292 KB (2.90 GB) | 4.84 MB | 252,612 KB | 7,923 / 8,058 / 459 ms / 13,844 KB |
| 20 x 30 CI | 1.092 / 3.311 / 9.131 | 1.614 / 16.205 (0/974) | 1.559 / 2.097 / 6.440 (0/6075) | 1,611 / 0 | 7,172 / 0 | 5,431,896 KB (5.43 GB) | 9.05 MB | 252,712 KB | 12,741 / 13,312 / 625 ms / 13,800 KB |
| 10 x 60 local | 1.760 / 6.524 / 10.172 | 4.491 / 13.010 (0/1181) | 6.767 / 14.398 / 25.888 (0/3001) | 1,565 / 0 | 7,161 / 0 | 3,306,104 KB (3.31 GB) | 5.51 MB | 285,532 KB | 7,377 / 7,512 / 642 ms / 16,100 KB |

Both CI wide rungs PASS: 0 ticks over 50 ms, 0 dropped routes, 0 guest
failures, 0 engine noise, roster peak 600, `shards_seen` 10 and 20, and all
received events foreign (real cross-shard). CI 10 x 60 deferred 0 ticks
(134,489 peer visits); CI 20 x 30 deferred 0 ticks (134,668 peer visits);
local 10 x 60 deferred 978 ticks (21,270 peer deferrals, 78,902 visits).
CI wide RSS drift over the 15 s run was +3.1 MB (10 x 60) and +4.9 MB
(20 x 30), total drift; both PASS. CI shard RSS was ~253 MB per shard
process and guest ~121 MB; local 10 x 60 was ~286.6 MB per shard and guest
154.9 MB, so compare rows within a host, not across hosts.

### Coordinator cost, 10 -> 20 shards on CI

- Route tick p50 1.054 -> 1.092 ms (+0.038 ms), p99 2.880 -> 3.311 ms
  (+0.431 ms), max 6.236 -> 9.131 ms. All-tick p99 1.819 -> 1.614 ms
  (-0.205 ms), max 6.236 -> 16.205 ms (one 16.174 ms `ingest` phase spike,
  0 over 50 ms). Route ticks 241 vs 240 (same 12 s at 20 Hz).
- Coordinator RSS 252,612 -> 252,712 KB (+100 KB, +0.04%).
- Batch max 516 vs 518 for 600 clients. Coordinator cost stays flat as shard
  count doubles at fixed client and event count.

### Broker cost, 10 -> 20 shards on CI

- Broker RSS 13,844 -> 13,800 KB (-44 KB, flat); CPU 459 -> 625 ms (+166 ms,
  +36%) over the same 12 s at the same 600 clients and 600 events/s.
- Total broker CPU grows sublinearly with shard count; per-shard CPU falls
  from 45.9 ms (10 shards) to 31.3 ms (20 shards), because fixed broker
  overhead dominates. The +36% comes from per-shard message count, not
  superlinear work: each shard publishes one route batch per 50 ms tick, so
  10 shards send 20 batches per tick and 20 shards send 40 even when total
  events stay 600/s, plus more register/unregister messages. Published
  7,923 -> 12,741 (+61%) and delivered 8,058 -> 13,312 (+65%) follow the same
  batch count; routed events are the same (7,185 vs 7,172).
- Fixed per-disconnect cost in `srv/mesh-broker/main.py`: `Broker.remove` now
  only cleans topics the leaving handler subscribed to (O(topics of that
  handler)) instead of scanning/removing across all topics (O(shards)).
  Broker stats now print `cpu_ms` and `rss_kb` after graceful shutdown, so
  CI and local runs report them. No steady-state per-shard cost that grows
  faster than linearly was found; the remaining linear term is per-shard
  route batches, reported here rather than hidden.

## 5. Updated capacity table

All rows are measured on the final code. Local rows are 2 cores / 3.9 GiB;
CI rows are GitHub Actions `ubuntu-latest`. Full event rate = 1 cross-shard
event per seat per second. Route p99 is coordinator route-tick p99 with max
in parentheses; shard p99 is worst-shard tick p99 with max in parentheses;
refusals are guest failures over guest joins.

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 1 x 300 self-routed (local, 12 s) | 300 | 300 | 3.40 ms (6.55) | 16.6 ms (24.6) | 0 / 486 | 0 / 729 | 0.72 GB | 2.39 MB |
| 2 x 250 (local, 12 s) | 500 | 500 | 4.05 ms (4.40) | 12.9 ms (21.2) | 0 / 974 | 0 / 1,232 | 1.01 GB | 2.02 MB |
| 5 x 100 (local, 12 s) | 500 | 500 | 7.79 ms (12.19) | 23.7 ms (42.9) | 0 / 1,566 | 0 / 1,301 | 1.87 GB | 3.74 MB |
| 6 x 100 (local, 60 s) | 600 | 600 | 6.39 ms (13.06) | 15.9 ms (29.6) | 0 / 7,589 | 0 / 6,572 | 2.16 GB | 3.61 MB |
| 6 x 100 (local, 30 min) | 600 | 600 | 6.72 ms (80.73, 3/34,781 over) | 20.0 ms (194.1) | 143 / 216,301 | 0 / 187,916 | 2.20 GB (+39.4 MB drift) | 3.66 MB |
| 6 x 100 (CI, 60 s) | 600 | 600 | 1.84 ms (6.83) | 6.4 ms (7.6) | 0 / 7,540 | 0 / 6,630 | 1.89 GB | 3.15 MB |
| 10 x 60 (local, 12 s) | 600 | 600 | 6.52 ms (10.17) | 14.4 ms (25.9) | 0 / 3,001 | 0 / 1,565 | 3.31 GB | 5.51 MB |
| 10 x 60 (CI, 12 s) | 600 | 600 | 2.88 ms (6.24) | 3.6 ms (8.0) | 0 / 3,061 | 0 / 1,603 | 2.90 GB | 4.84 MB |
| 20 x 30 (CI, 12 s) | 600 | 600 | 3.31 ms (9.13) | 2.1 ms (6.4) | 0 / 6,075 | 0 / 1,611 | 5.43 GB | 9.05 MB |

Local-to-local round 6 -> round 7: 6 x 100 shard p99 42.2 -> 15.9 ms (60 s),
max 72.3 -> 29.6 ms, over 8/1,806 -> 0/7,589; 2 x 250 p99 44.9 -> 12.9 ms,
0/974 over; 1 x 300 p99 43.5 -> 16.6 ms, 0/486 over; 5 x 100 p99 34.8 ->
23.7 ms, 0/1,566 over. 30-minute numbers supersede the 60 s numbers for
duration, not for 0-over status: the 30-minute row is 2.2 GB with +39.4 MB
drift and does not claim 0 over.

## 6. Honest limits and what was not run

- **The 30-minute soak did not pass the strict 0-over coordinator gate**
  (3/36,574 ticks over, max 80.7 ms) and has 143/216,301 shard ticks over
  50 ms (max 194.1 ms). It is reported as FAIL in the harness and soak
  summary, with evidence pointing to host scheduling pauses (steal time,
  phases spread, low visited counts, guest join/close stalls). No claim of
  "30 minutes with 0 ticks over 50 ms" is made; the 60 s local and CI soaks
  are the 0-over evidence, and the slice/stagger fix is the long-tick
  mitigation (work split, deferred peers resume, no catch-up burst).
- **20 x 30 was run only on the CI host** (5.43 GB total RSS). It does not
  fit the local 3.9 GiB no-swap runner; local 10 x 60 fits at 3.31 GB.
  CI and local per-process RSS differ (~253 vs ~287 MB per shard), so wide
  comparisons are 10 x 60 vs 20 x 30 on CI.
- **50 x 100 = 5,000 real clients was NOT run and is NOT claimed.** 7 x 100
  and larger, and 20 x 30 on local hardware, were not run.
- 1 x 300 is self-routed (foreign=0, same_source=all 6,630), **not**
  cross-shard; 2 x 250, 5 x 100, 6 x 100, 10 x 60 and 20 x 30 are real
  cross-shard traffic (foreign=all).
- The 30-minute soak is not in CI; CI runs the 60 s version (job took 3 min
  19 s on the final commit).
- Broker total CPU rises +36% from 10 to 20 shards at fixed clients/events
  because per-shard route batches double (linear, total sublinear, per-shard
  cost lower). Coordinator cost stays flat; no superlinear per-shard cost
  remains in the measured steady state.
- Production `GameConfig.Network.MAX_PLAYERS` stays 100; the 250/300-seat
  rungs use the harness `--seat_cap` override. No version bump or publish.
- The real-internet item 4 test still needs a second runner with a public
  IP and remains PENDING / NOT MEASURED / NOT CLAIMED in
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).

## 7. Reproduce and evidence

Harness commands (TMPDIR directory must exist):

```
# 60 s soak and wide rungs (what CI runs; SUMMARIZE=1 adds the soak parser)
SOAK_SECONDS=60 WIDE_SECONDS=12 sh scripts/mesh_soak_ci.sh

# local 30-minute soak
TMPDIR=$PWD/artifacts/lookover/soak30 KEEP_LOGS=1 SHARDS=6 CLIENTS_PER_SHARD=100 \
  SECONDS=1800 EVENTS_PER_SEC=100 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir artifacts/lookover/soak30

# local rung, e.g. 10 x 60 at 600 events/s
TMPDIR=$PWD/artifacts/lookover/wide10 KEEP_LOGS=1 SHARDS=10 CLIENTS_PER_SHARD=60 \
  SECONDS=12 EVENTS_PER_SEC=60 CHURN=1 sh scripts/mesh_scale_harness.sh
```

Raw logs are kept under `artifacts/lookover/` (not committed): local
30-minute run at `r7_soak_final/`, local final rungs at
`r7_final_{1x300,2x250,5x100,10x60}/`, local 60 s 6 x 100 at
`r7_6x100_loop4_60s/`, and CI receipts at `ci_ded09393/mesh-soak.log`
(run 52734527246, head `ded09393`). Code changes are in
`game/core/autoload/network_manager.gd`, `game/tests/support/mesh_shard.gd`,
`game/tests/support/nm_scale_client.gd`,
`game/tests/test_net_aoi_scope.gd`, `srv/mesh-broker/main.py`,
`scripts/mesh_scale_harness.sh`, `scripts/mesh_soak_summary.py`,
`scripts/mesh_soak_ci.sh` and `.github/workflows/godot-ci.yml`.
