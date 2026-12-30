# T112-SYN-FZW1W -- data graph step 1: relation cleanup, currency split, residue fields

Task key: `T112-SYN-FZW1W` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `e0e3bdc8` before the push). First Data-lane round on
`cairn` after world rounds T110/T111. Scope: clean the relation declaration,
split `currency_id` off the loot drop row, and settle the 14 residue fields.
No ids, stats, balances or gameplay values changed; world rounds 1 and 2 are
untouched.

## 1. Relation table and loader

The declaration `game/data/relations.json` had drifted from the tree. Running
the pinned `tresridge@1.2.0` linter on `e0e3bdc8` reported **18 violations**:

- `dialogue_variants` (added by T111) had a hand-written `idPrefix: "variant_"`;
  the generator derives `""` because filename == id (`variant_elder_aurora`).
  Ten `filename-id-mismatch` failures.
- Eight edges present in the data had no declaration:
  `accessories.gear_model_id`, `armors.gear_model_id`, `weapons.gear_model_id`
  (-> `models`), `balance.plots.zone_id` (-> `zones`),
  `consumables.opens_loot_table_id` (-> `loot_tables`),
  `dialogue_variants.dialogue_id` (-> `dialogues`),
  `quests.objectives.item_id` (-> `items`), `zones.biome_ids` (-> `biomes`).
- One stale edge remained after its records/field were pruned in this round
  (`npc_offerings.dialogue_id` had no records; `gateways.dungeon_id`,
  `roads.deck_visual_id`, `thermals.feeds_thermal_id` are removed by scope 3).

Regenerated both artifacts with `TRESRIDGE=... node scripts/gen-relations.mjs
--write`: `relations.json` and `relation_families.gd` now hold **59 families,
120 edges**. Removed the two dead `CURATED` literal rows
(`gateways.dungeon_id`, `roads.deck_visual_id`) from `scripts/gen-relations.mjs`
so regeneration cannot add them back. `tresridge lint` is now
`0 violation(s), 0 warning(s)`; `graph --against` is
`0 added, 0 removed, 0 changed, 0 not inferable`.

`test_data_family_parity.gd` gained the missing direction: every directory
under `game/data/` that holds `.tres` records must be a declared family (a new
family cannot ship with no table row). It is 15/0.

## 2. currency_id split

`LootTable` glued the currency identity into each `currency_drops` row
(`{"currency_id": "currency_gold", "min_amount": ...}`). The schema now exports
`currency_id` once on the record; the rows carry only amounts and rates.

- `game/core/schemas/loot_table.gd`: added `@export var currency_id: String = ""`;
  `roll_drop()` reads the table field, normalizes `currency_gold`/empty to the
  runtime result key `gold` (unchanged consumer shape).
- Six loot tables with currency (`loot_wolf`, `loot_bandit`, `loot_slime`,
  `loot_copper_seam`, `loot_salvage_yard`, `loot_sky_crate_daily`): added
  `currency_id = "currency_gold"` before `currency_drops`, removed the inner
  row key. Amounts, rates and guarantee flags are unchanged.
- Declaration edge is now `loot_tables.currency_id -> currencies` (ref); the
  old `loot_tables.currency_drops.currency_id` edge is gone.
- `test_content_ref_integrity.gd` checks the table-level id resolves and
  refuses a row that still embeds `currency_id`; `test_loot_floors.gd` reads
  the table-level id. Runtime key is pinned in the new receipt.

## 3. The 14 residue fields

Every field in the `labs/prd-data-graph.md` residue list was checked for a
live consumer. Eleven stay; three had no consumer and are removed from the
schema, the records and the declaration.

| # | Field | Disposition | Consumer / evidence |
|---|---|---|---|
| 1 | `secondary_loot_table_id` | kept (wired) | `EnemyData.roll_loot`, `core/combat/loot_drop.gd` |
| 2 | `template_id` | kept (wired) | `SpawnTableData`, `WorldContentData`, `HordeData`, `SpawnService`, `GlobeWorld` |
| 3 | `boss_template_id` | kept (wired) | `HordeData`, `WorldBossData`, `SpawnService` |
| 4 | `equipment_ids` | kept (wired) | `entities/enemy.gd` `_apply_equipment_loadout` |
| 5 | `controller_id` | kept (wired) | `territory_service.gd`, `region_pins.gd`, `chat_service.gd` |
| 6 | `feeds_thermal_id` | **removed** | no runtime reader; only `probe_thermals` pinned the data |
| 7 | `deck_visual_id` | **removed** | no runtime reader (schema default, 2 road records) |
| 8 | `roll_id` | kept (wired) | `BlackMarketData.get_roll`, `BlackMarketService`, `PremiumShopUI` |
| 9 | `sku_id` | kept (wired) | `PaymentSkuCatalogData`, `PremiumShopService`, `ManualPaymentProvider` |
| 10 | `dungeon_id` | **removed** | no runtime reader (2 gateway records; destination zone is the live link) |
| 11 | `dialogue_id` | kept (wired) | `NPCOffering`, `NPCData.get_dialogue_id`, `DialogService`, `DialogueVariantData` |
| 12 | `effect_id` | kept (wired) | `SkillSchema` -> `Skill` -> `StatusEffectFactory` / `ControlFlags` |
| 13 | `terrain_backend_id` | kept (wired) | `GlobeWorld` authored-backend install |
| 14 | `horde_config_id` | kept (wired) | `HordeEventService`, `ZoneManager`, `InstanceService` |

Removed-field cleanup: `thermal_updraft.gd` (and all 12 thermal records:
3 non-empty hops + 9 empty lines), `road_data.gd` (2 roads),
`gateway_data.gd` (2 gateways), and the `road_surface.gd` doc sentence naming
`deck_visual_id`. `probe_thermals.gd` now asserts the launcher carries no
unconsumed hop field.

## 4. Receipt test

New `game/tests/test_data_graph_receipt.gd` (38 checks, 0 failed) in `[data]`:
pins `relations.json` 59 families / 120 edges / 5 baselines by sorted sha256
of the canonical rows, pins the generated `relation_families.gd` count, the
`dialogue_variants` empty id prefix, every kept residue edge's target/kind,
every removed residue absent from schema/records/edges, the
`loot_tables.currency_id` edge, the six loot tables' record-level currency and
no row key, `roll_drop` returning the runtime key `gold`, and that every
`.tres`-bearing directory is declared.

## 5. Gates

- `godot --headless --path game --import` rc=0.
- `test_data_graph_receipt` 38/0; `test_data_family_parity` 15/0;
  `test_data_naming_lint` 79/0; `test_content_ref_integrity` 17/0;
  `test_loot_floors` 19/0; `probe_thermals` rc=0; `test_road_surface` 11/11.
- Smoke set: 25 passed, 0 failed.
- `tresridge@1.2.0` lint: 59 families, 1344 records, 0 violations; graph
  `--against`: 0/0/0/0; regeneration equals committed files.
- `sh scripts/godot_test_runner.sh --lint-sets` OK.
- `npm run sync:data` + `npm run check:data` OK (59 categories, mirror
  current; `src/data/godot_data.json` updated for the removed fields).
- `python3 scripts/check_docs_links.py` OK; `python3 scripts/task_ids.py
  check` OK.
- Frames viewed: none (data/schema only, no rendered change).

Left for data graph step 2: make the loader assign families from the
declaration (collapse the remaining per-family `_scan_directory` calls and the
38-category list), then move `test_data_naming_lint.gd`'s bespoke scanners onto
a generic walker over `relations.json`, including dangling-ref, orphan and
cycle checks and the schema-field coverage check.
