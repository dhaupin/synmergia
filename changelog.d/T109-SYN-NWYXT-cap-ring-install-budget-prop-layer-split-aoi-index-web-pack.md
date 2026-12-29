### Added

- **Module `game/core/world/prop_stream.gd` (T109 prop_layer split).**
  Stateless streaming/async-derive/prefetch/merge/harvest module extracted
  from `prop_layer.gd` (1,931 lines) as `static func name(layer, ...)`;
  the `PropLayer` facade keeps the original method signatures.
- **Module `game/core/world/prop_builders.gd` (T109 prop_layer split).**
  Stateless prop mesh/array builders (3,220 lines) extracted from
  `prop_layer.gd`; the facade keeps thin wrappers and the state variables.
- **Test `test_aoi_scale_index.gd` (11 checks).** Phase 4 AOI per-tick index:
  exact routing equality with a verbatim copy of the pre-T109 routing on a
  mixed diff and on a 5,200-entry diff, index reuse and epoch rebuild,
  hash-pair fallback reuse, source pins, timing info. Pinned in
  `scripts/testsets.conf`; `test_detail_install_budget` extended to 23
  checks (cap/ring staged install legs D5/D6).

### Changed

- **Cap and ring installs on a tick budget (`globe_clipmap.gd`).**
  `_commit_cap` / `_commit_ring` now return `_install_begin` states drained
  by `_advance_build` through `_install_step` within the tick budget, and
  `_advance_cold_build` stages every job kind. Cold rebuild cap tick
  6.04 -> 2.81 ms, ring ticks 8.88-15.65 -> 3.95-7.48 ms; incremental
  re-centre ring ticks 9.71-17.35 -> 2.97-9.00 ms; staged mesh == sync mesh.
- **`prop_layer.gd` shrinks 5,130 -> 958 lines** into the two modules above;
  no behaviour change (facade == module parity and every module constant
  re-exported by `PropLayer`, gated by `test_prop_module_split`, 25 checks).
- **Phase 4 AOI per-tick index (`tick_service.gd`).** `_build_aoi_index`
  classifies the tick diff once (zones + boxes, instances, spatial buckets by
  chunk with one `bytes_to_var` per entry, non-spatial list) and
  `_compute_aoi_diff` selects per client by linear merge, preserving the
  exact pre-T109 entry order; the client LOD tier is resolved once per tick.
  At 10k entities / 50 clients / 5,200-entry diff: Phase 4 392.52 -> 62.92 ms
  (7.85 -> 1.24 ms/client, -84 %), single `_compute_aoi_diff` 7.97 -> 0.91 ms.
- **`test_perf_receipt`** settles the clipmap build lane (`mesh_pending()==0`
  + 3 stable draw-bill frames) before the asserted D/E bill, so a staged
  cold install cannot land between the two measurements.
- **Web pack re-exported.** `web/game.pck` 35,713,012 -> 35,919,036 B
  (+206,024 B), sha256 `a7d5825f...d1da`; `web/game.pck.hash` left to CI.
