# T0G33P-SYN-8ZKNJ -- 50 shards x 100: the routing design, and the number that scopes it

Status: design row, delivered. No code, no test, no data. The build round is
scoped in section 6 and its receipt is named there.

## 0. The one number, first

From `T0G311-SYN-WZFEF` (#594), the production row shape (T3 four-slot rows,
AOI 25 m + delta), **one shard, 100 peers**, measured on this repo:

| what | p50 | p99 | max | of 50 ms |
|---|---|---|---|---|
| whole tick (build + select + send) | 13.92 ms | 19.77 ms | 24.90 ms | 40% at p99 |
| send alone | 6.63 ms | 9.61 ms | -- | -- |
| build + select (derived: total - send) | 7.29 ms | 10.16 ms | -- | -- |

226,535 B/tick encoded (peak 258,422; 4.32 MB/s at 20 Hz), 0/501 ticks over
budget. The flat door at the same 100 peers: **p99 108.22 ms**, 147/380 over
budget, 26 clients could not even join, 1,553,648 B/tick (94.57 MB/s).

So a single shard at 100 already spends **two fifths of its tick budget** at
p99, and that cost does not change with the number of shards: 50 shards is 50
of those, in parallel, on 50 processes. **The shard count is not a routing
question, and no routing change makes one shard faster.** What a seam can do is
add a cost to a tick that is already 40% full, which is why the design below is
about *who pays* and *which line*, not about throughput.

One consequence of the transport ceiling is worth stating up front:
`GameConfig.Network.MAX_PLAYERS` is **100** (`game/core/autoload/game_config.gd`),
`MAX_CONNECTIONS = MAX_PLAYERS`, and `ShardManager.configure` refuses a cap
outside `1..ceiling`. **50 x 100 is 50 processes, every one of them exactly at
its own transport ceiling.** There is no spare socket anywhere in that fleet:
not for a handoff to land in, not for a neighbour to absorb.

## 1. What exists today (the design reuses it; none of it is rebuilt)

| piece | where | what it already answers |
|---|---|---|
| shard identity, cap, self-announce | `core/services/shard_manager.gd` | `shard_id`, `max_players_per_shard` (refused outside the ceiling by name), `_register_with_coordinator`, `register_connected_shard` ("for future meshing") |
| registry + roster | `core/services/coordinator_service.gd` | `register_shard`, `assign_player_to_shard` (idempotent: a repeat does not re-count), `get_shard_for_player`, `get_all_shards` |
| handoff | same | `handoff_player` + `_handoff_move`: ONE law, refusals named (`empty_ids`, `no_player`, `source_mismatch`, `same_shard`, `target_offline`), HLC-stamped `player_migration` event, session note |
| **owner vs seat** | same | `delivery_shard_for(player_id)`: the shard holding the client's SOCKET (the session row) first, then the roster owner. The two are already different questions. |
| session seat record | `core/services/login_service.gd` | the named `sessions` store, one row per live session carrying `{token, account, character, shard, zone, minted_at, last_seen, epoch}`; `delivery_shard(character)` reads the row's `shard` |
| cross-shard events | coordinator | `emit_cross_shard_event(type, source_shard, payload, hlc, entity)` -> `cross_shard_event_emitted`, plus a `_cross_shard_pointers` table (`pointer_type -> id -> data`) |
| **a coordinator budget line** | coordinator | `coordinator_tick(budget_us = COORDINATOR_TICK_BUDGET_US /*50_000*/)`: a drain reserve, a DEADLINE, a mesh poll capped at `COORDINATOR_MESH_POLL_MAX_US`, the route poll on the remainder, FIFO carry queues (`_coord_pending_mesh`, `_coord_pending_route`), a `deferred` flag when budget-stopped, and `over_budget` |
| the shard's tick budget | `core/services/tick_service.gd` | phases 1..4 = 5 / 25 / 10 / 8 ms of 50 (48 total), per-phase `tick_overrun`, a budget-breach log at 40 ms |
| AOI scoping | same | `_compute_aoi_diff(peer)` boxes chunks around the body's position and slices the tick's own diff through an index |
| subtree reads | `core/frame/kv/t3.gd` | `get_full_scope_snapshot(scope)`, `walk(scope, cb)`, `_subtree_paths`, `_is_under` |

