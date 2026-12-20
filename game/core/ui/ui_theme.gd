## UITheme - builds the one Theme every Control inherits.
##
## Why this exists: the game had a style GUIDE (`UIStyles`) but no style
## ENFORCEMENT. 205 `Button.new()` calls, 35 of which styled themselves; 16
## distinct font sizes; five different overlay alphas. A Control with no
## override fell back to Godot's stock theme, which is why half the UI read as
## prototype and the other half as product.
##
## A Theme attached to the Window is the one enforcement point Godot offers:
## every Control that does not override an item inherits it, in menus, HUD and
## dialogs alike. `UIStyles` keeps the palette and the factories; this turns
## the palette + the `UIThemeData` scale into states a Control can inherit.
##
## Vocabulary: buttons come in six kinds (default, PrimaryButton, GoldButton,
## DangerButton, GhostButton, TabButton), panels in two (default, CardPanel) and
## labels in four (CaptionLabel, TitleLabel, DisplayLabel, MutedLabel). Anything
## else is drift.
extends RefCounted
class_name UITheme

const UIStyles = preload("res://ui/components/ui_styles.gd")

const BUTTON_VARIATIONS := ["PrimaryButton", "GoldButton", "DangerButton", "GhostButton", "TabButton"]
const LABEL_VARIATIONS := ["CaptionLabel", "TitleLabel", "DisplayLabel", "MutedLabel"]
const PANEL_VARIATIONS := ["CardPanel"]

