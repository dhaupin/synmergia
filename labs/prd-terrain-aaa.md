# PRD: Terrain and Biomes AAA pass (draft program)

> **Status:** DRAFT, open for build (2026-12-17). This doc is the contract
> for the parallel lanes of the terrain and biome scale-up. Each lane
> reads its section and stays inside its file list.
>
> Related: `prd-clipmap.md` (the ring ladder, the prop layer, the cost
> law), `prd-ground-sample.md` (the fused sample and its memos),
> `prd-terrain.md` (the ground, climate and hydrology law),
> `prd-art-pipeline.md` (asset lanes), `prd-3d-pipeline.md` (models).

## 1. Goal

Make the procedural planet read as a AAA world at asset scale, inside
one frame budget:

- **Ground skin**: six ground layers plus snow, each with an albedo and
  a height channel, a tangent normal map, height-aware blending, and a
  per-vertex biome tint so every biome reads as its own place (lush
  forest, gold savanna, blue-green taiga, grey tundra, pale salt pan).
- **Near-field LOD**: the ground under the player is the analytic law
  exactly (no 10 m sector quantization), drawn by a detail patch that
  follows the clipmap centre, plus authored anchors (the cove shelf).
- **Water**: one sea shader for the global shell and the local sheets:
  animated ripples, Fresnel sky tint, sun glint, depth colour and a
  shoreline foam band.
- **Flora**: wind-swayed grass clumps, tufts and canopies, with richer
  blade geometry, all inside MultiMesh batches (no per-frame CPU pass).
- **Budgets**: measured, tiered, and gated by tests.

## 2. Hard constraints

- Godot 4.7.2, GDScript, tabs, ASCII-only source, one owner per law,
  data in `game/data/`, code in `game/core/`, a test for every change.
- The web build is the low-end target (WebGL2): no compute shaders, no
  screen or depth textures in shaders, no extra render passes.
- Quality tiers live in `QualityTier` / `game/data/quality/q_*.tres`.
  A 1280x720 window (the preview rig) selects MEDIUM; the shader must
  stay bounded there (albedo layers and one shared detail normal),
  and spend the extra normal maps on HIGH only.
- The walk law (`TerrainGen.terrain_height`, `walk_height`) does not
  change value: the visual law reads the same fields.
- The base clipmap ladder stays at a constant triangle count with zero
  back-facing triangles (`probe_clipmap` G2, G8 stay green).

## 3. Engine shape

```
climate fields (temperature, moisture, land, hydrology)
  -> GroundSample (fused sample; memoized per 2048-quantized sector)
     exact mode: SectorCache bypass counter -> the same pure laws,
     recomputed at the exact direction (no quantized bucket)
  -> splat law (TerrainGen.splat_skin_from)
     weights (6 layers + snow), aux (snow, bright), tint (rgb, wet)
  -> clipmap
     base ring ladder (SEG 128, RSUB 8, 5 levels)
     detail patches: authored anchors (cove) + automatic near patch
       (follows the snap centre, exact sampling, conform margin)
     sea sheet on each detail patch (depth in vertex alpha)
  -> terrain_splat.gdshader (the ground skin)
  -> PropLayer (chunked trees, details, stones, grass, tufts)
  -> WaterKit + sea_water.gdshader (shell + sheets)
```

### 3.1 Vertex channels (ground mesh, ground_provider surface_sample)

| channel | data |
|---|---|
| `COLOR` (r, g, b, a) | layer weights: grass, dirt, rock, sand |
| `UV` (x, y) | layer weights: litter, scree |
| `UV2` (x, y) | snow weight, bright (dim / foam / wet multiplier) |
| `CUSTOM0` (r, g, b, a) | biome tint rgb (multiplicative, mean ~1.0), wetness 0..1 |

The clipmap sets `set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)`
before `set_custom(0, ...)`. The vertex shader copies `CUSTOM0` into a
varying. Every weight is clamped to [0, 1]; the shader renormalizes.

### 3.2 Ground textures (`game/data/textures/terrain/`)

| slot | file | size | notes |
|---|---|---|---|
| grass | `grass.png`, `grass_n.png` | 512 | leaf blades; mean green kept |
| dirt | `dirt.png`, `dirt_n.png` | 512 | packed earth, cracks, pebbles |
| rock | `rock.png`, `rock_n.png` | 512 | strata, fractures, lichen |
| sand | `sand.png`, `sand_n.png` | 512 | ripples, specks |
| litter | `litter.png`, `litter_n.png` | 512 | forest floor: needles, leaves, moss |
| scree | `scree.png`, `scree_n.png` | 512 | gravel, small stones, grit |
| snow | `snow.png`, `snow_n.png` | 512 | drifts, sparkles |
| detail | `detail_n.png` | 256 | shared near-field normal (kept) |

Albedo PNGs are RGBA: alpha carries the layer's height (0..1) for
height-aware blending. Normal PNGs are tangent-space RGB. Every tile
wraps seamlessly; `scripts/gen_terrain_skins.py` mints them
deterministically (stdlib only) and `--check` writes nothing and exits
1 when a shipped tile differs.

### 3.3 Splat law output (TerrainGen.splat_skin_from)

The dictionary keeps the old keys and adds two:

| key | type | meaning |
|---|---|---|
| `splat` | Color | grass, dirt, rock, sand weights |
| `aux` | Vector2 | snow weight, bright multiplier |
| `splat2` | Vector2 | litter, scree weights |
| `tint` | Color | rgb multiplicative biome tint (mean ~1.0), a = wetness 0..1 |

`TerrainProvider.surface_sample` forwards all four keys; absent keys
default to `splat2 = Vector2(0, 0)`, `tint = Color(1, 1, 1, 0)` so a
provider with an old law still draws.

Round 9 visual-only biome law additions: altitude rock exposure above
`ROCKLINE_H_MIN` (190 m) through `ROCKLINE_H_FULL` (300 m) with seeded
outcrop patches pulling grass/dirt/sand toward rock and adding scree
(spawn apron and ocean bed exempt); low-frequency macro tint patches
warm/cool and dry/wet the biome tint inside the existing clamp band.
Walk-law values and the single `snow_cover` law are unchanged; gate
`probe_biome_skin` pins the new behavior.

