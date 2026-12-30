# T144-SYN-EMGD9 -- scale round 4 item 3: 50-shard x 100-seat mesh receipt (bounded rung on a 2-core / 3.9 GiB runner)

Task key: `T144-SYN-EMGD9`. Branch `freebuff/t144-syn-emgd9-scale-round4-item3-mesh-receipt`
off `cairn` at `1d344753`.

Round 3's report ("What scale round 4 should be", item 3) asked for the real
topology receipt: 50 shards x 100 seats = 5000 players, with shard fan-out,
real cross-shard routing, and a Coordinator tick budget. This round builds
that mesh harness and the routing behind it: a Python TCP mesh broker, a
`tcp` ShardBus transport, a budgeted `CoordinatorService.coordinator_tick()`,
and real shard and coordinator processes that exchange routed events across
process boundaries.

This runner has 2 cores and 3.9 GiB RAM. The full 50 shards x 100 = 5000 real
client topology is built in the harness but was NOT run here, and no
5000-client number is claimed. The largest real-client rung measured is
**4 shard processes x 100 = 400 real ENet clients**, plus a **5000
cross-shard events/s** target-rate run on 2 shards x 100 = 200 real clients
(5000 events/s is the 50 shards x 100 players x 1 cross-shard event/s target
event rate). The runner limit and exactly what was not measured are in the
sections below.

## Machine

| Item | Value |
|---|---|
| CPU | 2 cores, AMD Ryzen 7 3800X (virtual) |
| RAM | 3.9 GiB (~3.5 GiB available) |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, `--headless` |
| Network | loopback ENet (UDP) per shard; loopback TCP mesh broker |
| Processes | per rung: 1 Python broker + 1 coordinator + N shard servers + N guest processes (one guest per shard holds 100 ENet peers) |
| Date | 2026-12-30 |

## What changed

### Mesh broker (`srv/mesh-broker/main.py`, new)

A Python 3 stdlib-only TCP sidecar (`ThreadingTCPServer`, line-delimited
JSON, lock-protected topic registry). Env `MESH_BROKER_HOST` (default
`127.0.0.1`) and `MESH_BROKER_PORT` (default `8095`). Client operations:
`{"op":"hello","id":...}`, `{"op":"sub","topic":...}`,
`{"op":"unsub","topic":...}`, `{"op":"pub","topic":...,"message":<json>}`
and `{"op":"stats"}`. A publish fans out to every OTHER connection subscribed
to that topic (no echo to the publishing connection) as
`{"topic":...,"message":...}`, one line per subscriber. Dead connections are
dropped. On startup it prints `MESH BROKER READY pid=... host=... port=...`
and shuts down cleanly on SIGTERM/SIGINT. No Redis or other service is
required.

### TCP shard bus (`game/core/mesh/tcp_shard_bus.gd`, new)

A `ShardBus` transport with id `"tcp"`, selected by `SHARD_BUS_BACKEND=tcp`
(reads `MESH_BROKER_HOST` / `MESH_BROKER_PORT`). It is a `StreamPeerTCP`
client of the broker with non-blocking `poll()`: complete newline-delimited
JSON lines are parsed into per-topic inboxes (512-message drain cap, 8 MiB rx
buffer guard), and `poll(topic)` returns only that topic's queued messages.
`publish(topic, message)` writes one `pub` line and returns 1 when the write
was accepted, 0 on transport failure (the broker protocol has no per-publish
ack; actual delivery is proved on the receiving shard). Opening with no
reachable broker fails honestly and reports unhealthy.

### Coordinator routing and tick (`game/core/services/coordinator_service.gd`)

New constants: `ROUTE_TOPIC = "coordinator:route"`,
`SHARD_TOPIC_PREFIX = "coordinator:shard:"`,
`MSG_SHARD_ROUTE = "shard_route"`, `MSG_SHARD_ROUTED = "shard_routed"`,
`COORDINATOR_TICK_BUDGET_MS = 50.0`, `COORDINATOR_TICK_BUDGET_US = 50000`.

