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

## Follow-up round: live snow, far hills, flowers, portrait HUD

1. **Live snow verification without the 20 km teleport.**
   - A one-off clipmap probe built the REAL `globe_clipmap.gd` at R=20000 for chosen planet
     directions under the `SkyLaw` environment and sun, then saved 960x540 Vulkan frames. It
     never boots the full world and never teleports 20 km, so peak memory stays flat and each
     frame takes about 12 s even on lavapipe.
   - Sites verified: alpine `(0.85825, 0.40342, 0.31727)` h=441.9, snow=1.00; polar
     `(0.25509, 0.96675, 0.01804)` h=333.2, snow=1.00; flat snowfield
     `(0.9150, 0.3448, 0.2094)` h=560; spawn `(1, 0, 0)`. Frames in
     `game/captures/agent/`: `snow_alpine_40_live.png`, `snow_alpine_180_live.png`,
     `snow_flat_200_live.png`, `snow_polar_135_live.png`, `snow_spawn_270_live.png`.
   - Snow tile rebuilt smooth: `make_snow()` now draws low-frequency drifts and multi-texel
     blobs with no single-pixel speckles (tile mean RGB 192.9/204.7/221.2, R std 6.52,
     vertical-diff std 0.46; normal strength 4.0 -> 2.2). `snow.png` / `snow_n.png` regenerated
     and reimported.
   - `terrain_splat.gdshader`: `snow_amt = UV2.x / 0.85` so full cover is 100% snow; snow thins
     only on broad steep breaks (`snow_steep = smoothstep(0.45, 0.95, slope)` times a slow wind
     field); detail normal, albedo bump, grain and warm patches are suppressed under snow; snow
     layer normals replace the rock/scree grain; sparkle is sparse and distance-faded.
   - `globe_clipmap.gd`: standing water now emits per-vertex heights (fixes lake checkerboard /
     poke-through) and emits both water triangles per cell (`or` short-circuit removed).
   - Discovered and fixed the real stipple cause: lighting normals and the albedo bump were
     derived from screen derivatives of 20 km world/view positions, which quantize to noise.
     `_smooth_terrain_normals()` now bakes area-weighted smooth vertex normals from the drawn
     triangles in `_install_mesh`; the shader passes them as `v_world_normal` and builds its
     view position from `MODELVIEW_MATRIX` (`v_view_pos`, camera-relative). Live snow frames are
     now clean: no blue-white stipple on flat, steep or far snow.

2. **Flat far hills.**
   - The shader lights hills with the smooth slope normal (`face_w`) instead of radial up, and
     lifts the tangential normal with distance (`u_far_relief = 2.8`, `far_mix` ramp from
     0.5x to 4x `u_detail_fade_m`). True `slope` still drives snow breaks and rock walls.
   - Far hill faces also get a soft self-shade (`hill_form`, up to 42% darkening on steep far
     faces) so ridges and folds read through aerial haze. Spawn frame
     `snow_spawn_270_live.png` now shows shaded ridge faces across the horizon instead of one
     flat pale band; near ground is unchanged.

3. **Confetti-like flowers.**
   - `foliage_wind.gdshader`: optional `far_fade_start/end` distance band shrinks the plant
     toward its root (down to 6%) and blends albedo to a meadow tone (`far_fade_tint`), so
     distant blossoms stop reading as bright dots. Disabled when `far_fade_end <=
     far_fade_start`.
   - `prop_layer.gd`: `_flower_material()` (single stems/heads, wind off, fade 16-48 m) and
     `_wildflower_material()` (drifts, fade 26-84 m); grass and trees keep the fade off.
   - `test_prop_flora_read.gd` F2e/F2f pin the fade bands and the disabled non-flower default.

