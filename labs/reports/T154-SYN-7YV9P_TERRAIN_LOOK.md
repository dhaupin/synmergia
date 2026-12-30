# T154-SYN-7YV9P -- world look round 6: cliff read at distance, water edge, grass coverage after receipt

Task key: `T154-SYN-7YV9P`. Branch `feat/T154-SYN-7YV9P` cut from `cairn`
`531eb121` (round-20 / T149, PR #465). This round closes the look shortfalls
round 20 declared: cliff and stone reading as rock at 55-130 m, the wet dark
stone base and foam line at the actual water edge with close frames, the
under-derived grass after a receipt, and frames retaken on the final tree
with the river corridor fade in effect.

`cairn` moved on three times while this branch was in flight: T156, T157,
T158 (`6f1e60d6`); T159 (`9fd066d2`); and T159-SYN-RAMPF mount models
(`0992e745` + `a242780b`); after that, while the PR checks ran, came
`fac97f82` (T159-SYN-RAMPF note), `59efe807` (PR #475, T159-SYN-N168D
experiences round 4) and `932919ac` (PR #474, T151-SYN-16B6T scale round
11). The branch was merged with each, and the web pack was re-exported on
the final merged tree (section 6). The T154 changes themselves are
unchanged by those merges. Only `labs/TASKS.md` conflicted (`59efe807`
merged cleanly); all sections are kept, T151 keeps `2026-12-30t` and the
T154 section is `2026-12-30u`. The last three tips changed no
`game/data`, `src/data` or `web/` file, so the pack below stays valid.

No sky, atmosphere, fog, tonemap or data record was touched; no new binary
texture; `terrain_splat.gdshader` keeps 3 sampler uniforms, `rock_detail`
and `still_water` keep 0; `GRASS_BUDGET_MS` stays 3.0; the spawn apron
anchors keep their heights. All changed shaders are procedural, additive
terms on the existing albedo / normal / roughness paths; no new draw call,
pass or texture is added.

## 1. Cliff and stone read at 55-130 m

`game/data/shaders/terrain_splat.gdshader`, T154 steep-rock block. Before
this round the steep face of the fall massif rendered as a smooth mossy
hillside (`T154-SYN-7YV9P-cliff55-before.jpg`,
`T154-SYN-7YV9P-cliff90-before.jpg`, `T154-SYN-7YV9P-cliff130-before.jpg`):
the vertex-painted rock weight (`rock` / `col_high`) only ever reached a
cool, low-contrast stone albedo, and the T149 strata term was keyed on
painted weights that the steep faces did not carry.

The T154 block is keyed on the real surface slope instead:
`t154_rock = smoothstep(0.10, 0.34, slope) * (1 - snow)`,
`t154_str = t154_rock * smoothstep(0.12, 0.32, slope)`.

- Albedo on steep rock mixes 0.86 toward warm granite
  (`rock.rgb * (1.16, 1.07, 0.93)`).
- Strata: tilted, warped bedding planes on the wall's own height axis
  (`alt * 0.38` cycles per metre, beds +-32 %, a dark undercut seam at
  0.60), mixed to `(0.58, 0.63, 0.74)` / `(1.32, 1.21, 1.02)` at 0.88.
- Joints: meandering vertical cracks at two scales, coarse `t154_c1` 0.62
  with groove `t154_g1` 0.26 and fine `t154_c2` 0.44 that fades out over
  140-340 m so the far face does not alias; both scale with
  `u_cliff_cracks`.
- Ledge/bench read: the bed gradient tilts the shading normal
  (`clamp((lu - ld) * t154_str * 2.2, -0.9, 0.9)`, applied as
  `wn - wup * n * 0.60`), so the sun separates shelf from undercut and the
  bands break up in light as well as in colour.
- The cold high-ground lean (`col_high`) is pulled 0.60 back toward warm
  granite on steep rock so the wall reads stone next to the snow line.

After frames at the same three cameras: `-cliff55-after.jpg` (layered dark
strata on the slope, ribbon and floating crest props), `-cliff90-after.jpg`
and `-cliff130-after.jpg` (the whole stepped face carries readable strata
bands, dark seams and joints; the 130 m frame is the strongest pair with
its before frame). Rock-vs-hillside contrast at 55-130 m is clear in the
viewed frames.

## 2. Water edge

Three shader changes work together:

- `still_water.gdshader`: a solid froth lip on the land contact (depth
  under `lip_w` 0.13-0.22 m, lapping) plus a broken lace band behind it
  (`lace_w` 1.55-2.30 x `u_foam_depth_m`), merged into `foam`, so the
  waterline itself reads white from a low close camera.
- `terrain_splat.gdshader`: a matching sea-edge surf lip and torn lace on
  the terrain (`surf_lip`, `lace_n`, `surf_w`) and the shore wet band
  widened to `max(wet_band, surf_w)`.
- `rock_detail.gdshader`: wet stone base with `u_local_wet_band` 0.46 m,
  `u_wet_darken` 0.62, `u_wet_roughness` 0.28; the stone darkens a further
  22 % right under the foam ring; a broken foam collar sits at the sea
  surface (`abs(above)` 0.015-0.065 m) and at a local water surface
  (`abs(above_w - 0.005)` 0.015-0.060 m), torn by a two-scale noise mask
  (`collar *= smoothstep(0.28, 0.60, rock_fbm(p*3.1 + ...) * 0.62 +
  rock_noise(p*9.0 + ...) * 0.38)`), and lifts roughness and specular.

Close frame `T154-SYN-7YV9P-waterline-before.jpg` / `-after.jpg`: a rounded
boulder at the spawn lake edge, camera 5.6 m out and 1.15 m above the water
surface, HUD hidden. Before: the boulder sits in green water with no line
at its base. After: a torn white foam ring follows the boulder's real water
contact all the way round, the stone right above it is visibly darker, and
the still-water lip is visible where sheet meets shore. The frame is the
spawn-lake edge stone (the rim-lake landing has no edge stones within
reach); the sheet is shallow there, so the water reads green rather than
blue.

Kelp frame `T154-SYN-7YV9P-kelpfall-before.jpg` / `-after.jpg`: rim-lake
clump cluster (639 blades in 2 chunks), camera 0.95 m above the sheet 3.4 m
from a dense clump, looking across it into deeper water. After: front blades
dark teal, rear clumps fading into the murk, white surface ripples; front
blades sit against a pale depth gradient.

## 3. Grass coverage after receipt

### Cause

Round 20 measured 7,590 of 19,296 instances at `dry`. This round reproduced
the stall on the base tree (`531eb121`): `dry` settled after 261,812 ms
with `jobs_left: 1`, 2 chunks, 7,593 blades. There were two causes:

1. **One edge chunk burned its whole attempt budget.** Chunk 16791564
   (cdist 100 m, target 6,399) reached the uniform rejection sampler with
   `accept_sum` 0.00005, so `attempts_cap = target / accept_sum` was about
   63,990,000 draws. That chunk alone held the settle queue for minutes and
   starved the band. The round-20 settle loop then broke as soon as
   `_grass_jobs` was momentarily empty while other in-band chunks had not
   been enqueued yet, so the receipt read one and a half chunks.
2. **Band-edge chunks fit the old edge test but lie outside the carpet
   radius.** `_update_grass_band` enqueues a chunk whose
   `chunk_edge_dist_m` is within `radius + 1` (130 m), but that distance
   is measured to the chunk's circumscribed disc, not to its square cell.
   At the `dry` landing point two in-band chunks (16790540 cd 294.2 m, ed
   47.7 m; 16791563 cd 316.3 m, ed 79.0 m) have no grass-weighted lattice
   node inside the 130 m radius, so T149's target law
   (`target = base_target * grass_sum * inside / total`, and
   `target = 0` when `imp and wsum <= 0`) gives them zero blades. They
   cycle: enqueue, finish with 0 blades, erase, enqueue again.

### Fix

`game/core/world/prop_stream.gd`: when `attempts_est = target / accept_sum`
exceeds `12 x base_target`, the chunk switches to a 12 x 12 lattice CDF
sampler (`_grass_lattice_step`). Cell weight = mean corner weight
`falloff x grass density` with a proposal floor 0.35 on near-water and
mixed nodes; the density lottery divides the cell weight back out
(`dweight < lot * cw`), so the planted density is still falloff x splat
density. Every chunk under the threshold keeps the T144 rejection law
byte-identical, so control spots that did not stall are unchanged
(`spawn` is 65,743 blades before and after, all four sub-counts equal).

### Measured after the fix (final tree)

| shot | control (round 20) | before `531eb121` | after T154 | verdict |
|---|---|---|---|---|
| `spawn` | 65,743 (4 chunks) | 65,743 (4), 13.7 s | 65,743 (4), 13.7 s | match |
| `hill` | 69,728 (4 chunks) | 69,728 (4), 15.9 s | 70,222 (4), 15.2 s | +0.7 % |
| `dry` | 19,296 (3 chunks) | 7,593 (2), 261.8 s, jobs_left 1 | 7,505-7,507 (1), 26-32 s, jobs_left 0 | still short: 39 % of control |
| `lake` | 14,869 / 14,690 (1 chunk) | 14,705 (1), 1.6 s | 19,009-19,411 (1), 7-8 s | over control by 29-32 % |
| `waterline` (spawn lake) | n/a | 14,743 (1) | 19,260-19,309 (1) | |
| `kelpfall` (rim lake) | 639 clumps | 615 clumps (2) | 639 clumps (2) | match |

The stall is gone: the pathological chunk now derives in a 26-32 s settle
(15 frames, 28-31 drain calls) instead of 260 s, and `jobs_left` is 0.
`spawn`, `hill` and the rim-lake kelp stand match the control. **`dry` does
not match the control** (7,505 blades in 1 chunk against 19,296 in 3): the
landed dry spot's 130 m disc only touches grass-weighted lattice nodes in
one chunk, and the two outer in-band chunks derive zero blades under the
T149 target law as measured above. `lake` runs 29-32 % above the control
because its chunk now finishes through the importance path. Both are
listed in section 7; no splat or target law was changed to force a number.

## 4. Frames

All after frames are 1280x720 PNG rendered by Godot 4.7.2 Forward+ with
the llvmpipe software Vulkan ICD under Xvfb, captured from the final tree
with the HUD hidden; before frames come from a worktree at `531eb121`, same
capture script and shot list. JPGs sit in `labs/reports/`. "Viewed" says
whether this agent opened the image file and looked at it.

| frame | what it shows | viewed |
|---|---|---|
| `T154-SYN-7YV9P-cliff55-before.jpg` | smooth mossy hillside, ribbon blade, HUD bar | yes |
| `T154-SYN-7YV9P-cliff55-after.jpg` | layered dark strata on the slope, ribbon, crest props, HUD hidden | yes |
| `T154-SYN-7YV9P-cliff90-before.jpg` | same slope, smoother, HUD bar | yes |
| `T154-SYN-7YV9P-cliff90-after.jpg` | strata bands and joints across the face, HUD hidden | yes |
| `T154-SYN-7YV9P-cliff130-before.jpg` | smooth slope with a boulder lower left, HUD bar | yes |
| `T154-SYN-7YV9P-cliff130-after.jpg` | whole stepped face with strata bands, seams and joints, HUD hidden | yes |
| `T154-SYN-7YV9P-fallwall-after.jpg` | valley-head frame: banded fall wall with the ribbon at the crest, skyline props, HUD hidden | yes |
| `T154-SYN-7YV9P-valley-before.jpg` | T149 fall-crest camera: fog-washed slope, bush blobs, no river visible | yes |
| `T154-SYN-7YV9P-valley-after.jpg` | same camera on the final tree: fog-washed slope, ribbon tip, no river visible | yes |
| `T154-SYN-7YV9P-waterline-before.jpg` | boulder at the spawn lake edge, no foam line, HUD bar | yes |
| `T154-SYN-7YV9P-waterline-after.jpg` | boulder at the spawn lake edge, torn white foam ring at the base, dark wet stone, HUD hidden | yes |
| `T154-SYN-7YV9P-kelpfall-before.jpg` | underwater kelp clumps, HUD bar | yes |
| `T154-SYN-7YV9P-kelpfall-after.jpg` | front kelp clumps fading into deep water, surface ripples, HUD hidden | yes |
| `T154-SYN-7YV9P-spawn-before.jpg` | spawn meadow, stones, NPCs, HUD bar | yes |
| `T154-SYN-7YV9P-spawn-after.jpg` | same meadow, dense carpet, flowers, HUD hidden | yes |
| `T154-SYN-7YV9P-hill-before.jpg` | grass slope and flowers, HUD bar | not viewed |
| `T154-SYN-7YV9P-hill-after.jpg` | dense grass slope, red and cream flowers, HUD hidden | yes |
| `T154-SYN-7YV9P-lake-before.jpg` | dark green plain with flower props, HUD bar | yes |
| `T154-SYN-7YV9P-lake-after.jpg` | same plain, flower clumps, HUD hidden | yes |
| `T154-SYN-7YV9P-dry-before.jpg` | dry dirt slope with sparse tufts near the crest, HUD bar | yes |
| `T154-SYN-7YV9P-dry-after.jpg` | dry slope with three dark strata seams, sparse tufts, HUD hidden | yes |

Notes on the valley frame: the T149 fall-crest camera (`_do_valley`) is
fog-washed and shows no river in either tree, so the required "valley frame
with the river corridor fade active" is delivered but weak (the fade code
is in the final tree; the frame does not show the corridor). A second try
from the corridor floor looking down-valley toward the sea rendered with
coarse clip-ring slabs across the sky and was discarded. The fall-wall
frame is the extra valley-head view on the final tree.

