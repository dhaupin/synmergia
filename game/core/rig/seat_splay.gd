## seat_splay.gd -- the saddle WIDTH law, as a skeleton modifier.
##
## `ride_sit` bakes ONE stance. A barrel is not one width: the pose that fits a
## meadow pacer's flank pinches the knees in on a plains runner, and the same
## pose on a narrow back leaves the thighs hanging past the belly. The mount's
## own record carries the number (`ModelData.seat_width_m`, measured off the
## mesh by game/tests/probe_mount_seat_width.gd) and this modifier turns it into
## a stance: each thigh's joint is moved half the width difference outward, so
## the knee lands half the authored width off the midline and the shin and foot
## follow through the chain -- which is what makes the rider read as astride.
##
## It moves the JOINT, not the bone's orientation, on purpose. A pose rotation
## lives in the parent bone's frame, and this rig's hips carry their own pitch,
## so "rotate about the body's forward axis" is not one number -- measured, the
## same quaternion axis swung the knee along a different world axis than asked
## for. A joint offset is in the parent frame's own units, and that frame's X
## column IS the body's lateral, so the displacement is the authored half-width
## exactly, with no axis to guess: the knee span test_ride_seat asserts is the
## number the mount authored.
##
## It is a `SkeletonModifier3D` on purpose: a modifier runs AFTER the animation
## mixer and BEFORE skinning, so the splay composes with the held clip instead
## of fighting it, and the base pose stays the clip's (nothing compounds frame
## to frame).
##
## Zero is inert, not narrow: `width_m = 0` leaves the shipped pose exactly as
## baked, which is the unmodelled-mount case.
extends SkeletonModifier3D
class_name SeatSplay

## The clip's own knee span, in metres -- the width the shipped pose was
## authored for. The rider's seat record carries it (`mount_seat.base_width_m`);
## this is the answer when a caller sets no base.
const DEFAULT_BASE_WIDTH_M: float = 0.44

## A saddle this wide is already absurd; the clamp keeps bad data from tearing a
## leg off the pelvis.
const MAX_SHIFT_M: float = 0.35

var width_m: float = 0.0
var base_width_m: float = DEFAULT_BASE_WIDTH_M

var last_refusal: String = ""


## The stance this body is asked to hold. 0.0 = the baked pose.
func set_width(width: float, base_width: float = DEFAULT_BASE_WIDTH_M) -> void:
	width_m = width
	base_width_m = base_width if base_width > 0.0 else DEFAULT_BASE_WIDTH_M


## How far each thigh joint moves outward, in metres. Negative on a mount
## narrower than the pose's own base, which brings the knees IN.
func shift_m() -> float:
	if width_m <= 0.0:
		return 0.0
	return clampf((width_m - base_width_m) * 0.5, -MAX_SHIFT_M, MAX_SHIFT_M)


func _process_modification() -> void:
	if width_m <= 0.0:
		return
	var skel := get_skeleton()
	if skel == null:
		return
	var d := shift_m()
	if is_zero_approx(d):
		return
	for side in [["thigh_l", 1.0], ["thigh_r", -1.0]]:
		var idx := skel.find_bone(str(side[0]))
		if idx < 0:
			last_refusal = "the rig has no %s to splay" % str(side[0])
			continue
		var pose := skel.get_bone_pose(idx)
		pose.origin += Vector3(d * float(side[1]), 0.0, 0.0)
		skel.set_bone_pose(idx, pose)
