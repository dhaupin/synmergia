# T120-SYN-4X7EM -- world lane round 6: Herald deed lines, bank and smithy trees, repeat second rows

Task key: `T120-SYN-4X7EM` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `b9475154` before the push). Branch cut from latest
`cairn` (T119 merged first). Scope: the Concord Herald reacts to the local
player's housing deed, second-tier trees for the Village Banker, Concord
Banker and Village Smithy, and a handful of repeat-talk second rows. No HUD,
no UI layout change, no gameplay numbers or stat changes, no id churn, no
packet or network change, and the generated relation tables stay untouched.

## 1. The Herald knows the deed

- **Condition comes from data.** `DialogueVariantData` gains `deed_plot`
  (default empty). A row with `deed_plot` applies only when the local player
  holds that plot's deed; the row still uses the existing `applies_to` /
  priority / repeat-talk path. Rows can now be deed-only (no weather band or
  named sky event), while weather rows behave exactly as before.
- **Same durable data, no new state.** `DialogService._local_deed_plot()`
  reads the local player id and the `housing:owned` record through the same
  `DictStore` the housing service writes. There is no new service state, no
  copy path and no saved dialogue field. Removing the deed from `housing:owned`
  returns an empty plot id, so the row stops matching and the plain authored
  Herald greeting returns. Relocating to another plot returns that plot id and
  selects its own row.
- **Three Herald deed lines** on the opening node (`node_index = 0`,
  `priority = 2`, so the deed overrides weather lines while it is held):
  `variant_herald_deed_hearthstone` (Hearthstone Meadow),
  `variant_herald_deed_saltwind` (Saltwind Shelf) and
  `variant_herald_deed_pinewatch` (Pinewatch Terrace). Each is written as the
  Herald speaking to the player about the place the player signed for, not a
  status readout.

## 2. Second-tier trees

- **Village Banker** (`village_banker_intro`) grows 3 -> **8 nodes** (+5
  non-opening nodes, 3-7). New question from the opening: "Where did the
  keep's walls come from?". New questions on "What do you keep?": "Who else
  keeps things here?" and "What happens to unclaimed keepsakes?". The new
  answers chain through the old walls, the keepers who left things, the
  year-and-a-day rule, the small keepsakes, and what happens to unclaimed
  things. Old texts and old choices stay intact.
- **Concord Banker** (`concord_banker_intro`) grows 3 -> **8 nodes** (+5
  non-opening nodes, 3-7). New opening question: "Who set the posted rates?".
  New questions on "Below the plaza?": "What is the rate book?" and "Who
  audits the vault?". The answers cover the old council rates, the book under
  glass, the Herald's stone ledger beside the vault tally, the stairs, and
  the rule that a ledger must not lie.
- **Village Smithy** (`blacksmith_village_intro`) grows 5 -> **10 nodes** (+5
  non-opening nodes, 5-9). New questions on the existing "Owe? Depends..."
  answer: "What does the forge need to keep running?" and "Who taught you the
  trade?". The new answers cover coal/iron/timber, the old smith from the
  Home Ring road, the Saltwind coal and salvage iron, measuring twice, and
  what the forge sells. Old texts, old choices and the closing answer stay
  intact.
- No speaker labels were added. Total new nodes this round: **15** (all
  non-opening). Other trees unchanged: Herbalist 13, Deep Warden 11,
  Village Elder 9, Mag 9, Old Brack 9.

## 3. Repeat-talk gap rows

Four missing second rows on opening nodes where a speaker would plainly say
two things (all `visit_ordinal = 1`; first rows unchanged):
`variant_village_banker_storm_b`,
`variant_concord_banker_storm_b`, `variant_smithy_storm_b` (storm/storm_pack)
and `variant_concord_smithy_fog_b` (cloudy/fog_mystery). That keeps the new
lamps lit under the existing repeat-talk memory.

## 4. Counts pinned by the world copy receipt

| weather band | rows |
|---|---:|
| clear | 1 |
| cloudy | 19 |
| rain | 8 |
| storm | 35 |
| aurora | 23 |
| (none: deed-only) | 3 |
| **total** | **89** |

