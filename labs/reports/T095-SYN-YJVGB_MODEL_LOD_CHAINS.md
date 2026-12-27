# T095-SYN-YJVGB -- #196: decimated `_lod1` variants for the largest shipped models, LOD chains in their ModelData records, switch probe, rendered switch frames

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
- **Variants shipped** (same directory as the model, `_lod1.glb` suffix).
  The first build (grids 48 / 36 / 24) failed the rendered look check
  (section 4), so each grid was retuned and the variant regenerated:

  | model | grid (was -> now) | triangles | vertices | bytes |
  |---|---|---|---|---|
  | `marker_moon_gate` | 48 -> 64 | 4,116 -> 1,942 (-52.8%) | 8,232 -> 1,213 (-85.3%) | 486,712 -> 80,716 (-83.4%) |
  | `marker_ancient_door` | 36 -> 112 | 2,652 -> 2,540 (-4.2%) | 5,272 -> 1,624 (-69.2%) | 312,828 -> 107,308 (-65.7%) |
  | `marker_concord_stone` | 24 -> 36 | 1,476 -> 948 (-35.8%) | 2,952 -> 554 (-81.2%) | 175,188 -> 37,840 (-78.4%) |
  | **total** | | **8,244 -> 5,430 (-34.1%)** | **16,456 -> 3,391 (-79.4%)** | **974,728 -> 225,864 (-76.8%)** |

  The ancient door needs grid 112 because its carved grille bars are narrower
  than a grid-96 cell (2.9 cm on the 2.8 m door; grid 112 cells are 2.5 cm).
  Its triangle saving is therefore small (-112 tris, -4.2%), while vertices
  fall 69% and bytes 66%.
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
  visible triangles. New pixel receipt `game/tests/probe_model_lod_frames.gd`
  (pinned in `[untriaged]` because it needs a renderer) draws the switch
  frames (section 4).

## 3. Receipts

### Probe `probe_model_lod_switch` (42 passed, 0 failed)

| marker | declared distance | below (d - 0.5 m) | at d | at 3d | back at d - 0.5 m | visible triangles | visible meshes |
|---|---|---|---|---|---|---|---|
| `marker_moon_gate` | 55 m | level 0 | level 1 | level 1 | level 0 | 4,116 -> 1,942 | 1 -> 1 |
| `marker_ancient_door` | 35 m | level 0 | level 1 | level 1 | level 0 | 2,652 -> 2,540 | 1 -> 1 |
| `marker_concord_stone` | 25 m | level 0 | level 1 | level 1 | level 0 | 1,476 -> 948 | 1 -> 1 |

Bill for the three markers together:

| | draw calls (visible meshes) | triangles |
|---|---|---|
| before (every marker at level 0, no chain behaviour) | 3 | 8,244 |
| after (all beyond their declared distance) | 3 | 5,430 |
| **delta** | **0** | **-2,814 (-34.1%)** |

No-regression control: `enemy_wolf` (a record with no chain) mounts its model
body, mounts no `ModelRootLOD1`, and stays level 0 at 2 km.

### Gates

- `test_model_lod`: **92 passed, 0 failed** (leg 7 prints the three shipped
  chains: 55 m 4116 -> 1942, 35 m 2652 -> 2540, 25 m 1476 -> 948).
- `probe_model_lod_switch`: **42 passed, 0 failed**.
- `probe_model_lod_frames`: **33 passed, 0 failed** (Vulkan llvmpipe under
  Xvfb, 1280x720).
- `test_data_naming_lint`: **79 passed, 0 failed**; `--lint-sets` OK after
  pinning the new pixel receipt in `[untriaged]`.
- `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`:
  pass.

## 4. Rendered frames and the look check

