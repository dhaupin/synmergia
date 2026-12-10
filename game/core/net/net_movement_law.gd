## net_movement_law.gd -- the law of one movement correction, and one step's
## legality.
##
## Two questions, both pure, both answered here so the session door and the
## gate cannot drift apart:
##
##   1. SETTLE. A joined side predicts its own movement locally and the host
##      publishes where that body really is. How far may the two be apart
##      before the presentation is corrected, and how? Three answers, and the
##      names say which one happened:
##        - `hold` (gap <= DEADBAND_M): the gap is prediction noise, so nothing
##          moves. This is the hysteresis that stops a still body from jittering
##          against a 20 Hz snapshot.
##        - `ease` (gap < SNAP_M): close the gap at the one smoothing rate this
##          layer uses (`NetProxy.SMOOTH_RATE` -- a correction and a remote
##          body's easing are the same visual problem, so they share the rate
##          rather than keeping two).
##        - `snap` (gap >= SNAP_M): the body is not late, it is elsewhere (a
##          tampered prediction, a respawn, a teleport). Easing 12 m would drag
##          the body through walls, so it is placed.
##
##   2. STEP. The host judges one claimed step: is this distance legal for the
##      host time that passed, at the cap the host enforces? The cap is NOT a
##      number here -- it is read from the one limit law the game already has
##      (`AntiCheatService.get_movement_limits`, the stamped MovementProfile
##      maximum with its anti-cheat multiplier), and a body with no cap is
##      refused rather than judged against a remembered constant.
##
## The numbers, and why these:
##   - DEADBAND_M 0.25: a body standing still should LOOK still. The snapshot
##     it is compared against is up to one tick old, and at the standard
##     profile's anti-cheat cap (25 m/s) one tick is 1.25 m -- so the deadband
##     is deliberately smaller than one tick's travel: it absorbs a stopped
##     body's noise and never excuses a moving body's lag.
##   - SNAP_M 4.0: 0.16 s of travel at that same cap. Past it the two positions
##     are not the same body in the same place.
##
## What it does NOT hold: prediction of the player's input (only correction of
## a position), the host's simulation of a peer's body, packet loss, or two
## machines.
extends RefCounted
class_name NetMovementLaw

## The gap at or below which a correction is not applied (hysteresis).
const DEADBAND_M: float = 0.25
## The gap at or above which a correction is a placement, not an ease.
const SNAP_M: float = 4.0

const MODE_HOLD: String = "hold"
const MODE_EASE: String = "ease"
const MODE_SNAP: String = "snap"

## A claimed position that is not a finite point in the world.
const REFUSE_BAD_CLAIM: String = "movement-bad-claim"
## No host time passed between two claims, so there is nothing to divide by.
const REFUSE_NO_CLOCK: String = "movement-no-clock"
## The claimed step is farther than the cap allows for the host time that
## passed.
const REFUSE_TOO_FAST: String = "movement-too-fast"
## The host has no cap for this body (nothing stamped, no limit law), so it
## refuses to judge rather than guessing a number.
const REFUSE_NO_CAP: String = "movement-no-cap"
## This side has no local body bound, or the host has published nothing for the
## body it claimed: there is no correction to make.
const REFUSE_NO_BODY: String = "movement-no-body"
const REFUSE_NO_AUTHORITY: String = "movement-no-authority"
## The distance a cap allows over a stated time, with a hair of float room.
const STEP_EPSILON_M: float = 0.001


## Where the presentation should be after `delta`, given the host's answer.
## Returns {mode, position, k, gap}: `k` is the ease factor the caller applies
## to yaw with the same step, 0.0 when nothing moved and 1.0 when it snapped.
static func settle(current: Vector3, authoritative: Vector3, delta: float) -> Dictionary:
	var gap: float = current.distance_to(authoritative)
	if delta <= 0.0:
		# No time passed, so this frame has no correction to make -- a huge gap
		# is not a reason to move on a zero-length step.
		return {"mode": MODE_HOLD, "position": current, "k": 0.0, "gap": gap}
	if gap <= DEADBAND_M:
		return {"mode": MODE_HOLD, "position": current, "k": 0.0, "gap": gap}
	if gap >= SNAP_M:
		return {"mode": MODE_SNAP, "position": authoritative, "k": 1.0, "gap": gap}
	var k: float = 1.0 - exp(-NetProxy.SMOOTH_RATE * delta)
	return {"mode": MODE_EASE, "position": current.lerp(authoritative, k), "k": k, "gap": gap}


## Judge one claimed step from `last` to `claimed` over `elapsed` host seconds at
## `cap` metres per second. Returns {ok, code, detail, distance, allowed, speed,
## cap}. A refusal names its code; an acceptance carries the numbers it was
## judged with, so a caller never has to re-derive them.
static func check_step(last: Vector3, claimed: Vector3, elapsed: float, cap: float) -> Dictionary:
	var distance: float = last.distance_to(claimed)
	var out := {"ok": false, "code": "", "detail": "", "distance": distance,
		"allowed": 0.0, "speed": 0.0, "cap": cap}
	if not (is_finite(claimed.x) and is_finite(claimed.y) and is_finite(claimed.z)):
		out["code"] = REFUSE_BAD_CLAIM
		out["detail"] = "the claimed position is not a point in the world (%s)" % str(claimed)
		return out
	if not is_finite(elapsed) or elapsed <= 0.0:
		out["code"] = REFUSE_NO_CLOCK
		out["detail"] = "no host time passed between claims (%.3f s), so no step can be judged" % elapsed
		return out
	if not is_finite(cap) or cap <= 0.0:
		out["code"] = REFUSE_NO_CAP
		out["detail"] = "the host holds no movement cap for this body, so it will not judge a step"
		return out
	var allowed: float = cap * elapsed
	out["allowed"] = allowed
	out["speed"] = distance / elapsed
	if distance > allowed + STEP_EPSILON_M:
		out["code"] = REFUSE_TOO_FAST
		out["detail"] = "%.3f m in %.3f s is %.2f m/s; the cap is %.2f m/s (%.3f m allowed)" % [
			distance, elapsed, distance / elapsed, cap, allowed]
		return out
	out["ok"] = true
	return out