## Build the theme from a token record. A malformed record still yields a
## usable theme (the schema defaults), because a UI that refuses to render is
## worse than one that renders at the authored defaults.
static func build(data: UIThemeData = null) -> Theme:
	if data == null:
		data = UIThemeData.new()
	var problems := data.validate()
	if not problems.is_empty():
		push_warning("UITheme: token record refused (%s); using schema defaults" % ", ".join(problems))
		data = UIThemeData.new()

	var colors := UIStyles.COLORS
	var theme := Theme.new()
	theme.default_font_size = data.font_body
	_install_fonts(theme, data)

	var surface: Color = colors.background
	var border: Color = colors.border
	var text: Color = colors.text_primary
	var muted: Color = colors.text_secondary
	var radius := data.radius("md")

	# Desktop density: horizontal breathing room from the lg/md ladder, but
	# only the sm rung vertically. Twelve pixels on every side made a 16 px
	# label a 44 px slab in every panel; 12 horizontal / 8 vertical reads as
	# a 36-38 px control while keeping the text comfortably inset.
	var normal := _flat(surface.lightened(0.06), border.lightened(0.06), 1, radius)
	_pad_button(normal, data)
	_lift(normal, 0.32, 4, 2)
	var hover := _flat(surface.lightened(0.13), colors.border_highlight, 1, radius)
	_pad_button(hover, data)
	_lift(hover, 0.42, 7, 3)
	var pressed := _flat(surface.darkened(0.16), border, 1, radius)
	_pad_button(pressed, data)
	var disabled := _flat(surface.darkened(0.05), border.darkened(0.3), 1, radius)
	_pad_button(disabled, data)
	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_stylebox("focus", "Button", UIStyles.create_focus_style(radius))
	theme.set_font_size("font_size", "Button", data.font_size("label"))
	theme.set_color("font_color", "Button", text)
	theme.set_color("font_hover_color", "Button", colors.accent_gold)
	theme.set_color("font_pressed_color", "Button", text)
	theme.set_color("font_disabled_color", "Button", colors.text_disabled)
	theme.set_constant("h_separation", "Button", data.space("sm"))

	# Primary: forward and confirm. Grass-green fill with near-black text for
	# contrast. A DISABLED button is one look for every variation -- the neutral
	# surface, not a darker version of the accent. Round 59's frame showed the
	# disabled "Enter World" CTA still painting green (bg.darkened(0.35)), so the
	# primary read as ENABLED while `observe` said disabled:true. Passing the same
	# neutral box the default Button uses makes "disabled" a state, not a shade.
	_install_button_variation(theme, "PrimaryButton", colors.accent_green,
		colors.accent_green.lightened(0.1), colors.accent_green.darkened(0.16),
		Color(0.05, 0.12, 0.09), data, disabled, colors.text_disabled)
	# Gold: the alternate forward door beside the green primary -- Create
	# Account, Create New, Sell, Withdraw, Turn In. Antique gold, not the bright
	# warning yellow, with dark ink so the label stays clean at every size.
	var gold_plate: Color = colors.accent_gold.darkened(0.18)
	_install_button_variation(theme, "GoldButton", gold_plate,
		gold_plate.lightened(0.12), gold_plate.darkened(0.2),
		Color(0.1, 0.07, 0.02), data, disabled, colors.text_disabled)
	# Danger: destructive actions only. A deep red plate with light text reads as
	# a serious verb; the old full-brightness red filled half the lobby row.
	_install_button_variation(theme, "DangerButton", colors.error.darkened(0.42),
		colors.error.darkened(0.28), colors.error.darkened(0.58),
		colors.text_primary, data, disabled, colors.text_disabled)
	# Ghost: secondary actions that must not compete with the CTA.
	theme.set_type_variation("GhostButton", "Button")
	var ghost := _flat(Color(0, 0, 0, 0), border, 1, radius)
	_pad_button(ghost, data)
	var ghost_hover := _flat(surface.lightened(0.12), colors.border_highlight, 1, radius)
	_pad_button(ghost_hover, data)
	var ghost_pressed := _flat(surface.darkened(0.12), border, 1, radius)
	_pad_button(ghost_pressed, data)
	theme.set_stylebox("normal", "GhostButton", ghost)
	theme.set_stylebox("hover", "GhostButton", ghost_hover)
	theme.set_stylebox("pressed", "GhostButton", ghost_pressed)
	theme.set_stylebox("disabled", "GhostButton", disabled)
	theme.set_stylebox("focus", "GhostButton", UIStyles.create_focus_style(radius))
	theme.set_font_size("font_size", "GhostButton", data.font_size("label"))
	theme.set_color("font_color", "GhostButton", muted)
	theme.set_color("font_hover_color", "GhostButton", text)
	theme.set_color("font_pressed_color", "GhostButton", text)
	theme.set_color("font_disabled_color", "GhostButton", colors.text_disabled)

	# Tab: a bar of text stops, the selected one carries the accent.
	theme.set_type_variation("TabButton", "Button")
	var tab_off := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius)
	_pad_button(tab_off, data)
	var tab_on := _flat(surface.lightened(0.08), colors.accent_gold, 1, radius)
	tab_on.border_width_bottom = 2
	_pad_button(tab_on, data)
	# Hover uses the shared `hover` box above, so it carries the same padding;
	# a hovered tab no longer jumps a few pixels sideways.
	theme.set_stylebox("normal", "TabButton", tab_off)
	theme.set_stylebox("hover", "TabButton", hover)
	theme.set_stylebox("pressed", "TabButton", tab_on)
	# A disabled tab is a muted STOP, not a bordered box: the neutral disabled
	# plate made a locked tab (Bank's Guild tab) look like a second selected
	# stop beside the transparent off tabs.
	var tab_disabled := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius)
	_pad_button(tab_disabled, data)
	theme.set_stylebox("disabled", "TabButton", tab_disabled)
	theme.set_stylebox("focus", "TabButton", UIStyles.create_focus_style(radius))
	theme.set_font_size("font_size", "TabButton", data.font_size("body"))
	theme.set_color("font_color", "TabButton", muted)
	theme.set_color("font_hover_color", "TabButton", text)
	theme.set_color("font_pressed_color", "TabButton", colors.accent_gold)
	theme.set_color("font_disabled_color", "TabButton", colors.text_disabled)

	# --- Panels ------------------------------------------------------------
	theme.set_type_variation("CardPanel", "PanelContainer")
	var card := _flat(surface.lightened(0.015), border.lightened(0.05), 1, data.radius("lg"))
	card.set_content_margin_all(data.space("lg"))
	_lift(card, 0.55, 18, 8)
	theme.set_stylebox("panel", "PanelContainer", card)
	theme.set_stylebox("panel", "CardPanel", card)
	theme.set_stylebox("panel", "Panel", card)
	theme.set_stylebox("panel", "PopupPanel", card)
	var tooltip := _flat(UIStyles.COLORS.surface_raised, border, 1, data.radius("sm"))
	tooltip.set_content_margin_all(data.space("sm"))
	_lift(tooltip, 0.4, 8, 4)
	theme.set_stylebox("panel", "TooltipPanel", tooltip)
	theme.set_font_size("font_size", "TooltipLabel", data.font_size("small"))
	theme.set_color("font_color", "TooltipLabel", text)

	# --- Separators ---------------------------------------------------------
	# A card's rule was Godot's default hairline, which is a different grey on
	# every surface. One line from the palette keeps cards and forms aligned.
	var rule := StyleBoxLine.new()
	rule.color = border.darkened(0.12)
	rule.thickness = 1
	theme.set_stylebox("separator", "HSeparator", rule)
	theme.set_stylebox("separator", "VSeparator", rule)

	# --- Lists --------------------------------------------------------------
	# A character list is a surface, not a stock grey box. The lobby's ItemList
	# was the last control that still fell back to Godot's default theme: a
	# flat grey selection bar beside themed panels. One list surface, one
	# selected row, both read from the same tokens as every other box.
	var list_bg := _flat(surface.darkened(0.12), border, 1, radius)
	list_bg.set_content_margin_all(data.space("sm"))
	var list_selected := _flat(surface.lightened(0.08), colors.accent_gold, 1, radius)
	list_selected.set_content_margin_all(data.space("sm"))
	theme.set_stylebox("panel", "ItemList", list_bg)
	theme.set_stylebox("selected", "ItemList", list_selected)
	theme.set_stylebox("selected_focus", "ItemList", list_selected)
	theme.set_stylebox("cursor", "ItemList", list_selected)
	theme.set_stylebox("cursor_unfocused", "ItemList", list_selected)
	theme.set_color("font_color", "ItemList", text)
	theme.set_color("font_selected_color", "ItemList", colors.accent_gold)
	theme.set_font_size("font_size", "ItemList", data.font_size("label"))
	theme.set_constant("v_separation", "ItemList", data.space("md"))

	# --- Text --------------------------------------------------------------
	theme.set_font_size("font_size", "Label", data.font_size("body"))
	theme.set_color("font_color", "Label", text)
	_install_label_variation(theme, "CaptionLabel", data.font_size("caption"), muted)
	# A panel heading is the accent, the same colour the standard header has
	# always painted; `DisplayLabel` is the larger hero rung of the same accent.
	_install_label_variation(theme, "TitleLabel", data.font_size("title"), colors.accent_gold)
	_install_label_variation(theme, "DisplayLabel", data.font_size("display"), colors.accent_gold)
	_install_label_variation(theme, "MutedLabel", data.font_size("body"), muted)
	theme.set_font_size("normal_font_size", "RichTextLabel", data.font_size("body"))
	theme.set_color("default_color", "RichTextLabel", text)

	# --- Bars --------------------------------------------------------------
	# A bar is a trough and a fill of the SAME shape, and the bar's height IS
	# its padding, so neither carries content margins. Fifteen bars live in the
	# HUD; four were styled and eleven inherited Godot's stock grey/blue bar,
	# which is the "half prototype" tell. The theme owns the shape; a site
	# passes only its fill colour (`UIStyles.apply_bar_styles`).
	var bar_radius := data.radius("sm")
	var trough := _flat(surface.darkened(0.2), border, 1, bar_radius)
	var bar_fill := _flat(colors.accent_green, Color(0, 0, 0, 0), 0, bar_radius)
	theme.set_stylebox("background", "ProgressBar", trough)
	theme.set_stylebox("fill", "ProgressBar", bar_fill)
	theme.set_font_size("font_size", "ProgressBar", data.font_size("caption"))
	theme.set_color("font_color", "ProgressBar", text)

	# --- Toggles -----------------------------------------------------------
	# A CheckButton needs THREE entries to read as a switch, not one: a trough
	# (the normal/hover/pressed styleboxes) AND the knob (the checked/unchecked
	# ICONS -- Godot draws the switch face from textures, so a stylebox alone
	# leaves the engine's stock dot). Settings > Accessibility is mostly this
	# control, which makes it the single most-seen control in the panel.
	_install_toggle(theme, data)

	# --- Sliders -----------------------------------------------------------
	# A slider's trough is a stylebox and its knob is an ICON; with neither
	# themed the control fell back to the engine's stock grey rod and dot,
	# which read as a disabled control on the Settings Max FPS row and the
	# minimap zoom. One dark trough, a gold filled track and a gold knob.
	_install_slider(theme, data)

	# --- Scrollbars ---------------------------------------------------------
	# ScrollContainer and ScrollBar had NO theme entries: every list that
	# overflows (the Settings form, the vault grid, the expanded menu) drew
	# Godot's stock pale pill beside our dark panels (live 1280x720 frames,
	# 2026-12-17). One thin dark trough and a palette grabber on both bars.
	_install_scrollbars(theme, data)

	# --- Numeric fields ------------------------------------------------------
	# A SpinBox's arrows were the engine's stock pale glyphs on the dark field
	# (the Market sell row, live 1280x720). The arrows tint from the palette and
	# each half gets its own box in the field's family.
	_install_spinbox(theme, data)

	# --- Popup menus ---------------------------------------------------------
	# A PopupMenu (the buff bar's category menu) drew the stock grey plate and
	# white text beside our dark cards. One palette panel and one hover row.
	_install_popup_menu(theme, data)

	# --- Input -------------------------------------------------------------
	var field := _flat(surface.darkened(0.24), border.darkened(0.08), 1, radius)
	field.set_content_margin_all(data.space("sm"))
	var field_focus := _flat(surface.darkened(0.22), colors.accent_gold, 1, radius)
	field_focus.set_content_margin_all(data.space("sm"))
	_lift(field_focus, 0.3, 5, 0)
	var field_read_only := _flat(surface.darkened(0.1), border.darkened(0.3), 1, radius)
	field_read_only.set_content_margin_all(data.space("sm"))
	theme.set_stylebox("normal", "LineEdit", field)
	theme.set_stylebox("focus", "LineEdit", field_focus)
	theme.set_stylebox("read_only", "LineEdit", field_read_only)
	theme.set_font_size("font_size", "LineEdit", data.font_size("body"))
	theme.set_color("font_color", "LineEdit", text)
	theme.set_color("font_placeholder_color", "LineEdit", colors.text_disabled)
	theme.set_color("caret_color", "LineEdit", colors.accent_gold)
	theme.set_color("selection_color", "LineEdit", colors.accent_green_deep)
	theme.set_stylebox("normal", "TextEdit", field)
	theme.set_stylebox("focus", "TextEdit", field_focus)
	theme.set_font_size("font_size", "TextEdit", data.font_size("body"))
	theme.set_color("font_color", "TextEdit", text)

	# --- Tabs --------------------------------------------------------------
	theme.set_stylebox("tab_unselected", "TabBar", tab_off)
	theme.set_stylebox("tab_hovered", "TabBar", hover)
	theme.set_stylebox("tab_selected", "TabBar", tab_on)
	theme.set_stylebox("tab_disabled", "TabBar", disabled)
	theme.set_font_size("font_size", "TabBar", data.font_size("small"))
	theme.set_color("font_unselected_color", "TabBar", muted)
	theme.set_color("font_hovered_color", "TabBar", text)
	theme.set_color("font_selected_color", "TabBar", colors.accent_gold)

	return theme

