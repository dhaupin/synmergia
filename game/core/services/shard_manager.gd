## ShardManager - Multi-shard/multi-server support
## Manages shard ID, player routing, and cross-shard awareness
extends Node
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const MeshRole = preload("res://core/mesh/mesh_role.gd")
const ShardTuning = preload("res://core/progression/shard_tuning.gd")
const LevelCurveScript = preload("res://core/progression/level_curve.gd")
## The one ceiling a shard process can hold: its ENet transport
## (GameConfig.Network.MAX_PLAYERS = 100). One shard process = one transport,
## so a cap above this is a number the process cannot keep.
const GameConfigScript = preload("res://core/autoload/game_config.gd")
const MAX_PLAYERS_PER_SHARD_CEILING: int = GameConfigScript.Network.MAX_PLAYERS

# Shard identification
var shard_id: String = "shard_1"
var shard_name: String = "Alpha"
var is_primary: bool = true

# World configuration
var world_name: String = "Synmergia"
var world_size_km2: float = 200.0  # ~200 sq km default (bigger than RYL2, massive)
## The shard's player cap. It starts at the transport ceiling (100), never
## 5000: one process cannot hold 5000 ENet connections. configure() refuses a
## cap above MAX_PLAYERS_PER_SHARD_CEILING by name, and player_connected()
## refuses a player at the cap instead of counting past it.
var max_players_per_shard: int = MAX_PLAYERS_PER_SHARD_CEILING

# Shard state
var _online_players: int = 0
var _server_status: String = "online"  # online, maintenance, full

# Cross-shard awareness (for future meshing)
var _connected_shards: Array[String] = []
var _shard_info: Dictionary = {}  # shard_id -> {name, players, status}
const _kv_prefix := "shard:"

signal shard_status_changed(shard_id: String, status: String)
signal player_count_changed(count: int)

func _ready() -> void:
	_apply_env_config()
	_load_shards()
	_register_with_coordinator()
	_apply_shard_tuning()
	_connect_tuning_listener()
	GameLog.info("ShardManager: Ready as %s (%s)" % [shard_id, shard_name])

## Phase 3.1: apply this shard's LOCAL progression overrides (if any)
## into LevelCurve. A LOCAL READ only -- shared/hashed state stays uniform.
## ShardParameters is an earlier autoload, so it is ready here.
func _apply_shard_tuning() -> void:
	var sp = get_node_or_null("/root/ShardParameters")
	if sp == null:
		return
	if ShardTuning.apply(shard_id, sp):
		GameLog.info("ShardManager: applied shard tuning for %s (cap=%d, xp_ratio=%.3f)" % [
			shard_id, LevelCurveScript.max_level(), LevelCurveScript.effective_band_step()])

## Re-apply tuning whenever a tuning parameter is written for THIS shard,
## so an operator can flip a running shard's numbers without a reboot.
func _connect_tuning_listener() -> void:
	var sp = get_node_or_null("/root/ShardParameters")
	if sp == null or not sp.has_signal("param_applied"):
		return
	if not sp.param_applied.is_connected(_on_tuning_param_applied):
		sp.param_applied.connect(_on_tuning_param_applied)

func _on_tuning_param_applied(sid: String, param_name: String, _value: Variant, _actor_id: String) -> void:
	if sid != shard_id:
		return
	if not ShardTuning.tuning_param_names().has(param_name):
		return
	_apply_shard_tuning()

## Apply deployment identity from the environment (container mesh).
## Absent env vars leave the defaults untouched, so dev/CI boots are
## byte-identical to before this leg existed. An EMPTY value counts as
## absent: compose passes `SHARD_ID=${SHARD_ID:-}`, which is present but
## empty when unset.
func _apply_env_config() -> void:
	var config := {}
	# THE MESH ROLE LAW (Phase 3): MeshRole owns identity resolution. An
	# explicit SHARD_ID wins; MESH_AUTOSHARD with SHARD_ID unset derives a
	# unique id from HOSTNAME (docker --scale); neither -> shard_1 (dev
	# default, byte-identical to before this leg existed).
	var shard_id := MeshRole.shard_id()
	if OS.get_environment("SHARD_ID").strip_edges() != "" or MeshRole.autoshard_enabled():
		config["shard_id"] = shard_id
		# Name defaults to the id so a mesh reads as shard_2/shard_2, not
		# shard_2/Alpha, unless SHARD_NAME is given explicitly.
		config["shard_name"] = _env_str("SHARD_NAME") if _env_str("SHARD_NAME") != "" else shard_id
	elif _env_str("SHARD_NAME") != "":
		config["shard_name"] = _env_str("SHARD_NAME")
	if _env_str("IS_PRIMARY") != "":
		config["is_primary"] = _env_bool("IS_PRIMARY", true)
	if _env_str("WORLD_SIZE_KM2") != "":
		config["world_size_km2"] = float(_env_str("WORLD_SIZE_KM2"))
	if _env_str("MAX_PLAYERS_PER_SHARD") != "":
		config["max_players_per_shard"] = int(_env_str("MAX_PLAYERS_PER_SHARD"))
	if config.is_empty():
		return
	configure(config)

