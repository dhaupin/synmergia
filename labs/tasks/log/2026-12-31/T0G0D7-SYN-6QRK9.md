# T0G0D7-SYN-6QRK9 -- ART: a glide camera, and the seat is a property of the state

**The round's own receipt caught the defect.** The span round's six frames
showed the worn wing correctly seated -- and filling the entire viewport. A
sewn wing spans **6.2-7.0 m** and rides at the crown (**2.32 m** over the feet),
so the walk seat `(0, 2.2, 4.5)` puts the camera *inside the wing plane*: the
horizon becomes a sliver behind sailcloth. That is not a wing bug; it is a
camera that was never told the body has a wing.

**One seat, chosen by STATE.** `GLIDE_CAMERA_SEAT = (0, 3.9, 9.5)` sits above
the wing (so the eye looks down over it) and far enough back that a 7 m span
fits with margin. `_place_camera_pivot` now asks
`camera_seat_for_state()` -- **mounted > gliding > walking** -- and rewrites the
seat every frame. Two older defects fell out of writing it that way, both
one-way state:

- **The glide branch returns before the tick's camera pass.** The pivot kept
  whatever frame it had when the wing opened, so the look orbit froze in mid
  air: a gliding player could not turn the camera, and no seat law could reach a
  gliding body at all. The branch seats the camera itself now.
- **The mount branch moved the seat and never moved it back.** A rider who
  dismounted kept the beast's framing permanently. The state-driven rewrite
  fixes it, and the test walks the round trip (mount pulls back, dismount
  restores).

**Only a camera the rig built is re-seated.** It is stamped `rig_seat` on the
first frame it sits on the walk seat, so a world scene that places its own
camera keeps it -- the law cannot fight a scene's intent.

**The walk seat is untouched.** `CAMERA_SEAT` and `CAMERA_PITCH_DEG` are the
same numbers, and the original five `test_hero_framing` legs pass unchanged.
Nine new legs pin the states: walk seat intact, glide seat higher and further
back, an open wing gets it, **the glide seat clears the worn wing's own measured
top (3.90 vs 1.30 m)**, stow restores the walk seat, mount and dismount restore
it too.

**Receipt.** The same glide probe, filed under this round's key and shot at
noon: `labs/reports/T0G0D7-SYN-6QRK9-glide_glider_*.png` (six wings). The whole
wing is in frame, horizon and sun above it. `SYN_PROBE_TAG` lets a round file
its own receipt set without overwriting the last one.

**Not a door yet.** A glider still is not equippable (no slot, no acquisition),
so every body wears the starter wing.
