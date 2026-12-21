# T063-SYN-D319S: live web frames for the T050 batches, web boot fix, meadow retune

Task key: T063-SYN-D319S

Base: `feat/T050-SYN-SX9SP-terrain-detail-batch` at e2a6ecba (draft PR #344).
Scope: capture live web frames of a boulder, a deep bed and a dressed biome
landmark; find why the web world boot takes about two minutes; start top-10
win 2 (retune the meadow ground texture) and verify it in a live frame.

## 1. Web boot: why it took about two minutes

- Root cause: on the web export Godot's threaded loader never completes.
  `ResourceLoader.load_threaded_get_status()` stays `THREAD_LOAD_IN_PROGRESS`
  with progress 0.0 (godotengine/godot #109914, #104498/#109217).
  `GameManager._threaded_scene_swap` polled it for the full 90 s timeout, then
  fell back to `_direct_change_or_fail`. Every menu/world swap paid that wait.
- Measured before (live tab, T050 PCK): Enter World 379467 -> 507564 ms
  = about 128 s to `in_world: true` (90 s timeout + ~38 s world build).
- Fix (`game/core/autoload/game_manager.gd`): at the top of
  `_threaded_scene_swap`, `if OS.has_feature("web"): return
  _direct_change_or_fail(scene_path, overlay)`. The single
  `change_scene_to_file(` door stays the only one.
- Pin (`game/tests/test_ui_loading.gd`): the web guard must appear before
  `load_threaded_request(` and return `_direct_change_or_fail`.
- Measured after (PCK 6ab56d1d, page reload): MainMenu at t=30 s; Start ->
  Login in under 1 s; Continue offline -> Lobby in 1.6 s; Create New ->
  Human -> Warrior in about 2 s; Play (Enter World) clicked at t=145.3 s,
  `GlobeWorld` with `in_world: true` at t=176 s (<= 31 s, was 128 s).
  `ready: true` (boot waves done) before the first frame at t=246 s.

## 2. Live frames of the T050 batches, and the streaming bug they exposed

- First teleport to the boulder: the boulder did not appear, even after
  minutes. Cause: `PropLayer.update()` kept the old `_build_queue` on a
  recentre (teleport or long walk up to the 150 m hysteresis). Stale cells
  around the previous centre stayed at the queue front, each drift-sliced
  over many frames; at web frame rates (~1 fps at that spot) the cells under
  the player's feet were starved. With repeated teleports the queue held
  several old centres.
- Fix (`game/core/world/prop_layer.gd`, `update()`): on a recentre, rebuild
  `_build_queue` nearest-first for the new centre and drop `_drift_stage` /
  `_drift_ready` entries outside the new load radius.
- Pin (`game/tests/test_prop_batch.gd` B10): after a +X -> -X teleport no
  queued key lies outside the new viewer's chunk set (was 105, now 110,
  stale 0).
- Live after the fix (PCK 6ab56d1d): the boulder chunk streamed in within
  about 10 s of the teleport.
- Frames (gitignored, `game/captures/agent/`):
  - `web_t051_boulder.png`: the spawn-face boulder (dir 0.994353, 0.101795,
    0.029999, h 90.5 m, 2.1 km from spawn). One batched `Boulders` MultiMesh
    body seated on the slope, with wildflower dabs, a bush, loose stones and
    grass tufts around it. No loose per-boulder node. Night lighting; the
    rock reads dark grey with grain. Note: boulder size still comes from the
    unit `_rock_mesh` (its radius argument only keys the cache), so the
    visual is ~2 m, not `BoulderSpec.radius` (3.5-6.5 m) - carried over from
    T050 follow-ups.
  - `web_t051_landmark.png`: The Golden Veldt Totem (savanna totem) in
    daylight, dressed by `_dress_biome_landmarks`: yellow flower clumps at
    the base and pale grass plumes beside them, with a scattered boulder and
    plants behind. The totem and its sprigs render through the new paths.
  - `web_t051_deep_bed.png`: surface swim at the authored kelp bed
    (chart 0.50, 0.07). Open water and seabed only - the bed is NOT visible.
- Why the deep bed is not visible: `_build_deep_bed` roots every bed at a
  fixed depth below the sea surface: kelp root `sea_r - 38 m`, strands
  7-14 m tall (top at least 19 m below sea); pearl/trench root
  `sea_r - 54 m`, spires 5-11 m tall (top at least 38 m below sea). Terrain
  heights under the six authored bed sites are -7.8 .. +1.0 m (the strait
  floor is 6 m deep; the deepest open-sea sample near the chart is -8.7 m).
  Measured burial below the terrain: kelp beds 13.0 / 18.1 / 20.6 m, trench
  beds 33.0 / 32.4 / 30.8 m. The whole bed geometry sits under the sea floor
  at every authored site. This is not a T050 batching regression (the depth
  law came from the retired streamer), and the headless grove tests still
  pass because they inspect the grove node. It needs a separate depth/reseat
  fix before a live frame can show a garden.

## 3. Top-10 win 2: meadow ground retune

- `scripts/gen_terrain_skins.py` `make_grass()`:
  - mean (83.0, 123.0, 63.0) -> (106.0, 121.0, 88.0) (read back 104.1, 119.6,
    87.4): a sage/olive albedo instead of a saturated green one.
  - larger drift fields: zone [(2, 1.0), (4, 0.45)], macro [(3, 1.0),
    (6, 0.65)], tuft [(9, 1.0), (19, 0.55)], fine [(22, 1.0), (48, 0.5)].
  - lower micro contrast: clump weight 0.30 -> 0.16, fine 0.24 -> 0.08,
    macro 0.30 -> 0.26; height clump 0.55 -> 0.34, fine 0.35 -> 0.20.
  - softer strokes: blades 17000 -> 6500 (alpha 0.16-0.40, was 0.35-0.80);
    speckles 900 -> 220 (alpha 0.16-0.34); bright dabs 560 -> 160 (alpha
    0.34, was 0.55); clover dabs 1400 -> 420 (alpha 0.24, was 0.42). Muted
    sage, olive, straw and deep-green palettes.
  - tile stats (source PNG): HSV saturation mean 0.483 -> 0.267 (max 0.63 ->
    0.37); luminance sd 12.9 -> 9.6; 4x4 block sd(red) 10.0 -> 10.1 (gate
    >= 5.0); block-sd ratio 128 px / 16 px 0.66 -> 0.74 (patches are larger
    relative to the fine grain).
- `game/data/shaders/terrain_splat.gdshader`:
  - `u_skin_saturation` 1.12 -> 0.88, `u_macro_mix` 0.5 -> 0.62,
    `u_macro_scale` 3.7 -> 4.6, `u_meadow_lush` 0.16 -> 0.10.
  - `_layer()` now bends the base sample with a slow two-field offset in
    tile units (`uv + bend * 0.14`) so neighbouring tiles no longer meet on
    a straight lattice; no extra texture fetch; the pinned anti-tiling
    strings are unchanged.
- Regenerated `grass.png` / `grass_n.png`; `gen_terrain_skins.py --check`
  passes.
- Live frame after (PCK ffde361f): `web_t051_meadow.png` (spawn, daylight)
  and `web_t051_meadow_ground.png` (camera pitched down 20.6 deg). The
  ground reads as a soft sage meadow with broad light/dark patches; no
  bright speckles and no visible 6 m grid. Foreground ground region
  (image left, 68-82% height): mean RGB (111.7, 149.4, 88.7), HSV sat 0.408,
  luminance sd 12.9. The T050 baseline frame `web_t050_world.png` (different
  spot and light: plaza, low light) read (32.7, 74.8, 33.5), sat 0.612,
  luminance sd 24.8. The two frames differ in location and time of day, so
  treat the numbers as directional only.

## 4. Checks run

- `python3 scripts/gen_terrain_skins.py --check`: pass.
- `test_ui_loading`: 34 passed, 0 failed (new web-guard pin).
- `test_prop_batch`: ALL PASS (new B10 teleport-requeue pin).
- `test_terrain_splat_skin`: 105 checks, ALL GREEN (grass mean 119.7, block
  sd 10.1).
- `probe_terrain_uv_frame`: PASS.
- Live web tab (PCK 6ab56d1d then ffde361f): boot timings, three batch
  frames, two meadow frames; no shader compile failure (ground renders with
  the tile arrays).

## 5. Files changed

- `game/core/autoload/game_manager.gd` (web guard in `_threaded_scene_swap`)
- `game/core/world/prop_layer.gd` (queue rebuild on recentre)
- `game/tests/test_ui_loading.gd`, `game/tests/test_prop_batch.gd` (pins)
- `scripts/gen_terrain_skins.py` (`make_grass`)
- `game/data/textures/terrain/grass.png`, `grass_n.png` (regenerated; normals
  are RGB now, see section 6) and the other six `*_n.png` (lossless RGB
  re-encode)
- `game/data/shaders/terrain_splat.gdshader` (uniforms + tile bend)
- `web/game.pck.hash` (e6224d2839990b792aa181ada6c4c91411f404c461ace193825ad3b1f45849c1,
  exported from the merged tree)

## 6. Merge onto cairn (PR #344 made mergeable)

- Merged cairn d421f8f6 (T061-SYN-TERRAINALPHA) into the branch; three
  conflicts resolved:
  - `game/core/frame/srv/resource_scan.gd`: took cairn's synchronous
    `load_dir` (T050-SYN-P2TVS reverted the threaded scan for a measured 10%
    regression). The T050 polling drain is dropped.
  - `game/data/textures/terrain/grass_n.png`: cairn re-encoded the 7 normal
    maps from RGBA to RGB (dead alpha removed). `gen_terrain_skins.py` now
    writes normal maps as RGB (colour type 2) with the same adaptive row
    filter, so `--check` stays green; `grass_n.png` was regenerated as RGB
    and its pixels are identical to the retuned RGBA normal. The other six
    normal maps were re-encoded from the same pixels; the 7 RGB normals
    total 3.11 MB (cairn's set: 3.32 MB).
  - `labs/TASKS.md`: kept cairn's entries, re-appended T062-SYN-Q58JA (with
    the revert note) and T063-SYN-D319S.
- Checks on the merged tree: `gen_terrain_skins.py --check` pass;
  `test_parse_check` 1374 compiled, 1 baselined, 0 broken;
  `test_resource_scan_colour` 17/0; `test_export_texture_quality` 3 presets
  OK; `test_terrain_splat_skin` 105/105; `probe_terrain_uv_frame` PASS;
  `test_ui_loading` 34/0; `test_prop_batch` ALL PASS; `task_ids.py check`
  pass.
- PCK re-exported from the merged tree (16,994,428 bytes). The live frames
  in section 2 and 3 were taken on the branch PCKs before the merge; the
  merged PCK was not loaded in the browser again.

## Follow-ups (not in this round)

- Deep beds sit under the sea floor at all six authored sites (fixed depth
  below sea vs 6 m strait floor); reseat them on the sea bed or deepen the
  sites, then re-check a live frame.
- Boulders render at the unit `_rock_mesh` size (~2 m), not
  `BoulderSpec.radius`; sizing is still a separate visual decision.
- Issue #342 client half still open.
