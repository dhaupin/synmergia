### Added

- **Waystone placed in Haven (T073-SYN-3E35F).** `game/entities/village_props.gd`
  adds `["waystone", "HavenWaystone", 180.0, 8.0]` to `CONCORD_BATCH`: the
  sculta-built prop stands 8 m of arc from the spawn plaza on its open side,
  opposite the Ancient Door (-40 deg / 7 m) and the Concord Stone (+40 deg /
  7 m). `_waystone()` mounts the `waystone` `ModelData` asset through
  DataService, aligns it radial-up, adds a soft cyan `RuneHalo` OmniLight3D
  and attaches a `PropCollider` box (deferred). `test_globe_concord_loop`
  checks the node, its 8.0 m arc and its 7 named mesh parts (35 checks, 0
  failed); `test_structure_clearance` follows the same batch automatically.
  Seen live in the web build: dark obelisk with a glowing cyan rune band and
  halo beside the hero.
- **Repo skills folder (T073-SYN-3E35F).** `skills/README.md` (format, index,
  how to add one) and five skills with YAML heads: `art-tooling` (image
  generation + sculta guide, mirror of the saved account skill), `models`
  (GLB -> model_import -> ModelData -> probe -> world), `images` (story and
  menu art), `icons` (painted icon pack), `skins` (terrain tiles, HUD icons,
  UI palette law). `labs/art-tooling.md` records the Haven placement and the
  live web frame, and the saved account skill `art-tooling` was updated to
  the same text.
