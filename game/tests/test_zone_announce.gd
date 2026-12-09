## test_zone_announce.gd - a zone announcement is the PLAYER's entry.
##
## Measured defect (round 38, one real 800x450 boot): five "Entered: ..." toasts
## at once, addressed to entity_31..entity_40 -- a Gull Island wolf-pack body, a
## Sun Pans NPC, a Thistle Boar and a Training Dummy. The explicit entry path
## guarded the announcement with a player type check, but the SEAMLESS path
## called the same door for every body, so any NPC or enemy that crossed a seam
## spoke to the local player's screen. The boot's own zone re-assert had the
## same shape: a correction is not a walk.
##
## The law pinned here: `player_entered_zone` fires for a PLAYER only, a
## seamless transition of a non-player body is silent, and a QUIET correction
## (`reassert_zone`, `perform_seamless_transition(..., false)`) moves the roster
## without announcing.
extends SceneTree

const ZONE_A: String = "zone_starter_plains"
const ZONE_B: String = "zone_forest_meadow"

var _pass: int = 0
var _fail: int = 0
var _enters: Array[String] = []
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _on_entered(entity, zone) -> void:
	var pid: String = str(entity.entity_id) if entity != null and "entity_id" in entity else "?"
	var zid: String = str(zone.id) if zone != null else "?"
	_enters.append("%s:%s" % [pid, zid])


func _player(pid: String) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = 60
	root.add_child(body)
	await process_frame
	_bodies.append(body)
	return body


## A non-player body: the base Entity carries the type the law reads.
func _enemy(pid: String) -> Node:
	var body := Entity.new()
	body.entity_id = pid
	body.display_name = pid
	body.entity_type = Entity.EntityType.ENEMY
	body.level = 5
	root.add_child(body)
	_bodies.append(body)
	return body


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	if _pass + _fail == 0:
		printerr("test_zone_announce: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== zone announce: %d passed, 0 failed ===" % _pass)
		quit(0)
	else:
		printerr("=== zone announce: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check(zm != null and ds != null, "ZoneManager + DataService are up")
	if zm == null or ds == null:
		_finish()
		return
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE_A))
	zm.register_zone(load("res://data/zones/%s.tres" % ZONE_B))
	var zone_a = ds.get_zone(ZONE_A)
	var zone_b = ds.get_zone(ZONE_B)
	_check(zone_a != null and zone_b != null,
		"both authored zones resolve", "%s / %s" % [ZONE_A, ZONE_B])
	if zone_a == null or zone_b == null:
		_finish()
		return
	zm.player_entered_zone.connect(_on_entered)

	# --- 1. the player's own entry is the one announcement -------------------
	var hero = await _player("announce_hero")
	_check(zm.entity_enter_zone(hero, zone_a), "the hero enters its zone")
	_check(_enters.size() == 1 and _enters[0] == "announce_hero:%s" % ZONE_A,
		"the hero's entry is announced exactly once",
		"got %s" % str(_enters))

	# --- 2. a non-player entry through the same door is silent --------------
	var foe = _enemy("announce_foe")
	_check(zm.entity_enter_zone(foe, zone_b), "an enemy enters a zone")
	_check(_enters.size() == 1,
		"an enemy's entry announces nothing",
		"got %d announcement(s)" % _enters.size())

	# --- 3. THE PRE-FIX CASE: the seamless path used the player door --------
	zm._announce_player_zone(foe, zone_a)
	_check(_enters.size() == 1,
		"the seamless door refuses to announce for an enemy (the pre-fix five-toast bug)",
		"got %d announcement(s)" % _enters.size())

	# --- 4. an enemy seamless transition stays silent -----------------------
	var moved: bool = zm.perform_seamless_transition(foe, zone_a)
	_check(moved and str(zm.get_entity_zone_id(foe)) == ZONE_A,
		"an enemy seamless transition still moves the roster",
		"tracked='%s'" % str(zm.get_entity_zone_id(foe)))
	_check(_enters.size() == 1,
		"and announces nothing", "got %d" % _enters.size())

	# --- 5. a player's real transition announces once -----------------------
	var walked: bool = zm.perform_seamless_transition(hero, zone_b)
	_check(walked and str(zm.get_entity_zone_id(hero)) == ZONE_B,
		"the hero's real transition moves the roster",
		"tracked='%s'" % str(zm.get_entity_zone_id(hero)))
	_check(_enters.size() == 2 and _enters[1] == "announce_hero:%s" % ZONE_B,
		"and it is announced exactly once", "got %s" % str(_enters))

	# --- 6. a quiet correction moves the roster and says nothing ------------
	var quiet: bool = zm.reassert_zone(hero, ZONE_A)
	_check(quiet and str(zm.get_entity_zone_id(hero)) == ZONE_A,
		"a quiet re-assert puts the hero back",
		"tracked='%s'" % str(zm.get_entity_zone_id(hero)))
	_check(_enters.size() == 2,
		"and does not announce a walk", "got %d" % _enters.size())

	var quiet_seam: bool = zm.perform_seamless_transition(hero, zone_b, false)
	_check(quiet_seam and str(zm.get_entity_zone_id(hero)) == ZONE_B,
		"an explicit quiet transition moves the hero",
		"tracked='%s'" % str(zm.get_entity_zone_id(hero)))
	_check(_enters.size() == 2,
		"and announces nothing", "got %d" % _enters.size())

	# --- 7. the next real walk is announced again ---------------------------
	_check(zm.perform_seamless_transition(hero, zone_a), "the hero walks again")
	_check(_enters.size() == 3 and _enters[2] == "announce_hero:%s" % ZONE_A,
		"a real walk after a quiet correction is announced",
		"got %s" % str(_enters))

	_finish()
