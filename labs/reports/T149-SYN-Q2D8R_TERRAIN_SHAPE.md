# T149-SYN-Q2D8R -- world look round 5: terrain shape, cliff strata, waterfall ribbon

Task key: `T149-SYN-Q2D8R`. Branch `feat/T149-SYN-Q2D8R` cut from `cairn`
`cf217c8e` (round-19 / T146). This round adds terrain shape detail (gullies
and washes, ridge erosion, rock outcrops with benches and cliff bands, cliff
strata with cracks and a waterfall ribbon, a sandy beach strip, a stone river
valley) and closes round-19 shortfalls (rock surface detail, deep kelp water
falloff and light shafts, a near pond-edge frame). The foam line and the wet
stone base are NOT shown close up (section 7).

No sky, atmosphere, fog, tonemap or data record was touched; no new binary
texture; `terrain_splat.gdshader` keeps 3 sampler uniforms, `rock_detail`,
`still_water` and the new `waterfall` shader have 0; `GRASS_BUDGET_MS` stays
3.0; the spawn apron anchors keep their heights (spawn 28.0, lake 26.516,
hill 86.255 m).

## 1. Shape law

`game/scenes/worlds/terrain_gen.gd`: an additive height delta
`shape_delta(dir, seed, h, sea)` with a weight vector `shape_weights(dir,
seed, h, sea)`. It is applied in `_terrain_height_base_nowrap` on the
analytic path, after `_natural_raw` (which stays the Julia-oracle field), and
gated by distance from spawn: zero inside `SHAPE_GATE_IN_M` 1500 m, full at
`SHAPE_GATE_OUT_M` 2300 m, so nothing inside the gate moves (dry anchors
206.7 / 222.8 m, rim 28.3 m). It also fades out toward rivers
(`_river_shape_fade`: zero on a river centreline and within
`SHAPE_RIVER_FADE_M` 24 m, full past `SHAPE_RIVER_CLEAR_M` 220 m; reads the
river paths only, sector-cached), and `river_springs` traces with
`_shape_bypass` so the river network runs on the pre-shape land field and
never reads or writes the shared height / water-table caches. The same delta rides the backend branch of `_terrain_height_base_nowrap`
(same gate and fade), so a backend that serves the natural field composes
to the law-native height (`probe_sundered_backend`: spawn dome 41 samples,
polar caps 50, home 3, worst delta 0.000000 m). It also fades out across
the cartway corridor (`_road_shape_fade`: zero within `SHAPE_ROAD_FADE_M`
200 m of a road centreline, full past `SHAPE_ROAD_CLEAR_M` 420 m; road
paths only, sector-cached) and `road_specs_cached` builds the road table
with `_shape_bypass`, so the road path, beds, decks and walk surface stay
bit-identical to the pre-shape law (`test_road_surface` 11/11). That keeps the
carved beds and the perched water table identical to the pre-shape hydrology:
`probe_terrain_climate` reports 12 rivers with a worst up-step of 0.23 m
(4.88 m before the fade).

| Constant | Value | Role |
| --- | ---: | --- |
| `SHAPE_GATE_IN_M` / `SHAPE_GATE_OUT_M` | 1500 / 2300 m | spawn apron gate |
| `SHAPE_GULLY_DEPTH` | 1.7 m | gully / wash cut (warped ridged noise, 260 m) |
| `SHAPE_RILL_DEPTH` | 0.55 m | fine rills (560 m) along the downhill fall line |
| `SHAPE_RIDGE_AMP` | 2.6 m | ridge erosion: crests lifted, faces cut |
| `SHAPE_BENCH_STEP` | 1.5 m | outcrop benches (outcrop patches above 8 m) |
| `SHAPE_CLIFF_STEP` | 7.0 m | cliff bands in outcrop patches |
| `SHAPE_RIVER_FADE_M` / `SHAPE_RIVER_CLEAR_M` | 24 / 220 m | river-corridor fade of the delta |

Probes on the final tree:

- gully floor at offset (-1225.8, 4540.0, -5097.2): h 222.8 m, axis about
  (-0.22, 0.97, 0.06); the bank rises +7.5 m at 14 m across the axis; the
  gully mask thins from > 0.95 on the floor below 0.95 on the bank (test
  lens: floor delta -1.x m, floor level along the axis within 1.2 m over
  14 m on both sides, bank rise > 2 m).
