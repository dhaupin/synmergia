## test_input_consumers - every bound action names its consumer.
##
## The defect this repo keeps re-learning: an action that is bound, dispatched
## and read by NOBODY. Before 2026-12-04p three dispatch entries (open_party,
## open_guild, toggle_pvp) were emitted into a signal nothing consumed, and
## `ultimate` was bound for a whole round with no consumer until the action bar
## gained its signature slot. A key that does nothing is indistinguishable, to
## a player, from a broken game.
##
## So this test walks the WHOLE law (both halves) and, for each action, names
## the code that consumes it. It fails when an action names nobody.
##
## Legs:
##   1. BOUND -- every action in the law is a real InputMap action.
##   2. DISPATCHED -- pressing its key resolves back to that action through
##      `InputManager._get_keyboard_action`, which is the path a real press
##      takes (not a re-implementation of it).
##   3. CONSUMED -- every action names a consumer: the HUD dispatch for the
##      panel/special half, the action bar for the slot half, or a literal
##      poll in the body / manager / bar for the gameplay half.
##   4. LEDGER -- the actions that are known to have NO consumer are listed by
##      name with the reason. The ledger only shrinks: an entry that gains a
##      consumer FAILS (delete its line), and a new dead action FAILS.
##   5. CONTROL -- the same audit run over a fabricated action reports it dead,
##      so a scanner that stopped discriminating cannot pass this file.
##   6. UNIQUE -- `KeybindLaw.duplicate_keys()` is empty; TAB and U keep their
##      documented double meanings.
##
##   sh ./scripts/godot_test_runner.sh test_input_consumers -j 1
##
## Exit 0 = every action has a named consumer (or a named ledger reason).
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"
const PLAYER_PATH := "res://entities/globe_player.gd"
const BAR_PATH := "res://ui/components/action_bar.gd"
const MANAGER_PATH := "res://core/autoload/input_manager.gd"

## Actions that are bound and dispatched and that NOTHING consumes, with the
## reason each one is like that today. This is a ratchet: the list only shrinks.
## A line whose action GAINS a consumer fails, so the entry cannot outlive the
## debt it records; a new dead action is not on this list and fails outright.
const DEAD_ACTIONS: Dictionary = {
	"open_chat": "bound to Enter; the dock opens from a RAW Enter read in menu_manager.gd (_input, with the focus rules), so THIS action is dispatched to nobody -- the same shadowed-by-a-literal class as the seven open_* rows",
}

var _pass := 0
var _fail := 0
var _im: Node = null
var _pc: Node = null
var _src: Dictionary = {}


func _initialize() -> void:
	print("=== INPUT CONSUMERS ===")
	await process_frame
	_im = root.get_node_or_null("InputManager")
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("InputManager autoload present", _im != null)
	if _im == null:
		_finish()
		return
	for path in [HOTKEYS_PATH, PLAYER_PATH, BAR_PATH, MANAGER_PATH]:
		_src[path] = FileAccess.get_file_as_string(path)
		_ok("read %s" % path.get_file(), String(_src[path]).length() > 200,
			"%d bytes" % String(_src[path]).length())
	_test_audit()
	_test_control()
	_test_unique()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _note(text: String) -> void:
	print("  note  %s" % text)


## Every action the law knows, settings rows first (the panel's order).
func _all_actions() -> Array:
	var out: Array = []
	for setting_key in KeybindLaw.setting_keys():
		var action := KeybindLaw.action_for(String(setting_key))
		if action != "" and not out.has(action):
			out.append(action)
	for action in KeybindLaw.other_actions():
		if not out.has(String(action)):
			out.append(String(action))
	return out


## The keycode a press of this action resolves to: the player's saved row for a
## settings action, the law's authored key otherwise.
func _key_for(action: String) -> int:
	var setting_key := KeybindLaw.setting_for(action)
	if setting_key != "":
		var code: int = KeybindLaw.default_for(setting_key)
		if _pc != null:
			code = int(_pc.get_account_setting(setting_key, code))
		return code
	return KeybindLaw.other_key(action)


## The consumer of an action, named, or "" when nothing consumes it.
func _consumer_for(action: String) -> String:
	# Half one: the HUD. A panel action resolves through one generic route, so
	# the route existing IS the consumer for every panel id the law can return.
	var panel := KeybindLaw.panel_for(action)
	if panel != "":
		if String(_src[HOTKEYS_PATH]).contains("KeybindLaw.panel_for(action)"):
			return "hud_hotkeys -> MenuManager '%s'" % panel
		return ""
	var special := KeybindLaw.hud_special_for(action)
	if special != "":
		if String(_src[HOTKEYS_PATH]).contains("\"%s\":" % special):
			return "hud_hotkeys -> %s" % special
		return ""
	# Half two: the slot actions are owned by the bar by prefix, not by name.
	if action == "ultimate":
		if String(_src[BAR_PATH]).contains("ULTIMATE_ACTION"):
			return "action_bar.use_ultimate (signature slot)"
		return ""
	if action.begins_with("ability_"):
		var body_listed := String(_src[PLAYER_PATH]).contains("\"%s\"" % action)
		var bar_parses := String(_src[BAR_PATH]).contains("static func slot_for_action")
		if body_listed and bar_parses:
			return "globe_player.use_skill + action_bar.slot_for_action"
		return ""
	# Half three: gameplay keys are named literally by their poll or handler.
	# The report carries file:line so a reader can go look, and carries EVERY
	# file that names it, because a name in a comment is not a consumer.
	return _named_in(action)


