## host_intent_resolver.gd -- the host's AUTHORITY half of a judged intent.
##
## `NetAuthority` says whether an intent MAY be resolved; it deliberately owns
## no hit, no damage and no body lookup. This file is what the host does next:
## it takes the accepted intent, resolves the actor body and the target body
## from the host's OWN world, rebuilds the runtime skill from the authored
## record the intent names (never from a number in the packet), and executes it
## through the SAME shared combat door a local cast uses
## (`CombatSystem.apply_authoritative`, which is `execute_skill` minus the net
## gate it has already passed).
##
## The damage is therefore ROLLED on the host from the authored skill, not
## chosen by the client: the intent's `damage` field is only the ceiling the
## judge compared against. What comes back is the amount the host's shared door
## actually landed (0 on a whiff), which the session echoes so the client's
## prediction can settle to it.
##
## Named refusals, never a silent no-op: an intent whose skill is not authored
## (`no-skill-record`), whose actor the host does not hold (`actor-not-live`),
## whose target it does not hold or cannot damage (`target-not-live`), a cast
## the host's OWN bodies put out of reach (`reach-mismatch`, round 85), or a
## host with no combat door (`no-combat`). A host that cannot resolve an intent
## says so and applies nothing.
##
## The wire carries NO distance: an intent names the skill it cast, not how far
## apart the bodies were, so the judge can only compare the claimed reach
## against its band's ceiling. Until round 85 that made a lie invisible -- the
## host answered `accepted` for a cast it was about to decline on its own
## geometry, the echo carried `applied 0`, and the client could not tell a lie
## from a bug. The host now asks the SAME reach law its door asks
## (`Skill.reach_refusal`, the one `cast_refusal` calls) against the bodies it
## holds, BEFORE it executes, and refuses by name when they disagree.
##
## Bodies resolve in three steps, most specific first:
##   1. the SESSION's seat bodies -- the host-side body it holds for a joined
##      peer's claimed body id (`NetSession.bind_seat_body`/`seat_body_for_agent`).
##      A joined cast therefore resolves its caster through the peer -> body
##      mapping with no probe table at all;
##   2. `EntityService.get_entity` -- the host's one live registry;
##   3. `install_bodies()` -- a headless probe seam (the same shape
##      `NetAuthority.install` uses). Production never installs one.
## `apply(intent, session)` takes the host's session; a direct call without one
## skips the seat step and reads the registry/probe table.
##
## All THREE kinds resolve through the same door: damage, heal and control.
## `applied` is a SIGNED HEALTH DELTA -- damage positive, a mend negative by the
## amount it actually restored (a full-health mend is 0), control 0. That one
## sign convention is what lets the session settle a prediction with one rule:
## `host_applied - predicted` is a damage when positive and a heal when negative.
##
## Mana and cooldown are spent on the HOST when the shared door executes (a
## body that cannot pay refuses `cannot-cast`). The result therefore also
## carries the caster's post-cast `mana` and the skill's `cooldown` seconds
## remaining, so a joined client's readout settles to the host's numbers
## (`NetSession._settle_readback`) instead of its own prediction. A body with
## no mana property reports `-1` and the client leaves its own value alone; a
## skill with no cooldown door reports `-1.0` the same way.
##
## What this file does NOT hold: loot authority, or prediction reconciliation
## (the session owns that). Preload-only: no autoload, no class_name.
extends RefCounted

const SkillScript = preload("res://core/combat/skill.gd")

## The claim passed the band's ceiling, but the host's OWN bodies say the cast
## could not have touched its target. Distinct from `NetAuthority`'s
## `out-of-reach` (a claim past its band) because this one is measured, not
## claimed.
const REFUSE_REACH_MISMATCH: String = "reach-mismatch"


## Test seam: an id -> body table used ahead of `EntityService`. Empty in
## production.
static var _bodies: Dictionary = {}


## Install the bodies this host resolves against (probes only).
static func install_bodies(bodies: Dictionary) -> void:
	_bodies = bodies.duplicate()


## Drop the probe table and go back to `EntityService`.
static func clear_bodies() -> void:
	_bodies = {}


