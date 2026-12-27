# T085-SYN-G9N7K (R4) -- the static dress fold, and the draw bill's real shape

Round R4 of [`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md), following
the cull in [`T084-SYN-93ZCQ_PROP_VIEW_CULL.md`](./T084-SYN-93ZCQ_PROP_VIEW_CULL.md).

## Attribution first -- the plan's "PENDING: draw-call breakdown", answered

The globe at the boot seat carries 5,189 `MeshInstance3D` nodes. Tallying them by
subsystem (and by mesh+material key) says something the plan did not assume:

| meshes | owner | what it is |
|---|---|---|
| 1,515 | CapitolMonolith | NPC **skinned** body parts (`.../Skeleton3D/wrist_cuff_r`) |
| 1,197 | StarterVillage | NPC skinned body parts |
| 702 | PansMonolith / PansAtollDress | crystals, braziers, prongs |
| 340 / 338 / 190 | SunderedBarque / PansRunner / PierBeacon | a vessel built from primitives |
| 57 / 47 / 44 | PlazaSkirt / two landmarks | dress sprigs and stone rings |

**And the batching premise was wrong.** Of the 4,110 unskinned meshes, only **51**
share a mesh+material with two or more siblings -- they sit in **4,066 distinct
(mesh, material) groups**, because every dress primitive is its own generated
mesh. A `MultiMesh` per prop would batch nothing. The merge therefore has to be
**geometry**: append every leaf that shares a material into one `ArrayMesh`.

## The change

`game/core/world/dress_merge.gd` -- `DressMerge.merge_under(root)`:

- groups auto-named leaves by **(parent, material)** and appends their geometry
  (`SurfaceTool.append_from` with each member's transform composed up to its own
  parent) into one mesh, `merged_from` recorded on it;
- a **named** node is a reference handle (`RunnerAwning`, `BrazierProng2`,
  `RingStoneCap5`) and is never folded;
- a node **with children** (a collider host, a group root) and a **skinned** mesh
  are never folded;
- a mesh carrying its own draw-call cull (`visibility_range_end`) is never folded;
- the fold is **in place**: the merged node joins the members' own parent, so the
  dress tree keeps its shape.

Wired at three real builders: `pans_monolith._atoll_dress` (after the dress),
`harbor_lights._beacon_detail` (after the dress), and `ferry_vessel.build_vessel`
**after** the berth colliders attach (a collider piece has a child, so the fold
cannot eat one).

Two count laws in `test_harbor_vessel_round10` were counting NODES; they now count
**dress weight** (a merged node contributes `merged_from`, not 1), which is the
law they meant: the authored round-10 pieces are present. The vessel's weight is
preserved at 372/374 and the beacon's light-stone courses at 25+.

## Receipt

| | meshes at the boot seat |
|---|---|
| before | 5,189 |
| after | **4,595** (-594, -11.4%) |

Smoke set 25/25; `test_dress_merge`, `test_pans_atoll_round12`,
`test_harbor_vessel_round10`, `test_prop_view_cull`, `test_prop_ground_agreement`
all pass.

The remaining 4,595 are ~2,700 **skinned NPC parts** (not foldable without
re-authoring or merging skins) and the prop chunks (which must stay per-chunk for
unload and the cull). The next lever is therefore the NPC body: 70 parts per
model, drawn individually -- an art-side merge in the GLB, or a skinned-merge
pass, and the first thing to measure is how many of them are in the spawn view.

## Appendix -- how much of a player's view is the NPC body?

A frustum sweep from the hero's eye (70 deg FOV, four yaws, 8-corner AABB test,
honouring `visibility_range_end`) over the boot harness's content view:

| yaw | skinned parts | static meshes | draws | NPC share |
|---|---|---|---|---|
| 0 | 517 | 1,575 | 2,092 | 25% |
| 90 | 61 | 183 | 244 | 25% |
| 180 | 97 | 41 | 138 | 70% |
| 270 | 303 | 314 | 617 | 49% |

Totals: 1,079 skinned parts, 3,516 static meshes. So **25-70% of a view's draws
are NPC body parts** (mean ~44%), 40-53 parts per body -- the dominant single
category, and the one the fold cannot touch.

Two caveats, stated because a receipt is only of what it measured: the boot
harness seats the hero at r=1 m (the world origin), so this is the content view,
not the 20 km globe's spawn seat, and its prop MultiMeshes (batched, 0 draws in
this view) are not in the frame. A browser `perf()` at the real spawn seat is the
complementary receipt, and the harness for it has to be rebuilt (the sandbox
wiped `/tmp`).

**Next lever: the skinned body.** ~40-53 parts per NPC, each its own draw. The
two routes are an art-side merge in the GLB (one skinned mesh per material) or a
runtime skinned-merge pass (same skeleton, one `Skin`, concatenated surfaces).
Neither is a code-only fold: `DressMerge` refuses a skinned mesh on purpose.

## Appendix 2 -- the spawn seat, the material census, and three closed doors

**(a) The spawn seat cannot be photographed headlessly in this harness.** A camera
placed on the sphere surface at `SPAWN_CENTER * radius` (20 km) + 1.7 m sees
**0 draws**: the boot harness builds its content at the world ORIGIN, not on the
shell. So the hero-at-origin sweep in Appendix 1 IS this harness's content view,
and a real spawn-seat receipt needs the browser (`play.mjs` / the `perf()` door).
Stated rather than papered over: the numbers below are the content bill.

**(b) The datum that decides art vs engine.** Census over all 18 skinned bodies:

| | |
|---|---|
| skinned bodies | 18 |
| skinned parts | 1,079 |
| (body, material) pairs | **140** |
| materials per body | **7.8** (rig_guard: 216 parts -> 8) |

An art-side merge -- one skinned mesh per material, in the GLB -- turns
`rig_guard` from **216 draws into 8**, and a typical NPC from ~45 into ~8: an
~85-96% cut on the category that is 25-70% of a view. **Decision: art-side GLB
merge**, not a runtime skinned-merge pass. The runtime route would have to
rebuild bone arrays and per-surface materials every load to reach the same 8
surfaces, and it would not help any other client.

**(c) The remaining dress sites are NAMED, and the fold refuses names on
purpose.** `biome_landmark.build` was wired and measured: the bill did not move
by a single mesh, because a stela's 47 parts are `RingStoneCap5`,
`TotemRay11`,... -- reference handles by design (probe gates and dress code find
them by name). Folding them would mean stripping the names, which is a per-site
judgement, not a blanket pass. The call was reverted rather than left in as a
no-op: a fold that cannot fold is dead code.

Same reason the plaza skirt is not a target: `place_detail` returns a node
carrying 1-7 children and sets `dress_kind` meta on it -- below `MIN_GROUP`, and
the node itself is the reader's handle.
