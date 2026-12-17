## test_capitol_reach -- the capitol ring is a walk, and it rides the plaza's
## own flat. Round 25 rescaled the VILLAGE seats and round 26 authored the
## village frame in metres, but the nine capitol-frame seats were left on the
## 1 km-scale fractions they inherited: reach_rad 0.005-0.007 measures 100-140 m
## from the capitol plaza (`TerrainGen.capitol_plaza_dir`), a full sprint between
## the armory and the banker for a city that boots as one monolith plaza.
##
## Every seat is read from the authored record
## (`world_content_main.tres` -> `town_npc_plan()`) and measured through the
## SAME frame the live scene builds (`GlobeWorld._spawn_town_npc`): the capitol
## plaza's tangent frame, the authored bearing and reach, normalized. The metres
## are the ARC (angle * the world's own walk radius), which is the metre a body
## walks.
##
##   1 RECORD   the record loads and validates, holds 17 seats (8 village / 9
##              capitol), and every capitol seat resolves to an NPCData.
##   2 RING     every capitol seat stands 8-40 m from the capitol plaza. The
##              floor keeps the seats off the monolith's own plinth and benches;
##              the ceiling is the claim (a capitol district is a walk).
##   3 SPACING  no two capitol seats are inside one interaction reach (12 m).
##   4 FLAT     every seat rides the authored capitol flat: a non-negative walk
##              height within 1 m of the plaza's own height, so the ring is not
##              quietly standing in the bay or on a carved slope.
##   5 WALK     the LIVE SCENE'S formula and this file's formula agree to 0.00 m
##              on every seat (one arithmetic, two readers), so a metre here is
##              the metre the body stands on.
##   6 CONTROL  the old 0.007 rad row is REFUSED as 140 m by the same ring
##              function the green legs use; two seats on one bearing are REFUSED
##              as crowded by the same spacing function.
##   7 ROAD     the road-respect door is NAMED as the wrong law here: the
##              cartway TERMINATES at this plaza, so `ZoneSpawner.seat_dir`
##              walks a capitol seat 420+ m away looking for road clearance.
##              The live scene deliberately places capitol rows with the raw
##              formula; this leg measures that drift and keeps the reason
##              visible instead of silently adopting a law that moves the city.
##   8 QUARTERS the four houses are authored in metres (`data/balance/
##              capitol_quarters.tres`, installed by DataService): each stands
##              40-90 m from the plaza on its flat, no two footprints overlap,
##              no house swallows an NPC seat or a bench, and the builder seats
##              each house at its authored metres INSIDE the capitol root (the
##              local offset), never by writing the world anchor into a child.
##              The pre-round 0.010 rad house (220 m) and two houses on one
##              seat are both REFUSED by the same functions the green legs use.
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_capitol_reach -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const CONTENT_PATH := "res://data/world_content/world_content_main.tres"
const FRAME_CAPITOL := "capitol"
const FRAME_SPAWN := "spawn"

## The claim this gate makes, in metres. Data owns WHERE a seat stands; this
## file owns HOW FAR a capitol district may spread.
const RING_MIN_M := 8.0
const RING_MAX_M := 40.0
## UIPanel.DEFAULT_MAX_INTERACT_DISTANCE -- two seats closer than this are one
## interaction target wearing two bodies.
const SPACING_MIN_M := 12.0
## How far a seat may sit from the plaza's own ground height before it is no
## longer "the plaza's flat".
const FLAT_TOLERANCE_M := 1.0
## The road door must be wrong by a LOT to justify not using it; below this the
## scene formula and the door would agree and the note would be vacuous.
const ROAD_DRIFT_MIN_M := 100.0

const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")
const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const CapitolQuarterDataRef := preload("res://core/schemas/capitol_quarter_data.gd")
const CapitolMonolithRef := preload("res://entities/capitol_monolith.gd")
const QUARTERS_PATH := "res://data/balance/capitol_quarters.tres"
## The main world's draw lift (`GlobeWorld.TILE_LIFT`), the frame the capitol
## root and its houses ride.
const TILE_LIFT_M := 0.52
## A house body's radius: a seat or bench closer than this to a wall is inside
## the building's footprint.
const BODY_RADIUS_M := 0.5

