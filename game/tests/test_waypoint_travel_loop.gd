## test_waypoint_travel_loop.gd - receipt: the waypoint loop a player can run.
##
## THERE IS NO FAST TRAVEL IN THIS TREE. `GatewayData` declares a WAYPOINT
## kind ("player-unlocked fast travel") and nothing consumes it; no service
## moves a body to a waypoint. So "travel" here is TRACKING: mark a seat, see
## it in the list, point the compass and the world beacon at it, arrive once.
## The gate names that plainly instead of pretending a teleport exists.
##
##   W1. a waypoint can be created, sanitised, and stored once
##   W2. activating it is one event and it becomes the target
##   W3. one arrival is ONE event (the service used to emit every frame)
##   W4. deactivating clears the target
##   W5. the world beacon shows, belongs to that waypoint, hides
##   W6. a list row states its three actions in words (they were blank)
##   W7. a refresh leaves no duplicate rows
##   W8. the panel fits 1280x720, 800x450, 640x360 and a letterboxed window
##   W9. Escape closes the panel
##   W10. the toast law is the typed NotifKind, not a legacy enum
##
## Run: godot --headless --path game --script res://tests/test_waypoint_travel_loop.gd
extends SceneTree

const PLAYER_ID: String = "wp_gate_player"

var _fails: int = 0
var _checks: int = 0
var _ws: Node = null
var _pm: Node = null


