## test_panel_contract - a panel's contract is the BASE's, and the close door
## is the panel's too.
##
## Two shapes of one defect shipped, in two panels:
##   * CharacterStatsUI shadowed the whole contract with a facade -- close() was
##     `pass`, is_open() returned false while the panel was on screen, get_panel()
##     returned null -- so the NPC menu opened a panel nothing could close.
##   * SkillAcademyUI shadowed nine methods with stubs. get_panel() returning
##     null silently disabled _clamp_panel_to_viewport() (the guard reads
##     get_panel()), set_title/set_panel_size/show_notification were `pass`, and
##     is_open() re-implemented the base flag as `_is_open and visible` to work
##     around the real cause below.
##
## The real cause: MenuManager's close path flipped `visible = false` instead of
## calling the panel's close(), so `_is_open` stayed true forever and a hidden
## panel still answered "open". The open path already routed through
## panel.open(); the close path did not.
##
## A third shape: four panels copied show_notification, all four painting
## success green, so "Failed to leave the guild." read as a success.
##
## Legs:
##   1. static: no UIPanel-derived script stubs a contract method
##   2. static: no panel re-implements show_notification (super. or nothing)
##   3. static: MenuManager's close door calls the panel's close()
##   4. runtime: the base records open/close/toggle and the accessors reach nodes
##   5. runtime: SkillAcademyUI (the nine-stub panel) inherits all of it
##   6. runtime: MenuManager._close_panel flips is_open() to false
##   7. runtime: show_notification honours `success` (error vs success colour)
##   8. static: no panel builds on the legacy _setup_ui() hook -- the base's
##      _setup_content() runs BEFORE the header pass, so content and the
##      header land in one box in one pass (two exemptions, reasoned)
##   9. runtime: a size set in _setup_panel() (BEFORE the base builds Panel)
##      reaches the Panel -- it used to be dropped to a null get_panel()
##  10. runtime: the admin dashboard is ONE box: Panel holds only Main, the
##      standard header is there, and its tabs hang off Main
##
## Run: godot --headless --path . --script res://tests/test_panel_contract.gd
extends SceneTree

const UI_ROOT := "res://ui"
const BASE_PANEL := "res://ui/components/ui_panel.gd"
const MENU_MANAGER := "res://ui/components/menu_manager.gd"
const SKILL_ACADEMY := "res://ui/components/skill_academy_ui.gd"

## The contract a UIPanel subclass inherits. A subclass may OVERRIDE one of
## these only to extend it (call super.) -- or with a reasoned
## `ui-contract-exempt:` marker, which is how a panel with a genuinely different
## verb (voting_ui's open(voter_id)) stays honest instead of hidden.
const CONTRACT := [
	"open", "close", "toggle", "is_open",
	"get_panel", "get_content", "set_title", "set_panel_size", "show_notification",
]

var _pass := 0
var _fail := 0
var _scanned := 0
var _scanned_funcs := 0


func _initialize() -> void:
	await process_frame
	_static_legs()
	_static_shape_legs()
	_static_own_panel_leg()
	_static_header_hook_leg()
	await _runtime_base_leg()
	await _runtime_academy_leg()
	_runtime_menu_manager_leg()
	await _runtime_notification_leg()
	await _runtime_authored_size_leg()
	await _runtime_admin_box_leg()
	await _runtime_theme_crossing_leg()
	await _runtime_seat_leg()
	print("panel_contract: %d passed, %d failed (%d scripts, %d funcs scanned)" \
		% [_pass, _fail, _scanned, _scanned_funcs])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


## 9: _setup_panel() runs BEFORE _setup_base_panel(), so a panel that authors
## its size in that hook (premium_shop_ui, agent_roster_ui) sized a null Panel.
## set_panel_size() remembers the request and the base applies it.
func _runtime_authored_size_leg() -> void:
	var panel: Control = load("res://ui/components/premium_shop_ui.gd").new()
	get_root().add_child(panel)
	await process_frame
	var box: Control = panel.get_panel()
	_check(box != null and box.custom_minimum_size == Vector2(460, 520),
		"a size set in _setup_panel() reaches the base Panel",
		str(box.custom_minimum_size) if box != null else "no Panel")
	panel.queue_free()
	await process_frame


