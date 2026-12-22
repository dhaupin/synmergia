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

Refreshed 2026-12-21 against mycelium `c5560be` (the changed-fields delta
door), same harness and default sizes. Numbers are one run on a shared
sandbox, so treat single digits as noise; the mycelium rows are the ones that
moved.

| KV backend | put | put_batch | get | exists | scan | count p50 ms | delete | delete_batch |
|---|---|---|---|---|---|---|---|---|
| dict | 2,332,786 | 10,644,866 | 3,032,665 | 3,524,296 | 1,605 | 1.479 | 2,087,356 | 7,687,016 |
| sqlite3 | 164,343 | 293,444 | 215,153 | 472,775 | 25,585 | 1.131 | 497,213 | 1,036,312 |
| mycelium-db | 129,279 | 318,608 | 359,651 | 382,081 | 5,026 | **0.003** | 782 | **475,102** |

| SQL backend | insert | select | range | update | bulk_update | delete | count p50 ms |
|---|---|---|---|---|---|---|---|
| sqlite3 | 573,378 | 67,371 | 2,165 | 381,452 | 2,286 | 399,901 | 0.002 |
| mycelium-sql | 57,629 | 12,812 | 315.9 | 5,441 | 11.5 | 920 | 0.033 |

| Vector backend | queries/s (5k x 32) |
|---|---|
| numpy | 1,828 |
| mycelium-db (in-process) | **4,441** |
| ann-ivf nprobe=8 | **7,133** (recall@10 0.691 on random data) |

The Rust sidecar is the cross-language door, not the fastest local path:
20k x 64, `search` 316 q/s, `search_batch` 396 q/s (see `README.md`).

## What the numbers say

- **KV wins on `count` and `get`.** The sorted key structure makes a prefix
  count ~400x cheaper than dict or sqlite (0.003 ms vs ~1.2 ms), and `get`
  beats sqlite (360k vs 215k). `put` is 1.3x slower than sqlite. The per-key
  `delete` is the one bad lane (782/s); the **batch door is 608x faster**
  (`delete_many` 475k/s), so eviction must batch — the single-key path pays a
  WAL frame and a tombstone each time.
