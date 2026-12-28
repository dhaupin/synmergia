# T097-SYN-VGPMP -- the 8 remaining T096 wins: built, plus the tier lookup fix that makes them engage

Task key: `T097-SYN-VGPMP`. Continues
[`T096-SYN-85PKE`](./T096-SYN-85PKE_PERF_NEXT20.md) (top 20 next wins; 11
built, 8 ranked for next) and the performance line of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md).

Six workers ran in parallel (boot compile, clipmap primitives, dress merge,
sky lights, render controls, actor LOD) and merged in the shared tree; the
main thread fixed the two-tier lookup bug the preview exposed, fixed one
NPC stand gate, added the perf-ceiling guard, ran the combined test batch,
exported the web pack and drove the shipped client in the Freebuff cloud
preview at a 1024x693 viewport that selects MEDIUM.

## 1. Where T097 started (HEAD `ba53d5e6`, headless globe boot, 3 frames)

```
nodes 3,567  meshes 914  mesh tris 862,193  distinct materials 309
MultiMesh 168 batches / 39,186 instances / 2,096,478 tris
  Wildflower 4 batches x ~4,700 inst x 70 tris = 1.32M   (bloom = _shared_stone_mesh, SphereMesh 7x4)
  WildflowerStem 4 batches x ~4,700 inst x 36 tris = 0.68M (stem = _unit_cyl, 6-seg capped cylinder)
  _shared_sphere default 64x32 SphereMesh = 4,224 tris per detail leaf
lights 16 (4 Directional + 12 Omni; MoonLight energy 0 still visible; 12/12 Omni no distance fade)
SkySigns 13 nodes / 12 MeshInstance3D / 24 tris
PlazaSkirt 41 meshes (118,512 mesh tris) + 30 MultiMesh  BiomeLandmarkDress 19 meshes (60,024)
WorldRoot direct children 55; 8 auto-named roots hold 56 meshes (22,134 tris, 58 materials)
autoload compile closure 350 files / 141,863 lines; stub compile median 10,411 ms
```

## 2. The 8 remaining wins

| # | Win | Status | Receipt |
|---|---|---|---|
| 1 | Autoload compile at boot | BUILT | closure 350 files / 141,863 lines -> 318 / 122,680 (-13.5%); stub compile median 10,411 -> 8,705 ms (-16.4%) |
| 2 | Clipmap MultiMesh primitive audit | BUILT | MultiMesh tris 2,096,478 -> 344,000 (-83.6%); bloom 70 -> 8 tris, stem 36 -> 6; `_shared_sphere` 4,224 -> 80, `_shared_cyl` 768 -> 48 |
| 3 | Idle lights | BUILT | 12/12 Omni distance fade; MoonLight/BounceLight/VillageFill hidden at energy 0; noon active lights 10 of 16, zero-energy visible 0 |
| 4 | WorldRoot/`<auto>`, PlazaSkirt, BiomeLandmarkDress | BUILT (partly) | PlazaSkirt 41 -> 19 meshes, BiomeLandmarkDress 19 -> 15, ShoreTideline 8 -> 6 (-28 draws); `<auto>` roots are live enemies/guards -> actor LOD instead |
| 5 | Actor LOD chains | BUILT | 50 new `_lod1.glb` (18 NPC + 32 enemy): tris 21,358 -> 12,962 (-39.3%), bytes -15.4%; registry chains 3 -> 53; enemy + NPC consumers |
| 6 | Render scale / max fps / glow by tier | BUILT | web MEDIUM render scale 0.8 (was 1.0), LOW 0.6 + 30 fps cap, glow/SSAO follow the band; plus the catalog key fix that makes tiers engage |
| 7 | Tiny draws + prop_layer minting dedupe | BUILT | stars 12 MeshInstance3D / 12 draws -> 1 MultiMesh draw; 0 per-node materials minted (27 cached materials for 260 leaves) |
| 8 | Perf-ceiling guard in `test_perf_receipt` | BUILT | 6 H legs pin nodes / meshes / batches / instances / materials / batched tris; 14 passed |

## 3. What changed

