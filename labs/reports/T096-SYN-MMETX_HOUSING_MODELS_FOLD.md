# T096-SYN-MMETX -- authored house-tier models (Claim Tent, Timber Cottage, Machine-Hull Hall) and mounted station props: sculta sources, ModelData + HouseData.model_path records, DressMerge.merge_imported, HousingService mount, render-probe frames, web preview boot

Task key: `T096-SYN-MMETX`. Media/models/content pass that accounts for the
fold work of [T084-T092](./T090-SYN-J9Z5E_STARTER_VILLAGE_WATCH_GEAR_FOLD_MIN_GROUP_2.md)
and [T094-SYN-DQ841](./T094-SYN-DQ841_SKINNED_MODEL_PARTS_PALETTE_FOLD.md) and
follows [T095-SYN-YJVGB](./T095-SYN-YJVGB_MODEL_LOD_CHAINS.md).

## 1. What was missing

- **Placed stations drew a placeholder box.** `HousingService._build_station_node`
  built a 1 x 1 x 1 `BoxMesh` and a 1 m `BoxShape3D`, although eleven furnishing
  props (`furn_*`) already had sculta GLBs and `ModelData` records.
- **House tiers drew the procedural box house.** `HouseData.model_path` was
  declared as the seam for an authored model, but no tier named one, so the
  Claim, Cottage and Hall tiers all drew the box kit (wall pieces, door gap,
  two roof slabs).
- **Draw-call law.** The eleven furnishing GLBs are 148 mesh parts. Mounting
  them part by part would add 148 draws to a hall. `DressMerge.merge_under`
  only folds auto-named leaves (`@MeshInstance3D@N`) because a NAMED node is a
  reference handle for procedural dress; imported GLB parts carry authored
  names (`top`, `leg_fl`), so the existing door would have folded nothing.

## 2. The change

### 2.1 Authored house-tier models (sculta)

Three sources were modeled with the zero-install sculta package and shipped
as `kind = PROP` `ModelData` records beside their GLBs:

| Tier | Source | GLB | Parts | Materials | Triangles | Bytes | Model bounds x / y / z (m) |
|---|---|---|---|---|---|---|---|
| `house_claim` (Claim Tent) | `game/data/art/src/house_claim/house_claim.sculta` | `props/house_claim.glb` | 24 | 4 | 328 | 57,228 | 4.14 / 0..2.93 / 4.39 |
| `house_cottage` (Timber Cottage) | `game/data/art/src/house_cottage/house_cottage.sculta` | `props/house_cottage.glb` | 23 | 6 | 348 | 56,836 | 6.81 / 0..5.72 / 6.80 |
| `house_hall` (Machine-Hull Hall) | `game/data/art/src/house_hall/house_hall.sculta` | `props/house_hall.glb` | 27 | 7 | 764 | 77,640 | 8.90 / 0..9.63 / 8.27 |

Sculta eval (`--scene --critique --json`): `ok: true`, every part watertight,
lint clean for all three. Each GLB plus `ModelData` record
(`game/data/models/props/house_<tier>.{glb,tres}`) carries `kind = 1` (PROP),
scale 1.0, and provenance (source path, generator `sculta 0.4.7`, license
MIT). The base sits on Godot y = 0 and the front (door) sits on Godot +Z
(sculta negative y). The three records set `model_path` in
`game/data/houses/house_{claim,cottage,hall}.tres`:

- **Claim Tent** (tier 0): salvage-canvas tent, open doorway, bedroll inside,
  hanging lantern, teal wake-clasp on the doorpost.
- **Timber Cottage** (tier 1): timber walls, moss roof, stone chimney, window
  with flower box, glowing teal conduit bollard by the door.
- **Machine-Hull Hall** (tier 2): two-storey hall with alloy hull base, stable
  bay door, herb racks, bell tower with gold finial, roof condenser tank.

Sculta renders viewed during the build: `artifacts/art_work/houses/house_*_final.png`
(untracked scratch).

### 2.2 Fold door for imported models (`game/core/world/dress_merge.gd`)

`DressMerge.merge_imported(root, min_group)` folds an IMPORTED static model
tree into one mesh per (parent, material, visual state), named leaves
included. `merge_under` and `merge_imported` share one body (`_merge_tree`);
the only difference is `include_named`. Skinned meshes, multi-surface meshes,
collider hosts and visual state keep the same law as `merge_under`; a named
leaf below `MIN_GROUP` stays. `test_dress_merge` gained legs L (named leaves
fold under `merge_imported`), L2 (`merge_under` still leaves the same named
leaves untouched), L3 (a skinned or multi-surface named mesh never folds) and
L4 (a lone named leaf stays).

### 2.3 HousingService mount (`game/core/services/housing_service.gd`)

