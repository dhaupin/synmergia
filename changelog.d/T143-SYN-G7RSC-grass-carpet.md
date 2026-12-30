### Added

- **World look round 2: the grass carpet (T143-SYN-G7RSC).**
  New `grass_carpet.gd` law (tier profile, splat gate, species, falloff,
  sparse-layer rolls) and `grass_blade.gdshader` (zero textures, one global
  `TIME` and wind direction, travelling gust front, flat LOW variant).
  `PropStream` now streams grass per chunk in a band around the viewer with a
  per-chunk cap and a per-frame derive budget; `PropLayer` re-exports the new
  constants and wrappers; `PropBuilders` adds the lush / gold / reed meshes and
  the seed-head, wildflower and red-accent layers beside the pinned base
  `Grass` node; `TerrainProvider.grass_ground()` exposes the splat, wetness,
  sea and water-table read the gate uses. LOW / MEDIUM / HIGH each own their
  radius, instance budget and detail scale. No textures added, no sky,
  atmosphere, fog, tonemap or terrain slot touched.
  New test `test_grass_carpet_t143` (61 checks). Report:
  `labs/reports/T143-SYN-G7RSC_GRASS_CARPET.md`.
