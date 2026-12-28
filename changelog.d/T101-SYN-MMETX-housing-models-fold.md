### Added

- **Three authored house-tier models (T101-SYN-MMETX).** Sculta sources
  `game/data/art/src/house_<tier>/house_<tier>.sculta` build
  `game/data/models/props/house_{claim,cottage,hall}.{glb,tres}` (`kind = 1`
  PROP, scale 1.0, provenance source / generator sculta 0.4.7 / license MIT,
  clean sculta lint, watertight parts, pivot at the base centre, front on
  Godot +Z). Claim Tent 24 parts / 4 materials / 328 triangles / 57,228 B;
  Timber Cottage 23 / 6 / 348 / 56,836 B; Machine-Hull Hall 27 / 7 / 764 /
  77,640 B. `game/data/houses/house_{claim,cottage,hall}.tres` now set
  `model_path` to their GLB (the seam `house_data.gd` declared). The model
  registry holds 87 records.
- **`DressMerge.merge_imported(root, min_group)`** in
  `game/core/world/dress_merge.gd` folds an imported static model tree (a
  mounted GLB prop or house body) into one mesh per (parent, material,
  visual state), named leaves included. `merge_under` and `merge_imported`
  share one body (`_merge_tree`, `include_named`); the procedural door still
  treats a name as a reference handle. Skinned meshes, multi-surface meshes,
  collider hosts and visual state keep the same law; a lone named leaf stays.
  `test_dress_merge` legs L / L2 / L3 / L4 pin both doors.
- **Probe `game/tests/probe_housing_models.gd`** (in the `[world]` set): 65
  passed, 0 failed. Each tier's record and GLB (static, base on y = 0,
  covers the footprint), the built house node (folded `ModelRoot`, open
  doorway at chest height, solid front wall, two roof slabs, collision
  bodies), each functional station (folded model, collider box = folded mesh
  AABB), the no-model placeholder fallback, and the whole furnishing wave.
- **Pixel receipt `game/tests/probe_housing_frames.gd`** (pinned in
  `[untriaged]`; needs a renderer): builds the real housing nodes and takes
  A/B frames (hidden baseline vs shown) at 1280 x 720. 16 passed, 0 failed;
  frames `labs/reports/T101-SYN-MMETX-{claim,cottage,hall,stations}.png`.

### Changed

- **Placed stations draw their furnishing model.** `HousingService._build_station_node`
  mounts the furnishing's `ModelData` GLB folded per material under a
  `ModelRoot` child and sizes the station's one `BoxShape3D` from the folded
  mesh AABB (sides never under 0.2 m). No model resolves -> the old 1 x 1 x 1
  placeholder box and mesh stay. Fold counts: anvil 6 -> 2 (collider
  0.89 x 0.93 x 0.55), forge 17 -> 8 (1.48 x 1.69 x 0.80), workbench 15 -> 8
  (1.70 x 0.98 x 0.80), cauldron 15 -> 6 (0.94 x 0.89 x 0.84); the eleven
  furnishing props fold 148 parts -> 69 draws.
- **Built houses draw their authored tier model.** `HousingService._build_house_node`
  mounts `HouseData.model_path` folded per material when it resolves and
  keeps the wall/floor/roof pieces as collision-only bodies (no box meshes).
  Houses fold 24 -> 4, 23 -> 6 and 27 -> 7 meshes (74 parts -> 17 draws). No
  model resolves -> the procedural box house draws as before. A tier whose
  wall is not taller than its door (Claim) now omits the lintel collision
  piece instead of building a zero-height box.
- `HousingService` helper additions: `_mount_model` (ModelData record),
  `_mount_model_from_path` (HouseData path), `_mount_scene` (child
  `ModelRoot`, scale, fold), `_mesh_aabb_under`, `_attach_station_collider`.
- `test_model_lod` record count pin 84 -> 87; `game/data/models/README.md`
  lists the three house records; `labs/art-tooling.md` notes the third
  sculta wave; `src/data/godot_data.json` re-synced.

### Not verified

- The web preview run (fresh `web/game.pck` from this tree, cloud browser via
  the chat dev-server hostname) booted to the world through the offline path
  with no script errors, but a fresh offline hero has 500 gold, a plot costs
  2500 and `house_claim` 250000, and the static preview server has no
  backend, so no house or station was placed in the browser. The look
  receipt is the in-engine frame probe under Vulkan llvmpipe (fixed daylight
  stage, not live sky/zone lighting).
- The procedural box-house path for records without a model still exists
  and was not re-rendered; only the no-model station fallback is probed.
- House tiers carry no LOD chain yet (328-764 triangles, 4-7 folded meshes).

### Fixed

- **Live globe housing placement (T101 live pass).** The real client showed
  the demo plot unpurchasable beside its own yard ("No plot nearby." / "No
  purchasable plot here."): `globe_world._build_globe_housing` registered the
  planet-relative surface point instead of the world-frame centre (the world
  root carries the floating-origin rebase). It now registers
  `world_root.global_position + surface` and passes the plaza direction as
  the plot's `facing`; `_maybe_shift_world` calls the new
  `HousingService.shift_world_origin(-offset)` so stored centres move with
  the rebase.
- **Houses and stations stand upright on the planet.** `HousingService`
  places plot nodes in a plot frame: parent = the `world_root_main` node,
  +Y = surface up at the plot centre, +Z = the plot's facing (house door and
  station yard face the plaza); planar trees (probes) keep the scene parent
  and identity basis. `_spawn_at` seats each node at `centre + basis *
  offset` (`_seat_node`, `_plot_frame`).
- **Stations stand in the front yard.** `place_station` seats stations 1.5 m
  in front of the built tier's front wall at +1.8, +3.3, -1.8, -3.3 m off
  the door path (`_station_yard_seat`, `_free_station_slot`; freed seats are
  reused), `build_house` re-seats existing stations for the built tier
  (`_reseat_stations`), and `remove_station` finds nodes through
  `_find_placed_node` (world root, current scene, root).
- **Chat routes for `/placestation` and `/removestation`** added to
  `ChatService._handle_command` (the service already handled them; typing
  them fell through).
- **Tests and receipts.** `test_housing_plot` leg K (globe frame, yard
  seats, free-slot reuse, rebase, removal lookup): 63/63.
  `probe_placeable_stations` walk-up leg now stands at the placed bench in
  the yard (25 checks). `probe_housing_frames` re-run: 16/0, ink unchanged.
  Live client frames (native Vulkan client, fresh profile per tier:
  `/plotinfo` -> `/buyplot` -> `/buildhouse` -> `/placestation` x 4 -> `/see`,
  plus live `/removestation` + re-place on Hall):
  `labs/reports/T101-SYN-MMETX-live-{claim,cottage,hall}.png` and
  `...-close.png`.
