# mycelium-bridge -- the pg-bridge wire, answered by mycelium

`pg-bridge` is the sidecar that turns the game's HTTP persistence calls into SQL.
It ships two engines behind ONE wire (`/query`, `/execute`, `/tx/*`,
`/insert_many`, `/batch`, `/health`): SQLite for dev, Postgres for prod. This
sidecar adds a third: **mycelium's SQL arm**.

Nothing in the game changes. `game/adapters/persistence/postgres_store.gd` speaks
the wire; `main.py` hands `MyceliumBackend` to pg-bridge's own `make_handler`, so
both sidecars answer the same protocol from the same code.

```bash
MYCELIUM_SRC=/path/to/mycelium \
MYCELIUM_DATA=/var/lib/synmyc \
MYCELIUM_BRIDGE_PORT=3790 \
python3 srv/mycelium-bridge/main.py

# then, for the game:
STORAGE_BACKEND=postgres PG_BRIDGE_URL=http://127.0.0.1:3790
```

`MYCELIUM_FSYNC=1` fsyncs every WAL append. `MYCELIUM_FLUSH=commit` writes a
snapshot per commit (see "What the bench found" -- it is off by default).

## What the game actually asks for

The persistence arm is a **key -> JSON** store over SQL, not a relational
schema: `PostgresStore` maps every store name onto one table.

```sql
CREATE TABLE IF NOT EXISTS kv (
    key VARCHAR(255) PRIMARY KEY, value TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
INSERT INTO kv (key, value) VALUES ($1, $2)
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SELECT key, value FROM kv WHERE key IN ($1, ...);
DELETE FROM kv WHERE key IN ($1, ...);
```

plus `shard_snapshots` (one row per shard, a state tree) and
`schema_migrations`. The typed tables in `game/adapters/migrations/`
(`accounts`, `characters`, `inventories`) are the locked P0 schema; no GDScript
issues SQL against them yet.

## Two divergences, both deliberate

- **A table needs a single-column PRIMARY KEY.** mycelium's SQL arm keys every
  table onto a store, so a keyless `CREATE TABLE` has nowhere to put its
  identity, and a composite key has no single store key. SQLite invents a
  `rowid`; the bridge refuses both shapes by name instead. Every table in
  `game/adapters/migrations/` declares a single-column key.
- **No `%`-escaping.** pg-bridge's Postgres backend escapes `%` for psycopg;
  mycelium takes parameters structurally, so there is nothing to escape.

## What the bench found

`bench_bridge.py` drives both sidecars over the same HTTP wire with the
statement mix above (`labs/data/mycelium_bridge_bench.json`, 2,000 rows, median
of 3). Against pg-bridge's **in-memory SQLite**:

| leg | pg-bridge sqlite | mycelium-bridge | ratio |
|---|---|---|---|
| upsert (single `/execute`) | 1,568/s | 1,166/s | 0.74 |
| batch of 200 upserts | 121,831/s | 17,309/s | 0.14 |
| get_many (20 keys) | 28,363/s | 21,903/s | 0.80 |
| delete_many (20 keys) | 30,337/s | 16,556/s | 0.58 |
| insert_many (500 rows) | 230,560/s | 29,051/s | 0.13 |
| snapshot (124 KB state tree) | 647/s | 421/s | 0.59 |

So: **functionally a drop-in, not yet a performance win through the SQL arm.**
The gap is the executor's per-statement path (parse, payload index, WAL encode),
not the wire and not the store -- mycelium's *native* KV arm is two orders of
magnitude faster than this. Two costs were the bridge's own and are fixed:

- a snapshot (`db.flush()`, a whole-store write) on every commit cost the batch
  leg **1.4x** for no durability gain -- a commit already appended to the WAL;
- a second, uncached `parse()` per statement (57 us of a 120 us batched
  statement) cost another **2.3x** -- the engine keeps its own parse cache, the
  router did not. Together the two bridge-side costs were 3.2x on that leg.

The fair production comparison is against Postgres, not in-memory SQLite; that
needs a Postgres in the loop, which this sandbox does not have.

**And the wire itself is the floor, not the engine.** In-process a 20-key
IN-select is 0.133 ms; over this HTTP door the same query is ~0.9 ms, so ~0.75 ms
of every single-statement call is the request/response hop, in BOTH sidecars.
That is why the batch door is 16x the single-statement door: batching amortises
the hop. Two conclusions follow, and neither is "make the engine faster":
a caller that sends one statement per call pays the hop regardless of engine,
and the biggest single win available to the game is to use `/batch` (which
`DictStore.set_many` already does) or a pipelined door for the rest.

A fourth cost was the SQL arm's own: two static AST walks ran on every SELECT
(38% of that 0.133 ms IN-select). `Engine._select_shape` now memoises them
(mycelium PR #217); `get_many` went 0.71 -> 0.80 of SQLite on the back of it.

## Tests

```bash
MYCELIUM_SRC=/path/to/mycelium python3 -m pytest srv/mycelium-bridge -q
```

`test_mycelium_bridge.py` runs pg-bridge's own handler over `MyceliumBackend`
and walks the wire legs the SQLite backend already passes, plus the consumer's
own statements, a transaction across two tables, a restart that must keep its
data, and the keyless refusal. `.github/workflows/sidecars-ci.yml` runs both
sidecar suites.

## The Rust lanes are opt-in, and a built extension is not installed by default

`mycelium` uses its PyO3 extension only when `mycelium_core` is importable, so a
bridge started from a plain checkout runs the pure-Python codec, scan, and WAL
encoder. To turn the lanes on for this sidecar:

```bash
cd /path/to/mycelium
cargo build --release --features python
mkdir -p /path/to/mycelium_native
cp target/release/libmycelium_core.so /path/to/mycelium_native/mycelium_core.so
PYTHONPATH=/path/to/mycelium_native MYCELIUM_NATIVE=auto python srv/mycelium-bridge/main.py
```

`MYCELIUM_NATIVE` accepts `auto` (use it when it imports), `off`, `on` (raise
when missing) and `shadow` (run both and raise on any byte or float drift), and
it covers the codec, the squared-L2 scan, and the WAL row assembler. What each
lane buys, measured on this host:

| lane | what it owns | receipt |
| --- | --- | --- |
| WAL row assembler | key prefixes, the float32 copy, the frame header + CRC32 of `put`/`put_many` | `encode_record` 5,000 rows at 32D 27.2 -> 7.8 ms (3.5x); `MyceliumDB.put_many` 43.4 -> 22.7 ms (1.9x); a 5,000-row `INSERT ... VALUES (...),(...)` over this bridge's HTTP door 172.5 -> 157.4 ms (1.10x, because the SQL path's parse, payload clone and index work is the rest of that bill) |

The payload JSON stays Python's on purpose: one `json.dumps` of the whole batch
is cut back into per-row slices by the native side, so the stored payload bytes
are identical to the pure-Python encoder's rather than a second implementation
of CPython's escaping and float repr. `tests/test_wal_native.py` in mycelium
pins the byte equality.
