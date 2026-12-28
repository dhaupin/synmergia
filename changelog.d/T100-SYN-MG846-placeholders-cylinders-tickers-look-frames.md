### Added

- **Rendered look-frame probe (`game/tests/probe_t100_look_frames.gd`).**
  Pinned in `scripts/testsets.conf` `[untriaged]`. Renders and asserts the
  T100-capped primitives on the real builders: the dungeon portal (stone
  arch, rune band, 24x10 torus ring, 24x1 shimmer disc) on a dusk stage, a
  ten-prop daylight line-up from the real `CylinderMesh` builders of
  `village_props`, `starter_village`, `pans_monolith`, `ferry_vessel` and
  `capitol_monolith`, and the fallback bodies side by side (player ball,
  guard capsule, real escort post, agent ball). 58 legs pass and 6 PNGs land
  in `labs/reports/T100-SYN-MG846-*.png`.

### Changed

- **Placeholder, portal and escort-post primitive segments
  (`globe_world.gd`, `escort_post.gd`, `agent_body_service.gd`).** 8 sites
  drop from the 64x32 / 64x8 / 64x4 defaults: guard `BodyPlaceholder`
  capsule 12x6 (504 tris), portal ring torus 24x10 (480), portal shimmer
  disc cylinder 24x1 (144), player ball sphere 10x5 (120), escort post
  `Torso` capsule 10x5 (360), `Head` sphere 12x6 (168), `WayToken` torus
  24x10 (480), agent ball 10x5 (120). -30,920 tris in the boot bill, -4,104
  per spawned agent body; radii, sizes, materials and node names unchanged.
- **Bare 64x4 `CylinderMesh` prop segments (`village_props.gd`,
  `pans_monolith.gd`, `ferry_vessel.gd`, `starter_village.gd`,
  `capitol_monolith.gd`, `defend_site.gd`, `scenes/npcs/*.tscn`).** 23 prop
  sites plus 3 NPC scene placeholder cylinders (8 placed) and the defend
  shrine footing drop from the 64x4 default (768 tris) to 8x1-16x1
  (48-96 tris). Whole-tree cylinder instances 47 / 29,249 -> 47 / 3,725 tris
  (-25,524); with the cylinders T099's dress merge copies into its merged
  ArrayMesh groups, whole-globe static mesh tris 611,474 -> 376,938
  (-234,536, -38.4%).
- **Idle actor component tickers (`core/components/health_component.gd`,
  `combat_component.gd`, `aggro_component.gd`, `entities/defend_site.gd`).**
  Each `_process` sleeps with `set_process(false)` at rest and wakes from its
  own state writers (health: legacy respawn timer or self-rez cooldown;
  combat: `in_combat`; aggro: taunt or in-combat; defend site: woken by
  `try_interact`). Active `_process` tickers at boot 41 -> 16 (-25); physics
  tickers 42 unchanged (`combat_component._physics_process` stays on).
- **Perf ceilings (`game/tests/test_perf_receipt.gd`).** Section H re-pinned:
  nodes <= 3,850, meshes <= 950, MultiMesh batches <= 128, instances <=
  42,000, materials <= 338, batched triangles <= 385,000, plus new H7 static
  mesh triangles <= 410,000 (measured 376,974 at the seat). `test_perf_receipt`
  15 passed, 0 failed.
