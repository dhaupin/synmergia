## net_authority.gd -- the host's ONE judgement over a client intent.
##
## A client sends an intent; the host decides whether it is legal BEFORE any
## state moves. This file is only the LAW: a pure static judgement over
## (is the peer in the roster, the body it claimed, the last tick it got
## accepted, the intent, the server's tick). The session door formats the
## refusal and does the wiring; the law never touches a socket.
##
## What it holds, and only this: one intent kind (`damage`), a damage bound, a
## reach bound, a monotonic-tick rule with a bounded future window, and the
## rule that an intent's actor IS the body the peer claimed at its handshake --
## never a client-supplied identity the host did not record itself.
##
## What it does NOT hold: hit resolution, damage application, cooldown or mana
## checks, loot authority, prediction or reconciliation. A legal verdict says
## "this intent may be resolved"; it does not say anything was hit.
extends RefCounted
class_name NetAuthority

const KIND_DAMAGE: String = "damage"
## The one vocabulary. A new intent kind is authored here, never guessed in a
## caller's `match` ladder.
const KINDS: Array = [KIND_DAMAGE]

## A single intent's damage may not exceed this. A fight is a stream of small
## intents; one packet claiming a million damage is not a fight.
const MAX_DAMAGE: float = 100000.0
## How far a melee/ranged intent may claim to reach. The law is the ceiling,
## the skill's authored range is the lower one.
const MAX_REACH_M: float = 6.0
## How far ahead of the host's own clock a client tick may claim to be. A few
## ticks of lead absorb jitter; a thousand is a clock attack.
const MAX_FUTURE_TICKS: int = 20

const REFUSE_NOT_JOINED: String = "not-joined"
const REFUSE_NOT_HOST: String = "not-host"
const REFUSE_NO_BODY: String = "no-body"
const REFUSE_ACTOR_MISMATCH: String = "actor-mismatch"
const REFUSE_UNKNOWN_KIND: String = "unknown-intent"
const REFUSE_NO_TARGET: String = "no-target"
const REFUSE_BAD_DAMAGE: String = "bad-damage"
const REFUSE_BAD_REACH: String = "bad-reach"
const REFUSE_OUT_OF_REACH: String = "out-of-reach"
const REFUSE_BAD_TICK: String = "bad-tick"
const REFUSE_STALE_TICK: String = "stale-tick"
const REFUSE_FUTURE_TICK: String = "future-tick"


## Judge one intent. Returns {ok, code, detail, tick}: `code` is one of the
## REFUSE_* names ("" when accepted), and an accepted verdict carries the
## SERVER tick the intent is stamped with -- the client's tick is only ever a
## claim about ordering, never the stamp.
static func judge(joined: bool, claimed_body: String, last_tick: int, intent: Dictionary,
		server_tick: int) -> Dictionary:
	if not joined:
		return _refuse(REFUSE_NOT_JOINED, "peer is not in the session roster")
	var kind: String = str(intent.get("kind", ""))
	if not KINDS.has(kind):
		return _refuse(REFUSE_UNKNOWN_KIND, "kind '%s' is not one this protocol speaks" % kind)
	if claimed_body.strip_edges() == "":
		return _refuse(REFUSE_NO_BODY, "the peer claimed no body at its handshake")
	var actor: String = str(intent.get("actor", ""))
	if actor != claimed_body:
		return _refuse(REFUSE_ACTOR_MISMATCH,
			"actor '%s' is not this peer's body '%s'" % [actor, claimed_body])
	var target: String = str(intent.get("target", ""))
	if target.strip_edges() == "":
		return _refuse(REFUSE_NO_TARGET, "a %s intent needs a target" % kind)
	var damage_value: Variant = intent.get("damage", null)
	if not _is_number(damage_value):
		return _refuse(REFUSE_BAD_DAMAGE, "damage is not a number")
	var damage: float = float(damage_value)
	if not is_finite(damage) or damage < 0.0 or damage > MAX_DAMAGE:
		return _refuse(REFUSE_BAD_DAMAGE, "damage %.3f is outside 0..%.0f" % [damage, MAX_DAMAGE])
	var reach_value: Variant = intent.get("reach_m", null)
	if not _is_number(reach_value):
		return _refuse(REFUSE_BAD_REACH, "reach is not a number")
	var reach: float = float(reach_value)
	if not is_finite(reach) or reach < 0.0:
		return _refuse(REFUSE_BAD_REACH, "reach %.3f is not a distance" % reach)
	if reach > MAX_REACH_M:
		return _refuse(REFUSE_OUT_OF_REACH, "reach %.2f m is past the %.2f m ceiling" % [reach, MAX_REACH_M])
	var tick_value: Variant = intent.get("tick", null)
	if not _is_number(tick_value):
		return _refuse(REFUSE_BAD_TICK, "tick is not a number")
	var tick: int = int(tick_value)
	if tick < last_tick:
		return _refuse(REFUSE_STALE_TICK,
			"tick %d is older than the last accepted tick %d" % [tick, last_tick])
	if tick > server_tick + MAX_FUTURE_TICKS:
		return _refuse(REFUSE_FUTURE_TICK,
			"tick %d is past the server's clock %d" % [tick, server_tick])
	return {"ok": true, "code": "", "detail": "", "tick": server_tick}


static func _refuse(code: String, detail: String) -> Dictionary:
	return {"ok": false, "code": code, "detail": detail, "tick": -1}


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
