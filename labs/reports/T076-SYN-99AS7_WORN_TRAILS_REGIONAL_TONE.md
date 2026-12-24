# T076-SYN-99AS7: worn trails + slow regional tone drift (top-10 win 3), kelp gather door

Task key: T076-SYN-99AS7

Scope: start top-10 win 3 (slow macro colour/tone drift and worn trails) on
the latest `cairn` (merged `c36b8aa0` into the PR #344 branch, merge commit
`37b18837`), add the missing live gather door so a kelp plant at Sundered Sea
bed 0 can be harvested by the player, and verify both in live web frames. The
live frames also exposed one defect in the deep beds (tilted strands/spires),
fixed here.

## 1. Worn trails

- Law (`game/scenes/worlds/terrain_gen.gd`, after `road_defs`):
  `worn_trail_defs(world_seed)` -> `[{id, half_m, pts}]` and the shader table
  `worn_trail_segments(world_seed)` -> `[{a, b, half_m}]`, capped at
  `WORN_TRAIL_SEG_MAX = 16` (15 emitted) so the clipmap's uniform arrays stay
  fixed-size.
  - `trail_moon_gate` (bearing 92 deg) and `trail_ascent_gate` (-92 deg): the
    `world_content_main.tres` gate rows; start 2.0 m from `SPAWN_CENTER` (the
    hero's own feet stay clear), end on the 10 m gate seat, 0.6 m mid-chord
    bow, half-width 1.35 m.
  - `trail_into_the_hills`: from the plaza rim (`plaza_flat_full_ang()`, 320 m)
    to the highest crest on a 24-point ring at 0.045 rad (~900 m), derived
    from the ground (`worn_hill_dir`), 9 steps, 12 m S-meander, half-width
    1.9 m. Probe: crest `(0.998989, 0, 0.044955)`, 106.6 m high.
  - `_tangent_reach(center, bearing, reach_ang)` is the same tangent frame
    `GlobeWorld._globe_angle_surface` places the gates with (bearing 0 = east,
    +90 = north).
- Binding (`game/scenes/worlds/globe_clipmap.gd`): `_bind_worn_trails()` runs
  in `_skin_material()` before `_push_ground_frame`; it fills
  `PackedVector3Array`s sized `WORN_TRAIL_SEG_MAX`, sets `u_trail_count`,
  `u_trail_origin` (spawn hub), `u_trail_reach_m` (farthest segment + 24 m)
  and `u_planet_radius = radius`.
- Shader (`game/data/shaders/terrain_splat.gdshader`, after cavity, before
  macro tone): for fragments inside the reach guard, each chord segment is
  projected on the sphere (`acos(dot(wdir, tc)) * u_planet_radius`, metres),
  the edge wanders on a slow `_macro_tone` field (`hw * 1.1`), a grit field
  breaks the ribbon, the dirt layer is mixed toward `u_trail_tint` at
  `u_trail_mix = 0.82` and snow hides it. No geometry, no collider, no new
  sampler.

## 2. Slow macro colour/tone drift

- `u_broad_tone` 0.22 -> 0.30 and `broad_w = mix(0.65, 1.0, far_mix)` (the
  ~82 m broad tone and its warm/cool lean now read closer in as well as far).
- New regional hue field: `u_region_hue = 0.16`, cell
  `u_tile_meters * 66.0` (~400 m), `region_tint` leaning cool wet green
  (0.93, 1.01, 0.96) to sun-warmed straw (1.06, 1.01, 0.92), scaled by
  `u_region_hue * broad_w`.

## 3. Kelp gather door

- Problem: no live player path reached `HarvestService.harvest()` (the
  service was only driven by probes/tests), so a diver above a bed-0 kelp
  plant could not gather it.
- New `game/core/world/gather_reach.gd` (`class_name GatherReach`):
  `MAX_REACH_M = 8.0`, `nearest_ready(hs, body_dir, body_r, planet_radius,
  reach_m)` skips depleted nodes, measures `sqrt(chord^2 + radial_gap^2)` in
  the planet-relative frame and returns the nearest ready id or `""`.
- `game/entities/globe_player.gd`: `_try_interact()` now calls
  `_try_harvest_nearby()` right after the ground-loot block (before the
  station/ankh/door/stone/menu/gate legs). On success it calls
  `hs.harvest(pid, node_id)` and toasts `NotifKind.ITEM_ADDED` "Gathered
  <item> xN." (`GATHER_REACH_M = 8.0`, covering the 6 m column the service's
  depth band admits); refusals `too_shallow`, `too_deep`, `not_in_water`,
  `depleted` toast a player-readable reason. Returns false when no node is in
  reach so every existing prop leg still runs.
