# T0G06T-SYN-MMS5J -- TERRAIN: the hill capture attributed, the dry control retired

Task key: `T0G06T-SYN-MMS5J`. Branch `terrain/T0G06T-SYN-MMS5J-attribution` off `cairn` `6a7f52bd`.

T160 left two questions open (section 6 items 1 and 6): the hill capture's primitives fell 18.6 % "at the same blade count" without attribution, and the dry spot compared the law with its own pin while a literal-`true` leg could not fail. Both are closed by measurement.

1. **The -18.6 % is not a prop change.** New instrument `game/tests/probe_prop_bill.gd` (filed in `scripts/testsets.conf` `[perf]`, two real checks so it cannot be an empty receipt) prints the per-family structural bill at a capture spot from the real builders. At the hill direction on both trees, twice on the current tree (byte-identical): grass 1,779,084 -> 1,746,254 tris (-32,830, five species families, the T160 band/proposal law's mix shift), props 327,322 -> 327,322 (0), total 2,106,406 -> 2,073,576 (-1.56 %). The prop layer therefore accounts for 1.7 % of the 1,931,628 primitives that fell. The rest cannot be code: the six-file diff between the commits has no clipmap change and no prop geometry change (prop_builders is kelp colours only), and the capture pinned no node/chunk count -- the repo's own law says a draw receipt is only comparable at an identical node count. Recorded as a measured negative result.
2. **The dry control is retired, not refreshed into a fake cross-check.** Round-20 19,296 measured pre-T149 ground; it is retired in the DRY NOTE. A new independent estimator (`grid_baseline`, 2 m cells) measures 1,054 blades against the law's 7,620, and the 7x gap is the IMPORTANCE path (the dry chunk's target is the chunk budget, not the disc's accepted share), so the spot has no external control and the leg is now labelled a REGRESSION PIN. The vacuous `_check(..., true)` leg is deleted: 21 legs -> 20, all real.

Gates: `test_grass_receipt_t160` 20/0; `probe_prop_bill` 2/0 through the runner; `test_grass_carpet_t143`, `test_grass_carpet_settles`, `test_meadow_depth_t144`, `test_meadow_rocks_t146` pass (JOBS=2); `--lint-sets` OK; `tasks_gate` PASS.

Report: `labs/tasks/reports/T0G06T-SYN-MMS5J_ATTRIBUTION.md`.
