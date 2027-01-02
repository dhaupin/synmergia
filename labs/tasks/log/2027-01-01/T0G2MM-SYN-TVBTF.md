# T0G2MM-SYN-TVBTF -- the socket keeps the stream, the roster keeps the owner

Follow-up to T0G08A-SYN-P142B. The handoff moved roster ownership only, so a
route for a handed-off player resolved to the new OWNER -- a shard with no
socket for that client. Measured it first: the order probe's new handoff case
read 140 of 160 events at the client's shard, gaps=20.

The first cut moved the session row's `shard` with the owner; re-measured, the
same 140/160. `shard` is the SOCKET shard, not the owner. So: the row gains
`owner`/`handed_from`, `shard` stays, and `CoordinatorService.delivery_shard_for`
is one ladder (session row -> socket shard learned from `roster_add` -> roster
owner) that routing now uses. After the fix the same case is 160/160 and
159/159, 0 dups, 0 gaps, 0 reorder across 8 live handoffs.

Left open on purpose: the CONNECTION still does not migrate (a handover with a
resume token is its own row), and with churn on, a shard's `player_count` is a
socket count while a handoff adjusts the roster count -- mismatch_ticks=57, so
the handoff case runs CHURN=0.

PR #554. Report: labs/tasks/reports/T0G2MM-SYN-TVBTF_SESSION_FOLLOWS_HANDOFF.md
