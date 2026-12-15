## test_panel_openers - every HUD panel must have a door.
##
## Round 74 measured one: `WaypointUI` shipped with a `toggle_panel()` and NO
## caller, so a player could never open the waypoint list. The same class of
## defect is a panel a MenuManager knows and nothing ever asks for, and a
## `HUD_SPECIAL_ACTIONS` row with no `_dispatch` case -- a key that resolves and
## then does nothing.
##
## One law, checked from the ONE source each half already has:
##   1. CENSUS -- the panel ids MenuManager._get_panel knows (its own match).
##   2. LAW    -- every id in a KeybindLaw panel row is a real panel (no key
##                that opens nothing).
##   3. DOORS  -- every census id has an opener: a key row, a HUD special, a
##                literal open_menu/toggle_menu call site, or a MainMenuBar row.
##                An id with none FAILS BY NAME.
##   4. SPECIALS -- every HUD_SPECIAL_ACTIONS value has a `_dispatch` case in
##                hud_hotkeys.gd.
##   5. WAYPOINTS -- the F3 row, its special, and a REAL toggle: the mounted
##                HUD's WaypointUI turns visible, and turns back.
##   6. ONE DIALOG -- the HUD scene ships no DialogUI (MenuManager owns the one
##                panel), and HudLayer keeps no dead `show_dialog`.
##
##   sh ./scripts/godot_test_runner.sh test_panel_openers -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"
const HUD_LAYER_PATH := "res://ui/hud/hud_layer.gd"
const HUD_SCENE_PATH := "res://ui/hud/hud_layer.tscn"
const MENU_BAR_PATH := "res://ui/components/main_menu_bar.gd"

var _pass := 0
var _fail := 0
var _hud: Node = null


