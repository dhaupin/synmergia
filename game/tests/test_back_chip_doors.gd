## test_back_chip_doors -- the Back chip yields to a surface that owns a door.
##
## Measured leftovers (1280x720 live, pass 10):
##   * The expanded chat dock is a live interaction. Opening the Ignore Book
##     or the Channel Settings from the chat header left the dock on the
##     interaction stack, so `_back_target_exists` answered true and the
##     "< Back" chip drew over the panel's own bottom edge.
##   * The Dialogue bar pushes itself as an interaction too, so the chip drew
##     over the bar while the bar already carried its own CloseButton X.
##
## Law: the Back chip answers to the TOPMOST surface only. A surface with its
## own visible CloseButton (the Dialogue bar, an interaction modal) needs no
## second door; a single panel over the expanded chat is closed by its own X.
## The nested panel stack (two panels deep) still shows the chip, and the
## expanded chat (no X of its own) still shows it.
##
## Run: godot --headless --path game --script res://tests/test_back_chip_doors.gd
extends SceneTree

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("BACK_CHIP_DOORS: %d passed, %d failed" % [_pass, _fail])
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


## A stand-in interaction: the expanded chat dock (no close button) or the
## Dialogue bar (a CloseButton on the speaker row).
func _interaction(node_name: String, with_close: bool) -> Control:
	var n := Control.new()
	n.name = node_name
	if with_close:
		var btn := Button.new()
		btn.name = "CloseButton"
		btn.text = "X"
		n.add_child(btn)
	root.add_child(n)
	return n


func _run() -> void:
	var hud: Node = load("res://ui/hud/hud_layer.tscn").instantiate()
	root.add_child(hud)
	await _frames(4)
	var mm: Node = hud.get_node_or_null("MenuManager")
	_check(mm != null, "the HUD carries a MenuManager")
	if mm == null:
		hud.queue_free()
		return
	var back: Control = mm.get("_back_button")
	_check(back != null, "the manager owns a Back chip")
	if back == null:
		hud.queue_free()
		return

	# --- 1. a panel opened over the expanded chat -------------------------
	var chat_like := _interaction("ExpandedChat", false)
	mm.push_interaction(chat_like)
	await _frames(1)
	_check(back.visible, "an interaction with no close door shows the Back chip")

	mm.open_menu("ignore")
	await _frames(2)
	_check(mm.get_open_panels().has("ignore"), "the Ignore Book is open on the stack")
	_check(back.visible == false, "the Back chip hides when the Ignore Book opens over the expanded chat")
	var ignore_panel: Control = mm.call("get_panel_node", "ignore")
	if ignore_panel != null:
		ignore_panel.close()
		await _frames(2)
	_check(mm.get_open_panels().is_empty(), "the Ignore Book closes with its own door")
	_check(back.visible, "the Back chip returns once only the expanded chat is left")

	mm.open_menu("channels")
	await _frames(2)
	_check(mm.get_open_panels().has("channels"), "the Channel Settings is open on the stack")
	_check(back.visible == false, "the Back chip hides when the Channel Settings opens over the expanded chat")
	# Nested stack law (pinned by test_back_chip_top): a second panel keeps it.
	mm.open_menu("settings")
	await _frames(2)
	_check(mm.get_open_panels().size() == 2 and back.visible,
		"a nested second panel still shows the Back chip over the stack",
		str(mm.get_open_panels()))
	mm.call("close_all_menus")
	await _frames(2)
	_check(mm.get_open_panels().is_empty(), "closing the stack leaves no panel open")
	_check(back.visible, "the Back chip stays up for the expanded chat under the closed panels")

	mm.pop_interaction(chat_like)
	await _frames(1)
	_check(back.visible == false, "popping the last interaction hides the Back chip")
	chat_like.queue_free()

	# --- 2. the Dialogue bar: own CloseButton X -----------------------------
	var dialog_like := _interaction("DialogueBar", true)
	mm.push_interaction(dialog_like)
	await _frames(1)
	_check(back.visible == false, "a surface with its own visible CloseButton hides the Back chip")
	# The X hidden (the bar is shutting): the same surface now needs the chip.
	var x_btn := dialog_like.get_node_or_null("CloseButton") as Button
	if x_btn != null:
		x_btn.visible = false
		mm.call("_update_back_button")
		await _frames(1)
		_check(back.visible, "without a visible X the surface shows the Back chip again")
		x_btn.visible = true
		mm.call("_update_back_button")
		await _frames(1)
		_check(back.visible == false, "with the X back the Back chip hides again")

	# A dialogue opened UNDER a panel: the panel on top owns the screen.
	mm.open_menu("ignore")
	await _frames(2)
	_check(back.visible == false, "a single panel over the Dialogue bar hides the Back chip")
	mm.call("close_all_menus")
	await _frames(2)
	mm.pop_interaction(dialog_like)
	await _frames(1)
	_check(back.visible == false, "closing the Dialogue bar leaves no Back chip")
	dialog_like.queue_free()

	# --- 3. the real Dialogue panel names its door CloseButton -------------
	var dialog_src := FileAccess.get_file_as_string("res://ui/components/dialog_ui.gd")
	_check(dialog_src.contains("close_btn.name = \"CloseButton\""),
		"the Dialogue bar names its close door CloseButton (the door the manager reads)")

	hud.queue_free()
	await _frames(2)