- `_bind_bus()` now also accepts `SHARD_BUS_BACKEND=tcp` (falls back to the
  memory bus with a warning when the broker is unreachable) and subscribes
  `ROUTE_TOPIC` ONLY when the container role is `coordinator`.
- `shard_topic(shard_id)` returns `coordinator:shard:<shard_id>`.
- `coordinator_tick()` is one budgeted coordinator tick:
  1. `_ingest_mesh_mail()` folds remote shard registrations into the registry.
  2. Drains `ROUTE_TOPIC` (a single envelope or an Array batch is flattened).
  3. Payload `kind == "roster_add"` / `"roster_remove"` updates
     `_player_shard_map` and `_player_presence` (and the shard player count
     from `payload.count`); these are not routed and do not persist per message.
  4. For each normal route event: if `payload.target_player` is in the roster,
     the target shard comes from the roster (`routed_by = "player"`); else an
     explicit `payload.target_shard` is used when that shard is registered
     (`routed_by = "shard"`); else the event is counted dropped (as is an
     unknown target or a malformed envelope).
  5. Routed envelopes carry `event_type = "shard_routed"`, `source_shard`,
     `target_shard`, `source_entity_id`, the original `payload`,
     `hlc_timestamp` and `routed_by`, and are published to
     `coordinator:shard:<target>`. Envelopes for the same target shard are
     grouped into ONE Array publish per target per tick.
  6. Returns `{routed, dropped, by_player, by_shard, roster, batch, tick_us,
     over_budget}` and accumulates the same counters plus `tick_max_us`,
     `over_budget`, `batch_max`.
- `get_coordinator_stats()` returns `tick_count`, `routed_total`,
  `dropped_total`, `by_player_total`, `by_shard_total`, `roster_messages`,
  `tick_last_us`, `tick_max_us`, `over_budget`, `batch_max`, `budget_ms`,
  `budget_us`, `registered_shards`, `roster_players`, `shard_ids`.
- Existing memory/redis bus selection, `route_event()` and other coordinator
  paths are unchanged.

### Batching note (why the 5000 events/s target rung holds)

The first version published one envelope per event in both directions. At
5000 events/s with 2 shards x 100 = 200 real clients it measured coordinator
p99 25.061 ms, max 67.173 ms and 1/553 ticks over 50 ms (and on a 2 x 8
client probe p99 46.965 ms, 2/507 over). The transport was then batched:
a shard publishes one Array of its tick's route requests to `coordinator:route`
and the coordinator publishes one Array of routed envelopes per target shard
per tick. Per-event resolution, envelopes, counts and drops are unchanged;
only socket writes and JSON parses are grouped. Shards also start emitting
route requests only when full (all expected clients seated), so the
target-rate window is not mixed with join-ramp ticks. With batching the
5000 events/s rung holds: route-tick p99 25.291 ms, max 41.382 ms, 0/248 over
budget (see table).

### Test (`game/tests/test_mesh_coordinator_tick.gd`, new)

Registered as `test_mesh_coordinator_tick` under `[net]` in
`scripts/testsets.conf`: **43 passed / 0 failed**. It spawns the real Python
broker on a private port and proves: TCP bus open/healthy and honest failure
with no broker; round-trip with no echo and per-topic inbox isolation; a
coordinator bound to the TCP bus; `roster_add` consumed through the tick pipe
and mapping the player to its shard; explicit-target routing; roster-resolved
routing; unknown-target drop; an Array batch of two route requests routed
event by event and received intact; the non-target shard receiving nothing;
stats counters (`routed_total`, `dropped_total`, `by_player_total`,
`by_shard_total`, `roster_messages`, `batch_max`, `tick_count`) and the
50 ms / 50000 us budget.

### Harness (`game/tests/support/mesh_shard.gd`, `mesh_coordinator.gd`, `scripts/mesh_scale_harness.sh`, new)

