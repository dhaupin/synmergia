# T129-SYN-FYY5V -- scale round 3: serialize once per tick, join pacing at the cap, and the 11-minute memory soak

Task key: `T129-SYN-FYY5V`. Branch `freebuff/t129-scale-round3` off
`origin/cairn` at `42b84751838af7b425a96ac8eb814f126348db90`.

Round 2 found the first two walls on the 100-slot `NetworkManager`/ENet path:
the host tick crossed its 50 ms budget at 64 clients and reached 70-92 ms at
100 (per-peer re-serialization of the snapshot inside `_chunk_payload`), the
join p99 at 100 was 8.05 s with 8 connect failures, and host RSS rose to
401-637 MB at 100. This round fixes the tick (one serialization per tick sent
to every peer), fixes the join tail at the cap with server join pacing, and
runs 11-minute churn soaks at 64 and 100 clients with a host memory curve.

## Machine

| Item | Value |
|---|---|
| CPU | 4 cores, AMD Ryzen 7 3800X (virtual, `Thread(s) per core: 1`) |
| RAM | 15 GiB |
| Kernel | Linux 7.0.0-38-generic x86_64 |
| Engine | Godot 4.7.2.stable.official.ed1daf0bf, `--headless` |
| Network | loopback ENet (UDP) on 127.0.0.1 |
| Processes | 1 host + guest OS processes (25 peers each by default; 16 each for the 64-client soak) |

Godot process baseline is about 244 MiB (249,4xx KB in the round 2 table's
KB/1000 units) for the host and for a guest process holding 25 ENet peers.
All RSS numbers below are `VmRSS` / 1024 (MiB) unless marked.

## The harness (changes this round)

`scripts/nm_scale_harness.sh` + `game/tests/support/nm_scale_host.gd` +
`game/tests/support/nm_scale_client.gd`. Same entry point and gates as round
2, with these additions:

- Host calls the new `NetworkManager.broadcast_world_state()` (one snapshot
  build + one serialization + the same chunks to every peer) instead of
  `send_to_peer()` in a loop.
- Host prints a memory curve: `HOST MEM t=<ms> rss_kb hwm_kb live joins
  leaves ticks bytes_sent` every `MEM_EVERY_MS` (default 5000), and a
  `SETTLE_MS` window after the hold so the curve shows the session with no
  peers left. `HOST RESULT` also carries `first_join_ms`, `last_join_ms`,
  `tick_gap_max_us` (max gap between tick launches; a stalled main loop that
  tick cost alone hides) and `host_mem_samples`.
- A guest JOIN is complete when the peer is CONNECTED **and** the first state
  packet arrives (proves server admission). ENet connect time is recorded
  separately as `connect_*` (`enet_connect_*` in the summary).
- The over-cap peer boots with the guests but waits on a ready file; the
  runner touches it when the host prints `HOST FULL`, so the control meets
  the server while it is really at the cap. A named-refusal RPC also arrives
  as a packet, so the over-cap client proves admission only by staying
  connected past 300 ms and counts a disconnect-before-admission as the
  refusal. Churn gaps can admit it briefly; it drops and retries until it is
  refused at a full moment.

Commands:
- per rung: `CLIENTS=N SECONDS=20 PEERS_PER_PROC=25 sh scripts/nm_scale_harness.sh`
- 64-client soak: `CLIENTS=64 SECONDS=660 PEERS_PER_PROC=16 MEM_EVERY_MS=5000 SETTLE_MS=20000 sh scripts/nm_scale_harness.sh`
- 100-client soak: `CLIENTS=100 SECONDS=660 PEERS_PER_PROC=25 MEM_EVERY_MS=5000 SETTLE_MS=20000 sh scripts/nm_scale_harness.sh`
- 7-guest cap anchor: `SECONDS=20 sh scripts/net_scale_harness.sh`

## Fix 1: serialize once per tick, send the same bytes to every peer

Before, `NetworkManager.send_to_peer()` called `_chunk_payload()` per peer,
which ran `JSON.stringify(payload)` for every connected peer: at 100 clients
one tick did 100 serializations of the same 9,525-byte snapshot (and passed
the single chunk as a Dictionary after JSON-sizing it, so the RPC layer
re-encoded it again). Host tick cost grew with the square of the client
count and crossed the 50 ms budget at 64.

