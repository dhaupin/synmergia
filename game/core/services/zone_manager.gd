## ZoneManager - Zone state and transition management
## Handles zone transitions (seamless & instanced), population, and zone boundaries
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

const ZoneData = preload("res://core/schemas/zone_data.gd")
# Entity is not an autoload (class_name only). ZoneManager uses
# Entity.EntityType.X in entity classification, which requires
# Entity's class_name registered at parse time. Preload it here.
const Entity = preload("res://core/entities/entity.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")
# SpatialFragmenter is a pure-function utility (class_name registered, no autoload).
# Preload the script resource rather than referencing the class_name to avoid
# any shadowing ambiguity and to keep the dependency explicit.
const SpatialFragmenterScript = preload("res://core/frame/geometry/spatial_fragmenter.gd")
# NSC-9 bridge: connects NSC-9 spatial codes -> SpatialFragmenter -> T3 pipeline.
const Nsc9BridgeScript = preload("res://core/frame/geometry/nsc9_bridge.gd")
# NSC-9 math utilities (pure function for axis/encoding).
const Nsc9Script = preload("res://core/frame/math/nsc9.gd")
# Fragmenter (data sharding via Knuth multiplicative hash).
const FragmenterScript = preload("res://core/frame/geometry/fragmenter.gd")
# T3 state tree for persistence.
const T3Script = preload("res://core/frame/kv/t3.gd")
const DefinitionTreeScript = preload("res://core/frame/kv/definition_tree.gd")
# The one source of the play radius (`synmergia/world/planet_radius`), so the
# globe containment law never carries its own copy of 20000 (round 75).
const ZoneShell = preload("res://core/world/zone_spawner.gd")
const SeatFrame = preload("res://core/world/seat_law.gd")

# Spatial quantization: world units collapsed into a single address cell.
# A quantum of 500 means coordinates within the same 500-unit cube share
# the same quantized coordinate.
const SPATIAL_QUANTUM: float = 500.0

# A dungeon room's shell: wall thickness and the lid's height. A zone record
# authors a radius, never a height, so the height is stated once here (see
# `_build_room_shell`).
const ROOM_WALL_M: float = 0.6
const ROOM_CEILING_M: float = 8.0
# A ROOM IS A HALL, NOT THE ZONE'S HORDE SCOPE. The zone radius (160-200 m) is
# the ring the horde roams; a shell that big wrapped the whole spawn village in
# a dark box (measured in the first pixel round: the hero stood on the village
# grass inside a lid). The shell and the slab take the smaller of the two.
const ROOM_HALL_M: float = 20.0
# A ROOM STANDS IN ITS OWN SPACE. A dungeon is a zone RECORD, so its seat was
# derived in the base zone's own space: the slab landed on the floor line under
# the village meadow (measured live: slab y 0, meadow in the same x/z y ~5), and
# the physics pushed a seated body out of the hall onto grass while the boss
# stood on ground the room did not own. A room now stands a stated depth BELOW
# the floor it derived from, where no terrain is drawn and no zone claims the
# place. THE DEPTH IS THE RECORD'S (`ZoneData.instance_room_depth`): a depth
# counted at runtime (one storey per live instance id) moved the same dungeon on
# every visit, so a room now answers the same floor line every time.
# The room's entry shield, named ONCE: the grant writes this reason and the exit
# reads it back, so the two doors cannot disagree. DeathFeatures owns the
# `match` case that makes the reason block a hit.
const ROOM_ENTRY_REASON: String = "instance_entry"
# A ROOM'S BOSS STANDS ON ITS OWN SLOT. Two live rooms of the SAME dungeon share
# one floor line (the record owns the height), so their bosses would stand on
# one point. Each live room of a base zone takes a free LATERAL slot around the
# derived seat: slot 0 is the seat itself, and the y never moves.
const ROOM_SLOT_STEP_M: float = 5.0
# Slots walk a 60 degree ring; past six they take a wider ring. The room's slab
# half-span is ROOM_HALL_M, so a ring past ROOM_SLOT_MAX_M would stand a boss in
# the air: the point law wraps into the safe rings, and the door refuses a room
# when every safe slot is taken rather than stack two bosses on one point.
const ROOM_SLOT_RING: int = 6
const ROOM_SLOT_MAX_M: float = ROOM_HALL_M - 2.5


# Zone types
enum ZoneType {
	OPEN_WORLD,		 # Seamless, players always in same world
	INSTANCED,		 # Separate instance (dungeon, raid)
	SEAMLESS_INST # Instance but seamless (no loading screen)
}

const _kv_prefix := "zone:"
## Browser storage key for the visited-place ledger (T131): the web Codex
## reads the same list to mark a place "seen" or "not seen". The TypeScript
## side names the same key in src/lib/codex.ts and a receipt pins the match.
const VISITED_STORAGE_KEY := "synmergia.visitedPlaces"

# All loaded zones (zone_id -> zone_data)
var _zones: Dictionary = {}

# Players per zone (zone_id -> Array of player entities)
var _players_in_zone: Dictionary = {}

# Enemies per zone (zone_id -> Array of enemy entities)
var _enemies_in_zone: Dictionary = {}

# Instances (instance_id -> instance data)
var _instances: Dictionary = {}
var _next_instance_id: int = 1
# Each live room's floor slab (instance_id -> StaticBody3D). Two rooms of the
# same dungeon share one slab, so this is a POINTER into `_room_lines`, not the
# owner. Kept out of the instance RECORD because that record is persisted by
# duplication.
var _room_floors: Dictionary = {}
# Each live room's own shell (instance_id -> Node3D). Kept out of the instance
# RECORD for the same reason the floor is: that record is persisted by
# duplication, and a node is not data.
var _room_shells: Dictionary = {}
# One slab and one shell per FLOOR LINE (line key -> {slab, shell, rooms}). A
# room's line comes from its record now, so two live rooms of the SAME dungeon
# stand on one line and share one set of geometry; the two maps above are
# pointers into this table, not owners of the nodes.
var _room_lines: Dictionary = {}


# Zone transitions for seamless world (zone_id -> [connected_zone_ids])
var _zone_neighbors: Dictionary = {}

# Current zone for each entity
var _entity_zones: Dictionary = {}	# entity_id -> zone_id

## A body can stand outside EVERY authored zone region. On the globe that is
## most of the world: a zone's disc is a planar local frame at the origin, while
## the body walks a 20 km shell. "No claimant" used to mean "no answer" -- the
## body stayed tracked by the zone it had walked out of, and a body SPAWNED in
## the gap was never tracked at all (no respawn anchor, no ambience, blank map)
## with no message anywhere. The fallback below adopts the zone whose own SEAT
## is nearest, out to this reach; past it the body keeps its last zone and the
## reason is NAMED. The decision is readable through seam_gap_report().
@export var gap_claim_reach_m: float = 5000.0
var _seam_gap_reports: Dictionary = {}	# entity_id -> report Dictionary
var _seam_gap_log_keys: Dictionary = {}	# entity_id -> last logged key

# Anti-storm guards: zone seams overlap, so without these the seamless
# detector flip-flops entities across boundaries every physics frame and
# re-probes denied entries thousands of times per run (log spam + errors).
const ENTRY_RETRY_MSEC := 2000
var _entry_denied_at: Dictionary = {}	# entity_id -> last denial ticks

# Seamless transition tracking
var _transition_zones: Dictionary = {}	# zone_id -> [transition_bounds]
var _seamless_enabled: bool = true

# --- Spatial Fragmenter Integration ---
# Cached SpatialFragmenter instance (pure utility, stateless)
var _spatial_fragmenter: SpatialFragmenterScript = null

# Zone spatial addresses (zone_id -> int spatial address)
var _zone_spatial_addresses: Dictionary = {}

# Fragmenter (data sharding via Knuth multiplicative hash)
var _fragmenter: FragmenterScript = null

# NSC-9 bridge instance (pure utility, stateless)
var _nsc9_bridge: Nsc9BridgeScript = null

var _zone_nsc9_codes: Dictionary = {}
var _zone_shards: Dictionary = {}
var _t3: Variant = null
var _definition_tree: Variant = null

signal zone_loaded(zone_data)
signal zone_unloaded(zone_id: String)
signal player_entered_zone(player, zone)
## A player's FIRST arrival in a zone this session (T125): the arrival readout
## speaks from the place's own lore row, and the Chronicle lists every zone the
## player has stood in. Session-scoped, per player entity id.
signal player_first_entered_zone(player, zone)
## A player's FIRST arrival in an outer band this session (T126): the arrival
## readout raises the band's own lore card. Fired only when the player stands
## in a settled off-world band -- never during a loading cover or transit.
signal player_first_entered_band(player, band_id: String)

## entity_id -> {place_id: true} for this session. A place is a zone id or a
## band id; insertion order is visit order, which is the order the Chronicle
## lists places in. One ledger for zones and bands alike.
var _session_zone_visits: Dictionary = {}


## One door for "a player arrived in a zone": the signal a hundred consumers
## listen to, plus the world's music following the room they walked into.
## Both entry paths (the spatial claim and the explicit transition) go through
## here, so a cue cannot start on one and be missed on the other.
##
## THE PLAYER LAW (N38): the SIGNAL is the PLAYER's entry. The explicit path
## always guarded it with a type check; the seamless path called this door for
## EVERY body, so each enemy, NPC and training dummy that crossed a seam
## announced "Entered: <zone>" on the local screen -- measured at one boot:
## five toasts addressed to entity_31..entity_40, i.e. NPCs and a dummy, not
## the hero. Music still follows the zone for any body, because the cue is a
## property of where the body now stands.
func _announce_player_zone(entity, zone) -> void:
	if entity != null and ("entity_type" in entity) \
			and int(entity.entity_type) == Entity.EntityType.PLAYER:
		var zone_id: String = str(zone.id) if zone != null and "id" in zone else ""
		var entity_id: String = str(entity.entity_id) if "entity_id" in entity else ""
		if note_zone_visit(zone_id, entity_id):
			player_first_entered_zone.emit(entity, zone)
		player_entered_zone.emit(entity, zone)
	_apply_zone_music(zone)


## Record that a player stood in a place (zone or band) this session. True
## when this is the first visit (the one arrival that raises the readout).
func note_place_visit(place_id: String, entity_id: String = "") -> bool:
	var pid := place_id.strip_edges()
	if pid == "":
		return false
	var visits: Dictionary = _session_zone_visits.get(entity_id, {})
	if visits.has(pid):
		return false
	visits[pid] = true
	_session_zone_visits[entity_id] = visits
	_publish_visit_ledger(entity_id)
	return true


## Back-compat alias (T125 callers and receipts): a zone visit is a place visit.
func note_zone_visit(zone_id: String, entity_id: String = "") -> bool:
	return note_place_visit(zone_id, entity_id)


## The places (zones and bands) one player has stood in this session, in visit
## order. The Chronicle's Places list reads this -- one ledger, no second tally.
func visited_place_ids(entity_id: String = "") -> Array[String]:
	var out: Array[String] = []
	var visits: Dictionary = _session_zone_visits.get(entity_id, {})
	for pid in visits.keys():
		out.append(str(pid))
	return out


## Back-compat alias: the session ledger, now including band arrivals.
func visited_zone_ids(entity_id: String = "") -> Array[String]:
	return visited_place_ids(entity_id)


## The last place (zone or band) one player walked this session, in visit
## order, or "" when the ledger is empty. A band id means the last walked
## place was an outer band (T131).
func last_visited_place_id(entity_id: String = "") -> String:
	var visits: Dictionary = _session_zone_visits.get(entity_id, {})
	var keys: Array = visits.keys()
	if keys.is_empty():
		return ""
	return str(keys[keys.size() - 1])


## The visited-place ledger as a JSON array string, in visit order. This is
## the exact payload the web bridge writes to browser storage.
func visit_ledger_json(entity_id: String = "") -> String:
	return JSON.stringify(visited_place_ids(entity_id))


## The browser-storage statement for a ledger payload. Built once so a test
## can read the exact script the web build evaluates.
static func web_ledger_script(payload_json: String) -> String:
	return "window.localStorage.setItem(%s, %s);" % [
		JSON.stringify(VISITED_STORAGE_KEY), JSON.stringify(payload_json)]


## Write the ledger to browser storage on the web build (no-op elsewhere),
## so the Codex place pages read the same walked list the game keeps.
func _publish_visit_ledger(entity_id: String = "") -> void:
	if not OS.has_feature("web"):
		return
	if not Engine.has_singleton("JavaScriptBridge"):
		return
	var js = Engine.get_singleton("JavaScriptBridge")
	if js == null or not js.has_method("eval"):
		return
	js.eval(web_ledger_script(visit_ledger_json(entity_id)), true)


## Clear the session visit ledger (one player, or all players when empty).
func clear_session_visits(entity_id: String = "") -> void:
	if entity_id == "":
		_session_zone_visits.clear()
	else:
		_session_zone_visits.erase(entity_id)
	_publish_visit_ledger(entity_id)


## AudioService owns the playback rule; this only hands it the record. A zone
## that authors no cue is silence.
func _apply_zone_music(zone) -> void:
	var audio = get_node_or_null("/root/AudioService")
	if audio == null or not audio.has_method("play_zone_music"):
		return
	audio.play_zone_music(zone)
signal player_exited_zone(player, zone)
signal zone_population_changed(zone_id: String, count: int)

# Entity zone entry/exit signals (for all entity types)
signal entity_entered_zone(entity, zone)
signal entity_exited_zone(entity, zone)

# Seamless transition signals
signal seamless_transition_started(entity, from_zone, to_zone)
signal seamless_transition_completed(entity, to_zone)
signal seamless_transition_cancelled(entity, reason)

# Instance signals
signal instance_created(instance_id: String, zone_data)
signal instance_destroyed(instance_id: String)
signal instance_joined(player, instance_id)
signal instance_left(player, instance_id)
signal instance_cleared(instance_id: String, data: Dictionary)

func _ready() -> void:
	GameLog.info("ZoneManager: Ready")
	_init_spatial_fragmenter()
	_load_zone_state()

## Physics process: check all entities for zone transitions
func _physics_process(delta: float) -> void:
	if not _seamless_enabled:
		return
	process_seamless_transitions()
	_detect_new_entity_zone_entries()
	_poll_band_arrivals()