## 5. Perf receipt against `531eb121`

Lavapipe software Vulkan (llvmpipe), 1280x720 window (the receipt's `res`
field reads the 1920x1080 window size), MEDIUM tier, shared 4-core VM. No
GPU was used; no GPU number is claimed. `wall` is the probe's frame wall
time in ms taken from one idle frame after the settle. Before = worktree
at `531eb121`, after = this tree, same script and shot list back to back.
Shared-VM wall-clock noise is large: re-runs of the same after shots read
cliff55 1,153 / 1,436 / 2,004 ms, cliff90 1,039 / 1,141 / 1,515 ms, dry
1,516 / 1,642 / 2,353 ms, spawn 2,783 / 3,074 ms. Primitives and draw
calls are stable.

| shot | wall before | wall after | draws before | draws after | prims before | prims after | MB before | MB after |
|---|---|---|---|---|---|---|---|---|
| spawn | 3,167.95 | 2,782.83 | 1,117 | 1,081 | 9,740,706 | 9,806,694 | 132.11 | 146.42 |
| hill | 3,486.76 | 2,676.16 | 811 | 652 | 10,341,565 | 10,390,965 | 135.28 | 149.89 |
| dry | 1,492.48 | 1,515.90 | 474 | 289 | 4,511,989 | 4,295,583 | 131.07 | 145.35 |
| lake | 1,594.45 | 1,166.62 | 873 | 764 | 2,367,860 | 2,675,264 | 130.99 | 145.89 |
| cliff55 | 1,395.78 | 1,435.83 | 199 | 142 | 2,717,175 | 2,709,635 | 129.54 | 144.11 |
| cliff90 | 1,234.85 | 1,039.43 | 177 | 141 | 2,370,077 | 2,398,893 | 129.54 | 144.16 |
| cliff130 | 1,175.42 | 1,102.07 | 234 | 137 | 2,039,795 | 2,026,647 | 129.48 | 144.10 |
| valley | 1,173.98 | 1,278.71 | 254 | 173 | 3,215,979 | 3,205,371 | 129.48 | 144.10 |
| waterline | 1,420.51 | 1,379.92 | 863 | 705 | 2,516,396 | 2,799,616 | 131.07 | 145.95 |
| kelpfall | 919.97 | 1,007.79 | 83 | 78 | 415,717 | 415,657 | 128.96 | 143.59 |