4. **Portrait HUD overlaps.**
   - Root cause: the project's `expand` stretch turns a 368x648 portrait window into a
     1280x2253 logical canvas; the fixed landscape top-bar chips were taller than the authored
     compass at y=60.
   - `hud_layout.gd` adds `is_portrait` / `solve_portrait_stack`; `hud_layer.gd`
     `_apply_hud_layout` stacks compass, target, combat log (compact 220 px), buffs, party and
     tracker in portrait and restores the landscape layout on resize; `responsive.gd` adds the
     portrait helpers; `character_select.gd` `_apply_portrait_layout` moves species/class cards
     so all cards fit inside the portrait width; `web/index.html` seats the Fullscreen chip at
     `bottom: 92px` (88 px narrow) with safe-area insets, clear of the card row and bottom HUD.
   - `test_hud_layout.gd` `_leg_portrait_stack` (38 passed, 0 failed) and
     `test_character_select_fit` (13 passed, 0 failed) pin the new layout.

## Checks

- `python3 scripts/gen_terrain_skins.py --check`: pass (`terrain skins match the generator`).
- `/tmp/godot --headless --path game --import`: pass.
- Focused tests after this round, all PASS: `test_terrain_splat_skin`, `probe_terrain_uv_frame`,
  `probe_clipmap`, `probe_biome_skin`, `test_prop_flora_read`, `test_chrome_no_overlap`,
  `test_parse_check`; `test_hud_layout` (38/0) and `test_character_select_fit` (13/0) also pass
  when run directly (the parallel runner could not overwrite stale `/tmp/syn_*.log` files owned
  by an earlier sandbox uid). Earlier focused runs on this branch also passed
  `test_combat_hud_panel`, `test_minimap_compass_panel`, `test_hud_edges`,
  `test_lobby_select_panel`, `test_login_main_menu_panel`, `test_prop_batch`,
  `test_foliage_look` and `probe_prop_layer`.
- `python3 scripts/task_ids.py check`: pass (9 rows, max T009).
- ASCII/tab lint over changed GDScript files: pass.
- Web PCK repacked (`web/game.pck` + `web/game.pck.hash`) and served on port 3001.
- Freebuff cloud browser, 368x648 portrait viewport: main menu, character lobby, character
  select (species and class cards all inside the width, Back / Change Species / Enter World
  clear at the bottom), and the live world HUD all render without overlap. Frames:
  `web_portrait_initial.png`, `web_portrait_charselect.png`, `web_portrait_classes.png`,
  `web_portrait_world.png`. In the live world frame the compass and top bar do not collide, the
  minimap and buffs stay inside the right edge, the combat log sits below the compass, the
  bottom-left character panel clears the centered skill bar, and the Fullscreen chip clears the
  bottom HUD.

## Not verified here

- Flower fade is now visually confirmed in the live frames under "Follow-up round 2" below;
  the earlier portrait-browser limitation (no flower cluster in view) no longer applies.
- The cloud browser tab was too slow under software WebGL to drive further camera movement
  after entering the world, so only the spawn view was captured.
- The 20 km clipmap probe is a one-off render probe (deleted after use), not a registered test.
  Snow, far-hill and water fixes are covered by `test_terrain_splat_skin`, `probe_clipmap` and
  the saved live frames.


## Follow-up round 2: live flower fade frames + flush NPC/enemy seating

- **Flower fade live frames.** A one-off Vulkan/Xvfb render probe booted the real
  `globe_world.tscn` at R=20000, let the real prop layer build the spawn chunks, picked the
  densest wildflower drift (23 blooms within 3.5 m) and rendered the same heading from 5.5 m,
  38 m and 78 m: `game/captures/agent/flower_fade_5_m.png`, `flower_fade_38_m.png`,
  `flower_fade_78_m.png` (960x540). At 5.5 m the blooms read clearly; at 38 m the drift melts;
  at 78 m the mid/far field is clean green meadow and only clusters within ~30 m of the camera
  keep colour. Bright specks still showed at 45-60 m with the old bands, so the fade was
  tightened: `_flower_material` 16-48 m -> 14-40 m and `_wildflower_material` 26-84 m ->
  22-64 m (`game/core/world/prop_layer.gd`), then all three frames were re-rendered. F2e/F2f
  in `test_prop_flora_read` still pass.
