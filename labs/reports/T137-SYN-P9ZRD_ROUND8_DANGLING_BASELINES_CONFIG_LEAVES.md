# T137-SYN-P9ZRD — Round 8 dangling baselines and runtime-config tranche

Task key: `T137-SYN-P9ZRD`.

Part A closes all 11 baselined dangling values: the two respawn sink-id rows and
the six skill-book loot strings are wired to real records, and the three title
`unlock_source` route labels are cut. The dangling baseline list is now empty
(`baselines: []`). Part B audits 67 records from the next tier of orphans (the
runtime configuration and code-owned lookup families); 2 are cut and 65 are
declared leaf-by-design with code evidence.

The receipt `game/tests/test_dead_content_wiring.gd` grows from 47 to 51 checks
(51/0) and proves each newly wired row from its real trigger and each cut row is
absent and unreferenced.

## Part A — all 11 dangling values closed

| Baseline entry deleted (record / field) | Rows covered | Treatment | Evidence |
|---|---|---|---|
| `balance/sigil_sink_catalog.tres` / `sinks.sink_id` | 2 (`respawn_soulbind_ticket`, `respawn_soulbind_eight`) | **Wired** | Each respawn row now carries `sink_id = "item_soulbind_ticket"` (the record it grants) and a unique `offer_id` (`respawn_soulbind_ticket` / `respawn_soulbind_eight`) as the shop key. `SigilSinkCatalogData.offer_id_of` / `get_sink` key by offer id; `balance.sinks.sink_id` union includes `items`; `SigilSinkService` grants and validates `sink.get("sink_id")` instead of a constant; the premium-shop sink row submits `offer_id`. `item_soulbind_ticket` is now graph-linked to `balance:sigil_sink_catalog` and its old leaf is removed. |
| `loot_tables/loot_skill_books.tres` / `entries.item_id` | 6 | **Wired** | Authored six real `SkillBook` item records in `game/data/items/item_skill_book_{human_battle_cry_epic,human_rend_epic,akkan_rune_chain_epic,synthetic_packet_flood_epic,human_battle_cry_legendary,akkan_rune_chain_legendary}.tres`; `SkillBook.book_skill_id` and `book_upgrade_level` are exported so authored and runtime books share one contract. Loot rows point at those item ids, and the inferred `items.book_skill_id -> skills` edge links each book to its skill. `GroundLootService.create_drop` resolves each authored book with its skill and tier intact. |
| `titles/title_deepseabaron.tres` / `unlock_source` | 1 | **Cut label** | `unlock_method = 6` (PURCHASE); the real grant path is the `deepseabaron` row in `SigilSinkService` (verified end to end by buying it through the service). `unlock_source` was a documentation-only route label (`sigil_sink`), never read at runtime. |
| `titles/title_pillarsworn.tres` / `unlock_source` | 1 | **Cut label** | Same PURCHASE case; the real grant path is the `pillarsworn` sink row (buy path asserted in `test_dead_content_wiring.gd`). Route label `sigil_sink` removed. |
| `titles/title_guild_founder.tres` / `unlock_source` | 1 | **Cut label** | `GuildService.create_guild` grants `guild_founder` through `TitleService` directly; `unlock_source = "found_guild"` was a sentinel label, not a quest record. Removed. |

Baseline entries removed: all five entries above (covering all 11 rows). The
`baselines` array in `game/data/relations.json` and `scripts/gen-relations.mjs`
is now empty. Removed the obsolete `containers.instance_id` literal rule (its
only records were the two cut container prototypes below).

Test changes:

- `game/tests/test_sigil_sinks.gd` (36/0): respawn rows target
  `item_soulbind_ticket` with distinct offer ids; catalog lookup, validation,
  duplicate-offer refusal and real buy/refund legs use offer ids.
- `game/tests/test_sigil_sink_catalog.gd`: respawn rows must resolve the real
  `item_soulbind_ticket` item and carry a known offer id.
