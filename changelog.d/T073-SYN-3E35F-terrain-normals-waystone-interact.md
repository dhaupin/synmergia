### Fixed

- **Terrain skin drift gate (T073-SYN-3E35F).** `scripts/gen_terrain_skins.py
  --check` failed on all seven `_n.png` normal maps: commit `d421f8f6` (T061)
  re-encoded them as opaque RGB because alpha is unused, while the generator
  still wrote RGBA. Added `write_png_rgb` (bpp 3, same adaptive filter picker
  as `gen_icons.write_png`, IHDR colour type 2) and `encode_normal` now emits
  RGB. The seven normals were regenerated with byte-for-byte identical pixels
  (verified by decoding old and new); `--check` now prints "terrain skins
  match the generator" and exits 0. Net +67 KB vs the old Pillow re-encode,
  still ~314 KB below RGBA. `test_terrain_splat_skin`, `probe_biome_skin` and
  `test_export_texture_quality` pass.

### Added

- **Waystone is solid in world and a real Concord interact prop
  (T073-SYN-3E35F).** New `game/entities/waystone.gd` (the `_waystone`
  factory in `village_props.gd` only sets name, position and radial basis):
  mounts the `waystone` ModelData through DataService, `RuneHalo` (steady
  1.05 when the code is whole, else 0.6 + 0.15 sin), and calls
  `PropCollider.attach(self)` in `_ready()` -> `PropBody` box 0.98 x 2.66 x
  0.98 m on the solid layer, mask 0, group `climbable`. Joins `waystones`;
  `try_interact` reads the live Concord tally from SignService (read-only:
  `code_whole` / `shared` / `waiting`), prompt `[E] Read the waystone`;
  `globe_player._try_interact` gains `_activate_nearby_waystone()` (4 m)
  after the Concord Stone leg. `test_globe_concord_loop` now runs 52 checks,
  0 failed, including live physics-space rays at 0.25 / 1.3 / 2.4 m that hit
  the PropBody 0.49 m off the axis and a clear ray above the finial.
- **Three new repo skills (T073-SYN-3E35F).** `skills/terrain/SKILL.md`
  (clipmap pipeline, splat shader channels, tile/normal laws, quality levers,
  gates), `skills/biome/SKILL.md` (17 climate bands, data palette and
  densities, skin rules, reachability, landmarks, BiomeBand), and
  `skills/props/SKILL.md` (VillageProps batches, PropCollider, Concord
  E-interact pattern, solidity receipts). `skills/README.md` indexes them;
  `skills/skins/SKILL.md` drops the stale drift note and records the RGB
  normal law.
