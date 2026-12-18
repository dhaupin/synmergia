## test_ui_theme - the UI token set and the theme it builds.
##
## The point of the theme is that a Control which styles NOTHING still looks
## like the game. These legs assert that inheritance, the state coverage, the
## two rules a designer can break from data (a scale that does not climb, a
## malformed record), and that the player's reduce-motion toggle is honoured.
##
## Inheritance is asserted AFTER a frame inside the real tree: a Control's
## theme lookup is only resolved once the tree has entered, so asserting it in
## `_init()` reads the engine default and passes for the wrong reason.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
# UITheme and UIThemeData are global class_names; a same-named const here
# would shadow them and the parser could not resolve their members.

var _passed := 0
var _failed := 0

func _init() -> void:
	_test_schema_defaults()
	_test_scale_is_a_ladder()
	_test_bad_record_is_refused()
	_test_button_states()
	_test_toggle_states()
	_test_variations_exist()
	_test_scrollbar_theme()
	_test_spinbox_and_popup_theme()
	_test_text_resolves()
	_test_factories_read_the_tokens()
	_test_token_lookup_does_not_allocate()
	_test_spacing_ladder()
	_test_bar_trough_law()
	_test_colour_literals()

	# --- inside the tree ------------------------------------------------
	var host := Control.new()
	host.theme = UITheme.build()
	get_root().add_child(host)
	var label := Label.new()
	host.add_child(label)
	var button := Button.new()
	host.add_child(button)
	var caption := Label.new()
	caption.theme_type_variation = "CaptionLabel"
	host.add_child(caption)
	var panel := PanelContainer.new()
	panel.theme_type_variation = "CardPanel"
	host.add_child(panel)
	await process_frame

	_test_inheritance(label, button, caption, panel)
	await _test_theme_crosses_a_canvas_layer(button)
	_test_ensure_theme()
	_test_reduce_motion()
	_test_scrim()
	_test_panel_surface()
	host.queue_free()

	print("test_ui_theme: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

## A CanvasLayer is a THEME BOUNDARY, and every panel lives behind one.
##
## Measured (round 106/107): a Button in a pane mounted on a CanvasLayer resolved
## Godot's STOCK box (bg 0.1 at alpha 0.6, border 0.8 at 0 px) while the same
## Button under the window resolved this theme's (bg 0.145, border 0.42, 1 px).
## That is why the 800x450 market frame showed a bare underline where a Search
## field should be, and loose text where its buttons should be. `UIPanel` takes
## the window's theme now, so the pane's controls draw what the HUD's do.
func _test_theme_crosses_a_canvas_layer(window_button: Button) -> void:
	get_root().theme = UITheme.build()
	var layer := CanvasLayer.new()
	get_root().add_child(layer)
	var pane: Control = load("res://ui/components/ui_panel.gd").new()
	layer.add_child(pane)
	var probe := Button.new()
	pane.add_child(probe)
	await process_frame
	_check("a panel under a CanvasLayer takes the window's theme",
		pane.theme == get_root().theme, str(pane.theme))
	var want := window_button.get_theme_stylebox("normal") as StyleBoxFlat
	var got := probe.get_theme_stylebox("normal") as StyleBoxFlat
	var same_box: bool = want != null and got != null \
		and got.bg_color.is_equal_approx(want.bg_color) \
		and is_equal_approx(got.border_width_top, want.border_width_top)
	_check("... and its Button draws the same box as one under the window", same_box,
		"%s/%s vs %s/%s" % [got.bg_color if got else "?",
			got.border_width_top if got else "?",
			want.bg_color if want else "?", want.border_width_top if want else "?"])
	layer.queue_free()


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])

func _test_schema_defaults() -> void:
	var data = UIThemeData.new()
	_check("schema defaults validate", data.validate().is_empty(), ", ".join(data.validate()))
	_check("six rungs, low to high", data.font_steps() == [10, 12, 14, 16, 18, 24], str(data.font_steps()))
	_check("unknown step falls back to body", data.font_size("nope") == data.font_body)
	_check("unknown space falls back to md", data.space("nope") == data.space_md)

func _test_scale_is_a_ladder() -> void:
	var data = UIThemeData.new()
	data.font_title = 11
	var problems: PackedStringArray = data.validate()
	_check("a scale that does not climb is refused", not problems.is_empty(),
		problems[0] if problems.size() > 0 else "no problem reported")
	var zeroed = UIThemeData.new()
	zeroed.font_body = 0
	_check("a zero size is refused", not zeroed.validate().is_empty())

func _test_bad_record_is_refused() -> void:
	var broken = UIThemeData.new()
	broken.font_display = 2
	var theme: Theme = UITheme.build(broken)
	_check("a refused record builds the schema defaults",
		theme.get_font_size("font_size", "Label") == UIThemeData.new().font_body,
		str(theme.get_font_size("font_size", "Label")))

func _test_button_states() -> void:
	var data = UIThemeData.new()
	var theme: Theme = UITheme.build(data)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := theme.get_stylebox(state, "Button")
		_check("Button.%s is styled" % state, box is StyleBoxFlat, box.get_class() if box else "null")
	var normal: StyleBoxFlat = theme.get_stylebox("normal", "Button") as StyleBoxFlat
	_check("Button inherits the md radius", normal.corner_radius_top_left == data.radius_md,
		str(normal.corner_radius_top_left))
	_check("Button text is the label rung",
		theme.get_font_size("font_size", "Button") == data.font_size("label"))
	# Desktop density: a 16 px label padded 12 px on every side became a 44 px
	# slab. Vertical padding is the sm rung; horizontal stays md. Every state
	# and every button kind must carry the SAME padding, or the label twitches.
	_check("Button vertical padding is the sm rung",
		int(normal.content_margin_top) == data.space_sm
			and int(normal.content_margin_bottom) == data.space_sm,
		"%d/%d" % [int(normal.content_margin_top), int(normal.content_margin_bottom)])
	_check("Button horizontal padding is the md rung",
		int(normal.content_margin_left) == data.space_md
			and int(normal.content_margin_right) == data.space_md,
		"%d/%d" % [int(normal.content_margin_left), int(normal.content_margin_right)])
	for state in ["normal", "hover", "pressed", "disabled"]:
		for type_name in ["Button", "GhostButton", "PrimaryButton", "GoldButton", "DangerButton", "TabButton"]:
			var box := theme.get_stylebox(state, type_name) as StyleBoxFlat
			_check("%s.%s keeps the shared button padding" % [type_name, state],
				box != null and int(box.content_margin_left) == data.space_md
					and int(box.content_margin_top) == data.space_sm,
				"%s" % (str([int(box.content_margin_left), int(box.content_margin_top)]) if box != null else "null"))

