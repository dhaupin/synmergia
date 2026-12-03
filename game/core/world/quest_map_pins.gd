## QuestMapPins - the ONE projection from a quest objective to a world pin.
##
## The minimap has carried a Q layer chip and a MARKER_QUEST glyph since
## the map rework, but nothing ever produced a quest marker: the filter
## and the glyph were a promise with no sender, so the layer toggled an
## empty set. This module is the sender, and it is shared: the disk and
## the full map both read THIS book. Two resolvers ("where is the elder"
## answered once per surface) is exactly how the two maps drift apart.
##
## The module is static and autoload-free at parse time -- every service
## is looked up through the SceneTree at call time, so a headless probe
## can hand in stand-in data and a HUD booted without QuestService simply
## gets [].
##
## RESOLUTION LAW (objective -> position), first hit wins:
##   TALK / DELIVER  -> the LIVE NPC body (exact). With no body in the
##                      scene, the NPCData placement (zone bind point +
##                      spawn_offset) -- approximate, and only when the
##                      zone is actually placed.
##   EXPLORE         -> the zone's bind point. Unplaced (0,0,0) = no pin:
##                      a zone with no placement is not at the origin.
##   KILL            -> the nearest live body carrying that display_name.
##                      A kill target has no authored place, so no body
##                      in the scene means NO pin, never a guess.
##   anything else   -> the quest's own door (turn-in NPC, else giver):
##                      a collect/craft objective has no place, but the
##                      quest you turn it in at does.
##   COMPLETE quest  -> one turn-in pin.
##
## THE OTHER HALF OF A QUEST MAP is work you have not taken yet. A quest
## you can accept has a GIVER, and that giver is a body or an authored
## placement -- the same two-step TALK already uses. `offer_pins` turns
## QuestService.get_available_quests into one pin per GIVER (a board of
## four quests from one elder is one "!", not four stacked on a 180 px
## disk), so the layer answers "who has work" as well as "where do I go".
##
## Pin ids all start with PIN_PREFIX so a surface can remove exactly the
## quest set on the next sync without touching a live entity marker.
extends RefCounted

const QuestData = preload("res://core/schemas/quest_data.gd")

const PIN_PREFIX: String = "QUEST_"

## The giver-side pins carry this inside the quest prefix, so one sync and
## one sweep cover both halves of the layer (an offer and an objective can
## never outlive each other).
const OFFER_MARKER: String = "offer_"

## A 180 px disk and one readout line do not need twenty pins. The nearest
## MAX_PINS by range win; the journal still lists every objective.
const MAX_PINS: int = 12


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


## Pins for one player's quest map: the objectives of the quests they HOLD
## (IN_PROGRESS where they resolve, a COMPLETE one at its turn-in) plus the
## givers of the quests they can still ACCEPT. A player with an empty book
## and three offers still gets a Q layer -- the old early return made the
## "work available" half unreachable by construction.
static func pins_for(player_id: String) -> Array:
	if player_id == "":
		return []
	var data := _service("DataService")
	var pins: Array = []
	var quests := _service("QuestService")
	if quests != null and quests.has_method("get_player_quests"):
		var book: Dictionary = quests.call("get_player_quests", player_id)
		for quest_id in book:
			var entry_v: Variant = book[quest_id]
			if not (entry_v is Dictionary):
				continue
			var entry: Dictionary = entry_v
			var quest := _quest_for(str(quest_id), entry, data)
			if quest == null:
				continue
			var state := int(entry.get("state", QuestData.QuestState.LOCKED))
			if state == QuestData.QuestState.COMPLETE:
				var turn_in := turn_in_pin(quest, data)
				if not turn_in.is_empty():
					pins.append(turn_in)
				continue
			if state != QuestData.QuestState.IN_PROGRESS:
				continue
			for obj in entry.get("objectives", []):
				if not (obj is Dictionary):
					continue
				if bool((obj as Dictionary).get("completed", false)):
					continue
				var pin := resolve_objective(quest, obj, data)
				if not pin.is_empty():
					pins.append(pin)
	pins.append_array(offer_pins(player_id, data))
	return _cap(pins, local_position())


