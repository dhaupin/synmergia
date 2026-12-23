## test_waypoint_roster_panel.gd - the waypoint and agent roster PANEL gates
## (AAA UI pass 10).
##
## WaypointUI is a bare HUD Control seated by its own fit_rect() law; the
## Agent Roster is a UIPanel seated by the base seat law. This receipt opens
## each headlessly and checks:
##
##   W1. the board sits inside 1280x720, keeps its authored dock/size, is
##       centred where the seat law applies, and its own minimum fits the
##       fitted rect (800x450 and 640x360 included)
##   W2. titles wear the TitleLabel variation, close chips speak their name
##   W3. an empty list shows the shared centred gold-title card (not a lone
##       sentence), with a CaptionLabel hint
##   W4. waypoint rows are two-line cards: icon/name/state words on top,
##       three equal tap-floor verbs below, the tracked row framed in gold;
##       a locked row says "Locked" and offers no Delete
##   W5. the edit/create sheets are CardPanels that ride the same DragScroll
##       body and replace the list while open, so the board keeps its rect
##   W6. agent rows are CardPanel cards with handle, CaptionLabel state word
##       and one tap-floor GhostButton verb; the bulk verb is a GoldButton
##       that disables with nothing to bring back; one face shows at a time
##   W7. the roster's row helpers (shows_entry / row_state_for / button_for)
##       read the freshest row after the card reshape
##
## Run: godot --headless --path game --script res://tests/test_waypoint_roster_panel.gd
extends SceneTree

const WAYPOINT_UI := "res://ui/components/waypoint_ui.gd"
const ROSTER_UI := "res://ui/components/agent_roster_ui.gd"
const PLAYER_ID: String = "wp_roster_probe"

var _pass: int = 0
var _fail: int = 0
var _ws: Node = null
var _pm: Node = null


