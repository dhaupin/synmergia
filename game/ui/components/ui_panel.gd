## UIPanel - Base class for Synmergia UI panels with common functionality
extends Control
class_name UIPanel

const UIStyles = preload("res://ui/components/ui_styles.gd")

## The close (X) chip's authored floor in canvas units. A finger needs 44
## PHYSICAL px, so the drawn size is `max(CLOSE_MIN, UIStyles.tap_floor())` --
## a canvas literal alone is 22 px on an 800x450 glass (round 108 frames).
const CLOSE_MIN: float = 36.0

## Panel state
var _is_open: bool = false
var _player_id: String = ""
var _panel_title: String = ""

## Accessibility state
var _high_contrast: bool = false
var _text_scale: float = 1.0
var _reduce_motion: bool = false

## Signals
signal panel_opened()
signal panel_closed()

## Service-interior backdrop (res://ui/textures/interiors/interior_*.webp).
## Painted behind the panel's content box via card_art.gd (cover-fit + the
## palette veil), so it adds no layout height and hides nothing. An empty
## path keeps the plain panel surface.
const CardArtScript = preload("res://ui/components/card_art.gd")
## How much of a pane's interior painting the header band hides. The veil is a
## two-stop gradient (top -> foot), so this value is the alpha where the TITLE,
## the tab row and the gold line sit. At 0.6 the painting showed through at 40%
## under the header and the "Sell" tab stop read grey-on-pale (1280x720 frame,
## the shop board): a secondary label needs a flat field, not a picture. 0.82
## leaves the room visible in the middle of the pane, where no text sits.
const INTERIOR_TOP_VEIL := 0.82
const INTERIOR_FOOT_VEIL := 0.94
const INTERIOR_FOCUS := Vector2(0.5, 0.4)
var _interior_art_path: String = ""
var _interior_art_rect: Control = null

## Give this panel its service-interior render (one call from a service
## panel's _ready or _setup_panel). Safe to call before the Panel exists
## (lazy shells): open() and the deferred header pass retry the attach.
func set_interior_art(art_path: String) -> void:
	_interior_art_path = art_path
	_apply_interior_art()

## Attach the backdrop as the Panel's first child when it is not there yet.
func _apply_interior_art() -> void:
	if _interior_art_path == "":
		return
	var panel := get_panel()
	if panel == null:
		return
	if _interior_art_rect != null and is_instance_valid(_interior_art_rect) \
			and _interior_art_rect.get_parent() == panel:
		return
	if not ResourceLoader.exists(_interior_art_path):
		return
	var tex := load(_interior_art_path) as Texture2D
	if tex == null:
		return
	var art: Control = CardArtScript.new()
	art.name = "InteriorArt"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set("top_veil", INTERIOR_TOP_VEIL)
	art.set("foot_veil", INTERIOR_FOOT_VEIL)
	art.set("focus", INTERIOR_FOCUS)
	panel.add_child(art)
	panel.move_child(art, 0)
	art.call("set_art", tex)
	_interior_art_rect = art

## ============================================================================
## LIFECYCLE
## ============================================================================

func _ready() -> void:
	visible = false
	_inherit_window_theme()
	_load_accessibility_settings()
	_setup_overlay()
	_setup_panel()
	# Safety net: UIPanel._setup_panel() is a no-op stub and subclasses
	# must create the named "Panel" themselves. Nine subclasses never did
	# (action_bar, bank_ui, quest_ui, title_ui, faction_ui, achievement_ui,
	# quick_access_bar, character_panel, loading_ui): every one of their
	# _setup_ui bodies starts with `get_panel()` + `if not panel: return`,
	# so the whole panel rendered as an invisible/empty overlay. If a
	# subclass did not build its own Panel, build the base one for it so
	# at minimum the standard content path works.
	if get_panel() == null:
		_setup_base_panel()
	# A panel's own header row, when it has one, is built BEFORE the standard
	# pass so the standard pass finds it and only fills gaps. This override had
	# no caller at all until 2026-12-01, so eleven panels' authored titles and
	# close buttons never rendered.
	_setup_header()
	_setup_standard_header()
	_setup_content()
	# Second pass, DEFERRED: subclasses that build their Main after
	# super._ready() (settings_panel builds Main inside _setup_ui, called
	# from its own _ready) had no Main yet during the first pass, so
	# their header/close X never attached. Deferred runs after the whole
	# _ready chain (subclass included) and is idempotent -- panels with a
	# hand-rolled header are untouched.
	call_deferred("_setup_standard_header")
	_apply_accessibility()
	_apply_visual_settings()
	# Keep-in-view guard (see _clamp_panel_to_viewport): run after the
	# whole _ready chain so the panel's final minimum size is what gets
	# clamped. call_deferred also re-clamps panels whose Main is built
	# later in the subclass chain.
	call_deferred("_clamp_panel_to_viewport")
	_hook_window_resize()

## THE ONE THEME DOES NOT CROSS A CANVASLAYER.
##
## Measured (round 106): a Button under the root window resolves the project
## theme's box (bg 0.145, border 0.42, 1 px); the SAME Button under a
## CanvasLayer resolves Godot's STOCK box (bg 0.1 at alpha 0.6, border 0.8 at
## 0 px). `HudLayer` and `main_menu` apply `UITheme.apply_root()` to the WINDOW,
## and every panel is mounted on `MenuManager`'s CanvasLayer -- so every pane
## drew its unstyled controls in the stock theme. The 800x450 frame showed the
## market's Search field as a bare underline and its sell controls as loose
## text, and housing's locked Buy as engine-default grey.
##
## ONE line, and no pane-local copy: a pane takes the window's theme OBJECT
## (==, not a duplicate), so a later theme change reaches every pane. Called at
## boot and again on open, because an opener can run before the HUD has applied
## the theme to the window.
func _inherit_window_theme() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var root_theme: Theme = tree.root.theme
	if root_theme != null and theme != root_theme:
		theme = root_theme

