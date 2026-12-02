## test_world_map_globe_controls.gd - receipt: the full map is a globe
## you can spin, zoom, recenter and click waypoints onto.
##
##   G1. Opens on the GLOBE view off the shipped chart (instant, no bake).
##   G2. The disk is a globe: opaque center, transparent corners, and the
##       player dot rides the disk.
##   G3. Dragging spins the camera (lat/lon move) and the fold finishes.
##   G4. "Center on me" snaps the camera and the dot back to the body.
##   G5. Zoom clamps at both ends; the detail pass arms past DETAIL_ZOOM.
##   G6. A disk point <-> a sphere direction round-trip (the click law),
##       and the disk center is the player's own surface position.
##   G7. Markers: upsert (no duplicates), far-hemisphere hiding, and a
##       click on a waypoint marker activates it instead of pinging.
##   G8. Flat view restores the equirect chart and refuses off-canvas clicks.
##
## Run: godot --headless --path game --script res://tests/test_world_map_globe_controls.gd
extends SceneTree

## Autoload-lag law: world_map.gd reads the autoload singletons, so it
## is LOADED inside the run (never `const preload`): a parse-time preload
## resolves before autoloads exist and yields a non-instantiable script.
const Chart = preload("res://ui/components/world_chart.gd")

var _fails: int = 0
var _checks: int = 0
var _pinged: Vector3 = Vector3.INF


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _settle(map, frames: int = 900) -> void:
	var waited: int = 0
	while (bool(map.get("_generating")) or bool(map.get("_globe_generating"))) and waited < frames:
		await process_frame
		waited += 1