- outcrop site at offset (-1236.8, 4540.0, -5101.2): h about 224-226 m,
  outcrop mask 1.0; the splat reads rock 0.93 on the steep face and 0.75 on
  the ridge top against 0.52 on plain steep ground outside a patch.
- shape delta is 0.0 on the spawn, lake and hill anchors and on the sea
  floor; on the 3 km ring 12+ of 24 samples are nonzero, max > 0.8 m.

## 2. Splat, rock, water

`game/data/shaders/terrain_splat.gdshader` (3 sampler uniforms kept),
`rock_detail.gdshader` (0), `still_water.gdshader` (0).

- **Outcrop exposure.** Outcrop patches (`f_out`) add rock to the splat on
  steep faces and ridge tops and give the patch's extra grass shares back to
  rock (`rel_o = 1 - f_out * 0.75`).
- **Beach strip.** `u_beach_strip` 1.0 / `u_beach_strip_m` 1.4 m: a pale sand
  band on low-slope ground from the sea line up to 1.4 m, noise broken,
  coast-only (`shore_dry`). Test lens with a forced grass skin: sand 0.71 in
  the band against 0.00 above the band and on steep ground.
- **Stone river valley.** `major_river_spec` picks the largest single river
  drop; `river_stone_valley` (reach `STONE_VALLEY_REACH_K` 6.0) lays stone
  + scree along that valley's banks (test lens: valley bank rock > 0.45 and
  more scree than far ground; zero far from the valley).
- **Cliff strata and cracks.** Bedded strata bands on the wall's height axis
  (`bed` warm/cool bands + a dark seam) and thin dark cracks down steep rock
  faces (`u_cliff_cracks` 0.55).
- **Rock surface detail.** `rock_detail.gdshader`: a fourth fine grain
  octave (~9 cm cells) and crisper lichen spots (tighter threshold on a fine
  break-up); the local wet dark base is kept.
- **Deep water.** `still_water.gdshader`: in the underwater branch the
  falloff follows the sheet's own depth (teal at the kelp edge, deep
  blue-green at `KELP_MAX_DEPTH`) and light shafts drift across the deep
  band (`u_light_shafts` 0.62, `u_shaft_color`).

## 3. Waterfall ribbon

`game/scenes/worlds/terrain_gen.gd`, `globe_clipmap.gd`, new
`game/data/shaders/waterfall.gdshader` (66 lines, zero sampler uniforms).

- **Site search.** `TerrainGen.cliff_fall_site(dir, seed)`: coarse 16 m grid
  over +-160 m, the top 6 candidates refined at 2.5 m, then a 14 x 2.4 m
  walk along the fall line; a site needs slope >= `CLIFF_FALL_MIN_SLOPE` 0.9
  and drop >= `CLIFF_FALL_MIN_DROP` 4.5 m. It uses
  `SECTOR_CACHE.push_bypass()` so it reads the exact shape law, and is
  memoised per sector (`_fall_cache`): 340-500 ms on the first call, 0-1 ms
  after. It returns `{}` at the flat spawn and hill anchors and at the dry
  outcrop (exact slope there peaks at 2.3 and fall lines drop only ~1.3 m).
- **Ribbon.** `TerrainGen.waterfall_ribbon_arrays(site)` builds a strip
  along the fall line that rides above the wall (tests: vertex radius offset
  positive over RADIUS, arrays match the point count). `globe_clipmap.gd`
  creates a `WaterfallRibbon` MeshInstance3D under the clipmap root,
  refreshes it when the player moves (`_maybe_update_waterfall`), exposes
  `waterfall_info()` (keys `site`, `has_node`, `tris`) and drops the node
  beyond `WATERFALL_KEEP_M` 900 m.
