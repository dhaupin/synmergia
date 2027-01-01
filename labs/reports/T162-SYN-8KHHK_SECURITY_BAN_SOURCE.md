# T162-SYN-8KHHK -- Security round 2: the ban and anticheat source of truth

Branch `security/T162-SYN-8KHHK-ban-source` into `cairn` (base `50a03576`).
Scope is red-team item #405, the last unaddressed one: a ban must be one
durable row keyed by the account, read at a door no caller can route around,
enforced against live sessions, and refused to a reconnect. Plus the admin
side: a ban is a privileged action and wears the same layered gate as the
ward gates.

## The store decision (and why)

There were **two** ban books, and neither survived a restart:

| book | where | why it failed |
|---|---|---|
| `AppFirewall._permanent_bans` / `_temporary_bans` | `DictStore.new()` -> the **unnamed** `"default"` store | `"default"` is plain memory on the memory backend, so the row died with the process (the same defect `player_titles`, `guilds`, `mail` and `housing` each had before their rounds). |
| `AnticheatService._banned_players` + its own KV rows | `DictStore` via `set_kv` / `set_batch` | A second book: a ban issued by anticheat and a ban read at the door could disagree. Its bulk write used `set_batch`, which **erases** anything that is not a non-empty Dictionary. |

**Decision: `AppFirewall` is the store, riding the NAMED `"bans"` store**, now
listed in `BackendFactory.DURABLE_STORES`. `STORE_MANIFEST` already named
`"bans": "SecurityService"`; there was simply no store behind it.

Why this one and not the other:

1. **It is the one the door already reads.** `NetworkManager`'s firewall is
   `AppFirewall`; keeping the store where the reader is means one wiring, not
   a bridge.
2. **It already has the write discipline** (`set_value` / `erase` per row,
   a single `_persist_ban`), so making it durable is a store NAME, not a
   rewrite.
3. **Anticheat's copy was the one with a wrong writer** (`set_batch`), and its
   only extra field was a `Time.get_ticks_msec()` stamp -- a monotonic clock,
   meaningless across a restart, which is itself evidence the row was never
   meant to survive one.

`AnticheatService._banned_players`, `_persist_ban`, and the ban branch of its
`_load_state` / `persist_all` are **deleted**, not left dormant:
`is_banned` / `ban_player` / `unban_player` delegate to the ledger and keep
emitting the service's signals, so subscribers see no change while the second
book stops existing.

### One row per ACCOUNT

`AppFirewall.ban_key(id)` resolves a character to its account through
`AccountService.get_account_by_character` and returns the account id; when the
lookup fails (script mode, an unknown id, a ban written before the account
existed) the key is the id itself, so **a ban never evaporates because a lookup
failed**. Every read and write goes through that one function, which means a
sibling character cannot walk past a ban its sibling earned, and `lift_ban` on
any character frees the whole account.

### A row we cannot read is a ban we cannot judge

`_load_bans` used to skip any row that was not a Dictionary -- i.e. it read a
damaged ledger as "no ban" and admitted the player it was meant to hold out.
Such a row is now recorded in `_unreadable_bans` and `is_banned` returns
**true** for it, with `get_ban_info` naming the condition
(`unreadable: true`). This is a deliberate availability trade: a corrupt row
denies that account until an admin lifts it. Denying is recoverable; admitting
a banned account is not.

## The door

`NetworkManager.ban_refusal_for(id)` is THE admission question: `""` admits,
anything else is the reason to refuse. It returns a **reason**, not a boolean,
so a caller cannot forget the check or invent its own wording.

It is asked in two places, on purpose:

- `NetworkManager._handle_character_select` -- refuses, tells the peer
  ("You are banned: <reason>"), disconnects.
- `LoginService.on_character_selected` -- the identity door that actually
  associates a peer with a character. A caller that reaches it directly
  cannot skip the ledger; it returns `null` and sets
  `seed_receipt_refusal = "banned: <reason>"`.

**A missing ledger refuses.** A server that cannot read its ban book cannot
judge a ban, and admitting on doubt is the defect this round closes. This is a
deploy risk and it is listed under "what a human should check".

### Sessions

- `enforce_ban(id)` drops **every** live session whose character shares the
  ban key -- the whole account, not just the character that earned it --
  and `NetworkManager.ban_player` calls it and returns the count.
- `sweep_bans()` runs every `BAN_SWEEP_SECONDS` (5 s) over `connected_peers`
  and drops any session the ledger now refuses. That is the cross-process
  half: a ban issued on another shard never calls this process's
  `enforce_ban`, so each shard re-reads the ledger for itself. No broadcast
  channel, no new infrastructure, one in-memory lookup per peer.

