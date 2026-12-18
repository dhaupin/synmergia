## test_channel_settings_panel - the Channel Settings pane reaches the shared law.
##
## The pass-8 review of the channel-mute board found five things off at 1280x720:
##
##   * the pane never seated itself: its 400x608 plate drew at the glass corner
##     (rect (0,0)) instead of centred in the canvas;
##   * every Mute button drew 39 px tall, under the 44 px tap floor, and the
##     button switched from the default Button to GhostButton the moment a
##     channel was muted (two families for one row verb);
##   * every row button said only "Mute", so a screen reader heard the same
##     verb twelve times with no channel name;
##   * the state word painted a private colour override and the hint was a
##     default-size muted label; neither wore the theme's label variations;
##   * the no-chat-service state was a lone warning line, not the shared empty
##     card every other board shows.
##
## The gate builds the REAL pane against the REAL ChatService, drives a real
## toggle and reads the labels, sizes and names the player actually gets.
## Run: bash scripts/godot_test_runner.sh test_channel_settings_panel
extends SceneTree

const CHANNEL_UI := "res://ui/components/channel_settings_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _chat: Node = null
var _changed: int = 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("CHANNEL_SETTINGS_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)
	_chat = root.get_node_or_null("ChatService")
	_check("ChatService autoload is present", _chat != null)
	if _chat == null:
		return
	var script: Script = load(CHANNEL_UI)
	_check("the Channel Settings pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)
	_ui.settings_changed.connect(func() -> void: _changed += 1)
	_ui.open("")
	await _frames(4)

	await _leg_seat_and_title()
	await _leg_rows()
	await _leg_hint()
	await _leg_toggle()
	_leg_empty_card()

	# Cleanup: leave every probe channel unmuted.
	_chat.set_channel_muted("", _chat.Channel.TRADE, false)
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _rows() -> Array:
	var rows: Array = []
	var box: Node = _ui.get_node_or_null("Panel/Main/ChannelRows")
	if box == null:
		return rows
	for child in box.get_children():
		if child is HBoxContainer:
			rows.append(child)
	return rows


func _row_for(label: String) -> HBoxContainer:
	for row in _rows():
		var nm := row.get_node_or_null("RowName") as Label
		if nm != null and nm.text == label:
			return row
	return null


func _leg_seat_and_title() -> void:
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	_check("the pane builds its standard Panel shell", panel != null)
	if panel == null:
		return
	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var rect: Rect2 = panel.get_global_rect()
	_check("the board sits inside the 1280x720 canvas",
		canvas.encloses(rect), "rect=%s" % str(rect))
	_check("the board is centred in the canvas (it used to draw at (0,0))",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	var title := _ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check("the header reads 'Channel Settings' in the TitleLabel variation",
		title != null and title.text == "Channel Settings"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	_check("the header carries the close (X) chip",
		_ui.get_node_or_null("Panel/Main/Header/CloseButton") != null)
	var spoken: String = str(panel.get("accessibility_name"))
	_check("the board speaks its own title", spoken == "Channel Settings", spoken)


func _leg_rows() -> void:
	var rows := _rows()
	_check("every chat channel has a row (eleven toggles plus the System line)",
		rows.size() == 12, "rows=%d" % rows.size())
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var short: Array = []
	var wrong_var: Array = []
	var unnamed: Array = []
	var duplicates: Array = []
	var seen_names: Dictionary = {}
	var state_overridden: Array = []
	var bad_state_var: Array = []
	var outside: Array = []
	var panel := _ui.get_node("Panel") as PanelContainer
	var board: Rect2 = panel.get_global_rect()
	for row in rows:
		var nm := row.get_node_or_null("RowName") as Label
		var st := row.get_node_or_null("RowState") as Label
		if st == null or String(st.theme_type_variation) != "CaptionLabel" \
				or st.has_theme_color_override("font_color"):
			bad_state_var.append(str(row.name))
		var btn := row.get_node_or_null("RowButton") as Button
		if btn == null:
			continue
		if btn.size.y < floor_h - 0.01 or btn.custom_minimum_size.y < floor_h - 0.01:
			short.append("%s=%.1f" % [str(nm.text if nm != null else row.name), btn.size.y])
		if String(btn.theme_type_variation) != "GhostButton":
			wrong_var.append("%s=%s" % [str(btn.text), String(btn.theme_type_variation)])
		var acc := str(btn.get("accessibility_name"))
		var label_text := str(nm.text) if nm != null else ""
		if acc == "" or acc == btn.text or not acc.contains(label_text):
			unnamed.append("%s='%s'" % [str(btn.text), acc])
		if seen_names.has(acc):
			duplicates.append(acc)
		seen_names[acc] = true
		if btn.tooltip_text == "":
			unnamed.append("%s(tooltip)" % label_text)
		if not board.grow(1.0).encloses(btn.get_global_rect()):
			outside.append(label_text)
		if st != null and st.has_theme_color_override("font_color"):
			state_overridden.append(str(row.name))
	_check("every Mute verb reaches the tap floor (%.0f px)" % floor_h,
		short.is_empty() and rows.size() > 0, "short=%s" % str(short))
	_check("every row verb wears the GhostButton family in its idle state",
		wrong_var.is_empty(), "wrong=%s" % str(wrong_var))
	_check("every row verb is named for its channel and carries a tooltip",
		unnamed.is_empty(), "bad=%s" % str(unnamed))
	_check("no two row verbs share a spoken name", duplicates.is_empty(),
		str(duplicates))
	_check("every row verb sits inside the board", outside.is_empty(), str(outside))
	_check("the state word wears the CaptionLabel variation, not a private colour",
		bad_state_var.is_empty(), str(bad_state_var))
	_check("no state label carries a private font colour override",
		state_overridden.is_empty(), str(state_overridden))

	# The protected System line: state word, no button, same column pad.
	var sys_row := _row_for("System (always shown)")
	_check("the System line has a protected row with no mute verb",
		sys_row != null and sys_row.get_node_or_null("RowButton") == null
			and sys_row.get_node_or_null("RowPad") != null)
	if sys_row != null:
		var sys_state := sys_row.get_node_or_null("RowState") as Label
		_check("the System line reads 'protected'",
			sys_state != null and sys_state.text == "protected",
			sys_state.text if sys_state != null else "<no state>")


func _leg_hint() -> void:
	var hint := _ui.get_node_or_null("Panel/Main/Hint") as Label
	_check("the hint line exists", hint != null)
	if hint == null:
		return
	_check("the hint wears the CaptionLabel variation and no private colour",
		String(hint.theme_type_variation) == "CaptionLabel"
			and not hint.has_theme_color_override("font_color"),
		String(hint.theme_type_variation))
	_check("the hint carries the full sentence in its tooltip",
		hint.text == _ui.HINT_TEXT and hint.tooltip_text == _ui.HINT_TEXT,
		hint.text)
	_check("the hint stays one ellipsis-trimmed line",
		hint.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and hint.get_line_count() <= 1,
		"lines=%d" % hint.get_line_count())
	var panel := _ui.get_node("Panel") as PanelContainer
	_check("the hint sits inside the board", panel.get_global_rect().grow(1.0).encloses(hint.get_global_rect()),
		"hint=%s board=%s" % [str(hint.get_global_rect()), str(panel.get_global_rect())])


func _leg_toggle() -> void:
	var trade: int = _chat.Channel.TRADE
	_chat.set_channel_muted("", trade, false)
	_ui._refresh()
	await _frames(2)
	var before_changed := _changed
	_ui._on_toggle_pressed(trade, true)
	await _frames(2)
	_check("the toggle writes the service truth", bool(_chat.is_channel_muted("", trade)))
	_check("the toggle announces the change on its own signal", _changed == before_changed + 1,
		"changed=%d" % (_changed - before_changed))
	var muted_row := _row_for("Trade")
	_check("the Trade row says 'hidden' once muted",
		muted_row != null and (muted_row.get_node_or_null("RowState") as Label).text == "hidden")
	if muted_row != null:
		var btn := muted_row.get_node_or_null("RowButton") as Button
		_check("the muted row's verb reads 'Unmute' and keeps the GhostButton family",
			btn != null and btn.text == "Unmute"
				and String(btn.theme_type_variation) == "GhostButton",
			btn.text if btn != null else "<no button>")
		_check("the muted row's verb is spoken as 'Unmute Trade' with a tooltip",
			btn != null and str(btn.get("accessibility_name")) == "Unmute Trade"
				and btn.tooltip_text == "Show Trade lines in your view again.",
			(str(btn.get("accessibility_name")) + " / " + btn.tooltip_text) if btn != null else "<no button>")
		var floor_h: float = maxf(36.0, UIStyles.tap_floor())
		_check("the rebuilt muted verb still reaches the tap floor",
			btn != null and btn.size.y >= floor_h - 0.01,
			"%.1f" % (btn.size.y if btn != null else -1.0))
	_ui._on_toggle_pressed(trade, false)
	await _frames(2)
	var shown_row := _row_for("Trade")
	_check("unmuting restores the 'shown' state and the 'Mute' verb",
		shown_row != null
			and (shown_row.get_node_or_null("RowState") as Label).text == "shown"
			and (shown_row.get_node_or_null("RowButton") as Button).text == "Mute")


func _leg_empty_card() -> void:
	var card: CenterContainer = _ui._make_empty_card("Channels unavailable", "No chat service is running.")
	_check("the empty state is a centred card", card != null and card is CenterContainer)
	if card == null:
		return
	var title := card.find_child("EmptyTitle", true, false) as Label
	var hint := card.find_child("EmptyHint", true, false) as Label
	_check("the empty card has a gold TitleLabel heading",
		title != null and title.text == "Channels unavailable"
			and String(title.theme_type_variation) == "TitleLabel")
	_check("the empty card has a CaptionLabel hint with no private colour",
		hint != null and hint.text == "No chat service is running."
			and String(hint.theme_type_variation) == "CaptionLabel"
			and not hint.has_theme_color_override("font_color"))


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
