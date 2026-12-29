## ErrandService - the world errands that ESCORT, DEFEND and DELIVER count (round 108).
##
## The gap this closes: QuestService could not offer a quest whose objective was
## ESCORT, DEFEND or DELIVER, because nothing in the tree emitted an escort
## finish, a defended-objective tick or an item handed to an NPC. A bridge over a
## guessed event would be a counter that lies, so this service owns the three
## REAL doors:
##
##   DELIVER  `try_deliver(player_id, npc_id)` is the hand-over: `NPCEntity`
##            calls it when a player presses E on the NPC, it takes the parcel
##            that `QuestService.pending_delivery()` names out of the bag and
##            emits `delivery_made(player_id, npc_id, item_id)`.
##   ESCORT   an `EscortPost` (entities/escort_post.gd, placed from the errand
##            catalog) starts a walk with `begin_escort(player_id, errand_id)`.
##            Each `tick(delta)` the carrier body steps toward the player (the
##            player leads); leaving it behind breaks the walk, and reaching the
##            record's destination with the carrier in tow emits
##            `escort_completed(player_id, errand_id)`.
##   DEFEND   a `DefendSite` (entities/defend_site.gd, placed from the same
##            catalog) is woken with `wake_site(player_id, errand_id)`; each
##            `tick(delta)` spent inside the record's radius steadies it and
##            emits `defend_ticked(player_id, errand_id, seconds, required)` once
##            per whole second; the last second emits `defend_completed`.
##
## Positions: the errand catalog seats every site on the boot spawn frame in
## METRES of arc from the spawn plaza (`bearing_deg`, `reach_m`), the same
## tangent-frame law `village_props._seat_dir_meters` builds the props with.
## Distance to a destination or a site is an ARC distance on the globe shell, so
## terrain relief under the player's feet never denies a walk that arrived.
extends Node

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## The canon planet radius the seat math rides (the world record's radius).
const SEAT_PLANET_RADIUS: float = 20000.0

## Escort walk law: how close the player must stand to start, how far the
## carrier may fall behind before the walk breaks, and how fast it catches up.
const ESCORT_START_RANGE_M: float = 8.0
const ESCORT_LEASH_RANGE_M: float = 14.0
const ESCORT_FOLLOW_STOP_M: float = 2.5
const ESCORT_SPEED_MPS: float = 6.0
const ESCORT_DESTINATION_RADIUS_M: float = 4.0

signal delivery_made(player_id: String, npc_id: String, item_id: String)
signal escort_started(player_id: String, errand_id: String)
signal escort_completed(player_id: String, errand_id: String)
signal escort_failed(player_id: String, errand_id: String, reason: String)
signal defend_started(player_id: String, errand_id: String)
signal defend_ticked(player_id: String, errand_id: String, seconds: int, required: int)
signal defend_completed(player_id: String, errand_id: String)

## player_id -> {errand_id, destination: Vector3, started_at: int}
var _escorts: Dictionary = {}
## errand_id -> {player_id, progress: float, last_tick: int, required: int}
var _defends: Dictionary = {}
## errand_id -> player_id (stones whose light already holds gold this session)
var _defended: Dictionary = {}
## Test seam: a `--script` run drives `tick()` by hand, so `_process` stands down.
var _test_frozen: bool = false


func _ready() -> void:
	GameLog.info("ErrandService ready")


func _process(delta: float) -> void:
	if _test_frozen:
		return
	tick(delta)


## Test seam: wipe runtime state and freeze the frame clock (call `tick()` by hand).
func reset_for_test() -> void:
	_escorts.clear()
	_defends.clear()
	_defended.clear()
	_test_frozen = true


func set_test_frozen(frozen: bool) -> void:
	_test_frozen = frozen


## ------------------------------------------------------------------
## SERVICE RESOLUTION
## ------------------------------------------------------------------

func _svc(service_name: String):
	var tree := get_tree() if is_inside_tree() else null
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(service_name))


func _notify(player_id: String, message: String) -> void:
	var ns = _svc("NotificationService")
	if ns != null and ns.has_method("notify"):
		ns.notify(NotifKind.AUTO_ACTION, message, "ErrandService",
			"errand:%s:%s" % [player_id, message.hash()], {}, player_id)
	else:
		GameLog.info("ErrandService [%s]: %s" % [player_id, message])


## ------------------------------------------------------------------
## CATALOG AND SEATS
## ------------------------------------------------------------------

