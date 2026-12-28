## CombatSystem - Manages combat interactions, skills, and hit detection
## Free-form combat system inspired by RYL2
extends Node

const Skill = preload("res://core/combat/skill.gd")
const StatusEffect = preload("res://core/entities/status_effect.gd")
## Named collision bits (round 10): data/physics_layers/ LayerProfile.
const Layers = preload("res://core/schemas/layer_profile.gd")
# The MWo-style hit table: _apply_hit rolls it through the skill so
# miss/dodge/parry/block/crit all resolve in one place.
const CombatMath = preload("res://core/services/combat_math.gd")
# Entity is not an autoload (class_name only). The signal and
# method signatures here use `: Entity`, which requires Entity's
# class_name to be registered at parse time. Preloading it here
# guarantees that -- same idiom as the 27-call workaround before
# the autoload was removed.
const Entity = preload("res://core/entities/entity.gd")
# THE NET DOOR: a local body's targeted cast asks the intent law before it
# executes (the gate is armed by a live session, and the intent kind --
# damage, heal or control -- is derived from the skill). The gate script and
# its net session closure load on the first cast (T097), not at boot.
const SKILL_INTENT_GATE_PATH := "res://core/net/skill_intent_gate.gd"
signal skill_executed(caster: Entity, skill: Skill, targets: Array)
signal skill_hit(caster: Entity, target: Entity, skill: Skill, damage: int)
signal skill_missed(caster: Entity, skill: Skill)
## A cast the law refused, carrying the sentence a player must read. Untyped
## caster on purpose: the player body is a CharacterBody3D, not an Entity.
## Emitted by both cast doors, so one HUD listener can speak a refusal once.
signal skill_refused(caster, skill: Skill, code: String, message: String)
signal damage_dealt(damager: Entity, target: Entity, amount: int, skill: Skill)
signal entity_died(victim: Entity, killer: Entity)

var registered_entities: Dictionary = {}
var active_hitboxes: Array[HitboxData] = []
var combo_trackers: Dictionary = {}  # entity_id -> ComboTracker
## Skills with a cooldown still running (Skill -> true). Skill.execute hands
## each cast here; _process_cooldowns ticks them and drops the finished ones.
var _cooling_skills: Dictionary = {}

class HitboxData:
	# Entity.entity_id is a String; the old int type made every
	# create_hitbox() a runtime assignment error.
	var owner_id: String = ""
	var position: Vector3
	var size: float
	var skill: Skill
	var start_time: float
	var duration: float
	var team_id: int = 0
	var hit_entities: Array[String] = []  # Entity IDs already hit
	## Cap on bodies this hitbox may hit (0 = unlimited). A banded blast sets
	## it from the band so the mage's AoE is capped at epic and uncapped from
	## legendary up; every other hitbox leaves it 0 (the sweep's old behaviour).
	var max_hits: int = 0
	## Set once the sweep has run. `duration` is a WALL-CLOCK window (half the
	## animation), so a stalled frame could pass it entirely and the hitbox was
	## erased before its first sweep -- a swing that landed on nothing. A created
	## hitbox owes one sweep; only a hitbox that already swept may expire.
	var swept: bool = false

func _physics_process(_delta: float) -> void:
	_process_hitboxes(_delta)
	_process_combos(_delta)
	_process_cooldowns(_delta)

## SKILL COOLDOWNS

## Start ticking a skill's cooldown (called from Skill.execute, the one
## cooldown set point). Idempotent: a recast while cooling keeps one entry.
func track_cooldown(skill) -> void:
	if skill == null or not ("remaining_cooldown" in skill) or skill.remaining_cooldown <= 0.0:
		return
	_cooling_skills[skill] = true

func _process_cooldowns(delta: float) -> void:
	if _cooling_skills.is_empty():
		return
	var done: Array = []
	for skill in _cooling_skills:
		skill._physics_process(delta)
		if skill.remaining_cooldown <= 0.0:
			done.append(skill)
	for skill in done:
		_cooling_skills.erase(skill)

