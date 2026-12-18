## test_zone_rebase_frame.gd -- zones stay right after a floating-origin rebase.
##
## Measured (round 11 preview at the capitol): `GlobeWorld._maybe_shift_world()`
## moves `world_root.position` / `planet_center` to the rebased spot while the
## hero stands near the world origin. Zone containment and the seat fallback
## read `pos.normalized()` / `pos.length()` (the ORIGIN frame) and
## `pos.distance_to(zone_seat)` against a bind point (a tangent-plane metre
## pair), so after a rebase every globe body read as outside every zone and the
## gap fallback adopted the wrong zone by a ~981 m Euclidean seat distance.
## The capitol banner read "Entered: The Sun Pans" and the minimap named the
## wrong zone.
##
## The law pinned here:
##   R1  `ZoneData.contains_surface(pos, radius, centre)` judges the ARC from
##       the planet centre, so a rebased body is inside its own zone and
##       outside a distant one (the origin-frame read says NO -- negative);
##   R2  `ZoneManager._zone_holds` asks the body's OWN planet frame;
##   R3  the seamless transition adopts the zone that actually holds the
##       rebased body (not the Sun Pans);
##   R4  in a gap the seat fallback measures GROUND ARC to the zone seat dirs,
##       so the capitol gap lands on Nexus Central, not the Euclidean nearest
##       bind point.
##   S1  the Sun Pans zone's seat is the atoll itself (`TerrainGen.sun_pans_dir`):
##       a body on the atoll is in The Sun Pans, the spawn plaza is not in its
##       disc, and the seamless pass re-homes an atoll body from Haven.
## Run: godot --headless --path . --script res://tests/test_zone_rebase_frame.gd
extends SceneTree

const PLANET_R := 20000.0

## A world frame node: declares `planet_center` the way GlobeWorld does.
class WorldFrame extends Node3D:
	var planet_center: Vector3 = Vector3.ZERO


