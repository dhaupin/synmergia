## test_minimap_waypoints.gd - receipt: the minimap DISK draws waypoints
## and other players (it used to draw neither).
##
##   W1. a waypoint marker carries the waypoint type and its own colour
##   W2. the W layer chip hides and shows it (one filter law)
##   W3. re-colouring a waypoint rebuilds the glyph (no stale dot)
##   W4. a waypoint beyond the disk clamps to the rim (direction still reads)
##   W5. an unpartied player classifies as MARKER_PLAYER, never "draw nothing"
##   W6. _sync_waypoints is safe on a HUD with no local body
##
## Run: godot --headless --path game --script res://tests/test_minimap_waypoints.gd
extends SceneTree


class FakePlayer:
	var entity_type: int = 0
	var entity_id: String = ""
	var display_name: String = ""


var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	var mm_script = load("res://ui/components/minimap.gd")
	var consts: Dictionary = mm_script.get_script_constant_map()
	var wp_type: int = int(consts.get("MARKER_WAYPOINT", -1))
	var player_type: int = int(consts.get("MARKER_PLAYER", -2))
	_check("the minimap declares a waypoint marker kind", wp_type > 0)
	_check("the minimap declares a plain-player marker kind", player_type > 0)
	_check("a waypoint and a player are distinct kinds", wp_type != player_type)

	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	# The player stands on the surface at (R, 0, 0): up = +X, east = +Z,
	# north = +Y, so a point 1.2 km "east" is (R, 0, 1200).
	mm.set_player_position(Vector3(20000.0, 0.0, 0.0))
	await process_frame

	var wp_color := Color(1.0, 0.2, 0.2)
	mm.add_marker("WAYPOINT_alpha", Vector3(20000.0, 0.0, 1200.0), wp_type, "Alpha", wp_color)
	var markers: Dictionary = mm.get("_entity_markers")
	_check("the waypoint draws a marker", markers.has("WAYPOINT_alpha"))
	if not markers.has("WAYPOINT_alpha"):
		_finish(mm)
		return
	var data: Dictionary = markers["WAYPOINT_alpha"]
	_check("the marker carries the waypoint kind", int(data.get("type", 0)) == wp_type)
	_check("the marker carries the waypoint's own colour",
		(data.get("color", Color.BLACK) as Color).is_equal_approx(wp_color))
	_check("the marker keeps its label", str(data.get("label", "")) == "Alpha")

	# W4: 1200 m is outside the disk (512 m window at zoom 1), so the dot
	# must ride the rim rather than sit off the widget.
	mm.call("_update_marker_positions")
	var marker: Control = data.get("marker")
	var disk := Vector2(180.0, 180.0) * 0.5
	var rim: float = 180.0 * 0.5 - 6.0
	_check("a far waypoint clamps to the rim (%.1f px from center)" % marker.position.distance_to(disk),
		marker.position.distance_to(disk) <= rim + 2.0)

	# W2: the W chip owns the layer, and the one filter applies.
	mm.set("_show_waypoints", false)
	mm.call("_update_visible_markers")
	_check("the W layer chip hides waypoints", not marker.visible)
	mm.set("_show_waypoints", true)
	mm.call("_update_visible_markers")
	_check("the W layer chip shows them again", marker.visible)

	# W3: a re-colour is a NEW glyph, not the old dot with new bookkeeping.
	var first_marker: Control = marker
	mm.add_marker("WAYPOINT_alpha", Vector3(20000.0, 0.0, 1200.0), wp_type, "Alpha", Color(0.3, 0.6, 1.0))
	data = mm.get("_entity_markers")["WAYPOINT_alpha"]
	_check("a re-coloured waypoint rebuilds its glyph",
		data.get("marker") != first_marker and (data.get("color", Color.BLACK) as Color).is_equal_approx(Color(0.3, 0.6, 1.0)))

	# W5: an unpartied player is a MARKER_PLAYER, not 0.
	var ent_script = load("res://core/entities/entity.gd")
	var enum_map: Dictionary = ent_script.get_script_constant_map().get("EntityType", {})
	var player_kind: int = int(enum_map.get("PLAYER", 0))
	var fake := FakePlayer.new()
	fake.entity_type = player_kind
	fake.entity_id = "probe_other_player"
	fake.display_name = "Probe"
	var classified: int = int(mm.call("marker_type_for", fake))
	_check("an unpartied player classifies as a player kind (%d)" % classified,
		classified == player_type)

	# W6: no local body, no service answer -> the sync is a no-op, not a crash.
	mm.call("_sync_waypoints")
	_check("the waypoint sync survives a HUD with no local body",
		mm.get("_entity_markers").has("WAYPOINT_alpha"))

	_finish(mm)


func _finish(mm) -> void:
	if mm != null and is_instance_valid(mm):
		mm.queue_free()
	print("--- MINIMAP WAYPOINTS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
