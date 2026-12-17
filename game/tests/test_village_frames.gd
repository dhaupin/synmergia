## test_village_frames -- the plaza frame is DATA, in METRES, and the
## buildings stand next to the people who live in them, ON ground that can
## carry them.
##
## Before round 26 the four plaza structures were angular constants in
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
## Round 27 adds the SEAT LAW: a row whose seat falls below the base shell
## (`surface_lift + walk_h < 0`) is refused by name instead of seated under the
## world, and two rows whose authored footprints overlap are refused by name.
## Every row's measured seat rides the `village_frames` meta whether it built or
## not.
##
## Legs:
##   1 RECORD    the schema and record load; the record validates; one row per
##               prop; every named seat resolves; HarborDock is not a row; no
##               distance is on the stale 260-400 m ring; the builder keeps no
##               second copy of the ring.
##   2 REFUSAL   with no record installed NOTHING is invented: the builder
##               refuses by name (naming the record), builds no hall, and the
##               harbor still builds on its own anchor law.
##   3 BUILD     every structure builds, stands the authored distance from the
##               plaza (within 2 m), rides the walk-law lift, and its report
##               seat agrees with the node it built.
##   4 SEATS     each structure is within 20 m of the NPC seat its row names.
##   5 HARBOR    the dock rides the apron's outer ring (its own anchor law) and
##               no row authored it.
##   6 SCALE     with a FLAT ground the same rows are still their authored
##               metres at a 100 m bench (the old floor is gone because metres
##               need none); a 30 m planet refuses every row by name with its
##               angle; a 0.8 rad row is refused by name at the bench.
##   7 MALFORMED a record with one bad distance (or no footprint) is refused
##               WHOLE, and the shipped record reinstalls after the refusal.
##   8 SEAT LAW  on the REAL terrain provider: at 20 km every row stands on the
##               plaza flat (off-flat 0.00 m) and every seat is at the walk
##               law's own radius. At the 100 m bench the world record authors
##               its own paving (1.10 / 0.66 rad, read from
##               `data/worlds/world_bench.tres` -- never copied here), the frame
##               stands WHOLE on it, and the NATURAL paving at the same radius
##               is the negative control that still refuses the whole frame.
##               (Before round 32 the bench refused: the store's seat fell to
##               walk h -1.37 m under the natural law.)
##   9 FOOTPRINT every accepted pair has positive footprint clearance at 20 km
##               and the closest pair is reported; a synthetic record that puts
##               the store on the hall is refused by name naming both props.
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
const PROVIDER_PATH := "res://scenes/worlds/terrain_provider.gd"

## The frame budget: a plaza structure further than this from the spawn centre
## is a different settlement (the round-25 ring budget for PEOPLE is 60 m).
const FRAME_BUDGET_M := 90.0
## How close a structure must stand to the seat its row names.
const SEAT_BUDGET_M := 20.0
## Great-circle tolerance on the authored metres at the world radius.
const ARC_TOL_M := 2.0
## The bench conversion is exact, so the tolerance is tight.
const BENCH_ARC_TOL_M := 0.5
const BENCH_WORLD_PATH := "res://data/worlds/world_bench.tres"
## A globe this small cannot carry a 29-60 m ring; the builder must refuse.
const TINY_RADIUS_M := 30.0
const TILE_LIFT_M := 0.52
## THE BENCH IS A WORLD RECORD, not a pair of numbers here. Its paving and
## radius are read from `data/worlds/world_bench.tres` (one source); a copy of
## 1.10 / 0.66 in this file could drift from the ground a bench probe walks on.
var _bench_wd = null
var _bench_radius := 0.0
const SEAT_NUMBER_TOL := 0.02

const TerrainGenRef := preload("res://scenes/worlds/terrain_gen.gd")
const ZoneSpawnerRef := preload("res://core/world/zone_spawner.gd")

var _pass := 0
var _fail := 0
var _ds = null
var _schema = null
var _record = null
var _content = null
var _frame = null
var _provider = null
var _radius := 20000.0
var _spawn := Vector3.ZERO


