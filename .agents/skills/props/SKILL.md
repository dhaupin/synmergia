---
name: "props"
description: "Place, make solid and wire interactable world props in Synmergia: VillageProps prop batches around the Haven plaza, PropCollider bodies, structure clearance, and the Concord loop's E-interact pattern (Ancient Door, Concord Stone, Haven Waystone). Use when adding or changing a prop or an interactable near a settlement."
---

# Props (placement, colliders, interactables)

Law docs: `labs/prd-models.md` (ModelData), `labs/prd-psy.md` sec 6-9
(Skyward Concord loop), `game/data/models/README.md`.
Related skills: `.agents/skills/models/` (model import and probe),
`.agents/skills/art-tooling/` (sculta recipe).

## Files

| Path | Role |
| --- | --- |
| `game/entities/village_props.gd` | Prop batches + kind factories (`_instantiate`), `_align_radial`, `build_village` / `build_concord` / `build_capitol`, `structure_seats()`. |
| `game/entities/prop_collider.gd` | `PropCollider.attach(prop)` -> `StaticBody3D` named `PropBody`. Box = mesh AABB union in prop-local space; `collision_layer` = solid bit (`Layers.layer_bit("solid")`), `collision_mask` = 0, group `climbable`. Missing meshes -> 1 m stub body. Also `attach_trunk`, `attach_all`, `top_height`. |
| `game/entities/waystone.gd` | The Haven Waystone: ModelData `waystone` mount, `RuneHalo`, `PropBody`, group `waystones`, E-reads the Concord tally. |
| `game/entities/concord_stone.gd` | Group `concord_stones`; E records a sky insight through `SignService.record_insight`. |
| `game/entities/ancient_door.gd` | Group `ancient_doors`; E opens when `SignService.is_ancient_unlocked(day)`; own StaticBody3D way-shape. |
| `game/entities/globe_player.gd` | `_try_interact()` dispatch + `_activate_nearby_<group>()` legs + `_nearest_in_group(group)` (4 m `CONCORD_INTERACT_RANGE`). |
| `game/scenes/worlds/globe_world.gd` | `_build_concord_loop()` calls `VillageProps.build_concord(world_root, planet_radius, TILE_LIFT, Callable(clipmap, "walk_surface_h"))`. |
| `game/tests/test_globe_concord_loop.gd` | The law + live-globe + flagship receipt for the Concord props (waystone solidity rays included). |
| `game/tests/test_structure_clearance.gd`, `test_village_look_round10.gd` | Scatter clearance and village look (read the same batches). |

## Placement (Haven)

Batches in `village_props.gd`:

- `VILLAGE_BATCH` -- **radian** reach (240 m+ belt): ankh -150 deg, moongate
  -110 deg, boutstones +120 deg, and the tall scenery.
- `CONCORD_BATCH` -- **meter** arc from the spawn plaza, for E-interact props
  (4 m interact reach must be a short walk at every planet scale):
  - `["ancientdoor", "AncientDoor", -40.0, 7.0]`
  - `["concordstone", "ConcordStone", 40.0, 7.0]`
  - `["waystone", "HavenWaystone", 180.0, 8.0]` -- the open side, opposite
    the door/stone pair.
- `CAPITOL_BATCH` -- rides the capitol plaza frame (`terrain_gen.capitol_plaza_dir`).

Haven buildings stand 29-60 m out (`game/data/balance/village_frames.tres`:
VillageHall 200 deg / 32 m, ForgeStall 44 deg / 29 m, WaySignpost -36 deg /
30 m, GeneralStore -14 deg / 60 m). Keep new plaza props 7-15 m from spawn
on free bearings. `_build_batch_meters` seats each row on
`planet_radius + TILE_LIFT + walk_surface_h(dir)` and `_align_radial` sets
the basis (x = east, y = radial up, z = east x up). `structure_seats()` reads
the same batches, so scatter refusal and `test_structure_clearance` follow
with no second list.

A factory is thin when the entity owns its behavior (copy `_waystone` /
`_concord_stone`): load `res://entities/<name>.gd`, `new()`, set `name`,
`display_name`, `position`, `_align_radial(dir)`; the entity's `_ready()`
adds its group, visuals, halo and collider.

## Solid props (PropCollider)

