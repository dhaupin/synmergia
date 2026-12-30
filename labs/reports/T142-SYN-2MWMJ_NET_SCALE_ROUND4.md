# T142-SYN-2MWMJ -- scale round 4: per-peer AOI/delta scoped broadcast

Task key: `T142-SYN-2MWMJ`. Branch `freebuff/t142-syn-2mwmj-net-scale-round4`
off `cairn` at `8424c4d1`.

Round 3 fixed the host tick and join tail, but left the bandwidth square: one
serialized snapshot per tick went to every client (952,500 bytes/tick at 100
clients = about 19 MB/s; 10.8 GB over 11 minutes). This round implements item 1
of the round 3 report's "What scale round 4 should be": per-peer AOI/diff
scoping (send only the rows a peer can see) plus per-peer delta compression
(send only rows that changed for that peer), then re-runs the ladder and
measures bytes per tick and guest CPU.

## Machine

| Item | Value |
|---|---|
| CPU | 2 cores, AMD Ryzen 7 3800X (virtual, `Thread(s) per core: 1`) |
| RAM | 3.9 GiB |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, `--headless` |
| Network | loopback ENet (UDP) on 127.0.0.1 |
| Processes | 1 host + guest OS processes (25 peers each, so 4 guests at 100) |

Round 3's report used 4 cores and 15 GiB. Absolute tick, CPU and RSS values
are therefore not directly comparable with round 3. Every before/after pair
below was measured on the SAME box with the SAME harness in the same session.

## What changed

### NetworkManager (`game/core/autoload/network_manager.gd`)

- `broadcast_world_state_scoped(diff_payload, peer_views, row_anchors,
  aoi_radius, delta = true) -> Dictionary` returns `{peers, bytes, chunks,
  rows, rows_full, peer_bytes_max, skipped, mode}` where `bytes` is the total
  serialized payload bytes sent to all peers this tick and `mode` is
  `"aoi_delta"` or `"aoi"`.
  - `peer_views`: `{peer_id: Vector3 | [x, y, z]}`. A connected peer missing
    from `peer_views` falls back to ALL rows (never a blackout).
  - `row_anchors`: `{path: Vector3 | [x, y, z]}`. A row whose path has no
    anchor is GLOBAL and goes to every peer. An anchored row is visible to a
    peer only when its distance to the peer's view is <= `aoi_radius`.
  - `delta = true`: each peer keeps a baseline under `_aoi_baselines`
    (`peer_id -> {path: row JSON}`). The first tick for a peer sends its whole
    visible set; later ticks send only changed/new visible rows plus sorted
    `{"op": "del", "path": ...}` rows for paths that left its view. A peer
    with nothing new is skipped (no packet). `is_full_sync` bypasses delta and
    clears baselines. Pathless rows are always sent and not stored. Baselines
    are pruned in `_on_server_peer_disconnected` and cleared in `stop_server`.
  - `delta = false`: every peer gets its full visible set each tick.
  - Rows travel through the existing `MAX_PACKET_SIZE` chunk path
    (`_serialize_payload` / `_chunk_serialized` / `_send_chunks_to_peer`).
    The caller's payload and rows are never mutated.
- Helpers: `scoped_visible_rows(diff_payload, peer_view, row_anchors,
  aoi_radius) -> Array` and `static scoped_delta_rows(prev_baseline,
  visible_rows, row_json_cache = {}) -> {diff, baseline}`.
- Tick-cost work (the first cut spent 19.16 ms p50 / 38.34 ms p99 at 100 and
  had 1 over-budget tick; see "Iteration" below): row anchors are resolved
  once per tick into flat float arrays (squared-distance compare per peer, no
  per-row helper calls); each row is JSON-encoded once per tick into a cache;
  each peer's diff is spliced into ONE template serialization (`JSON.stringify`
  once per tick, then prefix + joined row JSON strings + suffix) instead of
  `JSON.stringify` of the whole dictionary per peer.
- Existing `broadcast_world_state`, `send_to_peer` and the client receive code
  are unchanged.

### Test (`game/tests/test_net_aoi_scope.gd`, new; registered under `[net]`)

