## test_panel_a11y - the panel layer is where a blind player does their business.
##
## A11yService._action_label resolves a control's announced label as
## accessibility_name -> Button.text -> LineEdit placeholder -> ctrl.name, and
## _is_actionable admits every BaseButton/Slider. So a glyph ("X", "-", "+") or
## a node name ("ColorPicker") becomes the label by default.
##
## A survey of 26 panel surfaces found 37 such controls. The bulk was one
## shape: every UIPanel close button announced "X" (20 panels), because the X
## is a glyph and nothing named it. The rest were per-panel glyph steppers and
## an unnamed colour picker.
##
## The wider sweep (social, menus, respawn, community, admin, targeting -- 20
## surfaces, 87 controls) found the same two shapes again: 12 stat steppers on
## the character sheet, and the admin shell's close button with no name at all.
## It also found something worse: report_dialog read
## `UIStyles.COLORS.accent_warning`, a key the palette never had, so
## `_setup_panel` threw on its first call and the whole form never built -- the
## player report dialog was a header and nothing else. A missing palette key is
## silent, so the gate now scans for it.
##
## This gate instantiates each surface and rejects a label that is a single
## glyph or the node's own name, rejects a surface that builds no actionable
## control, and rejects a `UIStyles.COLORS.<key>` the palette does not define.
## The floor (>= 220 controls) keeps a run that silently instantiates nothing
## from reading as green.
##
## The third shape is the hook itself: eight panels declared
## `_setup_accessibility()` with a body of `pass`, so the surface was never
## handled at all. A no-op is invisible to a glyph check (an unnamed list is not
## a Button), so the gate scans the source for that body and fails the panel by
## name. The achievement panel was the eighth and had the worse variant -- its
## body ran BEFORE `_setup_ui()`, so even a real naming pass would have found
## nothing to name; the quest journal shipped the same ordering bug.
##
## Run: cd game && godot --headless --path . --script res://tests/test_panel_a11y.gd
extends SceneTree

const PANELS := [
	"res://ui/components/inventory_ui.gd",
	"res://ui/components/quest_ui.gd",
	"res://ui/components/character_panel.gd",
	"res://ui/components/combat_log.gd",
	"res://ui/components/world_map.gd",
	"res://ui/components/dialog_ui.gd",
	"res://ui/components/bank_ui.gd",
	"res://ui/components/shop_ui.gd",
	"res://ui/components/blacksmith_ui.gd",
	"res://ui/components/mount_ui.gd",
	"res://ui/components/title_ui.gd",
	"res://ui/components/sky_almanac_ui.gd",
	"res://ui/components/chronicle_ui.gd",
	"res://ui/components/workbench_ui.gd",
	"res://ui/components/waypoint_ui.gd",
	"res://ui/components/party_frames.gd",
	"res://ui/components/target_frame.gd",
	"res://ui/components/agent_roster_ui.gd",
	"res://ui/components/premium_shop_ui.gd",
	"res://ui/components/container_ui.gd",
	"res://ui/components/lobby_ui.gd",
	# The two instance surfaces shipped after the 26-panel survey: the room
	# board a player enters a dungeon from, and the network host/join lobby.
	# Both are UIPanel subclasses, so the coverage leg named them the day
	# they landed -- and the gate had been red since (they were never added).
	"res://ui/components/room_board_ui.gd",
	"res://ui/components/net_lobby_ui.gd",
	# The player market (round 102): a UIPanel subclass, so the coverage leg
	# names it the day it lands. Its rows are Buttons, its search is a
	# LineEdit and its numbers are SpinBoxes, so it is surveyed like the rest.
	"res://ui/components/market_ui.gd",
	# The housing board (round 103): the plot catalog as a pane. Its rows are
	# Buttons built through `create_accessible_button`, so it is surveyed like
	# the rest; the coverage leg names it the day it lands.
	"res://ui/components/housing_ui.gd",
	# The player mailbox (T130-SYN-FTCCZ): a UIPanel subclass whose rows and
	# actions are named through `create_accessible_button`.
	"res://ui/components/mail_ui.gd",
	# The parcel-trade sheet (T0G2YG-SYN-CPTEN): counterparty field, bag and
	# parcel lists, gold stepper and the open/deposit/confirm/cancel verbs, all
	# named through `UIStyles.apply_accessibility`.
	"res://ui/social/parcel_trade_ui.gd",
	"res://ui/components/skill_academy_ui.gd",
	"res://ui/components/ferry_dock_ui.gd",
	"res://ui/components/channel_settings_ui.gd",
	"res://ui/components/ignore_book_ui.gd",
	"res://ui/components/follow_manager.gd",
	"res://ui/components/action_bar.gd",
	"res://ui/components/action_menu.gd",
	"res://ui/components/loading_ui.gd",
	"res://ui/components/quick_access_bar.gd",
	"res://ui/components/settings_panel.gd",
	# Round 24: the hub notice board and the readable lore panel/shelf.
	"res://ui/components/notice_board_ui.gd",
	"res://ui/components/lore_ui.gd",
]