Reading: cliff primitives are flat to +1.2 % (the T154 block is purely a
shader term), spawn / hill are +0.5-0.7 %, lake +13 % and waterline +11 %
(more near-water blades / reeds on the importance path), kelpfall flat.
Draw calls are equal or lower in every shot. Wall time is mixed and inside
the noise band; no regression is claimed or measured. `video_mem_mb` reads
129-135 MB before and 143-150 MB after (+10-13 MB on every shot, static);
the changed shaders bind no new texture, and the source of the difference
was not isolated (no claim about its cause).

## 6. Tests, WebGL2, data and gates

All run on the final working tree (Godot 4.7.2 headless, 2026-12-30):

- Focused tests: `test_terrain_splat_skin` 135 checks ALL GREEN;
  `test_meadow_rocks_t146` 28 passed / 0 failed; `test_grass_carpet_t143`
  61 / 0; `test_grass_carpet_settles` ALL PASS (0 fails);
  `test_meadow_depth_t144` 48 / 0; `test_terrain_shape_t149` pass 34 /
  fail 0.
- Import (`godot --headless --path game --import`): exit 0, 0 ERROR lines.
- Smoke set (`scripts/godot_test_runner.sh -j 2 --set smoke`): **25 passed,
  0 failed**. `scripts/test_select.sh --explain` on the changed files
  selects smoke, world, data, economy; the three wider sets were not run
  locally and are left to the PR checks.
