## WorldAnchorPins - the ONE projection for the places a player BELONGS to.
##
## The map rework gave the disk a layer chip per system and the full map a
## dozen marker kinds, but only quests ever got a producer (core/world/
## quest_map_pins.gd). Two systems with a real world anchor still had none,
## and one already drew with a second placement law:
##
##   HOUSES      HousingService registers a plot at a world center. The plot
##               you OWN was invisible on every surface, so "where is my
##               house" had no answer except walking into it.
##   GUILDS      A guild owns no hall, but its MEMBERS stand somewhere. The
##               disk drew a guildmate as an anonymous player, so the one
##               friendly body you could not recognise was your own guild.
##   GATES       Both surfaces already drew gateways, each with its own
##               placement law: the disk fell back to the zone bind point,
##               the full map kept the authored (0,0,0) and then hid every
##               marker at the origin -- so an untuned gate was invisible
##               on the map. One law lives here now; both call it.
##
## The other two "gate" families are NOT places, and never become pins:
##   data/gates/           WardGateData -- the admin keyring (role 0 + the
##                         Skywarden ledger + token items). A permission
##                         lock, owned by WardGateService.
##   data/security/gates/  GateRuleData -- rolling-window flood rules, owned
##                         by GateService. A rate policy.
## Neither carries a position or a zone, so drawing one would put "The
## Wardens' Keyring" at the planet's core -- and advertise an admin gate on
## a player map. Only GatewayData (data/gateways/) is spatial, and this is
## its one book: the disk and the full map both read gateway_pins().
##
## Deliberately absent:
##   ACHIEVEMENTS have no place (AchievementData carries category and
##   target_type, no zone or position), so there is nothing to project but
##   an invented point.
##   GUILD TERRITORIES are the other spatial form of a guild, and they are
##   NOT here: a territory's member zones still author bind_point = (0,0,0),
##   the LOCAL floating-origin frame this file places things in. A territory
##   does reach a map now, but as a PLANET-CHART point derived from the atlas
##   (core/world/region_pins.gd), because `dir * radius` and a body position
##   are two frames. One frame per projector keeps the surfaces honest.
##
## Static and autoload-free at parse time: every service is looked up through
## the SceneTree at call time, so a headless probe can hand in its own zone
## source and a HUD booted without HousingService simply gets [].
extends RefCounted

## Pin ids start with this so a surface removes exactly its own set on the
## next sync and can never sweep a live entity marker.
const HOME_PREFIX: String = "HOME_"

## Gateway pins used to be keyed "LANDMARK_gate_<id>" by both surfaces --
## the ATLAS's namespace, which is how a travel point and a named place
## ended up with two names. Travel owns its own prefix now.
const GATE_PREFIX: String = "GATE_"

## Every world point is a direction on a globe, so two markers at the same
## bind point land on top of each other. This is the one nudge the disk
## already used for gateways, shared here so a gate or a holding never
## hides under the town marker at the same spot.
const APPROACH_OFFSET: Vector3 = Vector3(0.0, 0.0, 6.0)

## A 180 px disk readout is one line; a player does not own forty houses.
const MAX_HOME_PINS: int = 8

## Who another body is to the local player. The surfaces own their marker
## numbering; this is the classification both agree on.
const RELATION_NONE: int = 0
const RELATION_PARTY: int = 1
const RELATION_GUILD: int = 2
const RELATION_PLAYER: int = 3


## Pins for the local body (the only player a HUD draws for).
static func pins_for_local_player() -> Array:
	var pid := local_player_id()
	if pid == "":
		return []
	return pins_for(pid)


static func local_player_id() -> String:
	var pm := _service("PlayerManager")
	if pm != null and pm.has_method("get_local_player_id"):
		return str(pm.call("get_local_player_id"))
	return ""


static func pins_for(player_id: String) -> Array:
	var pins: Array = []
	if player_id == "":
		return pins
	pins.append_array(house_pins(player_id))
	return pins


