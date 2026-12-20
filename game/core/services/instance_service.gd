## InstanceService - the S9 instances/lobby contract served per zone
## (prd-spherical-mvp.md S9). A thin CONTRACT layer over ZoneManager's
## instance machinery: ZoneManager owns the lifecycle underneath
## (create_instance / destroy_instance / capacity via can_enter_instance),
## this service owns the front door (which instance do I join, can my
## party fit, what do the physics promise inside).
##
## Contract (locked decision 3, instance_contract.gd): every instance
## is a PLANAR AABB world with vanilla -Y gravity, whatever the world
## shape knob says. Radial gravity is quarantined to the spherical
## ground path and NEVER reaches instanced zones.
##
## Autoload: name is the global identifier, so NO class_name here
## (AGENTS.md rule: autoload name and class_name must not collide).
extends Node

const InstanceContract = preload("res://core/schemas/instance_contract.gd")
## A refusal is player feedback: the reason the LAW authored is what the
## player is told, so it rides the one notification pipeline.
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

signal lobby_state_changed(zone_id: String, instance_id: String, state: int)
## The front door said no. Typed so a lobby/party surface can show the
## reason without parsing a toast, and emitted next to the toast so the
## two can never disagree (one reason string, one emit site).
signal join_refused(entity_id: String, zone_id: String, reason: String)
## (instance_contract_changed was REMOVED (no-void): a zone's contract
## is boot-static -- gravity, capacity and deadline all read from
## ZoneData with NO runtime mutate path, so the name could never
## honestly emit. If hot contract-mutation lands, re-declare it WITH
## its emit and its consumer in the same commit.)
## S12 item 3: dungeon session lifecycle (the shared front door).
signal dungeon_session_opened(zone_id: String, instance_id: String, members: Array)
signal dungeon_return_requested(return_map: Dictionary)
## A party of two or more entered a dungeon and its LOOT RULE is settled (the
## party's own choice kept, or the room's default named). Emitted once per
## join, beside the one toast every member reads, so a surface that wants to
## show the rule needs no polling. `source` is "party" or "dungeon_join".
signal dungeon_loot_rule(zone_id: String, instance_id: String, party_id: String,
	rule: int, source: String)
## How many dungeon joins this service admitted. A gate reads it to prove the
## room board's own press came THROUGH the front door rather than around it.
var dungeon_joins: int = 0

## zone_id -> true for zones with a live instance pair
## (base + live instance). Rebuilt from ZoneManager truth, and PULLED
## current by every reader (see _ensure_arena_registry).
var _arena_zones := {}
## A boot where InstanceService._ready ran BEFORE the zones existed built an
## empty map and then answered "not a dungeon" for a dungeon for the rest of
## the session -- the core slice only passed because an earlier beat created
## and destroyed a room, which rebuilt this registry as a side effect. Two
## flags make that state impossible: every signal that can change the answer
## marks the registry dirty, and the zone count the last build could SEE is
## remembered, so zones that were already in the table when the build looked
## (or arrived without a signal) are caught on the next read.
var _arena_dirty: bool = true
var _arena_built_zones: int = -1

## Optional direct seam for tests/tools: force the "live instance"
## that join_instance returns, keyed by base zone id. Real routing
## stays ZoneManager's (party instance reuse -> fresh create).
var _forced_instance := {}  # zone_id -> instance_id

## S12 item 3: dungeon session books. instance_id -> {zone_id,
## members: Array, opened_at: float, activity: Dictionary}. The
## dwell sweep uses them for the AFK + time-limit backstops.
var _dungeon_sessions: Dictionary = {}
## Bout sessions: the arena's own AFK/dwell book. A bout is a scene, not a
## dungeon room, but an idle body in it still goes home through the same
## contract window; the two books share the return/forget/activity doors.
var _bout_sessions: Dictionary = {}
const DUNGEON_SWEEP_SECONDS: float = 5.0

## Room homes: entity_id -> {zone_id, position}. A ROOM (a bout's scene, a
## dungeon's shelf) stands apart from the world, so the body that enters one
## was standing in a world zone; the door that lets it out puts it back where
## it came from. One record per body, written by the door that MOVES it
## (`_seat_bout_party`, `_seat_dungeon_party`) and read by the doors that let
## it out (`leave_room`, `_return_members`).
var _room_homes: Dictionary = {}


## THE ZONE TRIO consumer: ZoneManager's instance_created/destroyed
## sat emitted-but-unlistened while THIS service rebuilt its instanced-
## zone registry ONCE at _ready -- so live creates left the registry
## stale (a fresh instance's zone never turned is_instanced_zone true
## until the next boot). The subscription is the real consumer: every
## lifecycle change re-rebuilds the registry from ZoneManager truth.
func _ready() -> void:
	if ZoneManager != null:
		if ZoneManager.has_signal("instance_created") \
				and not ZoneManager.instance_created.is_connected(_on_zone_instance_created):
			ZoneManager.instance_created.connect(_on_zone_instance_created)
		if ZoneManager.has_signal("instance_destroyed") \
				and not ZoneManager.instance_destroyed.is_connected(_on_zone_instance_destroyed):
			ZoneManager.instance_destroyed.connect(_on_zone_instance_destroyed)
		# Zones arrive AFTER this service in a boot: connect the registration
		# door so a zone that lands later invalidates the map instead of
		# leaving a dungeon answering "not a dungeon" forever.
		if ZoneManager.has_signal("zone_loaded") \
				and not ZoneManager.zone_loaded.is_connected(_on_zone_registered):
			ZoneManager.zone_loaded.connect(_on_zone_registered)
		if ZoneManager.has_signal("zone_unloaded") \
				and not ZoneManager.zone_unloaded.is_connected(_on_zone_unloaded):
			ZoneManager.zone_unloaded.connect(_on_zone_unloaded)
	_ensure_arena_registry()
	var sweep := Timer.new()
	sweep.wait_time = DUNGEON_SWEEP_SECONDS
	sweep.autostart = true
	sweep.timeout.connect(_sweep_dungeon_sessions)
	add_child(sweep)
	GameLog.info("InstanceService: Ready (%d instanced zone defs)" % _arena_zones.size())


func _on_zone_instance_created(_instance_id: String, _zone_data) -> void:
	_arena_dirty = true
	_ensure_arena_registry()
	GameLog.info("InstanceService: a zone instance was created; the instanced-zone registry rebuilt")

func _on_zone_instance_destroyed(_instance_id: String) -> void:
	_arena_dirty = true
	_ensure_arena_registry()
	GameLog.info("InstanceService: a zone instance was destroyed; the instanced-zone registry rebuilt")

func _on_zone_registered(_zone_data) -> void:
	_arena_dirty = true

func _on_zone_unloaded(_zone_id: String) -> void:
	_arena_dirty = true

## The ONE read door for every consumer of the registry: rebuilds when a
## signal marked it dirty or when the zone table has a different size than
## the last build could see. Idempotent -- with nothing changed it does
## nothing, so a per-frame reader costs a size compare.
func _ensure_arena_registry() -> void:
	if ZoneManager == null:
		return
	if _arena_dirty or _arena_built_zones != ZoneManager._zones.size():
		_rebuild_arena_registry()


## Zones that DECLARE themselves instanced (from ZoneData), plus any
## live instances registered in ZoneManager. Both keyed by base zone
## id for the contract API.
func _rebuild_arena_registry() -> void:
	_arena_zones.clear()
	_arena_dirty = false
	if ZoneManager == null:
		_arena_built_zones = -1
		return
	# Registered live instances (loaded from persistence or created
	# this boot) count as arena zones too.
	for instance_id in ZoneManager._instances:
		var data: Dictionary = ZoneManager._instances[instance_id]
		var base: String = str(data.get("base_zone_id", ""))
		if base != "":
			_arena_zones[base] = true
	# Zone definitions that declare is_instanced. Duck-typed: the
	# ZoneManager registry holds both .tres ZoneData and KV-restored
	# ones; a missing flag just means the zone does not self-declare.
	for zone_id in ZoneManager._zones:
		var zone = ZoneManager._zones[zone_id]
		if zone != null and "is_instanced" in zone and zone.is_instanced:
			_arena_zones[zone.id] = true
	_arena_built_zones = ZoneManager._zones.size()


