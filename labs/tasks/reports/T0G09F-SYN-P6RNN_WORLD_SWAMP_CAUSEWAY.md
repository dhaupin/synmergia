# T0G09F-SYN-P6RNN -- world lane round 28: swamp biome site (The Drowned Causeway)

Task key: `T0G09F-SYN-P6RNN`. Branch `freebuff/t0g09f-syn-p6rnn` off `cairn`.
PR into `cairn`, merged when head checks are green.

## The gap the data pointed at

SWAMP (TerrainGen biome id 6) became reachable in round 15, ships a world-content
biome row, a harvest owner (`zone_starter_plains`) and broadleaf flora drift, yet
had no authored site, landmark, zone, lore row, NPC, board or quest anywhere.
The other five biome sites were built in round 15; three of them (jungle,
savanna, taiga) are full hubs, and the two remaining ones (tundra, badlands)
carry their landmark, zone and lore row. SWAMP was the last reachable climate
band with zero authored place. This round finishes it through the same
families and doors as the other hubs.

## What shipped

| Family | New record(s) |
|---|---|
| landmarks | `landmark_biome_swamp_causeway` ("The Drowned Causeway", `kind = 7`, `dir = (0.927186, 0.363125, -0.092008)`) |
| zones | `zone_biome_swamp_causeway` (seat = landmark dir, radius 300, safe/open/main, no biome claim, own ambient colour, one NPC) |
| world_content (main lore) | `lore_zone_biome_swamp_causeway` ("The Drowned Causeway": overview, people, first_sight, history, hook) |
| notice_boards | `notice_board_swamp_causeway` |
| lore_sources | `lore_swamp_causeway_note` ("Note Left at the Drowned Causeway", ties to the first quest and Nell, names both) |
| mail_posts | `mail_post_drowned_causeway` |
| npc | `npc_swamp_causeway_warden` ("Nell, the Fen Warden", placed in the zone, dialogue + quest includes) |
| dialogues | `swamp_causeway_warden_talk` (9 nodes: place beat at node 1, offer/turn-in for all three steps) |
| quests | `quest_mire_polyp_clearing` (KILL `gloam_polyp` x2), `quest_mire_caps_shade` (COLLECT `res_mooncap` x2), `quest_mire_word_fieldward` (TALK `npc_meadowhaven_fieldward`; potion + Human Alliance +25) |

Site grounding: the dir resolves SWAMP on the shipped seed, sits 8.0 m above
sea, 2.9 km from the nearest existing biome site and 7.7 km from the spawn
plaza; the harvest owner is still `zone_starter_plains`. `test_biome_sites`
now checks six sites.

Landmark model and flora/ambience: `entities/biome_landmark.gd` gains the
`swamp_causeway` kind (palette, seed 89, deterministic ~6.9 m model: stone
abutment, timber piles, split deck, fallen plank, reed clumps, waymarker post
and amber lantern). `GlobeWorld._dress_biome_landmarks` gives it a marsh mix
(broadleaf, fern, mushroom, mycelium, tallgrass, log, lichen, bush) through
`PropLayer.place_detail`. `SplashBanner.ZONE_KEYS` and `scripts/gen_story_art.py`
gain `drowned_causeway`; generated `splash_drowned_causeway.webp` and archived
`zone_drowned_causeway.webp` (+ manifest item).

Every record reaches a real door: the zone loads through DataService/ZoneManager,
the landmark through the atlas / world map / minimap atlas / globe landmark
placement, the lore row through `get_lore_for_zone` / the arrival card /
Chronicle-Codex places / the dialogue place beat, the board through
`NoticeBoardLaw.entries_for` / `NoticeBoardUI`, the mail post and lore note
through `ReadableProp` to `MenuManager.open_mail` / `LoreUI`, the NPC through
the SpawnService offering sweep and `on_interact`, and the chain through
`QuestService`, the giver dialogue and its rewards.

## Tests and receipts

- `test_biome_sites.gd`: SITES now lists six sites (adds
  `landmark_biome_swamp_causeway` / `zone_biome_swamp_causeway` / SWAMP).
- `probe_biome_landmark.gd`: DIRS adds the new kind dir; B1-B5 build the
  new model automatically via `BL.KINDS`.
- `test_world_lore_receipt.gd`: LORE_PINS + Drowned Causeway, main 16 -> 17,
  total 27 -> 28.
- `test_world_lore_reader.gd`: ZONE_COUNT 19 -> 20, PLACES_TOTAL 27 -> 28.
- `test_world_boards_and_lore.gd`: boards/sources/posts 11 -> 12 and the new
  hub is in the chain-names-lore-source map.
- `test_world_place_stories.gd`: new beat (node 1, 2-4 lines, place detail),
  SINGLE_VOICE_PLACES adds the zone, RESIDENT_SPEAKERS adds Nell, offering
  NPC pin 34 -> 35 (36 after the merged data-depth change); beats 26 -> 27.
