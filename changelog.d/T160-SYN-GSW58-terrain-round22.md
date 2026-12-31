# T160-SYN-GSW58 -- terrain round 22: grass density receipt back on the control law, video memory split, kelp-bed look

### Added

- **Grass density receipt test.** `game/tests/test_grass_receipt_t160.gd`
  (in `[world]`) drives the real band update, lattice, sampler and
  `_build_grass_batch` on the five receipt spots (spawn, hill, dry, lake,
  kelpfall) with the decorative day salt pinned to 0. It requires:
  (R1) every spot's blade total inside +/-10 % of the round-20 capture
  control (spawn 65,743, hill 69,728, lake 14,869, kelpfall 639); the dry
  spot pins today's ground-truth count 7,620 and prints the stale round-20
  control 19,296 (T149 outcrop paint turned the dry anchor into bare rock,
  see the test header); (R2) every chunk that receives a carpet has a
  grass-weighted lattice node inside the 130 m radius; (R3) a chunk with no
  grass-weighted node in radius derives zero blades and is never re-enqueued
  by later band passes; (R4) every importance-path chunk places its target
  and no job is left alive.
- **Grass lattice helpers.** `GrassCarpet.lattice_grass_nodes` counts the
  lattice nodes inside a radius whose proposal weight is above zero;
  `GrassCarpet.lattice_ak` returns the proposal weight field (density_w;
  kelp full weight; `PROPOSAL_FLOOR` 0.35 on near-water and mixed nodes; 0 on
  refused nodes).

### Changed

- **Grass sampler back on the T144 control law.** `prop_stream.gd` restores
  the control rejection law (`fw < lot`, then `fw * dweight < lot`) that
  T154's shared lottery had replaced with `min(fw, d / cw)` (which alone
  raised the lake spot 23 %). The importance path now draws its cell from
  the CDF proportional to `fw * ak`, reweights by `dweight < lot * ak`
  against the bilinear `lattice_ak` field, caps attempts at
  `clamp(round(target * wbar / accept_sum), target, target * 12)` and stops
  at the target, so a chunk lands on the control count instead of a
  re-estimated one.
- **Band enqueues only chunks with a grass-weighted node in radius.** The
  chunk lattice is read once per chunk and cached (`prop_layer._grass_lat_cache`,
  cleared on configure and unload); `_update_grass_band` skips a cached
  chunk whose lattice holds no grass-weighted node inside the radius. A
  chunk with no grass therefore runs one zero-target job, then stops
  cycling every band pass.
- **Kelpfall biome look pass (submerged weed bed).**
  `prop_builders.gd`: kelp blades carry a dark-root to lit-green-tip paint
  (was dim teal silhouettes), the kelp material tint moves from cool
  blue-green (0.62, 0.86, 0.84) to lit weed-bed green (0.74, 0.94, 0.72),
  and the per-clump tone spread widens. `still_water.gdshader` back face:
  the underwater sheet is lightest over the shallow weed bed (depth
  1.0-1.3 m) and falls to the deep blue-green by 2.6 m, so the bed reads
  against a depth gradient. Zero new samplers, zero new uniforms; the
  front-face water (lakes, shoreline) is unchanged.

### Fixed

- Lake grass no longer overshoots the control (19,009-19,411 in T154 ->
  14,014 in the T160 capture, -5.8 % vs control 14,869); hill 70,351
  (+0.9 %); spawn 67,352 (+2.4 %); kelpfall 616 (-3.6 %); dry 7,514 on
  today's bare-rock ground (control law, stale control printed).

### Notes

- `video_mem_mb` split, gates and the full grass table: see
  `labs/reports/T160-SYN-GSW58_TERRAIN_ROUND22.md`.
