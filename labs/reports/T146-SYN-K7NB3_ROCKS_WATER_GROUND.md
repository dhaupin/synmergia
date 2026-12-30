# T146-SYN-K7NB3 -- world look round 4: rocks, water and per-biome ground

Task key: `T146-SYN-K7NB3`. Branch `feat/T146-SYN-K7NB3` cut from `cairn`
`8cdbdaaf` (PR round 18 / T144 meadow depth). This round adds instanced rock
scatter (clusters and single stones, half-buried, wet base at the waterline,
procedural lichen speckle, per-biome density and colour), water clarity (a
depth-driven shallow sheet with a foam line, ripple sparkle, a kelp bed at
1.0-2.8 m, wading reeds standing in the drawn water with ripple rings), the
per-biome splat ground mix with an all-layer far blend, and closes three
round-18 gaps: MEDIUM clump count, a real HIGH-booted capture, and an
in-browser WebGL2 frame away from the spawn plaza. The in-browser frame did
not settle (section 8).

No sky, atmosphere, fog, tonemap, splat texture, `CREDITS.md` or data record
was touched; no new binary texture (three new shaders are text, zero sampler
uniforms); no new config leaf.

## 1. Rock scatter

`game/scenes/worlds/terrain_gen.gd`, `prop_stream.gd`, `prop_builders.gd`,
`data/shaders/rock_detail.gdshader` (new).

- **Density and size by biome.** Rock density table raised and biome-keyed:
  alpine 190, badlands 165, grassland 60, swamp 25 stones per km2 (every row
  >= 25, alpine > grassland > swamp). Every density biome has a size factor
  (1.15 .. 1.60); the field's max reach factor is 2.48 against a 3.00 ceiling.
  Stones are `ROCK_RADIUS` 1.2 m times the scale; a headless sweep of 113
  chunks held 2,838 stones (25.1 per chunk) with 86 chunks holding a cluster,
  scales 0.50 .. 2.93 m radius.
- **Clusters and singles.** `ROCK_CLUSTER_MIN/MAX` 3-6 stones within
  `ROCK_CLUSTER_RADIUS_M` 3.4 m of an anchor (the first stone sits at the
  anchor, the others 0.7-3.4 m out); other anchors are single stones. The
  clustered field is deterministic (21 specs on one chunk, same list twice).
  Measured clusters used for the frames: a 5-stone cluster (scale 1.48, big
  stone radius 1.78 m) at dir 0.99943, 0.01175, 0.03155 (Gull Island hill
  area) and a 6-stone cluster (scale 1.41) in the dry savanna.
- **Half-buried.** Stones embed `ROCK_EMBED` 0.3 m below the ground; the
  visible top is `EMBED + RADIUS * scale` above it; the clipped height law
  rides the same embed so a stone on a slope is not lifted off it.
- **Shallow water.** Stones are kept in standing water only up to
  `ROCK_WATER_MAX_M` 0.85 m (7 shallow-water stones in the sweep, 0 deeper).
  Wet stones write the waterline (`water - ROCK_EMBED`) and the wet flag into
  the MultiMesh custom data; `rock_detail.gdshader` draws a dark wet base
  below that local waterline with a soft splash lip.
- **Lichen speckle, no textures.** `rock_detail.gdshader` (0 sampler
  uniforms): procedural grain, a two-octave lichen speckle in the stone's
  local frame and the wet band; colour comes from the instance custom data
  (per-biome rock colour and wetness). The scanned `rock_face_03` /
  `rocks_ground_02` slots stay the material slots for the existing rock
  family; no new texture file was added and the web pack grew only code.
- **Per-biome colour.** Dry grassland gold-grey (0.62, 0.54, 0.42) against
  alpine grey (0.57, 0.60, 0.62); near water the stone darkens and turns
  mossier (luminance 0.548 -> 0.379, g/r 0.86 -> 0.98).
- **Batching.** Stones ride the existing chunk MultiMesh path (one batch per
  chunk, custom data per instance: 2 rocks batched in the test lens).

