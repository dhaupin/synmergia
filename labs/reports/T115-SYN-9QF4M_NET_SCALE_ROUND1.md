# T115-SYN-9QF4M -- scale round 1: reconciled player limits and a real N-client harness

Task key: `T115-SYN-9QF4M` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `5fe0535a` before the push). First Scale-lane round on
`cairn` (branch `freebuff/t115-scale-limits` off `origin/cairn`). Scope: make
the three client limits agree, add the guards, build the headless N-client
harness, soak it at the cap, and record where it broke first.

## 1. The reconciled limits

| Constant | Before | Now | Meaning |
|---|---|---|---|
| `NetSession.MAX_CLIENTS` | 7 | **7** | The session room cap: one host + up to 7 joined guests = 8 seats. This is the real cap of the working net door. |
| `GameConfig.Network.MAX_PLAYERS` / `NetworkManager.MAX_PLAYERS` | 100 / 100 | **100 / 100** | The per-process ENet transport ceiling. One server process holds at most 100 connections. |
| `GameConfig.Network.MAX_CONNECTIONS` | 150 | **100** | Same number as `MAX_PLAYERS`; 150 could not be held by a 100-slot transport. |
| `ShardManager.max_players_per_shard` | 5000 | **100, range 1..100** | The shard's advertised cap. One shard process holds one transport, so the cap is bounded by the 100-slot ceiling. |
| `CoordinatorService._DEFAULT_MAX_PLAYERS_PER_SHARD` | 5000 | **100** | Same ceiling, read from `GameConfig.Network.MAX_PLAYERS` (no second copy). |

No silent numbers. Each guard logs and refuses by name:

- **NetSession** listens with `MAX_CLIENTS + REFUSAL_SLOTS` (7 + 8) ENet
  slots; the guest past 7 is accepted at the socket and refused at its hello
  with `net refused: session full (7 clients)`. It never enters the roster;
  `host.refusals_sent` counts it and `GameLog` records it. The refusal slots
  are the named-refusal window; past them ENet's own backlog applies.
- **NetworkManager** listens with `MAX_PLAYERS + REFUSAL_SLOTS` (100 + 8)
  slots; `_on_server_peer_connected` refuses peer 101+ with a maintenance
  disconnect carrying `server full (100 players)`, logs it, never adds it to
  `connected_peers`, and closes the socket after 200 ms.
- **ShardManager** `configure()` refuses a cap outside `1..100` with a named
  reason and applies nothing (`shard_id`, name, etc. stay unchanged).
  `player_connected()` returns `false` and logs when the shard is full; it
  never counts past the cap. `can_transfer_to()` uses the same ceiling.

Gate: `game/tests/test_net_limits.gd` (in `[net]`, **44 passed, 0 failed**):
constants agree, the default shard cap is 100, `configure({5000})` and `{0}`
are refused with the allowed range named and change nothing, `{50}` lands, the
shard refuses the third player at cap 2, and seven real guests join the host
roster (host + 7 = 8 seats) while the eighth reaches the socket and hears
`net refused: session full (7 clients)` with `refusals_sent == 1`.

One latent defect was found and fixed in the same door: `NetSession._reap_peers`
called `ENetMultiplayerPeer.get_peer(id)` for a peer that had already gone,
which logs an engine error (`Condition "!peers.has(p_id)" is true`) every
poll while a guest leaves. It now tracks leaves through the transport's
`peer_disconnected` signal (`_gone_peers`), so a gone peer is reaped with no
engine error and state is never written to a dead peer.

## 2. The harness

`scripts/net_scale_harness.sh` + `game/tests/support/net_scale_host.gd` +
`game/tests/support/net_scale_client.gd`. One host Godot process and one Godot
process per guest share only an ENet socket on 127.0.0.1. The cap is read from
`net_session.gd` (never typed into the runner). Each guest:

- joins through the real `NetSession` handshake and records its handshake ms;
- waits for its own body in the published state;
- drives a movement claim every 100 ms (0.15 m steps, inside the 25 m/s cap)
  and a damage intent every 400 ms through `send_move` / `send_intent`;
- records state snapshots, **missed ticks** (tick gaps > 1), **movement
  refusals**, **intent acks** (p50 / p99 / max latency), **intent refusals**,
  **unacknowledged intents** (dropped messages), RSS and the close reason.

The host seats a body per joined peer, publishes state at 20 Hz, judges every
claim and intent with the normal `NetSession` door, and prints peak peers,
distinct peers joined, refusals sent, last refusal, and RSS / peak RSS
(`/proc/self/status`, read line by line because procfs reports size 0). With
`OVERCAP=1` (needs `CLIENTS=CAP`) the runner starts one extra guest only after
the host prints `HOST FULL`; that guest must be refused by name.

