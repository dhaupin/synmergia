# T082-SYN-HMRTD -- Perf R0: the receipt exists, on every host

Round 0 of [`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md). R0 is not a
speedup; it is the instrument every later round is measured with. Without it each
round quotes a different number from a different tool, which is how a perf lane
loses track of whether it helped.

## What landed

| piece | file | what it answers |
|---|---|---|
| one table | `game/core/utils/perf_receipt.gd` (`class_name PerfReceipt`) | fps, frame_ms, memory, objects, nodes, draw_calls, primitives, video_mem -- the fields every host reports |
| the structural bill | `PerfReceipt.draw_bill(root)` | nodes / meshes / multimeshes / instances / unique materials, counted by walking the tree. The same number on every machine, so it is what a headless probe can ASSERT |
| the door | `game/core/services/agent_door.gd` `_perf_block()` | now one line: `return PerfReceipt.block()` (it used to hold the only copy) |
| the page | `game/core/autoload/web_input_bridge.gd` `_js_agent_perf` + `window.SynmergiaAgent.perf()` | the SAME table from inside the browser, where the renderer is real |
| the rig | `play.mjs perf` / `session.mjs perf` | engine block + page rAF fps + JS heap in one answer |
| the gate | `game/tests/test_perf_receipt.gd` (`[perf]` set) | boots the real globe, prints the table, asserts the host-independent half |

`test_agent_web_hooks` grew three legs pinning the new hook and pinning that the
page serves `PerfReceipt.block()` rather than a second copy.

## The baseline, measured (Godot 4.7.2 headless, dummy renderer, 20 km world)

```
[info] engine start -> this test: 124 ms
[info] globe boot: 7905 ms
[info] frame CPU p50 / p99 (120 frames, dummy renderer): 16.96 ms / 26.06 ms
[info] draw bill: nodes=9703 meshes=5191 multimeshes=185 instances=39340 materials=510
[info] memory / objects: static=414.96 MB peak=437.50 MB objects=37231 nodes=10436
[perf] fps=9
[perf] frame_ms=111.11
[perf] memory_mb=414.96
[perf] nodes=10436
[perf] objects=37231
[perf] draw_calls=0
[perf] primitives=0
[perf] video_mem_mb=0.0
```

Read it honestly:

- **draw_calls / primitives / video_mem are 0 because the host has no GPU.** The
  dummy driver draws nothing. That is a fact about the machine, not a pass. The
  browser read (`play perf`) is the receipt for those three fields.
- **frame p50 16.96 ms is the engine's 60 Hz cap**, not a measurement of headroom:
  the main loop is clamped to 60 fps, so a frame that costs 1 ms and a frame that
  costs 16 ms both report ~16.9 ms. `fps=9` in the block is the same cap plus the
  a11y debounce. Wall-clock numbers here are `[info]` and are never asserted --
  a loaded runner moves them without the code changing.
- **The numbers that matter for the plan are the structural ones**, and they
  point straight at the next round:

| family | count | note |
|---|---|---|
| `MeshInstance3D` | **5,191** | the actor/body bill -- every body is its own mesh tree (issue #196's shape) |
| `MultiMeshInstance3D` | 185 | the batched families (grass, tufts, far props) |
| batched instances | 39,340 | 212 instances per batch -- batching is doing its job |
| unique materials | 510 | a material is a state change; 510 is the other half of the draw bill |
| nodes | 9,703 | in the world scene; 10,436 with the HUD |

So the world draws roughly **5,191 individual meshes + 185 batches** and the
batched half carries 39k instances. The mesh count, not the instance count, is
where the draw calls come from -- which is exactly what R1/R2 (model and body
dedupe) are for.

### Who owns the bill (attributed, same boot)

The plan's ledger said "props batch (good); actors do not". The receipt says the
split is **three-way**, and the biggest bucket is neither of those:

| owner | meshes | what it is |
|---|---|---|
| scene DRESS (harbor, halls, houses, stalls, planks, bout stones, tents) | ~2,100 | authored parts, each its own `MeshInstance3D` -- `HarborDock` 354, `HullDetail` 192, `VillageHall` 149, `GeneralStore` 124, `ConcordHall` 105, `DeckDetail` 98, `BeaconDetail` 95, three identical houses 87 each |
| ACTOR BODIES | ~1,000 | every GLB body is 38-57 meshes: `npc_guard_village` 54 x4, `npc_merchant_general` 57, `npc_herbalist` 53 x2, `enemy_thistle_boar` 38 |
| VEGETATION | 185 batches / 39,340 instances | already batched (`PropLayer`: trees, boulders, details, rocks, tufts, stones, grass) |

So the procedural prop layer is genuinely done -- the meshes are **authored
structure dress** and **actor bodies**. Two consequences:

- The plan's R3 ("actors do not batch") is right but is only ~1,000 of 5,191.
- A `StaticMerge` pass over a structure's parts (merge same-material
  `MeshInstance3D` children into one multi-surface mesh) is the bigger lever,
  and it cuts real draws because the parts share materials (wood, stone, rope).
- Repeated structures are the other half: three identical 87-mesh houses draw
  261 times where 87 MultiMesh batches with 3 instances would draw 87.


## How to take the receipt in each mode

```bash
# headless -- structural bill, asserted
GODOT_BIN=/path/to/godot sh scripts/godot_test_runner.sh test_perf_receipt

# the door, on a native run
curl -s http://127.0.0.1:3789/health | jq .perf

# the page -- draw calls, primitives, VRAM, rAF fps, JS heap
node scripts/agent_play/play.mjs perf
```

## Traps this round paid for

- **`MultiMeshInstance3D` has no `.mesh`.** It is a `GeometryInstance3D`; the mesh
  belongs to the `MultiMesh`. Reading `.mesh` off the node is a runtime error that
  aborts the whole count (the dict came back `{}`), not a null that a guard would
  catch. First cut of `draw_bill` did exactly this.
- **`res://` globalizes WITH a trailing slash.** `ProjectSettings.globalize_path("res://").get_base_dir()`
  strips only that slash and answers `.../game`, not the repo root -- so the wire
  leg reported "MISSING" for a hash file that was right there. `.rstrip("/")` first.
- **A merged tree with a stale `.godot` class cache lies about static calls.**
  After merging #358 the probe reported
  `Invalid call. Nonexistent function 'is_streamed' in base 'GDScript'` from
  `player_body_model.gd` -- a real-looking defect in the model path. It was the
  class cache from BEFORE the merge; one `--headless --import` cleared it and the
  error never came back. AGENTS.md says this; the receipt is where it bit.

## Also measured this sitting (feeds the next rounds)

- **R1 is effectively landed.** `ModelStreamLaw`/`ModelStreamService` route every
  actor GLB (no direct `.glb` load exists outside the law and one tool script),
  `AudioStreamLaw` streams the WAVs, and the web presets exclude terrain, audio
  and the three actor model families. The remaining R1 leg is the **wasm trim**,
  which needs export templates and a custom template build -- not a sitting.
- **R2's dead set is three services, not a large win.** Scanning all 112
  autoloads for references outside their own file (tests excluded) leaves
  `SecurityMonitor`, `ScreenshotService` and `UIManager`. `ScreenshotService` is
  used by the playthrough harness by name, so it is not dead; the other two need
  a decision (a passive listener is live without callers). Deleting three Nodes
  is not the "biggest architecture win" the plan hoped for -- the LAZY
  conversion is where the work is, and it is a large refactor.

## Next

The receipt names the fork, and it is not the one the plan assumed.

**Measured material spread (the number that decides the round).** Every dress
structure is many meshes over few materials, with no skinning and no scripts:

```
HarborDock    meshes=354 materials=12   skinned=0 scripted=0
VillageHall   meshes=149 materials=16
GeneralStore  meshes=124 materials=19
ConcordHall   meshes=144 materials=18
East/West/SouthHouse  meshes=125 materials=17  (each)
BeaconDetail  meshes= 99 materials= 8
ForgeStall    meshes= 79 materials=11
```

So a per-material merge is a ~10x cut on the dress bill (1,499 meshes -> ~154
draws on the structures measured). Three candidates, in order of risk:

1. **Distance cull the dress (`visibility_range_end`).** One property write per
   part, no structural change, so every dress test keeps passing. This is the
   safest lever, and its gate is the BROWSER receipt (`play perf` draw calls) --
   the headless structural bill does not move, because culling changes what is
   drawn, not what exists. Needs an export + a browser run.
2. **`StaticMerge` per structure** (the 10x above). Bigger, but it DELETES the
   authored parts, and the dress tests pin them: `test_harbor_vessel_round10`
   asserts `BeaconDetail` exists, `b_n >= 160` meshes, `BeaconLanternGlass`
   panes by name, and a per-child `material_override == HL._STONE_LIGHT`. A
   merge has to be opt-in per structure and those legs re-authored to assert the
   merged shape -- that is an owner call, not a drive-by edit (the "do not
   satisfy a law by deleting the thing it guards" rule, read forward).
3. **MultiMesh for repeated structures** (three identical 125-mesh houses:
   375 draws -> 125 batches with 3 instances). Same test-shape problem as 2.

Start with 1 if a browser receipt is available; otherwise 2 with the dress legs
re-authored deliberately.