**Boot compile (autoload closure).** The 112 autoloads compiled 350 files
(141,863 lines) because heavy autoloads preloaded UI and backend scripts they
do not need at boot. Deferred to first use: MenuManager, ChatUI, ShopUI,
SkillAcademyUI, BlacksmithUI, HUD layer, combat log, UI panel, arena
instance, touch HUD (`input_manager`, `dialog_service`, `player_manager`,
`npc_entity` lazy helpers, `game_manager._has_open_overlay` finds the
MenuManager node by scene name); `guard.gd` (housing), `arena_instance.gd`
(bout host), `waypoint_beacon.gd`, `SkillIntentGate` (combat), agent body
gate, Postgres/Redis stores (adapter factory). `game/adapters/registry.gd`
dropped two unused preloads. `test_autoload_audit.gd` gained a gate leg:
closure lines <= 129,000 and 9 UI screens absent from the closure (303 files
/ 118,604 lines measured, 13 passed). Cold stub compile (7 interleaved paired
rounds): before 10,411 median, after 8,705 median; after faster in 6 of 7
rounds (quiet-host rounds 6,161 -> 5,850 and 5,642 -> 4,387 ms).

**Clipmap primitives (`game/core/world/prop_layer.gd`).** `_batch_wildflower_details`
now batches a dedicated `_wildflower_bloom_mesh()` (8-tri octahedron, same
unit AABB, smooth normals) and `_wildflower_stem_mesh()` (6-tri 3-sided open
tube) instead of the shared 70-tri stone sphere and 36-tri capped cylinder;
the foliage shader is `cull_disabled` and reads no UV, so both read the same
wind/shrink law. `_shared_sphere` (default 64x32 SphereMesh, 4,224 tris) is
now 8x4 (80 tris); `_shared_cyl` (default 64 sides x 4 rings) is now 8x1
(48 tris). `test_prop_flora_round12` (R4j) and `test_prop_batch` (B7e) pin
the two wildflower meshes and the cached materials. MultiMesh bill
2,096,478 -> 344,000 tris (measured 3 frames after boot: 344,000 tris across
172 batches / 39,220 instances); whole globe mesh tris 862,193 -> 678,229.

**Prop minting dedupe (`prop_layer.gd`).** The 10 per-instance detail
builders (`_build_flower`, `_build_mushroom`, `_build_mycelium`, `_build_shell`,
`_build_wrack`, `_build_cattail`, `_build_bush`, `_build_ore`, `_build_cactus`,
`_build_fern`) no longer call `StandardMaterial3D.new()` per leaf: they use
the file's shared `_mat_bucket` cache, `_detail_ore_material()`,
`_mycelium_site_material(col)` and a cached `_mycelium_disc(r)`. Probe: 22
kinds x 20 placements = 440 placed nodes, 260 leaf meshes -> 27 unique leaf
materials, 0 minted per node. `MaterialShare` stays as the backstop.

**Dress merge (`game/core/world/dress_merge.gd`, `detail_garnish.gd`,
`globe_world.gd`).** `WorldRoot/<auto>` turned out NOT to be static dress:
the 8 auto-named roots are 4 live enemies (1 mesh each) and 4 live guards
(13 meshes each: `BodyPlaceholder` + named gear parts). They were left to
the actor side. `PlazaSkirt` and `BiomeLandmarkDress` were not folded because
`DressMerge.merge_under` keys groups by parent and each placed wrapper holds
one leaf per material. New `DressMerge.fold_leaves(root, min_group)` groups
auto-named static leaves ACROSS wrappers by `(material, visual state)`,
adds the merged node to the first member's wrapper (`MergedDressN`,
`merged_from` meta), re-bases the other wrappers' leaves, and stays
idempotent; named handles, skinned leaves and odd cull states stay. Wired
for `PlazaSkirt` + `ShoreTideline` (`detail_garnish.gd`) and
`BiomeLandmarkDress` (`globe_world._dress_biome_landmarks`); gates N1-N6 in
`test_dress_merge`. Result: PlazaSkirt 41 -> 19 meshes (-22 draws),
BiomeLandmarkDress 19 -> 15 (-4), ShoreTideline 8 -> 6 (-2): 28 draws saved,
nodes -28, tris unchanged by the fold.

