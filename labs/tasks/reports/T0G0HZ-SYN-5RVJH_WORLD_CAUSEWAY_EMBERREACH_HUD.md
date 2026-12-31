# T0G0HZ-SYN-5RVJH -- world lane round 31: Drowned Causeway marsh, Emberreach seating, hills and hub HUD labels

Task key: `T0G0HZ-SYN-5RVJH`. Branch `freebuff/t0g0hz-syn-5rvjh` off `cairn`.
PR into `cairn`, merged when head checks are green.

## What this round fixes

Round 30 (`#515`) rendered the first real hub frames and named the gaps. This
round is the fix pass, in the issue order: the Drowned Causeway marsh, the
Emberreach Arch seating, the Emberreach hill banding and floating scatter, and
the hub HUD/label clutter. Before frames are the round-30 captures in
`T0G0F6-SYN-AK5V0_frames/`; after frames are the six `round31_*.png` files in
`T0G0HZ-SYN-5RVJH_frames/` beside this report, same seats, same wide/eye/rear
cameras.

### 1. The Drowned Causeway is now in a marsh

| Before (round 30) | After (round 31) |
|---|---|
| ![drowned wide before](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_wide.png) | ![drowned wide after](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_wide.png) |
| ![drowned eye before](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_eye.png) | ![drowned eye after](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_eye.png) |
| ![drowned rear before](T0G0F6-SYN-AK5V0_frames/round30_drowned_causeway_rear.png) | ![drowned rear after](T0G0HZ-SYN-5RVJH_frames/round31_drowned_causeway_rear.png) |

- `TerrainGen` now authors a site-local marsh basin around `SWAMP_SITE_DIR`:
  pond bed (`-0.92 m`), raised mud bank (`+0.32 m`) with ragged, noise-wobbled
  edges, a land tongue/pad carrying the abutment and waymarker, and a standing
  water override at `base - 0.26 m` in `hydro_water_surface`. The global dry
  gate and sea water law are untouched.
- Splat/tint laws mark the basin mud (sand/dirt mix, wet ring, brown-dark tint)
  and `TerrainProvider.water_tint` paints the pond with dark bog murk instead
  of the pale snow-melt shallows (the pond bed resolves as LAKE, so the old
  SWAMP branch never fired there).
- `BiomeLandmark._build_swamp_causeway` replaces the grey plinth with four
  irregular footing stones seated on the mud, pilings that start below the pond
  bed and rise to the split deck, a timber approach ramp on two posts, a
  half-sunk fallen plank, a 56-clump reed/cattail belt sampled from the real
  ground/waterline, the relocated tall waymarker, and a soft contact shadow
  that follows the bank and pond surface.
- `GlobeWorld` swamp dress drops underwater land details and adds a 24-spot
  marsh belt (cattail/reed at the waterline, tall grass/fern on the wet rim).
  Provider scatter refuses boulders/rocks/stones inside the basin, so the stray
  blue disc no longer sits in the pond.

### 2. Emberreach Arch sits in its ground

| Before (round 30) | After (round 31) |
|---|---|
| ![arch wide before](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_wide.png) | ![arch wide after](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_wide.png) |
| ![arch eye before](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_eye.png) | ![arch eye after](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_eye.png) |
| ![arch rear before](T0G0F6-SYN-AK5V0_frames/round30_emberreach_arch_rear.png) | ![arch rear after](T0G0HZ-SYN-5RVJH_frames/round31_emberreach_arch_rear.png) |

- `BiomeLandmark.build()` takes an optional `ground_h_at` callback from
  `place_landmarks`; `_ground_fn` converts it to seat-local ground metres.
- The Arch base is now a terrain-conforming grid apron (`_conform_shell`) with
  a buried skirt on every edge, so the rear corner follows the slope and no
  edge floats. Column bases, spans, hoodoos, fallen slabs and rubble are
  anchored to the local ground (`_box_on_ground`) and seated into the slope.
- A soft vertex-alpha contact shadow (`_contact_shadow`, explicit shader so
  per-vertex alpha is reliable) grounds the Arch and the Causeway. The old
  opaque-looking pasted ledge and the flat grey plinth are gone.

### 3. Emberreach hills: banding and floating scatter

- `terrain_splat.gdshader`: crag/T154 slope gates raised to true cliffs
  (0.30-0.58 and 0.32-0.60), altitude bed warp increased with lower strength,
  and the `bm_high` cold/high ramp widened to 75-230 m, so contour-like albedo
  streaks and the sharp dark-to-pale horizon band on the hills are softened.
- `TerrainProvider.scatter_refusal`: detail, rock, grass, tree, boulder and
  stone scatter is refused on BADLANDS/ALPINE slopes above 0.07 (grass 0.20),
  and on the high ridge behind Emberreach Arch (`> 93 m` within 260 m of the
  seat; the seat is 89.7 m). `TerrainGen.rock_field_specs` skips the same
  steep slopes through the existing per-record render check. The far ridge
  now reads bare; near-flat shelf scatter stays. Field-rock walking caps stay
  whole (a per-spec skip broke rock-cap continuity in `test_terrain_determinism`).