- **Floating cause measured.** A live headless probe enumerated all 25 bodies at spawn
  (4 guards, 17 town NPCs, 4 starter enemies). Every town NPC and enemy sat exactly 0.40 m
  above the drawn walk surface (`above_walk=+0.40`, model soles at local y=0); every guard
  was already flush at 0.00. Cause: an additive `+ 0.4` "skin"/seat lift in
  `globe_world._spawn_town_npc`, `_globe_enemy_surface` and `_zone_spawn_point`, plus the
  hardcoded `r + h + 0.4` in `zone_spawner.gd` (`planar_to_surface`, `surface_for_dir`,
  `body_position`, `ring_point`), which also omitted the drawn tile lift. Gates seat at
  `_globe_angle_surface` (no lift), so they never floated.
- **Fix.** Removed the per-body 0.4 lift everywhere; models stand with their feet at the
  seat. `ZoneSpawner` now adds the drawn-surface lift only (`DEFAULT_SURFACE_LIFT = 0.52`,
  passed `TILE_LIFT` from GlobeWorld via `configure`) and no clearance. Underworld camp
  keeper now stands at `CAMP_HEAD_POS + (0, TILE_LIFT, 0)` and the underworld visitor spawn
  drops its extra +0.4; the moon visitor spawn drops its extra +0.2 (the gates keep their
  authored +0.2 base embed). Guard spawn path unchanged.
- **Live check.** Re-ran the probe: all 25 bodies now measure worst
  `|above walk surface| = 0.003 m`. Native Vulkan frames `game/captures/agent/seat_flush_npc.png`
  (blue-tunic merchant) and `seat_flush_enemy.png` (training dummy) show feet/base on the grass.
- **Tests updated to the flush seat law.** `test_enemy_body_mount.gd` (`SEAT_LIFT` 0.0,
  tolerance 0.10 m), `test_npc_seats.gd` (`SKIN_M` 0.0, ground band -0.05..0.10 m),
  `test_seat_frame.gd` (roster seat drops +0.4) and `test_horde_surface_ring.gd`
  (`DEFAULT_SURFACE_LIFT`). Focused runs all PASS: `test_enemy_body_mount`, `test_npc_seats`,
  `test_seat_frame`, `test_horde_surface_ring`, `test_prop_flora_read`,
  `test_underworld_seat`, `test_moon_seat`, `test_world_boss_placement`,
  `test_zone_containment_arc`.
- `python3 scripts/task_ids.py check`: pass; ASCII/tab lint over changed GDScript pass;
  web PCK repacked.


## Follow-up round 3: live underworld keeper + moon visitor frames

- **Underworld camp keeper.** A Vulkan/Xvfb probe booted the real
  `globe_underworld.tscn` (radius 2000 m, lift 0.0), drove the live visitor path so the
  clipmap recentred on the camp, and measured the Deep Warden: root radius 2000.0000 m
  against drawn ground 2000.0000 m (offset +0.0000 m), lowest visible mesh point 2000.0000 m
  (feet +0.0000 m). Frames `game/captures/agent/seat_flush_underworld_keeper.png` and
  `seat_flush_underworld_keeper_feet.png` (960x540) show the robe hem on the camp ground.
- **Moon visitor measured a residual hover.** Booting the real `globe_moon.tscn` (radius
  1200 m, lift 0.52 m) and a real human `globe_player` through `receive_visitor` showed the
  visitor spawning correctly at `drawn + 1.0 m` (SKIN), but after physics settled it sat at
  radius 1201.0000 m while the drawn landing flat was 1199.9315 m: feet +0.0683 m above the
  ground. Cause: the moon never wired `ground_offset` or `snap_height_provider` into the
  visitor, so the radial snap target was the bare shell (`radius + SKIN`) instead of the
  drawn regolith (`radius + TILE_LIFT + ground_height`). The fixed probe shows the same
  cause: `ground_offset=0.000 snap_provider=false`.