### 3.4 Shader (terrain_splat.gdshader)

- Reads the channels above; layers: grass, dirt, rock, sand, litter,
  scree (top projection, plus the shared wall blend on cliffs), snow
  overlay, rock triplanar.
- Height-aware blend: each layer sample contributes its alpha height to
  the blend weight, so sharp features (stones, cracks, ripples) win at
  the seams between two layers instead of a flat lerp.
- Biome tint: `albedo.rgb *= mix(vec3(1.0), v_tint.rgb, u_biome_tint)`;
  wetness `v_tint.a` darkens and tightens the surface
  (`u_wet_darken`, roughness lerp).
- Anti-tiling: each layer's wide sample uses its OWN rotation, scale and
  offset (never a 90-degree lattice copy), the macro break weight is
  near-constant (no region-wide phase switching), rock walls use the
  same break, and the slow colour fields ride a rotated frame with
  non-integer tile multiples, so the 6 m lattice never reads as a grid.
- Round 9 procedural polish (no new samplers): `u_strata_tint` warm/cool
  mineral banding on steep rock, `u_snow_sparkle` noise-based snow glints
  and roughness variation, `u_wet_sheen` soft wet-ground specular lift
  driven by `v_tint.a`.
- Layer normals (`<slot>_n.png`) are sampled only when
  `u_layer_normals > 0.001` (HIGH tier), faded with `u_detail_fade_m`.
- Uniforms are bound in `GlobeClipmap._skin_material()`; tier values:
  `u_layer_normals` HIGH 1.0, MEDIUM/LOW 0.0; `u_biome_tint` HIGH 0.85,
  MEDIUM 0.75, LOW 0.6.

### 3.5 Exact near sampling (SectorCache bypass)

`SectorCache` gains a static bypass counter (`push_bypass`,
`pop_bypass`, `bypass_active`), keyed by the calling thread. While it
is above zero on that thread, the coarse quantized LRU is skipped and
replaced by a per-thread FINE sampler memo keyed by cache instance,
seed and `FINE_SECTORS_PER_AXIS` (2^21, ~0.01 m at 20 km). The fine
memo lives only between the outermost push and pop and is dropped on
pop. It removes the coarse 10 m sector quantization AND the repeated
sub-law re-entry for the same vertex (the fused sample used to redo
its noise chain uncached; ~3.2 s cold for one near patch). The law
stays pure: an exact sample is the same function value at that
direction. The clipmap's near detail patch wraps its vertex loop in
push/pop bypass.

### 3.6 Near detail patch (clipmap)

- Automatic anchor centred on `_center_dir` (the same snapped lattice
  centre as the rings, so it is rigid between re-centres).
- Grid scales with `QualityTier` through ONE table
  (`GlobeClipmap.NEAR_LOD_TIERS`): HIGH 2.5 m cell / 70 m half / 10 m
  margin (65x65), MEDIUM 3 m / 60 m / 12 m (49x49, the shipped preview
  law), LOW 4 m / 48 m / 12 m (31x31).
- Drawn through the existing detail patch path: base triangles inside
  the core rectangle are cut, the margin blends height, splat, aux and
  tint into the base lattice sample, so the seam matches the coarse
  mesh.
- Rebuilt with the rings on re-centre (worker lane when `build_all`
  runs, incremental job otherwise).
- Gate: drawn-vs-law error under the player < 0.1 m (G10).

### 3.7 Sea shader (`game/data/shaders/sea_water.gdshader`)

- One spatial shader for the global shell and the clipmap's local sea
  sheets. Compatibility/WebGL2 safe: no depth or screen textures.
- Vertex: gentle swell on local sheets only (`u_local_sheet > 0.5`).
- Fragment: round 9 adds a third TIME-scrolled ripple train, a
  distance-faded near-field detail wave, shallow-water shimmer, finer
  sun-glint sparkle, and a pulsing swash foam band with a moving lip
  (`u_foam_pulse`, `u_wave_detail`, bound by `WaterKit` and inherited by
  the local sea sheets through `SEA_LOOK_UNIFORMS`). Fresnel mix of
  `shallow_color` and `deep_color`; sky tint toward `sky_color` at
  grazing angles; sun glint from `sun_dir` and `sun_color`; depth from
  vertex `COLOR.a` (0 = shore, 1 = deep: 2 m saturates); a foam band
  where depth is near 0, broken by a noise field and the TIME-driven
  wave; alpha from `u_alpha` (authored look).
- The global shell (`WaterKit.build_sea_shell`, style `"shader": true`)
  uses it with vertex COLOR absent (reads white = deep). The clipmap's
  detail sea sheet writes `COLOR = (1, 1, 1, clamp(depth_m / 2.0, 0, 1))`
  and uses the same shader with `u_local_sheet = 1`.
- Live sun: `WaterKit.push_sea_sun` pushes the SkySun direction into the
  shell material, and `GlobeWorld._process` calls `clipmap.push_sea_sun`
  to write the SAME `sun_dir` into the clipmap's existing local sea-sheet
  material in place. No material is copied on a sun move; a push happens
  only when the direction moved by >= `SEA_SUN_EPS_RAD` (0.001 rad).
- `<slot>_n` files are optional: a missing one leaves the layer plain.

### 3.8 Flora wind (`prop_layer.gd`)

- One vertex shader law for sway (grass blades, tufts, canopies): phase
  from the world position, sway grows with local height, driven by
  TIME. Implemented as `ShaderMaterial` with an inline shader (the
  existing grass/tuft/canopy material functions), no per-instance CPU
  work, `vertex_color_use_as_albedo` kept.
- Grass mesh: a clump of 5-7 tapered blades with base-to-tip colour
  gradient (darker roots, lighter tips), two crossed planes per blade.
- Near detail families are batched per chunk: one `MultiMesh` per body
  part per chunk with shared materials and per-instance colour, all
  seated through one `detail_seat_radial(h, offset)` owner; harvest
  registration runs once from the batch builder. Near trees stay nodes
  (they carry a trunk collider). Gate: `test_prop_batch` pins the batch
  counts, seat law and near/far promotion.
