## WorldService - World state and gateway management
## Coordinates zones, gateways, day/night cycle, and world events
extends Node

const DictStore = preload("res://adapters/persistence/dict_store.gd")
## The ONE planar->surface conversion (round 84): the travel door places a body
## with the same law every data spawn uses, so a door cannot land where a spawn
## from the same record would not.
const ZoneSpawnerRef = preload("res://core/world/zone_spawner.gd")
const WorldRegistryScript = preload("res://core/frame/srv/world_registry.gd")
## A refusal is player feedback: the reason the LAW authored is what the
## player is told, so it rides the one notification pipeline (never a second
## copy of the wording, never a private widget).
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

# World time (in minutes, 0 = midnight)
var world_time_minutes: int = 0
var day_duration_minutes: int = 1440  # 24 hours real-time = 24 hours game-time

# Time multipliers for testing
var time_multiplier: float = 1.0

# Day/night cycle
var _current_time_of_day: String = "day"  # day, night, dawn, dusk

# Gateways (gateway_id -> GatewayData)
var _gateways: Dictionary = {}

# World events
var _active_events: Array[Dictionary] = []
var _event_templates: Dictionary = {}

# World seed for procedural generation
var world_seed: int = 0

# Event scheduler state
var _next_event_check: float = 0.0
var _event_check_interval: float = 30.0

# Gateway proximity cooldown (prevent signal spam)
var _gateway_cooldowns: Dictionary = {}  # player_id -> {gateway_id -> last_emit_time}
const _GATEWAY_COOLDOWN: float = 5.0  # 5 seconds between emissions

const _kv_prefix := "world:"
const _kv_events := "world:event:"

signal time_changed(time_of_day: String, hour: int)
signal day_changed(day_number: int)
signal gateway_activated(gateway_id: String, entity)
## A gateway the player stands at refused them. The reason is the authored
## GatewayData's own verdict text, so the prompt and the door cannot
## disagree about why a door will not open.
signal gateway_refused(gateway_id: String, entity, reason: String)
signal event_started(event_id: String, event_name: String)
signal event_ended(event_id: String, event_name: String)

# Gateway schema (renamed from GatewayData to avoid shadowing the
# global class_name GatewayData in core/schemas/gateway_data.gd)
class GatewayRecord:
	var id: String
	var display_name: String
	var position: Vector3
	var radius: float = 5.0
	var from_zone_id: String
	var to_zone_id: String
	var to_position: Vector3
	var required_level: int = 1
	var required_faction: String = ""
	var required_quest: String = ""
	var is_locked: bool = false
	var unlock_requirement: String = ""
	var activation_radius: float = 3.0
	## Authored gateway class (GatewayData.GatewayType: WAYPOINT=1,
	## SHIP=4, ...) forwarded from data/gateways/*.tres -- the walk-up
	## law reads it (a SHIP pin is a dock face; ad-hoc runtime
	## registrations use the default, teleport-as-before).
	var gateway_type: int = 4
	## True when the record binds a place (a respawn ankh, a ferry berth)
	## rather than being a travel door. Forwarded from the authored
	## GatewayData's `is_anchor`; an ad-hoc registration is a door unless
	## it says otherwise.
	var is_anchor: bool = false
	## The authored GatewayData this record was built from (null for an
	## ad-hoc runtime registration). Its `check_requirements` is the ONE
	## verdict on levels, party, gold and keys; this record's own fields
	## only carry what the map and the walk-up law need.
	var authored = null

	func can_use(entity) -> bool:
		if is_locked:
			return false
		if entity.level < required_level:
			return false
		if required_faction != "" and entity.faction_id != required_faction:
			return false
		return true

	## Where to go instead: the nearest door a body can actually use from the zone
	## it is standing in. ONE query -- the refusal surface, a future prompt and the
	## gate all ask this, so a suggestion can never disagree with the door law.
	## Returns the door or a `reason` naming why there is nothing to offer.
	func get_from_position() -> Vector3:
		return position


## Why this record refuses `entity`, or "" when it does not. Empty for
	## a record with no authored source: an ad-hoc registration keeps the
	## legacy can_use law and must not be refused by a law nobody authored.
	func requirement_refusal(entity) -> String:
		if authored == null or not authored.has_method("check_requirements"):
			return ""
		var verdict: Dictionary = authored.check_requirements(entity)
		if bool(verdict.get("can_use", true)):
			return ""
		return str(verdict.get("reason", "Requirements not met"))

	## Why this record's OWN fields refuse `entity`, or "". This is the
	## second half of the one verdict: can_use() answered the same three
	## questions with a bool, so a level-gated door refused in silence.
	func self_refusal(entity) -> String:
		if is_locked:
			return "This gateway is locked"
		if entity.level < required_level:
			return "Level %d required" % required_level
		if required_faction != "" and entity.faction_id != required_faction:
			return "Requires %s" % required_faction
		return ""

	## Why this record may not be walked through from `current_zone_id`,
	## or "". The place law: an anchor is not a door; a door leads to a
	## zone other than its own; and a door that names a source zone is
	## only usable from that zone. A record with no authored source (an
	## ad-hoc runtime registration -- a test harness, the portal builder
	## before a record exists) keeps the legacy law and travels from
	## anywhere; that is the pinned meaning, not a silent default.
	func place_refusal(current_zone_id: String) -> String:
		if is_anchor:
			return "'%s' is an anchor in '%s', not a travel door" % [id, from_zone_id]
		if from_zone_id != "" and to_zone_id != "" and from_zone_id == to_zone_id:
			return "'%s' leads to the zone it is in ('%s')" % [id, from_zone_id]
		if from_zone_id == "":
			return ""
		if current_zone_id == "":
			return "'%s' is in '%s' and this body stands in no zone" % [id, from_zone_id]
		if current_zone_id != from_zone_id:
			return "'%s' is in '%s'; you are in '%s'" % [id, from_zone_id, current_zone_id]
		return ""

	func get_destination() -> Dictionary:
		return {
			"zone_id": to_zone_id,
			"position": to_position
		}

