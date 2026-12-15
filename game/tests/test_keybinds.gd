## test_keybinds - the Settings > Controls keybind rows, from the row to InputMap.
##
## The defect class: the panel authored twenty-two `key_*` rows, each saved a
## keycode into PlayerConfig, and NOTHING read any of them. Worse, the action
## names the panel passed ("inventory", "quest_log", "social") were not actions
## any InputMap had, and the engine table called the backward walk
## `move_backward` while project.godot and the body poll `move_back`. So a
## rebind could never move the player even after a reader existed.
##
## Legs, all measured on the real autoloads:
##   1. SHAPE -- the law table and the panel's rows name exactly the same keys.
##   2. ACTIONS -- every row's action EXISTS in InputMap after boot, and a row
##      with a default is bound to that key; the mouse-bound row (attack) owns
##      no key event at all.
##   3. RECORD -- where the authored defaults record carries a key_* row, its
##      value equals the law's default (otherwise the record is a second source
##      and the panel/engine defaults drift).
##   4. APPLY -- a saved keycode reaches InputMap, and the joypad axis the move
##      action already owned SURVIVES (a blanket erase would kill the pad).
##   5. POLLS -- movement is read off the actions, not hardcoded WASD.
##   6. TIE-BREAK + REFUSALS -- ESC resolves to the rebindable row, an unknown
##      setting key binds nothing, and the no-consumer list is named.
##
##   sh ./scripts/godot_test_runner.sh test_keybinds -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const SettingsShape = preload("res://core/schemas/account_settings_data.gd")

## The rows the panel authors, verbatim. Kept as a literal on purpose: the law
## and the panel must agree, and a panel row added without a table entry (or a
## table entry nothing authors) fails here instead of shipping dead.
const PANEL_ROWS: Array = [
	"key_move_forward", "key_move_backward", "key_move_left", "key_move_right",
	"key_jump", "key_dodge",
	"key_attack", "key_interact",
	"key_ability_1", "key_ability_2", "key_ability_3",
	"key_ability_4", "key_ability_5", "key_ability_6",
	"key_ultimate",
	"key_inventory", "key_character", "key_skills", "key_quest_log",
	"key_map", "key_social", "key_settings",
]

var _pass := 0
var _fail := 0
var _im: Node = null
var _pc: Node = null
var _touched: Array = []


func _initialize() -> void:
	print("=== KEYBINDS ===")
	await process_frame
	_im = root.get_node_or_null("InputManager")
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("InputManager autoload present", _im != null)
	_ok("PlayerConfig autoload present", _pc != null)
	if _im == null or _pc == null:
		_finish()
		return
	_test_shape()
	_test_actions()
	_test_record_agreement()
	await _test_apply()
	_test_polls()
	_test_tie_break_and_refusals()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _read(key: String, default: Variant) -> Variant:
	return _pc.get_account_setting(key, default)


func _write(key: String, value: Variant) -> void:
	# save=false: a test run must never leave a dirty account behind.
	_pc.set_account_setting(key, value, false)
	if not _touched.has(key):
		_touched.append(key)


## The key events an action owns, ignoring its joypad / mouse events.
func _key_events(action: String) -> Array:
	var out: Array = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			out.append(ev)
	return out


func _has_non_key_event(action: String) -> bool:
	for ev in InputMap.action_get_events(action):
		if not (ev is InputEventKey):
			return true
	return false


## --- 1. SHAPE -------------------------------------------------------------

func _test_shape() -> void:
	print("--- the law table and the panel author the same rows ---")
	var law_keys: Array = []
	for k in KeybindLaw.setting_keys():
		law_keys.append(String(k))
	_ok("law declares every panel row", law_keys.size() == PANEL_ROWS.size(),
		"%d rows" % law_keys.size())
	var missing: Array = []
	for row in PANEL_ROWS:
		if not law_keys.has(row):
			missing.append(row)
	_ok("no panel row is missing from the law", missing.is_empty(), ", ".join(missing))
	var extra: Array = []
	for row in law_keys:
		if not PANEL_ROWS.has(row):
			extra.append(row)
	_ok("the law invents no row the panel never shows", extra.is_empty(), ", ".join(extra))

	var seen: Dictionary = {}
	var clashes: Array = []
	for row in law_keys:
		var action := KeybindLaw.action_for(row)
		if action == "":
			clashes.append("%s has no action" % row)
			continue
		if seen.has(action):
			clashes.append("%s and %s both drive %s" % [seen[action], row, action])
		seen[action] = row
	_ok("each row drives its own action", clashes.is_empty(), ", ".join(clashes))


## --- 2. ACTIONS -----------------------------------------------------------

func _test_actions() -> void:
	print("--- every action exists and carries the resolved key ---")
	var absent: Array = []
	for row in PANEL_ROWS:
		var action: String = KeybindLaw.action_for(row)
		if not InputMap.has_action(action):
			absent.append(action)
	_ok("every row's action exists in InputMap", absent.is_empty(), ", ".join(absent))

	var wrong: Array = []
	var no_key: Array = []
	for row in PANEL_ROWS:
		var action: String = KeybindLaw.action_for(row)
		var want := int(_read(row, KeybindLaw.default_for(row)))
		var keys := _key_events(action)
		if want <= 0:
			if not keys.is_empty():
				wrong.append("%s should own no key" % action)
			no_key.append(row)
			continue
		if keys.is_empty():
			wrong.append("%s has no key event" % action)
			continue
		var bound: int = int((keys[0] as InputEventKey).physical_keycode)
		if bound != want:
			wrong.append("%s bound %d, wanted %d" % [action, bound, want])
	_ok("boot applied every saved keycode into InputMap", wrong.is_empty(), ", ".join(wrong))
	# RESTATED (round 101): `key_attack` was the one mouse-only row, so this
	# leg asserted `no_key == ["key_attack"]`. That WAS the defect -- a
	# keyboard player could cast 1-8 but could not swing -- and the row now
	# authors Z, so the honest claim is that NOTHING is mouse-only any more.
	_ok("no binding is mouse-only any more (attack takes Z)", no_key.is_empty(),
		"no-key rows: %s" % ", ".join(no_key))
	_ok("attack exists as an action anyway", InputMap.has_action("attack"))