## Poll the local player for an outer-band arrival (T126). Guarded: only an
## off-world player who is inside the settled world root and not under a
## loading cover counts, so a transit tunnel or a loading step never raises a
## band card.
func _poll_band_arrivals() -> void:
	if _loading_cover_visible():
		return
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null or not pm.has_method("get_local_player"):
		return
	var player = pm.get_local_player()
	if player == null or not is_instance_valid(player):
		return
	poll_band_arrival(player)


## True while a loading overlay covers the tree. A band arrival waits for the
## overlay to lift (the player is then standing at the real destination, not
## passing through on a loading step).
func _loading_cover_visible() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var boot := tree.root.get_node_or_null("BootLoadingLayer/BootLoadingOverlay") as CanvasItem
	if boot != null and boot.visible:
		return true
	var lui = LoadingUI.instance
	if lui != null and is_instance_valid(lui) and lui.visible and lui.is_inside_tree():
		return true
	return false


## The band the entity stands in on a conjured globe, asked of the globe
## itself (`band_id_at`). Returns "" for the main world, rooms/spectate scopes,
## bodies not yet inside the globe world root, or a stale world id. Does not
## touch the ledger.
func band_id_under(entity) -> String:
	if entity == null or not is_instance_valid(entity):
		return ""
	if not ("entity_type" in entity) or int(entity.entity_type) != Entity.EntityType.PLAYER:
		return ""
	if not (entity is Node3D) or not entity.is_inside_tree():
		return ""
	if _in_room_scope(entity):
		return ""
	var scope := _room_scope_service()
	if scope == null or not scope.has_method("world_of"):
		return ""
	var world := str(scope.world_of(str(entity.entity_id)))
	if world == "" or world == "main":
		return ""
	if "world_id" in entity:
		var wid := str(entity.world_id)
		if wid != "" and wid != world:
			return ""
	var tree := get_tree()
	if tree == null:
		return ""
	var world_root := tree.get_first_node_in_group("world_root_" + world)
	if world_root == null or not (world_root is Node3D):
		return ""
	if not world_root.is_ancestor_of(entity):
		return ""
	var host = world_root.get_parent()
	if host == null or not host.has_method("band_id_at"):
		return ""
	return str(host.band_id_at((entity as Node3D).global_position))


## Record a first band arrival for an entity: one signal per place per player
## per session. Returns the band id when this call was the first visit.
func poll_band_arrival(entity) -> String:
	if entity == null or not is_instance_valid(entity):
		return ""
	var band_id := band_id_under(entity)
	if band_id == "":
		return ""
	var entity_id: String = str(entity.entity_id) if "entity_id" in entity else ""
	if not note_place_visit(band_id, entity_id):
		return ""
	player_first_entered_band.emit(entity, band_id)
	return band_id

## Initialize SpatialFragmenter, Fragmenter, and NSC-9 bridge instances.
func _init_spatial_fragmenter() -> void:
	if SpatialFragmenterScript:
		_spatial_fragmenter = SpatialFragmenterScript.new()
		GameLog.debug("ZoneManager: SpatialFragmenter initialized")
	else:
		GameLog.warn("ZoneManager: SpatialFragmenterScript not available; spatial features disabled")

	if FragmenterScript:
		_fragmenter = FragmenterScript.new()
		GameLog.debug("ZoneManager: Fragmenter initialized")
	else:
		GameLog.warn("ZoneManager: FragmenterScript not available; state fragmenting disabled")

	if Nsc9BridgeScript:
		_nsc9_bridge = Nsc9BridgeScript.new()
		GameLog.debug("ZoneManager: NSC-9 bridge initialized")
	else:
		GameLog.warn("ZoneManager: Nsc9BridgeScript not available; NSC-9 pipeline disabled")

func _get_t3() -> Variant:
	if _t3 != null: return _t3
	if T3Script: _t3 = T3Script.new()
	return _t3

## Lazy DefinitionTree (frame definition tree, arch §9) for world-config mirroring.
func _get_definition_tree() -> Variant:
	if _definition_tree != null: return _definition_tree
	if DefinitionTreeScript: _definition_tree = DefinitionTreeScript.new()
	return _definition_tree

## Public accessor for SpatialFragmenter (for cross-service spatial queries)
func get_spatial_fragmenter():
	return _spatial_fragmenter

## Public accessor for NSC-9 bridge
func get_nsc9_bridge():
	return _nsc9_bridge

## Shard zone world state using lattice keys for distributed storage.
## Returns Array[Dictionary] with shard, data, size, checksum, and lattice_key.
func _shard_zone_world(zone_id: String, world_state: Dictionary) -> Array[Dictionary]:
	if _fragmenter == null:
		return []
	var sequence: int = zone_id.hash()
	var keys: Array[String] = _fragmenter.derive_lattice_keys(sequence, 5)
	var fragments: Array[Dictionary] = _fragmenter.fragment(world_state, 5)
	for i in range(fragments.size()):
		fragments[i]["lattice_key"] = keys[i] if i < keys.size() else ""
	return fragments

## Restore zone world state from fragments.
## Returns the reconstructed world state dictionary.
func _restore_zone_world(zone_id: String, fragments: Array[Dictionary]) -> Dictionary:
	if _fragmenter == null:
		return {}
	var welded: String = _fragmenter.weld(fragments)
	if welded == "":
		return {}
	var parsed: Variant = JSON.parse_string(welded)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed

## Compute spatial depth based on zone radius
## Larger zones get lower depth (coarser granularity), smaller zones get higher depth
func _compute_zone_depth(radius: float) -> int:
	if radius <= 0.0:
		return 12
	# Simple linear depth calculation: larger zones get coarser granularity
	var depth: int = 24 - int(radius / 100.0)
	return clamp(depth, 0, 24)

## Compute deterministic face code from zone_id hash (0-11 for icosahedral faces)
func _compute_zone_face(zone_id: String) -> int:
	var hash: int = 0
	for i in range(zone_id.length()):
		hash = (hash * 31) + zone_id.unicode_at(i)
	return abs(hash) % 12

## Compute a deterministic NSC-9 code for a zone.
func _compute_nsc9_code(zone_id: String, zone_center: Vector3) -> int:
	if _nsc9_bridge == null:
		return -1
	if zone_center == Vector3.ZERO:
		return -1

	# Facility: deterministic from zone_id hash (0-999)
	var facility: int = abs(hash(zone_id)) % 1000

	# Axis: nearest icosahedral vertex from zone center
	var lat: float = rad_to_deg(asin(clampf(zone_center.normalized().y, -1.0, 1.0)))
	var lon: float = rad_to_deg(atan2(zone_center.normalized().z, zone_center.normalized().x))
	var vertex: int = Nsc9Script.nearest_vertex(lat, lon)
	var axis: int = Nsc9Script.spatial_axis(vertex)

	# Sequence: deterministic from zone_id hash (0-16M)
	var sequence: int = abs(hash(zone_id + ":nsc9")) % 1_000_000

	return Nsc9Script.encode_int(facility, axis, sequence)

## Generate spatial address for a zone based on its center and radius
func _compute_spatial_address(zone) -> int:
	if _spatial_fragmenter == null or zone == null:
		return 0
	var x: int = int(zone.zone_center.x / SPATIAL_QUANTUM)
	var y: int = int(zone.zone_center.y / SPATIAL_QUANTUM)
	var z: int = int(zone.zone_center.z / SPATIAL_QUANTUM)
	var depth: int = _compute_zone_depth(zone.zone_radius)
	# Use a single vertex (0) for all zones to ensure they share the same spatial tree
	# for neighbor detection and seamless transitions
	var vertex: int = 0
	return _spatial_fragmenter.make_address(x, y, z, depth, vertex)


## Get the spatial address for a zone by ID.
## Returns 0 if SpatialFragmenter is unavailable or the zone does not exist.
func get_zone_spatial_address(zone_id: String) -> int:
	if _spatial_fragmenter == null:
		return 0
	var zone = _zones.get(zone_id)
	if zone == null:
		return 0

	var cached: int = _zone_spatial_addresses.get(zone_id, 0)
	if cached != 0:
		return cached

	var address: int = _compute_spatial_address(zone)
	if address != 0:
		_zone_spatial_addresses[zone_id] = address
		return address
	return 0


## Load all zones from data
func load_zones() -> void:
	var data_service = DataService
	if not data_service:
		GameLog.warn("ZoneManager: DataService not available")
		return

	var zone_data_list: Array = data_service.get_all_zones()
	for zone_data in zone_data_list:
		register_zone(zone_data)

	GameLog.info("ZoneManager: Loaded %d zones" % _zones.size())

	# Mirror zone definitions into the frame definition tree (arch §9:
	# definition tree holds world config -- zones, npcs, loot tables, ...)
	var def_tree = _get_definition_tree()
	if def_tree:
		var mirrored := 0
		for zone_data in zone_data_list:
			if zone_data == null or zone_data.id == "":
				continue
			var def_data := {
				"display_name": zone_data.display_name,
				"pvp_mode": str(zone_data.pvp_mode),
				"level_requirement": zone_data.level_requirement,
				"zone_radius": zone_data.zone_radius,
			}
			def_tree.insert_def("definitions/zones/%s" % zone_data.id, "zone", zone_data.id, def_data)
			mirrored += 1
		GameLog.info("ZoneManager: Mirrored %d zone definitions into definition tree" % mirrored)

	# Auto-register zone neighbors based on proximity
	auto_register_zone_neighbors()


## Definition-tree lookup for a zone (mirror of the ZoneData world config).
func get_zone_def(zone_id: String) -> Dictionary:
	var def_tree = _get_definition_tree()
	if def_tree == null:
		return {}
	return def_tree.get_def("definitions/zones/%s" % zone_id)

## Register a zone
func register_zone(zone_data) -> bool:
	if zone_data == null:
		return false

	# Defense in depth: Check for duplicate zone ID
	if _zones.has(zone_data.id):
		GameLog.error("ZoneManager: Duplicate zone ID '%s' - cannot register" % zone_data.id)
		return false

	_zones[zone_data.id] = zone_data
	_players_in_zone[zone_data.id] = []
	_enemies_in_zone[zone_data.id] = []

	# Generate NSC-9 code for the zone (for T3 pipeline)
	var nsc9_code: int = _compute_nsc9_code(zone_data.id, zone_data.zone_center)
	_zone_nsc9_codes[zone_data.id] = nsc9_code
	if nsc9_code != -1:
		GameLog.debug("ZoneManager: Generated NSC-9 code for zone %s (0x%08x)" % [zone_data.id, nsc9_code])

	# Shard zone world for distributed storage
	var world_state := {"id": zone_data.id, "display_name": zone_data.display_name, "zone_center": zone_data.zone_center, "zone_radius": zone_data.zone_radius, "is_instanced": zone_data.is_instanced, "level_requirement": zone_data.level_requirement}
	_zone_shards[zone_data.id] = _shard_zone_world(zone_data.id, world_state)

	# Generate spatial address for the zone (graceful degradation if SpatialFragmenter unavailable)
	var spatial_addr: int = _compute_spatial_address(zone_data)
	if spatial_addr != 0:
		_zone_spatial_addresses[zone_data.id] = spatial_addr
		if _spatial_fragmenter:
			GameLog.debug("ZoneManager: Generated spatial address for zone %s (key: %s)" % [zone_data.id, _spatial_fragmenter.generate_key(spatial_addr)])

	_persist_zone(zone_data.id)

	zone_loaded.emit(zone_data)
	GameLog.debug("ZoneManager: Registered zone %s" % zone_data.id)
	return true

## Auto-register zone neighbors based on spatial proximity
## Uses SpatialFragmenter as primary mechanism; falls back to Euclidean distance if unavailable.
func auto_register_zone_neighbors(max_distance: float = -1.0) -> void:
	var zones_array: Array = _zones.values()
	var registered_count: int = 0

	for i in range(zones_array.size()):
		var zone1 = zones_array[i]
		for j in range(i + 1, zones_array.size()):
			var zone2 = zones_array[j]

			var should_register: bool = false

			# Primary: SpatialFragmenter proximity check
			if _spatial_fragmenter != null:
				var addr1: int = get_zone_spatial_address(zone1.id)
				var addr2: int = get_zone_spatial_address(zone2.id)
				if addr1 != 0 and addr2 != 0:
					# Zones are neighbors if they share a common ancestor at a depth
					# indicating proximity. Lower depth = larger region = more distant.
					# We use ancestor depth threshold derived from zone radii.
					var ancestor: int = _spatial_fragmenter.find_common_ancestor([addr1, addr2])
					if ancestor != 0:
						var ancestor_depth: int = _spatial_fragmenter.get_depth(ancestor)
						# Threshold: zones with larger radii get lower depth (coarser).
						# Combine both zones' computed depths for a fair threshold.
						var depth1: int = _compute_zone_depth(zone1.zone_radius)
						var depth2: int = _compute_zone_depth(zone2.zone_radius)
						var threshold_depth: int = maxi(depth1, depth2)
						should_register = ancestor_depth <= threshold_depth

			# Fallback: Euclidean distance (only if SpatialFragmenter unavailable or inconclusive)
			if not should_register:
				var fallback_distance: float = max_distance
				if fallback_distance < 0.0:
					# Derive from zone radii: combined radius + buffer
					fallback_distance = zone1.zone_radius + zone2.zone_radius + 200.0
				var distance: float = zone1.zone_center.distance_to(zone2.zone_center)
				should_register = distance <= fallback_distance

			if should_register:
				register_zone_neighbors(zone1.id, zone2.id)
				registered_count += 1

	GameLog.info("ZoneManager: Auto-registered %d zone neighbor connections" % registered_count)

func get_all_zones() -> Array:
	return _zones.values()


## The zone ids, SORTED. A content hash folds these, and Dictionary key order is
## insertion order -- two servers that loaded the same zones in a different order
## would otherwise hash differently. Sorted is the one order both can agree on.
func get_zone_ids() -> Array[String]:
	var ids: Array[String] = []
	for zone_id in _zones.keys():
		ids.append(str(zone_id))
	ids.sort()
	return ids

## Get zone by ID
func get_zone(zone_id: String) -> ZoneData:
	return _zones.get(zone_id)

## Get players in a zone
func get_players_in_zone(zone_id: String) -> Array:
	return _players_in_zone.get(zone_id, [])

