# T147-SYN-FJ4ZX -- Net scale round 6: memory per client, 250/300 seats per shard, engine noise

Task key: T147-SYN-FJ4ZX. Branch: `freebuff/t147-syn-fj4zx-scale-round6`
(off `cairn` at `19e0d891`).

## Result in one paragraph

500 real clients across 5 x 100 shards now use **1.87 GB** instead of 3.14 GB,
**3.74 MB/client instead of 6.29 MB/client**, because the scale guest processes
run in a minimal Godot project with no game autoloads and one combined guest
process holds the peers for all shards. A 6 x 100 rung also passes at 2.16 GB,
so a 6th shard fits on this runner. One shard holds 250 or 300 real ENet seats
with 0 refusals: 2 x 250 @ 500 events/s has route-tick p99 4.45 ms, shard-tick
p99 44.9 ms and 1.01 GB RSS; 1 x 300 @ 300 events/s (self-routed, not
cross-shard) has route-tick p99 3.64 ms, shard-tick p99 43.5 ms and 0.72 GB.
The scoped-broadcast per-seat cost was made near-linear (spatial row index,
single-pass state build, delta scan skip), and both engine noise signatures
(`Invalid target peer`, `Unable to send packet`) are 0 and harness-gated.
50 x 100 = 5,000 real clients is still NOT run and NOT claimed. The
real-internet test stays pending
([`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md)).

## 1. Memory per client

### What each process kept

- A minimal headless Godot project (no autoloads) is ~133 MB RSS: ~101.6 MB
  shared file-backed engine/library pages plus ~31 MB anonymous memory.
- A full `--path game` headless process is ~285 MB RSS: **108 autoloads, 902
  resources, ~105 MB static memory**, and about 152 MB more anonymous memory
  than the minimal project. `DataService` alone loads the boot categories plus
  259 skills, 32 enemies, 19 zones, 3 territories, 40 achievements, 27 titles,
  13 gate rules and 3 signs at boot.
- Shard per-seat state is tiny: static memory grew ~5.4-7 KB/peer from 0 to
  300 connected peers (AOI baselines ~4.4 KB/peer at 300 seats, ~1.3 MB total)
  and shard RSS stayed flat at 285.2-286.1 MB across 0/1/100/250/300 peers.
  The waste was the **five full-project guest processes**, not the shard peer
  state.

### Fix

- New minimal guest project `game/tests/support/scale_guest/project.godot` (no
  game autoloads, no data tables). The real `nm_scale_client.gd` runs from the
  absolute script path: `godot --headless --path game/tests/support/scale_guest
  --script <abs>/game/tests/support/nm_scale_client.gd -- ...`.
- `nm_scale_client.gd` gains `--targets=PORT:COUNT,PORT:COUNT,...` so **one**
  guest process holds peers for several shard ports. Churn, graceful close,
  20 ms refusal retry, RTT and close telemetry are unchanged. Existing
  `--port/--peers/--index` behavior is byte-compatible for the older harnesses.
- `scripts/mesh_scale_harness.sh` now defaults to the minimal project
  (`GUEST_PROJECT`) and one combined guest (`COMBINED_GUEST=1`, internally
  `--targets=...`); `GUEST_PROJECT=$GAME_DIR COMBINED_GUEST=0` restores the old
  behavior. The summary adds `total_rss_kb` and `per_client_kb`, and still
  prints the coordinator, shard and guest RSS sums.

### Before and after, 5 x 100 = 500 clients @ 500 events/s, CHURN=1, 12 s

| Case | Coordinator RSS | Shards RSS sum | Guests RSS sum | Total RSS | Per client |
|---|---|---|---|---|---|
| Before (round 5: 5 full-project guests) | 286 MB | 1,429 MB | 1,429 MB | **3.14 GB** | **6.29 MB** |
| After (round 6: 1 minimal combined guest, 500 peers) | 285 MB | 1,432 MB | 151 MB | **1.87 GB** | **3.74 MB** |

Three after-repeats: total RSS 1,868,124 / 1,869,528 / 1,868,632 KB
(1.87 GB; per-client 3,736-3,739 KB = 3.74 MB), all `MESH SCALE HARNESS:
PASS`, 0 guest failures, 0 engine-noise lines. This is a 40.6% total reduction
and a 40.5% per-client reduction; the 500-client target (< 2 GB) is met with
about 130 MB headroom before the broker (~2 MB, outside the harness sum).
Guest probe numbers: full-project guest with 1 peer 286,176 KB; minimal guest
with 1 peer 134,552 KB; minimal guest with 500 peers 150,208-151,148 KB
(per-peer marginal ~31-35 KB by slot allocation; active ENet peers measured
~50-100 KB in the read-only audit).

### 6th shard fits

6 x 100 = **600 clients @ 600 events/s**, CHURN=1, 12 s: PASS. Joins 1,577,
leaves 1,584, guest failures 0, shard joins/leaves 1,582/1,582, roster peak
600, routed 7,160, dropped 0, route-tick 1.491/6.498/8.222 ms 0/236 over,
all-tick 0/762 over; shard tick p50 13.0 ms / p99 42.2 ms / max 72.3 ms
(8/1,806 over 50 ms); **RSS 2.16 GB (2,158,504 KB), per client 3.60 MB**;
engine noise 0. This confirms the 6th shard fits on the 2-core / 3.9 GiB
runner.

## 2. More seats per shard

### Support

- Production defaults are unchanged: `GameConfig.Network.MAX_PLAYERS = 100`.
  `mesh_shard.gd` accepts `--seat_cap=<n>` (harness max 512) and overrides
  `NetworkManager.MAX_PLAYERS` in that test shard process before `start_server`;
  the firewall is configured for `cap + 16`. `SHARD RESULT` adds `base_cap`
  and `routed_same_source`.
- `mesh_scale_harness.sh` allows `CLIENTS_PER_SHARD` up to `HARNESS_MAX_SEATS=512`
  and checks each shard advertises the requested cap.
- `SHARDS=1` is supported as a **self-routed** rung: the single shard targets
  itself, the real coordinator still resolves and routes every request, and
  the harness labels it `self_routed=1` and checks `routed_same_source` (never
  claims cross-shard traffic). `SHARDS>=2` keeps the strict foreign-source
  cross-shard check.
- `_peer_pos` uses a unique square-ish grid: `slot = peer_id % cap`, columns
  `ceil(sqrt(cap))` (10x10 for 100 seats, 16x16 for 250, 18x18 for 300), so
  seats above 100 get unique positions instead of repeating the first 100.
  Target-player routing uses `% cap`; the grid width is cached per shard.

### Per-shard cost that grew too fast, and the fix

The 20 Hz scoped broadcast was O(peers x rows): every peer tested every diff
row to build its AOI view. At 100 seats that was ~10k distance checks per tick;
the shard tick p50 was ~9-11 ms with live peers. The fix:

- `NetworkManager.broadcast_world_state_scoped` builds ONE spatial row index
  per tick (cells sized just above `aoi_radius`, anchored rows bucketed once,
  global/unanchored rows kept separately). Each peer checks only its 3x3
  neighbour cells and filters by the same exact squared-distance test, sorted
  by original row index, so visible rows, order, delta baselines, template/JSON
  cache and wire payloads are unchanged.
- `scoped_delta_rows` no longer builds a separate `seen` set, and skips the
  removal scan when no path is new and the visible/baseline sizes match.
- `mesh_shard.gd` builds payload rows, peer views and row anchors in one pass
  (each seat position computed once per tick instead of three times) and
  caches the grid width.
- `broadcast_world_state_scoped` caches the ENet server peer once and checks
  each peer's ENet receive state inline (see section 3).

Microbenchmark (pure visibility+delta, 301 rows, 20 ticks): 100 seats
8,867 -> 3,397 us (2.6x); 250 seats 42,922 -> 8,886 us (4.8x); 300 seats
56,023 -> 10,781 us (5.2x). A real-server broadcast probe (changing the global
row every tick so every peer sends) measured p50 6.06 ms at 100 seats, 17.13
ms at 250 and 21.46 ms at 300. In the real mesh, the first 2 x 250 run after
the spatial index but before the single-pass/delta-skip changes had shard tick
p50 14.8 ms / p99 54.5 ms / 16/910 over 50 ms; after those changes 2 x 250 has
p50 6.1-8.1 ms / p99 44.9-46.0 ms / 3-5/970-1,045 over.

### Final rungs at full event rate (1 cross-shard event/seat/s, 12 s)

All rungs are CHURN=1, `MESH SCALE HARNESS: PASS`, 0 dropped routes, 0 engine
noise, roster peak = 100% of seats unless noted. "Route p99" is coordinator
route-tick p99; "Shard p99" is the worst shard's tick p99; "over" counts shard
ticks over 50 ms (the harness prints this; the strict 50 ms gate is on the
coordinator route/all ticks, which held 0 over on every rung).

| Rung | Clients | Total event rate | Route tick p50 / p99 / max (ms) | Shard tick p50 / p99 / max (ms) | Shard over 50 ms | Guest refusals / joins | RSS | Per client |
|---|---|---|---|---|---|---|---|---|
| 5 x 100, CHURN=1 | 500 | 500/s | 1.263 / 5.770 / 7.187 | 10.7 / 34.8 / 53.5 | 1 / 1,511 | 0 / 1,320 (0.00%) | 1.87 GB | 3.74 MB |
| 2 x 250, CHURN=1 | 500 | 500/s | 0.910 / 4.454 / 6.166 | 8.1 / 44.9 / 62.9 | 5 / 1,045 | 0 / 1,246 (0.00%) | 1.01 GB | 2.02 MB |
| 1 x 300, CHURN=1, self-routed | 300 | 300/s | 0.721 / 3.642 / 6.484 | 5.2 / 43.5 / 66.8 | 4 / 484 | 0 / 762 (0.00%) | 0.72 GB | 2.39 MB |
| 6 x 100, CHURN=1 | 600 | 600/s | 1.491 / 6.498 / 8.222 | 13.0 / 42.2 / 72.3 | 8 / 1,806 | 0 / 1,577 (0.00%) | 2.16 GB | 3.60 MB |
| 5 x 100, CHURN=0 | 500 | 500/s | 1.128 / 5.439 / 11.728 | 8.3 / 25.6 / 52.8 | 1 / 1,556 | 0 / 500 (0.00%) | 1.87 GB | 3.74 MB |

Repeat notes: 5 x 100 CHURN=1 repeated 3 times with 0/1,320-1,321 failures,
route-tick p99 4.20-6.17 ms, total RSS 1.868-1.870 GB, engine noise 0 on the
final run (the two earlier repeats ran before the last disconnect guard and
logged 3-11 `Unable to send packet` lines, no `Invalid target peer`).
2 x 250 repeated twice after the broadcast spatial index: run 1 (before the
single-pass/delta-skip changes) had shard p99 54.5 ms / 16/910 over, run 2
had p99 46.0 ms / 3/970 over; the final run above is p99 44.9 ms / 5/1,045.
1 x 300 repeated twice: route-tick p99 2.91-3.64 ms, shard p99 38.8-43.5 ms;
both are self-routed rungs, 6,225-6,600 routes returned to the same shard
(foreign=0, same_source=all), **NOT cross-shard traffic**. 2 x 250 is real
cross-shard traffic (foreign=all received). Shard tick p99 is under 50 ms on
all final rungs, but individual shard ticks still exceed 50 ms (max 53-72 ms)
under 2-core contention; this is reported, not hidden, and there is no shard
tick gate in the harness (the 50 ms gate is on the coordinator tick).

## 3. Engine log noise

Two separate causes were fixed in `game/core/autoload/network_manager.gd`:

- **`Invalid target peer` (the 196 lines after a refused peer).**
  `_disconnect_overflow_peer` used raw `ENetMultiplayerPeer.disconnect_peer(id,
  true)`. In Godot 4.7 that force-erases the raw peer without emitting
  `peer_disconnected`, so SceneMultiplayer kept the id in its peer set and
  later polls sent to the dead target. It now checks `multiplayer.get_peers()`
  and calls `SceneMultiplayer.disconnect_peer(id)` (skip when the peer already
  left), which drops the id first and queues a graceful ENet disconnect.
  `start_server` also sets `multiplayer.server_relay = false`: all Synmergia
  RPCs are server<->client via NetworkManager, and the relay's ADD_PEER
  broadcasts to peers in disconnect handshake were the source of
  `Unable to send packet` floods under churn. `test_net_join_queue.gd` adds
  assertions that both queue-full and timed-out refused peers leave
  `SceneMultiplayer.get_peers()` (57 passed / 0 failed; the old code fails
  those 2 assertions and logs 16 `Invalid target peer` lines).
- **`Unable to send packet on channel 0, max channels: 0` during state
  broadcast.** A peer closing gracefully stays in `connected_peers` until
  `peer_disconnected`, but its ENet packet peer is already in the disconnect
  handshake. `_peer_can_receive(peer_id)` now requires a present ENet packet
  peer in `ENetPacketPeer.STATE_CONNECTED`; the scoped broadcast and send
  helpers skip peers that cannot receive, without advancing their baselines or
  stats. The focused 30-peer churn probe (360 ticks, 6 graceful-close waves)
  logs 0 `Unable to send packet` and 0 `Invalid target peer` lines.

Harness: `scripts/mesh_scale_harness.sh` now scans the coordinator, broker,
shard and guest logs for both signatures, prints `[meshscale] engine_noise:
invalid_target_peer=N unable_to_send_packet=N total=N`, and has a strict PASS
check requiring total=0. Every final rung above printed 0/0/0. The harness
header and this report explain both lines and the guards that keep them at 0.

## 4. Honest limits and what was not run

- **50 x 100 = 5,000 real clients was NOT run and is NOT claimed.** Largest
  measured rung is 6 x 100 = 600 clients at 600 events/s (2.16 GB). 7 x 100
  and larger were not run.
- **1 x 300 is self-routed, not cross-shard.** It exercises the real
  coordinator route tick and the real 300-seat shard, but every route returns
  to the same shard (`foreign=0`, `same_source=all`); the harness labels it
  `self_routed=1` and does not claim a cross-shard foreign-source check.
- **2 x 250 is real cross-shard traffic** (`foreign=all received`) and passes
  the strict 50 ms coordinator gate; shard ticks have p99 under 50 ms but
  individual spikes over 50 ms as listed.
- Production `GameConfig.Network.MAX_PLAYERS` stays 100; 250/300 seats are a
  per-harness-shard override (`--seat_cap`) verified by the `base_cap=100`
  field. The production default cap was not changed.
- Earlier 2 x 100, 3 x 100 and 4 x 100 rungs were NOT rerun this round; their
  round 5 numbers stand in
  [`T146-SYN-EZ9TX_NET_SCALE_ROUND5.md`](./T146-SYN-EZ9TX_NET_SCALE_ROUND5.md)
  and their old-guest RSS is superseded by the round 6 harness.
- The round 4 item 4 real-internet test still needs a second runner with a
  public IP. It remains PENDING / NOT MEASURED / NOT CLAIMED in
  [`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md);
  no real-internet RTT, retransmit or join-pacing number exists.

## 5. Checks

- `test_mesh_coordinator_tick.gd`: 43 passed / 0 failed.
- `test_net_join_queue.gd`: 57 passed / 0 failed.
- `test_net_aoi_scope.gd`: 65 passed / 0 failed (15 new spatial-vs-brute-force
  equivalence assertions at radii 25/10/1 across a 300-seat grid).
- `test_net_limits.gd`: 52 passed / 0 failed.
- `scripts/godot_test_runner.sh --lint-sets`: OK (832 names declared, 885
  runnable tests on disk, 53 pinned untriaged).
- `sh -n scripts/mesh_scale_harness.sh`: OK; final harness rungs above ran on
  this branch (5x100 x3, 2x250 x3, 1x300 x2, 6x100, 5x100 CHURN=0).
- `git diff --check`: clean; changed `.gd`/`.sh` and docs ASCII only.
- `python3 scripts/check_docs_links.py`, `python3 scripts/task_ids.py check
  --legacy`, `bun scripts/sync_godot_data.ts --check` and CI run on the PR.

## 6. Files and logs

Changed/new: `game/core/autoload/network_manager.gd`,
`game/tests/support/mesh_shard.gd`, `game/tests/support/nm_scale_client.gd`,
`game/tests/support/scale_guest/project.godot` (new),
`game/tests/test_net_aoi_scope.gd`, `game/tests/test_net_join_queue.gd`,
`scripts/mesh_scale_harness.sh`; docs in `labs/reports/`, `labs/TASKS.md`,
`labs/prd-shard-mesh.md`, `changelog.d/`.

Logs (untracked, not committed) in `artifacts/lookover/`:
`mesh_r6_5x100_e100_churn1_a.log`, `_b.log`, `_c.log`,
`mesh_r6_5x100_e100_churn0.log`, `mesh_r6_2x250_e250_churn1.log`,
`_b.log`, `_c.log`, `mesh_r6_1x300_e300_churn1.log`, `_b.log`,
`mesh_r6_6x100_e100_churn1.log`, `mesh_r6_smoke_2x2.log`,
`mesh_r6_smoke_1x2.log` and the per-process `mesh_*.<stamp>.*.log` files.
Memory audit probes are in `/tmp/t147_shard_probe/`.

Prior receipts:
[`T146-SYN-EZ9TX_NET_SCALE_ROUND5.md`](./T146-SYN-EZ9TX_NET_SCALE_ROUND5.md),
[`T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md`](./T145-SYN-4BFK9_REAL_INTERNET_PENDING_RECEIPT.md).
