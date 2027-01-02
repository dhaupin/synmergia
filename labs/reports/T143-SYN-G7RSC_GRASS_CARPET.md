# T143-SYN-G7RSC -- world look round 2: the grass carpet

Task key: `T143-SYN-G7RSC`. Branch `feat/T143-SYN-G7RSC` cut from `cairn` at
`8424c4d1` (PR #445, round 1), merged with `cairn` `96e6762f` (PR #449, net
scale round 4, with PR #446) and `1d344753` (PR #450, scale round 4 item 2)
before the final gates and the web export; the tests and gates below ran on
that final tree. The
sky, atmosphere, fog, tonemap, the seven terrain splat textures and
`terrain_splat.gdshader` slot order are untouched. No new textures, no
`CREDITS.md` change, no new config leaf. The clipmap and `detail_garnish.gd`
hand-placed sprigs are untouched.

## 1. The law (`game/core/world/grass_carpet.gd`)

Pure static module; the stream (`prop_stream.gd`) and the builders
(`prop_builders.gd`) only execute it. `PropLayer` re-exports every constant
and wrapper.

- **Tier profile** (radius, sites/km2, sparse-layer detail, flat flag, chunk
  cap; sites are scaled again by the tier grass mult in `data/quality/q_*.tres`,
  low 0.35 / medium 0.7 / high 1.0):

  | Tier | Stop radius | Sites/km2 | Detail | Flat look | Chunk cap | Clumps in stop disc |
  | --- | ---: | ---: | ---: | --- | ---: | ---: |
  | LOW | 70 m | 150,000 | 0.30 | yes | 9,000 | about 1.2k |
  | MEDIUM | 130 m | 235,000 | 0.65 | no | 20,000 | about 8.8k |
  | HIGH | 210 m | 280,000 | 1.00 | no | 31,000 | about 36k |

- **Splat gate** (`splat_ok`): grass weight >= 0.38, and grass must be at
  least sand/1.10, rock/1.25, scree/1.25, with snow <= 0.25, litter <= 0.55,
  dirt <= 0.40. The site weight `density_w` = 0.30 + 0.90 * grass share, so
  pure grass fields are full and mixed savanna edges thin out.
- **Species** (`species_for`): read from the same splat weights, wetness
  (`tint.a`) and tint, no second biome map. `shore_k` = 1 - gap/1.6 from the
  smaller of sea gap and standing-water gap; reeds at `shore_k` >= 0.35; else
  golden at dryness >= 0.58, olive >= 0.24, lush below. Dryness comes from a
  warm tint or low moisture, damped in wet biomes and near water, plus a
  per-site patch wobble of 0.30 so fields read golden rises and olive hollows.
- **Falloff**: `(1 - d / radius) ^ 1.0`, exactly 0 at the stop radius; the
  derive sizes its candidate budget from the area-weighted mean (1/3).
- **Sparse layers**, rolls hashed from the site itself (split derives stay
  byte-identical):
  - seed heads: 8.5% lush/olive, 22% gold, 46% reed (x tier detail);
  - wildflowers: 8.5% lush/olive, 11% gold (60% daisy, 20% butter, 20%
    heather);
  - red accents: 0.8% lush/olive, 0.6% gold (none on reeds).
- **Lattice**: a 9 x 9 node ground lattice per chunk (15 fields: splat, wet,
  tint, sea gap, water gap, moisture, height). Candidates read the lattice;
  cells near water (25 m) and every placed blade take an exact
  `grass_ground()` read, so the reed line sits on the real waterline and
  roots sit on the real ground.

## 2. Streaming and budget (`prop_stream.gd`, `prop_layer.gd`)

- A chunk is enqueued when its centre is inside `max(260, radius + 240)` m and
  dropped past band + 60 m; the pad covers every chunk the stop disc can
  touch. `PropChunk.chunk_edge_dist_m <= radius + 1` refuses grass in a
  neighbour chunk the disc cannot reach. Chunks stream in and out per chunk;
  no whole-field rebuild.
- Per-chunk ceiling `GRASS_PER_CHUNK_CAP` = 32,000 instances (also re-exported
  by `PropLayer`), per-frame derive budget `GRASS_BUDGET_MS` = 3.0 ms,
  first draw at `GRASS_PARTIAL_MIN` = 150 blades.
- Gated derive (provider has `grass_ground`): `target` = tier base x splat
  sum x disc share; candidates drawn in the disc, refused by radius, authored
  ground refusal, exact water check, splat gate, sea floor, falloff x hash
  lottery; only placed blades pay an exact ground read and `classify`.
- Legacy providers (stub / moon / underworld) keep the old stub path.

## 3. Builders and shader (`prop_builders.gd`, `grass_blade.gdshader`)

- Child nodes per chunk: `Grass` (pinned 42-vert `_shared_grass_mesh` plus
  `_grass_material()`), `GrassLush` (new 13-blade clump, 26 tris, 78 verts,
  built beside `Grass` on lush sites), `GrassGold` (13-blade gold clump),
  `GrassReeds` (tall 1.10 scale reed clump), `GrassSeeds`, `GrassBlooms`,
  `GrassRed`. Scale range 0.70..1.35.
- `grass_blade.gdshader`: zero texture units, no screen or depth reads, no
  custom instance attributes; WebGL2 / Compatibility safe. Wind is `TIME` only
  (no per-blade CPU update): the same `wind_dir` (1.0, 0.25), `wind_gust_dir`
  (0.35, -0.85) and travelling gust waves as `foliage_wind.gdshader`, so the
  grass tips, seed heads and tree crowns sit under one passing gust front.
  `wind_flat = 1` (LOW tier) drops to one slow harmonic, no cross-wind
  flutter, a shallower bend and a steadier gust.
- Materials carry paint in vertex colour and per-instance tint, BACKLIGHT
  translucency, tip lift; blossom heads fade toward the meadow tone far away.

## 4. Frames viewed

Four comparison cards, each 1600x900 (tiles 800x450): left = before
(`8424c4d1`), right = after (this branch merged with `96e6762f`). The three
phase cards: top row = spawn vista, bottom row = the T139 hill `go_to` mark
(x 44.4, y 9.0, z 709.2). The close card: top row = eye-level dry savanna
grass + flowers (noon), bottom row = eye-level marsh-shore reeds (noon).
1280x720, Vulkan on lavapipe (software rasteriser), Xvfb, MEDIUM tier
auto-selected, `SYN_AGENT=1`, `SignService` clock override: noon 0.25, dusk
0.47, night 0.75. All four cards were viewed. Before frames come from a
worktree at `8424c4d1` with the same probe; after frames from the branch.
The probe is not shipped (summary in section 6).

![noon comparison](T143-SYN-G7RSC-compare-noon.jpg)

![dusk comparison](T143-SYN-G7RSC-compare-dusk.jpg)

![night comparison](T143-SYN-G7RSC-compare-night.jpg)

![close comparison](T143-SYN-G7RSC-compare-close.jpg)

What the frames show:

- **Noon, spawn.** Before: short sparse tufts of the base carpet on scanned
  green ground. After: knee-high 13-blade tussocks (base + lush clump on every
  site) with tiny pale seed heads and flower specks; the trail, HUD, statues
  and sky are the same in both.
- **Noon, hill.** Before: small tufts on the slope, a gold flower patch at
  right. After: tussocks over the whole hillside and larger gold flower heads
  at right. The after frame is darker because a cloud crossed the sun between
  the two captures (live weather, same clock); compare the grass, not the
  brightness.
- **Dusk (0.47).** Both frames share the blue-pink twilight sky and pink
  clouds; the after grass reads as taller darker clumps, the gold flower heads
  at the hill's right are more visible.
- **Night (0.75).** Both share the navy starry sky, moon glow and the warm
  tan trail fill (kept). The after tussocks stand out in moonlight; before
  only small tufts show.
- **Close, dry savanna (top row).** Before: mostly bare textured slope with a
  few small tufts, the old hand-placed pink/red accent clusters and purple
  heather. After: the same accent clusters plus scattered golden tussocks and
  a seed-head tuft at left, wildflowers and more tussocks up the slope; the
  foreground is still mostly bare.
- **Close, marsh shore (bottom row).** Before: the base carpet dotted densely
  with small tufts over the flat, pink accents. After: tall green reed clumps
  with pale seed heads in the right foreground, a buttercup patch, daisies and
  a red accent group in the middle distance, hazy horizon and a pale water
  band at the right. The left foreground is bare.

## 5. Performance receipt

Same probe, same machine (shared VM), software Vulkan (lavapipe/llvmpipe on
CPU), Xvfb 1280x720, MEDIUM tier, 4-frame average after settle, wall-clock
frame period (the FPS monitor snaps to 1000 on this rasteriser) plus
`PerfReceipt.block()` averages, grass instances summed over the chunk nodes:

| View | Run | Frame ms (avg) | Draw calls | Primitives | Video mem MB | Memory MB | Grass instances |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| spawn | before (`8424c4d1`) | 1634.38 | 856 | 3,687,621 | 144.61 | 725.59 | 37,791 |
| spawn | after (run A) | 893.04 | 1086 | 2,862,249 | 143.19 | 706.26 | 14,480 |
| spawn | after (run B) | 1083.75 | 1015 | 2,644,420 | 143.19 | 707.40 | 14,480 |
| hill | before (`8424c4d1`) | 878.27 | 614 | 2,735,441 | 146.02 | 880.30 | 18,896 |
| hill | after (run A) | 1056.35 | 655 | 3,113,427 | 145.77 | 859.97 | 14,689 |
| hill | after (run B) | 1207.42 | 655 | 2,667,190 | 145.77 | 861.26 | 14,689 |

After instance counts (run B, deterministic, same in both runs): spawn 20
nodes / 4 chunks / 14,480 = Grass 6,856, GrassLush 6,856, Seeds 388, Blooms
340, Red 40; hill 19 nodes / 4 chunks / 14,689 = Grass 6,932, GrassLush 6,932,
Seeds 385, Blooms 401, Red 39. Before: only the base `Grass` node, 37,791
instances at spawn (4 chunks) and 18,896 at hill (2 chunks).

Reading:

- Frame time on this CPU rasteriser is noise-dominated (the VM is shared;
  load average 2-3 during the runs). Spawn: before 1634 ms, after 893 / 1084 ms
  (-45% / -34%). Hill: before 878 ms, after 1056 / 1207 ms (+20% / +37%). No
  frame-time claim either way.
- Draw calls rise by 159 at spawn and 41 at hill: the 5-7 grass child nodes
  per chunk add 3-5 draw calls per grass chunk (before: 1).
- Primitives fall at spawn (3.69M -> 2.64-2.86M) and at hill vary
  (2.74M before, 3.11M / 2.67M after): the control's 37.8k small clumps at
  spawn outweigh the after carpet's 13.7k two-layer clumps in instance
  overhead; the run-to-run hill spread is not matched.
- Video memory is flat to slightly lower (144.61 -> 143.19 MB spawn, 146.02 ->
  145.77 MB hill); memory flat. No new textures.

## 6. Tests and gates

Run on the final merged tree (branch + `cairn` `96e6762f` + `1d344753`), Godot 4.7.2.

- import (`--headless --import`): exit 0, 0 errors.
- smoke set: 25 passed, 0 failed (147 s).
- `test_grass_carpet_t143` (new, 61 checks): 61 passed, 0 failed. Locks the
  tier profiles, splat gate, species, falloff, sparse-layer rolls, shader
  tokens (zero samplers, TIME, one wind, flat variant), meshes, builders, and
  streaming (legacy stub path, real-provider splat gate + radius, waterline
  reed line, split-derive determinism; spawn chunk 4,759 clumps; lake chunk
  209 reeds, 27/27 on the waterline).
- `test_prop_module_split` 25/0 (const re-export fixed this round),
  `test_foliage_look` 36/0, `test_grass_carpet_settles` all pass,
  `test_grass_night` 13/0, `test_quality_tier` all pass,
  `probe_scatter_ground_law` PASS, `probe_spawn_dressing` PASS,
  `test_prop_flora_round10` 22/0, `test_world_look_t139` 64/0,
  `test_terrain_splat_skin` 135 checks all green.
- `--lint-sets`: OK (829 names declared, 882 runnable tests on disk, 53
  pinned).
- `scripts/check_docs_links.py`: OK (379 files).
- `scripts/task_ids.py check`: OK (108 rows, max T143).
- `npm run check:data`: OK (web mirror current, 58 categories; leaf manifest
  ok, 104 manifest leaves, 104 declared, 104 graph orphans). `npm run
  sync:data` ran and only rewrote `lastSyncedAt`; that file change was
  reverted. No new config leaf.
- `npm run test:codex-graph`: 14 pass, 0 fail. `npm run verify:codex`: 18
  passed, 0 failed. `tsc --noEmit`: exit 0.
- tresridge 1.2.0 (npx): lint 58 families, 1,449 records, 3,608 edges, 0
  violations, 0 warnings; graph `--against game/data/relations.json`: 0 added,
  0 removed, 0 changed, 1 not inferable (achievements.required_achievements,
  pre-existing).
- web export (`Web Default`, pack to `web/game.pck`, hash in
  `web/game.pck.hash`): exit 0, 0 errors; new pack 36,368,652 bytes (+66,412
  bytes, +0.18% over T139), new hash
  `3fe150f31e58f3d7c957f95a40573aecc2816f68598ae8a79e22fda5df545ac6` (was
  `7ad106d6d0d81b1a9916d86cfdbf33c765346c80e2da149051def7b20428a96a`). An
  export on the `96e6762f`-merged tree before PR #450 landed was 36,365,452
  bytes / `e404cf45...`; PR #450 changes `network_manager.gd` only.

The frame probe was a temporary `--script` SceneTree driver on the real globe
(not shipped): it boots with `globe_boot.boot(self, 20000.0)`, drives the
player with `AgentDriver.act("go_to", ...)`, sets `SignService.set_clock_override`
to noon/dusk/night, advances the grass derive while the renderer is paused
until the stream settles, reads `_chunk_nodes` for the instance count and
`PerfReceipt.block()` plus a 4-frame wall-clock average for the perf line, and
takes the close-ups with a free `Camera3D` anchored to the player's
physics-snapped feet (dry savanna spot 6.5 km from spawn: `SPAWN_CENTER*R +
(-1185.8, 4540.0, -5041.2)`, chosen flat, gold species, best dry x density;
reed stand: the marsh flat `LAKE + (-29.07, 1077.93, 0.0)` on its reed band,
anchored on the nearest built `GrassReeds` instance).

## 7. Where it falls short of the references

- **Coverage.** At MEDIUM the stop disc holds about 13.7k clumps at spawn
  (0.26 clumps/m2 counting both layers) against 37.8k small clumps on the
  control. Each clump is taller and bushier, but the near ground reads gappier
  than the control and far more open than the reference meadows ("golden tall
  grass over nearly every field"). The dry savanna close-up is thin: the splat
  gate and density weight cut the target on mixed grass/sand ground
  (0.58/0.31), and only 2 of the 4 chunks around the dry spot had finished
  their grass inside the derive wait.
- **Clump look.** One clump is 13 crossed blade cards (26 tris) with a vertex
  colour gradient, no textures and no alpha cards. At 2-4 m the clumps read
  as stylised tufts, not the fine straw-like stalks, drooping seed plumes and
  dense overlapping blades of the references. There is no blade-level LOD
  mesh or distance fade; only the linear density falloff to the stop radius.
- **Seed heads, flowers, red accents.** Small crossed-card shapes scattered on
  per-site rolls (8.5-22% seed heads, 8.5-11% blooms, 0.6-0.8% red). They read
  as specks beyond a few metres; the references have large feathery plumes
  and flowers in drifts and clusters. The red accents in the frames are
  mostly the older hand-placed `detail_garnish.gd` clusters; the new `GrassRed`
  layer is sparse (40 / 39 instances at spawn / hill).
- **Reeds and the waterline.** The grass-splat water table in this world is
  the flooded marsh flat (gap 0.00 m); a drawn water sheet needs 0.35 m of
  clearance and those ponds are sand-floored, which the splat gate refuses.
  So the reeds stand on the reed band of the marsh flat (where `shore_k` = 1
  every grass-splat site is a reed, so the whole flat is reeds, not a reed
  fringe round a lush meadow), and no open water shows at the reed line in
  the close-up. The reference shows reeds standing in water at a rocky shore.
- **Golden fields.** Dry golden savanna is not near spawn; the measured spot
  is 6.5 km away on a hillside. The hill vista after shot is lush green, not
  the golden field of the reference; the gold species only shows in the dry
  close-up.
- **Far view.** Beyond the 130 m stop radius the ground is the bare scanned
  grass texture; there is no distant meadow colour blend, so the carpet ends
  at a soft boundary rather than fading into the terrain colour.
- **Not captured.** No HIGH-tier frame (SSAO/SSIL + the dense tier are proven
  by the law tests only), no LOW-tier frame (flat shader), no web-browser
  frame, no frame of the web export.
- **Known limits left as is.** `PropChunk.cell_point` collapses u+v>1 onto the
  hypotenuse for the ~1.6% face-diagonal triangular cells (pre-existing);
  the 9 x 9 chunk lattice gives about 35-40 m sample spacing away from water,
  so species and dryness patches are coarser than the real ground.
