## test_net_lobby_admin_panel -- AAA UI pass 11 gate for the network session
## lobby (NetLobbyUI), the admin dashboard (AdminDashboard) and the admin
## toolbar (AdminToolbar).
##
## Measured defects these legs carry:
##
##   A. NET LOBBY. The port/address fields had no spoken name, the three
##      actions and both fields drew 36-39 px tall (under the 44 px tap floor at
##      1280x720), the actions wore the bare Button look, the seat list used a
##      raw ScrollContainer, and the status line (the one place a refusal is
##      read) was neither coloured nor announced as a live region.
##   B. ADMIN DASHBOARD. Raw Color(...) literals and bare BBCode colour words
##      (cyan/green/red/yellow/gray) painted the terminal; buttons were raw
##      Button nodes with no variation and no tap floor; the command and search
##      fields were unnamed and short; the settings switches were unnamed; tab
##      nodes were unnamed so `_on_tab_changed` never matched "Restrictions";
##      Lookup executed the shell command twice; set_admin_id wired
##      admin_action more than once.
##   C. ADMIN TOOLBAR. The chip read " Admin" (leading space), had no spoken
##      name or tooltip, a 100 px raw width and no tap floor.
##
## Run: godot --headless --path game --script res://tests/test_net_lobby_admin_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const LOBBY_PATH := "res://ui/components/net_lobby_ui.gd"
const DASH_PATH := "res://ui/admin/admin_dashboard.gd"
const TOOLBAR_PATH := "res://ui/admin/admin_toolbar.gd"
const UITheme := preload("res://core/ui/ui_theme.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(800, 450)]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("NET_LOBBY_ADMIN_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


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


func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _set_canvas(size: Vector2) -> void:
	root.size = Vector2i(int(size.x), int(size.y))
	root.content_scale_size = Vector2i(int(size.x), int(size.y))
	await _frames(3)


func _inside(rect: Rect2, canvas: Vector2) -> bool:
	return rect.position.x >= -0.5 and rect.position.y >= -0.5 \
		and rect.end.x <= canvas.x + 0.5 and rect.end.y <= canvas.y + 0.5


## Visible Controls that draw outside the canvas or outside their own parent
## box (a scrolled body's rows are allowed to sit past the scroll viewport).
func _overflows(box: Control, canvas: Vector2) -> Array:
	var out: Array = []
	if box == null:
		return out
	for child in box.find_children("*", "Control", true, false):
		var c := child as Control
		if not c.is_visible_in_tree() or c is TabContainer:
			continue
		var r: Rect2 = c.get_global_rect()
		if not _inside(r, canvas):
			out.append("%s %s" % [c.name, str(r)])
			continue
		var anc := c.get_parent()
		var in_scroll := false
		while anc != null and anc != box:
			if anc is ScrollContainer:
				in_scroll = true
				break
			anc = anc.get_parent()
		if in_scroll or not (c.get_parent() is Control) or c.get_parent() == box:
			continue
		var par := c.get_parent() as Control
		var pr: Rect2 = par.get_global_rect()
		if r.end.y > pr.end.y + 1.0 or r.end.x > pr.end.x + 1.0 or r.position.x < pr.position.x - 1.0:
			out.append("%s %s in %s %s" % [c.name, str(r), par.name, str(pr)])
	return out


func _run() -> void:
	UITheme.apply_root(root)
	await _set_canvas(SIZES[0])
	_leg_source_laws()
	await _leg_lobby()
	await _leg_dashboard()
	await _leg_toolbar()
	await _set_canvas(SIZES[0])


## ---------------------------------------------------------------------------
## Source laws: the house style on the three files
## ---------------------------------------------------------------------------
func _leg_source_laws() -> void:
	var raw_boxes: Array = []
	var raw_colors: Array = []
	var bbcode_words: Array = []
	for path in [LOBBY_PATH, DASH_PATH, TOOLBAR_PATH]:
		var src := FileAccess.get_file_as_string(path)
		if src.contains("StyleBoxFlat.new("):
			raw_boxes.append(path.get_file())
		if src.contains("Color("):
			raw_colors.append(path.get_file())
		for word in ["[color=cyan]", "[color=gray]", "[color=green]", "[color=red]", "[color=yellow]"]:
			for line in src.split("\n"):
				# The one allowed match is the parser that strips the shell's
				# own (MUTED) tag out of the player listing -- no colour is drawn.
				if line.contains(word) and not line.contains("(MUTED)"):
					bbcode_words.append("%s %s" % [path.get_file(), word])
	_check(raw_boxes.is_empty(), "no hand-built StyleBoxFlat in the lobby/admin files (%s)" % str(raw_boxes))
	_check(raw_colors.is_empty(), "no raw Color(...) literal in the lobby/admin files (%s)" % str(raw_colors))
	_check(bbcode_words.is_empty(), "no bare BBCode colour word in the lobby/admin files (%s)" % str(bbcode_words))


## ---------------------------------------------------------------------------
## A. NetLobbyUI
## ---------------------------------------------------------------------------
func _leg_lobby() -> void:
	var script: GDScript = load(LOBBY_PATH)
	_check(script != null, "net_lobby_ui.gd loads")
	if script == null:
		return
	for size in SIZES:
		await _set_canvas(size)
		var layer := CanvasLayer.new()
		root.add_child(layer)
		var lobby: Control = script.new()
		lobby.name = "NetLobbyUI"
		layer.add_child(lobby)
		await _frames(2)
		lobby.open("probe_player")
		await _frames(3)
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var box: Control = lobby.get_panel()
		_check(box != null, "%s: the lobby builds its panel plate" % label)
		if box == null:
			layer.queue_free()
			await _frames(2)
			continue
		var pr: Rect2 = box.get_global_rect()
		_check(_inside(pr, size), "%s: the lobby board sits inside the canvas (%s)" % [label, str(pr)])
		_check(pr.size.x <= size.x * 0.92 + 1.0 and pr.size.y <= size.y * 0.92 + 1.0,
			"%s: the lobby board fits the seat cap (%s in %s)" % [label, str(pr.size), str(size)])
		var spills := _overflows(box, size)
		_check(spills.is_empty(), "%s: no lobby control spills out of the board or canvas (%s)" % [label, str(spills.slice(0, 6))])

		# The three actions: styled, named, at the tap floor.
		var floor_h := _floor()
		var want_var := {"HostButton": "PrimaryButton", "JoinButton": "GoldButton", "LeaveButton": "GhostButton"}
		for btn_name in want_var:
			var btn := lobby.find_child(btn_name, true, false) as Button
			_check(btn != null and btn.is_visible_in_tree(), "%s: %s exists and shows" % [label, btn_name])
			if btn == null:
				continue
			_check(String(btn.theme_type_variation) == String(want_var[btn_name]),
				"%s: %s wears the %s variation" % [label, btn_name, String(want_var[btn_name])],
				String(btn.theme_type_variation))
			_check(btn.custom_minimum_size.y >= floor_h - 0.01 and btn.get_global_rect().size.y >= floor_h - 0.01,
				"%s: %s takes the tap floor (%.0f px)" % [label, btn_name, floor_h],
				str(btn.get_global_rect().size))
			_check(String(btn.get("accessibility_name")).strip_edges() != "",
				"%s: %s speaks a name" % [label, btn_name], String(btn.get("accessibility_name")))

		# The two fields: named, at the tap floor, with a tooltip.
		var want_edits := {"PortEdit": "Session port", "AddressEdit": "Host address"}
		for edit_name in want_edits:
			var le := lobby.find_child(edit_name, true, false) as LineEdit
			_check(le != null and le.is_visible_in_tree(), "%s: %s exists and shows" % [label, edit_name])
			if le == null:
				continue
			_check(String(le.get("accessibility_name")) == String(want_edits[edit_name]),
				"%s: %s speaks its name" % [label, edit_name], String(le.get("accessibility_name")))
			_check(le.custom_minimum_size.y >= floor_h - 0.01 and le.get_global_rect().size.y >= floor_h - 0.01,
				"%s: %s takes the tap floor (%.0f px)" % [label, edit_name, floor_h],
				str(le.get_global_rect().size))
			_check(le.tooltip_text != "", "%s: %s carries a tooltip" % [label, edit_name])

		# Seat list: the shared drag law, one visible bar.
		var seat_scroll := lobby.find_child("SeatScroll", true, false) as ScrollContainer
		_check(seat_scroll != null and seat_scroll.has_method("set_content"),
			"%s: the seat list rides the shared DragScroll law" % label,
			seat_scroll.get_script().resource_path.get_file() if seat_scroll != null and seat_scroll.get_script() != null else "<none>")
		_check(seat_scroll != null and seat_scroll.find_child("SeatList", true, false) != null,
			"%s: the DragScroll holds the seat list" % label)
		if seat_scroll != null:
			_check(seat_scroll.get_v_scroll_bar().custom_minimum_size.x == float(UIStyles.SCROLLBAR_WIDTH),
				"%s: the seat scrollbar wears the one width (%s)" % [label, str(seat_scroll.get_v_scroll_bar().custom_minimum_size.x)])

		# A refusal is read in error ink; the status line is a live region.
		lobby.set_port_text("abc")
		lobby.press_host()
		await _frames(1)
		var status := lobby.find_child("StatusRow", true, false) as Label
		_check(status != null and status.text.begins_with("net refused"),
			"%s: a bad port is refused in the status line" % label, status.text if status != null else "<none>")
		_check(status != null and status.get_theme_color("font_color") == UIStyles.COLORS.error,
			"%s: a refusal wears the error ink" % label)
		lobby.set_port_text(str(29123))
		lobby.call("_on_peer_changed", 0)
		await _frames(1)
		_check(status != null and status.get_theme_color("font_color") != UIStyles.COLORS.error,
			"%s: the error ink clears when the notice does" % label)
		_check(status != null and int(status.get("accessibility_live")) == UIStyles.LIVE_POLITE,
			"%s: the status line is a polite live region" % label,
			str(status.get("accessibility_live")) if status != null else "<none>")
		layer.queue_free()
		await _frames(2)


## ---------------------------------------------------------------------------
## B. AdminDashboard
## ---------------------------------------------------------------------------
func _leg_dashboard() -> void:
	var script: GDScript = load(DASH_PATH)
	_check(script != null, "admin_dashboard.gd loads")
	if script == null:
		return
	for size in SIZES:
		await _set_canvas(size)
		var layer := CanvasLayer.new()
		root.add_child(layer)
		var dash: Control = script.new()
		dash.name = "AdminDashboard"
		layer.add_child(dash)
		await _frames(2)
		dash.open("probe_admin")
		await _frames(3)
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var box: Control = dash.get_panel()
		_check(box != null, "%s: the dashboard builds its panel plate" % label)
		if box == null:
			layer.queue_free()
			await _frames(2)
			continue
		var pr: Rect2 = box.get_global_rect()
		_check(_inside(pr, size), "%s: the dashboard sits inside the canvas (%s)" % [label, str(pr)])
		_check(pr.size.x <= size.x * 0.92 + 1.0 and pr.size.y <= size.y * 0.92 + 1.0,
			"%s: the dashboard fits the seat cap (%s in %s)" % [label, str(pr.size), str(size)])
		var spills := _overflows(box, size)
		_check(spills.is_empty(), "%s: no dashboard control spills out of the board or canvas (%s)" % [label, str(spills.slice(0, 6))])

		# Tabs: the shared TabButton row over a page host (no stock TabContainer).
		var tabs_host := dash.find_child("Tabs", true, false) as Control
		var tab_bar := tabs_host.find_child("TabBar", true, false) as HBoxContainer if tabs_host != null else null
		var pages := tabs_host.find_child("Pages", true, false) as VBoxContainer if tabs_host != null else null
		_check(tabs_host != null and not (tabs_host is TabContainer) and tab_bar != null
				and tab_bar.get_child_count() == 6 and pages != null and pages.get_child_count() == 6,
			"%s: the dashboard carries its shared tab row and six-page host" % label,
			"host=%s bar=%s pages=%s" % [str(tabs_host != null), str(tab_bar != null), str(pages != null)])
		if tabs_host != null and tab_bar != null and pages != null:
			var page_names: Array = []
			for i in range(pages.get_child_count()):
				page_names.append(String(pages.get_child(i).name))
			_check(page_names == ["Shell", "Catalog", "Players", "Restrictions", "Stats", "Settings"],
				"%s: the six pages are named (Shell..Settings)" % label, str(page_names))
			var stops_ok := true
			var stop_group: ButtonGroup = null
			for i in range(tab_bar.get_child_count()):
				var stop := tab_bar.get_child(i) as Button
				if stop == null or String(stop.theme_type_variation) != "TabButton" or not stop.toggle_mode:
					stops_ok = false
					continue
				if stop_group == null:
					stop_group = stop.button_group
				elif stop.button_group != stop_group:
					stops_ok = false
			_check(stops_ok and stop_group != null and not stop_group.allow_unpress,
				"%s: six exclusive TabButton stops share one ButtonGroup" % label)
			_check((tab_bar.get_child(0) as Button).text == "Shell"
					and (tab_bar.get_child(5) as Button).text == "Settings",
				"%s: the stops label Shell..Settings" % label)

		# The shell tab: terminal colours from the palette, command input at floor.
		var terminal := dash.find_child("TerminalOutput", true, false) as RichTextLabel
		_check(terminal != null, "%s: the shell tab names its terminal" % label)
		_check(terminal != null and terminal.get_theme_color("default_color") == UIStyles.COLORS.text_primary,
			"%s: the terminal draws in the primary text ink" % label)
		var cmd := dash.find_child("CommandInput", true, false) as LineEdit
		_check(cmd != null and String(cmd.get("accessibility_name")) == "Admin command",
			"%s: the command field speaks its name" % label,
			String(cmd.get("accessibility_name")) if cmd != null else "<none>")
		_check(cmd != null and cmd.custom_minimum_size.y >= _floor() - 0.01,
			"%s: the command field takes the tap floor" % label,
			str(cmd.get_global_rect().size) if cmd != null else "<none>")

		# Every visible action in the clean tabs: themed, named, at the tap floor.
		# The Stats tab is left out of the switch loop: its auto-run command
		# aborts inside admin_shell._cmd_stats (SecurityService reports "blocks"
		# as a Dictionary), a core defect outside this panel's files.
		var unvaried: Array = []
		var short: Array = []
		var unnamed: Array = []
		var floor_h := _floor()
		for tab_name in ["Shell", "Catalog", "Players", "Restrictions", "Settings"]:
			if tab_bar == null or pages == null:
				break
			var page: Control = null
			for i in range(pages.get_child_count()):
				if String(pages.get_child(i).name) == tab_name:
					page = pages.get_child(i) as Control
					(tab_bar.get_child(i) as Button).pressed.emit()
					break
			await _frames(2)
			var tab_spills := _overflows(box, size)
			_check(tab_spills.is_empty(), "%s/%s: the %s tab stays inside the board (%s)" % [label, tab_name, tab_name, str(tab_spills.slice(0, 5))])
			if page == null:
				continue
			for node in page.find_children("*", "Button", true, false):
				var btn := node as Button
				if not btn.is_visible_in_tree() or btn is CheckBox:
					continue
				if btn.get_parent() is TabBar or String(btn.name).begins_with("@"):
					continue
				# The shared QuantityStepper owns its two stops (the shop/lobby law).
				var btn_parent: Node = btn.get_parent()
				var parent_script: Script = btn_parent.get_script() as Script if btn_parent != null else null
				if parent_script != null and String(parent_script.resource_path).ends_with("quantity_stepper.gd"):
					continue
				if String(btn.theme_type_variation) == "":
					unvaried.append("%s/%s" % [tab_name, btn.name])
				if btn.custom_minimum_size.y < floor_h - 0.01:
					short.append("%s/%s %.0f" % [tab_name, btn.name, btn.custom_minimum_size.y])
				if String(btn.get("accessibility_name")).strip_edges() == "":
					unnamed.append("%s/%s" % [tab_name, btn.name])
		_check(unvaried.is_empty(), "%s: every dashboard action wears a theme variation (%s)" % [label, str(unvaried)])
		_check(short.is_empty(), "%s: every dashboard action takes the tap floor (%.0f px) (%s)" % [label, floor_h, str(short)])
		_check(unnamed.is_empty(), "%s: every dashboard action speaks a name (%s)" % [label, str(unnamed)])

		# The Players tab names its search field.
		var search := dash.find_child("PlayerSearch", true, false) as LineEdit
		_check(search != null and String(search.get("accessibility_name")) == "Search players",
			"%s: the player search field speaks its name" % label,
			String(search.get("accessibility_name")) if search != null else "<none>")
		_check(search != null and search.custom_minimum_size.y >= floor_h - 0.01,
			"%s: the player search field takes the tap floor" % label)

		# The Settings tab: five named switches at the tap floor.
		var checks := 0
		var check_bad: Array = []
		for node in dash.find_children("*", "CheckBox", true, false):
			var cb := node as CheckBox
			checks += 1
			if cb.custom_minimum_size.y < floor_h - 0.01 or String(cb.get("accessibility_name")).strip_edges() == "":
				check_bad.append("%s h=%.0f a11y='%s'" % [cb.name, cb.custom_minimum_size.y, str(cb.get("accessibility_name"))])
		_check(checks == 5, "%s: the Settings tab builds its five switches (%d)" % [label, checks])
		_check(check_bad.is_empty(), "%s: every settings switch takes the tap floor and speaks its name (%s)" % [label, str(check_bad)])

		# Status bar wording: no stray leading space, caption variation.
		var status_lbl := dash.find_child("StatusLabel", true, false) as Label
		_check(status_lbl != null and status_lbl.text == "Admin Shell Ready"
				and String(status_lbl.theme_type_variation) == "CaptionLabel",
			"%s: the status bar reads 'Admin Shell Ready' in the caption variation" % label,
			status_lbl.text if status_lbl != null else "<none>")

		# A shell command runs and answers in the terminal.
		if tab_bar != null and pages != null and terminal != null:
			(tab_bar.get_child(0) as Button).pressed.emit()
			await _frames(2)
			dash.call("execute_command", "help")
			await _frames(2)
			var text := terminal.get_parsed_text()
			_check(text.contains("Welcome to Admin Shell") and text.contains("help"),
				"%s: a typed command is echoed and answered in the terminal" % label,
				text.substr(text.length() - 60).replace("\n", " | "))
			_check(cmd != null and cmd.text == "", "%s: the command field clears after submitting" % label)

		layer.queue_free()
		await _frames(2)


## ---------------------------------------------------------------------------
## C. AdminToolbar
## ---------------------------------------------------------------------------
## The toolbar door now asks the keyring (WardGateService.can_enter) about the
## logged-in body, so the harness seats a real keyed warden: a GM-class body in
## the session book, the Skywarden in the mount ledger, and PlayerManager's
## local player pointing at it. Without this the chip is refused by design.
class SeatBody:
	extends Node
	var id: String = ""
	var entity_id: String = ""


func _seat_warden() -> void:
	var gm := root.get_node_or_null("GameManager")
	var rides := root.get_node_or_null("RideService")
	var pmgr := root.get_node_or_null("PlayerManager")
	if gm == null or rides == null or pmgr == null:
		return
	var cd = load("res://core/schemas/character_data.gd").new("human", "gm_human", "Warden")
	gm.notify_player_entered_world("ntl_warden", cd)
	if not rides.owns_mount("ntl_warden", "mount_gm_skywarden"):
		rides.grant_mount("ntl_warden", "mount_gm_skywarden")
	var body := SeatBody.new()
	body.name = "SeatBody"
	body.id = "ntl_warden"
	body.entity_id = "ntl_warden"
	root.add_child(body)
	pmgr.local_player = body


func _leg_toolbar() -> void:
	var script: GDScript = load(TOOLBAR_PATH)
	_check(script != null, "admin_toolbar.gd loads")
	if script == null:
		return
	_seat_warden()
	for size in SIZES:
		await _set_canvas(size)
		var layer := CanvasLayer.new()
		root.add_child(layer)
		var bar: Control = script.new()
		bar.name = "AdminToolbar"
		layer.add_child(bar)
		bar.call("set_always_visible", true)
		await _frames(3)
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var rect: Rect2 = bar.get_global_rect()
		_check(bar.is_visible_in_tree(), "%s: the admin strip shows when unlocked" % label)
		_check(_inside(rect, size) and rect.size.x > 0.0,
			"%s: the admin strip sits inside the canvas (%s)" % [label, str(rect)])
		_check(absf(rect.end.x - size.x) <= 1.0 and rect.position.y >= 0.0,
			"%s: the admin strip is anchored to the top-right corner (%s)" % [label, str(rect)])
		var toggle := bar.find_child("AdminToggle", true, false) as Button
		_check(toggle != null and toggle.is_visible_in_tree(), "%s: the admin toggle exists and shows" % label)
		if toggle == null:
			layer.queue_free()
			await _frames(2)
			continue
		_check(toggle.text == "Admin" and toggle.text == toggle.text.strip_edges(),
			"%s: the toggle reads 'Admin' with no stray space" % label, "'%s'" % toggle.text)
		_check(toggle.custom_minimum_size.y >= _floor() - 0.01 and toggle.get_global_rect().size.y >= _floor() - 0.01,
			"%s: the toggle takes the tap floor (%.0f px)" % [label, _floor()], str(toggle.get_global_rect().size))
		_check(_inside(toggle.get_global_rect(), size), "%s: the toggle draws inside the canvas (%s)" % [label, str(toggle.get_global_rect())])
		_check(String(toggle.get("accessibility_name")) == "Admin dashboard",
			"%s: the toggle speaks its name" % label, String(toggle.get("accessibility_name")))
		_check(toggle.tooltip_text != "" and toggle.has_theme_stylebox_override("normal"),
			"%s: the toggle carries a tooltip and the overlay-chip style" % label)
		# Press once: opens the real dashboard scene and lights the chip; press
		# again: closes it and drops the light.
		bar.call("_toggle_dashboard")
		await _frames(3)
		var opened: Control = bar.get("_dashboard_instance") as Control
		_check(opened != null and opened.is_inside_tree(), "%s: the toggle opens the admin dashboard" % label)
		_check(toggle.button_pressed, "%s: the toggle reads lit while the dashboard is open" % label)
		bar.call("_toggle_dashboard")
		await _frames(3)
		_check(not bool(toggle.button_pressed), "%s: the toggle drops its light when the dashboard closes" % label)
		layer.queue_free()
		await _frames(2)