## --- 3. RECORD AGREEMENT --------------------------------------------------

func _test_record_agreement() -> void:
	print("--- the authored defaults record is not a second source ---")
	var checked := 0
	var drifted: Array = []
	for row in PANEL_ROWS:
		var authored = SettingsShape.get_default(row)
		if authored == null:
			continue
		checked += 1
		if int(authored) != KeybindLaw.default_for(row):
			drifted.append("%s: record %d != law %d" % [row, int(authored), KeybindLaw.default_for(row)])
	_ok("every authored key_* default equals the law default", drifted.is_empty(), ", ".join(drifted))
	print("  note  %d of %d rows are carried by the authored record" % [checked, PANEL_ROWS.size()])


## --- 4. APPLY -------------------------------------------------------------

func _test_apply() -> void:
	print("--- a saved keycode reaches InputMap, and the pad survives ---")
	# move_forward owns a joypad axis event from project.godot. Rebinding must
	# replace the KEY and leave the axis alone.
	var had_axis := _has_non_key_event("move_forward")
	_ok("move_forward starts with a non-key event (the pad axis)", had_axis)

	_write("key_move_forward", KEY_I)
	_im.apply_keybind("key_move_forward")
	var keys := _key_events("move_forward")
	var applied: bool = keys.size() == 1 and int((keys[0] as InputEventKey).physical_keycode) == KEY_I
	_ok("a saved keycode is what InputMap holds", applied,
		"%d key event(s)" % keys.size())
	_ok("the joypad axis survives the rebind", _has_non_key_event("move_forward"))
	_ok("the dispatch table followed the rebind",
		(_im.get_keybind("move_forward") as Array) == [KEY_I],
		str(_im.get_keybind("move_forward")))

	# The setting_changed fan-out is the live path the panel uses.
	_write("key_jump", KEY_T)
	var jumped := false
	for ev in _key_events("jump"):
		if int((ev as InputEventKey).physical_keycode) == KEY_T:
			jumped = true
	_ok("a settings write applies without a manual call", jumped)
	await process_frame


## --- 5. POLLS -------------------------------------------------------------

func _test_polls() -> void:
	print("--- movement reads the actions, not hardcoded WASD ---")
	Input.action_press("move_forward")
	var fwd: Vector2 = _im.get_movement_input()
	Input.action_release("move_forward")
	_ok("pressing move_forward moves the body forward", fwd.y < 0.0, "y=%.2f" % fwd.y)

	Input.action_press("move_back")
	var back: Vector2 = _im.get_movement_input()
	Input.action_release("move_back")
	_ok("pressing move_back moves the body backward", back.y > 0.0, "y=%.2f" % back.y)

	Input.action_press("move_left")
	var left: Vector2 = _im.get_movement_input()
	Input.action_release("move_left")
	_ok("pressing move_left moves the body left", left.x < 0.0, "x=%.2f" % left.x)


## --- 6. TIE-BREAK + REFUSALS ----------------------------------------------

func _test_tie_break_and_refusals() -> void:
	print("--- the rebindable row wins a shared key; unknown rows refuse ---")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	var resolved: String = _im.call("_get_keyboard_action", esc)
	# One key, one job: ESC is the back stack (`close_ui`, an internal binding)
	# and Settings moved to O. The old table had ESC meaning both.
	_ok("ESC resolves to the back stack", resolved == "close_ui", resolved)
	_ok("Settings is on O, not ESC", KeybindLaw.default_for("key_settings") == KEY_O,
		str(KeybindLaw.default_for("key_settings")))

	var refused: bool = _im.apply_keybind("key_not_a_row")
	_ok("an unknown setting key refuses", refused == false)
	_ok("and it created no action", not InputMap.has_action("key_not_a_row"))
	_ok("the law names no action for an unknown row", KeybindLaw.action_for("key_not_a_row") == "")
	# Every bound action now has a consumer: the ultimate row reaches the action
	# bar's signature slot (test_ultimate_slot), so the refusal list is empty on
	# purpose. A row added without a reader must fail this leg.
	_ok("no row is bound without a consumer",
		KeybindLaw.NO_CONSUMER_ACTIONS.is_empty(),
		str(KeybindLaw.NO_CONSUMER_ACTIONS))
	_ok("a consumed action reports a consumer", KeybindLaw.has_consumer("move_forward"))
	_ok("the ultimate row reports a consumer", KeybindLaw.has_consumer("ultimate"))


func _finish() -> void:
	# Put every row back and re-apply, so whatever runs next sees a clean map.
	for row in PANEL_ROWS:
		_write(String(row), KeybindLaw.default_for(String(row)))
	if _im != null:
		_im.apply_keybinds()
	print("=== KEYBINDS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