- `mesh_shard.gd`: one REAL shard process. Env `SHARD_ID` matches the CLI
  `--shard_id`; runs the real `NetworkManager` ENet server at the 100-seat cap
  and the real scoped AOI/delta 20 Hz world tick
  (`broadcast_world_state_scoped`, same 10x10 row grid as `nm_scale_host.gd`)
  for its real ENet clients. Lifts the loopback firewall per-IP cap for the
  harness process only. Assigns each admitted peer a player id
  `p_<shard>_<slot>` (join-order slot 0..99) and publishes `roster_add` /
  `roster_remove` to `coordinator:route`. Subscribes ONLY its own
  `coordinator:shard:<id>` topic, drains routed envelopes (flattening Arrays)
  and counts `routed_received`, `routed_foreign` (source != self),
  `routed_by_player_rx`, `routed_by_shard_rx`. While all expected clients are
  seated it emits cross-shard route requests at `--events_per_sec`, alternating
  player-targeted (even seq: `target_player = p_<target_shard>_<seq/2 % 100>`
  plus `target_shard` fallback) and explicit-target (odd seq: only
  `target_shard`), one Array publish per tick. Prints `SHARD READY`,
  `SHARD MEM` and `SHARD RESULT` (seat peaks, joins, shard tick p50/p99/max
  and over-50ms count, routed counters, RSS, wall).
- `mesh_coordinator.gd`: the coordinator process (`START_MODE=coordinator`,
  `SHARD_BUS_BACKEND=tcp`), calls the real `coordinator_tick()` at 20 Hz,
  records all-tick AND route-tick (ticks that processed routed or dropped
  events) p50/p99/max/over-budget, tick gap max, `shards_seen` and
  `roster_peak`; prints `COORDINATOR READY`, `COORDINATOR MEM` and
  `COORDINATOR RESULT`. Exits 300 ms after all expected shards have registered
  and then all unregistered, with `--hold` as fallback.
- `scripts/mesh_scale_harness.sh`: env `SHARDS` (default 2),
  `CLIENTS_PER_SHARD` (100), `SECONDS` (20), `EVENTS_PER_SEC` (cross-shard
  route events per second PER SHARD, default 100), `AOI_RADIUS` (25), `DELTA`
  (1), `CHURN` (0), `MEM_EVERY_MS` (5000), `KEEP_LOGS`, `TMPDIR`. Reads
  `MAX_PLAYERS` from `network_manager.gd` (cap 100); refuses `SHARDS < 2`,
  `CLIENTS_PER_SHARD` outside 1..100 and `EVENTS_PER_SEC < 1`. Picks a free
  TCP broker port and SHARDS free UDP shard ports, starts the broker, the
  coordinator and all shard processes (ring target `shard_<i+1>`), waits for
  all READY + 1 s, launches one real `nm_scale_client.gd` guest per shard
  (100 peers at `CLIENTS_PER_SHARD=100`), waits, then an embedded Python
  summary parses RESULT lines and gates: broker READY; coordinator and every
  shard on `tcp`; every shard cap 100; each shard peak peers ==
  `CLIENTS_PER_SHARD` and sum == total clients; guest joins == total clients
  and 0 failures; `shards_seen == SHARDS` and `roster_peak == total_clients`;
  `emitted == routed + dropped`; `dropped == 0`; `received == routed`;
  `foreign == received`; every shard receives > 0; `by_player > 0` and
  `by_shard > 0`; 0 publish failures; routed >= 40% of
  `SHARDS * EVENTS_PER_SEC * SECONDS`; budget 50000 us; route-tick p50/p99
  <= 50 ms with 0 over; all-tick p50/p99 <= 50 ms with 0 over. Prints
  `[meshscale] target/seats/routing/coordinator tick_us/coordinator
  route-tick_us/shards tick_us/guests/memory` and
  `MESH SCALE HARNESS: PASS|FAIL`.

Full 50-shard command (needs a host with enough RAM; NOT run here):

```
SHARDS=50 CLIENTS_PER_SHARD=100 SECONDS=30 EVENTS_PER_SEC=100 sh scripts/mesh_scale_harness.sh
```

(50 shards x 100 clients/shard; 50 x 100 events/s = 5000 events/s.)

## Routing flow

