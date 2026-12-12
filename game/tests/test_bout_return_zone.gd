## test_bout_return_zone.gd - a bout is not a walk.
##
## The measured defect (round 62): after a bout returned the body to the
## village green, `observe()` reported `zone_gull_island` -- a SEAM claim, not an
## ownership fact. The cause is geometric: the shipped zone discs are
## concentric around the world origin (village 150 m, gull island 250 m,
## starter plains 500 m), and a fighter carried into a room renders under the
## ROOM's root, so the room's world point falls inside the gull island disc
## while the body is not standing anywhere in the world at all. The seamless
## path adopted that disc, and the claim survived the return, so every
## zone-scoped read (quests, HUD, announcements, spawn tables) answered for the
## wrong zone.
##
## The law under test: a body inside a bout or spectate room holds the zone it
## walked in with. Zone geometry says nothing about room coordinates. The
## return re-checks the body by position, back on the globe.
extends SceneTree

const VILLAGE: String = "zone_village_center"
const GULL: String = "zone_gull_island"
const HERO: String = "bout_zone_hero"
## Inside the gull island disc and outside the village disc: the point the
## fighter's room node stands on in world space.
const ROOM_POS := Vector3(200.0, 0.0, 0.0)
## The village spawn point the stone returns a fighter to.
const HOME_POS := Vector3(50.0, 0.0, 30.0)

var _pass: int = 0
var _fail: int = 0
var _enters: Array[String] = []
var _hero: Node = null
var _room: Node3D = null
var _globe: Node3D = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _on_enter(_entity, zone) -> void:
	_enters.append(str(zone.id) if zone != null else "")


func _finish() -> void:
	if _hero != null and is_instance_valid(_hero):
		_hero.queue_free()
	if _room != null and is_instance_valid(_room):
		_room.queue_free()
	if _globe != null and is_instance_valid(_globe):
		_globe.queue_free()
	if _pass + _fail == 0:
		printerr("test_bout_return_zone: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== bout return zone: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== bout return zone: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var scope = root.get_node_or_null("ScopeService")
	var es = root.get_node_or_null("EntityService")
	_check(zm != null and scope != null and es != null,
		"ZoneManager + ScopeService + EntityService are up")
	if zm == null or scope == null or es == null:
		_finish()
		return
	zm.load_zones()
	var village = zm.get_zone(VILLAGE)
	var gull = zm.get_zone(GULL)
	_check(village != null and gull != null,
		"the village and gull island zones are registered")
	if village == null or gull == null:
		_finish()
		return

	# --- 1. the geometry the defect came from --------------------------------
	_check(gull.contains_position(ROOM_POS) and not village.contains_position(ROOM_POS),
		"the room's world point is inside the gull island disc and outside the village disc",
		str(ROOM_POS))
	_check(village.contains_position(HOME_POS),
		"the village spawn point is inside the village disc", str(HOME_POS))

	# --- 2. a body seated in the village -------------------------------------
	# The body must be a REAL globe_player: planar_mode lives there, and the
	# room scope flips it (the same door the bout uses).
	var GP: GDScript = load("res://entities/globe_player.gd")
	_hero = GP.new()
	_hero.entity_id = HERO
	_hero.name = "BoutZoneHero"
	_hero.display_name = HERO
	_hero.level = 60
	root.add_child(_hero)
	await process_frame
	es.register_entity(_hero, null, HERO)
	zm.player_entered_zone.connect(_on_enter)
	_enters.clear()
	_check(zm.entity_enter_zone(_hero, village), "the hero enters the village")
	_check(str(zm.get_entity_zone_id(_hero)) == VILLAGE,
		"and is tracked there", str(zm.get_entity_zone_id(_hero)))

	# --- 3. the bout: the body renders inside a room -------------------------
	_room = Node3D.new()
	_room.name = "StubBoutRoom"
	root.add_child(_room)
	_enters.clear()
	_check(scope.enter_room_scope(HERO, _room), "the body enters a bout room scope")
	_check(scope.is_in_bout_scope(HERO), "and the scope says so",
		scope.scope_of(HERO))
	_hero.global_position = ROOM_POS
	zm.process_seamless_transitions()
	var during: String = str(zm.get_entity_zone_id(_hero))
	_check(during == VILLAGE,
		"a body in a room is not claimed by a world disc (room coords are not world coords)",
		"zone='%s'" % during)
	_check(not _enters.has(GULL),
		"and nothing announces the gull island disc", str(_enters))

	# --- 4. the entry detector holds the same law ----------------------------
	zm.entity_exit_zone(_hero)
	zm._detect_new_entity_zone_entries()
	var untracked: String = str(zm.get_entity_zone_id(_hero))
	_check(untracked == "",
		"an untracked body in a room is not seam-claimed by the entry detector",
		"zone='%s'" % untracked)
	_check(zm.entity_enter_zone(_hero, village), "the hero is back in the village")

	# --- 5. the return: scope exit, then the world move ----------------------
	_globe = Node3D.new()
	_globe.name = "StubGlobe"
	root.add_child(_globe)
	_enters.clear()
	_check(scope.exit_to_globe(HERO, _globe), "the body leaves the room scope")
	_hero.global_position = HOME_POS
	zm.process_seamless_transitions()
	zm._detect_new_entity_zone_entries()
	var home: String = str(zm.get_entity_zone_id(_hero))
	_check(home == VILLAGE,
		"after the return the body reports the village it left, not a seam claim",
		"zone='%s'" % home)
	_check(_enters.is_empty(),
		"the return re-homes by position and announces no zone change", str(_enters))

	# --- 6. the guard is the room, not a disabled seam -----------------------
	_hero.global_position = ROOM_POS
	zm.process_seamless_transitions()
	var claimed: String = str(zm.get_entity_zone_id(_hero))
	_check(claimed == GULL,
		"the same body OUT of the room is still claimed by the nearest disc",
		"zone='%s'" % claimed)

	_finish()
