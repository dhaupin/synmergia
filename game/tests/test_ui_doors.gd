## test_ui_doors.gd - the three features that shipped with no door.
##
## `labs/ui-inventory.md` found that Community Voting, the player Report
## dialog and the cooldown readout all existed -- scripts, scenes, services and
## green tests -- while nothing a player could touch ever mounted them. The
## "Islands" chain that was supposed to mount them was itself mounted by
## nothing, so this test pins the replacement doors and keeps the dead chain
## from coming back:
##
##   1. HudLayer.tscn really instantiates the cooldown readout, and the
##      readout never eats a click.
##   2. The readout adopts the authored Container and grows a bar when the
##      service-side sweep starts a cooldown (the reason the mount matters).
##   3. VotingUI and ReportDialog open and close through the UIPanel law.
##   4. MenuManager registers both as panels on the one door every panel uses,
##      and the hotkey/action paths name them.
##   5. No island scaffolding is left, and the loop's own entry
##      (TargetingManager's Report action) still returns its action.
##
## Run headless:
##
##   cd game && godot --headless --path . --script res://tests/test_ui_doors.gd
##
## Exit 0 = all pass.
extends SceneTree

var _pass := 0
var _fail := 0

const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const HOTKEYS_PATH := "res://ui/hud/hud_hotkeys.gd"
const INTEGRATOR_PATH := "res://ui/hud/hud_integrator.gd"
const HUD_SCENE_PATH := "res://ui/hud/hud_layer.tscn"
const BAR_SCENE_PATH := "res://ui/components/cooldown_bar.tscn"
const TARGETING_PATH := "res://core/targeting/targeting_manager.gd"


