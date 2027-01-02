# T0G37A-SYN-CD3J3 -- world lane round 37: thread-local bypass windows, splash lore test, fresh eye-level frames

Task key: `T0G37A-SYN-CD3J3`. Branch `freebuff/r37` off `cairn` at `324eebfe`
(after merging the latest cairn), PR #620 into `cairn`, merged with a merge
commit when the checks are green.

## What changed

- Terrain bypass law (`game/scenes/worlds/terrain_gen.gd`): `_shape_bypass`
  and `_coast_bypass` were process-wide static ints. A waterfall worker thread
  running `cliff_fall_site_uncached` -> `river_specs_cached` -> `river_springs`
  opened `_shape_bypass=1` while the main thread built the road deck in
  `globe_clipmap._build_deck`, so deck vertices got pre-shape bypass heights
  while later walk reads got the shaped law. Bypass windows are now per thread:
  `_bypass_mutex`, `_bypass_axes` keyed by `OS.get_thread_caller_id()`,
  `_bypass_state()`, `_bypass_add()`, `push_shape_bypass()` and
  `pop_shape_bypass()`. Every old static reference in `_terrain_height_base`,
  `_terrain_height_base_nowrap`, `rock_specs` and the river/coast tracing call
  sites now uses the per-thread state. No terrain law constant or formula was
  changed.
- Proof before the fix, on the pre-fix `cairn` head: `test_road_deck_conform`
  D1 failed with worst **0.034 m** (`deck_r37_before.log`), and a deterministic
  D4 that holds the shape bypass on a worker thread while the clipmap builds
  failed with worst **0.222 m**. After the fix D1 and D4 both read **0.003 m**
  over 204 deck vertices; D4b confirms the bypass law still differs from walk
  law on the deck corners by more than 0.05 m. `test_road_deck_conform` passes
  6/6 checks.
- `test_story_splash` (`game/tests/test_story_splash.gd`): `ZONE_LINES` is
  stale -- `game/ui/components/splash_banner.gd` no longer defines it; zone
  title and first-sight lines now live in authored `world_content` lore rows
  read through `DataService.get_lore_for_zone(zone_id)` (`title`,
  `first_sight`). The test now asserts that every splash zone has an authored
  lore title and `first_sight` line instead of reading the removed
  `ZONE_LINES` table. Before it raised `Invalid access to property or key
  'ZONE_LINES'` (`story_splash_r37_before.log`); after it passes with no script
  error. No other lane is involved.
- Autoload closure ceiling (`game/tests/test_autoload_audit.gd`): after the
  rebase onto latest `cairn`, measured **131,244 > 131,215 (+29)**; re-pinned
  `AUTOLOAD_CLOSURE_LINE_CEILING := 131244` with a receipt comment. All +29
  lines are in `scenes/worlds/terrain_gen.gd` (thread-local bypass helpers and
  call-site rewrites); 314 files, no new file, no UI screen in the closure, and
  `AUTOLOAD_CLOSURE_BANNED` is clean.

## Fresh eye-level captures after the trim

All three are 1280x720 lavapipe frames from the live `globe_world.tscn` with
`SYN_SKY_PHASE=0.25` (noon sky pin so the sky clock is repeatable). They are
committed beside the round 36 frames in
`labs/tasks/reports/T0G2X6-SYN-SNW5K_frames/` ("same place as before"):

- `round37_after_snow_edge.png`: same eye site as round 36 (ring 0.38, bearing
  30, looking inward down the peak). Snow edge after the trim, with snow
  tongues and a level horizon.
- `round37_after_sky_horizon.png`: same eye site as round 36 (ring 0.40,
  bearing 30, tangent). Level sky horizon and continuous cloud deck with no
  pale wedge.
- `round37_after_dry_ground.png`: eye-level frame at the dry savanna anchor
  `dir=(0.94071, 0.22700, -0.25205)`, camera 1.8 m above the walk surface,
  showing the restored dry turf after the round 36 paint pass.

No reference images or assets were copied; the RE-WILD screenshots were
direction only.

## Gates

- Focused set (runner, 4 jobs, on the branch before the latest cairn rebase):
  **15 passed, 0 failed** -- `test_road_deck_conform`, `test_story_splash`,
  `test_autoload_audit`, `probe_clipmap`, `probe_terrain_climate`,
  `probe_terrain_planet`, `probe_terrain_backend`, `probe_ground_riding`,
  `test_road_surface`, `probe_road_bridges`, `test_river_water_features`,
  `probe_scatter_ground_law`, `test_terrain_shape_t149`,
  `test_terrain_determinism`, `test_prop_ground_agreement`.
- After rebasing onto latest cairn (`324eebfe`):
  `test_road_deck_conform`, `test_story_splash`, `test_autoload_audit` pass
  together (**3 passed, 0 failed**); `probe_clipmap` passes alone in 179 s
  (G5a trials 12/15/17 ms, G5b under 120 ms). A 20-test 5-job rerun under
  concurrent load hit the `probe_clipmap` timing gates; the isolated run above
  is the timing receipt.
- Lint set (`lint/test_lint_autoload`, `charset`, `general`, `indentation`,
  `syntax`): **5 passed, 0 failed**.
- `test_autoload_audit` after re-pin: measured 131,244 lines over 314 files,
  PASS.
- `python3 scripts/check_docs_links.py`: Markdown links OK (1154 files).
- `sh scripts/tasks_gate.sh`: PASS (97 tasks, 6 open, 0 errors);
  `python3 scripts/tasks_log.py index --all` regenerated the day index.