## The contract for one instanced zone (planar gravity + lobby rules).
## Capacity/deadline read from the ZoneData when the zone is
## registered; unknown zones still get the shared constants.
func get_contract(zone_id: String) -> Dictionary:
	var capacity := 0
	var deadline: float = InstanceContract.DEFAULT_ENTRY_DEADLINE
	if ZoneManager != null:
		var zone: ZoneData = ZoneManager.get_zone(zone_id)
		if zone != null:
			capacity = zone.instance_capacity
			deadline = InstanceContract.entry_deadline(zone)
	var contract: Dictionary = InstanceContract.gravity_contract()
	contract["capacity"] = capacity
	contract["entry_deadline"] = deadline
	contract["zone_id"] = zone_id
	return contract


## Join one instanced zone: reuses the party's live instance when one
## exists (ZoneManager's routing), otherwise creates a fresh one.
## capacity_ok=false means FULL -- the caller shows a queue/lobby UI;
## the join is NOT performed.
func join_instance(entity, zone_id: String, party_ids: Array[String] = []) -> Dictionary:
	if ZoneManager == null:
		return {"capacity_ok": false, "instance_id": ""}
	if not is_instanced_zone(zone_id):
		return _refuse_join(entity, zone_id, "'%s' is not an instanced zone" % zone_id)
	var zone: ZoneData = ZoneManager.get_zone(zone_id)
	if zone == null:
		return _refuse_join(entity, zone_id, "zone '%s' does not exist" % zone_id)
	var entry: String = zone.entry_refusal(entity)
	if entry != "":
		return _refuse_join(entity, zone_id, entry)

	var route: Dictionary = _route_instance(zone_id, entity, party_ids)
	var instance_id: String = str(route.get("instance_id", ""))
	var route_refusal: String = str(route.get("refusal", ""))
	if route_refusal != "":
		return _refuse_join(entity, zone_id, route_refusal, instance_id)
	if instance_id == "":
		return _refuse_join(entity, zone_id, "no room in '%s' could be opened" % zone_id)

	var data: Dictionary = ZoneManager.get_instance(instance_id)
	var started: bool = _instance_started(data)
	if not InstanceContract.party_fits(data, 1 + party_ids.size(), started):
		return {"capacity_ok": false, "instance_id": instance_id}

	if not ZoneManager.add_to_instance(entity, instance_id):
		return {"capacity_ok": false, "instance_id": instance_id}

	var state: int = InstanceContract.lobby_state_for(data, started)
	lobby_state_changed.emit(zone_id, instance_id, state)
	GameLog.info("InstanceService: %s joined %s (instance %s, lobby %s)" % \
		[entity.entity_id, zone_id, instance_id, InstanceContract.LobbyState.keys()[state]])
	return {
		"capacity_ok": true,
		"instance_id": instance_id,
		"contract": get_contract(zone_id),
		"lobby_state": state,
	}


## The party-membership verdict for a party join. Empty means the caller may
## bring every id it named. A body with no party cannot open a party room; a
## listed id must be on the caller's OWN roster (from PartyService, not from
## the caller); and a caller cannot name itself as its own companion.
func _party_membership_refusal(entity, party_ids: Array[String]) -> String:
	if party_ids.is_empty():
		return ""
	var caller: String = str(entity.entity_id) if entity != null and "entity_id" in entity else ""
	if caller == "":
		return "a body with no id cannot open a party room"
	var ps = get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("get_party_members"):
		return "no party service to confirm '%s'" % caller
	var party: Dictionary = ps.get_player_party(caller) if ps.has_method("get_player_party") else {}
	var party_id: String = str(party.get("id", ""))
	if party_id == "":
		return "'%s' is in no party, so it cannot open a party room" % caller
	var roster: Array = ps.get_party_members(party_id)
	for pid in party_ids:
		var member: String = str(pid)
		if member == caller:
			return "'%s' cannot be listed as its own party member" % caller
		if not roster.has(member):
			return "'%s' is not in '%s's party ('%s')" % [member, caller, party_id]
	return ""


## Party join: same routing, but the whole party's size counts
## against capacity (the party stays together or nobody enters).
func join_party_instance(entity, zone_id: String, party_ids: Array[String]) -> Dictionary:
	if ZoneManager == null:
		return {"capacity_ok": false, "instance_id": ""}
	# Party integrity comes BEFORE routing: a caller-supplied id list is a
	# request, not a fact, and seating a stranger by id would put a body in a
	# room it was never invited to. The membership law asks PartyService -- the
	# one owner of who is in what -- rather than trusting the array.
	var membership_refusal: String = _party_membership_refusal(entity, party_ids)
	if membership_refusal != "":
		return _refuse_join(entity, zone_id, membership_refusal)
	if not is_instanced_zone(zone_id):
		return _refuse_join(entity, zone_id, "'%s' is not an instanced zone" % zone_id)
	var zone: ZoneData = ZoneManager.get_zone(zone_id)
	if zone == null:
		return _refuse_join(entity, zone_id, "zone '%s' does not exist" % zone_id)
	var entry: String = zone.entry_refusal(entity)
	if entry != "":
		return _refuse_join(entity, zone_id, entry)

	var route: Dictionary = _route_instance(zone_id, entity, party_ids)
	var instance_id: String = str(route.get("instance_id", ""))
	var route_refusal: String = str(route.get("refusal", ""))
	if route_refusal != "":
		return _refuse_join(entity, zone_id, route_refusal, instance_id)
	if instance_id == "":
		return _refuse_join(entity, zone_id, "no room in '%s' could be opened" % zone_id)

	var data: Dictionary = ZoneManager.get_instance(instance_id)
	var started: bool = _instance_started(data)
	if not InstanceContract.party_fits(data, 1 + party_ids.size(), started):
		return {"capacity_ok": false, "instance_id": instance_id}

	var joined_all := true
	if not ZoneManager.add_to_instance(entity, instance_id):
		joined_all = false
	for pid in party_ids:
		var member = _entity_by_id(pid)
		if member != null and not ZoneManager.add_to_instance(member, instance_id):
			joined_all = false
	if not joined_all:
		return {"capacity_ok": false, "instance_id": instance_id}

	var state: int = InstanceContract.lobby_state_for(data, started)
	lobby_state_changed.emit(zone_id, instance_id, state)
	return {
		"capacity_ok": true,
		"instance_id": instance_id,
		"contract": get_contract(zone_id),
		"lobby_state": state,
	}


## Current lobby state for a zone's live instance (or CLOSED).
func get_lobby_state(zone_id: String) -> int:
	var instance_id: String = live_instance_id(zone_id)
	if instance_id == "":
		return InstanceContract.LobbyState.CLOSED
	return InstanceContract.lobby_state_for( \
		ZoneManager.get_instance(instance_id), _instance_started( \
		ZoneManager.get_instance(instance_id)))


## The live instance id routed for a base zone ("" when none).
## Test seam: _forced_instance wins; otherwise first instance whose
## base_zone_id matches.
func live_instance_id(zone_id: String) -> String:
	if _forced_instance.has(zone_id):
		return str(_forced_instance[zone_id])
	if ZoneManager == null:
		return ""
	for instance_id in ZoneManager._instances:
		var data: Dictionary = ZoneManager._instances[instance_id]
		if str(data.get("base_zone_id", "")) == zone_id:
			return instance_id
	return ""


## True when the zone declares itself instanced (ZoneData flag) or
## has a live instance.
func is_instanced_zone(zone_id: String) -> bool:
	_ensure_arena_registry()
	return _arena_zones.has(zone_id)


## ---- the room board ------------------------------------------------------
##
## Rooms existed that no player could see or choose: `join_*` was called by
## code, and the only in-world surface listed BOUTS and LFG posts. These two
## doors are what a board reads. The board is NOT allowed to re-derive
## eligibility -- a UI that guesses is how a join button ends up disagreeing
## with the law that refuses it.

## The refusal the join doors would answer for this body right now, or "" when
## they would seat it. Same order as `join_instance`: the zone, its own entry
## law (ZoneData.entry_refusal -- level, factions, species, worded by the zone
## itself), the room's clear record, then capacity.
func join_refusal_for(zone_id: String, entity) -> String:
	if ZoneManager == null:
		return "no zone manager to route '%s'" % zone_id
	if not is_instanced_zone(zone_id):
		return "'%s' is not an instanced zone" % zone_id
	var zone: ZoneData = ZoneManager.get_zone(zone_id)
	if zone == null:
		return "zone '%s' does not exist" % zone_id
	var entry: String = zone.entry_refusal(entity)
	if entry != "":
		return entry
	var live: String = live_instance_id(zone_id)
	if live == "":
		return ""
	var data: Dictionary = ZoneManager.get_instance(live)
	var cleared: String = _cleared_refusal(live)
	if cleared != "":
		return cleared
	if not InstanceContract.party_fits(data, 1, _instance_started(data)):
		var state: int = InstanceContract.lobby_state_for(data, _instance_started(data))
		return "'%s' has no seat free (lobby %s)" % [
			zone.display_name, InstanceContract.LobbyState.keys()[state]]
	return ""


