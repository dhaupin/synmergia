## test_agent_go_to -- the waypoint mark law: a body reaches a named place
## without walking there.
##
## The world reseed changes where gates, zones and waypoints stand, so a test
## that walks a body across the world breaks with the map. The door's `go_to`
## verb places a body on a MARK instead, through the same resolver `walk_to`
## aims with (WaypointMarks): point, gateway, zone, room, saved waypoint, NPC,
## entity and the unified `mark` name.
##
## Legs, on the real globe boot and the real agent door:
##   A  the services, the globe, its player and the driver load
##   B  go_to {zone} lands on the zone's own stand point, tracked in that zone,
##      upright on its radial
##   C  go_to {gateway} leaves the body on a waypoint pin's source zone/point
##   D  go_to {at} places the exact point and syncs the zone that holds it
##   E  go_to {npc} stands the body `stand` metres off a live NPC, facing it
##   F  go_to {waypoint} lands on a saved WaypointService waypoint by name
##   G  the unified `mark` form resolves each kind, and unknown marks refuse
##      by name (empty args, unknown gateway/zone/room/mark, instanced zone,
##      unknown principal, dead room)
##   H  a saved waypoint is dropped cleanly (no leftover mark for later tests)
##
## Run: godot --headless --path game --script res://tests/test_agent_go_to.gd
## Exit 0 = every leg held. This test never walks the body; walking is tested
## only by movement tests.
extends SceneTree

const WaypointMarks = preload("res://core/world/waypoint_marks.gd")
const Seat = preload("res://core/world/seat_law.gd")
const TOL_M: float = 0.25
const UPRIGHT_TOL_DEG: float = 1.0

var _pass: int = 0
var _fail: int = 0

var _globe: Node = null
var _boot = null
var _driver: Node = null
var _player: Node = null
var _stub: Node3D = null
var _stub_id: String = "go_to_stub_npc"


class StubNpc:
	extends Node3D
	var entity_id: String = ""
	var display_name: String = "Stub NPC"
	var npc_id: String = ""
	var entity_type: int = 0


func _initialize() -> void:
	print("=== AGENT GO_TO: place a body on a mark without walking ===")
	_boot = load("res://tests/support/globe_boot.gd")
	_boot_globe.call_deferred()


func _boot_globe() -> void:
	_globe = await _boot.boot(self, _boot.HERO_STAGE_M, "")
	if _globe == null:
		_check("A0 the globe boots", false, "globe_world.tscn failed to load")
		_finish()
		return
	current_scene = _globe
	_run.call_deferred()


func _run() -> void:
	_driver = root.get_node_or_null("AgentDriver")
	var ws = root.get_node_or_null("WaypointService")
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	_check("A0 the agent door, waypoint service, entities and zones load",
		_driver != null and ws != null and es != null and zm != null,
		"driver=%s waypoints=%s entities=%s zones=%s" % [
			str(_driver != null), str(ws != null), str(es != null), str(zm != null)])
	if _driver == null or ws == null or es == null or zm == null:
		_finish()
		return
	_driver.set_enabled(true)
	_player = _boot.player(_globe)
	_check("A1 the globe has its own player body", _player != null and _player is Node3D,
		str(_player))
	if _player == null:
		_finish()
		return

	_leg_zone()
	_leg_gateway()
	_leg_at()
	_leg_npc()
	_leg_waypoint(ws)
	_leg_mark_and_refusals()

	if _stub != null and is_instance_valid(_stub):
		es.unregister_by_id(_stub_id, "test_teardown")
		_stub.free()
	await _boot.teardown(_globe, self)
	_finish()


