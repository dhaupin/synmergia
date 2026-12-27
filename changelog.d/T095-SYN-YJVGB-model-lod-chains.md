### Added

- **LOD chains on the three largest shipped models (T095-SYN-YJVGB, #196).**
  `scripts/gen_model_lod.py` builds `_lod1.glb` variants by vertex
  clustering (`--grid` cells along the longest bounding-box axis; mean
  position per cell, one vertex per normal group: source normals within 30
  degrees share a vertex with its mean normal/tangent and first colour,
  collapsed and duplicate triangles dropped). Shipped variants after the
  rendered look check (grids 64 / 112 / 36) and the normal-group fix:
  `marker_moon_gate_lod1.glb` 4,116 -> 1,904 tris (-53.7%),
  `marker_ancient_door_lod1.glb` 2,652 -> 1,100 (-58.5%),
  `marker_concord_stone_lod1.glb` 1,476 -> 940 (-36.3%); vertices 16,456 ->
  7,219, bytes 974,728 -> 431,344 (-55.7%). Their ModelData records carry
  `lod_asset_paths` and `lod_distances` 55 m / 35 m / 25 m (body ~0.08 rad
  across at the switch).
- **Detail prune in `scripts/gen_model_lod.py`.** `--prune-below M` drops
  welded connected components whose largest bounding-box side is under M
  metres before clustering; `--keep-box` regions exempt components by
  centre. The ancient door runs at `--grid 112 --prune-below 0.22` with two
  keep boxes around the grille panels: 128 of 215 components (1,536 tris:
  vines, moss/lichen, rubble, pillar glyphs, lintel carvings, corner bosses)
  drop, 87 stay (1,100 tris after clustering), including all 44 grille bar
  boxes. Grid 112 alone cut only 112 tris (-4.2%).
- **`MarkerBody` LOD mount (`game/core/world/marker_body.gd`).** A record
  with a chain mounts hidden `ModelRootLOD<n>` roots beside `ModelRoot`
  (same material, seat, layers, scale); `MarkerBody.apply_lod(host)` flips
  visibility with `ModelData.lod_for_distance`; `moon_gate.gd`,
  `ancient_door.gd` and `concord_stone.gd` call it in `_process`. A record
  with no chain mounts nothing.
- **Probe `game/tests/probe_model_lod_switch.gd`** (in the `[data]` set):
  mounts each marker, moves a Camera3D across the declared distance and
  reads the level, visible meshes and visible triangles. Bill: 3 draws /
  8,244 triangles before -> 3 draws / 3,944 triangles after (draws 0,
  triangles -4,300, -52.2%). `test_model_lod` leg 1 separates `_lod<n>.glb`
  variants from base GLBs; leg 7 "shipped chains" checks the switch at each
  declared distance and that `_lod1` has fewer triangles. 92 passed, 0
  failed; probe 42 passed, 0 failed. `test_data_naming_lint` registers
  `lod_asset_paths` entries as model assets (79 passed, 0 failed).
- **Probe `game/tests/probe_model_lod_frames.gd`** (pixel receipt, pinned in
  `[untriaged]` because it needs a renderer): boots the real marker nodes
  through `MarkerBody.mount`, renders 1280x720 frames at d - 0.5 m (level 0)
  and d + 0.5 m (level 1) on Vulkan llvmpipe, plus a same-camera forced-full
  control. The first grids 48 / 36 / 24 looked too coarse (holes on the moon
  gate top, a dark smeared lower grille on the ancient door, a blobby base
  on the concord stone), so the grids were retuned to 64 / 112 / 36 and the
  ancient door's frames retaken after the prune. Final render with the
  normal-group `_lod1` files: same-camera silhouette overlap 0.998 / 1.000 /
  0.996, pixels changed > 8/255 41 / 56 / 32, mean pixel diff over the body
  1.3 / 1.6 / 1.5 per 255, marker-box luma delta +0.2% / +0.5% / 0.0%. 33
  passed, 0 failed. Frames and A/B strips:
  `labs/reports/T095-SYN-YJVGB-{moon_gate,ancient_door,concord_stone}-{inside,beyond,ab}.png`.
- **Live client frames of the ancient door across its 35 m switch.** Real
  client booted at 1280x720 (Vulkan llvmpipe under Xvfb), driven through the
  agent door HTTP API to GlobeWorld; player placed with `go_to` on the
  door's great circle using the invariant planet-space door vector, camera
  distance measured 34.50 m (inside) and 35.50 m (beyond) from the
  `/observe` player block and the camera seat law. Retaken after the
  normal fix: inside is light grey speckled stone with two grille panels and
  the gold bar; beyond has the same silhouette and the same light grey
  facade tone, trim bands, gold bar and the grille dots still readable --
  the same look as the probe beyond frame. Door region inside vs beyond: 322
  of 1,272 px changed > 8/255, mean 7.86/255 (was 562 / 9.37 before the
  normal fix). Files:
  `labs/reports/T095-SYN-YJVGB-live_client-ancient_door-{inside,beyond,crops}.png`.

### Fixed

- **`_lod1` rendered darker than the full mesh (T095-SYN-YJVGB).** Cell-
  averaged normals blended each flat box face with its side and bevel faces
  at shared cells: the door's old `_lod1` had 490 of 716 vertices on
  cube-corner diagonals, so the slab front face tilted away from the sun.
  Vertex colours were not the cause (front-face mean colour 0.692 full vs
  0.701 old `_lod1`). `scripts/gen_model_lod.py` now keeps one vertex per
  (cell, normal group) with a 30-degree grouping angle, and all three
  `_lod1` GLBs were regenerated with the same commands. Probe same-camera
  full_at vs beyond, door box mean luma: 117.0 -> 109.6 (-6.3%, lower band
  -19.2%) before, 120.0 -> 120.6 (+0.5%, lower band +0.9%) after; same for
  the moon gate (-7.6% -> +0.2%) and concord stone (-4.2% -> 0.0%). The
  door keeps its 1,100-triangle grille cut; vertices rise 716 -> 2,158 and
  bytes 47,828 -> 128,588. Probe and live frames were retaken.

### Not verified

- `/observe` does not report the marker's LOD level, so the live level is
  inferred from the measured camera distance (35.50 m > 35 m) and the frame
  matching the probe `_lod1` frame. The probe frames use a fixed daylight
  stage, not the sky law; the glow strips and crystal pulse on a timer, so
  two frames or renders can differ slightly in glow energy. The live pair
  moves the camera 1 m and clouds drift, so the same-camera probe is the
  clean tone measurement. Vertex clustering and the door prune still merge
  fine bevels under one cell and remove the sub-22 cm dressing (the
  `_lod1` door keeps the grilles readable); the normal-group split raises
  `_lod1` vertices and bytes (2,483 -> 7,219 verts, 166,384 -> 431,344 B
  over the three; triangles 3,990 -> 3,944).
