### Added

- **Autoload closure gate (T097-SYN-VGPMP).** `game/tests/test_autoload_audit.gd`
  adds closure legs: autoload compile closure <= 129,000 lines and 9 UI
  screens absent from the closure (measured 303 files / 118,604 lines).
- **Dress leaf fold (`game/core/world/dress_merge.gd`).**
  `DressMerge.fold_leaves(root, min_group)` folds auto-named static leaves
  across wrappers by material + visual state; wired for PlazaSkirt
  (41 -> 19 meshes), BiomeLandmarkDress (19 -> 15) and ShoreTideline
  (8 -> 6): 28 draws saved. Gates N1-N6 in `test_dress_merge.gd`.
- **Web render controls by tier (`game/core/services/graphics_service.gd`).**
  `render_scale_for(tier, row_scale, is_web)` caps the web client at its
  band row (MEDIUM 0.8, LOW 0.6); `max_fps_for` caps web LOW at 30 fps;
  glow = bloom switch AND tier != LOW, SSAO = AO switch AND tier == HIGH;
  `applied_state()` gains `quality_tier`, `glow`, `ssao`.
- **Quality tier catalog key (`game/core/world/quality_tier.gd`,
  `game/core/services/data_service.gd`).** `QualityTier.catalog_key(catalog,
  tier)` maps `low`/`medium`/`high` to `q_low`/`q_medium`/`q_high`;
  `DataService.load_quality()` now uses it. Before, every client fell back
  to HIGH. Gate legs A4b in `test_quality_tier.gd`.
- **Actor LOD chains (`scripts/gen_model_lod.py`, `game/data/models/**`).**
  Actor path for skinned and multi-part GLBs; 50 new `*_lod1.glb` (18 NPC,
  32 enemy), tris 21,358 -> 12,962 (-39.3%), bytes -15.4%; 50 ModelData
  records gain `lod_asset_paths` + `lod_distances` (9-30 m). `enemy.gd`
  and `npc_entity.gd` mount and switch chains. `test_model_lod.gd` 401/0.
- **Perf ceilings (`game/tests/test_perf_receipt.gd`).** Section H pins
  nodes <= 4,100, meshes <= 1,000, MultiMesh batches <= 230, instances
  <= 44,000, materials <= 350 and batched triangles <= 480,000 (measured
  348,356; pre-T097 2,095,068).

### Changed

- **Boot compile closure (28 scripts deferred to first use).** Autoload
  compile closure 350 files / 141,863 lines -> 318 files / 122,680 lines
  (-13.5%); cold stub compile median 10,411 -> 8,705 ms (-16.4%). Deferred:
  menu manager, chat UI, shop UI, skill academy UI, blacksmith UI, HUD
  layer, combat log, UI panel, arena instance, touch HUD, guard, waypoint
  beacon, skill intent gate, postgres/redis stores, and related helpers.
- **Clipmap MultiMesh primitives (`game/core/world/prop_layer.gd`).**
  `_wildflower_bloom_mesh()` 8-tri octahedron (was 70-tri stone sphere),
  `_wildflower_stem_mesh()` 6-tri 3-sided tube (was 36-tri cylinder),
  `_shared_sphere` 8x4 (80 tris, was 4,224), `_shared_cyl` 8x1. MultiMesh
  bill 2,096,478 -> 344,000 tris (-83.6%). Gates in
  `test_prop_flora_round12.gd`, `test_prop_batch.gd`.
- **Detail material cache (`prop_layer.gd`).** 10 detail builders reuse
  cached materials instead of minting per leaf: 440 placements -> 0 minted,
  260 leaves -> 27 unique materials.
- **Idle lights (`SkyLaw.fade_omni`, `sky_moon.gd`, `sky_sun.gd`, world
  lights).** 12/12 Omni lights distance-fade (begin = own range, length =
  range / 2); MoonLight, BounceLight and VillageFill hide at energy 0;
  noon pin: 10 of 16 lights active, 0 zero-energy visible.
- **Star constellation one MultiMesh (`game/entities/sky_sign_renderer.gd`).**
  12 star MeshInstance3D / 12 draws -> one `Stars` MultiMeshInstance3D
  (1 material, 1 draw); per-star pulse phase dropped.
- **Skin and entity gates.** `test_npc_stand.gd` W4 counts the shown
  `ModelRootLOD*` root's visible meshes; `test_enemy_body_mount.gd` E1 and
  `test_skin_merge.gd` updated for LOD roots.
- **LOD and star probes.** `probe_model_lod_switch.gd` uses the `waystone`
  prop as its no-chain control (every actor record gained a chain in T097);
  `probe_ancient_loop.gd` reads the one-MultiMesh star pool
  (`_stars_mm.visible_instance_count`) instead of the removed `_stars`
  array.
