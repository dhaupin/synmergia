### Added

- **LOD chains on the three largest shipped models (T095-SYN-YJVGB, #196).**
  `scripts/gen_model_lod.py` builds `_lod1.glb` variants by vertex
  clustering (`--grid` cells along the longest bounding-box axis; mean
  position / normal / tangent per cell, first colour, degenerate triangles
  dropped). Shipped variants: `marker_moon_gate_lod1.glb` 4,116 -> 1,412
  tris (-65.7%), `marker_ancient_door_lod1.glb` 2,652 -> 944 (-64.4%),
  `marker_concord_stone_lod1.glb` 1,476 -> 594 (-59.8%); vertices
  16,456 -> 1,789, bytes 974,728 -> 121,256. Their ModelData records carry
  `lod_asset_paths` and `lod_distances` 55 m / 35 m / 25 m (body ~0.08 rad
  across at the switch).
- **`MarkerBody` LOD mount (`game/core/world/marker_body.gd`).** A record
  with a chain mounts hidden `ModelRootLOD<n>` roots beside `ModelRoot`
  (same material, seat, layers, scale); `MarkerBody.apply_lod(host)` flips
  visibility with `ModelData.lod_for_distance`; `moon_gate.gd`,
  `ancient_door.gd` and `concord_stone.gd` call it in `_process`. A record
  with no chain mounts nothing.
- **Probe `game/tests/probe_model_lod_switch.gd`** (in the `[data]` set):
  mounts each marker, moves a Camera3D across the declared distance and
  reads the level, visible meshes and visible triangles. Bill: 3 draws /
  8,244 triangles before -> 3 draws / 2,950 triangles after
  (draws 0, triangles -5,294, -64.2%). `test_model_lod` leg 1 separates
  `_lod<n>.glb` variants from base GLBs; leg 7 "shipped chains" checks the
  switch at each declared distance and that `_lod1` has fewer triangles.
  92 passed, 0 failed; probe 42 passed, 0 failed. `test_data_naming_lint`
  registers `lod_asset_paths` entries as model assets (79 passed, 0 failed);
  smoke set 25 passed, 0 failed.

### Not verified

- No rendered frame of the clustered `_lod1` bodies was viewed; the look at
  the switch distance is unchecked by eye.
