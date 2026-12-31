### Fixed

- **`probe_kelp_bed_frames` states a verdict (#513).** The probe rendered the
  kelp-bed A/B pair and printed nothing, so `test_vacuous_guard` refused it as a
  registered test with no receipt. It now runs three structural legs on every
  run (the authored weed/refract/caustics constants are live, the water shader
  DECLARES every uniform the probe binds, the generated weed texture loads) and
  three pixel legs when a renderer draws (the ON frame differs from the OFF
  frame, two grabs of the SAME state differ by nothing, the bed stays readable
  through the sheet), and exits 1 on any failure. The A/B leg FREEZES the shader
  clock (`Engine.time_scale = 0.0`): unfrozen it read 4.8% of samples differing
  while every effect uniform was pinned to a constant -- it was measuring the
  ripple, not the switch. Frozen, a pinned switch reads 0.0%/0.00 and reds.
  No exemption was added; the EXEMPT list is unchanged at four.