## ENTITY MANAGEMENT

## Registry accepts ANY combatant: Entity subclasses (Enemy, NPC) AND
## the live player (the player body, a CharacterBody3D). The old
## `entity: Entity` annotation made every player registration throw
## "not a subclass of the expected argument class" -- so the player was
## never in the hitbox sweep registry.
func register_entity(entity) -> void:
	if entity == null or not is_instance_valid(entity) or not ("entity_id" in entity):
		return
	registered_entities[entity.entity_id] = entity
	# Death hook: Entity subclasses emit died(killer); the player body
	# emits player_died(killer). Bind the victim so the re-emit carries
	# the full (victim, killer) pair either way.
	var death_signal := "died" if entity.has_signal("died") else "player_died"
	if entity.has_signal(death_signal):
		var cb := _on_entity_died.bind(entity)
		if not entity.is_connected(death_signal, cb):
			entity.connect(death_signal, cb)
	combo_trackers[entity.entity_id] = ComboTracker.new()

func unregister_entity(entity) -> void:
	if entity == null:
		return
	if "entity_id" in entity:
		registered_entities.erase(entity.entity_id)
		combo_trackers.erase(entity.entity_id)
	# Death paths can reach here after the node is already freed
	# (enemy self-unregisters in _on_died before queue_free); touching
	# a freed instance's signals segfaults, so validate first.
	if not is_instance_valid(entity):
		return
	var death_signal := "died" if entity.has_signal("died") else "player_died"
	if entity.has_signal(death_signal):
		var cb := _on_entity_died.bind(entity)
		if entity.is_connected(death_signal, cb):
			entity.disconnect(death_signal, cb)

func get_entity(entity_id: String):
	return registered_entities.get(entity_id)

## Signal arity: Entity.died / the player body's player_died emit the
## killer; the bound victim arrives second. Mismatching this used to
## break every death hook with "Method expected 2 argument(s), but
## called with 1". Untyped params: the killer may be the player body.
func _on_entity_died(killer, victim) -> void:
	entity_died.emit(victim, killer)

## SKILL EXECUTION

## The ONE shape of a refused cast: a stable code for machines, the sentence
## for the player, and the signal so a listener needs no polling.
##
## PUBLIC on purpose: round 90 logged this as an open defect because the player
## body and the screen-reader service both reached into it by its private name.
## A door every other door routes through is part of the contract, so it is
## named like one. There is no alias: a second name would be a second copy.
func refused(caster, skill, code: String, message: String) -> Dictionary:
	skill_refused.emit(caster, skill, code, message)
	return {"success": false, "reason": code, "refusal": message}

## A CORPSE MAY NOT CAST. `CombatComponent._can_execute_skill` already knew
## this, but neither cast door asked -- so a body at 0 health could swing on
## this side AND have the swing confirmed by the host. One law, both doors.
## Duck-typed on the body's own health surface (`is_dead()` on the player body,
## `is_alive()` on an entity, `health_component.is_dead()` as a fallback), so a
## probe body with NO health surface is not silently banned from casting.
const DEAD_CODE := "dead"
const DEAD_REFUSAL := "You cannot cast right now."

func dead_refusal(caster) -> String:
	if caster == null:
		return ""
	if caster.has_method("is_dead"):
		return DEAD_REFUSAL if bool(caster.is_dead()) else ""
	if caster.has_method("is_alive"):
		return "" if bool(caster.is_alive()) else DEAD_REFUSAL
	var hc = caster.get("health_component")
	if hc != null and hc.has_method("is_dead") and bool(hc.is_dead()):
		return DEAD_REFUSAL
	return ""