## Play-day feedback #2 + #6: EVERY panel gets a title row with a close
## (X) button, and the content box expands to fill the panel (the old
## base Main collapsed to minimum height -- the Character panel's tabs
## rendered over an empty body). Subclasses that build their own header
## (inventory_ui, guild_ui, ...) keep theirs; _setup_standard_header
## only fills the gap, and _ensure_close_button guarantees the X even
## on hand-rolled headers.
func _setup_standard_header() -> void:
	# Loading screens never get a header/close X (there is nothing to
	# close -- the world is loading). Duck-typed: no preload cycle.
	if self.has_method("show_loading"):
		return
	var panel := get_panel()
	if panel == null:
		return
	var main := panel.get_node_or_null("Main") as VBoxContainer
	if main == null:
		return
	# The content box must claim the panel's height. ScrollContainers
	# inside (tab pages, lists) need an expand-fill parent to show at
	# all; without this they render 0 px tall ("empty tabs").
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header := main.get_node_or_null("Header") as HBoxContainer
	if header == null:
		header = HBoxContainer.new()
		header.name = "Header"
		main.add_child(header)
		main.move_child(header, 0)
	# Title (set_title writes into it later; a default reads the panel
	# name until then). A hand-rolled header may already carry an
	# unnamed title Label (inventory_ui's first child is its title) --
	# adding our own would duplicate the row, so only add when the row
	# has no Label at all.
	if header.get_node_or_null("Title") == null and not _header_row_has_label(header):
		var title := Label.new()
		title.name = "Title"
		title.text = _display_title()
		UIStyles.apply_panel_title(title)
		header.add_child(title)
	if header.get_node_or_null("Spacer") == null:
		var spacer := Control.new()
		spacer.name = "Spacer"
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(spacer)
	_ensure_close_button(header)

## The one panel header row: the title in the `TitleLabel` variation, a spacer,
## and the close (X). A panel that wants its own header calls this instead of
## copying the row -- the copy is how eleven panels ended up with a plain
## `Button.new()` for the X (no accessible name, no focus style).
func create_header_row(title_text: String) -> HBoxContainer:
	set_panel_title(title_text)
	var header := HBoxContainer.new()
	header.name = "Header"
	var title := Label.new()
	title.name = "Title"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	header.add_child(title)
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn := create_close_button()
	close_btn.name = "CloseButton"
	header.add_child(close_btn)
	return header

## The optional mark before the title: a panel that opens over a THING (a
## container, a vendor, a mount) says WHICH thing. It rides the same header row
## every panel already has -- a leading TextureRect named "Icon", created on
## first use -- so a panel that never sets one is unchanged, and the mark and
## the title can never drift into two different rows.
##
## The size is a font rung, not a pixel literal: the mark scales with the type
## scale (and with the player's text-scale setting) exactly like the title it
## sits beside.
func set_header_icon(tex: Texture2D) -> void:
	if tex == null:
		return
	var header := get_node_or_null("Panel/Main/Header") as HBoxContainer
	if header == null:
		_setup_standard_header()
		header = get_node_or_null("Panel/Main/Header") as HBoxContainer
		if header == null:
			return
	var mark := header.get_node_or_null("Icon") as TextureRect
	if mark == null:
		mark = TextureRect.new()
		mark.name = "Icon"
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var side := float(UIStyles.font_rung("title"))
		mark.custom_minimum_size = Vector2(side, side)
		header.add_child(mark)
		header.move_child(mark, 0)
	mark.texture = tex

## Guarantee a close (X) on the given header row (or the panel's
## standard header). Idempotent: panels that already built one keep it.
func _ensure_close_button(header: HBoxContainer = null) -> void:
	var row := header
	if row == null:
		var panel := get_panel()
		if panel == null:
			return
		row = panel.get_node_or_null("Main/Header") as HBoxContainer
	if row == null or row.get_node_or_null("CloseButton") != null:
		return
	var close_btn := create_close_button()
	close_btn.name = "CloseButton"
	row.add_child(close_btn)

## True when the header row already carries any Label (a hand-rolled
## header's title). The standard header must not stack a second title
## next to it.
func _header_row_has_label(row: HBoxContainer) -> bool:
	for child in row.get_children():
		if child is Label:
			return true
	return false

## Load accessibility settings from PlayerConfig
##
## ONE KEY PER CONCEPT: this read `ui_scale` -- the WHOLE-INTERFACE canvas
## scale the Graphics tab's "Interface Scale" slider writes and GraphicsService
## applies -- while UIStyles.get_text_scale() and MenuManager's accessibility
## broadcast read `ui_text_scale`, the Accessibility tab's text multiplier.
## _text_scale is fed to UIStyles.apply_text_scaling, so it is TEXT: a panel
## booted at one size and was re-stamped at another the moment any broadcast
## fired, from two settings that both called themselves the text size. Read the
## text key, and clamp it to the same 0.8..1.5 band UIStyles applies so the
## boot value and the broadcast agree exactly.
func _load_accessibility_settings() -> void:
	var pc = get_node_or_null("/root/PlayerConfig")
	if pc:
		_high_contrast = pc.get_account_setting("high_contrast", false)
		_text_scale = clampf(float(pc.get_account_setting("ui_text_scale", 1.0)), 0.8, 1.5)
		_reduce_motion = pc.get_account_setting("reduce_motion", false)

## Override these in subclasses
func _setup_panel() -> void:
	pass

func _setup_header() -> void:
	pass

func _setup_content() -> void:
	pass

## ============================================================================
## ACCESSIBILITY
## ============================================================================

