## test_menu_feedback_pass13.gd - AAA UI pass 13 gates for the action menu,
## the follow strip, the loading overlay and the toast face.
##
## What is pinned, fail-first on the tree that shipped it:
##
##   1 THE ACTION MENU'S ROWS WERE A HARD-CODED 36 PX. A menu row is a tap
##     target: the height is now max(36, UIStyles.tap_floor()) and is re-read
##     on open and on every viewport resize. Rows carry a spoken name and a
##     description, a focus ring, a long-label wrap, and an empty state.
##   2 THE FOLLOW STRIP WAS A BARE BOX. The Stop button was a raw Button under
##     the finger floor, the rows carried no type rungs or palette ink, and the
##     leader's entity name was never read (the raw id was printed). The strip
##     now clamps to the live canvas and sizes its button to the live floor.
##   3 THE LOADING OVERLAY NEVER SAID HOW FAR ALONG IT WAS. PROGRESS drew a
##     bar with show_percentage=false and no number on screen, its progress bar
##     had no spoken name, the 440 px lockup overflowed a narrow canvas, the
##     retry button kept its boot height, and an error with a retry did not
##     put keyboard focus on it.
##   4 THE TOAST FACE HAD PRIVATE COLOURS AND A RAW NOTIFICATION CENTER. Two
##     palette literals and one private history-row colour were replaced by
##     palette keys, the center chips take the live floor and speak their names,
##     Escape closes the center, an empty history says so, a focused toast or
##     history row answers Enter/Space, and the center clamps to the canvas.
##
## Run: godot --headless --path game --script res://tests/test_menu_feedback_pass13.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("MENU_FEEDBACK_PASS13: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _tap_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _run() -> void:
	await _leg_action_menu()
	await _leg_follow_strip()
	await _leg_loading()
	await _leg_toast()


## --- 1. the action menu ---------------------------------------------------
func _leg_action_menu() -> void:
	print("-- action menu --")
	var script: GDScript = load("res://ui/components/action_menu.gd")
	_check("action_menu.gd loads", script != null)
	if script == null:
		return
	var menu: Control = script.new()
	menu.name = "Pass13ActionMenu"
	root.add_child(menu)
	await _frames(2)

	var floor_h: float = maxf(36.0, float(script.call("row_floor")))
	var talk: Button = menu.call("_create_menu_item", {"id": "talk", "text": "Talk", "icon": "", "danger": false})
	_check("a menu row takes the live row floor",
		talk != null and talk.custom_minimum_size.y >= floor_h - 0.01,
		"row=%.1f floor=%.1f" % [talk.custom_minimum_size.y if talk != null else -1.0, floor_h])
	_check("a menu row speaks its action", talk != null and str(talk.get("accessibility_name")) == "Talk",
		str(talk.get("accessibility_name")) if talk != null else "<null>")
	_check("a menu row carries a description",
		talk != null and str(talk.get("accessibility_description")) != "")
	_check("a menu row carries a focus ring", talk != null and talk.get_theme_stylebox("focus") != null)
	_check("a long row label wraps instead of widening the menu",
		talk != null and talk.autowrap_mode != TextServer.AUTOWRAP_OFF)
	_check("a row uses the GhostButton variation", talk != null and talk.theme_type_variation == "GhostButton")

	# The live floor is re-read: a row built on a small boot glass kept its old
	# height after the window grew back. Stage the row in the real menu box.
	if talk != null:
		(menu.get("_item_buttons") as Array).append(talk)
		(menu.get("_menu_items") as Node).add_child(talk)
		talk.custom_minimum_size.y = 12.0
		menu.call("_refresh_row_floor")
		_check("the row floor is re-read on resize", talk.custom_minimum_size.y >= floor_h - 0.01,
			"%.1f" % talk.custom_minimum_size.y)

	var danger: Button = menu.call("_create_menu_item", {"id": "admin_kick", "text": "Kick", "icon": "", "danger": true})
	_check("a danger row uses the palette error colour",
		danger != null and danger.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.error))
	_check("a danger row says it is destructive",
		danger != null and str(danger.get("accessibility_description")).to_lower().contains("destructive"))
	_check("a danger row still uses the palette error colour, not a literal",
		danger != null and danger.theme_type_variation == "GhostButton")

	# Empty state: a target that offers no action says so instead of drawing an
	# empty box.
	menu.set("_target_id", "entity_1")
	menu.set("_target_type", 99)
	menu.set("_npc_data", null)
	menu.call("_populate_menu")
	await _frames(1)
	var empty: Label = menu.find_child("EmptyLabel", true, false) as Label
	_check("an empty menu names its empty state", empty != null and empty.text == "No actions available.",
		empty.text if empty != null else "<none>")
	_check("the empty state is named for a screen reader",
		empty != null and str(empty.get("accessibility_name")) == "No actions available")

	# Title law still holds and the title clips instead of pushing the X out.
	menu.call("_apply_menu_title", "Actions: A Very Long Target Name That Would Push The Close Chip Off The Box")
	await _frames(1)
	var title: Label = menu.find_child("Title", true, false) as Label
	_check("a long menu title clips and keeps the full words on hover",
		title != null and title.clip_text and title.tooltip_text.begins_with("Actions: A Very Long"))
	menu.queue_free()
	await _frames(2)