- **What the clipmap builds.** At the valley wall (player at CLIFF_SPOT
  (-3016.0, -7058.0, 7880.0)): 28 tris, drop 54.33 m, top 312.1 m ->
  bottom 257.8 m, offsets top (-3001.3, -7093.1, 7793.0) / bottom (-3013.5,
  -7088.4, 7823.9). The frames and these numbers were captured on the tree
  before the river-corridor fade fix (section 1). On the final tree the test
  lens calls `cliff_fall_site` again at its own valley centre: drop 51.32 m,
  15 points, top 508.4 m -> bottom 457.1 m, 577 ms first call, 0 ms memoized,
  ribbon arrays 30 verts / 84 indices riding 0.30 m above the wall, and no
  fall at the spawn and hill anchors; the exact fall picked at CLIFF_SPOT
  after the fade was not re-captured. The captions in the capture log (`T146| cliffwide:
  waterfall ribbon_node=true tris=28 drop=54.33 ...`) come from the running
  clipmap. The wall carries a ladder of steep faces about 25 m apart: the
  site search picks the steepest within 160 m of the player, so moving the
  player 25 m up the wall picks the next fall. In the capture the camera
  follows the live site.

## 4. Frames

All frames are 1280x720 PNG converted to q3 JPG. They were rendered by
Godot 4.7.2 Forward+ with the **llvmpipe software Vulkan** ICD (lavapipe)
under Xvfb; the log prints `Vulkan 1.4.318 - Forward+ - Using Device #0:
Unknown - llvmpipe (LLVM 20.1.2, 256 bits)`. No GPU was used and no fps is
claimed. Before = a worktree at `cf217c8e` (`T146` merge), after = this tree;
the same capture script and the same shot list ran on both. Weather/clock is
the game's morning at 1280x720, MEDIUM tier.

- `T149-SYN-Q2D8R-compare-shape.jpg` -- 3 columns (gully, outcrop,
  cliffwide), top row before, bottom row after.
- `-spawn-before/after.jpg`, `-hill-before/after.jpg`,
  `-lake-before/after.jpg` -- the anchor pairs. The third-person rig camera
  settles on a different heading / pitch between the two runs (the shape
  law moves the ground outside the gate and the rig follows the terrain), so
  these are same-anchor, not pixel-aligned. Spawn: the meadow, two waystones,
  the Haven door, farm NPCs, house, hero and daisies are the same before and
  after. Hill: tall lush blades with the golden and red flower props and the
  sea. Lake: the green plain, the orange-red / pink flower props, the ridge
  lake with the sun and glint, the sea beyond.
- `-dry-before/after.jpg` -- before: the rig camera sat high over a smooth
  golden slope with the sea on the horizon (3 grass chunks, 19,296
  instances). After: the camera sits at eye level behind the player; the
  slope at the right carries eroded rill lines and ridges that are not in
  the before frame; grass is sparser (7,590 instances, 2 of 3 chunks, see
  section 6).
- `-gully-before/after.jpg` -- before: the camera at the gully mouth sits
  inside the tall golden savanna grass, a pale boulder behind, flat ground.
  After: the camera stands on the cut gully floor: a rill-streaked brown
  wall on the left, the flat floored gully running away from the camera, a
  large pale boulder at the wall base, the player mid-frame, dry grass tufts
  on the floor.
- `-outcrop-before/after.jpg` -- before: flat golden savanna with white
  flower props and tall grass (the pre-existing pale yellow-green sky band
  crosses the sky in this frame). After: a steep eroded wall with vertical
  rills and a pale boulder on the left, a flat brown floor, the player at
  the wall base. The outcrop's rock colour reads as brown-grey wall; the
  benches are not distinct at this distance.
- `-cliffwide-before/after.jpg` -- the wide cliff shot, camera at ground +
  2.0 m at CLIFF_SPOT looking up at the wall mid-height (130 m away). Before:
  a smooth grey-green grass slope rising to the right, pale flower props on
  the ridge, the pre-existing pale sky band; no ribbon. After: the same
  slope; a pale ribbon strip is draped over the notch in the ridge (centre
  of the frame), with small pale tufts along the crest.
- `-cliffclose-after.jpg` -- camera 22 m downhill of the fall bottom at
  ground + 1.7 m, looking up at 0.70 of the fall: the pale ribbon lies over
  the notch of a smooth blue-grey shaded hillside, pale boulders scattered on
  the slope, sky above. The wall reads as a smooth shaded slope, not layered
  cracked rock (section 7). The before twin at the same camera spot
  (`-cliffclose-before.jpg`) rendered inside the terrain (floating boulders
  and tufts against the sky: the near patch had not built at that spot
  without the ribbon site), so there is no valid before twin for this shot.
