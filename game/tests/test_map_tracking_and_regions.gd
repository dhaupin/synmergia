## test_map_tracking_and_regions.gd - receipt: the last four dead map feeds.
##
## The audit that closed the previous rounds named four things nothing
## produced. Three of them now have an owner, and this file is the receipt
## for the WIRING (the projections have their own tests):
##
##   T1. TrackedDestination -- one "where am I heading" book: a pin with no
##       place refuses, the origin refuses, arrival has one threshold, and a
##       kind maps to a drawn icon.
##   T2. the compass follows it. The tape used to read WaypointService's
##       active waypoint and only that, so a giver, a sky road or a boss
##       could be seen but never followed.
##   T3. the disk's `*` (POI) chip: authored current anchors + live bosses,
##       as MARKER_POI, hidden by the chip, swept by prefix.
##   T4. the globe's regional overlay: a territory is a type-22 planet-chart
##       pin (always shown), a live boss is a type-4 body behind the E chip.
##   T5. the globe's N and E layers have a producer now (the HUD pushes
##       spawned NPC/enemy bodies through the map's own classifier).
##   T6. a tap on a non-waypoint pin becomes the tracked destination, and
##       activating a waypoint drops it (the most recent choice wins).
##   T7. the two frames: a territory is a PLANET-CHART point, so the compass
##       aims it (bearing + ground arc) instead of subtracting it from the
##       local body position -- which read as ~20 km and hid the arrow.
##   T8. a pin is a VERB in the native tree too: every visible pin carries one
##       focusable proxy whose press is the same track call a tap reaches.
##   T9. two pins on one ground keep one dot each and fan their labels.
##
## Run: godot --headless --path game --script res://tests/test_map_tracking_and_regions.gd
extends SceneTree


## A seat for the a11y press: the proxy acts as the LOCAL player (that is
## who a screen reader is), and a headless probe has no body at the desk.
class FakeSeat extends Node3D:
	var entity_id: String = ""


var _fails: int = 0
var _checks: int = 0
var _tracked: GDScript


func _initialize() -> void:
	# Autoload-lag law: the child _ready pass lives after _initialize.
	_run.call_deferred()


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