## Every instanced zone, as a row a board can render. The row carries the
## join verdict, the room's live state and whether this body is already in it,
## and nothing else: a row is a read of the service, not a copy of its rules.
func list_rooms(entity) -> Array:
	var rows: Array = []
	if ZoneManager == null:
		return rows
	_ensure_arena_registry()
	# Where this body actually stands, from the zone bookkeeping (a body's
	# `zone_id` field is not the tracker; `_entity_zones` is).
	var here: String = ""
	if entity != null:
		here = ZoneManager.get_entity_zone_id(entity)
	for zone_id in _arena_zones.keys():
		var id: String = String(zone_id)
		# A LIVE room registers its own ZoneData, so the registry holds room
		# ids beside the zones they were opened FROM. One row per room: the
		# base zone row already names its live instance, and listing the room
		# id again would offer a player the same dungeon twice.
		if ZoneManager.is_room_id(id):
			continue
		var zone: ZoneData = ZoneManager.get_zone(id)
		if zone == null:
			continue
		var live: String = live_instance_id(id)
		var data: Dictionary = ZoneManager.get_instance(live) if live != "" else {}
		var started: bool = _instance_started(data)
		var state: int = InstanceContract.lobby_state_for(data, started) \
			if live != "" else InstanceContract.LobbyState.CLOSED
		var players: Array = data.get("players", []) if not data.is_empty() else []
		rows.append({
			"zone_id": id,
			"name": zone.display_name,
			"kind": zone_kind(id),
			"level_requirement": int(zone.level_requirement),
			"instance_id": live,
			"state": InstanceContract.LobbyState.keys()[state],
			"state_id": state,
			"cleared": bool(data.get("cleared", false)),
			"capacity": int(zone.instance_capacity),
			"occupied": players.size(),
			"in_room": live != "" and here == live,
			"refusal": join_refusal_for(id, entity),
		})
	rows.sort_custom(func(a, b):
		var la: int = int(a.get("level_requirement", 0))
		var lb: int = int(b.get("level_requirement", 0))
		if la != lb:
			return la < lb
		return str(a.get("zone_id", "")) < str(b.get("zone_id", "")))
	return rows


## This body's live zone when it is inside a room of `zone_id`, else "".
## The board's "you are in this one" state, read from the room, not guessed.
func room_of(zone_id: String, entity) -> String:
	var live: String = live_instance_id(zone_id)
	if live == "" or entity == null or ZoneManager == null:
		return ""
	return live if ZoneManager.get_entity_zone_id(entity) == live else ""


## ---- the per-peer view ---------------------------------------------------
##
## `list_rooms` is the SERVER's board: every armed zone, its live room id, its
## state, its occupant count. Handing that to a peer would tell two players in
## two different instances each other's room id -- the roster of a room they
## are not standing in is not theirs to read. `view_for_peer` answers the same
## truth for ONE peer, and it reads the SAME registry (`ZoneManager._instances`
## plus its zone tracker): there is no second room table that could drift.
##
## The view is DERIVED, never stored. A body seated by `join_instance`, by
## `add_to_instance`, or released by `leave_room` is in or out of its room on
## the next read with no bookkeeping call in between, and membership is read
## from the zone tracker rather than the room's `players` cache, so a stale
## seat (a body that walked out) is never shown to a peer as a player.

## Who stands in a room right now: the tracker is the truth, the room
## record's `players` list is a cache that keeps seats a body has left.
func _standing_in(instance_id: String) -> Array:
	var out: Array = []
	if ZoneManager == null or instance_id == "":
		return out
	var data: Dictionary = ZoneManager.get_instance(instance_id)
	for body in data.get("players", []):
		if body == null:
			continue
		if ZoneManager.get_entity_zone_id(body) == instance_id:
			out.append(str(body.entity_id))
	out.sort()
	return out


## The room this body stands in, or "" when it stands somewhere else (a hub
## zone, or a room that has since been destroyed).
func _room_holding(body) -> String:
	if body == null or ZoneManager == null:
		return ""
	var here: String = ZoneManager.get_entity_zone_id(body)
	if here != "" and ZoneManager.is_room_id(here):
		return here
	return ""


## Resolve a peer id to the body that carries it. EntityService is the
## registry; a body it no longer tracks can still be seated in a room, so the
## room records are the fallback (never a separate peer table).
func _peer_body(peer_id: String):
	if peer_id == "":
		return null
	if EntityService != null:
		var body = EntityService.get_entity(peer_id)
		if body != null:
			return body
	if ZoneManager == null:
		return null
	for instance_id in ZoneManager._instances:
		var data: Dictionary = ZoneManager._instances[instance_id]
		for candidate in data.get("players", []):
			if candidate != null and str(candidate.entity_id) == peer_id:
				return candidate
	return null


## The refusal a view request carries, or "" when the peer can be shown one.
func _view_refusal(peer_id: String) -> String:
	if peer_id.strip_edges() == "":
		return "a peer view needs a peer id"
	if _peer_body(peer_id) == null:
		return "peer '%s' holds no body, so it has no instance view" % peer_id
	return ""


## One peer's view of the instance world. Shape (stable):
##   peer_id     the id asked for (trimmed)
##   refusal     "" when the view is real, else the named reason
##   state       "LOBBY" (standing in no room), "UNKNOWN" (refused), or the
##               lobby state of the peer's OWN room (CLOSED/OPEN/STARTED)
##   state_id    the LobbyState index behind `state` (-1 when not a room)
##   room_id     the peer's OWN room id ("" in the lobby)
##   zone_id     the base zone that room was opened from
##   zone_name   that zone's display name
##   capacity    that zone's authored room capacity
##   cleared     whether that room is finished
##   members     the OWN room's standing member ids, sorted
##   rooms       every OTHER armed zone as a SUMMARY: zone_id, name, kind,
##               level_requirement, rooms (open count), occupied (standing
##               bodies across its rooms), capacity, state, state_id, cleared
##               -- never an instance id and never a roster.
func view_for_peer(peer_id) -> Dictionary:
	var id: String = str(peer_id).strip_edges()
	var refusal: String = _view_refusal(id)
	var view := {
		"peer_id": id,
		"refusal": refusal,
		"state": "UNKNOWN",
		"state_id": -1,
		"room_id": "",
		"zone_id": "",
		"zone_name": "",
		"capacity": 0,
		"cleared": false,
		"members": [],
		"rooms": [],
	}
	if refusal != "":
		return view
	var own: String = _room_holding(_peer_body(id))
	if own == "":
		view["state"] = "LOBBY"
	else:
		var data: Dictionary = ZoneManager.get_instance(own)
		var started: bool = _instance_started(data)
		var state: int = InstanceContract.lobby_state_for(data, started)
		var base_id: String = str(data.get("base_zone_id", ""))
		var zone: ZoneData = ZoneManager.get_zone(base_id)
		view["room_id"] = own
		view["zone_id"] = base_id
		view["zone_name"] = zone.display_name if zone != null else ""
		view["capacity"] = int(zone.instance_capacity) if zone != null else 0
		view["cleared"] = bool(data.get("cleared", false))
		view["state"] = InstanceContract.LobbyState.keys()[state]
		view["state_id"] = state
		view["members"] = _standing_in(own)
	# Every OTHER armed zone as counts. The peer is not in those rooms, so it
	# reads how full they are -- never which room, and never who is inside.
	if ZoneManager != null:
		_ensure_arena_registry()
		var own_zone: String = str(view.get("zone_id", ""))
		for zone_key in _arena_zones.keys():
			var zone_id: String = str(zone_key)
			# A live room registers its own ZoneData; the base zone row already
			# covers it (the same reason `list_rooms` skips room ids).
			if ZoneManager.is_room_id(zone_id) or zone_id == own_zone:
				continue
			var zone: ZoneData = ZoneManager.get_zone(zone_id)
			if zone == null:
				continue
			var room_count: int = 0
			var occupied: int = 0
			for instance_id in ZoneManager._instances:
				var room: Dictionary = ZoneManager._instances[instance_id]
				if str(room.get("base_zone_id", "")) != zone_id:
					continue
				room_count += 1
				occupied += _standing_in(str(instance_id)).size()
			var live: String = live_instance_id(zone_id)
			var live_data: Dictionary = ZoneManager.get_instance(live) if live != "" else {}
			var state: int = InstanceContract.LobbyState.CLOSED
			if live != "":
				state = InstanceContract.lobby_state_for(live_data, _instance_started(live_data))
			view["rooms"].append({
				"zone_id": zone_id,
				"name": zone.display_name,
				"kind": zone_kind(zone_id),
				"level_requirement": int(zone.level_requirement),
				"rooms": room_count,
				"occupied": occupied,
				"capacity": int(zone.instance_capacity),
				"state": InstanceContract.LobbyState.keys()[state],
				"state_id": state,
				"cleared": bool(live_data.get("cleared", false)),
			})
		view["rooms"].sort_custom(func(a, b):
			var la: int = int(a.get("level_requirement", 0))
			var lb: int = int(b.get("level_requirement", 0))
			if la != lb:
				return la < lb
			return str(a.get("zone_id", "")) < str(b.get("zone_id", "")))
	return view