- `game/tests/test_dead_content_wiring.gd` (51/0): proves both respawn rows and
  the item datum; buys `pillarsworn` and `deepseabaron` through
  `SigilSinkService` and confirms the titles unlock and each title has an empty
  `unlock_source`; loads all six `loot_skill_books` entries, checks each is a
  real upgradable `SkillBook` record with the right tier, and passes each
  through the real `GroundLootService.create_drop` path; asserts both cut
  containers are absent, not loaded and unreferenced in `game/data`.
- `game/tests/test_data_naming_lint.gd` and `test_data_graph_walker.gd`: removed
  the `item_soulbind_ticket` exemption and allow item doors in `data/balance`.

## Part B — next orphan tranche (67 audited)

The earlier round had already handled the named examples from the prompt
(achievements, GM classes, hitbox/movement profiles, currencies, horde sinks and
models are linked or leaves in round 7). The next plausible-consumer tier is the
single-record runtime configuration and code-owned lookup set.

| Family | Count | Treatment | Evidence |
|---|---:|---|---|
| `containers/container_inventory.tres`, `containers/container_types.tres` | 2 | **Cut** | Stale `ContainerConfig` / `ContainerTypes` prototype records using the old `container_schema.gd`; `containers/container_configs.tres` (`ContainerConfigData.current`) is the live configuration read by `DataService`, `SlotService` and `InventoryComponent`. Both cut records are gone and unreferenced. |
| `containers/container_configs.tres` | 1 | Leaf-by-design | `DataService.load_containers` installs `ContainerConfigData.current()`; `SlotService` and `InventoryComponent` read it by `ContainerType`. |
| `oceans/*` | 5 | Leaf-by-design | `OceanService` scans `data/oceans` and resolves volumes by id. |
| `quality/q_*` | 3 | Leaf-by-design | `DataService` installs the selected `QualityProfile` by catalog key. |
| `roads/*` | 2 | Leaf-by-design | `DataService` loads `data/roads`; `RoadSurface.record_for_kind` resolves by `world_kind`. |
| `signs/*` | 3 | Leaf-by-design | `SignService` loads `get_signs()` from `data/signs` and selects by calendar window. |
| `targets/target_*` | 8 | Leaf-by-design | `TargetingManager._load_schemas` scans `data/targets` and selects by entity/schema id. |
| `balance/*` | 27 | Leaf-by-design | Boot-loaded by `DataService.load_balance` or read through a named accessor/static `current()` by the owning service: A11y, SkillAcademy, AccountSettings/PlayerConfig, AgentRoster, AudioService, UITheme, SignService, BoutHostService, CapitolMonolith, CombatMath/TickService, CooldownService, InventoryComponent, BlacksmithService, GraphicsService, NetAuthority, KillRewards, MarketService, PaymentProvider/PremiumShopService, PlayerLockService, ScopeBand, InstanceContract, VaultService, VendorService, WaterKit. |
| `security/gates/*` | 15 | Leaf-by-design | `GateService.reload_from_data` installs every `GateRuleData` by `(scope, action)`; consumers are `PermissionManager` (`admin/command`), `QoS._rate_limit_impl` (`qos/<action>` plus `qos/*` fallback), `InventoryComponent` (`security/equipment_transition`), `SecurityService` (`security/item_creation`), `AppFirewall` (`security/failed_attempt`), and the `*/*` default. |
| `physics_layers/physics_layers_main.tres` | 1 | Leaf-by-design | `LayerProfile.resolve_main` reads `physics_layers_main` through `DataService`; the admin layer census lists it. |
| **Total** | **67** | **2 cut, 65 leaves, 0 new edges** | |

No gameplay was invented. Every kept record was checked against its code
consumer; the two stale container prototypes had no consumer and were cut.
The 65 leaf declarations live in `scripts/gen-relations.mjs` with a one-line
reason per record, and the Codex graph receipt checks every declared leaf is a
real orphan with a non-empty reason.

