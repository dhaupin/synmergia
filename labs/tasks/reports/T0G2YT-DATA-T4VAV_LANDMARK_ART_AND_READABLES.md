# T0G2YT-DATA-T4VAV -- Landmark icon paths and map markers, plus Home Ring readables

Round 21 DATA lane. PR #585 into `cairn`.

## 1. Landmark icon path and map marker law

`LandmarkData` now carries:

- `icon_path: String` -- a real PNG under `res://icons/landmarks/`.
- `map_marker: String` -- an authored marker kind, never empty and never the
  retired `map_icon = "site"` default.

All 15 landmark rows now have both fields. The 15 icons were minted by
`scripts/gen_icons.py` (new `landmarks` family colour), imported by Godot, and
checked for existence and ink by `test_icon_paths`. The world map now reads
`map_marker` in `world_map._atlas_marker_type()` (`town` -> town glyph,
`gate` -> gate glyph, `ankh`/`shrine` -> ankh glyph, the rest fall back to the
point-of-interest glyph). `test_map_landmark_wiring` checks the new reader.

Gate: `test_landmark_catalog.gd` section E fails if any landmark row has an
empty `icon_path`, a path outside `res://icons/landmarks/`, a path that does
not exist on disk, or a `map_marker` that is missing/unknown/`site`.

### Before / after counts

| Measure | Before | After |
| --- | --- | --- |
| Landmark rows | 15 | 15 |
| Rows with `icon_path` that exists | 0 / 15 | 15 / 15 |
| Rows with authored `map_marker` (not default `site`) | 0 / 15 (`map_marker` absent; 7 / 15 had a non-default legacy `map_icon`) | 15 / 15 |

## 2. Readables at the remaining Home Ring seats

All 15 landmark rows already had one readable, but the Home Ring band had one
readable at the saddle only. The pass and high shoulder structures had no
readable at their seats. Added, grounded in the saddle stone and High Tarn
lore:

- `lore_home_ring_pass_cairn.tres` -- `The Pass Cairn of the Home Ring`, seated
  at `landmark_home_ring` / `home_ring_pass`.
- `lore_home_ring_high_shoulder_waymark.tres` -- `The High Shoulder Waymark of
  the Home Ring`, seated at `landmark_home_ring` / `home_ring_high_shoulder`.

Both name real records (`Bran`, the `Akkan` clans, `High Tarn`, `Ysolde`) and
use the world's plaque voice. `GlobeWorld._spawn_landmark_lore_prop` already
seats anchor readables at the anchor dir; the reachability and boards/lore
gates now pin 31 lore sources (14 hub + 17 landmark) and check every named band
anchor has a readable at its seat.

## 3. Checks

- Focused Godot set (18 tests, `GODOT_BIN=/tmp/godot/godot JOBS=2`): PASS --
  `test_landmark_catalog`, `test_map_landmark_wiring`,
  `test_world_boards_and_lore`, `test_content_reachability`,
  `probe_biome_landmark`, `test_data_naming_lint`, `test_data_graph_receipt`,
  `test_data_graph_walker`, `test_icon_paths`, `test_world_copy_receipt`,
  `test_quest_completability`, `test_content_ref_integrity`,
  `test_dead_content_wiring`, `test_title_grant_parity`,
  `test_world_content_builder`, `test_world_quests`,
  `test_world_quest_finding`, `test_autoload_audit`.
- `npm run test:codex-graph`: 18/18 PASS (totals updated: 62 families, 1746
  records, 7228 edges, 100 orphans/leaves; family-count hash updated).
- `npm run verify:codex`: 19/19 PASS.
- `npm run check:data`: PASS (mirror current; leaf manifest 100/100).
- `npm run check:docs-graph`: PASS.
- `python3 scripts/gen_icons.py --check`: PASS (868 referenced, 0 residue).
- `sh scripts/tasks_gate.sh`: PASS; `python3 scripts/tasks_log.py index --all`
  and `python3 scripts/task_ids.py check --legacy` checked.

## 4. Round 20 frames

The round 20 captures stay in the gitignored
`game/captures/agent/landmark_r20/` folder: `round20_high_tarn.png`,
`round20_home_ring_saddle.png`, `round20_home_ring_pass.png`,
`round20_home_ring_high_shoulder.png`, `round20_deep_root_arch.png`. They are
ignored by `.gitignore:69 game/captures/`. The merged PR #568 cannot receive
new uploaded files through the available tooling, so the frames stay where the
probe script put them and are linked from the round 20 report:
`labs/tasks/reports/T0G2S8-DATA-HDPCX_LANDMARK_SEATS_AND_RECEIPT.md`.
