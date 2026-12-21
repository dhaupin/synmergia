## TargetingManager - Unified targeting system
## Single source of truth for all targeting operations
##
## Features:
## - Data-driven via TargetSchema (.tres files)
## - Schema caching with memoization
## - EventBus integration for entity registration
## - Action execution with _perm_svc()
## - 3D highlight management
## - Target history (restore previous)
extends Node

# Entity is not an autoload (class_name only). TargetingManager
# references Entity.EntityType.X in several places, which requires
# Entity's class_name to be registered at parse time. Preload it
# here -- no shadow: Entity is a class_name, not an autoload.
const Entity = preload("res://core/entities/entity.gd")

## Tree-safe GameLog lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _hub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null

func _respawn_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("RespawnService")) if tree and tree.root else null

func _chat_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("ChatService")) if tree and tree.root else null

func _party_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PartyService")) if tree and tree.root else null

func _guild_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GuildService")) if tree and tree.root else null

func _friends_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("FriendsService")) if tree and tree.root else null

func _trade_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TradeService")) if tree and tree.root else null

func _lobby_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("LobbyService")) if tree and tree.root else null

func _duel_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DuelService")) if tree and tree.root else null

func _perm_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func _admin_cmds() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AdminCommands")) if tree and tree.root else null

func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _entity_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null

func _world_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("WorldService")) if tree and tree.root else null

## The account store that carries "Auto-target on Attack". Tree-safe like the
## other accessors: script mode has no autoloads, and the resolver answers
## "off" rather than guessing when the store is absent.
func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null



# the player body resolves through its GLOBAL class_name, not a
# const preload: player_controller.gd preloads targeting_manager back
# (the camera/targeting bridge), so this const preload closed the
# graph's last cyclic edge (the lint's 2-node WARN). Type usages below
# (`is PlayerBase`) belong to the global script registry.
const SpawnMetadata = preload("res://core/events/spawn_metadata.gd")
## The authored default for the auto-attack switch (game/data/balance/
## account_settings_defaults.tres). Read from the record, not re-typed here.
const AccountSettingsData = preload("res://core/schemas/account_settings_data.gd")
const NPCData = preload("res://core/schemas/npc_data.gd")
const TargetSchema = preload("res://core/schemas/target_schema.gd")
## Named collision bits (round 10): data/physics_layers/ LayerProfile.
const Layers = preload("res://core/schemas/layer_profile.gd")
## ============================================================================
## SINGLETON
## ============================================================================

static var instance: TargetingManager

static func singleton() -> TargetingManager:
	return instance

## ============================================================================
## SIGNALS
## ============================================================================

signal target_acquired(target: TargetInfo)
signal target_cleared(previous_target: TargetInfo)
signal target_updated(target: TargetInfo)
signal target_type_changed(entity_type: int)
signal action_executed(action_id: String, target_id: String, result: Dictionary)
signal action_blocked(action_id: String, target_id: String, reason: String)

## ============================================================================
## TARGET INFO (runtime object)
## ============================================================================

class TargetInfo:
	var id: String = ""
	var schema_id: String = ""
	var entity_type: int = 0  # Uses Entity.EntityType bitflags
	var display_name: String = ""
	var position: Vector3 = Vector3.ZERO
	var world_position: Vector3 = Vector3.ZERO  # For 3D highlighting
	var node: Node = null
	var metadata: Dictionary = {}
	var npc_data: NPCData = null  # Populated if entity_type == NPC

	# Computed from schema
	var actions: Array[String] = []
	var highlight_color: Color = Color(1.0, 0.8, 0.0)
	var highlight_size: float = 1.0

	func to_dict() -> Dictionary:
		return {
			"id": id,
			"schema_id": schema_id,
			"entity_type": entity_type,
			"name": display_name,
			"position": position,
			"world_position": world_position,
			"metadata": metadata
		}

## ============================================================================
## ACTION DEFINITIONS
## ============================================================================

class ActionDef:
	var id: String
	var name: String
	var icon: String  # Emoji or icon name
	var category: ActionCategory
	var min_permission_level: int
	var requires_target_online: bool
	var requires_target_alive: bool
	var callback: Callable

	enum ActionCategory {
		SOCIAL,        # Available to all
		VIP_SOCIAL,    # Requires VIP
		MODERATION,    # Requires MOD
		ADMIN,         # Requires ADMIN
		INTERACTION,   # General interactions
	}

	func _init(p_id: String, p_name: String, p_icon: String, p_category: ActionCategory,
			p_callback: Callable, p_requires_online: bool = true,
			p_requires_alive: bool = true, p_min_level: int = 0):
		id = p_id
		name = p_name
		icon = p_icon
		category = p_category
		callback = p_callback
		requires_target_online = p_requires_online
		requires_target_alive = p_requires_alive
		min_permission_level = p_min_level

## ============================================================================
## STATE
## ============================================================================

## Current target
var _current_target: TargetInfo = null

## Target history (for restore)
var _target_history: Array[TargetInfo] = []
const MAX_HISTORY: int = 10

## Allowed entity types (bitmask)
var _allowed_types: int = Entity.EntityType.ALL

## Selection mode
var _selection_mode: TargetSchema.SelectionMode = TargetSchema.SelectionMode.SINGLE

## Local player ID (for permission checks)
var _local_player_id: String = ""

## Current 3D highlight node
var _highlight_node: Node3D = null

## ============================================================================
## SCHEMA CACHE (data-driven)
## ============================================================================

var _schema_cache: Dictionary = {}  # schema_id -> TargetSchema
var _entity_type_to_schema: Dictionary = {}  # entity_type -> schema_id
var _triggers_by_target: Dictionary = {}  # target_id -> [objective_ids] (for future ObjectiveManager)

## ============================================================================
## ACTION REGISTRY
## ============================================================================

var _actions: Dictionary = {}  # action_id -> ActionDef
var _actions_by_category: Dictionary = {}  # category -> [action_ids]

## ============================================================================
## TARGETABLE ENTITIES
## ============================================================================

var _targetables: Dictionary = {}  # entity_id -> {schema_id, node, node_ref, position, name, entity_type}

## Look up a registered targetable by entity id. Returns the underlying node
## so callers can access domain-specific properties (e.g. health_component).
## A body that was freed without a despawn event (queue_free, a scene reload,
## a test that frees its dummy) answers null and drops its id: returning the
## freed instance raises "previously freed instance" on the caller's first
## `is` test, and the caller cannot tell that apart from a real answer.
## `node == null` is TRUE for a freed instance, so the null test is on typeof.
func get_entity_by_id(entity_id: String) -> Node:
	if entity_id == "" or not _targetables.has(entity_id):
		return null
	var node = _targetables[entity_id].get("node", null)
	if typeof(node) == TYPE_NIL:
		return null
	if not is_instance_valid(node):
		unregister_targetable(entity_id)
		return null
	return node

## ============================================================================
## 3D HIGHLIGHT SYSTEM
## ============================================================================

var _highlight_mesh: MeshInstance3D = null
## ONE material and ONE ring per manager. The builder used to allocate both on
## every targeting update, which restarted the pulse tween each time and made
## the ring strobe. The material's emission is the pulse's only subject now.
var _highlight_material: StandardMaterial3D = null
var _highlight_radius: float = -1.0
var _highlight_tween: Tween = null
var _highlight_pulse_enabled: bool = true
var _highlight_layer: int = 0xFFFFFFFF  # Layer for highlights

## ============================================================================
## LIFECYCLE
## ============================================================================

func _ready() -> void:
	instance = self

	# Load schemas
	_load_schemas()

	# Register default actions
	_register_default_actions()

	# Connect to EventBus for entity registration
	_connect_eventbus()

	var _glt := _glog()
	if _glt: _glt.info("TargetingManager: Initialized with %d schemas, %d actions" % [
		_schema_cache.size(), _actions.size()
	])

## THE RING FOLLOWS A MOVING TARGET. The highlight mesh is seated ONCE
## at set_target time; a walking enemy (or riding player) would leave
## the circle behind at the old spot forever, since neither
## update_targetable_position nor update_highlight has a caller. Each
## frame, if the current target rides a live Node3D, re-seat the ring
## at its feet (+0.05, the same law _update_3d_highlight uses); when
## the transform has not moved (or no clear/highlight state changed)
## the pass is a no-op, so it costs a few reads.
func _process(_delta: float) -> void:
	var cur: TargetInfo = _current_target
	if cur == null:
		return
	if _highlight_node == null or not is_instance_valid(_highlight_node) \
			or not _highlight_node.visible:
		return
	## UnTyped read first: the tracked node may be despawned mid-target
	## (see get_nearest_targetable_by_types), and a Node-typed read of
	## a freed instance errors before the guard can run.
	var ride = cur.node
	if ride == null or not is_instance_valid(ride) or not (ride is Node3D):
		return
	var p: Vector3 = (ride as Node3D).global_position
	var seat := Vector3(p.x, p.y + 0.05, p.z)
	if _highlight_node.global_position.distance_to(seat) < 0.01:
		return
	_highlight_node.global_position = seat
	## The consumers (target_frame, target_tooltip, hud_integrator --
	## all connected since the targeting round) refresh only on
	## target_updated, and nothing ever emitted it. Fire it exactly on
	## the frame the target physically moved; no-op frames stay silent.
	cur.position = p
	cur.world_position = p
	target_updated.emit(cur)

