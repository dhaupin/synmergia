# T139-SYN-QW7RM -- world look round 1: real atmosphere sky, AgX look and scanned CC0 ground

Task key: `T139-SYN-QW7RM`. Branch `feat/T139-SYN-QW7RM` cut from `cairn` at
`7f58566d`, merged with `cairn` `32e0fd8a` (PR #443) for the final frames,
then merged `3b91b9a5` (PR #444) before the push; the tests and gates below
ran on that final tree. No grass this round. No world content, dialogue or
data records touched. Seven terrain slots got new image files only; the splat law,
tile names, `.import` files, biome tints and `detail_n.png` are untouched.

## 1. Atmosphere, light, tonemap and post

The runtime `Environment` was already built in code by `SkyLaw.build_environment()`
before this round; the `game/data/roots/world/environment.tres` stub had no
runtime reader and latest `cairn` (T140, PR #443) cut it. `test_dead_content_wiring`
pins that path absent, so this round did not re-add it: `SkyLaw` stays the one
author of the environment.

- **Sky dome** (`sky_dome.gdshader`): single-scattering Rayleigh + Mie integral
  (5 view steps, 3 light steps, Rayleigh beta `(0.058, 0.135, 0.30)`, Mie
  `(0.040, 0.039, 0.038)`, `SUN_E 2.2`, soft shoulder `atmo / (1 + atmo * 0.22)`)
  blended over the painted ramp by `u_scatter = scatter_weight(phase)` (1 in
  day and golden hour, 0 in deep night). Stars fade with `1 - u_scatter`.
  No samplers added; all old uniforms and pinned tokens kept.
- **Sun arc** (`SkyLaw.sun_direction(phase)`): the arc tilts about the east-west
  axis, so dawn (0.0) is east, noon (0.25) is high and south, dusk (0.5) is
  west. Before, the arc rotated about Z and put sunrise near phase 0.08 and
  sunset near 0.42. `SkySun`, the `SkyMoon` terminator and the sky shader all
  read the same function.
- **Sun light** (`SkyLaw.sun_light_color` / `sun_light_energy`): day colour
  `(1.0, 0.955, 0.87)`, low-sun colour `(1.0, 0.60, 0.32)`, energy ramps from
  a low-sun floor of `0.35 + 0.65 * high` up to the day value. `SkySun`
  delegates to these.
- **Moon**: `SkyLaw.apply_moon()` paints the sky's moon glow and sky light from
  the live `SkyMoon` (its direction and `lit_fraction()`); `globe_world.gd`
  pushes it after `SkyLaw.apply` each frame. Sky colour `(0.62, 0.72, 0.95)`,
  sky floor 0.22, ramp high 0.45.
- **Fog**: exponential depth fog plus height fog (`FOG_HEIGHT`
  2.0/2.5/3.0 m, `FOG_HEIGHT_DENSITY` 0.006/0.008/0.010 per tier), sun-scatter
  0.12, dusk tint `(0.86, 0.50, 0.30)` fed through `fog_light_color(phase)`.
  Before, height fog density was 0.
- **Tonemap and grade**: `TONE_MAPPER_AGX`, `AGX_WHITE 16.0`, `AGX_CONTRAST 1.12`,
  exposure `EXPOSURE_DAY 1.12` / `EXPOSURE_NIGHT 1.2`
  (`exposure_for(phase)`); adjustments grade brightness 1.0, contrast 1.04,
  saturation 1.10.
- **Tier ladder** (respects `GraphicsService` cuts; `apply()` still writes the
  clock look at 0.25 s cadence):
  - LOW: depth + height fog, no glow, no grade, no SSAO, no SSIL.
  - MEDIUM: fog, glow (softlight 0.35, intensity 1.0), grade; no SSAO, no SSIL.
  - HIGH: all of MEDIUM plus SSAO (radius 1.6, intensity 1.8, power 1.5,
    detail 0.5, horizon 0.06, light affect 0.12) and SSIL (radius 3.0,
    intensity 1.0, sharpness 0.98, normal rejection 1.0). `GraphicsService`
    gains the SSIL law `ssil_setting_for(tier, ao) = ao and HIGH` beside the
    SSAO law and reports `ssil` in `applied_state`.
- **Warm night trail fill**: `test_night_visibility` (63/0) and the night frames
  show the warm tan trail fill at spawn still in place.

Limits stated plainly: SSAO and SSIL are Forward+ only and HIGH only; the web
Compatibility renderer gets none of the two. The capture tier at 1280x720 was
MEDIUM, so the SSAO/SSIL path is proven by the law tests
(`test_world_look_t139`, `test_graphics_service`, `probe_world_atmosphere`), not
by a HIGH-tier frame.

## 2. Scanned CC0 ground

Each of the seven slots was rebuilt from a 1k JPG scan set (Diffuse, normal GL,
Displacement) down to a 512 px pair:

- `*_n.png` 512x512 RGB normal map (OpenGL +Y), from the source normal map.
- `<slot>.png` 512x512 RGBA: RGB is the source diffuse, alpha is the
  displacement contrast-normalised and stretched 1%..99.5% (height hint for the
  splat shader as before).

`detail_n.png` is still the procedural detail normal. `.import` files, slot
names, `terrain_splat.gdshader` logic, biome tints and `CREDITS.md` licence flow
are unchanged (the shader only got a new licence note).

| Slot | Source | Link |
| --- | --- | --- |
| grass | ambientCG Grass007 | https://ambientcg.com/a/Grass007 |
| dirt | Poly Haven brown_mud_dry | https://polyhaven.com/a/brown_mud_dry |
| rock | Poly Haven rock_face_03 | https://polyhaven.com/a/rock_face_03 |
| sand | Poly Haven sand_01 | https://polyhaven.com/a/sand_01 |
| litter | Poly Haven forest_leaves_02 | https://polyhaven.com/a/forest_leaves_02 |
| scree | Poly Haven rocks_ground_02 | https://polyhaven.com/a/rocks_ground_02 |
| snow | Poly Haven snow_02 | https://polyhaven.com/a/snow_02 |

All seven are CC0 (Poly Haven Licence / ambientCG CC0 1.0); sources and the
derivation note are in `CREDITS.md` under "Scanned ground textures (CC0)".

Size on disk: the 14 slot PNGs are 8.88 MB (was 5.72 MB), +3.16 MB; the whole
folder with `detail_n.png` (119 KB, unchanged) and `.import` files is 9.02 MB
(was 5.86 MB). The native pack grows by that amount. The web export presets
exclude `data/textures/terrain/*` (tiles stream at runtime), so the tiles do
not enter the web pack: a control export of `Web Default` on the before tree
(`32e0fd8a`) is 36,234,164 bytes and on the final tree 36,302,240 bytes,
+68 KB (+0.19%; that delta covers this branch's scripts plus PR #444, and no
tile bytes). `video_mem_mb` in the probe was identical
before and after (142.31 / 144.88 MB): the `.import` BC3/RGTC policy decides
VRAM, not the PNG bytes.

`test_terrain_splat_skin` now pins the measured mean and spread of each scanned
tile (per-channel mean, standard deviation band, snow stays blue >= red and
red > 150) instead of the old procedural values.

## 3. Frames viewed

Four comparison cards, one per phase, each 1600x900: left = before
(`cairn` `32e0fd8a`), right = after (this branch merged with `32e0fd8a`);
top row = spawn vista, bottom row = hill vista (`go_to` to x 44.4, y 9.0,
z 709.2). All at 1280x720, Vulkan on lavapipe (software rasteriser), Xvfb,
MEDIUM tier auto-selected, `SYN_AGENT=1`, `SignService` clock override:
noon 0.25, dusk 0.47, night 0.75, dawn 0.03. All four cards were viewed; the
after images were captured on the merged tree (`t139_after_*`), the before
images on a worktree at `32e0fd8a` with the same probe.

![noon comparison](T139-SYN-QW7RM-compare-noon.jpg)

![dusk comparison](T139-SYN-QW7RM-compare-dusk.jpg)

![night comparison](T139-SYN-QW7RM-compare-night.jpg)

![dawn comparison](T139-SYN-QW7RM-compare-dawn.jpg)

What the frames show:

- **Noon (0.25).** Before: flat blue sky with one hard pale procedural cloud,
  grass a pale washed green, trail a faint smudge. After: pale hazy scattering
  sky with a soft cloud and the sun's halo on the horizon, a lush darker green
  meadow with visible scanned detail (clover speckle, close-cut texture), a
  clearly textured brown dirt trail and hazier far ridges. Same on the hill:
  before the slope is flat pale green with a blurry trail; after it is a rich
  green meadow with a textured dirt track.
- **Dusk (0.47).** Before: purple starry sky, a hard peach cloud, field a dull
  dark teal. After: blue-grey twilight sky, the cloud lit warm pink, the field
  green with readable scanned grass, far ridge in haze.
- **Night (0.75).** Before: flat deep navy sky, ground almost black-green.
  After: navy sky with stars and a soft moon glow and lighter horizon, moonlit
  ground with visible scanned texture; the warm tan trail fill in front of the
  player at spawn stays warm (T078).
- **Dawn (0.03).** Before: purple starry sky over a yellow-green field. After:
  soft blue-pink hazy sky with a warm sunrise glow along the horizon, the hill's
  crest edged in warm light, brown-red trail on a textured green slope.

Environment log before vs after (MEDIUM): tonemap 2 (Filmic) -> 4 (AgX),
exposure 1.00 -> 1.13, fog height density 0.00 -> 0.01, glow true -> true,
adjustments false -> true.

## 4. Performance receipt

Same machine, same runner, software Vulkan (lavapipe/llvmpipe on CPU), Xvfb
1280x720, MEDIUM tier, 4-frame average after boot, `PerfReceipt.block()`:

| View | Run | Frame ms (avg) | Draw calls | Primitives | Video mem MB |
| --- | --- | ---: | ---: | ---: | ---: |
| spawn | before (`32e0fd8a`) | 1476.6 | 724 | 1,170,953 | 142.31 |
| spawn | after (branch, run A) | 1343.4 | 931 | 1,326,029 | 142.31 |
| spawn | after (merged, run B) | 1352.5 | 986 | 1,455,160 | 142.31 |
| hill | before (`32e0fd8a`) | 1245.7 | 536 | 1,294,226 | 144.88 |
| hill | after (branch, run A) | 1654.1 | 607 | 1,555,862 | 144.88 |
| hill | after (merged, run B) | 1329.4 | 586 | 1,718,432 | 144.88 |

A third merged after capture ran beside the smoke set on the same CPU and is
not comparable (spawn 2044.5 ms / 951 calls, hill 2499.4 ms / 607 calls).

Reading:

- Frame time on this CPU rasteriser is noise-dominated: spawn is 8% faster in
  both after runs, hill is 34% slower in run A and 7% slower in run B against
  before. There is no reliable frame-time change to claim either way.
- Video memory is flat (142.31 / 144.88 MB in every run).
- Draw calls rose by about 200 at spawn and 50 to 70 at hill; primitives vary
  from run to run (spawn 1.33M -> 1.46M between the two after runs). The probe
  does not print the `PerfReceipt` node count, so this receipt is not
  node-matched and the call/primitive delta cannot be attributed to the look
  change with confidence. Known gap, not fixed this round.

## 5. Tests and gates

Run on the final tree (branch + `cairn` `32e0fd8a` + `cairn` `3b91b9a5`),
Godot 4.7.2. The frames in section 3 were captured on the `32e0fd8a`-merged
tree, before PR #444 landed; that PR cuts data records and touches no shader,
sky, terrain or texture code.

- import (`--headless --import`): exit 0, 0 errors.
- smoke set: 25 passed, 0 failed (108 s).
- `test_world_look_t139` (new, 64 checks): all pass. Locks the built
  environment (AgX, grade, fog, SSAO, SSIL, clouds, cut stub absent), the tier
  cuts, the shader tokens and no-sampler rule, the sun arc and colour/energy
  law, `SkySun`/`SkyMoon`/`globe_world` hooks, exposure and fog colour, the
  SSIL law and the `CREDITS.md` source names.
- `probe_world_atmosphere`: all checks pass. `test_sky_look_aaa` 41/0.
  `test_graphics_service` 66/0. `test_night_visibility` 63/0.
  `test_dead_content_wiring` 81/0. `test_terrain_texture_import` 24/0.
  `test_terrain_splat_skin`: exit 0.
- `--lint-sets`: OK (826 names declared, 879 runnable tests on disk, 53
  pinned).
- `scripts/check_docs_links.py`: OK (367 files).
- `scripts/task_ids.py check`: OK (106 rows, max T141).
- `npm run check:data`: OK (web mirror current, 58 categories; leaf manifest
  ok, 104 leaves). The repo has no lockfile, so dependencies came from
  `npm install --no-package-lock`.
- web export (`Web Default`, pack to `web/game.pck`, hash in
  `web/game.pck.hash`): exit 0, 0 errors; new pack 36,302,240 bytes, new hash
  `7ad106d6d0d81b1a9916d86cfdbf33c765346c80e2da149051def7b20428a96a`
  (was `a48283e5...`).

Not done or not checked: no HIGH-tier frame (SSAO/SSIL by law tests only); no
web browser frame of the new look; the cold-cache import noise
(`enemy_slime_lod1.glb` embedded `image/webp` errors, 20 lines) is pre-existing
and does not appear in the warm working-tree import above; grass is the next
look round.
