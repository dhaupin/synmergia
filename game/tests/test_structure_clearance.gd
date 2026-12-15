# test_structure_clearance.gd - round 97: an authored structure keeps its ground.
#
# The gap this gate closes: the scatter law refused blockers inside the
# settlement RESERVE (75 m), and the village prop belt stands 240-320 m out, so
# the reserve could not protect it. A probe of the real dressing measured a
# scatter stone 3.4 m from VillageMoonGate -- inside the space a player stands
# in to use it, and inside the gate's own arch. The clearance is now METRES
# around every authored seat, and the seats are read from the SAME batches the
# prop builder walks (VillageProps.structure_seats), so a moved beat moves its
# clearance.
#
#   A. THE SEATS ARE THE AUTHORED BEATS: one seat per authored prop in the
#      village belt, the Concord pair and the capitol belt.
#   B. EVERY BLOCKER FAMILY IS REFUSED INSIDE 6 m, at every seat.
#   C. THE LAW IS A CLEARANCE, NOT A BLANKET: 8 m out the same family is not
#      refused by this law, and the boundary is the authored 6 m (5.9 in,
#      6.1 out).
#   D. THE COVER STAYS: grass is ground, not a blocker, so the carpet is kept.
#   E. THE OLD LAWS STILL WIN WHERE THEY DID: the settlement reserve still
#      answers "spawn" at spawn, and the belt is measurably outside it (which
#      is why this law had to exist).
#
# Run: godot --headless --path game --script res://tests/test_structure_clearance.gd
extends SceneTree