class FakeBody extends Node3D:
	var entity_id: String = PLAYER_ID


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _finish() -> void:
	print("--- WAYPOINT ROSTER PANEL: %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_ws = root.get_node_or_null("WaypointService")
	_pm = root.get_node_or_null("PlayerManager")
	_check(_ws != null and _pm != null, "the waypoint service and player manager are autoloaded")
	if _ws == null or _pm == null:
		_finish()
		return
	await _test_waypoint_panel()
	await _test_roster_panel()
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_finish()


func _row_named(list: Node, target: String) -> PanelContainer:
	for child in list.get_children():
		if child is PanelContainer and str(child.name).begins_with("WaypointRow"):
			var lbl := child.find_child("RowName", true, false) as Label
			if lbl != null and lbl.text == target:
				return child as PanelContainer
	return null


func _test_waypoint_panel() -> void:
	var ui_script: Script = load(WAYPOINT_UI)
	_check(ui_script != null, "the WaypointUI script loads")
	if ui_script == null:
		return
	var ui = ui_script.new()
	root.add_child(ui)
	await _frames(2)
	var body := FakeBody.new()
	root.add_child(body)
	_pm.set("local_player", body)
	_ws.call("clear_waypoints", PLAYER_ID, true)

	# --- W1/W2: the shell on an empty list --------------------------------
	ui.call("show_panel")
	await _frames(2)
	var canvas := Rect2(Vector2.ZERO, Vector2(root.size))
	var panel := ui.get_node_or_null("Panel") as PanelContainer
	_check(panel != null, "the waypoint panel builds its Panel shell")
	if panel == null:
		ui.queue_free()
		body.queue_free()
		_pm.set("local_player", null)
		return
	var rect: Rect2 = panel.get_global_rect()
	_check(canvas.encloses(rect), "the waypoint board sits inside the 1280x720 canvas", "rect=%s" % str(rect))
	_check(absf(rect.position.x - 20.0) <= 1.0 and absf(rect.size.x - 320.0) <= 1.0,
		"the board keeps its authored left dock and 320 px width", "rect=%s" % str(rect))
	_check(panel.get_combined_minimum_size().y <= rect.size.y + 1.0,
		"the board's own minimum fits its fitted rect",
		"min=%.1f rect=%.1f" % [panel.get_combined_minimum_size().y, rect.size.y])
	var title := panel.find_child("Title", true, false) as Label
	_check(title != null and title.text == "Waypoints" and String(title.theme_type_variation) == "TitleLabel",
		"the header title wears the TitleLabel variation", title.text if title != null else "<none>")
	var close_btn := panel.find_child("CloseButton", true, false) as Button
	_check(close_btn != null and str(close_btn.get("accessibility_name")) == "Close waypoints",
		"the close chip speaks what it closes")

	# --- W3: the empty list is the shared centred card --------------------
	var list := panel.find_child("WaypointList", true, false) as VBoxContainer
	_check(list != null, "the panel builds its WaypointList")
	var empty := panel.find_child("EmptyState", true, false) as CenterContainer
	_check(empty != null and empty.visible, "an empty list shows the centred empty card")
	var et := panel.find_child("EmptyTitle", true, false) as Label
	_check(et != null and et.text == "No waypoints" and String(et.theme_type_variation) == "TitleLabel",
		"the empty card titles itself in the gold title variation", et.text if et != null else "<none>")
	var eh := panel.find_child("EmptyHint", true, false) as Label
	_check(eh != null and String(eh.theme_type_variation) == "CaptionLabel"
			and eh.text.contains("New Waypoint"),
		"the empty hint is a CaptionLabel naming the way out", eh.text if eh != null else "<none>")
	var scroll := panel.find_child("Scroll", true, false) as ScrollContainer
	_check(scroll != null and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED,
		"the body is one vertical DragScroll")
	_check(list != null and scroll != null and scroll.is_ancestor_of(list),
		"the list rides inside the DragScroll body")

	# Footer verbs: themed, named, at the tap floor.
	var new_btn := panel.find_child("NewButton", true, false) as Button
	var clear_btn := panel.find_child("ClearButton", true, false) as Button
	_check(new_btn != null and String(new_btn.theme_type_variation) == "GoldButton"
			and str(new_btn.get("accessibility_name")) == "New waypoint",
		"the New Waypoint verb is a named GoldButton")
	_check(clear_btn != null and String(clear_btn.theme_type_variation) == "DangerButton"
			and str(clear_btn.get("accessibility_name")) == "Clear all waypoints",
		"the Clear All verb is a named DangerButton")
	_check(clear_btn != null and clear_btn.disabled,
		"Clear All is disabled while there are no waypoints to clear")
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	_check(new_btn != null and new_btn.custom_minimum_size.y >= floor_h - 0.5
			and new_btn.get_combined_minimum_size().y >= floor_h - 0.5,
		"the New Waypoint verb stands at the tap floor",
		"%.1f" % (new_btn.get_combined_minimum_size().y if new_btn != null else 0.0))
	# Built on a small boot glass, the footer verbs kept a 112 px floor on a
	# 1280x720 canvas. A refresh returns them to the live floor.
	if new_btn != null:
		new_btn.custom_minimum_size.y = 112.0
		ui.call("_refresh_floor_sizes")
		_check(is_equal_approx(new_btn.custom_minimum_size.y, floor_h),
			"a stale boot floor returns to the live floor on refresh",
			"%.1f vs %.1f" % [new_btn.custom_minimum_size.y, floor_h])

	# --- W4: populated rows -------------------------------------------------
	var a: Dictionary = _ws.call("create_waypoint", PLAYER_ID, "Camp",
		Vector3(10.0, 0.0, 10.0), "zone_starter_plains")
	var b: Dictionary = _ws.call("create_waypoint", PLAYER_ID, "The Long Northern Watchtower Overlook",
		Vector3(12.0, 0.0, 12.0), "zone_starter_plains")
	var c: Dictionary = _ws.call("create_waypoint", PLAYER_ID, "Old Camp",
		Vector3(14.0, 0.0, 14.0), "zone_starter_plains")
	_check(bool(a.get("success", false)) and bool(b.get("success", false)) and bool(c.get("success", false)),
		"three probe waypoints are created")
	var id_a := str((a.get("waypoint", {}) as Dictionary).get("id", ""))
	var id_c := str((c.get("waypoint", {}) as Dictionary).get("id", ""))
	var name_b := str((b.get("waypoint", {}) as Dictionary).get("name", ""))
	_ws.call("update_waypoint", PLAYER_ID, id_c, {"is_locked": true})
	ui.call("_refresh_waypoint_list")
	await _frames(2)

	_check(panel.find_child("EmptyState", true, false) == null,
		"the empty card leaves once there are rows")
	var count := 0
	var unique_names := {}
	for child in list.get_children():
		if child is PanelContainer and str(child.name).begins_with("WaypointRow"):
			count += 1
			unique_names[str(child.name)] = true
	_check(count == 3, "every waypoint is one row card", "%d rows" % count)
	_check(clear_btn != null and not clear_btn.disabled,
		"Clear All becomes live once waypoints exist")
	_check(unique_names.size() == 3, "each row carries its own name (no auto-renamed twins)",
		str(unique_names.keys()))

	var camp := _row_named(list, "Camp")
	_check(camp != null, "the Camp row is present")
	if camp != null:
		_check(camp.has_theme_stylebox_override("panel"), "the row paints its tinted plate on a panel override")
		var body_v := camp.find_child("RowBody", true, false) as VBoxContainer
		_check(body_v != null, "the row is a two-line card body")
		var top := camp.find_child("RowTop", true, false) as HBoxContainer
		var actions := camp.find_child("RowActions", true, false) as HBoxContainer
		_check(top != null and actions != null and top.get_index() < actions.get_index(),
			"identity sits above the verbs")
		var nm := camp.find_child("RowName", true, false) as Label
		_check(nm != null and nm.text == "Camp" and nm.tooltip_text == "Camp"
				and nm.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"the name label is ellipsized with the full name on hover")
		var icon := camp.find_child("WaypointIcon", true, false)
		_check(icon != null, "the drawn waypoint icon rides the top line")
		var track_btn := camp.find_child("TrackButton", true, false) as Button
		var edit_btn := camp.find_child("EditButton", true, false) as Button
		var del_btn := camp.find_child("DeleteButton", true, false) as Button
		_check(track_btn != null and edit_btn != null and del_btn != null, "the row carries its three verbs")
		if track_btn != null:
			_check(track_btn.text == "Track" and String(track_btn.theme_type_variation) == "PrimaryButton",
				"an untracked row offers Track on the PrimaryButton variation",
				"%s / %s" % [track_btn.text, track_btn.theme_type_variation])
			_check(track_btn.size_flags_horizontal == Control.SIZE_EXPAND_FILL
					and edit_btn != null and edit_btn.size_flags_horizontal == Control.SIZE_EXPAND_FILL
					and del_btn != null and del_btn.size_flags_horizontal == Control.SIZE_EXPAND_FILL,
				"the three verbs share the row width equally")
			_check(track_btn.get_combined_minimum_size().y >= floor_h - 0.5,
				"the row verbs stand at the tap floor", "%.1f" % track_btn.get_combined_minimum_size().y)
			_check(str(track_btn.get("accessibility_name")) == "Track Camp",
				"the Track verb speaks the waypoint name", str(track_btn.get("accessibility_name")))
		if edit_btn != null:
			_check(String(edit_btn.theme_type_variation) == "GhostButton"
					and str(edit_btn.get("accessibility_name")) == "Edit Camp",
				"the Edit verb is a named GhostButton")
		if del_btn != null:
			_check(String(del_btn.theme_type_variation) == "DangerButton"
					and str(del_btn.get("accessibility_name")) == "Delete Camp",
				"the Delete verb is a named DangerButton")
		_check(camp.get_combined_minimum_size().x <= 290.0,
			"the row's own minimum fits the board's inner width",
			"min=%.1f" % camp.get_combined_minimum_size().x)

	var long_row := _row_named(list, name_b)
	_check(long_row != null and name_b.length() >= 28,
		"the long-named waypoint is a row", "name='%s'" % name_b)
	if long_row != null:
		_check(long_row.get_combined_minimum_size().x <= 290.0,
			"a long name does not widen the row past the board",
			"min=%.1f" % long_row.get_combined_minimum_size().x)

	var old := _row_named(list, "Old Camp")
	_check(old != null, "the locked waypoint is a row")
	if old != null:
		var lock_lbl := old.find_child("Locked", true, false) as Label
		_check(lock_lbl != null and lock_lbl.text == "Locked"
				and String(lock_lbl.theme_type_variation) == "CaptionLabel",
			"a locked row says Locked on the CaptionLabel variation",
			lock_lbl.text if lock_lbl != null else "<none>")
		if lock_lbl != null:
			_check(lock_lbl.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.warning),
				"the Locked word uses the palette warning ink")
		_check(old.find_child("DeleteButton", true, false) == null,
			"a locked row offers no Delete")

	# A quest row states Quest in the info ink (built directly: the service
	# plants quest waypoints, the row law must word the marker).
	var quest_row: Node = ui.call("_create_waypoint_row", {
		"id": "wp_probe_quest", "name": "Quest Camp", "color": 4, "icon": 2,
		"is_locked": false, "is_quest_waypoint": true,
	})
	var q_lbl := quest_row.find_child("Quest", true, false) as Label
	_check(q_lbl != null and q_lbl.text == "Quest" and String(q_lbl.theme_type_variation) == "CaptionLabel",
		"a quest row says Quest on the CaptionLabel variation")
	if q_lbl != null:
		_check(q_lbl.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.info),
			"the Quest word uses the palette info ink")
	_check(quest_row.find_child("DeleteButton", true, false) == null,
		"a quest row offers no Delete")
	quest_row.queue_free()

	# Track: pressing the verb activates the waypoint and the row restyles.
	if camp != null:
		var tb := camp.find_child("TrackButton", true, false) as Button
		if tb != null:
			tb.pressed.emit()
			await _frames(2)
			var tracked := _row_named(list, "Camp")
			_check(tracked != null, "the refreshed list still holds the tracked row")
			if tracked != null:
				var ttb := tracked.find_child("TrackButton", true, false) as Button
				_check(ttb != null and ttb.text == "Tracking"
						and String(ttb.theme_type_variation) == "GhostButton",
					"a tracked row reads Tracking on the GhostButton variation",
					"%s / %s" % [ttb.text if ttb != null else "?", ttb.theme_type_variation if ttb != null else "?"])
				var style := tracked.get_theme_stylebox("panel") as StyleBoxFlat
				_check(style != null and style.border_color.is_equal_approx(UIStyles.COLORS.accent_gold),
					"the tracked row is framed in gold",
					str(style.border_color) if style != null else "<no style>")
				if ttb != null:
					ttb.pressed.emit()
					await _frames(2)
					var untracked := _row_named(list, "Camp")
					var utb := untracked.find_child("TrackButton", true, false) as Button if untracked != null else null
					_check(utb != null and utb.text == "Track"
							and String(utb.theme_type_variation) == "PrimaryButton",
						"a second press stops tracking and the verb flips back",
						utb.text if utb != null else "<none>")

	# --- W5: the sheets ride the same body and replace the list -----------
	ui.call("_on_create_pressed")
	await _frames(2)
	var create_panel := panel.find_child("CreatePanel", true, false) as PanelContainer
	_check(create_panel != null and create_panel.visible
			and scroll.is_ancestor_of(create_panel),
		"the create sheet opens inside the DragScroll body")
	_check(not list.visible, "the list gives way while the create sheet is open")
	_check(panel.get_combined_minimum_size().y <= rect.size.y + 1.0,
		"the board keeps its fitted rect with the create sheet open",
		"min=%.1f rect=%.1f" % [panel.get_combined_minimum_size().y, rect.size.y])
	_check(create_panel != null and String(create_panel.theme_type_variation) == "CardPanel",
		"the create sheet wears the CardPanel variation")
	for ctrl_name in ["CreateName", "CreateColor", "CreateIcon", "CreateBeacon", "CreateButton", "CreateCancelButton"]:
		var ctrl: Control = create_panel.find_child(ctrl_name, true, false) as Control if create_panel != null else null
		_check(ctrl != null and str(ctrl.get("accessibility_name")) != "",
			"the create sheet's %s speaks its name" % ctrl_name,
			str(ctrl.get("accessibility_name")) if ctrl != null else "<missing>")
	var create_btn := create_panel.find_child("CreateButton", true, false) as Button if create_panel != null else null
	var create_cancel := create_panel.find_child("CreateCancelButton", true, false) as Button if create_panel != null else null
	_check(create_btn != null and String(create_btn.theme_type_variation) == "PrimaryButton"
			and create_cancel != null and String(create_cancel.theme_type_variation) == "GhostButton",
		"the create sheet's verbs are PrimaryButton and GhostButton")
	_check(create_btn != null and create_btn.get_combined_minimum_size().y >= floor_h - 0.5,
		"the create verb stands at the tap floor")
	ui.call("_on_cancel_create")
	await _frames(2)
	_check(not create_panel.visible and list.visible,
		"cancelling restores the list")

	ui.call("_on_edit_pressed", {"id": id_a, "name": "Camp", "color": 4, "icon": 0,
		"show_beacon": true, "is_locked": false})
	await _frames(2)
	var edit_panel := panel.find_child("EditPanel", true, false) as PanelContainer
	_check(edit_panel != null and edit_panel.visible and scroll.is_ancestor_of(edit_panel),
		"the edit sheet opens inside the DragScroll body")
	_check(not list.visible, "the list gives way while the edit sheet is open")
	_check(panel.get_combined_minimum_size().y <= rect.size.y + 1.0,
		"the board keeps its fitted rect with the edit sheet open",
		"min=%.1f rect=%.1f" % [panel.get_combined_minimum_size().y, rect.size.y])
	for ctrl_name in ["EditName", "EditColor", "EditIcon", "EditBeacon", "EditLocked", "SaveButton", "CancelButton"]:
		var ctrl2: Control = edit_panel.find_child(ctrl_name, true, false) as Control if edit_panel != null else null
		_check(ctrl2 != null and str(ctrl2.get("accessibility_name")) != "",
			"the edit sheet's %s speaks its name" % ctrl_name,
			str(ctrl2.get("accessibility_name")) if ctrl2 != null else "<missing>")
	ui.call("_on_cancel_edit")
	await _frames(2)
	_check(not edit_panel.visible and list.visible, "cancelling the edit restores the list")

	# --- W1 again: small canvases ------------------------------------------
	# The project stretches a 1280x720 canvas into same-aspect windows, so a
	# smaller canvas is set through content_scale_size (the canvas itself).
	for size in [Vector2i(800, 450), Vector2i(640, 360)]:
		root.content_scale_size = size
		root.size = size
		await _frames(3)
		ui.call("_fit_panel")
		await _frames(2)
		var c_rect := Rect2(Vector2.ZERO, Vector2(size))
		var p_rect: Rect2 = panel.get_global_rect()
		_check(c_rect.encloses(p_rect),
			"the waypoint board fits a %dx%d canvas" % [size.x, size.y], "rect=%s" % str(p_rect))
		_check(panel.get_combined_minimum_size().y <= p_rect.size.y + 1.0,
			"the board's minimum fits its %dx%d fitted rect" % [size.x, size.y],
			"min=%.1f rect=%.1f" % [panel.get_combined_minimum_size().y, p_rect.size.y])
		_check(new_btn != null and new_btn.get_global_rect().end.y <= p_rect.end.y + 1.0
				and c_rect.encloses(new_btn.get_global_rect()),
			"the New Waypoint verb stays inside the board on %dx%d" % [size.x, size.y],
			str(new_btn.get_global_rect()) if new_btn != null else "<none>")
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(3)
	ui.call("_fit_panel")
	await _frames(2)

	# Cleanup.
	ui.call("hide_panel")
	_ws.call("clear_waypoints", PLAYER_ID, true)
	ui.queue_free()
	body.queue_free()
	_pm.set("local_player", null)
	await _frames(2)


