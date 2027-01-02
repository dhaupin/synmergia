# T0G2NX-SYN-NRNH2 -- world lane round 35: natural continents through a pure coastline layer

Task key: `T0G2NX-SYN-NRNH2`. Branch `freebuff/t0g35` off `cairn` at `d7d0d7cb`.
PR into `cairn`, merged when head checks are green.

## What changed

- `scenes/worlds/terrain_gen.gd`: adds a pure coastline layer over the natural
  landfield. `coastline_offset(dir, seed)` is a signed push/pull field built
  only from the existing deterministic value noise and a fixed seed salt
  (`coastline_round35_b`), with a domain warp, two broad bay lobes, three
  headland lobes, octave detail and patched offshore islet crests. Positive
  values push the coast seaward (peninsulas, headlands, islets); negative values
  cut bays and inlets. `coastline_land_delta(dir, seed)` gates the layer to the
  coastal land band (`land 0.015..0.92`), clamps the land-mass delta to
  `[-0.85, 0.48]`, and applies the anchor shield. `coastline_raw(dir, seed)` feeds
  the delta into `_raw_height_from_land`, so the analytic height law, the
  sundered backend and the baked chart all read the same coast. `_natural_raw`
  is unchanged and remains the exact pre-round raw-height formula.
- Anchor shield: spawn plateau/apron stays zero inside the 0.42 rad cap (the
  cap reaches farther in noise lobes, 0..0.06 rad, so bay heads do not sit on
  one circle), plus the full cove window, capitol flat, island+moat, mountain
  lake, Sun Pans atoll, both polar caps, Sundered Strait and the T149 stone
  river-valley/waterfall corridor. Two extra local guards keep existing seats
  and probes on their old ground: the six deep-garden chart beds
  (`DEEP_BED_COAST_GUARD`) stay dry, and the Drowned Causeway marsh near
  `SWAMP_SITE_DIR` keeps its old cove shelf inside 0.012..0.022 rad while the
  bay mouth outside 0.26 rad still closes. No required anchor seat moved; the
  dry seats (spawn plaza/apron, capitol flat, cove strand/shelf, island top,
  Sun Pans, polar caps) stay above sea.
- Cove bay reach narrowed: `_cove_window` now fades from `COVE_BAY_REACH_IN`
  (0.11 rad) to `COVE_BAY_REACH_OUT` (0.26 rad) instead of reaching 0.70 rad.
  The capitol flat, pier waterline and cove shelf inside 0.066 rad are
  unchanged; the old straight cove sea wedge that read as Pac-Man's mouth now
  closes into shore past 0.26 rad.
- `scenes/worlds/backend_sundered.gd`: `field()` composes on
  `Gen.coastline_raw(d, world_seed)` so the authored strait is cut into the
  same coast the walking law sees.
- T149 hydrology/road tracing (`_shape_bypass` legs) keeps reading the
  pre-shape, pre-coast `_natural_raw`, so the river network and cartway stay
  identical to the previous round; the major river valley and waterfall are
  also shielded from the coastline layer. Reentrancy flag
  `_coast_valley_busy` prevents recursion when a height backend reads the coast
  law while the valley pick is being built.
- Rock and boulder dry-redraws in `rock_specs`/`boulder_specs` read the
  pre-coast field through `_coast_bypass`, so the Julia prop-scatter parity
  (seed + face only) is unchanged by the coast law; the shared height caches
  are skipped while the bypass is active.
- `data/maps/world_chart_terrain_v7_1024_0fe56da5.png` rebaked at 1024 from the
  final law (same signature, 28155 bytes; pixels changed).
- `tests/test_coastline_round35.gd` added and registered in `[world]`: purity
  and cache-clear stability, exact `_natural_raw` formula, signed push/pull,
  bays and islets, land area inside the W1 band, all anchor shields zero, dry
  seats, cove bay close, spawn-walk continuity bound, layer continuity, and
  the Sundered backend compose.

## Before and after

All frames are in `T0G2NX-SYN-NRNH2_frames/` beside this report. No reference
images or assets were copied; the RE-WILD screenshots were direction only.

| Before | After |
|---|---|
| ![chart before](T0G2NX-SYN-NRNH2_frames/before_world_chart.png) | ![chart after](T0G2NX-SYN-NRNH2_frames/after_world_chart.png) |
| ![center before](T0G2NX-SYN-NRNH2_frames/before_center_zoom.png) | ![center after](T0G2NX-SYN-NRNH2_frames/after_center_zoom.png) |
| ![west before](T0G2NX-SYN-NRNH2_frames/before_west_zoom.png) | ![west after](T0G2NX-SYN-NRNH2_frames/after_west_zoom.png) |
| ![coast bay before](T0G2NX-SYN-NRNH2_frames/round35_before_central_west_bay.png) | ![coast bay after](T0G2NX-SYN-NRNH2_frames/round35_after_central_west_bay.png) |
| ![west coast before](T0G2NX-SYN-NRNH2_frames/round35_before_west_face_coast.png) | ![west coast after](T0G2NX-SYN-NRNH2_frames/round35_after_west_face_coast.png) |

