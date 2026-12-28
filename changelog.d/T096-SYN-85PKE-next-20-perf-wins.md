### Added

- **Lazy MenuManager panels (T096-SYN-85PKE).** `game/ui/components/menu_manager.gd`
  builds panels on first open (`LAZY_PANELS`, `_ensure_panel`, `_build_panel`,
  `_store_panel`, `_get_panel`). Only ChatUI, DialogUI, the 4 placeholder
  bars, BackButton, ExpandedMenu and SettingsPanel stay eager; the other 32
  panels build on the first `get_panel_node(id)` call. Late-built panels get
  the accessibility trio; admin/debug panels start hidden. MenuManager nodes
  2,401 -> 553 (41 -> 9 children); whole-globe nodes 5,411 -> 3,564.
- **Shared static materials (`game/core/world/material_share.gd`).**
  `MaterialShare.dedupe_under(world_root)` merges identical-parameter static
  `StandardMaterial3D` instances and repoints every draw that used a
  duplicate (at the end of `globe_world._boot_waves()`, meta
  `material_share`). Distinct materials on the booted globe 388 -> 311
  (-77); 90 draw uses repointed across 27 groups; draws unchanged.
- **Shadow-caster trim.** `MaterialShare.trim_shadow_casters(root)` (meta
  `shadow_trim`) turns `cast_shadow` off for glow, mote and halo sprites and
  star signs (`sky_sign_renderer.gd`). Meshes casting shadows 892 -> 866.
- **Shadow distance by tier.** `SkyLaw.shadow_distance(tier)`: HIGH 180 /
  MEDIUM 120 / LOW 80 m, wired in `graphics_service.gd`; the sky renders in
  `Sky.PROCESS_MODE_INCREMENTAL`. `probe_world_atmosphere.gd` +5 legs.
- **Anisotropy by tier.** `graphics_service.gd` `anisotropy_level_for(tier, is_web)`:
  desktop 4x all tiers, web HIGH 4x, web MEDIUM/LOW 2x; `applied_state()`
  gains `anisotropy`; `test_graphics_service.gd` `_test_anisotropy`.
- **Lazy DataService catalogs (`game/core/services/data_service.gd`).**
  `load_all_data()` loads only `BOOT_CATEGORIES` (balance, containers,
  quality, layer_profiles); the other 36 categories load on first read via
  `_ensure()`; `reload_all()` clears `_cat_loaded`. `load_all_data()`
  591 -> 18 ms, API-equivalence diff 0, 11 catalogs never scanned in a full
  globe boot; `test_admin_data_census.gd` +8 legs.
- **Web pack excludes (`game/export_presets.cfg`).** Both Web presets exclude
  `tools/*`, `data/relations.json`, the 4 dead `ui/textures/classes/card_*.webp`
  and the 2 dead `ui/textures/interiors/interior_{inn,gateway}.webp`; pack
  34,197,152 -> 31,215,384 B (-8.72%), entries 4,601 -> 4,510;
  `test_export_texture_quality.gd` + legs and dead-asset guard.

### Changed

- **MSAA off by default.** `game/project.godot` `msaa_3d` 2 -> 0 and
  `game/data/balance/account_settings_defaults.tres` `"antialiasing"` 1 -> 0
  (JSON mirror `src/data/godot_data.json` and `test_account_settings_record.gd`
  moved together); the record default had been re-enabling 2x MSAA at boot.
- **Hidden HUD widgets stop ticking.** `sea_bar.gd` polls on a 0.15 s Timer;
  `target_frame.gd` `set_process(visible)`; `damage_numbers.gd` idle gate;
  `compass.gd` and `minimap.gd` skip when hidden; `hud_layer.gd` returns
  early when hidden. Processing nodes 53 -> 49, hidden processing 6 -> 3;
  authored `hud_layer.tscn` hidden panels untouched.

### Fixed

- **Lazy-catalog probe injection in two tests.** `test_quest_reload.gd` and
  `test_vendor_purchase.gd` insert probe records into `ds._quests` /
  `ds._items` before the lazy catalog's first scan, which then replaced the
  dict. Both tests warm the catalog first (`ds._ensure(["quests"])` /
  `ds._ensure(["items"])`); CI group g1 first run was 195 passed, 2 failed
  on these two, and both pass locally after the fix.

### Measured

- Headless globe boot A/B (same host, back to back): nodes 5,411 -> 3,564
  (-34.1%), Controls 3,555 -> 1,709, MenuManager 2,401 -> 553, HudLayer
  3,609 -> 1,762, distinct materials 388 -> 311, shadow casters 892 -> 866;
  meshes 915 and MultiMesh batches 169 unchanged.
- Freebuff cloud preview (416x693, LOW tier, noon pin, in world, settled):
  after pack 656 draws / 6,686,949 primitives / 4,181 nodes / 70.45 MB video
  memory vs base pack 658 / 6,687,323 / 6,397 / 85.40 MB. fps read 1 under
  the software renderer, so no fps claim. A screenshot timed out at 25 s
  under the software renderer, so no frame image was taken.
- 28 focused tests passed, 0 failed; `godot --headless --import` exits 0.

### Not verified

- The preview ran LOW tier, so the MEDIUM shadow distance (120 m) was not
  exercised in the browser (covered by tests). No GPU fps measurement.
  Boot wall time (14.2-14.5 s both builds) is host noise. 8 of the ranked 20
  wins remain for the next round (autoload compile, clipmap primitive audit,
  idle lights, static dress merges, actor LODs, render scale/max fps, glow
  by tier, perf ceiling guard); see `labs/reports/T096-SYN-85PKE_PERF_NEXT20.md`.
