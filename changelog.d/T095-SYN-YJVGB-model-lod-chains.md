### Added

- **LOD chains on the three largest shipped models (T095-SYN-YJVGB, #196).**
  `scripts/gen_model_lod.py` builds `_lod1.glb` variants by vertex
  clustering (`--grid` cells along the longest bounding-box axis; mean
  position / normal / tangent per cell, first colour, degenerate triangles
  dropped). Shipped variants after the rendered look check (grids 64 / 112 /
  36): `marker_moon_gate_lod1.glb` 4,116 -> 1,942 tris (-52.8%),
  `marker_ancient_door_lod1.glb` 2,652 -> 2,540 (-4.2%, the finer grid keeps
  the grille panels readable), `marker_concord_stone_lod1.glb` 1,476 -> 948
  (-35.8%); vertices 16,456 -> 3,391, bytes 974,728 -> 225,864. Their
  ModelData records carry `lod_asset_paths` and `lod_distances` 55 m / 35 m
  / 25 m (body ~0.08 rad across at the switch).
- **`MarkerBody` LOD mount (`game/core/world/marker_body.gd`).** A record
  with a chain mounts hidden `ModelRootLOD<n>` roots beside `ModelRoot`
  (same material, seat, layers, scale); `MarkerBody.apply_lod(host)` flips
  visibility with `ModelData.lod_for_distance`; `moon_gate.gd`,
  `ancient_door.gd` and `concord_stone.gd` call it in `_process`. A record
  with no chain mounts nothing.
- **Probe `game/tests/probe_model_lod_switch.gd`** (in the `[data]` set):
  mounts each marker, moves a Camera3D across the declared distance and
  reads the level, visible meshes and visible triangles. Bill: 3 draws /
  8,244 triangles before -> 3 draws / 5,430 triangles after (draws 0,
  triangles -2,814, -34.1%). `test_model_lod` leg 1 separates `_lod<n>.glb`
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
  frames retaken: same-camera silhouette overlap 0.998 / 1.000 / 0.986, mean
  pixel diff over the body 14.6 / 14.3 / 15.2 per 255. 33 passed, 0 failed.
  Frames and A/B strips:
  `labs/reports/T095-SYN-YJVGB-{moon_gate,ancient_door,concord_stone}-{inside,beyond,ab}.png`.

### Not verified

- The frames come from the render probe with a fixed daylight stage, not
  from a live client boot; the glow strips and crystal pulse on a timer, so
  two frames can differ slightly in glow energy. Vertex clustering still
  merges fine bevels and pilaster runes (the ancient door keeps only a -4.2%
  triangle cut for that reason).