## Leave the room a peer stands in: the ONE exit door for the view. It uses
## ZoneManager's own exit (the tracker is what the view reads) and frees the
## seat the room still caches, then answers the fresh view -- a peer that was
## already in the lobby just gets its lobby view back.
func leave_room(peer_id) -> Dictionary:
	var id: String = str(peer_id).strip_edges()
	if _view_refusal(id) == "":
		var body = _peer_body(id)
		var own: String = _room_holding(body)
		if own != "":
			ZoneManager.entity_exit_zone(body)
			_remove_instance_seat(body, own)
			_exit_room_scope(body)
			_restore_room_home(body)
			# A VOLUNTARY EXIT IS A DEPARTURE: drop the member from the dungeon
			# session book, or a later AFK sweep returns a body that already
			# walked out (and the stale entry keeps the session alive).
			_forget_session_member(own, id)
			_close_empty_bout(own)
	return view_for_peer(id)


## ---- S12 item 3: the shared front door ---------------------------------

## Zone kind: "bout" (an arena; hosted by BoutHostService),
## "dungeon" (instanced horde scope; the horde loop sits on top),
## "open" (everything else). The discriminator is horde_config_id:
## dungeons declare one, arenas never do (ELIMINATION's mode value
## is 0, the schema default, so instance_mode cannot separate them).
func zone_kind(zone_id: String) -> String:
	if ZoneManager == null:
		return "open"
	var zone: ZoneData = ZoneManager.get_zone(zone_id)
	if zone == null or not is_instanced_zone(zone_id):
		return "open"
	if "horde_config_id" in zone and str(zone.horde_config_id) != "":
		return "dungeon"
	return "bout"


## The dungeon front door: contract checks (capacity, party fits,
## QoS attribution) + a SESSION BOOK with AFK/dwell backstops, then
## the same ZoneManager routing arenas use. HordeEventService keeps
## firing on zone entry -- the horde loop sits ON TOP of this door,
## not beside it. Returns the same shape as join_instance.
func join_dungeon(entity, zone_id: String, party_ids: Array[String] = []) -> Dictionary:
	# ENTRY SHIELD FIRST. The booking below puts the caller on the room's roster
	# BEFORE the seat door moves it, and the room's boss reads that roster: a
	# live pixel run measured a 984-damage hit on a hero that was still standing
	# on the meadow. Both grants are ZoneManager's one shield law, and both name
	# the id they are for: the id is what tells the grant this is a DUNGEON (a
	# bout gets none, because an arena is PvP with its own countdown). The base
	# zone id is the honest id here -- the room is minted after this line.
	if ZoneManager != null and ZoneManager.has_method("grant_room_entry_shield"):
		ZoneManager.grant_room_entry_shield(entity, zone_id)
	if zone_kind(zone_id) != "dungeon":
		return _refuse_join(entity, zone_id, "'%s' (%s) is not a dungeon" % [
			zone_id, zone_kind(zone_id)])
	# WHO IS COMING. A caller that names no ids is NOT a solo player by
	# definition: the room board, the gateway and the agent door all call this
	# with no ids, and a body in a party of two that presses Join expects the
	# pair in one room. The roster is read from PartyService -- the one owner of
	# who is in what -- rather than taken from the caller's word, and the party
	# path is the SAME `join_party_instance` an explicit request takes (so the
	# membership law, the capacity law and the leader-of-record are identical).
	# A body in no party resolves to an empty roster and takes the solo path.
	var roster: Array[String] = []
	if not party_ids.is_empty():
		for named in party_ids:
			roster.append(str(named))
	else:
		roster = _party_roster_for(entity)
	# WHERE THEY CAME FROM, read BEFORE the booking: the join below puts every
	# body on the room's roster, and from that moment the tracker says ROOM. A
	# home read after it would name the room's own plane -- the shape that
	# dropped an AFK hero out of the sky at the zone's `bind_point`.
	var homes: Array = _world_homes(entity, roster)
	var result: Dictionary = join_party_instance(entity, zone_id, roster) \
		if not roster.is_empty() else join_instance(entity, zone_id)
	if not bool(result.get("capacity_ok")):
		return result
	for home in homes:
		_keep_home(home)
	dungeon_joins += 1
	var instance_id: String = str(result.get("instance_id", ""))
	_open_dungeon_session(zone_id, instance_id, entity, roster)
	_state_dungeon_loot_rule(zone_id, instance_id, entity, roster)
	_seat_dungeon_party(instance_id)
	return result


## THE ROOM'S FLOOR IS WHERE ITS BODIES LAND. A join alone is a roster row: the
## hero that pressed Join stayed where it stood on the globe while the room
## believed it was inside. ONE seat door (`ZoneManager.seat_in_instance`) moves
## each admitted body onto the room's derived floor point and declares the room
## frame, so the body stands up on the room floor and the room's gravity pulls
## it DOWN. The point is the room's own data (its authored seat), never the
## world origin, which every zone disc contains and no room is.
func _seat_dungeon_party(instance_id: String) -> void:
	if instance_id == "" or ZoneManager == null:
		return
	var room: Dictionary = ZoneManager.resolve_zone_or_room(instance_id)
	var refusal: String = str(room.get("refusal", ""))
	if refusal != "":
		GameLog.warn("InstanceService: room %s has no floor to land on: %s" % [instance_id, refusal])
		return
	var seat: Vector3 = room.get("seat", Vector3.ZERO)
	var bodies: Array = ZoneManager.get_instance(instance_id).get("players", [])
	var landed: int = 0
	for i in range(bodies.size()):
		# A party lands in a small ring, never on one point: two bodies on the
		# same seat stand inside each other. And never on the boss either: the
		# room's boss stands on its own slot, so `_dungeon_landing` steps the
		# landing clear of it before the ring spreads the party.
		var point: Vector3 = _dungeon_landing(instance_id, i, bodies.size())
		if ZoneManager.seat_in_instance(bodies[i], instance_id, point):
			landed += 1
	GameLog.info("InstanceService: %d body(ies) landed on %s's floor at %s" % [
		landed, instance_id, str(seat)])


## The ring a party lands on: 1.6 m per member, so a solo body takes the seat
## and a pair lands side by side instead of inside each other.
func _landing_ring(index: int, total: int) -> Vector3:
	if total <= 1:
		return Vector3.ZERO
	var angle: float = TAU * float(index) / float(total)
	return Vector3(cos(angle) * 1.6, 0.0, sin(angle) * 1.6)


## A DUNGEON BODY LANDS CLEAR OF THE BOSS. The room's boss stands ON the room
## seat (the horde places it there), so a solo body put on the seat stands
## inside the boss's collision; the arena round measured what that does to a
## body (it rode a proxy's head 1.9 m a frame). The dungeon landing is therefore
## one step EAST on the room's own floor -- the slab and the walls are
## world-aligned, so this is a direction the room really owns -- and the party
## spreads the same ring around that mark.
##
## CLEAR OF THE COLLISION IS NOT CLEAR OF THE BLOW. The step used to be a flat
## 3.0 m, which is exactly The Clockwork Saint's authored `attack_range`: a
## join landed inside the boss's reach (measured live at 2.97 m) and the hero
## took a 689-damage hit before it could read the room. The step is the ROOM'S
## OWN reach plus a margin, asked from the same spec door the boss spawns
## through, so a room whose boss reaches further never seats a body under it.
const ROOM_LANDING_MARGIN_M: float = 4.0
## A room with no armable boss (a cleared room) still seats clear of the seat.
const ROOM_LANDING_MIN_M: float = 6.0

