# T072-SYN-MNDW9: worn trails + slow regional tone drift (top-10 win 3), kelp gather door

Task key: T072-SYN-MNDW9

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

## 6. Task keys and checks

- Key allocated: `python3 scripts/task_ids.py next --lane SYN --offline` ->
  T072-SYN-MNDW9; `task_ids.py check` must pass with this row added.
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
