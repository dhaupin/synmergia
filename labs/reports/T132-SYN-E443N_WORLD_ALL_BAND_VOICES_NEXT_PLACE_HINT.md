# T132-SYN-E443N -- world lane round 11: every band has a voice, and a next unwalked place hint

Task key: `T132-SYN-E443N`. Branch cut from `cairn` at `3c573cf5` (round 10,
PR #433). No new panel, no map layer, no new art, no new zones, no copied
band text.

## 1. Every band has a voice

All eight underworld and moon bands now have their own `last_band` reaction
on an existing speaker that fits the band. Five new rows join round 10's
three; all sit at priority 1 and carry `{lore_detail}`, filled at runtime
from the band's own `world_content` overview.

| Speaker | Tree / node | Band | Base zone |
|---|---|---|---|
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_crag_ring` | `zone_deep_root_camp` |
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_dead_grove` | `zone_deep_root_camp` |
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_mycelium_field` | `zone_deep_root_camp` |
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_stalagmite_runs` | `zone_deep_root_camp` |
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_odd_grasses` | `zone_deep_root_camp` |
| Village Elder | `village_elder_greeting` node 4 | `biome_moon_regolith` | `zone_village_center` |
| Village Elder | `village_elder_greeting` node 4 | `biome_moon_crater` | `zone_village_center` |
| Village Elder | `village_elder_greeting` node 4 | `biome_moon_rim` | `zone_village_center` |

New files: `variant_warden_band_mycelium.tres`,
`variant_warden_band_stalagmite.tres`, `variant_warden_band_grasses.tres`,
`variant_elder_band_regolith.tres`, `variant_elder_band_crater.tres`.
A speaker outside the band lesson (the village smithy) still uses its
authored base line after a band walk.

## 2. Next unwalked place hint

`src/lib/codex.ts` adds `nextUnwalkedPlace(places)` (first place not in the
walked set, or null) and `nextUnwalkedHint(places)` (`Next unwalked: <title>`,
or `Every place here is walked.`). The Codex `PlacesBlock` header shows the
hint on the right of `Places`, driven by the same `synmergia.visitedPlaces`
ledger as the seen marks; the hint line carries `data-next-unwalked` with the
place id.

## 3. Graph and mirror

Five new rows move the catalog to 107 dialogue variants: 1444 records and
3531 walked Codex edges (3514 edges under tresridge lint). The declaration is
unchanged at 59 families and 131 rules (128 edges + 3 path), so
`game/data/relations.json`, `game/core/data/relation_families.gd` and
`labs/data-authoring-baseline.md` wrote identical content. `src/data/godot_data.json`
was regenerated for the five new rows. New Codex family hash
`5c26794e581b23d5349f99d65300e76680e93466720c1ee2e41ff5eefe51c034`.

## 4. Receipts

- `game/tests/test_world_band_reactions.gd`: now lists all eight band rows and
  checks that every underworld and moon band is covered with no band left out,
  each row names a real band and zone and draws `{lore_detail}` without copied
  text, each reactive line appears only after its band is the last walked
  place and clears after a zone or another band, a speaker outside the band
  lesson keeps its base line, and the Chronicle seen marks stay single.
- `scripts/test_codex_graph.mjs`: new 13th test proves the next-place hint
  starts at Meadowhaven, moves to Haven after walking Meadowhaven, moves to
  Gloamwood Meadow after Haven, reads `Every place here is walked.` when all
  main places are walked, and ignores an unknown walked id. Totals and family
  hash updated.
- Pins updated: `test_world_copy_receipt.gd` (107 rows, 57 non-opening,
  band/event empty counts 21/22), `test_dialogue_weather_variants.gd` (new
  text pins and a different-band negative control that is not itself a row).

## 5. Frames viewed

1. `DialogUI`: Deep Warden with the new Mycelium Field line "You walked the
   mycelium field. The record says a low basin of nine clumps of pale glow
   caps pooled between the crags. The caps brighten for a steady step, and
   you carried one through them." and the `Farewell.` button, after the
   Mycelium Field was recorded as the last walked place. This band was not
   one of round 10's three.
2. Codex before a walk: "Synmergia - the spawn plaza's wildlife" Places
   header reads "Next unwalked: Meadowhaven"; Meadowhaven, Haven, Gloamwood
   Meadow, Dark Highlands and The Sun Pans all show `NOT SEEN`.
3. Codex after walking Meadowhaven: header reads "Next unwalked: Haven";
   Meadowhaven shows the gold `SEEN` pill and Haven shows `NOT SEEN`.

## 6. Gates

- `godot --headless --path game --import`: exit 0, 0 errors.
- Smoke (`scripts/godot_test_runner.sh`): 25 passed, 0 failed.
- Focused batch (lore, splash, chronicle, dialogue UI, housing, graph): 20
  tests, 20 passed, 0 failed: `test_world_band_reactions`,
  `test_world_lore_speakers`, `test_world_lore_reader`,
  `test_world_lore_receipt`, `test_world_band_arrivals`,
  `test_world_copy_receipt`, `test_biome_bands`, `test_story_splash`,
  `test_chronicle_panel`, `test_dialogue_ui_flow`, `test_dialog_flow_live`,
  `test_dialog_modal_panel`, `test_dialogue_npc_attribution`,
  `test_dialogue_weather_variants`, `test_housing_plot`,
  `test_housing_persistence`, `test_housing_gaps`,
  `test_housing_door_furnishings`, `test_data_graph_receipt`,
  `test_data_graph_walker`.
- `scripts/godot_test_runner.sh --lint-sets`: OK, 820 names declared, 873
  runnable, 53 pinned.
- `python3 scripts/check_docs_links.py`: Markdown links OK (353 files).
- `python3 scripts/task_ids.py check`: task keys ok (106 rows, max T132).
- `npm run sync:data`: exit 0; `npm run check:data`: mirror current, 59
  categories.
- tresridge lint: 59 families, 1444 records, 3514 edges, 0 violations,
  0 warnings. tresridge graph `--against`: 0 added, 0 removed, 0 changed,
  1 not inferable.
- `npm run test:codex-graph`: 13 passed, 0 failed. `npm run verify:codex`:
  18 passed, 0 failed.
- `npx tsc --noEmit`: exit 0. `git diff --check`: exit 0.