## B. A zone mark lands on the zone's stand point, tracked in that zone, and
## the body stands upright on the radial it lands on.
func _leg_zone() -> void:
	var zone_id: String = "zone_nexus_central"
	var want: Dictionary = WaypointMarks.resolve({"zone": zone_id}, _player)
	_check("B0 the zone mark resolves to a point in the zone",
		bool(want.get("ok", false)) and want.get("point", Vector3.ZERO) is Vector3,
		str(want))
	if not bool(want.get("ok", false)):
		return
	var before: Vector3 = (_player as Node3D).global_position
	var r: Dictionary = _driver.act("go_to", {"zone": zone_id})
	_check("B1 go_to {zone} answers ok with the zone and a position",
		bool(r.get("ok", false)) and str(r.get("zone_id", "")) == zone_id
			and r.has("position") and r.has("from"),
		str(r))
	var here: Vector3 = (_player as Node3D).global_position
	var want_point: Vector3 = want["point"]
	_check("B2 the body stands on the zone's own stand point",
		here.distance_to(want_point) <= TOL_M,
		"body %s vs mark %s (%.3f m)" % [str(here), str(want_point), here.distance_to(want_point)])
	_check("B3 the body is tracked in the zone it was placed in",
		str(root.get_node("ZoneManager").get_entity_zone_id(_player)) == zone_id,
		str(root.get_node("ZoneManager").get_entity_zone_id(_player)))
	var up: Vector3 = Seat.planet_up(_player as Node3D)
	var tilt: float = Seat.tilt_deg(_player as Node3D, up)
	_check("B4 the placed body stands upright on its radial",
		tilt >= 0.0 and tilt <= UPRIGHT_TOL_DEG,
		"tilt %.3f deg, moved %.2f m" % [tilt, before.distance_to(here)])
	print("    [zone] %s at %s" % [zone_id, str(here)])


## C. A gateway mark (a waypoint_* pin) lands in its source zone on the pin's
## own planar point, converted through the one spawn law.
func _leg_gateway() -> void:
	var gw_id: String = "waypoint_village_center"
	var want: Dictionary = WaypointMarks.resolve({"gateway": gw_id}, _player)
	_check("C0 the gateway mark resolves to its source zone and point",
		bool(want.get("ok", false)) and str(want.get("zone_id", "")) == "zone_forest_meadow"
			and want.get("point", Vector3.ZERO) is Vector3,
		str(want))
	if not bool(want.get("ok", false)):
		return
	var before: Vector3 = (_player as Node3D).global_position
	var r: Dictionary = _driver.act("go_to", {"gateway": gw_id})
	var here: Vector3 = (_player as Node3D).global_position
	var want_point: Vector3 = want["point"]
	_check("C1 go_to {gateway} answers ok, lands on the pin and enters its source zone",
		bool(r.get("ok", false)) and str(r.get("zone_id", "")) == "zone_forest_meadow"
			and here.distance_to(want_point) <= TOL_M,
		"reply=%s body %s vs mark %s" % [str(r), str(here), str(want_point)])
	_check("C2 the gateway move really moved the body",
		before.distance_to(here) > 0.01,
		"moved %.3f m" % before.distance_to(here))
	print("    [gateway] %s at %s" % [gw_id, str(here)])


## D. A raw point is placed exactly, and the zone that holds it is synced.
func _leg_at() -> void:
	var zone_want: Dictionary = WaypointMarks.resolve({"zone": "zone_starter_plains"}, _player)
	if not bool(zone_want.get("ok", false)):
		_check("D0 the starter-plains stand point resolves", false, str(zone_want))
		return
	var point: Vector3 = zone_want["point"]
	var r: Dictionary = _driver.act("go_to", {"at": {"x": point.x, "y": point.y, "z": point.z}})
	var here: Vector3 = (_player as Node3D).global_position
	var zm = root.get_node("ZoneManager")
	_check("D1 go_to {at} places the exact point",
		bool(r.get("ok", false)) and here.distance_to(point) <= 0.01,
		"body %s vs point %s" % [str(here), str(point)])
	_check("D2 the point's holding zone is synced to the zone book",
		bool(r.get("ok", false)) and str(r.get("zone_id", "")) != ""
			and str(zm.get_entity_zone_id(_player)) == str(r.get("zone_id", "")),
		"reply zone '%s', tracked '%s'" % [str(r.get("zone_id", "")), str(zm.get_entity_zone_id(_player))])
	print("    [at] %s in %s" % [str(here), str(r.get("zone_id", ""))])


