# ArenaGateway - the S10 world-side trigger, now the S11 queue stone.
#
# An Area3D the player walks into on the globe; entering fires the S9
# front door (InstanceService.join_instance / join_party_instance) and
# surfaces the lobby moment (OPEN/FULL + deadline) through the typed
# notification pipeline. Mode-agnostic: the gateway never reads the
# bout mode; the instance room and lobby UI do.
#
# S11 owner decision: stones in towns are the lobby's doors -- queue
# here (LobbyService.join_queue with this stone as origin), the bout
# teleports you in at assembly, and every ending (win, loss, AFK kick)
# returns you to this stone. Round trip, no stranding.
#
# Data-driven: the zone id comes from `zone_id` (set in code by
# globe_world when it builds the gateway; later a .tres if gateway
# content grows). Party play is all-or-nothing via party_fits inside
# the service; solo players just join.
#
# Conventions: code-built children (globe_world pattern), no
# class_name, tabs, ASCII only.
extends Area3D

const Contract = preload("res://core/schemas/instance_contract.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

## ZoneData id this gateway leads to (e.g. zone_arena_coliseum).
@export var zone_id: String = "zone_arena_coliseum"
## S11: entering queues via LobbyService (assembly joins everyone at
## once) instead of the direct S10 join path.
##
## DEFAULT TRUE, because the direct path is a dead end in the shipped
## world: `InstanceService.join_instance` books a body into an instance
## zone, and NOBODY hosts a room for a direct booking -- the room is born
## on `bout_assembled` (BoutHostService). So a walk-in stone with this off
## moved the body into "Haven Coliseum" and left it with no room, no bout
## and no way back (round 61 measured exactly that entry). A stone is the
## lobby's door: the queue is the only path that ends in a hosted bout.
## The direct branch stays for probes and for a world that wires its own
## host; a caller that wants it says `queue_mode = false`.
@export var queue_mode: bool = true

## Set true when the join path accepted the entity (dedupe: do not
## re-fire while the entity stands in the volume).
var _entered: Dictionary = {}  # entity_id -> true

signal join_requested(entity, zone_id: String)
signal join_result(entity, result: Dictionary)

## The stone is a round trip: results and bout returns land back here.
## Read by the scene flow after a bout (bout_return_requested) to know
## where a returning fighter belongs.
func stone_position_for(entity) -> Vector3:
	return global_position + Vector3(0, 1.5, 2.5)

## Named collision bits (round 10): data/physics_layers/ LayerProfile.
const Layers = preload("res://core/schemas/layer_profile.gd")

func _init() -> void:
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = Layers.layer_bit("entity")
	# Bigger than a doorway; a fighter cannot miss the sand line.
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 6, 4)
	shape.shape = box
	shape.position = Vector3(0, 3, 0)
	add_child(shape)

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# Targetable registration (the locator pass): the stone joins the
	# targeting registry deferred (TargetingManager is an autoload; a
	# bare reference in _ready races script-mode boots). Queue stones
	# and direct-join stones share the gateway schema; the context menu
	# picks the action list off node traits (queue_mode / group).
	call_deferred("_register_targetable")
	if not tree_exiting.is_connected(_on_tree_exiting):
		tree_exiting.connect(_on_tree_exiting)


## The locator law: stones are targetable at their own position with
## their display name resolved from the zone data (a stone with no
## zone still registers; the id falls back to the node name).
## The position the locator entry was stamped with. The world REBASES
## (floating origin) as a player walks, and the registry keeps the copy
## it was given, so a stone registered once answers a distance from a
## position it left long ago (measured: "25m away" while the body stood
## 2.6 m from it). `_process` re-stamps the entry when the stone has
## really moved.
var _stamped_at: Vector3 = Vector3.INF
const RESTAMP_M: float = 1.0
## T099 idle ticker: the re-stamp check only matters while a viewer is near
## (the registry entry is read by locators near the stone). A stone farther
## than SLEEP_RANGE_M from the active camera (or the local player) stops
## ticking; a 0.5 s timer poll wakes it when the viewer comes back (the
## first frame back re-stamps a stone that moved). No viewer in reach
## (headless harness) keeps it awake.
const SLEEP_RANGE_M: float = 120.0
const SLEEP_POLL_S: float = 0.5
var _asleep: bool = false

