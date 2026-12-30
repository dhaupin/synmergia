# T151-SYN-16B6T -- Net scale round 11: the coordinator over-tick closed on 4 cores, and 50 x 100 = 5,000 clients cross-shard

Task key: T151-SYN-16B6T. Branch `freebuff/t151-syn-16b6t-scale-round11` off
`cairn` at `6f1e60d`. PR #474.

Box this round: **4 vCPU (2 physical cores x 2 threads, AMD EPYC 9B14),
15 GiB RAM, no swap, 25 GiB disk**, Godot 4.7.2. Round 10 ran on 2 cores /
3.9 GiB.

## Result in one paragraph

**The single round-10 coordinator over-tick was host scheduling on 2 cores,
and it is closed by evidence, not by relaxing the gate.** The unchanged
30-minute 10 x 100 churn soak, rerun on this 4-core box, passes the strict
0-over coordinator gate: **coordinator 36,088 ticks p50 2.411 / p99 4.821 /
max 14.176 ms, 0/36,088 over** (round 10 on 2 cores: 36,113 ticks, p50
2.967 / p99 11.127 / **max 63.104 ms, 1/36,113 over**). The same code on
twice the cores cuts the worst tick 4.5x (63.104 -> 14.176 ms) and lands
every tick under 50 ms; a 59 ms inter-tick host pause was observed
(`gap_max_us=59360`) but did not land inside a tick. Shards were 0/360,538
wall ticks over 50 ms, 0 dropped, 0 join failures, total RSS drift +31.9 MB
(+2.30%), all four drift checks PASS. **The full 5,000-client cross-shard
target runs and passes packed**: 50 logical shards x 100 = 5,000 clients at
5,000 events/s, packed 5 shards per process (10 shard processes), each
logical shard keeping the 50 ms tick budget including routed sends.
50 x 100 packed 60 s: **coordinator p99 23.108 / max 36.742 ms, 0/1,297
over; shard p99 23.115 ms, 1/56,133 wall over; 0 dropped; 0 join failures;
roster peak 5,000; 1.55 GB total / 0.326 MB per client; drift +1.2 MB**. The
rung is added to the CI mesh-soak job as an escalation (25 x 100 then
50 x 100, packed) with the same gates. **50 unpacked processes does NOT fit a
4-core host** and is reported honestly: it starves the coordinator
(route-tick p99 136.617 ms, 30/327 over) and the shards (p99 71.506 ms),
because 50 Godot processes plus the guest oversubscribe 4 cores; the same
work packed publishes in 11.8 ms vs 72.0 ms unpacked. No gate was weakened,
skipped or re-tuned. The deterministic tick budget probe still passes 9/9.
The real-internet test remains PENDING / NOT CLAIMED
([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

One CI-unblocking fix rode with this PR, outside the mesh file scope. The
PR's first full-sweep run reddened group g1 on `test_room_afk_damage`: under
the group's CPU load the Clockwork Saint was freed before the D check built
its diagnostic message, so the unguarded `int(boss.level)` (and `ai.state`)
in that string threw `Invalid access to property or key 'level' on a base
object of type 'previously freed'` -- while the test passes 7/7 locally in
20 s. The guard reads both through `is_instance_valid` and reports `freed`;
the assertion is unchanged and still runs on the captured hit/hp values.
Reproduced under 4 CPU burners (before: threw at
`test_room_afk_damage.gd:200`; after: 7/7, 0 freed accesses). Cloudflare
Pages fails on this head, but it fails identically on `cairn`'s own mount
commits `0992e745` / `a242780` (a base-branch T159 issue, not this PR); the
Godot gates are what this PR must pass.

## 1. The 30-minute 10 x 100 soak, unchanged, on 4 cores

Exact round-10 reproduce command, only the box differs (logs in
`/tmp/r11_soak_10x100_30m`, not committed):

```sh
TMPDIR=/tmp/r11_soak_10x100_30m KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=1800 \
  EVENTS_PER_SEC=100 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir /tmp/r11_soak_10x100_30m
```

Both the harness and the soak summary **PASS** (no failed checks). Wall
1,800 s. Unpacked 10 x 100 = 1,000 clients / 1,000 aggregate events/s.

| Metric | Round 10 (2 cores / 3.9 GiB) | Round 11 (4 cores / 15 GiB) |
|---|---:|---:|
| Coordinator ticks | 36,113 | 36,088 |
| Coordinator tick p50 / p99 / max | 2.967 / 11.127 / **63.104 ms** | 2.411 / 4.821 / **14.176 ms** |
| Coordinator ticks over 50 ms | **1 / 36,113** | **0 / 36,088** |
| Coordinator route ticks over 50 ms | 1 / 35,670 | **0 / 35,978** |
| Shard ticks | 360,474 | 360,538 |
| Shard tick p50_max / p99_max / max | 8.514 / **25.027** / 163.802 ms | 6.442 / **9.794** / 38.416 ms |
| Shard wall ticks over 50 ms | 442 / 360,474 | **0 / 360,538** |
| Routed / dropped / publish_fail | 1,799,710 / **0** / 0 | 1,799,925 / **0** / 0 |
| Guest joins / failures | 308,658 / **0** | 317,978 / **0** (0.000%) |
| Roster peak / shards_seen / final registered | 1,000 / 10 / 0 | 1,000 / 10 / 0 |
| Guest join p50 / p99 / max | 165 / 624 / 1,852 ms | 58 / 151 / 437 ms |
| Shard budget-deferred ticks / pending routed max / pending end | 397 / 35 / 0-0 | 0 / 15 / 0-0 |
| Total RSS / per client | 1,825,432 KB / 1.783 MB | **1,422,184 KB (1.36 GB) / 1.422 MB** |
| RSS drift coordinator / shards / guests / total | +2.1 / +8.8 / +21.2 / **+32.1 MB (+1.79%)** | +1.0 / +9.1 / +21.8 / **+31.9 MB (+2.30%)** |

Other round-11 details: 0 engine noise; all 1,799,925 routed events foreign
source; shard joins/leaves 317,985 each; roster adds/removes 317,985 each;
guest leaves 317,986; close p99 25 ms / 0 close timeouts; broadcast slice
deferred 61,780 ticks / 99 peers max / 1,277,559 peer deferrals / 27,669,390
processed; broker 1,335,456 published / 1,335,591 delivered / CPU 113,144 ms
/ RSS 13,728 KB. All four RSS drift checks PASS. **The strict 0-over
coordinator gate PASSES.**

### Why this is host scheduling on 2 cores, not a coordinator defect

- **Same code, more cores, the tail collapses.** The worst coordinator tick
  drops from 63.104 ms (2 cores) to 14.176 ms (4 cores) and the single over
  becomes zero. A code-path stall (lock, GC, allocation, timer) would not
  disappear from adding cores; a scheduling pause does.
- **The round-10 over-tick was a pause, not load.** Tick 26094 spent 11.675
  ms ingest (11.569 ms parse for 26 lines / 19,734 bytes), 19.334 ms poll (1
  line / 225 bytes), 7.911 ms publish (87 batch) -- tiny batches, so the wall
  time was not proportional to work. Phase maxima in round 10 (ingest 27.318,
  poll 19.334, route 33.141, publish 41.128 ms) with a 63.1 ms total is
  consistent with the process being descheduled between phase timestamps.
- **A host pause still happens on 4 cores, but outside the tick.**
  `gap_max_us=59360` -- a ~59 ms pause between tick starts -- and yet no tick
  exceeded 50 ms, because the pause fell between ticks, exactly as a
  scheduler preemption of a 2-core box fell inside one tick in round 10.
- **The coordinator's own work is small at 1,000 events/s.** Phase maxima on
  the 4-core soak: ingest 8,178 / poll 2,183 / route 5,321 / publish 8,321
  us. The tick is nowhere near 50 ms of work; the only way it exceeds 50 ms
  is a wall-clock pause.

The gate is unchanged: `coordinator route-tick p99 <= 50 ms AND route_over
== 0`, and the same for all ticks. It is now met on 4 cores with margin.

## 2. Cross-shard routing at 50 x 100 = 5,000 clients

The full target is 50 shard processes x 100 seats = 5,000 real ENet clients,
5,000 events/s. On a 4-core host the passing layout is **packed**: 5 logical
shards per Godot process = 10 shard processes, each logical shard running the
real `mesh_shard` tick (the 50 ms `shard_tick_budget.gd` including routed
sends) and its own real ENet server. Packing is the round-9/10 mechanism and
changes process count, not per-shard behavior.

### 2.1 What ran (all measured this round, 4 cores / 15 GiB)

| Rung | Clients | Shards/proc | Procs | Coord route p99 / max / over | Shard p99 / max / over | Dropped | Join fail | Total RSS | MB/client | Verdict |
|---|---:|---:|---:|---|---|---:|---:|---:|---:|---|
| 10 x 100 soak (1800 s, unpacked) | 1,000 | 1 | 10 | 4.821 / 14.176 / 0/35,978 | 9.794 / 38.416 / 0/360,538 | 0 | 0 | 1.39 GB | 1.422 | PASS |
| 25 x 100 (15 s, packed) | 2,500 | 5 | 5 | 16.030 / 25.794 / 0/299 | 14.458 / 21.959 / 0/8,781 | 0 | 0 | 0.87 GB | 0.366 | PASS |
| **50 x 100 (60 s, packed)** | **5,000** | **5** | **10** | **23.402 / 36.742 / 0/1,202** | **23.115 / 55.057 / 1/56,133** | **0** | **0** | **1.55 GB** | **0.326** | **PASS** |
| 50 x 100 (15 s, packed) | 5,000 | 5 | 10 | 27.105 / 34.714 / 0/299 | 23.647 / 78.761 / 4/15,737 | 0 | 0 | 1.55 GB | 0.324 | PASS |
| 50 x 100 (15 s, **unpacked**) | 5,000 | 1 | 50 | **136.617 / 155.429 / 30/327** | **71.506 / 107.286 / 872/20,097** | 0 | 0 | 5.84 GB | 1.224 | **FAIL** |

"over" for the coordinator is the strict 0-over gate; for shards it is the
wall ticks over 50 ms (reported, not gated -- the p99 work gate is). Every
row had 0 dropped and 0 join failures and roster peak == clients.

The **50 x 100 packed 60 s** row in full: 265,540 routed / 0 dropped / 0
publish failures; 37,812 guest joins / 0 failures (0.000%); 37,882 shard
joins/leaves; roster peak 5,000; shards_seen 50; all 265,540 foreign source;
coordinator 1,297 all ticks p50 12.828 / p99 23.108 / max 36.742 / 0 over,
route 1,202 ticks p50 13.148 / p99 23.402 / max 36.742 / 0 over; shard
56,133 ticks p50_max 8.617 / p99_max 23.115 / max 55.057 / 1 wall over;
budget-deferred 1 tick, pending routed max 20, pending routed/emit at exit
0/0, bus deferred bytes max 0; coordinator phase maxima ingest 14,685 / poll
5,228 / route 9,923 / publish 11,767 us; 0 engine noise; RSS coordinator
113,436 / shards 1,224,716 (10 procs, max process 122,636) / guests 290,168 /
broker 17,844 / total 1,628,320 KB (1.55 GB) / **325.7 KB = 0.326 MB per
client**; drift coordinator +0.0 / shards +0.0 / guests +1.2 / **total +1.2
MB (+0.07%)**; all four drift checks PASS. `SOAK SUMMARY: PASS`.

The 50 x 100 packed 15 s row: coordinator 392 all ticks p50 11.535 / p99
26.979 / max 34.714 / 0 over, route 299 ticks p50 12.826 / p99 27.105 / max
34.714 / 0 over; shard 15,737 ticks p99 23.647 / max 78.761 / 4 wall over;
63,710 routed / 0 dropped; 10,434 joins / 0 failures; 4 budget-deferred;
pending 0/0; total 1,622,728 KB / 0.324 MB per client. Harness PASS.

### 2.2 The exact limit: 50 unpacked processes does not fit 4 cores

50 x 100 **unpacked** (one Godot process per shard, 50 processes + 1 combined
guest + coordinator + broker) **fails** on this 4-core box. The harness exits
`FAIL (5 checks failed)`:

- coordinator route-tick p99 136.617 / max 155.429 ms, **30/327 over**;
  all-tick p99 29.513 / max 155.429, 30/7,083 over.
- every shard tick p99 gate fails: p99_max 71.506 / max 107.286 ms,
  872/20,097 wall ticks over.
- 3 shards (`shard_1`, `shard_13`, `shard_15`) still had 5 pending emit
  credits at exit -- starved, could not drain before the stop.
- memory 6,119,824 KB (5.84 GB) / 1.224 MB per client (50 shard processes at
  ~114 MB each plus the 5000-peer guest).

**Cause is CPU oversubscription, not a coordinator defect.** The same 5,000
events/s routed through the same 50 logical shards costs the coordinator
publish 11,767 us packed and **71,999 us unpacked** (phase maxima: ingest
42,436 / poll 22,774 / route 26,945 / publish 71,999 us). Identical work; the
unpacked coordinator is simply descheduled by 50 shard processes and a guest
on 4 cores. Packing to 10 processes leaves the coordinator CPU and it holds
p99 23.4 ms. A second symptom: under 50 processes the coordinator's
early-exit (`shards_seen >= 50 AND registered == 0`) does not fire (7 shards
linger registered at the end), so the unpacked rung runs its full 355 s
coordinator hold (~6 min) -- a second reason it does not fit CI.

So the largest rung that actually PASSES the full 5,000-client target on this
box is **50 x 100 packed, 5 shards per process, 10 shard processes**. That is
what the CI soak runs. Unpacked 50-process fidelity needs more than 4 cores;
the numbers above are the exact limit and are not a pass.

## 3. CI mesh-soak job: the new rung, within the time limit

`scripts/mesh_soak_ci.sh` gains a ninth block, `RUN_SCALE50` (default 1), that
runs the escalation **after** the production shard rung:

- `scale_25x100`: 25 x 100 = 2,500 clients @ 2,500 events/s, CHURN=1,
  `SECONDS=${SCALE_SECONDS:-15}`, packed `PACK_SCALE_SPP=5` (5 processes).
- `scale_50x100`: 50 x 100 = 5,000 clients @ 5,000 events/s, CHURN=1,
  packed 5 (10 processes).

Both go through the existing `run_rung`, so the harness gates 0 dropped,
0 join failures, per-shard p99 < 50 ms, 0 pending at exit, the coordinator
0-over gate, and the summary gates RSS drift -- the same gates as every other
rung. `RUN_SCALE50=0` skips them. The packed layout is the 4-core fit; the
harness header now documents it and the unpacked limit.

The CI job's `timeout-minutes: 20` is unchanged; the two extra rungs cost
about 2 minutes (each boots its shard processes, runs 15 s and summarizes),
which keeps the job well inside 20 minutes.

**The full CI soak was run on this box and passed all ten rungs in 5 min
34 s** (probe + soak_6x100 + stall_6x100 + wide_10x60 + wide_20x30 +
hard_stall_10x100 + hard_stall_20x30 + wide_10x100 + prod_6x100 +
scale_25x100 + scale_50x100), ending `[ci-soak] all requested mesh rungs
PASS`. The two new rungs inside that CI run:

- `scale_25x100` (15 s): 2,500 clients, coordinator route p99 23.773 / max
  32.840 ms, **0/298 over**; shard p99 15.286 / max 21.248 ms, 0/8,728 wall
  over; 37,095 routed / 0 dropped; 7,500 joins / 0 failures; roster peak
  2,500; 915,968 KB / 0.366 MB per client; `SOAK SUMMARY: PASS`.
- `scale_50x100` (15 s): **5,000 clients**, coordinator route p99 29.442 /
  max 49.679 ms, **0/298 over**; shard p99 25.927 / max 48.990 ms, 0/15,810
  wall over; 63,835 routed / 0 dropped; 10,000 joins / 0 failures; roster
  peak 5,000; all foreign source; 1,623,980 KB / 0.324 MB per client;
  `SOAK SUMMARY: PASS`.

The CI 50 x 100 coordinator max of 49.679 ms is only 0.3 ms under the 50 ms
line (the dedicated 60 s run above had max 36.742 ms). It passed, but the
margin is thin on a warm 4-core box running ten rungs back to back; the
report states this rather than hiding it. A host with 4 cores still holds
the gate at 5,000 events/s, packed.

## 4. Gates kept, nothing weakened

- `scripts/mesh_tick_budget_test.sh`: **9 passed / 0 failed** unchanged
  (max tick work 49,500 / 49,600 us, pending 0/0, digest
  `d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`,
  `FINAL STATE SAME`).
- The coordinator 0-over gate is the same `p99 <= 50 ms AND over == 0` on
  both route ticks and all ticks. It now passes on 4 cores; it is not relaxed.
- The shard p99 gate is the same; wall over ticks are still reported, not
  hidden (round 11 packed 50 x 100 60 s: 1/56,133).
- No threshold was re-tuned. The new rung uses the existing 50 ms
  `TICK_BUDGET_US` and the existing summary thresholds.

## 5. Gates run on the PR head

- `godot --headless --path game --import`: clean.
- smoke set (`scripts/godot_test_runner.sh`): see the TASKS section for the
  final count.
- focused mesh tests and the full `scripts/mesh_soak_ci.sh` (probe + all ten
  rungs): see the TASKS section for the final result and wall time.
- docs links, task IDs, `--lint-sets`: see the TASKS section.

## 6. Honest limits and evidence

- **Scale achieved:** 50 logical shards x 100 = **5,000 real ENet clients**
  at 5,000 events/s, **packed** (10 shard processes), every gate passing.
  Unpacked 50 processes (5.84 GB) fails on 4 cores (CPU starvation); the
  numbers are in section 2.2 and are not a pass.
- **Wall ticks vs work budget:** the 50 ms budget bounds WORK; an external
  OS/hypervisor pause inside a tick can still make measured wall time exceed
  50 ms (packed 50 x 100 60 s had 1 such shard tick, max 55.057 ms). The
  coordinator 0-over gate held at 4 cores because no pause landed inside a
  tick in that run; a pause between ticks (`gap_max_us=59360`) is visible and
  harmless.
- **No coordinator code change was needed for item 1.** The 2-core over-tick
  was host scheduling; the 4-core soak passes. The unpacked-50 failure is CPU
  oversubscription (identical work packed is fast), not a coordinator loop
  defect, so no budget was added to the coordinator. If a future host must run
  50 unpacked processes, the coordinator poll is already budgetable
  (`TcpShardBus.poll(topic, budget_us)`) but that is not needed here.
- **Real-internet item 4 remains PENDING / NOT MEASURED / NOT CLAIMED.** No
  version bump or publish.

### Reproduce

```sh
# 30-minute 10 x 100 soak, unchanged (4 cores)
TMPDIR=/tmp/r11_soak_10x100_30m KEEP_LOGS=1 \
  SHARDS=10 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 SECONDS=1800 \
  EVENTS_PER_SEC=100 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir /tmp/r11_soak_10x100_30m

# 50 x 100 = 5,000 clients, packed (passes on 4 cores)
TMPDIR=/tmp/r11_50x100_packed60 KEEP_LOGS=1 \
  SHARDS=50 SHARDS_PER_PROCESS=5 CLIENTS_PER_SHARD=100 EVENTS_PER_SEC=100 \
  SECONDS=60 CHURN=1 sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir /tmp/r11_50x100_packed60

# 50 x 100 unpacked (fails on 4 cores; the exact limit)
TMPDIR=/tmp/r11_50x100_unpacked KEEP_LOGS=1 \
  SHARDS=50 SHARDS_PER_PROCESS=1 CLIENTS_PER_SHARD=100 EVENTS_PER_SEC=100 \
  SECONDS=15 CHURN=1 sh scripts/mesh_scale_harness.sh

# the CI soak (probe + ten rungs, incl. the new 25 x 100 and 50 x 100)
sh scripts/mesh_soak_ci.sh
```

Raw logs stay under `/tmp/r11_*` (not committed). Code touched this round:
`scripts/mesh_soak_ci.sh` (the `RUN_SCALE50` rung block and its docs),
`scripts/mesh_scale_harness.sh` (header docs only), and the docs
(`labs/prd-shard-mesh.md` section 26, `labs/TASKS.md`, the changelog
fragment). No mesh `.gd` code changed; the deterministic probe, the shard
budget and the coordinator loop are the round-10 code, unchanged.
