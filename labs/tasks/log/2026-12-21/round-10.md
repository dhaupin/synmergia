# Session 2026-12-21 (mycelium lane) - the storage question, answered and bridged

Task key: `T069-SYN-96MXM`. Lane: PRD_GAMES (G-series), synmergia <-> mycelium.

**Which storage does synmergia use?** Answered from the code, not memory:
`STORAGE_BACKEND` defaults to `memory` (+ `durable_store.gd`, a JSON snapshot on
`user://`); `srv/pg-bridge` defaults to `PG_BACKEND=sqlite` (`:memory:` in
tests); the docker `mesh` profile sets `STORAGE_BACKEND=postgres`,
`PG_BACKEND=postgres`. The game never talks to Postgres -- it speaks HTTP to
pg-bridge, and its SQL traffic is **key -> JSON over one `kv` table** plus
`shard_snapshots` and `schema_migrations`. The typed P0 tables in
`game/adapters/migrations/` are locked schema with no GDScript reader yet.

**Can mycelium take that arm?** Yes, functionally -- and one engine gap had to
go first: the parser refused `DEFAULT NOW()`, which made the consumer's own
`V20260909_001__init_kv.sql` unappliable (mycelium #214, temporal defaults
evaluated per row).

Landed on `cairn`:

- `srv/mycelium-bridge/` -- the pg-bridge wire answered by mycelium's SQL arm.
  `main.py` hands `MyceliumBackend` to pg-bridge's own `make_handler`, so the
  protocol has ONE implementation and `postgres_store.gd` is untouched.
  `test_mycelium_bridge.py` runs 17 legs: the SQLite backend's wire contract,
  the consumer's real statements, a transaction across two tables, a restart
  that keeps its data, and the one deliberate divergence (a keyless
  `CREATE TABLE` is refused by name -- mycelium keys every table).
- `srv/mycelium-bridge/bench_bridge.py` -- same wire, both engines, the real
  statement mix. Receipt: `labs/data/mycelium_bridge_bench.json`.
- `.github/workflows/sidecars-ci.yml` -- nothing ran the sidecar suites before;
  both run now, mycelium checked out from `dhaupin/mycelium`.

**The number, stated plainly:** mycelium is a functional drop-in and is NOT yet
a performance win through the SQL arm -- 0.16-0.73x against pg-bridge's
in-memory SQLite on every leg. The gap is the executor's per-statement path,
not the wire and not the store. Two bridge-side costs were mine and are fixed
(a snapshot per commit: 1.4x; a second uncached parse per statement: 2.3x).
Next levers, in order: teach the SQL arm the two hot shapes (upsert-by-key,
IN-select) instead of the generic executor; or route the consumer's KV surface
onto mycelium's KV door directly, which `srv/mycelium/client.py` already does
for world saves.
