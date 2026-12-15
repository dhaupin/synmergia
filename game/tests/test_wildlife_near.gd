## test_wildlife_near -- the FIRST FIGHT is a walk, and the safe one is closer
## than the dangerous one.
##
## Round 80 could not start a fight on a fresh hero and reported "the nearest
## hostile is ~110 m of arc from spawn"; round 81 asked this lane to move it.
## Measuring first FALSIFIED that premise for the wolves: the roster's two wolf
## batches stand 110 m and 130 m out, and 110 m at the body's own 6.0 m/s walk
## is 18 s -- a fair first walk, and inside the 130 m wilderness budget
## `test_village_reach` already states. The walk the round-80 note timed was
## taken on a 1.3 fps software renderer, where the physics budget, not the
## distance, is what is slow.
##
## The defect that WAS real is the safe first fight. `training_dummy` is the one
## body in the world authored `is_dummy` + `aggro_range 0` + "never fights back,
## never drops loot": the only target a brand-new hero can hit without dying.
## Its own roster comment calls it "a training dummy on the plaza", and it stood
## 200 m from the boot landing -- past the whole 60 m village ring, three times
## the walk to the elder. Moved to 20 m on a bearing clear of every seat, guard
## post, prop and the cartway (measured below).
##
## The laws here, each a literal on purpose (a probe that borrows a knob cannot
## catch the knob turned):
##
##   1 RECORD     the world content record loads and validates, names 4 rows,
##                every template resolves to an EnemyData, exactly one row is a
##                dummy (the safe first fight exists at all);
##   2 MEASURE    every row's arc from the boot landing, in metres, printed;
##   3 HOSTILE    the nearest hostile is inside the 130 m wilderness budget AND
##                inside 30 s of the 6.0 m/s walk;
##   4 FIRST      the safe first fight stands inside 40 m of the landing -- the
##                budget this file adds;
##   5 SANCTUARY  no row stands inside the 12 m spawn sanctuary (EnemyAI's own
##                SPAWN_SANCTUARY_RADIUS): a body on the landing crowds the
##                first click and can never be pulled;
##   6 SPACING    no row stands inside 12 m of another row, a village seat or a
##                guard post (one interaction reach, the same budget
##                `test_village_reach` uses);
##   7 CARTWAY    the first-fight body clears the road respect belt (0.5, the
##                ZoneSpawner contract) -- a dummy on the highway is a traffic
##                problem, and the world-content roster does NOT run the road
##                nudge the zone spawn rung runs;
##   8 CONTROL    the same budget functions REFUSE the pre-round-81 dummy row
##                (320 deg, 0.010 rad = 200 m) and a row authored 8 m out, in
##                the words they report. A gate that cannot red is not a gate.
##
## REPORTED, NOT GATED: the other three rows' road clearance. The zone spawn
## rung nudges a seat off the cartway; this roster does not, so a beast on the
## road is a real (older) defect that belongs to the placement path, not to the
## fix this file asks for. It is printed so a later lane can see it.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_wildlife_near -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const CONTENT_ID := "main"

## The wilderness budget `test_village_reach` leg 6 states as its own claim.
const WILDERNESS_BUDGET_M := 130.0
## This file's claim: the SAFE first fight is a short walk, not a trek.
const FIRST_FIGHT_BUDGET_M := 40.0
## `EnemyAI.SPAWN_SANCTUARY_RADIUS`.
const SANCTUARY_MIN_M := 12.0
## `UIPanel.DEFAULT_MAX_INTERACT_DISTANCE` -- one interaction reach.
const SPACING_MIN_M := 12.0
## `globe_player.WALK_SPEED_DEFAULT`.
const WALK_SPEED_MPS := 6.0
## The walk budget in seconds, stated so a slow walk names its own number.
const HOSTILE_WALK_BUDGET_S := 30.0
## `ZoneSpawner.ROAD_RESPECT_MIN`'s contract, as a literal.
const ROAD_RESPECT_MIN := 0.5

const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")