- `game/tests/test_worn_trails.gd` (new, 26 checks, added to
  `scripts/testsets.conf` after `test_terrain_splat_skin`): trail identity and
  determinism, gate endpoints on the real 10 m gate seats and 2 m start,
  half-widths, hill crest derived from the ground, meander and step count, the
  15-segment shader table; GatherReach nearest / depleted / far / diver-reach
  / surface-out-of-reach legs; `_try_interact` wiring order and toast pins.
- `game/tests/test_terrain_splat_skin.gd` (+ the new region / trail checks and
  material-binding asserts: `u_trail_count == 15` segments, arrays sized
  `WORN_TRAIL_SEG_MAX`, `u_region_hue` / `u_broad_tone` / trail uniforms
  present on the skin material): 115 checks ALL GREEN.

## 4. Upright deep-bed strands (found by the live trench frame)

- `PropLayer._build_deep_bed` built kelp strands, reef blocks, pearl spires
  and trench stones as `_tangent_basis(...).scaled(Vector3(1.0, h, 1.0))`.
  `Basis.scaled()` scales in the PARENT frame: on a tilted seat the Y column
  becomes `up * sy` in world axes (probe: `(-0.696, 2.78, 0.598)` at scale 7)
  and the X column stretches to 6.44, so strands and spires leaned toward
  world +Y and only stood upright near +X / +Y.
- Fix: new `PropLayer._tangent_stretch(up, yaw, height)` returns
  `Basis(f.x, f.y * height, f.z)`; the four call sites in `_build_deep_bed`
  use it (the rng draw order is unchanged). `game/tests/test_prop_ground_agreement.gd`:
  A9 accepts the strand through `_tangent_stretch(d_k, ...)`; A10 checks the
  stretch grows along the radial without shearing, plus a negative control
  that `Basis.scaled(1, 7, 1)` bends a tilted seat off the radial.

## 5. Live web verification

- Pack: `web/game.pck` 11,376,280 bytes, sha256
  `0922ed39b56f06ddd6eacad932786d4dc9565855d6f1b7b6aa4092ff191b255a`
  (written to `web/game.pck.hash`). Served from `web/` on port 3001 with the
  `/game/terrain?tile=` mapping; page reloaded, network log shows
  `game.pck?v=0922ed39...` 200 and only the expected offline sidecar failures
  (localhost:8090, 127.0.0.1:8082/kp).
- Boot in the cloud browser (saved offline hero): Start playing -> Continue
  offline -> Lobby -> Play selected character -> `GlobeWorld`, `ready: true`.
- Teleport notes: targets must be recomputed from the live `planet_center`
  (the globe re-bases by `-player.global_position`); `go_to` seats the body
  ~2-3.5 m above the target under water and the sea law then carries it:
  buoyancy floats it up slowly and the Sundered Sea current carries it
  ~0.5 m/s along the flow (measured 82 m in ~165 s), so the harvest
  before/after frames were chained inside the page (look -> shot -> interact
  -> shot) within ~10 s of the teleport.
- Frames (all `game/captures/agent/`, gitignored):
  - `web_t072_trench_bed3.png`: pearl trench bed 3 (`dir -0.695623, 0.397397,
    0.598485`), hero hovering at ~8 m depth above the trench floor, four
    upright pale spires standing on the rippled seabed, HUD "THE SEA HOLDS
    YOU / SURFACE SWIM / Breath 0:42".
  - `web_t072_kelp_before.png` / `web_t072_kelp_after.png`: kelp bed 0, hero
    within reach of plant 2 (`deep_kelp_4_2_0..2`), 5 upright green blades
    ahead and two reef blocks; after `interact` the bed-0 blades are sheared
    (one blade and the blocks remain) and the toast + combat log read
    "Gathered Kelp Fiber x1." (toast row
    `ui:GlobeWorld/HudLayer/NotificationToast/ToastStack/Toast_682601`,
    log row `CombatLog/Body/LogScroll/LogContent`).
  - Worn trails, old pack (299d6df3, captured before re-export) vs new pack
    at the same seats: `web_t072_before_spawn.png` /
    `web_t072_after_spawn.png` (spawn: uniform teal ground before; gate trail
    ribbon ahead after) and `web_t072_before_rim.png` /
    `web_t072_after_rim.png` (plaza rim facing the hills: flat repeated tile
    before; a meandering brown trail running from the hero's feet up the
    slope after). `web_t072_gate_trail.png`: spawn facing the Moon Gate
    (bearing 92 deg), the packed-earth ribbon filling the ground between the
    hero and the gate base. `web_t072_vista.png`: from the hill crest looking
    back over the plaza (mottled pale ground, flowers, scattered rock).
  - Note: the before frames were night (sky rgb 12,13,30) and the after
    frames dawn/day (sky 43,48,70+), so the old/new comparison is qualitative
    in shape and placement, not a pixel-diff of colour.
