# PRD - Guilds

> **Status:** ACTIVE (2026-11-14). Canonical for the guild runtime.
> Territory ownership itself is specified in
> [`territory-system.md`](./territory-system.md); faction politics in
> [`prd-factions.md`](./prd-factions.md).

A guild is a player-run organization: a named roster with ranks and
permissions, a shared bank, optional multi-guild alliances, and the only
player-facing path to territory control. A guild is **not** a faction.
Factions are authored world powers (`faction_human`, `faction_akkan`,
`faction_synthetic`, `faction_neutral`); guilds are created at runtime and
persist under their own keys.

## As-built surface

`game/core/services/guild_service.gd` is the authority. It has no
`class_name`; autoload name is `GuildService`.

| Capability | Entry point | Notes |
|---|---|---|
| Create | `create_guild(name, tag, leader_id)` | Qos rate limit, name/tag validation, generated `guild_<tag>_<ticks>` id |
| Disband | `disband_guild(leader_id)` | Guildmaster only; leaves alliance first |
| Invite | `invite_player(inviter_id, target_id)` | 5-minute invite, `INVITE` permission |
| Apply / accept | `apply_to_guild`, `accept_application` | `INVITE` permission to accept |
| Invite response | `accept_guild_invite`, `decline_guild_invite` | invite id plus recipient check |
| Roster | `get_guild_roster`, `remove_member`, `leave_guild` | leader cannot be kicked |
| Rank | `change_rank`, `transfer_leadership` | promote/demote permission split |
| Bank | `deposit_gold`, `withdraw_gold`, `deposit_item`, `withdraw_item` | 98-slot Main tab, 100-row log cap |
| Notice / MOTD | `set_guild_notice`, `set_guild_motd` | `MANAGE_NOTICES` |
| Guild alliance | `create_alliance`, `invite_to_alliance`, `join_alliance`, `leave_alliance` | service-level multi-guild alliance |
| Territory | `claim_territory`, `get_guild_territories` | `MANAGE_GVG`; delegates state to `TerritoryService` |

The UI is `game/ui/social/guild_ui.gd`; guild chat is a `ChatService`
channel. There is no separate guild-management HTTP surface in the game
service.

## Ranks and permissions

`GuildRank`: `GUILDMASTER` (0), `OFFICER` (1), `MEMBER` (2), `RECRUIT` (3).

`Permission` is a bitmask: `INVITE` 1, `KICK` 2, `PROMOTE` 4, `DEMOTE` 8,
`EDIT_INFO` 16, `SET_RANK_PERMISSIONS` 32, `CREATE_ALLIANCE` 64,
`DISBAND_ALLIANCE` 128, `MANAGE_GVG` 256, `WITHDRAW_GOLD` 512,
`MANAGE_NOTICES` 1024.

Defaults: Guildmaster has every bit; Officer has invite, kick, promote,
demote and notices; Member can invite; Recruit has none. The permission map
is stored per guild in `rank_permissions`, so a guild can diverge from the
defaults without changing the enum.

`MANAGE_GVG` is the territory gate. It is also the only permission checked
by `/claim`; guild rank alone is not enough.

## Territory and GvG

The guild is the player-facing owner; the territory is the unit of control.

- `/claim [territory_id]` calls `GuildService.claim_territory`. With no
  argument, `ChatService` resolves the sender's current zone through
  `TerritoryService.for_zone`.
- A guild claim is written as influence **50** against the authored holder's
  usual **100**. It becomes a second claimant and marks the territory
  contested, but does not take the controller seat. Raising influence is a
  capture-rule decision, not a permission decision.
- `get_guild_territories(guild_id)` reads back the territories whose
  `controller.kind == GUILD` and `controller.id == guild_id`.
- Territory runtime state is durable under `territory:state:<id>`; see
  [`territory-system.md`](./territory-system.md).

