## test_first_hour -- a new hero's first five minutes either work or the game
## does not. Five legs, each with the measured number in its message:
##
##   1 SEAT    the hero boots into the zone the boot assigned and STAYS there
##             (measured defect: a fresh hero was claimed by zone_gull_island
##             four seconds after boot, 123 m from its own seat), and the zone
##             resolves a non-zero stand point.
##   2 ORIGIN  no zone claims the world origin as a place a body stands -- the
##             stand-point law derives from these points, so an authored zero is
##             the one input it must never receive.
##   3 GIVER   the first quest's giver is authored in the hero's zone, within the
##             game's own interaction reach of that zone's seat.
##   4 OFFER   the first quest is either offered or already in the hero's log,
##             and its prey is authored in the starter zone's own spawn table
##             (measured defect: no shipped table authored a single wolf).
##   5 KILL    the hero kills one of that prey with its starter kit and it pays.
##
## The live giver distance is REPORTED, not gated: the globe's boot places the
## body on the planet's surface while zone geometry is planar, so the two frames
## do not share a metre yet. That is a finding for a globe-placement round, not
## something a data edit can honestly fix.
extends "res://tests/support/slice_harness.gd"

const FIRST_QUEST := "quest_wolves_hunt"
const STARTER_ZONE := "zone_starter_plains"
const INTERACT_REACH := 12.0  # UIPanel.DEFAULT_MAX_INTERACT_DISTANCE
const Pins = preload("res://core/world/world_anchor_pins.gd")


func title() -> String:
	return "first hour"


func watchdog_seconds() -> float:
	return 150.0


