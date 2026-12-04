## test_interaction_modal - the modal law on the canonical in-canvas modal.
##
## InteractionModal replaced the native AcceptDialog/ConfirmationDialog after
## round 9 (their close buttons never receive touches in the embedded web
## canvas, so the Add Friend dialog was unclosable). Touch was fixed; the
## keyboard and the reader were not:
##   * the X was FOCUS_NONE -- the only way out of the dialog could not be
##     reached by Tab at all;
##   * the buttons had no accessible names (a reader says "ex" for "X");
##   * the input field's only label was its placeholder, which vanishes on the
##     first keystroke;
##   * nothing was announced on open -- a modal is put over whatever the user
##     was reading, so it is never navigated to and never read;
##   * focus was not taken on open nor given back on close.
##
## Round 10 finished the conversion: a dialog that is a PICKER or a menu of
## actions is a modal too (`show_content`), so no native popup is left under
## ui/. The gate below fails if one comes back.
extends SceneTree

var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_modal_law()
	await _test_content_door()
	await _test_veil_and_door()
	_test_no_native_dialogs()
	_test_one_veil()
	print("test_interaction_modal: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _named(control: Control) -> String:
	if "accessibility_name" in control:
		return String(control.get("accessibility_name"))
	return ""


func _test_modal_law() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")

	var host := Control.new()
	host.name = "ModalHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)

	# An opener to prove focus comes back.
	var opener := Button.new()
	opener.name = "Opener"
	opener.text = "Remove"
	host.add_child(opener)
	await process_frame
	opener.grab_focus()
	await process_frame
	_check("the opener holds focus before the modal", root.gui_get_focus_owner() == opener)

	var got := [""]
	var modal = lib.show_modal(host, "Remove Friend", "Remove Bob from your friends?",
			"Remove", true, func(text: String) -> void: got[0] = text)
	await process_frame
	await process_frame

	_check("the modal is in the tree", modal != null and modal.is_inside_tree())

	var x_btn := _find_button(modal, "X")
	var cancel := _find_button(modal, "Cancel")
	var ok := _find_button(modal, "Remove")
	_check("the dialog has its three buttons", x_btn != null and cancel != null and ok != null)

	if x_btn != null:
		_check("the close X is reachable by keyboard",
				x_btn.focus_mode != Control.FOCUS_NONE)
		_check("the close X is not read as a letter",
				_named(x_btn) == "Close dialog", _named(x_btn))
	if cancel != null:
		_check("Cancel carries its name", _named(cancel) == "Cancel", _named(cancel))
	if ok != null:
		_check("the primary action carries the verb it performs",
				_named(ok) == "Remove", _named(ok))

	var field: LineEdit = modal.get("_input_field")
	_check("the input field exists", field != null)
	if field != null:
		_check("the input field is labelled, not just placeheld",
				_named(field) == "Player name", _named(field))
		_check("focus lands in the field", root.gui_get_focus_owner() == field)

	# Confirm: the callable gets the trimmed text, the modal closes, and
	# focus goes back to the opener.
	if field != null:
		field.text = "  Bob  "
	var closed := [false]
	modal.closed.connect(func() -> void: closed[0] = true)
	if ok != null:
		ok.pressed.emit()
	await process_frame
	await process_frame
	_check("confirm trims and passes the text", got[0] == "Bob", "'%s'" % got[0])
	_check("confirm closes the modal", closed[0] and not is_instance_valid(modal))
	_check("focus goes back to the opener", root.gui_get_focus_owner() == opener)

	# Cancel path: no confirm callable fires.
	got[0] = "untouched"
	var modal2 = lib.show_modal(host, "Delete", "Delete this item?", "Delete", false)
	await process_frame
	await process_frame
	var ok2 := _find_button(modal2, "Delete")
	_check("focus lands on the primary action when there is no field",
			ok2 != null and root.gui_get_focus_owner() == ok2)
	var cancel2 := _find_button(modal2, "Cancel")
	if cancel2 != null:
		cancel2.pressed.emit()
	await process_frame
	_check("cancel does not confirm", got[0] == "untouched", got[0])
	_check("cancel frees the modal", not is_instance_valid(modal2))

	host.queue_free()


## A picker/menu dialog: the rows are the dialog, so a row -- not an OK -- takes
## focus, there is no OK to mislead, and the X is still the way out.
func _test_content_door() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	var host := Control.new()
	host.name = "ContentHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)

	var opener := Button.new()
	opener.name = "PickerOpener"
	opener.text = "Deposit"
	host.add_child(opener)
	await process_frame
	opener.grab_focus()
	await process_frame

	var picked := [""]
	var modal = lib.show_content(host, "Deposit Item", "",
			func(content: VBoxContainer, m: Control) -> void:
				for name in ["Sword", "Shield"]:
					var row := Button.new()
					row.text = name
					row.pressed.connect(func() -> void:
						m.close_modal()
						picked[0] = name
					)
					content.add_child(row),
			"", false)
	await process_frame
	await process_frame

	_check("the content modal is in the tree", modal != null and modal.is_inside_tree())
	var first := _find_button(modal, "Sword")
	var second := _find_button(modal, "Shield")
	_check("the rows are built", first != null and second != null)
	_check("a row is a focus stop", first != null and first.focus_mode != Control.FOCUS_NONE)
	_check("focus lands on the first row, not on a button that is not there",
			first != null and root.gui_get_focus_owner() == first)
	_check("no OK is drawn when the rows are the action",
			_find_button(modal, "OK") == null)
	_check("no Cancel is drawn when the X is the only exit",
			_find_button(modal, "Cancel") == null)
	_check("the X is still the door", _find_button(modal, "X") != null)

	if second != null:
		second.pressed.emit()
	await process_frame
	await process_frame
	_check("a row performs its action", picked[0] == "Shield", picked[0])
	_check("the row closes the modal", not is_instance_valid(modal))
	_check("focus goes back to the opener after a content dialog",
			root.gui_get_focus_owner() == opener)

	# An info dialog: text, a Close that says what it does, no Cancel.
	var info = lib.show_content(host, "Item Details", "Rarity: Rare",
			Callable(), "Close", false)
	await process_frame
	_check("an info dialog offers Close, not Cancel",
			_find_button(info, "Close") != null and _find_button(info, "Cancel") == null)
	info.close_modal()
	await process_frame
	host.queue_free()


## The veil is the SCREEN and the door is a themed button. Both were learned
## from the exit question, which was a hand-built copy of this dialog inside
## MenuManager: it dimmed only its own panel and used plain Buttons for
## "Keep Playing"/"Exit".
func _test_veil_and_door() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	var layer := CanvasLayer.new()
	layer.name = "ModalLayer"
	root.add_child(layer)
	var panel := Panel.new()
	panel.name = "SmallPanel"
	panel.position = Vector2(40, 30)
	panel.size = Vector2(300, 200)
	layer.add_child(panel)
	await process_frame

	var modal = lib.show_modal(panel, "Leave Guild", "Are you sure?", "Leave", false)
	await process_frame
	await process_frame
	_check("the modal joins the host's CanvasLayer, not the panel",
		modal != null and modal.get_parent() == layer,
		String(modal.get_parent().name) if modal != null else "null")
	var veil := _find_rect(modal)
	var screen := root.get_visible_rect().size
	_check("the veil covers the screen, not the panel it was opened from",
		veil != null and veil.get_global_rect().size == screen,
		"%s vs %s" % [veil.get_global_rect().size if veil != null else Vector2.ZERO, screen])
	var box := modal.find_child("DialogBox", true, false) as Control
	_check("the dialog is centred on the screen, not on the panel",
		box != null and absf(box.get_global_rect().get_center().x - screen.x * 0.5) <= 1.0,
		str(box.get_global_rect().get_center()) if box != null else "null")
	var ok := _find_button(modal, "Leave")
	_check("the door is the theme's PrimaryButton",
		ok != null and ok.theme_type_variation == "PrimaryButton",
		ok.theme_type_variation if ok != null else "null")
	var cancel := _find_button(modal, "Cancel")
	_check("Cancel is the theme's GhostButton",
		cancel != null and cancel.theme_type_variation == "GhostButton",
		cancel.theme_type_variation if cancel != null else "null")
	modal.close_modal()
	await process_frame

	var danger = lib.show_modal(panel, "Delete", "Delete this?", "Delete", false,
		Callable(), true)
	await process_frame
	var dok := _find_button(danger, "Delete")
	_check("a destructive verb is the theme's DangerButton",
		dok != null and dok.theme_type_variation == "DangerButton",
		dok.theme_type_variation if dok != null else "null")
	danger.close_modal()
	await process_frame
	layer.queue_free()


## The gate: one veil. A second hand-built dim + centred box is how the exit
## question drifted from the modal (no X, no focus, no announcement, not on
## the back-gesture stack). Only the panel's own backdrop and the modal may
## paint a scrim.
func _test_one_veil() -> void:
	var allowed := ["ui/components/ui_styles.gd", "ui/components/ui_panel.gd",
		"ui/components/interaction_modal.gd"]
	var offenders := []
	_walk_veils("res://ui", allowed, offenders)
	_check("no hand-built modal veil outside the one door",
		(offenders as Array).is_empty(), ", ".join(offenders))


func _walk_veils(path: String, allowed: Array, offenders: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := path.path_join(name)
		if dir.current_is_dir():
			_walk_veils(full, allowed, offenders)
		elif name.ends_with(".gd"):
			var rel := full.trim_prefix("res://")
			if not allowed.has(rel):
				var text := FileAccess.get_file_as_string(full)
				if text.contains("UIStyles.scrim()"):
					offenders.append(rel)
		name = dir.get_next()
	dir.list_dir_end()


func _find_rect(node: Node) -> ColorRect:
	for child in node.get_children():
		if child is ColorRect:
			return child
		var found := _find_rect(child)
		if found != null:
			return found
	return null


## The gate: no native popup is constructed anywhere under ui/. They are
## unclosable by touch in the web canvas, which is why the modal exists.
func _test_no_native_dialogs() -> void:
	var offenders := []
	_walk_scripts("res://ui", offenders)
	_check("no native AcceptDialog/ConfirmationDialog is constructed under ui/",
			(offenders as Array).is_empty(), ", ".join(offenders))


func _walk_scripts(path: String, offenders: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := path.path_join(name)
		if dir.current_is_dir():
			_walk_scripts(full, offenders)
		elif name.ends_with(".gd"):
			var text := FileAccess.get_file_as_string(full)
			if text.contains("AcceptDialog.new(") or text.contains("ConfirmationDialog.new("):
				offenders.append(full.trim_prefix("res://"))
		name = dir.get_next()
	dir.list_dir_end()


func _find_button(node: Node, text: String) -> Button:
	for child in node.get_children():
		if child is Button and (child as Button).text == text:
			return child
		var found := _find_button(child, text)
		if found != null:
			return found
	return null
