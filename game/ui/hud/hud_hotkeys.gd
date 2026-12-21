## HudHotkeys - the HUD's dispatcher. It owns NO key table.
##
## Every key it acts on is resolved through `core/input/keybind_law.gd`: the
## rebindable rows are read from the player's saved keycode (via
## `InputManager.matches_setting`), and the rows the panel does not author come
## from the law's `OTHER_BINDINGS`. The old version matched raw keycodes here,
## which is why seven `open_*` rows in Settings bound a real InputMap action
## and still did nothing: the HUD never asked the table, so a rebind was
## shadowed by this file's own copy. It also meant the two tables could
## disagree on a key, and they did -- Q was dodge AND quests, J was quests AND
## the chronicle, O was settings AND friends, ESC was settings AND the back
## stack. The law now resolves each clash once; this file only dispatches.
##
## Keymap (authored in KeybindLaw): ESC back stack, I inventory, C character,
## P party, G guild, F friends, J quests, B bank, K skill academy, H blacksmith,
## M world map, Home faction, O settings, Y achievements, X transfer, R trade,
## T titles, V sky almanac, L lobby, U stable (or dismount when mounted),
## F3 waypoints, F4 session, F5 room board, F7 chronicle, F8 combat log,
## F9 vote board, TAB the panel ring / targeting.
##
## Every HUD stop in KeybindLaw needs a case HERE, or the key resolves and
## then does nothing. `test_panel_openers` walks the law and fails a special
## with no case by name.
##
## The phase matters: this runs in `_unhandled_input`, so a focused text field
## eats the key first and typing "q" in chat cannot open the quest log. TAB is
## the one exception, dispatched from `_input` (see below).
extends Node

const KeybindLaw = preload("res://core/input/keybind_law.gd")

var _hud: CanvasLayer
var _mm: Node
var _admin_toolbar: Node
var _world_map: Node
var _chat: Node
## The last refusal this dispatcher logged, so a held key does not print per
## frame (an empty string means the last key was taken).
var _refusal_logged: String = ""


func bind(hud: CanvasLayer) -> void:
	_hud = hud
	_mm = hud.get_node_or_null("MenuManager")
	_admin_toolbar = hud.get_node_or_null("AdminToolbar")
	_world_map = hud.get_node_or_null("WorldMap")
	_chat = hud.get_node_or_null("ChatUI")
	# No FactionUI/AchievementUI read here: the scene carries no such node any
	# more, MenuManager owns both panels, and these two refs were never read.
	set_process_unhandled_input(true)


## TAB is dispatched from `_input`, not `_unhandled_input`. The viewport
## resolves its own `ui_focus_next` during GUI input, which runs after
## `_input` and before `_unhandled_input`: a ring step taken in
## `_unhandled_input` would be the SECOND stop of one press. The menus hit
## the same law (test_menu_tab_focus). Every other key stays unhandled so a
## text field eats it first.
##
## TAB stays a literal here on purpose: we are racing the ENGINE's focus walk,
## and the key that starts that walk is not one the player can rebind.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var k: InputEventKey = event
	if not k.pressed or k.echo:
		return
	var keycode: int = k.physical_keycode
	if keycode == 0:
		keycode = k.keycode
	if keycode != KEY_TAB:
		return
	_handle_tab_cycling(k.shift_pressed)
	# Consumed even with no panel up: in-game Tab belongs to the panel ring or
	# to the player's target cycling (polled, so it never sees this event),
	# never to the viewport's own focus walk, which would grab the first HUD
	# control mid-play.
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var k: InputEventKey = event
	if not k.pressed or k.echo:
		return
	var action := _action_for_key(k)
	if action == "":
		return
	# A key that means two things is REFUSED, not swallowed. The law keeps the
	# authored DEFAULTS unique, but a player's saved rebind can still put a HUD
	# stop on a key a body polls (quests on Q) or two HUD stops on one key. This
	# dispatcher runs in _unhandled_input and swallowing such a key is how a
	# rebind silently kills dodge or walk -- so the body keeps the key and the
	# player is told why, once.
	var refusal := refusal_for(k, _input_manager())
	if refusal != "":
		_refuse_once(refusal)
		return
	_refusal_logged = ""
	# Only a key this dispatcher really serves is swallowed: movement, sprint,
	# abilities and targeting share this phase with the body's poll, and eating
	# one of those would kill the action it belongs to.
	get_viewport().set_input_as_handled()
	_dispatch(action)


## The action a key means, resolved through the law in two passes: the
## rebindable rows first (they read the player's saved keycode, so the table
## the player edited is the authority), then the rows the panel does not author.
func _action_for_key(event: InputEventKey) -> String:
	var im := _input_manager()
	if im != null:
		for setting_key in KeybindLaw.setting_keys():
			var action := KeybindLaw.action_for(String(setting_key))
			if action == "" or not _is_hud_action(action):
				continue
			if im.matches_setting(event, String(setting_key)):
				return action
	var keycode: int = event.physical_keycode
	if keycode == 0:
		keycode = event.keycode
	var other := KeybindLaw.other_action_for_key(keycode)
	return other if _is_hud_action(other) else ""