50 passed / 0 failed. Covers pure visibility (radius cut, own/global rows,
missing view, exact boundary, radius 0/negative, Vector3 and `[x,y,z]`), pure
delta (first tick, unchanged tick, one changed row, `del` rows, sorted
removals, new row, pathless rows, no input mutation), and a real 3-client ENet
wire receipt (near vs far bytes, scoped < full broadcast, unchanged delta tick
sends 0 bytes and skips all peers, one changed row reaches only near peers,
`is_full_sync`, baseline prune on disconnect/stop_server, and a leg asserting
scoped bytes equal `JSON.stringify` of each peer's own visible payload).

### Harness (`game/tests/support/nm_scale_host.gd`, `nm_scale_client.gd`, `scripts/nm_scale_harness.sh`)

- New env `AOI_RADIUS` (default 0 = legacy full broadcast through
  `broadcast_world_state`) and `DELTA` (default 1). New host args
  `--aoi_radius`, `--delta`.
- Host rows now sit on a deterministic 10x10 grid 12 m apart starting at
  (10, 40), `slot = peer_id % 100` (stable across churn). About 10% of rows
  step 0.25 m every 10 ticks (bounded), so delta has real changes to send. The
  tick counter lives only in the payload envelope, not in every row state.
  Rows are the global `world/host` (no anchor) plus `agent/peer_<pid>`. The
  same rows are sent in full and scoped modes.
- `HOST RESULT` adds `bytes_per_tick_avg`, `full_broadcast_bytes_per_tick`,
  `mode`, `aoi_radius`, `delta`. `bytes_per_tick_peak` is the real peak total
  serialized payload bytes queued in one tick.
- The guest measures its own CPU from `/proc/self/stat` (utime + stime,
  USER_HZ is 100) over the run window and reports `cpu_ms` in
  `CLIENT RESULT`; the runner prints a `[nmscale] guest cpu:` line and the
  per-process `cpu_ms`.
- New runner checks: every guest reports `cpu_ms`; the host queued positive
  bytes; in `aoi` / `aoi_delta` mode `bytes_per_tick_peak <
  full_broadcast_bytes_per_tick`.
- Because rows no longer carry the tick counter and the layout changed, the
  full-broadcast baseline on this harness is 941,900 bytes/tick peak at 100,
  versus round 3's 952,500 on its old harness. Both are stated below.

### Firewall adaptation (harness only)

Current `cairn` reads a peer's real remote address, so all loopback guests
share `127.0.0.1` and `AppFirewall`'s per-IP cap of 3 blocks everyone past the
third connection. Round 3's harness ran before that change (synthetic
`peer_N` addresses). The harness host now lifts the per-IP cap to `cap + 16`
for its own process only (`AppFirewall.configure(-1, -1, _cap + 16)`). This is
a load-harness adaptation, not a production change: the firewall gate stays
pinned by `test_net_limits` (52 passed / 0 failed), and the peer past the cap
is still refused by name `server full (100 players)`.

## Ladder: before and after (20 s, churn on, 25 peers per guest process)

"Full" is `AOI_RADIUS=0` (legacy one-snapshot broadcast) on the new harness;
"scoped" is `AOI_RADIUS=25` with delta on. Bytes/tick peak is the largest
single-tick total serialized payload; avg is bytes_sent / ticks.

| Clients | Mode | Bytes/tick peak | Bytes/tick avg | Guest CPU total ms | Tick p50 ms | Tick p99 ms | Ticks over 50 ms |
|---:|---|---:|---:|---:|---:|---:|---:|
| 7 | full | 6,111 | 5,454 | 750 | 0.26 | 1.75 | 0/400 |
| 7 | scoped | 2,580 | 267 | 1,000 | 0.34 | 4.83 | 0/399 |
| 16 | full | 27,264 | 23,961 | 650 | 0.43 | 2.46 | 0/399 |
| 16 | scoped | 5,554 | 993 | 870 | 0.60 | 4.39 | 0/399 |
| 32 | full | 101,792 | 88,340 | 1,400 | 0.83 | 3.06 | 0/402 |
| 32 | scoped | 11,028 | 2,581 | 1,640 | 1.16 | 4.40 | 0/404 |
| 64 | full | 390,848 | 329,323 | 2,380 | 1.93 | 5.19 | 0/410 |
| 64 | scoped | 35,637 | 8,093 | 2,410 | 3.17 | 13.04 | 0/403 |
| 100 | full | 941,900 | 772,684 | 4,330 | 3.89 | 11.45 | 0/418 |
| 100 | scoped | 47,187 | 15,889 | 3,480 | 6.62 | 24.99 | 0/437 |
| 100 | AOI only (DELTA=0) | 138,709 | 105,470 | 3,450 | 6.80 | 21.36 | 0/436 |

### 100 clients: headline numbers

| Measure | Full broadcast | Scoped AOI+delta | Change |
|---|---:|---:|---|
| Bytes/tick peak | 941,900 | 47,187 | 20.0x lower (-95.0%) |
| Bytes/tick average | 772,684 | 15,889 | 48.6x lower (-97.9%) |
| Average bandwidth at 20 Hz | 15.45 MB/s | 0.32 MB/s | 48.6x lower |
| Bytes sent in 20 s | 322,981,996 | 6,943,736 | 46.5x lower |
| Guest bytes received (4 procs) | 330,146,178 | 10,709,186 | 30.8x lower |
| Guest CPU total (4 procs, 20 s) | 4,330 ms | 3,480 ms | -20% (see note) |
| Host tick p50 / p99 ms | 3.89 / 11.45 | 6.62 / 24.99 | +2.7 / +13.5 ms |
| Host tick max ms | 39.08 | 34.43 | -4.65 ms |
| Ticks over 50 ms | 0/418 | 0/437 | 0 |
| Host CPU over the run | 4,860 ms | 6,120 ms | +26% |
| Join p99 ms | 105 | 103 | unchanged |
| Connect failures | 0 | 0 | 0 |
| Over-cap peer | refused by name | refused by name | PASS |

