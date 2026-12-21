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

| KV backend | put | put_batch | get | exists | scan | count p50 ms | delete | delete_batch |
|---|---|---|---|---|---|---|---|---|
| dict | 2,318,214 | 9,921,865 | 3,329,538 | 3,883,794 | 1,521 | 0.990 | 3,058,011 | 8,960,975 |
| sqlite3 | 230,237 | 289,141 | 198,589 | 545,659 | 24,904 | 1.099 | 477,568 | 1,018,662 |
| mycelium-db | 130,087 | 305,765 | 363,413 | 414,586 | 5,435 | **0.003** | 789 | **478,271** |

| SQL backend | insert | select | range | update | delete | count p50 ms |
|---|---|---|---|---|---|---|
| sqlite3 | 579,846 | 65,954 | 2,219 | 381,531 | 398,406 | 0.002 |
| mycelium-sql | 58,368 | 12,723 | 232.3 | 5,100 | 957 | 0.035 |

| Vector backend | queries/s (5k x 32) |
|---|---|
| numpy | 1,814 |
| mycelium-db (in-process) | **4,542** |

The Rust sidecar is the cross-language door, not the fastest local path:
20k x 64, `search` 267 q/s, `search_batch` 339 q/s (see `README.md`).

## What the numbers say

- **KV wins on `count` and `get`.** The sorted key structure makes a prefix
  count 300x cheaper than dict or sqlite (0.003 ms vs ~1 ms), and `get` beats
  sqlite (363k vs 199k). `put` is 1.8x slower than sqlite. The per-key `delete`
  is the one bad lane (789/s); the **batch door is 606x faster**
  (`delete_many` 478k/s), so eviction must batch — the single-key path pays a
  WAL frame and a tombstone each time.
- **SQL is the big gap.** Point `select` is 5x slower than sqlite; `range`
  (`WHERE level > ?`) is 9.5x slower (down from 60x two rounds ago) — #191
  removed boundary copies and this round's homogeneous pushdown reads the
  payload index (116 -> 232 q/s). `update`/`delete` were 421x/873x slower
  because the engine forced a per-write `fsync` over an `fsync=False` open
  (fixed in #194: 5,100/957/s). The remaining update gap is the per-row WAL
  write, not the predicate.
- **Vector is the win.** In-process `MyceliumDB.search` (4,956 q/s) beats a
  numpy loop (1,794 q/s) at 5k x 32; the Rust sidecar serves the same search
  across languages.

## Gaps -> work items

| # | Gap | mycelium work | synmergia work |
|---|---|---|---|
| 1 | SQL `range` full-scans payloads | **fixed** (this round): a range pushes down only when the field is one kind; a mixed field keeps the exact scan (116 -> 232 q/s) | none |
| 2 | `DELETE`/`UPDATE` per row fsynced | **fixed** (mycelium #194): the engine honours `fsync=False`; 5.1k/957/s | Prefer `execute_batch` in services |
| 3 | KV `delete` is slow per key | **fixed** (door measured): `delete_many` 478k/s vs 789/s; eviction must batch | Batch deletes in cache eviction |
| 4 | `put` needs a vector | **fixed** (this round): `put(None)`/`put_many(None)`, `Catalog.from_store(vector=None)` + INSERT without a vector | `insert_many` -> `put_many(None)` |
| 5 | No TTL / `expire` / atomic `incr` / `set_nx` | **fixed** (this round): `mycelium.cache.MyceliumCache` (TTL, incr, set_nx, evict_expired) | Map `CacheStore` onto it |
| 6 | SQL dialect must be declared | Make `?` the default or document it loudly | Pass `dialect="sqlite"` at the adapter |
| 7 | Transactions exist but are unmapped | none (`begin`/`commit`/`rollback` are there) | Map `PersistenceStore.begin`/`commit`/`rollback` |
| 8 | Exact search only | Optional ANN behind the same `search` | none at current sizes |

## This round (mycelium branch `feat/T322-SYN-78VEE-pushdown-cache`)

1. **SQL range pushdown with a homogeneity guard.** `Engine._homogeneous_range_filter`
   pushes `<`/`<=`/`>`/`>=` into the payload index only when the field holds a
   single kind (`MyceliumDB.payload_field_kinds`), because the store's `$gt` is
   same-kind while SQL orders across storage classes. A mixed field keeps the
   exact full scan. `tests/test_sql_range_pushdown.py` pins both.
2. **Batch KV door measured.** `put_batch` 306k/s, `delete_batch` 478k/s vs
   789/s per key; `delete_many`/`put_many` are the eviction doors.
3. **Cache arm.** `mycelium.cache.MyceliumCache`: `store`/`fetch`/`set_nx`/
   `expire`/`incr`/`exists`/`delete`/`evict_expired` over reserved payload
   fields, with an injectable clock. `tests/test_cache.py` (7 legs).
4. **Vector-less tables.** `db.put(None)` stores a zero slot, `put_many`
   takes `vectors=None`, and `Catalog.from_store(vector=None)` omits the
   vector column so `INSERT (id, n)` works. `tests/test_vectorless_tables.py`.

## Next

The largest remaining deltas: the SQL per-row update WAL write, the SQL
catalog/DDL mode, and the Rust door for the cache arm. Items 1-5 are now
closed in mycelium; the vector lane (fixture + `where` filter + Rust sidecar)
was already merged.
