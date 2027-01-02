## test_arena_afk_kick -- the AFK backstop reaches a BOUT room.
##
## A bout is a SCENE (ArenaInstance), not a dungeon room, and the AFK sweep
## used to read only the dungeon session book. The coliseum therefore kept an
## idle body forever: measured live, 100 s idle left the Rooms board reading
## "In this room: Haven Coliseum -- 1/12 here". The bout book now opens on the
## same door and the sweep returns the body home and closes the room.
##
## Legs, on the real globe boot and the real bout front door:
##   A  the services load
##   B  the coliseum record is a bout and the globe boots with its player
##   C  join_bout books the bout session and seats the body in the room
##   D  a note of activity after a 200 s age keeps the body (the clock resets)
##   E  90.5 s idle returns the body home, closes the bout and destroys the room
##
## Run: godot --headless --path game --script res://tests/test_arena_afk_kick.gd
extends SceneTree

const ZONE: String = "zone_arena_coliseum"
const OPEN_WORLD_M: float = 20000.0
const AFK_WINDOW_S: float = 90.0
const PAST_WINDOW_S: float = 90.5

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
	var ins = root.get_node_or_null("InstanceService")
	var ds = root.get_node_or_null("DataService")
	var rooms = root.get_node_or_null("ArenaRoomService")
	var host = root.get_node_or_null("BoutHostService")
	var ready_ok: bool = boot != null and zm != null and es != null and ins != null \
			and ds != null and rooms != null and host != null
	_check("A the globe boot, the bout host and the AFK services load", ready_ok,
			"boot=%s zones=%s entities=%s instances=%s data=%s rooms=%s host=%s" % [
				str(boot != null), str(zm != null), str(es != null), str(ins != null),
				str(ds != null), str(rooms != null), str(host != null)])
	if not ready_ok:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	if zone == null:
		_check("A2 the coliseum record resolves", false, ZONE)
		_finish()
		return
	zm.load_zones()
	var kind: String = str(ins.zone_kind(ZONE))
	_check("B the coliseum is a bout, not a dungeon", kind == "bout",
			"kind='%s' level=%d" % [kind, int(zone.level_requirement)])
	if kind != "bout":
		_finish()
		return
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	var hero = boot.player(globe) if globe != null else null
	_check("B2 the globe boots with its own player body", globe != null and hero != null,
			"globe=%s player=%s" % [str(globe != null), str(hero != null)])
	if globe == null or hero == null:
		_finish()
		return
	es.register_entity(hero, null, str(hero.entity_id))
	for _i in range(30):
		await physics_frame
	var hero_id: String = str(hero.entity_id)
	var home_zone: String = str(zm.get_entity_zone_id(hero))
	var home_pos: Vector3 = hero.global_position

	# -- C the real bout front door books a session and seats the body
	var joined: Dictionary = ins.join_bout(hero, ZONE)
	var room: String = str(joined.get("instance_id", ""))
	for _i in range(30):
		await physics_frame
	var in_room: bool = bool(joined.get("capacity_ok")) and room != "" \
			and str(zm.get_entity_zone_id(hero)) == room and zm.is_body_in_room(hero)
	var booked: bool = room != "" and ins._bout_sessions.has(room) \
			and (ins._bout_sessions[room].get("members", []) as Array).has(hero_id)
	_check("C join_bout books the bout session and seats the body in the room",
			in_room and booked,
			"joined=%s room='%s' zone='%s' booked=%s at %s" % [
				str(bool(joined.get("capacity_ok"))), room, str(zm.get_entity_zone_id(hero)),
				str(booked), str(hero.global_position)])
	if not in_room or not booked:
		await _teardown(globe, hero, room, zm, es, boot)
		_finish()
		return

	# -- D activity resets the clock
	ins._age_bout_session(room, 0.0, PAST_WINDOW_S)
	ins.note_instance_activity(hero_id)
	ins._sweep_dungeon_sessions()
	var kept: bool = ins._bout_sessions.has(room) \
			and (ins._bout_sessions[room].get("members", []) as Array).has(hero_id) \
			and str(zm.get_entity_zone_id(hero)) == room
	_check("D a note of activity after a 200 s age keeps the body (the clock resets)",
			kept, "session kept=%s zone='%s'" % [str(kept), str(zm.get_entity_zone_id(hero))])

	# -- E 90.5 s idle returns the body, closes the bout and destroys the room
	ins._age_bout_session(room, 0.0, PAST_WINDOW_S)
	ins._sweep_dungeon_sessions()
	for _i in range(20):
		await physics_frame
	var home_again: String = str(zm.get_entity_zone_id(hero))
	var session_gone: bool = not ins._bout_sessions.has(room)
	var room_gone: bool = zm.get_instance(room).is_empty() and not zm.is_room_id(room)
	var bout = rooms.room_by_id(room)
	var bout_gone: bool = bout == null or not is_instance_valid(bout)
	var home_ok: bool = home_again == home_zone and not zm.is_body_in_room(hero) \
			and hero.global_position.distance_to(home_pos) <= 2.0
	_check("E 90.5 s idle returns the body home, closes the bout and destroys the room",
			session_gone and home_ok and room_gone and bout_gone,
			"session gone=%s, home '%s' (was '%s') at %s (home %s), room gone=%s, bout gone=%s" % [
				str(session_gone), home_again, home_zone, str(hero.global_position),
				str(home_pos), str(room_gone), str(bout_gone)])

	await _teardown(globe, hero, room, zm, es, boot)
	_finish()


func _teardown(globe, hero, room: String, zm, es, boot) -> void:
	var ins = root.get_node_or_null("InstanceService")
	if room != "" and zm != null and zm.is_room_id(room):
		if hero != null and is_instance_valid(hero) and zm.is_body_in_room(hero):
			zm.entity_exit_zone(hero)
		if ins != null and ins.has_method("_close_empty_bout"):
			ins._close_empty_bout(room)
		if not zm.get_instance(room).is_empty():
			zm.destroy_instance(room)
	if es != null and hero != null:
		es.unregister_entity(hero)
	if hero != null and is_instance_valid(hero):
		hero.queue_free()
	await boot.teardown(globe, self)


func _finish() -> void:
	print("ARENA AFK KICK: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
