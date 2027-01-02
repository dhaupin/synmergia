# T0G2MM-SYN-TVBTF -- the session follows a handed-off player

Round after #544 (T0G08A-SYN-P142B). That round moved roster ownership and left
the question open: a handoff moves *ownership*, not a client's socket. This
round measured what that costs and closed the half that can be closed without a
connection handover.

## The measurement (fails-first)

`scripts/mesh_order_probe.sh` gained a fourth case, `order_handoff`: 2 shards x 2
clients, 20 events/s/shard, a handoff every second, CHURN=0. On the shipped #544
build:

```
[order] 2shard_handoff_1s  shard_1 <- shard_2  emitted=160 received=140 first=0 last=159 dups=0 gaps=20
[order] 2shard_handoff_1s  shard_2 <- shard_2  emitted=160 received=20  first=8 last=144 dups=0 gaps=20
```

**20 of 160 events left the client's shard at the seams.** The coordinator
resolved the route to the player's OWNER, which is a shard holding no socket for
that client; the events then arrived at the owner as `routed_same_source` (the
`shard_2 <- shard_2` pair) where nothing could deliver them. The coordinator's
own `dropped=0` was true and useless: it dropped nothing, it delivered to the
wrong shard.

## The decision, and why it is "must not"

The first cut moved the session row's `shard` with the owner (`move_session_shard`).
Re-measured, the case read **exactly the same 140/160**: `shard` in that row is
not "who owns this player", it is **where the client's socket is**. Moving it
moved the loss from the coordinator into the registry.

So the law is two fields and one ladder:

| field | means | moves on a handoff |
|---|---|---|
| `shard` | where the client's SOCKET is | **no** |
| `owner` | which shard owns the player | yes |
| `handed_from` | the shard it was handed from | yes |

- `LoginService.note_handoff(character, from, to)` stamps `owner` and
  `handed_from`, refreshes `last_seen` (the note is a heartbeat), and keeps
  `shard`. `LoginService.delivery_shard(character)` is the reader.
- `CoordinatorService.delivery_shard_for(player)` is ONE ladder for one
  question: the session row's socket shard, else the socket shard the
  coordinator learned from the shard's own `roster_add` (a shard's `roster_add`
  already names where its socket is), else the roster owner. The middle rung is
  what a mesh client with no login uses, so the law holds with and without a
  session registry.
- `_route_pending_under` resolves the target through it. Ownership still moves;
  delivery does not.

## The receipt

After the fix, same case, same knobs:

```
[order] 2shard_handoff_1s  shard_1 <- shard_2  emitted=160 received=160 dups=0 gaps=0 unordered=0 ordered=1
[order] 2shard_handoff_1s  shard_2 <- shard_1  emitted=159 received=159 dups=0 gaps=0 unordered=0 ordered=1
[order] 2shard_handoff_1s  handoff ok=8 refused=0 last_id=8 roster_sum_peak=4 mismatch_ticks=0
MESH ORDER PROBE: PASS (2shard_handoff_1s)
```

Every event the client's shard should see, it saw, in order, with no duplicate
and no gap, across 8 live handoffs -- and the three pre-existing cases (2-shard,
single-shard control, 500 ms stall recovery) stay green in the same run. The
verifier's `--require-handoff` refuses the case unless handoffs really landed
(`ok >= 1`, `refused == 0`, `mismatch_ticks == 0`), so a run where the knob was
ignored cannot pass.

`test_session_follows_handoff` (26 legs, net set) pins the unit half on the real
coordinator and the real session registry: owner noted, socket kept,
token/character/zone/account survive (`validate_session` still resolves), a
routed event for a handed-off player LANDS on its socket shard while the roster
says otherwise, the no-handoff control, a refused handoff stamping nothing, a
player with no session row falling back to its owner, and both refusal codes not
re-stamping. Fails-first: disabling the note reds 7 legs (11 passed, 7 failed).

## The seam this round does NOT close

The connection itself still does not migrate. Delivery follows the socket, so
the client keeps its stream and its sequence; but the client's *connection* stays
on the shard it joined, which means the owning shard does all game logic for a
body whose socket lives elsewhere -- every state change still costs a cross-shard
route. Closing that needs a real session handover (the old shard hands the
connection to the new one behind a resume token, with a replay window), which is
its own row. Recorded here rather than assumed: the order probe is the gate that
will show whether it worked, and it is now able to run with handoffs on.

A second, smaller finding: with `CHURN=1` the roster-sum invariant
(`sum of shard player_count == roster size`) read `mismatch_ticks=57`, because a
shard reports its LIVE PEER count and a handoff adjusts the roster count -- two
meanings on one counter. The handoff case therefore runs `CHURN=0` (as the long
soak did). Reconciling those two meanings belongs to the connection-migration
row, not to a knob here.

## Gates

- `scripts/mesh_order_probe.sh` (4 cases): PASS, as above.
- `--set net` (JOBS=2): see the PR.
- `--set smoke`: see the PR.
- `scripts/godot_test_runner.sh --lint-sets`: OK (the new test is registered in
  the net set, so it is not dead weight).