## Get enemies in a zone
func get_enemies_in_zone(zone_id: String) -> Array:
	return _enemies_in_zone.get(zone_id, [])

## Get zone population
func get_zone_population(zone_id: String) -> int:
	return _players_in_zone.get(zone_id, []).size()

## Get current zone for an entity
func get_entity_zone(entity) -> ZoneData:
	var zone_id = _entity_zones.get(entity.entity_id, "")
	if zone_id == "":
		return null
	return _zones.get(zone_id)

## Get current zone ID for an entity
func get_entity_zone_id(entity) -> String:
	return _entity_zones.get(entity.entity_id, "")

## Get spatial fragment metadata for a zone
func get_zone_spatial_fragment(zone_id: String) -> Dictionary:
	if _spatial_fragmenter == null:
		return {}
	var address: int = get_zone_spatial_address(zone_id)
	if address == 0:
		return {}
	var zone = _zones.get(zone_id)
	if zone == null:
		return {}
	var key: String = _spatial_fragmenter.generate_key(address)
	var bbox: Dictionary = _spatial_fragmenter.get_bounding_box(address)
	return {
		"zone_id": zone_id,
		"address": address,
		"key": key,
		"bbox": bbox,
		"depth": _spatial_fragmenter.get_depth(address),
		"vertex": _spatial_fragmenter.get_vertex(address)
	}

## Get the NSC-9 code for a zone by ID.
## Returns -1 if the NSC-9 bridge is unavailable or the zone does not exist.
func get_zone_nsc9_code(zone_id: String) -> int:
	if _nsc9_bridge == null:
		return -1
	var zone = _zones.get(zone_id)
	if zone == null:
		return -1
	# Check cache first
	var cached_code: int = _zone_nsc9_codes.get(zone_id)
	if cached_code != -1:
		return cached_code
	return _compute_nsc9_code(zone_id, zone.zone_center)

## Get the T3 path for a zone's NSC-9 spatial fragment.
## Returns "" if the NSC-9 bridge is unavailable or the code is non-spatial.
func get_zone_nsc9_t3_path(zone_id: String) -> String:
	if _nsc9_bridge == null:
		return ""
	var code: int = get_zone_nsc9_code(zone_id)
	if code == -1:
		return ""
	return _nsc9_bridge.nsc9_to_t3_path(code)

## Get the cached shard fragments for a zone.
## Returns empty array if not sharded or zone does not exist.
func get_zone_shards(zone_id: String) -> Array[Dictionary]:
	return _zone_shards.get(zone_id, [])

## Handle entity entering a zone
func entity_enter_zone(entity, zone) -> bool:
	if entity == null or zone == null:
		return false

	# Denial cooldown: untracked entities are re-probed every physics
	# frame by the seamless detector, so a persistent denial (level gate,
	# blocked faction/species) would spam this path thousands of times
	# per run. Back off per entity before re-testing the gate.
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - int(_entry_denied_at.get(entity.entity_id, -1000000)) < ENTRY_RETRY_MSEC:
		return false

	# Check entry requirements
	if not zone.can_enter(entity):
		_entry_denied_at[entity.entity_id] = now_ms
		GameLog.debug("ZoneManager: %s cannot enter zone %s" % \
			[str(entity.get("display_name")) if entity.get("display_name") != null else "entity", zone.id])
		return false
	_entry_denied_at.erase(entity.entity_id)

	# Remove from old zone
	var old_zone_id = _entity_zones.get(entity.entity_id, "")
	if old_zone_id != "":
		entity_exit_zone(entity)

	# Add to new zone
	_entity_zones[entity.entity_id] = zone.id

	if entity.entity_type == Entity.EntityType.PLAYER:
		_players_in_zone[zone.id].append(entity)
		_announce_player_zone(entity, zone)
		zone_population_changed.emit(zone.id, get_zone_population(zone.id))
	elif entity.entity_type == Entity.EntityType.ENEMY:
		_enemies_in_zone[zone.id].append(entity)

	EventHub.entity_entered_zone.emit(entity, zone)
	entity_entered_zone.emit(entity, zone)
	GameLog.debug("ZoneManager: %s entered zone %s" % [entity.display_name, zone.id])
	return true

## Handle entity exiting a zone
func entity_exit_zone(entity) -> bool:
	var zone_id = _entity_zones.get(entity.entity_id, "")
	if zone_id == "":
		return false

	# Leaving a ROOM gives the body back its world: drop the room frame the
	# join door declared, or a hero keeps standing on +Y after it walks out of
	# a dungeon and the globe's radial never returns. A globe zone never had
	# the declaration, so this stays a no-op outside rooms.
	if is_room_id(zone_id):
		if "planar_seat" in entity:
			entity.planar_seat = false
		# The entry shield belongs to the ROOM, so it goes with it: a body that
		# walks straight back out must not carry a dungeon's grace into the
		# world (or into a bout, where a full block would swallow a duel).
		revoke_room_entry_shield(entity)

	var zone = _zones.get(zone_id)
	_entity_zones.erase(entity.entity_id)

	if entity.entity_type == Entity.EntityType.PLAYER:
		# A room's roster row can already be gone (a destroyed instance erases
		# it); releasing a body is bookkeeping, so a missing row is a no-op.
		if _players_in_zone.has(zone_id):
			_players_in_zone[zone_id].erase(entity)
		if zone:
			player_exited_zone.emit(entity, zone)
		zone_population_changed.emit(zone_id, get_zone_population(zone_id))
	elif entity.entity_type == Entity.EntityType.ENEMY:
		_enemies_in_zone[zone_id].erase(entity)

	if zone:
		EventHub.entity_exited_zone.emit(entity, zone)
		entity_exited_zone.emit(entity, zone)

	GameLog.debug("ZoneManager: %s exited zone %s" % [entity.display_name, zone_id])
	return true

## Check if entity can enter a zone
func can_enter_zone(entity, zone_id: String) -> bool:
	var zone = _zones.get(zone_id)
	if zone == null:
		return false
	return zone.can_enter(entity)

## Check if PvP is allowed between two entities in current zone
func can_pvp(entity1, entity2) -> bool:
	var zone_id = _entity_zones.get(entity1.entity_id, "")
	if zone_id == "":
		return false

	var zone = _zones.get(zone_id)
	if zone == null:
		return false

	return zone.can_pvp(entity1, entity2)

## Create an instance (dungeon, etc.)
func create_instance(base_zone_id: String, owner_id: String = "") -> String:
	# A ROOM IS NOT A BASE FOR A ROOM. A live room registers its own ZoneData, so
	# `get_zone("instance_0")` answers -- which means an instance id reaching
	# this door used to mint a room out of a room, deep-copying a room's record.
	# A named refusal closes the door; the room's base zone is the honest base.
	if is_room_id(base_zone_id):
		GameLog.warn("ZoneManager: Cannot create an instance from room '%s': a room is not a base for another room" % base_zone_id)
		return ""
	# The split law runs BEFORE the rate limit, so a caller told "no" learns the
	# reason instead of spending the owner's token to hear the limiter.
	var split := instance_refusal(base_zone_id, owner_id)
	if split != "":
		GameLog.warn("ZoneManager: Cannot create an instance from %s: %s" % [base_zone_id, split])
		return ""

	# QoS: Rate limit instance creation
	if owner_id != "" and not QoSService.rate_limit(owner_id, "instance"):
		GameLog.debug("ZoneManager: Rate limited instance creation for %s" % owner_id)
		return ""

	var base_zone = _zones.get(base_zone_id)
	if base_zone == null:
		GameLog.warn("ZoneManager: Cannot create instance, base zone %s not found" % base_zone_id)
		return ""

	# THE ROOM'S OWN SLOT, not a storey: the record owns the height, so two live
	# rooms of one dungeon need a LATERAL mark to keep their bosses apart. A full
	# ring refuses the room BY NAME: a boss in the air is worse than a queue.
	var slot: int = _next_room_slot(base_zone_id)
	if slot < 0:
		GameLog.warn("ZoneManager: no floor-safe boss slot is free for '%s' (all %d slots taken)" % [
			base_zone_id, max_room_slots()])
		return ""
	var instance_id = "instance_%d" % _next_instance_id
	_next_instance_id += 1

	var instance_data := {
		"instance_id": instance_id,
		"base_zone_id": base_zone_id,
		"owner_id": owner_id,
		"zone_data": base_zone.duplicate(true),
		"players": [],
		"enemies": [],
		"room_slot": slot,
		"created_at": Time.get_ticks_msec()
	}

	# Set instance properties
	instance_data.zone_data.id = instance_id
	instance_data.zone_data.is_instanced = true

	_instances[instance_id] = instance_data
	register_zone(instance_data.zone_data)
	_build_room_floor(instance_id, instance_data.zone_data)
	_persist_instances()

	instance_created.emit(instance_id, instance_data.zone_data)
	GameLog.info("ZoneManager: Created instance %s from %s" % [instance_id, base_zone_id])
	return instance_id

## A DUNGEON ROOM NEEDS A FLOOR OF ITS OWN. A dungeon is a zone record, not a
## scene: the body the seat door puts at the floor line had nothing under it,
## so it fell out of the world (measured in `test_dungeon_seat` P8: y -4.6 ->
## -71.6 in two seconds, `is_on_floor` false). The slab is the room's own data
## -- its derived seat, its own radius, top face exactly on the contract's
## floor line -- and it is freed with the last room on that line.
##
## The slab's TOP FACE is the room's own floor line: the room space point that
## `resolve_zone_or_room` answers and the seat door moves bodies to, so feet,
## boss and slab can never be measured against two different sheets.
##
## An ARENA room gets none: it is a scene (`arena_instance.gd`) that builds its
## own `ArenaFloor`. The first cut of this law built a slab for every room, and
## a pixel round caught the coliseum's 240 m plate lying invisibly 2 m over the
## spawn village -- a floor over a place nobody is in.
func _build_room_floor(instance_id: String, zone_data) -> void:
	if not _room_is_dungeon(zone_data):
		return
	# A DUNGEON MUST AUTHOR ITS DEPTH. The slab used to follow a per-room storey,
	# so it could never land on the base ground; a record that forgets
	# `instance_room_depth` would now lay the hall over the village meadow. Name
	# it instead of drawing a floor over a place nobody is in.
	if _room_depth_of(zone_data) <= 0.0:
		GameLog.warn("ZoneManager: dungeon room %s authors no instance_room_depth, so it gets no floor" % instance_id)
		return
	var radius := _radius_of(zone_data)
	var seat := _room_seat(zone_data)
	if radius <= 0.0 or str(seat.get("refusal", "")) != "":
		GameLog.warn("ZoneManager: room %s gets no floor: %s" % [instance_id,
			("radius %.1f" % radius) if radius <= 0.0 else str(seat.get("refusal", ""))])
		return
	var point: Vector3 = seat.get("position", Vector3.ZERO)
	var ink: Color = _room_ink(zone_data)
	var span: float = minf(radius, ROOM_HALL_M)
	var line_key := _room_line_key(point, span, ink)
	var line: Dictionary = _room_lines.get(line_key, {})
	if line.is_empty():
		var made := _make_room_slab(instance_id, point, span, ink)
		if made == null:
			return
		line = {
			"slab": made,
			"shell": _build_room_shell(instance_id, point, span, ink),
			"rooms": {},
		}
		_room_lines[line_key] = line
	var rooms: Dictionary = line.get("rooms", {})
	rooms[instance_id] = true
	_room_floors[instance_id] = line["slab"]
	_room_shells[instance_id] = line["shell"]


## Build the slab every room on this floor line stands on. Kept apart from the
## line bookkeeping so a shared line is built ONCE.
func _make_room_slab(instance_id: String, point: Vector3, span: float, ink: Color) -> StaticBody3D:
	var tree := get_tree()
	if tree == null:
		return null
	var host: Node = tree.current_scene if tree.current_scene != null else tree.root
	if host == null:
		return null
	var slab := StaticBody3D.new()
	slab.name = "RoomFloor_%s" % instance_id
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0 * span, 1.0, 2.0 * span)
	col.shape = box
	# The floor line is the TOP face, so the slab hangs under it.
	col.position = Vector3(0.0, -0.5, 0.0)
	slab.add_child(col)
	# A collision plate draws nothing, so the room also gets a floor SURFACE on
	# the very same line: a frame of a seated body must show the ground it stands
	# on, not empty space under it.
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "RoomFloorMesh"
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0 * span, 2.0 * span)
	floor_mesh.mesh = plane
	floor_mesh.material_override = _room_material(ink.darkened(0.25))
	floor_mesh.position = Vector3(0.0, 0.01, 0.0)
	slab.add_child(floor_mesh)
	host.add_child(slab)
	slab.global_position = point
	return slab


## The key of a room FLOOR LINE: the point to the centimetre, the hall span and
## the room ink. Two live rooms of one dungeon answer one key, so they share one
## slab and one shell instead of stacking two collision plates and z-fighting
## walls on the same line.
func _room_line_key(point: Vector3, span: float, ink: Color) -> String:
	return "%d:%d:%d|%.2f|%s" % [roundi(point.x * 100.0), roundi(point.y * 100.0),
		roundi(point.z * 100.0), span, ink.to_html(false)]


## Free a room's line only when the LAST room standing on it leaves. A room that
## leaves a shared line must not take the floor of the room still standing there.
func _free_room_line(instance_id: String, slab, shell) -> void:
	if slab == null and shell == null:
		return
	for key in _room_lines.keys():
		var line: Dictionary = _room_lines[key]
		if line.get("slab", null) != slab or line.get("shell", null) != shell:
			continue
		var rooms: Dictionary = line.get("rooms", {})
		rooms.erase(instance_id)
		if not rooms.is_empty():
			return
		if slab != null and is_instance_valid(slab):
			slab.queue_free()
		if shell != null and is_instance_valid(shell):
			shell.queue_free()
		_room_lines.erase(key)
		return


## Is this room a DUNGEON room -- a zone with no scene of its own? The answer
## is the record's own horde id: a dungeon declares one, an arena never does
## (ELIMINATION's mode value is 0, the schema default, so instance_mode cannot
## separate them). ONE read of that discriminator, shared by the floor and the
## shell, so a future room kind cannot get half of the geometry.
func _room_is_dungeon(zone_data) -> bool:
	return zone_data != null and ("horde_config_id" in zone_data) \
		and str(zone_data.horde_config_id) != ""


