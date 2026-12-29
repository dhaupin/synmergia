# T122-SYN-C1BS5 - Data graph step 5: close check-first orphans

Task key: `T122-SYN-C1BS5` (`task_ids.py next --lane SYN --offline`; absent from
latest `cairn` at `9c620a62` before the push). Branch cut from `cairn` at
`9c620a62` (PR #423, data graph step 4). No `.tres` record changed: no id, field,
gameplay value or authored text changed. The real references already existed in
`enemies.skills` and `model_path`; the missing part was the declaration.

## 1. Counts before and after

| Measure | Before | After | Change |
|---|---|---|---|
| Families / records | 59 / 1,423 | 59 / 1,423 | none |
| Declaration edges | 121 | 122 | +1 (`enemies.skills`) |
| Path edges (`pathEdges`) | 0 | 3 | +3 (`model_path`, `interior_model_path`) |
| Walked edge values | 3,262 | 3,331 | +69 (52 enemy skill values + 17 model paths) |
| Orphans | 190 | 160 | -30 closed by edges |
| Check-first (likely gaps) | 97 | 47 | -50 (30 by edges + 20 declared leaves) |
| Declared leaves by design | 0 | 20 | +20 |
| Dangling refs / baselines | 13 / 5 | 13 / 5 | none |

Every one of the 30 closed orphans:

- **11 monster skills** now reached by `enemies.skills` -> `skills` (refs):
  `monster_bite`, `monster_sow_bristle`, `monster_cleave`, `monster_ooze`,
  `monster_leap_strike`, `monster_rend`, `monster_slam`, `monster_spit`,
  `monster_spore_burst`, `monster_tusk_charge`, `monster_void_bolt`.
- **17 models** now reached by path edges:
  - 11 `furnishings.model_path`: `furn_anvil_iron`, `furn_bookshelf`,
    `furn_cauldron_brew`, `furn_coat_rack`, `furn_fireplace_stone`,
    `furn_forge_coal`, `furn_lantern_post`, `furn_plank_bed`,
    `furn_potted_megaseed`, `furn_wooden_chair`, `furn_workbench_oak`;
  - 6 `houses.model_path` / `houses.interior_model_path`: `house_claim`,
    `house_cottage`, `house_hall`, `interior_claim`, `interior_cottage`,
    `interior_hall`.
- **2 houses** closed as a side effect of their path edges: `house_claim` and
  `house_hall` now have outgoing links to their models.

The 20 declared leaves (stay in the 160 orphan total, no longer check-first):

- **4 general skills**: `general_purge`, `general_recover`, `general_regen`,
  `general_shield` - `DataService.get_general_skills` grants every general verb
  to every class by code; no class record lists them.
- **6 consumables**: `elixir_gloamward`, `elixir_silver_tongue`,
  `elixir_swiftstep`, `potion_health_large`, `potion_mana_large`,
  `tea_kelp_broth` - the Potions & Supplies vendor sells them through category
  stock (`sell_categories [3]`); there is no per-item id field to point at.
- **2 items**: `item_soulbind_ticket` (code-only: `respawn_service` and
  `sigil_sink_service` spend it) and `item_tallow_candle` (no light system to
  spend it). These already had named exemptions in the walker test.
- **8 code-only models** listed in section 2 below.

The remaining 47 check-first records:

- **8 status effects** remain check-first follow-ups: `buff_aggro_horn`,
  `dot_burn_fire`, `buff_firewall_protect`, `stealth_invisibility`,
  `dot_poison_basic`, `buff_regeneration`, `debuff_time_warp`,
  `debuff_void_curse`. No skill or item applies these ids. Adding one to a
  matching skill would change gameplay values (the matching skills use inline
  `damage_over_time` / `hot` effects or different status ids), so I did not
  invent a link. Wire them to a skill that should apply them, or retire them.
- **39 other check-first records** were outside the named step-1/2 groups and
  are left for round 6: 18 achievements, 3 GM classes, `currency_conduit_shard`,
  `faction_neutral`, `hitbox_npc`, `hitbox_player`, `haven_siege`, 5 movement
  profiles (`npc_ambient`, `aquatic`, `lunar`, `mechanical`, `standard`),
  5 titles (`deepseabaron`, `guild_founder`, `pillarsworn`, `veteran`,
  `veteran_account`), 2 worlds (`bench`, `moon`), `zone_arena_sandpit`.

## 2. What I declared

- **`enemies.skills` -> `skills`** (`refs`) in `game/data/relations.json`:
  52 values across 32 enemies; closes the 11 monster skills. It was an inferred
  "probable" residue field in tresridge, never promoted by the curation.
- **3 path edges in `pathEdges`** with `virtualFamilies: { model: "models" }`
  and pattern `res://data/models/props/<model>.glb`:
  `furnishings.model_path`, `houses.model_path`,
  `houses.interior_model_path`. The path stem is the `ModelData` id; 17 values
  resolve to 17 models. They live in `pathEdges` because tresridge 1.2.0 lint
  refuses non-id-shaped values on both normal and `virtual` edges (it requires
  `ID_SHAPE` before `resolvesVirtual`, so a `res://.../x.glb` path always
  fails). The declaration docs section 4 now prints path edges too.
- **20 leaf declarations** (`leaves`) with a non-empty `reason`; the page shows
  the reason and marks each as "leaf by design".
- **Walkers updated** so both see path edges:
  - `game/tests/support/data_graph_walker.gd` loads `pathEdges` into its edge
    set and resolves a virtual pattern with backtracking and `virtualFamilies`;
  - `src/lib/codex.ts` walks `pathEdges` in the Related index and graph report
    with a regex built from the declared pattern. `graphReportFor(decl)` lets
    the receipt test drop an edge and prove the count changes.
- **Docs**: baseline sections 2/4 regenerated; `labs/prd-data-graph.md`,
  `labs/prd-tres.md`, `labs/prd-codex.md` updated.

### Code-only model paths (cannot be data edges)

These 8 of the 25 models are reached only from code, so they are declared
leaves with these reasons, not path edges:

- `marker_ancient_door` - `entities/ancient_door.gd` exports `model_id`.
- `marker_concord_stone` - `entities/concord_stone.gd` exports `model_id`.
- `marker_moon_gate` - `entities/moon_gate.gd` exports `model_id`.
- `waystone` - `entities/waystone.gd` exports `model_id = "waystone"`.
- `player_akkan_female`, `player_human_female`, `player_synthetic_female` -
  `BodyProfile.model_id_for(species_id, body_type)` selects the female model
  by code; no data record names it.
- `block_ref_cube` - calibration asset written by
  `scripts/blender_smoke_test.sh`; no runtime record places it.

## 3. Receipt and tests

- `scripts/test_codex_graph.mjs` (`npm run test:codex-graph`) 11/0: pins totals
  (59 families, 1,423 records, 3,331 edge values, 160 orphans, 47 check-first,
  20 leaves, 13 dangling/5 baselines), family counts hash, orphan/check-first/
  leaf hashes, wolf's new `skills:monster_bite` link, model path links, and the
  negative control: dropping `enemies.skills` raises orphans and check-first by
  11 (and dropping `furnishings.model_path` does the same).
- `game/tests/test_data_graph_walker.gd` 14/0: 125 edge rules walked, 0 hard
  dangling, 0 cycles, 0 schema drift.
- `game/tests/test_data_graph_receipt.gd` 42/0: pins 125 rules (122 edges +
  3 path edges) and hash, 20 leaves with reasons, and has a negative control
  that dropping `enemies.skills` drops the pinned edge count.
- `npm run verify:codex` 18/0: also checks embedded path edges and leaves.

## 4. Frame viewed

Preview browser at `/codex/graph`: totals show 3,331 edge values, 160 orphans
with "20 leaf by design · 47 check first"; family rows show enemies 157,
furnishings 29, houses 6, skills 404; orphan groups show Consumables 6 leaf by
design, Items 2 leaf by design, Models 8 leaf by design, and check-first groups
remaining. Screenshot:
`game/captures/agent/codex_step5_at_rest.png` (gitignored).

## 5. Gates

- Godot import rc=0; smoke 25/0.
- naming lint 68/0; family parity 22/0; graph walker 14/0; graph receipt 42/0;
  `--lint-sets` OK; `check_docs_links.py` OK; `task_ids.py check` OK.
- `test:codex-graph` 11/0; `verify:codex` 18/0; `tsc --noEmit` rc=0;
  `check:docs-graph` OK; `sync:data` + `check:data` OK (59 categories, 1,423
  records).
- tresridge 1.2.0 lint: 59 families, 1,423 records, 3,314 edges, 0 violations,
  0 warnings. `graph --against game/data/relations.json`: 0 added, 0 removed,
  0 changed, 0 not inferable. (The 17 path edge values are walked by the
  walker/Codex but not by tresridge lint's edge total; 3,331 = 3,314 + 17.)

## 6. What data round 6 should be

1. Wire or retire the 8 unused status effects (`dot_burn_fire`,
   `dot_poison_basic`, `buff_regeneration`, `stealth_invisibility`,
   `debuff_time_warp`, `debuff_void_curse`, `buff_firewall_protect`,
   `buff_aggro_horn`). Prefer real skill effect references where the values
   match, otherwise retire the template in an owner-ruled data round.
2. Clear the remaining 39 check-first records:
   - declare the missing `achievements.required_achievements` and
     `worlds.parent_world` / `worlds.content_world` edges;
   - decide code-owned leaves (GM classes, default hitbox/movement profiles,
     code-granted titles, `zone_arena_sandpit`);
   - check `currency_conduit_shard`, `haven_siege`, and the `title_*` sink ids
     (`title_deepseabaron`, `title_pillarsworn`) whose prefixed catalog values
     do not match the bare title ids;
   - then regenerate and pin again.
