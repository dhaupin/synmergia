# T096-SYN-85PKE -- the next 20 performance wins: 11 built, 1 partly built, 8 ranked for next

Task key: `T096-SYN-85PKE`. Continues the performance line of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md) and follows
[`T082-SYN-HMRTD`](./T082-SYN-HMRTD_PERF_R0_RECEIPT.md) (receipt),
[`T084-SYN-93ZCQ`](./T084-SYN-93ZCQ_PROP_VIEW_CULL.md) (draw cull) and
[`T095-SYN-YJVGB`](./T095-SYN-YJVGB_MODEL_LOD_CHAINS.md) (model LOD chains).

Measure -> change -> re-measure -> gate. The work was split across six
parallel workers (menus, HUD, render tier, materials, web pack, boot data)
and merged in the main tree; the main thread fixed the account default that
kept MSAA on, ran the combined test batch, built the web packs, drove the
shipped client in the Freebuff cloud preview and wrote this report.

## 1. Where the bill stood (base `2ccc6943`, headless globe boot, 3 frames)

```
nodes 5,411  controls 3,555 (4 visible)  MenuManager nodes 2,401  HudLayer nodes 3,609
meshes 915  MultiMesh batches 169 (39,216 instances, 2,095,068 tris)  meshes casting shadows 892
distinct materials 388  processing nodes 53  hidden processing 6
msaa_3d 2 (2x)  glow + ssao on  sky PROCESS_MODE_REALTIME
4 DirectionalLight3D (SunLight shadow, 180 m, atlas 4096)  12 OmniLight3D  112 autoloads
web pack 34,197,152 B / 4,601 entries  wasm 38,820,072 B (unchanged)
```

Boot cost was measured separately: `DataService.load_all_data()` 591 ms
eager, but the bigger boot cost is GDScript compile of 112 autoloads
(~10.5 s in a stub test: GameManager 1,068 ms, HousingService 715,
RegisterTypes 679, ZoneManager 543, DataService 357).

## 2. The top 20 next wins

