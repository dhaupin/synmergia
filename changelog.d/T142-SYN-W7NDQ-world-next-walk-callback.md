### Added

- **Two more speakers say the next unwalked place and the choice gets a
  receipt (T142).** Old Brack the Ferryman (`sundered_ferry_talk`, depth-2
  tree, new node 9) and the Haven Jeweler (`jeweler_haven_intro`, depth-3
  tree, new node 5) gain the opening `Where should I walk next?` choice and
  their own-voice `next_unwalked` rows through the shared
  `DataService.next_unwalked_hint()` and `{next_unwalked}` placeholder.
  `DialogueVariantData` gains `hint_return = "arrived"` and
  `{hinted_place}`; `DialogService` remembers the place a speaker hinted and
  shows that speaker's callback on their opening node once the hinted place
  is in the visited ledger, consuming it on show so it never fires twice.
  Old Brack and the Jeweler also carry second-walk alternates
  (`visit_ordinal = 1`) for their hint and callback lines. 13 new rows
  (121 -> 134 variants); the T138 six hint rows stay intact.
- **Focused receipt `game/tests/test_world_next_place_return.gd`.** Proves
  the row wiring, the once-only callback per speaker, the second-walk
  alternates, and that weather still wins when no callback is pending.
  Pinned in `scripts/testsets.conf` under `[world]` and `[ui]`.

### Changed

- **`game/core/schemas/dialogue_variant_data.gd`** adds the `hint_return`
  condition (`"arrived"`) and resolves `{hinted_place}` in `resolved_text()`.
- **`game/core/services/dialog_service.gd`** keeps the in-memory pending
  hint map `_hint_choices`, records hints from `next_unwalked = "some"` rows,
  computes the arrived state, consumes it on callback show, and clears it in
  `reset_talk_memory()`.
- **Dialogue trees** `sundered_ferry_talk.tres` (node 9) and
  `jeweler_haven_intro.tres` (node 5) gain the new choice and node.
- **Tests and pins** updated: `test_world_next_place_speech.gd`,
  `test_world_copy_receipt.gd`, `test_dialogue_weather_variants.gd`,
  `scripts/test_codex_graph.mjs`, and the synced web mirror
  `src/data/godot_data.json` (134 dialogue variants).
