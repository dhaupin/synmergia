# T160-SYN-GSW58 -- terrain round 22: grass density receipt, video memory split, kelp-bed look

Task key: `T160-SYN-GSW58`. Branch `feat/T160-SYN-GSW58` cut from `cairn`
`9c71367f` (T154-SYN-7YV9P, PR #473). Changed code: `game/core/world/prop_stream.gd`,
`prop_layer.gd`, `grass_carpet.gd`, `prop_builders.gd`,
`game/data/shaders/still_water.gdshader`, `game/tests/test_grass_receipt_t160.gd`,
`scripts/testsets.conf`, this report, a changelog fragment and `labs/TASKS.md`.
No data record, no relation, no `gates.key_mounts -> "mounts"` change, no new
sampler, no new uniform, no new texture file. All numbers below are from the
Godot 4.7.2 wrapper on llvmpipe (Vulkan, 1280x720, 4-core shared VM); no fps
claim is made.

## 1. Grass density law and sampler (the round's first requirement)

### 1.1 Root cause

Round 20/21's control tree (`477e3ec6`) used the T144 rejection law in
`_grass_advance`: a lattice cell is accepted with `fw < lot`, then a blade
inside it with `fw * dweight < lot`. T154's shared-lottery change altered
that law to `min(fw, d / cw)` and moved the importance path onto a
re-estimated `target / accept_sum` proposal count. Measured on the landed
receipt spots that alone moved the lake spot from 14,869 (control) to
19,180-19,411 (+23-29 %) because the importance path planted its own
re-estimate instead of the count the control law realises, and two dry
in-band edge chunks with no grass-weighted lattice node in radius were
enqueued every band pass (a zero-blade job that cycled).

Isolation (headless probe, landed dirs, day salt pinned to 0):

| tree | spawn | hill | dry | lake | kelpfall |
|---|---|---|---|---|---|
| `477e3ec6` (round-20/21 control tree) | 66,206 | 68,599 | 19,521 | 14,300 | 794 |
| `9c71367f` (T154 tree, before this round) | 66,206 | 68,599 | 7,620 | 14,132 | 614 |

Spawn and hill were byte-identical between the two trees at salt 0; lake
was +23 % on the T154 law; dry had lost its grass to T149's ground paint
(see 1.3); kelpfall (importance path) was 614 against the control tree's
794 at salt 0 (the capture control 639/614 band absorbs the day salt and
the landing direction).

### 1.2 Fix

`prop_stream.gd`:

- Restored the control law in `_grass_advance`: `if not lat_imp and cw < lot: continue`,
  `elif cw * dweight < lot: continue` (uniform path byte-identical to the
  control tree).
- Importance path: proposals are drawn from the CDF proportional to
  `fw * ak` (`GrassCarpet.lattice_ak`: density_w on low-water nodes, full
  weight on kelp nodes, `PROPOSAL_FLOOR = 0.35` on near-water and mixed
  nodes, 0 on refused nodes); each proposal is reweighted by
  `dweight < lot * ak` against the bilinear `lattice_ak` field, so the
  planted density is still `falloff x splat density` (kelp `x 0.5` as in
  the control budget weight `wk`). `attempts_cap = clamp(round(target * wbar / accept_sum), target, target * 12)`
  (`target * 12` when `accept_sum == 0`) and the loop stops at `target`.
- Chunk lattice read once per chunk and cached in `prop_layer._grass_lat_cache`
  (`{dirs, buf, near, mixed, wk, ak}`), cleared in `configure` and
  `_unload_chunk`; the job key carries `lat_ak` so a cache entry is never
  reused across proposal fields.
- `_grass_band_has_node`: a chunk whose cached lattice has no node with
  proposal weight > 0 inside the radius is not enqueued again. An uncached
  chunk is enqueued once; the job's lattice pass decides, and a chunk with
  `wsum <= 0` sizes `target = 0` and finishes at once (`jobs_left 0`,
  `unenq 0`), then stays skipped on every later band pass.

`grass_carpet.gd`: `PROPOSAL_FLOOR`, `lattice_grass_nodes`, `lattice_ak`.

### 1.3 The dry spot: stale control, declared

The round-20 `dry` control (19,296 instances in 3 chunks) was measured on
pre-T149 ground. T149's outcrop paint (`f_out` in `TerrainGen.splat_skin_from`,
`smoothstep(22, 70, alt_h) * 0.85`) turned the dry anchor into bare rock:
an exact-read 40x40 grid over its 130 m disc passes the grass gate on 3 % of
sites (mean splat grass weight 0.17, mean density_w 0.018) against 100 %
(weight 0.52, density_w 0.77) on the round-20 tree, and
`test_terrain_shape_t149` pins `rock_top > 0.5` at `OUTCROP_OFF` (steep 0)
so the paint cannot be changed without breaking a test. On today's ground
the control law itself places 7,620 blades (one chunk, `GrassGold` 6,399 +
seeds 890 + blooms 307 + red 24; the two edge chunks derive 0). This round
does not fudge the numbers: the receipt test pins the dry spot to today's
ground-truth count 7,620 (+/-10 %) and prints the stale 19,296 control next
to it; the four live spots pin the round-20 capture controls.