func _test_roster_panel() -> void:
	var script: Script = load(ROSTER_UI)
	_check(script != null, "the Agent Roster pane script loads")
	if script == null:
		return
	var panel = script.new()
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(3)
	var shell := panel.get_node_or_null("Panel") as PanelContainer
	_check(shell != null, "the roster builds its standard Panel shell")
	if shell == null:
		panel.queue_free()
		return
	var canvas := Rect2(Vector2.ZERO, Vector2(root.size))
	var rect: Rect2 = shell.get_global_rect()
	_check(canvas.encloses(rect), "the roster board sits inside the 1280x720 canvas", "rect=%s" % str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the roster board is centred in the canvas", "centre=%s" % str(rect.get_center()))
	_check(shell.custom_minimum_size == Vector2(440, 500),
		"the board keeps its authored 440x500 on 1280x720", str(shell.custom_minimum_size))
	var title := panel.get_node_or_null("Panel/Main/Header/Title") as Label
	_check(title != null and title.text == "Agent Roster"
			and String(title.theme_type_variation) == "TitleLabel",
		"the header reads Agent Roster in the TitleLabel variation",
		title.text if title != null else "<none>")
	_check(panel.get_node_or_null("Panel/Main/Header/CloseButton") != null,
		"the header carries the close chip")

	var status := panel.find_child("Status", true, false) as Label
	_check(status != null and String(status.theme_type_variation) == "CaptionLabel"
			and status.text.begins_with("Agents:"),
		"the count line is a CaptionLabel naming the slots",
		status.text if status != null else "<none>")
	var hint := panel.find_child("Hint", true, false) as Label
	_check(hint != null and String(hint.theme_type_variation) == "CaptionLabel"
			and hint.text.contains("\n")
			and hint.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING
			and not hint.clip_text
			and hint.tooltip_text == hint.text.replace("\n", " "),
		"the hint shows two authored CaptionLabel lines in full, with one tooltip sentence",
		hint.text if hint != null else "<none>")

	var scroll := panel.find_child("RowsScroll", true, false) as ScrollContainer
	_check(scroll != null and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED,
		"the rows ride one vertical DragScroll body")
	var rows := panel.find_child("AgentRows", true, false) as VBoxContainer
	_check(rows != null and scroll != null and rows.get_parent() == scroll,
		"AgentRows sits inside the scroll body")

	var empty := panel.find_child("EmptyState", true, false) as CenterContainer
	_check(empty != null and empty.visible, "an empty roster shows the centred empty card")
	var et := panel.find_child("EmptyTitle", true, false) as Label
	_check(et != null and et.text == "No agents attached"
			and String(et.theme_type_variation) == "TitleLabel",
		"the empty card titles itself in the gold title variation", et.text if et != null else "<none>")
	var eh := panel.find_child("EmptyHint", true, false) as Label
	_check(eh != null and String(eh.theme_type_variation) == "CaptionLabel"
			and eh.text.contains("Attach an agent"),
		"the empty hint is a CaptionLabel naming the way out", eh.text if eh != null else "<none>")
	_check(scroll != null and not scroll.visible, "the empty card takes the scroll body's place")

	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var all_btn := panel.find_child("ReEnableAllButton", true, false) as Button
	_check(all_btn != null and String(all_btn.theme_type_variation) == "GoldButton"
			and all_btn.text == "Re-enable all",
		"Re-enable all is a themed GoldButton", all_btn.text if all_btn != null else "<none>")
	_check(all_btn != null and str(all_btn.get("accessibility_name")) == "Re-enable all"
			and all_btn.disabled,
		"the bulk verb speaks its name and disables with nothing to bring back",
		str(all_btn.get("accessibility_name")) if all_btn != null else "<none>")
	_check(all_btn != null and all_btn.get_combined_minimum_size().y >= floor_h - 0.5,
		"the bulk verb stands at the tap floor",
		"%.1f" % (all_btn.get_combined_minimum_size().y if all_btn != null else 0.0))
	_check(panel.find_child("AllRow", true, false) is HBoxContainer,
		"the bulk verb sits in the footer row")

	# The content column's own minimum fits the 800x450 92% clamp (the board's
	# seat is clamped by the base law); then the board fits the canvas.
	var main_box := panel.get_node_or_null("Panel/Main") as VBoxContainer
	_check(main_box != null and main_box.get_combined_minimum_size().y <= 414.0 + 1.0,
		"the roster content minimum fits the 800x450 clamp",
		"min=%.1f" % (main_box.get_combined_minimum_size().y if main_box != null else 0.0))
	root.content_scale_size = Vector2i(800, 450)
	root.size = Vector2i(800, 450)
	await _frames(3)
	panel.open("")
	await _frames(3)
	var small_rect: Rect2 = shell.get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(800, 450)).encloses(small_rect),
		"the roster board fits the 800x450 canvas", "rect=%s" % str(small_rect))
	_check(absf(small_rect.get_center().x - 400.0) <= 2.0
			and absf(small_rect.get_center().y - 225.0) <= 2.0,
		"the roster board stays centred at 800x450", "centre=%s" % str(small_rect.get_center()))
	_check(small_rect.size.y <= 414.5,
		"at 800x450 the roster board clamps to the 92% box (414 px)", "h=%.1f" % small_rect.size.y)
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(3)
	panel.open("")
	await _frames(3)
	_check(absf(shell.get_global_rect().size.y - 500.0) <= 1.0,
		"back on 1280x720 the roster board returns to its authored 500 px",
		"h=%.1f" % shell.get_global_rect().size.y)

	# --- W6/W7: one populated row card -------------------------------------
	panel.call("_show_empty", false, "No agents attached", "Attach an agent to this account\nto bring its body into the world.")
	panel.call("_add_row", "probe_rook")
	await _frames(2)
	_check(not empty.visible and scroll.visible,
		"one face at a time: showing rows hides the empty card and shows the scroll")
	var row := rows.find_child("Row_probe_rook", true, false) as PanelContainer
	_check(row != null, "a row builds as a named card")
	if row != null:
		_check(String(row.theme_type_variation) == "CardPanel",
			"the row card wears the CardPanel variation")
		var handle := row.find_child("RowHandle", true, false) as Label
		_check(handle != null and handle.text == "probe_rook" and handle.tooltip_text == "probe_rook"
				and handle.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"the handle is one ellipsized line with the full name on hover")
		var state := row.find_child("RowState", true, false) as Label
		_check(state != null and state.text == "no body"
				and String(state.theme_type_variation) == "CaptionLabel",
			"the state word is a CaptionLabel", state.text if state != null else "<none>")
		if state != null:
			_check(state.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.text_secondary),
				"the no-body state uses the muted palette ink")
		var rbtn := row.find_child("RowButton", true, false) as Button
		_check(rbtn != null and rbtn.text == "Re-enable"
				and String(rbtn.theme_type_variation) == "GhostButton",
			"the row verb is a GhostButton reading Re-enable")
		if rbtn != null:
			_check(str(rbtn.get("accessibility_name")) == "Re-enable probe_rook",
				"the re-enable verb speaks the agent handle", str(rbtn.get("accessibility_name")))
			_check(rbtn.get_combined_minimum_size().y >= floor_h - 0.5
					and rbtn.custom_minimum_size.x >= 104.0,
				"the row verb stands at the tap floor in its shared column")
		_check(row.get_combined_minimum_size().x <= 440.0,
			"the row card's minimum fits the authored board width",
			"min=%.1f" % row.get_combined_minimum_size().x)
		_check(panel.shows_entry("probe_rook"), "shows_entry finds the reshaped card")
		_check(panel.row_state_for("probe_rook") == "no body", "row_state_for reads the freshest card")
		_check(panel.button_for("probe_rook") != null, "button_for returns the freshest card's verb")

	_check(panel.call("_state_color", "seated") == UIStyles.COLORS.success
			and panel.call("_state_color", "away") == UIStyles.COLORS.warning
			and panel.call("_state_color", "no body") == UIStyles.COLORS.text_secondary,
		"state words map to palette semantic inks (success / warning / muted)")

	# A refresh restores the real (empty) roster: one face at a time.
	panel.call("_refresh")
	await _frames(2)
	_check(rows.find_child("Row_probe_rook", true, false) == null,
		"a refresh clears the probe row")
	_check(scroll.visible == false and empty.visible,
		"the empty card returns after the refresh")
	_check(all_btn != null and all_btn.disabled,
		"the bulk verb disables again when no agent is attached")

	panel.queue_free()
	await _frames(2)