- `--lint-sets`: OK (836 names declared, 889 runnable tests on disk, 53
  pinned `[untriaged]` on the T154-only tree; 838 names, 893 runnable, 55
  pinned on the merged tree).
- Merged tree (`cairn` `6f1e60d6`, T156-T158): import 0 errors, smoke 25/0,
  `test_terrain_splat_skin` 135 ALL GREEN, `test_terrain_shape_t149` 34/0,
  `check:data` OK (mirror current, leaf manifest 104/104, reader
  reachability OK), `test:codex-graph` 17/0, `verify:codex` 19/0, tresridge
  lint 58 families / 1522 records / 4591 edges 0/0, graph `--against`
  0/0/0 + 1 not inferable, `tsc --noEmit` exit 0, docs links OK (423 files),
  task keys ok (114 rows, max T158).
- WebGL2 safety: `terrain_splat.gdshader` 3 sampler uniforms, unchanged;
  `rock_detail.gdshader` 0; `still_water.gdshader` 0. No GLSL ES 3.0
  feature outside the existing shader style was added.
- No new leaf in `leaf_manifest.json`, no data record changed.
  `npm run check:data`: OK (web mirror current, 58 categories; leaf
  manifest 104/104). `npm run sync:data`: no data change (the only diff was
  the `lastSyncedAt` timestamp in `src/data/godot_data.json`, reverted).
  `npm run test:codex-graph`: pass 15, fail 0. `npm run verify:codex`:
  18 passed, 0 failed. `npx tsc --noEmit`: exit 0.
