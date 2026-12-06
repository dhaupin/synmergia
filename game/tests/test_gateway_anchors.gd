extends SceneTree

## Gateway anchors: a place-binder must name a place.
##
## An ANCHOR is a gateway that is not a walk-through door but a point a
## player belongs to -- the shrine they respawn at, the berth a ferry calls
## at. Four ship today, and three of them always named a real point.
##
## The Capitol pier did not: it authored `source_position = (0,0,0)` and
## `destination_position = (0,0,0)`, which is the floating-origin default, so
## it pointed at the world origin and named nothing -- while its own zone
## authored two non-origin spawn points and plainly knew where bodies stand.
## It also called itself "the Baywalk's ferry berth" with
## `gateway_type = WAYPOINT`, while every other berth in the catalog is SHIP.
##
## Two laws here:
##   1. An anchor's authored position is NOT the origin, on both ends.
##   2. A zone's stand point is derived from its own data when it authored no
##      bind point (the centroid of its non-origin spawn points), and a zone
##      with nothing to derive from refuses BY NAME.
## The first is data honesty; the second is what let the pier be fixed
## without inventing a coordinate.
##
## Run: godot --headless --path . --script res://tests/test_gateway_anchors.gd

const PINS = preload("res://core/world/world_anchor_pins.gd")

const GATEWAY_DIR: String = "data/gateways"
const ZONE_DIR: String = "data/zones"
const PIER: String = "waypoint_capitol_pier"
const PIER_ZONE: String = "zone_nexus_central"
const SHIP: int = 4

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  [OK] ", msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  [FAIL] ", msg)


func _finish() -> void:
	print("--- GATEWAY ANCHORS: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _run() -> void:
	# The catalog is read from the directory, not DataService: this is a
	# --script run, and asking a service during boot reads a null record as
	# "not set" -- a false pass the gateway lane already paid for once.
	var anchors: Array = []
	for rel in _tres_files(GATEWAY_DIR):
		var rec = load("res://" + rel)
		if rec != null and ("is_anchor" in rec) and bool(rec.is_anchor):
			anchors.append(rec)
	var by_id := {}
	for rec in anchors:
		by_id[str(rec.id)] = rec

	if anchors.size() >= 4 and by_id.has(PIER):
		_ok("the catalog carries its anchors (%s)" % str(by_id.keys()))
	else:
		_fail("expected at least 4 anchors including '%s', got %s" % [PIER, str(by_id.keys())])

	# Law 1: an anchor names a place on both ends.
	var at_origin: Array = []
	for rec in anchors:
		var src: Vector3 = rec.source_position
		var dst: Vector3 = rec.destination_position
		if src.length_squared() < 0.000001 or dst.length_squared() < 0.000001:
			at_origin.append("%s src=%s dst=%s" % [str(rec.id), str(src), str(dst)])
	_check("no anchor binds the world origin", at_origin.is_empty(), ", ".join(at_origin))

	# Law 2: the pier's point is the derivation, not a number someone typed.
	var pier_zone = load("res://" + ZONE_DIR + "/" + PIER_ZONE + ".tres")
	var derived: Dictionary = PINS.zone_stand_point(pier_zone)
	var derived_pos: Vector3 = derived.get("position", Vector3.ZERO)
	var derived_refusal := str(derived.get("refusal", ""))
	var pier = by_id.get(PIER)
	var pier_src: Vector3 = pier.source_position if pier != null else Vector3.ZERO
	var pier_dst: Vector3 = pier.destination_position if pier != null else Vector3.ZERO
	_check("the Capitol pier stands on its zone's derived stand point",
		pier != null and derived_refusal == "" and derived_pos.is_equal_approx(Vector3(0.0, 0.0, 8.0))
			and pier_src.is_equal_approx(derived_pos) and pier_dst.is_equal_approx(derived_pos),
		"derived=%s refusal='%s' pier src=%s dst=%s" % [
			str(derived_pos), derived_refusal, str(pier_src), str(pier_dst)])

	# A berth's type says what it is: description and type cannot disagree.
	var berth_mismatch: Array = []
	for rec in anchors:
		var desc := str(rec.description).to_lower()
		if desc.contains("ferry"):
			if int(rec.gateway_type) != SHIP:
				berth_mismatch.append("%s (type %d)" % [str(rec.id), int(rec.gateway_type)])
	_check("every authored ferry berth is typed SHIP", berth_mismatch.is_empty(), ", ".join(berth_mismatch))

	# The derivation's other two doors.
	var bound := {
		"id": "zone_bound",
		"bind_point": Vector3(0.0, 1.0, -90.0),
		"spawn_points": [Vector3(5.0, 0.0, 5.0)],
	}
	var bound_pt: Dictionary = PINS.zone_stand_point(bound)
	var bound_pos: Vector3 = bound_pt.get("position", Vector3.ZERO)
	_check("an authored bind point wins over the spawn-point centroid",
		str(bound_pt.get("refusal", "")) == "" and bound_pos.is_equal_approx(Vector3(0.0, 1.0, -90.0)),
		"position=%s" % str(bound_pos))
	var nothing := {
		"id": "zone_nowhere",
		"bind_point": Vector3.ZERO,
		"spawn_points": [Vector3.ZERO],
	}
	var nothing_pt: Dictionary = PINS.zone_stand_point(nothing)
	var nothing_refusal := str(nothing_pt.get("refusal", ""))
	var nothing_pos: Vector3 = nothing_pt.get("position", Vector3.ZERO)
	_check("a zone with nothing to derive from refuses by name",
		nothing_refusal.contains("zone_nowhere") and nothing_pos.is_zero_approx(),
		"refusal='%s'" % nothing_refusal)
	var cancel := {
		"id": "zone_symmetric",
		"bind_point": Vector3.ZERO,
		"spawn_points": [Vector3(9.0, 0.0, 0.0), Vector3(-9.0, 0.0, 0.0)],
	}
	var cancel_pt: Dictionary = PINS.zone_stand_point(cancel)
	_check("symmetric spawn points that cancel refuse instead of rounding to the origin",
		str(cancel_pt.get("refusal", "")) != "",
		"refusal='%s'" % str(cancel_pt.get("refusal", "")))

	_finish()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_ok("%s -- %s" % [label, detail])
	else:
		_fail("%s -- %s" % [label, detail])


func _tres_files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open("res://" + dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".tres"):
			out.append(dir_path + "/" + entry)
		entry = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out
