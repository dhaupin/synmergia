# T0G39A-SYN-R39SD -- world lane round 39: the wet shore band is metres along the ground

Task key: `T0G39A-SYN-R39SD`. Branch `freebuff/r39` off `cairn` at `717a64d9`.
PR #643 into `cairn`, merged with a merge commit when the checks are green.

## 1. Round 38 close-out (unverified items)

### `test_clipmap_near_cover`

- Before: the test hung and failed with a script error
  `Trying to assign value of type 'Nil' to a variable of type 'PackedVector3Array'`
  at N2 (`r39_nearcover.log`, `r39_nearcover_direct.log`).
- Cause: round 38's shoreline split drops wholly-under-sea triangles, so a ring
  that is all ocean emits no land triangles. Around the Sun Pans the island is
  ~560 m across; rings 2..4 (624..4992 m) are wholly under the sea, so those
  three ring meshes had an empty ground array. `_apply_mesh` still added that
  empty surface (engine error `Mesh created without vertex array`), and N2/N3
  read `surface_get_arrays(0)[Mesh.ARRAY_VERTEX]` as a typed
  `PackedVector3Array` and stopped the script.
- Fix: `globe_clipmap.gd` `_apply_mesh` only adds a ground surface when the
  vertex array is non-empty (`has_ground`), tracks the real surface indices for
  water/sheet, and counts an all-sea ring as 0 tris. `test_clipmap_near_cover`
  skips a surface with no vertex array (an empty mesh draws no triangles).
- After: **test_clipmap_near_cover PASS** (14 s, N0..N3: 0/13580 2 m samples
  uncovered, 0 base triangles over the near patch square, no engine errors).

### Savanna probe frames

- The round 38 savanna probe camera (`r38_after_shore_coast.png`) was at
  478.8 m elevation with `cam.far = 4000.0`. At that height the sea shell's
  horizon is ~4.4 km away, so the far plane cut the sea before the horizon and
  the sky's ground colour showed where the sea should be. That pale sheet was
  the far clip, not the coast.
- Set the probe far to **60000 m** in the new `probe_coast_frames_r39.gd` and in
  `probe_biome_hub_frames.gd` (the probe the savanna probe was copied from).
  The frame now shows the true sea to the horizon and the savanna coast meeting
  it (`round39_savanna_coast.png`); the pale 4000 m seat is kept beside it as
  `round39_savanna_coast_far4000_pale.png`.

## 2. The seam picked: the wet shore band

Round 38's cove frames and the fresh round 39 frames
(`round39_before_shore_band_waterline.png`) show a broad pale white/cyan band
covering the whole beach shelf at the cove; the sand strip above it is narrow
and the band reads as a flat wet sheet tens of metres deep.

Cause: the terrain splat shader measured every shore band in **height above
the sea line** (`above`). The cove beach is a flat shelf ~0.9 m above the sea
and ~30 m wide, so the height contour `0..1.8 m` covered the entire shelf:
the wet band (and its sky sheen) painted 30+ m of dry terrace as lapping wet
sand.

## The one law: the shore wet zone is measured along the ground

`game/data/shaders/terrain_splat.gdshader`, in the shore block:

- The shader already has the true smooth surface slope (`slope = 1 - cos(theta)`).
  The run from the waterline along the ground is
  `shore_tan = max(sqrt(max(2*slope - slope*slope, 0)) / max(1 - slope, 0.05), 0.02)`
  and `shore_m = above / shore_tan`. The 0.02 floor keeps flat ground finite,
  so a level shelf above the shore stays dry.
- The wet band (`u_shore_wet_m`), the broken foam lace (`u_shore_foam_m`) and
  the crisp surf lip (0.2..0.3 m of ground) now read `shore_m`. The dry beach
  strip (`u_beach_strip_m`) stays a height band above the wet zone, and the
  shallow-water tint stays a depth band.
- Uniform names and values are unchanged (`u_shore_wet_m = 1.8`,
  `u_shore_foam_m = 0.45`, `u_beach_strip_m = 1.4`, colours, sea radius).
  The sea shell, sea shader, terrain law, snow law, sky, grass counts and
  `terrain_gen.gd` are untouched (autoload closure ceiling unchanged at
  131,290).

## Measured before and after

`game/tests/test_shore_band_r39.gd`:

- S1 source pins: the `shore_m` conversion is in the shader and the wet band,
  foam line and surf lip read it; the dry beach strip stays height-based; the
  round 38 close-out guards are present.
- S2 geometry: sixteen 1 m transects at the cove; seven cross the shore and
  carry a wet band. Band run from the waterline (weight > 0.2):
  - old height law: **mean 52.7 m, worst 87.0 m**
  - new ground-run law: **mean 4.1 m, worst 8.0 m**

Before the shader change the test fails S1 and S2's new-law leg; after it
passes 8 checks.

## Fresh eye-level frames

All 1280x720 lavapipe frames with `SYN_SKY_PHASE=0.25` and probe far 60000 m,
committed in `labs/tasks/reports/T0G2X6-SYN-SNW5K_frames/`:

- `round39_before_shore_band_waterline.png` /
  `round39_after_shore_band_waterline.png`
- `round39_before_shore_band_overlook.png` /
  `round39_after_shore_band_overlook.png`
- `round39_before_shore_band_far_shore.png` /
  `round39_after_shore_band_far_shore.png`
- `round39_savanna_coast.png` (round 38 close-out, far 60000 m) and
  `round39_savanna_coast_far4000_pale.png` (the round 38 probe frame at far
  4000 m).

In the waterline after frame the wide pale sheet is gone: a thin sand beach
strip runs to a narrow wet/foam line at the waterline. No reference images or
assets were copied.

## Gates

- Focused set (`r39_focused.log`): **8 passed, 0 failed** -- `test_shore_band_r39`,
  `test_terrain_splat_skin`, `test_clipmap_near_cover`, and the five lint tests.
- Wider focused set (`r39_checks.log`): **9 passed, 0 failed** --
  `test_shore_band_r39`, `test_shore_split_r38`, `test_terrain_splat_skin`,
  `test_clipmap_near_cover`, `test_clipmap_global_lattice`,
  `test_terrain_shape_t149`, `test_sea_water`, `test_autoload_audit` (131,290
  lines, PASS), `test_road_deck_conform`.
- Added `test_shore_band_r39` to `[world]` and `probe_coast_frames_r39` to
  `[untriaged]` in `scripts/testsets.conf`; `--lint-sets` OK (897 names, 50
  pinned untriaged).
- `probe_coast_frames_r39` run under Xvfb + lavapipe (`r39_probecheck.log`):
  camera far 60000, savanna_coast frame saved, 4 passed 0 failed.
- `python3 scripts/check_docs_links.py`: Markdown links OK (1173 files).
- `sh scripts/tasks_gate.sh` PASS (108 tasks, 6 open, 0 errors) and
  `python3 scripts/tasks_log.py index --all` regenerated the day index.