- `-valley-before/after.jpg` -- camera 36 m behind the crest and 12 m to the
  side at ground + 2.2 m, looking down at the fall base. Before: a close
  smooth grey-blue slope with a big boulder at the right. After: the drop
  into the valley in blue-grey haze; the valley floor is veiled by the
  ground mist (height fog pools below world Y about 2.5 m, and the camera
  sits 345 m up on the peak); the ribbon shows as pale strips at the centre.
  Weak frame, kept for honesty.
- `-rock-before/after.jpg` -- the same eye-level camera 7.9 m from the
  boulder cluster on the hill. Before: the boulder is a smooth flat blue-grey
  mass with soft blotches. After: visible grain and speckle and darker
  streaks on the boulder, the hero standing on it, lush grass around.
- `-foam-before/after.jpg` -- 0.45 m above the pond sheet, 2.2 m inside the
  far-side waterline, looking along the edge. Before: big reed blades fill
  the left foreground, a pale boulder at the bottom centre, grass tufts
  standing in the water, the dock, a ship and a lighthouse beyond. After:
  the reeds are fewer (left edge), the pale boulder sits at the bottom
  right at the water's edge, tufts stand in the blue-tinted sheet, the dock
  and ship beyond. NO crisp white foam line is visible in either frame.
- `-kelpdeep-after.jpg` and `-kelpdeep_under-after.jpg` -- from above:
  teal-green deep water with kelp blades below the sheet and a soft light
  shaft; underwater (camera 1.05 m below the sheet): green kelp blades
  standing on the bed under a teal-blue rippling surface with light. Before
  twins: `-kelpdeep-before.jpg` is a dark flat teal with pale blobs and the
  hero in frame; `-kelpdeep_under-before.jpg` has the hero's back filling
  the frame (the camera sits behind the player) on the bed with the sheet as
  a teal band behind.
- The after-only valley, kelp and cliff shots show no grass instances: at
  those remote sites the carpet had not derived in the 4 settle frames
  (`grass chunks 0` in the receipt).

## 5. Perf receipt against `cf217c8e`

