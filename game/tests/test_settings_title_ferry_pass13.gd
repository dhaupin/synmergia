## test_settings_title_ferry_pass13.gd - AAA UI pass 13 gates for the Settings
## panel, the Titles pane and the Ferry Dock.
##
## What is pinned, each fail-first on the tree that shipped it:
##
##   1 STALE TAP FLOORS. The Titles slot buttons and the four Ferry Dock
##     buttons read UIStyles.tap_floor() once at build. A small portrait glass
##     left 113 px controls on a 1280x720 canvas (the same defect the combat
##     HUD and Journal closed). Both panes now re-read the live floor on open
##     and on window resize.
##   2 TOGGLE ROWS HAD NO STATE WORD. A CheckButton's knob is not a value; the
##     Settings toggles (and chat-channel toggles) now end in an On/Off readout
##     painted with the success/muted ink, kept in step with the switch.
##   3 SECTION HEADINGS READ AS ROW LABELS. Settings section headings sat at
##     the body rung; they now wear the gold label rung the Market, Titles and
##     Blacksmith headings use.
##   4 TABS SAID NOTHING ON HOVER. Each Settings tab now carries a tooltip and
##     an accessible description naming the tab it opens.
##   5 TITLES DID NOT SAY WHAT WAS WORN. The unlocked list now carries a Worn
##     badge on each equipped title (prefix / suffix / both) and a count beside
##     the heading.
##   6 THE DOCK HAD NO SECTION CHROME. The dock now opens with the gold
##     label-rung heading and a label-rung route line, and the clock/wake
##     lines carry their full sentence on hover.
##
## Run: godot --headless --path game --script res://tests/test_settings_title_ferry_pass13.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const TitleData := preload("res://core/schemas/title_data.gd")
const SETTINGS_PANEL := "res://ui/components/settings_panel.gd"
const TITLE_UI := "res://ui/components/title_ui.gd"
const FERRY_UI := "res://ui/components/ferry_dock_ui.gd"
const UITheme := preload("res://core/ui/ui_theme.gd")
const STALE_PORTRAIT_FLOOR := 112.6
const TITLE_PID := "p13_stf_player"
const DOCK_ACTOR := "p13_stf_boarder"
const DOCK_VID := "veh_haven_ferry"
const DOCK_PIN := "waypoint_capitol_pier"

var _pass: int = 0
var _fail: int = 0
var _pc: Node = null
var _titles: Node = null
var _ferry: Node = null
var _layer: CanvasLayer = null
var _theme_before: Theme = null
var _size_before: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("SETTINGS_TITLE_FERRY_PASS13: %d passed, %d failed" % [_pass, _fail])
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


func _desc(control: Control) -> String:
	if control != null and "accessibility_description" in control:
		return str(control.get("accessibility_description"))
	return ""


func _run() -> void:
	_pc = root.get_node_or_null("PlayerConfig")
	_titles = root.get_node_or_null("TitleService")
	_ferry = root.get_node_or_null("FerryService")
	_check("the settings, title and ferry services mount",
		_pc != null and _titles != null and _ferry != null)
	if _pc == null or _titles == null or _ferry == null:
		return
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_layer = CanvasLayer.new()
	_layer.name = "Pass13Layer"
	root.add_child(_layer)
	await process_frame

	await _leg_settings()
	await _leg_titles()
	await _leg_ferry()

	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await process_frame


# == Settings ===============================================================