func _ready() -> void:
	GameLog.info("WorldService: Ready")
	_load_gateways()
	_register_authored_gateways()
	_load_events()
	_setup_event_scheduler()

## Main tick loop - call every frame
func _process(delta: float) -> void:
	advance_time(delta)
	process_events(delta)
	_process_seamless_transitions()
	_check_gateway_proximity()
	_process_event_scheduler(delta)

## Initialize the world
func initialize_world() -> void:
	# Bind the canonical world's lattice seed BEFORE anything generates
	# from it (procedural chunks derive their content from world_seed).
	_bind_registry_seed()

	# Load all zones
	var zone_manager = ZoneManager
	if zone_manager:
		zone_manager.load_zones()

	# Load all factions
	var faction_manager = FactionManager
	if faction_manager:
		faction_manager.load_factions()

	# Spawn offering NPCs (NPCEntity with includes[])
	var spawn_service = SpawnService
	if spawn_service:
		spawn_service.spawn_all_offering_npcs()

	GameLog.info("WorldService: World initialized")

## Tick helper methods

## Setup event scheduler for periodic/random events
func _setup_event_scheduler() -> void:
	# Event templates define possible world events
	_event_templates = {
		"double_xp": {
			"name": "Double XP Weekend",
			"duration": 3600.0,  # 1 hour
			"min_interval": 7200.0,  # 2 hours between events
			"max_interval": 14400.0,  # 4 hours max
			"weight": 10,
			"time_restrictions": []  # Empty = any time
		},
		"double_loot": {
			"name": "Loot Festival",
			"duration": 1800.0,  # 30 minutes
			"min_interval": 10800.0,  # 3 hours
			"max_interval": 21600.0,  # 6 hours
			"weight": 5,
			"time_restrictions": []
		},
		"invasion": {
			"name": "Monster Invasion",
			"duration": 600.0,  # 10 minutes
			"min_interval": 1800.0,  # 30 minutes
			"max_interval": 3600.0,  # 1 hour
			"weight": 3,
			"time_restrictions": ["night"]
		}
	}

	# Initialize next event timers
	_next_event_check = 0.0
	_event_check_interval = 30.0  # Check every 30 seconds real-time

## Process seamless zone transitions via ZoneManager
func _process_seamless_transitions() -> void:
	var zone_manager = ZoneManager
	if zone_manager and zone_manager.has_method("process_seamless_transitions"):
		zone_manager.process_seamless_transitions()

## Check gateway proximity for all players and auto-trigger
func _check_gateway_proximity() -> void:
	var entity_service = EntityService
	if not entity_service:
		return

	var current_time = Time.get_ticks_msec() / 1000.0
	var players = entity_service.get_all_players()
	for player in players:
		if not is_instance_valid(player):
			continue
		# A player body between scenes has no position to be near anything.
		if not _has_world_position(player):
			continue

		var gateway = get_nearby_gateway(player)
		if gateway:
			# Check if player can use this gateway
			# A prompt the player cannot act on is a lie: the authored
			# requirements gate the prompt as well as the travel.
			if gateway.can_use(player) and gateway.requirement_refusal(player) == "":
				# Cooldown check to prevent signal spam
				var player_id = player.entity_id
				var gateway_id = gateway.id
				var last_emit = _gateway_cooldowns.get(player_id, {}).get(gateway_id, 0.0)
				if current_time - last_emit >= _GATEWAY_COOLDOWN:
					if not _gateway_cooldowns.has(player_id):
						_gateway_cooldowns[player_id] = {}
					_gateway_cooldowns[player_id][gateway_id] = current_time
					# Emit signal for UI/player to respond, or auto-trigger based on design
					# For now, emit signal so UI can show prompt
					gateway_activated.emit(gateway_id, player)
					GameLog.debug("WorldService: Player %s near gateway %s" % [player.display_name, gateway_id])

## Process event scheduler - randomly trigger world events
func _process_event_scheduler(delta: float) -> void:
	_next_event_check += delta
	if _next_event_check < _event_check_interval:
		return

	_next_event_check = 0.0

	# Don't spawn new events if too many active
	if _active_events.size() >= 3:
		return

	# Check each template for potential trigger
	var current_time = get_time_of_day()
	for event_id in _event_templates:
		if is_event_active(event_id):
			continue

		var template = _event_templates[event_id]

		# Check time restrictions
		if template.time_restrictions.size() > 0:
			if current_time not in template.time_restrictions:
				continue

		# Random chance based on weight (weight out of 100)
		var chance = template.weight * 0.01  # 10% base for weight 10
		if randf() < chance:
			start_event(event_id, template.duration)
			break  # Only start one event per check cycle