- `_mount_model(host, model_id)` resolves `DataService.get_model`, loads
  `asset_path` when it exists, and mounts it through `_mount_scene`.
- `_mount_model_from_path(host, path)` does the same for `HouseData.model_path`
  (no ModelData record needed; scale 1.0).
- `_mount_scene(host, packed, model_scale)` instantiates the GLB under a
  child `ModelRoot`, applies `model.scale` when not 1.0, then calls
  `DressMerge.merge_imported(root_node)`.
- `_mesh_aabb_under(host)` takes the union AABB of every mesh under the host in
  host-local space; `_attach_station_collider(node, aabb)` builds the station's
  one `BoxShape3D` from it (sides never under 0.2 m).
- `_build_station_node`: when the furnishing model resolves, the node mounts
  the folded model and a collider box sized from the folded mesh AABB; the old
  1 x 1 x 1 placeholder box is kept only when no model resolves (fallback).
- `_build_house_node`: when `model_path` resolves, the house mounts the folded
  `ModelRoot` and the wall/floor/roof pieces become collision-only (no box
  meshes). The layout collision law stays: doorway open, front wall solid, two
  roof slabs. A tier whose wall is not taller than its door (Claim: floor 0.15
  + wall 2.0 = 2.15 m top against a 2.15 m door top) now omits the lintel
  piece instead of building a zero-height box (pre-existing negative-height
  lintel fixed). No model resolves -> the procedural box house draws as before.

## 3. Receipts (headless gates and probes)

- **New probe `game/tests/probe_housing_models.gd`** (in the `[world]` set):
  **65 passed, 0 failed**. Legs: each tier resolves `HouseData` +
  `ModelData`, `model_path` names the same GLB, `ModelData.validate()` clean,
  provenance present, GLB is static (no `Skeleton3D`/`AnimationPlayer`), base
  on y = 0, model covers the record footprint (4.0 x 4.0 -> 4.14 x 4.39;
  6.0 x 6.0 -> 6.81 x 6.80; 8.0 x 7.0 -> 8.90 x 8.27); the built node mounts
  `ModelRoot` with one mesh per material; doorway open at chest height; front
  wall beside the door solid; two roof slabs; collision body count 6 + 2
  (Claim) / 7 + 2 (Cottage, Hall).
- **Fold counts:** houses 24 parts -> 4 meshes, 23 -> 6, 27 -> 7 (74 parts
  -> 17 draws). Stations: anvil `furn_anvil_iron` 6 -> 2 (collider box
  0.89 x 0.93 x 0.55), forge `furn_forge_coal` 17 -> 8 (1.48 x 1.69 x 0.80),
  workbench `furn_workbench_oak` 15 -> 8 (1.70 x 0.98 x 0.80), cauldron
  `furn_cauldron_brew` 15 -> 6 (0.94 x 0.89 x 0.84); each collider box equals
  the folded mesh AABB; each node keeps its metadata and the
  `placed_stations` group. Fallback leg: a station with no model still gets
  the 1 x 1 x 1 placeholder box. Whole furnishing wave (11 props): 148 parts
  -> 69 draws.
- **`game/tests/test_dress_merge.gd`**: PASSED (legs A-L4, including the four
  new imported-model legs).
- **`game/tests/test_model_lod.gd`**: record count pin 84 -> 87 (three house
  props added), comment updated.
- **`game/tests/test_data_naming_lint.gd`**: 79 passed, 0 failed.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK (798 declared, 835
  runnable, 38 pinned `[untriaged]`).
- `godot --headless --path game --import`: exit 0 (no new errors).
- `npx -y tsx scripts/sync_godot_data.ts`: exit 0; `src/data/godot_data.json`
  re-synced (models 87).
- Runner note: a combined runner call
  (`test_dress_merge test_model_lod test_data_naming_lint test_house_catalog
  test_housing_plot test_housing_mount_pass12 probe_placeable_stations
  test_item_catalog -j 2`) gave 6 passed and 2 failed; the two failures
  (`test_dress_merge`, `test_data_naming_lint`) were only the runner being
  unable to write `/tmp/syn_<name>.log` (file owned by another session's
  uid). Direct runs of both tests passed (logs in
  `artifacts/art_work/t096/`).

## 4. Rendered frames (in-engine look receipt)

New pixel receipt `game/tests/probe_housing_frames.gd` (pinned in
`[untriaged]` with a reason: it needs a GL stack). It boots the real
`DataService` and `HousingService` autoloads, builds the real housing nodes
through `_build_house_node` and `_build_station_node` on a daylight stage
(sky colour, grass ground, sun + front fill, camera FOV 60, 1280 x 720,
Vulkan llvmpipe under Xvfb), and takes an A/B pair per view: node hidden
(baseline) then node shown. The changed-pixel share proves the model draws
ink; the saved PNG is the frame a camera sees.

