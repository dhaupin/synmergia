# T0G38A-SYN-5R38A -- world lane round 38

Branch `freebuff/r38` off `cairn` at `f101630c`, brought up to latest `cairn`
(`40f931a3`) before the PR checks. PR #635 into `cairn`, merged with a merge
commit when the checks are green.

## What landed

- Shoreline split law in `globe_clipmap.gd`: a ring quad that straddles the
  sea line splits at its edge midpoints up to `COAST_SPLIT_LEVELS = 4` deep
  (midpoints sampled from the ground law), and only the land side is emitted
  (sea-side ground is skipped; straddling triangles are clipped on the sea
  plane). The far coast now follows the true shore instead of a 981 m chord
  plane floating over the water as a pale shelf with sawn edges.
- Proof first: `test_shore_split_r38` S1/S2 failed on `cairn` (peak float
  54.03 m above sea over true seabed, 32 m overhang offshore); after the law
  both pass (peak 0.52 m, overhang 0 m).
- Fresh eye-level before/after frames at the cove in
  `reports/T0G2X6-SYN-SNW5K_frames/`: `round38_before_beach_overlook.png`,
  `round38_after_beach_overlook.png`, `round38_before_beach_waterline.png`,
  `round38_after_beach_waterline.png`, `round38_before_beach_far_shore.png`,
  `round38_after_beach_far_shore.png`.
- Named anchors not moved (SEG, RSUB, sea level, shell, sea shader, terrain
  splat shader, snow law, sky, grass counts); `terrain_gen.gd` untouched;
  closure ceiling unchanged at 131,290.
- Checks: focused set 7 passed / 0 failed of 9 with 4 jobs;
  `test_detail_install_budget` passes alone; `test_clipmap_teleport_budget`
  T7c fails identically on `cairn` without this change (pre-existing);
  lint 5 passed / 0 failed; `--lint-sets` OK; docs links OK; tasks gate PASS
  and day index regenerated.

Full report: `reports/T0G38A-SYN-5R38A_ROUND38.md`.
