# Models

Canonical runtime model registry for the Godot project. Every runtime mesh has
a `ModelData` record beside it:

```
game/data/models/<family>/<id>.glb
game/data/models/<family>/<id>.tres
```

The `.tres` record is the only place a GLB path is named. Actors use
`model_id`; `DataService.get_model(model_id)` resolves the record.

## Registry

| Family | Model id | Asset |
|---|---|---|
| enemies | `enemy_wolf` | `enemies/enemy_wolf.glb` |
| enemies | `enemy_slime` | `enemies/enemy_slime.glb` |
| enemies | `enemy_bandit` | `enemies/enemy_bandit.glb` |
| enemies | `enemy_thistle_boar` | `enemies/enemy_thistle_boar.glb` |
| enemies | `enemy_training_dummy` | `enemies/enemy_training_dummy.glb` |
| npcs | `npc_blacksmith_village` | `npcs/npc_blacksmith_village.glb` |
| npcs | `npc_guard_village` | `npcs/npc_guard_village.glb` |
| npcs | `npc_village_elder` | `npcs/npc_village_elder.glb` |
| npcs | `npc_merchant_general` | `npcs/npc_merchant_general.glb` |
| npcs | `npc_academy_trainer` | `npcs/npc_academy_trainer.glb` |
| npcs | `npc_herbalist_village` | `npcs/npc_herbalist_village.glb` |
| npcs | `npc_ferryman_sundered` | `npcs/npc_ferryman_sundered.glb` |
| npcs | `npc_tidewright_fenwick` | `npcs/npc_tidewright_fenwick.glb` |
| npcs | `npc_deep_warden` | `npcs/npc_deep_warden.glb` |
| players | `player_human_male` | `players/player_human_male.glb` |
| players | `player_human_female` | `players/player_human_female.glb` |
| players | `player_akkan_male` | `players/player_akkan_male.glb` |
| players | `player_akkan_female` | `players/player_akkan_female.glb` |
| players | `player_synthetic_male` | `players/player_synthetic_male.glb` |
| players | `player_synthetic_female` | `players/player_synthetic_female.glb` |
| blocks | `block_ref_cube` | `blocks/block_ref_cube.glb` |
| markers | `marker_ancient_door` | `markers/marker_ancient_door.glb` |
| markers | `marker_moon_gate` | `markers/marker_moon_gate.glb` |
| markers | `marker_concord_stone` | `markers/marker_concord_stone.glb` |
| props | `waystone` | `props/waystone.glb` |

`ModelData` owns `asset_path`, `scale`, `animation_clips`, provenance, and
attachment points. `EnemyData`, `NPCData` and `GuardData` keep gameplay fields
and point at the record with `model_id`.

## Props built with sculta

`props/waystone.glb` is the first prop modeled outside Blender. Its source is
`game/data/art/src/waystone/waystone.sculta` (tracked, under the `.gdignore`
art tree) and it is rebuilt with the zero-install sculta WASM package:

```sh
npx -y sculta-3d eval --scene --critique --json \
  -o waystone.glb --render waystone.png --size 512 \
  game/data/art/src/waystone/waystone.sculta
sh scripts/model_import.sh <waystone.glb> waystone props
```

The record is `kind = PROP` (not `ACTOR`), pivot at the base centre, scale
1.0: 7 static watertight parts (plinth, step, 8-sided tapered shaft, crown,
finial, rune ring, rune bar), 804 triangles, 0.98 x 0.98 x 2.66 m, three PBR
materials (stone, dark trim, emissive cyan rune). The eval is strict with a
clean lint (inlays sit flush in grooves cut into the shaft).
`game/tests/probe_waystone_model.gd` proves the GLB loads in-engine (7 mesh
parts, 3 materials, combined bounds, no skeleton/clips) and that
`DataService.get_model("waystone")` resolves a valid PROP record. Tool notes
are in [`labs/art-tooling.md`](../../../labs/art-tooling.md).

## Nine bespoke NPC bodies, ten records over them

