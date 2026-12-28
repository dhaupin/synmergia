# T099-SYN-81SST -- dress batch merge, small-primitive segment caps, idle world tickers, and rendered look frames for the T097 looks

Task key: `T099-SYN-81SST` (allocated as `T098-SYN-K40VK`; renumbered after
the `T098-SYN-5N3RF` gameplay lane merged on `cairn` -- the task-id check
allows one key per `T<number>-<lane>` base). Continues
[`T097-SYN-VGPMP`](./T097-SYN-VGPMP_PERF_NEXT8.md) and the open list of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md) (rounds R2-R7) plus the
T097 section 7 look gaps (octahedron wildflower, one-MultiMesh star billboard,
actor `_lod1` variants).

Four workers ran in parallel in the shared tree (dress batch merge, primitive
segments, idle tickers, look-frame probe); the main thread fixed one density
probe leg, tightened the perf ceilings, viewed every rendered frame, ran the
combined test batch, and gated docs/changelog/task ids.

## 1. Where T099 started (HEAD `4623b34a`, headless globe boot 20 km, 3 frames)

```
nodes 3,683  meshes 900  mesh tris 678,229  distinct materials 300
MultiMesh 172 batches / 39,213 instances / 343,938 tris
  PlazaSkirt 30 batches / 130 inst / 3,832 tris (26 duplicate-mesh extras)
  BiomeLandmarkDress 48 / 175 / 8,502 (44 duplicates)
  ShoreTideline 8 / 36 / 1,296 (7 duplicates)
  ClipmapRoot/PropLayerRoot 85 / 38,863 / 330,290 (streamed)
small default primitives (64x32): 15 visible/hidden orbs at 4,224 tris
  (6 lamps, 9 BlessedMark pieces, SunDisc, BodyPlaceholder) + 4 tori at 4,096
tickers: 58 scripts define _process, 42 define _physics_process;
  is_processing() true on 49 nodes at boot (7 arena stones, 5 moon gates,
  waystone, concord stone, ancient door, WeatherEvents, 6 HUD nodes,
  24 actor components, globe_world, sky nodes)
```

## 2. The batch

| # | Win | Status | Receipt |
|---|---|---|---|
| 1 | Static dress MultiMesh batch merge (`DressMerge.batch_multimeshes`) | BUILT | PlazaSkirt 30 -> 4, BiomeLandmarkDress 48 -> 13, ShoreTideline 8 -> 2: 86 -> 19 batches (-67 draws), nodes -48, 341 instances / 13,630 tris preserved |
| 2 | Small orb / ring primitive segment caps | BUILT | 8 sites in 6 files: -79,944 tris; whole-globe mesh tris 678,229 -> 598,297 (-11.8%) |
| 3 | Idle world tickers (`set_process(false)` when nothing to do) | BUILT | active `_process` tickers 49 -> 40 at boot (-9); physics 42 unchanged; wake checks pass |
| 4 | Rendered look frames for wildflower, star billboard, actor `_lod1` | BUILT | `probe_perf_look_frames.gd`: 47 legs OK, 10 PNGs in `labs/reports/`; all viewed |
| 5 | Perf ceilings tightened in `test_perf_receipt.gd` | BUILT | nodes <= 3,900, meshes <= 960, batches <= 140, instances <= 43,000, materials <= 340, batch tris <= 400,000 |

## 3. What changed

**W1: dress batch merge (`game/core/world/dress_merge.gd`,
`game/entities/detail_garnish.gd`, `game/scenes/worlds/globe_world.gd`).**
New `DressMerge.batch_multimeshes(root, min_group = 2)`: scans a dress root
for `MultiMeshInstance3D` leaves (inside wrappers too), groups them by a
strict key (mesh id, material override id or surface material ids,
`use_colors`, cast_shadow, layers, gi_mode, ignore_occlusion_culling,
extra_cull_margin, visibility range begin/end/fade mode), and per group of
two or more builds one `DressBatch<n>` under the root with all instance
transforms re-expressed relative to the root, colours copied, host state
copied and a union `custom_aabb`; the source MMI nodes are freed. Hidden
nodes, non-3D transform formats, `use_custom_data` batches and already
batched nodes are skipped; coloured and uncoloured batches never share a
group. Wrappers keep their names and `dress_kind` / `dress_source` metas
(placement and look laws read them). Receipt
`{before, after, draws_saved, merged_groups, batched, skipped}` goes on the
root meta `dress_batch`; `DetailGarnish.dress` adds `batch_hub` /
`batch_shore` to its receipt. Called right after `fold_leaves` in
`DetailGarnish.dress` (PlazaSkirt, ShoreTideline) and in
`globe_world._dress_biome_landmarks` (BiomeLandmarkDress). Gates O1-O8 in
`test_dress_merge.gd` (merge + receipt, batch nodes/metas/AABB, world
transform + colour parity through non-identity root and wrappers, wrappers
and metas kept, idempotence, coloured-vs-plain and state negatives,
hidden/custom-data/2D skips, receipt counts); `test_prop_batch.gd` B9b pins
both callers; `probe_prop_density.gd` now counts wrappers by the `dress_kind`
meta and geometry anywhere under `dress_root` (the old leg counted MMI
children of wrappers).