func errand(errand_id: String) -> Dictionary:
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_errand"):
		return {}
	return ds.get_errand(errand_id)


## The unit direction of a seat on the boot spawn frame, the same tangent-frame
## law `village_props._seat_dir_meters` builds the world props with.
static func seat_dir(bearing_deg: float, reach_m: float, planet_radius: float = SEAT_PLANET_RADIUS) -> Vector3:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var bearing: float = deg_to_rad(bearing_deg)
	var span: float = reach_m / maxf(planet_radius, 1.0)
	return (spawn + east * (span * cos(bearing)) + north * (span * sin(bearing))).normalized()


## The world point of an errand's own seat (its post or its stone).
static func errand_point(row: Dictionary, planet_radius: float = SEAT_PLANET_RADIUS) -> Vector3:
	var dir: Vector3 = seat_dir(float(row.get("bearing_deg", 0.0)),
		float(row.get("reach_m", 0.0)), planet_radius)
	return dir * planet_radius


## The world point where an escort walk ends.
static func destination_point(row: Dictionary, planet_radius: float = SEAT_PLANET_RADIUS) -> Vector3:
	var dir: Vector3 = seat_dir(float(row.get("destination_bearing_deg", 0.0)),
		float(row.get("destination_reach_m", 0.0)), planet_radius)
	return dir * planet_radius


## Arc distance in metres between a body position and a point on the shell.
static func arc_distance(a: Vector3, b: Vector3, planet_radius: float = SEAT_PLANET_RADIUS) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return INF
	return a.normalized().angle_to(b.normalized()) * planet_radius


func escort_destination(errand_id: String) -> Vector3:
	var row := errand(errand_id)
	if row.is_empty():
		return Vector3.ZERO
	return destination_point(row)


func site_point(errand_id: String) -> Vector3:
	var row := errand(errand_id)
	if row.is_empty():
		return Vector3.ZERO
	return errand_point(row)


## ------------------------------------------------------------------
## BODIES
## ------------------------------------------------------------------

func _entity_id_of(node) -> String:
	if node == null or not is_instance_valid(node):
		return ""
	if "entity_id" in node:
		return str(node.entity_id)
	return ""


func _body_for(entity_id: String):
	if entity_id == "":
		return null
	var es = _svc("EntityService")
	if es != null and es.has_method("get_entity"):
		var e = es.get_entity(entity_id)
		if e != null and is_instance_valid(e) and "global_position" in e:
			return e
	var tree := get_tree() if is_inside_tree() else null
	if tree != null:
		for n in tree.get_nodes_in_group("players"):
			if _entity_id_of(n) == entity_id and "global_position" in n:
				return n
	return null


## The live world node of an escort errand: its `EscortPost` (group
## "escort_posts"), else a registered body carrying the errand id.
func _escort_node(errand_id: String):
	var tree := get_tree() if is_inside_tree() else null
	if tree != null:
		for n in tree.get_nodes_in_group("escort_posts"):
			if n == null or not is_instance_valid(n) or not (n is Node3D):
				continue
			if str(n.get("errand_id")) == errand_id:
				return n
	var fallback = _body_for(errand_id)
	if fallback != null and "global_position" in fallback:
		return fallback
	return null


## ------------------------------------------------------------------
## DELIVER: the hand-over
## ------------------------------------------------------------------

## Hand the parcel an active DELIVER objective asks for to `npc_id`. The item
## leaves the bag first; only then does the event fire.
func try_deliver(player_id: String, npc_id: String) -> Dictionary:
	if player_id == "" or npc_id == "":
		return {"ok": false, "reason": "invalid", "message": ""}
	var qs = _svc("QuestService")
	if qs == null or not qs.has_method("pending_delivery"):
		return {"ok": false, "reason": "nothing_to_deliver", "message": ""}
	var pending: Dictionary = qs.pending_delivery(player_id, npc_id)
	if pending.is_empty():
		return {"ok": false, "reason": "nothing_to_deliver", "message": ""}
	var item_id := str(pending.get("item_id", ""))
	var item_name := str(pending.get("item_name", item_id))
	if item_id == "":
		return {"ok": false, "reason": "bad_objective", "message": "That delivery names no item."}
	var inv_svc = _svc("InventoryService")
	var bag = inv_svc.get_inventory(player_id) if inv_svc != null and inv_svc.has_method("get_inventory") else null
	if bag == null or not bag.has_method("count_item") or not bag.has_method("remove_item_by_id"):
		return {"ok": false, "reason": "no_inventory",
			"message": "You have no bag to hand anything over from."}
	if int(bag.count_item(item_id)) < 1:
		return {"ok": false, "reason": "missing_item",
			"message": "You do not carry %s." % item_name, "item_id": item_id}
	if not bag.remove_item_by_id(item_id, 1):
		return {"ok": false, "reason": "missing_item",
			"message": "You do not carry %s." % item_name, "item_id": item_id}
	delivery_made.emit(player_id, npc_id, item_id)
	var msg := "You hand over %s." % item_name
	_notify(player_id, msg)
	return {"ok": true, "reason": "", "message": msg, "item_id": item_id,
		"quest_id": str(pending.get("quest_id", ""))}


