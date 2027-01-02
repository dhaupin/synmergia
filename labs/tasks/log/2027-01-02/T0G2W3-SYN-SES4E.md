# T0G2W3-SYN-SES4E -- NET: per-peer AOI/diff scoping for the tick, and the ladder re-measured

Row taken from dhaupin's old chats, on the board as
`T0G2W3-SYN-SES4E`. The brief is the row's title; this file is the recon, so
the round starts from what the tree already does instead of rebuilding it.

## The target

One row per client reaches every client each tick: 952 KB/tick, 19 MB/s at 100
peers. Scope each peer's updates to what it can see, diff against what it was
last sent, and re-run the ladder so the budget is measured again.

## What already exists (do NOT rebuild these)

- **`NetworkManager.broadcast_world_state_scoped(payload, views, anchors,
  aoi_radius, delta, budget_us, slice_state)`** (`core/autoload/network_manager.gd:1257`)
  already does the radius cut, the per-peer baseline diff, the `{"op":"del"}`
  removal rows, and the time-budgeted peer slicing.
- **It is pinned**: `tests/test_net_aoi_scope.gd` (T142-SYN-2MWMJ, T148-SYN-12RGA)
  holds the radius boundary, the first-tick/unchanged/changed/removed cases, the
  slicing cursor, and a real ENet wire receipt where the near peer's bytes
  exceed the far peer's and a second unchanged delta tick sends no packets.
- **The packed-shard ladder already calls it**:
  `tests/support/mesh_packed_shard.gd` `run_tick()` ->
  `broadcast_world_state_scoped(...)` with `aoi_radius = 25.0` and
  `delta = true` by default (`--aoi_radius=F --delta=0|1`). Its bundle is one
  row per peer (`agent/peer_<id>`, `{"p":[x,0,z],"y":0,"hp":100}`).
- **The live tick computes a per-client diff too**: `TickService._phase4_diff_emit`
  -> `_compute_aoi_diff(client_id)` -> `_apply_lod` -> `_flatten_aoi_diff` ->
  `NetworkManager.send_to_peer(client_id, payload)`.

So the question is not "is there AOI". It is **where the 952 KB/tick actually
goes**, and what is still unscoped. Candidates to measure, not guess:

1. **Radius vs density.** 100 peers on the ladder's grid sit inside each other's
   25 m radius, so the "scoped" cut is the full set and scoping buys nothing.
   The ladder's own numbers at `--aoi_radius=0` vs `25` vs `>= grid` say whether
   the win is radius, delta, or payload shape.
2. **Payload shape.** A row is a Dictionary with a float array; 100 rows x 100
   peers is 10,000 rows/tick before any diff. Bytes per row is the lever that
   survives a dense crowd.
3. **Delta elision.** Rows that change every tick cannot be elided by a baseline
   diff. What changes (position) vs what does not (hp, static props) is the cut.
4. **The bundle's lifetime.** `bundle_built`/`bundle_state` are rebuilt when a
   sliced pass completes, so the bundle is not shared across ticks even when its
   rows are unchanged.
5. **The flat door.** `_broadcast_world_state` (unscoped) still exists and is
   called by `request_full_state_sync`; make sure no per-tick path reaches it.

## The receipt this row owes

A ladder run at 100 peers with the byte metric named, `delta=0` and `delta=1`,
and the AOI radius swept, published before/after **at the same peer count** --
the same law as the draw-call receipt: a number measured at a different load is
not a comparison. Then `--set net` (plus whatever set the change touches) and
the budget re-published.

## Housekeeping

- The promote #566 merged into `main` at `1966e601`, so the staging proxy path
  (`functions/game/r2-key.js` `proxyToProduction`) is live.
- T172-SYN-G1C90 stayed with the Security lane and is closed by #573; nothing
  here touches it.
