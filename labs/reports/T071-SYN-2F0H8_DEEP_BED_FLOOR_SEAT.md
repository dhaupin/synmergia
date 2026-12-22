# T071-SYN-2F0H8: deep beds seated on the sea floor, live kelp garden frame; boulders sized to their spec radius

Task key: T071-SYN-2F0H8

Base: `feat/T050-SYN-SX9SP-terrain-detail-batch` at d6e3ce13 (merge of
`origin/staging` + `origin/cairn`, PR #344).
Scope: seat the Sundered Sea deep beds on the drawn sea floor instead of
13-33 m under it, verify a kelp garden in a live web frame, and size boulders
to their `BoulderSpec.radius` (the carried-over follow-up from T070).

## 1. Deep beds: rooted on the sea floor, not at a fixed depth

- Root cause: `PropLayer._build_deep_bed` rooted every kelp bed at
  `sea_r - 38 m` (`DEEP_KELP_M`) and every trench bed at `sea_r - 54 m`
  (`DEEP_PEARL_M`), with strands 7-14 m / spires 5-11 m tall, and
  `_register_deep_bed` gave the three plants fixed harvest bands 30-45 /
  50-58 m. Measured floor at the six authored chart sites (sea level
  4.565 m): kelp beds 11.20 / 6.55 / 3.53 m of water (beds 0, 1, 2: chart
  0.40,-0.07 / 0.45,0.00 / 0.50,0.07); trench beds 10.69 / 11.29 / 12.41 m
  (beds 3, 4, 5: chart 0.58,-0.04 / 0.64,0.00 / 0.70,0.04). The deepest sea
  floor in a 6000-sample planet sweep is 14.81 m below sea level, so the
  fixed "deep" bands were unreachable. Burial before: kelp 13.0 / 18.1 /
  20.6 m, trench 33.0 / 32.4 / 30.8 m.
- The drawn floor: `provider.ground_height(dir)` equals
  `surface_sample(dir)["height"]` (max diff 0.0 over 30 bed-neighbour
  samples), and the clipmap's vertex law is `radius + draw_lift + height`,
  so `_deep_floor_r(dir) = radius_m + ground_lift + provider.ground_height(dir)`
  is the sea floor the player sees.
- Change (`game/core/world/prop_layer.gd`):
  - Removed `DEEP_KELP_M`, `DEEP_KELP_BAND`, `DEEP_PEARL_M`, `DEEP_PEARL_BAND`.
  - Added `DEEP_SEAT_EMBED_M = 0.2`, `DEEP_GATHER_REACH_M = 6.0`,
    `DEEP_GATHER_SLACK_M = 1.0` (respawn constants kept) and `_deep_floor_r(dir)`.
  - Kelp strands are sized to the LOCAL water column:
    `h = maxf(0.4, (water_k - 0.25) * frac)`, `frac` 0.55-0.98 (bed 0:
    6.0-10.7 m; bed 1: 3.5-6.2 m; bed 2: 1.8-3.2 m), seated at
    `d_k * (floor_k - 0.2 + h * 0.5)`. Reef boulders (1.4-2.8 m), trench
    spires (`frac` 0.45-0.92 of their own water column), drowned stones and
    the hidden stumps seat on the same floor (`floor - 0.2 + height * 0.5`,
    stumps `floor - 0.1 + len * 0.5`).
  - The draws kept their old order (the old +-3 m jitter draw is still made),
    so plant dirs, ids and the kelp/spire layout rng stream are unchanged.
  - `_register_deep_bed`: each plant node sits at `d_k * (sea_r - depth_k)`
    (its own floor column), with `band_min = maxf(0.5, depth_k - 6.0)` and
    `band_max = depth_k + 1.0`. A diver can gather from up to 6 m above the
    bed down to 1 m below its seat depth.
  - Test seam: the grove carries meta `floor_audit` = `{base_min, base_max,
    top_max, count}` (every appended part's base minus the floor at its own
    radial, and its top minus the sea line) and `bed_depth_m`.
- Measured after (headless, all six beds): base offset -0.20..-0.10 m (the
  0.2 m embed; stumps 0.1 m), tops 0.59-2.80 m under the sea line, parts per
  bed 21 / 21 / 21 (kelp) and 11 / 11 / 11 (trench), bed depths 11.20 / 6.55
  / 3.53 / 10.69 / 11.29 / 12.41 m.
- Tests:
  - `game/tests/probe_deep_garden.gd`: new A3 (every authored bed stands in
    0.5-20 m of water), C7/C8 (21 shelf parts seat 0-0.35 m into the floor,
    tips stay under the sea line) and D4/D5 (same for the 11 trench parts).
    ALL PASS.
  - `game/tests/test_sundered_sea_swim.gd` section C: kelp and pearl nodes
    sit on the sea floor (|registered depth - floor depth| <= 0.6 m, depth
    0.5-20 m) and each band equals `depth - 6` .. `depth + 1`. 59 checks, 0
    failed (was 57; +2 legs).
  - `game/tests/test_sundered_deep_economy.gd` unchanged (it registers its
    own 30-45 / 50-58 service-gate nodes): 36 checks passed.

## 2. Live web frame: the kelp garden

- PCK exported from the merged tree + deep-bed fix
  (`web/game.pck.hash` f6c39705d918f55e8a0503aff60183461c5cf63eabdb810e15f2d32e576587eb),
  served from `web/` on port 3001 with `/game/terrain?tile=<slot>[_n]` mapped
  to the repo's `game/data/textures/terrain/*.png` (the same bytes the
  Function's bundled fallback serves; keep the COOP/COEP headers).
- Walked in the cloud browser: Start playing -> Continue offline -> Create New
  -> Choose Human -> Play Warrior -> Enter World (`in_world: true`,
  `GlobeWorld`, spawn (0, -1.0, -0.253)); network log shows
  `game.pck?v=f6c39705...` 200 and only the expected offline sidecar
  failures (localhost:8090, 127.0.0.1:8082/kp).
- Teleport to kelp bed 0 (chart 0.40, -0.07; dir -0.595821, 0.548746,
  0.586408; 11.20 m of water): target = live `planet_center` + dir *
  (floor + 1.2), vantage 4 m east / 14 m south of the bed centre, yaw 62 deg.
  - `game/captures/agent/web_t051_kelp_garden.png` (gitignored): five
    tapered dark-green kelp blades rise from the pale sea floor to just below
    the water surface (no tip breaks the waterline); the hero floats above
    the bed; HUD reads "THE SEA HOLDS YOU / Breath 0:44".
  - `game/captures/agent/web_t051_kelp_close.png`: close-up from 4.9 m off
    the tallest strand (#8, 9.43 m): the blade runs from the seabed at the
    hero's side up to just under the waterline, with a second blade at left.
- Teleport notes for future live probes: the sea body slowly floats upward
  while idle (radial 19995.6 fifteen seconds after the teleport, 20000.4
  about 40 s later, ~0.06 m/s), so shoot within ~15-20 s of the teleport for
  a seabed-level frame. The globe re-bases the floating origin by
  `-player.global_position` when the body is past `SHIFT_RADIUS`, so the next
  teleport target must be recomputed from the live `planet_center`:
  re-using the previous frame's world coordinates landed 6 km off the bed
  (observed body direction (-0.807, 0.403, 0.432) vs the bed (-0.596, 0.549,
  0.587)).

## 3. Boulders sized to their spec radius (T070 follow-up, top-10 win 7)

- Root cause: `_rock_mesh(r, aspect, seed)` always builds the UNIT lumpy
  sphere (`SphereMesh.radius = 1.0`; `r` only keys the cache). Both boulder
  builders used it unscaled, so every boulder painted and collided at ~1 m
  radius regardless of `BoulderSpec.radius` (3.5-6.5 m), and rim collars
  (offset by 0.95 * radius) hung off the small rock.
- Change (`game/core/world/prop_layer.gd`):
  - `_build_boulder_batch`: the body transform is `frame.scaled(br, br, br)`
    at the same seat; moss caps ride `body_xf * cap_local`; the invisible
    climbable `BoulderBody` uses the same scaled basis, so its `PropBody` box
    inherits the scale.
  - `_build_boulder`: the boulder basis is scaled by `br` (the moss-cap child
    inherits the scale; rim collars stay chunk children).
- Pins: `test_prop_batch` B8d (every `BoulderBody` scale equals its spec
  radius; chunk sample [3.79]), `test_prop_flora_aaa` F4e (single builder
  boulder scale 2.0 m). `probe_terrain_planet` 0 FAIL, `probe_prop_layer`
  ALL PASS, `test_prop_ground_agreement` ALL PASS, `probe_deep_garden` ALL
  PASS.
- Live frame (re-exported PCK `299d6df3003c7ca9da683458b5ee631eacd956a20dfff1a87132279b307caecd`,
  page reloaded, pack fetched as `game.pck?v=299d6df3...` 200): the
  spawn-face boulder (dir 0.994355, 0.101777, 0.029991; radius 4.27 m, ground
  90.48 m) now looms over the hero as a tall dark stone with its rim collar
  rocks at the base, saved at
  `game/captures/agent/web_t051_boulder_sized.png` (was a ~2 m pebble in
  `web_t051_boulder.png`). This also confirms the re-exported pack boots and
  walks in the browser.

## 4. Task keys

- `labs/reports/T062-SYN-Q58JA_*` -> `T075-SYN-YYZGJ_TERRAIN_DETAIL_BATCH.md`
  and `T063-SYN-D319S_*` -> `T070-SYN-4G8X6_WEB_FRAMES_BOOT_MEADOW.md`:
  base T062/T063 is already used by cairn's merged T062-SYN-TERRAINSTREAM /
  T063-SYN-PARSEGATE and open PRs claim T066-T068. This round is
  T071-SYN-2F0H8. `python3 scripts/task_ids.py check` passes.

## 5. Not verified here

- Only kelp bed 0 was captured live; the two other kelp beds and the three
  trench beds are covered headless (seat audit + harvest registration), not
  by pixels.
- Live harvest of a deep-bed plant was not driven in the browser; the harvest
  depth gate is pinned headless in `test_sundered_sea_swim` (bands) and
  `test_sundered_deep_economy`.
- The web pack hash committed here (`299d6df3...`) is the pack that showed the
  sized boulder; the kelp frames came from the previous export
  (`f6c39705...`, deep-bed fix only, no boulder scale change).
