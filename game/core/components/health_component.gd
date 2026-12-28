## HealthComponent - HP management and death handling
## Attached to entities that have health
extends Node
class_name HealthComponent
const Item = preload("res://core/schemas/item.gd")
const StatId = preload("res://core/schemas/stat_id.gd")
const CombatMath = preload("res://core/services/combat_math.gd")
const Corpse = preload("res://scenes/entities/corpse.gd")

func _party() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PartyService")) if tree and tree.root else null

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _lock_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerLockService")) if tree and tree.root else null

func _follow_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FollowService")) if tree and tree.root else null

func _respawn_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("RespawnService")) if tree and tree.root else null

func _hub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null


## Runtime autoload lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _notif() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null


signal health_changed(current: int, maximum: int, delta: int)
signal health_depleted()
signal died(killer: Entity)
signal resurrecting(respawn_time: float)
signal respawned()

@export var max_health: int = 100
@export var base_health: int = 100

var current_health: int
var _is_dead: bool = false
var _respawn_timer: float = 0.0
var _respawn_time: float = 10.0
var _bind_position: Vector3 = Vector3.ZERO
var _killer: Node3D = null
# Service-aware death handling: _respawn_svc() owns the respawn cycle
# (modes, delays, positions) for entities that registered with it
# (players). While _death_hold is set, the built-in auto-respawn timer
# below is suspended so the UI/service decides when and where the
# entity comes back. Entities without an entity_id (plain stubs) keep
# the legacy self-timer behavior.
var _death_hold: bool = false
# Set once a service-driven respawn has executed; keeps the legacy
# timer from ever re-firing for this death.
var _service_respawn: bool = false

func _ready() -> void:
	current_health = max_health

	# Connect death notification to EventBus
	health_depleted.connect(_on_health_depleted)
	_sync_process()


## T103 idle ticker: this component only needs a frame tick while the legacy
## respawn timer counts down (dead, not held for the respawn service) or a
## self-rez cooldown runs. Everything else is event-driven (TickService owns
## regen), so an idle component sleeps and wakes from its own state writers.
func _needs_tick() -> bool:
	return (_is_dead and not _death_hold and not _service_respawn) or _self_rez_cooldown > 0.0


func _sync_process() -> void:
	set_process(_needs_tick())

func _on_health_depleted() -> void:
	var entity: Node3D = get_parent()
	var killer_name := ""
	var killer_type := "monster"

	if _killer:
		killer_name = _killer.display_name
		if _killer is PlayerBase:
			killer_type = "player"
		elif "faction_id" in _killer and "faction_id" in entity and _killer.faction_id != entity.faction_id:
			killer_type = "pvp"

	if _notif():
		_notif().notify_death(entity.entity_id, killer_name, killer_type)

		# Notify party members. get_party_id was a phantom guard (no entity
		# declares it), so this whole leg never ran; resolve the party
		# through PartyService like every other caller (kill_rewards,
		# loot_rules) instead.
		var ps := _party()
		if ps and ps.has_method("get_player_party") and "entity_id" in entity:
			var party: Dictionary = ps.get_player_party(entity.entity_id)
			for member_id in party.get("members", []):
				if member_id != entity.entity_id:
					_notif().notify_party_member_died(member_id, entity.display_name, killer_name)