### 1.4 Grass table, before and after

Capture receipts (`_t160_capture.gd`, landed dirs, 1280x720, settled, HUD
hidden); "before" = `9c71367f` as merged, "after" = this tree. Control =
round-20 capture receipt (T154 report grass table). The receipt column is
the build-failing headless receipt test (`_decor_salt = 0`).

| spot | control | before (T154) | after (capture) | after vs control | receipt (salt 0) | receipt vs control |
|---|---|---|---|---|---|---|
| spawn | 65,743 | 65,743 | 67,352 | +2.4 % | 66,206 | +0.7 % |
| hill | 69,728 | 70,222 | 70,351 | +0.9 % | 68,599 | -1.6 % |
| dry | 19,296 (stale) | 7,511 | 7,514 | ground pin 7,620: -1.4 % vs pin, -61 % vs stale control | 7,620 | ground pin |
| lake | 14,869 | 19,180 (+29.0 %) | 14,014 | -5.8 % | 14,132 | -5.0 % |
| kelpfall | 639 | 639 | 616 | -3.6 % | 614 | -3.9 % |

Layer split after (capture): spawn `Grass` 32,118, `GrassLush` 32,118,
`GrassSeeds` 1,826, `GrassBlooms` 1,099, `GrassRed` 191, 4 chunks; hill
`Grass` 33,615, `GrassLush` 33,615, seeds 1,836, blooms 1,133, red 152,
4 chunks; dry `GrassGold` 6,327, seeds 882, blooms 277, red 28, 1 chunk;
lake `GrassReeds` 4,055, `GrassRipples` 3,569, `Grass`/`GrassLush` 2,529,
seeds 1,236, blooms 94, red 17, `GrassKelp` 21, 1 chunk; kelpfall
`GrassKelp` 616, 2 chunks. Settle: spawn 14.9 s (43 drains), hill 16.6 s,
dry 29.5 s (12 drains, 1 chunk, `jobs_left 0`), lake 9.8 s, kelpfall 5.2 s
(before: dry 35.1 s, 31 drains).

### 1.5 Receipt test

`game/tests/test_grass_receipt_t160.gd` (in `[world]`): `QualityTier.MEDIUM`
with grass 0.7, real `TerrainProvider`, `ProbeLayer extends PropLayer`
capturing `_build_grass_batch`, all `chunks_in_radius` chunks registered in
`_built`/`_chunk_nodes`, `_decor_salt = 0`, then the real
`_update_grass_band` + `_grass_advance` drain, two more band passes. 21
checks, 0 failures:

- R1 per spot: total inside +/-10 % of the round-20 control (spawn
  59,168..72,318; hill 62,755..76,701; lake 13,382..16,356; kelpfall
  575..703); dry inside +/-10 % of the ground pin 7,620 (6,858..8,382).
- R2: every chunk that receives a carpet has a grass-weighted lattice node
  inside the 130 m radius (`chunks == with_grass`, 0 cache misses).
- R3: a chunk with no grass-weighted node derives zero blades, gets no
  child, is not re-enqueued by passes 2 and 3 (dry: 2 such chunks, both
  with a single zero-target job), and no job is left alive.
- R4: every importance chunk reaches its target (dry: 1 imp chunk,
  placed == target 6,399).

## 2. Kelpfall biome look pass (RE-WILD reference declaration)

