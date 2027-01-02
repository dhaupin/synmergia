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
##   F0 the room's session book opened with the hero and its horde is running
##   F1 moving on real input resets the dungeon AFK clock (the sweep keeps it)
##   F2 taking a landed blow resets the dungeon AFK clock (the sweep keeps it)
##   F3 an idle AFK return puts the hero home, stops the horde, hides the
##      banner and frees the room's slab and shell (the world is back on screen)
##   G  re-joining opens a FRESH room (new walls, a fresh horde, the banner
##      back) with the globe off again, on one floor line
##   H  fails-first: a body NOT in a room still walks the seam door, and a
##      voluntary exit drops the session member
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
	var horde = root.get_node_or_null("HordeEventService")
	var ready_ok: bool = boot != null and zm != null and es != null and svc != null \
		and ins != null and horde != null
	_check("A the globe boot, the zone door, the spawn door, the instance door and the horde door load", ready_ok,
		"boot=%s zones=%s entities=%s spawn=%s instances=%s horde=%s" % [str(boot != null), str(zm != null),
			str(es != null), str(svc != null), str(ins != null), str(horde != null)])
	if not ready_ok:
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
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
	var bar: Control = globe.find_child("HordeBar", true, false) as Control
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
	var hid: String = str(horde.active_horde_in_zone(room)) if room != "" else ""
	_check("C a join seats the hero in a room and the globe is not drawn there",
		bool(joined.get("capacity_ok")) and room != "" and zone_now == room
			and zm.is_room_id(zone_now) and world_root != null and not world_root.visible,
		"joined=%s room='%s' zone='%s' world_root.visible=%s at %s" % [
			str(bool(joined.get("capacity_ok"))), room, zone_now,
			str(world_root != null and world_root.visible), str(hero.global_position)])
	_check("C2 the room's horde started and the HUD banner shows it",
		hid != "" and bar != null and bar.visible and str(bar.call("active_horde_id")) == hid,
		"horde '%s', bar=%s visible=%s active='%s'" % [hid, str(bar != null),
			str(bar != null and bar.visible), str(bar.call("active_horde_id")) if bar != null else ""])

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

	# -- F0/F1 the dungeon AFK clock: moving resets it --------------------
	var session_open: Dictionary = ins._dungeon_sessions.get(room, {})
	_check("F0 the room's session book opened with the hero and its horde is running",
		not session_open.is_empty()
			and (session_open.get("members", []) as Array).has(hero_id)
			and hid != "",
		"session members=%s horde='%s'" % [str(session_open.get("members", [])), hid])
	ins.call("_age_dungeon_session", room, 0.0, 200.0)
	var before_move: Vector3 = hero.global_position
	Input.action_press("move_forward")
	for _i in range(15):
		await physics_frame
	Input.action_release("move_forward")
	var moved: float = hero.global_position.distance_to(before_move)
	ins.call("_sweep_dungeon_sessions")
	var still_in: bool = ins._dungeon_sessions.has(room) \
		and (ins._dungeon_sessions[room].get("members", []) as Array).has(hero_id) \
		and str(zm.get_entity_zone_id(hero)) == room
	_check("F1 moving resets the AFK clock: the sweep keeps a walking hero in the room",
		moved > 0.1 and still_in,
		"walked %.2f m, session kept=%s, zone '%s'" % [
			moved, str(still_in), str(zm.get_entity_zone_id(hero))])

	# -- F2 taking a landed blow resets the dungeon AFK clock -------------
	ins.call("_age_dungeon_session", room, 0.0, 200.0)
	# The room's entry grace is a shield, not a hit: take it back so the blow
	# really lands (the leg measures the damage door, not the shield).
	zm.revoke_room_entry_shield(hero)
	var hp_before: int = int(hero.health_component.current_health)
	var dealt: int = int(hero.take_damage(5, null, "physical", false))
	ins.call("_sweep_dungeon_sessions")
	var still_in_after_hit: bool = ins._dungeon_sessions.has(room) \
		and (ins._dungeon_sessions[room].get("members", []) as Array).has(hero_id) \
		and str(zm.get_entity_zone_id(hero)) == room
	_check("F2 taking damage resets the AFK clock: the sweep keeps a hit hero in the room",
		dealt > 0 and int(hero.health_component.current_health) < hp_before and still_in_after_hit,
		"dealt %d (HP %d -> %d), session kept=%s, zone '%s'" % [
			dealt, hp_before, int(hero.health_component.current_health),
			str(still_in_after_hit), str(zm.get_entity_zone_id(hero))])

	# -- F3 the idle AFK return: home, horde stopped, banner hidden, walls freed
	var completed: Array = []
	horde.horde_completed.connect(func(done_id, ok): completed.append([str(done_id), bool(ok)]))
	var old_slab_id: int = slab.get_instance_id() if slab != null and is_instance_valid(slab) else 0
	var old_shell_id: int = shell.get_instance_id() if shell != null and is_instance_valid(shell) else 0
	ins.call("_age_dungeon_session", room, 0.0, 200.0)
	ins.call("_sweep_dungeon_sessions")
	for _i in range(20):
		await physics_frame
	var home_again: String = str(zm.get_entity_zone_id(hero))
	var room_gone: bool = zm.get_instance(room).is_empty() and not zm.is_room_id(room)
	var slab_freed: bool = slab == null or not is_instance_valid(slab)
	var shell_freed: bool = shell == null or not is_instance_valid(shell)
	var horde_stopped: bool = str(horde.active_horde_in_zone(room)) == ""
	var completed_false: bool = false
	for row in completed:
		if str(row[0]) == hid and not bool(row[1]):
			completed_false = true
	var bar_hidden: bool = bar != null and not bar.visible and str(bar.call("active_horde_id")) == ""
	_check("F3 an idle AFK return puts the hero home, stops the horde, hides the banner and frees the room's walls",
		not zm.is_body_in_room(hero) and home_again != "" and not zm.is_room_id(home_again)
			and world_root != null and world_root.visible
			and room_gone and slab_freed and shell_freed and horde_stopped
			and completed_false and bar_hidden and zm._room_lines.is_empty(),
		"zone '%s' at %s, world visible=%s, room gone=%s, slab freed=%s, shell freed=%s, horde stopped=%s, completed=%s, bar hidden=%s, lines=%d" % [
			home_again, str(hero.global_position), str(world_root != null and world_root.visible),
			str(room_gone), str(slab_freed), str(shell_freed), str(horde_stopped),
			str(completed), str(bar_hidden), zm._room_lines.size()])

	# -- G re-joining opens a FRESH room: new walls, fresh horde, banner back
	# A live AFK return happens after the 90 s kick window, so the instance
	# token has refilled; this gate rejoins at once, so clear the bucket (the
	# same seam the lobby probes use) and measure the rejoin, not the limiter.
	var qos = root.get_node_or_null("QoSService")
	if qos != null and "_rate_limit_buckets" in qos:
		(qos._rate_limit_buckets as Dictionary).erase(hero_id)
	var joined2: Dictionary = ins.call("join_dungeon", hero, ZONE)
	var room2: String = str(joined2.get("instance_id", ""))
	for _i in range(20):
		await physics_frame
	var slab2 = zm._room_floors.get(room2)
	var shell2 = zm._room_shells.get(room2)
	var hid2: String = str(horde.active_horde_in_zone(room2)) if room2 != "" else ""
	var fresh_geometry: bool = slab2 != null and is_instance_valid(slab2) \
		and slab2.get_instance_id() != old_slab_id \
		and shell2 != null and is_instance_valid(shell2) \
		and shell2.get_instance_id() != old_shell_id
	var bar_shows_fresh: bool = bar != null and bar.visible and str(bar.call("active_horde_id")) == hid2
	_check("G re-joining opens a FRESH room (new walls, a fresh horde, the banner back, ONE floor line)",
		bool(joined2.get("capacity_ok")) and room2 != "" and room2 != room
			and room_gone and str(zm.get_entity_zone_id(hero)) == room2
			and world_root != null and not world_root.visible
			and fresh_geometry and zm._room_lines.size() == 1
			and hid2 != "" and hid2 != hid and bar_shows_fresh,
		"joined=%s room '%s' (old '%s'), zone '%s', world visible=%s, fresh geometry=%s, lines=%d, horde '%s' (old '%s'), bar shows fresh=%s" % [
			str(bool(joined2.get("capacity_ok"))), room2, room, str(zm.get_entity_zone_id(hero)),
			str(world_root != null and world_root.visible), str(fresh_geometry),
			zm._room_lines.size(), hid2, hid, str(bar_shows_fresh)])

	# -- H fails-first: a body NOT in a room still walks the seam door -----
	ins.call("leave_room", hero_id)
	for _i in range(10):
		await physics_frame
	var session_dropped: bool = not ins._dungeon_sessions.has(room2)
	var out_zone: String = str(zm.get_entity_zone_id(hero))
	var other_res = zm.get_zone("zone_starter_plains")
	var walked: bool = other_res != null and bool(zm.call("perform_seamless_transition", hero, other_res)) \
		if out_zone != "" and not zm.is_room_id(out_zone) else false
	var back: bool = bool(zm.call("reassert_zone", hero, HOME_ZONE)) if (home_zone_res != null and home_zone_res.can_enter(hero)) else false
	_check("H fails-first: a body NOT in a room still walks the seam door (and a voluntary exit drops the session member)",
		session_dropped and not zm.is_body_in_room(hero) and out_zone != "" and not zm.is_room_id(out_zone)
			and walked and back and str(zm.get_entity_zone_id(hero)) == HOME_ZONE,
		"session dropped=%s, left the room into '%s', seam door -> %s, re-assert home -> %s, zone now '%s'" % [
			str(session_dropped), out_zone, str(walked), str(back), str(zm.get_entity_zone_id(hero))])

	# The room the rejoin opened is still live (a voluntary exit keeps it):
	# stop its horde and destroy it so the gate leaves nothing behind.
	var hid_left: String = str(horde.active_horde_in_zone(room2)) if room2 != "" else ""
	if hid_left != "":
		horde.stop_horde(hid_left, "test done")
	if room2 != "" and not zm.get_instance(room2).is_empty():
		zm.destroy_instance(room2)

	zm.entity_exit_zone(hero)
	es.unregister_entity(hero)
	await boot.teardown(globe, self)
	_finish()


func _finish() -> void:
	print("ROOM RENDER SCOPE: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
