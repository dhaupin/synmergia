## skill_intent_gate.gd -- the production door between a local cast and the
## host's intent law.
##
## `NetAuthority` knows how to DERIVE an intent from a skill and how to judge
## one; until this file it had no production caller. The gate is the one place
## the game asks, and `CombatSystem.execute_skill` is the one place the gate is
## asked -- a cast by the body this side claimed at its handshake.
##
## What it does:
##   - OFFLINE, and any caster that is not this side's claimed body, is not
##     routed at all: the single-player game is untouched;
##   - the KIND comes from the skill record (`NetAuthority.kind_for_skill`):
##     damage, heal or control. A damage cast needs a target and a positive
##     damage claim; a mend or a pure control cast with no target names its own
##     caster (a mend mends itself, a taunt rings around itself). A skill with
##     no damage and no targetable kind is REPORTED as unrouted, never
##     disguised;
##   - the claim is DERIVED (band + reach from the skill's authored range), and
##     the damage claim is the skill's authored damage ceiling -- the roll
##     stays in `skill.execute`, the judge never applies a number;
##   - HOSTING: the host's own seat is judged SYNCHRONOUSLY through
##     `NetSession.submit_intent`, so an accepted verdict lets the cast run and
##     a refusal stops it with the named code;
##   - JOINED: the client derives, refuses locally when the claim cannot be
##     carried (`unbounded-skill`, `no-bounds`, `no-skill`) or the handshake is
##     not done (`not-joined`), otherwise SENDS and lets the cast run as
##     prediction. The host's verdict is the authority and arrives later on the
##     session's `intent_acknowledged` / `intent_refused` signals -- this gate
##     does not reconcile a late verdict; the SESSION does (health settles in
##     `_settle_prediction`, and mana/cooldown in `_settle_readback`).
##
## `gate()` records the caster, the runtime skill and the CASTER'S MANA BEFORE
## the cast on its joined verdict, so `note_prediction` can hand them to the
## session: a refused cast then puts the mana and cooldown back, and an
## accepted one settles them to the host's numbers.
##
## What it does NOT hold: hit resolution, damage, heal or loot application
## (the HOST's `HostIntentResolver` applies all three kinds) or two machines. A `bad-damage` claim can only be
## seen by the HOST's judge; a client that authors a damage ceiling past its
## band is refused on the wire, not before it.
##
## Preload-only: no autoload, no class_name. The lobby installs its one live
## session; nothing else may.
extends RefCounted

const NetAuthorityScript = preload("res://core/net/net_authority.gd")
const NetSessionScript = preload("res://core/net/net_session.gd")

## The live session the lobby owns (null while offline).
static var _session = null


## Arm the gate with the session a side just opened.
static func install(session) -> void:
	_session = session


## Disarm on leave, a refusal, or the lobby going away.
static func clear() -> void:
	_session = null


static func session():
	return _session


## True when a live session could judge a cast (armed and not offline).
static func is_armed() -> bool:
	if _session == null or not is_instance_valid(_session):
		return false
	if not _session.has_method("status"):
		return false
	return str(_session.status().get("role", "offline")) != "offline"


