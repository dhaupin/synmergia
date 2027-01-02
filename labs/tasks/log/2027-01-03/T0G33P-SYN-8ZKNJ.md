# T0G33P-SYN-8ZKNJ -- 50 shards x 100: the routing design (design row, no code)

Asked for: do not build it. Write the routing design as a row -- what a
cross-shard message needs (shard id, seat, a coordinator budget line), where
the tick budget is spent when a client stands at a boundary, and one measured
number from what exists today -- so the next round can build the first hop.

Delivered as a design with a receipt:
`labs/tasks/reports/T0G33P-SYN-8ZKNJ_SHARD_ROUTING.md`.

## What the row settles

1. **The measured number.** One shard, 100 peers, production row shape, AOI
   25 m + delta (#594): tick p50 13.92 ms / p99 19.77 ms / max 24.90 ms of a
   50 ms budget, 226,535 B/tick encoded, 0/501 over budget. Split: send p50
   6.63 / p99 9.61, so build+select is ~7.3 p50 / ~10.2 p99. The flat door at
   the same 100 peers is p99 108.22 ms with 26 clients that cannot join -- the
   AOI/delta door is what makes 100 fit, and a seam design must not undo it.
2. **50 x 100 is not a scale-out of one process.** `MAX_PLAYERS` is 100 and
   `ShardManager.configure` refuses a cap above the ceiling, so the fleet is 50
   processes each AT its own transport ceiling. Nothing about routing makes one
   shard faster; a seam only ADDS cost to a tick that is 40% full at p99.
3. **What a seam message carries: `{authority_shard, seat_shard, seat_chunk,
   seat_path}`.** No new identity is needed -- the roster names the authority
   (`get_shard_for_player`), the session row names the socket shard
   (`delivery_shard_for` already separates owner from seat), the AOI already
   boxes by chunk, and the T3 path already addresses the row.
4. **The budget line already exists.** `coordinator_tick` owns a 50 ms budget
   with a reserve, a deadline, capped polls and a `deferred` flag. A seam READ
   joins it as a third stage with its own cap, under the SAME deadline, and the
   law is the one the coordinator already obeys: work that cannot finish before
   the deadline is deferred and counted, never waited for. **A tick never waits
   on another shard.**
5. **Where the boundary cost lands.** Today a boundary client's foreign chunks
   return NOTHING (`_compute_aoi_diff` boxes the local tree) -- a silent hole,
   not a cost. Of the three laws, the recommended first step is BORROW THE BAND
   (pull with a deadline and a counted fallback), reusing #594's row shape so a
   borrow is a delta. Two streams needs a client-transport change (one socket
   today); the mirror is the better steady state and the worse first step.
   Derived arithmetic: a seam-centred AOI has ~half its rows foreign (~75% at a
   corner), which is ~570 B/tick per boundary client -- small against 226 KB.
   **The bytes are not the problem; the read inside the tick is.**
6. **A gap found, not fixed:** `_handoff_move` bumps the target's
   `player_count` with no cap check and there is no `target_full` refusal, so
   the roster accepts a handoff the socket will refuse. At 50 x 100 every shard
   is full, so that disagreement is the first handoff in a full fleet. Filed
   into the first hop, not patched here (this row builds nothing).

## The first hop, scoped for the next round

`cross_shard_read` inside `coordinator_tick` (`COORD_ROUTE_READ_MAX_US`, the
deadline, the counters) + `target_full` on handoff, receipted by two shard
processes and one boundary client (seat tick p50/p99 beside the same client not
on the seam, borrowed bytes), fails-first at a zero read budget.

## Not decided here

Whether 50 x 100 is the right fleet shape (capacity, not routing); coordinator
HA (the roster is authority, so unnamed by law -- rebuildable from the named
`sessions` rows); body migration semantics.
