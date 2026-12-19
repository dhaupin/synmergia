## test_ui_runtime_pass14 - AAA UI pass 14 gate.
##
## Two next wins over every surface:
##   * LOBBY: the last stock TabContainer and the last stock SpinBoxes are gone.
##     The four tabs are the shared TabBar row (TabButton stops, one exclusive
##     ButtonGroup) over a page host, and the LFG level range uses the shared
##     QuantityStepper with its own spoken words and a min<=max clamp.
##   * RUNTIME: a surface that is idle does not process, and a visible one does
##     not rewrite theme colours or labels every frame. LoadingUI paints only
##     from its setters, FollowManager writes only a changed distance/cue,
##     ReportDialog's cooldown has its own clock, MenuCenter and ScrollFrame
##     re-solve from layout signals instead of `_process`, and Bank / Smithy /
##     Academy / Shop / Dialog proximity watchdogs arm on open and stop on
##     close. TooltipManager and the HUD widgets follow the same law.
##
## Run: godot --headless --path game --script res://tests/test_ui_runtime_pass14.gd
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const QuantityStepper := preload("res://ui/components/quantity_stepper.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, name: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path)


## The body of a `func name(...)` in a script, up to the next top-level `func`.
func _func_body(src: String, header: String) -> String:
	var at := src.find(header)
	if at < 0:
		return ""
	var rest := src.substr(at + header.length())
	var nl := rest.find("\n")
	if nl < 0:
		return ""
	rest = rest.substr(nl + 1)
	var lines := rest.split("\n")
	var out: Array[String] = []
	for line in lines:
		if line.begins_with("func ") or line.begins_with("static func "):
			break
		out.append(line)
	return "\n".join(out)


func _run() -> void:
	await _test_lobby_surface()
	await _test_source_laws()
	await _test_loading_process()
	await _test_follow_process()
	await _test_tooltip_process()
	await _test_proximity_panels()
	await _test_report_cooldown()
	await _test_menu_center()
	await _test_scroll_frame()
	await _test_sky_and_respawn()
	print("ui_runtime_pass14: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


# ---------------------------------------------------------------------------
# 1. Lobby: shared tab row, shared steppers
# ---------------------------------------------------------------------------

func _test_lobby_surface() -> void:
	var script: Script = load("res://ui/components/lobby_ui.gd")
	var ui = script.new()
	root.add_child(ui)
	await _frames(3)
	ui.open("")
	await _frames(3)

	_check(ui.find_children("*", "TabContainer", true, false).is_empty(),
		"the lobby mounts no stock TabContainer")
	_check(ui.find_children("*", "SpinBox", true, false).is_empty(),
		"the lobby mounts no stock SpinBox")

	var tab_bar = ui.get_node_or_null("Panel/Main/TabBar") as HBoxContainer
	_check(tab_bar != null, "the lobby carries the shared TabBar row")
	if tab_bar != null:
		var stops_ok := tab_bar.get_child_count() == 4
		var group: ButtonGroup = null
		for i in range(tab_bar.get_child_count()):
			var stop := tab_bar.get_child(i) as Button
			if stop == null or String(stop.theme_type_variation) != "TabButton" or not stop.toggle_mode:
				stops_ok = false
				continue
			if group == null:
				group = stop.button_group
			elif stop.button_group != group:
				stops_ok = false
		_check(stops_ok and group != null and not group.allow_unpress,
			"four exclusive TabButton stops share one ButtonGroup")
		var pages = ui.get_node_or_null("Panel/Main/Pages")
		var shown := 0
		if pages != null:
			for i in range(pages.get_child_count()):
				if (pages.get_child(i) as Control).visible:
					shown += 1
		_check(pages != null and pages.get_child_count() == 4 and shown == 1,
			"one page host holds four pages and shows exactly one", "shown=%d" % shown)
		if tab_bar.get_child_count() > 2 and pages != null:
			(tab_bar.get_child(2) as Button).pressed.emit()
			await _frames(1)
			_check((pages.get_child(2) as Control).visible
					and not (pages.get_child(0) as Control).visible
					and (tab_bar.get_child(2) as Button).button_pressed,
				"pressing LFG shows its page and lights its stop")
			(tab_bar.get_child(0) as Button).pressed.emit()
			await _frames(1)

	var lmin = ui.get("_lfg_min")
	var lmax = ui.get("_lfg_max")
	_check(lmin is QuantityStepper and lmax is QuantityStepper,
		"the LFG level range uses the shared QuantityStepper")
	if lmin is QuantityStepper and lmax is QuantityStepper:
		var tap: float = UIStyles.tap_floor()
		_check(lmin.custom_minimum_size.y >= tap and lmax.custom_minimum_size.y >= tap,
			"both level steppers meet the live tap floor")
		var fewer_min := lmin.get_node_or_null("FewerStop") as Button
		var more_min := lmin.get_node_or_null("MoreStop") as Button
		_check(fewer_min != null and String(fewer_min.get("accessibility_name")) == "Lower minimum level"
				and more_min != null and String(more_min.get("accessibility_name")) == "Raise minimum level",
			"the minimum stepper speaks level words on both stops")
		var min_value := lmin.find_child("Quantity", true, false) as Label
		_check(min_value != null and String(min_value.get("accessibility_name")) == "Minimum level: 1",
			"the minimum value speaks Minimum level: N",
			String(min_value.get("accessibility_name")) if min_value != null else "<none>")
		var max_value := lmax.find_child("Quantity", true, false) as Label
		_check(max_value != null and String(max_value.get("accessibility_name")) == "Maximum level: 999",
			"the maximum value speaks Maximum level: N",
			String(max_value.get("accessibility_name")) if max_value != null else "<none>")
		if more_min != null and fewer_min != null:
			more_min.pressed.emit()
			_check(lmin.value == 2, "the minimum stepper's + moves the number", str(lmin.value))
			fewer_min.pressed.emit()
			_check(lmin.value == 1, "the minimum stepper's - moves it back", str(lmin.value))
		lmin.value = 50
		lmax.value = 50
		lmin.value = 70
		_check(lmax.value == 70 and lmin.value == 70,
			"raising the minimum above the maximum raises the maximum", "%d..%d" % [lmin.value, lmax.value])
		lmax.value = 40
		_check(lmin.value == 40 and lmax.value == 40,
			"lowering the maximum below the minimum lowers the minimum", "%d..%d" % [lmin.value, lmax.value])

	ui.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 2. Source laws: stock controls and per-frame paint are gone
# ---------------------------------------------------------------------------

func _test_source_laws() -> void:
	var bad_controls: Array[String] = []
	var per_frame_paint: Array[String] = []
	var files: Array[String] = []
	_collect_gd("res://ui", files)
	_collect_gd("res://core/admin", files)
	for path in files:
		var src := _read(path)
		for line in src.split("\n"):
			var trimmed: String = line.strip_edges()
			if trimmed.begins_with("#"):
				continue
			if trimmed.contains("SpinBox.new()") or trimmed.contains("TabContainer.new()"):
				bad_controls.append(path)
				break
	var loading_src := _read("res://ui/components/loading_ui.gd")
	var loading_process := _func_body(loading_src, "func _process(")
	if loading_process.contains("_update_display(") or loading_process.contains("add_theme_"):
		per_frame_paint.append("loading_ui._process")
	var follow_src := _read("res://ui/components/follow_manager.gd")
	var follow_process := _func_body(follow_src, "func _process(")
	# The follow strip may write a theme colour only behind its change guard.
	if (follow_process.contains("apply_accessibility(")
			or not follow_process.contains("warning != _distance_warning")
			or not follow_process.contains("next_words != _distance_words")
			or not follow_src.contains("words == _cue_words_shown")):
		per_frame_paint.append("follow_manager._process")
	_check(bad_controls.is_empty(), "no SpinBox.new() or TabContainer.new() remains under ui/",
		str(bad_controls))
	_check(per_frame_paint.is_empty(), "no per-frame theme or label paint in the loading strip or follow strip",
		str(per_frame_paint))


func _collect_gd(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file in dir.get_files():
		if file.ends_with(".gd"):
			out.append(dir_path.path_join(file))
	for sub in dir.get_directories():
		_collect_gd(dir_path.path_join(sub), out)


# ---------------------------------------------------------------------------
# 3. LoadingUI: idle stops, setters paint, animation never repaints chrome
# ---------------------------------------------------------------------------

func _test_loading_process() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Pass14LoadingLayer"
	root.add_child(layer)
	var overlay := LoadingUI.new()
	layer.add_child(overlay)
	await _frames(2)
	_check(not overlay.is_processing(), "a hidden LoadingUI does not process")
	overlay.show_loading("Loading world...")
	_check(overlay.is_processing(), "a spinning LoadingUI processes")
	var status := overlay.find_child("Status", true, false) as Label
	_check(status != null and status.text == "Loading world...", "show_loading paints the status")
	overlay.set_status("Loading shards...")
	_check(status != null and status.text == "Loading shards...", "set_status paints while visible")
	overlay.show_progress(70.0, "Loading shards...")
	var pct := overlay.find_child("Percent", true, false) as Label
	_check(pct != null and pct.visible and pct.text == "70% complete",
		"show_progress paints the percent readout", pct.text if pct != null else "<none>")
	overlay.set_progress(30.0)
	_check(pct != null and pct.text == "30% complete",
		"set_progress repaints the percent without a process tick", pct.text if pct != null else "<none>")
	overlay.show_error("Could not load.")
	_check(not overlay.is_processing(), "the error state does not keep an idle process")
	_check(status != null and status.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the error state takes the error ink")
	overlay.show_progress(40.0, "Loading...")
	_check(overlay.is_processing(), "progress resumes the animation loop")
	overlay.hide_loading()
	_check(not overlay.is_processing(), "hide_loading stops the animation loop")
	layer.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 4. FollowManager: hidden strip is idle
# ---------------------------------------------------------------------------

func _test_follow_process() -> void:
	var FollowScript: Script = load("res://ui/components/follow_manager.gd")
	var strip = FollowScript.new()
	root.add_child(strip)
	await _frames(2)
	_check(not strip.is_processing(), "a hidden FollowManager strip does not process")
	strip.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 5. TooltipManager: process only while a tooltip is up
# ---------------------------------------------------------------------------

func _test_tooltip_process() -> void:
	var script: Script = load("res://ui/components/tooltip_manager.gd")
	var tm = script.new()
	root.add_child(tm)
	await _frames(2)
	_check(not tm.is_processing(), "a hidden TooltipManager does not process")
	tm.show_item({"name": "Iron Sword", "rarity": "common", "type": "Weapon",
		"description": "A plain blade.", "stats": []}, null)
	_check(tm.is_processing(), "a shown tooltip processes for placement")
	tm.hide_tooltip()
	_check(not tm.is_processing(), "hide_tooltip stops placement processing")
	tm.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 6. Proximity panels: idle when closed, armed only by the proximity door
# ---------------------------------------------------------------------------

func _test_proximity_panels() -> void:
	for entry in [
		["bank", "res://ui/components/bank_ui.gd"],
		["blacksmith", "res://ui/components/blacksmith_ui.gd"],
		["skill_academy", "res://ui/components/skill_academy_ui.gd"],
		["dialog", "res://ui/components/dialog_ui.gd"],
	]:
		var script: Script = load(entry[1])
		if script == null:
			_check(false, "%s loads" % entry[0])
			continue
		var panel = script.new()
		root.add_child(panel)
		await _frames(2)
		_check(not panel.is_processing(), "%s panel is idle while closed" % entry[0])
		if entry[0] == "dialog":
			panel.set("_npc_position", Vector3(1.0, 0.0, 0.0))
			panel.call("_on_open")
			_check(panel.is_processing(), "dialog arms its walk-away watchdog on open")
			panel.call("_stand_down")
			_check(not panel.is_processing(), "dialog stops its watchdog when it stands down")
		else:
			panel.call("set_npc_proximity", Vector3(1.0, 2.0, 3.0))
			_check(panel.is_processing(), "%s arms its walk-away watchdog on proximity" % entry[0])
			await _frames(1)
			_check(not panel.is_processing() and not bool(panel.get("_proximity_enabled")),
				"%s disarms when the closed panel is seen hidden" % entry[0])
		panel.queue_free()
		await _frames(1)

	var shop_src := _read("res://ui/components/shop_ui.gd")
	_check(shop_src.contains("set_process(_proximity_enabled)")
			and shop_src.contains("set_process(false)"),
		"the shop arms its watchdog only through its open/close doors")


# ---------------------------------------------------------------------------
# 7. ReportDialog: cooldown runs on its own clock, stops at zero
# ---------------------------------------------------------------------------

func _test_report_cooldown() -> void:
	var script: Script = load("res://ui/player/report_dialog.gd")
	var dlg = script.new()
	root.add_child(dlg)
	await _frames(2)
	_check(not dlg.is_processing(), "the report dialog is idle with no cooldown")
	dlg.call("_start_cooldown")
	_check(dlg.is_processing(), "a started cooldown starts the clock")
	dlg.set("_submit_cooldown", 5.5)
	dlg.call("_process", 0.0)
	var label := dlg.find_child("CooldownLabel", true, false) as Label
	_check(label != null and label.text == "Cooldown: 5s", "cooldown paints the whole second",
		label.text if label != null else "<none>")
	var sec_after_first: int = int(dlg.get("_cooldown_shown_sec"))
	dlg.call("_process", 0.2)
	_check(int(dlg.get("_cooldown_shown_sec")) == sec_after_first and label != null and label.text == "Cooldown: 5s",
		"a frame inside the same second writes nothing")
	dlg.call("_process", 6.0)
	_check(not dlg.is_processing(), "the clock stops when the cooldown reaches zero")
	var submit := dlg.find_child("SubmitButton", true, false) as Button
	_check(submit != null and not submit.disabled and label != null and not label.visible,
		"the submit door returns and the cooldown line clears at zero")
	dlg.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 8. MenuCenter: layout signals, no per-frame process
# ---------------------------------------------------------------------------

func _test_menu_center() -> void:
	var script: Script = load("res://ui/menus/menu_center.gd")
	var center = script.new()
	center.size = Vector2(400, 300)
	root.add_child(center)
	await _frames(2)
	_check(not center.is_processing(), "MenuCenter does not process every frame")
	var child := Control.new()
	child.custom_minimum_size = Vector2(200, 100)
	center.add_child(child)
	await _frames(2)
	var first_pos := child.position
	_check(absf(first_pos.x - 100.0) <= 1.0 and absf(first_pos.y - 100.0) <= 1.0,
		"a new child is centred in the body from the layout signals",
		"pos=(%.1f,%.1f)" % [first_pos.x, first_pos.y])
	center.size = Vector2(300, 200)
	await _frames(2)
	var second_pos := child.position
	_check(absf(second_pos.x - 50.0) <= 1.0 and absf(second_pos.y - 50.0) <= 1.0,
		"a resize re-seats the child without a per-frame pass",
		"pos=(%.1f,%.1f)" % [second_pos.x, second_pos.y])
	child.custom_minimum_size = Vector2(200, 500)
	await _frames(2)
	center.scroll_vertical = 100
	await _frames(2)
	_check(absf(child.position.y + float(center.scroll_vertical)) <= 1.0,
		"scrolling a taller child keeps it in step with scroll_vertical",
		"child_y=%.1f scroll=%d" % [child.position.y, center.scroll_vertical])
	center.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 9. ScrollFrame: arrows react to scroll/size signals, not a poll
# ---------------------------------------------------------------------------

func _test_scroll_frame() -> void:
	var SF: Script = load("res://ui/components/scroll_frame.gd")
	var frame = SF.new()
	root.add_child(frame)
	await _frames(2)
	_check(not frame.is_processing(), "ScrollFrame does not process every frame")
	var tall := VBoxContainer.new()
	for i in range(60):
		var lbl := Label.new()
		lbl.text = "row %d" % i
		lbl.custom_minimum_size.y = 24
		tall.add_child(lbl)
	frame.set_content(tall)
	await _frames(4)
	var scroll = frame.get_node_or_null("Scroll")
	var up_btn: Button = null
	var down_btn: Button = null
	for k in frame.get_children():
		if k is Button:
			if str(k.text) == "^":
				up_btn = k
			elif str(k.text) == "v":
				down_btn = k
	_check(scroll != null and up_btn != null and down_btn != null, "ScrollFrame builds its body and two hint arrows")
	_check(down_btn != null and down_btn.visible and up_btn != null and not up_btn.visible,
		"an overflowing body hints down and hides up at the top")
	if scroll != null and up_btn != null:
		var vbar = scroll.get_v_scroll_bar()
		scroll.scroll_vertical = int(vbar.max_value * 0.5)
		await _frames(2)
		_check(scroll.scroll_vertical > 0 and up_btn.visible,
			"a scroll move flips the up hint on through the scrollbar signal")
		scroll.scroll_vertical = 0
		await _frames(2)
		_check(not up_btn.visible, "returning to the top hides the up hint again")
	frame.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# 10. SkyTotem and RespawnUI: hidden widgets do not process
# ---------------------------------------------------------------------------

func _test_sky_and_respawn() -> void:
	var totem_script: Script = load("res://ui/components/sky_totem.gd")
	var totem = totem_script.new()
	root.add_child(totem)
	await _frames(2)
	_check(not totem.is_processing(), "a hidden SkyTotem does not process")
	totem.show_window("mystery_the_first_vault")
	_check(totem.is_processing(), "an open sky window processes its countdown")
	totem.hide_window()
	_check(not totem.is_processing(), "closing the sky window stops the countdown process")

	var scene: PackedScene = load("res://ui/respawn/respawn_ui.tscn")
	if scene != null:
		var respawn = scene.instantiate()
		root.add_child(respawn)
		await _frames(2)
		_check(not respawn.is_processing(), "the hidden RespawnUI does not process")
		respawn.queue_free()
		await _frames(1)
	else:
		_check(false, "respawn_ui.tscn loads")
	totem.queue_free()
	await _frames(2)