func _connect_eventbus() -> void:
	var hub := _hub()
	if hub:
		# Entity events
		hub.entity_spawned.connect(_on_entity_spawned)
		hub.entity_despawned.connect(_on_entity_despawned)
		hub.entity_died.connect(_on_entity_died)

		# Combat events
		hub.skill_executed.connect(_on_skill_executed)

## ============================================================================
## SCHEMA LOADING
## ============================================================================

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")

## The DEFAULT schema for each entity type, by name. The type map answers
## "what is an unregistered body of this type", so it must not depend on file
## order: two schemas may share a type (a bout stone and a gateway are both
## TELEPORT), and a scan-order winner would make `get_schema_for_entity_type`
## answer whatever loaded last. A schema claims a type only if it is listed
## here; every other schema is reached by its own id.
const TYPE_DEFAULT := {
	1: "player",
	2: "enemy",
	4: "npc",
	8: "dwelling",
	32: "gateway",
	64: "loot",
}

func _load_schemas() -> void:
	var schema_dir := "res://data/targets/"
	# Export-safe scan: the pack stores .tres as .res + .tres.remap.
	var paths := ResourceScan.list_resources(schema_dir)
	if paths.is_empty() and DirAccess.open(schema_dir) == null:
		var _glt := _glog()
		if _glt:
			_glt.warn("TargetingManager: Cannot open schema directory: " + schema_dir)
		return
	for p in paths:
		var schema: TargetSchema = load(p)
		if schema and schema.id != "":
			_schema_cache[schema.id] = schema
			if String(TYPE_DEFAULT.get(schema.entity_type, "")) == schema.id:
				_entity_type_to_schema[schema.entity_type] = schema.id
			var _glt := _glog()
			if _glt:
				_glt.debug("TargetingManager: Loaded schema: " + schema.id)

## Get schema by ID (with caching)
func get_schema(schema_id: String) -> TargetSchema:
	if schema_id == "":
		return null

	if not _schema_cache.has(schema_id):
		# Lazy load
		var schema_path := "res://data/targets/target_%s.tres" % schema_id
		var schema: TargetSchema = load(schema_path)
		if schema:
			_schema_cache[schema_id] = schema

	return _schema_cache.get(schema_id)

## Get schema for entity type
func get_schema_for_entity_type(entity_type: int) -> TargetSchema:
	var schema_id = _entity_type_to_schema.get(entity_type, "")
	return get_schema(schema_id)

## ============================================================================
## ACTION REGISTRATION
## ============================================================================

func register_action(action: ActionDef) -> void:
	_actions[action.id] = action

	if not _actions_by_category.has(action.category):
		_actions_by_category[action.category] = []
	_actions_by_category[action.category].append(action.id)

func _register_default_actions() -> void:
	# === SOCIAL ACTIONS ===
	register_action(ActionDef.new(
		"whisper", "Whisper", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_whisper(src, tgt)
	))

	register_action(ActionDef.new(
		"invite_party", "Invite to Party", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_invite_party(src, tgt)
	))

	register_action(ActionDef.new(
		"invite_guild", "Invite to Guild", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_invite_guild(src, tgt)
	))

	register_action(ActionDef.new(
		"add_friend", "Add Friend", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_add_friend(src, tgt)
	))

	register_action(ActionDef.new(
		"ignore", "Ignore Player", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_ignore(src, tgt)
	))

	register_action(ActionDef.new(
		"report", "Report Player", "",
		ActionDef.ActionCategory.SOCIAL,
		func(src, tgt): return _action_report(src, tgt),
		false,  # doesn't require target online
		true     # target can be offline
	))

	# === VIP SOCIAL ===
	register_action(ActionDef.new(
		"trade", "Trade", "",
		ActionDef.ActionCategory.VIP_SOCIAL,
		func(src, tgt): return _action_trade(src, tgt),
		true, true,
		GameConfig.Security.VIP_LEVEL
	))

	# === MODERATION ===
	register_action(ActionDef.new(
		"mod_mute", "Mute Player", "",
		ActionDef.ActionCategory.MODERATION,
		func(src, tgt): return _action_mute(src, tgt),
		true, true,
		GameConfig.Security.MOD_LEVEL
	))

	register_action(ActionDef.new(
		"mod_kick", "Kick Player", "",
		ActionDef.ActionCategory.MODERATION,
		func(src, tgt): return _action_kick(src, tgt),
		true, true,
		GameConfig.Security.MOD_LEVEL
	))

	register_action(ActionDef.new(
		"mod_lookup", "View Player Info", "",
		ActionDef.ActionCategory.MODERATION,
		func(src, tgt): return _action_lookup(src, tgt),
		true, false,  # can lookup offline players
		GameConfig.Security.MOD_LEVEL
	))

	# === ADMIN ===
	register_action(ActionDef.new(
		"admin_ban", "Ban Player", "",
		ActionDef.ActionCategory.ADMIN,
		func(src, tgt): return _action_ban(src, tgt),
		true, true,
		GameConfig.Security.ADMIN_LEVEL
	))

	register_action(ActionDef.new(
		"admin_restrict", "Restrict Player", "",
		ActionDef.ActionCategory.ADMIN,
		func(src, tgt): return _action_restrict(src, tgt),
		true, true,
		GameConfig.Security.ADMIN_LEVEL
	))

	register_action(ActionDef.new(
		"resurrect", "Resurrect", "",
		ActionDef.ActionCategory.ADMIN,
		func(src, tgt): return _action_resurrect(src, tgt),
		true, false,  # requires_target=true, requires_line_of_sight=false
		GameConfig.Security.MOD_LEVEL
	))

	# === INTERACTION ===
	register_action(ActionDef.new(
		"talk", "Talk", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_talk(src, tgt)
	))

	register_action(ActionDef.new(
		"loot", "Loot", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_loot(src, tgt)
	))

	register_action(ActionDef.new(
		"use", "Use", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_use(src, tgt)
	))

	# A gateway is a world prop, not a peer: the targeting defaults
	# (online+alive) refused every door with "Target is offline".
	register_action(ActionDef.new(
		"enter", "Enter", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_enter(src, tgt),
		false, false
	))

	# === BOUT STONES (queue/lobby pass) ===
	# Gate actions target a world prop, not a player: the targeting
	# defaults (online+alive) would block every one of them with
	# "Target is offline". Stones are always-on world interaction.
	register_action(ActionDef.new(
		"view_gate", "View Gate", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_view_gate(src, tgt),
		false, false
	))

	register_action(ActionDef.new(
		"queue_bout", "Queue for Bout", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_queue_bout(src, tgt),
		false, false
	))

	register_action(ActionDef.new(
		"leave_bout_queue", "Leave Queue", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_leave_bout_queue(src, tgt),
		false, false
	))

	register_action(ActionDef.new(
		"check_lobby", "Check Lobby", "",
		ActionDef.ActionCategory.INTERACTION,
		func(src, tgt): return _action_check_lobby(src, tgt),
		false, false
	))

## ============================================================================
## ACTION IMPLEMENTATIONS
## ============================================================================

func _action_whisper(source_id: String, target_id: String) -> Dictionary:
	if _chat_svc():
		_chat_svc().start_whisper(target_id)
		return {"success": true, "message": "Opening whisper with %s" % target_id}
	return {"success": false, "message": "Chat service unavailable"}

func _action_invite_party(source_id: String, target_id: String) -> Dictionary:
	if _party_svc():
		var party := _party_svc()
		var result: bool = party.invite_player(source_id, target_id)
		if result:
			return {"success": true, "message": "Party invite sent to %s" % target_id}
		return {"success": false, "message": "Failed to invite %s to party" % target_id}
	return {"success": false, "message": "Party service unavailable"}

func _action_invite_guild(source_id: String, target_id: String) -> Dictionary:
	if _guild_svc():
		var result: bool = _guild_svc().invite_player(source_id, target_id)
		if result:
			return {"success": true, "message": "Guild invite sent to %s" % target_id}
		return {"success": false, "message": "Failed to invite %s to guild" % target_id}
	return {"success": false, "message": "Guild service unavailable"}

func _action_add_friend(_source_id: String, target_id: String) -> Dictionary:
	return {"success": true, "message": "Friend request sent to %s" % target_id}

func _action_ignore(source_id: String, target_id: String) -> Dictionary:
	if _chat_svc():
		_chat_svc().ignore_player(source_id, target_id)
		return {"success": true, "message": "%s ignored" % target_id}
	return {"success": false, "message": "Chat service unavailable"}

func _action_report(_source_id: String, target_id: String) -> Dictionary:
	return {"success": true, "message": "Report dialog opened", "action": "open_report_dialog"}

func _action_trade(_source_id: String, target_id: String) -> Dictionary:
	return {"success": true, "message": "Trade request sent to %s" % target_id}

func _action_mute(source_id: String, target_id: String) -> Dictionary:
	if _perm_svc():
		return _perm_svc().mute(source_id, target_id, 300)
	return {"success": false, "message": "Permission manager unavailable"}

