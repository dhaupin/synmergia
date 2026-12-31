# T0G0F9-SYN-GKV0M -- the remaining unnamed DictStore sites

**Task key:** T0G0F9-SYN-GKV0M
**Lane:** SYN (Experiences)
**Base:** `cairn`
**Law:** `DictStore.new()` with no name is the `"default"` store, which
`BackendFactory` registers with PLAIN memory even when every named store is
durable. A row written there dies with the client process. `DurableStore`
snapshots only the names in `DURABLE_STORES`.

**Rule for this round:** name the stores that own PLAYER state -- a row a
player would notice losing across a restart -- and leave the rest, each with a
reason, so the ratchet number is understood rather than merely lowered.

## The number

| | files | sites |
|---|---|---|
| before this round | 46 | 129 |
| named here | 12 | 36 |
| **remaining (ratchet pin)** | **34** | **93** |

`test_durable_stores` leg F pins the file count at 34; it may only fall.
`PHANTOM_MANIFEST_MAX` fell 59 -> 51 by measurement (nine manifest names gained
their first consumer), not by guess.

## Named in this round

Each service now declares `STORE_NAME`, reaches its rows through ONE `_store()`
door, and is listed in `DURABLE_STORES` + `STORE_MANIFEST`.

| store | service | key prefix | why it is a player's row |
|---|---|---|---|
| `player_quests` | `quest_service.gd` | `quest:player:` | quest progress and objective counters |
| `player_achievements` | `achievement_service.gd` | `achievement:player:` | unlocked achievements and their progress |
| `player_waypoints` | `waypoint_service.gd` | `waypoint:player:` | the waypoints a player created |
| `player_skills` | `skill_academy_service.gd` | `skill_academy:` | learned skills and spent points |
| `factions` | `faction_manager.gd` | `faction:` | reputation |
| `respawn_points` | `respawn_service.gd` | `respawn:` | karma and revive counts (the death ledger) |
| `death_log` | `death_features.gd` | `death:stats:` | death stats and kill streaks |
| `trade_history` | `vendor_service.gd` | `vendor:` | the once-claimed row that stops a reward being taken twice |
| `player_settings` | `chat_service.gd` | `chat:ignored:` | the ignore list and per-channel preferences |
| `transfers` | `same_account_transfer_service.gd` | `transfer:` | the ledger that enforces per-account transfer limits |
| `chronicle` | `acts_service.gd` | `acts:` | the Concord Chronicle's recorded/solved ledgers |
| `sky_signs` | `sign_service.gd` | `signs:` | sky-sign reveals, insights and unlocked days |

## The defect the naming found (sky signs)

`SignService._maybe_roll_day()` treated a first boot (`_current_day == -1`) as a
day flip, so it CLEARED `_insights` and `_revealed` and saved the empty
ledgers -- one frame after `_load_state()` had loaded them. A durable
`sky_signs` row would have been a dead write: written, loaded, erased before the
first frame.

The row now carries its sky day (`signs:day`). A boot clears the rumor ledgers
only when the stored day is a DIFFERENT day; a same-day reboot keeps them. Both
halves are pinned:

- `test_owned_rows_restart` leg D: process 1 writes an insight, process 2 reads
  it back (fails if the unconditional clear returns -- verified by reverting the
  condition, which turns the leg red).
- `test_owned_rows_restart` leg E: a row stamped with yesterday's day is rolled
  to today and does NOT keep yesterday's insights.

## The receipt

`game/tests/test_owned_rows_restart.gd` (in `durable`) runs the real two-process
receipt from `game/tests/durable_restart.gd`: the engine runs AGAIN with
`SYN_DURABLE=1` and a per-run `SYN_SNAPSHOT_ROOT`, so the reader is a different
process, not a second instance in the same RAM. Twelve rows are written by
process 1 through each service's own persist door and read back by process 2
through each service's own LOAD door (so the reader is covered, not only the
writer). The bag/vault negative control (the unnamed `"default"` store loses
both rows across the same two processes) still runs in the same test.