## Givers of the quests this player can accept, ONE pin per giver.
## `available` is QuestService's book (or a probe's stand-in); passing null
## asks the service. A quest with no authored giver has no door and is
## skipped, and a giver whose zone is still (0,0,0) refuses like every
## other unpinned place in this module.
static func offer_pins(player_id: String, data: Node = null, available: Variant = null) -> Array:
	if player_id == "":
		return []
	var book: Variant = available
	if book == null:
		var quests := _service("QuestService")
		if quests == null or not quests.has_method("get_available_quests"):
			return []
		book = quests.call("get_available_quests", player_id)
	if not (book is Array):
		return []
	var ds := data
	if ds == null:
		ds = _service("DataService")
	var by_giver := {}
	var order: Array = []
	for entry_v in book:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v
		var quest := _quest_for(str(entry.get("id", "")), entry, ds)
		if quest == null:
			continue
		var giver := str(quest.giver_npc_id)
		if giver == "":
			continue
		if not by_giver.has(giver):
			by_giver[giver] = []
			order.append(giver)
		(by_giver[giver] as Array).append(str(quest.id))
	var pins: Array = []
	for giver in order:
		var quest_ids: Array = by_giver[giver]
		var pos: Variant = _npc_position(giver, ds)
		if pos == null:
			continue
		var giver_name := _npc_name(giver, ds)
		var label := "Quest: %s" % giver_name
		if quest_ids.size() > 1:
			label = "%d quests: %s" % [quest_ids.size(), giver_name]
		pins.append({
			"id": "%s%s%s" % [PIN_PREFIX, OFFER_MARKER, giver],
			"npc_id": giver,
			"label": label,
			"position": pos,
			"kind": "offer",
			"quest_ids": quest_ids,
			"count": quest_ids.size(),
		})
	return pins


## One objective -> one pin ({} when the target has no honest place).
## Public so a probe can assert the law without a live quest book.
static func resolve_objective(quest: QuestData, objective: Dictionary, data: Node) -> Dictionary:
	if quest == null:
		return {}
	var kind := int(objective.get("type", QuestData.ObjectiveType.KILL))
	var target := str(objective.get("target", ""))
	var pos: Variant = _position_for(kind, target, quest, data)
	if pos == null:
		return {}
	var objective_id := str(objective.get("id", ""))
	return {
		"id": "%s%s_%s" % [PIN_PREFIX, str(quest.id), objective_id],
		"quest_id": str(quest.id),
		"quest_name": str(quest.display_name),
		"objective_id": objective_id,
		"type": kind,
		"target": target,
		"label": _objective_label(kind, target, objective),
		"position": pos,
		"kind": "objective",
	}


## The completed quest's one remaining place: where it is handed in.
static func turn_in_pin(quest: QuestData, data: Node) -> Dictionary:
	if quest == null:
		return {}
	var pos: Variant = _npc_position(_door_npc_id(quest), data)
	if pos == null:
		return {}
	return {
		"id": "%s%s_turn_in" % [PIN_PREFIX, str(quest.id)],
		"quest_id": str(quest.id),
		"quest_name": str(quest.display_name),
		"objective_id": "turn_in",
		"type": QuestData.ObjectiveType.TALK,
		"target": _door_npc_id(quest),
		"label": "Turn in: %s" % str(quest.display_name),
		"position": pos,
		"kind": "turn_in",
	}


## The human line the readout shows. QuestService.objective_text owns the
## rendering (the journal reads the same function), so the pin can never
## describe an objective differently from the quest log.
static func _objective_label(kind: int, target: String, objective: Dictionary) -> String:
	var quests := _service("QuestService")
	if quests != null and quests.has_method("objective_text"):
		return str(quests.call("objective_text", kind, target,
			int(objective.get("current", 0)), int(objective.get("required", 1))))
	return target if target != "" else "Objective"


static func _position_for(kind: int, target: String, quest: QuestData, data: Node) -> Variant:
	match kind:
		QuestData.ObjectiveType.TALK, QuestData.ObjectiveType.DELIVER:
			return _npc_position(target, data)
		QuestData.ObjectiveType.EXPLORE:
			return _zone_position(target, data)
		QuestData.ObjectiveType.KILL:
			return _enemy_position(target)
	# COLLECT / CRAFT / USE_ITEM / ESCORT / DEFEND / REACH_LEVEL / ... have
	# no authored place. The quest's door is the honest pin.
	return _npc_position(_door_npc_id(quest), data)


static func _door_npc_id(quest: QuestData) -> String:
	var npc_id := str(quest.turn_in_npc_id)
	return npc_id if npc_id != "" else str(quest.giver_npc_id)