**Sky lights (`sky_law.gd`, `sky_moon.gd`, `sky_sun.gd`, `starter_village.gd`,
`harbor_lights.gd`, `village_props.gd`, `waystone.gd`, `ancient_door.gd`,
`globe_world.gd` light functions).** `SkyLaw.fade_omni(light, begin_m=-1,
length_m=-1)` sets Light3D distance fade (begin = the lamp's own `omni_range`,
length = range / 2), so output inside the range does not change. Applied to
all 12 Omni lights (RuneHalo, DungeonPortal, ConcordSinkShrine, NightLamp,
VillageFill, HarborHeadLamp, HarborLamp, ForgeGlow, the four buoys/beacons).
`MoonLight` starts hidden and hides when its energy is 0; `BounceLight`
hides at 0; `VillageFill` hides when the sky law energy is 0. Noon-pin probe:
16 lights, active 10, zero-energy visible 0 (before: 1 zero-energy light
visible; 0/12 Omni with distance fade). Gate legs in `test_night_visibility`,
`test_village_look`, `test_globe_concord_loop`.

**Sky sign tiny draws (`sky_sign_renderer.gd`).** The 12 separate star
`MeshInstance3D` nodes and 12 materials are now one `MultiMeshInstance3D`
named `Stars` (12 instances, one quad mesh, one shared material, billboard
kept, generous `custom_aabb`), one draw instead of 12; `_arrange` writes
instance transforms and `visible_instance_count`; hidden stars cost no
instances. SkySigns subtree: 13 nodes / 12 meshes / 12 draws -> 2 nodes /
0 MeshInstance3D / 1 MultiMesh / 1 draw, 24 tris unchanged. Note: the
per-star pulse phase was dropped with the shared material (one constellation
breathes together).

**Render controls (`graphics_service.gd`, `quality_tier.gd`,
`test_graphics_service.gd`, `probe_world_atmosphere.gd`).** Three gaps
closed: (a) `_apply_environment_flags()` used to write `glow_enabled = _bloom`
and `ssao_enabled = _ambient_occlusion` over the look `SkyLaw.build_environment()`
authored; now glow = switch AND tier != LOW, SSAO = switch AND tier == HIGH,
reported in `applied_state()["glow"/"ssao"/"quality_tier"]`. (b)
`render_scale_for(tier, row_scale, is_web)` caps the web client at its
auto-selected band's own ladder row (MEDIUM 0.8, LOW 0.6; the default
account "high" row used to render 1.0 in a 1280x720 browser); desktop
unchanged. (c) `max_fps_for(tier, wanted, is_web)`: web LOW capped at
`WEB_LOW_MAX_FPS = 30`, a lower player value wins. Applied: web MEDIUM ->
`scaling_3d_scale = 0.80`, 60 fps; web LOW -> 0.60, 30 fps; glow/SSAO LOW
false/false, MEDIUM true/false, HIGH true/true.

**Tier lookup bug fixed (main thread: `quality_tier.gd`, `data_service.gd`,
`test_quality_tier.gd`).** The quality records ship as `q_low` / `q_medium` /
`q_high` (`.tres` ids) while `QualityTier` names the bands `low` / `medium` /
`high`; `DataService.load_quality()` did `_quality.get(tier)`, always missed,
and fell back to HIGH on every client. New `QualityTier.catalog_key(catalog,
tier)` is the one door (plain key, else `q_<tier>`); `load_quality()` reads
through it. Browser boot log before (T096 pack, 1024x693): `running 'high'
(1024x693)`; after (T097 pack, 1024x693): `running 'medium' (1024x693)`.
Gate legs A4b in `test_quality_tier`. Every tier law (density band,
anisotropy, shadow distance, glow/SSAO, web render scale, web LOW fps) was
dormant before this fix.

**Actor LOD (`scripts/gen_model_lod.py`, `game/data/models/**`,
`enemy.gd`, `npc_entity.gd`, `test_model_lod.gd`).** `gen_model_lod.py`
gained an actor path (`decimate_actor`): skinned or multi-part GLBs route to
per-part vertex clustering (same 30-degree normal-group rule, flat faces
stay flat, parts under `--prune-below` drop, skeleton/skin/inverse binds/
materials/clips kept); the static single-mesh path is unchanged
(regenerating `marker_concord_stone_lod1.glb` is byte-identical). 50
variants built with `--grid 16 --prune-below 0.12`: 18 NPCs and 32 enemies
(31 skinned kit bodies + the training dummy); tris 21,358 -> 12,962
(-39.3%), bytes 2,670,132 -> 2,259,432 (-15.4%), every file smaller than its
base, per-model cuts 12.5% to 62.4%. 50 ModelData records gained
`lod_asset_paths` + `lod_distances = round(longest bbox side / 0.08)` m
(9-30 m, median 20); player bodies stay single-level (276 tris, always
beside the camera). `enemy.gd` mounts missing levels, asks the stream for
variants, copies scale, remembers each variant's AnimationPlayer and syncs
the shown clip/time on switch and on clip change; `npc_entity.gd` mounts the
same chain (`BodyFinish`, `SkinMerge`, yaw, scale) and switches each physics
frame, exposing `current_model_lod_level()`. Registry: 53 shipped chains.
`test_model_lod` pins 53 and adds NPC source + mounted swap legs (401 passed,
0 failed); `test_enemy_body_mount` E1, `test_skin_merge` M and `test_npc_stand`
W4 count the shown `ModelRootLOD<n>` root as the body; `game/data/models/README.md`
documents the actor tool path.