Fails-first proven twice: reverting `quest_service._store()` and
`vendor_service._store()` to `DictStore.new()` turns the corresponding legs red.

## Left unnamed, and why (34 files / 93 sites)

### Not player state -- session, scratch, cache or runtime registry

| file | sites | what it holds | why it stays unnamed |
|---|---|---|---|
| `loot_service` | 2 | `loot:player:` loot rights | minutes-long roll window, re-derived on the next kill |
| `party_service` | 4 | parties, invites, loot rules | a party is a session; a restart disbands it by design |
| `follow_service` | 2 | follow targets | pure session state |
| `notification_service` | 2 | pending notifications | a queue drained in the same session |
| `recent_players_service` | 4 | recently-seen players | derived from presence; rebuilt as players appear |
| `bout_host_service` | 4 | arena bout queues and ratings | per-bout session state |
| `ferry_service` | 2 | ferry wake times | per-run schedule |
| `thermal_service` | 2 | thermal columns | world ambience, re-seeded each run |
| `matchmaking_qos` | 2 | QoS counters | per-run counters |
| `player_lock_service` | 2 | per-player mutex | MUST NOT be durable: a lock surviving a crash wedges the player |
| `agent_roster` | 1 | agent rig roster | developer tooling state |
| `lore_service` | 1 | lore lookup cache | a cache |

### World, frame and topology state (the server owns it)

| file | sites | what it holds |
|---|---|---|
| `world_service` | 4 | gateway and event world state |
| `zone_manager` | 4 | zone definitions and instance rows |
| `entity_service` | 3 | live entity metadata |
| `coordinator_service` | 7 | HLC + coordinator frames (the frame, not a player) |
| `cosmic_service` | 2 | cosmic ambience snapshot |
| `flywheel_service` | 4 | shard snapshots with a TTL |
| `shard_manager` | 2 | shard routing |
| `server_manager` | 2 | server lifecycle |
| `market_service` | 2 | market snapshot |
| `account_rollup` | 2 | per-account rollups, recomputable from characters |

### Admin, security and money -- deferred on purpose

These hold rows a player would notice, but they are moderation or money rows:
naming them means deciding what a client is allowed to persist, which is a
security decision, not a rename. Each needs its own receipt.

| file | sites | what it holds |
|---|---|---|
| `ward_gate_service` | 4 | the admin gate and embargo state (fail-closed law) |
| `anticheat_service` | 4 | suspicion scores and ban records |
| `app_firewall` | 3 | firewall bans |
| `security_service` | 2 | player restrictions |
| `permission_manager` | 2 | admin buckets and audit rows |
| `auto_response_service` | 2 | exploit counters |
| `fairness_service` | 4 | trust/action/session rows |
| `premium_shop_service` | 2 | open premium orders |
| `webhook_payment_provider` | 2 | webhook payment orders |
| `trade_service` | 3 | trade history (an audit trail, not a player's book) |
| `territory_service` | 3 | the guild territory overlay (needs a territory fixture) |

### Already on a named book

| file | sites | note |
|---|---|---|
| `player_progress` | 2 | resolves the `characters` store through the registry; the unnamed branch is the pre-boot fallback only |

## Next round's candidate list

`ward_gate_service`, `anticheat_service`, `app_firewall`, `security_service`,
`permission_manager`, `premium_shop_service`, `webhook_payment_provider`,
`territory_service`, `market_service`, `account_rollup` -- each with its own
receipt, and the money/admin ones with an explicit decision about what the
client may persist.

## Gates run

- `test_durable_stores` (legs A-F; ratchet 34 files, phantom ceiling 51)
- `test_owned_rows_restart` (two-process receipt, 12 rows; fails-first proven)
- `test_world_factions` (its cleanup now erases through the named `factions` book)
- quest / achievement / skill-academy / waypoint / faction / vendor / shop /
  respawn / death / chat / transfer / premium / acts / mysteries / daily-quest /
  sign suites, plus the `smoke` set
