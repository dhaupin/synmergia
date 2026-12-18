## test_chat_header_doors - the live chat header carries the two chat doors.
##
## _add_player_info_row() (the header with [Ignore] and [Channels]) existed but
## nothing called it, so the live chat never showed either button. This receipt
## pins the header into the built tree and both doors onto their funnels.
##
## Run: cd game && godot --headless --path . --script res://tests/test_chat_header_doors.gd
extends SceneTree

const CHAT_PATH := "res://ui/components/chat_ui.gd"

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("chat_header_doors: %d passed, %d failed" % [_pass, _fail])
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

func _methods_of(btn: Button) -> Array:
	var out: Array = []
	if btn == null:
		return out
	for c in btn.get_signal_connection_list("pressed"):
		var callable: Callable = c.get("callable", Callable())
		out.append(str(callable.get_method()))
	return out

func _run() -> void:
	root.size = Vector2i(1280, 720)
	await process_frame
	var chat = load(CHAT_PATH).new()
	root.add_child(chat)
	await process_frame
	await process_frame
	chat.expand_dock()
	await process_frame
	await process_frame

	var header := chat.find_child("PlayerHeader", true, false) as HBoxContainer
	_check(header != null, "the chat header row is built into the chat body")
	_check(header != null and header.is_visible_in_tree(),
		"the header row shows when the dock is expanded")
	_check(header != null and header.get_parent() == chat.get("_panel_root"),
		"the header sits in the chat body (not off in a dead branch)")

	var ignore_btn := chat.find_child("IgnoreButton", true, false) as Button
	var channels_btn := chat.find_child("ChannelsButton", true, false) as Button
	_check(ignore_btn != null, "the [Ignore] door exists")
	_check(channels_btn != null, "the [Channels] door exists")
	if ignore_btn == null or channels_btn == null:
		chat.queue_free()
		return
	_check(ignore_btn.text == "[Ignore]" and ignore_btn.is_visible_in_tree(),
		"the [Ignore] door is visible with its label", ignore_btn.text)
	_check(channels_btn.text == "[Channels]" and channels_btn.is_visible_in_tree(),
		"the [Channels] door is visible with its label", channels_btn.text)
	_check(str(ignore_btn.get("accessibility_name")) == "Ignore list",
		"the [Ignore] door speaks its name", str(ignore_btn.get("accessibility_name")))
	_check(str(channels_btn.get("accessibility_name")) == "Channel settings",
		"the [Channels] door speaks its name", str(channels_btn.get("accessibility_name")))
	_check(ignore_btn.focus_mode == Control.FOCUS_ALL and channels_btn.focus_mode == Control.FOCUS_ALL,
		"both doors are keyboard focus stops")
	_check(_methods_of(ignore_btn).has("_open_ignore_book"),
		"the [Ignore] door is wired to the ignore-book funnel", str(_methods_of(ignore_btn)))
	_check(_methods_of(channels_btn).has("_open_channel_settings"),
		"the [Channels] door is wired to the channel-settings funnel", str(_methods_of(channels_btn)))

	# Both doors stay inside the dock's 400 px column.
	var chat_rect: Rect2 = chat.get_global_rect()
	for btn in [ignore_btn, channels_btn]:
		var r: Rect2 = btn.get_global_rect()
		_check(r.size.x > 0.0 and r.size.y > 0.0, "a door has a drawn rect", str(r))
		_check(r.position.x >= chat_rect.position.x and r.end.x <= chat_rect.end.x + 1.0,
			"a door stays inside the dock column", "%s in %s" % [str(r), str(chat_rect)])

	# The dock grows to include the header row (the expanded rect used to
	# reserve only tabs + transcript + input).
	_check(chat.size.y >= float(chat.DOCK_HEIGHT) + float(chat.HEADER_HEIGHT) + float(chat.CHAT_HEIGHT),
		"the expanded dock reserves room for the header row", "%.1f" % chat.size.y)
	chat.collapse_dock()
	await process_frame
	_check(not header.is_visible_in_tree(), "folding the dock hides the header with the body")
	chat.queue_free()
	await process_frame