## Set the panel title for screen reader announcements
## The friendly header fallback: raw node names ("SkillAcademyUI",
## "inventory_ui") must never reach the player as a panel header.
## The sweep law: set_panel_title still wins, but the UNTITLED panel
## shows a cleaned title instead of an identifier. Splits node-name
## suffixes (Ui/UI/Panel/Dialog/Dock), underscores, and camelCase.
func _split_camel_words(word: String) -> String:
	var parts: PackedStringArray = []
	var cur := ""
	for i in range(word.length()):
		var ch: String = word[i]
		var upper: bool = ch != ch.to_lower()
		if upper and cur != "" and word[i - 1] == String(word[i - 1]).to_lower():
			parts.append(cur)
			cur = ch
		else:
			cur += ch
	if cur != "":
		parts.append(cur)
	return " ".join(parts)

func _display_title() -> String:
	if not _panel_title.is_empty():
		return _panel_title
	var raw: String = String(name)
	# An engine AUTO-NAME ("@Control@63", what a node that was never
	# given a name carries) is not a title. It used to become the
	# tooltip and, once panels spoke, the SPOKEN NAME -- an identifier
	# read aloud. No title is better than that one; set_title() fills
	# it in.
	if raw.is_empty() or raw.begins_with("@"):
		return ""
	for suffix in ["Ui", "UI", "ui", "Panel", "Dialog", "DOCK", "Dock"]:
		if raw.ends_with(suffix) and raw.length() > suffix.length():
			raw = raw.substr(0, raw.length() - suffix.length())
			break
	raw = raw.replace("_", " ")
	var parts: PackedStringArray = []
	for w in raw.split(" ", false):
		parts.append(_split_camel_words(w))
	var text: String = " ".join(parts)
	# Snake-case node names keep their lowercase first word ("inventory"
	# -> "inventory Inventory"): anchor the title with a capital.
	if not text.is_empty():
		var head: String = text[0].to_upper()
		text = head + text.substr(1)
	return text if not text.is_empty() else String(name)

func set_panel_title(title: String) -> void:
	_panel_title = title
	_apply_accessibility()

## Get accessibility properties for screen readers
func get_accessibility_info() -> Dictionary:
	return {
		"role": "dialog",			"label": _display_title(),
		"description": "Use Tab to navigate, Enter to activate, Escape to close"
	}

## Apply accessibility properties to the panel
func _apply_accessibility() -> void:
	# Enable focus for keyboard navigation
	focus_mode = Control.FOCUS_ALL
	# The panel SPEAKS ITS NAME. get_accessibility_info() has been the a11y
	# contract since the first panel and had no reader, so a focused panel
	# announced its NODE name ("ContainerUI", "InventoryUI") -- the spoken twin
	# of a letter chip. The getter stays the one source; this applies it, and
	# set_panel_title()/set_title() call back here so a late title renames the
	# panel as well as the label.
	var info := get_accessibility_info()
	var panel := get_node_or_null("Panel")
	if panel is PanelContainer:
		panel.tooltip_text = str(info.get("label", ""))
		panel.focus_mode = Control.FOCUS_ALL
		UIStyles.apply_accessibility(panel, str(info.get("label", "")), str(info.get("description", "")))

## Apply visual settings (high contrast, text scale)
func _apply_visual_settings() -> void:
	if not has_node("Panel"):
		return
	var panel := get_node("Panel")
	if panel is PanelContainer:
		_apply_high_contrast_to_panel(panel)
		_apply_text_scaling_to_panel(panel)

## Apply high contrast theme to panel
func _apply_high_contrast_to_panel(panel: PanelContainer) -> void:
	if _high_contrast:
		panel.add_theme_stylebox_override("panel", UIStyles.create_high_contrast_panel_style())
		panel.set_meta("hc_style", true)

		# Apply to all child buttons and interactive elements
		_apply_high_contrast_recursive(panel)
	elif panel.has_meta("hc_style"):
		# Only OUR override is ours to remove: the reset used to paint the
		# generic style over a panel's hand-picked border.
		panel.remove_theme_stylebox_override("panel")
		panel.remove_meta("hc_style")

## Recursively apply high contrast to interactive children
func _apply_high_contrast_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is Button:
			var focus_style := UIStyles.create_focus_style(8, true)
			child.add_theme_stylebox_override("focus", focus_style)
			child.add_theme_color_override("font_color", UIStyles.HIGH_CONTRAST_COLORS.text_primary)
			child.add_theme_color_override("font_focus_color", UIStyles.HIGH_CONTRAST_COLORS.accent_gold)
		elif child is HSlider or child is VSlider:
			var focus_style := UIStyles.create_focus_style(4, true)
			child.add_theme_stylebox_override("focus", focus_style)
		elif child is OptionButton:
			var focus_style := UIStyles.create_focus_style(4, true)
			child.add_theme_stylebox_override("focus", focus_style)
			child.add_theme_color_override("font_color", UIStyles.HIGH_CONTRAST_COLORS.text_primary)
		elif child is CheckButton:
			var focus_style := UIStyles.create_focus_style(4, true)
			child.add_theme_stylebox_override("focus", focus_style)
		elif child is LineEdit:
			var focus_style := UIStyles.create_focus_style(4, true)
			child.add_theme_stylebox_override("focus", focus_style)
			child.add_theme_color_override("font_color", UIStyles.HIGH_CONTRAST_COLORS.text_primary)
		elif child is ProgressBar:
			child.add_theme_color_override("fill", UIStyles.HIGH_CONTRAST_COLORS.success)
			child.add_theme_color_override("background", UIStyles.HIGH_CONTRAST_COLORS.background_dark)
		elif child is PanelContainer:
			_apply_high_contrast_recursive(child)
		elif child is Container:
			_apply_high_contrast_recursive(child)

## Apply text scaling to panel and children
func _apply_text_scaling_to_panel(panel: PanelContainer) -> void:
	if _text_scale != 1.0:
		UIStyles.apply_text_scaling(panel, _text_scale)

## Update accessibility settings from external source (e.g., SettingsPanel)
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	_high_contrast = high_contrast
	_text_scale = text_scale
	_reduce_motion = reduce_motion
	_apply_visual_settings()

