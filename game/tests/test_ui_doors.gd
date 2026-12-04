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
	await _test_readout_adopts_authored_container()
	await _test_readout_fill_and_scope()
	await _test_voting_opens()
	await _test_report_opens_with_target()
	await _test_report_taxonomy()
	_test_menu_registers_both()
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


# --- 2b. the fill moves, and the readout is the local rider's --------------

func _test_readout_fill_and_scope() -> void:
	var packed: PackedScene = load(BAR_SCENE_PATH)
	var bar: Node = packed.instantiate() if packed != null else null
	_assert(bar != null, "cooldown_bar scene instantiates for the fill leg")
	if bar == null:
		return
	root.add_child(bar)
	await process_frame

	bar._show_cooldown("trade", 2.0)
	await process_frame
	var entry: Dictionary = bar._active_cooldowns.get("trade", {})
	var box: Control = bar._find_bar_container(entry.get("bar", null))
	_assert(box != null, "the bar's box is findable (it was looked up by a path that never existed)")
	if box == null:
		bar.queue_free()
		await process_frame
		return
	var fill: ColorRect = box.get_meta("fill")
	var bg: ColorRect = box.get_meta("bg")
	var width_before: float = fill.size.x
	# Three quarters elapsed: the fill must shrink on the TWEEN path (no service tick).
	entry["end_time"] = Time.get_ticks_msec() + 500
	bar._update_cooldown_bar("trade")
	_assert(bg.size.x > 0.0 and fill.size.x < width_before,
		"the tween path actually shrinks the fill (%.1f -> %.1f)" % [width_before, fill.size.x])

	# Scope: a bound local player means remote cooldowns are not painted here.
	var pm: Node = root.get_node_or_null("PlayerManager")
	if pm != null:
		var fake = Entity.new()
		fake.entity_id = "door_hero"
		var saved = pm.local_player
		pm.local_player = fake
		var bars_before: int = bar._container.get_child_count()
		bar._on_cooldown_started("somebody_else", "whisper", 3.0)
		_assert(bar._container.get_child_count() == bars_before,
			"a remote player's cooldown paints no bar on the local readout")
		bar._on_cooldown_started("door_hero", "whisper", 3.0)
		_assert(bar._container.get_child_count() == bars_before + 1,
			"the local player's cooldown does paint one")
		pm.local_player = saved
		fake.free()
	else:
		_assert(false, "PlayerManager is live for the scope leg")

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


# --- 3b. the report dialog reads the service's taxonomy --------------------

func _test_report_taxonomy() -> void:
	# The dialog used to declare its own ReportType enum (PLAYER_ABUSE=0..)
	# beside the service's (ABUSE=0..) and translate between them through a
	# match. Two spellings of one vocabulary is how index maps drift.
	var src := _read("res://ui/player/report_dialog.gd")
	_assert(not src.contains("enum ReportType"), "the dialog declares no private ReportType")
	_assert(src.contains("const ReportKind = preload"),
		"the dialog reads the service's enum through ReportKind")

	var pr: Node = root.get_node_or_null("PlayerReporter")
	_assert(pr != null, "PlayerReporter is live for the taxonomy check")
	if pr == null:
		return
	var dialog = load("res://ui/player/report_dialog.gd").new()
	root.add_child(dialog)
	await process_frame
	dialog._on_type_changed(int(pr.ReportType.EXPLOIT))
	_assert(dialog._report_type == int(pr.ReportType.EXPLOIT),
		"selecting 'Suspected Exploit' yields the SERVICE's EXPLOIT value (%d)" % dialog._report_type)
	dialog._on_type_changed(int(pr.ReportType.ABUSE))
	_assert(dialog._report_type == int(pr.ReportType.ABUSE),
		"selecting 'Player Abuse' yields the SERVICE's ABUSE value (%d)" % dialog._report_type)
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
	_assert(src.contains("_on_panel_closed.bind(\"voting\")"),
		"the voting panel reports its close on the back stack")
	_assert(src.contains("_on_panel_closed.bind(\"report\")"),
		"the report panel reports its close on the back stack")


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
	# Ask the law's question -- does any islands SOURCE ship? -- not "does the
	# directory exist". A deleted script leaves an ignored *.uid behind, which
	# kept the directory alive and made this leg fail on a checkout that once
	# had the .gd files while a fresh clone (and CI) stayed green.
	var island_sources: Array[String] = []
	var islands_dir := DirAccess.open("res://ui/islands")
	if islands_dir != null:
		for file_name in islands_dir.get_files():
			if file_name.ends_with(".gd"):
				island_sources.append(file_name)
	_assert(island_sources.is_empty(),
		"the island scaffolding is gone (it mounted nothing): %s" % str(island_sources))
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
