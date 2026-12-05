## test_panel_open_law.gd - the UIPanel open/close contract, as a gate.
##
## A panel that overrides the base contract with a facade (`close()` is `pass`,
## `is_open()` returns a constant) lies to every caller: `menu_manager` and the
## HUD hotkeys ask `is_open()` to decide what Escape closes, and the base
## `_ready()` has already set `visible = false`, so a facade `open()` that never
## touches visibility opens a panel nobody can see. `character_stats_ui` did
## exactly that until 2026-12-04.
##
## Two directions, because one alone is weak:
##   1. SOURCE: no UIPanel subclass may shadow the contract with a constant or
##      a bare `pass`, and an `open()` override must actually open (call
##      `super.open(` or set `_is_open`/`visible` itself). A fixture proves the
##      scanner can see a fault, so a broken parser cannot pass silently.
##   2. RUNTIME: the panel that was broken is opened, closed and toggled for
##      real, and its Panel/Main accessors are asked for what they claim.
##
## Run headless:
##
##   godot --headless --path game --script res://tests/test_panel_open_law.gd
##
## Exit 0 = all pass.

extends SceneTree

const UI_ROOT := "res://ui"
const BASE_EXTENDS := "res://ui/components/ui_panel.gd"
const STATS_PANEL := "res://ui/menus/character_stats_ui.gd"
const ACHIEVEMENT_PANEL := "res://ui/social/achievement_ui.gd"

## A source the scanner must flag, so leg 1 cannot pass because the parser
## stopped matching anything. Same shape as the removed facade.
const FIXTURE := "extends \"res://ui/components/ui_panel.gd\"\n\nfunc close() -> void:\n\tpass\n\nfunc is_open() -> bool:\n\treturn false\n"

var _pass := 0
var _fail := 0

