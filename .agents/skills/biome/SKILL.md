---
name: "biome"
description: "Make and tune Synmergia's biomes: the main world's seventeen climate bands, their palette and scatter densities in world_content_main.tres, the six-layer skin weights and tint, biome landmarks, and the conjured worlds' BiomeBand records. Use when adding or tuning a biome, its colours, its scatter or its landmark."
---

# Biomes

Canon: `labs/prd-terrain.md` (climate and biome law), `labs/prd-terrain-aaa.md`
(3.1, 3.3 skin weights and tint), `labs/art-direction.md` (palette and look).
Related skills: `.agents/skills/terrain/` (renderer, tiles, shader),
`.agents/skills/props/` (solid props, landmarks' collider law).

## Main world: climate bands

`TerrainGen` (`game/scenes/worlds/terrain_gen.gd`) owns the pure climate law
of direction + seed. The seventeen stable ids are `TerrainGen.BiomeId`:

`OCEAN_DEEP`, `OCEAN_SHELF`, `SHORE`, `ALPINE`, `TUNDRA`, `DESERT`, `SWAMP`,
`TAIGA`, `FOREST`, `GRASSLAND`, `ALPINE_MEADOW`, `LAKE`, `RIVER`, `JUNGLE`,
`SAVANNA`, `STEPPE`, `BADLANDS`.

| Function | Owns |
| --- | --- |
| `climate_temperature(d, seed)` | Latitude band + altitude lapse + noise; `snow_cover` freezes. |
| `climate_moisture(d, seed)`, `climate_moisture_field` | Octave noise shaped by land mass. |
| `climate_biome_at(d, seed, height, surface)` / `climate_biome_id(d, seed)` | The band decision. |
| `climate_swamp_wetness(d, seed, height, surface)` | SWAMP's lowland marsh body (low + wet + gentle + patchy; homeland belt exempt). |
| `climate_biome_weights(d, seed)` / `_biome_weights_from` | Smooth blend weights. |
| `splat_skin` / `splat_skin_from` | Six layer weights + aux + tint: `splat` = grass/dirt/rock/sand, `aux` = snow/bright, `splat2` = litter/scree, `tint` = rgb (mean ~1.0) + wetness. |
| `biome_tint_from`, `biome_color`, `biome_base_color` | Tint and palette reads. |

### Palette and densities are DATA

- `game/data/world_content/world_content_main.tres`, `biomes` rows: one row
  per BiomeId with `biome_id`, `name`, `ground_color`, detail/grass/tree/
  stone densities (km2 values; `-1.0` = unauthored, not zero). Read through
  `DataService.get_world_content()`; `TerrainProvider` publishes the palette
  (`TerrainGen.set_ground_palette`) and serves `density_read`.
- `TerrainGen.biome_builtin_color` is only the fallback for a boot with no
  record. `test_biome_bands` fails naming any code whose authored colour and
  built-in fallback disagree -- edit both when you retune a colour.
- Conjured worlds (moon, underworld) carry their own
  `world_content_<world>.tres` records; providers keep no literal tables
  (`test_world_biome_records`).

### Skin rules (pinned by `probe_biome_skin`)

- Weights stay in [0, 1] and the six sum never pass 1.
- Forest / taiga carry litter; desert / shore / grassland do not. Alpine /
  badlands carry scree.
- Tint separates biomes by hue (forest green, desert warm) and wetness rises
  with moisture and rivers.
- Altitude rock exposure: `ROCKLINE_H_MIN` (190 m) to `ROCKLINE_H_FULL`
  (300 m), with seeded outcrop patches adding scree (spawn apron and ocean
  bed exempt).
- The law is deterministic; `TerrainProvider.surface_sample` forwards
  `splat`, `aux`, `splat2`, `tint` unchanged.

### A biome is content: no dead bands

`test_biome_reachability` sweeps the planet (Fibonacci points) and requires
every band to appear `MIN_HITS` times, except feature-borne bands pinned on
their authored feature (DESERT on the Sun Pans atoll). A band the law can
never return is a silent bug (OCEAN_SHELF, TAIGA and SWAMP were all dead
before Round 15). The allowlist canaries must still be dead. `test_swamp_biome`
pins SWAMP's shape (hits, purity, low+warm+wet, edges, marsh districts,
record row). `probe_terrain_climate` pins the climate fields; `test_biome_sites`
pins the biome sites.

### Biome landmarks

Five authored structures stand at the atlas rows
`game/data/landmarks/landmark_biome_<kind>.tres` (`LandmarkData`, `world_id =
"main"`, `zone_id = zone_biome_*`):

| kind | landmark | zone |
| --- | --- | --- |
| `badlands_arch` | The Emberreach Arch | `zone_biome_badlands_arch` |
| `jungle_shrine` | The Verdant Shrine | `zone_biome_jungle_shrine` |
| `savanna_totem` | The Golden Veldt Totem | `zone_biome_savanna_totem` |
| `taiga_stela` | The Frostpine Stela | `zone_biome_taiga_stela` |
| `tundra_cairn` | The Pale Cairn | `zone_biome_tundra_cairn` |

Builder: `game/entities/biome_landmark.gd` (RefCounted, no autoload):
`KINDS`, `palette(kind)`, `build(parent, kind, planet_radius, ground_lift,
...)`, `place_landmarks(parent, rows, ...)` (keeps only main-world known
kinds, refuses unknown quietly/once). Origin at the base, +Y = radial up,
1 unit = 1 m, deterministic per kind, `PropCollider` bodies from the parts.
Gate: `probe_biome_landmark`.

Voice (`labs/prd-psy.md` sec 4): observational names, no creedal or
"blessing" language in player-facing copy.

## Conjured worlds: BiomeBand records

- Schema `game/core/schemas/biome_band.gd` (`class_name BiomeBand`, Resource):
  bands around the settlement seat. Fields: `id` (`biome_` prefix, filename
  == id), `display_name`, `world_id`, `family` (`CRAG`, `DEAD_TREE`,
  `MYCELIUM`, `STALAGMITE`, `GRASS`), band geometry (radii in metres),
  `count`, `sub_count`, palette, `collider_mode` (`"stone"` = solid,
  `"paint"` = walk-over).
- Records in `game/data/biomes/` (5 underworld bands: `biome_underworld_crag_ring`,
  `biome_underworld_dead_grove`, `biome_underworld_mycelium_field`,
  `biome_underworld_odd_grasses`, `biome_underworld_stalagmite_runs`).
- `game/scenes/worlds/underworld_provider.gd` maps band id -> local biome id
  (`BIOME_CRAG`, `BIOME_GROVE`, ...; never renumber) and owns the
  biome->prop-kind dispatch the prop layer calls. Add a new band as a record
  + a provider row, never as a hardcoded list.

## Gates

```sh
godot --headless --path game --import
sh scripts/godot_test_runner.sh probe_biome_skin probe_terrain_climate test_biome_reachability test_biome_bands test_swamp_biome probe_biome_landmark test_biome_sites test_world_biome_records test_prop_biome_dress -j 1
```

Terrain skin / shader gates live in `.agents/skills/terrain/SKILL.md`. Do not call a
biome change better without a viewed frame; name what the frame shows.
