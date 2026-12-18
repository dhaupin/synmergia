## test_minimap_round12.gd -- static pins ride the body frame, and the disk's
## zone ring + north tick draw in it.
##
## Measured (round 12 preview, Sun Pans after the teleport/rebase): the plaque
## focus line read "Haven Shore 5 m" while the body stood on the Sun Pans
## atoll. The Haven town pin (zone bind point (0,0,5), PLANET frame) was stored
## once and projected raw against the rebased body near the world origin, only
## ~5 m away. The pins are now re-seated about the current planet centre:
##   1  at Haven (planet centre at the origin) the town pin still sits ~5 m
##      from the seat -- the behaviour that was RIGHT is kept;
##   2  after a rebase to the Sun Pans the same pin is re-seated in the body
##      frame (tens of km away), clamps to the disk rim and no longer names
##      the plaque (lat/lon fallback);
##   3  old shell-point gate pins ride the planet centre too (planar vs shell);
##   4  a pure floating-origin shift carries the pins with the centre;
##   5  the zone boundary ring is anchored to the zone's seat in the body
##      frame, uses the zone radius at disk scale, and clips/clamps to the disk;
##   6  the focus line prefers a live quest/entity marker over a static pin
##      within PIN_NEAR_EPS_M of the body (and keeps the pin when no live
##      marker is in range);
##   7  the overlay is wired to the disk and the round-11 bake frame state is
##      untouched.
## Run: godot --headless --path . --script res://tests/test_minimap_round12.gd
extends SceneTree

const PLANET_R := 20000.0


## Stand-in for the local body: the frame reads the minimap makes.
class StubBody extends Node:
	var planet_center: Vector3 = Vector3.ZERO
	var up: Vector3 = Vector3.RIGHT
	var distance: float = PLANET_R
	func planet_up() -> Vector3:
		return up
	func planet_distance() -> float:
		return distance