## Take damage
func take_damage(amount: int, source = null, damage_type: String = "physical", is_crit: bool = false) -> int:
	if _is_dead:
		return 0
	# THE TIMED SHIELD A SERVICE GRANTS (a respawn, a safe zone, a room's entry
	# grace). A player body's real door is THIS component, not Entity.
	# take_damage, so the read is here as well; the predicate is ONE function.
	if Entity.service_shield_blocks(get_parent(), source):
		return 0
	# A ROOM IS THE WHOLE OF THE FIGHT (the same static read the body door takes).
	if Entity.room_damage_blocks(get_parent(), source):
		return 0

	# GENERAL POWER SCALING: the world's level law lands at the terminal
	# receiver, so every path (hit table, projectile, DoT, trap) scales
	# against the defender. Instance-normalized fighters bypass it.
	amount = CombatMath.apply_level_power(amount, source, get_parent())
	if amount <= 0:
		return 0

	# Status-effect payloads on the owner body (the player is not an Entity, so
	# Entity.take_damage's reads never see it): invincibility negates the hit,
	# active shield pools soak what remains before it reaches health.
	var owner_body = get_parent()
	if owner_body != null and "status_effects" in owner_body:
		for effect in owner_body.status_effects:
			if "is_invincible" in effect and effect.is_invincible:
				return 0
		var before_shields: int = amount
		for effect in owner_body.status_effects:
			if amount <= 0:
				break
			if effect.has_method("absorb_damage"):
				amount = effect.absorb_damage(amount)
		_announce_absorb(before_shields - amount, source, damage_type)
		if amount <= 0:
			return 0

	# Check for interrupt (before applying damage). Owner may be any
	# combatant (Enemy, the player body); components are optional.
	var entity: Node3D = get_parent()
	if entity != null and "combat_component" in entity and entity.combat_component != null:
		entity.combat_component.on_damage_taken(amount, source, damage_type)

	# Shared percentage mitigation. Player armor is the flat equipment sum;
	# both stat multipliers and flat damage_reduction feed the same curve as
	# enemies and bare Entities, so armor can never be flat subtraction here.
	var armor: float = 0.0
	if entity != null and "inventory_component" in entity and entity.inventory_component != null:
		armor = float(entity.inventory_component.get_equipment_armor())
	elif entity != null and entity.has_method("get_magic_resistance") \
			and (damage_type == "magical" or damage_type == "magic"):
		armor = float(entity.get_magic_resistance())
	elif entity != null and entity.has_method("get_defense"):
		armor = float(entity.get_defense())
	var defense_multiplier: float = 1.0
	var armor_multiplier: float = 1.0
	var flat: float = 0.0
	if entity != null and "stats" in entity:
		defense_multiplier = float(entity.stats.get("defense_multiplier", 1.0))
		armor_multiplier = float(entity.stats.get("armor_multiplier", 1.0))
		flat = float(entity.stats.get("damage_reduction", 0.0))
	var defender_level: int = 1
	if entity != null and "level" in entity:
		defender_level = int(entity.get("level"))
	var attacker_level: int = defender_level
	if source != null and "level" in source:
		attacker_level = int(source.get("level"))
	var power_normalized: bool = CombatMath.is_power_normalized(entity) \
			or CombatMath.is_power_normalized(source)
	var school_resist: float = CombatMath.school_resist_for(entity, damage_type)
	var actual_damage: int = CombatMath.calculate_mitigation(
		amount, armor, attacker_level, defender_level,
		defense_multiplier, armor_multiplier, flat, power_normalized, school_resist)

	# WHAT THE BODY ACTUALLY LOST is the answer (round 91). `actual_damage` is
	# what the mitigation curve produced and the health bar clamps at zero, so
	# an overkill must never be reported as a debt. This is the door the player
	# body and every NPC route through (PlayerBase.take_damage returns it).
	var health_before: int = current_health
	current_health = max(0, current_health - actual_damage)
	var applied_to_health: int = health_before - current_health
	health_changed.emit(current_health, max_health, -actual_damage)

	# Emit combat events
	var hub := _hub()
	if hub: hub.emit_signal("damage_dealt", source, get_parent(), actual_damage, damage_type, is_crit)

	# Reflect a fraction of the landed hit back to the attacker (skipped for
	# the reflected school itself, which breaks a two-barrier ping-pong).
	if damage_type != StatId.REFLECT_SCHOOL:
		_apply_damage_reflect(entity, source, actual_damage)

	if current_health <= 0:
		die(source)

	return applied_to_health

## Deal `fraction` of `damage` back to `source`. Mirror of
## Entity._apply_damage_reflect: the player body is not an Entity, so its
## reflect reads the same stats key through the same clamp.
func _apply_damage_reflect(entity, source, damage: int) -> void:
	if entity == null or source == null or source == entity or damage <= 0:
		return
	if not ("stats" in entity):
		return
	var fraction: float = clampf(float(entity.stats.get("damage_reflect", 0.0)), 0.0, StatId.MAX_DAMAGE_REFLECT)
	if fraction <= 0.0:
		return
	var back: int = int(float(damage) * fraction)
	if back <= 0 or not is_instance_valid(source):
		return
	if source.has_method("take_damage"):
		source.take_damage(back, entity, StatId.REFLECT_SCHOOL)

## Tell the HUD a shield pool took `absorbed` (see Entity._announce_absorb).
## The player body is not an Entity, so the component speaks for itself.
func _announce_absorb(absorbed: int, source, damage_type: String) -> void:
	if absorbed <= 0:
		return
	var hub := _hub()
	if hub and hub.has_signal("damage_absorbed"):
		hub.emit_signal("damage_absorbed", source, get_parent(), absorbed, damage_type)