## Resolve one accepted intent against the host's world.
## Returns {ok, kind, applied, executed, targets_hit, skill_id, code, detail}.
## `applied` is a signed health delta (see the header). `ok == false` is a
## NAMED refusal and nothing was applied.
static func apply(intent: Dictionary, session = null) -> Dictionary:
	var kind: String = str(intent.get("kind", ""))
	if not NetAuthority.KINDS.has(kind):
		return _refusal(NetAuthority.REFUSE_UNKNOWN_KIND,
			"'%s' is not one of the authority's intent kinds" % kind)
	var skill_id: String = str(intent.get("skill_id", "")).strip_edges()
	if skill_id.is_empty():
		return _refusal(NetAuthority.REFUSE_NO_SKILL,
			"the intent names no skill record to resolve")
	# Resolve the service through the tree, not an autoload identifier: this
	# script is preloaded by script-mode tests, where the identifier does not
	# resolve at parse time.
	var data = Engine.get_main_loop().root.get_node_or_null("DataService")
	var schema = data.get_skill(skill_id) if data != null else null
	if schema == null:
		return _refusal(NetAuthority.REFUSE_NO_SKILL_RECORD,
			"no skill record '%s' is authored" % skill_id)
	var actor_id: String = str(intent.get("actor", ""))
	var actor = _body(actor_id, session)
	if actor == null or not is_instance_valid(actor):
		return _refusal(NetAuthority.REFUSE_ACTOR_NOT_LIVE,
			"the host holds no live body '%s'" % actor_id)
	# A mend mends its own caster and a taunt rings around it: those kinds name
	# the caster when the intent carries no target. A damage intent still needs
	# one -- it has nothing to hit otherwise.
	var target_id: String = str(intent.get("target", ""))
	if target_id.strip_edges().is_empty() and kind != NetAuthority.KIND_DAMAGE:
		target_id = actor_id
	var target = _body(target_id, session)
	if target == null or not is_instance_valid(target):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host holds no live body '%s'" % target_id)
	# Each kind has ONE door its shared execution needs. A body without it would
	# "succeed" while restoring nothing, so the refusal is named here instead.
	if kind == NetAuthority.KIND_DAMAGE and not target.has_method("take_damage"):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host's body '%s' has no damage door" % target_id)
	if kind == NetAuthority.KIND_HEAL and not target.has_method("heal"):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host's body '%s' has no heal door" % target_id)
	if kind == NetAuthority.KIND_CONTROL and not target.has_method("apply_status_effect"):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host's body '%s' has no status door" % target_id)
	var combat = Engine.get_main_loop().root.get_node_or_null("CombatSystem")
	if combat == null or not combat.has_method("apply_authoritative"):
		return _refusal(NetAuthority.REFUSE_NO_COMBAT,
			"this host has no CombatSystem to resolve the intent")
	var skill: Skill = SkillScript.from_schema(schema)
	# THE HOST'S OWN REACH, before anything executes. The shared door would
	# decline this cast on the same law (it calls `cast_refusal`, which calls
	# `reach_refusal`), but a decline is not an answer: it echoes `applied 0`
	# and the peer reads a silent whiff. Asking the law here turns that into a
	# named refusal whose words carry the measured distance.
	var reach_words: String = skill.reach_refusal(actor, target)
	if reach_words != "":
		return _refusal(REFUSE_REACH_MISMATCH,
			"the host's own bodies disagree with the claim: %s" % reach_words)
	var result: Dictionary = combat.apply_authoritative(actor, skill, target)
	if not bool(result.get("success", false)):
		# The intent was LEGAL (the judge said so); the host's own door declined
		# to execute it (no mana, a silenced body, a class/level gate). That is a
		# non-application, not a refusal: `applied` is 0, which settles a joined
		# prediction back to nothing, and the reason is reported, not fabricated
		# into a new refusal code the wire never defined.
		# The shared door answers `{reason: CODE, refusal: WORDS}`, so reading
		# `reason` alone reported a non-application as the bare code
		# (`cannot_cast`) and threw away the sentence a caller needs -- round 84
		# measured it: an out-of-reach cast echoed `detail: 'cannot_cast'` where
		# the door had said "Out of range (114.3 m).".
		return {"ok": true, "kind": kind, "applied": 0.0, "executed": false,
			"targets_hit": 0, "skill_id": skill_id, "code": "",
			"detail": str(result.get("refusal", result.get("reason", ""))),
			"mana": _caster_mana(actor), "cooldown": _skill_cooldown(skill)}
	var applied: float = 0.0
	var hits: int = 0
	match kind:
		NetAuthority.KIND_DAMAGE:
			applied = float(result.get("damage_dealt", 0.0))
			var struck: Variant = result.get("targets_hit", [])
			if struck is Array:
				hits = (struck as Array).size()
		NetAuthority.KIND_HEAL:
			# Negative by the amount the shared door ACTUALLY restored, so a
			# full-health mend settles to 0 instead of damaging the target.
			applied = -float(result.get("heal_applied", 0))
			hits = int(result.get("heal_targets", 0))
		NetAuthority.KIND_CONTROL:
			hits = int(result.get("control_targets", 0))
	return {"ok": true, "kind": kind, "applied": applied, "executed": true,
		"targets_hit": hits, "skill_id": skill_id, "code": "", "detail": "",
		"mana": _caster_mana(actor), "cooldown": _skill_cooldown(skill)}


static func _body(entity_id: String, session = null):
	if entity_id.strip_edges().is_empty():
		return null
	# The session's seat bodies come first: they ARE the host's answer for a
	# joined player, and a probe table must not be able to shadow it.
	if session != null and session.has_method("seat_body_for_agent"):
		var seated = session.seat_body_for_agent(entity_id)
		if seated != null:
			return seated
	var es = Engine.get_main_loop().root.get_node_or_null("EntityService")
	if es != null:
		var registered = es.get_entity(entity_id)
		if registered != null:
			return registered
	if _bodies.has(entity_id):
		return _bodies[entity_id]
	return null


## The caster's mana AFTER the door executed, or -1 when the body carries no
## mana (a probe or an enemy): -1 is the "leave the client's value alone"
## signal, never a zero that would look like a spend.
static func _caster_mana(actor) -> int:
	if actor != null and is_instance_valid(actor) and "current_mana" in actor:
		return int(actor.current_mana)
	return -1


## The skill's cooldown seconds remaining after the door executed, or -1.0
## when the skill has no cooldown door.
static func _skill_cooldown(skill) -> float:
	if skill != null and is_instance_valid(skill) and skill.has_method("get_cooldown_remaining"):
		return float(skill.get_cooldown_remaining())
	return -1.0


static func _refusal(code: String, detail: String) -> Dictionary:
	return {"ok": false, "kind": "", "applied": 0.0, "executed": false,
		"targets_hit": 0, "skill_id": "", "code": code, "detail": detail}
