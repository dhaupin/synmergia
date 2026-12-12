## test_ui_buttons - the button law: one theme vocabulary, one HUD chip.
##
## The theme already knows five button kinds (default, PrimaryButton,
## DangerButton, GhostButton, TabButton). What kept breaking was the door: a
## script would build its own StyleBoxFlat and install it on a Button, so the
## same "red means destructive" idea was authored as a bg colour here and a
## border there. This gate makes the door the only way in.
##
## Two rules:
##   * an `add_theme_stylebox_override("normal"/"hover"/"pressed")` call in
##     `ui/` must pass a FACTORY (`UIStyles.create_*` / `UIStyles.apply_*`),
##     or carry a `# ui-button-exempt: <reason>` marker (a circular drag
##     handle is a touch target, not a button);
##   * every `theme_type_variation` string is one the theme registers -- a
##     typo there fails silently at runtime (the Control just keeps the
##     default look), which is exactly the drift this pass removes.
##
## And the wider door it opens: NO `StyleBoxFlat` is built anywhere in `ui/`
## outside `ui_styles.gd`. A hand-built box is a shape no other surface can
## see; the factory file is the one place shapes are authored. A bar is the
## other half of the surface -- its trough and fill are the theme's, and a
## site passes only the fill colour (`UIStyles.apply_bar_styles`).
extends SceneTree