## ============================================================================
## ACCESSIBILITY HELPERS
## ============================================================================

## Create an accessible button with proper focus and tooltips
func create_accessible_button(text: String, tooltip: String = "") -> Button:
	var btn := UIStyles.create_accessible_button(text, text, tooltip, _high_contrast)
	return btn

## Create a canonical close button (X) for panel headers
## The X is a glyph, so it is never the name: a screen reader would hear
## "X". The label carries the panel it closes ("Close Inventory"), which is
## also what tells two stacked panels' close buttons apart.
func _close_label() -> String:
	var subject := _display_title().strip_edges()
	return "Close" if subject == "" else "Close %s" % subject

func create_close_button() -> Button:
	var btn := Button.new()
	btn.text = "X"
	# THE TAP FLOOR (round 108): a 36-unit X drew 22 px on an 800x450 glass, and
	# three fresh frames (Settings, Inventory, Guild) each read it. The X is the
	# way out of every pane, so it takes the floor a row takes, measured on the
	# glass by the one law -- never a canvas literal.
	var side: float = maxf(CLOSE_MIN, UIStyles.tap_floor())
	btn.custom_minimum_size = Vector2(side, side)
	btn.set_meta("tap_floor_chip", true)
	btn.focus_mode = Control.FOCUS_ALL
	btn.tooltip_text = "Close (ESC)"
	UIStyles.apply_accessibility(btn, _close_label(), "Closes this panel. Escape does the same.")
	# Apply focus style
	btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style(8, _high_contrast))

	btn.pressed.connect(close)
	return btn

## Create accessible slider
func create_accessible_slider(min_val: float, max_val: float, default_val: float, step: float = 0.01, accessible_name: String = "", accessible_description: String = "") -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_val
	slider.max_value = max_val
	slider.value = default_val
	slider.step = step
	slider.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(slider, accessible_name, accessible_description)
	slider.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return slider

## Create accessible dropdown (OptionButton)
func create_accessible_dropdown(options: Array, default_idx: int, accessible_name: String = "", accessible_description: String = "") -> OptionButton:
	var dropdown := OptionButton.new()
	for opt in options:
		dropdown.add_item(opt)
	dropdown.selected = default_idx
	dropdown.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(dropdown, accessible_name, accessible_description)
	dropdown.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return dropdown

## Create accessible checkbox (CheckButton)
func create_accessible_checkbox(default_val: bool, accessible_name: String = "", accessible_description: String = "") -> CheckButton:
	var checkbox := CheckButton.new()
	checkbox.button_pressed = default_val
	checkbox.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(checkbox, accessible_name, accessible_description)
	checkbox.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return checkbox

## Create accessible text input (LineEdit)
func create_accessible_line_edit(placeholder: String = "", accessible_name: String = "", accessible_description: String = "") -> LineEdit:
	var line_edit := LineEdit.new()
	line_edit.placeholder_text = placeholder
	line_edit.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(line_edit, accessible_name, accessible_description)
	line_edit.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return line_edit

## Announce a change for screen readers (logs for now, extensible)
func announce_for_screen_reader(message: String) -> void:
	# Emit signal that can be connected to a screen reader service
	# For now, log to console for debug
	# print removed: print("[A11Y] " + message)
	pass

## Get animation duration respecting reduce motion
func get_animation_duration(default_duration: float) -> float:
	return UIStyles.get_animation_duration(default_duration)

## Create tween with reduce motion support
func create_accessible_tween(duration: float = 0.3) -> Tween:
	return UIStyles.create_accessible_tween(self, duration)

## ============================================================================
## DISTANCE-BASED CLOSE (for interactable panels like dialogs, shops)
## ============================================================================

## The close law: ONE generous radius shared by every NPC-attached panel
## (shop, blacksmith, skill academy, dialogs). Tap-targets are reachable
## well beyond melee range, so a tight default closed panels the frame
## after opening ("Moved too far" toast) whenever the player traded
## from just outside 5m. 12m still closes on real walk-aways. Per-panel
## override stays available through set_max_interact_distance.
const DEFAULT_MAX_INTERACT_DISTANCE: float = 12.0

var _max_interact_distance: float = DEFAULT_MAX_INTERACT_DISTANCE  # Configurable per panel

## Set max distance for auto-close when player moves away
func set_max_interact_distance(distance: float) -> void:
	_max_interact_distance = distance

## Check if the player is within the close radius WITHOUT closing.
## Panels call this in _process() and decide themselves whether to
## close() so each panel keeps its own toast wording.
func is_within_interact_distance(player_pos: Vector3, target_pos: Vector3) -> bool:
	return player_pos.distance_to(target_pos) <= _max_interact_distance

## Check if player is within interact distance - call in _process()
## Override in subclasses that need distance-based auto-close
func check_interact_distance(player_pos: Vector3, target_pos: Vector3) -> bool:
	if not is_within_interact_distance(player_pos, target_pos):
		close()
		return false
	return true

## Canonical distance calculation - use Vector3.distance_to() for 3D
## For planar (2D) checks, use position.project(Vector3.UP).distance_to()

## ============================================================================
## PLAYER HELPERS
## ============================================================================

## Canonical way to get the local player node
## Used for distance checks, position lookups, etc.
func _get_local_player() -> Node:
	var pm = get_node_or_null("/root/PlayerManager")
	if pm and pm.has_method("get_local_player"):
		return pm.get_local_player()
	return null

## ============================================================================
## PROGRESS / LOADING HELPERS
## ============================================================================

## Create a canonical progress bar. The trough and the fill are the theme's
## (`ProgressBar`); this helper only names the bar's meaning. It used to style
## the trough by hand and leave the FILL to Godot's stock blue, so every panel
## bar built through it was half-styled.
func create_progress_bar(width: float = 200, height: float = 8, show_percentage: bool = false,
		fill_color: Color = UIStyles.COLORS.accent_green) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(width, height)
	bar.show_percentage = show_percentage
	bar.max_value = 100
	bar.value = 0
	UIStyles.apply_bar_styles(bar, fill_color)
	bar.focus_mode = Control.FOCUS_ALL
	bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return bar

