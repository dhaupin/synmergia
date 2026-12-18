## test_ferry_dock_panel - the Ferry Dock pane's own layout and skin law.
##
## The dock was last dressed by a light pass (autowrap labels on an authored
## width). A 1280x720 audit of the real pane (mounted under a CanvasLayer, the
## way MenuManager hosts it) found:
##
##   * every button was a raw Button with no theme variation and drew under
##     the 44 px tap floor -- Board, Skiff, Cycle and Wake Warp all wore the
##     plain form-field plate;
##   * the status row was a wrapping plain label with no ink state: a refusal
##     and a success looked the same, and the last answer stayed on screen
##     after a fresh open;
##   * the two empty states ("No ferry runs this shore." / "No scheduled
##     vessel calls at this dock.") returned early and left the Wake Warp row
##     and the wake ledger as the previous vessel had drawn them;
##   * the wake ledger read in primary ink like content instead of a caption,
##     and the clock line had no accent while the gates were open.
##
## This gate pins the fixes on the laws they read (tap_floor, the registered
## theme variations, the palette, the live region) and on the node paths
## probe_shipwreck_quay walks (Main/RouteRow, Main/BoardButton, Main/SkiffButton,
## Main/StatusRow).
## Run: bash scripts/godot_test_runner.sh test_ferry_dock_panel
extends SceneTree

const DOCK_UI := "res://ui/components/ferry_dock_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const UITheme := preload("res://core/ui/ui_theme.gd")
const PANEL_W: float = 440.0
const VID: String = "veh_haven_ferry"
const PIN: String = "waypoint_capitol_pier"
const TAP_FLOOR: float = 44.0
const ACTORS: Array = ["fdock_boarder", "fdock_greenhorn", "fdock_sailor"]