func _initialize() -> void:
	await process_frame
	await _run()
	print("panel_open_law: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)

func _assert(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL: %s" % what)

func _run() -> void:
	# --- 1. the scanner itself ---------------------------------------------
	_assert(_is_constant_return(_body_of(FIXTURE, "is_open")),
		"scanner sees a constant is_open()")
	_assert(_is_bare_pass(_body_of(FIXTURE, "close")),
		"scanner sees a bare pass close()")
	_assert(_body_of(FIXTURE, "toggle") == "",
		"scanner reports no override when there is none")

	# --- 2. every UIPanel subclass ----------------------------------------
	var files: PackedStringArray = []
	_walk(UI_ROOT, files)
	var subclasses := 0
	var constant_is_open: Array = []
	var pass_close: Array = []
	var pass_toggle: Array = []
	var bypass_open: Array = []
	for path in files:
		var src := FileAccess.get_file_as_string(path)
		if not _is_subclass(src):
			continue
		subclasses += 1
		var io := _body_of(src, "is_open")
		if io != "" and _is_constant_return(io):
			constant_is_open.append(path)
		if _is_bare_pass(_body_of(src, "close")):
			pass_close.append(path)
		if _is_bare_pass(_body_of(src, "toggle")):
			pass_toggle.append(path)
		# `super.open(` and the older parent-call form `super(` both hand the
		# panel to the base's one open law; a panel that does neither must
		# set the open flag and the visibility itself (skill_academy does).
		var op := _body_of(src, "open")
		if op != "" and not (op.contains("super.open(") or op.contains("super(") or op.contains("_is_open") or op.contains("visible")):
			bypass_open.append(path)
	_assert(subclasses >= 30, "the scan found the UIPanel population (%d subclasses)" % subclasses)
	_assert(constant_is_open.is_empty(),
		"no UIPanel subclass reports a constant is_open() [%s]" % ", ".join(constant_is_open))
	_assert(pass_close.is_empty(),
		"no UIPanel subclass fakes close() with pass [%s]" % ", ".join(pass_close))
	_assert(pass_toggle.is_empty(),
		"no UIPanel subclass fakes toggle() with pass [%s]" % ", ".join(pass_toggle))
	_assert(bypass_open.is_empty(),
		"every open() override really opens [%s]" % ", ".join(bypass_open))

	# --- 3. the panel that was broken, opened for real ---------------------
	var stats_script := load(STATS_PANEL)
	_assert(stats_script != null, "character stats panel loads")
	if stats_script == null:
		return
	var stats: Control = stats_script.new()
	root.add_child(stats)
	await process_frame
	_assert(not bool(stats.call("is_open")), "the stats panel starts closed")
	var sheet: Control = stats.call("get_panel")
	_assert(sheet != null, "get_panel() is the base's Panel, not null")
	var content: Control = stats.call("get_content")
	_assert(content != null and String(content.name) == "Main",
		"get_content() is Main (the one box the header pass fills)")
	var close_btn := stats.get_node_or_null("Panel/Main/Header/CloseButton")
	_assert(close_btn is Button, "the stats panel's header carries a close button")
	if close_btn is Button:
		_assert(close_btn.pressed.get_connections().size() > 0,
			"the close button is wired to close()")
	stats.call("open", "probe_player")
	await process_frame
	_assert(bool(stats.call("is_open")), "open() reports open (was always false)")
	_assert(stats.visible, "open() makes the panel visible (was never shown)")
	stats.call("close")
	await process_frame
	_assert(not bool(stats.call("is_open")), "close() reports closed")
	_assert(not stats.visible, "close() hides the panel")

	# The sheet belongs to ONE character. Closing used to drop the data but keep
	# the numbers, so the next open painted the previous body's stats; a body
	# with no sheet at all returned early and left them there.
	stats.call("open", "probe_nobody")
	await process_frame
	var rows: Dictionary = stats.get("_stat_rows")
	_assert(str(rows["strength"]["value_lbl"].text) == "-",
		"a body with no sheet opens to the empty state, not the last character's")
	_assert(str(rows["max_health"]["value_lbl"].text) == "-",
		"the derived rows are empty too")
	rows["strength"]["value_lbl"].text = "99"
	stats.call("close")
	await process_frame
	_assert(str(rows["strength"]["value_lbl"].text) == "-",
		"close() clears the sheet (no carry-over to the next open)")

	# A LIVE body paints. The panel used to ask GameManager for
	# `get_player_entity` -- a method no service has ever had -- so every lookup
	# errored, returned null, and the sheet could never leave the empty state.
	# EntityService is the one registry of entities by id.
	var es := root.get_node_or_null("EntityService")
	_assert(es != null, "EntityService is live for the sheet check")
	if es != null:
		var body = load("res://core/entities/entity.gd").new()
		body.entity_id = "probe_sheet"
		body.character_data = load("res://core/schemas/character_data.gd").new()
		root.add_child(body)
		await process_frame
		_assert(str(es.register_entity(body, null, "probe_sheet")) == "probe_sheet",
			"the probe body registers under its entity_id")
		stats.call("open", "probe_sheet")
		await process_frame
		var live_rows: Dictionary = stats.get("_stat_rows")
		_assert(str(live_rows["strength"]["value_lbl"].text) != "-",
			"a live body paints its sheet (strength=%s)" % str(live_rows["strength"]["value_lbl"].text))
		_assert(str(live_rows["max_health"]["value_lbl"].text) != "-",
			"the derived rows read the live body (hp=%s)" % str(live_rows["max_health"]["value_lbl"].text))
		body.queue_free()
		await process_frame
		# Leave the panel CLOSED: the toggle legs below start from closed.
		stats.call("close")
		await process_frame
	stats.call("toggle", "probe_player")
	await process_frame
	_assert(bool(stats.call("is_open")) and stats.visible, "toggle() from closed opens")
	stats.call("toggle", "probe_player")
	await process_frame
	_assert(not bool(stats.call("is_open")), "toggle() from open closes")
	stats.queue_free()
	await process_frame

	# --- 4. the accessibility hook that was a no-op ------------------------
	var ach_src := FileAccess.get_file_as_string(ACHIEVEMENT_PANEL)
	_assert(not _is_bare_pass(_body_of(ach_src, "_setup_accessibility")),
		"the achievement panel's _setup_accessibility is not a bare pass")
	var ach_script := load(ACHIEVEMENT_PANEL)
	_assert(ach_script != null, "achievement panel loads")
	if ach_script == null:
		return
	var ach: Control = ach_script.new()
	root.add_child(ach)
	await process_frame
	var named := 0
	var stops := 0
	var filter_bar := ach.get_node_or_null("Panel/Main/FilterBar")
	_assert(filter_bar != null, "the achievement filter bar exists")
	if filter_bar != null:
		for child in filter_bar.get_children():
			for stop in child.get_children():
				if stop is Button:
					stops += 1
					if str(stop.get("accessibility_name")) != "":
						named += 1
	_assert(stops >= 6, "the filter row builds its stops (%d)" % stops)
	_assert(named == stops and stops > 0,
		"every filter stop is named for a screen reader (%d of %d)" % [named, stops])
	ach.queue_free()
	await process_frame

# --- source scanning -------------------------------------------------------

func _walk(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := "%s/%s" % [dir_path, entry]
			if dir.current_is_dir():
				_walk(full, out)
			elif entry.ends_with(".gd"):
				out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()

func _is_subclass(src: String) -> bool:
	return src.contains("extends \"%s\"" % BASE_EXTENDS) or src.contains("extends UIPanel")

## The body of `func <name>(`, or "" when the file does not override it: the
## lines after the signature that are indented, which is exactly GDScript's
## function body. A blank line inside the body does not end it; a line at
## column 0 does (the next declaration).
func _body_of(src: String, name: String) -> String:
	var lines := src.split("\n")
	var needle := "func %s(" % name
	for i in range(lines.size()):
		if not String(lines[i]).begins_with(needle):
			continue
		var body := ""
		for j in range(i + 1, lines.size()):
			var line := String(lines[j])
			if line.strip_edges() == "":
				continue
			if not (line.begins_with("\t") or line.begins_with(" ")):
				break
			body += line.strip_edges() + "\n"
		return body
	return ""

func _is_bare_pass(body: String) -> bool:
	return body.strip_edges() == "pass"

func _is_constant_return(body: String) -> bool:
	var trimmed := body.strip_edges()
	return trimmed == "return false" or trimmed == "return true"
