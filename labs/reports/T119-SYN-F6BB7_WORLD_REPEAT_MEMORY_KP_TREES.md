# T119-SYN-F6BB7 -- world lane round 5: repeat-talk memory, second-tier trees, kp_gate depth

Task key: `T119-SYN-F6BB7` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `9f4d105b` before the push). Branch cut from latest
`cairn` (T118 Codex Related panel pulled in first). Scope: per-visit repeat
dialogue memory, second-tier trees for the Village Elder, Mag and Old Brack,
and more `kp_gate` lines on the Village Elder and Deep Warden. No HUD or UI
change, no gameplay numbers, no stat changes, no id churn, no packet or
network change, and the generated relation tables stay untouched.

## 1. Repeat-talk memory

- **Dialogue service memory.** `DialogService` keeps `_talk_memory` beside the
  existing `_dialogue_seen` memory: `"tree|node|speaker"` -> the last
  `TALK_MEMORY_DEPTH` (3) variant row ids shown at that node, oldest first.
  It is in-memory session state, like `_dialogue_seen`; no persisted dialogue
  session state existed to write to, and nothing goes over the packet or the
  network. `reset_talk_memory()` clears it; `recent_talk_rows()` reads it.
- **Variant data model.** `DialogueVariantData` gains `visit_ordinal`
  (default 0): among rows that match the same node and sky, candidates sort
  by priority (high wins), `visit_ordinal` (low first), then id. The pick is
  the first candidate not used in the last 3 talks at that node; when every
  candidate was used, the row used longest ago wins. A node with one matching
  row behaves exactly as before, so existing lines never blank out.
- **Displayed once.** `DialogService` now caches the presented node view
  (`_present_current_node` / `_shown_node`), so a later getter read
  (`get_current_node()`) does not burn another repeat-talk line. A second talk
  to the same node advances to the next authored row where one exists, which
  also covers talks after a quest step because memory is keyed to the node,
  not the weather or quest state.
- **Repeat rows.** Four new second-talk rows in the existing voice:
  `variant_elder_storm_b` (storm/storm_pack, Village Elder opening),
  `variant_salvor_storm_b` (storm/storm_pack, Mag opening),
  `variant_ferryman_cloudy_b` and `variant_ferryman_storm_b`
  (cloudy/fog_mystery and storm/storm_pack, Old Brack opening). The new
  `kp_gate` rows also rotate, with four opening rows each on the Elder and
  Deep Warden so the exhausted opening node cycles all four lines and never
  repeats a line used in the last 3 talks.

## 2. Second-tier trees

- **Village Elder** grows 3 -> **9 nodes** (+6 non-opening nodes, 3-8). New
  opening questions: "What does the Gloamwood hide?" and "What does the
  Concord expect of Haven?". New nodes chain into "What walks out when it
  stirs?", "What work needs doing first?", "Who else needs hands?",
  "What did the ring hold back?", "What does the Herald write?", and
  "Who holds the Home Ring?". Old node texts and old choices stay intact
  (the two older answers keep their choice-less shape).
- **Mag** (`sundered_salvor_talk`) grows 4 -> **9 nodes** (+5 non-opening
  nodes, 4-8). New questions on existing answers: "Who sounded the shoal?",
  "How do you read the water?", "Who buys your salvage?", "Do you trade
  across the strait?", "Why the low water ford?", "Who meets the crates?",
  then Brack's crew, Haven's store, reading the tide, the freight run, and
  the headland at the turn.
- **Old Brack** (`sundered_ferry_talk`) grows 4 -> **9 nodes** (+5 non-opening
  nodes, 4-8). New questions on existing answers: "How do you read the tide?",
  "What did the shoal take?", "Who kept the dinghy alive?", "Does the barque
  run under aurora?", "Who meets the freight crew?", "What does Mag pay?",
  then the tide ledger, the dinghy behind the rock wall, HER the first barque,
  an aurora crossing, and Mag's headland crew.
- No speaker labels were added; all new nodes keep the existing three
  speakers. Total new nodes in this round: **16** (all non-opening). The
  Herbalist (13 nodes) and Deep Warden (11 nodes) trees are unchanged.

## 3. More kp_gate lines

