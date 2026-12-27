extends SceneTree

## test_menu_back_stack - every MenuManager panel leaves the back stack when it
## closes itself, and the O key opens Settings ON the stack.
##
## MenuManager keeps the one stack of open panels: ESC / Android back / web
## back pop it, the HUD Back button shows while it is non-empty, and the touch
## HUD only re-arms once it is empty. A panel that closes itself (its X, its
## Save/Cancel) reports through panel_closed. Settings, Titles, the dialog and
## the shop never had that connection, so after closing one with its own X the
## stack kept a ghost entry: the Back button stayed up, the next ESC "closed"
## the already-hidden panel, and UIPanel.close saw a non-empty stack and left
## the touch controls dead. And the O hotkey toggled Settings directly, off the
## stack, so ESC with Settings open skipped it and asked "Leave the world?".
##
## Run: godot --headless --path . --script res://tests/test_menu_back_stack.gd

## The touch-HUD yield stub: InputManager is an autoload and does not exist in
## --script mode, so the only way to SEE the yield calls is a node that
## answers to the same name and records them. It stubs the transport, not
## the code under test: MenuManager and UIPanel still decide.
class YieldStub extends Node:
	var calls: Array = []

	func set_touch_hud_panels_open(open_now: bool) -> void:
		calls.append(open_now)

	func last() -> Variant:
		return calls[-1] if not calls.is_empty() else null


var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("menu_back_stack: %d passed, %d failed" % [_pass, _fail])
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

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

## Control children of MenuManager (the panels + the placeholder bars + the
## Back chip): one new Control per panel build, never a second node.
func _menu_child_count(mm: Node) -> int:
	var n := 0
	for c in mm.get_children():
		if c is Control:
			n += 1
	return n

## The live exit question, found the way the code finds it: by name on the
## interaction stack (there is no separate member any more).
func _exit_modal(mm: Node) -> Node:
	for i in mm.get("_interactions"):
		if is_instance_valid(i) and i.name == "ExitConfirm":
			return i
	return null