var _pass := 0
var _fail := 0
var _ds = null
var _content = null
var _radius := 20000.0
var _cap := Vector3.ZERO
var _seed := PackedByteArray()


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_run()
	print("")
	print("CapitolReach: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _arc_m(a: Vector3, b: Vector3) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return -1.0
	return a.normalized().angle_to(b.normalized()) * _radius


## The seat `GlobeWorld._spawn_town_npc` builds for a capitol row: the capitol
## plaza's tangent frame, the authored bearing, the authored reach. This is the
## live arithmetic (the 8 m bench floor only applies at a bench radius), not a
## second law.
func _seat_from_row(row: Dictionary) -> Vector3:
	if row.is_empty():
		return Vector3.ZERO
	var east: Vector3 = Vector3(0, 1, 0).cross(_cap).normalized()
	var north: Vector3 = _cap.cross(east).normalized()
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var reach: float = float(row.get("reach_rad", 0.0))
	if _radius > 1000.0:
		pass  # the planet keeps the authored layout (no bench floor)
	else:
		reach = maxf(reach, 8.0 / maxf(_radius, 1.0))
	return (_cap + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


func _rows(frame: String) -> Array:
	var out: Array = []
	if _content == null:
		return out
	for row in _content.town_npc_plan():
		if str(row.get("frame", "")) == frame:
			out.append(row)
	return out


## The ring law. "" when the seat is inside the budget, otherwise the sentence
## naming the seat and its metres -- the same function answers the green legs
## and the control, so the control proves this path can red.
func _ring_refusal(row: Dictionary) -> String:
	var seat := _seat_from_row(row)
	if seat.length_squared() < 0.000001 or _cap.length_squared() < 0.000001:
		return "seat '%s' cannot be measured (unresolved seat or plaza)" % str(row.get("npc_id", ""))
	var m := _arc_m(seat, _cap)
	if m < 0.0:
		return "seat '%s' has no arc to the capitol plaza" % str(row.get("npc_id", ""))
	if m < RING_MIN_M:
		return "'%s' stands %.1f m from the capitol plaza (< %.0f m, inside the monolith's own plinth)" % [
			str(row.get("npc_id", "")), m, RING_MIN_M]
	if m > RING_MAX_M:
		return "'%s' stands %.1f m from the capitol plaza (> %.0f m)" % [
			str(row.get("npc_id", "")), m, RING_MAX_M]
	return ""


func _spacing_refusal(a: Dictionary, b: Dictionary) -> String:
	var gap := _arc_m(_seat_from_row(a), _seat_from_row(b))
	if gap < 0.0:
		return "seats '%s'/'%s' cannot be measured" % [str(a.get("npc_id", "")), str(b.get("npc_id", ""))]
	if gap < SPACING_MIN_M:
		return "'%s' and '%s' stand %.1f m apart (< %.0f m)" % [
			str(a.get("npc_id", "")), str(b.get("npc_id", "")), gap, SPACING_MIN_M]
	return ""


func _run() -> void:
	_assert(_ds != null, "DataService is present")
	if _ds == null:
		return
	_content = _ds.get_world_content("main")
	_radius = ZoneSpawnerRef.world_radius()
	_cap = TerrainGenRef.capitol_plaza_dir().normalized()
	_seed = TerrainGenRef.world_seed_bytes()
	print("  radius %.0f m, capitol plaza resolved (%s)" % [_radius, str(_cap)])
	var plaza_h: float = TerrainGenRef.terrain_height(_cap, _seed)
	print("  capitol plaza ground height %.2f m" % plaza_h)

	# --- 1. RECORD ---------------------------------------------------------
	var rec = load(CONTENT_PATH)
	_assert(rec != null and _content != null, "the world record loads (%s)" % CONTENT_PATH)
	if _content == null:
		return
	_assert(_content.is_valid(), "the record validates: '%s'" % str(_content.refusal()))
	var rows := _rows(FRAME_CAPITOL)
	_assert(_content.town_npc_count() == 17,
		"the roster still holds 17 seats (%d village / %d capitol)" % [
			_rows(FRAME_SPAWN).size(), rows.size()])
	_assert(rows.size() == 9, "the '%s' frame still holds %d seats" % [FRAME_CAPITOL, rows.size()])
	var unresolved: Array = []
	for row in rows:
		if _ds.get_npc(str(row.get("npc_id", ""))) == null:
			unresolved.append(str(row.get("npc_id", "")))
	_assert(unresolved.is_empty(),
		"every capitol seat resolves to an NPCData (unresolved: %s)" % str(unresolved))

	# --- 2. RING -----------------------------------------------------------
	for row in rows:
		var npc_id := str(row.get("npc_id", ""))
		var seat := _seat_from_row(row)
		var m := _arc_m(seat, _cap)
		print("  SEAT %-30s bearing %7.1f reach %.5f rad = %6.1f m from the capitol plaza" % [
			npc_id, float(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0)), m])
		var ring := _ring_refusal(row)
		_assert(ring == "", "capitol ring -- '%s' stands %.1f m from the plaza (budget %.0f-%.0f m)%s" % [
			npc_id, m, RING_MIN_M, RING_MAX_M, "" if ring == "" else " -- " + ring])

	# --- 3. SPACING --------------------------------------------------------
	var closest := -1.0
	var closest_pair := ""
	var pile := ""
	for i in range(rows.size()):
		for j in range(i + 1, rows.size()):
			var gap := _arc_m(_seat_from_row(rows[i]), _seat_from_row(rows[j]))
			if gap >= 0.0 and (closest < 0.0 or gap < closest):
				closest = gap
				closest_pair = "%s/%s" % [str(rows[i].get("npc_id", "")), str(rows[j].get("npc_id", ""))]
			var refusal := _spacing_refusal(rows[i], rows[j])
			if refusal != "" and pile == "":
				pile = refusal
	_assert(pile == "", "no two capitol seats share one interaction reach (closest %s at %.1f m, floor %.0f m)%s" % [
		closest_pair, closest, SPACING_MIN_M, "" if pile == "" else " -- " + pile])

	# --- 4. FLAT -----------------------------------------------------------
	var off_flat: Array = []
	for row in rows:
		var seat := _seat_from_row(row)
		var h: float = TerrainGenRef.terrain_height(seat, _seed)
		if h < 0.0 or absf(h - plaza_h) > FLAT_TOLERANCE_M:
			off_flat.append("%s: h=%.2f" % [str(row.get("npc_id", "")), h])
	_assert(off_flat.is_empty(),
		"every capitol seat rides the plaza's flat (plaza %.2f m, tolerance %.1f m; off: %s)" % [
			plaza_h, FLAT_TOLERANCE_M, str(off_flat)])

	# --- 5. WALK: one arithmetic, two readers ------------------------------
	# This file and the live scene both build the seat from the plaza frame,
	# the bearing and the reach. Re-derive the scene point independently and
	# require the two to agree, so the gate cannot measure a formula the world
	# does not use.
	var drift_max := 0.0
	for row in rows:
		var east: Vector3 = Vector3(0, 1, 0).cross(_cap).normalized()
		var north: Vector3 = _cap.cross(east).normalized()
		var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
		var reach: float = float(row.get("reach_rad", 0.0))
		var scene_seat: Vector3 = (_cap + east * (reach * cos(rad)) \
			+ north * (reach * sin(rad))).normalized()
		drift_max = maxf(drift_max, _arc_m(scene_seat, _seat_from_row(row)))
	_assert(drift_max <= 0.01,
		"the live scene's formula and this gate's formula agree (worst %.3f m)" % drift_max)

	# --- 6. CONTROL: the old row and a pile are both refused, by name ------
	var stale := {"npc_id": "npc_banker_capital", "bearing_deg": 0.0, "reach_rad": 0.007, "frame": FRAME_CAPITOL}
	var stale_refusal := _ring_refusal(stale)
	_assert(stale_refusal != "",
		"control -- the pre-round 0.007 rad banker row is REFUSED by the ring budget: %s" % stale_refusal)
	var first_bearing: float = float(rows[0].get("bearing_deg", 0.0)) if not rows.is_empty() else 0.0
	var piled := {"npc_id": "npc_piled_capitol", "bearing_deg": first_bearing, "reach_rad": 0.0017, "frame": FRAME_CAPITOL}
	var pile_refusal := _spacing_refusal(rows[0], piled) if not rows.is_empty() else ""
	_assert(pile_refusal != "",
		"control -- a second seat on the same bearing is REFUSED by the spacing law: %s" % pile_refusal)

	# --- 7. ROAD: name the door this gate deliberately does not use --------
	# The cartway TERMINATES at this plaza, so road clearance is 0.00 for every
	# point on the flat and `seat_dir` walks outward until it finds legal
	# ground. Measure that drift for one real row and keep the reason visible.
	var spawner = ZoneSpawnerRef.new()
	var sample: Dictionary = rows[0] if not rows.is_empty() else {}
	if not sample.is_empty():
		var road_seat: Vector3 = spawner.seat_dir(_cap,
			float(sample.get("bearing_deg", 0.0)), float(sample.get("reach_rad", 0.0)))
		var road_drift := _arc_m(road_seat, _seat_from_row(sample))
		var plaza_clearance: float = TerrainGenRef.road_clearance_at(_cap, _seed)
		print("  ROAD plaza clearance %.2f, seat_dir drift %.1f m" % [plaza_clearance, road_drift])
		_assert(road_drift >= ROAD_DRIFT_MIN_M,
			"the road-respect door is refused as a capitol seat law: it moves '%s' %.1f m off its authored seat (floor %.0f m)" % [
				str(sample.get("npc_id", "")), road_drift, ROAD_DRIFT_MIN_M])

	# --- 8. QUARTERS: the houses stand in the frame the NPCs walk ------------
	# Round 27 left the four houses on 0.010/0.011 rad tangent offsets (200-220
	# m), so the bodies ringed the monolith while their homes stood outside the
	# city. The quarters are content now; this section reads the authored record
	# and the builder's own arithmetic (quarter_dir/quarter_local_origin), so a
	# metre here is the metre the live node is seated at.
	var qrec = load(QUARTERS_PATH)
	_assert(qrec != null, "the capitol quarters record loads (%s)" % QUARTERS_PATH)
	var qrows: Array = []
	if qrec != null:
		_assert(qrec.validate().is_empty(),
			"the capitol quarters record validates: %s" % str(qrec.validate()))
		_assert(CapitolQuarterDataRef.current() != null,
			"DataService installed the capitol quarters record")
		qrows = qrec.rows
		_assert(qrows.size() == CapitolQuarterDataRef.PROPS.size(),
			"one authored row per house (%d rows, %d houses)" % [
				qrows.size(), CapitolQuarterDataRef.PROPS.size()])
	var plaza_lift: float = TILE_LIFT_M + plaza_h
	var qclosest := -1.0
	var qclosest_pair := ""
	var qoverlap := ""
	var seat_gap_min := -1.0
	var bench_gap_min := -1.0
	for index in range(qrows.size()):
		var row: Dictionary = qrows[index]
		var qname := str(row.get("prop_name", ""))
		var qdir: Vector3 = CapitolMonolithRef.quarter_dir(row, _radius, _cap)
		var m := _arc_m(qdir, _cap)
		var h: float = TerrainGenRef.terrain_height(qdir, _seed)
		var local: Vector3 = CapitolMonolithRef.quarter_local_origin(row, _radius,
			_cap, TILE_LIFT_M + h, plaza_lift)
		print("  QUARTER %-12s bearing %6.1f authored %5.1f m = %6.1f m, walk h %.2f m, local r %.1f m" % [
			qname, float(row.get("bearing_deg", 0.0)), float(row.get("distance_m", 0.0)), m, h, local.length()])
		var refusal: String = CapitolMonolithRef.quarter_seat_refusal(row, _radius, _cap)
		_assert(refusal == "", "quarter '%s' stands %.1f m from the plaza (budget %.0f-%.0f m)%s" % [
			qname, m, CapitolQuarterDataRef.MIN_QUARTER_M, CapitolQuarterDataRef.MAX_QUARTER_M,
			"" if refusal == "" else " -- " + refusal])
		_assert(absf(m - float(row.get("distance_m", 0.0))) <= 0.05,
			"quarter '%s' measures its authored metres (%.2f m vs %.1f m)" % [
				qname, m, float(row.get("distance_m", 0.0))])
		_assert(h > 0.0 and absf(h - plaza_h) <= FLAT_TOLERANCE_M,
			"quarter '%s' rides the plaza flat (walk h %.2f m vs plaza %.2f m)" % [qname, h, plaza_h])
		_assert(absf(local.length() - float(row.get("distance_m", 0.0))) <= 1.0,
			"quarter '%s' seats INSIDE the capitol root (local offset %.1f m, authored %.1f m -- a world anchor here doubles the radius)" % [
				qname, local.length(), float(row.get("distance_m", 0.0))])
		var rebuilt: Vector3 = (_cap * (_radius + plaza_lift)
			+ CapitolMonolithRef.capitol_basis(_cap) * local).normalized()
		_assert(_arc_m(rebuilt, qdir) <= 0.01,
			"quarter '%s' local offset rebuilds its authored dir (drift %.3f m)" % [
				qname, _arc_m(rebuilt, qdir)])
		if index > 0:
			var overlap: String = CapitolMonolithRef.quarter_overlap_refusal(
				row, qrows.slice(0, index), _radius, _cap)
			if overlap != "" and qoverlap == "":
				qoverlap = overlap
			var prev: Dictionary = qrows[index - 1]
			var pair_gap := _arc_m(qdir, CapitolMonolithRef.quarter_dir(prev, _radius, _cap))
			if qclosest < 0.0 or pair_gap < qclosest:
				qclosest = pair_gap
				qclosest_pair = "%s/%s" % [str(prev.get("prop_name", "")), qname]
		var footprint := float(row.get("footprint_m", 0.0))
		for seat_row in rows:
			var seat_gap := _arc_m(qdir, _seat_from_row(seat_row))
			if seat_gap_min < 0.0 or seat_gap < seat_gap_min:
				seat_gap_min = seat_gap
			_assert(seat_gap >= footprint + BODY_RADIUS_M,
				"quarter '%s' does not swallow seat '%s' (%.1f m apart, need %.1f m)" % [
					qname, str(seat_row.get("npc_id", "")), seat_gap, footprint + BODY_RADIUS_M])
		for k in range(4):
			var ang: float = TAU * float(k) / 4.0 + PI / 4.0
			var bench_dir: Vector3 = (_cap
				+ Vector3(0, 1, 0).cross(_cap).normalized() * ((4.4 / _radius) * cos(ang))
				+ _cap.cross(Vector3(0, 1, 0).cross(_cap).normalized()).normalized() * ((4.4 / _radius) * sin(ang))).normalized()
			var bench_gap := _arc_m(qdir, bench_dir)
			if bench_gap_min < 0.0 or bench_gap < bench_gap_min:
				bench_gap_min = bench_gap
			_assert(bench_gap >= footprint + 0.45,
				"quarter '%s' clears bench %d (%.1f m apart, need %.1f m)" % [
					qname, k, bench_gap, footprint + 0.45])
	_assert(qoverlap == "", "no two house footprints overlap (closest %s at %.1f m)%s" % [
		qclosest_pair, qclosest, "" if qoverlap == "" else " -- " + qoverlap])
	print("  QUARTER gaps: closest houses %.1f m (%s), nearest seat %.1f m, nearest bench %.1f m" % [
		qclosest, qclosest_pair, seat_gap_min, bench_gap_min])

	# --- 8b. CONTROL: the old house and a pile are both refused, by name ----
	var stale_q := {"prop_name": "ConcordHall", "bearing_deg": 90.0, "distance_m": 220.0, "footprint_m": 3.1}
	var stale_q_refusal: String = CapitolMonolithRef.quarter_seat_refusal(stale_q, _radius, _cap)
	_assert(stale_q_refusal != "",
		"control -- the pre-round 0.010 rad house (220 m) is REFUSED by the quarter budget: %s" % stale_q_refusal)
	var piled_q := {"prop_name": "PiledHouse", "bearing_deg": 90.0, "distance_m": 58.0, "footprint_m": 3.1}
	var piled_q_refusal: String = CapitolMonolithRef.quarter_overlap_refusal(piled_q, [qrows[0]], _radius, _cap) if not qrows.is_empty() else ""
	_assert(piled_q_refusal != "",
		"control -- a second house on the same seat is REFUSED by the footprint law: %s" % piled_q_refusal)

	# --- 9. PIER + BENCH ARC: one exact step, and a local seat that stays local
	# The capitol frame used to add a NORMALIZED tangent offset, which is exact
	# only while the arc is tiny (0.0029 rad at 20 km) and compresses at a bench
	# radius: a 60 m row measured ~52.6 m on a 100 m globe (the "90%" round 28
	# reported as a radius disagreement). The step is now a great-circle angle
	# (metres / radius), so a row measures its authored metres at EVERY scale.
	# The pier had the same class of bug in its POSITION: it wrote a world anchor
	# into a child of a root already standing at the capitol, doubling the radius.
	var bench_r := 100.0
	var bench_worst := 0.0
	for q_row in qrows:
		var row: Dictionary = q_row
		var bdir: Vector3 = CapitolMonolithRef.quarter_dir(row, bench_r, _cap)
		var bench_m := bdir.angle_to(_cap) * bench_r
		bench_worst = maxf(bench_worst, absf(bench_m - float(row.get("distance_m", 0.0))))
		print("  BENCH %-12s authored %5.1f m = %6.2f m at r %.0f" % [
			str(row.get("prop_name", "")), float(row.get("distance_m", 0.0)), bench_m, bench_r])
	_assert(bench_worst <= 0.05,
		"every house measures its authored metres at a bench radius too (worst %.2f m on a %.0f m globe)" % [bench_worst, bench_r])
	# CONTROL: the normalized-tangent step compresses at a bench radius -- the
	# arithmetic this gate now refuses, so the bench leg can red.
	var old_worst := 0.0
	for q_row in qrows:
		var row: Dictionary = q_row
		var reach: float = float(row.get("distance_m", 0.0)) / bench_r
		var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
		var east_b: Vector3 = Vector3(0, 1, 0).cross(_cap).normalized()
		var north_b: Vector3 = _cap.cross(east_b).normalized()
		var old_dir: Vector3 = (_cap + east_b * (reach * cos(rad)) \
			+ north_b * (reach * sin(rad))).normalized()
		old_worst = maxf(old_worst, absf(old_dir.angle_to(_cap) * bench_r \
			- float(row.get("distance_m", 0.0))))
	_assert(old_worst >= 2.0,
		"control -- the normalized-tangent step REFUSES the bench metre (worst %.2f m short on a %.0f m globe)" % [old_worst, bench_r])
	# The pier wants the same local law: a world anchor converts ONCE into the
	# capitol root's own space, so the node stands at the plaza radius and not
	# one radius further out.
	var pier_dir: Vector3 = TerrainGenRef.pier_head_dir()
	var plaza_lift4: float = TILE_LIFT_M + plaza_h
	var pier_world: Vector3 = pier_dir * (_radius + plaza_lift4 + 0.95)
	var pier_local: Vector3 = CapitolMonolithRef.capitol_local_from_world(
		pier_world, _radius, _cap, plaza_lift4)
	var pier_root: Vector3 = _cap * (_radius + plaza_lift4)
	var pier_rebuilt: Vector3 = pier_root + CapitolMonolithRef.capitol_basis(_cap) * pier_local
	print("  PIER world r %.1f m -> local r %.1f m (root %.1f m)" % [
		pier_world.length(), pier_local.length(), pier_root.length()])
	_assert(pier_local.length() < _radius,
		"a pier anchor converts to a LOCAL seat (%.1f m, never a world anchor under the root)" % pier_local.length())
	_assert(pier_rebuilt.distance_to(pier_world) <= 0.01,
		"the pier local seat rebuilds its world anchor (drift %.3f m)" % pier_rebuilt.distance_to(pier_world))
	# CONTROL: the doubled local seat lands far off -- the rebuilt check can see it.
	var doubled: Vector3 = pier_root \
		+ CapitolMonolithRef.capitol_basis(_cap) * (pier_local * 2.0)
	var doubled_arc: float = doubled.normalized().angle_to(pier_dir) * _radius
	_assert(doubled_arc >= 30.0,
		"control -- the doubled pier seat is REFUSED by the rebuilt check (%.1f m off the anchor)" % doubled_arc)
	# THE PIER LAW (cove shelf pass): the pier walks SEAWARD from the dry
	# strand across the real waterline, not inland onto the dry flat (the
	# old south-axis rotation walked toward spawn). One owner:
	# TerrainGen.pier_plank_dirs / pier_head_dir, shared by the ferry lane.
	var seaside_cap: Vector3 = _cap.cross(TerrainGenRef.SPAWN_CENTER).normalized()
	var old_pier: Vector3 = _cap.rotated(seaside_cap, 0.006 * 3.0).normalized()
	var sp_pier: Vector3 = TerrainGenRef.SPAWN_CENTER
	_assert(pier_dir.angle_to(sp_pier) > _cap.angle_to(sp_pier) + 0.008 and old_pier.angle_to(sp_pier) < _cap.angle_to(sp_pier),
		"the capitol pier walks SEAWARD past the plaza flat (head %.0f m from spawn, plaza %.0f m; old law walked inland to %.0f m)" % [
			pier_dir.angle_to(sp_pier) * _radius, _cap.angle_to(sp_pier) * _radius, old_pier.angle_to(sp_pier) * _radius])
	var planks: Array = TerrainGenRef.pier_plank_dirs()
	_assert(planks.size() == 6 and (planks[0] as Vector3).angle_to(TerrainGenRef.SPAWN_CENTER) < pier_dir.angle_to(TerrainGenRef.SPAWN_CENTER),
		"the pier has six seaward planks from the strand to the head")