## Read an env var, treating empty/whitespace as absent.
static func _env_str(name: String) -> String:
	return OS.get_environment(name).strip_edges()

## Announce this shard to the coordinator so the mesh registry sees it.
## CoordinatorService is an earlier autoload (project.godot order), so it
## is ready here. Silently skips if it is absent (e.g. isolated tests).
##
## A COORDINATOR container is NOT a shard (Phase 3): it runs ShardManager
## too, but must never register a phantom default shard (its default id is
## shard_1) into its own registry -- only real shard containers announce.
func _register_with_coordinator() -> void:
	if MeshRole.is_coordinator():
		return
	var coord = get_node_or_null("/root/CoordinatorService")
	if coord == null:
		return
	var info := {
		"name": shard_name,
		"is_primary": is_primary,
		"world_name": world_name,
		"max_players": max_players_per_shard,
	}
	if coord.has_method("register_shard"):
		coord.register_shard(shard_id, info)
	# Phase 3: also announce on the mesh topic so a coordinator in ANOTHER
	# process ingests this shard (a no-op in-process / when unwired).
	if coord.has_method("announce_self_to_mesh"):
		coord.announce_self_to_mesh(shard_id, info)

static func _env_bool(name: String, default: bool) -> bool:
	var raw := OS.get_environment(name).strip_edges().to_lower()
	if raw == "":
		return default
	return raw in ["1", "true", "yes", "on"]

## Configure this shard. Returns {ok, reason}; a cap outside
## 1..MAX_PLAYERS_PER_SHARD_CEILING is REFUSED by name and nothing changes,
## so a shard can never advertise a player count its transport cannot hold.
func configure(config: Dictionary) -> Dictionary:
	var requested: int = int(config.get("max_players_per_shard", MAX_PLAYERS_PER_SHARD_CEILING))
	if requested < 1 or requested > MAX_PLAYERS_PER_SHARD_CEILING:
		var why := "max_players_per_shard %d is outside 1..%d (one shard process holds one transport of %d slots); keeping %d" % [
			requested, MAX_PLAYERS_PER_SHARD_CEILING, MAX_PLAYERS_PER_SHARD_CEILING, max_players_per_shard]
		GameLog.error("ShardManager: refused config: %s" % why)
		return {"ok": false, "reason": why}
	shard_id = config.get("shard_id", "shard_1")
	shard_name = config.get("shard_name", "Alpha")
	is_primary = config.get("is_primary", true)
	world_name = config.get("world_name", "Synmergia")
	world_size_km2 = config.get("world_size_km2", 200.0)
	max_players_per_shard = requested

	GameLog.info("ShardManager: Configured as %s (%s), world size: %.0f km2, player cap: %d" % [shard_id, shard_name, world_size_km2, max_players_per_shard])
	return {"ok": true, "reason": ""}

## Start the shard server (initialize state, accept players)
func start_server() -> void:
	_server_status = "online"
	shard_status_changed.emit(shard_id, _server_status)
	GameLog.info("ShardManager: Server started for %s" % shard_id)


## Player tracking. A player at the cap is REFUSED by name (returns false and
## logs) instead of being counted past the limit the shard can hold.
func player_connected() -> bool:
	if is_full():
		GameLog.warn("ShardManager: shard %s is full (cap %d); refusing player" % [shard_id, max_players_per_shard])
		return false
	_online_players += 1
	player_count_changed.emit(_online_players)
	return true

func player_disconnected() -> void:
	_online_players = max(0, _online_players - 1)
	player_count_changed.emit(_online_players)