## The admin gate

`core/admin/ban_authority.gd` (new) maps the admin rules onto the EXISTING
ladder -- no second rung system:

| role | level rung | may |
|---|---|---|
| admin | `>= ADMIN_LEVEL` (100) | permanent ban, temporary ban, unban |
| gm | `>= MOD_LEVEL` (50) | temporary ban (any duration) |
| guide | `>= VIP_LEVEL` (10) | temporary ban up to `GUIDE_MAX_TEMP_SECONDS` (3600) |
| none | below 10 | nothing |

Every action additionally requires **all** of:

1. the caller plays a **GM-class character** (`CharacterData.is_gm_class`,
   resolved server-side from the account's own record -- never a client
   claim);
2. the caller is **not themselves banned** (a banned GM cannot unban
   themselves, nor anyone else);
3. the target is **not the caller's own account** (a self-unban is refused
   even for an unbanned admin).

`refusal_for(...)` is the pure law (no tree, no autoloads) and `refusal(...)`
resolves the four inputs from the live tree; a missing service resolves to the
refusing value. `/ban` and `/unban` call it, refuse with its reason, log the
denial and audit the refusal.

A receipt found a real bug here: the temp-ban rung was read as GM, so a guide
was refused outright instead of being held to its ceiling. The rung is the
guide rung; **the ceiling is what separates guide from gm**.

## Receipts (`game/tests/test_ban_source.gd`, 13 legs, filed in `[net]`)

| leg | rule it pins |
|---|---|
| 0 | **a real PROCESS boundary**: `DurableRestart` runs the engine twice -- process 1 bans, process 2 refuses -- and a control row written to the UNNAMED store in the same pair is gone (measured: pid 82221 banned, pid 82358 refused) |
| 1 | the row is in the named `"bans"` store and **not** in `"default"`; a freshly booted firewall reads it back |
| 2 | the key is the account: banning `char_ban_one` bans `char_ban_two` |
| 3 | the door refuses the banned account **with the ledger's reason** and admits a bystander account |
| 4 | the identity door refuses by name (`seed_receipt_refusal` starts `banned:`) |
| 5 | a ban drops both live sessions of a two-session account and leaves the bystander's |
| 5b | `NetworkManager.ban_player` records the ban **and** drops the live session (returns 1) |
| 5c | a row written straight into the ledger (as another process writes it) is caught by the sweep |
| 6 | a reconnect after a ban is refused, for the whole account |
| 7 | an unban frees every character and the door admits again |
| 8 | a row that exists but cannot be read refuses entry and names itself |
| 9 | the layered gate: 10 authored cases (class key, rungs, guide ceiling, banned caller, own account, unknown action) |
| 10 | a banned GM cannot unban their own account -- and the refusal is the **ban** leg, not merely the own-account leg |

### Two gates caught this round, and both were right

1. **`test_durable_stores` refused `"bans"` as "declared durable, no
   consumer".** The gate finds a store's writer by scanning for a
   `STORE_NAME ... = "<name>"` const; my const was spelled `BAN_STORE`, so
   the writer existed and the gate could not see it. Renamed to
   `BAN_STORE_NAME` -- the convention, not an entry in the test's pinned
   "unconsumed" list (pinning would have hidden the next real one).
2. **`test_firewall_ban_persist` went red on six legs, correctly.** It was
   written for the old contract (rows in the unnamed `"default"` store), so
   it was pinning the defect. It now reads `DictStore.new("bans")` and gained
   A4: the row must NOT be in the unnamed store.

### Fails first: nine guards, each removed in turn

