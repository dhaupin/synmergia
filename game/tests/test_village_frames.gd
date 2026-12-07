## test_village_frames -- the plaza frame is DATA, in METRES, and the
## buildings stand next to the people who live in them.
##
## Before this gate the four plaza structures were angular constants in
## `entities/starter_village.gd` (HALL_REACH 0.017 rad = ~340 m on the 20 km
## planet, FORGE 0.019 = ~380 m, SIGN 0.013 = ~260 m, STORE 0.020 = ~400 m),
## while the round-25 seat edit put those NPCs 22-56 m from spawn. The merchant
## stood 52 m from the plaza while its GeneralStore prop was 400 m out.
##
## The frame now lives in `data/balance/village_frames.tres` (schema
## `core/schemas/village_frame_data.gd`): one row per prop, authored as a
## bearing plus a DISTANCE IN METRES, installed by DataService. The builder
## converts metres to the tangent frame's angle with `distance_m /
## planet_radius`, so a metre row is the same metre at every planet scale.
##
## Legs:
##   1 RECORD    the schema and record load; the record validates; one row per
##               prop; every named seat resolves; HarborDock is not a row; no
##               distance is on the stale 260-400 m ring; the builder keeps no
##               second copy of the ring.
##   2 REFUSAL   with no record installed NOTHING is invented: the builder
##               refuses by name (naming the record), builds no hall, and the
##               harbor still builds on its own anchor law. This is the leg
##               that would have failed against the old constants.
##   3 BUILD     every structure builds, stands the authored distance from the
##               plaza (within 2 m), and rides the walk-law lift.
##   4 SEATS     each structure is within 20 m of the NPC seat its row names.
##   5 HARBOR    the dock rides the apron's outer ring (its own anchor law) and
##               no row authored it.
##   6 SCALE     at a 100 m bench the same rows are still their authored metres
##               (the old floor is gone because metres need none); at a 30 m
##               planet every row is refused by name with its angle, never
##               silently piled.
##   7 MALFORMED a record with one bad distance is refused WHOLE, and the
##               shipped record reinstalls after the refusal.
##
## Run headless:
##
##   sh ./scripts/godot_test_runner.sh test_village_frames -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const RECORD_PATH := "res://data/balance/village_frames.tres"
const SCHEMA_PATH := "res://core/schemas/village_frame_data.gd"
const BUILDER_PATH := "res://entities/starter_village.gd"

## The frame budget: a plaza structure further than this from the spawn centre
## is a different settlement (the round-25 ring budget for PEOPLE is 60 m).
const FRAME_BUDGET_M := 90.0
## How close a structure must stand to the seat its row names.
const SEAT_BUDGET_M := 20.0
## Great-circle tolerance on the authored metres at the world radius.
const ARC_TOL_M := 2.0
## The bench conversion is exact, so the tolerance is tight.
const BENCH_ARC_TOL_M := 0.5
const BENCH_RADIUS_M := 100.0
## A globe this small cannot carry a 29-60 m ring; the builder must refuse.
const TINY_RADIUS_M := 30.0
const TILE_LIFT_M := 0.52

const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")