## A CheckButton is the most-seen control in Settings > Accessibility, and it
## was the one that read as a bare grey dot in its OFF state: Godot draws the
## switch face from ICONS, so a theme that styles every Button yet ships no
## `checked`/`unchecked` texture leaves the engine's stock art behind. These
## legs assert the switch is OUR art, that OFF is a TRACK and not a dot, and
## that the knob actually moves between the two states.
func _test_toggle_states() -> void:
	var theme := UITheme.build()
	var data = UIThemeData.new()
	_check("CheckButton ships a checked icon", theme.has_icon("checked", "CheckButton"))
	_check("CheckButton ships an unchecked icon", theme.has_icon("unchecked", "CheckButton"))
	_check("CheckButton ships both disabled icons",
		theme.has_icon("checked_disabled", "CheckButton")
		and theme.has_icon("unchecked_disabled", "CheckButton"))
	_check("CheckButton ships the mirrored pair",
		theme.has_icon("checked_mirrored", "CheckButton")
		and theme.has_icon("unchecked_mirrored", "CheckButton"))
	# Negative control: the leg above must be reading OUR theme. A bare Theme
	# has no CheckButton art at all, which is exactly the defect being fixed.
	_check("a bare Theme has no CheckButton icon (the control is ours)",
		not Theme.new().has_icon("checked", "CheckButton"))

	var on: Image = theme.get_icon("checked", "CheckButton").get_image()
	var off: Image = theme.get_icon("unchecked", "CheckButton").get_image()
	var want := Vector2i(data.space("xl") + data.space("sm"), data.space("lg"))
	_check("the track is authored in spacing rungs",
		on.get_size() == want and off.get_size() == want, "%s vs %s" % [on.get_size(), want])
	_check("on and off are different art", on.get_data() != off.get_data())

	var cols := UIStyles.COLORS
	var coverage := _opaque_fraction(off)
	_check("OFF is a TRACK, not a dot", coverage >= 0.55, "%.0f%% of the icon is drawn" % (coverage * 100.0))
	# A track that is DRAWN but indistinguishable from the panel still reads as
	# a dot. The first attempt proved it: the icon covered 80% of its box and
	# rendered as a bare dot because the track was 1.9:1 on the panel surface.
	var track_contrast := _contrast(cols["border"], cols["background"])
	_check("the OFF track clears 3:1 against the panel (WCAG 1.4.11)",
		track_contrast >= 3.0, "%.2f:1" % track_contrast)
	var knob_on: Color = cols["background_dark"]
	var knob_off: Color = cols["text_primary"]
	var split := off.get_width() / 2
	_check("OFF parks the knob on the LEFT",
		_count_colour(off, knob_off, 0, split) > _count_colour(off, knob_off, split, off.get_width()),
		"%d vs %d" % [_count_colour(off, knob_off, 0, split),
			_count_colour(off, knob_off, split, off.get_width())])
	_check("ON parks the knob on the RIGHT",
		_count_colour(on, knob_on, split, on.get_width()) > _count_colour(on, knob_on, 0, split),
		"%d vs %d" % [_count_colour(on, knob_on, 0, split),
			_count_colour(on, knob_on, split, on.get_width())])
	_check("ON fills the track with the brand green",
		_count_colour(on, cols["accent_green"], 0, on.get_width()) > 0)

	var off_dis := theme.get_icon("unchecked_disabled", "CheckButton").get_image()
	_check("a disabled switch is drawn, and dimmer than a live one",
		_opaque_fraction(off_dis) >= 0.55 and _luma(off_dis) < _luma(off),
		"%.2f vs %.2f" % [_luma(off_dis), _luma(off)])

	_check("the switch has a trough for every state",
		theme.has_stylebox("normal", "CheckButton")
		and theme.has_stylebox("hover", "CheckButton")
		and theme.has_stylebox("pressed", "CheckButton"))

func _opaque_fraction(img: Image) -> float:
	var drawn := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.5:
				drawn += 1
	return float(drawn) / float(img.get_width() * img.get_height())

## Palette colours are floats; a texture is 8-bit, so a component lands within
## 1/255 of the authored value (0.7 grey reads back as 178/255 = 0.698). Match
## at that resolution rather than with is_equal_approx, or the leg fails on
## rounding rather than on the defect.
func _count_colour(img: Image, c: Color, x0: int, x1: int) -> int:
	var tol := 1.5 / 255.0
	var n := 0
	for y in img.get_height():
		for x in range(x0, x1):
			var p := img.get_pixel(x, y)
			if p.a > 0.5 and absf(p.r - c.r) <= tol and absf(p.g - c.g) <= tol \
					and absf(p.b - c.b) <= tol:
				n += 1
	return n

## WCAG relative luminance, then the 1.4.3 contrast ratio.
func _contrast(a: Color, b: Color) -> float:
	var la := _relative_luminance(a)
	var lb := _relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

func _relative_luminance(c: Color) -> float:
	return 0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b)

func _channel(v: float) -> float:
	return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)

func _luma(img: Image) -> float:
	var total := 0.0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			total += (c.r + c.g + c.b) / 3.0
	return total / float(img.get_width() * img.get_height())

func _test_variations_exist() -> void:
	var theme: Theme = UITheme.build(UIThemeData.new())
	for type_name in UITheme.BUTTON_VARIATIONS:
		_check("%s is a Button variation" % type_name,
			theme.get_type_variation_base(type_name) == "Button", theme.get_type_variation_base(type_name))
	for type_name in UITheme.LABEL_VARIATIONS:
		_check("%s is a Label variation" % type_name,
			theme.get_type_variation_base(type_name) == "Label", theme.get_type_variation_base(type_name))
	for type_name in UITheme.PANEL_VARIATIONS:
		_check("%s is a PanelContainer variation" % type_name,
			theme.get_type_variation_base(type_name) == "PanelContainer", theme.get_type_variation_base(type_name))
	var primary: StyleBoxFlat = theme.get_stylebox("normal", "PrimaryButton") as StyleBoxFlat
	_check("PrimaryButton carries the brand green", primary.bg_color == UIStyles.COLORS.accent_green)

