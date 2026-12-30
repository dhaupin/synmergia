# T154-SYN-7YV9P -- world look round 6: cliff read at distance, water edge, grass coverage after receipt

### Added

- **Cliff read at 55-130 m (T154-SYN-7YV9P).** `terrain_splat.gdshader` adds a
  T154 steep-rock block keyed on the real surface slope, not the vertex-painted
  rock weight: `t154_rock = smoothstep(0.10, 0.34, slope) * (1 - snow)`,
  `t154_str = t154_rock * smoothstep(0.12, 0.32, slope)`. Steep faces mix 0.86
  toward warm granite (`rock.rgb * (1.16, 1.07, 0.93)`), carry tilted, warped
  bedding planes on the wall's own height axis (`alt * 0.38` cycles/m, beds
  +-32 % with a dark undercut seam at 0.60), meandering vertical joints at two
  scales (`t154_c1` 0.62, groove `t154_g1` 0.26, fine `t154_c2` 0.44 fading
  out over 140-340 m, all scaled by `u_cliff_cracks`), and a ledge-lip normal
  tilt (`t154_ledge_n` from the bed gradient, clamped +-0.9, applied as
  `wn - wup * n * 0.60`) so the sun separates shelf from undercut. The
  high-ground cold lean (`col_high`) is pulled 0.60 back toward warm granite
  on steep rock. All existing T149 pinned lines stay.
- **Crisp water-edge foam.** `still_water.gdshader` adds a solid froth lip on
  the land contact (depth under `lip_w` 0.13-0.22 m, lapping) plus a broken
  lace band behind it (`lace_w` 1.55-2.30 x `u_foam_depth_m`), merged into
  `foam` so the waterline reads white from a low close camera.
  `terrain_splat.gdshader` adds a matching sea-edge surf lip and torn lace on
  the terrain (`surf_lip`, `lace_n`, `surf_w`) and widens the shore wet band
  to `max(wet_band, surf_w)`.
- **Wet stone base and lapping collar.** `rock_detail.gdshader`: local wet
  band `u_local_wet_band` 0.46 m, `u_wet_darken` 0.62, `u_wet_roughness`
  0.28; the wet stone darkens a further 22 % right under the foam ring; a
  broken foam collar sits at the sea surface (`abs(above)` 0.015-0.065 m) and
  at a local water surface (`abs(above_w - 0.005)` 0.015-0.060 m), torn by a
  two-scale noise mask, and lifts roughness/specular. All three shaders stay
  WebGL2-safe: `terrain_splat` keeps 3 sampler uniforms, `rock_detail` and
  `still_water` keep 0.

### Changed

- **Thin-slice grass chunks get an importance sampler.** `prop_stream.gd`
  (`_grass_lattice_step`, `_grass_advance`): the root cause of the round-20
  `dry` after-receipt shortfall (7,590 of 19,296 instances) was an edge chunk
  (key 16791564, cdist 100 m, target 6,399) whose uniform-sampler acceptance
  `accept_sum` was 0.00005, giving `attempts_cap` 63,990,000 draws and about
  130 s of CPU for one chunk; the settle engine could not finish it and the
  stream stalled behind it. A chunk now switches to a 12x12 lattice CDF
  sampler (cell weight = mean corner `falloff x grass density`; proposal
  floor 0.35 on near-water and mixed nodes) when
  `attempts_est = target / accept_sum > 12 x base_target`; the density
  lottery divides the cell weight back out (`dweight < lot * cw`), so blade
  density stays falloff x splat density. All other chunks keep the T144
  uniform rejection law byte-identical, so control counts are unchanged.
- **Web pack.** See below (re-exported from the final tree).