func execute_skill(caster: Node, skill: Skill, target: Node = null, ground_position: Vector3 = Vector3.ZERO) -> Dictionary:
	# Death first: a corpse is not on cooldown and has no mana problem, so any
	# later answer would be a lie about WHY the cast did not happen.
	var dead: String = dead_refusal(caster)
	if dead != "" and skill != null:
		return refused(caster, skill, DEAD_CODE, dead)

	# ONE gate, in words: the refusal the player would read is the answer the
	# cast door gives, so a silent `false` can no longer hide a reason.
	var refusal: String = skill.cast_refusal(caster, target) if skill != null else "You have no skill."
	if refusal != "":
		return refused(caster, skill, "cannot_cast", refusal)

	# A shot with a wall between the bodies is refused HERE, before the net
	# gate and before the host resolves it: one geometry law for every
	# caller (a player's bolt, an enemy's bolt, the host's authoritative
	# replay), never a second raycast at a call site.
	if shot_blocked(caster, skill, target):
		return {"success": false, "reason": LOS_REFUSAL, "targets_hit": [], "damage_dealt": 0}

	# THE NET DOOR: a live session judges this side's cast -- damage, mend or
	# control -- BEFORE anything executes. Offline play, another body's cast
	# and a skill the gate cannot route are NOT routed (the gate says so in
	# `skip`); a refusal stops the cast with the law's own code.
	var SkillIntentGate: Script = load(SKILL_INTENT_GATE_PATH)
	if SkillIntentGate == null:
		return {"success": false, "reason": "net-gate-missing", "targets_hit": [], "damage_dealt": 0}
	var gate: Dictionary = SkillIntentGate.gate(caster, skill, target)
	if not bool(gate.get("ok", true)):
		return {"success": false, "reason": str(gate.get("code", "net-refused")),
			"targets_hit": [], "net": gate}

	# Execute skill. Hitbox-family casts defer target-side effects:
	# the sweep's _apply_skill_effects owns DoT/CC on LANDED hits only
	# (skill.execute applying at cast AND the sweep applying per hit
	# used to double-apply both).
	var result := skill.execute(caster, target, ground_position, skill.hitbox_size > 0)
	# The verdict rides with the result, so a caller can tell an unrouted
	# offline cast from a judged one without reading the session.
	result["net"] = gate
	# A JOINED cast is prediction: record the amount it applied locally so the
	# host's later confirmation settles the target to the authoritative number
	# and a refusal can undo it. Host and offline casts record nothing.
	if bool(gate.get("pending", false)):
		SkillIntentGate.note_prediction(gate, target, result)

	if result.success:
		skill_executed.emit(caster, skill, result.targets_hit)

		# Track combo
		if "entity_id" in caster and caster.entity_id in combo_trackers:
			combo_trackers[caster.entity_id].record_skill(skill)

		# Create hitbox if applicable. Seed hit_entities with the primary
		# target when skill.execute already damaged it directly -- the
		# sweep must not hit it a second time.
		if skill.hitbox_size > 0:
			create_hitbox(caster, skill, target, ground_position, result.targets_hit)
			# ...and because the sweep SKIPS every body it seeded, the
			# target-side riders this cast DEFERRED -- control, DoT, teleport
			# and the authored debuffs -- would never land on the body the
			# cast actually hit. A damage skill's slow/bleed was therefore
			# inert on its primary target: a hitbox cast with no direct damage
			# (a grip) was seeded with nothing and worked, which is why the
			# defect hid. Re-run the rider pass for exactly the bodies the
			# sweep will skip, so the two paths stay complementary: no double
			# apply, no miss.
			for hit_body in result.targets_hit:
				if hit_body != null and is_instance_valid(hit_body):
					_apply_skill_effects(skill, caster, hit_body)

	return result

## The AUTHORITY door: execute an intent the host has ALREADY judged, with no
## second trip through the net gate. It is `execute_skill` minus the gate, so
## the host resolves a peer's cast with the same resources, cooldown, hit math
## and hitbox sweep a local cast uses -- one effect, not a parallel formula.
## `HostIntentResolver` is the only caller.
## LINE OF SIGHT: a ranged skill needs a clear ray between the bodies. The
## swing's own reach is the baseline -- a melee skill is never judged against
## geometry it does not cross -- and a self-cast is exempt. The mask is the
## world's own "solid" layer (props, walls, features), so this is the same
## geometry law props and players already collide with.
const LOS_MELEE_M := 3.0
const LOS_REFUSAL := "no-line-of-sight"


