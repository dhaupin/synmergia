### Added

- **Natural continent outlines through a pure coastline layer
  (T0G2NX-SYN-NRNH2).** A deterministic signed push/pull coastline field
  (`coastline_offset`, `coastline_land_delta`, `coastline_raw`) now composes
  over the natural landfield and the Sundered backend: broad bays, headlands,
  asymmetric coasts and patched offshore islets, all pure functions of
  (dir, seed) from existing value noise and a fixed salt. All authored anchors
  stay zero (spawn plateau/apron, cove/capitol flat, island+moat, mountain
  lake, Sun Pans, polar caps, Sundered Strait, T149 stone river-valley and
  waterfall corridor), and high inland land fades out. The cove bay now closes
  into shore between 0.11 and 0.26 rad instead of slicing the homeland to the
  sea. The 1024 world chart is rebaked; `test_coastline_round35` pins the
  layer, anchors, continuity and backend compose.
