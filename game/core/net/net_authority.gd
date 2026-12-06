## net_authority.gd -- the host's ONE judgement over a client intent.
##
## A client sends an intent; the host decides whether it is legal BEFORE any
## state moves. This file is only the LAW: a pure static judgement over
## (is the peer in the roster, the body it claimed, the last tick it got
## accepted, the intent, the server's tick). The session door formats the
## refusal and does the wiring; the law never touches a socket.
##
## What it holds, and only this: one intent kind (`damage`) judged against the
## authored BOUNDS record (`data/balance/intent_bounds.tres`, one row per reach
## band), a monotonic-tick rule with a bounded future window, and the rule that
## an intent's actor IS the body the peer claimed at its handshake -- never a
## client-supplied identity the host did not record itself.
##
## The bounds are DATA, not literals. A sword and a bow do not share a reach, so
## the reach and the damage ceiling come from the band the intent names
## (`melee` / `ranged`); an intent that names no band is judged as melee, the
## conservative one. A host with NO record installed refuses every damage intent
## by name (`no-bounds`) instead of remembering a number -- the failure mode is
## "nothing lands", never "a bow reached as far as the old constant".
##
## `MAX_DAMAGE` / `MAX_REACH_M` below are the PROTOCOL's outer sanity ceilings:
## no authored row may claim past them (install refuses it). They are not the
## per-band bound and no verdict reads them as one.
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

## The protocol's outer damage ceiling. A fight is a stream of small intents;
## one packet claiming a million damage is not a fight. An authored band's own
## `max_damage` is the bound a verdict reads, and install refuses a row past
## this.
const MAX_DAMAGE: float = 100000.0
## The protocol's outer reach ceiling (a bow and a blink both fit under it). An
## authored band's own `reach_m` is the bound a verdict reads; install refuses a
## row past this, so no record can hand a client a cross-zone swing.
const MAX_REACH_M: float = 60.0
## How far ahead of the host's own clock a client tick may claim to be. A few
## ticks of lead absorb jitter; a thousand is a clock attack.
const MAX_FUTURE_TICKS: int = 20

## The record the bounds resolve from. `DataService.load_balance()` installs it;
## nothing else may.
const DATA_ID: String = "intent_bounds"

## The band a damage intent is judged as when it names none. Melee, because the
## narrower band is the safe guess: an unlabelled intent gets the sword's
## reach, never the bow's.
const DEFAULT_BAND: String = "melee"

## band -> {"reach_m": float, "max_damage": float}, installed from the record.
## Empty means no record: every damage intent is refused (see `judge`).
static var _bounds: Dictionary = {}

const REFUSE_NOT_JOINED: String = "not-joined"
const REFUSE_NOT_HOST: String = "not-host"
const REFUSE_NO_BODY: String = "no-body"
const REFUSE_ACTOR_MISMATCH: String = "actor-mismatch"
const REFUSE_UNKNOWN_KIND: String = "unknown-intent"
const REFUSE_NO_TARGET: String = "no-target"
const REFUSE_BAD_DAMAGE: String = "bad-damage"
const REFUSE_BAD_REACH: String = "bad-reach"
const REFUSE_OUT_OF_REACH: String = "out-of-reach"
const REFUSE_NO_BOUNDS: String = "no-bounds"
const REFUSE_UNKNOWN_BAND: String = "unknown-band"
const REFUSE_BAD_TICK: String = "bad-tick"
const REFUSE_STALE_TICK: String = "stale-tick"
const REFUSE_FUTURE_TICK: String = "future-tick"


## Install the authored bound table. Refuses the WHOLE record on any malformed
## row OR any row past the protocol's outer ceilings, and says why -- a partial
## install would judge one band from data and another from a remembered number.
static func install(data) -> bool:
	if data == null or not data.has_method("validate"):
		push_warning("NetAuthority: refusing intent bounds record with no validate()")
		return false
	var problems: Array = data.validate()
	if not problems.is_empty():
		for problem in problems:
			push_warning("NetAuthority: refusing intent bounds record: %s" % problem)
		return false
	var bounds := {}
	for band in IntentBoundsData.BANDS:
		var row: Dictionary = data.row_for(band)
		if float(row.get("reach_m", 0.0)) > MAX_REACH_M:
			push_warning("NetAuthority: refusing intent bounds record: '%s' reach %s is past the %.1f m protocol ceiling" % [band, row.get("reach_m", 0.0), MAX_REACH_M])
			return false
		if float(row.get("max_damage", 0.0)) > MAX_DAMAGE:
			push_warning("NetAuthority: refusing intent bounds record: '%s' damage ceiling %s is past the %.0f protocol ceiling" % [band, row.get("max_damage", 0.0), MAX_DAMAGE])
			return false
		bounds[band] = {"reach_m": float(row.get("reach_m", 0.0)), "max_damage": float(row.get("max_damage", 0.0))}
	_bounds = bounds
	return true


## True once a validated record is installed. A probe that asserts a bound must
## check this (or install first) rather than trusting a remembered number.
static func is_installed() -> bool:
	return not _bounds.is_empty()


## Drop the installed table (tests do this to prove the refusal state).
static func clear_installed() -> void:
	_bounds = {}


## The authored row for `band`, or {} -- never a fallback.
static func bound_for(band: String) -> Dictionary:
	if not _bounds.has(band):
		return {}
	return (_bounds[band] as Dictionary).duplicate(true)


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
	if _bounds.is_empty():
		return _refuse(REFUSE_NO_BOUNDS,
			"no '%s' record is installed: a bound is data, never a constant" % DATA_ID)
	var band: String = str(intent.get("band", DEFAULT_BAND))
	if not _bounds.has(band):
		return _refuse(REFUSE_UNKNOWN_BAND,
			"band '%s' is not authored in '%s' (%s)" % [band, DATA_ID, str(_bounds.keys())])
	var bound: Dictionary = _bounds[band]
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
	var damage_ceiling: float = float(bound.get("max_damage", 0.0))
	if not is_finite(damage) or damage < 0.0 or damage > damage_ceiling:
		return _refuse(REFUSE_BAD_DAMAGE,
			"damage %.3f is outside 0..%.0f (the '%s' band's ceiling)" % [damage, damage_ceiling, band])
	var reach_value: Variant = intent.get("reach_m", null)
	if not _is_number(reach_value):
		return _refuse(REFUSE_BAD_REACH, "reach is not a number")
	var reach: float = float(reach_value)
	if not is_finite(reach) or reach < 0.0:
		return _refuse(REFUSE_BAD_REACH, "reach %.3f is not a distance" % reach)
	var reach_bound: float = float(bound.get("reach_m", 0.0))
	if reach > reach_bound:
		return _refuse(REFUSE_OUT_OF_REACH,
			"reach %.2f m is past the '%s' band's %.2f m" % [reach, band, reach_bound])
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