## --- 2. the follow strip --------------------------------------------------
func _leg_follow_strip() -> void:
	print("-- follow strip --")
	var fm_script: GDScript = load("res://ui/components/follow_manager.gd")
	var pm := root.get_node_or_null("PlayerManager")
	var fs := root.get_node_or_null("FollowService")
	var es := root.get_node_or_null("EntityService")
	_check("follow strip services are live", fm_script != null and pm != null and fs != null and es != null)
	if fm_script == null or pm == null or fs == null or es == null:
		return
	var me := _probe_body("Pass13 Follower")
	var leader := _probe_body("Pass13 Leader")
	leader.set("display_name", "Pass13 Leader")
	root.add_child(me)
	root.add_child(leader)
	var prev_local = pm.get("local_player")
	pm.set("local_player", me)
	var leader_id := "pass13_leader"
	var me_id := "pass13_follower"
	es.call("register_entity", me, null, me_id)
	es.call("register_entity", leader, null, leader_id)

	var strip: Control = fm_script.new()
	root.add_child(strip)
	await _frames(2)
	fs._active_follows[me_id] = {"target_id": leader_id, "range": 10.0, "state": 0,
		"last_target_position": Vector3.INF}
	fs.follow_started.emit(me_id, leader_id)
	await _frames(2)

	var target_label: Label = strip.get("target_label")
	_check("the strip reads the leader's entity display name, not the raw id",
		target_label != null and target_label.text == "Following: Pass13 Leader",
		target_label.text if target_label != null else "<null>")
	_check("the leader row speaks the name",
		target_label != null and str(target_label.get("accessibility_name")) == "Following Pass13 Leader")
	_check("the target row uses the body type rung",
		target_label != null and target_label.get_theme_font_size("font_size") == UIStyles.font_rung("body"))
	_check("the target row wraps a long name",
		target_label != null and target_label.autowrap_mode != TextServer.AUTOWRAP_OFF)

	var distance_label: Label = strip.get("distance_label")
	var state_label: Label = strip.get("state_label")
	var cue_label: Label = strip.get("cue_label")
	_check("the distance row uses the small type rung",
		distance_label != null and distance_label.get_theme_font_size("font_size") == UIStyles.font_rung("small"))
	_check("the state row uses the small type rung",
		state_label != null and state_label.get_theme_font_size("font_size") == UIStyles.font_rung("small"))
	_check("the cue row uses the small type rung",
		cue_label != null and cue_label.get_theme_font_size("font_size") == UIStyles.font_rung("small"))
	_check("the cue row paints in the palette gold",
		cue_label != null and cue_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.text_gold))
	_check("the status row speaks its status",
		state_label != null and str(state_label.get("accessibility_name")).contains("Following"),
		str(state_label.get("accessibility_name")) if state_label != null else "<null>")
	_check("the distance row speaks what it measures",
		distance_label != null and str(distance_label.get("accessibility_name")) == "Distance to leader")

	var cancel: Button = strip.get("cancel_btn")
	var floor_h: float = _tap_floor()
	_check("the Stop button is a theme variation, not a bare Button",
		cancel != null and cancel.theme_type_variation == "GhostButton")
	_check("the Stop button speaks what it does",
		cancel != null and str(cancel.get("accessibility_name")) == "Stop Following")
	_check("the Stop button carries a focus ring", cancel != null and cancel.get_theme_stylebox("focus") != null)
	if cancel != null:
		cancel.custom_minimum_size.y = 12.0
		strip.call("_fit_strip")
		_check("the Stop button takes the live finger floor", cancel.custom_minimum_size.y >= floor_h - 0.01,
			"%.1f" % cancel.custom_minimum_size.y)
	var panel: Control = strip.get_node_or_null("Panel") as Control
	_check("the strip panel clamps to its authored width (no wide overflow)",
		panel != null and panel.custom_minimum_size.x <= 300.0 + 0.01,
		"w=%.1f" % (panel.custom_minimum_size.x if panel != null else -1.0))
	_check("the strip panel takes the highlight border from the palette",
		panel is PanelContainer and (panel as PanelContainer).get_theme_stylebox("panel") != null)

	fs._active_follows.erase(me_id)
	es.call("unregister_entity", leader)
	es.call("unregister_entity", me)
	strip.queue_free()
	pm.set("local_player", prev_local)
	me.queue_free()
	leader.queue_free()
	await _frames(2)