var _checks: int = 0
var _fails: int = 0
var _ds = null
var _content = null
var _radius: float = 20000.0
var _landing: Vector3 = Vector3.ZERO
var _seed: PackedByteArray = PackedByteArray()


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_run()
	print("")
	print("=== WILDLIFE NEAR: %d passed, %d failed (%d checks) ===" % [
		_checks - _fails, _fails, _checks])
	quit(0 if _fails == 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


## The seat the live scene builds: the spawn plaza's tangent frame, the authored
## bearing, the authored reach (`GlobeWorld._globe_enemy_surface` -- at the
## planet scale its bench reach floor is 0.0, so the arithmetic IS the seat).
func _seat_dir(row: Dictionary) -> Vector3:
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var reach: float = float(row.get("reach_rad", 0.0))
	return (center + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


func _arc_m(a: Vector3, b: Vector3) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return -1.0
	return a.normalized().angle_to(b.normalized()) * _radius


## The template's own name for a row, so every red names a body.
func _label(row: Dictionary) -> String:
	return "%s@%s/%.4f" % [str(row.get("template_id", "?")),
		str(row.get("bearing_deg", 0.0)), float(row.get("reach_rad", 0.0))]


func _is_dummy(row: Dictionary) -> bool:
	var tpl = _ds.get_enemy(str(row.get("template_id", ""))) if _ds.has_method("get_enemy") else null
	return tpl != null and bool(tpl.get("is_dummy"))


## The hostile-walk law. Returns "" when the row is inside the budget, or the
## sentence naming it when it is not -- the same function answers the green leg
## and the control below.
func _hostile_refusal(row: Dictionary) -> String:
	var m: float = _arc_m(_seat_dir(row), _landing)
	if m < 0.0:
		return "'%s' cannot be measured (unresolved seat or landing)" % _label(row)
	if m > WILDERNESS_BUDGET_M:
		return "'%s' stands %.1f m from the boot landing (> %.0f m)" % [
			_label(row), m, WILDERNESS_BUDGET_M]
	var s: float = m / WALK_SPEED_MPS
	if s > HOSTILE_WALK_BUDGET_S:
		return "'%s' is %.1f s of walking away at %.1f m/s (> %.0f s)" % [
			_label(row), s, WALK_SPEED_MPS, HOSTILE_WALK_BUDGET_S]
	return ""


## The first-fight law: the SAFE target a new hero can hit without dying.
func _first_fight_refusal(row: Dictionary) -> String:
	var m: float = _arc_m(_seat_dir(row), _landing)
	if m < 0.0:
		return "'%s' cannot be measured (unresolved seat or landing)" % _label(row)
	if m > FIRST_FIGHT_BUDGET_M:
		return "the safe first fight '%s' stands %.1f m from the boot landing (> %.0f m)" % [
			_label(row), m, FIRST_FIGHT_BUDGET_M]
	if m < SANCTUARY_MIN_M:
		return "'%s' stands %.1f m out, inside the %.0f m spawn sanctuary" % [
			_label(row), m, SANCTUARY_MIN_M]
	return ""


func _run() -> void:
	# --- 1. RECORD ---------------------------------------------------------
	var rec = load("res://data/world_content/world_content_%s.tres" % CONTENT_ID)
	_content = _ds.get_world_content(CONTENT_ID) if _ds != null and _ds.has_method("get_world_content") else null
	_ok("the world content record loads", rec != null and _content != null, "world_content_%s.tres" % CONTENT_ID)
	if _content == null:
		return
	_ok("the record validates", _content.is_valid(), str(_content.refusal()))
	_radius = ZoneSpawnerRef.world_radius()
	_landing = TerrainGenRef.SPAWN_CENTER
	_seed = TerrainGenRef.world_seed_bytes()
	var rows: Array = _content.batch_plan()
	_ok("the roster is measured (control: not an empty record)", rows.size() > 0, "%d rows, radius %.0f m" % [rows.size(), _radius])
	if rows.is_empty():
		return
	var unresolved: Array = []
	var dummies: Array = []
	var hostiles: Array = []
	for row in rows:
		if _ds.get_enemy(str(row.get("template_id", ""))) == null:
			unresolved.append(str(row.get("template_id", "")))
		elif _is_dummy(row):
			dummies.append(row)
		else:
			hostiles.append(row)
	_ok("every roster row resolves to an EnemyData", unresolved.is_empty(), str(unresolved) if not unresolved.is_empty() else "all %d" % rows.size())
	_ok("exactly one row is the safe first fight (a dummy)", dummies.size() == 1,
		"%d dummy row(s): %s" % [dummies.size(), str(dummies.map(func(r): return _label(r)))])

	# --- 2. MEASURE --------------------------------------------------------
	print("  -- seats, as arcs from the boot landing --")
	for row in rows:
		var m: float = _arc_m(_seat_dir(row), _landing)
		print("     %-28s %7.1f m  %5.1f s at %.1f m/s%s" % [
			_label(row), m, m / WALK_SPEED_MPS, WALK_SPEED_MPS,
			"   (dummy: never fights back)" if _is_dummy(row) else ""])

	# --- 3. HOSTILE -------------------------------------------------------
	var nearest = null
	var nearest_m: float = INF
	for row in hostiles:
		var m: float = _arc_m(_seat_dir(row), _landing)
		if m >= 0.0 and m < nearest_m:
			nearest_m = m
			nearest = row
	_ok("the roster HAS a hostile to fight (control)", nearest != null, "%d hostile row(s)" % hostiles.size())
	if nearest != null:
		var why: String = _hostile_refusal(nearest)
		_ok("the nearest hostile is a short walk (<= %.0f m and <= %.0f s)" % [
			WILDERNESS_BUDGET_M, HOSTILE_WALK_BUDGET_S],
			why == "", why if why != "" else "%s at %.1f m" % [_label(nearest), nearest_m])
	var over: Array = []
	for row in hostiles:
		var why2: String = _hostile_refusal(row)
		if why2 != "":
			over.append(why2)
	print("     NOTE  %d of %d hostile rows stand past the %.0f m budget: %s" % [
		over.size(), hostiles.size(), WILDERNESS_BUDGET_M,
		str(over) if not over.is_empty() else "none"])

	# --- 4. FIRST ---------------------------------------------------------
	var first = dummies[0] if not dummies.is_empty() else null
	if first != null:
		var why3: String = _first_fight_refusal(first)
		_ok("the safe first fight is a short walk (<= %.0f m from the landing)" % FIRST_FIGHT_BUDGET_M,
			why3 == "", why3 if why3 != "" else "%s at %.1f m (%.1f s)" % [
				_label(first), _arc_m(_seat_dir(first), _landing),
				_arc_m(_seat_dir(first), _landing) / WALK_SPEED_MPS])
	else:
		_ok("the safe first fight exists", false, "no row authors an is_dummy template")

	# --- 5. SANCTUARY -----------------------------------------------------
	var crowded: Array = []
	for row in rows:
		var m2: float = _arc_m(_seat_dir(row), _landing)
		if m2 >= 0.0 and m2 < SANCTUARY_MIN_M:
			crowded.append("%s at %.1f m" % [_label(row), m2])
	_ok("no body stands inside the %.0f m spawn sanctuary" % SANCTUARY_MIN_M, crowded.is_empty(),
		str(crowded) if not crowded.is_empty() else "%d rows clear" % rows.size())

	# --- 6. SPACING -------------------------------------------------------
	var others: Array = []
	for row in _content.town_npc_plan():
		if str(row.get("frame", "spawn")) == "spawn":
			others.append({"bearing_deg": float(row.get("bearing_deg", 0.0)),
				"reach_rad": float(row.get("reach_rad", 0.0)), "_name": str(row.get("npc_id", ""))})
	for row in _content.guard_plan():
		others.append({"bearing_deg": float(row.get("bearing_deg", 0.0)),
			"reach_rad": float(row.get("reach_rad", 0.0)), "_name": str(row.get("guard_id", ""))})
	var tight: Array = []
	for row in rows:
		for other in others:
			var gap: float = _arc_m(_seat_dir(row), _seat_dir(other))
			if gap >= 0.0 and gap < SPACING_MIN_M:
				tight.append("%s vs %s: %.1f m" % [_label(row), str(other.get("_name", "")), gap])
	for i in range(rows.size()):
		for j in range(i + 1, rows.size()):
			var gap2: float = _arc_m(_seat_dir(rows[i]), _seat_dir(rows[j]))
			if gap2 >= 0.0 and gap2 < SPACING_MIN_M:
				tight.append("%s vs %s: %.1f m" % [_label(rows[i]), _label(rows[j]), gap2])
	_ok("no body stands inside %.0f m of a seat, a guard or another body" % SPACING_MIN_M,
		tight.is_empty(), str(tight) if not tight.is_empty() else "%d rows clear of %d seats/posts" % [rows.size(), others.size()])

	# --- 7. CARTWAY -------------------------------------------------------
	var on_road: Array = []
	for row in rows:
		var clear: float = TerrainGenRef.road_clearance_at(_seat_dir(row), _seed)
		print("     road  %-28s clearance %.2f%s" % [_label(row), clear,
			"  <- the first fight" if first != null and row == first else ""])
		if row == first and clear < ROAD_RESPECT_MIN:
			on_road.append("%s clears %.2f (< %.2f)" % [_label(row), clear, ROAD_RESPECT_MIN])
	_ok("the safe first fight stands off the cartway (>= %.2f)" % ROAD_RESPECT_MIN,
		on_road.is_empty(), str(on_road) if not on_road.is_empty() else "clear")
	var beast_on_road: int = 0
	for row in hostiles:
		if TerrainGenRef.road_clearance_at(_seat_dir(row), _seed) < ROAD_RESPECT_MIN:
			beast_on_road += 1
	print("     NOTE  %d of %d hostile rows sit inside the road respect belt (the zone spawn rung nudges those; this roster does not)" % [
		beast_on_road, hostiles.size()])

	# --- 8. CONTROL -------------------------------------------------------
	var old_dummy := {"template_id": "training_dummy", "bearing_deg": 320.0, "reach_rad": 0.010}
	var old_why: String = _first_fight_refusal(old_dummy)
	_ok("CONTROL the pre-round-81 dummy row is REFUSED by the first-fight law", old_why != "",
		old_why if old_why != "" else "it was accepted -- the law cannot red")
	var close_dummy := {"template_id": "training_dummy", "bearing_deg": 60.0, "reach_rad": 0.0004}
	var close_why: String = _first_fight_refusal(close_dummy)
	_ok("CONTROL a body authored 8 m out is REFUSED (the sanctuary)",
		close_why != "" and close_why.contains("sanctuary"),
		close_why if close_why != "" else "it was accepted")
	var far_wolf := {"template_id": "wolf", "bearing_deg": 70.0, "reach_rad": 0.02}
	var far_why: String = _hostile_refusal(far_wolf)
	_ok("CONTROL a beast authored 400 m out is REFUSED by the hostile law", far_why != "",
		far_why if far_why != "" else "it was accepted")