**W2: small orb / ring segments (`harbor_lights.gd`, `ferry_vessel.gd`,
`blessed_mark.gd`, `sky_sun.gd`, `village_props.gd`).** Radii, sizes,
positions, materials and APIs unchanged; only segment counts:

| site | before | after | instances | tris removed |
|---|---|---|---|---|
| `harbor_lights._lamp` (PierBeacon, StraitBuoySeaward/Moor, MoorGuide) | 64x32 = 4,224 | 10x5 = 120 | 4 | 16,416 |
| `ferry_vessel` stern lantern (SunderedBarque, PansRunner) | 64x32 = 4,224 | 10x5 = 120 | 2 | 8,208 |
| `blessed_mark` motes | 64x32 = 4,224 | 8x4 = 80 | 8 | 33,152 |
| `blessed_mark` halo | 64x32 = 4,224 | 10x5 = 120 | 1 | 4,104 |
| `sky_sun` SunDisc (r=14) | 64x32 = 4,224 | 24x12 = 624 | 1 | 3,600 |
| `village_props` torus rings/collars (SigilBand, PillarCollar, ankh ring x2) | 64x32 = 4,096 | 24x10 = 480 | 4 | 14,464 |
| **total** | | | **20** | **79,944** |

`capitol_monolith.gd`, `pans_monolith.gd`, `starter_village.gd` and
`enemy.gd` already set segments on every sphere/torus/capsule site; no edit
there. Left in the bill (not in the owned files or a later class):
`GlobePlayer/BodyPlaceholder` sphere 64x32 (4,224) and the 4 guard
`BodyPlaceholder` capsules (3,456 each) from `agent_body_service.gd`;
`DungeonPortal` torus 64x32 (4,096) from `globe_world.gd:1607`; bare
`CylinderMesh.new()` 64x4 (768 tris) on about 28 placed props in the owned
files (~21,500 tris) -- clean follow-up.

**W3: idle world tickers (`waystone.gd`, `concord_stone.gd`,
`ancient_door.gd`, `moon_gate.gd`, `arena_gateway.gd`,
`weather_event_service.gd`).** Each pulse entity keeps its old body as a
`_tick(delta)` and adds a range gate: when its squared distance to the
active camera (else `PlayerManager.local_player`) is over 120 m it stamps
its last state and calls `set_process(false)`; a 0.5 s scene-tree timer poll
(no node added) wakes it when the viewer comes back. No viewer in reach
(headless harness) keeps it awake. `arena_gateway` re-stamps once if the
stone moved >= `RESTAMP_M` before sleeping. `weather_event_service` starts
asleep once its `CosmicService.spark` hook is connected, wakes in
`_open_window`, and sleeps in `_close_expired_aurora_windows` when the last
window closes. UI panels (LoadingUI, ShopUI, TooltipManager, SplashBanner,
CombatLog, DialogUI, SkyTotem, FollowManager) were already `set_process(false)`
at init; no UI edits. Boot slice: arena_gateway 7 -> 1, moon_gate 4 -> 2,
weather_event_service 1 -> 0; waystone, concord_stone and ancient_door stay
awake near the spawn camera. Wake probe: far -> asleep, camera near ->
awake, far again -> asleep, `queue_free` with a pending poll exits clean.
Caveat: an entity asleep beyond 120 m holds its last halo energy and its
night floor / LOD pick until the viewer is back in range (~0.5 s poll).