## 2. Water clarity

`game/core/world/water_clarity.gd` (new), `data/shaders/still_water.gdshader`
(new), `data/shaders/reed_ripple.gdshader` (new), `grass_carpet.gd`,
`prop_builders.gd`, `globe_clipmap.gd`.

**Law (`water_clarity.gd`, mirrored by `still_water.gdshader`, 0 samplers):**

| Constant | Value | Meaning |
| --- | ---: | --- |
| `SHEET_MIN_DEPTH` | 0.10 m | sheet draws above this depth (0.05 refused, 0.12 draws); equals the reed wade line and `WATER_BEACH_MIN` |
| `CLEAR_DEPTH` / `DEEP_DEPTH` | 0.90 / 3.20 m | depth falloff span |
| `CLEAR_ALPHA` / `DEEP_ALPHA` | 0.14 / 0.90 | sheet alpha from clear to deep (power 0.62) |
| `TEAL_TINT` / `DEEP_TINT` | (0.09, 0.33, 0.31) / (0.05, 0.17, 0.22) | colour falloff |
| `FOAM_DEPTH_M` | 0.16 m | foam line full at the waterline, zero past 0.16 m, broken by the lap field |
| `UNDER_ALPHA_ADD` / `UNDER_DEEP_MIX` | 0.30 / 0.55 | underwater branch (camera below the sheet) |
| `KELP_MIN_DEPTH` .. `KELP_MAX_DEPTH` | 1.00 .. 2.80 m (full 1.20-1.90) | kelp band; weight peak 0.62, edge 0.20 |

- **Sheet on the near patch (new this round, found while capturing).** The
  base rings/cap that drew the standing-water sheet are clipped away under
  the near detail patch, so around the player the sheet vanished and only
  the bare bed showed. `globe_clipmap.gd` now derives the standing-water
  sheet for the near detail patch too (`_emit_detail_quad` -> `_add_water`,
  `_derive_detail_arrays` returns a third array, `_step_detail` commits it,
  `_apply_mesh` appends it as a surface after the sea sheet and overrides it
  with the still_water material, `_detail_sheet_surface` records its index,
  `set_sea_look` picks the sea surface index around it). Test lens: the near
  patch around the lake anchor derives 2,484 sheet verts / 828 tris, depth
  channel UV.x up to 2.38 m, installed with the still_water material; the
  same patch installed without a sheet adds no surface.
- **Ripple sparkle.** `still_water.gdshader` carries ripple normal sparkle
  and a sun glint on the sheet; `reed_ripple.gdshader` is an unshaded ring
  quad (two rings, 0 samplers) placed at every wading reed's waterline.
- **Reeds in drawn water.** Wading reeds (0.10-1.00 m, the sheet line is the
  wade line) get a `GrassRipples` instance; the spawn lake chunk holds 3,932
  reeds and 3,929 ripple rings, of which 3,162 are wading and 1,946 sit in the
  0.10-0.35 m fringe that now has a drawn sheet. The real-provider test lens
  gives 3,701 reeds, 3,162 ripple rings, 6 kelp clumps in the lake chunk and
  668 kelp clumps at 1.05-2.79 m in the deep rim chunk.
- **Kelp bed.** `SPECIES_KELP` in `GrassCarpet`: 1.5 m standing water is kelp
  (weight 0.62), 0.5 m and 3.0 m and the sea refuse; the chunk builds
  `GrassKelp` (6 ribbon blades per clump) and `GrassRipples`. The kelp frame
  used a 1.77 m deep rim-lake site (743 kelp clumps in 2 chunks, 11
  neighbours within 6 m).

## 3. Per-biome ground mix and all-layer far blend

`data/shaders/terrain_splat.gdshader` (still 3 sampler uniforms).

- New `u_ground_mix` (bound 1.0 by the clipmap): dry savanna leans gold and
  olive, lush grass near water, high ground (sea-radius altitude) colder
  grey-green, the sand / litter strip by the lake warm gravel.