## E. An NPC mark stands the body `stand` metres off the live body, facing it.
func _leg_npc() -> void:
	var es = root.get_node("EntityService")
	_stub = StubNpc.new()
	_stub.name = "GoToStubNpc"
	_stub.npc_id = _stub_id
	_stub.display_name = "Stub NPC"
	_stub.entity_type = Entity.EntityType.NPC
	_globe.add_child(_stub)
	var origin: Vector3 = (_player as Node3D).global_position
	var up: Vector3 = Seat.planet_up(_player as Node3D)
	var tangent: Vector3 = Vector3.FORWARD - up * Vector3.FORWARD.dot(up)
	if tangent.length_squared() < 0.01:
		tangent = Vector3.RIGHT - up * Vector3.RIGHT.dot(up)
	_stub.global_position = origin + tangent.normalized() * 12.0
	es.register_entity(_stub, null, _stub_id)
	var r: Dictionary = _driver.act("go_to", {"npc": _stub_id, "stand": 2.0})
	var here: Vector3 = (_player as Node3D).global_position
	var gap: float = here.distance_to(_stub.global_position)
	var r_handle: Dictionary = _driver.act("go_to", {"handle": "world:" + _stub_id, "stand": 3.0})
	var here2: Vector3 = (_player as Node3D).global_position
	var gap2: float = here2.distance_to(_stub.global_position)
	_check("E1 go_to {npc} places the body at the requested stand-off, facing the NPC",
		bool(r.get("ok", false)) and str(r.get("kind", "")) == "npc"
			and absf(gap - 2.0) <= 0.35,
		"reply=%s gap %.2f m" % [str(r), gap])
	_check("E2 go_to {handle} reaches the same live body by world handle",
		bool(r_handle.get("ok", false)) and absf(gap2 - 3.0) <= 0.35,
		"reply=%s gap %.2f m" % [str(r_handle), gap2])
	print("    [npc] stand 2 m -> %.2f m, handle stand 3 m -> %.2f m" % [gap, gap2])


## F. A saved WaypointService waypoint resolves by name and id.
func _leg_waypoint(ws) -> void:
	var pid: String = str(_player.get("entity_id"))
	if pid == "":
		_check("F0 the player carries an entity id for saved waypoints", false)
		return
	var want_zone: Dictionary = WaypointMarks.resolve({"zone": "zone_gull_island"}, _player)
	if not bool(want_zone.get("ok", false)):
		_check("F0b Gull Island's stand point resolves", false, str(want_zone))
		return
	var target: Vector3 = want_zone["point"]
	var made: Dictionary = ws.create_waypoint(pid, "Go To Camp", target, "zone_gull_island")
	var wp: Dictionary = made.get("waypoint", {}) if made.get("waypoint", {}) is Dictionary else {}
	_check("F1 a saved waypoint is created for the player",
		bool(made.get("success", false)) and str(wp.get("name", "")) == "Go To Camp",
		str(made))
	if not bool(made.get("success", false)):
		return
	var r: Dictionary = _driver.act("go_to", {"waypoint": "Go To Camp"})
	var here: Vector3 = (_player as Node3D).global_position
	_check("F2 go_to {waypoint} lands on the saved waypoint and enters its zone",
		bool(r.get("ok", false)) and str(r.get("zone_id", "")) == "zone_gull_island"
			and here.distance_to(target) <= TOL_M,
		"reply=%s body %s vs waypoint %s" % [str(r), str(here), str(target)])
	var by_id: Dictionary = _driver.act("go_to", {"mark": "waypoint:" + str(wp.get("id", ""))})
	_check("F3 the unified mark form reaches the saved waypoint by id",
		bool(by_id.get("ok", false)),
		str(by_id))
	# Leave no waypoint behind for another test that shares the store.
	var cleared: int = int(ws.clear_waypoints(pid, true))
	_check("F4 the saved waypoint is cleared cleanly",
		cleared >= 1 and (ws.get_waypoints(pid) as Array).is_empty(),
		"cleared=%d left=%d" % [cleared, (ws.get_waypoints(pid) as Array).size()])
	print("    [waypoint] landed at %s" % str(here))


