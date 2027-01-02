# T0G2N3-SYN-FR5VD -- six sewn wings, six silhouettes

Six gliders shared one body. `scripts/gen_glider_bodies.py` now holds six PLANS
(per-glider span, aspect and lift) and regenerates every body end to end, so a
wing is authored once as numbers instead of six hand-edited meshes.

| glider | bytes | span_m | lift_m |
| --- | --- | --- | --- |
| drift_kite | 99,432 | 6.600 | 0.636 |
| gullwing | 90,068 | 6.240 | 0.960 |
| reclaimer | 112,036 | 6.849 | 0.632 |
| sewn_swallow | 75,092 | 6.800 | 0.636 |
| storm_spine | 114,544 | 7.000 | 0.860 |
| weaver_kite | 122,392 | 6.400 | 0.638 |

Each `.glb` sits beside its `.tres` under `game/data/models/gliders/` and
`game/data/gliders/`. `test_glider_equip` re-measures every mesh, so a record
that disagrees with its body fails instead of quietly flying the old wing.

The glide camera seat is derived from the same span
(`GlobePlayer.glide_camera_seat`), so the widest wing reproduces the receipted
`(0, 3.9, 9.5)` exactly and a narrow one frames closer. Receipts:
`labs/tasks/reports/T0G2N3-SYN-FR5VD_WING_BODIES.md` with the icon contact
sheet and the body frames. PR #559.
