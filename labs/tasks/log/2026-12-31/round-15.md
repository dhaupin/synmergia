# T053 -- Julia bridge batch transport (N roster deltas in ONE round-trip)

Lane: perf (server / julia-bridge). Installed Julia 1.11.1 to `~/julia-bin`
(patched `libopenlibm.so` PT_GNU_STACK to clear the execstack the container
refuses -- only that .so needed it). All 6 julia tests pass.

Found: `MultiIsoService` registers the roster ONE entity per serialized
`POST /register`, and `server_lite.jl` answers `Connection: close`, so a zone
load of N spawns is N fresh-connection round-trips queued ahead of queries.
Measured (harness HTTPRequest, N=200): 200 individual = 16.9 s vs ONE batch
= 0.38 s.

Shipped:
- `server_lite.jl`: `POST /batch_register` (JSON array of entities) +
  `POST /batch_unregister` (JSON array of ids).
- `MultiIsoService`: `register_entities` / `unregister_entities`; the roster
  mirror now coalesces a frame's burst into <=2 round-trips (`_pending_*`,
  `_flush_batch` via `call_deferred`). Index is best-effort (ChunkInterest
  reconciles vs local truth), so a one-frame lag on a fresh spawn is fine.
- `test_julia_orchestrator_live.gd`: +6 legs (25-spawn coalesce, 40 batch
  register/unregister in one request) -> 20/20 PASS.
- README: batch transport + measured JIT perf table (GDScript 33.3s vs Julia
  interp 1.26s vs JIT 0.135s, total=166672 matching).

Verification: parse 1373/0; smoke 19/0; all 6 julia tests PASS; live 20/20.
Follow-up (not taken): keep-alive in the hand-rolled loop (speeds single
queries; risky per the jsonlite codegen traps). JIT mode is a ~10x batch win
but kept `--compile=min` for CI safety pending CPU-specific re-verification.