## Attach the theme to a Window so every Control below inherits it. One call
## per process, not per panel: the Window theme survives scene changes.
static func apply_root(root: Window, data: UIThemeData = null) -> Theme:
	if root == null:
		return null
	var theme := build(data if data != null else resolve_data())
	root.theme = theme
	return theme

## The authored record, resolved through the root so `--script` mode cannot
## abort compilation on a bare autoload identifier. A DataService that has not
## read `data/balance/` yet yields the schema defaults WITHOUT a warning: that
## is a boot ordering fact, not a broken record.
static func resolve_data() -> UIThemeData:
	var ml := Engine.get_main_loop()
	if ml != null and (ml is SceneTree):
		var ds = (ml as SceneTree).root.get_node_or_null("DataService")
		if ds != null and ds.has_method("get_ui_theme"):
			var balance = ds.get("_balance")
			if balance is Dictionary and not (balance as Dictionary).is_empty():
				var record = ds.get_ui_theme()
				if record is UIThemeData:
					return record
	return UIThemeData.new()

static func _install_fonts(theme: Theme, data: UIThemeData) -> void:
	if not data.font_ui_path.is_empty() and ResourceLoader.exists(data.font_ui_path):
		var font = load(data.font_ui_path)
		if font is Font:
			theme.default_font = font