## Every action a key means RIGHT NOW, split by owner. The law keeps the
## authored defaults unique; a player's saved rebind can still put two bindings
## on one key, and this is the one door that sees it. `im` is the InputManager
## (it reads the saved keycode); without one the law's defaults answer.
static func claims_for_key(event: InputEventKey, im: Node) -> Dictionary:
	var hud: Array = []
	var gameplay: Array = []
	var code: int = event.physical_keycode
	if code == 0:
		code = event.keycode
	for setting_key in KeybindLaw.setting_keys():
		var action := KeybindLaw.action_for(String(setting_key))
		if action == "":
			continue
		var matches := false
		if im != null and im.has_method("matches_setting"):
			matches = bool(im.matches_setting(event, String(setting_key)))
		else:
			matches = KeybindLaw.default_for(String(setting_key)) == code
		if not matches:
			continue
		if _is_hud_action(action):
			hud.append(action)
		else:
			gameplay.append(action)
	for action in KeybindLaw.other_actions():
		if KeybindLaw.other_key(String(action)) != code:
			continue
		if _is_hud_action(String(action)):
			hud.append(String(action))
		else:
			gameplay.append(String(action))
	return {"hud": hud, "gameplay": gameplay}


## "" when the HUD may take this key; otherwise the reason it must NOT, BY
## NAME. Two HUD stops on one key means neither is taken (the player cannot say
## which they meant); a HUD stop sharing a key with a body action means the body
## keeps it (a key that dodges must dodge).
static func refusal_for(event: InputEventKey, im: Node) -> String:
	var claims := claims_for_key(event, im)
	var hud: Array = claims["hud"]
	var gameplay: Array = claims["gameplay"]
	var code: int = event.physical_keycode
	if code == 0:
		code = event.keycode
	if hud.size() > 1:
		return "key %d means %s: two HUD stops on one key, so neither is taken" % [code, ", ".join(hud)]
	if hud.size() == 1 and gameplay.size() > 0:
		return "key %d means %s and %s: the HUD leaves it to the body" % [code, String(hud[0]), ", ".join(gameplay)]
	return ""


## Say a refusal once per distinct reason. A held key repeats the event, and a
## warning per frame is noise, not a receipt.
func _refuse_once(reason: String) -> void:
	if reason == _refusal_logged:
		return
	_refusal_logged = reason
	var gl := _glog()
	if gl != null and gl.has_method("warn"):
		gl.warn("HudHotkeys: %s" % reason)


func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("GameLog"))


## True for the actions THIS file serves: a MenuManager panel, one of the three
## HUD children, or the back stack. Everything else (movement, abilities,
## targeting, sit/emote/chat) belongs to a body or to another service.
static func _is_hud_action(action: String) -> bool:
	if action == "":
		return false
	if KeybindLaw.hud_special_for(action) != "":
		return true
	return KeybindLaw.panel_for(action) != ""


func _dispatch(action: String) -> void:
	match KeybindLaw.hud_special_for(action):
		"back":
			_handle_escape()
			return
		"world_map":
			_toggle_world_map()
			return
		"settings":
			_toggle_settings()
			return
		"combat_log":
			_toggle_combat_log()
			return
		"waypoints":
			_toggle_waypoints()
			return
	if action == "open_mounts":
		_mount_or_stable()
		return
	var panel := KeybindLaw.panel_for(action)
	if panel != "":
		_toggle_panel(panel)


func _input_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("InputManager"))


## Delegate Tab to the top open panel for focus cycling. The caller consumes
## the press either way; a panel is the only in-game owner of Tab.
func _handle_tab_cycling(shift: bool) -> void:
	# If any panel is open, delegate Tab to the panel for focus cycling
	if _mm and _mm.has_method("get_open_panels"):
		var open_panels: Array = _mm.get_open_panels()
		if not open_panels.is_empty():
			var top: String = open_panels[-1]
			var panel_node: Node = _mm.get_panel_node(top)
			if panel_node and panel_node.has_method("_on_tab_pressed"):
				panel_node._on_tab_pressed(shift)
			return
	# No panel open -> do nothing here. Target cycling on Tab is owned
	# by InputManager (player_input "target_next" -> the player body).
	# Cycling here as well double-advanced the target on every press.


func _handle_escape() -> void:
	# The waypoint list and the combat log are HUD CHILDREN, not MenuManager
	# panels, so the back stack cannot see them. ESC closes the topmost thing
	# the player is looking at: a visible waypoint list goes first, then the
	# combat log only when no menu, modal, chat dock or expanded bar owns the
	# screen, then the stack runs.
	if _close_waypoints():
		return
	if _close_combat_log_if_top():
		return
	if not _mm:
		return
	# Round 8: ESC runs the FULL back stack (panel -> menu bar -> exit
	# confirm), same as Android back and the web browser back bridge --
	# one gesture, one law, all entry points.
	if _mm.has_method("request_back_internal"):
		_mm.request_back_internal()
	elif _mm.has_method("close_top_menu"):
		_mm.close_top_menu()
	elif _mm.has_method("close_all_menus"):
		_mm.close_all_menus()


