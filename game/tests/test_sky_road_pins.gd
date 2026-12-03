## test_sky_road_pins.gd - receipt: the sky roads reach both maps.
##
## Before this round the one system whose whole point is "fly from here to
## there" had no "here" on any surface: ThermalService sampled ten authored
## updraft columns and three ancient launchers every physics tick, and not
## one of them was drawn. The one projection is core/world/sky_road_pins.gd.
##
##   L1. a placed updraft pins at its position, kind thermal, its own name
##   L2. no id / at (0,0,0) / no position / null: NO pin (never the origin)
##   L3. a cold launcher says "(dormant)" and reports active=false; an
##       awake one does not, and a stand-in without the state reads active
##   L4. the viewer's world decides: "" and "main" are one world, and a
##       2 km-deep vent never draws on the surface chart
##   L5. the SHIPPED catalog: the layer is not empty, no pin sits at the
##       origin, the one unplaced column and the underworld vents are out
##   L6. the disk draws the pin as MARKER_SKY, the S chip hides it, and an
##       empty sync removes only SKY_ ids
##   L7. the full map draws it as MARKER_SKY and the Sky stop hides it
##   L8. both surfaces read the one projection and the HUD polls it to both
##   L9. the THIRD kind (schema Kind.VORTEX, prd-mounts "vortex"): it pins as
##       its own kind, says "Vortex: ..." in its ONE label, still lifts like
##       a thermal, carries sideways inside its own column, and a RITUAL
##       vortex sleeps by the same is_active() law a launcher does
##
## Run: godot --headless --path game --script res://tests/test_sky_road_pins.gd
extends SceneTree

const ThermalUpdraft = preload("res://core/schemas/thermal_updraft.gd")


## A stand-in for one authored updraft: the fields the law reads, nothing
## else. `is_active` is deliberately absent (a plain book entry has no
## state); the real schema owns the ritual answer.
func _thermal(id: String, pos: Vector3, world_id: String = "") -> Dictionary:
	return {
		"id": id,
		"display_name": "Column " + id,
		"kind": 0,
		"world_id": world_id,
		"position": pos,
	}


var _fails: int = 0
var _checks: int = 0
var _pins: GDScript