## Heal
func heal(amount: int, source: Entity = null) -> int:
	if _is_dead:
		return 0

	var actual_heal: int = min(amount, max_health - current_health)
	current_health += actual_heal
	health_changed.emit(current_health, max_health, actual_heal)
	# HUD feed: heal floats + combat-log lines. Zero-heals (full HP)
	# stay silent to avoid regen spam.
	if actual_heal > 0:
		var hub := _hub()
		if hub: hub.emit_signal("heal_dealt", source, get_parent(), actual_heal)

	return actual_heal

## Get percentage health
func get_health_percent() -> float:
	if max_health <= 0:
		return 0.0
	return float(current_health) / float(max_health)

## Is entity dead?
func is_dead() -> bool:
	return _is_dead


## Revive where we stand (no respawn-location change). Clears the dead
## flag and restores full health. _respawn_svc() drives the full
## respawn flow; this lightweight variant is for in-place revives and
## drivers that need a live entity without a respawn cycle.
func revive_in_place() -> void:
	if not _is_dead and current_health > 0:
		return
	_is_dead = false
	_killer = null
	current_health = max_health
	_sync_process()

## Die
func die(killer: Node3D = null) -> void:
	if _is_dead:
		return

	_is_dead = true
	_killer = killer
	current_health = 0

	# Stop all combat state
	var entity: Node3D = get_parent()
	if entity != null and "combat_component" in entity and entity.combat_component != null:
		entity.combat_component.interrupt()

	# SECURITY: Cancel any active locks on death
	if entity.entity_id and _lock_svc():
		_lock_svc().cancel_on_death(entity.entity_id)
		# Also cancel follow
		if _follow_svc():
			_follow_svc().cancel_all_for_player(entity.entity_id)

	# Create corpse
	_create_corpse(killer)

	health_depleted.emit()
	var hub := _hub()
	if hub: hub.emit_signal("entity_died", entity, killer, null)

	# Emit player-specific signals
	if entity is PlayerBase:
		if hub: hub.emit_signal("player_died", entity, killer)

	# Emit entity killed (for kill streak tracking)
	if killer:
		if hub: hub.emit_signal("entity_killed", killer, entity, "physical")

		# Emit player_killed_player for PvP tracking
		if killer is PlayerBase and entity is PlayerBase:
			if hub: hub.emit_signal("player_killed_player", killer, entity)

	# Service-managed death (players): _respawn_svc() listens for
	# player_died and drives the respawn cycle (mode choice via the UI,
	# zone-configured delay, spawn point). The legacy timer below would
	# otherwise race it and teleport the corpse-held player to an unset
	# bind position.
	if entity != null and "entity_id" in entity:
		# Clear any stale flag from a previous service respawn so the
		# legacy timer can act as fallback for this death if
		# _respawn_svc() never takes it (initiate fails / no modes).
		# The hold itself is set by begin_service_respawn(), called
		# synchronously inside the player_died signal below -- so there
		# is no frame in which a service-managed death falls through to
		# the legacy timer, and a service-less death keeps it.
		_service_respawn = false
		_sync_process()
		return

	# Legacy self-timer (enemies/stubs without an entity_id)
	_start_respawn()
	_sync_process()

## Create corpse entity
var _corpse: Corpse = null

func _create_corpse(killer: Node3D) -> void:
	var entity: Node3D = get_parent()

	# Try to load corpse scene if it exists
	var corpse_scene_path := "res://scenes/entities/corpse.tscn"
	var corpse_scene := load(corpse_scene_path)

	if corpse_scene:
		_corpse = corpse_scene.instantiate()
		get_tree().root.add_child(_corpse)
		_corpse.global_position = entity.global_position
		if _corpse.has_method("setup"):
			_corpse.setup(entity, killer)
		var corpse_hub := _hub()
		if corpse_hub: corpse_hub.emit_signal("corpse_created", entity, _corpse, killer)
		var gl := _glog()
		if gl: gl.debug("HealthComponent: Created corpse at %s" % entity.global_position)
	else:
		var glw := _glog()
		if glw: glw.warn("HealthComponent: Corpse scene not found at %s" % corpse_scene_path)

## Remove corpse
func _remove_corpse() -> void:
	if _corpse:
		_corpse.queue_free()
		_corpse = null

## Set respawn location options
enum RespawnLocation {
	BIND_POINT,      # Last bound location
	NEAR_CORPSE,     # Near death location
	NEAR_PARTY,      # Near party members
	CUSTOM           # Specific location
}