| # | Win | Status | Receipt |
|---|---|---|---|
| 1 | Build MenuManager panels on first open | BUILT | MenuManager nodes 2,401 -> 553 (41 -> 9 children); globe nodes 5,411 -> 3,564 |
| 2 | Process-gate hidden HUD widgets | BUILT | hidden processing 6 -> 3; processing nodes 53 -> 49 |
| 3 | MSAA off by default (project + account default) | BUILT | `msaa_3d` 2 -> 0; default `antialiasing` 1 -> 0; browser video mem 85.40 -> 70.45 MB |
| 4 | Shadow-caster trim (glow sprites, motes, halos, stars) | BUILT | meshes casting shadows 892 -> 866 (-26) |
| 5 | Shadow distance by quality tier | BUILT | `SkyLaw.shadow_distance`: HIGH 180 / MEDIUM 120 / LOW 80 m |
| 6 | Sky renders incrementally | BUILT | `Sky.PROCESS_MODE_INCREMENTAL` in `sky_law.gd` |
| 7 | Share identical static materials | BUILT | distinct materials 388 -> 311 (-77); 90 draw uses repointed across 27 groups |
| 8 | Sleep idle lights | NEXT | 4 DirectionalLight3D + 12 OmniLight3D |
| 9 | HUD idle ticks (SeaBar poll, hidden widgets) | BUILT | SeaBar 0.15 s Timer poll; TargetFrame/DamageNumbers/Compass/Minimap gated; HudLayer early return when hidden |
| 10 | Clipmap MultiMesh primitive audit | NEXT | 83 batches / 38,870 instances / 2.08M tris |
| 11 | Lazy DataService catalogs | BUILT | `load_all_data()` 591 -> 18 ms; 11 catalogs never scanned in a full globe boot |
| 12 | Web pack trim, round 2 | BUILT | 34,197,152 -> 31,215,384 B (-8.72%); entries 4,601 -> 4,510 (-91) |
| 13 | Sky sign stars + tiny draws | PART | stars `cast_shadow` OFF (in #4); tiny-draw merge still NEXT |
| 14 | Merge `WorldRoot/<auto>` (56 meshes, 58 materials) | NEXT | |
| 15 | Merge PlazaSkirt (41) / BiomeLandmarkDress (19) | NEXT | |
| 16 | Perf-ceiling guard in `test_perf_receipt` | NEXT | |
| 17 | Anisotropy by tier (glow by tier is NEXT) | BUILT | desktop 4x all; web HIGH 4x, MEDIUM/LOW 2x |
| 18 | Actor LOD chains | NEXT | chains exist on the 3 marker models only (T095) |
| 19 | Render scale / max fps wiring | NEXT | |
| 20 | Material dedupe at `prop_layer` minting | NEXT | |

Count: 11 built, 1 partly built (stars), 8 ranked for the next round.

## 3. What changed

**Menus (`game/ui/components/menu_manager.gd`).** `LAZY_PANELS` table,
`_ensure_panel` / `_build_panel` / `_store_panel`, `_get_panel`. Only ChatUI,
DialogUI, the 4 placeholder bars, BackButton, ExpandedMenu and SettingsPanel
stay eager; the other 32 panels build on first `get_panel_node(id)` call.
Late-built panels receive the accessibility trio; admin/debug panels start
hidden. All 32 lazy panels build on demand.

**HUD gating (`sea_bar.gd`, `target_frame.gd`, `damage_numbers.gd`,
`compass.gd`, `minimap.gd`, `hud_layer.gd`).** SeaBar polls on a 0.15 s
Timer instead of every frame; TargetFrame `set_process(visible)`;
DamageNumbers has an idle gate; Compass and Minimap skip work when hidden;
`hud_layer.gd` returns early when the HUD is hidden. Authored
`hud_layer.tscn` hidden panels (Minimap 164 nodes, ShopUI 154, ActionBar
143, WorldMap 119, PartyFrames 87, ...) are untouched.

**Render tier (`game/project.godot`, `sky_law.gd`, `graphics_service.gd`).**
`msaa_3d` 2 -> 0. `SkyLaw.shadow_distance(tier)`: HIGH 180 / MEDIUM 120 /
LOW 80 m, wired into `graphics_service.gd`. `Sky.PROCESS_MODE_INCREMENTAL`.
`anisotropy_level_for(tier, is_web)`: desktop 4x for all tiers, web HIGH 4x,
web MEDIUM/LOW 2x; `applied_state()` gains `anisotropy`.
`probe_world_atmosphere.gd` gained 5 legs and `test_graphics_service.gd`
gained `_test_anisotropy`.

**Materials (`game/core/world/material_share.gd` new; `globe_world.gd`,
`sky_sign_renderer.gd`, `test_dress_merge.gd`).** `MaterialShare.dedupe_under(world_root)`
merges identical-parameter static `StandardMaterial3D` instances (shader
and texture parameters equal) and repoints every draw that used a duplicate;
`MaterialShare.trim_shadow_casters(root)` turns `cast_shadow` off for glow,
mote and halo sprites and star signs. Both run at the end of `_boot_waves()`
and record metas `material_share` / `shadow_trim`. Static
`StandardMaterial3D`: 225 -> 148 (-77, -34%); 90 draw uses repointed across
27 groups; shadow trim turned off 14 (4 marker Glow, 1 halo group, 8 Mote,
1 Halo), kept 1,031 on, 35 already off. Draws unchanged.

**Boot data (`game/core/services/data_service.gd`).** `load_all_data()` now
loads only `BOOT_CATEGORIES` (balance, containers, quality, layer_profiles);
the other 36 categories load on first read through `_ensure()`; every getter
ensures; `reload_all()` clears `_cat_loaded`. `load_all_data()` 591 -> 18 ms,
API-equivalence signature diff 0, 11 catalogs never scanned in a full globe
boot. Real-project first-frame A/B stayed within host noise (6,681 -> 6,618
ms median). `test_admin_data_census.gd` gained 8 legs.

**Web pack (`game/export_presets.cfg`, `test_export_texture_quality.gd`).**
Both Web presets exclude `tools/*`, `data/relations.json`,
`ui/textures/classes/card_*.webp`, `ui/textures/interiors/interior_inn.webp`,
`ui/textures/interiors/interior_gateway.webp`. Pack 34,197,152 ->
31,215,384 B (-2,981,768 B, -8.72%), entries 4,601 -> 4,510 (-91). Top
remaining weight: `.godot/imported` lossless `.ctex` 25.3 MB (splash
12.18 MB, interior 5.36 MB, keyart 3.29 MB). `test_export_texture_quality`
gained legs and a dead-asset guard. `game.wasm` is unchanged (38,820,072 B;
9.81 MB brotli).

**Account default (`game/data/balance/account_settings_defaults.tres`,
`src/data/godot_data.json`, `test_account_settings_record.gd`).** The record
authored `"antialiasing": 1`, which re-enabled 2x MSAA at boot; now 0, with
the JSON mirror and the record test moved together.

## 4. Re-measured: headless globe boot A/B (same host, back to back, 3 frames)

| metric | base `2ccc6943` | after | delta |
|---|---|---|---|
| nodes (whole globe) | 5,411 | 3,564 | -1,847 (-34.1%) |
| Controls | 3,555 (4 visible) | 1,709 (4 visible) | -1,846 |
| MenuManager nodes | 2,401 | 553 | -1,848 (-77.0%) |
| HudLayer nodes | 3,609 | 1,762 | -1,847 (-51.2%) |
| distinct materials | 388 | 311 | -77 (-19.8%) |
| meshes | 915 | 915 | 0 |
| meshes casting shadows | 892 | 866 | -26 |
| MultiMesh batches / instances | 169 / 39,216 | 169 / 39,209 | -7 instances |
| processing nodes | 53 | 49 | -4 |
| boot_ms (noisy host) | 14,450 | 14,250 | within noise |

Web exports (both with `world/sky_phase=0.25` pinned for a fixed noon look):
base pack 34,199,448 B, after pack 31,226,588 B (-2,972,860 B, -8.69%);
`game.wasm` 38,820,072 B in both.

## 5. Freebuff cloud preview check

Served this chat's preview host (port 3003, COOP/COEP + Range, `/game/`
shell + exported pack, `/game/models`, `/game/audio`, `/game/terrain`
streamed from the repo) first with the after pack, then with the base pack,
in the same tab. The panel viewport was 416x693, so quality auto-selected
LOW; both packs pinned the sky at noon. Journey driven through the in-page
agent hooks (`window.SynmergiaAgent.observe/act/perf`): Start playing ->
Continue offline -> Create New -> Choose Human -> Play Warrior -> Enter
World, `in_world: true` at frame 818-885 in both builds. Samples below are
at settle (each pair at ~6.687M primitives, so the same prop chunks were
resident):