func get_player_count() -> int:
	return _online_players

func is_full() -> bool:
	return _online_players >= max_players_per_shard

## Server status
func set_status(status: String) -> void:
	_server_status = status
	shard_status_changed.emit(shard_id, status)
	GameLog.info("ShardManager: Status changed to %s" % status)

func get_status() -> String:
	return _server_status

## Cross-shard info (for future meshing)
func register_connected_shard(other_shard_id: String, info: Dictionary = {}) -> void:
	if not _connected_shards.has(other_shard_id):
		_connected_shards.append(other_shard_id)
	_shard_info[other_shard_id] = info
	_persist_shard(other_shard_id)
	GameLog.debug("ShardManager: Connected to shard %s" % other_shard_id)

func unregister_shard(other_shard_id: String) -> void:
	_connected_shards.erase(other_shard_id)
	_shard_info.erase(other_shard_id)
	_persist_shard(other_shard_id)
	GameLog.debug("ShardManager: Disconnected from shard %s" % other_shard_id)

func get_connected_shards() -> Array[String]:
	return _connected_shards


## Every shard id this process knows: itself first, then the connected
## (registry) shards, deduped and sorted. The operator tuning surface
## lists these; unknown ids still resolve a parameter (local tree).
func mesh_shards() -> Array[String]:
	var out: Array[String] = []
	if shard_id != "":
		out.append(shard_id)
	for sid in _connected_shards:
		if not out.has(sid):
			out.append(sid)
	out.sort()
	return out

func get_shard_info(shard_id: String) -> Dictionary:
	return _shard_info.get(shard_id, {})

## For transferring players between shards (future)
func can_transfer_to(target_shard_id: String) -> bool:
	if target_shard_id == shard_id:
		return true  # Local transfer

	if not _connected_shards.has(target_shard_id):
		return false

	var info = _shard_info.get(target_shard_id, {})
	return info.get("status", "") == "online" and info.get("players", 0) < info.get("max_players", MAX_PLAYERS_PER_SHARD_CEILING)

## World coordinates (for seamless world)
# Converts local position to world-wide coordinates
var _world_offset_x: float = 0.0
var _world_offset_z: float = 0.0

func set_world_offset(offset_x: float, offset_z: float) -> void:
	_world_offset_x = offset_x
	_world_offset_z = offset_z

func get_world_offset() -> Vector2:
	return Vector2(_world_offset_x, _world_offset_z)

func local_to_world(local_pos: Vector3) -> Vector3:
	return Vector3(local_pos.x + _world_offset_x, local_pos.y, local_pos.z + _world_offset_z)

func world_to_local(world_pos: Vector3) -> Vector3:
	return Vector3(world_pos.x - _world_offset_x, world_pos.y, world_pos.z - _world_offset_z)

## Generate shard config for new shards (admin tool)
static func generate_shard_config(shard_number: int, total_shards: int, world_size: float) -> Dictionary:
	var row = (shard_number - 1) / 4
	var col = (shard_number - 1) % 4

	# Divide world into grid for sharding
	var world_per_shard = world_size / sqrt(total_shards)
	var offset_x = col * world_per_shard * 1000  # Convert km to units (assuming 1 unit = 1m)
	var offset_z = row * world_per_shard * 1000

	return {
		"shard_id": "shard_%d" % shard_number,
		"shard_name": "Shard %d" % shard_number,
		"is_primary": shard_number == 1,
		"world_offset_x": offset_x,
		"world_offset_z": offset_z,
		"world_size_km2": world_per_shard * world_per_shard
	}

func _load_shards() -> void:
	var ds := DictStore.new()
	var keys: Array = ds.all_keys()
	for key in keys:
		if key.begins_with(_kv_prefix):
			var shard_id: String = key.substr(_kv_prefix.length())
			var data: Dictionary = ds.get_kv(key)
			if not data.is_empty():
				_shard_info[shard_id] = data
				if not _connected_shards.has(shard_id):
					_connected_shards.append(shard_id)
	GameLog.info("ShardManager: Loaded %d shards from persistence" % _shard_info.size())

func _persist_shard(shard_id: String) -> void:
	var ds := DictStore.new()
	var key := _kv_prefix + shard_id
	if _shard_info.has(shard_id) and not _shard_info[shard_id].is_empty():
		ds.set_kv(key, _shard_info[shard_id])
	else:
		ds.erase(key)