func _initialize() -> void:
	# Autoload-lag law: services and the child _ready pass live AFTER
	# _initialize, so the body runs deferred.
	_run.call_deferred()


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	_pins = load("res://core/world/sky_road_pins.gd")
	if _pins == null:
		push_error("FAIL: sky_road_pins.gd did not load")
		quit(1)
		return

	# L1: one placed column.
	var thermal := _thermal("thermal_probe", Vector3(12.0, 3.0, -40.0))
	var pin: Dictionary = _pins.pin_for(thermal, "main")
	_check("a placed updraft pins", not pin.is_empty())
	_check("the pin id carries the sky prefix",
		str(pin.get("id", "")).begins_with(_pins.SKY_PREFIX))
	_check("the pin id is the sky prefix plus the updraft id",
		str(pin.get("id", "")) == "SKY_thermal_probe")
	var got: Variant = pin.get("position")
	_check("the pin sits at the authored column center",
		got is Vector3 and (got as Vector3).distance_to(Vector3(12.0, 3.0, -40.0)) < 0.001)
	_check("the pin is a thermal", str(pin.get("kind", "")) == _pins.KIND_THERMAL)
	_check("the pin carries the authored name",
		str(pin.get("label", "")) == "Column thermal_probe")
	_check("an always-on column reads active", bool(pin.get("active", false)))

	# L2: refusals.
	_check("a null updraft refuses", _pins.pin_for(null).is_empty())
	var no_id := thermal.duplicate()
	no_id["id"] = ""
	_check("an empty id refuses", _pins.pin_for(no_id).is_empty())
	var unplaced := _thermal("thermal_unplaced", Vector3.ZERO)
	_check("a column at (0,0,0) is NO pin", _pins.pin_for(unplaced).is_empty())
	var no_pos := thermal.duplicate()
	no_pos.erase("position")
	_check("a column with no position refuses", _pins.pin_for(no_pos).is_empty())
	_check("the layer is a list of pins only",
		_pins.pins([thermal, unplaced, no_id], "main").size() == 1)

	# L3: the ritual state.
	var launcher := ThermalUpdraft.new()
	launcher.id = "launcher_probe"
	launcher.display_name = "The Probe Apparatus"
	launcher.kind = ThermalUpdraft.Kind.LAUNCHER
	launcher.activation = ThermalUpdraft.Activation.RITUAL
	launcher.position = Vector3(30.0, 0.0, 10.0)
	var cold: Dictionary = _pins.pin_for(launcher, "main")
	_check("a cold launcher still has a place", not cold.is_empty())
	_check("a cold launcher reads inactive", not bool(cold.get("active", true)))
	_check("a cold launcher says so in its ONE label",
		str(cold.get("label", "")) == "The Probe Apparatus (dormant)")
	_check("the pin knows it is a launcher",
		str(cold.get("kind", "")) == _pins.KIND_LAUNCHER)
	launcher.awakened = true
	var warm: Dictionary = _pins.pin_for(launcher, "main")
	_check("an awakened launcher reads active", bool(warm.get("active", false)))
	_check("an awakened launcher drops the dormant wording",
		str(warm.get("label", "")) == "The Probe Apparatus")
	_check("a book entry with no state reads active",
		bool(_pins.pin_for(thermal, "main").get("active", false)))

	# L4: one world, two spellings.
	_check("an empty world id is the surface world",
		_pins.normalize_world("") == _pins.SURFACE_WORLD)
	_check("main normalizes to itself",
		_pins.normalize_world("main") == _pins.SURFACE_WORLD)
	_check("a surface column pins for the surface",
		not _pins.pin_for(thermal, "").is_empty())
	_check("a surface column pins for main",
		not _pins.pin_for(thermal, "main").is_empty())
	var vent := _thermal("thermal_vent_probe", Vector3(24.0, 2000.0, -14.0), "underworld")
	_check("a deep vent refuses on the surface chart", _pins.pin_for(vent, "main").is_empty())
	_check("a deep vent pins for the underworld",
		not _pins.pin_for(vent, "underworld").is_empty())
	_check("the two worlds do not mix",
		_pins.pins([thermal, vent], "main").size() == 1)

	# L5: the shipped catalog, the defect this round refuses.
	var thermal_service: Node = root.get_node_or_null("ThermalService")
	_check("ThermalService is up for the probe", thermal_service != null)
	var book: Array = []
	if thermal_service != null and thermal_service.has_method("get_updrafts"):
		book = thermal_service.call("get_updrafts")
	_check("the shipped book has updrafts (%d)" % book.size(), book.size() >= 8)
	var surface_pins: Array = _pins.pins(book, "main")
	_check("the surface layer is NOT empty (%d pins)" % surface_pins.size(),
		surface_pins.size() >= 5)
	var origin_pin := false
	var empty_label := false
	var ids: Array = []
	for p in surface_pins:
		var v: Variant = p.get("position")
		if v is Vector3 and (v as Vector3).length_squared() < 0.000001:
			origin_pin = true
		if str(p.get("label", "")) == "":
			empty_label = true
		ids.append(str(p.get("id", "")))
	_check("no shipped pin sits at the world origin", not origin_pin)
	_check("every shipped pin is named", not empty_label)
	_check("the unplaced coliseum column is out",
		not ids.has("SKY_thermal_coliseum_bowl"))
	_check("the deep-root vents are out of the surface layer",
		not ids.has("SKY_thermal_underworld_vent_east")
		and not ids.has("SKY_thermal_underworld_vent_flow"))
	_check("the Haven Spire apparatus is in it", ids.has("SKY_launcher_haven_spire"))
	var deep_pins: Array = _pins.pins(book, "underworld")
	_check("the underworld has a sky road of its own (%d)" % deep_pins.size(),
		deep_pins.size() >= 2)

	# L9: the third kind -- the swirl. It is ONE schema with an extra axis,
	# not a second lift law: a vortex climbs like a thermal and carries you
	# sideways while it does.
	var vortex := ThermalUpdraft.new()
	vortex.id = "vortex_probe"
	vortex.display_name = "The Probe Gyre"
	vortex.kind = ThermalUpdraft.Kind.VORTEX
	vortex.zone_id = "zone_probe"
	vortex.position = Vector3(70.0, 0.0, -20.0)
	vortex.radius = 10.0
	vortex.column_height = 100.0
	vortex.strength = 0.6
	vortex.spin_speed = 8.0
	var vpin: Dictionary = _pins.pin_for(vortex, "main")
	_check("a vortex has a place on the sky layer", not vpin.is_empty())
	_check("the vortex pin is its OWN kind (%s)" % str(vpin.get("kind", "")),
		str(vpin.get("kind", "")) == _pins.KIND_VORTEX)
	_check("the vortex label says which road it is (%s)" % str(vpin.get("label", "")),
		str(vpin.get("label", "")) == "Vortex: The Probe Gyre")
	_check("one vortex is one pin (no duplicate)", _pins.pins([vortex], "main").size() == 1)
	var vpos: Variant = vpin.get("position")
	_check("the vortex pin sits at the authored column center",
		vpos is Vector3 and (vpos as Vector3).distance_to(Vector3(70.0, 0.0, -20.0)) < 0.001)
	_check("a vortex still lifts like a thermal",
		vortex.sample_vertical_speed(Vector3(70.0, 12.0, -20.0), 3.0) > 0.0)
	var swirl: Dictionary = vortex.sample_horizontal_speed(Vector3(74.0, 4.0, -20.0))
	_check("a vortex carries sideways inside its column (%s m/s)" % str(swirl.get("speed", 0.0)),
		float(swirl.get("speed", 0.0)) > 0.0)
	var sdir_v: Variant = swirl.get("direction")
	var sdir: Vector3 = sdir_v if sdir_v is Vector3 else Vector3.ZERO
	_check("the carry is a unit vector", absf(sdir.length() - 1.0) < 0.001)
	_check("the carry is horizontal", absf(sdir.y) < 0.001)
	_check("the carry is tangential, not inward or outward",
		absf(sdir.dot(Vector3(1.0, 0.0, 0.0))) < 0.001)
	_check("the carry decays as you climb",
		float(vortex.sample_horizontal_speed(Vector3(74.0, 80.0, -20.0)).get("speed", 0.0))
		< float(swirl.get("speed", 0.0)))
	_check("outside the column is no carry",
		float(vortex.sample_horizontal_speed(Vector3(700.0, 4.0, -20.0)).get("speed", 0.0)) == 0.0)
	_check("a straight thermal has no swirl",
		float(ThermalUpdraft.new().sample_horizontal_speed(Vector3(1.0, 1.0, 1.0)).get("speed", 0.0)) == 0.0)
	_check("the eye of the vortex has no tangential direction to carry you",
		float(vortex.sample_horizontal_speed(Vector3(70.0, 4.0, -20.0)).get("speed", 0.0)) == 0.0)
	# One ritual law for the whole sky, not one per kind.
	vortex.activation = ThermalUpdraft.Activation.RITUAL
	vortex.awakened = false
	var cold_vortex: Dictionary = _pins.pin_for(vortex, "main")
	_check("a sleeping vortex reads inactive", not bool(cold_vortex.get("active", true)))
	_check("a sleeping vortex says so after its kind (%s)" % str(cold_vortex.get("label", "")),
		str(cold_vortex.get("label", "")) == "Vortex: The Probe Gyre (dormant)")
	_check("a sleeping vortex gives neither lift nor carry",
		vortex.sample_vertical_speed(Vector3(70.0, 12.0, -20.0), 3.0) == 0.0
		and float(vortex.sample_horizontal_speed(Vector3(74.0, 4.0, -20.0)).get("speed", 0.0)) == 0.0)
	vortex.awakened = true
	_check("an awakened vortex reads active",
		bool(_pins.pin_for(vortex, "main").get("active", false)))
	# The shipped book ships the third kind, not just the schema.
	var vortex_ids: Array = []
	var vortex_labels_ok := true
	for p in surface_pins:
		if str(p.get("kind", "")) != _pins.KIND_VORTEX:
			continue
		vortex_ids.append(str(p.get("id", "")))
		if not str(p.get("label", "")).begins_with("Vortex: "):
			vortex_labels_ok = false
	_check("the shipped book authorises vortexes (%d)" % vortex_ids.size(),
		vortex_ids.size() >= 2)
	_check("every shipped vortex pin names its kind", vortex_labels_ok)
	_check("The Hearth Whirl is in the surface layer",
		vortex_ids.has("SKY_vortex_haven_whirl"))
	_check("The Valley Gyre is in the surface layer",
		vortex_ids.has("SKY_vortex_valley_gyre"))

	# L6: the disk.
	var mm_script = load("res://ui/components/minimap.gd")
	var mm_sky := int(mm_script.get_script_constant_map().get("MARKER_SKY", -1))
	var npc_type := int(mm_script.get_script_constant_map().get("MARKER_NPC", -2))
	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	mm.add_marker("live_npc", Vector3(5.0, 0.0, 0.0), npc_type, "N")
	mm.set_quest_pins([{"id": "QUEST_probe", "position": Vector3(1.0, 0.0, 0.0), "label": "q"}])
	mm.set_sky_pins(surface_pins)
	var mm_sky_marker: Dictionary = mm._entity_markers.get("SKY_launcher_haven_spire", {})
	_check("the disk draws a sky pin as MARKER_SKY (%d)" % mm_sky,
		not mm_sky_marker.is_empty() and int(mm_sky_marker.get("type", -1)) == mm_sky)
	var chip: Node = mm.get_node_or_null("Panel/MapContainer/LayerToggles/Toggle_sky")
	_check("the disk has an S layer chip", chip != null)
	_check("the layer state reports sky", bool(mm.get_visible_markers().get("sky", false)))
	var disk_marker: Variant = mm_sky_marker.get("marker")
	mm._on_layer_toggled("sky", false)
	_check("the S chip hides the sky pin",
		disk_marker != null and not bool(disk_marker.visible))
	mm._on_layer_toggled("sky", true)
	_check("the S chip shows it again", disk_marker != null and bool(disk_marker.visible))
	mm.set_sky_pins([])
	_check("an empty sky sync removes the sky pin",
		not mm._entity_markers.has("SKY_launcher_haven_spire"))
	_check("...and leaves a quest pin alone", mm._entity_markers.has("QUEST_probe"))
	_check("...and leaves a live entity marker alone", mm._entity_markers.has("live_npc"))

	# L7: the full map.
	var wm_script = load("res://ui/components/world_map.gd")
	var wm_sky := int(wm_script.get_script_constant_map().get("MARKER_SKY", -1))
	var wm = wm_script.new()
	root.add_child(wm)
	await process_frame
	wm.set_sky_pins(surface_pins)
	var wm_sky_marker: Dictionary = wm._entity_markers.get("SKY_launcher_haven_spire", {})
	_check("the full map draws a sky pin as MARKER_SKY (%d)" % wm_sky,
		not wm_sky_marker.is_empty() and int(wm_sky_marker.get("type", -1)) == wm_sky)
	if not wm_sky_marker.is_empty() and wm_sky_marker.get("marker") != null:
		var wm_marker: Panel = wm_sky_marker["marker"]
		wm._apply_marker_visibility(wm_marker, wm_sky, true)
		_check("the sky layer shows the full-map pin", bool(wm_marker.visible))
		wm.toggle_sky()
		wm._apply_marker_visibility(wm_marker, wm_sky, true)
		_check("the Sky stop hides the full-map pin", not bool(wm_marker.visible))
		wm.toggle_sky()
		wm.set_sky_pins([])
		_check("an empty sky sync removes the full-map pin",
			not wm._entity_markers.has("SKY_launcher_haven_spire"))
	var wm_bar: Node = wm.find_child("MapBar", true, false)
	_check("the full map's own bar carries the stop", wm_bar != null)
	if wm_bar is Control:
		# EIGHT stops must still fit the bar's own rect: an HBox that
		# outgrows it widens off-centre instead of wrapping.
		var bar_ctrl := wm_bar as Control
		_check("the eight-stop bar fits its authored width (%.0f px in %.0f)" % [
			bar_ctrl.get_combined_minimum_size().x, bar_ctrl.size.x],
			bar_ctrl.get_combined_minimum_size().x <= bar_ctrl.size.x
			and bar_ctrl.size.x <= 540.0)

	# L8: one projection, three readers.
	var mm_src := FileAccess.get_file_as_string("res://ui/components/minimap.gd")
	var wm_src := FileAccess.get_file_as_string("res://ui/components/world_map.gd")
	var hud_src := FileAccess.get_file_as_string("res://ui/hud/hud_integrator.gd")
	_check("the disk reads the shared sky projection",
		mm_src.contains("SkyRoadPins.pins_for_local_player"))
	_check("the full map reads the shared sky projection",
		wm_src.contains("SkyRoadPins.pins_for_local_player"))
	_check("both surfaces sweep exactly the sky prefix",
		mm_src.contains("SkyRoadPins.SKY_PREFIX") and wm_src.contains("SkyRoadPins.SKY_PREFIX"))
	_check("the HUD polls the sky book once a second",
		hud_src.contains("_refresh_sky_pins()"))
	_check("the HUD pushes sky pins to BOTH surfaces",
		hud_src.count("set_sky_pins") >= 2)

	# L10: the swirl had a sampler and no caller. The glide controller reads
	# the service's one summed carry (a vortex is the only kind that pushes
	# sideways), so a climb across a valley is a road, not a data field.
	var svc_src := FileAccess.get_file_as_string("res://core/services/thermal_service.gd")
	_check("the service sums every active swirl into one speed+direction pair",
		svc_src.contains("func sample_swirl(") and svc_src.contains("out[\"direction\"] = push.normalized()"))

	_finish(mm, wm)


func _finish(mm, wm) -> void:
	for node in [mm, wm]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	print("--- SKY ROAD PINS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
