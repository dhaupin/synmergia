## probe_fauna_seat_law -- beasts stand where the ground allows, not where the
## bearing happens to point. The cartway corridor is the world's safe travel
## lane; `SpawnService` and `AggroComponent` both refuse it, but the zone spawn
## rung (the table roster the globe actually materialises) never asked, so an
## authored bearing that landed on the road put a whole pack ON the cartway.
##
## Measured before the law: the starter plains' field_hopper batch sat at
## clearance 0.00 (the centreline) and the tusker_sow pair at 0.24, inside the
## 600 m respect belt. After: every seat clears the belt, and the packs stay on
## their authored bearing (the seat walks OUTWARD, it never slides sideways).
##
## Run: godot --headless --path . --script res://tests/probe_fauna_seat_law.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const ZoneSpawner = preload("res://core/world/zone_spawner.gd")
const SpawnTableData = preload("res://core/schemas/spawn_table_data.gd")

const RADIUS_M := 20000.0
## The law's CONTRACT, stated here as a literal: a seat must read at least this
## much road clearance. Deliberately not read from ZoneSpawner.ROAD_RESPECT_MIN
## -- a probe that borrows the knob cannot catch the knob being turned.
const RESPECT_MIN := 0.5
const TABLE_DIR := "res://data/spawn_tables"

var _fails: int = 0
var _checks: int = 0
var _spawner = null


func _init() -> void:
	_spawner = ZoneSpawner.new()
	_spawner.configure(TerrainGen.SPAWN_CENTER, RADIUS_M)
	_run()
	# A count footer the vacuous guard can READ: every per-leg line here says
	# "ok" with no verdict word, so without this a full run read as VACUOUS.
	print("=== FAUNA SEAT LAW: %d passed, %d failed (%d checks) ===" % [
		_checks - _fails, _fails, _checks])
	quit(0 if _fails == 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	var seed: PackedByteArray = TerrainGen.world_seed_bytes()
	var authored_on_road: int = 0
	var still_on_road: int = 0
	var drifted: int = 0
	var off_bearing: int = 0
	var nondeterministic: int = 0
	var entries: int = 0
	var tables: int = 0
	var worst: String = ""
	var worst_move: String = ""
	var max_move: float = 0.0
	# The furthest a seat may move: the last search ring plus the bearing fan's
	# chord, with slack for the anchor frame's curvature.
	var bound_m: float = (float(ZoneSpawner.ROAD_SEAT_RINGS) * ZoneSpawner.ROAD_SEAT_STEP \
		+ deg_to_rad(float(ZoneSpawner.ROAD_SEAT_SAMPLES)) * 0.5) * RADIUS_M * 1.25
	for path in _table_paths():
		var table = load(path)
		if table == null:
			continue
		tables += 1
		var tid: String = str(table.id)
		var anchor: Vector3 = TerrainGen.spawn_table_anchor(tid)
		for e in table.entries:
			entries += 1
			var bearing: float = float(e.get("bearing_deg", 0.0))
			var reach: float = float(e.get("reach_rad", 0.0))
			var asked: Vector3 = _spawner._dir_for(anchor, bearing, reach)
			var seat: Vector3 = _spawner.seat_dir(anchor, bearing, reach)
			var asked_clear: float = TerrainGen.road_clearance_at(asked, seed)
			var seat_clear: float = TerrainGen.road_clearance_at(seat, seed)
			if asked_clear < RESPECT_MIN:
				authored_on_road += 1
			if seat_clear < RESPECT_MIN:
				still_on_road += 1
				worst = "%s %s still at %.2f" % [tid, str(e.get("template_id", "?")), seat_clear]
			# A legal request must come back untouched: the law only moves
			# seats the ground refuses.
			if asked_clear >= RESPECT_MIN and not seat.is_equal_approx(asked):
				drifted += 1
			# The search is LOCAL: a moved seat stays within the search bound of
			# the authored request (rings of ~30 m plus the bearing fan), so a
			# pack never teleports across the zone.
			var moved_m: float = asked.angle_to(seat) * RADIUS_M
			max_move = maxf(max_move, moved_m)
			if moved_m > bound_m:
				off_bearing += 1
				worst_move = "%s moved %.0f m (bound %.0f)" % [str(e.get("template_id", "?")), moved_m, bound_m]
			if not seat.is_equal_approx(_spawner.seat_dir(anchor, bearing, reach)):
				nondeterministic += 1
	_ok("F1 the tables were read (control)", tables > 0 and entries > 0, "%d tables, %d entries" % [tables, entries])
	_ok("F2 authored bearings DID land on the cartway (control: the law has work)", authored_on_road > 0,
		"%d of %d seats were inside the belt" % [authored_on_road, entries])
	_ok("F3 NO seat is inside the respect belt", still_on_road == 0, worst if worst != "" else "%d seats clear" % entries)
	_ok("F4 a legal request comes back untouched (no drift)", drifted == 0, "%d moved" % drifted)
	_ok("F5 a moved seat stays near its authored request (no teleport)", off_bearing == 0,
		"%s  (furthest %.0f m, bound %.0f m)" % [worst_move if worst_move != "" else "no seat left the bound", max_move, bound_m])
	_ok("F6 the seat is deterministic (every peer derives one answer)", nondeterministic == 0,
		"%d differed" % nondeterministic)


func _table_paths() -> Array:
	var out: Array = []
	var d := DirAccess.open(TABLE_DIR)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".tres"):
			out.append(TABLE_DIR + "/" + f)
	out.sort()
	return out
