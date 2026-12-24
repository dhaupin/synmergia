# julia-bridge

> Part of the [srv sidecar and operations index](../README.md).

Julia multi-iso orchestrator sidecar. Sibling of `srv/pg-bridge/` and
`srv/redis-bridge/` -- same role in the architecture: a non-Godot
service the game reaches over HTTP, never by import path.

Client: `MultiIsoService` (game/core/services/multi_iso_service.gd)
talks to `http://127.0.0.1:8090` (dev and the container; there is no
separate `julia` Compose service) to register entities and run
multi-axis intersection queries. Port 8090 is deliberate: 8080/8081 are
pg-bridge/redis-bridge. `MULTI_ISO_URL` (or `JULIA_BRIDGE_URL`) overrides
the URL at boot.

## Run

    cd srv/julia-bridge
    julia --project=. server.jl        # HTTP API server (needs HTTP.jl + JSON.jl)
    julia --project=. orchestrator.jl  # self-tests

Deps are stdlib + HTTP.jl + JSON.jl (see Project.toml). The root
Dockerfile installs Julia; the entrypoint starts it inside the
`synmergia` container.

**Started by the container.** `srv/docker/entrypoint.sh` starts the
stdlib-only `server_lite.jl` on `127.0.0.1:8090` in every server mode
(dev/prod/headless/coordinator) via `_start_julia_bridge`, so the
engine's `MultiIsoService` (autoload) reaches a live orchestrator and
mirrors the entity roster into it. Fails soft: no julia on PATH -> the
engine degrades to empty results, no boot failure.

## server_lite.jl — the RUNNABLE server (stdlib-only)

`server.jl` needs HTTP.jl + JSON.jl. In this container's Julia (1.11.1)
those pkgimages CANNOT compile (a segfault compiling a pkgimage for any
registered package -- see the env note in `labs/prd-perf-bridges.md`), so
`server.jl` never boots here or in CI and the orchestrator's live path
could never be exercised. `server_lite.jl` is the stdlib-only sibling:
the SAME HTTP API on `Sockets` + `jsonlite.jl` + a small HTTP/1.1 loop,
no registered packages. It boots anywhere Julia boots.

    julia --startup-file=no --compile=min --project=. server_lite.jl [--port 8090]

`--compile=min` is REQUIRED on this Julia build: its default optimizer
MISCOMPILES the request loop to a segfault (the same class of codegen
bug as the out-of-bounds read documented in `propmath.jl`). `--compile=min`
runs the interpreter path and is stable. The two codegen traps found
while porting are recorded in `jsonlite.jl`.

Endpoints are identical to `server.jl`; `MultiIsoService` points at the
same `http://localhost:8090`. The receipt
`game/tests/test_julia_orchestrator_live.gd` boots this server, drives
`MultiIsoService` through a real register -> query -> unregister cycle,
and asserts the results.

## Batch transport: N roster deltas in ONE round-trip

The transport is serialized (one in-flight request at a time -- a single
`HTTPRequest` node cannot overlap), and `server_lite.jl` answers every
request with `Connection: close`, so each request pays a fresh TCP
connection. Registering a zone roster one body per `POST /register` is
therefore N round-trips queued ahead of every query. Two endpoints
collapse that:

    POST /batch_register    body = JSON array of /register objects -> {"registered":N}
    POST /batch_unregister  body = JSON array of ids -> {"removed":N}

`MultiIsoService.register_entities` / `unregister_entities` call them.
The roster mirror (`EntityService.entity_registered` / `entity_unregistered`)
now COALESCES a frame's burst into at most two round-trips
(`_pending_register` / `_pending_unregister`, flushed once per frame via
`call_deferred`). The index is best-effort -- `ChunkInterest` reconciles
against local physics truth -- so a one-frame lag on a fresh spawn is
acceptable. Measured on the dev host (2026-12-21, N=200): 200 individual
`POST /register` = 16.9 s vs ONE `/batch_register` = 0.38 s (~44x).