## A ROOM MUST READ AS A ROOM. The floor alone left a seated body standing on a
## bare plate in open space (measured in a pixel round: the frame showed the
## plate, the sky and nothing else). Four walls stand on the slab's own edge so
## a body cannot walk off it, and one lid closes the top. Cheap on purpose: six
## boxes, built once, no per-frame work.
##
## SIZE: the SMALLER of the room's authored `zone_radius` (200 m for Gloamwood
## Depths, 160 m for the Sunken Vault -- `bounds` is null in both records) and
## `ROOM_HALL_M`, because the zone radius is the ring the HORDE roams, not a
## hall: a shell that big wrapped the spawn village in a dark box. The HEIGHT is
## not authored anywhere in a zone record, so the lid is one constant here.
##
## INK: the room's own `ambient_light_color` (green for the depths, blue for the
## vault), lifted so the walls read in a room that has no sun. No second
## palette: the tint is the record's and nothing else.
func _build_room_shell(instance_id: String, point: Vector3, hall: float, ink: Color) -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	var host: Node = tree.current_scene if tree.current_scene != null else tree.root
	if host == null:
		return null
	var shell := Node3D.new()
	shell.name = "RoomShell_%s" % instance_id
	host.add_child(shell)
	shell.global_position = point
	var mat := _room_material(ink)
	var t: float = ROOM_WALL_M
	var reach: float = hall + t * 0.5
	var span: float = 2.0 * hall + 2.0 * t
	var sides := [
		["Wall_North", Vector3(0.0, ROOM_CEILING_M * 0.5, -reach), Vector3(span, ROOM_CEILING_M, t)],
		["Wall_South", Vector3(0.0, ROOM_CEILING_M * 0.5, reach), Vector3(span, ROOM_CEILING_M, t)],
		["Wall_East", Vector3(reach, ROOM_CEILING_M * 0.5, 0.0), Vector3(t, ROOM_CEILING_M, span)],
		["Wall_West", Vector3(-reach, ROOM_CEILING_M * 0.5, 0.0), Vector3(t, ROOM_CEILING_M, span)],
	]
	for side in sides:
		var wall := StaticBody3D.new()
		wall.name = str(side[0])
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = side[2]
		shape.shape = box
		wall.add_child(shape)
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = side[2]
		mesh.mesh = box_mesh
		mesh.material_override = mat
		wall.add_child(mesh)
		shell.add_child(wall)
		wall.position = side[1]
	# The lid is drawn only: a body that cannot walk off the slab cannot reach it.
	var lid := MeshInstance3D.new()
	lid.name = "Ceiling"
	var lid_mesh := BoxMesh.new()
	lid_mesh.size = Vector3(span, t, span)
	lid.mesh = lid_mesh
	lid.material_override = mat
	lid.position = Vector3(0.0, ROOM_CEILING_M + t * 0.5, 0.0)
	shell.add_child(lid)
	return shell


## The one material a room's geometry wears: the room record's ambient tint,
## kept rough so it reads as stone and never as a light.
func _room_material(ink: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ink
	mat.roughness = 1.0
	return mat


## The room's ink, from its own record. A record without one gets the neutral
## grey the contract's ambient default states.
func _room_ink(zone_data) -> Color:
	if zone_data != null and "ambient_light_color" in zone_data:
		return (zone_data.ambient_light_color as Color).lightened(0.35)
	return Color(0.5, 0.5, 0.5)


## Destroy an instance
func destroy_instance(instance_id: String) -> bool:
	if not _instances.has(instance_id):
		return false

	var instance_data = _instances[instance_id]

	# Release the BODIES before the bookkeeping disappears. The record's lists
	# are a cache; `_entity_zones` is the truth, and a member left pointing at a
	# dead room made the NEXT room's spawn raise on the missing
	# `_players_in_zone[instance_id]` key (measured: "Invalid access to property
	# or key 'instance_0'" in entity_exit_zone).
	_release_instance_members(instance_id, instance_data)

	var instance_zone = _zones.get(instance_id)
	if instance_zone:
		instance_data.players.clear()
		instance_data.enemies.clear()

	_instances.erase(instance_id)
	_zones.erase(instance_id)
	_players_in_zone.erase(instance_id)
	_enemies_in_zone.erase(instance_id)
	# A room's slab and shell can be SHARED with another live room of the same
	# dungeon (one floor line, one set of geometry), so the geometry is freed by
	# the line, not by this room: the last room to leave it frees it.
	var slab = _room_floors.get(instance_id)
	var shell = _room_shells.get(instance_id)
	_room_floors.erase(instance_id)
	_room_shells.erase(instance_id)
	_free_room_line(instance_id, slab, shell)
	_persist_instances()

	instance_destroyed.emit(instance_id)
	GameLog.info("ZoneManager: Destroyed instance %s" % instance_id)
	return true

## Release every body tracked as standing in this room.
##
## A release, NOT a transition: nothing is spawned, nobody is teleported and no
## zone is entered -- the body simply stops being tracked as standing anywhere,
## which is what "the room is gone" means. Idempotent by construction, since
## `entity_exit_zone` answers false for a body with no tracked zone.
func _release_instance_members(instance_id: String, data: Dictionary) -> void:
	var members: Array = []
	for bucket in ["players", "enemies"]:
		for e in data.get(bucket, []):
			if e != null and is_instance_valid(e) and not members.has(e):
				members.append(e)
	# The lists can lag the truth (a body seated in the room but not recorded in
	# a bucket), so the mapping is swept too.
	for entity_id in _entity_zones.keys():
		if str(_entity_zones.get(entity_id, "")) != instance_id:
			continue
		var body = EntityService.get_entity(entity_id) if EntityService != null else null
		if body != null and is_instance_valid(body) and not members.has(body):
			members.append(body)
	for body in members:
		entity_exit_zone(body)


## Get instance data
func get_instance(instance_id: String) -> Dictionary:
	return _instances.get(instance_id, {})

## Is this room finished? ONE door for "the boss is dead and the room is done".
## A destroyed room has no record, so it answers false -- the clear lives with
## the room, not in a lockout table (a rerun is a deliberate new room).
func is_instance_cleared(instance_id: String) -> bool:
	var data: Dictionary = _instances.get(instance_id, {})
	return bool(data.get("cleared", false))

## ONE ANSWER TO "WHAT IS THIS ID?" -------------------------------------------
## A room id and a zone id are both strings, and `get_zone()` answers null for
## either kind of mistake: the horde asked `get_zone("instance_1")`, got null,
## and spawned a second boss at the world origin beside the room's own. That
## call site was fixed, but the next service to resolve an id it did not create
## would make the same mistake -- so the answer lives here, once.
##
## Answers a dictionary:
##   kind        "zone" | "room" | "" (nothing resolved)
##   zone        the base/zonal ZoneData (a room answers its BASE zone)
##   base_zone_id the zone id the answer is about
##   seat        Vector3 -- the room's shelf-derived floor, or the zone's
##               authored bind point (falling back to its centre)
##   slot        int -- a room's lateral slot among the live rooms of its base
##               zone (0 for a zone, and for the first room on a line)
##   boss_seat   Vector3 -- where a room's boss stands: `seat` moved to `slot`
##   radius      float -- the zone's authored radius, 0.0 when it has none
##   refusal     a named reason when the id resolves to nothing honest
func resolve_zone_or_room(id: String) -> Dictionary:
	var answer := {
		"kind": "",
		"zone": null,
		"base_zone_id": "",
		"seat": Vector3.ZERO,
		"slot": 0,
		"boss_seat": Vector3.ZERO,
		"radius": 0.0,
		"refusal": "",
	}
	if id == "":
		answer["refusal"] = "no id to resolve"
		return answer
	var room: Dictionary = _instances.get(id, {})
	if not room.is_empty():
		answer["kind"] = "room"
		var base_id := str(room.get("base_zone_id", ""))
		answer["base_zone_id"] = base_id
		if base_id == "":
			answer["refusal"] = "room '%s' names no base zone, so it has no floor or radius" % id
			return answer
		var base_zone = get_zone(base_id)
		if base_zone == null:
			answer["refusal"] = "room '%s' names base zone '%s', which is not authored" % [id, base_id]
			return answer
		answer["zone"] = base_zone
		# THE ROOM'S OWN RECORD IS THE GEOMETRY SOURCE: `_build_room_floor` lays
		# the slab from the room's `zone_data` duplicate, so the seat and radius
		# answered here must come from that same record, not the base's copy.
		var room_zone = room.get("zone_data", base_zone)
		answer["radius"] = _radius_of(room_zone)
		var seat := _room_seat(room_zone)
		if str(seat.get("refusal", "")) != "":
			answer["refusal"] = "room '%s' has no honest seat: %s" % [id, str(seat["refusal"])]
			return answer
		answer["seat"] = seat.get("position", Vector3.ZERO)
		var slot: int = int(room.get("room_slot", 0))
		answer["slot"] = slot
		answer["boss_seat"] = room_slot_point(answer["seat"], slot)
		return answer
	var zone = get_zone(id)
	if zone == null:
		answer["refusal"] = "'%s' is neither a zone nor a room" % id
		return answer
	answer["kind"] = "zone"
	answer["zone"] = zone
	answer["base_zone_id"] = id
	answer["radius"] = _radius_of(zone)
	answer["seat"] = _zone_seat_of(zone)
	answer["boss_seat"] = answer["seat"]
	return answer


## Is this id a live room? The question `get_zone()` cannot answer.
func is_room_id(id: String) -> bool:
	return not _instances.get(id, {}).is_empty()


## Does this BODY stand in a live room? ONE read of "the body is in a room"
## for the laws that must not treat a room as a world region: the seamless
## entry check, the zone re-assert, the seamless transition door and the
## world render (the room is its own space) all ask here.
func is_body_in_room(entity) -> bool:
	if entity == null or not is_instance_valid(entity) or not ("entity_id" in entity):
		return false
	var zone_id: String = str(_entity_zones.get(entity.entity_id, ""))
	return zone_id != "" and is_room_id(zone_id)


## Is this zone id a ROOM frame (an instanced zone, planar by contract)? The
## one question the spawn door and the seat door both ask, so neither keeps its
## own copy of "what an instanced zone means".
func is_room_zone(zone_id: String) -> bool:
	var zone = _zones.get(zone_id)
	if zone == null or not ("is_instanced" in zone):
		return false
	return bool(zone.is_instanced)


## The ZONE a character boots into for `id`: a ROOM answers the base zone it was
## opened from, a zone answers itself, and anything else answers "" -- the
## caller names that refusal. A character saved inside a dungeon used to carry
## `instance_1` as its home zone, which `get_zone()` simply could not answer.
func boot_zone_id(id: String) -> String:
	var answer: Dictionary = resolve_zone_or_room(id)
	var kind := str(answer.get("kind", ""))
	if kind == "room":
		return str(answer.get("base_zone_id", ""))
	if kind == "zone":
		return id
	return ""


## A room's floor is DERIVED from its base zone's shelf by SpawnService -- the
## one law that already places an instance boss -- and then dropped into the
## ROOM's own space by the depth the record authors. A room with nothing to
## derive from refuses rather than handing back the world origin.
##
## The drop is the RECORD's, not a count: `instance_room_depth` is authored per
## zone, so the same dungeon answers the same floor line on every visit. A
## record that authors no depth (an ARENA, whose scene owns its floor) keeps the
## seat it derived: zero means "no room space of its own", not an error.
func _room_seat(base_zone) -> Dictionary:
	var ss = get_node_or_null("/root/SpawnService")
	if ss == null or not ss.has_method("instance_boss_position"):
		return {"position": Vector3.ZERO, "refusal": "no SpawnService to derive a room seat"}
	var placed: Dictionary = ss.instance_boss_position(base_zone)
	if str(placed.get("refusal", "")) != "":
		return {"position": Vector3.ZERO, "refusal": str(placed["refusal"])}
	var point: Vector3 = placed.get("position", Vector3.ZERO)
	return {"position": room_space_point(point, _room_depth_of(base_zone)), "refusal": ""}


## How deep this zone's room stands under the seat it derives: the record's own
## authored number. ONE read, clamped, so a negative or absent value can never
## lift a room above its ground.
func _room_depth_of(zone) -> float:
	if zone != null and "instance_room_depth" in zone:
		return maxf(float(zone.instance_room_depth), 0.0)
	return 0.0


## THE ROOM'S OWN SPACE: the point a room derives in its base zone, dropped by
## the depth that zone's record authors. The x/z stay the dungeon's, so a room is
## still found where the map says it is; the y is the room's own floor line,
## where no terrain is drawn. A depth of zero keeps the derived point unchanged.
func room_space_point(zone_point: Vector3, depth_m: float = 0.0) -> Vector3:
	return Vector3(zone_point.x, zone_point.y - depth_m, zone_point.z)


## The lateral point a live room's boss stands on: slot 0 is the room seat, and
## each further slot steps 5 m around it (60 degrees apart, a wider ring past
## six). The height is never touched -- the record owns the floor line, so two
## rooms on one line keep the same y and never stack their bosses. A stored slot
## past the safe rings WRAPS into the last one, so no room can answer a point
## past the slab (the door refuses the room instead of minting such a slot).
func room_slot_point(seat: Vector3, slot: int) -> Vector3:
	if slot <= 0:
		return seat
	var rings: int = int(floor(ROOM_SLOT_MAX_M / ROOM_SLOT_STEP_M))
	if rings <= 0:
		return seat
	var index: int = mini(slot - 1, ROOM_SLOT_RING * rings - 1)
	var ring: int = int(index / ROOM_SLOT_RING)
	var step: int = index % ROOM_SLOT_RING
	var angle: float = TAU * float(step) / float(ROOM_SLOT_RING)
	var reach: float = minf(ROOM_SLOT_STEP_M * float(ring + 1), ROOM_SLOT_MAX_M)
	return seat + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)


## How many live rooms of one dungeon can stand a boss ON the floor: the safe
## rings times the slots on each. A new room past this is refused by name.
func max_room_slots() -> int:
	var rings: int = int(floor(ROOM_SLOT_MAX_M / ROOM_SLOT_STEP_M))
	return maxi(ROOM_SLOT_RING * rings, 1)


