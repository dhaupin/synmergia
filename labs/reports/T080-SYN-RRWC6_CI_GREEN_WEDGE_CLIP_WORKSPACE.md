# T080-SYN-RRWC6: green PR #358 CI, pinned 0.13 teal wedges (mesh clip), live frames, workspace cleanup

Task key: T080-SYN-RRWC6. Branch `freebuff/c3e5782064b794bec2c2f60a` (PR #358 on
`cairn`), on top of `3144a50d`.

## 1. `gh` and the red PR

`gh` is not installed on this runner: no `gh` binary in `/usr/bin`,
`/usr/local/bin` or `~/.local/bin`, no `GH_TOKEN` / `GITHUB_TOKEN`, no
`~/.config/gh`. The public GitHub REST API answers read-only (check-run
annotations are visible; job logs are 403 admin-only).

PR #358 head `3144a50d` (run 51415284973, job 158870123893): 773 passed,
14 failed. Base `cairn` at `a3cd6d1e` (run 51248216837) had the same 14
failures. Names: `probe_biodiversity_v7`, `probe_data_boot`,
`probe_elder_model`, `probe_ferryman_model`, `probe_guard_model`,
`probe_herbalist_model`, `probe_merchant_model`, `probe_tidewright_model`,
`probe_trainer_model`, `probe_underworld`, `probe_warden_model`,
`test_dungeon_seat`, `test_npc_dress_aaa`, `test_panel_a11y`.

## 2. The 13 model/probe failures

Commit `92b82b15` ("models: optimize-only re-pack of all 72 GLBs") ran
`gltf-transform optimize` with its default palette merge (`--palette true`),
so authored materials (`m_robe`, `m_teal`, ...) collapsed into
`PaletteMaterial001/002` plus palette textures.

- Re-packed 67 GLBs from the `92b82b15^` sources with
  `@gltf-transform/cli@4.5.1 optimize ... --palette false` (4 NPCs with
  `--prune false`). Dedup merged 3 identical materials (`m_c_linen` ->
  `m_c_cloth`, `m_t_leather_light` -> `m_t_leather`, `m_c_leather_light` ->
  `m_c_leather`).
- Deleted the 52 tracked `*_PaletteBaseColor.webp` / `*_PaletteMetallicRoughness.webp`.
- `scripts/compress_models.sh` now passes `--palette false`.
- Small fixes: `probe_data_boot.gd` PASS/FAIL verdict, `test_panel_a11y.gd`
  `_ach_row_count`, `prop_layer.gd` `add_child(..., true)` for TreeBody and
  `_add_mm`, `probe_biodiversity_v7.gd` rewritten for batched MultiMeshes,
  `globe_underworld.gd` keeper seat height, `probe_underworld.gd`
  radius / land_h / walk_height.

## 3. `test_dungeon_seat` flake

Entering room `instance_2` auto-starts the `boss_gauntlet` horde
(`HordeEventService: auto-started 'boss_gauntlet' from zone instance_2`); its
Salt Wretches chase and bump the measured hero. `HordeEventService` gets
`auto_trigger_enabled` (default `true`); `test_dungeon_seat.gd` turns it off
around the dungeon/seat legs and restores it.

## 4. Pinned 0.13 wedge cause and fix

Sun law (verified headless): phase 0.13 = low morning sun, 18.8 deg elevation,
azimuth +X; phase 0.30 = 80 deg, near noon. The T079 table had the two
elevations swapped. Correction (T081-SYN-H1KYX): the note that first shipped
here -- that the QA pin is only a start phase and the phase drifts
~0.00014/s after boot -- was wrong. `apply_sky_phase_pin()` sets a fixed
clock override and the phase holds; T081 now also enforces the hold in
`sky_epoch_days()` and gates it in `test_sign_service`.

**Not lighting.** A debug pack with the far lighting normal forced radial
(`u_far_light = 0`, ease 15..70 m) kept the teal wedges at the same places.
The experimental `u_far_light` / `face_light` shader change is reverted; the
committed fix stays `wn = normalize(mix(wup, face_w, u_facet_normal))` with
`face_lit` on the albedo `hill_form` only.

