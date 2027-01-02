## CoordinatorService - Cross-shard state and event coordination
##
## Phase 3+ extract: separates cross-shard coordination from
## per-shard Godot processes into a dedicated coordinator process.
## Implements HLC event routing, shard registry, player routing,
## and cross-shard state pointers for player-placed content.
##
## This service is a pure data-processing service. It does NOT
## depend on the Godot scene system. Extends Node only for
## autoload compatibility.
##
## Cross-shard event format (JSON):
##   {"event_type": str, "source_shard": str,
##    "source_entity_id": str, "payload": dict,
##    "hlc_timestamp": int}
##
## Cross-shard pointer format:
##   {house_id: {shard_id, coord_x, coord_y, coord_z,
##               owner, state_hash}}
##
## Autoload order: CoordinatorService must be listed BEFORE
## any service that references it in _ready (per AGENTS.md
## autoload ordering rules).

extends Node
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const ShardBusRegistry = preload("res://core/mesh/shard_bus_registry.gd")
const MeshRole = preload("res://core/mesh/mesh_role.gd")

signal shard_registered(shard_id: String, info: Dictionary)
signal shard_unregistered(shard_id: String)
signal cross_shard_event_emitted(event: Dictionary)
signal player_shard_changed(player_id: String, from_shard: String, to_shard: String)
signal player_handoff(player_id: String, from_shard: String, to_shard: String, reason: String)
signal shard_status_changed(shard_id: String, status: String)

const _kv_prefix := "coordinator:"
## The one broadcast topic every shard subscribes to. publish() fans a
## message out to every OTHER subscriber, so one topic carries the whole
## mesh's cross-shard traffic without echo.
const BUS_TOPIC := "coordinator:events"
## Registry traffic rides its OWN topic so mesh bookkeeping never mixes
## with gameplay events on BUS_TOPIC (the tick consumes those as world
## events). Every container subscribes; a shard announces here and the
## coordinator ingests it -- this is what makes the registry span
## PROCESSES, not just one container's memory.
const MESH_TOPIC := "coordinator:mesh"
const MSG_REGISTER := "mesh_register"
const MSG_UNREGISTER := "mesh_unregister"
## Targeted cross-shard routing (mesh receipt, T144-SYN-EMGD9): shards publish
## route requests to ROUTE_TOPIC (only the coordinator subscribes); each tick
## the coordinator resolves the destination and publishes a routed envelope to
## the destination shard's own topic SHARD_TOPIC_PREFIX + shard_id.
const ROUTE_TOPIC := "coordinator:route"
const SHARD_TOPIC_PREFIX := "coordinator:shard:"
## Seam band reads (the first hop of the 50 shards x 100 design,
## T0G33P-SYN-8ZKNJ). A shard standing on a seam asks the coordinator to carry a
## BAND READ to the shard that owns the chunks across it: the coordinator
## resolves the owner, forwards the request, and forwards the answer back. The
## stage has its own cap INSIDE the existing tick budget -- COORD_ROUTE_READ_MAX_US,
## never the budget itself -- and a ZERO cap refuses every request by name
## (SeamBand.REFUSE_BUDGET), which is the fails-first door. COORD_ROUTE_READ_MAX_US=0
## in the environment is how a receipt proves the foreign half goes absent.
const BAND_TOPIC := SeamBand.TOPIC_BAND
const COORD_ROUTE_READ_MAX_US: int = 6000
const COORDINATOR_TICK_BUDGET_MS: float = 50.0
const COORDINATOR_TICK_BUDGET_US: int = 50000
const COORDINATOR_DRAIN_RESERVE_US: int = 2000
## Round 11 strict wall gate: stop starting new coordinator work well before
## the 50 ms wall budget so OS scheduling jitter or a host pause cannot push a
## tick over. At the default 50 ms budget 50% reserve leaves a 25 ms work
## deadline so 5,000 events/s stays inside the budget; excess route/publish
## work carries in FIFO order and drains on the next ticks (the 6 ms median
## leaves spare capacity). Shards keep their 50 ms budget and rely on a short
## broadcast slice + carry queues.
const COORDINATOR_WORK_HEADROOM_PCT: int = 50
const COORDINATOR_MESH_POLL_MAX_US: int = 2000
## Publish at most this many route groups / events per publish_many syscall
## so one batch can never swallow the whole tick deadline while keeping the
## syscall count low at 5,000 events/s / 50 target shards.
const COORDINATOR_PUBLISH_BATCH_GROUPS: int = 12
const COORDINATOR_PUBLISH_BATCH_EVENTS: int = 144
## A per-target routed group is split after this many events so one publish
## call stays small under a backlog drain.
const COORDINATOR_PUBLISH_GROUP_MAX: int = 96
const MSG_SHARD_ROUTE := "shard_route"
const MSG_SHARD_ROUTED := "shard_routed"
const _RATE_LIMIT_WINDOW_SEC: float = 1.0
const _RATE_LIMIT_MAX_QUERIES: int = 10
## One shard process holds one ENet transport, so the default and ceiling
## for a shard's advertised player cap are GameConfig.Network.MAX_PLAYERS.
const GameConfigScript = preload("res://core/autoload/game_config.gd")
const _DEFAULT_MAX_PLAYERS_PER_SHARD: int = GameConfigScript.Network.MAX_PLAYERS
const _DEFAULT_SHARD_STATUS: String = "online"

## All active shard IDs and their configurations
var _shards: Dictionary = {}  # shard_id -> {name, player_count, status, info}

## Player -> shard_id mapping
var _player_shard_map: Dictionary = {}  # player_id -> shard_id

## Player presence tracking: player_id -> {shard_id, last_seen}
var _player_presence: Dictionary = {}  # player_id -> {shard_id, last_seen}

var _handoff_count: int = 0
var _handoff_seq: int = 0
var _handoff_last: Dictionary = {}
var _handoff_refusals: Dictionary = {}  # refusal code -> count
var _handoff_notes: int = 0
## Where each player's CLIENT is connected, learned from the shard's own
## roster_add (its source shard IS the socket shard). A handoff never
## touches this map: ownership moves, the socket does not.
var _socket_shard: Dictionary = {}

## Rate limit tracker for get_online_players: player_id -> [timestamps]
var _rate_limit_tracker: Dictionary = {}  # query_key -> [timestamps]

## Cross-shard pointers: pointer_type -> id -> {shard_id, coord_x, coord_y, coord_z, owner, state_hash}
var _cross_shard_pointers: Dictionary = {}  # pointer_type -> id -> data

## Event queue for pending cross-shard events awaiting dispatch
var _event_queue: Array = []

## Whether the coordinator is fully initialized
var _initialized: bool = false

## HLC logical clock counter (monotonically increasing)
var _hlc_counter: int = 0

## The cross-shard transport seam (Phase 1 of prd-shard-mesh.md). The
## registry seeds a MemoryShardBus; the mesh swaps in a RedisShardBus or a
## TcpShardBus (mesh-broker sidecar).
var _bus_registry = null
var _bus = null
var _bus_self_id: String = ""

## Coordinator tick counters (T144-SYN-EMGD9). coordinator_tick() drains
## ROUTE_TOPIC, resolves each destination, routes it to the target shard's
## topic, and records the tick cost against the 50 ms budget.
var _coord_tick_count: int = 0
var _coord_routed_total: int = 0
var _coord_dropped_total: int = 0
var _coord_by_player_total: int = 0
var _coord_by_shard_total: int = 0
var _coord_roster_messages: int = 0
var _coord_tick_last_us: int = 0
var _coord_tick_max_us: int = 0
var _coord_tick_over_budget: int = 0
var _coord_route_batch_max: int = 0
## Phase maxima inside coordinator_tick (ingest / poll / route / publish) so
## a slow tick can be attributed without re-running under a profiler.
var _coord_phase_ingest_max_us: int = 0
var _coord_phase_poll_max_us: int = 0
var _coord_phase_route_max_us: int = 0
var _coord_phase_publish_max_us: int = 0
## Round 11 (T157-SYN-ZPJ83): budgeted coordinator tick FIFO carry queues.
## Raw route requests, per-target publish groups and mesh registration mail
## wait here when a tick reaches its deadline; nothing is dropped or
## reordered, and the next tick continues from the front.
var _coord_pending_mesh: Array = []
var _coord_pending_route: Array = []
var _coord_pending_publish: Array = []
var _coord_pending_mesh_max: int = 0
var _coord_pending_route_max: int = 0
var _coord_pending_publish_max: int = 0
var _coord_deferred_ticks: int = 0

