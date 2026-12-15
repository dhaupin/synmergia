## test_chat_dock - the chat panel is a bottom-left dock, collapsed by default.
##
## The old panel was a 400x290 block pinned at the top-left with z 300, so it
## covered the HUD and anything that loaded beside it. The contract now:
##
##   1. default state is COLLAPSED: the body is hidden, only a one-line bar
##      (<= DOCK_HEIGHT tall) is visible at the bottom-left corner;
##   2. the bar previews the latest message and counts unread lines while
##      collapsed;
##   3. expanding shows the body and clears the count; collapsing restores the
##      bar with the newest preview;
##   4. Enter (focus_input) expands, Escape folds, a sent line folds;
##   5. the bar carries a speakable accessible name (not a glyph, not the
##      node name) and the state is observable (is_collapsed()).
##
## Run: cd game && godot --headless --path . --script res://tests/test_chat_dock.gd
extends SceneTree

const CHAT_PATH := "res://ui/components/chat_ui.gd"
const SAY := 0
## The floor a real run clears; an abort below it is a FAIL, not a pass.
const MIN_CHECKS := 24

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("chat_dock: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)

func _run() -> void:
	var chat = load(CHAT_PATH).new()
	root.add_child(chat)
	await process_frame
	await process_frame

	var bar: Button = chat.get("_dock_bar")
	var body: Control = chat.get("_panel_root")

	# 1. Default: collapsed, slim, bottom-left.
	_check(chat.has_method("is_collapsed") and chat.is_collapsed(), "chat opens collapsed")
	# is_visible_in_tree, not visible: `visible` is the node's OWN flag, so a bar
	# that sat inside the hidden body still answered true while drawing nothing.
	_check(bar != null and bar.is_visible_in_tree(), "the dock bar is visible in the tree")
	_check(body != null and not body.visible, "the chat body is hidden while collapsed")
	_check(chat.anchor_top == 1.0 and chat.anchor_left == 0.0, "the dock is anchored to the bottom-left corner")
	_check(chat.offset_bottom < 0.0, "the dock sits above the bottom edge")
	_check(chat.size.y <= float(chat.DOCK_HEIGHT) + 2.0,
		"a collapsed dock is one slim line (%dpx)" % int(chat.size.y))
	_check(bar.text.begins_with("Chat"), "the bar names itself in its own text")

	# 2. A message while collapsed updates the preview and the unread count.
	chat.add_message("npc_wolf", SAY, "the pack is moving east")
	_check(bar.text.contains("the pack is moving east"), "the bar previews the latest message")
	_check(bar.text.contains("Chat (1)"), "a collapsed dock counts unread lines")

	chat.add_message("npc_wolf", SAY, "second line")
	_check(bar.text.contains("Chat (2)") and bar.text.contains("second line"),
		"the preview follows the newest line and the count climbs")

	# 3. Expanding shows the body and clears the count.
	chat.expand_dock()
	_check(not chat.is_collapsed(), "expand_dock() opens the panel")
	_check(body.visible, "the body is visible when expanded")
	_check(not bar.text.contains("("), "expanding clears the unread count")
	_check(chat.size.y > float(chat.DOCK_HEIGHT) * 2.0, "an expanded dock is taller than the bar")

	# A message read while open is not unread.
	chat.add_message("npc_wolf", SAY, "third line")
	_check(not bar.text.contains("(1)"), "a line read while open is not unread")

	# 4. Collapsing restores the slim bar with the newest preview.
	chat.collapse_dock()
	_check(chat.is_collapsed(), "collapse_dock() folds the panel")
	_check(not body.visible, "the body is hidden again")
	_check(bar.text.contains("third line"), "the bar keeps the newest preview after folding")
	_check(chat.size.y <= float(chat.DOCK_HEIGHT) + 2.0, "the folded dock is slim again")

	# Enter from the HUD opens the panel.
	chat.focus_input()
	_check(not chat.is_collapsed(), "focus_input() expands a collapsed dock")
	_check(chat.get("_chat_input").has_focus(), "focus_input() lands in the chat input")

	# Escape folds it.
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	chat._on_chat_input_gui_input(esc)
	_check(chat.is_collapsed(), "Escape folds the panel from the input")

	# A submitted command folds it too (deterministic: no server round trip).
	chat.expand_dock()
	chat._on_message_submitted("/definitely_not_a_command")
	_check(chat.is_collapsed(), "sending a line folds the panel")

	# 5. Long lines truncate to one line; the bar stays a bar.
	chat.add_message("npc_wolf", SAY, "x".repeat(400))
	_check(bar.text.length() < 80, "a wall of text is truncated on the bar (%d chars)" % bar.text.length())
	_check(bar.text.ends_with("..."), "truncation is marked with an ellipsis")

	# 5b. THE CUT IS MARKED AND LANDS ON A WORD (round 104). A 800x450 frame
	# read `Chat | Chat loaded. Press Enter to`: the character budget let the
	# 45-char line through, then the bar's own WIDTH cut it, and the marker was
	# the first thing to fall off the end. Two laws now: one bounds the words,
	# one bounds the drawn pixels.
	var ChatScript = load(CHAT_PATH)
	var has_trim: bool = ChatScript.has_method("trim_preview") and ChatScript.has_method("fit_dock_line")
	_check(has_trim, "the dock's trim law exists: one bounds the WORDS, one the DRAWN width")
	if has_trim:
		var sentence := "Chat loaded. Press Enter to open chat."
		_check(ChatScript.trim_preview(sentence) == sentence,
			"a line inside the budget is not touched")
		var long_sentence := "Chat loaded. Press Enter to open the chat panel and type."
		var trimmed = ChatScript.trim_preview(long_sentence)
		_check(str(trimmed).ends_with("..."), "an over-budget line is trimmed with a marker (%s)" % str(trimmed))
		var trim_body: String = str(trimmed).trim_suffix("...")
		_check(long_sentence.begins_with(trim_body) and long_sentence.substr(trim_body.length(), 1) == " ",
			"the trim lands on a word boundary, not inside one")
		# The pixel law: a narrow bar keeps the marker and never exceeds its width.
		bar.size = Vector2(200, bar.size.y)
		bar.add_theme_font_size_override("font_size", 10)
		await process_frame
		chat.add_message("npc_wolf", SAY, long_sentence)
		var fitted: String = bar.text
		_check(fitted.ends_with("..."), "the DRAWN line keeps its marker on a narrow bar (%s)" % fitted)
		var font: Font = bar.get_theme_font("font")
		var drawn: float = font.get_string_size(fitted, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		_check(drawn <= bar.size.x, "the drawn line fits the bar (%.0f <= %.0f px)" % [drawn, bar.size.x])
		# A SPACE BEFORE THE MARKER IS THE WIDGET RE-TRIMMING (round 104 frame:
		# `... click ...`). A line fitted to the raw rect still overflows the
		# button's content box, so Godot trims it again on its own word boundary.
		# The fit now leaves the button's own insets out of the budget.
		_check(not fitted.contains(" ..."), "the fitted line has no space before its marker (%s)" % fitted)
		_check(fitted.strip_edges() == fitted, "the fitted line carries no stray edge space")
		var box: StyleBox = bar.get_theme_stylebox("normal")
		var inset: float = 0.0
		if box != null:
			inset = maxf(0.0, box.get_margin(SIDE_LEFT)) + maxf(0.0, box.get_margin(SIDE_RIGHT))
		_check(drawn + inset <= bar.size.x,
			"the line plus the button's own insets fits the bar (%.0f + %.0f <= %.0f)" % [drawn, inset, bar.size.x])
		# A SWEEP, because ONE width can pass by luck: at every width the fitted
		# line plus the button's insets must fit, or the widget re-trims it and the
		# marker loses its place (the round-104 `... click ...` frame).
		var overflow: Array = []
		for w in [120, 140, 160, 180, 200, 240, 280, 320]:
			bar.size = Vector2(float(w), bar.size.y)
			await process_frame
			var line: String = ChatScript.fit_dock_line("Chat", long_sentence, bar)
			var line_w: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			if line_w + inset > float(w) + 0.5:
				overflow.append("%dpx fits %.0f" % [w, line_w + inset])
		_check(overflow.is_empty(),
			"the fitted line plus insets fits at EVERY bar width (%s)" % str(overflow))

	# 6. The bar is announceable.
	var name: String = String(bar.get("accessibility_name"))
	_check(name == "Chat", "the bar carries a speakable accessible name")
	var description: String = String(bar.get("accessibility_description"))
	_check(description.contains("unread") or description.contains("Latest"),
		"the bar's description carries the unread/preview state")

	chat.queue_free()
	await process_frame

	# A RUN THAT ABORTED IS NOT A PASS. This gate printed no footer, so a typed
	# local fed by a missing static call ended the coroutine while the engine
	# still exited 0 -- the runner printed PASS. Measured this round: the new
	# trim legs "passed" on the HEAD tree for exactly that reason.
	if _pass + _fail < MIN_CHECKS:
		_check(false, "the run reached its leg count (%d of %d checks)" % [_pass + _fail, MIN_CHECKS])
	print("TestChatDock: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
