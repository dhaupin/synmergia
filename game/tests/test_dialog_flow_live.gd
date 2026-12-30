## test_dialog_flow_live - the first conversation, on the real HUD.
##
## Walks the Village Elder's shipped tree through the REAL DialogService and the
## REAL HudLayer (so MenuManager's back stack is in the picture) and pins four
## defects measured on 2026-12-12:
##
##  1. Two dialog panels. A HUD holds the DialogUI that `hud_layer.tscn` places
##     AND the one MenuManager builds. Both bound the same service signals, so
##     ONE Talk opened two panels at the same rect (two close paths, two
##     accessibility trees). Exactly one copy may arm.
##  2. Escape did nothing to the dialog and asked "Leave the world?" over it:
##     the panel was not on the back-gesture stack (measured: exit_modal=true,
##     dialog visible=true).
##  3. An unknown dialogue id painted a fabricated "Hello, traveler!" tree.
##  4. Closing the panel never ended the conversation, so `dialogue_ended` never
##     fired and a TALK objective got no credit.
##
## Run: godot --headless --path . --script res://tests/test_dialog_flow_live.gd

extends SceneTree

const NPC := "npc_village_elder"
const DIALOGUE := "village_elder_greeting"
const FIRST_TEXT := "Greetings, young one."
const SECOND_TEXT := "We are a small community"
const THIRD_TEXT := "Indeed we do."

var _pass: int = 0
var _fail: int = 0
var _hud: Node = null
var _mm: Node = null
var _svc: Node = null

func _initialize() -> void:
	await process_frame
	await _run()
	print("--- DIALOG FLOW LIVE: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _press(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	root.push_input(ev)
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)
	await _frames(2)

## Every live copy of dialog_ui.gd in the tree.
func _copies() -> Array:
	var out: Array = []
	for node in root.find_children("*", "", true, false):
		var scr = node.get_script()
		if scr != null and str(scr.resource_path).ends_with("ui/components/dialog_ui.gd"):
			out.append(node)
	return out

func _visible_copies() -> Array:
	var out: Array = []
	for node in _copies():
		if node.visible:
			out.append(node)
	return out

func _exit_modal() -> Node:
	for i in _mm.get("_interactions"):
		if is_instance_valid(i) and i.name == "ExitConfirm":
			return i
	return null

func _button_texts(ui: Node) -> Array:
	var out: Array = []
	for child in ui._choice_buttons.get_children():
		if is_instance_valid(child) and not child.is_queued_for_deletion():
			out.append(str(child.text))
	return out

func _start() -> bool:
	var ok: bool = _svc.start_dialogue(NPC, DIALOGUE)
	await _frames(2)
	return ok