- **Fix (`globe_moon.gd`).** `receive_visitor` installs the moon's ground law on the body
  (`ground_offset = TILE_LIFT` and a snap provider reading `_provider.walk_height` in
  world_root-local direction), saving the body's previous values in meta;
  `release_visitor` restores them so the main world's walk provider survives the return
  transit. Re-measured settled visitor: root radius 1200.9314 m, drawn 1199.9315 m, root
  offset +0.9999 m (= SKIN), lowest mesh 1199.9313 m, feet -0.0002 m. Frames
  `game/captures/agent/seat_flush_moon_visitor.png` and `seat_flush_moon_visitor_feet.png`
  show the hero's boots on the regolith (staged 3.2 m along the flat because the raw landing
  point overlaps the ReturnGate slab; the moon scene authors no light, so the probe added an
  inspection light only). Showcase-point feet offset: -0.0000 m.
- **Test.** `test_moon_seat` gains M9a-M9d (spawn flush, moon ground law installed, settled
  flush, previous law restored on leaving). MOON SEAT: 15 passed, 0 failed.
- `python3 scripts/task_ids.py check` pass; changed GDScript ASCII/tab clean; web PCK
  repacked and `web/game.pck.hash` updated.


## Follow-up round 4: underworld visitor seat, moon gate, mirrored names

- **Mirrored nameplates (all worlds).** `FloatingName.ensure` set
  `billboard = BILLBOARD_ENABLED` and `double_sided = false` only when it CREATED a
  Label3D; the scene-authored `NameLabel` nodes (`deep_warden.tscn`, `npc_base.tscn`,
  `merchant_general.tscn`, `blacksmith_village.tscn`, `village_elder.tscn`) ship with
  billboard OFF and double-sided ON, so from behind a body their text drew mirrored. Cause
  traced from the underworld frame where the Deep Warden stood facing away. `ensure` now
  applies the billboard/single-face law to every plate, new or reused. Live re-render
  `game/captures/agent/seat_flush_underworld_keeper.png` shows "Deep Warden" reading
  left-to-right from behind. `test_world_labels` section F pins all five scenes (57/0).
- **Underworld visitor ground law.** Extracted `game/core/world/visitor_ground_law.gd`
  (`install` / `restore`: ground_offset = tile_lift plus a snap provider over the globe's
  heightfield, previous values saved in meta) and used it from both `globe_moon.gd` and
  `globe_underworld.gd` (`receive_visitor` / `release_visitor`). `test_underworld_seat`
  U10a-e: a visitor moved off the camp flat to drawn terrain +0.330 m settles at
  -0.0000 m from the drawn surface (a bare-shell snap would be -0.330 m inside it), and
  leaving restores the body's previous law (22/0). `test_moon_seat` still passes 18/0.
- **Moon ReturnGate angle + seat.** `globe_moon._build_landing_gate` left the gate with
  the default Node3D basis (world +Y) while the landing site is ~22.5 deg off +Y, so the
  slab leaned 22.5 deg off the ground normal; it also sat +0.2 m above the drawn ground
  and on the arrival point (inside the visitor spawn). It now stands on the radial at its
  own seat (`SeatLaw.face`, up = local radial), flush on the drawn regolith, 2.6 m along
  the flat from the arrival point. Live probe: gate tilt 0.00 deg, base offset -0.0000 m;
  visitor at the raw spawn point feet offset -0.0001 m. Frames
  `seat_flush_moon_visitor.png` / `_feet.png` show the upright gate beside the hero.
  `test_moon_seat` M10a-c pin upright, flush, and clear of the arrival point.
- Checks: `test_world_labels` 57/0, `test_moon_seat` 18/0, `test_underworld_seat` 22/0,
  `test_title_color_law` 39/0, `test_display_setting_readers` 36/0; `task_ids.py check`
  pass; changed GDScript ASCII/tab clean; web PCK repacked and hash updated.


## Follow-up round 5: walking visitors keep their feet on the drawn ground

- **The seat gates only proved a body standing still.** New gate
  `game/tests/test_visitor_walk.gd` (registered in `[world]`, `scripts/testsets.conf`)
  boots the real moon and Deep Root scenes, builds a real `globe_player` visitor with
  its camera rig, and WALKS it with virtual input over uneven terrain: 42.7 m over the
  moon's regolith (terrain +0.345..+4.739 m, span 4.39 m) and 62.9 m off the camp flat
  in the Deep Root (terrain -0.454..0.000 m, span 0.45 m; the path stays at least 80 m
  from camp, clear of the wilds). Every physics frame reads the feet's offset from the
  drawn ground: worst |offset| 0.0002 m (moon) and 0.0003 m (Deep Root) across 420 and
  620 frames. A negative control (same walk, snap target 0.15 m too high) reads 0.1502 m
  back, so the measure can say NO. `VISITOR WALK: 20 passed, 0 failed`.