func _action_kick(source_id: String, target_id: String) -> Dictionary:
	if _perm_svc():
		return _perm_svc().kick(source_id, target_id, "Kicked by %s" % source_id)
	return {"success": false, "message": "Permission manager unavailable"}

func _action_lookup(source_id: String, target_id: String) -> Dictionary:
	if _perm_svc():
		var result = _perm_svc().lookup_player(source_id, target_id)
		if result.success:
			return {"success": true, "message": "Player info retrieved", "data": result.info}
		return result
	return {"success": false, "message": "Permission manager unavailable"}

func _action_ban(source_id: String, target_id: String) -> Dictionary:
	if _perm_svc():
		return _perm_svc().ban(source_id, target_id, -1, "Banned by %s" % source_id)
	return {"success": false, "message": "Permission manager unavailable"}

func _action_restrict(source_id: String, target_id: String) -> Dictionary:
	if _perm_svc():
		return _perm_svc().restrict(source_id, target_id, "all", 3600, "Restricted by %s" % source_id)
	return {"success": false, "message": "Permission manager unavailable"}

func _action_resurrect(source_id: String, target_id: String) -> Dictionary:
	# Find the target entity
	var target_entity = get_entity_by_id(target_id)
	if not target_entity:
		return {"success": false, "message": "Target not found"}

	# Check if target is a player
	if not target_entity is PlayerBase:
		return {"success": false, "message": "Can only resurrect players"}

	# Check if target is dead
	var health_comp = target_entity.health_component
	if not health_comp:
		return {"success": false, "message": "Target has no health component"}

	if not health_comp.is_dead():
		return {"success": false, "message": "Target is not dead"}

	# Check permission (already done by action system, but double-check)
	var player_level = _get_player_permission_level()
	var mod_level = GameConfig.Security.MOD_LEVEL if GameConfig.Security else 1
	if player_level < mod_level:
		return {"success": false, "message": "Permission denied"}

	# Perform resurrection via _admin_cmds()
	if _admin_cmds():
		var result = _admin_cmds()._do_resurrect(target_entity, 1.0, 1.0)
		if result.get("success", false):
			return {"success": true, "message": "Resurrected %s" % target_entity.display_name}
		else:
			return {"success": false, "message": result.get("reason", "Failed to resurrect")}

	# Fallback if _admin_cmds() not available
	_do_resurrect_fallback(target_entity)
	return {"success": true, "message": "Resurrected %s" % target_entity.display_name}

func _do_resurrect_fallback(entity) -> void:
	var health_comp = entity.health_component

	# Remove corpse if exists
	if health_comp._corpse:
		health_comp._corpse.queue_free()
		health_comp._corpse = null

	# Restore health
	health_comp.current_health = health_comp.max_health
	health_comp._is_dead = false
	health_comp._respawn_timer = 0.0

	# Clear death state
	entity.health_component.respawned.emit()
	var hub := _hub()
	if hub:
		hub.emit_signal("entity_spawned", entity, null)
		hub.emit_signal("player_resurrected", entity, "tooltip_action")
		hub.emit_signal("player_respawned", entity, entity.global_position, _respawn_svc().RespawnMode.REVIVE)

func _action_talk(_source_id: String, _target_id: String) -> Dictionary:
	return {"success": true, "message": "Opening dialogue", "action": "open_dialogue"}

func _action_loot(_source_id: String, _target_id: String) -> Dictionary:
	return {"success": true, "message": "Looting...", "action": "loot"}

func _action_use(_source_id: String, _target_id: String) -> Dictionary:
	return {"success": true, "message": "Using...", "action": "use"}

## Enter a gateway. The TARGETABLE owns the entry path: a bout stone opens its
## own queue, and a registered world gateway travels through the one door
## `WorldService.use_gateway` owns (the same call the player's click reaches).
## A gateway that names no entry REFUSES by name -- "success with no effect"
## is the one answer this verb must never give. Until 2026-12-11 this was an
## echo stub, so every portal in the world answered "Entering..." and moved
## nobody (`globe_player._activate_gateway_target` routes here).
func _action_enter(source_id: String, target_id: String) -> Dictionary:
	var data: Dictionary = get_targetable(target_id)
	var node: Node = data.get("node", null) if not data.is_empty() else null
	var actor := _entry_actor(source_id)
	if node != null and is_instance_valid(node):
		if node.has_method("gateway_entry"):
			var own: Dictionary = node.call("gateway_entry", actor)
			own["action"] = "enter_gateway"
			return own
		if node.has_method("attempt_queue"):
			var queued: Dictionary = node.call("attempt_queue", actor)
			queued["action"] = "enter_gateway"
			return queued
	var ws := _world_service()
	if ws != null and target_id != "" and ws.has_method("get_gateway") and ws.has_method("use_gateway"):
		if ws.call("get_gateway", target_id) != null:
			if actor == null:
				return {"success": false, "message": "No body to walk through gateway '%s'" % target_id}
			var travel: Dictionary = ws.call("use_gateway", target_id, actor)
			if travel.is_empty():
				return {"success": false, "message": "Gateway '%s' is not a live door" % target_id}
			var walked: bool = not bool(travel.get("refused", false))
			travel["success"] = walked
			travel["message"] = "Entering..." if walked else str(travel.get("reason", "Refused"))
			travel["action"] = "enter_gateway"
			return travel
	return {"success": false,
		"message": "Gateway '%s' names no entry path (no targetable body, no world door)" % target_id}

## The body that walks: the named principal when the service knows it, else
## the local player (the human click path passes no actor).
func _entry_actor(source_id: String) -> Node:
	var es := _entity_svc()
	if source_id != "" and es != null and es.has_method("get_entity"):
		var found = es.call("get_entity", source_id)
		if found is Node and is_instance_valid(found):
			return found
	var pm := _pm()
	if pm != null and pm.has_method("get_local_player"):
		return pm.call("get_local_player")
	return null


## Bout stones (S11): enqueue at the stone through its public queue
## surface. The stone toasts the lobby moment itself (queued / already
## queued) so the result only needs success + echo. The body that queues is
## the one that ASKED (`_entry_actor`), not always the local seat: an agent
## acting as its own body must queue that body, the same law `enter` follows.
func _action_queue_bout(source_id: String, target_id: String) -> Dictionary:
	var node := get_entity_by_id(target_id)
	if node == null or not is_instance_valid(node):
		return {"success": false, "message": "Queue stone not found"}
	if node.has_method("attempt_queue"):
		var player: Node = _entry_actor(source_id)
		if player == null and _pm() != null and _pm().has_method("get_local_player"):
			player = _pm().get_local_player()
		var result: Dictionary = node.call("attempt_queue", player)
		result["action"] = "queue_bout"
		return result
	return {"success": false, "message": "This stone does not open a queue"}


## Leave the bout queue (LobbyService owns the roster). The queue is
## keyed by entity id, so the caller's id is enough.
func _action_leave_bout_queue(source_id: String, _target_id: String) -> Dictionary:
	var svc = _lobby_service()
	if svc == null:
		return {"success": false, "message": "LobbyService unavailable"}
	var player_id := source_id
	if player_id == "" and _pm() != null and _pm().has_method("get_local_player_id"):
		player_id = str(_pm().call("get_local_player_id"))
	if player_id == "" or not svc.has_method("leave_queue"):
		return {"success": false, "message": "Not queued"}
	var ok: bool = bool(svc.call("leave_queue", player_id))
	return {"success": ok, "message": "Left the bout queue" if ok else "You were not queued"}


## Check Lobby: surfaces through the HUD (open the lobby panel). The
## action result carries a typed "action" the HUD router honors.
func _action_check_lobby(_source_id: String, _target_id: String) -> Dictionary:
	return {"success": true, "message": "Opening the lobby...", "action": "open_lobby"}


## View Gate: open the lobby already focused on this stone's zone. A
## gateway never reaches into the UI; the action carries the zone and the
## HUD router does the panel work.
func _action_view_gate(_source_id: String, target_id: String) -> Dictionary:
	var node := get_entity_by_id(target_id)
	if node == null or not is_instance_valid(node):
		return {"success": false, "message": "Gate not found"}
	var zone_id := ""
	if "zone_id" in node:
		zone_id = str(node.zone_id)
	if zone_id == "":
		return {"success": false, "message": "This gate has no arena zone"}
	return {
		"success": true,
		"message": "Opening gate...",
		"action": "open_lobby",
		"zone_id": zone_id,
	}

## ============================================================================
## TARGETING API
## ============================================================================

## Set the local player (for permission checks)
func set_local_player(player_id: String) -> void:
	_local_player_id = player_id


## The id of the local player (empty when unset). TargetingManager is
## the registry the tooltip and action callbacks read; the local id
## must be answerable from here (previously callers reached for a
## get_local_player_id() that did not exist on this class).
func get_local_player_id() -> String:
	return _local_player_id

## Get current target
func get_current_target() -> TargetInfo:
	return _current_target

## Check if we have a target
func has_target() -> bool:
	return _current_target != null and _current_target.id != ""

