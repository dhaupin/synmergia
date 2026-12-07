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
## A band is DERIVED, not hand-written. `claim_for_skill()` reads the skill's
## own authored `range` (the `Skill.range` field, the one the skill data
## authors) and answers the narrowest authored band whose `reach_m` covers it,
## with a claimed reach that IS that authored range -- so a 30 m shot names the
## ranged band because a 6 m row cannot hold it, not because a caller typed
## "ranged". A skill whose `range` is 0.0 (self/aura skills author 0) claims
## the narrowest band at 0 m and says `range_authored = false`: the conservative
## claim is VISIBLE in the result, never a silent guess. A skill past the widest
## authored band is refused `unbounded-skill` rather than clamped down, and a
## claim made before any record is installed refuses `no-bounds`.
##
## The wire never carries an omission. `declare_band()` is the transport's
## normalizer: an intent that names no band is stamped with `DEFAULT_BAND` and
## `band_source = "default"`, so the host judges a NAMED band and can tell a
## caller's unlabelled claim from a skill-derived one (`band_source = "skill"`).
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
## A claim needs a skill record: a band derived from nothing is a guess.
const REFUSE_NO_SKILL: String = "no-skill"
## The skill's authored range is past every authored band, so no band can
## honestly carry it. Refused rather than clamped to the widest row.
const REFUSE_UNBOUNDED_SKILL: String = "unbounded-skill"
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


## Every band, narrowest reach first. The AUTHORED order, not a literal ladder:
## a designer who widens a row moves it up this list.
static func _bands_by_reach() -> Array:
	var bands: Array = _bounds.keys()
	bands.sort_custom(func(a, b): return float(_bounds[a]["reach_m"]) < float(_bounds[b]["reach_m"]))
	return bands


## The band and reach a skill authorizes, derived from its own authored range.
## Returns {ok, code, detail, band, reach_m, range_m, range_authored, skill_id}.
## `reach_m == 0.0` with `range_authored == false` is the conservative claim for
## a skill that authors no reach (range 0.0) -- stated in the result, so a
## caller can never present it as a derived distance.
static func claim_for_skill(skill) -> Dictionary:
	if _bounds.is_empty():
		return _claim_refusal(REFUSE_NO_BOUNDS,
			"no '%s' record is installed: a band is data, never a constant" % DATA_ID)
	if skill == null:
		return _claim_refusal(REFUSE_NO_SKILL,
			"a claim is derived from a skill record, not from a caller's guess")
	if not ("range" in skill):
		return _claim_refusal(REFUSE_NO_SKILL,
			"record '%s' authors no range field to derive a band from" % str(skill.get("id")))
	var skill_id: String = _skill_id(skill)
	var authored_range: float = float(skill.range)
	var ordered: Array = _bands_by_reach()
	var conservative: String = str(ordered[0])
	if not is_finite(authored_range) or authored_range <= 0.0:
		return {"ok": true, "code": "",
			"detail": "'%s' authors no reach (range %s): claiming the narrowest band at 0 m" % [skill_id, str(skill.range)],
			"band": conservative, "reach_m": 0.0, "range_m": 0.0,
			"range_authored": false, "skill_id": skill_id}
	for band in ordered:
		if authored_range <= float(_bounds[band]["reach_m"]):
			return {"ok": true, "code": "",
				"detail": "'%s' reaches %.2f m: the '%s' band holds it" % [skill_id, authored_range, str(band)],
				"band": str(band), "reach_m": authored_range, "range_m": authored_range,
				"range_authored": true, "skill_id": skill_id}
	var widest: String = str(ordered[ordered.size() - 1])
	return _claim_refusal(REFUSE_UNBOUNDED_SKILL,
		"'%s' reaches %.2f m, past the widest authored band '%s' (%.2f m)" % [
			skill_id, authored_range, widest, float(_bounds[widest]["reach_m"])])


## The whole intent, built from the skill. The caller still owns the damage
## ROLL (this law knows bands and reach, not a combat formula) and the actor /
## target ids; everything the judge is strict about -- band, reach, kind -- is
## derived here so no call site can hand-write it.
static func intent_for_skill(skill, actor_id: String, target_id: String, damage: float,
		tick: int) -> Dictionary:
	var claim: Dictionary = claim_for_skill(skill)
	if not bool(claim.get("ok", false)):
		return {"ok": false, "code": str(claim.get("code", "")),
			"detail": str(claim.get("detail", "")), "intent": {}, "claim": claim}
	var intent := {
		"kind": KIND_DAMAGE,
		"actor": str(actor_id),
		"target": str(target_id),
		"damage": damage,
		"reach_m": float(claim.get("reach_m", 0.0)),
		"tick": tick,
		"band": str(claim.get("band", DEFAULT_BAND)),
		"band_source": "skill",
		"skill_id": str(claim.get("skill_id", "")),
	}
	return {"ok": true, "code": "", "detail": "", "intent": intent, "claim": claim}


## The transport's normalizer: a copy of `intent` that always NAMES its band.
## An unlabelled intent is stamped `DEFAULT_BAND` + `band_source = "default"`
## (judged exactly as before, but visibly a default rather than an omission);
## a caller-labelled one records `band_source = "caller"` when it states none.
## The caller's own dictionary is never mutated.
static func declare_band(intent: Dictionary) -> Dictionary:
	var declared: Dictionary = intent.duplicate(true)
	if str(declared.get("band", "")) == "":
		declared["band"] = DEFAULT_BAND
		declared["band_source"] = "default"
	elif not declared.has("band_source"):
		declared["band_source"] = "caller"
	return declared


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


static func _claim_refusal(code: String, detail: String) -> Dictionary:
	return {"ok": false, "code": code, "detail": detail, "band": "", "reach_m": 0.0,
		"range_m": 0.0, "range_authored": false, "skill_id": ""}


## The skill id in either vocabulary: an authored SkillSchema carries `id`, the
## runtime Skill a cast actually holds carries `skill_id`. The first production
## caller casts the runtime record, and reading only `id` made every real cast
## claim a null skill id.
static func _skill_id(skill) -> String:
	var authored: Variant = skill.get("id")
	if authored != null and str(authored).strip_edges() != "":
		return str(authored).strip_edges()
	var runtime: Variant = skill.get("skill_id")
	if runtime != null:
		return str(runtime).strip_edges()
	return ""


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
