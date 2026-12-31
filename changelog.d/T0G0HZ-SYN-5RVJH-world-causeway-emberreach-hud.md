### Fixed

- **Drowned Causeway sits in a marsh, Emberreach Arch sits in its ground, and
  the hub HUD/labels are clean (T0G0HZ-SYN-5RVJH).** `TerrainGen` authors a
  site-local marsh basin at the Causeway (pond bed, ragged mud bank, land
  tongue, standing water override, mud splat/tint and dark bog water tint);
  the Causeway builder drops the grey plinth for footing stones, embedded
  pilings, an approach ramp, a reed/cattail belt and a contact shadow. The
  Emberreach Arch gets a terrain-conforming apron with buried skirt, locally
  seated bases/slabs/rubble and a contact shadow. `terrain_splat.gdshader`
  raises the crag/T154 slope gates and widens the `bm_high` ramp to soften
  contour streaks and the horizon band; scatter refuses steep badlands/alpine
  slopes and the high ridge behind the Arch, and the rock field skips steep
  slopes. The empty top-centre Compass band now follows its ancestor
  CanvasLayer visibility when the HUD is hidden, and world readables use short
  labels (`Notice Board`, `Letter Post`, `Note`) with smaller text and a 90 m
  visibility range so they no longer overlap or clip.