func shot_blocked(caster: Node, skill: Skill, target: Node) -> bool:
	if skill == null or caster == null or target == null:
		return false
	if float(skill.range) <= LOS_MELEE_M:
		return false
	if target == caster:
		return false
	if not (caster is Node3D) or not (target is Node3D):
		return false
	var a := caster as Node3D
	var b := target as Node3D
	if not a.is_inside_tree() or not b.is_inside_tree():
		return false
	var up: Vector3 = Skill.body_up(caster)
	var from: Vector3 = a.global_position + up * 1.0
	var to: Vector3 = b.global_position + up * 0.5
	var world: World3D = a.get_world_3d()
	if world == null:
		return false
	var space := world.direct_space_state
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = LayerProfile.layer_bit("solid")
	query.collide_with_areas = false
	return not space.intersect_ray(query).is_empty()


func apply_authoritative(caster: Node, skill: Skill, target: Node = null) -> Dictionary:
	if skill == null:
		return {"success": false, "reason": "no-skill", "damage_dealt": 0, "targets_hit": []}
	# The host asks the SAME dead question the local door asks, so a peer can
	# never be confirmed swinging from the grave.
	var dead: String = dead_refusal(caster)
	if dead != "":
		var corpse := refused(caster, skill, DEAD_CODE, dead)
		corpse["damage_dealt"] = 0
		corpse["targets_hit"] = []
		return corpse
	var refusal: String = skill.cast_refusal(caster, target)
	if refusal != "":
		var refused_result := refused(caster, skill, "cannot_cast", refusal)
		refused_result["damage_dealt"] = 0
		refused_result["targets_hit"] = []
		return refused_result
	if shot_blocked(caster, skill, target):
		return {"success": false, "reason": LOS_REFUSAL, "damage_dealt": 0, "targets_hit": []}
	# Deferral exists so a DAMAGE cast's CC/DoT lands only on a hit that actually
	# happened. A cast with no damage roll has no miss, so its authored control
	# lands at cast on the target the host resolved -- otherwise a pure snare
	# would depend on a sweep finding a body it already holds by name.
	var defers: bool = skill.hitbox_size > 0 and skill.get_damage_range().y > 0
	var result := skill.execute(caster, target, Vector3.ZERO, defers)
	if bool(result.get("success", false)) and skill.hitbox_size > 0:
		create_hitbox(caster, skill, target, Vector3.ZERO, result.get("targets_hit", []))
	return result


func create_hitbox(caster: Node, skill: Skill, target: Node, ground_position: Vector3, already_hit: Array = []) -> void:
	var hitbox := HitboxData.new()
	hitbox.owner_id = str(caster.entity_id) if "entity_id" in caster and caster.entity_id else ""
	hitbox.skill = skill
	hitbox.team_id = caster.team_id if "team_id" in caster else 0
	hitbox.hit_entities = []
	for node in already_hit:
		if node != null and is_instance_valid(node) and "entity_id" in node and node.entity_id != "":
			hitbox.hit_entities.append(str(node.entity_id))
	hitbox.start_time = Time.get_ticks_msec() / 1000.0
	hitbox.duration = skill.animation_duration * 0.5  # Hitbox active for half animation
	# A banded blast carries the band's target cap (1 at base/rare, 4 at epic,
	# 0/unlimited from legendary up). The cap applies at EVERY tier so the band's
	# promise -- single-target until epic -- actually holds; an unbanded hitbox
	# leaves it 0 and keeps the sweep's old uncapped behaviour.
	hitbox.max_hits = skill.blast_max_targets if (skill.blast_band and skill.get_damage_range().y > 0) else 0

	# Calculate hitbox position
	if skill.is_ground_targeted and ground_position != Vector3.ZERO:
		hitbox.position = ground_position
	elif target:
		hitbox.position = target.global_position
	else:
		# Position in front of caster
		# Facing + up from the body's own frame (the globe body's up is the
		# planet radial and its root never turns; see Skill.body_facing).
		var forward: Vector3 = Skill.body_facing(caster)
		hitbox.position = caster.global_position + forward * skill.hitbox_offset.z + Skill.body_up(caster) * skill.hitbox_offset.y

	hitbox.size = skill.aoe_radius if skill.aoe_radius > 0 else skill.hitbox_size

	active_hitboxes.append(hitbox)

