### The socket keeps the stream, the roster keeps the owner

A cross-shard handoff moved roster ownership only, so the coordinator routed a
handed-off player's events to the new owner -- a shard with no socket for that
client. The order probe now has a handoff case that measures it: **20 of 160
events left the client's shard at the seams**.

The session row resolves it without moving the connection: `shard` stays where
the client's socket is, the row gains `owner`/`handed_from`, and delivery
follows the socket while game logic follows the owner
(`CoordinatorService.delivery_shard_for`: session row -> socket shard learned
from `roster_add` -> roster owner). Same case after the fix: 160/160 and 159/159
received, 0 duplicates, 0 gaps, 0 reorder across 8 live handoffs.

The connection itself still does not migrate; that is the next row, and the
probe is now able to run with handoffs on to prove it when it lands.
