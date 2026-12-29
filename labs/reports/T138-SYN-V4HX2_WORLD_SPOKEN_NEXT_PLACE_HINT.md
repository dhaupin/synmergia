# T138-SYN-V4HX2 -- world lane round 14: the three speakers say the next-unwalked hint

Task key: `T138-SYN-V4HX2`. Branch cut from `cairn` at `f8b966f9` (world round
13, PR #437). Data lane round 8 did not land during this round, so no rebase
was needed. No new panel, no map layer, no new art,
no new zones, no copied lore prose, and no bulk dialogue.

## 1. The speakers say the shared hint

The Deep Warden, the Village Elder and the Concord Herald now each ask
`DataService.next_unwalked_hint()` over the local player's
`ZoneManager.visited_place_ids()` ledger -- the same helper, the same
`synmergia.visitedPlaces` ledger and the same authored place order as the
arrival card, the Chronicle and the Codex.

- `DialogueVariantData` gains one condition field, `next_unwalked: String = ""`
  with values `"some"` (an unwalked place exists) and `"none"` (all walked).
  `applies_to()` takes the computed state and `resolved_text()` takes the
  shared hint string. The existing `{next_unwalked}` placeholder splices the
  helper's exact sentence, so the wording cannot drift from the card, the
  Chronicle or the Codex.
- `DialogService._local_visited_place_ids()` reads the local player's ledger.
  `_weather_variant_text()` computes the state and the hint once per line and
  passes them to `applies_to()` and `resolved_text()`.
- Each tree gets one new authored choice on its opening node, `"Where should I
  walk next?"`, and one small new node: `deep_warden_greeting` node 11,
  `village_elder_greeting` node 9, `concord_herald_intro` node 4. Existing
  greetings, choices and quest flow are untouched; the new node has a plain
  authored fallback line when no player ledger is present.
- Six new `.tres` rows (one `some` row and one `none` row per speaker) sit on
  those three nodes at priority -1, so every weather and deed variant still
  speaks ahead of them. The all-walked rows read `Every place here is walked.`
  cleanly instead of naming an empty place.

## 2. Receipts

New focused test `game/tests/test_world_next_place_speech.gd` (pinned in
`scripts/testsets.conf` under `[world]` and `[ui]`; there is no `[dialogue]`
set) drives the real `DataService`, `DialogService`, `ZoneManager` ledger,
player body, `SplashBanner`, `ChronicleUI` and reads the Codex wiring:

1. Exactly six rows carry `next_unwalked`, the `{next_unwalked}` placeholder,
   priority -1, ASCII voice-safe text, and the three named speakers each own
   one `some` row and one `none` row on their new node.
2. For an empty ledger, a partial ledger (`zone_starter_plains` walked) and an
   all-walked ledger, the spoken line at each of the three speakers, the
   arrival card hint and label, the Chronicle `NextUnwalkedHint` label and the
   Codex hint (`synmergia.visitedPlaces`, `Next unwalked: <title>`,
   `Every place here is walked.`) all equal `DataService.next_unwalked_hint()`
   over the same ledger -- `Next unwalked: Meadowhaven`, `Next unwalked: Haven`
   and `Every place here is walked.`.
3. A weather line still wins over the next-place row, and the shared visit
   ledger key stays `synmergia.visitedPlaces`.

Existing receipts updated for the new choice, nodes and rows:
`test_dialogue_weather_variants.gd` (row pins and QoS reset between seam
starts), `test_world_copy_receipt.gd` (node counts 12/10 and 50/71
opening/non-opening row split), `test_dialog_flow_live.gd` (six opening
replies, farewell at index 5), and `scripts/test_codex_graph.mjs` (1455
records, 3592 edges, new family hash).

## 3. Frames viewed

1. `.tmp/round14_frames/01_deep_warden_next_unwalked.png`: real `DialogUI` via
   the real `HudLayer`, Deep Warden node 11 with
   `zone_starter_plains` and `zone_village_center` walked. Speaker
   `Deep Warden`; line `I keep the count of walked ground. The record says:
   Next unwalked: Gloamwood Meadow. Go put your feet on it, and the count
   follows.`; replies `Back to the camp.` and `Farewell.`.
2. `.tmp/round14_frames/02_village_elder_next_unwalked.png`: real `DialogUI`,
   Village Elder node 9 with `zone_starter_plains` walked. Speaker
   `Village Elder`; line `There is still ground beyond Haven's fence that you
   have not walked, young one. Read it plainly: Next unwalked: Haven.`;
   replies `Back.` and `Farewell.`.
3. `.tmp/round14_frames/03_concord_herald_all_walked.png`: real `DialogUI`,
   Concord Herald node 4 with the all-walked ledger. Speaker `Concord Herald`;
   line `The pillar has a line for every place the record keeps, and yours are
   all written. The record says: Every place here is walked.`; `Continue...`
   button visible.

The temporary capture script `game/tests/probe_round14_frames.gd` was deleted
before commit.

## 4. Gates

- `godot --headless --path game --import`: exit 0, 0 errors.
- Smoke set (`scripts/godot_test_runner.sh --set smoke -j 4`): 25 passed,
  0 failed.
- Focused batch (25 tests, 4 jobs): 25 passed, 0 failed -- new
  `test_world_next_place_speech` plus weather variant, copy receipt, lore
  speaker/reader/receipt, arrival hint/card/arrivals, biome bands, splash,
  chronicle, dialogue UI/flow/attribution/modal, UI theme/type/buttons, data
  graph receipts/walker, dead-content wiring, giver speech and quest
  lore/swim bridges.
- `scripts/godot_test_runner.sh --lint-sets`: OK, 823 names declared, 876
  runnable tests on disk, 53 pinned.
- `python3 scripts/check_docs_links.py`: Markdown links OK.
- `python3 scripts/task_ids.py check`: task keys ok.
- `npm run sync:data`: exit 0 (59 categories, 121 dialogue variants);
  `npm run check:data`: the web mirror is current (59 categories).
- `npm run test:codex-graph`: 14 passed, 0 failed. `npm run verify:codex`: 18
  passed, 0 failed. `npx tsc --noEmit`: exit 0.
- tresridge lint: 59 families, 1455 records, 3575 edges, 0 violations, 0
  warnings. tresridge graph `--against`: 0 added, 0 removed, 0 changed, 1 not
  inferable.
- `git diff --check`: clean.
