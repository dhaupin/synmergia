## MultiIsoService - Bridge to the Julia multi-iso orchestrator
##
## Calls the Julia HTTP API (server.jl) to register entities and
## run multi-axis intersection queries. The Julia orchestrator lives
## in srv/julia-bridge/ (relocated 2026-09-30 -- it is an HTTP
## bridge sidecar, sibling of pg-bridge/redis-bridge, NOT a Godot
## frame primitive) and runs as a sidecar container (Docker).
##
## The HTTP bridge is the simplest way to cross the Godot <-> Julia
## boundary without a full polyglot FFI setup. When polyglot-ffi
## is mature, this service can be replaced with direct FFI calls.
##
## STATUS (2026-11-04): LIVE. Registered as an autoload. When enabled
## it binds EntityService.entity_registered / entity_unregistered and
## mirrors the entity roster into the Julia orchestrator's axes, so
## multi-axis queries (spatial x faction x social) resolve against a
## real, current index. The bridge is best-effort: if the sidecar is
## down every call degrades to an empty result and logs once -- it is
## never on the critical path for gameplay.
##
## The autoload name is MultiIsoService; this script deliberately has
## NO class_name (autoload + same-name class_name is the documented
## shadow trap -- see AGENTS.md). Use the autoload directly, or
## load("res://core/services/multi_iso_service.gd").new() for a fresh
## instance in tests.
##
## Usage:
##   MultiIsoService.register_entity(player_id, spatial_vertex, faction_id)
##   var nearby := await MultiIsoService.query_spatial_faction(vertex, faction_id)
extends Node

## The icosahedral vertex law (nearest vertex to a planet-radial
## direction) -- the SAME law EntityService uses for its NSC-9 spatial
## axis, so the orchestrator's spatial bucket agrees with the frame's.
const IcosahedralScript = preload("res://core/frame/math/icosahedral.gd")

## The canonical clipmap CHUNK addressing (labs/prd-clipmap.md sec. 9/12):
## a stable, player-independent cell (terrain face 0..19 + barycentric cell
## at depth 6). The orchestrator indexes it as a SECOND, EXACT spatial axis
## beside the coarse 0..11 vertex, so a query answers "who is in this
## canonical chunk" -- the same cell a client derives -- not just "who is
## in this twelfth of the world". Frame primitive: pure static addressing.
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")

## Julia server URL (docker-compose service name)
@export var julia_server_url: String = "http://julia:8090"
## Dev default: the sidecar the container entrypoint starts on the local host
## (server_lite.jl). Port 8090 is deliberate -- 8080/8081 are pg-bridge and
## redis-bridge; the old 8080 default made MultiIsoService talk to pg-bridge.
@export var local_server_url: String = "http://localhost:8090"
@export var use_localhost: bool = true  # Toggle for dev vs prod
## Master switch: when false the service never touches the network and
## every query returns empty. Set false in tests that must not egress.
@export var enabled: bool = true

## HTTPRequest nodes (work + health)
var _http_request: HTTPRequest
var _health_request: HTTPRequest

## Results cache
var _last_stats: Dictionary = {}

## Serial outbound queue (one in-flight request at a time -- the single
## HTTPRequest node cannot serve overlapping requests).
var _queue: Array = []
var _busy: bool = false
var _bound: bool = false
var _warned_unreachable: bool = false

## Roster-mirror coalescing: entity_registered/unregistered arrive in bursts
## (a zone load spawns many bodies at once). Collect the deltas and flush ONE
## /batch_register + /batch_unregister per frame instead of one HTTP round-trip
## per body -- the transport serializes requests, so N single round-trips queue
## ahead of every query. The index is best-effort (ChunkInterest reconciles
## against local truth), so a one-frame lag on a fresh spawn is acceptable.
var _pending_register: Array = []
var _pending_unregister: Array = []
var _flush_queued: bool = false

func _ready() -> void:
	_apply_env_overrides()
	_http_request = HTTPRequest.new()
	add_child(_http_request)
	_http_request.request_completed.connect(_on_request_completed)
	# Dedicated node for the boot health probe so it can never race the
	# serial work queue.
	_health_request = HTTPRequest.new()
	add_child(_health_request)
	_health_request.request_completed.connect(_on_health_completed)
	GameLog.info("MultiIsoService: Ready -- Julia server: %s" % _get_server_url())
	call_deferred("_boot")