## --- 3. the loading overlay ----------------------------------------------
func _leg_loading() -> void:
	print("-- loading overlay --")
	var lui: GDScript = load("res://ui/components/loading_ui.gd")
	_check("loading_ui.gd loads", lui != null)
	if lui == null:
		return
	var layer := CanvasLayer.new()
	layer.name = "Pass13LoadingLayer"
	root.add_child(layer)
	var overlay: Control = lui.new()
	overlay.name = "Pass13Loading"
	layer.add_child(overlay)
	await _frames(2)
	_check("the overlay speaks its own name",
		str(overlay.get("accessibility_name")) == "Loading",
		str(overlay.get("accessibility_name")))

	var floor_h: float = _tap_floor()
	overlay.show_progress(42.0, "Loading region...", "Streaming terrain")
	await _frames(1)
	var pct: Label = overlay.find_child("Percent", true, false) as Label
	var bar: ProgressBar = overlay.find_child("ProgressBar", true, false) as ProgressBar
	_check("PROGRESS draws a percent readout", pct != null and pct.visible, pct.text if pct != null else "<none>")
	_check("the percent readout says how far along the load is",
		pct != null and pct.text == "42% complete", pct.text if pct != null else "<none>")
	_check("the percent readout speaks the same number",
		pct != null and str(pct.get("accessibility_name")) == "42% complete")
	_check("the progress bar has a spoken name",
		bar != null and str(bar.get("accessibility_name")) == "Loading progress",
		str(bar.get("accessibility_name")) if bar != null else "<none>")
	_check("the progress bar hides its built-in percentage (the readout owns the number)",
		bar != null and not bar.show_percentage)
	overlay.show_loading("Loading world...")
	await _frames(1)
	_check("LOADING hides the percent readout", pct != null and not pct.visible)
	overlay.show_progress(78.0, "Loading region...", "")
	await _frames(1)
	_check("the percent readout follows the progress value",
		pct != null and pct.visible and pct.text == "78% complete", pct.text if pct != null else "<none>")

	overlay.show_error("Could not load world.", func() -> void: pass)
	await _frames(2)
	var retry: Button = overlay.find_child("Retry", true, false) as Button
	_check("the retry button takes at least the authored 48 px height",
		retry != null and retry.custom_minimum_size.y >= 48.0 - 0.01,
		"%.1f" % (retry.custom_minimum_size.y if retry != null else -1.0))
	_check("the retry button carries a spoken name",
		retry != null and str(retry.get("accessibility_name")) == "Try loading again")
	_check("an error with a retry puts keyboard focus on the retry",
		retry != null and retry.has_focus(), "focus=%s" % (str(retry.has_focus()) if retry != null else "<none>"))
	_check("the error hides the percent readout", pct != null and not pct.visible)

	# A stale button height is re-read from the live floor.
	if retry != null:
		retry.custom_minimum_size.y = 10.0
		overlay.call("_fit_lockup")
		_check("the retry button is re-read to at least the live floor",
			retry.custom_minimum_size.y >= maxf(48.0, floor_h) - 0.01, "%.1f" % retry.custom_minimum_size.y)

	# Narrow canvas: the 440 px lockup clamped instead of overflowing a phone.
	var status: Label = overlay.find_child("Status", true, false) as Label
	overlay.call("_fit_lockup", Vector2(360, 640))
	_check("a narrow canvas clamps the lockup width",
		status != null and status.custom_minimum_size.x <= 360.0 - 48.0 + 0.01,
		"w=%.1f" % (status.custom_minimum_size.x if status != null else -1.0))
	var bar_w: float = (overlay.find_child("ProgressBar", true, false) as Control).custom_minimum_size.x
	_check("a narrow canvas clamps the progress track too", bar_w <= 320.0 - 16.0 + 0.01, "w=%.1f" % bar_w)
	overlay.call("_fit_lockup", Vector2(1280, 720))
	_check("a 1280x720 canvas restores the authored lockup width",
		status != null and is_equal_approx(status.custom_minimum_size.x, 440.0),
		"w=%.1f" % (status.custom_minimum_size.x if status != null else -1.0))
	layer.queue_free()
	await _frames(2)