| named weather / sky event | rows |
|---|---:|
| storm_pack | 31 |
| fog_mystery | 19 |
| aurora_window | 9 |
| kp_gate | 14 |
| bloom_stir | 12 |
| (none: clear band-only + deed-only) | 4 |

20 named speakers (unchanged), 50 opening rows and 39 non-opening rows.
New rows this round: **7** (3 Herald deed rows + 4 repeat rows). Herald deed
rows: 3. Tree nodes: Village Banker 8, Concord Banker 8, Village Smithy 10.

## 5. Receipts

- `test_dialogue_weather_variants.gd` **49/0**: pins all 89 texts; section A
  validates each row's band/event/deed plot and checks a deed row rejects a
  different plot; section B drives every row through the real DialogService
  with a matching deed store or weather override; new section F seals a deed
  through the real `HousingService.buy_plot` door (Hearthstone Meadow), reads
  the Herald's changed line, clears the durable `housing:owned` record and
  proves the plain greeting returns, then buys Saltwind Shelf through the
  same door and proves the line follows the new plot.
- `test_world_copy_receipt.gd` **50/0**: pins 89 rows, 20 speakers, band and
  event counts, 50/39 opening/non-opening split, the 7 new row ids, 3 Herald
  deed rows, and node counts for Village Banker (8), Concord Banker (8) and
  Village Smithy (10), beside the older tree counts.
- `test_dialogue_ui_flow.gd` updated for the deeper smithy tree: Continue now
  advances from the old closing answer to the new second-tier answer, and
  the Continue-past-last-node leg uses the merchant tree. It passes.
- `probe_dialog_actions.gd` pinned the village smithy at 5 nodes; updated to
  the new 10-node count after CI g2 named it. Probe passes (0 fails), and
  `test_dialog_modal_panel` still passes.
- CI g4 later named `test_horde_configs`. The failure reproduces on one CPU:
  `snapshot_for_instance reads instance subtree` checked after a single frame
  while the tick's buffered projection write had not landed. The test now
  polls the snapshot for up to 5 s (same assertion, no skip); it passes 3/3
  runs pinned to one CPU, and 72/72 assertions per run.

## 6. Gates

- `godot --headless --path game --import` rc=0.
- Smoke (default runner) **25/0**.
- Focused batch **15/15**: `test_dialogue_weather_variants`,
  `test_world_copy_receipt`, `test_weather_events`, `test_ambience_driver`,
  `test_data_family_parity`, `test_data_naming_lint`,
  `test_data_graph_walker`, `test_data_graph_receipt`,
  `test_dialog_flow_live`, `test_dialogue_ui_flow`, `test_village_chain`,
  `test_housing_plot`, `test_housing_persistence`, `test_housing_gaps`,
  `test_house_catalog`; plus `probe_dialog_actions` 0 fails and
  `test_dialog_modal_panel` after the smithy node-count fix;
  `test_horde_configs` 72/0 three times on one CPU after the projection-poll
  fix.
- `--lint-sets` OK (813 names declared, 866 runnable tests, 53 pinned
  untriaged).
- `python3 scripts/check_docs_links.py` OK (341 files).
- `python3 scripts/task_ids.py check` OK (104 rows, max T120).
- `npm run sync:data` OK (`dialogue_variants: 89`, 59 categories);
  `npm run check:data` OK (web mirror current).
- tresridge 1.2.0 lint: 59 families, 1423 records, 3262 edges, 0 violations,
  0 warnings; graph `--against`: 0 added, 0 removed, 0 changed, 0 not
  inferable.

## 7. Frames

No HUD, UI layout or pixel change. Dialogue still uses the existing text
path, so no frame needed looking at. Dialog flow and deed reads are verified
by tests, not by a rendered frame.

## 8. Round 7 idea

Let the Concord Herald's deeper answers also react to the deed (what the
ledger says about a held plot), and give the remaining short capital trees
(armory, master trainer, strand keeper) one second-tier pass so every vendor
tree has a deeper answer.
