---
name: "models"
description: "Build and wire 3D models for Synmergia: a sculta (or Blender) source to GLB, import through scripts/model_import.sh into a ModelData record, prove it with a probe, and place it in the world near Haven. Use when adding or changing a prop, actor body or landmark mesh."
---

# Models (Synmergia)

Law: `labs/prd-models.md` (one `ModelData` record per model, filename == id,
no actor keeps a GLB path). Tooling record: `labs/art-tooling.md`.

## Tree

```
game/data/art/src/<id>/<id>.sculta      source (tracked; game/data/art is .gdignore)
game/data/models/<family>/<id>.glb      runtime asset (tracked)
game/data/models/<family>/<id>.tres     ModelData record (tracked)
game/tests/probe_<id>_model.gd          in-engine proof (tracked)
```
Families in use: `enemies`, `npcs`, `players`, `blocks`, `markers`, `props`,
`gear`. `props` was added for `waystone` (2026-12-22).

## 1. Model it

**Sculta (worked, zero install):** `npx -y sculta-3d` v0.4.7. Copy the
waystone recipe from `.agents/skills/art-tooling/SKILL.md` sec 2 and the source
`game/data/art/src/waystone/waystone.sculta`:
- `_name` helper volumes, `cut` from the host part first, then re-use helpers
  as named parts with `mat(...)` so contacts are flush (`lint.clean: true`).
- `rot(...)`, `bevel(...)` take positional args only; primitives are centred
  on `at`; stack with `align(z, min, Z)`; end with `pivot("base")`.
- Eval: `npx -y sculta-3d eval --scene --critique --json -o out.glb --render
  out.png --size 512 <source>. Require `ok: true`, `parts[*].watertight`,
  `non_manifold_edges == 0`, `lint.clean: true`. View the 4-view PNG.

**Blender generators (context):** `scripts/gen_*_model.py` +
`scripts/model_export_lib.py` build the actor bodies (see
`game/data/models/README.md`). Blender 4.5.18 is installed at
`~/.local/share/synmergia-tools/blender` (`~/.local/bin/blender`), but
background runs stalled in this sandbox: no Blender render is proven here.

## 2. Import and record

```sh
sh scripts/model_import.sh <scratch>/out.glb <id> <family>
# then edit game/data/models/<family>/<id>.tres:
#   kind = 1  (PROP; 0 = ACTOR, 2 = BLOCK)
#   display_name, description (size, part list, triangle count, materials)
#   source_path, generator, license = "MIT"
sh scripts/model_import.sh game/data/models/<family>/<id>.glb <id> <family> --check
godot --headless --path game --import
```
`model_import.sh` refuses when the GLB basename != id. The record needs id,
license, scale > 0 and an existing `res://data/models/...` asset
(`ModelData.validate()`).

## 3. Prove it

Copy `game/tests/probe_waystone_model.gd` (16 checks):
- load `res://data/models/<family>/<id>.glb` and instantiate it;
- every part is a `MeshInstance3D` with surface(s) and a material; named
  parts present (parts load in name order: crown first for the waystone);
- combined bounds in root space (base at y=0, expected size);
- static: no `Skeleton3D` / `AnimationPlayer` (unless the model is an actor);
- `DataService.get_model("<id>")` resolves, `asset_path` matches, `kind`,
  provenance fields non-empty, `validate()` clean.

Then:
- add the probe name to `scripts/testsets.conf` (the waystone probe is in
  `[world]`); run `sh scripts/godot_test_runner.sh --lint-sets`;
- bump the pinned record count in `game/tests/test_model_lod.gd` when you add
  a record (72 -> 73 for the waystone);
- gates: `sh scripts/godot_test_runner.sh probe_<id>_model
  test_data_naming_lint test_model_lod -j 1`.

## 4. Place it in the world

Never hard-code the GLB path. Read the record through DataService:
```gdscript
var ds = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("DataService")
var model: ModelData = ds.get_model("waystone")
var inst: Node = (load(model.asset_path) as PackedScene).instantiate()
```
The working example is `game/entities/waystone.gd` (the factory `_waystone`
in `village_props.gd` only sets name, position and radial basis): the entity
resolves the record through DataService (`resolve_model`), instantiates
`asset_path`, scales by `model.scale`, adds a small `OmniLight3D` halo, and
calls `PropCollider.attach(self)` in `_ready()` so the prop is solid (box
0.98 x 2.66 x 0.98). Interact wiring: `.agents/skills/props/SKILL.md`.

Haven placement (2026-12-22): `CONCORD_BATCH` in `village_props.gd` holds
`["waystone", "HavenWaystone", 180.0, 8.0]` (meter reach from the spawn
plaza; bearing 180 deg is the open side, opposite the Ancient Door at -40
deg / 7 m and the Concord Stone at +40 deg / 7 m; village buildings stand
29-60 m out). `_build_batch_meters` seats it on the walk surface.
`VillageProps.structure_seats()` reads the same batch, so
`test_structure_clearance` keeps scatter stones off it automatically.

Gates for placement: `sh scripts/godot_test_runner.sh
test_structure_clearance test_globe_concord_loop -j 1`.

## 5. See it live

Rebuild the web pack and capture a frame:
```sh
sh scripts/export_clients.sh --web-only            # writes web/game.pck
curl -sL https://synmergia.creadev.org/game/game.wasm -o web/game.wasm  # engine binary (R2 copy; gitignored)
```
Serve `web/` with COOP/COEP headers, open it in the browser, enter the world
(Start playing -> Continue offline -> Lobby -> Create New -> species -> class
-> Enter World), place the body with `go_to` and turn with
`look {yaw, pitch}` (milliradians), then take the engine frame with
`SynmergiaAgent.see`. Delete `web/game.pck` and `web/game.wasm` after the
capture (both are ignored build output).
