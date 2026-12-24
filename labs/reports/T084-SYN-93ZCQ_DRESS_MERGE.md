# T084-SYN-93ZCQ (R4) -- the static dress fold, and the draw bill's real shape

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