## 10: the admin dashboard used to hang a hand-rolled full-rect VBox (with its
## own title bar and X) beside the base Panel. One box now: the Panel's only
## child is Main, the standard header is in it, and the tabs hang off Main.
func _runtime_admin_box_leg() -> void:
	var panel: Control = load("res://ui/admin/admin_dashboard.gd").new()
	get_root().add_child(panel)
	await process_frame
	var box: Control = panel.get_panel()
	_check(box != null, "the admin dashboard builds the base Panel")
	var main: Control = panel.get_content()
	_check(box != null and box.get_child_count() == 1,
		"the admin dashboard is one box (Panel holds only Main)",
		"%d children" % box.get_child_count() if box != null else "no Panel")
	_check(main != null and main.get_node_or_null("Header") != null,
		"the admin dashboard gets the standard header row")
	_check(main != null and main.get_node_or_null("Tabs") != null,
		"the admin dashboard's tabs hang off Main")
	panel.queue_free()
	await process_frame


## 11: THE THEME DOES NOT CROSS A CANVASLAYER (round 106/107).
##
## Measured: a Button under the root window resolves the project theme's box
## (bg 0.145, border 0.42, 1 px); the SAME Button under a CanvasLayer resolves
## Godot's STOCK box (bg 0.1 at alpha 0.6, border 0.8 at 0 px). Every panel is
## mounted on MenuManager's CanvasLayer, so every pane drew its unstyled
## controls in the stock theme -- the 800x450 frame showed the market's Search
## field as a bare underline and its sell controls as loose text, and housing's
## locked Buy as engine-default grey. `UIPanel` takes the window's theme OBJECT
## now; this leg is the receipt, and it compares against the window's own box
## rather than a colour literal.
func _runtime_theme_crossing_leg() -> void:
	var themed: Theme = UITheme.apply_root(get_root())
	_check(themed != null, "the test installs the project theme on the window")
	var direct := Button.new()
	get_root().add_child(direct)
	var layer := CanvasLayer.new()
	get_root().add_child(layer)
	var pane: Control = load(BASE_PANEL).new()
	layer.add_child(pane)
	var inside := Button.new()
	inside.name = "ThemeProbe"
	pane.add_child(inside)
	await process_frame
	_check(pane.theme == themed,
		"a panel under a CanvasLayer takes the window's theme OBJECT (not a copy)",
		str(pane.theme))
	var want := direct.get_theme_stylebox("normal") as StyleBoxFlat
	var got := inside.get_theme_stylebox("normal") as StyleBoxFlat
	_check(want != null and got != null, "both probes resolve a Button box")
	if want != null and got != null:
		_check(got.bg_color.is_equal_approx(want.bg_color),
			"a Button inside a canvas-layer panel draws the window theme's background",
			"%s vs %s" % [got.bg_color, want.bg_color])
		_check(is_equal_approx(got.border_width_top, want.border_width_top)
				and got.border_width_top > 0,
			"and the window theme's border width (a box, not the stock 0 px)",
			"%s vs %s" % [got.border_width_top, want.border_width_top])
	# The base is the one owner: a pane that defines no theme code of its own
	# (the probe above) crossed. A second definition anywhere is drift.
	var owners: Array[String] = []
	for path in _gd_files(UI_ROOT):
		if _read(path).contains("func _inherit_window_theme"):
			owners.append(path)
	_check(owners.has(BASE_PANEL), "the base defines the theme crossing", ", ".join(owners))
	direct.queue_free()
	layer.queue_free()