## Seam band read stage counters (T0G33P-SYN-8ZKNJ). Named band_* so they can
## never be confused with the ROUTE_TOPIC poll debug above (read_io_us /
## read_bytes), which measures a different mailbox.
var _coord_read_budget_us: int = COORD_ROUTE_READ_MAX_US
var _coord_band_requests: int = 0
var _coord_band_forwarded: int = 0
## Client boxes carried (T0G3AM-SYN-C347A): one request can speak for many
## boundary clients, so the cost is per MESSAGE and the reach is per BOX LIST.
## `boxes / forwarded` is the ratio this hop exists to raise.
var _coord_band_boxes: int = 0
var _coord_band_boxes_max: int = 0
var _coord_band_replies: int = 0
var _coord_band_rows: int = 0
var _coord_band_bytes: int = 0
var _coord_band_refused: int = 0
var _coord_band_deferred: int = 0
var _coord_band_us_max: int = 0

## Runtime autoload lookup (script-mode-safe; bare identifiers fail to
## compile in --script mode where autoloads are not registered).
func _autoload(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(name))

## The transport board. Lazily built so it is safe to call before _ready.
func bus_registry():
	if _bus_registry == null:
		_bus_registry = ShardBusRegistry.new()
	return _bus_registry

## The active transport (the registry's default).
func bus():
	if _bus == null:
		_bus = bus_registry().get_default_bus()
	return _bus

## Point the coordinator at a bus and (re)subscribe its self topic. The
## transport is chosen by SHARD_BUS_BACKEND, which defaults to follow
## CACHE_BACKEND: "redis" builds a RedisShardBus and, if it connects,
## makes it the default; anything else (or a failed connect) keeps the
## seeded memory bus (dev/CI unchanged). The self id comes from
## ShardManager when present, else a process fallback, so a single-process
## boot still has a stable inbox key.
func _bind_bus() -> void:
	var want := OS.get_environment("SHARD_BUS_BACKEND")
	if want.is_empty():
		want = "redis" if OS.get_environment("CACHE_BACKEND") == "redis" else "memory"
	if want == "redis":
		var redis_script: GDScript = load("res://core/mesh/redis_shard_bus.gd")
		if redis_script != null and redis_script.can_instantiate():
			var rbus = redis_script.new()
			if rbus.open({}) == 0:
				bus_registry().register(rbus, true)
				_bus = rbus
			else:
				GameLog.warn("CoordinatorService: redis bus unavailable; using memory bus")
	elif want == "tcp":
		var tcp_script: GDScript = load("res://core/mesh/tcp_shard_bus.gd")
		if tcp_script != null and tcp_script.can_instantiate():
			var tbus = tcp_script.new()
			if tbus.open({}) == 0:
				bus_registry().register(tbus, true)
				_bus = tbus
			else:
				GameLog.warn("CoordinatorService: tcp bus unavailable; using memory bus")
	var active = bus()
	if active == null:
		return
	# Phase 3: the self id is the container's MESH identity -- the
	# coordinator id for a coordinator, else the shard id -- so registry
	# traffic and gameplay events key off the same identity the registry
	# reports. MeshRole owns the law (env-only; dev falls back to shard_1).
	_bus_self_id = MeshRole.self_id()
	active.set_self_id(_bus_self_id)
	active.subscribe(BUS_TOPIC)
	active.subscribe(MESH_TOPIC)
	# Only the coordinator consumes ROUTE_TOPIC; shards publish to it.
	if MeshRole.is_coordinator():
		active.subscribe(ROUTE_TOPIC)
		active.subscribe(BAND_TOPIC)
	# The seam read cap is DATA: COORD_ROUTE_READ_MAX_US=0 refuses every band
	# read (the fails-first leg); any positive value caps the stage.
	var read_cap := OS.get_environment("COORD_ROUTE_READ_MAX_US").strip_edges()
	if read_cap != "" and read_cap.is_valid_int():
		_coord_read_budget_us = maxi(0, int(read_cap))
	GameLog.info("CoordinatorService: Cross-shard bus = %s (self=%s, role=%s)" % [active.get_id(), _bus_self_id, MeshRole.resolve()])

## Get the current HLC timestamp (physical + logical)
func _get_hlc_timestamp() -> int:
	_hlc_counter += 1
	return Time.get_unix_time_from_system() * 1000 + _hlc_counter

## Returns the current HLC logical counter
func get_hlc_counter() -> int:
	return _hlc_counter

## === Initialization ===

func _ready() -> void:
	_load_state()
	# Defer past autoload order: CoordinatorService loads BEFORE ShardManager
	# in project.godot, so binding synchronously here would read a missing
	# node and always fall back to "shard_1". The deferred bind sees the real
	# shard id.
	_bind_bus.call_deferred()
	_initialized = true
	GameLog.info("CoordinatorService: Initialized with %d registered shards" % _shards.size())

## Persist coordinator state to DictStore
func _persist_state() -> void:
	var ds := DictStore.new()
	ds.save_batch({
		_kv_prefix + "shards": _shards,
		_kv_prefix + "player_shard_map": _player_shard_map,
		_kv_prefix + "player_presence": _player_presence,
		_kv_prefix + "cross_shard_pointers": _cross_shard_pointers,
		_kv_prefix + "hlc_counter": _hlc_counter,
	})

func _load_state() -> void:
	var ds := DictStore.new()
	var state: Dictionary = ds.load_prefix(_kv_prefix)
	var shards_data: Variant = state.get(_kv_prefix + "shards")
	if shards_data is Dictionary:
		_shards = shards_data
	var psm_data: Variant = state.get(_kv_prefix + "player_shard_map")
	if psm_data is Dictionary:
		_player_shard_map = psm_data
	var pp_data: Variant = state.get(_kv_prefix + "player_presence")
	if pp_data is Dictionary:
		_player_presence = pp_data
	var csp_data: Variant = state.get(_kv_prefix + "cross_shard_pointers")
	if csp_data is Dictionary:
		_cross_shard_pointers = csp_data
	var hlc_data: Variant = state.get(_kv_prefix + "hlc_counter")
	# The JSON envelope types a stored number as a float, so `is int` here
	# never matched and the logical clock restarted at 0 every boot.
	if hlc_data is int or hlc_data is float:
		_hlc_counter = int(hlc_data)
	GameLog.debug("CoordinatorService: Loaded state from persistence")

## === Shard Registry ===

## Register a shard with the coordinator. Called by each shard on boot.
func register_shard(shard_id: String, info: Dictionary) -> void:
	var shard_info := {
		"name": info.get("name", "Unnamed"),
		"player_count": 0,
		"status": _DEFAULT_SHARD_STATUS,
		"max_players": info.get("max_players", _DEFAULT_MAX_PLAYERS_PER_SHARD),
		"world_name": info.get("world_name", "Synmergia"),
		"is_primary": info.get("is_primary", false),
		"registered_at": Time.get_unix_time_from_system(),
		"info": info
	}
	_shards[shard_id] = shard_info
	shard_registered.emit(shard_id, shard_info)
	shard_status_changed.emit(shard_id, _DEFAULT_SHARD_STATUS)
	_persist_state()
	GameLog.info("CoordinatorService: Registered shard %s (%s)" % [shard_id, shard_info.name])

## Unregister a shard (e.g., on shutdown or failure)
func unregister_shard(shard_id: String) -> void:
	if not _shards.has(shard_id):
		return
	_shards.erase(shard_id)
	shard_unregistered.emit(shard_id)
	_persist_state()
	GameLog.info("CoordinatorService: Unregistered shard %s" % shard_id)

## === Cross-process mesh registry (Phase 3) ===

## Announce this shard's registration on the mesh topic so a coordinator
## in ANOTHER process ingests it. A no-op when the bus is unwired or this
## container IS the coordinator (the coordinator does not register as a
## shard). The local registry was already updated by register_shard(), so
## a standalone boot is unchanged.
func announce_self_to_mesh(shard_id: String, info: Dictionary) -> void:
	if MeshRole.is_coordinator():
		return
	var active = bus()
	if active == null:
		return
	active.publish(MESH_TOPIC, {
		"kind": MSG_REGISTER,
		"shard_id": shard_id,
		"info": info,
		"sent_at": Time.get_unix_time_from_system(),
	})