Setup: `game/tests/probe_model_lod_frames.gd` runs on Godot 4.7.2, Vulkan
llvmpipe under Xvfb, 1280x720, FOV 70 (the world camera's field of view),
camera eye 1.8 m above the ground. It instantiates the three REAL marker
nodes (`entities/moon_gate.gd`, `ancient_door.gd`, `concord_stone.gd`) so
they mount through the real `MarkerBody.mount` / `MarkerMaterial`, build
their own glow strip or crystal, and call `MarkerBody.apply_lod` in their
own `_process`. The camera is moved across the record's declared distance
and the probe asserts the level the marker chose on its own:

- `inside` -- camera at d - 0.5 m: level 0 (full mesh);
- `beyond` -- camera at d + 0.5 m: level 1 (`_lod1` mesh);
- an extra same-camera control (`full_at`, not committed as a separate
  frame): base mesh forced visible at d + 0.5 m, so `_lod1` and full are
  compared at one camera and one light.

The camera distance is exact to the marker origin (the node the LOD law
measures from): inside 54.50 / 34.50 / 24.50 m (L0), beyond 55.50 / 35.50 /
25.50 m (L1).

| marker (declared d) | inside frame (L0) | beyond frame (L1) | same-camera A/B strip (left full, right `_lod1`) |
|---|---|---|---|
| `marker_moon_gate` (55 m) | [moon_gate-inside](./T095-SYN-YJVGB-moon_gate-inside.png) | [moon_gate-beyond](./T095-SYN-YJVGB-moon_gate-beyond.png) | [moon_gate-ab](./T095-SYN-YJVGB-moon_gate-ab.png) |
| `marker_ancient_door` (35 m) | [ancient_door-inside](./T095-SYN-YJVGB-ancient_door-inside.png) | [ancient_door-beyond](./T095-SYN-YJVGB-ancient_door-beyond.png) | [ancient_door-ab](./T095-SYN-YJVGB-ancient_door-ab.png) |
| `marker_concord_stone` (25 m) | [concord_stone-inside](./T095-SYN-YJVGB-concord_stone-inside.png) | [concord_stone-beyond](./T095-SYN-YJVGB-concord_stone-beyond.png) | [concord_stone-ab](./T095-SYN-YJVGB-concord_stone-ab.png) |

### First pass: grids 48 / 36 / 24 looked too coarse or broken

Crops of the first shipped variants at their switch distance (the marker is
about 20-24 px wide and 41-59 px tall in a 1280x720 frame, so the crops were
magnified to inspect):

- **Moon gate, grid 48**: the top band showed a row of dark specks/holes,
  the dark recessed face lost its light frame and had black blotches, and
  the base read as a dark block.
- **Ancient door, grid 36**: the top grille smeared into one flat panel, the
  lower grille collapsed into a black block with white flecks, and the
  pilaster edges were ragged.
- **Concord stone, grid 24**: the lower shaft bulged into a dark blob and
  the stepped plinth collapsed into one wide dark block.

All three were retuned upward (finest grid that reads close, not larger than
needed): moon gate 64, ancient door 112, concord stone 36; the variants were
regenerated with `scripts/gen_model_lod.py` and the frames retaken with the
same probe.

### Final frames (grids 64 / 112 / 36): what the frames show

- **Moon gate (grid 64)** -- same slab silhouette, white glow bar, dark
  recessed face inside the light frame, stepped base. The top row of holes
  is gone; a few dark specks sit on the side frames and the bevels are
  softer than the full mesh.
- **Ancient door (grid 112)** -- same outer frame, gold bar and two grille
  panels; pilasters and edges crisp. The lower grille reads darker than the
  full mesh and the fine pilaster runes merge into a few specks; the upper
  grille and frame read the same.
- **Concord stone (grid 36)** -- same crystal, tapered stone and stepped
  plinth; no holes or bulge. The carved waist bands and plinth tiers read as
  harder lines than on the full mesh, which softens them at 25 m.

Same-camera measurement (`full_at` vs `beyond`, identical camera, light and
1280x720 frame; silhouette = marker pixels against sky/ground):

| marker | silhouette overlap (IoU, full vs `_lod1`) | pixels with a channel diff > 8/255 | mean abs diff over full-mesh ink |
|---|---|---|---|
| `marker_moon_gate` (grid 64) | 0.998 | 535 | 14.6 / 255 |
| `marker_ancient_door` (grid 112) | 1.000 | 620 | 14.3 / 255 |
| `marker_concord_stone` (grid 36) | 0.986 | 296 | 15.2 / 255 |

For comparison, the same numbers on the first-pass variants were: moon gate
grid 48 overlap 0.985, mean diff 17.6/255; ancient door grid 36 overlap
0.979, mean diff 19.5/255; concord stone grid 24 overlap 0.933, mean diff
21.1/255.

The actual switch pair (inside at d - 0.5 m vs beyond at d + 0.5 m) is one
metre apart, so the beyond frame is ~2% smaller; the silhouette overlap
across that pair is 0.974 / 0.950 / 0.879, and the marker stays framed at
the same screen position with no jump in silhouette.

## 5. Caveats / not verified

- The frames come from `probe_model_lod_frames.gd`, not from a live client
  boot: they use the real marker nodes, records, GLBs and `MarkerBody` /
  `MarkerMaterial` path, with a fixed daylight stage (sky colour, sun, fill,
  grass ground) instead of the sky law. The glow strips and crystal pulse on
  a timer, so two frames taken a few frames apart can differ slightly in
  glow energy.
- Vertex clustering is a silhouette reduction: fine bevels and colour seams
  under one grid cell merge into one vertex (mean normal, first colour). The
  ancient door's triangle saving stays small (-4.2%) because its grille
  needs the finer grid to read right.
- The enemy, NPC and hero kit bodies carry no chain (small part counts; left
  for a later step if wanted).
