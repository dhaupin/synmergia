### Fixed

- **Emberreach Arch shafts read as rugged rock and clear lakes read blue-green
  (T0G2JH-SYN-TWCFR).** The rock loft now builds stepped strata with cap
  overhangs, vertical fractures and six ledge shelves, and the badlands stone
  bump uses finer grain with sharper medium weathering. Clear lakes get a
  saturated clean-water teal/deep palette and earlier teal falloff while bog
  water keeps its dark values: eye-frame saturation rises from 0.08-0.16 to
  0.31-0.43 with luma near before, and the Drowned Causeway stays dark bog.
  The lake probe also scans a full-FOV terrain cone so `lake_south` looks across
  open water instead of a basin rim wall; `lake_ridge`'s diagonal grey mass is
  attributed to the sky cloud deck, not terrain.
