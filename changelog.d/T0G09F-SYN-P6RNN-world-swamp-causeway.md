# T0G09F-SYN-P6RNN -- world lane round 28: the Drowned Causeway, a finished swamp biome site

- **site:** added `landmark_biome_swamp_causeway` and `zone_biome_swamp_causeway`
  on a real SWAMP sample at dir `(0.927186, 0.363125, -0.092008)` (8.0 m above
  sea, 2.9 km from the nearest biome site, 7.7 km from spawn). SWAMP was the
  last reachable climate band with no authored place; the zone claims no biome
  (harvest ownership stays with `zone_starter_plains`) and carries its own
  ambient colour.
- **landmark + flora/ambience:** new `swamp_causeway` kind in
  `entities/biome_landmark.gd` (stone abutment, timber piles, split plank deck,
  reed clumps, waymarker post and amber lantern; 5 palette materials, 6.9 m
  tall) with a marsh flora dress row in `GlobeWorld._dress_biome_landmarks`
  (broadleaf, fern, mushroom, mycelium, tallgrass, log, lichen, bush); added
  `zone_biome_swamp_causeway` to `SplashBanner.ZONE_KEYS`, the `drowned_causeway`
  prompt to `scripts/gen_story_art.py`, and the generated splash/archive webp.
- **lore + hub:** `lore_zone_biome_swamp_causeway` in
  `world_content_main.tres`; `notice_board_swamp_causeway.tres`,
  `mail_post_drowned_causeway.tres`, `lore_swamp_causeway_note.tres`,
  `npc_swamp_causeway_warden.tres` ("Nell, the Fen Warden") and
  `swamp_causeway_warden_talk.tres` (with a place story beat at node 1).
- **quests:** `quest_mire_polyp_clearing` (KILL `gloam_polyp` x2, 60 g / 150 xp),
  `quest_mire_caps_shade` (COLLECT `res_mooncap` x2, 70 g / 170 xp),
  `quest_mire_word_fieldward` (TALK `npc_meadowhaven_fieldward`, 100 g / 250 xp,
  `potion_health_small`, Human Alliance +25) -- linked by
  `next_quest_id` / `previous_quest_id` / `required_quests`.
- **receipts:** updated `test_biome_sites` (six sites), `probe_biome_landmark`
  (new kind dir), `test_world_lore_receipt` (28 rows / main 17),
  `test_world_lore_reader` (20 zones / 28 places), `test_world_boards_and_lore`
  (12 boards/sources/posts and chain tie), `test_world_place_stories`
  (27 beats, 35 offering NPCs, resident speaker), `test_world_quests`
  (10 chains / 30 quests), `test_world_copy_receipt` (new landmark pin),
  `test_story_splash` (20 zones), `scripts/test_codex_graph.mjs` (totals,
  family hash, 28 places, new beat).
- **graph:** declaration 62 families, 145 edges + 4 path + 1 deep = 150 and 109
  leaves; Codex graph 62 families / 1,631 records / 6,034 edges / 109 orphans /
  109 leaves / 0 dangling / 0 baselines; leaf manifest 109/109/109 (six
  glider ModelData rows from the merged glider-art change declared leaves);
  tresridge lint 62 families / 1,631 records / 5,917 edges, 0 violations,
  0 warnings.
- **not verified:** live client walkthrough / rendered frames (headless gates
  and static art check only).
