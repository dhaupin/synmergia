## test_dead_cannot_cast.gd - a corpse may not cast, on either door.
##
## `CombatComponent._can_execute_skill` checked death, but neither cast door
## of `CombatSystem` did: `execute_skill` judged the skill's own gate (cooldown,
## costs, level, class, range) and `apply_authoritative` replayed the same, so a
## body at 0 health could still swing locally AND have that swing confirmed by
## the host. This gate pins the one dead law:
##
##   - both doors refuse a dead body with the same code and the same words,
##   - the refusal rides the existing `skill_refused` signal once per door,
##   - a corpse deals no damage and reports no bodies hit,
##   - a live body still casts, and a body with NO health surface at all (a
##     bare probe) is not silently banned -- the law is duck-typed, so every
##     existing test body keeps working.
##
##   bash scripts/godot_test_runner.sh test_dead_cannot_cast
##
## Exit 0 = all pass.
extends SceneTree

const SkillScript = preload("res://core/combat/skill.gd")

var _pass := 0
var _fail := 0


## A player-shaped body: `is_dead()` on the body itself.
class PlayerBody extends Node3D:
	var entity_id := "dead_probe_player"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 100
	var current_stamina := 100.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	var downed := false
	func is_dead() -> bool:
		return downed


## An entity-shaped body: `is_dead` is a FIELD and `is_alive()` is the method.
class EntityBody extends Node3D:
	var entity_id := "dead_probe_entity"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 100
	var current_stamina := 100.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	var is_dead := false
	func is_alive() -> bool:
		return not is_dead and current_health > 0


## A health surface carried as a component, like the player body.
class Heart extends Resource:
	var stopped := false
	func is_dead() -> bool:
		return stopped


class ComponentBody extends Node3D:
	var entity_id := "dead_probe_component"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 100
	var current_stamina := 100.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}
	var health_component: Heart = Heart.new()


## A bare probe body: no health surface at all. Must stay castable.
class PlainBody extends Node3D:
	var entity_id := "dead_probe_plain"
	var level := 1
	var character_class := "human_warrior"
	var current_mana := 100
	var current_stamina := 100.0
	var current_health := 100
	var status_effects: Array = []
	var stats := {}


class Target extends Node3D:
	var entity_id := "dead_probe_target"
	var health := 100
	var is_dead := false
	func is_alive() -> bool:
		return health > 0
	func take_damage(amount: int, _source = null, _type := "physical", _crit := false) -> int:
		health -= amount
		return amount