## 12: ONE SEAT (round 106/107). The market board landed at exactly (0,0): a
## Control child of a CanvasLayer has no box, so a CENTER-anchored Panel centred
## on 0x0, the viewport clamp shifted the escaped rect back inside, and the
## board's border became the frame's first pixel. `seat_board()` owns that maths
## -- including giving a boxless pane the canvas, so its Overlay scrim draws and
## the pane behind it is dimmed.
func _runtime_seat_leg() -> void:
	var layer := CanvasLayer.new()
	get_root().add_child(layer)
	var pane: Control = load(BASE_PANEL).new()
	layer.add_child(pane)
	await process_frame
	pane.seat_board(Vector2(580, 470))
	await process_frame
	var box: Control = pane.get_panel()
	var canvas: Rect2 = get_root().get_visible_rect()
	_check(pane.size.x > 0.0 and pane.size.y > 0.0,
		"seat_board gives a boxless pane the canvas", str(pane.size))
	if box == null:
		_check(false, "seat_board has a board to seat")
		layer.queue_free()
		return
	var rect: Rect2 = box.get_global_rect()
	_check(rect.position.x > 0.0 and rect.position.y > 0.0,
		"the board has a positive margin (not flush at 0,0)", str(rect.position))
	_check(rect.end.x <= canvas.end.x + 0.5 and rect.end.y <= canvas.end.y + 0.5,
		"the board stays inside the canvas", str(rect))
	_check(absf(rect.get_center().x - canvas.get_center().x) < 2.0,
		"the board is centred horizontally", "%s vs %s" % [rect.get_center().x, canvas.get_center().x])
	var overlay: Control = pane.get_node_or_null("Overlay")
	_check(overlay != null and overlay.size.x >= canvas.size.x - 1.0,
		"the Overlay scrim covers the canvas (the pane behind is dimmed)",
		str(overlay.size) if overlay != null else "no Overlay")
	var housing := _read("res://ui/components/housing_ui.gd")
	_check(housing.contains("seat_board("),
		"housing seats through UIPanel.seat_board()")
	_check(not housing.contains("(box.size.x - size.x)"),
		"housing carries no private copy of the centring maths")
	layer.queue_free()


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


## ============================================================================
## 1-3: the static legs
## ============================================================================

func _static_legs() -> void:
	var stubs: Array[String] = []
	var copies: Array[String] = []
	var panels := 0
	for path in _gd_files(UI_ROOT):
		var text := _read(path)
		if not _extends_ui_panel(text):
			continue
		panels += 1
		_scanned += 1
		for fn in _functions(text):
			var fname := str(fn["name"])
			_scanned_funcs += 1
			if not CONTRACT.has(fname):
				continue
			var ctx := str(fn["context"])
			if ctx.contains("ui-contract-exempt"):
				continue
			var body := str(fn["body"])
			if fname == "show_notification" and not body.contains("super."):
				copies.append("%s:%d show_notification" % [path, int(fn["line"])])
			elif _is_stub(body) and not body.contains("super."):
				stubs.append("%s:%d %s" % [path, int(fn["line"]), fname])
	_check(panels >= 15, "the scan finds the UIPanel subclasses (%d panels)" % panels)
	_check(stubs.is_empty(), "no panel stubs a contract method", ", ".join(stubs))
	_check(copies.is_empty(), "no panel re-implements show_notification", ", ".join(copies))

	var mm := _read(MENU_MANAGER)
	var close_fn := _function_named(mm, "_close_panel")
	var body := str(close_fn.get("body", ""))
	var close_at := body.find("panel.close()")
	var hide_at := body.find("panel.visible = false")
	_check(close_at >= 0, "MenuManager's close door calls the panel's close()")
	_check(close_at >= 0 and hide_at > close_at,
		"the panel's close() is tried BEFORE the visible=false fallback")


## Panels that legitimately do not build through _setup_content():
##   * action_menu -- its _setup_ui() is a LAZY builder (show_menu() builds the
##     context menu on first use, guarded by _menu_panel == null), not the base
##     hook. Renaming it would make the base build the menu during _ready.
##   * loading_ui -- the boot overlay is deliberately NOT a panel: it frees the
##     auto-built Panel and draws full-screen on self, and show_loading() skips
##     the header pass. Its builder must run AFTER the kill, not before.
const LEGACY_HOOK_EXEMPT := {
	"res://ui/components/action_menu.gd": "lazy context-menu builder (show_menu)",
	"res://ui/components/loading_ui.gd": "the overlay is not a panel (frees Panel)",
}


