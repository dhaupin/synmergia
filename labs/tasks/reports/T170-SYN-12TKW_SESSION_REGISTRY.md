# T170-SYN-12TKW -- EXPERIENCES: give `sessions` a consumer (the reconnect registry)

**Lane:** SYN (Experiences) · **Branch:** `experiences/T170-SYN-12TKW-session-registry`
**Date:** 2026-12-31 · **Row:** `labs/tasks/SYN.md`

## The ask

`sessions` was the last name in `BackendFactory.DURABLE_STORES` with no
consumer: `test_durable_stores` pinned it in `UNCONSUMED_DURABLE_PIN`, and the
manifest already claimed `LoginService` -- a promise with nothing behind it.
The session itself lived in the CACHE as `{account, epoch}`: a reconnect knew
WHO held a token and nothing else. No character, no shard, no zone, no
timestamp, and nothing a client could resume from.

Name it, write it through a `_store()` door, give it a `DURABLE_STORES` entry
(already there), and write down one expiry rule with a test that proves a stale
row is refused or swept.

## What shipped

**The row** (`session:<token>`) in the named `"sessions"` store:

| field | meaning |
|---|---|
| `token` | the credential the client presents to resume |
| `account` | who holds the session |
| `character` | the body that entered the world (`""` until one does) |
| `shard` | read from `ShardManager.shard_id` (never guessed) |
| `zone` | the place the body stands in |
| `minted_at`, `last_seen` | when it was minted, when it was last seen |
| `epoch` | the invalidate-all generation it was minted in |

**One door.** `LoginService._store()` returns `DictStore.new(STORE_NAME)` with
`STORE_NAME = "sessions"`, so the name in `DURABLE_STORES` is the name the rows
are written under. The accounts book was renamed `_accounts` so the door could
take the `_store()` name every other owning service uses.

**Where the "where" comes from.** `mark_presence(character_id, zone_id)` is
stamped by ONE caller, `ZoneManager.player_entered_zone` (connected deferred
with a `has_signal` guard, because ZoneManager is a later autoload). The world
tells the session where the body is; the session never reaches into the world.

## The expiry rule (one rule, two bounds)

- **Idle window.** A row is live while `now - last_seen <= SESSION_TTL_SEC`
  (24 h). `validate_session` is the HEARTBEAT: a successful resume refreshes
  `last_seen`, so a client that keeps coming back keeps its session.
- **Sweep.** `sweep_expired()` deletes what the rule refuses. It runs at boot
  (a row that outlived its window is a leak) and on every mint, where it also
  enforces `MAX_SESSION_ROWS` (512) by dropping the OLDEST rows first -- the
  registry is bounded by construction even if nobody ever logs out.
- **Revoke.** `invalidate_all_tokens` bumps the epoch AND erases every row: the
  store can be scanned, so a retired row no longer lingers until its TTL (the
  old cache body could not scan and said so in a comment).

## Tests

- **`test_session_registry`** (new, filed in `[net]`): the row shape in the
  named store and NOT in `"default"`; the heartbeat moving `last_seen`; an idle
  row refused AND deleted; the sweep keeping live rows; the cap dropping the
  oldest first; presence stamping character/zone; invalidate-all erasing every
  row. **Fails-first proven:** with `_row_expired` forced to `false`, the idle
  leg reds (`validate_session accepted a row past the idle window`).
- **`test_login_session_tokens`** now reads the named store instead of the
  cache; its 1 s cache-TTL leg became an idle-row leg (the real rule now).
- **`test_durable_stores`**: `UNCONSUMED_DURABLE_PIN` is EMPTY, `sessions`
  joined `NAMED_SERVICES` + `STORE_PREFIX` (a future unnamed write of
  `session:*` reds), and the phantom manifest ratchet tightened 51 -> 50.

Runs: `smoke` + `net` + `economy` = **136 passed, 0 failed**; `--lint-sets` OK.

## Not this round's

- The epoch counter stays in the cache on purpose: it is a cross-shard counter,
  not a row, and the cache is where every process reads it.
- A server-side session AUTHORITY still waits on `STORAGE_BACKEND=postgres`,
  like the authority rows from #524: this store is a player-owned reconnect
  record, and the client is its owner.
- `AGENTS.md`'s durable-store section had a split bullet (the
  "a durable name must have a CONSUMER, and no" sentence continued inside the
  next bullet); the move is folded into this round's note.