Two of these are the whole design: **`delivery_shard_for` already separates the
owner from the seat**, and **`coordinator_tick` already owns a deadline with a
deferral law**. The routing work is a new STAGE inside that deadline, not a new
budget and not a new registry.

## 2. What a cross-shard message needs: three fields, each with an owner

A seam message is not "a packet with a shard in it". It carries three things,
and each one already has a home:

**(a) The shard id -- the AUTHORITY.** Who may change the row. For a player:
`CoordinatorService.get_shard_for_player(player_id)` (the roster). For a body
that is not a player (an NPC, a prop, a pet), authority follows the ZONE:
`ZoneManager.get_entity_zone_id(body)` -> the zone's shard. A message that
names a row without its authority shard cannot be validated, and the first
thing a receiver must do is REFUSE a write whose authority is not itself.

**(b) The seat -- where the body IS, which is not who owns it.** The existing
split is the model: the socket shard (session row) versus the roster owner.
For a seam read the seat needs one more coordinate, because an AOI is a BOX,
not a shard:

```
{authority_shard, seat_shard, seat_chunk, seat_path}
```

- `seat_shard` -- from `delivery_shard_for(player)` (socket first, roster as
  fallback), so a player whose socket has not moved yet is read from where the
  socket is, not where the roster says the body is.
- `seat_chunk` -- the chunk key the AOI box already computes
  (`int(floor(pos.x / CHUNK_SIZE))`), because the AOI unit is a chunk, and a
  seam is a chunk boundary, not a coordinate.
- `seat_path` -- the row's path in its own tree. That IS the address the
  transport already carries (`agent/peer_N` in the harness, `entities/<id>` in
  the production tree), so no new identifier is minted.

Note what is NOT needed: a new id. The session row already carries the shard
and the zone and a liveness stamp (`last_seen`, TTL), and the T3 path already
addresses the row. **A seam message needs routing keys, not identity.**

**(c) A coordinator budget line -- and it already exists, so the rule is
"charge it to the existing deadline".** `coordinator_tick` is the line: a
50 ms budget with a reserve, a deadline, capped polls and a `deferred` flag.
A cross-shard READ joins it as a third stage with its own cap, e.g.
`COORD_ROUTE_READ_MAX_US`, under the SAME deadline. The law that makes this
honest is the one the coordinator already obeys: **work that cannot finish
before the deadline is deferred and counted, never waited for.** A read that
misses its slot defers; it does not grow the tick.

## 3. Where the tick budget is spent when a client stands at a boundary

Today: nowhere, because the seam does not exist in the code. `_compute_aoi_diff`
boxes the LOCAL tree around the body, so a client standing on a shard boundary
whose AOI box spans the neighbour's chunks receives **nothing** for those
chunks -- not a cost, a silent hole (the client sees a hard edge). That is the
defect this design exists to price.

Three laws are possible. The cost of each, against the measured tick:

**A. Borrow the band (pull).** The seat shard reads the neighbour's overlap
band with `T3.get_full_scope_snapshot`/`walk` and merges it into the peer's
diff.
- Cost: a cross-process read INSIDE the seat's tick (the new, unbounded thing),
  plus the seat builds bytes for rows it does not own -- ~half a boundary
  client's rows (see the arithmetic below). The wire bytes per client are
  unchanged; the BUILD moves.
- Needs: the neighbour to answer with `(path, old_hash, new_hash, bytes)` -- the
  exact row shape #594 measured -- or the borrow is a snapshot every tick and
  the delta advantage (391 B/row flat vs 103 B/row delta) is lost.
- Refused shape: a blocking read. The borrow must carry a deadline and a
  counted fallback (`send the local half, drop the foreign half, count it`).

**B. Two streams (subscribe).** The client subscribes to both shards and merges
in the client.
- Cost: the client's receive doubles for boundary clients, and both shards must
  know the client's seat in their OWN frame. The client holds ONE socket today,
  so this needs a transport change: one connection, two streams demultiplexed
  by shard id. That is a client-transport round, not a routing one.
- Refused for the first hop, on cost and on the socket fact.

**C. Mirror the band (push).** The neighbour mirrors its boundary band into the
seat's tree, so the seat's AOI query is untouched.
- Cost: a write path with a staleness rule (the mirror is authority-free and
  must never be written back), and the mirror must be bounded to a band of
  chunks or the two trees converge into one.
- The best steady-state shape, and the worst first step: it needs the borrow's
  row shape anyway, plus a reconciliation law.

