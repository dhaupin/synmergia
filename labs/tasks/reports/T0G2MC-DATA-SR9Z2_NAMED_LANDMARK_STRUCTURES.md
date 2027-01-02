# T0G2MC-DATA-SR9Z2 -- DATA round 19: placed named landmarks get real structures and readables

Task key: `T0G2MC-DATA-SR9Z2`. Branch `freebuff/data-r19` off `cairn`.
PR into `cairn`: **#557**.

## 1. Structures and readables

`game/entities/biome_landmark.gd` now owns seven named world-landmark kinds in
the same builder dialect as the biome landmarks (origin at the base, +Y radial
up, palette-only primitives, `DressMerge` fold, `PropCollider`, deterministic
seeds). `kind_for_landmark` maps each full landmark id to its kind, and
`place_landmarks` builds every known main-world row into `biome_landmarks`, so
`GlobeWorld._spawn_landmark_lore_prop` seats each readable on its own structure.
Haven Shore and the two capitol-strand landmarks carry authored tangent seat
offsets so they clear the starter village and capitol monolith:

| Landmark | Kind / seat | Structure | Readable (`lore_sources.landmark_id`) |
| --- | --- | --- | --- |
| `landmark_haven_shore` | `haven_shore`, offset (10, 0, 18) | Limestone landing slab, tablet-bearer waystone, two harbor posts with amber lanterns, bronze-bound bollards, rope. | `lore_haven_shore_first_stone` -- "The First Stone of Haven" |
| `landmark_gloamwood_meadow` | `gloamwood_meadow`, record dir | Thistle-cut boundary stone, split-rail fence both sides, hanging pale lantern, stile steps. | `lore_gloamwood_meadow_stile` -- "Boundary Stone at Gloamwood Meadow" |
| `landmark_gull_island` | `gull_island`, record dir | Basalt survey cairn, Concord mast with teal beacon, survey stele, moor posts with ropes. | `lore_gull_island_survey_cairn` -- "Survey Cairn Plaque on Gull Island" |
| `landmark_high_tarn` | `high_tarn`, record dir | Snow-capped dark rim, six-layer ash cairn, Stair Keeper ember stone, kerbed melt channel and spill lip, side stair blocks. | `lore_high_tarn_spill_weir` -- "Stair Cairn Plaque at the High Tarn" |
| `landmark_sundered_strait` | `sundered_strait`, record dir | Timber tide-beacon deck on four braced pilings, broken keel ribs, chart table, ladder, lamp mast with teal channel panels. | `lore_sundered_strait_tide_beacon` -- "Tide Beacon Chart at the Sundered Strait" |
| `landmark_novo_concord` | `novo_concord`, offset (-29.4, 0, 17) | Stone quay, Concord ledger monolith with glow glyph, blue banner mast, bronze-bound bollards, cargo. | `lore_novo_concord_strand_ledger` -- "Concord Waterfront Plaque" |
| `landmark_nexus_central` | `nexus_central`, offset (31.2, 0, 18) | Old-world gantry gate: copper-banded pylons, lit lintel, dormant machine wheel, threshold steps, hanging lamps. | `lore_nexus_central_gate_plaque` -- "Old-World Gate Plaque at Nexus Central" |

Each readable body is 5 sentences, names its referenced record and follows the
existing hub/dialogue/zone lore for that place. `lore_sources` total is now 27:
14 hub + 13 landmark readables.

The Sundered Strait readable sits on the beacon deck (the channel is water), so
`lore_sources.world_offset.y` now lifts a landmark readable above its ground
seat; the globe's landmark seat path applies it and all ground-seat sources
keep y = 0.

## 2. Dropped deliberately

- `landmark_home_ring`: a band of ridgelines, zero `dir`, empty `zone_id`. It
  has no single point to stand a structure on and stays out of the structure
  and readable set.
- `landmark_deep_root`: a whole world (the underworld), zero `dir`,
  `world_id = "underworld"`. It is not a placed main-world site and cannot
  carry a surface readable.

Both are named in `test_content_reachability` and `probe_biome_landmark`, and
`place_landmarks` refuses them.

## 3. Gates

- `test_content_reachability`: all 27 lore sources pass the zone / landmark /
  structure-builder door; a new positive check proves all seven named landmarks
  resolve to a builder; both dropped landmarks are proven builder-free; the
  negative controls now use `landmark_home_ring` (refused for no builder) and
  `landmark_deep_root` (refused as a non-placed world-level landmark).
- `test_world_boards_and_lore`: pins 14 hub + 13 landmark sources (27 total).
- `probe_biome_landmark`: builds all 6 biome kinds + 7 named kinds (13), keeps
  the weight/fold/palette/height/determinism checks, and proves placement skips
  the dropped Home Ring band and Deep Root world row.
- Boot closure: the new named-landmark builders take the autoload compile
  closure to 129,811 lines, so `test_autoload_audit`'s measured ceiling moves
  from 129,800 to 129,850 (same small-margin pattern as the earlier rounds).
- Codex graph after merging current `cairn` (which retired The Bench world and
  its leaf): records 1742, edges 7205, orphans/leaves 100 (all listed leaves);
  codex totals/family hash updated in `scripts/test_codex_graph.mjs`, web mirror
  `src/data/godot_data.json` synced.

Focused results: Godot `probe_biome_landmark`, `test_content_reachability`,
`test_world_boards_and_lore`, `test_data_naming_lint`,
`test_data_graph_receipt` PASS (5/5); `test:codex-graph` 18/18; `verify:codex`
19/19; `check:data` / leaf manifest OK; `check:docs-graph` OK;
`scripts/tasks_gate.sh` PASS. Live client skipped; receipts are headless only.

## 4. Still open

- The High Tarn and Sundered Strait record dirs sit in low raw terrain (the
  strait is the authored channel; the tarn dir does not land on an authored
  high lake bowl). Structures are placed at the shipped record directions as
  required, but terrain at the tarn site may need a later terrain-lane pass if
  the place should read as a mountain bowl in the live world.
- No rendered visual receipt was captured for the seven new structures; only
  geometry, palette, AABB and placement gates ran headless.
