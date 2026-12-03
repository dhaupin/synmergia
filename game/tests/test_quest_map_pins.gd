## test_quest_map_pins.gd - receipt: a quest objective reaches the maps.
##
## The disk's Q layer chip and the full map's type-3 quest markers had no
## producer before this round: the filter toggled an empty set. The one
## projection is core/world/quest_map_pins.gd.
##
##   P1. TALK/DELIVER -> the LIVE NPC body when one stands in the scene
##   P2. TALK with no body -> the authored placement (zone bind + offset)
##   P3. an unplaced zone (0,0,0) is NO pin, never the world origin
##   P4. EXPLORE -> the zone's bind point
##   P5. KILL with no body of that name is NO pin; with one it is that body
##   P6. COLLECT points at the quest's own door (turn-in NPC)
##   P7. a COMPLETE quest collapses to one turn-in pin
##   P8. pins_for reads the real QuestService book (accept -> pin appears)
##   P9. the minimap draws the pin, the Q chip hides it, an empty sync removes it
##   P10. the full map draws the same pin as a quest marker (type 3)
##
## Run: godot --headless --path game --script res://tests/test_quest_map_pins.gd
extends SceneTree


class FakeData extends Node:
	var zones: Dictionary = {}
	var npcs: Dictionary = {}

	func get_zone(id: String):
		return zones.get(id)

	func get_npc(id: String):
		return npcs.get(id)


class FakeBody extends Node3D:
	var entity_type: int = 0
	var entity_id: String = ""
	var display_name: String = ""
	var npc_data: Variant = null