**GvG war declarations do not exist.** The service and command surface
support a guild *claim* and a faction *war*, not a guild-vs-guild war
declaration. `prd.md` previously marked "Guild Wars" as implemented; that
was aspirational. A real GvG layer needs a guild war record, a stake, a
resolution rule, and a receipt before it can be called shipped.

## Persistence

The intended layout is:

| Key | Value |
|---|---|
| `guild:<guild_id>` | full guild dictionary (roster, ranks, bank, settings, notice, MOTD) |
| `guild:invite:<invite_id>` | pending invite row |

`GuildService.create_guild` writes `guild:<guild_id>` through `DictStore`.
`persist_all` exists for a bulk write. The live dictionaries remain the
source of truth while the process runs.

**As built (T116-SYN-KPH7M):** guild rows live in the named `guilds` store
(`GuildService.STORE_NAME = "guilds"`, listed in
`BackendFactory.DURABLE_STORES`). One write path, `GuildService._commit_guild`,
stamps the row, mirrors pending applications and guild invites into it, appends
one audit entry `{who, what, when, detail}` to the bounded `audit` trail
(cap 200) and writes the whole row once with `DictStore.set_kv`. `disband_guild`
writes a tombstone row (`disbanded: true` plus the audit trail) so a disbanded
guild never resurrects and its history stays readable. `persist_all` is a bulk
flush of the live rows without audit entries.

The row carries roster, ranks, `rank_permissions`, `info`, `settings`, notice,
MOTD, bank (gold, items, logs), pending applications, pending guild invites and
the audit trail. `_load_guilds` validates every row whole: a parseable but
broken row (bad roster, leader off the roster, invalid rank, wrong field types)
or a torn row (unparseable JSON from a crash mid-write) is flagged
(`get_corrupt_guild_ids`, `get_load_refusal`, `guild_load_refused` signal), left
unloaded, and kept in the store for repair, with the named log line
`GuildService: guild row <key> refused (corrupt): <reason>; guild left unloaded,
row kept`. Missing optional sections (bank, audit, applications, invites,
settings) are rebuilt with defaults instead of refusing the guild.

`_alliances` and pending alliance invites remain in memory only by design; they
are not guild membership state. Faction-guild alliances live in
`FactionManager` under `faction:alliance:<guild_id>`; these are two different
alliance concepts and must not be conflated.

None of these gaps affect the territory overlay, which has its own
`DictStore` round-trip receipt and does not depend on guild persistence.

## Receipts

- `game/tests/test_territory_service.gd` covers the guild path end to end:
  a recruit without `MANAGE_GVG` is refused, a guild master's `/claim`
  succeeds, the 50-vs-100 contest behaves, and the claim survives a
  `TerritoryService` reload. It also covers the command surface.
- `game/tests/test_data_naming_lint.gd` validates faction and species
  references, including the absence of the retired `controlled_zones` field.
- `game/tests/test_guild_durability.gd` (T116-SYN-KPH7M, `[economy]`) is the
  durability receipt: build a guild, restart the service, prove roster, ranks,
  settings, bank, invitations, applications and audit come back; corrupt-row
  refusal; torn-row (crash mid-write) refusal; missing optional sections rebuilt;
  and disband tombstone history.

## Open decisions

1. ~~Make guild state durable~~ (done, T116-SYN-KPH7M: one row per guild in the
   named `guilds` store, one `_commit_guild` write path, audit trail, whole-row
   refusal).
2. ~~Decide whether `remove_member` should repair the roster~~ (done: the roster
   row is removed by id; `test_guild_roster` and `test_guild_durability` pin it).
3. Add a guild war record only when there is a stake, a resolution rule and a
   way to read the result. A `/gwar` command without those is a label.
4. Unify or explicitly separate guild alliances (`GuildService._alliances`)
   and faction-guild alliances (`FactionManager._guild_alliances`).
5. Decide who may spend guild gold: `WITHDRAW_GOLD` is defined but the
   current `withdraw_gold` path does not check it.
