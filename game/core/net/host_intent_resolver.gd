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
## whose target it does not hold or cannot damage (`target-not-live`), or a host
## with no combat door (`no-combat`). A host that cannot resolve an intent says
## so and applies nothing.
##
## Bodies resolve through `EntityService.get_entity` -- the host's one registry.
## A headless probe whose bodies are not Entity instances installs its own
## table with `install_bodies()` (the same test seam `NetAuthority.install`
## uses); production never installs one.
##
## What this file does NOT hold: heal/control application (a non-damage intent
## is accepted and resolved on its own rail, reported as `applied: 0`), loot
## authority, mana or cooldown authority, or prediction reconciliation (the
## session owns that). Preload-only: no autoload, no class_name.
extends RefCounted

const SkillScript = preload("res://core/combat/skill.gd")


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
## Returns {ok, applied, executed, targets_hit, skill_id, code, detail}.
## `ok == false` is a NAMED refusal and nothing was applied.
static func apply(intent: Dictionary) -> Dictionary:
	var kind: String = str(intent.get("kind", ""))
	if kind != NetAuthority.KIND_DAMAGE:
		# A mend or a taunt is authorized but not applied on this rail yet;
		# saying so is the honest answer, not a silent zero.
		return {"ok": true, "applied": 0.0, "executed": false, "targets_hit": 0,
			"skill_id": str(intent.get("skill_id", "")), "code": "", "detail":
			"the authority applies damage intents; '%s' resolves on its own rail" % kind}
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
	var actor = _body(actor_id)
	if actor == null or not is_instance_valid(actor):
		return _refusal(NetAuthority.REFUSE_ACTOR_NOT_LIVE,
			"the host holds no live body '%s'" % actor_id)
	var target_id: String = str(intent.get("target", ""))
	var target = _body(target_id)
	if target == null or not is_instance_valid(target):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host holds no live body '%s'" % target_id)
	if not target.has_method("take_damage"):
		return _refusal(NetAuthority.REFUSE_TARGET_NOT_LIVE,
			"the host's body '%s' has no damage door" % target_id)
	var combat = Engine.get_main_loop().root.get_node_or_null("CombatSystem")
	if combat == null or not combat.has_method("apply_authoritative"):
		return _refusal(NetAuthority.REFUSE_NO_COMBAT,
			"this host has no CombatSystem to resolve the intent")
	var skill: Skill = SkillScript.from_schema(schema)
	var result: Dictionary = combat.apply_authoritative(actor, skill, target)
	var applied: float = 0.0
	var hits: Variant = result.get("targets_hit", [])
	if bool(result.get("success", false)) and hits is Array and not (hits as Array).is_empty():
		applied = float(result.get("damage_dealt", 0.0))
	return {"ok": true, "applied": applied, "executed": bool(result.get("success", false)),
		"targets_hit": (hits as Array).size() if hits is Array else 0,
		"skill_id": skill_id, "code": "", "detail": ""}


static func _body(entity_id: String):
	if entity_id.strip_edges().is_empty():
		return null
	if _bodies.has(entity_id):
		return _bodies[entity_id]
	var es = Engine.get_main_loop().root.get_node_or_null("EntityService")
	if es == null:
		return null
	return es.get_entity(entity_id)


static func _refusal(code: String, detail: String) -> Dictionary:
	return {"ok": false, "applied": 0.0, "executed": false, "targets_hit": 0,
		"skill_id": "", "code": code, "detail": detail}
