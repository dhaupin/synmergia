## CombatLog - Floating combat log and notifications
## Shows damage, healing, events, achievements
##
## Three laws live here, and each one was measured before it was written:
##
##   1. A FILTER HIDES A LINE, IT NEVER DROPS ONE. Every log_* call stores its
##      entry; the filter decides what is DRAWN. The old damage/heal/loot/system
##      paths returned before _add_entry, so a player who fought with the
##      Damage filter off had no history to turn back on.
##   2. ONE ROW COLOUR PER KIND, FROM THE ONE PALETTE. `row_color()` is the only
##      colour source. Damage TAKEN is red and damage DEALT is white, because
##      "the wolf hit you for 8" and "you hit the wolf for 8" are the two facts
##      a fight is read for. They used to be the same red.
##   3. THE NEWEST LINE IS THE LINE ON SCREEN. The RichTextLabel fits its
##      content and the ScrollContainer is the ONE scroller, so the follow law
##      pushes the container -- and only while the player is already at the
##      bottom, so reading history is never yanked.
##   4. THE PANEL IS ON SCREEN. The root used to anchor BOTTOM_LEFT with
##      POSITIVE top offsets, which put the whole log at (10, 730) on a
##      720 px canvas -- 10 px below the frame, invisible in every live frame.
##      It now sits in the top-left HUD column, inside the canvas at both
##      1280x720 and 800x450, clear of the compass strip, the target frame
##      (x 440..840), the right-hand map column and the bottom-centre bars.
##   5. THE LOG STARTS CLOSED. It used to boot open over the world on every
##      spawn. F8 or the Combat Log menu row opens it; the header X, F8 and
##      Escape close it.
extends Control
class_name CombatLog
const UIStyles = preload("res://ui/components/ui_styles.gd")

## The line a log with nothing in it draws. A blank panel reads as broken.
const PLACEHOLDER_TEXT := "Nothing yet. F8 hides this log."
## The hint when entries exist but the filters or the search hide them all:
## the old empty state claimed the log was empty while history sat behind it.
const NO_MATCH_TEXT := "No line matches this filter. Change a chip or clear the search."
## Top-left HUD column: under the Menu chip and clear of the compass strip
## (y 70..97), the party column, the target frame and the bottom-centre bars.
const PANEL_POS: Vector2 = Vector2(10.0, 108.0)
const PANEL_SIZE: Vector2 = Vector2(340.0, 340.0)
## Below this height the log is a docked strip (the HUD docks it under the
## party frames column): the search field and the two chip rows together left
## no transcript, so the strip hides the search and folds the chips behind the
## Filter chip until it grows back.
const COMPACT_HEIGHT: float = 240.0


## Entry types
enum EntryType { DAMAGE, HEAL, SYSTEM, LOOT, QUEST, ACHIEVEMENT, GUILD, TRADE }

## Singleton
static var instance: CombatLog

## Components
var _rich_label: RichTextLabel
var _scroll: ScrollContainer
var _filter_bar: HFlowContainer
var _search_box: LineEdit
var _filters_btn: Button
var _clear_btn: Button
var _close_btn: Button
var _header: HBoxContainer
var _filter_buttons: Dictionary = {}
## True while the log draws as the short docked strip (see COMPACT_HEIGHT).
var _compact: bool = false
var _max_entries: int = 200
var _entries: Array = []
## True while the "nothing yet" line is the only paragraph drawn.
var _placeholder_drawn: bool = false
## Base font sizes, captured ONCE per node. Scaling the CURRENT size scaled
## the previous scale: two settings passes at 1.5x drew 2.25x text, and a
## settings pass at 1.0x could never walk a 3x log back down.
var _base_font_sizes: Dictionary = {}
## Armed while the newest line is still travelling into view.
var _follow_pending: bool = false
var _follow_frames: int = 0
var _follow_last_max: float = -1.0

## Filter state
var _show_damage: bool = true
var _show_healing: bool = true
var _show_system: bool = true
var _show_loot: bool = true
var _show_quest: bool = true
var _show_achievement: bool = true
var _show_guild: bool = true
var _show_trade: bool = true
var _search_filter: String = ""

## Achievement popup
var _popup_queue: Array = []
var _popup_active: bool = false
var _popup_container: HBoxContainer
const _POPUP_DURATION: float = 3.0
const _POPUP_OFFSET_Y: float = 80.0

func _ready() -> void:
	instance = self
	visible = false
	_setup_ui()
	_setup_accessibility()