Lavapipe software Vulkan (llvmpipe), 1280x720 window (the receipt's `res`
field reads the 1920x1080 window size), MEDIUM tier, shared VM. No GPU was
used; no GPU number is claimed. `wall` is the probe's frame wall time in ms.
Before and after ran the same script back to back on the same VM. The after
receipts were taken on the tree before the river-corridor fade fix; the
later code edits are the fade (one sector-cached river-mask lookup per
uncached height sample), the river-tracing bypass, the shape delta on the
backend branch only (no backend is installed in the frames or the receipts,
so that branch does not run there), and the road-corridor fade with the
road-build bypass (the road fade only acts on the far field the gate opens,
in which the frames' spawn-gated anchors do not sit). spawn, hill and lake
sit inside the spawn gate where the delta is zero, so their geometry is the
same before and after; the after re-capture on the fix was started and had to
be stopped (shared-VM contention), so its numbers are not reported.

| shot | wall ms before -> after | draw calls before -> after | primitives before -> after | video mem MB before -> after | grass instances |
| --- | --- | --- | --- | --- | --- |
| spawn | 3229.92 -> 2591.05 (-19.8 %) | 1117 -> 1116 | 9,810,220 -> 9,810,198 (-22) | 146.42 -> 146.42 | 65,743 -> 65,743 |
| hill | 2679.63 -> 2724.92 (+1.7 %) | 708 -> 708 | 10,345,424 -> 10,343,133 (-2,291) | 149.61 -> 149.61 | 69,728 -> 69,726 |
| lake | 1711.69 -> 1816.63 (+6.1 %) | 801 -> 810 | 2,371,870 -> 2,361,364 (-10,506) | 145.35 -> 146.57 | 14,869 -> 14,690 |
| dry | 2508.14 -> 1643.43 (-34.5 %) | 339 -> 367 | 6,846,167 -> 4,492,767 (-34.4 %) | 146.61 -> 145.47 | 19,296 (3 chunks) -> 7,590 (2 chunks) |

- **dry is not a like-for-like pair:** the after receipt settled at its
  60-frame cap with one grass job left (`drains 1398, frames 60, jobs_left
  1`, 264 s of settle wall time), so 7,590 of 19,296 instances were drawn at
  the take. Its lower primitives and wall time are the missing chunk, not a
  speedup. The dry after frame is the same take.
- spawn primitives are identical (-22 of 9.8M) and the grass count is
  identical (65,743); hill differs by -2,291 primitives (-0.02 %). The wall
  times under llvmpipe move with VM load (spawn -20 %, hill +1.7 %, lake
  +6 %): treat wall times as noise, not as a speed claim.
- Static memory (not a GPU figure): spawn 730.99 -> 743.50 MB, hill 890.78 ->
  911.47 MB, lake 1317.23 -> 1538.19 MB, dry 1162.28 -> 1388.02 MB. Nodes:
  spawn 4669 -> 4670, hill 5123 -> 5121, lake 5176 -> 5219, dry 4720 -> 4972.
- After-only shots (from the full after run on the same tree; no before
  twin in the same run): cliffwide 1267.77 ms, 119 calls, 1,927,237
  primitives, 142.03 MB video mem, 4,232 nodes; cliffclose 857.25 ms, 157
  calls, 3,360,365 primitives, 143.48 MB; valley 1042.74 ms, 188 calls,
  3,149,907 primitives, 143.48 MB; gully 370 calls, 3,167,484 primitives,
  993 grass instances; before twins for cliffwide / cliffclose / valley /
  gully: 1531.45 / 661.87 / 1144.89 / 1352.55 ms, 120 / 138 / 187 / 412
  calls, 1,926,687 / 2,520,307 / 3,120,593 / 5,563,253 primitives.

## 6. Tests and gates

All run on the final working tree (Godot 4.7.2 headless, 2026-12-30) unless
noted. The frames and the perf receipts in section 5 were taken on the tree
before the river-corridor fade fix (section 1). Later edits apply the same
delta on the backend branch and add the road-corridor fade with the
road-build bypass (section 1; no backend is installed in the frames or the
receipts, and the road fade only acts on the far field the gate opens, in
which the frames' spawn-gated anchors do not sit). Tests below were re-run
against the final tree where named.

- import (`$GODOT --headless --path game --import`): exit 0, 0 ERROR lines.
- `--lint-sets`: OK (834 names declared, 887 runnable tests on disk, 53
  pinned `[untriaged]`).
- `test_terrain_shape_t149` (new, `game/tests/test_terrain_shape_t149.gd`,
  registered under `[world]` in `scripts/testsets.conf`): **34 checks, 34
  passed, 0 failed** on the final tree. Covers: S shape weights (gully mask
  > 0.9, outcrop mask > 0.9, ridge crests and eroded faces, bounds,
  determinism); G spawn gate (zero on the spawn, lake and hill anchors and
  on the sea floor, active on the 3 km ring); U gully cut (floor delta,
  level along the axis, bank rise); R ridge erosion; O outcrop exposure
  (rock 0.93 steep / 0.75 top against 0.52 on plain steep ground); B beach
  strip (sand 0.71 against 0.00 above the band and on steep ground); V
  stone valley (major drop 338.0 m, mask 1.00, banks rock 0.65 / scree
  0.26 against 0.00 far away); W waterfall (fall site drop 51.32 m, 15
  points, 508.4 -> 457.1 m, 577 ms first call / 0 ms memoized; ribbon arrays
  30 verts / 84 indices riding 0.30 m over the wall; no fall at spawn or
  hill; clipmap wiring and quiet `waterfall_info()` before any recenter); H
  shaders (all four load; sampler uniforms splat=3, water=0, rock=0,
  waterfall=0; strata/cracks/beach strip/outcrop seam, grain/lichen/wet
  base, deep falloff/light shafts, waterfall uniform block).
- `probe_terrain_climate`: **32 checks, ALL PASS** on the final tree (12
  rivers, worst up-step 0.23 m).
- `test_julia_terrain`: PASS on the final tree (`_natural_raw` unchanged:
  the shape delta is applied after it). `test_terrain_determinism`: 23
  passed, 0 failed. `test_terrain_splat_skin`: pass (0 FAIL lines).
  `probe_biome_skin`: 37 checks, ALL PASS.
- Before the fade fix (same shape law, delta applied inside `_natural_raw`):
  `test_meadow_rocks_t146`, `test_meadow_depth_t144`,
  `test_grass_carpet_t143`, `test_terrain_splat_skin`,
  `test_terrain_determinism`, `test_rock_field` all passed (0 FAIL lines
  each).
- `scripts/check_docs_links.py`: OK (392 files). `scripts/task_ids.py check`:
  OK (112 rows, max T149).
- `npm run check:data`: OK (58 categories, 104 manifest leaves).
  `npm run test:codex-graph`: pass 14, fail 0. `npm run verify:codex`: 18
  passed, 0 failed. `npx tsc --noEmit`: exit 0.
- tresridge 1.2.0: `lint game/data` -> 58 families, 1,449 records, 3,608
  edges, 0 violations, 0 warnings; `graph game/data --against
  game/data/relations.json` -> 0 added, 0 removed, 0 changed, 1 not
  inferable (`achievements.required_achievements`, pre-existing).
- `node scripts/test_web_shell_runtime.mjs`: OK (7 page files, 1 config
  asset, 14 listed, 2 R2-served). `python3 scripts/check_web_shell.py`: OK
  (12 tracked shell files, 2 R2-served files absent).
- `git diff --check`: clean; docs, test and shader are ASCII-only.
- web export (`$GODOT --headless --path game --export-pack "Web Default"
  ../web/game.pck`) after the fade fix: exit 0; `web/game.pck` **36,449,576
  bytes** (+31,912 over T146's 36,417,664), sha256
  `976454f1a4cc39fb28933639debdba46335019ea82ec50f43c5ec91a6cd16c5f`.
- `scripts/test_select.sh --explain --files <changed files>`: smoke, world,
  data, economy (and `all` for `scripts/testsets.conf`). The local runner on
  those four sets finished on the pre-merge tree with **332 passed, 1 failed**:
  `probe_sundered_backend` (spawn dome worst delta 0.156 m, polar caps
  4.615 m, home unchanged). Cause: the shape delta was applied on the analytic
  path only, so the backend branch returned the un-shaped height. Fixed by
  applying the delta on the backend branch too (same gate and fade);
  `probe_sundered_backend` re-run **17/0** (worst delta 0.000000 m on the
  spawn dome, polar caps and home samples) and `test_terrain_shape_t149`
  34/0 again.
- **PR head `96b0348d` CI round.** g3, mesh soak, Cloudflare Pages, plan,
  links, the data checks and the web pack export passed. Three groups failed:
  - g4 `probe_terrain_backend`: with the delta on the backend branch its
    clean-ground fan and reinstall expectations (`terrain_height == backend
    field`) no longer matched. The shape detail is a new legal tail over any
    installed field (like the sculpt and hydrology tails the probe already
    allows), so the probe now adds `shape_delta` to its expected value (and
    to `expect_again`); no assertion was removed. Re-run **11/0**.
  - g2 `test_road_surface`: the body seated on the highway node 11.2 km from
    spawn (delta there -0.59 m) missed the corner snap after the shoulder
    walk on the neutral run and slid away (1.15x 3.86 m/s against 1.00x
    10.20 m/s; local debug: not on floor, road weight 0.00). Fixed by the
    road-corridor fade and the road-build bypass (above), which restore the
    pre-shape road exactly. Re-run **11/11**.
  - g1 `test_dungeon_portal`: a live-combat timing test (wave 1 must reach
    fighting within 30 s wall clock, `_wait_fighting(..., 30000)`); no
    terrain, road or shader reference. It passed in the local sets run and
    on `cairn` `733d6bc9`; re-run locally **26/0**. Treated as flaky under
    the shared CI runner.
- After these fixes: `probe_sundered_backend` 17/0, `probe_terrain_backend`
  11/0, `test_terrain_shape_t149` 34/0, `test_road_surface` 11/11,
  `test_dungeon_portal` 26/0, `probe_terrain_climate` 32 ALL PASS,
  `test_terrain_determinism` 23/0, `test_julia_terrain` PASS,
  `test_road_deck_conform` 4/0, `probe_roads_flow` 14 ALL PASS,
  `probe_road_table` rc 0 (0 fail), `probe_road_bridges` rc 0 (0 fail),
  `test_river_water_features` rc 0 (0 fail).
- **After merging `origin/cairn` `733d6bc9`** (world lane round 19 T153,
  scale rounds 8 and 9 T151): one conflict in `labs/TASKS.md` (both
  sections kept), `scripts/testsets.conf` auto-merged; import exit 0 (0
  ERROR), `--lint-sets` OK, `task_ids.py check` OK (114 rows, max T153),
  `check_docs_links.py` OK (409 files), `test_terrain_shape_t149` 34/0.
  Web pack re-exported after the merge, the backend-branch fix and the
  road-corridor fade: **36,488,176 bytes** (+70,512 over T146's 36,417,664),
  `web/game.pck.hash` =
  `0212ac99018666f969523c392fb422b90cbe58872934ba09f085bfa04597a5c4`
  (before the road fade 36,487,152 bytes,
  `5522d4a87708efaf0a751abee24addb231f355886b9eab73b736174fa9867c36`;
  pre-merge 36,449,576 bytes,
  `976454f1a4cc39fb28933639debdba46335019ea82ec50f43c5ec91a6cd16c5f`).
  `check:data`, codex graph, `verify:codex`, `tsc` and tresridge ran before
  the merge; the merged commits touch no data record, TS file or
  `game/data/shaders` file.

## 7. Where it still falls short

- **Cliff face reads as a smooth slope, not layered cracked rock.** The
  strata bands, seams and cracks are in `terrain_splat.gdshader` (pinned by
  the test lens) and the outcrop patches expose rock, but in every captured
  cliff frame the wall is a smooth shaded blue-grey/green hillside. The near
  splat patch (60 m) covers the wall only in the cliffclose shot (22 m
  downhill of the fall bottom), and that shot is backlit and shaded; the
  wide shot is 130 m away, in the far tier. The cliff bands (`SHAPE_CLIFF_STEP`
  7.0 m) read as a ridge notch at the ribbon, not as a banded face. A
  readable strata frame needs a camera on the wall inside the near patch in
  sunlight, which I did not get.
- **Valley frame is hazy.** The ground mist (height fog, pools below world
  Y about 2.5 m) fills anything below the player's floating-origin plane.
  With the camera at the player the first cliff attempts were white-out
  (discarded, not in the folder); the final cliff frames put the player at
  the camera, so the wall stays clear. The valley shot looks down from the
  crest into the mist layer: the fall base and the valley floor are veiled.
- **No foam line or wet stone base close up.** After probing, no rock-field
  stone sits at a rendered waterline in the rim lake or the river valley,
  and the one stone in standing water in the spawn pond has a 0.02 m film
  over it. The pond-edge frame shows reeds, the sheet, a boulder at the
  water's edge and the sea beyond, but no crisp white foam band. The wet
  dark base on rocks is in the shader and the round-19 rock close-up
  scenario, but no frame here shows it clearly.
- **Beach, stone valley, outcrop benches are test-lens facts only.** The
  coast biome skin is sand everywhere already, so the beach strip was
  verified only in the test lens with a forced grass skin (sand 0.71 vs
  0.00); no captured frame shows it (the earlier coast frames were plain
  grey flats and were dropped). The stone river valley and the outcrop
  benches are pinned by the test lens and probes but are not readable in the
  captured gully/outcrop frames.
- **Dry after frame is under-derived.** 2 of 3 grass chunks (7,590 of
  19,296 instances) at the take, so the savanna looks sparser after than
  before for a capture reason, not a code reason.
- **Anchor pairs are not pixel-aligned.** The third-person rig camera
  settles on a different heading/pitch between runs at spawn, hill, lake and
  dry.
- **No GPU measurement.** All frame times are llvmpipe software raster on a
  shared VM; wall times moved -20 % to +6 % between identical-code shots.