## "file:line" for every consumer-shaped source that names the action, or "".
func _named_in(action: String) -> String:
	var needle := "\"%s\"" % action
	var hits: Array = []
	for entry in [["globe_player.gd", PLAYER_PATH], ["action_bar.gd", BAR_PATH],
			["input_manager.gd", MANAGER_PATH]]:
		var lines := String(_src[entry[1]]).split("\n")
		for i in range(lines.size()):
			if String(lines[i]).contains(needle):
				hits.append("%s:%d" % [entry[0], i + 1])
				break
	return ", ".join(hits)


func _test_audit() -> void:
	print("--- every bound action names its consumer ---")
	var dead: Array = []
	var live := 0
	var debt := 0
	for action in _all_actions():
		var act := String(action)
		var key := _key_for(act)
		# 1. BOUND
		_ok("'%s' is an InputMap action" % act, InputMap.has_action(act))
		# 2. DISPATCHED -- a press of its key must resolve back to it. TAB is
		# the one key two actions share on purpose, so either answer is honest.
		if key > 0:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			ev.pressed = true
			var resolved := String(_im.call("_get_keyboard_action", ev))
			var ok_dispatch: bool = resolved == act
			if key == KEY_TAB:
				ok_dispatch = resolved == "target_previous" or resolved == "target_next"
			_ok("'%s' resolves from its key" % act, ok_dispatch, "key=%d -> %s" % [key, resolved])
		else:
			_note("'%s' owns no key (mouse-bound row)" % act)
		# 3 + 4. CONSUMED, or on the named ledger.
		var consumer := _consumer_for(act)
		if DEAD_ACTIONS.has(act):
			debt += 1
			_ok("'%s' is still on the dead ledger, as recorded" % act, consumer == "",
				"consumer=%s -- if this gained one, delete its ledger line" % consumer)
			_note("%s: %s" % [act, String(DEAD_ACTIONS[act])])
		elif consumer == "":
			dead.append(act)
		else:
			live += 1
			_ok("'%s' has a consumer" % act, true, consumer)
	_ok("no action is bound without a consumer", dead.is_empty(), str(dead))
	_ok("the audit actually walked the whole law", live + debt >= 45,
		"%d live + %d on the ledger = %d actions" % [live, debt, live + debt])
	if debt > 0:
		_note("%d action(s) on the dead ledger -- named above, not hidden" % debt)


func _test_control() -> void:
	print("--- the scanner still discriminates ---")
	# A fabricated action must report dead through the SAME function that just
	# passed 45 real ones. Without this leg, a scanner returning a consumer for
	# everything would pass the audit above.
	var fake := "__no_such_action__"
	_ok("a fabricated action reports no consumer", _consumer_for(fake) == "",
		_consumer_for(fake))
	_ok("and it is not in the law", not KeybindLaw.is_other_action(fake)
		and KeybindLaw.setting_for(fake) == "")
	# The ledger entries are found dead BY THE SAME SCAN (not by list membership),
	# so the list cannot claim debt that the code does not agree with.
	var real_dead := 0
	for action in DEAD_ACTIONS:
		if _consumer_for(String(action)) == "":
			real_dead += 1
	_ok("every ledger entry is genuinely dead to the scanner",
		real_dead == DEAD_ACTIONS.size(), "%d/%d" % [real_dead, DEAD_ACTIONS.size()])


func _test_unique() -> void:
	print("--- one key, one job ---")
	var clashes: Array = KeybindLaw.duplicate_keys()
	_ok("no two bindings share a key", clashes.is_empty(), str(clashes))
	_ok("TAB's double meaning is documented",
		KeybindLaw.SHARED_KEYS.has(KEY_TAB) and String(KeybindLaw.SHARED_KEYS[KEY_TAB]).length() > 20)
	_ok("U's dismount/stable share is documented",
		KeybindLaw.SHARED_KEYS.has(KEY_U)
		and String(KeybindLaw.SHARED_KEYS[KEY_U]).contains("dismount"))


func _finish() -> void:
	print("=== INPUT CONSUMERS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
