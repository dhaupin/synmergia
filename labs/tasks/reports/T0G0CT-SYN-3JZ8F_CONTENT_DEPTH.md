# T0G0CT-SYN-3JZ8F -- DATA content depth: Verdant Shrine and Golden Veldt chains, biome resources and stock

Task key: `T0G0CT-SYN-3JZ8F`. Branch `freebuff/data-r12` off `cairn`
`c2bf351b` (after PR #503), merged with `cairn` `a5b71a22` (PR #504),
`7d5ee058` (PR #491) and `bd1732ea` (Emberreach Arch, PR #510). PR #509 into
`cairn`.

The round asked for content in the next thin biome hubs: local NPCs and chains
on different quest systems than the kill/collect/talk chain of round 11,
gated behind existing chains so fresh boards stay empty, with resource and
recipe spread and reachable vendor stock.

## What shipped

| Kind | Records | Doors |
|---|---|---|
| Local NPC + dialogue | `npc_verdant_vineward` (Tavi, the Vineward), `verdant_vineward_talk` | Stands in `zone_biome_jungle_shrine` at `spawn_offset = Vector3(4, 0, 2)`; added to the zone roster; spawned and walked to in `test_world_place_stories`. Dialogue carries GIVE_QUEST and COMPLETE_QUEST actions for every step. |
| Local NPC + dialogue | `npc_veldt_totem_dyer` (Nuru, the Totem Dyer), `veldt_totem_dyer_talk` | Stands in `zone_biome_savanna_totem` at `spawn_offset = Vector3(-5, 0, 3)`; added to the zone roster; spawned and walked to in `test_world_place_stories`. Dialogue carries GIVE_QUEST and COMPLETE_QUEST actions for every step. |
| Jungle chain (3 steps) | `quest_shrine_vine_brew` (CRAFT) -> `quest_shrine_brew_run` (DELIVER to `npc_jungle_shrine_keeper`) -> `quest_shrine_bundle_home` (CRAFT turn-in) | Gated behind `quest_shrine_pilgrim_word`; symmetric links updated on the existing chain end. Rewards carry the new brew, parcel and salve. The gated chain stays off a fresh board. |
| Savanna chain (3 steps) | `quest_veldt_ochre_pot` (CRAFT) -> `quest_veldt_gold_delivery` (DELIVER to `npc_savanna_veldt_herder`) -> `quest_veldt_ochre_bundle` (CRAFT turn-in) | Gated behind `quest_veldt_totem_watch`; symmetric links updated on the existing chain end. Rewards carry the new paint, parcel and tea. The gated chain stays off a fresh board. |
| Biome resources (4) | `res_verdant_resin`, `res_shrine_petal`, `res_veldt_ochre`, `res_golden_grass` | Explicit stock on `vendor_craft_shelf`; recipe inputs. |
| Consumables (4) | `tea_verdant_clear`, `salve_verdant_resin`, `tea_veldt_gold`, `paint_veldt_ochre` | Recipe outputs at hosted stations; stocked through the reachable category-3 vendors (`general_store` and `potions`). |
| Parcel items (2) | `item_verdant_shrine_parcel`, `item_veldt_ochre_parcel` | Quest rewards and delivery items for the DELIVER objectives. |
| Recipes (4) | `recipe_verdant_resin_brew` (station 3), `recipe_verdant_resin_salve` (station 2), `recipe_veldt_gold_tea` (station 3), `recipe_veldt_ochre_paint` (station 2) | Workbench and cauldron hosts exist; inputs, outputs and byproducts resolve. |
| Vendor stock | `vendor_craft_shelf` | Catalog rows for the four new biome resources (the shelf stocks craft-loop inputs only); hosted by the Haven and Nexus merchants. |

## Graph and pins

- Regenerated `src/data/godot_data.json` with `bun run sync:data`.
- Merged `cairn` `a5b71a22` (swamp causeway and glider leaf pins) into the branch.
- Codex graph after the base merges: 62 families, 1680 records, 6680 edges,
  109 orphans/leaves, 0 dangling.
- `scripts/test_codex_graph.mjs`: totals updated to 1680 records / 6680 edges,
  family hash updated to
  `6db1d54d63b5f43bde95924efa06533830d83dfdc366eb9756e081d1b9a1a504`.
- `game/tests/test_world_place_stories.gd`: placed main-world offering NPC pin
  updated to 39 (36 after the merged swamp NPC, plus the two new local NPCs,
  plus the Emberreach Archward).
- `game/tests/test_npc_anim_roots.gd`: NPC registry count pin updated to 40.
- No new accessories or rings, so `probe_gear_library.gd` is unchanged.

## Gates run

- Focused Godot gates: 19 passed, 0 failed (`test_content_reachability`,
  `test_data_naming_lint`, `test_quest_completability`, `test_item_catalog`,
  `test_offering_doors`, `test_world_quests`, `test_world_boards_and_lore`,
  `test_world_place_stories`, `test_world_copy_receipt`,
  `test_world_next_place_return`, `test_content_ref_integrity`,
  `test_data_family_parity`, `test_title_grant_parity`,
  `test_data_graph_receipt`, `test_data_graph_walker`, `test_npc_anim_roots`,
  `probe_gear_library`, `test_quest_bridge_coverage`, `test_quest_availability`).
- `bun run test:codex-graph`: 17 passed, 0 failed.
- `bun run check:data`: OK (web mirror current, 109 leaves).
- `bun run verify:codex`: 19 passed, 0 failed.
- `bun run check:docs-graph`: OK.
- `bunx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass.
- `scripts/tasks_gate.sh`: PASS.

## Notes for the board

- No new gates; only the content records, their doors, and the required count
  and graph pins changed. The new quests use the ride-forever `max_level = 100`
  sentinel.
- CI pin fix: the craft shelf stocks recipe inputs only, so consumables and
  parcels were removed from it (consumables remain on category-3 vendors,
  parcels are quest rewards); the new quests moved from `max_level = 20` to the
  ride-forever sentinel. `test_level_curve` and `probe_crafting_ui` re-run green.
- Live client/browser was skipped.