func _dungeon_mark(instance_id: String, index: int, total: int) -> Vector3:
	return Vector3(room_landing_clear(instance_id), 0.0, 0.0) + _landing_ring(index, total)


## THE DUNGEON LANDING. Two doors ask it -- the join (`_seat_dungeon_party`) and
## the respawn (`RespawnService`) -- so the step and the anchor live here once.
##
## THE ANCHOR IS THE ROOM'S OWN BOSS SLOT, not the room seat. Room 1 of a line
## stands its boss 5 m off the seat, so a landing stepped from the seat could
## land beside a DIFFERENT room's boss and be crowded on arrival; stepping from
## this room's slot keeps the step clear of the body that guards this room.
##
## AND THE LANDING STAYS ON THE SLAB. The slab's half span is
## `ZoneManager.ROOM_HALL_M`, while a boss slot may stand up to
## `ROOM_SLOT_MAX_M` out, so a step from a far slot is pulled back to the last
## point still on the room's own floor. The feet stay on the room's floor line
## either way: only x/z move.
func _dungeon_landing(instance_id: String, index: int, total: int) -> Vector3:
	var room: Dictionary = ZoneManager.resolve_zone_or_room(instance_id)
	var seat: Vector3 = room.get("seat", Vector3.ZERO)
	var anchor: Vector3 = room.get("boss_seat", seat)
	var point: Vector3 = anchor + _dungeon_mark(instance_id, index, total)
	point.y = anchor.y
	var half_span: float = minf(float(room.get("radius", 0.0)), ZoneManager.ROOM_HALL_M) - 1.5
	var out := Vector2(point.x - seat.x, point.z - seat.z)
	if half_span > 0.0 and out.length() > half_span:
		out = out.normalized() * half_span
		point = Vector3(seat.x + out.x, anchor.y, seat.z + out.y)
	return point


## How far from the room's seat a body lands: the room boss's own reach plus
## ROOM_LANDING_MARGIN_M, and never less than ROOM_LANDING_MIN_M. The reach is
## the template's `attack_range` -- the distance at which the boss lands a
## melee blow and stops walking -- so a body lands where the boss must still
## cross ground to reach it.
func room_landing_clear(instance_id: String) -> float:
	var reach: float = _room_boss_reach(instance_id)
	return maxf(reach + ROOM_LANDING_MARGIN_M, ROOM_LANDING_MIN_M)


## The reach of the boss this room arms, read from the record the spawn door
## reads (`world_boss_spec_for_zone` -> the enemy template). No armable boss, or
## a record with no reach field, answers 0.0 and the landing falls back to
## ROOM_LANDING_MIN_M.
func _room_boss_reach(instance_id: String) -> float:
	if instance_id == "" or ZoneManager == null or SpawnService == null or DataService == null:
		return 0.0
	var room: Dictionary = ZoneManager.resolve_zone_or_room(instance_id)
	var zone_id: String = str(room.get("base_zone_id", ""))
	if zone_id == "" or not SpawnService.has_method("world_boss_spec_for_zone"):
		return 0.0
	var spec: Dictionary = SpawnService.world_boss_spec_for_zone(zone_id)
	var template_id: String = str(spec.get("boss_template_id", ""))
	if template_id == "":
		return 0.0
	var data = DataService.get_enemy(template_id)
	if data == null or not ("attack_range" in data):
		return 0.0
	return maxf(float(data.attack_range), 0.0)


## The point a body LANDS on in a dungeon room: one step clear of the seat and
## of the room boss's reach, because the boss stands on the seat and walks at
## what comes in. The join door and the respawn door both ask this, so a body
## never wakes inside the boss. A body with no honest room answers the origin,
## and the caller's own guard decides.
func dungeon_landing_point(instance_id: String, index: int = 0, total: int = 1) -> Vector3:
	if ZoneManager == null or instance_id == "":
		return Vector3.ZERO
	var room: Dictionary = ZoneManager.resolve_zone_or_room(instance_id)
	if str(room.get("kind", "")) != "room" or str(room.get("refusal", "")) != "":
		return Vector3.ZERO
	return _dungeon_landing(instance_id, index, total)


## The BOUT front door: a bout is a SCENE (`ArenaInstance`), and a booking
## alone never puts a body inside it. Measured on the Rooms board: pressing
## Join on the Coliseum booked a roster row -- the board read "in this room"
## while the hero still stood on the globe. The door takes the same two steps
## the lobby's assembly takes: host the room (`BoutHostService.host_room`),
## then hand every body to the ONE seat law (`ZoneManager.seat_in_instance`) at
## the arena's OWN spawn seat. The room's scene declares the planar frame; the
## seat door declares it on the body, so a hero hosted under the globe scene
## still stands on the room floor.
func join_bout(entity, zone_id: String, party_ids: Array[String] = []) -> Dictionary:
	if zone_kind(zone_id) != "bout":
		return _refuse_join(entity, zone_id, "'%s' (%s) is not a bout" % [
			zone_id, zone_kind(zone_id)])
	var roster: Array[String] = []
	if not party_ids.is_empty():
		for named in party_ids:
			roster.append(str(named))
	else:
		roster = _party_roster_for(entity)
	# Read BEFORE the booking, for the same reason the dungeon door does: an
	# exit has to put the body back in the world it came from.
	var homes: Array = _world_homes(entity, roster)
	var result: Dictionary = join_party_instance(entity, zone_id, roster) \
		if not roster.is_empty() else join_instance(entity, zone_id)
	if not bool(result.get("capacity_ok")):
		return result
	for home in homes:
		_keep_home(home)
	var instance_id: String = str(result.get("instance_id", ""))
	result["seated"] = _seat_bout_party(zone_id, instance_id, entity, roster)
	_open_bout_session(zone_id, instance_id, entity, roster)
	return result


## Put the admitted bodies INSIDE the bout room. The seat is the arena's own
## data (its first team spawn), never the world origin, and a party lands in the
## same 1.6 m ring the dungeon door uses so two bodies never share one point.
## Returns true when at least one body was really moved.
func _seat_bout_party(zone_id: String, instance_id: String, entity,
		roster: Array[String]) -> bool:
	if instance_id == "" or ZoneManager == null:
		return false
	var zone: ZoneData = ZoneManager.get_zone(zone_id)
	if zone == null:
		return false
	var seat: Vector3 = _arena_seat(zone)
	if seat.is_zero_approx():
		GameLog.warn("InstanceService: bout '%s' authors no spawn seat, so no body was moved" % zone_id)
		return false
	var bodies: Array = []
	if entity != null:
		bodies.append(entity)
	for pid in roster:
		var member = _entity_by_id(pid)
		if member != null and not bodies.has(member):
			bodies.append(member)
	var ids: Array = []
	for body in bodies:
		var pid: String = _entity_id_of(body)
		if pid != "":
			ids.append(pid)
	# The room IS the scene: a body cannot stand in a room nobody hosted.
	var host = get_node_or_null("/root/BoutHostService")
	if host != null and host.has_method("host_room"):
		host.host_room(zone_id, instance_id, ids, [], {})
	var room = null
	var rooms = get_node_or_null("/root/ArenaRoomService")
	if rooms != null and rooms.has_method("room_by_id"):
		room = rooms.room_by_id(instance_id)
	var landed: int = 0
	for i in range(bodies.size()):
		var body = bodies[i]
		var point: Vector3 = seat + _bout_mark(seat, i, bodies.size())
		if not ZoneManager.seat_in_instance(body, instance_id, point):
			continue
		_enter_room_scope(body, room, point)
		landed += 1
	GameLog.info("InstanceService: %d body(ies) entered bout %s at %s" % [
		landed, instance_id, str(seat)])
	return landed > 0