- Gate: `test_foliage_look` pins the wind shader source and the blade
  mesh vertex count.
- Round 9 flora/prop additions: decorative `KIND_LOG`, `KIND_REED` and
  `KIND_STUMP` batched detail kinds (non-harvestable), near-tree root
  buttresses and branch forks, per-tree canopy hue variation, seeded
  rock tilt/non-uniform scale and moist-biome moss caps on boulders;
  gate `test_prop_flora_aaa` plus the existing batch/ground gates.
- Round 9 models/water preview pass: harbor pier rope rails/davit/cargo,
  stone-and-timber pier beacon, ferry hull/rig dress, and capitol/pans
  monolith architectural detail; cove dusk capture
  `game/captures/agent/see_b2_p9_cove_dusk_001.png` shows the live sun
  glint on the west side of the view (noon capture puts it east), so the
  in-place sun update follows the day clock.
- Round 10 preview fixes (found while capturing the round-9 views):
  - Ocean frame after a floating-origin rebase: `ocean_service.gd` now owns
    `_planet_center` / `set_planet_center()`, pushed by `globe_world.gd`
    (`_push_planet_center()`) and by the moon/underworld globes, so the
    player far from the origin is no longer claimed by the lunar crater
    ocean band and floated upward; gate `test_ocean_rebase_frame`.
  - Global clipmap lattice: `globe_clipmap.gd` `_snap_dir` uses a global
    azimuth/latitude lattice about the fixed spawn frame (still 4 m arc
    cell and idempotent, near-spawn behaviour unchanged), so far targets
    such as the Sun Pans keep their terrain drawn; gate
    `test_clipmap_global_lattice`; `probe_clipmap` G10c 0.004 m, G11 pass.
- Round 10 AAA lanes (six parallel subagents, all in this tree):
  - **sky**: `sky_dome.gdshader` limpidity/haze pass, `sky_law.gd`,
    `sky_sun.gd`/`sky_moon.gd`/`parent_sky.gd`; gate `test_sky_look_aaa`
    (41 checks) plus `probe_sky_crate`, `probe_world_atmosphere`,
    `test_sky_witness`, `test_night_visibility`, `test_sky_almanac_panel`.
  - **npc dress**: `body_finish.gd` optional dress layer (`is_dress_cloth`
    / `dress_albedo`, `finish()` untouched) and `npc_entity.gd` dress
    family/accent; gate `test_npc_dress_aaa` (28).
  - **flora**: `prop_layer.gd` new decorative kinds `KIND_BERRY` (14) and
    `KIND_TALLGRASS` (15) with batched `BerryBush`/`Berries` and
    `TallGrass`/`SeedHeads` parts, per-tree crown variants (0..3), species
    bark/trunk/crown multipliers, grass/tuft tone-with-dry paint, moss
    colour variety; `foliage_wind.gdshader` second gust swell + blade
    shimmer; gates `test_prop_flora_round10` (22), `test_prop_flora_aaa`,
    `test_prop_batch`, `probe_prop_layer`, `test_foliage_look`.
  - **village**: `starter_village.gd` and `village_props.gd` look pass;
    gates `test_village_look_round10` (29), `test_village_look`,
    `test_village_frames` (106), `probe_starter_village`.
  - **monuments**: `capitol_monolith.gd` (banners, lamp standards,
    apron, keep dress, cupola) and `pans_monolith.gd` (glyph registers,
    bands, discs, brazier plinth); gate `test_capitol_pans_look` (39) plus
    `test_capitol_reach` (107).
  - **harbor/vessels**: `ferry_vessel.gd` detail groups (`HullDetail`,
    `DeckDetail`, `TentDetail`, `RigDetail`, `LanternDetail`, `SailDetail`,
    `BowDetail`, `HelmDetail`, variant `RunnerDetail`/`BarqueDetail`;
    anchor assembly, panes uniquely named because Godot auto-renames
    duplicate sibling names) and `harbor_lights.gd` (`BeaconDetail`,
    `GuideDetail`, `BuoyDetail`); gate `test_harbor_vessel_round10` (49)
    plus `test_sundered_ferry_barque` (37), `probe_ferry` (34).
  - Round 10 preview captures (1280x720, noon `SYN_SKY_PHASE=0.25`, viewed):
    `see_b2_r10_boot_001.png` (sky, tall-grass meadow, village edge, NPCs),
    `see_b2_r10_capitol_001.png` (capitol monolith with lamp standards,
    hanging banners, dressed townsfolk), `see_b2_r10_pans_001.png` (Sun
    Pans obelisk on rippled sand with glyphs and braziers),
    `see_b2_r10_beacon_001.png` (pier beacon with coursed stone, amber lamp
    panes, crown pinnacles and vane; Pans Runner at berth). Observed and
    not new to round 10: the pale flat horizon band (coarse far ocean /
    capitol bench chord), the Sun Pans minimap staying blank at the atoll,
    and the "Entered: The Sun Pans" zone banner during teleport boots.

### Round 11 - the three 1280x720 preview bugs (all real, all fixed)

- **Pale flat horizon band**: the road ribbon (`globe_clipmap.gd` `_build_deck`)
  drew one sheet per road segment at the centreline bed height, so the 128 m
  wide deck stood up to 40 m above / 26 m below the terrain over the coarse
  rings, and the reach cull kept every segment inside the whole clipmap
  (~5.4 km). Each corner now sits on its own `walk_surface_h(a0)` + `DECK_LIFT`,
  and a segment is culled when any corner is beyond `DECK_REACH_ANG`
  (1.2 km: covers the plaza-to-harbor road at spawn, `probe_clipmap` G7).
  Gates `test_road_deck_conform`, `probe_clipmap` (G7/G7b/G10c); preview
  boot clean.
