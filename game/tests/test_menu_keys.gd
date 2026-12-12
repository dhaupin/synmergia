## test_menu_keys - the menu bar prints the key that really opens the pane, and
## every pane a key opens has a row a finger can press.
##
## Round 92. Two defects, both found by the pane audit:
##
##   A. Two rows stamped a WRONG key. `Quests  [Q]` and `Trade  [R]`, while
##      `KeybindLaw` binds the quest log to J (Q is dodge) and the trade window
##      to F6 (R is the ultimate). The bar kept its own copy of the keys, so it
##      could only ever drift from the law that actually dispatches.
##   B. Seven panes had NO row: sky almanac (V), chronicle (F7), vote board
##      (F9), lobby (L), session (F4), combat log (F8) and the waypoint list
##      (F3). They were keyboard stops only, so a web or touch player had no
##      way to open them.
##
## The law is the ONE source, so this gate resolves each key STRAIGHT FROM
## `KeybindLaw` -- never through the bar's own helper, which would pass for the
## wrong reason. It also drives the press path: a MenuManager pane must reach
## `panel_requested`, and a HUD child (map, combat log, waypoints) must reach
## the HUD's dispatcher with the law's own action name.
##
## Run: bash scripts/godot_test_runner.sh test_menu_keys
extends SceneTree

const BAR_SCRIPT := "res://ui/components/main_menu_bar.gd"
const LAW := preload("res://core/input/keybind_law.gd")
## The two row ids that are NOT the law's panel id (see the bar's
## `ROW_PANEL_ALIASES`). The test maps them itself so the expectation stays
## independent of the code under test.
const ALIASES: Dictionary = {"skills": "skill_academy", "achievements": "achievement"}
## A HUD child is pressed through the dispatcher, never through the manager.
const HUD_CHILDREN: Dictionary = {
	"world_map": "open_map",
	"combat_log": "open_combat_log",
	"waypoints": "open_waypoints",
}

var _pass := 0
var _fail := 0
var _bar: Control = null
var _stage: Control = null


## A stand-in HUD dispatcher: it records the actions the bar presses.
class FakeHotkeys extends Node:
	var calls: Array = []
	func _dispatch(action: String) -> void:
		calls.append(action)


