# T0G37A-SYN-CD3J3 -- world lane round 37

Branch `freebuff/r37` off latest `cairn` at `52806514`. PR #620 into `cairn`,
merged with a merge commit when the checks are green.

## What landed

- Terrain bypass windows are per thread: `TerrainGen._bypass_axes` keyed by
  `OS.get_thread_caller_id()` with `push_shape_bypass()` / `pop_shape_bypass()`
  replaces the process-wide static `_shape_bypass` / `_coast_bypass` ints. The
  waterfall worker can no longer put deck vertices on bypass-law heights while
  walk reads use shaped law. Terrain law itself is unchanged.
- Proof first: D1 failed at 0.034 m on current `cairn`, and deterministic D4
  failed at 0.222 m with the worker holding the bypass; after the fix both are
  0.003 m and D4b confirms the bypass law differs by >0.05 m on deck corners.
- `test_story_splash`: `ZONE_LINES` is stale; `splash_banner.gd` no longer
  defines it. The test reads `DataService.get_lore_for_zone(zone_id)` for each
  zone's authored `title` and `first_sight` line instead.
- Closure ceiling re-pinned to 131,290 after the latest-cairn merge (+36 lines
  over the latest cairn's 131,254, all in `terrain_gen.gd`, no new file or UI
  screen).
- Fresh eye-level frames after the trim in
  `reports/T0G2X6-SYN-SNW5K_frames/`: `round37_after_snow_edge.png`,
  `round37_after_sky_horizon.png` and `round37_after_dry_ground.png`.
- Checks: focused set 15 passed / 0 failed; lint 5 passed / 0 failed; autoload
  audit PASS; docs links OK; tasks gate PASS and day index regenerated.

Full report: `reports/T0G37A-SYN-CD3J3_ROUND37.md`.
