# T167-SYN-12TKW -- the admin and money stores, and the audit trail they need

**Task key:** T167-SYN-12TKW
**Lane:** SYN (Experiences)
**Base:** `cairn`
**Task number:** allocated as `T167` because `scripts/task_ids.py next`
returned `T166` twice while its GitHub scan answered 401/partial (a collision
with `T166-SYN-9WZCJ`, caught by the gate); `T167` is the next number free
against the live PR list.
**Previous round:** `T0G0F9-SYN-GKV0M_UNNAMED_STORES.md` left eleven admin/money
files unnamed "on purpose, because naming them means deciding what a client is
allowed to persist". This is that decision, written down and machine-checked.

## The law this round settles

`DURABLE_STORES` does not mean "important". It means **"snapshot to `user://`"**,
and `user://` is a file the player owns: in the browser it is IndexedDB, on
desktop it is a JSON file under the user dir, and a `--script` run shares one
sandbox across invocations. So the question is never "is this row valuable" but:

> **Who is allowed to write this row?**

Two classes follow, and only one of them may be named durable:

| class | the client is | naming it durable | examples |
|---|---|---|---|
| **player-owned record** -- what the player already did | the owner | **correct**: the row must survive the process, and the client is its author anyway | a bag, a quest counter, an open checkout, a completed trade, a guild's land claim |
| **authority row** -- what the player MAY do, or money arbitrated by a third party | not the owner | **wrong**: it puts the decision in the player's own file, where erasing a ban is editing JSON | a role, a ban, a trust score, an embargo, the provider's order book |

The second class needs a backend the client cannot write (`STORAGE_BACKEND=postgres`).
Until it has one it stays in memory, and **staying in memory is honest**: an
unenforceable ban is visibly unenforceable, while a durable one is a false
receipt that a cheater deletes.

## The number

| | files | sites |
|---|---|---|
| before this round | 34 | 93 |
| converted here | 3 | 8 |
| **remaining (ratchet pin)** | **31** | **85** |

`test_durable_stores` leg F pins the file count at 31; it may only fall.
`PHANTOM_MANIFEST_MAX` is untouched at 51: the two new manifest keys
(`premium_orders`, `territories`) have their consumer on the same commit, so
the phantom count did not move. `trade_history` was already a manifest key with
`TradeService` named as a consumer -- the name existed, the wiring did not.

## Converted (3 files / 8 sites)

Each declares `STORE_NAME`, reaches its rows through ONE `_store()` door, and is
listed in `DURABLE_STORES` + `STORE_MANIFEST`.

| store | service | key prefix | why it is the player's row |
|---|---|---|---|
| `premium_orders` | `premium_shop_service.gd` | `premium:order:` | an OPEN CHECKOUT. The row records what was quoted; the grant is decided by the provider on poll (`poll_purchase` refuses an id its own book does not know), never by the row. |
| `trade_history` | `trade_service.gd` | `trade:history:` | the completed-trade history, written by `_log_trade` for both parties. The manifest already said `TradeService, VendorService`; every write still went through `"default"`. |
| `territories` | `territory_service.gd` | `territory:state:` | the guild/faction overlay (controller, claimants, active war) applied on top of authored data -- the same trust class as the guild bank, which already rides the durable `guilds` book. |

**The defect the naming found (premium).** The service's own comment claimed a
"REBOOT LAW: open orders ride the DictStore KV door ... a checkout mid-flight
survives the process". It could not: `DictStore.new()` is the unnamed
`"default"` store, which `BackendFactory` registers with PLAIN memory. The
comment is now true, and it names its dependency: the PROVIDER's book must
survive too, or the next poll closes the order as cancelled instead of paying
it out. That is a backend question for the processor, not for this store.

## Left unnamed, on purpose (10 files / 36 sites)

Pinned in `test_durable_stores.AUTHORITY_UNNAMED` with the reason, so a future
rename without a decision reds leg G instead of quietly shipping a
player-writable authority. Each row also says its **audit path**.