## The mark a body lands on. The arena's SEAT is where the room's own fighter
## proxy stands (the room spawns a fighter at its team spawn), so a body put on
## the seat itself stood INSIDE that proxy: measured, a hero rode the proxy's
## head upward 1.9 m a frame for 120 frames. The mark is therefore one short
## step INWARD from the seat (toward the room centre), and a party spreads the
## same small ring around it so no two bodies share a point.
const BOUT_MARK_M: float = 2.5

func _bout_mark(seat: Vector3, index: int, total: int) -> Vector3:
	var inward := Vector3(-seat.x, 0.0, -seat.z)
	if inward.length_squared() < 0.0001:
		inward = Vector3(0.0, 0.0, 1.0)
	return inward.normalized() * BOUT_MARK_M + _landing_ring(index, total)


## The arena's own seat: the first authored team spawn (the point the room
## scatters team A around), else the zone's bind point. Never the world origin.
func _arena_seat(zone) -> Vector3:
	if zone != null:
		if "spawn_points" in zone:
			var spawns: Array = zone.spawn_points
			if not spawns.is_empty() and spawns[0] is Vector3:
				return spawns[0]
		if "bind_point" in zone and zone.bind_point is Vector3:
			return zone.bind_point
	return Vector3.ZERO


## The world a body stands in right now, as a home record. Read BEFORE a join
## books the body: the booking makes the tracker say ROOM. A body already in a
## room answers {} -- a room is not a world home.
func _world_home(body) -> Dictionary:
	var pid: String = _entity_id_of(body)
	if pid == "" or ZoneManager == null:
		return {}
	var here: String = str(ZoneManager.get_entity_zone_id(body))
	if here != "" and ZoneManager.is_room_id(here):
		return {}
	var at := Vector3.ZERO
	if body is Node3D:
		at = (body as Node3D).global_position
	return {"pid": pid, "zone_id": here, "position": at}


## The homes of the caller and every named companion, ready to commit once the
## room has ADMITTED them.
func _world_homes(entity, roster: Array) -> Array:
	var out: Array = [_world_home(entity)]
	for pid in roster:
		out.append(_world_home(_entity_by_id(str(pid))))
	return out.filter(func(home): return not home.is_empty())


## Remember a snapshotted world home. The FIRST record wins -- a hop from one
## room to another does not overwrite the world it came in from -- and only an
## ADMITTED join commits one: a refused join must not send a body to a place it
## never stood.
func _keep_home(home: Dictionary) -> void:
	var pid: String = str(home.get("pid", ""))
	if pid == "" or _room_homes.has(pid):
		return
	_room_homes[pid] = {
		"zone_id": str(home.get("zone_id", "")),
		"position": home.get("position", Vector3.ZERO),
	}


## The render scope half of the seat: a player node reparented under the room
## root, so the room's own planar declaration is what stands it (SeatLaw stops
## there and never at the globe's radial). A body the scope cannot resolve still
## gets its frame from the seat law, so this is the view, not the law.
func _enter_room_scope(body, room, point: Vector3) -> void:
	if room == null or not is_instance_valid(room):
		return
	var pid: String = _entity_id_of(body)
	var scope = get_node_or_null("/root/ScopeService")
	if pid == "" or scope == null or not scope.has_method("enter_room_scope"):
		return
	if scope.enter_room_scope(pid, room) and body is Node3D:
		(body as Node3D).global_position = point


## Back out of the render scope (a room that is about to be freed would free a
## reparented body with it). The remembered parent is the escape hatch.
func _exit_room_scope(body) -> void:
	var pid: String = _entity_id_of(body)
	var scope = get_node_or_null("/root/ScopeService")
	if pid == "" or scope == null or not scope.has_method("exit_to_globe"):
		return
	scope.exit_to_globe(pid, null)


## Put the body back in the world zone it entered from, at the place it stood.
## Answers true when it really moved the body, so a caller with no world home
## (a stub seated without ever standing in one) can say so and fall back to the
## answer its own frame can name.
## The room's entry shield is dropped by the ONE exit door (`entity_exit_zone`,
## which every leave path here calls first): it removes only the room's own
## reason, so a respawn shield that outlives the visit keeps its own rule. No
## second revoke lives here on purpose.
func _restore_room_home(body) -> bool:
	var pid: String = _entity_id_of(body)
	if pid == "" or not _room_homes.has(pid) or ZoneManager == null:
		return false
	var home: Dictionary = _room_homes[pid]
	_room_homes.erase(pid)
	var zone_id: String = str(home.get("zone_id", ""))
	var zone: ZoneData = ZoneManager.get_zone(zone_id) if zone_id != "" else null
	if zone != null:
		ZoneManager.entity_enter_zone(body, zone)
	if body is Node3D:
		(body as Node3D).global_position = home.get("position", Vector3.ZERO)
	return true


## A bout room with no body left in it is closed: the room NODE is freed (a
## floor and walls left standing over the world is the defect the dungeon slab
## round caught) and the instance book goes with it. Dungeon rooms keep their
## own backstops, so this door only closes bouts.
## A room is a BOUT when its base zone declares no horde (the same
## discriminator `zone_kind` uses). The return/close doors choose the bout
## teardown from this.
func _is_bout(instance_id: String) -> bool:
	if instance_id == "" or ZoneManager == null:
		return false
	var base_id: String = str(ZoneManager.get_instance(instance_id).get("base_zone_id", ""))
	return base_id != "" and zone_kind(base_id) == "bout"


func _close_empty_bout(instance_id: String) -> bool:
	if instance_id == "" or ZoneManager == null:
		return false
	if not _standing_in(instance_id).is_empty():
		return false
	var base_id: String = str(ZoneManager.get_instance(instance_id).get("base_zone_id", ""))
	if base_id == "" or zone_kind(base_id) != "bout":
		return false
	var host = get_node_or_null("/root/BoutHostService")
	if host != null and host.has_method("close_room"):
		host.close_room(instance_id)
	ZoneManager.destroy_instance(instance_id)
	return true


## The caller's OTHER party members, read from PartyService. Empty when the
## body has no party (or a party of one, which is a solo run with a label).
func _party_roster_for(entity) -> Array[String]:
	var out: Array[String] = []
	var caller: String = _entity_id_of(entity)
	if caller == "":
		return out
	var ps = get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("get_player_party"):
		return out
	var party: Dictionary = ps.get_player_party(caller)
	if party.is_empty():
		return out
	var party_id: String = str(party.get("id", ""))
	if party_id == "" or not ps.has_method("get_party_members"):
		return out
	for pid in ps.get_party_members(party_id):
		if str(pid) != caller:
			out.append(str(pid))
	return out


## A party of two or more leaves the join with a STATED loot rule, on the
## party's own surface (PartyService owns it; LootRulesService's split reads
## it), recorded in the room's session book and told to every member in the
## same words. A solo join sets nothing and says nothing -- one hand has
## nothing to split, and a prompt nobody can act on is noise.
func _state_dungeon_loot_rule(zone_id: String, instance_id: String, entity,
		_roster: Array[String]) -> void:
	var session: Dictionary = _dungeon_sessions.get(instance_id, {})
	if session.is_empty():
		return
	var ps = get_node_or_null("/root/PartyService")
	if ps == null or not ps.has_method("apply_dungeon_loot_rule"):
		session["loot_rule"] = -1
		session["loot_rule_source"] = "no_party_service"
		_dungeon_sessions[instance_id] = session
		return
	var verdict: Dictionary = ps.apply_dungeon_loot_rule(_entity_id_of(entity), zone_id)
	var applied: bool = bool(verdict.get("applied", false))
	var rule: int = int(verdict.get("rule", -1))
	var source: String = str(verdict.get("source", ""))
	var party_id: String = str(verdict.get("party_id", ""))
	session["loot_rule"] = rule if applied else -1
	session["loot_rule_source"] = source if applied else "solo"
	session["party_id"] = party_id
	_dungeon_sessions[instance_id] = session
	if not applied:
		return
	dungeon_loot_rule.emit(zone_id, instance_id, party_id, rule, source)
	_announce_dungeon_loot_rule(session, rule)


## One sentence, one recipient at a time, from the party service's own label.
func _announce_dungeon_loot_rule(session: Dictionary, rule: int) -> void:
	var ps = get_node_or_null("/root/PartyService")
	var words: String = "round robin"
	if ps != null and ps.has_method("loot_rule_label"):
		words = str(ps.loot_rule_label(rule))
	var sentence: String = "Dungeon loot: %s. The party leader can change it with /lootrule." % words
	for sid in session.get("members", []):
		var member: String = str(sid)
		if member == "":
			continue
		NotificationService.notify(
			NotifKind.CUSTOM, sentence, "InstanceService",
			"dungeon_loot:%s:%s" % [str(session.get("zone_id", "")), member],
			{"zone_id": str(session.get("zone_id", "")), "loot_rule": rule},
			member)


