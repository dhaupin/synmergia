## test_tab_focus_law - ONE stop in a tab row reads as chosen.
##
## Round 108's 800x450 frame of the Guild pane showed the chosen tab LIT and a
## gold FOCUS ring on a DIFFERENT tab (Members), so two stops looked chosen.
## `guild_ui._on_section_selected` recorded it as KNOWN, OPEN and proved that
## `grab_focus()` on the chosen tab -- immediate and deferred -- did not move
## the ring. The owner is the shared tab law (`UIStyles.create_tab_row`), not
## the pane, so this gate builds the REAL GuildUI, clicks a tab with a real
## pointer event, and reads the viewport's focus owner. The law it pins:
## after a section change the focus owner is the lit tab (or no tab), never a
## second tab.
##
## Run: godot --headless --path . --script res://tests/test_tab_focus_law.gd
extends SceneTree

const GUILD_UI := "res://ui/social/guild_ui.gd"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await _tab_row_leg()
	await _programmatic_leg()
	await _keyboard_leg()
	print("tab_focus_law: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


## Build the real pane and open it the way the menu does.
func _open_guild():
	var script: Script = load(GUILD_UI)
	if script == null:
		_check("the Guild pane script loads", false)
		return null
	var ui = script.new()
	root.add_child(ui)
	await process_frame
	ui.open("guild_probe")
	await process_frame
	await process_frame
	return ui


## One pointer click at a tab's drawn centre: motion first (the viewport tracks
## the pointer from motion), then press, then release. This is what the frame's
## lane did with a real mouse.
func _click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion, true)
	await process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		root.push_input(ev, true)
		await process_frame
	await process_frame


func _focus() -> Control:
	return root.gui_get_focus_owner()


func _tab_index_of(node: Control, row: Node) -> int:
	if node == null:
		return -1
	for i in range(row.get_child_count()):
		if row.get_child(i) == node:
			return i
	return -1


func _tab_row_leg() -> void:
	var ui = await _open_guild()
	if ui == null:
		return
	var row: Node = ui._tab_row
	_check("the Guild pane builds a tab row with three stops",
		row != null and row.get_child_count() == 3,
		"row=%s stops=%d" % [str(row != null), row.get_child_count() if row != null else -1])
	if row == null or row.get_child_count() < 3:
		ui.queue_free()
		await process_frame
		return
	var opened_focus: Control = _focus()
	print("  [probe] focus after open: %s" % (opened_focus.name if opened_focus != null else "<none>"))
	var tab0: Button = row.get_child(0)
	var tab1: Button = row.get_child(1)
	# A real click on the SECOND tab: the chosen stop becomes tab 1.
	await _click(tab1.get_global_rect().get_center())
	var chosen: int = -1
	for i in range(row.get_child_count()):
		if (row.get_child(i) as Button).button_pressed:
			chosen = i
			break
	var owner: Control = _focus()
	var owner_idx: int = _tab_index_of(owner, row)
	print("  [probe] after click: chosen=%d focus_owner=%s tab_index=%d" % [
		chosen, owner.name if owner != null else "<none>", owner_idx])
	_check("the clicked tab is the chosen one (the lit stop)",
		chosen == 1, "chosen=%d" % chosen)
	_check("the FOCUS ring is not on a second tab: the focus owner is the chosen tab or no tab",
		owner_idx < 0 or owner_idx == chosen,
		"focus_owner=%s tab_index=%d chosen=%d" % [
			owner.name if owner != null else "<none>", owner_idx, chosen])
	_check("exactly one stop is lit",
		_lit_count(row) == 1, "lit=%d" % _lit_count(row))
	# A second section change must hold the same law: keyboard-free, one stop.
	await _click(tab0.get_global_rect().get_center())
	var chosen2: int = -1
	for i in range(row.get_child_count()):
		if (row.get_child(i) as Button).button_pressed:
			chosen2 = i
			break
	var owner2: Control = _focus()
	var owner2_idx: int = _tab_index_of(owner2, row)
	print("  [probe] after second click: chosen=%d focus=%s tab_index=%d" % [
		chosen2, owner2.name if owner2 != null else "<none>", owner2_idx])
	_check("a second section change also leaves the ring on the chosen tab only",
		owner2_idx < 0 or owner2_idx == chosen2,
		"focus_owner=%s tab_index=%d chosen=%d" % [
			owner2.name if owner2 != null else "<none>", owner2_idx, chosen2])
	ui.close()
	ui.queue_free()
	await process_frame


## Keyboard access must survive the fix: Tab from the panel reaches a tab stop
## and Enter/Space on it chooses that section.
func _keyboard_leg() -> void:
	var ui = await _open_guild()
	if ui == null:
		return
	var row: Node = ui._tab_row
	_check("the tab row still exists for the keyboard leg", row != null and row.get_child_count() == 3)
	if row == null or row.get_child_count() < 2:
		ui.queue_free()
		await process_frame
		return
	var tab1: Button = row.get_child(1)
	_check("a tab is still reachable by keyboard (focus_mode is not NONE)",
		tab1.focus_mode != Control.FOCUS_NONE, "focus_mode=%d" % tab1.focus_mode)
	tab1.grab_focus()
	await process_frame
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.physical_keycode = KEY_ENTER
	ev.pressed = true
	Input.parse_input_event(ev)
	await process_frame
	var released := InputEventKey.new()
	released.keycode = KEY_ENTER
	released.physical_keycode = KEY_ENTER
	released.pressed = false
	Input.parse_input_event(released)
	await process_frame
	await process_frame
	_check("Enter on a focused tab chooses that section (keyboard access is intact)",
		tab1.button_pressed, "pressed=%s" % str(tab1.button_pressed))
	ui.close()
	ui.queue_free()
	await process_frame


## The path the DOOR and the menu take: a press with NO pointer. `A11yService`
## focuses the row it presses and emits `pressed`. A tab is a TOGGLE, and an
## emitted signal does not toggle it, so the section changed while the LIT stop
## stayed on the old tab -- the frame's gold ring beside the lit tab.
func _programmatic_leg() -> void:
	var ui = await _open_guild()
	if ui == null:
		return
	var row: Node = ui._tab_row
	if row == null or row.get_child_count() < 3:
		ui.queue_free()
		await process_frame
		return
	var tab1: Button = row.get_child(1)
	# Exactly what the a11y activate does: focus the pressed row, then emit.
	tab1.grab_focus()
	await process_frame
	tab1.pressed.emit()
	await process_frame
	await process_frame
	var lit: Array = _lit_indices(row)
	_check("a press without a pointer makes the pressed tab the LIT one (one stop reads chosen)",
		lit.size() == 1 and lit[0] == 1, "lit=%s" % str(lit))
	_check("... and the focus ring is on that same stop (no second stop reads chosen)",
		_tab_index_of(_focus(), row) < 0 or _tab_index_of(_focus(), row) == 1,
		"focus_owner=%s" % (_focus().name if _focus() != null else "<none>"))
	ui.close()
	ui.queue_free()
	await process_frame


func _lit_indices(row: Node) -> Array:
	var lit: Array = []
	for i in range(row.get_child_count()):
		if (row.get_child(i) as Button).button_pressed:
			lit.append(i)
	return lit


func _lit_count(row: Node) -> int:
	var n: int = 0
	for i in range(row.get_child_count()):
		if (row.get_child(i) as Button).button_pressed:
			n += 1
	return n


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
