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
| dict | 2,058,621 | 11,281,207 | 3,066,617 | 3,925,827 | 1,615 | 0.985 | 3,088,278 | 11,937,448 |
| sqlite3 | 233,096 | 277,171 | 189,513 | 524,373 | 21,924 | 1.104 | 485,570 | 1,014,744 |
| mycelium-db | 133,166 | 306,448 | 377,699 | 432,186 | 5,294 | **0.003** | 799 | **490,000** |

| SQL backend | insert | select | range | update | bulk_update | delete | count p50 ms |
|---|---|---|---|---|---|---|---|
| sqlite3 | 557,402 | 64,783 | 2,252 | 347,321 | 2,271 | 392,154 | 0.002 |
| mycelium-sql | 59,144 | 12,465 | 232.4 | 5,385 | 8.2 | 930 | 0.034 |

| Vector backend | queries/s (5k x 32) |
|---|---|
| numpy | 1,810 |
| mycelium-db (in-process) | **5,099** |
| ann-ivf nprobe=8 | **6,917** (recall@10 0.691 on random data) |

The Rust sidecar is the cross-language door, not the fastest local path:
20k x 64, `search` 316 q/s, `search_batch` 396 q/s (see `README.md`).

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
| 8 | Exact search only | **fixed** (this round): `mycelium.ann.IvfIndex`; recall@10 1.000 at 2.2x exact on clustered data, 0.691 at 1.4x on random | none |
| 9 | Multi-row `UPDATE` pays per-row Python | A changed-fields-only index apply landed: 8.2 -> **10.0 statements/s**, and the payload index left the profile's top costs (WAL encode and per-row predicate/SET evaluation lead). Next lever: a fast path for `SET col = literal WHERE simple_pred` | Batch service writes where the statement is small |

## World-state lane (PRD_GAMES)

The PRD's ledger half is in mycelium (T069): `mycelium/world.py` implements the
G1-G5 slice on the existing store.

- **G1 ledger**: `World.create/open`, `record_tick` (one `write_batch` frame
  per tick: the tick record, its action records and the head), `verify` (gap /
  chain / hash / head, naming the first bad tick) and `replay(handler)` (naming
  the first divergence). A 1,000-tick ledger with two actions per tick commits
  at **16,392 ticks/s** (0.06 ms per tick) and verifies in **10 ms**; the
  10/20 Hz budget is 50 ms per tick, so the ledger is not the bottleneck.
- **G2 schema**: `schemas/world.schema.json` validates the world, tick and
  action records; the test refuses a missing hash, a bad digest, a negative
  tick and a wrong schema const.
- **G3 idempotency** by identity, not seq: `world:<id>:idem:<key>` lands in the
  tick's own frame, so a re-sent action is counted in `duplicates` and dropped;
  two different keys apply twice.
- **G4 presence leases** fold with `compare_and_set` (three attempts), and
  `presence(now)` splits live/expired.
- **G5 checkpoints** export a compact store to MYCS, write a manifest, and
  `restore` verifies the same chain; retention keeps the newest N.
- **G8 C ABI**: `capi/` is a `cdylib` over the Rust snapshot runtime --
  `myc_open`, `myc_stats`, `myc_search`, `myc_verify`, `myc_close`,
  `myc_free`, `myc_last_error` -- with `include/myc.h` and a ctypes smoke test
  that matches Rust top-k against the Python `db.search`. The write symbols
  (`myc_tick`, `myc_put_many`) name the boundary: the authoritative Python
  store answers, not a second writer.

G6 (demo) and G7/G10 (receipts) remain; the engine demo now has its door.

## This round (mycelium #195 and #198, T322/T069)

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
5. **ANN.** `mycelium.ann.IvfIndex` (numpy k-means + inverted file, no new
   dependency). Clustered 5k x 64: recall@10 **1.000 at 2.2x exact**
   (nprobe=2), 3.7x at 0.63 recall (nprobe=1); random data needs nprobe=32
   (half the lists) for 0.91 and is slower than exact at 5k rows.
   `tests/test_ann.py`.
6. **DDL persists.** `CREATE TABLE` already writes the catalog's
   `schema.json`; a reopen reloads the empty table and inserts into it. The
   gap was stale; `tests/test_sql_ddl.py` is the receipt.
7. **`get` vs `try_get`.** `get` stays strict (`KeyError`, the door HTTP 404,
   the CLI and the FK checks map), `try_get` is the soft door (`None`) the
   cache arm uses. Changing `get` to return None broke 17 protocol tests on
   the baseline run, so the split is the honest contract. `tests/test_get_contract.py`.

## Next

The largest remaining deltas: the multi-row update's per-row payload-index
work (item 9), the SQL dialect default (item 6), and the Rust door for the
cache arm — which is the game lane's C ABI (`PRD_GAMES.md` G8), not a new
sidecar. Items 1-5 and 8 are closed in mycelium; the vector lane (fixture +
`where` filter + Rust sidecar) was already merged.

## G11 - the save/restore slice (`world.py`)

A save is a checkpoint over the world ledger, and a restore is a door with two
modes:

- **Read-only** (`WorldLedger.load(path)`) opens the checkpoint through
  `World.restore` (the MYCS archive), which is what a re-verify or a replay
  needs. `verify()` walks the chain; `replay(handler)` re-runs the game handler
  and reports `first_divergence` when a hash stops matching.
- **Continuing** (`WorldLedger.load(path, working_path=...)`) copies the
  archive into a local store and opens it writable, so the ledger ticks on
  from its head. A MYCS checkpoint is immutable; continuing means materializing
  a working copy, which is the same law as any archive.

`PYTHONPATH=../mycelium python3 srv/mycelium/test_world_save.py` covers a
120-tick save/restore round trip, a restore that continues the ledger, and a
tampered checkpoint being refused. The state shape is a player's real one
(position, gold, inventory), and the handler is the same one the replay uses,
so "the save restores" and "the save replays" are the same proof.