`rewild_refs/` is absent in this checkout. The reference used is the written
T146/T154 notes: "multi-scale wet boulder bases with white surf lines and
clear shallow-water weed beds with refracted sun rays"; T154 section 7 gap 6
("kelp frame is dim, tealer and lower contrast than the before frame; the
clumps read, the falloff gradient is weak") is the gap this pass addresses.
No reference image was viewed; no claim is made about matching one.

Changes (procedural, zero new samplers/uniforms/textures):

- `prop_builders.gd` `_shared_kelp_mesh`: dark root kept (0.035, 0.085,
  0.045), mid 0.10/0.24/0.10 -> 0.15/0.34/0.13, tips 0.20-0.34 ->
  0.32-0.55 R, 0.42-0.52 -> 0.58-0.74 G (sunlit weed-bed green).
- `prop_builders.gd` `_meadow_kelp_material`: tint cool blue-green (0.62,
  0.86, 0.84) -> lit green (0.74, 0.94, 0.72).
- `prop_builders.gd` `_kelp_tone_color`: per-clump paint a (0.26, 0.46,
  0.30) -> (0.34, 0.56, 0.32), b (0.44, 0.62, 0.40) -> (0.60, 0.78, 0.46).
- `still_water.gdshader` back face: `bed_col = mix(u_shaft_color * 0.62,
  deep_col, smoothstep(1.0, 2.6, depth))`, mixed into the underwater albedo
  at 1.20 gain, so the sheet is lightest over the 1.0-1.3 m weed bed and
  falls to the deep blue-green by 2.6 m. Front-face water (lake, spawn
  lake, waterline) does not enter the `!FRONT_FACING` branch and is
  unchanged.

Frames (both viewed, 1280x720, same capture script, HUD hidden):

- `T160-SYN-GSW58-kelpfall-before.jpg` (tree `9c71367f` + sampler fix,
  616 `GrassKelp` blades, 2 chunks): clumps read as dim teal-green
  silhouettes against a murky teal under-sheet; the shaft is one soft blob.
- `T160-SYN-GSW58-kelpfall-after.jpg` (this tree, 608 blades, 2 chunks):
  clumps read green with a dark root to lit tip gradient and separate from
  the sheet; the near-field under-sheet is lighter and falls toward the
  deep end. Still procedural: no caustics, no refraction, no weed texture;
  the far under-sheet stays murky teal. The landed camera differs by a few
  degrees between boots (harness settles the player), so the two frames are
  not pixel-aligned.

## 3. video_mem_mb: where the +10-13 MB came from

### 3.1 Method

Added a temporary probe (not committed) that prints, at pre-boot,
post-boot (world built, before settle) and in the receipt:
`Performance.RENDER_VIDEO_MEM_USED`, `RENDER_TEXTURE_MEM_USED`,
`RENDER_BUFFER_MEM_USED` and `RenderingDevice.get_memory_usage(MEMORY_TEXTURES |
MEMORY_BUFFERS | MEMORY_TOTAL)`. The three counters agree (RD tex ==
Performance tex; RD total == video_mem). "RD-other" below is
`video_mem - tex - buf`. All runs: spawn shot, 1280x720, llvmpipe. Values
repeat to +/-0.1 MB on the same tree.

### 3.2 Findings

1. **The T154 "before" column was an incomplete import.** The base worktree
   at `531eb121` that T154 measured (129-135 MB) had a `.godot` cache without
   the GLB scene imports: its capture log carries 25 `ERROR: No loader
   found for resource: res://data/models/.../*.glb` lines (player, NPC and
   enemy models), 4,161 post-boot nodes against 4,433 on a clean import of
   the same commit, and no player/NPC/enemy meshes. Re-importing `531eb121`
   cleanly (`rm -rf .godot; godot --headless --import`) gives **146.48 MB,
   tex 88.61, buf 42.53, RD-other 15.34** - identical to the round-20/21
   control tree `477e3ec6` (146.48 / 88.61 / 42.53 / 15.34) to the
   hundredth. The 14.1 MB difference between the broken and the clean
   `531eb121` run is the missing model scenes: tex 8.31, buf 4.78, other
   1.01. **There is no T154 +10-13 MB rise.**
2. **T154's own diff is not the cause.** A worktree at `9c71367f` with
   T154's three shaders reverted to `531eb121` reads 154.41 / 89.86 /
   42.71 / 21.84 - identical to this tree. The shaders bind no new
   texture and add nothing to video memory.
3. **What the clean ladder looks like** (spawn receipt; boot = post-boot
   checkpoint before the grass settle):

   | tree | video | tex | buf | RD-other | boot video | post-boot nodes |
   |---|---|---|---|---|---|---|
   | `477e3ec6` round-20/21 control | 146.48 | 88.61 | 42.53 | 15.34 | - | 4,666 |
   | `531eb121` T149, broken `.godot` | 132.18 | 80.30 | 37.55 | 14.33 | 128.27 | 4,161 |
   | `531eb121` T149, clean re-import | 146.48 | 88.61 | 42.53 | 15.34 | 142.37 | 4,433 |
   | `b7c3e9e0` T156 | - | - | - | - | 142.29 (88.61/38.34/15.34) | 4,441 |
   | `6f1e60d6` T158 | 147.48 | 89.61 | 42.53 | 15.34 | 143.42 | 4,464 |
   | `9fd066d2` T159 round 24 | 154.41 | 89.86 | 42.71 | 21.84 | 150.23 | 4,584 |
   | `9c71367f` T154 + this round's sampler | 154.41 | 89.86 | 42.71 | 21.84 | 150.24 | 4,604 |
   | `9c71367f`, T154 shaders reverted | 154.41 | 89.86 | 42.71 | 21.84 | - | - |
   | this tree, readable-prop `_add_label` skipped (scratch) | 147.54 | 89.61 | 42.59 | 15.34 | 143.48 | 4,591 |
   | this tree, readable-prop `_build_visuals` skipped (scratch) | - | 89.61 | 38.47 | 15.34 | 143.42 | 4,513 |

   The whole +7.93 MB against round 20 arrives at world boot (not in the
   grass settle), in two steps:
   - **T158 `fbaf0237` (quest icons / giver badge): tex +1.00 MB**
     (88.61 -> 89.61), nothing else.
   - **T159-SYN-T12QY `121c37b0` (hub notice boards and readable lore):
     RD-other +6.50 MB (15.34 -> 21.84) and tex +0.25 MB.**
4. **Naming the T159-T12QY step.** Skipping the readable-prop visuals in a
   scratch worktree removes the whole step (video 150.24 -> 143.42 at boot,
   post-boot nodes 4,604 -> 4,513); skipping only `_add_label` removes
   almost all of it (143.48, `Label3D hidden: 31` against 51 with the
   labels, RD-other back to 15.34, tex back to 89.61), so the 20 new
   `Label3D` title labels that `game/entities/readable_prop.gd` creates on
   the 11 notice boards and the lore plinths (`font_size 28`, `outline 8`,
   billboard) carry the 6.50 MB, not the `BoxMesh` boards and not the
   materials. The 6.50 MB is inside `RenderingDevice.get_memory_usage(MEMORY_TOTAL)`
   but not in its texture or buffer counters; `get_driver_and_device_memory_report()`
   returns zeros on this build (it needs `--extra-gpu-memory-tracking` on
   a debug build), so the exact resource behind the 6.5 MB (font-atlas
   allocation rounding inside the RD allocator is the likely one) is not
   named here.
   `game/entities/readable_prop.gd` is T159-SYN-T12QY's file, outside this
   lane's scope, so it is **explained, not reduced**. The reduction for its
   owner: drop the billboard `Label3D` titles or share one material/atlas
   across boards, which returns video_mem to 147.5 MB at spawn.

Conclusion: against round 20 the tree is +7.93 MB (146.48 -> 154.41); of
that +1.00 MB is T158's boot texture and +6.76 MB is the 20 T159-T12QY
readable `Label3D` titles (+0.25 tex, +6.50 RD-other). Nothing in T154 or
in this round's grass/kelp code raises video memory (the grass settle adds
4.17 MB of buffers on this tree against 3.91 MB on `531eb121`, the blades).

