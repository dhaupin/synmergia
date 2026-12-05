## test_input_law - ONE KEY, ONE JOB.
##
## Before the law carried the whole table, two tables disagreed on four keys:
## Q was dodge AND quests, J was quests AND the chronicle, O was settings AND
## friends, ESC was settings AND the back stack. Every clash is a key that does
## the wrong thing for one of the two players who pressed it.
##
## Legs, all measured on the real table and the real autoloads:
##   1. UNIQUE -- no two bindings share a key, except the two named in
##      SHARED_KEYS (TAB, U), and those carry a written tie-break.
##   2. RESOLVED -- the four old clashes each name exactly one owner.
##   3. COMPLETE -- every HUD action reaches a MenuManager panel or one of the
##      four HUD children/back-stack specials, and no action falls through.
##   4. ONE SOURCE -- hud_hotkeys.gd holds no keycode match, and
##      input_manager.gd holds no copy of the defaults.
##   5. LIVE -- every non-panel binding is a real InputMap action bound to the
##      law's key, and a saved rebind changes what the dispatcher resolves.
##
##   sh ./scripts/godot_test_runner.sh test_input_law -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"
const MANAGER_PATH := "res://core/autoload/input_manager.gd"

var _pass := 0
var _fail := 0
var _im: Node = null
var _pc: Node = null
var _touched: Array = []


func _initialize() -> void:
	print("=== INPUT LAW ===")
	await process_frame
	_im = root.get_node_or_null("InputManager")
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("InputManager autoload present", _im != null)
	_ok("PlayerConfig autoload present", _pc != null)
	if _im == null or _pc == null:
		_finish()
		return
	_test_unique()
	_test_resolved()
	_test_complete()
	_test_one_source()
	await _test_live()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)
	if not _touched.has(key):
		_touched.append(key)


