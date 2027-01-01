# T0G2JS-DATA-RNRM1 -- DATA round 18: cut the codex orphans honestly, and more landmark readables

Task key: `T0G2JS-DATA-RNRM1`. Branch `freebuff/data-r18` off `cairn`.
PR into `cairn`: **#546**.

## 1. Orphans cut honestly: 108 -> 101

The codex graph had **108** leaves/orphans before this row and has **101**
after it. Seven records gained a real declared relation that was already a fact
in their data:

- `gliders.model_path -> models` -- a virtual path edge with pattern
  `res://data/models/gliders/<model>.glb`. Each glider `MountData` record
  already named its own model row; the graph only had the mounts directory
  pattern, so the six glider model records (`glider_drift_kite`,
  `glider_gullwing_shade`, `glider_reclaimer_ribs`, `glider_sewn_swallow`,
  `glider_storm_spine`, `glider_weaver_kite`) read as orphans. They are now
  linked by real incoming edges, and their six leaf declarations were removed.
- `quests.objectives.record_id -> oceans` -- `quest_cross_the_cistern`'s swim
  step already named `ocean_deep_root_pool` as its target; it now also carries
  the canonical `record_id` (as newer quests do), and the curated record_id
  edge accepts `oceans`. `ocean_deep_root_pool` leaves the leaf list.

The remaining 101 codex-graph orphans are all genuinely code-owned or
category-owned records (balance config, security gates, targets, signs,
quality, roads, general skills, code-granted titles/achievements/classes,
etc.). Every one is listed in `game/data/leaf_manifest.json` with a reason and
a boot-reachable reader symbol.

### Gate and negative control

- `scripts/leaf_manifest_rule.mjs` holds the one rule:
  `unlistedOrphanFailures(manifestLeaves, orphans)` returns one failure for
  every graph orphan that has no manifest entry.
- `scripts/check_leaf_manifest.mjs` now calls that shared rule. It runs under
  `npm run check:data` and fails on a new orphan.
- `scripts/test_codex_graph.mjs` leg `leaf manifest gate lists every orphan and
  refuses an unlisted new orphan (negative control)` proves the rule passes on
  the current graph and fails for a fabricated unlisted orphan
  (`models:probe_unlisted`, check-first).

Regenerated `relations.json` (62 families, 151 edges + 5 path edges + 1 deep
edge = 157), `relation_families.gd`, `labs/data-authoring-baseline.md`, leaf
manifest (101) and `src/data/godot_data.json`.

## 2. Landmark lore

Four new readable `lore_sources` records stand at the remaining biome landmarks
through `lore_sources.landmark_id`, the same door the Boundary Stone and Fen
Marker use (`GlobeWorld._spawn_landmark_lore_prop`, seated on the drawn ground
in the landmark's own tangent frame):

- `lore_jungle_shrine_foundation` -- "Foundation Plaque at the Verdant Shrine"
  (`landmark_biome_jungle_shrine`): generations of keepers raised and added to
  the shrine, Oren leaves the oldest stones untouched, and the canopy stains
  the walls green.
- `lore_taiga_stela_rune` -- "Rune Plaque at the Frostpine Stela"
  (`landmark_biome_taiga_stela`): the stela was raised when the snowline was
  lower and marks the old taiga/tundra boundary; Torv clears its pebbles.
- `lore_savanna_totem_paint` -- "Painted Plaque at the Golden Veldt Totem"
  (`landmark_biome_savanna_totem`): the totem predates the Concord rate book,
  its rings count good grass years, and Sefa tends its base.
- `lore_tundra_cairn_traveller` -- "Traveller's Plaque at the Pale Cairn"
  (`landmark_biome_tundra_cairn`): a waymark on the old Home Ring road, each
  traveller adds a stone, and Sela keeps the board, windbreak and waymark.

Facts follow the existing hub notes and `world_content_main.tres` lore rows.
The other nine named landmarks are non-biome or region records (for example
the Home Ring has no zone) with no biome structure builder; the reachability
gate refuses a readable on a landmark the world does not build.

- `test_content_reachability` covers all 20 lore sources through its zone /
  landmark / structure-builder door; its two negative controls remain.
- `test_world_boards_and_lore` pins 14 hub + 6 landmark sources (20 total);
  each landmark readable names a placed main-world landmark in its own zone.

## Gates

- Focused Godot (JOBS=2, fresh clean import): `test_content_reachability`,
  `test_world_boards_and_lore`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_data_naming_lint`, `test_world_place_stories`,
  `test_world_quests`, `test_world_factions`, `test_dead_content_wiring` PASS
  (9/9).
- Node: `npm run test:codex-graph` 18/18 PASS, `npm run check:docs-graph` OK,
  `npm run check:data` OK, `npm run verify:codex` 19/19 PASS.
- `scripts/tasks_gate.sh`: PASS.
- Live client was skipped; receipts are headless only.