## Scrollbars were the last stock control: ScrollContainer lists (Settings,
## the vault grid, the expanded menu) drew Godot's pale pill beside our dark
## panels. One trough plus a palette grabber on both bar types, thickness from
## the xs rung.
func _test_scrollbar_theme() -> void:
	var theme: Theme = UITheme.build(UIThemeData.new())
	var data = UIThemeData.new()
	var bare := Theme.new()
	for type_name in ["VScrollBar", "HScrollBar"]:
		_check("%s ships a themed trough and grabber" % type_name,
			theme.has_stylebox("scroll", type_name) and theme.has_stylebox("grabber", type_name)
			and theme.has_stylebox("grabber_highlight", type_name)
			and theme.has_stylebox("grabber_pressed", type_name))
		var trough := theme.get_stylebox("scroll", type_name) as StyleBoxFlat
		_check("%s trough thickness comes from the xs rung" % type_name,
			trough != null and int(trough.content_margin_left) == data.space("xs")
			and int(trough.content_margin_right) == data.space("xs"))
		var grabber := theme.get_stylebox("grabber", type_name) as StyleBoxFlat
		_check("%s grabber paints the palette slate" % type_name,
			grabber != null and grabber.bg_color == UIStyles.COLORS.border.darkened(0.05))
		var pressed := theme.get_stylebox("grabber_pressed", type_name) as StyleBoxFlat
		_check("%s pressed grabber is the accent gold" % type_name,
			pressed != null and pressed.bg_color == UIStyles.COLORS.accent_gold)
		_check("a bare Theme has no %s grabber (it was the stock pill)" % type_name,
			not bare.has_stylebox("grabber", type_name))

## SpinBox and PopupMenu were the last two stock controls. A SpinBox's arrows
## were the engine's pale glyphs on the dark field (Market sell row); a
## PopupMenu drew the stock grey plate and white text (buff bar categories).
func _test_spinbox_and_popup_theme() -> void:
	var theme: Theme = UITheme.build(UIThemeData.new())
	var data = UIThemeData.new()
	var bare := Theme.new()
	for half in ["up", "down"]:
		for state in ["", "_hovered", "_pressed", "_disabled"]:
			var key := "%s_background%s" % [half, state]
			_check("SpinBox.%s is a palette box" % key,
				theme.has_stylebox(key, "SpinBox") and theme.get_stylebox(key, "SpinBox") is StyleBoxFlat)
		_check("SpinBox %s arrows idle in the secondary ink" % half,
			theme.get_color("%s_icon_modulate" % half, "SpinBox") == UIStyles.COLORS.text_secondary)
		_check("SpinBox %s arrows hover in the primary ink" % half,
			theme.get_color("%s_hover_icon_modulate" % half, "SpinBox") == UIStyles.COLORS.text_primary)
		_check("SpinBox %s arrows press in the accent gold" % half,
			theme.get_color("%s_pressed_icon_modulate" % half, "SpinBox") == UIStyles.COLORS.accent_gold)
		_check("SpinBox %s arrows disable to the disabled ink" % half,
			theme.get_color("%s_disabled_icon_modulate" % half, "SpinBox") == UIStyles.COLORS.text_disabled)
	_check("SpinBox arrow buttons take the xl width rung",
		theme.get_constant("buttons_width", "SpinBox") == data.space("xl"))
	_check("SpinBox gaps take the xs rung",
		theme.get_constant("field_and_buttons_separation", "SpinBox") == data.space("xs")
			and theme.get_constant("buttons_vertical_separation", "SpinBox") == data.space("xs"))
	_check("SpinBox drops the stock hairlines between field and buttons",
		theme.get_stylebox("field_and_buttons_separator", "SpinBox") is StyleBoxEmpty
			and theme.get_stylebox("up_down_buttons_separator", "SpinBox") is StyleBoxEmpty)
	_check("a bare Theme has no SpinBox arrow boxes (they were the stock glyphs)",
		not bare.has_stylebox("up_background", "SpinBox"))

	var panel := theme.get_stylebox("panel", "PopupMenu") as StyleBoxFlat
	_check("PopupMenu ships a palette panel",
		panel != null and panel.bg_color == UIStyles.COLORS.background.lightened(0.03))
	var hover := theme.get_stylebox("hover", "PopupMenu") as StyleBoxFlat
	_check("PopupMenu's hover row is a palette box with the highlight border",
		hover != null and hover.bg_color == UIStyles.COLORS.background.lightened(0.12)
			and hover.border_color == UIStyles.COLORS.border_highlight)
	_check("PopupMenu rows paint the primary ink, hover the accent gold, disabled the disabled ink",
		theme.get_color("font_color", "PopupMenu") == UIStyles.COLORS.text_primary
			and theme.get_color("font_hover_color", "PopupMenu") == UIStyles.COLORS.accent_gold
			and theme.get_color("font_disabled_color", "PopupMenu") == UIStyles.COLORS.text_disabled)
	_check("PopupMenu headings paint the accent gold",
		theme.get_color("font_separator_color", "PopupMenu") == UIStyles.COLORS.accent_gold)
	_check("PopupMenu rows take the body font rung",
		theme.get_font_size("font_size", "PopupMenu") == data.font_size("body"))
	_check("PopupMenu row spacing takes the xs rung",
		theme.get_constant("v_separation", "PopupMenu") == data.space("xs"))
	_check("PopupMenu separator is a palette rule",
		theme.get_stylebox("separator", "PopupMenu") is StyleBoxLine)
	_check("a bare Theme has no PopupMenu panel (it was the stock grey plate)",
		not bare.has_stylebox("panel", "PopupMenu"))

func _test_text_resolves() -> void:
	var theme: Theme = UITheme.build(UIThemeData.new())
	var data = UIThemeData.new()
	_check("TooltipLabel uses the small rung",
		theme.get_font_size("font_size", "TooltipLabel") == data.font_size("small"))
	_check("LineEdit uses the body rung",
		theme.get_font_size("font_size", "LineEdit") == data.font_size("body"))
	_check("TitleLabel uses the title rung",
		theme.get_font_size("font_size", "TitleLabel") == data.font_size("title"))

