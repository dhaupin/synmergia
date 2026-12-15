## test_room_targeting -- a boss never picks a body from the OTHER room.
##
## Two live rooms of one dungeon share a floor line (the zone record owns the
## height, `ZoneData.instance_room_depth`), so a boss in room A sits inside the
## shared hall, well within aggro range of a hero in room B. The damage doors
## already refuse a blow across that door (`Entity.room_damage_blocks`); this
## gate pins the AGGRO half, so the brain cannot chase a body it cannot hit.
##
## Legs:
##   A  two rooms of one dungeon open on ONE floor line, with separate slots
##   B  each room arms its own boss through the real spawn door
##   C  both heroes are seated in their own room, the control in the open world
##   D  a boss accepts the body in ITS OWN room
##   E  fails-first: the same boss refuses the OTHER room's body
##   F  a body in the open world is not a room boss's target
##   G  the other boss mirrors D/E (own yes, other no)
##   H  a HELD target that leaves the room is dropped before the chase step
##
## The check is `EnemyAI._is_valid_target`, the one filter both of
## `_check_for_targets`'s loops pass through. The bodies are REAL Entity
## bodies tracked by ZoneManager, not stubs with a room id written on them.
##
## Run: godot --headless --path game --script res://tests/test_room_targeting.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"
const OPEN_ZONE: String = "zone_starter_plains"
const HERO_LEVEL: int = 60
## Past SPAWN_SANCTUARY_RADIUS (12 m): a room's seat IS its zone's authored
## spawn point, so a body standing on the seat is protected from a FRESH aggro
## by the sanctuary law -- a fact about the seat, not about the room door.
const STAND_OFF_M: float = 15.0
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
	print("test_room_targeting: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


## A real Entity body of the player kind: the kind `EntityService.is_enemy`
## and `EntityInterest.query_players` both read.
func _body(E: GDScript, id: String, team: int) -> Entity:
	var body = E.new()
	body.entity_id = id
	body.display_name = id
	body.level = HERO_LEVEL
	body.entity_type = E.EntityType.PLAYER
	body.team_id = team
	body.max_health = HEADROOM
	body.current_health = HEADROOM
	root.add_child(body)
	return body


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	var svc = root.get_node_or_null("SpawnService")
	var es = root.get_node_or_null("EntityService")
	var ready: bool = zm != null and ds != null and svc != null and es != null
	_check("A the room services are up", ready,
		"ZoneManager=%s DataService=%s SpawnService=%s EntityService=%s" % [
			str(zm != null), str(ds != null), str(svc != null), str(es != null)])
	if not ready:
		_finish()
		return
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE))
	zm.register_zone(load("res://data/zones/%s.tres" % OPEN_ZONE))

	# --- A. two live rooms of ONE dungeon -------------------------------
	var room_a: String = str(zm.create_instance(ZONE, "room_target_a"))
	var room_b: String = str(zm.create_instance(ZONE, "room_target_b"))
	_check("A two rooms of one dungeon open", room_a != "" and room_b != "",
		"%s / %s" % [room_a, room_b])
	if room_a == "" or room_b == "":
		_finish()
		return
	var frame_a: Dictionary = zm.resolve_zone_or_room(room_a)
	var frame_b: Dictionary = zm.resolve_zone_or_room(room_b)
	var seat: Vector3 = frame_a.get("seat", Vector3.ZERO)
	var boss_a_point: Vector3 = frame_a.get("boss_seat", Vector3.ZERO)
	var boss_b_point: Vector3 = frame_b.get("boss_seat", Vector3.ZERO)
	_check("A-2 they stand on ONE floor line with separate boss slots",
		(seat as Vector3).is_equal_approx(frame_b.get("seat", Vector3.ZERO))
			and int(frame_a.get("slot", -1)) != int(frame_b.get("slot", -2))
			and boss_a_point.distance_to(boss_b_point) >= 4.0
			and absf(boss_a_point.y - boss_b_point.y) < 0.01,
		"floor %s; bosses %s / %s (slots %s / %s)" % [str(seat),
			str(boss_a_point), str(boss_b_point),
			str(frame_a.get("slot", -1)), str(frame_b.get("slot", -2))])

	# --- B. each room's own boss ---------------------------------------
	var base_zone = ds.get_zone(ZONE)
	var boss_a = svc.get_instance_boss(room_a)
	var boss_b = svc.get_instance_boss(room_b)
	if boss_a == null and base_zone != null:
		boss_a = svc.spawn_instance_boss(room_a, base_zone, svc.world_boss_spec_for_zone(ZONE))
	if boss_b == null and base_zone != null:
		boss_b = svc.spawn_instance_boss(room_b, base_zone, svc.world_boss_spec_for_zone(ZONE))
	await process_frame
	_check("B each room armed its own boss", boss_a != null and boss_b != null and boss_a != boss_b,
		"%s / %s" % [str(boss_a.get("entity_id")) if boss_a != null else "none",
			str(boss_b.get("entity_id")) if boss_b != null else "none"])
	if boss_a == null or boss_b == null:
		_finish()
		return
	# The boss is the hostile side; two DIFFERENT non-zero team ids are what
	# `EntityService.is_enemy` reads, so the test states the sides it means.
	boss_a.team_id = 1
	boss_b.team_id = 1

	# --- C. real bodies, tracked by the seat door ----------------------
	var E: GDScript = load("res://core/entities/entity.gd")
	var hero_a = _body(E, "room_target_hero_a", 2)
	var hero_b = _body(E, "room_target_hero_b", 2)
	var outsider = _body(E, "room_target_open", 2)
	await process_frame
	var stand: Vector3 = seat + Vector3(0.0, 0.0, STAND_OFF_M)
	var seated_a: bool = zm.seat_in_instance(hero_a, room_a, stand)
	var seated_b: bool = zm.seat_in_instance(hero_b, room_b, stand)
	var open_zone = zm.get_zone(OPEN_ZONE)
	var in_open: bool = open_zone != null and zm.entity_enter_zone(outsider, open_zone)
	_check("C both heroes are seated in their own room and the control is in the open world",
		seated_a and seated_b and in_open
			and str(zm.get_entity_zone_id(hero_a)) == room_a
			and str(zm.get_entity_zone_id(hero_b)) == room_b
			and str(zm.get_entity_zone_id(outsider)) == OPEN_ZONE,
		"hero_a=%s hero_b=%s control=%s" % [str(zm.get_entity_zone_id(hero_a)),
			str(zm.get_entity_zone_id(hero_b)), str(zm.get_entity_zone_id(outsider))])
	# The seat door's entry shield is not what this gate reads.
	var df = root.get_node_or_null("DeathFeatures")
	if df != null:
		for id in ["room_target_hero_a", "room_target_hero_b"]:
			df.remove_invincibility(id, "test_room_targeting")

	# --- D/E/F/G. the one filter the brain reads -----------------------
	var ai_a = boss_a.get("_ai")
	var ai_b = boss_b.get("_ai")
	var have_brains: bool = ai_a != null and ai_b != null \
		and ai_a.has_method("_is_valid_target") and ai_b.has_method("_is_valid_target")
	_check("D each room's boss carries its brain", have_brains,
		"ai_a=%s ai_b=%s" % [str(ai_a != null), str(ai_b != null)])
	if not have_brains:
		_finish()
		return
	_check("D-2 a boss accepts the body in ITS OWN room",
		bool(ai_a._is_valid_target(hero_a)), "boss_a -> hero_a")
	_check("E fails-first: the same boss REFUSES the body in the OTHER room",
		not bool(ai_a._is_valid_target(hero_b)), "boss_a -> hero_b")
	_check("F a body in the open world is not a room boss's target",
		not bool(ai_a._is_valid_target(outsider)), "boss_a -> open-world body")
	# The SAME body passes once it STANDS in this room: the only thing that
	# changed is the tracked room, so E is the room door's answer and not a side
	# effect of the faction test.
	var moved: bool = zm.seat_in_instance(hero_b, room_a, stand + Vector3(0.0, 0.0, 2.0))
	_check("E-2 the same body passes once it stands in this room",
		moved and bool(ai_a._is_valid_target(hero_b)),
		"hero_b tracked in %s, boss_a accepts it" % str(zm.get_entity_zone_id(hero_b)))
	zm.seat_in_instance(hero_b, room_b, stand)
	_check("E-3 and is refused again once it stands back in its own room",
		str(zm.get_entity_zone_id(hero_b)) == room_b and not bool(ai_a._is_valid_target(hero_b)),
		"hero_b tracked in %s" % str(zm.get_entity_zone_id(hero_b)))
	_check("G the other boss mirrors it (own yes, other no)",
		bool(ai_b._is_valid_target(hero_b)) and not bool(ai_b._is_valid_target(hero_a)),
		"boss_b -> hero_b yes, boss_b -> hero_a no")

	# --- H. a HELD target that leaves the room is dropped ------------------
	# Acquisition alone is not enough: once a boss HOLDS a body, the old brain
	# chased it through the door it cannot hit. One chase step re-reads the room
	# and drops it, so the boss returns to its post instead of following.
	ai_a._set_target(hero_a)
	ai_a.set_state(ai_a.AIState.CHASE)
	var held_before = ai_a._target
	var left: bool = zm.seat_in_instance(hero_a, room_b, stand + Vector3(0.0, 0.0, 4.0))
	ai_a._update_chase(0.016)
	_check("H a held target that LEAVES the room is dropped before the chase step",
		held_before == hero_a and left and ai_a._target == null,
		"held=%s, moved=%s, target=%s" % [str(held_before == hero_a), str(left),
			str(ai_a._target)])
	_check("H-2 and the boss returns to its post instead of chasing through the door",
		int(ai_a.state) == int(ai_a.AIState.RETURN),
		"state=%s" % str(ai_a.state))

	# Leaving is the honest teardown: no body in the tree is tracked in a room,
	# and no room is left armed for the next process.
	zm.entity_exit_zone(hero_a)
	zm.entity_exit_zone(hero_b)
	zm.entity_exit_zone(outsider)
	zm.destroy_instance(room_a)
	zm.destroy_instance(room_b)
	hero_a.queue_free()
	hero_b.queue_free()
	outsider.queue_free()
	await process_frame
	_finish()