## A switch: the trough is a box, the knob is an ICON. The icon set covers
## on/off and their disabled rungs plus the mirrored pair Godot asks for when a
## CheckButton is laid out right-to-left; every size comes from the spacing
## record and every colour from the palette, so the theme owns no literal.
static func _install_toggle(theme: Theme, data: UIThemeData) -> void:
	var radius := data.radius("sm")
	var pad := data.space("sm")
	var trough := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius)
	trough.set_content_margin_all(pad)
	var trough_hover := _flat(UIStyles.COLORS.surface_raised,
		UIStyles.COLORS.border_highlight, 1, radius)
	trough_hover.set_content_margin_all(pad)
	# NO box on `pressed`: a CheckButton draws `pressed` while it is ON, so a
	# styled box wraps every switch that is on and none that is off -- the two
	# states get different chrome. The state belongs to the knob and the track.
	var trough_down := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius)
	trough_down.set_content_margin_all(pad)
	var trough_off := _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, radius)
	trough_off.set_content_margin_all(pad)
	theme.set_stylebox("normal", "CheckButton", trough)
	theme.set_stylebox("hover", "CheckButton", trough_hover)
	theme.set_stylebox("pressed", "CheckButton", trough_down)
	theme.set_stylebox("disabled", "CheckButton", trough_off)
	theme.set_stylebox("focus", "CheckButton", UIStyles.create_focus_style(radius))
	theme.set_font_size("font_size", "CheckButton", data.font_size("body"))
	theme.set_color("font_color", "CheckButton", UIStyles.COLORS.text_primary)
	theme.set_color("font_hover_color", "CheckButton", UIStyles.COLORS.text_primary)
	theme.set_color("font_pressed_color", "CheckButton", UIStyles.COLORS.text_primary)
	theme.set_color("font_disabled_color", "CheckButton", UIStyles.COLORS.text_disabled)
	theme.set_constant("h_separation", "CheckButton", data.space("sm"))
	theme.set_icon("checked", "CheckButton", UIStyles.make_toggle_icon(true))
	theme.set_icon("unchecked", "CheckButton", UIStyles.make_toggle_icon(false))
	theme.set_icon("checked_disabled", "CheckButton", UIStyles.make_toggle_icon(true, false))
	theme.set_icon("unchecked_disabled", "CheckButton", UIStyles.make_toggle_icon(false, false))
	theme.set_icon("checked_mirrored", "CheckButton", UIStyles.make_toggle_icon(true))
	theme.set_icon("unchecked_mirrored", "CheckButton", UIStyles.make_toggle_icon(false))