- **Blank Sun Pans minimap**: the radar rebaked only on a position delta, so
  a teleport/rebase (new body up/radius/centre, local position near the origin)
  left the stale Haven bake on screen; and height-only `map_color` called the
  Haven benches "mountain" (uniform grey) and the Sun Pans plateau "snow"
  (white). `minimap.gd` now records the bake radius/centre, rebakes on a frame
  move, and tints land from a bilinear coarse grid of `TerrainGen.land_map_color`
  (biome base + snow); water still comes from per-pixel height. The Sun Pans
  zone record's `zone_seat_dir` now states `TerrainGen.sun_pans_dir()` (the
  atoll), so the banner, the plaque and the zone agree there ("Entered: The
  Sun Pans", zone `zone_sun_pans`, sand radar). Gates
  `test_minimap_radar_frame`, `test_zone_rebase_frame` (S1), preview Pans.
- **Zone banner after teleporting**: after `GlobeWorld._maybe_shift_world()`
  the planet centre is no longer the origin, so the arc/shell/seat laws read
  the wrong frame (a capitol body measured 981 m from every seat and adopted
  `zone_sun_pans`). `seat_law.gd` adds `planet_center_of`; `ZoneData.contains_surface`
  is centre-aware; `ZoneManager` measures the body shell, containment, gap
  fallback (ground arc to `zone_seat_dir`) and the "here" check in the body
  frame. Gates `test_zone_rebase_frame` (18), `test_zone_containment_arc` (115),
  `test_zone_seam` (23), `test_zone_geometry` (16), `test_zone_stand_points` (28),
  `test_seat_frame` (10), `test_gateway_enter_law` (47), `test_first_hour` (9);
  preview capitol and Pans banners/plaques/zone reads clean.
- Round 11 preview captures (1280x720, noon `SYN_SKY_PHASE=0.25`, viewed):
  `see_b2_r11_boot_001.png`, `see_b2_r11_boot2_001.png` (Haven spawn,
  green radar, no pale band),
  `see_b2_r11_fix_capitol_001.png` (capitol, Nexus Central banner + radar),
  `see_b2_r11_pans_long_001.png` (Sun Pans obelisk on rippled sand, sand
  radar "The Sun Pans", banner "Entered: The Sun Pans").
- Remaining observed nit (not fixed here): after a rebase the minimap gate
  pins still report their old planet-frame distance in the focus line (the
  Pans plaque showed "Haven Shore 5 m").

### Round 12 - coastal/atoll AAA pass (six parallel lanes, all in this tree)

- **pans atoll dress**: `pans_monolith.gd` `_atoll_dress()` under a
  `PansAtollDress` child: 12 salt-crystal clusters (60 faceted shards), 6
  broken colonnade pillars + 5 fallen drums + 2 lintels, 8 wind stakes with
  tattered banners, 10 dry reed clumps, 2 rows of 4 glyph plaques and 3
  braziers; index-authored (no RNG), unique names; gate
  `test_pans_atoll_round12` (32) plus `test_capitol_pans_look` (39),
  `test_capitol_reach` (107).
- **sea water**: `sea_water.gdshader` + `water_kit.gd` add shoal/turquoise
  depth grade (`shoal_color`/`u_shoal_mix`), three breaker foam rings
  (`u_breaker_bands`/`u_breaker_gap`/`u_breaker_speed`), wind-aligned swell
  (`u_wave_dir`, `u_wave_amp`, `u_wave_freq`), local-sheet whitecaps
  (`u_whitecap`) and a glint fringe; `WATER_LOOK` + `SEA_LOOK_UNIFORMS`
  carry all 21 uniforms to shell, local sheets, `globe_clipmap.gd` copy
  list (except `u_local_sheet`, which the sheet pins to 1) and live sun push; WebGL2 safe (no loops, no screen/depth textures);
  gate `test_sea_water_round12` (66) + `test_sea_water` (64).
- **flora**: `prop_layer.gd` new decorative kinds `KIND_PANSCRUB` (16, desert
  saltbush + crystal tips + far proxy), `KIND_LICHEN` (17, tundra/steppe/
  alpine pads + stonecrop), `KIND_MARISCO` (18, shore reeds + seed-head
  plumes), `KIND_WILDFLOWER` (19, four petal palettes with hue drift);
  `foliage_wind.gdshader` gains `wind_gust_dir` + per-batch `wind_phase`;
  decorative only (harvest law untouched); gate `test_prop_flora_round12`
  (35) plus `test_prop_flora_round10` (22), `test_prop_batch`,
  `test_foliage_look` (26), `test_prop_flora_aaa` (16), `probe_prop_layer`.
- **radar**: `minimap.gd` static pins (towns, gates, ankhs) now resolve in
  the body frame and re-seat when the planet centre/radius moves (the Sun
  Pans plaque no longer reads "Haven Shore 5 m"); live markers win over a
  static pin within 3 m; subtle gold North tick + seat-anchored zone ring
  clipped by the disk mask; gate `test_minimap_round12` (29) plus
  `test_minimap_radar_frame` (11), `test_minimap_vendor_marker`,
  `test_minimap_waypoints` (13), `test_minimap_clock_tick` (14).
- **town watch**: `guard.gd` `WatchGear` under `ModelRoot`: pauldrons with
  rims, tabard/cloak with faction stripes, belt + pouch + lantern hook,
  kite shield (rim, face, stripe, boss) and a seeded spear/halberd with
  ferrule; 27-29 parts, 19 shared materials, deterministic per watch group;
  gate `test_town_watch_round12` (30) plus `test_guard_system` (40),
  `test_globe_gates_guards` (27).
- **wildlife**: `enemy.gd` species body profiles (hound, runner, flyer,
  crustacean, elemental) with unique named parts, per-species palettes and
  idle pose offsets while keeping the gameplay API; gate
  `test_wildlife_round12` (103).

### Round 13 - 1280x720 visual QA pass (Sun Pans, sea, flora, GM teleport)

Visual QA ran in the real 1280x720 preview through the GM path: the GM class
holds `ADMIN` in `PermissionManager`, and `/tp` / `/teleport` in `ChatService`
delegate to `AdminCommands` (`game/tests/test_gm_teleport.gd`). Findings and
fixes:
- **shore seam**: local detail sea sheets drew as hard-edged wedges over the
  beach. `sea_water.gdshader` now fades a local sheet's alpha to 0 at the
  shoreline (`shore_fade = smoothstep(0, 0.08, depth)`), so sand, wet sand,
  foam, shallow turquoise and deep sea blend (`test_sea_water_round12`).
- **teleport void**: a far `/tp` left the player over an unbuilt clipmap.
  `globe_clipmap.update` now cold-builds the lattice (`build_all`) when a
  recentre jump exceeds `TELEPORT_BUILD_M` (600 m) and skips the deck
  install (`test_clipmap_global_lattice` L6). Terrain appears within the
  teleport frame.
- **near-patch holes**: the clipmap cut base triangles by CENTROID, so a cut
  triangle could leave a blue sky sliver 72..100 m from the player. Both
  cut tests (`_in_detail_core`, `_in_near_cover`) now require ALL THREE
  corners inside the covered square (`test_clipmap_near_cover`).
- **hydro sea gate**: `hydro_water_surface` returned a standing sheet at
  ~15.6 m above submerged ring ground (a blue-grey picket band on the Pans
  rim). It now returns `-1e9` for any sample at or below `sea_level`
  (`test_hydro_sea_gate`).
- **new flora dropped in the chunk under the player**: the near/far split
  measured the distance to the chunk CENTRE (220 m). A depth-6 cell is
  ~350 m wide, so a chunk whose centre sat 250 m away was emitted far
  (silhouette batches only) and its lichen, wildflowers, marisco and pan
  scrub vanished at the player's feet. `PropChunk.chunk_edge_dist_m`
  measures the gap to the cell quad (0 inside); `PropLayer._chunk_is_near`
  uses it for the build and promotion tests (`test_prop_chunk_near`).
- **captures viewed**: Pans atoll dress, rim, monolith and scrub; coastal
  sea (shore fade, shallow bay, sun glint); 10-biome wide tour; close-ups of
  marisco (shore), pan scrub (Pans), wildflower (grassland; the chunk's
  centre was 256 m away and the fix made it render), lichen (tundra).

## Round 14 - lichen and wildflower read at third-person distance

Round 13's lichen and wildflowers rendered but barely read from the
gameplay camera in the 1280x720 preview: the detail ladder gave each of
these two kinds about one site per depth-6 chunk (~350 m cell), and a
round-12 site was ~0.6 m across (lichen pads 0.08-0.26 m, blooms 0.055-0.09 m).
Changes:
- **scale**: lichen colony `r_l` 0.55-1.05 m with 5-8 pads (pad radius
  0.23-0.67 m) and upright stonecrop crests `lichen_crest_height(rl, tone)`
  = rl * (0.50 + 0.35 * tone) -> 0.28-0.89 m tall; wildflower patch
  `patch_r` 0.65-1.25 m, `stem_h` 0.55-1.05 m (clears the 0.55 m grass
  band), 6-9 blooms, head radius `wildflower_head_radius` 0.14-0.22 m
  (28-44 cm discs). `_append_flora_record` is the one owner for the ladder
  and drift record params.
- **paint**: lichen crests run pale ivory-yellow to bright amber ochre
  (`lichen_crest_col`), pads sage-gold toward ochre (`lichen_pad_col`);
  wildflower stops are brighter (`_wildflower_bloom_col`). Both stay >= 0.25
  separated (luminance or channel delta) from grass, tundra soil and snow.
- **drift pass**: `_derive_flora_drift` scatters 5500 lichen colonies/km2
  (tundra, steppe, alpine) and 8500 wildflower patches/km2 (grassland,
  savanna, alpine meadow), seeded per chunk (world seed only), batched in the
  near chunk's existing MultiMesh per kind. The gate probes the cell centre
  plus four quadrants, so a border cell whose centre is another biome keeps
  its drift.
- **snow law**: alpine is snow-covered everywhere (`snow_cover >= 0.5`), so
  the snow-buried refusal for the detail family refused EVERY alpine detail
  -- lichen included. Lichen is now the one detail allowed to stand on snow
  (`refusal == "snow"`); road, settlement and structure refusals still hold
  and every other detail (including wildflowers) stays buried.
- **ladder shares**: tundra/steppe/alpine lichen 20% -> 30% of detail sites;
  grassland wildflower 8% -> 13%; savanna/alpine meadow 8% -> 14%.
- **budget law**: the drift pass and the loose-stone batch sample terrain per
  site (~0.2 ms each; drift ~13-124 ms and stones ~26-36 ms for a full
  chunk), so running them inside `_build_chunk` made every streaming tick
  ~150 ms and failed `probe_clipmap` G5. Both are now one resumable prep
  stage (`_drift_advance`): `_advance_build` steps the front chunk's stage
  inside `DRIFT_SLICE_MS` (4 ms) per tick and builds when ready,
  `_prefetch_step` steps its target inside `PREFETCH_DRIFT_MS` (2 ms), and
  `_derive_chunk` consumes the staged records (drift and stones filtered by
  the rock + tree occupancy law there). The RNG objects carry state between
  slices, so staged drift records are identical to the synchronous
  `_derive_flora_drift` call (tests, `derive_fresh`).
- **probe G5 driver**: the live world's `_physics_process` also drove the
  clipmap from the player at spawn, and a spawn reset between trials is a
  2.4 km jump; the round-13 teleport cold build (`TELEPORT_BUILD_M` 600 m)
  fired inside the timed ticks (~1.8 s). G5 now pauses the world driver for
  its trials and runs three windows of one continuous 40 m/tick walk.
  Measured: trials [26, 32, 49] ms; `probe_clipmap: ALL PASS` (37 PASS).
- **gates**: new `test_prop_flora_read` (25 checks: scales, paint contrast,
  drift counts/legality/determinism, border cell, snow law, ladder shares,
  sliced-stage equivalence and prefetch staging);
  `test_prop_flora_round12` record ranges updated; `diag_detail_kinds`
  names the round-12 kinds.
- **1280x720 captures** (`game/captures/agent/`, third-person, engine `see`):
  tundra `see_see_b2_r15e_tundraHi_SE_view_017` / `_close_018` (pale gold
  lichen across the plain), steppe `see_see_b2_r15b_steppe_view_003` /
  `_down_004`, meadow `see_see_b2_r15d_meadow_S_view_001` / `_close_002`
  (lilac/white/gold flower drifts), alpine
  `see_see_b2_r15d_alpine_ENE_view_011` / `_close_012` (gold lichen on snow).

## Round 15 - world build and biome round (five parallel lanes)

One branch, five parallel lanes, integrated on one tree (`feat/aaa-world-round15`).

- **swamp biome law** (`game/scenes/worlds/terrain_gen.gd`, `test_biome_reachability.gd`,
  new `test_swamp_biome.gd`): SWAMP was a dead band (0/24000; the old
  `climate_swamp_wetness` needed a water table under dry ground, which the
  hydrology never makes). It now has a real lowland wet-hollow law:
  `marsh_hollow(dir, seed)` (independent `"marsh"` seed noise, freq 8,
  band 0.30..0.55) times `marsh_slope` (rise/run from two tangent samples,
  full <= 0.05, fade 0.16) times a low band above the sea line
  (`MARSH_LOW_FULL_M` 6 m .. `MARSH_LOW_FADE_M` 18 m), only inside
  `m > SWAMP_T`, outside `HOMELAND_PLAINS_ANG`, and under the bridge deck.
  Terrain height, hydrology, sculpt and every other field are unchanged.
  Measured: 11/6000 on the diag sweep, 17/12000 on the Fibonacci sweep,
  two coherent marsh districts (largest cluster 9 hits within 0.10 rad;
  sample `(0.905, 0.408, -0.118)` rel 6.75 m, t 0.829, m 0.693, slope
  0.0057). SWAMP is removed from `ALLOWED_DEAD` (the allowlist is empty).
- **biome flora dress** (`game/core/world/prop_layer.gd`, new
  `test_prop_biome_dress.gd`): three new readable decorative kinds using the
  round-14 law (deterministic seeds, drift pass inside the budgeted stage,
  near MultiMesh + far proxy, paint contrast >= 0.25, snow/road refusals
  unchanged): `KIND_DRYGRASS` (20, golden straw clumps 0.60-1.10 m;
  SAVANNA 22% / STEPPE 14% / BADLANDS 14%; drift 6500/km2), `KIND_BROADLEAF`
  (21, tall paddle-leaf rosette 0.70-1.30 m; JUNGLE 22% / SWAMP 15%; drift
  4200/km2), `KIND_PINESAPLING` (22, snow-dusted tiered fir cone 0.80-1.40 m;
  TAIGA 22%; drift 3200/km2). `_drift_kinds(bid)` is the palette owner
  (single-kind biomes keep the old record stream verbatim).
- **world sites** (`game/data/landmarks/landmark_biome_*.tres`,
  `game/data/zones/zone_biome_*.tres`, new `test_biome_sites.gd`): five
  named sites grounded on real biome samples -- `landmark_biome_badlands_arch`
  (Emberreach Arch, BADLANDS, 87.2 m above sea), `landmark_biome_jungle_shrine`
  (Verdant Shrine, JUNGLE, 84.6 m), `landmark_biome_taiga_stela`
  (Frostpine Stela, TAIGA, 338.3 m), `landmark_biome_savanna_totem`
  (Golden Veldt Totem, SAVANNA, 15.7 m), `landmark_biome_tundra_cairn`
  (Pale Cairn, TUNDRA, 555.4 m). Each has a matching `zone_biome_<slug>`
  record seated at the site dir (biome_ids left empty so the one-harvest-owner
  zone law stays intact); pairwise 3.3-13.0 km apart, 6.0-7.9 km from spawn.
  Round 28 added the sixth site, `landmark_biome_swamp_causeway` (Drowned
  Causeway, SWAMP, 8.0 m above sea, 2.9 km from the nearest site); the six
  sites stand 2.9-13.0 km apart and 6.0-7.9 km from spawn.
  `src/data/godot_data.json` re-synced (landmarks 9 -> 14, zones 14 -> 19).
- **biome landmark models** (`game/entities/biome_landmark.gd`, new
  `probe_biome_landmark.gd`, `globe_world.gd` slice): procedural Godot
  models built at each `landmark_biome_*` dir (id suffix = kind):
  `badlands_arch` (26 parts, 11.5 m), `jungle_shrine` (38 parts, 11.4 m),
  `taiga_stela` (41 parts, 11.7 m), `savanna_totem` (40 parts, 12.8 m),
  `tundra_cairn` (28 parts, 7.5 m); origin at base, +Y radial, authored
  StandardMaterial3D palettes, deterministic, placed by
  `BiomeLandmark.place_landmarks` through the `biome_landmark` family in
  `CONTENT_MANIFEST`. No Blender is installed in the sandbox; the models are
  verified headless (geometry, seat tilt 0.000 deg, determinism, wiring).
- **pre-existing probe fix** (`game/tests/probe_prop_layer.gd`): A3 drove a
  fixed 40 `update()` ticks; round 14's 4 ms drift slice made that a host
  speed race (spawn chunk ~117 ms drift + stones). The probe now finishes
  the FRONT queued chunk's stage through the documented `_drift_step`
  probe seam and ticks until a near chunk, a far chunk and a grass carpet
  exist; A11/A13/A15 pass again deterministically.
- **gates**: `test_swamp_biome`, `test_biome_reachability`, `test_biome_sites`,
  `test_prop_biome_dress`, `probe_biome_landmark`, `probe_prop_layer`,
  `probe_biome_skin`, `probe_terrain_climate`, `probe_ground_sample`,
  `probe_polar_caps`, `test_prop_flora_read`, `test_prop_flora_round12`,
  `test_prop_batch`, `test_chunk_prefetch`, `test_prop_chunk_near`,
  `test_prop_ground_agreement`, `test_landmark_catalog`,
  `test_map_landmark_wiring`, `test_zone_geometry`, `test_capitol_pans_look`,
  `test_world_orientation`, `test_world_content_builder`, `test_data_naming_lint`,
  `test_content_ref_integrity`, `test_resource_scan_colour`, `test_parse_check`
  (1364 compiled, 1 baselined, 0 BROKEN); `probe_clipmap: ALL PASS`
  (G10c worst 0.004 m, G5 trials [29, 37, 35] ms).
- **not verified here**: 1280x720 pixel captures (no render rig in this
  sandbox); the new flora, swamp districts and landmark models are verified
  numerically and by boot/probe only.
- **GPU flow** (Lane D): `scripts/gpu/` now carries a real TripoSR adapter,
  a text-to-image reference generator, a batch job runner, a Colab notebook
  (`scripts/gpu/synmergia_colab.ipynb`), a CPU selftest and a human-step
  README; `DEPLOY-GPU.md` and `labs/prd-art-pipeline.md` are updated. The
  GPU calls themselves are unproven (no GPU in the sandbox).

## Round 30 - Pale Cairn hub, tundra cold and rendered hub frames

- **hub**: finished the existing TUNDRA site `zone_biome_tundra_cairn` (The Pale Cairn) to Causeway/Emberreach parity without adding a zone, landmark or lore row. Added `notice_board_tundra_cairn.tres`, `mail_post_pale_cairn.tres`, `lore_tundra_cairn_note.tres` ("Note at the Pale Cairn", ties to the first quest and Sela), `npc_tundra_cairn_keeper.tres` ("Sela, the Cairn Keeper", placed in the zone), `tundra_cairn_keeper_talk.tres` (9 nodes, place beat at node 1) and a three-step chain: `quest_cairn_wolf_watch` (KILL `wolf` x2), `quest_cairn_timber_brace` (COLLECT `res_timber` x2), `quest_cairn_stela_word` (TALK `npc_taiga_stela_trapper`, potion + Human Alliance +25), which hooks into the existing Frostpine Stela chain. The Pale Cairn moved from one place voice to two.
- **biome flourish**: `game/core/world/biome_hazard.gd` now also gates TUNDRA cold at 1.0 dps beside BADLANDS heat, warded by a cold tablet through `WorldHazard`; `test_biome_hazard.gd` covers the cold seat, accumulator, real-body tick and tundra landmark.
- **visual receipt**: new `game/tests/probe_biome_hub_frames.gd` boots the real globe world, teleports to the Drowned Causeway and Emberreach Arch seats, lets the clipmap cold-build and saves six 1280x720 in-world frames under `labs/tasks/reports/T0G0F6-SYN-AK5V0_frames/` (26 passed, 0 failed). Frames and named defects are in `labs/tasks/reports/T0G0F6-SYN-AK5V0_WORLD_TUNDRA_CAIRN.md`: the Drowned Causeway sits on dry temperate meadow with no marsh water/mud/reeds and a hard grey plinth; the Emberreach Arch is flat-banded box geometry on a pasted ledge slab with a floating rear corner and no contact shadow/AO; hillside albedo shows contour banding and scatter specks; the HUD top bar is an empty dark strip and readable labels overlap/clip; clouds/horizon haze are unfinished.
- **gates**: `test_biome_hazard`, `test_world_quests`, `test_world_boards_and_lore`, `test_world_place_stories`, `test_npc_anim_roots`, `test_world_quest_finding`, `test_world_copy_receipt`, `test_world_lore_receipt`, `test_world_lore_reader`, `test_biome_sites`, `test_harvest_nodes`, `test_data_naming_lint`, `test_content_ref_integrity`, `test_data_graph_receipt`, `test_world_lore_speakers`.
- **not verified here**: live interactive walkthrough; the six rendered frames are static in-world receipt frames.

## Round 29 - Emberreach Arch hub, badlands heat and Maren loop close

- **hub**: finished the existing BADLANDS site `zone_biome_badlands_arch` (The Emberreach Arch) to Causeway parity without adding a zone, landmark or lore row. Added `notice_board_badlands_arch.tres`, `mail_post_emberreach_arch.tres`, `lore_badlands_arch_note.tres` ("Note at the Emberreach Arch", ties to the first quest and Corren), `npc_emberreach_archward.tres` ("Corren, the Archward", placed in the zone), `emberreach_archward_talk.tres` (9 nodes, place beat at node 1) and a three-step chain: `quest_arch_hound_clearing` (KILL `mirage_hound` x2), `quest_arch_red_seam` (COLLECT `res_iron_ore` x2), `quest_arch_salt_word` (TALK `npc_sun_pans_saltwright`, potion + Human Alliance +25), which hooks into the existing Sun Pans salt chain.
- **biome flourishes**: new `game/core/world/biome_hazard.gd` gives the BADLANDS biome fractional heat damage (1 dps through `WorldHazard` heat, warded by a heat tablet); `PlayerBase.tick_biome_hazard(delta, up)` is called from `GlobePlayer._physics_process`, and `test_biome_hazard.gd` covers the law. A badlands-gated harvest node `node_emberreach_iron_seam` in `harvest_nodes.tres` yields `res_iron_ore` with `loot_pan_dust` on `zone_biome_badlands_arch`.
- **loop close**: `meadowhaven_fieldward_talk.tres` gains the root choice "Any word from the Drowned Causeway?" and node 10, where Maren acknowledges Nell and the Drowned Causeway.
- **receipts**: boards/sources/posts 12 -> 13, offering NPCs 36 -> 37, NPC registry 37 -> 38, quest chains 10 -> 11 (30 -> 33 quests), place beats 27 -> 28 (badlands arch moves to two-voice places), harvest rows 2 -> 3, Codex graph totals 1,656 records / 6,355 edges / 109 orphans / 109 leaves, new family hash, and new place beat link.
- **gates**: `test_biome_hazard`, `test_harvest_nodes`, `test_world_quests`, `test_world_boards_and_lore`, `test_world_place_stories`, `test_npc_anim_roots`, `test_world_copy_receipt`, `test_world_lore_receipt`, `test_world_lore_reader`, `test_world_quest_finding`, `test_biome_sites`, `test_data_naming_lint`, `test_content_reachability`, `test_content_ref_integrity`, `test_data_graph_receipt`, `test_data_graph_walker`, `test_quest_accept_law`, `test_world_lore_speakers`, `test_biome_bands`, `test_zone_geometry`, `test_world_map`, `test_map_landmark_wiring`, `test_landmark_catalog`.
- **graph**: declaration 62 families, 150 edges, 109 leaves; Codex graph 1,656 records / 6,355 edges / 109 orphans / 109 leaves; tresridge lint 62 families / 1,656 records / 6,226 edges, 0 violations.
- **not verified here**: live client walkthrough and rendered frames; the hub and hazard are verified headless only.

## Round 28 - swamp biome site (The Drowned Causeway)

- **site**: added `landmark_biome_swamp_causeway` and `zone_biome_swamp_causeway`
  on a real SWAMP sample at dir `(0.927186, 0.363125, -0.092008)`, 8.0 m above
  sea and 2.9 km from the nearest existing site. SWAMP was the last reachable
  climate band with no authored place. The zone claims no biome (owner stays
  `zone_starter_plains`), carries its own ambient colour, and is seeded with a
  notice board, mail post, readable lore note, NPC and 3-step quest chain.
- **landmark model and dress**: added the `swamp_causeway` kind to
  `BiomeLandmark` (stone abutment, timber piles, split deck, reed clumps,
  waymarker post and amber lantern; 5 palette materials, 6.9 m tall) and a
  marsh flora mix in `GlobeWorld._dress_biome_landmarks` (broadleaf, fern,
  mushroom, mycelium, tallgrass, log, lichen, bush).
- **lore and arrival**: `lore_zone_biome_swamp_causeway` added to
  `world_content_main` (28 lore rows across all records); generated the
  `drowned_causeway` splash texture and registered the zone in `SplashBanner`
  and `scripts/gen_story_art.py`.
- **hub chain**: `npc_swamp_causeway_warden` (Nell, the Fen Warden) and
  `swamp_causeway_warden_talk` offer `quest_mire_polyp_clearing` (KILL gloam
  polyp x2), `quest_mire_caps_shade` (COLLECT mooncap x2) and
  `quest_mire_word_fieldward` (TALK Maren at Meadowhaven); the note names the
  chain and the notice board lists the offers through the existing laws.
- **gates**: `test_biome_sites`, `probe_biome_landmark`, `test_swamp_biome`,
  `test_world_lore_receipt`, `test_world_lore_reader`,
  `test_world_boards_and_lore`, `test_world_place_stories`,
  `test_world_quests`, `test_world_copy_receipt`, `test_story_splash`,
  `test_data_naming_lint`, `test_quest_accept_law`, `test_world_quest_finding`,
  `test_zone_geometry`, `test_world_lore_speakers`, `test_biome_bands`,
  `test_world_biome_records`, `test_prop_biome_dress`, `test_prop_batch`,
  `test_dress_merge`, `test_world_map`, `test_map_landmark_wiring`,
  `test_landmark_catalog`, `test_globe_concord_loop`, `test_first_hour`.
- **graph**: declaration 62 families, 150 edges, 109 leaves (six merged glider
  model rows declared leaves); Codex graph 1,648 records / 6,215 edges / 109
  orphans / 109 leaves; tresridge lint 62 families / 1,648 records / 6,092 edges,
  0 violations.
- **not verified here**: live client walkthrough and pixel captures; models and
  art were checked headless and as a static splash image.

## 4. Lane ownership (no lane edits another lane's files)

| lane | owns | does not touch |
|---|---|---|
| **skins** | `scripts/gen_terrain_skins.py`, `game/data/textures/terrain/*`, `game/data/shaders/terrain_splat.gdshader`, `game/tests/test_terrain_splat_skin.gd` | `globe_clipmap.gd`, `terrain_gen.gd`, `terrain_provider.gd` |
| **biome law** | `game/scenes/worlds/terrain_gen.gd`, `game/scenes/worlds/terrain_provider.gd`, `game/core/world/ground_provider.gd`, new `game/tests/probe_biome_skin.gd` | clipmap, shader, textures, `test_terrain_splat_skin.gd` |
| **LOD engine** | `game/scenes/worlds/globe_clipmap.gd`, `game/core/frame/kv/sector_cache.gd`, `game/tests/probe_clipmap.gd` | terrain_gen, shader, water, prop_layer |
| **water** | new `game/data/shaders/sea_water.gdshader`, `game/core/world/water_kit.gd`, `game/scenes/worlds/globe_world.gd` (water slice: `_build_water`, `_push_sea_sun`, `_sea_sun_dir`), new `game/tests/test_sea_water.gd` | clipmap (except the `push_sea_sun` seam), terrain_gen, shader `terrain_splat` |
| **flora** | `game/core/world/prop_layer.gd`, new `game/data/shaders/foliage_wind.gdshader`, new `game/tests/test_foliage_look.gd`, new `game/tests/test_prop_batch.gd` | world content data, clipmap, terrain_gen |
| **parent** | `labs/prd-terrain-aaa.md`, `labs/prd-clipmap.md`, integration, preview captures, commit and push | lane files unless a merge fix is needed |

## 5. Workflows

- **Assets**: `python3 scripts/gen_terrain_skins.py` (and `--check`).
- **Focus checks** (direct):
  `cd game && /tmp/godot --headless --path . --script res://tests/<name>.gd`
- **Gates**: `probe_clipmap`, `probe_perf_budget`, `test_terrain_splat_skin`,
  `probe_biome_skin`, `test_sea_water`, `test_foliage_look`, `test_prop_batch`,
  plus the existing world gates: `probe_starter_village`, `test_village_frames`,
  `test_village_look`, `test_capitol_reach`, `probe_prop_layer`,
  `test_prop_ground_agreement`, `test_grass_night`, `test_quality_tier`,
  `probe_ground_sample`, `test_biome_reachability`.
- **Preview**: boot the 1280x720 noon rig (`SYN_SKY_PHASE=0.25`) and capture
  through the agent door `see` to `game/captures/agent/see_<label>_001.png`.
- **PR flow**: one draft PR for the program; lanes push to the same
  branch as their files land; parent integrates, runs gates, captures.
