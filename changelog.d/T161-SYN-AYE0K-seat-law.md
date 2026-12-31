# T161-SYN-AYE0K -- the mounted seat law, and a rider pose that reads

A mounted body now sits at the mount's authored seat instead of standing on
top of it.

- `PlayerBodyModel.seat_root_y` is the ONE seat law: pad + clearance - anchor,
  NAN (never a silent 0) when the body holds no seat pose or the pose names a
  bone the skeleton does not have.
- `RigStruct` reads the seat from the clip catalog's own `mount_seat` record
  (`anchor_bone`, `clearance_m`, `blend_s`, `ends_on_move: false`), so the seat
  is data: no clip name or seat height is written into code.
- `RigAnimator` holds `ride_sit` for as long as the body is mounted and blends
  back to idle on dismount; `GlobeWorldPlayer` wears the mount under the body
  and hands the humanoid lift back.
- The pose is authored as deltas from the standing pose, with signs measured on
  the built body: thigh -x swings the leg forward, shin +x hangs it down,
  thigh -z (left) / +z (right) splays the knee out. `emote_sit` is NOT the seat
  pose -- it folds onto the heels and would put both legs through the saddle.
- The player meshes gain the twelfth clip, `ride_sit`; `test_rigstruct` now
  pins twelve clips and the hold's law (a move does not end it -- the mount
  moves, the rider does not walk out of the saddle).
- The commit had swept a catalog-wide GLB repack into the lane (mounts, props,
  gear, markers, player records) with identical world geometry but merged
  primitives and unnamed joints, which failed `test_model_bone_hygiene`,
  `probe_waystone_model` and `probe_housing_models`. Everything except the
  player meshes (which carry the new clip) is cairn's bytes again.

Receipts: `test_ride_seat` (in `[data]`) 0 failed; `probe_mount_frames` 145
legs, 0 failed, pelvis on the pad 0.000 m; `--set smoke --set data` green;
PR #480 merged into `cairn` as `ed1d5bc8`.