## What a room's shared drop will do, for a surface that must show it.
## {rule, source, party_id, members}; rule -1 means nothing was settled.
func dungeon_loot_rule_for(instance_id: String) -> Dictionary:
	var session: Dictionary = _dungeon_sessions.get(instance_id, {})
	if session.is_empty():
		return {"rule": -1, "source": "", "party_id": "", "members": []}
	return {
		"rule": int(session.get("loot_rule", -1)),
		"source": str(session.get("loot_rule_source", "")),
		"party_id": str(session.get("party_id", "")),
		"members": session.get("members", []),
	}


## The id a body answers to, or "" for a body with no id surface.
func _entity_id_of(entity) -> String:
	if entity == null:
		return ""
	if "entity_id" in entity:
		return str(entity.entity_id)
	return ""


## The backstops (owner point: dungeon boss rooms must not become
## hotels). AFK: an idler past the zone's kick window goes home.
## Dwell: a party past the zone's time limit (instance_time_limit,
## 0 = uncapped) ALL go home to the bind point and the session closes.
func _sweep_dungeon_sessions() -> void:
	var now: float = Time.get_unix_time_from_system()
	for instance_id in _dungeon_sessions.keys():
		var session: Dictionary = _dungeon_sessions[instance_id]
		var zone: ZoneData = ZoneManager.get_zone(str(session.get("zone_id", ""))) if ZoneManager != null else null
		var members: Array = session.get("members", [])
		var kicked: Array = []
		# AFK backstop (contract default 90 s; instance_afk_kick override).
		var window: float = InstanceContract.afk_kick_seconds(zone)
		if window > 0.0:
			for m in members.duplicate():
				var mid: String = str(m)
				var idle: float = now - float(session.get("activity", {}).get(mid, now))
				if idle > window:
					kicked.append(mid)
		# Dwell backstop (zone instance_time_limit > 0 only).
		if zone != null and "instance_time_limit" in zone and float(zone.instance_time_limit) > 0.0:
			if now - float(session.get("opened_at", now)) >= float(zone.instance_time_limit):
				for m in members:
					var mid: String = str(m)
					if not kicked.has(mid):
						kicked.append(mid)
		if kicked.is_empty():
			continue
		_return_members(kicked, zone, instance_id, _dungeon_sessions)
	for instance_id in _bout_sessions.keys():
		var session: Dictionary = _bout_sessions[instance_id]
		var zone: ZoneData = ZoneManager.get_zone(str(session.get("zone_id", ""))) if ZoneManager != null else null
		var members: Array = session.get("members", [])
		var kicked: Array = []
		var window: float = InstanceContract.afk_kick_seconds(zone)
		if window > 0.0:
			for m in members.duplicate():
				var mid: String = str(m)
				var idle: float = now - float(session.get("activity", {}).get(mid, now))
				if idle > window:
					kicked.append(mid)
		if zone != null and "instance_time_limit" in zone and float(zone.instance_time_limit) > 0.0:
			if now - float(session.get("opened_at", now)) >= float(zone.instance_time_limit):
				for m in members:
					var mid: String = str(m)
					if not kicked.has(mid):
						kicked.append(mid)
		if kicked.is_empty():
			continue
		_return_members(kicked, zone, instance_id, _bout_sessions)


## Return members HOME and book the departure.
##
## HOME IS WHERE THE BODY STOOD, not the zone's `bind_point`. A dungeon's bind
## point is a point of the ROOM's own plane (metres east/north of a shelf that
## stands 120 m under the world), so a globe body put there is tens of km off
## the shell: the live AFK return dropped a dungeon hero out of the sky at the
## bind. The door that moved the body in remembered its world home, and this
## door asks for it. A body with NO remembered home (a stub seated without ever
## standing in a world zone) keeps the planar bind answer, the only place its
## own frame can name.
##
## Also frees their seats in the ZoneManager instance roster -- the
## session book and the instance roster must agree, or a returned
## member's seat stays burned against capacity.
func _return_members(member_ids: Array, zone: ZoneData, instance_id: String, book: Dictionary) -> void:
	var session: Dictionary = book.get(instance_id, {})
	var members: Array = session.get("members", [])
	var bind: Vector3 = zone.bind_point if zone != null and "bind_point" in zone else Vector3.ZERO
	var return_map: Dictionary = {}
	for mid in member_ids:
		var sid: String = str(mid)
		members.erase(sid)
		var activity: Dictionary = session.get("activity", {})
		activity.erase(sid)
		var entity = _entity_by_id(sid)
		var went_home: bool = _restore_room_home(entity)
		if not went_home and entity != null and (entity is Node3D):
			(entity as Node3D).global_position = bind
		var back: Vector3 = bind
		if went_home and entity is Node3D:
			back = (entity as Node3D).global_position
		return_map[sid] = back
		# A return is an EXIT from the room, not only a seat release. The body
		# used to leave the roster while the tracker and the room frame stayed:
		# it kept the room's +Y as its up while standing at the bind over the
		# globe, which is the round-123 fall shape. ONE exit door drops both.
		if ZoneManager != null and entity != null \
				and str(ZoneManager.get_entity_zone_id(entity)) == instance_id:
			ZoneManager.entity_exit_zone(entity)
		_remove_instance_seat(entity, instance_id)
		_exit_room_scope(entity)
	if members.is_empty():
		book.erase(instance_id)
		# THE LAST MEMBER LEFT: the room is done. Stop its horde (the banner
		# hears horde_completed(false) and hides) and destroy the room, so its
		# slab and shell leave the tree. A rejoin then opens a FRESH room with
		# a fresh horde, not the old walls and the old banner. A bout takes the
		# bout teardown instead (BoutHostService.close_room + destroy).
		if _is_bout(instance_id):
			_close_empty_bout(instance_id)
		else:
			_close_room_instance(instance_id)
	else:
		session["members"] = members
		book[instance_id] = session
	if not return_map.is_empty():
		dungeon_return_requested.emit(return_map)
		GameLog.info("InstanceService: instance %s returned %d member(s) home" % [instance_id, return_map.size()])


## Drop one member from a dungeon session book (a voluntary exit). The stale
## AFK sweep must never return a body that already walked out.
func _forget_session_member(instance_id: String, member_id: String) -> void:
	for book in [_dungeon_sessions, _bout_sessions]:
		var session: Dictionary = book.get(instance_id, {})
		if session.is_empty():
			continue
		var members: Array = session.get("members", [])
		members.erase(member_id)
		(session.get("activity", {}) as Dictionary).erase(member_id)
		if members.is_empty():
			book.erase(instance_id)
		else:
			session["members"] = members
			book[instance_id] = session


## The last member left (AFK/dwell return): stop the room's horde and destroy
## the room. The horde stop sweeps its mobs and emits horde_completed(false),
## which is what hides the HUD banner; the destroy frees the slab and shell
## and despawns the room's boss. Silent when the room is already gone.
func _close_room_instance(instance_id: String) -> void:
	if instance_id == "" or ZoneManager == null:
		return
	if ZoneManager.get_instance(instance_id).is_empty():
		return
	var horde = get_node_or_null("/root/HordeEventService")
	if horde != null and horde.has_method("active_horde_in_zone") \
			and horde.has_method("stop_horde"):
		var hid: String = str(horde.active_horde_in_zone(instance_id))
		if hid != "":
			horde.stop_horde(hid, "room emptied")
	ZoneManager.destroy_instance(instance_id)


## Free the seat in the ZoneManager instance roster (ZoneManager has
## no removal API; the roster holds live entity refs).
func _remove_instance_seat(entity, instance_id: String) -> void:
	if ZoneManager == null or entity == null or instance_id == "":
		return
	var data: Dictionary = ZoneManager.get_instance(instance_id)
	if data.is_empty():
		return
	var players: Array = data.get("players", [])
	players.erase(entity)
	data["players"] = players


## Fight/room code pokes this for dungeon members (the AFK ledger).
func note_instance_activity(entity_id: String) -> void:
	for book in [_dungeon_sessions, _bout_sessions]:
		for instance_id in book:
			var session: Dictionary = book[instance_id]
			var members: Array = session.get("members", [])
			if members.has(entity_id):
				session["activity"][entity_id] = Time.get_unix_time_from_system()


