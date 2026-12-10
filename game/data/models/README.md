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
| npcs | `npc_guard_village` | `npcs/npc_guard_village.glb` |
| players | `player_human_male` | `players/player_human_male.glb` |
| players | `player_human_female` | `players/player_human_female.glb` |
| players | `player_akkan_male` | `players/player_akkan_male.glb` |
| players | `player_akkan_female` | `players/player_akkan_female.glb` |
| players | `player_synthetic_male` | `players/player_synthetic_male.glb` |
| players | `player_synthetic_female` | `players/player_synthetic_female.glb` |
| blocks | `block_ref_cube` | `blocks/block_ref_cube.glb` |

`ModelData` owns `asset_path`, `scale`, `animation_clips`, provenance, and
attachment points. `EnemyData`, `NPCData` and `GuardData` keep gameplay fields
and point at the record with `model_id`.

## NPC bodies are borrowed, one data line each

No bespoke guard, elder, merchant or trainer art exists, and the agent VM has
no Blender, so every humanoid NPC record borrows a body from the registry
above. This is reuse, not new art: the stand-in is chosen to make the plaza
read as more than one person, and replacing it is one `model_id` line.

| Who | Body | Why this one |
|---|---|---|
| Village smithy, capital smithy | `npc_blacksmith_village` | the one authored NPC model |
| Town and gate guards | `player_human_male` | a uniform: every guard wears the same body |
| Village elder, trainer, ferryman | `player_human_male` | human village roles |
| Village merchant, jeweler, harbour NPCs | `player_human_female` | a second human silhouette |
| Village banker, tidewright, capital banker and herald | `player_synthetic_male` / `player_synthetic_female` | the synthetic species is allied to humans, so it lives in Haven |
| Capital fixer, capital trainer, deep warden | `player_akkan_male` | the akkan body only stands outside a human village (akkan are hostile to humans) |

The Haven village authors **eight NPC records over five distinct bodies**, so
three roles repeat a body. That is the floor this registry reaches without new
art, and `test_npc_anim_roots.gd` states it as a measured count, not a claim of
variety.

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
one level and renders exactly as before, which is every shipped asset today:
LOD is opt-in per record, so shipping the fields cannot regress a model.

`Enemy._mount_lod_chain` builds the chain hidden at spawn (level 0 owns the
animation player and the hitbox) and `_apply_model_lod` flips visibility in
`_physics_process`.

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