## Announce a shard's departure on the mesh topic.
func announce_unregister_to_mesh(shard_id: String) -> void:
	if MeshRole.is_coordinator():
		return
	var active = bus()
	if active == null:
		return
	active.publish(MESH_TOPIC, {
		"kind": MSG_UNREGISTER,
		"shard_id": shard_id,
		"sent_at": Time.get_unix_time_from_system(),
	})

## Drain the mesh topic and fold remote register/unregister mail into the
## local registry. This is the leg that makes the registry span PROCESSES:
## a shard's announce lands here and becomes a normal registry entry. It
## never re-publishes (no loop) and ignores its own mail (the bus already
## no-echoes a publisher). Safe to call before the bus binds (no-op).
func _apply_mesh_message(msg: Variant) -> void:
	if not (msg is Dictionary):
		return
	var kind := str(msg.get("kind", ""))
	var sid := str(msg.get("shard_id", ""))
	if sid.is_empty() or sid == MeshRole.COORDINATOR_ID:
		return
	match kind:
		MSG_REGISTER:
			var info: Dictionary = msg.get("info", {})
			_apply_remote_registration(sid, info)
		MSG_UNREGISTER:
			_apply_remote_unregistration(sid)
		_:
			pass

func _ingest_mesh_mail() -> void:
	var active = bus()
	if active == null:
		return
	if not _coord_pending_mesh.is_empty():
		var pending: Array = _coord_pending_mesh
		_coord_pending_mesh = []
		for msg in pending:
			_apply_mesh_message(msg)
	for msg in active.poll(MESH_TOPIC):
		_apply_mesh_message(msg)

func _note_pending_publish_max() -> void:
	var total: int = _pending_publish_event_count()
	if total > _coord_pending_publish_max:
		_coord_pending_publish_max = total

func _pending_publish_event_count() -> int:
	var total: int = 0
	for entry in _coord_pending_publish:
		if entry is Dictionary:
			var evs: Variant = entry.get("events", [])
			if evs is Array:
				total += (evs as Array).size()
	return total

func _bus_poll_budgeted(active, topic: String, budget_us: int) -> Array:
	if budget_us > 0 and active.has_method("poll_many"):
		return active.poll(topic, budget_us)
	return active.poll(topic)

func _append_route_batch(raw_batch: Array) -> int:
	var added: int = 0
	for item in raw_batch:
		if item is Array:
			for sub in item:
				_coord_pending_route.append(sub)
				added += 1
		else:
			_coord_pending_route.append(item)
			added += 1
	if _coord_pending_route.size() > _coord_pending_route_max:
		_coord_pending_route_max = _coord_pending_route.size()
	return added

## Apply a remote shard registration without re-announcing (the coordinator
## side of announce_self_to_mesh). Idempotent: a repeat announce refreshes
## the entry rather than duplicating it.
func _apply_remote_registration(shard_id: String, info: Dictionary) -> void:
	var shard_info := {
		"name": info.get("name", "Unnamed"),
		"player_count": int(info.get("player_count", 0)),
		"status": str(info.get("status", _DEFAULT_SHARD_STATUS)),
		"max_players": info.get("max_players", _DEFAULT_MAX_PLAYERS_PER_SHARD),
		"world_name": info.get("world_name", "Synmergia"),
		"is_primary": info.get("is_primary", false),
		"registered_at": Time.get_unix_time_from_system(),
		"remote": true,
		"info": info,
	}
	_shards[shard_id] = shard_info
	shard_registered.emit(shard_id, shard_info)
	shard_status_changed.emit(shard_id, shard_info.status)
	_persist_state()
	GameLog.info("CoordinatorService: Ingested remote shard %s (%s)" % [shard_id, shard_info.name])

func _apply_remote_unregistration(shard_id: String) -> void:
	if not _shards.has(shard_id):
		return
	_shards.erase(shard_id)
	shard_unregistered.emit(shard_id)
	_persist_state()
	GameLog.info("CoordinatorService: Remote shard %s left the mesh" % shard_id)

## Update a shard's player count and status
func update_shard_info(shard_id: String, player_count: int = -1, status: String = "") -> void:
	if not _shards.has(shard_id):
		return
	if player_count >= 0:
		_shards[shard_id].player_count = player_count
	if status != "":
		_shards[shard_id].status = status
		shard_status_changed.emit(shard_id, status)
	_persist_state()

## Get shard info by ID. Returns {name, player_count, status, ...}
## Ingests remote mesh mail first so a cross-process registration is
## visible the moment anyone asks (no background poller needed).
func get_shard_info(shard_id: String) -> Dictionary:
	_ingest_mesh_mail()
	return _shards.get(shard_id, {})

## Get all registered shard IDs
func get_all_shard_ids() -> Array[String]:
	_ingest_mesh_mail()
	return _shards.keys()

## Get all shard info as a Dictionary
func get_all_shards() -> Dictionary:
	_ingest_mesh_mail()
	return _shards.duplicate()

## Check if a shard is registered and online
func is_shard_online(shard_id: String) -> bool:
	if not _shards.has(shard_id):
		return false
	return _shards[shard_id].status == "online"

## === Player Routing ===

## Return the shard_id for a given player_id
func get_shard_for_player(player_id: String) -> String:
	return _player_shard_map.get(player_id, "")

## Assign a player to a shard (called on login/character select).
## Idempotent: a repeat assignment to the SAME shard refreshes presence but does
## NOT re-count, so player_count is a live roster. A real MOVE is a handoff.
func assign_player_to_shard(player_id: String, shard_id: String) -> void:
	var old_shard: String = _player_shard_map.get(player_id, "")
	if old_shard != "" and old_shard != shard_id:
		_handoff_move(player_id, old_shard, shard_id, "assign")
		return
	_player_shard_map[player_id] = shard_id
	_player_presence[player_id] = {
		"shard_id": shard_id,
		"last_seen": Time.get_unix_time_from_system()
	}
	# A first assignment into a new shard adds one; a repeat assignment to the
	# same shard is a no-op (the double-count bug).
	if old_shard != shard_id and _shards.has(shard_id):
		_shards[shard_id].player_count += 1
		update_shard_info(shard_id, _shards[shard_id].player_count)
	_persist_state()
	GameLog.debug("CoordinatorService: Assigned player %s to shard %s" % [player_id, shard_id])

## Hand a player's ownership to another shard as ONE law: the source is NAMED
## (a stale caller cannot move a player another shard owns), the target must be
## online, and every refusal is counted and returned by name.
func handoff_player(player_id: String, from_shard: String, to_shard: String, reason: String = "") -> Dictionary:
	_ingest_mesh_mail()
	var current: String = str(_player_shard_map.get(player_id, ""))
	if player_id.is_empty() or from_shard.is_empty() or to_shard.is_empty():
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "empty_ids")
	if current.is_empty():
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "no_player")
	if current != from_shard:
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "source_mismatch")
	if from_shard == to_shard:
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "same_shard")
	if not is_shard_online(to_shard):
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "target_offline")
	# THE ROSTER REFUSES WHAT THE SOCKET WOULD REFUSE. ShardManager.player_connected()
	# turns a body away at the cap it advertised, but a handoff that only the
	# roster accepted moved OWNERSHIP onto a shard that then refused the SEAT: the
	# player was booked on a shard with no room for the client, and neither door
	# had said no. Same number the shard registered with (its own max_players,
	# default GameConfig MAX_PLAYERS), so the two doors cannot disagree.
	if _shard_at_capacity(to_shard):
		return _refuse_handoff(player_id, from_shard, to_shard, reason, "target_full")
	return _handoff_move(player_id, from_shard, to_shard, reason)


## True when the target's roster count has reached the cap that shard advertised
## at registration. The socket refuses a connection at the SAME number.
func _shard_at_capacity(shard_id: String) -> bool:
	if not _shards.has(shard_id):
		return false
	var info: Dictionary = _shards[shard_id]
	var cap: int = int(info.get("max_players", _DEFAULT_MAX_PLAYERS_PER_SHARD))
	if cap <= 0:
		return false
	return int(info.get("player_count", 0)) >= cap