func _process_hitboxes(_delta: float) -> void:
	var current_time := Time.get_ticks_msec() / 1000.0

	for hitbox in active_hitboxes:
		# Check if hitbox expired -- but never before its first sweep (see
		# HitboxData.swept: an overdue hitbox is still owed one).
		var overdue := current_time - hitbox.start_time > hitbox.duration
		if overdue and hitbox.swept:
			active_hitboxes.erase(hitbox)
			continue

		# Find entities in hitbox
		var hit_entities := get_entities_in_hitbox(hitbox)

		for entity in hit_entities:
			# A banded blast caps its ring: once the hit count reaches the band's
			# target cap, stop (0 = unlimited, the sweep's default). hit_entities
			# is seeded with the primary target, so the cap counts it.
			if hitbox.max_hits > 0 and hitbox.hit_entities.size() >= hitbox.max_hits:
				break
			# Check if already hit
			if entity.entity_id in hitbox.hit_entities:
				continue

			# The caster must never be hit by their own hitbox.
			if hitbox.owner_id != "" and entity.entity_id == hitbox.owner_id:
				continue

			# Check team (no friendly fire)
			if entity.team_id == hitbox.team_id and hitbox.team_id != 0:
				continue

			# Party members never hurt each other either. The team row above
			# cannot speak for a dungeon party: a hero body's team_id is 0
			# (no arena side), so the DPS's Whirlwind ring and the tank's Taunt
			# used to splash their own party.
			if _party_blocks_hit(hitbox, entity):
				continue

			# Check if already dead
			if not _is_alive(entity):
				continue

			# Apply hit
			hitbox.hit_entities.append(entity.entity_id)
			_apply_hit(hitbox, entity)

		hitbox.swept = true

func get_entities_in_hitbox(hitbox: HitboxData) -> Array:
	var entities_in_range: Array = []
	# A ROOM IS THE WHOLE OF THE FIGHT: a sweep must not select a body standing
	# in ANOTHER room on the same floor line. The damage door would refuse the
	# blow, but selecting it first would report a landed hit for a hit that
	# never lands. The one static read, not a second copy of the room law.
	var caster = get_entity(str(hitbox.owner_id)) if hitbox.owner_id != "" else null

	for entity_id in registered_entities:
		var entity = registered_entities[entity_id]

		if not is_instance_valid(entity):
			continue
		# Entities torn out of the tree (scene-change race) have no valid
		# transform: skip them instead of throwing every physics tick.
		if entity is Node3D and not entity.is_inside_tree():
			continue

		if caster != null and Entity.room_damage_blocks(entity, caster):
			continue
		if entity.global_position.distance_to(hitbox.position) <= hitbox.size:
			entities_in_range.append(entity)

	return entities_in_range

## Alive check across the two combatant families: Entity subclasses
## expose is_alive(); the player body (CharacterBody3D) exposes
## is_dead(). The old direct is_alive() call threw on the player.
func _is_alive(node) -> bool:
	if node.has_method("is_alive"):
		return node.is_alive()
	if node.has_method("is_dead"):
		return not node.is_dead()
	return is_instance_valid(node)