var _pass: int = 0
var _fail: int = 0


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
	if _pass + _fail == 0:
		printerr("test_minimap_round12: NO CHECKS RAN")
		quit(2)
		return
	print("test_minimap_round12: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	await process_frame
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	var mm_script = load("res://ui/components/minimap.gd")
	var consts: Dictionary = mm_script.get_script_constant_map()
	var k_town: int = int(consts.get("MARKER_TOWN", -1))
	var k_gate: int = int(consts.get("MARKER_GATE", -1))
	var k_quest: int = int(consts.get("MARKER_QUEST", -1))
	var rim_inset: float = float(consts.get("RING_INSET_PX", 4.0))
	var pin_eps: float = float(consts.get("PIN_NEAR_EPS_M", 0.0))
	var pm = root.get_node_or_null("PlayerManager")
	_check(pm != null, "PlayerManager is up")
	if pm == null:
		_finish()
		return

	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	var stub := StubBody.new()
	root.add_child(stub)
	var old_local = pm.get("local_player")
	pm.set("local_player", stub)

	var spawn_up := Vector3(1.0, 0.0, 0.0)
	# The body stands on the walk surface at the Haven seat (the zone's own
	# zone_seat_dir), the same ground the pin's planar law lifts it to, so the
	# two differ by the tangent offset only.
	var seed_b: PackedByteArray = TerrainGen.world_seed_bytes()
	var haven_up := Vector3(1.0, 0.00025, 0.0).normalized()
	var spawn_h: float = TerrainGen.terrain_height(haven_up, seed_b)
	var haven_body: Vector3 = haven_up * (PLANET_R + spawn_h)
	var disk_mid := Vector2(90.0, 90.0)
	var rim: float = 90.0 - rim_inset
	var scale1: float = 180.0 / float(consts.get("DISK_METERS", 512.0))

	# --- 1. Haven, planet centre at the origin: the pin sits ~5 m away -----
	stub.planet_center = Vector3.ZERO
	stub.up = haven_up
	stub.distance = PLANET_R + spawn_h
	mm._player_position = haven_body
	mm._view_basis_ready = false
	mm._pin_frame_valid = false
	mm.call("_add_static_pin", "LANDMARK_town_zone_village_center", Vector3(0.0, 0.0, 5.0),
		"zone_village_center", k_town, "Haven Shore")
	mm.call("_update_marker_positions")
	var markers: Dictionary = mm.get("_entity_markers")
	_check(markers.has("LANDMARK_town_zone_village_center"), "1 the static town pin is added to the marker book")
	if not markers.has("LANDMARK_town_zone_village_center"):
		_finish()
		return
	var data: Dictionary = markers["LANDMARK_town_zone_village_center"]
	_check(bool(data.get("static", false)), "1 the pin is flagged static (planet-frame authored)")
	var haven_pin: Vector3 = data.get("position", Vector3.ZERO)
	var haven_d: float = haven_pin.distance_to(mm._player_position)
	_check(absf(haven_d - 5.0) < 2.0,
		"1 at Haven the bind point (0,0,5) still resolves ~5 m from the seat",
		"d=%.2f m" % haven_d)
	mm.call("_update_focus_label")
	_check(mm.focus_text().begins_with("Haven Shore") and mm.focus_text().ends_with(" m"),
		"1 standing at the Haven seat the plaque names the pin", mm.focus_text())

	# --- 2. Rebased Sun Pans frame: the pin must NOT sit 5 m from the body -
	var pans_dir: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var body_pos := Vector3(0.25, -0.15, 0.5)
	var pans_shell: float = PLANET_R + 122.0
	stub.up = pans_dir
	stub.distance = pans_shell
	stub.planet_center = body_pos - pans_dir * pans_shell
	mm._player_position = body_pos
	mm._view_basis_ready = false
	var raw_gap: float = Vector3(0.0, 0.0, 5.0).distance_to(body_pos)
	_check(raw_gap < 6.0,
		"2 the raw authored pin really sits ~5 m from a rebased body near the origin (the bug)",
		"raw_gap=%.2f m" % raw_gap)
	mm.call("_update_marker_positions")
	var pans_pin: Vector3 = data.get("position", Vector3.ZERO)
	var local: Vector2 = mm.call("_local_meters", pans_pin)
	_check(local.length() > 10000.0,
		"2 after the rebase the Haven pin is re-seated in the body frame, many km away",
		"local=%.0f m" % local.length())
	var pin_marker: Control = data.get("marker")
	_check(pin_marker != null and pin_marker.position.distance_to(disk_mid) <= rim + 2.0,
		"2 the far pin clamps to the disk rim",
		"%.1f px" % pin_marker.position.distance_to(disk_mid))
	mm.call("_update_focus_label")
	_check(not mm.focus_text().contains("Haven Shore"),
		"2 the plaque no longer reports the Haven pin 5 m away at the Sun Pans",
		mm.focus_text())
	_check(mm.focus_text().begins_with("lat "),
		"2 with nothing named in range the plaque falls back to lat/lon", mm.focus_text())

	# --- 3. An old shell-point gate pin rides the planet centre -------------
	mm.call("_add_static_pin", "GATE_waypoint_strait_moor", Vector3(-5848.442, 14829.4, 12078.28),
		"zone_sundered_sea", k_gate, "Strait Moor")
	mm.call("_update_marker_positions")
	var gate_data: Dictionary = mm.get("_entity_markers")["GATE_waypoint_strait_moor"]
	var expect_gate: Vector3 = stub.planet_center + Vector3(-5848.442, 14829.4, 12078.28)
	_check((gate_data.get("position", Vector3.ZERO) as Vector3).distance_to(expect_gate) < 0.05,
		"3 a shell-point gate pin rides the planet centre (not the planar seat law)",
		"got=%s" % str(gate_data.get("position", Vector3.ZERO)))

	# --- 4. A pure floating-origin shift carries the pins with the centre ---
	var before: Vector3 = data.get("position", Vector3.ZERO)
	stub.planet_center += Vector3(500.0, 0.0, 0.0)
	mm.call("_update_marker_positions")
	var after: Vector3 = data.get("position", Vector3.ZERO)
	_check((after - before).distance_to(Vector3(500.0, 0.0, 0.0)) < 0.05,
		"4 a pure centre move re-seats the static pin with the planet",
		"delta=%s" % str(after - before))

	# --- 5. Zone boundary ring: seat-anchored, body-frame, clipped ----------
	stub.planet_center = Vector3.ZERO
	stub.up = haven_up
	stub.distance = PLANET_R + spawn_h
	mm._player_position = haven_body
	mm._view_basis_ready = false
	mm._zoom_level = 1.0
	mm.set_zone_id("zone_village_center")
	_check(str(mm._zone_id) == "zone_village_center" and absf(float(mm._zone_radius_m) - 150.0) < 0.01,
		"5 set_zone_id loads the current zone's ring radius (Haven 150 m)",
		"radius=%.2f" % float(mm._zone_radius_m))
	var ring: Dictionary = mm.call("_zone_ring_for_current")
	var want_r: float = 150.0 * scale1
	_check(bool(ring.get("visible", false)),
		"5 standing at the Haven seat the zone ring is visible")
	_check(absf(float(ring.get("radius", 0.0)) - want_r) < 0.01,
		"5 ring radius is the zone radius at the disk scale (%.2f px)" % want_r,
		"got=%.2f" % float(ring.get("radius", 0.0)))
	_check(not bool(ring.get("clipped", true)) and absf(float(ring.get("clip_radius", 0.0)) - want_r) < 0.001,
		"5 a ring inside the disk is reported unclipped")
	var ring_c: Vector2 = ring.get("center", Vector2.ZERO)
	_check(ring_c.distance_to(disk_mid) < 3.0,
		"5 the ring is centred on the zone's seat in the body frame",
		"offset=%.2f px" % ring_c.distance_to(disk_mid))

	# The ring is anchored to the SEAT, not to the player: 80 m off-seat moves it.
	mm.call("_ensure_view_basis")
	var east_vec: Vector3 = mm._view_east
	mm._player_position = haven_body + east_vec * 80.0
	mm._view_basis_ready = false
	ring = mm.call("_zone_ring_for_current")
	ring_c = ring.get("center", Vector2.ZERO)
	_check(bool(ring.get("visible", false)) and ring_c.distance_to(disk_mid) > 20.0,
		"5 an off-seat body sees the ring shifted with the seat (not stuck at the disk centre)",
		"offset=%.2f px" % ring_c.distance_to(disk_mid))

	# A zone that already contains the disk draws no ring, and its oversized
	# radius clamps to the rim for clipping.
	mm._player_position = haven_body
	mm._view_basis_ready = false
	mm.set_zone_id("zone_starter_plains")
	_check(absf(float(mm._zone_radius_m) - 500.0) < 0.01,
		"5 set_zone_id picks up the 500 m starter plains ring")
	ring = mm.call("_zone_ring_for_current")
	_check(not bool(ring.get("visible", true)),
		"5 a zone that already contains the whole disk draws no boundary ring")
	_check(bool(ring.get("clipped", false)) and absf(float(ring.get("clip_radius", 0.0)) - rim) < 0.001,
		"5 the oversized ring radius is clamped to the disk rim (%.1f px)" % rim,
		"clip=%.2f radius=%.2f" % [float(ring.get("clip_radius", 0.0)), float(ring.get("radius", 0.0))])

	# A ring wholly outside the disk is not drawn either.
	mm.set_zone_id("zone_village_center")
	mm._player_position = haven_body + east_vec * 500.0
	mm._view_basis_ready = false
	ring = mm.call("_zone_ring_for_current")
	_check(not bool(ring.get("visible", true)),
		"5 a ring wholly outside the disk is not visible")

	# --- 6. Focus line prefers live markers over a pin at the feet ---------
	stub.planet_center = Vector3.ZERO
	stub.up = haven_up
	stub.distance = PLANET_R + spawn_h
	mm._player_position = haven_body
	mm._view_basis_ready = false
	mm._zoom_level = 1.0
	mm.call("_update_marker_positions")
	var pin_world: Vector3 = data.get("position", Vector3.ZERO)
	mm._player_position = pin_world
	mm._view_basis_ready = false
	mm.call("_update_marker_positions")
	mm.call("_update_focus_label")
	_check(mm.focus_text().begins_with("Haven Shore"),
		"6 with no live marker the pin underfoot still names the place", mm.focus_text())
	mm.call("_ensure_view_basis")
	var live_pos: Vector3 = mm._player_position + mm._view_east * 40.0
	mm.add_marker("QUEST_probe", live_pos, k_quest, "Quest: Probes")
	mm.call("_update_focus_label")
	_check(mm.focus_text().begins_with("Quest: Probes"),
		"6 a live quest marker wins over a static pin within %.0f m of the body" % pin_eps,
		mm.focus_text())
	mm.remove_marker("QUEST_probe")
	mm.add_marker("QUEST_far_probe", mm._player_position + mm._view_east * 400.0, k_quest, "Quest: Far")
	mm.call("_update_focus_label")
	_check(mm.focus_text().begins_with("Haven Shore"),
		"6 a live marker out of the disk range does not suppress the pin", mm.focus_text())
	mm.remove_marker("QUEST_far_probe")

	# --- 7. Overlay wiring + the round-11 bake frame state still settles ----
	var mcont: Control = mm.get("_marker_container")
	_check(mcont != null and mcont.draw.is_connected(Callable(mm, "_draw_radar_overlay")),
		"7 the disk overlay (north tick + zone ring) is wired to the marker container's draw pass")
	mm._bake_frame_valid = true
	mm._bake_up = spawn_up
	mm._bake_center = Vector3(-20029.52, 0.0, 0.0)
	mm._bake_radius = PLANET_R
	stub.up = spawn_up
	stub.planet_center = Vector3(-20029.52, 0.0, 0.0)
	stub.distance = PLANET_R
	mm._view_basis_ready = false
	_check(not mm._radar_frame_moved(), "7 the bake frame is settled at the same seat")
	stub.planet_center = Vector3(-19000.0, 500.0, 300.0)
	_check(mm._radar_frame_moved(), "7 the bake frame still rebakes on a pure centre move")

	# --- 8. The real landmark sync registers its pins as static planet-frame ---
	stub.planet_center = Vector3.ZERO
	stub.up = spawn_up
	stub.distance = PLANET_R
	mm._player_position = haven_body
	mm._view_basis_ready = false
	mm.call("_sync_static_landmarks", null)
	var static_count := 0
	var static_ok := true
	for mid in mm.get("_entity_markers"):
		var d8: Dictionary = mm.get("_entity_markers")[mid]
		if bool(d8.get("static", false)):
			static_count += 1
			if not d8.has("authored") or not d8.has("zone_id"):
				static_ok = false
	_check(static_count > 0 and static_ok,
		"8 the real landmark sync registers its towns/gates as static pins with authored frame data",
		"%d pins" % static_count)

	pm.set("local_player", old_local)
	stub.queue_free()
	mm.queue_free()
	await process_frame
	_finish()