## One roster row, one count each way, one HLC-stamped migration event.
func _handoff_move(player_id: String, from_shard: String, to_shard: String, reason: String) -> Dictionary:
	_player_shard_map[player_id] = to_shard
	_player_presence[player_id] = {"shard_id": to_shard, "handed_off_from": from_shard,
		"last_seen": Time.get_unix_time_from_system()}
	if _shards.has(to_shard):
		_shards[to_shard].player_count = int(_shards[to_shard].player_count) + 1
		update_shard_info(to_shard, _shards[to_shard].player_count)
	if _shards.has(from_shard):
		_shards[from_shard].player_count = max(0, int(_shards[from_shard].player_count) - 1)
		update_shard_info(from_shard, _shards[from_shard].player_count)
	_handoff_seq += 1
	_handoff_count += 1
	_handoff_last = {
		"handoff_id": _handoff_seq, "player_id": player_id, "from": from_shard, "to": to_shard,
		"reason": reason, "at": Time.get_unix_time_from_system()}
	player_shard_changed.emit(player_id, from_shard, to_shard)
	player_handoff.emit(player_id, from_shard, to_shard, reason)
	emit_cross_shard_event("player_migration", from_shard,
		{"player_id": player_id, "target_shard": to_shard, "reason": reason},
		_get_hlc_timestamp())
	_session_note_handoff(player_id, from_shard, to_shard)
	_persist_state()
	return {"ok": true, "refused": "", "player_id": player_id, "from": from_shard,
		"to": to_shard, "handoff_id": _handoff_seq}

## The session registry is a LATER autoload (and absent in a bare mesh process),
## so both doors resolve it by name at use, never at _ready.
func _session() -> Node:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null("LoginService")


## A handoff moves ROSTER ownership; the session row records the new OWNER and
## keeps its `shard` (where the client's socket is), because delivery follows
## the socket: moving that field stranded the client's stream at every seam.
func _session_note_handoff(player_id: String, from_shard: String, to_shard: String) -> void:
	var login = _session()
	if login == null or not login.has_method("note_handoff"):
		return
	_handoff_notes += int(login.call("note_handoff", player_id, from_shard, to_shard))


## Where a routed event for this player must LAND: the shard holding the
## client's socket (the session row) when one names it, else the roster owner.
func delivery_shard_for(player_id: String) -> String:
	var login = _session()
	if login != null and login.has_method("delivery_shard"):
		var sock: String = str(login.call("delivery_shard", player_id))
		if sock != "" and _shards.has(sock):
			return sock
	var sock_learned: String = str(_socket_shard.get(player_id, ""))
	if sock_learned != "" and _shards.has(sock_learned):
		return sock_learned
	return str(_player_shard_map.get(player_id, ""))

func _refuse_handoff(player_id: String, from_shard: String, to_shard: String, reason: String, code: String) -> Dictionary:
	_handoff_refusals[code] = int(_handoff_refusals.get(code, 0)) + 1
	return {"ok": false, "refused": code, "player_id": player_id, "from": from_shard,
		"to": to_shard, "handoff_id": 0}

func get_handoff_stats() -> Dictionary:
	var refused_total: int = 0
	for code in _handoff_refusals.values():
		refused_total += int(code)
	return {"count": _handoff_count, "last": _handoff_last.duplicate(), "refusals": _handoff_refusals.duplicate(),
		"refused_total": refused_total, "handoff_notes": _handoff_notes}

## Remove a player from their shard assignment (called on logout)
func remove_player_from_shard(player_id: String) -> void:
	var shard_id: String = _player_shard_map.get(player_id, "")
	if shard_id == "":
		return
	_player_shard_map.erase(player_id)
	_player_presence.erase(player_id)
	if _shards.has(shard_id):
		var count: int = _shards[shard_id].player_count
		_shards[shard_id].player_count = max(0, count - 1)
		update_shard_info(shard_id, _shards[shard_id].player_count)
	_persist_state()
	GameLog.debug("CoordinatorService: Removed player %s from shard %s" % [player_id, shard_id])

## Update player presence timestamp
func update_player_presence(player_id: String, shard_id: String) -> void:
	_player_presence[player_id] = {
		"shard_id": shard_id,
		"last_seen": Time.get_unix_time_from_system()
	}
	_player_shard_map[player_id] = shard_id
	if _shards.has(shard_id):
		update_shard_info(shard_id, _shards[shard_id].player_count)

## === Cross-Shard Event Routing ===

## Emit a cross-shard event with HLC timestamp.
## Format: {"event_type": str, "source_shard": str,
##          "source_entity_id": str, "payload": dict, "hlc_timestamp": int}
func emit_cross_shard_event(event_type: String, source_shard: String, payload: Dictionary, hlc_ts: int, source_entity_id: String = "") -> void:
	var event := {
		"event_type": event_type,
		"source_shard": source_shard,
		"source_entity_id": source_entity_id,
		"payload": payload,
		"hlc_timestamp": hlc_ts
	}
	_event_queue.append(event)
	cross_shard_event_emitted.emit(event)
	# Phase 1: fan the event out to every OTHER shard on the bus. The
	# publisher's own queue already holds it (no-echo), so the local tick
	# and the peers each process it exactly once.
	_publish_event(event)
	GameLog.debug("CoordinatorService: Cross-shard event %s from %s (hlc=%d)" % [event_type, source_shard, hlc_ts])
	_persist_state()

## Publish one event onto the bus topic (a no-op when the bus is unwired).
func _publish_event(event: Dictionary) -> void:
	var active = bus()
	if active == null:
		return
	active.publish(BUS_TOPIC, event)

## Drain events other shards published, appending them to the pending
## queue. Called before every get_pending_events so remote mail rides the
## same exactly-once path as local emits.
func _drain_bus() -> void:
	var active = bus()
	if active == null:
		return
	for msg in active.poll(BUS_TOPIC):
		if msg is Dictionary and msg.has("event_type"):
			_event_queue.append(msg)
			cross_shard_event_emitted.emit(msg)

## Emit a cross-shard event with auto-incremented HLC timestamp
func emit_cross_shard_event_auto(event_type: String, source_shard: String, payload: Dictionary, source_entity_id: String = "") -> void:
	var hlc_ts := _get_hlc_timestamp()
	emit_cross_shard_event(event_type, source_shard, payload, hlc_ts, source_entity_id)

## Get all pending events in the queue (local emits + drained remote mail)
func get_pending_events() -> Array:
	_drain_bus()
	return _event_queue.duplicate()

## Clear processed events from the queue
func clear_processed_events() -> void:
	_event_queue.clear()

## Route a cross-shard event to target shards
func route_event(event: Dictionary) -> void:
	var event_type: String = event.get("event_type", "")
	match event_type:
		"heartbeat":
			_pass_heartbeat(event)
		"leader_election":
			_pass_leader_election(event)
		"world_boss_spawn":
			_pass_world_boss_spawn(event)
		"season_change":
			_pass_season_change(event)
		"player_migration":
			_pass_player_migration(event)
		"guild_update":
			_pass_guild_update(event)
		"auction_update":
			_pass_auction_update(event)
		_:
			GameLog.warn("CoordinatorService: Unknown event type %s" % event_type)

func _pass_heartbeat(event: Dictionary) -> void:
	var source_shard: String = event.get("source_shard", "")
	for shard_id in _shards.keys():
		if shard_id != source_shard:
			emit_cross_shard_event("heartbeat_ack", source_shard, {"target_shard": shard_id, "source": source_shard}, _get_hlc_timestamp())

func _pass_leader_election(event: Dictionary) -> void:
	for shard_id in _shards.keys():
		emit_cross_shard_event("leader_election_propagate", event.get("source_shard", ""), event.get("payload", {}), _get_hlc_timestamp())

func _pass_world_boss_spawn(event: Dictionary) -> void:
	emit_cross_shard_event("world_boss_update", event.get("source_shard", ""), event.get("payload", {}), _get_hlc_timestamp())

func _pass_season_change(event: Dictionary) -> void:
	emit_cross_shard_event("season_update", event.get("source_shard", ""), event.get("payload", {}), _get_hlc_timestamp())

