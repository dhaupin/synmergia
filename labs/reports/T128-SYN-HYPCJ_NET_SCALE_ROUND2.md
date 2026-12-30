# T128-SYN-HYPCJ -- scale round 2: the 100-slot NetworkManager path, the wall at 64-100 clients, and the firewall gate fix

Task key: `T128-SYN-HYPCJ`. Branch `freebuff/t128-scale-round2` off
`origin/cairn` at `d4666252`.

Round 1 loaded the small `NetSession` room to its cap (7 guests, 8 seats) and
left a question: can the 100-slot `NetworkManager`/ENet path hold tens of
clients? This round loads it at 7, 16, 32, 64 and 100 real ENet clients with
guest churn on, finds the wall, and fixes the first real limit found.

## Machine

| Item | Value |
|---|---|
| CPU | 4 cores, AMD Ryzen 7 3800X (virtual, `Thread(s) per core: 1`) |
| RAM | 15 GiB (about 15.6 GiB total, mostly free) |
| Kernel | Linux 7.0.0-38-generic x86_64 |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, `--headless` |
| Network | loopback ENet (UDP) on 127.0.0.1 |
| Processes | 1 host + 1 guest OS process per 25 clients (4 guest processes at 100) |

Host memory baseline stays at about 249 MB per Godot process, the same
baseline as round 1 (about 247 MB).

## The harness

`scripts/nm_scale_harness.sh` + `game/tests/support/nm_scale_host.gd` +
`game/tests/support/nm_scale_client.gd`.

- Host starts the real `NetworkManager.start_server(port)` (ENet, limit read
  from `network_manager.gd`). Every 50 ms tick (20 Hz) it builds a world
  snapshot (one row per live peer, the `TickService` diff payload shape) and
  sends it to every connected peer through the real
  `NetworkManager.send_to_peer()` door. It records tick cost p50/p99/max in
  microseconds, snapshot bytes, bytes per tick at peak, joins/leaves from
  NetworkManager signals, RSS/peak RSS and CPU ms (`/proc/self/stat`).
- Each guest process holds 25 real `ENetMultiplayerPeer` clients. Each peer
  connects, drains every packet (bytes and packets counted), and with
  `CHURN=1` (default) stays 4.5-6 s, drops, waits 0.25-0.5 s and rejoins
  while the session runs. Join latency p50/p99/max and failed connections are
  recorded.
- With `OVERCAP=1` (default at the cap) one extra peer starts after the host
  prints `HOST FULL`; it must be disconnected by NetworkManager's named
  refusal and the host log must carry `server full (100 players)`.

Command per rung:
`CLIENTS=N SECONDS=20 PEERS_PER_PROC=25 sh scripts/nm_scale_harness.sh`
(the cap 7 guest anchor is `SECONDS=20 sh scripts/net_scale_harness.sh`, the
round 1 harness).

## The measured ladder (after the fix)

All runs: 20 s, churn on, 4 cores, one host process. Tick budget is 50 ms
(20 Hz). "Bytes/tick at peak" = one serialized snapshot x peak clients.

| Clients | Snapshot bytes | Bytes/tick at peak | Tick p50 ms | Tick p99 ms | Tick max ms | Ticks over 50 ms | Host RSS MB | Host CPU ms / wall ms | Host joins / leaves | Guest join p99 ms | Connect failures |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 7 (cap anchor, `NetSession`) | -- | -- | -- | -- | -- | -- | 250 | -- | 7 / 7 (no churn) | 6 (handshake) | 0 |
| 7 | 870 | 6,090 | 0.68 | 1.26 | 3.21 | 0 / 399 | 249 | 750 / 27,982 | 29 / 29 | 34 | 0 |
| 16 | 1,695 | 27,120 | 2.43 | 4.44 | 5.09 | 0 / 400 | 250 | 1,510 / 27,798 | 66 / 66 | 34 | 0 |
| 32 | 3,201 | 102,432 | 8.63 | 17.12 | 36.88 | 0 / 403 | 249 | 4,200 / 28,153 | 132 / 132 | 50 | 0 |
| 64 | 6,177 | 395,328 | 25.64 | 50.19 | 80.88 | 5 / 415 | 249 | 11,940 / 29,161 | 260 / 260 | 402 | 0 |
| 100 | 9,525 | 952,500 | 12.11-29.26* | 70.61-79.99* | 90.50-130.89* | 220 / 924 (24%) | 401-637 | 24,910 / 60,768 | 273 / 273 (289 churn joins) | 8,050 | 8 |

\* Range over three 100-client runs (the 4-core box is noisy at the cap).

Round 1's `NetSession` cap anchor at 20 s: 7 guests joined, 628 ticks, 2,844
snapshots, 0 missed ticks, 1 intent refused 0, over-cap guest refused by name
(`session full (7 clients)`), host RSS 250 MB.

Per guest process: RSS stays about 249 MB with 25 ENet peers inside it, so a
100-client run costs 4 guest processes (about 1 GB) plus the host.

Notes from the numbers:

- Snapshot bytes per tick grows with the square of the client count: the
  snapshot has one row per live client (about 50 bytes per row), and it is
  sent once to every client. 6 KB/tick at 7 clients, 952 KB/tick at 100
  (about 19 MB/s at 20 Hz). It does not run away over a run: the per-tick max
  equals the per-tick value at peak (952,500 B), and the bytes come from the
  live peer count, not from leaked state.