At 100 clients, AOI-only (`DELTA=0`) already cuts peak bytes/tick 941,900 ->
138,709 (6.8x lower) and average 772,684 -> 105,470 (7.3x lower); delta adds
a further 3.0x peak / 6.6x average cut on top.

Guest CPU note: guest CPU is noisy on the 2-core box. Three 100-client scoped
runs on revisions of the same code measured 3,010 / 4,100 / 3,480 ms total
against 4,330 ms for the one full-broadcast baseline run. The harness guest
only drains ENet packets and counts bytes; it does not parse or apply JSON, so
its CPU is transport-poll dominated and the CPU gain is modest and noisy,
unlike the 20-49x bytes win.

Host tick cost note: p50 and p99 rose because the scoped door builds and
queues one payload per peer (per-peer visibility, baseline and delta work plus
one serialization and RPC per peer) instead of one snapshot serialized once
and fanned out. Both runs stay at 0 ticks over the 50 ms budget. Host RSS was
about 285 MB in both modes on this build/runner (round 3 reported 244 MiB).

## Iteration: first cut and the tick-cost fix

The first working scoped door passed every correctness check and cut bytes,
but at 100 clients it spent p50 19.16 ms / p99 38.34 ms per tick with 1/441
tick over 50 ms (and 8.55 / 18.95 ms with 1 over at 64): it called a helper
per row per peer for anchors, ran `JSON.stringify` on every visible row for
every peer, and ran `JSON.stringify` on the whole payload dictionary per peer.
Caching row JSON once per tick, resolving anchors into flat float arrays once
per tick, and splicing each peer's diff into one template serialization moved
the 100-client ladder to p50 6.62 / p99 24.99 ms with 0/437 ticks over budget
(64 clients: 3.17 / 13.04 ms, 0/403 over) at the same byte totals.

## Reproduction

```
AOI_RADIUS=0 SECONDS=20 CLIENTS=N sh scripts/nm_scale_harness.sh
AOI_RADIUS=25 SECONDS=20 CLIENTS=N sh scripts/nm_scale_harness.sh
AOI_RADIUS=25 DELTA=0 SECONDS=20 CLIENTS=100 sh scripts/nm_scale_harness.sh
```

`full_broadcast_bytes_per_tick` in `HOST RESULT` is the cached tick-0 snapshot
x peak peers (e.g. 864,000 at 100) and differs slightly from the real
full-broadcast peak (941,900) because row digit counts and movement vary; the
tables above use the real measured peak and average.

## Gates

- `test_net_aoi_scope`: 50 passed / 0 failed (new, in `[net]`).
- `test_net_limits`: 52 passed / 0 failed (firewall gate and join pacing
  unchanged).
- Focused net batch (`test_net_aoi_scope`, `test_net_limits`,
  `test_net_two_clients`, `test_aoi_scale_index`, `test_tick_phase2_systems`,
  `test_shard_mesh_identity`, `test_net_movement_settle`, `test_seat_binding`,
  `test_net_loot_authority`, `test_scope_stack_order`): 10 passed, 0 failed
  (66 s wall).
- Smoke set: 25 passed, 0 failed (218 s wall).
- `--lint-sets`: OK (827 names declared, 880 runnable tests on disk, 53 pinned
  untriaged). `sync_godot_data.ts --check`: current (58 categories).
  `check_docs_links.py`: OK (371 files). `task_ids.py check --legacy`: task
  keys ok (107 rows, max T142; legacy warnings only). `git diff --check`
  clean, no non-ASCII in the changed `.gd` files, `sh -n` on the runner OK.
- Scale harness: full broadcast at 7, 16, 32, 64, 100 PASS; scoped AOI+delta
  at 7, 16, 32, 64, 100 PASS; AOI-only at 100 PASS; over-cap peer refused by
  name `server full (100 players)` at 100 in all three 100-client runs.

## Limits and what is still open

- Only item 1 of round 4 (bandwidth) is done. Open from the round 3 "what
  round 4 should be" list: item 2 join queue / seat reservation plus a 30-60
  minute 100-client soak with an RSS growth assertion (no 11-minute soak was
  re-run this round); item 3 the 50 shards x 100 mesh receipt; item 4 real
  network (second host, RTT, retransmits).
- The scoped door consumes flat snapshot rows like the harness's
  `{"op", "path", "state"}` rows, not T3 `[path, old, new, bytes]` diff
  entries. `TickService`'s own per-client AOI path (`_compute_aoi_diff` /
  `send_to_peer`) is untouched.
- The harness guest does not apply state trees; it only drains the wire and
  counts bytes and packets, so this receipt proves transport bytes and guest
  CPU, not client-side state application cost.
- The visibility radius (25 m) and the movement rate (about 10% of rows
  changing per tick) are harness parameters, not tuned game values.