| in world, LOW tier, noon | base pack | after pack | delta |
|---|---|---|---|
| draw_calls | 658 | 656 | -2 |
| primitives | 6,687,323 | 6,686,949 | -374 |
| nodes | 6,397 | 4,181 | -2,216 (-34.6%) |
| objects | 32,640 | 25,113 | -7,527 |
| video_mem_mb | 85.40 | 70.45 | -14.95 MB (-17.5%) |
| fps (software GL) | 1 | 1 | not a performance claim |

An earlier sample of the after build (before chunks settled) read 723 draws,
7,641,329 primitives, 4,258 nodes and 89.97 MB: streaming prop chunks, not a
regression. A page screenshot timed out at 25 s under the software renderer,
so there is no frame image; the world was confirmed through `observe` /
`perf` (in world, player `Hero`, draw bill live) and the preview panel was
left showing the after build in world.

## 6. Verification

- Combined focused batch: 28 tests, 28 passed, 0 failed:
  `test_account_settings_record`, `test_graphics_service`,
  `test_graphics_presets`, `test_quality_tier`, `test_sky_look_aaa`,
  `test_sky_clock_pass12`, `probe_world_atmosphere`,
  `test_export_texture_quality`, `test_dress_merge`, `test_menu_back_stack`,
  `test_ui_doors`, `test_quest_tracker`, `test_sea_bar_hud_ready`,
  `test_target_frame_readout`, `test_damage_numbers_fade`,
  `test_display_setting_readers`, `test_compass_always_on`,
  `test_admin_data_census`, `test_perf_receipt`, `test_data_naming_lint`,
  `test_ui_theme`, `test_ui_buttons`, `test_village_look_round10`,
  `test_capitol_pans_look`, `test_pans_atoll_round12`,
  `test_harbor_vessel_round10`, `test_prop_ground_agreement`,
  `test_skin_merge`.
- Workers ran their own batches green on the same tree (34 menu/panel/HUD
  tests, render tier tests, material/look tests, boot data tests, pack
  tests) before the combined batch.
- First CI run: group g1 failed 2 of 197 tests (`test_quest_reload`,
  `test_vendor_purchase`). Both insert probe records into `ds._quests` /
  `ds._items` before the lazy catalog's first scan, and that scan then wiped
  them. Both tests now warm the catalog first (`ds._ensure(["quests"])` /
  `ds._ensure(["items"])`); both pass locally; the other g1 tests, g2-g4,
  the web export and the rest of the checks passed on that run.
- `godot --headless --path game --import` exits 0.
- `test_giver_id_speech.gd` also inserts a probe quest into `ds._quests`; it
  passes because the dialogue legs read quests before that insert.
- Gates: `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`,
  `sh scripts/godot_test_runner.sh --lint-sets`.

## 7. Not built (ranked for the next round)

1. **Autoload compile at boot** (the real boot cost): 112 autoload scripts
   compiled up front, ~10.5 s in the stub test, led by GameManager 1,068 ms,
   HousingService 715, RegisterTypes 679, ZoneManager 543, DataService 357.
   Split or defer the heavy autoloads.
2. **Clipmap MultiMesh primitive audit**: 83 batches, 38,870 instances,
   2.08M tris is the largest primitive bill; audit the far rings.
3. **Idle lights**: 4 DirectionalLight3D and 12 OmniLight3D stay active;
   sleep the ones out of range or redundant.
4. **WorldRoot/<auto>** (56 meshes, 58 materials), **PlazaSkirt** (41) and
   **BiomeLandmarkDress** (19): fold static draws into merged meshes.
5. **Actor LOD chains** beyond the 3 marker models (T095).
6. **Render scale / max fps wiring**, **glow by tier**, **tiny draws**
   (remaining sky sign geometry), **prop_layer minting dedupe**, and a
   **perf-ceiling guard** in `test_perf_receipt` so these wins cannot drift
   back.

## 8. Not verified / caveats

- The preview ran LOW tier at 416x693 under the software renderer, so the
  shadow-distance change (MEDIUM 120 m) was not exercised in the browser;
  it is covered by `probe_world_atmosphere` and tier tests.
- No GPU fps measurement was taken; headless boot wall time varied with host
  load in both builds (14.2-14.5 s) and is reported as noise only.
- Boot node/materials counts were taken 3 frames after globe boot, before
  streamed prop chunks arrive; browser samples were taken after settle.
