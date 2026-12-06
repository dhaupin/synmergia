## test_zone_seam.gd - between two zones a body used to stop existing.
##
## The measured defect: `ZoneManager.check_seamless_transition` resolved a body
## that no zone region contains to `null` -- and `null` means two different
## things to its caller ("still where you are" and "nobody owns you"). The body
## stayed tracked by the zone it had walked OUT OF, while a body spawned in the
## same gap was never tracked at all: no respawn anchor, no ambience, a blank
## map, and not one line in the log. The old comment claimed the entity "leaves
## the tracked set", which is not what the code did and not what a player wants.
##
## The answer under test is a seat fallback: the zone whose own SEAT (its bind
## point) is nearest adopts the body, out to `gap_claim_reach_m`; past that the
## body keeps its last zone and the refusal NAMES the distance. Either way the
## decision is readable through `seam_gap_report()`, so nothing has to scrape
## log text to know where a body stands.
extends SceneTree

const HERO: String = "seam_hero"
const ZONE_A: String = "zone_starter_plains"
const ZONE_B: String = "zone_forest_meadow"

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []
var _enters: Array[String] = []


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
	_enters.append(str(zone.id) if zone != null else "")


func _hero(pid: String) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = 60
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


## The zone whose seat is nearest a point, computed here from the zone records
## themselves -- the test must not trust the door it is grading.
func _nearest_seat(zm, zones: Array, pos: Vector3) -> Dictionary:
	var best_id: String = ""
	var best_d: float = INF
	for zone in zones:
		var d: float = pos.distance_to(zm.zone_seat(zone))
		if d < best_d:
			best_d = d
			best_id = str(zone.id)
	return {"id": best_id, "distance": best_d}


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	if _pass + _fail == 0:
		printerr("test_zone_seam: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== zone seam: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== zone seam: %d passed, %d failed ===" % [_pass, _fail])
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

	# --- 1. the fallback has data to stand on --------------------------------
	var seat_a: Vector3 = zm.zone_seat(zone_a)
	var seat_b: Vector3 = zm.zone_seat(zone_b)
	_check(not seat_a.is_zero_approx() and not seat_b.is_zero_approx()
			and not seat_a.is_equal_approx(seat_b),
		"each zone has its own non-origin seat",
		"a=%s b=%s" % [str(seat_a), str(seat_b)])
	var planar: Array = []
	for zone in [zone_a, zone_b]:
		planar.append(zone)

	# Every authored planar zone on the disc plane reaches at most its radius
	# from the world origin, so a point past the widest radius is in the gap.
	var widest: float = maxf(float(zone_a.zone_radius), float(zone_b.zone_radius))
	var reach: float = zm.gap_claim_reach_m
	var gap_pos := Vector3(widest + reach * 0.5, 0.0, 0.0)
	_check(not zone_a.contains_position(gap_pos) and not zone_b.contains_position(gap_pos),
		"the chosen gap point is inside no zone region", str(gap_pos))
	var expected: Dictionary = _nearest_seat(zm, planar, gap_pos)
	_check(float(expected["distance"]) <= reach,
		"and its nearest seat is inside the fallback reach",
		"nearest=%s %.1f m of %.0f m" % [expected["id"], expected["distance"], reach])

	# --- 2. a body walking out of its zone is adopted, not abandoned ----------
	var hero = await _hero(HERO)
	_check(zm.entity_enter_zone(hero, zone_a), "the hero enters its own zone")
	_check(str(zm.get_entity_zone_id(hero)) == ZONE_A, "and is tracked there")
	hero.global_position = gap_pos
	_enters.clear()
	zm.process_seamless_transitions()
	var adopted_id: String = str(zm.get_entity_zone_id(hero))
	_check(adopted_id != "", "the body is still tracked after walking out of every region",
		"zone='%s'" % adopted_id)
	_check(adopted_id == str(expected["id"]),
		"and the zone that holds it is the one whose seat is nearest",
		"got=%s expected=%s" % [adopted_id, str(expected["id"])])
	var report: Dictionary = zm.seam_gap_report(HERO)
	_check(not report.is_empty() and bool(report.get("within_reach", false)),
		"the seam reports the fallback instead of keeping it to itself",
		"%s" % str(report.get("zone", "")))
	_check(absf(float(report.get("distance", -1.0)) - float(expected["distance"])) < 0.01,
		"the reported distance is the seat distance, measured independently",
		"report=%.3f test=%.3f" % [float(report.get("distance", -1.0)),
			float(expected["distance"])])
	_check(_enters.size() == 1 and _enters[0] == str(expected["id"]),
		"exactly one enter fired, into the adopted zone",
		"%s" % str(_enters))
	_check(not zone_a.contains_position(hero.global_position)
			and zm.get_entity_zone_id(hero) != ZONE_A,
		"no body is left pointing at a zone whose region it has left")

	# --- 3. standing still does not flap -------------------------------------
	_enters.clear()
	zm.process_seamless_transitions()
	zm.process_seamless_transitions()
	_check(_enters.is_empty(), "a second and third pass in the same place transition nobody",
		"%s" % str(_enters))

	# --- 4. past the reach, the refusal names the distance --------------------
	var before_id: String = str(zm.get_entity_zone_id(hero))
	var far_pos := Vector3(widest + reach * 2.0, 0.0, 0.0)
	hero.global_position = far_pos
	zm.process_seamless_transitions()
	var far_report: Dictionary = zm.seam_gap_report(HERO)
	var refusal: String = str(far_report.get("refusal", ""))
	_check(refusal != "", "a body beyond the fallback reach gets a refusal, not silence",
		refusal)
	_check(refusal.contains("beyond the") and refusal.contains(str(int(reach))),
		"and the refusal names the reach it exceeded",
		refusal)
	var stated: float = float(far_report.get("distance", -1.0))
	_check(stated > reach, "with the measured seat distance in the report",
		"%.1f m > %.0f m" % [stated, reach])
	_check(str(zm.get_entity_zone_id(hero)) == before_id,
		"the far body keeps its last zone: a refusal is not a drop",
		"zone='%s'" % str(zm.get_entity_zone_id(hero)))

	# --- 5. a body that was never tracked gets the same answer ----------------
	_check(zm.entity_exit_zone(hero), "the hero can be released from tracking")
	hero.global_position = gap_pos
	zm._detect_new_entity_zone_entries()
	var spawned_id: String = str(zm.get_entity_zone_id(hero))
	_check(spawned_id == str(expected["id"]),
		"a body spawned in the gap is claimed by the nearest seat, not left untracked",
		"got='%s' expected='%s'" % [spawned_id, str(expected["id"])])

	# --- 5b. the entry detector is not dead ----------------------------------
	_check(zm.entity_exit_zone(hero), "the hero can be released again")
	hero.global_position = seat_b
	zm._detect_new_entity_zone_entries()
	_check(str(zm.get_entity_zone_id(hero)) == ZONE_B,
		"the entry detector still claims a body standing inside a region",
		"zone='%s'" % str(zm.get_entity_zone_id(hero)))

	# --- 6. an entity inside a region never consults the fallback -------------
	var inside_pos: Vector3 = seat_b
	hero.global_position = inside_pos
	zm.process_seamless_transitions()
	_check(zm.seam_gap_report(HERO).is_empty(),
		"a body back inside a region leaves no fallback report behind",
		"zone='%s'" % str(zm.get_entity_zone_id(hero)))

	_finish()
