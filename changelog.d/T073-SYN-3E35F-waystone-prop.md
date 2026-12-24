### Added

- **Waystone prop, the first sculta-built model in the registry
  (T073-SYN-3E35F).** `game/data/art/src/waystone/waystone.sculta` (Sculta-Pipe
  source) builds `game/data/models/props/waystone.glb` (33.7 KB, 804 tris):
  seven watertight parts (plinth, step, 8-sided tapered shaft, crown, finial,
  rune ring, rune bar), three PBR materials (stone, dark trim, emissive cyan
  rune), 0.98 x 0.98 x 2.66 m, pivot at the base centre. `sculta eval --scene
  --critique --json` returns `ok: true` with `lint.clean: true` (inlays sit
  flush in grooves cut into the shaft). `game/data/models/props/waystone.tres`
  is the `ModelData` record (`kind = PROP`, provenance fields filled) and
  `game/tests/probe_waystone_model.gd` proves the GLB loads in-engine and
  resolves through `DataService.get_model("waystone")`.
