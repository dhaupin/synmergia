# T0G38A-SYN-5R38A -- world lane round 38: the far waterline follows the true coast

Task key: `T0G38A-SYN-5R38A`. Branch `freebuff/r38` off `cairn` at `f101630c`,
merged with the latest `cairn` at `40f931a3` (board row, README and day index
conflicts resolved; gate and index re-run) before the PR checks. PR #635 into
`cairn`, merged with a merge commit when the checks are green.

## The seam picked, and why

Round 37's eye-level frames (`round37_after_dry_ground.png`) show the waterline
along the savanna coast as a wide flat pale shelf between the green slope and
the grey sea, with a hard stepped (sawtooth) landward edge. The round 38
before frames at the cove (`round38_before_beach_waterline.png`,
`round38_before_beach_far_shore.png`) show the same thing at the far shore:
flat pale-blue strips at the waterline of the far hills. The closest waterline
(sand, wet edge, foam, surf at the cove) reads correctly; the seam is the
**far coast waterline**.

Cause: the clipmap rings are `SEG = 128` angular cells (2.8 deg, about 981 m on
the 20 km planet) by `RSUB = 8` radial cells. A ring quad that straddles the
sea line (one corner on land, one under the sea) was drawn as two big flat
triangles. Its chord plane crosses the sea tens of metres off the true shore,
so hazed ground floats over the ocean as a pale shelf with straight sawtooth
edges, and the sea-side part of the same triangles z-fights the translucent
sea shell.

## The one law

`game/scenes/worlds/globe_clipmap.gd`, **the shoreline split law**:

- `COAST_SPLIT_LEVELS: int = 4` (new constant, anchored at `SEG`/`RSUB`).
- `_emit_quad` now calls `_emit_coast_quad(st, upper[ci], upper[cj],
  lower[cj], lower[ci], 0)`. A quad whose corners straddle `_sea`
  (`_straddles_sea4`) is split into four sub-quads at its edge midpoints
  (`_edge_mid`, each midpoint sampled from the same ground law through
  `_vertex_of`), recursively, up to `COAST_SPLIT_LEVELS` deep. Only
  straddling sub-quads keep splitting, so the cost stays near the coast.
- `_emit_land_tri` emits only the land side: wholly-above-sea triangles go
  through `_emit_base_tri` as before, wholly-at/below-sea triangles are not
  drawn (the sea shell is the water there), and straddling triangles are
  clipped on the sea plane with crossing vertices interpolated from the
  corners' own samples (`_sea_cross`).
- `_ring_tris[level]` now counts the emitted ground vertices instead of the
  fixed `RSUB * SEG * 2` formula.
- Both ring build paths (`_step_ring` and the cold `_derive_job_arrays`) go
  through `_emit_quad`, so the law is the same in both.

Named anchors not moved: `SEG = 128`, `RSUB = 8`, `INNER_R_FRAC = 0.0078`,
`CAP_ROW_FRAC`, the sea level (4.565 m), the sea shell radius and resolution,
the sea shader (colours, alpha, foam, shallow law), the terrain splat shader,
the snow law, the sky and the grass counts are all unchanged. `terrain_gen.gd`
is not touched, so the autoload closure count is unchanged (131,290).

## Measured before and after

Geometric measurement (`game/tests/test_shore_split_r38.gd`, S2): along
seven shore-normal transects at the savanna coast, for every direction where
the true ground is more than 1 m below the sea, measure the drawn ring ground
height and the furthest offshore point where drawn ground still floats above
the sea.

- On `cairn` before (`r38_split_before.log`): worst overhang **32 m** offshore,
  peak float **54.03 m** above the sea over true seabed. S1 and S2 both fail
  (0 passed, 2 failed).
- After (`r38_split_after.log`): worst overhang **0 m**, peak float **0.52 m**
  (the split cell's own sampling). S1 and S2 both pass (2 passed, 0 failed).
- Straddling quads at the savanna centre: 72 (ring 3: 28, ring 4: 44). After
  the split, coast cells are about 123 m x 20-39 m in ring 3/4 instead of
  981 m x 156-312 m.

## Fresh eye-level frames (before and after)

All 1280x720 lavapipe frames from the live `globe_world.tscn` with
`SYN_SKY_PHASE=0.25`, player at the cove strand, 1.8 m eye height, committed
beside the round 36/37 frames in
`labs/tasks/reports/T0G2X6-SYN-SNW5K_frames/` ("same place as before"):

- `round38_before_beach_overlook.png` / `round38_after_beach_overlook.png`
- `round38_before_beach_waterline.png` / `round38_after_beach_waterline.png`
- `round38_before_beach_far_shore.png` / `round38_after_beach_far_shore.png`

The near beach (sand, wet band, foam, surf at the cove) is unchanged. The far
hills' waterline geometry changes: in the waterline view 8,593 pixels in the
land band y 150-380 differ by more than 12 levels (max 166). The sea animates
with TIME, so pixel diffs over water are not a metric; the S2 geometry legs
are the measurement of the law.

No reference images or assets were copied.

## Gates

- Focused set (`r38_focused.log`): 7 passed, 0 failed of 9 with 4 jobs -
  `test_shore_split_r38`, `test_clipmap_global_lattice`,
  `test_terrain_splat_skin`, `test_terrain_shape_t149`, `test_sea_water`,
  `test_autoload_audit` (131,290 lines, PASS), `test_road_deck_conform`.
  `test_detail_install_budget` passed alone (`r38_budget.log`, JOBS=1) - it
  only failed its tick gate under 4-job concurrent load.
- `test_clipmap_teleport_budget` fails T7c on `cairn` without this change too
  (`r38_teleport_cairn.log`, T164 waterfall ribbon race, waited 611 ms,
  points 15/15); it is pre-existing and unchanged by this round.
- Lint set (`lint/test_lint_autoload`, `charset`, `general`, `indentation`,
  `syntax`): 5 passed, 0 failed (`r38_lint.log`).
- `sh ./scripts/godot_test_runner.sh --lint-sets`: OK (new test filed in
  `[world]` in `scripts/testsets.conf`).
- `python3 scripts/check_docs_links.py`: Markdown links OK (1160 files).
- `sh scripts/tasks_gate.sh`: PASS; `python3 scripts/tasks_log.py index --all`
  regenerated the day index.
- After merging `cairn` at `40f931a3`: `test_shore_split_r38`,
  `test_terrain_splat_skin`, `test_terrain_shape_t149`, `test_sea_water`,
  `test_autoload_audit`, `test_road_deck_conform` **6 passed, 0 failed**
  (`r38_merged_focused.log`); `--lint-sets` OK (`r38_merged_lintsets.log`).