var _pass := 0
var _fail := 0
var _ds = null
var _schema = null
var _record = null
var _content = null
var _frame = null
var _radius := 20000.0
var _spawn := Vector3.ZERO


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_frame = load(BUILDER_PATH)
	_schema = load(SCHEMA_PATH)
	_record = load(RECORD_PATH)
	_radius = ZoneSpawnerRef.world_radius()
	_spawn = (TerrainGenRef.SPAWN_CENTER as Vector3).normalized()
	_run()
	print("")
	print("VillageFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


## The ground arc in metres between two surface directions at `radius`.
func _arc_m(a: Vector3, b: Vector3, radius: float) -> float:
	if a.length_squared() < 0.000001 or b.length_squared() < 0.000001:
		return -1.0
	return a.normalized().angle_to(b.normalized()) * radius


## The seat `GlobeWorld._spawn_town_npc` builds -- the same arithmetic the live
## scene uses, so a metre here is the metre the body stands on.
func _seat_dir(row: Dictionary) -> Vector3:
	var center: Vector3 = TerrainGenRef.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(center).normalized()
	var north: Vector3 = center.cross(east).normalized()
	var rad: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
	var reach: float = float(row.get("reach_rad", 0.0))
	return (center + east * (reach * cos(rad)) + north * (reach * sin(rad))).normalized()


func _walk_zero(_dir: Vector3) -> float:
	return 0.0


func _build(radius: float) -> Node3D:
	var parent := Node3D.new()
	root.add_child(parent)
	var village: Node3D = _frame.build(parent, radius, TILE_LIFT_M, Callable(self, "_walk_zero"))
	return village


func _run() -> void:
	# --- 1. RECORD ---------------------------------------------------------
	_assert(_frame != null, "the builder script loads (%s)" % BUILDER_PATH)
	if _frame == null:
		return
	_assert(_schema != null, "the frame schema loads (%s)" % SCHEMA_PATH)
	_assert(_record != null, "the frame record loads (%s)" % RECORD_PATH)
	if _schema == null or _record == null:
		return
	_assert(_ds != null, "DataService is present")
	var problems: Array = _record.validate()
	_assert(problems.is_empty(), "the shipped record validates (%s)" % str(problems))
	var rows: Array = _record.rows
	_assert(rows.size() == _schema.PROPS.size(),
		"the record authors one row per plaza prop (%d rows / %d props)" % [rows.size(), _schema.PROPS.size()])
	var authored: Array = []
	var unresolved: Array = []
	var wide: Array = []
	var stale: Array = []
	for row in rows:
		var prop := str(row.get("prop_name", ""))
		authored.append(prop)
		var seat := str(row.get("seat_npc_id", ""))
		if seat != "" and (_ds == null or _ds.get_npc(seat) == null):
			unresolved.append("%s -> %s" % [prop, seat])
		var distance := float(row.get("distance_m", 0.0))
		if distance <= 0.0 or distance > FRAME_BUDGET_M:
			wide.append("%s %.1f m" % [prop, distance])
		if distance >= 100.0:
			stale.append("%s %.1f m" % [prop, distance])
	_assert(_schema.PROPS.all(func(p): return authored.has(p)),
		"every authored prop has a row (%s)" % str(authored))
	_assert(unresolved.is_empty(),
		"every seat a row names resolves to an NPCData (unresolved: %s)" % str(unresolved))
	_assert(not authored.has(_schema.HARBOR_PROP),
		"HarborDock is NOT a frame row (it rides its own anchor law)")
	_assert(wide.is_empty(),
		"every authored distance is a plaza distance (<= %.0f m; offenders %s)" % [FRAME_BUDGET_M, str(wide)])
	_assert(stale.is_empty(),
		"no structure is left on the stale 260-400 m ring (offenders %s)" % str(stale))
	_assert(not _frame.get_script_constant_map().has("HALL_REACH"),
		"the builder keeps no second copy of the ring (no HALL_REACH constant)")

	# --- 2. REFUSAL --------------------------------------------------------
	if _schema.current() != null:
		_schema.uninstall()
	_assert(_schema.current() == null,
		"control -- the record can be uninstalled (the refusal path is reachable)")
	var bare := _build(_radius)
	var bare_report: Dictionary = bare.get_meta("village_frames", {})
	var bare_built: Array = bare_report.get("built", [])
	var bare_refused: Array = bare_report.get("refused", [])
	_assert(bare_built.is_empty(),
		"no record: nothing is built from a remembered ring (built %s)" % str(bare_built))
	_assert(not bare_refused.is_empty() and str(bare_refused[0]).contains(_schema.DATA_ID),
		"no record: the refusal NAMES the record (%s)" % str(bare_refused))
	_assert(bare.get_node_or_null("VillageHall") == null,
		"no record: no VillageHall is invented")
	_assert(bare.get_node_or_null("HarborDock") != null,
		"no record: the harbor still builds (its own anchor law)")
	_assert(_schema.install(_record), "the shipped record installs")

	# --- 3. BUILD ----------------------------------------------------------
	var village := _build(_radius)
	var report: Dictionary = village.get_meta("village_frames", {})
	var built: Array = report.get("built", [])
	_assert(built.size() == _schema.PROPS.size(),
		"the frame builds all %d plaza structures (built %s, refused %s)" % [
			_schema.PROPS.size(), str(built), str(report.get("refused", []))])
	for prop in _schema.PROPS:
		var node: Node3D = village.get_node_or_null(prop)
		_assert(node != null, "%s exists" % prop)
		if node == null:
			continue
		var row: Dictionary = _record.row_for(prop)
		var authored_m := float(row.get("distance_m", 0.0))
		var arc := _arc_m(node.position, _spawn, _radius)
		_assert(absf(arc - authored_m) <= ARC_TOL_M,
			"%s stands the authored %.1f m from the plaza (%.2f m)" % [prop, authored_m, arc])
		var want_r := _radius + TILE_LIFT_M
		_assert(absf(node.position.length() - want_r) <= 0.01,
			"%s rides the walk-law lift (r %.2f ~ %.2f)" % [prop, node.position.length(), want_r])

	# --- 4. SEATS ----------------------------------------------------------
	_content = _ds.get_world_content("main") if _ds != null else null
	_assert(_content != null, "the world content record resolves (seats are read from data)")
	if _content != null:
		var seats := {}
		for seat_row in _content.town_npc_plan():
			if str(seat_row.get("frame", "")) == "spawn":
				seats[str(seat_row.get("npc_id", ""))] = _seat_dir(seat_row)
		for row in _record.rows:
			var seat_id := str(row.get("seat_npc_id", ""))
			if seat_id == "":
				continue
			var prop := str(row.get("prop_name", ""))
			var node: Node3D = village.get_node_or_null(prop)
			var seat: Vector3 = seats.get(seat_id, Vector3.ZERO)
			if node == null or seat.length_squared() < 0.000001:
				_assert(false, "%s -> %s cannot be measured" % [prop, seat_id])
				continue
			var gap := _arc_m(node.position, seat, _radius)
			_assert(gap <= SEAT_BUDGET_M,
				"%s stands within %.0f m of %s (%.1f m)" % [prop, SEAT_BUDGET_M, seat_id, gap])

	# --- 5. HARBOR ---------------------------------------------------------
	var harbor: Node3D = village.get_node_or_null("HarborDock")
	_assert(harbor != null, "HarborDock exists")
	if harbor != null:
		var want := float(TerrainGenRef.SPAWN_APRON_OUTER_ANG) * _radius
		var got := _arc_m(harbor.position, _spawn, _radius)
		_assert(absf(got - want) <= ARC_TOL_M,
			"HarborDock rides the apron's outer ring (%.1f m ~ %.1f m)" % [got, want])

	# --- 6. SCALE ----------------------------------------------------------
	var bench := _build(BENCH_RADIUS_M)
	for prop in _schema.PROPS:
		var bench_node: Node3D = bench.get_node_or_null(prop)
		var row: Dictionary = _record.row_for(prop)
		var authored_m := float(row.get("distance_m", 0.0))
		if bench_node == null:
			_assert(false, "bench %.0f m: %s was refused (the bench must carry the ring)" % [BENCH_RADIUS_M, prop])
			continue
		var bedge := _arc_m(bench_node.position, _spawn, BENCH_RADIUS_M)
		_assert(absf(bedge - authored_m) <= BENCH_ARC_TOL_M,
			"bench %.0f m: %s is still %.1f m away (%.2f m)" % [BENCH_RADIUS_M, prop, authored_m, bedge])
	var tiny := _build(TINY_RADIUS_M)
	var tiny_report: Dictionary = tiny.get_meta("village_frames", {})
	var tiny_built: Array = tiny_report.get("built", [])
	var tiny_refused: Array = tiny_report.get("refused", [])
	_assert(tiny_built.is_empty(),
		"a %.0f m planet refuses the whole frame instead of piling it (built %s)" % [TINY_RADIUS_M, str(tiny_built)])
	_assert(tiny_refused.size() == _schema.PROPS.size(),
		"one refusal per prop, each named (%s)" % str(tiny_refused))
	var named: Array = []
	for entry in tiny_refused:
		if str(entry).contains("layout budget"):
			named.append(str(entry).split(":")[0])
	_assert(_schema.PROPS.all(func(p): return named.has(p)),
		"every refusal names its prop and the layout budget (%s)" % str(tiny_refused))
	_assert(tiny.get_node_or_null("HarborDock") != null,
		"a refused frame still builds the harbor")

	# --- 7. MALFORMED ------------------------------------------------------
	var broken = _schema.new()
	broken.id = _schema.DATA_ID
	var bad_rows: Array[Dictionary] = []
	for row in _record.rows:
		bad_rows.append((row as Dictionary).duplicate(true))
	bad_rows[0]["distance_m"] = -5.0
	broken.rows = bad_rows
	_assert(not _schema.install(broken),
		"a malformed record is REFUSED whole (no partial install)")
	_assert(_schema.current() != broken,
		"the malformed record never becomes current")
	_assert(_schema.install(_record), "the shipped record reinstalls after the refusal")
