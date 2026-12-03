## test_character_panel_tab_nav - TAB walks FOCUS in the character panel, and a
## page is switched by activating its tab button.
##
## The panel overrode `_on_tab_pressed` to switch PAGES on Tab. Focus therefore
## never left the tab bar, so every control in every body -- the equipment slot
## buttons, the sort/organize row, the title list -- was mouse-only. A keyboard
## or switch-access player could open the panel and not operate it.
##
## Laws pinned here:
##   1. Tab steps focus and does NOT change the page;
##   2. every tab button is a focus stop, and activating one switches the page
##      (the keyboard equivalent of the click a mouse already has);
##   3. the ring reaches INTO the body;
##   4. HudHotkeys takes Tab in `_input`, ahead of the engine's own
##      `ui_focus_next` -- in `_unhandled_input` the engine would have moved
##      focus first and one press would be two stops.
##
## Run: godot --headless --path . --script res://tests/test_character_panel_tab_nav.gd
extends SceneTree

const CharacterPanelScript = preload("res://ui/components/character_panel.gd")
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"

var _passed := 0
var _failed := 0
var _panel: Control
var _completed := false


func _initialize() -> void:
	await process_frame
	await _run()
	if not _completed:
		# A leg that aborted mid-run must not read as a pass.
		_failed += 1
		print("  FAIL  the run reached its last leg")
	print("test_character_panel_tab_nav: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	_panel = CharacterPanelScript.new()
	_panel.name = "CharacterPanelProbe"
	root.add_child(_panel)
	await process_frame
	_panel.open("")
	await process_frame
	await process_frame

	var tabs: Array = _panel.get("_tab_buttons")
	_check("the panel builds five tab buttons", tabs.size() == 5, "%d" % tabs.size())
	if tabs.size() != 5:
		return

	var all_focusable := true
	for btn in tabs:
		if (btn as Control).focus_mode == Control.FOCUS_NONE:
			all_focusable = false
	_check("every tab button is a focus stop", all_focusable)

	# 1. TAB steps focus; the page does not move with it.
	var start_tab: int = _panel.get("_current_tab")
	tabs[0].grab_focus()
	_panel.call("_on_tab_pressed", false)
	_check("Tab steps the tab bar to the next tab", tabs[1].has_focus(), _focus_name())
	_check("Tab does not switch the page", _panel.get("_current_tab") == start_tab,
		"tab %d" % _panel.get("_current_tab"))
	_panel.call("_on_tab_pressed", true)
	_check("Shift+Tab steps back", tabs[0].has_focus(), _focus_name())

	# 2. Activating a tab button switches the page.
	_panel.call("_show_tab", _panel.Tab.INVENTORY)
	await process_frame
	tabs[1].grab_focus()
	_press_ui_accept()
	await process_frame
	await process_frame
	_check("Enter on a tab button switches the page", _panel.get("_current_tab") == _panel.Tab.EQUIP,
		"tab %d" % _panel.get("_current_tab"))
	var equip_body: Control = _panel.find_child("TabContent_%d" % _panel.Tab.EQUIP, true, false)
	_check("the switched page is the visible body", equip_body != null and equip_body.visible)

	# 3. The ring reaches INTO the body.
	tabs[4].grab_focus()
	var reached: Control = null
	for i in range(40):
		_panel.call("_on_tab_pressed", false)
		var f: Control = root.gui_get_focus_owner()
		if f != null and equip_body.is_ancestor_of(f):
			reached = f
			break
	_check("Tab walks from the tab bar into the page body", reached != null, _focus_name())
	_check("the page never moved during the walk", _panel.get("_current_tab") == _panel.Tab.EQUIP,
		"tab %d" % _panel.get("_current_tab"))

	# 4. The dispatch order. HudHotkeys cannot be preloaded here -- it names
	# autoloads directly, which does not compile in `--script` mode -- so the
	# placement is pinned by reading it. `test_menu_tab_focus` proves the same
	# law end to end for the menus with a real key press.
	var src := _read(HOTKEYS_PATH)
	var pre := _body_of(src, "func _input(")
	var unhandled := _body_of(src, "func _unhandled_input(")
	_check("HudHotkeys takes Tab in _input", pre.contains("KEY_TAB"))
	_check("HudHotkeys consumes the press it took", pre.contains("set_input_as_handled()"))
	_check("HudHotkeys leaves Tab out of _unhandled_input", not unhandled.contains("KEY_TAB"))
	_check("the dispatcher still exists for the open panel",
		src.contains("func _handle_tab_cycling(shift: bool) -> void"))

	_panel.queue_free()
	await process_frame
	_completed = true


func _press_ui_accept() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.physical_keycode = KEY_ENTER
	ev.pressed = true
	root.push_input(ev)
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


## The lines of one function, up to the next top-level `func`.
func _body_of(src: String, signature: String) -> String:
	var out: PackedStringArray = []
	var inside := false
	for line in src.split("\n"):
		if line.begins_with("func "):
			if inside:
				break
			inside = line.begins_with(signature)
			continue
		if inside:
			out.append(line)
	return "\n".join(out)


func _focus_name() -> String:
	var f := root.gui_get_focus_owner()
	return String(f.name) if f != null else "<none>"