func _leg_settings() -> void:
	var script: Script = load(SETTINGS_PANEL)
	_check("the Settings panel script loads", script != null)
	if script == null:
		return
	var pane: Node = script.new()
	pane.name = "SettingsPass13"
	_layer.add_child(pane)
	await _frames(3)

	var old_vsync: Variant = _pc.get_account_setting("vsync_enabled", true)
	var old_channels: Variant = _pc.get_account_setting("channel_toggles", {})

	# 2. toggle rows say On/Off, in the success/muted ink, and follow the switch.
	var controls: Dictionary = pane.get("_setting_controls")
	var info: Dictionary = controls.get("vsync_enabled", {})
	var toggle: CheckButton = info.get("control") as CheckButton
	var state_label: Label = info.get("value_label") as Label
	_check("toggle -- the VSync row draws its On/Off readout",
		toggle != null and state_label != null and state_label.name == "ToggleValue",
		state_label.text if state_label != null else "<missing>")
	if toggle != null and state_label != null:
		toggle.button_pressed = false
		await process_frame
		_check("toggle -- turning it off paints 'Off' in the muted ink",
			state_label.text == "Off" and state_label.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"text='%s'" % state_label.text)
		_check("toggle -- the readout is right-aligned and at the caption rung",
			state_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT
				and state_label.get_theme_font_size("font_size") == UIStyles.font_rung("caption"),
			"size=%d" % state_label.get_theme_font_size("font_size"))
		toggle.button_pressed = true
		await process_frame
		_check("toggle -- turning it back on paints 'On' in the success ink",
			state_label.text == "On" and state_label.get_theme_color("font_color") == UIStyles.COLORS.success,
			"text='%s'" % state_label.text)
		_check("toggle -- the switch stays at the live tap floor row",
			(toggle.get_parent() as Control).custom_minimum_size.y >= maxf(36.0, UIStyles.tap_floor()) - 0.01,
			"row min=%.1f" % (toggle.get_parent() as Control).custom_minimum_size.y)

	# Channel toggles (Social tab) carry the same readout and stay in step.
	var channel_toggles: Dictionary = pane.get("_channel_controls")
	var party_toggle: CheckButton = channel_toggles.get("party") as CheckButton
	_check("channel toggle -- the Social tab builds its channel rows", party_toggle != null)
	if party_toggle != null:
		var chan_row: Node = party_toggle.get_parent()
		var chan_state: Label = chan_row.find_child("ToggleValue", true, false) as Label
		_check("channel toggle -- the row carries the On/Off readout", chan_state != null,
			chan_state.text if chan_state != null else "<missing>")
		if chan_state != null:
			var before_text: String = chan_state.text
			party_toggle.button_pressed = not party_toggle.button_pressed
			await process_frame
			var want: String = "Off" if not party_toggle.button_pressed else "On"
			_check("channel toggle -- flipping the switch updates the readout",
				chan_state.text == want and chan_state.text != before_text,
				"%s -> %s" % [before_text, chan_state.text])
			var stored: Variant = _pc.get_account_setting("channel_toggles", {})
			_check("channel toggle -- the flip is written to channel_toggles",
				stored is Dictionary and bool((stored as Dictionary).get("party", true)) == party_toggle.button_pressed,
				str(stored))
			party_toggle.button_pressed = before_text == "On"
			await process_frame

	# 3. section headings wear the gold label rung.
	var graphics: Node = pane.get("_category_containers").get(0)
	var display_heading: Label = _first_label(graphics, "Display")
	_check("heading -- 'Display' is the gold label rung",
		display_heading != null
			and display_heading.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and display_heading.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"size=%s" % (str(display_heading.get_theme_font_size("font_size")) if display_heading != null else "n/a"))

	# 4. every tab names what it opens, on hover and to AT.
	var tab_row: Node = pane.get_node_or_null("Panel/Main/TabBar/TabBar")
	_check("tabs -- the tab row exists", tab_row != null)
	if tab_row != null:
		var cats: Array = pane.get("_category_containers").values()
		var missing_tip: Array = []
		var missing_desc: Array = []
		var widths: Array = []
		var i: int = 0
		for child in tab_row.get_children():
			if child is Button:
				var btn := child as Button
				if btn.tooltip_text == "":
					missing_tip.append(btn.text)
				if _desc(btn) == "":
					missing_desc.append(btn.text)
				var font: Font = btn.get_theme_font("font")
				var fs: int = btn.get_theme_font_size("font_size")
				var text_w: float = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if font != null else 0.0
				widths.append("%s text=%.0f btn=%.0f min=%.0f" % [btn.text, text_w, btn.size.x, btn.custom_minimum_size.x])
				i += 1
		_check("tabs -- every tab carries a tooltip", missing_tip.is_empty(), ", ".join(missing_tip))
		_check("tabs -- every tab carries an accessible description", missing_desc.is_empty(), ", ".join(missing_desc))
		_check("tabs -- one tab per category container", i == cats.size(), "%d tabs / %d containers" % [i, cats.size()])
		print("    [tab widths] %s" % " | ".join(widths))

	# Fit at 1280x720: the plate stays inside the canvas.
	var plate: Control = pane.get_panel() as Control
	var canvas := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	_check("fit -- the Settings plate sits inside the canvas",
		plate != null and canvas.encloses(plate.get_global_rect()),
		str(plate.get_global_rect()) if plate != null else "n/a")

	# restore what the leg touched
	_pc.set_account_setting("vsync_enabled", old_vsync, false)
	_pc.set_account_setting("channel_toggles", old_channels, false)
	pane.queue_free()
	await _frames(2)


