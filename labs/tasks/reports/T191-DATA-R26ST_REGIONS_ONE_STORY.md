# T191-DATA-R26ST -- Twelve regions, one story from the data side

Round 26 DATA lane. PR #641 into `cairn`.

Base: started from `cairn` at `717a64d9` (after #636), then merged latest
`cairn` (`58414dfe` after #639, then `313d878f` after #640) into the lane.
Branch `freebuff/story-round26-regions`, implementation commit `95f2c899`.

## 1. What was checked

For each of the 12 regions in `labs/story-spine.md` sec 4:

- the local chain's turn-in fact and seat `before` / `read` / `done` lines;
- the seat's half-true local belief before its readable;
- the lore stones in the region, including the world-content `lore_zone_*`
  rows and the landmark/zone descriptions;
- the place description rows (`overview`, `history`, `people`, `first_sight`)
  and the NPC / dialogue place beats;
- the first-region (Haven) quest text a player reads, checked for facts that
  existed only in a lab doc.

The five open mysteries in `labs/prd-story.md` sec 9 were left unanswered.

## 2. Region-by-region result

| Region | Spine fact | Belief before readable | Lore stone for the fact | Contradiction fixes | New stone |
| --- | --- | --- | --- | --- | --- |
| Haven Shore | The old network expected someone; Haven is a door left unlocked. | "The hull fell here." It was placed. | New `lore_haven_shore_landing` | `lore_haven_shore_first_stone`, `world_content_main` Haven overview/history, `zone_village_center`, `haven_hull_keeper_talk` nodes 0/1, `npc_haven_hull_keeper` description/greeting, `landmark_haven_shore`, `faction_human`: removed "fallen limb/fell" and stated the hull was set down as a landing. | `lore_haven_shore_landing` |
| Nexus Central | The plaza was built to record bargains, not rule; the ledger came before any law. | "The Convergence ruled." It kept accounts. | New `lore_nexus_central_ledger_stone` | `world_content_main` Nexus overview, `zone_nexus_central`, `landmark_nexus_central`, `concord_herald_intro` node 6: "machine capital" -> "Convergence city". Vey's and Cael's pre-read rule/law lines stay as the half-true belief. | `lore_nexus_central_ledger_stone` |
| Emberreach Arch | People drew lines on a world they did not build, and the lines still hold. | "The road survey raised the arch." | `lore_emberreach_arch_boundary` already states it | None. Place text and seat lines agree. | None |
| Golden Veldt | The Convergence drew no border here and the herders kept that promise longer than any faction. | "The totem is ours." It was never anyone's. | New `lore_veldt_no_border_stone` | None. | `lore_veldt_no_border_stone` |
| Verdant Shrine | The Convergence never finished a temple; someone kept building after the Silence. | "The old stones are sacred." They are new work. | New `lore_verdant_shrine_unfinished_stone` | `verdant_shrine_warden_talk` read line now asks who kept adding stones after the old world went quiet, instead of claiming the foundation plaque says the first setting was never finished. | `lore_verdant_shrine_unfinished_stone` |
| Drowned Causeway | The fen cutters chose to leave the middle span broken; not every loss was an accident. | "The flood took it." | `lore_drowned_causeway_crossing` (fixed) | `lore_drowned_causeway_crossing`, `world_content_main` causeway history, `swamp_causeway_warden_talk` node 1: replaced "gave way in a wet spring / did not try to raise it" with the chosen break. | None |
| Sundered Strait | The route outlived the people who ran it; the schedule still holds. | "The boats stopped coming." The schedule is still posted. | `lore_sundered_strait_tide_beacon` (fixed) | `lore_sundered_strait_tide_beacon`, `world_content_main` Sundered people, `zone_sundered_sea`, `landmark_sundered_strait`: removed "last barques still route through / barque run crosses"; route keeps its posted schedule. | None |
| Gull Island | The survey was an act of care for boats that had not yet arrived; the Concord remembers who kept its marks. | "Nobody owns the island." | New `lore_gull_island_waiting_boats_plaque` | `landmark_gull_island` "held by the ferry" -> "reached only by the ferry's crossing"; `zone_gull_island` and `world_content_main` Gull people "gulls hold" -> "gulls keep". | `lore_gull_island_waiting_boats_plaque` |
| High Tarn / Home Ring | The water was counted before anyone asked who it belonged to; the cairns mark a debt of water. | "The cairns mark the road." They mark a debt of water. | New `lore_high_tarn_water_tally_stone`; Home Ring and Frostpine plaques now undercut the road belief | `lore_home_ring_saddle_stone`, `lore_home_ring_pass_cairn`, `lore_home_ring_high_shoulder_waymark`, `lore_taiga_stela_rune`: added the older water-tally cut. Read lines for Eir, Runa, Halli, Skar and Anya now say the road is not the whole count, not that the plaque says tally. | `lore_high_tarn_water_tally_stone` |
| Pale Cairn | The road is kept by everyone who walks it and by no one who owns it. | "The Horde keeps the road." Every traveller does. | New `lore_tundra_cairn_open_waymark_stone` | None; the existing traveller plaque kept its sentence and the no-owner clause now has its own stone. | `lore_tundra_cairn_open_waymark_stone` |
| Gloamwood Meadow | The Bloom is a garden-tender with no gardener; it is still working. | "The forest is sick." It is unmanaged. | New `lore_gloamwood_garden_stone` | `world_content_main` Gloamwood history: "trying to take it back" -> "growing back with no gardener to tend it". | `lore_gloamwood_garden_stone` |
| Deep Root | The network grew into the ground before it ever ran; the roots are older than the conduits; Deep Root is the thing the Bloom kept. | "The Deep Root is the Bloom." It is the thing the Bloom kept. | New `lore_deep_root_first_root_stone` | `deep_root_hearth_keeper_talk`, `deep_root_arch_keeper_talk`, `deep_root_lake_keeper_talk`: read lines no longer claim the old plaque states the network/timing fact. | `lore_deep_root_first_root_stone` |

## 3. Every changed file

New lore sources (all landmark readables, `kind = "plaque"`):

- `game/data/lore_sources/lore_haven_shore_landing.tres`
- `game/data/lore_sources/lore_nexus_central_ledger_stone.tres`
- `game/data/lore_sources/lore_veldt_no_border_stone.tres`
- `game/data/lore_sources/lore_verdant_shrine_unfinished_stone.tres`
- `game/data/lore_sources/lore_gull_island_waiting_boats_plaque.tres`
- `game/data/lore_sources/lore_high_tarn_water_tally_stone.tres`
- `game/data/lore_sources/lore_tundra_cairn_open_waymark_stone.tres`
- `game/data/lore_sources/lore_gloamwood_garden_stone.tres`
- `game/data/lore_sources/lore_deep_root_first_root_stone.tres`

Edited text:

- Lore stones: `lore_haven_shore_first_stone`, `lore_drowned_causeway_crossing`,
  `lore_sundered_strait_tide_beacon`, `lore_home_ring_saddle_stone`,
  `lore_home_ring_pass_cairn`, `lore_home_ring_high_shoulder_waymark`,
  `lore_taiga_stela_rune`.
- World content: `world_content_main` rows `lore_zone_village_center`,
  `lore_zone_nexus_central`, `lore_zone_sundered_sea`,
  `lore_zone_gull_island`, `lore_zone_biome_swamp_causeway`,
  `lore_zone_forest_meadow`.
- Zones: `zone_village_center`, `zone_nexus_central`, `zone_sundered_sea`,
  `zone_gull_island`.
- Landmarks: `landmark_haven_shore`, `landmark_nexus_central`,
  `landmark_gull_island`, `landmark_sundered_strait`.
- Faction: `faction_human` ("fallen" -> "sleeping" machine limbs).
- Dialogues: `haven_hull_keeper_talk`, `concord_herald_intro`,
  `swamp_causeway_warden_talk`, `verdant_shrine_warden_talk`,
  `high_tarn_warden_talk`, `home_ring_saddle_keeper_talk`,
  `home_ring_pass_keeper_talk`, `home_ring_shoulder_keeper_talk`,
  `taiga_stela_warden_talk`, `deep_root_hearth_keeper_talk`,
  `deep_root_arch_keeper_talk`, `deep_root_lake_keeper_talk`.
- NPC: `npc_haven_hull_keeper` description and greeting.

Gates and derived data:

- `game/tests/test_world_boards_and_lore.gd`: lore count 33 (14 hub / 19
  landmark) -> 42 (14 hub / 28 landmark).
- `game/tests/test_world_copy_receipt.gd`: pinned descriptions updated for
  the four edited landmarks and `faction_human`.
- `game/tests/test_world_place_stories.gd`: Haven beat keyword now reads
  "colossal hull" instead of "fallen limb".
- `game/data/relations.json`, `game/data/leaf_manifest.json`,
  `game/core/data/relation_families.gd`, `labs/data-authoring-baseline.md`
  regenerated with tresridge 1.2.0.
- `src/data/godot_data.json` mirror refreshed.
- `scripts/test_codex_graph.mjs`: totals now 62 families, 1822 records
  (1821 from this lane plus the new pauldrons model merged from `cairn`),
  8524 edges, 100 orphans/leaves; family-count hash now
  `83bb71c7690f33421a102fabeed1d72628e6d812be324f22a688c1ab7a915616`.

## 4. First-region doc-only check

The Haven / starter quest text was read line by line. The only spine fact that
existed only in a lab doc was `quest_hook_haven_shore`'s reaction ("The old
network expected someone, and Haven is a door left unlocked."). The new
`lore_haven_shore_landing` stone at `landmark_haven_shore` now states that fact
and the placed-hull correction in the game data. Every other Haven line that
leans on a story fact points at a readable or place row in the game (for
example `quest_forest_edge_watch` and `quest_sentinel_wake` share the Gloamwood
fact now also carried by `lore_gloamwood_garden_stone`, and `quest_tideline_kelp`
shares the Gull Island care fact now also carried by
`lore_gull_island_waiting_boats_plaque`).

## 5. Checks

- `npm run check:data` -- PASS.
- `npm run test:codex-graph` -- 18/18 PASS.
- `npm run verify:codex` -- 19/19 PASS.
- `npm run check:docs-graph` -- PASS.
- `python3 scripts/gen_icons.py --check` -- PASS (868 referenced, 0 mints).
- Focused Godot tests (10 files) -- PASS:
  `test_world_boards_and_lore`, `test_landmark_catalog`,
  `test_dialogue_quest_states`, `test_world_lore_receipt`,
  `test_content_reachability`, `test_data_naming_lint`,
  `test_world_copy_receipt`, `test_world_quests`,
  `test_world_place_stories`, `test_world_factions`.
- `sh scripts/tasks_gate.sh` and `python3 scripts/tasks_log.py index --all` --
  PASS.