**Perf ceiling (`game/tests/test_perf_receipt.gd`).** Section H adds six
asserted ceilings with the measured after value and the pre-T097 bill named:
nodes <= 4,100 (pre-T097 5,445), meshes <= 1,000 (pre 919), MultiMesh
batches <= 230, instances <= 44,000, materials <= 350 (pre 366-388), and
batched triangles <= 480,000 (pre-T097 2,095,068; measured 348,356 via new
`_batch_tris`). 14 passed, 0 failed.

## 4. Re-measured: headless globe boot A/B (same probe, 3 frames)

| metric | T097 start `ba53d5e6` | T097 after | delta |
|---|---|---|---|
| nodes | 3,567 | 3,683 | +116 (25 mounted LOD chains, minus 28 folded dress nodes / 11 sky sign nodes) |
| meshes | 914 | 900 | -14 |
| mesh triangles | 862,193 | 678,229 | -183,964 (-21.3%) |
| distinct materials | 309 | 323 | +14 (LOD variants / streamed) |
| MultiMesh batches / instances | 168 / 39,186 | 172 / 39,220 | +4 / +34 (streamed chunks) |
| MultiMesh triangles | 2,096,478 | 344,000 | -1,752,478 (-83.6%) |
| lights (active at noon pin) | 16 (15 active) | 16 (10 active) | -5 active |
| lights with distance fade | 0 of 12 Omni | 12 of 12 Omni | +12 |
| SkySigns nodes / meshes / MultiMeshes | 13 / 12 / 0 | 2 / 0 / 1 | 12 draws -> 1 |
| PlazaSkirt meshes / tris | 41 / 118,512 | 19 / 7,416 | -22 draws, -93.7% tris |
| BiomeLandmarkDress meshes / tris | 19 / 60,024 | 15 / 10,158 | -4 draws, -83.1% tris |
| `WorldRoot/<auto>` roots / meshes / tris | 8 / 56 / 22,134 | 8 / 56 / 24,856 | live enemies + guards (LOD variants add hidden meshes) |

Canonical draw bill at the `test_perf_receipt` seat (120 frames):
nodes=3,695 meshes=901 multimeshes=180 instances=39,286 materials=313,
batch tris=348,356 (pre-T096 `2ccc6943` direct run: nodes=5,445 meshes=919
multimeshes=191 instances=39,409 materials=366).

Web exports (both with `world/sky_phase=0.25` noon pin): T096 pack
31,226,588 B -> T097 pack 31,241,324 B (+14,736 B, the 50 `_lod1.glb`
variants and scripts); `game.wasm` 38,820,072 B unchanged.

Boot compile: stub closure compile median 10,411 -> 8,705 ms (-16.4%);
closure 350 files / 141,863 lines -> 318 / 122,680 (-13.5%). The real
project's boot wall time stayed host-noise (28-31 s under load in both).

## 5. Freebuff cloud preview at a MEDIUM-tier viewport (1024x693)

The chat preview host serves the exported pack on port 3003 (COOP/COEP,
`/game/models`, `/game/audio`, `/game/terrain` streamed from the repo). The
panel tab is 416 px wide (LOW band), so a 1024x693 page (709,632 px, the
MEDIUM band) was opened in the preview browser and driven through the
in-page agent hooks (`window.SynmergiaAgent.observe/act/perf`): Start
playing -> Continue offline -> Create New -> Choose Human -> Play Warrior ->
Enter World (`in_world: true`, Hero, frame 169-195). T096 pack first, then
T097 pack, same viewport and same journey:

| 1024x693, in world, settled | T096 pack | T097 pack | delta |
|---|---|---|---|
| boot log tier | `running 'high' (1024x693)` | `running 'medium' (1024x693)` | tier lookup fixed |
| draw_calls | 893 | 723 | -170 (-19.0%) |
| primitives | 7,865,859 | 2,466,197 | -5,399,662 (-68.6%) |
| nodes | 4,211 | 4,409 | +198 |
| objects | 26,153 | 32,072 | +5,919 |
| video_mem_mb | 81.07 | 87.26 | +6.19 MB |
| fps (software GL) | 1 | 1 | not a performance claim |

Both T097 samples were identical across 55 s (fully settled). Caveats: the
T096 pack booted the HIGH band because of the `q_` catalog key bug, so the
draw/primitive cut mixes T097 code wins (wildflower 70 -> 8 tris, stem 36 ->
6, shared sphere/cylinder segments) with the now-engaging MEDIUM density
band (grass 0.7, detail 0.75, tree 0.85, stone 0.75). The T097 page ran
longer and held more streamed chunks resident, so nodes / objects / video
memory are not a like-for-like VRAM comparison. fps read 1 under the
software renderer in both (no fps claim).

## 6. Verification

- One runner batch of 101 tests: 94 passed on the first pass. The 4 red
  lines were 3 stale-log permission artifacts (`test_housing_plot`,
  `test_housing_mount_pass12`, `test_model_lod`: `/tmp/syn_test_*.log` owned
  by another uid, the runner cannot overwrite them) and one real gate,
  `test_npc_stand` W4 (all 17 NPCs read "no visible mesh" because a far NPC
  now draws `ModelRootLOD1` instead of `ModelRoot`). W4 now counts the shown
  `ModelRootLOD*` root's visible meshes, the same fix as
  `test_enemy_body_mount` E1; `test_npc_stand` passes. Direct runs of the
  three blocked tests: `test_housing_plot` 50/50, `test_housing_mount_pass12`
  20 passed / 0 failed, `test_model_lod` 401 passed / 0 failed.
- `test_perf_receipt` with the new ceiling section: 14 passed, 0 failed.
- `test_quality_tier`, `test_admin_data_census`, `test_graphics_service`
  after the catalog key fix: 3 passed, A4b legs ok.
- `godot --headless --path game --import` exits 0.
- Gates: `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`,
  `sh scripts/godot_test_runner.sh --lint-sets`.
- First CI run on `a1038cce`: g1 red `probe_model_lod_switch` (the
  no-chain control `enemy_wolf` gained a chain in T097; the control is now
  the `waystone` prop: 42 passed, 0 failed), g2 red `probe_ancient_loop`
  (read the removed `sky._stars`; now reads the `Stars` MultiMesh:
  `9 of 12-star pool`, exit 0), g3 red `test_horde_configs` (passes locally
  3/3: 72 passed, 0 failed, 28 s; flaky under CI load). g4, plan, links,
  check, web export and Cloudflare Pages were green on run 1. Run 2 on
  `3887d978`: all 9 checks green (g1-g4, plan, links, check, web export,
  Cloudflare Pages).

## 7. Not verified / caveats

- No GPU fps measurement. Preview ran under the software renderer (fps 1)
  and a screenshot timed out under it in T096, so no frame was viewed: the
  octahedron wildflower bloom, the 3-sided stem, the one-MultiMesh star
  constellation (billboard facing and the loss of the per-star pulse phase)
  and the hidden zero-energy lights were checked by geometry counts and
  look tests, not by eye.
- The 50 actor `_lod1` variants have no rendered look frame; silhouette
  fidelity is by the clustering/prune rule and the imported structure probe.
- The preview pair mixes the tier fix with the T097 code wins (see section
  5); the clean before/after is the headless probe and `test_perf_receipt`.
- The real boot wall time is host noise; the boot evidence is the cold stub
  closure compile (median, 7 paired rounds) and the structural closure cut.
- `test_autoload_audit`'s class_name scan reads only the first 20 lines per
  file (pre-existing), so it undercounts a few class-name edges vs an
  external scan (303 files / 118,604 lines vs 318 / 122,680).
- `globe_moon.gd` still sets its own `glow_enabled = true` directly (not the
  globe world; out of scope).
- ModelStreamService streams the actor `_lod1.glb` files on demand (~2.26 MB
  across all 50, only for models that spawn).
