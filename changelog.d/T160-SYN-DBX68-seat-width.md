# T160-SYN-DBX68 -- the saddle width law: a mount's own back drives the stance

- **`ride_sit` no longer fits one saddle.** The held pose was authored at the
  0.44 m back its thigh angles were tuned on, so on a wide mount the legs sank
  into the barrel (the plains runner at 0.66 m showed no foot at all) and on a
  narrow one the knees pinched. `ModelData.seat_width_m` now carries each
  mount's measured back width (11 records: plains_runner 0.66, skywarden 0.56,
  meadow_pacer/storm_lancer 0.50, pearl_ray/trench_wyrm/vesper_whale/reef_glider
  0.46, gullwing/moonwing_moth/skyreef_soarer 0.44) and the new `SeatSplay`
  skeleton modifier reads it: each thigh joint moves by half the width
  difference about the leg's own fore-aft axis, so the knees straddle the flank
  and the pose's forward thigh and hanging shin survive.
- **The width is a stance, not a seat.** The modifier runs beside the held clip
  and the seat law still seats the pelvis on the pad; `test_ride_seat` S5/S6
  assert both on every mount (measured knee span 0.664 m for a 0.660 m authored
  width, pelvis-on-pad offset 0.0000 m).
- **`WardGateData.key_mounts` -> `key_mount_ids`.** tresridge infers an edge
  from the field name, so the declared `gates -> mounts` edge was never
  inferred; the rename makes inference and declaration agree (doctor 86 edges,
  lint 5131 edges, 0 violations).
- Receipts: `probe_mount_frames` shoots the seated rider on a runner, a wyrm and
  a moth from the side and from a rear 3/4, as a baked-pose vs authored-width
  pair -- 65 checks, 0 failed on a software Vulkan stage.