- Call `PropCollider.attach(node)` when the node is **in the tree**:
  `_union_aabb` reads `mi.global_transform`, so a factory that is not yet
  added must use `call_deferred()` (old shape) -- an entity `_ready()` can
  call it directly after adding its meshes.
- The attached body is a child: `PropBody` (`StaticBody3D`), one
  `CollisionShape3D` with a `BoxShape3D` = the mesh AABB union (the
  waystone: `0.98 x 2.66 x 0.98`, centre y 1.33). `attach` is idempotent.
- Trees use `attach_trunk` (slim cylinder; walking under a canopy must not
  hit a ceiling). `attach_all(root)` sweeps missed meshes above 0.15 m3.
- `PropCollider` is `class_name PropCollider` (global class cache: run
  `godot --headless --path game --import` before any test).

## Interact props (the Concord loop pattern)

An E-interact prop has four parts:

1. **Entity script** (`extends Node3D`):
   - `_ready()`: `add_to_group("<group>")`, build visuals/collider.
   - `const INTERACT_RANGE: float = 4.0` (mirrors the globe body).
   - `try_interact(player) -> Dictionary` -- always `{ok, reason, message}`;
     state lives in the owning service, the entity only owns the fiction.
   - `get_interaction_prompt() -> String` -- `"[E] Read the waystone"` etc.
2. **Factory row** in the right batch + `"kind"` arm in `_instantiate`.
3. **Globe body leg** in `globe_player.gd`:
   - Add `if _activate_nearby_<group>(): return` to `_try_interact()`. Current
     order: ground loot -> placed station -> ankh -> ancient door -> concord
     stone -> **waystone** -> target context menu -> moon gate.
   - Copy `_activate_nearby_waystone()`: `_nearest_in_group("<group>")` (4 m),
     `best.try_interact(self)`, then `_notify_svc().notify(NotifKind.CUSTOM
     if ok else NotifKind.SIGN_INSIGHT_RECORDED, message, "<Source>",
     "<kind>:%s:%d" % [best.name, Time.get_ticks_msec()], {"ok": ok})`.
4. **Receipt** in `test_globe_concord_loop.gd` (see below).

### The Haven Waystone (worked example, 2026-12-22)

- `game/entities/waystone.gd`: group `waystones`; mounts ModelData
  `waystone` through DataService (`resolve_model`, no GLB path in the
  entity), scale `model.scale`; `RuneHalo` OmniLight3D (cyan 0.45/0.85/0.95,
  range 4.5, y 1.35; steady 1.05 when the code is whole, else 0.6 + 0.15
  sin); `PropCollider.attach(self)` in `_ready()`.
- `try_interact` is **read-only** (the Concord Stone keeps the one-gaze price):
  reads `SignService.get_revealed_glyphs()` (non-"?" count),
  `get_current_window()` (`sign_name`, `revealed`, `observers`,
  `reveal_threshold`) and `is_ancient_unlocked(current_day_index() + 1)`.
  Reasons: `code_whole`, `shared`, `waiting`; missing service -> `ok:false`,
  "The waystone is dark.".

## Prove it (what a receipt must show)

`test_globe_concord_loop.gd` runs three legs; extend it for new interact props:

- **Law leg**: node placed, group, `display_name`, prompt text; `PropBody`
  exists with a `BoxShape3D` matching the model bounds, solid layer, mask 0,
  in `climbable`.
- **Scene leg (solid in world)**: after the real globe boot and
  `await physics_frame`, cast rays in the live physics space
  (`root.world_3d.direct_space_state.intersect_ray`): from 2.2 m out at
  0.25 / 1.3 / 2.4 m height they must hit **that** `PropBody` at the mesh
  face (0.49 m off the axis), and one ray above the finial (3.2 m) must not
  hit it. Waystone receipt: 52 checks, 0 failed.
- **Flagship leg**: call `try_interact(stub)` and check the message; put the
  globe body beside the stone (save/restore `global_position`) and call
  `_activate_nearby_<group>()` to prove the 4 m reach answers.

```sh
godot --headless --path game --import
sh scripts/godot_test_runner.sh test_globe_concord_loop test_structure_clearance probe_waystone_model -j 1
```

Diagnostic receipt style: `game/tools/diagnostics/receipts/concord_shrine_probe.gd`.
Live look check: `.agents/skills/models/SKILL.md` sec 5 (web frame).