static func _install_slider(theme: Theme, data: UIThemeData) -> void:
	var radius := data.radius("sm")
	var trough := _flat(UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, radius)
	trough.set_content_margin(SIDE_TOP, 4.0)
	trough.set_content_margin(SIDE_BOTTOM, 4.0)
	var filled := _flat(UIStyles.COLORS.accent_gold.darkened(0.25), Color.TRANSPARENT, 0, radius)
	filled.set_content_margin(SIDE_TOP, 4.0)
	filled.set_content_margin(SIDE_BOTTOM, 4.0)
	var filled_hi := _flat(UIStyles.COLORS.accent_gold, Color.TRANSPARENT, 0, radius)
	filled_hi.set_content_margin(SIDE_TOP, 4.0)
	filled_hi.set_content_margin(SIDE_BOTTOM, 4.0)
	theme.set_stylebox("slider", "HSlider", trough)
	theme.set_stylebox("grabber_area", "HSlider", filled)
	theme.set_stylebox("grabber_area_highlight", "HSlider", filled_hi)
	theme.set_icon("grabber", "HSlider", UIStyles.make_slider_grabber("normal"))
	theme.set_icon("grabber_highlight", "HSlider", UIStyles.make_slider_grabber("highlight"))
	theme.set_icon("grabber_disabled", "HSlider", UIStyles.make_slider_grabber("disabled"))