## Set target
func set_target(entity_id: String, schema_id: String, display_name: String = "",
		position: Vector3 = Vector3.ZERO, node: Node = null,
		entity_type: int = Entity.EntityType.NONE,
		metadata: Dictionary = {}) -> void:

	# Check if type is allowed
	if not _is_type_allowed(entity_type):
		return

	# Create target info
	var new_target := TargetInfo.new()
	new_target.id = entity_id
	new_target.schema_id = schema_id
	new_target.entity_type = entity_type
	new_target.display_name = display_name if display_name != "" else entity_id
	new_target.position = position
	new_target.world_position = position
	new_target.node = node
	new_target.metadata = metadata
	# Ingest the NPC record the same way the raycast resolver does. Without
	# this, a target set by the walk-up/menu path carried no npc_data, so
	# ActionMenu skipped its offering filter (every NPC showed Craft and
	# Sigil Vault) and the Craft row routed to station 0 (Hand Crafts).
	if entity_type == Entity.EntityType.NPC and node != null and is_instance_valid(node) \
			and "npc_data" in node:
		new_target.npc_data = node.npc_data

	# Get schema for computed properties
	var schema: Variant = get_schema(schema_id)
	if schema:
		new_target.actions = schema.available_actions
		new_target.highlight_color = schema.highlight_color
		new_target.highlight_size = schema.highlight_size

	# Save previous target to history
	if _current_target and _current_target.id != "":
		_add_to_history(_current_target)

	# Emit signals
	var previous := _current_target
	_current_target = new_target

	if previous:
		target_cleared.emit(previous)
		if previous.entity_type != entity_type:
			## target_type_changed had zero emitters while
			## target_tooltip listened for it -- the type row of the
			## tooltip never appeared. Fire on the type flip.
			target_type_changed.emit(entity_type)

	target_acquired.emit(new_target)

	# Update 3D highlight
	_update_3d_highlight(new_target)

## Clear current target
func clear_target() -> void:
	if _current_target:
		var previous := _current_target
		_current_target = null
		target_cleared.emit(previous)
		_hide_3d_highlight()

## Cycle to next valid target
func cycle_next(valid_entity_ids: Array[String]) -> void:
	if valid_entity_ids.is_empty():
		return

	var current_idx := -1
	if _current_target:
		current_idx = valid_entity_ids.find(_current_target.id)

	# Find next valid
	for i in range(current_idx + 1, valid_entity_ids.size()):
		var entity_id = valid_entity_ids[i]
		if _targetables.has(entity_id):
			var data = _targetables[entity_id]
			set_target(entity_id, data.schema_id, data.name, data.position, data.node, data.entity_type)
			return

	# Wrap around
	for i in range(0, current_idx + 1):
		var entity_id = valid_entity_ids[i]
		if _targetables.has(entity_id):
			var data = _targetables[entity_id]
			set_target(entity_id, data.schema_id, data.name, data.position, data.node, data.entity_type)
			return

## Cycle targets: forward (shift=false) or backward (shift=true).
## Queries all registered targetables and cycles through them.
func cycle_target(reverse: bool) -> void:
	if _targetables.is_empty():
		return
	var ids: Array[String] = _targetables.keys()
	if reverse:
		ids.reverse()
	var current_idx := -1
	if _current_target:
		current_idx = ids.find(_current_target.id)
	var step := 1 if not reverse else -1
	var tries := ids.size()
	for offset in range(1, tries + 1):
		var next_idx := posmod(current_idx + offset * step, ids.size())
		var entity_id: String = ids[next_idx]
		var data: Dictionary = _targetables[entity_id]
		set_target(entity_id, data.schema_id, data.name, data.position, data.node, data.entity_type)
		return


## Restore previous target
func restore_previous() -> bool:
	if _target_history.is_empty():
		return false

	# History is newest-first (_add_to_history pushes to the front), so the
	# previous target is the FRONT; the back is the oldest entry.
	var previous: TargetInfo = _target_history.pop_front()
	if previous and previous.id != "":
		set_target(previous.id, previous.schema_id, previous.display_name,
			previous.position, previous.node, previous.entity_type, previous.metadata)
		return true

	return false

## ============================================================================
## TARGETABLE REGISTRATION
## ============================================================================

## Register an entity as targetable
func register_targetable(entity_id: String, schema_id: String, node: Node = null,
		display_name: String = "", position: Vector3 = Vector3.ZERO,
		entity_type: int = 0) -> void:

	var node_ref: WeakRef = null
	if node != null:
		node_ref = weakref(node)
	_targetables[entity_id] = {
		"schema_id": schema_id,
		"node": node,
		"node_ref": node_ref,
		"name": display_name if display_name != "" else entity_id,
		"position": position,
		"entity_type": entity_type
	}
	_watch_node(entity_id, node, node_ref)

## A body that leaves the tree drops its id at the source, so a stale entry is
## never offered between two listing passes. The watch is one-shot and re-armed
## on a reparent (a body that is still valid has not despawned). The WeakRef is
## created ONCE and shared: two weakref() calls on one node are two different
## objects, so a fresh one in the handler would never match the stored entry.
func _watch_node(entity_id: String, node: Node, node_ref: WeakRef) -> void:
	if node == null:
		return
	node.tree_exited.connect(
		func() -> void: _on_targetable_left_tree(entity_id, node_ref), CONNECT_ONE_SHOT)

func _on_targetable_left_tree(entity_id: String, node_ref: WeakRef) -> void:
	var info: Dictionary = _targetables.get(entity_id, {})
	if info.is_empty() or info.get("node_ref") != node_ref:
		return  # the id was re-registered against another body
	var node = node_ref.get_ref()
	if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
		_watch_node(entity_id, node, node_ref)
		return
	unregister_targetable(entity_id)

## Drop every id whose body was freed without a despawn event. The listing
## paths call this once, so a caller never sees an id it cannot resolve.
## `node == null` is TRUE for a freed instance, so the test is on typeof: a
## bodyless targetable (TYPE_NIL) is kept, a freed body (TYPE_OBJECT) is not.
func _prune_stale() -> void:
	for entity_id in _targetables.keys():
		var node = _targetables[entity_id].get("node", null)
		if typeof(node) == TYPE_OBJECT and not is_instance_valid(node):
			unregister_targetable(String(entity_id))

## Unregister a targetable
func unregister_targetable(entity_id: String) -> void:
	_targetables.erase(entity_id)

	# Clear if this was our target
	if _current_target and _current_target.id == entity_id:
		clear_target()

## Update a targetable's position (for moving entities)
func update_targetable_position(entity_id: String, new_position: Vector3) -> void:
	if not _targetables.has(entity_id):
		return

	_targetables[entity_id]["position"] = new_position

	# Update current target position if this is the active target
	if _current_target and _current_target.id == entity_id:
		_current_target.position = new_position
		_current_target.world_position = new_position
		_update_3d_highlight(_current_target)
		## Same consumer law: a registry-position update on the active
		## target is a target_updated frame (public API callers).
		target_updated.emit(_current_target)

## Update a targetable's node reference (e.g., after scene change)
func update_targetable_node(entity_id: String, new_node: Node) -> void:
	if not _targetables.has(entity_id):
		return

	var node_ref: WeakRef = null
	if new_node != null:
		node_ref = weakref(new_node)
	_targetables[entity_id]["node"] = new_node
	_targetables[entity_id]["node_ref"] = node_ref
	_watch_node(entity_id, new_node, node_ref)

## Get targetable data. An entry whose body is gone is dropped on the spot --
## one validity test, not a table walk, because the a11y layer asks per id.
func get_targetable(entity_id: String) -> Dictionary:
	var info: Dictionary = _targetables.get(entity_id, {})
	if info.is_empty():
		return info
	var node = info.get("node", null)
	if typeof(node) == TYPE_OBJECT and not is_instance_valid(node):
		unregister_targetable(entity_id)
		return {}
	return info

## Nearest registered targetable of one of EXACT entity types, within
## max_range of from_position. THE WALK-UP resolver the Interact
## action (E / ACT button / menu) uses: it answers "what is directly
## beside me that I could press a button at", independent of the
## camera ray. Live nodes report their transform; registry positions
## cover static targetables. Returns a ready TargetInfo (node,
## npc_data ingested for NPCs) or null.
func get_nearest_targetable_by_types(from_position: Vector3,
		types: Array[int], max_range: float) -> TargetInfo:
	var best_data: Dictionary = {}
	var best_d := max_range
	for entity_id in _targetables:
		var data: Dictionary = _targetables[entity_id]
		if not types.has(int(data.get("entity_type", 0))):
			continue
		# UNTYPED read: a despawned targetable sits in the registry as a
		# freed reference, and a Node-typed assignment of a freed
		# instance errors before any guard can run. The validity check
		# below then skips it.
		var node = data.get("node", null)
		if node == null or not is_instance_valid(node):
			continue
		var pos: Vector3 = data.get("position", Vector3.ZERO)
		if node is Node3D:
			pos = (node as Node3D).global_position
		var d := from_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best_data = {"id": entity_id, "data": data, "position": pos}
	if best_data.is_empty():
		return null
	var data: Dictionary = best_data["data"]
	var info := TargetInfo.new()
	info.id = str(best_data["id"])
	info.schema_id = str(data.get("schema_id", ""))
	info.entity_type = int(data.get("entity_type", 0))
	info.display_name = str(data.get("name", info.id))
	info.position = best_data["position"]
	info.world_position = best_data["position"]
	info.node = null
	var reg_node = data.get("node", null)
	if reg_node != null and is_instance_valid(reg_node):
		info.node = reg_node
	var schema: Variant = get_schema(info.schema_id)
	if schema:
		info.actions = schema.available_actions
		info.highlight_color = schema.highlight_color
		info.highlight_size = schema.highlight_size
	if info.entity_type == Entity.EntityType.NPC and info.node != null \
			and "npc_data" in info.node:
		info.npc_data = info.node.npc_data
	return info