@export var default_respawn_location: RespawnLocation = RespawnLocation.BIND_POINT
@export var respawn_location: Vector3 = Vector3.ZERO  # For CUSTOM

## Get available respawn locations
func get_respawn_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	var entity: Node3D = get_parent()

	# Always available: Bind point
	options.append({
		"location": RespawnLocation.BIND_POINT,
		"name": "Bind Point",
		"position": _bind_position,
		"delay": 0
	})

	# Always available: Near corpse (if corpse exists)
	if _corpse:
		options.append({
			"location": RespawnLocation.NEAR_CORPSE,
			"name": "Near Corpse",
			"position": entity.global_position,
			"delay": _respawn_time * 0.5  # Faster respawn
		})

	return options

## Respawn at specific location
func respawn_at(location: RespawnLocation, custom_position: Vector3 = Vector3.ZERO) -> void:
	match location:
		RespawnLocation.BIND_POINT:
			_do_respawn_at(_bind_position)
		RespawnLocation.NEAR_CORPSE:
			var entity: Node3D = get_parent()
			_do_respawn_at(entity.global_position)
		RespawnLocation.CUSTOM:
			_do_respawn_at(custom_position)
		_:
			_do_respawn_at(_bind_position)

func _do_respawn_at(position: Vector3) -> void:
	_remove_corpse()
	_is_dead = false
	current_health = max_health

	var entity: Node3D = get_parent()
	entity.global_position = position

	respawned.emit()
	var hub := _hub()
	if hub:
		hub.emit_signal("entity_spawned", entity, null)
	_sync_process()

## Start respawn process
func _start_respawn() -> void:
	_respawn_timer = _respawn_time
	resurrecting.emit(_respawn_time)

## Set respawn position
func set_bind_position(position: Vector3) -> void:
	_bind_position = position

## Get bind position
func get_bind_position() -> Vector3:
	return _bind_position

## Respawn immediately (admin/quest)
func force_respawn() -> void:
	_do_respawn()


## Called by _respawn_svc() when a death enters the service-managed
## cycle. Suspends the legacy auto-respawn timer for `delay` seconds,
## then asks the service to execute (mode + position it already chose).
func begin_service_respawn(delay: float = 0.0) -> void:
	_death_hold = true
	_respawn_timer = maxf(0.0, delay)
	_sync_process()


## True while the entity is dead and held for _respawn_svc() (UI showing,
## timed delay running). Used by tests and by _process to gate the legacy
## timer.
func death_hold_active() -> bool:
	return _is_dead and _death_hold and not _service_respawn


## Execute a service-driven respawn: clears death state, moves the
## entity to `position`, and re-broadcasts the unified spawn signals.
## `mode` is a _respawn_svc().RespawnMode int (or -1 when unknown); it
## is forwarded on player_respawned so death-feature tracking (streak
## reset, respawn invincibility) sees the same event as the service.
func service_respawn(position: Vector3, mode: int = -1) -> void:
	_service_respawn = true
	_death_hold = false
	_remove_corpse()
	_is_dead = false
	current_health = max_health
	_respawn_timer = 0.0

	var entity: Node3D = get_parent()
	if entity is Node3D:
		entity.global_position = position

	respawned.emit()
	var hub := _hub()
	if hub:
		hub.emit_signal("entity_spawned", entity, null)
	if mode >= 0 and entity != null and "entity_id" in entity:
		if hub:
			hub.emit_signal("player_respawned", entity, position, mode)
	_sync_process()

func _process(delta: float) -> void:
	# Baseline regeneration is owned by TickService so rest/combat rates
	# and flat StatId regen stack in one place. This component only handles
	# death/respawn state.
	if _is_dead:
		# Service-held deaths (_respawn_svc() cycle) never use the legacy
		# timer; the service calls service_respawn() when the delay ends.
		if _death_hold or _service_respawn:
			return
		_respawn_timer -= delta
		if _respawn_timer <= 0:
			_do_respawn()

	# Self-rez cooldown
	if _self_rez_cooldown > 0:
		_self_rez_cooldown -= delta
	_sync_process()

func _do_respawn() -> void:
	_is_dead = false
	current_health = max_health
	_respawn_timer = 0.0

	# Move to respawn position
	var entity: Node3D = get_parent()
	entity.global_position = _bind_position

	respawned.emit()
	var hub := _hub()
	if hub:
		hub.emit_signal("entity_spawned", entity, null)
	_sync_process()

