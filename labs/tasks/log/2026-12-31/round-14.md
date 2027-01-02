# Round: the ground's own refusals (world layer, PR #1205)

- **Six placement laws, each with a probe that fails without it** (`probe_scatter_ground_law` R/W/G/V/S legs, `probe_fauna_seat_law` F legs). The scatter layer now asks the world before it plants: the cartway deck, standing water, the boot plaza (family-aware: blockers refused, grass kept) and the painted snow.
- **The snow was the sharpest one.** Paint buries a site by temperature, the carpet is keyed by biome, so 14979 of 14979 blades on snowy chunks stood in the snow (worst at full cover in a grassland). One law now, `TerrainGen.snow_cover`, read by both paint sites and the scatter layer.
- **`_derive_grass` was dead** -- it wrote `out["grass"]`, nothing read it, so the probe's grass legs were counting an always-empty array and passing for that reason. Deleted; the carpet is the one grass.
- **The plaza comment said 480 m; the constant says 320 m** (`SPAWN_FLAT_FULL_ANG = SPAWN_FLAT_ANG * 0.4`). Fixed both places that repeated it.

### Open follow-ups from this round

- **Zone geometry is a flat-world placeholder.** Every `data/zones/*.tres` has `zone_center = (0,0,0)` and a 300-500 m radius, so `TerrainProvider.zone_for_dir` cannot resolve a globe direction and falls back to a hardcoded nine-biome match. Measured cost: **6 of 36 harvestable land sites (17%) get no zone and never register with HarvestService** -- ore in the badlands (biome 4) and the alpine (biome 16) is drawn but cannot be mined. The fix is authored globe geometry per zone (a `globe_center`/`globe_radius` pair on `ZoneData`), then `zone_for_dir` reads the catalog instead of the biome match.
- **`spawn_sundered_sea`'s three creatures stand 7-12 m below the sea line by design** (a diver, a drowned custodian, a tidebound ancient). No `aquatic` flag exists on `SpawnTableData`, so a future land table authored into the sea would not be refused. Left alone rather than guessed.
