# T116-SYN-KPH7M -- experiences lane: guild durability, audit trail, whole-row load refusal

Task key: `T116-SYN-KPH7M`. First Experiences-lane round on `cairn` (branch
`freebuff/1a2f678ae6136793960990bc`, started from latest `cairn` `596afce7`
after merging the data/scale rounds). Guilds now survive a server restart and
a crash, and every durable change is one write in one place with one audit
entry.

## What was not durable before

`game/core/services/guild_service.gd` persisted a guild row to the unnamed
`default` `DictStore` on create and on roster/rank/info/notice/MOTD changes,
but the following lived only in memory and were lost on restart:

- **Bank** -- `deposit_gold`, `withdraw_gold`, `deposit_item`, `withdraw_item`
  mutated `guild["bank"]` and its log without writing the row.
- **Pending guild invites** -- `invite_player` wrote `_pending_guild_invites`
  in memory only; `_persist_invite` had no caller and the loader never read
  invites back. `_next_invite_id` reset to 1 on boot.
- **Pending applications** -- `apply_to_guild` and `accept_application` kept
  applications in `_pending_applications` only; the loader never restored them.
- **Audit trail** -- none existed.
- **Corrupt / torn rows** -- the loader took any dictionary with `v >= 2` as a
  guild and applied it piecemeal; an unparseable row was skipped silently, and
  a malformed roster could half-apply or crash.
- **Store home** -- rows went to `"default"`, which is plain memory on a memory
  backend (not in `BackendFactory.DURABLE_STORES`), unlike `TitleService`'s
  named durable store.

## What is durable now

- **One named home:** rows live in the named `guilds` store
  (`GuildService.STORE_NAME = "guilds"`; already in `STORE_MANIFEST`, added to
  `BackendFactory.DURABLE_STORES`). `test_guild_roster` now reads that store.
- **One write path:** `GuildService._commit_guild(guild_id, who, what, detail)`
  stamps `v`, mirrors pending applications and guild invites into the row,
  appends `{who, what, when, detail}` to the bounded `audit` trail (cap 200),
  and writes the whole row once with `DictStore.set_kv`. `_persist_guild`,
  `_persist_invite` and `_persist_invite_erase` are deleted. Bank mutations,
  invite send/accept/decline/expire, applications, rank/leader/info/notice/MOTD
  changes and roster changes all route through it. `disband_guild` writes a
  `disbanded: true` tombstone carrying the audit trail, so a disbanded guild
  never reloads and its history stays readable (`get_guild_audit`).
- **Whole-row load or named refusal:** `_load_guilds` validates every row
  whole (`_validate_guild_row`): row must be a dictionary, v2, id matches key,
  name/tag/leader present, non-empty roster of unique members with valid ranks
  and the leader on it, and present optional sections must have correct types.
  A broken row is flagged (`_corrupt_guilds`, `guild_load_refused`,
  `get_corrupt_guild_ids`, `get_load_refusal`), left unloaded, **kept in the
  store** for repair, and logged as
  `GuildService: guild row <key> refused (corrupt): <reason>; guild left
  unloaded, row kept`. A torn JSON row (crash mid-write) hits the same path.
  Missing optional sections (bank, audit, applications, invites, settings) are
  rebuilt with defaults by `_normalize_guild_row` instead of refusing the guild.
  Rank names and the rank permission map come back with int keys/values.
- **No gameplay change:** rank enum, permissions, limits and names are
  untouched. Alliances and pending alliance invites stay runtime-only by design
  (documented in `labs/prd-guild.md`).

## Receipt

`game/tests/test_guild_durability.gd` (`[economy]`, 63 checks, 0 failed):

- **A** builds a guild on one service instance: 3 members, officer rank,
  info/notice/MOTD, bank 120 gold in, 3 iron ore in, 20 gold out, a pending
  application and a pending invite; checks every change wrote an audit entry
  with who/what/when, the row sits in the `guilds` store at v2 with bank,
  settings, application, invite and audit, and the service has one write path.
- **B** frees the service and builds a new instance on the same store: roster,
  leader, int ranks, rank names/permissions, settings, notice, MOTD,
  description, bank gold/items/logs and the full audit trail come back;
  the restored application is accepted and the restored invite is accepted,
  with new audit entries and no invite-id collision.
- **C** corrupt-row case: a row with emptied `members` and a ghost leader is
  refused whole, no member reaches the player map, it is flagged with a named
  reason, the row is kept, the healthy guild beside it loads whole, and the
  named log line is pinned in source.
- **D** crash-mid-write case: a guild is committed whole (audit shows the last
  good commit), then only half of its JSON bytes are written to the backing
  store; a fresh service refuses the torn row whole, flags it, keeps the bytes,
  and still loads the healthy guild.
- **E** a row missing optional sections loads whole with settings/bank/audit
  rebuilt, not wiped.
- **F** disband writes the audit entry; a restart never loads the tombstone as
  a guild and keeps its audit history readable.

## Gates

- import rc=0; smoke 25/0; `test_guild_durability` 63/0;
  `test_guild_roster` pass; related guild/social/territory/vault/placement
  tests 8/8 pass.
- `scripts/godot_test_runner.sh --lint-sets` OK (813 names declared, 866
  runnable, 53 untriaged).
- `python3 scripts/check_docs_links.py` OK (336 files).
- `python3 scripts/task_ids.py check` OK.
- `tresridge@1.2.0` lint: 59 families, 1388 records, 2868 edges, 0 violations;
  graph `--against`: 0/0/0/0.
- No `game/data` change, so `sync:data` / `check:data` were not needed.
- Frames viewed: none (no UI or pixel change).

## What round 2 should be

**Guild war record** (or **housing ownership policy: sale/relocate/demolish**)
is the next natural experiences round: the guild layer now has durable state
and an audit trail to build authority on, while housing ownership policy is
the largest open rule gap in `labs/prd-housing.md` that is not blocked by
another lane. Recommended: **housing ownership policy** -- sale, relocate and
demolish rules on the durable deed, with a transfer receipt and a whole-deed
refusal on a corrupt record (reusing this round's commit/validate pattern).
Guild alliances can stay runtime-only until a war record gives them a stake
and a resolution rule.