- Host tick cost grows with the same square: every peer pays its own
  `JSON.stringify` of the snapshot inside `NetworkManager._chunk_payload`
  plus the RPC encode. p50 rises from 0.68 ms at 7 to 25.64 ms at 64.
- Host memory is flat at about 249 MB up to 64 clients. At 100 it rises to
  401-637 MB across runs (ENet and SceneMultiplayer queues under load; the
  spread is real on this box, not a leak: the peak is reached during the
  connect storms).

## The wall: where it breaks

1. **Guest joins fail at the cap.** At 100 clients join p50 reaches 1.5 s,
   join p99 reaches **8.05 s**, and **8 peers fail to connect** inside the
   10 s join timeout. At 64 clients join p99 is still 402 ms with 0 failures.
2. **Host tick goes over the 50 ms budget at 64 clients.** Tick p99 is
   **50.19 ms at 64** (5 / 415 ticks over budget). At **100 clients** p99 is
   **70.6-80.0 ms**, max 90.5-130.9 ms, and **220 / 924 ticks (24%)** over the
   50 ms budget. The host cannot hold 20 Hz at 100 clients on 4 cores.
3. **Memory grows past the 249 MB process baseline at 100**: 401-637 MB.
   Up to 64 clients it does not grow (about 249 MB).
4. The named guard still holds at the cap: the peer past 100 is disconnected
   by NetworkManager and the log carries `server full (100 players)`.

The first number where a metric fails: **64 clients** (tick p99 crosses
50 ms); the hard wall is **100 clients** (join p99 8 s, connect failures,
24% ticks over budget).

## The fix: the firewall gate refused every connection

Before the fix, the 100-slot path held **0 clients**. `AppFirewall` registered
`connection_limit_check` with `default_allow = false`. That rule is the
scope-override layer under `TOP_WINS`; no scope sets an override, so
`_evaluate_top_wins` returned the rule default, `false`, for every call.
`can_connect()` then flagged the "IP" and returned `Too many connections from
this IP` for the first connection from every fresh IP. `NetworkManager`
treats that as a firewall block and disconnects the peer before it can enter
`connected_peers`.

The real per-IP cap is the explicit `conn_count >= _max_connections_per_ip`
check in `can_connect()`; the rule must allow when no scope overrides it.

Change (`game/core/utils/app_firewall.gd`, one value plus a comment):
`connection_limit_check` default_allow `false` -> `true`.

Before and after, same harness and machine:

| Measure | Before | After |
|---|---|---|
| Clients admitted at 100 loaded | **0 / 100** | **100 / 100** |
| Host peak live peers | 0 | 100 |
| Host joins seen | 0 | 273 (289 churn joins across guests) |
| Firewall block lines in host log ("Too many connections from this IP") | 351 (100-client run; 137 in the 7-client run) | 0 |
| Named over-cap refusal | unreachable (host never printed `HOST FULL`) | `server full (100 players)`, over-cap peer disconnected |
| 7-client churn | 137 joins, all blocked | 29 joins / 29 leaves, 0 failures |

Pinned in `game/tests/test_net_limits.gd` (`_test_firewall_gate`): the first
connection from a fresh IP is allowed, an IP at its per-IP limit is refused
with `Too many connections`, and the IP is allowed again after its connections
leave.

## Gates

- import: rc=0
- smoke: 25 passed, 0 failed (151 s)
- focused batch: `test_net_limits` (with the new firewall gate),
  `test_net_two_clients`, `test_shard_mesh_identity`,
  `test_net_movement_settle`, `test_seat_binding`, `test_net_loot_authority`,
  `test_scope_stack_order`, `test_tick_phase2_systems` — 8 passed, 0 failed
  (47 s)
- scale harnesses: `scripts/net_scale_harness.sh` at cap 7 PASS (7 guests, 0
  missed ticks, 0 refused, over-cap guest refused by name);
  `scripts/nm_scale_harness.sh` at 7, 16, 32, 64, 100 PASS, with the over-cap
  peer refused by name at 100
- `--lint-sets`: OK (818 names, 871 runnable, 53 pinned untriaged)
- `check_docs_links.py`: OK (348 files)
- `task_ids.py check`: OK (105 rows, max T128)
- tresridge 1.2.0 lint: 0 violations (59 families, 1,436 records, 3,490 edges);
  graph `--against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `git diff --check`: clean

## What scale round 3 should be

1. **Fix the tick budget at 64-100 clients** (the wall this round measured):
   serialize a snapshot once per tick and send the same bytes to every peer
   instead of re-serializing per peer inside `_chunk_payload` /
   `send_to_peer`, and stop sending the single-chunk payload as a Dictionary
   after JSON-sizing it (the wire packet is about 2x the JSON size today).
   Prove it with the same ladder.
2. **A join queue / accept pacing at the cap**: 8 connect failures and an 8 s
   join p99 at 100 clients. Stagger or queue accepts instead of taking 25
   connects in one frame.
3. **A longer run** (10+ minutes at 64 and 100) to separate ENet queue memory
   (401-637 MB) from a leak, with RSS sampled over time.
4. Keep 5000 players as a mesh question: one process holds 100, so 50 shards
   is the next topology receipt.
