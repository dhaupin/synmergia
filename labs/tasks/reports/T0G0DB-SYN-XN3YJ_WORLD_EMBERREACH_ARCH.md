# T0G0DB-SYN-XN3YJ -- world lane round 29: Emberreach Arch hub, badlands heat and Maren loop close

Task key: `T0G0DB-SYN-XN3YJ`. Branch `freebuff/t0g0db-syn-xn3yj` off `cairn`.
PR into `cairn`, merged when head checks are green.

## The gap the data pointed at

BADLANDS (`landmark_biome_badlands_arch` / `zone_biome_badlands_arch`, The
Emberreach Arch) already had a zone, landmark, world-content lore row and one
place voice (the Savanna veldt herder), but no NPC of its own, no notice board,
no mail post, no readable note and no quest chain. The Drowned Causeway hub
from round 28 left one loop open: Maren the Fieldward never acknowledged Nell
or the causeway she sends the player toward. This round finishes the Emberreach
Arch to Causeway parity, adds two authored badlands-only flourishes, and closes
Maren's loop.

## What shipped

| Family | Change |
|---|---|
| zones | `zone_biome_badlands_arch.tres` now lists `npcs = ["npc_emberreach_archward"]` |
| notice_boards | `notice_board_badlands_arch.tres` ("Emberreach Arch Notice Board", offset `(12, 0, -10)`) |
| lore_sources | `lore_badlands_arch_note.tres` ("Note at the Emberreach Arch", ties to Corren and the first quest, offset `(7, 0, -13)`) |
| mail_posts | `mail_post_emberreach_arch.tres` ("Emberreach Arch Letter Post", offset `(16, 0, -14)`) |
| npc | `npc_emberreach_archward.tres` ("Corren, the Archward", zone `zone_biome_badlands_arch`, spawn offset `(4, 0, 2)`, dialogue + 3 quest includes) |
| dialogues | `emberreach_archward_talk.tres` (9 nodes; node 1 place beat naming the sandstone arch, boundary and Sun Pans; offer/turn-in for all three steps) |
| quests | `quest_arch_hound_clearing` (KILL `mirage_hound` x2, 60 g / 150 xp), `quest_arch_red_seam` (COLLECT `res_iron_ore` x2, 70 g / 170 xp), `quest_arch_salt_word` (TALK `npc_sun_pans_saltwright`, 100 g / 250 xp, `potion_health_small`, Human Alliance +25) |
| harvest_nodes | `node_emberreach_iron_seam` on `zone_biome_badlands_arch`, item `res_iron_ore`, loot `loot_pan_dust`, offset `(26, 0, -18)`, quantity 2, respawn 240 s |
| world law | new `game/core/world/biome_hazard.gd`: BADLANDS authors heat at 1.0 dps; `PlayerBase.tick_biome_hazard` is called from `GlobePlayer._physics_process` and routes through `take_damage` / `WorldHazard` ward |
| dialogue loop | `meadowhaven_fieldward_talk.tres` gains root choice "Any word from the Drowned Causeway?" and node 10 acknowledging Nell and the causeway |

The chain hooks into the existing Sun Pans chain by ending at TALK
`npc_sun_pans_saltwright` (Halim the Saltwright), matching the Causeway chain's
shape (kill, collect, talk with a potion and faction reward).

## Tests and receipts

- New `test_biome_hazard.gd`: biome hazard map, arch dir resolves heat,
  fractional heat accumulator, `WorldHazard` mitigation with a ward stub, real
  `PlayerBase.tick_biome_hazard`, and harvest row/install through
  `HarvestService`; added to `scripts/testsets.conf` under `[world]`.
- `test_harvest_nodes.gd`: third row pinned (zone, item, loot table), install
  count >= 3, second install `already == 3`.
- `test_world_quests.gd`: `emberreach_arch` chain spec added; 30 -> 33 quests
  (ten -> eleven chains).
- `test_world_boards_and_lore.gd`: boards/sources/posts 12 -> 13; badlands arch
  in the chain-names-lore-source map.