## The first free lateral slot among the live rooms of one base zone. A room
## keeps its slot for life, so a boss never moves under a body already fighting
## it; a destroyed room's slot is free for the next visit.
func _next_room_slot(base_zone_id: String) -> int:
	var used: Dictionary = {}
	for id in _instances.keys():
		var other: Dictionary = _instances[id]
		if str(other.get("base_zone_id", "")) != base_zone_id:
			continue
		used[int(other.get("room_slot", 0))] = true
	var slot: int = 0
	while used.has(slot):
		slot += 1
	if slot >= max_room_slots():
		return -1
	return slot


## Do these two bodies share a space? A body tracked in a ROOM shares that room
## and nothing else: two live rooms of one dungeon stand on one floor line, so
## distance cannot answer it. An UNTRACKED body is not a place claim (a
## scripted stub, a body not yet registered), so it shares the space it stands
## in; a body tracked in an open zone does not share a room.
func same_space(a, b) -> bool:
	var za: String = _tracked_zone_of(a)
	var zb: String = _tracked_zone_of(b)
	var ra: String = za if is_room_id(za) else ""
	var rb: String = zb if is_room_id(zb) else ""
	if ra != "" and rb != "":
		return ra == rb
	if ra != "" and zb != "":
		return false
	if rb != "" and za != "":
		return false
	return true


## Why a blow from `attacker` may not land on `defender`, or "" when it may.
## THE ROOM IS THE WHOLE OF THE FIGHT: a hit may not cross a room's door in
## either direction, and a body in the open world is not part of a room's
## fight. A null or untracked source is not a place claim, so it never answers
## here (a trap, an environment hazard, a scripted killer).
func damage_refusal(attacker, defender) -> String:
	if attacker == null or defender == null:
		return ""
	if not is_instance_valid(attacker) or not is_instance_valid(defender):
		return ""
	if same_space(attacker, defender):
		return ""
	# A NAME, not a sentence: the one caller only asks whether a refusal exists.
	return "cross_room"


## The zone a body is tracked in, or "" when it is tracked by nobody.
func _tracked_zone_of(body) -> String:
	if body == null or not is_instance_valid(body) or not ("entity_id" in body):
		return ""
	return str(_entity_zones.get(str(body.entity_id), ""))


## A zone's authored bind point is where a body stands in it; its centre is the
## fallback. Neither is invented here.
func _zone_seat_of(zone) -> Vector3:
	if zone != null:
		if "bind_point" in zone:
			var bind: Variant = zone.get("bind_point")
			if bind is Vector3 and not (bind as Vector3).is_zero_approx():
				return bind
		if "zone_center" in zone:
			return zone.get("zone_center")
		elif "center" in zone:
			return zone.get("center")
	return Vector3.ZERO


func _radius_of(zone) -> float:
	if zone != null:
		if "zone_radius" in zone:
			return float(zone.zone_radius)
		elif "radius" in zone:
			return float(zone.radius)
	return 0.0


## The owner's live instance of a base zone, or "". One room per owner per
## zone: two simultaneous rooms of the same dungeon each carry a boss, and each
## boss death pays -- which is how a re-created room paid the same reward twice.
func find_instance(base_zone_id: String, owner_id: String = "") -> String:
	for instance_id in _instances:
		var data: Dictionary = _instances[instance_id]
		if str(data.get("base_zone_id", "")) == base_zone_id \
				and str(data.get("owner_id", "")) == owner_id:
			return str(instance_id)
	return ""

## Why this owner may not mint another room of this zone, or "" when it may.
## Mirrors `SpawnService.world_boss_schedule_refusal`: one law, named verdict.
func instance_refusal(base_zone_id: String, owner_id: String = "") -> String:
	if owner_id == "":
		return ""
	var live := find_instance(base_zone_id, owner_id)
	if live == "":
		return ""
	var data: Dictionary = _instances.get(live, {})
	var state := "cleared" if bool(data.get("cleared", false)) else "live"
	return "owner '%s' already holds %s instance '%s' of '%s'; destroy it before minting another" % [
		owner_id, state, live, base_zone_id]

## Mark a room cleared EXACTLY ONCE. The instance boss's own death calls this
## (SpawnService binds it to the boss's `died`), so the record cannot claim a
## clear that did not happen. A second call is a no-op returning false: the
## first hand and moment stay on record.
func mark_instance_cleared(instance_id: String, cleared_by: String = "") -> bool:
	if not _instances.has(instance_id):
		return false
	var data: Dictionary = _instances[instance_id]
	if bool(data.get("cleared", false)):
		return false
	data["cleared"] = true
	data["cleared_by"] = cleared_by
	data["cleared_at"] = Time.get_ticks_msec()
	_persist_instances()
	instance_cleared.emit(instance_id, data)
	GameLog.info("ZoneManager: Instance %s cleared%s" % [instance_id,
		"" if cleared_by == "" else " by %s" % cleared_by])
	return true

## Add entity to instance. Capacity gate (S9): instance_capacity 0 =
## unlimited; otherwise the join is refused when full. One chokepoint
## so every caller (InstanceService lobby joins, direct party joins)
## gets the same enforcement.
func add_to_instance(entity, instance_id: String) -> bool:
	if not _instances.has(instance_id):
		return false

	var instance_data = _instances[instance_id]
	var max_capacity: int = 0
	var zdata = instance_data.get("zone_data")
	if zdata != null and "instance_capacity" in zdata:
		max_capacity = int(zdata.instance_capacity)
	if max_capacity > 0 and instance_data.get("players", []).size() >= max_capacity:
		GameLog.debug("ZoneManager: Instance %s is full (%d/%d)" % \
			[instance_id, instance_data.get("players", []).size(), max_capacity])
		return false

	# Enter FIRST: entity_enter_zone can refuse (the zone's own entry law, a
	# level gate), and a body appended before that refusal would sit on the
	# room's roster for the rest of the room's life without ever being in it.
	if not entity_enter_zone(entity, instance_data.zone_data):
		return false
	instance_data.players.append(entity)
	return true


## Seat a body INSIDE a room: join its roster, put it on the room floor and
## declare the room frame. The join ALONE is bookkeeping -- the Rooms board's
## join leaves a hero where it stands -- so a declaration made there would be
## a claim about a place the body is not in. Measured live: a hero that only
## joined stood on +Y while still over the globe and fell out of the world.
## The door that MOVES the body is the door that knows the frame.
##
## A zero `point` means "the room's own seat": the door resolves it, so a room
## with no honest floor refuses BY NAME instead of declaring a frame over a
## place it cannot name.
func seat_in_instance(entity, instance_id: String, point: Vector3 = Vector3.ZERO) -> bool:
	# A body the roster cannot name is refused here, not by an engine error in
	# `_entity_zones.get(entity.entity_id)`: a plain Node3D handed to this door
	# used to raise "Invalid access to property 'entity_id'" and answer false.
	if entity == null or not is_instance_valid(entity) or not ("entity_id" in entity):
		GameLog.debug("ZoneManager: no body to seat in '%s'" % instance_id)
		return false
	if not is_room_id(instance_id):
		GameLog.debug("ZoneManager: '%s' is not a live room to seat a body in" % instance_id)
		return false
	var place: Vector3 = point
	if place.is_zero_approx():
		var room: Dictionary = resolve_zone_or_room(instance_id)
		if str(room.get("refusal", "")) != "":
			GameLog.warn("ZoneManager: cannot seat '%s' in '%s': %s" % [
				str(entity.entity_id), instance_id, str(room["refusal"])])
			return false
		place = room.get("seat", Vector3.ZERO)
	# A body already standing in this room is moved, not joined twice: the
	# join door calls this after it booked the roster, and a second append
	# would burn a second seat against capacity.
	var own: String = str(_entity_zones.get(entity.entity_id, ""))
	if own != instance_id:
		if not add_to_instance(entity, instance_id):
			return false
		# ONE body, ONE room. A hop from room A to room B used to leave the
		# body on A's roster too, so one body burned a seat in both rooms
		# (measured: 1 + 1 = 2 against a 5-seat cap). The join happens FIRST so
		# a refusal cannot strip the body of the seat it already holds.
		if is_room_id(own):
			var previous: Dictionary = _instances.get(own, {})
			var rows: Array = previous.get("players", [])
			rows.erase(entity)
			previous["players"] = rows
	if entity is Node3D:
		(entity as Node3D).global_position = place
	declare_room_frame(entity)
	# The id is what tells the grant this is a DUNGEON: a bout body carries no
	# entry shield, because an arena is PvP with its own start countdown.
	grant_room_entry_shield(entity, instance_id)
	return true


## A ROOM'S BOSS STANDS ON THE LANDING POINT -- its own seat -- so a body the
## seat door moves in is hit before it can read the room. Measured live: a
## level-10 hero pressed Join on Gloamwood Depths and died to The Clockwork
## Saint in ONE 395-damage hit, about a second after the join.
##
## The door therefore grants the game's OWN shield (`DeathFeatures.
## grant_invincibility`, the law a respawn already uses), never a lowered boss
## and never a second immune flag. The boss still hits the moment the shield
## ends -- the frame lane measured a 5 s shield ending before a slow client had
## taken its picture, so the room's entry shield is 10 s (a respawn's is 5).
const ROOM_ENTRY_GRACE_S: float = 10.0

## The entry shield, public because TWO doors grant it in order: the dungeon
## front door (`InstanceService.join_dungeon`) BEFORE it books the caller, and
## the seat door after it moves it. The gap between them is real: a booked body
## that still stands on the meadow is already on the room's roster, and the
## room's boss reads that roster -- measured live, a 984-damage hit landed on a
## hero that had not been moved yet.
##
## A BOUT GETS NONE. An arena is PvP with its own start countdown, so an entry
## shield there would swallow the first ten seconds of a duel -- the seat door
## serves both kinds of room, so the grant asks the room's OWN record which one
## it is (the horde discriminator, the same read the floor and the shell use).
func grant_room_entry_shield(entity, zone_or_room: String = "") -> void:
	if zone_or_room != "":
		var resolved: Dictionary = resolve_zone_or_room(zone_or_room)
		if not _room_is_dungeon(resolved.get("zone")):
			return
	var df = get_node_or_null("/root/DeathFeatures")
	if df == null or not df.has_method("grant_invincibility"):
		return
	var id: String = str(entity.get("entity_id"))
	if id == "":
		return
	df.grant_invincibility(id, ROOM_ENTRY_GRACE_S, ROOM_ENTRY_REASON)


## Take the ROOM's shield back, and only the room's: a respawn or safe-zone
## shield that outlives the visit keeps its own reason and its own rule. Silent
## when DeathFeatures cannot name the reason it holds (an older service).
func revoke_room_entry_shield(entity) -> void:
	if entity == null or not is_instance_valid(entity) or not ("entity_id" in entity):
		return
	var df = get_node_or_null("/root/DeathFeatures")
	if df == null or not df.has_method("invincibility_reason") \
			or not df.has_method("remove_invincibility"):
		return
	var id: String = str(entity.entity_id)
	if id == "" or str(df.invincibility_reason(id)) != ROOM_ENTRY_REASON:
		return
	df.remove_invincibility(id, "left_room")


## The room frame, declared ONCE on the body. A dungeon has no room NODE: a
## seated hero keeps rendering as a child of the globe scene (the
## floating-origin anchor), so nothing above it says "room" and
## `SeatLaw.planet_owner` hands it the globe's radial. Measured: the hero stood
## 90 deg off the room floor. Two doors call this -- SpawnService for a body
## spawned INTO a room, `seat_in_instance` for a body that WALKS in -- so the
## spawned and the seated cases can never disagree.
func declare_room_frame(entity) -> void:
	if entity == null or not is_instance_valid(entity):
		return
	if "planar_seat" in entity:
		entity.planar_seat = true

## Get nearby zones using spatial proximity (SpatialFragmenter primary, Euclidean fallback)
func get_nearby_zones(from_zone_id: String, max_distance: float = -1.0) -> Array:
	var results: Array = []
	var from_zone = _zones.get(from_zone_id)
	if from_zone == null:
		return results

	# Primary: Use SpatialFragmenter to find spatially adjacent zones
	if _spatial_fragmenter != null:
		var from_addr: int = get_zone_spatial_address(from_zone_id)
		if from_addr != 0:
			var from_depth: int = _spatial_fragmenter.get_depth(from_addr)
			# Use the zone's computed depth as the search threshold
			# Subdivide one level deeper to find immediate neighbors
			var search_depth: int = mini(from_depth + 2, _spatial_fragmenter.MAX_DEPTH)

			# Get bounding box of the from_zone's spatial address
			var from_bbox: Dictionary = _spatial_fragmenter.get_bounding_box(from_addr)

			for zone_id in _zones:
				var zone = _zones[zone_id]
				if zone_id == from_zone_id or zone.is_instanced:
					continue

				var zone_addr: int = get_zone_spatial_address(zone_id)
				if zone_addr == 0:
					continue

				# Check if zones share a common ancestor at search_depth or lower
				var ancestor: int = _spatial_fragmenter.find_common_ancestor([from_addr, zone_addr])
				if ancestor != 0:
					var ancestor_depth: int = _spatial_fragmenter.get_depth(ancestor)
					if ancestor_depth <= search_depth:
						results.append(zone)
						continue

				# Also check bounding box overlap for zones at similar depth
				var zone_bbox: Dictionary = _spatial_fragmenter.get_bounding_box(zone_addr)
				if _bboxes_overlap(from_bbox, zone_bbox):
					results.append(zone)
					continue

	# Fallback: Euclidean distance (only if SpatialFragmenter unavailable or no results)
	if results.is_empty() or _spatial_fragmenter == null:
		var fallback_distance: float = max_distance
		if fallback_distance < 0.0:
			fallback_distance = from_zone.zone_radius + 500.0  # Derived default

		for zone_id in _zones:
			var zone = _zones[zone_id]
			if zone_id == from_zone_id or zone.is_instanced:
				continue

			# Avoid duplicates from spatial search
			if results.has(zone):
				continue

			var distance: float = from_zone.zone_center.distance_to(zone.zone_center)
			if distance <= fallback_distance:
				results.append(zone)

	return results


