# T108-SYN-PMQH4 -- perf follow-ups: model/prop grain texture VRAM compression, detail-patch install tick budget, prop_layer split

Task key: `T108-SYN-PMQH4` (`task_ids.py next --lane SYN --offline`; absent
from `origin/cairn` at `a078c869` before the push). Picks up the performance
lane after
[`T107-SYN-HQCQ5`](./T107-SYN-HQCQ5_PERF_R4_R5_R6_R7_ESCORT_HEAD_WEB_PACK.md)
and closes its three open follow-ups in order: the grain textures R4 left
lossless, the heavy detail-patch install tick R5 left, and the `prop_layer.gd`
split R6 left.

## 1. Where this batch started (measured on `cairn` at `a078c869`)

- **Grain textures** (the model/prop surfaces): 8 tiles in
  `game/data/textures/village/` (plaster, roof, stone, wood + their `*_n`
  normals) and the `stone_grain.png` / `stone_grain_n.png` pair the marker
  material reads. All 10 were 256x256 RGBA8, no mipmaps, `.import` untracked
  and lossless: **2.500 MB** (10 x 262,144 B). Builders read them:
  `StarterVillage._make_mat` (plaster / wood / stone / roof materials, used by
  the starter village, the capitol monolith, the harbor lights and the ferry
  vessel) and `MarkerMaterial.build` (stone markers).
- **Detail-patch install**: the async cold rebuild installed the near detail
  patch (24,576 tris / 73,728 non-indexed vertices) in ONE tick. Re-measured
  on this host before the change: detail install ticks **35.2 / 51.5 ms**
  (rebuild A) and **57.0 / 36.9 ms** (superseding rebuild B). A standalone
  install of the derived arrays `_install_mesh("detail", 1, ...)` takes
  19.7-22.2 ms headless, of which `_smooth_terrain_normals` is 17.5-18.2 ms
  (~90 %); the 16,848-tri authored cove patch is 14.6-18.2 ms.
- **`prop_layer.gd`**: 5,391 lines, the prop families/kinds, drift palette,
  tree shape table, cull reach law and detail record law inline beside the
  streaming machinery.

## 2. The batch

| # | Follow-up | Status | Receipt |
|---|---|---|---|
| 1 | Model/prop grain texture VRAM compression | BUILT | 10 `*.png.import` tracked (DXT1/BC1 albedo, RGTC_RG/BC5 normals, mipmaps); texture VRAM **2.500 -> 0.625 MB (-75 %)**; renderer counters `RENDERING_INFO_TEXTURE_MEM_USED` 65.36 -> 63.49 MB, `RENDER_VIDEO_MEM_USED` 84.68 -> 82.81 MB (-1.87 MB); `test_grain_texture_import` 13/0; probe `probe_t108_grain_texture_frames` 8/0 under Xvfb + lavapipe, 3 PNGs viewed (lossless and compressed frames compared) |
| 2 | Detail-patch install on a tick budget | BUILT | resumable smooth-normal pass (`_smooth_begin` / `_smooth_step`) + staged install (`_install_begin` / `_install_step`): detail install ticks **35-57 ms -> 6.5-10.0 ms**; staged output bit-identical to sync; `test_detail_install_budget` 13/0; `test_clipmap_teleport_budget` 13/0 still bit-identical lattice |
| 3 | `prop_layer.gd` split | BUILT | authored prop layout law extracted verbatim into new `game/core/world/prop_layout.gd` (374 lines) with `PropLayer` facade wrappers + const re-exports; no behaviour change; `test_prop_module_split` 19/0 |

## 3. What changed