func _event_for(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = true
	return ev


## --- 1. UNIQUE ------------------------------------------------------------

func _test_unique() -> void:
	print("--- no key does two jobs ---")
	var clashes: Array = KeybindLaw.duplicate_keys()
	var names: Array = []
	for clash in clashes:
		names.append("%d=%s" % [int(clash["key"]), str(clash["actions"])])
	_ok("no two bindings share a key", clashes.is_empty(), str(names))
	_ok("the table is big enough to be worth a gate",
		KeybindLaw.setting_keys().size() + KeybindLaw.other_actions().size() >= 40,
		"%d bindings" % (KeybindLaw.setting_keys().size() + KeybindLaw.other_actions().size()))
	_ok("TAB's share is named with its tie-break",
		KeybindLaw.SHARED_KEYS.has(KEY_TAB) and String(KeybindLaw.SHARED_KEYS[KEY_TAB]).length() > 20)
	_ok("U's share is named with its tie-break",
		KeybindLaw.SHARED_KEYS.has(KEY_U) and String(KeybindLaw.SHARED_KEYS[KEY_U]).contains("dismount"))


## --- 2. RESOLVED ----------------------------------------------------------

func _test_resolved() -> void:
	print("--- the four old clashes each name one owner ---")
	# Q is dodge, so a body in combat can dodge without opening a panel.
	_ok("Q is dodge", KeybindLaw.setting_for("dodge") == "key_dodge",
		KeybindLaw.setting_for("dodge"))
	_ok("and Q is not also a panel stop", KeybindLaw.other_action_for_key(KEY_Q) == "",
		KeybindLaw.other_action_for_key(KEY_Q))
	# J is the quest log.
	_ok("J is the quest log", KeybindLaw.setting_for("open_quests") == "key_quest_log",
		KeybindLaw.setting_for("open_quests"))
	_ok("and J is not also a panel stop", KeybindLaw.other_action_for_key(KEY_J) == "",
		KeybindLaw.other_action_for_key(KEY_J))
	_ok("the chronicle moved off J to F7", KeybindLaw.other_key("open_chronicle") == KEY_F7,
		str(KeybindLaw.other_key("open_chronicle")))
	# R is the ultimate's key (a Settings row the action bar prints), so the
	# trade window moved to F6 rather than sharing it.
	_ok("R is the ultimate", KeybindLaw.default_for("key_ultimate") == KEY_R,
		str(KeybindLaw.default_for("key_ultimate")))
	_ok("and R is not also the trade window", KeybindLaw.other_key("open_trade") == KEY_F6,
		str(KeybindLaw.other_key("open_trade")))
	# O is settings.
	_ok("O is settings", KeybindLaw.action_for("key_settings") == "open_settings"
		and KeybindLaw.default_for("key_settings") == KEY_O,
		str(KeybindLaw.default_for("key_settings")))
	_ok("and O is not also the friends action",
		KeybindLaw.action_for("key_social") == "open_friends"
		and KeybindLaw.default_for("key_social") == KEY_F,
		str(KeybindLaw.default_for("key_social")))
	# ESC is the back stack.
	_ok("ESC is the back stack", KeybindLaw.other_key("close_ui") == KEY_ESCAPE,
		str(KeybindLaw.other_key("close_ui")))
	_ok("and no rebindable row claims ESC", KeybindLaw.setting_for("close_ui") == "",
		KeybindLaw.setting_for("close_ui"))


## --- 3. COMPLETE ----------------------------------------------------------

func _test_complete() -> void:
	print("--- every HUD action reaches something ---")
	var missing: Array = []
	var served := 0
	for setting_key in KeybindLaw.setting_keys():
		var action: String = KeybindLaw.action_for(String(setting_key))
		if not action.begins_with("open_"):
			continue
		if KeybindLaw.panel_for(action) == "" and KeybindLaw.hud_special_for(action) == "":
			missing.append(action)
		else:
			served += 1
	for action in KeybindLaw.other_actions():
		var act := String(action)
		if not act.begins_with("open_") and act != "close_ui":
			continue
		if KeybindLaw.NOT_A_PANEL.has(act):
			# `open_chat` focuses the chat field; it is deliberately not a panel.
			continue
		if KeybindLaw.panel_for(act) == "" and KeybindLaw.hud_special_for(act) == "":
			missing.append(act)
		else:
			served += 1
	_ok("every open_* action resolves to a panel or a HUD child", missing.is_empty(), str(missing))
	_ok("and there are enough of them to prove the walk ran", served >= 20, "%d actions" % served)
	_ok("the back stack is a HUD special", KeybindLaw.hud_special_for("close_ui") == "back")
	_ok("the three HUD children are specials, not panels",
		KeybindLaw.hud_special_for("open_map") == "world_map"
		and KeybindLaw.hud_special_for("open_settings") == "settings"
		and KeybindLaw.hud_special_for("open_combat_log") == "combat_log")
	_ok("the map and settings key comes from their row, not a second listing",
		not KeybindLaw.is_other_action("open_settings")
		and not KeybindLaw.is_other_action("open_map"))
	_ok("a non-panel action refuses to name a panel", KeybindLaw.panel_for("sprint") == ""
		and KeybindLaw.panel_for("open_chat") == "")
	# The two bindings nothing ever read are gone rather than carried.
	_ok("no action claims a key the game does not use",
		not KeybindLaw.is_other_action("sit") and not KeybindLaw.is_other_action("emote")
		and KeybindLaw.other_action_for_key(KEY_Z) == ""
		and KeybindLaw.other_action_for_key(KEY_SLASH) == "",
		"Z=%s /=%s" % [KeybindLaw.other_action_for_key(KEY_Z), KeybindLaw.other_action_for_key(KEY_SLASH)])


## --- 4. ONE SOURCE --------------------------------------------------------

func _test_one_source() -> void:
	print("--- one table: the HUD and the manager keep no copy ---")
	var hotkeys := FileAccess.get_file_as_string(HOTKEYS_PATH)
	var manager := FileAccess.get_file_as_string(MANAGER_PATH)
	_ok("the HUD reads the law", hotkeys.contains("KeybindLaw"))
	_ok("the HUD holds no keycode match", not hotkeys.contains("match keycode:"))
	_ok("the HUD dispatches by action", hotkeys.contains("_dispatch(action)"))
	_ok("the HUD resolves a key through the table",
		hotkeys.contains("_action_for_key") and hotkeys.contains("other_action_for_key"))
	_ok("the manager keeps no copy of the defaults",
		not manager.contains("\"sprint\": [KEY_SHIFT]") and manager.contains("_seed_keybindings"))
	_ok("the manager seeds the dispatch table from the law",
		manager.contains("KeybindLaw.other_actions()"))


## --- 5. LIVE --------------------------------------------------------------

func _test_live() -> void:
	print("--- the table is the map that is really bound ---")
	var unbound: Array = []
	var wrong: Array = []
	for action in KeybindLaw.other_actions():
		var act := String(action)
		var key: int = KeybindLaw.other_key(act)
		if not InputMap.has_action(act):
			unbound.append(act)
			continue
		if key > 0 and not _im.get_keybind(act).has(key):
			wrong.append("%s=%s" % [act, str(_im.get_keybind(act))])
	_ok("every non-panel action exists in InputMap", unbound.is_empty(), str(unbound))
	_ok("and its dispatch key is the law's key", wrong.is_empty(), str(wrong))

	# A rebind reaches the HUD's resolver: the saved row is what the dispatcher
	# asks, so the key the player edited is the key that opens the panel.
	_write("key_social", KEY_G)
	_im.apply_keybind("key_social")
	_ok("a saved rebind is what the resolver answers (G opens friends)",
		_im.matches_setting(_event_for(KEY_G), "key_social"))
	_ok("and the old key stops answering (F is not friends while rebound)",
		not _im.matches_setting(_event_for(KEY_F), "key_social"))
	_write("key_social", KEY_F)
	_im.apply_keybind("key_social")
	_ok("restoring the row restores its key",
		_im.matches_setting(_event_for(KEY_F), "key_social"))


func _finish() -> void:
	for key in _touched:
		_write(String(key), KeybindLaw.default_for(String(key)))
	if _im != null:
		_im.apply_keybinds()
	print("=== INPUT LAW SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
