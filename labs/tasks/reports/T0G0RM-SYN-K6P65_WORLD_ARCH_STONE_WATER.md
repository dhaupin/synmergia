# T0G0RM-SYN-K6P65 -- world lane round 32: arch stone that reads as stone, water that reads as water

Task key: `T0G0RM-SYN-K6P65`. Branch `freebuff/t0g0rm-syn-k6p65` off `cairn`.
PR into `cairn`, merged when head checks are green.

## What this round fixes

Round 31 named two remaining looks: the Emberreach Arch columns were flat-coloured
stacked boxes with hard colour bands, and the Drowned Causeway pond read pale
grey-green at eye height from sky reflection. This round is the placeholder-model
and water-look pass, measured on the same six probe seats and the same sky phase
(`SYN_SKY_PHASE=0.4375`, the phase round 31 rendered at). Before frames are the
six `round31_*.png` files in `T0G0HZ-SYN-5RVJH_frames/`; after frames are the six
`round32_*.png` files in `T0G0RM-SYN-K6P65_frames/` beside this report.

### 1. Emberreach Arch stone

| Before (round 31) | After (round 32) |
|---|---|
| ![arch wide before](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_wide.png) | ![arch wide after](T0G0RM-SYN-K6P65_frames/round32_emberreach_arch_wide.png) |
| ![arch eye before](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_eye.png) | ![arch eye after](T0G0RM-SYN-K6P65_frames/round32_emberreach_arch_eye.png) |
| ![arch rear before](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_rear.png) | ![arch rear after](T0G0RM-SYN-K6P65_frames/round32_emberreach_arch_rear.png) |

- New `game/data/shaders/badlands_stone.gdshader`: one procedural sandstone
  material for every Arch stone part (strata, spans, hoodoos, fallen slabs and
  rubble). It varies colour and roughness continuously in landmark-local space
  with warped soft strata, large weathering patches, pale sun-bleached upper
  faces, damp soil-stained feet, fine grain and pitting. There are no hard
  box-to-box colour bands; the old four flat rock/sand/dark/pale materials are
  gone from the Arch palette.
- New chipped geometry: a broken overhanging capital plus loose rim chips on
  each pillar top, and eight half-buried chip stones plus two larger broken
  blocks around each pillar foot, all in the same stone shader. Column strata
  carry slight tilt/offset jitter to break the perfect stack.
- The apron shell (`_BAD_BASE`/`_BAD_EDGE`) and contact shadow stay in the
  palette, so the probe's palette and fold checks still pass.

### 2. Drowned Causeway water

| Before (round 31) | After (round 32) |
|---|---|
| ![drowned wide before](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_wide.png) | ![drowned wide after](T0G0RM-SYN-K6P65_frames/round32_drowned_causeway_wide.png) |
| ![drowned eye before](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_eye.png) | ![drowned eye after](T0G0RM-SYN-K6P65_frames/round32_drowned_causeway_eye.png) |
| ![drowned rear before](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_rear.png) | ![drowned rear after](T0G0RM-SYN-K6P65_frames/round32_drowned_causeway_rear.png) |

- `still_water.gdshader`: shallow water darkens its body colour
  (`u_shallow_darken`), mixes a brown-olive mud/weed tint from the generated
  weed-bed grain under the surface (`u_mud_tint`, `u_mud_mix`), keeps the teal
  falloff darker, and softens reflection with view distance: near water keeps
  a small ripple sheen, distance roughens to `u_far_roughness` and drops
  `SPECULAR` to `u_far_specular` (0 at the far end), with `METALLIC = 0`.
- `TerrainProvider.water_tint` darkens the Drowned Causeway bog tint from
  `(0.17, 0.22, 0.13)` to `(0.12, 0.16, 0.09)` at 0.90 mix.
- Measured on the same eye seat, foreground water sample (x 700-1230,
  y 560-700, 2 px grid, 18,886 samples):
  - before: mean RGB `(86, 104, 112)`, mean luma `100.4`
  - after: mean RGB `(52, 58, 54)`, mean luma `56.2`
  - the water no longer takes the pale sky colour; it reads dark olive bog with
    visible mud/weed mottling, still with the reed belt and causeway.

### What the after frames show

- **Arch**: warm rust sandstone with continuous mottled tone across each column,
  lighter weathered faces and darker damp feet, no hard horizontal colour bands.
  Chipped stones cluster around both pillar feet and the capital rims read
  broken. The wider/rear frames show the variation and pale/dark patches best.
- **Pond**: dark olive-green water at eye height and in wide/rear views, with
  subtle mud/weed grain under the surface and no mirror-like sky sheet. The mud
  bank, reeds and causeway still sit in the water as in round 31.

### What is still rough / not done

- The Arch silhouette is still stacked blocks (placeholder geometry); the stone
  shader varies albedo/roughness only, with no normal or parallax relief, and
  the columns do not have a new organic outline. The chips help the base and
  capitals, not the shafts.
- The optional far-horizon specks on the badlands hills and the hub readables
  that remain small stand-ins were not touched this round; terrain/water
  realism was the priority.
- `still_water.gdshader` changes affect all standing water, not only the
  Causeway pond. Only the two hub seats' frames were viewed; other lakes/ponds
  were not visually checked this round.

## Tests and gates run

- Focused Godot tests (all pass): `test_swamp_biome`, `probe_biome_landmark`
  (new badlands stone shader + chip/fold checks), `test_meadow_rocks_t146` (new
  water shader uniform pins), `test_terrain_shape_t149`,
  `test_terrain_determinism`, `test_water_surface`, `probe_biome_hub_frames`
  (headless data leg + Vulkan frames).
- `probe_biome_hub_frames.gd` Vulkan run at `SYN_SKY_PHASE=0.4375`: 26 passed,
  0 failed; six `round32_*.png` frames drawn at 1280x720. `SYN_BIOME_FRAMES_TAG`
  now names the output tag (default `round32`).
- Smoke set (`sh scripts/godot_test_runner.sh`).
- `sh scripts/godot_test_runner.sh --lint-sets`.
- `node --import tsx scripts/sync_godot_data.ts --check`, `python3 scripts/check_docs_links.py`,
  `python3 scripts/task_ids.py check`, `sh scripts/tasks_gate.sh`.

Note: `test_story_splash` keeps its pre-existing `ZONE_LINES` script error
reported in earlier rounds; no splash asset or `ZONE_KEYS` entry changed here.

## What was not checked

Static in-world frames only, at one pinned sky phase; no live interactive
walkthrough, no manual client session, no browser build, and no frames of
other standing waters.