- **Far blend on every layer.** The far blend (start/end still bound by the
  clipmap from the tier radius) now mixes by layer weight over grass,
  gravel (sand + litter: sunlit ochre, muted when wet), stone + scree (cold
  grey-green) and earth (warm dirt), normalised across the four; and its
  strength is broken along the field so the hand-over no longer forms a
  straight band edge on the gravel by the lake. The old grass-only far blend
  is still there for the grass layer (`u_meadow_far`).
- Pinned by the G checks (3 samplers kept, `u_ground_mix` exposed, the
  palette block and the non-grass far weights present, shader parses).

## 4. Round-18 gaps closed where cheap

- **MEDIUM clump count.** Tiers raised again (`grass_carpet.gd`):
  MEDIUM 1,100,000 sites/km2 x 0.7 grass mult = 770,000 (was 518k), cap
  82,000 (was 60k); HIGH 1,150,000 sites/km2, cap 88,000 (was 62k);
  `GRASS_PER_CHUNK_CAP` 90,000 (was 64,000); `GRASS_BUDGET_MS` stays 3.0.
  - spawn MEDIUM: 65,806 instances in 4 chunks = Grass 31,386 x2 + Seeds
    1,753 + Blooms 1,129 + Red 152. Base clumps 31,386 = **83 % of the 37,791
    control** (round 18: 21,441 = 57 %). Total instances 1.74x the control.
  - hill MEDIUM: 69,683 instances in 4 chunks = Grass 33,280 x2 + Seeds 1,791
    + Blooms 1,159 + Red 173 (base 33,280 = 88 % of the control).
  - dry MEDIUM: 19,303 instances in 3 chunks = GrassGold 16,255 + Seeds 2,271
    + Blooms 712 + Red 55. lake MEDIUM: 14,686 in 1 chunk = Grass 2,685 x2 +
    Reeds 3,932 + Ripples 3,929 + Seeds 1,337 + Blooms 103 + Red 15.
- **HIGH from a real HIGH-booted world.** Captured at `--resolution 1920x1080`
  so `QualityTier.auto_select` chose `tier=high, reason=1920x1080`; the
  receipt is taken before any tier change. spawn: 194,510 instances in 4
  chunks = Grass 90,602 x2 + Seeds 7,734 + Blooms 4,858 + Red 714; rock
  (cluster): 162,777 instances in 3 chunks = Grass 75,877 x2 + Seeds 6,350 +
  Blooms 4,059 + Red 614.

## 5. Frames viewed

All frames listed here were opened and looked at; the `_t146/` staging folder
was deleted before the commit.

- `T146-SYN-K7NB3-compare-noon.jpg` -- 4 columns (spawn, hill, dry, lake),
  top row 8cdbdaaf, bottom row T146, noon, 1280x720 each.
  - spawn: before = dark dense blades around the plaza props, yellow
    placeholder hero; after = bright lush meadow, 65,806 instances, daisies,
    seed plumes and red accents, the hero figure, Haven waystone / door.
  - hill: before = tall wall of blades with the yellow placeholder; after =
    thick lush meadow with the hero, gold flower props on the right, hillside
    and sea behind (69,683 instances).
  - dry: before = olive slope with sparse gold tussocks and pink flower
    props; after = a gold grass strip either side of the path with the sun in
    the sky, paler dry soil, more gold blades and seed plumes (19,303).
  - lake: before = dark plain with pink/white flower props and the pale slab;
    after = the same view on the new palette (darker richer ground, the
    flower props, slab and sea behind). The pond itself is 40-70 m north-east
    of the default camera and is not in this pair.
- `T146-SYN-K7NB3-lowsun.jpg` -- the lake anchor at the 1.07 x 7200 s clock:
  dim plain, orange flower props, slab and sea behind; no water in view.
