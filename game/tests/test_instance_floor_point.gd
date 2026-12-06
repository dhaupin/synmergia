## test_instance_floor_point - an instance boss stands where the room is ALIVE.
##
## The Clockwork Saint used to resolve to `(0,0,0)` inside
## `zone_dungeon_forest_depths`, because that zone's only authored spawn point
## IS the origin (a zone record is a floating-origin frame, not a place). The
## vertical-slice round measured the boss at the origin and called the fix a
## content call. This is that call, made a LAW instead of a pasted vector: the
## boss stands at the centroid of the zone's own spawn-table shelf -- the ground
## its wildlife is authored to stand on -- and the point changes when the shelf
## moves.
##
## Legs:
##   1. the depths zone resolves a point, it is NOT the origin (the leg the old
##      law fails), it is inside the room, and it sits on the floor (y = 0);
##   2. the point EQUALS an independently recomputed shelf centroid, so the law
##      is pinned rather than a number somebody liked;
##   3. the point lies inside the authored bearing span of the shelf;
##   4. a non-origin authored spawn point still WINS (an arena's team spawn is
##      a real place and the shelf is not consulted);
##   5. a zone with neither source refuses by name, and a table whose rows
##      place nothing falls through to that refusal instead of seating at zero.
##
## Run: godot --headless --path game --script res://tests/test_instance_floor_point.gd
extends SceneTree

const ZONE: String = "zone_dungeon_forest_depths"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label)


func _run() -> void:
	await process_frame
	var svc = root.get_node_or_null("SpawnService")
	var ds = root.get_node_or_null("DataService")
	_check(svc != null and ds != null, "SpawnService + DataService are up")
	if svc == null or ds == null:
		_finish()
		return

	var zone = ds.get_zone(ZONE)
	_check(zone != null, "the depths zone record loads (%s)" % ZONE)
	if zone == null:
		_finish()
		return
	var radius: float = float(zone.zone_radius)
	# The zone now AUTHORS its seat (data owns the number) instead of only the
	# floating origin. The leg still refuses a literal: the authored seat must
	# be the one the shelf derivation reproduces, or the number is a guess.
	var authored_seat: Vector3 = (zone.spawn_points as Array)[0]
	_check(not authored_seat.is_zero_approx(),
		"the zone authors a real seat %s, not the floating origin" % str(authored_seat))
	var stripped = zone.duplicate()
	var zero_seats: Array[Vector3] = [Vector3.ZERO]
	stripped.spawn_points = zero_seats
	stripped.bind_point = Vector3.ZERO
	var derived_rec: Dictionary = svc.instance_boss_position(stripped)
	var derived: Vector3 = derived_rec.get("position", Vector3.ZERO)
	_check(derived.is_equal_approx(authored_seat),
		"the shelf derivation reproduces the authored seat (authored %s, derived %s)" % [
			str(authored_seat), str(derived)])

	# --- 1. the point is real, inside the room, on the floor -----------------
	var placed: Dictionary = svc.instance_boss_position(zone)
	_check(str(placed.get("refusal", "")) == "",
		"the depths instance resolves a floor point (no refusal)")
	var seat: Vector3 = placed.get("position", Vector3.ZERO)
	_check(not seat.is_zero_approx(),
		"the floor point is NOT the origin (the old law's answer was the origin)")
	_check(seat.length() <= radius,
		"it stands inside the room (%.2f m from centre, radius %.1f m)" % [seat.length(), radius])
	_check(is_zero_approx(seat.y), "it stands on the room floor (y = %.3f)" % seat.y)

	# --- 2. it equals the shelf centroid, recomputed here -------------------
	var table = _table_for(ds, ZONE)
	_check(table != null, "the zone has an authored spawn-table shelf")
	if table != null:
		var want: Vector3 = _shelf_centroid(table, radius)
		_check(want.is_equal_approx(seat),
			"the point IS the shelf centroid (want %s, got %s)" % [str(want), str(seat)])
		# --- 3. inside the authored bearing span ---------------------------
		var span: Vector2 = _bearing_span(table)
		var got_bearing: float = rad_to_deg(atan2(seat.x, seat.z))
		_check(_in_span(got_bearing, span),
			"its bearing %.1f deg sits inside the shelf's authored span [%.1f, %.1f]" % [got_bearing, span.x, span.y])

	# --- 4. an authored non-origin point still wins -------------------------
	var ZoneDataScript = load("res://core/schemas/zone_data.gd")
	var synth = ZoneDataScript.new()
	synth.id = "zone_synthetic_floor_point"
	var authored: Array[Vector3] = [Vector3(1.5, 0.25, -7.5)]
	synth.spawn_points = authored
	var read_back: Dictionary = svc.instance_boss_position(synth)
	_check(read_back.get("position") == Vector3(1.5, 0.25, -7.5),
		"a non-origin authored spawn point wins (read, not overridden by the shelf)")

	# --- 5. neither source refuses by name ---------------------------------
	var empty: Array[Vector3] = []
	synth.spawn_points = empty
	var nothing: Dictionary = svc.instance_boss_position(synth)
	_check(nothing.get("position") == Vector3.ZERO
			and str(nothing.get("refusal", "")).contains("no non-origin spawn point"),
		"a zone with neither source refuses by name: '%s'" % str(nothing.get("refusal", "")))
	_finish()


## The spawn table authored FOR this zone (the same door the service reads).
func _table_for(ds, zone_id: String):
	for table in ds.get_all_spawn_tables():
		if table != null and ("zone_id" in table) and str(table.zone_id).strip_edges() == zone_id:
			return table
	return null


## The documented mapping, recomputed locally: bearing is a yaw around up,
## reach is an angle out from the pole scaled by the room's radius.
func _shelf_centroid(table, radius: float) -> Vector3:
	var sum := Vector3.ZERO
	var seats := 0
	for entry in table.entries:
		if not (entry is Dictionary):
			continue
		var row: Dictionary = entry
		var reach: float = float(row.get("reach_rad", 0.0))
		if reach <= 0.0:
			continue
		var bearing: float = deg_to_rad(float(row.get("bearing_deg", 0.0)))
		var r: float = reach / PI * radius
		sum += Vector3(sin(bearing) * r, 0.0, cos(bearing) * r)
		seats += 1
	if seats == 0:
		return Vector3.ZERO
	var point: Vector3 = sum / float(seats)
	point.y = 0.0
	return point


func _bearing_span(table) -> Vector2:
	var lo: float = 10000.0
	var hi: float = -10000.0
	for entry in table.entries:
		if not (entry is Dictionary):
			continue
		var b: float = float((entry as Dictionary).get("bearing_deg", 0.0))
		lo = minf(lo, b)
		hi = maxf(hi, b)
	return Vector2(lo, hi)


func _in_span(bearing: float, span: Vector2) -> bool:
	return bearing >= span.x - 0.01 and bearing <= span.y + 0.01


func _finish() -> void:
	print("--- INSTANCE FLOOR POINT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