## The factories used to carry their own radius/padding literals while the
## theme carried a second copy, so a menu button and a HUD button disagreed.
## Both read the token record now, and the CTA is a variation.
## The token lookup runs on EVERY style call, including the login and main
## menu, before DataService has read data/balance/. It used to return a fresh
## UIThemeData per call in that window -- a Resource allocation per label. The
## invariant is identity: two lookups are the same record, whichever path they
## take (authored record or the one fallback instance).
func _test_token_lookup_does_not_allocate() -> void:
	var a = UIStyles._tokens()
	var b = UIStyles._tokens()
	_check("the token lookup resolves a record", a != null)
	_check("two token lookups return the same record", is_same(a, b))
	_check("font_rung reads that record", UIStyles.font_rung("body") == a.font_size("body"))


func _test_factories_read_the_tokens() -> void:
	var data = UIThemeData.new()
	var panel := UIStyles.create_panel_style()
	_check("the panel factory uses the lg radius", panel.corner_radius_top_left == data.radius_lg,
		str(panel.corner_radius_top_left))
	_check("the panel factory pads by the lg space",
		int(panel.content_margin_left) == data.space_lg,
		str(panel.content_margin_left))
	var chip := UIStyles.create_overlay_button_style()
	_check("the chip factory uses the sm radius", chip.corner_radius_top_left == data.radius_sm,
		str(chip.corner_radius_top_left))
	_check("the chip factory is translucent at the authored alpha",
		absf(chip.bg_color.a - data.overlay_alpha) < 0.001, "a=%.2f" % chip.bg_color.a)

	var cta := Button.new()
	UIStyles.apply_cta_button(cta)
	_check("the CTA is the PrimaryButton variation, not a private stylebox",
		cta.theme_type_variation == "PrimaryButton", cta.theme_type_variation)
	_check("the CTA no longer carries a hand-built normal stylebox",
		not cta.has_theme_stylebox_override("normal"))
	cta.free()

## A screen built before the HUD must still get the one theme.
func _test_ensure_theme() -> void:
	var host := Control.new()
	get_root().add_child(host)
	var saved: Theme = get_root().theme
	get_root().theme = null
	UIStyles.ensure_theme(host)
	_check("ensure_theme attaches the one theme to a bare root", get_root().theme != null)
	get_root().theme = saved
	host.queue_free()

func _test_inheritance(label: Label, button: Button, caption: Label, panel: PanelContainer) -> void:
	var data = UIThemeData.new()
	_check("a bare Label inherits the body rung",
		label.get_theme_font_size("font_size") == data.font_body,
		str(label.get_theme_font_size("font_size")))
	_check("a bare Button inherits the label rung",
		button.get_theme_font_size("font_size") == data.font_size("label"),
		str(button.get_theme_font_size("font_size")))
	_check("a bare Button inherits a stylebox", button.get_theme_stylebox("normal") is StyleBoxFlat)
	_check("CaptionLabel resolves to the caption rung",
		caption.get_theme_font_size("font_size") == data.font_size("caption"),
		str(caption.get_theme_font_size("font_size")))
	_check("CardPanel inherits the panel stylebox", panel.get_theme_stylebox("panel") is StyleBoxFlat)

func _test_reduce_motion() -> void:
	# The settings panel's toggle writes this account setting; before the fix
	# nothing read it and every tween animated anyway.
	var config = get_root().get_node_or_null("PlayerConfig")
	if config == null:
		print("  skip  reduce-motion toggle (no PlayerConfig in this context)")
		return
	var previous = config.get_account_setting("reduce_motion", false)
	config.set_account_setting("reduce_motion", true, false)
	_check("the player's reduce-motion toggle is honoured", UIStyles.is_reduce_motion_enabled())
	_check("reduce motion collapses an animation to zero",
		UIStyles.get_animation_duration(0.3) == 0.0,
		str(UIStyles.get_animation_duration(0.3)))
	var node := Node.new()
	get_root().add_child(node)
	var tween: Tween = UIStyles.create_accessible_tween(node, 0.3)
	_check("the reduce-motion tween is flagged to skip", tween.get_meta("ui_reduce_motion", false) == true)
	tween.kill()
	node.queue_free()
	config.set_account_setting("reduce_motion", previous, false)
	_check("the toggle restores", UIStyles.get_animation_duration(0.3) == 0.3 or previous == true)

## One authored alpha is the only veil the game owns. A site that wants a
## softer one derives it with a weight (a bar's trough is half a scrim); a
## site that wants a darker one gets high contrast. Nothing else authors a
## black-with-alpha rectangle.
func _test_scrim() -> void:
	var data: UIThemeData = UIThemeData.new()
	_check("the schema authors one scrim alpha in (0, 1]",
		data.scrim_alpha > 0.0 and data.scrim_alpha <= 1.0, str(data.scrim_alpha))
	var opaque: UIThemeData = UIThemeData.new()
	opaque.scrim_alpha = 1.5
	_check("a scrim alpha above 1 is refused", not opaque.validate().is_empty())
	var clear: UIThemeData = UIThemeData.new()
	clear.scrim_alpha = 0.0
	_check("a zero scrim is refused (an invisible veil is a bug, not a choice)",
		not clear.validate().is_empty())

	var authored: float = UIStyles._tokens().scrim_alpha
	var veil: Color = UIStyles.scrim()
	_check("scrim() is black at the authored alpha",
		veil.r == 0.0 and veil.g == 0.0 and veil.b == 0.0 and is_equal_approx(veil.a, authored),
		str(veil.a))
	_check("a weight derives a softer veil from the SAME alpha (a bar's trough is half)",
		is_equal_approx(UIStyles.scrim(0.5).a, authored * 0.5), str(UIStyles.scrim(0.5).a))

	var config = get_root().get_node_or_null("PlayerConfig")
	if config == null:
		print("  skip  the high-contrast veil (no PlayerConfig in this context)")
	else:
		var previous = config.get_account_setting("high_contrast", false)
		config.set_account_setting("high_contrast", true, false)
		_check("the player's high-contrast toggle is honoured", UIStyles.is_high_contrast_enabled())
		_check("high contrast deepens the veil by the authored gain",
			is_equal_approx(UIStyles.scrim().a,
				minf(1.0, authored * UIStyles.SCRIM_HIGH_CONTRAST_GAIN)),
			str(UIStyles.scrim().a))
		config.set_account_setting("high_contrast", previous, false)
		_check("the high-contrast toggle restores",
			is_equal_approx(UIStyles.scrim().a, authored) or previous == true)

	# The scanner must still see a hand-set veil before its verdict is trusted.
	_check("the veil scanner detects a hand-set dim",
		_scrim_literals("dim.color = Color(0, 0, 0, 0.55)").size() == 1)
	_check("a text outline is not a veil",
		_scrim_literals('label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))').is_empty())

	var offenders: Array[String] = []
	for root in ["res://ui", "res://core"]:
		for path in _walk(root, ".gd"):
			if path.get_file() == "ui_styles.gd":
				continue
			for px in _scrim_literals(_read(path)):
				offenders.append("%s (%s)" % [path.get_file(), px])
	_check("no ui or core script hand-authors a veil", offenders.is_empty(), str(offenders))