## ============================================================================
## AUTO-TARGET ON ATTACK
## ============================================================================

## An attack with no explicit target asks here before it swings. The reach is
## the melee acquisition radius (metres): far enough to feel like the attack
## found what you were walking at, short enough that it never grabs something
## across the zone.
const AUTO_ATTACK_RANGE_M: float = 12.0

## "Auto-target on Attack" (Settings > Gameplay). Unset reads the AUTHORED
## default from the settings record; a store-less context answers false.
func auto_attack_enabled() -> bool:
	var pc := _player_config()
	if pc == null:
		return false
	var value: Variant = pc.get_account_setting("auto_attack")
	if value is bool:
		return bool(value)
	var authored: Variant = AccountSettingsData.get_default("auto_attack")
	return bool(authored) if authored is bool else false

## The nearest hostile targetable in reach, or null. This is the EXISTING
## nearest path (get_nearest_targetable_by_types) -- no second resolver -- and
## it refuses to acquire anything while the player has auto-target OFF.
## The caller (an attack with no explicit target) owns pushing it through
## set_target(); this function only decides WHAT.
func acquire_nearest_hostile_for_attack(from_position: Vector3,
		max_range: float = AUTO_ATTACK_RANGE_M) -> TargetInfo:
	if not auto_attack_enabled():
		return null
	return get_nearest_targetable_by_types(
		from_position, [Entity.EntityType.ENEMY], max_range)

## Get all targetables of a type
func get_targetables_by_type(entity_type: int) -> Array:
	_prune_stale()
	var results = []
	for entity_id in _targetables:
		var data = _targetables[entity_id]
		if data.entity_type == entity_type:
			results.append(entity_id)
	return results

## ============================================================================
## ACTION EXECUTION
## ============================================================================

## Execute an action on current target
func execute_action(action_id: String) -> Dictionary:
	if not has_target():
		return {"success": false, "message": "No target selected"}

	return execute_action_on(action_id, _current_target.id)

## Execute action on specific target. `actor_id` names the principal that
## asked (an agent's own body, which need not be the local player); an empty
## id keeps the human-input fallback.
func execute_action_on(action_id: String, target_id: String, actor_id: String = "") -> Dictionary:
	# Get action definition
	if not _actions.has(action_id):
		return {"success": false, "message": "Unknown action: " + action_id}

	var action: ActionDef = _actions[action_id]
	var who: String = actor_id if actor_id != "" else _local_player_id

	# The self rule, at the DOOR as well as in the list: a stale chip (a role
	# taken away, a target that became the reader) must be refused by name.
	if is_self_target(target_id) and is_self_refused(action_id):
		var self_sentence := "You cannot use %s on yourself." % str(action.name)
		action_blocked.emit(action_id, target_id, self_sentence)
		return {"success": false, "message": self_sentence, "code": "self_target",
			"action": action_id}

	# Permission check. The refusal NAMES the action and the level it needs, so
	# a player reads why rather than a bare "Insufficient permissions".
	var player_level := _get_player_permission_level(who)
	if player_level < action.min_permission_level:
		var sentence := "Insufficient permissions: %s needs permission level %d." % [
			str(action.name), int(action.min_permission_level)]
		action_blocked.emit(action_id, target_id, sentence)
		return {"success": false, "message": sentence, "code": "INSUFFICIENT_PERMS",
			"action": action_id, "required_level": int(action.min_permission_level)}

	# Target online check
	if action.requires_target_online:
		if not _is_target_online(target_id):
			action_blocked.emit(action_id, target_id, "Target is offline")
			return {"success": false, "message": "Target is offline"}

	# Execute callback
	if action.callback.is_valid():
		var result: Dictionary = action.callback.call(who, target_id)
		action_executed.emit(action_id, target_id, result)
		return result

	return {"success": false, "message": "Action not available"}

## Get available actions for current target
func get_available_actions() -> Array[String]:
	if not has_target():
		return []
	return get_available_actions_for(_current_target.id)

## THE SELF RULE. A body cannot moderate, administer, report, trade with, befriend,
## ignore or follow ITSELF. Measured on a live frame (round 98): targeting the
## hero opened a menu offering `Ban Player` on the hero -- an offline host holds
## ADMIN, so the permission ladder alone offers every moderation verb. The rule
## is authored HERE, in the one door every target UI reads, so the tooltip, the
## context menu and the screen reader cannot each forget it.
const SELF_REFUSED_ACTIONS := ["report", "trade", "whisper", "invite_party",
	"invite_guild", "add_friend", "ignore", "follow", "view_character"]

## Is this target the LOCAL body?
func is_self_target(target_id: String) -> bool:
	if target_id == "":
		return false
	if _local_player_id != "" and target_id == _local_player_id:
		return true
	var body = get_entity_by_id(target_id)
	if body == null or _local_player_id == "":
		return false
	return str(body.get("entity_id")) == _local_player_id

## May this action be aimed at yourself? Moderation and admin never; neither do
## the verbs that need a SECOND body to act on.
func is_self_refused(action_id: String) -> bool:
	var action = _actions.get(action_id, null)
	if action != null and (action.category == ActionDef.ActionCategory.MODERATION \
			or action.category == ActionDef.ActionCategory.ADMIN):
		return true
	return SELF_REFUSED_ACTIONS.has(action_id)

## Get available actions for a specific target
func get_available_actions_for(target_id: String) -> Array[String]:
	# Must stay typed: _add_resurrect_action_if_applicable takes Array[String],
	# and an untyped literal here raises a runtime type error on every query.
	var available: Array[String] = []

	# Check against schema
	var target_data = _targetables.get(target_id, {})
	var schema_id = target_data.get("schema_id", "")
	var schema = get_schema(schema_id)

	var self_target: bool = is_self_target(target_id)
	if schema:
		# Filter by permission AND the self rule
		var player_level = _get_player_permission_level()
		for action_id in schema.available_actions:
			if not _actions.has(action_id):
				continue
			var action: ActionDef = _actions[action_id]
			if self_target and is_self_refused(action_id):
				continue
			if player_level >= action.min_permission_level:
				available.append(action_id)
	else:
		# No schema - return all actions user can perform
		for action_id in _actions:
			var action: ActionDef = _actions[action_id]
			var player_level = _get_player_permission_level()
			if self_target and is_self_refused(action_id):
				continue
			if player_level >= action.min_permission_level:
				available.append(action_id)

	# Check for resurrect action if target is dead player
	available = _add_resurrect_action_if_applicable(target_id, available)

	return available

## Add resurrect action if target is a dead player and caster has permission
func _add_resurrect_action_if_applicable(target_id: String, available: Array[String]) -> Array[String]:
	var target_entity = get_entity_by_id(target_id)
	if not target_entity:
		return available

	# Check if target is a dead player
	if target_entity is PlayerBase:
		var health_comp = target_entity.health_component
		if health_comp and health_comp.is_dead():
			# Check if caster (local player) has permission
			var player_level = _get_player_permission_level()
			var mod_level = GameConfig.Security.MOD_LEVEL if GameConfig.Security else 1

			if player_level >= mod_level:
				# Add resurrect action if not already present
				if not "resurrect" in available:
					available.append("resurrect")

	return available

## ============================================================================
## TARGETING FILTERS
## ============================================================================

func set_allowed_types(types: int) -> void:
	_allowed_types = types

func add_allowed_type(type: int) -> void:
	_allowed_types |= type

func remove_allowed_type(type: int) -> void:
	_allowed_types &= ~type

func _is_type_allowed(entity_type: int) -> bool:
	return (_allowed_types & entity_type) != 0

func set_selection_mode(mode: TargetSchema.SelectionMode) -> void:
	_selection_mode = mode

## ============================================================================
## 3D HIGHLIGHT
## ============================================================================

func set_highlight_node(node: Node3D) -> void:
	_highlight_node = node

func update_highlight() -> void:
	if not _highlight_node:
		return

	if has_target():
		_highlight_node.show()
		_highlight_node.global_position = _current_target.world_position

		# Update color if highlight supports it
		if _highlight_node.has_method("set_color"):
			_highlight_node.set_color(_current_target.highlight_color)
	else:
		_highlight_node.hide()

## ============================================================================
## RAYCAST METHODS
## ============================================================================