- First live shell-run of the trench frame (before the stretch fix) showed
  the spires lying as dark tilted fins/slabs; after the fix + re-export the
  same camera shows upright tapered spires and upright kelp blades.

## 6. Task keys and checks (first cut)

- Key allocated: `python3 scripts/task_ids.py next --lane SYN --offline` ->
  T076-SYN-99AS7; `task_ids.py check` must pass with this row added.
- Checks run: `test_worn_trails` 26 passed ALL GREEN; `test_terrain_splat_skin`
  115 checks ALL GREEN; `test_prop_ground_agreement` ALL PASS (A7-A10,
  0 fails); `probe_deep_garden` ALL PASS; `test_sundered_sea_swim` 59/0
  PASSED; `test_harvest_nodes` 68 checks PASSED; `godot --headless --import`
  clean; `python3 scripts/task_ids.py check` (54 rows, max T072) and
  `python3 scripts/check_docs_links.py` (246 files) pass.
- Not passed here: `test_parse_check.gd` under `--script` in this sandbox
  prints the structural-guard header, then hits an unrelated
  `debug_overlay.gd:59` `current_state` script error and exits 0 without a
  verdict (pre-existing, none of the changed files). Every changed script
  compiled and ran in the focused tests above, and the exported web pack
  booted and ran live.

## 7. Follow-up round: gather leg order, trail precision + colour, same-phase frames

This section supersedes the gather placement in section 3 and the shader
details in section 1.

### 7.1 The gather leg stole E from props

- `test_globe_gates_guards` grew `_leg_gather_no_steal(player)` (called from
  `_leg_interact` before `_leg_loot_pickup`): it registers a ready
  `res_copper_ore` HarvestService node inside 8 m of an ankh, an NPC and the
  Moon Gate, then taps E and requires the prop answer, not a harvest.
- Result: the leg DID steal. With the gather leg right after ground loot
  (`_try_harvest_nearby()` before station/ankh/door/stone/menu/gate), E
  harvested the ore and the ankh (rebind), NPC/gate menu and gate leg never
  ran. Fails-first: that order fails 3 checks (ankh, NPC, Moon Gate); the
  node stays ready in reach.
- Fix (`game/entities/globe_player.gd`): `if _try_harvest_nearby(): return`
  moved to the END of `_try_interact`, after the station, ankh, ancient door,
  concord stone, NPC/gate action menu and Moon Gate legs. A flower or ore
  node within 8 m now only gathers from ground the hero is actually standing
  on, with no prop interaction in reach.
- `test_worn_trails.gd`: E1 now says "after ground loot" is no longer the
  place; E5 pins the order of six prop legs ahead of the gather leg; E6 pins
  the gather leg as the last leg. 28 passed ALL GREEN.
- Bench notes: the receipt world has no placed station, so the station leg
  is pinned by source order only (E5/E6). The NPC and the dungeon gateway
  TELEPORT targetable were parked 0.06-6 m from the Moon Gate on the 100 m
  globe for the leg and restored; the ankh's `_player_bind_times` was
  cleared so the rebind could fire; the hero rode the return gate home after
  every run.
- `test_globe_gates_guards`: 56 checks, 0 failed (the pre-existing
  `String.get` script error in `_leg_portal` is unchanged).

### 7.2 Trail precision: the gate trail was a quantized swath

- Cause: the shader measured wear with `acos(clamp(dot(wdir, tc), -1, 1)) *
  u_planet_radius`. In fp32 `dot` rounds to 1.0 for any pixel within ~7 m of
  the chord, so the 2-10 m gate trail painted a blocky ~14 m swath with a
  pale hole around the gate instead of a ribbon.