func stages() -> void:
	var pid := str(_player.entity_id)
	var hero_zone_id := str(_zm.get_entity_zone_id(_player))
	var hero_zone = _ds.get_zone(hero_zone_id)

	# --- 1. SEAT ---------------------------------------------------------
	_enter("seat")
	var seat_rec: Dictionary = Pins.zone_stand_point(hero_zone)
	var seat: Vector3 = seat_rec.get("position", Vector3.ZERO)
	var hero_pos: Vector3 = _player.global_position
	# Round 75: a globe body is judged by the one shell law (the ARC around the
	# zone's seat), never by a straight line from the planet CENTRE -- a
	# relief-raised seat read 20,060 m out and fell outside a 150 m disc.
	var inside: bool = _zm.holds_position(hero_zone, hero_pos)
	_check("first hour -- a fresh hero boots into the boot zone and stays there",
		hero_zone_id == "zone_village_center" and inside,
		"zone=%s inside_zone=%s hero=%s (seat %s, %.1f m away)" % [
			hero_zone_id, str(inside), str(hero_pos), str(seat),
			hero_pos.distance_to(seat)])
	_check("first hour -- the hero's zone resolves a non-zero stand point",
		hero_zone != null and not seat.is_zero_approx()
			and str(seat_rec.get("refusal", "")) == "",
		"seat=%s refusal='%s'" % [str(seat), str(seat_rec.get("refusal", ""))])

	# --- 1b. SHELL -------------------------------------------------------
	# The relief leg is the negative control for the arc law: the OLD centre
	# distance must say NO exactly where the one law says YES.
	_enter("shell")
	var planet_radius := maxf(float(ProjectSettings.get_setting(
		"synmergia/world/planet_radius", 20000.0)), 1.0)
	var seat_dir: Vector3 = hero_zone.zone_seat_dir if hero_zone != null else Vector3.ZERO
	var relief_point: Vector3 = seat_dir.normalized() * (planet_radius + 60.0) \
		if seat_dir.length_squared() > 0.25 else Vector3.ZERO
	var arc_says: bool = hero_zone != null and bool(hero_zone.contains_surface(relief_point, planet_radius))
	var centre_says: bool = hero_zone != null and bool(hero_zone.contains_position(relief_point))
	_check("first hour -- the hero's zone holds a relief-raised seat by the arc law",
		hero_zone != null and not relief_point.is_zero_approx() and arc_says and not centre_says,
		"seat_dir=%s relief=%s arc_law=%s old_centre_law=%s" % [
			str(seat_dir), str(relief_point), str(arc_says), str(centre_says)])
	var room_zone = null
	for z in _zm.get_all_zones():
		if z == null:
			continue
		var wid := str(z.world_id)
		if bool(z.is_instanced) or (not wid.is_empty() and wid != "main"):
			room_zone = z
			break
	var planar_probe: Vector3 = room_zone.zone_center + Vector3(1.0, 0.0, 0.0) \
		if room_zone != null else Vector3.ZERO
	_check("first hour -- a room zone keeps the planar disc law",
		room_zone != null and bool(room_zone.contains_surface(planar_probe, planet_radius))
			and bool(_zm.holds_position(room_zone, planar_probe)),
		"room=%s planar_probe=%s" % [
			str(room_zone.id) if room_zone != null else "<none>", str(planar_probe)])

	# --- 2. ORIGIN -------------------------------------------------------
	_enter("origin")
	var authored_origin := 0
	var zones_checked := 0
	for z in _zm.get_all_zones():
		zones_checked += 1
		if not ("spawn_points" in z):
			continue
		for p in z.spawn_points:
			if p is Vector3 and (p as Vector3).length_squared() < 0.000001:
				authored_origin += 1
	_check("first hour -- no zone authors the world origin as a spawn point",
		authored_origin == 0,
		"zones=%d origin_points=%d" % [zones_checked, authored_origin])

	# --- 3. GIVER --------------------------------------------------------
	_enter("giver")
	var quest = _ds.get_quest(FIRST_QUEST)
	var giver_id := str(quest.giver_npc_id) if quest != null else ""
	var giver = _ds.get_npc(giver_id) if giver_id != "" else null
	var giver_seat_dist := -1.0
	if giver != null:
		giver_seat_dist = (giver.spawn_offset as Vector3).distance_to(seat)
	_check("first hour -- the first quest's giver is authored in the hero's zone, in reach of its seat",
		quest != null and giver != null and str(giver.zone_id) == hero_zone_id
			and giver_seat_dist >= 0.0 and giver_seat_dist <= INTERACT_REACH,
		"giver=%s zone='%s' offset=%s -> %.2f m from the seat (reach %.1f)" % [
			giver_id, str(giver.zone_id) if giver != null else "<null>",
			str(giver.spawn_offset) if giver != null else "<null>",
			giver_seat_dist, INTERACT_REACH])

	# --- 4. OFFER --------------------------------------------------------
	_enter("offer")
	var offered: Array = _qs.get_available_quests(pid)
	var offered_ids: Array = []
	for q in offered:
		offered_ids.append(str(q.get("id", q.get("quest_id", ""))) if q is Dictionary else str(q))
	var held: Dictionary = _qs.get_player_quests(pid)
	_check("first hour -- the first quest is offered to a fresh hero or already in its log",
		offered_ids.has(FIRST_QUEST) or held.has(FIRST_QUEST),
		"offered=%d held=%s" % [offered_ids.size(), str(held.keys()).substr(0, 160)])

	var prey_name := ""
	if quest != null:
		for obj in quest.objectives:
			var o: Dictionary = obj if obj is Dictionary else {}
			if int(o.get("type", -1)) == 0:
				prey_name = str(o.get("target", ""))
				break
	var table = _ds.get_spawn_table("spawn_" + STARTER_ZONE.trim_prefix("zone_"))
	var authored_prey: Array = []
	if table != null and table.has_method("clean_entries"):
		for row in table.clean_entries():
			var rec = _ds.get_enemy(str(row.get("template_id", "")))
			if rec != null and str(rec.display_name) == prey_name:
				authored_prey.append(str(rec.id))
	_check("first hour -- the first quest's prey is authored in the starter zone's own table",
		prey_name != "" and not authored_prey.is_empty(),
		"prey='%s' table=%s authored=%s" % [
			prey_name, str(table.id) if table != null else "<null>", str(authored_prey)])

	# --- 5. KILL ---------------------------------------------------------
	_enter("kill")
	var xp_pre := int(_player.experience)
	var hp_pre := int(_body_health(_player))
	var prey_id := str(authored_prey[0]) if not authored_prey.is_empty() else "wolf"
	var kill: Dictionary = await _kill_one(prey_id, STARTER_ZONE)
	var xp_post := int(_player.experience)
	var hp_post := int(_body_health(_player))
	_check("first hour -- the hero kills one from its starter kit and the kill pays",
		bool(kill.get("ok", false)) and xp_post > xp_pre and hp_post > 0,
		"%s kill=%s xp %d->%d hp %d->%d" % [
			prey_id, str(kill.get("ok", false)), xp_pre, xp_post, hp_pre, hp_post])

	_finish()
