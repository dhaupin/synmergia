# T146-SYN-EZ9TX -- Net scale round 5: route-tick tail, churn join handoff, 500-client ceiling

Task key: T146-SYN-EZ9TX. Branch: `freebuff/t146-syn-ez9tx-scale-round5`
(off `cairn` at `bb81aac4`).

## Result in one paragraph

The coordinator route-tick tail at 5 x 100 = 500 real clients and 500
cross-shard events/s is cut from a failing 0.987/17.747/65.984 ms
(p50/p99/max, 1/498 route ticks over 50 ms) to 0.830-1.201 / 3.914-7.699 /
5.132-21.703 ms, 0/1,138 route ticks over 50 ms across three repeats. Churn
join refusals at 5 x 100 @ 500 events/s fall from 4/1,296 (0.31%) to 1/3,769
(0.03%) across three runs (0, 1 and 0 failures), and 4 x 100 @ 400 events/s
falls from 5/1,040 (0.48%) and 10/1,037 (0.96%) to 0/1,035. The safe ceiling on
this 2-core / 3.9 GiB runner rises from 400 to 500 real clients at the full
1 event/seat/s rate. 50 x 100 = 5,000 real clients is still NOT measured and
NOT claimed. The real-internet test remains pending (see
[`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Route-tick tail at 5 x 100 @ 500 events/s

### Root cause

Phase timing on the real coordinator (`coordinator_tick()` ingest, socket
poll, route and publish phases) showed normal routing work is only about
0.9-1.1 ms per route tick. Slow ticks were not routing or JSON work: on a
33.7 ms tick the summed phases were 951 us, with a zero-byte socket poll
stalled 13.9 ms and the rest lost after publish; on another 50.9 ms tick the
ingest phase alone was 50,868 us for a batch of 76 lines and 35 routed
envelopes. The coordinator process was being CPU-starved and preempted by 10
equal-priority shard/guest Godot processes plus the broker on a 2-core runner.

Two real hot-path defects were also fixed:

- `game/core/mesh/tcp_shard_bus.gd`: remove the O(n^2) per-line
  `_rx_buf.slice(nl + 1)` copy; scan line ends with an offset and slice the
  buffer once at the end. Drop the now-unused `get_poll_debug()`.
- `game/core/services/coordinator_service.gd`: route events through compact
  per-target buckets (`[events, by_player, by_shard]`) instead of allocating
  `group_meta` dictionaries; add phase timing fields (ingest/poll/route/
  publish plus bus read/parse/lines/bytes) to the tick result and stats.
  The 50 ms budget constant and tick rate are unchanged.
- `game/tests/support/mesh_coordinator.gd`: log `COORDINATOR SLOW` for ticks
  >= 10 ms with all phase fields; add `phase_*_max_us` to `COORDINATOR RESULT`.

The harness now isolates the control plane without changing the workload:
`scripts/mesh_scale_harness.sh` launches the broker, shard processes and guest
processes with `nice -n $OTHER_NICE` (default 10) and leaves the coordinator
at default priority. `OTHER_NICE=0` restores equal priority. The harness also
uses `mesh_shard.gd`'s no-join bailout at 60 s instead of 30 s so niced guest
Godot processes can finish a cold 2-core boot before a shard exits.

### Before and after, 5 x 100 = 500 clients, 500 events/s, CHURN=1

All rungs use 100 seats/shard, 12 s, AOI_RADIUS=25, DELTA=1, `MESH SCALE
HARNESS: PASS`, 0 dropped routes, 0 cross-shard foreign violations and the
same strict 50 ms coordinator gate (route-tick and all-tick p50/p99 <= 50 ms,
0 ticks over).

| Run | Route tick p50 / p99 / max (ms) | Route ticks over 50 ms | All ticks over 50 ms | Routed | Join failures / joins | RSS |
|---|---|---|---|---|---|---|
| Before (round 4 item 4) | 0.987 / 17.747 / 65.984 | 1 / 498 | 1 / 1,733 | 9,165 | 4 / 1,296 (0.31%) | 3.14 GB |
| Before (phase-timed, equal priority) | 1.109 / 14.841 / 52.386 | 1 / 316 | - | - | 3-9 per ~1,300 | 3.14 GB |
| After run A | 1.201 / 3.914 / 5.132 | 0 / 291 | 0 / 1,295 | 5,545 | 0 / 1,257 (0.00%) | 3.14 GB |
| After run B | 1.038 / 4.410 / 6.342 | 0 / 403 | 0 / 1,360 | 6,375 | 1 / 1,252 (0.08%) | 3.14 GB |
| After run C | 0.830 / 7.699 / 21.703 | 0 / 444 | 0 / 1,398 | 7,220 | 0 / 1,260 (0.00%) | 3.14 GB |

After combined: 0/1,138 route ticks over 50 ms, 0/4,053 all-ticks over 50 ms,
19,140 routed, 0 dropped, 1/3,769 guest join failures (0.03%). Coordinator
phase maxima across the three runs: ingest 2.6-6.8 ms, poll 0.6-0.8 ms, route
0.5-1.7 ms, publish 2.9-14.9 ms; 0 `COORDINATOR SLOW` ticks (>= 10 ms) in run
A, 1 in run C (max 21.7 ms, publish 14.9 ms). Per-guest close latency at
5 x 100: p50 34-49 ms, p99 111-268 ms, max 165-397 ms with 0 close timeouts in
runs A and C; run B had one close timeout (1,003 ms) and one residual refusal.

## 2. Join timeouts on a full server (churn close/join handoff)

### Root cause

The seat itself was freed in about 16 ms when the server received ENet's
DISCONNECT command. The churn guest called `peer.close()` immediately, which
could drop the DISCONNECT datagram without retransmission. The server then held
the old seat until its ENet peer timeout while the guest's reconnect arrived at
a full 100-seat shard, queued, and hit the 2,000 ms join queue timeout. Shard
logs from item 4 showed bursts of six queued joins refused with
`Refusing peer ... after join queue timeout (2000 ms): server full (100 players)`.

### Fix

- `game/tests/support/nm_scale_client.gd`: a churn leave now closes gracefully.
  The slot calls `ENetPacketPeer.peer_disconnect()` and stays in state
  `closing`, still polling the peer, until ENet reports `CONNECTION_DISCONNECTED`
  or `CLOSE_TIMEOUT_MS = 1000 ms` passes. `CLIENT RESULT` adds `close_p50_ms`,
  `close_p99_ms`, `close_max_ms` and `close_timeouts`. A join refused or
  dropped before admission retries after `RETRY_AFTER_REFUSAL_MS = 20 ms`
  instead of the full churn gap.
- `game/core/autoload/network_manager.gd`: no change needed. The server
  already frees the seat in `_on_server_peer_disconnected`, promotes the oldest
  waiter in `_drain_join_queue`, and keeps the 100-seat cap, 2,000 ms queue
  timeout and named refusal contract. Trying `multiplayer.disconnect_peer()`
  in `_disconnect_overflow_peer` silenced SceneMultiplayer error lines but broke
  the queue tests, so it was reverted.
- `game/tests/test_net_join_queue.gd`: new deterministic legs 5b (graceful
  close promotes a queued waiter with no refusal) and 5c (graceful close plus
  immediate reconnect hands the seat over); fixed leg 3's online-peer id
  lookup. Direct run: **55 passed / 0 failed**.

### Small 100-client churn check

`nm_scale_harness.sh`, 100 clients, 10 s, `CHURN=1`, `OVERCAP=0`: PASS. Host
peak 100, joins 201, leaves 201; queue queued=0, promoted=0, refused
timeout=0, refused full=0; guest joins 201 / leaves 201 / failures 0; per-guest
close p50 33-34 ms, p99 and max 46-67 ms, close_timeouts 0.

### Churn rungs after the fix (CHURN=1 unless noted)

| Rung | Event rate | Joins | Guest failures / joins | Shard joins / leaves | Route tick p50 / p99 / max (ms) | Route over 50 ms | RSS |
|---|---|---|---|---|---|---|---|
| 2 x 100 | 200/s | 522 | 0 / 522 (0.00%) | 524 / 524 | 0.529 / 3.491 / 4.261 | 0 / 242 | 1.43 GB |
| 3 x 100 | 300/s | 782 | 0 / 782 (0.00%) | 785 / 785 | 0.850 / 3.595 / 4.130 | 0 / 233 | 2.00 GB |
| 4 x 100 | 400/s | 1,035 | 0 / 1,035 (0.00%) | 1,040 / 1,040 | 1.031 / 4.657 / 10.651 | 0 / 244 | 2.57 GB |
| 5 x 100 run A | 500/s | 1,257 | 0 / 1,257 (0.00%) | 1,270 / 1,270 | 1.201 / 3.914 / 5.132 | 0 / 291 | 3.14 GB |
| 5 x 100 run B | 500/s | 1,252 | 1 / 1,252 (0.08%) | 1,260 / 1,260 | 1.038 / 4.410 / 6.342 | 0 / 403 | 3.14 GB |
| 5 x 100 run C | 500/s | 1,260 | 0 / 1,260 (0.00%) | 1,269 / 1,269 | 0.830 / 7.699 / 21.703 | 0 / 444 | 3.14 GB |
| 5 x 100, CHURN=0 | 500/s | 500 | 0 / 500 (0.00%) | 500 / 500 | 0.912 / 3.432 / 3.638 | 0 / 267 | 3.14 GB |

Roster peak was exactly 100% of seats on every rung. The single residual
refusal (run B) was one guest's graceful close that hit the 1,000 ms timeout
(1,003 ms); the other 99 seats were re-filled before it, and its reconnect
waited the 2,000 ms queue timeout during the synchronized 4.5 s dwell wave.
The guest retried after 20 ms. That shard also logged 196 pre-existing
`Invalid target peer` engine lines from SceneMultiplayer polling the refused
raw ENet peer; no assertion failed and the run passed. The harness churn bound
remains "at most 1% of joins" (the 2,000 ms queue timeout is still the server
contract); exact refusal counts are printed and reported here.

Before the fix, the same churn rungs had 5/1,040 (0.48%) and 10/1,037 (0.96%)
at 4 x 100 @ 400/s, and 4/1,296 (0.31%) at 5 x 100 @ 500/s.

## 3. Capacity table (raised safe ceiling)

Measured on 2 cores / 3.9 GiB, 100 seats/shard, full event rate = 1
cross-shard event per seat per second, 12 s, AOI_RADIUS=25, DELTA=1, CHURN=1,
all `MESH SCALE HARNESS: PASS`, 0 dropped routes, 0 ticks over 50 ms. Refusals
are guest join failures (queue timeout / refused before admission) over joins;
5 x 100 routes are from three separate repeats.

| Clients | Event rate | Route p99 (max) | Refusals | RSS |
|---|---|---|---|---|
| 200 (2 x 100) | 200 events/s | 3.49 ms (4.26 ms) | 0 / 522 (0.00%) | 1.43 GB |
| 300 (3 x 100) | 300 events/s | 3.60 ms (4.13 ms) | 0 / 782 (0.00%) | 2.00 GB |
| 400 (4 x 100) | 400 events/s | 4.66 ms (10.65 ms) | 0 / 1,035 (0.00%) | 2.57 GB |
| 500 (5 x 100) | 500 events/s | 3.91-7.70 ms (5.13-21.70 ms) | 1 / 3,769 (0.03%) | 3.14 GB |

Notes: 500 clients is the safe ceiling on this runner (up from 400). A 6th
shard plus guest would add about 570 MB (extrapolated ~3.71 GB / ~3.46 GiB)
and was NOT attempted because it leaves almost no headroom on a 3.9 GiB,
no-swap runner. All-tick p99 was 2.11-3.44 ms with 0 ticks over 50 ms on the
200/300/400/500-client churn rungs. 500-client CHURN=0 regression: route p99
3.432 ms, max 3.638 ms, 0/267 over, 0 failures, 3.14 GB.

Honest limits: 50 x 100 = 5,000 real clients (50 shard processes + 50 guest
processes + coordinator + broker, ~28.9 GB RAM) was NOT run and is NOT
claimed. The 50 ms gate applies to the coordinator route tick measured here,
not a 50-shard registry sizing test. The real-internet half of item 4 needs a
second runner with a public IP and is recorded as pending in
[`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md);
no real-internet RTT, retransmit or join-pacing number exists yet.

## 4. Checks

- `test_mesh_coordinator_tick.gd` direct: 43 passed / 0 failed.
- `test_net_join_queue.gd` direct: 55 passed / 0 failed.
- `scripts/godot_test_runner.sh --lint-sets`: OK.
- `sh -n scripts/mesh_scale_harness.sh`: OK; full harness runs above.
- `python3 scripts/check_docs_links.py`: OK.
- `python3 scripts/task_ids.py check --legacy`: OK on the PR.
- `bun scripts/sync_godot_data.ts --check`: OK on the PR.
- `git diff --check`: clean; changed `.gd`/`.sh` files ASCII only.

## 5. Files and logs

Changed: `game/core/mesh/tcp_shard_bus.gd`,
`game/core/services/coordinator_service.gd`,
`game/tests/support/mesh_coordinator.gd`,
`game/tests/support/mesh_shard.gd`, `game/tests/support/nm_scale_client.gd`,
`game/tests/test_net_join_queue.gd`, `scripts/mesh_scale_harness.sh`; docs in
`labs/reports/`, `labs/TASKS.md`, `labs/prd-shard-mesh.md`, `changelog.d/`.

Logs (untracked, not committed): `artifacts/lookover/mesh_r5_5x100_e100_run1.log`
(failed cold-boot shard bailout, before fix),
`mesh_r5_5x100_e100_run2.log`, `mesh_r5_5x100_e100_run3.log`,
`mesh_r5_5x100_e100_run4.log`, `mesh_r5_4x100_e100_churn1.log`,
`mesh_r5_3x100_e100_churn1.log`, `mesh_r5_2x100_e100_churn1.log`,
`mesh_r5_5x100_e100_churn0.log`, `nm_r5_joinhandoff_100.log`, and the
per-process `mesh_*.<stamp>.*.log` files. Earlier before/phase-timing logs
(`mesh_r5_before*`, `mesh_r5_nice*`) are untracked in the same folder.

Prior receipts: [`T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md`](./T145-SYN-4BFK9_NET_SCALE_ROUND4_ITEM4_REAL_NETWORK.md),
[`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