## Every plot the player OWNS, at its registered center. A plot whose center
## is still (0,0,0) has never been placed on the globe -- pinning it would
## put "Home" at the planet's core (the same refusal the quest pins make).
static func house_pins(player_id: String) -> Array:
	var pins: Array = []
	if player_id == "":
		return pins
	var housing := _service("HousingService")
	if housing == null or not housing.has_method("get_plots_for_player"):
		return pins
	for plot_v in housing.call("get_plots_for_player", player_id):
		if not (plot_v is Dictionary):
			continue
		var plot: Dictionary = plot_v
		var plot_id := str(plot.get("id", ""))
		if plot_id == "":
			continue
		var center: Variant = plot.get("center")
		if not (center is Vector3):
			continue
		var placed: Vector3 = center
		if placed.length_squared() < 0.000001:
			continue
		pins.append({
			"id": HOME_PREFIX + plot_id,
			"plot_id": plot_id,
			"zone_id": str(plot.get("zone_id", "")),
			"label": "Home",
			"position": placed,
			"kind": "house",
		})
		if pins.size() >= MAX_HOME_PINS:
			break
	return pins


## PARTY beats GUILD: a guildmate in your party is a party member, and the
## party layer already owns that dot. RELATION_NONE means "no opinion"
## (an empty id, or the local body itself).
static func player_relation(entity_id: String, local_id: String = "") -> int:
	if entity_id == "":
		return RELATION_NONE
	var self_id := local_id
	if self_id == "":
		self_id = local_player_id()
	if self_id == "" or entity_id == self_id:
		return RELATION_NONE
	var party := _service("PartyService")
	if party != null and party.has_method("get_player_party"):
		var mine: Variant = party.call("get_player_party", self_id)
		var theirs: Variant = party.call("get_player_party", entity_id)
		if mine is Dictionary and theirs is Dictionary:
			var my_party := str((mine as Dictionary).get("id", ""))
			if my_party != "" and my_party == str((theirs as Dictionary).get("id", "")):
				return RELATION_PARTY
	var guilds := _service("GuildService")
	if guilds != null and guilds.has_method("get_player_guild"):
		var my_guild: Variant = guilds.call("get_player_guild", self_id)
		var their_guild: Variant = guilds.call("get_player_guild", entity_id)
		if my_guild is Dictionary and their_guild is Dictionary:
			var my_guild_id := str((my_guild as Dictionary).get("id", ""))
			if my_guild_id != "" and my_guild_id == str((their_guild as Dictionary).get("id", "")):
				return RELATION_GUILD
	return RELATION_PLAYER


## ONE gateway placement law. The authored source_position wins; an unplaced
## gateway (0,0,0 is the authored default) resolves to its source zone's
## bind point plus the approach offset, and a gateway with neither has no
## place -- it is skipped, never drawn at the world origin.
static func gateway_position(gateway, zones: Node = null) -> Variant:
	if gateway == null:
		return null
	if "source_position" in gateway:
		var authored: Variant = gateway.get("source_position")
		if authored is Vector3 and (authored as Vector3).length_squared() > 0.000001:
			return authored
	var bind: Variant = zone_position(str(gateway.get("source_zone_id")), zones)
	if bind == null:
		return null
	return (bind as Vector3) + APPROACH_OFFSET


## A zone's placement, or null when it has none. (0,0,0) is the authored
## default for a zone nobody has placed yet, so it refuses rather than
## pinning the world origin.
static func zone_position(zone_id: String, zones: Node = null) -> Variant:
	if zone_id == "":
		return null
	var zone: Variant = _zone_data(zone_id, zones)
	if zone == null:
		return null
	var bind: Variant = zone.get("bind_point")
	if not (bind is Vector3):
		return null
	var placed: Vector3 = bind
	if placed.length_squared() < 0.000001:
		return null
	return placed


## Where a zone's own authored data says a body may STAND, or a named
## refusal. `bind_point` is the authored answer and wins whenever it is not
## the floating origin; a zone that never authored one but does author
## non-origin `spawn_points` has its stand point DERIVED as their centroid,
## because those points are the zone's own statement of where bodies belong.
## `zone_position` still refuses a (0,0,0) bind on purpose -- that is the
## "nobody has placed this zone" default -- so this is the caller that decides
## to look further, not a second placement law.
##
## The Capitol pier needed this: its zone authored boundaries and spawn points
## and nothing else, so the pier could name no place while the zone plainly
## knew two.
static func zone_stand_point(zone) -> Dictionary:
	if zone == null or not ("id" in zone):
		return {"position": Vector3.ZERO, "refusal": "no zone record"}
	var zone_id := str(zone.id)
	if "bind_point" in zone:
		var bind: Variant = zone.get("bind_point")
		if bind is Vector3 and (bind as Vector3).length_squared() > 0.000001:
			return {"position": bind, "refusal": ""}
	var sum := Vector3.ZERO
	var seats := 0
	if "spawn_points" in zone:
		var points: Variant = zone.get("spawn_points")
		if points is Array:
			for point in points:
				if point is Vector3 and (point as Vector3).length_squared() > 0.000001:
					sum += point
					seats += 1
	if seats == 0:
		return {
			"position": Vector3.ZERO,
			"refusal": "zone '%s' authors no non-origin bind point and no non-origin spawn point, so it has no place a body can stand" % zone_id,
		}
	var centroid: Vector3 = sum / float(seats)
	if centroid.length_squared() < 0.000001:
		# Symmetric points can cancel; a place at the origin is the one answer
		# this law must never give, so it refuses instead of rounding to zero.
		return {
			"position": Vector3.ZERO,
			"refusal": "zone '%s' authors %d non-origin spawn point(s) whose centroid is the origin" % [zone_id, seats],
		}
	return {"position": centroid, "refusal": ""}


