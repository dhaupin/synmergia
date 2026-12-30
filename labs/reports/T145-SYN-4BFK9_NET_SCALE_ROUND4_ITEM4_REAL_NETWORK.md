# T145-SYN-4BFK9 -- Scale round 4 item 4: real-network path, two-runner attempt, and churn mesh rungs

Task key: T145-SYN-4BFK9. Branch `freebuff/scale-round4-item4-real-network`
off `cairn` at `44feb90d` (merge of PR #452, scale round 4 item 3). Item 4 of
`labs/reports/T129-SYN-FYY5V_NET_SCALE_ROUND3.md` section "What scale round 4
should be": put the guest processes on a second host and measure RTT, ENet
retransmits and join pacing over a real link. This round also strengthens the
item 3 mesh receipt from churn=0 to churn=1 and raises the real-client rung.

## Headline (honest)

1. **The real-network path is built and works on a non-loopback address.**
   Guests take `--host=<addr>`; the mesh broker separates dial (`MESH_BROKER_HOST`)
   from listen (`MESH_BROKER_BIND`); `scripts/net_real_harness.sh` has `both`,
   `host` and `guest` modes; `scripts/enet_udp_relay.py` counts ENet retransmits
   on the wire; guests sample ENet RTT. The path passed on this runner over its
   non-loopback eth0 address `10.90.253.90` (not a WAN link).
2. **The two-runner public-internet run could NOT be done here.** This task has
   one cloud runner only (no second runner is exposed to it). Its eth0 is
   `10.90.253.90/32` behind NAT; its egress public address is
   `147.135.105.86`. Binding the public address fails (not a local address) and
   connecting to it is refused. A host+guest split attempt using the public
   address produced 0 joins, 72 guest retries and 0 relay packets. **No
   real-internet RTT, retransmit or join-pacing number was measured, and none is
   claimed.** The exact two-runner commands and the ports/firewall needed are
   in this report.
3. **Churn mesh rungs raised.** With `CHURN=1` the largest real-client rung
   this 2-core / 3.9 GiB runner holds is **5 shards x 100 = 500 real ENet
   clients** (3.14 GB RSS); the coordinator 50 ms budget held at **125 route
   events/s** (route-tick p50/p99/max 0.550/5.921/14.873 ms, 0/359 ticks over;
   all-tick p99 3.296 ms, 0/1323 over; 1,722 routed, 0 dropped). At the full
   per-seat rate of 1 event/seat/s (500 events/s) 5 x 100 **fails** the budget
   gate once in 498 route ticks (max 65.984 ms, 1 over), so the largest churn
   rung that holds the gate at the full per-seat rate is **4 x 100 = 400 real
   clients @ 400 events/s** (route-tick p99 12.430-15.384 ms, max
   20.561-25.319 ms, 0 over; 0 dropped; 5 and 10 join refusals in 1,040 and
   1,037 joins, 0.48% and 0.96%). All failures are reported, not hidden.

## What changed

- **`game/tests/support/nm_scale_client.gd`**: `--host=<addr>` (default
  `127.0.0.1`) for every ENet peer; `CLIENT RESULT` now carries `host=`.
  Every connected peer at 5 Hz: `peer.get_peer(1).ping()` and
  `ENetPacketPeer.get_statistic(PEER_ROUND_TRIP_TIME)` (ms) for RTT samples
  (cap 20,000 samples), plus `PEER_PACKET_LOSS` max. New fields:
  `rtt_p50_ms`, `rtt_p99_ms`, `rtt_max_ms`, `rtt_samples`,
  `enet_loss_pct_max`. Existing join/connect/churn fields are unchanged.
- **`srv/mesh-broker/main.py`**: `MESH_BROKER_BIND` is the listen address
  (default `MESH_BROKER_HOST`, default `127.0.0.1`); `MESH_BROKER_HOST` stays
  the address clients dial. `MESH BROKER READY pid=... host=<dial>
  bind=<listen> port=...`. Existing single-host runs are unchanged.
- **`scripts/nm_scale_harness.sh`**: `HOST_ADDR` (default `127.0.0.1`) is
  passed as `--host` to the guests; summary prints guest RTT p50/p99/max,
  samples and loss max, and checks that guests measured RTT samples.
- **`scripts/enet_udp_relay.py` (new, Python 3 stdlib)**: a UDP relay in front
  of the ENet host. Each guest process gets one relay port
  (`RELAY_PORT..RELAY_PORT+N-1`) with its own upstream socket, because ENet
  identifies peers by UDP source address. Bytes are forwarded unchanged. The
  relay parses ENet headers/commands to count packets and bytes in both
  directions, reliable commands (`SEND_RELIABLE` type 6 and `SEND_FRAGMENT`
  type 8, per direction/channel), and `enet_retransmits`: a reliable command
  whose `(direction, peer endpoint, channelID, reliableSequenceNumber)` was
  already seen on the wire (32,768-command window against 16-bit wrap).
  Unparseable datagrams are counted and still forwarded. `--drop-first-reliable`
  drops one guest->host datagram carrying a reliable command for the self-test
  (or the first reliable datagram in either direction when the guest sends no
  reliable command yet; observed host->guest in the self-test). The relay
  prints `RELAY READY` and `RELAY RESULT`.
  Why a relay: Godot's `ENetPacketPeer` exposes RTT, RTT variance and packet
  loss statistics, but no retransmit counter. The relay counts actual
  retransmitted reliable commands on the wire without root or packet capture
  tools.
- **`scripts/net_real_harness.sh` (new, POSIX sh)**: modes
  - `both`: one-runner self-test over a NON-loopback `HOST_ADDR` (auto-detected
    from `ip -4 addr`; refuses `127.*`). Relay listens on `LISTEN_ADDR:RELAY_PORT`
    and forwards to `127.0.0.1:PORT`; guests dial `HOST_ADDR:RELAY_PORT`.
  - `host`: two-runner host side. Starts relay(s) on `LISTEN_ADDR` (default
    `0.0.0.0`) and the ENet host on local `PORT`, prints `[netreal] HOST SIDE
    READY host_addr=... port=... relay_port=... relay_ports=...`, then reports
    host join pacing and relay retransmits.
  - `guest`: two-runner guest side. Runs guests against `HOST_ADDR` and
    `RELAY_PORT`, prints RTT and join/connect pacing, exits nonzero on failed
    joins.
  Env: `CLIENTS` (default 8, 1..100), `PEERS_PER_PROC` (25), `SECONDS` (12),
  `CHURN` (0), `STAGGER_MS` (0), `AOI_RADIUS` (25), `DELTA` (1), `HOST_ADDR`,
  `LISTEN_ADDR` (`0.0.0.0`), `PORT`, `RELAY_PORT`, `RELAY_DROP_FIRST` (0;
  self-test only), `MEM_EVERY_MS`, `LOG_DIR`/`TMPDIR`, `KEEP_LOGS`,
  `GODOT_BIN`.
- **`game/tests/support/mesh_shard.gd`**: `--churn=0|1`; with churn=1 cross-
  shard route emission runs while the shard has live peers (churn=0 keeps the
  item 3 full-shard gate). Player slots are allocated from a free-slot set and
  freed on leave, so `p_<shard>_<slot>` never collides when churn wraps 100
  joins while a peer is still live. `--stop_file=<path>` makes shards keep
  polling/draining until the harness releases them; `SHARD IDLE` is printed
  once every expected join has happened and live reaches 0; `churn=%d` is in
  `SHARD READY` / `SHARD RESULT`.
- **`scripts/mesh_scale_harness.sh`**: passes `--churn` and `--stop_file` to
  shards; after the guest processes finish it waits (max 20 s) for every shard
  to log `SHARD IDLE`, sleeps 1 s, then touches the stop file so all shards
  exit together (prevents shutdown-skew route drops). Adds `MESH_BROKER_HOST`,
  `MESH_BROKER_BIND` (defaults `127.0.0.1`) and optional `GUEST_HOST` (passed
  as `--host=...` to guests only when non-empty). Summary for churn=0 stays
  strict (joins == clients, failures == 0, roster_peak == total). For churn=1
  it requires real leaves and rejoins on every guest and every shard, matching
  shard roster adds/removes, roster_peak in 90%-100% of seats (every measured
  rung hit 100%), guest retry failures at most 1% of successful joins (counted
  and printed; refused peers retry), and keeps the lossless cross-shard checks
  and the strict 50 ms coordinator gate unchanged (route-tick and all-tick
  p50/p99 <= 50 ms with 0 ticks over).

## Real-network local self-test (non-loopback, same runner -- NOT a WAN link)

Address: eth0 `10.90.253.90` on this runner. Relay and guests share this
runner, so RTT is dominated by local scheduling, not internet distance.

| Test | Result | RTT p50/p99/max (samples) | Join / connect p50 (max) | Relay (guest->host / host->guest pkts, reliable) | Retransmits |
|---|---|---|---:|---|---:|
| `both`, 8 clients, 10 s | PASS | 17.000 / 31.000 / 33.000 ms (392) | join 53 ms (53), connect 6 ms (6) | 604 / 662 pkts; reliable host->guest 231, guest->host 0; unparsed 0 | 0 |
| `both` forced drop, 2 clients, 8 s | PASS | 17.000 / 18.000 / 18.000 ms (78) | join 169 ms (169), connect 19 ms (19) | 124 / 124 pkts; reliable host->guest 39; dropped_for_test=1; unparsed 0 | **1** (host->guest) |

- `both`, 8 clients: host peak 8, joins 8, leaves 8, failures 0; host ticks 200,
  p50/p99/max 0.40/11.18/12.41 ms, 0 over 50 ms; host RSS 286,356 KB; ENet
  loss max 0.00%. Host first/last join relative to HOST READY 8,633/8,649 ms
  (dev-mode boot). Log: `artifacts/lookover/net_real_both_8e.log`.
- Forced drop self-test: the relay dropped one reliable host->guest datagram;
  ENet retransmitted it and the relay counted `enet_retransmits=1`
  (`retransmit_host_to_guest=1`, `dropped_for_test=1`, reliable host->guest
  39, unparsed 0). This proves the retransmit counter detects a real ENet
  retransmission. It is a self-test, not a real-link retransmit rate.
  Log: `artifacts/lookover/net_real_both_drop_2.log`.
- Guest result for the 8-client run: failures 0; guest processes all joined;
  RTT samples come from `ENetPacketPeer.PEER_ROUND_TRIP_TIME` after `ping()`.
- `host` and `guest` modes were also exercised locally on the same runner
  (4 clients, `PEERS_PER_PROC=2`, two guest processes, two relay ports, 8 s):
  both PASS; host saw 4 joins/4 leaves, relay reliable host->guest 87,
  retransmits 0, unparsed 0; guests RTT 17/17/17 ms over 156 samples, failures
  0. This checks the two-runner split code, not a WAN link.
- Existing `nm_scale_harness.sh` regression with 8 clients, 8 s, CHURN=0,
  OVERCAP=0, AOI_RADIUS=25: PASS, 8 joins/leaves, 0 failures, RTT 17/19/19 ms
  over 312 samples, host tick p50/p99/max 0.36/3.81/15.12 ms, 0/159 over.
  Log: `artifacts/lookover/nm_regression_rtt.log`.
- Non-loopback mesh sanity (2 shards x 10 clients, 8 s, CHURN=1,
  `MESH_BROKER_HOST=MESH_BROKER_BIND=GUEST_HOST=10.90.253.90`): PASS, broker
  bound and dialed on `10.90.253.90`, coordinator/4 processes routed 158 events
  (by_player 20, by_shard 138), 0 dropped, 158 received from another shard,
  route-tick p99 3.063 ms, 0/113 over 50 ms. Log:
  `artifacts/lookover/mesh_nonloopback_2x10.log`.
- Relay limitation: this traffic is one-way reliable world-state from host to
  guest; guests send no reliable app-level commands (`reliable_guest_to_host=0`).
  Retransmit counting on the guest->host direction is therefore exercised only
  by the parser logic, not by an observed retransmit; host->guest retransmits
  are proven by the forced drop. On a lossy real link both directions would be
  counted if reliable commands flow.

## Two-runner public-internet attempt: what happened, what is needed

Evidence from this runner (2026-12-30):

- Only one runner is available to this task. There is no second host handle,
  SSH target, or second sandbox exposed to the agent; subagents run on the
  same runner.
- `ip -4 addr`: only `127.0.0.1` (lo) and `10.90.253.90/32` (eth0). Default
  route via `10.90.0.1`.
- `curl https://api.ipify.org` returns `147.135.105.86` (egress NAT address).
- Binding `147.135.105.86` fails: `[Errno 99] Cannot assign requested address`.
- TCP connect to a listener on `0.0.0.0:<port>` via `147.135.105.86:<port>`
  fails immediately: `[Errno 111] Connection refused` (no inbound mapping);
  the same listener is reachable via `10.90.253.90` in 0.1 ms.
- Public-address host+guest split attempt on this one runner (same commands as
  below, `CLIENTS=4 PEERS_PER_PROC=2 SECONDS=6 RELAY_PORT=19130 PORT=19132
  HOST_ADDR=147.135.105.86`): host printed `HOST SIDE READY host_addr=
  147.135.105.86 ...`; guest ended with 0 joins, 0 relay packets/bytes in both
  directions, 0 reliable commands, 0 retransmits, 72 connect failures/retries;
  both sides exited 1. Log: `artifacts/lookover/net_real_public_attempt.log`.

So no real-internet RTT, ENet retransmit or join-pacing measurement was
obtained. No loopback or local-eth0 number is presented as a real-link number.

**Exact two-runner commands** (same repo commit on both runners; `N =
ceil(CLIENTS / PEERS_PER_PROC)`; default 100/25 = 4 relay ports). The host
runner must have a publicly reachable IPv4 (public NIC or port forwarding) and
allow inbound UDP on `RELAY_PORT..RELAY_PORT+N-1` (`19000-19003` for the
example). The guest runner needs outbound UDP to those ports. ENet `PORT`
stays local to the host runner (the relay forwards to `127.0.0.1:PORT`).

```sh
# Host runner (prints HOST SIDE READY, then waits for guests):
CLIENTS=100 PEERS_PER_PROC=25 RELAY_PORT=19000 SECONDS=30 \
  HOST_ADDR=HOST_PUBLIC_IP sh scripts/net_real_harness.sh host

# Guest runner, start after HOST SIDE READY:
HOST_ADDR=HOST_PUBLIC_IP RELAY_PORT=19000 CLIENTS=100 PEERS_PER_PROC=25 \
  SECONDS=30 CHURN=0 STAGGER_MS=0 sh scripts/net_real_harness.sh guest
```

For a join-pacing variant add `CHURN=1` (or `STAGGER_MS=100`) to both sides
with the same CLIENTS/SECONDS. What is needed from the user: a second runner
(guest side) with outbound UDP, and either a public IPv4 on the host runner or
a UDP port forward for `RELAY_PORT..RELAY_PORT+N-1` to the host runner. With
those, the commands above produce guest RTT p50/p99/max, relay retransmit
counts, and host+guest join/connect pacing. If real WAN loss is zero, expect
0 retransmits; the forced-drop self-test proves the counter works.

## Measured: churn mesh rungs (CHURN=1, 100 seats/shard, 12 s, AOI_RADIUS=25, DELTA=1)

All runs below used real shard processes (100 ENet seats each), real guest
processes (100 real ENet peers per shard), the TCP broker and the real
coordinator tick at 20 Hz. Route ticks and all ticks are gated at 50 ms with
0 ticks over; shard ticks are reported, not gated. `Events/s` is total
cross-shard route events/s = `SHARDS * EVENTS_PER_SEC` (per-shard rate in
parentheses).

| Rung | Events/s | Result | Guest joins / leaves / failures | Routed (by_player / by_shard), dropped, received | Coord route-tick p50 / p99 / max ms, over | Coord all-tick p99 ms, over | Shard tick p99 max / max ms, over | RSS total |
|---|---:|---|---:|---|---:|---|---|---:|
| 2 x 100 | 200 (100) | PASS | 522 / 529 / 0 | 2,395 (1,070 / 1,325), 0, 2,395 | 0.604 / 3.649 / 5.146, 0/251 | 3.392, 0/597 | 25.423 / 32.959, 0/850 | 1.43 GB |
| 3 x 100 | 300 (100) | PASS | 787 / 793 / 0 | 3,980 (1,587 / 2,393), 0, 3,980 | 0.756 / 6.035 / 13.110, 0/304 | 3.699, 0/866 | 27.636 / 47.900, 0/1824 | 2.00 GB |
| 4 x 100 (run A) | 400 (100) | PASS | 1,040 / 1,056 / 5 | 6,240 (2,215 / 4,025), 0, 6,240 | 1.031 / 12.430 / 25.319, 0/375 | 7.713, 0/1067 | 48.147 / 72.295, 14/2985 | 2.57 GB |
| 4 x 100 (run B) | 400 (100) | PASS | 1,037 / 1,059 / 10 | 6,900 (2,282 / 4,618), 0, 6,900 | 1.120 / 15.384 / 20.561, 0/400 | 9.550, 0/1353 | 57.202 / 191.604, 47/3672 | 2.57 GB |
| **5 x 100** | **125 (25)** | **PASS** | **1,308 / 1,319 / 3** | **1,722 (630 / 1,092), 0, 1,722** | **0.550 / 5.921 / 14.873, 0/359** | **3.296, 0/1323** | **40.876 / 53.127, 4/4103** | **3.14 GB** |
| 5 x 100 | 250 (50) | FAIL | 1,246 / 1,292 / 21 | 4,904 (1,361 / 3,543), 5, 4,904 | 0.699 / 12.595 / 38.085, 0/592 | 7.512, 0/1718 | 50.146 / 135.003, 43/5515 | 3.14 GB |
| 5 x 100 | 500 (100) | FAIL | 1,296 / 1,310 / 4 | 9,165 (2,591 / 6,574), 0, 9,165 | 0.987 / 17.747 / **65.984, 1/498 over** | 10.707, **1/1733 over** | 59.021 / 163.303, 74/5136 | 3.14 GB |

Per-rung notes:

- Every rung filled every seat: peak peers sum == total real clients, coordinator
  `shards_seen` == shards, roster_peak == total clients, every emitted route
  was either routed or counted dropped, `received == routed == foreign`,
  every shard received traffic from another shard, and both player-roster and
  explicit-target routing resolved. 5 x 100 RSS: coordinator 285,584 KB +
  shards 1,428,800 KB + guests 1,428,376 KB = 3,142,760 KB (3.00 GiB). 4 x 100
  RSS ~2.57 GB.
- Guest join pacing (worst process; p50 / p99 / max ms): 2x100 100/325/325;
  3x100 114/551/634; 4x100 run A 128/602/667; run B 133/631/682; 5x100@25
  116/445/636; 5x100@50 170/785/3,733; 5x100@100 166/807/826.
- Churn is real: every guest process leaves and rejoins (joins > 400/500
  total, shard leaves == roster removes, e.g. 5x100@25: 1,308 guest joins,
  1,319 guest leaves, 1,315 shard joins/leaves, 1,315 roster adds/removes).
- **Guest failures under churn** are NetworkManager join-queue timeouts: a
  reconnecting guest meets a full server while an old close is in flight,
  waits in the bounded join queue, is refused on timeout if no seat frees in
  2 s, and retries after its gap. They are counted and capped at 1% of joins
  by the harness. The 4x100 runs had 5/1,040 (0.48%) and 10/1,037 (0.96%);
  5x100@25 had 3/1,308 (0.23%); 5x100@100 had 4/1,296 (0.31%) but failed the
  budget gate; 5x100@50 had 21/1,246 (1.69%, over the bound) and also 5
  dropped routes (shutdown/drain race under saturation) so it failed.
- **5 x 100 at 500 events/s fails the coordinator budget gate**: one route tick
  took 65.984 ms > 50 ms (1/498 route ticks over; the same tick is the one
  over in 1,733 all-ticks). p50/p99 still pass (0.987/17.747 ms), but the gate
  requires 0 ticks over, so the rung fails honestly. With 5 shards + 5 guest
  processes + coordinator + broker (12 processes) on 2 cores, one preemption
  window pushed one tick over. At 125 events/s the same 5 x 100 topology
  holds the gate with wide margin (max 14.873 ms).
- **Largest honest rungs:** largest real-client churn rung that fits and holds
  the gate at any rate: **5 shards x 100 = 500 real clients, 125 events/s**
  (0.25 event/seat/s). Largest churn rung that holds the gate at the full
  1 event/seat/s rate: **4 shards x 100 = 400 real clients, 400 events/s**
  (route-tick p99 12.4-15.4 ms, 0 over; 0 drops; 5-10 join refusals of ~1,040
  joins). A 6th shard would cost another ~572 MB: 6 x 100 RSS ~3.72 GB plus
  the OS (~0.4 GB) exceeds the 3.9 GiB total, so it is not attempted. 50 x 100 =
  5,000 real clients (~28.9 GB, 101 Godot processes + broker) was NOT run and
  is NOT claimed. The item 3 CHURN=0 2 x 100 @ 5,000 events/s target-rate
  receipt stands unchanged and was not rerun.
- CHURN=0 regression, 2 x 100 @ 200 events/s, 10 s: PASS, 200 joins/200
  leaves/0 failures, 1,960 routed (980/980), 0 dropped, route-tick p50/p99/max
  0.606/5.360/13.850 ms, 0/190 over; all-tick p99 3.059 ms, 0/578; RSS
  1.43 GB. Logs: `artifacts/lookover/mesh_churn_2x100_e100.log`,
  `mesh_churn_3x100_e100.log`, `mesh_churn_4x100_e100.log`,
  `mesh_churn_4x100_e100_final.log`, `mesh_churn_5x100_e100.log`,
  `mesh_churn_5x100_e50.log`, `mesh_churn_5x100_e25.log`,
  `mesh_churn0_regression_2x100.log`.

## Checks run

- `test_mesh_coordinator_tick.gd` direct: 43 passed / 0 failed.
- `scripts/godot_test_runner.sh --lint-sets`: OK (every runnable test is in a
  set or pinned as untriaged).
- `sh -n` on `scripts/net_real_harness.sh`, `scripts/nm_scale_harness.sh`,
  `scripts/mesh_scale_harness.sh`: OK. `python3 -m py_compile` on
  `scripts/enet_udp_relay.py` and `srv/mesh-broker/main.py`: OK.
- `git diff --check`: clean. No non-ASCII in changed/new `.gd`, `.py` and `.sh`
  files. Broker non-loopback pub/sub smoke test over `10.90.253.90`: two
  subscribers received the published message, publisher got no echo, stats
  `published=1 delivered=2 subscriptions=2 topics=1 clients=3`.
- Harness runs listed above: all PASS/FAIL as stated; logs are untracked under
  `artifacts/lookover/` and are not committed.
- `check_docs_links.py`, `task_ids.py check --legacy`, `sync_godot_data.ts
  --check` and CI run on the PR.

## What remains open

- Real WAN RTT, ENet retransmit rate and join pacing across two runners: need
  a second runner with outbound UDP plus a host with a public IPv4 or UDP port
  forwarding for `RELAY_PORT..RELAY_PORT+N-1`; then run the two commands above.
- 50 shards x 100 = 5,000 real clients and RedisShardBus: still not measured
  and not claimed.
- The 5 x 100 @ 500 events/s coordinator budget failure on 2 cores (1/498
  route ticks over 50 ms) is a real limit of this runner, not of a larger host.
