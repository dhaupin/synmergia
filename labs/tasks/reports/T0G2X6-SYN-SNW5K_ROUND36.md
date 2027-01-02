# T0G2X6-SYN-SNW5K -- world lane round 36: shaped snowline, level sky horizon, dry ground paint

Task key: `T0G2X6-SYN-SNW5K`. Branch `freebuff/t0g36` off `cairn` at `6157f0bc`.
PR #609 into `cairn`, merged with a merge commit when the checks are green.

## What changed

- Snow interior (`scenes/worlds/terrain_gen.gd`): added
  `snowline_shift(d, seed)` and `snow_cover_shaped(d, temperature, seed)`.
  The shift reuses the cached `shape_weights` fields: gully/wash cuts cool the
  snowline (snow tongues), crests/worn faces warm it (bare shoulders), plus a
  slow seeded drift and a ridged finger field between them. Zero on average.
  `snow_cover_at`, `vertex_color`, `splat_skin_from` and `land_map_color` now
  read the shaped law. The legacy 2-arg `snow_cover(d, temperature)` is kept
  unchanged. The spawn apron exception (`SPAWN_APRON_OUTER_ANG`) stays zero
  snow.
- Anchors named, not moved: the oval was forced by the unscoped temperature
  law and the height-band chart paint, not by a single seat. Left unchanged:
  `SPAWN_APRON_OUTER_ANG` (moving it would put snow on the dry-green spawn
  apron and break the spawn skin pins), the `RING_R0/R1/R2` + `MOUNTAIN_AMP`
  ring range (moving it changes terrain height on every land direction and
  the pinned seats/continuity), and the altitude lapse / `SNOWLINE_T`
  temperature law (moving the base threshold shifts snow globally and changes
  the climate/biome probes). The cost of moving those anchors is a global
  terrain/pinned-anchor change; none were moved.
- World chart (`ui/components/world_chart.gd`, `tests/test_world_map_chart.gd`):
  chart pixels now come from `TerrainGen.land_map_color` (climate biome palette
  and the shaped snow law) instead of the height-band `map_color` white oval.
  Added `CHART_LAW_VERSION = "terrain_v7_snow1"` to the chart signature so the
  old chart stays a historical artifact and a new chart file is baked. The
  rebaked 1024 chart is `data/maps/world_chart_terrain_v7_snow1_1024_0fe56da5.png`
  (41,307 bytes).
- Pale sky cloud-deck gap wedge (`data/shaders/sky_dome.gdshader`,
  `core/world/sky_law.gd`, `scenes/worlds/globe_world.gd`): root cause was the
  sky dome treating world +Y as up on a spherical planet with a floating-origin
  planet centre offset; eye-level tangent views saw the sky horizon rotated
  vertically (a pale haze wedge and sky ground slabs). Added a local sky frame
  (`u_sky_x/y/z` = east/up/south), `SkyLaw.sky_frame(up_dir)`, optional
  `SkyLaw.apply(e, phase, up_dir)`, and `globe_world._sky_up_dir()` feeding
  the player's planet-local up each frame. Zero up keeps the identity for flat
  worlds and probes.
- Dry ground paint (`scenes/worlds/terrain_gen.gd`): the T149 altitude outcrop
  leg painted whole 150-300 m flat high ground bare rock, killing dry savanna
  grass. It now multiplies by a fine broken rock-core noise (`fine_salt`, freq
  1275, `smoothstep(0.78, 0.94, core)`), while the steep-face leg is unchanged
  (T149 still passes rock top 0.75). The savanna skin split moved from
  0.60/0.40 to 0.70/0.30 grass/sand so dry savanna is dry grass first with sand
  accents.
- `tests/test_grass_receipt_t160.gd`: updated the dry receipt: control
  19,296, expect 20,134, stale false; exact-read 25x25 per-chunk slope grid,
  and the main dry chunk (target 12,211) is off the importance path (small
  sliver target 596 still on it).

## Before and after

Dry grass count: **7,620 of 19,296 blades before -> 20,022 of 19,296 blades
after** (`dry: 20022 instances (control 19296, +3.8 %)`, layers: GrassGold
16,764, GrassSeeds 2,394, GrassBlooms 795, GrassRed 69). The exact-read grid
control printed 17,058 blades.

Frames are in `T0G2X6-SYN-SNW5K_frames/` beside this report. All are eye-level
frames from the live world, 1280x720, 1280x720 lavapipe, before the change from
`6157f0bc` and after from this branch:

- `round36_before_snow_edge.png` / `round36_after_snow_edge.png`: same eye
  site (ring 0.38, bearing 30, looking inward down the peak). Before is dry
  green tundra with the pale sky wedge; after shows snow tongues and bare
  brown/green shoulder bands with a level cloud deck.
- `round36_before_sky_horizon.png` / `round36_after_sky_horizon.png`: same
  eye site (ring 0.40, bearing 30, tangent). Before shows the pale cloud-deck
  gap wedge on the right; after shows a level horizon and continuous cloud
  deck with no wedge.
- `round36_after_snow_ridge.png`: eye frame on the snow plateau showing snow
  with a bare ridge band and a level horizon.
- `round36_before_world_chart.png` / `round36_after_world_chart.png`: chart
  before (white oval by height band) and after (green interior with snow
  tongues and bare shoulders around the edges).

No reference images or assets were copied; the RE-WILD screenshots were
direction only.

## Gates

- Focused world set (runner, 3 jobs): **11 passed, 0 failed** -- includes
  `test_world_map_chart`, `test_minimap_radar_frame`,
  `probe_scatter_ground_law`, `probe_biome_skin`, `probe_terrain_climate`,
  `test_sky_look_aaa`, `test_world_look_t139`, `probe_world_atmosphere`,
  `test_grass_receipt_t160`, `test_terrain_shape_t149`,
  `test_grass_carpet_t143`.
- `test_terrain_shape_t149`: 34 passed, 0 failed (outcrop breaks bare rock
  still checks steep face 0.93 and ridge top 0.75).
- `test_grass_receipt_t160`: 21 passed, 0 failed.
- `test_world_map_chart` and `test_minimap_radar_frame`: pass with the new
  chart law and baked chart.
- Lint sets (`lint/test_lint_*`): **5 passed, 0 failed**.
- `python3 scripts/check_docs_links.py`: Markdown links OK (1163 files).
- `sh scripts/tasks_gate.sh`: PASS (86 tasks, 4 open, 0 errors); log and board indexes regenerated.
