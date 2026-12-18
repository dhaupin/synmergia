## test_respawn_ignore_panel - the Ignore Book and the death screen reach the
## shared AAA laws (pass 9).
##
## Ignore Book (a UIPanel pane):
##   * the board seats itself centred inside 1280x720;
##   * the rows ride ONE DragScroll body (Panel/Main/RowsScroll/IgnoreRows);
##   * a count line (CaptionLabel, live region), an add row with a tap-floor
##     NameInput and a PrimaryButton "Ignore", a hint in CaptionLabel (one
##     ellipsized line, full sentence on hover);
##   * one CardPanel row per ignored player: the name (one ellipsized line) and
##     a tap-floor GhostButton "Unignore" whose spoken name names the player;
##   * the empty state is the shared centred card (TitleLabel + CaptionLabel);
##   * typing a name and pressing Ignore writes ChatService and the row shows;
##     pressing Unignore clears it and brings the empty card back.
##
## Death screen (res://ui/respawn/respawn_ui.tscn):
##   * title "YOU HAVE DIED" in the TitleLabel variation, a CaptionLabel
##     subtitle and ASCII key hints;
##   * the panel plate sits inside 1280x720 and clamps to the 92% box on
##     800x450, with the options scrolling instead of pushing the verbs off;
##   * Options ride one DragScroll body: the selected row wears GoldButton and
##     the "> " marker, the rest wear GhostButton; every row is a tap-floor
##     button with a spoken "Respawn: ..." name and a tooltip;
##   * "Respawn Now" is the PrimaryButton at the tap floor; pressing it emits
##     respawn_selected + respawn_skipped and hides the screen.
##
## Run: godot --headless --path game --script res://tests/test_respawn_ignore_panel.gd
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const IGNORE_UI := "res://ui/components/ignore_book_ui.gd"
const RESPAWN_UI := "res://ui/respawn/respawn_ui.gd"
const RESPAWN_SCENE := "res://ui/respawn/respawn_ui.tscn"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("RESPAWN_IGNORE_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)

	_source_laws()
	await _test_ignore_book()
	await _test_respawn()


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % what)
	else:
		_fail += 1
		print("  FAIL %s%s" % [what, (" (%s)" % detail) if detail != "" else ""])


func _is_ascii(text: String) -> bool:
	for i in range(text.length()):
		if text.unicode_at(i) > 127:
			return false
	return true


func _source_laws() -> void:
	var ignore_src := FileAccess.get_file_as_string("res://ui/components/ignore_book_ui.gd")
	var respawn_src := FileAccess.get_file_as_string("res://ui/respawn/respawn_ui.gd")
	_check("the ignore book source has no raw StyleBoxFlat.new()",
		not ignore_src.contains("StyleBoxFlat.new"))
	_check("the respawn screen source has no raw StyleBoxFlat.new()",
		not respawn_src.contains("StyleBoxFlat.new"))
	_check("the ignore book source is ASCII only", _is_ascii(ignore_src))
	_check("the respawn screen source is ASCII only", _is_ascii(respawn_src))


func _row_card(book: Node, target: String) -> PanelContainer:
	var box: Node = book.find_child("IgnoreRows", true, false)
	if box == null:
		return null
	for child in box.get_children():
		if child is PanelContainer and str(child.name) == "Row_%s" % target:
			return child
	return null


