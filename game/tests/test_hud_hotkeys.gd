## test_hud_hotkeys - a rebind may not steal a key from the body.
##
## The law keeps the AUTHORED defaults unique (test_input_law gates that). A
## player's saved rebind is a second table, and it can put a HUD stop on a key a
## body polls -- quests on Q -- or two HUD stops on one key. The dispatcher runs
## in `_unhandled_input` and swallows what it serves, so before this gate a
## rebind could silently kill dodge or walk with no message at all.
##
## Legs, all measured on the real table and the real autoloads:
##   1. DEFAULT -- Q is dodge only, J is quests only, and J is taken.
##   2. REBIND -- a saved rebind moves the stop (K opens quests, J stops).
##   3. STOLEN -- quests on Q is REFUSED by name, and the resolver still
##      answers quests (the refusal is what stops it, not a dead resolver).
##   4. TWO STOPS -- two HUD stops on one key are refused, both named.
##   5. UNBOUND -- a key nothing claims is neither taken nor refused.
##   6. ULTIMATE -- the row has a consumer and the action bar polls it.
##   7. WIRED -- the refusal runs BEFORE the swallow in `_unhandled_input`.
##
##   sh ./scripts/godot_test_runner.sh test_hud_hotkeys -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const HotkeysScript = preload("res://ui/hud/hud_hotkeys.gd")
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"
const ACTION_BAR_PATH := "res://ui/components/action_bar.gd"

var _pass := 0
var _fail := 0
var _im: Node = null
var _pc: Node = null
var _touched: Array = []


func _initialize() -> void:
	print("=== HUD HOTKEYS ===")
	await process_frame
	_im = root.get_node_or_null("InputManager")
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("InputManager autoload present", _im != null)
	_ok("PlayerConfig autoload present", _pc != null)
	if _im == null or _pc == null:
		_finish()
		return
	_test_defaults()
	_test_rebind()
	_test_stolen_key()
	_test_two_stops()
	_test_unbound()
	_test_ultimate()
	_test_wired()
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


func _claims(code: int) -> Dictionary:
	return HotkeysScript.claims_for_key(_event_for(code), _im)


func _refusal(code: int) -> String:
	return HotkeysScript.refusal_for(_event_for(code), _im)


## --- 1. DEFAULT -----------------------------------------------------------

func _test_defaults() -> void:
	print("--- the authored table: one key, one job ---")
	var q := _claims(KEY_Q)
	_ok("Q is dodge and nothing else", q["hud"].is_empty() and q["gameplay"] == ["dodge"],
		"hud=%s gameplay=%s" % [str(q["hud"]), str(q["gameplay"])])
	_ok("Q is not refused (the body owns it)", _refusal(KEY_Q) == "", _refusal(KEY_Q))
	var j := _claims(KEY_J)
	_ok("J is the quest log and nothing else", j["hud"] == ["open_quests"] and j["gameplay"].is_empty(),
		"hud=%s gameplay=%s" % [str(j["hud"]), str(j["gameplay"])])
	_ok("J is taken by the HUD (no refusal)", _refusal(KEY_J) == "", _refusal(KEY_J))


## --- 2. REBIND ------------------------------------------------------------

func _test_rebind() -> void:
	print("--- a saved rebind moves the stop ---")
	# RESTATED (round 101): this leg rebound the quest log onto Z because Z was
	# free. Z is the BASIC ATTACK's key now, so rebinding onto it would be a
	# collision -- which is exactly what the HUD refuses, not what this leg is
	# about. `/` is the free key (the old `emote` row was removed for having no
	# consumer), so the claim -- a rebind MOVES a stop -- is unchanged.
	_write("key_quest_log", KEY_SLASH)
	_im.apply_keybind("key_quest_log")
	var z := _claims(KEY_SLASH)
	_ok("the rebind opens the quest log", z["hud"] == ["open_quests"],
		str(z["hud"]))
	_ok("and the rebind is taken with no refusal", _refusal(KEY_SLASH) == "", _refusal(KEY_SLASH))
	var j := _claims(KEY_J)
	_ok("J no longer opens it", j["hud"].is_empty(), str(j["hud"]))
	_write("key_quest_log", KEY_J)
	_im.apply_keybind("key_quest_log")
	_ok("restoring the row restores J", _claims(KEY_J)["hud"] == ["open_quests"],
		str(_claims(KEY_J)["hud"]))


## --- 3. STOLEN ------------------------------------------------------------