**W4: look frames (`game/tests/probe_perf_look_frames.gd`).** New probe,
pinned in `scripts/testsets.conf` `[untriaged]` beside `probe_model_lod_frames`.
Headless run prints a note and exits 0; with a renderer it asserts each look
and saves PNGs into `SYN_LOOK_FRAMES_DIR`. Ran under Xvfb 1280x720 +
Vulkan lavapipe (Forward+, llvmpipe LLVM 20.1.2): the staged `/tmp/t096gl/root`
plus a staged `/tmp/lookgl` (libxkbcommon0, libxkbcommon-x11-0, and a shim
`/usr/bin` with `xkbcomp` inside `unshare -rm` because Xvfb hard-codes that
path). 47 legs passed, 0 failed. Probe assertions: wildflower bloom 8 tris,
stem 6 tris (18 verts, 0 cap normals), bloom AABB (2,2,2) = unit sphere
bounds, stem keeps the cylinder band, real `FoliageWindShader` material
(`cull_disabled`); stars: one `MultiMeshInstance3D` named `Stars`, zero
`MeshInstance3D` children, 12 instances, 7 visible, `BILLBOARD_ENABLED`,
unshaded + emissive, shadow off, QuadMesh 1.2 x 1.2; actors: both GLBs load,
tris drop, print tri counts + switch distance.

**W5: perf ceilings (`game/tests/test_perf_receipt.gd`).** Section H
ceiling constants re-pinned to the T099 seat:

| ceiling | T097 | T099 | measured at the T099 seat |
|---|---|---|---|
| nodes | 4,100 | 3,900 | 3,634 |
| meshes | 1,000 | 960 | 903 |
| MultiMesh batches | 230 | 140 | 116 (108-116 across boots) |
| MultiMesh instances | 44,000 | 43,000 | 39,311 |
| distinct materials | 350 | 340 | 300-313 |
| batched triangles | 480,000 | 400,000 | 349,892 |

T097 canonical receipt at the same seat: nodes=3,695 meshes=901
multimeshes=180 instances=39,286 materials=313 batch tris=348,356. T099
receipt: nodes=3,634 meshes=903 multimeshes=116 instances=39,311
materials=313 batch tris=349,892 (the +1,536 batch tris and +2 meshes are
streamed-chunk / actor-LOD variance between boots; the merge itself keeps
every triangle).

## 4. Re-measured: headless globe boot A/B (same probe, 3 frames)

| metric | T097 end `4623b34a` | T099 after | delta |
|---|---|---|---|
| nodes | 3,683 | 3,621 | -62 (dress merge -48: 67 tiny MMI nodes out, 19 DressBatch nodes in; rest boot chunk variance) |
| meshes | 900 | 901 | +1 |
| mesh triangles | 678,229 | 598,297 | -79,932 (-11.8%) |
| distinct materials | 300 | 300 | 0 |
| MultiMesh batches | 172 | 108 | -64 (dress 86 -> 19 = -67; clipmap 85 -> 88 = +3 streamed) |
| MultiMesh instances | 39,213 | 39,233 | +20 (clipmap stream; dress 341 unchanged) |
| MultiMesh triangles | 343,938 | 345,348 | +1,410 (clipmap stream; dress 13,630 unchanged) |
| PlazaSkirt batches | 30 | 4 | -26 |
| BiomeLandmarkDress batches | 48 | 13 | -35 |
| ShoreTideline batches | 8 | 2 | -6 |
| active `_process` tickers (boot) | 49 | 40 | -9 |
| `_physics_process` tickers (boot) | 42 | 42 | 0 |
| lights total / distance-fade | 16 / 12 | 16 / 12 | 0 |
| lights visible in tree | 14 | 10 | sky clock only: the probe ran at sky hour 20.0 (dusk) before and 7.9 (morning) after; sky epoch = unix/7200, the 4 harbor lamps follow the night law |

Remaining 40 active tickers at boot: 24 actor components (health 9, combat 8,
aggro 7), globe_world, blessed_mark, sky_moon, sky_sign_renderer, sky_sun,
3 near world entities (waystone, concord stone, ancient door), 1 arena
stone, 2 moon gates, 5 HUD nodes (hud_layer, hud_integrator, splash banner,
compass, minimap -- they feed the prompt/roster/pins/minimap each frame
while visible).

## 5. Look check: rendered frames (all viewed)

The images sit in `labs/reports/` beside this report.

**Wildflower (T097 8-tri bloom + 6-tri stem), real
`PropLayer._batch_wildflower_details` output** (5 patches, 35 blooms + stems,
real foliage material, per-instance colours):

- [`T099-SYN-81SST-wildflower.png`](./T099-SYN-81SST-wildflower.png) (1280x720):
  35 bloated octahedron heads in yellow, pink, white and violet on thin green
  stalks across a grass plane, with drop shadows. The heads read as faceted
  diamonds, the stalks reach the ground; no holes, no dark backfaces, no
  missing heads.
