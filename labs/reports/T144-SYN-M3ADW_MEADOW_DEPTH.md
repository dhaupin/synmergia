# T144-SYN-M3ADW -- world look round 3: meadow depth

Task key: `T144-SYN-M3ADW`. Branch `feat/T144-SYN-M3ADW` cut from `cairn`
`efaf29ed` (PR #451, round 2), then merged with `origin/cairn` `bb81aac4`
(PR #452 `T144-SYN-EMGD9`, PR #453 `T145-SYN-4BFK9`) before the final gates
and export; the merge touched no file of this round (it added mesh and
coordinator scripts and tests, appended `labs/TASKS.md` and one
`scripts/testsets.conf` line). This round closes the five gaps the round-2
report ([T143-SYN-G7RSC](./T143-SYN-G7RSC_GRASS_CARPET.md), section 7) listed,
in that order: near-field coverage at MEDIUM plus the cut-cell face-diagonal
fold; plants that read as plants at 20 m (plumes, flower heads, drifts, sparse
red); distant meadow colour from the splat past the grass stop radius; reeds
standing in visible shallow water; and the frames/perf receipt that round 2
did not capture (HIGH, LOW, in-browser WebGL2, MEDIUM before/after, close-ups).

No sky, atmosphere, fog, tonemap, splat texture, `CREDITS.md` or data record
was touched; no new binary texture; zero sampler uniforms added. The terrain
shader gained three float uniforms only (gap 3). No new config leaf.

## 1. Gap 1 -- near-field coverage at MEDIUM and the cut-cell fold

**Tier table** (`game/core/world/grass_carpet.gd`, `TIER`):

| Tier | radius m | sites/km2 | cap (per full cell) | detail | grass mult | full-cell ask | in-game field |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| LOW | 70 | 150,000 | 9,000 | 0.30 | 0.35 | 5,669 | 52.5k |
| MEDIUM (was) | 130 | 235,000 | 20,000 | 0.65 | 0.7 | 17,762 | 164.5k |
| MEDIUM (now) | 130 | 740,000 | 60,000 | 0.65 | 0.7 | 55,930 | 518k |
| HIGH (was) | 210 | 280,000 | 31,000 | 1.00 | 1.0 | 30,233 | 280k |
| HIGH (now) | 210 | 760,000 | 62,000 | 1.00 | 1.0 | 82,060 -> cap 62,000 | 760k |

`GRASS_PER_CHUNK_CAP` 32,000 -> 64,000 (it must admit HIGH's 62,000 and
MEDIUM's 60,000); `GRASS_BUDGET_MS` stays 3.0 ms. The three tiers stay
ordered on sites and on caps; HIGH is +47% over MEDIUM where T143 had +70%.

**Blades per clump.** The lush and gold clump mesh went from 13 crossed blades
(26 tris, 78 verts) to 17 blades (34 tris, 102 verts); the base clump is
unchanged (42 verts, pinned). Reeds are 9 blades (18 tris, 54 verts, was 7).

**Cut-cell face-diagonal quirk.** `PropChunk.cell_point` bends any
`u + v > 1` straight onto the hypotenuse, so on the ~1.6% of chunk cells that
are split by the face diagonal half the cell piles onto the diagonal line.
New `GrassCarpet.grass_point(key, u, v, depth)` folds `u + v > 1` to
`(1 - u, 1 - v)` first and then calls `cell_point`, so over-diagonal points
land inside the real triangle (corner (1,1) maps onto (0,0)). Full square
cells are identical to `cell_point`; `PropChunk.cell_point` itself is
untouched. Deterministic 6,000-sample test on a real cut cell: 100% inside,
max `u + v` 0.9999, area density by `u + v` bands 0.064 / 0.251 / 0.418 /
0.267 against the uniform-triangle law 0.0625 / 0.24 / 0.42 / 0.2775.

**Mixed-cell exact reads.** `GrassCarpet.lattice_mixed_flags(lat_buf, near)`
flags a lattice node when any cell touching it disagrees on the splat gate,
spreads `density_w` by more than 0.08, changes species, or is near water
(near flags folded in). `LAT_N` 9 -> 13 nodes per edge (about 27 m spacing
instead of 35-40 m). In `_grass_advance` a candidate whose cell is mixed (or
near water) takes an exact `grass_ground` read; a pure cell keeps the cheap
lattice sample. The candidate loop was reordered for cost: draw u, v, yaw and
compute `fw` and the lottery `lot` first, reject `fw < lot` before any ground
read, then read exact/lattice, gate, `fw * dweight < lot`, refusal, scale.

## 2. Gap 2 -- plants that read as plants at 20 m

`game/core/world/prop_builders.gd`: zero textures, WebGL2 safe, every normal
(0, 1, 0).

| Mesh | Shape | Verts / tris | Height |
| --- | --- | ---: | ---: |
| lush / gold clump | 17 blades | 102 / 34 | 1.06-1.08 m |
| reed stand | 9 broad blades | 54 / 18 | 1.32 m |
| seed plume clump | 3 stalks, each a tapered crossed stem + a feathery panicle (2 crossed rachis cards + 8 drooping spikelets) | 126 / 42 | 0.92 m, 0.53 m spread |
| blossom head clump | 3 flowers on stems, each an 8-petal daisy face around a domed yellow eye + sepals (head radius 0.11-0.14 m) | 216 / 72 | 0.69 m, widest heads 0.32 m |
| red accent plant | rosette of 8 leaves + 4 stems with 4-spike crimson heads | 120 / 40 | 0.59 m |

**Flower drifts.** New bloom kinds `BLOOM_PINK` (small pink) and
`BLOOM_PURPLE` (deep purple) beside daisy, butter and heath; no red in the
bloom mix. `drift_roll(dir)` is a slow ~40 m field; `bloom_kind` opens a drift
(about 2x the rate, mix daisy / pink / butter / purple) where the roll is
high and thins to 0.24x with the old daisy-dominant mix between drifts. Red
accents stay the sparse roll. Measured: 16.9% of lush sites bloom inside a
drift against 2.1% between; classify over 4,000 real-ish sites gives 209
blooms in all 5 kinds, 366 seed heads, 34 red accents. Tone test: pink has
r 1.00 > b 0.80 > g, purple has b 0.92 > r 0.66, daisy is near white and all
four kinds differ; `_bloom_tone_color` handles both; pink / purple / heath
instances are scaled x0.80, butter x0.88.

## 3. Gap 3 -- distant meadow blend

`game/data/shaders/terrain_splat.gdshader` gains three float uniforms
(`u_meadow_far` default 0, `u_meadow_far_start`, `u_meadow_far_end`), still
exactly 3 sampler uniforms. After the far hill form and before
`u_ground_gain`:

- `far_w = smoothstep(u_meadow_far_start, u_meadow_far_end, cam_m)`
- `meadow_w = w.r * far_w * (1 - snow_cover_w) * (1 - trail_cover) * u_meadow_far`
- dryness mirrors `GrassCarpet.dry_base / dry_factor`: wetness -> moisture
  (`(v_wet - 0.08) / 0.50`), grass tint warmth -> dryness, the same
  wetness/patch dry mix, then lush (0.24, 0.38, 0.15) -> olive (0.50, 0.50,
  0.24) -> gold (0.72, 0.56, 0.28), modulated by the existing macro tone.
- `albedo.rgb = mix(albedo.rgb, m_col, meadow_w)`.

`globe_clipmap.gd` preloads `GrassCarpet`, binds `u_meadow_far` 0.86 with
start 0.85 x radius and end 1.60 x radius in `_bind_meadow_far()` (called from
`_skin_material()`): LOW 59.5..112 m, MEDIUM 110.5..208 m, HIGH 178.5..336 m.
So the far blend begins just before the grass stop radius and reaches full
strength 60% past it, driven by the same grass channel, wetness, tint and
patch the carpet's own splat gate and species law read. Zero instances.

## 4. Gap 4 -- reeds in visible shallow water

`grass_carpet.gd`: wading law -- `REED_WADE_MIN_M` 0.10, `REED_WADE_MAX_M`
1.00, `wade_depth(site)`, `wade_ok(site)` (standing water 0.10-1.00 m over
ground above the sea; the sea is never waded), `wade_weight(site)` (1.0 at the
water's edge tapering to 0.15 at the deep line). `species_for` returns REED
for any wading site; `lattice_shore_grass(lat_buf, u, v)` is the largest grass
weight among the four lattice corners. Wading reeds may stand on a refused
sand-floored pond bed only when the candidate's cell touches a grass-splat
corner (`lattice_shore_grass >= 0.38`): that is what lets a reed line follow a
pond rim from a lush meadow instead of needing grass splat on the bed.

Soft land edge: the land reed band's `density_w` is multiplied by
`0.45 + 0.55 * shore_k` (0.45 at 1.04 m from the water rising to 1.0 on the
line). Wading reeds gain `tall += 0.45 * wade_depth` in `classify`.

`prop_stream.gd` places wading reeds where `site["water_gap"] < -WATER_MARGIN`
(0.08 m): exact ground read, wading branch, else refuse. Water sheet code and
the 0.35 m clearance rule are unchanged; the test instantiates the clipmap and
runs `_water_arrays_for` on a real pond: a 0.60 m triangle draws (1 tri), a
0.20 m corner is refused, a 0.36 m corner draws. In the lake chunk at MEDIUM:
2,581 reeds of which 2,101 wade 0.10-0.91 m deep (797 in the >= 0.35 m sheet
band), 355 on the land band, 0 bad; 1,804 lush clumps beside them. The test
also proves the chunk builds `GrassReeds` and `GrassSeeds` with matching
counts.

## 5. Frames viewed

All Godot frames: 1280x720, Vulkan on lavapipe (software), Xvfb, noon sky
(`SignService.set_clock_override(1.25 * 7200 s)`; the sky day is 7200 s, so
phase 0.25 = noon), `SYN_AGENT=1`. Before frames from a worktree at
`efaf29ed` with the same probe (temporary `--script` SceneTree driver, not
shipped, deleted before commit: boots `globe_boot.boot(self, 20000.0)`, drives
the player with `AgentDriver.act("go_to", {"at": ...})`, pauses the render
loop and advances `_grass_advance(150)` until the band settles, re-enables
rendering, averages 4 wall-clock frames and reads `PerfReceipt.block()`).
Close-ups use a free `Camera3D` on the player's radial up frame.

![noon comparison](T144-SYN-M3ADW-compare-noon.jpg)

`compare-noon.jpg`, 1600x900: left = before (`efaf29ed`), right = after
(this branch). Top row = spawn vista; bottom row = the T139 hill `go_to` mark
(x 44.4, y 9.0, z 709.2).

- **Spawn, before.** Short sparse tufts scattered over the green ground, the
  trail and Haven props clearly visible; about 6.9k clumps in the band.
- **Spawn, after.** Knee-high two-layer carpet over most of the disc with
  pale feathered plumes standing above it, white daisies at the bottom left,
  red accents near the player, 21.4k clumps (44,987 instances).
- **Hill, before.** Thin tufts on the slope, the old flat gold flower specks
  at right, bare ground showing between clumps and a bare grey-green crest
  beyond the 130 m stop radius.
- **Hill, after.** Dense tussocks over the whole hillside, plumes everywhere,
  purple flowers, the buttercup drift at right, red accents; the crest beyond
  the stop radius reads as a smooth green meadow tint instead of bare ground
  (the gap-3 blend).

![close comparison](T144-SYN-M3ADW-compare-close.jpg)

`compare-close.jpg`, 1600x900: left = before, right = after. Top row = dry
gold savanna spot (`SPAWN_CENTER*R + (-1185.8, 4540.0, -5041.2)`), bottom row
= lake shore (`SPAWN_CENTER*R + (-29.07, 1077.93, 0.0)`).

- **Dry savanna, before.** Sparse small gold tufts, bare scanned ground, the
  old hand-placed pink clusters; 4,540 instances in 3 chunks.
- **Dry savanna, after.** Dense golden tussocks with pale plumes, red accent
  plants, the same pink clusters; 13,302 instances. The splat gate still
  thins the field here (grass 0.58 / sand 0.31), so it is not a solid lawn.
- **Lake shore, before.** Grass flat with a few tufts and a pink cluster; a
  thin water sheet far right, no reeds in or near the water (2 reeds in the
  chunk).
- **Lake shore, after.** A stand of tall green reeds with pale plumes
  standing inside a drawn blue water sheet that reflects the sky, a soft
  grass edge above the waterline; 2,581 reeds beside 1,804 lush clumps.

![after close-ups](T144-SYN-M3ADW-after-closeups.jpg)

`after-closeups.jpg`, 1600x900 (all after, MEDIUM): top left = eye-level close
of the spawn carpet behind the player (17-blade clumps, daisy faces with
stems, red accent, plumes, Haven behind); top right = a 13-bloom drift
(white daisy heads and butter-yellow heads on visible stems, seed plumes in
the foreground, purple at the right edge); bottom left = the wading reeds in
the sheet; bottom right = the wide lake view (reed line at the waterline,
water sheet at left, smooth green far hill, grey gravel beach strip at right).

![tier frames](T144-SYN-M3ADW-tiers.jpg)

`tiers.jpg`, 1600x900: top row = HIGH (spawn, hill), bottom row = LOW (spawn,
hill). HIGH is the 210 m, 62-64k clump band: a solid tall carpet with plumes
everywhere, juicy buttercup drift on the hill. LOW is the 70 m flat tier:
sparse flat-shaded tufts, no sparse layers (595 clumps at spawn, 688 at hill).

![in-browser WebGL2 frame](T144-SYN-M3ADW-web.jpg)

`web.jpg` (1920x1080 capture of the 1280x719 CSS cloud-browser tab): the web
export (`web/game.pck` hash `7c45dba1...`, the site home page showed
"current build · 7c45dba" -- the frame predates the `cairn` merge; the final
re-exported pack is `f0e2b136...`, and the merge only added the mesh and
coordinator scripts and their test, which the globe view does not load)
served by the Vite dev server at `/game/index.html`
in the Freebuff cloud browser (Chromium, WebGL2, `crossOriginIsolated` true).
Reached the world through the page's own `window.SynmergiaAgent` wire
(Start playing -> Continue offline -> Play -> GlobeWorld), noon via a JS
`Date.now` shift (the real clock was in the night phase), arrival card
dismissed by one click. `SynmergiaAgent.perf()` at capture: draw calls 1,143,
primitives 1,543,515, video mem 110.2 MB, nodes 4,403, objects 52,891, fps 1
(frame_ms 1000 is the FPS monitor's snap at 1 Hz). The canvas backing store
was set to 1280x719 by the shell before the world booted, so the tier law
reads 920,320 px -> MEDIUM; the page does not expose the tier name, so that is
the law, not a readout. What the frame shows: Haven plaza at noon (gate,
monolith, portal pods, HUD, hero placeholder ball because the hero model had
not streamed yet at ~1 fps), with only a few clumps at 10-60 m. At a 3 ms
derive slice per rendered frame and SwiftShader running the world at about
1 fps, the 21k-clump MEDIUM band needs thousands of frames to derive, so the
carpet is only partly built in this frame. The frame proves the web build,
the new pack, WebGL2 and the wire; it does not show the finished meadow.

## 6. Performance receipt (vs `efaf29e`)

Same probe, same machine (shared VM, load average 3-6 on 4 CPUs during the
runs), software Vulkan (lavapipe/llvmpipe), Xvfb 1280x720, 4-frame wall-clock
average plus `PerfReceipt.block()`; grass instances summed over the grass
chunk nodes. `load` column: /proc/loadavg before -> after the run.

| View | Run | Tier | Frame ms | Draw calls | Primitives | Video mem MB | Memory MB | Grass instances | load |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| spawn | before `efaf29ed` | MEDIUM | 1611.97 | 1006 | 2,641,605 | 142.94 | 707.10 | 14,480 | 3.02 -> 5.1 |
| spawn | after | MEDIUM | 2174.65 | 1013 | 6,655,419 | 145.06 | 715.78 | 44,987 | 3.81 -> 5.14 |
| hill | before `efaf29ed` | MEDIUM | 1708.42 | 654 | 2,667,166 | 145.52 | 858.96 | 14,689 | 3.02 -> 5.1 |
| hill | after | MEDIUM | 2435.00 | 658 | 6,202,276 | 148.12 | 872.18 | 47,127 | 5.14 -> 6.45 |
| close dry | before | MEDIUM | 1521.07 | 364 | 3,717,653 | 144.34 | 1248.88 | 4,540 | 4.45 -> 6.06 |
| close dry | after | MEDIUM | 1467.48 | 359 | 5,587,417 | 144.94 | 1256.39 | 13,302 | 4.14 -> 6.45 |
| lake | before | MEDIUM | 1511.52 | 589 | 1,229,671 | 145.22 | 824.57 | 983 | 3.02 -> 5.1 |
| lake | after | MEDIUM | 999.28 | 639 | 2,001,088 | 145.60 | 825.32 | 7,126 | 4.14 -> 6.45 |
| spawn | after | HIGH | 3614.44 | 1022 | 17,907,077 | 150.65 | 777.72 | 136,341 | 4.98 |
| hill | after | HIGH | 3788.71 | 699 | 18,335,270 | 155.68 | 958.03 | 138,675 | 4.98 |
| spawn | after | LOW | 1503.58 | 951 | 1,434,259 | 142.36 | 660.00 | 1,190 | 3.47 -> 5.18 |
| hill | after | LOW | 1173.64 | 602 | 1,664,541 | 144.87 | 797.83 | 1,376 | 3.47 -> 5.18 |
| web | after | MEDIUM (law) | fps 1 | 1143 | 1,543,515 | 110.20 | 0 (web) | partly derived | n/a |

After instance breakdown (deterministic):

- spawn MEDIUM, 4 chunks / 20 nodes: 44,987 = Grass 21,441 + GrassLush 21,441
  + Seeds 1,222 + Blooms 781 + Red 102 (control `efaf29ed`: 6,856 base +
  6,856 lush + 388 + 340 + 40 = 14,480; original control 37,791 small clumps).
- hill MEDIUM, 4 chunks: 47,127 = Grass 22,502 x2 + Seeds 1,217 + Blooms 784
  + Red 122 (before 14,689).
- lake MEDIUM, 1 chunk / 6 nodes: 7,126 = Grass 1,804 x2 + Reeds 2,581 +
  Seeds 852 + Blooms 73 + Red 12 (before 983, 2 reeds).
- dry MEDIUM, 3 chunks: 13,302 = GrassGold 11,182 + Seeds 1,590 + Blooms 491
  + Red 39 (before 4,540).
- spawn HIGH: 136,341 = Grass 63,489 x2 + Seeds 5,446 + Blooms 3,423 + Red
  494; hill HIGH 138,675 = 64,651 x2 + 5,523 + 3,357 + 493.
- spawn LOW: 1,190 = Grass 595 x2 (no sparse layers, as designed); hill LOW
  1,376 = 688 x2 over 3 chunks.

Reading:

- **Clump count.** MEDIUM spawn band: 21,422 base clumps (21,441 sampled
  instances) against 37,791 on the control = 57% of the control's clump
  count, 3.1x round 2's 6,856. Total instances 44,987 = 1.19x the control's
  37,791, 3.1x round 2's 14,480.
- **Frame time.** Software-raster and noise-dominated on a shared VM (load
  3-6); no GPU claim. Spawn 1,612 -> 2,175 ms (+35%), hill 1,708 -> 2,435 ms
  (+43%), close dry 1,521 -> 1,467 ms (-4%), lake 1,512 -> 999 ms (-34%). The
  two view frames pay for 2.3-2.5x the primitives; the lake frame is cheaper
  because one chunk is built instead of four.
- **Primitives.** Spawn 2.64M -> 6.66M (+2.5x), hill 2.67M -> 6.20M (+2.3x):
  the 17-blade first-draw clump plus 3.1x the clumps. HIGH reaches 17.9-18.3M
  primitives and 136-139k instances; LOW is 1.43-1.66M and 1.2-1.4k instances.
- **Draw calls.** Essentially flat at spawn (1,006 -> 1,013) and hill (654 ->
  658): the 3.1x clumps ride the same 20 MultiMesh nodes. HIGH spawn 1,022;
  LOW spawn 951 / hill 602.
- **Memory.** Video memory +2.1 MB (spawn) / +2.6 MB (hill), +7.7 MB at HIGH
  spawn, -0.6 MB at LOW spawn: no new textures (the mesh vertex buffers grew
  with the clump and blossom meshes). Static memory +8.7 MB spawn, +13.2 MB
  hill.
- **Derive cost.** CPU derive for the 4-chunk spawn band at MEDIUM is about
  3.7-4.0 s (probe, 75 slices of 50 ms), HIGH about 8.5 s, so about 1,200 /
  2,800 frames at the 3 ms budget; the reordered candidate loop rejects by
  lottery before any ground read, and pure cells read the 13x13 lattice.

## 7. Tests and gates

All run on the final working tree, Godot 4.7.2 (headless), on 2026-12-30.

- import (`/tmp/godot --headless --path game --import`): exit 0, 0 errors.
- smoke set: **25 passed, 0 failed** (131 s; 25 passed, 0 failed again after
  the `cairn` merge, 186 s).
- touched tests (runner, 8 at once, 26 s before the merge, 57 s after):
  `test_meadow_depth_t144` (new), `test_grass_carpet_t143`,
  `test_terrain_splat_skin`, `test_prop_module_split`, `test_foliage_look`,
  `test_grass_carpet_settles`, `test_grass_night`, `test_quality_tier`:
  **8 passed, 0 failed**.
- `test_meadow_depth_t144` (new, `game/tests/test_meadow_depth_t144.gd`,
  registered in the `[world]` set next to `test_grass_carpet_t143`):
  **48 checks, 48 passed, 0 failed** on a direct run. Covers: tier ordering,
  MEDIUM/HIGH cell budgets and `GRASS_PER_CHUNK_CAP` 64,000, 3.0 ms budget,
  LAT_N 13; `grass_point` fold against `PropChunk.cell_point` and the
  cut-cell area law; `lattice_mixed_flags` (pure, density drop, gate flip,
  species change, near-water fold) and `lattice_shore_grass`; the six meshes
  (verts, tris, ground normals, colour gradient, height, spread, one
  surface); `drift_roll`, drift vs gap bloom rate, the pick law, the pink /
  purple / daisy tone colours, classify with all five bloom kinds and sparse
  red; the shader source tokens and uniform list (3 samplers), the clipmap
  binding for LOW / MEDIUM / HIGH; wade band boundaries, sea refusal, sand
  bed, `wade_weight` taper, wading classify as REED, soft land edge density,
  `lattice_shore_grass`; real-provider streaming: MEDIUM spawn band 21,422
  clumps / 44,987 instances, fullest spawn chunk 7,393 clumps, radius stop at
  129.4 m, 40 sampled blades on grass splat, lake chunk 2,456 reeds (2,101
  wading, 797 in the sheet band, 355 land, 0 bad) beside 1,864 lush, the
  drawn water sheet with 0.35 m clearance, and a 3 ms-sliced derive
  byte-identical to one pass.
- `test_grass_carpet_t143`: **61 passed, 0 failed**. Two pins updated for
  this round's tier table: L4 now probes a 900k sites/km2 field (the tier's
  own site budgets now exceed the old 250k probe and would all hit the same
  cap), and T9 accepts a reed that either stands on the land band with splat
  grass or wades the shallow rim (`wade_ok`).
- `--lint-sets`: OK (832 names declared, 885 runnable tests on disk, 53
  pinned `[untriaged]` after the merge added `test_mesh_coordinator_tick`;
  831 / 884 before the merge).
- `scripts/check_docs_links.py`: OK (379 files).
- `scripts/task_ids.py check`: OK after this report and the TASKS row were
  added (max T144).
- `npm run check:data`: OK (web mirror current, 58 categories read from
  `game/data/**/*.tres`; leaf manifest ok: 104 manifest leaves, 104 declared,
  104 graph orphans). `npm run sync:data`: exit 0, rewrote `lastSyncedAt` in
  `src/data/godot_data.json` only; that change was reverted. No new config
  leaf.
- `npm run test:codex-graph`: pass 14, fail 0. `npm run verify:codex`: 18
  passed, 0 failed. `npx tsc --noEmit`: exit 0.
- tresridge 1.2.0 (`npx --yes tresridge@1.2.0`): `lint game/data` -> 58
  families, 1,449 records, 3,608 edges, 0 violations, 0 warnings; `graph
  game/data --against game/data/relations.json` -> 0 added, 0 removed, 0
  changed, 1 not inferable (`achievements.required_achievements`, declared
  and still in the tree, pre-existing).
- `node scripts/test_web_shell_runtime.mjs`: OK (7 page files, 1 config
  asset, 14 listed, 2 R2-served). `python3 scripts/check_web_shell.py`: OK
  (12 tracked shell files, 2 R2-served files absent).
- web export (`/tmp/godot --headless --path game --export-pack "Web Default"
  ../web/game.pck`): exit 0, re-exported after the merge. Pack **36,387,576
  bytes** (+18,924 over round 2's 36,368,652; the pre-merge export of this
  round was 36,378,668, +10,016). `web/game.pck.hash` =
  `f0e2b136779160674acf528dc66c52945ac2892744a7064735921752d940faf1`
  (pre-merge `7c45dba1df70fa7fc72729b460ba2a8436f9b73f3d52cb42ebac208eb0d2e863`;
  round 2 `3fe150f31e58f3d7c957f95a40573aecc2816f68598ae8a79e22fda5df545ac6`).
- merged-cairn confirmation: import exit 0 (only the two pre-existing
  Fontconfig warnings), `--lint-sets` OK, web shell runtime gate and
  `check_web_shell.py` OK on the new hash, the 8 touched tests 8/0 and the
  smoke set 25/0 as above. `check:data`, `sync:data`, codex graph, `tsc` and
  tresridge were run before the merge; the merged commits touched no data
  record, TS file or `game/data` file.

Test-lane note: the runner writes its per-test logs to `/tmp/syn_*.log`;
files from other chats in the shared `/tmp` are owned by other users, so a
plain run failed at once with 0/25. The smoke and touched runs above were
done inside `unshare -rm` with a private tmpfs on `/tmp` and a copy of the
Godot 4.7.2 binary and its library directory outside `/tmp`; the results are
from the unchanged runner script.

## 8. Where it still falls short of the references

- **Coverage at MEDIUM is 57% of the control, not equal to it.** 21.4k base
  clumps against 37.8k on the control. Each site is now two clumps (base +
  17-blade lush), so the carpet is denser per clump and the near ground in the
  close-up reads full, but a MEDIUM frame still shows more ground texture
  between tussocks than the control, and far less than the reference meadow
  ("covered by grass nearly everywhere"). Pushing MEDIUM to 37.8k clumps
  would need about 1.3M sites/km2 or 1.75x the current cap, which roughly
  doubles primitives (toward 11-12M at spawn) and derive CPU (about 7 s per
  band).
- **Clumps are still cards.** 17 blade planes with vertex-colour gradients,
  no textures, no alpha cards, one mesh for all distances: up close the
  blades are flat crosses, not the fine straw stalks with drooping plumes of
  the references. Seed plumes are 3-stalk clusters with 8 spikelets; they read
  as plumes at 10-20 m, not at 2 m. No LOD mesh and no distance fade.
- **Flowers are regular rosettes.** Daisy / butter / pink / purple heads are
  8-petal diamond faces around a dome on 0.38-0.70 m stems; they read as
  daisies at 5-20 m and in drifts, but every head has the same petal count and
  the drifts are geometric (~40 m patches from a sine-like roll), not the
  irregular clusters of the reference. Red accents remain a sparse roll
  (about 0.7%), and the older hand-placed `detail_garnish.gd` pink clusters
  still show in the dry and lake frames. In the 20 m frames the pink and
  purple heads are small dots compared with the daisy heads.
- **Far blend is colour only.** Past the stop radius the ground now tints
  toward the meadow palette from grass weight, wetness and tint, and the hill
  crest in `compare-noon` reads green instead of bare. It does not draw
  individual blades, the transition is a 60%-of-radius smoothstep
  (`u_meadow_far = 0.86` at full), and on non-grass splat (the grey gravel
  strip by the lake) it does nothing. A HD/Temporal-less software renderer
  shows the band edge in the lake wide shot where the grass stops and the
  gravel starts.
- **Reeds.** A reed line now stands in a drawn shallow sheet with a soft
  shore edge and sand-floored pond bed (2,101 wading reeds at the lake
  chunk). The reeds are 9 broad blades with pale plumes and stand in water
  0.10-1.00 m deep; the water sheet keeps its 0.35 m clearance, so reeds in
  the 0.10-0.35 m fringe stand on wet ground that the sheet does not cover,
  and the reeds themselves do not bend or ripple the water. The dome / reed
  bed geometry is the existing water-sheet mesh, not a new shoreline mesh.
- **HIGH and LOW frames.** Captured (`tiers.jpg`), but HIGH was installed
  after boot in a MEDIUM-booted world and only the grass tier changed (other
  prop families stayed at MEDIUM density); the engine's tier-driven render
  settings (if any) were not re-applied. LOW's hill settle took 353 frames
  (90 s) waiting for the build queue to drain.
- **In-browser frame.** The cloud browser ran at DPR 2 at 1 fps on SwiftShader,
  so the MEDIUM carpet was only partly derived when the frame was taken, the
  hero model had not streamed (placeholder ball), and the day was forced with
  a JS clock shift. A settled in-browser meadow frame needs a GPU-backed
  browser or a long wait (tens of minutes of wall time at 1 fps).
- **Frame time.** On the software rasteriser the denser carpet costs +35% /
  +43% frame time at spawn / hill and 2.3-2.5x the primitives; HIGH is
  17.9-18.3M primitives and 3.6-3.8 s frames on the same box. All numbers are
  CPU-raster numbers on a shared VM (load 3-6); no GPU measurement exists.