## Environment overrides (the repo's bridge-URL convention): the container
## entrypoint exports MULTI_ISO_URL / JULIA_BRIDGE_URL so the sidecar's host
## + port are deploy-configurable without editing the scene. An empty value
## leaves the export default.
func _apply_env_overrides() -> void:
	var url := OS.get_environment("MULTI_ISO_URL").strip_edges()
	if url.is_empty():
		url = OS.get_environment("JULIA_BRIDGE_URL").strip_edges()
	if not url.is_empty():
		local_server_url = url
		julia_server_url = url


func _boot() -> void:
	_bind_entity_service()
	if enabled:
		_check_health()

## Mirror EntityService's roster into the orchestrator. Deferred so the
## autoload order never matters; idempotent.
func _bind_entity_service() -> void:
	if _bound or not enabled:
		return
	if EntityService == null:
		return
	EntityService.entity_registered.connect(_on_entity_registered)
	EntityService.entity_unregistered.connect(_on_entity_unregistered)
	_bound = true
	GameLog.info("MultiIsoService: bound to EntityService (entity roster mirrored)")


## Static accessor for the running autoload (null when not registered).
static func instance() -> Node:
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		return (tree as SceneTree).root.get_node_or_null("MultiIsoService")
	return null

## -------------------------------------------------------------------------
## Public API
## -------------------------------------------------------------------------

## Register a player/enemy/NPC on the Julia orchestrator.
## Call this once per entity when they spawn in the world.
## `chunk_key` is the canonical clipmap cell (PropChunk key); -1 means
## "no position", so the entity indexes on every axis except `chunk`.
func register_entity(
	entity_id: String,
	spatial_vertex: int,
	faction_id: int,
	social_group: int = 0,
	game_class: int = 0,
	birth_year: int = 2026,
	chunk_key: int = -1
) -> void:
	var body := {
		"id": entity_id,
		"spatial_vertex": spatial_vertex,
		"faction_id": faction_id,
		"social_group": social_group,
		"game_class": game_class,
		"birth_year": birth_year,
		"chunk_key": chunk_key,
	}
	await _http_post("/register", body)

## Unregister an entity (removes it from every axis bucket).
func unregister_entity(entity_id: String) -> void:
	if not enabled:
		return
	await _http_post("/unregister", {"id": entity_id})

## Register many entities in ONE request (the roster-mirror flush path).
## `entities` is an Array of /register-shaped Dictionaries.
func register_entities(entities: Array) -> Dictionary:
	if not enabled or entities.is_empty():
		return {}
	return await _enqueue("/batch_register", HTTPClient.METHOD_POST, JSON.stringify(entities))

## Unregister many ids in ONE request (the roster-mirror flush path).
func unregister_entities(ids: Array) -> Dictionary:
	if not enabled or ids.is_empty():
		return {}
	return await _enqueue("/batch_unregister", HTTPClient.METHOD_POST, JSON.stringify(ids))

## Query all entities at a given icosahedral vertex.
func query_spatial(vertex: int) -> Array:
	var result := await _http_get("/spatial/%d" % vertex)
	return result.get("entity_ids", [])

## Query all entities in a given faction.
func query_faction(faction_id: int) -> Array:
	var result := await _http_get("/faction/%d" % faction_id)
	return result.get("entity_ids", [])

## Query all entities in a given social group.
func query_social(group: int) -> Array:
	var result := await _http_get("/social/%d" % group)
	return result.get("entity_ids", [])

## Query all entities in an EXACT canonical clipmap chunk (PropChunk key).
## The chunk is the player-independent cell the whole online pipeline shares
## (labs/prd-clipmap.md sec. 12); this is the spatial reader the coarse
## vertex axis could not give.
func query_chunk(chunk_key: int) -> Array:
	var result := await _http_get("/chunk/%d" % chunk_key)
	return result.get("entity_ids", [])

## Availability-aware chunk read: `{"available": bool, "ids": Array}`.
## `available` is false ONLY on a transport failure (empty reply); an empty
## cell is available=true with ids=[]. A reader uses this to tell "sidecar
## down" from "cell empty" WITHOUT a separate /health probe -- which would be
## a second client round-trip (each costs several frames through HTTPRequest).
func query_chunk_checked(chunk_key: int) -> Dictionary:
	var result: Dictionary = await _http_get("/chunk/%d" % chunk_key)
	if result.is_empty():
		return {"available": false, "ids": []}
	return {"available": true, "ids": result.get("entity_ids", [])}

## Convenience: entities in the canonical chunk containing a direction.
func query_chunk_at_dir(dir: Vector3, depth: int = PropChunk.DEFAULT_DEPTH) -> Array:
	return await query_chunk(PropChunk.chunk_for_dir(dir, depth))