- `test_world_quests.gd`: `drowned_causeway` chain added; 27 -> 30 quests.
- `test_world_copy_receipt.gd`: landmark description pin for the new landmark.
- `test_story_splash.gd`: zone key count 19 -> 20.
- `scripts/test_codex_graph.mjs`: totals 1,648 / 6,215 / 109 orphans / 109
  leaves, new family-table hash `b9fc3f29...`, orphan/leaf hashes, place rows
  28, new place beat link.
- Docs: `labs/prd-terrain-aaa.md`, `labs/prd-codex.md`,
  `labs/prd-data-graph.md`, `labs/prd-tres.md`, plus changelog fragment
  `changelog.d/T0G09F-SYN-P6RNN-world-swamp-causeway.md`.

## Graph regen (tresridge 1.2.0)

Declaration: 62 families, 145 edges + 4 path + 1 deep = 150, 0 baselines,
109 declared leaves (103 + the six glider ModelData rows that arrived from the
merged glider-art change, declared leaves with reader
`GliderVisual.model_for`). Codex graph after regen: 62 families, **1,648
records** (1,615 at round start; +10 swamp rows, +6 merged glider rows and +17
merged data-depth rows), **6,215 Codex edges** (5,894 at round start, 5,902 at
the first merged base), 109 orphans, 109 leaves, 0 dangling. Family table hash
`b9fc3f2975773973fa2433f77dbb5546e820433139c5f7e495c592cf26ca6ec7`
(merged data-depth base was `b9bcbdbb...`). `sync_godot_data.ts`: mirror
current (zones 20, landmarks 15, notice boards 12, lore sources 12, mail posts
12, npcs 37, quests 88, dialogues 37, world_content 5, models 120). Leaf
manifest: 109 manifest / 109 declared / 109 graph orphans, all readers
boot-reachable. Tresridge lint: 62 families, 1,648 records, 6,092 edges, 0
violations, 0 warnings.

## Gates run

- Godot import: pass.
- Focused Godot tests (all pass): `test_content_reachability`,
  `test_npc_anim_roots` (NPC registry pin 35 -> 37 after merged rows),
  `test_glider_visual`, `probe_biome_landmark`,
  `test_biome_sites`,
  `test_world_lore_receipt`, `test_world_lore_reader`,
  `test_world_boards_and_lore`, `test_world_quests`,
  `test_world_place_stories`, `test_world_copy_receipt`, `test_story_splash`,
  `test_data_naming_lint`, `test_quest_accept_law`, `test_world_quest_finding`,
  `test_zone_geometry`, `test_world_lore_speakers`, `test_biome_bands`,
  `test_swamp_biome`, `test_world_biome_records`, `test_prop_biome_dress`,
  `test_data_graph_receipt`, `test_data_graph_walker`, `test_prop_batch`,
  `test_dress_merge`, `test_world_map`, `test_map_landmark_wiring`,
  `test_landmark_catalog`, `test_globe_concord_loop`, `test_first_hour`.
- Node gates: `test:codex-graph` 17 passed / 0 failed; `verify_codex` 19/0;
  `sync_godot_data.ts --check` current; `check_leaf_manifest.mjs` ok
  (109/109/109); `check_data_graph_docs.mjs` OK; `tsc --noEmit` 0;
  `check_docs_links.py` OK; `task_ids.py check` ok.
- `scripts/godot_test_runner.sh --lint-sets`: OK (852 names, 911 runnable, 59
  pinned untriaged).
- Tresridge lint: 62 families / 1,648 records / 6,092 edges, 0 violations,
  0 warnings.
- `sh scripts/tasks_gate.sh`: PASS.

Note: `test_story_splash` reports the pre-existing `ZONE_LINES` script error
after its count and art checks (it did before this change too); the runner
reports PASS and the new splash texture resolves.

Merged `origin/cairn` (through `c2bf351b`) into the branch before merge:
resolved task-store, mirror and `scripts/test_codex_graph.mjs` conflicts, re-ran
graph regen (merged graph 62 families / 1,648 records / 6,215 edges / 109
leaves; lint 62 families / 1,648 records / 6,092 edges, 0 violations; the new
`test_content_reachability` gate passes with the added records, and the merged
`test_npc_anim_roots` pin is 37 NPCs).

## What was not checked

Live client was skipped: no rendered walkthrough or screenshots. The new
landmark and its flora dress were verified headless (geometry, palette,
determinism, placements); the splash art was viewed as a static webp only.

## Suggested check in a live client

1. Travel to The Drowned Causeway (SWAMP site, `(0.927186, 0.363125, -0.092008)`):
   arrival card shows the authored title/first-sight line and splash, the
   timber causeway model and marsh flora dress stand at the seat.
2. Read the notice board and the note at the waymarker post; talk to Nell, the
   Fen Warden, and run the three-step chain through turn-in.
3. Check the letter post opens Mail, the board lists the chain, and the zone is
   in the Chronicle/Codex places list with its own lore row.