## Raycast from camera at screen position
func raycast_from_camera(screen_pos: Vector2, camera: Camera3D) -> TargetInfo:
	if not camera:
		camera = _get_active_camera()
	if not camera:
		return null

	var from := camera.global_position
	var direction := camera.project_ray_normal(screen_pos)
	var to := from + direction * 100.0

	var space_state := camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = Layers.layer_bit("entity")  # Entity layer

	var result := space_state.intersect_ray(query)
	if result.size() > 0:
		var collider: Node = result["collider"]
		if collider and ("entity_id" in collider):
			return _create_target_info_from_node(collider, result.get("position", Vector3.ZERO))

	return null

## Raycast from mouse position (desktop)
func raycast_from_mouse(camera: Camera3D = null) -> TargetInfo:
	if not camera:
		camera = _get_active_camera()
	if not camera:
		return null

	var mouse_pos := camera.get_viewport().get_mouse_position()
	return raycast_from_camera(mouse_pos, camera)

## Raycast from touch position (mobile)
func raycast_from_touch(touch_pos: Vector2, camera: Camera3D = null) -> TargetInfo:
	return raycast_from_camera(touch_pos, camera)

## Raycast from screen center (for direction-based targeting)
func raycast_from_center(camera: Camera3D = null) -> TargetInfo:
	if not camera:
		camera = _get_active_camera()
	if not camera:
		return null

	var viewport_size: Vector2 = camera.get_viewport().get_visible_rect().size
	var center_pos := viewport_size / 2.0
	return raycast_from_camera(center_pos, camera)

## Get entity at screen position (raw node reference)
func get_entity_at_screen_position(screen_pos: Vector2, camera: Camera3D = null) -> Node:
	if not camera:
		camera = _get_active_camera()
	if not camera:
		return null

	var from := camera.global_position
	var direction := camera.project_ray_normal(screen_pos)
	var to := from + direction * 100.0

	var space_state := camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = Layers.layer_bit("entity")  # Entity layer

	var result := space_state.intersect_ray(query)
	if result.size() > 0:
		return result["collider"]

	return null

## Get first targetable entity in direction from origin
func get_target_in_direction(origin: Vector3, direction: Vector3, max_distance: float = 50.0) -> TargetInfo:
	var camera := _get_active_camera()
	if not camera:
		return null
	var space_state := camera.get_world_3d().direct_space_state
	var to := origin + direction * max_distance

	var query := PhysicsRayQueryParameters3D.create(origin, to)
	query.collision_mask = Layers.layer_bit("entity")  # Entity layer

	var result := space_state.intersect_ray(query)
	if result.size() > 0:
		var collider: Node = result["collider"]
		if collider and ("entity_id" in collider):
			return _create_target_info_from_node(collider, result.get("position", Vector3.ZERO))

	return null

## Cycle to next target in list
func cycle_to_index(index: int, entity_ids: Array) -> void:
	if index < 0 or index >= entity_ids.size():
		return

	var entity_id = entity_ids[index]
	if _targetables.has(entity_id):
		var data = _targetables[entity_id]
		set_target(entity_id, data.schema_id, data.name, data.position, data.node, data.entity_type)

## Get camera reference
func _get_active_camera() -> Camera3D:
	# Try to get the current camera
	var viewport := get_tree().root if get_tree() else null
	if viewport:
		var camera := viewport.get_camera_3d()
		if camera:
			return camera

	# Fallback: find any camera in scene
	var cameras = get_tree().get_nodes_in_group("cameras")
	if not cameras.is_empty():
		return cameras[0] as Camera3D

	return null

## ============================================================================
## INTERNAL HELPERS
## ============================================================================

func _create_target_info_from_node(node: Node, hit_position: Vector3 = Vector3.ZERO) -> TargetInfo:
	# `in` probes, not Object.has() (which does not exist on Node/Object in
	# Godot 4; hitbox StaticBody3D children arrive here from raycasts).
	if not ("entity_id" in node):
		return null

	var entity_id = node.entity_id
	var entity_type: int = node.entity_type if ("entity_type" in node) else 0

	# Get schema for this entity type
	var schema_id = _entity_type_to_schema.get(entity_type, "")
	if schema_id == "":
		schema_id = _infer_schema_id(node)

	var info := TargetInfo.new()
	info.id = entity_id
	info.schema_id = schema_id
	info.entity_type = entity_type
	info.display_name = node.display_name if ("display_name" in node) else entity_id
	info.world_position = node.global_position if node is Node3D else hit_position
	info.position = hit_position
	info.node = node
	# Extract npc_data if this is an NPC
	if entity_type == Entity.EntityType.NPC and ("npc_data" in node):
		info.npc_data = node.npc_data

	# Get schema for computed properties
	var schema: Variant = get_schema(schema_id)
	if schema:
		info.actions = schema.available_actions
		info.highlight_color = schema.highlight_color
		info.highlight_size = schema.highlight_size

	return info

## ============================================================================
## QUERY METHODS (for UI, AI, etc.)
## ============================================================================

## Get tooltip data for current target
func get_tooltip_data() -> Dictionary:
	if not has_target():
		return {}

	var data: Dictionary = {
		"target": _current_target.to_dict(),
		"actions": get_available_actions(),
		"schema": null
	}

	var schema = get_schema(_current_target.schema_id)
	if schema:
		data.schema = schema.get_info()

	return data

## Get targets near position
func get_targets_in_radius(origin: Vector3, radius: float, entity_type: int = 0) -> Array:
	_prune_stale()
	var results = []
	for entity_id in _targetables:
		var data = _targetables[entity_id]
		var pos = data.position if data.has("position") else Vector3.ZERO
		if pos.distance_to(origin) <= radius:
			if entity_type == 0 or data.entity_type == entity_type:
				results.append(entity_id)
	return results

## ============================================================================
## EVENT HANDLERS
## ============================================================================

func _on_entity_spawned(entity, _metadata: SpawnMetadata) -> void:
	# Entities are Nodes, not Dictionaries: use the `in` operator for
	# property presence and avoid Object.get(key, default) (removed in 4.7.2).
	if entity == null or not ("entity_id" in entity):
		return
	var entity_type: int = entity.entity_type if "entity_type" in entity else 0
	var schema_id: String = _entity_type_to_schema.get(entity_type, "")
	if schema_id == "":
		schema_id = _infer_schema_id(entity)

	register_targetable(
		entity.entity_id,
		schema_id,
		entity,
		entity.display_name if "display_name" in entity else entity.entity_id,
		entity.global_position if entity is Node3D else Vector3.ZERO,
		entity_type
	)

func _on_entity_despawned(entity, _metadata: SpawnMetadata) -> void:
	if entity != null and "entity_id" in entity:
		unregister_targetable(entity.entity_id)

func _on_entity_died(entity, _killer, _metadata: SpawnMetadata) -> void:
	if entity != null and "entity_id" in entity:
		# Optionally clear target if they died
		if _current_target and _current_target.id == entity.entity_id:
			# Don't auto-clear, let player decide
			pass

## Connected to EventHub.skill_executed (caster_id, skill_id, target_ids)
## -- the STRING-typed hub signal, not CombatSystem's object-typed one.
## Node/Resource annotations here made every emit throw a conversion
## error (R29).
func _on_skill_executed(_caster_id: String, _skill_id: String, _targets: Array) -> void:
	# Could trigger targeting-related logic
	pass

## ============================================================================
## HELPERS
## ============================================================================

func _add_to_history(target: TargetInfo) -> void:
	_target_history.push_front(target)
	if _target_history.size() > MAX_HISTORY:
		_target_history.pop_back()

func _get_player_permission_level(player_id: String = "") -> int:
	var who: String = player_id if player_id != "" else _local_player_id
	if who == "":
		return 0
	if _perm_svc():
		return _perm_svc().get_player_level(who)
	return 0

func _is_target_online(target_id: String) -> bool:
	if _pm():
		return _pm().is_player_online(target_id)
	return false

func _infer_schema_id(entity: Node) -> String:
	# Try to infer schema from entity type (`in` probe: Object.has() does not
	# exist in Godot 4 and Node3D-based entities arrive here).
	if ("entity_type" in entity):
		match entity.entity_type:
			1: return "player"  # PLAYER
			2: return "enemy"    # ENEMY
			3: return "npc"      # NPC
	return ""

## ============================================================================
## 3D HIGHLIGHT MANAGEMENT
## ============================================================================

## Update 3D highlight for target
func _update_3d_highlight(target: TargetInfo) -> void:
	if not target:
		_hide_3d_highlight()
		return

	var highlight_color := target.highlight_color
	var highlight_size := target.highlight_size
	var target_pos := target.world_position

	if target.node is Node3D:
		target_pos = target.node.global_position

	_create_or_update_highlight_mesh(target_pos, highlight_color, highlight_size, target.entity_type)

