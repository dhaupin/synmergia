### Changed

- **Static dress fold at the remaining eight owners (T088-SYN-63H04).**
  `DressMerge.merge_under` now runs on the whole StarterVillage, the
  CapitolMonolith (root, quarters and pier head), the whole PansMonolith,
  the PierBeacon / MoorGuide / both StraitBuoys bodies, the bout-stone arches
  and the dungeon portal arch. The default boot globe's draw bill drops from
  3,710 to 1,944 `MeshInstance3D` meshes (-1,766, -47.6%) with materials
  unchanged; named reference handles stay unfolded by design. The village
  look, capitol look, atoll and vessel tests now count dress WEIGHT
  (`merged_from`) instead of raw node count, so the authored pieces remain
  asserted.
- **Skinned fold headroom for more detailed models (T088-SYN-63H04).**
  `SkinMerge` now groups parts by (skin, active material, local transform):
  a material group with one offset part folds its aligned members and leaves
  the offset part its own node instead of refusing the whole group. The
  first piece of each group copies its index buffer in one call (no
  per-index loop). `test_skin_merge` legs N/O pin a 114-part detailed body
  (folds to 10 parts, 3,408 verts exact) and the offset-part split.

### Fixed

- **Merged dress nodes lost their draw state (T088-SYN-63H04).**
  `DressMerge` copied only `cast_shadow` onto the merged node, dropping
  `layers` (the camera fill light), `gi_mode`, `visible` and the visibility
  range fields. It now copies them from the host and refuses a group whose
  members disagree on any of them.

### Added

- **Browser spawn-seat `perf()` receipt (T088-SYN-63H04).** The open item
  from T087 is closed: the shipped web client was booted in a real browser
  (Freebuff cloud preview, 1024x693) from two noon-pinned packs, the base
  tree (`ab628a6f`) and the current tree, and `window.SynmergiaAgent.perf()`
  was read at the spawn seat for both.
