# T084-SYN-93ZCQ -- the draw-call cull for the unbatched dress

Round R3 (part one) of [`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md).
Measure -> change -> re-measure -> gate, on the browser lane.

## What was measured first

`test_perf_receipt` on the real globe, at the boot seat:

```
draw bill: nodes=9706 meshes=5191 multimeshes=187 instances=39368 materials=510
```

So the world carries **5,191 individual `MeshInstance3D` nodes** beside **187
MultiMesh batches** (39,368 instances). The batches are already one draw each;
the individual meshes are the family whose cost is DRAW CALLS, and the plan's
own note says so ("details and trees are individual `MeshInstance3D` nodes,
3-5 draws each; density of the unbatched families is bounded by DRAW CALLS").

## The change

`game/core/world/prop_layer.gd`:

- `DETAIL_CULL_M` 120, `STONE_CULL_M` 260, `TREE_CULL_M` 320, `DEEP_CULL_M` 200,
  with `CULL_END_MARGIN_M` 15 for hysteresis.
- `cull_reach_m(family)` is the ONE family law (detail / rock+boulder / tree /
  deep), and `_cull_since(node, from_index, reach)` stamps
  `visibility_range_end` (+ margin) on every `MeshInstance3D` a builder just
  added. It is END-only: Godot measures visibility range from the CAMERA, so a
  `visibility_range_begin` would punch a hole around the player.
- Two call sites, both real: `_build_instance` (every family, for the chunk
  scatter) and `place_detail` (which builds through `_build_detail` directly).
- A `MultiMeshInstance3D` is deliberately skipped: one draw already covers the
  whole batch, so culling it would cost instances and save nothing.

## The gate

`test_prop_view_cull` (new, `[world]` set), 15 legs: the family law and its
ORDER (a flower stops reading before a rock, a rock before a trunk), the stamp
on a real `place_detail` build, the margin, END-only, a negative control (the
same record built around the stamp reads 0.0 -- what the renderer drew before
this law), the MultiMesh exemption, and the `from_index` bound (a mesh that was
already there is never re-stamped).

```
[test_prop_view_cull] PASSED          (15 legs)
test_prop_ground_agreement / test_prop_batch / test_prop_chunk_near /
test_perf_receipt                     PASS (5 of 5 in the run)
```

## The receipt, and the honest null

Two packs exported locally (`godot --headless --export-pack "Web"`), served to
chromium with the same shell and the same wasm, driven through the same journey
(`Start playing` -> `Continue offline` -> `Create New` -> `Choose Human` ->
`Play Warrior` -> `Enter World`), `perf()` read at a fixed moment.

**At the spawn moment (15 s in world) the cull is inside the noise:**

| run | pack | draw_calls | nodes |
|---|---|---|---|
| 1 | base | 2534 | 8191 |
| 2 | cull | 2000 | 7604 |
| 3 | base | 2013 | 7604 |
| 4 | cull | 2015 | 7604 |

Runs 3 and 4 have identical world state and differ by 2 draws. The 2534 was one
extra chunk having streamed -- chunk variance, not the cull. **That is the null,
and it is the useful half of this round:** at the spawn moment the camera looks
down at nearby ground, so almost nothing in view is past 120 m.

**Once the world has settled, the cull is real, and identical node counts prove
it is the cull and not streaming** (`look` verb, +-51.6 deg pitch):

| view | base draw_calls | cull draw_calls | delta | nodes (base / cull) |
|---|---|---|---|---|
| level | 3613 | 2953 | **-660 (-18.3%)** | 8928 / 8710 |
| up (+51.6 deg) | 3763 | 3075 | **-688 (-18.3%)** | 9071 / 9070 |
| down (-51.6 deg) | 3794 | 3131 | **-663 (-17.5%)** | 9085 / 9085 |

Primitives fall with it (5,621,965 -> 5,424,491 at level, -3.5%): the removed
triangles are the sub-pixel far details, which is exactly what the law intends.
Software GL, so no fps claim is made or implied -- these are draw counts.

## What it means for the next round

The cull is a free bound on the worst case (a horizon view) and it is now
enforced. It is **not** the 10x lever: even with the far dress gone, a settled
view still issues ~3,000 draws from **near** geometry -- the 187 batches, the
clipmap, the HUD, and the ~5,191 individual meshes that are still within reach.
The per-material merge (one merged mesh per material per chunk, 510 materials
in the bill) is the lever that attacks those, and it is the next round.