func _pass_player_migration(event: Dictionary) -> void:
	var player_id: String = event.get("payload", {}).get("player_id", "")
	var target_shard: String = event.get("payload", {}).get("target_shard", "")
	if target_shard != "" and target_shard in _shards:
		assign_player_to_shard(player_id, target_shard)

func _pass_guild_update(event: Dictionary) -> void:
	for shard_id in _shards.keys():
		if shard_id != event.get("source_shard", ""):
			emit_cross_shard_event("guild_sync", event.get("source_shard", ""), event.get("payload", {}), _get_hlc_timestamp())

func _pass_auction_update(event: Dictionary) -> void:
	for shard_id in _shards.keys():
		if shard_id != event.get("source_shard", ""):
			emit_cross_shard_event("auction_sync", event.get("source_shard", ""), event.get("payload", {}), _get_hlc_timestamp())

## === Cross-Shard State Pointers ===

## Register a cross-shard pointer for player-placed content.
## pointer_type: "house", "anchor", "guild_hall", etc.
## id: unique identifier for the content
## data: {shard_id, coord_x, coord_y, coord_z, owner, state_hash}
func register_cross_shard_pointer(pointer_type: String, id: String, data: Dictionary) -> void:
	if not _cross_shard_pointers.has(pointer_type):
		_cross_shard_pointers[pointer_type] = {}
	_cross_shard_pointers[pointer_type][id] = {
		"shard_id": data.get("shard_id", ""),
		"coord_x": data.get("coord_x", 0.0),
		"coord_y": data.get("coord_y", 0.0),
		"coord_z": data.get("coord_z", 0.0),
		"owner": data.get("owner", ""),
		"state_hash": data.get("state_hash", "")
	}
	_persist_state()
	GameLog.debug("CoordinatorService: Registered %s pointer %s on shard %s" % [pointer_type, id, data.get("shard_id", "")])

## Remove a cross-shard pointer
func remove_cross_shard_pointer(pointer_type: String, id: String) -> void:
	if _cross_shard_pointers.has(pointer_type) and _cross_shard_pointers[pointer_type].has(id):
		_cross_shard_pointers[pointer_type].erase(id)
		_persist_state()

## Get a cross-shard pointer by type and ID.
## Returns {shard_id, coord_x, coord_y, coord_z, owner, state_hash} or empty dict
func get_cross_shard_pointer(pointer_type: String, id: String) -> Dictionary:
	if _cross_shard_pointers.has(pointer_type) and _cross_shard_pointers[pointer_type].has(id):
		return _cross_shard_pointers[pointer_type][id]
	return {}

## Get all pointers of a given type
func get_pointers_by_type(pointer_type: String) -> Dictionary:
	if _cross_shard_pointers.has(pointer_type):
		return _cross_shard_pointers[pointer_type].duplicate()
	return {}

## Update the state_hash of a cross-shard pointer (for conflict detection)
func update_pointer_state_hash(pointer_type: String, id: String, new_hash: String) -> void:
	if _cross_shard_pointers.has(pointer_type) and _cross_shard_pointers[pointer_type].has(id):
		_cross_shard_pointers[pointer_type][id].state_hash = new_hash
		_persist_state()

## === Cross-Shard Player Presence ===

## Get online players for a shard. Returns {player_id: true, ...}
## Rate-limited to _RATE_LIMIT_MAX_QUERIES per _RATE_LIMIT_WINDOW_SEC per query_key
func get_online_players(shard_id: String = "") -> Dictionary:
	var now := Time.get_unix_time_from_system()
	var result: Dictionary = {}

	if shard_id == "":
		# Return all online players
		for player_id in _player_presence.keys():
			var presence: Dictionary = _player_presence[player_id]
			if presence is Dictionary and presence.has("shard_id"):
				result[player_id] = true
		return result

	# Rate limit check
	var query_key := "players:%s" % shard_id
	if not _rate_limit_tracker.has(query_key):
		_rate_limit_tracker[query_key] = []
	var timestamps: Array = _rate_limit_tracker[query_key]
	# Remove old timestamps
	var filtered := []
	for ts in timestamps:
		if now - ts < _RATE_LIMIT_WINDOW_SEC:
			filtered.append(ts)
	_rate_limit_tracker[query_key] = filtered

	if filtered.size() >= _RATE_LIMIT_MAX_QUERIES:
		GameLog.warn("CoordinatorService: Rate limit exceeded for get_online_players on %s" % shard_id)
		return {}

	filtered.append(now)
	_rate_limit_tracker[query_key] = filtered

	# Build result
	for player_id in _player_presence.keys():
		var presence: Dictionary = _player_presence[player_id]
		if presence is Dictionary and presence.get("shard_id") == shard_id:
			result[player_id] = true

	return result

## Get the shard_id where a player currently is
func get_player_shard(player_id: String) -> String:
	return _player_shard_map.get(player_id, "")

## Get player presence info including last_seen timestamp
func get_player_presence(player_id: String) -> Dictionary:
	return _player_presence.get(player_id, {})

## Get last-seen timestamp for a player
func get_player_last_seen(player_id: String) -> int:
	var presence: Dictionary = _player_presence.get(player_id, {})
	if presence is Dictionary and presence.has("last_seen"):
		return presence["last_seen"]
	return 0

## === Guild/Faction Shared State ===

## Get shared guild data across all shards
func get_guild_state(guild_id: String) -> Dictionary:
	var ds := DictStore.new()
	var data: Variant = ds.get_kv("coordinator:guild:%s" % guild_id)
	if data is Dictionary:
		return data
	return {}

## Set shared guild state across all shards
func set_guild_state(guild_id: String, state: Dictionary) -> void:
	var ds := DictStore.new()
	ds.set_kv("coordinator:guild:%s" % guild_id, state)
	emit_cross_shard_event_auto("guild_update", "", {"guild_id": guild_id, "state": state})
	GameLog.debug("CoordinatorService: Updated guild %s state" % guild_id)

## === Auction House / Market Shared State ===

## Get auction listing by ID
func get_auction_listing(auction_id: String) -> Dictionary:
	var ds := DictStore.new()
	var data: Variant = ds.get_kv("coordinator:auction:%s" % auction_id)
	if data is Dictionary:
		return data
	return {}

## Set auction listing state
func set_auction_listing(auction_id: String, listing: Dictionary) -> void:
	var ds := DictStore.new()
	ds.set_kv("coordinator:auction:%s" % auction_id, listing)
	emit_cross_shard_event_auto("auction_update", "", {"auction_id": auction_id, "listing": listing})
	GameLog.debug("CoordinatorService: Updated auction %s" % auction_id)

## Get all active auction listings
func get_active_auctions() -> Array:
	var ds := DictStore.new()
	var keys: Array = ds.all_keys()
	var listings: Array = []
	for key in keys:
		if key.begins_with("coordinator:auction:"):
			var data: Variant = ds.get_kv(key)
			if data is Dictionary:
				listings.append(data)
	return listings

## === Serialization / Debug ===

## Get a summary of coordinator state for debugging
func get_summary() -> Dictionary:
	return {
		"initialized": _initialized,
		"shard_count": _shards.size(),
		"player_count": _player_shard_map.size(),
		"pointer_types": _cross_shard_pointers.keys(),
		"pending_events": _event_queue.size(),
		"hlc_counter": _hlc_counter,
		"shards": _shards.duplicate()
	}

## Export coordinator state as JSON-compatible Dictionary
func to_dict() -> Dictionary:
	return {
		"shards": _shards.duplicate(),
		"player_shard_map": _player_shard_map.duplicate(),
		"player_presence": _player_presence.duplicate(),
		"cross_shard_pointers": _cross_shard_pointers.duplicate(),
		"hlc_counter": _hlc_counter,
		"event_queue_size": _event_queue.size()
	}

## === Targeted cross-shard routing tick (T144-SYN-EMGD9) ===

## The bus topic a shard process subscribes to for events routed TO it.
func shard_topic(shard_id: String) -> String:
	return SHARD_TOPIC_PREFIX + shard_id

