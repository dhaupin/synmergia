## test_settings_keybind_a11y - a keybind row must say WHICH action it rebinds.
##
## The keybind button's label is the key ("Shift"). A screen reader that hears
## only that cannot tell which of a dozen rows it is on, and pressing it turned
## the label into "Press key..." with nothing spoken at all -- a visual-only
## mode change on a focused control.
##
## The three legs: the row's spoken NAME carries the action and the key, the
## listening state is ANNOUNCED, and the result (applied or cancelled) is
## announced too, so a blind player can tell a rebind from a hung panel.
##
## The project boots its autoloads even under --script, so the LIVE A11yService
## is measured. Announcements are polled, never slept on: the announcer is
## throttled by accumulated process delta.
##
## Run: godot --headless --path . --script res://tests/test_settings_keybind_a11y.gd
extends SceneTree

const PanelPath := "res://ui/components/settings_panel.gd"

var _pass := 0
var _fail := 0
var _svc: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("settings_keybind_a11y: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


## Speak everything queued, then read the last line.
func _spoken() -> String:
	for i in range(240):
		await process_frame
		if _svc.pending_announcements() == 0:
			break
	return String(_svc.current_announcement())


func _run() -> void:
	_svc = root.get_node_or_null("A11yService")
	_check(_svc != null and _svc.has_method("announce"), "the live A11yService is reachable")
	if _svc == null:
		return

	var panel = load(PanelPath).new()
	root.add_child(panel)
	await process_frame

	var rows: Array[Node] = panel.find_children("Keybind_*", "Button", true, false)
	_check(rows.size() >= 4, "the Controls tab builds its keybind rows (%d)" % rows.size())
	if rows.is_empty():
		panel.queue_free()
		return

	var unnamed := 0
	var undescribed := 0
	for row in rows:
		var name := String(row.get("accessibility_name"))
		if name == "" or not name.contains(": "):
			unnamed += 1
		if String(row.get("accessibility_description")) == "":
			undescribed += 1
	_check(unnamed == 0, "every keybind button is named by ACTION and key (%d unnamed)" % unnamed)
	_check(undescribed == 0, "every keybind button says what pressing it does (%d silent)" % undescribed)

	var button: Button = rows[0] as Button
	var action_name := String(button.get("accessibility_name")).get_slice(": ", 0)
	var start_name := String(button.get("accessibility_name"))

	# Enter the listening state the way a user does: press the button.
	button.emit_signal("pressed")
	await process_frame
	_check(button.text == "Press key...", "pressing a keybind row enters the listening state")
	_check(String(button.get("accessibility_name")).contains("waiting for a key"),
			"the listening state says so in the spoken name",
			String(button.get("accessibility_name")))
	var heard := await _spoken()
	_check(heard.contains(action_name) and heard.to_lower().contains("press a key"),
			"entering the listening state is announced", heard)

	# Escape cancels: the name and the announcement must both come back.
	panel._input(_key_event(KEY_ESCAPE))
	await process_frame
	_check(String(button.get("accessibility_name")) == start_name,
			"cancelling restores the spoken name", String(button.get("accessibility_name")))
	heard = await _spoken()
	_check(heard.to_lower().contains("cancelled"), "cancelling is announced", heard)

	# A real rebind: 9 is free, so it is spoken back with its action. (F is
	# `open_friends`, and a taken key is refused -- see the leg below.)
	button.emit_signal("pressed")
	await process_frame
	panel._input(_key_event(KEY_9))
	await process_frame
	_check(button.text == "9", "the new key is the label", button.text)
	_check(String(button.get("accessibility_name")).ends_with(": 9"),
			"the spoken name carries the new key", String(button.get("accessibility_name")))
	heard = await _spoken()
	_check(heard.contains(action_name) and heard.contains("9"),
			"the rebind result is announced", heard)

	# A TAKEN KEY IS REFUSED, NOT SAVED. F is `open_friends`; the panel used to
	# save the rebind anyway and only print a warning beside the row, so the
	# player kept a key that did nothing (or stole the body's key).
	var pc := root.get_node_or_null("PlayerConfig")
	var before_key: int = int(pc.get_account_setting("key_move_forward", KEY_W)) if pc != null else KEY_W
	button.emit_signal("pressed")
	await process_frame
	panel._input(_key_event(KEY_F))
	await process_frame
	_check(button.text == "9", "a taken key leaves the row's key alone (%s)" % button.text)
	_check(pc == null or int(pc.get_account_setting("key_move_forward", KEY_W)) == before_key,
		"a taken key is not saved")
	var label: Label = panel._keybind_actions["key_move_forward"]["conflict_label"]
	_check(label.visible and label.text.contains("open friends"),
		"the row says which action owns the key (%s)" % label.text)
	heard = await _spoken()
	_check(heard.contains("already") and heard.contains("open friends"),
		"the refusal is announced", heard)

	panel.queue_free()


func _key_event(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	return ev