## Helper: Check if two bounding boxes overlap
func _bboxes_overlap(bbox1: Dictionary, bbox2: Dictionary) -> bool:
	if bbox1.is_empty() or bbox2.is_empty():
		return false
	return (bbox1.min_x <= bbox2.max_x and bbox1.max_x >= bbox2.min_x and
		bbox1.min_y <= bbox2.max_y and bbox1.max_y >= bbox2.min_y and
		bbox1.min_z <= bbox2.max_z and bbox1.max_z >= bbox2.min_z)

## Get zones by PvP mode
func get_zones_by_pvp_mode(pvp_mode) -> Array:
	var results: Array = []
	for zone in _zones.values():
		if zone.pvp_mode == pvp_mode:
			results.append(zone)
	return results

## Get zones for level range
func get_zones_for_level(level: int) -> Array:
	var results: Array = []
	for zone in _zones.values():
		if zone.is_instanced:
			continue
		if level >= zone.level_requirement and (zone.max_level <= 0 or level <= zone.max_level):
			results.append(zone)
	return results

# --- Seamless World Support ---

## Enable/disable seamless transitions
func set_seamless_enabled(enabled: bool) -> void:
	_seamless_enabled = enabled
	GameLog.info("ZoneManager: Seamless transitions %s" % ("enabled" if enabled else "disabled"))

## Register zones as neighbors (for seamless transitions)
func register_zone_neighbors(zone1_id: String, zone2_id: String) -> void:
	if not _zone_neighbors.has(zone1_id):
		_zone_neighbors[zone1_id] = []
	if not _zone_neighbors.has(zone2_id):
		_zone_neighbors[zone2_id] = []

	if not _zone_neighbors[zone1_id].has(zone2_id):
		_zone_neighbors[zone1_id].append(zone2_id)
	if not _zone_neighbors[zone2_id].has(zone1_id):
		_zone_neighbors[zone2_id].append(zone1_id)

	GameLog.debug("ZoneManager: Registered neighbors: %s <-> %s" % [zone1_id, zone2_id])

## Get neighboring zones
func get_neighboring_zones(zone_id: String) -> Array:
	var results: Array = []
	var neighbor_ids = _zone_neighbors.get(zone_id, [])
	for neighbor_id in neighbor_ids:
		var zone = _zones.get(neighbor_id)
		if zone:
			results.append(zone)
	return results

## Get all connected zones (BFS traversal for alerts)
func get_all_connected_zones(zone_id: String, max_depth: int = 100) -> Array:
	var visited: Dictionary = {}
	var results: Array = []
	var queue: Array = [zone_id]
	var depth: int = 0

	while not queue.is_empty() and depth < max_depth:
		var level_size := queue.size()
		for _i in range(level_size):
			var current_id: String = queue.pop_at(0)
			if visited.has(current_id):
				continue
			visited[current_id] = true

			var zone = _zones.get(current_id)
			if zone:
				results.append(zone)

			# Add neighbors to queue
			var neighbor_ids: Array = _zone_neighbors.get(current_id, [])
			for neighbor_id in neighbor_ids:
				if not visited.has(neighbor_id):
					queue.append(neighbor_id)
		depth += 1

	GameLog.debug("ZoneManager: Found %d connected zones from %s (depth: %d)" % [results.size(), zone_id, depth])
	return results

## Get all player IDs in connected zones (for global alerts)
func get_all_players_in_connected_zones(zone_id: String) -> Array[String]:
	var connected_zones := get_all_connected_zones(zone_id)
	var player_ids: Array[String] = []

	for zone in connected_zones:
		var players: Array = _players_in_zone.get(zone.id, [])
		for player in players:
			if "entity_id" in player:
				player_ids.append(player.entity_id)

	return player_ids

## Check if seamless transition should occur. `sweep` is the claimant cache
## process_seamless_transitions threads through one pass (see below); a
## direct caller leaves it null and gets a fresh claimant list.
func check_seamless_transition(entity, sweep = null) -> ZoneData:
	if not _seamless_enabled:
		return null

	var current_zone_id = _entity_zones.get(entity.entity_id, "")
	if current_zone_id == "":
		return null

	var current_zone = _zones.get(current_zone_id)
	if current_zone == null:
		return null

	# A ROOM IS NOT A WORLD REGION. A body tracked in a dungeon stands in the
	# room's own space, which no zone disc covers, so the gap fallback adopted a
	# seated hero back into a world zone (measured: a hero at y -160 lost the
	# room frame and was re-homed to gull island in the settle frames). The room
	# has its own exit door; the seam law never moves a body out of one.
	if is_body_in_room(entity):
		return null

	# A body inside a bout/spectate room is in ROOM coordinates. No world
	# region decision applies to it, and the room's own position must never
	# become a world claim. It keeps the zone it walked in with; the return
	# to the globe re-checks it by position.
	if _in_room_scope(entity):
		return null

	# Overlap resolution (anti flip-flop storm): shipped zone regions
	# overlap heavily (concentric discs around the origin), so several
	# zones claim the same position and the losers used to re-claim the
	# entity every physics frame -- thousands of exit/enter transitions
	# and entry denials per run.
	#
	# Deterministic rule: the CURRENT zone holds its members while they
	# remain inside it (boot/portal assignments stick; level-gated inner
	# regions are entered explicitly, never auto-claimed). When the
	# entity exits the current zone, the strongest other claimant wins:
	# higher level_requirement first (dangerous inner regions override),
	# then smaller zone_radius (more specific region). When NO region holds
	# the body, the seat fallback in _resolve_gap_claim answers: nearest seat
	# within gap_claim_reach_m adopts it, and past that the body keeps its
	# last zone with a named reason. It is never dropped in silence.
	# Out-of-tree entities (scene teardown race) have no valid position:
	# treat them as fully outside so the tracker drops them.
	if entity is Node3D and not entity.is_inside_tree():
		return null
	var entity_pos: Vector3 = entity.global_position
	if _zone_holds(current_zone, entity_pos, entity):
		# A region holds the body again: any fallback decision is stale.
		_seam_gap_reports.erase(entity.entity_id)
		_seam_gap_log_keys.erase(entity.entity_id)
		return null

	var claimants: Array
	if sweep is Array:
		if sweep.is_empty():
			sweep.append(_seamless_claimants())
		claimants = sweep[0]
	else:
		claimants = _seamless_claimants()
	var best_zone: ZoneData = null
	for zone in claimants:
		if zone.id == current_zone_id:
			continue
		if not _zone_holds(zone, entity_pos, entity):
			continue
		if best_zone == null or _zone_claims_better(zone, best_zone):
			best_zone = zone
	if best_zone != null and not best_zone.can_enter(entity):
		# A containing zone that refuses is a GATE, not a gap: the body keeps
		# its current tracking and the gate names its own denial. Adopting a
		# different zone behind a gate is how flip-flop storms start.
		return null
	if best_zone != null:
		_seam_gap_reports.erase(entity.entity_id)
		_seam_gap_log_keys.erase(entity.entity_id)
		return best_zone
	# Nobody's region holds this body. Ask the seat fallback.
	var gap: Dictionary = _resolve_gap_claim(entity, entity_pos, claimants)
	# A body that already has a zone is not LOST; it is standing somewhere its
	# zone's disc does not cover, and the shipped discs are small next to a 20 km
	# globe. Adopting by nearest seat re-homed every gateway arrival (measured: a
	# hero teleported to zone_gull_island was adopted by zone_village_center
	# within 0.2 s, and the world loop caught the flip). The fallback therefore
	# speaks only when the candidate seat is NEARER than the zone the body is in
	# -- then "nearest" really is nearer, which is what a gap means.
	if gap["zone"] != null and current_zone != null:
		var center: Vector3 = _entity_planet_center(entity)
		var here: float = _seat_distance(current_zone, entity_pos, center,
			_body_shell_radius(entity_pos, center))
		if float(gap["distance"]) >= here:
			gap = {
				"zone": null,
				"kind": "keeps_own_zone",
				"distance": float(gap["distance"]),
				"refusal": "no zone region holds %s: nearest other seat '%s' is %.1f m away and the body's own zone '%s' is %.1f m away, so the body keeps its zone" % [
					str(entity_pos), str(gap["zone"].id), float(gap["distance"]), str(current_zone_id), here],
			}
	_record_seam_gap(entity, gap["zone"], float(gap["distance"]), str(gap["refusal"]), str(gap.get("kind", "")))
	var adopted: ZoneData = gap["zone"]
	if adopted == null or adopted.id == current_zone_id:
		return null
	return adopted

	# Spatial fragmenter-based transition detection
	# If SpatialFragmenter is available, check if the entity's position maps
	# to a spatial fragment that belongs to another zone (even if the neighbor
	# relationship was not yet registered)
	if _spatial_fragmenter != null:
		var current_addr: int = get_zone_spatial_address(current_zone_id)
		if current_addr != 0:
			var pos: Vector3 = entity.global_position
			var current_vertex: int = _spatial_fragmenter.get_vertex(current_addr)
			var current_depth: int = _spatial_fragmenter.get_depth(current_addr)
			# Use a deeper depth for the entity's position to detect movement
			# within the zone's spatial region
			var entity_depth: int = mini(current_depth + 4, _spatial_fragmenter.MAX_DEPTH)
			var entity_addr: int = _spatial_fragmenter.make_address(
				int(pos.x / SPATIAL_QUANTUM),
				int(pos.y / SPATIAL_QUANTUM),
				int(pos.z / SPATIAL_QUANTUM),
				entity_depth,
				current_vertex
			)
			if entity_addr != current_addr:
				# Entity has moved to a different spatial fragment.
				# Check if any other zone's address is an ancestor of this address.
				for zone_id in _zones:
					if zone_id == current_zone_id:
						continue
					var zone_addr: int = get_zone_spatial_address(zone_id)
					if zone_addr != 0 and _spatial_fragmenter.is_ancestor(zone_addr, entity_addr):
						var zone = _zones.get(zone_id)
						if zone and _zone_holds(zone, pos, entity):
							return zone

	return null

## The shell a body stands on, for the GLOBE containment law (round 75).
##
## A globe body is a point on a shell: its |position| is the planet radius plus
## the terrain under it, so `ZoneData.contains_position` (a distance from the
## PLANET CENTRE) measures how HIGH a body stands, not where it stands. A zone
## disc on a globe is an ARC around its seat, and `contains_surface` needs the
## radius to turn an angle into ground metres.
##
## The body states its shell by WHERE IT STANDS, not by a field: a probe body
## carries a default `planet_radius` (100 m) and a test may position it with
## planar coordinates, so trusting the field would judge a flat 5,500 m point
## as if it stood on a 100 m planet (measured: it made `test_zone_seam`'s gap
## point "inside" Haven).
##
## A globe body sits ON the shell: its |position| is the world radius plus the
## terrain under it, so it lies within a band of it. `SHELL_BAND_MIN_M` covers
## the 100 m bench (relief ~60 m), and 5% covers a 20 km world's towers and
## sea troughs. A planar position sits at hundreds or thousands of metres from
## the origin, which is nowhere near a 20 km shell.
## 0 means "judge this position with the planar disc law": a room, a subworld
## camp and every probe with synthetic planar coordinates get it.
const SHELL_BAND_MIN_M: float = 200.0
const SHELL_BAND_FRACTION: float = 0.05


func _body_shell_radius(pos: Vector3, center: Vector3 = Vector3.ZERO) -> float:
	var radius: float = ZoneShell.world_radius()
	var band: float = maxf(SHELL_BAND_MIN_M, radius * SHELL_BAND_FRACTION)
	if absf((pos - center).length() - radius) <= band:
		return radius
	return 0.0


## The planet centre a body's frame declares. A planar room or bare fixture
## declares none (SeatLaw answers null) and keeps the origin frame, since its
## coordinates are metres on a flat plane, not a shell.
func _entity_planet_center(entity) -> Vector3:
	if not (entity is Node) or not is_instance_valid(entity):
		return Vector3.ZERO
	return SeatFrame.planet_center_of(entity as Node)


## Does `zone` hold this body? The ONE containment question every claim path
## asks, so the globe law cannot be right in one caller and stale in another.
##
## PUBLIC read for a caller outside the manager (the gateway landing warning in
## `WorldService`): it resolves the shell from the POSITION, so the caller never
## needs to know a radius and never carries a second copy of the band law. Its
## position is authored in the planet frame (the door's landing point), so the
## centre stays the origin there; a live body passes its own centre instead.
func holds_position(zone: ZoneData, pos: Vector3) -> bool:
	if zone == null:
		return false
	var shell: float = _body_shell_radius(pos)
	return zone.contains_surface(pos, shell)


## The world zone that HOLDS a point, or null when no zone does. The ONE read
## of "where is this point" for a travel verb that places a body without
## walking: it asks the same containment and claim order the seamless
## transition uses (level gate first, then the smaller region), and falls back
## to the nearest seat within the gap reach. Instanced rooms and subworld zones
## never claim a world point.
func zone_at_position(pos: Vector3, entity = null) -> ZoneData:
	if pos.is_zero_approx():
		return null
	var best: ZoneData = null
	for zone in _zones.values():
		if zone == null or zone.is_instanced or not _zone_is_planar(zone):
			continue
		if not _zone_holds(zone, pos, entity):
			continue
		if entity != null and not zone.can_enter(entity):
			continue
		if best == null or _zone_claims_better(zone, best):
			best = zone
	if best != null:
		return best
	var gap: Dictionary = _resolve_gap_claim(entity, pos, _seamless_claimants())
	var adopted = gap.get("zone", null)
	if adopted is ZoneData:
		return adopted as ZoneData
	return null


func _zone_holds(zone: ZoneData, pos: Vector3, entity) -> bool:
	if zone == null:
		return false
	var center: Vector3 = _entity_planet_center(entity)
	var shell: float = _body_shell_radius(pos, center)
	return zone.contains_surface(pos, shell, center)


## Distance from `pos` to a zone's seat, in ground metres on a globe and in
## world metres on a plane. A globe zone's seat is its `zone_seat_dir` (an
## arc); its `bind_point` lives in the planet frame's tangent plane and is not
## a world position after a rebase, so the old Euclidean distance measured the
## world origin instead of the seat (measured: every seat read ~981 m away at
## the capitol, so the hero was adopted by the Sun Pans).
func _seat_distance(zone: ZoneData, pos: Vector3, center: Vector3, shell: float) -> float:
	if zone != null and shell > 0.0 and zone.zone_seat_dir.length_squared() > 0.25:
		var rel: Vector3 = pos - center
		if rel.length_squared() > 0.000001:
			return rel.normalized().angle_to(zone.zone_seat_dir.normalized()) * shell
	return pos.distance_to(zone_seat(zone))