const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const VillageProps = preload("res://entities/village_props.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS_M: float = 20000.0
const BLOCKERS: Array = ["tree", "rock", "boulder", "stone", "detail"]

var _checks: int = 0
var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	var provider = Provider.new()
	var seats: Array = provider.structure_seats()
	var authored: int = VillageProps.VILLAGE_BATCH.size() \
		+ VillageProps.CONCORD_BATCH.size() + VillageProps.CAPITOL_BATCH.size()

	# --- A. THE SEATS ARE THE AUTHORED BEATS --------------------------------
	_check("A1 one seat per authored prop", seats.size() == authored,
		"%d seats for %d authored beats" % [seats.size(), authored])
	var dupes: int = 0
	for i in range(seats.size()):
		for j in range(i + 1, seats.size()):
			if (seats[i] as Vector3).angle_to(seats[j]) * RADIUS_M < 6.0:
				dupes += 1
	_check("A2 no two seats share a clearance (they cannot cancel each other)", dupes == 0,
		"%d pairs inside 6 m" % dupes)
	var moon: Vector3 = (VillageProps.structure_seats(RADIUS_M)[1] as Vector3)
	var moon_m: float = moon.angle_to(TerrainGen.SPAWN_CENTER) * RADIUS_M
	_check("A3 the moon gate really stands 320 m out, outside the 75 m reserve",
		absf(moon_m - 320.0) < 2.0, "measured %.1f m" % moon_m)

	# --- B. EVERY BLOCKER FAMILY IS REFUSED INSIDE 6 m ----------------------
	# TWO laws can keep a seat's ground, and both are correct: three seats stand
	# inside the settlement RESERVE (the Concord pair at 7 m) and two stand ON
	# the capitol cartway, so `spawn` and `road` answer there BEFORE this law is
	# asked. The gate must name which law owns each seat rather than demand one
	# answer for all nine -- an earlier draft did the latter and red-flagged
	# working ground.
	var refused: int = 0
	var wanted: int = seats.size() * BLOCKERS.size()
	var wrong: Array = []
	var owners: Dictionary = {"structure": 0, "spawn": 0, "road": 0}
	for seat in seats:
		var seat_owner: String = str(provider.scatter_refusal(seat, "stone"))
		owners[seat_owner] = int(owners.get(seat_owner, 0)) + 1
		var near: Vector3 = _offset_from(seat, 3.0)
		for fam in BLOCKERS:
			var why: String = str(provider.scatter_refusal(near, fam))
			if why != "":
				refused += 1
			else:
				wrong.append("%s@3m=none" % fam)
	_check("B1 every blocker family is refused inside the clearance, at every seat",
		refused == wanted, "%d of %d  owners=%s %s" % [refused, wanted, str(owners), str(wrong).left(100)])
	# B2: where the earlier laws do NOT already own the ground, the reason must
	# be THIS clearance -- and there must be at least one such seat, or the leg
	# would pass on a world where the reserve covered everything.
	var owned_by_clearance: int = int(owners.get("structure", 0))
	var clearance_ok: int = 0
	for seat in seats:
		if str(provider.scatter_refusal(seat, "stone")) != "structure":
			continue
		var ok_here: bool = true
		for fam in BLOCKERS:
			if str(provider.scatter_refusal(_offset_from(seat, 5.9), fam)) != "structure":
				ok_here = false
		if ok_here:
			clearance_ok += 1
	_check("B2 the seats the earlier laws do not own answer THIS clearance",
		owned_by_clearance > 0 and clearance_ok == owned_by_clearance,
		"%d of %d seats owned by the clearance (spawn %d, road %d)" % [
			clearance_ok, owned_by_clearance, int(owners.get("spawn", 0)), int(owners.get("road", 0))])

	# --- C. A CLEARANCE, NOT A BLANKET -------------------------------------
	var outside: int = 0
	for seat in seats:
		for fam in BLOCKERS:
			if str(provider.scatter_refusal(_offset_from(seat, 8.0), fam)) != "structure":
				outside += 1
	_check("C1 8 m out this law does not reach (the belt is not off limits)", outside == wanted,
		"%d of %d" % [outside, wanted])
	# The boundary belongs to the seats THIS law owns; a reserve or road seat is
	# refused at every distance by its own law, so grading "6.1 m out" there
	# would measure the wrong thing.
	var inside_edge: int = 0
	var outside_edge: int = 0
	var edge_seats: int = 0
	var named: int = 0
	var nameless: Array = []
	for seat in seats:
		var owner: String = str(provider.scatter_refusal(seat, "stone"))
		if owner in ["structure", "spawn", "road"]:
			named += 1
		else:
			nameless.append(owner)
		if owner == "structure":
			edge_seats += 1
			if str(provider.scatter_refusal(_offset_from(seat, 5.9), "stone")) == "structure":
				inside_edge += 1
			if str(provider.scatter_refusal(_offset_from(seat, 6.1), "stone")) != "structure":
				outside_edge += 1
	_check("C2 the boundary is the authored 6 m (5.9 m in, 6.1 m out)",
		edge_seats > 0 and inside_edge == edge_seats and outside_edge == edge_seats,
		"in %d of %d, out %d of %d (edge seats only)" % [inside_edge, edge_seats, outside_edge, edge_seats])
	# Every seat is owned by ONE named law: the clearance, the reserve or the
	# cartway. A seat with no owner would be bare ground a stone could stand on.
	_check("C2b every seat is owned by one named law",
		named == seats.size(), "%d of %d  unnamed=%s" % [named, seats.size(), str(nameless)])
	_check("C3 BLOCKER_CLEAR_M is 6.0 m and the law reads it",
		is_equal_approx(Provider.STRUCTURE_CLEAR_M, 6.0), "%.1f m" % Provider.STRUCTURE_CLEAR_M)

	# --- D. THE COVER STAYS -------------------------------------------------
	var cover: int = 0
	for seat in seats:
		if str(provider.scatter_refusal(seat, "grass")) != "structure":
			cover += 1
	_check("D1 grass is cover, not a blocker, so a seat keeps its carpet",
		cover == seats.size(), "%d of %d" % [cover, seats.size()])

	# --- E. THE OLD LAWS STILL WIN WHERE THEY DID ---------------------------
	_check("E1 the settlement reserve still refuses a stone at spawn",
		str(provider.scatter_refusal(TerrainGen.SPAWN_CENTER, "stone")) == "spawn",
		"'%s'" % str(provider.scatter_refusal(TerrainGen.SPAWN_CENTER, "stone")))
	_check("E2 the belt is outside the reserve, so the reserve never covered it",
		not provider.in_settlement_reserve(moon) and provider.in_structure_clearance(moon),
		"reserve=%s clearance=%s" % [str(provider.in_settlement_reserve(moon)),
			str(provider.in_structure_clearance(moon))])
	_finish()


## A direction `meters` away from `seat` along the planet's surface.
func _offset_from(seat: Vector3, meters: float) -> Vector3:
	var axis: Vector3 = (seat as Vector3).cross(Vector3.UP)
	if axis.length() < 0.001:
		axis = (seat as Vector3).cross(Vector3.RIGHT)
	return (seat as Vector3).rotated(axis.normalized(), meters / RADIUS_M)


func _finish() -> void:
	print("%d passed, %d failed" % [_checks - _fails, _fails])
	quit(1 if _fails > 0 else 0)