## 3. Soak at the cap (final code)

Command: `SECONDS=60 sh scripts/net_scale_harness.sh` (cap 7, 7 guests + 1
over-cap negative control, 8 processes on a 4-core / 15.6 GiB VM).

| Measure | Value |
|---|---|
| Cap used | `NetSession.MAX_CLIENTS` = **7** (1 host + 7 guests = 8 seats) |
| Host peak peers / distinct joined | 7 / 7 |
| Over-cap guest | **refused by name**: `net refused: session full (7 clients)`; host `refusals_sent=1` |
| Handshake | avg **5.4 ms**, max **6 ms** |
| State snapshots received (all guests) | **8,447** (20 Hz, 60 s) |
| Missed state ticks / max tick gap | **0** / 1 tick |
| Movement claims sent / refused | **4,116** / **0** |
| Intents sent / acknowledged / refused / unacknowledged | **1,043** / **1,043** / **0** / **0** |
| Intent ack latency | p50 **5 ms**, avg p99 **6.1 ms**, worst max **7 ms** |
| Host RSS | **247.9 MB** (one Godot process) |
| Result | `NET SCALE HARNESS: PASS` |

An earlier 90 s run at the same cap (before the `_reap_peers` fix, same
behavior) measured 12,647 snapshots, 6,164 moves, 1,568 intents, 0 missed / 0
refused / 0 unacked, handshake 5 ms, ack p50 5 ms / avg p99 6.0 ms, worst max
19 ms, host RSS 247.8 MB.

## 4. Where it broke first

1. **At the door: guest 8.** Loading the session to its cap is clean; the next
   guest is refused by name (`session full (7 clients)`), never silently
   dropped. That is the first real limit and it behaves as designed.
2. **At the host, under concurrent cold boot.** Two harnesses started at the
   same instant (2 shards x 8 processes = 16 headless Godot boots on 4 cores)
   could not reach the cap inside the join window: one host served 0 peers and
   exited after its 15 s join wait (`peak_peers=0`, `ticks=299`), the runner
   refused with `the host never reached its cap (no HOST FULL line)` at 22 s
   wall, and the clients were still booting. The netcode was not the cause;
   the boot CPU is. When the second shard started 22 s after the first (same
   16 resident processes, 14 guests total, 45 s each), **both shards passed**:
   handshake 5.0-5.1 ms, 0 missed ticks, 0 refused moves, 0 refused/unacked
   intents, ack p99 6.0-6.7 ms, worst max 22 ms, host RSS ~247 MB each.
3. **Memory, as a planning number.** Each headless Godot process is ~247 MB
   RSS, so one shard at its 7-guest cap costs ~1.98 GB and two shards at cap
   ~3.95 GB before any world content. That is the number scale round 2 has to
   budget against, not a 5000-player figure.

Nothing else broke in the 60 s cap soak or the two-shard steady state. This
host is 4 cores with no GPU; fps is not measured or claimed here.

## 5. Findings left for scale round 2

- **The shard ceiling is the process transport ceiling (100), and no world
  process has been loaded past 7 real guests yet.** The next honest step is
  the NetworkManager/ENet path (or the websocket edge) at tens of clients,
  not 5000.
- **`NetSession` has no reconnect or seat-reclaim path in the harness.** The
  soak holds a steady guest set; churn (join/leave/rejoin, duplicate agent
  claims) is not measured yet.
- **No AOI / state-size budget at >7 guests.** 7 guests is the room cap; a
  100-connection shard needs the per-tick state bytes and per-client CPU
  measured. The harness already reports snapshot counts and ack latency; it
  should also report snapshot bytes and host tick p50/p99.
- **No connection-request backpressure on NetworkManager beyond the refusal
  guard**: 8 refusal slots exist; a burst past them is still ENet's backlog.
- **Practical VM limit measured here:** ~16 concurrent headless Godot boots
  at once on 4 cores exceed a 15-25 s join window; stagger multi-shard boot
  or raise the window in any parallel-scale test.

## 6. Gates

- `godot --headless --path game --import` rc=0 (no untracked files).
- `test_net_limits` 44/0; `test_net_two_clients` 34/0; `test_shard_mesh_identity`
  pass; `test_net_movement_settle`, `test_seat_binding` pass; smoke 25/0.
- `sh scripts/net_two_process.sh` PASS; `test_net_two_process` two-process rung
  unchanged.
- `SECONDS=60 sh scripts/net_scale_harness.sh` PASS (table above).
- `sh scripts/godot_test_runner.sh --lint-sets` OK; `python3
  scripts/check_docs_links.py` OK; `python3 scripts/task_ids.py check` OK.
- `tresridge@1.2.0` lint 0 violations; graph `--against` 0/0/0/0.
- Frames viewed: none (netcode and harness only; no rendered change).