func _register_targetable() -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var tm: Node = (ml as SceneTree).root.get_node_or_null("TargetingManager")
	if tm == null or not tm.has_method("register_targetable"):
		return
	var stone_name := ""
	var zone: ZoneData = null
	if ZoneManager != null:
		zone = ZoneManager.get_zone(zone_id)
	if zone != null:
		stone_name = zone.display_name
	if stone_name == "":
		stone_name = "Bout Stone" if queue_mode else "Arena Gate"
	_stamped_at = global_position
	# The verb this stone publishes must be the verb it DOES. A queue stone
	# queues (`attempt_queue`), so it registers with the `bout_stone` schema
	# (`available_actions = ["queue_bout"]`); only a real arena GATE, which
	# travels, publishes `enter`. Until this line the stone carried the
	# gateway schema, so its row read "Enter <stone>" while it queued.
	var schema_id := "bout_stone" if queue_mode else "gateway"
	tm.call("register_targetable", "arena_stone_%s" % zone_id, schema_id, self,
		stone_name, global_position, Entity.EntityType.TELEPORT)

func _process(_delta: float) -> void:
	if _viewer_distance_sq() > SLEEP_RANGE_M * SLEEP_RANGE_M:
		_sleep_far()
		return
	# Only a real move re-stamps, so a still stone costs one length check.
	if _stamped_at == Vector3.INF:
		return
	if global_position.distance_to(_stamped_at) >= RESTAMP_M:
		_register_targetable()


## Squared distance to the active camera (else the local player); -1.0 when
## no viewer exists, which keeps the ticker awake.
func _viewer_distance_sq() -> float:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_3d()
		if cam != null:
			return global_position.distance_squared_to(cam.global_position)
	var tree := get_tree()
	if tree != null and tree.root != null:
		var pm: Node = tree.root.get_node_or_null("PlayerManager")
		if pm != null:
			var lp = pm.get("local_player")
			if lp != null and is_instance_valid(lp) and lp is Node3D:
				return global_position.distance_squared_to((lp as Node3D).global_position)
	return -1.0


## Far from every viewer: re-stamp if the stone really moved, then sleep.
func _sleep_far() -> void:
	if _asleep:
		set_process(false)
		return
	_asleep = true
	if _stamped_at != Vector3.INF and global_position.distance_to(_stamped_at) >= RESTAMP_M:
		_register_targetable()
	set_process(false)
	_watch_viewer()


func _watch_viewer() -> void:
	while is_inside_tree():
		await get_tree().create_timer(SLEEP_POLL_S).timeout
		if not is_inside_tree():
			return
		var d: float = _viewer_distance_sq()
		if d < 0.0 or d <= SLEEP_RANGE_M * SLEEP_RANGE_M:
			_asleep = false
			set_process(true)
			return


func _on_tree_exiting() -> void:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return
	var tm: Node = (ml as SceneTree).root.get_node_or_null("TargetingManager")
	if tm != null and tm.has_method("unregister_targetable"):
		tm.call("unregister_targetable", "arena_stone_%s" % zone_id)