## Is `entity` in the same PartyService party as the hitbox's owner?
## Duck-typed through /root/PartyService so a bench with no service (or a
## non-player body, which has no party) is unchanged.
func _party_blocks_hit(hitbox: HitboxData, entity) -> bool:
	if hitbox == null or hitbox.owner_id == "" or entity == null or not is_instance_valid(entity):
		return false
	if not ("entity_id" in entity):
		return false
	var eid: String = str(entity.entity_id)
	if eid == "" or eid == hitbox.owner_id:
		return false
	var ps: Node = get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("get_player_party"):
		return false
	var mine: Dictionary = ps.get_player_party(hitbox.owner_id)
	if mine.is_empty():
		return false
	var pid: String = str(mine.get("id", ""))
	if pid == "":
		return false
	var theirs: Dictionary = ps.get_player_party(eid)
	return not theirs.is_empty() and str(theirs.get("id", "")) == pid

func _apply_hit(hitbox: HitboxData, target) -> void:
	var caster = get_entity(str(hitbox.owner_id)) if hitbox.owner_id != "" else null

	# A skill with NO damage payload (a taunt, a guard, a rally, a heal cast
	# on an ally) still sweeps for its effects, but it deals NO damage.
	# calculate_damage adds the caster's attack power unconditionally, so a
	# zero-band hitbox used to hit every body in reach for it: the tank's
	# Taunt dealt 40 to its own healer, its DPS and the boss, and the healer's
	# Renew hit the tank it was mending for 40.
	var deals_damage: bool = false
	var damage: int = 0
	var outcome: Dictionary = {}
	if caster and hitbox.skill != null and hitbox.skill.get_damage_range().y > 0:
		deals_damage = true
		# Calculate and apply damage through the hit table. calculate_damage
		# runs the MWo roll (miss/dodge/parry/block/crit) and returns 0 on
		# miss-family outcomes.
		damage = hitbox.skill.calculate_damage(caster, target)
		outcome = hitbox.skill._last_hit_result

	# No damage payload, no roll to whiff: the sweep lands its effects.
	var is_whiff := deals_damage and CombatMath.is_whiff(int(outcome.get("hit_result", CombatMath.HitResult.HIT)))

	if not is_whiff and deals_damage:
		# Crit flag rides with the hit: Enemy/Entity.take_damage forwards it
		# onto EventHub.damage_dealt so the HUD can style the number. The
		# skill's damage_type picks armor vs resist on the target.
		target.take_damage(damage, caster, hitbox.skill.damage_type, hitbox.skill._last_was_crit)

	if deals_damage:
		# The HUD bridge turns whiffs into Miss/Dodge/Parry floats and landed
		# blocks into partial-damage floats. Emitted for both outcomes.
		EventHub.hit_resolved.emit(caster, target, outcome, hitbox.skill, damage)

		# Emit signals (the landed-hit path only; the miss leg now gets
		# its own announcement -- skill_missed had zero emitters for the
		# whole scaffolding era while CombatLog.log_miss sat waiting).
		if caster and not is_whiff:
			skill_hit.emit(caster, target, hitbox.skill, damage)
			damage_dealt.emit(caster, target, damage, hitbox.skill)
		elif caster:
			skill_missed.emit(caster, hitbox.skill)

	# Apply additional effects from skill (landed hits only: a stunned
	# target should not eat CC off a dodged swing)
	if not is_whiff:
		_apply_skill_effects(hitbox.skill, caster, target)