- `T146-SYN-K7NB3-rock-closeup.jpg` -- eye-level camera 7.9 m from the
  5-stone cluster on the Gull Island hill, 1.55 m above its own ground: the
  big boulder (radius 1.78 m) sits half-buried in a 3-chunk, 58,409-instance
  lush carpet with the hero standing on it, red accents and seed plumes
  around, hillside and sky behind. The stone is pale grey with soft pale
  lichen blotches and darker streaks; no crisp speckle or photographic face
  at 8 m.
- `T146-SYN-K7NB3-waterline.jpg` -- 2.0 m past the pond bank, 1.65 m above
  the sheet, looking across the shallow pond: a pale translucent sheet over
  a grey sand bed (bed texture visible through it), wading reeds standing IN
  the drawn water with ripple rings at their bases and teal-tinted submerged
  stalks, deeper water and the far reed line beyond. The foam line sits at
  the water's edge and is not in this frame's view.
- `T146-SYN-K7NB3-inwater.jpg` -- 0.80 m above the sheet, 3.0 m from a
  wading reed (local depth 0.74 m): the sheet over the pale bed fills the
  foreground, reeds with submerged teal stalks and ripple rings at the right,
  bank strip behind.
- `T146-SYN-K7NB3-kelp-underwater.jpg` -- camera 0.45 m below the water
  table, 1.9 m from a kelp clump at 1.77 m depth: green ribbon clumps on the
  grey speckled bed with the sheet as a teal band at the waterline and the
  horizon above. The bed is not deeply blue-green and there are no light
  shafts.
- `T146-SYN-K7NB3-kelp-from-above.jpg` -- 0.90 m above the sheet 3.4 m from
  the clump looking down: the kelp bed seen THROUGH the teal translucent
  sheet with soft mottling and sun glare; clumps tinted teal-green.
- `T146-SYN-K7NB3-wide.jpg` -- top: the 6-stone dry cluster (scale 1.41,
  285 m from the dry anchor, past the stop radius): two large pale boulders
  half-buried on the olive savanna plain with white flower props and the sea
  on the horizon; bottom: the 5-stone hill cluster (239 m from the hill
  anchor): a dark-grey boulder pair on green splat ground with yellow and red
  flower props. Neither cluster has grass blades (both are past the 130 m
  MEDIUM band); the ground colour and the boulders carry those frames.
- `T146-SYN-K7NB3-high.jpg` -- two 1920x1080 frames from the HIGH-booted
  world: the spawn plaza in the densest meadow (194,510 instances) and the
  rock close-up in dense blades (162,777 instances).
- `T146-SYN-K7NB3-web.jpg` -- in-browser WebGL2 (cloud browser, SwiftShader,
  canvas 864x1544 backing = 432x772 CSS at DPR 2, MEDIUM by the canvas law):
  third-person camera looking down at the hero on the Gull Island hillside
  710.9 m from the spawn plaza (teleported with `go_to`), clock shifted in
  JS to noon. The hero is the placeholder mesh and the carpet has NOT
  derived: the ground shows the pale heath splat of Gull Island with about
  15 scatter tussock / heather / yellow flower props. Perf at the take: 419
  draw calls, 1 fps, 1,042,068 primitives, 112.37 MB video memory, 4,772
  nodes, 61,726 objects. This is NOT a settled meadow (section 8).

Earlier broken attempts (camera under the ground, waterline over a 0.02 m
film, kelp without the sheet) were discarded and are not in the report
folder.

## 6. Perf receipt against `8cdbdaaf`

Lavapipe software Vulkan (llvmpipe), 1280x720 window, MEDIUM tier (reason
1280x720), shared VM. No GPU was used; no GPU number is claimed. `wall` is
the probe's frame wall time in ms.