**Cause: coarse base cap poking through the near patch.** A headless clipmap
probe at the hero hill seat (LOW tier, near patch core 48 m, margin 12 m)
measured the near patch margin against the base cap:

| | before | after |
| --- | --- | --- |
| 1 m samples where base is >2 mm above the patch | 652 of 1716 | 0 |
| worst base-above-patch | 1.318 m | none |
| hole (no ground) samples inside the square | 0 | 0 (hairline boundary samples only) |

The poke map is a square annulus along the covered-square edges (|x| or |z|
in 48..60 m): those are the flat slivers seen on the 0.13 hillside. The old
corner cut kept base triangles that straddle the square and relied on the
margin to hide them, but the margin blends the analytic height toward the
base and the coarse cap triangles (11.7 m radial rows) stand above it.

**Fix.** Base cap/ring ground triangles are clipped to the OUTSIDE of the
near patch's covered square (`_near_cut_rect`, `_clip_out_near`,
`_emit_base_tri`, used by the cold derive and the tick builders for the cap
fan, cap quads and ring quads). The inside part is never drawn; the outside
part stays (no hole); the patch's 0.06 m conform lip hides the join. Authored
detail anchors keep the corner-cut law in `_in_detail_core`.
`test_clipmap_near_cover.gd` gains N3: base triangles never cover the near
square, and the patch still covers the whole square.

## 5. Live frames (fresh web packs)

`web/index.html` loads `game.pck?v=<game.pck.hash>`; `export_clients.sh
--web-only` does not rewrite the hash, so each capture build wrote the new
sha256 into `web/game.pck.hash` before reload. The tracked hash was restored
afterwards (`775a01c45855949293a7ff2a40fb4ebf91c2a3ddf93b7084fc15f14e0b6978fb`,
no pack uploaded to R2).

- Pin 0.13, low sun (staged at the Gull Island hill seat, facing -151.95):
  ![pin 0.13 low sun](./T080-SYN-RRWC6-pin013-low-sun.png)
  Before the clip: 21 scan rows of dark-teal bands `#284344`..`#2e4a48`.
  After: no dark-teal runs; green grass slope with low-sun tuft shadows, a
  hill crest and the pale far hillside behind it still read as hills.
- Pin 0.30, near noon:
  ![pin 0.30 high sun](./T080-SYN-RRWC6-pin030-high-sun.png)
  No teal polygons; pale rolling hillside with the hero shadow.

## 6. Checks run

- `scripts/godot_test_runner.sh` (before scratch cleanup):
  `probe_biodiversity_v7 probe_data_boot probe_elder_model probe_ferryman_model
  probe_guard_model probe_herbalist_model probe_merchant_model` 7 passed;
  `probe_tidewright_model probe_trainer_model probe_underworld
  probe_warden_model test_dungeon_seat test_npc_dress_aaa test_panel_a11y
  test_terrain_splat_skin test_clipmap_near_cover test_export_texture_quality
  test_model_stream test_audio_stream test_worn_trails` 13 passed;
  `probe_clipmap test_clipmap_global_lattice` 2 passed. No failures.
- `test_clipmap_near_cover` N3 gate: pass. Headless hill-seat probe: 0 poke
  samples (was 652, max 1.318 m).
- Live frames captured from the fresh packs at both pins.

## 7. Workspace cleanup

Removed: `game/.godot`, `builds/`, `web/game.pck`, `web/game.wasm`, `~/.npm`,
`artifacts/art_work/` (scratch web server + all capture frames), scratch test
scripts (`_frame_tool.gd`, `_probe_wedge.gd`, `_wedge_scan.gd`, `_crop8.gd`),
scratch logs. Sizes after: `game` 81 MB, `artifacts` 12 MB, `web` 492 KB,
`~/.local` 273 MB, `~/.cache` 3.2 MB. Git history (`.git`) was not touched.
`game/project.godot` sky pin is back to `-1.0`.
