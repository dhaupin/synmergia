# T087-SYN-H4JF7 (R4, cont.) -- the skinned fold at every mount, visual parity, rendered A/B frames

Continues [`T086-SYN-AJVD7`](../TASKS.md) (the skinned fold helper, wired to NPCs
only) and the R4 line of [`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md).

## 1. The "settled fold" handoff was wrong: the missing 276 parts were the other mounts

T086 said the gap between 468 and 192 parts was "~276 attach-time singletons"
and proposed a deferred (settled) fold. A census of the 25 boot bodies with the
NPC-only fold refuted that:

| bodies | count | parts each | subtotal |
|---|---|---|---|
| NPC bodies (folded at mount under the old gate) | 17 | 6-10 | 137 |
| hero `rig_player` | 1 | 23 | 23 |
| guards `rig_guard` | 4 | 54 | 216 |
| thistle boar | 1 | 38 | 38 |
| wolves | 2 | 27 | 54 |
| **boot roster** | **25** | | **468** |

The 17 NPC bodies were already fully folded (137 parts, all singletons). The
other 331 parts belonged to the hero and enemy bodies, which never called the
fold. Wiring those mounts folded 331 -> 55 parts: **137 + 55 = 192**, zero
refusals. No timer and no deferred pass is needed, and nothing was an
attach-time singleton on the folded bodies.

## 2. Visual defect found in the helper, and fixed

`SkinMerge._fold_body` grouped parts by the RAW mesh material
(`mi.mesh.surface_get_material(si)`) and built the merged `MeshInstance3D` with
only `visible` and `cast_shadow` copied off the host. But `BodyFinish.finish()`
and `BodyFinish.dress()` work through **override materials** (albedo lift,
fresnel rim, NPC dress accent) and set `layers |= BODY_LAYER` (bit 2, the camera
fill light). Probe on real bodies:

| | layers mask | active override material |
|---|---|---|
| host parts before fold (enemy body, 54 parts) | 3 | finished override present |
| after the OLD fold (its 8 merged nodes) | 1 | none (raw GLB albedo) |
| after the OLD fold (an NPC with 7 parts) | 6 parts layer 1, 1 part layer 3 | only the untouched singleton kept it |

So a folded body drew the raw GLB albedo, without rim, without the dress accent
and without the fill light. Fixed in `game/core/world/skin_merge.gd`:

- group by `mi.get_active_material(si)` -- the material the surface ACTUALLY
  draws (finished + dressed override), never the raw mesh material;
- the merged node copies `layers`, `gi_mode`, `visible`, `cast_shadow` and the
  four `visibility_range_*` fields from the host;
- a group whose members do not sit at the host's local transform is REFUSED
  (counted in `refused`), never drawn in the wrong place.

## 3. The change

- `SkinMerge.fold_if_enabled(root)` -- the ONE mount door. It returns an empty
  report when `enabled()` is false (quality law `skin_merge`, plus the native
  `SYN_SKIN_MERGE=1/0` A/B override), else calls `merge_under(root)`.
- Called at every actor mount, right after `BodyFinish.finish` / `dress`:
  - `game/core/entities/npc_entity.gd` `_mount_model` (through the door now);
  - `game/entities/enemy.gd` `_mount_base_model` and `_mount_lod_chain`;
  - `game/core/entities/player_body_model.gd` `mount_record` (hero).

## 4. Receipts (headless)

### Parts folded at mount

| | skinned parts, 25 boot bodies |
|---|---|
| `SYN_SKIN_MERGE=0` (raw) | 1,079 |
| old default (NPC fold only) | 468 |
| **default now (every mount folded)** | **192** (0 unfolded, 0 refused) |

`test_skin_merge` leg A reads the live roster the mounts built: "25 bodies, 192
parts, 0 unfolded". Raw body asset: 57 -> 10 parts, 1,704 -> 1,704 verts, 0 bad
bone refs.

### Draw bill (`test_perf_receipt`, live globe, same tree)

| | nodes | meshes | multimeshes | materials | instances |
|---|---|---|---|---|---|
| `SYN_SKIN_MERGE=0` | 9,107 | 4,597 | 182 | 511 | 39,292 |
| default (law on) | 8,198 | 3,710 | 182 | 516 | 39,295 |
| delta | **-909** | **-887** | 0 | +5 | +3 |

**-887 meshes = 1,079 - 192 exactly.** The +5 materials is the unique-material
count: the dress/finish overrides now stay on the merged surfaces. The +3
instances and +5 materials are small scene-level differences between the two
boots, not attributed here; multimeshes are unchanged.

## 5. Rendered frames (first real pixels of the fold)

Setup: Godot 4.7.2, Vulkan llvmpipe (lavapipe) under Xvfb,
`scripts/play_native.sh 480 270`, agent door on port 3789. Driven through the
door: `Start playing` -> `Continue offline` -> `Create New` -> `Choose Human` ->
`Play Warrior` -> `Enter World`; `go_to {"npc":"npc_village_elder","stand":3.0}`;
`look {"yaw":1300,"pitch":120 negative}`; `POST /see`.

| frame | switch | what it shows |
|---|---|---|
| [fold ON, default](./T087-SYN-H4JF7-fold-on-elder.png) | default (law on), frame 734 | Village Elder in the green robe + hat with staff, hero in the blue tunic, white hair, skin tone; sun and ground shadows |
| [fold OFF](./T087-SYN-H4JF7-fold-off-elder.png) | `SYN_SKIN_MERGE=0`, frame 873 | same stage, raw unfolded bodies |
| [A/B strip](./T087-SYN-H4JF7-fold-ab-elder.png) | top = fold ON, bottom = fold OFF | 3x crop of both frames |
| [fold ON, spawn](./T087-SYN-H4JF7-fold-on-spawn.png) | default, frame 646 | hero from behind at the spawn seat, HUD + quest tracker + world |

What I saw: the folded bodies keep their dressed colours, the cloth trim, the
skin tone and the lit/shadowed read; the two frames agree on the elder's green
robe and the hero's blue tunic. The frames are NOT pixel-identical scenes: the
camera angle and elapsed time differ slightly, and the HUD horde-wave banner is
only in the fold-ON frame (it is an event notice, not a body difference).

Caveats: the software rasterizer ran at about 1 fps at 480x270, so no fps
number from this run is a performance receipt -- only the picture is. A
GPU/high-resolution review is still open.

### 5.1 Larger close-up A/B of a folded enemy body: Town Guard, 800x450

The frames above are 480x270 and show the hero and an NPC. The enemy fold is
checked the same way at 800x450, close to the body:

| frame | switch | what it shows |
|---|---|---|
| [fold ON, default](./T087-SYN-H4JF7-guard-fold-on.png) | default (law on), frame 376 | hero from behind at centre, Town Guard at right: grey-blue helmet, dark pauldrons with gold trim, cream breastplate, blue-grey legs, shield and spear, ground shadow |
| [fold OFF](./T087-SYN-H4JF7-guard-fold-off.png) | `SYN_SKIN_MERGE=0`, frame 390 | same layout, raw unfolded parts of the same body |
| [A/B strip, 3x crop](./T087-SYN-H4JF7-guard-ab-closeup.png) | left = fold ON, right = fold OFF | close-up of the guard from both frames |
| [fold ON, hero front](./T087-SYN-H4JF7-guard-fold-on-front.png) | default, frame 420 | camera swung round: hero from the front, Town Guard at left, Gate Guard behind |
| [fold OFF, two guards close](./T087-SYN-H4JF7-guard-fold-off-detail.png) | `SYN_SKIN_MERGE=0`, frame 395 | two guards close to the camera (Town Guard and Gate Guard): blue/green shield stripes, cream breastplates |

Setup: same native renderer at `scripts/play_native.sh 800 450`, with the QA
sky pin `SYN_SKY_PHASE=0.25` (noon) because the live sky clock was at night.
`guard.gd` extends `enemy.gd`, so the guard body (`rig_guard`) is folded by the
enemy mount: **54 parts -> 8 merged nodes**. Driven through the door:
`go_to {"handle":"world:entity_41","stand":0.8}` (Town Guard), then
`look {"yaw":-1400,"pitch":-120}` and `look {"yaw":550,"pitch":-60}`,
`POST /see`. The fold-OFF run used `stand 1.1` and a slightly different orbit
(-46 deg vs -49 deg), so the two frames are the same layout, not a
pixel-identical camera; the guards also patrol, so the pose differs a little.

What I saw: the folded guard and the raw guard have the same armour colours
(grey-blue helmet, dark pauldrons with gold trim, cream breastplate, blue-grey
tassets, dark green shield band), the same rim highlights and the same ground
shadow. The two-guard fold-OFF frame shows the same blue/green shield stripes
and cream breastplates at close range.

One-off headless boot probe of the same tree (not kept in the tree): all 104
skinned bodies in the booted globe -- 17 NPCs, the Town and Gate Guards
(`guard.gd`), wolves, boars, the far-zone wildlife and the hero -- are folded
at mount, and every skinned mesh carries layer mask 3 (sun + body fill layer).
Per body: wolves 27 -> 5 parts (3 merged), boar 38 -> 7 (5 merged), guards
54 -> 8 (8 merged), hero 23 -> 6 (5 merged), NPCs 6-10 parts each.

Caveats for these frames too: the guards stand at their posts (no attack or
run clip is in a frame); the software rasterizer ran at about 1 fps, so no fps
number here is a performance receipt.

## 6. Gates

- `test_skin_merge`: **17 passed, 0 failed** (legs A, B, B2, B3, C, D, E, F, G,
  H, H2, I, J, K, L1, L2, M). New legs: B3 (finish + dress give the body new
  ACTIVE materials), G (merged nodes keep the body layer AND the active
  material), H2 (the boot roster fold is already done), L1/L2 (the door folds
  nothing when off, folds under the law), M (source wiring: NPC 1, enemy 2,
  hero 1).
- `sh scripts/godot_test_runner.sh -j 3 test_model_orientation
  test_enemy_body_mount test_hero_body_mount test_npc_stand test_dress_merge
  test_npc_dress_aaa`: 6 passed, 0 failed.
- `test_perf_receipt`: PASS with `SYN_SKIN_MERGE=0` and with the law on.
- `python3 scripts/task_ids.py check`: task keys ok (T087 row added).

## 7. Still open in this lane

- browser spawn-seat `perf()` receipt: the harness is gone and the web export
  templates are not staged here; not attempted this round.
- the fold is on by default for every actor (quality law `skin_merge`); no
  further fold lever is measured.