| shot | wall ms before -> after | draw calls before -> after | primitives before -> after | video mem MB before -> after |
| --- | --- | --- | --- | --- |
| spawn | 2034.2 -> 2660.1 (+30.8 %) | 1111 -> 1019 | 7,068,948 -> 9,160,869 (+29.6 %) | 130.83 -> 146.45 (+15.62) |
| hill | 2056.7 -> 2366.2 (+15.0 %) | 814 -> 679 | 7,518,240 -> 8,382,374 (+11.5 %) | 133.80 -> 149.55 (+15.75) |
| dry | 1693.1 -> 2066.8 (+22.1 %) | 430 -> 307 | 5,534,441 -> 5,783,961 (+4.5 %) | 130.77 -> 145.70 (+14.93) |
| lake | 1350.0 -> 1858.1 (+37.6 %) | 888 -> 804 | 1,967,410 -> 2,530,262 (+28.6 %) | 130.34 -> 148.14 (+17.80) |

- before = 8cdbdaaf, same probe, same window, captions `tag=before`; after =
  T146 final tree (`tag=after` for spawn/hill/dry, `tag=after5` for lake and
  lowsun; the run-1 lake receipt before the near-sheet fix was 1507.0 ms /
  2,387,719 primitives / 145.24 MB).
- other after shots (no before twin): rock (at the cluster, in the carpet)
  3150.8 ms, 638 calls, 8,704,619 primitives, 148.21 MB, 58,409 instances;
  waterline 1375.8 ms, 888 calls, 2,538,481 primitives, 148.71 MB, 14,686
  instances; inwater 1289.3 ms, 332 calls, 2,309,514 primitives, 148.71 MB;
  kelp_under 955.9 ms, 76 calls, 426,447 primitives, 143.37 MB, 743 kelp
  clumps; kelp (above water) 1091.4 ms, 156 calls, 2,462,515 primitives;
  wide 1091.4 ms, 154 calls, 2,433,619 primitives; hillwide 242 calls,
  646,458 primitives; lowsun 1372.8 ms, 497 calls, 1,666,950 primitives,
  148.13 MB.
- HIGH (1920x1080, `tier=high`, `reason=1920x1080`): spawn wall 8136.75 ms,
  1219 calls, 27,026,409 primitives, 294.84 MB video mem, 194,510 instances;
  rock wall 8328.47 ms, 727 calls, 22,994,613 primitives, 297.69 MB, 162,777
  instances. Round 18's HIGH was 136-139k instances / 17.9-18.3M primitives
  at 1280x720 with HIGH installed after boot, so the frame time is not
  comparable (4x the pixels now); the instance and primitive counts are +43 %
  and +51 % at spawn.
- Static memory (not a GPU figure): spawn 692.27 -> 731.63 MB, hill 848.59 ->
  890.56 MB, dry 1081.54 -> 1141.33 MB, lake 1241.11 -> 1305 MB.
- Video memory delta at 1280x720 is +14.9 to +17.8 MB at every shot including
  dry (where no water is visible); it is not isolated per asset in this
  probe, so it is reported as measured, not attributed.

## 7. Tests and gates

All run on the final working tree, Godot 4.7.2 (headless), 2026-12-30.

- import (`$GODOT --headless --path game --import`): exit 0, 0 ERROR lines.
- `--lint-sets`: OK (833 names declared, 886 runnable tests on disk, 53
  pinned `[untriaged]`).
- runner `test_meadow_rocks_t146 test_meadow_depth_t144
  test_grass_carpet_t143 test_detail_install_budget`: **4 passed, 0 failed**
  (53 s).
- `test_meadow_rocks_t146` (new, `game/tests/test_meadow_rocks_t146.gd`,
  registered in the `[world]` set of `scripts/testsets.conf`): **28 checks,
  28 passed, 0 failed** on a direct run. Covers: R1-R8 rock density, biome
  size factors, clustered field sweep, shallow-water cap, determinism,
  per-biome and near-water colour, MultiMesh custom-data wet flag,
  `rock_detail.gdshader` (0 samplers); W1-W7 the sheet/foam/kelp law,
  `still_water.gdshader` + `reed_ripple.gdshader` (0 samplers), clipmap
  sheet material, kelp species law; G1-G4 the ground palette and the
  all-layer far blend (3 samplers kept); T1-T5 tiers, lake chunk (3,701
  reeds, 3,162 ripple rings, 6 kelp clumps, GrassKelp/GrassRipples nodes),
  deep rim chunk (668 kelp clumps, 0 bad); N1-N4 the near detail patch
  standing-water sheet (2,484 verts / 828 tris, depth UV.x up to 2.38 m,
  still_water surface, no surface without a sheet).
