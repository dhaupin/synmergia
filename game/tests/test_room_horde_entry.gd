## test_room_horde_entry -- a dungeon's own horde enters the room its player joined.
##
## Measured live (round 136): joining Gloamwood Depths logged
## `HordeEventService: auto-started 'vault_seal' from zone instance_0`, then
## six times `ZoneManager: Slime cannot enter zone instance_0`: the room's
## entry law asked a PLAYER's level (10) of a horde slime (level 1), so the
## banner counted `6 remaining` mobs that were in no zone. The entry law is a
## player admission law; a mob the zone's own spawner or horde places is not a
## visitor. This gate drives the real front door, the real auto-start and the
## real wave, and measures every mob the wave produced.
##
## Legs:
##   H0  the services, the globe, the hero and the horde service load
##   H1  the front door seats the hero in a room and the room's horde starts
##   H2  the wave's mobs are IN the room (the room's tracker names them)
##   H3  they stand on the room's floor line, inside the slab (the ring cap)
##   H4  every mob the wave produced is in THIS room, none in a world zone
##   H5  fails-first control: a level-1 PLAYER body is still refused the room
##
## Run: godot --headless --path game --script res://tests/test_room_horde_entry.gd
extends SceneTree

const EntityScript = preload("res://core/entities/entity.gd")
const ZONE: String = "zone_dungeon_forest_depths"
const HOME_ZONE: String = "zone_starter_plains"
const OPEN_WORLD_M: float = 20000.0
const HERO_LEVEL: int = 60
## The spawn queue drains at MAX_SPAWNS_PER_FRAME (8), so one wave lands in a
## frame or two; the margin only lets the horde's own process pass run.
const DRAIN_FRAMES: int = 20
## Feet on the room's own floor line, to the centimetre that matters.
const FLOOR_TOL_M: float = 0.10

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
	var es = root.get_node_or_null("EntityService")
	var zm = root.get_node_or_null("ZoneManager")
	var ins = root.get_node_or_null("InstanceService")
	var horde = root.get_node_or_null("HordeEventService")
	var GP: GDScript = load("res://entities/globe_player.gd")
	var ready_ok: bool = boot != null and es != null and zm != null and ins != null \
		and horde != null and GP != null
	_check("H0 the globe boot, the services, the horde and the player body load", ready_ok,
		"boot=%s entities=%s zones=%s instances=%s horde=%s player=%s" % [
			str(boot != null), str(es != null), str(zm != null), str(ins != null),
			str(horde != null), str(GP != null)])
	if not ready_ok:
		_finish()
		return
	if zm._zones.is_empty() and zm.has_method("load_zones"):
		zm.load_zones()
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	if globe == null:
		_check("H0b the globe boots (the room's horde was NOT measured)", false, "")
		_finish()
		return
	var hero: Node3D = _body(GP, "HordeRoomHero", HERO_LEVEL)
	globe.add_child(hero)
	await process_frame
	es.register_entity(hero, null, str(hero.entity_id))
	var home = zm.get_zone(HOME_ZONE)
	if home != null:
		zm.entity_enter_zone(hero, home)
	var joined: Dictionary = ins.join_dungeon(hero, ZONE)
	var room: String = str(joined.get("instance_id", ""))
	var seated: bool = bool(joined.get("capacity_ok")) and room != "" \
		and str(zm.get_entity_zone_id(hero)) == room
	var hid: String = str(horde.active_horde_in_zone(room)) if room != "" else ""
	_check("H1 the front door seats the hero in a room and the room's horde starts",
		seated and hid != "", "joined=%s room '%s' horde '%s'" % [
			str(bool(joined.get("capacity_ok"))), room, hid])
	if not seated or hid == "":
		await _cleanup(globe, hero, room, "", zm, es, boot)
		_finish()
		return
	for _i in range(DRAIN_FRAMES):
		await process_frame
	var frame: Dictionary = zm.resolve_zone_or_room(room)
	var seat: Vector3 = frame.get("seat", Vector3.ZERO)
	var floor_y: float = seat.y
	var hall: float = float(zm.ROOM_HALL_M)
	var mobs: Array = []
	for eid in es._entities.keys():
		var e = es._entities[eid]
		if e == null or not is_instance_valid(e):
			continue
		if not ("entity_type" in e) or int(e.entity_type) != int(EntityScript.EntityType.ENEMY):
			continue
		if str(zm.get_entity_zone_id(e)) == room:
			mobs.append(e)
	var floor_ok: bool = true
	var inside_ok: bool = true
	var worst_floor: float = 0.0
	var worst_flat: float = 0.0
	for m in mobs:
		var p: Vector3 = (m as Node3D).global_position
		worst_floor = maxf(worst_floor, absf(p.y - floor_y))
		var flat: float = Vector2(p.x - seat.x, p.z - seat.z).length()
		worst_flat = maxf(worst_flat, flat)
	_check("H2 the wave's mobs are IN the room (the room's tracker names them)",
		mobs.size() > 0, "%d mob(s) tracked in '%s'" % [mobs.size(), room])
	_check("H3 they stand on the room's floor line, inside the slab",
		mobs.size() > 0 and worst_floor <= FLOOR_TOL_M and worst_flat <= hall + 0.5,
		"%d mob(s), worst |y - %.3f| = %.3f m, worst flat %.2f m of hall %.1f m" % [
			mobs.size(), floor_y, worst_floor, worst_flat, hall])
	# EVERY MOB THE WAVE PRODUCED, AND NOBODY ELSE'S: the horde's own ledger
	# names the ids it spawned; before the fix those ids were tracked by a
	# world zone (the seamless detector claimed them) or by no zone at all.
	var state: Dictionary = horde._hordes.get(hid, {})
	var spawned_ids: Array = state.get("mobs_spawned_ids", [])
	var in_room: int = 0
	var elsewhere: int = 0
	for sid in spawned_ids:
		var e = es.get_entity(str(sid))
		if e == null or not is_instance_valid(e):
			continue
		var z: String = str(zm.get_entity_zone_id(e))
		if z == room:
			in_room += 1
		elif z != "":
			elsewhere += 1
	_check("H4 every mob the wave produced is in THIS room, none in a world zone",
		spawned_ids.size() > 0 and in_room == spawned_ids.size() and elsewhere == 0,
		"spawned %d, in room %d, in a world zone %d, wave state '%s'" % [
			spawned_ids.size(), in_room, elsewhere, str(state.get("state", ""))])
	# FAILS-FIRST CONTROL: the player gate still refuses a low body at the room.
	var low: Node3D = _body(GP, "HordeRoomLowHero", 1)
	globe.add_child(low)
	await process_frame
	es.register_entity(low, null, str(low.entity_id))
	var room_zone = zm.get_zone(room)
	var allowed: bool = zm.can_enter_zone(low, room)
	var entered: bool = room_zone != null and zm.entity_enter_zone(low, room_zone)
	_check("H5 a level-1 PLAYER body is still refused the level-10 room",
		room_zone != null and not allowed and not entered
			and str(zm.get_entity_zone_id(low)) != room,
		"can_enter_zone=%s entity_enter_zone=%s zone '%s' refusal '%s'" % [
			str(allowed), str(entered), str(zm.get_entity_zone_id(low)),
			str(room_zone.entry_refusal(low)) if room_zone != null else ""])
	es.unregister_entity(low)
	low.queue_free()
	await _cleanup(globe, hero, room, hid, zm, es, boot)
	_finish()


func _cleanup(globe, hero, room: String, hid: String, zm, es, boot) -> void:
	if hid != "" and root.has_node("HordeEventService"):
		var horde = root.get_node("HordeEventService")
		if horde != null and horde.has_method("stop_horde"):
			horde.stop_horde(hid, "test done")
	if room != "" and zm != null:
		zm.entity_exit_zone(hero)
		zm.destroy_instance(room)
	if es != null and hero != null and is_instance_valid(hero):
		es.unregister_entity(hero)
	if hero != null and is_instance_valid(hero):
		hero.queue_free()
	await process_frame
	if boot != null and globe != null:
		await boot.teardown(globe, self)


func _finish() -> void:
	print("ROOM HORDE ENTRY: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## One real player body, built the way a session builds it.
func _body(GP: GDScript, body_name: String, level: int) -> Node3D:
	var body: Node3D = GP.new()
	body.name = body_name
	body.entity_id = body_name.to_lower()
	body.display_name = body_name
	body.level = level
	return body