## A scrollbar is a trough plus a grabber. The trough's content margins ARE
## the bar's thickness (xs each side = 8 px), so the thumb stays slim beside
## a panel; the thumb is the palette slate, lighter on hover and gold while
## pressed -- the one accent a grabbed control carries everywhere else.
static func _install_scrollbars(theme: Theme, data: UIThemeData) -> void:
	var radius := data.radius("sm")
	var thin := float(data.space("xs"))
	var trough := _flat(UIStyles.COLORS.background.darkened(0.25), Color.TRANSPARENT, 0, radius)
	trough.content_margin_left = thin
	trough.content_margin_right = thin
	trough.content_margin_top = thin
	trough.content_margin_bottom = thin
	var grabber := _flat(UIStyles.COLORS.border.darkened(0.05), Color.TRANSPARENT, 0, radius)
	var grabber_hi := _flat(UIStyles.COLORS.border.lightened(0.12), Color.TRANSPARENT, 0, radius)
	var grabber_down := _flat(UIStyles.COLORS.accent_gold, Color.TRANSPARENT, 0, radius)
	for type_name in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", type_name, trough)
		theme.set_stylebox("scroll_focus", type_name, trough)
		theme.set_stylebox("grabber", type_name, grabber)
		theme.set_stylebox("grabber_highlight", type_name, grabber_hi)
		theme.set_stylebox("grabber_pressed", type_name, grabber_down)

## A SpinBox is a field plus two arrow buttons. The engine tints its arrows
## from these colours and draws each half with these boxes, so the stock pale
## glyphs are replaced by the palette's secondary ink, gold while pressed.
static func _install_spinbox(theme: Theme, data: UIThemeData) -> void:
	var colors := UIStyles.COLORS
	var surface: Color = colors.background
	var radius := data.radius("sm")
	var idle := _flat(surface.darkened(0.24), colors.border.darkened(0.08), 1, radius)
	var hover := _flat(surface.lightened(0.12), colors.border_highlight, 1, radius)
	var down := _flat(surface.darkened(0.16), colors.border, 1, radius)
	var off := _flat(surface.darkened(0.1), colors.border.darkened(0.3), 1, radius)
	for box in [idle, hover, down, off]:
		(box as StyleBoxFlat).set_content_margin_all(data.space("xs"))
	for half in ["up", "down"]:
		theme.set_stylebox("%s_background" % half, "SpinBox", idle)
		theme.set_stylebox("%s_background_hovered" % half, "SpinBox", hover)
		theme.set_stylebox("%s_background_pressed" % half, "SpinBox", down)
		theme.set_stylebox("%s_background_disabled" % half, "SpinBox", off)
		theme.set_color("%s_icon_modulate" % half, "SpinBox", colors.text_secondary)
		theme.set_color("%s_hover_icon_modulate" % half, "SpinBox", colors.text_primary)
		theme.set_color("%s_pressed_icon_modulate" % half, "SpinBox", colors.accent_gold)
		theme.set_color("%s_disabled_icon_modulate" % half, "SpinBox", colors.text_disabled)
	# No stock hairlines between the field and the buttons: each half carries
	# its own box, like every other control in the theme.
	theme.set_stylebox("field_and_buttons_separator", "SpinBox", StyleBoxEmpty.new())
	theme.set_stylebox("up_down_buttons_separator", "SpinBox", StyleBoxEmpty.new())
	theme.set_constant("buttons_width", "SpinBox", data.space("xl"))
	theme.set_constant("field_and_buttons_separation", "SpinBox", data.space("xs"))
	theme.set_constant("buttons_vertical_separation", "SpinBox", data.space("xs"))