func _drain_mesh_pending_under(deadline_us: int, budgeted: bool, out: Dictionary) -> bool:
	var n: int = _coord_pending_mesh.size()
	if n == 0:
		return false
	var i: int = 0
	while i < n:
		if budgeted and Time.get_ticks_usec() >= deadline_us:
			break
		_apply_mesh_message(_coord_pending_mesh[i])
		i += 1
		out["mesh"] = int(out.get("mesh", 0)) + 1
	if i > 0:
		_coord_pending_mesh = _coord_pending_mesh.slice(i) if i < n else []
	if _coord_pending_mesh.size() > _coord_pending_mesh_max:
		_coord_pending_mesh_max = _coord_pending_mesh.size()
	return not _coord_pending_mesh.is_empty()

func _account_published(entry: Dictionary, delivered: int, out: Dictionary) -> void:
	var evs_v: Variant = entry.get("events", [])
	var count: int = (evs_v as Array).size() if evs_v is Array else 0
	if delivered > 0:
		out["routed"] = int(out.get("routed", 0)) + count
		out["by_player"] = int(out.get("by_player", 0)) + int(entry.get("by_player", 0))
		out["by_shard"] = int(out.get("by_shard", 0)) + int(entry.get("by_shard", 0))
	else:
		out["dropped"] = int(out.get("dropped", 0)) + count

## Publish queued per-target groups in FIFO order under the tick deadline.
## With publish_many available one syscall carries a bounded batch of groups;
## without it each group is one publish call. A group not started before the
## deadline stays queued for the next tick. Returns true when work remains.
func _publish_pending_under(deadline_us: int, budgeted: bool, active, out: Dictionary) -> bool:
	var n: int = _coord_pending_publish.size()
	if n == 0:
		return false
	if active == null:
		return true
	var i: int = 0
	var use_many: bool = active.has_method("publish_many")
	while i < n:
		if budgeted and Time.get_ticks_usec() >= deadline_us:
			break
		if active.has_method("tx_backpressure") and bool(active.tx_backpressure()):
			break
		if use_many:
			var entries: Array = []
			var entry_indices: Array = []
			var batch_events: int = 0
			while i < n and entries.size() < COORDINATOR_PUBLISH_BATCH_GROUPS:
				var cand: Variant = _coord_pending_publish[i]
				if not (cand is Dictionary):
					i += 1
					continue
				var ce: Dictionary = cand
				var cev_v: Variant = ce.get("events", [])
				var cev_n: int = (cev_v as Array).size() if cev_v is Array else 0
				if not entries.is_empty() and batch_events + cev_n > COORDINATOR_PUBLISH_BATCH_EVENTS:
					break
				entries.append([shard_topic(str(ce.get("target", ""))), cev_v])
				entry_indices.append(i)
				batch_events += cev_n
				i += 1
			if entries.is_empty():
				continue
			var results: Array = active.publish_many(entries)
			for k in range(entries.size()):
				var idx: int = int(entry_indices[k])
				var delivered: int = int(results[k]) if k < results.size() else 0
				var entry: Dictionary = _coord_pending_publish[idx]
				_account_published(entry, delivered, out)
		else:
			var entry_raw: Variant = _coord_pending_publish[i]
			i += 1
			if not (entry_raw is Dictionary):
				continue
			var ed: Dictionary = entry_raw
			var evs_v: Variant = ed.get("events", [])
			var ok: int = int(active.publish(shard_topic(str(ed.get("target", ""))), evs_v))
			_account_published(ed, ok, out)
	if i > 0:
		_coord_pending_publish = _coord_pending_publish.slice(i) if i < n else []
	return not _coord_pending_publish.is_empty()

## Route queued raw requests in FIFO order under the tick deadline. Valid
## events are grouped per target shard and appended to the publish carry queue
## (oldest groups first); invalid/unknown-target requests are counted dropped
## exactly once. Roster ops update the maps in order and publish nothing.
## Returns true when raw requests remain for the next tick.
func _route_pending_under(deadline_us: int, budgeted: bool, out: Dictionary) -> bool:
	var n: int = _coord_pending_route.size()
	if n == 0:
		return false
	var i: int = 0
	var groups: Dictionary = {}
	var group_order: Array = []
	while i < n:
		if budgeted and Time.get_ticks_usec() >= deadline_us:
			break
		var raw_v: Variant = _coord_pending_route[i]
		i += 1
		if not (raw_v is Dictionary):
			out["dropped"] = int(out.get("dropped", 0)) + 1
			continue
		var msg: Dictionary = raw_v
		var ev_type: String = str(msg.get("event_type", MSG_SHARD_ROUTE))
		var source_shard: String = str(msg.get("source_shard", ""))
		var payload_raw: Variant = msg.get("payload", {})
		if ev_type != MSG_SHARD_ROUTE or not (payload_raw is Dictionary) or source_shard.is_empty():
			out["dropped"] = int(out.get("dropped", 0)) + 1
			continue
		var payload: Dictionary = payload_raw
		var kind: String = str(payload.get("kind", "event"))
		if kind == "roster_add":
			var pid_add: String = str(payload.get("player_id", ""))
			if pid_add.is_empty():
				out["dropped"] = int(out.get("dropped", 0)) + 1
				continue
			_player_shard_map[pid_add] = source_shard
			_socket_shard[pid_add] = source_shard
			_player_presence[pid_add] = {
				"shard_id": source_shard,
				"last_seen": Time.get_unix_time_from_system()
			}
			if _shards.has(source_shard) and payload.has("count"):
				_shards[source_shard].player_count = max(0, int(payload.get("count", 0)))
			out["roster"] = int(out.get("roster", 0)) + 1
			continue
		if kind == "roster_remove":
			var pid_del: String = str(payload.get("player_id", ""))
			if pid_del.is_empty():
				out["dropped"] = int(out.get("dropped", 0)) + 1
				continue
			_player_shard_map.erase(pid_del)
			_player_presence.erase(pid_del)
			_socket_shard.erase(pid_del)
			if _shards.has(source_shard):
				if payload.has("count"):
					_shards[source_shard].player_count = max(0, int(payload.get("count", 0)))
				else:
					_shards[source_shard].player_count = max(0, int(_shards[source_shard].player_count) - 1)
			out["roster"] = int(out.get("roster", 0)) + 1
			continue
		var target_player: String = str(payload.get("target_player", ""))
		var target_shard: String = str(payload.get("target_shard", ""))
		var resolved_by: String = ""
		if not target_player.is_empty() and _player_shard_map.has(target_player):
			target_shard = delivery_shard_for(target_player)
			resolved_by = "player"
		elif not target_shard.is_empty() and _shards.has(target_shard):
			resolved_by = "shard"
		else:
			out["dropped"] = int(out.get("dropped", 0)) + 1
			continue
		if resolved_by == "player" and not _shards.has(target_shard):
			out["dropped"] = int(out.get("dropped", 0)) + 1
			continue
		var routed_ev: Dictionary = {
			"event_type": MSG_SHARD_ROUTED,
			"source_shard": source_shard,
			"target_shard": target_shard,
			"source_entity_id": str(msg.get("source_entity_id", "")),
			"payload": payload,
			"hlc_timestamp": int(msg.get("hlc_timestamp", 0)),
			"routed_by": resolved_by,
		}
		if not groups.has(target_shard):
			groups[target_shard] = [[], 0, 0]
			group_order.append(target_shard)
		var bucket: Array = groups[target_shard]
		var group_events: Array = bucket[0]
		group_events.append(routed_ev)
		if resolved_by == "player":
			bucket[1] = int(bucket[1]) + 1
		else:
			bucket[2] = int(bucket[2]) + 1
		if group_events.size() >= COORDINATOR_PUBLISH_GROUP_MAX:
			_coord_pending_publish.append({
				"target": target_shard, "events": group_events,
				"by_player": int(bucket[1]), "by_shard": int(bucket[2]),
			})
			groups[target_shard] = [[], 0, 0]
	if i > 0:
		_coord_pending_route = _coord_pending_route.slice(i) if i < n else []
	for target in group_order:
		if not groups.has(target):
			continue
		var bucket_out: Array = groups[target]
		var evs: Array = bucket_out[0]
		if evs.is_empty():
			continue
		_coord_pending_publish.append({
			"target": str(target), "events": evs,
			"by_player": int(bucket_out[1]), "by_shard": int(bucket_out[2]),
		})
	_note_pending_publish_max()
	if _coord_pending_route.size() > _coord_pending_route_max:
		_coord_pending_route_max = _coord_pending_route.size()
	return not _coord_pending_route.is_empty()