const UI_ROOT := "res://ui"
const HELPER_FILE := "ui_styles.gd"
const MARKER := "ui-button-exempt"
const SURFACE_MARKER := "ui-surface-exempt"
const STYLEBOX := "StyleBoxFlat.new()"
const OVERRIDES := [
	"add_theme_stylebox_override(\"normal\"",
	"add_theme_stylebox_override(\"hover\"",
	"add_theme_stylebox_override(\"pressed\"",
]

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_scanner()
	_test_stylebox_door()
	_test_variation_vocabulary()
	_test_tree()
	_test_no_hand_built_styleboxes()
	_test_dead_doors()
	_test_hook_shadowing()
	_test_live_chip()
	_test_tabs()
	await _test_live_category_row()
	_test_bars()
	print("test_ui_buttons: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])

## Every violation of the button law in `text`, as "line N: <line>".
func _hand_built_buttons(text: String, file: String) -> Array[String]:
	var out: Array[String] = []
	if file == HELPER_FILE:
		return out
	var lines := text.split("\n")
	for i in lines.size():
		var line: String = lines[i]
		var hit := false
		for needle in OVERRIDES:
			if line.contains(needle):
				hit = true
				break
		if not hit:
			continue
		if line.contains("UIStyles.create_") or line.contains("UIStyles.apply_"):
			continue
		if _exempted(lines, i):
			continue
		out.append("line %d: %s" % [i + 1, line.strip_edges()])
	return out

## The marker must carry a reason, and it exempts the contiguous block it
## starts: a chip installs normal/hover/pressed/focus in four adjacent lines,
## and stating the reason once above the block is the point of the block.
func _exempted(lines: PackedStringArray, index: int, marker: String = MARKER) -> bool:
	var at := index
	var looked := 0
	while at >= 0 and looked < 10:
		var line: String = lines[at]
		if line.strip_edges() == "" and at != index:
			return false
		var marker_at := line.find(marker)
		if marker_at != -1:
			var reason := line.substr(marker_at + marker.length()).strip_edges()
			reason = reason.trim_prefix(":").strip_edges()
			return reason != ""
		at -= 1
		looked += 1
	return false

func _test_scanner() -> void:
	var hand := "btn.add_theme_stylebox_override(\"normal\", style)"
	_check("the scanner detects a hand-built button stylebox",
			_hand_built_buttons(hand, "x.gd").size() == 1)
	_check("the scanner accepts the overlay chip factory",
			_hand_built_buttons("UIStyles.apply_overlay_button(btn)", "x.gd").is_empty())
	_check("the scanner accepts a panel factory on a caption",
			_hand_built_buttons("lbl.add_theme_stylebox_override(\"normal\", UIStyles.create_panel_style())", "x.gd").is_empty())
	_check("the scanner accepts a marked exemption",
			_hand_built_buttons("# ui-button-exempt: circular drag handle\n" + hand, "x.gd").is_empty())
	_check("an exemption with no reason is still a violation",
			_hand_built_buttons("# ui-button-exempt\n" + hand, "x.gd").size() == 1)
	_check("the scanner ignores the factory's own file",
			_hand_built_buttons(hand, HELPER_FILE).is_empty())

## The whole surface: a StyleBoxFlat built outside the factory file is a shape
## nobody else can reuse. Zero sites, and the scanner is self-tested first so a
## clean run means something.
func _test_stylebox_door() -> void:
	var hand := "var style := StyleBoxFlat.new()"
	_check("the stylebox scanner detects a hand-built box",
			_styleboxes(hand, "x.gd").size() == 1)
	_check("the stylebox scanner accepts the factory file",
			_styleboxes(hand, HELPER_FILE).is_empty())
	_check("a marked surface exemption is allowed",
			_styleboxes("# ui-surface-exempt: an engine-drawn ghost\n" + hand, "x.gd").is_empty())
	var reasonless := _styleboxes("# ui-surface-exempt\n" + hand, "x.gd")
	_check("a surface exemption with no reason is a violation",
			reasonless.size() == 1, "n=%d" % reasonless.size())

func _styleboxes(text: String, file: String) -> Array[String]:
	var out: Array[String] = []
	if file == HELPER_FILE:
		return out
	var lines := text.split("\n")
	for i in lines.size():
		if not lines[i].contains(STYLEBOX):
			continue
		if _exempted(lines, i, SURFACE_MARKER):
			continue
		out.append("line %d: %s" % [i + 1, lines[i].strip_edges()])
	return out

func _test_variation_vocabulary() -> void:
	var theme_script := load("res://core/ui/ui_theme.gd")
	var known: Array = []
	known.append_array(theme_script.BUTTON_VARIATIONS)
	known.append_array(theme_script.LABEL_VARIATIONS)
	known.append_array(theme_script.PANEL_VARIATIONS)
	var bad: Array[String] = []
	var used := 0
	for path in _walk(UI_ROOT, ".gd"):
		for name in _variations(_read(path)):
			used += 1
			if not known.has(name):
				bad.append("%s: %s" % [path.get_file(), name])
	_check("every theme_type_variation is one the theme registers",
			bad.is_empty(), "%d sites, %s" % [used, ", ".join(bad)] if not bad.is_empty() else "%d sites" % used)

func _variations(text: String) -> Array[String]:
	var out: Array[String] = []
	for line in text.split("\n"):
		var at := line.find("theme_type_variation = \"")
		if at == -1:
			continue
		var rest := line.substr(at + "theme_type_variation = \"".length())
		var close := rest.find("\"")
		if close > 0:
			out.append(rest.substr(0, close))
	return out

func _test_tree() -> void:
	var offenders: Array[String] = []
	for path in _walk(UI_ROOT, ".gd"):
		for hit in _hand_built_buttons(_read(path), path.get_file()):
			offenders.append("%s %s" % [path.get_file(), hit])
	_check("no UI script builds a button stylebox by hand",
			offenders.is_empty(), "" if offenders.is_empty() else ", ".join(offenders))

func _test_no_hand_built_styleboxes() -> void:
	var offenders: Array[String] = []
	for path in _walk(UI_ROOT, ".gd"):
		for hit in _styleboxes(_read(path), path.get_file()):
			offenders.append("%s %s" % [path.get_file(), hit])
	_check("no UI script builds a StyleBoxFlat outside the factory file",
			offenders.is_empty(), "" if offenders.is_empty() else ", ".join(offenders))

## One tab row: the buttons are the theme's TabButton, one ButtonGroup makes
## the selection exclusive, and no panel paints the active stop itself. Before
## this, every tab bar was hand-built and re-coloured the active tab, so the
## variation was registered but never used by a factory.
func _test_tabs() -> void:
	var styles = load("res://ui/components/ui_styles.gd")
	var btn: Button = styles.create_tab_button("Buy")
	_check("a tab is the TabButton variation", btn.theme_type_variation == "TabButton",
			str(btn.theme_type_variation))
	_check("a tab is a toggle with a hit-sized stop",
			btn.toggle_mode and btn.custom_minimum_size.x > 0,
			"min_x=%d" % int(btn.custom_minimum_size.x))
	_check("a tab paints no colour of its own (the variation does)",
			not btn.has_theme_color_override("font_color")
					and not btn.has_theme_color_override("font_pressed_color"))
	btn.free()

	var picked: Array = []
	var row: HBoxContainer = styles.create_tab_row([
		{"id": 7, "name": "One"},
		{"id": 9, "name": "Two"}
	], func(tab_id): picked.append(tab_id))
	var first := row.get_node("Tab0") as Button
	var second := row.get_node("Tab1") as Button
	_check("the row starts on the first tab",
			first.button_pressed and not second.button_pressed)
	_check("both tabs share one ButtonGroup, so two can never be lit",
			first.button_group != null and first.button_group == second.button_group)
	second.button_pressed = true
	_check("pressing a tab unpresses the other",
			second.button_pressed and not first.button_pressed)
	second.pressed.emit()
	_check("the row binds each tab's id", picked == [9], str(picked))
	row.free()

	# The scanner must see a private copy before its verdict is trusted.
	_check("the tab-factory scanner detects a private copy",
			_private_tab_factory("func _create_tab_button(text: String, id: int) -> Button:\n") == 1)
	_check("the tab-factory scanner accepts the shared factory",
			_private_tab_factory("var btn := UIStyles.create_tab_button(\"Buy\")\n") == 0)
	var offenders: Array[String] = []
	for path in _walk(UI_ROOT, ".gd"):
		if path.get_file() == HELPER_FILE:
			continue
		if _private_tab_factory(_read(path)) > 0:
			offenders.append(path.get_file())
	_check("no panel keeps a private tab factory", offenders.is_empty(), str(offenders))


## A private copy of the tab factory: a `func ...tab_button(...)`. The one in
## `character_panel` is why that panel still painted its own tab colours after
## the variation existed -- a second copy of a thing that had a home.
func _private_tab_factory(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("func [a-z_]*tab_button\\s*\\(")
	return rx.search_all(text).size()

## The achievement panel's filter bar is a row now. It used to leave EVERY
## pressed tab lit: the click handler refreshed the list and nothing un-pressed
## the previous category, so two categories stayed gold at once.
func _test_live_category_row() -> void:
	var panel = load("res://ui/social/achievement_ui.gd").new()
	get_root().add_child(panel)
	await process_frame
	var bar: Node = panel.find_child("FilterBar", true, false)
	if bar == null:
		_check("the achievement panel builds its filter bar", false, "no FilterBar")
		panel.queue_free()
		return
	var buttons: Array[Button] = []
	for child in bar.find_children("*", "Button", true, false):
		buttons.append(child as Button)
	_check("the achievement filter bar is a row of tabs",
			buttons.size() >= 2 and buttons[0].theme_type_variation == "TabButton",
			"%d buttons, %s" % [buttons.size(), buttons[0].theme_type_variation if buttons.size() > 0 else "-"])
	_check("one group owns the selection",
			buttons.size() >= 2 and buttons[0].button_group != null
					and buttons[0].button_group == buttons[1].button_group)
	var lit := 0
	for b in buttons:
		if b.button_pressed:
			lit += 1
	_check("exactly one category starts lit", lit == 1, str(lit))
	buttons[1].button_pressed = true
	lit = 0
	for b in buttons:
		if b.button_pressed:
			lit += 1
	_check("picking another category unpresses the first", lit == 1, str(lit))
	panel.queue_free()


## A bar's shape is the theme's, so an unstyled bar is already consistent --
## eleven of the fifteen HUD bars used to inherit Godot's stock grey/blue.
func _test_bars() -> void:
	var theme_script := load("res://core/ui/ui_theme.gd")
	var data = load("res://core/schemas/ui_theme_data.gd").new()
	var theme: Theme = theme_script.build(data)
	var trough := theme.get_stylebox("background", "ProgressBar") as StyleBoxFlat
	var fill := theme.get_stylebox("fill", "ProgressBar") as StyleBoxFlat
	_check("the theme styles a bar's trough and fill",
			trough != null and fill != null)
	_check("both carry the sm radius",
			trough != null and fill != null
			and trough.corner_radius_top_left == data.radius_sm
			and fill.corner_radius_top_left == data.radius_sm,
			str(trough.corner_radius_top_left if trough != null else -1))

	var styles = load("res://ui/components/ui_styles.gd")
	var bar := ProgressBar.new()
	styles.apply_bar_styles(bar, styles.COLORS.error)
	var got := bar.get_theme_stylebox("fill") as StyleBoxFlat
	_check("apply_bar_styles sets the fill colour",
			got != null and got.bg_color.is_equal_approx(styles.COLORS.error))
	_check("apply_bar_styles leaves the themed trough alone",
			not bar.has_theme_stylebox_override("background"))
	styles.apply_bar_styles(bar, styles.COLORS.info, Color(0, 0, 0, 0.5))
	_check("a bar that needs its own trough overrides it",
			bar.has_theme_stylebox_override("background"))
	bar.free()

## A control that exists and does nothing is worse than a missing one: the
## player presses it and the game answers silence. Two shapes were left in
## `ui/` until round 91:
##   * a signal connected to a handler whose whole body is `pass`
##     (`hud_layer._on_panel_closed`, wired to two panels' `panel_closed`);
##   * a widget factory that hands out a close button with no callback and
##     fills the gap with a lambda that does nothing (`UIStyles.create_header`,
##     which also had no caller anywhere in `game/`).
## The law below catches both: no handler has an empty body, and no do-nothing
## lambda is installed as a handler.
func _test_dead_doors() -> void:
	# Scoped to the HUD layer's own family. The wider `ui/` tree still carries
	# silent OVERRIDES (an empty `update_accessibility_settings` on a panel that
	# inherits the base body); those are a different question and a different
	# lane, so they are counted and printed, never graded here.
	var empty_handlers: Array[String] = []
	var dead_lambdas: Array[String] = []
	for path in _walk("res://ui/hud", ".gd"):
		var text := _read(path)
		if text == "":
			continue
		var file := path.get_file()
		empty_handlers.append_array(_empty_handlers(text, file))
		dead_lambdas.append_array(_pass_lambdas(text, file))
	var wider: Array[String] = []
	for folder in ["res://ui/components", "res://ui/social"]:
		for path in _walk(folder, ".gd"):
			wider.append_array(_empty_handlers(_read(path), path.get_file()))
	_check("no signal handler in the HUD layer has an empty body",
			empty_handlers.is_empty(),
			", ".join(empty_handlers) if not empty_handlers.is_empty() else "0 empty handlers")
	_check("no do-nothing lambda is installed as a handler",
			dead_lambdas.is_empty(),
			", ".join(dead_lambdas) if not dead_lambdas.is_empty() else "0 dead lambdas")
	print("  [receipt] pass-only hooks outside the HUD layer: %d (base hooks are judged in _test_hook_shadowing)" % wider.size())

	# One header factory: `UIPanel.create_header_row` (its X is
	# `create_close_button()`). A second factory in `ui_styles.gd` had no caller
	# and its X could not close.
	var styles_text := _read("res://ui/components/ui_styles.gd")
	_check("ui_styles ships no second header factory",
			not styles_text.contains("func create_header("),
			"create_header present" if styles_text.contains("func create_header(") else "one row factory")

	# The HUD layer's own two laws. A `--script` run cannot INSTANTIATE the
	# layer (it names the `PlayerConfig` autoload identifier, which only exists
	# in a booted tree), so these read the file the way the scan above does.
	var layer_text := _read("res://ui/hud/hud_layer.gd")
	_check("the HUD layer holds no empty panel-close handler",
			not layer_text.contains("func _on_panel_closed("))
	_check("the HUD layer's panel verbs go through the panel registry",
			layer_text.contains("_open_registered_panel(\"faction\")")
				and layer_text.contains("_open_registered_panel(\"achievement\")")
				and not layer_text.contains("get_node(\"FactionUI\")"),
			"registry=%s scene copy=%s" % [
				str(layer_text.contains("_open_registered_panel(\"faction\")")),
				str(layer_text.contains("get_node(\"FactionUI\")"))])

	# Round 93: the HUD scene carries no FactionUI/AchievementUI INSTANCE.
	# MenuManager builds the only pair; the scene copies shadowed them and were
	# a second full-screen panel nothing could open.
	var scene_text := _read("res://ui/hud/hud_layer.tscn")
	_check("the HUD scene ships no FactionUI/AchievementUI instance",
			not scene_text.contains("[node name=\"FactionUI\"")
				and not scene_text.contains("[node name=\"AchievementUI\"")
				and not scene_text.contains("social/faction_ui.gd")
				and not scene_text.contains("social/achievement_ui.gd"),
			"faction=%s achievement=%s" % [
				str(scene_text.contains("FactionUI")),
				str(scene_text.contains("AchievementUI"))])
	_check("the HUD layer has no scene-copy fallback for a panel",
			not layer_text.contains("_find(\"FactionUI\""),
			"fallback present" if layer_text.contains("_find(\"FactionUI\"") else "registry only")


## Every `func` in `text` whose body is only `pass`, as "file:line N". The body
## is the run of indented lines after the signature; comments and blank lines
## are skipped, so a documented `pass` is still a dead handler.
func _empty_handlers(text: String, file: String) -> Array[String]:
	var out: Array[String] = []
	var lines := text.split("\n")
	for i in lines.size():
		var line: String = lines[i]
		if not line.begins_with("func ") and not line.begins_with("static func "):
			continue
		var body: Array[String] = []
		var j := i + 1
		while j < lines.size():
			var nxt: String = lines[j]
			var trimmed := nxt.strip_edges()
			if trimmed == "":
				j += 1
				continue
			if not (nxt.begins_with("\t") or nxt.begins_with(" ")):
				break
			if not trimmed.begins_with("#"):
				body.append(trimmed)
			j += 1
		if body.size() == 1 and body[0] == "pass":
			out.append("%s:line %d" % [file, i + 1])
	return out


## Every non-comment line that installs a lambda whose body does nothing.
func _pass_lambdas(text: String, file: String) -> Array[String]:
	var out: Array[String] = []
	var lines := text.split("\n")
	for i in lines.size():
		var trimmed: String = lines[i].strip_edges()
		if trimmed.begins_with("#"):
			continue
		if trimmed.contains("func(): pass") or trimmed.contains("func() -> void: pass"):
			out.append("%s:line %d" % [file, i + 1])
	return out


## The silent-override law, in its EXACT form. A `pass`-only `func` is a defect
## only when an ANCESTOR declares the same hook:
##   * a non-empty ancestor body means the override DROPS inherited behaviour;
##   * an empty ancestor hook means the override merely REPEATS a hook that was
##     already empty, so a reader cannot tell a deliberate no-op from a
##     forgotten one.
## A `pass`-only func with no ancestor declaration is a BASE hook (UIPanel's
## `_setup_content` is the shape subclasses implement) or an engine override,
## and is correct.
##
## Round 93 receipt: this is the law the earlier "20 silent overrides" count
## did not have. Nine of them repeated an empty UIPanel hook (action bar, quick
## access bar, loading overlay, action menu, channel settings, ignore book,
## agent roster, container) and are deleted; the six that remain are the base
## hooks themselves, plus `ui_widget._setup_widget`.
func _test_hook_shadowing() -> void:
	var paths := _walk(UI_ROOT, ".gd")
	var class_names := {}
	for path in paths:
		for line in _read(path).split("\n"):
			var t := line.strip_edges()
			if t.begins_with("class_name "):
				class_names[t.substr(11).strip_edges()] = path
	var drops: Array[String] = []
	var repeats: Array[String] = []
	var checked := 0
	var base_hooks := 0
	for path in paths:
		for hook in _pass_funcs(_read(path)):
			checked += 1
			var ancestor := _ancestor_hook(path, str(hook["name"]), class_names)
			if ancestor == "missing":
				base_hooks += 1
				continue
			var where := "%s:line %d %s()" % [path.get_file(), int(hook["line"]), str(hook["name"])]
			if ancestor == "empty":
				repeats.append(where)
			else:
				drops.append(where)
	_check("no override drops a base body that does something",
			drops.is_empty(),
			", ".join(drops) if not drops.is_empty() else "0 shadowing overrides")
	_check("no override merely repeats an empty base hook",
			repeats.is_empty(),
			", ".join(repeats) if not repeats.is_empty() else "0 redundant hooks")
	print("  [receipt] pass-only hooks in ui/: %d checked, %d are base or engine hooks" % [checked, base_hooks])


## Every top-level `func` whose whole body is `pass`, with its name and line.
## Same body rule as `_empty_handlers`: comments and blank lines are skipped, so
## a documented `pass` is still a `pass`.
func _pass_funcs(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lines := text.split("\n")
	for i in lines.size():
		var line: String = lines[i]
		if not line.begins_with("func ") and not line.begins_with("static func "):
			continue
		var rest := line.substr(line.find("func ") + 5)
		var open := rest.find("(")
		if open <= 0:
			continue
		var name := rest.substr(0, open).strip_edges()
		if name.contains(" "):
			continue
		var body: Array[String] = []
		var j := i + 1
		while j < lines.size():
			var nxt: String = lines[j]
			var trimmed := nxt.strip_edges()
			if trimmed == "":
				j += 1
				continue
			if not (nxt.begins_with("\t") or nxt.begins_with(" ")):
				break
			if not trimmed.begins_with("#"):
				body.append(trimmed)
			j += 1
		if body.size() == 1 and body[0] == "pass":
			out.append({"name": name, "line": i + 1})
	return out


## What the NEAREST ancestor that declares `hook` does with it:
## "missing" (no ancestor declares it), "empty" (the nearest is `pass`-only) or
## "body" (the nearest does real work).
func _ancestor_hook(path: String, hook: String, class_names: Dictionary) -> String:
	var seen := {}
	var current := path
	var guard := 0
	while current != "" and guard < 12:
		guard += 1
		if seen.has(current):
			break
		seen[current] = true
		current = _parent_path(current, class_names)
		if current == "":
			break
		var parent_text := _read(current)
		for f in _pass_funcs(parent_text):
			if str(f["name"]) == hook:
				return "empty"
		if _declares_func(parent_text, hook):
			return "body"
	return "missing"


## The script an `extends` line names, as a res:// path, or "" when the parent
## is an engine class (Control, SceneTree, ...).
func _parent_path(path: String, class_names: Dictionary) -> String:
	for line in _read(path).split("\n"):
		var t := line.strip_edges()
		if not t.begins_with("extends "):
			continue
		var parent := t.substr(8).strip_edges()
		if parent.begins_with("\""):
			return parent.trim_prefix("\"").trim_suffix("\"")
		if class_names.has(parent):
			return str(class_names[parent])
		return ""
	return ""


func _declares_func(text: String, hook: String) -> bool:
	for line in text.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("func %s(" % hook) or t.begins_with("static func %s(" % hook):
			return true
	return false


func _test_live_chip() -> void:
	var styles = load("res://ui/components/ui_styles.gd")
	var btn := Button.new()
	styles.apply_overlay_button(btn, styles.COLORS.accent_gold, 2, "sm", "xs")
	var normal := btn.get_theme_stylebox("normal") as StyleBoxFlat
	var hover := btn.get_theme_stylebox("hover") as StyleBoxFlat
	var pressed := btn.get_theme_stylebox("pressed") as StyleBoxFlat
	_check("the chip installs all four states",
			normal != null and hover != null and pressed != null
			and btn.get_theme_stylebox("focus") != null)
	_check("the chip is translucent at the authored alpha",
			normal != null and absf(normal.bg_color.a - styles._tokens().overlay_alpha) < 0.001,
			"a=%.2f" % (normal.bg_color.a if normal != null else -1.0))
	_check("the chip carries the accent border",
			normal != null and normal.border_color.is_equal_approx(styles.COLORS.accent_gold)
			and normal.border_width_left == 2)
	_check("hover is denser than rest, pressed is the accent",
			normal != null and hover != null and pressed != null
			and hover.bg_color.a > normal.bg_color.a
			and pressed.bg_color.is_equal_approx(styles.COLORS.accent_gold.darkened(0.35)))
	btn.free()

func _walk(dir: String, ext: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var path := dir.path_join(name)
		if d.current_is_dir():
			out.append_array(_walk(path, ext))
		elif name.ends_with(ext):
			out.append(path)
		name = d.get_next()
	d.list_dir_end()
	return out

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text
