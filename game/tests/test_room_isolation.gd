## test_room_isolation -- two live rooms of ONE dungeon share a floor line and
## nothing else.
##
## The record owns a room's HEIGHT (`ZoneData.instance_room_depth`), so a second
## visit stands at the same y. Two rooms alive at once would then stack their
## bosses on one point and let a body fight across the door. The separation has
## two halves, both pinned here:
##   A  two live rooms answer ONE floor line, and different lateral slots
##   B  each room's boss stands on its own slot, at the same height
##   C  a blow lands inside one room and is refused across rooms (both ways)
##   D  a body in the open world is not part of a room's fight
##   E  a room that leaves frees its slot, and the next visit takes it back
##   F  a FULL ring stands every boss ON the floor, and a room past it is refused
##
## Run: godot --headless --path game --script res://tests/test_room_isolation.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const OPEN_ZONE: String = "zone_starter_plains"
const HIT: int = 40
const HEADROOM: int = 400

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> bool:
	if cond:
		_pass += 1
		print("PASS  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		printerr("FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	return cond


func _finish() -> void:
	print("---")
	print("test_room_isolation: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## A real Entity body with an id, a level the dungeon admits and player type,
## so the zone door tracks it like a hero.
func _body(E: GDScript, id: String) -> Node:
	var body = E.new()
	body.entity_id = id
	body.display_name = id
	body.level = 60
	body.entity_type = E.EntityType.PLAYER
	root.add_child(body)
	return body


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SpawnService")
	var df = root.get_node_or_null("DeathFeatures")
	if not _check("A the room services are up",
		zm != null and ds != null and svc != null and df != null,
		"zone=%s data=%s spawn=%s death=%s" % [
			str(zm != null), str(ds != null), str(svc != null), str(df != null)]):
		_finish()
		return
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))
	zm.register_zone(load("res://data/zones/%s.tres" % OPEN_ZONE))
	var zone = ds.get_zone(ZONE)

	var room_a: String = str(zm.create_instance(ZONE, "room_iso_a"))
	var room_b: String = str(zm.create_instance(ZONE, "room_iso_b"))
	if not _check("A-2 two live rooms of ONE dungeon mint",
		room_a != "" and room_b != "" and room_a != room_b,
		"%s / %s" % [room_a, room_b]):
		_finish()
		return
	await process_frame
	await process_frame

	var a: Dictionary = zm.resolve_zone_or_room(room_a)
	var b: Dictionary = zm.resolve_zone_or_room(room_b)
	var seat_a: Vector3 = a.get("seat", Vector3.ZERO)
	var seat_b: Vector3 = b.get("seat", Vector3.ZERO)
	var boss_a_pt: Vector3 = a.get("boss_seat", Vector3.ZERO)
	var boss_b_pt: Vector3 = b.get("boss_seat", Vector3.ZERO)
	_check("A-3 the two rooms answer ONE floor line (the record owns the height)",
		seat_a.is_equal_approx(seat_b) and seat_a.y <= -100.0,
		"%s vs %s" % [str(seat_a), str(seat_b)])
	_check("A-4 and their own lateral slots, 5 m or more apart, at one height",
		int(a.get("slot", -1)) != int(b.get("slot", -2))
			and Vector2(boss_a_pt.x - boss_b_pt.x, boss_a_pt.z - boss_b_pt.z).length() >= 4.99
			and absf(boss_a_pt.y - boss_b_pt.y) < 0.01,
		"slot %s/%s, boss %s vs %s" % [
			str(a.get("slot")), str(b.get("slot")), str(boss_a_pt), str(boss_b_pt)])

	var boss_a = svc.get_instance_boss(room_a)
	var boss_b = svc.get_instance_boss(room_b)
	if boss_a == null:
		boss_a = svc.spawn_instance_boss(room_a, zone, svc.world_boss_spec_for_zone(ZONE))
	if boss_b == null:
		boss_b = svc.spawn_instance_boss(room_b, zone, svc.world_boss_spec_for_zone(ZONE))
	_check("B each room armed its own boss",
		boss_a != null and boss_b != null,
		"%s / %s" % [str(boss_a != null), str(boss_b != null)])
	_check("B-2 each boss stands on its OWN slot, never on the other's",
		boss_a != null and boss_b != null
			and (boss_a as Node3D).global_position.is_equal_approx(boss_a_pt)
			and (boss_b as Node3D).global_position.is_equal_approx(boss_b_pt)
			and not (boss_a as Node3D).global_position.is_equal_approx(
				(boss_b as Node3D).global_position),
		"a %s, b %s" % [
			str((boss_a as Node3D).global_position) if boss_a != null else "none",
			str((boss_b as Node3D).global_position) if boss_b != null else "none"])

	var E: GDScript = load("res://core/entities/entity.gd")
	var ZoneDataScript: GDScript = load("res://core/schemas/zone_data.gd")
	var hero_a: Node = _body(E, "room_iso_hero_a")
	var mate_a: Node = _body(E, "room_iso_mate_a")
	var hero_b: Node = _body(E, "room_iso_hero_b")
	var outsider: Node = _body(E, "room_iso_outsider")
	await process_frame
	for body in [hero_a, mate_a, hero_b, outsider]:
		body.max_health = HEADROOM
		body.current_health = HEADROOM
	var seated_a: bool = zm.seat_in_instance(hero_a, room_a, seat_a + Vector3(0.0, 0.0, 2.0))
	var seated_mate: bool = zm.seat_in_instance(mate_a, room_a, seat_a + Vector3(0.0, 0.0, 4.0))
	var seated_b: bool = zm.seat_in_instance(hero_b, room_b, seat_b + Vector3(0.0, 0.0, 2.0))
	zm.entity_enter_zone(outsider, ds.get_zone(OPEN_ZONE))
	_check("C the bodies are seated in their own rooms (open body in the plains)",
		seated_a and seated_mate and seated_b
			and str(zm.get_entity_zone_id(hero_a)) == room_a
			and str(zm.get_entity_zone_id(hero_b)) == room_b
			and str(zm.get_entity_zone_id(outsider)) == OPEN_ZONE,
		"a=%s b=%s open=%s" % [str(zm.get_entity_zone_id(hero_a)),
			str(zm.get_entity_zone_id(hero_b)), str(zm.get_entity_zone_id(outsider))])
	# The seat door's entry shield answers first; this gate reads the ROOM law.
	for id in ["room_iso_hero_a", "room_iso_mate_a", "room_iso_hero_b"]:
		df.remove_invincibility(id, "test_room_isolation")

	var inside: int = int(hero_a.take_damage(HIT, mate_a))
	_check("C-2 a blow LANDS inside one room", inside > 0,
		"request %d -> %d, HP %d" % [HIT, inside, int(hero_a.current_health)])
	var across: int = int(hero_b.take_damage(HIT, hero_a))
	var back: int = int(hero_a.take_damage(HIT, hero_b))
	_check("C-3 a blow across two rooms is REFUSED both ways", across == 0 and back == 0,
		"hero_b <- hero_a %d, hero_a <- hero_b %d" % [across, back])
	var cross_boss: int = int(boss_a.take_damage(HIT, hero_b)) if boss_a != null else -1
	var own_boss: int = int(boss_a.take_damage(HIT, hero_a)) if boss_a != null else -1
	_check("C-4 a hero hits its OWN room's boss and not the other room's",
		cross_boss == 0 and own_boss > 0,
		"other-room %d, own-room %d" % [cross_boss, own_boss])
	var open_hit: int = int(hero_a.take_damage(HIT, outsider))
	var open_back: int = int(outsider.take_damage(HIT, hero_a))
	_check("D an open-world body is not part of a room's fight",
		open_hit == 0 and open_back == 0,
		"room <- open %d, open <- room %d" % [open_hit, open_back])

	var b_slot: int = int(b.get("slot", -1))
	var b_boss: Vector3 = boss_b_pt
	zm.destroy_instance(room_b)
	var room_c: String = str(zm.create_instance(ZONE, "room_iso_c"))
	var c: Dictionary = zm.resolve_zone_or_room(room_c)
	_check("E a destroyed room frees its slot; the next visit takes it back",
		room_c != "" and int(c.get("slot", -1)) == b_slot
			and (c.get("boss_seat", Vector3.ZERO) as Vector3).is_equal_approx(b_boss)
			and (c.get("seat", Vector3.ZERO) as Vector3).is_equal_approx(seat_a),
		"slot %d -> %d, boss %s -> %s" % [b_slot, int(c.get("slot", -1)), str(b_boss),
			str(c.get("boss_seat", Vector3.ZERO))])

	if room_c != "":
		zm.destroy_instance(room_c)

	# --- F. the boss slot ring never leaves the floor --------------------
	# The slab's half-span is ROOM_HALL_M, so a slot past ROOM_SLOT_MAX_M would
	# stand a boss in the air. The probe is NOT a dungeon (no horde id), so the
	# ring fills without a boss or a horde for every room; the slot law is the
	# same one a dungeon uses.
	var probe = ZoneDataScript.new()
	probe.id = "zone_slot_guard_probe"
	probe.display_name = "Slot Guard Probe"
	probe.is_instanced = true
	probe.instance_capacity = 5
	probe.zone_radius = 160.0
	var probe_seat_points: Array[Vector3] = [Vector3(5.0, 0.0, 5.0)]
	probe.spawn_points = probe_seat_points
	probe.bind_point = Vector3(5.0, 0.0, 5.0)
	zm.register_zone(probe)
	var max_slots: int = int(zm.max_room_slots())
	var floor_reach: float = float(zm.ROOM_SLOT_MAX_M)
	var hall: float = float(zm.ROOM_HALL_M)
	var made: Array = []
	var points: Dictionary = {}
	var on_floor: bool = true
	for i in range(max_slots):
		var rid: String = str(zm.create_instance(probe.id, "slot_guard_%d" % i))
		if rid == "":
			on_floor = false
			break
		made.append(rid)
		var fr: Dictionary = zm.resolve_zone_or_room(rid)
		var seat_i: Vector3 = fr.get("seat", Vector3.ZERO)
		var boss_i: Vector3 = fr.get("boss_seat", Vector3.ZERO)
		var reach: float = Vector2(boss_i.x - seat_i.x, boss_i.z - seat_i.z).length()
		if reach > floor_reach + 0.01 or absf(boss_i.y - seat_i.y) > 0.01:
			on_floor = false
		points["%d:%d" % [roundi(boss_i.x * 10.0), roundi(boss_i.z * 10.0)]] = true
	_check("F a FULL ring keeps every boss inside the floor reach",
		on_floor and made.size() == max_slots and floor_reach < hall - 0.01,
		"%d/%d rooms, reach %.1f m max of a %.1f m slab half-span, %d points" % [
			made.size(), max_slots, floor_reach, hall, points.size()])
	_check("F-2 each safe slot is its own point",
		points.size() == made.size(),
		"%d points for %d rooms" % [points.size(), made.size()])
	var over: String = str(zm.create_instance(probe.id, "slot_guard_over"))
	_check("F-3 a room past the safe slots is refused BY NAME, not stacked on one point",
		over == "", "create_instance -> '%s' (max %d)" % [over, max_slots])
	for rid in made:
		zm.destroy_instance(rid)
	zm.destroy_instance(room_a)
	await process_frame
	_finish()
