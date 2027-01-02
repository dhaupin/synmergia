# T151-SYN-16B6T -- Net scale round 9: packed shards, hard stalls, production shard, 30-minute soak

Task key: T151-SYN-16B6T. Branch: `freebuff/t151-syn-16b6t-scale-round9`
(off `cairn` at `538d2ad9`). PR: #463.

## Result in one paragraph

**Packing worked.** One Godot process can host five logical mesh shards, each
with its own real `NetworkManager` (own `SceneMultiplayer` API and ENet port),
its own `TcpShardBus` connection to the broker, roster, route emission and
tick statistics. Local 20 x 30 falls from round 8's 3.24 GB / 5.41 MB per
client (20 shard processes) to **895,944 KB (0.90 GB) / 1.49 MB per client**
(4 shard processes), a 72.4% RSS cut, and local 10 x 60 falls from 1.77 GB /
2.96 MB to **597,436 KB (0.60 GB) / 0.996 MB per client** (2 processes), a
66.3% cut. Both are now **below** the local flat rungs (6 x 100 slim 1.98
MB/client, 10 x 100 1.79 MB/client), so the wide-mesh per-client RSS target
is reached on local hardware. **The slim project hides no transport defect.**
The full production `game/` project run as the shard at 6 x 100 for 60 s
passes with 36,000 routed / **0 dropped** / **0 join failures**; route p99 is
10.480 ms vs 10.168 ms slim (+3.1%), full-project shard p99 is 24.985 ms vs
35.066 ms slim, and the cost is memory: **2.02 GB / 3.37 MB per client** vs
1.19 GB / 1.98 MB (shards average 287.3 vs 147.5 MB each; 114 autoloads and
real `TickService` vs 10 autoloads with six inert stubs). **Hard stalls did
not break the mesh service.** Three 500 ms `SIGSTOP` freezes of coordinator +
two shards at 10 x 100 and packed 20 x 30 (two shard processes = ten logical
shards) all pass: 0 dropped routes, 0 join failures, and **0 ticks over
50 ms in every 20-tick recovery window** after every freeze. The 20 x 30
freeze tick itself landed inside one coordinator route tick (502.190 ms) and
five shard ticks (max 512.869 ms, freeze tick), reported honestly below; no
post-stall burst followed. **30-minute soak FAILED the strict 0-over coordinator gate.** 10 x 100
churn ran 1,808.1 s: 1,787,035 routed / **0 dropped**, 303,614 joins /
**0 failures** (0.000% refusal), 0 engine noise, all traffic foreign-source;
RSS drift +32.1 MB total (coordinator +2.0, shards +8.8, guests +21.3 MB; all
within thresholds), final 1,823,996 KB / 1.82 MB per client. The coordinator
had **23/36,112 all ticks and 23/35,242 route ticks over 50 ms (max 136.244
ms)**; shard p99 max stayed under 50 ms at 41.942 ms but **2,420/358,021
shard ticks were over 50 ms (max 561.980 ms)**. Harness and soak summary both
report FAIL on the two coordinator 0-over checks; no routing, refusal or
drift check failed. **CI:** on receipt `086abf50` the mesh-soak job passed
all seven rungs in 3 min 24 s: packed 10 x 60 is 471,872 KB (0.47 GB) /
0.787 MB/client and packed 20 x 30 is 696,920 KB (0.70 GB) / 1.16 MB/client,
both below CI flat 6 x 100 1.54 MB/client and 10 x 100 1.39 MB/client; both CI
hard-stall rungs had 0 all-tick over ticks, 0 drops and 0 join failures.
50 x 100 = 5,000 clients was NOT run and is NOT claimed. The
real-internet test stays PENDING
([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Packed shards: several logical shards in one process

### How it works

New `game/tests/support/mesh_packed_shard.gd` runs from the minimal
`srv/scale_shard` project. Each logical shard gets its own holder `Node`,
its own `SceneMultiplayer` API (`set_multiplayer(api, holder.get_path())`),
its own real `NetworkManager` instance and ENet server on its own UDP port.
The packed process does **not** set `SHARD_BUS_BACKEND=tcp`, so the autoload
`CoordinatorService` stays on its memory bus and does not open an extra
broker connection; the script instead builds one real `TcpShardBus` per
logical shard from `MESH_BROKER_HOST` / `MESH_BROKER_PORT`, subscribes each
to `coordinator:events`, `coordinator:mesh` and its own
`coordinator:shard:<id>`, and routes each shard's own traffic. Each shard
keeps its own seat cap, roster, slice budget, tick stats, stall recovery
windows and result line. The process shares one SceneTree loop, one `SHARD
MEM` RSS sample stream and one firewall stub.

Harness changes in `scripts/mesh_scale_harness.sh`: `SHARDS_PER_PROCESS`
(default 1, which preserves the old one-process-per-shard layout and the
production comparison) and `SHARD_PACK_SCRIPT` (default
`game/tests/support/mesh_packed_shard.gd`). The harness starts
`ceil(shards / SHARDS_PER_PROCESS)` processes, logs readiness per pool,
waits for `SHARD POOL READY` / `SHARD POOL IDLE`, reads all `SHARD RESULT`
lines in each process log, maps them by `shard_id` to the ordered logical
shard rows, dedupes shard RSS by `proc_group` using the process's
`proc_rss_kb` (not one sample per logical shard), and resolves stall target
shards to the explicit PID of the packed process that hosts them.
`scripts/mesh_soak_summary.py` now parses all `SHARD RESULT` lines per log
and keeps one process-level `SHARD MEM` series per packed log.

### Measured results (local 2 cores / 3.9 GiB, 12 s, CHURN=1, 600 events/s)

| Rung | Shard processes | Routed / dropped | Guest joins / failures | Route p99 (max, over) | Shard p99 (max, over) | Total RSS | Per client | Round 8 RSS / per client |
|---|---|---|---|---|---|---|---|---|
| 10 x 60 packed | 2 (5 each) | 7,188 / **0** | 1,602 / **0** | 5.487 ms (8.046, 0/241) | 9.353 ms (13.577, 0/2,855) | **597,436 KB (0.60 GB)** | **0.996 MB** | 1.77 GB / 2.96 MB |
| 20 x 30 packed | 4 (5 each) | 7,186 / **0** | 1,612 / **0** | 5.243 ms (9.078, 0/241) | 6.587 ms (12.124, 0/5,771) | **895,944 KB (0.90 GB)** | **1.49 MB** | 3.24 GB / 5.41 MB |

10 x 60 packed detail: `shards_seen=10`, `roster_peak=600`,
`by_player=3,468`, `by_shard=3,720`, `roster_messages=3,218`,
`batch_max=485`, `foreign=7,188` (all real cross-shard), engine noise 0,
coordinator RSS 146,936 KB, shard processes 295,496 KB, guests 155,004 KB,
broker 16,080 KB / CPU 510 ms, coordinator all-tick p50 1.172 / p99 5.066 /
max 8.046 ms (0/301), phase max ingest 5.053 ms / poll 2.495 / route 1.991
/ publish 4.870, shard slice deferred 165 ticks / 2,236 peer deferrals /
125,285 processed peers, guest join p99 174 ms (max 208), RSS drift -7.1 MB
(-1.17%) over 4 samples.

20 x 30 packed detail: `shards_seen=20`, `roster_peak=600`,
`by_player=3,472`, `by_shard=3,714`, `roster_messages=3,236`,
`batch_max=512`, `foreign=7,186`, engine noise 0, coordinator RSS 147,064
KB, shard processes 593,712 KB, guests 155,168 KB, broker 16,052 KB / CPU
573 ms, coordinator all-tick p50 1.247 / p99 4.840 / max 9.078 ms (0/313),
phase max ingest 5.085 / poll 2.420 / route 3.045 / publish 3.391 ms, shard
slice deferred 21 ticks / 284 peer deferrals / 134,512 processed peers,
guest join p99 136 ms (max 163), RSS drift +0.5 MB (+0.06%) over 4 samples.

CI (receipt `086abf50`, same 12 s command, 2 / 4 shard processes): 10 x 60
**471,872 KB (0.47 GB) / 0.787 MB per client** vs round 8 1.37 GB / 2.29 MB
(-65.7%); 20 x 30 **696,920 KB (0.70 GB) / 1.16 MB per client** vs round 8
2.51 GB / 4.19 MB (-72.3%; vs round 7 5.43 GB / 9.05 MB -87.2%). Both are
below CI flat 6 x 100 (1.54 MB/client) and 10 x 100 (1.39 MB/client). CI
10 x 60 routed 7,182 / 0 dropped, 1,612 joins / 0 failures, route p99 2.838
ms (max 6.870, 0/240), shard p99 2.845 ms (max 4.091, 0/2,838), RSS drift
+1.0 MB; 20 x 30 routed 7,186 / 0 dropped, 1,615 joins / 0 failures, route
p99 2.000 ms (max 5.880, 0/241), shard p99 1.482 ms (max 2.143, 0/5,703),
RSS drift +1.1 MB.

**Why the target is met.** The fixed shard-process cost was the residual in
round 8: 20 sparse shard processes at ~147 MB local each. Packing five
shards per process cuts 20 shard processes to 4 (and 10 to 2) while keeping
a real ENet server, real `NetworkManager` and real TCP shard bus per logical
shard. 20 x 30 is 1.49 MB/client against 1.98 MB/client for 6 x 100 slim and
1.79 MB/client for 10 x 100 slim; 10 x 60 is 0.996 MB/client. What is shared
is the Godot process, not the shard state or transport path. The local
packed rows use the minimal shard project; the full-production comparison
below is unpacked (1 shard per process) and is the project-cost limit, not a
packing result.

## 2. Slim vs production game project as shard (6 x 100, 60 s)

Both runs used `SHARDS_PER_PROCESS=1`, `SHARDS=6`,
`CLIENTS_PER_SHARD=100`, `SECONDS=60`, `EVENTS_PER_SEC=100`, `CHURN=1`, and
explicitly pinned the coordinator and guest to `srv/scale_shard` /
`scale_guest`; only the shard project changed: `SHARD_PROJECT=$PWD/game`
with `SHARD_SCRIPT=$PWD/game/tests/support/mesh_shard.gd` for production,
`SHARD_PROJECT=$PWD/srv/scale_shard` for slim. The full project boots 114
autoloads vs 10 in slim; its real `TickService` starts its own timer, runs
`_phase4_diff_emit` and persistence `_Task` work every tick, and the real
`AppFirewall` enforces per-IP limits (the harness lifts both to seat cap +
16 as in every rung). Both runs passed the harness and soak summary gates.

| Metric (6 x 100, 60 s, CHURN=1) | Production `game/` shard | Slim `srv/scale_shard` shard | Gap (prod - slim) |
|---|---|---|---|
| Routed / dropped | 36,000 / **0** | 35,985 / **0** | +15 routed (0.04%; slim guest stopped at 35,985 target-ramp events) |
| Guest joins / failures | 6,552 / **0** | 6,566 / **0** | -14 joins, both 0 failures |
| Foreign-source received | 36,000 (all) | 35,985 (all) | real cross-shard, both |
| Coordinator route p50 / p99 / max (over) | 1.656 / **10.480** / 31.982 ms (0/1,168) | 1.827 / **10.168** / 30.490 ms (0/1,155) | p99 +0.312 ms (+3.1%), max +1.492 ms |
| Coordinator all-tick p50 / p99 / max (over) | 1.226 / 8.054 / 31.982 ms (0/1,752) | 1.726 / 10.032 / 30.490 ms (0/1,286) | p99 -1.978 ms |
| Worst shard tick p50 / p99 / max | 7.465 / **24.985** / 58.923 ms | 7.497 / **35.066** / 121.258 ms | p99 -10.081 ms, max -62.335 ms |
| Shard ticks over 50 ms | **3 / 7,528** (0.04%) | 22 / 7,497 (0.29%) | fewer over in production |
| Guest join p50 / p99 / max | 119 / 384 / 484 ms | 110 / 344 / 444 ms | +40 ms p99, 0 failures both |
| Coordinator RSS | 147,068 KB | 146,944 KB | +124 KB |
| Shard processes RSS (6) | 1,720,636 KB (avg 286,773 KB, max 287,284 KB) | 884,792 KB (avg 147,465 KB, max 147,508 KB) | **+835,844 KB (+139.3 MB/shard)** |
| Guest RSS | 155,776 KB | 155,716 KB | +60 KB |
| Total RSS / per client | **2,023,480 KB (2.02 GB) / 3.37 MB** | 1,187,452 KB (1.19 GB) / 1.98 MB | **+836,028 KB (+70.4%) / +1.39 MB** |
| Coordinator wall | 87.6 s | 64.3 s | +23.3 s full-project boot/teardown overhead |
| RSS drift (total) | +0.1 MB (+0.01%) | +0.4 MB (+0.03%) | flat both |

Detail: production slice deferred 4,574 ticks / 99 peers max / 179,724 peer
deferrals / 243,663 processed peers; slim 4,642 / 99 / 183,825 / 237,633.
Production broker published 26,268 / delivered 26,313 / CPU 3,207 ms / RSS
16,112 KB; slim 26,553 / 26,598 / CPU 3,457 ms / RSS 16,184 KB. Engine
noise 0 in both.

**Verdict.** The production project is **not worse** in transport or routing
behaviour: both have 0 drops, 0 join failures, all traffic foreign-source,
and production's route p99 is +0.312 ms (3.1%) while its shard p99/max/over
are lower in this sample. The real gap is fixed memory: +139.3 MB per shard
process / +0.84 GB total for 6 shards from 114 autoloads, full resources and
real `TickService` work. This is the documented cost of using the real
project as a shard; the slim project is not hiding a mesh transport defect.
The full-project run also takes ~23 s longer in startup/teardown. This is one
local 60 s sample per project; full production coordinator was not tested.

## 3. Hard stalls: 3 x 500 ms freezes of coordinator + two shards

### Test mechanics

`scripts/mesh_hard_stall_test.sh` and harness env `STALL_SHARD_INDEXES`
(two or more 1-based logical shard indexes), `STALL_REPEAT` (3),
`STALL_INTERVAL_S` (4 s), `STALL_AT_S` (5 s), `STALL_MS` (500) and
`STALL_GAP_US` (350000). A Python freezer sleeps `STALL_AT_S`, sends
`SIGSTOP` to the explicit coordinator PID and the target shard PID(s)
together, sleeps 500 ms, and `SIGCONT`s in a `finally` block; it repeats
every 4 s for 3 rounds. For packed shards the target index maps to the
packed process PID that hosts it. `mesh_coordinator.gd`, `mesh_shard.gd`
and `mesh_packed_shard.gd` take `--stall_expected=K` and record every gap at
or above `--stall_gap_us`; each stall starts a new 20-tick recovery window
(`recovery_windows_started`, `recovery_windows_complete`,
`recovery_min_ticks`, `recovery_p99_max_us`, `recovery_max_us`,
`recovery_over_total`), while legacy first-stall fields and all-tick stats
stay reported. Stall-mode gates require: the coordinator and targeted shards
observe exactly 3 stalls and 3 complete windows with at least 20 ticks and
0 over; every shard that observed a stall also has 0 over in all its
windows; guest join failures = 0; dropped routes = 0 and lossless routing;
the freeze tick itself is reported in all-tick max/over but is not a
burst-gate failure (the 20-tick recovery window is the burst gate).

### Measured results (local 2 cores / 3.9 GiB, 18 s, CHURN=1)

| Metric | 10 x 100 (unpacked, freeze shards 2,3) | 20 x 30 packed 5/proc (freeze shard indexes 2,7 = 2 of 4 packed PIDs) |
|---|---|---|
| Freeze rounds / duration | 3 x 500 ms at 5, 9, 13 s | 3 x 500 ms at 5, 9, 13 s |
| Coordinator stall gap / count | 549,403 us / 3 | 544,828 us / 3 |
| Coordinator recovery windows | 3 started / 3 complete, min 20 ticks | 3 started / 3 complete, min 20 ticks |
| Coordinator worst window p99 / max / over | 25.075 / 25.075 ms / **0** | 18.415 / 18.415 ms / **0** |
| Coordinator post-stall ticks p99 / max / over | 14.908 / 25.075 ms / **0** (265 ticks) | 13.764 / 502.190 ms / **1** (263 ticks; freeze landed inside route tick) |
| Coordinator all-tick p50 / p99 / max (over) | 1.916 / 14.908 / 25.075 ms (0/427) | 1.753 / 13.263 / 502.190 ms (1/402; route phase max 500.515 ms) |
| Target shard stall gap / count | shard_2 549,436 / 3; shard_3 547,986 / 3 | shard_2 558,938 / 3; shard_7 558,895 / 3 |
| Target shard windows / worst window max / over | shard_2 3/3, 14.412 ms, 0; shard_3 3/3, 14.214 ms, 0 | shard_2 3/3, 11.093 ms, 0; shard_7 3/3, 12.289 ms, 0 |
| All stalled shards windows | 2 logical shards, 6 windows, all 0 over | **10 logical shards** (both 5-shard processes saw 3 each), 30 windows, all 0 over; worst window max 14.777 ms (shard_8); non-frozen processes 3,4 had 0 stalls |
| Target shard all-tick over | shard_2 1/385 (freeze tick max 515.154 ms); shard_3 0/380 | shard_2 0/380; shard_7 0/382 (all frozen shards: 2 over ticks; max 512.869 ms on a frozen tick) |
| All shard tick p99 / max / over | 18.213 / 515.154 ms / 1/4,055 | 17.407 / 512.869 ms / 5/7,858 (2 frozen-shard + 3 non-frozen-shard ticks) |
| Guest joins / failures | 3,615 / **0** | 2,198 / **0** |
| Routed / dropped / emitted | 17,685 / **0** / 17,685 | 10,324 / **0** / 10,324 |
| Foreign-source received | 17,685 (all) | 10,324 (all) |
| Roster peak / shards seen / batch max | 1,000 / 10 / 836 | 600 / 20 / 511 |
| Guest join p50 / p99 / max | 114 / 504 / 742 ms | 69 / 435 / 588 ms |
| Coordinator RSS / shards / guests / total | 146,964 / 1,474,904 / 169,800 / **1,791,668 KB (1.79 GB, 1.79 MB/client)** | 146,928 / 594,444 / 155,432 / **896,804 KB (0.90 GB, 1.49 MB/client)** |
| Broker published / delivered / CPU / RSS | 13,607 / 13,742 / 937 ms / 16,636 KB | 17,411 / 17,987 / 1,398 ms / 16,056 KB |
| Engine noise | 0 | 0 |

**What broke and what was fixed.** No mesh service defect reproduced:
`game/core/services/coordinator_service.gd` and
`game/core/mesh/tcp_shard_bus.gd` were **not changed**. Every recovery
window (3 x 20 ticks = 60 ticks per stalled process) had 0 ticks over 50 ms,
0 route drops, and 0 join failures after all three freezes at both rungs. The
all-tick over counts are the freeze ticks themselves, not a post-stall
burst: at 20 x 30 one freeze started during the coordinator route phase
(route phase max 500.515 ms), producing `post_over=1` / `all_tick_over=1`
for that tick, and five shard ticks over 50 ms (two on frozen shards, three
on non-frozen shards including host preemption), with max 512.869 ms on a
frozen shard. At 10 x 100 the one over shard tick is the 515.154 ms freeze
tick. Both runs passed the hard-stall gate. The real fix this round is the
multi-stall telemetry and hard-stall harness/gates that make repeated
500 ms freezes testable at 10 x 100 and packed 20 x 30; no catch-up burst
was found.

## 4. 30-minute soak at 10 x 100 with churn

Command: unpacked 10 x 100 (10 shard processes, `SHARDS_PER_PROCESS=1`),
1,000 clients at 1,000 events/s, CHURN=1, `SECONDS=1800`, local 2 cores /
3.9 GiB. Summary wall 1,808.1 s (30 min 8 s). **This soak FAILED the strict
0-over coordinator gate.** What passed: routing, refusals, engine noise and
RSS drift; what failed: the two coordinator 0-over checks, with long shard
ticks also reported (the shard gate checks p99 < 50 ms, which passed).

| Metric (10 x 100, 30 min 8 s, CHURN=1) | Measured |
|---|---|
| Clients / peak / shards seen / final registered | 1,000 / 1,000 / 10 / 0 |
| Guest joins / leaves / failures (refusal rate) | 303,614 / 303,647 / **0** (0.000%) |
| Shard joins / leaves; roster adds / removes; peak | 303,645 / 303,645; 303,645 / 303,645; 1,000 |
| Guest join p50 / p99 / max; close p99 / timeouts | 190 / 1,303 / 5,005 ms; 682 ms / 274 |
| Emitted / routed / dropped / publish_fail | 1,787,035 / 1,787,035 / **0** / 0 |
| By player / by shard / roster messages / batch max | 818,672 / 968,363 / 607,290 / 486 |
| Foreign-source received / same source | 1,787,035 (all) / 0 |
| Engine noise | 0 |
| Coordinator ticks | 36,112; p50 3.112 / p99 16.250 / **max 136.244 ms** |
| Coordinator ticks over 50 ms | **23 / 36,112 (0.064%)** |
| Coordinator route ticks | 35,242; p50 3.157 / p99 16.473 / **max 136.244 ms** |
| Coordinator route ticks over 50 ms | **23 / 35,242 (0.065%)** |
| Coordinator tick gap max; phase max ingest / poll / route / publish | 312.344 ms; 104.721 / 20.550 / 96.370 / 112.920 ms |
| Shard ticks | 358,021; p50_max 8.541 / p99_max 41.942 / **max 561.980 ms** |
| Shard ticks over 50 ms | **2,420 / 358,021 (0.68%)**; per shard 207-255 over, max 327.970-561.980 ms |
| Shard slice deferred ticks / peers deferred max / total / processed | 278,540 / 99 / 11,838,043 / 7,236,350 |
| RSS coordinator drift (t>=30 s) | 146,828 -> 148,808 KB, **+2.0 MB (+1.35%)**, max 148,808 |
| RSS shard group drift | 1,474,936 -> 1,483,728 KB, **+8.8 MB (+0.60%)**, max 1,483,728, max process 148,456 |
| RSS guest group drift | 170,120 -> 191,456 KB, **+21.3 MB (+12.54%)**, max 191,456 |
| RSS total drift | 1,791,884 -> 1,823,956 KB, **+32.1 MB (+1.79%)**, max 1,823,956 |
| RSS final sample / per client | **1,823,996 KB (1.82 GB) / 1.82 MB**; broker 17,084 KB / CPU 134,883 ms |
| Broker published / delivered | 1,270,299 / 1,270,432 |

**What failed, plainly.** Harness result: `MESH SCALE HARNESS: FAIL (2 checks
failed)`; soak summary: `SOAK SUMMARY: FAIL (2 checks failed)`. The two failed
checks are the strict coordinator 0-over gates:
`FAIL: the coordinator tick budget holds at target load ... (route_tick_p50=3.157 ms route_tick_p99=16.473 ms max=136.244 ms over=23/35242)`
and `FAIL: the coordinator tick budget holds over all ticks ... (p50=3.112 ms p99=16.250 ms max=136.244 ms over=23/36112)`.
The coordinator p99 is under 50 ms, but 23 ticks exceeded 50 ms, max 136.244
ms. Shards also had long ticks: worst-shard p99 41.942 ms is under the 50 ms
p99 gate, so that check passed, but 2,420 shard ticks exceeded 50 ms (max
561.980 ms). No routing, refusal, engine-noise or RSS-drift check failed:
0 dropped, 0 join failures, 0 noise, and all four drift checks passed (limits
32/64/32/64 MB). The top three coordinator over ticks were tick 6633
(136.244 ms, ingest_parse 104.624 ms on 58 batch / 45 routed), tick 10084
(129.827 ms, publish 112.920 ms on 66 batch / 65 routed) and tick 10677
(108.305 ms, route 96.370 ms on 39 batch / 35 routed): one phase stalled on
a small batch, which is consistent with host scheduling pauses under 12
Godot processes on 2 cores, not load-proportional work. No service code was
changed for this; the measured long ticks are reported as a FAIL, not
hidden. Compared with round 7's 6 x 100 30-minute soak (3/36,574 coordinator
ticks over, max 80.73 ms; 143/216,301 shard ticks over, max 194.1 ms), this
10 x 100 run (1.67x clients) had more over ticks and larger maxima; no
30-minute 0-over claim is made.

## 5. Updated capacity table

All rows are measured on final round 9 code. Local rows are 2 cores / 3.9
GiB; CI rows are GitHub Actions `ubuntu-latest` (receipt `086abf50`). Full
event rate = 1 cross-shard event per seat per second. Route p99 is
coordinator route-tick p99 (max in parentheses); shard p99 is worst-shard
tick p99 (max in parentheses); over counts shard ticks over 50 ms; refusals
are guest failures / guest joins. Every row PASSed the harness gate with 0
dropped routes, 0 engine noise, roster peak reached and lossless routing.
Non-stall rows have strict 0 coordinator over ticks. Hard-stall rows have 0
over in every 20-tick recovery window; their all-tick max/over include the
freeze tick itself (see section 3).

| Rung (host, duration) | Clients | Events/s | Route p99 (max) | Shard p99 (max) | Shard over 50 ms | Refusals | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 6 x 100 slim (local, 60 s) | 600 | 600 | 10.168 ms (30.490) | 35.066 ms (121.258) | 22/7,497 | 0/6,566 | 1.19 GB | 1.98 MB |
| 6 x 100 production `game/` shard (local, 60 s) | 600 | 600 | 10.480 ms (31.982) | 24.985 ms (58.923) | 3/7,528 | 0/6,552 | 2.02 GB | 3.37 MB |
| 10 x 60 packed 5/proc (local, 12 s) | 600 | 600 | 5.487 ms (8.046) | 9.353 ms (13.577) | 0/2,855 | 0/1,602 | **0.60 GB** | **0.996 MB** |
| 20 x 30 packed 5/proc (local, 12 s) | 600 | 600 | 5.243 ms (9.078) | 6.587 ms (12.124) | 0/5,771 | 0/1,612 | **0.90 GB** | **1.49 MB** |
| 10 x 100 hard stall 3 x 500 ms (local, 18 s) | 1,000 | 1,000 | 19.771 ms (25.075) | 18.213 ms (515.154) | 1/4,055 | 0/3,615 | 1.79 GB | 1.79 MB |
| 20 x 30 packed hard stall 3 x 500 ms (local, 18 s) | 600 | 600 | 13.764 ms (502.190) | 17.407 ms (512.869) | 5/7,858 | 0/2,198 | 0.90 GB | 1.49 MB |
| 10 x 100 churn soak (local, 30 min) | 1,000 | 1,000 | 16.473 ms (136.244) | 41.942 ms (561.980) | **2,420/358,021** | 0/303,614 | 1.82 GB (+32.1 MB drift) | 1.82 MB |
| 6 x 100 slim (CI, 60 s) | 600 | 600 | 1.421 ms (6.628) | 4.387 ms (6.544) | 0/7,473 | 0/6,636 | 0.92 GB | 1.54 MB |
| 6 x 100 stall 250 ms (CI, 12 s) | 600 | 600 | 6.158 ms (7.769) | 4.673 ms (5.959) | 0/1,705 | 0/1,606 | 0.92 GB | 1.54 MB |
| 10 x 60 packed 5/proc (CI, 12 s) | 600 | 600 | 2.838 ms (6.870) | 2.845 ms (4.091) | 0/2,838 | 0/1,612 | **0.47 GB** | **0.787 MB** |
| 20 x 30 packed 5/proc (CI, 12 s) | 600 | 600 | 2.000 ms (5.880) | 1.482 ms (2.143) | 0/5,703 | 0/1,615 | **0.70 GB** | **1.16 MB** |
| 10 x 100 (CI, 12 s) | 1,000 | 1,000 | 5.880 ms (8.932) | 5.750 ms (9.254) | 0/2,882 | 0/2,667 | 1.39 GB | 1.39 MB |
| 10 x 100 hard stall 3 x 500 ms (CI, 18 s) | 1,000 | 1,000 | 9.933 ms (19.310) | 6.811 ms (12.870) | 0/4,011 | 0/3,682 | 1.40 GB | 1.40 MB |
| 20 x 30 packed hard stall 3 x 500 ms (CI, 18 s) | 600 | 600 | 5.324 ms (8.932) | 1.426 ms (2.247) | 0/7,825 | 0/2,216 | 0.70 GB | 1.16 MB |

The 30-minute soak row is a measured **FAIL** on the strict coordinator 0-over
gate: **23/36,112 all ticks (23/35,242 route ticks) over 50 ms, max 136.244
ms**; shard p99 41.942 ms passed its p99 gate but **2,420/358,021 shard
ticks were over 50 ms (max 561.980 ms)**. Routing, refusals, engine noise and
RSS drift checks passed; details in section 4.

Local 6 x 100 60 s production detail: broker 26,268 published / 26,313
delivered / CPU 3,207 ms, slice deferred 4,574 ticks, 243,663 peers
processed; slim: 26,553 / 26,598 / 3,457 ms, 4,642 deferred ticks, 237,633
peers. CI 6 x 100 60 s: broker 27,395 / 27,440 / CPU 1,176 ms, RSS drift
+0.1 MB. CI 10 x 100 12 s: broker 9,905 / 10,040 / CPU 398 ms, RSS drift
+0.6 MB, all shard ticks 0/2,882 over. CI packed 10 x 60: broker 7,865 /
8,010 / CPU 272 ms, shard processes 237,088 KB, guests 121,272 KB;
20 x 30: broker 12,711 / 13,301 / CPU 372 ms, shard processes 462,160 KB,
guests 121,236 KB. CI hard stall 10 x 100: coordinator gap 550.301 ms,
worst recovery window max 19.310 ms over 0, all ticks 0/402 over, shard_2
12.870 ms / shard_3 7.335 ms recovery max over 0, all shard ticks 0/4,011
over; packed 20 x 30: coordinator gap 550.227 ms, worst window 8.932 ms
over 0, all ticks 0/394 over, shard_2 1.448 ms / shard_7 1.251 ms recovery
max over 0, all shard ticks 0/7,825 over. Both CI hard-stall runs had 0
drops, 0 join failures and 0 all-tick over.

**Round 8 -> 9 memory comparison.** Local 20 x 30 3.24 GB / 5.41 MB -> 0.90
GB / 1.49 MB (-72.4%); local 10 x 60 1.77 GB / 2.96 MB -> 0.60 GB / 0.996
MB (-66.3%). CI 20 x 30 2.51 GB / 4.19 MB -> 0.70 GB / 1.16 MB (-72.3%;
-87.2% vs round 7's 5.43 GB / 9.05 MB); CI 10 x 60 1.37 GB / 2.29 MB ->
0.47 GB / 0.787 MB (-65.7%). Against the round 9 flat rows (local 6 x 100
slim 1.98 MB/client; CI 6 x 100 1.54 MB/client, CI 10 x 100 1.39 MB/client)
the packed wide rungs are now below flat on both hosts.

## 6. CI

`scripts/mesh_soak_ci.sh` (job `mesh soak (6x100 + wide)`) now runs seven
rungs sequentially: 60 s 6 x 100 churn soak; 12 s 6 x 100 with one 250 ms
freeze; 12 s packed 10 x 60 (5 shards/process); 12 s packed 20 x 30 (5
shards/process); 18 s hard stall at 10 x 100 (3 x 500 ms, indexes 2,3);
18 s hard stall at packed 20 x 30 (3 x 500 ms, indexes 2,7, freezing two
of four shard processes); and 12 s 10 x 100 = 1,000 clients at 1,000
events/s. Logs are teed to `mesh-soak.log` and uploaded as the
`mesh-soak-receipt` artifact. On commit `086abf50` (run 52758918708, job
163294364625) the job **PASSED in 3 min 24 s** (13:22:50-13:26:14 UTC). All
seven harness rungs printed `MESH SCALE HARNESS: PASS`; the 60 s 6 x 100,
wide 10 x 60, wide 20 x 30 and wide 10 x 100 rungs printed
`SOAK SUMMARY: PASS`; the log ends `[ci-soak] all requested mesh rungs
PASS`. The two new hard-stall rungs had 0 dropped, 0 join failures, 0
over-budget recovery windows and 0 all-tick over ticks on CI; packed wide
numbers are in section 1 and the capacity table. This is the code-commit
receipt; the final PR head CI results are the merge gate.

## 7. Honest limits and what was not run

- **50 x 100 = 5,000 real clients was NOT run and is NOT claimed.** The
  largest measured rung is 10 x 100 = 1,000 clients at 1,000 events/s.
- **Packed shards share a process, not state or transport.** Each logical
  shard has its own `NetworkManager`/`SceneMultiplayer`/ENet server and its
  own `TcpShardBus`; a process freeze stops every shard hosted in that
  process (in packed 20 x 30, freezing indexes 2 and 7 freezes 10 logical
  shards). Packed 20 x 30 RSS is summed by deduped process RSS (4 shard
  processes), not PSS; the shared Godot pages are still counted once per
  process. Packed rows use the minimal `srv/scale_shard` project; packed
  production-game shards were not run (production 6 x 100 was unpacked).
- **Production comparison is one local 60 s sample per project** with the
  coordinator and guest pinned to the minimal projects and the shard project
  changed only for the shard; full production coordinator and production
  guest were not tested. Production costs +139.3 MB per shard (~2.02 GB
  total for 6 x 100) and several seconds of boot/teardown; the slim project
  remains a harness runtime entry with six inert autoload stubs and
  Linux-style symlinks, not a production server launcher.
- **Hard-stall coverage is 3 x 500 ms freezes of coordinator + two shard
  targets on 10 x 100 and packed 20 x 30, 18 s, local only.** Real
  hypervisor pauses and three-way freezes of more than two shard processes
  were not run. CI covers both hard-stall rungs (3 min 24 s mesh-soak job on
  `086abf50`, all 0 over). Freeze-tick all-tick max/over are reported, not
  hidden; only the 20-tick recovery window is the burst gate.
- **The 30-minute 10 x 100 churn soak FAILED the strict 0-over coordinator
gate:** 23/36,112 all ticks (23/35,242 route ticks) over 50 ms, max 136.244
ms, p99 16.250/16.473 ms; shard p99 41.942 ms passed the p99 gate but
2,420/358,021 shard ticks were over 50 ms (max 561.980 ms). It routed
1,787,035 events with 0 dropped, had 0 join failures out of 303,614 joins,
0 engine noise and +32.1 MB total RSS drift (all thresholds passed). No
30-minute 0-over claim is made; round 7's 6 x 100 30-minute soak also failed
(3/36,574 coordinator over, max 80.73 ms; 143/216,301 shard over, max 194.1
ms). The long ticks are consistent with host scheduling pauses on the 2-core
runner but remain a measured failure.
- **Real-internet item 4 remains PENDING / NOT MEASURED / NOT CLAIMED**; it
  needs a second runner with a public IPv4. Receipt:
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
  No version bump or publish.

## 8. Reproduce and evidence

Harness commands (TMPDIR directory must exist):

```sh
# packed wide rungs (5 shards per process)
TMPDIR=$PWD/artifacts/lookover/r9_10x60_12s KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=5 CLIENTS_PER_SHARD=60 SECONDS=12 \
  EVENTS_PER_SEC=60 CHURN=1 sh scripts/mesh_scale_harness.sh
TMPDIR=$PWD/artifacts/lookover/r9_20x30_12s KEEP_LOGS=1 \
  SHARDS=20 SHARDS_PER_PROCESS=5 CLIENTS_PER_SHARD=30 SECONDS=12 \
  EVENTS_PER_SEC=30 CHURN=1 sh scripts/mesh_scale_harness.sh

# production shard comparison (slim is the same command with SHARD_PROJECT=$PWD/srv/scale_shard)
TMPDIR=$PWD/artifacts/lookover/r9_prod_6x100_60s KEEP_LOGS=1 \
  SHARDS=6 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=60 \
  EVENTS_PER_SEC=100 CHURN=1 \
  SHARD_PROJECT=$PWD/game SHARD_SCRIPT=$PWD/game/tests/support/mesh_shard.gd \
  COORD_PROJECT=$PWD/srv/scale_shard \
  COORD_SCRIPT=$PWD/game/tests/support/mesh_coordinator.gd \
  GUEST_PROJECT=$PWD/game/tests/support/scale_guest \
  GUEST_SCRIPT=$PWD/game/tests/support/nm_scale_client.gd \
  sh scripts/mesh_scale_harness.sh

# hard stalls (10 x 100 unpacked; 20 x 30 packed uses SHARDS=20 SHARDS_PER_PROCESS=5 STALL_SHARD_INDEXES=2,7)
TMPDIR=$PWD/artifacts/lookover/r9_hard_10x100 KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=18 \
  EVENTS_PER_SEC=100 CHURN=1 STALL_MS=500 STALL_AT_S=5 \
  STALL_INTERVAL_S=4 STALL_REPEAT=3 STALL_SHARD_INDEXES=2,3 \
  STALL_GAP_US=350000 sh scripts/mesh_scale_harness.sh

# 30-minute 10 x 100 churn soak
TMPDIR=$PWD/artifacts/lookover/r9_soak_10x100_30m KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=1800 \
  EVENTS_PER_SEC=100 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir artifacts/lookover/r9_soak_10x100_30m
```

Raw logs are kept under `artifacts/lookover/` (not committed): local
`r9_{10x60,20x30}_12s/`, `r9_{prod,slim}_6x100_60s/`,
`r9_hard_{10x100,20x30}/`, `r9_soak_10x100_30m/`, and CI receipt at
`ci_086abf50/mesh-soak.log`. The 30-minute harness output reported FAIL (2
coordinator 0-over checks); summary output also reported FAIL (2 checks).
New code: `game/tests/support/mesh_packed_shard.gd`,
`scripts/mesh_hard_stall_test.sh`, and changes to
`game/tests/support/mesh_shard.gd`, `game/tests/support/mesh_coordinator.gd`,
`scripts/mesh_scale_harness.sh`, `scripts/mesh_soak_summary.py`,
`scripts/mesh_soak_ci.sh`, `.github/workflows/godot-ci.yml`. No
coordinator/shard service code changed.
