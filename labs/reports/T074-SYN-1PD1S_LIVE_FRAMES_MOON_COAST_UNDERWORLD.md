# T074-SYN-1PD1S: live web frames for coast, moon, underworld and night spawn

Task key: T074-SYN-1PD1S (`python3 scripts/task_ids.py next --offline --lane SYN`).

Branch `feat/T050-SYN-SX9SP-terrain-detail-batch` (PR #344, base `cairn`), on top
of T077-SYN-R7BHC `d360bfbc`. Pack: `web/game.pck` 12,384,888 bytes, sha256
`69e60f219f8186fa4bfbb73968e8abb74f34c79970e4e9f0983f58809347fa0e`
(`web/game.pck.hash`) — the pack the live browser loaded (`v=69e60f219f`).
Frames are in `game/captures/agent/` (gitignored).

## 1. What was off in live frames, and the fixes

The T073 frames were all shot at the spawn; the shore, moon, underworld and
boulder changes were never seen live. Live web frames with the T073 pack showed:

1. **Moon: the main world's sky and sun, not the airless sky.**
   `GlobeMoon._build_moon_sky()` added its `WorldEnvironment` after GlobeWorld's
   own was already registered, and a later `WorldEnvironment` does not take the
   World3D slot. Fix: push the moon environment onto `get_world_3d().environment`
   explicitly (plus a GameLog line).
2. **Moon: no Earth disc.** ParentSky places the Earth at its `sky_distance`
   default of 8000 m; the third-person camera far plane is 4000 m, so the disc
   was clipped in every live frame. Fix: `EARTH_SKY_DISTANCE = 4200.0` and
   `_parent_sky.set("sky_distance", EARTH_SKY_DISTANCE)` in
   `_build_earthrise()` (limb ~3000 m from the landing eye, same angular size).
3. **Home world drawn from another globe.** While the visitor was on the moon
   the main `world_root` stayed visible: the 20 km main sea shell passed a few
   hundred metres outside the moon and drew as a pale-cyan wall with a sun glint
   in the moon sky; the player's `SkySun` / `SkyMoon` / `SkySigns` billboards rode
   the visitor into the moon sky. Fix in `GlobeWorld`:
   `_update_room_scope_visibility()` hides `world_root` and those three
   billboards while `_is_player_away()` (new `_away_hid_sky`), and
   `_physics_process` calls it on the away path too. The away case no longer
   touches `clipmap.terrain_on` (new `_room_stopped_terrain` keeps terrain_on
   owned by rooms only), so the home clipmap is whole when the visitor returns.
4. **Underworld: the same WorldEnvironment slot bug.** `_build_deep_light()` now
   names its environment `UnderworldEnvironment` and pushes it onto the World3D.

Tests: `test_moon_seat` 23/0 (M11c re-pinned to 4200 m + limb < 4000 m, new
M11e asserts the moon environment owns the World3D slot), `test_underworld_seat`
25/0, `test_visitor_walk` 20/0, `test_globe_gates_guards` 56/0 (pre-existing
SCRIPT ERROR at test line 191, unrelated).

## 2. Live frames and what they showed (pack 69e60f219f)

### Night spawn (11:41 and 11:49 UTC, fresh boots)

- `web_t074_spawn_night_final.png` (frame 205), `web_t074_spawn_night_boot.png`
  (frame 320), `web_t074_spawn_night_boot_down.png` (frame 321, camera down).
  Seen: starry night sky, the Moon Gate, dark teal meadow with lit grass,
  wildflowers and sprouts, a villager, the hill behind. At the player's feet
  there is a dark rounded patch with a bright green grass rim: this is the
  packed-earth spawn hub disc plus the gate trail (probe: `hub_m` 2.0-6.6 m
  within 6 m of spawn, so `puddle_far = 0` there; `u_puddle = 0.55`). No puddle
  water is drawn at the spawn any more, but the earth tint
  (`u_trail_tint = (0.09, 0.012, 0.004)`, linear) still reads near-black at
  night and the rim glow makes it look like a hole again. Open follow-up: lift
  the night floor of the trail earth tint.

### Coast (11:07 UTC, dusk turning to night)

- `web_t074_coast_dusk_a.png`: dark sea, foam crest on the shoreline, hills,
  stars in a deep-blue sky.
- `web_t074_coast_dusk_b.png`: wet sand, a pool with a pale shallow band, shore
  rocks, reeds.
  Seen: the shore block works live (wet sand, foam, shallow tint, pool). One
  small blemish: the pale shallow band edge is slightly blocky.

### Moon (continuous visit from the landing, same pack)

- `web_t074_m2_earth_a.png`: full Earth disc (blue oceans, green land, white
  cloud) seen from the moon behind the hero on black starfield.
- `web_t074_m2_-900.png`: hero back view on white regolith to a clean crater
  rim horizon against the starfield.
- `web_t074_m2_-600.png`: Earth over the white horizon.
- `web_t074_rim_fresh_a..e.png`: not usable. After `go_to` to the crater rim
  drop spot `(347.9, 1139.5, 238.0)` the terrain is a white featureless field
  in every yaw (no horizon, no stars, no Earth) and the zone/minimap says
  Gloamwood Meadow (main-world zone map on the moon, pre-existing). An earlier
  session showed black void at the same spot. The crater rim props (40 rocks,
  22 boulders) and the regolith boulders were therefore NOT viewed live.

### Underworld (11:53-11:56 UTC, continuous visit)

- `web_t074_under_arrive.png`: arrival at the Root Camp on the brown sand
  plain: red-brown haze sky, dark rock spire, green glowing crystal shards,
  the Deep Warden NPC, camp disc.
- `web_t074_under_y180.png`: the return gate stone, the lava lake glowing
  orange at the left, dark spires, the yellow bank shelf, crystals and NPC.
- `web_t074_under_y270.png`: return gate, spires, crystals.
- `web_t074_lake_p900.png`: from the lake overlook looking up: bright yellow-
  orange lava surface in the foreground, the dark basalt bank wall across the
  frame, behind it the two gate monoliths and spires in the brown haze.
- `web_t074_lake_p500.png`: high view of the basalt bank domes arcing around
  the lake on the sand.
  Seen: deep-light sky and fog owned by the underworld, the lava lake glow,
  the basalt bank, `LakeBanks` rocks, spires, crystals, gates. Off: the lava
  surface is blown out to flat yellow (no crust pattern reads), and the bank
  wall reads as one smooth dark band.

### Return home (11:57 UTC, fresh moon visit)

- `web_t074_home_return2.png`: after the return gate the home meadow, tufts,
  shadows and the gate edge all render (terrain present).
- Not reproduced / open: in one earlier long session (coast teleport, then gate
  spot, then moon and return) the home terrain did not render after the return
  for several minutes (frames `web_t074_spawn_night_v3.png`,
  `web_t074_spawn_night_v4.png`, `web_t074_home_now2.png`): props and NPCs drew
  over a starfield. A fresh visit return rendered correctly, so the trigger is
  not pinned down.

## 3. Not viewed live

- Crater-rim boulders / any main-world boulder field: the moon rim view is
  broken (above); the home world was in night during the session and no
  boulder cluster was visited.
- The walk-around frames on the underworld y90 (dark camp prop wall close-up)
  were not used.

## 4. Checks

- `test_moon_seat` 23/0, `test_underworld_seat` 25/0, `test_visitor_walk` 20/0,
  `test_globe_gates_guards` 56/0 (headless, before the pack export).
- Live: boot journey to GlobeWorld, night spawn, MoonGate transit, return,
  AscentGate transit, return gate; the pack `v=69e60f219f` loaded in the
  cloud browser.