```
shard A process                 Python TCP broker            coordinator process
  publish coordinator:route  --->  fan out to subscribers  --->  coordinator_tick()
  Array[shard_route envs]          of coordinator:route          ingest mesh mail
                                                                 flatten batch
                                                                 roster_add/remove -> roster
                                                                 resolve target:
                                                                   target_player in roster -> "player"
                                                                   else target_shard registered -> "shard"
                                                                   else drop
                                                                 group per target shard
  coordinator:shard:B        <---  fan out to subscriber   <---  publish Array[shard_routed envs]
  poll own topic only              of coordinator:shard:B        to coordinator:shard:B
  count received/foreign
```

Cross-shard traffic is real and cross-process: shard A -> broker -> coordinator
process -> broker -> shard B. No shard reads another shard's topic and no
loopback client on one shard stands in for the router. The harness proves
every routed event was received by its target shard, every received event came
from a different shard, and both roster-resolved and explicit-target routing
were exercised.

## Measurements

All rungs: `MESH SCALE HARNESS: PASS`, `CHURN=0`, `AOI_RADIUS=25`, `DELTA=1`,
100 seats per shard filled, 0 guest failures, 0 route drops, every routed
event received by its target shard and foreign to it.

| Rung | Real clients | Events/s total | Emitted | Routed | by_player / by_shard | Received = foreign | Coordinator route-tick p50 / p99 / max | Route ticks over / all over | Shard tick p99 max / max | Guest join p99 max | Total RSS |
|---|---:|---:|---:|---:|---|---:|---|---|---|---:|---:|
| 2 x 100 @ 100/s/shard | 200 | 200 | 2,360 | 2,360 | 1,180 / 1,180 | 2,360 | 0.490 / 1.255 / 2.224 ms | 0/236, 0/605 | 19.864 / 28.719 ms | 275 ms | 1.43 GB |
| 3 x 100 @ 100/s/shard | 300 | 300 | 3,525 | 3,525 | 1,736 / 1,789 | 3,525 | 0.753 / 4.689 / 6.161 ms | 0/243, 0/770 | 17.585 / 36.068 ms | 327 ms | 2.0 GB |
| 4 x 100 @ 100/s/shard (largest real-client rung) | 400 | 400 | 4,680 | 4,680 | 2,336 / 2,344 | 4,680 | 0.932 / 3.853 / 6.629 ms | 0/236, 0/939 | 24.662 / 63.504 ms | 379 ms | 2.57 GB |
| 2 x 100 @ 2500/s/shard (5000 events/s target rate) | 200 | 5,000 | 58,875 | 58,875 | 27,713 / 31,162 | 58,875 | 7.876 / 25.291 / 41.382 ms | 0/248, 0/641 | 27.289 / 52.979 ms | 263 ms | 1.43 GB |

Additional per-rung detail (all `SECONDS=12`):

- **2 x 100 @ 200 events/s**: peak 200, joins 200, failures 0; `shards_seen=2`,
  `roster_peak=200`, `roster_messages=400`, `batch_max=66`; coordinator
  all-tick p50 46 us, p99 1.303 ms, max 2.224 ms; tick gap max 68.819 ms;
  shard tick over 50 ms 0/893; guest join p50 max 190 ms, max 275 ms; memory
  coordinator 285,540 KB + shards 572,016 KB + guests 571,908 KB.
- **3 x 100 @ 300 events/s**: peak 300, joins 300, failures 0;
  `shards_seen=3`, `roster_peak=300`, `roster_messages=600`, `batch_max=100`;
  coordinator all-tick p50 44 us, p99 3.049 ms, max 6.161 ms; gap max
  69.240 ms; shard tick p50 max 36.0 us (idle ticks included), over 0/1616;
  guest join p99 max 327 ms, max 327 ms; memory coordinator 285,512 KB +
  shards 857,320 KB + guests 857,528 KB.
