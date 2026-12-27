# T095-SYN-YJVGB -- #196: decimated `_lod1` variants for the largest shipped models, LOD chains in their ModelData records, switch probe

Task key: `T095-SYN-YJVGB`. Continues the #196 line of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md) (R3) and follows
[`T094-SYN-DQ841`](./T094-SYN-DQ841_SKINNED_MODEL_PARTS_PALETTE_FOLD.md).

## 1. What was missing on #196

The LOD law was already on `cairn`: `ModelData.lod_asset_paths` /
`lod_distances`, `lod_for_distance()`, `lod_asset_for()`, the validator, the
`enemy.gd` consumer (`_mount_lod_chain` / `_apply_model_lod`) and
`test_model_lod` (proven with synthetic chains). No SHIPPED record carried a
chain, and no `_lod<n>.glb` existed, so no model ever switched levels.

Registry survey (all 73 GLBs under `game/data/models/`, 32,566 triangles):

| model | triangles | vertices | bytes |
|---|---|---|---|
| `marker_moon_gate` | 4,116 | 8,232 | 486,712 |
| `marker_ancient_door` | 2,652 | 5,272 | 312,828 |
| `marker_concord_stone` | 1,476 | 2,952 | 175,188 |
| `enemy_slime` | 1,152 | 592 | 56,192 |
| `npc_merchant_general` | 908 | 1,704 | 86,940 |
| ... 68 more | <= 906 each | | |

The three largest shipped models are the three marker monoliths. They are
static single-mesh bodies (POSITION, NORMAL, TANGENT, COLOR_0, u16 indices)
seen from far away, so they are the right first chain. The enemies are
box-kit bodies (12-100 triangles per part, 392-1,152 triangles each) and
were left as they are: cutting parts would change their silhouettes, and the
whole registry is 32,566 triangles.

## 2. The change

- **`scripts/gen_model_lod.py`** -- the offline decimation step. Vertex
  clustering on a grid of `--grid` cells along the longest bounding-box axis:
  each cell keeps one vertex (mean position, mean normal, mean tangent, first
  colour), collapsed triangles are dropped, and it writes one single-mesh GLB
  (`_lod1.glb`) with the same four attributes and vertex colours.
- **Variants shipped** (same directory as the model, `_lod1.glb` suffix):

  | model | grid | triangles | vertices | bytes |
  |---|---|---|---|---|
  | `marker_moon_gate` | 48 | 4,116 -> 1,412 (-65.7%) | 8,232 -> 881 (-89.3%) | 486,712 -> 58,940 (-87.9%) |
  | `marker_ancient_door` | 36 | 2,652 -> 944 (-64.4%) | 5,272 -> 590 (-88.8%) | 312,828 -> 39,816 (-87.3%) |
  | `marker_concord_stone` | 24 | 1,476 -> 594 (-59.8%) | 2,952 -> 318 (-89.2%) | 175,188 -> 22,500 (-87.2%) |
  | **total** | | **8,244 -> 2,950 (-64.2%)** | **16,456 -> 1,789 (-89.1%)** | **974,728 -> 121,256 (-87.6%)** |

- **Records**: `marker_moon_gate.tres`, `marker_ancient_door.tres` and
  `marker_concord_stone.tres` now carry `lod_asset_paths` and one declared
  distance each: 55 m, 35 m and 25 m. That is the range where the body is
  about 0.08 rad across (4.4 m / 55 m, 2.8 m / 35 m, 2.2 m / 25 m), so the
  switch is the same angular size for all three. `validate()` still passes.
- **Consumer**: `MarkerBody` (`game/core/world/marker_body.gd`) mounts the
  chain hidden beside the base body -- one `ModelRootLOD<n>` root per
  variant, same marker material, seat, layers and scale -- and
  `MarkerBody.apply_lod(host)` flips visibility with
  `ModelData.lod_for_distance(host distance to camera)`. The base body stays
  the marker's first mesh. `moon_gate.gd`, `ancient_door.gd` and
  `concord_stone.gd` call `MarkerBody.apply_lod(self)` at the top of their
  `_process`. A record with no chain mounts nothing (the old behaviour).
- **Tests**: `test_model_lod.gd` leg 1 now separates `_lod<n>.glb` variants
  from base GLBs (a variant needs no record of its own, and every variant
  must be named by a record chain); new leg 7 "shipped chains" checks each
  chained record switches at its declared distance and that `_lod1` has fewer
  triangles. New probe `game/tests/probe_model_lod_switch.gd` (in the `[data]`
  set) mounts each marker through `MarkerBody.mount`, moves a Camera3D across
  the declared distance and reads the level, the visible meshes and the
  visible triangles.

## 3. Receipts

### Probe `probe_model_lod_switch` (42 passed, 0 failed)

| marker | declared distance | below (d - 0.5 m) | at d | at 3d | back at d - 0.5 m | visible triangles | visible meshes |
|---|---|---|---|---|---|---|---|
| `marker_moon_gate` | 55 m | level 0 | level 1 | level 1 | level 0 | 4,116 -> 1,412 | 1 -> 1 |
| `marker_ancient_door` | 35 m | level 0 | level 1 | level 1 | level 0 | 2,652 -> 944 | 1 -> 1 |
| `marker_concord_stone` | 25 m | level 0 | level 1 | level 1 | level 0 | 1,476 -> 594 | 1 -> 1 |

Bill for the three markers together:

| | draw calls (visible meshes) | triangles |
|---|---|---|
| before (every marker at level 0, no chain behaviour) | 3 | 8,244 |
| after (all beyond their declared distance) | 3 | 2,950 |
| **delta** | **0** | **-5,294 (-64.2%)** |

No-regression control: `enemy_wolf` (a record with no chain) mounts its model
body, mounts no `ModelRootLOD1`, and stays level 0 at 2 km.

### Gates

- `test_model_lod`: **92 passed, 0 failed** (leg 7 prints the three shipped
  chains: 55 m 4116 -> 1412, 35 m 2652 -> 944, 25 m 1476 -> 594).
- `probe_model_lod_switch`: **42 passed, 0 failed**.
- `test_data_naming_lint`: **79 passed, 0 failed** (it now registers each
  record's `lod_asset_paths` entries as model assets, so a `_lod<n>.glb`
  variant is registered through its record's chain); smoke set **25 passed,
  0 failed**.
- `test_marker_night_floor`: PASS. `test_perf_receipt`: PASS (8 passed,
  0 failed; boot bill after this change: nodes 5,433, meshes 918,
  multimeshes 183, instances 39,331, materials 366 -- the boot bill moves
  with prop streaming, so this is not quoted as a delta; a marker in a scene
  now carries one hidden `ModelRootLOD1` root and mesh).
- `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`:
  pass.

## 4. Caveats / not verified

- No rendered frame was viewed: the clustered `_lod1` look against the full
  mesh at the switch distance (55 / 35 / 25 m) is unchecked by eye. The probe
  proves the switch, the counts and the vertex/triangle reduction only.
- Vertex clustering is a silhouette reduction: fine bevels and colour seams
  under one grid cell merge into one vertex (mean normal, first colour).
- The enemy, NPC and hero kit bodies carry no chain (small part counts; left
  for a later step if wanted).