Change (`game/core/autoload/network_manager.gd`):

- `_chunk_serialized(serialized, chunk_type)`: chunks ALREADY-SERIALIZED
  bytes. The single-packet chunk carries `"payload_bytes": serialized` (was
  `"payload": dictionary`). `_chunk_payload()` now delegates to it.
- `_send_chunks_to_peer(peer_id, chunks)`: sends one built chunk array to one
  admitted peer.
- `broadcast_world_state(diff_payload) -> Dictionary`: serializes once, builds
  the chunk array once, loops `connected_peers`, sends the SAME chunks
  (same bytes) to every peer, and returns `{peers, bytes, chunks}`.
  `_broadcast_world_state()` wraps it; `send_to_peer()` stays for a single
  peer.
- `_root_hash_from_payload(raw)`: JSON turns `PackedByteArray` `root_hash`
  into the string `"[1, 2, 3, ...]"`; the reassembled-state handler now
  coerces that back to a `PackedByteArray` instead of raising a typed
  assignment error on the bytes-on-the-wire chunk.

### Ladder before and after (20 s, churn on, 4 cores)

"Before" is round 2 at `42b84751`; "after" is this branch (fix 1 + fix 2).
Bytes/tick at peak = one snapshot x peak clients. Tick budget is 50 ms.

| Clients | Snapshot bytes | Bytes/tick at peak | Tick p50 ms (before -> after) | Tick p99 ms (before -> after) | Ticks over 50 ms (before -> after) | Host RSS MiB (before -> after) | Join p99 ms (before -> after) | Connect failures (before -> after) |
|---:|---:|---:|---|---|---|---|---|---|
| 7 (anchor) | -- | -- | -- -> -- | -- -> -- | -- -> -- | 244 -> 245 | (handshake 5-6) -> (handshake 5-6) | 0 -> 0 |
| 7 | 870 | 6,090 | 0.68 -> 0.25 | 1.26 -> 0.54 | 0/399 -> 0/400 | 249 -> 244 | 34 -> 67 | 0 -> 0 |
| 16 | 1,695 | 27,120 | 2.43 -> 0.55 | 4.44 -> 1.88 | 0/400 -> 0/399 | 250 -> 244 | 34 -> 70 | 0 -> 0 |
| 32 | 3,201 / 3,167* | 102,432 / 101,344* | 8.63 -> 0.97 | 17.12 -> 2.06 | 0/403 -> 0/400 | 249 -> 244 | 50 -> 86 | 0 -> 0 |
| 64 | 6,177 / 6,111* | 395,328 / 391,104* | 25.64 -> 3.88 | 50.19 -> 7.35 | 5/415 -> 0/405 | 249 -> 244 | 402 -> 86 | 0 -> 0 |
| 100 | 9,525 | 952,500 | 20.64** -> 4.82 | 91.85** -> 9.26 | 217/893** -> 0/415 | 470** -> 244 | 5,650** -> 87 | 17** -> 0 |

\* The snapshot carries the tick number, so its byte size moves a little with
the digit count of `tick`; round 2's 32/64 runs had a longer tick number at
the sample point. At 100 it is 9,525 either way.

\*\* Round 2's baseline 100-client log at the same commit measured p50 20.64 /
p99 91.85 / max 110.09 with 217/893 ticks over 50 ms, RSS 470 MB, join p99
5,650 ms, 17 connect failures. Round 2's three-run range was p50 12.11-29.26,
p99 70.61-79.99, 220-924 ticks over, RSS 401-637 MB, join p99 8,050 ms,
8 failures. The after column is the final code at 100 clients (join p50 67,
max 100 ms; connect p50 33 / p99 50 ms; host tick max 11.14 ms; 409 host
joins; over-cap peer refused by name `server full (100 players)`, over-cap
control PASS).

### Fix 1 alone, at 100 clients (before fix 2)