## Exit-only lossless drain: process every queued mesh/route/publish item and
## any mailbox lines still on the socket without a per-tick budget. It does
## not increment tick counters; totals are folded into the coordinator stats
## so routed + dropped stay exact.
func flush_coordinator_pending() -> Dictionary:
	var out: Dictionary = {"routed": 0, "dropped": 0, "by_player": 0, "by_shard": 0, "roster": 0, "mesh": 0}
	var active = bus()
	if not _coord_pending_mesh.is_empty():
		var pending: Array = _coord_pending_mesh
		_coord_pending_mesh = []
		for msg in pending:
			_apply_mesh_message(msg)
			out["mesh"] = int(out["mesh"]) + 1
	if active != null:
		while true:
			var raw_mesh: Array = active.poll(MESH_TOPIC)
			if raw_mesh.is_empty():
				break
			for msg in raw_mesh:
				_apply_mesh_message(msg)
				out["mesh"] = int(out["mesh"]) + 1
			if raw_mesh.size() < 512:
				break
		while true:
			var raw_route: Array = active.poll(ROUTE_TOPIC)
			if raw_route.is_empty():
				break
			_append_route_batch(raw_route)
			if raw_route.size() < 512:
				break
	if active != null:
		var guard: int = 0
		while (not _coord_pending_route.is_empty() or not _coord_pending_publish.is_empty()) and guard < 10000:
			guard += 1
			if active.has_method("tx_backpressure") and bool(active.tx_backpressure()):
				if active.has_method("wait_tx_drain"):
					active.wait_tx_drain(50, 0)
				continue
			_publish_pending_under(0, false, active, out)
			_route_pending_under(0, false, out)
			_publish_pending_under(0, false, active, out)
	_coord_routed_total += int(out.get("routed", 0))
	_coord_dropped_total += int(out.get("dropped", 0))
	_coord_by_player_total += int(out.get("by_player", 0))
	_coord_by_shard_total += int(out.get("by_shard", 0))
	_coord_roster_messages += int(out.get("roster", 0))
	return out

## One coordinator tick: ingest mesh registration mail, drain ROUTE_TOPIC,
## resolve each request's destination (player roster first, explicit target
## shard second), publish a routed envelope to the destination shard's topic,
## and record the tick cost against COORDINATOR_TICK_BUDGET_MS. Roster ops
## (kind roster_add / roster_remove) ride the same pipe and update the roster
## without publishing. Round 11 (T157-SYN-ZPJ83) bounds every phase under a
## 50 ms default budget: polling is budgeted at line boundaries, and route /
## publish work that does not fit carries in FIFO order to the next tick.
## Returns the per-tick counters and tick_us.
func coordinator_tick(budget_us: int = COORDINATOR_TICK_BUDGET_US) -> Dictionary:
	var t0: int = Time.get_ticks_usec()
	var budget_eff: int = clampi(budget_us, 1000, COORDINATOR_TICK_BUDGET_US)
	var reserve_us: int = maxi(COORDINATOR_DRAIN_RESERVE_US,
		budget_eff * COORDINATOR_WORK_HEADROOM_PCT / 100)
	reserve_us = mini(reserve_us, budget_eff * 90 / 100)
	var deadline: int = t0 + budget_eff - reserve_us
	var deferred: bool = false
	var active = bus()
	var out: Dictionary = {
		"routed": 0, "dropped": 0, "by_player": 0, "by_shard": 0,
		"roster": 0, "mesh": 0,
	}
	var ingest_io_us: int = 0
	var ingest_parse_us: int = 0
	var ingest_lines: int = 0
	var ingest_bytes: int = 0
	var read_io_us: int = 0
	var read_parse_us: int = 0
	var read_lines: int = 0
	var read_bytes: int = 0
	var batch_size: int = 0
	# --- mesh registration mail (bounded poll + FIFO apply) ---
	deferred = _drain_mesh_pending_under(deadline, true, out) or deferred
	if active != null and Time.get_ticks_usec() < deadline:
		var rem_mesh: int = deadline - Time.get_ticks_usec()
		var mesh_budget: int = mini(rem_mesh, COORDINATOR_MESH_POLL_MAX_US)
		var raw_mesh: Array = _bus_poll_budgeted(active, MESH_TOPIC, mesh_budget)
		if active.has_method("get_poll_debug"):
			var dbg_in: Dictionary = active.get_poll_debug()
			ingest_io_us = int(dbg_in.get("io_us", 0))
			ingest_parse_us = int(dbg_in.get("parse_us", 0))
			ingest_lines = int(dbg_in.get("lines", 0))
			ingest_bytes = int(dbg_in.get("bytes", 0))
			if bool(dbg_in.get("budget_stopped", false)):
				deferred = true
		if not raw_mesh.is_empty():
			_coord_pending_mesh.append_array(raw_mesh)
			if _coord_pending_mesh.size() > _coord_pending_mesh_max:
				_coord_pending_mesh_max = _coord_pending_mesh.size()
		deferred = _drain_mesh_pending_under(deadline, true, out) or deferred
	elif active != null:
		deferred = true
	var t_ingest: int = Time.get_ticks_usec()
	# --- route mailbox poll / flatten into FIFO carry queue ---
	if active != null and Time.get_ticks_usec() < deadline:
		var rem_poll: int = deadline - Time.get_ticks_usec()
		var raw_batch: Array = _bus_poll_budgeted(active, ROUTE_TOPIC, rem_poll)
		if active.has_method("get_poll_debug"):
			var dbg_rd: Dictionary = active.get_poll_debug()
			read_io_us = int(dbg_rd.get("io_us", 0))
			read_parse_us = int(dbg_rd.get("parse_us", 0))
			read_lines = int(dbg_rd.get("lines", 0))
			read_bytes = int(dbg_rd.get("bytes", 0))
			if bool(dbg_rd.get("budget_stopped", false)):
				deferred = true
		batch_size = _append_route_batch(raw_batch)
		if batch_size > _coord_route_batch_max:
			_coord_route_batch_max = batch_size
	elif active != null:
		deferred = true
	var t_poll: int = Time.get_ticks_usec()
	# --- publish old carry first, route under deadline, publish new carry ---
	var publish_us_acc: int = 0
	var tp0: int = Time.get_ticks_usec()
	deferred = _publish_pending_under(deadline, true, active, out) or deferred
	publish_us_acc += Time.get_ticks_usec() - tp0
	var tr0: int = Time.get_ticks_usec()
	deferred = _route_pending_under(deadline, true, out) or deferred
	var t_route: int = Time.get_ticks_usec()
	var route_us: int = t_route - tr0
	var tp1: int = t_route
	deferred = _publish_pending_under(deadline, true, active, out) or deferred
	publish_us_acc += Time.get_ticks_usec() - tp1
	# --- seam band reads: resolve, forward, count (its own cap, same deadline) ---
	var trd0: int = Time.get_ticks_usec()
	deferred = _read_band_stage(deadline, active) or deferred
	var band_us: int = Time.get_ticks_usec() - trd0
	if band_us > _coord_band_us_max:
		_coord_band_us_max = band_us
	var t_publish: int = Time.get_ticks_usec()
	if not _coord_pending_mesh.is_empty() or not _coord_pending_route.is_empty() or not _coord_pending_publish.is_empty():
		deferred = true
	var tick_us: int = t_publish - t0
	var ingest_us: int = t_ingest - t0
	var poll_us: int = t_poll - t_ingest
	var publish_us: int = publish_us_acc
	if ingest_us > _coord_phase_ingest_max_us:
		_coord_phase_ingest_max_us = ingest_us
	if poll_us > _coord_phase_poll_max_us:
		_coord_phase_poll_max_us = poll_us
	if route_us > _coord_phase_route_max_us:
		_coord_phase_route_max_us = route_us
	if publish_us > _coord_phase_publish_max_us:
		_coord_phase_publish_max_us = publish_us
	var routed: int = int(out.get("routed", 0))
	var dropped: int = int(out.get("dropped", 0))
	var by_player: int = int(out.get("by_player", 0))
	var by_shard: int = int(out.get("by_shard", 0))
	var roster: int = int(out.get("roster", 0))
	_coord_tick_count += 1
	_coord_tick_last_us = tick_us
	if tick_us > _coord_tick_max_us:
		_coord_tick_max_us = tick_us
	if tick_us > COORDINATOR_TICK_BUDGET_US:
		_coord_tick_over_budget += 1
	if deferred:
		_coord_deferred_ticks += 1
	_coord_routed_total += routed
	_coord_dropped_total += dropped
	_coord_by_player_total += by_player
	_coord_by_shard_total += by_shard
	_coord_roster_messages += roster
	return {
		"routed": routed,
		"dropped": dropped,
		"by_player": by_player,
		"by_shard": by_shard,
		"roster": roster,
		"batch": batch_size,
		"ingest_us": ingest_us,
		"ingest_io_us": ingest_io_us,
		"ingest_parse_us": ingest_parse_us,
		"ingest_lines": ingest_lines,
		"ingest_bytes": ingest_bytes,
		"poll_us": poll_us,
		"read_io_us": read_io_us,
		"read_parse_us": read_parse_us,
		"read_lines": read_lines,
		"read_bytes": read_bytes,
		"route_us": route_us,
		"publish_us": publish_us,
		"tick_us": tick_us,
		"over_budget": tick_us > COORDINATOR_TICK_BUDGET_US,
		"budget_us": budget_eff,
		"deferred": deferred,
		"pending_mesh": _coord_pending_mesh.size(),
		"pending_route": _coord_pending_route.size(),
		"pending_publish": _pending_publish_event_count(),
		"pending_routed": _coord_pending_route.size(),
		"pending_emit": _pending_publish_event_count(),
		"band_us": band_us,
		"band_requests": _coord_band_requests,
		"band_forwarded": _coord_band_forwarded,
		"band_replies": _coord_band_replies,
		"band_boxes": _coord_band_boxes,
		"band_boxes_max": _coord_band_boxes_max,
		"band_rows": _coord_band_rows,
		"band_bytes": _coord_band_bytes,
		"band_refused": _coord_band_refused,
		"band_deferred": _coord_band_deferred,
		"band_budget_us": _coord_read_budget_us,
	}