## Get current time of day string
func get_time_of_day() -> String:
	return _current_time_of_day

## Get current hour (0-23)
func get_current_hour() -> int:
	return (world_time_minutes / 60) % 24

## Get current day number (game day)
func get_current_day() -> int:
	return world_time_minutes / day_duration_minutes

## Set world time (for server start/load)
func set_world_time(minutes: int) -> void:
	world_time_minutes = clampi(minutes, 0, day_duration_minutes * 365)  # Cap at 1 year
	_update_time_of_day()

## Advance world time (call from _process)
func advance_time(delta: float) -> void:
	var old_day = get_current_day()
	world_time_minutes += int(delta * time_multiplier * 60.0 / 60.0)  # Convert to minutes

	# Cap at 1 year
	if world_time_minutes > day_duration_minutes * 365:
		world_time_minutes = day_duration_minutes * 365

	_update_time_of_day()

	var new_day = get_current_day()
	if new_day > old_day:
		day_changed.emit(new_day)

func _update_time_of_day() -> void:
	var hour = get_current_hour()
	var old_time = _current_time_of_day

	if hour >= 6 and hour < 8:
		_current_time_of_day = "dawn"
	elif hour >= 8 and hour < 18:
		_current_time_of_day = "day"
	elif hour >= 18 and hour < 20:
		_current_time_of_day = "dusk"
	else:
		_current_time_of_day = "night"

	if old_time != _current_time_of_day:
		time_changed.emit(_current_time_of_day, hour)

## Get daylight percentage (0.0 = midnight, 1.0 = noon)
func get_daylight_percentage() -> float:
	var hour = get_current_hour()
	var minute_in_hour = world_time_minutes % 60

	# Simple sine wave for daylight
	var day_minutes = hour * 60 + minute_in_hour
	var midday = 12 * 60  # 720 minutes

	var distance = abs(day_minutes - midday)
	var max_distance = 12 * 60  # 720 minutes

	return maxf(0.0, 1.0 - (float(distance) / float(max_distance)))

## Gateway management

## Register a gateway
func register_gateway(config: Dictionary) -> String:
	var gateway_id = "gateway_%s_to_%s" % [config.get("from_zone", ""), config.get("to_zone", "")]

	var gateway := GatewayRecord.new()
	gateway.id = gateway_id
	gateway.display_name = config.get("display_name", "Gateway")
	gateway.position = config.get("position", Vector3.ZERO)
	gateway.from_zone_id = config.get("from_zone", "")
	gateway.to_zone_id = config.get("to_zone", "")
	gateway.to_position = config.get("to_position", Vector3.ZERO)
	gateway.required_level = config.get("required_level", 1)
	gateway.required_faction = config.get("required_faction", "")
	gateway.required_quest = config.get("required_quest", "")
	gateway.is_locked = config.get("is_locked", false)
	gateway.unlock_requirement = config.get("unlock_requirement", "")
	gateway.radius = config.get("radius", 5.0)
	gateway.activation_radius = config.get("activation_radius", 3.0)
	gateway.gateway_type = config.get("gateway_type", 4)
	gateway.is_anchor = bool(config.get("is_anchor", false))

	_gateways[gateway_id] = gateway
	GameLog.debug("WorldService: Registered gateway %s" % gateway_id)
	return gateway_id

## Get gateway by ID
func get_gateway(gateway_id: String) -> GatewayRecord:
	return _gateways.get(gateway_id)

## Get all gateways in a zone
func get_zone_gateways(zone_id: String) -> Array:
	var results: Array = []
	for gateway in _gateways.values():
		if gateway.from_zone_id == zone_id:
			results.append(gateway)
	return results

## Get gateways at position
func get_gateways_at_position(position: Vector3, radius: float = 10.0) -> Array:
	var results: Array = []
	for gateway in _gateways.values():
		if gateway.position.distance_to(position) <= radius + gateway.radius:
			results.append(gateway)
	return results

## Use a gateway
## Tell the player WHY the door said no. The reason string is the law's own
## (place_refusal / requirement_refusal / self_refusal) -- this only carries
## it to the one notification pipeline, deduped per door per zone so a player
## standing at a closed door does not get a wall of identical toasts.
func _announce_refusal(gateway_id: String, entity, standing: String, reason: String,
		next_step: Dictionary = {}) -> void:
	var who: String = str(entity.entity_id) if entity != null and "entity_id" in entity else ""
	if who == "" or NotificationService == null or not NotificationService.has_method("notify"):
		return
	NotificationService.notify(
		NotifKind.GATEWAY_REFUSED, reason, "WorldService",
		"gateway_refused:%s:%s" % [gateway_id, standing],
		{"gateway_id": gateway_id, "zone_id": standing, "reason": reason},
		who)
	# The next step is a SECOND line with its own dedupe key: the refusal stays
	# the law's own sentence, and the offer cannot be mistaken for it. Empty
	# `next_step` means the refusal was about a requirement, not about place,
	# and there is nothing useful to suggest.
	if next_step.is_empty():
		return
	NotificationService.notify(
		NotifKind.GATEWAY_REFUSED, next_door_line(next_step), "WorldService",
		"gateway_next:%s:%s" % [gateway_id, standing],
		{"gateway_id": gateway_id, "zone_id": standing, "next": next_step},
		who)


