# T123-SYN-J1PA3 -- world lane round 7: zone lore in world content, Herald deep deed lines, capital vendor trees

Task key: `T123-SYN-J1PA3` (`task_ids.py next --lane SYN --offline`; absent
from latest `cairn` at `92d8a78c` before the push). Branch cut from latest
`cairn` (`92d8a78c`, data graph step 5, PR #424). No HUD, no UI layout change,
no gameplay numbers, no id churn, no new zones.

## 1. Herald deep answers react to a held deed

- Six new deed rows on `concord_herald_intro`: the two deeper answer nodes
  (node 1, "What is this pillar, exactly?"; node 2, "What does the Concord
  keep?") now each have one row per housing plot, the same way the opening
  line did in round 6:
  `variant_herald_deed_{hearthstone,saltwind,pinewatch}_n1` and `_n2`
  (`priority = 2`, empty weather band/event, `deed_plot` set).
- They use the same `DialogueVariantData.deed_plot` condition and the same
  `DialogService._local_deed_plot()` read of `housing:owned`. No new state,
  service or copy path. When the deed is gone or relocated the deep answers
  fall back to their authored lines or follow the new plot.
- Variant table: 89 -> **95 rows** (50 opening / 45 non-opening), 20 speakers
  unchanged. Band counts: `""` 3 -> 9; event counts: `""` 4 -> 10; every other
  band/event count unchanged.

## 2. Remaining short capital vendor trees

One second-tier pass each, same style as the round-6 banker and smithy trees.
Old texts and old choices are kept; new questions are appended and lead to new
non-opening nodes.

- **Armory** (`armory_capital_intro`): 3 -> **8 nodes** (+5, nodes 3-7). New
  questions: where the old pieces come from, what "woken" means, who taught
  the armorer to mend, what cannot be mended, what the armorer refuses to
  sell.
- **Master Trainer** (`master_trainer_intro`): 3 -> **8 nodes** (+5, nodes
  3-7). New questions: who the machines that knew the old arts were, what was
  lost with them, how to choose a signature, what if the choice is wrong, and
  what the lesson tray is.
- **Strand Keeper** (`strand_keeper_greeting`): 3 -> **8 nodes** (+5, nodes
  3-7). New questions: who works beneath the ribs, whether they get along,
  what the ledger holds, whether anyone disputes it, and what happens to a
  page.
- Total new nodes this round: **15** (all non-opening). Other tree sizes
  unchanged: Herbalist 13, Deep Warden 11, Village Elder 9, Mag 9, Old Brack
  9, Village Banker 8, Concord Banker 8, Village Smithy 10.

## 3. World content: authored place lore

- **Schema.** `WorldContentData` gains a `lore` category (array of
  dictionaries) with a named refusal (`_lore_refusal`), a copy-returning
  `lore_plan()`, `lore_for_zone()`, `lore_count()`, and `lore` in
  `CATEGORIES` and the "places nothing" check. A row is refused when its id
  is missing or not `lore_<zone_id>`, its `zone_id` is empty, or any of the
  six fields is empty: `id`, `zone_id`, `title`, `overview`, `people`,
  `first_sight`, `history`, `hook`. Duplicate ids are refused.
- **Graph / Codex wiring.** New curated edge
  `world_content.lore.zone_id -> zones` (nested, required). Regenerated
  `game/data/relations.json`, `game/core/data/relation_families.gd` and the
  generated baseline-doc tables: 59 families, 123 rules + 3 path edges = 126.
  Every lore row now has an outgoing link to its real zone record, and every
  zone has the incoming link in the Codex Related panel.
- **Coverage: 19 of 19 existing zones.** One row per `ZoneData` record, all 19
  zones that exist today, no new zones. All five prose fields are full
  sentences a person would read, covering what the place is, who lives and
  works there, what a traveller notices first, what happened before, and one
  hook to walk further.

  | record | lore rows | zones |
  |---|---:|---|
  | `world_content_main` | 16 | starter plains, village center, forest meadow, dark highlands, sun pans, sundered sea, gull island, nexus central, royale valley, 5 biome landmark zones, 2 dungeons |
  | `world_content_zone_arena_sandpit` | 1 | Haven Sandpit |
  | `world_content_zone_arena_coliseum` | 1 | Haven Coliseum |
  | `world_content_underworld` | 1 | The Root Camp (`zone_deep_root_camp`) |
  | `world_content_moon` | 0 | no `ZoneData` record exists for the moon |

  No zone was skipped as "nothing worth saying". The moon has no zone record;
  its place text lives in `worlds/world_moon.tres` (`WorldData.lore`). The
  underworld's five outer bands are `BiomeBand` records that already carry
  their own `lore`, and the underworld's only zone (`zone_deep_root_camp`) has
  a lore row here. No padding rows were invented for places that have no zone
  record.
- **Web mirror.** `npm run sync:data` regenerated `src/data/godot_data.json`:
  `world_content: 5`, `dialogue_variants: 95`, 59 categories.

## 4. Receipts

- New `game/tests/test_world_lore_receipt.gd` **20/0** (added to `[world]`):
  - pins 19 lore rows total; rows per record (`main` 16, `moon` 0,
    `underworld` 1, both arenas 1);
  - pins every `lore_<zone_id>` id and title, one row per each of the 19
    existing zones, and checks both directions of zone wiring through
    `DataService.get_zone` and `lore_for_zone`;
  - checks all six fields are non-empty ASCII prose and keep the voice
    (no `tech`, `magic`, `god`, `ai `, `sentience`, `pvp`), with an invented
    zone as the negative control;
  - pins armory 8, master trainer 8, strand keeper 8 nodes;
  - seals Hearthstone Meadow through the real `HousingService.buy_plot` door,
    proves nodes 1 and 2 change to the authored deep deed lines, then clears
    `housing:owned` and proves both fall back to the authored base lines.
- `test_dialogue_weather_variants.gd` **53/0**: PINS holds all 95 lines; section
  F now also checks the Herald's deep answers on a held deed, on deed loss,
  and after relocation to Saltwind Shelf.
- `test_world_copy_receipt.gd` **54/0**: pins 95 rows, 50/45 split, new band
  and event counts, the 6 new deed row ids (9 Herald deed rows total), and
  the node counts for armory (8), master trainer (8), strand keeper (8) beside
  the older trees.
- Data graph receipts updated for the one new edge and the new rows:
  `test_data_graph_receipt.gd` 43/0, `test_data_graph_walker.gd` 14/0,
  `scripts/test_codex_graph.mjs` 11/0 (totals 59 families / 1,429 records /
  3,473 edges / 156 orphans / 46 check-first), `verify:codex` 18/0.

## 5. Gates

- `godot --headless --path game --import` rc=0.
- Smoke (default runner) **25/0**.
- Focused batch **19/19**: `test_world_lore_receipt`,
  `test_world_copy_receipt`, `test_dialogue_weather_variants`,
  `test_weather_events`, `test_ambience_driver`, `test_data_family_parity`,
  `test_data_naming_lint`, `test_data_graph_walker`, `test_data_graph_receipt`,
  `test_dialog_flow_live`, `test_dialogue_ui_flow`, `test_world_placement`,
  `test_arena_cover_records`, `test_world_biome_records`,
  `test_world_content_builder`, `test_biome_bands`, `test_housing_plot`,
  `test_house_catalog`, `test_landmark_catalog`.
- `--lint-sets` OK (814 names declared, 867 runnable tests, 53 pinned
  untriaged).
- `python3 scripts/check_docs_links.py` OK (343 files).
- `python3 scripts/task_ids.py check` OK (104 rows, max T123 after this row).
- `npm run sync:data` OK (`dialogue_variants: 95`, `world_content: 5`, 59
  categories); `npm run check:data` OK.
- tresridge 1.2.0 lint: 59 families, 1,429 records, 3,456 edges, 0 violations,
  0 warnings; graph `--against`: 0 added, 0 removed, 0 changed, 0 not
  inferable.
- `npm run test:codex-graph` 11/0; `npm run verify:codex` 18/0.

## 6. Frames

No HUD, UI layout, model or rendered pixel change. The work is data prose,
dialogue trees, variant rows and test pins, so no frame was viewed. The deeds,
deep answers and lore records are verified by tests and the data graph, not by
a screenshot.

## 7. Round 8 idea

Put the new place lore where a player can actually read it in the game: a zone
arrival readout or Chronicle/Almanac page fed straight from
`world_content.lore_for_zone`, with a test that the arrival card shows the
same authored text the Codex does. After that, give the moon's three bands and
the underworld's five outer bands their own zone-wired lore rows (or a
region-scoped row) so every standable region is covered, not only the zones.