- **4 x 100 @ 400 events/s (largest real-client rung)**: peak 400, joins 400,
  failures 0; `shards_seen=4`, `roster_peak=400`, `roster_messages=800`,
  `batch_max=98`; coordinator all-tick p50 42 us, p99 3.188 ms, max 6.629 ms;
  gap max 69.026 ms; shard tick p50 max 34.0 us, over 1/2411 (one shard tick
  over 50 ms; the coordinator budget held); guest join p50 max 216 ms, p99
  max 379 ms, max 379 ms; memory coordinator 285,540 KB + shards 1,143,044 KB
  + guests 1,142,688 KB.
- **2 x 100 @ 5000 events/s target event rate**: peak 200, joins 200,
  failures 0; `shards_seen=2`, `roster_peak=200`, `roster_messages=400`,
  `batch_max=500`; 5000 events/s = the 50 shards x 100 players x 1
  cross-shard event/s target rate; target count for 12 s is 60,000 and 58,875
  were emitted (shards emit only once full, about 11.8 s effective), routed
  exactly, 0 dropped, 58,875 received and foreign; coordinator all-tick p50
  51 us, p99 23.952 ms, max 41.382 ms; gap max 72.090 ms; shard tick p50 max
  9.047 ms, over 1/907; guest join p50 max 157 ms, p99 max 263 ms, max
  263 ms; memory coordinator 285,512 KB + shards 572,128 KB + guests
  571,288 KB.

## Coordinator tick budget

The coordinator runs at 20 Hz; its tick budget is **50 ms**
(`COORDINATOR_TICK_BUDGET_MS = 50.0`, `COORDINATOR_TICK_BUDGET_US = 50000`,
the same 50 ms budget as a world tick). The budget is asserted on two
windows: **route ticks** (ticks that processed at least one routed or dropped
route event, i.e. the loaded target window) and **all ticks** (boot, idle and
drain ticks included).

| Rung | Route ticks | Route-tick p50 | Route-tick p99 | Route-tick max | Route ticks over 50 ms | All-tick p99 | All ticks over 50 ms | Budget holds |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| 2 x 100 @ 200/s | 236 | 0.490 ms | 1.255 ms | 2.224 ms | 0/236 | 1.303 ms | 0/605 | YES |
| 3 x 100 @ 300/s | 243 | 0.753 ms | 4.689 ms | 6.161 ms | 0/243 | 3.049 ms | 0/770 | YES |
| 4 x 100 @ 400/s | 236 | 0.932 ms | 3.853 ms | 6.629 ms | 0/236 | 3.188 ms | 0/939 | YES |
| 2 x 100 @ 5000/s | 248 | 7.876 ms | 25.291 ms | 41.382 ms | 0/248 | 23.952 ms | 0/641 | YES |

At the hardest measured rung (5000 cross-shard route events/s) the coordinator
route-tick p99 is 25.291 ms and the worst single tick is 41.382 ms, under the
50 ms budget with 0/248 ticks over; the all-tick window is also clean
(0/641 over, p99 23.952 ms). The tick gap max on this 2-core runner is
68.8-72.1 ms across rungs: that is the gap between tick launches (main loop
scheduling/CPU contention on 2 cores), not tick work. On the 4 x 100 rung one
shard tick (not the coordinator) went over 50 ms once (1/2411); the
target-rate rung also had 1/907 shard ticks over. The coordinator budget held
on every rung.

## Runner limit: what was measured and what was NOT

**Measured:**

- Real cross-process routing through the coordinator at the target event rate
  (5000 cross-shard events/s) with 2 shard processes x 100 real ENet clients
  = 200 real clients; coordinator route-tick p50 7.876 ms, p99 25.291 ms,
  max 41.382 ms, 0/248 over 50 ms; 58,875 routed, 0 dropped, 58,875 received
  from another shard.
- Real-client mesh ladder of 2, 3 and 4 shard processes each seating 100 real
  ENet clients (200, 300 and 400 real clients) with 100 events/s per shard;
  coordinator budget holds on all three; largest rung 4 x 100 = 400 real
  clients.
- One shared-process coordinator for the whole mesh; all shards advertised
  the 100-seat `NetworkManager` cap and all seats were filled by real ENet
  sockets from guest processes.

**NOT measured (and not claimed):**

