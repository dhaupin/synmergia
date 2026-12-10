## test_world_anchor_pins.gd - receipt: the places a player BELONGS to reach
## the maps, and a gateway has ONE placement law.
##
## Before this round the disk's only non-entity pins were quests, your own
## house plot had no producer on either surface, a guildmate drew as an
## anonymous player, and the full map drew every untuned gateway at the world
## origin -- where _position_entity_markers HIDES it, so the gate simply
## vanished. The one projection is core/world/world_anchor_pins.gd.
##
##   A1. a placed zone resolves; an unplaced (0,0,0) or unknown zone refuses
##   A2. a gateway: authored position wins, untuned falls back to the zone
##       bind + approach, neither placement refuses (never the origin)
##   A3. house pins: owned plots only, at the plot center, "Home"
##   A4. a plot still at (0,0,0) is NO pin (no house at the planet's core)
##   A5. relation law: guildmate, stranger, self; party beats guild
##   A6. the disk draws the home pin as MARKER_HOUSE, the H chip hides it,
##       and an empty sync removes only HOME_ ids
##   A7. the full map draws it as MARKER_HOUSE and the Home stop hides it
##   A8. both surfaces place gateways through the shared law; the HUD polls
##       the anchor book to both; achievements carry no place to project
##
## Run: godot --headless --path game --script res://tests/test_world_anchor_pins.gd
extends SceneTree


## Stand-in zone source: the placement law takes its zone owner as a
## parameter, so the probe never depends on shipped zone placement.
class FakeZones extends Node:
	var zones: Dictionary = {}

	func get_zone(id: String):
		return zones.get(id)


## A body for the full map's classifier (it reads entity_type/entity_id).
class FakePlayer extends Node3D:
	var entity_type: int = 1
	var entity_id: String = ""
	var display_name: String = ""


var _fails: int = 0
var _checks: int = 0
var _pins: GDScript
var _housing: Node
var _guild_id: String = ""
var _party_id: String = ""