## Graph before/after

Regenerated with tresridge 1.2.0 (`TRESRIDGE=/tmp/tres112/node_modules/tresridge/bin/cli.mjs node scripts/gen-relations.mjs --write`) and mirrored with `npm run sync:data`.

| Measure | Before (round 7) | After (round 8) |
|---|---:|---:|
| Records | 1449 | 1453 |
| Walked Codex edges | 3565 | 3570 |
| Orphans | 130 | 127 |
| Check-first | 0 | 0 |
| Declared leaves | 41 | 105 |
| Dangling values | 11 | 0 |
| Baselined dangling | 11 | 0 |
| Baseline entries | 5 | 0 |

Declaration file detail: 59 families, 129 edges + 3 path edges (tresridge lint
reports 3553 edges), 105 leaves. Round 8's remaining non-leaf orphans are 22
records: 5 `calibration` tiers and 17 `roots` entries, left for round 9 to audit
rather than guessed at now.

Shipped after merging latest `origin/cairn` (`7f58566d`, world round 14 T138); merged-tree gates below include that head. On that merged head the graph is 1459 records / 3597 walked Codex edges (the six world dialogue variants add 6 records and 27 links); orphan, leaf, check-first and dangling counts are unchanged.

Pins updated: `game/data/relations.json` (including `baselines: []`),
`game/core/data/relation_families.gd`, `labs/data-authoring-baseline.md`,
`scripts/test_codex_graph.mjs` (totals, hashes, zero-baseline receipt, sample
leaf assertions), `scripts/verify_codex.mjs`, `tests/test_data_graph_receipt.gd`,
`tests/test_data_graph_walker.gd`, and `src/data/godot_data.json`.

## Gates

- import: 0 errors (after adding `game/icons/items/skill_book.png`)
- smoke: 25/25 passed (on the pre-T138 merged head; the T138 merge added only its pinned world test) (`test_data_naming_lint`, parse/lint sets included)
- focused batch: 18/18 passed (`test_dead_content_wiring`,
  `test_sigil_sinks`, `test_sigil_sink_catalog`, `test_soulbind_revival`,
  `test_respawn_live`, `test_death_respawn_loop`, `test_premium_shop_loop`,
  `test_loot_tables_live`, `test_ground_loot`, `test_skill_academy_live`,
  `test_content_ref_integrity`, `test_title_grant_parity`, `test_titles_panel`,
  `test_guild_roster`, `test_movement_profiles`, `test_data_graph_walker`,
  `test_data_graph_receipt`, `test_data_family_parity`)
- `--lint-sets`: OK (821 names declared, 874 runnable tests, 53 pinned)
- `check_docs_links.py`: OK (364 files)
- `task_ids.py check`: OK (max T137 after this row)
- `npm run sync:data` + `check:data`: mirror current (59 categories)
- `npm run test:codex-graph`: 14 passed, 0 failed
- `npm run verify:codex`: 18 passed, 0 failed
- `npx tsc --noEmit`: clean
- tresridge lint: 59 families, 1453 records, 3553 edges, 0 violations / 0 warnings
- tresridge graph `--against` previous `cairn` declaration: 1 added
  (`items.book_skill_id -> skills`), 0 removed, 0 changed, 1 not inferable
  (`achievements.required_achievements`, declared and still in the tree)

## What round 9 should be

After this tranche, only 22 non-leaf orphans remain: the 5 `calibration` tier
records (`calibration_local`, `calibration_world`, `calibration_system`,
`calibration_galaxy`, `calibration_universe`) and the 17 `roots/` shard/schema
records. Round 9 should audit those 22 against their runtime readers (the
calibration tier loader and the shard parameter/root scanner), declaring a real
edge or leaf reason where a consumer exists and cutting any record with no
reader. It should also keep watching for new `SkillBook` item records and
respawn sink offers so the `items.book_skill_id` and `balance.sinks.offer_id`
relations stay accurate.