## The panel surface: one stylebox factory that pads, one heading variation,
## and one header row. A panel that copies any of them is the drift.
func _test_panel_surface() -> void:
	var data = UIThemeData.new()

	var panel_style: StyleBoxFlat = UIStyles.create_panel_style()
	_check("a panel is padded by the token, not flush against its border",
		int(panel_style.content_margin_left) == data.space_lg,
		str(panel_style.content_margin_left))
	_check("a panel inherits the lg radius",
		panel_style.corner_radius_top_left == data.radius_lg,
		str(panel_style.corner_radius_top_left))

	var tight: StyleBoxFlat = UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs")
	_check("a tighter panel says a rung, not a pixel",
		tight.corner_radius_top_left == data.radius_sm
			and int(tight.content_margin_left) == data.space_xs,
		"%d / %d" % [tight.corner_radius_top_left, int(tight.content_margin_left)])

	var theme := UITheme.build()
	_check("a panel heading is the TitleLabel variation",
		theme.get_font_size("font_size", "TitleLabel") == data.font_size("title"))
	_check("a panel heading is the accent, so gold is not re-invented per panel",
		theme.get_color("font_color", "TitleLabel") == UIStyles.COLORS.accent_gold)

	var surface := UIPanel.new()
	var row := surface.create_header_row("Guild Management")
	var title := row.get_node_or_null("Title") as Label
	var close_btn := row.get_node_or_null("CloseButton") as Button
	_check("the header row carries a Title label", title != null)
	_check("the header title takes the variation and paints nothing itself",
		title != null and title.theme_type_variation == "TitleLabel"
			and not title.has_theme_font_size_override("font_size")
			and not title.has_theme_color_override("font_color"),
		title.theme_type_variation if title else "no title")
	# The leg used to assert the tooltip and the size and CALL that
	# accessible: 20 live panels shipped an X whose only label was "X".
	# ROUND 108 RESTATEMENT: this leg pinned the literal 36x36, and that box drew
	# 22 PHYSICAL px on an 800x450 glass. The close chip now takes the tap floor
	# (`max(CLOSE_MIN, UIStyles.tap_floor())`), so the law is "the authored floor
	# or the glass's, whichever is larger" -- still a real bound, not a looser one.
	_check("the header close button is the accessible one, not a bare Button",
		close_btn != null and close_btn.tooltip_text != ""
			and close_btn.custom_minimum_size.x >= UIPanel.CLOSE_MIN
			and close_btn.custom_minimum_size.x >= UIStyles.tap_floor(),
		str(close_btn.custom_minimum_size) if close_btn else "no close button")
	_check("the X is NAMED, and names the panel it closes",
		String(close_btn.get("accessibility_name")) == "Close Guild Management",
		String(close_btn.get("accessibility_name")) if close_btn else "no close button")
	surface.free()

	# One box per panel: the content helper hands back the SAME Main the header
	# pass fills, instead of adding a sibling "Content" box beside it.
	var boxed := UIPanel.new()
	boxed.name = "BoxProbe"
	var panel_node := boxed._setup_base_panel()
	var main_node := panel_node.get_node_or_null("Main")
	var content_node := boxed.add_content_to_panel(panel_node)
	_check("add_content_to_panel returns the panel's Main",
			content_node != null and content_node == main_node,
			content_node.name if content_node else "null")
	_check("the content helper adds no second box",
			panel_node.get_node_or_null("Content") == null
					and panel_node.get_child_count() == 1,
			str(panel_node.get_child_count()))
	_check("get_content reads the same box", boxed.get_content() == main_node)
	boxed.free()

	# The scanner must see a hand-built header before its verdict is trusted.
	_check("the header scanner detects a hand-built row",
		_hand_built_headers("var header := HBoxContainer.new()\n\theader.name = \"Header\"\n") == 1)
	_check("the header scanner accepts the shared row",
		_hand_built_headers("var header := create_header_row(\"Trade\")\n") == 0)

	var offenders: Array[String] = []
	for path in _walk("res://ui", ".gd"):
		if not _read(path).contains('extends "res://ui/components/ui_panel.gd"'):
			continue
		var n := _hand_built_headers(_read(path))
		if n > 0:
			offenders.append("%s (%d)" % [path.get_file(), n])
	_check("no UIPanel subclass builds its own header row", offenders.is_empty(), str(offenders))

