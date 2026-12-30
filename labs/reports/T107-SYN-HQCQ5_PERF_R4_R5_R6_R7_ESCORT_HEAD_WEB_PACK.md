# T107-SYN-HQCQ5 -- optimization night R4-R7: terrain VRAM compression, WorkerThreadPool prop/clipmap derives, terrain layout split, runner warm-import skip, escort head 14x7, fresh web preview pack

Task key: `T107-SYN-HQCQ5` (allocated offline as `T106-SYN-E87AX`; after the
code landed, `origin/cairn` merged PR #400 which took the T106-SYN base as
`T106-SYN-M9F66`, and the task-id check allows one key per `T<number>-<lane>`
base. `task_ids.py next --lane SYN --offline` returned `T107-SYN-HQCQ5`; the
report, PNGs, probe file, comments, `scripts/testsets.conf` pins and this
section were renumbered, as T099 and T105 did before. `T107-SYN-HQCQ5` was
absent from `origin/cairn` at `25df7e34` before the push). Continues the
performance lane after
[`T103-SYN-DEXY5`](./T103-SYN-DEXY5_PERF_PLACEHOLDERS_CYLINDERS_TICKERS_LOOKS.md)
and walks the next four rounds of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md) in order: R4, R5,
R6, R7. Also lands the two small follow-ups T103 left: the escort post head
(`12x6` -> `14x7`) and a fresh web preview pack on port 3003.

## 1. Where this batch started (measured on the pre-R4 tree)

- Terrain skin tiles (7 albedo + 7 normal 512x512, 1 detail normal 256) were
  imported lossless (no `*.import` tracked) and copied into RGBA8
  `Texture2DArray` layers with a runtime mip chain: **19.00 MB** of skin VRAM
  (9.33 + 9.33 + 0.33 MB). Renderer video memory in the renderer probe:
  **104.83 MB**.
- A 1,050 m clipmap teleport ran `build_all()` synchronously inside one
  `update()` tick: **~4,193 ms** in that tick (test `T1` note). The prop
  layer derived chunks and drift synchronously on the main thread: a cold
  spawn-chunk derive measured **285.3 ms** in one call.
- The test runner paid a warm import of **9-10 s** on every multi-test batch
  even when `.godot` was already warm, and CI ran its own
  `godot --import` step after restoring the exact `.godot` cache.

## 2. The batch

| # | Round | Status | Receipt |
|---|---|---|---|
| 1 | R4 -- VRAM and `.import` compression | BUILT | 15 terrain `*.png.import` tracked with VRAM compression + mipmaps; clipmap binds the compressed images directly: skin VRAM **19.00 -> 4.71 MB** (-75 %); renderer video mem **104.83 -> 90.53 MB**; `test_terrain_texture_import` 24/0; probe `probe_t107_terrain_skin_frames` 11/0, 3 PNGs viewed |
| 2 | R5 -- WorkerThreadPool chunk generation | BUILT | prop-layer drift + chunk derives on `WorkerThreadPool` (`gen_worker.gd`); clipmap teleport rebuild async over budgeted ticks: teleport tick **~4,193 ms -> 10.20-38.63 ms**, rebuild 165 frames / 2,896 ms, p99 tick 41.78 ms, lattice bit-identical to `build_all()`; `test_clipmap_teleport_budget` 13/0; prop derive 285.3 ms sync -> pending ticks mean 0.72 ms / max 6.98 ms, `test_prop_async_derive` 14/0 |
| 3 | R6 -- monolith split | BUILT (terrain_gen) | authored world layout anchors extracted from `terrain_gen.gd` into `terrain_layout.gd` (214 lines) with `TerrainGen` facade wrappers and const re-exports; no behaviour change; `test_terrain_module_split` 28/0 |
| 4 | R7 -- CI velocity | BUILT | runner skips its warm import when `game/.godot/syn_import_stamp` covers the tree (2-test batch **12 s -> 5 s**, "warm import: skipped (cache fresh...)"; saves 7-9 s per batch); CI skips its import step on an exact import-cache hit and touches the stamp after its import and after the build-hash edit, so the runner never imports twice. CI cache now carries `game/.godot` plus the untracked `game/**/*.import` and `game/**/*.uid` sidecars (the first CI run of the skip failed 16-23 tests per group without them); shared key bumped to `...-sidecars-v1-...` |
| 5 | Escort post head 14x7 | BUILT | `game/entities/escort_post.gd` head sphere `12x6 -> 14x7` (224 tris; post bill 1,064 tris); `probe_t103_look_frames` 58/0, T103 look frames re-rendered and viewed |
| 6 | Fresh web preview pack on port 3003 | BUILT | `scripts/export_clients.sh --web-only` -> `web/game.pck` 35,713,012 B (sha256 `7f56e6ea...`), served on `0.0.0.0:3003` with COOP/COEP and `game.pck.hash` equal to the pack sha; HTTP checks OK; **booted in the cloud browser from port 3003**: main menu, offline profile, created Akkan attacker `Hero`, `in_world: true` |