## Ask the law about one cast. Always returns a Dictionary:
##   {ok, routed, skip, code, reason, band, intent, claim, damage_claim,
##    sent, pending, verdict}
## `ok == false` means the cast MUST NOT run; `routed == false` means the gate
## has no opinion (offline, a foreign body, an untargeted or non-damage cast).
static func gate(caster, skill, target) -> Dictionary:
	if not is_armed():
		return _skip("offline")
	var live = _session
	var actor := ""
	if caster != null and is_instance_valid(caster) and "entity_id" in caster:
		actor = str(caster.entity_id)
	if actor.strip_edges().is_empty() or actor != str(live.agent_id):
		return _skip("not-local-body")
	var kind := str(NetAuthorityScript.kind_for_skill(skill))
	if kind.is_empty():
		return _skip("no-skill")
	var target_id := ""
	if target != null and is_instance_valid(target) and "entity_id" in target:
		target_id = str(target.entity_id)
	if target_id.strip_edges().is_empty():
		# A mend mends its own caster and a taunt rings around it: those kinds
		# name the caster when no body was passed. A DAMAGE cast still needs a
		# target -- it has nothing to hit otherwise.
		if kind == NetAuthorityScript.KIND_DAMAGE:
			return _skip("no-target")
		target_id = actor
	var claim_damage := 0.0
	if kind == NetAuthorityScript.KIND_DAMAGE:
		if skill != null and skill.has_method("get_damage_range"):
			claim_damage = float(skill.get_damage_range().y)
		if claim_damage <= 0.0:
			return _skip("no-damage")

	var tick: int = int(live.status().get("tick", 0))
	var built: Dictionary = NetAuthorityScript.intent_for_skill(skill, actor, target_id,
		claim_damage, tick)
	if not bool(built.get("ok", false)):
		var claim_code := str(built.get("code", ""))
		return _refused(claim_code, str(built.get("detail", "")), claim_damage,
			{}, built.get("claim", {}))

	var intent: Dictionary = built.get("intent", {})
	var band := str(intent.get("band", ""))
	var role := str(live.status().get("role", "offline"))
	if role == "hosting":
		var own := int(live.self_peer_id()) if live.has_method("self_peer_id") else 0
		if own == 0:
			return _refused(NetAuthorityScript.REFUSE_NOT_HOST,
				"this hosting session has no own seat to judge", claim_damage, intent,
				built.get("claim", {}))
		var verdict: Dictionary = live.submit_intent(own, intent)
		if not bool(verdict.get("ok", false)):
			var code := str(verdict.get("code", ""))
			var out := _refused(code, str(verdict.get("detail", "")), claim_damage,
				intent, built.get("claim", {}))
			out["reason"] = str(verdict.get("reason", out.get("reason", "")))
			out["verdict"] = verdict
			return out
		return {"ok": true, "routed": true, "skip": "", "code": "", "reason": "",
			"kind": kind, "band": band, "intent": intent, "claim": built.get("claim", {}),
			"damage_claim": claim_damage, "sent": false, "pending": false,
			"verdict": verdict, "tick": int(verdict.get("tick", -1))}

	# A JOINED side: the handshake must be done before a cast may claim a seat.
	if not bool(live.status().get("joined", false)):
		return _refused(NetAuthorityScript.REFUSE_NOT_JOINED,
			"the handshake has not completed: nothing is sent", claim_damage, intent,
			built.get("claim", {}))
	var sent: Dictionary = live.send_intent(intent)
	if not bool(sent.get("ok", false)):
		return _refused(str(sent.get("code", "")), str(sent.get("reason", "")),
			claim_damage, intent, built.get("claim", {}))
	# The readout the client must settle: the body it cast from and the runtime
	# skill it cast, plus the mana BEFORE the local prediction spent any (a
	# refusal puts that back; the echo's mana settles the accepted case).
	return {"ok": true, "routed": true, "skip": "", "code": "", "reason": "",
		"kind": kind, "band": band, "intent": intent, "claim": built.get("claim", {}),
		"damage_claim": claim_damage, "sent": true, "pending": true, "verdict": {},
		"caster": caster, "skill": skill,
		"mana_before": int(caster.current_mana) if "current_mana" in caster else -1,
		"cooldown_before": float(skill.get_cooldown_remaining()) if skill != null else -1.0}


## A JOINED cast is prediction: after `skill.execute` ran, hand the SIGNED
## health delta it actually produced to the session, so a late host verdict can
## settle the target to the host's number (or undo it on a refusal). Damage is
## positive; a mend is negative by the amount it actually restored (a
## full-health mend records 0, never the intended number); a control records 0
## and is settled by nothing. A no-op when the gate did not route, was not
## pending, or the cast changed nothing.
static func note_prediction(gate_result: Dictionary, target, result: Dictionary) -> void:
	if not bool(gate_result.get("pending", false)):
		return
	if _session == null or not is_instance_valid(_session):
		return
	if not _session.has_method("begin_prediction"):
		return
	var applied := 0.0
	if bool(result.get("success", false)):
		var healed := float(result.get("heal_applied", 0))
		if healed > 0.0:
			applied = -healed
		else:
			var hits: Variant = result.get("targets_hit", [])
			if hits is Array and not (hits as Array).is_empty():
				applied = float(result.get("damage_dealt", 0.0))
	_session.begin_prediction(target, applied, gate_result.get("intent", {}),
		gate_result.get("caster", null), gate_result.get("skill", null),
		int(gate_result.get("mana_before", -1)),
		float(gate_result.get("cooldown_before", -1.0)))


## A named refusal in the session's own vocabulary, so a caller that already
## matches `net refused:` keeps working.
static func _refusal_text(code: String, detail: String) -> String:
	return "%sintent '%s': %s" % [NetSessionScript.REFUSAL_PREFIX, code, detail]


static func _skip(why: String) -> Dictionary:
	return {"ok": true, "routed": false, "skip": why, "code": "", "reason": "",
		"kind": "", "band": "", "intent": {}, "claim": {}, "damage_claim": 0.0,
		"sent": false, "pending": false, "verdict": {}}


static func _refused(code: String, detail: String, damage_claim: float,
		intent: Dictionary, claim: Dictionary) -> Dictionary:
	return {"ok": false, "routed": true, "skip": "", "code": code,
		"reason": _refusal_text(code, detail), "kind": str(intent.get("kind", "")),
		"band": str(intent.get("band", "")),
		"intent": intent, "claim": claim, "damage_claim": damage_claim,
		"sent": false, "pending": false, "verdict": {}}
