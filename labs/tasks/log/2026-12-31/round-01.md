# CURRENT STATE (snapshot 2026-11-14)

**World shape.** Spherical only. `project.godot` boots `globe_world.tscn`; the
planar world and its controller are deleted (see
`archive/prd/prd-planar-retirement.md`).

**Terrain.** `globe_clipmap.gd` is the sole renderer -- the legacy
`globe_terrain_streamer.gd` is deleted, and `globe_world.terrain_render` is a
compatibility read that warns and falls back to `"clipmap"`. Ground laws live
in providers: `terrain_provider.gd` (main world), `moon_provider.gd`,
`underworld_provider.gd`, over `core/world/ground_provider.gd`. Props, flora,
harvestable detail and the Sundered Sea beds live in `PropLayer`, on a stable
player-independent grid (`prop_chunk.gd`: icosa face + barycentric cell).
Visible water reads the same `OceanVolume` the swim law reads through
`WaterKit`; the clipmap draws the standing-water sheet, the road deck and the
chart-LOD overlay.

**Addressing is still icosahedral, deliberately.** `nsc9.gd`,
`icosahedral_faces.gd`, `spatial_fragmenter.gd` and `prop_chunk.gd` are the
addressing layer, not renderer residue -- do not "clean them up"
(`legacy-inventory.md` sec B).

**Bridges.** `srv/julia-bridge/` runs a stdlib-only sidecar on `127.0.0.1:8090`
(started by the container entrypoint); `MultiIsoService` mirrors the entity
roster into it and exposes canonical PropChunk queries. Presolve artifacts are
the deliberate offline channel (terrain 59.1x, prop scatter 17.7x).

**Predictive prefetch.** `LODManager` and the planar chunk generator are gone.
`markov.gd` addresses PropChunk int keys; `PropLayer.enable_prefetch` warms the
predicted cell; `globe_world` arms it once the local body has an `entity_id`.

**Progression.** One five-rung scale, `core/schemas/game_tier.gd` (renamed from
`skill_tier.gd`); `UNCOMMON` retired and 287 `.tres` rarity ints migrated. Each
class ships 3 signatures + exactly 10 upgradable skills. One skill engine
(`core/combat/skill.gd`); `core/schemas/skill.gd` is data-only. Taunt drives the
aggro table.

**Tests.** ~233 receipts. 10 failures are known and reproduce on a clean tree
(agent_driver, full_boot, globe_input_parity, interaction_pipeline,
kill_rewards, respawn_live, splash_to_play, ui_alive, two lint self-tests) --
environment/CI-only until proven otherwise.
