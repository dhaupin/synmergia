# T0G2FK-SYN-2K6CQ -- world lane round 33: still water checked on every lake, and an Arch with a real silhouette

Task key: `T0G2FK-SYN-2K6CQ`. Branch `freebuff/t0g0rm-syn-k6p65` off `cairn`.
PR into `cairn`, merged when head checks are green.

## What this round fixes

Round 32 changed `still_water.gdshader` globally so every standing water body got
the bog darkening and mud tint, but only the Drowned Causeway pond was viewed.
The Emberreach Arch was still stacked stone boxes with no organic silhouette and
no surface relief. This round adds per-water murk so clear lakes read clear, and
rebuilds the Arch from lofted rock meshes with bump/cavity relief.

All frames are 1280x720 at `SYN_SKY_PHASE=0.4375`. Before and after frames are in
`T0G2FK-SYN-2K6CQ_frames/` beside this report as `round33_before_*` and
`round33_after_*`. Before frames were drawn with the old water code (water
before frames) and the old Arch (arch before frames); the after frames use the
new water and Arch.

### 1. Still water on five lakes / ponds

| Site | Before eye luma (RGB) | After eye luma (RGB) | Delta |
|---|---|---|---|
| `lake_heart` | 74.7 (71, 76, 73) | 87.5 (80, 90, 89) | +12.8 |
| `lake_north` | 79.4 (73, 81, 79) | 95.1 (85, 98, 98) | +15.7 |
| `pond_tarn` | 72.0 (69, 73, 69) | 84.1 (78, 86, 83) | +12.1 |
| `lake_ridge` | 69.9 (66, 71, 66) | 81.0 (75, 83, 80) | +11.1 |
| `lake_south` | 69.4 (65, 71, 66) | 81.7 (74, 84, 82) | +12.4 |

Sample region: foreground water `x 450-1200, y 420-680`, excluding the chat bar
and sky. Wide frames move the same way (+9.5 to +14.4 luma). Mean saturation
also rises from 0.07-0.11 to 0.09-0.14, and the water texture high-pass drops
slightly (mud grain is no longer spread over clear lakes).

| Before | After |
|---|---|
| ![lake heart before](T0G2FK-SYN-2K6CQ_frames/round33_before_lake_heart_eye.png) | ![lake heart after](T0G2FK-SYN-2K6CQ_frames/round33_after_lake_heart_eye.png) |
| ![lake north before](T0G2FK-SYN-2K6CQ_frames/round33_before_lake_north_eye.png) | ![lake north after](T0G2FK-SYN-2K6CQ_frames/round33_after_lake_north_eye.png) |
| ![pond tarn before](T0G2FK-SYN-2K6CQ_frames/round33_before_pond_tarn_eye.png) | ![pond tarn after](T0G2FK-SYN-2K6CQ_frames/round33_after_pond_tarn_eye.png) |
| ![lake ridge before](T0G2FK-SYN-2K6CQ_frames/round33_before_lake_ridge_eye.png) | ![lake ridge after](T0G2FK-SYN-2K6CQ_frames/round33_after_lake_ridge_eye.png) |
| ![lake south before](T0G2FK-SYN-2K6CQ_frames/round33_before_lake_south_eye.png) | ![lake south after](T0G2FK-SYN-2K6CQ_frames/round33_after_lake_south_eye.png) |

- New `TerrainProvider.water_murk(dir)` (0 clear/frozen .. 1 bog; default 0 in
  `GroundProvider`): snowline/frozen 0, Drowned Causeway site 1.0, swamp biome
  0.85, lake/river biome 0.08-0.52, other biomes 0.22.
- `globe_clipmap.gd` writes murk into water vertex `UV.y` in both the immediate
  water sheet and the cached water arrays.
- `still_water.gdshader` reads `v_murk = UV.y` and blends the shallow darkening
  from `u_clean_shallow_darken=0.82` to `u_shallow_darken=0.38`, the mud mix
  from `u_clean_mud_mix=0.12` to `u_mud_mix=0.68`, and the teal/deep blends by
  murk. Clear lakes keep blue-green water; bog water keeps the round-32 dark
  olive look.
- Drowned Causeway remains dark: eye luma 59.6 -> 62.4 (RGB (54, 61, 60) ->
  (56, 64, 64)), within ripple variation.

### 2. Emberreach Arch silhouette and relief

| Before | After |
|---|---|
| ![arch wide before](T0G2FK-SYN-2K6CQ_frames/round33_before_emberreach_arch_wide.png) | ![arch wide after](T0G2FK-SYN-2K6CQ_frames/round33_after_emberreach_arch_wide.png) |
| ![arch eye before](T0G2FK-SYN-2K6CQ_frames/round33_before_emberreach_arch_eye.png) | ![arch eye after](T0G2FK-SYN-2K6CQ_frames/round33_after_emberreach_arch_eye.png) |
| ![arch rear before](T0G2FK-SYN-2K6CQ_frames/round33_before_emberreach_arch_rear.png) | ![arch rear after](T0G2FK-SYN-2K6CQ_frames/round33_after_emberreach_arch_rear.png) |

- `biome_landmark.gd`: the Arch is now two tapered, lumpy lofted rock columns
  with a lean and rough caps, a curved broken rock bridge (`_arch_bridge_mesh`)
  with a raised crown and jagged ends, hoodoo spires on both tops, rock-blob
  capitals and rim chips, and fallen slabs/rubble around the feet, all one
  `_BAD_STONE` material. The old stacked boxes are gone.
- `badlands_stone.gdshader`: now `cull_disabled`, adds `u_relief` and a
  screen-space bump normal from the rock grain height, plus crack cavity
  shading, so the stone grain reads as surface relief at eye height instead of
  only albedo mottling.
- Frame measurement on the arch crop (`wide`: x 250-1050, y 80-620; `eye`:
  x 200-1150, y 30-670): mean Sobel edge energy rises from 3.9 to 4.6 (+18%)
  in the wide frame and 3.8 to 4.6 (+21%) at eye height, from the new curved
  opening, lumpy outline and stone relief.

### What is still rough / not done

- The Arch columns are still lofted placeholder forms: the pillar shafts read
  somewhat smooth/tapered in the wide frame and the bump grain is coarse and
  pebbly at eye height; no live walkthrough was done.
- Water before/after is at one overcast sky phase, so clear lakes still read
  muted blue-green rather than bright; `lake_ridge` and `lake_south` still show
  the pre-existing world-sky diagonal band / steep cliff backdrop.
- The optional far-horizon specks and hub readable stand-ins were not touched;
  terrain/water realism and the Arch were the priority.

## Tests and gates run

- Focused Godot tests (all pass after merging current `cairn`, which pins
  `PropLayer._decor_salt` in the scatter tests): `test_swamp_biome`,
  `probe_biome_landmark`, `test_meadow_rocks_t146` (new water shader uniforms +
  `W6b` bog vs lake murk), `probe_biome_hub_frames`, `test_water_surface`,
  `test_terrain_determinism`, `test_terrain_shape_t149`.
- `probe_biome_hub_frames.gd` Vulkan run at `SYN_SKY_PHASE=0.4375`: 32
  `round33_before/after` frames (causeway + arch 3 views each, five lakes eye +
  wide).
- Smoke set, `--lint-sets`, `sync_godot_data --check`, `check_docs_links.py`,
  `task_ids.py check`, `tasks_gate.sh` (see final PR checks).
- Existing `test_story_splash` `ZONE_LINES` error remains untouched.