## 8: one hook. The base's pass is _setup_panel -> _setup_base_panel ->
## _setup_header -> _setup_standard_header -> _setup_content, so a panel that
## builds in its own _setup_ui() (called from its _ready AFTER super._ready())
## puts its body in the box AFTER the header pass ran -- the deferred second
## header pass existed only to cover that. Every panel builds in _setup_content
## now, so the second pass has nothing left to fix.
func _static_shape_legs() -> void:
	var legacy: Array[String] = []
	for path in _gd_files(UI_ROOT):
		var text := _read(path)
		if not _extends_ui_panel(text):
			continue
		if LEGACY_HOOK_EXEMPT.has(path):
			continue
		if not _function_named(text, "_setup_ui").is_empty():
			legacy.append(path)
	_check(legacy.is_empty(), "no panel builds on the legacy _setup_ui() hook",
		", ".join(legacy))
	# A pin that outlives the code it excuses is wallpaper: every exempted file
	# must still define the hook it is exempted for.
	var stale: Array[String] = []
	for path in LEGACY_HOOK_EXEMPT.keys():
		if _function_named(_read(path), "_setup_ui").is_empty():
			stale.append(path)
	_check(stale.is_empty(), "every legacy-hook exemption is still real", ", ".join(stale))
	_check(LEGACY_HOOK_EXEMPT.size() <= 2,
		"the legacy-hook exemption list has not grown", "%d exempt" % LEGACY_HOOK_EXEMPT.size())


## Panels that build their own "Panel" on purpose, with the reason. Everything
## else declares set_title()/set_panel_size() and builds its body in
## _setup_content(), so the box, the header row and the close X are the base's.
const OWN_PANEL_EXEMPT := {
	"res://ui/components/action_menu.gd": "lazy context menu: show_menu() builds it on first use",
	"res://ui/components/dialog_ui.gd": "the dialog box: bottom-anchored full-rect sheet, no header row",
}


## A panel that copies _setup_base_panel() to change a size or a tint is the
## same drift the legacy _setup_ui() hook had: the copy is where the close X,
## the header row and the size clamp stop being shared. The sweep of 2026-12-04
## converted all thirteen; this leg keeps a fourteenth from appearing.
func _static_own_panel_leg() -> void:
	var found: Array[String] = []
	for path in _gd_files(UI_ROOT):
		var text := _read(path)
		if not _extends_ui_panel(text):
			continue
		if text.contains('name = "Panel"'):
			found.append(path)
	var unexpected: Array[String] = []
	for path in found:
		if not OWN_PANEL_EXEMPT.has(path):
			unexpected.append(path)
	_check(unexpected.is_empty(),
		"no panel builds its own Panel (use _setup_base_panel)", ", ".join(unexpected))
	var stale: Array[String] = []
	for path in OWN_PANEL_EXEMPT.keys():
		if not _read(path).contains('name = "Panel"'):
			stale.append(path)
	_check(stale.is_empty(), "every own-Panel exemption is still real", ", ".join(stale))
	_check(OWN_PANEL_EXEMPT.size() <= 2,
		"the own-Panel exemption list has not grown", "%d exempt" % OWN_PANEL_EXEMPT.size())


## One header. The base's pass is _setup_panel -> _setup_base_panel ->
## _setup_header -> _setup_standard_header -> _setup_content. A panel that
## overrides _setup_header() builds a row the standard pass then decorates,
## which is how a second header row appears; the sanctioned way to add to the
## header is to override _setup_standard_header() and call super() (inventory's
## purse labels do exactly that).
func _static_header_hook_leg() -> void:
	var offenders: Array[String] = []
	for path in _gd_files(UI_ROOT):
		var text := _read(path)
		if not _extends_ui_panel(text):
			continue
		if not _function_named(text, "_setup_header").is_empty():
			offenders.append(path)
	_check(offenders.is_empty(),
		"no panel overrides _setup_header (extend _setup_standard_header instead)",
		", ".join(offenders))


## A body that returns a constant and does nothing else: `pass`, `return null`,
## `return false`. This is the stub shape; a real override does work.
func _is_stub(body: String) -> bool:
	var effective: Array[String] = []
	for raw in body.split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		effective.append(line)
	if effective.is_empty():
		return true
	for line in effective:
		if line == "pass":
			continue
		if line.begins_with("return") and not line.contains("(") and not line.contains("["):
			continue
		return false
	return true


## ============================================================================
## 4-5: the base records the state, and the academy inherits it
## ============================================================================