- `scripts/task_ids.py check`: task keys ok (114 rows, max T155).
  `scripts/check_docs_links.py`: OK (415 files).
- tresridge 1.2.0: `lint game/data`: 58 families, 1507 records, 4096 edges,
  0 violations, 0 warnings; `graph game/data --against
  game/data/relations.json`: 0 added, 0 removed, 0 changed, 1 not
  inferable (`achievements.required_achievements`, pre-existing).
- `node scripts/test_web_shell_runtime.mjs`: OK (7 page files, 1 config
  asset, 14 listed, 2 R2-served); `python3 scripts/check_web_shell.py`: OK
  (12 tracked shell files, 2 R2-served files absent). `git diff --check`:
  clean; the changed docs, changelog fragment and shaders are ASCII-only.
- Web export (`sh scripts/pack_web.sh`, which runs `--headless
  --export-pack Web`): exit 0. On the T154-only tree `web/game.pck` was
  36,570,040 bytes, sha256
  `5a7bbe73a671fe5e88d36c10dac72d8a553bf79ee8031c315ae1e6426b72b772`; on the merged tree (after the cairn
  merge with T156-T158 data) it was re-exported: **36,635,508 bytes**
  (35 MiB), sha256
  `73d0c3aa253d53b1b36bddce512c5afa456b838df09384a57c8fe25784a70882`,
  written to `web/game.pck.hash` (tracked file). After the second merge
  (T159, `9fd066d2`) it was re-exported again: **36,743,844 bytes**, sha256
  `9e0e588872a8a0a9e7349c93045a689d0b0827818f6cab2e55652c0c0c13ea75`
  (`web/game.pck.hash`). Round 20 was 36,488,176 bytes (`0212ac99...a5c4`):
  +255,668 bytes (+0.70 %); on the `a242780b` merged tree it is
  37,051,168 bytes (see the last bullet).
- Final merged tree (with T159, `9fd066d2`): import 0 errors, smoke 25/0,
  `test_terrain_splat_skin` 135 ALL GREEN, `check:data` OK (60 categories,
  leaf manifest 104/104, reader reachability OK), `test:codex-graph` 17/0,
  `verify:codex` 19/0, tresridge lint 60 families / 1559 records / 5131
  edges 0/0, graph `--against` 0/0/0 + 1 not inferable, `tsc --noEmit` exit
  0, docs links OK (425 files), task keys ok (114 rows, max T159),
  `--lint-sets` OK.
- Final merged tree (with T159-SYN-RAMPF, `a242780b`): web pack re-exported
  again, `web/game.pck` **37,051,168 bytes**, sha256
  `14203fa52de68f00a566742ebfec08d885b5215902b5a6f51e6c1b60245df971`
  (`web/game.pck.hash`) (+307,324 bytes against the T159 tree, from the
  eleven mount GLBs). Gates: import 0 errors, smoke 25/0,
  `test_terrain_splat_skin` 135 ALL GREEN, `check:data` OK (60 categories,
  leaf manifest 104/104, reader reachability OK), `tsc --noEmit` exit 0,
  docs links OK (427 files), task keys ok (114 rows, max T159),
  `--lint-sets` OK, `git diff --check` clean.
