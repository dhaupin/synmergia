# Migration benchmark: synmergia -> mycelium

`bench_migration.py` runs synmergia's persistence and cache workloads against
mycelium's arms and the plain baselines. It is a report, not a gate: the
numbers say where a migration wins today and where it still hurts.

    python3 srv/mycelium/bench_migration.py
    python3 srv/mycelium/bench_migration.py --json > report.json

Workloads: 20k cache keys (50k gets, 2k deletes, 1k scans), 5k account rows
(5k point selects, 500 range selects, 1k updates, 500 deletes), and 5k x 32
vectors (200 queries, k=10).

## Numbers (ops/s unless noted)

| KV backend | put | get | exists | scan | count p50 ms | delete |
|---|---|---|---|---|---|---|
| dict | 1,218,083 | 2,303,792 | 2,704,654 | 1,510 | 0.974 | 3,128,079 |
| sqlite3 | 233,486 | 180,974 | 509,911 | 22,277 | 1.092 | 445,198 |
| mycelium-db | 123,853 | 273,244 | 310,731 | 5,179 | **0.003** | **786** |

| SQL backend | insert | select | range | update | delete | count p50 ms |
|---|---|---|---|---|---|---|
| sqlite3 | 523,728 | 62,885 | 2,096 | 345,203 | 379,720 | 0.002 |
| mycelium-sql | 57,577 | 12,881 | 115.9 | 5,564 | 978 | 0.034 |

| Vector backend | queries/s (5k x 32) |
|---|---|
| numpy | 1,794 |
| mycelium-db (in-process) | **4,956** |

The Rust sidecar is the cross-language door, not the fastest local path:
20k x 64, `search` 267 q/s, `search_batch` 339 q/s (see `README.md`).

## What the numbers say

- **KV wins on `count` and `get`.** The sorted key structure makes a prefix
  count 300x cheaper than dict or sqlite (0.003 ms vs ~1 ms), and `get` beats
  sqlite (273k vs 181k). `put` is 1.9x slower than sqlite, and `delete` is
  **560x** slower (786/s vs 445k) — every delete is a WAL write and a
  tombstone, with no batch door in this path.
- **SQL is the big gap.** Point `select` is 5x slower than sqlite; `range`
  (`WHERE level > ?`) is 20x slower; `update` and `delete` were 421x/873x
  slower because the engine forced a per-write `fsync` over an `fsync=False`
  open (fixed in mycelium #194: update 5,564/s, delete 978/s). The remaining
  range gap is the payload-index pushdown: the engine full-scans instead of
  reading the store's index (`build_payload_index`). mycelium #191 already
  lifted `range` from 68 to 116 q/s by reading payloads without boundary copies.
- **Vector is the win.** In-process `MyceliumDB.search` (4,956 q/s) beats a
  numpy loop (1,794 q/s) at 5k x 32; the Rust sidecar serves the same search
  across languages.

## Gaps -> work items

| # | Gap | mycelium work | synmergia work |
|---|---|---|---|
| 1 | SQL `range` full-scans payloads | Wire `payload_candidates` into `Engine` with a mixed-kind homogeneity guard (mycelium lane, open) | none |
| 2 | `DELETE`/`UPDATE` per row fsynced | **fixed** (mycelium #194): the engine honours `fsync=False`; 5.2k/972/s | Prefer `delete_many`/`execute_batch` in services |
| 3 | KV `delete` is 560x slower than sqlite | Batch/tombstone compaction door; measure `delete_many` | Batch deletes in cache eviction |
| 4 | `put` needs a vector | A vector-less table mode (or document a zero-vector convention) | `insert_many` -> `put_many` with a zero vector (interim) |
| 5 | No TTL / `expire` / atomic `incr` / `set_nx` | A cache arm (TTL, counters) over the KV, or a documented adapter | `CacheStore.incr`/`expire`/`set_nx` map |
| 6 | SQL dialect must be declared | Make `?` the default or document it loudly | Pass `dialect="sqlite"` at the adapter |
| 7 | Transactions exist but are unmapped | none (`begin`/`commit`/`rollback` are there) | Map `PersistenceStore.begin`/`commit`/`rollback` |
| 8 | Exact search only | Optional ANN behind the same `search` | none at current sizes |

## Next

Items 1-3 are the SQL/KV wins with the largest measured deltas; item 5 is the
one that blocks a real `CacheStore` migration. The vector lane (fixture +
`where` filter + Rust sidecar) is already merged in mycelium.
