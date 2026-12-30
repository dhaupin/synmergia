### Added

- **The last eight lore places get own-voice stories (T155).** The world now
  has 19 story-bearing places and 26 beats. Four new local residents reuse
  existing models, icons and scene, and each is named in its zone's `npcs`
  list:
  - `zone_starter_plains`: `npc_meadowhaven_fieldward` (Maren, the Fieldward)
    -> `meadowhaven_fieldward_talk` node 1, Meadowhaven.
  - `zone_village_center`: `npc_haven_hull_keeper` (Tamsin, the Hull Keeper)
    -> `haven_hull_keeper_talk` node 1 Haven and node 3 Haven Sandpit.
  - `zone_forest_meadow`: `npc_gloamwood_woodcutter` (Edda, the Woodcutter)
    -> `gloamwood_woodcutter_talk` node 1, Gloamwood Meadow.
  - `zone_sundered_sea`: `npc_sundered_wreck_diver` (Corwin, the Wreck Diver)
    -> `sundered_wreck_diver_talk` node 1, Sundered Sea.
- **Far-place stories use the nearest suitable speaker.** Veldt Herder
  (`savanna_veldt_herder_talk` node 3) tells The Emberreach Arch from the
  neighbouring savanna; Old Brack (`sundered_ferry_talk` node 10) tells The
  Sun Pans from the ferry moor; Concord Herald (`concord_herald_intro` node
  6) tells Nexus Central from the plaza; Haven Hull Keeper tells Haven
  Sandpit for Haven.
- **Resident walk-next hints.** The four new residents and Veldt Herder each
  gain a `Where should I walk next?` choice, own-voice `some` / `none` rows
  on node 2 using `{next_unwalked}`, and a `hint_return = "arrived"` callback
  on node 0 at priority 3 naming `{hinted_place}` and `{hinted_detail}`,
  firing once per choice and matching `DataService.next_unwalked_hint()`.

### Changed

- **Dialogue variants:** 15 new rows (some/done/hint_back for the four new
  residents and Veldt Herder); variant count 155 -> 170, speakers 24 -> 29,
  opening rows 63 -> 68, non-opening rows 92 -> 102.
  `test_dialogue_weather_variants.gd` pins the new texts.
- **Zone rosters:** `zone_sundered_sea` now lists the wreck diver, Old Brack
  and Mag the Salvor; `zone_starter_plains` and `zone_forest_meadow` name
  their one resident; `zone_village_center` adds the hull keeper.
- **Graph, mirror and receipts:** relations keep 58 families, 130 edges + 3
  path, 0 baselines, 104 leaves, 0 dangling; no new leaf. Codex graph is now
  1507 records / 4113 edges with hash
  `89327856170a0a4d8d5f114fb0cab15e4c3d398e1d8ed0f9168039fce142d671` and 26
  pinned place links. `src/data/godot_data.json` resynced (31 NPCs, 31
  dialogue trees, 170 variants). `test_world_place_stories.gd` now checks all
  30 main-world offering NPC seats and walks, all 26 beats, all 16 callbacks,
  the five new resident hint speakers, and every new story through
  `on_interact` and `DialogService`. Pins updated in
  `test_world_next_place_speech.gd`, `test_world_next_place_return.gd`,
  `test_world_copy_receipt.gd`, `test_npc_anim_roots.gd`,
  `scripts/test_codex_graph.mjs` and the `[world]` note in
  `scripts/testsets.conf`.