func _initialize() -> void:
	await process_frame
	await _leg_law_keys()
	await _leg_rows_match_law()
	await _leg_every_pane_has_a_row()
	await _leg_press_routes()
	await _leg_rebind_follows()
	await _leg_rows_still_fit()
	print("MENU_KEYS: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## The law's authored key for a pane, read from the tables directly.
func _law_key(panel_id: String) -> int:
	var pid: String = String(ALIASES.get(panel_id, panel_id))
	for setting_key in LAW.KEYBIND_SETTINGS:
		var row: Dictionary = LAW.KEYBIND_SETTINGS[setting_key]
		var action := String(row.get("action", ""))
		if String(LAW.PANEL_IDS.get(action, "")) == pid:
			return int(row.get("default", LAW.NO_KEY))
	for action in LAW.HUD_SPECIAL_ACTIONS:
		if String(LAW.HUD_SPECIAL_ACTIONS[action]) == pid:
			return _law_action_key(String(action))
	for action in LAW.OTHER_BINDINGS:
		var row2: Dictionary = LAW.OTHER_BINDINGS[action]
		if String(row2.get("panel", "")) == pid:
			return int(row2.get("key", LAW.NO_KEY))
	return LAW.NO_KEY


func _law_action_key(action: String) -> int:
	for setting_key in LAW.KEYBIND_SETTINGS:
		var row: Dictionary = LAW.KEYBIND_SETTINGS[setting_key]
		if String(row.get("action", "")) == action:
			return int(row.get("default", LAW.NO_KEY))
	if LAW.OTHER_BINDINGS.has(action):
		return int(LAW.OTHER_BINDINGS[action].get("key", LAW.NO_KEY))
	return LAW.NO_KEY


func _law_label(panel_id: String) -> String:
	var code := _law_key(panel_id)
	if code <= 0:
		return ""
	return OS.get_keycode_string(code)


## Every pane a key opens, as a panel id -> law keycode. `back` is a gesture,
## not a pane, so it is not a row.
func _expected_panes() -> Dictionary:
	var out: Dictionary = {}
	for setting_key in LAW.KEYBIND_SETTINGS:
		var row: Dictionary = LAW.KEYBIND_SETTINGS[setting_key]
		var action := String(row.get("action", ""))
		var pid := String(LAW.PANEL_IDS.get(action, ""))
		if pid != "":
			out[pid] = int(row.get("default", LAW.NO_KEY))
	for action in LAW.HUD_SPECIAL_ACTIONS:
		var hud_id := String(LAW.HUD_SPECIAL_ACTIONS[action])
		if hud_id == "back":
			continue
		out[hud_id] = _law_action_key(String(action))
	for action in LAW.OTHER_BINDINGS:
		var pid2 := String(LAW.OTHER_BINDINGS[action].get("panel", ""))
		if pid2 != "":
			out[pid2] = int(LAW.OTHER_BINDINGS[action].get("key", LAW.NO_KEY))
	return out


func _mount() -> void:
	if _bar != null:
		return
	var script: Script = load(BAR_SCRIPT)
	_bar = script.new()
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.size = Vector2(1280, 720)
	root.add_child(_stage)
	_stage.add_child(_bar)
	await process_frame
	await process_frame


func _rows() -> Array:
	var out: Array = []
	if _bar == null:
		return out
	var items: Node = _bar.get("_menu_items")
	if items == null:
		return out
	for child in items.get_children():
		if child is Button:
			out.append(child)
	return out


## The row that opens `panel_id`. The two historic aliases are tried in BOTH
## directions: the law calls the pane `skill_academy`, the row is named (and
## pressed by `test_ui_alive` as) `menu_item_skills`.
func _row(panel_id: String) -> Button:
	if _bar == null:
		return null
	var items: Node = _bar.get("_menu_items")
	if items == null:
		return null
	var direct := items.get_node_or_null("menu_item_%s" % panel_id) as Button
	if direct != null:
		return direct
	for row_id in ALIASES:
		if String(ALIASES[row_id]) == panel_id:
			return items.get_node_or_null("menu_item_%s" % String(row_id)) as Button
	return null


## 1. The law itself says what this gate expects. A negative control on the two
##    old literals: if the law ever moves, this leg moves with it.
func _leg_law_keys() -> void:
	_check(LAW != null, "the key law loads")
	var quests := _law_label("quests")
	var trade := _law_label("trade")
	print("measured: law says quests=%s trade=%s" % [quests, trade])
	_check(quests == "J", "the law binds the quest log to J (got '%s')" % quests)
	_check(trade == "F6", "the law binds the trade window to F6 (got '%s')" % trade)
	_check(quests != "Q", "the quest log is NOT Q (Q is dodge)")
	_check(trade != "R", "trade is NOT R (R is the ultimate)")


## 2. Every mounted row stamps the key the LAW gives that pane.
func _leg_rows_match_law() -> void:
	await _mount()
	var rows := _rows()
	_check(rows.size() >= 24, "the bar built its rows (%d)" % rows.size())
	var wrong: Array = []
	var stamped := 0
	for row in rows:
		var btn: Button = row as Button
		var pid: String = String(btn.get_meta("panel_id", ""))
		if pid == "":
			continue
		var want := _law_label(pid)
		if want == "":
			continue
		stamped += 1
		var tail := "  [%s]" % want
		if not String(btn.text).ends_with(tail):
			wrong.append("%s='%s' (law '%s')" % [pid, btn.text, want])
	_check(wrong.is_empty(), "every row stamps the law's own key (%d stamped, wrong: %s)"
		% [stamped, str(wrong)])
	var q := _row("quests")
	var t := _row("trade")
	_check(q != null and String(q.text).contains("[J]"), "the Quests row says J ('%s')"
		% (String(q.text) if q != null else "<none>"))
	_check(q != null and not String(q.text).contains("[Q]"), "the Quests row no longer says Q")
	_check(t != null and String(t.text).contains("[F6]"), "the Trade row says F6 ('%s')"
		% (String(t.text) if t != null else "<none>"))
	_check(t != null and not String(t.text).contains("[R]"), "the Trade row no longer says R")


## 3. No pane a key opens is left without a row a finger can press.
func _leg_every_pane_has_a_row() -> void:
	await _mount()
	var missing: Array = []
	var expected := _expected_panes()
	for pid in expected:
		if _row(String(pid)) == null:
			missing.append(String(pid))
	print("measured: %d panes open by key, missing rows: %s" % [expected.size(), str(missing)])
	_check(missing.is_empty(), "every pane a key opens has a menu-bar row (%d panes)" % expected.size())
	for pid in ["sky_almanac", "chronicle", "voting", "lobby", "session", "combat_log", "waypoints"]:
		var r := _row(pid)
		_check(r != null and String(r.text).contains(_law_label(pid)),
			"the '%s' row exists and stamps '%s' (%s)" % [pid, _law_label(pid),
				(String(r.text) if r != null else "<none>")])


## 4. The press path: a manager pane reaches `panel_requested`, a HUD child
##    reaches the HUD dispatcher with the law's action name.
func _leg_press_routes() -> void:
	await _mount()
	var fired: Array = []
	_bar.panel_requested.connect(func(pid: String): fired.append(pid))
	var hud := Node.new()
	hud.name = "Hud"
	var hotkeys := FakeHotkeys.new()
	hotkeys.name = "HudHotkeys"
	hud.add_child(hotkeys)
	_stage.add_child(hud)
	_bar.bind(hud, null)
	await process_frame
	for pid in ["sky_almanac", "chronicle", "voting", "lobby", "session"]:
		var r := _row(pid)
		_check(r != null, "the '%s' row is pressable" % pid)
		if r == null:
			continue
		fired.clear()
		r.pressed.emit()
		await process_frame
		_check(fired.has(pid), "pressing '%s' asks the manager for it (%s)" % [pid, str(fired)])
	for pid in HUD_CHILDREN:
		var r2 := _row(String(pid))
		_check(r2 != null, "the '%s' row is pressable" % pid)
		if r2 == null:
			continue
		fired.clear()
		hotkeys.calls.clear()
		r2.pressed.emit()
		await process_frame
		var action := String(HUD_CHILDREN[pid])
		_check(hotkeys.calls.has(action),
			"pressing '%s' reaches the HUD dispatcher as '%s' (%s)" % [pid, action, str(hotkeys.calls)])
		_check(not fired.has(String(pid)),
			"a HUD child is not asked of the manager as a panel ('%s')" % pid)


## 5. A rebind made in Settings is true the next time the menu opens: the row
##    follows the LIVE binding, not the authored default.
func _leg_rebind_follows() -> void:
	await _mount()
	var im := root.get_node_or_null("InputManager")
	var config := root.get_node_or_null("PlayerConfig")
	_check(im != null and config != null, "the input manager and the settings service are reachable")
	if im == null or config == null:
		return
	var row := _row("quests")
	_check(row != null, "the Quests row is mounted")
	if row == null:
		return
	var before := String(row.text)
	var previous = config.call("get_account_setting", "key_quest_log", KEY_J)
	config.call("set_account_setting", "key_quest_log", KEY_K)
	im.call("apply_keybind", "key_quest_log")
	_bar.call("refresh_hotkeys")
	await process_frame
	var rebound := String(row.text)
	print("measured: rebinding the quest log J -> K takes the row '%s' -> '%s'" % [before, rebound])
	_check(rebound.contains("[K]"), "a rebind moves the row's stamp to the new key ('%s')" % rebound)
	_check(not rebound.contains("[J]"), "the row no longer prints the old key")
	var consent := _law_label("quests")
	_check(consent == "J", "the law's authored default is unchanged (%s)" % consent)
	config.call("set_account_setting", "key_quest_log", previous)
	im.call("apply_keybind", "key_quest_log")
	_bar.call("refresh_hotkeys")
	await process_frame
	_check(String(row.text).contains("[J]"), "restoring the binding restores the stamp ('%s')" % row.text)


## 6. The fit law still holds with the new rows: no label is cut, and the panel
##    still holds its widest row.
func _leg_rows_still_fit() -> void:
	await _mount()
	var script: Script = load(BAR_SCRIPT)
	var rows := _rows()
	var short := 0
	var widest := 0.0
	for row in rows:
		var fit: float = script.row_fit_width(row)
		widest = maxf(widest, fit)
		if (row as Button).custom_minimum_size.x + 0.5 < fit:
			short += 1
			print("FAIL detail: %s wants %.1f px, has %.1f" % [row.name, fit,
				(row as Button).custom_minimum_size.x])
	_check(short == 0, "every row is still at least as wide as its label (%d short)" % short)
	var panel: Control = _bar.get("_expanded_panel")
	_check(panel != null, "the expanded panel exists")
	if panel != null:
		print("measured: widest row %.1f px, panel %.1f px" % [widest, panel.custom_minimum_size.x])
		_check(panel.custom_minimum_size.x + 0.5 >= widest,
			"the panel still holds its widest row (%.1f >= %.1f)" % [panel.custom_minimum_size.x, widest])
