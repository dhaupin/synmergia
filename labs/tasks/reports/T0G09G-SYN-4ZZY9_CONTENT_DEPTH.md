# T0G09G-SYN-4ZZY9 -- DATA content depth: Sun Pans chain, biome resources, jeweler stock and recipes

Task key: `T0G09G-SYN-4ZZY9`. Branch `freebuff/data-r11` off `cairn`
`6a7f52bd` (after PR #496, content reachability). PR #503 into `cairn`.

The round asked for authored content in the thin places, not more gate work:
one more quest chain in a hub that has none, item and recipe spread for the new
biomes and the Haven jeweler, and the dialogue/board entries that carry them.
Every new record reaches a live door in this same change.

## What shipped

| Kind | Records | Doors |
|---|---|---|
| Local NPC + dialogue | `npc_sun_pans_saltwright` (Halim the Saltwright), `sun_pans_saltwright_talk` | NPC stands in `zone_sun_pans` with `spawn_offset = Vector3(4, 0, -3)`; spawned by `spawn_all_offering_npcs` and reached on foot in `test_world_place_stories`. Dialogue has GIVE_QUEST/COMPLETE_QUEST actions for every step; NPC inline quest include lists all three. |
| Quest chain (3 steps) | `quest_pans_crust_run` -> `quest_pans_salt_road` -> `quest_pans_haven_setting` | `quest_salt_line.next_quest_id` now names `quest_pans_crust_run` and the first quest names `quest_salt_line` as `previous_quest_id` + `required_quests`; symmetric chain. Rewards: Pan-Clear Brew, Sunstone, Sunstone Ember Ring plus gold/XP. |
| Biome resources (4) | `res_pans_salt` (Pan Salt), `res_pans_sunstone` (Sunstone), `res_moon_dust` (Moonsilver Dust), `res_under_amber` (Under-Amber) | Pan Salt, Moonsilver Dust and Under-Amber are explicit stock rows on `vendor_craft_shelf` (The Salvage Shelf). Sunstone is explicit stock on `vendor_haven_jewelry`. All are recipe inputs. |
| Haven jeweler accessories (3) | `acc_ring_sunstone_ember`, `acc_necklace_moonsilver_dust`, `acc_bracelet_under_amber` | Explicit stock on `vendor_haven_jewelry`; recipe outputs; the Sunstone Ember Ring is also the chain reward. |
| Alchemy consumable (1) | `tea_pans_clear` (Pan-Clear Brew, Vitality +8 for 45s) | Recipe output at station 3 (hosted by `furn_cauldron_brew`) and category-3 door through the potions vendor; also first quest reward. |
| Recipes (4) | `recipe_sunstone_ember_ring` (station 1), `recipe_moonsilver_dust_strand` (station 2), `recipe_under_amber_bracer` (station 2), `recipe_tea_pans_clear` (station 3) | Stations 1/2/3 have live hosts; inputs, output and byproducts resolve. |
| Existing dialogue | `jeweler_haven_intro` node 1 | Names the three new bench pieces and the far-country sunstone. Node count stays 6 so the pinned tree count is unchanged. |
| Vendor stock | `vendor_haven_jewelry`, `vendor_craft_shelf` | Catalog rows for the new items above; no new vendors or offerings. |

### Why The Sun Pans

All 11 board/mail hubs already had at least one chain on `cairn`. The Sun Pans
is the remaining settled destination with a spawn table, waypoint, housing plot
and world-content lore, but no local NPC and no chain (its two remote quests
come from the Haven general merchant). The new chain is gated behind
`quest_salt_line`, so a fresh player still sees the Sun Pans notice-board state
empty and the pinned 11-board law stays intact. The zone's `npcs` roster was
deliberately not touched because `test_world_boards_and_lore` requires every
zone with an `npcs` roster to own a board; the new NPC is still placed in the
zone by `zone_id` and `spawn_offset` and is spawned and walked to by
`spawn_all_offering_npcs` (verified in `test_world_place_stories`).

## Graph and pins

- Regenerated `src/data/godot_data.json` with `bun run sync:data`.
- Codex graph: 62 families, 1632 records, 6083 edges, 103 orphans/leaves,
  0 dangling.
- `scripts/test_codex_graph.mjs`: totals updated to 1632 records / 6083 edges,
  family hash updated to
  `b9bcbdbb75fcc69308fed65b5a8b6e53559c80cbaff933d256776bfde9b86f0d`.
  Village Elder panel hash is unchanged (`8a133e...`).
- `game/tests/test_world_place_stories.gd`: placed main-world offering NPC pin
  updated from 34 to 35 for the new Saltwright.
- `game/tests/test_npc_anim_roots.gd`: NPC registry count pin updated from 35
  to 36 for the new Saltwright record.
- `game/tests/probe_gear_library.gd`: model-less ring pin updated from 10 to 11
  for the new Sunstone Ember Ring (the canon skeleton has no finger bone, so
  the ring stays model-less).
- Godot `test_data_graph_receipt` / `test_data_graph_walker` family and edge
  counts stay 62 / 150; both pass.

## Gates run

- `test_content_reachability.gd`: 33 passed, 0 failed.
- `test_data_naming_lint.gd`: 68 passed, 0 failed.
- `test_quest_completability.gd`, `test_item_catalog.gd`,
  `test_offering_doors.gd`, `test_world_quests.gd`,
  `test_world_boards_and_lore.gd`, `test_world_place_stories.gd`,
  `test_world_copy_receipt.gd`, `test_world_next_place_return.gd`,
  `test_content_ref_integrity.gd`, `test_data_family_parity.gd`,
  `test_title_grant_parity.gd`, `test_data_graph_receipt.gd`,
  `test_data_graph_walker.gd`, `test_npc_anim_roots.gd`,
  `probe_gear_library.gd`: all exit 0.
- `bun run test:codex-graph`: 17 passed, 0 failed.
- `bun run check:data`: OK (web mirror current, 103 leaves).
- `bun run verify:codex`: 19 passed, 0 failed.
- `bun run check:docs-graph`: OK.
- `bunx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass.
- `scripts/tasks_gate.sh`: PASS.

## Notes for the board

- No new gate work this round; the only test edits are the pin updates
  required by the new records (graph totals/family hash, placed-NPC count,
  NPC registry count and model-less ring count).
- No `@creadev.org/tasks` issue; the CLI behaved and `scripts/tasks_gate.sh`
  remains the gate.
- Live client/browser was skipped.
