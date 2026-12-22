# mycelium: synmergia's first consumer

Synmergia uses [mycelium](https://github.com/dhaupin/mycelium) as its vector
store through the `/srv` typed-function contract. The sidecar is mycelium's
Rust runtime (`srv/rust` in that repo), which reads a portable `MYCS3`
snapshot and decodes its E8/D4 codes in process.

This folder is the consumer side: a stdlib client, a cross-repo parity test,
and the benchmark that shaped the sidecar's `search_batch` and decode cache.

## Layout

| File | Purpose |
|---|---|
| `client.py` | `MyceliumClient`: `/health`, `/call`, `snapshot_stats`, `search`, `search_batch`. |
| `test_mycelium_consumer.py` | Boots the sidecar, builds a `MYCS3` snapshot, asserts Rust top-k == the Python reader's. Skips without the binary/package. |
| `bench.py` | 20k x 64 snapshot; `search`, `search_batch`, and a numpy baseline over the same decoded rows. |
| `bench_migration.py` | synmergia's KV/SQL/vector workloads against mycelium's arms and the plain baselines; `MIGRATION.md` is the report. |

## Run

Build the sidecar once (beside this checkout):

    cd ../mycelium/srv/rust && cargo build --release

Then, from the synmergia root:

    python3 srv/mycelium/test_mycelium_consumer.py
    python3 srv/mycelium/bench.py --vectors 20000 --dim 64 --queries 200

`MYCELIUM_SRV_BIN` overrides the binary path. The benchmark needs the
mycelium Python package (`pip install -e ../mycelium`).

## Benchmark (20k x 64, k=10, 200 queries)

| Lane | p50 | Throughput |
|---|---|---|
| `search` (cached snapshot) | 3.74 ms | 267 q/s |
| `search_batch` (50/req) | - | 339 q/s |
| numpy, same decoded rows | 4.16 ms | 236 q/s |

The first run measured `search` at 36.46 ms: the sidecar re-read and
re-decoded the whole snapshot per request. The fix was a decoded-snapshot
cache keyed by path, length, and mtime (in mycelium's `srv/rust`), plus
`search_batch`, which decodes once for the batch. Parity with the Python
reader is asserted in the test, not assumed.

## Contract notes

- A snapshot name is relative to the sidecar's `MYCELIUM_SRV_DATA`; the
  sidecar refuses absolute paths, `.`, and `..`.
- `search`/`search_batch` answer exact squared-L2 over the **decoded** vectors
  (the codec is lossy by design), so "exact" means exact on the stored lane.
- Batch is the shape to use: one request, one decode, N queries.
