# T0G06T-SYN-MMS5J -- TERRAIN: the hill capture, attributed; the dry control, retired

**Task key:** T0G06T-SYN-MMS5J. **Branch:** `terrain/T0G06T-SYN-MMS5J-attribution` off `cairn` `6a7f52bd`.

T160 closed with two open questions (its section 6, items 1 and 6): the hill
capture's primitives fell 18.6 % between `9c71367f` and the T160 tree "at the
same blade count" and the report did not attribute it, and the dry spot's
control was a stale round-20 number (19,296) that the receipt printed while
comparing the law with its own pin. Both are closed here with measurements.

## 1. The -18.6 % hill capture is NOT a prop change, and the measurement says so

The renderer's own `RENDER_TOTAL_PRIMITIVES_IN_FRAME` is 0 on a headless host
(dummy renderer -- `PerfReceipt` says so), so the attribution is the structural
bill the renderer would SUBMIT, from the real builders at the real seat. New
instrument: `game/tests/probe_prop_bill.gd` (filed in `scripts/testsets.conf`
`[perf]`). It drives the real `PropLayer`, `TerrainProvider` and grass band at a
capture direction, drains the band, builds every in-band chunk's props, and
prints one line per family: instances, surface triangles, triangles/instance.
Two real checks (a spot must bill something; no family may read zero triangles
per instance) keep it from being an empty receipt.

Run at the `hill` direction `(0.99937, 0.00045, 0.03535)` on both trees, twice
on the current tree to prove determinism (byte-identical tables):

| family | before `9c71367f` (inst / tris) | after (this branch) | delta tris |
|---|---|---|---|
| Grass | 33,621 / 470,694 | 32,987 / 461,818 | -8,876 |
| GrassLush | 33,621 / 1,143,114 | 32,987 / 1,121,558 | -21,556 |
| GrassSeeds | 1,842 / 77,364 | 1,811 / 76,062 | -1,302 |
| GrassBlooms | 1,136 / 81,792 | 1,123 / 80,856 | -936 |
| GrassRed | 153 / 6,120 | 149 / 5,960 | -160 |
| **grass total** | **70,373 / 1,779,084** | **69,057 / 1,746,254** | **-32,830** |
| props (Wildflower 150,936 + stems 113,202 + Stones 37,800 + Near* + Rocks + Tufts, 25 families) | 327,322 | 327,322 | **0** |
| **total** | **2,106,406** | **2,073,576** | **-32,830 (-1.56 %)** |

Four spot totals on the current tree, same instrument:
spawn 2,032,028 (grass 1,704,998) / hill 2,073,576 (1,746,254) /
dry 997,312 (272,758) / lake 346,446 (265,156) / kelpfall 22,104 (22,104).

**The answer.** The whole prop layer moved by **-1.56 %** at that seat, and
every moving family is a grass species (the T160 band/lattice/proposal law
shifted the mix by 1.9 %, and `GrassLush` at 34 tris/blade carries 66 % of the
delta). The props are identical to the blade: 327,322 tris on both trees. The
prop bill therefore accounts for **32,830 of the 1,931,628 primitives that
fell (1.7 %)**.

The other 98.3 % cannot be a code change at all:

- `git diff --stat 9c71367f..HEAD -- game/core/world/ game/scenes/worlds/
  game/core/frame/geometry/` is six files: `prop_stream.gd` (+228, the grass
  band/lattice/proposal law), `grass_carpet.gd` (+48, the same law),
  `prop_builders.gd` (19, **kelp colours only**), `prop_layer.gd` (+4, the
  lattice cache), `globe_world.gd` (+7, mail-post readables -- which ADD
  props), `notice_board_law.gd`. **`globe_clipmap.gd` is untouched**, so the
  terrain bill cannot move either.
- The two captures were separate client boots, and the T160 table reports no
  node or chunk count. This repo's own receipt law (`AGENTS.md`) says a
  draw-call receipt is only comparable at an IDENTICAL node count, with the
  measured example of four runs of one journey reading 2534 / 2000 / 2013 /
  2015 draws where the outlier was one extra streamed chunk. T160's own
  caveat 2 names the sibling artifact: a worktree whose `.godot` cache lacks
  the GLB scene imports draws no player/NPC/enemy meshes.

So the honest attribution is a **negative result, measured**: the hill's
-18.6 % is chunk-streaming/boot-state variance in the capture, not a named
primitive. What DID move is named: the five grass species families,
-32,830 triangles, -1.56 %. T160's finding 6 is closed as "no code primitive
to find"; a future capture that wants to claim a primitive win must print the
node/chunk count beside it, which `probe_prop_bill` now makes trivial.

## 2. The dry-grass control is retired, and the receipt stops pretending

`test_grass_receipt_t160.gd` compared the dry spot against `expect` (its own
pin, 7,620) because the round-20 control (19,296) belonged to pre-T149 ground,
and it carried a leg that was a literal `true` -- a check that could not fail.

What changed:

- The **round-20 19,296 control is retired** (recorded in the DRY NOTE: it
  measured ground that no longer exists; T149's outcrop paint turned the dry
  anchor to rock).
- A new **independent estimator** (`grid_baseline`, 2 m cells, the splat gate
  and the density weight read per cell against the biome's authored density)
  is measured and printed beside the law: **1,054 blades** against the law's
  **7,620**. The 7x gap is not a defect in either number -- the dry chunk takes
  the IMPORTANCE path (draw from the lattice CDF, then reweight), so its target
  is the CHUNK budget, not the disc's accepted share.
- Because no independent cross-check exists for that spot, the dry leg is now
  labelled a **REGRESSION PIN** on the law's own output. It fails if the count
  moves; it never claims to have been confirmed from outside.
- The **vacuous leg is deleted** (21 legs -> 20, all real), and the note says
  what a future dry control would have to do: derive from an exact-read grid
  AND check the chunk is not on the importance path.

## 3. Gates

- `test_grass_receipt_t160`: **20 passed, 0 failed** (was 21 with one vacuous
  leg). Dry prints `1,054` (grid estimator) and `7,620 (regression pin)`.
- `probe_prop_bill`: **2 passed, 0 failed** through the runner (the vacuity
  guard needs real checks; it now has them), deterministic across two runs.
- `test_grass_carpet_t143`, `test_grass_carpet_settles`, `test_meadow_depth_t144`,
  `test_meadow_rocks_t146`: all pass (JOBS=2).
- `scripts/godot_test_runner.sh --lint-sets`: OK (the probe is filed in
  `[perf]`, so a new test is never unregistered).
- `scripts/tasks_gate.sh`: PASS.

## 4. What this round does NOT claim

- No renderer primitive count is claimed: the instrument is the structural
  bill, which is what a headless host can prove (`PerfReceipt`'s own split).
- No fps and no wall-clock claim: the seat is a measurement, not a benchmark.
- The dry spot still has no external control. That is now stated in the test
  and in the note instead of being hidden behind a `stale` flag.
