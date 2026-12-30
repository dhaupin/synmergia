### Added

- **Root Camp, Gull Island and Dark Highlands get place stories from two
  speakers each (T152).** Six new own-voice 2-4 line beats on new nodes
  reached from node 0 of existing trees, each carrying `place_id` and stating
  only facts from the real `ZoneData` and `world_content` lore records:
  - Root Camp (`zone_deep_root_camp`): Deep Warden
    (`deep_warden_greeting` node 13) and Herbalist
    (`village_herbalist_intro` node 13).
  - Gull Island (`zone_gull_island`): Old Brack (`sundered_ferry_talk` node
    10) and Haven Tidewright (`tidewright_fenwick_intro` node 6).
  - Dark Highlands (`zone_dark_highlands`): Concord Herald
    (`concord_herald_intro` node 6) and Strand Keeper
    (`strand_keeper_greeting` node 8).
- **All seven walk-next hint callbacks now name a true place detail.** Old
  Brack (`variant_ferryman_hint_back`, `variant_ferryman_hint_back_b`) and
  the Haven Jeweler (`variant_jeweler_hint_back`,
  `variant_jeweler_hint_back_b`) join the `{hinted_detail}` pattern through
  `DataService.get_place_detail()`. The other five callbacks are unchanged.

### Changed

- **Dialogue trees** `deep_warden_greeting.tres`, `village_herbalist_intro.tres`,
  `sundered_ferry_talk.tres`, `tidewright_fenwick_intro.tres`,
  `concord_herald_intro.tres` and `strand_keeper_greeting.tres` gain the new
  choices and appended place-beat nodes.
- **Graph:** `dialogues.nodes.place_id` edges regenerate unchanged in shape
  (58 families, 130 edges + 3 path, 0 baselines, 104 leaves, leaf manifest
  104/104); all ten place beats resolve to real zones in the codex graph.
- **Receipt and pins:** `game/tests/test_world_place_stories.gd` extended
  with the six new beats, the two-voices-per-place check and all-seven
  callback detail check; updated `test_dialogue_weather_variants.gd`,
  `test_world_next_place_return.gd`, `test_world_copy_receipt.gd`,
  `test_world_lore_receipt.gd`, `scripts/test_codex_graph.mjs` (1458 records,
  3755 edges, extended place links) and the synced web mirror
  `src/data/godot_data.json`.
