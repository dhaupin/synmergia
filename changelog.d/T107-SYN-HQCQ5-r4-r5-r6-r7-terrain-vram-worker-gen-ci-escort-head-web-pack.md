### Added

- **Terrain VRAM compression policy (R4).** The 15 terrain skin
  `*.png.import` files are tracked (`.gitignore` re-includes
  `!game/data/textures/terrain/*.import`) with `compress/mode=2` and
  generated mipmaps: DXT5 for albedo, RGTC_RG for the layer normals, DXT1
  for the detail normal. `test_terrain_texture_import` (24 checks) gates the
  policy, the tracked rule, the loaded formats, the real clipmap arrays, the
  512 contract and the web RGBA8 path. `probe_t107_terrain_skin_frames`
  renders the skin and reports the VRAM receipt.
- **Worker-thread generation book (R5).** New `game/core/world/gen_worker.gd`
  (`WorkerThreadPool` book, max 4 in flight).
- **Tests for R5/R6/R7:** `test_prop_async_derive` (14 checks),
  `test_clipmap_teleport_budget` (13 checks), `test_terrain_module_split`
  (28 checks); all pinned in `scripts/testsets.conf`.

### Changed

- **Terrain skin VRAM (`globe_clipmap.gd`).** The clipmap binds a compressed
  terrain image that already has its mip chain straight into the
  `Texture2DArray` / `ImageTexture` instead of decompressing to RGBA8: skin
  VRAM 19.00 -> 4.71 MB (-75 %), renderer video memory 104.83 -> 90.53 MB in
  the render probe. Lossless, chainless or mixed sets still normalise to
  RGBA8.
- **Prop layer and clipmap teleport rebuild off the main thread
  (`prop_layer.gd`, `globe_clipmap.gd`).** Prop chunk derives and drift run
  on `WorkerThreadPool` and merge on the main thread; the clipmap cold
  teleport rebuild is async over budgeted ticks (teleport tick ~4,193 ms ->
  10.20-38.63 ms; rebuild 165 frames / 2,896 ms, tick p99 41.78 ms; lattice
  bit-identical to the synchronous `build_all()`). A superseding teleport
  drops the stale rebuild.
- **Terrain layout module (`terrain_layout.gd`, `terrain_gen.gd`).** Authored
  world-layout anchors moved into `terrain_layout.gd` with `TerrainGen`
  facade wrappers and const re-exports; no behaviour change.
- **Runner warm-import skip (`scripts/godot_test_runner.sh`, CI workflows).**
  The runner skips its warm import when `game/.godot/syn_import_stamp` covers
  the tree (2-test batch 12 s -> 5 s), prints the saved seconds and a final
  `[runner] wall: Ns`. `godot-ci.yml` skips `godot --import` on an exact
  import-cache hit (step id `godot-import-cache`); both workflows touch the
  stamp after their import so the runner never imports twice. The import
  cache now carries `game/.godot` plus the untracked `game/**/*.import` and
  `game/**/*.uid` sidecars (an exact hit without them left model, icon and
  audio tests red), and the shared key moved to `...-sidecars-v1-...`.
- **Perf receipt ceilings (`game/tests/test_perf_receipt.gd`).** R5's faster
  chunk streaming puts more chunks in the fixed 120-frame seat (nodes 3,801-3,821,
  meshes 953-958, MultiMesh batches 192-203, instances 39,944-40,044, batch
  tris 392,132-398,620 vs cairn 3,675 / 926 / 119 / 39,330 / 352,754). Section
  H re-pinned: nodes <= 4,250, meshes <= 1,080, batches <= 260, instances <=
  44,000, materials <= 338, batch tris <= 460,000, static mesh tris <=
  410,000.
- **Escort post head 14x7 (`game/entities/escort_post.gd`).** Head sphere
  `12x6 -> 14x7` (224 tris; post bill 1,064 tris); T103 look frames
  re-rendered.

### Fixed

- **Web preview on port 3003** now serves a pack exported from this tree
  (`web/game.pck` 35,713,012 B, sha256 `7f56e6ea...`) with COOP/COEP headers
  and a matching `game.pck.hash`; the pack booted in the cloud browser from
  port 3003 into the world (`in_world: true`, player `Hero`).

### Notes

- Report: `labs/reports/T107-SYN-HQCQ5_PERF_R4_R5_R6_R7_ESCORT_HEAD_WEB_PACK.md`.
- The tracked `web/game.pck.hash` is unchanged (CI refreshes it on push).