## The wider UI: the social, menu, respawn, community, admin and targeting
## surfaces that live outside ui/components. A screen whose controls are
## authored in a .tscn is instantiated as a SCENE -- its buttons are in the
## tree, not in the script's _ready, so `script.new()` builds an empty shell.
const SURFACES := [
	"res://ui/social/achievement_ui.gd",
	"res://ui/social/character_transfer_ui.gd",
	"res://ui/social/faction_ui.gd",
	"res://ui/social/friends_list.gd",
	"res://ui/social/guild_ui.gd",
	"res://ui/social/party_ui.gd",
	"res://ui/social/trade_ui.gd",
	"res://ui/menus/character_stats_ui.gd",
	"res://ui/menus/character_select.tscn",
	"res://ui/menus/class_card.tscn",
	"res://ui/menus/lobby.tscn",
	"res://ui/menus/login.tscn",
	"res://ui/menus/main_menu.tscn",
	"res://ui/menus/species_card.tscn",
	"res://ui/player/report_dialog.tscn",
	"res://ui/respawn/respawn_ui.tscn",
	"res://ui/community/voting_ui.tscn",
	"res://ui/admin/admin_dashboard.gd",
	"res://ui/admin/admin_toolbar.gd",
	"res://ui/targeting/target_tooltip.gd",
]

const REPORT_DIALOG := "res://ui/player/report_dialog.tscn"

const MIN_CONTROLS := 220
const MIN_SURFACES := 20
const MIN_SCANNED_FILES := 400
const MIN_PALETTE_REFS := 300