`scripts/security/fails_first_ban.py` applies one broken guard at a time,
runs the suite, requires it to go red on the named leg, and restores the file
from git. Result (full log kept in the round's session notes):

| guard removed | expected red | observed |
|---|---|---|
| G1 `_ban_store()` -> `DictStore.new()` | leg 1 (and leg 0) | red, names leg 1 |
| G2 `ban_key()` -> `return id` | leg 2 | red, names leg 2 |
| G3 `ban_refusal_for` -> always admit | leg 3 | red, names leg 3 |
| G4 the `LoginService` gate | leg 4 | red, names leg 4 |
| G5 `enforce_ban` call in `ban_player` | leg 5b | red, names leg 5b |
| G6 the unreadable-row mark | leg 8 | red, names leg 8 |
| G7 the GM-class leg | leg 9 | red, names leg 9 |
| G8 the banned-caller leg | leg 10 | red, names leg 10 |
| G9 `sweep_bans` -> `return 0` | leg 5c | red, names leg 5c |

Baseline before each run is green, and the script refuses to grade guards if
it is not.

## Attacker model: what reading all of this code does NOT buy

**Nothing in the ban path depends on a secret.** There is no key, no token, no
unpublished constant: the decision is the *server's own* account record and
its *own* durable row. So state it plainly.

An attacker who reads every line of this repository can still **not**:

- **join as a banned character.** The door asks the server's ledger; the
  client has no vote and no message that sets or clears a row.
- **lift a ban.** `/unban` requires a GM-class character *resolved from the
  account record*, an ADMIN rung, a caller who is not banned, and a target
  that is not the caller's own account. Editing a local `.tres`, a local
  class file, or a client build changes none of those four.
- **forge a staff identity.** The class truth is read from
  `AccountService.get_character(caller_id)` -- server state -- not from the
  command payload. Sending `permission_level: 200` in a message does nothing
  because no ban path reads a level from the wire.
- **make a ban forget itself.** Rows are written by the server's store; the
  only writers are `ban_player`, `temp_ban_player`, `lift_ban` and
  `clear_ban_rows`, none of which is reachable from a client message.
- **evade by reconnecting.** The row is read before every join and the
  account key means a second character inherits it.

What they **can** do, honestly:

- **Learn whether an account is banned** by attempting a join, and read the
  reason we send back. That is inherent to any door and the reason is not a
  secret; hiding it would protect nothing.
- **Deny an account service** if they can corrupt the ledger (see the
  fail-closed rule above). Corrupting the ledger can lock a player out; it
  cannot admit one.
- **Anything the server's own storage allows.** The trust boundary is the
  durable store: whoever can write the `bans` store can ban or unban. That is
  the operator's boundary, not the client's.

## Pre-existing `cairn` reds (not this round)

`test_room_afk_damage` (hero drifts ~121 m while the boss deals 0) and the
`mesh soak` RSS drift fail on `cairn` itself and belong to other lanes. Noted
once, not touched.

## What a human should check

1. **`bans` must exist as a real store on the deployment.** It is now in
   `DURABLE_STORES`, so on a memory backend it snapshots under the server's
   snapshot root; on Postgres the store name must exist like `accounts` does.
   Confirm the operator's config carries it.
2. **A missing ledger now refuses every character select.** Deliberate, but a
   misconfigured boot turns into "nobody can log in" instead of "bans are
   ignored". Decide whether the server should also refuse to *start*.
3. **The guide/gm rungs are a design choice.** Guide = `VIP_LEVEL` (10) is my
   mapping of "Guide least" onto the existing ladder, and the guide's power is
   a 1-hour temp ban. If guides should be a different rung, change
   `GUIDE_RUNG` -- one constant.
4. **`/tempban` does not exist as a command.** The authority and
   `AppFirewall.temp_ban_player` support durations; no admin command exposes
   one yet. Adding it is a door that should reuse `BanAuthority.refusal`
   with `ACTION_TEMP_BAN` and the duration.
5. **Cross-shard drop latency is 5 s, not instant.** `enforce_ban` is
   immediate on the process that issues the ban; other processes catch it on
   the sweep. If that is too slow for a live incident, the next step is a
   pub/sub ping that calls `sweep_bans()` on demand.
6. **A banned account's IP is still tracked** (`bind_player_ip` before the
   ban), so an IP-level block is available if an operator wants one; the ban
   itself is account-level by design.

## Files

- `game/core/utils/app_firewall.gd` -- the ledger (named store, account key,
  fail-closed unreadable rows).
- `game/core/services/anticheat_service.gd` -- second book deleted; delegates.
- `game/adapters/backend_factory.gd` -- `"bans"` in `DURABLE_STORES`.
- `game/core/autoload/network_manager.gd` -- `ban_refusal_for`,
  `enforce_ban`, `sweep_bans`, `ban_player` returns the drop count.
- `game/core/services/login_service.gd` -- the identity door refuses.
- `game/core/admin/ban_authority.gd` -- the layered admin gate (new).
- `game/core/utils/admin_commands.gd` -- `/ban` and `/unban` gated.
- `game/tests/test_ban_source.gd` -- the 12 receipts (new).
- `scripts/testsets.conf` -- `test_ban_source` filed in `[net]`.
- `scripts/security/fails_first_ban.py` -- the guard table (new).