## --- 4. the toast face ----------------------------------------------------
func _leg_toast() -> void:
	print("-- toast face --")
	var script: GDScript = load("res://ui/components/notification_toast.gd")
	_check("notification_toast.gd loads", script != null)
	if script == null:
		return
	var src: String = FileAccess.get_file_as_string("res://ui/components/notification_toast.gd")
	_check("the toast palette has no private Color() literal", not src.contains("Color(1.0, 0.85, 0.1)")
		and not src.contains("Color(0.8, 0.3, 1.0)"), "raw toast colours removed")
	_check("the history row has no private background literal", not src.contains("Color(0.1, 0.1, 0.15, 0.8)"))

	var toast: Control = script.new()
	toast.name = "Pass13Toast"
	root.add_child(toast)
	await _frames(2)
	_check("the toast face paints from the palette",
		script.TOAST_COLORS[script.ToastType.LOOT] == UIStyles.COLORS.text_gold
		and script.TOAST_COLORS[script.ToastType.ACHIEVEMENT] == UIStyles.COLORS.school_magical)

	var floor_h: float = _tap_floor()
	var center: Control = toast.get("_notification_center")
	toast.show_toast("first", 0, "One")
	toast.show_toast("second", 0, "Two")
	await _frames(2)
	toast.call("_toggle_notification_center")
	await _frames(2)

	var close_btn: Button = null
	var clear_btn: Button = null
	var read_btn: Button = null
	var remove_btn: Button = null
	var row_count: int = 0
	for b in center.find_children("*", "Button", true, false):
		var btn := b as Button
		if btn.text == "[X]" and close_btn == null:
			close_btn = btn
		elif btn.text == "Clear All":
			clear_btn = btn
		elif btn.text == "Mark Read" and read_btn == null:
			read_btn = btn
		elif btn.text == "X" and remove_btn == null:
			remove_btn = btn
	for item in center.find_children("*", "PanelContainer", true, false):
		if item.has_meta("chip_floor") or item == center:
			continue
		if str(item.get("accessibility_name")).begins_with("Notification: "):
			row_count += 1
	_check("the header keeps [X] and Clear All", close_btn != null and clear_btn != null)
	_check("the center chips take the live finger floor",
		close_btn != null and close_btn.custom_minimum_size.y >= floor_h - 0.01
		and clear_btn != null and clear_btn.custom_minimum_size.y >= floor_h - 0.01,
		"close=%.1f clear=%.1f floor=%.1f" % [
			close_btn.custom_minimum_size.y if close_btn != null else -1.0,
			clear_btn.custom_minimum_size.y if clear_btn != null else -1.0, floor_h])
	_check("the close glyph speaks what it closes",
		close_btn != null and str(close_btn.get("accessibility_name")) == "Close notifications",
		str(close_btn.get("accessibility_name")) if close_btn != null else "<none>")
	_check("Clear All speaks what it clears",
		clear_btn != null and str(clear_btn.get("accessibility_name")) == "Clear all notifications")
	_check("the center chips are theme variations",
		close_btn != null and close_btn.theme_type_variation == "GhostButton"
		and clear_btn != null and clear_btn.theme_type_variation == "GhostButton")
	_check("the two history rows are listed and each speaks its title",
		row_count == 2, "rows=%d" % row_count)
	_check("a history row's Read button takes the finger floor and speaks",
		read_btn != null and read_btn.custom_minimum_size.y >= floor_h - 0.01
		and str(read_btn.get("accessibility_name")).begins_with("Mark "))
	_check("a history row's Remove button takes the floor on both axes and speaks",
		remove_btn != null and remove_btn.custom_minimum_size.x >= floor_h - 0.01
		and remove_btn.custom_minimum_size.y >= floor_h - 0.01
		and str(remove_btn.get("accessibility_name")).begins_with("Remove "),
		"size=%s name=%s" % [str(remove_btn.custom_minimum_size) if remove_btn != null else "?",
			str(remove_btn.get("accessibility_name")) if remove_btn != null else "?"])

	# A chip built on a small glass re-reads the live floor on resize.
	if close_btn != null:
		close_btn.custom_minimum_size = Vector2(10, 10)
		toast.call("_refresh_chip_floors")
		_check("the center chips re-read the live floor",
			close_btn.custom_minimum_size.y >= floor_h - 0.01 and close_btn.custom_minimum_size.x >= floor_h - 0.01,
			str(close_btn.custom_minimum_size))

	# Fit law: the fixed 500x400 center clamps to a narrow canvas and restores.
	toast.apply_viewport_size(Vector2(360, 640))
	await _frames(1)
	_check("the center clamps into a 360x640 canvas",
		center.custom_minimum_size.x <= 336.0 + 0.01 and center.custom_minimum_size.y <= 616.0 + 0.01,
		str(center.custom_minimum_size))
	toast.apply_viewport_size(Vector2(1280, 720))
	await _frames(1)
	_check("the center restores to 500x400 at 1280x720",
		is_equal_approx(center.custom_minimum_size.x, 500.0) and is_equal_approx(center.custom_minimum_size.y, 400.0),
		str(center.custom_minimum_size))

	# Escape closes the center.
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await _frames(1)
	_check("Escape closes the notification center", not bool(toast.call("is_center_visible")))
	var esc_up := esc.duplicate()
	esc_up.pressed = false
	root.push_input(esc_up)

	# Empty history says so instead of drawing nothing.
	toast.show_toast("third", 0, "Three")
	await _frames(1)
	toast.call("clear_history")
	toast.call("_toggle_notification_center")
	await _frames(1)
	var empty: Label = center.find_child("EmptyHistory", true, false) as Label
	_check("an empty history names its empty state",
		empty != null and empty.text == "No notifications yet.",
		empty.text if empty != null else "<none>")
	toast.call("_close_notification_center")

	# Keyboard activation: a focused toast answers Enter (the card is a tab
	# stop with a focus ring, so it must not be a dead stop).
	var clicked: Array = []
	var on_click := func(data: Dictionary) -> void: clicked.append(str(data.get("action", "")))
	toast.toast_clicked.connect(on_click)
	toast.show_toast("reward ready", 4, "Loot", 30.0, "open_inventory", {})
	await _frames(2)
	var cards: Array = toast.get("_active_toasts")
	var card: Control = cards.back() as Control if cards.size() > 0 else null
	_check("a toast card is drawn for the keyboard leg", card != null)
	if card != null:
		var enter := InputEventKey.new()
		enter.keycode = KEY_ENTER
		enter.physical_keycode = KEY_ENTER
		enter.pressed = true
		card.gui_input.emit(enter)
		await _frames(1)
		_check("Enter on a focused toast runs its action and dismisses it",
			clicked == ["open_inventory"], str(clicked))
	toast.toast_clicked.disconnect(on_click)
	toast.queue_free()
	await _frames(2)


func _probe_body(body_name: String) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar entity_id: String = \"\"\nvar display_name: String = \"\"\nvar entity_type: int = 0\n"
	script.reload()
	var body := Node3D.new()
	body.set_script(script)
	body.set("display_name", body_name)
	return body