## LIVE BODY FIRST: an NPC is where it stands, not where it was authored.
## The authored fallback (zone bind point + spawn_offset) is labelled as
## an approximation by construction -- an unplaced zone refuses rather
## than pinning the world origin.
static func _npc_position(npc_id: String, data: Node) -> Variant:
	if npc_id == "":
		return null
	var live: Variant = _live_npc(npc_id)
	if live != null and is_instance_valid(live) and live is Node3D:
		return (live as Node3D).global_position
	if data == null or not data.has_method("get_npc"):
		return null
	var authored: Variant = data.call("get_npc", npc_id)
	if authored == null:
		return null
	var zone: Variant = _zone_position(str(authored.get("zone_id")), data)
	if zone == null:
		return null
	var offset: Variant = authored.get("spawn_offset")
	var offset_v: Vector3 = offset if offset is Vector3 else Vector3.ZERO
	return (zone as Vector3) + offset_v


static func _zone_position(zone_id: String, data: Node) -> Variant:
	if zone_id == "" or data == null or not data.has_method("get_zone"):
		return null
	var zone: Variant = data.call("get_zone", zone_id)
	if zone == null:
		return null
	var bind: Variant = zone.get("bind_point")
	if not (bind is Vector3):
		return null
	var placed: Vector3 = bind
	# (0,0,0) is the authored default for a zone nobody has placed yet.
	if placed.length_squared() < 0.000001:
		return null
	return placed


## The live NPC body for an authored id (null when none stands in the
## scene). ONE lookup, so a position and a name can never come from two
## different bodies.
static func _live_npc(npc_id: String) -> Variant:
	if npc_id == "":
		return null
	var es := _service("EntityService")
	if es == null or not es.has_method("get_all_npcs"):
		return null
	for npc in es.call("get_all_npcs"):
		if npc == null or not is_instance_valid(npc) or not (npc is Node3D):
			continue
		var npc_data: Variant = npc.get("npc_data")
		if npc_data == null:
			continue
		if str(npc_data.get("id")) == npc_id:
			return npc
	return null


## What to call a giver: the live body's name, else the authored NPCData
## name, else the id. A pin labelled "Quest: npc_village_elder" would be a
## schema id leaking into the HUD.
static func _npc_name(npc_id: String, data: Node) -> String:
	var live: Variant = _live_npc(npc_id)
	if live != null and is_instance_valid(live) and live is Node:
		var live_name: Variant = live.get("display_name")
		if live_name != null and str(live_name) != "":
			return str(live_name)
	if data != null and data.has_method("get_npc"):
		var authored: Variant = data.call("get_npc", npc_id)
		if authored != null:
			var authored_name := str(authored.get("display_name"))
			if authored_name != "":
				return authored_name
	return npc_id


## Nearest live body with that name (display_name is what a KILL objective
## carries -- see the quest data contract in AGENTS.md).
static func _enemy_position(display_name: String) -> Variant:
	if display_name == "":
		return null
	var es := _service("EntityService")
	if es == null or not es.has_method("get_all_enemies"):
		return null
	var origin := local_position()
	var best: Variant = null
	var best_d := INF
	for enemy in es.call("get_all_enemies"):
		if enemy == null or not is_instance_valid(enemy) or not (enemy is Node3D):
			continue
		if str(enemy.get("display_name")) != display_name:
			continue
		var d: float = (enemy as Node3D).global_position.distance_to(origin)
		if d < best_d:
			best_d = d
			best = (enemy as Node3D).global_position
	return best


static func local_position() -> Vector3:
	var pm := _service("PlayerManager")
	var body: Variant = pm.get("local_player") if pm != null else null
	if body != null and is_instance_valid(body) and body is Node3D:
		return (body as Node3D).global_position
	return Vector3.ZERO


static func _quest_for(quest_id: String, entry: Dictionary, data: Node) -> QuestData:
	var cached: Variant = entry.get("data")
	if cached is QuestData:
		return cached
	if data == null or not data.has_method("get_quest"):
		return null
	var quest: Variant = data.call("get_quest", quest_id)
	return quest if quest is QuestData else null


## Nearest-first cap. Sorting is stable enough for a readout; two pins at
## the same range are equally useful.
static func _cap(pins: Array, origin: Vector3) -> Array:
	if pins.size() <= MAX_PINS:
		return pins
	pins.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector3 = a.get("position", Vector3.ZERO)
		var pb: Vector3 = b.get("position", Vector3.ZERO)
		return pa.distance_squared_to(origin) < pb.distance_squared_to(origin))
	return pins.slice(0, MAX_PINS)


static func _service(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))