## The point a zone's fallback authority radiates from: its BIND POINT (the
## seat round 9 derived for every zone), else the mean of its spawn points,
## else its centre. One function, so a second derivation cannot appear.
func zone_seat(zone: ZoneData) -> Vector3:
	if zone == null:
		return Vector3.ZERO
	if not zone.bind_point.is_zero_approx():
		return zone.bind_point
	if not zone.spawn_points.is_empty():
		var sum := Vector3.ZERO
		for point in zone.spawn_points:
			sum += point
		return sum / float(zone.spawn_points.size())
	return zone.zone_center


## What the seam fallback decided for a body on the last pass:
## {zone, distance, within_reach, refusal, at, reach}. An empty Dictionary means
## a zone region holds the body and no fallback was needed. Tests and the map
## read THIS instead of re-deriving which zone a position belongs to.
func seam_gap_report(entity_id: String) -> Dictionary:
	var rec: Variant = _seam_gap_reports.get(entity_id, null)
	if rec is Dictionary:
		return (rec as Dictionary).duplicate(true)
	return {}


func _record_seam_gap(entity, zone, distance: float, refusal: String, kind: String = "") -> void:
	var at: Vector3 = entity.global_position if entity is Node3D else Vector3.ZERO
	var rec := {
		"zone": zone.id if zone != null else "",
		"distance": distance,
		"within_reach": refusal == "",
		"refusal": refusal,
		"at": at,
		"reach": gap_claim_reach_m,
	}
	_seam_gap_reports[entity.entity_id] = rec
	# This runs every seamless pass; log once per zone/refusal/10 m bucket.
	# The refusal TEXT embeds the live position and both distances, so keying on it
	# re-logged every frame a body moved: the bucket never changed, the text did
	# (289 MB of engine log in minutes). The key is the stable KIND, not the message.
	var key := "%s|%s|%d" % [str(rec["zone"]), kind, int(at.length() / 10.0)]
	if str(_seam_gap_log_keys.get(entity.entity_id, "")) == key:
		return
	_seam_gap_log_keys[entity.entity_id] = key
	if refusal == "":
		GameLog.info("ZoneManager: no zone region holds %s at %s; nearest seat '%s' is %.1f m away, adopting it" % [entity.display_name, str(at), str(rec["zone"]), distance])
	else:
		GameLog.warn("ZoneManager: %s" % refusal)


## The seat fallback: which zone may hold a body that no region contains?
## Returns {zone, distance, refusal}. A zone whose seat is nearest wins, but
## only inside gap_claim_reach_m and only if its own entry gate allows the
## body; otherwise the refusal names the distance and the reason.
func _resolve_gap_claim(entity, pos: Vector3, claimants: Array) -> Dictionary:
	var best: ZoneData = null
	var best_distance: float = INF
	var center: Vector3 = _entity_planet_center(entity)
	var shell: float = _body_shell_radius(pos, center)
	for zone in claimants:
		if zone == null or zone.is_instanced or not _zone_is_planar(zone):
			continue
		var dist: float = _seat_distance(zone, pos, center, shell)
		if dist < best_distance:
			best_distance = dist
			best = zone
	if best == null:
		return {"zone": null, "distance": INF, "kind": "no_planar_fallback",
			"refusal": "no zone region holds %s and no planar zone is registered to fall back to" % str(pos)}
	if best_distance > gap_claim_reach_m:
		return {"zone": null, "distance": best_distance, "kind": "beyond_reach",
			"refusal": "no zone region holds %s: nearest seat '%s' is %.1f m away, beyond the %.0f m fallback reach, so the body keeps its last zone" % [str(pos), best.id, best_distance, gap_claim_reach_m]}
	if entity != null and not best.can_enter(entity):
		return {"zone": null, "distance": best_distance, "kind": "seat_refuses_body",
			"refusal": "no zone region holds %s: nearest seat '%s' is %.1f m away and refuses this body, so it keeps its last zone" % [str(pos), best.id, best_distance]}
	return {"zone": best, "distance": best_distance, "kind": "adopted", "refusal": ""}

## The zones a seamless transition may claim into: planar and not
## instanced, in registry order (the order breaks claim ties).
func _seamless_claimants() -> Array:
	var out: Array = []
	for zone in _zones.values():
		if zone.is_instanced or not _zone_is_planar(zone):
			continue
		out.append(zone)
	return out

## Claim comparison: does zone a outrank zone b for overlap resolution?
func _zone_claims_better(a: ZoneData, b: ZoneData) -> bool:
	if a.level_requirement != b.level_requirement:
		return a.level_requirement > b.level_requirement
	return a.zone_radius < b.zone_radius

## Planar-only filter (S16 world scoping): a zone that names a
## non-main world holds coordinates in THAT world's own frame, not
## planar world coords. Planar detectors and transitions must never
## claim entities into such zones -- the underworld camp is entered
## through its globe scene, never by position matching. (World ids
## are unprefixed: "main" is the planar world; data/worlds/world_main.tres.)
func _zone_is_planar(zone: ZoneData) -> bool:
	if zone == null:
		return false
	var wid := str(zone.world_id)
	return wid.is_empty() or wid == "main"

## The render-scope authority, resolved once. A body inside a bout or
## spectate room renders under the ROOM's root, so its coordinates are room
## coordinates, not world ones.
var _scope_service: Node = null


func _room_scope_service() -> Node:
	if _scope_service != null and is_instance_valid(_scope_service):
		return _scope_service
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	_scope_service = (ml as SceneTree).root.get_node_or_null("ScopeService")
	return _scope_service


## Is this body inside a bout or spectate room? Zone discs are WORLD geometry;
## a room body stands in room geometry, so matching it against a disc invents a
## world zone it is not in. Measured (round 62): a fighter carried into the
## coliseum was claimed by zone_gull_island -- the 250 m disc that happened to
## contain the room -- and kept that claim after the return, so every
## zone-scoped read answered for the wrong zone. The zone a room body holds is
## the one it walked in with; the return puts it back there.
func _in_room_scope(entity) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	if not ("entity_id" in entity):
		return false
	var scope := _room_scope_service()
	if scope == null:
		return false
	var pid := str(entity.entity_id)
	if scope.has_method("is_in_bout_scope") and bool(scope.is_in_bout_scope(pid)):
		return true
	if scope.has_method("is_spectating") and bool(scope.is_spectating(pid)):
		return true
	return false


## Is this body visiting another globe (the moon, the Deep Root)? Its
## coordinates are then THAT world's radial frame, so the main world's
## planar zone discs must not claim it: measured on the live web build, a
## moon landing read as "Entered: Gloamwood Meadow" and the return frame
## read as the capitol. Same law as _in_room_scope: a visitor keeps the
## zone it left in until it is home.
func _off_world_scope(entity) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	if not ("entity_id" in entity):
		return false
	var scope := _room_scope_service()
	if scope == null or not scope.has_method("is_off_world"):
		return false
	return bool(scope.is_off_world(str(entity.entity_id)))

## Perform seamless transition
## `announce` is false for a CORRECTION (the boot's own re-assert): the roster
## moves, the player is not told they walked anywhere. A real walk keeps the
## default true, and the player law inside _announce_player_zone decides who
## is allowed to hear it.
func perform_seamless_transition(entity, to_zone, announce := true) -> bool:
	if to_zone == null:
		return false
	# S16 world scoping: the planar transition path cannot carry an
	# entity into a subworld zone (its coordinates mean nothing here).
	if not _zone_is_planar(to_zone):
		GameLog.warn("ZoneManager: refusing planar transition into subworld zone %s" % to_zone.id)
		return false

	var from_zone = _zones.get(_entity_zones.get(entity.entity_id, ""))
	if from_zone == null:
		return false

	# THE SEAM DOOR NEVER MOVES A ROOM BODY. A room is its own space; its own
	# doors (leave_room, the AFK/dwell return, destroy_instance) are the only
	# ways out. Measured live (round 137): the boot zone's re-assert ran after a
	# join and moved a hero from instance_0 into zone_village_center while it
	# stood in the room -- the HUD, the minimap and the room's shield fell back
	# to the open world.
	if is_body_in_room(entity):
		GameLog.debug("ZoneManager: %s stands in a room; the seam door does not move it" % \
			str(entity.get("display_name")))
		return false

	# SECURITY: Cancel any active locks on teleport
	if entity.entity_id and PlayerLockService:
		PlayerLockService.cancel_on_teleport(entity.entity_id)
		# Also cancel follow
		if FollowService:
			FollowService.cancel_all_for_player(entity.entity_id)

	# Emit start signal
	seamless_transition_started.emit(entity, from_zone, to_zone)

	# Exit current zone (Array.erase is the single removal; the old code
	# also called remove_at(find(entity)), which computed -1 and raised an
	# out-of-bounds error on every single transition).
	_entity_zones.erase(entity.entity_id)
	_players_in_zone[from_zone.id].erase(entity)
	player_exited_zone.emit(entity, from_zone)
	EventHub.entity_exited_zone.emit(entity, from_zone)

	# Enter new zone
	_entity_zones[entity.entity_id] = to_zone.id
	if not _players_in_zone.has(to_zone.id):
		_players_in_zone[to_zone.id] = []
	_players_in_zone[to_zone.id].append(entity)
	if announce:
		_announce_player_zone(entity, to_zone)
	EventHub.entity_entered_zone.emit(entity, to_zone)

	# Send notification
	_notify_zone_change(entity, from_zone, to_zone)

	# Emit completion
	seamless_transition_completed.emit(entity, to_zone)
	GameLog.debug("ZoneManager: %s seamless transitioned %s -> %s" % [entity.display_name, from_zone.id, to_zone.id])
	return true

## Re-assert the zone a body was explicitly seated in (boot, portal). The boot's
## fixed spherical placement lands before the floating origin settles, so the
## seamless entry detector can hand a fresh hero to a larger neighbouring disc
## in the first frames. This is bookkeeping through the same transition door,
## and it refuses (false) when the body is no longer inside the target zone --
## a real departure is never undone, and a body already there is a no-op.
## Put a body back in the zone it was assigned to. Quiet by default: this is
## bookkeeping (the boot's re-assert after the floating origin settles), never
## a walk the player made, so it must not announce an entry.
func reassert_zone(entity, zone_id: String, announce := false) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	var zone = _zones.get(zone_id)
	if zone == null:
		return false
	if str(_entity_zones.get(entity.entity_id, "")) == zone_id:
		return false
	# A ROOM IS NOT A WORLD REGION: the boot's own re-assert must never pull a
	# hero out of the room it joined (round-137 live receipt: it did, 3 s in).
	if is_body_in_room(entity):
		return false
	if not (entity is Node3D) or not (entity as Node3D).is_inside_tree():
		return false
	if not _zone_holds(zone, (entity as Node3D).global_position, entity):
		return false
	return perform_seamless_transition(entity, zone, announce)


func _notify_zone_change(entity, from_zone, to_zone) -> void:
	var notification_service = NotificationService
	if notification_service and entity.entity_type == Entity.EntityType.PLAYER:
		notification_service.notify_zone_change(entity.entity_id, from_zone.id, to_zone.id)

## Process all entities for seamless transitions (call from _physics_process)
## Every entity standing outside its zone re-scans the claimants on every
## tick, so the claimant list is resolved once per pass (lazily, on the first
## such entity) instead of re-filtering the registry per entity.
##
## ASSUMPTION: the cached list is a snapshot of _zones for the whole pass. It
## holds because no player_entered_zone / entity_entered_zone handler (this
## node's or EventHub's; all fire inside perform_seamless_transition,
## mid-sweep) registers a planar, non-instanced zone. Today the only
## register_zone callers are this node's own loading and globe_underworld's
## world setup (subworld zones), neither reached from those handlers. A handler that did would see that zone ignored as a
## claimant until the next tick; if one ever must, clear `sweep` after the
## registration (or drop the cache) so the pass re-resolves it.
func process_seamless_transitions() -> void:
	var sweep: Array = []
	for entity_id in _entity_zones:
		var entity_service = EntityService
		if entity_service:
			var entity = entity_service.get_entity(entity_id)
			if entity and is_instance_valid(entity):
				if _off_world_scope(entity):
					continue
				var new_zone = check_seamless_transition(entity, sweep)
				if new_zone:
					perform_seamless_transition(entity, new_zone)

## Detect new entities entering zones (not yet tracked in _entity_zones)
func _detect_new_entity_zone_entries() -> void:
	var entity_service = EntityService
	if not entity_service:
		return

	# Get all entities from EntityService
	var all_entities: Array = entity_service.get_all_entities()
	if all_entities.is_empty():
		return

	# Use SpatialFragmenter for efficient spatial queries if available
	if _spatial_fragmenter != null:
		_detect_zone_entries_spatial(all_entities)
	else:
		_detect_zone_entries_fallback(all_entities)