func _test_ignore_book() -> void:
	var chat: Node = root.get_node_or_null("ChatService")
	_check("ChatService autoload is present", chat != null)
	if chat == null:
		return
	# Known state: no probe rows left from an earlier run.
	for probe in ["Probe_Row_A", "Probe_Row_B"]:
		chat.unignore_player("", probe)

	var script: Script = load(IGNORE_UI)
	_check("the Ignore Book pane script loads", script != null)
	if script == null:
		return
	var book: Control = script.new()
	root.add_child(book)
	await _frames(2)
	book.open("")
	await _frames(4)

	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var panel := book.get_node_or_null("Panel") as PanelContainer
	_check("the ignore board builds its standard Panel shell", panel != null)
	if panel == null:
		book.queue_free()
		await process_frame
		return
	var rect: Rect2 = panel.get_global_rect()
	_check("the ignore board sits inside the 1280x720 canvas", canvas.encloses(rect),
		"rect=%s" % str(rect))
	_check("the ignore board is centred in the canvas",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s" % str(rect.get_center()))

	var title := book.get_node_or_null("Panel/Main/Header/Title") as Label
	_check("the header reads 'Ignore Book' in the TitleLabel variation",
		title != null and title.text == "Ignore Book"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	_check("the header carries the close (X) chip",
		book.find_child("CloseButton", true, false) != null)

	# One DragScroll body for the rows.
	var scroll := book.find_child("RowsScroll", true, false) as ScrollContainer
	var rows_box := book.find_child("IgnoreRows", true, false) as VBoxContainer
	_check("the ignore rows sit in ONE DragScroll body",
		scroll != null and rows_box != null and rows_box.get_parent() == scroll,
		"scroll=%s rows=%s" % [str(scroll), str(rows_box)])

	# Empty state: the shared centred card.
	var empty := book.find_child("EmptyState", true, false) as CenterContainer
	_check("the empty state is a centred card", empty != null and empty.visible)
	if empty != null:
		var etitle := empty.find_child("EmptyTitle", true, false) as Label
		var ehint := empty.find_child("EmptyHint", true, false) as Label
		_check("the empty card has a gold TitleLabel heading",
			etitle != null and etitle.text == IgnoreBookUI.EMPTY_TITLE
				and String(etitle.theme_type_variation) == "TitleLabel",
			etitle.text if etitle != null else "<no title>")
		_check("the empty card has a CaptionLabel hint with no private colour",
			ehint != null and ehint.text == IgnoreBookUI.EMPTY_HINT
				and String(ehint.theme_type_variation) == "CaptionLabel"
				and not ehint.has_theme_color_override("font_color"))
	_check("with no ignored players the scroll body is hidden",
		scroll != null and not scroll.visible)

	# Add row: tap-floor input + PrimaryButton.
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var input := book.find_child("NameInput", true, false) as LineEdit
	var add_btn := book.find_child("AddButton", true, false) as Button
	_check("the add row has a name field and an Ignore button",
		input != null and add_btn != null)
	if input != null:
		_check("the name field reaches the tap floor",
			input.custom_minimum_size.y >= floor_h - 0.01,
			"%.1f" % input.custom_minimum_size.y)
		_check("the name field carries a spoken name and a placeholder",
			str(input.get("accessibility_name")) != "" and input.placeholder_text != "")
	if add_btn != null:
		_check("the Ignore button wears the PrimaryButton family",
			String(add_btn.theme_type_variation) == "PrimaryButton",
			String(add_btn.theme_type_variation))
		_check("the Ignore button reaches the tap floor",
			add_btn.custom_minimum_size.y >= floor_h - 0.01
				and add_btn.size.y >= floor_h - 0.01,
			"min=%.1f size=%.1f" % [add_btn.custom_minimum_size.y, add_btn.size.y])
		_check("the Ignore button carries its own spoken name",
			str(add_btn.get("accessibility_name")) != "" and add_btn.tooltip_text != "")

	var summary := book.find_child("Summary", true, false) as Label
	_check("the count line wears the CaptionLabel variation",
		summary != null and String(summary.theme_type_variation) == "CaptionLabel")
	var hint := book.find_child("Hint", true, false) as Label
	_check("the hint wears CaptionLabel, one ellipsized line, full text on hover",
		hint != null and String(hint.theme_type_variation) == "CaptionLabel"
			and not hint.has_theme_color_override("font_color")
			and hint.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and hint.tooltip_text == hint.text and hint.text == IgnoreBookUI.HINT_TEXT)

	# Type a name and press Ignore (the real button).
	input.text = "Probe_Row_A"
	add_btn.pressed.emit()
	await _frames(2)
	_check("pressing Ignore writes the player to ChatService",
		(chat.get_ignored_players("") as Array).has("Probe_Row_A"),
		str(chat.get_ignored_players("")))
	_check("the pane renders the persisted entry", book.shows_entry("Probe_Row_A"))
	_check("with one entry the scroll body shows and the empty card hides",
		scroll.visible and not empty.visible)
	_check("the count line reads one player hidden",
		summary != null and summary.text == "1 player hidden from your view.",
		summary.text if summary != null else "<no summary>")

	var card := _row_card(book, "Probe_Row_A")
	_check("the ignored player is one CardPanel row card",
		card != null and String(card.theme_type_variation) == "CardPanel")
	if card != null:
		var nm := card.find_child("RowName", true, false) as Label
		var btn := card.find_child("RowButton", true, false) as Button
		_check("the row names the ignored player on one ellipsized line",
			nm != null and nm.text == "Probe_Row_A"
				and nm.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
				and nm.tooltip_text == "Probe_Row_A")
		_check("the row carries an Unignore GhostButton", btn != null and btn.text == "Unignore"
			and String(btn.theme_type_variation) == "GhostButton",
			(btn.text + " / " + String(btn.theme_type_variation)) if btn != null else "<none>")
		if btn != null:
			_check("the Unignore verb reaches the tap floor",
				btn.custom_minimum_size.y >= floor_h - 0.01 and btn.size.y >= floor_h - 0.01,
				"min=%.1f size=%.1f" % [btn.custom_minimum_size.y, btn.size.y])
			_check("the Unignore verb is spoken for its player and carries a tooltip",
				str(btn.get("accessibility_name")) == "Unignore Probe_Row_A"
					and btn.tooltip_text != "",
				str(btn.get("accessibility_name")))
			_check("the row verb sits inside the board",
				panel.get_global_rect().grow(1.0).encloses(btn.get_global_rect()),
				"btn=%s board=%s" % [str(btn.get_global_rect()), str(panel.get_global_rect())])

	# A second entry through the service shows up on refresh (plural count).
	chat.ignore_player("", "Probe_Row_B")
	book._refresh()
	await _frames(2)
	_check("two entries read as two players hidden",
		summary != null and summary.text == "2 players hidden from your view.",
		summary.text if summary != null else "<no summary>")

	# Press Unignore on the first row (the real button).
	var card_a := _row_card(book, "Probe_Row_A")
	var btn_a: Button = card_a.find_child("RowButton", true, false) if card_a != null else null
	_check("the first row rebuilt its Unignore button", btn_a != null)
	if btn_a != null:
		btn_a.pressed.emit()
		await _frames(2)
		var left: Array = chat.get_ignored_players("")
		_check("pressing Unignore removes the player from ChatService",
			not left.has("Probe_Row_A") and left.has("Probe_Row_B"), str(left))
		_check("the pressed row leaves the pane", not book.shows_entry("Probe_Row_A"))
		_check("the other row stays", book.shows_entry("Probe_Row_B"))
		_check("the count line drops back to one player",
			summary != null and summary.text == "1 player hidden from your view.",
			summary.text if summary != null else "")

	# Clear the last one through the service; the open book follows its signal.
	chat.unignore_player("", "Probe_Row_B")
	await _frames(2)
	_check("the empty card returns when the last entry clears",
		empty.visible and not scroll.visible and not book.shows_entry("Probe_Row_B"))
	_check("the count line reads no one ignored when empty",
		summary != null and summary.text == "No one ignored.",
		summary.text if summary != null else "")

	book.queue_free()
	await process_frame


func _test_respawn() -> void:
	var packed: PackedScene = load(RESPAWN_SCENE)
	_check("the death screen scene loads", packed != null)
	if packed == null:
		return
	var ui: Control = packed.instantiate()
	root.add_child(ui)
	await _frames(2)
	_check("the death screen starts hidden", not ui.visible)

	var picked: Array = []
	var skipped_count: Array = [0]
	ui.respawn_selected.connect(func(mode: String, data: Dictionary) -> void:
		picked.append([mode, data]))
	ui.respawn_skipped.connect(func() -> void: skipped_count[0] += 1)

	var opts: Array[Dictionary] = [
		{"mode": "ankh", "name": "Village Ankh"},
		{"mode": "near_corpse", "name": "Near Corpse (Faster)"},
		{"mode": "soulbind", "name": "Soulbind at the Fall (Ticket x2)"},
		{"mode": "timed", "time": 30.0},
	]
	ui.auto_show_delay = 0.0
	ui.auto_respawn_timeout = 0.0
	ui.show_respawn_options(opts)
	await _frames(3)
	_check("the death screen shows with its options", ui.visible)

	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var panel := ui.get_node_or_null("PanelContainer") as PanelContainer
	_check("the death board is a PanelContainer", panel != null)
	if panel == null:
		ui.queue_free()
		await process_frame
		return
	_check("the death screen builds no hand-built veil (the one-veil gate owns scrims)",
		ui.get_node_or_null("Scrim") == null)
	var title := panel.get_node_or_null("VBox/Title") as Label
	_check("the title says YOU HAVE DIED in the TitleLabel variation",
		title != null and title.text == "YOU HAVE DIED"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	var subtitle := panel.find_child("Subtitle", true, false) as Label
	_check("a CaptionLabel subtitle invites the choice",
		subtitle != null and subtitle.text == RespawnUI.SUBTITLE_TEXT
			and String(subtitle.theme_type_variation) == "CaptionLabel"
			and not subtitle.has_theme_color_override("font_color"))
	var instr := panel.get_node_or_null("VBox/Instructions") as Label
	_check("the key hints are ASCII CaptionLabel text",
		instr != null and instr.text == RespawnUI.INSTRUCTIONS_TEXT
			and _is_ascii(instr.text)
			and String(instr.theme_type_variation) == "CaptionLabel",
		instr.text if instr != null else "<no instructions>")

	# Board seat at 1280x720.
	var rect: Rect2 = panel.get_global_rect()
	_check("the death board sits inside the 1280x720 canvas", canvas.encloses(rect),
		"rect=%s" % str(rect))
	_check("the death board is centred in the canvas",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s" % str(rect.get_center()))
	_check("the death board takes its authored 420x520 at 1280x720",
		absf(rect.size.x - 420.0) <= 1.0 and absf(rect.size.y - 520.0) <= 1.0,
		"size=%s" % str(rect.size))

	# Options scroll body.
	var scroll := ui.find_child("OptionsScroll", true, false) as ScrollContainer
	var rows := panel.find_child("Options", true, false) as VBoxContainer
	_check("the options ride ONE DragScroll body",
		scroll != null and rows != null and rows.get_parent() == scroll,
		"scroll=%s rows=%s" % [str(scroll), str(rows)])
	_check("one row per option", rows != null and rows.get_child_count() == opts.size(),
		"%d rows / %d options" % [rows.get_child_count() if rows != null else -1, opts.size()])

	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	if rows != null:
		var bad_floor: Array = []
		var bad_names: Array = []
		var bad_gold: Array = []
		var outside: Array = []
		for i in range(rows.get_child_count()):
			var btn := rows.get_child(i) as Button
			if btn == null:
				bad_names.append("row %d is not a Button" % i)
				continue
			if btn.custom_minimum_size.y < floor_h - 0.01 or btn.size.y < floor_h - 0.01:
				bad_floor.append("%d=%.1f" % [i, btn.size.y])
			var acc := str(btn.get("accessibility_name"))
			if not acc.begins_with("Respawn: ") or btn.tooltip_text == "":
				bad_names.append("%d='%s'" % [i, acc])
			var want_gold: bool = i == 0
			var want_var := "GoldButton" if want_gold else "GhostButton"
			if String(btn.theme_type_variation) != want_var:
				bad_gold.append("%d=%s" % [i, String(btn.theme_type_variation)])
			if want_gold != btn.text.begins_with("> "):
				bad_gold.append("%d marker" % i)
			if not panel.get_global_rect().grow(1.0).encloses(btn.get_global_rect()):
				outside.append(str(i))
		_check("every option row reaches the tap floor (%.0f px)" % floor_h,
			bad_floor.is_empty(), str(bad_floor))
		_check("every option row is spoken with its destination and carries a tooltip",
			bad_names.is_empty(), str(bad_names))
		_check("the selected row wears GoldButton and the '> ' marker; the rest wear GhostButton",
			bad_gold.is_empty(), str(bad_gold))
		_check("every option row sits inside the board", outside.is_empty(), str(outside))
		var first := rows.get_child(0) as Button
		_check("the bound Ankh row reads its destination",
			first != null and first.text == "> [ANKH] Village Ankh",
			first.text if first != null else "<none>")
		var third := rows.get_child(2) as Button
		_check("the Soulbinder row names its price",
			third != null and third.text == "[SOULBIND] Soulbind at the Fall (Ticket x2)",
			third.text if third != null else "<none>")
		var timed := rows.get_child(3) as Button
		_check("the timed row reads its seconds",
			timed != null and timed.text == "[TIMED] Standard respawn (30s)",
			timed.text if timed != null else "<none>")

	var timer := panel.get_node_or_null("VBox/Timer") as Label
	_check("the countdown line is hidden with no auto-respawn timeout",
		timer != null and not timer.visible
			and String(timer.theme_type_variation) == "CaptionLabel")
	var skip := panel.get_node_or_null("VBox/SkipButton") as Button
	_check("Respawn Now wears the PrimaryButton family",
		skip != null and skip.text == "Respawn Now"
			and String(skip.theme_type_variation) == "PrimaryButton",
		(skip.text + " / " + String(skip.theme_type_variation)) if skip != null else "<none>")
	if skip != null:
		_check("Respawn Now reaches the tap floor",
			skip.custom_minimum_size.y >= floor_h - 0.01 and skip.size.y >= floor_h - 0.01,
			"min=%.1f size=%.1f" % [skip.custom_minimum_size.y, skip.size.y])
		_check("Respawn Now is spoken as 'Respawn now'",
			str(skip.get("accessibility_name")) == "Respawn now")

	# Keyboard selection moves the gold family and the marker.
	ui._selected_index = 1
	ui._update_selection()
	await _frames(1)
	if rows != null and rows.get_child_count() >= 2:
		var now_sel := rows.get_child(1) as Button
		var now_plain := rows.get_child(0) as Button
		_check("moving the selection moves GoldButton and the '> ' marker",
			now_sel != null and now_plain != null
				and String(now_sel.theme_type_variation) == "GoldButton"
				and now_sel.text.begins_with("> ")
				and String(now_plain.theme_type_variation) == "GhostButton"
				and not now_plain.text.begins_with("> "),
			"%s / %s" % [now_sel.text if now_sel != null else "", now_plain.text if now_plain != null else ""])
		# Press the selected row: the option is chosen and the screen hides.
		now_sel.pressed.emit()
		await _frames(1)
		_check("pressing a row emits respawn_selected with that option",
			picked.size() == 1 and str(picked[0][0]) == "near_corpse"
				and str((picked[0][1] as Dictionary).get("name", "")) == "Near Corpse (Faster)",
			str(picked))
		_check("choosing an option hides the death screen", not ui.visible)

	# Respawn Now: default option (timed here) + skipped, and the screen hides.
	var two: Array[Dictionary] = [
		{"mode": "near_corpse", "name": "Near Corpse (Faster)"},
		{"mode": "timed", "time": 30.0},
	]
	ui.show_respawn_options(two)
	await _frames(2)
	_check("the death screen shows again for a second death", ui.visible)
	if skip != null and ui.visible:
		skip.pressed.emit()
		await _frames(1)
		_check("pressing Respawn Now emits respawn_selected (default timed) + respawn_skipped",
			picked.size() == 2 and str(picked[1][0]) == "timed" and skipped_count[0] == 1,
			"picked=%d skipped=%d" % [picked.size(), skipped_count[0]])
		_check("Respawn Now hides the death screen", not ui.visible)

	# 800x450 canvas: the board clamps to the 92% box and the rows scroll.
	# The project stretches a 1280x720 canvas into same-aspect windows, so the
	# smaller canvas is set through content_scale_size (the canvas itself).
	root.content_scale_size = Vector2i(800, 450)
	root.size = Vector2i(800, 450)
	await _frames(3)
	var many: Array[Dictionary] = [
		{"mode": "ankh", "name": "Village Ankh"},
		{"mode": "nearest_ankh", "name": "Wayfarer's Rest"},
		{"mode": "near_corpse", "name": "Near Corpse (Faster)"},
		{"mode": "soulbind", "name": "Soulbind at the Fall (Ticket x1)"},
		{"mode": "gateway", "name": "Zone Gateway"},
		{"mode": "timed", "time": 30.0},
	]
	ui.show_respawn_options(many)
	await _frames(3)
	var small_canvas := Rect2(Vector2.ZERO, Vector2(800, 450))
	var srect: Rect2 = panel.get_global_rect()
	_check("at 800x450 the death board stays inside the canvas",
		small_canvas.encloses(srect), "rect=%s" % str(srect))
	_check("at 800x450 the death board clamps to the 92% height (414 px)",
		srect.size.y <= 414.5 and srect.size.y >= 300.0, "h=%.1f" % srect.size.y)
	_check("at 800x450 the death board is centred",
		absf(srect.get_center().x - 400.0) <= 2.0 and absf(srect.get_center().y - 225.0) <= 2.0,
		"centre=%s" % str(srect.get_center()))
	if scroll != null and rows != null:
		_check("six options all exist in the scroll body",
			rows.get_child_count() == 6, str(rows.get_child_count()))
		_check("the option list is taller than its scroll window (it scrolls)",
			rows.get_combined_minimum_size().y > scroll.size.y + 1.0,
			"list=%.1f window=%.1f" % [rows.get_combined_minimum_size().y, scroll.size.y])
		_check("the scroll window sits inside the board",
			panel.get_global_rect().grow(1.0).encloses(scroll.get_global_rect()),
			"scroll=%s board=%s" % [str(scroll.get_global_rect()), str(panel.get_global_rect())])
	if skip != null:
		_check("Respawn Now stays inside the board at 800x450",
			panel.get_global_rect().grow(1.0).encloses(skip.get_global_rect()),
			"skip=%s board=%s" % [str(skip.get_global_rect()), str(panel.get_global_rect())])

	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(3)
	_check("back on 1280x720 the death board returns to its authored 420x520",
		absf(panel.get_global_rect().size.y - 520.0) <= 1.0
			and absf(panel.get_global_rect().get_center().y - 360.0) <= 2.0,
		"rect=%s" % str(panel.get_global_rect()))
	ui.queue_free()
	await process_frame