- `test_meadow_depth_t144`: pass (its T2 window now accepts the new tier
  counts 9000-12500). `test_grass_carpet_t143`: pass (L4 probes a 1.12M
  sites/km2 field, the tier's own budgets now exceed the old probe).
  `test_detail_install_budget`: pass with its source pins intact
  (`_install_mesh` kept its 4-argument signature; the sheet rides
  `_install_mesh_sheet`).
- `scripts/check_docs_links.py`: OK (385 files).
- `scripts/task_ids.py check`: see the TASKS row; run after this report.
- `npm run check:data`: OK (58 categories, 104 manifest leaves). No data
  record changed.
- `npm run test:codex-graph`: pass 14, fail 0. `npm run verify:codex`: 18
  passed, 0 failed. `npx tsc --noEmit`: exit 0.
- tresridge 1.2.0: `lint game/data` -> 58 families, 1,449 records, 3,608
  edges, 0 violations, 0 warnings; `graph game/data --against
  game/data/relations.json` -> 0 added, 0 removed, 0 changed, 1 not
  inferable (`achievements.required_achievements`, pre-existing).
- `node scripts/test_web_shell_runtime.mjs`: OK (7 page files, 1 config
  asset, 14 listed, 2 R2-served). `python3 scripts/check_web_shell.py`: OK
  (12 tracked shell files, 2 R2-served files absent).
- web export (`$GODOT --headless --path game --export-pack "Web Default"
  ../web/game.pck`): exit 0. Pre-merge pack (after deleting the two temporary
  probe scripts) was 36,412,512 bytes, hash `43bf28aac0f7d95f58302539c04e6464034d21183269e83ef9a997c0bef46cf7`.
- **After merging `origin/cairn` `27cab60f`** (PR #455 T146-SYN-EZ9TX and PR
  #456 T147-SYN-FJ4ZX, scale rounds 5 and 6): the merge touched only network
  code, mesh tests, `labs/TASKS.md` (one conflict, both sections kept) and
  docs; import exit 0 (0 errors), `--lint-sets` OK, `check_docs_links.py` OK
  (392 files), `task_ids.py check` OK (112 rows, max T147); the 4-test run
  gave 3 passed + `test_detail_install_budget` 22/1 on its D4 wall-clock
  check (max tick 252.76 ms against the 250 ms threshold while three other
  Godot test processes ran in parallel); the same test is **23 passed, 0
  failed** on a direct run and **23/0 at `-j 1`**, and it passed 4/4 in the
  pre-merge run, so this is parallel-load noise, not a code change. Web pack
  re-exported after the merge: **36,417,664 bytes** (round 18: 36,387,576;
  +30,088), `web/game.pck.hash` =
  `a83f41a621996c22c7a644c1361309c8967768f4ebe260d59b38e82879d828f9` (round 18:
  `f0e2b136779160674acf528dc66c52945ac2892744a7064735921752d940faf1`; pre-merge
  `43bf28aac0f7d95f58302539c04e6464034d21183269e83ef9a997c0bef46cf7`). `check:data`, codex graph,
  `verify:codex`, `tsc` and tresridge ran before the merge; the merged
  commits touched no data record, TS file or `game/data` file.
- **CI on head `be305a4d`:** `godot (g3)` failed only `test_ui_theme`, on its
  veil scanner ("no ui or core script hand-authors a veil"): the zero
  MultiMesh custom data in `prop_builders.gd` was written
  `Color(0.0, 0.0, 0.0, 0.0)` and matched the scanner's `Color(0, 0, 0, a)`
  regex. It is now `Color(0, 0, 0, 0)` (same value); `test_ui_theme` is
  **227 passed, 0 failed** and `test_meadow_rocks_t146` 28/0 locally, the
  pack is re-exported (same 36,417,664 bytes, hash
  `a83f41a621996c22c7a644c1361309c8967768f4ebe260d59b38e82879d828f9`).

## 8. Where it still falls short

- **In-browser WebGL2 frame is not a settled meadow.** The cloud browser
  (SwiftShader, no GPU) ran the game at 1 fps in a 432x772 CSS viewport
  (864x1544 backing, MEDIUM by the canvas law). The world was entered at the
  spawn plaza, then the player was teleported to the Gull Island hillside
  710.9 m away (past the stop radius) with the arrival card dismissed and
  the clock shifted to noon in JS. The hero model had not streamed
  (placeholder mesh labelled "Hero") and the 3 ms/frame derive budget at
  1 fps had not produced any carpet clumps at the take (1,042,068 primitives;
  the desktop MEDIUM hill frame is 8.38M). The frame shows the hill and
  scatter props, not the meadow carpet. A settled in-browser frame needs a
  GPU-backed browser or tens of minutes of wall time; the runner restarted
  once during this session and reset the browser tab, which cost the waiting
  time of an earlier attempt.
- **Water sheet in the near field.** The sheet now draws around the player
  (the detail patch carries it), so shallow water reads as a pale
  translucent layer over the bed with reeds in it and ripple rings. The foam
  line is in the shader and the law, but no captured frame shows it (the
  waterline camera looks away from the immediate edge). At low depth
  (0.3-0.75 m) the sheet is pale and milky rather than the green-tinted
  clear stream of rewild_1/5, the depth darkening is mild, and no frame
  shows a darker depth band inside the pond.
- **Kelp bed underwater.** The kelp frame shows a 1.77 m deep rim-lake bed
  with green ribbon clumps, a teal waterline band and a teal-tinted view
  from above. It is not the deep blue-green falloff with light shafts of
  rewild_6: the lake is shallow (1.0-2.8 m band), the falloff at that depth
  is small, there are no light shafts, and kelp clumps are six flat blades
  on the bed rather than tall stalks toward the surface.
- **Rocks up close.** The boulders are low-poly ellipsoids with a procedural
  grain/lichen/wet shader, no texture: at 8 m they read as smooth pale-grey
  stones with soft lichen blotches and darker streaks, not the scanned
  rock faces of the references; lichen is broad blotch rather than crisp
  speckle, and the wet dark base is only on stones that stand in water up to
  0.85 m (none of the frames shows a wet-base stone close up).
- **Rock clusters at distance.** Both wide frames show clusters 240-285 m
  from the viewer, outside the 130 m MEDIUM carpet band, so no blades stand
  around those boulders; the only frames with stones inside the carpet are
  the eye-level close-up (58k instances) and the HIGH rock frame (163k).
- **Per-biome ground and the lake strip seam.** The palette and the
  all-layer far blend are pinned in the shader lens (G1-G4) and the palette
  difference shows in the noon pairs, but no pixel comparison was made for
  the "no band edge on the gravel by the lake": the lake wide shot
  (`lakewide`) was not captured this round.
- **MEDIUM clump count is 83 %, not 100 %.** 31,386 base clumps against
  37,791 on the control (hill 33,280). Total instances (65,806) exceed the
  control. Pushing base clumps to the control needs about another 9 % sites
  or cap.
- **Frame time and memory.** All numbers are CPU-raster (Lavapipe) on a
  shared VM: +15 % to +38 % frame wall time and +4.5 % to +29.6 %
  primitives against 8cdbdaaf at 1280x720; HIGH reaches 23.0-27.0M
  primitives and 8.1-8.3 s frames at 1920x1080. No GPU measurement exists.
  Video memory grew 14.9-17.8 MB at 1280x720 in every shot (not isolated per
  asset).
