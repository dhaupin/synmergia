# T0G0BK-SYN-F3VQH -- the sewn gliders sweep, and the wing is seated on the body it wears

Two defects, both found by looking at a frame instead of a number.
**The plan.** The six wings read as two rectangles side by side with a V at the
nose -- a flat box wing, not a swept one. The sweep now runs **27 deg** (24 on
`reclaimer_ribs`: its chord is shorter, and past 24 the two panels meet at the
keel, `PART_INTERSECTION`, while at 27 they float free of it, `FLOATING_SHELL`
-- the clean window is 24 with the panels on their original x). Tips are
re-derived through the span law, so every span is still on target:
| glider | span (m) | sweep | clean / watertight |
| --- | --- | --- | --- |
| glider_drift_kite | 6.60 | 27 | yes |
| glider_gullwing_shade | 6.20 | 27 (gull bend kept) | yes |
| glider_reclaimer_ribs | 6.90 | 24 | yes |
| glider_sewn_swallow | 6.80 | 27 | yes |
| glider_storm_spine | 7.00 | 27 | yes |
| glider_weaver_kite | 6.40 | 27 | yes |
**The seat.** `GRIP_ABOVE_FEET_M = 1.70` assumes the body's node origin IS its
feet, which is exactly what `probe_glider_worn`'s stand-in is -- so the staged
receipt could never see the bug. The HERO's origin is its **waist** (feet
-1.00, crown +0.675), so the wing floated **1.65 m over its head** in the world.
`GliderVisual.seat_on_body(body, model_root)` now MEASURES the crown off the
body's own `ModelRoot` and lands the grip bar there; `GlobePlayer._wear_glider`
calls it. Measured, not assumed -- and only the MODEL counts: the first cut
unioned every mesh under the body and measured `SkySigns`, **2.2 km** up the
node tree, which put the wing out of frame entirely (a frame with no wing at
all is what caught it).
**The receipt.** `game/tests/probe_glider_glide.gd` boots the real globe, lifts
the hero 60 m along its own radial, drops the glue snap so the body really
leaves the ground, and lets `GliderState` deploy through the body's OWN height
gate -- no state is poked in by hand. It photographs through
`get_viewport().get_camera_3d()`, the camera a player plays from. Six frames:
`labs/reports/T0G0BK-SYN-F3VQH-glide_<glider>.png`.
**Gates.** `test_glider_visual` gains four legs: the measured crown, the
sky-mesh negative control, the no-mesh fallback, and the crown measured off a
body whose origin is not its feet. `smoke` 27/27, `test_mount_visual`,
`test_model_stream`, `test_ride_seat`, `test_model_lod`, `test_gear_models`,
`test_model_orientation`, `test_model_bone_hygiene`, `test_hero_body_mount`,
`test_mount_panel` all green.
**Seen in the frames, not fixed here.** A 6.2-7.0 m span at the default
third-person distance fills most of the screen: the wing occludes the horizon
while gliding. That is a camera question (a glide wants a wider, higher seat),
not a model one -- worth a lane of its own before anyone calls the glide view
finished.
**Still not a door.** A glider is not equippable (no slot, no acquisition), so
every body wears the starter wing. `GlobePlayer.glider_id` is the field an equip
system overrides.
