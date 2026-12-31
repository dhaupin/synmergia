### Added

- **Four round 19 residents get walk-next hints (T154).** Corin the Moor
  Keeper (`gull_moor_keeper_talk`), Nessa the Cairn Watcher
  (`gull_cairn_watcher_talk`), Bran the Gateward
  (`highlands_gateward_talk`) and Ysolde the Stair Keeper
  (`highlands_stair_keeper_talk`) gain a `Where should I walk next?` choice,
  own-voice `some` / `none` rows on node 2, and a `hint_return = "arrived"`
  callback on node 0 at priority 3 naming `{hinted_place}` and
  `{hinted_detail}`. The lines use `DataService.next_unwalked_hint()`, so
  they agree with the cards, Chronicle and Codex, and each callback fires
  once per choice.
- **Four more place stories (T154).** The world now has 11 story-bearing
  places and 18 beats. Three new biome residents reuse existing models,
  icons and scene and are placed by the zone-anchor sweep:
  - `zone_biome_jungle_shrine`: `npc_jungle_shrine_keeper` (Oren, the Shrine
    Keeper) -> `jungle_shrine_keeper_talk` node 1, The Verdant Shrine.
  - `zone_biome_savanna_totem`: `npc_savanna_veldt_herder` (Sefa, the Veldt
    Herder) -> `savanna_veldt_herder_talk` node 1, The Golden Veldt Totem.
  - `zone_biome_taiga_stela`: `npc_taiga_stela_trapper` (Torv, the Stela
    Trapper) -> `taiga_stela_trapper_talk` node 1, The Frostpine Stela.
  - `zone_biome_tundra_cairn`: High Tarn Stair Keeper
    (`highlands_stair_keeper_talk` node 3, choice `What is the Pale Cairn?`),
    told by the nearest resident because the lore says no one stays on the
    plateau.

### Changed

- **NPC placement:** `SpawnService.spawn_all_offering_npcs()` now anchors
  every main-world zone body with a seat frame on `zone_seat_dir *
  world_radius` and `bind_point + spawn_offset`, the waypoint landing law.
  Old Brack, Mag the Salvor and all Haven/Nexus offering NPCs now stand
  inside their own zone discs near the landing, not on the atlas landmark.
  The temporary `NPCData.zone_anchor` field was removed. The landmark stays
  only as a fallback for a zone with no seat frame, and the underworld Deep
  Warden is still spawned by his own globe scene.
- **Dialogue variants:** 12 new rows (some/done/hint_back for the four
  residents); variant count 143 -> 155, speakers 20 -> 24, opening rows 59 ->
  63, non-opening rows 84 -> 92. `test_dialogue_weather_variants.gd` pins
  the new texts.
- **Graph, mirror and receipts:** relations keep 58 families, 130 edges + 3
  path, 0 baselines, 104 leaves, 0 dangling; no new leaf. Codex graph is now
  1484 records / 3942 edges with hash
  `e3e2bb7fdf142458f77f08efa47f080b9549329cc00cc3d0e8a0ab0732d68cd7` and 18
  pinned place links. `src/data/godot_data.json` resynced (27 NPCs, 27
  dialogue trees, 155 variants). `test_world_place_stories.gd` now checks all
  26 main-world offering NPC seats and walks, all 18 beats, all 11 callbacks,
  the four new resident hint rows, and every resident story through
  `on_interact` and `DialogService`. Pins updated in
  `test_world_next_place_speech.gd`, `test_world_next_place_return.gd`,
  `test_world_copy_receipt.gd`, `test_npc_anim_roots.gd`,
  `scripts/test_codex_graph.mjs` and the `[world]` note in
  `scripts/testsets.conf`.
