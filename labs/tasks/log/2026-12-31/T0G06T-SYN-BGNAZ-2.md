# T0G06T-SYN-BGNAZ -- the kelp probe states a verdict (#513)

**The probe measured nothing, then measured the wrong thing.** `#495` was red on
`godot (g3)` only, on one leg: `test_vacuous_guard` -- `probe_kelp_bed_frames`
was registered (the KELP BED pin) and printed no verdict at all. The obvious fix
was to add it to `EXEMPT`; that is the fix this round refused.
**What it does now.** Two halves, both real:
- STRUCTURAL (every run, headless included): the authored `WEED_MIX` / `REFRACT`
  / `CAUSTICS` / `WEED_UV_SCALE` are non-zero (a zeroed constant makes the A/B
  pair photograph nothing); the water shader DECLARES every uniform the probe
  binds, read off `_params()` -- the same dictionary `_water_mat` iterates, so
  there is one list, not two (`set_shader_parameter` on an undeclared name is a
  silent no-op, the same defect class as a dead theme key); and the generated
  `weed.png` loads (256x256).
- PIXEL (only when `DisplayServer` is not headless): the ON frame differs from
  the OFF frame; two grabs of the SAME state differ by nothing; the bed keeps a
  green lead over the other channels through the sheet.
**The A/B metric was measuring the ripple.** First cut compared the ON and OFF
frames and read 4.8% of samples differing -- and then, with `u_weed_mix`,
`u_refract` and `u_caustics` ALL pinned to constants (the switch ignored), it
still read 4.0% / mean 3.93. The water shader animates off `TIME`, so consecutive
grabs differ on their own. `RenderingServer.time_scale` does not exist in 4.7.2;
`Engine.time_scale = 0.0` DOES freeze shader TIME -- a same-state pair then reads
exactly **0.0% / 0.00**, the real effect measures **1.5% / 3.42**, and the pinned
switch reads 0.0% and REDS the leg (proven on the branch, then restored). Floors
sit at 0.5% / 1.0, under half the measurement.
**A headless grab hangs, it does not fail.** `await RenderingServer.frame_post_draw`
never fires under `--headless`, so the first version of the verdict hung the run
for 180 s instead of stating one. `_has_renderer()` now short-circuits the pixel
half and the probe SAYS it ran the structural half only.
Receipts: headless `4 passed, 0 failed` (exit 0); the pixel lane under Xvfb,
GL fallback (this host has no Vulkan surface extension) `6 passed, 0 failed`;
`test_vacuous_guard` now reports `840 with a receipt, 4 exempt, silent=[]` (was
`839 ... silent=[probe_kelp_bed_frames]`); `scripts/vacuous_check.sh` answers
`receipt` for the headless log. The `EXEMPT` list is unchanged at four.