## The log is a first-class HUD panel, not a debug drawer: it starts hidden so
## the world is clear on spawn, and `F8` (HudHotkeys) toggles it. Opening or
## closing is itself announced -- a region that appears is a change a reader
## must be told about, and a region that vanishes silently is worse.
func set_open(is_open: bool) -> void:
	visible = is_open
	if is_open and _search_box != null and is_instance_valid(_search_box):
		_refresh_floor.call_deferred()
	var a11y := get_node_or_null("/root/A11yService")
	if a11y != null and a11y.has_method("announce"):
		a11y.announce("Combat log %s." % ("shown" if is_open else "hidden"),
			UIStyles.LIVE_POLITE, "combat_log_open")


func toggle_open() -> void:
	set_open(not visible)


func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Combat log",
		"Recent combat, loot and system lines. Press F8 to show or hide this log.")
	# The newest line is the one a blind player must hear while fighting, so
	# the log text is an ASSERTIVE live region and its accessible name is
	# rewritten to the newest entry on every add (the visible text is the
	# whole history -- reading that would bury the hit). A hidden region
	# cannot speak, which is exactly why F8 announces the toggle itself.
	if _rich_label != null:
		UIStyles.set_live_region(_rich_label, UIStyles.LIVE_ASSERTIVE)

## The tap floor for the one control row: a 44 px finger on a 1280x720 glass.
func _tap_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# The caller's scale is the law when it is a real number; the global setting
	# is only the fallback. The parameter used to be ignored entirely, so the
	# size came from a second source and a caller could not say what it wanted.
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update search box
	if _search_box:
		_search_box.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		_apply_scaled_font(_search_box, "font_size", scale)

	_refresh_floor()

	# Update the Filter chip and the filter buttons
	if _filters_btn:
		_filters_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		_apply_scaled_font(_filters_btn, "font_size", scale)
	for btn in _filter_buttons.values():
		if btn and is_instance_valid(btn):
			btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			_apply_scaled_font(btn, "font_size", scale)

	# Update rich text label. Cached lines are the PREVIOUS scale, so they are
	# re-shaped: a bigger font in an un-invalidated cache draws at the old size.
	# `normal_font_size` is the RichTextLabel theme key that actually paints.
	if _rich_label:
		_apply_scaled_font(_rich_label, "normal_font_size", scale)


## Base size x scale, always. The base is captured on the first pass and never
## re-read from the node: reading the CURRENT size is what made a second 1.5x
## pass draw 2.25x text.
func _apply_scaled_font(node: Control, key: String, scale: float) -> void:
	var id := node.get_instance_id()
	if not _base_font_sizes.has(id):
		var base: int = node.get_theme_font_size(key)
		if base <= 0:
			return
		_base_font_sizes[id] = base
	node.add_theme_font_size_override(key, int(round(float(_base_font_sizes[id]) * scale)))