func _find_button(node: Node, text: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and (child as Button).text == text:
			return child
		var found := _find_button(child, text)
		if found != null:
			return found
	return null

func _press(keycode: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	root.push_input(ev)
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)
	await process_frame

func _run() -> void:
	var hud: Node = load("res://ui/hud/hud_layer.tscn").instantiate()
	root.add_child(hud)
	await _frames(4)
	var mm = hud.get_node_or_null("MenuManager")
	_check(mm != null, "the HUD carries a MenuManager")
	if mm == null:
		return
	# --- lazy panels (T096): a modal nobody opened is NOT built at boot ------
	# MenuManager used to construct ~40 hidden panels at ready (2,398 Controls
	# at spawn, 3 visible). Only the always-on chat dock and placeholder bars
	# stay eager; every modal builds on its first open.
	for lazy_name in ["InventoryUI", "CharacterStatsUI", "QuestUI", "BankUI", "LobbyUI",
			"MarketUI", "GuildUI", "TradeUI", "VotingUI", "ReportDialog", "HousingUI", "MountUI"]:
		_check(mm.get_node_or_null(lazy_name) == null,
			"lazy: %s is not built at boot" % lazy_name)
	_check(mm.get_node_or_null("ChatUI") != null, "eager: the chat dock is built at boot")
	var settings: Control = mm.get_panel_node("settings")
	_check(settings != null, "Settings is registered with MenuManager")
	if settings == null:
		return

	# A panel that closes itself leaves the stack (Settings, Titles, dialog,
	# shop -- the four with no panel_closed wiring).
	# `shop` left this list in round 76: MenuManager's always-built shop child was
	# a SECOND surface nothing could open, and it was deleted. The shop a player
	# sees is `ShopUI.open_for_offering()`, an on-demand panel with its own close;
	# `test_shop_door` owns that path.
	for id in ["settings", "titles", "dialog"]:
		var panel: Control = mm.get_panel_node(id)
		if panel == null:
			_check(false, "%s: MenuManager resolves the panel" % id)
			continue
		mm.open_menu(id)
		await process_frame
		_check(mm.get_open_panels().has(id), "%s: opening puts it on the stack" % id)
		panel.close()  # what its own X / Save / Cancel does
		await process_frame
		_check(not mm.get_open_panels().has(id),
			"%s: its own close takes it off the stack (%s)" % [id, str(mm.get_open_panels())])
	_check(mm.get_open_panels().is_empty(), "the stack is empty once every panel shut itself")
	var back: Button = mm.get("_back_button")
	_check(back != null and not back.visible, "the Back button hides with an empty stack")

	# A panel that was always wired (the bag): its X must drop the Back
	# button too, or the next tap on it asks to leave the world.
	var bag: Control = mm.get_panel_node("inventory")
	mm.open_menu("inventory")
	await process_frame
	# Round 78: the chip is for NESTED UI. A single panel owns its own X, and a
	# lone `< Back` used to stand in the middle of the world with nothing behind
	# it (the round-77 pixel pass saw it beside the bag). At the ROOT of the
	# stack it is hidden; one level down it is the way out without losing both.
	_check(not back.visible, "one panel at the root of the stack hides the Back chip")
	mm.open_menu("settings")
	await process_frame
	_check(back.visible, "a second panel one level down shows the Back chip")
	await _press(KEY_ESCAPE)
	_check(not settings.visible and bag.visible, "Back closes the topmost panel only")
	_check(not back.visible, "back at the root hides the chip again")
	bag.close()
	await process_frame
	_check(not back.visible, "closing the bag with its X hides the Back button")

	# O opens Settings on the stack; ESC then closes it instead of asking to
	# leave the world.
	settings.get_viewport().gui_release_focus()
	await _press(KEY_O)
	_check(settings.visible, "O opens Settings")
	_check(mm.get_open_panels().has("settings"),
		"O puts Settings on the stack (%s)" % str(mm.get_open_panels()))
	await _press(KEY_ESCAPE)
	_check(not settings.visible, "ESC closes Settings")
	_check(_exit_modal(mm) == null,
		"ESC with Settings open does not ask to leave the world")
	await _press(KEY_O)
	await _press(KEY_O)
	_check(not settings.visible and not mm.get_open_panels().has("settings"),
		"O twice opens then closes Settings, off the stack")

	# --- the exit question is the ONE modal ---------------------------------
	# It used to be a hand-built copy of the dialog inside MenuManager: its own
	# dim, centre, box and plain buttons, with no X, no focus, no announcement,
	# and not on the back-gesture stack. It must be the shared modal now, and a
	# second back must dismiss it.
	await _press(KEY_ESCAPE)
	var exit_modal: Node = _exit_modal(mm)
	_check(exit_modal != null, "with nothing open the back gesture asks to leave the world")
	_check(exit_modal != null and exit_modal.has_method("close_modal"),
		"the exit question is the shared modal, not a hand-built copy")
	_check(exit_modal != null and mm.get("_interactions").has(exit_modal),
		"the exit question is on the back-gesture stack")
	var exit_ok: Button = _find_button(exit_modal, "Exit")
	_check(exit_ok != null and exit_ok.theme_type_variation == "DangerButton",
		"the exit door is the danger variation")
	await _press(KEY_ESCAPE)
	_check(_exit_modal(mm) == null, "a second back dismisses the exit question")

	# --- one "is anything open" predicate ---------------------------------
	# The world map registers as an INTERACTION, not a menu panel. A panel
	# closing underneath it used to re-arm the touch HUD, which is why the map
	# re-asserted the yield every 0.5 s from _process. It must not re-arm now.
	# InputManager is an autoload, so /root/InputManager already exists. Park the
	# real one and put a recording node at that path: every yield decision
	# resolves it BY PATH, so the swap is transparent and the calls become
	# observable (headless has no joystick to inspect).
	var real_im := root.get_node_or_null("/root/InputManager")
	if real_im != null:
		real_im.name = "InputManagerParked"
	var stub := YieldStub.new()
	stub.name = "InputManager"
	root.add_child(stub)
	var fake_map := Node.new()
	fake_map.name = "FakeInteraction"
	root.add_child(fake_map)
	mm.push_interaction(fake_map)
	await process_frame
	_check(mm.any_ui_open(), "an interaction alone counts as open UI")
	_check(back.visible, "the Back button shows for an interaction with no panel")

	mm.open_menu("inventory")
	await process_frame
	bag.close()
	await process_frame
	_check(mm.get_open_panels().is_empty(), "the bag left the stack under the interaction")
	_check(not stub.calls.is_empty(), "the yield decision reaches InputManager at all")
	_check(stub.last() != false,
		"closing the last panel does not re-arm the touch HUD under an interaction")

	mm.pop_interaction(fake_map)
	await process_frame
	_check(not mm.any_ui_open(), "nothing is open once the interaction is popped")
	_check(not back.visible, "the Back button hides once nothing is open")
	mm.open_menu("inventory")
	await process_frame
	bag.close()
	await process_frame
	_check(stub.last() == false,
		"with nothing left open the last panel close re-arms the touch HUD")
	root.remove_child(stub)
	stub.free()
	if real_im != null:
		real_im.name = "InputManager"
	fake_map.queue_free()

	# --- lazy panels: one build, one stack entry, own close leaves the stack --
	var lazy_ids := ["character", "quests", "guild", "friends", "party", "mounts",
		"faction", "achievement", "lobby", "market", "voting", "report", "rooms"]
	for id in lazy_ids:
		var child_before: int = _menu_child_count(mm)
		mm.open_menu(id)
		await process_frame
		var built: Control = mm.get_panel_node(id)
		_check(built != null and built.is_inside_tree(), "lazy: opening '%s' builds its panel" % id)
		_check(mm.get_open_panels().has(id), "lazy: '%s' is on the open stack" % id)
		_check(_menu_child_count(mm) == child_before + 1,
			"lazy: '%s' adds exactly one node (%d -> %d)" % [id, child_before, _menu_child_count(mm)])
		var first_id: int = built.get_instance_id() if built != null else 0
		mm.close_menu(id)
		await process_frame
		_check(not mm.get_open_panels().has(id), "lazy: closing '%s' leaves the stack" % id)
		mm.open_menu(id)
		await process_frame
		var again: Control = mm.get_panel_node(id)
		_check(again != null and again.get_instance_id() == first_id and _menu_child_count(mm) == child_before + 1,
			"lazy: reopening '%s' reuses the one panel" % id)
		mm.close_menu(id)
		await process_frame
	_check(not mm.any_ui_open(), "lazy: the stack is empty after every lazy panel closed")

	# A panel built AFTER a live settings change receives the CURRENT trio: the
	# boot broadcast ran before the panel existed.
	var pc = root.get_node_or_null("PlayerConfig")
	if pc != null and pc.has_method("set_account_setting"):
		pc.set_account_setting("ui_text_scale", 1.25, false)
		mm._on_text_scale_changed(1.25)
		var late: Control = mm.get_panel_node("container")
		await process_frame
		_check(late != null and absf(float(late.get("_text_scale")) - 1.25) < 0.001,
			"lazy: a panel built after the settings change takes the current text scale (%s)"
				% str(late.get("_text_scale") if late != null else null))
		pc.set_account_setting("ui_text_scale", 1.0, false)
		mm._on_text_scale_changed(1.0)
	else:
		_check(false, "lazy: PlayerConfig is present to change the text scale")

	hud.queue_free()
	await _frames(2)