## 3. What changed

**R4: terrain skin VRAM compression (`game/data/textures/terrain/*.png.import`,
`.gitignore`, `game/scenes/worlds/globe_clipmap.gd`, `test_terrain_texture_import.gd`,
`probe_t107_terrain_skin_frames.gd`).** The 15 terrain `*.png.import` files are
now tracked (`.gitignore` re-includes `!game/data/textures/terrain/*.import`)
with `compress/mode=2` (VRAM compressed) and `mipmaps/generate=true`: DXT5
(BC3) for the albedo tiles (the alpha carries the height blend), RGTC_RG (BC5)
for the 7 `*_n` layer normals (the shader reads only `.xy`). The clipmap's
`_bind_skin_array` / `_bind_skin_texture` pass a compressed image that already
has its mip chain straight into the `Texture2DArray` / `ImageTexture`; a
lossless tile, a chainless compressed tile or a mixed set still normalise to
RGBA8 exactly as before. The web streaming path (`build_skin_array` from PNG
bytes) is unchanged and still builds an RGBA8 array.

| skin texture | before (RGBA8, runtime mips) | after | VRAM |
|---|---|---|---|
| `tex_layers` (512x512 x7) | RGBA8 | DXT5 / BC3, mips | 9.33 -> 2.33 MB |
| `tex_layers_n` (512x512 x7) | RGBA8 | RGTC_RG / BC5, mips | 9.33 -> 2.33 MB |
| `tex_detail_n` (256x256) | RGBA8 | DXT1 / BC1, mips | 0.33 -> 0.04 MB |
| **skin total** | | | **19.00 -> 4.71 MB (-75 %)** |

Renderer counters after the skin is live (same probe, merged tree):
`RENDERING_INFO_TEXTURE_MEM_USED` 70,852,096 B (**67.57 MB**),
`RENDER_VIDEO_MEM_USED` **90.53 MB** (104.83 MB before R4; the 14.30 MB drop
matches the 19.00 - 4.71 = 14.29 MB skin cut). `test_terrain_texture_import`
24 passed / 0 failed (import policy on all 15 files, git-tracked rule, loaded
formats, real clipmap arrays, 512 contract, web RGBA8 negative control).

**R5: threaded generation (`game/core/world/gen_worker.gd` new,
`game/core/world/prop_layer.gd`, `game/scenes/worlds/globe_clipmap.gd`,
`test_prop_async_derive.gd`, `test_clipmap_teleport_budget.gd`).**
`gen_worker.gd` is a small `WorkerThreadPool` book (max 4 tasks in flight).
The prop layer now derives chunk records and drift on workers and merges the
result on the main thread (node insert stays on the main thread);
`shutdown()` drains the book. The clipmap's cold teleport rebuild is async:
the teleport `update()` detaches a snapshot, submits the mesh jobs to the
worker pool and installs the results in job order over later ticks on a time
budget; a second teleport supersedes the first; `async_shutdown()` waits out
in-flight derives.