## Run several axis queries in ONE request (fewer client round-trips; each
## Godot HTTPRequest round-trip spans several frames). `queries` is an Array
## of spec Dictionaries: {kind:"chunk", key:int} | {kind:"spatial", v:int} |
## {kind:"faction", f:int} | {kind:"social", s:int} |
## {kind:"intersect", spatial?:int, faction?:int, social?:int, chunk?:int}.
## Returns an Array of id Arrays, one per query ([] on any failure).
func query_batch(queries: Array) -> Array:
	if not enabled or queries.is_empty():
		return []
	var result: Dictionary = await _enqueue("/batch_query", HTTPClient.METHOD_POST,
		JSON.stringify({"queries": queries}))
	return result.get("results", [])

## Multi-axis intersection: entities that match ALL specified criteria.
## Returns Array of entity_ids. `chunk_key` (>= 0) adds the EXACT canonical
## clipmap cell to the intersection, so a query can be "these players, in
## this chunk, of this faction" instead of the coarse vertex alone.
func query_intersect(
	spatial_vertex: int = -1,
	faction_id: int = -1,
	social_group: int = -1,
	chunk_key: int = -1
) -> Array:
	var body := {}
	if spatial_vertex >= 0:
		body["spatial_vertex"] = spatial_vertex
	if faction_id >= 0:
		body["faction_id"] = faction_id
	if social_group >= 0:
		body["social_group"] = social_group
	if chunk_key >= 0:
		body["chunk_key"] = chunk_key
	var result := await _http_post("/intersect", body)
	return result.get("entity_ids", [])

## Get orchestrator statistics.
func get_stats() -> Dictionary:
	if _last_stats.is_empty():
		_last_stats = await _http_get("/stats")
	return _last_stats

## Check if the Julia server is healthy.
func is_healthy() -> bool:
	var result: Dictionary = await _http_get("/health")
	return result.get("status") == "ok"

## -------------------------------------------------------------------------
## Internal HTTP helpers
##
## All outbound traffic rides ONE serial queue: a single HTTPRequest node
## cannot serve overlapping requests, and entity registration (bursty at
## spawn) must never clobber a query's reply. Each caller awaits its own
## entry's completion.
## -------------------------------------------------------------------------

func _get_server_url() -> String:
	return local_server_url if use_localhost else julia_server_url

func _http_get(endpoint: String) -> Dictionary:
	return await _enqueue(endpoint, HTTPClient.METHOD_GET, "")

func _http_post(endpoint: String, body: Dictionary) -> Dictionary:
	return await _enqueue(endpoint, HTTPClient.METHOD_POST, JSON.stringify(body))

## Enqueue one request and await its parsed JSON reply ({} on any failure).
func _enqueue(endpoint: String, method: int, body: String) -> Dictionary:
	if not enabled:
		return {}
	var entry := {"endpoint": endpoint, "method": method, "body": body,
		"done": false, "result": {}}
	_queue.append(entry)
	_pump()
	while not entry["done"]:
		await get_tree().process_frame
	return entry["result"]

## Start the next queued request if nothing is in flight.
func _pump() -> void:
	if _busy or _queue.is_empty():
		return
	var entry: Dictionary = _queue[0]
	var url: String = _get_server_url() + str(entry["endpoint"])
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Accept: application/json",
	])
	var err: int
	if entry["method"] == HTTPClient.METHOD_GET:
		err = _http_request.request(url, headers, HTTPClient.METHOD_GET)
	else:
		err = _http_request.request(url, headers, HTTPClient.METHOD_POST, entry["body"])
	if err != OK:
		GameLog.error("MultiIsoService: request to %s failed -- %d" % [url, err])
		_queue.pop_front()
		entry["done"] = true
		entry["result"] = {}
		_pump()
		return
	_busy = true

func _check_health() -> void:
	if not enabled:
		return
	_health_request.request(_get_server_url() + "/health",
		PackedStringArray(["Accept: application/json"]), HTTPClient.METHOD_GET)

func _on_health_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if response_code == 200 and not body.is_empty():
		_warned_unreachable = false
		GameLog.info("MultiIsoService: Julia server is healthy")
	elif not _warned_unreachable:
		_warned_unreachable = true
		GameLog.warn("MultiIsoService: Julia server not reachable at %s (bridge degrades to empty)" % _get_server_url())

## ---- EntityService hooks (the real consumer) ----