## 4. Perf receipt (same harness, before = `9c71367f`, after = this tree)

| shot | draws before | draws after | prims before | prims after | video MB before | video MB after | wall ms before | wall ms after |
|---|---|---|---|---|---|---|---|---|
| spawn | 1,194 | 1,067 | 9,807,936 | 9,275,288 | 154.35 | 154.41 | 3,006 | 2,786 |
| hill | 708 | 665 | 10,391,443 | 8,459,815 | 157.57 | 157.59 | 3,249 | 2,806 |
| dry | 338 | 367 | 4,481,865 | 4,749,821 | 153.46 | 153.48 | 1,823 | 1,682 |
| lake | 785 | 677 | 2,658,234 | 2,328,116 | 153.58 | 153.30 | 1,802 | 1,681 |
| kelpfall | 58 | 59 | 415,323 | 416,583 | 151.23 | 151.26 | 1,319 | 1,591 |

Lake primitives fall 12.4 % (blades 19,180 -> 14,014), dry rises 6.0 %
(7,511 -> 7,514 on the same ground, different species mix after the law
restore), spawn falls 5.4 % (fewer draws from chunk/layer folding at the
new counts), hill falls 18.6 % at the same blade count. Wall time is
single-run and inside the +/-40 % noise band of this shared VM; no fps
claim.

## 5. Tests and gates

Focused tests on this tree (Godot 4.7.2 headless, 2026-12-31):

- `test_grass_receipt_t160`: 21 passed, 0 failed.
- `test_grass_carpet_t143`: 61 / 0; `test_grass_carpet_settles`: pass;
  `test_meadow_depth_t144`: 48 / 0; `test_meadow_rocks_t146`: 28 / 0.
- Import (`--headless --path game --import`): rc 0, 0 ERROR lines.
- `scripts/godot_test_runner.sh --lint-sets`: OK (843 names declared, 900
  runnable tests on disk, 57 pinned `[untriaged]`).
- Merged tree (`cairn` `06f5e42d`, 2026-12-31): import rc 0 / 0 ERROR;
  `--lint-sets` OK (851 names, 910 runnable, 59 pinned); smoke set **26
  passed, 0 failed** (145 s, private `/tmp`; a shared `/tmp` owned by
  another lane fails the runner's log writes with Permission denied, which
  is not a test failure); `check:data` OK (mirror current, 61 categories,
  leaf manifest 103/103, reader reachability OK); `sync:data` only
  `lastSyncedAt`, reverted; `test:codex-graph` 17/0; `verify:codex` 19/0;
  tresridge lint 61 families / 1600 records / 5667 edges, 0/0; tresridge
  `graph --against` 0 added, 0 removed, 2 changed, 1 not inferable
  (`factions.rival_faction_id` and `reputation_sources.item_id` changed
  against `relations.json`, plus the pre-existing
  `achievements.required_achievements`; inherited from `cairn` `06f5e42d`,
  this tree's `game/data` equals cairn's; the earlier
  `gates.key_mounts -> "mounts"` removed edge is gone with T160-SYN-DBX68);
  `tsc --noEmit` exit 0; docs links OK (444 tracked md files); task keys ok (116 rows,
  max T162); `git diff --check` clean. Web pack re-exported from the merged
  tree: **37,174,964 bytes**, sha256
  `8d1144f4a2d186cf90e4c9ece5b6764167e705eb4bddd238f715ae3a1e7be021`
  (`web/game.pck.hash`; pre-merge tree 37,054,416 bytes,
  `0c050f85...b8f8`). Merge: `cairn` `06f5e42d` into
  `feat/T160-SYN-GSW58`; only `labs/TASKS.md` conflicted, incoming sections
  keep their suffixes and this section is `2026-12-30y`.
- PR #486 head run 1 (`f5fafb88`): 15 of 16 checks green, `godot (g7)` red
  on `test_room_party_clear` (g7: 104 passed, 1 failed). That test is a
  room/netcode test this round does not touch; it passes locally 2/2
  (7 passed, 0 failed each, headless, private `/tmp`). The next head's run
  is the re-run.

## 6. Where it still falls short

1. **Dry grass is 7,620 of the 19,296 control** because T149's outcrop
   paint turned the dry anchor into bare rock (section 1.3). The receipt
   pins today's count; if the dry ground paint is revisited the dry leg
   needs a new pin from an exact-read grid.
2. **Import hygiene is part of the measurement.** A worktree whose `.godot`
   cache lacks the GLB scene imports reads ~14 MB low on `video_mem_mb` and
   draws no player/NPC/enemy meshes; the T154 perf table's "before" column
   was measured that way. Future perf receipts should print the
   `No loader found` count next to the counters.
3. **The 6.50 MB RD-other step is named by trigger, not by resource.** The
   RD per-object report is zero on this build; with a debug build and
   `--extra-gpu-memory-tracking` it could be pinned further.
4. **T159-T12QY readables still cost it.** `readable_prop.gd` is outside
   this lane; its 20 billboard `Label3D` titles stay until that lane
   shares or drops them.
5. **Kelp look pass is modest.** The clumps read green with a tip gradient
   and the under-sheet has a depth falloff; caustics, refraction and a
   surface-side kelp shadow do not exist, and the camera is not identical
   between the two A/B boots.
6. **T154's lake overplanting is resolved only through the law restore.**
   The hill capture primitives fell 18.6 % at the same blade count between
   the before and after captures; the receipts show it, this report does
   not attribute it further.
7. **Reference gap (RE-WILD) unchanged.** `rewild_refs/` is absent; the
   look pass is against the written T146/T154 notes only.
8. **tresridge `graph --against` is not clean on the merged tree** (0
   added, 0 removed, 2 changed, 1 not inferable). The two changed edges are
   T160-SYN-D313V's `factions.rival_faction_id` and
   `reputation_sources.item_id` against `relations.json`, inherited from
   `cairn` `06f5e42d`; this round touches no data record, so it is left to
   that lane. Before the merge the only drift was the
   `gates.key_mounts -> "mounts"` removed edge, which T160-SYN-DBX68 fixed.