## --- the seam band read stage (T0G33P-SYN-8ZKNJ) ---
##
## A band read is NEW work, so it is charged to COORD_ROUTE_READ_MAX_US inside
## the tick's own deadline -- never to the budget itself. The stage resolves a
## request's OWNER (the requester names it: this is a seam, a PAIR, not routing
## for a fleet), forwards it to that shard's topic, and forwards the answer
## back. A ZERO cap refuses every request by name and counts it; a reply already
## in flight is still forwarded, because the owner has already paid for it.
##
## Returns true when mail was left for the next tick.
func _read_band_stage(deadline: int, active) -> bool:
	if active == null:
		return false
	if Time.get_ticks_usec() >= deadline:
		_coord_band_deferred += 1
		return true
	var remaining: int = deadline - Time.get_ticks_usec()
	# A zero cap bounds the POLL by the deadline and the READ by nothing: the
	# mail is still read (so every request can be refused by name), and no band
	# is served. That is the fails-first door.
	var cap_us: int = _coord_read_budget_us if _coord_read_budget_us > 0 else remaining
	var mail: Array = _bus_poll_budgeted(active, BAND_TOPIC, mini(remaining, cap_us))
	var deferred: bool = false
	for raw in mail:
		if not (raw is Dictionary):
			continue
		var msg: Dictionary = raw
		match str(msg.get("kind", "")):
			SeamBand.MSG_REQUEST:
				_coord_band_requests += 1
				var from_shard := str(msg.get("from_shard", ""))
				var owner_shard := str(msg.get("owner_shard", ""))
				var refuse := ""
				if _coord_read_budget_us <= 0:
					refuse = SeamBand.REFUSE_BUDGET
				elif from_shard.is_empty() or not _shards.has(from_shard):
					refuse = SeamBand.REFUSE_NO_OWNER
				elif owner_shard.is_empty() or not _shards.has(owner_shard):
					refuse = SeamBand.REFUSE_NO_OWNER
				elif owner_shard == from_shard:
					refuse = SeamBand.REFUSE_SELF
				if refuse != "":
					_coord_band_refused += 1
					_publish_to_shard(active, from_shard, {
						"kind": SeamBand.MSG_REFUSED,
						"req_id": str(msg.get("req_id", "")),
						"to_shard": from_shard,
						"peer": str(msg.get("peer", "")),
						"reason": refuse,
					})
					continue
				_coord_band_forwarded += 1
				var boxes_value: Variant = msg.get("boxes", [])
				var nboxes: int = (boxes_value as Array).size() if boxes_value is Array else 0
				_coord_band_boxes += nboxes
				if nboxes > _coord_band_boxes_max:
					_coord_band_boxes_max = nboxes
				_publish_to_shard(active, owner_shard, msg)
			SeamBand.MSG_REPLY:
				_coord_band_replies += 1
				_coord_band_rows += int(msg.get("rows", 0))
				_coord_band_bytes += int(msg.get("bytes", 0))
				_publish_to_shard(active, str(msg.get("to_shard", "")), msg)
			SeamBand.MSG_REFUSED:
				_coord_band_refused += 1
				_publish_to_shard(active, str(msg.get("to_shard", "")), msg)
	return deferred


## One targeted publish to a shard's own topic (the routed-envelope door the
## route stage already uses, in one place).
func _publish_to_shard(active, shard_id: String, msg: Dictionary) -> void:
	if active == null or shard_id.is_empty():
		return
	active.publish(SHARD_TOPIC_PREFIX + shard_id, msg)


## The OTHER shard of a two-shard seam, or "" when this mesh is not a pair.
## A seam is a PAIR: with no neighbour, or with two or more, there is no single
## shard to borrow a band from, so a seat asks for nothing. A fleet needs real
## routing and this is not it.
func seam_partner(shard_id: String) -> String:
	var others: Array = []
	for sid in _shards.keys():
		if str(sid) != shard_id:
			others.append(str(sid))
	return str(others[0]) if others.size() == 1 else ""


## Coordinator tick counters for a harness or the /mesh report.
func get_coordinator_stats() -> Dictionary:
	return {
		"tick_count": _coord_tick_count,
		"routed_total": _coord_routed_total,
		"dropped_total": _coord_dropped_total,
		"by_player_total": _coord_by_player_total,
		"by_shard_total": _coord_by_shard_total,
		"roster_messages": _coord_roster_messages,
		"tick_last_us": _coord_tick_last_us,
		"tick_max_us": _coord_tick_max_us,
		"over_budget": _coord_tick_over_budget,
		"batch_max": _coord_route_batch_max,
		"phase_ingest_max_us": _coord_phase_ingest_max_us,
		"phase_poll_max_us": _coord_phase_poll_max_us,
		"phase_route_max_us": _coord_phase_route_max_us,
		"phase_publish_max_us": _coord_phase_publish_max_us,
		"budget_ms": COORDINATOR_TICK_BUDGET_MS,
		"budget_us": COORDINATOR_TICK_BUDGET_US,
		"tick_budget_us": COORDINATOR_TICK_BUDGET_US,
		"tick_budget_deferred_ticks": _coord_deferred_ticks,
		"tick_pending_mesh_max": _coord_pending_mesh_max,
		"tick_pending_mesh_end": _coord_pending_mesh.size(),
		"tick_pending_route_max": _coord_pending_route_max,
		"tick_pending_route_end": _coord_pending_route.size(),
		"tick_pending_publish_max": _coord_pending_publish_max,
		"tick_pending_publish_end": _pending_publish_event_count(),
		"registered_shards": _shards.size(),
		"roster_players": _player_shard_map.size(),
		"shard_ids": _shards.keys(),
		"band_requests": _coord_band_requests,
		"band_forwarded": _coord_band_forwarded,
		"band_replies": _coord_band_replies,
		"band_boxes": _coord_band_boxes,
		"band_boxes_max": _coord_band_boxes_max,
		"band_rows": _coord_band_rows,
		"band_bytes": _coord_band_bytes,
		"band_refused": _coord_band_refused,
		"band_deferred": _coord_band_deferred,
		"band_us_max": _coord_band_us_max,
		"band_budget_us": _coord_read_budget_us,
	}