## Where to go instead: the nearest door a body can actually use from the zone
## it is standing in. ONE query, so the refusal surface, a future prompt and the
## gate all ask the same thing instead of each keeping a copy of the filter.
## Excludes: the door that just refused, anchors, doors that go nowhere, doors
## that fail their own requirements, and doors in another zone.
func next_door_from(entity, standing_zone_id: String, refused_id: String = "") -> Dictionary:
	if standing_zone_id == "":
		return {"reason": "no door leads out of a body standing in no zone"}
	var body_position = null
	if entity != null and "global_position" in entity:
		body_position = entity.global_position
	var best = null
	var best_distance := INF
	for gateway_id in _gateways:
		var gateway = _gateways[gateway_id]
		if gateway == null or str(gateway_id) == refused_id:
			continue
		if gateway.is_anchor or gateway.from_zone_id != standing_zone_id:
			continue
		if gateway.to_zone_id == "" or gateway.to_zone_id == standing_zone_id:
			continue
		if gateway.place_refusal(standing_zone_id) != "":
			continue
		if gateway.requirement_refusal(entity) != "" or gateway.self_refusal(entity) != "":
			continue
		var distance := 0.0
		if body_position != null:
			distance = gateway.position.distance_to(body_position)
		if distance < best_distance:
			best = gateway
			best_distance = distance
	if best == null:
		return {"reason": "no door leads out of '%s'" % standing_zone_id}
	return {
		"door_id": best.id,
		"zone_id": best.to_zone_id,
		"display_name": best.display_name,
		"distance_m": snappedf(best_distance, 0.01),
	}


## The sentence a player reads for that answer. Kept beside the query so the
## wording and the law ship together; the surface only prints it.
static func next_door_line(answer: Dictionary) -> String:
	var door := str(answer.get("door_id", ""))
	if door == "":
		return str(answer.get("reason", ""))
	return "door '%s' is here -- use it to reach '%s'" % [door, str(answer.get("zone_id", ""))]


func use_gateway(gateway_id: String, entity) -> Dictionary:
	var gateway = _gateways.get(gateway_id)
	if gateway == null:
		return {}

	# The authored requirements (level, party, gold, key item, faction rank)
	# used to be read by nobody: every field a designer authored here was
	# decoration, so a key-gated door opened for a player with no key. This
	# is the door, so this is where the verdict is honoured -- and it is
	# asked BEFORE can_use(), because can_use() only knows locked/level/
	# faction and used to return a silent {} for those: a level refusal
	# with no reason, no signal, and nothing for a prompt to display.
	# The place law, ahead of the requirement verdict: a door has to be the
	# one you are standing at, and it has to lead somewhere. Until now any
	# caller could walk through `waypoint_sun_pans` from the wrong island --
	# its authored `source_zone_id` was read by nothing.
	var zone_manager = ZoneManager
	var standing := ""
	if zone_manager != null and zone_manager.has_method("get_entity_zone_id"):
		standing = str(zone_manager.get_entity_zone_id(entity))
	var place_refusal: String = gateway.place_refusal(standing)
	if place_refusal != "":
		gateway_refused.emit(gateway_id, entity, place_refusal)
		GameLog.info("WorldService: %s refused gateway %s: %s" % [
			entity.display_name, gateway_id, place_refusal])
		var next_step: Dictionary = next_door_from(entity, standing, gateway_id)
		_announce_refusal(gateway_id, entity, standing, place_refusal, next_step)
		return {"refused": true, "reason": place_refusal, "next": next_step}

	var refusal: String = gateway.requirement_refusal(entity)
	if refusal == "":
		refusal = gateway.self_refusal(entity)
	if refusal != "":
		gateway_refused.emit(gateway_id, entity, refusal)
		GameLog.info("WorldService: %s refused gateway %s: %s" % [
			entity.display_name, gateway_id, refusal])
		_announce_refusal(gateway_id, entity, standing, refusal)
		return {"refused": true, "reason": refusal}

	# Enter destination zone. Lazy-load zone defs when the destination
	# is unknown (direct scene runs and headless boots skip
	# initialize_world, same on-demand pattern as world_playable).
	# Without this the player teleports but stays zone-less -- and the
	# seamless detector can re-claim them into an overlapping source
	# zone, bouncing them right back out of the dungeon.
	#
	# The LANDING is resolved BEFORE the body leaves: a door that cannot place
	# the body must refuse from where the body stands, not strand it zoneless.
	var destination = gateway.get_destination()
	var dest_zone = zone_manager.get_zone(destination.zone_id)
	if dest_zone == null and zone_manager.has_method("load_zones"):
		zone_manager.load_zones()
		dest_zone = zone_manager.get_zone(destination.zone_id)

	# A DOOR INTO AN INSTANCED ROOM OPENS THE ROOM, not the bare zone. Entering
	# the zone record alone left the hero on the globe: the village still drew
	# and the room's floor, boss and horde never opened. The Rooms panel presses
	# InstanceService.join_dungeon (or join_bout); the doorway uses that same
	# front door. The place and requirement verdicts above stay the gateway's.
	if dest_zone != null and "is_instanced" in dest_zone and bool(dest_zone.is_instanced):
		return _use_instanced_gateway(gateway_id, gateway, entity, dest_zone, standing)

	# Move to destination. An authored destination of the world ORIGIN is not a
	# point in the destination zone: every shipped zone disc contains the
	# origin, so the hero landed wherever the claim rule pointed (measured: a
	# waypoint to zone_gull_island tracked the hero as zone_village_center
	# 0.2 s later). A door that NAMES a zone lands at that zone's seat.
	var seat_fallback := Vector3.ZERO
	if dest_zone != null:
		seat_fallback = zone_manager.zone_seat(dest_zone)
	var landing: Dictionary = _landing_point(dest_zone, Vector3(destination.position), seat_fallback, gateway_id)
	var place_text := str(landing.get("refusal", ""))
	if place_text != "":
		gateway_refused.emit(gateway_id, entity, place_text)
		GameLog.warn("WorldService: %s" % place_text)
		_announce_refusal(gateway_id, entity, standing, place_text)
		return {"refused": true, "reason": place_text}
	var landed: Vector3 = landing.get("position", Vector3.ZERO)

	# Exit current zone (the place law above already resolved the manager)
	if zone_manager:
		zone_manager.entity_exit_zone(entity)

	entity.global_position = landed

	if dest_zone:
		zone_manager.entity_enter_zone(entity, dest_zone)
		# The ONE containment door: a globe landing is judged by ground ARC,
		# not by its height above the planet centre (round 75).
		if not zone_manager.holds_position(dest_zone, landed):
			GameLog.warn("WorldService: gateway %s lands at %s, outside its destination zone '%s'; the door still names that zone" % [
				gateway_id, str(landed), destination.zone_id])

	gateway_activated.emit(gateway_id, entity)
	EventHub.entity_teleported.emit(entity, gateway.position, landed)

	GameLog.debug("WorldService: %s used gateway %s to %s" % [entity.display_name, gateway_id, destination.zone_id])
	return {"zone_id": destination.zone_id, "position": landed}


