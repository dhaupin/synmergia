### Fixed

- **Emberreach Arch stone reads as weathered rock, and standing water reads as
  dark bog (T0G0RM-SYN-K6P65).** New `badlands_stone.gdshader` gives every Arch
  stone part one procedural sandstone material with continuous colour/roughness
  variation, soft warped strata, pale upper faces, damp dark feet, grain and
  pitting; the old flat rock/sand/dark/pale colour-band materials are removed.
  Broken capital slabs and rim chips plus half-buried foot chips break the base
  and capital silhouettes. `still_water.gdshader` darkens shallow body colour,
  mixes a mud/weed tint from the weed bed under the surface, and softens
  reflection with view distance (far water roughens and loses mirror-like
  specular); the Drowned Causeway bog tint is darker. Same-seat eye frames show
  the pond water region dropping from mean RGB (86, 104, 112) / luma 100.4 to
  (52, 58, 54) / luma 56.2.
