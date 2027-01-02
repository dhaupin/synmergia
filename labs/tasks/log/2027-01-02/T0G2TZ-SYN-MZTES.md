# T0G2TZ-SYN-MZTES -- PERF: the receipt's ceilings are re-derived from a census, and a settle that times out no longer measures a partial bill

The promote #566 went red on g6: `test_perf_receipt` failed two legs.

```
FAIL: H1 nodes stay under the T099 ceiling -- nodes=4290 ceiling=4250
FAIL: H7 static mesh triangles stay under the T103 ceiling -- mesh_tris=418735 ceiling=410000
```

**Was it load, or content?** The same sha passed its push run and failed its PR
run, which is the signature of a load flake -- so it was measured rather than
assumed. Three local runs on `dd706b9c` read `nodes=4302 / 4302 / 4302` and
`mesh_tris=418,579-418,771`, with `materials=372` in every one: the seat is
deterministic on a quiet host, and CI's 4,290 / 418,735 is the same reading
within 12 nodes. The overage is ~50 nodes and ~8,700 triangles, far outside the
+/-25-instance noise the seat shows between runs. **Not a flake: content.**

**Which content.** A census (`draw_bill` walked once, grouped by owning node and
by `visibility_range_end`) diffed between the last green staging seat and the
red one:

| | 3e2018d7 (last green, 12-30) | dd706b9c (red) |
|---|---|---|
| nodes | 3,751 | 4,230 |
| meshes | 941 | 1,224 |
| materials | 321 | 372 |
| mesh tris | 377,478 | 418,579 |

The movers, by name:

- `landmark_biome_swamp_causeway` -- 0 -> 6 meshes / **20,156 tris** (the CauseWay);
- `landmark_biome_badlands_arch` -- 0 -> 4 meshes / **10,278 tris** (Emberreach);
- `MergedDress0` 14,428 -> 29,586 and `MergedDress1` 7,984 -> 26,240 -- the
  merged-dress groups absorbing the props the same rounds seat;
- the capitol belt T174 moved from 9 km off its radial onto the ground a player
  walks (`962e113f`), plus #549's admin body and the freebuff data rows.

The ceilings were pinned before those landed. Nothing leaked and nothing is
unbatched that should be batched: the growth is authored content, spread across
landmarks, dress merges and seated props, which is what the round was for.

**The fix, in two halves.**

1. **The ceilings are re-derived from the census, with the movers named beside
   the numbers** -- the same discipline the mesh and material ceilings already
   use (`1106 + 12 %`): measured seat + ~10 %. Nodes 4,250 -> **4,750**
   (4,302 measured), mesh tris 410,000 -> **460,000** (418,795), and the two
   that the same content had already eaten -- meshes 1,240 -> **1,380** (1,242
   measured: it was passing AT its ceiling) and materials 380 -> **420** (372).
   Batches, instances and batch triangles are untouched: they have 11 %, 8 % and
   4 % left, and the batch-triangle leg is named in the PR as the next one to
   watch rather than pre-emptively widened.
2. **A settle that times out no longer measures a partial bill.** The seat waits
   for the build lanes to report no pending work and for the bill to hold still
   for three frames -- with a 60 s deadline that, when it expired, silently
   proceeded. A partial bill is always SMALLER than the world it stands in, so a
   loaded host would have passed every ceiling below by never finishing the
   stream: the measurement had a hole exactly where the load was. Leg **D0** now
   asserts the settle completed.

Fails-first, proven: with `settle_deadline = now + 0`, D0 fails by name
(`frames=0 stable=0 of 3`) and nothing else in the suite moves.

Two clean runs after the fix read 4,302-4,309 nodes / 1,240-1,242 meshes /
372 materials / 418,771-418,795 tris, 16/16 legs green.
