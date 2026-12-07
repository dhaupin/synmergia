## test_village_reach -- the WHOLE village ring is a walk, not just its first
## giver. Round 23 measured the elder (24 m) and the blacksmith (22 m) off the
## boot landing and left the rest of the spawn-frame roster on the 1 km-scale
## fractions it inherited: the merchant 0.013 rad (260 m), the herbalist,
## banker, academy, jeweler and tidewright 0.011-0.012 rad (220-240 m). A first
## hour that walks 24 m to the elder and 260 m to the shop is two different
## villages.
##
## Every seat here is read from the authored record
## (`world_content_main.tres` -> `town_npc_plan()`) and measured through the
## SAME walk law `test_quest_walk` uses: the row's bearing/reach on the spawn
## plaza's tangent frame (`ZoneSpawner.seat_dir`), and an arc = the angle
## between two seats times the world's own radius. No rendering, no pixels, no
## live body.
##
##   1 RECORD   the record loads, validates, holds 17 seats (8 village / 9
##              capitol) and every village seat resolves to an NPCData -- the
##              ring budget would be vacuous on a record that names no body.
##   2 CENTRE   the village centre resolves from its own landmark
##              (`landmark_haven_shore` -> `zone_village_center`), and the boot
##              landing IS that centre (asserted, not assumed).
##   3 RING     every spawn-frame seat stands within 60 m of the village centre
##              and within 90 m of the boot landing. Both budgets are printed
##              per seat, so a red names the seat and its metres.
##   4 WALK     the elder-to-blacksmith walk (the first giver to the forge) is
##              short -- the two doors a first hour actually uses.
##   5 SPACING  no two village seats are inside one interaction reach of each
##              other: compacting the ring must not pile bodies together.
##   6 WILD     the nearest wolf batch still stands within reach of the elder,
##              so shrinking the village did not quietly move the wilderness.
##   7 CONTROL  the pre-round merchant row (0.013 rad) is REFUSED by the same
##              budget function the green legs use, and a seat 2 m from the
##              elder is REFUSED by the same spacing function -- the gate can
##              fail, in the words it reports.
##
## NOTE ON THE TWO BUDGETS. On Synmergia the boot landing and the village centre
## are the same point (asserted in leg 2), so the 60 m and 90 m measures are the
## same distance today. They stay separate because they are different claims:
## the RING is how big the village is, the BOOT budget is what a brand-new body
## may be asked to walk. A world whose landmark moves off its boot plaza makes
## them diverge; this file then already says which one broke.
##
## REPORTED HERE, GATED ELSEWHERE: the 9 capitol-frame seats are placed from the
## capitol plaza (`TerrainGen.capitol_plaza_dir`), not the spawn plaza, so their
## metres belong to a different origin; this file prints them and
## `test_capitol_reach.gd` judges them on their own frame. The village STRUCTURES
## (hall/forge/sign/store) are authored in metres in
## `data/balance/village_frames.tres` since round 26 and are printed here so the
## frame and the seats stay readable in one run.
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_village_reach -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const CONTENT_PATH := "res://data/world_content/world_content_main.tres"
const CENTRE_LANDMARK := "zone_village_center"
const FRAME_SPAWN := "spawn"
const FRAME_CAPITOL := "capitol"

## Budgets are constants here on purpose: they are the claim this gate makes,
## not a data value (data owns WHERE things stand; this file owns HOW FAR a
## village may spread).
const RING_BUDGET_M := 60.0
const BOOT_BUDGET_M := 90.0
const HALL_BUDGET_M := 60.0
const WILDERNESS_BUDGET_M := 130.0
## UIPanel.DEFAULT_MAX_INTERACT_DISTANCE -- two seats closer than this are one
## interaction target wearing two bodies.
const SPACING_MIN_M := 12.0

const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")
const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const Pins := preload("res://core/world/region_pins.gd")