## ------------------------------------------------------------------
## ESCORT: the walk
## ------------------------------------------------------------------

## Start walking with the carrier an escort errand names. The player must stand
## within ESCORT_START_RANGE_M of the live post.
func begin_escort(player_id: String, errand_id: String) -> Dictionary:
	if player_id == "":
		return {"ok": false, "reason": "invalid_player", "message": ""}
	var row := errand(errand_id)
	if row.is_empty():
		return {"ok": false, "reason": "unknown_errand", "message": "No such errand."}
	if str(row.get("kind", "")) != "escort":
		return {"ok": false, "reason": "not_an_escort", "message": "That errand is not a walk."}
	if _escorts.has(player_id):
		var cur: Dictionary = _escorts[player_id]
		if str(cur.get("errand_id", "")) == errand_id:
			return {"ok": true, "reason": "already",
				"message": "You are already walking with %s." % str(row.get("display_name", "them"))}
		return {"ok": false, "reason": "already_escorting",
			"message": "Finish the walk you are on first."}
	var body = _body_for(player_id)
	var post = _escort_node(errand_id)
	if body == null or post == null:
		return {"ok": false, "reason": "not_near_escort",
			"message": "No one is waiting to be walked."}
	var gap: float = (body.global_position as Vector3).distance_to((post as Node3D).global_position)
	if gap > ESCORT_START_RANGE_M:
		return {"ok": false, "reason": "too_far",
			"message": "Walk up to the waiting carrier first."}
	_escorts[player_id] = {
		"errand_id": errand_id,
		"destination": destination_point(row),
		"started_at": int(Time.get_unix_time_from_system()),
	}
	escort_started.emit(player_id, errand_id)
	var msg := "Lead %s to %s. Stay close." % [
		str(row.get("display_name", "the carrier")), str(row.get("destination_name", "the marker"))]
	_notify(player_id, msg)
	return {"ok": true, "reason": "", "message": msg, "errand_id": errand_id}


## The active walk for a player, {} when none. Destination is the world point.
func active_escort(player_id: String) -> Dictionary:
	return _escorts.get(player_id, {}).duplicate()


func cancel_escort(player_id: String, reason: String = "cancelled") -> bool:
	if not _escorts.has(player_id):
		return false
	var errand_id := str(_escorts[player_id].get("errand_id", ""))
	_escorts.erase(player_id)
	escort_failed.emit(player_id, errand_id, reason)
	return true


func _tick_escorts(delta: float) -> void:
	for player_id in _escorts.keys():
		var state: Dictionary = _escorts[player_id]
		var errand_id := str(state.get("errand_id", ""))
		var body = _body_for(player_id)
		var post = _escort_node(errand_id)
		if body == null or post == null or not ("global_position" in post):
			_escorts.erase(player_id)
			escort_failed.emit(player_id, errand_id, "body_missing")
			continue
		var ppos: Vector3 = body.global_position
		var npos: Vector3 = post.global_position
		var gap: float = ppos.distance_to(npos)
		if gap > ESCORT_LEASH_RANGE_M:
			_escorts.erase(player_id)
			escort_failed.emit(player_id, errand_id, "left_behind")
			_notify(player_id, "The walk is broken: you left the carrier behind.")
			continue
		if gap > ESCORT_FOLLOW_STOP_M:
			post.global_position = npos.move_toward(ppos, ESCORT_SPEED_MPS * delta)
			npos = post.global_position
		var dest: Vector3 = state.get("destination", Vector3.ZERO)
		if arc_distance(ppos, dest, SEAT_PLANET_RADIUS) <= ESCORT_DESTINATION_RADIUS_M \
				and ppos.distance_to(npos) <= ESCORT_LEASH_RANGE_M:
			_escorts.erase(player_id)
			var row := errand(errand_id)
			if post.has_method("mark_delivered"):
				post.call("mark_delivered")
			escort_completed.emit(player_id, errand_id)
			_notify(player_id, "%s is home at %s." % [
				str(row.get("display_name", "The carrier")).capitalize(),
				str(row.get("destination_name", "the marker"))])