## Open the room behind an instanced destination through InstanceService, the
## same door the Rooms panel presses. InstanceService still owns the zone's
## entry verdict, the room capacity and the seat. Returns the same refusal and
## travel shapes as use_gateway, plus the room's instance_id on success.
func _use_instanced_gateway(gateway_id: String, gateway, entity, dest_zone, standing: String) -> Dictionary:
	var zone_id: String = str(dest_zone.id)
	var ins = get_node_or_null("/root/InstanceService")
	if ins == null:
		return _refuse_instanced_gateway(gateway_id, entity, standing,
			"no instance service to open '%s'" % zone_id)
	var kind: String = str(ins.zone_kind(zone_id)) if ins.has_method("zone_kind") else ""
	var verdict: String = ""
	if ins.has_method("join_refusal_for"):
		verdict = str(ins.join_refusal_for(zone_id, entity))
	var joined: Dictionary = {}
	if verdict == "":
		if kind == "dungeon":
			joined = ins.join_dungeon(entity, zone_id)
		elif kind == "bout" and ins.has_method("join_bout"):
			joined = ins.join_bout(entity, zone_id)
		else:
			verdict = "'%s' cannot be entered through this doorway" % str(dest_zone.display_name)
	if verdict == "" and joined.is_empty():
		verdict = "'%s' took no one" % str(dest_zone.display_name)
	if verdict == "" and not bool(joined.get("capacity_ok", false)):
		verdict = str(joined.get("reason", ""))
		if verdict == "":
			verdict = "'%s' has no seat free" % str(dest_zone.display_name)
	if verdict != "":
		return _refuse_instanced_gateway(gateway_id, entity, standing, verdict)
	var landed: Vector3 = entity.global_position if entity is Node3D else Vector3.ZERO
	gateway_activated.emit(gateway_id, entity)
	EventHub.entity_teleported.emit(entity, gateway.position, landed)
	var instance_id: String = str(joined.get("instance_id", ""))
	GameLog.debug("WorldService: %s used gateway %s to %s (instance %s)" % [
		entity.display_name, gateway_id, zone_id, instance_id])
	return {"zone_id": zone_id, "position": landed, "instance_id": instance_id}


func _refuse_instanced_gateway(gateway_id: String, entity, standing: String, reason: String) -> Dictionary:
	gateway_refused.emit(gateway_id, entity, reason)
	GameLog.info("WorldService: %s refused gateway %s: %s" % [entity.display_name, gateway_id, reason])
	_announce_refusal(gateway_id, entity, standing, reason)
	return {"refused": true, "reason": reason}


