## test_room_render_scope -- a dungeon room is its own space: the world is not
## drawn there, and the seam law never pulls a room body back into the world.
##
## Measured live (round 137, frames eyes3791_*.png):
##   * A LATER join of Gloamwood Depths (same room instance_0, same boss) drew
##     the open-world MEADOW inside the room: the clipmap terrain and its grass
##     cut through the room's slab and walls. The room's floor line is the
##     zone's own planar point dropped by `instance_room_depth`, held in the
##     WORLD's coordinates; on the boot globe (up = +X at the village pole) that
##     line lies 120 m along the surface, so the room box straddles the planet.
##   * The boot zone's re-assert ran after the join and moved the hero from
##     instance_0 into zone_village_center while it stood in the room
##     (`Player seamless transitioned instance_0 -> zone_village_center`), so
##     the room lost its zone: the HUD and minimap fell back to the village and
##     the room's shield was revoked. `check_seamless_transition` refused room
##     bodies; `reassert_zone` and `perform_seamless_transition` did not ask.
##
## Legs, on the real globe boot and the real dungeon front door:
##   A  the services, the globe, its scene player and the room door load
##   B  in the village the world is drawn (world_root visible), the control
##   C  a join seats the hero in a room, and the globe is NOT drawn there
##   D  the room's slab, shell and the boss's mounted body are in the tree
##   E  the boot re-assert and the seam door refuse to move a room body
##   F  an AFK return puts the hero home and the world back on screen
##   G  re-joining the SAME room turns the globe off again, on one floor line
##   H  fails-first: a body NOT in a room still walks the seam door
##
## Run: godot --headless --path game --script res://tests/test_room_render_scope.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const HOME_ZONE: String = "zone_village_center"
const OTHER_ZONE: String = "zone_village_center"
## The live globe radius (the shipped world).
const OPEN_WORLD_M: float = 20000.0

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _run() -> void:
	await process_frame
	var boot = load("res://tests/support/globe_boot.gd")
	var zm = root.get_node_or_null("ZoneManager")
	var es = root.get_node_or_null("EntityService")
	var svc = root.get_node_or_null("SpawnService")
	var ins = root.get_node_or_null("InstanceService")
	var ready_ok: bool = boot != null and zm != null and es != null and svc != null and ins != null
	_check("A the globe boot, the zone door, the spawn door and the instance door load", ready_ok,
		"boot=%s zones=%s entities=%s spawn=%s instances=%s" % [str(boot != null), str(zm != null),
			str(es != null), str(svc != null), str(ins != null)])
	if not ready_ok:
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M)
	var hero = boot.player(globe) if globe != null else null
	_check("A2 the globe boots with its own scene player", globe != null and hero != null,
		"globe=%s player=%s" % [str(globe != null), str(hero != null)])
	if globe == null or hero == null:
		_finish()
		return
	hero.level = 60
	es.register_entity(hero, null, str(hero.entity_id))
	for _i in range(40):
		await physics_frame
	var world_root: Node3D = globe.get("world_root")
	var hero_id: String = str(hero.entity_id)
	var home_zone: String = str(zm.get_entity_zone_id(hero))

	# -- B the control: on the globe the world is drawn -------------------
	_check("B in the village the world root is drawn and the hero is tracked there",
		world_root != null and world_root.visible and home_zone == HOME_ZONE,
		"world_root.visible=%s zone '%s' at %s" % [
			str(world_root != null and world_root.visible), home_zone, str(hero.global_position)])

	# -- C the join: the room takes over, the globe goes off screen --------
	var joined: Dictionary = ins.call("join_dungeon", hero, ZONE)
	var room: String = str(joined.get("instance_id", ""))
	for _i in range(20):
		await physics_frame
	var zone_now: String = str(zm.get_entity_zone_id(hero))
	_check("C a join seats the hero in a room and the globe is not drawn there",
		bool(joined.get("capacity_ok")) and room != "" and zone_now == room
			and zm.is_room_id(zone_now) and world_root != null and not world_root.visible,
		"joined=%s room='%s' zone='%s' world_root.visible=%s at %s" % [
			str(bool(joined.get("capacity_ok"))), room, zone_now,
			str(world_root != null and world_root.visible), str(hero.global_position)])

	# -- D the room's own geometry and the boss's mounted body ------------
	var room_frame: Dictionary = zm.resolve_zone_or_room(room)
	var seat: Vector3 = room_frame.get("seat", Vector3.ZERO)
	var slab = zm._room_floors.get(room)
	var shell = zm._room_shells.get(room)
	var boss = svc.get_instance_boss(room)
	var boss_root: Node3D = null
	if boss != null and is_instance_valid(boss):
		boss_root = (boss as Node).get_node_or_null("ModelRoot") as Node3D
	var boss_gap: float = -1.0
	if boss != null and is_instance_valid(boss):
		boss_gap = Vector2((boss as Node3D).global_position.x - seat.x,
			(boss as Node3D).global_position.z - seat.z).length()
	_check("D the room's slab, shell and the boss's mounted body are in the tree",
		slab != null and is_instance_valid(slab) and (slab as Node3D).is_inside_tree()
			and shell != null and is_instance_valid(shell) and (shell as Node3D).is_inside_tree()
			and absf((slab as Node3D).global_position.y - seat.y) < 0.01
			and boss_root != null and boss_root.visible and boss_root.is_visible_in_tree()
			and boss_gap >= 0.0 and boss_gap <= 20.0,
		"seat %s slab_y %.2f shell_children %d; boss '%s' at %s (%.1f m from the seat), ModelRoot visible %s (in tree %s)" % [
			str(seat), (slab as Node3D).global_position.y if slab != null and is_instance_valid(slab) else 0.0,
			(shell as Node).get_child_count() if shell != null and is_instance_valid(shell) else 0,
			("entity" if boss != null else "none") if boss != null else "none",
			str((boss as Node3D).global_position) if boss != null and is_instance_valid(boss) else "none",
			boss_gap, str(boss_root != null and boss_root.visible),
			str(boss_root != null and boss_root.is_visible_in_tree())])

	# -- E the seam law never moves a room body ----------------------------
	var home_zone_res = zm.get_zone(HOME_ZONE)
	var re_ok: bool = bool(zm.call("reassert_zone", hero, HOME_ZONE))
	var seam_target = zm.call("check_seamless_transition", hero)
	var seam_ok: bool = home_zone_res != null and bool(zm.call("perform_seamless_transition", hero, home_zone_res))
	_check("E the boot re-assert and the seam door refuse to move a room body",
		not re_ok and seam_target == null and not seam_ok
			and str(zm.get_entity_zone_id(hero)) == room and zm.is_body_in_room(hero),
		"reassert -> %s, check -> %s, seam door -> %s, zone now '%s'" % [
			str(re_ok), str(seam_target), str(seam_ok), str(zm.get_entity_zone_id(hero))])

	# -- F the AFK return puts the hero home and the world back -----------
	ins.call("_age_dungeon_session", room, 0.0, 200.0)
	ins.call("_sweep_dungeon_sessions")
	for _i in range(20):
		await physics_frame
	var home_again: String = str(zm.get_entity_zone_id(hero))
	_check("F an AFK return puts the hero home and puts the world back on screen",
		not zm.is_body_in_room(hero) and home_again != "" and not zm.is_room_id(home_again)
			and world_root != null and world_root.visible,
		"zone '%s', at %s, world_root.visible=%s" % [home_again, str(hero.global_position),
			str(world_root != null and world_root.visible)])

	# -- G re-joining the same room: globe off again, one floor line ------
	var joined2: Dictionary = ins.call("join_dungeon", hero, ZONE)
	var room2: String = str(joined2.get("instance_id", ""))
	for _i in range(20):
		await physics_frame
	var slab2 = zm._room_floors.get(room2)
	var shell2 = zm._room_shells.get(room2)
	_check("G re-joining the same room turns the globe off again, on ONE floor line",
		bool(joined2.get("capacity_ok")) and room2 == room
			and str(zm.get_entity_zone_id(hero)) == room
			and world_root != null and not world_root.visible
			and slab2 == slab and shell2 == shell and zm._room_lines.size() == 1,
		"joined=%s room '%s' (first '%s') zone '%s' world_root.visible=%s slab same=%s shell same=%s lines=%d" % [
			str(bool(joined2.get("capacity_ok"))), room2, room, str(zm.get_entity_zone_id(hero)),
			str(world_root != null and world_root.visible), str(slab2 == slab),
			str(shell2 == shell), zm._room_lines.size()])

	# -- H fails-first: a body NOT in a room still walks the seam door -----
	ins.call("leave_room", hero_id)
	for _i in range(10):
		await physics_frame
	var out_zone: String = str(zm.get_entity_zone_id(hero))
	var other_res = zm.get_zone("zone_starter_plains")
	var walked: bool = other_res != null and bool(zm.call("perform_seamless_transition", hero, other_res)) \
		if out_zone != "" and not zm.is_room_id(out_zone) else false
	var back: bool = bool(zm.call("reassert_zone", hero, HOME_ZONE)) if (home_zone_res != null and home_zone_res.can_enter(hero)) else false
	_check("H fails-first: a body NOT in a room still walks the seam door",
		not zm.is_body_in_room(hero) and out_zone != "" and not zm.is_room_id(out_zone)
			and walked and back and str(zm.get_entity_zone_id(hero)) == HOME_ZONE,
		"left the room into '%s', seam door -> %s, re-assert home -> %s, zone now '%s'" % [
			out_zone, str(walked), str(back), str(zm.get_entity_zone_id(hero))])

	zm.entity_exit_zone(hero)
	es.unregister_entity(hero)
	await boot.teardown(globe, self)
	_finish()


func _finish() -> void:
	print("ROOM RENDER SCOPE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