| measure | before | after |
|---|---|---|
| clipmap teleport `update()` tick (1,050 m jump) | ~4,193 ms | 10.20 / 17.58 / 38.63 ms (3 ticks) |
| cold rebuild wall / budget | one blocking tick | 165 frames, 2,896 ms; tick p50 2.75 ms, p99 41.78 ms, max 146.77 ms |
| superseding rebuild | -- | 257 frames, 4,305 ms; tick p50 0.05 ms, p99 8.82 ms, max 38.80 ms; stale tasks 0 |
| lattice at the new centre | `build_all()` | bit-identical to `build_all()` (8 meshes compared), also for the superseding case |
| prop chunk derive (spawn chunk) | 285.3 ms synchronous on the main thread | first update (snapshot + submit) 43.5 ms; 14 pending ticks mean 0.72 ms, max 6.98 ms; merge tick 68.95 ms (includes node insert) |
| async chunk records | staged synchronous derive | identical (instances 637, tufts 13, stones 135; drift 621/621) |

`test_clipmap_teleport_budget` 13/0; `test_prop_async_derive` 14/0. Related
suites stay green: `test_clipmap_global_lattice`, `test_clipmap_near_cover`,
`test_terrain_splat_skin`, `test_terrain_determinism`, `test_prop_ground_agreement`,
`test_prop_batch`, `test_chunk_prefetch`, `test_prop_biome_dress`,
`test_prop_flora_read`, `probe_world_perf`, `test_terrain_tile_stream`,
`test_road_surface`, `test_biome_sites`, `test_swamp_biome`,
`test_world_placement`, `test_hydro_sea_gate` (18-test batch, 18 passed).

**R6: terrain_gen monolith split (`game/scenes/worlds/terrain_layout.gd` new,
`game/scenes/worlds/terrain_gen.gd`, `test_terrain_module_split.gd`).** The
authored world-layout anchors (cove axis/bearing, cove shelf/waterline, pier
head, detail anchors, sun-pans direction, capitol/spawn constants) moved out
of the 1.4k-line `terrain_gen.gd` into `terrain_layout.gd`; `TerrainGen`
keeps thin facade wrappers and const re-exports so every caller is unchanged.
`test_terrain_module_split` 28/0 pins the anchor values, the wrapper
resolution and the facade preload. Only `terrain_gen.gd` was split this round;
`prop_layer.gd` is still a single module.

**R7: CI velocity (`scripts/godot_test_runner.sh`,
`.github/workflows/godot-ci.yml`, `.github/workflows/web-ci.yml`).** The
runner records the last warm-import seconds in `game/.godot/syn_import_seconds`
and touches `game/.godot/syn_import_stamp` on a successful import. When the
stamp exists, the class cache exists and no import-relevant file under `game/`
is newer, the runner prints
`warm import: skipped (cache fresh, stamp covers the tree; last warm Ns)` and
skips the import; the final `[runner] wall: Ns` line (new) shows the total.
`godot-ci.yml` gives the import-cache step an `id` (`godot-import-cache`) and
skips `godot --import` on an exact cache-key hit (the key hashes `game/**` +
engine version) and touches the stamp in both cases; `web-ci.yml` touches the
stamp after its own import and again after the build-hash `sed`, so its
full-suite runner skips the duplicate import.

| runner run | warm import | wall |
|---|---|---|
| 2 tests, stamp stale | 7 s | 12 s |
| 2 tests again, stamp fresh | skipped (last warm 7 s) | 5 s |
| 18 terrain/prop tests, stamp stale | 9 s | 91 s |

First CI outings of the skip found two defects, both fixed in this PR:

1. The first push (run 52384963088) was rejected as `Invalid workflow file`:
   the new cache step reused the id `godot-cache`, which the Godot binary
   cache step already owned. The import cache step is now
   `godot-import-cache` (commit `5946075c`).
