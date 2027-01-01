# T0G2JH-SYN-TWCFR -- world lane round 34: rugged Arch shafts, clearer lakes, and the lake backdrop check

Task key: `T0G2JH-SYN-TWCFR`. Branch `freebuff/t0g0rm-syn-k6p65` off `cairn`.
PR into `cairn`, merged when head checks are green.

## What this round fixes

Round 33 left three eye-level gaps: the Arch shafts read smooth and tapered in
wide views with coarse bump grain, clear lakes stayed muted under the overcast
probe sky, and `lake_ridge` / `lake_south` carried a diagonal sky band and steep
cliff backdrop. This round takes those three in order; the optional far-horizon
specks and hub readables were not touched.

All frames are 1280x720 at `SYN_SKY_PHASE=0.4375`, the round-33 probe phase.
Before and after frames are in `T0G2JH-SYN-TWCFR_frames/` beside this report as
`round34_before_*` and `round34_after_*`. No reference images or assets were
copied into the repo.

### 1. Emberreach Arch silhouette and relief

| Before | After |
|---|---|
| ![arch wide before](T0G2JH-SYN-TWCFR_frames/round34_before_emberreach_arch_wide.png) | ![arch wide after](T0G2JH-SYN-TWCFR_frames/round34_after_emberreach_arch_wide.png) |
| ![arch eye before](T0G2JH-SYN-TWCFR_frames/round34_before_emberreach_arch_eye.png) | ![arch eye after](T0G2JH-SYN-TWCFR_frames/round34_after_emberreach_arch_eye.png) |
| ![arch rear before](T0G2JH-SYN-TWCFR_frames/round34_before_emberreach_arch_rear.png) | ![arch rear after](T0G2JH-SYN-TWCFR_frames/round34_after_emberreach_arch_rear.png) |

- `biome_landmark.gd`: `_rock_loft_mesh` now builds stepped strata layers with
  their own radius and offset, a cap lip overhanging the recessed bed below,
  and two deep vertical fracture cuts whose depth changes per layer. Pillars
  moved from 14 sides x 18/16 rings to 18 sides x 40/34 rings, plus six
  protruding ledge/overhang rock shelves on the shafts. Hoodoo spires use the
  same rugged loft at reduced strength.
- `badlands_stone.gdshader`: bump height now has finer grain at 19x/41x with
  lower amplitude, medium weathering at 2.7x, sharper strata ledges and crack
  grooves; albedo pitting moved from 11x to 19x and lowered, bump strength
  0.55 -> 0.46. The grain reads as stone at eye height instead of coarse lumps.
- Eye-height arch crop (`x 200-1150, y 30-670`): Sobel edge energy rises from
  3.9 to 4.3 (+10%), high-pass contrast 5.1 -> 5.3. The wide frame now shows
  stepped, overhanging column silhouettes instead of a smooth taper.

### 2. Clear lake water

| Before | After |
|---|---|
| ![lake heart before](T0G2JH-SYN-TWCFR_frames/round34_before_lake_heart_eye.png) | ![lake heart after](T0G2JH-SYN-TWCFR_frames/round34_after_lake_heart_eye.png) |
| ![lake north before](T0G2JH-SYN-TWCFR_frames/round34_before_lake_north_eye.png) | ![lake north after](T0G2JH-SYN-TWCFR_frames/round34_after_lake_north_eye.png) |
| ![pond tarn before](T0G2JH-SYN-TWCFR_frames/round34_before_pond_tarn_eye.png) | ![pond tarn after](T0G2JH-SYN-TWCFR_frames/round34_after_pond_tarn_eye.png) |
| ![lake ridge before](T0G2JH-SYN-TWCFR_frames/round34_before_lake_ridge_eye.png) | ![lake ridge after](T0G2JH-SYN-TWCFR_frames/round34_after_lake_ridge_eye.png) |
| ![lake south before](T0G2JH-SYN-TWCFR_frames/round34_before_lake_south_eye.png) | ![lake south after](T0G2JH-SYN-TWCFR_frames/round34_after_lake_south_eye.png) |

| Site (eye) | Before luma / sat | After luma / sat |
|---|---|---|
| `lake_heart` | 86.5 / 0.11 | 84.2 / 0.34 |
| `lake_north` | 93.7 / 0.13 | 92.3 / 0.38 |
| `pond_tarn` | 83.3 / 0.08 | 82.0 / 0.31 |
| `lake_ridge` | 79.8 / 0.09 | 78.4 / 0.32 |
| `lake_south` | 80.5 / 0.16 | 76.8 / 0.43 |
| Drowned Causeway (bog) | 59.9 / 0.11 | 54.9 / 0.11 |

- `still_water.gdshader`: clear water (`bog = smoothstep(0.35, 0.95, murk)`,
  `clean = 1 - bog`) now gets a saturated clean teal `(0.20, 0.66, 0.74)` and
  deep tint `(0.07, 0.32, 0.56)`, turns teal sooner (lakes are only ~0.9 m deep
  over the near bed), lifts shallow alpha slightly for body colour, and keeps
  the bog branch on the round-32 values via the murk blend. Clear-lake
  saturation rises +0.20 to +0.28 with luma within 1-4 of before; the Causeway
  stays dark olive bog.
- `test_meadow_rocks_t146.gd` pins the new clean-water uniforms and blend terms.

### 3. `lake_ridge` and `lake_south` backdrops

- **`lake_ridge`: attributed to the sky cloud deck.** A terrain skyline probe on
  the receipt bearing finds no wall above the horizon (max ground elevation
  -1.1 deg over 60-1600 m). The grey diagonal mass is the overcast cloud layer
  with a clear/sunlit gap in it, not terrain or a clipmap seam. The sky shader
  and pinned probe phase were not changed this round.
- **`lake_south`: fixed framing.** The old bearing faced a basin rim wall up to
  38.7 deg above the horizon (the "steep cliff backdrop" in round 33). The probe
  now scans a full horizontal-FOV cone (+/- 0.95 rad) for `lake_south` when
  choosing the open-water bearing, instead of only the centre ray. The new
  bearing faces open water across the lake; the rim is reduced to a far right-
  edge slope. Before and after `lake_south` frames were re-rendered at the same
  new bearing so the water comparison is on the same view.

### What is still rough / not done

- The Arch columns now read as stacked rock strata with strong ledges; the
  repeated layer rings are regular enough to look slightly pagoda-like in the
  wide view, and the ledge shelf blobs are still simple lofts.
- `lake_south` still shows a far rim slope at the right edge of the frame;
  `lake_ridge` still has the cloud-deck gap wedge in the sky (attributed, not
  repainted). Sky art and far terrain are unchanged.
- The optional far-horizon specks and hub readable stand-ins were not touched.
- Static seated frames at one sky phase only; no live walkthrough.

## Tests and gates run

- Focused Godot tests (all pass): `test_swamp_biome`, `probe_biome_landmark`
  (new rugged loft/relief source pins), `test_meadow_rocks_t146` (new clean
  water uniforms), `probe_biome_hub_frames` (headless data leg),
  `test_water_surface`, `test_terrain_determinism`, `test_terrain_shape_t149`,
  `test_world_boards_and_lore`.
- Probe render: all 32 `round34_before/after` frames at `SYN_SKY_PHASE=0.4375`.
- Smoke set, `--lint-sets`, data sync check, docs links, task ids, tasks gate.
- Existing `test_story_splash` `ZONE_LINES` error remains untouched.