## PLANAR -> GLOBE for a door's destination (round 84).
##
## `destination_position` is authored in METRES of the destination zone's own
## tangent plane. This door used to assign those metres to `global_position` as
## WORLD metres, so every waypoint landed near the planet's core: a door to the
## capitol landed at (0,0,8), 31,415.9 m of arc from the capitol's own seat dir
## (pi x R, the antipode).
##
## A GLOBE zone is one that authors `zone_seat_dir` -- the same discriminator
## `ZoneData.contains_surface` uses -- and its landing goes through the SAME law
## every data spawn uses, `ZoneSpawner.planar_to_surface`, so a door lands where
## a body spawned from the same record stands. An INSTANCED room authors no
## seat dir and keeps its planar answer: its geometry is a flat room, not a
## shell. An authored origin means "the zone's seat", and that seat is itself
## planar, so it takes the same conversion.
##
## Returns {position: Vector3}, or {refusal: String}: a door that cannot place a
## body refuses by name and never falls back to the frame origin.
func _landing_point(dest_zone, planar: Vector3, seat_fallback: Vector3, gateway_id: String) -> Dictionary:
	if dest_zone == null:
		return {"refusal": "door '%s' names no zone that exists" % gateway_id}
	var seat_dir: Vector3 = dest_zone.zone_seat_dir
	var flat: Vector3 = planar
	if flat.is_zero_approx():
		flat = seat_fallback
	if seat_dir.length_squared() < 0.25:
		# A planar room (a dungeon floor, a bout room): metres are metres.
		if flat.is_zero_approx():
			return {"refusal": "door '%s' has no place to stand in '%s'" % [gateway_id, str(dest_zone.id)]}
		return {"position": flat}
	var radius: float = ZoneSpawnerRef.world_radius()
	var landed: Vector3 = ZoneSpawnerRef.planar_to_surface(flat, seat_dir.normalized() * radius, radius)
	if landed.is_zero_approx():
		return {"refusal": "door '%s' cannot place a body in '%s'" % [gateway_id, str(dest_zone.id)]}
	return {"position": landed}

## Lock/unlock gateway
func set_gateway_locked(gateway_id: String, locked: bool) -> void:
	var gateway = _gateways.get(gateway_id)
	if gateway:
		gateway.is_locked = locked
		GameLog.info("WorldService: Gateway %s %s" % [gateway_id, "locked" if locked else "unlocked"])

## Does this entity have a WORLD position to measure proximity against?
##
## A body between scenes is still valid and still registered -- created for the
## next screen, or unparented while a transition runs -- so `is_instance_valid`
## is the wrong test for "is it in the world". Reading global_position on it is
## an engine error (`Condition "!is_inside_tree()" is true`) printed every frame
## by the proximity scan, which is what buried play_full_flow's real transition
## bug. Proximity is a question about the world, so a body with no world
## transform is near nothing: refuse before any transform read.
func _has_world_position(entity) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	if not (entity is Node3D):
		GameLog.debug("WorldService: gateway proximity asked about a non-body (%s)" % str(entity))
		return false
	if not (entity as Node3D).is_inside_tree():
		return false
	return true

## Check gateway proximity and return usable gateways
func get_nearby_gateway(entity) -> GatewayRecord:
	var zone_manager = ZoneManager
	if zone_manager == null:
		return null
	if not _has_world_position(entity):
		return null

	var zone_id = zone_manager.get_entity_zone_id(entity)
	var gateways = get_zone_gateways(zone_id)

	for gateway in gateways:
		if gateway.position.distance_to(entity.global_position) <= gateway.activation_radius:
			if gateway.can_use(entity):
				return gateway

	return null

## World events

## Start a world event
func start_event(event_id: String, duration_seconds: float, message: String = "") -> void:
	if _active_events.any(func(e): return e.get("id") == event_id):
		return  # Already active

	var event := {
		"id": event_id,
		"name": event_id,
		"duration": duration_seconds,
		"remaining": duration_seconds,
		"started_at": Time.get_ticks_msec()
	}

	_active_events.append(event)
	_persist_events()

	# Apply event effects
	_apply_event_effects(event_id, true)

	event_started.emit(event_id, event_id)
	GameLog.info("WorldService: Event started: %s" % event_id)

	# Notify players
	var notification_service = NotificationService
	if notification_service:
		if message == "":
			message = "WORLD EVENT: %s has begun!" % event_id
		notification_service.broadcast_server(
			message,
			NotificationService.NotificationType.WORLD_EVENT,
			NotificationService.Priority.HIGH,
			NotificationService.DisplayLocation.CENTER_SCREEN,
			NotificationService.SoundType.NOTIFICATION,
			{"event_id": event_id, "duration": duration_seconds}
		)

## End an event
func end_event(event_id: String, message: String = "") -> void:
	var event_index = _active_events.find(_active_events.filter(func(e): return e.get("id") == event_id).pop_at(0))
	if event_index >= 0:
		var event = _active_events[event_index]
		_active_events.remove_at(event_index)
		_persist_events()

		# Remove event effects
		_apply_event_effects(event_id, false)

		event_ended.emit(event_id, event.get("name", event_id))
		GameLog.info("WorldService: Event ended: %s" % event_id)

		# Notify players
		var notification_service = NotificationService
		if notification_service:
			if message == "":
				message = "WORLD EVENT: %s has ended." % event_id
			notification_service.broadcast_server(
				message,
				NotificationService.NotificationType.WORLD_EVENT,
				NotificationService.Priority.NORMAL,
				NotificationService.DisplayLocation.CENTER_SCREEN,
				NotificationService.SoundType.NOTIFICATION,
				{"event_id": event_id}
			)

## Check if event is active
func is_event_active(event_id: String) -> bool:
	return _active_events.any(func(e): return e.get("id") == event_id)

