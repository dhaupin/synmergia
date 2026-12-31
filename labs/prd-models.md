# PRD - Models: record, registry, and source-to-runtime pipeline

> **Status:** ACTIVE 2026-11-15. `ModelData` is the canonical model record.
> The seven committed GLBs have records under `game/data/models/`; actors
> resolve a stable `model_id` through `DataService`, never a GLB path.
>
> **Canonical root:** `game/data/` (not `game/assets`, not repo-root `data/`).
> The later repo-root `/data` split is deferred until the frame is extracted.
>
> **Law it obeys:** [`prd-3d-pipeline.md`](./prd-3d-pipeline.md) owns the
> toolchain/import law; [`prd-art-pipeline.md`](./prd-art-pipeline.md) owns
> Lane D and GPU generation; this PRD owns the model record and runtime
> resolution.

## 1. Why this exists

The world is math-generated, but bodies, mounts, props, and set pieces still
need authored meshes. A model is a data resource, not a filename convention:
one record owns the mesh path, presentation scale, animation mapping, and
provenance. Actors point at that record by id.

That keeps the model reusable across actors and makes the asset inspectable by
the engine, the editor, and the web data export without any consumer scraping
a GLB path.

## 2. Decision

### 2.1 One record per model

- `game/data/models/<family>/<model_id>.tres` is the `ModelData` record.
- `game/data/models/<family>/<model_id>.glb` is the runtime mesh.
- The id is stable and filename-equal: `<model_id>.tres` and
  `<model_id>.glb` share the id.
- Source files live under `game/data/art/src/<model_id>/`; GPU scratch lives
  under `game/data/art/out/<model_id>/`.

### 2.2 Actors reference an id

```gdscript
@export var model_id: String = ""
```

`DataService.get_model(model_id)` returns the record. Consumers use
`model.asset_path`; they do not own a path. Two actors can share one model
without copying anything.

This follows the existing id rules (`movement_profile_id`,
`hitbox_profile_id`, `loot_table_id`): stable string key, one owner, one
resolver.

### 2.3 Presentation and body data

`ModelData` owns the mesh path, model scale, semantic clips, and attachment
points. `EnemyData` and `NPCData` own gameplay fields: stats, hitbox profile,
movement profile, loot, AI, and interaction surface.

`EnemyData.scale` remains the body size for an enemy without a model record.
When a model record resolves, `ModelData.scale` is the body and visual scale.
This keeps placeholder bodies correctly sized while every modeled actor has
one presentation owner.

`NPCData.scene_path` remains for composite NPC scenes (a stall, a vendor with
props). The scene owns its composition; a `model_id` supplies its body.

### 2.4 Canonical tree

```
game/data/
  README.md
  art/                         # source, scratch, renders (gdignore)
    src/<model_id>/           # .blend, references, textures
    out/                      # GPU scratch (gitignored)
    screenshots/              # review renders
  models/
    README.md
    enemies/
      enemy_wolf.glb
      enemy_wolf.tres         # ModelData
    npcs/
      npc_blacksmith_village.glb
      npc_blacksmith_village.tres
    blocks/
      block_ref_cube.glb
      block_ref_cube.tres
  brand/                      # logos, wordmarks
  shaders/
  textures/
  enemies/ items/ ...         # gameplay .tres records
```

`game/assets/` and `game/models/` are retired. Do not recreate them. Runtime
paths are `res://data/models/...`, `res://data/brand/...`,
`res://data/shaders/...`, and `res://data/textures/...`. The later repo-root
`/data` split preserves this relative shape.

### 2.5 Mounts: the ridden body

A mount is a `MountData` record (`game/data/mounts/`) whose `model_path` names
its `ModelData` record. The model lives in the `mounts` family beside every
other model, and the path edge
(`mounts.model_path -> models/mounts/<id>.glb`) is declared in
`scripts/gen-relations.mjs`, so the graph sees the reference the way it sees
`HouseData.model_path` and `EnemyData.model_id`.