## Resolve the entity's REAL spatial vertex (0-11) from its world
## position: the nearest icosahedral vertex to the planet-radial
## direction. Falls back to the faction/team cluster bucket ONLY when
## the entity carries no usable position (a bare in-memory node). The
## orchestrator's spatial axis is the whole point of the multi-iso
## index, so feeding it a fabricated vertex (the old team_id/faction
## hash) made every spatial query a lie.
## The canonical clipmap chunk for an entity, or -1 when it has no
## position. The direction is the planet-radial unit vector, the SAME
## frame the vertex axis and the prop layer use, so the chunk the server
## indexes is the chunk a client derives for that cell.
func _chunk_for_entity(entity) -> int:
	var dir: Vector3 = _planet_dir(entity)
	if dir.length_squared() <= 0.000001:
		return -1
	return PropChunk.chunk_for_dir(dir, PropChunk.DEFAULT_DEPTH)


func _vertex_for_entity(entity) -> int:
	var dir: Vector3 = _planet_dir(entity)
	if dir.length_squared() > 0.000001:
		return _nearest_vertex(dir)
	if "team_id" in entity and int(entity.team_id) != 0:
		return absi(int(entity.team_id)) % 12
	if "faction_id" in entity and str(entity.faction_id) != "":
		return absi(hash(str(entity.faction_id))) % 12
	return 0


## Index (0-11) of the unit icosahedron vertex nearest `dir`. Reads the
## static VERTICES const, so no instance is needed (nearest_vertex on
## icosahedral.gd is an instance method).
func _nearest_vertex(dir: Vector3) -> int:
	var d: Vector3 = dir.normalized()
	var best: int = 0
	var best_dot: float = -2.0
	var verts: PackedVector3Array = IcosahedralScript.VERTICES
	for i in range(verts.size()):
		var dot: float = d.dot(verts[i].normalized())
		if dot > best_dot:
			best_dot = dot
			best = i
	return best


## The entity's planet-radial unit direction, or Vector3.ZERO when the
## position is unavailable. Uses planet_center when the body carries it
## (the globe frame); otherwise the world origin is the center.
func _planet_dir(entity) -> Vector3:
	var pos: Vector3 = _entity_position(entity)
	if pos == Vector3.ZERO:
		return Vector3.ZERO
	var center := Vector3.ZERO
	if "planet_center" in entity and entity.planet_center is Vector3:
		center = entity.planet_center
	var rel: Vector3 = pos - center
	if rel.length_squared() < 0.000001:
		return Vector3.ZERO
	return rel.normalized()


## Safe position read: global_position throws outside the tree; fall
## back to the local `position` property, then Vector3.ZERO.
func _entity_position(entity) -> Vector3:
	if entity is Node3D and entity.is_inside_tree():
		return entity.global_position
	if "position" in entity and entity.position is Vector3:
		return entity.position
	return Vector3.ZERO


## The entity's faction bucket (0-99). An authored faction_id (a
## string) hashes stably; a numeric Faction/relation enum falls through.
func _faction_for_entity(entity) -> int:
	if "faction_id" in entity:
		var fid = entity.faction_id
		if fid is int:
			return absi(int(fid)) % 100
		if str(fid) != "":
			return absi(hash(str(fid))) % 100
	if "relation" in entity and entity.relation is int:
		return absi(int(entity.relation)) % 100
	return 0


func _on_entity_registered(entity, _metadata) -> void:
	if not enabled or entity == null or not ("entity_id" in entity):
		return
	_pending_register.append({
		"id": str(entity.entity_id),
		"spatial_vertex": _vertex_for_entity(entity),
		"faction_id": _faction_for_entity(entity),
		"social_group": 0,
		"game_class": 0,
		"birth_year": 2026,
		"chunk_key": _chunk_for_entity(entity),
	})
	_queue_flush()

func _on_entity_unregistered(entity, _metadata) -> void:
	if not enabled or entity == null or not ("entity_id" in entity):
		return
	_pending_unregister.append(str(entity.entity_id))
	_queue_flush()

## Schedule ONE batch flush at end of frame (idempotent per frame).
func _queue_flush() -> void:
	if _flush_queued:
		return
	_flush_queued = true
	_flush_batch.call_deferred()

## Flush the collected roster deltas in at most two round-trips. Registers go
## before unregisters so a body spawned AND despawned this frame nets out.
func _flush_batch() -> void:
	_flush_queued = false
	var regs := _pending_register
	var unregs := _pending_unregister
	_pending_register = []
	_pending_unregister = []
	if not regs.is_empty():
		await register_entities(regs)
	if not unregs.is_empty():
		await unregister_entities(unregs)

func _on_request_completed(
	_result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if _queue.is_empty():
		_busy = false
		return
	var entry: Dictionary = _queue.pop_front()
	_busy = false
	if response_code != 0 and not body.is_empty():
		var json := JSON.new()
		if json.parse(body.get_string_from_utf8()) == OK and json.get_data() is Dictionary:
			entry["result"] = json.get_data()
	entry["done"] = true
	_pump()
