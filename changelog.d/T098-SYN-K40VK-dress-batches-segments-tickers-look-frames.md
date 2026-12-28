### Added

- **Dress MultiMesh batch merge (`game/core/world/dress_merge.gd`,
  `detail_garnish.gd`, `globe_world.gd`).** `DressMerge.batch_multimeshes(root,
  min_group = 2)` merges static dress MultiMesh leaves that share a mesh,
  surface materials and render state into one `DressBatch<n>` per part shape;
  wrappers keep their names and `dress_kind` / `dress_source` metas. Wired
  after `fold_leaves` for PlazaSkirt (30 -> 4 batches), BiomeLandmarkDress
  (48 -> 13) and ShoreTideline (8 -> 2): 86 -> 19 batches (-67 draws), nodes
  -48, 341 instances / 13,630 tris preserved. Gates O1-O8 in
  `test_dress_merge.gd`; `test_prop_batch.gd` B9b; `probe_prop_density.gd`
  counts wrappers by meta.
- **Rendered look-frame probe (`game/tests/probe_perf_look_frames.gd`).**
  Pinned in `scripts/testsets.conf` `[untriaged]`. Renders and asserts the
  8-tri wildflower bloom + 6-tri stem (real `PropLayer` batches), the one-
  MultiMesh `Stars` billboard from two camera angles, and base vs `_lod1`
  actor pairs for `npc_merchant_general` and `enemy_bandit`; 47 legs pass and
  10 PNGs land in `labs/reports/T098-SYN-K40VK-*.png`.

### Changed

- **Small orb / ring primitive segments (`harbor_lights.gd`, `ferry_vessel.gd`,
  `blessed_mark.gd`, `sky_sun.gd`, `village_props.gd`).** 20 small spheres and
  rings drop from the 64x32 defaults: lamps 10x5 (120 tris), motes 8x4 (80),
  halo 10x5 (120), SunDisc 24x12 (624), torus rings 24x10 (480). -79,944
  tris; whole-globe mesh tris 678,229 -> 598,297 (-11.8%).
- **Idle world tickers (`waystone.gd`, `concord_stone.gd`, `ancient_door.gd`,
  `moon_gate.gd`, `arena_gateway.gd`, `weather_event_service.gd`).** Pulse
  entities beyond 120 m from the viewer (camera, else local player) sleep and
  wake on a 0.5 s poll; arena stones re-stamp once if moved before sleeping;
  the weather service sleeps once its spark hook is connected and wakes only
  while an aurora window is open. Active `_process` tickers at boot: 49 -> 40.
- **Perf ceilings (`game/tests/test_perf_receipt.gd`).** Section H re-pinned:
  nodes <= 3,900, meshes <= 960, MultiMesh batches <= 140, instances <= 43,000,
  materials <= 340, batched triangles <= 400,000 (measured 349,892; T097
  ceilings were 4,100 / 1,000 / 230 / 44,000 / 350 / 480,000).
