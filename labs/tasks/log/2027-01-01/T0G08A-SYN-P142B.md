# T0G08A-SYN-P142B -- cross-shard handoff is one law, and 100 clients held for ten minutes

`CoordinatorService.handoff_player(player, from, to, reason)` now owns every
cross-shard move: the caller names the source it expects (a stale caller cannot
move a player another shard owns), the target must be online, and each refusal
is named and counted (`empty_ids`, `no_player`, `source_mismatch`, `same_shard`,
`target_offline`). The move is one roster row, one count each way, and
`player_shard_changed` + `player_handoff` + the HLC-stamped `player_migration`
event; `assign_player_to_shard` routes its MOVE case through the same law so the
two doors cannot disagree.

`test_shard_handoff` (net set, 28 legs) pins it on the real coordinator,
including a route that follows the new owner. That leg cost an hour: the memory
bus SKIPS the publisher, so a single-identity test published and polled into the
void (`routed=0 dropped=1`). The fix is two peer bus identities sharing the
process store (`shard_a`/`shard_b`, the coordinator's own id is `shard_1`), which
is the memory bus's documented shape. Fails-first proven by disabling the two
guards (six legs red, the stale replay included).

The load half: `HANDOFF_EVERY_MS` hands one live roster player to another online
shard every N ms inside the real mesh. Rung 1 (100 clients, 30 s, a move every
second): 30 handoffs, 0 refused, PASS. Rung 2 (the long soak, 100 clients held
600 s, a move every 2 s): 300 handoffs, 0 refused, 119,990 routed events,
0 dropped, 0 engine noise, coordinator tick p99 800 us and shard p99 3.7 ms
against the 50 ms budget, and flat memory -- coordinator +64 KB, each shard
+128 KB over ten minutes. Two gates had to be made honest first: the roster
"counted once" leg read the END-of-run sum (0, because the shards unregister
before RESULT) and passed vacuously -- it is now a per-tick invariant
(`roster_mismatch_ticks`); and the "no same-source delivery" law cannot hold on
a handoff rung (a handed player is legitimately owned by the shard that still
holds their socket), so that rung demands full accounting plus real cross-shard
traffic instead.

Lane budgets, from the three sandboxes this round lost: the box is 4 cores /
15.99 GiB / no swap; a light boot peaks at 267 MiB, the heavy playthrough at
1901 MiB, and this whole 5-process soak at 447 MiB. The killer was 8 concurrent
full-game boots (14.9 GiB) -- `JOBS` in the environment was IGNORED (only `-j`
was read), so the lane rule `JOBS=2 sh scripts/godot_test_runner.sh --set <area>`
ran 4-wide, and the runner's per-worker figure (1536 MiB) was under the measured
1901 MiB. Both fixed, plus an aggregate log budget (512 MiB) and
`scripts/lane_guard.sh` for everything that is not the runner.

Not proven, and said plainly in the report: a handoff moves ROSTER ownership,
not a client's socket. The routed stream follows the new owner; the session
does not. That is the next row.