func _runtime_base_leg() -> void:
	var panel: Control = load(BASE_PANEL).new()
	get_root().add_child(panel)
	await process_frame
	_check(not panel.is_open() and not panel.visible, "a fresh panel is closed")
	panel.open("probe_player")
	_check(panel.is_open(), "open() records the state")
	_check(panel.visible, "open() shows the panel")
	panel.toggle("probe_player")
	_check(not panel.is_open(), "toggle() closes an open panel")
	panel.toggle("probe_player")
	_check(panel.is_open(), "toggle() reopens a closed panel")
	panel.close()
	_check(not panel.is_open() and not panel.visible, "close() clears both the flag and the node")
	panel.queue_free()


func _runtime_academy_leg() -> void:
	var panel: Control = load(SKILL_ACADEMY).new()
	get_root().add_child(panel)
	await process_frame
	_check(panel.get_panel() != null, "SkillAcademyUI's get_panel() reaches the built Panel")
	_check(panel.get_content() != null, "SkillAcademyUI's get_content() reaches Main")
	panel.set_panel_size(Vector2(300, 200))
	var built: PanelContainer = panel.get_panel()
	_check(built != null and built.custom_minimum_size == Vector2(300, 200),
		"set_panel_size() writes the real node",
		str(built.custom_minimum_size) if built != null else "no panel")
	panel.open("probe_player")
	_check(panel.is_open() and panel.visible, "SkillAcademyUI opens through the base")
	panel.close()
	_check(not panel.is_open() and not panel.visible, "SkillAcademyUI closes through the base")
	panel.queue_free()


## ============================================================================
## 6: the close door
## ============================================================================

func _runtime_menu_manager_leg() -> void:
	var mm: Node = load(MENU_MANAGER).new()
	var panel: Control = load(BASE_PANEL).new()
	get_root().add_child(panel)
	panel.open("probe_player")
	_check(panel.is_open(), "the probe panel is open before the door is used")
	var open_panels: Array = mm.get("_open_panels")
	open_panels.append("probe")
	mm.call("_close_panel", "probe", panel)
	_check(not panel.is_open(), "MenuManager's close door clears is_open()")
	_check(not panel.visible, "MenuManager's close door hides the panel")
	_check(not open_panels.has("probe"), "the registry entry is dropped")
	panel.queue_free()
	mm.free()


## ============================================================================
## 7: the toast honours its flag (four copies always painted success green)
## ============================================================================

func _runtime_notification_leg() -> void:
	var panel: Control = load(BASE_PANEL).new()
	get_root().add_child(panel)
	await process_frame
	panel.show_notification("probe failure", false)
	panel.show_notification("probe success", true)
	await process_frame
	var bad := _toast_with("probe failure")
	var good := _toast_with("probe success")
	_check(bad != null, "show_notification builds a toast")
	_check(bad != null and bad.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.error),
		"success = false paints the error colour")
	_check(good != null and good.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.success),
		"success = true paints the success colour")
	if bad != null:
		bad.queue_free()
	if good != null:
		good.queue_free()
	panel.queue_free()


func _toast_with(text: String) -> Label:
	for child in get_root().get_children():
		if child is Label and (child as Label).text == text:
			return child as Label
	return null


## ============================================================================
## Source helpers (no engine state)
## ============================================================================

func _gd_files(root: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for sub in dir.get_directories():
		out.append_array(_gd_files(root.path_join(sub)))
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(root.path_join(f))
	return out


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _extends_ui_panel(text: String) -> bool:
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("extends "):
			return l == "extends \"res://ui/components/ui_panel.gd\"" or l == "extends UIPanel"
	return false


func _functions(text: String) -> Array:
	var out: Array = []
	var lines := text.split("\n")
	var i := 0
	while i < lines.size():
		var m := RegEx.create_from_string("^func\\s+([a-z_0-9]+)\\s*\\(").search(lines[i])
		if m == null:
			i += 1
			continue
		var body: Array[String] = []
		var j := i + 1
		while j < lines.size():
			var line: String = lines[j]
			if line.strip_edges() != "" and not line.begins_with("\t"):
				break
			body.append(line)
			j += 1
		var from := maxi(0, i - 3)
		out.append({
			"name": m.get_string(1),
			"body": "\n".join(body),
			"line": i + 1,
			"context": "\n".join(lines.slice(from, i + 1)),
		})
		i = j
	return out


func _function_named(text: String, name: String) -> Dictionary:
	for fn in _functions(text):
		if str(fn["name"]) == name:
			return fn
	return {}