class FakeBody extends Node3D:
	var entity_id: String = PLAYER_ID


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _finish() -> void:
	print("--- WAYPOINT TRAVEL LOOP: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(1 if _fails > 0 else 0)


func _run() -> void:
	_ws = root.get_node_or_null("WaypointService")
	_pm = root.get_node_or_null("PlayerManager")
	_check("the waypoint service is autoloaded", _ws != null)
	if _ws == null:
		_finish()
		return

	# --- W1: create ------------------------------------------------------
	var res: Dictionary = _ws.call("create_waypoint", PLAYER_ID, "Camp",
		Vector3(10.0, 0.0, 10.0), "zone_starter_plains")
	_check("a waypoint can be created (%s)" % str(res.get("message", "")),
		bool(res.get("success", false)))
	var list: Array = _ws.call("get_waypoints", PLAYER_ID)
	_check("it is stored exactly once (got %d)" % list.size(), list.size() == 1)
	var wp: Dictionary = res.get("waypoint", {})
	var wp_id := str(wp.get("id", ""))
	_check("it carries an id", wp_id != "")
	_check("it keeps the name it was given", str(wp.get("name", "")) == "Camp")

	# A name is sanitised, not refused: BBCode brackets cannot reach a label.
	var evil: Dictionary = _ws.call("create_waypoint", "wp_gate_evil", "[b]Evil[/b]",
		Vector3(1.0, 0.0, 1.0), "zone_starter_plains")
	var evil_name := str((evil.get("waypoint", {}) as Dictionary).get("name", ""))
	_check("a bracketed name is sanitised (got '%s')" % evil_name,
		not evil_name.contains("[") and not evil_name.contains("]"))

	# --- W2: activate ----------------------------------------------------
	# A Dictionary is a reference, so the lambda's write is visible here (a
	# captured int would be a copy).
	var activations := {"n": 0}
	var on_activated := func(_player: String, _waypoint: String) -> void:
		activations["n"] = int(activations["n"]) + 1
	_ws.waypoint_activated.connect(on_activated)
	var act: Dictionary = _ws.call("activate_waypoint", PLAYER_ID, wp_id)
	_check("activation answers success", bool(act.get("success", false)))
	_check("activation is ONE event (got %d)" % int(activations["n"]), int(activations["n"]) == 1)
	var active: Dictionary = _ws.call("get_active_waypoint", PLAYER_ID)
	_check("the active waypoint is that one", str(active.get("id", "")) == wp_id)
	_ws.waypoint_activated.disconnect(on_activated)

	# --- W3: the arrival latch -------------------------------------------
	_check("far away is not an arrival",
		not bool(_ws.call("should_emit_reached", PLAYER_ID, 10.0)))
	_check("the first arrival inside the ring is announced",
		bool(_ws.call("should_emit_reached", PLAYER_ID, 3.0)))
	_check("standing inside the ring is NOT a second arrival",
		not bool(_ws.call("should_emit_reached", PLAYER_ID, 2.0)))
	_check("standing still again is still not an arrival",
		not bool(_ws.call("should_emit_reached", PLAYER_ID, 0.5)))
	_check("leaving the ring is not an arrival",
		not bool(_ws.call("should_emit_reached", PLAYER_ID, 40.0)))
	_check("walking back in IS a second arrival",
		bool(_ws.call("should_emit_reached", PLAYER_ID, 1.0)))
	_check("a body with no position (-1) is never an arrival",
		not bool(_ws.call("should_emit_reached", "nobody", -1.0)))

	# --- W4: deactivate --------------------------------------------------
	_ws.call("deactivate_waypoint", PLAYER_ID)
	_check("deactivating clears the target",
		(_ws.call("get_active_waypoint", PLAYER_ID) as Dictionary).is_empty())

	# --- W5: the world beacon --------------------------------------------
	var beacon = load("res://ui/components/waypoint_beacon.gd").new()
	root.add_child(beacon)
	await process_frame
	beacon.call("setup", wp_id, Vector3(5.0, 0.0, 5.0), Color(1.0, 0.6, 0.2), 1)
	beacon.call("show_beacon")
	_check("the beam reports itself visible", bool(beacon.call("beam_is_visible")))
	_check("the beam belongs to that waypoint",
		str(beacon.call("get_waypoint_id")) == wp_id)
	_check("the beam stands at the waypoint (%.2f m away)" % (beacon as Node3D).global_position.distance_to(Vector3(5.0, 0.0, 5.0)),
		(beacon as Node3D).global_position.distance_to(Vector3(5.0, 0.0, 5.0)) < 0.01)
	beacon.call("hide_beacon")
	_check("hiding the beam reports hidden", not bool(beacon.call("beam_is_visible")))
	beacon.queue_free()

	# --- W6: the list row ------------------------------------------------
	var ui = load("res://ui/components/waypoint_ui.gd").new()
	root.add_child(ui)
	await process_frame
	var row: Node = ui.call("_create_waypoint_row", {
		"id": wp_id, "name": "Camp", "color": 4, "icon": 0,
		"is_locked": false, "is_quest_waypoint": false,
	})
	_check("a row is a Panel (so its tint paints)",
		row is PanelContainer and row.has_theme_stylebox_override("panel"))
	var words := {
		"TrackButton": ["Track", "Tracking"],
		"EditButton": ["Edit"],
		"DeleteButton": ["Delete"],
	}
	for node_name in words.keys():
		var btn: Button = row.find_child(node_name, true, false) as Button
		_check("the row has a %s" % node_name, btn != null)
		if btn == null:
			continue
		_check("%s says what it does (got '%s')" % [node_name, btn.text],
			(btn.text as String) != "" and (words[node_name] as Array).has(btn.text))
		_check("%s carries an accessible name" % node_name,
			str(btn.get("accessibility_name")) != "")
		_check("%s uses a registered variation (got '%s')" % [node_name, btn.theme_type_variation],
			(btn.theme_type_variation as String) in ["PrimaryButton", "GhostButton", "DangerButton"])

	var locked_row: Node = ui.call("_create_waypoint_row", {
		"id": "locked_id", "name": "Old Camp", "color": 0, "icon": 3,
		"is_locked": true, "is_quest_waypoint": true,
	})
	var lock_label: Label = locked_row.find_child("Locked", true, false) as Label
	_check("a locked row says 'Locked'", lock_label != null and lock_label.text == "Locked")
	var quest_label: Label = locked_row.find_child("Quest", true, false) as Label
	_check("a quest row says 'Quest'", quest_label != null and quest_label.text == "Quest")
	_check("a locked row offers no Delete",
		locked_row.find_child("DeleteButton", true, false) == null)

	# --- W7: a refresh leaves no duplicate rows ---------------------------
	if _pm != null:
		var body := FakeBody.new()
		root.add_child(body)
		_pm.set("local_player", body)
		ui.call("show_panel")
		await process_frame
		var box: Node = ui.get_node_or_null("Panel/MainVBox/Scroll/WaypointList")
		if box == null:
			box = ui.find_child("WaypointList", true, false)
		_check("the panel builds a waypoint list", box != null)
		if box != null:
			var first_count := box.get_child_count()
			ui.call("_refresh_waypoint_list")
			_check("a refresh leaves no duplicate rows (%d -> %d)" % [first_count, box.get_child_count()],
				box.get_child_count() == first_count)
		# --- W9: Escape closes the panel -------------------------------
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		ui.call("_unhandled_input", escape)
		_check("Escape closes the panel", not bool((ui as Control).visible))
		body.queue_free()
		_pm.set("local_player", null)

	# --- W8: the panel fits the frame ------------------------------------
	var ui_script = load("res://ui/components/waypoint_ui.gd")
	for size in [Vector2(1280.0, 720.0), Vector2(800.0, 450.0), Vector2(640.0, 360.0)]:
		var rect: Rect2 = ui_script.fit_rect(size, size)
		_check("the panel fits a %dx%d frame (rect %s)" % [int(size.x), int(size.y), str(rect)],
			rect.position.x >= 0.0 and rect.position.y >= 0.0
			and rect.end.x <= size.x and rect.end.y <= size.y)
	# A 4:3 window into a 16:9 canvas letterboxes: only 1280x720 * 0.5 is seen.
	var letterbox: Rect2 = ui_script.fit_rect(Vector2(1280.0, 720.0), Vector2(640.0, 720.0))
	_check("a letterboxed window keeps the panel in the seen area (rect %s)" % str(letterbox),
		letterbox.position.x >= 0.0 and letterbox.end.x <= 640.0 and letterbox.end.y <= 360.0)

	# --- W10: the wiring legs --------------------------------------------
	var src := FileAccess.get_file_as_string("res://core/services/waypoint_service.gd")
	var legacy_calls := 0
	for line in src.split("\n"):
		var trimmed := (line as String).strip_edges()
		if trimmed.begins_with("#"):
			continue
		if trimmed.contains("NotificationType"):
			legacy_calls += 1
	_check("the toast law is the typed NotifKind (live legacy reads: %d)" % legacy_calls,
		legacy_calls == 0 and src.contains("NotifKind.CUSTOM"))
	_check("the arrival law is a latch, not a per-frame emit",
		src.contains("func should_emit_reached"))
	_check("the UI row law is in one place", FileAccess.get_file_as_string(
		"res://ui/components/waypoint_ui.gd").contains("func _create_waypoint_row"))

	# Cleanup.
	_ws.call("delete_waypoint", PLAYER_ID, wp_id)
	_ws.call("clear_waypoints", "wp_gate_evil", true)
	ui.queue_free()
	_finish()