func _first_label(page: Node, text: String) -> Label:
	for node in page.find_children("*", "Label", true, false):
		var label := node as Label
		if label != null and label.text == text:
			return label
	return null


# == Titles ================================================================

func _cleanup_titles() -> void:
	var stored: Dictionary = _titles.get("_player_titles")
	stored.erase(TITLE_PID)
	_titles.call("_persist_player_titles", TITLE_PID)


func _leg_titles() -> void:
	_cleanup_titles()
	var script: Script = load(TITLE_UI)
	_check("the Titles pane script loads", script != null)
	if script == null:
		return
	var pane: Node = script.new()
	pane.name = "TitlesPass13"
	_layer.add_child(pane)
	await _frames(2)
	pane.open(TITLE_PID)
	await _frames(4)

	var floor_h: float = maxf(36.0, UIStyles.tap_floor())

	# 5. the count caption beside the heading (empty roster first).
	var count: Label = pane.find_child("TitlesCount", true, false) as Label
	_check("count -- the list heading carries a count caption", count != null,
		count.text if count != null else "<missing>")
	var total: int = (_titles.call("get_all_titles") as Array).size()
	if count != null:
		_check("count -- an empty roster reads '0 of N unlocked'",
			count.text == "0 of %d unlocked" % total, count.text)
		_check("count -- the caption is the caption variation at the caption rung",
			String(count.theme_type_variation) == "CaptionLabel"
				and count.get_theme_font_size("font_size") == UIStyles.font_rung("caption"),
			"var='%s'" % String(count.theme_type_variation))

	var unlocked1: bool = bool(_titles.call("unlock", TITLE_PID, "explorer"))
	var unlocked2: bool = bool(_titles.call("unlock", TITLE_PID, "first_blood"))
	_check("unlock -- two probe titles are unlocked through TitleService", unlocked1 and unlocked2)
	pane.call("_refresh")
	await _frames(3)
	count = pane.find_child("TitlesCount", true, false) as Label
	if count != null:
		_check("count -- two unlocked reads '2 of N unlocked'",
			count.text == "2 of %d unlocked" % total, count.text)

	# No badge before anything is worn.
	var explorer_row: Node = pane.find_child("TitleRow_explorer", true, false)
	var blood_row: Node = pane.find_child("TitleRow_first_blood", true, false)
	_check("worn -- both unlocked rows are drawn", explorer_row != null and blood_row != null)
	if explorer_row == null or blood_row == null:
		_cleanup_titles()
		pane.queue_free()
		await _frames(2)
		return
	var explorer_badge: Label = explorer_row.find_child("WornBadge", true, false) as Label
	var blood_badge: Label = blood_row.find_child("WornBadge", true, false) as Label
	_check("worn -- an unworn title shows no Worn badge",
		explorer_badge != null and not explorer_badge.visible,
		"vis=%s" % (str(explorer_badge.visible) if explorer_badge != null else "n/a"))

	# Equip as prefix: the Explorer badge appears in the success ink.
	pane.call("_equip_title", "explorer", "prefix")
	await _frames(3)
	explorer_row = pane.find_child("TitleRow_explorer", true, false)
	explorer_badge = explorer_row.find_child("WornBadge", true, false) as Label if explorer_row != null else null
	_check("worn -- equipping Explorer as prefix marks its row",
		explorer_badge != null and explorer_badge.visible
			and explorer_badge.text == "Worn as prefix"
			and explorer_badge.get_theme_color("font_color") == UIStyles.COLORS.success,
		explorer_badge.text if explorer_badge != null else "<missing>")
	blood_row = pane.find_child("TitleRow_first_blood", true, false)
	blood_badge = blood_row.find_child("WornBadge", true, false) as Label if blood_row != null else null
	_check("worn -- the other row stays unmarked",
		blood_badge != null and not blood_badge.visible)

	# Both slots on one title read "Worn as prefix and suffix".
	pane.call("_equip_title", "explorer", "suffix")
	await _frames(3)
	explorer_row = pane.find_child("TitleRow_explorer", true, false)
	explorer_badge = explorer_row.find_child("WornBadge", true, false) as Label if explorer_row != null else null
	_check("worn -- both slots on one title read 'Worn as prefix and suffix'",
		explorer_badge != null and explorer_badge.visible
			and explorer_badge.text == "Worn as prefix and suffix",
		explorer_badge.text if explorer_badge != null else "<missing>")

	# The static caption is one owner, with a negative control.
	var ex := TitleData.new()
	ex.id = "explorer"
	var fb := TitleData.new()
	fb.id = "first_blood"
	_check("worn -- the caption helper names each slot and nothing for a stranger",
		script._worn_caption(ex, ex, ex) == "Worn as prefix and suffix"
			and script._worn_caption(ex, ex, fb) == "Worn as prefix"
			and script._worn_caption(fb, ex, null) == ""
			and script._worn_caption(ex, null, ex) == "Worn as suffix")

	# Fit with the longest badge showing.
	var plate: Control = pane.get_panel() as Control
	var main_box: Control = pane.find_child("Main", true, false) as Control
	var box_style: StyleBox = plate.get_theme_stylebox("panel") if plate != null else null
	var pad := Vector2.ZERO
	if box_style != null:
		pad = Vector2(box_style.content_margin_left + box_style.content_margin_right,
			box_style.content_margin_top + box_style.content_margin_bottom)
	var content_min: Vector2 = (main_box.get_combined_minimum_size() if main_box != null else Vector2.ZERO) + pad
	_check("fit -- the Titles content minimum fits the 800x450 floor's 92% clamp",
		content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
		"content min=%s floor=(736, 414)" % str(content_min))

	# 1. stale tap floor on the slot buttons and the list rows returns live.
	var prefix_color: Button = pane.find_child("PrefixColorBtn", true, false) as Button
	var prefix_unequip: Button = pane.find_child("PrefixUnequipBtn", true, false) as Button
	var equip_explorer: Button = explorer_row.find_child("Equip_explorer", true, false) as Button if explorer_row != null else null
	_check("floor -- the slot and row buttons exist to re-measure",
		prefix_color != null and prefix_unequip != null and equip_explorer != null)
	if prefix_color != null and prefix_unequip != null and equip_explorer != null:
		prefix_color.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
		prefix_unequip.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
		equip_explorer.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
		var vp := pane.get_viewport()
		_check("floor -- the Titles pane listens for the window's resize to re-read its floor",
			vp != null and vp.size_changed.is_connected(Callable(pane, "_refresh_floor_sizes")))
		pane.call("_refresh_floor_sizes")
		_check("floor -- a stale 113 px floor returns to the live floor on the slot buttons",
			absf(prefix_color.custom_minimum_size.y - floor_h) <= 0.5
				and absf(prefix_unequip.custom_minimum_size.y - floor_h) <= 0.5,
			"color=%.1f unequip=%.1f want=%.1f" % [prefix_color.custom_minimum_size.y,
				prefix_unequip.custom_minimum_size.y, floor_h])
		equip_explorer = pane.find_child("Equip_explorer", true, false) as Button
		if equip_explorer != null:
			equip_explorer.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
		pane.call("_refresh_floor_sizes")
		equip_explorer = pane.find_child("Equip_explorer", true, false) as Button
		_check("floor -- the list row's Equip button returns to the live floor too",
			equip_explorer != null and absf(equip_explorer.custom_minimum_size.y - floor_h) <= 0.5,
			"equip=%.1f want=%.1f" % [equip_explorer.custom_minimum_size.y if equip_explorer != null else -1.0, floor_h])

	_cleanup_titles()
	pane.queue_free()
	await _frames(2)


