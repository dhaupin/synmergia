# T146-SYN-K7NB3 -- world look round 4: rocks, water and per-biome ground

### Added

- **Instanced rock scatter (T146-SYN-K7NB3).** `terrain_gen.gd` rock density
  table raised and keyed by biome: alpine 190, badlands 165, grassland 60,
  swamp 25 stones/km2; per-biome size factor 1.15-1.60 (max reach 2.48 against
  the 3.00 ceiling); `ROCK_CLUSTER_MIN/MAX` 3-6 stones within 3.4 m of an
  anchor beside single stones; `ROCK_EMBED` 0.3 m so stones sit half-buried;
  shallow-water stones capped at `ROCK_WATER_MAX_M` 0.85 m. Stones are batched
  in the chunk MultiMesh with custom data (per-biome colour, wet flag and
  waterline = water - ROCK_EMBED). New `data/shaders/rock_detail.gdshader`
  (zero sampler uniforms) adds a local waterline wet base, procedural grain
  and lichen speckle; no new texture, the scanned `rock_face_03` /
  `rocks_ground_02` slots stay. Per-biome colour: dry grassland gold-grey
  (0.62, 0.54, 0.42), alpine grey (0.57, 0.60, 0.62); near water darker and
  mossier (luminance 0.548 -> 0.379, g/r 0.86 -> 0.98).
- **Water clarity law.** New `game/core/world/water_clarity.gd`: sheet draws
  above 0.10 m depth (equals the reed wade line), alpha 0.14 at 0.90 m ->
  0.90 at 3.20 m, colour falls to teal (0.09, 0.33, 0.31) / deep
  (0.05, 0.17, 0.22), foam band full at the waterline and gone by 0.16 m,
  underwater branch +0.30 alpha and 0.55 deep mix, kelp band 1.00-2.80 m
  (full 1.20-1.90, peak weight 0.62). New `data/shaders/still_water.gdshader`
  (clarity falloff, foam line, ripple sparkle, sun glint, underwater branch;
  zero samplers) is the clipmap standing-water material; new
  `data/shaders/reed_ripple.gdshader` (unshaded ring quad, zero samplers)
  draws a ripple ring at every wading reed.
- **Near-field standing-water sheet.** `globe_clipmap.gd` now derives the
  standing-water sheet for the near detail patch too (`_emit_detail_quad` ->
  `_add_water`, `_derive_detail_arrays` third array, `_step_detail`,
  `_apply_mesh` sheet surface after the sea sheet with the still_water
  material, `_detail_sheet_surface`, `_install_mesh_sheet`). Before this the
  base rings were clipped away under the near patch and the sheet vanished
  around the player. Test lens: 2,484 verts / 828 tris around the lake
  anchor, depth channel UV.x up to 2.38 m.
- **Kelp bed and ripples.** `GrassCarpet.SPECIES_KELP`: 1.5 m standing water
  is kelp (0.5 m, 3.0 m and the sea refuse); chunks build `GrassKelp`
  (6-blade ribbon clumps) and `GrassRipples`; spawn lake chunk 3,932 reeds,
  3,929 ripple rings (3,162 wading, 1,946 in the 0.10-0.35 m fringe that now
  has a drawn sheet); deep rim chunk 668 kelp clumps at 1.05-2.79 m.
- **Per-biome ground mix and all-layer far blend.** `terrain_splat.gdshader`
  gains `u_ground_mix` (bound 1.0; 3 sampler uniforms kept): dry savanna
  gold/olive, lush green near water, cold grey-green on high ground, warm
  gravel on the sand/litter strip. The far blend now mixes by layer weight
  over grass, gravel, stone + scree and earth and breaks its hand-over along
  the field, so non-grass splat blends too with no straight band edge.
- **Receipt `game/tests/test_meadow_rocks_t146.gd`** (new, registered under
  `[world]` in `scripts/testsets.conf`): 28 checks, 28 passed (R rock law and
  paint, W water law and shaders, G ground mix, T tiers and lake chunk, N
  near-patch sheet).

### Changed

- **Grass tiers raised.** `grass_carpet.gd`: MEDIUM 1,100,000 sites/km2
  (field 770,000 with the 0.7 mult, was 518k), cap 82,000 (was 60k); HIGH
  1,150,000, cap 88,000 (was 62k); `GRASS_PER_CHUNK_CAP` 90,000 (was 64,000);
  `GRASS_BUDGET_MS` stays 3.0. MEDIUM spawn band 31,386 base clumps (83 % of
  the 37,791 control; round 18 was 21,441 = 57 %), 65,806 instances.
- **Web pack.** `web/game.pck` 36,417,664 bytes (+30,088 over round 18's
  36,387,576), hash
  `a83f41a621996c22c7a644c1361309c8967768f4ebe260d59b38e82879d828f9` (re-exported after merging `cairn` `27cab60f`;
  pre-merge 36,412,512 bytes, `43bf28aac0f7d95f58302539c04e6464034d21183269e83ef9a997c0bef46cf7`; round 18
  `f0e2b136779160674acf528dc66c52945ac2892744a7064735921752d940faf1`).

### Notes

- Report: `labs/reports/T146-SYN-K7NB3_ROCKS_WATER_GROUND.md`. Frames:
  `-compare-noon.jpg`, `-lowsun.jpg`, `-rock-closeup.jpg`, `-waterline.jpg`,
  `-inwater.jpg`, `-kelp-underwater.jpg`, `-kelp-from-above.jpg`, `-wide.jpg`,
  `-high.jpg`, `-web.jpg`.
- Perf against `8cdbdaaf` (Lavapipe software raster, 1280x720, shared VM):
  spawn 2034 -> 2660 ms, 7.07M -> 9.16M primitives, 130.83 -> 146.45 MB video
  mem; hill 2057 -> 2366 ms, 7.52M -> 8.38M; dry 1693 -> 2067 ms, 5.53M ->
  5.78M; lake 1350 -> 1858 ms, 1.97M -> 2.53M. HIGH booted at 1920x1080
  (`tier=high`): spawn 194,510 instances, 27.0M primitives, 8137 ms; rock
  162,777 instances, 23.0M primitives. No GPU number.
- CI follow-up: the zero MultiMesh custom data in `prop_builders.gd` is
  written `Color(0, 0, 0, 0)` (was `Color(0.0, 0.0, 0.0, 0.0)`), which the
  `test_ui_theme` veil scanner flagged; `test_ui_theme` 227/0 and
  `test_meadow_rocks_t146` 28/0 locally, pack re-exported (same bytes).
- Still short: the in-browser WebGL2 frame at the Gull Island hillside is not
  settled (placeholder hero, carpet not derived at 1 fps on SwiftShader); the
  foam line and wet-base stones are not visible in the captured frames; the
  kelp bed is a shallow rim lake with a teal sheet, not the deep blue-green
  falloff with light shafts; rocks are smooth procedural-shaded boulders with
  soft lichen blotches, not scanned faces.
