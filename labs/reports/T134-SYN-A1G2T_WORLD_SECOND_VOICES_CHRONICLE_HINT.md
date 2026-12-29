# T134-SYN-A1G2T -- world lane round 12: second band voices and the Chronicle next-unwalked hint

Task key: `T134-SYN-A1G2T`. Branch cut from `cairn` at `8bea34b3` (round 11,
PR #434). No new panel, no map layer, no new art, no new zones, no copied
band text.

## 1. A second voice for every band

All eight underworld and moon bands now have two `last_band` reactions on
different speakers and different dialogue nodes. Round 10/11 first voices stay
on the Deep Warden and Village Elder at node 4. The T134 second voice is the
Concord Herald at `concord_herald_intro` node 3 in `zone_nexus_central`,
priority 1, with the same `{lore_detail}` reader and no copied band prose.

| Band | First voice (round 10/11) | Second voice (T134) |
|---|---|---|
| `biome_underworld_crag_ring` | Deep Warden, `deep_warden_greeting` node 4 | Concord Herald, `concord_herald_intro` node 3 |
| `biome_underworld_dead_grove` | Deep Warden, node 4 | Concord Herald, node 3 |
| `biome_underworld_mycelium_field` | Deep Warden, node 4 | Concord Herald, node 3 |
| `biome_underworld_stalagmite_runs` | Deep Warden, node 4 | Concord Herald, node 3 |
| `biome_underworld_odd_grasses` | Deep Warden, node 4 | Concord Herald, node 3 |
| `biome_moon_regolith` | Village Elder, `village_elder_greeting` node 4 | Concord Herald, `concord_herald_intro` node 3 |
| `biome_moon_crater` | Village Elder, node 4 | Concord Herald, node 3 |
| `biome_moon_rim` | Village Elder, node 4 | Concord Herald, node 3 |

New files: `variant_herald_band_crag.tres`, `variant_herald_band_grove.tres`,
`variant_herald_band_mycelium.tres`, `variant_herald_band_stalagmite.tres`,
`variant_herald_band_grasses.tres`, `variant_herald_band_regolith.tres`,
`variant_herald_band_crater.tres`, `variant_herald_band_rim.tres`.

## 2. Next unwalked hint in the Chronicle

`DataService.next_unwalked_place(visited_ids)` and
`next_unwalked_hint(visited_ids)` read the same authored place order as the
Codex (`world_content` records, then each record's lore rows) and the same
visit ledger. The wording is identical to the Codex block: `Next unwalked:
<title>` or `Every place here is walked.`

`ChronicleUI._add_places_section()` adds a `NextUnwalkedHint` label directly
above the `Places You Have Walked` heading, and now shows the section even
with an empty ledger so the hint matches the Codex before the first walk.

`CodexPage.tsx` computes the `PlacesBlock` hint over `allPlaces` (the whole
walked ledger) while the list below stays the world's rows, so the Codex and
the Chronicle always name the same next place for the same ledger.

## 3. Graph and mirror

Eight new rows move the catalog to 115 dialogue variants: 1452 records and
3555 walked Codex edges (3538 edges under tresridge lint). The declaration is
unchanged at 59 families and 131 rules (128 edges + 3 path), so
`game/data/relations.json`, `game/core/data/relation_families.gd` and
`labs/data-authoring-baseline.md` wrote identical content.
`src/data/godot_data.json` was regenerated for the eight new rows. New Codex
family hash `6e4971259c858aaf6bc662fb17cacddd2fb073625e07eaed49f1183930ff9d9c`.

## 4. Receipts

- `game/tests/test_world_band_reactions.gd`: now lists all 16 band rows and
  checks that each of the eight bands has two reactions on different speakers
  and different dialogue nodes (first node 4, second Herald node 3), each row
  names a real band and zone and draws `{lore_detail}` without copied text,
  each reactive line appears only after its own band is the last walked place
  and clears to the zone line or another band's own row, a speaker outside the
  band lesson keeps its base line, the Chronicle seen marks stay single, and
  the Chronicle next-unwalked hint sits above `Places You Have Walked` for a
  walked ledger, an empty ledger, and an all-walked ledger, matching the Codex
  storage key, wording and all-place ledger.
- `game/tests/test_chronicle_panel.gd`: checks the hint label sits above the
  places heading and reads `Next unwalked: Meadowhaven` before any walk.
- `scripts/test_codex_graph.mjs`: new 14th test proves the hint is global
  across the whole ledger (Meadowhaven, The Regolith after the main world, The
  Root Camp after the moon bands, Haven Sandpit before the last place, then
  `Every place here is walked.`) and that Codex and Chronicle share one storage
  key, one wording and one all-place ledger.
- Pins updated: `test_world_copy_receipt.gd` (115 rows, 65 non-opening,
  band/event empty counts 29/30), `test_dialogue_weather_variants.gd` (eight
  new text pins), `test_codex_graph.mjs` totals and family hash.

## 5. Frames viewed

1. `01_second_voice_herald_crater.png`: real `DialogUI` after the moon Crater
   was recorded as the last walked place. Speaker `Concord Herald` shows the
   second-voice line "The record shows a path down into the moon's bowl. It
   says a deep bowl carved into the pale stone. Cold water at the bottom and a
   long climb out, and the Concord writes both." with the `Continue...` button.
   This is the first second-voice frame shown for any band.
2. `02_chronicle_next_unwalked.png`: real `ChronicleUI` scrolled to the places
   section with the ledger root camp, crag ring, moon rim, starter plains. It
   reads "Next unwalked: Haven" directly above the gold heading "Places You
   Have Walked", then "The Root Camp [seen]" and its five prose lines.

## 6. Gates

- `godot --headless --path game --import`: exit 0, 0 errors.
- Smoke (`scripts/godot_test_runner.sh`): 25 passed, 0 failed.
- Focused batch (lore, splash, chronicle, dialogue UI, housing, graph): 20
  tests, 20 passed, 0 failed (two runs of 10):
  `test_world_band_reactions`, `test_world_lore_speakers`,
  `test_world_lore_reader`, `test_world_lore_receipt`,
  `test_world_band_arrivals`, `test_world_copy_receipt`, `test_biome_bands`,
  `test_story_splash`, `test_chronicle_panel`, `test_dialogue_ui_flow`,
  `test_dialog_flow_live`, `test_dialog_modal_panel`,
  `test_dialogue_npc_attribution`, `test_dialogue_weather_variants`,
  `test_housing_plot`, `test_housing_persistence`, `test_housing_gaps`,
  `test_housing_door_furnishings`, `test_data_graph_receipt`,
  `test_data_graph_walker`.
- `scripts/godot_test_runner.sh --lint-sets`: OK, 820 names declared, 873
  runnable, 53 pinned.
- `python3 scripts/check_docs_links.py`: Markdown links OK (353 files).
- `python3 scripts/task_ids.py check`: task keys ok (106 rows, max T134).
- `npm run sync:data`: exit 0; `npm run check:data`: mirror current, 59
  categories.
- tresridge lint: 59 families, 1452 records, 3538 edges, 0 violations, 0
  warnings. tresridge graph `--against`: 0 added, 0 removed, 0 changed, 1 not
  inferable.
- `npm run test:codex-graph`: 14 passed, 0 failed. `npm run verify:codex`: 18
  passed, 0 failed.
- `npx tsc --noEmit`: exit 0. `git diff --check`: exit 0.