# == Ferry Dock ============================================================

func _clock_at(hour: float) -> float:
	return 100.0 + fposmod(hour, 24.0) / 24.0


func _hour_for(want: String) -> float:
	var h: float = 0.0
	while h < 24.0:
		_ferry._clock_override = _clock_at(h)
		var st: Dictionary = _ferry.route_status(DOCK_VID)
		if str(st.get("status", "")) == want:
			return h
		h += 0.05
	return -1.0


func _leg_ferry() -> void:
	_ferry.ensure_loaded()
	_check("ferry -- the Haven Ferry route is data truth", _ferry._ferries.has(DOCK_VID))
	if not _ferry._ferries.has(DOCK_VID):
		return
	_ferry.abandon_riding(DOCK_ACTOR)
	_ferry._wake_ledger.erase(_ferry._wake_key(DOCK_ACTOR, DOCK_VID))
	var board_h: float = _hour_for("boarding")
	_check("ferry -- the schedule has a boarding hour", board_h >= 0.0, "hour=%.2f" % board_h)
	_ferry._clock_override = _clock_at(board_h if board_h >= 0.0 else 0.0)

	var script: Script = load(FERRY_UI)
	_check("the Ferry Dock script loads", script != null)
	if script == null:
		_ferry._clock_override = -1.0
		return
	var dock: Node = script.new()
	dock.name = "FerryDockPass13"
	dock.pin_gateway_id = DOCK_PIN
	_layer.add_child(dock)
	await _frames(2)
	dock.open_for_player(DOCK_ACTOR)
	await _frames(5)

	var board: PanelContainer = dock.get_panel()
	_check("dock -- the board built", board != null)
	if board == null:
		_ferry._clock_override = -1.0
		return
	var floor_h: float = maxf(44.0, UIStyles.tap_floor())

	# 6. the dock opens with the gold label-rung heading and the route line.
	var heading: Label = board.get_node_or_null("Main/BoardHeading") as Label
	_check("dock -- the board opens with the 'Sailing Board' heading",
		heading != null and heading.text == "Sailing Board"
			and heading.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and heading.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		heading.text if heading != null else "<missing>")
	# The heading previews the line it fronts, so it is never a bare ornament.
	var route: Label = board.get_node_or_null("Main/RouteRow") as Label
	var clock_row: Label = board.get_node_or_null("Main/ClockRow") as Label
	var wake_row: Label = board.get_node_or_null("Main/WakeRow") as Label
	_check("dock -- the heading previews the line it fronts",
		heading != null and route != null and heading.tooltip_text == route.text
			and route.text != "",
		"heading tip='%s'" % (heading.tooltip_text if heading != null else "n/a"))
	_check("dock -- the route line keeps its whole text on hover",
		route != null and route.tooltip_text == route.text and route.text != "",
		route.text if route != null else "<missing>")
	_check("dock -- the clock and wake lines carry their whole text on hover",
		clock_row != null and clock_row.tooltip_text == clock_row.text
			and wake_row != null and wake_row.tooltip_text == wake_row.text,
		"clock='%s' wake='%s'" % [clock_row.tooltip_text if clock_row != null else "n/a",
			wake_row.tooltip_text if wake_row != null else "n/a"])

	# 1. stale tap floor on all four dock buttons returns to the live floor.
	var buttons: Array = []
	for node_name in ["BoardButton", "SkiffButton", "CycleButton", "WakeWarpButton"]:
		var btn: Button = board.get_node_or_null("Main/" + str(node_name)) as Button
		if btn != null:
			btn.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
			buttons.append(btn)
	_check("floor -- all four dock buttons exist to re-measure", buttons.size() == 4,
		str(buttons.size()))
	var vp := dock.get_viewport()
	_check("floor -- the Ferry Dock listens for the window's resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(dock, "_refresh_floor_sizes")))
	dock.call("_refresh_floor_sizes")
	var stale: Array = []
	for btn in buttons:
		if absf((btn as Button).custom_minimum_size.y - floor_h) > 0.5:
			stale.append("%s=%.1f" % [String((btn as Button).name), (btn as Button).custom_minimum_size.y])
	_check("floor -- a stale 113 px floor returns to the live floor on the dock buttons",
		stale.is_empty(), ", ".join(stale) if not stale.is_empty() else "all %.1f" % floor_h)

	# Fit: the full boarding state (all four buttons) stays inside the canvas
	# and its content minimum fits the 800x450 floor's 92% clamp.
	var rect: Rect2 = board.get_global_rect()
	var canvas: Rect2 = root.get_visible_rect()
	_check("fit -- the dock board sits inside the 1280x720 canvas with a margin",
		rect.position.x > 1.0 and rect.position.y > 1.0
			and rect.end.x < canvas.size.x - 1.0 and rect.end.y < canvas.size.y - 1.0,
		str(rect))
	var main_box: Control = board.get_node_or_null("Main") as Control
	var box_style: StyleBox = board.get_theme_stylebox("panel")
	var pad := Vector2.ZERO
	if box_style != null:
		pad = Vector2(box_style.content_margin_left + box_style.content_margin_right,
			box_style.content_margin_top + box_style.content_margin_bottom)
	var content_min: Vector2 = (main_box.get_combined_minimum_size() if main_box != null else Vector2.ZERO) + pad
	_check("fit -- the boarding-state content minimum fits the 800x450 floor's 92% clamp",
		content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
		"content min=%s floor=(736, 414)" % str(content_min))
	# An answer line is one more row: the full state still fits.
	dock.call("_show_status", "Charter refused: the sea keeps count of your crossings first.", false)
	await _frames(2)
	content_min = (main_box.get_combined_minimum_size() if main_box != null else Vector2.ZERO) + pad
	_check("fit -- the boarding state with an answer line still fits the 92% clamp",
		content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
		"content min=%s floor=(736, 414)" % str(content_min))
	dock.call("_show_status", "", true)
	await _frames(1)

	# The heading stays through the empty state (no stale ornament, no vanishing).
	var saved: Dictionary = _ferry._ferries.duplicate()
	_ferry._ferries.clear()
	dock.refresh()
	await _frames(2)
	heading = board.get_node_or_null("Main/BoardHeading") as Label
	_check("empty -- the heading stays over the honest empty line",
		heading != null and heading.visible
			and route != null and route.text == "No scheduled vessel calls at this dock.",
		route.text if route != null else "n/a")
	for key in saved.keys():
		_ferry._ferries[key] = saved[key]
	dock.refresh()
	await _frames(2)

	_ferry._clock_override = -1.0
	_ferry.abandon_riding(DOCK_ACTOR)
	_ferry._wake_ledger.erase(_ferry._wake_key(DOCK_ACTOR, DOCK_VID))
	dock.queue_free()
	await _frames(2)