Blender 4.3.2 is installed and staged since round 43, so an NPC body is
GENERATED, not borrowed: `scripts/gen_<role>_model.py` builds one silhouette
per role out of box / cone / cylinder primitives and exports through the shared
`scripts/model_export_lib.py`. That export bakes the authored stance as the
rest pose and rebuilds every inverse bind, so a body stands as one piece (the
round-48 defect: every part drew 1.385-1.415 m from its vertices). Round 49
added four more, built on one shared vocabulary in `scripts/npc_body_lib.py`
(the guards' 14-bone chain, one part helper set, one idle+walk pair).

| Body | Generator | Records that wear it |
|---|---|---|
| `npc_blacksmith_village` | `gen_blacksmith_model.py` | village smithy, capital smithy |
| `npc_guard_village` | `gen_guard_model.py` | town and gate guards (one uniform) |
| `npc_village_elder` | `gen_elder_model.py` | village elder |
| `npc_merchant_general` | `gen_merchant_model.py` | village merchant general |
| `npc_academy_trainer` | `gen_trainer_model.py` | village and capital skill academy |
| `npc_herbalist_village` | `gen_herbalist_model.py` | village herbalist |
| `npc_ferryman_sundered` | `gen_ferryman_model.py` | Sundered ferryman |
| `npc_tidewright_fenwick` | `gen_tidewright_model.py` | Haven tidewright |
| `npc_deep_warden` | `gen_warden_model.py` | Deep Warden |

Ten records still borrow a player body, and the borrow is a data line, not
art: the village banker and capital banker (`player_synthetic_male`), the
capital herald (`player_synthetic_female`), the capital elder, capital
herbalist, jeweler and Salvor wreck (`player_human_female`), the capital
merchant and capital armory (`player_human_male`), and the capital black market
fixer (`player_akkan_male`, the akkan body standing outside a human village).
Each body above is gated by its own `probe_<role>_model.gd`, and
`probe_npc_bodies_bounds.gd` sweeps all nine for a continuous stack and an
identity rest bind.

A placeholder cylinder ships in three NPC scenes (`village_elder.tscn`,
`merchant_general.tscn`, `deep_warden.tscn`) as `BodyMesh`.
`NPCEntity._mount_model()` hides every direct mesh child once a body is in the
tree; without that pass the cylinder drew through the person. The same test
sweeps all 20 records and fails by name for a record with no `model_id` or one
that resolves nothing.

Source files belong in `game/data/art/src/<id>/`; GPU scratch belongs in
`game/data/art/out/<id>/`. See [`labs/prd-models.md`](../../../labs/prd-models.md).

## Adding a model

One command (#195) does the whole step, and refuses when the id does not match
the filename because the filename IS the registry id:

```sh
sh scripts/model_import.sh <asset.glb|asset.blend> <id> <family> [--clips idle,walk]
godot --headless --path game --import     # refresh the import cache
```

It copies (or exports) the asset into `game/data/models/<family>/`, writes the
`<id>.tres` record when there is none, and validates the existing one instead
of rewriting it (`--check` validates only). Then point the actor at `model_id`
and run `test_data_naming_lint.gd` plus the family's model probe.

The player species bodies are generated, not hand-authored:
`blender --background --factory-startup --python scripts/gen_player_models.py`
writes all three `players/player_<species>.glb` (idle + walk) from one biped
rig, so the three species cannot drift apart.

A `.glb` without a record is a registry miss; a record with a phantom asset
fails the data gate. `ModelData.validate()` is the one validator: it returns a
list of named refusals (empty id, empty/nonexistent asset, an asset outside
`res://data/models/`, `scale <= 0`, a missing license, a ragged or
non-ascending LOD chain) and `test_model_lod.gd` runs it over the whole
registry.

## LOD chain (#196)

A record may ship decimated variants. Level 0 is `asset_path` itself; the
rest are `lod_asset_paths` in ascending cost order, and `lod_distances[i]` is
the camera distance, in metres, at which level `i+1` takes over:

```
lod_distances = [40.0, 160.0]
lod_asset_paths = ["..._lod1.glb", "..._lod2.glb"]
```

`lod_distances[i]` pairs with `lod_asset_paths[i]` (one distance per extra
level, never a ragged pair). The renderer calls the record's law --
`lod_for_distance(distance_m)` for the level, `lod_asset_for(level)` for the
asset -- and keeps no distance literals of its own. A record with no chain is
one level and renders exactly as before: LOD is opt-in per record, so shipping
the fields cannot regress a model.

Shipped chains: the three marker monoliths (T095, static single-mesh bodies,
vertex clustering) and every NPC and enemy actor body (T097: 18 NPCs + 32
enemy bodies, 50 records). Player bodies stay single-level (276 tris each and
always beside the camera). Actor variants come from `scripts/gen_model_lod.py`'s
actor path, run on every NPC and enemy GLB with `--grid 16 --prune-below 0.12`:
each kit part is clustered on its own (flat box faces stay flat, round parts
lose segments), parts under 0.12 m are dropped, and the skeleton, skin,
inverse bind matrices, materials, embedded textures and clips are kept, so the
variant still animates on the same rig. Each actor record's distance is
`longest bbox side / 0.08` m (9-30 m). `Enemy._mount_lod_chain` (and so Guard,
which extends Enemy) and `NPCEntity._mount_lod_chain` build the chain hidden at
spawn and `_apply_model_lod` flips visibility in `_physics_process`; level 0
owns the hitbox, and the shown skinned variant plays the base body's current
clip from the same time (`_sync_lod_anim`). A variant that streams in after
the base is mounted by `_on_model_ready`.

## Player bodies (#194)

The player body is one model per SPECIES, never per class (classes are verbs
on a body). `SpeciesData.model_id` is the reference; the family is `players/`
and the id is `body_<species_id>`:

```
game/data/models/players/body_human.glb
game/data/models/players/body_human.tres   # ModelData, kind = ACTOR
```

All three species author `model_id` (`player_<species>_male`), and the six
`player_<species>_<presentation>` records are real assets with `idle`, `walk`,
`run`, `attack`, `cast`, `hurt`, `emote_wave` and `emote_bow` clips. Art still
needed per species: the bodies share one biped rig, so the six are one
silhouette family, not six character designs.
