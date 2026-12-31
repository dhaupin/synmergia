# T149-SYN-Q2D8R -- world look round 5: terrain shape, cliff strata, waterfall ribbon

### Added

- **Terrain shape law (T149-SYN-Q2D8R).** `terrain_gen.gd` adds an additive
  height delta `shape_delta(dir, seed, h, sea)` (weight vector `shape_weights`)
  applied in `_terrain_height_base_nowrap` (after `_natural_raw`, which stays
  the Julia-oracle field), gated OFF within `SHAPE_GATE_IN_M` 1500 m of spawn
  and full at `SHAPE_GATE_OUT_M` 2300 m, so the spawn apron anchors keep their
  heights (spawn 28.0, lake 26.516, hill 86.255 m; dry 206.7 / 222.8, rim
  28.3).
  Components: warped ridged-noise gullies/washes (`SHAPE_GULLY_DEPTH` 1.7 m)
  and fine rills (`SHAPE_RILL_DEPTH` 0.55 m) that run downhill along the
  fall line (2 octaves, 260 m and 560 m); ridge erosion (`SHAPE_RIDGE_AMP`
  2.6 m) lifting crests and cutting faces; outcrop benches (`SHAPE_BENCH_STEP`
  1.5 m) and cliff bands (`SHAPE_CLIFF_STEP` 7.0 m) inside outcrop patches
  above 8 m altitude.
- **Rock outcrop exposure.** `terrain_splat.gdshader` + splat block: steep
  faces inside an outcrop patch read bare rock (0.93 steep / 0.75 on the top
  against 0.52 on plain steep ground), and the patch gives its extra grass
  shares back to rock (`rel_o = 1 - f_out * 0.75`).
- **Sandy beach strip.** New `u_beach_strip` / `u_beach_strip_m` (1.0 / 1.4 m)
  in `terrain_splat.gdshader`: a pale sand band on low-slope ground just
  above the sea line, noise broken, coast-only (`shore_dry`), so the coast
  reads as a beach strip above the wet band (probe at the coast sand 0.71
  against 0.00 above the band and on steep ground).
- **Stone river valley + scree.** `major_river_spec` picks the largest single
  river drop and `river_stone_valley` (reach `STONE_VALLEY_REACH_K` 6.0)
  lays a stone + scree skin along that valley's banks.
- **Cliff strata and cracks.** `terrain_splat.gdshader` adds bedded strata
  bands on the wall's height axis with a dark seam and thin dark cracks
  (`u_cliff_cracks` 0.55) down steep rock faces.
- **Waterfall ribbon.** New `game/data/shaders/waterfall.gdshader` (66 lines,
  zero sampler uniforms); `TerrainGen.cliff_fall_site(dir, seed)` (16 m coarse
  grid over +-160 m, refines the top 6 at 2.5 m, walks the fall line 14 x
  2.4 m, needs slope >= `CLIFF_FALL_MIN_SLOPE` 0.9 and drop >=
  `CLIFF_FALL_MIN_DROP` 4.5 m; memoised per sector; returns `{}` at spawn,
  hill and the dry outcrop) and `TerrainGen.waterfall_ribbon_arrays(site)`;
  `globe_clipmap.gd` keeps a `WaterfallRibbon` mesh node under the clipmap
  root (`_maybe_update_waterfall`, `waterfall_info()`, `WATERFALL_KEEP_M`
  900 m). At the valley wall it builds 28 tris, drop 54.33 m, top 312.1 ->
  bottom 257.8 m.

### Changed

- **Rock surface detail.** `rock_detail.gdshader`: a fourth fine grain octave,
  crisper lichen spots (tighter threshold on a fine break-up) and the local
  wet dark base kept.
- **Deep water.** `still_water.gdshader`: the underwater branch's falloff
  follows the sheet's own depth (teal at the kelp edge, deep blue-green at
  `KELP_MAX_DEPTH`) and adds light shafts (`u_light_shafts` 0.62,
  `u_shaft_color`) drifting across the deep band.
- **Web pack.** `web/game.pck` re-exported after merging `cairn` `733d6bc9`
  (world lane round 19 T153, scale rounds 8 and 9 T151), the backend-branch
  fix and the road-corridor fade: 36,488,176 bytes (+70,512 over T146's
  36,417,664), sha256
  `0212ac99018666f969523c392fb422b90cbe58872934ba09f085bfa04597a5c4`
  (before the road fade 36,487,152 bytes,
  `5522d4a87708efaf0a751abee24addb231f355886b9eab73b736174fa9867c36`;
  pre-merge 36,449,576 bytes,
  `976454f1a4cc39fb28933639debdba46335019ea82ec50f43c5ec91a6cd16c5f`).
- **Shape detail under a backend.** The delta rides the backend branch of
  `_terrain_height_base_nowrap` too (same gate and fade), so a backend that
  serves the natural field composes to the law-native height:
  `probe_sundered_backend` 17/0 (spawn dome 41, polar caps 50, home 3
  samples, worst delta 0.000000 m; before the fix 0.156 m / 4.615 m).
- **Roads keep their benches.** `shape_delta` also fades to zero across the
  cartway corridor (`_road_shape_fade`: zero within `SHAPE_ROAD_FADE_M`
  200 m, full past `SHAPE_ROAD_CLEAR_M` 420 m) and `road_specs_cached`
  builds the road table with `_shape_bypass`, so the road path, beds, decks
  and walk surface stay identical to the pre-shape law (`test_road_surface`
  11/11). `probe_terrain_backend` now counts the shape detail as a legal
  tail over any installed field (11/0).
- **Rivers keep their corridors.** `shape_delta` fades to zero on a river
  centreline and within `SHAPE_RIVER_FADE_M` 24 m, full past
  `SHAPE_RIVER_CLEAR_M` 220 m (`_river_shape_fade`, sector-cached, reads the
  river paths only); `river_springs` traces with `_shape_bypass` so the river
  network runs on the pre-shape land field and never touches the shared
  height / water-table caches. `probe_terrain_climate` hydro leg: 12 rivers,
  worst up-step 0.23 m (was 4.88 m before the fade).

### Notes

- Report: `labs/reports/T149-SYN-Q2D8R_TERRAIN_SHAPE.md`. Tests:
  `game/tests/test_terrain_shape_t149.gd` (new, 34 checks, registered under
  `[world]` in `scripts/testsets.conf`).
- No new binary texture; shaders stay WebGL2-safe (terrain_splat 3 sampler
  uniforms, rock_detail 0, still_water 0, waterfall 0); `GRASS_BUDGET_MS`
  stays 3.0; no sky, fog, tonemap or data record touched.
- Frames were rendered on llvmpipe software Vulkan (lavapipe) under Xvfb; no
  GPU was used and no fps is claimed.