## Process events (call from _process)
func process_events(delta: float) -> void:
	var events_to_end: Array[String] = []

	for event in _active_events:
		event["remaining"] -= delta
		if event["remaining"] <= 0:
			events_to_end.append(event["id"])

	for event_id in events_to_end:
		end_event(event_id)

## Get active events
func get_active_events() -> Array[Dictionary]:
	return _active_events

func _apply_event_effects(event_id: String, is_start: bool) -> void:
	# Event-specific effects
	match event_id:
		"double_xp":
			# Could modify XP multipliers
			pass
		"double_loot":
			# Could modify loot multipliers
			pass
		"invasion":
			# Could spawn more enemies
			var spawn_service = SpawnService
			if spawn_service:
				for zone_id in spawn_service._spawn_points:
					spawn_service.set_spawn_multiplier(zone_id, 2.0 if is_start else 1.0)

## Procedural world (seed-based)

## Generate world from seed
func generate_world_from_seed(seed_value: int) -> void:
	world_seed = seed_value
	seed(seed_value)
	GameLog.info("WorldService: Generating world from seed %d" % seed_value)
	# Zone generation would happen here
	# For now, we assume zones are pre-defined

## Bind the canonical world's lattice seed at boot: WorldRegistry
## derives every world's 32-byte seed from the committed universe
## constant through the nesting path ("main" under the universe root)
## -- same bytes on every install, forever. The first 8 bytes become
## WorldService.world_seed, the domain input for procedural chunk
## generation (chunk content is DERIVED from it, never stored, so the
## committed constant reveals no content -- the S16.1 width law).
## Idempotent and failure-safe: a missing lattice leaves world_seed
## untouched.
func _bind_registry_seed() -> void:
	var registry = WorldRegistryScript.new()
	registry.load_worlds()
	var seed_bytes: PackedByteArray = registry.world_seed("main")
	if seed_bytes.size() < 8:
		GameLog.warn("WorldService: lattice seed unavailable; chunk domain seed unchanged")
		return
	var seed_int: int = seed_bytes.decode_s64(0)
	if world_seed == seed_int:
		return
	generate_world_from_seed(seed_int)

## Get seeded random value
func get_seeded_random(range_max: int) -> int:
	return randi() % range_max

## == Procedural chunks -- RETIRED ==========================================
## The planar floor(pos/100) chunk generator is gone: it was the Phase 6
## prefetch target and nothing else read its records. Chunk-addressed
## content now lives in the canonical prop layer (core/frame/geometry/
## prop_chunk.gd + core/world/prop_layer.gd), derived per viewer from the
## world seed with no server-side chunk bookkeeping.
## Find path between zones using ZoneManager neighbor graph (BFS) or NSC-9 spatial adjacency.
## Returns array of zone IDs representing the path, or empty array if no path found.
func find_zone_path(from_zone_id: String, to_zone_id: String) -> Array[String]:
	if from_zone_id == to_zone_id:
		return [from_zone_id]

	var zone_manager = ZoneManager
	if zone_manager == null:
		GameLog.warn("WorldService: ZoneManager not available for pathfinding")
		return []

	# Check for direct gateway connection first
	var gateways = get_zone_gateways(from_zone_id)
	for gateway in gateways:
		if gateway.to_zone_id == to_zone_id:
			return [from_zone_id, to_zone_id]

	# Use ZoneManager's registered neighbor graph (BFS)
	var path: Array[String] = _bfs_zone_path(zone_manager, from_zone_id, to_zone_id)
	if not path.is_empty():
		return path

	# Fallback: NSC-9 spatial adjacency via SpatialFragmenter
	path = _nsc9_spatial_path(zone_manager, from_zone_id, to_zone_id)
	if not path.is_empty():
		return path

	# No path found
	GameLog.debug("WorldService: No zone path found from %s to %s" % [from_zone_id, to_zone_id])
	return []


## BFS pathfinding on ZoneManager's registered neighbor graph
func _bfs_zone_path(zone_manager, from_zone_id: String, to_zone_id: String) -> Array[String]:
	var visited: Dictionary = {}
	var queue: Array = [[from_zone_id]]  # Queue of paths
	visited[from_zone_id] = true

	while not queue.is_empty():
		var current_path: Array[String] = queue.pop_at(0)
		var current_id: String = current_path[-1]

		if current_id == to_zone_id:
			return current_path

		var neighbors: Array = zone_manager.get_neighboring_zones(current_id)
		for neighbor in neighbors:
			var neighbor_id: String = neighbor.id
			if not visited.has(neighbor_id):
				visited[neighbor_id] = true
				var new_path: Array[String] = current_path.duplicate()
				new_path.append(neighbor_id)
				queue.append(new_path)

	return []


