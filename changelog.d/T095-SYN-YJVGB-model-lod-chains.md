### Added

- **LOD chains on the three largest shipped models (T095-SYN-YJVGB, #196).**
  `scripts/gen_model_lod.py` builds `_lod1.glb` variants by vertex
  clustering (`--grid` cells along the longest bounding-box axis; mean
  position / normal / tangent per cell, first colour, degenerate triangles
  dropped). Shipped variants after the rendered look check (grids 64 / 112 /
  36): `marker_moon_gate_lod1.glb` 4,116 -> 1,942 tris (-52.8%),
  `marker_ancient_door_lod1.glb` 2,652 -> 1,100 (-58.5%),
  `marker_concord_stone_lod1.glb` 1,476 -> 948 (-35.8%); vertices 16,456 ->
  2,483, bytes 974,728 -> 166,384. Their ModelData records carry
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
  8,244 triangles before -> 3 draws / 3,990 triangles after (draws 0,
  triangles -4,254, -51.6%). `test_model_lod` leg 1 separates `_lod<n>.glb`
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
  ancient door's frames retaken after the prune: final render same-camera
  silhouette overlap 0.994 / 1.000 / 0.970, pixels changed > 8/255 547 / 636
  / 298, mean pixel diff over the body 15.8 / 15.3 / 15.8 per 255. 33 passed,
  0 failed. Frames and A/B strips:
  `labs/reports/T095-SYN-YJVGB-{moon_gate,ancient_door,concord_stone}-{inside,beyond,ab}.png`.
- **Live client frames of the ancient door across its 35 m switch.** Real
  client booted at 1280x720 (Vulkan llvmpipe under Xvfb), driven through the
  agent door HTTP API to GlobeWorld; player placed with `go_to` on the
  door's great circle using the invariant planet-space door vector, camera
  distance measured 34.50 m (inside) and 35.50 m (beyond) from the
  `/observe` player block and the camera seat law. Inside: full speckled
  stone with two grille panels, gold bar, plinth. Beyond: same silhouette,
  darker flat facade with trim bands and the grille dots still readable --
  the same look as the probe beyond frame. Door region inside vs beyond: 562
  of 1,272 px changed > 8/255, mean 9.37/255. Files:
  `labs/reports/T095-SYN-YJVGB-live_client-ancient_door-{inside,beyond,crops}.png`.

### Not verified

- `/observe` does not report the marker's LOD level, so the live level is
  inferred from the measured camera distance (35.50 m > 35 m) and the frame
  matching the probe `_lod1` frame. The probe frames use a fixed daylight
  stage, not the sky law; the glow strips and crystal pulse on a timer, so
  two frames or renders can differ slightly in glow energy. Vertex clustering
  and the door prune still merge fine bevels and remove the sub-22 cm
  dressing (the faceted, darker `_lod1` door keeps the grilles readable).