## THE RING'S SEAT AND ITS GLOW ARE NAMED LAW, not numbers in a builder.
##
## SEAT: a ring marks the ground a body stands on. A body's own position IS its
## contact point (rounds 78/86 put every body on the DRAWN surface), so the ring
## inherits that seat plus one named lift instead of re-deriving a ground height
## here -- a second derivation is how two surfaces disagree.
##
## GLOW: the ring is unshaded on purpose (a decal must read at night), so its
## emission is the only thing between it and a bright blob. It used to pulse to
## 3.0 while the builder below re-called `_start_highlight_pulse()` on every
## targeting update; the 800x450 night frame read a solid glowing GREEN ellipse
## over the grass with no shadow. Emission now lives between 0.9 and 1.5, the
## ink is 0.30 alpha, and the pulse is started ONCE.
##
## WHY THOSE NUMBERS (round 99): a 13.4 m target showed NO ring in a night frame.
## The ring is a flat annulus at 0.22 alpha whose glow sat at 1.0, so its composed
## pixel over the measured night ground ((22,40,30), luma 0.131) was 2.08x that
## ground -- below the 2.3x a decal needs to read on a dark plain, and its band
## was only 16 % of the radius, so at 13 m it was a hairline. The ink is now the
## ceiling the 0.3 decal law allows, the pulse runs 0.9..1.5 (the sibling
## `test_world_labels` glare ceiling), and the band is 22 % -- composed pixel
## 2.45x..2.58x the night ground, 38 % thicker, with the one-mesh / one-tween law
## untouched.
## The ring's band as a fraction of its radius: a hairline at 16 % vanished on a
## 13 m target, so it carries 22 % of the radius as ink.
const HIGHLIGHT_BAND := 0.22
## 0.29, not 0.30: the decal law's ceiling is `<= 0.3`, and a float32 0.30 lands
## a hair ABOVE the double 0.3 the sibling gate compares against (measured: the
## built material read 0.30 and `test_world_labels` failed the ceiling by an
## epsilon). The ink is the allowance minus one step, not a broken law.
const HIGHLIGHT_LIFT := 0.08
const HIGHLIGHT_ALPHA := 0.29
const HIGHLIGHT_EMISSION := 1.5
const HIGHLIGHT_PULSE_LOW := 0.9
const HIGHLIGHT_PULSE_HIGH := 1.5

## The measured night ground the ring must beat (the grass lane's own reading,
## sRGB 8-bit: (22,40,30)). A decal's floor is a RATIO against its ground, not a
## constant, so a brighter world raises the bar with it.
const NIGHT_GROUND := Color(22.0 / 255.0, 40.0 / 255.0, 30.0 / 255.0)
## The composed pixel of the ring: an unshaded albedo (colour at HIGHLIGHT_ALPHA)
## plus its emission, blended over `ground` at that alpha. Used by the gate and
## by `ring_read_ratio` so a future ink change is judged against the same law.
static func ring_pixel(color: Color, emission: float, alpha: float = -1.0,
		ground: Color = NIGHT_GROUND) -> Color:
	var ink := Color(
		minf(1.0, color.r * (1.0 + emission)),
		minf(1.0, color.g * (1.0 + emission)),
		minf(1.0, color.b * (1.0 + emission)), 1.0)
	var ink_alpha: float = HIGHLIGHT_ALPHA if alpha < 0.0 else alpha
	return ground.lerp(ink, ink_alpha)

## How many times the night ground's own luma this ink reads at `emission`.
## `alpha` is the ink's own alpha, so the gate can measure the ink this change
## replaced against the SAME floor (a default of -1 means the live constant).
static func ring_read_ratio(color: Color, emission: float, alpha: float = -1.0,
		ground: Color = NIGHT_GROUND) -> float:
	return ring_pixel(color, emission, alpha, ground).get_luminance() / maxf(ground.get_luminance(), 0.0001)

## THE RING MUST READ ON GRASS IN DAYLIGHT TOO (round 101).
##
## Round 99 graded ONE ink -- `Color(0.2, 0.9, 0.3)`, a green this game never
## ships -- and passed it against the NIGHT ground. The ink a live enemy target
## actually gets is `target_enemy.tres`'s `Color(1.0, 0.2, 0.2)`, and a look lane
## proved it does not read: a targeted dummy 9.4 m away showed no ring, and a
## red ink at 0.29 alpha over grass composites to a muddy brown. Two things were
## wrong, and they are fixed together:
##
##   1. THE FLOOR WAS NOT ACHIEVABLE BY A SATURATED HUE. At the decal alpha the
##      composed pixel can move at most 29 % toward the ink, so reaching 2.3x a
##      dark ground needs an ink luma >= 0.76 -- only a near-white can. A red
##      ring therefore CANNOT pass, and no amount of tuning would fix it.
##   2. THE GATE NEVER ASKED ABOUT THE DAY. The player fights in daylight; a
##      ring that reads at night and reads as a brown smudge at noon is not a
##      ring. There is no day ground in the night law at all.
##
## The law is now: the AUTHORED hue names the identity, and `highlight_ink()`
## lifts it to the luma floor before it is ever drawn, so every shipped schema
## passes against BOTH grounds. Red is a pale pink ring; that is the price of
## alpha 0.29 and it is visible, which a muddy brown is not.
##
## The day ground is the grass lane's own daylight reading (sRGB (120,124,87));
## the night ground is its night reading (22,40,30). Both are RATIOS, so a
## brighter world raises the bar with it.
const DAY_GRASS := Color(120.0 / 255.0, 124.0 / 255.0, 87.0 / 255.0)
## The ink's own luma floor. Chosen so a saturated hue (red 0.365) lifts by a
## small, named whiten, and so the composed pixel clears the night floor at the
## pulse's dimmest -- measured 2.49x for red, 2.65x for gold, 2.61x for blue.
const HIGHLIGHT_INK_MIN_LUMA := 0.55
## A decal reads on a dark field at 2.3x its ground luma (round 99's reading).
const RING_NIGHT_FLOOR := 2.30
## In daylight the ground is already bright, so luminance can only rise a
## little: a ring reads by BEING a different colour, not by being brighter.
## Measured across every shipped schema: 1.23x..1.32x the grass luma, with one
## channel 21..49 levels off the grass. The floors are the smaller of those.
const RING_DAY_LUMA_FLOOR := 1.15
const RING_DAY_CHANNEL_FLOOR := 20.0
## The ring's own apparent size, used to say WHY the ink has to carry: a band
## thinner than a few pixels cannot be seen whatever its colour.
static func ring_band_px(distance_m: float, size_m: float,
		frame_h: int = 450, v_fov_deg: float = 75.0) -> float:
	if distance_m <= 0.0:
		return 0.0
	var px_per_m: float = float(frame_h) / (2.0 * distance_m * tan(deg_to_rad(v_fov_deg) * 0.5))
	return maxf(size_m * HIGHLIGHT_BAND, 0.02) * px_per_m

## Lift an authored ink to the luma floor WITHOUT losing its hue. `lerp` toward
## white is the only mix that raises luma monotonically, and its amount has a
## closed form: luma(c + t*(1-c)) = Lc + t*(1-Lc).
static func highlight_ink(authored: Color) -> Color:
	var c := Color(authored.r, authored.g, authored.b, 1.0)
	var luma: float = c.get_luminance()
	if luma >= HIGHLIGHT_INK_MIN_LUMA:
		return c
	var t: float = clampf((HIGHLIGHT_INK_MIN_LUMA - luma) / maxf(1.0 - luma, 0.0001), 0.0, 1.0)
	return Color(c.r + (1.0 - c.r) * t, c.g + (1.0 - c.g) * t, c.b + (1.0 - c.b) * t, 1.0)

## How far, in 8-bit levels, the ring's composed pixel moves the WORST channel
## off the grass it lies on. A ring reads in daylight by being a different
## colour, so this is the separation law (a blue ring barely brightens grass but
## moves its blue by ~49 levels).
static func ring_day_separation(color: Color, emission: float, alpha: float = -1.0) -> float:
	var pixel: Color = ring_pixel(color, emission, alpha, DAY_GRASS)
	var worst: float = 0.0
	for delta in [absf(pixel.r - DAY_GRASS.r), absf(pixel.g - DAY_GRASS.g), absf(pixel.b - DAY_GRASS.b)]:
		worst = maxf(worst, float(delta) * 255.0)
	return worst

## The day counterpart of `ring_read_ratio`.
static func ring_day_ratio(color: Color, emission: float, alpha: float = -1.0) -> float:
	return ring_pixel(color, emission, alpha, DAY_GRASS).get_luminance() / maxf(DAY_GRASS.get_luminance(), 0.0001)

## The up a ring seats on: the body's own radial (a globe position's own normal),
## or world +Y when the position has no direction (the origin). ONE reader, so
## the ring's seat and its plane can never disagree about which way is up.
static func highlight_up(body_position: Vector3) -> Vector3:
	if body_position.length_squared() < 0.000001:
		return Vector3.UP
	return body_position.normalized()

## Where a ring sits for a body at `body_position` (its own contact point).
## The lift runs along the body's OWN up -- the radial on the globe -- never
## world +Y: away from the pole, a world-Y lift slides the decal along the
## radial's tangent component, so the ring leaves the contact point it marks
## (measured at 45 deg north, the radial is (0.707, 0.707, 0): a world-Y lift is
## 0.0566 m along the radial and 0.0566 m sideways, a 45 deg miss).
static func highlight_seat(body_position: Vector3) -> Vector3:
	return body_position + highlight_up(body_position) * HIGHLIGHT_LIFT