| file | sites | why it stays in memory | audit path |
|---|---|---|---|
| `ward_gate_service` | 4 | role 0 and the Skywarden token live in `data/gates` (fail-closed); the runtime embargo ledger is breach response, and a `user://` copy is a file the cheater owns | `GameLog.warn` + the admin notification, both already emitted at embargo/lift |
| `permission_manager` | 2 | RBAC buckets decide who may run admin commands; a client-writable audit of who did is a forgery | `GameLog` (`user://logs/game.log`) |
| `security_service` | 2 | bans, mutes and restrictions ARE the decision | `GameLog`; needs a server-side backend |
| `anticheat_service` | 4 | suspicion scores and ban records are the decision input | `GameLog`; needs a server-side backend |
| `app_firewall` | 3 | firewall bans: the client cannot own the row that refuses it | `GameLog` |
| `auto_response_service` | 2 | exploit counters that TRIGGER moderation; a resettable counter never fires | `GameLog` |
| `fairness_service` | 4 | trust/action/session rows feed authorization (who is throttled, who is reviewed) | `GameLog` |
| `webhook_payment_provider` | 2 | the PROVIDER's own order book; the processor is the third-party authority, and paying out of a client copy is paying out of the client | the processor's dashboard |
| `market_service` | 2 | a DERIVED market snapshot (a cache) | none needed |
| `account_rollup` | 2 | per-account rollups, recomputable from the characters they summarise | none needed |

## Who may write a converted row

- `premium_orders` -- `PremiumShopService` only, through `begin_purchase` /
  `poll_purchase` / `cancel_purchase`. A row that appears without one of those
  doors is forged; it still cannot pay out unless the PROVIDER reports the
  purchase id complete.
- `trade_history` -- `TradeService._log_trade`, which runs on a completed trade
  after both sides confirmed. It is a display/audit record: nothing in the trade
  path reads it back to decide whether a trade may happen.
- `territories` -- `TerritoryService.claim` / `contest` / `resolve` (the caller
  owns the permission check, per the service's own contract) and the operator
  door `clear_persisted`.

## The receipt

`game/tests/test_owned_rows_restart.gd` leg F runs the real two-process receipt
from `game/tests/durable_restart.gd`: the engine runs AGAIN with
`SYN_DURABLE=1` and a per-run `SYN_SNAPSHOT_ROOT`. Process 1 writes one row of
each store through the service's OWN door; process 2 is a different process that
reads each back through the service's own LOAD door.

- `premium` -- process 1 opens an order (240 sigils quoted), process 2 hydrates
  and reads the quoted figure back.
- `trade` -- process 1 logs a completed trade, process 2 loads and reads the
  partner back.
- `territory` -- process 1 registers the authored row and CLAIMS it for a guild,
  process 2 registers the authored row (controller NONE) and lets
  `_load_runtime_state()` re-apply the saved overlay, then reads the holder back.

**Fails-first, proven twice on the branch.** Reverting
`premium_shop_service._store()` to `DictStore.new()` reds three legs (the
declaration pair and the cross-process read). Reverting
`territory_service._store()` reds the same shape for its own row. Both restored.

## For dhaupin -- policy, not code

1. **The ten authority rows need a backend, and that is a deployment decision.**
   `STORAGE_BACKEND=postgres` is the door; until the server owns them, a ban or
   an admin role is advisory on a client that can edit its own `user://`. Nothing
   in this round changes that -- it only stops us from *pretending* otherwise.
2. **The premium grant trusts the ORDER's quoted figure.** A forged order row
   cannot pay out unless the provider reports the purchase complete (the manual
   provider refuses unknown ids), but once it does, `_grant_sigils` credits the
   figure the row carries. That is deliberate (the buyer paid a quoted price),
   and it means the provider must be the authority for the amount too. Worth a
   sentence in the processor contract before a real processor ships.
3. **`sessions` is still the one durable name with no consumer** (the
   `UNCONSUMED_DURABLE_PIN`). It is a legacy door; retiring it is a one-line
   change to `DURABLE_STORES` and the pin, but it is a different lane's name.

## Gates run

- `test_durable_stores` -- 29 passed, 0 failed (legs A-G; ratchet 31 files,
  phantom ceiling 51, 10 authority pins)
- `test_owned_rows_restart` -- 110 passed, 0 failed (15 rows across real
  processes, 3 of them new)
- `test_territories` / territory and premium suites, the `durable` set, `smoke`
