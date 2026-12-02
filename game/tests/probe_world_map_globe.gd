## Probe: the WorldMap GLOBE view (round-3 map rework).
##   godot --headless --path game --script res://tests/probe_world_map_globe.gd
##
##   G1. Opening the map lands on the GLOBE view and paints off the
##       shipped chart (no runtime bake, so an open is instant).
##   G2. The view is a globe disk: square texture, opaque center,
##       transparent corners.
##   G3. Dragging spins the camera; the fold finishes; the player dot
##       leaves the disk center once the map stops following the body.
##   G4. Center on me snaps the camera (and the dot) back to the body.
##   G5. Zoom clamps at both ends.
##   G6. The click law inverts the draw law (disk point <-> direction).
##   G7. Flat view restores the equirect chart.
extends SceneTree

## Autoload-lag law: world_map.gd reads autoload singletons, so it is
## loaded inside the run -- a parse-time const preload would compile
## without autoloads and hand back a non-instantiable script.

var _fails: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: " + label)
	else:
		_fails += 1
		printerr("FAIL: " + label)


func _init() -> void:
	call_deferred("_run")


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

	_check(bool(map.is_globe_view()), "the map opens on the globe view (G1)")
	_check(str(map.get("_chart_source")) == "baked",
		"the chart comes from the shipped bake, not a runtime one (G1)")
	_check(not bool(map.get("_generating")), "no chart generation on a normal open (G1)")
	var tex: ImageTexture = map.get("_globe_texture")
	_check(tex != null, "the globe committed a texture (G2)")
	_check(tex != null and tex.get_width() == tex.get_height(), "the globe texture is square (disk)")
	var img: Image = map.get("_globe_image")
	if img != null:
		var side: int = img.get_height()
		_check(img.get_pixel(0, 0).a < 0.05, "the corner outside the disk is transparent (G2)")
		_check(img.get_pixel(side - 1, side - 1).a < 0.05, "the opposite corner is transparent (G2)")
		_check(img.get_pixel(side / 2, side / 2).a > 0.9, "the disk center is painted (G2)")

	map.set_player_lat_lon(12.0, 34.0)
	await process_frame
	var dot: Panel = map.get("_player_marker")
	var rect: Rect2 = map.call("_drawn_rect")
	var center: Vector2 = rect.position + rect.size * 0.5
	_check(dot.visible and dot.position.distance_to(center - dot.custom_minimum_size * 0.5) < 3.0,
		"the player dot rides the disk center while following the body (G3)")

	map.call("_spin_by", Vector2(140.0, 40.0))
	await _settle(map)
	_check(absf(float(map.get("_globe_lat")) - 12.0) > 0.5 or absf(float(map.get("_globe_lon")) - 34.0) > 0.5,
		"a drag spins the camera (G3)")
	_check(not bool(map.get("_follow_player")), "spinning releases the follow lock (G3)")
	_check(dot.position.distance_to(center - dot.custom_minimum_size * 0.5) > 3.0,
		"the player dot leaves the center once the camera is spun away (G3)")

	map.call("center_on_player")
	await _settle(map)
	_check(absf(float(map.get("_globe_lat")) - 12.0) < 0.01 and absf(float(map.get("_globe_lon")) - 34.0) < 0.01,
		"Center on me recenters on the body (G4)")
	_check(bool(map.get("_follow_player")), "Center on me re-arms the follow lock (G4)")

	for i in range(10):
		map.call("_zoom_by", 2.0)
	_check(absf(float(map.get("_globe_zoom")) - zoom_max) < 0.001, "zoom clamps at ZOOM_MAX (G5)")
	for i in range(12):
		map.call("_zoom_by", 0.5)
	_check(absf(float(map.get("_globe_zoom")) - zoom_min) < 0.001, "zoom clamps at ZOOM_MIN (G5)")

	var probe_px: Vector2 = center + Vector2(70.0, 90.0)
	var dir: Vector3 = map.call("_globe_screen_to_dir", probe_px)
	var back: Dictionary = map.call("_globe_project", dir * 20000.0)
	_check(bool(back.get("visible", false))
		and (back.get("pos", Vector2.ZERO) as Vector2).distance_to(probe_px) < 3.0,
		"the click law inverts the draw law (G6)")

	map.call("_toggle_globe_mode")
	_check(not bool(map.is_globe_view()), "the toggle leaves globe view (G7)")
	var map_texture: TextureRect = map.get_node("Container/MapView/MapTexture")
	_check(map_texture.texture == map.get("_canvas_texture"),
		"flat mode restores the equirect chart (G7)")

	print("WORLD MAP GLOBE probe: %d failure(s)" % _fails)
	quit(1 if _fails > 0 else 0)