| Measure | Round 2 baseline | Fix 1 only | Fix 1 + fix 2 |
|---|---|---|---|
| Host tick p50 ms | 20.64 (12.11-29.26) | 4.35-5.14 | 4.82 |
| Host tick p99 ms | 91.85 (70.61-79.99) | 10.72-11.21 | 9.26 |
| Host tick max ms | 110.09 | 14.26-18.66 | 11.14 |
| Ticks over 50 ms | 217/893 (24%) | 0/465-501 | 0/415 |
| Bytes/tick at peak | 952,500 | 952,500 | 952,500 |
| Host RSS MB | 401-637 (peak during run) | 244 | 244 |
| Guest join p50 / p99 ms | 1,770 / 5,650-8,050 | 67-100 / 1,320-3,733 | 67 / 87 |
| ENet connect p50 / p99 ms | not recorded | 50-64 / 903-1,800 | 33 / 50 |
| Connect failures | 8-17 | 0 | 0 |

Bytes/tick at peak does not change: the fix removes the redundant
serializations (host CPU), not the traffic. Guest bytes received track host
bytes sent (100-client run: 328.8 MB sent, 337.0 MB received across guests).

## Fix 2: join pacing at the cap

The 8 s join p99 and the connect failures were mostly a side effect of fix
1's missing piece: the host main loop spent most of the tick re-serializing
and ENet handshakes/state sends starved. After fix 1 the residual join tail
at 100 was still **1.32-3.73 s** (join p99) and 0.9-1.8 s of it was the ENet
handshake itself. Cause: Godot's `ENetMultiplayerPeer.poll()` handles ONE
ENet event per call, and `SceneTree` polls the multiplayer peer once per
frame (~60/s on this box), so a server admits about **60 joins per second**
no matter how fast `_on_server_peer_connected` is (admission itself measured
about 0.1 ms: firewall 24 us, persist 2 us, TickService 28 us, log 12 us).
A 30-client probe server admitted over 484 ms unpaced; with 8 extra
`multiplayer.poll()` calls per frame it admitted over 51 ms.

Change (`game/core/autoload/network_manager.gd`):

- `const SERVER_POLL_BURST: int = 8`; in server mode `_process()` calls
  `_drain_server_polls()`, which calls `multiplayer.poll()` up to 8 extra
  times per frame (bounded pacing: at most 1 + 8 transport events per frame,
  about 540 joins/s at 60 fps; a frame never drains an unbounded burst).
- Pinned in `game/tests/test_net_limits.gd` (`_test_join_pacing`): a
  12-client real-ENet burst must be admitted within 8 frames; unpaced it
  would take at least 11 (one per frame). Measured: **1 frame**. Limits test
  is 52 passed, 0 failed.

Before and after at 100 clients (same harness, churn on, 20 s):

| Measure | Before fix 2 (fix 1 only) | After fix 2 |
|---|---|---|
| Guest join p50 ms | 67-100 | 67 |
| Guest join p99 ms | **1,320-3,733** (stagger run 3,733; burst 1,636; no-churn 1,587) | **87** |
| Guest join max ms | 1,683-3,817 | 100 |
| ENet connect p99 ms | 533-1,800 | 50 |
| Connect failures | 0 | 0 |
| Host tick p99 ms | 10.72-11.21 | 9.26 |
| Ticks over 50 ms | 0/465-501 | 0/415 |

At 64 clients join p99 is 86 ms (was 402 ms in round 2); at 32 it is 86 ms
(was 50), at 16 70 ms (was 34), at 7 67 ms (was 34). The +33 ms at small
counts is the new metric: a join now includes waiting for the first state
packet (one 50 ms tick) instead of stopping at ENet CONNECTED.

The named guard still holds at the cap: the peer past 100 is refused by name
(`server full (100 players)` in the host log) and disconnected; the over-cap
control reports `refused=1` after being admitted into churn gaps a few times
and dropping again each time. A guest that arrives when the session is
stationary full is refused; under churn the live count sits at p50 92 of
100 (gaps), so a waiting guest usually finds a seat on its next attempt.

## Soak: memory curve at 64 and 100 clients

Both soaks: 660 s (11 min) of churn on, then the host stayed up through the
settle window (to t=770 s) with no peers left. `HOST MEM` every 5 s, 155
samples per soak.

### 64 clients (required soak)

- 13,232 ticks, tick p50 2.40 ms, p99 5.85 ms, max 34.90 ms, **0/13,232**
  ticks over 50 ms; tick launch gap max 105.98 ms.
