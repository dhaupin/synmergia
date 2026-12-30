### Added

- **Four landmark-story beats, each wired to a real place record (T151).**
  Deep Warden (`deep_warden_greeting` node 12) tells of the Gloamwood Depths
  (`zone_dungeon_forest_depths`), Village Elder (`village_elder_greeting`
  node 10) tells of the Haven Coliseum (`zone_arena_coliseum`), Concord
  Herald (`concord_herald_intro` node 5) tells of The Sundered Valley
  (`zone_royale_valley`), and Mag the Salvor (`sundered_salvor_talk` node 11)
  tells of The Sunken Vault (`zone_dungeon_sunken_vault`). Each is a 2-4
  line own-voice beat reached from a new choice on node 0, with a new
  optional `place_id` key on the node dict naming its place.
- **Dialogue-to-place graph edge `dialogues.nodes.place_id`.** Follows the
  `dialogue_variants.lore_zone` pattern: an optional nested edge to `zones`
  and `biomes` in `scripts/gen-relations.mjs`, regenerated into
  `relations.json`, `leaf_manifest.json` (104/104, no new leaves) and the
  generated tables/docs. All four links resolve in the codex graph.
- **Hint callbacks name a true detail of the arrived place.** New
  `DataService.get_place_detail()` derives a short clause from the place's
  own lore overview; `DialogueVariantData.resolved_text()` gains a fourth
  argument and `{hinted_detail}`, filled by `DialogService` when a
  `hint_return = "arrived"` callback fires. The Deep Warden, Village Elder,
  Concord Herald, Mag and Haven Tidewright callbacks gain the clause; Old
  Brack and the Haven Jeweler keep their round 16 rows.
- **Focused receipt `game/tests/test_world_place_stories.gd`.** Proves each
  beat resolves its ZoneData and lore row, each edge exists, all seven
  callbacks fire once per choice (five with the place detail), and the round
  16 alternates and T138 six rows stay untouched. Pinned in
  `scripts/testsets.conf` under `[world]`.

### Changed

- **Dialogue trees** `deep_warden_greeting.tres`, `village_elder_greeting.tres`,
  `concord_herald_intro.tres` and `sundered_salvor_talk.tres` gain the new
  choices and appended beat nodes. `game/core/schemas/dialogue_data.gd`
  documents the optional `place_id` node key.
- **Callback rows** `variant_warden_hint_back`, `variant_elder_hint_back`,
  `variant_herald_hint_back`, `variant_salvor_hint_back` and
  `variant_tidewright_hint_back` gain `{hinted_detail}`.
- **Tests and pins** updated: `test_dialogue_weather_variants.gd`,
  `test_world_next_place_return.gd`, `test_world_next_place_more_speakers.gd`,
  `test_world_copy_receipt.gd`, `test_data_graph_receipt.gd`,
  `test_data_graph_walker.gd`, `test_dialog_flow_live.gd` (seven replies on the
  Village Elder opening), `scripts/test_codex_graph.mjs`, and the synced web
  mirror `src/data/godot_data.json` (143 dialogue variants).