## The join path fires once per entity per entry (re-entering after a
## full exit re-arms the trigger; standing inside does not spam).
func _on_body_entered(body: Node3D) -> void:
	if body == null or not ("entity_id" in body):
		return
	var eid: String = str(body.entity_id)
	if eid.is_empty() or _entered.has(eid):
		return
	_entered[eid] = true
	join_requested.emit(body, zone_id)

	# S11 stone path: entering a queue stone enqueues you for the
	# zone's bout; assembly (LobbyService.try_assemble) does the join.
	if queue_mode:
		_enqueue_at_stone(body)
		return

	var isvc = _instance_service()
	if isvc == null:
		return
	# Party-aware: members of a party join through the party path so
	# the whole party counts against capacity and stays together.
	var party_ids := _party_ids_for(body)
	var result: Dictionary
	if party_ids.is_empty():
		result = isvc.join_instance(body, zone_id)
	else:
		result = isvc.join_party_instance(body, zone_id, party_ids)
	# The stone remembers who it sent: origin_stones in the result is
	# the round-trip address (bout end + AFK kicks land back here).
	if bool(result.get("capacity_ok")):
		result["origin_stone"] = stone_position_for(body)
		_stamp_origin_stones(isvc, result["instance_id"], body.entity_id, result["origin_stone"])
	_join_toasted(body, result)
	join_result.emit(body, result)

## Leaving the volume re-arms the trigger for a future entry.
func _on_body_exited(body: Node3D) -> void:
	if body == null or not ("entity_id" in body):
		return
	_entered.erase(str(body.entity_id))

## Lobby moment: OPEN/FULL + entry deadline surfaced as a typed toast.
## THE STORM LAW (world-load dedupe): the retired globe streamer REBUILDS the
## queue/arena stones as the player moves -- each rebuild re-enters the
## standing body, `_entered` reset, and the FULL toast re-fired every
## stream tick (6x in 6 s at world load). The cooldown lives in a
## STATIC map keyed by entity + gate, so streaming rebuilds and node
## frees cannot reset it.
const FULL_TOAST_COOLDOWN_MS: int = 15000
static var _full_toast_at: Dictionary = {}

func _join_toasted(entity, result: Dictionary) -> void:
	var notif = _notification_service()
	if notif == null:
		return
	var eid: String = str(entity.entity_id)
	# THE STORM GATE (world-load dedupe): every world NPC near the
	# stones enters the trigger at load and each re-join fires a
	# recipient notification (entity_1..entity_13 in the boot log).
	# Those entity_* recipients never render a toast and just spam the
	# notification stream and chat -- only the LOCAL player's lobby
	# moment is a toast moment.
	var pm = _local_player_manager()
	if pm != null and pm.has_method("get_local_player_id"):
		var local_id := str(pm.call("get_local_player_id"))
		if local_id != "" and eid != local_id:
			return
	var iid: String = str(result.get("instance_id", ""))
	if not bool(result.get("capacity_ok")):
		# FULL or blocked: the lobby door is closed for now.
		# Per-PLAYER key: the world carries SIX stones (village + capitol
		# families); a per-node key would still print one toast per stone.
		var key := eid
		var now := Time.get_ticks_msec()
		var last := int(_full_toast_at.get(key, -FULL_TOAST_COOLDOWN_MS))
		if now - last < FULL_TOAST_COOLDOWN_MS:
			return  # storm gate: the last FULL notice is still fresh
		_full_toast_at[key] = now
		notif.notify(
			NotifKind.ZONE_CHANGED,
			"The arena is full -- the bout has begun. Wait for the next.",
			"ArenaGateway",
			"arena_full:%s:%s" % [eid, iid],
			{},
			eid)
		return
	var state: int = int(result.get("lobby_state", 0))
	var zone: ZoneData = null
	if ZoneManager != null:
		zone = ZoneManager.get_zone(zone_id)
	var deadline: float = Contract.entry_deadline(zone)
	var state_name: String = Contract.LobbyState.keys()[state]
	notif.notify(
		NotifKind.ZONE_CHANGED,
		"Arena lobby %s -- bout starts within %d s." % [state_name, int(deadline)],
		"ArenaGateway",
		"arena_join:%s:%s" % [eid, iid],
		{"instance_id": iid, "lobby_state": state},
		eid)