func _test_stolen_key() -> void:
	print("--- a rebind may not steal a body key ---")
	_write("key_quest_log", KEY_Q)
	_im.apply_keybind("key_quest_log")
	var q := _claims(KEY_Q)
	_ok("Q now means quests AND dodge", q["hud"] == ["open_quests"] and q["gameplay"] == ["dodge"],
		"hud=%s gameplay=%s" % [str(q["hud"]), str(q["gameplay"])])
	var reason := _refusal(KEY_Q)
	_ok("the dispatcher refuses it by name", reason != "", reason)
	_ok("the reason names the stop and the body action",
		reason.contains("open_quests") and reason.contains("dodge"), reason)
	# Negative control: the resolver still answers quests for Q, so the refusal
	# (not a dead resolver) is what keeps dodge alive. The pre-fix dispatcher
	# took this answer and swallowed the key.
	var hotkeys: Node = HotkeysScript.new()
	var resolved: String = hotkeys._action_for_key(_event_for(KEY_Q))
	_ok("the resolver still answers quests for Q (the refusal is the guard)",
		resolved == "open_quests", resolved)
	hotkeys.free()
	_write("key_quest_log", KEY_J)
	_im.apply_keybind("key_quest_log")


## --- 4. TWO STOPS ---------------------------------------------------------

func _test_two_stops() -> void:
	print("--- two HUD stops on one key are refused ---")
	_write("key_quest_log", KEY_I)
	_im.apply_keybind("key_quest_log")
	var i := _claims(KEY_I)
	_ok("I means inventory AND quests", i["hud"].size() == 2,
		str(i["hud"]))
	var reason := _refusal(KEY_I)
	_ok("the dispatcher refuses it by name", reason != "", reason)
	_ok("the reason names both stops",
		reason.contains("open_inventory") and reason.contains("open_quests"), reason)
	_write("key_quest_log", KEY_J)
	_im.apply_keybind("key_quest_log")
	_ok("restored: I is inventory only", _claims(KEY_I)["hud"] == ["open_inventory"],
		str(_claims(KEY_I)["hud"]))


## --- 5. UNBOUND -----------------------------------------------------------

func _test_unbound() -> void:
	print("--- a key nothing claims is left alone ---")
	# RESTATED (round 101): this leg used F10 as "a key nothing claims". F10 is
	# now the agent roster's key, so the leg's own premise moved. `/` is the
	# genuinely unclaimed key (the deleted `emote` row last held it) and the
	# claim it makes is unchanged: an unbound key is left alone, not refused.
	var free_key := _claims(KEY_SLASH)
	_ok("a key nothing claims means nothing",
		free_key["hud"].is_empty() and free_key["gameplay"].is_empty(),
		"hud=%s gameplay=%s" % [str(free_key["hud"]), str(free_key["gameplay"])])
	_ok("and is not refused", _refusal(KEY_SLASH) == "", _refusal(KEY_SLASH))
	# RESTATED (round 101): the attack row used to ship unbound (mouse only), so
	# this leg asserted NO_KEY. That WAS the defect: a keyboard player could not
	# swing. The row authors a real key now, and the claim inverts with it.
	_ok("the attack row authors a real key (a keyboard player can swing)",
		KeybindLaw.default_for("key_attack") > 0
		and KeybindLaw.default_for("key_attack") != KeybindLaw.NO_KEY,
		str(KeybindLaw.default_for("key_attack")))


## --- 6. ULTIMATE ----------------------------------------------------------

func _test_ultimate() -> void:
	print("--- the ultimate row reaches the bar ---")
	_ok("the ultimate row reports a consumer", KeybindLaw.has_consumer("ultimate"))
	var bar := FileAccess.get_file_as_string(ACTION_BAR_PATH)
	_ok("the action bar names the ultimate action", bar.contains("ULTIMATE_ACTION"))
	_ok("and gives it a slot and a printed key",
		bar.contains("slot_for_action") and bar.contains("get_keybind(ULTIMATE_ACTION)"))


## --- 7. WIRED -------------------------------------------------------------

func _test_wired() -> void:
	print("--- the refusal runs before the swallow ---")
	var src := FileAccess.get_file_as_string(HOTKEYS_PATH)
	# Scope the pin to `_unhandled_input`: `_input` (TAB) swallows earlier in
	# the file on purpose, and a whole-file find would compare the wrong pair.
	var body_at := src.find("func _unhandled_input")
	var body := src.substr(body_at) if body_at >= 0 else ""
	var refusal_at := body.find("refusal_for(k, _input_manager())")
	var swallow_at := body.find("set_input_as_handled()")
	_ok("the dispatcher asks the refusal door", refusal_at >= 0, str(refusal_at))
	_ok("and asks it before swallowing the key",
		refusal_at >= 0 and swallow_at > refusal_at,
		"refusal=%d swallow=%d" % [refusal_at, swallow_at])


func _finish() -> void:
	for key in _touched:
		_write(String(key), KeybindLaw.default_for(String(key)))
	if _im != null:
		_im.apply_keybinds()
	print("=== HUD HOTKEYS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