- **SQL is the big gap.** Point `select` is 5.3x slower than sqlite; `range`
  (`WHERE level > ?`) is 6.9x slower (down from 60x three rounds ago) — #191
  removed boundary copies and the homogeneous pushdown reads the payload index
  (116 -> 316 q/s). `update`/`delete` were 421x/873x slower because the engine
  forced a per-write `fsync` over an `fsync=False` open (fixed in #194);
  `bulk_update` is 199x slower and every remaining term is Python per row: the
  WAL frame encode (~29% of the statement), the SET/WHERE evaluation (~15%)
  and the payload-index apply (~11% after the delta door). The predicate is
  not the cost.
- **Vector is the win.** In-process `MyceliumDB.search` (4,441 q/s) beats a
  numpy loop (1,828 q/s) at 5k x 32; the Rust sidecar serves the same search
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
| 9 | Multi-row `UPDATE` pays per-row Python | Two index lanes landed: a changed-fields apply (8.2 -> 10.0 statements/s) and the delta door, where the executor tells the index which columns it assigned (mycelium #213; paired A/B on this harness 11.1 -> 11.5). The index is no longer the top term: the WAL frame encode (~35 ms per 5,000-row frame) leads. Next lever: encode the frame once in the Rust lane, or store the batch's arrays once instead of a dict per row | Batch service writes where the statement is small |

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

G6, G7, G9, G10 and G11 are merged: the replay test, the 1,000-tick receipt,
the Godot 4.7.2 range-read demo, the Unity/Unreal recipes (`docs/ENGINES.md` in
mycelium) and this repo's save/restore slice.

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

The largest remaining delta is the multi-row update's Python per-row cost
(item 9). The payload index is no longer it: after mycelium #213 the WAL frame
encode leads (~35 ms of a 122 ms 5,000-row statement), then the SET/WHERE
evaluation. The two honest structural answers are (a) one encode of the batch's
arrays instead of a dict per row, which changes the WAL record shape and needs
its own replay and portable round-trip tests, or (b) the Rust lane doing the
encode behind the C ABI. After that: the SQL dialect default (item 6). Items
1-5 and 8 are closed in mycelium; the vector lane (fixture + `where` filter +
Rust sidecar) was already merged.

## Refresh (2026-12-21, mycelium #213)

The tables above were re-measured with the changed-fields delta door merged
(mycelium `c5560be`). The paired A/B on this harness, same box, same seed:
`bulk_update` **11.1 -> 11.5** statements/s, `update` 5,428 -> 5,441, and
`insert` 50,838 -> 57,629 (noise: the insert path never touches the index),
`select` 13,043 -> 12,812, `range` 315.7 -> 315.9, KV and vector rows unchanged. The 8.2 statements/s recorded at the first
measurement is stale: two index lanes landed in between (the changed-fields
apply and the delta door), and this table is the receipt for both.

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

## Which storage does the game actually use, and can mycelium take it? (2026-12-21)

Asked directly, so answered from the code:

- **Default: memory.** `BackendFactory.boot_defaults` reads `STORAGE_BACKEND`
  and falls back to `"memory"`; a named set of stores (`DURABLE_STORES`) is
  backed by `durable_store.gd`, a JSON snapshot on `user://`. That is what the
  web client and a bare native run use.
- **SQLite: the dev shape of the SQL arm, not a backend the game names.**
  `srv/pg-bridge` defaults to `PG_BACKEND=sqlite` and is `:memory:` in tests.
- **Postgres: the mesh/prod shape.** `docker-compose`'s `mesh` profile sets
  `STORAGE_BACKEND=postgres`, `PG_BACKEND=postgres`, `CACHE_BACKEND=redis`.
  The game never talks to Postgres directly -- it speaks HTTP to `pg-bridge`.
- **Redis** is the cache arm (`redis-bridge`), separate from this lane.

So the question "postgres or sqlite" is really "which engine sits behind
`pg-bridge`", and the game's SQL traffic is **key -> JSON over one table**
(`kv`), plus `shard_snapshots` and `schema_migrations`. The typed tables in
`game/adapters/migrations/` are the locked P0 schema and no GDScript queries
them yet.

**Can mycelium replace that arm?** Functionally, yes -- `srv/mycelium-bridge`
answers pg-bridge's exact wire over mycelium's SQL arm, and
`test_mycelium_bridge.py` (17 legs) walks the same contract the SQLite backend
passes, including the consumer's real DDL and statements, a transaction across
two tables, and a restart that keeps its data. That needed one engine fix: the
parser refused `DEFAULT NOW()` (`only literal DEFAULT values are supported`),
which made `V20260909_001__init_kv.sql` unappliable; a temporal default is now
evaluated per row (mycelium #214, merged as `c251719`).

**Is it faster?** Not yet, through the SQL arm. Against in-memory SQLite the
bridge lands at 0.13-0.80x per leg (`labs/data/mycelium_bridge_bench.json`).
Where the time goes, measured rather than guessed:

- **The HTTP hop is the floor, in both sidecars.** A 20-key IN-select is
  0.133 ms in-process and ~0.9 ms over the door, so ~0.75 ms of every
  single-statement call is request/response. That is why `/batch` is 16x the
  single-statement door, and why a caller sending one statement per call pays
  the hop whatever the engine is. The consumer's `DictStore.set_many` already
  batches; the rest does not.
- **The SELECT planner walked its AST twice per statement** (38% of that
  0.133 ms). `Engine._select_shape` memoises both walks per statement and table
  (mycelium PR #217), which took `get_many` from 0.71 to 0.80 of SQLite.
- **Writes are the store, not the SQL arm**: an upsert of an existing key is
  144 us against a bare `db.put` of 101 us, and the remaining write cost is the
  WAL frame encode per row -- the same item this file's gap 9 already names,
  and the Rust lane is its answer.

So the honest paths, in order: batch (already possible), memoise/streamline the
SQL arm's per-statement planning (done for SELECT), and move the row encode to
the Rust lane. See `srv/mycelium-bridge/README.md` for the table and the four
costs already fixed.
