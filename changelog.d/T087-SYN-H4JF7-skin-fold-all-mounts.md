### Changed

- **Skinned body fold at every actor mount (T087-SYN-H4JF7).**
  `SkinMerge.fold_if_enabled` is now the one mount door; the NPC, enemy
  (level 0 and LOD) and hero mounts all call it, so the default boot folds
  every skinned body: 25 boot bodies go from 1,079 to 192 parts (-887 meshes
  on the live globe's draw bill, 4,597 -> 3,710). `test_skin_merge` pins the
  folded boot roster (25 bodies, 192 parts, 0 unfolded) and the door's
  source wiring.

### Fixed

- **Folded bodies lost their finish, dress and fill light
  (T087-SYN-H4JF7).** `SkinMerge._fold_body` grouped parts by the raw mesh
  material and copied no host render state, so every merged node dropped the
  `BodyFinish` override material (albedo lift, fresnel rim, NPC dress accent)
  and the `BODY_LAYER` bit. It now groups by `get_active_material`, copies
  `layers`, `gi_mode`, `visible`, `cast_shadow` and the visibility range
  fields from the host, and refuses a group whose parts sit at different
  local transforms. Fold-on and fold-off frames of the same stage now agree.