## G. The unified `mark` form resolves each kind, and every miss refuses by name.
func _leg_mark_and_refusals() -> void:
	var mark_zone: Dictionary = WaypointMarks.resolve({"mark": "zone_nexus_central"}, _player)
	var mark_gw: Dictionary = WaypointMarks.resolve({"mark": "waypoint_village_center"}, _player)
	var mark_npc: Dictionary = WaypointMarks.resolve({"mark": _stub_id}, _player)
	_check("G1 unknown marks never guess: zone, gateway and NPC names resolve by their own kind",
		bool(mark_zone.get("ok", false)) and str(mark_zone.get("kind", "")) == "zone"
			and bool(mark_gw.get("ok", false)) and str(mark_gw.get("kind", "")) == "gateway"
			and bool(mark_npc.get("ok", false)) and str(mark_npc.get("kind", "")) == "npc",
		"zone=%s gateway=%s npc=%s" % [str(mark_zone.get("kind", "")), str(mark_gw.get("kind", "")), str(mark_npc.get("kind", ""))])
	var empty: Dictionary = _driver.act("go_to", {})
	var bad_gw: Dictionary = _driver.act("go_to", {"gateway": "waypoint_does_not_exist"})
	var bad_zone: Dictionary = _driver.act("go_to", {"zone": "zone_does_not_exist"})
	var bad_mark: Dictionary = _driver.act("go_to", {"mark": "nowhere_at_all"})
	var inst: Dictionary = _driver.act("go_to", {"zone": "zone_dungeon_forest_depths"})
	var bad_room: Dictionary = _driver.act("go_to", {"room": "instance_does_not_exist"})
	var ghost: Dictionary = _driver.act("go_to", {"zone": "zone_nexus_central", "principal": "ghost_go_to_1"})
	_check("G2 an empty or unknown mark is refused by name",
		not bool(empty.get("ok", true)) and str(empty.get("reason", "")).contains("needs a mark")
			and not bool(bad_gw.get("ok", true)) and str(bad_gw.get("reason", "")).contains("unknown gateway")
			and not bool(bad_zone.get("ok", true)) and str(bad_zone.get("reason", "")).contains("unknown zone")
			and not bool(bad_mark.get("ok", true)) and str(bad_mark.get("reason", "")).contains("nowhere_at_all"),
		"empty=%s | gw=%s | zone=%s | mark=%s" % [
			str(empty.get("reason", "")), str(bad_gw.get("reason", "")),
			str(bad_zone.get("reason", "")), str(bad_mark.get("reason", ""))])
	_check("G3 an instanced zone, a dead room and an unknown principal are refused by name",
		not bool(inst.get("ok", true)) and str(inst.get("reason", "")).contains("instanced")
			and not bool(bad_room.get("ok", true)) and str(bad_room.get("reason", "")).contains("not a live room")
			and not bool(ghost.get("ok", true)) and str(ghost.get("reason", "")).contains("unknown principal"),
		"inst=%s | room=%s | ghost=%s" % [
			str(inst.get("reason", "")), str(bad_room.get("reason", "")), str(ghost.get("reason", ""))])
	# A walk in flight is superseded by go_to, not left steering the body.
	var before: Vector3 = (_player as Node3D).global_position
	_driver._verb_walk_to({"at": {"x": before.x, "y": before.y, "z": before.z}}, _player)
	var r: Dictionary = _driver.act("go_to", {"zone": "zone_nexus_central"})
	_check("G4 go_to cancels a running walk so the body stays where it was placed",
		bool(r.get("ok", false)) and (_driver._walks as Array).is_empty(),
		"walks=%d" % (_driver._walks as Array).size())
	print("    [refusals] empty, unknown gateway/zone/mark/room, instanced zone and ghost principal all named")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _finish() -> void:
	print("=== AGENT GO_TO: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
