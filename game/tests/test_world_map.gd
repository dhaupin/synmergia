## test_world_map.gd - the map a player opens, and what it says between zones.
##
## The full map already drew waypoints, quest pins, gateways, ankhs and a
## spinning globe. Two things it did not do:
##
##   1. The zone markers read `bind_point` directly, so a zone whose seat is
##      DERIVED (no bind point, seats on its spawn centroid) would be skipped
##      outright. Every authored zone binds its seat today, so the leg guards
##      the day one does not ship that way; the markers now ask the ONE seat
##      door the seam law uses.
##   2. A body BETWEEN zones had nothing to show: no region holds it, so no
##      `zone_loaded` fires and the header kept the last name it heard. The
##      seam law (round 19) already recorded the decision in
##      `ZoneManager.seam_gap_report`; the map now reads that record -- the
##      refusal's own words when the fallback could not adopt the body.
##
## Run: godot --headless --path game --script res://tests/test_world_map.gd
extends SceneTree

const ZONE_A: String = "zone_starter_plains"
const ZONE_B: String = "zone_forest_meadow"
const HERO: String = "map_hero"
const OTHER: String = "map_other_body"

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []
var _map = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _settle(frames: int = 900) -> void:
	var waited: int = 0
	while _map != null and (bool(_map.get("_generating")) or bool(_map.get("_globe_generating"))) and waited < frames:
		await process_frame
		waited += 1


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