## ------------------------------------------------------------------
## DEFEND: the hold
## ------------------------------------------------------------------

## Wake a defend site and begin holding its ground. The player must stand within
## the record's radius of the stone.
func wake_site(player_id: String, errand_id: String) -> Dictionary:
	if player_id == "":
		return {"ok": false, "reason": "invalid_player", "message": ""}
	var row := errand(errand_id)
	if row.is_empty():
		return {"ok": false, "reason": "unknown_errand", "message": "No such errand."}
	if str(row.get("kind", "")) != "defend":
		return {"ok": false, "reason": "not_a_defend", "message": "That errand is not a hold."}
	if _defended.has(errand_id):
		return {"ok": false, "reason": "already_stabilized",
			"message": "The stone already holds steady."}
	if _defends.has(errand_id):
		var cur: Dictionary = _defends[errand_id]
		if str(cur.get("player_id", "")) == player_id:
			return {"ok": true, "reason": "already_holding",
				"message": "You are already holding the stone."}
		return {"ok": false, "reason": "already_held",
			"message": "Another already holds the stone steady."}
	var body = _body_for(player_id)
	if body == null:
		return {"ok": false, "reason": "no_body",
			"message": "Only a body in the world can wake the stone."}
	var radius := float(row.get("radius_m", 0.0))
	if arc_distance(body.global_position, errand_point(row), SEAT_PLANET_RADIUS) > radius:
		return {"ok": false, "reason": "too_far", "message": "Stand by the stone to wake it."}
	var required := maxi(1, int(row.get("hold_seconds", 1)))
	_defends[errand_id] = {"player_id": player_id, "progress": 0.0,
		"last_tick": 0, "required": required}
	defend_started.emit(player_id, errand_id)
	var msg := "The stone wakes. Hold your ground while it steadies."
	_notify(player_id, msg)
	return {"ok": true, "reason": "", "message": msg, "errand_id": errand_id}


func active_defend(errand_id: String) -> Dictionary:
	return _defends.get(errand_id, {}).duplicate()


func defend_progress(errand_id: String) -> float:
	return float(_defends.get(errand_id, {}).get("progress", 0.0))


func is_defended(errand_id: String) -> bool:
	return _defended.has(errand_id)


## Advance the hold for a stone whose player stepped out of its radius: the
## stone waits, nothing ticks.
func _tick_defends(delta: float) -> void:
	for errand_id in _defends.keys():
		var state: Dictionary = _defends[errand_id]
		var row := errand(errand_id)
		if row.is_empty():
			_defends.erase(errand_id)
			continue
		var player_id := str(state.get("player_id", ""))
		var body = _body_for(player_id)
		if body == null:
			_defends.erase(errand_id)
			continue
		var radius := float(row.get("radius_m", 0.0))
		if arc_distance(body.global_position, errand_point(row), SEAT_PLANET_RADIUS) > radius:
			continue
		var required := int(state.get("required", 1))
		var progress: float = float(state.get("progress", 0.0)) + delta
		state["progress"] = progress
		var seconds := mini(required, int(floor(progress + 0.0001)))
		var last := int(state.get("last_tick", 0))
		if seconds > last:
			for s in range(last + 1, seconds + 1):
				defend_ticked.emit(player_id, errand_id, s, required)
			state["last_tick"] = seconds
		if seconds >= required:
			_defends.erase(errand_id)
			_defended[errand_id] = player_id
			defend_completed.emit(player_id, errand_id)
			_notify(player_id, "The stone steadies; its light holds gold.")


## ------------------------------------------------------------------
## THE FRAME TICK
## ------------------------------------------------------------------

## Advance every active walk and hold by `delta` seconds. `_process` calls this
## in the live game; a receipt calls it by hand after `reset_for_test()`.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	_tick_escorts(delta)
	_tick_defends(delta)