## A colour is a token, and a reset is Color.WHITE. Two shapes leak, both
## found by hand this round: a theme colour override painted with a literal
## that IS a palette value (a re-inline that drifts the moment the palette is
## retuned), and a modulate "reset" written as Color(1, 1, 1, 1) instead of
## Color.WHITE (which would tint every icon if the palette ever tinted text).
## The scan covers both, with a self-test each so a scanner that stops matching
## fails instead of reporting a clean tree.
func _test_colour_literals() -> void:
	_check("the colour scanner catches an inlined token",
		_token_literal_overrides('add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))\n') == 1)
	_check("the colour scanner accepts the token",
		_token_literal_overrides('add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)\n') == 0)
	_check("the colour scanner ignores a bespoke hue",
		_token_literal_overrides('add_theme_color_override("font_color", Color(0.55, 0.95, 0.75))\n') == 0)
	_check("the colour scanner ignores a comment",
		_token_literal_overrides('# font_color was Color(1, 1, 1) once\n') == 0)
	_check("the modulate scanner catches an inlined state",
		_modulate_token_literals('icon.modulate = Color(1, 1, 1, 0.5)\n') == 1)
	_check("the modulate scanner accepts the token",
		_modulate_token_literals('icon.modulate = UIStyles.COLORS.dim\n') == 0)
	_check("the modulate scanner leaves a bespoke tint alone",
		_modulate_token_literals('marker.modulate = Color(1, 1, 1, 0.65)\n') == 0)

	_check("the black scanner catches the literal",
		_black_literals('lbl.add_theme_color_override("outline_color", Color(0, 0, 0, 1))\n') == 1)
	_check("the black scanner accepts Color.BLACK",
		_black_literals('lbl.add_theme_color_override("outline_color", Color.BLACK)\n') == 0)
	_check("the clear scanner catches the literal",
		_transparent_literals('img.set_pixel(0, 0, Color(0, 0, 0, 0))\n') == 1)
	_check("the clear scanner accepts Color.TRANSPARENT",
		_transparent_literals('img.set_pixel(0, 0, Color.TRANSPARENT)\n') == 0)
	_check("the black scanner leaves a shadow alone",
		_black_literals('lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))\n') == 0)

	_check("the reset scanner catches a white literal",
		_white_resets('icon.modulate = Color(1, 1, 1, 1)\n') == 1)
	_check("the reset scanner accepts Color.WHITE",
		_white_resets('icon.modulate = Color.WHITE\n') == 0)
	_check("the reset scanner sees a tween target",
		_white_resets('tween.tween_property(icon, "modulate", Color(1, 1, 1), 0.3)\n') == 1)
	_check("the reset scanner leaves a tinted modulate alone",
		_white_resets('icon.modulate = Color(1, 1, 1, 0.65)\n') == 0)

	var tokens: Array[String] = []
	var resets: Array[String] = []
	for path in _walk("res://ui", ".gd"):
		if path.get_file() == "ui_styles.gd":
			continue
		var text := _read(path)
		var a := _token_literal_overrides(text)
		var b := _white_resets(text)
		if a > 0:
			tokens.append("%s (%d)" % [path.get_file(), a])
		if b > 0:
			resets.append("%s (%d)" % [path.get_file(), b])
	_check("no theme colour override re-inlines a palette token", tokens.is_empty(), str(tokens))
	_check("no modulate reset is a white literal", resets.is_empty(), str(resets))

	var opaque_black: Array[String] = []
	var clear: Array[String] = []
	for path in _walk("res://ui", ".gd"):
		if path.get_file() == "ui_styles.gd":
			continue
		var text := _read(path)
		var a := _black_literals(text)
		var b := _transparent_literals(text)
		if a > 0:
			opaque_black.append("%s (%d)" % [path.get_file(), a])
		if b > 0:
			clear.append("%s (%d)" % [path.get_file(), b])
	_check("no UI writes Color(0, 0, 0) for black", opaque_black.is_empty(), str(opaque_black))
	_check("no UI writes Color(0, 0, 0, 0) for clear", clear.is_empty(), str(clear))

	var states: Array[String] = []
	for path in _walk("res://ui", ".gd"):
		if path.get_file() == "ui_styles.gd":
			continue
		var n := _modulate_token_literals(_read(path))
		if n > 0:
			states.append("%s (%d)" % [path.get_file(), n])
	_check("no modulate re-inlines a palette state", states.is_empty(), str(states))

	# One palette. A second colour dict is how `TEXT_COLORS` drifted: its
	# `info` and `success` were different colours from `COLORS.info` and
	# `COLORS.success`, so a tooltip and a toast disagreed about "info".
	var palettes: Array[String] = []
	var prx := RegEx.new()
	prx.compile("(?m)^const ([A-Z_]*COLORS) := \\{")
	for m in prx.search_all(_read("res://ui/components/ui_styles.gd")):
		palettes.append(m.get_string(1))
	palettes.sort()
	_check("the palette set is COLORS plus its contrast variant",
		palettes == ["COLORS", "HIGH_CONTRAST_COLORS"], str(palettes))

	# A dead palette read: `UIStyles.SKILL_COLORS.tier_mythic` shipped and
	# `SKILL_COLORS` had no such key, so every skill-academy stat row threw on
	# the tier colour. The read must name a key that exists.
	var palettes_by_name := {
		"COLORS": UIStyles.COLORS,
		"HIGH_CONTRAST_COLORS": UIStyles.HIGH_CONTRAST_COLORS,
		"RARITY_COLORS": UIStyles.RARITY_COLORS,
	}
	_check("the dead-read scanner catches a missing key",
		_dead_palette_reads("var c = UIStyles.COLORS.tier_mythic\n", palettes_by_name) == 1)
	_check("the dead-read scanner ignores a Dictionary method",
		_dead_palette_reads("if UIStyles.COLORS.has(\"dim\"):\n", palettes_by_name) == 0)
	_check("the dead-read scanner accepts a real key",
		_dead_palette_reads("var c = UIStyles.COLORS.text_gold\n", palettes_by_name) == 0)
	_check("the dead-read scanner ignores an unknown palette name",
		_dead_palette_reads("var c = UIStyles.SOMETHING_ELSE.x\n", palettes_by_name) == 0)
	var dead: Array[String] = []
	for root in ["res://ui", "res://core"]:
		for path in _walk(root, ".gd"):
			var n := _dead_palette_reads(_read(path), palettes_by_name)
			if n > 0:
				dead.append("%s (%d)" % [path.get_file(), n])
	_check("no palette read names a key that does not exist", dead.is_empty(), str(dead))