func _map_script():
	return load("res://ui/components/world_map.gd")


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	if _pass + _fail == 0:
		printerr("VACUOUS: test_world_map ran zero checks")
		quit(2)
		return
	if _fail == 0:
		print("=== world map: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== world map: %d passed, %d failed ===" % [_pass, _fail])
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
	_check(zone_a != null and zone_b != null, "both authored zones resolve",
		"%s / %s" % [ZONE_A, ZONE_B])

	# --- W1. it opens through the key table's own door -----------------------
	var KeybindLaw = load("res://core/input/keybind_law.gd")
	_check(KeybindLaw.hud_special_for("open_map") == "world_map",
		"the map's key resolves to the map stop in the ONE key table",
		str(KeybindLaw.hud_special_for("open_map")))
	_map = _map_script().new()
	root.add_child(_map)
	_map.size = Vector2(800, 600)
	await process_frame
	_map.expand_to_fullscreen()
	await _settle()
	_map.show_map()
	await process_frame
	_check(_map.visible and not bool(_map.is_minimap()),
		"show_map opens the full map", "visible=%s minimap=%s" % [str(_map.visible),
			str(_map.is_minimap())])

	# --- W2. one marker per PLACED live zone, at the seat door's answer ------
	var expected: Dictionary = {}
	for zone in zm.get_all_zones():
		if zone == null:
			continue
		if bool(zone.get("is_instanced")) or int(zone.get("pvp_mode")) != 0:
			continue
		var seat: Vector3 = zm.zone_seat(zone)
		if seat.is_zero_approx():
			continue
		expected[str(zone.id)] = seat
	var pins: Array = _map.zone_pins()
	_check(pins.size() == expected.size(),
		"the map draws one marker for every placed live zone",
		"pins=%d placed=%d" % [pins.size(), expected.size()])
	var seated_ok: bool = true
	var seated_detail: String = ""
	for pin_v in pins:
		var pin: Dictionary = pin_v
		var pid := str(pin.get("id", ""))
		if not expected.has(pid):
			seated_ok = false
			seated_detail = "%s is not a placed zone" % pid
			break
		var pin_pos: Vector3 = pin.get("position", Vector3.ZERO)
		if not pin_pos.is_equal_approx(expected[pid]):
			seated_ok = false
			seated_detail = "%s pin=%s seat=%s" % [pid, str(pin_pos), str(expected[pid])]
			break
	_check(seated_ok, "and every marker sits on `zone_seat`'s own answer", seated_detail)

	# The zones whose seat was DERIVED are the ones the old sync dropped.
	var derived: Array[String] = []
	for zone in zm.get_all_zones():
		if zone == null:
			continue
		if bool(zone.get("is_instanced")):
			continue
		if zone.bind_point.is_zero_approx() and not zm.zone_seat(zone).is_zero_approx():
			derived.append(str(zone.id))
	var drawn_ids: Dictionary = {}
	for pin_v in pins:
		drawn_ids[str((pin_v as Dictionary).get("id", ""))] = true
	var drawn_derived: bool = true
	for zid in derived:
		if not drawn_ids.has(zid):
			drawn_derived = false
	_check(derived.is_empty() or drawn_derived,
		"a zone seated on its DERIVED seat is drawn, not skipped",
		"derived=%d missing=%s" % [derived.size(),
			str(derived.filter(func(z): return not drawn_ids.has(z)))])

	# --- W3. the hero dot is the projection door's own answer ---------------
	var hero = await _hero(HERO)
	var pm = root.get_node_or_null("PlayerManager")
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(hero)
	var at := Vector3(300.0, 0.0, 200.0)
	hero.global_position = at
	_map.set_player_position(at)
	await process_frame
	var proj: Dictionary = _map.project_world(at)
	var dot: Control = _map.get("_player_marker")
	var dot_center := Vector2.ZERO
	if dot != null:
		dot_center = dot.position + dot.size * 0.5
	_check(dot != null and bool(proj.get("visible", false))
			and dot_center.distance_to(proj.get("pos", Vector2.ZERO)) < 1.0,
		"the hero dot is the one projection door's answer",
		"dot=%s proj=%s" % [str(dot_center), str(proj.get("pos", Vector2.ZERO))])

	# --- W4. between zones the map speaks the seam law's own line -----------
	var widest: float = maxf(float(zone_a.zone_radius), float(zone_b.zone_radius))
	var gap_pos := Vector3(widest + zm.gap_claim_reach_m * 0.5, 0.0, 0.0)
	_check(not zone_a.contains_position(gap_pos) and not zone_b.contains_position(gap_pos),
		"the chosen point is inside no zone region", str(gap_pos))
	zm.entity_enter_zone(hero, zone_a)
	hero.global_position = gap_pos
	zm.process_seamless_transitions()
	var report: Dictionary = zm.seam_gap_report(HERO)
	_check(not report.is_empty(), "the seam law recorded a decision for the body",
		str(report.get("zone", "")))
	_map.set_player_position(gap_pos)
	_map.refresh_gap_line(HERO)
	var line: String = _map.zone_line()
	_check(line.begins_with("Between zones"),
		"the map shows the seam line instead of a blank header", line)
	_check(line == _map_script().gap_line(report),
		"and the line is the seam record's own words, not a second derivation",
		line)
	_check(_map.zone_pins().size() == expected.size(),
		"the world's places are still drawn while the body is between them",
		"%d pins" % _map.zone_pins().size())

	# --- W5. past the fallback reach the refusal is the line ----------------
	var far_pos := Vector3(0.0, 0.0, zm.gap_claim_reach_m * 12.0)
	hero.global_position = far_pos
	zm.process_seamless_transitions()
	var far_report: Dictionary = zm.seam_gap_report(HERO)
	_check(not far_report.is_empty() and not bool(far_report.get("within_reach", true)),
		"a body past every seat's reach gets the refusal",
		"within_reach=%s" % str(far_report.get("within_reach", null)))
	_map.set_player_position(far_pos)
	_map.refresh_gap_line(HERO)
	var far_line: String = _map.zone_line()
	_check(far_line == _map_script().gap_line(far_report) and far_line.length() > 20,
		"and the map prints that refusal, not a blank", far_line)
	_check(str(far_report.get("refusal", "")).length() > 0
			and far_line.contains(str(far_report.get("refusal", ""))),
		"which is the seam's own sentence, word for word")

	# --- W6. no report restores the zone's name -----------------------------
	_map.set_zone_name("Forest Meadow")
	_map.refresh_gap_line("nobody_tracked")
	_check(_map.zone_line() == "Forest Meadow",
		"a body a zone holds (no report) shows the zone's name again",
		_map.zone_line())

	# --- W7. only the LOCAL player's waypoints draw -------------------------
	var wps = root.get_node_or_null("WaypointService")
	var mine_ok := false
	var other_ok := false
	if wps != null:
		var w1: Dictionary = wps.create_waypoint(HERO, "Mine", Vector3(120.0, 0.0, 90.0), ZONE_A)
		var w2: Dictionary = wps.create_waypoint(OTHER, "Theirs", Vector3(140.0, 0.0, 30.0), ZONE_A)
		mine_ok = bool(w1.get("success", false))
		other_ok = bool(w2.get("success", false))
		_map.call("_sync_waypoints")
		await process_frame
	var marker_keys: Array = []
	for key in _map.get("_entity_markers").keys():
		if str(key).begins_with("WAYPOINT_"):
			marker_keys.append(str(key))
	var someone_else_mine: bool = false
	for key in marker_keys:
		var rec: Dictionary = _map.get("_entity_markers")[key]
		var owner_id := str(rec.get("waypoint_id", ""))
		var wp: Dictionary = wps.get_waypoint(OTHER, owner_id) if wps != null else {}
		if not wp.is_empty():
			someone_else_mine = true
	_check(not someone_else_mine,
		"a waypoint the hero has not got is not drawn (another body's stays dark)",
		"markers=%s mine=%s theirs=%s" % [str(marker_keys), str(mine_ok), str(other_ok)])
	_check(marker_keys.size() >= 1, "and the hero's own waypoint is drawn",
		"markers=%d" % marker_keys.size())

	_finish()
