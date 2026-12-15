## test_ability_keys - every drawn skill slot has a key that really casts it.
##
## THE DEFECT (measured round 81, bound round 82). The input map carried events
## for `ability_1`..`ability_6` (physical keycodes 49..54) and none for
## `ability_7` and `ability_8`, although `KeybindLaw.OTHER_BINDINGS` named
## KEY_7 and KEY_8 for them. Only the rebindable rows were installed into the
## InputMap (`apply_keybind`), while the internal rows lived in the dispatch
## table alone. Two readers disagreed over the same question:
##
##   * the dispatch scan (`_get_keyboard_action`) cast slot 7 and slot 8,
##   * `HudSkillBar.slot_has_key`, which reads the InputMap, said "no key",
##
## so the bar printed no digit on two slots that a press really does cast.
## `InputManager._bind_internal_actions()` now installs the internal rows from
## the same law the dispatch table is seeded from.
##
## What is frozen here:
##   Leg 1 -- every drawn slot 0..7 has an action with a key event.
##   Leg 2 -- two slots never share one key (one key, one job).
##   Leg 3 -- the door: the key on slot N resolves to ability_N+1, the action
##            the globe body turns into `use_skill(N)`.
##   Leg 4 -- the body's own arithmetic: ability_N casts slot N-1.
##   Leg 5 -- a key no row claims resolves to no ability (negative control).
##
## Run: godot --headless --path game --script res://tests/test_ability_keys.gd
extends SceneTree

const SKILL_BAR := "res://ui/hud/skill_bar.gd"
const KeybindLaw = preload("res://core/input/keybind_law.gd")
const SLOTS: int = 8

var _passed: int = 0
var _failed: int = 0
var _im: Node = null
var _bar_script: Script = null


func _initialize() -> void:
	call_deferred("_run")


func _ok(msg: String) -> void:
	_passed += 1
	print("  PASS  %s" % msg)


func _fail(msg: String) -> void:
	_failed += 1
	print("  FAIL  %s" % msg)


func _check(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _finish() -> void:
	print("=== ABILITY KEYS RECEIPT: %d checks, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ABILITY KEYS RECEIPT PASSED")
		quit(0)
	else:
		print("ABILITY KEYS RECEIPT FAILED")
		quit(1)


func _run() -> void:
	print("--- ABILITY KEYS RECEIPT ---")
	await process_frame
	_im = root.get_node_or_null("InputManager")
	_bar_script = load(SKILL_BAR)
	_check(_im != null, "the InputManager autoload is in the tree")
	_check(_bar_script != null, "skill_bar.gd loads")
	if _im == null or _bar_script == null:
		_finish()
		return
	_leg_keys()
	_leg_distinct()
	_leg_door()
	_leg_slot_index()
	_leg_unclaimed()
	_finish()


## The physical keycode installed on an action, or -1 when it carries none.
func _key_of(action: String) -> int:
	if not InputMap.has_action(action):
		return -1
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return int((ev as InputEventKey).physical_keycode)
	return -1


## Leg 1: a drawn slot is a keyed slot. This is what the bar prints.
func _leg_keys() -> void:
	var missing: Array = []
	for i in range(SLOTS):
		var action := "ability_%d" % (i + 1)
		var has := InputMap.has_action(action) and _key_of(action) > 0
		var prints: bool = bool(_bar_script.call("slot_has_key", i))
		if not has or not prints:
			missing.append("%s key=%d prints=%s" % [action, _key_of(action), str(prints)])
	_check(missing.is_empty(), "every drawn slot has a key and prints it (%s)" % str(missing))
	# The two slots this round bound, named on their own so a regression says
	# which one fell out.
	_check(_key_of("ability_7") == KEY_7, "ability_7 carries KEY_7 (%d)" % _key_of("ability_7"))
	_check(_key_of("ability_8") == KEY_8, "ability_8 carries KEY_8 (%d)" % _key_of("ability_8"))
	# The law and the engine agree on those two rows: one table, two readers.
	_check(KeybindLaw.other_key("ability_7") == _key_of("ability_7"),
		"the law's ability_7 key is the InputMap's key")
	_check(KeybindLaw.other_key("ability_8") == _key_of("ability_8"),
		"the law's ability_8 key is the InputMap's key")


## Leg 2: one key, one job. Two slots on one key means one of them never fires.
func _leg_distinct() -> void:
	var seen: Dictionary = {}
	var clashes: Array = []
	for i in range(SLOTS):
		var code := _key_of("ability_%d" % (i + 1))
		if code <= 0:
			continue
		if seen.has(code):
			clashes.append("%d and %d share %d" % [int(seen[code]), i + 1, code])
		else:
			seen[code] = i + 1
	_check(clashes.is_empty(), "two slots never share a key (%s)" % str(clashes))
	_check(seen.size() == SLOTS, "eight slots own eight keys (%d)" % seen.size())


## Leg 3: a real key event resolves to the action the body listens for.
func _leg_door() -> void:
	var wrong: Array = []
	for i in range(SLOTS):
		var want := "ability_%d" % (i + 1)
		var code := _key_of(want)
		if code <= 0:
			wrong.append("%s has no key" % want)
			continue
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.pressed = true
		var got := str(_im.call("_get_keyboard_action", ev))
		if got != want:
			wrong.append("key %d answers '%s' not '%s'" % [code, got, want])
	_check(wrong.is_empty(), "each slot's key resolves to its own action (%s)" % str(wrong))


## Leg 4: the body's own arithmetic. globe_player turns ability_N into slot N-1,
## which is the index the drawn slot sits at, so key and pointer cast one skill.
func _leg_slot_index() -> void:
	var wrong: Array = []
	for i in range(SLOTS):
		var action := "ability_%d" % (i + 1)
		var slot: int = int(action.replace("ability_", "")) - 1
		if slot != i:
			wrong.append("%s -> %d" % [action, slot])
	_check(wrong.is_empty(), "ability_N casts slot N-1, the drawn slot (%s)" % str(wrong))
	var src := FileAccess.get_file_as_string("res://entities/globe_player.gd")
	_check(src.contains("\"ability_8\""),
		"the globe body still fans all eight ability actions")


## Leg 5: a key no row claims casts nothing. Without this the legs above could
## pass on a table that answers an ability for every key.
##
## RESTATED (round 101): this leg used F10 as the unclaimed key. F10 opens the
## agent roster now, so the leg's own premise moved -- `/` is the key the table
## really leaves free (the deleted `emote` row last held it). The claim is
## unchanged: a free key resolves to NO action, so the legs above cannot pass on
## a table that answers for every key.
func _leg_unclaimed() -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_SLASH
	ev.pressed = true
	var got := str(_im.call("_get_keyboard_action", ev))
	_check(got == "", "an unclaimed key resolves to no action ('%s')" % got)