- Three local gates were red on `cairn` `a242780b` itself and were
  inherited by this merge; they were not caused by T154 (which touches no
  data record, no relation and no graph pin): `test:codex-graph` (pinned
  totals 1559 records / 5213 edges against 1570 / 5224 actual; `pathEdges`
  pin 3 against 4), `verify:codex` (`path edges are embedded for
  model_path references`: 3 against 4) and tresridge `graph --against`
  (0 added, 1 removed, 0 changed, 1 not inferable: `gates.key_mounts ->
  "mounts"` is no longer resolved because the new
  `game/data/models/mounts/` model records share the `mounts` family
  directory name). All three come from the eleven mount records and the
  fourth path edge added in `0992e745` (T159-SYN-RAMPF), which left those
  receipts un-repinned; the T154-only tree and the `9fd066d2` merged tree
  both passed these gates.
- Repinned on this branch in a follow-up commit so `npm run build` (the
  Cloudflare Pages build) and the npm gates run again: `scripts/verify_codex.mjs`
  path-edge count 3 -> 4; `scripts/test_codex_graph.mjs` totals 1559 ->
  1570 records, 5213 -> 5224 edges, `pathEdges` 3 -> 4 with the props or
  mounts model pattern, family edge-table hash `d4084775...` ->
  `d4f1a5380f7a9e26fa9a7089e21b04ef7d2349dd2678f9e51b88309d5351292a`.
  `verify:codex` 19/0, `test:codex-graph` 17/0. `tresridge graph
  --against` still reports 1 removed (`gates.key_mounts -> "mounts"`) from
  the `game/data/models/mounts/` directory-name collision; that one is
  left to the T159-SYN-RAMPF lane.

## 7. Where it still falls short

1. **Dry grass coverage is still under the control** (7,505 against
   19,296). The stall is fixed; the remaining gap is that two in-band
   edge chunks have no grass-weighted lattice node inside the 130 m radius
   and derive zero blades under the T149 target law, and the band's edge
   test still enqueues them (a zero-blade job that cycles every band pass).
   A follow-up should tighten the band edge test to the real cell and
   decide whether edge chunks get the full-chunk target on the lattice
   path.
2. **Lake grass is over the control by 29-32 %** (19,009-19,411 against
   14,869). The importance path plants more blades than the uniform
   sampler reached on that chunk. If the control is the target, the lattice
   draw needs the same realised density as the rejection law.
3. **The T149 valley camera is a poor frame.** It is fog-washed and shows
   no river corridor in either tree; the required valley frame is shipped
   but does not prove the corridor fade visually. The fall-wall frame is
   the honest rock-and-ribbon anchor on the final tree.
4. **Cliff faces carry LOD terraces.** The strata read, but the silhouette
   is stepped by the clipmap mesh; floating crest props (rocks and bushes
   that sit beyond the fine ring) appear on the skyline in the 55/90/130 m
   and fall-wall frames. Frames were taken with the camera lifted 16 m
   above the coarse chord to stay out of the mesh.
5. **Waterline frame limits.** Shallow green sheet at the spawn lake edge,
   a pale clipmap cut in the far hills, and no shore foam line in frame
   (only the boulder contact). Rim-lake edge stones do not exist at that
   landing spot.
6. **Kelp frame is dim.** The after frame is tealer and lower-contrast
   than the before frame; the clumps read, the falloff gradient is weak.
7. **Reference gap (RE-WILD).** The references show layered alpine rock
   with eroding gullies and lit ledges, multi-scale wet boulder bases with
   white surf lines and clear shallow-water weed beds with refracted sun
   rays. This round gets strata bands, joints, a torn foam collar and
   depth-faded kelp procedurally; it does not get the geometric ledge
   relief, the surf animation or the caustics/refraction of the references.
8. **Texture vs shader trick.** A tiling normal + height "cliff" texture
   with a triplanar projection would beat this shader for fine rock grain
   and micro-relief, because one procedural normal term cannot carry the
   irregular fracture detail of real stone without many octaves of noise.
   It was not added: the round stayed procedural and texture-free, and the
   strata/joint read at 55-130 m comes from band structure, not from grain.
   If a follow-up adds a texture, a triplanar cliff normal + roughness
   (one sampler) is the one to add; keep the slope-keyed bands as the
   macro read underneath it.
