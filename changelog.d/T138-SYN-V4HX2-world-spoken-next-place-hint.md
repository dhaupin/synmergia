### Added

- **Three speakers say the next unwalked place (T138).** Deep Warden, Village
  Elder and Concord Herald each gain a `Where should I walk next?` opening
  choice and one small node whose six dialogue-variant rows read
  `DataService.next_unwalked_hint()` through the existing `next_unwalked`
  condition (`some` / `none`) and the shared `{next_unwalked}` placeholder.
  Same helper, ledger (`synmergia.visitedPlaces`) and wording as the arrival
  card, Chronicle and Codex; the all-walked variant reads
  `Every place here is walked.` cleanly. Weather and deed rows still win at
  priority -1. Existing greetings and quest flow are unchanged.
- **Focused receipt `game/tests/test_world_next_place_speech.gd` (7 checks).**
  Proves the spoken line at all three speakers, the arrival card hint, the
  Chronicle hint and the Codex hint all equal
  `DataService.next_unwalked_hint()` over the same ledger for empty, partial
  and all-walked states, and that weather still wins. Pinned in
  `scripts/testsets.conf` under `[world]` and `[ui]`.

### Changed

- **`game/core/schemas/dialogue_variant_data.gd`** adds the `next_unwalked`
  condition (`""`, `"some"`, `"none"`) and resolves `{next_unwalked}` from the
  passed shared hint in `resolved_text()`.
- **`game/core/services/dialog_service.gd`** reads the local player's
  `ZoneManager.visited_place_ids()` ledger and passes the next-unwalked state
  and shared hint into variant selection and text resolution.
- **Dialogue trees** `deep_warden_greeting.tres`, `village_elder_greeting.tres`
  and `concord_herald_intro.tres` gain the new choice plus nodes 11, 9 and 4.
- **Tests and pins** updated for the new nodes, choices and rows:
  `test_dialogue_weather_variants.gd`, `test_world_copy_receipt.gd`,
  `test_dialog_flow_live.gd`, `scripts/test_codex_graph.mjs` and the synced
  web mirror `src/data/godot_data.json` (121 dialogue variants).