Where the per-request time actually goes (measured, so the claim is honest):
the SERVER answers in ~5.7 ms (curl `time_total`), but a request through
Godot's `HTTPRequest` node -- the transport `MultiIsoService` uses -- costs
~80 ms, because the node drives the connection across several 16 ms frames.
That ~80 ms is CLIENT-side and paid per round-trip, which is exactly what
batching removes: N spawns go from N x ~80 ms to ~80 ms. Server-side
keep-alive would NOT help (the server is already ~5.7 ms; the client's frame
cadence dominates), so it is not pursued. The single write + `TCP_NODELAY`
in `write_response` is kept as a correctness win for non-Godot clients,
though it does not move the Godot-side number.

`test_julia_orchestrator_live.gd` pins the behaviour: a 25-spawn burst
coalesces into the index, and 40 batch-registered entities land/leave in one
request each.

## Query batching + one round-trip per read

Writes were the bulk cost; reads were paying TWO round-trips. `ChunkInterest.
query_index_cell` probed `/health` and THEN queried the chunk -- because
`query_chunk` returned `[]` for both "sidecar down" and "empty cell". The
read now uses `query_chunk_checked`, which reports `{available, ids}`: an
empty reply is `available=false` (down), an empty cell is `available=true`
with `ids=[]`. That removes the health round-trip. Measured on `/nearby`'s
path (10 calls): health+query = 166.7 ms vs one `query_chunk_checked` =
83.3 ms -- exactly 2x, since each Godot HTTPRequest round-trip is ~83 ms.

For a caller that wants SEVERAL cells at once, `POST /batch_query` answers an
array of axis queries in one request:

    body {"queries": [{"kind":"chunk","key":K}, {"kind":"spatial","v":V},
                      {"kind":"faction","f":F}, {"kind":"intersect","spatial":V,"faction":F}]}
    -> {"results": [[ids...], [ids...], [ids...], [ids...]]}

`MultiIsoService.query_batch(queries)` wraps it. The live receipt pins it: 4
mixed queries answered in ONE request, each matching the individual query.

## Performance: the JIT is ~10x over the interpreter (measured)

`bench_orchestrator.jl` (20k register + 5k intersect, the same workload as
`game/tests/bench_multi_iso.gd`):

| mode | time | vs GDScript |
|---|---|---|
| GDScript (`bench_multi_iso.gd`) | ~33.3 s | 1x |
| Julia, `--compile=min` (interpreter) | ~1.26 s | ~25x |
| Julia, default JIT | ~0.135 s | ~250x |

`total=166672` matches across all three (a correctness cross-check). The
`--compile=min` requirement above is KEPT for CI safety, but note it is
conservative on the dev host: `server_lite.jl` served the full
register/intersect/chunk cycle AND a 4000-request load under the default
JIT with no segfault (2026-12-21). If a CPU-specific re-verification holds
on CI, dropping `--compile=min` is a ~10x batch win for free.

## Spatial axes: vertex + canonical chunk

An entity is indexed on TWO spatial axes:

- the coarse 0..11 icosahedral VERTEX (`/spatial/:v`) -- near-uniform,
  ~1/12 of the planet per bucket; and
- the EXACT canonical clipmap CHUNK (`GET /chunk/:c`) -- `PropChunk`
  (terrain face 0..19 + a barycentric cell at depth 6), the
  player-independent cell the prop layer and every client derive
  (`labs/prd-clipmap.md` sec. 12).

`/register` and `/intersect` take a `chunk_key` (>= 0; -1 means "no
position", so a body with no position is indexed on every axis EXCEPT
`chunk`). The Godot side derives it with `PropChunk.chunk_for_dir`, the
same law the prop layer uses, so the server holds exactly the cell a
client derives. Readers: `MultiIsoService.query_chunk` /
`query_chunk_at_dir`; admin `/chunk` prints the sender's cell + the
bodies the index holds there.


## History

Relocated 2026-09-30: the files spent time inside
`game/core/frame/srv/` (wrongly, as "frame primitives") and briefly
`labs/multi-iso/srv/`, but the repo's bridge convention is `srv/`
-- this slot, next to pg-bridge and redis-bridge. The original
canonical-slot doc survives archived at
`labs/archive/docs/architecture/labs-organization.md`.
