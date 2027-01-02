# T054 -- fewer client round-trips on READS (batch queries + one round-trip per read)

Lane: perf (julia-bridge reads). Reads were the remaining cost: each Godot
HTTPRequest round-trip is ~83 ms (client-side, measured T053), and
`ChunkInterest.query_index_cell` paid TWO of them (a `/health` probe, then the
query) because `query_chunk` returned `[]` for both "down" and "empty cell".

Shipped:
- `MultiIsoService.query_chunk_checked(key) -> {available, ids}`: empty reply
  = available=false (down), empty cell = available=true/ids=[]. `query_index_cell`
  now makes ONE round-trip, no health probe. Measured: 166.7 ms -> 83.3 ms (2.00x).
- `POST /batch_query` (server) + `MultiIsoService.query_batch(queries)`: an array
  of axis queries (chunk/spatial/faction/social/intersect) answered in ONE request
  -> {"results":[[ids],...]}. Ready for a caller that wants several cells at once
  (today's reads are one-at-a-time user commands, so this is the transport, not a
  hot path yet).
- test_julia_orchestrator_live.gd: +3 legs (4 mixed queries in one request match
  the individual queries; query_chunk_checked available=true live) -> 23/23 PASS.

Verification: parse 1373/0; smoke 19/0; all 6 julia tests PASS; live 23/23;
test_chunk_nearby 11/0, test_chunk_command 8/0.