func _initialize() -> void:
	await process_frame
	await _run()
	print("DeadCannotCast: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _fresh() -> Skill:
	var sk := SkillScript.new()
	sk.skill_id = "dead_probe_skill"
	sk.skill_type = SkillScript.SkillType.MELEE
	sk.range = 5.0
	sk.damage = 0
	return sk


func _run() -> void:
	var cs := root.get_node_or_null("CombatSystem")
	_assert(cs != null, "CombatSystem is present")
	if cs == null:
		return

	var target := Target.new()
	target.global_position = Vector3(1, 0, 0)
	root.add_child(target)

	# --- 1. A dead player body is refused by the LOCAL door ---------------
	var player := PlayerBody.new()
	player.downed = true
	root.add_child(player)
	await process_frame

	var spoken: Array = []
	var listener := func(_caster, _skill, code, message): spoken.append([code, message])
	cs.skill_refused.connect(listener)

	var local: Dictionary = cs.execute_skill(player, _fresh(), target)
	_assert(not bool(local.get("success", true)), "a corpse's local cast does not succeed: %s" % str(local))
	_assert(str(local.get("reason", "")) == "dead", "the local door answers the stable code 'dead': %s" % str(local.get("reason", "")))
	_assert(str(local.get("refusal", "")) == "You cannot cast right now.",
		"the local door speaks the words: %s" % str(local.get("refusal", "")))
	_assert(spoken.size() == 1, "one refusal, one signal from the local door (%d)" % spoken.size())

	# --- 2. The SAME dead body is refused by the AUTHORITY door ----------
	var host: Dictionary = cs.apply_authoritative(player, _fresh(), target)
	_assert(not bool(host.get("success", true)), "the host refuses a corpse: %s" % str(host))
	_assert(str(host.get("reason", "")) == "dead", "the authority door answers the same code: %s" % str(host.get("reason", "")))
	_assert(str(host.get("refusal", "")) == str(local.get("refusal", "")),
		"both doors speak the same words: local '%s' host '%s'" % [str(local.get("refusal", "")), str(host.get("refusal", ""))])
	_assert(int(host.get("damage_dealt", -1)) == 0, "the host reports no damage from a corpse")
	_assert(host.get("targets_hit", [1]).is_empty(), "the host reports no bodies hit by a corpse")
	_assert(spoken.size() == 2, "the authority door signals its own refusal (%d)" % spoken.size())

	# --- 3. A corpse takes no hit ---------------------------------------
	_assert(target.health == 100, "the corpse's cast dealt no damage (target %d/100)" % target.health)

	cs.skill_refused.disconnect(listener)

	# --- 4. An entity-shaped body at 0 health is refused too -------------
	var entity := EntityBody.new()
	entity.current_health = 0
	root.add_child(entity)
	await process_frame
	var zero: Dictionary = cs.execute_skill(entity, _fresh(), target)
	_assert(not bool(zero.get("success", true)), "an entity at 0 health cannot cast")
	_assert(str(zero.get("reason", "")) == "dead", "an entity at 0 health answers the dead code")

	# --- 5. A health surface on a component is honoured -----------------
	var comp := ComponentBody.new()
	comp.health_component.stopped = true
	root.add_child(comp)
	await process_frame
	var comp_door: Dictionary = cs.apply_authoritative(comp, _fresh(), target)
	_assert(not bool(comp_door.get("success", true)), "a stopped health component refuses the cast")
	_assert(str(comp_door.get("reason", "")) == "dead", "the component shape answers the dead code")

	# --- 6. A live body still casts, on both doors ----------------------
	var live := PlayerBody.new()
	root.add_child(live)
	await process_frame
	var good: Dictionary = cs.execute_skill(live, _fresh(), target)
	_assert(bool(good.get("success", false)), "a live body still casts locally: %s" % str(good))
	_assert(not good.has("refusal"), "a legal cast carries no refusal key")
	var good_host: Dictionary = cs.apply_authoritative(live, _fresh(), target)
	_assert(bool(good_host.get("success", false)), "a live body is still confirmed by the host: %s" % str(good_host))

	# --- 7. Negative control: a body with no health surface still casts -
	var plain := PlainBody.new()
	root.add_child(plain)
	await process_frame
	var bare: Dictionary = cs.execute_skill(plain, _fresh(), target)
	_assert(bool(bare.get("success", false)),
		"a probe body with no health surface is NOT banned from casting: %s" % str(bare))
	_assert(not bare.has("refusal"), "and it carries no refusal")

	# --- 8. The dead law is one read, exposed for a caller --------------
	_assert(str(cs.dead_refusal(player)) == "You cannot cast right now.", "dead_refusal names the dead body")
	_assert(str(cs.dead_refusal(live)) == "", "dead_refusal clears a live body")
	_assert(str(cs.dead_refusal(plain)) == "", "dead_refusal clears a body with no health surface")
	_assert(str(cs.dead_refusal(null)) == "", "dead_refusal answers a null body without a crash")

	# --- 9. A caster with no skill is still 'no skill', not 'dead' ------
	var skill_less: Dictionary = cs.apply_authoritative(player, null, target)
	_assert(str(skill_less.get("reason", "")) == "no-skill", "a null skill keeps its own code: %s" % str(skill_less.get("reason", "")))

	player.queue_free()
	live.queue_free()
	entity.queue_free()
	comp.queue_free()
	plain.queue_free()
	target.queue_free()


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("  PASS: %s" % msg)
	else:
		_fail += 1
		print("  FAIL: %s" % msg)