var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _finish() -> void:
	for b in _bodies:
		if is_instance_valid(b):
			b.queue_free()
	if _pass + _fail == 0:
		printerr("test_zone_rebase_frame: NO CHECKS RAN")
		quit(2)
		return
	if _fail == 0:
		print("=== zone rebase frame: %d checks passed ===" % _pass)
		quit(0)
	else:
		printerr("=== zone rebase frame: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _run() -> void:
	await process_frame
	var zm = root.get_node_or_null("ZoneManager")
	var ds = root.get_node_or_null("DataService")
	_check(zm != null and ds != null, "ZoneManager + DataService are up")
	if zm == null or ds == null:
		_finish()
		return
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	var nexus = load("res://data/zones/zone_nexus_central.tres")
	var pans = load("res://data/zones/zone_sun_pans.tres")
	var haven = load("res://data/zones/zone_village_center.tres")
	_check(nexus != null and pans != null and haven != null, "zone records load")
	if nexus == null or pans == null or haven == null:
		_finish()
		return
	for z in [nexus, pans, haven]:
		zm.register_zone(z)

	# The rebased frame measured in the preview: world_root / planet_center at
	# -20029.52 on X; the body stands near the origin.
	var rebase_center := Vector3(-20029.52, 0.0, 0.0)
	var frame := WorldFrame.new()
	frame.name = "RebaseWorldFrame"
	frame.planet_center = rebase_center
	root.add_child(frame)
	var cap_dir: Vector3 = TerrainGen.capitol_plaza_dir().normalized()
	var cap_pos: Vector3 = rebase_center + cap_dir * (PLANET_R + 26.5)

	# --- R1: the centre-aware arc law ---------------------------------------
	_check(nexus.contains_surface(cap_pos, PLANET_R, rebase_center),
		"R1 the rebased capitol body is inside Nexus Central",
		"arc=%.1f m vs radius %.0f m" % [(cap_pos - rebase_center).normalized().angle_to(nexus.zone_seat_dir.normalized()) * PLANET_R, float(nexus.zone_radius)])
	_check(not nexus.contains_surface(cap_pos, PLANET_R),
		"R1 negative: the origin-frame read refuses the rebased body (the defect)")
	_check(not pans.contains_surface(cap_pos, PLANET_R, rebase_center),
		"R1 the rebased capitol body is not in the Sun Pans")
	_check(not haven.contains_surface(cap_pos, PLANET_R, rebase_center),
		"R1 the rebased capitol body is not in Haven")

	# --- R2/R3: the manager asks the body's own frame -----------------------
	var EntityScript = load("res://core/entities/entity.gd")
	var body = EntityScript.new()
	body.entity_id = "rebase_hero"
	body.display_name = "rebase_hero"
	body.level = 60
	frame.add_child(body)
	body.global_position = cap_pos
	_bodies.append(body)
	await process_frame
	_check(zm._zone_holds(nexus, cap_pos, body),
		"R2 _zone_holds reads the body's rebased planet frame (Nexus Central)")
	_check(not zm._zone_holds(pans, cap_pos, body),
		"R2 _zone_holds refuses the distant Sun Pans for the rebased body")
	# A bare fixture at the SAME world coordinates, under no planet frame, is
	# NOT a globe body: its |pos| (~981 m) is nowhere near the 20 km shell, so
	# the planar law judges it and Nexus Central does not hold it.
	var flat := Node3D.new()
	root.add_child(flat)
	flat.global_position = cap_pos
	_bodies.append(flat)
	_check(not zm._zone_holds(nexus, flat.global_position, flat),
		"R2 a bare fixture at the same coordinates is not judged as a globe body")

	# --- R3: the seamless pass re-homes the rebased body --------------------
	zm._seamless_enabled = true
	# Start it wrongly tracked as the Sun Pans (what the buggy boot did).
	zm.entity_enter_zone(body, pans)
	var next_zone = zm.check_seamless_transition(body)
	_check(next_zone != null and str(next_zone.id) == "zone_nexus_central",
		"R3 the seamless pass adopts Nexus Central for the rebased capitol body",
		"got=%s" % ("none" if next_zone == null else str(next_zone.id)))

	# --- R4: the gap fallback measures ground ARC, not a stale Euclidean ----
	# Stand the body 400 m of arc from the capitol seat: past Nexus Central's
	# 250 m disc, so no region holds it. Its zone starts as the Sun Pans.
	var gap_dir: Vector3 = cap_dir.rotated(Vector3(0, 1, 0).cross(cap_dir).normalized(), 400.0 / PLANET_R).normalized()
	var gap_pos: Vector3 = rebase_center + gap_dir * (PLANET_R + 26.5)
	body.global_position = gap_pos
	await process_frame
	_check(not zm._zone_holds(nexus, gap_pos, body) and not zm._zone_holds(pans, gap_pos, body),
		"R4 the gap point is inside no zone region")
	zm.entity_exit_zone(body)
	zm.entity_enter_zone(body, pans)
	var gap_next = zm.check_seamless_transition(body)
	_check(gap_next != null and str(gap_next.id) == "zone_nexus_central",
		"R4 the gap fallback adopts the nearest ARC seat (Nexus Central, 400 m) over the Sun Pans",
		"got=%s report=%s" % ["none" if gap_next == null else str(gap_next.id), str(zm.seam_gap_report(body.entity_id))])
	# And the seat distance the fallback measured is the ground arc (~400 m),
	# not the ~981 m the old Euclidean bind-point distance read at the capitol.
	var arc_d: float = zm._seat_distance(nexus, gap_pos, rebase_center, PLANET_R)
	_check(absf(arc_d - 400.0) <= 2.0,
		"R4 the seat distance is the ground arc (~400 m, was ~981 m Euclidean)",
		"measured=%.1f m" % arc_d)
	var old_euclid: float = gap_pos.distance_to(zm.zone_seat(nexus))
	_check(absf(old_euclid - 400.0) > 100.0,
		"R4 negative: the old Euclidean bind-point distance is nowhere near the real seat",
		"euclid=%.1f m" % old_euclid)

	# --- S1: the Sun Pans seat is the atoll, not a plaza tangent offset ----
	var pans_dir: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var pans_seat: Vector3 = pans.zone_seat_dir.normalized()
	_check(pans_seat.angle_to(pans_dir) * PLANET_R <= 1.0,
		"S1 zone_sun_pans states the terrain law's atoll direction as its seat",
		"gap=%.2f m" % (pans_seat.angle_to(pans_dir) * PLANET_R))
	var atoll_pos: Vector3 = rebase_center + pans_dir * (PLANET_R + 120.0)
	_check(pans.contains_surface(atoll_pos, PLANET_R, rebase_center),
		"S1 a body on the atoll is inside The Sun Pans")
	var plaza_pos: Vector3 = rebase_center + TerrainGen.SPAWN_CENTER.normalized() * (PLANET_R + 9.0)
	_check(not pans.contains_surface(plaza_pos, PLANET_R, rebase_center),
		"S1 the spawn plaza is NOT inside The Sun Pans disc (the old seat put it there)")
	var atoll_dir: Vector3 = pans_dir.rotated(Vector3(0, 1, 0).cross(pans_dir).normalized(), 600.0 / PLANET_R).normalized()
	var atoll_gap_pos: Vector3 = rebase_center + atoll_dir * (PLANET_R + 80.0)
	body.global_position = atoll_gap_pos
	await process_frame
	zm.entity_exit_zone(body)
	zm.entity_enter_zone(body, haven)
	var atoll_next = zm.check_seamless_transition(body)
	_check(atoll_next != null and str(atoll_next.id) == "zone_sun_pans",
		"S1 the seamless pass re-homes an atoll body from Haven to The Sun Pans",
		"got=%s" % ("none" if atoll_next == null else str(atoll_next.id)))

	_finish()