## Detect zone entries using SpatialFragmenter spatial indexing
func _detect_zone_entries_spatial(entities: Array) -> void:
	# Build a map of zone spatial addresses for quick lookup
	var zone_addresses: Dictionary = {}
	for zone_id in _zones:
		if not _zone_is_planar(_zones[zone_id]):
			continue
		var addr: int = get_zone_spatial_address(zone_id)
		if addr != 0:
			zone_addresses[zone_id] = addr

	if zone_addresses.is_empty():
		_detect_zone_entries_fallback(entities)
		return

	# Per-zone invariants, hoisted out of the entity loop. The entity probe
	# runs at the zone's depth + 4 capped at MAX_DEPTH; when that is SHALLOWER
	# than the zone, is_ancestor can never hold (it needs a strictly shallower
	# ancestor, or the very same address), so the zone is dropped here. Every
	# shipped zone is (depths 19..23 against the 16 cap): the scan cost ~25 us
	# per untracked entity per physics tick and could not find a zone.
	var probes: Array = []  # [zone_id, zone_addr, zone_vertex, entity_depth]
	for zone_id in zone_addresses:
		var zone_addr: int = zone_addresses[zone_id]
		var zone_depth: int = _spatial_fragmenter.get_depth(zone_addr)
		var probe_depth: int = mini(zone_depth + 4, _spatial_fragmenter.MAX_DEPTH)
		if probe_depth < zone_depth:
			continue
		probes.append([zone_id, zone_addr, _spatial_fragmenter.get_vertex(zone_addr), probe_depth])
	if probes.is_empty():
		# The fragmenter cannot resolve any zone's own depth (shipped zones are
		# deeper than MAX_DEPTH), so the spatial scan can never claim a body.
		# Returning here made the entry detector DEAD: an untracked body stayed
		# untracked forever, silently. Ask the registry path, which can still
		# answer by region and then by seat.
		_detect_zone_entries_fallback(entities)
		return

	for entity in entities:
		if not entity or not is_instance_valid(entity):
			continue
		if not entity.entity_id:
			continue

		# Skip entities already tracked in a zone
		if _entity_zones.has(entity.entity_id):
			continue

		# A room body has no world position to claim against (see
		# _in_room_scope): room coordinates are not world coordinates.
		if _in_room_scope(entity):
			continue

		# A visitor on another globe stands in that world's frame, not in
		# the main world's planar discs (see _off_world_scope).
		if _off_world_scope(entity):
			continue

		# Entities torn out of the tree (scene change, despawn race) still
		# sit in the registry for a frame or two; global_position on them
		# throws "!is_inside_tree()" engine errors every physics tick and
		# once segfaulted the engine during a PLAYING -> MAIN_MENU change.
		if entity is Node3D and not entity.is_inside_tree():
			continue

		# Compute entity's spatial address at a deeper depth than zones
		var pos: Vector3 = entity.global_position
		var found_zone: ZoneData = null
		var qx: int = int(pos.x / SPATIAL_QUANTUM)
		var qy: int = int(pos.y / SPATIAL_QUANTUM)
		var qz: int = int(pos.z / SPATIAL_QUANTUM)

		# Check each zone - compute entity address at zone's depth + 4
		for probe in probes:
			var zone_addr: int = probe[1]
			var entity_addr: int = _spatial_fragmenter.make_address(qx, qy, qz, probe[3], probe[2])

			if entity_addr != 0 and _spatial_fragmenter.is_ancestor(zone_addr, entity_addr):
				var zone = _zones.get(probe[0])
				if zone and _zone_is_planar(zone) and _zone_holds(zone, pos, entity):
					found_zone = zone
					break

		if found_zone:
			entity_enter_zone(entity, found_zone)  # emits entity_entered_zone itself

## Fallback zone entry detection using Euclidean distance
func _detect_zone_entries_fallback(entities: Array) -> void:
	for entity in entities:
		if not entity or not is_instance_valid(entity):
			continue
		if not entity.entity_id:
			continue
		# Same out-of-tree guard as the spatial path (scene teardown race).
		if entity is Node3D and not entity.is_inside_tree():
			continue

		# Skip entities already tracked in a zone
		if _entity_zones.has(entity.entity_id):
			continue

		# A room body has no world position to claim against (see
		# _in_room_scope): room coordinates are not world coordinates.
		if _in_room_scope(entity):
			continue

		# A visitor on another globe stands in that world's frame, not in
		# the main world's planar discs (see _off_world_scope).
		if _off_world_scope(entity):
			continue

		var pos: Vector3 = entity.global_position
		var best_zone: ZoneData = null

		# Check all non-instanced zones. Several regions overlap (the shipped
		# discs are concentric), so the winner is decided by the SAME claim rule
		# the seamless path uses -- level first, then the more specific (smaller)
		# region. Distance to `zone_center` used to decide it, but every shipped
		# zone shares the world origin as its centre: that comparison was a tie
		# broken by registry order, which is how a body could be claimed by a
		# zone it barely touched.
		for zone in _zones.values():
			if zone.is_instanced:
				continue
			if not _zone_is_planar(zone):
				continue
			if _zone_holds(zone, pos, entity):
				if best_zone == null or _zone_claims_better(zone, best_zone):
					best_zone = zone

		if best_zone == null:
			# Spawned or teleported into the gap: the seat fallback holds it,
			# or the refusal is named. Never left untracked without a reason.
			var gap: Dictionary = _resolve_gap_claim(entity, pos, _zones.values())
			_record_seam_gap(entity, gap["zone"], float(gap["distance"]), str(gap["refusal"]), str(gap.get("kind", "")))
			best_zone = gap["zone"]
		if best_zone:
			entity_enter_zone(entity, best_zone)
			entity_entered_zone.emit(entity, best_zone)

## Get zone type
func get_zone_type(zone_id: String) -> ZoneType:
	var zone = _zones.get(zone_id)
	if zone == null:
		return ZoneType.OPEN_WORLD

	if zone.is_instanced:
		return ZoneType.INSTANCED
	return ZoneType.OPEN_WORLD

## Create seamless instance (no loading screen)
func create_seamless_instance(base_zone_id: String, party_ids: Array[String] = []) -> String:
	# Seamless instance = instanced but players transition without loading
	var instance_id = create_instance(base_zone_id)
	if instance_id != "":
		var instance_data = _instances.get(instance_id, {})
		instance_data["seamless"] = true
	return instance_id

## Check if entity can enter instance
func can_enter_instance(entity, instance_id: String) -> bool:
	var instance_data = _instances.get(instance_id, {})
	if instance_data.is_empty():
		return false

	# Check capacity
	var max_capacity = instance_data.get("zone_data", {}).get("instance_capacity", 0)
	if max_capacity > 0:
		var current_count = instance_data.get("players", []).size()
		if current_count >= max_capacity:
			return false

	# Check entry requirements
	var zone = instance_data.get("zone_data")
	if zone and not zone.can_enter(entity):
		return false

	return true

## Auto-assign to party instance or create new
func get_or_create_party_instance(base_zone_id: String, party_leader_id: String, party_ids: Array[String]) -> String:
	# Check if party already has an instance
	var existing_instance = _find_party_instance(base_zone_id, party_ids)
	if existing_instance != "":
		# A reused room must carry the WHOLE roster it was opened for: the
		# creation path wrote party_members once, so a later member joining
		# the same room would otherwise be seated but unlisted.
		var reused: Dictionary = _instances.get(existing_instance, {})
		var roster: Array = reused.get("party_members", [])
		for pid in party_ids:
			if not roster.has(pid):
				roster.append(pid)
		reused["party_members"] = roster
		return existing_instance

	# Create new instance for party. The leader is the owner of
	# record: instance-creation QoS binds per requester (S12).
	var instance_id = create_instance(base_zone_id, party_leader_id)
	if instance_id != "":
		var instance_data = _instances.get(instance_id, {})
		instance_data["party_id"] = party_leader_id
		instance_data["party_members"] = party_ids.duplicate()

	return instance_id

## Notify dungeon entry/exit
func notify_dungeon_enter(entity, zone_name: String) -> void:
	if entity.entity_type == Entity.EntityType.PLAYER:
		var notification_service = NotificationService
		if notification_service:
			notification_service.notify_dungeon_enter(entity.entity_id, zone_name)

func notify_dungeon_exit(entity, zone_name: String, completed: bool) -> void:
	if entity.entity_type == Entity.EntityType.PLAYER:
		var notification_service = NotificationService
		if notification_service:
			notification_service.notify_dungeon_exit(entity.entity_id, zone_name, completed)

func _find_party_instance(base_zone_id: String, party_ids: Array[String]) -> String:
	for instance_id in _instances:
		var instance_data = _instances[instance_id]
		if instance_data.get("base_zone_id") != base_zone_id:
			continue

		var members = instance_data.get("party_members", [])
		for party_id in party_ids:
			if members.has(party_id):
				return instance_id
	return ""

func _load_zone_state() -> void:
	_load_zones()
	_load_instances()

func _load_zones() -> void:
	var store = DictStore.new()
	var keys = store.all_keys()
	for key in keys:
		if key.begins_with(_kv_prefix + "def:"):
			var zone_id = key.substr(_kv_prefix.length() + 4)
			var data = store.get_kv(key)
			if not data.is_empty():
				var zone_data := ZoneData.new()
				zone_data.id = data.get("id", "")
				zone_data.display_name = data.get("display_name", "Unknown Zone")
				zone_data.description = data.get("description", "")
				var pvp_key = data.get("pvp_mode", "SAFE")
				for pvp_name in ZoneData.PvPZoneMode.keys():
					if pvp_name == pvp_key:
						zone_data.pvp_mode = ZoneData.PvPZoneMode[pvp_name]
						break
				zone_data.level_requirement = data.get("level_requirement", 1)
				zone_data.max_level = data.get("max_level", 999)
				zone_data.allowed_factions = data.get("allowed_factions", [])
				zone_data.blocked_factions = data.get("blocked_factions", [])
				zone_data.blocked_species = data.get("blocked_species", [])
				zone_data.respawn_at_bind = data.get("respawn_at_bind", true)
				zone_data.respawn_timer = data.get("respawn_timer", 10.0)
				zone_data.zone_radius = data.get("zone_radius", 500.0)
				zone_data.is_instanced = data.get("is_instanced", false)
				zone_data.instance_capacity = data.get("instance_capacity", 0)
				var center_data = data.get("zone_center", {"x": 0, "y": 0, "z": 0})
				zone_data.zone_center = Vector3(center_data.get("x", 0), center_data.get("y", 0), center_data.get("z", 0))
				# Restore spatial address from persisted data if available
				if data.has("spatial_address") and data["spatial_address"] != 0:
					_zone_spatial_addresses[zone_id] = data["spatial_address"]
				_zones[zone_id] = zone_data
				_players_in_zone[zone_id] = []
				_enemies_in_zone[zone_id] = []

func _persist_zone(zone_id: String) -> void:
	if not _zones.has(zone_id):
		return
	var zone_data = _zones[zone_id]
	var center = zone_data.zone_center
	var data := {
		"id": zone_data.id,
		"display_name": zone_data.display_name,
		"description": zone_data.description,
		"pvp_mode": ZoneData.PvPZoneMode.keys()[zone_data.pvp_mode],
		"level_requirement": zone_data.level_requirement,
		"max_level": zone_data.max_level,
		"allowed_factions": zone_data.allowed_factions,
		"blocked_factions": zone_data.blocked_factions,
		"blocked_species": zone_data.blocked_species,
		"respawn_at_bind": zone_data.respawn_at_bind,
		"respawn_timer": zone_data.respawn_timer,
		"zone_center": {"x": center.x, "y": center.y, "z": center.z},
		"zone_radius": zone_data.zone_radius,
		"is_instanced": zone_data.is_instanced,
		"instance_capacity": zone_data.instance_capacity
	}
	# Persist spatial address if available
	var spatial_addr: int = _zone_spatial_addresses.get(zone_id, 0)
	if spatial_addr != 0:
		data["spatial_address"] = spatial_addr
	var store = DictStore.new()
	store.set_kv(_kv_prefix + "def:" + zone_id, data)

func _load_instances() -> void:
	var store = DictStore.new()
	var keys = store.all_keys()
	_instances.clear()
	for key in keys:
		if key.begins_with(_kv_prefix + "instance:"):
			var instance_id = key.substr(_kv_prefix.length() + 9)
			var data = store.get_kv(key)
			if not data.is_empty():
				_instances[instance_id] = data
	var max_id := 0
	for instance_id in _instances:
		var suffix = instance_id.substr(9)
		if suffix.is_valid_int():
			var num = suffix.to_int()
			if num >= max_id:
				max_id = num + 1
	_next_instance_id = max_id

func _persist_instances() -> void:
	var store = DictStore.new()
	if _instances.is_empty():
		store.erase(_kv_prefix + "instances")
	else:
		var serializable := {}
		for instance_id in _instances:
			var instance_data = _instances[instance_id]
			var result: Dictionary = instance_data.duplicate(true)
			var zone_data = result.get("zone_data")
			if zone_data is ZoneData:
				result["zone_data"] = _serialize_zone_data(zone_data)
			serializable[instance_id] = result
		store.set_kv(_kv_prefix + "instances", serializable)

func _serialize_zone_data(zone_data: ZoneData) -> Dictionary:
	var center = zone_data.zone_center
	return {
		"id": zone_data.id,
		"display_name": zone_data.display_name,
		"description": zone_data.description,
		"pvp_mode": ZoneData.PvPZoneMode.keys()[zone_data.pvp_mode],
		"level_requirement": zone_data.level_requirement,
		"max_level": zone_data.max_level,
		"allowed_factions": zone_data.allowed_factions,
		"blocked_factions": zone_data.blocked_factions,
		"blocked_species": zone_data.blocked_species,
		"respawn_at_bind": zone_data.respawn_at_bind,
		"respawn_timer": zone_data.respawn_timer,
		"zone_center": {"x": center.x, "y": center.y, "z": center.z},
		"zone_radius": zone_data.zone_radius,
		"is_instanced": zone_data.is_instanced,
		"instance_capacity": zone_data.instance_capacity
	}

func _deserialize_zone_data(data: Dictionary) -> ZoneData:
	var zone_data := ZoneData.new()
	zone_data.id = data.get("id", "")
	zone_data.display_name = data.get("display_name", "Unknown Zone")
	zone_data.description = data.get("description", "")
	var pvp_key = data.get("pvp_mode", "SAFE")
	for pvp_name in ZoneData.PvPZoneMode.keys():
		if pvp_name == pvp_key:
			zone_data.pvp_mode = ZoneData.PvPZoneMode[pvp_name]
			break
	zone_data.level_requirement = data.get("level_requirement", 1)
	zone_data.max_level = data.get("max_level", 999)
	zone_data.allowed_factions = data.get("allowed_factions", [])
	zone_data.blocked_factions = data.get("blocked_factions", [])
	zone_data.blocked_species = data.get("blocked_species", [])
	zone_data.respawn_at_bind = data.get("respawn_at_bind", true)
	zone_data.respawn_timer = data.get("respawn_timer", 10.0)
	zone_data.zone_radius = data.get("zone_radius", 500.0)
	zone_data.is_instanced = data.get("is_instanced", false)
	zone_data.instance_capacity = data.get("instance_capacity", 0)
	var center_data = data.get("zone_center", {"x": 0, "y": 0, "z": 0})
	zone_data.zone_center = Vector3(center_data.get("x", 0), center_data.get("y", 0), center_data.get("z", 0))
	return zone_data