### 4. HUD and hub labels

- The empty dark top-centre bar was the Compass heading band: it lives on its
  own CanvasLayer (layer 9, under the HUD layer 10) so it stayed painted while
  GameManager hid the HUD canvas outside play. `Compass` now checks the whole
  ancestor CanvasLayer chain (`_canvas_chain_visible`) each frame and hides the
  band whenever the HUD canvas is hidden. The top bar is gone from all six
  frames and the band still shows in play.
- `ReadableProp` world-space Label3D text is now short kind labels (`Notice
  Board`, `Letter Post`, `Note`, `Book`, `Log`, `Plaque`), with smaller font
  and pixel size and a 90 m visibility range. The full `display_name` stays on
  the interaction prompt and read panel. Labels no longer overlap each other
  or clip at the frame edges.

## Frames and receipt

`probe_biome_hub_frames.gd` boots the real `res://scenes/worlds/globe_world.tscn`,
waits for the prop build queue to drain (60 s cap), teleports 40 m in front of
each seat, lets the clipmap cold-build, then saves wide/eye/rear 1280x720
frames. Run under Xvfb + Vulkan lavapipe: **26 passed, 0 failed**; all six
frames are drawn (luma spread 130-204 range). It also asserts the compass band
is hidden while the HUD canvas is hidden.

### What the after frames show

- **Drowned Causeway**: dark standing water fills the basin around the broken
  crossing, with mud bank and ragged shoreline, a dense reed/cattail belt at
  the waterline, footing stones and pilings meeting the mud/pond bed, the
  approach ramp on the left bank, no grey plinth slab, dark contact shadow under
  the structure, and the waymarker/plank seated in the marsh. No blue disc.
- **Emberreach Arch**: the apron follows the slope to the rear corner with a
  buried skirt, the column bases and fallen slabs sit on the ground, a soft
  contact shadow grounds the base, and the hill behind no longer carries the
  floating rock/flower specks seen in round 30 (only a few tiny distant specks
  remain at the far right horizon).
- **Terrain**: the steep hillside streaks are much reduced and the horizon
  reads as a normal hazy ridge rather than a hard dark-to-pale stripe.
- **HUD/labels**: the empty dark top-centre bar is gone in every view; the
  world labels read `Notice Board`, `Letter Post`, `Note` and sit clear of each
  other and of the frame edges.

### What is still rough

- The Arch columns and spans are still flat-coloured stacked boxes with hard
  horizontal colour bands; this round fixed seating, base, rear corner and
  contact, not a strata/weathering material or new silhouette.
- The pond reflects the bright sky at grazing angles, so from eye height the
  water still reads pale grey-green rather than deep dark bog; at wide/rear
  angles the dark bog tint and muddy shallows read clearly.
- A few tiny far-horizon white specks remain on the distant badlands ridge
  beyond the 260 m arch rule; near-field scatter is gone.
- Landmark dress pieces around the Arch (white flower clumps, grey/green
  boulders, blue cube crate) are still simple primitives; the hub readables
  remain tiny stand-in props.
- The near-field marsh still has some sparse spots because scatter streaming
  was not forced to full settle during capture (`prop_pending` was 0 at the
  probe's queue-drain stop, but the round-30 stream-in caveat still applies to
  near chunk detail compared with a live walk).

## Tests and gates run

- Focused Godot tests (all pass): `test_swamp_biome` (new section 7 marsh basin
  checks: water surface, pond bed, mud bank, mud splat/tint, dry-gate keep),
  `test_biome_sites`, `probe_biome_landmark` (rooted base tolerance
  `-2.0..0.5`), `probe_biome_hub_frames` (headless data leg + Vulkan frames),
  `test_prop_ground_agreement`, `test_rock_field`, `test_structure_clearance`,
  `test_compass_always_on` (new C6 band follows parent CanvasLayer),
  `test_compass_band`, `test_world_boards_and_lore`, `test_meadow_rocks_t146`
  (biome palette pin updated to the widened `bm_high` ramp 75-230 m),
  `test_terrain_determinism`, `probe_placeable_stations` (stale wing-craft
  checks updated to the #525 split acquisition law: wing in the bag, not the
  ride ledger).
- `probe_biome_hub_frames.gd` Vulkan run: 26 passed, 0 failed.
- Smoke set (`sh scripts/godot_test_runner.sh`): 27 passed, 0 failed.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK (871 names, 48 pinned
  untriaged).
- `node scripts/sync_godot_data.ts --check`: current.
- `python3 scripts/check_docs_links.py`: OK (513 files).
- `python3 scripts/task_ids.py check`: ok.
- `sh scripts/tasks_gate.sh`: PASS after closing the row with the PR link.

Note: `test_story_splash` keeps its pre-existing `ZONE_LINES` script error
reported in earlier rounds; no splash asset or `ZONE_KEYS` entry changed here.

## What was not checked

Static in-world frames only: no live interactive walkthrough, no manual
client session, no dialogue/UI click-through, and no browser build.