## THE RING LIES IN THE GROUND'S OWN PLANE. The mesh is an annulus in local XZ
## with +Y as its normal, and the world is a SPHERE, so a ring rotated by
## nothing is parallel to the ground only at the +Y pole: everywhere else it
## cuts into the terrain and disappears. The basis maps the mesh's +Y to the
## body's own radial `up`, so the decal is tangent at every seat -- the same
## frame `Spherical.tangent_east_north` gives the compass and the props.
static func highlight_basis(body_position: Vector3) -> Basis:
	var up: Vector3 = highlight_up(body_position)
	var hint: Vector3 = Vector3(0, 1, 0)
	if absf(up.dot(hint)) > 0.999:
		hint = Vector3(1, 0, 0)
	var east: Vector3 = (hint - up * hint.dot(up)).normalized()
	return Basis(east, up, east.cross(up))

## Create or update highlight mesh
func _create_or_update_highlight_mesh(position: Vector3, color: Color, size: float, entity_type: int) -> void:
	var world_root := _get_world_root()
	if not world_root:
		return

	if not _highlight_node or not is_instance_valid(_highlight_node):
		_highlight_node = Node3D.new()
		_highlight_node.name = "TargetingHighlight"
		world_root.add_child(_highlight_node)

	if not _highlight_mesh or not is_instance_valid(_highlight_mesh):
		_highlight_mesh = MeshInstance3D.new()
		_highlight_node.add_child(_highlight_mesh)

	if _highlight_material == null or not is_instance_valid(_highlight_material):
		_highlight_material = StandardMaterial3D.new()
		_highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_highlight_material.emission_enabled = true
		_highlight_material.emission_energy_multiplier = HIGHLIGHT_EMISSION
		_highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# A DECAL IS NOT A SOLID: it must not vanish because the camera is on
		# the other side of it. The ring's winding (IcosahedralFaces.front_order
		# with outward = +Y) and Godot's clockwise-front rule disagree in the
		# comment above it, and a live 800x450 frame at 4.6 m (targeted dummy,
		# nameplate and HP bar up) showed NO ring -- the cull test this material
		# never had. CULL_DISABLED settles the winding question at the one place
		# it can be settled, and costs one extra draw of a 64-triangle annulus.
		_highlight_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_highlight_mesh.material_override = _highlight_material
	# A ring is ONE colour and ONE radius for its whole life; only the target's
	# identity changes, so the mesh is rebuilt on a radius change and never per
	# frame (the old code allocated a material AND a 32-segment ArrayMesh on
	# every targeting update, then restarted the pulse tween on each one).
	# THE INK IS LIFTED HERE, NOT BY THE SCHEMA. The authored colour names the
	# identity (enemy red, NPC gold, player blue) and `highlight_ink` raises it
	# to the luma floor, because a saturated hue at 0.29 alpha cannot clear the
	# night floor on its own (see the law above the constants). One law, every
	# schema, both grounds.
	var ink: Color = highlight_ink(color)
	_highlight_material.albedo_color = Color(ink.r, ink.g, ink.b, HIGHLIGHT_ALPHA)
	_highlight_material.emission = ink
	if _highlight_mesh.mesh == null or not is_equal_approx(_highlight_radius, size):
		_highlight_mesh.mesh = _create_ring_mesh(size)
		_highlight_radius = size
	# Position AND plane: the ring is tangent to the ground at its seat, so a
	# body on a slope (or anywhere off the pole) is marked by a ring that lies
	# ON the ground instead of cutting into it.
	_highlight_node.global_transform = Transform3D(highlight_basis(position), highlight_seat(position))
	_highlight_node.visible = true
	if _highlight_tween == null or not _highlight_tween.is_valid():
		_start_highlight_pulse()

## Create the ring mesh for the target highlight: a flat annulus in the XZ
## plane, read from ABOVE. Two rims share one index scheme -- 0..segments is
## the outer rim, segments+1..2*segments+1 the inner one -- so the quad strip
## between them needs both.
##
## WINDING: a decal read from above must be a FRONT face from above, and
## Godot's front faces are clockwise, i.e. the right-hand normal points DOWN
## (away from the viewer). IcosahedralFaces.front_facing owns that rule
## (engine anchor: a stock SphereMesh reads 1024/1024 inward), so the order
## is ASKED FOR with outward = +Y instead of hand-typed here.
## This mesh used to emit only the outer rim while the index array addressed
## the inner one, so half its triangles named vertices that did not exist.
func _create_ring_mesh(radius: float) -> ArrayMesh:
	var array_mesh := ArrayMesh.new()
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var colors := PackedColorArray()

	var segments := 32
	var band: float = maxf(radius * HIGHLIGHT_BAND, 0.02)
	var inner: float = maxf(radius - band, radius * 0.4)
	for i in range(segments + 1):
		var angle := TAU * i / segments
		verts.append(Vector3(cos(angle) * radius, 0, sin(angle) * radius))
		colors.append(Color(1, 1, 1, 1))
	for i in range(segments + 1):
		var angle := TAU * i / segments
		verts.append(Vector3(cos(angle) * inner, 0, sin(angle) * inner))
		colors.append(Color(1, 1, 1, 1))

	for i in range(segments):
		var o0: int = i
		var o1: int = i + 1
		var i0: int = segments + 1 + i
		var i1: int = segments + 2 + i
		for tri in [[o0, o1, i0], [o1, i1, i0]]:
			for k in IcosahedralFaces.front_order(verts[tri[0]], verts[tri[1]], verts[tri[2]], Vector3.UP):
				indices.append(tri[k])

	# add_surface_from_arrays needs the full Mesh.ARRAY_MAX-sized array
	# with each stream at its own index. The old 3-element [verts,
	# indices, colors] list failed the guard ("p_arrays.size() !=
	# ARRAY_MAX"), so the ring mesh got no surface and the target
	# highlight never rendered.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_COLOR] = colors
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return array_mesh

## Start highlight pulse animation
## Start the pulse ONCE. A second call while the loop is alive is a no-op: the
## old code killed and rebuilt the tween on every targeting update, which is a
## strobe (and a new object) at the frame rate.
func _start_highlight_pulse() -> void:
	if not _highlight_pulse_enabled or not _highlight_mesh:
		return
	if _highlight_tween != null and _highlight_tween.is_valid():
		return

	var mat := _highlight_mesh.material_override as StandardMaterial3D
	if mat == null:
		return
	mat.emission_energy_multiplier = HIGHLIGHT_EMISSION
	_highlight_tween = create_tween()
	_highlight_tween.set_loops()
	_highlight_tween.tween_property(mat, "emission_energy_multiplier", HIGHLIGHT_PULSE_LOW, 0.5)
	_highlight_tween.tween_property(mat, "emission_energy_multiplier", HIGHLIGHT_PULSE_HIGH, 0.5)

## Stop highlight pulse
func _stop_highlight_pulse() -> void:
	if _highlight_tween:
		_highlight_tween.kill()
		_highlight_tween = null

## Hide 3D highlight
func _hide_3d_highlight() -> void:
	_stop_highlight_pulse()
	if _highlight_node and is_instance_valid(_highlight_node):
		_highlight_node.visible = false

## Get world root for highlights
func _get_world_root() -> Node3D:
	var scene_root := get_tree().root
	if scene_root:
		var existing := scene_root.find_child("Highlights", false, false)
		if existing:
			return existing as Node3D
		var container := Node3D.new()
		container.name = "Highlights"
		scene_root.add_child(container)
		return container
	return null

## Enable/disable highlight pulsing
func set_highlight_pulse(enabled: bool) -> void:
	_highlight_pulse_enabled = enabled
	if not enabled:
		_stop_highlight_pulse()
	elif _highlight_node and _highlight_node.visible:
		_start_highlight_pulse()

## Get current highlight state
func is_highlight_visible() -> bool:
	return _highlight_node and _highlight_node.visible

## ============================================================================
## STATIC UTILITIES
## ============================================================================

## Convert entity type int to human-readable string
## Uses Entity.EntityType (see core/entities/entity.gd)
static func entity_type_to_string(entity_type: int) -> String:
	match entity_type:
		Entity.EntityType.PLAYER: return "Player"
		Entity.EntityType.ENEMY: return "Enemy"
		Entity.EntityType.NPC: return "NPC"
		Entity.EntityType.DESTRUCTIBLE: return "Destructible"
		Entity.EntityType.OBJECT: return "Object"
		Entity.EntityType.TELEPORT: return "Teleport"
		Entity.EntityType.LOOT: return "Loot"
		_: return "Unknown"

## Convert entity type string to int
static func string_to_entity_type(type_str: String) -> int:
	match type_str.to_lower():
		"player": return Entity.EntityType.PLAYER
		"enemy": return Entity.EntityType.ENEMY
		"npc": return Entity.EntityType.NPC
		"destructible": return Entity.EntityType.DESTRUCTIBLE
		"object": return Entity.EntityType.OBJECT
		"teleport": return Entity.EntityType.TELEPORT
		"loot": return Entity.EntityType.LOOT
		_: return Entity.EntityType.NONE