- **The seat is one authored number.** A mount's `attachment_points.seat_driver`
  is where the rider sits above the model base (1.35 m for all eleven round-1
  mounts, a horse's back). `MountVisual.seat_height()` reads it and the body's
  `saddle_lift()` is that same number, so the humanoid rides at
  `SKIN + seat` above the ground the walk surface gives it. No consumer
  hardcodes a seat.
- **The model's base is the ground.** A mount model pivots at its base
  (`+Y` up, `-Z` forward); `MountVisual` sits the whole model at the body's
  ground point (`-(SKIN + seat)` from the body origin), so the saddle pad lands
  exactly under the rider's soles.
- **A mount is worn, not spawned.** `MountVisual` is a child of the body, so a
  rider keeps its own collision, camera pivot and physics; mounting changes the
  lift law and what is drawn, never the body. A dismount clears the model and
  hands back the humanoid lift.
- **Gates:** `test_mount_visual` (record -> registry -> mesh -> seat -> body, in
  isolation) and `probe_mount_models` (the same chain at the hero's real seat in
  Haven through the real `RideService` whistle).

## 3. The `ModelData` schema

```gdscript
extends Resource
class_name ModelData

enum Kind {
    ACTOR,
    PROP,
    BLOCK
}

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var kind: Kind = Kind.ACTOR
@export_file("*.glb") var asset_path: String = ""
@export var scale: float = 1.0
@export var animation_clips: Dictionary = {}
@export var source_path: String = ""
@export var generator: String = ""
@export var license: String = ""
@export var attachment_points: Dictionary = {}
```

`ModelData` describes the mesh; it never loads it. The mount site resolves the
record, loads `asset_path`, applies `scale`, and maps the semantic clip keys
it needs.

The record is deliberately one type. A block, an actor, and a prop differ by
`kind` and fields, not by a second descriptor class.

## 4. Actor wiring

| Schema | Field | Contract |
|---|---|---|
| `EnemyData` | `model_id` | Optional. Resolves to a `ModelData`; absent means the scene placeholder body. |
| `EnemyData` | `scale` | Body scale when no model record resolves. |
| `NPCData` | `model_id` | Optional body record for a composite scene. |
| `NPCData` | `scene_path` | Composite NPC scene. |

The registry currently covers the five enemy models, the blacksmith NPC, and
the calibration block. It is the only model registry.

## 5. DataService and validation

`DataService` loads the recursive model directory once:

```gdscript
func load_models() -> void:
    _models = _scan_directory(_data_path + "models", "model")

func get_model(id: String) -> ModelData:
    return _models.get(id)
```

`load_all_data()` calls `load_models()`. A missing actor model id logs once and
the actor keeps its placeholder body; a missing asset logs and does not crash
the spawn.

`test_data_naming_lint.gd` enforces the registry:

1. Every `ModelData.id` equals its filename stem.
2. Every `asset_path` exists and is under `res://data/models/`.
3. Every `.glb` under `game/data/models/` has a record.
4. Every actor `model_id` resolves to a record.
5. Actor data contains no direct GLB path.
6. Every `scene_path` resolves to a real file.

## 6. Pipeline

### Authoring

1. Choose a stable `<model_id>` and a family (`enemies`, `npcs`, `blocks`,
   `mounts`, ...).
2. Put the source and references in `game/data/art/src/<model_id>/`.
3. Add the model brief: shape, scale, forward axis, clips, sockets, collision
   needs, and license.
4. Generate or hand-author the mesh. GPU output lands in
   `game/data/art/out/<model_id>/`; this is scratch and may be pruned.
5. Export the normalized GLB to
   `game/data/models/<family>/<model_id>.glb`. Pivot at base, +Y up,
   -Z forward, 1 unit = 1 meter; riders pivot at `seat_driver`.
6. Author `game/data/models/<family>/<model_id>.tres` as `ModelData`.
7. Run the data lint and the engine probe.

### Runtime

`DataService.get_model(model_id)` -> `ModelData` -> `asset_path`. The mount
site applies `scale`, resolves clips from `animation_clips`, and lets the actor
keep its gameplay fields.

### Web / exports

`src/data/godot_data.json` is generated from `game/data` by
`npm run sync:data`. The generator exports the `models` category alongside the
gameplay records; the web side never scrapes GLB paths.

## 7. Current registry

| Model id | Asset | Used by |
|---|---|---|
| `enemy_wolf` | `data/models/enemies/enemy_wolf.glb` | `EnemyData wolf` |
| `enemy_slime` | `data/models/enemies/enemy_slime.glb` | `EnemyData slime` |
| `enemy_bandit` | `data/models/enemies/enemy_bandit.glb` | `EnemyData bandit` |
| `enemy_thistle_boar` | `data/models/enemies/enemy_thistle_boar.glb` | `EnemyData thistle_boar` |
| `enemy_training_dummy` | `data/models/enemies/enemy_training_dummy.glb` | `EnemyData training_dummy` |
| `npc_blacksmith_village` | `data/models/npcs/npc_blacksmith_village.glb` | `NPCData npc_blacksmith_village` scene |
| `marker_ancient_door` | `data/models/markers/marker_ancient_door.glb` | `AncientDoor.model_id` |
| `marker_moon_gate` | `data/models/markers/marker_moon_gate.glb` | `MoonGate.model_id` |
| `marker_concord_stone` | `data/models/markers/marker_concord_stone.glb` | `ConcordStone.model_id` |
| `block_ref_cube` | `data/models/blocks/block_ref_cube.glb` | Calibration block |

The three marker records are GENERATED boxes, not sculpted art:
`game/tools/gen_marker_models.gd` writes each mesh at the size the marker used
to build by hand, so the world layout did not move. They exist so a marker has
a registry record and a mount law (`core/world/marker_body.gd`); the art gap is
still open and this table must gain a real row when it closes.

### The mounts family (art/models round 1)

Eleven `MountData` records now name a model; every one is sculta-authored
(`game/data/art/src/<id>/<id>.sculta`), imported through
`scripts/model_import.sh`, with `attachment_points.seat_driver` at 1.35 m and
a saddle pad on the back. Review sheets:
`labs/reports/T159-SYN-RAMPF-mount_<name>.png` (four views each).

| Mount id | Family | Form |
|---|---|---|
| `mount_plains_runner` | GROUND | lean quadruped, long neck, low saddle blanket |
| `mount_meadow_pacer` | GROUND | sturdier quadruped, deep chest, packed saddlebags |
| `mount_storm_lancer` | GROUND | tall armoured quadruped, plate chanfron, lance socket |
| `mount_gm_skywarden` | FLYING | broad-winged sky beast, gold trim (role-0 only) |
| `mount_gullwing` | FLYING | gull-winged flier, swept wings, tail fan |
| `mount_moonwing_moth` | FLYING | pale moth, four wings, antennae |
| `mount_skyreef_soarer` | FLYING | reef-crest glider, fin keel and dorsal sails |
| `mount_vesper_whale` | AQUATIC | leviathan, pectoral fins, fluke, howdah seat |
| `mount_trench_wyrm` | AQUATIC | segmented serpent, dorsal ridge, tapering tail |
| `mount_pearl_ray` | AQUATIC | broad flat ray, wing-fins, whip tail |
| `mount_reef_glider` | AQUATIC | low reef skimmer, swept fins |

### The gliders family (art/models round 2)

Six `MountData` records of kind `GLIDER` (`game/data/gliders/`) now name a
model in the `models/gliders` family. A glider is a WEARABLE, not a saddle: the
model pivots at its GRIP BAR (`attachment_points.grip`, 0.02 m above the base),
and `GliderVisual` lifts it to the body's shoulder line
(`GRIP_ABOVE_FEET_M` = 1.55 m) so the skin rides over the head. There is no
seat, no `seat_width_m`, and the saddle probe skips the family by name.
Review sheets: `labs/reports/T0G06V-SYN-0XPWG-glider_<name>.png` (four views each).

| Glider id | Form |
|---|---|
| `glider_drift_kite` | ridged linen wing on a willow frame, teal leading seams (starter) |
| `glider_gullwing_shade` | slate panels bent up at the tips over an iron frame |
| `glider_reclaimer_ribs` | salvaged alloy ribs over patched parchment |
| `glider_sewn_swallow` | indigo flax, three rows of cream stitching, forked tail |
| `glider_storm_spine` | steel sail over four ventral struts arced with teal lightning |
| `glider_weaver_kite` | reed spars, ochre web, three woven weft strips per side |

A glider is not yet equippable (no slot, no acquisition door), so every body
wears the starter wing while it glides -- the state machine already lets every
body glide. `GlobePlayer.glider_id` is the field an equip system will override;
`test_glider_visual` fails if that default stops resolving to a real record
with a real GLB.

## 8. FOSS provenance

Because Synmergia is open source, a model record answers: where did this come
from, who made it, and under what license?

- `generator` names the deterministic script/suite when the mesh is generated.
- `source_path` names the tracked source directory when one exists.
- `license` is required. A bought or borrowed asset without a compatible
  license cannot ship.
- Generated assets still record the generator and license; "the script made
  it" is provenance, not an excuse to omit either.

## 9. Operating rules

- A model asset enters through a `ModelData` record; no actor, scene, or
  service carries a GLB path.
- The id is filename-equal. Renaming a model renames both files and every
  actor reference in the same change.
- A shared model is edited once in its record; actors do not fork the path.
- The record is the source for scale and clip mapping. Consumers do not guess
  clip names.
- The data lint is the gate. A file that exists but has no record is a
  registry miss.

## 10. Non-goals

- Replacing math-generated terrain, props, or world layout.
- A DCC/Blender-MCP integration; the Python generator + Blender export path
  remains the CPU floor.
- A generic asset store, resource packs, or runtime GLB downloads.
- The repo-root `/data` split. It is deliberately later.