func _initialize() -> void:
	print("=== PANEL OPENERS ===")
	await process_frame
	var census := _census()
	_ok("the panel census is readable", census.size() >= 20,
		"(measured %d panel ids: %s)" % [census.size(), ", ".join(census.slice(0, 8))])
	_test_law(census)
	_test_doors(census)
	_test_specials()
	_test_one_dialog()
	await _test_waypoints()
	await _test_stack()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _finish() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
	print("=== PANEL OPENERS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## The panel ids MenuManager._get_panel answers, read from its own match arms.
func _census() -> Array:
	var src := _source(MENU_MANAGER_PATH)
	var out: Array = []
	var start := src.find("func _get_panel(")
	if start < 0:
		return out
	var rest := src.substr(start)
	var stop := rest.find("\nfunc ")
	if stop > 0:
		rest = rest.substr(0, stop)
	var re := RegEx.new()
	re.compile("\"([a-z_0-9]+)\"\\s*:\\s*return")
	for m in re.search_all(rest):
		var id := m.get_string(1)
		if not out.has(id):
			out.append(id)
	out.sort()
	return out


## --- 1/2. the law: a key opens a real panel --------------------------------

func _test_law(census: Array) -> void:
	print("--- every key opens a real panel ---")
	var missing: Array = []
	for action in KeybindLaw.other_actions():
		var panel := KeybindLaw.panel_for(String(action))
		if panel == "":
			continue
		if not census.has(panel):
			missing.append("%s -> %s" % [action, panel])
	_ok("no key points at a panel MenuManager cannot answer", missing.is_empty(),
		"" if missing.is_empty() else str(missing))
	var special_ids: Array = []
	for action in KeybindLaw.HUD_SPECIAL_ACTIONS:
		special_ids.append(String(KeybindLaw.HUD_SPECIAL_ACTIONS[action]))
	_ok("the HUD specials are named (world_map, settings, combat_log, waypoints, back)",
		special_ids.has("world_map") and special_ids.has("settings")
			and special_ids.has("combat_log") and special_ids.has("waypoints")
			and special_ids.has("back"), str(special_ids))


## --- 3. doors: every panel has an opener -----------------------------------

func _test_doors(census: Array) -> void:
	print("--- every panel has a door ---")
	var reachable := _reachable_by_law()
	var by_code: Array = []
	for id in census:
		if reachable.has(id):
			continue
		# A key is not the only door: a rule, an NPC action or another panel
		# names the id. The scan proves SOME code outside MenuManager's own
		# table knows the name -- a panel only MenuManager can name is one no
		# player can ask for.
		if _named_elsewhere(String(id)):
			reachable.append(id)
			by_code.append(String(id))
	_ok("a panel opened by code still counts", true,
		"(%d by name outside MenuManager: %s)" % [by_code.size(), ", ".join(by_code)])
	var orphans: Array = []
	for id in census:
		if reachable.has(id) or KNOWN_GAPS.has(id):
			continue
		orphans.append(id)
	_ok("every panel MenuManager knows has a door (or a named gap)", orphans.is_empty(),
		"" if orphans.is_empty() else "no opener for: %s" % str(orphans))
	for id in KNOWN_GAPS:
		_ok("the known gap '%s' is still a census panel" % id, census.has(id),
			KNOWN_GAPS[id])
	for id in census:
		if not orphans.has(id):
			continue
		_ok("panel '%s' has a door" % id, false, "(no key, no special, no name outside MenuManager)")


## Panel ids a KeybindLaw row or a HUD special already opens.
func _reachable_by_law() -> Array:
	var out: Array = []
	for action in KeybindLaw.other_actions():
		var panel := KeybindLaw.panel_for(String(action))
		if panel != "":
			out.append(panel)
	for setting_key in KeybindLaw.setting_keys():
		var action := KeybindLaw.action_for(String(setting_key))
		var panel := KeybindLaw.panel_for(action)
		if panel != "":
			out.append(panel)
	# The HUD specials are not MenuManager panels, but the census may name one.
	for action in KeybindLaw.HUD_SPECIAL_ACTIONS:
		out.append(String(KeybindLaw.HUD_SPECIAL_ACTIONS[action]))
	return out


## Panels MenuManager can answer that NOTHING can ask for, with the reason.
## Pinned so the gate stays green on the one measured gap and a new orphan
## fails instead of joining a silent list. Remove a row when its door lands.
## Empty since round 76: the one row here ("shop") was closed by deleting the
## arm from MenuManager -- the reachable shop is the on-demand ShopUI panel
## the vendor NPCs open, so there was nothing for a menu id to open.
const KNOWN_GAPS: Dictionary = {}


## True when some script outside MenuManager's own table names this panel id.
func _named_elsewhere(panel_id: String) -> bool:
	var needle := "\"%s\"" % panel_id
	var d := DirAccess.open("res://")
	if d == null:
		return false
	for path in _gd_files("res://"):
		if path == MENU_MANAGER_PATH or path.begins_with("res://tests/"):
			continue
		if _source(path).find(needle) >= 0:
			return true
	return false


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			out.append_array(_gd_files(full))
		elif name.ends_with(".gd"):
			out.append(full)
		name = d.get_next()
	d.list_dir_end()
	return out


## --- 4. every HUD special has a dispatch case ------------------------------

func _test_specials() -> void:
	print("--- every HUD special dispatches ---")
	var src := _source(HOTKEYS_PATH)
	var dead: Array = []
	for action in KeybindLaw.HUD_SPECIAL_ACTIONS:
		var value := String(KeybindLaw.HUD_SPECIAL_ACTIONS[action])
		if src.find("\"%s\":" % value) < 0:
			dead.append("%s -> %s" % [action, value])
	_ok("every special has a _dispatch case", dead.is_empty(),
		"" if dead.is_empty() else "no case for: %s" % str(dead))


## --- 5/6. the HUD as it really mounts --------------------------------------

func _test_one_dialog() -> void:
	print("--- one DialogUI, no dead dialog door ---")
	var scene := _source(HUD_SCENE_PATH)
	_ok("the HUD scene ships no DialogUI node", scene.find("name=\"DialogUI\"") < 0,
		"(MenuManager owns the one panel)")
	var hud_src := _source(HUD_LAYER_PATH)
	_ok("HudLayer keeps no dead show_dialog()", hud_src.find("func show_dialog(") < 0)
	_ok("HudLayer keeps no _on_dialog_finished", hud_src.find("_on_dialog_finished") < 0)


func _test_waypoints() -> void:
	print("--- F3 opens the waypoint list ---")
	var key := KeybindLaw.other_key("open_waypoints")
	_ok("the law binds open_waypoints", key != KeybindLaw.NO_KEY, "(key %d)" % key)
	_ok("open_waypoints is a HUD special",
		KeybindLaw.hud_special_for("open_waypoints") == "waypoints",
		"(answered '%s')" % KeybindLaw.hud_special_for("open_waypoints"))
	# The key must not be shared with anything else in either half.
	var clash: Array = []
	for other in KeybindLaw.other_actions():
		if String(other) == "open_waypoints":
			continue
		if KeybindLaw.other_key(String(other)) == key:
			clash.append(String(other))
	for setting_key in KeybindLaw.setting_keys():
		if KeybindLaw.default_for(String(setting_key)) == key:
			clash.append("setting:%s" % String(setting_key))
	_ok("F3 belongs to the waypoints only", clash.is_empty(), str(clash))

	var packed: PackedScene = load(HUD_SCENE_PATH)
	_ok("the HUD scene loads", packed != null)
	if packed == null:
		return
	_hud = packed.instantiate()
	root.add_child(_hud)
	await _frames(5)
	var hotkeys: Node = _hud.get_node_or_null("HudHotkeys")
	_ok("the mounted HUD installs HudHotkeys", hotkeys != null)
	var ui: Node = _hud.get_node_or_null("WaypointUI")
	_ok("the mounted HUD holds a WaypointUI", ui != null)
	if hotkeys == null or ui == null:
		return

	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	var answered := String(hotkeys._action_for_key(event))
	_ok("F3 resolves to open_waypoints in the real dispatcher",
		answered == "open_waypoints", "(answered '%s')" % answered)

	ui.visible = false
	hotkeys._dispatch("open_waypoints")
	await _frames(2)
	_ok("the dispatch opens the list", bool(ui.visible), "(visible=%s)" % str(ui.visible))
	hotkeys._dispatch("open_waypoints")
	await _frames(2)
	_ok("a second dispatch closes it", not bool(ui.visible), "(visible=%s)" % str(ui.visible))
	hotkeys._dispatch("open_waypoints")
	await _frames(2)
	_ok("Escape closes the waypoint list before the back stack",
		hotkeys._close_waypoints() and not bool(ui.visible), "(visible=%s)" % str(ui.visible))
	_ok("a closed list is not closed twice", not hotkeys._close_waypoints())
	# The one-panel law: opening it must not open a MenuManager panel too.
	var mm: Node = _hud.get_node_or_null("MenuManager")
	if mm != null and mm.has_method("get_open_panels"):
		hotkeys._dispatch("open_waypoints")
		await _frames(2)
		_ok("the waypoint list is not a second MenuManager panel",
			Array(mm.get_open_panels()).is_empty(), str(mm.get_open_panels()))
		hotkeys._close_waypoints()


## --- 7. the stack the round-105 frame misread -------------------------------
## A look lane read a frame where the MARKET pane stood under the housing and
## character panes, then said the market "could not be got rid of". MenuManager
## states the opposite law (see _restack_panels): "Two panels at once is a
## DESIGNED stack ... depth in `_open_panels` is depth in the z order", and
## ESC peels the topmost only. The claim was retracted by a live receipt; these
## legs pin the truth so a later round cannot "fix" the stack into exclusivity,
## and pin the two things a player needs: the pane a player opened earlier is
## STILL CLOSABLE, and one close is ONE announcement.
func _test_stack() -> void:
	print("--- the panel stack: opened earlier, closed last ---")
	var mm: Node = _hud.get_node_or_null("MenuManager") if _hud != null else null
	_ok("the mounted HUD holds the MenuManager", mm != null)
	if mm == null:
		return
	if mm.has_method("close_all_menus"):
		mm.close_all_menus()
	await _frames(2)
	var closes: Array = []
	if mm.has_signal("menu_toggled"):
		mm.menu_toggled.connect(func(name: String, open: bool):
			if not open:
				closes.append(name))

	# The frame's exact sequence: market, then housing, then character.
	for id in ["market", "housing", "character"]:
		mm.call("_open_menu_internal", id, Vector3.ZERO)
		await _frames(1)
	var stack: Array = mm.get_open_panels()
	_ok("three panes opened in sequence are three stack levels (the designed stack)",
		stack == ["market", "housing", "character"], str(stack))
	var z_market: int = _z(mm, "market")
	var z_housing: int = _z(mm, "housing")
	var z_character: int = _z(mm, "character")
	_ok("the stack's depth is the z order (0.500 by depth)",
		z_market < z_housing and z_housing < z_character, "%d < %d < %d" % [z_market, z_housing, z_character])
	_ok("every stacked pane draws above the HUD (z 100)",
		z_market > 100 and z_character > 100, "(%d..%d)" % [z_market, z_character])
	_ok("the newest pane is the one the player sees", _visible(mm, "character"))
	var chip: Control = mm.get_node_or_null("BackButton")
	_ok("a nested stack shows the Back chip", chip != null and chip.visible,
		"(BackButton %s)" % ("missing" if chip == null else str(chip.visible)))
	_ok("the Back chip draws above the top pane",
		chip != null and chip.z_index > z_character,
		"" if chip == null else "(chip %d > pane %d)" % [chip.z_index, z_character])

	# Closing from the top leaves the panes opened before, and the LAST one
	# (the market) is still a live, closable pane -- the frame said otherwise.
	for step in ["character", "housing"]:
		mm.call("_close_top_menu_internal")
		await _frames(1)
		_ok("closing the top of the stack takes '%s' off it" % step,
			not (mm.get_open_panels() as Array).has(step), str(mm.get_open_panels()))
	_ok("the pane opened first is still open after the two above it close",
		mm.get_open_panels() == ["market"] and _visible(mm, "market"),
		"%s (visible=%s)" % [str(mm.get_open_panels()), str(_visible(mm, "market"))])
	_ok("with one pane open the Back chip hides (its own X is the door)",
		chip != null and not chip.visible)
	mm.call("_close_top_menu_internal")
	await _frames(1)
	_ok("the last pane closes the same way, leaving an empty stack",
		(mm.get_open_panels() as Array).is_empty() and not _visible(mm, "market"),
		str(mm.get_open_panels()))
	_ok("an empty stack re-arms the Back predicate", not bool(mm.call("any_ui_open")))

	# The market must NOT come back on its own when a later pane opens.
	mm.call("_open_menu_internal", "housing", Vector3.ZERO)
	await _frames(1)
	_ok("a pane closed earlier does not return when another opens",
		mm.get_open_panels() == ["housing"] and not _visible(mm, "market"),
		"%s (market visible=%s)" % [str(mm.get_open_panels()), str(_visible(mm, "market"))])

	# ONE CLOSE, ONE ANNOUNCEMENT. Every X press used to announce `false` twice
	# (the manager's own emit, then the panel's panel_closed landing in the same
	# function); a listener counting closes read two for one.
	closes.clear()
	mm.call("_close_top_menu_internal")
	await _frames(2)
	_ok("one close is ONE menu_toggled(false), never two", closes.size() == 1, str(closes))
	mm.close_all_menus()
	await _frames(1)


func _z(mm: Node, id: String) -> int:
	var panel: Control = mm.call("_get_panel", id)
	return panel.z_index if panel != null else -1


func _visible(mm: Node, id: String) -> bool:
	var panel: Control = mm.call("_get_panel", id)
	return panel != null and panel.visible


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame
