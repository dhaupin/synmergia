# T095-SYN-YJVGB -- #196: decimated `_lod1` variants for the largest shipped models, LOD chains in their ModelData records, switch probe, rendered switch frames, live client frames, ancient door detail prune, flat-face normals for `_lod1`

Task key: `T095-SYN-YJVGB`. Continues the #196 line of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md) (R3) and follows
[`T094-SYN-DQ841`](./T094-SYN-DQ841_SKINNED_MODEL_PARTS_PALETTE_FOLD.md).

This report was extended three times: PR #389 added the LOD chains and the
switch probe, PR #390 the rendered frames, PR #391 the ancient door detail
prune and live client frames. This pass explains why the `_lod1` meshes
rendered darker than the full mesh (cell-averaged normals, not merged vertex
colours), replaces the normal rule in `scripts/gen_model_lod.py` with a
per-normal-group split, regenerates all three `_lod1` GLBs, and retakes the
probe and live frames.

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
  each cell keeps one vertex at the mean position of its source vertices.
  **Normals are grouped, not blended across faces:** source normals in one
  cell that differ by 30 degrees or less share one vertex (mean normal,
  mean tangent, first colour); a larger angle starts a new vertex. A flat box
  face therefore keeps its own face normal at a shared edge, while a smooth
  curve still averages to one normal. Triangles that collapse onto repeated
  cells are dropped, and duplicate triangles are kept once. Writes one
  single-mesh GLB (`_lod1.glb`) with the same four attributes and vertex
  colours.
- **Why the normal rule changed** (first build, one mean normal per cell):
  the door's old `_lod1` had 490 of 716 vertices on cube-corner diagonals
  (`(+-0.58, +-0.58, +-0.58)`; moon gate 444 of 1,213, concord stone 268 of
  554). A cell at a box corner or edge blended the big flat face's normal
  with the side and bevel faces it touches, and the door slab's front face is
  two triangles, so the blended corner normals tilted the whole face. Section
  4 measures the resulting tone shift: the door's lower panel shaded 19%
  darker in the probe and the whole door 6.3% darker; vertex colours did not
  cause it (front-face area-weighted colour was 0.692 on the full mesh and
  0.701 on the old `_lod1`). After the split, 1,758 of the door's 2,158
  vertices carry an axis-aligned face normal.
- **Detail prune (added for the ancient door)**: `--prune-below M` drops
  welded connected components whose largest bounding-box side is under `M`
  metres before clustering; a component whose centre lies inside a
  `--keep-box x0,y0,z0,x1,y1,z1` region is exempt. The door's grille bars sit
  inside two keep boxes, so the fine carving around them can go while the
  bars stay. Door command (also in the script docstring):

      python3 scripts/gen_model_lod.py game/data/models/markers/marker_ancient_door.glb \
          game/data/models/markers/marker_ancient_door_lod1.glb --grid 112 \
          --prune-below 0.22 \
          --keep-box -0.42,-0.86,0.20,0.42,0.80,0.30 \
          --keep-box -0.42,-0.86,-0.30,0.42,0.80,-0.20

  Result: 215 welded components; 128 dropped (1,536 triangles) -- the vines,
  moss and lichen clumps, rubble, pillar glyphs/chevrons, lintel carvings,
  corner bosses and other sub-22 cm dressing; 87 kept (1,116 triangles,
  1,100 after clustering), including all 44 grille bar boxes. Small features
  that remain: 6 moss/lichen clumps, the pillar banding courses, the keystone
  diamond and the rune recess strips (the dark vertical grooves on the
  pilasters).
- **Variants shipped** (same directory as the model, `_lod1.glb` suffix).
  The first build (grids 48 / 36 / 24) failed the rendered look check
  (section 4), so each grid was retuned and the variant regenerated; the
  door then got the detail prune, and all three were regenerated with the
  normal-group rule:

  | model | grid | triangles | vertices | bytes |
  |---|---|---|---|---|
  | `marker_moon_gate` | 64 | 4,116 -> 1,904 (-53.7%) | 8,232 -> 3,394 (-58.8%) | 486,712 -> 202,628 (-58.4%) |
  | `marker_ancient_door` | 112, prune < 0.22 m | 2,652 -> 1,100 (-58.5%) | 5,272 -> 2,158 (-59.1%) | 312,828 -> 128,588 (-58.9%) |
  | `marker_concord_stone` | 36 | 1,476 -> 940 (-36.3%) | 2,952 -> 1,667 (-43.5%) | 175,188 -> 100,128 (-42.8%) |
  | **total** | | **8,244 -> 3,944 (-52.2%)** | **16,456 -> 7,219 (-56.1%)** | **974,728 -> 431,344 (-55.7%)** |

  The ancient door still needs grid 112 because its carved grille bars are
  narrower than a grid-96 cell (2.9 cm on the 2.8 m door; grid 112 cells are
  2.5 cm). Without the prune that grid cut only 112 triangles (-4.2%) while
  vertices fell 69% and bytes 66%; with the prune the door drops 1,552
  triangles (-58.5%) and keeps the grilles. The normal-group split keeps the
  triangle cut and raises the vertex count (716 -> 2,158 for the door; the
  first build's 2,483 vertices over all three became 7,219) because a flat
  face now keeps one vertex per distinct face normal in a cell. Duplicate
  triangles are dropped, so the triangle total falls a little further
  (3,990 -> 3,944).
- **Records**: `marker_moon_gate.tres`, `marker_ancient_door.tres` and
  `marker_concord_stone.tres` carry `lod_asset_paths` and one declared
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
- **Tests**: `test_model_lod.gd` leg 1 separates `_lod<n>.glb` variants
  from base GLBs (a variant needs no record of its own, and every variant
  must be named by a record chain); leg 7 "shipped chains" checks each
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
| `marker_moon_gate` | 55 m | level 0 | level 1 | level 1 | level 0 | 4,116 -> 1,904 | 1 -> 1 |
| `marker_ancient_door` | 35 m | level 0 | level 1 | level 1 | level 0 | 2,652 -> 1,100 | 1 -> 1 |
| `marker_concord_stone` | 25 m | level 0 | level 1 | level 1 | level 0 | 1,476 -> 940 | 1 -> 1 |

Bill for the three markers together:

| | draw calls (visible meshes) | triangles |
|---|---|---|
| before (every marker at level 0, no chain behaviour) | 3 | 8,244 |
| after (all beyond their declared distance) | 3 | 3,944 |
| **delta** | **0** | **-4,300 (-52.2%)** |

No-regression control: `enemy_wolf` (a record with no chain) mounts its model
body, mounts no `ModelRootLOD1`, and stays level 0 at 2 km.

### Gates

- `test_model_lod`: **92 passed, 0 failed** (leg 7 prints the three shipped
  chains: 55 m 4116 -> 1904, 35 m 2652 -> 1100, 25 m 1476 -> 940).
- `probe_model_lod_switch`: **42 passed, 0 failed**.
- `probe_model_lod_frames`: **33 passed, 0 failed** (Vulkan llvmpipe under
  Xvfb, 1280x720; final pass over all three markers).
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
same probe. The ancient door's grid-112 variant was then pruned
(`--prune-below 0.22` with the two grille keep boxes). That build still
rendered darker on `_lod1` than on the full mesh (pruned walls, a flat
facade); the next pass traced that shift to the averaged normals.

### Why `_lod1` rendered darker: cell-averaged normals, not merged colours

The old clustering kept ONE vertex per cell with the mean of every source
normal in that cell. In the box-kit marker meshes, the flat faces are
exported with flat normals, and the cells along a box edge or corner hold
the vertices of the big face AND of the thin side and bevel faces. The
mean normal therefore pointed along the cube diagonal:

| old `_lod1` (mean normal per cell) | vertices | axis-aligned normals | cube-corner diagonal normals |
|---|---|---|---|
| `marker_moon_gate` | 1,213 | 86 | 444 |
| `marker_ancient_door` | 716 | 8 | 490 |
| `marker_concord_stone` | 554 | 5 | 268 |

The door's 0.98 x 2.11 m slab front face is two triangles whose corner
vertices sit on the cell grid that also holds the slab's side and bottom
faces; their blended normals interpolate across the whole front face, so
the lower half of the door tilted away from the probe sun (direction
`(0.229, 0.743, 0.629)`) and the upper trim bands tilted toward it.

- **Lighting estimate** (probe lights: ambient 0.55, sun 1.6 along
  `(0.229, 0.743, 0.629)`, fill 0.45 along `(-0.539, 0.342, 0.770)`; dot x
  energy + ambient, area-weighted over the front-facing (+Z) pixels of the
  door): full mesh 1.91, old `_lod1` 1.72 (-10%); lower door panel 1.90 ->
  1.27, upper door panel 1.90 -> 1.67, lintel 1.90 -> 2.12.
- **Vertex colour was NOT the cause**: the area-weighted mean colour of the
  front-facing pixels was 0.692 on the full mesh and 0.701 on the old
  `_lod1` (lower panel 0.672 vs 0.686; upper panel 0.671 vs 0.657), and the
  old `_lod1`'s mean vertex colour was brighter than the full mesh
  (0.82/0.82/0.79 vs 0.71/0.75/0.67 over all vertices).
- **Measured in the probe frames** (same camera, full_at vs beyond, door box
  columns 628..651, rows 340..379, mean luma): full 117.0 -> beyond 109.6
  (-6.3%); lower door band rows 362..373 111.8 -> 90.3 (-19.2%); upper band
  rows 347..357 114.3 -> 119.4 (+4.5%). Moon gate box: 118.6 -> 109.6
  (-7.6%). Concord stone box: 134.7 -> 129.1 (-4.2%).

The fix in `scripts/gen_model_lod.py` is the normal-group split described in
section 2: corners in one cell that are within 30 degrees of a group's
running mean share one vertex; a larger angle starts another vertex with
its own first colour and tangent. The big flat faces keep their face
normals; the grille bars and the triangle cut are untouched. After the fix,
the same probe frames read: door 120.0 -> 120.6 (+0.5%), lower band 115.0 ->
116.0 (+0.9%), upper band 117.4 -> 117.3 (-0.1%); moon gate 122.0 -> 122.3
(+0.2%); concord stone 136.3 -> 136.2 (0.0%).

### Final frames (normal-group rule): what the frames show

- **Moon gate (grid 64)** -- the `_lod1` now matches the full mesh's tone:
  same slab silhouette, white glow bar, dark recessed face inside the light
  frame, stepped base. A few dark specks remain on the side frames and the
  bevels are softer than the full mesh.
- **Ancient door (grid 112, prune < 0.22 m)** -- same outer frame, gold bar
  and two grille panels; grille bars and light dots read in both panels;
  pilasters and edges crisp. The facade now keeps the full mesh's light
  speckled-stone tone instead of a darker flat one; the trim bands read as
  hard bands. The vines, lichen specks and fine pillar carving are still
  gone; the pilasters keep a narrow dark rune-recess groove.
- **Concord stone (grid 36)** -- same crystal, tapered stone and stepped
  plinth, and the same tone as the full mesh; the carved waist bands and
  plinth tiers read as harder lines than on the full mesh.

Same-camera measurement (`full_at` vs `beyond`, identical camera, light and
1280x720 frame; silhouette = pixels in the 560..720 x 250..470 window that
are neither sky nor ground; mean = per-channel absolute difference over the
full-mesh ink pixels). Final render of the shipped files, with the
pre-fix render of the previous `_lod1` files for comparison:

| marker | render | silhouette overlap (IoU) | pixels with a channel diff > 8/255 | mean abs diff over full-mesh ink | mean luma full_at -> beyond |
|---|---|---|---|---|---|
| `marker_moon_gate` | before normal fix | 0.9939 | 547 | 15.8 / 255 | 118.6 -> 109.6 (-7.6%) |
| | **now** | **0.9976** | **41** | **1.3 / 255** | **122.0 -> 122.3 (+0.2%)** |
| `marker_ancient_door` | before normal fix | 1.0000 | 636 | 15.3 / 255 | 117.0 -> 109.6 (-6.3%) |
| | **now** | **1.0000** | **56** | **1.6 / 255** | **120.0 -> 120.6 (+0.5%)** |
| `marker_concord_stone` | before normal fix | 0.9695 | 298 | 15.8 / 255 | 134.7 -> 129.1 (-4.2%) |
| | **now** | **0.9959** | **32** | **1.5 / 255** | **136.3 -> 136.2 (0.0%)** |

The glow strips pulse on a frame timer, so the absolute luma of the full
mesh moves by a few units between renders (e.g. moon gate 118.6 vs 122.0);
each before/now pair compares frames from one render pass.

The actual switch pair (inside at d - 0.5 m vs beyond at d + 0.5 m) is one
metre apart, so the beyond frame is ~2% smaller; the silhouette overlap
across that pair is 0.9737 / 0.9503 / 0.8734 (was 0.9690 / 0.9503 / 0.8619),
and the marker stays framed at the same screen position with no jump in
silhouette.

## 5. Live client frames (ancient door, inside and beyond 35 m)

The probe frames are rendered by a fixed stage. To check the in-world look,
the real client was booted at 1280x720 on Vulkan llvmpipe under Xvfb with
`SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789 SYN_SKY_PHASE=0.25`, driven through the
agent door HTTP API (menu -> CharacterSelect -> Enter World -> Lobby ->
GlobeWorld, character "Hero 12").

Placement: the globe uses a floating-origin rebase
(`globe_world.gd` `_maybe_shift_world`): when the player gets past
SHIFT_RADIUS the world root, `planet_center` and every body shift together.
The door's planet-space vector `door.global_position - planet_center =
(20028.5195, -4.5059, -5.3700)` (from a headless probe of the same
`globe_world.tscn`) is therefore invariant. The player was placed with
`go_to {"at": ...}` on the door's great circle (front face = local +Z),
iterated until the third-person camera distance matched the target. Camera
distance was computed from the `/observe` player block (position,
planet_center, facing_deg) with the globe camera seat law: camera =
P + up*2.2 - forward_h*4.5 at look_pitch 0, the door 1.4 m above the ground
origin.

| shot | player arc | measured camera distance to door | door in frame |
|---|---|---|---|
| inside  | 29.85 m | 34.5006 m | columns 628..651, rows 219..271 (24 x 53 px) |
| beyond  | 30.854 m | 35.5006 m | columns 628..651, rows 219..271 (24 x 53 px) |

Files (full 1280x720 client frames): [live inside](./T095-SYN-YJVGB-live_client-ancient_door-inside.png),
[live beyond](./T095-SYN-YJVGB-live_client-ancient_door-beyond.png); 8x
crops, left to right probe inside, probe beyond, live inside, live beyond:
[live crops](./T095-SYN-YJVGB-live_client-ancient_door-crops.png).

What the live frames show (retaken with the normal-group `_lod1`):

- **Inside (camera 34.50 m, L0)**: the door stands in the village square.
  Light grey stone with speckled carving, two grille panels with light dots,
  the gold glow bar, and the plinth on grass.
- **Beyond (camera 35.50 m, L1)**: same silhouette and footprint, and the
  same light grey facade tone as the inside frame; the trim bands read as
  hard lines, the gold bar stays, both grille panels still read (dots
  visible in the upper and lower grilles), and the pilasters are plain with
  a narrow dark rune-recess groove. No holes, no missing parts.
- **Probe vs live**: the 8x strip shows the probe inside / beyond pair and
  the live inside / beyond pair with the same two looks on both sides -- the
  light full mesh inside and the same-tone flat `_lod1` beyond.
- **Before this pass** the live beyond frame was a darker flat facade (562
  of 1,272 pixels in the door region changed by more than 8/255, mean
  channel abs 9.37/255, best alignment dx 0, dy -1). With the new `_lod1`
  the same measurement reads 322 of 1,272 pixels changed, mean channel abs
  7.86/255; the door mean luma goes 76.1 -> 80.0 (+5.1%) instead of the
  visible darkening on the lower panel. The live pair is not a same-camera
  A/B: the camera moves 1 m between the shots and clouds drift (the cloud
  area at top right changed its luma by 20% in the same pair), so the
  remaining delta includes that motion; the same-camera probe full_at vs
  beyond (56 px, 1.6/255) is the clean measurement.
- One retake was thrown away before this: its inside shot had a grey haze
  and a painted wall 45% darker than the beyond shot; the pair above was
  taken after the sky settled and the ground / left background agree within
  0.3 luma.

Limits: `/observe` does not report the marker's LOD level, so the live level
is inferred from the measured camera distance (35.50 m > 35 m declared) and
from the frame matching the probe `_lod1` frame. The door reads 24 px wide
in both live frames; 1 m of camera travel changes that by ~0.7 px.

## 6. Caveats / not verified

- The probe frames come from `probe_model_lod_frames.gd` with a fixed
  daylight stage (sky colour, sun, fill, grass ground) instead of the sky
  law; live client frames exist for the ancient door (section 5). The glow
  strips and crystal pulse on a timer, so two renders or two frames can
  differ slightly in glow energy.
- Vertex clustering plus the door prune is an approximation: fine bevels and
  colour seams under one grid cell merge into one vertex (mean position;
  one vertex per normal group), and the door prune removes the sub-22 cm
  dressing (vines, lichen, rubble, pillar glyphs). The grille bars read, but
  the full mesh's speckled micro-carving is still gone on `_lod1`.
- The normal-group split raises the `_lod1` vertex and byte counts compared
  with the first build (all three: 2,483 -> 7,219 vertices, 166,384 ->
  431,344 bytes) while the triangles fall (3,990 -> 3,944). That is the
  cost of keeping flat face normals flat: the bytes are still 55.7% below
  the full meshes.
- The enemy, NPC and hero kit bodies carry no chain (small part counts; left
  for a later step if wanted).