func _setup_ui() -> void:
	name = "CombatLog"
	# Top-left HUD column. Anchors are top-left so the rect is the numbers for
	# any canvas the HUD runs on: (10, 108)-(350, 448) at both 1280x720 and
	# 800x450.
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = PANEL_POS.x
	offset_top = PANEL_POS.y
	offset_right = PANEL_POS.x + PANEL_SIZE.x
	offset_bottom = PANEL_POS.y + PANEL_SIZE.y
	# Width is the authored column width; height is the HUD layout's answer
	# (the authored 340, or less when docked under the party frames).
	custom_minimum_size = Vector2(PANEL_SIZE.x, 0.0)

	var pad: float = float(UIStyles.space("sm"))

	# One translucent plate under the whole panel: the HUD draws over a 3D
	# world, and the log lines used to float straight on the terrain.
	var plate := Panel.new()
	plate.name = "Plate"
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plate.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.border, 1, "md", "sm"))
	add_child(plate)

	# Container. A plain Control does NOT lay out its children, so this box sat
	# at its minimum size in the corner: the scroll body measured 0 px tall and
	# no line could ever be "on screen". Full-rect anchors + the plate's inset
	# make the panel's own rect the box's rect.
	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	add_child(vbox)
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = pad
	vbox.offset_top = pad
	vbox.offset_right = -pad
	vbox.offset_bottom = -pad
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))

	var tap: float = _tap_floor()

	# Header: the shared gold heading, then the two controls at the tap floor.
	var header := HBoxContainer.new()
	header.name = "Header"
	header.custom_minimum_size.y = tap
	_header = header
	header.add_theme_constant_override("separation", UIStyles.space("sm"))
	vbox.add_child(header)

	var title := Label.new()
	title.name = "Title"
	title.text = "Combat Log"
	UIStyles.apply_panel_title(title)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	# Filter toggle: the docked strip's one door to the chips (hidden when the
	# log has its full height and the chips draw in their own rows).
	_filters_btn = Button.new()
	_filters_btn.name = "FiltersButton"
	_filters_btn.text = "Filter"
	_filters_btn.toggle_mode = true
	_filters_btn.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 2 + UIStyles.space("sm")), tap)
	_filters_btn.focus_mode = Control.FOCUS_ALL
	_filters_btn.visible = false
	_filters_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_filters_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	UIStyles.apply_overlay_button(_filters_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(_filters_btn, "Filter combat log",
		"Show or hide the log filter chips", Control.FOCUS_ALL)
	_filters_btn.toggled.connect(_on_filters_toggled)
	header.add_child(_filters_btn)

	# Search box: its own clear X (LineEdit's built-in chip) sits in the field,
	# so an empty search is one click away and the hint returns with it.
	_search_box = LineEdit.new()
	_search_box.name = "SearchBox"
	_search_box.placeholder_text = "Search log..."
	_search_box.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 4), tap)
	_search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_box.clear_button_enabled = true
	_search_box.tooltip_text = "Filter the log lines by text"
	_search_box.focus_mode = Control.FOCUS_ALL
	_search_box.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	UIStyles.apply_accessibility(_search_box, "Search combat log",
		"Filter the log lines by text", Control.FOCUS_ALL)
	_search_box.text_changed.connect(_on_search_changed)
	header.add_child(_search_box)

	# Clear chip: the shared overlay-chip factory, caption rung, tap floor.
	var clear_btn := Button.new()
	_clear_btn = clear_btn
	clear_btn.name = "ClearButton"
	clear_btn.text = "Clear"
	clear_btn.tooltip_text = "Remove every line from the log"
	clear_btn.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 2 + UIStyles.space("sm")), tap)
	clear_btn.focus_mode = Control.FOCUS_ALL
	clear_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	UIStyles.apply_overlay_button(clear_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(clear_btn, "Clear combat log",
		"Remove every line from the log", Control.FOCUS_ALL)
	clear_btn.pressed.connect(clear)
	header.add_child(clear_btn)

	# Close chip: the header X every panel carries, drawn as an overlay chip.
	var close_btn := Button.new()
	_close_btn = close_btn
	close_btn.name = "CloseButton"
	close_btn.text = "X"
	close_btn.tooltip_text = "Hide the combat log (Esc)"
	close_btn.custom_minimum_size = Vector2(tap, tap)
	close_btn.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_overlay_button(close_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(close_btn, "Close combat log",
		"Hide the combat log. Escape does the same.", Control.FOCUS_ALL)
	close_btn.pressed.connect(set_open.bind(false))
	header.add_child(close_btn)

	# Filter bar. Eight chips at a FIXED 80 px asked for 640 px of buttons in a
	# 440 px panel, so the last three drew outside the log's own rect, over the
	# HUD. HFlowContainer wraps them: the bar is legal at any width.
	_filter_bar = HFlowContainer.new()
	_filter_bar.name = "FilterBar"
	_filter_bar.add_theme_constant_override("h_separation", UIStyles.space("sm"))
	_filter_bar.add_theme_constant_override("v_separation", UIStyles.space("xs"))
	vbox.add_child(_filter_bar)

	var filter_label := Label.new()
	filter_label.name = "FiltersLabel"
	filter_label.text = "Filters:"
	filter_label.theme_type_variation = "CaptionLabel"
	filter_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_filter_bar.add_child(filter_label)

	for spec in _filter_specs():
		_create_filter_button(spec.name, int(spec.entry_type), row_color(int(spec.entry_type)))

	# Scroll + RichTextLabel
	_scroll = preload("res://ui/components/drag_scroll.gd").new()
	_scroll.name = "LogScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_scroll)

	_rich_label = RichTextLabel.new()
	_rich_label.name = "LogContent"
	_rich_label.bbcode_enabled = true
	_rich_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rich_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# ONE scroller: the label grows to its content and the DragScroll moves it.
	# `scroll_following` follows a label that scrolls ITSELF, so it followed
	# nothing inside a ScrollContainer and the newest line sat below the fold.
	_rich_label.fit_content = true
	_rich_label.scroll_active = false
	_rich_label.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	_rich_label.add_theme_font_size_override("normal_font_size", UIStyles.font_rung("body"))
	# Row spacing from the rung table: 60 lines packed touch-to-touch read as
	# one block of ink.
	_rich_label.add_theme_constant_override("line_separation", UIStyles.space("xs"))
	_scroll.add_child(_rich_label)
	_draw_placeholder()
	resized.connect(_apply_compact)
	# The tap floor is a property of the LIVE glass, so it moves when the window
	# or canvas scale changes. Read once at build time, a portrait-size window
	# baked a 112 px finger floor into the chips and the search field; after a
	# resize to 1280x720 the log kept those tall controls, the header and the
	# chip rows took the whole 340 px panel and the transcript got nothing.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor):
		vp.size_changed.connect(_refresh_floor)
	if not resized.is_connected(_refresh_floor):
		resized.connect(_refresh_floor)
	_refresh_floor.call_deferred()


## Re-read the control row's height from the live tap floor. Only a real
## change is written, so the resize it asks for settles instead of looping.
func _refresh_floor() -> void:
	var tap: float = _tap_floor()
	# The header row carries the same floor: left at the boot value it stretched
	# the search field and Clear chip to 113 px after a resize even once their
	# own minimums were back at 44.
	if _header != null and is_instance_valid(_header) and absf(_header.custom_minimum_size.y - tap) > 0.5:
		_header.custom_minimum_size.y = tap
	var controls: Array = [_filters_btn, _search_box, _clear_btn, _close_btn]
	controls.append_array(_filter_buttons.values())
	for ctrl in controls:
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		if absf((ctrl as Control).custom_minimum_size.y - tap) > 0.5:
			(ctrl as Control).custom_minimum_size.y = tap
func _on_filters_toggled(pressed: bool) -> void:
	if _compact and _filter_bar != null and is_instance_valid(_filter_bar):
		_filter_bar.visible = pressed


## One read of the height law: a strip shorter than COMPACT_HEIGHT draws the
## docked composition (title, Filter, Clear, transcript). A full-height log
## draws the authored one (title, search, Clear, two chip rows).
func _apply_compact() -> void:
	set_compact(size.y < COMPACT_HEIGHT)

func set_compact(on: bool) -> void:
	if _compact == on:
		return
	_compact = on
	if _search_box != null and is_instance_valid(_search_box):
		_search_box.visible = not on
	if _filters_btn != null and is_instance_valid(_filters_btn):
		_filters_btn.visible = on
		if not on:
			_filters_btn.set_pressed_no_signal(false)
	if _filter_bar != null and is_instance_valid(_filter_bar):
		_filter_bar.visible = not on

## Escape BBCode brackets in user-supplied content.
static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")


## The searchable words of a line: the BBCode colour tags removed, the rest
## kept. Searching "color" or "ff" used to match every coloured line because
## the raw hex tag sat inside entry.text.
static func _searchable(text: String) -> String:
	var out := text
	while true:
		var a := out.find("[color=")
		if a < 0:
			break
		var b := out.find("]", a)
		if b < 0:
			break
		out = out.substr(0, a) + out.substr(b + 1)
	return out.replace("[/color]", "").to_lower()


## The SPOKEN form of a log line: BBCode tags removed, text kept. This is the
## accessibility_name only -- the RichTextLabel still draws the styled line.
## The entries the log HOLDS. A gate reads it to prove a filtered type is
## stored and not lost.
func get_entry_count_of(entry_type: int) -> int:
	var count := 0
	for entry in _entries:
		if int(entry.get("type", -1)) == entry_type:
			count += 1
	return count


static func _spoken(text: String) -> String:
	var out := ""
	var depth := 0
	for c in text:
		if c == "[":
			depth += 1
			continue
		if c == "]" and depth > 0:
			depth -= 1
			continue
		if depth == 0:
			out += c
	return out.strip_edges()

## The filter vocabulary: the chip word and the row kind it gates. It is the
## ONE list -- the bar, the filter state and the gate all read it.
static func _filter_specs() -> Array:
	return [
		{"name": "Damage", "entry_type": EntryType.DAMAGE},
		{"name": "Healing", "entry_type": EntryType.HEAL},
		{"name": "System", "entry_type": EntryType.SYSTEM},
		{"name": "Loot", "entry_type": EntryType.LOOT},
		{"name": "Quest", "entry_type": EntryType.QUEST},
		{"name": "Achievement", "entry_type": EntryType.ACHIEVEMENT},
		{"name": "Guild", "entry_type": EntryType.GUILD},
		{"name": "Trade", "entry_type": EntryType.TRADE},
	]

## A chip sizes to its word. The parameter is `label_text`, not `name`: `name`
## is the Node's own property, and shadowing it set the BUTTON's node name to
## its caption.
func _create_filter_button(label_text: String, entry_type: int, color: Color) -> void:
	var btn := Button.new()
	btn.name = "Filter%s" % label_text
	btn.text = label_text
	btn.toggle_mode = true
	btn.button_pressed = true
	btn.custom_minimum_size = Vector2(0, _tap_floor())
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	# The chip's own colour is its kind's row colour; ON fills the plate with
	# the same colour, so a chip that hides its kind reads as a dim chip and
	# a chip that shows it as a lit one.
	UIStyles.apply_overlay_button(btn, color, 1, "sm", "xs")
	btn.add_theme_color_override("font_color", color)
	btn.add_theme_color_override("font_hover_color", UIStyles.COLORS.text_primary)
	btn.add_theme_color_override("font_pressed_color", UIStyles.COLORS.text_primary)
	btn.add_theme_color_override("font_hover_pressed_color", UIStyles.COLORS.text_primary)
	# Two "Guild" / two "Trade" controls can be on screen at once (the chat
	# channel selector owns the same two words), so the chip says what it does.
	var spoken := "Show %s messages" % label_text.to_lower()
	btn.tooltip_text = spoken
	if "accessibility_name" in btn:
		btn.set("accessibility_name", spoken)
	btn.toggled.connect(_on_filter_toggled.bind(entry_type))
	_filter_bar.add_child(btn)
	_filter_buttons[entry_type] = btn

## ============================================================================
## ROW COLOUR LAW
## ============================================================================

## The palette key a row is written in. Two damage directions are two keys;
## a critical is a third. Every key is checked against the palette by the gate,
## because a missing Dictionary key is a RUNTIME ERROR, not a null.
static func row_key(entry_type: int, inbound: bool = false, critical: bool = false) -> String:
	match entry_type:
		EntryType.DAMAGE:
			if critical:
				return "caution"
			return "error" if inbound else "text_primary"
		EntryType.HEAL:
			return "success"
		EntryType.SYSTEM:
			return "info"
		EntryType.LOOT:
			return "text_gold"
		EntryType.QUEST:
			return "accent_green"
		EntryType.GUILD:
			return "accent"
		EntryType.TRADE:
			return "points_available"
	return "text_primary"


## The colour a row is drawn in. Achievements read from the tier palette
## (GameTier via UIStyles.RARITY_COLORS), which is the one owner of a tier
## colour -- not a hand-picked gold.
static func row_color(entry_type: int, inbound: bool = false, critical: bool = false) -> Color:
	if entry_type == EntryType.ACHIEVEMENT:
		return UIStyles.RARITY_COLORS.legendary
	return UIStyles.COLORS[row_key(entry_type, inbound, critical)]


func _on_filter_toggled(pressed: bool, entry_type: int) -> void:
	match entry_type:
		EntryType.DAMAGE: _show_damage = pressed
		EntryType.HEAL: _show_healing = pressed
		EntryType.SYSTEM: _show_system = pressed
		EntryType.LOOT: _show_loot = pressed
		EntryType.QUEST: _show_quest = pressed
		EntryType.ACHIEVEMENT: _show_achievement = pressed
		EntryType.GUILD: _show_guild = pressed
		EntryType.TRADE: _show_trade = pressed
	_refresh_display()

func _on_search_changed(text: String) -> void:
	_search_filter = text.to_lower()
	_refresh_display()

## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> CombatLog:
	return instance

## A blow that LANDS. `inbound` says which way it went. Left unset, the log
## resolves the direction from the local player's own name, so a caller that
## only knows the two names (CombatFeedbackBridge hands over `attacker` and
## `target`) still gets the right row: a blow the hero TOOK is red and reads
## "You take", a blow the hero DEALT is white and names the attacker.
func log_damage(target: String, amount: int, damage_type: String = "Physical",
		attacker: String = "", inbound: bool = false) -> void:
	var taken: bool = inbound or _is_local_name(target)
	var color: String = row_color(EntryType.DAMAGE, taken, false).to_html()
	var text: String
	if taken:
		var from_text := "" if attacker.is_empty() else " from %s" % _esc(attacker)
		text = "[color=%s]You take %d %s damage%s[/color]" % [color, amount, _esc(damage_type), from_text]
	elif attacker.is_empty():
		text = "[color=%s]%s took %d %s damage[/color]" % [color, _esc(target), amount, _esc(damage_type)]
	else:
		text = "[color=%s]%s hits %s for %d %s damage[/color]" % [color, _esc(attacker), _esc(target), amount, _esc(damage_type)]
	_add_entry(text, EntryType.DAMAGE)


## The inbound half, named, for a caller that knows the direction without
## having a target name at all.
func log_damage_taken(attacker: String, amount: int, damage_type: String = "Physical") -> void:
	log_damage("", amount, damage_type, attacker, true)

func log_critical(target: String, amount: int) -> void:
	var color: String = row_color(EntryType.DAMAGE, false, true).to_html()
	var text := "[color=%s][CRITICAL] %s took %d damage![/color]" % [color, _esc(target), amount]
	_add_entry(text, EntryType.DAMAGE)

func log_miss(target: String) -> void:
	var color: String = UIStyles.COLORS.text_secondary.to_html()
	var text := "[color=%s]Attack missed %s[/color]" % [color, _esc(target)]
	_add_entry(text, EntryType.DAMAGE)

func log_heal(target: String, amount: int, source: String = "") -> void:
	var color: String = row_color(EntryType.HEAL).to_html()
	var src_text := " from %s" % _esc(source) if not source.is_empty() else ""
	var text := "[color=%s]%s healed%s for %d[/color]" % [color, _esc(target), src_text, amount]
	_add_entry(text, EntryType.HEAL)

func log_system(message: String) -> void:
	var color: String = row_color(EntryType.SYSTEM).to_html()
	var text := "[color=%s]%s[/color]" % [color, _esc(message)]
	_add_entry(text, EntryType.SYSTEM)

func log_loot(item_name: String, quantity: int = 1) -> void:
	var color: String = row_color(EntryType.LOOT).to_html()
	var qty_text := " x%d" % quantity if quantity > 1 else ""
	var text := "[color=%s]Looted: %s%s[/color]" % [color, _esc(item_name), qty_text]
	_add_entry(text, EntryType.LOOT)

func log_quest(message: String) -> void:
	var color: String = row_color(EntryType.QUEST).to_html()
	var text := "[color=%s][Quest] %s[/color]" % [color, _esc(message)]
	_add_entry(text, EntryType.QUEST)

func log_achievement(name: String) -> void:
	var color: String = row_color(EntryType.ACHIEVEMENT).to_html()
	var text := "[color=%s][Achievement] %s[/color]" % [color, _esc(name)]
	_add_entry(text, EntryType.ACHIEVEMENT)
	_show_achievement_popup(name)

func log_guild(message: String) -> void:
	var color: String = row_color(EntryType.GUILD).to_html()
	var text := "[color=%s][Guild] %s[/color]" % [color, _esc(message)]
	_add_entry(text, EntryType.GUILD)

func log_trade(message: String) -> void:
	var color: String = row_color(EntryType.TRADE).to_html()
	var text := "[color=%s][Trade] %s[/color]" % [color, _esc(message)]
	_add_entry(text, EntryType.TRADE)


## Is this name the local player's own? The ONE owner of that answer is
## PlayerManager; a bare boot has no such service, and then nothing is local.
func _is_local_name(candidate: String) -> bool:
	if candidate.strip_edges().is_empty():
		return false
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null or not pm.has_method("get_local_player"):
		return false
	var local = pm.get_local_player()
	if local == null or not ("display_name" in local):
		return false
	var local_name := str(local.display_name)
	return not local_name.is_empty() and local_name.to_lower() == candidate.to_lower()

func clear() -> void:
	_entries.clear()
	if _rich_label:
		_rich_label.clear()
		_placeholder_drawn = false
		_draw_placeholder()
		# A cleared log has nothing to say: a stale live name would repeat the
		# last hit on every focus of the region.
		if "accessibility_name" in _rich_label:
			_rich_label.set("accessibility_name", "Combat log")


func get_message_count() -> int:
	return _entries.size()


func has_placeholder() -> bool:
	return _placeholder_drawn

func add_message(text: String, entry_type: int = EntryType.SYSTEM) -> void:
	_add_entry(text, entry_type)



## ============================================================================
## PRIVATE
## ============================================================================

## One new line is one append, not a rebuild. Re-parsing the whole history
## (up to _max_entries BBCode lines) on every hit cost ~1.8 ms a line on
## desktop, every damage event in view. A full rebuild is only for a filter
## or search change. Each entry remembers how many paragraphs it drew
## ("paras"), so trimming a one-line entry drops exactly its own line.
##
## A multi-line entry cannot be trimmed that way: its colour tag spans the
## newline ("[color=..]a\nb[/color]", e.g. ChatService command output via
## log_system), and remove_paragraph(0) leaves the tag's tail behind as an
## empty paragraph at the top, one per trim, without bound. Trimming such an
## entry rebuilds the log instead; it is rare (one rebuild per multi-line
## entry, when it ages out), and every other trim keeps the fast path.
func _add_entry(text: String, entry_type: int) -> void:
	var entry := {
	"text": text,
	"type": entry_type,
	"time": Time.get_unix_time_from_system()
	}
	# Was the player at the newest line BEFORE this one arrived? Read it first:
	# after the append the bar's max has already moved and every line reads as
	# "not at the bottom".
	var follow := _at_bottom()
	_entries.append(entry)

	# Trim old entries. no_invalidate: the remaining lines keep their shaped
	# caches and only shift up; invalidating re-shaped all of them per hit.
	var rebuild := false
	while _entries.size() > _max_entries:
		var old: Dictionary = _entries.pop_front()
		var paras := int(old.get("paras", 0))
		if paras > 1:
			rebuild = true
		elif paras == 1 and not rebuild:
			_rich_label.remove_paragraph(0, true)

	# The placeholder is one plain paragraph this panel drew for itself, so it
	# leaves by remove_paragraph -- NOT by a rebuild. A rebuild here would have
	# broken the incremental contract (one extra _refresh_display on the first
	# line of every log).
	if _placeholder_drawn:
		_rich_label.remove_paragraph(0, true)
		_placeholder_drawn = false

	# Update display (the rebuild already draws the new entry).
	if rebuild:
		_refresh_display()
	else:
		_append_display(entry)
		if _rich_label.get_paragraph_count() == 0:
			_draw_placeholder()

	if follow:
		_request_follow()

	# The live region speaks the newest line, not the whole history. Spoken
	# text is stripped of BBCode: the tags colour the DRAWN line, and round 59's
	# fold heard "[color=#..." read aloud verbatim by the reader.
	if _rich_label != null and "accessibility_name" in _rich_label:
		_rich_label.set("accessibility_name", _spoken(text))

func _refresh_display() -> void:
	_rich_label.clear()
	_placeholder_drawn = false
	var drawn := 0
	for entry in _entries:
		if not _entry_shown(entry):
			# A hidden entry drew no paragraph, so a later trim must not try to
			# remove one.
			entry["paras"] = 0
			continue
		_append_display(entry)
		drawn += 1
	if drawn == 0:
		_draw_placeholder()


## What the empty state says: the fresh-log line when the history is empty,
## and a "no match" hint when entries exist but a filter or the search hides
## them all. Pure state, so the incremental path and a full rebuild agree.
func _placeholder_text() -> String:
	return PLACEHOLDER_TEXT if _entries.is_empty() else NO_MATCH_TEXT

## The empty state. It is not an entry: it never enters the history, it never
## counts in get_message_count(), and a filter cannot hide it.
func _draw_placeholder() -> void:
	var color: String = UIStyles.COLORS.text_secondary.to_html()
	_rich_label.append_text("[color=%s]%s[/color]\n" % [color, _placeholder_text()])
	_placeholder_drawn = true


## Is the viewer already at the newest line? A ScrollContainer whose bar has no
## range yet (a boot, a test) answers yes: there is nothing to be reading.
func _at_bottom() -> bool:
	if _scroll == null or not is_instance_valid(_scroll):
		return true
	var bar := _scroll.get_v_scroll_bar()
	if bar == null:
		return true
	var lowest := int(bar.max_value - bar.page)
	return _scroll.scroll_vertical >= lowest - 2


## Layout is one frame behind an append: at the moment a deferred push runs,
## the bar's range still describes the PREVIOUS content, so a single deferral
## left the newest line below the fold (measured: 60 lines, scroll 0 of 1380).
## The request stays armed until the bar has a real range and the container
## rests on it, with a frame budget so a log that fits its panel stops asking.
const FOLLOW_FRAME_BUDGET := 12

func _request_follow() -> void:
	_follow_pending = true
	_follow_frames = FOLLOW_FRAME_BUDGET
	_follow_last_max = -1.0
	set_process(true)


## True only when the bar has a measurable range AND the view is on it. The
## pre-append decision uses `_at_bottom()`, which answers yes when there is no
## range at all (a boot, a test); this one is the process loop's test.
func _rests_at_bottom() -> bool:
	if _scroll == null or not is_instance_valid(_scroll):
		return true
	var bar := _scroll.get_v_scroll_bar()
	if bar == null:
		return true
	if bar.max_value <= bar.page:
		return false
	return _scroll.scroll_vertical >= int(bar.max_value - bar.page) - 2


## Push EVERY pending frame, then stop once the range has stopped growing and
## the view rests on it. Stopping on the first "rests at bottom" read was one
## frame early: the new line's height is not in the bar yet, so the loop quit
## just before the content it was following arrived.
func _process(_delta: float) -> void:
	if not _follow_pending:
		set_process(false)
		return
	_follow_frames -= 1
	var bar := _scroll.get_v_scroll_bar() if _scroll != null and is_instance_valid(_scroll) else null
	if bar == null:
		_follow_pending = false
		set_process(false)
		return
	if bar.max_value > bar.page:
		_scroll.scroll_vertical = int(bar.max_value)
		if is_equal_approx(bar.max_value, _follow_last_max) and _rests_at_bottom():
			_follow_pending = false
			set_process(false)
			return
	_follow_last_max = bar.max_value
	if _follow_frames <= 0:
		_follow_pending = false
		set_process(false)

func _entry_shown(entry: Dictionary) -> bool:
	# Filter by type
	var show := true
	match entry.type:
		EntryType.DAMAGE: show = _show_damage
		EntryType.HEAL: show = _show_healing
		EntryType.SYSTEM: show = _show_system
		EntryType.LOOT: show = _show_loot
		EntryType.QUEST: show = _show_quest
		EntryType.ACHIEVEMENT: show = _show_achievement
		EntryType.GUILD: show = _show_guild
		EntryType.TRADE: show = _show_trade

	if not show:
		return false

	# Filter by search text, against the words a player reads (no BBCode tags).
	if _search_filter != "" and _search_filter not in _searchable(str(entry.text)):
		return false
	return true

func _append_display(entry: Dictionary) -> void:
	entry["paras"] = 0
	if not _entry_shown(entry):
		return
	var timestamp := _get_timestamp_for(entry.time)
	# The stamp is metadata: muted ink, so the line's own row colour leads.
	var stamp_color: String = UIStyles.COLORS.text_secondary.to_html()
	var text := "[color=%s][%s][/color] %s" % [stamp_color, timestamp, entry.text]
	var before := _rich_label.get_paragraph_count()
	_rich_label.append_text(text + "\n")
	entry["paras"] = _rich_label.get_paragraph_count() - before

func _get_timestamp() -> String:
	var time_dict := Time.get_time_dict_from_system()
	return "%02d:%02d:%02d" % [time_dict.hour, time_dict.minute, time_dict.second]

func _get_timestamp_for(unix_time: float) -> String:
	var time_dict := Time.get_datetime_dict_from_unix_time(unix_time)
	return "%02d:%02d:%02d" % [time_dict.hour, time_dict.minute, time_dict.second]

func _show_achievement_popup(name: String) -> void:
	if not _popup_container:
		_init_popup_container()
	var popup := _create_popup(name)
	_popup_container.add_child(popup)
	_popup_queue.append(popup)
	if not _popup_active:
		_display_next_popup()

func _init_popup_container() -> void:
	_popup_container = HBoxContainer.new()
	_popup_container.name = "PopupContainer"
	_popup_container.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_popup_container.offset_left = -320
	_popup_container.offset_top = _POPUP_OFFSET_Y
	_popup_container.offset_right = -10
	_popup_container.offset_bottom = _POPUP_OFFSET_Y + 200
	_popup_container.alignment = BoxContainer.ALIGNMENT_END
	_popup_container.z_index = 1000
	get_tree().get_root().add_child(_popup_container)

func _create_popup(achievement_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 50)
	# The plate is the palette's raised surface, not a hand-mixed brown.
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.surface_raised, row_color(EntryType.ACHIEVEMENT), 2, "md", "sm"))

	var hbox := HBoxContainer.new()
	panel.add_child(hbox)

	var icon := Label.new()
	icon.text = "[A]"
	icon.add_theme_font_size_override("font_size", UIStyles.font_rung("title"))
	icon.add_theme_color_override("font_color", row_color(EntryType.ACHIEVEMENT))
	hbox.add_child(icon)

	var label := Label.new()
	label.text = achievement_name
	label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(label)

	# Start off-screen (translated right by 310px)
	var tw := UIStyles.create_accessible_tween(self, 0.4)
	tw.tween_property(panel, "offset_left", 0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return panel

func _display_next_popup() -> void:
	if _popup_queue.is_empty():
		_popup_active = false
		return
	_popup_active = true
	var popup: PanelContainer = _popup_queue.pop_front()
	if not is_instance_valid(popup) or not is_instance_valid(_popup_container):
		_display_next_popup()
		return
	# Hold then slide out
	var slide_out := func() -> void:
		if not is_instance_valid(popup):
			_display_next_popup()
			return
		var tw := UIStyles.create_accessible_tween(popup, 0.35)
		tw.tween_property(popup, "offset_left", 310, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(_display_next_popup)
		tw.tween_callback(popup.queue_free)
	# ui-motion-exempt: dwell before the slide-out, not motion
	var hold := popup.create_tween()
	hold.tween_callback(slide_out).set_delay(_POPUP_DURATION)

func set_show_damage(show: bool) -> void:
	_show_damage = show
	if _filter_buttons.has(EntryType.DAMAGE):
		_filter_buttons[EntryType.DAMAGE].button_pressed = show

func set_show_healing(show: bool) -> void:
	_show_healing = show
	if _filter_buttons.has(EntryType.HEAL):
		_filter_buttons[EntryType.HEAL].button_pressed = show

func set_show_system(show: bool) -> void:
	_show_system = show
	if _filter_buttons.has(EntryType.SYSTEM):
		_filter_buttons[EntryType.SYSTEM].button_pressed = show

func set_show_loot(show: bool) -> void:
	_show_loot = show
	if _filter_buttons.has(EntryType.LOOT):
		_filter_buttons[EntryType.LOOT].button_pressed = show

func set_show_quest(show: bool) -> void:
	_show_quest = show
	if _filter_buttons.has(EntryType.QUEST):
		_filter_buttons[EntryType.QUEST].button_pressed = show

func set_show_achievement(show: bool) -> void:
	_show_achievement = show
	if _filter_buttons.has(EntryType.ACHIEVEMENT):
		_filter_buttons[EntryType.ACHIEVEMENT].button_pressed = show

func set_show_guild(show: bool) -> void:
	_show_guild = show
	if _filter_buttons.has(EntryType.GUILD):
		_filter_buttons[EntryType.GUILD].button_pressed = show

func set_show_trade(show: bool) -> void:
	_show_trade = show
	if _filter_buttons.has(EntryType.TRADE):
		_filter_buttons[EntryType.TRADE].button_pressed = show
