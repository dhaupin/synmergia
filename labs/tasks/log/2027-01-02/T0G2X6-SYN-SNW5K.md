# T0G2X6-SYN-SNW5K -- world lane round 36: shaped snowline, level sky horizon, dry ground paint

Branch `freebuff/t0g36` off `cairn` at `6157f0bc`. PR #609 into `cairn`, merged with a merge commit when the checks are green.

## What landed

- Snow: `snowline_shift` reuses the cached `shape_weights` so gullies cool into
  snow tongues and crests warm into bare shoulders; `snow_cover_shaped` feeds
  snow cover, vertex colour, splat skin and chart paint. Legacy 2-arg snow law
  unchanged. Anchors (`SPAWN_APRON_OUTER_ANG`, `RING_R0/R1/R2` +
  `MOUNTAIN_AMP`, altitude lapse/`SNOWLINE_T`) were named and left unmoved.
- Chart: `land_map_color` (biome + shaped snow) replaces the height-band white
  oval; chart signature bumped to `terrain_v7_snow1`; 1024 chart rebaked.
- Sky: local sky frame (`u_sky_x/y/z`, `SkyLaw.sky_frame`, `globe_world.
  _sky_up_dir`) levels the eye-level horizon and removes the pale cloud-deck
  gap wedge. Eye-level before/after frames are in the report frames folder.
- Dry paint: altitude outcrop leg multiplies by broken rock-core noise, and
  savanna skin is 0.70 grass / 0.30 sand; dry grass went from 7,620 of 19,296
  blades to 20,022 of 19,296 (+3.8 %). Dry receipt updated.
- Gates: focused 11 passed / 0 failed; T149 34/0; T160 21/0; test_world_map_chart
  and test_minimap_radar_frame pass with the new chart; docs links, lint sets
  and tasks gate checked in the PR run.

Full report: `reports/T0G2X6-SYN-SNW5K_ROUND36.md`; frames in
`reports/T0G2X6-SYN-SNW5K_frames/`.