var _pass: int = 0
var _fail: int = 0
var _fs = null
var _dock = null


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _finish() -> void:
	# Leave the ledger and the clock as we found them.
	if _fs != null:
		_fs._clock_override = -1.0
		for actor in ACTORS:
			_fs.abandon_riding(str(actor))
			_fs._wake_ledger.erase(_fs._wake_key(str(actor), VID))
	print("")
	if _pass + _fail < 24:
		print("=== FERRY_DOCK_PANEL: only %d legs ran ===" % (_pass + _fail))
		quit(2)
		return
	print("FERRY_DOCK_PANEL: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


## Epoch days for a given hour of a Concord day (the service's own override).
func _clock_at(hour: float) -> float:
	return 100.0 + fposmod(hour, 24.0) / 24.0


## The first hour of the Haven Ferry's day whose schedule status is `want`.
## Scanned, not hard-coded: a schedule retune moves the hours, not the states.
func _hour_for_status(want: String) -> float:
	var h: float = 0.0
	while h < 24.0:
		_fs._clock_override = _clock_at(h)
		var st: Dictionary = _fs.route_status(VID)
		if str(st.get("status", "")) == want:
			return h
		h += 0.05
	return -1.0


func _label(node_name: String) -> Label:
	return _dock.get_panel().get_node_or_null("Main/" + node_name) as Label


func _button(node_name: String) -> Button:
	return _dock.get_panel().get_node_or_null("Main/" + node_name) as Button


func _ink(label: Label) -> Color:
	return label.get_theme_color("font_color") if label != null else Color.TRANSPARENT


func _run() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)

	_fs = root.get_node_or_null("FerryService")
	_check(_fs != null, "FerryService autoload is present")
	if _fs == null:
		_finish()
		return
	_fs.ensure_loaded()
	_check(_fs._ferries.has(VID), "the Haven Ferry is data truth", "ferries=%s" % str(_fs._ferries.keys()))
	if not _fs._ferries.has(VID):
		_finish()
		return
	for actor in ACTORS:
		_fs.abandon_riding(str(actor))
		_fs._wake_ledger.erase(_fs._wake_key(str(actor), VID))

	var script: Script = load(DOCK_UI)
	_check(script != null, "the Ferry Dock script loads")
	if script == null:
		_finish()
		return
	_dock = script.new()
	_dock.name = "FerryDockProbe"
	_dock.pin_gateway_id = PIN
	var layer := CanvasLayer.new()
	layer.name = "FerryDockProbeLayer"
	root.add_child(layer)
	layer.add_child(_dock)
	await _frames(2)

	var in_port_h: float = _hour_for_status("in_port")
	_check(in_port_h >= 0.0, "the schedule has an in-port hour", "hour=%.2f" % in_port_h)
	_fs._clock_override = _clock_at(in_port_h)
	_dock.open_for_player("fdock_boarder")
	await _frames(5)

	var board: PanelContainer = _dock.get_panel()
	_check(board != null, "the dock built its board")
	if board == null:
		_finish()
		return

	# --- A. the header and the seat ------------------------------------------
	var title := board.get_node_or_null("Main/Header/Title") as Label
	_check(title != null and title.text == "Ferry Dock" and title.theme_type_variation == "TitleLabel",
		"A -- the header carries the panel title",
		"text='%s' var='%s'" % [title.text if title != null else "n/a", str(title.theme_type_variation) if title != null else "n/a"])
	var close_btn := board.get_node_or_null("Main/Header/CloseButton") as Button
	_check(close_btn != null and String(close_btn.get("accessibility_name")) == "Close Ferry Dock",
		"A -- the close chip names the panel it closes",
		"name='%s'" % (String(close_btn.get("accessibility_name")) if close_btn != null else "n/a"))
	var canvas: Rect2 = root.get_visible_rect()
	var rect: Rect2 = board.get_global_rect()
	_check(rect.position.x > 1.0 and rect.position.y > 1.0
			and rect.end.x < canvas.size.x - 1.0 and rect.end.y < canvas.size.y - 1.0,
		"A -- the board sits inside the 1280x720 canvas with a margin", "board=%s" % str(rect))
	_check(rect.size.x <= PANEL_W + 0.5,
		"A -- the board holds its authored width", "w=%.1f max=%.1f" % [rect.size.x, PANEL_W])

	# --- B. the button families and the floor --------------------------------
	var families: Dictionary = {
		"BoardButton": "PrimaryButton",
		"SkiffButton": "GoldButton",
		"CycleButton": "GhostButton",
		"WakeWarpButton": "GhostButton",
	}
	var wrong_var: Array = []
	var under_floor: Array = []
	var no_name: Array = []
	var no_clip: Array = []
	for node_name in families.keys():
		var btn := _button(str(node_name))
		if btn == null:
			under_floor.append(str(node_name) + ":missing")
			continue
		if btn.theme_type_variation != str(families[node_name]):
			wrong_var.append("%s=%s" % [str(node_name), str(btn.theme_type_variation)])
		if btn.custom_minimum_size.y < TAP_FLOOR or btn.custom_minimum_size.y < UIStyles.tap_floor():
			under_floor.append("%s=%.0f" % [str(node_name), btn.custom_minimum_size.y])
		if String(btn.get("accessibility_name")).strip_edges() == "":
			no_name.append(str(node_name))
		if not btn.clip_text or btn.text_overrun_behavior != TextServer.OVERRUN_TRIM_ELLIPSIS:
			no_clip.append(str(node_name))
	_check(wrong_var.is_empty(),
		"B -- Board is green, the skiff charter is gold, the switch and wake warp are ghost",
		"wrong=%s" % str(wrong_var))
	_check(under_floor.is_empty(),
		"B -- every dock button stands at the tap floor", "short=%s" % str(under_floor))
	_check(no_name.is_empty(), "B -- every dock button carries a spoken name", "missing=%s" % str(no_name))
	_check(no_clip.is_empty(), "B -- every dock button elides instead of widening the board", "bad=%s" % str(no_clip))

	var route := _label("RouteRow")
	var clock_row := _label("ClockRow")
	var wake_row := _label("WakeRow")
	var status_row := _label("StatusRow")
	_check(route != null and route.text.contains("Haven Ferry") and route.text.contains("cast-offs a day"),
		"B -- the route row names the line it fronts", "text='%s'" % (route.text if route != null else "n/a"))
	_check(wake_row != null and wake_row.theme_type_variation == "CaptionLabel",
		"B -- the wake ledger reads as a muted caption",
		"var='%s'" % (str(wake_row.theme_type_variation) if wake_row != null else "n/a"))
	_check(status_row != null and status_row.autowrap_mode == TextServer.AUTOWRAP_OFF
			and status_row.clip_text and status_row.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"B -- the status row is one elided line, not a wrapping paragraph")
	_check(status_row != null and not status_row.visible and _dock.status_line() == "",
		"B -- a quiet dock shows no status line", "visible=%s" % str(status_row.visible if status_row != null else "n/a"))
	_check(status_row != null and status_row.get("accessibility_live") != null,
		"B -- the status row is a live region")

	# --- C. the line switch ---------------------------------------------------
	var cycle := _button("CycleButton")
	_check(cycle != null and cycle.visible and cycle.text.contains("Pans Runner"),
		"C -- the capitol pier offers the second caller on the switch row",
		"vis=%s text='%s'" % [str(cycle.visible) if cycle != null else "n/a", cycle.text if cycle != null else "n/a"])
	_check(cycle != null and cycle.tooltip_text != "",
		"C -- the switch row says what the press does", "tip='%s'" % (cycle.tooltip_text if cycle != null else "n/a"))

	# --- D. the boarding window: accent clock, green board, success ink ------
	var boarding_h: float = _hour_for_status("boarding")
	_check(boarding_h >= 0.0, "D -- the schedule has a boarding hour", "hour=%.2f" % boarding_h)
	_fs._clock_override = _clock_at(boarding_h)
	_dock.refresh()
	await _frames(2)
	_check(clock_row != null and clock_row.text == "The gates are open -- casting off now."
			and _ink(clock_row) == UIStyles.COLORS.accent_gold,
		"D -- the open gate draws the accent-gold clock", "text='%s' ink=%s" % [
			clock_row.text if clock_row != null else "n/a", str(_ink(clock_row))])
	var board_btn := _button("BoardButton")
	_check(board_btn != null and board_btn.visible and board_btn.text == "Board the Haven Ferry (free)",
		"D -- inside the window the green board button stands and names the boat",
		"vis=%s text='%s'" % [str(board_btn.visible) if board_btn != null else "n/a", board_btn.text if board_btn != null else "n/a"])
	if board_btn != null:
		board_btn.pressed.emit()
		await _frames(3)
	_check(_fs._manifests[VID].has("fdock_boarder"),
		"D -- the UI board press rides the same manifest gate")
	_check(_dock.status_line() == "Boards are taken. The deck is yours until cast-off."
			and _ink(status_row) == UIStyles.COLORS.success and status_row.visible,
		"D -- a boarding answer speaks in the success ink",
		"line='%s' ink=%s" % [_dock.status_line(), str(_ink(status_row))])

	# --- E. at sea: plain clock, no board button ------------------------------
	var sea_h: float = _hour_for_status("at_sea")
	_check(sea_h >= 0.0, "E -- the schedule has an at-sea hour", "hour=%.2f" % sea_h)
	_fs._clock_override = _clock_at(sea_h)
	_dock._player_id = "fdock_greenhorn"
	_dock.refresh()
	await _frames(2)
	_check(clock_row != null and clock_row.text == "She is at sea. The skiff can run."
			and _ink(clock_row) == UIStyles.COLORS.text_primary,
		"E -- an at-sea clock reads in primary ink", "text='%s'" % (clock_row.text if clock_row != null else "n/a"))
	_check(board_btn != null and not board_btn.visible and _button("SkiffButton").visible,
		"E -- at sea the board button lies down and the skiff stands")

	# --- F. the wake refusal, then a fresh open clears it ---------------------
	_dock._on_skiff_pressed()
	await _frames(3)
	_check(_dock.status_line().contains("wake") and _ink(status_row) == UIStyles.COLORS.error
			and status_row.visible,
		"F -- a no-wake skiff refusal is spoken in the error ink",
		"line='%s' ink=%s" % [_dock.status_line(), str(_ink(status_row))])
	_check(status_row.tooltip_text == _dock.status_line(),
		"F -- the elided status carries its whole sentence in the tooltip")
	_dock.close()
	await _frames(2)
	_dock.open_for_player("fdock_greenhorn")
	await _frames(3)
	_check(_dock.status_line() == "" and not status_row.visible,
		"F -- a fresh open starts quiet (the old answer is cleared)")

	# --- G. the wake warp row --------------------------------------------------
	_fs._clock_override = _clock_at(in_port_h)
	_dock.refresh()
	await _frames(2)
	var warp := _button("WakeWarpButton")
	_check(warp != null and warp.visible and warp.disabled and warp.text.contains("0/3"),
		"G -- a stranger reads the crossing count on a locked warp row",
		"vis=%s dis=%s text='%s'" % [str(warp.visible) if warp != null else "n/a",
			str(warp.disabled) if warp != null else "n/a", warp.text if warp != null else "n/a"])
	_check(warp != null and warp.tooltip_text.contains("3"),
		"G -- the locked warp row says how many rides unlock it", "tip='%s'" % (warp.tooltip_text if warp != null else "n/a"))

	var sailor := "fdock_sailor"
	_fs._wake_ledger[_fs._wake_key(sailor, VID)] = 3
	_dock._player_id = sailor
	_dock.refresh()
	await _frames(2)
	_check(wake_row != null and wake_row.text == "Your crossings: 3", "G -- the wake ledger reads the sailor's own count",
		"text='%s'" % (wake_row.text if wake_row != null else "n/a"))
	_check(warp != null and warp.visible and not warp.disabled
			and warp.text.begins_with("Wake Warp to ") and warp.text.contains("the sea keeps count"),
		"G -- a sailor's warp row names the far port and unlocks", "text='%s' dis=%s" % [
			warp.text if warp != null else "n/a", str(warp.disabled) if warp != null else "n/a"])
	if warp != null and not warp.disabled:
		warp.pressed.emit()
		await _frames(3)
	_check(_dock.status_line().begins_with("The wake carries you across to ")
			and _ink(status_row) == UIStyles.COLORS.success,
		"G -- the warp press answers on the success line",
		"line='%s'" % _dock.status_line())

	# --- H. the switch press swaps the line and back ---------------------------
	_dock._on_cycle_pressed()
	await _frames(2)
	_check(route != null and route.text.contains("Pans Runner"),
		"H -- the switch press fronts the second line", "text='%s'" % (route.text if route != null else "n/a"))
	_dock._on_cycle_pressed()
	await _frames(2)
	_check(route != null and route.text.contains("Haven Ferry"),
		"H -- the second press fronts the first line again", "text='%s'" % (route.text if route != null else "n/a"))

	# --- I. the empty states hide every stale row ------------------------------
	var saved: Dictionary = _fs._ferries.duplicate()
	_fs._ferries.clear()
	_dock.refresh()
	await _frames(2)
	_check(route != null and route.text == "No scheduled vessel calls at this dock."
			and clock_row.text == "Check back when a line is posted."
			and _ink(clock_row) == UIStyles.COLORS.text_secondary,
		"I -- no vessel reads as one honest line and a muted next line",
		"route='%s' clock='%s' ink=%s" % [route.text if route != null else "n/a",
			clock_row.text if clock_row != null else "n/a", str(_ink(clock_row))])
	var stale: Array = []
	for node_name in ["BoardButton", "SkiffButton", "CycleButton", "WakeWarpButton"]:
		var btn := _button(str(node_name))
		if btn != null and btn.visible:
			stale.append(str(node_name))
	_check(stale.is_empty() and wake_row != null and not wake_row.visible,
		"I -- no scheduled vessel hides every action row and the wake ledger", "stale=%s" % str(stale))
	for key in saved.keys():
		_fs._ferries[key] = saved[key]

	# No ferry service at all (removed for the length of one synchronous read).
	root.remove_child(_fs)
	_dock.refresh()
	_check(route != null and route.text == "No ferry runs this shore."
			and clock_row.text == "The dock is dark."
			and _ink(clock_row) == UIStyles.COLORS.text_secondary,
		"I -- no service reads as one honest line and a muted dark dock",
		"route='%s' clock='%s'" % [route.text if route != null else "n/a", clock_row.text if clock_row != null else "n/a"])
	stale.clear()
	for node_name in ["BoardButton", "SkiffButton", "CycleButton", "WakeWarpButton"]:
		var btn := _button(str(node_name))
		if btn != null and btn.visible:
			stale.append(str(node_name))
	_check(stale.is_empty(), "I -- no service hides every action row", "stale=%s" % str(stale))
	root.add_child(_fs)
	_dock.refresh()
	await _frames(3)
	_check(route != null and route.text.contains("Haven Ferry") and wake_row != null and wake_row.visible,
		"I -- the dock recovers when the service returns", "route='%s'" % (route.text if route != null else "n/a"))

	_finish()