Result: **16 passed, 0 failed**.

| View | Folded meshes | Pixels changed (sampled, > 0.05 RGB sum) | Frame |
|---|---|---|---|
| Claim Tent (`house_claim`) | 4 | 7.51% | `T096-SYN-MMETX-claim.png` |
| Timber Cottage (`house_cottage`) | 6 | 9.95% | `T096-SYN-MMETX-cottage.png` |
| Machine-Hull Hall (`house_hall`) | 7 | 10.18% | `T096-SYN-MMETX-hall.png` |
| Stations row (anvil, forge, workbench, cauldron) | 4 of 4 mount `ModelRoot` | 9.69% | `T096-SYN-MMETX-stations.png` |

![Claim Tent in-engine](T096-SYN-MMETX-claim.png)
![Timber Cottage in-engine](T096-SYN-MMETX-cottage.png)
![Machine-Hull Hall in-engine](T096-SYN-MMETX-hall.png)
![Station props in-engine](T096-SYN-MMETX-stations.png)

What the viewed frames show: the tent with its open doorway, bedroll, lantern
and teal clasp; the cottage with moss roof, chimney, lit window with flower
box and the teal conduit bollard; the hall with the timber upper storey, alloy
hull base, stable bay door, herb racks, bell tower and gold finial, plus the
roof tank; the four stations as a row (black anvil on a timber block, stone
forge with glowing orange coals, oak workbench with tools, black cauldron with
green brew and firewood). Materials and vertex colours survive the fold: each
folded mesh draws with its own material override.

Local run recipe (scratch, untracked): `artifacts/art_work/t096/run_frames.sh`
runs the probe inside `unshare -rm` with staged Xvfb + Mesa lavapipe
(`/tmp/t096gl/root`) and a bind-mounted `/usr/bin` (for `xkbcomp`) and
`/usr/share` (for `xkb` data), because the sandbox has no Xvfb, no Mesa and
no root.

## 5. Web preview check (cloud browser)

- `sh scripts/export_clients.sh --web-only` built `web/game.pck` (36,913,536 B)
  from this tree; `web/game.wasm` (38,820,072 B) came from
  `https://synmergia.creadev.org/game/game.wasm`. The tracked
  `web/game.pck.hash` stayed unchanged.
- A scratch static server (`artifacts/art_work/t096/serve_web.mjs`, untracked)
  served `web/` on port 3002 with `Cross-Origin-Opener-Policy: same-origin`
  and `Cross-Origin-Embedder-Policy: require-corp`; the page was opened in the
  Freebuff cloud browser through the chat's dev-server hostname
  (`crossOriginIsolated: true`, `window.SynmergiaAgent` present).
- Driven through the in-page agent wire (`window.SynmergiaAgent.act` by
  handle, `observe` to read state): Main menu -> "Start playing" -> Login ->
  "Continue offline" -> Lobby -> "Create New" -> "Choose Akkan" -> "Play
  Attacker" -> "Enter World" -> `GlobeWorld`, `in_world: true`, player `Hero`
  (level 1, `akkan_attacker`, offline id `offline_82950`). The HUD shows the
  "Your House" minimap toggle. Screenshots: `artifacts/art_work/t096/preview_boot.png`
  (menu) and `artifacts/art_work/t096/preview_world.png` (in world beside the
  waystone, `Hero` visible, HUD on); the world loaded from the fresh pck with
  no script errors.
- Console: no GDScript or engine errors. The 404s are REST calls only
  (`/game/audio?s=...`, `/game/models?s=...`, `/game/terrain?tile=...`) and
  the connection refusals are the WebSocket / localhost sidecars that the bare
  static server does not run. The client continues in offline mode.
- Limit of this check: a fresh offline hero starts with 500 gold; a plot
  costs 2500 and `house_claim` costs 250000, and the static server has no
  backend to grant gold. So the browser session could not buy a plot or build
  a house; the authored models in the web export were not opened there. The
  look receipt for the models is the in-engine frame probe in section 4.

## 6. Not verified / limits

- No browser frame shows a placed house or station (reasons above). The
  web run proves the export builds from this tree, boots and reaches the
  world without script errors.
- The frames use a fixed daylight stage, not the live sky and zone lighting.
- The procedural box-house and placeholder-box code paths still exist for
  records without a model; only the no-model station fallback was exercised
  by the probe.
- Houses carry no LOD chain (`_lod1`) yet; each tier is 328-764 triangles and
  4-7 folded meshes, so the LOD win is small at these counts.
- The eleven furnishing GLBs are still mounted only on placed functional
  stations and on whatever other code names them; the decorative furnishings
  inside houses are painted parts of the house GLBs, not separate props.