var _pass := 0
var _fail := 0
var _ds = null
var _content = null
var _radius := 20000.0
var _centre := Vector3.ZERO
var _landing := Vector3.ZERO


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_run()
	print("")
	print("VillageReach: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


## Surface directions only: every distance in this file is the ARC between two
## authored seats (angle * world radius), which is the metre the player walks.
func _arc_m(a: Vector3, b: Vector3) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return -1.0
	return a.normalized().angle_to(b.normalized()) * _radius


## The seat `GlobeWorld._spawn_town_npc` builds, in one place: the spawn
## plaza's tangent frame, the authored bearing, the authored reach. This is the
## arithmetic the live scene uses (no bench reach floor at the planet scale),
## so a metre here is the metre the body stands on.
func _seat_from_row(row: Dictionary) -> Vector3:
	if row.is_empty():
		return Vector3.ZERO
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var reach: float = float(row.get("reach_rad", 0.0))
	return (center + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


## The walk law's answer for the same row (`ZoneSpawner.seat_dir`), which also
## respects the cartway by nudging a seat that lands on the road. Leg 3b asks it
## for the same point, so a village seat is never quietly moved by road
## clearance (the gate and the scene agree, or the red names the row).
func _walk_seat(row: Dictionary) -> Vector3:
	if row.is_empty():
		return Vector3.ZERO
	var spawner = ZoneSpawnerRef.new()
	return spawner.seat_dir(TerrainGenRef.SPAWN_CENTER,
		float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0)))


func _rows(frame: String) -> Array:
	var out: Array = []
	if _content == null:
		return out
	for row in _content.town_npc_plan():
		if str(row.get("frame", "")) == frame:
			out.append(row)
	return out


func _row_by_id(rows: Array, npc_id: String) -> Dictionary:
	for row in rows:
		if str(row.get("npc_id", "")) == npc_id:
			return row
	return {}


## The ring law. Returns "" when the seat is inside the budget, or the sentence
## naming the seat and its metres when it is not -- the same function answers
## the green legs and the control, so the control proves this path can red.
func _ring_refusal(row: Dictionary, origin: Vector3) -> String:
	var seat := _seat_from_row(row)
	if seat.length_squared() < 0.000001 or origin.length_squared() < 0.000001:
		return "seat '%s' cannot be measured (unresolved seat or origin)" % str(row.get("npc_id", ""))
	var m := _arc_m(seat, origin)
	if m < 0.0:
		return "seat '%s' has no arc to the village centre" % str(row.get("npc_id", ""))
	if m > RING_BUDGET_M:
		return "'%s' stands %.1f m from the village centre (> %.0f m)" % [
			str(row.get("npc_id", "")), m, RING_BUDGET_M]
	return ""


func _boot_refusal(row: Dictionary) -> String:
	var seat := _seat_from_row(row)
	if seat.length_squared() < 0.000001 or _landing.length_squared() < 0.000001:
		return "seat '%s' cannot be measured (unresolved seat or landing)" % str(row.get("npc_id", ""))
	var m := _arc_m(seat, _landing * _radius)
	if m < 0.0:
		return "seat '%s' has no arc to the boot landing" % str(row.get("npc_id", ""))
	if m > BOOT_BUDGET_M:
		return "'%s' stands %.1f m from the boot landing (> %.0f m)" % [
			str(row.get("npc_id", "")), m, BOOT_BUDGET_M]
	return ""


## The spacing law: the arc between two seats, refused by name under one
## interaction reach.
func _spacing_refusal(a: Dictionary, b: Dictionary) -> String:
	var gap := _arc_m(_seat_from_row(a), _seat_from_row(b))
	if gap < 0.0:
		return "seats '%s'/'%s' cannot be measured" % [str(a.get("npc_id", "")), str(b.get("npc_id", ""))]
	if gap < SPACING_MIN_M:
		return "'%s' and '%s' stand %.1f m apart (< %.0f m)" % [
			str(a.get("npc_id", "")), str(b.get("npc_id", "")), gap, SPACING_MIN_M]
	return ""


