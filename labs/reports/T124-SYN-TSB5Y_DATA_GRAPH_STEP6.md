# T124-SYN-TSB5Y - Data graph step 6: declare real edges, classify dead and code-owned records

Task key: `T124-SYN-TSB5Y` (allocated offline; remote `T123-SYN-J1PA3` was already
on `cairn`). Branch cut from `cairn` at `5b70edc4` (PR #425, world lane round 7).
Baseline regenerated first: 59 families, 1,429 records, 123 declaration edges +
3 path edges, 3,456 tresridge edges (3,473 walked edge values), 156 orphans,
46 check-first, 20 declared leaves, 13 dangling refs / 5 baselines.

No `.tres` record changed: no id, field, gameplay value or authored text changed.
The real references already existed in `achievements.required_achievements` and
`world_content.structures.target_world`; the rest is declaration and diagnosis.

## 1. Counts before and after

| Measure | Before | After | Change |
|---|---|---|---|
| Families / records | 59 / 1,429 | 59 / 1,429 | none |
| Declaration edges | 123 | 125 | +2 (`achievements.required_achievements`, `world_content.structures.target_world`) |
| Path edges (`pathEdges`) | 3 | 3 | none |
| Walked edge values (Codex) | 3,473 | 3,488 | +15 (13 required_achievements + 2 target_world) |
| tresridge lint edges | 3,456 | 3,471 | +15 |
| Orphans | 156 | 147 | -9 closed by edges |
| Check-first (likely gaps) | 46 | 2 | -44 (9 by edges + 35 declared leaves) |
| Declared leaves by design | 20 | 55 | +35 |
| Dangling refs / baselines | 13 / 5 | 13 / 5 | none |

Every one of the 9 closed orphans:

- **8 achievements** by `achievements.required_achievements -> achievements`
  (`refs`, 13 values): `ob_wake`, `ob_first_skill`, `ob_first_kill`, `ob_loot`,
  `ob_explorer`, `kill_streak_3` (incoming from a later record) and
  `ob_graduation`, `waymaker_10` (now have outgoing links to their prerequisite).
- **`moon` world** by `world_content.structures.target_world -> worlds`
  (`nested`, 2 values: `moon`, `underworld`); `world_content:main` now links it.

The 35 new leaves (all still in the 147 orphan total, no longer check-first):

- **8 status effects** - unused leaves. No skill, item, or code applies
  `buff_aggro_horn`, `dot_burn_fire`, `buff_firewall_protect`,
  `stealth_invisibility`, `dot_poison_basic`, `buff_regeneration`,
  `debuff_time_warp`, `debuff_void_curse`. (`test_control_flags.gd:46` only
  lists `buff_aggro_horn` in its legacy taunt-name list; no record applies it.
  The similar `debuff_aggro_horn` IS used by `human_last_stand` and
  `synthetic_emergency_override`.)
- **10 achievements** - code-owned leaves with the code path named in the
  reason: `elite_hunter_10` (`elite`), `first_boss` (`boss`), `first_chat`
  (`chat`), `first_pvp_kill` (`player_kill`), `guild_member` (`guild`),
  `high_alts_100` (`glide_altitude`), `royale_streak_5` (`royale_kill`),
  `royale_survivor_10` (`royale_survival`), `sky_trail_500`
  (`glide_distance`), `trial_by_fire` (`bout_win`). Each is unlocked by
  `AchievementListeners` / `AchievementService.track` / `thermal_service` /
  `BoutHostService` by `target_type`; no data record points at it.
- **3 GM classes** - code-owned: `gm_akkan`, `gm_human`, `gm_synthetic` are
  chosen by the login contract (`character_class = gm_*`) and gated by
  `CharacterData.is_gm_class` (role 0, `core/schemas/character_data.gd:126`).
- **2 hitbox profiles** - code-owned defaults: `hitbox_npc`
  (`core/entities/npc_entity.gd:100`) and `hitbox_player`
  (`DataService.resolve_player_hitbox_profile`, `core/services/data_service.gd:1270`).
- **5 movement profiles**: `movement_standard` (enemy / player / anticheat
  fallback), `movement_mechanical` (`data_service.gd:1328` fallback),
  `movement_aquatic` (`data_service.gd:1323` MountKind.AQUATIC) are code-owned;
  `movement_npc_ambient` (only `tests/test_movement_profiles.gd:37,72`) and
  `movement_lunar` (`data_service.gd:1324` uses `movement_leviathan` for
  MountKind.SPACE) are unused leaves.
- **1 faction** - `faction_neutral`: referenced only as a map key in other
  factions' `relations` (`{"faction_neutral": 1}`); the edge walker reads edge
  values, not dictionary keys, and no code selects it.
- **1 currency** - `currency_conduit_shard`: unused leaf (details in section 3).
- **1 horde** - `haven_siege`: unused demo leaf (details in section 3).
- **1 world** - `bench`: code-owned DEV_ONLY 100 m test bench booted by
  `GlobeBoot` in tests/probes; `content_world` points at `main`.
- **3 titles** - `guild_founder`, `veteran`, `veteran_account`: unused leaves
  (details in section 3).

The 2 remaining check-first records are the two purchased titles
`deepseabaron` and `pillarsworn` (section 3).

## 2. What I declared

- **`achievements.required_achievements -> achievements`** (`refs`) in
  `game/data/relations.json` (13 values). It is a real prerequisite chain
  (`ob_first_skill` requires `ob_wake`, ...); tresridge's naming rule cannot
  infer it because the field does not end `_id`/`_ids`.
- **`world_content.structures.target_world -> worlds`** (`nested`) in
  `game/data/relations.json` (2 values: `moon`, `underworld`). The schema
  comment at `core/schemas/world_content_data.gd` already says `target_world`
  is a `WorldData.id`.
- **35 leaf declarations** (`leaves`) with a non-empty reason; the page shows
  each reason and marks each as "leaf by design".
- I did **not** declare `worlds.parent_world` or `worlds.content_world`:
  tresridge `graph --against` flags both as removed drift because inference sees
  the same id strings (`main`, `moon`, `underworld`) in `world_content`. The
  graph check is 0 added / 0 removed / 0 changed / 1 not inferable (the
  `achievements.required_achievements` row; the tool explains it is not drift),
  exit 0.

## 3. What is actually wrong (follow-ups, file and line)

- **`title_*` sink ids (the 2 remaining check-first titles).**
  `game/data/balance/sigil_sink_catalog.tres:53` has
  `"sink_id": "title_pillarsworn"` and `:59` has
  `"sink_id": "title_deepseabaron"`, while the titles are
  `game/data/titles/title_pillarsworn.tres:7` (`id = "pillarsworn"`) and
  `title_deepseabaron.tres:7` (`id = "deepseabaron"`).
  `SigilSinkService._title_data_id` (`game/core/services/sigil_sink_service.gd:162-165`)
  strips the `title_` prefix before granting, so purchases work. The declared
  edge `balance.sinks.sink_id -> [mounts, titles]` cannot resolve the two
  prefixed values; both are baselined in `relations.json` (reason in
  `scripts/gen-relations.mjs`). This is not a one-word typo: the prefixed id is
  the public sink id and is pinned by `game/tests/test_sigil_sink_catalog.gd:153,163,230,274`
  and `game/tests/test_sigil_sinks.gd:71,74`. Follow-up: either rename the two
  catalog ids (and tests) to the bare title ids, or add an explicit prefix map
  to the graph. I did not silently retarget it.
- **`title_guild_founder`.** `unlock_method = 1` (QUEST) names the sentinel
  `found_guild` (already baselined in `relations.json`), but no quest has that
  id and no code grants it on guild creation: `GuildService` never calls
  `TitleService.unlock`, and `TitleService` never reads `unlock_method` /
  `unlock_source`. Dead grant path - wire it or cut it.
- **`title_veteran`, `title_veteran_account`.** `unlock_method = 5` (GM_GRANT)
  and `7` (ACCOUNT), empty `unlock_source`; no grant path exists and
  `is_account_title` has no reader. Dead data - wire it or cut it.
- **`currency_conduit_shard`.** No record or code references it. The record
  description promises elite drops and Skill Academy trades for shards, but
  `SkillAcademyService` charges gold only (`game/core/services/skill_academy_service.gd:124-130`
  purchase, `:395-402` respec; `game/data/balance/academy_balance.tres` has gold
  prices only) and no loot table drops it. Not a wrong id; a currency with no
  source or sink.
- **`haven_siege` (horde).** No zone declares `horde_config_id = "haven_siege"`
  (only `vault_seal` and `boss_gauntlet` are set in `game/data/zones/`) and no
  weather event has `stir_horde_config = "haven_siege"` (only `bloom_cull`,
  `storm_wolves`). It is started only by the admin `/horde` command
  (`game/core/services/chat_service.gd:1505-1586`) and tests
  (`game/tests/play_session.gd:428`, `game/tests/test_boss_commands.gd:251`).
  A demo config with no data consumer; wire it to a zone or cut it.
- **`movement_npc_ambient`, `movement_lunar`.** `movement_lunar` is explicitly
  bypassed: `game/core/services/data_service.gd:1324` uses `movement_leviathan`
  for MountKind.SPACE and its comment says `movement_lunar` is S16.4's Lunar
  Settler. `movement_npc_ambient` is named only by
  `game/tests/test_movement_profiles.gd:37,72`. Both are declared unused
  leaves; wire them or cut them.
- **8 unused status effects** (section 1). Dead templates; wire a real consumer
  or cut them.
- **`faction_neutral`.** Only reached as a dictionary key in
  `game/data/factions/faction_*.tres` `relations`; a future edge kind could walk
  map keys, or leave it as a documented leaf.

## 4. Receipt and tests

- `scripts/test_codex_graph.mjs` (`npm run test:codex-graph`) 11/0: pins totals
  (59 families, 1,429 records, 3,488 edge values, 147 orphans, 2 check-first,
  55 leaves, 13 dangling / 5 baselines), family counts hash, orphan /
  check-first / leaf hashes, the new achievements and world links, and negative
  controls: dropping `enemies.skills` raises orphans and check-first by 11,
  dropping `furnishings.model_path` by 11, dropping
  `achievements.required_achievements` by 8, dropping
  `world_content.structures.target_world` by 1 (moon).
- `game/tests/test_data_graph_receipt.gd` 43/0: pins 128 rules (125 edges + 3
  path edges) and hash, 55 leaves with reasons, and the negative control that
  dropping `enemies.skills` drops the pinned edge count.
- `game/tests/test_data_graph_walker.gd` 14/0: 128 rules walked, 0 hard dangling,
  0 cycles, 0 schema drift.
- `scripts/verify_codex.mjs` 18/0: also checks embedded path edges (3) and
  leaves (55).

## 5. Gates

- Godot import rc=0; smoke 25/0.
- naming lint 68/0; family parity 22/0; graph walker 14/0; graph receipt 43/0;
  `--lint-sets` OK (814 names, 867 runnable, 53 untriaged);
  `check_docs_links.py` OK (344 files); `task_ids.py check` OK (104 rows, max
  T124).
- `test:codex-graph` 11/0; `verify:codex` 18/0; `tsc --noEmit` rc=0;
  `check:docs-graph` OK; `sync:data` + `check:data` OK (59 categories, 1,429
  records).
- tresridge 1.2.0 lint: 59 families, 1,429 records, 3,471 edges, 0 violations,
  0 warnings. `graph --against game/data/relations.json`: 0 added, 0 removed,
  0 changed, 1 not inferable, exit 0. (The 17 path edge values are walked by
  the walker/Codex but not by tresridge lint's edge total; 3,488 = 3,471 + 17.)

## 6. What data round 7 should be

1. **Decide the dead data:** wire or cut the 8 status effects,
   `currency_conduit_shard`, `haven_siege`, `movement_npc_ambient`,
   `movement_lunar`, `title_guild_founder`, `title_veteran`,
   `title_veteran_account`. Each is listed above with the exact code/data
   finding so an owner can rule on it.
2. **Fix the `title_*` sink id namespace** (two catalog rows plus tests) or
   teach the graph the prefix, so `deepseabaron` and `pillarsworn` link and the
   last 2 check-first records close; shrink the sigil sink baseline from 4
   dangling values to the 2 service-owned respawn rows.
3. **Optional graph edges:** model `factions.relations` map keys (or keep the
   leaf), and revisit `worlds.parent_world` / `worlds.content_world` once the
   `world_content` id collision in the inference evidence is handled.