- Host joins 7,568, leaves 7,568; guest joins 7,568, connect failures **0**;
  join p50 67 / p99 83 / max 117 ms; ENet connect p99 34 ms.
- Snapshot 6,177 bytes, bytes/tick at peak 395,328; 4.47 GB sent over 11 min
  (guest received 4.72 GB).
- Host CPU 89,270 ms / 770,012 ms wall (11.6% of one core).
- Live peers during churn: min 0, p50 59, max 64 (the gap share: ~7% of a
  churn guest's cycle is spent disconnected).

Memory curve (RSS = VmRSS, HWM = VmHWM, MiB):

| t (s) | live | RSS MiB | HWM MiB |
|---:|---:|---:|---:|
| 1 | 0 | 244.5 | 244.5 |
| 5 | 0 | 244.6 | 244.6 |
| 25 | 57 | 244.6 | 244.6 |
| 115 | 61 | 244.6 | 244.6 |
| 205 | 61 | 244.6 | 244.6 |
| 295 | 57 | 244.6 | 244.6 |
| 385 | 60 | 244.6 | 244.6 |
| 475 | 57 | 244.6 | 244.6 |
| 565 | 63 | 244.6 | 244.6 |
| 600 | 61 | 248.0 | 248.0 |
| 625 | 63 | 248.3 | 248.3 |
| 655 | 58 | 248.3 | 248.3 |
| 670 | 0 | 248.3 | 248.3 |
| 700 | 0 | 248.3 | 248.3 |
| 730 | 0 | 248.3 | 248.3 |
| 770 | 0 | 248.3 | 248.3 |

The curve has exactly two change points: 244.5 -> 244.6 MiB in the first 5 s
and one **+3.7 MiB step at t=600-616 s**, identical in the 100-client soak
(below) at the same time. Between those points RSS is flat to 0.1 MiB across
~7,500 joins/leaves. After the clients leave (live=0 from t~670 s) RSS stays
at 248.3 MiB: that 3.7 MiB is not returned (retained allocator/heap pages),
and it does not grow.

### 100 clients (the count where 401-637 MB appeared in round 2)

- 13,217 ticks, tick p50 4.62 ms, p99 10.23 ms, max 34.98 ms, **0/13,217**
  ticks over 50 ms; tick launch gap max 97.25 ms.
- Host joins 11,777, leaves 11,777; guest joins 11,771, connect failures
  **0**; join p50 67 / p99 84 / max 583 ms; over-cap control PASS
  (`refused=1`).
- Snapshot 9,525 bytes, bytes/tick at peak 952,500; 10.79 GB sent over
  11 min (guest received 11.23 GB).
- Host CPU 150,290 ms / 770,015 ms wall (19.5% of one core).
- Live peers during churn: min 0, p50 92, max 100.

Memory curve (MiB):

| t (s) | live | RSS MiB | HWM MiB |
|---:|---:|---:|---:|
| 1 | 0 | 243.5 | 243.5 |
| 5 | 0 | 243.6 | 243.6 |
| 40 | 95 | 243.6 | 243.6 |
| 85 | 86 | 243.6 | 243.6 |
| 130 | 96 | 243.6 | 243.6 |
| 175 | 96 | 243.6 | 243.6 |
| 220 | 96 | 243.6 | 243.6 |
| 265 | 93 | 243.6 | 243.6 |
| 310 | 95 | 243.6 | 243.6 |
| 355 | 94 | 243.6 | 243.6 |
| 400 | 89 | 243.6 | 243.6 |
| 445 | 91 | 243.6 | 243.6 |
| 490 | 93 | 243.6 | 243.6 |
| 535 | 92 | 243.6 | 243.6 |
| 580 | 93 | 243.6 | 243.6 |
| 600 | 96 | 246.6 | 246.6 |
| 625 | 95 | 246.9 | 246.9 |
| 670 | 0 | 247.0 | 247.0 |
| 700 | 0 | 247.0 | 247.0 |
| 730 | 0 | 247.0 | 247.0 |
| 770 | 0 | 247.0 | 247.0 |

### Verdict on the 401-637 MB question

- **It was not a leak and it does not happen on the fixed code.** The
  401-637 MB was host memory at 100 clients under round 2's load: 100
  per-peer `JSON.stringify` copies per tick (about 1 MB of serialized JSON
  per tick, 20 MB/s) plus ENet send/receive queues that built up while the
  main loop stalled in tick storms (tick p99 70-92 ms). With one snapshot per
  tick (fix 1) the host sits at **244-247 MiB for 11 minutes at 100 clients
  with 11,777 joins/leaves and 10.8 GB sent**, HWM 247.0 MiB; the 401-637 MB
  spike does not recur even when a 100-client churn soak is run at length.
- **What remains is a one-time +3-4 MiB allocator step at t~600 s** in both
  soaks (244.6 -> 248.3 at 64; 243.6 -> 247.0 at 100), after which RSS is
  flat for the rest of the run and through 100-165 s with zero peers. It
  does not come back down after the clients leave (retained heap pages), and
  it is not a leak trend: it is independent of the join count (joins keep
  happening at the same rate after t=600 s while RSS does not move).
- The soak harness now samples the curve every 5 s (155 samples) and keeps
  the host up for a settle window, so this is measured, not inferred.

## What else changed in the harness

- Over-cap control now boots early with the guests and waits on a ready file
  the runner touches at `HOST FULL`; it proves "refused" by surviving past
  300 ms connected (a refusal RPC is a packet too, so a single packet no
  longer reads as admission) and retries after churn-gap admissions.
- A guest join latency now requires the first state packet (server
  admission), not just ENet CONNECTED; `connect_*` is reported separately.
- `STAGGER_MS` (optional) paces a guest process's first connection attempts;
  default 0 (burst). Used to test that the join tail was not an artifact of
  25 sockets opening in the same millisecond.

## Gates

- import: rc=0 (untracked enemy-slime `.webp` import artifacts removed)
- smoke: 25 passed, 0 failed (95 s)
- focused batch: `test_net_limits` (with the new `_test_join_pacing`: 52
  passed, 0 failed inside it), `test_net_two_clients`,
  `test_shard_mesh_identity`, `test_net_movement_settle`, `test_seat_binding`,
  `test_net_loot_authority`, `test_scope_stack_order`,
  `test_tick_phase2_systems` — 8 passed, 0 failed (31 s)
- scale harnesses: `scripts/net_scale_harness.sh` cap-7 anchor PASS (7
  guests, 2,847 snapshots, 0 missed ticks, 702 ticks, over-cap guest refused
  by name `session full (7 clients)`, host RSS 251,048 KB);
  `scripts/nm_scale_harness.sh` at 7, 16, 32, 64, 100 PASS (over-cap peer
  refused by name at 100); 64-client 11-min soak PASS; 100-client 11-min soak
  PASS
- `--lint-sets`: OK (818 names, 871 runnable, 53 pinned untriaged)
- `check_docs_links.py`: OK (349 files)
- `task_ids.py check`: OK (106 rows, max T129)
- tresridge 1.2.0 lint: 0 violations (59 families, 1,436 records, 3,490
  edges); graph `--against`: 0 added, 0 removed, 0 changed, 1 not inferable
- `git diff --check`: clean

## What scale round 4 should be

1. **Bandwidth, the next square.** One snapshot per tick is still one row per
   live client sent to every client: 952 KB/tick at 100 (19 MB/s), 10.8 GB
   over 11 minutes. Fix the square with per-peer AOI/diff scoping (send only
   the rows a peer can see) or delta compression, then re-run this ladder and
   measure bytes/tick and guest CPU.
2. **A join queue / seat reservation at the hard cap.** Join pacing removed
   the tail, but a guest arriving when the session is stationary full is
   still refused instantly; and under churn the live count sits at p50 92 of
   100 because churn time is gap time. Test a bounded wait queue (with the
   named refusal on timeout) and a 30-60 minute 100-client soak with an RSS
   growth assertion, to confirm the ~600 s +3-4 MiB step is a one-time
   allocator event and never drifts.
3. **Real topology: 50 shards x 100 = 5000.** One process holds 100 seats;
   the 5000-player claim needs the mesh receipt: shard fan-out with real
   cross-shard routing and a Coordinator tick budget, not loopback clients.
4. **Real network.** Every number here is loopback with 4 guest processes on
   4 cores. Put the guest processes on a second host and measure RTT, ENet
   retransmits and join pacing over a real link.