## ============================================================================
## BASE SETUP
## ============================================================================

func _setup_overlay() -> void:
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = UIStyles.scrim()
	overlay.gui_input.connect(_on_overlay_click)
	overlay.name = "Overlay"
	add_child(overlay)

func _setup_base_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = (_requested_panel_size
		if _requested_panel_size != Vector2.ZERO else Vector2(400, 500))

	var style := UIStyles.create_panel_style()
	panel.add_theme_stylebox_override("panel", style)
	panel.name = "Panel"
	panel.focus_mode = Control.FOCUS_ALL
	add_child(panel)

	# The optional interior backdrop: base panel exists now, so a path set in
	# _setup_panel() or _ready() can attach before the first frame paints.
	_apply_interior_art()

	# Standard content container: most subclasses hang their UI off
	# panel/"Main" (VBoxContainer). Panels that build their own layout
	# simply ignore it.
	var main := VBoxContainer.new()
	main.name = "Main"
	panel.add_child(main)

	return panel

func _on_overlay_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()

## Canonical close() - override in subclasses for custom cleanup
## Close mechanisms:
##   1. ESC key -> HudHotkeys -> _handle_escape() -> MenuManager -> close()
##   2. X button -> pressed.connect(close)
##   3. Click overlay -> _on_overlay_click()
##   4. Panel title close button (X) -> close()
##   5. Distance check -> close() (for interactable panels)
##   6. Timed auto-close -> close() (for notifications/toasts)

## Called by HudHotkeys for TAB focus cycling when panel is open.
## TAB walks focus in every panel; a panel must not repurpose it for its own
## navigation (a tabbed panel switches pages when its tab BUTTON is activated,
## which Tab reaches like any other stop). Arrows are not available to a panel
## either: movement is polled from raw Input, so a panel-local arrow binding
## moves the character too. See labs/prd-ui.md 3u.
func _on_tab_pressed(shift: bool) -> void:
	_cycle_focus(shift)

## Default focus cycling - step to the next focusable control in the panel.
## The step reads the REAL focus owner: the old version asked the panel for
## its own "." node, which is the panel itself and never a ring member, so
## every Tab press re-grabbed the first focusable child (the header X) and the
## rest of the panel was unreachable by keyboard. The shift flag is the one
## the caller already resolved, not a live key query.
func _cycle_focus(shift: bool = false) -> void:
	if not has_node("Panel"):
		return

	var panel := get_node("Panel")
	var focusable := _get_focusable_children(panel)
	if focusable.is_empty():
		return

	var current: Control = null
	if is_inside_tree():
		current = get_viewport().gui_get_focus_owner()
	var idx := focusable.find(current) if current != null else -1
	if idx < 0:
		idx = focusable.size() - 1 if shift else 0
	else:
		idx = posmod(idx + (-1 if shift else 1), focusable.size())
	focusable[idx].grab_focus()