## Surfaces that build no actionable control at all: a pure display (the target
## frame). They are listed so the gate notices the day one grows a button -- an
## unnamed control there would otherwise never be surveyed. If this leg fires,
## name the new control and drop the entry. `follow_manager.gd` was the second
## entry until the follow strip started building its own rows and grew a real
## "Stop Following" button; the leg fired, and the strip is now surveyed.
const CONTROL_FREE := ["target_frame.gd"]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("panel_a11y: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])


func _run() -> void:
	# The matcher must reject each silent shape before its verdict is trusted.
	_test_coverage()
	await _test_hud_surfaces()
	await _test_hud_live_names()
	_check(_bad_label("X", "CloseButton"), "a single glyph is not a name")
	_check(_bad_label("ColorPicker", "ColorPicker"), "the node name is not a name")
	_check(_bad_label("", "Minus"), "an empty label is not a name")
	_check(not _bad_label("Zoom out", "Button"), "real words are a name")

	var total := 0
	var offenders: Array[String] = []
	var built := 0
	var empty: Array[String] = []
	var named := 0
	var silent: Array[String] = []
	var grown: Array[String] = []
	for path in PANELS + SURFACES:
		var node := _instantiate(path)
		if node == null:
			offenders.append("%s (did not instantiate)" % path.get_file())
			continue
		root.add_child(node)
		await process_frame
		await process_frame
		var acc := {"found": 0, "bad": [], "labels": []}
		_collect(node, acc)
		var found := int(acc["found"])
		total += found
		built += 1
		if found == 0 and not CONTROL_FREE.has(path.get_file()):
			empty.append(path.get_file())
		if found > 0 and CONTROL_FREE.has(path.get_file()):
			grown.append(path.get_file())
		for entry in acc["bad"]:
			offenders.append("%s: %s" % [path.get_file(), entry])
		# The PANEL must speak its own name, not its node name. UIPanel's
		# get_accessibility_info() has been the contract since the first
		# panel and had no reader, so a focused panel announced its node
		# name -- the spoken twin of a letter chip.
		if node.has_method("get_accessibility_info"):
			var shell: Node = node.get_node_or_null("Panel")
			if shell is Control:
				var spoken: String = str((shell as Control).get("accessibility_name"))
				var info: Dictionary = node.call("get_accessibility_info")
				var want: String = str(info.get("label", ""))
				if spoken == "" or spoken == String(shell.name):
					silent.append(path.get_file())
				elif spoken != want:
					silent.append("%s (says '%s', title is '%s')" % [path.get_file(), spoken, want])
				else:
					named += 1
		node.queue_free()
		await process_frame

	_check(built >= MIN_SURFACES, "the survey instantiates every listed surface", str(built))
	_check(total >= MIN_CONTROLS, "the survey instantiates real panel controls", str(total))
	_check(offenders.is_empty(), "no panel control announces a glyph or its node name",
			", ".join(offenders.slice(0, 8)))
	_check(empty.is_empty(), "every listed surface builds an actionable control",
			", ".join(empty))
	_check(grown.is_empty(), "a control-free surface that gains a control is surveyed",
			", ".join(grown))

	_check(named >= 20, "every panel speaks its own title", str(named))
	_check(silent.is_empty(), "no panel announces its node name",
			", ".join(silent.slice(0, 8)))

	# The report dialog is the player's safety surface. A palette typo used to
	# throw inside _setup_panel and leave the form at the close button.
	var report := _instantiate(REPORT_DIALOG)
	if report == null:
		_check(false, "the report dialog instantiates")
	else:
		root.add_child(report)
		await process_frame
		await process_frame
		var acc := {"found": 0, "bad": [], "labels": []}
		_collect(report, acc)
		_check(int(acc["found"]) >= 4, "the report dialog builds its form", str(acc["found"]))
		_check(acc["labels"].has("Submit Report"), "the report dialog offers a named submit")
		report.queue_free()
		await process_frame

	# A missing palette key is a silent throw: check every reference resolves.
	var keys := _palette_keys()
	_check(_palette_check("UIStyles.COLORS.accent_warning", keys).size() == 1,
			"the palette audit rejects a key the palette does not have")
	_check(_palette_check("UIStyles.COLORS.error", keys).is_empty(),
			"the palette audit accepts a key the palette has")
	_check(_palette_check("UIStyles.COLORS.has(\"x\")", keys).is_empty(),
			"the palette audit reads .has() as a method, not a key")
	var files := _gd_files("res://")
	_check(files.size() >= MIN_SCANNED_FILES, "the palette audit walks the source tree", str(files.size()))
	var palette_offenders: Array[String] = []
	var seen := 0
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		seen += text.count("UIStyles.COLORS.")
		for key in _palette_check(text, keys):
			palette_offenders.append("%s: %s" % [path.get_file(), key])
	_check(seen >= MIN_PALETTE_REFS, "the palette audit sees real references", str(seen))
	_check(palette_offenders.is_empty(), "every UIStyles.COLORS reference resolves",
			", ".join(palette_offenders.slice(0, 8)))

	await _test_achievement_filter()

	# The hook itself. A `_setup_accessibility()` whose body is only `pass` is a
	# claim the surface has been handled -- the achievement panel's bug was a
	# pass body that also ran before its controls existed, and seven more panels
	# shipped the same silent body. A no-op is invisible at runtime (a glyph
	# check still passes), so the scan reads the source.
	_check(_noop_a11y_in("func _setup_accessibility() -> void:\n\tpass\n"),
		"the hook scan rejects a body that only returns pass")
	_check(_noop_a11y_in("func _setup_accessibility() -> void:\n\t# nothing yet\n\tpass\n"),
		"the hook scan sees through a comment to the pass")
	_check(not _noop_a11y_in("func _setup_accessibility() -> void:\n\tfocus_mode = Control.FOCUS_ALL\n\tpass\n"),
		"the hook scan accepts a body that does anything")
	_check(not _noop_a11y_in("func other() -> void:\n\tpass\n"),
		"the hook scan only reads the accessibility hook")
	var ui_files := _gd_files("res://ui")
	_check(ui_files.size() >= 60, "the hook scan walks the UI tree", str(ui_files.size()))
	var noop := _noop_a11y_files(ui_files)
	_check(noop.is_empty(), "no panel leaves _setup_accessibility a no-op",
			", ".join(noop.slice(0, 8)))


func _instantiate(path: String) -> Node:
	if path.ends_with(".tscn"):
		var packed = load(path)
		return packed.instantiate() if packed != null else null
	var script = load(path)
	return script.new() if script != null else null


func _palette_keys() -> Dictionary:
	var out := {}
	for key in UIStyles.COLORS.keys():
		out[String(key)] = true
	return out


func _palette_check(text: String, keys: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var re := RegEx.new()
	re.compile("UIStyles\\.COLORS\\.([a-z_]+)")
	for m in re.search_all(text):
		var key := m.get_string(1)
		if keys.has(key):
			continue
		var end := m.get_end()
		if end < text.length() and text[end] == "(":
			continue
		out.append(key)
	return out


## COVERAGE -- every UIPanel subclass under res://ui is surveyed here, or its
## scene sibling is. Five surfaces (settings_panel, action_menu, action_bar,
## loading_ui, quick_access_bar) sat outside the gate and the survey said
## nothing about them; adding them found the settings panel announcing
## "@CheckButton@800" on every toggle and the action menu announcing its node
## name. A list is only a gate if something fails when a panel is missing.
func _test_coverage() -> void:
	var listed: Dictionary = {}
	for path in PANELS + SURFACES:
		listed[path] = true
	var missing: Array[String] = []
	for path in _gd_files("res://ui"):
		if not _is_panel_script(path):
			continue
		if listed.has(path) or listed.has(path.replace(".gd", ".tscn")):
			continue
		missing.append(path)
	missing.sort()
	_check(missing.is_empty(), "every UIPanel subclass is surveyed by this gate",
		", ".join(missing) if not missing.is_empty() else "%d scripts" % (PANELS.size() + SURFACES.size()))


## The HUD widgets are not UIPanel subclasses, so the survey above never saw
## them: six of them set `focus_mode = Control.FOCUS_ALL` and NOTHING else, so a
## keyboard user could tab onto the minimap, the party stack or the boss bar and
## be told nothing -- the surface was reachable and silent. A focusable surface
## must speak, and a display that MOVES must say where it moved to.
## A container that turns focus ON for widgets it does not own: each of those
## widgets names itself (buff_bar, action_bar, quick_access_bar), so the manager
## is not the surface and carries no name of its own.
const FOCUS_DELEGATES := ["menu_manager.gd"]

const HUD_SURFACES := [
	"res://ui/components/boss_health_bar.gd",
	"res://ui/components/buff_bar.gd",
	"res://ui/components/main_menu_bar.gd",
	"res://ui/components/minimap.gd",
	"res://ui/components/party_frames.gd",
	"res://ui/components/target_frame.gd",
]


func _test_hud_surfaces() -> void:
	# Static: every focusable script under ui/ names itself.
	var silent: Array[String] = []
	for path in _gd_files("res://ui"):
		var text := FileAccess.get_file_as_string(path)
		if not text.contains("focus_mode = Control.FOCUS_ALL"):
			continue
		if text.contains("apply_accessibility(") or text.contains("accessibility_name"):
			continue
		# A UIPanel subclass is named by the base (_apply_accessibility reads
		# get_accessibility_info()), so the name lives in another file.
		if _is_panel_script(path):
			continue
		if FOCUS_DELEGATES.has(path.get_file()):
			continue
		silent.append(path)
	_check(silent.is_empty(), "every focusable ui script names itself",
		", ".join(silent) if not silent.is_empty() else "%d hud surfaces" % HUD_SURFACES.size())
	# Runtime: the built widget carries a real name, not its node name.
	var nameless: Array[String] = []
	for path in HUD_SURFACES:
		var node := _instantiate(path)
		if node == null:
			nameless.append("%s (did not instantiate)" % path.get_file())
			continue
		root.add_child(node)
		await process_frame
		await process_frame
		var spoken := str(node.get("accessibility_name")) if "accessibility_name" in node else ""
		if spoken == "" or spoken == String(node.name) or _bad_label(spoken, String(node.name)):
			nameless.append("%s (says '%s')" % [path.get_file(), spoken])
		node.queue_free()
		await process_frame
	_check(nameless.is_empty(), "every hud surface speaks a name of its own",
		", ".join(nameless))


## A name set once at _ready is a name that goes STALE: the boss bar would keep
## announcing 100 percent after the fight started. These legs drive the value and
## read the spoken name back, so a missing _speak_state() call is caught where it
## matters (the update path), not at build time.
func _test_hud_live_names() -> void:
	var boss := _instantiate("res://ui/components/boss_health_bar.gd")
	if boss != null:
		root.add_child(boss)
		await process_frame
		boss.call("set_boss", "boss_test", "Void Lord", 200)
		boss.call("update_health", 100, 200)
		await process_frame
		var boss_name := str(boss.get("accessibility_name"))
		_check(boss_name.contains("Void Lord") and boss_name.contains("50"),
			"the boss bar speaks the boss and the number", boss_name)
		boss.queue_free()
		await process_frame
	var buffs := _instantiate("res://ui/components/buff_bar.gd")
	if buffs != null:
		root.add_child(buffs)
		await process_frame
		buffs.call("add_buff", "buff_test", null, 10.0)
		await process_frame
		var one_buff := str(buffs.get("accessibility_name"))
		buffs.call("add_buff", "debuff_test", null, 5.0, 1, true)
		await process_frame
		var both := str(buffs.get("accessibility_name"))
		_check(one_buff.contains("1 buff") and both.contains("1 debuff"),
			"the effects bar counts what it shows", "%s -> %s" % [one_buff, both])
		buffs.queue_free()
		await process_frame
	var target := _instantiate("res://ui/components/target_frame.gd")
	if target != null:
		root.add_child(target)
		await process_frame
		target.call("set_target", {"id": "wolf_test", "name": "Wolf", "level": 10, "health": 50, "max_health": 100})
		await process_frame
		var spoken := str(target.get("accessibility_name"))
		target.call("clear_target")
		await process_frame
		var cleared := str(target.get("accessibility_name"))
		_check(spoken.contains("Wolf") and spoken.contains("50"),
			"the target frame speaks who and how hurt", spoken)
		_check(cleared == "No target", "an emptied target frame says so", cleared)
		target.queue_free()
		await process_frame


## Achievement rows only: the list also carries a ScrollTail spacer so the last
## card clears the scroll edge, and that spacer is not a row the score counts.
func _ach_row_count(list: Node) -> int:
	var n := 0
	for child in list.get_children():
		if String(child.name).begins_with("Row_"):
			n += 1
	return n


func _is_panel_script(path: String) -> bool:
	var text := FileAccess.get_file_as_string(path)
	return text.contains('extends "res://ui/components/ui_panel.gd"') or text.contains("extends UIPanel")


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := dir_path.path_join(entry)
		if dir.current_is_dir():
			if entry != "tests" and not entry.begins_with("."):
				out.append_array(_gd_files(full))
		elif entry.ends_with(".gd"):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return out


## Every UI script that declares `_setup_accessibility` with a body that only
## returns `pass`. The body is the first indented run after the signature.
func _noop_a11y_files(files: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		if text == "" or not text.contains("func _setup_accessibility"):
			continue
		if _noop_a11y_in(text):
			out.append(path.get_file())
	return out


## True when the accessibility hook in `text` has no effect: every line of its
## body is blank, a comment, or `pass`.
func _noop_a11y_in(text: String) -> bool:
	var re := RegEx.new()
	var err := re.compile("func _setup_accessibility\\(\\)\\s*->\\s*void:[^\\n]*\\n((?:\\t[^\\n]*\\n?)*)")
	if err != OK:
		return false
	var m := re.search(text)
	if m == null:
		return false
	var body := m.get_string(1)
	if body.strip_edges() == "":
		return true
	for line in body.split("\n"):
		var t := line.strip_edges()
		if t == "" or t == "pass" or t.begins_with("#"):
			continue
		return false
	return true


func _bad_label(label: String, node_name: String) -> bool:
	var trimmed := label.strip_edges()
	return trimmed.length() <= 2 or trimmed == node_name or trimmed.begins_with("@")


func _collect(node: Node, acc: Dictionary) -> void:
	for child in node.get_children():
		if child is BaseButton or child is Slider:
			acc["found"] = int(acc["found"]) + 1
			var label := String(child.get("accessibility_name"))
			if label == "" and child is BaseButton:
				label = (child as BaseButton).text
			if label.strip_edges() == "":
				label = String(child.name)
			var labels: Array = acc["labels"]
			labels.append(label.strip_edges())
			if _bad_label(label, String(child.name)):
				var bad: Array = acc["bad"]
				bad.append("%s=%s" % [child.name, label.strip_edges()])
		_collect(child, acc)


## The achievement panel's filter bar and its score line.
##
## The bar carried its own {id, name} list -- a second spelling of
## AchievementData.Category, with "Meta" for a value the enum calls ACHIEVEMENT.
## The list now comes from the schema, so a category added to the enum appears
## without touching the panel. And the score line used to count only the rows it
## had just drawn: filtering to Combat turned "Unlocked: 3 / 40" into "3 / 21",
## which is not the player's standing.
func _test_achievement_filter() -> void:
	var AchievementData = load("res://core/schemas/achievement_data.gd")
	var labels: Array = []
	for category in AchievementData.categories():
		labels.append(AchievementData.category_label(category))
	_check(not labels.has(""), "every Category has a display name", str(labels))
	_check(labels.size() == AchievementData.Category.size(),
		"the display table covers the enum", "%d vs %d" % [labels.size(), AchievementData.Category.size()])

	var panel = load("res://ui/social/achievement_ui.gd").new()
	root.add_child(panel)
	await process_frame
	panel.open("probe_a11y_player")
	await process_frame

	var bar: Node = panel.get_node_or_null("Panel/Main/FilterBar/TabBar")
	_check(bar != null, "the achievement panel has a filter bar")
	if bar == null:
		panel.queue_free()
		return
	var tabs: Array = []
	for child in bar.get_children():
		tabs.append(str(child.text))
	var expected: Array = ["All"]
	expected.append_array(labels)
	_check(tabs == expected, "the filter bar is All + one tab per Category, in enum order", str(tabs))

	var stats := panel.get_node_or_null("Panel/Main/Stats") as Label
	var list: Node = panel.get_node_or_null("Panel/Main/AchievementScroll/AchievementList")
	_check(stats != null and list != null, "the stats line and the list exist")
	if stats != null and list != null:
		var all_text := stats.text
		var all_rows: int = _ach_row_count(list)
		panel._on_category_selected(int(AchievementData.Category.COMBAT))
		await process_frame
		var combat_rows: int = _ach_row_count(list)
		_check(combat_rows > 0 and combat_rows < all_rows,
			"the Combat tab narrows the list", "%d of %d" % [combat_rows, all_rows])
		_check(stats.text.begins_with(all_text),
			"the score line keeps the player's standing when filtered",
			"%s -> %s" % [all_text, stats.text])
		_check(stats.text.contains("showing %d" % combat_rows),
			"the score line says how many rows the filter is showing", stats.text)
		panel._on_category_selected(-1)
		await process_frame
		_check(_ach_row_count(list) == all_rows, "the All tab restores the full list")
		_check(stats.text == all_text, "and the score line drops the (showing N) note")
	panel.queue_free()
	await process_frame
