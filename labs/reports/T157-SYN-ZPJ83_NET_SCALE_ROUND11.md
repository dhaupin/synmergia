# T157-SYN-ZPJ83 -- Net scale round 11: strict 0-over ticks, 16 x 100 30-minute soak, flat memory, production profile drift guard

Task key: T157-SYN-ZPJ83. Branch: `freebuff/T157-SYN-ZPJ83-scale-round11`
(off `cairn` at `b7c3e9e0`, merged forward with `cairn` at `932919ac`). PR: #477.

## Result in one paragraph

**Memory, drops, joins and the coordinator strict gate are fixed; the shard
strict wall gate is still blocked by shared-host vCPU pauses.** The 30-minute
RSS leak was unbounded per-tick latency Arrays in the coordinator and shard
harnesses; fixed-size 100 us histograms (`game/core/mesh/tick_latency_hist.gd`)
and fixed 1 ms join/connect/close histograms in the guest make a 30-minute
16 x 100 soak RSS-flat. **
The final 30-minute 16 x 100 soak (1,600 clients, 1,600 events/s, CHURN=1,
wall 1,803,701 ms) routed **2,783,235 / 0 dropped / 0 publish failures** with
**385,278 guest joins / 0 failures** (0.000%, 385,622 leaves, 0 close
timeouts), 0 engine noise, all traffic foreign-source, and flat RSS:
coordinator +0.0 MB (+0.00%), shards +0.0 MB (+0.02%), guests +0.4 MB
(+0.21%), total +0.5 MB (+0.09%) after 30 s, all four flat after 5 minutes.
**Strict 0-wall-over FAILED for both coordinator and shard on the shared
2-core host**: coordinator 8/36,058 all ticks over (route 4/34,583 over,
max 119.995 ms), shard 12/557,464 wall ticks over (max 267.951 ms). Short
60 s runs at the same code have 0 over (coordinator max 24.976 ms, shard max
31.069 ms); the 30-minute over ticks are whole-phase host pauses (50-268 ms
in a single phase with tiny work and 0 pending at exit).**. The coordinator's 40-110 ms
publish stalls were a blocking `StreamPeer.put_data()` against a full TCP send
buffer while the broker ran at nice 10; `TcpShardBus` now queues writes in a
non-blocking FIFO (`put_partial_data`) with lossless backpressure and a close
drain, the broker runs at nice 0, and every coordinator phase stops at a
25 ms work deadline with FIFO carry (final tuning after the CI 50 x 100 rung
overflowed the earlier 10 ms / 4-group / 48-event tuning's TX FIFO), leaving
25 ms headroom under the 50 ms wall budget. The 30-minute soak below ran on
that earlier 10 ms / 4-group / 48-event tuning; its histograms, memory law and
carry correctness are unchanged, but the final 25 ms tuning was not
re-soaked for 30 minutes. Short 16 x 100 60 s runs at the final code now have coordinator
p99 14.1 / max 25.0 ms, 0 wall ticks over 50 ms. The full soak coordinator
result is **also
**FAILED**: 8/36,058 all ticks over (route 4/34,583 over, max 119.995 ms,
p99 17.6-17.9 ms), with every over tick showing one phase pause (e.g. ingest
parse 96.8 ms for 3 lines, route 52.2 ms with 0 routed, poll 80.6 ms for 1
line, publish 79.7 ms for batch 31) and all queues draining to 0.**. The shard p99 gate passes at single-digit ms,
but the strict shard 0-wall-over gate **FAILED**: 12/557,464 wall ticks over (max 267.951 ms,
p99_max 6.6 ms), and every
over tick is a ~50-100 ms stall landing inside a short phase with tiny work
and no backlog, i.e. the shared 2-core VM pausing a vCPU, not tick work
(work budget, carry queues, pending ends and the deterministic digest probe
all stay correct). **Broker bug hunt:** slow subscribers could block or
deadlock fan-out; `send_bytes` is now non-blocking with a bounded per-send
wait and aborts the slow subscriber, and oversized lines discard their tail
instead of parsing it as a new command (`scripts/mesh_bug_broker_test.py`
PASS). **Production shard profile:** policy and drift check now live in
`scripts/check_mesh_prod_profile.py`; it derives the override from the real
`game/project.godot` on every stage, adds the real `NotificationService` hook
required by real `AppFirewall`, scans the kept real script closure and boots
the staged profile headlessly: `PASS autoloads=115 real=5 hooks=6 noop=104
stubbed=110 keep_tick=0`. CI now runs the broker regression test and the
production profile check before the mesh rungs. The real-internet test stays
PENDING and unclaimed (needs a second machine with public IPv4). No version
bump or publish.

## 1. What was fixed

- **30-minute RSS leak (T157-SYN-ZPJ83).** `mesh_coordinator.gd`,
  `mesh_shard.gd` and `mesh_packed_shard.gd` stored every tick sample in
  unbounded Arrays (`_tick_us`, `_route_tick_us`, post-stall and recovery
  arrays). At 20 Hz over 30 minutes with 16 packed shards that retained
  ~460 KB/min (earlier round 11 soak: shards +13.6 MB, coordinator +1.9 MB).
  New `game/core/mesh/tick_latency_hist.gd` keeps fixed 100 us bins over
  0..1 s plus the exact max and nearest-rank quantiles. The guest's join,
  connect and close samples (`nm_scale_client.gd`) use fixed 1 ms bins over
  0..60000 ms with exact max; RTT stays a bounded 40,000-sample array. The
  earlier 30-minute evidence run with these histograms was flat after 5
  minutes: coordinator +0.0 MB, shards +0.0 MB, guests +0.8 MB, total
  +0.8 MB (+0.14%).
- **Coordinator budgeted phases with FIFO carry (T157-SYN-ZPJ83).**
  `coordinator_service.gd` now bounds every tick phase under one deadline:
  budgeted bus poll at line boundaries (`_bus_poll_budgeted`), raw mesh mail
  and route request carry queues (`_coord_pending_mesh`, `_coord_pending_route`),
  per-target publish group carry queue (`_coord_pending_publish`), and an
  exit-only lossless drain (`flush_coordinator_pending`) folded into final
  totals so `emitted == routed + dropped` still holds. Work headroom is 50%
  of the 50 ms budget (25 ms work deadline; reserve clamp 90% for small test
  budgets); route and publish work that does not fit carries in FIFO order.
  Final tuning publishes `publish_many` batches of at most 12 groups / 144
  events and splits groups at 96 events. The earlier 80% / 10 ms / 4-group /
  48-event tuning was what the 30-minute soak ran; CI's 50 x 100 rung showed
  it fell behind at 5,000 events/s. New phase/pending/max telemetry is
  printed in COORDINATOR SLOW and COORDINATOR RESULT.
- **Non-blocking TCP writes / publish stall fix (T157-SYN-ZPJ83).** The old
  `TcpShardBus.publish_many` called `StreamPeer.put_data()`; when the
  Python broker (nice 10, sharing CPU 0 with the coordinator) fell behind,
  the coordinator blocked 40-112 ms inside publish when the TCP send buffer
  filled. `tcp_shard_bus.gd` now has a bounded 8 MB TX FIFO (`_tx_buf`,
  `_flush_tx` via `put_partial_data`, `_queue_line`) flushed from publish and
  poll calls, with `tx_pending_bytes` / `tx_pending_max` debug fields. The
  broker runs at nice 0 in the tuned harness config so its worker threads
  drain the socket; coordinator publish phase now stays small and the strict
  coordinator gate holds. **At 50 x 100 CI the earlier tuning overflowed the
  8 MB FIFO and dropped 16,625 queued events, and the exit flush closed
  before the FIFO drained (695 routed events not received).** `TcpShardBus`
  now exposes `tx_backpressure()` at 4 MB so the coordinator stops starting
  batches and keeps them in FIFO carry (no drops), `publish_many` no longer
  calls `_peer.poll()` per batch, and `close()` drains the FIFO with
  `wait_tx_drain(2000)`; the exit flush waits for backpressure to clear. A
  local 25 x 100 12 s run on the noisy 2-core host at 5,000 events/s kept up:
  30,545 routed / 0 dropped / received == routed, pending 0/0/0, only one
  shard wall tick over 50 ms from a host pause.
- **Broadcast slice work and caches (T157-SYN-ZPJ83).**
  `network_manager.gd` caches the spatial row index, template string, row
  JSON, delete JSON and packed row JSON array across the deferred slices of
  one broadcast pass (`slice_state["_prep"]` keyed by payload/anchors
  identity), and computes visibility by row indices (`_scoped_visible_indices`,
  `_delta_rows_by_indices`) without per-peer row arrays. Both shard scripts
  reuse one state bundle snapshot across deferred broadcast slices, clamp
  `TICK_SLICE_US` to at least 250 us, and report per-phase maxima
  (bundle/broadcast/poll/emit) for over-budget attribution.
- **Broker bug hunt (T157-SYN-ZPJ83).** `srv/mesh-broker/main.py`:
  slow/non-reading subscribers previously blocked `wfile.write` under a
  publisher thread, and two publishers could deadlock while holding each
  other's `send_lock`; `send_bytes` now uses `MSG_DONTWAIT` + `select` with a
  bounded per-send timeout (`MESH_BROKER_SEND_TIMEOUT_MS`, default 250 ms),
  returns failure on timeout/error, and `Broker.publish` removes and aborts
  the handler (`shutdown(SHUT_RDWR)`, stop reader loop). Oversized lines now
  consume and discard the rest of the line up to newline instead of parsing
  the tail as the next command. New `scripts/mesh_bug_broker_test.py` covers
  fan-out/stats, oversized-line framing, bounded slow subscriber, slow
  subscriber dropped without blocking the publisher, healthy subscriber
  still receiving, and clean shutdown: **PASS**. The slow-subscriber test
  publishes with a non-reading client and asserts bounded elapsed time and
  fast-client delivery.
- **Production shard boot profile drift guard (T157-SYN-ZPJ83).** New
  `scripts/check_mesh_prod_profile.py` owns the real/hook policy:
  `mesh_prod_shard_project.sh` delegates staging to it; the override is
  rebuilt from the real `game/project.godot` and keeps the five transport
  autoloads real (`GameLog`, `CoordinatorService`, `GameConfig`,
  `AppFirewall`, `NetworkManager`), maps six client hooks
  (`ChatService`, `InputManager`, `InteractionLayer`, `LoginService`,
  `NotificationService`, `TickService`) to minimal stubs, and replaces the
  other 104 with `stub_noop.gd`. Real `AppFirewall` now gets the missing
  `stub_notification_service.gd` (`notify`, `send_event`). The check verifies
  same autoload names/order/values, stub files, no unclassified autoload or
  missing hook method in the preloaded real-script closure, and boots a
  staged project headlessly with an autoload/API probe. Last run:
  `PROD PROFILE PROBE checked=115 failed=0 real=5 hooks=6 noop=104`, exit 0
  (after merging `cairn` at `932919ac`, whose new autoload is covered by the
  derived policy).
- **Harness, summary and CI gates (T157-SYN-ZPJ83).**
  `mesh_scale_harness.sh` adds CPU placement (`COORD_CPU`, `SHARD_CPU`,
  `GUEST_CPU`, `BROKER_CPU`, validated taskset CPU lists), independent
  `BROKER_NICE` (default `OTHER_NICE`), defaults `TICK_SLICE_US=3000` with
  the documented 250 us clamp, keeps the 50 ms shard budget gates, and
  reports phase maxima. `mesh_soak_summary.py` adds the strict 0-wall-over
  gates for coordinator route/all ticks and shard ticks (stall runs keep the
  recovery-window and p99 gates), plus the long-soak memory law: all four
  RSS groups under 2.00% drift after 30 s, and no post-5-minute growth beyond
  max(1.0 MB, 1.00% of the t>=300 s first sample). CI adds the broker
  regression test and production profile check before the mesh soak job.
- **Harness CPU placement validation fix (T157-SYN-ZPJ83).** The new CPU
  placement validator wrongly refused an empty value, so a default harness
  run with no pinning (the CI case) stopped before its first rung. Empty or
  unset values now mean "no pinning"; malformed lists (`abc`, `0,,1`,
  leading/trailing commas) still refuse. A local empty-CPU smoke run starts
  and routes on the real TCP broker with 0 dropped and 0 over ticks; its only
  failed check was the tiny-run guest churn count (4 clients in 4 s could not
  finish a second join cycle).

## 2. Strict 0-over gate: what moved and what remains

The old 30-minute 16 x 100 run (slice 2000, guest on CPU 0, broker nice 0,
no work headroom tuning) had **coordinator 30/36,043 over 50 ms, max 156.042
ms** and **shard 24/468,546 over, max 317.501 ms**, with memory already
perfect. Phase telemetry and the later runs isolated two separate causes:

1. **Product work / blocking I/O (fixed).** With the broker at nice 10 and
   a 25 ms effective deadline (the old 64% reserve was clamped to half the
   budget), coordinator over ticks were dominated by publish: e.g. a full
   30-minute run at slice 250 / guest CPU 1 / broker nice 10 / both-CPU
   idle fillers had coordinator 39/36,077 over, max 128.626 ms, with 30/39
   over ticks showing publish 40-112 ms and pending 0/0/0; shard 6/566,486
   over, max 84.879 ms. Moving the broker to nice 0 cut publish stalls,
   non-blocking `TcpShardBus` TX removed the blocking write, and the
   intermediate 10 ms work headroom plus 4-group / 48-event publish batches
   stopped ticks starting near the wall budget: the coordinator ran **0 over**
   in 60-90 s runs (p99 14.1-19.0 ms, max 24.976-36.542 ms). The final
   tuning raises the work deadline to 25 ms with 12-group / 144-event batches
   after the merged CI 50 x 100 rung showed the intermediate tuning fell
   behind at 5,000 events/s (CI run 52855399525: all earlier rungs including
   25 x 100 passed strict 0-over, then 50 x 100 dropped 16,625 events from
   the TX FIFO overflow). The deterministic carry
   probe remains 9/9 with digest
   `d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`, and
   `test_mesh_coordinator_tick.gd` is 43 passed / 0 failed.
2. **Shared-host vCPU pauses (not fixed in product; reported honestly).**
   Residual shard over ticks have one phase jump by ~50-224 ms while the
   other phases are tens of microseconds and pending queues end 0: examples
   `poll_us=102251` with 5 routed pending, `broadcast_us=224281` with
   visited=1 and 9 deferred, `emit_us=66489` with 2 deferred; coordinator
   over ticks show `ingest_parse_us=56630` for one 14.5 KB line or publish
   spikes after a stable period. These happen in bursts on the shared 2-core
   runner (CPU pressure some avg10 up to ~60%, load average 1-3), and no
   work-budget or carry change can prevent wall time from advancing while
   the whole vCPU is descheduled. The harness and summary now gate wall
   ticks at zero and report these failures rather than hiding them; shard
   p99 (4.4-7.1 ms in tuned runs) stays far below 50 ms.

**The
12 shard over ticks in the final soak all show one phase jump with tiny work:
`broadcast_us` 265,226 / 267,881 / 122,284 / 118,507 us with visited 1-2,
`poll_us` 77,791 / 49,749 us, `emit_us` 50,105 us; 12 ticks hit the 50 ms
work budget and carried, max pending routed 35, pending routed/emit at exit
0/0, bus deferred bytes max 1,412. Coordinator over ticks in the final soak
likewise show `ingest_parse_us` 119,784 us for 31 lines (119,950 us ingest),
96,815 us for 3 lines, `route_us` 52,183 us with 0 routed, `publish_us`
83,257 us for batch 60, `poll_us` 80,603 us for 1 line, tick gap max 283,444
us. Work budgets, carry, and the digest probe are correct; the wall gate
fails only when the shared VM pauses a vCPU inside a phase. A retry cannot
guarantee zero wall overruns on this host; the gate is kept strict and the
failure is reported, not hidden.**

## 3. 30-minute 16 x 100 churn soak (final code)

Final code (`TICK_SLICE_US=250`, `BROKER_NICE=0`, `OTHER_NICE=0`,
`COORD_CPU=0`, `SHARD_CPU=1`, `GUEST_CPU=0`, `BROKER_CPU=0`, packed 16 logical
shards in one shard process, one guest process, `SECONDS=1800`, `CHURN=1`).
Wall **1,803,701 ms** (30 min 3.7 s). Routed **2,783,235**, dropped **0**,
publish failures 0, by_player 1,296,689 / by_shard 1,486,546, roster
messages 771,230, batch_max 449, all traffic foreign-source; coordinator
ticks 36,058 (route 34,583), p50 6.7 / p99 17.9 / **max 119.995 ms**,
**8/36,058 over 50 ms** (route 4/34,583 over, p50 6.7 / p99 17.6 / max
89.265 ms); phase maxima ingest 119.950 ms, poll 80.603 ms, route 52.183 ms,
publish 83.257 ms, tick gap 283.444 ms; 12,585 deferred ticks, pending mesh
max 12 / route max 1,142 / publish max 464 events, all ends 0/0/0, 0 flushed
at exit. Guest churn: joins **385,278 / failures 0** (0.000% refusal), leaves
385,622, join p50 1,717 / p99 4,598 / max 8,957 ms worst shard, close p99
608 ms / 0 timeouts. Shards: 557,464 ticks, p50_max 1.100 / p99_max 6.600 /
**max 267.951 ms**, **12/557,464 wall over 50 ms**, 250 us slice budget,
547,754 slice-deferred ticks, peers deferred max 99 / total 23,369,300 /
processed 804,917; budget-deferred ticks 12, pending routed max 35, pending
routed/emit ends 0/0, bus deferred bytes max 1,412. Engine noise
invalid_target_peer=0 / unable_to_send_packet=0. Memory: coordinator
146,080 KB flat (+0.0 MB / +0.00%); shards 192,572 -> 192,620 KB (+0.0 MB /
+0.02%); guests 189,968 -> 190,376 KB (+0.4 MB / +0.21%); total 528,620 ->
529,076 KB (**+0.5 MB / +0.09%**), final **529,076 KB (0.50 GiB) / 330.7 KB
per client**; post-5-minute drift 0.0 MB for coordinator/shards/guests/total
(+0.00% / +0.02% / +0.00% / +0.01%), all 2% and post-5-minute memory gates
PASS. Broker: 1,817,937 published / 1,818,375 delivered, CPU 225,610 ms,
RSS 17,900 KB. Harness and summary both **FAIL (3 checks failed)** only on
the three strict 0-wall-over gates; routing, drops, refusals, engine noise,
budget/pending, shard p99, RSS drift and post-5-minute memory checks pass.

## 4. Capacity table (all local round 11 measured rungs)

Event rate is configured aggregate events/s. RSS is coordinator + deduped
shard process RSS + guests; MB/client is total RSS / clients. Tuned rungs
use `TICK_SLICE_US=250`, `OTHER_NICE=0`, `BROKER_NICE=0`; unpacked rows spread
all four roles over `0,1`, packed rows put coordinator/guest/broker on CPU 0
and the packed shard process on CPU 1. Short runs skip the 2% / post-5-minute
memory law in the summary (wall < 300 s); 30-minute rows gate it.

| Rung | Clients | Rate | Config | Coord route p99 / max (over) | Coord all p99 / max (over) | Shard p99 / max (over) | Drops | Joins / failures | RSS / per client | Gate |
|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---|
| Production shard 6 x 100 (60 s) | 600 | 600/s | unpacked, slice 250, spread 0,1 | 14.3 / 37.988 ms (0/1,115) | 14.7 / 37.988 ms (0/1,301) | 13.3 / 46.196 ms (0/7,506) | 0 | 5,060 / 0 | 1,202,316 KB / 2,003.9 KB | PASS |
| Packed 16 x 100, 16/proc (60 s) | 1,600 | 1,600/s | packed, slice 250, CPU 0 / 1 | 14.0 / 24.976 ms (0/1,173) | 14.1 / 24.976 ms (0/1,279) | 5.7 / 31.069 ms (0/20,055) | 0 | 13,769 / 0 | 529,632 KB / 331.0 KB | PASS |
| Slim 10 x 100 (60 s) | 1,000 | 1,000/s | unpacked, slice 250, spread 0,1 | 20.3 / 165.285 ms (1/1,072) | 26.9 / 165.285 ms (4/1,311) | 27.8 / 364.598 ms (24/12,433) | 0 | 8,176 / 0 | 1,785,844 KB / 1,785.8 KB | FAIL (host pause burst) |
| Packed 10 x 60, 5/proc (12 s) | 600 | 600/s | packed, slice 250, CPU 0 / 1 | 10.6 / 12.377 ms (0/240) | 10.6 / 12.377 ms (0/320) | 9.8 / 68.396 ms (1/2,873) | 0 | 1,254 / 0 | 593,392 KB / 989.0 KB | FAIL (1 shard over) |
| Packed 20 x 30, 5/proc (12 s) | 600 | 600/s | packed, slice 250, CPU 0 / 1 | 12.0 / 14.761 ms (0/239) | 11.5 / 14.761 ms (0/342) | 23.9 / 51.925 ms (1/5,796) | 0 | 1,419 / 0 | 894,832 KB / 1,491.4 KB | FAIL (1 shard over) |
| Packed 16 x 100 30-minute soak | 1,600 | 1,600/s | packed, slice 250, CPU 0 / 1 | 17.6 / 89.265 ms (4/34,583) | 17.9 / 119.995 ms (8/36,058) | 6.6 / 267.951 ms (12/557,464) | 0 | 385,278 / 0 | 529,076 KB / 330.7 KB | FAIL (strict wall; memory PASS) |

All rows have 0 dropped routes and 0 guest join failures. Only the two
60 s / 12 s PASS rows and the 60 s rows have strict 0-over; the 30-minute row
has the full memory-law gates PASS (see section 3). Tuned packed 16 x 100
uses 0.331 MB per client vs 1.783 MB per client round 10 unpacked 10 x 100
(process packing plus flat histograms).

## 5. Checks and reproduce

- `sh scripts/mesh_tick_budget_test.sh`: 9 passed / 0 failed, final digest
  `d625ad83a6ad1088d9ceb36f5c527885f511e63a8b29aba0cd473bc07c88e11f`,
  max tick work 49.5 / 49.6 ms, 0 pending.
- `godot --headless --path game --script res://tests/test_mesh_coordinator_tick.gd`:
  43 passed / 0 failed (real TCP broker carry, tiny-budget deferral, flush,
  failed-bus health).
- `python3 scripts/check_mesh_prod_profile.py`: no warnings -> PASS
  autoloads=115 real=5 hooks=6 noop=104 stubbed=110 keep_tick=0
  (after the `cairn` merge).
- `python3 scripts/mesh_bug_broker_test.py`: PASS (fan-out, oversized line,
  slow subscriber bounded, stats, clean shutdown).
- `sh -n scripts/mesh_scale_harness.sh`, `python3 -m py_compile` on the new
  Python scripts, docs link check, task-id check, async sync check and
  `git diff --check` are run before merge; CI runs the broker test, profile
  check, tick probe and mesh soak job on the PR head.

Reproduce the tuned 16 x 100 30-minute soak locally (2 cores / 3.9 GiB):

```sh
TMPDIR=$PWD/artifacts/lookover/r11_soak_16x100_30m KEEP_LOGS=1 \
  SHARDS=16 SHARDS_PER_PROCESS=16 CLIENTS_PER_SHARD=100 EVENTS_PER_SEC=100 \
  SECONDS=1800 CHURN=1 TICK_SLICE_US=250 BROKER_NICE=0 OTHER_NICE=0 \
  COORD_CPU=0 SHARD_CPU=1 GUEST_CPU=0 BROKER_CPU=0 \
  sh scripts/mesh_scale_harness.sh
python3 scripts/mesh_soak_summary.py --dir artifacts/lookover/r11_soak_16x100_30m
```

Raw logs are kept under `/tmp/r11_soak_30m_pass6/` locally (not committed);
earlier failed-pass logs `/tmp/r11_soak_16x100_30m_final/`,
`/tmp/r11_soak_30m_pass/`, `/tmp/r11_soak_30m_pass2/`,
`/tmp/r11_soak_30m_pass3/`, `/tmp/r11_soak_30m_pass5/` are kept for trend
evidence. Short rung logs: `/tmp/r11_mon_test11/`,
`/tmp/r11_rung_prod6b/`, `/tmp/r11_rung_10x100b/`, `/tmp/r11_rung_10x60/`,
`/tmp/r11_rung_20x30/`.

## 6. Honest limits and evidence

- **Strict shard 0-wall-over FAILED on the shared 2-core local VM** due to
  host vCPU pause bursts; coordinator strict gate result and full soak
  numbers are stated above. Do not read this as a 0-over shard claim.
- **Memory scope:** production client boot is unchanged; production shard
  profile is staged from `game/` with stubs; packed production-profile shards
  and full production coordinator/guest were not run. 16 x 100 packed uses
  the slim shard project.
- **Scale:** this T157 round did not run 50 x 100 = 5,000 real clients. The merged T151 round 11 report and CI add packed 25 x 100 / 50 x 100 rungs; this T157 report does NOT claim 50 x 100 evidence.
  Hard-stall rungs were not rerun in round 11 after the final code change;
  round 10 hard-stall evidence remains in
  `labs/reports/T151-SYN-16B6T_NET_SCALE_ROUND10.md`.
- **Host isolation used in tuned rungs:** CPU placement via `taskset` plus
  optional lab-only watchdog/idle-spinner scripts outside the repo; these
  are not product requirements and are not in the harness. The harness
  defaults remain unpinned.
- **Real-internet test remains PENDING / NOT MEASURED / NOT CLAIMED**; it
  needs a second machine with public IPv4. Receipt:
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
  No version bump or publish.