- **50 shard processes x 100 = 5000 real clients was NOT run.** Every Godot
  headless process on this tree has a baseline RSS of about 282-287 MB (an
  idle SceneTree script with `--path game` measured 282,272 KB; the
  coordinator 285,512-285,540 KB; shard and guest processes each about
  286 MB). One full 100-seat shard costs two processes (1 shard server + 1
  guest process holding 100 real ENet peers) = about 572 MB, plus the
  coordinator about 285 MB. 50 shards x 100 real clients would need roughly
  50 x 572 MB + 285 MB = **about 28.9 GB RAM**, 101 Godot processes plus the
  broker, on 2 cores. That cannot run on this 2-core / 3.9 GiB runner. A 5th
  100-seat shard adds about 572 MB on top of the measured 2.57 GB for 4
  shards, which exceeds the ~3.5 GiB available, so 5 x 100 was not attempted.
  A full 50 x 100 run needs a host with about 32 GB RAM (and more cores, or
  the shard AOI tick load will contend); the harness accepts `SHARDS=50
  CLIENTS_PER_SHARD=100` unchanged.
- **5000 real clients**: the 5000 events/s target-rate rung used 200 real
  clients on 2 shard processes; the event routing rate is at the 50 x 100
  target rate, the client count is not.
- **50-shard registry sizing**: the measured runs registered 2, 3 and 4
  shards, not 50. Per-event routing is one targeted-topic publish to the
  target shard's topic plus an O(1) roster dictionary lookup (no loop over
  all shards), so per-event cost does not scale with shard count, but the
  50-shard registration/roster/memory effect was not measured.
- **No churn** in the mesh rungs (`CHURN=0`); no long soak; clients are
  loopback ENet sockets (real sockets and real NetworkManager server, not a
  real network); the broker is a single local Python process on the same
  2-core box (it would be a separate service in a deployment); RedisShardBus
  is untouched; no real second host / RTT / retransmits (round 4 item 4).

## Receipts

- `test_mesh_coordinator_tick`: 43 passed / 0 failed (new, `[net]`).
- Focused net batch of 10 named tests: 10 passed / 0 failed (50 s):
  `test_mesh_coordinator_tick`, `test_shard_bus`, `test_shard_mesh_topology`,
  `test_shard_mesh_identity`, `test_mesh_player_routing`,
  `test_net_join_queue`, `test_net_limits`, `test_net_aoi_scope`,
  `test_mesh_command`, `test_shard_tuning`.
- `--lint-sets`: OK (830 names declared, 883 runnable tests on disk, 53 pinned
  untriaged).
- `python3 -m py_compile srv/mesh-broker/main.py`: OK.
  `sh -n scripts/mesh_scale_harness.sh`: OK. `git diff --check`: clean. No
  non-ASCII in changed `.gd` files.
- Mesh harness (`scripts/mesh_scale_harness.sh`): PASS on the tiny
  2 x 8 @ 50 events/s smoke and on all four measured rungs in the table
  (2 x 100 @ 200/s, 3 x 100 @ 300/s, 4 x 100 @ 400/s, 2 x 100 @ 5000/s).
  Logs are in the untracked `artifacts/lookover/` scratch directory.
- `python3 scripts/check_docs_links.py`: OK (377 files).
  `python3 scripts/task_ids.py check --legacy`: OK (109 rows, max T144).
  `sync_godot_data.ts --check` and CI run on the PR.

## Limits and what stays open

- Round 4 item 3 only. Still open from the round 3 "what scale round 4
  should be" list: item 4 real network (second host, RTT, ENet retransmits
  and join pacing over a real link).
- The full 50 shards x 100 = 5000 real-client run remains open until it runs
  on a host with enough RAM and cores; this report claims 400 real clients
  across 4 shard processes plus 5000 routed events/s at 200 real clients,
  not 5000 real clients.
- The broker has no persistence, authentication or backpressure limits yet;
  it is a harness/mesh transport for local processes, not a hardened public
  service. Production mesh fan-out can swap it behind the same ShardBus seam.