func _initialize() -> void:
	# Autoload-lag law: services and the child _ready pass live AFTER
	# _initialize, so the body runs deferred.
	_run.call_deferred()


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	_pins = load("res://core/world/world_anchor_pins.gd")
	if _pins == null:
		push_error("FAIL: world_anchor_pins.gd did not load")
		quit(1)
		return

	var zones := FakeZones.new()
	root.add_child(zones)
	zones.zones["z_placed"] = {"bind_point": Vector3(0.0, 1.0, -90.0)}
	zones.zones["z_unplaced"] = {"bind_point": Vector3.ZERO}

	# A1: zone placement.
	var placed: Variant = _pins.zone_position("z_placed", zones)
	_check("a placed zone resolves to its bind point",
		placed is Vector3 and (placed as Vector3).distance_to(Vector3(0.0, 1.0, -90.0)) < 0.001)
	_check("an unplaced zone (0,0,0) refuses",
		_pins.zone_position("z_unplaced", zones) == null)
	_check("an unknown zone refuses", _pins.zone_position("z_none", zones) == null)
	_check("an empty zone id refuses", _pins.zone_position("", zones) == null)

	# A2: the one gateway law.
	var authored: Variant = _pins.gateway_position(
		{"source_position": Vector3(9.0, 2.0, 4.0), "source_zone_id": "z_placed"}, zones)
	_check("an authored source_position wins",
		authored is Vector3 and (authored as Vector3).distance_to(Vector3(9.0, 2.0, 4.0)) < 0.001)
	var want_gate: Vector3 = Vector3(0.0, 1.0, -90.0) + _pins.APPROACH_OFFSET
	var fallback: Variant = _pins.gateway_position(
		{"source_position": Vector3.ZERO, "source_zone_id": "z_placed"}, zones)
	_check("an untuned gateway falls back to the zone bind + approach (%s)" % str(fallback),
		fallback is Vector3 and (fallback as Vector3).distance_to(want_gate) < 0.001)
	_check("a gateway with neither placement refuses",
		_pins.gateway_position({"source_position": Vector3.ZERO, "source_zone_id": "z_none"}, zones) == null)
	_check("a null gateway refuses", _pins.gateway_position(null, zones) == null)

	# A3 / A4: house plots.
	_housing = root.get_node_or_null("HousingService")
	_check("HousingService is up for the probe", _housing != null)
	if _housing != null:
		_housing.call("clear_test_state")
		_housing.call("register_test_plot", "anchor_home", "zone_starter_plains",
			"anchor_owner", Vector3(120.0, 5.0, -30.0))
		_housing.call("register_test_plot", "anchor_origin", "zone_starter_plains",
			"anchor_origin_owner", Vector3.ZERO)
		_housing.call("register_test_plot", "anchor_other", "zone_starter_plains",
			"anchor_other_owner", Vector3(10.0, 1.0, 10.0))
		var homes: Array = _pins.house_pins("anchor_owner")
		_check("an owned plot yields exactly ONE pin (the unplaced one refuses)", homes.size() == 1)
		var home: Dictionary = homes[0] if homes.size() > 0 else {}
		_check("the pin id carries the home prefix",
			str(home.get("id", "")).begins_with(_pins.HOME_PREFIX))
		var home_pos: Variant = home.get("position")
		_check("the pin sits at the registered plot center",
			home_pos is Vector3 and (home_pos as Vector3).distance_to(Vector3(120.0, 5.0, -30.0)) < 0.001)
		_check("the pin is labelled Home", str(home.get("label", "")) == "Home")
		_check("another body's plot is not yours",
			_pins.house_pins("anchor_other_owner").size() == 1)
		_check("a plot at the world origin is NO pin",
			_pins.house_pins("anchor_origin_owner").is_empty())
		_check("a body with no plot gets no pin", _pins.house_pins("nobody_probe").is_empty())

	# A5: who is this body to me?
	var guilds := root.get_node_or_null("GuildService")
	if guilds != null:
		_guild_id = str(guilds.call("create_guild", "AnchorKeepers", "ANC", "anchor_leader"))
	_check("a guild is created for the probe", _guild_id != "")
	if guilds != null and _guild_id != "":
		var player_guilds: Dictionary = guilds.get("_player_guilds")
		player_guilds["anchor_ally"] = _guild_id
		_check("a guildmate reads as RELATION_GUILD",
			_pins.player_relation("anchor_ally", "anchor_leader") == _pins.RELATION_GUILD)
		_check("a stranger reads as RELATION_PLAYER",
			_pins.player_relation("anchor_stranger", "anchor_leader") == _pins.RELATION_PLAYER)
		_check("the local body has no relation",
			_pins.player_relation("anchor_leader", "anchor_leader") == _pins.RELATION_NONE)
		_check("an empty id has no relation",
			_pins.player_relation("", "anchor_leader") == _pins.RELATION_NONE)
		var parties := root.get_node_or_null("PartyService")
		if parties != null:
			_party_id = str(parties.call("create_party", "anchor_leader"))
			var player_parties: Dictionary = parties.get("_player_parties")
			player_parties["anchor_ally"] = _party_id
			_check("a party beats a guild (same body, same guild)",
				_pins.player_relation("anchor_ally", "anchor_leader") == _pins.RELATION_PARTY)
			player_parties.erase("anchor_ally")

	# A6: the disk.
	var mm_script = load("res://ui/components/minimap.gd")
	var mm_consts: Dictionary = mm_script.get_script_constant_map()
	var house_type := int(mm_consts.get("MARKER_HOUSE", -1))
	var npc_type := int(mm_consts.get("MARKER_NPC", -2))
	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	mm.add_marker("live_npc", Vector3(5.0, 0.0, 0.0), npc_type, "N")
	mm.set_quest_pins([{"id": "QUEST_probe", "position": Vector3(1.0, 0.0, 0.0), "label": "q"}])
	mm.set_anchor_pins(_pins.house_pins("anchor_owner"))
	var mm_home: Dictionary = mm._entity_markers.get("HOME_anchor_home", {})
	_check("the disk draws the home pin as MARKER_HOUSE (%d)" % house_type,
		not mm_home.is_empty() and int(mm_home.get("type", -1)) == house_type)
	var chip: Node = mm.get_node_or_null("Panel/MapContainer/LayerToggles/Toggle_home")
	_check("the disk has an H layer chip", chip != null)
	_check("the layer state reports home", bool(mm.get_visible_markers().get("home", false)))
	var mm_marker: Variant = mm_home.get("marker")
	mm._on_layer_toggled("home", false)
	_check("the H chip hides the home pin",
		mm_marker != null and not bool(mm_marker.visible))
	mm._on_layer_toggled("home", true)
	_check("the H chip shows it again", mm_marker != null and bool(mm_marker.visible))
	mm.set_anchor_pins([])
	_check("an empty anchor sync removes the home pin", not mm._entity_markers.has("HOME_anchor_home"))
	_check("...and leaves a quest pin alone", mm._entity_markers.has("QUEST_probe"))
	_check("...and leaves a live entity marker alone", mm._entity_markers.has("live_npc"))

	# A7: the full map.
	var wm_script = load("res://ui/components/world_map.gd")
	var wm_house := int(wm_script.get_script_constant_map().get("MARKER_HOUSE", -1))
	var wm = wm_script.new()
	root.add_child(wm)
	await process_frame
	wm.set_anchor_pins([{"id": "HOME_anchor_home", "position": Vector3(30.0, 1.0, 30.0), "label": "Home"}])
	var wm_home: Dictionary = wm._entity_markers.get("HOME_anchor_home", {})
	_check("the full map draws the home pin as MARKER_HOUSE (%d)" % wm_house,
		not wm_home.is_empty() and int(wm_home.get("type", -1)) == wm_house)
	if not wm_home.is_empty() and wm_home.get("marker") != null:
		var wm_marker: Panel = wm_home["marker"]
		wm._apply_marker_visibility(wm_marker, wm_house, true)
		_check("the home layer shows the full-map pin", bool(wm_marker.visible))
		wm.toggle_home()
		wm._apply_marker_visibility(wm_marker, wm_house, true)
		_check("the Home stop hides the full-map pin", not bool(wm_marker.visible))
		wm.toggle_home()
		wm.set_anchor_pins([])
		_check("an empty anchor sync removes the full-map pin",
			not wm._entity_markers.has("HOME_anchor_home"))

	# A8: wiring and the deliberate absences.
	var mm_src := FileAccess.get_file_as_string("res://ui/components/minimap.gd")
	var wm_src := FileAccess.get_file_as_string("res://ui/components/world_map.gd")
	var hud_src := FileAccess.get_file_as_string("res://ui/hud/hud_integrator.gd")
	var ach_src := FileAccess.get_file_as_string("res://core/schemas/achievement_data.gd")
	_check("the disk places gateways through the shared book",
		mm_src.contains("WorldAnchorPins.gateway_pins"))
	_check("the full map places gateways through the shared book",
		wm_src.contains("WorldAnchorPins.gateway_pins"))
	_check("the disk classifies players through the shared relation law",
		mm_src.contains("WorldAnchorPins.player_relation"))
	_check("the HUD polls the anchor book once a second",
		hud_src.contains("_refresh_anchor_pins()"))
	_check("the HUD pushes anchors to BOTH surfaces",
		hud_src.count("set_anchor_pins") >= 2)
	_check("achievements carry no place to project",
		not ach_src.contains("zone_id") and not ach_src.contains("position"))

	# A9: the ONE gateway book (placement + atlas identity + refusals).
	var gateways: Array = [
		{"id": "gw_authored", "display_name": "Authored Gate",
			"source_position": Vector3(7.0, 2.0, 9.0), "source_zone_id": "z_none"},
		{"id": "gw_fallback", "display_name": "Fallback Gate",
			"source_position": Vector3.ZERO, "source_zone_id": "z_placed"},
		{"id": "gw_origin", "display_name": "Origin Gate",
			"source_position": Vector3.ZERO, "source_zone_id": "z_unplaced"},
		{"id": "gw_atlas", "display_name": "Atlas Gate Waypoint",
			"source_position": Vector3(4.0, 1.0, 4.0), "source_zone_id": "z_none"},
	]
	var landmarks: Array = [
		{"id": "lm_haven", "display_name": "Haven Shore", "gateway_id": "gw_atlas"},
		{"id": "lm_other", "display_name": "Somewhere Else", "gateway_id": ""},
	]
	var gate_pins: Array = _pins.pins_for_gateways(gateways, zones, landmarks)
	_check("three of four gateways have a place (the unplaced one refuses)",
		gate_pins.size() == 3)
	var by_gateway := {}
	for p in gate_pins:
		by_gateway[str(p.get("gateway_id", ""))] = p
	var authored_pin: Dictionary = by_gateway.get("gw_authored", {})
	_check("gateway pins carry travel's own prefix, not the atlas's namespace",
		str(authored_pin.get("id", "")).begins_with(_pins.GATE_PREFIX))
	var authored_pos: Variant = authored_pin.get("position")
	_check("an authored source_position wins",
		authored_pos is Vector3 and (authored_pos as Vector3).distance_to(Vector3(7.0, 2.0, 9.0)) < 0.001)
	var fallback_pin: Dictionary = by_gateway.get("gw_fallback", {})
	var fallback_pos: Variant = fallback_pin.get("position")
	_check("an untuned gateway falls back to the zone bind + approach",
		fallback_pos is Vector3 and (fallback_pos as Vector3).distance_to(want_gate) < 0.001)
	_check("an unplaced gateway is NO pin", not by_gateway.has("gw_origin"))
	var atlas_pin: Dictionary = by_gateway.get("gw_atlas", {})
	_check("the atlas names the gate it claims",
		str(atlas_pin.get("label", "")) == "Haven Shore")
	_check("the pin reports which landmark claims it",
		str(atlas_pin.get("atlas_landmark_id", "")) == "lm_haven")
	_check("a gateway no landmark claims keeps its own name",
		str(fallback_pin.get("label", "")) == "Fallback Gate")
	var unclaimed_pin: Dictionary = by_gateway.get("gw_authored", {})
	_check("an unclaimed gateway reports no atlas identity",
		str(unclaimed_pin.get("atlas_landmark_id", "")) == "")

	# A9b: the SHIPPED gateway catalog.
	var shipped: Array = _pins.gateway_pins()
	_check("the shipped gateway book has places (%d pins)" % shipped.size(),
		shipped.size() >= 7)
	var shipped_by_id := {}
	var shipped_origin := false
	for p in shipped:
		shipped_by_id[str(p.get("gateway_id", ""))] = p
		var sp: Variant = p.get("position")
		if sp is Vector3 and (sp as Vector3).length_squared() < 0.000001:
			shipped_origin = true
	_check("no shipped gateway pin sits at the origin", not shipped_origin)
	var shrine: Dictionary = shipped_by_id.get("ankh_village_shrine", {})
	_check("the village ankh shrine has a place", not shrine.is_empty())
	var dungeon: Dictionary = shipped_by_id.get("dungeon_forest_depths_entrance", {})
	_check("the dungeon entrance has a place", not dungeon.is_empty())
	var haven: Dictionary = shipped_by_id.get("waypoint_village_center", {})
	_check("the atlas names the Haven gate",
		str(haven.get("label", "")) == "Haven Shore")
	# The Capitol pier used to refuse here because its zone authored only a
	# floating-origin bind. Its stand point is now DERIVED from the zone's own
	# non-origin spawn points ((12,0,8) and (-12,0,8) -> (0,0,8)) and authored
	# on the record, so it names a place instead of binding the origin.
	var pier_pin: Dictionary = shipped_by_id.get("waypoint_capitol_pier", {})
	var pier_pos: Variant = pier_pin.get("position")
	_check("the Capitol pier names its place (derived from its zone's spawn points)",
		not pier_pin.is_empty() and pier_pos is Vector3
			and (pier_pos as Vector3).is_equal_approx(Vector3(0.0, 0.0, 8.0)))
	# Both of these are authored in `zone_starter_plains`, which used to bind
	# the origin (so both doors came back unplaced) and now binds the centroid
	# of its own non-origin spawn points (50,0,30) and (-30,0,50) -> (10,0,40).
	# A door with a source zone that names a place therefore names one too.
	for door_id in ["waypoint_island_dock", "waypoint_sun_pans"]:
		var door_pin: Dictionary = shipped_by_id.get(door_id, {})
		var door_pos: Variant = door_pin.get("position")
		var seat: Vector3 = Vector3(10.0, 0.0, 40.0) + Vector3(_pins.APPROACH_OFFSET)
		_check("...and so the plains' own doors (%s) name its seat at %s" % [door_id, str(door_pos)],
			not door_pin.is_empty() and door_pos is Vector3
				and (door_pos as Vector3).is_equal_approx(seat))

	# A10: the OTHER two "gate" families are not places, and both surfaces
	# read the one book instead of walking DataService themselves.
	var ward_src := FileAccess.get_file_as_string("res://core/schemas/ward_gate_data.gd")
	var rule_src := FileAccess.get_file_as_string("res://core/schemas/gate_rule_data.gd")
	var gateway_src := FileAccess.get_file_as_string("res://core/schemas/gateway_data.gd")
	_check("a ward gate (the admin keyring) carries no position",
		not ward_src.contains("@export var position"))
	_check("a ward gate carries no zone", not ward_src.contains("@export var zone_id"))
	_check("a security gate rule carries no position",
		not rule_src.contains("@export var position"))
	_check("a security gate rule carries no zone",
		not rule_src.contains("@export var zone_id"))
	_check("a gateway (travel) DOES carry its source placement",
		gateway_src.contains("@export var source_position"))
	_check("the disk no longer walks DataService.get_all_gateways itself",
		not mm_src.contains("get_all_gateways"))
	_check("the full map no longer walks DataService.get_all_gateways itself",
		not wm_src.contains("get_all_gateways"))
	_check("both surfaces read the one gateway book",
		mm_src.contains("WorldAnchorPins.gateway_pins")
		and wm_src.contains("WorldAnchorPins.gateway_pins"))
	_check("neither surface keys a gate in the atlas's namespace",
		not mm_src.contains("LANDMARK_gate_")
		and not wm_src.contains("LANDMARK_gate_"))

	# A11: the full map classifies bodies by the SAME relation law as the
	# disk, in its own numbering (the HUD used to hand it the disk's numbers
	# with a hardcoded 1, so a guildmate drew as a stranger).
	var mate := FakePlayer.new()
	mate.entity_type = Entity.EntityType.PLAYER
	mate.entity_id = "anchor_ally"
	mate.display_name = "Ally"
	root.add_child(mate)
	var wm_consts: Dictionary = wm_script.get_script_constant_map()
	var mate_guild: int = int(wm.call("marker_type_for", mate, "anchor_leader"))
	_check("a guildmate wears the crest on the full map (%d)" % mate_guild,
		mate_guild == int(wm_consts.get("MARKER_GUILD", -1)))
	var stranger := FakePlayer.new()
	stranger.entity_type = Entity.EntityType.PLAYER
	stranger.entity_id = "anchor_stranger_map"
	root.add_child(stranger)
	_check("a stranger is a plain player on the full map",
		int(wm.call("marker_type_for", stranger, "anchor_leader")) == 1)
	var npc_body := FakePlayer.new()
	npc_body.entity_type = Entity.EntityType.NPC
	root.add_child(npc_body)
	_check("an NPC is type 2", int(wm.call("marker_type_for", npc_body)) == 2)
	var enemy_body := FakePlayer.new()
	enemy_body.entity_type = Entity.EntityType.ENEMY
	root.add_child(enemy_body)
	_check("an enemy is type 4", int(wm.call("marker_type_for", enemy_body)) == 4)
	var party_map_service := root.get_node_or_null("PartyService")
	if party_map_service != null and _party_id != "":
		var party_book: Dictionary = party_map_service.get("_player_parties")
		party_book["anchor_ally"] = _party_id
		_check("a party mate wears the party colour, not the crest",
			int(wm.call("marker_type_for", mate, "anchor_leader")) == int(wm_consts.get("MARKER_PARTY", -1)))
		party_book.erase("anchor_ally")
	wm.add_marker("mate_probe", Vector3(20.0, 1.0, 20.0), mate_guild, "Ally")
	var mate_data: Dictionary = wm._entity_markers.get("mate_probe", {})
	var mate_marker: Variant = mate_data.get("marker")
	if mate_marker != null and is_instance_valid(mate_marker):
		wm.toggle_players()
		wm._apply_marker_visibility(mate_marker, mate_guild, true)
		_check("the player layer hides a guildmate marker when off", not bool(mate_marker.visible))
		wm.toggle_players()
	_check("the HUD hands the full map its OWN type, not the disk's",
		hud_src.contains("_world_map.call(\"marker_type_for\""))
	_check("...and no longer hardcodes type 1 for every player",
		not hud_src.contains("_world_map.add_marker(pid, pos, 1, label)"))
	for node in [mate, stranger, npc_body, enemy_body]:
		node.queue_free()

	_finish(zones, mm, wm, guilds)


func _finish(zones, mm, wm, guilds) -> void:
	if _housing != null and is_instance_valid(_housing):
		_housing.call("clear_test_state")
	if guilds != null and _guild_id != "":
		guilds.call("disband_guild", "anchor_leader")
	var parties := root.get_node_or_null("PartyService")
	if parties != null and _party_id != "":
		parties.call("disband_party", _party_id)
	for node in [mm, wm, zones]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	print("--- WORLD ANCHOR PINS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
