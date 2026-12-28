### Added

- **Grain texture `.import` policy (model/prop surfaces).** The 10 grain
  tiles (4 village albedo + 4 village normals 256x256, plus the
  `stone_grain` albedo/normal pair the marker material reads) now carry the
  R4 terrain policy: `compress/mode=2` + generated mipmaps, DXT1 (BC1) for
  the opaque albedo and RGTC_RG (BC5) for the `*_n` normals. `.gitignore`
  re-includes `!game/data/textures/village/*.import` and
  `!game/data/textures/*.import`. `test_grain_texture_import` (13 checks)
  gates the policy, the tracked rule, the loaded formats, the real
  `StarterVillage` + `MarkerMaterial` materials and the VRAM budget;
  `probe_t108_grain_texture_frames` renders the cubes and reports the VRAM
  counters.
- **Module `game/core/world/prop_layout.gd` (T108 prop_layer split).** The
  authored prop layout law of `prop_layer.gd` moved verbatim into
  `prop_layout.gd`: families and 23 detail kinds, the drift tables and
  palette functions, `TREE_SHAPE` + the `_tree_*` crown helpers, the
  draw-call cull constants + `cull_reach_m`, and `detail_record`.
  `PropLayer` keeps the facade (const re-exports + thin wrappers).
  `test_prop_module_split` (19 checks) gates the facade/module parity.
- **Tests:** `test_grain_texture_import` (13), `test_detail_install_budget`
  (13), `test_prop_module_split` (19); probe
  `probe_t108_grain_texture_frames`; all pinned in `scripts/testsets.conf`.

### Changed

- **Grain texture VRAM.** 10 x 256x256 lossless RGBA8, no mips: 2.500 MB ->
  0.625 MB (-75 %) as DXT1 albedo + RGTC_RG normals with mip chains. Renderer
  counters in the probe: `RENDERING_INFO_TEXTURE_MEM_USED` 65.36 -> 63.49 MB,
  `RENDER_VIDEO_MEM_USED` 84.68 -> 82.81 MB (-1.87 MB).
- **Detail-patch install on a tick budget (`globe_clipmap.gd`).** The smooth
  normal pass is resumable (`_smooth_begin` / `_smooth_step`) and the detail
  install is staged (`_install_begin` / `_install_step` -> `_apply_mesh`);
  `_install_mesh` stays the synchronous wrapper over the same functions, so
  the installed mesh is bit-identical. The cold rebuild and the incremental
  re-centre builder advance a detail install inside the tick budget. Detail
  install ticks in the cold rebuild: 35.2 / 51.5 ms -> 6.5 / 9.9 ms (rebuild
  A), 57.0 / 36.9 ms -> 10.0 / 7.8 ms (superseding rebuild B); the lattice at
  the new centre is still bit-identical to `build_all()`.
- **`prop_layer.gd`** shrinks from 5,391 to 5,130 lines; `prop_layout.gd` is
  374 lines. No behaviour change (facade answers identically to the module).