- Fix: measure in the TANGENT PLANE at the spawn hub from relative vectors:
  `torel = normalize(ppos) - u_trail_origin`, `ra/rb = u_trail_a/b[i] -
  u_trail_origin`, `dm = length(torel - (ra + rd * tt)) * u_planet_radius`
  (sub-centimetre accurate near the hub, 0.6 m at the 900 m crest). The
  reach guard uses `length(torel) * u_planet_radius < u_trail_reach_m`.
- Ribbon width: the wander terms were 1.7 hw + 0.55 hw and the lip ran to
  1.45 hw, so the ribbon read 5-7 m wide at noon; now 0.8 hw + 0.3 hw and
  `smoothstep(hw * 0.50, hw * 1.25, ad)` (2.7-4.8 m at the gate).

### 7.3 Trail colour: packed earth at noon

- The first tint (0.52, 0.41, 0.28) was sRGB-looking numbers in a linear
  uniform: a pale sand patch. A neutral dark loam (0.060, 0.040, 0.024) then
  rendered olive-grey at noon: measured (162, 189, 151) on a (233, 246, 222)
  grass field. A probe pack with tint (0, 0, 0.9) and mix 1.0 turned the band
  blue at the same pixels, proving the band IS the shader blend and that the
  noon daylight is strongly green/blue-heavy HDR while ~14% ground residue
  at the old weights still dominated the hue.
- Final: `u_trail_mix = 1.0`, `u_trail_tint = vec3(0.090, 0.012, 0.004)`
  (deep red-brown linear umber), `trail_w = clamp(near_t * (0.90 + 0.16 *
  worn) - grit * 0.08)`, `earth = mix(dirt.rgb * 0.30, u_trail_tint * tone,
  0.85)`, `tone = mix(0.84, 1.08, near_core) * (0.78 + 0.44 * dirt.a) *
  (0.86 + 0.28 * grit)`.
- Measured in the new noon frames (R > G > B on the ribbon, dimmer than
  grass): gate frame trail core (65, 62, 47) vs grass (225, 241, 212); spawn
  frame foreground trail (92, 86, 71) vs grass (231, 246, 221); rim frame
  ribbon mid (brown core, green-grey fringe) vs pale grass.
- `test_terrain_splat_skin.gd`: trail pins updated (tangent-plane distance,
  no `acos(dot)`; dark warm linear tint, channels < 0.1, R > 6x G; pure mix
  and core weight; two-scale wander and footpath width): 118 checks ALL
  GREEN.

### 7.4 Same-phase live frames (noon, QA pin 0.25)

- `synmergia/world/sky_phase = 0.25` (noon) was pinned in `project.godot`
  for the capture packs only (`game/project.godot` reverted after each
  export, no diff).
- Old pack: tree `37b18837` -> `/tmp/oldtree`, noon pin, sha256
  `2983b66c50f94d69bf05748063b4968b1081eac42c47f4d77b7cb8b2cd08bcf3`.
  New capture pack: current tree + noon pin, sha256
  `7bc3cafbc27a1d5d69ae5b5d6e3ad4e9af7971555c441f0f8b01e08b3b22d2bc`.
- Normal (unpinned) pack restored in `web/game.pck` +
  `web/game.pck.hash`: sha256
  `df40abf1c284e3e2a29f4504bf0a219ac61e8c166724449f62268a966aa085b7`.
- Frames (`game/captures/agent/`, gitignored), same seats and noon phase:
  - old pack: `web_t072_before_spawn_noon.png` (heading 14 N),
    `web_t072_before_gate_noon.png` (heading 91 E), `web_t072_before_rim_noon.png`
    (plaza rim facing the hills): flat pale ground, no trail.
  - new pack: `web_t072_after_spawn_noon.png` (heading 14 N: brown earth
    ribbon from the hero to the gate base, dark in the gate shadow);
    `web_t072_gate_trail_noon.png` (heading 41 NE: brown earth band in the
    foreground, soft green fringe, pale grass ahead);
    `web_t072_gate_back_noon.png` (heading 157 SE: brown earth path from the
    hero's feet to the gate, darker trodden core, mottled dirt);
    `web_t072_after_rim_noon.png` (heading 137 SE at the rim: brown earth
    ribbon meandering up the slope to the crest);
    `web_t072_vista_noon.png` (heading 172 S from the crest: brown trail end
    at the hero's feet, pale plain below).
  - Live quirk: `observe().player.facing_deg` updates at once while the
    third-person camera eases, so a shot taken 1.1 s after the last `look`
    can still read a heading ~50 deg short (`gate_trail_noon` was taken at
    41 NE); the capture loop now settles 4 s after the turn.