## Untyped caster/target: the player body (CharacterBody3D) is a valid
## caster/target family; Entity annotations threw on every real swing.
## DoT/CC application routes through the skill's own appliers (the
## same construction skill.execute uses) so both paths stay identical.
func _apply_skill_effects(skill: Skill, caster, target) -> void:
	if target == null or not target.has_method("apply_status_effect"):
		return
	# Apply DoT if skill has duration
	if skill.is_dot:
		skill.applyDoT(caster, target)

	# A banded CONTROL cast fans its ring out ONCE (on the first landed hit),
	# so every hostile in reach is covered exactly once and a dodged swing
	# covers nobody. A banded GUARD already ran at cast (ally-support does not
	# wait on a hit), so the sweep must not re-apply its buffs.
	# A banded control rides the control table at EVERY rung (see Skill.execute):
	# the base row's cap is 1, so a normal body's authored grip controls one
	# body while an elite's fans to its band's ring and cap.
	var banded_control: bool = skill.scope_bands and skill._has_control_payload()
	if banded_control:
		if not skill._banded_fx_done:
			skill.apply_banded_control(caster, target, Vector3.ZERO)
			skill._banded_fx_done = true
	elif not skill.has_guard_payload():
		# Apply CC effects
		if skill.crowd_control_type != "":
			skill.applyCrowdControl(caster, target, Vector3.ZERO)
		# A taunt on a hitbox cast locks aggro off a landed hit.
		if skill.taunt_targets:
			skill.applyTaunt(caster)

		# Apply authored buff/debuff status effects on the landed hit (the
		# hitbox family defers them here so a miss lands nothing).
		if not skill.status_effects.is_empty():
			skill.applyStatusEffects(caster, target)

	# Apply movement effects (caster-side)
	if skill.teleport_distance > 0:
		_apply_teleport(caster, target, skill)

func _apply_teleport(caster, _target, skill: Skill) -> void:
	caster.global_position += Skill.body_facing(caster) * skill.teleport_distance

## COMBO SYSTEM

func _process_combos(_delta: float) -> void:
	for entity_id in combo_trackers:
		# ComboTracker is a RefCounted inner class, NOT a Node; the old
		# `Node` annotation failed every physics frame with
		# "Trying to assign value of type 'RefCounted' to a variable of type 'Node'".
		var tracker: ComboTracker = combo_trackers[entity_id]
		tracker._physics_process(_delta)

func get_combo_count(entity_id: String) -> int:
	if entity_id in combo_trackers:
		return combo_trackers[entity_id].combo_count
	return 0

func can_combo(entity_id: String, skill: Skill) -> bool:
	if entity_id in combo_trackers:
		return combo_trackers[entity_id].can_combo(skill)
	return true

## GROUND TARGETING

func get_ground_target_position(caster: Node, direction: Vector2, max_range: float) -> Vector3:
	# Raycast to ground
	var from: Vector3 = caster.global_position + Vector3.UP * 2
	var to: Vector3 = caster.global_position + Vector3(direction.x, 0, direction.y) * max_range

	var space_state: PhysicsDirectSpaceState3D = caster.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_bodies = true
	query.collision_mask = Layers.group_mask("world")  # World layers

	var result: Dictionary = space_state.intersect_ray(query)

	if result:
		return result.position

	# Fallback if no ground hit
	return caster.global_position + Vector3(direction.x, 0, direction.y) * max_range

## UTILITY

func calculate_damage_output(attacker, skill: Skill) -> int:
	if not skill:
		return 0
	return skill.calculate_damage(attacker, null)

## ComboTracker - Tracks skill combos
class ComboTracker:
	var combo_count: int = 0
	var last_skill_time: float = 0.0
	var last_skill: Skill = null
	var combo_history: Array[String] = []

	func record_skill(skill: Skill) -> void:
		var current_time := Time.get_ticks_msec() / 1000.0

		# The previous skill owns the chain window, so an authored
		# combo_window reaches the tracker instead of a second constant.
		var window := float(last_skill.combo_window) if last_skill != null else 2.0
		if current_time - last_skill_time < window and last_skill != null:
			# Check if skill can chain
			if skill.skill_id in last_skill.combo_chain:
				combo_count += 1
			else:
				combo_count = 1  # Reset combo
		else:
			combo_count = 1

		last_skill = skill
		last_skill_time = current_time

		# Track history (keep last 5)
		combo_history.append(skill.skill_id)
		if combo_history.size() > 5:
			combo_history.pop_at(0)

	func can_combo(skill: Skill) -> bool:
		if last_skill == null:
			return true
		return skill.skill_id in last_skill.combo_chain

	func _physics_process(_delta: float) -> void:
		var current_time := Time.get_ticks_msec() / 1000.0
		var window := float(last_skill.combo_window) if last_skill != null else 2.0
		if current_time - last_skill_time > window:
			combo_count = 0
