# rust-bridge

> Part of the [srv sidecar and operations index](../README.md).

Native Rust peer of [`srv/julia-bridge/`](../julia-bridge/README.md): the
multi-iso orchestrator over NSC-9 axis buckets. Same role, same wire, a
second runtime -- so `MultiIsoService` can point at either sidecar by
changing `MULTI_ISO_URL`, and a batch workload can be measured against
both.

## Why a second runtime

`labs/prd-perf-bridges.md` states the decisive law: a sidecar wins only
when the per-call compute is much larger than the round-trip -- batch or
offline work. The orchestrator is exactly that shape: one
`/batch_register` for a frame's roster burst, one `/batch_query` for a
read set, one inverted index for the intersection. The Rust bridge is a
drop-in peer, not a new API, so the comparison is honest: same requests,
same answers, two runtimes.

## Throughput (release, loopback, Python client)

| Workload | Rate |
|---|---|
| `/batch_register`, 1000/req | ~111k entities/s |
| `/batch_query`, 100/req | ~117k queries/s |
| single `GET /chunk/:c` | ~0.31 ms/req |

The batch endpoints are the point: 20k queries in 0.17 s batched versus
0.31 ms per single-request round trip. `bench.py --port 8090 --no-boot`
runs the same workload against `server_lite.jl`, so the comparison is one
script.

## Run

    cd srv/rust-bridge
    cargo build --release
    ./target/release/synmergia-rust-bridge --port 8091

The process binds `127.0.0.1:8091` (8090 is Julia). To use it:

    MULTI_ISO_URL=http://127.0.0.1:8091

`MultiIsoService` reads `MULTI_ISO_URL` (or `JULIA_BRIDGE_URL`) at boot;
no game code changes.

## Wire contract (identical to `server_lite.jl`)

| Route | Body | Answer |
|---|---|---|
| `GET /health` | -- | `{status: "ok", entities: N}` |
| `GET /stats` | -- | `{total_entities, axes: {axis: count}}` |
| `POST /register` | `{id?, facility?, spatial_vertex?, faction_id?, birth_year?, social_group?, game_class?, chunk_key?}` | `{id, nsc9}` |
| `POST /unregister` | `{id}` | `{id, removed}` |
| `POST /batch_register` | array of `/register` bodies | `{registered, entities}` |
| `POST /batch_unregister` | array of ids or `{id}` | `{removed, entities}` |
| `GET /spatial/:v` | -- | `{vertex, entity_ids}` |
| `GET /faction/:f` | -- | `{faction_id, entity_ids}` |
| `GET /social/:s` | -- | `{social_group, entity_ids}` |
| `GET /chunk/:c` | -- | `{chunk_key, entity_ids}` |
| `POST /intersect` | `{spatial_vertex?, faction_id?, social_group?, chunk_key?}` | `{count, entity_ids, entities}` |
| `POST /batch_query` | `{queries: [{kind, ...}]}` | `{results: [[ids], ...]}` |

`kind` is `chunk` (`key`), `spatial` (`v`), `faction` (`f`), `social`
(`s`) or `intersect` (`spatial`/`faction`/`social`/`chunk`).

## Axes (the Julia design, ported 1:1)

One inverted index: axis number -> set of entity ids.

| Axis | Range | Source |
|---|---|---|
| spatial | 1 + vertex | `spatial_vertex` |
| faction | 100 + id | `faction_id` |
| temporal | 200, 201 | `birth_year` (year, season) |
| social | 300 + group | `social_group` |
| game | 400 + class | `game_class` |
| chunk | 500 + key | `chunk_key` (`>= 0` only) |

A body with `chunk_key < 0` has no position and is registered on every
axis except `chunk`, so "who is in chunk C" never matches a position-less
body. A single-axis query is a map lookup; a multi-axis query intersects
the smallest bucket first (O(min)).

## Parity note

The `nsc9` string uses a stable FNV-1a sequence; the Julia side uses
`hash(id * suffix)`, which is not stable across runtimes. The index and
the `entity_ids` are the contract; the sequence digit is presentation.
`srv/test_rust_bridge.py` drives the same request table against the Rust
server, and `cargo test` pins the index semantics (including the
`chunk_key < 0` rule and the min-bucket intersection).

## Test

    cd srv/rust-bridge && cargo test
    python3 bench.py   # same workload; --port 8090 --no-boot measures Julia

8 tests: register/query, min-bucket intersection, chunk skip, batch
register + batch query, unregister across every bucket, health/stats,
defaults and generated ids, and one full TCP round-trip.
