# T0G39A-SYN-R39SD -- world lane round 39

Branch `freebuff/r39` off latest `cairn` at `717a64d9`. PR #643 into `cairn`,
merged with a merge commit when the checks are green.

## What landed

- Round 38 close-out: `test_clipmap_near_cover` passes. `globe_clipmap.gd`
  `_apply_mesh` no longer adds an empty ground surface for an all-sea ring
  (rings 2..4 around the Sun Pans after the r38 coast law), and the test skips
  a surface with no vertex array. The savanna probe far clip was the pale sea
  (4000 m cut the sea shell before the 4.4 km horizon): the probe far is now
  60000 m in `probe_coast_frames_r39.gd` and `probe_biome_hub_frames.gd`, and
  the true-coast frame is committed as `round39_savanna_coast.png`.
- Round 39 seam: the wet shore band at the cove covered the whole ~30 m flat
  beach shelf because the shader measured shore bands in height above the sea.
  One law: `shore_m = above / tan(theta)` from the shader's own `slope`, and
  the wet band, foam lace and surf lip read `shore_m`; the dry beach strip
  stays a height band.
- Measured at the cove (`test_shore_band_r39`): band run from the waterline
  mean 52.7 m / worst 87.0 m before, mean 4.1 m / worst 8.0 m after.
- Fresh eye-level before/after frames in
  `reports/T0G2X6-SYN-SNW5K_frames/`: `round39_{before,after}_shore_band_*`
  and `round39_savanna_coast*.png`.
- Named anchors not moved: shore uniform values, sea shell, sea shader,
  terrain law, snow law, sky and grass counts unchanged; `terrain_gen.gd`
  untouched; autoload closure ceiling unchanged (131,290).
- Checks: focused set 8 passed / 0 failed (including the five lint tests);
  `--lint-sets` OK; docs links OK; tasks gate PASS and day index regenerated.

Full report: `reports/T0G39A-SYN-R39SD_ROUND39.md`.
