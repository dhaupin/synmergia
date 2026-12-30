# T144-SYN-M3ADW -- world look round 3: meadow depth

### Added

- **Near-field meadow depth (T144-SYN-M3ADW).** `grass_carpet.gd` tier table
  raised: MEDIUM 740k sites/km2, cap 60,000 (field 518k with the 0.7 grass
  mult, was 164k); HIGH 760k, cap 62,000; `GRASS_PER_CHUNK_CAP` 32,000 ->
  64,000; 3.0 ms derive budget unchanged; lattice 9x9 -> 13x13.
  `GrassCarpet.grass_point` folds over-diagonal (`u + v > 1`) points on
  face-diagonal cut cells back inside the real triangle (the old
  `PropChunk.cell_point` piled them on the hypotenuse); the lattice takes
  exact ground reads on mixed cells (`lattice_mixed_flags`: gate, density
  spread, species, near water) and keeps the cheap sample on pure cells.
  The candidate loop rejects by lottery before any ground read.
- **Plants that read at 20 m.** Lush and gold clumps 13 -> 17 blades (34
  tris), reeds 7 -> 9 blades; new seed plume clump (3 stalks, crossed rachis
  + 8 drooping spikelets, 0.92 m), blossom head clump (3 flowers on stems,
  8-petal daisy face, 0.32 m head spread, 0.69 m), red accent plant (8-leaf
  rosette + 4 crimson spikes, 0.59 m). New `BLOOM_PINK` and `BLOOM_PURPLE`
  kinds; `drift_roll(dir)` (~40 m field) + `bloom_kind` open flower drifts
  (daisy / pink / butter / purple, about 2x rate) and thin between drifts.
- **Distant meadow blend.** `terrain_splat.gdshader` gains `u_meadow_far`,
  `u_meadow_far_start`, `u_meadow_far_end` (3 sampler uniforms unchanged):
  past the grass stop radius the ground albedo mixes toward lush -> olive ->
  gold meadow colours from the grass splat weight, wetness, tint warmth and
  patch, the same inputs the grass law reads. `globe_clipmap.gd`
  `_bind_meadow_far()` binds 0.86 strength over 0.85-1.60 x the tier radius
  (LOW 59.5-112 m, MEDIUM 110.5-208 m, HIGH 178.5-336 m). Zero instances.
- **Reeds in shallow water.** Wading law (`REED_WADE_MIN_M` 0.10,
  `REED_WADE_MAX_M` 1.00, `wade_depth`, `wade_ok`, `wade_weight` 1.0 -> 0.15
  taper): reeds stand in standing water 0.10-1.00 m deep, including refused
  sand-floored pond beds when the cell touches grass-splat shore
  (`lattice_shore_grass >= 0.38`); soft land edge (`density_w` x 0.45 + 0.55
  x shore_k); wading reeds gain 0.45 x depth in height. Water sheet and its
  0.35 m clearance rule unchanged.
- **Receipt `game/tests/test_meadow_depth_t144.gd`** (registered under
  `[world]`): 48 checks, 48 passed. `test_grass_carpet_t143` 61/0 with two
  pins updated (L4 probes a 900k field; T9 accepts a wading reed).
- **Frames + receipt.** `labs/reports/T144-SYN-M3ADW-compare-noon.jpg`,
  `-compare-close.jpg`, `-after-closeups.jpg`, `-tiers.jpg` (HIGH + LOW),
  `-web.jpg` (in-browser WebGL2 frame of the web export).

### Changed

- **Web pack.** `web/game.pck` 36,387,576 bytes (+18,924 over round 2's
  36,368,652; pre-merge 36,378,668), hash
  `f0e2b136779160674acf528dc66c52945ac2892744a7064735921752d940faf1`
  (re-exported after merging `cairn` `bb81aac4`; pre-merge
  `7c45dba1df70fa7fc72729b460ba2a8436f9b73f3d52cb42ebac208eb0d2e863`; round 2
  `3fe150f31e58f3d7c957f95a40573aecc2816f68598ae8a79e22fda5df545ac6`).

### Notes

- Report: `labs/reports/T144-SYN-M3ADW_MEADOW_DEPTH.md`. MEDIUM spawn band
  21,422 base clumps (was 6,856; control 37,791), 44,987 instances; media
  perf against `efaf29e`: primitives 2.64M -> 6.66M at spawn, 2.67M -> 6.20M
  at hill, video mem +2.1 / +2.6 MB, frame ms +35% / +43% (software raster,
  shared VM, load 3-6). Still short of the references: 57% of the control's
  clump count, card clumps, regular flower heads, colour-only far blend, and
  the in-browser frame is only partly derived at 1 fps on SwiftShader.