## Set max health
func set_max_health(new_max: int) -> void:
	var old_max := max_health
	max_health = new_max

	# Scale current health proportionally
	if old_max > 0:
		current_health = int(float(current_health) / old_max * max_health)

	health_changed.emit(current_health, max_health, 0)

## Get corpse reference (if exists)
func get_corpse() -> Corpse:
	return _corpse

## Check if corpse exists
func has_corpse() -> bool:
	return _corpse != null

## Get corpse loot info for UI
func get_corpse_loot_info() -> Dictionary:
	if not _corpse:
		return {}
	return {
		"corpse_id": _corpse.corpse_id,
		"items": _corpse.get_loot_items(),
		"owner_info": _corpse.get_owner_info(),
		"remaining_time": _corpse.get_remaining_time()
	}

## Loot from corpse
func loot_from_corpse(looter: Entity, item_index: int = -1) -> Dictionary:
	if not _corpse:
		return {"success": false, "reason": "No corpse"}

	if not _corpse.can_loot(looter):
		return {"success": false, "reason": "Too far from corpse"}

	if item_index >= 0:
		return _corpse.loot_item(looter, item_index)
	else:
		# Loot all
		return {"success": true, "items": _corpse.loot_all(looter)}

## Self-rez using an item (soul gem)
var _self_rez_cooldown: float = 0.0

func use_self_rez_item(item: Item) -> Dictionary:
	if not _is_dead:
		return {"success": false, "reason": "Not dead"}

	if not item.is_self_rez_item:
		return {"success": false, "reason": "Item cannot self-resurrect"}

	# Check if being revived (prevent self-rez while healer is casting)
	if _respawn_svc() and _respawn_svc().is_being_revived(get_parent().entity_id):
		return {"success": false, "reason": "Cannot self-rez while being revived"}

	# Check cooldown
	if _self_rez_cooldown > 0:
		return {"success": false, "reason": "Self-rez on cooldown (%.0fs remaining)" % _self_rez_cooldown}

	# Check config
	if not GameConfig.Respawn.ENABLE_SELF_REZ:
		return {"success": false, "reason": "Self-rez disabled"}

	var entity: Node3D = get_parent()

	# Remove the item from inventory
	if entity.inventory_component:
		var removed: bool = entity.inventory_component.remove_item_by_id(item.id, 1)
		if not removed:
			return {"success": false, "reason": "No self-rez item in inventory"}

	# Perform the res
	var health_percent := item.self_rez_health_percent if item.self_rez_health_percent > 0 else GameConfig.Respawn.SELF_REZ_HEALTH_PERCENT
	var mana_percent := item.self_rez_mana_percent if item.self_rez_mana_percent > 0 else GameConfig.Respawn.SELF_REZ_MANA_PERCENT

	current_health = int(max_health * health_percent)
	current_health = maxi(1, current_health)  # At least 1 HP
	_is_dead = false
	_respawn_timer = 0.0

	# Restore mana if entity has mana
	if entity.has_method("restore_mana"):
		var mana_to_restore := int(entity.max_mana * mana_percent)
		entity.restore_mana(mana_to_restore)

	# Remove corpse
	_remove_corpse()

	# Cancel any active revive on this player
	if _respawn_svc():
		_respawn_svc().interrupt_revival(entity.entity_id, "Self-rez used")

	# Set cooldown
	_self_rez_cooldown = item.self_rez_cooldown if item.self_rez_cooldown > 0 else GameConfig.Respawn.SELF_REZ_COOLDOWN
	_sync_process()

	# Emit signals
	respawned.emit()
	var hub := _hub()
	if hub:
		hub.emit_signal("entity_spawned", entity, null)
		hub.emit_signal("self_resurrected", entity, item)

	var gl := _glog()
	if gl: gl.info("HealthComponent: %s self-resurrected using %s" % [entity.display_name, item.display_name])

	return {
		"success": true,
		"health_restored": current_health,
		"mana_restored": entity.max_mana * mana_percent if entity.has_method("restore_mana") else 0
	}

## Get self-rez cooldown remaining
func get_self_rez_cooldown() -> float:
	return _self_rez_cooldown

## Check if can use self-rez item
func can_use_self_rez_item() -> bool:
	if not _is_dead:
		return false
	if _self_rez_cooldown > 0:
		return false
	if not GameConfig.Respawn.ENABLE_SELF_REZ:
		return false
	return true
