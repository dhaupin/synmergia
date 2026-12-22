# T073-SYN-CPQYS: AAA terrain wins 4, 5, 6, 7, 8, 10 and the rest of issue #341

Task key: T073-SYN-CPQYS (`python3 scripts/task_ids.py next --offline --lane SYN`).

Base: `origin/staging` 7c34fa7e + `origin/cairn` e636704f merged into the
branch (PR #344, base `cairn`). Scope: grab latest staging and cairn, make the
branch mergeable, then continue the top-10 AAA terrain wins from
`labs/reports/T040-SYN-0PKXD_AAA_POLISH.md` (4, 5, 6, 7, 8, 10) and finish
issue #341 (every per-instance detail builder gets a live game caller). Four
parallel subagents owned non-overlapping files: ground shader + clipmap
(wins 4, 5a, 8), props (wins 6, 7), landmarks + garnish (issue #341 rest, win
5b), sky bodies (win 10). The lead merged, integrated, tuned from live noon
frames, exported the web pack and ran the live preview.

## 1. Latest staging + cairn: PR #344 is mergeable

- Local remote-tracking refs were stale (single-branch clone; `git fetch origin
  staging cairn` only wrote FETCH_HEAD). Explicit refspecs fetched the real
  heads: `origin/staging` 7c34fa7e ("Icons and assets" 7b5c49db + pck hash
  refresh) and `origin/cairn` e636704f (the same two commits + dict-store
  `load_prefix` perf, planner memo, docs).
- Merged `origin/staging` in f0923056 (one conflict: `web/game.pck.hash`, took
  theirs for the merge), then `origin/cairn` in ad75ab99 (clean). Re-imported
  and re-exported the web pack from the merged tree: 12,325,132 bytes,
  sha256 `319b4d429812f35abbedf413836eaa574677cd8f29fc6ba9681b946412d251cc`
  (commit 0b50235d). `git merge-base --is-ancestor origin/cairn HEAD` and
  `origin/staging HEAD` both hold, so PR #344 has no conflicts with `cairn`.
- Pushed `feat/T050-SYN-SX9SP-terrain-detail-batch` (0b50235d) before the new
  round work started.

## 2. Issue #341 rest: all 22 detail kinds now run live through `place_detail`

Before this round only 10 of the 22 detail kinds were placed by the live game
(`_dress_biome_landmarks`); 13 kinds had no live caller. Now every kind is
placed in the main globe at world build, paint only (no `site_id`, no
colliders, no harvest nodes):

- **Biome landmark dress** (`globe_world.gd` `_dress_biome_landmarks`): table
  grown from 3 to 7-8 sprigs per landmark kind (ring reach 6.5-15.6 m, seated
  on `walk_surface_h`), 17 land kinds: cactus, drygrass, panscrub, ore, bush,
  stump, log, fern, mushroom, broadleaf, flower, mycelium, berry, tallgrass,
  pinesapling, lichen, wildflower. Live: 39 sprigs / 73 drawn parts.
- **Plaza skirt** (new `game/entities/detail_garnish.gd`, 417 lines, RefCounted,
  loaded by path): 16 authored clumps (47 sprigs planned, 42 placed live) on
  the spawn plaza ring r 14-46 m, inside the 75 m settlement reserve the chunk
  scatter keeps clear: flower 7, tallgrass 5, bush 6, mushroom 5, fern 4,
  wildflower 4, ore 3, mycelium 2, stump 2, log 2, berry 2. Every sprig is
  filtered by `_spot_ok`: >= 9 m from spawn, clear of built `village_frames`
  seats (footprint + 2.5 m) and `VillageProps.structure_seats` (8.5 m), and
  >= 3 m off every `worn_trail_segments` chord in the shader's tangent-plane
  law (measured: min 5.3 m to trail centre, min 14.2 m from spawn; clearance
  past Hall 12.9 / Forge 7.9 / Signpost 8.9 / Store 9.3 m).
- **Shore tideline** (`ShoreTideline` in `detail_garnish.gd`): bounded coast
  scan from spawn (12 bearings x 30 steps from 1250 m + bisect; sea level from
  `TerrainGen.sea_level`), coast found at 1194 m (`shore_r_m=1194`); places
  shell, wrack, reed, cattail, marisco x 2 (10/10 planned) each inside its wet
  band (reeds/cattail/marisco sea -0.22..+0.55 m, shell/wrack +0.05..+0.95 m).
- **Wiring** (`globe_world.gd`): `_build_biome_landmarks` now calls
  `_dress_world_garnish()` unconditionally, so the hub skirt still runs when
  the atlas has no landmark rows. `world_garnish` receipt var carries
  `{hub, shore, kinds, ...}`.
- **Tuning found in the live noon frame**: the first noon capture showed the
  new hub sprigs as big yellow lollipops (the `detail_record` defaults were
  larger than any scattered site). `detail_record` defaults retuned: FLOWER
  `stem_h` 0.55 -> 0.30, `r_h` 0.14 -> 0.06; WILDFLOWER `patch_r` 0.90 ->
  0.80, `stem_h` 0.80 -> 0.58, `bloom_n` 7 -> 6. `hub_plan` now rotates
  `pal` (0..3) so the skirt mixes yellow, violet, red and white blooms.
- **Receipts**: `probe_prop_density` 7 passed, 0 failed:
  `kinds=22/22 missing=[]`, `GARNISH: hub=42/42 shore=10/10 shore_r_m=1194`.
  `test_prop_batch` ALL PASS (0 fails), `probe_prop_layer` ALL PASS.

## 3. Win 4: aerial perspective + cloud shadows

`game/data/shaders/terrain_splat.gdshader` (+133 lines additive):

- **Aerial perspective**: `u_haze` (0.55), `u_haze_color` (0.46, 0.56, 0.69),
  `u_haze_start_m` (160), `u_haze_full_m` (1800). Far ground fades toward a
  horizon airlight (`haze_air` modulated by the existing `broad` field);
  no-op under 160 m. 0 disables.
- **Cloud shadows**: `u_cloud_shadow` (0.40), `u_cloud_scale` (0.0052),
  `u_cloud_speed` (0.011), `u_cloud_wind` (0.86, 0.50), `u_cloud_tint` (0.62,
  0.68, 0.78). Two `_macro_tone` octaves in the ground plane drift on `TIME`,
  soft `smoothstep(0.50, 0.70, ...)`, faded in over 3-26 m past the feet, soft
  multiplicative darkening/cooling. 0 disables.
- Binding (`globe_clipmap.gd` `_bind_atmosphere()`, called from
  `_skin_material()`): tier values HIGH haze 0.62 / cloud 0.45 / edge 0.55,
  MEDIUM 0.48 / 0.30 / 0.45, LOW 0.34 / 0.0 / 0.32; constants `HAZE_COLOR`,
  `CLOUD_TINT`, `HAZE_START_M`, `HAZE_FULL_M`, `CLOUD_SCALE`, `CLOUD_SPEED`,
  `CLOUD_WIND`, `BIOME_EDGE_M`.

## 4. Win 5: biome edge blending + landmark silhouettes

- **Shader half (5a)**: `u_biome_edge` (0.45), `u_biome_edge_m` (30). Right
  after the layer weights arrive, a two-octave field (30 m + 11 m) warps each
  MIXED weight (`w + w*(1-w)*edge_k`, zero outside a transition, so a pure
  vertex is never touched), then renormalizes `w`/`w2`. Band palette changes
  blend over 20-40 m as an organic edge.
- **Props half (5b)**: `game/entities/biome_landmark.gd` - one stronger
  silhouette per biome landmark: badlands arch 11.3 -> 13.6 m (pillars +-3.6 m,
  taller hoodoo), jungle shrine 11.3 -> 13.4 m (5 tiers + taller spire),
  taiga stela 11.6 -> 13.6 m (10.8 m shaft, 7 rune bands, 2.3 m ring stones),
  savanna totem 12.5 -> 13.5 m (taller poles, +-3.3 m horns, 12-ray sun disc),
  tundra cairn 7.5 -> 12.8 m (12 slabs, 12 lichen patches, 7.6 m traveller
  post). Pivot law, palettes, PropCollider footprints unchanged.
  `probe_biome_landmark`: 79 passed, 0 failed.

## 5. Win 6: near-ring clustered tufts + denser wildflower drifts

`game/core/world/prop_layer.gd`:

- `_append_tuft_clump()`: a tuft site becomes a clump - centre tuft 0.95-1.40 m
  plus 1-3 rim tufts 0.36-0.86 m out at 0.72-1.05 x falloff scale, each rim
  seated via `ground_height` at its own dir and skipped in standing water.
  Tuft site shares were trimmed in every biome and the freed band reassigned
  to non-harvest kinds (tallgrass, fern, flower, berry, drygrass, panscrub,
  cactus, lichen, broadleaf, reed, pinesapling).
- `_append_wildflower_companion()`: ladder wildflower sites in grassland,
  savanna and alpine meadow add a companion patch 0.8-1.6 m away (same
  palette, hue +-0.06, 25% skip) behind the same refusal/rock/water gates.
- `_drift_advance()`: wildflower drift sites emit 2-4-patch clusters (0.8-2.2
  m, same palette stop, hue +-0.06) capped at `want`; cluster loop stays
  inside one slice so sliced stages resume identical.
  `WILDFLOWER_DRIFT_KM2` 8500 -> 11500 (line 88).
- Removed the unused `_lichen_col` helper (zero refs repo-wide); kept
  `_wildflower_palette` (read by `test_prop_flora_round12`).
- `probe_world_perf` spawn chunk: 19 MultiMesh / **7098 -> 9684 instances** /
  8 materials (unchanged), Tufts 12 -> 16 batches, Wildflower 3457 -> 4741.
  Same draw-call count; +36% instances.

## 6. Win 7: rock / cliff material

- New `game/data/shaders/rock_detail.gdshader` (138 lines): spatial shader for
  rock, scree and boulder MultiMeshes. Planet-space 3-octave value-noise grain
  + mottling on the per-instance `COLOR` tint, procedural bump from the grain
  gradient, crevice darkening on down-turned faces, patchy moss on radial-up
  faces (`u_moss_top`, `u_moss_amount`, `u_moss_tint`; warm rust/sandstone
  tints stay mostly bare), wet base band + gloss above the sea surface
  (`u_sea_radius`, `u_wet_band_m`, `u_wet_darken`, `u_wet_roughness`; off when
  `u_sea_radius <= 0` or `u_planet_radius <= 0`). No textures, no TIME, no
  screen reads.
- `prop_layer.gd`: `planet_center` var (L299), `ROCK_DETAIL_SHADER_PATH`,
  `_rock_detail_shader()`, `_bind_rock_detail()` (binds `u_planet_center`,
  `u_planet_radius = radius_m`, `u_sea_radius = radius_m + ground_lift +
  provider.sea_level()` on every read), `_rock_detail_material(key, tint,
  rough, moss)` with the old StandardMaterial3D grain fallback when the shader
  is absent. `_rock_batch_material()`, `_boulder_batch_material()`,
  `_boulder_material()` now return `Material`; boulders keep their T071
  spec-radius scaling; `_boulder_material()` keeps `u_moss_amount = 0` (it has
  its own MossCap), the batch materials use 0.85.
- `globe_clipmap.gd set_planet_center(c)` now mirrors the centre into
  `_prop_layer.planet_center` (so a floating-origin shift keeps the rock
  shader's radial frame true).
- Pins in `test_prop_batch` B11a-g: the one shader material, cache, planet
  frame + sea radius bound and re-bound on shift/lift, Rock batch carries it,
  uniform pins, fallback kept.

## 7. Win 8: shore and water edge

`terrain_splat.gdshader` + `globe_clipmap.gd`:

- `u_sea_radius` = sea-surface radial distance from the planet centre (`radius +
  draw_lift + _sea` when `_sea > -900`, else `-1.0` = the whole shore block
  is off; convention matches the trail chords). `_bind_shore()` binds it and
  the band widths; `u_puddle` rides the tier (HIGH 0.55, MEDIUM 0.40, LOW 0.0,
  0 without a sea).
- **Wet sand**: lapping band up to `u_shore_wet_m` (1.8 m) above the waterline
  with one slow surge (`sin(TIME * 1.35 ...)`), desaturated + darkened by
  `u_wet_sand_tint` (0.58, 0.55, 0.50).
- **Foam line**: broken `TIME`-animated pale line (`u_shore_foam_m` 0.45 m,
  `u_foam_color`), flat ground only, noise-broken, clamped to 0.85.
- **Shallow-water tint**: bed to 2.2 m under the sea line shifts toward
  `u_shore_tint` (0.10, 0.26, 0.26) teal; snow suppresses the whole shore and
  puddle block.
- **Puddles**: flat grass-dominant ground gets a noise-masked dark glossy
  patch; sheen block after the pinned wet/snow roughness law lifts ROUGHNESS to
  0.24 and SPECULAR to 0.70 scaled by `sheen_w`.
- **Tuning after the live noon frame**: the first noon capture (`web_t073_noon_
  spawn_default.png`, pack 1452d957) showed a large dark puddle over the flat
  spawn apron and a bluish sheen on the trail. The puddle block now: keeps off
  the hub apron (`puddle_far = smoothstep(30.0, 90.0, hub_m)` on the same
  `u_trail_origin` / `u_planet_radius` frame), never sits on the trail
  (`trail_cover = trail_w * u_trail_mix` mask), covers less (`smoothstep(0.66,
  0.80, pf)`), darkens softer (`albedo * (0.60, 0.66, 0.72)` mixed with
  `u_puddle_tint` 0.20 at `puddle * 0.62`) and scales the sheen by 0.60.
  `test_terrain_splat_skin`: **129 checks, ALL GREEN** (10 new ground checks +
  the puddle guard check; the old trail-mix string pin now watches
  `trail_cover = trail_w * u_trail_mix;` + `mix(albedo.rgb, earth,
  trail_cover)`).

## 8. Win 10: moon and underworld dress

- **Moon** (`globe_moon.gd` + `moon_provider.gd` + new
  `starfield_sky.gdshader` 87 lines): `MoonEnvironment` WorldEnvironment
  (sky shader: black vacuum, two star layers, galactic band, hard sun disc;
  cool ambient 0.24, `fog_enabled = false`, glow); `MoonSun` DirectionalLight3D
  (energy 1.35, cool white, orthographic shadows to 180 m); Earth disc
  (`_build_earthrise`) seated directly on the earthrise vector **31 deg above
  the landing horizon** toward the crater (ParentSky's locked-moon vector is
  (-1,0,0) in the equator plane while the landing sits 22.5 deg off the pole,
  so ParentSky's Earth hung 18.4 deg below the horizon), gibbous via a pinned
  `sun_dir` (sun dot 0.90). `moon_provider.rock_specs(face)` /
  `boulder_specs(face)` now return real per-face specs bucketed by
  `PropChunk.face_containing` into `TerrainGen.RockSpec` / `BoulderSpec` so the
  existing PropLayer rock/boulder MultiMesh batch draws them: crater rim ring
  40 rocks (scale 1.5-3.4) + 22 boulders (radius 2.6-5.5 m), 5 secondary
  craters (9 rim rocks + 3 boulders each), regolith spiral 84 rocks + 12 lone
  boulders.
- **Underworld** (`globe_underworld.gd` + new `molten_flow.gdshader` 102 lines,
  `basalt_bank.gdshader` 91 lines): `LakeBanks` MultiMesh (34 basalt rocks),
  `_stone_mesh()` lumpy `ArrayMesh` rock / tapered stalagmite spire (cached),
  `_basalt_mat()` basalt shader used by crag ring, stalagmite runs and the lava
  lake basin/curb; `_build_lava_lake` melt uses the molten ShaderMaterial
  (drifting dark crust plates, glowing cracks/veins, contact rim glow, fresnel,
  `u_tide` driven in `_process`); new `LakeGlow` OmniLight3D; `_lava_mat` is
  now `ShaderMaterial`.
- Pins: `test_moon_seat` +M11a-d **22 passed, 0 failed**; `test_underworld_seat`
  +U11a-c **25 passed, 0 failed**; `probe_underworld` 46 checks with the
  pre-existing `FAIL the Warden stands ON the surface` (same as T040).

## 9. Checks

| check | result |
|---|---|
| `test_terrain_splat_skin.gd` | 129 checks, ALL GREEN |
| `test_worn_trails.gd` | 28 passed, ALL GREEN |
| `test_prop_batch.gd` | ALL PASS (0 fails) |
| `test_prop_flora_round10.gd` / `round12.gd` / `flora_aaa.gd` / `biome_dress.gd` | 22/0, 35/0, 17/0, 31/0 |
| `test_prop_ground_agreement.gd`, `probe_prop_layer.gd`, `probe_world_perf.gd` | ALL PASS (perf: 19 MultiMesh, 9684 instances, 8 materials) |
| `probe_prop_density.gd` | 7 passed, 0 failed; `kinds=22/22 missing=[]`; `GARNISH: hub=42/42 shore=10/10 shore_r_m=1194` |
| `probe_biome_landmark.gd` | 79 passed, 0 failed |
| `test_moon_seat.gd` / `test_underworld_seat.gd` | 22/0, 25/0 |
| `test_globe_gates_guards.gd` | 56 checks, 0 failed |
| `test_visitor_walk.gd` / `test_ocean_rebase_frame.gd` | 20/0, 15/0 |
| `godot --headless --import` / `--export-pack "Web Default"` | exit 0, 0 script/shader errors |
| `scripts/testsets.conf` | no new test files this round (extensions only) |

Known noise: fontconfig in script mode, "Mesh created without vertex array",
"1 resources still in use at exit", the pre-existing `String.get` script error
in `test_globe_gates_guards._leg_portal`.

## 10. Live web verification

- Normal pack (real sky phase, night at 07:49 UTC): `web/game.pck` 12,383,736 B,
  sha256 `84dfde18e502dd8a638ad0961e01d48b08c83b4922910febbbac0bed03eab7f2`;
  the page fetched `game.pck?v=84dfde18...` (200), booted Start -> Continue
  offline -> Create New -> Human -> Warrior -> Enter World -> GlobeWorld ready;
  **no SHADER ERROR and no SCRIPT ERROR in the console** (only the expected
  offline probe `ERR_CONNECTION_REFUSED`), so the new terrain + rock shaders
  compiled on WebGL2. Frame: `web_t073_spawn_real.png` (night sky, stars, hub
  sprigs at the gate). This pack was exported before the puddle/flower retune.
- Noon QA pin (`world/sky_phase=0.25`, `project.godot` reverted after each
  export): first capture pack 1452d957 -> `web_t073_noon_spawn_default.png`
  (found the spawn puddle blob and the lollipop sprigs); retuned capture pack
  `b0c30bbd...` -> `web_t073_noon_spawn_v2.png`, `web_t073_vista_noon.png`,
  `web_t073_gate_back_noon.png` (three green bush sprigs beside the gate).
- Final tracked pack re-exported from the merged tree with the QA pin removed
  (`world/sky_phase=-1.0`): 12,384,232 bytes, sha256
  `0cc64135f08dd31237d7299d36499dac7beb1274f4cfb1ae748438fb26f1df58`
  (`web/game.pck.hash`).
- Pixel probes (vs the T072 noon frames at the same seats, scaled for the
  taller viewport):
  - spawn grass right (232, 246, 221) vs T072 (232, 246, 221): unchanged.
  - spawn trail core (27, 29, 34) vs T072 (25, 28, 33): unchanged dark navy at
    this angle (the puddle sheen is gone; the brown reading is in the gate
    frame).
  - spawn far hill (226, 235, 219) vs T072 (231, 237, 222): slightly hazier.
  - spawn dark foreground blob (54, 54, 47) vs T072 (58, 58, 50): pre-existing
    (present in the T072 noon frame too), not a puddle.
  - vista: `web_t073_vista_noon.png` shows the new violet wildflower clumps in
    the mid-ground; far terrain at noon is still pale.
- Shore frame attempt: `go_to` to the coast seat (world -30.36, 1175.1,
  153.56; 10 m landward of the found coast at 1250 m / 1194 m arc from spawn)
  left the cloud browser page unresponsive for more than 2 minutes (software
  WebGL with the full-screen sea shell); the page was reloaded. The shore
  wet-sand / foam / shallow tint / puddles were **not viewed live**.

## 11. Not verified visually / follow-ups

- Not viewed live: shore and water edge, rock/boulder shader on a boulder
  frame (only compiled and pinned), moon starfield / Earth disc / crater rocks,
  underworld molten surface / basalt banks / rock meshes, landmark silhouettes
  from distance, cloud-shadow drift over time (stills only), and the night
  look at spawn after the puddle/flower retune (the night frame is the earlier
  pack 84dfde18). The shaders were compiled by WebGL2 for the main globe only
  (terrain + rock); the moon/underworld shaders were hand-reviewed and parsed
  headless only.
- Win 9 (spawn-marker stone material) was not started: round 90's
  `MarkerMaterial` already gives Concord Stone, Moon Gate and Ancient Door one
  shared triplanar grain + normal + carved vertex shading + night floor; what
  is left is moss on ledges and AO in carved recesses.
- The wildflower head law (`wildflower_head_radius` 0.14-0.22 m) is the
  existing batch law and still reads as large blooms at 1-3 m; it is pinned by
  the round-12/15 tests and was not changed.
- Spawn chunk instance count rose 36% (7098 -> 9684) at the same 19 MultiMesh
  / 8 materials; watch the web frame time on a low-end device.
- The port-3001 preview server hostname changes after a runner restart; reopen
  the dev server (port 3001) to get the signed-in preview hostname.