## An `add_theme_color_override("<key>_color", Color(r, g, b[, a]))` whose
## value equals a `UIStyles.COLORS` entry. A bespoke hue (a mint, a warning
## orange) is content, not drift, and does not match.
func _token_literal_overrides(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("add_theme_color_override\\(\"[a-z_]*color\",\\s*Color\\(([^)]*)\\)")
	var n := 0
	for m in rx.search_all(text):
		var line_start := text.rfind("\n", m.get_start()) + 1
		var line := text.substr(line_start, m.get_start() - line_start)
		if line.strip_edges().begins_with("#"):
			continue
		var parts := m.get_string(1).split(",")
		if parts.size() < 3:
			continue
		var c := Color(parts[0].to_float(), parts[1].to_float(), parts[2].to_float(),
				parts[3].to_float() if parts.size() > 3 else 1.0)
		for key in UIStyles.COLORS:
			if (UIStyles.COLORS[key] as Color).is_equal_approx(c):
				n += 1
				break
	return n


## A `UIStyles.<PALETTE>.<key>` read where `<PALETTE>` is one of the known
## palettes and `<key>` is not in it. A Dictionary property read on a missing
## key is a runtime error, not a null, so the read has to be checked statically.
func _dead_palette_reads(text: String, palettes: Dictionary) -> int:
	var rx := RegEx.new()
	rx.compile("UIStyles\\.([A-Z][A-Z_]*)\\.([a-z][a-z0-9_]*)")
	var n := 0
	# Dictionary methods are not keys (`COLORS.has(...)` is a call).
	const METHODS := ["has", "get", "keys", "values", "size", "is_empty", "duplicate", "merge"]
	for m in rx.search_all(text):
		var palette: String = m.get_string(1)
		if not palettes.has(palette) or METHODS.has(m.get_string(2)):
			continue
		if not (palettes[palette] as Dictionary).has(m.get_string(2)):
			n += 1
	return n


## A `modulate` set to a literal that equals a palette state (`dim`, `spent`).
## The value is a state, so it belongs to the palette, not to the call site.
func _modulate_token_literals(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("modulate\"?[^\\n]*Color\\(\\s*([\\d.]+)\\s*,\\s*([\\d.]+)\\s*,\\s*([\\d.]+)\\s*(?:,\\s*([\\d.]+)\\s*)?\\)")
	var n := 0
	for m in rx.search_all(text):
		var line_start := text.rfind("\n", m.get_start()) + 1
		if text.substr(line_start, m.get_start() - line_start).strip_edges().begins_with("#"):
			continue
		var c := Color(m.get_string(1).to_float(), m.get_string(2).to_float(), m.get_string(3).to_float(),
				m.get_string(4).to_float() if m.get_string(4) != "" else 1.0)
		if c.a >= 1.0:
			continue
		for key in UIStyles.COLORS:
			if (UIStyles.COLORS[key] as Color).is_equal_approx(c):
				n += 1
				break
	return n


## An opaque black written as `Color(0, 0, 0, 1)`: `Color.BLACK` says it once.
## A shadow (`Color(0, 0, 0, 0.9)`) is a translucent black, not this shape.
func _black_literals(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("Color\\(\\s*0\\.?0?\\s*,\\s*0\\.?0?\\s*,\\s*0\\.?0?\\s*,\\s*1\\.?0?\\s*\\)")
	return rx.search_all(text).size()


## A fully clear colour written as `Color(0, 0, 0, 0)`: `Color.TRANSPARENT`.
func _transparent_literals(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("Color\\(\\s*0\\.?0?\\s*,\\s*0\\.?0?\\s*,\\s*0\\.?0?\\s*,\\s*0\\.?0?\\s*\\)")
	return rx.search_all(text).size()


## A `modulate` set (or tweened) to an opaque white literal. The reset is
## `Color.WHITE`; a white literal only LOOKS identical until the palette moves.
func _white_resets(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("modulate\"?[^\\n]*Color\\(\\s*1\\.?0?\\s*,\\s*1\\.?0?\\s*,\\s*1\\.?0?\\s*(?:,\\s*1\\.?0?\\s*)?\\)")
	var n := 0
	for m in rx.search_all(text):
		var line_start := text.rfind("\n", m.get_start()) + 1
		var line := text.substr(line_start, m.get_start() - line_start)
		if line.strip_edges().begins_with("#"):
			continue
		n += 1
	return n


## The spacing ladder: the same leak the type gate closed, one axis over. The
## token record owns five steps; a layout that needs a gap reads
## `UIStyles.space()` instead of writing the pixel, and the scan fails on the
## literal. Comment lines are skipped: a doc naming the old number is history.
func _test_spacing_ladder() -> void:
	var data = UIThemeData.new()
	var steps: Array[int] = data.space_steps()
	_check("the spacing ladder has five steps", steps.size() == 5, str(steps))
	var climbs := true
	for i in range(1, steps.size()):
		if steps[i] <= steps[i - 1]:
			climbs = false
	_check("the spacing ladder climbs", climbs, str(steps))
	_check("space() reads the authored record", UIStyles.space("lg") == data.space_lg,
			str(UIStyles.space("lg")))
	_check("an unknown space falls back to md", UIStyles.space("nope") == data.space_md)
	_check("snap_space() ties climb, so a snapped gap is never tighter",
			UIStyles.snap_space(6) == data.space_sm and UIStyles.snap_space(10) == data.space_md
					and UIStyles.snap_space(1) == data.space_xs,
			"%d/%d/%d" % [UIStyles.snap_space(6), UIStyles.snap_space(10), UIStyles.snap_space(1)])

	# The scanner must see a literal gap before its verdict is trusted.
	_check("the gap scanner detects a literal separation",
			_gap_literals("box.add_theme_constant_override(\"separation\", 10)\n") == 1)
	_check("the gap scanner accepts a rung",
			_gap_literals("box.add_theme_constant_override(\"separation\", UIStyles.space(\"md\"))\n") == 0)
	_check("the gap scanner ignores a comment",
			_gap_literals("# a separation of 10 was the old way\n") == 0)
	_check("the gap scanner rejects a rung-valued literal too",
		_gap_literals("box.add_theme_constant_override(\"separation\", 8)\n") == 1)
	# AGENTS.md: "`0` and `custom_minimum_size` are not gaps and are not gated."
	# A flush grid needs zero separation, so the scanner must not flag it.
	_check("the gap scanner accepts a zero separation (no gap at all)",
		_gap_literals("box.add_theme_constant_override(\"separation\", 0)\n") == 0)
	_check("the gap scanner sees both axis separations",
			_gap_literals("box.add_theme_constant_override(\"h_separation\", 2)\n") == 1)

	var offenders: Array[String] = []
	for root in ["res://ui", "res://core"]:
		for path in _walk(root, ".gd"):
			var n := _gap_literals(_read(path))
			if n > 0:
				offenders.append("%s (%d)" % [path.get_file(), n])
	_check("no gap in the UI is a pixel literal", offenders.is_empty(), str(offenders))


## The pool-bar trough law. It started on the self frame and the target frame
## made it a second caller, so it moved to the palette owner; a boss bar, a
## party frame and the loader now call it too. The floors are the ones the
## self-frame gate measured: 2.0 against the panel, 1.8 against the fill, 0.10
## of chroma. The grey this replaced measured 1.40:1 and 0.04.
const TROUGH_MIN_CONTRAST := 2.0
const TROUGH_MIN_STEP := 1.8
const TROUGH_MIN_CHROMA := 0.10

func _test_bar_trough_law() -> void:
	var panel: Color = UIStyles.COLORS.background_dark
	var pools := ["error", "info", "accent_gold", "success", "accent_green", "caution"]
	for key in pools:
		var fill: Color = UIStyles.COLORS[key]
		var trough: Color = UIStyles.bar_trough(fill, panel)
		_check("%s trough is a visible slot on the panel" % key,
			_contrast(trough, panel) >= TROUGH_MIN_CONTRAST, "%.2f:1" % _contrast(trough, panel))
		_check("%s trough keeps the pool's hue" % key,
			_chroma(trough) >= TROUGH_MIN_CHROMA, "%.2f" % _chroma(trough))
		_check("%s fill still reads against its own trough" % key,
			_contrast(fill, trough) >= TROUGH_MIN_STEP, "%.2f:1" % _contrast(fill, trough))
		_check("%s bar is legible empty" % key, _trough_is_legible(trough, fill, panel))
	_check("the law defaults to the HUD surface",
		UIStyles.bar_trough(UIStyles.COLORS.info).is_equal_approx(
			UIStyles.bar_trough(UIStyles.COLORS.info, panel)))
	_check("a different panel moves the trough with it",
		not UIStyles.bar_trough(UIStyles.COLORS.info, UIStyles.COLORS.background).is_equal_approx(
			UIStyles.bar_trough(UIStyles.COLORS.info, panel)))
	# Round 77: a slot that kept most of the fill's chroma read as a FILLED bar
	# (the 0 / 1000 Experience row), so the authored share rose to 0.62 and the
	# slot's chroma is tempered. The numbers are the law, not a preference.
	_check("the mix is the authored share", UIStyles.BAR_TROUGH_PANEL_MIX == 0.62,
		str(UIStyles.BAR_TROUGH_PANEL_MIX))
	_check("the slot's chroma is tempered", UIStyles.BAR_TROUGH_TEMPER == 0.30,
		str(UIStyles.BAR_TROUGH_TEMPER))

	# Negative controls: the shapes this law replaced must FAIL it, or the legs
	# above would pass on any dark box.
	var gold: Color = UIStyles.COLORS.accent_gold
	var old_grey: Color = UIStyles.COLORS.border.darkened(0.55)
	_check("the old grey trough fails this law", not _trough_is_legible(old_grey, gold, panel),
		"%s, chroma %.2f, %.2f:1" % [str(old_grey), _chroma(old_grey), _contrast(old_grey, panel)])
	_check("a trough equal to the panel fails", not _trough_is_legible(panel, gold, panel))
	_check("a trough equal to its fill fails", not _trough_is_legible(gold, gold, panel))
	_check("a near-black trough fails on contrast",
		not _trough_is_legible(gold.darkened(0.92), gold, panel),
		"%.2f:1" % _contrast(gold.darkened(0.92), panel))

	# One copy of the law. The self frame's copy was moved, not aliased, so no
	# other file in `ui/` may define it -- and every pool bar must call it.
	var definers: Array[String] = []
	var callers := 0
	for path in _walk("res://ui", ".gd"):
		var text := _read(path)
		if text.contains("func bar_trough("):
			definers.append(path.get_file())
		if text.contains("UIStyles.apply_pool_bar("):
			callers += 1
	_check("exactly one bar_trough law exists", definers == ["ui_styles.gd"], str(definers))
	_check("no file still names the retired self-frame copy",
		not _read("res://ui/hud/self_frame.gd").contains("trough_for_fill("))
	_check("more than one pool bar calls the law", callers >= 4, "%d callers" % callers)

func _trough_is_legible(trough: Color, fill: Color, panel: Color) -> bool:
	return _chroma(trough) >= TROUGH_MIN_CHROMA \
		and _contrast(trough, panel) >= TROUGH_MIN_CONTRAST \
		and _contrast(fill, trough) >= TROUGH_MIN_STEP

func _chroma(c: Color) -> float:
	return maxf(maxf(c.r, c.g), c.b) - minf(minf(c.r, c.g), c.b)


## A `separation`/`margin_*` theme constant set to a pixel literal. ANY literal
## is drift, not just one that is off the ladder: the ladder is DATA
## (`UIThemeData`), so a literal that happens to equal a rung today is the same
## class of bug as `COLORS.accent_warning` -- identical until the record is
## retuned, silently wrong after. `line_separation` is text leading, not a
## layout gap, and is not on this ladder.
func _gap_literals(text: String) -> int:
	var rx := RegEx.new()
	# A gap of 0 is NOT a gap: AGENTS.md says `0` and `custom_minimum_size` are
	# not gated, and a flush cell grid legitimately asks for zero separation
	# (`character_panel.gd`'s equipment area does). The literal that matters is a
	# POSITIVE pixel count off the token ladder, so the pattern takes 1 and up.
	rx.compile("add_theme_constant_override\\(\"(?:separation|[hv]_separation|margin_[a-z]+)\",\\s*([1-9]\\d*)\\)")
	var n := 0
	for m in rx.search_all(text):
		var line_start := text.rfind("\n", m.get_start()) + 1
		var line := text.substr(line_start, m.get_start() - line_start)
		if line.strip_edges().begins_with("#"):
			continue
		n += 1
	return n


## A `HBoxContainer` that becomes the "Header" node: the copy-paste that gave
## eleven panels a plain Button for the X.
func _hand_built_headers(text: String) -> int:
	var rx := RegEx.new()
	rx.compile("HBoxContainer\\.new\\(\\)\\s*\\n\\s*\\w+\\.name = \"Header\"")
	return rx.search_all(text).size()

func _scrim_literals(text: String) -> Array[String]:
	var out: Array[String] = []
	var rx := RegEx.new()
	rx.compile("Color\\(\\s*0(?:\\.0)?,\\s*0(?:\\.0)?,\\s*0(?:\\.0)?,\\s*(0\\.\\d+)\\s*\\)")
	for m in rx.search_all(text):
		var line_start := text.rfind("\n", m.get_start()) + 1
		var line_end := text.find("\n", m.get_start())
		var line := text.substr(line_start, (line_end if line_end >= 0 else text.length()) - line_start)
		if line.contains("outline") or line.contains("shadow"):
			continue
		out.append(m.get_string(1))
	return out

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""

func _walk(root_path: String, suffix: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(root_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := root_path.path_join(name)
		if dir.current_is_dir():
			if name != "tests" and name != "addons":
				out.append_array(_walk(full, suffix))
		elif name.ends_with(suffix):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
	return out