func _open_dungeon_session(zone_id: String, instance_id: String, entity, party_ids: Array[String]) -> void:
	if instance_id == "":
		return
	var session: Dictionary = _dungeon_sessions.get(instance_id, {})
	if session.is_empty():
		session = {
			"zone_id": zone_id,
			"members": [],
			"opened_at": Time.get_unix_time_from_system(),
			"activity": {},
		}
		_dungeon_sessions[instance_id] = session
	var now: float = Time.get_unix_time_from_system()
	var all: Array = [entity.entity_id] if entity != null and "entity_id" in entity else []
	for pid in party_ids:
		all.append(str(pid))
	for sid in all:
		if not session["members"].has(sid):
			session["members"].append(sid)
		session["activity"][sid] = now
	dungeon_session_opened.emit(zone_id, instance_id, session["members"])
	GameLog.info("InstanceService: dungeon session open in %s (%d member(s))" % [instance_id, session["members"].size()])


## The bout book opens after the seat: a bout is a scene, but an idle body
## in it is still a body the AFK contract must return home.
func _open_bout_session(zone_id: String, instance_id: String, entity, party_ids: Array[String]) -> void:
	if instance_id == "":
		return
	var session: Dictionary = _bout_sessions.get(instance_id, {})
	if session.is_empty():
		session = {
			"zone_id": zone_id,
			"members": [],
			"opened_at": Time.get_unix_time_from_system(),
			"activity": {},
		}
		_bout_sessions[instance_id] = session
	var now: float = Time.get_unix_time_from_system()
	var all: Array = [entity.entity_id] if entity != null and "entity_id" in entity else []
	for pid in party_ids:
		all.append(str(pid))
	for sid in all:
		if not session["members"].has(sid):
			session["members"].append(sid)
		session["activity"][sid] = now
	GameLog.info("InstanceService: bout session open in %s (%d member(s))" % [instance_id, session["members"].size()])


## Probe/tool seam: age a session so the sweep can act headlessly.
func _age_dungeon_session(instance_id: String, seconds: float, idle_seconds: float = -1.0) -> void:
	var session: Dictionary = _dungeon_sessions.get(instance_id, {})
	if session.is_empty():
		return
	session["opened_at"] = float(session.get("opened_at", 0.0)) - seconds
	if idle_seconds >= 0.0:
		var now: float = Time.get_unix_time_from_system()
		var activity: Dictionary = session.get("activity", {})
		for key in activity.keys():
			activity[key] = now - idle_seconds
		session["activity"] = activity
	_dungeon_sessions[instance_id] = session


## Probe/tool seam for the bout book (the arena AFK leg).
func _age_bout_session(instance_id: String, seconds: float, idle_seconds: float = -1.0) -> void:
	var session: Dictionary = _bout_sessions.get(instance_id, {})
	if session.is_empty():
		return
	session["opened_at"] = float(session.get("opened_at", 0.0)) - seconds
	if idle_seconds >= 0.0:
		var now: float = Time.get_unix_time_from_system()
		var activity: Dictionary = session.get("activity", {})
		for key in activity.keys():
			activity[key] = now - idle_seconds
		session["activity"] = activity
	_bout_sessions[instance_id] = session


## One-shot re-read of the registry (after external instance churn).
func refresh_registry() -> void:
	_arena_dirty = true
	_rebuild_arena_registry()


## Force the routing target for a base zone (probe/tool seam).
func _force_instance(zone_id: String, instance_id: String) -> void:
	_forced_instance[zone_id] = instance_id
	_arena_zones[zone_id] = true


## Route a join to a room, or say WHY not. The refusal text is the LAW's own
## wording (ZoneManager.instance_refusal / SpawnService.instance_boss_refusal);
## this function never re-words a verdict it did not make.
func _route_instance(zone_id: String, entity, party_ids: Array[String]) -> Dictionary:
	if _forced_instance.has(zone_id):
		return {"instance_id": str(_forced_instance[zone_id]), "refusal": ""}
	if ZoneManager == null:
		return {"instance_id": "", "refusal": "no zone manager to route '%s'" % zone_id}
	if not party_ids.is_empty():
		# The owner of record is the party's AUTHORED leader, not whoever
		# happens to sit at index 0 of the caller's list.
		var leader: String = _party_leader_for(entity, party_ids)
		var routed: String = ZoneManager.get_or_create_party_instance(zone_id, leader, party_ids)
		if routed != "":
			var party_cleared := _cleared_refusal(routed)
			if party_cleared != "":
				return {"instance_id": routed, "refusal": party_cleared}
			return {"instance_id": routed, "refusal": ""}
	# Solo path (S9 contract): open joins land in THE live instance
	# for the base zone; when it is full the join is refused (the
	# caller queues) -- never silently open a second instance.
	var live: String = live_instance_id(zone_id)
	if live != "":
		# A cleared room has nothing left to open, and the room itself is the
		# authority on that (SpawnService names the hand that cleared it).
		var cleared := _cleared_refusal(live)
		if cleared != "":
			return {"instance_id": live, "refusal": cleared}
		return {"instance_id": live, "refusal": ""}
	var owner_id: String = str(entity.entity_id) if entity != null and "entity_id" in entity else ""
	# The split law's reason first, so a player learns WHY instead of spending
	# the owner's rate-limit token to hear the limiter (ZoneManager's create
	# consults the same law in the same order).
	if owner_id != "":
		var split := str(ZoneManager.instance_refusal(zone_id, owner_id)) \
			if ZoneManager.has_method("instance_refusal") else ""
		if split != "":
			return {"instance_id": "", "refusal": split}
	# QoS: instance creation is a rate-limited action (0.05/s per
	# owner in GameConfig). The requester is the owner of record so
	# a spamming player cannot churn instances; the limit was dead
	# code before this attribution (create_instance took no owner).
	if owner_id != "" and QoSService != null and not QoSService.rate_limit(owner_id, "instance"):
		GameLog.warn("InstanceService: instance creation rate-limited for %s" % owner_id)
		return {"instance_id": "", "refusal": "instance creation is rate-limited for '%s'; try again shortly" % owner_id}
	var made: String = ZoneManager.create_instance(zone_id)
	if made == "":
		return {"instance_id": "", "refusal": "could not open a room in '%s'" % zone_id}
	return {"instance_id": made, "refusal": ""}


## The party's leader id for routing, read from PartyService; the caller's
## first id is only a fallback for a body the service cannot resolve.
func _party_leader_for(entity, party_ids: Array[String]) -> String:
	var caller: String = str(entity.entity_id) if entity != null and "entity_id" in entity else ""
	var ps = get_node_or_null("/root/PartyService")
	if ps != null and ps.has_method("get_player_party") and caller != "":
		var party: Dictionary = ps.get_player_party(caller)
		var leader: String = str(party.get("leader_id", ""))
		if leader != "":
			return leader
	return str(party_ids[0]) if not party_ids.is_empty() else ""


## The cleared-room verdict, from the ONE owner of it (SpawnService reads
## ZoneManager's clear record and names the hand). Empty = not cleared.
func _cleared_refusal(instance_id: String) -> String:
	if instance_id == "":
		return ""
	var spawn = get_node_or_null("/root/SpawnService")
	if spawn == null or not spawn.has_method("instance_boss_refusal"):
		return ""
	return str(spawn.instance_boss_refusal(instance_id))


## Announce a refused join: one reason string, one typed signal, one toast.
func _refuse_join(entity, zone_id: String, reason: String, instance_id: String = "") -> Dictionary:
	var who: String = str(entity.entity_id) if entity != null and "entity_id" in entity else ""
	join_refused.emit(who, zone_id, reason)
	if who != "" and NotificationService != null and NotificationService.has_method("notify"):
		NotificationService.notify(
			NotifKind.INSTANCE_REFUSED, reason, "InstanceService",
			"instance_refused:%s:%s" % [who, zone_id],
			{"zone_id": zone_id, "reason": reason},
			who)
	return {"capacity_ok": false, "instance_id": instance_id, "refused": true, "reason": reason}


func _instance_started(data: Dictionary) -> bool:
	return bool(data.get("started", false))


func _entity_by_id(pid: String):
	if EntityService == null:
		return null
	return EntityService.get_entity(pid)