# ---- Service resolvers (script-mode safe; AGENTS defensive pattern) ---

func _local_player_manager() -> Node:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("PlayerManager")

## Stamp the origin stone into the live instance's session record so
## the room (origin_stones) can send everyone home later. Duck-typed
## against ZoneManager's instance dict shape.
func _stamp_origin_stones(_isvc, instance_id: String, entity_id: String, stone: Vector3) -> void:
	var zm = _zone_manager()
	if zm == null:
		return
	var data: Dictionary = zm.get_instance(instance_id)
	if data.is_empty():
		return
	var stones: Dictionary = data.get("origin_stones", {})
	stones[str(entity_id)] = stone
	data["origin_stones"] = stones

func _instance_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("InstanceService")

func _zone_manager():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("ZoneManager")

func _lobby_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("LobbyService")

## The stone's queue: level read duck-typed off the body (player
## entities carry it; probes may not).
func _enqueue_at_stone(body: Node3D) -> bool:
	var svc = _lobby_service()
	if svc == null:
		return false
	var level: int = int(body.get("level")) if "level" in body else 1
	var ok: bool = svc.join_queue(str(body.entity_id), level, zone_id, true, stone_position_for(body))
	var notif = _notification_service()
	if notif == null:
		return ok
	if ok:
		notif.notify(
			NotifKind.ZONE_CHANGED,
			"Queued for the bout. The stone will carry you when both sides stand ready.",
			"ArenaGateway",
			"stone_queue:%s:%s" % [str(body.entity_id), zone_id],
			{},
			str(body.entity_id))
	else:
		notif.notify(
			NotifKind.ZONE_CHANGED,
			"Already queued -- open the Lobby (L) to check or leave.",
			"ArenaGateway",
			"stone_queue_dup:%s" % str(body.entity_id),
			{},
			str(body.entity_id)
		)
	return ok

func _notification_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("NotificationService")

## Public queue surface for the targeting/action-menu pass (the
## context menu's "Queue for Bout" routes here). Same enqueue + lobby
## signage the walk-in body path uses; returns a success/echo dict so
## the action result carries something back.
func attempt_queue(entity: Node3D) -> Dictionary:
	if entity == null or not ("entity_id" in entity):
		return {"success": false, "message": "No fighter to queue"}
	var eid: String = str(entity.entity_id)
	# _entered is only the walk-in dedupe. The queue's own reverse index is
	# the truth: a player who left while still standing in the volume must
	# be able to queue again from the action menu.
	var svc = _lobby_service()
	if svc != null and svc.has_method("queue_for") and str(svc.queue_for(eid)) != "":
		return {"success": false, "message": "Already queued -- open the Lobby to check."}
	var ok: bool = _enqueue_at_stone(entity)
	return {
		"success": ok,
		"message": "Queued at the stone." if ok else "The stone refused the queue. Try again.",
		"zone_id": zone_id,
	}

## Party members of this entity (empty = solo). PartyService owns the
## roster; read-only here. Any failure degrades to a solo join.
func _party_ids_for(entity) -> Array[String]:
	var out: Array[String] = []
	var ps = _party_service()
	if ps == null or not entity or not ("entity_id" in entity):
		return out
	var eid: String = str(entity.entity_id)
	# Real API: get_player_party returns the party dict (id inside);
	# get_party_members returns the roster.
	if ps.has_method("get_player_party"):
		var party = ps.call("get_player_party", eid)
		if party is Dictionary and not (party as Dictionary).is_empty():
			var pid: String = str((party as Dictionary).get("id", ""))
			if not pid.is_empty() and ps.has_method("get_party_members"):
				var members = ps.call("get_party_members", pid)
				if members is Array:
					for m in members:
						var mid := str(m)
						if mid != eid and not mid.is_empty():
							out.append(mid)
	return out

func _party_service():
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree):
		return null
	return (ml as SceneTree).root.get_node_or_null("PartyService")
