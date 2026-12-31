# T0G0G9-SYN-GZ8M8 -- DATA content depth: Pale Cairn and Frostpine Stela local vendors, biome goods and EXPLORE/USE_ITEM chains

Task key: `T0G0G9-SYN-GZ8M8`. Branch `freebuff/data-r13` off `cairn`
`28a9cf7e` (after PR #509), merged through `cairn` `f9814757` (PR #507, #512,
#514, #515, #517). PR #519 into `cairn`.

The round asked for the remaining thin hubs and biomes that still lacked a
local vendor, a chain or a resource. The newly filled Verdant Shrine and
Golden Veldt were left alone. The two targets were The Pale Cairn (tundra,
which started with no NPC, board, chain or resource) and The Frostpine Stela
(taiga, which had Torv and his chain but no local vendor or biome resource).
Both chains use EXPLORE and USE_ITEM objectives, neither of which was used in
rounds 11 or 12.

Pale Cairn was finished by world round 30 (PR #515) while this branch was in
flight. This branch integrates with #515: Sela the Cairn Keeper, the notice
board, the Pale Cairn note and the letter post come from #515, and this round
adds Halla as the local vendor NPC and supplier with its own EXPLORE/USE_ITEM
chain, placed clear of Sela. No hub records are duplicated.

## What shipped

| Kind | Records | Doors |
|---|---|---|
| Local NPC + dialogue | `npc_pale_cairn_factor` (Halla, the Cairn Factor), `pale_cairn_factor_talk` | Stands in `zone_biome_tundra_cairn` at `spawn_offset = Vector3(-5, 0, 3)`; added to the zone roster beside `npc_tundra_cairn_keeper`; spawned and walked to in `test_world_place_stories`. Dialogue carries OPEN_SHOP for `vendor_pale_cairn`, GIVE_QUEST and COMPLETE_QUEST actions for every step. |
| Local NPC + dialogue | `npc_stela_provisioner` (Sella, the Stela Provisioner), `stela_provisioner_talk` | Stands in `zone_biome_taiga_stela` at `spawn_offset = Vector3(4, 0, -3)`; added to the zone roster; spawned and walked to in `test_world_place_stories`. Dialogue carries OPEN_SHOP for `vendor_frostpine_stela`, GIVE_QUEST and COMPLETE_QUEST actions for every step. |
| Pale Cairn chain (3 steps) | `quest_cairn_boundary_walk` (EXPLORE `zone_biome_taiga_stela`) -> `quest_cairn_hearth_dose` (USE_ITEM "Pale Cairn Hearth Tea") -> `quest_cairn_cairn_shadow` (EXPLORE `zone_dark_highlands`) | Ungated first step at level 1; later steps require the previous quest; rewards 55/65/90 gold, 130/150/210 xp and one `tea_pale_cairn`. |
| Frostpine Stela chain (3 steps) | `quest_stela_tar_sample` (USE_ITEM "Stela Pine Salve") -> `quest_stela_boundary_walk` (EXPLORE `zone_biome_tundra_cairn`) -> `quest_stela_tea_check` (USE_ITEM "Stela Pine Tea") | Ungated first step at level 1; later steps require the previous quest; rewards 60/70/85 gold, 140/160/195 xp and one `res_frostpine_resin`. |
| Vendor stock | `vendor_pale_cairn` (Pale Cairn Outfitter), `vendor_frostpine_stela` (Frostpine Stela Stores) | `stock_mode = "by_item_id"`, daily restock. Pale Cairn stocks 12 Cairn Root, 6 Hearth Tea, 10 timber, 4 small health potions. Frostpine Stela stocks 12 Frostpine Resin, 5 Stela Pine Salve, 5 Stela Pine Tea, 10 timber, 4 small health potions. |
| Biome resources (2) | `res_cairn_root`, `res_frostpine_resin` | Category 4 resources with positive vendor buy prices; the new consumables use them as their local goods. |
| Consumables (3) | `tea_pale_cairn` (Vitality +8, 45 s), `salve_stela_pine` (Vitality +6, 60 s), `tea_stela_pine` (Wisdom +8, 45 s) | Real buff effects, stack size 10, required level 5; the USE_ITEM chain steps match their display names and ids. |
| Pale Cairn integration | Existing `npc_tundra_cairn_keeper`, `notice_board_tundra_cairn`, `lore_tundra_cairn_note`, `mail_post_pale_cairn` from #515 | Reused in place of separate Pale Cairn hub records; the zone roster now holds both the keeper and the factor, and `test_world_boards_and_lore` keeps the board-to-keeper dialogue tie. |

## Graph and pins

- Final `bun run sync:data` after merging #515.
- Codex graph: 62 families, 1705 records, 7077 edges, 109 orphans/leaves, 0
  dangling.
- `scripts/test_codex_graph.mjs`: totals updated to 1705 records / 7077 edges,
  family hash updated to
  `aa4cede3c0e237e33399c5675e34d79432eb3873beef3dd4ee57ccfe50065904`, while
  keeping #515's wolf panel pin and Pale Cairn place beat.
- `game/tests/test_world_quests.gd`: kept #515's tundra keeper chain and added
  the two three-step EXPLORE/USE_ITEM chains (14 chains / 42 quests); extended
  `_quest_type_const` with USE_ITEM, handled record_id-vs-display-name
  expectations, verified USE_ITEM item resolution and fired real
  `InventoryService.item_used` events.
- `game/tests/test_world_boards_and_lore.gd`: kept #515's 14 boards / 14 lore
  sources / 14 mail posts and its Pale Cairn board-to-keeper dialogue tie; no
  duplicate hub records added.
- `game/tests/test_world_place_stories.gd`: kept #515's Pale Cairn two-voice
  beat and placed main-world NPC pin updated to 42.
- `game/tests/test_npc_anim_roots.gd`: NPC registry count pin updated to 43.
- `game/tests/test_data_naming_lint.gd`: consumables included in the item
  display-name set, and objective type 7 (USE_ITEM) validated for target and
  record id.

## Gates run

- Focused Godot gates: 19 passed, 0 failed (`test_content_reachability`,
  `test_data_naming_lint`, `test_quest_completability`, `test_item_catalog`,
  `test_offering_doors`, `test_world_quests`, `test_world_boards_and_lore`,
  `test_world_place_stories`, `test_world_copy_receipt`,
  `test_world_next_place_return`, `test_content_ref_integrity`,
  `test_data_family_parity`, `test_title_grant_parity`,
  `test_data_graph_receipt`, `test_data_graph_walker`, `test_npc_anim_roots`,
  `probe_gear_library`, `test_quest_bridge_coverage`,
  `test_quest_availability`).
- `bun run test:codex-graph`: 17 passed, 0 failed.
- `bun run check:data`: OK (web mirror current, 109 leaves).
- `bun run verify:codex`: 19 passed, 0 failed.
- `bun run check:docs-graph`: OK.
- `bunx tsc --noEmit`: pass.
- `python3 scripts/check_docs_links.py`: pass (515 files).
- `scripts/tasks_gate.sh`: PASS.

## Notes for the board

- No new gates; only content records, their doors and the required count and
  graph pins changed. The new quests use the ride-forever `max_level = 100`
  sentinel.
- `#515` arrived on `cairn` while this branch was in flight; the Pale Cairn
  vendor and its chain were kept and the duplicate board/lore/mail records
  were dropped in favour of #515's, with the factor moved to a separate spawn
  offset.
- Live client/browser was skipped.