func _run() -> void:
	_hud = load("res://ui/hud/hud_layer.tscn").instantiate()
	root.add_child(_hud)
	await _frames(4)
	_mm = _hud.get_node_or_null("MenuManager")
	_svc = root.get_node_or_null("DialogService")
	_check(_mm != null and _svc != null, "the real HUD and DialogService are up")
	if _mm == null or _svc == null:
		return
	var ui: Node = _mm.get_node_or_null("DialogUI")
	_check(ui != null, "MenuManager owns a DialogUI")
	if ui == null:
		return

	# --- 1) ONE copy arms, one panel paints --------------------------------
	# Round 75 deleted the HUD scene's second copy and the dead HudLayer
	# `show_dialog()` with it: one panel per concept. This leg now pins the END
	# state (round 74 pinned the defect it was fixing).
	_check(_copies().size() == 1,
		"the HUD ships exactly ONE DialogUI node (measured %d at %s)" % [
			_copies().size(), str(_copies().map(func(c): return str(c.get_path())))])
	_check(_mm.get_node_or_null("DialogUI") != null,
		"the one DialogUI lives under MenuManager")
	var started: bool = await _start()
	_check(started, "the shipped elder dialogue starts")
	_check(_visible_copies().size() == 1,
		"ONE panel is visible, not two (measured %d at %s)" % [
			_visible_copies().size(), str(_copies().map(func(c): return str(c.get_path())))])
	_check(ui.visible, "the visible copy is the one MenuManager resolves")
	_check(ui.is_open(), "the panel reports itself open")

	# --- 2) The first node, in words ---------------------------------------
	_check(str(ui._speaker_label.text) == "Village Elder",
		"the speaker is the elder, not 'NPC' (measured '%s')" % str(ui._speaker_label.text))
	var text: String = ui._text_rich_label.get_parsed_text()
	_check(text.begins_with(FIRST_TEXT),
		"the first line is the authored greeting (measured '%s')" % text.substr(0, 40))
	var texts: Array = _button_texts(ui)
	_check(texts.size() == 7, "seven replies are offered (measured %s)" % str(texts))
	_check(texts == ["What is this place?", "Do you have work for me?", "What does the Gloamwood hide?", "What does the Concord expect of Haven?", "What is the ring of stone at Haven's edge?", "Where should I walk next?", "Farewell."],
		"the replies are the authored words (measured %s)" % str(texts))
	var a11y_ok := true
	for child in ui._choice_buttons.get_children():
		if not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		var name := str(child.accessibility_name)
		if not name.begins_with("Say: "):
			a11y_ok = false
	_check(a11y_ok, "every reply tells a screen reader its words")

	# --- 3) Every reply leads somewhere, depth 3, bounded -------------------
	# Measured transcript: 0 -> 1 (what is this place), 0 -> 2 (work), 0 -> -1
	# (farewell). Each destination is a real node; a bounded walk cannot loop.
	await _start()
	ui._choice_buttons.get_child(0).pressed.emit()
	await _frames(2)
	text = ui._text_rich_label.get_parsed_text()
	_check(text.begins_with(SECOND_TEXT), "reply 1 reaches the authored answer (measured '%s')" % text.substr(0, 40))
	_check(ui._continue_btn.visible, "a choice-less node offers Continue")

	await _start()
	ui._choice_buttons.get_child(1).pressed.emit()
	await _frames(2)
	text = ui._text_rich_label.get_parsed_text()
	_check(text.begins_with(THIRD_TEXT), "reply 2 reaches the authored answer (measured '%s')" % text.substr(0, 40))

	await _start()
	ui._choice_buttons.get_child(6).pressed.emit()
	await _frames(2)
	_check(not ui.visible and not ui.is_open(),
		"'Farewell.' closes the conversation (measured visible=%s)" % str(ui.visible))
	_check(_svc.get_current_node().is_empty(),
		"the service is out of the conversation after the farewell")

	# A bounded walk from the first node: every reachable node has words.
	var reachable := 0
	var blank := 0
	for branch in range(3):
		await _start()
		for step in range(2):
			var buttons: Array = _button_texts(ui)
			if buttons.is_empty() or branch >= buttons.size():
				break
			ui._choice_buttons.get_child(branch).pressed.emit()
			await _frames(2)
			if not ui.visible:
				break
			reachable += 1
			if ui._text_rich_label.get_parsed_text().strip_edges() == "":
				blank += 1
	_check(reachable >= 2 and blank == 0,
		"the bounded walk paints %d node(s), %d blank" % [reachable, blank])

	# --- 4) Continue advances, and the last one closes ----------------------
	await _start()
	ui._choice_buttons.get_child(0).pressed.emit()
	await _frames(2)
	ui._continue_btn.pressed.emit()
	await _frames(2)
	_check(ui.visible and ui._text_rich_label.get_parsed_text().begins_with(THIRD_TEXT),
		"Continue advances to the next authored node")
	ui._continue_btn.pressed.emit()
	await _frames(2)
	_check(ui.visible and ui._text_rich_label.get_parsed_text().begins_with("The Gloamwood is older"),
		"Continue reaches the new second-tier Elder answer")
	_check(not ui._continue_btn.visible,
		"a second-tier node offers replies, not Continue")
	_svc.end_dialogue()
	await _frames(2)
	# A tree whose last node is choice-less still ends on Continue.
	_svc.start_dialogue("npc_merchant_general", "merchant_greeting")
	await _frames(2)
	ui._choice_buttons.get_child(0).pressed.emit()
	await _frames(2)
	_check(ui.visible and ui._continue_btn.visible, "the last node keeps Continue")
	ui._continue_btn.pressed.emit()
	await _frames(2)
	_check(not ui.visible and _svc.get_current_node().is_empty(),
		"Continue past the last node ends the conversation")

	# --- 5) Escape closes the dialog, and asks nothing else ----------------
	await _start()
	_check(ui.visible, "the conversation is up before Escape")
	_check(_mm.get("_interactions").has(ui),
		"the dialog is on the back-gesture stack while it is up")
	await _press(KEY_ESCAPE)
	_check(not ui.visible and not ui.is_open(),
		"Escape closes the dialog (measured visible=%s)" % str(ui.visible))
	_check(_exit_modal() == null,
		"Escape does not ask 'Leave the world?' over a live conversation")
	_check(_svc.get_current_node().is_empty(),
		"closing with Escape ends the conversation (dialogue_ended fires)")
	_check(not _mm.any_ui_open(), "nothing is left open after Escape")
	_check(not _mm.get("_interactions").has(ui),
		"the dialog leaves the back-gesture stack when it closes")

	# --- 6) A re-open starts at the first node -----------------------------
	await _start()
	_check(_button_texts(ui).size() == 7 and ui._text_rich_label.get_parsed_text().begins_with(FIRST_TEXT),
		"a re-open starts at the first node, not where the last talk ended")
	# --- 9) The panel fits the window (measured WHILE open: a hidden container
	# does not sort, so a closed panel's size is the previous state).
	await _frames(3)
	var vr: Rect2 = ui.get_viewport().get_visible_rect()
	var pr: Rect2 = ui.get_global_rect()
	_check(vr.encloses(pr), "the panel sits inside the window (panel %s)" % str(pr))
	var panel: Control = ui.get_node_or_null("Panel")
	_check(panel != null and panel.get_combined_minimum_size().y <= panel.size.y + 0.5,
		"the panel is tall enough for its content (min %s, size %s)" % [
			str(panel.get_combined_minimum_size()) if panel else "?", str(panel.size) if panel else "?"])
	ui.close()
	await _frames(2)

	# --- 7) An unknown dialogue id is refused, not faked -------------------
	var before_visible: bool = ui.visible
	ui.show_dialog(NPC, "no_such_dialogue")
	await _frames(2)
	_check(not ui.visible and not before_visible,
		"an unknown dialogue id opens nothing (measured visible=%s)" % str(ui.visible))
	_check(not ui._text_rich_label.get_parsed_text().begins_with("Hello, traveler!"),
		"no fabricated 'Hello, traveler!' tree is painted")
	_check(_svc.get_current_node().is_empty(),
		"an unknown id leaves the service out of a conversation")

	# --- 8) A node with no speaker names the body it came from -------------
	ui._current_npc_id = NPC
	ui._show_node_data({"text": "A line with no speaker.", "choices": []})
	_check(str(ui._speaker_label.text) == "Village Elder",
		"a speaker-less node names the NPC (measured '%s')" % str(ui._speaker_label.text))

	# --- 10) Opening a panel from a reply closes the dialog -------------
	# The banker's "Open the vault." reply leaves its next node non-terminal;
	# the dialog stayed painted over the Bank panel and hid the vault grid.
	var bank_started: bool = _svc.start_dialogue("npc_banker_village", "village_banker_intro")
	await _frames(2)
	_check(bank_started and ui.visible, "the banker intro opens its dialog")
	if bank_started:
		ui._choice_buttons.get_child(0).pressed.emit()
		await _frames(3)
		_check(not ui.visible and not ui.is_open(),
			"a reply that opens the vault closes the dialog box")
		_check(_svc.get_current_node().is_empty(),
			"the banker conversation ends when the vault opens")
		var bank_ui: Node = _mm.get_node_or_null("BankUI")
		_check(bank_ui != null and bank_ui.visible,
			"the Bank panel is open and no dialog covers it")
		if bank_ui != null and bank_ui.visible:
			_mm.close_menu("bank")
			await _frames(2)

	_hud.queue_free()
	await _frames(2)