- **The walk found a real moon defect: the perch check read the main world's terrain.**
  `globe_player._perch_height` compared the snap provider's walk height with
  `TerrainGen.terrain_height` (the main world's ground law). On the moon that measured the
  -0.6 m regolith as a +7.3 m walk-over "cap" over the main world's -8.5 m ground at the
  same direction, so `snap_enabled` flipped OFF on every other frame of the walk (probe:
  `snap-off 120 of 240 frames`) and the body rode the coarse `SurfacePad` collider instead
  of the radial snap. `_perch_height` now reads the owning world's `terrain_h_at` seam
  (the same seam `_terrain_only` already used), and `globe_moon.gd` /
  `globe_underworld.gd` expose `terrain_h_at(wpos)` over their own clipmap (`W2`/`U2` pin
  the moon seam at +0.344 m against the main world's -8.476 m at the same direction).
  After the fix the moon walk keeps `snap_enabled` true on all 420 frames.
- **Steering fix in the gate.** A bare `globe_player.gd` instance has no `CameraPivot`, so
  it ignores `look_yaw` and walks local north; the gate builds the hero's pivot + camera
  rig (the `globe_world` pattern) and drives the picked heading with `look_yaw = -az`
  (`Forward(yaw) = north cos(yaw) - east sin(yaw)`).
- Checks: `test_visitor_walk` 20/0, `test_moon_seat` 18/0, `test_underworld_seat` 22/0,
  `test_body_seat_law` pass; `task_ids.py check` pass; changed GDScript ASCII/tab clean.


## Follow-up round 6: AAA terrain, biome, props and marker-model passes (four parallel lanes)

- **Terrain** (`terrain_splat.gdshader`, `scripts/gen_terrain_skins.py`,
  `data/textures/terrain/*.png`, `test_terrain_splat_skin.gd`): four zero-sampler shader
  terms -- micro-cavity shading from the blended layer height (`u_cavity_ao`, faded under
  snow), a distance-weighted ~250 m regional tone field (`u_broad_tone`), altitude-keyed
  cliff ledges + vertical seep streaks inside the existing crag gate (`u_strata_alt`, so
  the LOW tier pays nothing), and a grass-weighted meadow dry/lush hue lean
  (`u_meadow_lush`). Sampler count stays 3 (budget <= 7). The tile generator adds a slow
  multi-scale zone drift and richer per-skin detail (grass straw/deep-green patches and
  clover dabs, dirt cracks/dust drifts, rock iron-vs-slate zones, sand ripples, forest
  twigs, bolder scree variety, gentle snow swell); `gen_terrain_skins.py --check` matches
  the regenerated tiles. `test_terrain_splat_skin` 105 checks all green,
  `probe_terrain_uv_frame` PASS.
- **Biome** (`world_content_{main,moon,underworld}.tres`, the five
  `data/biomes/biome_underworld_*.tres`, `terrain_gen.gd` builtin fallback colours,
  `test_biome_bands.gd`): 17 main-world ground palettes separated by hue (deep/shelf/lake/
  river water, cool sand shore, golden desert/savanna, slate alpine, lichen tundra, deeper
  greens, blue-green alpine meadow, olive steppe, rust badlands; every pair differs by
  >= 0.08 in some channel) with grass raised in turf bands and cut in desert/shore/
  badlands; unbatched detail/tree stay under the web ceiling (max detail 320, max trees
  170). Moon rows: warm-grey regolith, cool basalt crater, pale warm rim. Underworld rows
  and the five biome bands get distinct dark/accent palettes and balanced emission (jade
  crag veins 0.6, aqua mycelium 0.85, luminous odd grasses 0.75; grove and stalagmites
  stay unlit per lore). `test_biome_bands` 26/0, `probe_biome_skin` 37/37,
  `test_ground_provider` pass, `test_world_biome_records` 24/0, `test_biome_sites` 80/0,
  `test_biome_reachability` pass, `test_swamp_biome` 20/20, `probe_conjured_ground` 29 pass.
- **Props** (`prop_layer.gd`, `foliage_wind.gdshader`, `test_foliage_look.gd`): the near
  shrub is a 5-lobe shaded cluster inside the old unit ball (same MultiMesh batch, same
  `detail_seat_radial` seat); species bark gets a cached procedural grain + normal
  NoiseTexture2D in triplanar mapping around the species colour; canopy/shrub lobes carry
  height + sun-side volume shade (crown ~0.99 vs skirt ~0.71 luminance); per-stone rock
  colour drifts around the biome hue (92 distinct colours over 96 stones); rock meshes
  gain angular ridge facets inside the bounded envelope; foliage tips get a small gloss
  lift (roughness 0.84x, specular 1.6x). `test_foliage_look` 36/0 (10 new legs),
  `test_prop_flora_read` 27/0, `test_prop_flora_round10` 22/0,
  `test_prop_ground_agreement` pass, `test_prop_batch` pass.
- **Models** (`tools/gen_marker_models.gd`, `data/models/markers/*.glb`): the three spawn
  markers gain fallen rubble on the steps, wedge stones at the pillar feet, and stepped
  creepers with alternating leaf pairs that hug the pillars/faces and spill under the
  lintel. A build gate keeps every mesh AABB inside the authored box (1.6x2.8x0.5,
  2.2x4.4x0.6, 0.7x2.12x0.7) with vertex colours present; the generator is deterministic
  (same sha256 on two runs); verts 3,736->5,272, 5,592->8,232, 1,848->2,952. Node names,
  colliders, seats and ids unchanged. `test_marker_night_floor` pass,
  `probe_spawn_dressing` pass.
- **Integration**: one central `godot --headless --import` after the lanes finished; web
  PCK repacked (`web/game.pck.hash` d69529bd...). Post-import checks: `test_parse_check`
  1371 compiled / 0 broken, `test_terrain_splat_skin` 105 green, `test_biome_bands` 26/0,
  `probe_biome_skin` 37/37, `test_foliage_look` 36/0, `test_prop_flora_read` 27/0,
  `test_prop_ground_agreement` pass, `test_prop_batch` pass, `test_marker_night_floor`
  pass, `probe_spawn_dressing` pass, `probe_prop_density` 4/0, `test_prop_biome_dress`
  31/0, `test_moon_seat` 18/0, `test_underworld_seat` 22/0, `test_visitor_walk` 20/0.
- **Preview check (Freebuff Browser panel, web build)**: the new PCK was fetched by its
  new hash and the boot journey menu -> login -> continue offline -> lobby -> Human
  Warrior -> enter world succeeded; the browser console shows no shader or script errors
  (only the expected offline-service connection refusals). Spawn frame
  `game/captures/agent/web_aaa_03_spawn.png` (and zoom crops): deep-green meadow with blade
  strokes and clover dabs, a multi-lobe tree, layered horizon. The cloud preview runs at
  about 1.6 fps under software WebGL, so a long walk could not be driven there; terrain
  traversal stays covered by `test_visitor_walk` and the headless suite.


## Follow-up round 7: live web capture pass (markers, daylight terrain, moon, underworld) and fixes

- **Build under test.** Web PCK repacked (`web/game.pck.hash` 976188f3... at capture
  time; re-exported on the rebased base as 0a036140..., see the last bullet), served over
  HTTP from `web/` and loaded in the Freebuff cloud browser. Boot journey: main menu ->
  login -> continue offline -> lobby ("No heroes yet" after the runner restart, so a new
  Human Warrior was created through Character Select) -> `GlobeWorld`, spawn
  (0, -1.0, -0.253), on_ground true. Every frame is an in-page capture
  (`SynmergiaAgent.see({inline})`, saved through the local `/__save` endpoint) written to
  `game/captures/agent/` (gitignored).
- **Live frames.** Main-world night markers (`web_t2_05_moongate.png`,
  `web_t2_06_ancient_door.png` + crop, `web_t2_07_concord_stone.png`), moon
  (`web_r7_20_moon.png`, `web_r7_21_moon_view.png`, `web_r7_22_moon_side.png`,
  `web_r7_23_moon_gate.png`), underworld landing (`web_r7_10_underworld.png`), camp
  (`web_r7_11_underworld_b.png`), cistern (`web_r7_12_underworld_cistern.png`), lava
  lake (`web_r7_13_ulake_0.png`, `web_r7_13_ulake_1.png`), return legs
  (`web_r7_14_return_main.png`, `web_r7_24_return_moon.png`), daytime hill vistas
  (`web_r7_40_vista_east.png`, `web_r7_41_vista_ne.png`: 97 m hill 750 m west of spawn,
  00:07-00:09 UTC, dawn sun), fixed-build markers in daylight
  (`web_r7_50_door_fixed.png` + crop `web_r7_51_door_crop.png`,
  `web_r7_52_concord_fixed.png`, `web_r7_53_moongate_fixed.png`).
- **Fixed: Ancient Door see-through slit.** The inner recessed slab in
  `game/tools/gen_marker_models.gd` stopped at y 0.91 while the lintel bottom is at
  y 1.06, so a 15 cm slot ran across the door and the background showed through it (seen
  in `web_t2_06_crop_door.png`). The slab is now `Vector3(0, 0.025, 0)`,
  `Vector3(fw, 2.11, size.z - 0.18)` with its top tucked 2 cm into the lintel; regenerated
  GLBs (`marker_ancient_door.glb` changed, the other two byte-identical), `--import` ok.
  Live crop `web_r7_51_door_crop.png`: recessed stone under the lintel, no background.
  Colliders, seats, ids and bounds unchanged.
- **Fixed: broken return from the moon / Deep Root.** `globe_moon.gd` no longer adds a
  `MainWorldMarker` that stole the `world_root_main` lookup; `globe_world.gd` registers
  its own `world_root` in that group at boot and gains `receive_visitor(body)` (reparent
  under the scene, `bind_to_world("main")`, main planet_center/radius/gravity,
  `ground_offset = TILE_LIFT`, walk provider, seat from the `main_return_pos` stamp the
  side gate (`moon_gate.gd`) stamps when leaving `main`, spawn-seat fallback, zero
  velocity, pad update, `begin_loop`). `globe_world._physics_process` stands down while
  the player is off-world (`_is_player_away`), so the Deep Root camp at y 2000 (past
  SHIFT_RADIUS 1500) no longer rebases the main world. Live: Sunward Gate -> main seat
  (-0.002, -7.0003, 0.518), planet_center restored, on_ground true; Earthward Gate ->
  (-0.002, 6.977, -0.142). Before the fix the hero came home floating over the sea
  (`web_t2_10_after_return.png`).
- **Fixed: stale main-world zone toast on another globe.** `zone_manager.gd` gains
  `_off_world_scope` and skips off-world bodies in `process_seamless_transitions`, the
  spatial detector and the fallback detector: landing on the moon no longer announces
  "Entered: Gloamwood Meadow" and the return frame no longer announces the capitol; the
  underworld landing keeps "The Root Camp".
- **Test.** `test_globe_gates_guards.gd` gains `_leg_return_home` (hatch conjure -> moon,
  seat stamp, main world at rest while away, no rebase at radius 2000 m, return gate ->
  home parent/seat/frame/gravity/fold-back): 45 checks, 0 failed. `probe_world_lattice`
  111 pass, `test_parse_check` 1371 compiled / 1 baselined / 0 broken on the capture
  build, `test_moon_seat`, `test_underworld_seat`, `test_visitor_walk`,
  `test_zone_entry_detect`, `test_zone_seam`, `test_bout_return_zone`, `test_zone_announce`
  exit 0. `probe_underworld` exits 1 on the Warden surface check, pre-existing (same
  result with the source changes stashed).
- **Rebase onto the renumbered key.** The branch was re-based onto the current `cairn`
  and the task key renumbered to `T040-SYN-0PKXD` (9c61d4fe..2450e3ba, 7ada90f1); the
  round-7 changes were re-applied on that base (`globe_world.gd` also carries the later
  `_zone_manager` cache and `terrain_on` room toggle), the GLBs regenerated (door sha256
  eb20899a..., identical to the captured build), the web PCK re-exported
  (`web/game.pck.hash` 0a036140..., 196,262,128 bytes). Checks re-run on the new base:
  `test_globe_gates_guards` 45/0 RECEIPT PASSED, `probe_world_lattice` 111 pass,
  `test_parse_check` 1372 compiled / 1 baselined / 0 broken, `task_ids.py check` pass.
  The live browser pass above ran on the pre-rebase build; the round-7 code and GLB
  bytes are identical.
- **Seen and left as notes (not fixed here).** Moon: the sky shows the main world's night
  sky (green horizon band, no airless black, no Earth disc in view); the
  "Horde - Meadowhaven Wave 1/2" banner stays on screen. Underworld: primitives (flat
  teal prisms/cones, cyan walls, flat orange lava field) read as placeholder; the
  lava-lake frame takes burn damage and the camera sits under the surface at the
  teleport seat. Main world: the meadow still reads bright lime green with dark blade
  speckles and a visible tile repeat; the Concord Stone reads near-black blue-grey
  against the grass.

### Top 10 AAA terrain / biome / props wins (candidates, not started)

1. **Wire the 23 dead detail builders and batch near-chunk families (issue #341).** Near
   boulders and deep beds are missing while the draw bill carries unbatched families.
2. **Retune the meadow ground albedo/texture.** Pull saturation down from neon lime,
   lower the speckle contrast, enlarge patches and break the visible tile repeat.
3. **Macro colour/tone drift and worn trails (50-400 m).** Slow regional tone plus tinted
   paths from the plaza to the gates and into the hills.
4. **Aerial perspective and cloud shadows for far ridges.** Hazy distance matched to the
   sky and moving cloud-shadow patches on the mid-ground.
5. **Biome blending and landmark silhouettes.** 20-40 m palette blends at band edges and
   one strong silhouette (ridge, monolith, tree clump) per biome.
6. **Near-ring clustered tufts and wildflowers.** Cluster the single dark tufts with size
   falloff and add denser poppy/white flower drifts.
7. **Rock/cliff material and boulder batching.** Triplanar grain + normal, wet base line,
   moss on top faces, near boulders in one MultiMesh.
8. **Shore and water edge.** Wet-sand darkening, foam line, shallow-water tint, puddles
   in low meadow dips.
9. **Spawn-marker stone material.** One shared stone shader (triplanar grain, AO in the
   carved recess, moss, consistent tint) so the Concord Stone, Moon Gate and Ancient Door
   read as one set.
10. **Moon and underworld dress.** Airless black sky + Earth disc, crater rims and
    boulders on the moon; real rock meshes, a textured molten surface with rim glow and
    dark basalt banks in the underworld.

### Open issues found worth picking next

- **#341** Terrain lane: 23 unfinished per-instance detail builders + unbatched near-chunk
  families - direct match to win 1, smallest change with visible close-range payoff. Note:
  the cairn history shows a delete attempt (T036) already reverted in favour of this lane.
- **#328** World round 15: five placeless biome zones, horde boss XP, Sundered Sea bed
  re-streaming - matches the moon horde banner and the re-stream gaps seen live.
- **#339** Model lane: the `.webp`-EXTERNAL GLB is the shape Godot imports - asset-size
  win for the web bill.
- **#336** Web client asset bill (game.pck + game.wasm; `index.html` fileSizes stale).
- **#338** Headless parse gate resolves bare autoload identifiers by compile order (the
  cairn history already carries T019/T020 for this; keep as solved-by-cairn check).
- **#337** Old tool versions: gltfpack 1.3 (npm) and the pinned engine.
- **#196** LOD for shipped models; **#194** player body model (flat box hero in every
  frame); **#193** 25 enemies ship with no GLB; **#195** one repeatable
  Blender -> GLB -> ModelData script.
- Not picked: #340 (open PR), #309, #293, #292, #98 (CI / fleet / deps / staging).
