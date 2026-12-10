## test_instance_release.gd - destroying a room lets go of the bodies inside it.
##
## The measured defect: `ZoneManager.destroy_instance` cleared the room record's
## `players`/`enemies` lists and erased the room, but never released the BODIES,
## so `_entity_zones[hero]` kept pointing at the dead room. The next room's
## spawn then reached `entity_exit_zone`, which does
## `_players_in_zone[dead_room].erase(...)` -- and `destroy_instance` had already
## erased that key, so the run raised
## "Invalid access to property or key 'instance_0'" and aborted the coroutine.
## The world loop worked around it by walking the hero out before tearing the
## room down, which hid the defect instead of fixing it.
##
## A release is bookkeeping, not a transition: nothing is spawned, nobody is
## teleported, no zone is entered. The body simply stops being tracked as
## standing anywhere, and releasing twice is a no-op.
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
## Instance creation is rate limited per owner (one token per 20 s), so each
## room here uses its own owner -- a reused id would be refused by the limiter
## and the law under test would never speak.
const OWNER_A: String = "release_owner_a"
const OWNER_B: String = "release_owner_b"
const OWNER_C: String = "release_owner_c"
const HERO_A: String = "release_hero_a"
const HERO_B: String = "release_hero_b"

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


## One hero body, registered. The level is authored because a room's entry law
## is a real gate this gate must respect.
func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	# A test that ran no checks proves nothing; the craft lane met a parse error
	# that killed _run before any check and the runner still reported PASS.
	if _pass + _fail == 0:
		printerr("test_instance_release: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== instance release: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== instance release: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SpawnService")
	_check(zm != null and ds != null and svc != null,
		"ZoneManager + DataService + SpawnService are up")
	if zm == null or ds == null or svc == null:
		_finish()
		return
	var zone = ds.get_zone(ZONE)
	_check(zone != null and bool(zone.is_instanced),
		"the depths zone is authored and declares itself instanced")
	# A --script boot has no persisted zone store; register the authored record
	# the same way the other instance gates do.
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))

	var hero_a = await _hero(HERO_A, 60)
	var hero_b = await _hero(HERO_B, 60)
	hero_a.global_position = Vector3(12, 0, 8)
	hero_b.global_position = Vector3(-12, 0, 8)
	var pos_a: Vector3 = hero_a.global_position
	var pos_b: Vector3 = hero_b.global_position

	# --- 1. two bodies stand in one room --------------------------------------
	var room_a: String = zm.create_instance(ZONE, OWNER_A)
	_check(room_a != "", "the owner gets a depths room (%s)" % room_a)
	var room_zone = zm.get_zone(room_a)
	_check(room_zone != null, "and the room is a zone bodies can stand in")
	var entered_a: bool = zm.entity_enter_zone(hero_a, room_zone) if room_zone != null else false
	var entered_b: bool = zm.entity_enter_zone(hero_b, room_zone) if room_zone != null else false
	_check(entered_a and entered_b, "both bodies enter it through the real door")
	_check(str(zm.get_entity_zone_id(hero_a)) == room_a
			and str(zm.get_entity_zone_id(hero_b)) == room_a,
		"and both are tracked in it")

	# --- 2. destroying the room releases them --------------------------------
	var torn: bool = zm.destroy_instance(room_a)
	_check(torn, "the room tears down")
	var after_a: String = str(zm.get_entity_zone_id(hero_a))
	var after_b: String = str(zm.get_entity_zone_id(hero_b))
	_check(after_a != room_a and after_b != room_a,
		"no body still points at the dead room (a='%s' b='%s')" % [after_a, after_b])
	_check(after_a == "" and after_b == "",
		"both are released, not re-homed somewhere unexpected")
	_check(hero_a.global_position.is_equal_approx(pos_a)
			and hero_b.global_position.is_equal_approx(pos_b),
		"a release is not a transition: nobody moved (a=%s b=%s)" % [
			str(hero_a.global_position), str(hero_b.global_position)])
	_check(not zm.entity_exit_zone(hero_a),
		"releasing an already-released body is a clean no-op")

	# --- 3. the NEXT room spawns with no stale-id error ----------------------
	var room_b: String = zm.create_instance(ZONE, OWNER_B)
	_check(room_b != "" and room_b != room_a, "a second room mints (%s)" % room_b)
	await process_frame
	await process_frame
	var boss_b = svc.get_instance_boss(room_b)
	_check(boss_b != null and is_instance_valid(boss_b),
		"its boss stands after a destroyed room, with no stale zone id to trip over")
	if boss_b != null and is_instance_valid(boss_b):
		_check(str(zm.get_entity_zone_id(boss_b)) == room_b,
			"and the boss is tracked in its own room, not the dead one")

	# --- 4. a body already out is a no-op for the destroy --------------------
	var room_c: String = zm.create_instance(ZONE, OWNER_C)
	_check(room_c != "", "a third room mints (%s)" % room_c)
	var room_c_zone = zm.get_zone(room_c)
	if room_c_zone != null:
		zm.entity_enter_zone(hero_a, room_c_zone)
	var left: bool = zm.entity_exit_zone(hero_a)
	_check(left and str(zm.get_entity_zone_id(hero_a)) == "",
		"the hero leaves by the ordinary door first")
	var torn_c: bool = zm.destroy_instance(room_c)
	_check(torn_c and zm.get_instance(room_c).is_empty(),
		"destroying a room whose body already left is a clean teardown")
	_check(str(zm.get_entity_zone_id(hero_a)) == "",
		"and still leaves nobody pointing at it")

	_finish()