func _run() -> void:
	_tracked = load("res://core/world/tracked_destination.gd")
	if _tracked == null:
		push_error("FAIL: tracked_destination.gd did not load")
		quit(1)
		return

	# --- T1: the one target book -------------------------------------------
	var pid := "probe_track"
	_tracked.clear(pid)
	_check("nothing is tracked before the first tap", _tracked.get_tracked(pid).is_empty())
	_check("a pin with no place is not trackable",
		not _tracked.track(pid, {"id": "QUEST_x"}))
	_check("a pin at the origin is not trackable (no arrow at the planet's core)",
		not _tracked.track(pid, {"id": "QUEST_x", "position": Vector3.ZERO}))
	_check("a pin with no id is not trackable",
		not _tracked.track(pid, {"position": Vector3(5.0, 0.0, 0.0)}))
	_check("no player, no tracking",
		not _tracked.track("", {"id": "QUEST_x", "position": Vector3(5.0, 0.0, 0.0)}))
	var tracked_ok: bool = _tracked.track(pid, {
		"id": "QUEST_offer_npc_elder",
		"label": "Quest: Village Elder",
		"kind": "offer",
		"position": Vector3(40.0, 0.0, 30.0),
	})
	_check("a placed pin is trackable", tracked_ok)
	var book: Dictionary = _tracked.get_tracked(pid)
	_check("the book keeps the pin id, label and kind",
		str(book.get("id", "")) == "QUEST_offer_npc_elder"
			and str(book.get("label", "")) == "Quest: Village Elder"
			and str(book.get("kind", "")) == "offer")
	var tracked_pos: Variant = _tracked.position_for(pid)
	_check("the tracked place is a world point",
		tracked_pos is Vector3 and (tracked_pos as Vector3).distance_to(Vector3(40.0, 0.0, 30.0)) < 0.01)
	_check("is_tracked answers for THIS pin only",
		_tracked.is_tracked(pid, "QUEST_offer_npc_elder") and not _tracked.is_tracked(pid, "QUEST_other"))
	_check("a giver's door draws the quest glyph, an unknown kind the default",
		_tracked.icon_for("offer") == 6 and _tracked.icon_for("nonsense") == _tracked.DEFAULT_ICON)
	_check("arrival is one threshold: 12 m is in, 12.1 m is out",
		_tracked.reached(pid, Vector3(52.0, 0.0, 30.0)) and not _tracked.reached(pid, Vector3(52.1, 0.0, 30.0)))
	var copy: Dictionary = _tracked.get_tracked(pid)
	copy["id"] = "mutated"
	_check("the getter hands back a copy, not the book",
		_tracked.is_tracked(pid, "QUEST_offer_npc_elder"))
	_tracked.clear(pid)
	_check("clear drops it", _tracked.get_tracked(pid).is_empty()
		and _tracked.position_for(pid) == null)

	# --- T2: the compass follows the book ----------------------------------
	var compass_script: GDScript = load("res://ui/components/compass.gd")
	var compass = compass_script.new()
	root.add_child(compass)
	await process_frame
	_tracked.track(pid, {"id": "SKY_probe", "label": "Vortex: Probe", "kind": "sky",
		"position": Vector3(0.0, 0.0, 80.0)})
	var target: Dictionary = compass.call("_target_for", pid)
	_check("the tape follows a tracked pin, not only a waypoint",
		target.has("position") and (target["position"] as Vector3).distance_to(Vector3(0.0, 0.0, 80.0)) < 0.01)
	_check("...with that kind's drawn icon", int(target.get("icon", -1)) == _tracked.icon_for("sky"))
	_tracked.clear(pid)
	_check("with no tracked pin and no waypoint the tape has no target",
		(compass.call("_target_for", pid) as Dictionary).is_empty())
	var compass_src := _source("res://ui/components/compass.gd")
	_check("activating a waypoint drops a tracked pin (most recent choice wins)",
		compass_src.contains("TrackedDestination.clear(player_id)"))
	compass.queue_free()

	# --- T3: the disk's `*` chip finally has a producer --------------------
	var current_pins: GDScript = load("res://core/world/current_pins.gd")
	var region_pins: GDScript = load("res://core/world/region_pins.gd")
	var mm_script: GDScript = load("res://ui/components/minimap.gd")
	var mm_consts: Dictionary = mm_script.get_script_constant_map()
	var poi_type: int = int(mm_consts.get("MARKER_POI", -1))
	var mm = mm_script.new()
	root.add_child(mm)
	await process_frame
	mm.set_player_position(Vector3(20000.0, 0.0, 0.0))
	var current_key: String = str(current_pins.CURRENT_PREFIX) + "ocean_probe"
	var boss_key: String = str(region_pins.REGION_PREFIX) + "boss_probe"
	var poi_sample := [
		{"id": current_key, "position": Vector3(20000.0, 0.0, 100.0), "label": "The Probe Shelf",
			"kind": "current"},
		{"id": boss_key, "position": Vector3(20000.0, 0.0, 140.0), "label": "The Forest Devourer",
			"kind": "boss"},
	]
	mm.call("set_poi_pins", poi_sample)
	var mm_markers: Dictionary = mm.get("_entity_markers")
	_check("the disk draws a current as MARKER_POI (%d)" % poi_type,
		mm_markers.has(current_key) and int(mm_markers[current_key].get("type", 0)) == poi_type)
	_check("...and a live world boss on the same layer", mm_markers.has(boss_key))
	mm.set("_show_pois", false)
	mm.call("_update_visible_markers")
	_check("the `*` chip hides both",
		not bool((mm_markers[current_key].get("marker") as Control).visible)
			and not bool((mm_markers[boss_key].get("marker") as Control).visible))
	mm.set("_show_pois", true)
	mm.call("_update_visible_markers")
	_check("and shows them again", bool((mm_markers[current_key].get("marker") as Control).visible))
	mm.add_marker("WAYPOINT_keep", Vector3(20000.0, 0.0, 120.0),
		int(mm_consts.get("MARKER_WAYPOINT", 0)), "Keep")
	mm.call("set_poi_pins", [])
	_check("an empty sync removes exactly the POI set, not the disk's other pins",
		not mm.get("_entity_markers").has(current_key)
			and not mm.get("_entity_markers").has(boss_key)
			and mm.get("_entity_markers").has("WAYPOINT_keep"))

	# --- T4: the globe's regional overlay ----------------------------------
	var wm_script: GDScript = load("res://ui/components/world_map.gd")
	var wm_consts: Dictionary = wm_script.get_script_constant_map()
	var territory_type: int = int(wm_consts.get("MARKER_TERRITORY", -1))
	_check("the map has a territory kind of its own (%d)" % territory_type, territory_type > 21)
	var wm = wm_script.new()
	root.add_child(wm)
	await process_frame
	var territory_key: String = str(region_pins.REGION_PREFIX) + "territory_terr_probe"
	var globe_boss_key: String = str(region_pins.REGION_PREFIX) + "boss_globe_probe"
	wm.call("set_region_pins", [
		{"id": territory_key, "position": Vector3(0.0, 0.0, 1.0), "label": "Starter Plains",
			"kind": "territory", "contested": false},
		{"id": globe_boss_key, "position": Vector3(30.0, 0.0, 30.0), "label": "The Forest Devourer",
			"kind": "boss"},
	])
	var wm_markers: Dictionary = wm.get("_entity_markers")
	_check("a territory rides its own type",
		wm_markers.has(territory_key) and int(wm_markers[territory_key].get("type", 0)) == territory_type)
	_check("a live boss is a hostile body on the globe",
		wm_markers.has(globe_boss_key) and int(wm_markers[globe_boss_key].get("type", 0)) == 4)
	var terr_marker: Variant = wm_markers.get(territory_key, {}).get("marker")
	var boss_marker: Variant = wm_markers.get(globe_boss_key, {}).get("marker")
	if terr_marker != null and boss_marker != null:
		wm.set("_show_enemies", false)
		wm.call("_apply_marker_visibility", boss_marker, 4, true)
		wm.call("_apply_marker_visibility", terr_marker, territory_type, true)
		_check("the E chip hides the boss but never a territory",
			not bool(boss_marker.visible) and bool(terr_marker.visible))
		wm.set("_show_enemies", true)
	wm.call("set_region_pins", [])
	_check("an empty sync sweeps the REGION_ set", not wm.get("_entity_markers").has(territory_key)
		and not wm.get("_entity_markers").has(globe_boss_key))

	# --- T5: the globe's N/E layers have a producer -----------------------
	var hud_src := _source("res://ui/hud/hud_integrator.gd")
	_check("the HUD pushes a spawned body to the full map as well as the disk",
		hud_src.contains("_world_map.add_marker(entity.entity_id, entity.global_position, map_type, label)"))
	_check("...using the map's OWN classifier", hud_src.contains("marker_type_for\", entity"))
	_check("the disk's POI layer is fed from the two local books",
		hud_src.contains("CurrentPins.pins_for_local_player()")
			and hud_src.contains("RegionPins.boss_pins()"))
	_check("the globe's regional layer is fed from the region book",
		hud_src.contains("set_region_pins\", RegionPins.pins_for_local_player()"))
	_check("the 1 Hz slot drives the new feeds and arrival",
		hud_src.contains("_refresh_poi_pins()") and hud_src.contains("_refresh_region_pins()")
			and hud_src.contains("_check_tracked_arrival()"))

	# --- T6: a tap on any pin becomes the target ---------------------------
	var wm_src := _source("res://ui/components/world_map.gd")
	_check("a tapped non-waypoint pin goes through the target book",
		wm_src.contains("_track_hit(hit)"))
	_check("tapping the tracked pin again stops following it",
		wm_src.contains("TrackedDestination.is_tracked(pid, pin_id)"))
	_check("a tracked pin drops the beacon (one arrow, one pillar of light)",
		wm_src.contains("deactivate_waypoint\", pid"))
	_check("the map routes each marker kind to its drawn icon kind",
		wm_src.contains("_track_kind_for(") and wm_src.contains("return \"territory\""))
	# --- T7: a planet-chart pin is AIMED, never subtracted ------------------
	# RegionPins places a territory at `dir * Spherical.PLANET_RADIUS_METERS`.
	# The compass used to subtract that from the body's LOCAL position, so a
	# tapped territory sat ~20 km away in the wrong frame and fell outside
	# MAX_WAYPOINT_DISTANCE: the arrow vanished with no explanation.
	var radius: float = Spherical.PLANET_RADIUS_METERS
	_check("a territory is the one planet-frame kind",
		_tracked.is_globe_kind("territory")
			and not _tracked.is_globe_kind("quest")
			and not _tracked.is_globe_kind("boss")
			and not _tracked.is_globe_kind("sky")
			and not _tracked.is_globe_kind("waypoint"))
	var pole_pin := Vector3(0.0, 0.0, radius)
	_check("the arc to a pole is a quarter of the great circle",
		absf(_tracked.globe_arc_meters(pole_pin, Vector3(1.0, 0.0, 0.0)) - radius * PI * 0.5) < 0.5)
	var near_pin: Vector3 = Vector3(cos(0.001), sin(0.001), 0.0) * radius
	_check("a pin 20 m up the globe reads 20 m, not a planet radius",
		absf(_tracked.globe_arc_meters(near_pin, Vector3(1.0, 0.0, 0.0)) - 20.0) < 0.5)
	_check("an unplaced end has no arc",
		_tracked.globe_arc_meters(Vector3.ZERO, Vector3(1.0, 0.0, 0.0)) == INF)
	var arrive_pin: Vector3 = Vector3(cos(0.0004), sin(0.0004), 0.0) * radius
	_tracked.clear(pid)
	_tracked.track(pid, {"id": str(region_pins.REGION_PREFIX) + "territory_probe",
		"label": "Starter Plains", "kind": "territory", "position": arrive_pin})
	_check("standing on a territory is arrival (the arc, not the local subtraction)",
		_tracked.reached_globe(pid, Vector3(1.0, 0.0, 0.0)))
	_check("...and the far side of the planet is not",
		not _tracked.reached_globe(pid, Vector3(-1.0, 0.0, 0.0)))
	_check("the local threshold never claims a planet-frame pin",
		not _tracked.reached(pid, Vector3.ZERO))
	_tracked.clear(pid)
	_check("the compass asks the frame question and measures the arc",
		compass_src.contains("TrackedDestination.is_globe_kind(")
			and compass_src.contains("TrackedDestination.globe_arc_meters("))
	_check("the far bound is a local-pin rule (a territory stays aimable)",
		compass_src.contains("if not globe_kind and distance > MAX_WAYPOINT_DISTANCE"))
	_check("the HUD's arrival check asks the same frame question",
		hud_src.contains("TrackedDestination.reached_globe(")
			and hud_src.contains("body.call(\"planet_up\")"))

	# --- T8: a pin is a VERB in the a11y tree, not only ink -----------------
	# A marker is a Panel: a screen reader heard its label and could not
	# activate it. One focusable proxy per visible pin carries the same
	# _track_hit the pointer reaches.
	wm.set("_minimap_mode", false)
	# _ready boots the map minimized (hidden); a screen reader only walks what
	# is on screen, so the probe shows it the way opening it would.
	wm.show()
	wm.call("_refresh_views")
	var a11y_pin := str(region_pins.REGION_PREFIX) + "territory_terr_a11y_probe"
	# A pin on the VISIBLE cap (the globe starts facing +X), on the planet
	# shell: a far-hemisphere pin is correctly hidden, and a hidden pin is
	# correctly not announced.
	var a11y_place: Vector3 = Vector3(0.9, 0.1, 0.0).normalized() * Spherical.PLANET_RADIUS_METERS
	wm.call("set_region_pins", [
		{"id": a11y_pin, "position": a11y_place, "label": "Probe Reach",
			"kind": "territory", "contested": false},
	])
	var proxies: Dictionary = wm.get("_pin_proxies")
	var proxy: Variant = proxies.get(a11y_pin)
	_check("a visible pin gets one focusable proxy", proxy != null and proxy is BaseButton)
	# The proxy acts as the local player, exactly like a tap does. A probe has
	# no body in the seat, so it sits one down for the press.
	var pm := root.get_node_or_null(NodePath("PlayerManager"))
	var prior_seat: Variant = pm.get("local_player") if pm != null else null
	var seat := FakeSeat.new()
	seat.entity_id = "probe_a11y_seat"
	if pm != null:
		pm.call("set_local_player", seat)
	var a11y_pid := str(_tracked.local_player_id())
	_check("the probe seat resolves as the local player", a11y_pid == "probe_a11y_seat")
	if proxy is BaseButton:
		var btn := proxy as BaseButton
		_check("its name is the VERB, not the id (%s)" % btn.accessibility_name,
			btn.accessibility_name == "Follow Probe Reach")
		_check("it joins the keyboard traversal", btn.focus_mode == Control.FOCUS_ALL)
		_check("it is drawn nowhere (the marker is the ink)", btn.modulate.a == 0.0)
		btn.pressed.emit()
		_check("pressing it tracks the pin through the tap's own book",
			_tracked.is_tracked(a11y_pid, a11y_pin))
		wm.call("_position_entity_markers")
		_check("the tracked pin's proxy now offers the stop verb (%s)" % btn.accessibility_name,
			btn.accessibility_name == "Stop following Probe Reach")
		btn.pressed.emit()
		_check("pressing it again stops following (one toggle, one law)",
			not _tracked.is_tracked(a11y_pid, a11y_pin))
		wm.call("_position_entity_markers")
		_check("its name returns to the follow verb",
			btn.accessibility_name == "Follow Probe Reach")
		var a11y = root.get_node_or_null(NodePath("A11yService"))
		if a11y != null and a11y.has_method("snapshot"):
			var walked := false
			for row_v in a11y.call("snapshot"):
				if row_v is Dictionary and str((row_v as Dictionary).get("action", "")) == "Follow Probe Reach":
					walked = true
			_check("the native walk carries the pin's verb", walked)
		else:
			print("  SKIP A11yService is not up in this probe: the walk leg")
	if pm != null:
		pm.call("set_local_player", prior_seat if prior_seat is Node else null)
	if seat.is_inside_tree():
		seat.queue_free()
	wm.call("set_region_pins", [])
	_check("a swept pin takes its proxy with it (%d left)" % (wm.get("_pin_proxies") as Dictionary).size(),
		(wm.get("_pin_proxies") as Dictionary).is_empty())
	_check("the player dot never grows a proxy",
		not (wm.get("_pin_proxies") as Dictionary).has("Player"))
	var hud_pin_src := _source("res://ui/hud/hud_integrator.gd")
	_check("the tap has a voice now (pin_tracked has a consumer)",
		hud_pin_src.contains("pin_tracked.is_connected(_on_pin_tracked)")
			and hud_pin_src.contains("Following %s - tap it again to stop"))

	# --- T9: two places on one ground fan their LABELS, not their dots ------
	# The capital strand carries two territories. Nudging a DOT would be a
	# second, fake projection; fanning the labels keeps both places readable
	# and every point exactly where the law put it.
	var ground: Vector3 = Vector3(0.9, 0.1, 0.0).normalized() * Spherical.PLANET_RADIUS_METERS
	wm.call("set_region_pins", [
		{"id": "REGION_territory_terr_a", "position": ground, "label": "Starter Plains",
			"kind": "territory", "contested": false},
		{"id": "REGION_territory_terr_b", "position": ground, "label": "Nexus Central",
			"kind": "territory", "contested": false},
	])
	var marker_a: Panel = wm.get("_entity_markers")["REGION_territory_terr_a"]["marker"]
	var marker_b: Panel = wm.get("_entity_markers")["REGION_territory_terr_b"]["marker"]
	var lbl_a: Label = marker_a.get_node("MarkerLabel")
	var lbl_b: Label = marker_b.get_node("MarkerLabel")
	_check("two pins on one ground keep the SAME dot (the law's point, never a nudge)",
		marker_a.position.distance_to(marker_b.position) < 0.01)
	_check("...and their labels fan so both read (%.0f px apart)" % absf(lbl_a.position.y - lbl_b.position.y),
		absf(lbl_a.position.y - lbl_b.position.y) >= 12.0)
	wm.call("set_region_pins", [])
	var lone_pin := str(region_pins.REGION_PREFIX) + "territory_terr_lone"
	wm.call("set_region_pins", [{"id": lone_pin, "position": ground, "label": "Lone Reach",
		"kind": "territory", "contested": false}])
	var lone_marker: Panel = wm.get("_entity_markers")[lone_pin]["marker"]
	var lone_lbl: Label = lone_marker.get_node("MarkerLabel")
	_check("a lone pin keeps the authored label offset", lone_lbl.position.y == -6.0)
	wm.call("set_region_pins", [])

	if wm != null and is_instance_valid(wm):
		wm.queue_free()
	if mm != null and is_instance_valid(mm):
		mm.queue_free()

	print("")
	print("%d checks, %d failed" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
