### Changed

- **StarterVillage dress folds to its material draws (T090-SYN-J9Z5E).** The
  iron rings (door pulls, forge tool rings), rope coils, davit sheave and the
  store's nine awning valance drops no longer carry handle names, so the fold
  packs them into their material's merged draw: the five structures drop from
  104 to 63 mesh nodes with dress weight unchanged (726). The village look
  gates now count dress weight per colour (iron, rope, canvas, canvas stripe)
  instead of TorusMesh / PrismMesh node counts.
- **WatchGear folds per colour with one finish per colour (T090-SYN-J9Z5E).**
  `guard.gd` `build_watch_gear` no longer names part nodes, shares one
  material per colour (`WATCH_FINISH`: iron, steel, brass, leather,
  leather_dark, wood, lamp; palette stripe/trim/cloth/cloth_dark take their
  first part's finish) and folds the gear with `DressMerge`. A gear goes from
  27/29 named nodes and 19 materials to 11 folded nodes and 11 materials,
  weight exact; four guards on the boot watch: 112 -> 44 nodes, 76 -> 44
  materials. `test_town_watch_round12` counts dress weight and compares the
  built colour-weight map to the plan part-for-part.
- **Dress fold threshold MIN_GROUP 3 -> 2 (T090-SYN-J9Z5E).** A pair of
  same-material leaves is two draws for the same geometry, so pairs now fold
  too; only a lone leaf stays. A second-pass probe on the boot globe folded
  87 groups (174 leaves -> 87 draws, -81 nodes, materials unchanged).
- **Boot draw bill receipt (T090-SYN-J9Z5E).** `test_perf_receipt`
  back-to-back (base `6c24596d` vs this tree): meshes 1,662 -> 1,475 (-187,
  -11.2%), nodes 6,167 -> 5,986 (-181), materials 516 -> 482 (-34),
  multimeshes 185 -> 185. The delta attributes exactly: -41 village, -68
  watch gear, -78 other pair folds.

### Added

- **Dress-merge legs for the new threshold (T090-SYN-J9Z5E).**
  `test_dress_merge` F (lone leaf survives), F2 (a pair folds into one draw),
  J2 (one culled leaf at two ranges never folds) and K (kids with distinct
  materials keep the leg about the visual group root).