- `test_world_place_stories.gd`: new Archward beat (node 1, 2-4 lines, place
  detail), resident speaker entry, badlands arch moves from single-voice to
  two-voice places, offering NPC pin 36 -> 37, beats 27 -> 28.
- `test_npc_anim_roots.gd`: NPC registry 37 -> 38.
- `scripts/test_codex_graph.mjs`: totals 1,656 records / 6,355 edges / 109
  orphans / 109 leaves, new family hash `b6e22762...`, new place beat link.
- Docs: `labs/prd-terrain-aaa.md`, `labs/prd-codex.md`,
  `labs/prd-data-graph.md`, `labs/prd-tres.md`, plus changelog fragment
  `changelog.d/T0G0DB-SYN-XN3YJ-world-emberreach-arch.md`.

## Graph regen (tresridge 1.2.0)

Declaration unchanged: 62 families, 145 edges + 4 path + 1 deep = 150, 0
baselines, 109 declared leaves. Codex graph after regen: 62 families, **1,656
records** (+8: 3 quests, 1 dialogue, 1 NPC, 1 notice board, 1 lore source, 1
mail post), **6,355 Codex edges**, 109 orphans, 109 leaves, 0 dangling. Family
table hash `b6e22762324795d0f33af5713ac05e5e43a394c4588bcd88a11318e9a6c30fd4`.
`sync_godot_data.ts`: mirror current (notice boards 13, lore sources 13, mail
posts 13, npcs 38, quests 91, dialogues 38, zones 20). Leaf manifest:
109/109/109, all readers boot-reachable. Tresridge lint: 62 families, 1,656
records, 6,226 edges, 0 violations, 0 warnings. Graph --against: 0 added, 0
removed, 2 changed (pre-existing residue entries), 1 not inferable.

## Gates run

- Godot import: pass.
- Focused Godot tests (all pass): `test_biome_hazard`, `test_harvest_nodes`,
  `test_world_quests`, `test_world_boards_and_lore`,
  `test_world_place_stories`, `test_npc_anim_roots`,
  `test_world_copy_receipt`, `test_world_lore_receipt`,
  `test_world_lore_reader`, `test_world_quest_finding`, `test_biome_sites`,
  `test_data_naming_lint`, `test_content_reachability`,
  `test_content_ref_integrity`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_quest_accept_law`,
  `test_world_lore_speakers`, `test_biome_bands`, `test_zone_geometry`,
  `test_world_map`, `test_map_landmark_wiring`, `test_landmark_catalog`.
- Node gates: `test:codex-graph` 17 passed / 0 failed; `verify_codex` 19/0;
  `sync_godot_data.ts --check` current; `check_leaf_manifest.mjs` ok
  (109/109/109); `check_data_graph_docs.mjs` OK; `tsc --noEmit` 0;
  `check_docs_links.py` OK; `task_ids.py check` ok.
- `scripts/godot_test_runner.sh --lint-sets`: OK (870 names declared, 916
  runnable, 46 pinned untriaged).
- Tresridge lint: 62 families / 1,656 records / 6,226 edges, 0 violations,
  0 warnings.
- `sh scripts/tasks_gate.sh`: PASS.

Note: `test_story_splash` keeps its pre-existing `ZONE_LINES` script error
reported in earlier rounds; no splash asset or `ZONE_KEYS` entry changed here.

## What was not checked

Live client was skipped: no rendered walkthrough or screenshots. The hub's
data doors, heat hazard and harvest row were verified headless only.

## Suggested check in a live client

1. Travel to The Emberreach Arch (`zone_biome_badlands_arch`): Corren, the
   Archward stands near the span; the notice board, note and letter post are
   present around the site.
2. Stand in the BADLANDS biome and confirm fractional heat damage ticks; wear a
   heat tablet and confirm the ward reduces it; leave the biome and confirm the
   ticks stop.
3. Read the notice board and note, talk to Corren, run the three-step chain and
   turn in `quest_arch_salt_word` to Halim at the Sun Pans; ask Maren in
   Meadowhaven for word from the Drowned Causeway.