## NSC-9 spatial pathfinding: find path through zones sharing spatial ancestry
func _nsc9_spatial_path(zone_manager, from_zone_id: String, to_zone_id: String) -> Array[String]:
	# Get spatial addresses for both zones
	var from_addr: int = zone_manager.get_zone_spatial_address(from_zone_id)
	var to_addr: int = zone_manager.get_zone_spatial_address(to_zone_id)
	if from_addr == 0 or to_addr == 0:
		return []

	# Get the spatial fragmenter instance (via a public method if needed)
	# We'll access it via the bridge which is also available
	var spatial_fragmenter = null
	if zone_manager.has_method("get_spatial_fragmenter"):
		spatial_fragmenter = zone_manager.get_spatial_fragmenter()
	elif zone_manager.has_method("_get_spatial_fragmenter"):
		spatial_fragmenter = zone_manager._get_spatial_fragmenter()

	if spatial_fragmenter == null:
		return []

	# Check if they share a common ancestor (spatially connected)
	var common_ancestor: int = spatial_fragmenter.find_common_ancestor([from_addr, to_addr])
	if common_ancestor == 0:
		return []

	# Find intermediate zones that bridge the spatial path
	# We look for zones whose addresses are ancestors/descendants of the common ancestor
	var candidate_zones: Array[String] = []
	var all_zones: Array = zone_manager.get_all_zones()
	for zone in all_zones:
		if zone.id == from_zone_id or zone.id == to_zone_id:
			continue
		if zone.is_instanced:
			continue

		var zone_addr: int = zone_manager.get_zone_spatial_address(zone.id)
		if zone_addr == 0:
			continue

		# Zone is on the spatial path if it's an ancestor of from or to,
		# or a descendant of the common ancestor
		if spatial_fragmenter.is_ancestor(zone_addr, from_addr) or spatial_fragmenter.is_ancestor(zone_addr, to_addr) or \
			spatial_fragmenter.is_ancestor(common_ancestor, zone_addr):
			candidate_zones.append(zone.id)

	# Simple greedy path: from -> candidates (sorted by depth) -> to
	if candidate_zones.is_empty():
		# Direct spatial connection
		return [from_zone_id, to_zone_id]

	# Sort candidates by depth (shallowest first = larger regions first)
	candidate_zones.sort_custom(func(a_id, b_id):
		var a_addr = zone_manager.get_zone_spatial_address(a_id)
		var b_addr = zone_manager.get_zone_spatial_address(b_id)
		var a_depth = spatial_fragmenter.get_depth(a_addr)
		var b_depth = spatial_fragmenter.get_depth(b_addr)
		return a_depth < b_depth
	)

	var path: Array[String] = [from_zone_id]
	for candidate_id in candidate_zones:
		path.append(candidate_id)
	path.append(to_zone_id)

	return path

## == Persistence ============================================================

func _load_gateways() -> void:
	var store := DictStore.new()
	_gateways = {}
	var loaded: Dictionary = store.load_prefix(_kv_prefix + "gateway:")
	for key in loaded:
		var gateway_id = key.substr(_kv_prefix.length() + 8)
		_gateways[gateway_id] = loaded[key]

func _persist_gateway(gateway_id: String) -> void:
	var store := DictStore.new()
	if _gateways.has(gateway_id):
		store.set_kv(_kv_prefix + "gateway:" + gateway_id, _gateways[gateway_id])
	else:
		store.erase(_kv_prefix + "gateway:" + gateway_id)

## Authoring-to-world seam (S16.10): every SHIP/waypoint .tres in
## data/gateways/ becomes a live GatewayRecord so proximity law (the
## auto-trigger walk-over AND the player's E-interact dock seam) sees
## the authored pins. No recorded keys were loaded here before -- the
## SHIP pins existed as data truth but had NO world presence, which is
## why the moor dock could only open through Old Brack's fence.
## Authored .tres ids register verbatim (waypoint_strait_moor, ...);
## runtime ad-hoc registrations keep the gateway_%s_to_%s shape. An
## authored id that was already persistence-loaded is skipped, so
## player-unlocked waypoint states survive.
func _register_authored_gateways() -> void:
	var scan := preload("res://core/frame/srv/resource_scan.gd").list_resources("res://data/gateways")
	var registered := 0
	for p in scan:
		var g := load(p)
		if g == null or not "id" in g:
			continue
		var gid := str(g.id)
		if gid.is_empty() or _gateways.has(gid):
			continue
		var rec := GatewayRecord.new()
		rec.id = gid
		rec.display_name = str(g.display_name)
		rec.position = Vector3(g.source_position)
		rec.from_zone_id = str(g.source_zone_id)
		rec.to_zone_id = str(g.destination_zone_id)
		rec.to_position = Vector3(g.destination_position)
		rec.required_level = int(g.min_level)
		rec.is_locked = false
		# SHIP/WAYPOINT types share the waypoint radius; a generous
		# dock radius means a water-adjacent player can reach the face.
		rec.radius = 6.0
		rec.activation_radius = 7.0
		rec.gateway_type = int(g.gateway_type)
		rec.is_anchor = bool(g.get("is_anchor"))
		rec.authored = g
		_gateways[gid] = rec
		registered += 1
	if registered > 0:
		GameLog.info("WorldService: registered %d authored gateways (the pins are IN the world)" % registered)

func _load_events() -> void:
	var store := DictStore.new()
	_active_events = []
	var loaded: Dictionary = store.load_prefix(_kv_events)
	for key in loaded:
		var events = loaded[key]
		if events is Array:
			for ev in events:
				_active_events.append(ev)

func _persist_events() -> void:
	var store := DictStore.new()
	if _active_events.is_empty():
		store.erase(_kv_events + "active")
	else:
		store.set_kv(_kv_events + "active", _active_events)
