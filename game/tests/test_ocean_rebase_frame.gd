## test_ocean_rebase_frame.gd -- the ocean's radial volumes ride the world frame.
##
## The floating-origin rebase moves the planet centre off the world origin
## (GlobeWorld._maybe_shift_world -> clipmap.set_planet_center). OceanService's
## radial volumes (the moon crater pool, the Sundered sea, the river
## corridors) read their geometry from a default centre that stayed ZERO, so a
## body 981 m from the rebased origin (the cove / capitol) read 206 m deep in
## `ocean_lunar_crater` and the swim law floated it up at 2.4 m/s.
##
##   F1  with the live planet centre pushed, the capitol point claims NO
##       volume and reads DRY;
##   F2  negative control: with the stale origin centre the same point is
##       claimed by the moon crater pool, deeper than 200 m (the measured
##       defect);
##   F3  with the centre pushed the sea still works: 5 m under the sea line
##       reads ~5 m in the Sundered sea, 3 m above reads DRY;
##   F4  wiring: GlobeWorld pushes the centre on boot/rebase and clears it on
##       exit, and the moon + underworld worlds push their own.
## Run: godot --headless --path . --script res://tests/test_ocean_rebase_frame.gd
extends SceneTree

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var os = root.get_node_or_null("OceanService")
	_check("OceanService present", os != null)
	if os == null:
		_finish()
		return
	os.call("ensure_loaded")
	var radius_key := "synmergia/world/planet_radius"
	var saved_r: float = float(ProjectSettings.get_setting(radius_key, 20000.0))
	ProjectSettings.set_setting(radius_key, 20000.0)
	os.call("set_planet_center", Vector3.ZERO)

	# The rebased frame measured at the capitol: spawn at the origin, planet
	# centre at -spawn, the capitol 981 m north of the origin.
	var center := Vector3(-20029.52, 0.0, 0.0)
	var capitol_pos := Vector3(-26.1, 980.95, -34.05)
	os.call("set_planet_center", center)
	var v_sea = os.call("get_volume", "ocean_sundered_sea")
	var v_crater = os.call("get_volume", "ocean_lunar_crater")
	_check("the sea volume resolves", v_sea != null)
	_check("the moon crater volume resolves", v_crater != null)

	# F1: live centre -> the capitol point is not water.
	var claimed = os.call("volume_at", capitol_pos)
	_check("F1 rebased capitol point claims no volume", claimed == null)
	_check("F1 rebased capitol point reads DRY (band 0)", int(os.call("band_at", capitol_pos)) == 0)

	# F2: negative control -- the stale origin centre claims the moon pool.
	os.call("set_planet_center", Vector3.ZERO)
	var bad = os.call("volume_at", capitol_pos)
	var bad_id: String = str(bad.get("id")) if bad != null else ""
	_check("F2 control: stale origin centre claims ocean_lunar_crater",
		bad != null and bad_id == "ocean_lunar_crater")
	var bad_depth: float = float(os.call("sample_depth", capitol_pos, bad)) if bad != null else -1.0
	_check("F2 control: stale centre reads deep water (> 200 m, measured 206)",
		bad_depth > 200.0)
	_check("F2 control: that depth is a swim band (>= 2, not DRY/WADE)",
		int(os.call("band_at", capitol_pos)) >= 2)

	# F3: with the centre pushed the sea still claims its column.
	os.call("set_planet_center", center)
	var sea_r: float = float(os.call("sea_surface_radius"))
	var under: Vector3 = center + Vector3(0.0, 1.0, 0.0) * (sea_r - 5.0)
	var above: Vector3 = center + Vector3(0.0, 1.0, 0.0) * (sea_r + 3.0)
	var under_vol = os.call("volume_at", under)
	_check("F3 5 m under the sea line is claimed by ocean_sundered_sea",
		under_vol != null and str(under_vol.get("id")) == "ocean_sundered_sea")
	var d_under: float = float(os.call("sample_depth", under, v_sea))
	_check("F3 5 m under the sea line reads 5 m of water",
		absf(d_under - 5.0) < 0.01)
	_check("F3 3 m above the sea line claims no volume", os.call("volume_at", above) == null)

	# F4: wiring -- every globe world pushes its planet frame to the ocean.
	var gw: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	_check("F4 GlobeWorld pushes the centre through one helper",
		gw.contains("func _push_planet_center()") and gw.contains("os.set_planet_center(planet_center)"))
	_check("F4 GlobeWorld clears the centre when the world leaves",
		gw.contains("os.set_planet_center(Vector3.ZERO)"))
	var gm: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_moon.gd")
	var gu: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_underworld.gd")
	_check("F4 GlobeMoon pushes its planet centre",
		gm.contains("os.set_planet_center(planet_center)"))
	_check("F4 GlobeUnderworld pushes its planet centre",
		gu.contains("os.set_planet_center(planet_center)"))

	os.call("set_planet_center", Vector3.ZERO)
	ProjectSettings.set_setting(radius_key, saved_r)
	_finish()


func _finish() -> void:
	print("test_ocean_rebase_frame: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
