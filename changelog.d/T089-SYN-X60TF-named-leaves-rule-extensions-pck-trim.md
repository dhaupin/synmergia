### Changed

- **DressMerge v2: state-keyed groups, culled folds, visual group roots
  (T089-SYN-X60TF).** The fold group key is now (parent, material, visual
  state: layers, GI mode, visible, shadow flag, visibility range begin/end,
  margins, fade mode). A mixed-state group splits into one merged draw per
  state instead of refusing the whole group, culled leaves fold with members
  of the SAME cull (and the merged node keeps the cull), and an auto-named
  MeshInstance3D whose children are all MeshInstance3D (a visual group root)
  folds its own mesh into its parent's group while staying as an empty root
  holding its children. Collider hosts stay untouched.
- **Decorative names dropped so the dress folds (T089-SYN-X60TF).**
  `biome_landmark.gd` no longer names its 195 leaves and folds each landmark
  after `PropCollider.attach` (195 -> 30 nodes); `pans_monolith.gd` drops 16
  decorative names (broken pillars fold); `capitol_monolith.gd` drops
  `AtticFrame` and `PierLampBracket`. Every reference handle keeps its name.
- **Moon gates and the Concord sink shrine fold (T089-SYN-X60TF).**
  `village_props.gd` folds the 16-block gate approach (3 draws) and the sink
  shrine (2 merged + named `SigilBand` / `PillarCollar` tori).
- **Detail props fold after their cull is stamped (T089-SYN-X60TF).**
  `PropLayer.place_detail` folds the built prop after `_cull_since`, so fern
  fronds and cactus trunk+arms become one culled draw each.
- **Web client pack trimmed (T089-SYN-X60TF).** Both Web export presets again
  exclude `tests/*` and `captures/*` (preset.0 had lost them) and now also
  exclude `data/art/*`. `--export-pack "Web"` drops from 39,827,632 B
  (base `98d6297e`) to 34,094,500 B (-14.4%); the trimmed pack booted the
  shipped web client to the world in a real browser.

### Fixed

- **`PerfReceipt.draw_bill` counted null-mesh instances as draws
  (T089-SYN-X60TF).** A MeshInstance3D with `mesh == null` (a stripped visual
  group root) draws nothing and is no longer counted as a mesh; it still
  counts as a node.

### Added

- **Gates for the new rules and the pack (T089-SYN-X60TF).** `test_dress_merge`
  legs H2 (mixed-layer split), J/J2 (cull parity), K/K2 (visual group root
  strip); `test_export_texture_quality` pins the Web presets' `tests/*`,
  `captures/*` and `data/art/*` excludes; the village/atoll look gates count
  dress weight (`merged_from`) and skip auto names in the determinism
  signature. `probe_biome_landmark` B1 counts dress weight and the fold law
  (>= 8 pieces, MergedDressN outputs named, loose leaves auto-named) instead
  of counting named nodes.