## The ONE gateway book: every placed GatewayData as a pin.
##
## Two surfaces used to walk DataService.get_all_gateways() themselves and
## had already drifted: the disk filtered to the current zone id and renamed
## the gate from the atlas ("Haven Shore"), while the full map drew every
## zone and kept the gateway's own label ("Village Center Waypoint"). One
## law now, and one name. The atlas is IDENTITY: a gateway its landmark
## names keeps that landmark's display name and reports which landmark it
## is, so a surface that already drew the atlas marker can skip the second
## dot instead of inventing its own rule for it.
static func gateway_pins() -> Array:
	var data := _service("DataService")
	if data == null:
		return []
	var gateways: Array = []
	if data.has_method("get_all_gateways"):
		gateways = _as_array(data.call("get_all_gateways"))
	var landmarks: Array = []
	if data.has_method("get_all_landmarks"):
		landmarks = _as_array(data.call("get_all_landmarks"))
	return pins_for_gateways(gateways, null, landmarks)


## Pure form, for the probe (and for a caller with its own books).
static func pins_for_gateways(gateways: Array, zones: Node = null, landmarks: Array = []) -> Array:
	var atlas_by_gateway := {}
	for lm in landmarks:
		# A landmark record is a LandmarkData today; the probe hands plain
		# dictionaries, so the read goes through the duck-typed field.
		if lm == null or not ("gateway_id" in lm):
			continue
		var claimed := str(lm.get("gateway_id"))
		if claimed == "" or atlas_by_gateway.has(claimed):
			continue
		atlas_by_gateway[claimed] = {
			"id": str(lm.get("id")),
			"label": str(lm.get("display_name")),
		}
	var pins: Array = []
	for gateway in gateways:
		if gateway == null:
			continue
		var placed: Variant = gateway_position(gateway, zones)
		if placed == null:
			continue
		var gateway_id := str(gateway.get("id")) if "id" in gateway else ""
		if gateway_id == "":
			continue
		var label := ""
		var atlas_id := ""
		if atlas_by_gateway.has(gateway_id):
			var atlas: Dictionary = atlas_by_gateway[gateway_id]
			label = str(atlas.get("label", ""))
			atlas_id = str(atlas.get("id", ""))
		else:
			label = str(gateway.get("display_name")) if "display_name" in gateway else ""
		if label == "":
			label = gateway_id
		pins.append({
			"id": GATE_PREFIX + gateway_id,
			"gateway_id": gateway_id,
			"label": label,
			"position": placed,
			"zone_id": str(gateway.get("source_zone_id")) if "source_zone_id" in gateway else "",
			"kind": "gateway",
			"atlas_landmark_id": atlas_id,
		})
	return pins


## One book shape for a Variant (a Dictionary today; an Array is legal too).
static func _as_array(book: Variant) -> Array:
	if book is Array:
		return book
	if book is Dictionary:
		return (book as Dictionary).values()
	return []


## Runtime placement authority is ZoneManager; a data-only probe (or a boot
## without the manager) falls through to DataService. One of them owns a
## zone's placement -- never a literal copy here.
static func _zone_data(zone_id: String, zones: Node = null) -> Variant:
	var source: Node = zones
	if source == null:
		source = _service("ZoneManager")
	if source != null and source.has_method("get_zone"):
		var zone: Variant = source.call("get_zone", zone_id)
		if zone != null:
			return zone
	var data := _service("DataService")
	if data != null and data.has_method("get_zone"):
		return data.call("get_zone", zone_id)
	return null


static func _service(autoload_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(autoload_name))