func _initialize() -> void:
	await process_frame
	await _run()
	print("\n=== UI doors: %d passed, %d failed ===\n" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	_test_hud_mounts_the_readout()
	_test_readout_adopts_authored_container()
	await _test_voting_opens()
	await _test_report_opens_with_target()
	_test_menu_registers_both()
	await _test_lazy_panels_close_on_stack()
	_test_hotkey_and_action_paths()
	_test_no_island_scaffolding()
	_test_report_action_still_exists()


# --- 1. the HUD scene mounts the readout -----------------------------------

func _test_hud_mounts_the_readout() -> void:
	var packed: PackedScene = load(HUD_SCENE_PATH)
	_assert(packed != null, "HudLayer scene loads")
	if packed == null:
		return
	var hud: Node = packed.instantiate()
	_assert(hud != null, "HudLayer instantiates")
	if hud == null:
		return
	var bar: Node = hud.get_node_or_null("CooldownBar")
	_assert(bar != null, "HudLayer mounts a CooldownBar (the readout had no door)")
	if bar != null:
		_assert(bar.get_script() == load("res://ui/components/cooldown_indicator.gd"),
			"the mounted node IS the cooldown indicator")
		_assert(bar is Control and (bar as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"the readout never eats a click")
	hud.free()


# --- 2. the readout works once mounted -------------------------------------

func _test_readout_adopts_authored_container() -> void:
	var packed: PackedScene = load(BAR_SCENE_PATH)
	var bar: Node = packed.instantiate() if packed != null else null
	_assert(bar != null, "cooldown_bar scene instantiates")
	if bar == null:
		return
	root.add_child(bar)
	await process_frame

	var authored: Node = bar.get_node_or_null("Container")
	_assert(authored != null, "the authored Container survives into the tree")
	_assert(bar._container == authored,
		"the indicator uses the authored Container, not a second empty one")

	bar._show_cooldown("chat", 3.0)
	await process_frame
	_assert(authored.get_child_count() >= 1,
		"a cooldown started by the service path grows a bar in the mounted container")
	bar.queue_free()
	await process_frame


# --- 3. the two panels open and close --------------------------------------

func _test_voting_opens() -> void:
	var panel = load("res://ui/community/voting_ui.gd").new()
	root.add_child(panel)
	await process_frame
	_assert(panel.is_open() == false, "VotingUI starts closed")
	panel.open("door_probe")
	_assert(panel.is_open(), "VotingUI opens through the UIPanel law")
	panel.close()
	_assert(panel.is_open() == false, "VotingUI closes")
	panel.queue_free()
	await process_frame


func _test_report_opens_with_target() -> void:
	var dialog = load("res://ui/player/report_dialog.gd").new()
	root.add_child(dialog)
	await process_frame
	_assert(dialog.is_open() == false, "ReportDialog starts closed")
	dialog.open_player_report("door_reporter", "griefer_9")
	_assert(dialog.is_open(), "ReportDialog opens for a reported player")
	_assert(dialog._target_field != null and dialog._target_field.text == "griefer_9",
		"the report dialog opens prefilled with the player who was reported")
	dialog.close()
	_assert(dialog.is_open() == false, "ReportDialog closes")
	dialog.queue_free()
	await process_frame


# --- 4. the one door -------------------------------------------------------

func _test_menu_registers_both() -> void:
	var src := _read(MENU_MANAGER_PATH)
	_assert(src != "", "MenuManager source reads")
	_assert(src.contains("\"res://ui/community/voting_ui.gd\""),
		"MenuManager instantiates VotingUI")
	_assert(src.contains("\"res://ui/player/report_dialog.gd\""),
		"MenuManager instantiates the report dialog")
	_assert(src.contains("\"voting\": return _voting_panel"),
		"MenuManager resolves the 'voting' panel id")
	_assert(src.contains("\"report\": return _report_panel"),
		"MenuManager resolves the 'report' panel id")
	# MenuManager v2 builds a panel on first ask (LAZY_PANELS): the script path,
	# the node name and the z-index live in that table, and the close signal is
	# wired in one place for every entry. The runtime leg below proves both
	# panels still resolve, open and leave the back stack on their own close.
	_assert(src.contains("\"voting\": [\"res://ui/community/voting_ui.gd\", \"VotingUI\", 500]"),
		"MenuManager's lazy table builds VotingUI under its authored name")
	_assert(src.contains("\"report\": [\"res://ui/player/report_dialog.gd\", \"ReportDialog\", 500]"),
		"MenuManager's lazy table builds the report dialog under its authored name")
	_assert(src.contains("panel.panel_closed.connect(_on_panel_closed.bind(menu_name))"),
		"every lazy panel reports its own close on the back stack")


## The runtime half of section 4: the two panels are lazy (absent at boot),
## build when opened through the one door, and their own close leaves the
## back stack -- the law the source assertions above used to read as literals.
func _test_lazy_panels_close_on_stack() -> void:
	var hud: Node = load(HUD_SCENE_PATH).instantiate()
	root.add_child(hud)
	await process_frame
	await process_frame
	var mm = hud.get_node_or_null("MenuManager")
	_assert(mm != null, "the HUD mounts a MenuManager for the lazy panels")
	if mm == null:
		hud.queue_free()
		return
	_assert(mm.get_node_or_null("VotingUI") == null, "VotingUI is not built at boot (lazy)")
	_assert(mm.get_node_or_null("ReportDialog") == null, "ReportDialog is not built at boot (lazy)")
	for id in ["voting", "report"]:
		mm.open_menu(id)
		await process_frame
		var panel: Control = mm.get_panel_node(id)
		_assert(panel != null and panel.is_inside_tree(), "%s: opening builds the panel" % id)
		_assert(mm.get_open_panels().has(id), "%s: opening puts it on the stack" % id)
		if panel != null:
			panel.close()  # what its own X does
			await process_frame
			_assert(not mm.get_open_panels().has(id),
				"%s: its own close leaves the back stack" % id)
	_assert(not mm.any_ui_open(), "nothing stays open after both panels close")
	hud.queue_free()
	await process_frame


func _test_hotkey_and_action_paths() -> void:
	var keys := _read(HOTKEYS_PATH)
	var law := _read("res://core/input/keybind_law.gd")
	_assert(law.contains("\"open_voting\": {\"key\": KEY_F9") and law.contains("\"voting\""),
		"a hotkey toggles the voting panel (F9 is the law's binding)")
	_assert(keys.contains("KeybindLaw") and keys.contains("_dispatch(action)"),
		"the HUD dispatches through the law instead of a second key table")
	var integrator := _read(INTEGRATOR_PATH)
	_assert(integrator.contains("open_report_dialog"),
		"hud_integrator consumes the Report action")
	_assert(integrator.contains("open_player_report"),
		"hud_integrator hands the reported player to the dialog")


# --- 5. the dead chain is gone, the loop's entry is not --------------------

func _test_no_island_scaffolding() -> void:
	# The law is "no scaffolding CODE", not "no directory": Godot writes a
	# `<script>.gd.uid` sidecar beside every script and leaves it behind when the
	# script is deleted, so a machine that ever had the old files keeps a
	# res://ui/islands dir that is empty of code. A stale uid orphan is not
	# scaffolding, and failing on it made this leg red locally while green in CI.
	var scripts: Array = []
	var dir := DirAccess.open("res://ui/islands")
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".gd"):
				scripts.append(f)
	_assert(scripts.is_empty(),
		"the island scaffolding is gone (it mounted nothing) %s" % [scripts])
	var hits := _scan("res://ui", "IslandRegistry")
	_assert(hits.is_empty(), "no UI source names the retired IslandRegistry")
	# The scanner is proven live: the same walk finds a token that IS present.
	_assert(not _scan("res://ui", "MenuManager").is_empty(),
		"the reference scan actually reads UI sources")


func _test_report_action_still_exists() -> void:
	var src := _read(TARGETING_PATH)
	_assert(src.contains("\"action\": \"open_report_dialog\""),
		"the context menu still returns the Report action (the door hud_integrator now answers)")


# --- helpers ---------------------------------------------------------------

func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## Walk a directory tree and return file:line for every .gd file containing
## the token. Deliberately dumb (no regex), so a rename cannot sneak by.
func _scan(dir_path: String, token: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if not file_name.ends_with(".gd"):
			continue
		var text := _read(dir_path.path_join(file_name))
		var lines := text.split("\n")
		for i in lines.size():
			if lines[i].contains(token):
				out.append("%s/%s:%d" % [dir_path, file_name, i + 1])
	for sub in dir.get_directories():
		out.append_array(_scan(dir_path.path_join(sub), token))
	return out


func _assert(condition: bool, label: String) -> void:
	if condition:
		_pass += 1
		print("  PASS: %s" % label)
	else:
		_fail += 1
		print("  FAIL: %s" % label)
