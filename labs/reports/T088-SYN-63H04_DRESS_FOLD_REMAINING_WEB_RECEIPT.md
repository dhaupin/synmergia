# T088-SYN-63H04 (R4, cont.) -- the dress fold at the remaining owners, skinned-fold headroom, and the browser spawn-seat perf receipt

Task key: `T088-SYN-63H04`. Continues
[`T087-SYN-H4JF7`](./T087-SYN-H4JF7_SKIN_FOLD_ALL_MOUNTS.md) and the R4 line of
[`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md).

## 1. Where the remaining meshes were (measured on the default boot globe)

After T087 the default boot globe drew 3,708 `MeshInstance3D` meshes. A census
attributed them: 192 skinned parts (fixed by T087), 2,046 auto-named static
single-surface leaves sitting in 183 same-parent same-material groups of >= 3
(the exact shape `DressMerge.merge_under` folds, under builders that never
called it), and 696 leaves whose names are reference handles (`SunRay*`,
`Quoin*`, `StelaRune*`, ...) that the name rule keeps on purpose.

| owner | meshes before | after | saves |
|---|---|---|---|
| `StarterVillage` (HarborDock 351, VillageHall 142, GeneralStore 116, ForgeStall 74, WaySignpost, 3 BoutStones) | 794 | 54 | 740 |
| `CapitolMonolith` (ConcordHall 93, East/West/SouthHouse 75 each, monolith detail, CapitolPierHead) | 833 | 85 | 748 |
| `PansMonolith` (obelisk plinth/shaft/capstone; the atoll dress was already folded) | 251 | 20 | 231 |
| `PierBeacon` body (detail was already folded) | 90 | 5 | 85 |
| `MoorGuide` | 29 | 6 | 23 |
| `StraitBuoySeaward` / `StraitBuoyMoor` | 44 | 12 | 32 |
| `DungeonPortal` | 5 | 1 | 4 |

## 2. The change: the dress fold at every remaining owner

`game/core/world/dress_merge.gd`:

- **Parity fix.** The merged node copied only `cast_shadow`; it now copies
  `layers` (dress pieces set `BodyFinish.BODY_LAYER`, the camera fill light),
  `gi_mode`, `visible` and the four `visibility_range_*` fields from the host
  member, and REFUSES a group whose members disagree on layers / GI / visible /
  shadow (`refused` counter) instead of picking one member's state for all.

Wired at the builders (each fold placed after all children and colliders are
attached, so collider AABBs stay the authored ones and no collider is folded):

- `game/entities/starter_village.gd` -- folds the whole `StarterVillage` at the
  end of `build()`, after `PropCollider.attach`. Iron rings, rope coils, the
  davit sheave and the nine valance drops are now NAMED handles
  (`IronRing%d`, `RopeCoil%d`, ...) so the look gates' torus / 45-deg prism
  legs still pin them by shape; everything else folds per material.
- `game/entities/capitol_monolith.gd` -- folds `capitol` after
  `PropCollider.attach`; folds each quarter and the pier head while still
  detached (the fold composes LOCAL transforms only), before their deferred
  add and collider attach.
- `game/entities/pans_monolith.gd` -- one fold of the whole `pans` root
  (replaces the atoll-dress-only call).
- `game/entities/harbor_lights.gd` -- the Pier Beacon, Moor Guide and both
  Strait Buoys fold their whole node after `_detail` (was: `BeaconDetail`
  only).
- `game/entities/village_props.gd` -- each bout-stone arch cluster folds inside
  `_bout_stones`.
- `game/scenes/worlds/globe_world.gd` -- `_build_portal_visuals` folds the
  stone arch (5 boxes -> 1 draw).

Named nodes, nodes with children, skinned meshes and meshes carrying their own
`visibility_range_end` stay unfolded by design (the existing rules; the 696
named leaves were not touched -- that is a per-site decision for a later
round).

Tests that counted NODES or mesh TYPES on those structures now count dress
WEIGHT (`merged_from`), as T085 did for the vessel: `test_village_look_round10`,
`test_village_look`, `test_capitol_pans_look` (M4 now measures the merged mesh
AABB), `test_pans_atoll_round12`, `test_sundered_ferry_barque`; `test_dress_merge`
gained legs H (layer/GI/shadow parity), H2 (mixed-layer group refused) and I
(idempotent).

## 3. Receipt (headless, `test_perf_receipt`, real 20 km globe boot)

| | nodes | meshes | multimeshes | instances | materials |
|---|---|---|---|---|---|
| before (T087, e3ea47a7) | 8,198 | 3,710 | 182 | 39,395 | 516 |
| after (T088) | **6,439** | **1,944** | 187 | 39,334 | 516 |
| delta | -1,759 | **-1,766 (-47.6%)** | +5 (boot variance) | -61 | 0 |

Per builder (probe, temporary): hall 149 -> 18, forge 79 -> 15, signpost
20 -> 6, store 124 -> 31, harbor 354 -> 34, capitol 1,004 -> 355 (quarters
144 -> 61 and 125 -> 59 each, pier head 43 -> 6), pans 702 -> 471, beacon
190 -> 18, guide 33 -> 10, buoy 28 -> 12, portal 8 -> 4; 0 foldable leftovers
in those builders.

## 4. Skinned-fold headroom for MORE DETAILED models

The owner expects bodies to grow more detailed, so the skin fold was measured
at scale and hardened:

- **Measured** (`npc_merchant_general.glb` parts duplicated under the same
  skeleton, p50 of 4 timed merges, headless): 1x = 57 parts / 1,704 verts ->
  1.1-1.2 ms; 2x = 114 / 3,408 -> 1.6 ms; 4x = 228 / 6,816 -> 3.2-5.1 ms;
  8x = 456 / 13,632 -> 5.2-6.7 ms. Linear, about 0.4-0.75 ms per 1,000 verts.
  Real bodies: hero 23 -> 6 parts in 0.37 ms, guard 54 -> 8 in 0.97 ms, boar
  38 -> 7 in 0.58 ms, wolf 27 -> 5 in 0.45 ms.
- **All 54 authored skinned GLBs** (18 NPCs, 30 enemies, 6 players; 1,445
  parts) put every part at ONE local transform, so the fold refuses nothing
  today.
- **Change:** `SkinMerge._fold_body` now keys groups by
  `(skin, active material, local transform)` (`_xf_key`). A group carrying
  one offset part no longer loses its whole fold: the aligned members fold and
  the offset part stays its own node (nothing is drawn in the wrong place).
  `_concat` copies the first piece's index buffer in one `append_array` call
  instead of a GDScript loop per index.
- **Gate:** `test_skin_merge` legs N and O:
  - N: a 114-part detailed body folds to 10 parts (its 10 material groups),
    verts 3,408 -> 3,408, folded=114, refused=0.
  - O: moving one part of a 57-part body by 0.01 m gives 57 -> 11 parts,
    merged=8, the moved part kept as its own node, verts exact, refused=0.

## 5. Browser spawn-seat `perf()` receipt (closes the T087 open item)

Setup: the shipped web client (`web/` shell from the checkout, live
`game.wasm` 38,820,072 bytes from the deployed site) served locally behind
COOP/COEP; `/game/models`, `/game/audio` and `/game/terrain` proxied to the
deployed site; driven in a real browser (Freebuff cloud preview, viewport
1024x693) through the in-page agent hooks
(`window.SynmergiaAgent.observe/act/perf`). Journey: `Start playing` ->
`Continue offline` -> `Create New` -> `Choose Human` -> `Play Warrior` ->
`Enter World`; `in_world: true`, hero at the spawn seat
`(0.0, -0.9997, -0.2532)`.

Both packs were exported for this receipt with the QA sky pin
`world/sky_phase=0.25` (noon) so the sun and shadow passes are identical:
**base** = tree `ab628a6f` (the deployed content: T082..T086, NPC-only skin
fold, no dress fold at the remaining owners), **new** = this tree (T087 +
T088). Sample = `perf()` read 2-3 minutes into the world, after the node
count had settled.

| sample | draw_calls | primitives | nodes | objects | video_mem_mb |
|---|---|---|---|---|---|
| base `ab628a6f` + noon pin (settled) | 2,242 | 7,237,099 | 9,399 | 35,643 | 86.42 |
| **new (T087+T088) + noon pin (settled)** | **1,071** | **7,238,215** | **7,377** | **33,273** | **86.78** |
| delta | **-1,171 (-52.2%)** | +1,116 (+0.02%) | **-2,022 (-21.5%)** | -2,370 (-6.6%) | +0.36 (+0.4%) |

`perf()` returned `fps=1, frame_ms=1000` (software GL; not a claim). The
settled readings were identical on repeat calls for the new client (1,071 /
7,238,215 / 7,371-7,377 nodes, twice) and for the base client (2,242 /
7,237,099 / 9,396-9,399 nodes, twice); an earlier base sample mid-settle at
9,153 nodes / 2,238 draws / 7,235,669 prims shows the counts had converged.
The primitives are unchanged: the fold removes draws, not triangles. The
-2,022 nodes are the 1,766 folded dress meshes plus ~250 merged-object
nodes; `objects` fell by 2,370. Materials and video memory are flat (the
merged nodes re-use the same material objects and textures).

Caveats:

- The browser renderer here is software GL (SwiftShader); `fps` read 1 and
  `frame_ms` 1000, which is a fact about the host and NOT a performance
  claim. Draw calls, primitives, nodes, objects and video memory are counts.
- Chunk streaming moves the bill between runs (the T084 lesson). The node
  count is reported beside every draw count; the two runs differed in node
  count only by the content under test plus streaming, and the draw / prim
  deltas below are given at the measured pairs.
- The live sky clock moves 0.125 phase per 15 real minutes (`SKY_DAY_SECONDS`
  = 7,200), so an unpinned base-vs-new comparison drifted across sky phases
  and shadow passes (base live-clock samples: 4,078-4,175 draws at 9,399-9,416
  nodes; new live-clock samples: 1,386-1,559 draws at 7,357-7,377 nodes).
  That is why both packs for the receipt were exported with the noon pin. A
  live-clock screenshot of the same new client is
  [web spawn, live clock](./T088-SYN-63H04-web-spawn-live-clock.png) (500x693
  CSS frame at the 1024x693 viewport; HUD, minimap, "Haven" splash and the
  hero from behind visible; the frame is NIGHT because the live clock was at
  night). A noon screenshot of the browser run could not be captured
  (`Page.captureScreenshot` timed out at 15 s under the software renderer).
- T087's earlier headless A/B remains the structural receipt; this is the
  shipped renderer's receipt for the same fold plus the dress fold.

## 6. Gates (all run on the final tree)

- `test_skin_merge` 19 passed, 0 failed (legs A..O; leg A: "25 bodies, 192
  parts, 0 unfolded"; N/O above).
- `test_dress_merge`, `test_village_look_round10`, `test_village_look`,
  `test_capitol_pans_look`, `test_pans_atoll_round12`,
  `test_harbor_vessel_round10`, `test_sundered_ferry_barque`,
  `test_prop_ground_agreement`, `test_perf_receipt`: 9 passed, 0 failed.
- Smoke set (`scripts/godot_test_runner.sh -j 4`, 25 tests incl. lint
  charset/indentation/general/syntax/autoload): 25 passed, 0 failed.
- `python3 scripts/task_ids.py check`: ok.

## 7. What is left for the next round

- 696 leaves held by the name rule (`PansMonolith` 248, `CapitolMonolith`
  186, biome landmarks ~190, vessels 26): folding them means deciding which
  names are real handles and re-authoring those gates per site.
- 10 multi-surface static meshes, 30 nodes with children and 90 culled
  (`visibility_range_end`) static meshes remain unfolded by rule.
- wasm trim (R1's remaining leg) still needs export templates.