- **12 new `kp_gate` rows** (aurora band, `kp_gate` event, priority 1 so a
  full aurora with `kp_gate` prefers the gate line over the plain
  `aurora_window` row):
  - **Village Elder: 6 rows** -- four rotating opening rows
    (`variant_elder_kp_gate`, `_b`, `_c`, `_d`) and two non-opening rows on
    the new Gloamwood answer (node 3) and Home Ring answer (node 5).
  - **Deep Warden: 6 rows** -- four rotating opening rows
    (`variant_deep_warden_kp_gate`, `_b`, `_c`, `_d`) and two non-opening
    rows on "Where are we exactly?" (node 1) and "What should I do when it
    stirs?" (node 10).
- `kp_gate` rows total **14** (was 2: Concord Herald and Strand Keeper).
  Elder (6) and Deep Warden (6) now carry the gate at both the opening and
  deeper answers, with the opening rotating across four distinct lines.

## 4. Counts pinned by the world copy receipt

| weather band | rows |
|---|---:|
| clear | 1 |
| cloudy | 18 |
| rain | 8 |
| storm | 32 |
| aurora | 23 |
| **total** | **82** |

| named weather / sky event | rows |
|---|---:|
| storm_pack | 28 |
| fog_mystery | 18 |
| aurora_window | 9 |
| kp_gate | 14 |
| bloom_stir | 12 |
| (none: band-only clear) | 1 |

20 named speakers (unchanged), 43 opening rows and 39 non-opening rows.
Dialogue trees: Herbalist 13, Deep Warden 11, Village Elder 9, Mag 9,
Old Brack 9. `kp_gate` per speaker: Village Elder 6, Deep Warden 6.

## 5. Receipts

- `test_dialogue_weather_variants.gd` **43/0**: pins all 82 texts; section B
  drives every row through the real DialogService, warming earlier talks for
  rows with `visit_ordinal > 0`, and checks that a getter read does not change
  the shown line; new section E proves Mag's storm opening changes on the
  second talk (`variant_salvor_storm` -> `variant_salvor_storm_b`), pins the
  recent-row list, proves the Elders four `kp_gate` opening rows rotate in
  authored visit order, and proves the exhausted Elder node never repeats a
  line used in the last 3 talks; Deep Warden's gate opening rotates too.
- `test_world_copy_receipt.gd` **46/0**: pins 82 rows, 20 speakers, band and
  event counts (including 14 `kp_gate`), 43/39 opening/non-opening split,
  tree node counts for all five deeper trees, and 6 `kp_gate` rows each on
  Village Elder and Deep Warden.
- `test_dialog_flow_live.gd` updated for the Elder's new opening questions
  (now 5 replies, Farewell at index 4) and the new second-tier answer; the
  Continue-past-last-node leg now uses the merchant tree whose last node is
  choice-less. It passes.

## 6. Gates

- `godot --headless --path game --import` rc=0.
- Smoke (default runner) **25/0**.
- Focused runner batch: `test_dialogue_weather_variants`,
  `test_world_copy_receipt`, `test_weather_events`, `test_ambience_driver`,
  `test_data_family_parity`, `test_data_naming_lint`,
  `test_data_graph_walker`, `test_data_graph_receipt`, `test_village_chain`
  pass; `test_dialog_flow_live` passes after its tree update.
- `--lint-sets` OK (813 names declared, 866 runnable tests, 53 pinned
  untriaged).
- `python3 scripts/check_docs_links.py` OK (339 files).
- `python3 scripts/task_ids.py check` OK (103 rows, max T119).
- `npm run sync:data` OK (`dialogue_variants: 82`, 59 categories);
  `npm run check:data` OK (web mirror current).
- tresridge 1.2.0 lint: 59 families, 1416 records, 3131 edges, 0 violations,
  0 warnings; graph `--against`: 0 added, 0 removed, 0 changed, 0 not
  inferable.

## 7. Frames

No HUD, UI layout, or pixel change. Dialogue display uses the existing
`node_changed` text path, so no frame needed looking at. (Dialog flow is
verified by tests, not by a rendered frame.)

## 8. Round 6 idea

Extend the weather/sky event layer with a per-speaker reaction to the
Concord ledger step (a Herald line that changes once the local deed is
sealed), and give the remaining short trees (village banker, Concord banker,
smithy) the same second-tier treatment. Keep the HUD sky-event cue in the
UX lane.