var _fails: int = 0
var _checks: int = 0
var _pins: GDScript
var _QuestData: GDScript
var _es: Node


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
	_pins = load("res://core/world/quest_map_pins.gd")
	_QuestData = load("res://core/schemas/quest_data.gd")
	_es = root.get_node_or_null("EntityService")
	if _pins == null or _QuestData == null:
		push_error("FAIL: quest_map_pins.gd or quest_data.gd did not load")
		quit(1)
		return

	var data := FakeData.new()
	root.add_child(data)
	data.zones["zone_probe"] = {"bind_point": Vector3(100.0, 5.0, -20.0)}
	data.zones["zone_unplaced"] = {"bind_point": Vector3.ZERO}
	data.npcs["npc_probe_elder"] = {"zone_id": "zone_probe", "spawn_offset": Vector3(3.0, 0.0, 4.0)}
	data.npcs["npc_probe_lost"] = {"zone_id": "zone_unplaced", "spawn_offset": Vector3(1.0, 0.0, 1.0)}

	var quest = _make_quest()
	_check("the probe quest builds", quest != null)
	if quest == null:
		_finish(data)
		return

	# P2 / P3: authored placement, and a refusal when the zone is not placed.
	var authored := Vector3(103.0, 5.0, -16.0)
	var talk := _objective("talk_elder", _QuestData.ObjectiveType.TALK, "npc_probe_elder")
	var pin: Dictionary = _pins.resolve_objective(quest, talk, data)
	_check("TALK resolves to the authored placement (%s)" % str(pin.get("position")),
		pin.has("position") and (pin["position"] as Vector3).distance_to(authored) < 0.01)
	_check("the pin keeps the quest's identity", str(pin.get("quest_id", "")) == "quest_probe_pins"
		and str(pin.get("id", "")).begins_with(_pins.PIN_PREFIX))
	var lost: Dictionary = _pins.resolve_objective(quest, _objective("talk_lost", _QuestData.ObjectiveType.TALK, "npc_probe_lost"), data)
	_check("an unplaced zone yields NO pin (never the world origin)", lost.is_empty())

	# P1: a live body wins over the authored placement.
	var npcs_before: Dictionary = _es.get("_npcs").duplicate()
	var live := FakeBody.new()
	live.entity_type = 2
	live.entity_id = "probe_elder_body"
	live.display_name = "Village Elder"
	live.npc_data = {"id": "npc_probe_elder"}
	live.position = Vector3(7.0, 1.0, 2.0)
	root.add_child(live)
	_es.get("_npcs")["probe_elder_body"] = live
	var live_pin: Dictionary = _pins.resolve_objective(quest, talk, data)
	_check("TALK prefers the live NPC body (%s)" % str(live_pin.get("position")),
		live_pin.has("position") and (live_pin["position"] as Vector3).distance_to(Vector3(7.0, 1.0, 2.0)) < 0.01)

	# P5: KILL has no authored place -- no body, no pin; a body, that body.
	var kill := _objective("kill_wolves", _QuestData.ObjectiveType.KILL, "Wolf")
	var no_body: Dictionary = _pins.resolve_objective(quest, kill, data)
	_check("KILL with no body in the scene is NO pin", no_body.is_empty())
	var enemies_before: Dictionary = _es.get("_enemies").duplicate()
	var wolf := FakeBody.new()
	wolf.entity_type = 1
	wolf.entity_id = "probe_wolf"
	wolf.display_name = "Wolf"
	wolf.position = Vector3(60.0, 0.0, 0.0)
	root.add_child(wolf)
	_es.get("_enemies")["probe_wolf"] = wolf
	var kill_pin: Dictionary = _pins.resolve_objective(quest, kill, data)
	_check("KILL points at the live body carrying that name (%s)" % str(kill_pin.get("position")),
		kill_pin.has("position") and (kill_pin["position"] as Vector3).distance_to(Vector3(60.0, 0.0, 0.0)) < 0.01)

	# P4 / P6: a zone target is the zone; a placeless target is the door.
	var explore: Dictionary = _pins.resolve_objective(quest, _objective("explore_probe", _QuestData.ObjectiveType.EXPLORE, "zone_probe"), data)
	_check("EXPLORE resolves to the zone bind point (%s)" % str(explore.get("position")),
		explore.has("position") and (explore["position"] as Vector3).distance_to(Vector3(100.0, 5.0, -20.0)) < 0.01)
	var collect: Dictionary = _pins.resolve_objective(quest, _objective("collect_petals", _QuestData.ObjectiveType.COLLECT, "Moonpetal Flower"), data)
	_check("a placeless objective points at the quest's own door (%s)" % str(collect.get("position")),
		collect.has("position") and (collect["position"] as Vector3).distance_to(Vector3(7.0, 1.0, 2.0)) < 0.01)

	# P7: a COMPLETE quest is one turn-in pin.
	var turn_in: Dictionary = _pins.turn_in_pin(quest, data)
	_check("a completed quest collapses to one turn-in pin (%s)" % str(turn_in.get("position")),
		str(turn_in.get("kind", "")) == "turn_in" and turn_in.has("position"))

	# P8: the real QuestService book, end to end.
	var qs := root.get_node_or_null("QuestService")
	var pid := "probe_quest_map_pins"
	var accepted: bool = bool(qs.call("accept_quest", pid, "quest_wolves_hunt")) if qs != null else false
	_check("QuestService accepted quest_wolves_hunt for the probe", accepted)
	if accepted:
		_es.get("_enemies").erase("probe_wolf")
		var none: Array = _pins.pins_for(pid)
		var wolf_absent := true
		for p in none:
			if str(p.get("quest_id", "")) == "quest_wolves_hunt":
				wolf_absent = false
		_check("the real book invents no Wolf pin with no body", wolf_absent)
		_es.get("_enemies")["probe_wolf"] = wolf
		var real_pins: Array = _pins.pins_for(pid)
		var found := false
		for p in real_pins:
			if str(p.get("quest_id", "")) == "quest_wolves_hunt" \
					and (p.get("position", Vector3.ZERO) as Vector3).distance_to(Vector3(60.0, 0.0, 0.0)) < 0.01:
				found = true
		_check("the real book projects the kill pin at the Wolf body (%d pins)" % real_pins.size(), found)
		if not real_pins.is_empty():
			_check("the pin's label comes from QuestService.objective_text (%s)" % str(real_pins[0].get("label", "")),
				str(real_pins[0].get("label", "")).begins_with("Kill Wolf"))
		qs.call("abandon_quest", pid, "quest_wolves_hunt")

	# P11 / P12: the OTHER half of the layer -- givers of quests you can
	# still accept, one pin per giver.
	var offer_book: Array = [{"id": "quest_probe_pins", "data": quest}]
	var offers: Array = _pins.offer_pins("probe_player", data, offer_book)
	_check("a quest with a live giver yields ONE offer pin (%d)" % offers.size(), offers.size() == 1)
	var offer: Dictionary = offers[0] if offers.size() > 0 else {}
	_check("the offer shares the quest prefix, so one sweep covers both halves",
		str(offer.get("id", "")).begins_with(_pins.PIN_PREFIX))
	_check("the offer is keyed on the GIVER, not the quest",
		str(offer.get("id", "")) == _pins.PIN_PREFIX + _pins.OFFER_MARKER + "npc_probe_elder")
	var offer_pos: Variant = offer.get("position")
	_check("the giver body's place is the pin's place",
		offer_pos is Vector3 and (offer_pos as Vector3).distance_to(Vector3(7.0, 1.0, 2.0)) < 0.01)
	_check("the label names the giver, never a schema id (%s)" % str(offer.get("label", "")),
		str(offer.get("label", "")) == "Quest: Village Elder")
	_check("the offer pin reports its kind", str(offer.get("kind", "")) == "offer")
	var second = _make_quest()
	second.id = "quest_probe_second"
	var two_offers: Array = _pins.offer_pins("probe_player", data, [
		{"id": "quest_probe_pins", "data": quest},
		{"id": "quest_probe_second", "data": second},
	])
	_check("two quests from one giver are ONE pin", two_offers.size() == 1)
	if two_offers.size() == 1:
		_check("...and the label says how many (%s)" % str(two_offers[0].get("label", "")),
			str(two_offers[0].get("label", "")) == "2 quests: Village Elder")
		var listed: Variant = two_offers[0].get("quest_ids")
		_check("...and it lists both quest ids", listed is Array and (listed as Array).size() == 2)
	var lost_quest = _make_quest()
	lost_quest.id = "quest_probe_lost_offer"
	lost_quest.giver_npc_id = "npc_probe_lost"
	_check("a giver in an unplaced zone is NO pin",
		_pins.offer_pins("probe_player", data, [{"id": "quest_probe_lost_offer", "data": lost_quest}]).is_empty())
	var doorless = _make_quest()
	doorless.id = "quest_probe_doorless"
	doorless.giver_npc_id = ""
	_check("a quest with no giver has no door",
		_pins.offer_pins("probe_player", data, [{"id": "quest_probe_doorless", "data": doorless}]).is_empty())
	_check("no player, no offers", _pins.offer_pins("", data, offer_book).is_empty())

	# Restore the service books the stubs were wedged into.
	_es.get("_npcs").clear()
	for k in npcs_before:
		_es.get("_npcs")[k] = npcs_before[k]
	_es.get("_enemies").clear()
	for k in enemies_before:
		_es.get("_enemies")[k] = enemies_before[k]

	# P9: the disk draws the pin; the Q chip hides it; an empty sync removes it.
	var mm_script: GDScript = load("res://ui/components/minimap.gd")
	var mm_consts: Dictionary = mm_script.get_script_constant_map()
	var quest_kind: int = int(mm_consts.get("MARKER_QUEST", -1))
	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	mm.set_player_position(Vector3(20000.0, 0.0, 0.0))
	var sample := [{"id": "QUEST_quest_probe_pins_talk_elder", "position": Vector3(20000.0, 0.0, 200.0),
		"label": "Talk: Village Elder"},
		{"id": "QUEST_offer_npc_probe_elder", "position": Vector3(20000.0, 0.0, 210.0),
			"label": "Quest: Village Elder"}]
	mm.set_quest_pins(sample)
	var markers: Dictionary = mm.get("_entity_markers")
	var key := "QUEST_quest_probe_pins_talk_elder"
	_check("the minimap draws the quest pin as MARKER_QUEST (%d)" % quest_kind,
		markers.has(key) and int(markers[key].get("type", 0)) == quest_kind)
	if markers.has(key):
		mm.set("_show_quests", false)
		mm.call("_update_visible_markers")
		_check("the Q layer chip hides the pin", not (markers[key].get("marker") as Control).visible)
		mm.set("_show_quests", true)
		mm.call("_update_visible_markers")
		_check("the Q layer chip shows it again", (markers[key].get("marker") as Control).visible)
	mm.add_marker("WAYPOINT_keep", Vector3(20000.0, 0.0, 100.0), int(mm_consts.get("MARKER_WAYPOINT", 0)), "Keep")
	_check("the disk draws the giver's offer on the same layer",
		mm.get("_entity_markers").has("QUEST_offer_npc_probe_elder"))
	mm.set_quest_pins([])
	_check("an empty sync removes exactly the quest pins",
		not mm.get("_entity_markers").has(key)
		and not mm.get("_entity_markers").has("QUEST_offer_npc_probe_elder")
		and mm.get("_entity_markers").has("WAYPOINT_keep"))

	# P10: the full map draws the same pin as a quest marker.
	var wm_script: GDScript = load("res://ui/components/world_map.gd")
	var wm = wm_script.new()
	root.add_child(wm)
	await process_frame
	wm.set_quest_pins(sample)
	var wm_markers: Dictionary = wm.get("_entity_markers")
	_check("the full map draws the quest pin as type 3",
		wm_markers.has(key) and int(wm_markers[key].get("type", 0)) == 3)
	wm.set_quest_pins([])
	_check("the full map's empty sync removes it", not wm.get("_entity_markers").has(key))

	if mm != null and is_instance_valid(mm):
		mm.queue_free()
	if wm != null and is_instance_valid(wm):
		wm.queue_free()
	_finish(data)


func _make_quest():
	var quest = _QuestData.new()
	quest.id = "quest_probe_pins"
	quest.display_name = "Probe Quest"
	quest.giver_npc_id = "npc_probe_elder"
	quest.turn_in_npc_id = "npc_probe_elder"
	return quest


func _objective(id: String, kind: int, target: String) -> Dictionary:
	return {"id": id, "type": kind, "target": target, "required": 1, "current": 0, "completed": false}


func _finish(data) -> void:
	if data != null and is_instance_valid(data):
		data.queue_free()
	print("--- QUEST MAP PINS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
