### Fixed

- **Standing water respects each lake's murk, and the Emberreach Arch has a
  real rock silhouette and relief (T0G2FK-SYN-2K6CQ).** `TerrainProvider.water_murk`
  feeds a per-water 0..1 murk value through the clipmap water `UV.y` into
  `still_water.gdshader`, so clear lakes keep blue-green water with light mud
  while the Drowned Causeway bog keeps its dark olive tint. Five-lake before/after
  eye frames rise from luma 69.4-79.4 to 81.0-95.1 and saturation from 0.07-0.11
  to 0.09-0.14; the Causeway stays dark (59.6 -> 62.4). The Arch's stacked boxes
  are replaced by lofted rock columns, a curved broken bridge, hoodoo spires,
  rock capitals and rubble; `badlands_stone.gdshader` adds bump relief and crack
  cavity shading. Arch crop edge energy rises 18% wide and 21% at eye height.
