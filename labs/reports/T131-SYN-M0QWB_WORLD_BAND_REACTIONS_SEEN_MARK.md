# T131-SYN-M0QWB -- world lane round 10: band-aware reactions and seen marks

Task key: `T131-SYN-M0QWB`. Branch cut from `cairn` at `48c1855c` (after the
scale and experiences rounds were pulled in). No new panel, no map layer, no
new art, no new zones, no copied prose.

## 1. Band-aware reactions

`DialogueVariantData` gains an optional `last_band` condition and
`lore_source_id()` (returns `last_band` when set, else `lore_zone`).
`DialogService` resolves the same `{lore_detail}` placeholder from that
source and reads the live last walked place from
`ZoneManager.last_visited_place_id` (with `set_last_band_override` as the
test seam).

Three existing speaker rows at priority 1:

| Speaker | Tree / node | Band | Base zone |
|---|---|---|---|
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_crag_ring` | `zone_deep_root_camp` |
| Deep Warden | `deep_warden_greeting` node 4 | `biome_underworld_dead_grove` | `zone_deep_root_camp` |
| Haven elder | `village_elder_greeting` node 4 | `biome_moon_rim` | `zone_village_center` |

Each row contains only `{lore_detail}` in its text and no band prose copied
from the lore rows. The line appears only when its band is the last walked
place; entering a zone or walking another band clears it.

## 2. Seen mark

- `ZoneManager` owns the shared visit ledger: `VISITED_STORAGE_KEY =
  "synmergia.visitedPlaces"`, `last_visited_place_id`, `visit_ledger_json`,
  `web_ledger_script(payload)` and `_publish_visit_ledger` on web via
  `JavaScriptBridge`, fired from `note_place_visit` and
  `clear_session_visits`.
- Chronicle "Places You Have Walked" headings read `<Title> [seen]` for
  walked places.
- Web Codex: `src/lib/codex.ts` exposes `VISITED_PLACES_KEY`,
  `readVisitedPlaces`, `lorePlaces`, `placeRows` and `placeMark` (`seen` /
  `not seen`); `CodexPage.tsx` renders a `Places` block on `world_content`
  entries with a gold `SEEN` pill or a muted `NOT SEEN` pill for every place.
- No new panel and no map layer.

## 3. Graph and mirror

New curated edge `dialogue_variants.last_band -> biomes` (ref, optional) in
`scripts/gen-relations.mjs`. Regenerated `game/data/relations.json`,
`game/core/data/relation_families.gd`, `labs/data-authoring-baseline.md`,
`src/data/godot_data.json`. Pins: 59 families, 1439 records, 131 rules (128
edges + 3 path), 3516 walked edges (Codex), 3499 edges (tresridge lint), 146
orphans, 2 checkFirst, 55 leaves, 13 dangling. New edge hash `eb58d7cf...`,
Codex family hash `9dc0fe16...`.

## 4. Receipts

- New `game/tests/test_world_band_reactions.gd` (12/0, `[world]` and `[ui]`):
  each reactive line appears only after its band is the last walked place,
  clears after a zone or another band, uses `{lore_detail}` and contains no
  copied band prose; the live reader returns the same last band; every
  walked place title carries the seen mark once and only walked places are
  listed in the Chronicle.
- `scripts/test_codex_graph.mjs` (12/0): new seen-mark receipt checks the
  localStorage key, the `seen` / `not seen` marks and once-per-place rows on
  `world_content` pages.
- Updated pins/tests: `test_dialogue_weather_variants`, `test_world_copy_receipt`,
  `test_world_lore_speakers`, `test_world_lore_reader`,
  `test_data_graph_receipt`, `test_data_graph_walker`,
  `scripts/testsets.conf`.

## 5. Frames viewed

Rendered at 1280x720 (Godot under Xvfb + Vulkan for the panel frames; the
web Codex in the preview browser). Probe script removed before commit.

1. `DialogUI`: Deep Warden speaker row and the band-reactive line "You came
   back through the crag ring. The record says a ring of twelve leaning stone
   slabs dropped around the Root Camp. I count every slab on my rounds, and
   now you have walked them too.", with the `Farewell.` button below, after
   the Crag Ring was recorded as the last walked place.
2. `ChronicleUI`: "Places You Have Walked" heading and gold `The Root Camp
   [seen]` and `The Crag Ring [seen]` rows with their lore prose.
3. Web Codex: category "World Content", entry "Synmergia - the spawn
   plaza's wildlife", Places block with Meadowhaven carrying the gold `SEEN`
   pill and Haven, Gloamwood Meadow, Dark Highlands and The Sun Pans carrying
   muted `NOT SEEN` pills.

## 6. Gates

- `godot --headless --path game --import`: exit 0, 0 errors.
- Smoke (`scripts/godot_test_runner.sh`): 25 passed, 0 failed.
- Focused batch (lore, splash, chronicle, dialogue UI, housing, graph): 20
  tests, 20 passed, 0 failed. `test_world_band_arrivals` first failed on its
  old Chronicle title checks; updated to expect `[seen]` and rerun green.
  Tests: `test_world_band_reactions`, `test_world_lore_speakers`,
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
- `python3 scripts/check_docs_links.py`: Markdown links OK (352 files).
- `python3 scripts/task_ids.py check`: task keys ok (106 rows, max T131).
- `npm run sync:data`: exit 0; `npm run check:data`: mirror current, 59
  categories.
- tresridge lint: 59 families, 1439 records, 3499 edges, 0 violations,
  0 warnings. tresridge graph `--against`: 0 added, 0 removed, 0 changed,
  1 not inferable.
- `npm run test:codex-graph`: 12 passed, 0 failed. `npm run verify:codex`:
  18 passed, 0 failed.
- `npx tsc --noEmit`: exit 0. `git diff --check`: exit 0.
