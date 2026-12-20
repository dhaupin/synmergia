# T009-SYN-ABE6A -- AAA polish: guards, WebGL2 terrain, snow, markers

Branch: `feat/T009-SYN-ABE6A-aaa-polish` (base `a59cf1e6`).

## What was wrong, and what changed

1. **Guards walked backwards.**
   - `game/entities/enemy.gd`: `_face_travel` passed `-fwd` to `SeatLaw.face`, which puts the node's
     `-Z` on `face_dir`. Enemy models are authored facing `+Z` under a `ModelRoot` yawed by `PI`,
     so the visual forward is `-Z`; the double negation pointed every walker opposite its travel.
     It now passes `fwd`.
   - `_stand_at_rest` passed `global_transform.basis.z` (`+Z`) and flipped resting bodies 180
     degrees; it now passes `-global_transform.basis.z` and keeps heading and up.
   - New regression test `game/tests/test_enemy_facing.gd` (registered in `[world]`,
     `scripts/testsets.conf`): F1/F2 walking headings, F3 rest keeps heading, F4 mounted guard
     visual forward (`ModelRoot` `+Z`) follows travel.

2. **Ground drew white in the browser preview (the big one).**
   - Measured cause: `terrain_splat.gdshader` declared 15 `sampler2D` uniforms (7 albedo, 7
     normals, 1 detail). Godot's Compatibility/WebGL2 scene shader reserves 9 of WebGL2's 16
     texture units (shadow, lightmap, reflection, screen/depth), leaving **7 custom units**.
     On the web client the 15-sampler material failed to link and the terrain fell back to a flat
     pale sheet (confirmed in a cloud-browser frame: uniform lavender ground, no texture).
   - The shader now uses one albedo `sampler2DArray` (7 layers: grass, dirt, rock, sand, litter,
     scree, snow; RGB albedo + alpha height) and one normal `sampler2DArray` (7 layers), plus the
     shared `tex_detail_n`: **3 sampler units total**, WebGL2/GLES3 safe.
   - `game/scenes/worlds/globe_clipmap.gd` builds the two `Texture2DArray`s at runtime in
     `_bind_skin_array` (decode/decompress, RGBA8, mip chain per layer); a legacy per-slot path
     stays for custom skin shaders. Layer order is pinned by `L_*` constants in the shader.
   - `game/tests/test_terrain_splat_skin.gd` now pins the layer arrays, layer constants and a
     **<= 7 sampler-unit budget**; `probe_terrain_uv_frame.gd` updated to the array calls.
   - Verified in Freebuff preview after repack: the ground now renders green textured grass
     (`game/captures/agent/web_preview_final.png`), not the white fallback.

3. **Snow whiteout and ground skin.**
   - `scripts/gen_terrain_skins.py`: `make_snow()` rewritten as a shaded cool snowfield (mean RGB
     192/204/221 vs 227/232/237) with wind-drift crests, blue-shadowed hollows, ice glints and
     dimples; snow normal strength 2.2 -> 4.0. `snow.png` / `snow_n.png` regenerated; all other
     tiles byte-identical. `--check` passes.
   - `terrain_splat.gdshader`: snow thins on steep faces so rock shows through, snow is shaded
     through drift/height lighting (cool hollows, warm crests) instead of flat white, snowline
     edges break up with slow noise, snow normals contribute on HIGH tier, hollows read matte.
     Tones stay below 1.0 so sun/macro/sparkle cannot clip to paper white.

4. **Spawn stone markers read as giant pale slabs.**
   - `game/tools/gen_marker_models.gd` rebuilt all three marker meshes inside their original
     bounds (Ancient Door 1.6x2.8x0.5, Moon Gate 2.2x4.4x0.6, Concord Stone 0.7x2.2x0.7):
     stepped plinths, carved rune friezes/chevrons/diamonds, border frames, chamfered cornices,
     fluted pillars, medallions, moss/lichen foot courses and much stronger vertex-colour relief.
   - `ancient_door.gd`, `concord_stone.gd`, `moon_gate.gd`: albedos darkened to weathered stone
     (0.43/0.40/0.35, 0.37/0.40/0.44, 0.40/0.42/0.47) with roughness 0.84-0.90.
   - Collider sizes, seats, node names (`Slab`/`Glow`/`Monolith`/`Crystal`/`StaticBody3D`),
     model IDs, interaction contracts and the night floor are unchanged. GLBs regenerated and
     reimported; generator is deterministic. Noon 1280x720 frame (`see_see_002.png`) and the
     marker probe show carved stone instead of white slabs.

## Checks

- `python3 scripts/gen_terrain_skins.py --check`: pass (`terrain skins match the generator`).
- `/tmp/godot --headless --path game --import`: pass.
- Focused runner set (13 tests, 2 jobs, all PASS):
  `test_enemy_facing`, `test_enemy_body_mount`, `test_npc_stand`,
  `test_town_watch_round12`, `test_terrain_splat_skin`, `probe_terrain_uv_frame`,
  `probe_biome_skin`, `test_prop_flora_read`, `test_marker_night_floor`,
  `probe_spawn_dressing`, `probe_ancient_loop`, `test_globe_concord_loop`,
  `test_parse_check`.
- `python3 scripts/task_ids.py check`: pass after this task log entry.
- Freebuff preview (cloud browser against a locally packed `web/game.pck` + production
  `game.wasm`): in-world frame confirms textured green ground and carved Ancient Door; the
  white-ground defect no longer reproduces.

## Not verified here

- New snow shading in a live alpine/tundra frame: a 20 km teleport in the software-rendered
  live rig exhausted memory before a capture; the snow work is covered by the generator check
  and terrain tests, not by a live snow screenshot.
- The cloud browser tab's default 368x648 portrait viewport overlaps some HUD/login buttons; the
  1280x720 landscape checks used the native rig. Portrait HUD layout was not changed.