2. The first real run (run 52385541737, `5946075c`) was red in all four
   groups (16-23 tests each). Every failing test loaded a model, icon or
   audio file, while terrain/data tests passed: on an exact cache hit the
   skipped import never wrote the untracked `.import` / `.uid` sidecars
   that the import creates next to assets (`.gitignore` keeps all but the 15
   terrain `*.import` out of git), so a fresh checkout could not remap them.
   A clean worktree with one import passed the same 20 g4 tests (200/200).
   The import cache now also holds `game/**/*.import` and `game/**/*.uid` in
   both workflows, and the shared key moved to `...-sidecars-v1-...` so a
   complete entry is built (commit `3fa563a5`).
3. The next run (run 52390755308, `3fa563a5`) was green in g1, g3 and g4
   and red in g2 on one test only: `test_perf_receipt` (200 passed, 1
   failed). R5's worker derives let the world load chunks faster, so the
   test's fixed 120-frame seat held more streamed chunks than the T103
   synchronous seat (cairn `25df7e34` at the seat: nodes 3,675 / meshes 926 /
   MultiMesh batches 119 / instances 39,330 / batch tris 352,754; clean-tree
   T107 runs: 3,801-3,821 / 953-958 / 192-203 / 39,944-40,044 /
   392,132-398,620). Section H was re-pinned to the T107 seat with 10-25 %
   headroom (nodes 4,250, meshes 1,080, batches 260, instances 44,000,
   materials 338, batch tris 460,000, static mesh tris 410,000) and names
   both readings; the bill keeps growing past the seat while chunks stream
   (386 batches at +840 frames), so the ceilings bound the seat reading only.
   `test_perf_receipt` 15 passed / 0 failed twice in a row (commit
   `5aeadf39`).
4. Run 52394047732 (`5aeadf39`): Godot Tests g1-g4, Web PCK & Validation,
   Task Keys and Docs Link Gate all green.

**Perf receipt re-pin (`game/tests/test_perf_receipt.gd`, R5 side effect).**
R5's worker derives lift the fixed-seat draw bill (see R7 item 3); section H
ceilings were re-pinned to the T107 readings with 10-25 % headroom. This is
the only test file R5 changed a ceiling in.

**Escort post head (`game/entities/escort_post.gd`).** `Head` sphere
`12x6 -> 14x7` (224 tris; post bill 1,064 tris). The radius, height and
position are unchanged. `probe_t103_look_frames.gd` asserts the new 14x7 and
the 14x7..16x8 range; 58 passed / 0 failed. The three placeholder frames and
crops were re-rendered and viewed.

**Web preview pack (port 3003).** `scripts/export_clients.sh --web-only`
exported `web/game.pck` (35,713,012 B, sha256
`7f56e6eac6a18712f678fb4b7d0d1f49fa28b27f710237988e9962cccbc1e96b`) from this
tree; `web/game.wasm` (38,820,072 B, sha256 `f6090f05...`) is the site's
matching engine build. A static server on `0.0.0.0:3003` serves a copy of
`web/` with the fresh pack, `game.pck.hash` set to the pack sha and COOP/COEP
headers. Verified by HTTP: `index.html` 200 with `Cross-Origin-Opener-Policy:
same-origin` / `Cross-Origin-Embedder-Policy: require-corp`, `game.pck` 200
`Content-Length: 35713012` `application/octet-stream` (no `Content-Encoding`),
`game.pck.hash` equals the served pack sha, `game.wasm` 200
`application/wasm` `Content-Length: 38820072`. The tracked `web/game.pck.hash`
is unchanged (CI refreshes it on push).

The pack was also booted in the Freebuff cloud browser through the chat's
preview hostname: `crossOriginIsolated: true`, `window.SynmergiaAgent`
present, the main menu painted (screenshot kept in the scratch
`artifacts/preview_3003_boot.png`); from the in-page agent wire: Login ->
"Continue offline" -> Lobby -> "Create New" -> Akkan attacker -> `in_world:
true`, player `Hero` (`offline_262034`, level 1, health 100/100) with the
HUD, minimap and hotbar up (`artifacts/preview_3003_world.png`). The server
and the screenshots live in scratch paths (`/tmp/web3003`, `artifacts/`),
not in git.

## 4. Checks run on the merged tree (`45e3d43a` + the renumber edits)