## A PopupMenu (the buff bar's category menu): one palette panel with the
## card's lift, one hover row in the palette's highlight, gold section
## headings and the body rung for rows. The stock grey plate is gone.
static func _install_popup_menu(theme: Theme, data: UIThemeData) -> void:
	var colors := UIStyles.COLORS
	var surface: Color = colors.background
	var panel := _flat(surface.lightened(0.03), colors.border, 1, data.radius("lg"))
	panel.set_content_margin_all(data.space("xs"))
	_lift(panel, 0.5, 14, 6)
	var hover := _flat(surface.lightened(0.12), colors.border_highlight, 1, data.radius("sm"))
	hover.set_content_margin_all(data.space("xs"))
	var rule := StyleBoxLine.new()
	rule.color = colors.border.darkened(0.12)
	rule.thickness = 1
	theme.set_stylebox("panel", "PopupMenu", panel)
	theme.set_stylebox("hover", "PopupMenu", hover)
	theme.set_stylebox("separator", "PopupMenu", rule)
	theme.set_stylebox("labeled_separator_left", "PopupMenu", rule)
	theme.set_stylebox("labeled_separator_right", "PopupMenu", rule)
	theme.set_color("font_color", "PopupMenu", colors.text_primary)
	theme.set_color("font_hover_color", "PopupMenu", colors.accent_gold)
	theme.set_color("font_disabled_color", "PopupMenu", colors.text_disabled)
	theme.set_color("font_accelerator_color", "PopupMenu", colors.text_secondary)
	theme.set_color("font_separator_color", "PopupMenu", colors.accent_gold)
	theme.set_color("font_outline_color", "PopupMenu", Color.TRANSPARENT)
	theme.set_color("font_separator_outline_color", "PopupMenu", Color.TRANSPARENT)
	theme.set_font_size("font_size", "PopupMenu", data.font_size("body"))
	theme.set_font_size("font_separator_size", "PopupMenu", data.font_size("caption"))
	theme.set_constant("v_separation", "PopupMenu", data.space("xs"))
	theme.set_constant("h_separation", "PopupMenu", data.space("sm"))
	theme.set_constant("indent", "PopupMenu", data.space("md"))
	theme.set_constant("item_start_padding", "PopupMenu", data.space("sm"))
	theme.set_constant("item_end_padding", "PopupMenu", data.space("sm"))
	theme.set_constant("outline_size", "PopupMenu", 0)
	theme.set_constant("separator_outline_size", "PopupMenu", 0)

static func _install_button_variation(theme: Theme, type_name: String, bg: Color,
		hover_bg: Color, pressed_bg: Color, font_color: Color, data: UIThemeData,
		disabled_box: StyleBoxFlat, disabled_font: Color) -> void:
	theme.set_type_variation(type_name, "Button")
	var radius := data.radius("md")
	var box := _flat(bg, bg.lightened(0.22), 1, radius)
	_pad_button(box, data)
	_lift(box, 0.45, 7, 3)
	var hover := _flat(hover_bg, bg.lightened(0.38), 1, radius)
	_pad_button(hover, data)
	_lift(hover, 0.5, 10, 4)
	var down := _flat(pressed_bg, bg.darkened(0.25), 1, radius)
	_pad_button(down, data)
	_lift(down, 0.35, 2, 1)
	theme.set_stylebox("normal", type_name, box)
	theme.set_stylebox("hover", type_name, hover)
	theme.set_stylebox("pressed", type_name, down)
	theme.set_stylebox("disabled", type_name, disabled_box)
	theme.set_stylebox("focus", type_name, UIStyles.create_focus_style(radius))
	theme.set_font_size("font_size", type_name, data.font_size("label"))
	theme.set_color("font_color", type_name, font_color)
	theme.set_color("font_hover_color", type_name, font_color)
	theme.set_color("font_pressed_color", type_name, font_color)
	theme.set_color("font_disabled_color", type_name, disabled_font)

static func _install_label_variation(theme: Theme, type_name: String, size: int, color: Color) -> void:
	theme.set_type_variation(type_name, "Label")
	theme.set_font_size("font_size", type_name, size)
	theme.set_color("font_color", type_name, color)

## One button padding law for every kind and every state: horizontal from the
## md rung, vertical from the sm rung. Keeping it here means hover/pressed /
## disabled can never disagree with normal and make a label twitch on press.
static func _pad_button(box: StyleBoxFlat, data: UIThemeData) -> void:
	if box == null:
		return
	var px := float(data.space("md"))
	var py := float(data.space("sm"))
	box.set_content_margin(SIDE_LEFT, px)
	box.set_content_margin(SIDE_RIGHT, px)
	box.set_content_margin(SIDE_TOP, py)
	box.set_content_margin(SIDE_BOTTOM, py)

static func _flat(bg: Color, border: Color, border_width: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.anti_aliasing = true
	box.corner_detail = 8
	return box

## The soft drop shadow the palette owns. A button or card that floats over
## the world gets one lift value from here, never a private black literal.
static func _lift(box: StyleBoxFlat, alpha: float, size: int, offset_y: int) -> void:
	if box == null:
		return
	var ink: Color = UIStyles.COLORS.shadow
	ink.a = alpha
	box.shadow_color = ink
	box.shadow_size = size
	box.shadow_offset = Vector2(0.0, float(offset_y))