**1. Grain texture import policy (`game/data/textures/village/*.png.import`,
`game/data/textures/stone_grain*.png.import`, `.gitignore`,
`test_grain_texture_import.gd`, `probe_t108_grain_texture_frames.gd`).**
The 10 model/prop grain tiles get the same policy R4 gave the terrain skin:
`compress/mode=2` (VRAM compressed) + `mipmaps/generate=true`. The opaque
albedo tiles carry `compress/normal_map=0`; the importer picks DXT1 (BC1,
0.5 B/px, same RGB endpoints as BC3 at half the bytes). The five `*_n`
normals carry `compress/normal_map=1` and import as RGTC_RG (BC5, 1 B/px).
The `.gitignore` now re-includes `!game/data/textures/village/*.import` and
`!game/data/textures/*.import` beside the terrain rule, so the policy travels
with the tree. The builders are unchanged: `StarterVillage._make_mat` and
`MarkerMaterial.build` load the same paths and bind the compressed textures
with their mip chain (triplanar anisotropic filter on the village
materials, Godot's default linear-mipmap filter on the marker).

| grain tile | before (RGBA8, no mips) | after | VRAM each |
|---|---|---|---|
| 5 albedo tiles (plaster, roof, stone, wood, stone_grain) | RGBA8 256x256 | DXT1 / BC1, mips | 262,144 -> 43,690 B |
| 5 normal tiles (`*_n`) | RGBA8 256x256 | RGTC_RG / BC5, mips | 262,144 -> 87,381 B |
| **total (10 tiles)** | | | **2.500 -> 0.625 MB (-75 %)** |

Renderer counters in the same probe (same cubes, same camera; only the
import policy differs):

| counter | lossless tree | compressed tree | delta |
|---|---|---|---|
| `RENDERING_INFO_TEXTURE_MEM_USED` | 68,535,808 B (65.36 MB) | 66,571,648 B (63.49 MB) | -1.87 MB |
| `RENDER_VIDEO_MEM_USED` | 84.68 MB | 82.81 MB | -1.87 MB |

`test_grain_texture_import` 13 passed / 0 failed (policy on all 10 files,
tracked rule, loaded formats, real village + marker materials, VRAM budget,
source PNGs still RGBA8 as the negative control). Probe
`probe_t108_grain_texture_frames` 8/0 (3 data checks + 3 frames + crops).

**2. Detail-patch install on a tick budget (`game/scenes/worlds/globe_clipmap.gd`,
`test_detail_install_budget.gd`).** `_smooth_terrain_normals` is now a
resumable state machine: `_smooth_begin(arrays)` seeds the state and
`_smooth_step(state, deadline_us)` advances it in chunks (key table 1024,
triangle accumulation 256, output 1024) against a microsecond deadline.
`_smooth_terrain_normals(arrays)` runs the SAME two functions to completion,
so the sync path and the staged path produce identical normals bit for bit.
The install is split the same way: `_install_begin(kind, level, arrays,
water)` + `_install_step(state, deadline_us)` run the smooth pass and then
`_apply_mesh(...)` (pack custom channel, `add_surface_from_arrays`, assign the
node). `_install_mesh` is the synchronous wrapper (`_smooth_terrain_normals`
+ `_apply_mesh`), used by `build_all` and the cap/ring commits.

- Cold rebuild (`_advance_cold_build`): a ready DETAIL job starts its install
  and `_install_step` advances it inside the tick budget; when the step
  returns false the loop breaks and resumes next tick. The job is counted
  installed (`_cold_next_install += 1`, reported in `loaded`) only when the
  mesh actually lands. Cap and ring installs stay one-shot (their measured
  ticks are 5-14 ms).
- Incremental re-centre (`_advance_build` / `_step_detail`): a finished detail
  patch stores `job["install"] = _install_begin("detail", ...)` instead of
  installing inline; `_advance_build` drains a pending `job["install"]`
  before popping the job and appends `"detail"` to `loaded` when it lands.

| measure | before | after |
|---|---|---|
| detail install ticks in the cold rebuild (rebuild A) | 35.2 / 51.5 ms | 6.5 / 9.9 ms |
| detail install ticks in the superseding rebuild (B) | 57.0 / 36.9 ms | 10.0 / 7.8 ms |
| cold rebuild (A) tick ms p50 / p99 / max | 0.50 / 48.66 / 260.32 | 2.58 / 33.48 / 170.48 |
| rebuild A wall / frames | 4,767 ms / 266 frames | 4,114 ms / 239 frames |
| staged smooth pass at a 1 ms budget (test) | one 17.5-18.2 ms pass | 20 steps, step p50 1.09 ms / max 1.30 ms |
| staged install at a 1 ms budget (test) | one 19.7-22.2 ms install | 20 steps, step p50 1.09 ms / max 3.71 ms |
| lattice at the new centre | bit-identical to `build_all()` | still bit-identical (8 meshes, `test_clipmap_teleport_budget` 13/0) |

`test_detail_install_budget` 13/0: D1 staged smooth == sync normals (exact,
24,576 normals), D2 staged install == sync mesh (vertices + normals), D3
source pins, D4 a real 1,300 m teleport cold rebuild observes a partial
`install` state, installs both detail patches, ticks 9.44 / 9.82 ms, max
rebuild tick 140.59 ms. The rebuild wall/frames numbers move run to run with
host load; the install ticks are the measured change.

**3. `prop_layer.gd` split (`game/core/world/prop_layout.gd` new,
`game/core/world/prop_layer.gd`, `test_prop_module_split.gd`).** The authored
prop layout law moved verbatim out of `prop_layer.gd` (5,391 -> 5,130 lines)
into `prop_layout.gd` (374 lines, the R6 pattern after `terrain_layout.gd`):

- the family constants (`FAMILY_TREE/ROCK/BOULDER/DETAIL/DEEP`) and the 23
  detail kinds (`KIND_TUFT` .. `KIND_PINESAPLING`);
- the round-14/15 drift tables (`LICHEN/WILDFLOWER/DRYGRASS/BROADLEAF/
  PINESAPLING_DRIFT_KM2`) and the pure drift palette functions
  (`_drift_kinds`, `_drift_kind_for`, `_drift_total_km2`,
  `_drift_density_km2`, `_pick_drift_kind`);
- the `TREE_SHAPE` table and its crown helpers (`_tree_lobes`, `_tree_max_dy`,
  `_tree_variant`, `_tree_variant_lobes`, `_tree_lobe_color`,
  `_tree_lobe_vertex_color`, `_tree_base_color`);
- the draw-call cull law (`DETAIL_CULL_M`, `STONE_CULL_M`, `TREE_CULL_M`,
  `DEEP_CULL_M`, `CULL_END_MARGIN_M`, `cull_reach_m`);
- `detail_record` (the pure record defaults for the 23 kinds).

`prop_layer.gd` keeps the public facade: `const PropLayout = preload(...)`,
every constant re-exported (`const X = PropLayout.X`) and a thin wrapper for
every moved function (static wrappers for the static law, instance wrappers
for the drift lookups). The module preloads only `terrain_gen.gd` (for the
species and biome ids) and never reads `prop_layer.gd`. `test_prop_module_split`
19/0 pins: module present and distinct, all 14 functions exposed and defined,
const re-exports (families, kinds 0..22, drift/cull constants, `TREE_SHAPE`
table), facade == module exactly across 7 species x lobes / variants 0..4 /
base and lobe colours, the cull reach for families -1..99, the drift palette
over biome codes 0..19 plus 40 seeded picks each, `detail_record` for all 23
kinds and overrides, pinned values and the facade preload.

## 4. Frames viewed

`probe_t108_grain_texture_frames` rendered five 1 m cubes wearing the real
grain materials (plaster, wood, stone, roof, marker) on a day stage at
1280x720 under Xvfb + Vulkan lavapipe, on the lossless tree and on the
compressed tree with the same camera and materials:

- `labs/reports/T108-SYN-PMQH4-grain.png` (compressed) viewed beside the
  lossless frame from the same probe: the five faces read the same to the eye
  (stucco, planks, blockwork, shingle, carved stone), with no seams and no
  visible blocking.
- `labs/reports/T108-SYN-PMQH4-grain-plaster-crop.png` (4x nearest crop of
  the plaster face) and `labs/reports/T108-SYN-PMQH4-grain-marker-crop.png`
  (4x nearest crop of the marker face) viewed: soft mip-filtered grain, the
  marker's carved groove is intact; no BC1 block edges are readable at 4.2 m.

![grain cubes](T108-SYN-PMQH4-grain.png)
![plaster 4x crop](T108-SYN-PMQH4-grain-plaster-crop.png)
![marker 4x crop](T108-SYN-PMQH4-grain-marker-crop.png)

The crops are taken from a 4.2 m player-eye view, so they show the
anisotropic mip-filtered face rather than raw texels. No detail-patch or
prop-split frame was rendered: those two changes install the same meshes
(bit-identical digests, gated) and move no pixels.

## 5. Checks

- `test_grain_texture_import` 13/0, `test_prop_module_split` 19/0,
  `test_detail_install_budget` 13/0 (new), `test_terrain_module_split` 28/0,
  `test_terrain_texture_import` 24/0, `test_terrain_splat_skin` 0 fail,
  `test_prop_batch` 0 fail, `test_prop_biome_dress` 0 fail,
  `test_prop_ground_agreement` 0 fail, `test_prop_view_cull` 0 fail,
  `test_prop_async_derive` 14/0 (11-test batch, 11 passed / 0 failed).
- `test_chunk_prefetch`, `test_foliage_look`, `test_prop_flora_read`,
  `test_grass_carpet_settles`, `test_grass_night`, `test_marker_night_floor`,
  `test_terrain_tile_stream`, `test_prop_flora_round10`,
  `test_prop_flora_round12` (9-test batch, 9 passed / 0 failed).
- `test_perf_receipt` PASS, `test_clipmap_teleport_budget` 13/0 PASS.
- Probe `probe_t108_grain_texture_frames` 8/0 under Xvfb + lavapipe (lossless
  tree: data checks fail as expected, frames rendered; compressed tree: 8/0).
- Gates: `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`,
  `sh scripts/godot_test_runner.sh --lint-sets` (see TASKS for the pass lines).
- GitHub Actions on the PR head: see the PR checks.

## 6. What was not verified / follow-ups

- No GPU fps or GPU VRAM number: the grain frames ran under software Vulkan
  (lavapipe). The renderer counters are engine-side counters, not a GPU
  tool's reading.
- The grain textures have no alpha use (opaque RGBA source), so the importer
  chose DXT1 (BC1) rather than the terrain's DXT5 (BC3); the RGB quality is
  the same and the bytes are half. A future grain tile that needs alpha
  will get DXT5 automatically from the same `compress/mode=2` policy.
- The UI icons, class portraits and map textures stay lossless: they are 2D
  UI art, not 3D surfaces, and are outside R4's scope.
- Detail-patch install: cap and ring installs stay one-shot (measured 5-14 ms
  ticks in the same rebuild); the rebuild still has occasional heavier ticks
  from host scheduling and the ring install (rebuild A max 170 ms, p99
  33 ms in this run; the gate bound is 250 ms). A ring install budget is a
  possible next step.
- `prop_layer.gd` is still ~5.1k lines: the streaming/merge part and the
  builders were not split (only the authored layout law was extracted).
- The web pack (`web/game.pck`) was not re-exported for this branch; the
  grain textures' `.import` files do travel to the native and web builds on
  the next export.