## Collect all focusable children recursively. A hidden control is not a stop:
## grab_focus() on it would leave focus nowhere.
func _get_focusable_children(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	for child in node.get_children():
		if child is Control and child.focus_mode != Control.FOCUS_NONE and (child as Control).is_visible_in_tree():
			result.append(child)
		if child is Container:
			result.append_array(_get_focusable_children(child))
	return result

## ============================================================================
## OPEN/CLOSE
## ============================================================================

func open(player_id: String) -> void:
	_player_id = player_id
	_is_open = true
	visible = true
	_inherit_window_theme()
	# Touch-HUD yield (play-day pass 2: the joystick drew OVER the
	# settings/char panels). Every opener path must feed the same
	# funnel. UIpanel-derived panels open through open()/close(), so
	# THIS is the guaranteed chokepoint — menu_manager's open path
	# already calls it too, and set_panels_open is idempotent.
	var im = Engine.get_main_loop().root.get_node_or_null("/root/InputManager") if Engine.get_main_loop() is SceneTree else null
	if im != null and im.has_method("set_touch_hud_panels_open"):
		im.set_touch_hud_panels_open(true)
	# Re-measure the floored chips at open time too: a panel built while the
	# window was phone-sized must shrink its X back to the desktop floor when
	# the board opens on a 1280x720 canvas.
	refresh_floor_chip_sizes()
	# Re-clamp at open time: the viewport may have changed since ready
	# (phone rotation, resize) and the guard must hold then too.
	_clamp_panel_to_viewport()
	_on_open()
	_apply_interior_art()
	_reseat_to_content.call_deferred()
	# A second clamp after layout settles keeps a content-sized board inside
	# the seat cap when its first frame measured larger than the settled rows.
	_clamp_panel_to_viewport.call_deferred()
	panel_opened.emit()
	# Focus first focusable element
	call_deferred("_focus_first_element")
	# print removed: print("UIPanel: Opened %s" % name)

func _focus_first_element() -> void:
	if not has_node("Panel"):
		return
	var panel := get_node("Panel")
	# Focus the panel container itself, NOT the first focusable child.
	# The first child is typically the header X button; while it held
	# focus it swallowed every subsequent letter hotkey (K, ESC, ...)
	# as GUI input and other panels could not open until the user
	# clicked somewhere. Keyboard navigation still works via Tab from
	# the panel, and hotkeys stay live in HudHotkeys' unhandled phase.
	if panel is Control:
		(panel as Control).grab_focus()

func close() -> void:
	_is_open = false
	visible = false
	_on_close()
	panel_closed.emit()
	# Re-arm the touch HUD only when nothing is still up — this panel
	# closing does not mean the UI is empty (nested opens exist, and the
	# world map is an interaction, not a menu panel). MenuManager owns
	# the one predicate; ask it.
	var mm_loop := Engine.get_main_loop()
	var mm: Node = null
	if mm_loop is SceneTree:
		var mm_script = load("res://ui/components/menu_manager.gd")
		if mm_script != null and "instance" in mm_script:
			mm = mm_script.instance
	if mm != null and is_instance_valid(mm) and mm.has_method("any_ui_open"):
		# A live interaction (the world map) keeps the HUD yielded even with no
		# panel on the stack: the predicate is MenuManager's, not a count.
		if not mm.any_ui_open():
			var im2 = mm_loop.root.get_node_or_null("/root/InputManager")
			if im2 != null and im2.has_method("set_touch_hud_panels_open"):
				im2.set_touch_hud_panels_open(false)
	else:
		# MenuManager not runtime-resolvable: conservatively re-arm.
		if mm_loop is SceneTree:
			var im3 = mm_loop.root.get_node_or_null("/root/InputManager")
			if im3 != null and im3.has_method("set_touch_hud_panels_open"):
				im3.set_touch_hud_panels_open(false)
	# print removed: print("UIPanel: Closed %s" % name)

func toggle(player_id: String) -> void:
	if _is_open:
		close()
	else:
		open(player_id)

func is_open() -> bool:
	return _is_open

## Override in subclasses for custom behavior
func _on_open() -> void:
	pass

func _on_close() -> void:
	pass

## ============================================================================
## UTILITY
## ============================================================================

func get_panel() -> PanelContainer:
	return get_node_or_null("Panel")

func get_content() -> VBoxContainer:
	var panel := get_panel()
	if panel:
		return panel.get_node_or_null("Main")
	return null

## The panel's content box: `Main`, the one container the standard header pass
## also looks in. This used to add a SECOND VBox named "Content" beside Main,
## so the header attached to one box and the body lived in the other.
func add_content_to_panel(panel: PanelContainer) -> VBoxContainer:
	var main := panel.get_node_or_null("Main") as VBoxContainer
	if main == null:
		main = VBoxContainer.new()
		main.name = "Main"
		panel.add_child(main)
	return main

func show_notification(message: String, success: bool = true) -> void:
	# A HUD toast face takes the message when one is mounted: a bare Label at
	# screen (100, 100) sat on top of the top-left HUD instead of in the toast
	# stack. Headless hosts and tests with no face keep the Label fallback.
	var tree := get_tree()
	if tree != null:
		var face := tree.root.find_child("NotificationToast", true, false)
		if face != null and face.has_method("show_toast"):
			face.call("show_toast", message,
				NotificationToast.ToastType.SUCCESS if success else NotificationToast.ToastType.ERROR,
				"", 3.0)
			return
	var notif := Label.new()
	notif.text = message
	notif.add_theme_color_override("font_color", UIStyles.COLORS.success if success else UIStyles.COLORS.error)
	notif.z_index = 1000
	notif.global_position = Vector2(100, 100)
	tree.root.add_child(notif)
	await tree.create_timer(3.0).timeout
	notif.queue_free()

func set_title(text: String) -> void:
	_panel_title = text
	# The spoken name and the tooltip come from the title, and they
	# must be right even when the panel has not built its header yet --
	# a subclass that creates Main after this call (shop_ui calls
	# add_content_to_panel() in _setup_tabs) used to return below and
	# keep the auto-name it was born with.
	_apply_accessibility()
	var title: Label = get_node_or_null("Panel/Main/Header/Title")
	if title == null:
		var panel := get_panel()
		if panel == null:
			return
		var header := panel.get_node_or_null("Main/Header") as HBoxContainer
		if header == null:
			# No header yet: build the standard one (title + spacer + X)
			# so the title has a home and the close law holds.
			_setup_standard_header()
			header = panel.get_node_or_null("Main/Header") as HBoxContainer
			if header == null:
				return
		title = header.get_node_or_null("Title") as Label
		if title == null:
			title = Label.new()
			title.name = "Title"
			header.add_child(title)
			header.move_child(title, 0)
	title.text = text
	# The close button names the panel it closes, so a late title must not
	# leave it saying "Close" (or the old name).
	var close_btn := find_child("CloseButton", true, false)
	if close_btn is Control:
		UIStyles.apply_accessibility(close_btn, _close_label(), "Closes this panel. Escape does the same.")

## The panel's authored size. Remembered even when there is no Panel yet:
## `_setup_panel()` runs BEFORE `_setup_base_panel()`, so a panel that sizes
## itself in that hook (premium_shop_ui, agent_roster_ui) used to lose the
## value to a null get_panel() and render at the base 400x500.
var _requested_panel_size: Vector2 = Vector2.ZERO

func set_panel_size(size: Vector2) -> void:
	_requested_panel_size = size
	var panel := get_panel()
	if panel:
		panel.custom_minimum_size = size

## VIEWPORT GUARD (play-test round 6, item 7): a centered panel whose
## minimum size exceeds the viewport (700x550 settings on a phone)
## bleeds off-screen with no way to reach the far edge. Clamp the
## minimum to 92% of the viewport so the panel always fits; content
## inside scrolls (ScrollFrame paths). Idempotent -- safe to call on
## every open (orientation flips while closed are caught there).
func _clamp_panel_to_viewport() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var max_size := Vector2(vp.x * 0.92, vp.y * 0.92)
	var min_size := panel.custom_minimum_size
	var clamped := Vector2(minf(min_size.x, max_size.x), minf(min_size.y, max_size.y))
	if clamped != min_size:
		panel.custom_minimum_size = clamped
	# Re-center after a shrink (round 7, item 2): PRESET_CENTER froze
	# the panel's OFFSETS when it first laid out at the ORIGINAL size,
	# so after clamping the min the box kept its old displacement and
	# hung off the screen horizontally ("obeyed vertical, hung off
	# horizontal"). set_anchors_and_offsets_preset recomputes the
	# offsets from the CURRENT min-size. Only for panels that actually
	# use center anchors -- hand-placed panels keep their layout.
	var is_centered: bool = absf(panel.anchor_left - 0.5) < 0.01 \
		and absf(panel.anchor_right - 0.5) < 0.01 \
		and absf(panel.anchor_top - 0.5) < 0.01 \
		and absf(panel.anchor_bottom - 0.5) < 0.01
	if _seated:
		# A SEATED PANE IS SEATED AGAIN IN THE CURRENT BOX, NOT SHIFTED. A board
		# seated on another glass (or at boot) kept that seat's position while
		# the content grew to its own minimum; the shift below then only moved
		# the oversized rect so its bottom edge sat ON the frame edge (measured
		# at 1280x720: Blacksmith 640 tall at y=80, Mounts 453 tall at y=314
		# with its bottom cut at 767, Sky Almanac at y=100). The shift also
		# moved the panel off `_seat_position`, so `_reseat_to_content` refused
		# to touch it. Re-seating through the one law centres it at the grown
		# content, capped, and keeps `_seat_position` true.
		# A panel that moved itself (a context menu placed at the pointer) is
		# left where it is, the same rule `_reseat_to_content` applies: opening
		# such a menu used to re-centre it over the bag it was avoiding.
		if panel.position.distance_to(_seat_position) <= 1.0:
			var need: Vector2 = panel.get_combined_minimum_size()
			var want: Vector2 = Vector2(
				maxf(_seat_authored.x, need.x),
				maxf(_seat_authored.y, need.y))
			want = Vector2(minf(want.x, max_size.x), minf(want.y, max_size.y))
			seat_board(want, _seat_cap)
	elif is_centered:
		if get_parent() is CanvasLayer or size.x <= 0.0 or size.y <= 0.0:
			# A Control under a CanvasLayer -- or a root UIPanel mounted under a
			# Node3D (the world's Workbench/Blacksmith) -- has no parent rect: a
			# CENTER preset resolves against a zero box and the panel lands at
			# (0,0). Seat it in the viewport through the one seat law.
			var need: Vector2 = panel.get_combined_minimum_size()
			var want: Vector2 = Vector2(
				maxf(panel.custom_minimum_size.x, need.x),
				maxf(panel.custom_minimum_size.y, need.y))
			want = Vector2(minf(want.x, max_size.x), minf(want.y, max_size.y))
			seat_board(want)
		else:
			panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	# Keep the WHOLE rect on screen (play-test round 8, item 12):
	# recentering fixes center-anchored panels, but hand-placed panels
	# (the character panel) could still sit half off-screen -- its close
	# X landed outside the viewport and the panel was unclosable. Shift
	# any laid-out rect that escapes the viewport back inside by its
	# overflow. Runs after the size clamp so the shift uses the FINAL
	# size; the call sites defer a frame, so containers have laid out.
	var rect := panel.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var shift := Vector2.ZERO
	if rect.position.x < 0.0:
		shift.x = -rect.position.x
	elif rect.end.x > vp.x:
		shift.x = vp.x - rect.end.x
	if rect.position.y < 0.0:
		shift.y = -rect.position.y
	elif rect.end.y > vp.y:
		shift.y = vp.y - rect.end.y
	if shift != Vector2.ZERO:
		panel.position += shift
		# The shift is still the panel's seat (it was only nudged on screen).
		# Leaving the old seat position made the next clamp/reseat think the
		# pane had moved itself and skip it, freezing an oversized box.
		if _seated:
			_seat_position = panel.position

## THE MODAL BOX LAW (moved here from QuestUI): a Control under a CanvasLayer
## has no parent rect, so an anchor-relative preset resolves against a zero
## box and a centred panel lands at (0,0). The box is stated in VIEWPORT
## space: four zero anchors and a position the canvas answers. One source for
## every panel that seats itself through the base.
static func place_modal(panel: Control, canvas: Vector2) -> Rect2:
	if panel == null or canvas.x <= 0.0 or canvas.y <= 0.0:
		return Rect2()
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		panel.set_anchor(side, 0.0)
	var box: Vector2 = panel.custom_minimum_size
	var need: Vector2 = panel.get_combined_minimum_size()
	box = Vector2(maxf(box.x, need.x), maxf(box.y, need.y))
	if box.x <= 0.0 or box.y <= 0.0:
		box = need
	# The canvas is the ceiling: a box bigger than the window starts at the
	# origin (its own close button stays reachable) instead of half off an edge.
	box = Vector2(minf(box.x, canvas.x), minf(box.y, canvas.y))
	panel.custom_minimum_size = box
	panel.size = box
	panel.position = ((canvas - box) * 0.5).floor()
	return Rect2(panel.position, box)

## SEAT A BOARD: centre the panel in the canvas at an authored size, capped at
## a fraction of it, with TOP_LEFT anchors so a later layout cannot drag it back.
##
## Measured cause (round 106, the market pane under an 800x450 frame): panels are
## mounted on `MenuManager`, a CanvasLayer, and a plain Control child of a
## CanvasLayer has NO box. A CENTER-anchored `Panel` inside a 0x0 parent centres
## at a NEGATIVE offset, `_clamp_panel_to_viewport` shifts the escaped rect back
## inside, and the board lands at exactly (0,0) -- its border became the frame's
## first pixel, while a board that seats itself (housing) sat centred at x 225.
## One implementation of that seat, so a second pane cannot pick its own margin:
## the box is the ROOT window's visible rect (not `get_viewport_rect()`, which can
## answer a host's oversized window), the size is the authored box, and the
## position is centred in that box.
## THE ONE RE-SEAT (round 112). A board is seated ONCE, in the canvas box that
## existed at that moment; a later resize (phone rotation, a dragged frame, the
## look rig's 800x450) leaves an open pane seated for the old box, so its board
## can end up off the frame or clipped. The base remembers the seat a pane
## applied and applies the SAME one again when the root window reports a new
## size -- one implementation here, so a pane cannot grow its own resize law.
##
## Only a pane that SEATED itself is re-seated: a hand-placed panel keeps its
## authored layout (`seat_board` was never its law). The re-seat is deferred and
## coalesced, because one resize drag raises the signal every frame and the seat
## only needs the final box.
var _seated: bool = false
var _seat_authored: Vector2 = Vector2.ZERO
var _seat_cap: float = 0.92
var _seat_position: Vector2 = Vector2.ZERO
var _reseat_queued: bool = false
var _resize_hooked: bool = false

func _hook_window_resize() -> void:
	if _resize_hooked:
		return
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	_resize_hooked = true
	tree.root.size_changed.connect(_on_root_resized)
	# THE SECOND PRODUCER OF A NEW BOX: the Interface Scale zoom writes the root's
	# `content_scale_factor`, which changes the CANVAS without changing the
	# window, so `size_changed` never fires for it. GraphicsService emits from the
	# one place that applies the zoom.
	var gs := tree.root.get_node_or_null(NodePath("GraphicsService"))
	if gs != null and gs.has_signal("canvas_scale_applied"):
		gs.canvas_scale_applied.connect(_on_canvas_scale)

func _on_root_resized() -> void:
	refresh_floor_chip_sizes()
	_queue_reseat()

func _on_canvas_scale(_scale: float) -> void:
	refresh_floor_chip_sizes()
	_queue_reseat()

## Every close chip carries the tap-floor mark. Recompute it from the current
## glass so a panel built on a small window (where the floor is >44 canvas
## units) does not keep a giant X after the window grows back to 1280x720.
func refresh_floor_chip_sizes() -> void:
	var side: float = maxf(CLOSE_MIN, UIStyles.tap_floor())
	var tab_h: float = maxf(36.0, UIStyles.tap_floor())
	for child in find_children("*", "Button", true, false):
		var btn := child as Button
		if btn == null:
			continue
		if btn.has_meta("tap_floor_chip"):
			btn.custom_minimum_size = Vector2(side, side)
		if btn.has_meta("tap_floor_tab"):
			# Keep any per-pane width (Settings uses 84 px) and refresh height.
			btn.custom_minimum_size.y = tab_h

## One queued re-seat for every cause: a window resize and an interface zoom.
func _queue_reseat() -> void:
	if not _is_open or not _seated or _reseat_queued:
		return
	_reseat_queued = true
	call_deferred("_apply_reseat")

func _apply_reseat() -> void:
	_reseat_queued = false
	if not is_inside_tree() or not _is_open or not _seated:
		return
	seat_board(_seat_authored, _seat_cap)

func seat_board(authored: Vector2, cap: float = 0.92) -> void:
	var panel := get_panel()
	if panel == null or authored.x <= 0.0 or authored.y <= 0.0:
		return
	# Remember the law this pane applied, so a resize repeats EXACTLY it.
	_seated = true
	_seat_authored = authored
	_seat_cap = cap
	# The pane's OWN box when it has one (a full-rect pane root inside a real
	# parent). A pane mounted with no box of its own (a bare Control under a
	# CanvasLayer before it is anchored) falls back to the root window's visible
	# rect -- never a literal canvas size, which would be a second layout law.
	var box := Rect2(Vector2.ZERO, size)
	if (box.size.x <= 0.0 or box.size.y <= 0.0) and get_parent() is CanvasLayer:
		# A bare Control child of a CanvasLayer has NO box. Give the pane the
		# canvas: its `Overlay` scrim is a FULL_RECT child and drew NOTHING
		# (nothing behind the board was dimmed), and the seat below needs a box
		# to centre in. A pane laid out by a parent Control keeps its own box.
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box = Rect2(Vector2.ZERO, size)
	if box.size.x <= 0.0 or box.size.y <= 0.0:
		# THE BOX IS THE VIEWPORT THE PANE LIVES IN, the same reader the clamp
		# above uses. It was the ROOT window's visible rect, which is the same
		# box in production but a DIFFERENT one for a pane staged in a host: the
		# screen audit staged a 500x450 journal in a 1280x720 host and read it at
		# (390, 415) because a headless root's canvas is a square 1280x1280 -- a
		# number no player can see, printed as if it were one.
		box = get_viewport_rect()
	if box.size.x <= 0.0 or box.size.y <= 0.0:
		return
	var board := Vector2(minf(authored.x, box.size.x * cap), minf(authored.y, box.size.y * cap))
	# TOP_LEFT first: a CENTER anchor re-derives the position from the parent's
	# size on every layout, so a parent that grows after this call drags it back.
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	panel.custom_minimum_size = board
	panel.size = board
	panel.position = box.position + Vector2(
		maxf(0.0, (box.size.x - board.x) * 0.5),
		maxf(0.0, (box.size.y - board.y) * 0.5))
	_seat_position = panel.position

## A panel's content can grow after the first seat (rows built in _on_open).
## Grow the seat to the content's own minimum, capped by the seat law, so a
## board never draws its last row past its own plate. A panel that moved
## itself (a context menu at the pointer) is left where it is.
func _reseat_to_content() -> void:
	if not _seated or not is_inside_tree():
		return
	var panel := get_panel()
	if panel == null:
		return
	if panel.position.distance_to(_seat_position) > 1.0:
		return
	var need: Vector2 = panel.get_combined_minimum_size()
	var want: Vector2 = Vector2(maxf(_seat_authored.x, need.x), maxf(_seat_authored.y, need.y))
	if want.x > _seat_authored.x + 0.5 or want.y > _seat_authored.y + 0.5:
		seat_board(want, _seat_cap)

func _get_focusable_recursive(node: Node, out: Array[Control]) -> void:
	if node is Control and node.focus_mode != FOCUS_NONE:
		out.append(node)
	for child in node.get_children():
		_get_focusable_recursive(child, out)