func _run() -> void:
	var wm_script = load("res://ui/components/world_map.gd")
	var consts: Dictionary = wm_script.get_script_constant_map()
	var zoom_max: float = float(consts.get("ZOOM_MAX", 4.0))
	var zoom_min: float = float(consts.get("ZOOM_MIN", 1.0))
	var map = wm_script.new()
	root.add_child(map)
	map.size = Vector2(800, 600)
	await process_frame
	map.expand_to_fullscreen()
	await _settle(map)

	# --- G1. the globe opens off the shipped chart --------------------
	_check("the map opens on the globe view", bool(map.is_globe_view()))
	_check("the chart loads instantly from the shipped bake (%s)" % str(map.get("_chart_source")),
		str(map.get("_chart_source")) == "baked")
	var chart_image: Image = map.get("_canvas_image")
	_check("the equirect source is the full chart", chart_image != null and chart_image.get_width() == Chart.SIZE)
	var globe_tex: ImageTexture = map.get("_globe_texture")
	_check("the globe disk committed a texture", globe_tex != null)
	_check("the globe texture is square", globe_tex != null \
		and globe_tex.get_width() == globe_tex.get_height())

	# --- G2. it reads as a sphere --------------------------------------
	map.set_player_lat_lon(0.0, 0.0)
	await process_frame
	var img: Image = map.get("_globe_image")
	if img != null:
		var side: int = img.get_height()
		_check("outside the limb is transparent", img.get_pixel(0, 0).a < 0.05)
		_check("the disk center is painted", img.get_pixel(side / 2, side / 2).a > 0.9)
	var player_dot: Panel = map.get("_player_marker")
	var rect: Rect2 = map.call("_drawn_rect")
	var disk_center: Vector2 = rect.position + rect.size * 0.5
	_check("the player dot sits at the disk center while the map follows the body",
		player_dot.visible and player_dot.position.distance_to(disk_center - player_dot.custom_minimum_size * 0.5) < 3.0)

	# --- G3. drag spins ------------------------------------------------
	var lon_before: float = float(map.get("_globe_lon"))
	var tex_before: ImageTexture = map.get("_globe_texture")
	map.call("_spin_by", Vector2(120.0, 0.0))
	await _settle(map)
	_check("dragging east/west moves the camera longitude", absf(float(map.get("_globe_lon")) - lon_before) > 1.0)
	_check("a spin releases the follow lock", not bool(map.get("_follow_player")))
	_check("the spin folds a new disk", map.get("_globe_texture") != tex_before)

	# --- G4. center on me ----------------------------------------------
	map.call("center_on_player")
	await _settle(map)
	var ll: Vector2 = map.call("_player_lat_lon")
	_check("Center on me recenters the camera on the body",
		absf(float(map.get("_globe_lat")) - float(ll.x)) < 0.01 \
		and absf(wrapf(float(map.get("_globe_lon")) - float(ll.y), -180.0, 180.0)) < 0.01)
	_check("Center on me re-arms the follow lock", bool(map.get("_follow_player")))
	_check("Center on me resets the zoom to the hemisphere",
		absf(float(map.get("_globe_zoom")) - 1.0) < 0.001)

	# --- G5. zoom ------------------------------------------------------
	map.call("_zoom_by", 2.0)
	_check("zoom in doubles the globe zoom", absf(float(map.get("_globe_zoom")) - 2.0) < 0.001)
	for i in range(8):
		map.call("_zoom_by", 2.0)
	_check("zoom clamps at ZOOM_MAX (%s)" % str(map.get("_globe_zoom")),
		absf(float(map.get("_globe_zoom")) - zoom_max) < 0.001)
	for i in range(12):
		map.call("_zoom_by", 0.5)
	_check("zoom clamps at ZOOM_MIN (%s)" % str(map.get("_globe_zoom")),
		absf(float(map.get("_globe_zoom")) - zoom_min) < 0.001)
	map.call("center_on_player")
	await _settle(map)

	# --- G6. the click law is the inverse of the draw law --------------
	var probe: Vector2 = disk_center + Vector2(90.0, -60.0)
	var dir: Vector3 = map.call("_globe_screen_to_dir", probe)
	_check("a disk point resolves to a unit sphere direction",
		dir.length() > 0.99 and dir.length() < 1.01)
	var back: Dictionary = map.call("_globe_project", dir * 20000.0)
	_check("the direction projects back to the same pixel",
		bool(back.get("visible", false)) and (back.get("pos", Vector2.ZERO) as Vector2).distance_to(probe) < 3.0)
	var world_center: Vector3 = map.call("_click_world_position", disk_center)
	_check("a center click lands on the player's own surface position",
		world_center.is_finite() and absf(world_center.length() - 20000.0) < 2.0)
	_check("a click outside the disk is refused",
		(map.call("_click_world_position", Vector2(2.0, 2.0)) as Vector3) == Vector3.ZERO)

	# --- G7. markers ---------------------------------------------------
	var here: Vector3 = dir * 20000.0
	map.call("add_marker", "probe_a", here, 10, "Probe A", Color(0.2, 0.8, 1.0))
	var markers: Dictionary = map.get("_entity_markers")
	var first_marker: Panel = markers["probe_a"]["marker"]
	map.call("add_marker", "probe_a", here, 10, "Probe A", Color(0.2, 0.8, 1.0))
	markers = map.get("_entity_markers")
	_check("re-adding a marker upserts it (no duplicate node)",
		markers.size() == 1 and markers["probe_a"]["marker"] == first_marker)
	var far: Vector3 = -dir * 20000.0
	var far_proj: Dictionary = map.call("_globe_project", far)
	_check("a marker on the far hemisphere is hidden", not bool(far_proj.get("visible", true)))

	# A service-waypoint marker: clicking it activates it, never pings.
	markers = map.get("_entity_markers")
	markers["probe_a"]["waypoint_id"] = "wp_probe"
	first_marker.position = Vector2(100, 100)
	map.map_clicked.connect(func(pos: Vector3) -> void: _pinged = pos)
	map.call("_handle_map_click", Vector2(101, 101))
	var hit: Dictionary = map.call("last_waypoint_hit")
	_check("clicking a waypoint marker is booked as that marker",
		str(hit.get("waypoint_id", "")) == "wp_probe")
	_check("a waypoint-marker click does not fire a map ping", _pinged == Vector3.INF)

	# --- G8. flat view -------------------------------------------------
	map.call("_toggle_globe_mode")
	_check("the toggle leaves globe view", not bool(map.is_globe_view()))
	var map_texture: TextureRect = map.get_node("Container/MapView/MapTexture")
	_check("flat view restores the equirect chart", map_texture.texture == map.get("_canvas_texture"))
	_check("an off-canvas flat click is refused",
		(map.call("_click_world_position", Vector2(-40.0, -40.0)) as Vector3) == Vector3.ZERO)
	var flat_hit: Vector3 = map.call("_click_world_position", disk_center)
	_check("a flat center click lands on the surface",
		flat_hit.is_finite() and absf(flat_hit.length() - 20000.0) < 2.0)

	# --- G9. touch and keyboard affordances --------------------------
	_check("touch arrives as mouse events, so tap/drag reach the map",
		Input.is_emulating_mouse_from_touch())
	_check("a touch tap is not a spin (threshold >= 10 px)",
		float(consts.get("DRAG_CLICK_PX", 0.0)) >= 10.0)
	var bar: Node = map.get_node("Container/Controls/MapBar")
	var chips: int = 0
	var focusable: int = 0
	var spoken: int = 0
	for child in bar.get_children():
		if not (child is Button):
			continue
		chips += 1
		if (child as Button).focus_mode == Control.FOCUS_ALL:
			focusable += 1
		if str(child.get("accessibility_name")).length() >= 3:
			spoken += 1
	_check("the map bar has its chips (%d)" % chips, chips >= 5)
	_check("every chip is keyboard focusable (%d/%d)" % [focusable, chips], focusable == chips)
	_check("every chip has a spoken name, not a glyph (%d/%d)" % [spoken, chips], spoken == chips)
	var close_btn: Button = map.get_node("Container/Controls/CloseButton")
	_check("the close stop is keyboard focusable", close_btn.focus_mode == Control.FOCUS_ALL)
	_check("the close stop announces itself", str(close_btn.get("accessibility_name")).length() >= 3)

	map.queue_free()
	print("--- WORLD MAP GLOBE CONTROLS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