func _initialize() -> void:
	await process_frame
	_ds = root.get_node_or_null("DataService")
	_frame = load(BUILDER_PATH)
	_schema = load(SCHEMA_PATH)
	_record = load(RECORD_PATH)
	_bench_wd = load(BENCH_WORLD_PATH)
	_bench_radius = float(_bench_wd.radius_m) if _bench_wd != null else 0.0
	_provider = load(PROVIDER_PATH).new()
	_radius = ZoneSpawnerRef.world_radius()
	_spawn = (TerrainGenRef.SPAWN_CENTER as Vector3).normalized()
	_run()
	_test_build_line()
	print("")
	print("VillageFrames: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## The boot log's one sentence about the plaza. The builder spoke only through
## push_warning, so a success was silent and a boot log could not answer "is
## the village drawn?" -- the question round 35 had to answer with three
## frames. A built frame names what stands, a refused one names the first
## sentence, and a report with no reason says THAT instead of inventing one.
func _test_build_line() -> void:
	var ok: String = _frame.build_line({"built": ["VillageHall", "Forge"], "refused": [], "seats": [], "closest_pair_m": 2.0})
	_assert(ok == "starter village built 2 structure(s): VillageHall, Forge",
		"a built frame names how many structure(s) stand and which (%s)" % ok)
	var refused: String = _frame.build_line({"built": [], "refused": ["GeneralStore: footprint 6.0 m overlaps VillageHall's 12.0 m", "second row"], "seats": [], "closest_pair_m": -1.0})
	_assert(refused.contains("built NOTHING") and refused.contains("2 row(s) refused") and refused.contains("GeneralStore"),
		"a refused frame says NOTHING, how many rows failed, and the first sentence (%s)" % refused)
	var empty: String = _frame.build_line({})
	_assert(empty.contains("built NOTHING") and empty.contains("no reason"),
		"an empty report names the missing reason instead of inventing one (%s)" % empty)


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


## Build with a chosen ground law. The FLAT walker (0 m) proves the metre
## conversion; the REAL provider proves what a structure actually stands on.
func _build_with(radius: float, walker: Callable) -> Node3D:
	var parent := Node3D.new()
	root.add_child(parent)
	var village: Node3D = _frame.build(parent, radius, TILE_LIFT_M, walker)
	return village


func _build(radius: float) -> Node3D:
	return _build_with(radius, Callable(self, "_walk_zero"))


func _build_real(radius: float) -> Node3D:
	return _build_with(radius, Callable(_provider, "walk_height"))


func _seats_by_prop(report: Dictionary) -> Dictionary:
	var out := {}
	for seat in (report.get("seats", []) as Array):
		if seat is Dictionary:
			out[str(seat.get("prop_name", ""))] = seat
	return out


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
	var no_footprint: Array = []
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
		if float(row.get("footprint_m", 0.0)) <= 0.0:
			no_footprint.append(prop)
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
	_assert(no_footprint.is_empty(),
		"every row authors a footprint half-extent (offenders %s)" % str(no_footprint))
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
	var seats := _seats_by_prop(report)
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
		# The report's seat must describe the node it built, not a second read.
		var seat: Dictionary = seats.get(prop, {})
		_assert(not seat.is_empty() and bool(seat.get("built", false)),
			"%s carries a built seat entry in the report" % prop)
		if not seat.is_empty():
			_assert(absf(node.position.length() - float(seat.get("seat_r", -1.0))) <= 0.01,
				"%s node radius equals its reported seat (%.2f ~ %.2f)" % [
					prop, node.position.length(), float(seat.get("seat_r", -1.0))])

	# --- 4. SEATS ----------------------------------------------------------
	_content = _ds.get_world_content("main") if _ds != null else null
	_assert(_content != null, "the world content record resolves (seats are read from data)")
	if _content != null:
		var seat_dirs := {}
		for seat_row in _content.town_npc_plan():
			if str(seat_row.get("frame", "")) == "spawn":
				seat_dirs[str(seat_row.get("npc_id", ""))] = _seat_dir(seat_row)
		for row in _record.rows:
			var seat_id := str(row.get("seat_npc_id", ""))
			if seat_id == "":
				continue
			var prop := str(row.get("prop_name", ""))
			var node: Node3D = village.get_node_or_null(prop)
			var seat: Vector3 = seat_dirs.get(seat_id, Vector3.ZERO)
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
		var SV = load("res://entities/starter_village.gd")
		var SVG = SV
		var frame: Dictionary = SV.harbor_frame()
		var want := float(frame["reach_rad"]) * _radius
		var got := _arc_m(harbor.position, _spawn, _radius)
		_assert(absf(got - want) <= ARC_TOL_M,
			"HarborDock rides the cove shore reach (%.1f m ~ %.1f m)" % [got, want])
		var east_h: Vector3 = Vector3(0, 1, 0).cross(_spawn).normalized()
		var north_h: Vector3 = _spawn.cross(east_h).normalized()
		var b_rad: float = deg_to_rad(float(frame["bearing_deg"]))
		var tan_h: Vector3 = (east_h * cos(b_rad) + north_h * sin(b_rad)).normalized()
		var reach_h: float = float(frame["reach_rad"])
		var seat_h: Vector3 = (_spawn * cos(reach_h) + tan_h * sin(reach_h)).normalized()
		_assert(harbor.position.normalized().dot(seat_h) > 0.99999,
			"HarborDock sits on the authored cove bearing (dot %.6f)" % harbor.position.normalized().dot(seat_h))
		# THE REAL WATERLINE (cove shelf pass): the landing stands on the dry
		# cove strand (sea + COVE_STRAND_LIFT), and the waterline lies within
		# the pier's own length seaward of the shed.
		var sea_f: float = _provider.sea_level()
		var h_foot: float = _provider.ground_height(seat_h)
		_assert(h_foot > sea_f + 0.4 and h_foot < sea_f + 2.5,
			"HarborDock stands on the dry cove strand (ground %.2f m, sea %.2f m)" % [h_foot, sea_f])
		var water_m: float = TerrainGenRef.cove_waterline_ang(sea_f) * _radius
		_assert(water_m > got + 10.0 and water_m < got + 34.0,
			"the cove waterline lies within the harbor pier length (%.1f m seaward of the shed)" % (water_m - got))
		var h_head: float = _provider.ground_height(TerrainGenRef.cove_bearing_dir(float(frame["bearing_deg"]), float(frame["reach_rad"]) + SVG.harbor_pier_end_z() / _radius))
		_assert(h_head < sea_f - 0.5,
			"the harbor pier head stands over open water (ground %.2f m, sea %.2f m)" % [h_head, sea_f])

	# --- 6. SCALE ----------------------------------------------------------
	var bench := _build(_bench_radius)
	for prop in _schema.PROPS:
		var bench_node: Node3D = bench.get_node_or_null(prop)
		var row: Dictionary = _record.row_for(prop)
		var authored_m := float(row.get("distance_m", 0.0))
		if bench_node == null:
			_assert(false, "bench %.0f m: %s was refused (a flat bench must carry the ring)" % [_bench_radius, prop])
			continue
		var bedge := _arc_m(bench_node.position, _spawn, _bench_radius)
		_assert(absf(bedge - authored_m) <= BENCH_ARC_TOL_M,
			"bench %.0f m: %s is still %.1f m away (%.2f m)" % [_bench_radius, prop, authored_m, bedge])
	var tiny := _build(TINY_RADIUS_M)
	var tiny_report: Dictionary = tiny.get_meta("village_frames", {})
	var tiny_built: Array = tiny_report.get("built", [])
	var tiny_refused: Array = tiny_report.get("refused", [])
	_assert(tiny_built.is_empty(),
		"a %.0f m planet builds NOTHING (all-or-nothing; built %s)" % [TINY_RADIUS_M, str(tiny_built)])
	_assert(tiny_refused.size() == _schema.PROPS.size() + 1,
		"one whole-frame refusal plus one per prop (%d entries)" % tiny_refused.size())
	var tiny_whole := "" if tiny_refused.is_empty() else str(tiny_refused[0])
	_assert(tiny_whole.begins_with("plaza frame refused WHOLE")
			and tiny_whole.contains("layout budget"),
		"the whole-frame refusal opens the report and names the first failure (%s)" % tiny_whole)
	var named: Array = []
	for entry in tiny_refused:
		if str(entry).contains("layout budget"):
			named.append(str(entry).split(":")[0])
	_assert(_schema.PROPS.all(func(p): return named.has(p)),
		"every per-row refusal names its prop and the layout budget (%s)" % str(tiny_refused))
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
	var no_fp = _schema.new()
	no_fp.id = _schema.DATA_ID
	var fp_rows: Array[Dictionary] = []
	for row in _record.rows:
		fp_rows.append((row as Dictionary).duplicate(true))
	fp_rows[1].erase("footprint_m")
	no_fp.rows = fp_rows
	_assert(not _schema.install(no_fp),
		"a record with no footprint is REFUSED whole (a footprint is data)")
	_assert(_schema.install(_record), "the shipped record reinstalls after the refusal")

	# --- 8. SEAT LAW (the REAL terrain provider) ---------------------------
	_assert(_provider != null, "the real terrain provider loads (%s)" % PROVIDER_PATH)
	if _provider == null:
		return
	var plaza_h: float = float(_provider.walk_height(_spawn))
	var real := _build_real(_radius)
	var real_report: Dictionary = real.get_meta("village_frames", {})
	var real_built: Array = real_report.get("built", [])
	var real_seats := _seats_by_prop(real_report)
	_assert(real_built.size() == _schema.PROPS.size(),
		"real ground at %.0f m: every row still builds (built %s, refused %s)" % [
			_radius, str(real_built), str(real_report.get("refused", []))])
	_assert(real_report.get("seats", []).size() == _schema.PROPS.size(),
		"the report carries one measured seat per row (%d)" % int((real_report.get("seats", []) as Array).size()))
	var off_flat_worst := 0.0
	for prop in _schema.PROPS:
		var seat: Dictionary = real_seats.get(prop, {})
		var node: Node3D = real.get_node_or_null(prop)
		if seat.is_empty() or node == null:
			_assert(false, "%s: the real-ground seat cannot be measured" % prop)
			continue
		var walk_h := float(seat.get("walk_h", 0.0))
		var seat_r := float(seat.get("seat_r", 0.0))
		var off_flat := float(seat.get("off_flat_m", 0.0))
		off_flat_worst = maxf(off_flat_worst, absf(off_flat))
		_assert(absf(seat_r - (_radius + TILE_LIFT_M + walk_h)) <= SEAT_NUMBER_TOL,
			"%s: seat r %.2f m is the walk law's own radius (walk h %.2f m)" % [prop, seat_r, walk_h])
		_assert(absf(node.position.length() - seat_r) <= SEAT_NUMBER_TOL,
			"%s: the built node stands at its reported seat (%.2f ~ %.2f)" % [prop, node.position.length(), seat_r])
		_assert(walk_h >= 0.0,
			"%s: walk height %.2f m is at or above the base shell" % [prop, walk_h])
		_assert(absf(off_flat - (walk_h - plaza_h)) <= 0.0001,
			"%s: off-flat %.3f m is walk h minus the plaza's %.3f m" % [prop, off_flat, plaza_h])
	_assert(off_flat_worst <= 0.01,
		"at %.0f m every row stands on the plaza flat (worst off-flat %.3f m)" % [_radius, off_flat_worst])
	# THE BENCH'S OWN PAVING: a 60 m ring is 0.6 rad on a 100 m globe, so the
	# bench world declares a wide plaza flat and the frame must then stand
	# WHOLE on it -- every seat at or above the base shell, every row on the
	# paving. The natural paving at the same radius is the negative control.
	_assert(_bench_wd != null,
		"the bench world record loads (%s) -- its paving is not copied here" % BENCH_WORLD_PATH)
	if _bench_wd == null:
		return
	_assert(absf(float(_bench_wd.radius_m) - 100.0) <= SEAT_NUMBER_TOL,
		"the bench authors its own radius (%.2f m)" % float(_bench_wd.radius_m))
	_assert(absf(float(_bench_wd.plaza_flat_ang) - 1.10) <= 0.0001
			and absf(float(_bench_wd.plaza_flat_full_ang) - 0.66) <= 0.0001,
		"the bench authors its paving once (%.2f rad blend / %.2f rad fully flat)" % [
			float(_bench_wd.plaza_flat_ang), float(_bench_wd.plaza_flat_full_ang)])
	TerrainGenRef.install_plaza_flat(float(_bench_wd.plaza_flat_ang), float(_bench_wd.plaza_flat_full_ang))
	var bench_flat_m := TerrainGenRef.plaza_flat_full_ang() * _bench_radius
	_assert(absf(bench_flat_m - 66.0) <= SEAT_NUMBER_TOL,
		"the bench's authored paving is %.1f m fully flat at %.0f m (%.2f rad)" % [
			bench_flat_m, _bench_radius, TerrainGenRef.plaza_flat_full_ang()])
	var bench_real := _build_real(_bench_radius)
	TerrainGenRef.install_plaza_flat(0.0, 0.0)
	var bench_report: Dictionary = bench_real.get_meta("village_frames", {})
	var bench_built: Array = bench_report.get("built", [])
	var bench_refused: Array = bench_report.get("refused", [])
	var bench_seats := _seats_by_prop(bench_report)
	_assert(bench_built.size() == _schema.PROPS.size(),
		"bench %.0f m with its authored paving: every row builds (built %s, refused %s)" % [
			_bench_radius, str(bench_built), str(bench_refused)])
	var bench_worst_off := 0.0
	var bench_worst_prop := ""
	var bench_below := ""
	var bench_missing := ""
	for prop in _schema.PROPS:
		var seat: Dictionary = bench_seats.get(str(prop), {})
		var node: Node3D = bench_real.get_node_or_null(str(prop))
		if seat.is_empty() or node == null:
			bench_missing = str(prop)
			continue
		var walk_h := float(seat.get("walk_h", 0.0))
		var seat_off := absf(float(seat.get("off_flat_m", 0.0)))
		if seat_off > bench_worst_off:
			bench_worst_off = seat_off
			bench_worst_prop = "%s off %.3f (walk %.3f, plaza %.3f, dist %.2f m, rad %.3f)" % [
				prop, float(seat.get("off_flat_m", 0.0)), walk_h, plaza_h,
				float(seat.get("distance_m", 0.0)), float(seat.get("distance_m", 0.0)) / _bench_radius]
		if walk_h < 0.0:
			bench_below = "%s walk h %.2f m" % [prop, walk_h]
	_assert(bench_missing == "",
		"bench %.0f m: every row has a measured seat and a built node (missing %s)" % [
			_bench_radius, bench_missing])
	_assert(bench_below == "",
		"bench %.0f m: every seat is at or above the base shell (%s)" % [_bench_radius, bench_below])
	_assert(bench_worst_off <= 0.01,
		"bench %.0f m: every row stands on the authored paving (worst off-flat %.3f m: %s)" % [
			_bench_radius, bench_worst_off, bench_worst_prop])
	var bench_natural := _build_real(_bench_radius)
	var natural_report: Dictionary = bench_natural.get_meta("village_frames", {})
	var natural_refused: Array = natural_report.get("refused", [])
	var natural_whole := "" if natural_refused.is_empty() else str(natural_refused[0])
	_assert((natural_report.get("built", []) as Array).is_empty()
			and natural_whole.begins_with("plaza frame refused WHOLE")
			and natural_whole.contains("all-or-nothing"),
		"the natural paving at %.0f m refuses the WHOLE frame, not a half-built plaza (built %s, refused %s)" % [
			_bench_radius, str(natural_report.get("built", [])), str(natural_refused)])
	_assert(natural_whole.contains("plaza flat is 1.60 m wide")
			and natural_whole.contains("widest authored row is 60.0 m"),
		"the refusal carries BOTH numbers (flat 1.60 m / ring 60.0 m): %s" % natural_whole)
	# A single row past the layout budget costs the WHOLE frame now: one missing
	# building is not a plaza either.
	var budget = _schema.new()
	budget.id = _schema.DATA_ID
	var budget_rows: Array[Dictionary] = []
	for row in _record.rows:
		budget_rows.append((row as Dictionary).duplicate(true))
	for row in budget_rows:
		if str(row.get("prop_name", "")) == "GeneralStore":
			row["distance_m"] = 80.0
	budget.rows = budget_rows
	_assert(_schema.install(budget), "a record with one long row still installs (validation is shape, not budget)")
	var over := _build(_bench_radius)
	var over_report: Dictionary = over.get_meta("village_frames", {})
	var over_refused: Array = over_report.get("refused", [])
	_assert((over_report.get("built", []) as Array).is_empty()
			and str(over_refused).contains("GeneralStore")
			and str(over_refused).contains("layout budget")
			and not over_refused.is_empty()
			and str(over_refused[0]).begins_with("plaza frame refused WHOLE"),
		"one past-budget row refuses the whole frame by name (%s)" % str(over_refused))
	_assert(_schema.install(_record), "the shipped record reinstalls after the budget control")

	# --- 9. FOOTPRINT -------------------------------------------------------
	var fp_village := _build_real(_radius)
	var fp_report: Dictionary = fp_village.get_meta("village_frames", {})
	var closest := float(fp_report.get("closest_pair_m", -1.0))
	_assert(closest >= 0.0,
		"the ring reports a non-negative footprint clearance (closest pair %.2f m)" % closest)
	var recomputed := -1.0
	var gap_offenders: Array = []
	for i in _schema.PROPS.size():
		for j in range(i + 1, _schema.PROPS.size()):
			var a: Node3D = fp_village.get_node_or_null(_schema.PROPS[i])
			var b: Node3D = fp_village.get_node_or_null(_schema.PROPS[j])
			if a == null or b == null:
				continue
			var centres := _arc_m(a.position, b.position, _radius)
			var room: float = centres - float(_record.footprint_for(_schema.PROPS[i])) - float(_record.footprint_for(_schema.PROPS[j]))
			if room < 0.0:
				gap_offenders.append("%s/%s %.2f m" % [_schema.PROPS[i], _schema.PROPS[j], room])
			if recomputed < 0.0 or room < recomputed:
				recomputed = room
	_assert(gap_offenders.is_empty(),
		"no two structure footprints overlap (offenders %s)" % str(gap_offenders))
	_assert(absf(recomputed - closest) <= SEAT_NUMBER_TOL,
		"the reported closest pair matches the built nodes (%.2f ~ %.2f m)" % [closest, recomputed])
	# Negative control: put the store on top of the hall.
	var tight = _schema.new()
	tight.id = _schema.DATA_ID
	var tight_rows: Array[Dictionary] = []
	for row in _record.rows:
		tight_rows.append((row as Dictionary).duplicate(true))
	for row in tight_rows:
		if str(row.get("prop_name", "")) == "GeneralStore":
			row["distance_m"] = 33.0
			row["bearing_deg"] = 200.0
	tight.rows = tight_rows
	_assert(_schema.install(tight), "an overlapping record still installs (validation is shape, not layout)")
	var clash := _build_real(_radius)
	var clash_report: Dictionary = clash.get_meta("village_frames", {})
	var clash_refused: Array = clash_report.get("refused", [])
	var clash_text := ""
	for entry in clash_refused:
		if str(entry).begins_with("GeneralStore:"):
			clash_text = str(entry)
	_assert((clash_report.get("built", []) as Array).is_empty()
			and clash.get_node_or_null("GeneralStore") == null
			and clash.get_node_or_null("VillageHall") == null,
		"an overlapping row refuses the WHOLE frame at 20 km, not just the store (%s)" % str(clash_refused))
	_assert(clash_text.contains("footprint") and clash_text.contains("VillageHall"),
		"the overlap refusal names the pair and the shortfall (%s)" % clash_text)
	_assert(_schema.install(_record), "the shipped record reinstalls after the footprint control")
