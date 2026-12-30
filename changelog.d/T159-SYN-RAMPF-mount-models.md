### Art & models round 1: the eleven mounts are modelled and worn

`MountData.model_path` had zero readers and no `models/mounts` family existed,
so all eleven mount records summoned an invisible mount under a rider. All
eleven now have a sculta-authored model (`game/data/models/mounts/`, sources in
`game/data/art/src/<id>/<id>.sculta`, imported through
`scripts/model_import.sh`), the `mounts.model_path -> models/mounts` path edge
is declared in `scripts/gen-relations.mjs` (one new path edge; the model
registry 103 -> 114 records), and the path is READ: `MountVisual`
(`game/entities/mount_visual.gd`) resolves the record through
`DataService.get_model`, wears the mesh at the body's ground point, and
`globe_player.gd` adopts the mount's seat law while mounted. One authored
number, `attachment_points.seat_driver` (1.35 m), is both the rider's seat and
the body's saddle lift, so the saddle pad lands exactly under the rider's soles
(measured 0.000 m at the hero's seat in Haven). Gates: `test_mount_visual`
(36 legs, filed in the `data` set) and `probe_mount_models` (13 legs on the
real globe through the real RideService, filed in `world`). Report:
`labs/reports/T159-SYN-RAMPF_MOUNT_MODELS.md`; review sheets
`labs/reports/T159-SYN-RAMPF-mount_<name>.png`.
