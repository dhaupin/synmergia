## test_login_main_menu_panel -- AAA UI pass 11 gates for the login screen and
## the title screen (game/ui/menus/login.*, main_menu.*, menu_center.gd).
##
## Measured defects these legs carry:
##
##   A. THE LOGIN CARD SPILLED OFF A SHORT WINDOW. At 800x450 the centred card
##      (494 px tall in sign-in mode, 654 px in register mode) drew from y -22
##      (or y -102) down past the bottom edge: the title and the offline door
##      were off screen. The card now sits in Center (menu_center.gd, a
##      DragScroll) that centres it while it fits and scrolls it when it does
##      not; the register fields stay reachable at 800x450.
##   B. THE TITLE SCREEN'S QUIT BUTTON SAT ON THE VERSION LINE. At 800x450 the
##      centred button column ran to y 446 while the bottom-right version
##      label started at y 410. The column now centres above the version band
##      and the banner takes a share of the window height; the text-only
##      fallback (no logo pack) keeps its own top band instead of colliding
##      with the buttons.
##   C. THE SCREENS WORE RAW LITERALS. login.tscn carried a raw Color fill and
##      raw error colour, main_menu.tscn raw title/subtitle/version colours,
##      and labels had no theme variations. The scenes now name only theme
##      variations (CardPanel, DisplayLabel, MutedLabel, CaptionLabel,
##      PrimaryButton/GoldButton/GhostButton) and the scripts set palette
##      tokens (UIStyles.COLORS.background_dark) instead.
##
## Run: godot --headless --path game --script res://tests/test_login_main_menu_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const LOGIN_SCENE := "res://ui/menus/login.tscn"
const MAIN_MENU_SCENE := "res://ui/menus/main_menu.tscn"
const LOGIN_TSCN := "res://ui/menus/login.tscn"
const MAIN_MENU_TSCN := "res://ui/menus/main_menu.tscn"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("LOGIN_MAIN_MENU_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## Same canvas rule as test_combat_hud_panel: set the WINDOW and the content
## size together, then wait for the visible rect to agree.
func _set_canvas(w: int, h: int) -> void:
	root.size = Vector2i(w, h)
	root.content_scale_size = Vector2i(w, h)
	await _frames(4)


func _inside(rect: Rect2, canvas: Rect2) -> bool:
	return rect.position.x >= canvas.position.x - 0.5 \
		and rect.position.y >= canvas.position.y - 0.5 \
		and rect.end.x <= canvas.end.x + 0.5 \
		and rect.end.y <= canvas.end.y + 0.5


func _tap_floor() -> float:
	return maxf(36.0, float(UIStyles.tap_floor()))


func _run() -> void:
	await _leg_login(1280, 720)
	await _leg_login(800, 450)
	await _leg_main_menu(1280, 720)
	await _leg_main_menu(800, 450)
	_leg_source_laws()


## ---------------------------------------------------------------------------
## A / C. The login screen
## ---------------------------------------------------------------------------

func _leg_login(w: int, h: int) -> void:
	var tag := "%dx%d" % [w, h]
	var packed: PackedScene = load(LOGIN_SCENE)
	_check(packed != null, "%s: login.tscn loads" % tag)
	if packed == null:
		return
	await _set_canvas(w, h)
	var login: Control = packed.instantiate()
	root.add_child(login)
	await _frames(4)
	var screen := Rect2(Vector2.ZERO, login.size)
	_check(absf(screen.size.x - float(w)) <= 1.0 and absf(screen.size.y - float(h)) <= 1.0,
		"%s: the login screen fills the canvas" % tag, str(screen))

	var center := login.get_node_or_null("Center") as ScrollContainer
	var panel := login.get_node_or_null("Center/Panel") as PanelContainer
	_check(center != null and panel != null, "%s: the login card lives in the Center scroll body" % tag)
	if center == null or panel == null:
		login.queue_free()
		await _frames(2)
		return
	var center_script: Script = center.get_script() as Script
	_check(center_script != null and String(center_script.resource_path).ends_with("menu_center.gd"),
		"%s: Center is the DragScroll centring body (menu_center.gd)" % tag,
		String(center_script.resource_path) if center_script != null else "<no script>")

	# ---- styles the screen wears ------------------------------------------
	var bg := login.get_node_or_null("Background") as ColorRect
	if w == 1280 and h == 720:
		_check(bg != null and bg.color == UIStyles.COLORS.background_dark,
			"the login fill is the palette's background_dark", str(bg.color) if bg != null else "<none>")
		_check(String(panel.theme_type_variation) == "CardPanel",
			"the login card wears the CardPanel variation", String(panel.theme_type_variation))
		_check(panel.get_theme_stylebox("panel") != null,
			"the login card draws a themed panel box")
		var title := login.find_child("Title", true, false) as Label
		var subtitle := login.find_child("Subtitle", true, false) as Label
		_check(title != null and String(title.theme_type_variation) == "DisplayLabel",
			"the login title wears DisplayLabel", String(title.theme_type_variation) if title != null else "<none>")
		_check(subtitle != null and String(subtitle.theme_type_variation) == "MutedLabel",
			"the login subtitle wears MutedLabel", String(subtitle.theme_type_variation) if subtitle != null else "<none>")
		var label_vars: Array = []
		for nm in ["UsernameLabel", "PasswordLabel", "DisplayNameLabel", "EmailLabel"]:
			var l := login.find_child(nm, true, false) as Label
			if l == null or String(l.theme_type_variation) != "MutedLabel":
				label_vars.append("%s:%s" % [nm, String(l.theme_type_variation) if l != null else "<none>"])
		_check(label_vars.is_empty(), "every field label wears MutedLabel (%s)" % str(label_vars))
		var note := login.find_child("OfflineNote", true, false) as Label
		var footer := login.find_child("Footer", true, false) as Label
		_check(note != null and footer != null
				and String(note.theme_type_variation) == "CaptionLabel"
				and String(footer.theme_type_variation) == "CaptionLabel",
			"the offline note and footer wear CaptionLabel")

	# ---- sign-in mode geometry --------------------------------------------
	var login_btn := login.find_child("LoginButton", true, false) as Button
	var register_btn := login.find_child("RegisterButton", true, false) as Button
	var offline_btn := login.find_child("OfflineButton", true, false) as Button
	_check(login_btn != null and register_btn != null and offline_btn != null,
		"%s: the three doors exist" % tag)
	if login_btn == null or register_btn == null or offline_btn == null:
		login.queue_free()
		await _frames(2)
		return
	_check(String(login_btn.theme_type_variation) == "PrimaryButton"
			and String(register_btn.theme_type_variation) == "GoldButton"
			and String(offline_btn.theme_type_variation) == "GhostButton",
		"%s: sign-in wears the primary / gold / ghost hierarchy" % tag,
		"%s / %s / %s" % [String(login_btn.theme_type_variation), String(register_btn.theme_type_variation), String(offline_btn.theme_type_variation)])

	var pr: Rect2 = panel.get_global_rect()
	var fits: bool = pr.size.y <= screen.size.y + 0.5
	if fits:
		_check(_inside(pr, screen), "%s: the sign-in card sits fully inside the screen" % tag, str(pr))
	else:
		_check(_inside(Rect2(pr.position.x, 0.0, pr.size.x, 1.0), screen),
			"%s: the tall sign-in card keeps its full width inside the screen" % tag, str(pr))
	_check(absf(pr.get_center().x - screen.get_center().x) <= 1.0,
		"%s: the sign-in card is centred horizontally" % tag, "card centre %.1f vs %.1f" % [pr.get_center().x, screen.get_center().x])
	if fits:
		_check(not center.get_v_scroll_bar().visible,
			"%s: the sign-in card needs no scrollbar" % tag)
	var spills: Array = []
	for n in panel.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or c is PanelContainer:
			continue
		if c is Label or c is Button or c is LineEdit:
			if not pr.grow(1.0).encloses(c.get_global_rect()):
				spills.append("%s %s" % [c.name, str(c.get_global_rect())])
	_check(spills.is_empty(), "%s: every visible control sits inside the sign-in card (%s)" % [tag, str(spills)])
	if not fits:
		var sv := center.get_v_scroll_bar()
		var offline_reach: float = float(sv.max_value - sv.page)
		_check(sv.visible and offline_reach >= pr.end.y - screen.end.y - 1.0,
			"%s: the tall sign-in card scrolls far enough to reveal its bottom" % tag,
			"range %.1f vs overflow %.1f" % [offline_reach, pr.end.y - screen.end.y])
		center.scroll_vertical = int(sv.max_value)
		await _frames(3)
		var offline_rect: Rect2 = offline_btn.get_global_rect()
		_check(offline_rect.end.y <= screen.end.y + 1.0,
			"%s: scrolled to the end, the offline door is on screen" % tag, str(offline_rect))
		center.scroll_vertical = 0
		await _frames(2)

	# ---- tap floor, focus and spoken names ---------------------------------
	var floor_h := _tap_floor()
	var short: Array = []
	for n in login.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree():
			continue
		if c is Button or c is LineEdit:
			if c.custom_minimum_size.y < floor_h - 0.01:
				short.append("%s %s" % [c.name, str(c.custom_minimum_size.y)])
	_check(short.is_empty(), "%s: every visible door and field meets the tap floor (%.0f px) (%s)" % [tag, floor_h, str(short)])
	var unnamed: Array = []
	for n in login.find_children("*", "Control", true, false):
		var c := n as Control
		if not c.is_visible_in_tree() or not (c is Button or c is LineEdit):
			continue
		if String(c.get("accessibility_name")) == "" or c.focus_mode == Control.FOCUS_NONE:
			unnamed.append("%s" % c.name)
	_check(unnamed.is_empty(), "%s: every door and field has a spoken name and takes focus (%s)" % [tag, str(unnamed)])

	# ---- error line uses the palette and speaks ----------------------------
	if w == 1280 and h == 720:
		var err := login.find_child("ErrorLabel", true, false) as Label
		login_btn.pressed.emit()
		await _frames(1)
		_check(err != null and err.visible and err.text == "Enter a username",
			"an empty sign-in shows the error line", err.text if err != null else "<none>")
		if err != null:
			_check(err.get_theme_color("font_color") == UIStyles.COLORS.error,
				"the error line wears the palette's error ink", str(err.get_theme_color("font_color")))
			_check(int(err.get("accessibility_live")) == int(UIStyles.LIVE_ASSERTIVE),
				"the error line is spoken assertively")
		_check(center.get_v_scroll_bar().visible == (not fits),
			"the error line keeps the scroll state honest (fits=%s)" % str(fits))
		_check(bg == null or bg.color == UIStyles.COLORS.background_dark,
			"the login fill stays the palette token")

	# ---- register mode: four fields, reachable on a short window ----------
	register_btn.pressed.emit()
	await _frames(4)
	_check(String(login_btn.text) == "Create account and enter" and String(register_btn.text) == "Back to sign in",
		"%s: register mode relabels the doors" % tag, "%s / %s" % [login_btn.text, register_btn.text])
	_check(String(login_btn.get("accessibility_name")) == "Create account and enter"
			and String(register_btn.get("accessibility_name")) == "Back to sign in",
		"%s: register mode updates the spoken names" % tag)
	_check(String(register_btn.theme_type_variation) == "GhostButton",
		"%s: 'Back to sign in' is the quiet ghost door, not a second CTA" % tag)
	var shown_fields: Array = []
	for nm in ["DisplayNameField", "EmailField"]:
		var f := login.find_child(nm, true, false) as LineEdit
		if f != null and f.is_visible_in_tree():
			shown_fields.append(nm)
	_check(shown_fields.size() == 2, "%s: register mode shows the display-name and email fields" % tag, str(shown_fields))
	pr = panel.get_global_rect()
	_check(_inside(Rect2(pr.position.x, 0.0, pr.size.x, 1.0), screen),
		"%s: the register card keeps its full width inside the screen" % tag, str(pr))
	_check(absf(pr.position.x - floorf((screen.size.x - pr.size.x) * 0.5)) <= 1.0,
		"%s: the register card is centred horizontally" % tag, "x=%.1f" % pr.position.x)
	var vbar := center.get_v_scroll_bar()
	if pr.size.y <= screen.size.y + 0.5:
		_check(_inside(pr, screen), "%s: the register card fits the screen without scrolling" % tag, str(pr))
		_check(not vbar.visible, "%s: no scrollbar when the register card fits" % tag)
	else:
		_check(vbar.visible, "%s: the tall register card scrolls" % tag)
		var reachable: float = float(vbar.max_value - vbar.page)
		_check(reachable >= pr.end.y - screen.end.y - 1.0,
			"%s: the scroll range reaches the bottom of the register card" % tag,
			"range %.1f vs overflow %.1f" % [reachable, pr.end.y - screen.end.y])
		center.scroll_vertical = int(vbar.max_value)
		await _frames(3)
		pr = panel.get_global_rect()
		var footer := login.find_child("Footer", true, false) as Control
		var bottom_rect: Rect2 = footer.get_global_rect() if footer != null else Rect2()
		_check(footer != null and bottom_rect.end.y <= screen.end.y + 1.0 and bottom_rect.end.y > screen.end.y - 40.0,
			"%s: scrolled to the end, the footer is on screen (the bottom of the card is reachable)" % tag,
			str(bottom_rect))
		var reg_spills: Array = []
		for n in panel.find_children("*", "Control", true, false):
			var c := n as Control
			if not c.is_visible_in_tree() or c is PanelContainer:
				continue
			if c is Label or c is Button or c is LineEdit:
				if not pr.grow(1.0).encloses(c.get_global_rect()):
					reg_spills.append("%s" % c.name)
		_check(reg_spills.is_empty(), "%s: the register controls stay inside the card when scrolled (%s)" % [tag, str(reg_spills)])
		center.scroll_vertical = 0
		await _frames(2)

	# Back to sign in for the next mount.
	register_btn.pressed.emit()
	await _frames(2)
	login.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## B / C. The title screen
## ---------------------------------------------------------------------------

func _menu_overlaps(menu: Control, names: Array) -> Array:
	var pairs: Array = []
	for i in range(names.size()):
		for j in range(i + 1, names.size()):
			var a := menu.find_child(String(names[i]), true, false) as Control
			var b := menu.find_child(String(names[j]), true, false) as Control
			if a == null or b == null or not a.is_visible_in_tree() or not b.is_visible_in_tree():
				continue
			if a.get_global_rect().intersects(b.get_global_rect()):
				pairs.append("%s %s x %s %s" % [a.name, str(a.get_global_rect()), b.name, str(b.get_global_rect())])
	return pairs


func _leg_main_menu(w: int, h: int) -> void:
	var tag := "%dx%d" % [w, h]
	var packed: PackedScene = load(MAIN_MENU_SCENE)
	_check(packed != null, "%s: main_menu.tscn loads" % tag)
	if packed == null:
		return
	await _set_canvas(w, h)
	var menu: Control = packed.instantiate()
	root.add_child(menu)
	await _frames(4)
	var screen := Rect2(Vector2.ZERO, menu.size)
	_check(absf(screen.size.x - float(w)) <= 1.0 and absf(screen.size.y - float(h)) <= 1.0,
		"%s: the title screen fills the canvas" % tag, str(screen))

	var start := menu.get_node_or_null("MenuButtons/StartButton") as Button
	var quit_btn := menu.get_node_or_null("MenuButtons/QuitButton") as Button
	var version := menu.get_node_or_null("Version") as Label
	_check(start != null and quit_btn != null and version != null,
		"%s: the title screen carries Start, Quit and the version line" % tag)
	if start == null or quit_btn == null or version == null:
		menu.queue_free()
		await _frames(2)
		return
	var backdrop := menu.get_node_or_null("Backdrop") as Control
	_check(backdrop != null and backdrop.get_global_rect().is_equal_approx(screen),
		"%s: the menu backdrop fills the screen" % tag, str(backdrop.get_global_rect()) if backdrop != null else "<none>")

	if w == 1280 and h == 720:
		var bg := menu.get_node_or_null("Background") as ColorRect
		_check(bg != null and bg.color == UIStyles.COLORS.background_dark,
			"the title fill is the palette's background_dark", str(bg.color) if bg != null else "<none>")
		_check(String(start.theme_type_variation) == "PrimaryButton",
			"Start is the primary CTA variation", String(start.theme_type_variation))
		_check(String(quit_btn.theme_type_variation) == "GhostButton",
			"Quit is the quiet ghost door", String(quit_btn.theme_type_variation))
		_check(String(version.theme_type_variation) == "MutedLabel",
			"the version line wears MutedLabel", String(version.theme_type_variation))
		_check(version.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"the version ink is the palette's secondary text", str(version.get_theme_color("font_color")))
		var title := menu.get_node_or_null("Title") as Label
		_check(title != null and String(title.theme_type_variation) == "DisplayLabel",
			"the wordmark label wears DisplayLabel", String(title.theme_type_variation) if title != null else "<none>")

	# ---- tap floor, focus and spoken names ---------------------------------
	var floor_h := _tap_floor()
	_check(start.custom_minimum_size.y >= floor_h - 0.01 and quit_btn.custom_minimum_size.y >= floor_h - 0.01,
		"%s: Start and Quit meet the tap floor (%.0f px)" % [tag, floor_h],
		"%s / %s" % [str(start.custom_minimum_size), str(quit_btn.custom_minimum_size)])
	_check(String(start.get("accessibility_name")) != "" and start.focus_mode != Control.FOCUS_NONE
			and String(quit_btn.get("accessibility_name")) != "" and quit_btn.focus_mode != Control.FOCUS_NONE,
		"%s: Start and Quit have spoken names and take focus" % tag)

	# ---- the drawn layout never overlaps or leaves the screen --------------
	var screen_spills: Array = []
	for nm in ["LogoBanner", "Tagline", "StartButton", "QuitButton", "Version"]:
		var c := menu.find_child(nm, true, false) as Control
		if c != null and c.is_visible_in_tree() and not _inside(c.get_global_rect(), screen):
			screen_spills.append("%s %s" % [nm, str(c.get_global_rect())])
	_check(screen_spills.is_empty(), "%s: the title-screen controls stay on screen (%s)" % [tag, str(screen_spills)])
	var pairs := _menu_overlaps(menu, ["LogoBanner", "Tagline", "StartButton", "QuitButton", "Version"])
	_check(pairs.is_empty(), "%s: the title-screen rows do not overlap each other (%s)" % [tag, str(pairs)])
	var start_top: float = start.get_global_rect().position.y
	var banner := menu.find_child("LogoBanner", true, false) as Control
	if banner != null:
		_check(banner.get_global_rect().end.y <= start_top,
			"%s: the banner sits above the Start button" % tag)
		_check(quit_btn.get_global_rect().end.y <= version.get_global_rect().position.y,
			"%s: Quit ends above the version line" % tag,
			"quit bottom %.1f, version top %.1f" % [quit_btn.get_global_rect().end.y, version.get_global_rect().position.y])

	# ---- the text-only fallback (no logo pack) ------------------------------
	var banner_cast := banner as TextureRect
	if banner_cast != null:
		menu.get_node("MenuButtons").remove_child(banner_cast)
		banner_cast.queue_free()
	var title_node := menu.get_node_or_null("Title") as Control
	var subtitle_node := menu.get_node_or_null("Subtitle") as Control
	if title_node != null:
		title_node.visible = true
	if subtitle_node != null:
		subtitle_node.visible = true
	menu.call("_fit_layout")
	await _frames(3)
	var fb_spills: Array = []
	for nm in ["Title", "Subtitle", "StartButton", "QuitButton", "Version"]:
		var c := menu.find_child(nm, true, false) as Control
		if c != null and c.is_visible_in_tree() and not _inside(c.get_global_rect(), screen):
			fb_spills.append("%s %s" % [nm, str(c.get_global_rect())])
	_check(fb_spills.is_empty(), "%s: without a logo pack the text title stays on screen (%s)" % [tag, str(fb_spills)])
	var fb_pairs := _menu_overlaps(menu, ["Title", "Subtitle", "Tagline", "StartButton", "QuitButton", "Version"])
	_check(fb_pairs.is_empty(), "%s: without a logo pack the title, subtitle and doors do not overlap (%s)" % [tag, str(fb_pairs)])
	var tagline := menu.find_child("Tagline", true, false) as Control
	_check(tagline != null and not tagline.is_visible_in_tree(),
		"%s: without a logo pack the duplicate tagline is hidden" % tag)

	menu.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## C. Source laws
## ---------------------------------------------------------------------------

func _leg_source_laws() -> void:
	var raw: Array = []
	for path in [LOGIN_TSCN, MAIN_MENU_TSCN]:
		var src := FileAccess.get_file_as_string(path)
		if src.contains("color = Color(") or src.contains("theme_override_colors/"):
			raw.append(path.get_file())
	_check(raw.is_empty(), "the login and title scenes carry no raw colour literals (%s)" % str(raw))
	var old_center: Array = []
	var login_src := FileAccess.get_file_as_string(LOGIN_TSCN)
	if login_src.contains("type=\"CenterContainer\""):
		old_center.append("login.tscn")
	_check(old_center.is_empty(), "the login card no longer centres in a non-scrolling CenterContainer")
	var center_src := FileAccess.get_file_as_string("res://ui/menus/menu_center.gd")
	_check(center_src.contains("extends \"res://ui/components/drag_scroll.gd\""),
		"menu_center.gd is the one drag-scroll law (extends DragScroll)")
	_check(center_src.contains("UIStyles.space("),
		"menu_center.gd takes its inset from the spacing rungs")