func _metres_to(row: Dictionary, origin: Vector3) -> float:
	return _arc_m(_seat_from_row(row), origin)


func _run() -> void:
	_assert(_ds != null, "DataService is present")
	if _ds == null:
		return
	_content = _ds.get_world_content("main")
	_radius = ZoneSpawnerRef.world_radius()
	_landing = TerrainGenRef.SPAWN_CENTER
	print("  radius %.0f m (the world's own walk radius)" % _radius)

	# --- 1. RECORD ---------------------------------------------------------
	var rec = load(CONTENT_PATH)
	_assert(rec != null and _content != null, "the world record loads (%s)" % CONTENT_PATH)
	if _content == null:
		return
	_assert(_content.is_valid(), "the record validates: '%s'" % str(_content.refusal()))
	var rows := _rows(FRAME_SPAWN)
	_assert(_content.town_npc_count() == 17,
		"the roster holds 17 seats (%d village / %d capitol)" % [rows.size(), _rows(FRAME_CAPITOL).size()])
	_assert(rows.size() == 8, "the '%s' frame holds %d seats" % [FRAME_SPAWN, rows.size()])
	var unresolved: Array = []
	for row in rows:
		if _ds.get_npc(str(row.get("npc_id", ""))) == null:
			unresolved.append(str(row.get("npc_id", "")))
	_assert(unresolved.is_empty(),
		"every village seat resolves to an NPCData (unresolved: %s)" % str(unresolved))

	# --- 2. CENTRE ---------------------------------------------------------
	var centre_dir: Variant = Pins.landmark_direction(CENTRE_LANDMARK)
	_assert(centre_dir is Vector3, "the village centre resolves to its own landmark ('%s')" % CENTRE_LANDMARK)
	if not (centre_dir is Vector3):
		return
	if (centre_dir as Vector3).length_squared() < 0.000001:
		_assert(false, "the village centre landmark has a direction")
		return
	_centre = (centre_dir as Vector3).normalized() * _radius
	var centre_gap := _arc_m(_centre, _landing * _radius)
	_assert(centre_gap >= 0.0 and centre_gap <= 1.0,
		"the boot landing IS the village centre (%.2f m apart; the two budgets below are one distance today)" % centre_gap)

	# --- 3. RING -----------------------------------------------------------
	for row in rows:
		var npc_id := str(row.get("npc_id", ""))
		var to_centre := _metres_to(row, _centre)
		var to_boot := _metres_to(row, _landing * _radius)
		print("  SEAT %-30s bearing %7.1f reach %.5f rad = %6.1f m from centre, %6.1f m from landing" % [
			npc_id, float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0)),
			to_centre, to_boot])
		var ring := _ring_refusal(row, _centre)
		_assert(ring == "", "village ring -- '%s' stands within %.0f m of the village centre (%.1f m)%s" % [
			npc_id, RING_BUDGET_M, to_centre, "" if ring == "" else " -- " + ring])
		var boot := _boot_refusal(row)
		_assert(boot == "", "village ring -- '%s' stands within %.0f m of the boot landing (%.1f m)%s" % [
			npc_id, BOOT_BUDGET_M, to_boot, "" if boot == "" else " -- " + boot])

	# --- 3b. ROAD: the walk law answers the roster's own point -------------
	for row in rows:
		var drift := _arc_m(_seat_from_row(row), _walk_seat(row))
		_assert(drift >= 0.0 and drift <= 1.0,
			"village ring -- the walk law places '%s' on its roster seat (%.2f m of road clearance)" % [
				str(row.get("npc_id", "")), drift])

	# --- 4. WALK: the elder is the first giver, the forge is the first shop --
	var elder := _row_by_id(rows, "npc_village_elder")
	var smith := _row_by_id(rows, "npc_blacksmith_village")
	var hall_gap := _arc_m(_seat_from_row(elder), _seat_from_row(smith))
	_assert(not elder.is_empty() and not smith.is_empty() and hall_gap >= 0.0 and hall_gap <= HALL_BUDGET_M,
		"the elder-to-blacksmith walk is short (%.1f m, budget %.0f m)" % [hall_gap, HALL_BUDGET_M])

	# --- 5. SPACING --------------------------------------------------------
	var closest := -1.0
	var closest_pair := ""
	for i in range(rows.size()):
		for j in range(i + 1, rows.size()):
			var gap := _arc_m(_seat_from_row(rows[i]), _seat_from_row(rows[j]))
			if gap >= 0.0 and (closest < 0.0 or gap < closest):
				closest = gap
				closest_pair = "%s/%s" % [str(rows[i].get("npc_id", "")), str(rows[j].get("npc_id", ""))]
	var pile := ""
	for i in range(rows.size()):
		for j in range(i + 1, rows.size()):
			var refusal := _spacing_refusal(rows[i], rows[j])
			if refusal != "" and pile == "":
				pile = refusal
	_assert(pile == "", "no two village seats share one interaction reach (closest %s at %.1f m, floor %.0f m)%s" % [
		closest_pair, closest, SPACING_MIN_M, "" if pile == "" else " -- " + pile])

	# --- 6. WILDERNESS -----------------------------------------------------
	var elder_seat := _seat_from_row(elder)
	var nearest_wolf := -1.0
	var nearest_label := ""
	for row in _content.batch_plan():
		var template = _ds.get_enemy(str(row.get("template_id", "")))
		if template == null or str(template.display_name) != "Wolf":
			continue
		var m := _arc_m(_seat_from_row(row), elder_seat)
		if m >= 0.0 and (nearest_wolf < 0.0 or m < nearest_wolf):
			nearest_wolf = m
			nearest_label = "bearing %.1f reach %.5f" % [
				float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0))]
	_assert(nearest_wolf >= 0.0 and nearest_wolf <= WILDERNESS_BUDGET_M,
		"the nearest wolf batch still stands within %.0f m of the elder (%.1f m at %s)" % [
			WILDERNESS_BUDGET_M, nearest_wolf, nearest_label])

	# --- 7. CONTROL: the old row and a pile are both refused, by name -------
	var stale := {"npc_id": "npc_merchant_general", "bearing_deg": -14.0, "reach_rad": 0.013, "frame": FRAME_SPAWN}
	var stale_refusal := _ring_refusal(stale, _centre)
	_assert(stale_refusal != "",
		"control -- the pre-round 0.013 rad merchant row is REFUSED by the ring budget: %s" % stale_refusal)
	var piled := {"npc_id": "npc_piled_test", "bearing_deg": 200.0, "reach_rad": 0.0013, "frame": FRAME_SPAWN}
	var pile_refusal := _spacing_refusal(elder, piled)
	_assert(pile_refusal != "",
		"control -- a seat 2 m from the elder is REFUSED by the spacing law: %s" % pile_refusal)

	# --- REPORTED, NOT GATED ----------------------------------------------
	## A capitol row's bearing rides the strand frame, not the spawn plaza, so
	## its authored reach (reach_rad * radius on ITS frame) is printed here;
	## the ring itself is judged on that frame by test_capitol_reach.
	for row in _rows(FRAME_CAPITOL):
		print("  REPORT capitol seat %-28s authored %.1f m on the capitol frame (gated in test_capitol_reach)" % [
			str(row.get("npc_id", "")), float(row.get("reach_rad", 0.0)) * _radius])
	var frame_record = load("res://data/balance/village_frames.tres")
	if frame_record != null:
		for row in frame_record.rows:
			print("  REPORT village structure %-12s bearing %6.1f, %.1f m from the plaza (data/balance/village_frames.tres)" % [
				str(row.get("prop_name", "")), float(row.get("bearing_deg", 0.0)),
				float(row.get("distance_m", 0.0))])