- `test_terrain_texture_import` 24/0, `test_terrain_module_split` 28/0,
  `test_export_texture_quality` OK (3 presets; still excludes nothing under
  terrain), `test_clipmap_teleport_budget` 13/0, `test_prop_async_derive` 14/0.
- 18-test runner batch (clipmap, terrain, prop, road, biome, hydro): 18 passed
  / 0 failed.
- `probe_t107_terrain_skin_frames` 11/0 under Xvfb + Vulkan lavapipe
  (1280x720): real 20 km clipmap cold `build_all()` 2,180 ms, skin 4.71 MB,
  renderer counters above.
- `probe_t103_look_frames` 58/0 under Xvfb + Vulkan lavapipe (1280x720).
- `test_perf_receipt` 15/0 twice in a row after the H re-pin.
- `task_ids.py check`, `check_docs_links.py`, `godot_test_runner.sh
  --lint-sets`: see the TASKS section for the pass line.
- Clean-worktree full g4 group (200 tests, same runner, one import): 200
  passed / 0 failed in 369 s; `test_perf_receipt` on cairn `25df7e34` at the
  same seat: 15/0 (the pre-R5 bill).
- GitHub Actions on `5aeadf39` (run 52394047732): Godot Tests g1-g4 success,
  Web PCK & Validation CI success, Task Keys success, Docs Link Gate
  success. Run 52390755308 (`3fa563a5`) was g1/g3/g4 green and g2 red on
  `test_perf_receipt` only; run 52385541737 (`5946075c`) was red in all
  groups (untracked `.import`/`.uid` sidecars, fixed in `3fa563a5`).

## 5. Frames viewed (fresh renders on the merged tree)

- `labs/reports/T107-SYN-HQCQ5-terrain-wide.png` -- eye over the spawn plaza
  on the real 20 km clipmap: blue sky, green grass, brown trail, sun glitter
  at the left, distant hills; the terrain skin reads clean.
- `labs/reports/T107-SYN-HQCQ5-terrain-close.png` -- close ground view: the
  trail edge, grass and stones keep their texture detail.
- `labs/reports/T107-SYN-HQCQ5-terrain-close-crop.png` -- 4x nearest crop of
  the trail/grass border: the blocks are the 4x magnification; the gradient
  is smooth, no visible BC3 block seams or banding.
- `labs/reports/T103-SYN-DEXY5-placeholders.png` and
  `-placeholders-crop.png` (3x nearest) -- guard capsule, escort post with
  the 14x7 head (reads round at 3x), way-token ring, flat-shaded fallback
  balls; the re-rendered frames match the T103 look.

![terrain wide](T107-SYN-HQCQ5-terrain-wide.png)
![terrain close](T107-SYN-HQCQ5-terrain-close.png)
![terrain close 4x crop](T107-SYN-HQCQ5-terrain-close-crop.png)

## 6. What was not verified / follow-ups

- Web preview: HTTP serving and the cloud-browser boot of the fresh pack
  were verified; the serve dir and server live in `/tmp` (scratch) and do
  not survive a runner restart.
- `web/game.pck.hash` (tracked) still points at the previous content hash;
  CI's own pack job refreshes it.
- R7's CI skip path needed the import cache to carry the untracked
  `.import`/`.uid` sidecars (see R7 above). The exact-hit run with the
  `sidecars-v1` cache is the docs commit that follows `5aeadf39`; its result
  is reported in the PR and the final summary.
- R4 covered the terrain skin tiles only; model and prop textures still
  import lossless.
- R5: the cold teleport rebuild still has a few heavier install ticks (the
  24,576-tri detail patch lands in a 51.8 ms tick in rebuild A, max 146.77 ms
  over the whole rebuild); a tighter budget for detail-patch install is a
  follow-up.
- R6: `prop_layer.gd` was not split (only `terrain_gen.gd`); its middle part
  is a candidate for the next quality round.
- No GPU fps number: the frames ran under software Vulkan (lavapipe) and are
  a pixel receipt, not a timing receipt.