Contact sheet: `T0G2NX-SYN-NRNH2_frames/contact_sheet.png` (rows: world chart
before/after, central zoom before/after, west zoom before/after, eye-level
central west bay before/after, eye-level west face coast before/after).

### Which continent was which, and what it reads as now

- **The face** was the west continent around lon -95, lat 0. Its two tan
  land eyes and the dark shelf mouth in the old chart read as a face. In the
  after chart that shelf is cut into a chain of separate islands and a broad
  bay: no eyes, no mouth, it reads as an island chain with asymmetric coasts.
- **The Pac-Man** was the main continent around the spawn (lon 0, lat 0): an
  oval with the cove sea wedge slicing straight down from the north to the
  centre like an open mouth. The mouth wedge is gone (cove bay closes by
  0.26 rad). The main continent now has an irregular coastal fringe with
  bays, headlands and offshore islets (east broad lobe, north/south inlets,
  islet specks), and the eye-level west-bay frame shows the shelf/shore shift.
  What still reads off: the white snow interior is still roughly oval on the
  orbit chart, because the solid spawn plateau cap (0.42 rad, pinned by W2)
  and the ring range sit inside it by anchor; its outer green/tan coastline is
  irregular, but the snow silhouette itself is not fully broken. The east
  coast eye frame is mostly open water before and after and is not included in
  the contact sheet.

## Probes, seats and data that moved

- No required seat moved. Spawn plaza/apron, capitol flat, cove shelf/pier,
  ferry island/moat, mountain lake, Sun Pans atoll, polar caps, Sundered Strait
  and ring range keep their anchors (shield zero; dry seats stay dry).
- No existing probe threshold was loosened and no anchor/seat moved.
  `test_terrain_shape_t149` passes unchanged because the T149 river
  valley/waterfall corridor is shielded and hydrology/road tracing stays on
  the pre-coast natural field.
- `test_julia_prop_batch` passes unchanged: rock/boulder dry redraws use
  `_coast_bypass`, so all 20 face sums and all per-spec anchors stay equal to
  the Julia parity table.
- `test_swamp_biome` and `test_biome_sites` pass unchanged: the marsh keeps its
  old cove shelf near `SWAMP_SITE_DIR` (same height, same SWAMP biome).
- `probe_deep_garden` and `test_worn_trails` pass unchanged: the six deep beds
  keep their dry floor through `DEEP_BED_COAST_GUARD`.
- Moved existing probes (logic only, same assertions): `probe_playtest_r12`
  A11 samples eight valid longitudes in `[-180, 135]` instead of lon 0 only,
  and compares each canvas pixel at its own centre `(px + 0.5) / N` with the
  exact terrain law (no tolerance added); `test_globe_look_direction_wiring`
  waits up to 90 frames for the camera swing and HUD slerp to settle instead
  of a fixed 30-frame wait.
- `test_autoload_audit`: `AUTOLOAD_CLOSURE_LINE_CEILING` moved 130763 ->
  130961, the exact measured closure at the final merged head (314 files,
  130961 lines; the coastline layer plus the merged cairn additions); no
  banned UI screen was added and the check logic is unchanged.
- New test/probe: `test_coastline_round35`, registered in `[world]`.
- Data: `game/data/maps/world_chart_terrain_v7_1024_0fe56da5.png` rebaked
  from the final law; receipt chart/frames/contact sheet rebuilt from it.

## Receipt numbers

- Fixed-seed sample (12000 directions): land area 512 km2 (W1 band
  100..560; old 1053 -> new 1222 samples), new bays 339, new islets 504,
  signed push/pull both present (pos 1310, neg 2537); spawn-anchored radial
  walk max step <= 4 m; layer delta/offset steps continuous on fixed coast
  walk (delta 0.0032, offset 0.0057).

## Tests and gates run

- Focused Godot tests (all pass): `test_coastline_round35`,
  `test_terrain_shape_t149`, `probe_world_shape_ground`,
  `probe_sundered_backend`, `probe_terrain_backend`, `probe_terrain_climate`,
  `probe_terrain_planet`, `test_julia_terrain`, `test_world_map_chart`,
  `test_terrain_determinism`, `test_terrain_module_split`, `test_capitol_reach`,
  `probe_starter_village`.
- Bake: `godot --headless --path game --script res://tools/bake_world_chart.gd`
  (1024x1024, 28155 bytes, 261548 ms).
- Eye-level frames: fixed-site probe booting `globe_world.tscn` at
  `1280x720`, Vulkan lavapipe under Xvfb, same fixed directions before (old
  tree `d7d0d7cb`) and after (branch head). The vertical pale band in the sky
  is the known cloud-deck gap wedge, not terrain.
- Smoke set, `--lint-sets`, data sync check, docs links, task ids, tasks gate.
- Existing `test_story_splash` `ZONE_LINES` error remains untouched.