- [`T099-SYN-81SST-wildflower-crop.png`](./T099-SYN-81SST-wildflower-crop.png)
  (496x880, 4x nearest crop on one head + stem): flat-shaded yellow facets of
  the octahedron read clearly; the 3-sided stalk shows a light and a dark
  face band per side and tapers to the ground. Verdict: pass. The 8-tri bloom
  reads as a faceted flower head at close range and as a normal wildflower
  clump at play distance.

**Star billboard (T097 one-MultiMesh constellation), real
`sky_sign_renderer.gd` at prototype scale** (`planet_radius` 100 -> sky
scale 1.0: 46 m up, 30 m back, 1.2 m quads, 7 of 12 revealed; probe laid out
the pattern with the renderer's own `_star_position` and material):

- [`T099-SYN-81SST-stars.png`](./T099-SYN-81SST-stars.png) (1280x720): near-black
  navy sky, 7 pale-blue square quads (18-30 px) in a compact scatter around
  frame centre.
- [`T099-SYN-81SST-stars-side.png`](./T099-SYN-81SST-stars-side.png): camera
  slid 24 m sideways without re-aiming (45 degrees off-axis); the same 7
  quads all read as upright, axis-aligned squares in the left third -- no
  edge-on slivers, no skew. Verdict: pass, the billboard law holds under
  camera motion. Caveat: the frame is the probe's revealed layout at
  prototype scale, not the shipped sky's final composition.

**Actor `_lod1` variants (T097 50 chains): raw GLB scenes, materials from the
GLB, `idle` clip posed at 0.2 s, base left / lod1 right; 4x crop strip of
the switch-distance frame plus a 6 m close pair** (a close-up, not the
switch distance):

- `npc_merchant_general` (switch distance 22 m, 908 -> 444 tris, -51.1%):
  [`..._switch.png`](./T099-SYN-81SST-actor_npc_merchant_general_switch.png)
  (two ~40 px merchants on grass with shadows; at 1:1 they read the same),
  [`..._ab.png`](./T099-SYN-81SST-actor_npc_merchant_general_ab.png)
  (base shows a wide hat brim and a diagonal strap; lod1 loses the brim
  -- reads as a flat cap -- and keeps the hat crown, beige vest, white
  apron, satchel, trousers, boots, arms and colours),
  [`..._close.png`](./T099-SYN-81SST-actor_npc_merchant_general_close.png)
  (both ~180 px; same proportions, pose and palette; only the brim and
  strap detail differ).
- `enemy_bandit` (switch distance 21 m, 520 -> 308 tris, -40.8%):
  [`..._switch.png`](./T099-SYN-81SST-actor_enemy_bandit_switch.png)
  (two ~40 px bandits, brown tunic, helmet, weapon at the right side,
  shadows),
  [`..._ab.png`](./T099-SYN-81SST-actor_enemy_bandit_ab.png)
  (base has a dark visor band and helmet rim; lod1's helmet is rounder and
  the face reads lighter, the weapon is thinner; body, tunic, arms, legs
  and stance match),
  [`..._close.png`](./T099-SYN-81SST-actor_enemy_bandit_close.png)
  (both ~180 px; same stance and colours, no missing parts or black
  shards).
- Verdict: pass at the switch distance (1:1 bodies read the same); at 4x
  magnification the known losses are the merchant's hat brim and strap and
  the bandit's visor band. No broken silhouettes, no missing limbs.

## 6. Freebuff cloud preview (T099 pack on port 3003)

The chat preview host now serves the T099 export: `game.pck` 31,251,644 B
(T097: 31,241,324 B, +10,320 B), sha256 `239f0fbb3a6c...`; `game.wasm`
38,820,072 B unchanged. The T097 pack was measured first in the same
session (page opened at 1024x693 -> MEDIUM band, same journey through the
in-page agent hooks: Start playing -> Continue offline -> Create New ->
Choose Human -> Play Warrior -> Enter World): settled samples 18 s apart:
726 draws / 2,466,917 primitives / 4,419 -> 4,454 nodes / 33,000 -> 34,673
objects / 88.46 MB video memory (matches the T097 round's 723 / 2,466,197).

After the swap to the T099 pack, a fresh page opened at 1024x693
(`window.innerWidth/Height` verified 1024x693 before load and at ready;
709,632 px -> MEDIUM band) completed the same journey: `in_world` true at
frame 274, the world renders under the software renderer (fps read 1, no
fps claim). The preview harness resets page viewports to 1024x768 between
browser-tool calls, and on this page the streamed chunks kept landing past
the sampling window (objects climbed from 24,576 to 39,721 across ~4 min),
so the in-page draw/primitives bill did not settle to a like-for-like pair
with the T097 sample (last two identical samples at 1024x768: 786 draws /
2,561,363 primitives / 4,370 nodes / 33,890 objects / 96.69 MB video
memory; later samples at the wider 1024x693 viewport still rose). No
preview delta is claimed for T099: the canonical numbers are the headless
bill and `test_perf_receipt` in section 4.

## 7. Verification

- One runner batch of 115 tests (the 98-name T097 batch plus 17 tests for the
  T099-touched areas): 112 passed on the first pass. The 3 red lines are the
  known stale-log permission artifacts (`test_housing_mount_pass12`,
  `test_housing_plot`, `test_model_lod`: `/tmp/syn_test_*.log` owned by
  another uid, the runner cannot overwrite them); direct runs pass:
  `test_housing_plot` 50/50, `test_housing_mount_pass12` 20 passed / 0
  failed, `test_model_lod` 401 passed / 0 failed.
- `test_perf_receipt` with the T099 ceilings: 14 passed, 0 failed.
- `test_dress_merge` (O1-O8 added) and `test_prop_batch` pass;
  `probe_prop_density` 7 passed, 0 failed after the wrapper-count fix.
- `probe_perf_look_frames`: 47 passed, 0 failed under Xvfb + Vulkan lavapipe.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK (835 runnable tests, 38
  pinned).
- Gates: `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`.
- Merged `origin/cairn` (`a497ce49`, the T098-SYN-5N3RF gameplay lane) before
  pushing; only `labs/TASKS.md` conflicted (both appended sections kept).
  Merged-tree runner batch of 13 tests: 13 passed, 0 failed (`test_dress_merge`,
  `test_prop_batch`, `probe_prop_density`, `test_village_look`,
  `test_village_look_round10`, `test_capitol_pans_look`,
  `test_sundered_ferry_barque`, `test_harbor_vessel_round10`,
  `test_globe_concord_loop`, `test_perf_receipt`, `test_housing_gaps`,
  `test_market_gaps`, `test_quest_errand_bridges`).
- CI on `43801a6e`: first run red only in g3 `test_horde_configs` (g3: 198
  passed, 1 failed; the known flake also seen in T097 -- it failed once
  locally under load and then passed 72/0 twice in a row; no horde or
  projection file is touched by this batch). Re-ran the failed job: g3 green
  on attempt 2. All 9 checks green (g1-g4, plan, links, check, web export,
  Cloudflare Pages).

## 8. Not verified / caveats

- No GPU fps number: the look frames ran under the software Vulkan renderer
  (lavapipe), which is a pixel receipt, not a timing receipt.
- The star frames prove the multi-mesh geometry and the billboard law, not
  the shipped sky constellation's size or composition.
- The actor A/B frames use the GLB's own materials on a plain daylight stage
  with the `idle` clip at 0.2 s, not the in-game skin merge or weather.
- A pulse entity asleep beyond 120 m holds its last halo energy and frozen
  night floor / LOD pick until a viewer is within range again (~0.5 s poll).
- The 24 actor component tickers (`health`, `combat`, `aggro`), the
  `GlobePlayer/BodyPlaceholder` sphere, the 4 guard placeholder capsules,
  the `DungeonPortal` torus and the bare 64x4 `CylinderMesh` props stay in
  the bill; they were outside this batch's file ownership or primitive
  class.
- `lights visible` in the boot probe depends on the sky clock (unix/7200);
  compare `omni_fade` (12) and total lights (16), not the visible count
  across runs at different hours.

## 9. Combined test batch and CI

Runner batch of 115 tests: 112 passed, 3 failed (the three stale-log
artifacts above, all pass on direct runs). Gates after the merge:
`task_ids check` ok (83 rows, max T099), `check_docs_links` ok (309 files),
`--lint-sets` ok.

CI on `43801a6e`: run 1 red in g3 only (`test_horde_configs`: g3 had 198
passed, 1 failed); re-ran the failed job (attempt 2) -> g3 success. Final
rollup: all 9 checks SUCCESS (links, plan, check, Validate & Export Web PCK,
godot g1, g2, g3, g4, Cloudflare Pages).
