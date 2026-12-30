### Added

- **Mag the Salvor and Haven Tidewright get the walk-next beat, with
  callbacks, and the round 14 three get alternate lines (T150).** Mag
  (`sundered_salvor_talk`, new node 9) and Haven Tidewright
  (`tidewright_fenwick_intro`, new node 5) gain the opening `Where should I
  walk next?` choice and own-voice `next_unwalked` rows (`some`, `none`) over
  the shared `DataService.next_unwalked_hint()` and `{next_unwalked}`
  placeholder. Both gain a `hint_return = "arrived"` callback on node 0 at
  priority 3 with `{hinted_place}`, so the opening acknowledges the place the
  player walked. Deep Warden, Village Elder and Concord Herald each gain a
  second-talk `some` alternate (`visit_ordinal = 1`) on their walk-next node.
  9 new rows (134 -> 143 variants); the T138 six rows stay intact.
- **One lore beat: the headland lamp.** Mag's tree adds node 10 (choice on
  node 2, `What is the lamp on the headland?`): a lantern on a post with a
  strip of purple crystal lashed to the rail, marking the ford in fog. It
  brings the concept art's warm lantern light and purple crystal growths into
  a lived-in place detail in Mag's own salvage voice.
- **Focused receipt `game/tests/test_world_next_place_more_speakers.gd`.**
  Proves the row wiring, the empty/partial/all-walked ledger for both new
  speakers through the real `DialogService`, the three second-talk alternates,
  the once-only callback for Mag and Tidewright, and the lore beat node.
  Pinned in `scripts/testsets.conf` under `[world]` and `[ui]`.

### Changed

- **Dialogue trees** `sundered_salvor_talk.tres` (nodes 9 and 10) and
  `tidewright_fenwick_intro.tres` (node 5) gain the new choices and nodes.
- **Tests and pins** updated: `test_world_next_place_speech.gd` (19 rows,
  7 speakers), `test_world_next_place_return.gd` (9 callbacks, 7 speakers),
  `test_world_copy_receipt.gd` (143 rows, 59/84 split, band/event empty
  counts, Mag 11 nodes, Tidewright 6 nodes), `test_dialogue_weather_variants.gd`
  (9 text pins), `scripts/test_codex_graph.mjs` (1458 records, 3661 edges,
  new family hash), and the synced web mirror `src/data/godot_data.json`
  (143 dialogue variants).