**Recommendation: A first, C later if the borrow's latency shows, B only with a
two-stream client transport.**

The arithmetic that sizes A (DERIVED, not measured -- it is geometry on the
measured row cost): a chunk-box AOI centred on a seam has about half its area
on the far side; a seam CORNER has about three quarters. Row density is
uniform, so a boundary client's row count is roughly unchanged while **about
half of its rows become foreign**. At the measured 103 B/row (delta) and ~11
changed rows/peer/tick, a boundary client's foreign share is ~570 B/tick: a
seam of 100 boundary clients costs a seat ~57 KB/tick of bytes it did not build
before, plus the read. That is small against 226 KB/tick -- which is the
finding: **the bytes are not the problem; the read inside the tick is.**
A tick that waits on another process is a tick that cannot keep its deadline,
and the whole measured margin (p99 19.77 of 50 ms) is the room a stall would
eat first.

One more derived number, for the fleet: at 100 clients each at the ceiling,
the per-shard tick is unchanged by the seam, but a shard whose boundary band is
populated pays for its own clients PLUS the foreign half of its boundary
clients' rows, and it pays the read in its own tick. The fleet total is
therefore 50 x (13.92 p50 / 19.77 p99) plus whatever the seam adds to the
shards that HAVE a seam -- a property of the world's shard map, not of the
fleet size. **A shard map with few seams is the cheapest performance decision
available, and it is a world-design decision, not a network one.**

## 4. A gap this design found (named, not fixed)

`_handoff_move` (coordinator_service.gd, the roster row) increments the target
shard's `player_count` with **no cap check**, and the refusal list has no
`target_full`. `ShardManager.player_connected()` does refuse a connection at
the cap -- so the ROSTER and the TRANSPORT disagree: a handoff into a full
shard is accepted by the coordinator and then refused by the socket. At 50 x
100 every shard is at the ceiling, so that disagreement is not hypothetical:
it is the first handoff attempt in a full fleet.

This belongs to the first hop (section 6), because it is the seam's other half
-- a boundary body that crosses the seam is a handoff, and a handoff with
nowhere to land must be refused by name.

## 5. What this row does NOT decide

- **Whether 50 x 100 is the right fleet shape.** One shard at 100 is the
  transport ceiling, so the fleet size is a capacity/host question (50 Godot
  processes at ~1-1.5 GiB each is not one box), not a routing one.
- **Coordinator HA.** The roster is an AUTHORITY row, so it stays in an
  UNNAMED store by the durable-store law -- and that is honest: a restart loses
  it. What makes that survivable is already there: the named `sessions` rows
  carry each character's `shard`, so `delivery_shard` can rebuild the roster
  from the seat records. A warm start is a rebuild, not a restore.
- **Body migration semantics** (what a body does while it is in two shards'
  trees). The first hop reads; it does not move a body.

## 6. The first hop (scoped for the build round)

1. **A `cross_shard_read` stage inside `coordinator_tick`**: its own cap
   (`COORD_ROUTE_READ_MAX_US`), under the existing deadline, with the existing
   deferral law, and counters in the tick's return: `read_rows`, `read_bytes`,
   `read_us`, `deferred`, `refused`.
2. **The row shape is #594's**: `(path, old_hash, new_hash, bytes)`, so a
   borrowed band is a DELTA. A snapshot-per-tick borrow throws away the
   measured 391 -> 103 B/row and must be refused as a design.
3. **`target_full` on handoff** (section 4): the roster refuses what the
   transport would refuse, by name, counted.
4. **The receipt**: two shard processes, one client standing on the seam.
   Report the seat's tick p50/p99 beside the same client NOT on the seam, and
   the borrowed bytes. Fails-first: with `COORD_ROUTE_READ_MAX_US = 0` the
   client's foreign half must be absent AND counted (`deferred`/`refused`), so
   a green run cannot be a run that never crossed a seam.

Not in the first hop: the two-stream client transport (B), the mirror (C), body
migration, coordinator HA.

## 7. Files read for this design

`core/services/shard_manager.gd`, `core/services/coordinator_service.gd`,
`core/services/tick_service.gd`, `core/services/login_service.gd`,
`core/frame/kv/t3.gd`, `core/autoload/game_config.gd`, and the numbers from
`labs/tasks/log/2027-01-02/T0G311-SYN-WZFEF.md` (measured, #594).