## U is one gesture with two lawful meanings: mounted, the saddle poll
## (project.godot's `dismount` action, read by the body) owns it and this file
## swallows the press so the toggle does not fight it; walking, it opens the
## stable. KeybindLaw.SHARED_KEYS names this share.
func _mount_or_stable() -> void:
	# Tree lookups, not bare autoload identifiers: this file is preloaded by a
	# `--script` gate (test_hud_hotkeys), and a bare `GameManager` fails to
	# COMPILE when autoloads are absent -- which took the whole dispatcher with
	# it. The rest of this file already asks the tree.
	var rider_id := ""
	var gm := _autoload("GameManager")
	if gm != null and gm.selected_character_data:
		rider_id = str(gm.selected_character_data.id)
	var ride := _autoload("RideService")
	if ride != null and rider_id != "" \
			and ride.active_mount_id(rider_id) != "":
		return
	_toggle_panel("mounts")


func _autoload(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))


func _toggle_panel(panel_id: String) -> void:
	if not _mm:
		return
	if _mm.has_method("toggle_menu"):
		_mm.toggle_menu(panel_id)
	elif _mm.has_method("open_menu") and _mm.has_method("close_menu"):
		# Manual toggle if toggle_menu not available
		if _mm.has_method("singleton"):
			var inst = _mm.singleton()
			if inst and inst.has_method("is_panel_open"):
				if inst.is_panel_open(panel_id):
					_mm.close_menu(panel_id)
				else:
					_mm.open_menu(panel_id)
		else:
			_mm.open_menu(panel_id)


func _toggle_world_map() -> void:
	if _world_map and _world_map.has_method("toggle"):
		_world_map.toggle()
	elif _mm and _mm.has_method("toggle_menu"):
		_mm.toggle_menu("world_map")


## The combat log is a plain HUD child (not a MenuManager panel), so it owns its
## own open/close state -- and announces the flip, because a live region that
## appears or vanishes silently is a change a reader never hears.
func _toggle_combat_log() -> void:
	if _hud == null:
		return
	var log := _hud.get_node_or_null("CombatLog")
	if log != null and log.has_method("toggle_open"):
		log.toggle_open()


## F3: the waypoint list. `WaypointUI` shipped with `toggle_panel()` and no
## caller, so a player could never open it (round 75). The node is resolved by
## name wherever the HUD holds it; a missing node is logged once, not silently
## swallowed.
func _toggle_waypoints() -> void:
	var ui := _waypoint_ui()
	if ui == null:
		_refuse_once("F3 is the waypoint list, but this HUD holds no WaypointUI")
		return
	if ui.has_method("toggle_panel"):
		ui.toggle_panel()
	elif "visible" in ui:
		ui.visible = not ui.visible

## Close the combat log on Escape when it is the topmost thing on screen.
## True when this call closed it, so the back gesture stops there. A panel,
## modal, expanded chat dock or expanded menu bar keeps Escape for itself.
func _close_combat_log_if_top() -> bool:
	if _mm != null:
		if _mm.has_method("any_ui_open") and bool(_mm.any_ui_open()):
			return false
		var bar := _mm.find_child("MainMenuBar", true, false)
		if bar != null and bar.get("_is_expanded") == true:
			return false
	if _chat != null and _chat.has_method("is_collapsed") and not bool(_chat.is_collapsed()):
		return false
	if _hud == null or not is_instance_valid(_hud):
		return false
	var log := _hud.get_node_or_null("CombatLog")
	if log == null or not ("visible" in log) or not log.visible:
		return false
	if log.has_method("set_open"):
		log.set_open(false)
	else:
		log.visible = false
	return true


## Close the waypoint list if it is showing. True when this call closed it, so
## the back gesture stops there.
func _close_waypoints() -> bool:
	var ui := _waypoint_ui()
	if ui == null or not ("visible" in ui) or not ui.visible:
		return false
	if ui.has_method("hide_panel"):
		ui.hide_panel()
	else:
		ui.visible = false
	return true

func _waypoint_ui() -> Node:
	if _hud == null or not is_instance_valid(_hud):
		return null
	return _hud.get_node_or_null(NodePath("WaypointUI"))


func _toggle_settings() -> void:
	# Settings registers with MenuManager once it adopts in, so O toggles it
	# ON the back stack like every other hotkey. Toggled directly, ESC with
	# Settings open skipped it and asked "Leave the world?" over it.
	if _mm and _mm.has_method("get_panel_node") and _mm.get_panel_node("settings") != null:
		_toggle_panel("settings")
		return
	if _hud:
		# The panel re-parents into MenuManager's layer at ready (z-stack
		# law), so a direct "SettingsPanel" child lookup goes stale -- route
		# through HudLayer's dynamic resolver.
		var panel: Node = null
		if _hud.has_method("_resolve_settings_panel"):
			panel = _hud._resolve_settings_panel()
		else:
			panel = _hud.get_node_or_null("SettingsPanel")
		if panel and panel.has_method("toggle"):
			panel.toggle("")
		elif panel and panel.has_method("open"):
			panel.open("")
		elif panel:
			panel.visible = not panel.visible
