## QuestUI - the quest journal panel plus the always-on quest tracker.
extends "res://ui/components/ui_panel.gd"
class_name QuestUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const QuestData = preload("res://core/schemas/quest_data.gd")
const QuestMapPins = preload("res://core/world/quest_map_pins.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")

## The safe icon every quest row and detail falls back to when its authored
## icon_path is missing, empty or unloadable. A real quest icon, not a grey
## tile: a broken path must still read as a quest, never break the panel.
const DEFAULT_QUEST_ICON: String = "res://icons/quests/waypoint.png"


## Resolve a quest icon_path with a safe default. Never null: try_icon first,
## then the default quest icon, then IconResolver's shared placeholder.
static func quest_icon_texture(path: String) -> Texture2D:
	var tex := IconResolver.try_icon(path)
	if tex != null:
		return tex
	tex = IconResolver.try_icon(DEFAULT_QUEST_ICON)
	if tex != null:
		return tex
	return IconResolver.get_icon_for_path("")


func _quest_icon(quest_id: String) -> Texture2D:
	var data: QuestData = _load_quest_data(quest_id)
	return quest_icon_texture(str(data.icon_path) if data != null else "")

## Authored floors in canvas units. The DRAWN size of either is
## `max(authored, UIStyles.tap_floor())`: a canvas number alone is 25-29 px on
## an 800x450 glass, under the 44 px a finger needs (round 108 frames).
const TAB_MIN: float = 36.0
const QUEST_ROW_MIN: float = 40.0
func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _local_entity_id() -> String:
	var pm := _pm()
	return str(pm.local_player.entity_id) if pm and pm.local_player else ""


## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _questservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("QuestService")) if tree and tree.root else null

## Catalog lookup for a quest the player has not accepted yet (the AVAILABLE
## tab). DataService is resolved at runtime so --script receipts stay safe.
func _data_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null

func _load_quest_data(quest_id: String):
	var ds = _data_service()
	return ds.get_quest(quest_id) if ds and ds.has_method("get_quest") else null

## An item's own name, for the reward row. The id is the fallback, never a
## crash: a reward that names an item the catalog does not carry still reads.
func _item_name(item_id: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var ds = tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null
	if ds != null and ds.has_method("get_item"):
		var item = ds.get_item(item_id)
		if item != null and "display_name" in item and not str(item.display_name).is_empty():
			return str(item.display_name)
	return item_id

## QuestUI - Quest journal panel
## Shows active quests, objectives, and quest log

## Tab definitions
enum Tab { ACTIVE, COMPLETE, AVAILABLE }
var _current_tab: Tab = Tab.ACTIVE

## TWO MODES, ONE SCRIPT. JOURNAL is the panel the keybind opens (MenuManager
## builds it as "QuestUI"). TRACKER is the always-on corner readout the HUD
## scene mounts as "QuestTracker". Before this the HUD scene mounted a SECOND
## journal: UIPanel._ready hides every panel, so that copy was permanently
## invisible -- its tab row never showed, a player never saw an objective tick
## without pressing J, and every quest broadcast did the journal's list work
## twice. The mode is set BEFORE _ready (the scene sets it), because the build
## branches on it.
enum Mode { JOURNAL, TRACKER }
var mode: Mode = Mode.JOURNAL

## Tracker labels (null in JOURNAL mode).
var _tracker_title: Label
## A plain Label, not a RichTextLabel: a `fit_content` RichTextLabel answered a
## minimum height equal to its own CURRENT height while its shape was dirty,
## so the panel's minimum grew to the column and the panel could never shrink
## back (measured on a real 800x450 frame: a two-line readout was 358 px tall
## in a 298 px box). A Label's minimum is its wrapped text, honestly.
var _tracker_body: Label
## The FULL objective lines the readout was handed. The body shows what fits
## the box the law gives it; the rest are counted in one spoken line (see
## _render_tracker_body). Tracker-only.
var _tracker_lines: Array[String] = []
## One cached BBCode pattern for the plain readout (compiled once, never per
## objective: this face refreshes on every quest broadcast).
static var _markup_re: RegEx = null
## Re-entry guard: `_fit_tracker_panel` sets the panel's size, which emits the
## panel's own `resized`, which must not call the fit again.
var _fitting_panel: bool = false

## Components
var _tab_bar: HBoxContainer
var _quest_list: VBoxContainer
var _quest_detail: VBoxContainer
## The two column scrollers, kept so an EMPTY column can fill its viewport (see
## `_sync_column_fill`). A ScrollContainer sizes its child to the child's minimum,
## so the empty card's expand spacers had nothing to expand into.
var _list_scroll: ScrollContainer
var _detail_scroll: ScrollContainer
var _detail_empty := true
## AN EMPTY COLUMN HAS NO SCROLL, so its card is a SIBLING of the scroller (see
## `_sync_column_fill`), never a child of it.
var _list_empty_host: VBoxContainer
var _detail_empty_host: VBoxContainer
var _selected_quest: String = ""
var _tab_buttons: Array = []
## One group for the journal rows, so the row a player picked stays lit.
## Before this a click filled the detail column but every row looked the
## same -- the list gave no sign of which quest was on the right.
var _quest_group: ButtonGroup = null
## The detail column's action buttons (Accept / Turn In / Abandon). They are
## rebuilt with every detail repaint, so they are tracked here and re-read the
## live tap floor on every open and window resize.
var _action_buttons: Array = []

## True when the list column holds at least one row a player can pick. The
## detail column's empty card says "Select a quest -- pick one on the left",
## which is a lie while the list itself says "No hero loaded" or "No quests":
## the journal told a new player to pick from a column with nothing in it, and
## drew two empty states arguing on one screen. One empty state at a time.
var _list_selectable: bool = false

## One action button for the quest detail: the theme variation paints it, the
## focus ring is the shared one, and its height is the live finger floor. The
## buttons used to lean on the theme's 36 px minimum and sat under the 44 px
## floor on a 1280x720 glass.
func _action_floor() -> float:
	return maxf(TAB_MIN, UIStyles.tap_floor())

func _make_action_button(text: String, variation: String, on_pressed: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.theme_type_variation = variation
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size.y = _action_floor()
	btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	btn.pressed.connect(on_pressed)
	_action_buttons.append(btn)
	return btn

func _ready() -> void:
	if mode == Mode.TRACKER:
		_ready_tracker()
		return
	super._ready()
	set_title("Quest Journal")
	set_panel_size(Vector2(500, 450))
	# The hook runs AFTER the build (the base's pass built the content in
	# super._ready()). It used to run before the build, so the tab row and both
	# columns did not exist yet and the pass would have named nothing -- the
	# achievement panel's bug, in a second panel.
	_setup_accessibility()
	_connect_signals()

## The corner readout. It is NOT a panel: no scrim, no title row, no close X,
## and it never opens or closes -- a player cannot dismiss the thing that tells
## them what they are doing. Everything else (the one quest read path, the four
## service signals) is the journal's.
func _ready_tracker() -> void:
	super._ready()
	# The readout is PLACED BY HudLayout: the solved box IS its rect. The panel
	# used to be a PRESET_CENTER child with a 320x88 minimum inside a 330 px
	# box, so it sat 96 px below the box's top (measured at 1280x720) and came
	# out 2 px wider than the box -- the readout drifted into the world instead
	# of starting under the map, and at a short window it floated mid-column.
	# It is now top-left, as wide as the box, and no taller than its content.
	var panel := get_panel()
	if panel != null:
		panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
		panel.custom_minimum_size = Vector2.ZERO
		# The PANEL's own rect change is a door too: a base panel that a boot
		# wave or a scene override grew back to its CENTER/400x500 state healed
		# only on the readout's next refresh, so a live 800x450 frame showed a
		# tall panel floating above its box (round 36's `lane36-quest-first-
		# frame.png`). The fit now answers every rect change, its own included.
		if not panel.resized.is_connected(_fit_tracker_panel):
			panel.resized.connect(_fit_tracker_panel)
	# BOTH rect changes re-fit: HudLayout moves the readout without resizing it
	# (the authored box and the solved box are both 330x298), so a `resized`
	# hook alone never fires and the panel kept the minimum it measured before
	# it had a width.
	if not resized.is_connected(_fit_tracker_panel):
		resized.connect(_fit_tracker_panel)
	if not item_rect_changed.is_connected(_fit_tracker_panel):
		item_rect_changed.connect(_fit_tracker_panel)
	visible = true
	_connect_signals()
	# Applied once here too: a hero with no quest service never refreshes, and
	# an anchor change alone leaves the base panel's CENTER offsets behind.
	_fit_tracker_panel()
	# The base's a11y pass describes a MENU ("Escape to close"). A tracker
	# cannot be closed, so its own description says what it is instead.
	_apply_tracker_accessibility()

## A tracker with no scrim: UIPanel's overlay is a full-rect click catcher that
## exists to dismiss a menu. Over a live world it would swallow every click.
func _setup_overlay() -> void:
	if mode == Mode.TRACKER:
		return
	super._setup_overlay()

## A tracker has no header: the standard pass would give it a title and a close
## button, and a close button on a tracker means "hide the only thing that says
## what your quest is", with no door to bring it back.
func _setup_standard_header() -> void:
	if mode == Mode.TRACKER:
		return
	super._setup_standard_header()

## The readout's two lines, always visible while a quest is in progress. A
## blank tracker is indistinguishable from a broken one, so every empty state
## names itself.
func _setup_tracker_content() -> void:
	var main := add_content_to_panel(get_panel()) if get_panel() != null else null
	if main == null:
		return
	_tracker_title = Label.new()
	_tracker_title.name = "TrackerTitle"
	_tracker_title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_tracker_title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	# A Label draws its whole text even when it is wider than its box. The
	# readout sits in the HUD's top-right column, so a long quest name painted
	# PAST the panel and off the frame edge with nothing to say it was cut.
	# An explicit ellipsis is the one truncation a reader can see.
	_tracker_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	main.add_child(_tracker_title)
	_tracker_body = Label.new()
	_tracker_body.name = "TrackerObjectives"
	_tracker_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tracker_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_tracker_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Width BEFORE the first layout: a wrapped Label measured at width 1 wraps
	# every word, and that inflated minimum is cached and never shrinks.
	_tracker_body.custom_minimum_size = Vector2(maxf(0.0, size.x), 0.0)
	main.add_child(_tracker_body)
	# One honest line of room until the first refresh speaks.
	_tracker_body.custom_minimum_size.y = _tracker_line_height()
	_fit_tracker_panel()

## The one answer the readout renders, so a test and the label read the same
## door. Empty states are text, never an empty string.
func tracker_view(player_id: String) -> Dictionary:
	if _questservice() == null:
		return {"title": "Quests", "body": "No quest service"}
	if player_id == "":
		return {"title": "Quests", "body": "No hero loaded"}
	var active: Array = _questservice().get_active_quests(player_id)
	if active.is_empty():
		return {"title": "Quests", "body": "No quest tracked"}
	var quest_id := _tracked_quest_id(active)
	var data = _load_quest_data(quest_id)
	var title: String = strip_markup(str(data.display_name)) if data != null else quest_id
	var lines: Array = []
	for line in _questservice().get_quest_objectives_text(player_id, quest_id):
		# The service colours an objective for the RICH journal. The readout is a
		# plain Label (a RichTextLabel's minimum was the stretch bug), so a tag
		# that reaches it is printed as text: a real 800x450 frame read
		# "[color=ffffffff]Talk to Village Elder[/color]" on the tracker.
		lines.append("- %s" % strip_markup(str(line)))
	return {"title": title, "body": "\n".join(lines)}

## BBCode colour/style tags are the JOURNAL's business. One strip, cached
## pattern, and only the tags the objective copy actually uses -- a bracket the
## author wrote on purpose ("[Daily]") is not markup and stays.
static func strip_markup(text: String) -> String:
	if text.find("[") < 0:
		return text
	if _markup_re == null:
		_markup_re = RegEx.new()
		_markup_re.compile("\\[/?(?:color|font|b|i|u|s)(?:=[^\\]]*)?\\]")
	return _markup_re.sub(text, "", true)

## WHICH quest the readout follows: the most important one in progress, with
## importance read from the quest record (Main 0, Side 1, Daily 2, ...), not
## from the order the service happens to keep. The old first-in-list rule showed
## the boot-granted daily while the hero was ten wolves into the hunt.
func _tracked_quest_id(active: Array) -> String:
	var best := ""
	var best_rank := 99
	for quest in active:
		var quest_id := str(quest.get("id", "")) if quest is Dictionary else str(quest)
		if quest_id == "":
			continue
		var data = _load_quest_data(quest_id)
		var rank: int = int(data.quest_type) if data != null else 99
		if best == "" or rank < best_rank:
			best = quest_id
			best_rank = rank
	return best

func _refresh_tracker() -> void:
	if _tracker_title == null or _tracker_body == null:
		return
	var view := tracker_view(_local_entity_id())
	_tracker_title.text = str(view.get("title", "Quests"))
	_tracker_lines = []
	for line in str(view.get("body", "")).split("\n"):
		_tracker_lines.append(str(line))
	_render_tracker_body()


## What the readout actually needs, added up from its own parts: the panel's
## theme padding, the title's one line, the separation between them, and the
## body's line count times one measured line. A Control's cached minimum is
## NOT used here: it can be one layout behind (measured: 105 px of content in
## an 82 px panel for one frame) and a wrapped control's minimum depends on the
## width it has not been given yet.
func _panel_min_height() -> float:
	var panel := get_panel()
	if panel == null:
		return 0.0
	var total: float = 0.0
	var sb: StyleBox = panel.get_theme_stylebox("panel")
	if sb != null:
		total += sb.get_content_margin(SIDE_TOP) + sb.get_content_margin(SIDE_BOTTOM)
	var sep: float = 0.0
	var main := panel.get_node_or_null("Main")
	if main is Container:
		sep = float((main as Container).get_theme_constant("separation"))
		total += sep * float(maxi(0, main.get_child_count() - 1))
	if _tracker_title != null and is_instance_valid(_tracker_title):
		total += _tracker_title.get_minimum_size().y
	if _tracker_body != null and is_instance_valid(_tracker_body):
		total += _tracker_body.custom_minimum_size.y
	return total


## The solved box is the LAW; the panel answers inside it. Anchors, not a
## copied size: TOP_WIDE makes the panel exactly as wide as the box and lets
## its own content decide the height, which a Control clamps to its minimum.
## Height is bounded by the render loop, not by a squeeze that a container
## ignores -- which is what left the panel 404 px tall in a 298 px box.
func _fit_tracker_panel() -> void:
	var panel := get_panel()
	if panel == null:
		return
	if _fitting_panel:
		return
	_fitting_panel = true
	panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 0.0
	panel.offset_bottom = 0.0
	# A PanelContainer lays its content out at the box's own width only when
	# that width is its MINIMUM (measured: a 330 px panel gave its VBox 79 px).
	# The width is the law's answer, so it is the panel's minimum too, and the
	# sort is queued because a minimum-size change alone does not re-flow a
	# container whose anchor width did not change.
	panel.custom_minimum_size = Vector2(maxf(0.0, size.x), 0.0)
	# The body wraps at the box's inner width, read off the panel's own style
	# (a padding literal here would be a second source for the theme's rung).
	if _tracker_body != null and size.x > 0.0:
		var sb: StyleBox = panel.get_theme_stylebox("panel")
		var pad: float = 0.0
		if sb != null:
			pad = sb.get_content_margin(SIDE_LEFT) + sb.get_content_margin(SIDE_RIGHT)
		# X only: the WIDTH is the box's business. The HEIGHT is set from the
		# line count in _render_tracker_body, because a wrapped Label asked for
		# its minimum at width 0 wraps every word and reports the whole column.
		_tracker_body.custom_minimum_size.x = maxf(0.0, size.x - pad)
	# THE HEIGHT IS THE CONTENT'S. A Control keeps a stale size when its own
	# minimum shrinks (a minimum change never shrinks a rect that a container
	# already grew), so the panel is SNAPPED to the content law here -- width
	# from the box, height from the padding, title and wrapped lines -- and
	# capped by the room the box has. Without this the readout stayed 358 px
	# tall with two lines in it, all the way down to an 800x450 frame's bottom.
	var want_h: float = _panel_min_height()
	var cap_h: float = size.y
	if cap_h > 0.0:
		want_h = minf(want_h, cap_h)
	panel.size = Vector2(maxf(0.0, size.x), maxf(0.0, want_h))
	panel.queue_sort()
	_fitting_panel = false


## Room is MEASURED, not guessed: drop objective lines until the panel's own
## minimum height fits the box (or one line is left). The dropped count is one
## spoken line, so a trimmed readout is never a dead end -- the journal (J)
## still carries every objective, and the a11y text always carries the whole
## list.
func _render_tracker_body() -> void:
	if _tracker_body == null:
		return
	var shown: Array[String] = []
	for raw in _tracker_lines:
		# The render door strips too: a line set by any caller (not only
		# `tracker_view`) must still be plain -- the label cannot parse BBCode.
		shown.append(strip_markup(str(raw)))
	var hidden: int = 0
	while true:
		var text: String = "\n".join(shown)
		if hidden > 0:
			text += "\n+%d more - open the journal (J)" % hidden
		_tracker_body.text = text
		# The height is the LINE COUNT times one line, measured off the label's
		# own font. Asking a wrapped control for its minimum is circular (its
		# answer depends on the width it has not been given yet), and that loop
		# is exactly what made a two-line readout fill the column.
		_tracker_body.custom_minimum_size.y = float(_tracker_lines_shown(shown, hidden)) * _tracker_line_height()
		_tracker_body.update_minimum_size()
		_fit_tracker_panel()
		if shown.size() <= 1 or size.y <= 0.0 or _panel_min_height() <= size.y + 0.5:
			break
		shown.remove_at(shown.size() - 1)
		hidden += 1
	_apply_tracker_accessibility()


## How many rows the label will draw for this trim state.
func _tracker_lines_shown(shown: Array[String], hidden: int) -> int:
	return maxi(1, shown.size() + (1 if hidden > 0 else 0))


## One text line, measured off the label's own font -- never a guessed pixel.
func _tracker_line_height() -> float:
	if _tracker_body == null:
		return 0.0
	var line_h: float = _tracker_body.get_line_height()
	if line_h <= 0.0:
		line_h = float(UIStyles.font_rung("small"))
	return line_h


## What a screen reader hears for the readout: the tracked quest, EVERY
## objective (trimmed or not), and the door to the full list. It never says
## "Escape to close": the tracker has no close, and the base panel's menu
## description promised one.
func _apply_tracker_accessibility() -> void:
	var panel := get_panel()
	if panel == null:
		return
	var title: String = _tracker_title.text if _tracker_title != null else "Quests"
	var detail := "Stays on screen while a quest is in progress. Open the journal with J for the full list."
	if not _tracker_lines.is_empty():
		var spoken_lines: Array[String] = []
		for raw in _tracker_lines:
			spoken_lines.append(strip_markup(str(raw)))
		detail = "%d objective%s: %s %s" % [_tracker_lines.size(),
				"" if _tracker_lines.size() == 1 else "s",
				"; ".join(spoken_lines), detail]
	UIStyles.apply_accessibility(panel, "Quest tracker: %s" % title, detail, Control.FOCUS_NONE)

## The panel's own accessibility pass. The journal is three sections over a
## split view, and none of it said so: the tabs spoke their node names and the
## two columns were "VBoxContainer" to a screen reader.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Quest Journal",
		"Active, complete and available quests on the left, the selected quest's detail on the right.",
		focus_mode)
	if _tab_bar != null:
		UIStyles.apply_accessibility(_tab_bar, "Quest sections",
			"Tab reaches Active, Complete and Available.", _tab_bar.focus_mode)
	if _quest_list != null:
		UIStyles.apply_accessibility(_quest_list, "Quest list",
			"One row per quest in the chosen section. Enter selects a quest and fills the detail.",
			_quest_list.focus_mode)
	if _quest_detail != null:
		UIStyles.apply_accessibility(_quest_detail, "Quest detail",
			"The selected quest's objectives, rewards and the actions it allows.",
			_quest_detail.focus_mode)

## THE MODAL BOX LAW. A Control under a CanvasLayer has no parent rect, so an
## anchor-relative preset resolves against a zero box: measured at 800x450,
## 1280x720 and 1920x1080, the journal and the character panel both drew at
## (0,0) -- the top-left corner, over the menu bar -- whatever the window size
## (`test_panel_bounds`). The box is therefore stated in VIEWPORT space: four
## zero anchors, which no parent area can move, and a position the canvas
## answers.
##
## One source, two panels: `UIPanel._clamp_panel_to_viewport` is the shared
## home for a size clamp and would be the natural home for this too, but that
## file was not this round's, so the box law lives here and the character
## panel asks it. Move it to UIPanel when that file is next open.
static func place_modal(panel: Control, canvas: Vector2) -> Rect2:
	# ONE modal law: the base owns the box maths now (UIPanel.place_modal).
	return UIPanel.place_modal(panel, canvas)


## The journal's own seat, and the live-resize door: a window that changes
## while the panel is open (a phone turn) places it again instead of leaving
## it at the old window's middle.
func _place_modal() -> void:
	if mode == Mode.TRACKER:
		return
	place_modal(get_panel(), get_viewport_rect().size)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_canvas_resized):
		vp.size_changed.connect(_on_canvas_resized)


func _on_canvas_resized() -> void:
	if visible:
		_refresh_floor_sizes()
		_place_modal()


## The journal is built once at boot, so a tab row and quest rows sized on a
## smaller glass keep its larger floor after the window grows. Re-read the
## live floor on every open and resize (the bank's law).
func _refresh_floor_sizes() -> void:
	var floor_y: float = UIStyles.tap_floor()
	if _tab_bar != null and is_instance_valid(_tab_bar):
		_tab_bar.custom_minimum_size.y = maxf(TAB_MIN, floor_y)
	for btn in _tab_buttons:
		if btn != null and is_instance_valid(btn):
			(btn as Button).custom_minimum_size.y = maxf(TAB_MIN, floor_y)
	if _quest_list != null and is_instance_valid(_quest_list):
		var row_h: float = maxf(QUEST_ROW_MIN, floor_y)
		for child in _quest_list.get_children():
			if child is Button and is_instance_valid(child):
				(child as Button).custom_minimum_size.y = row_h
	var action_h: float = _action_floor()
	for btn in _action_buttons:
		if btn != null and is_instance_valid(btn):
			if absf((btn as Button).custom_minimum_size.y - action_h) > 0.5:
				(btn as Button).custom_minimum_size.y = action_h


func _on_open() -> void:
	# Re-read the journal at open time: quests accepted while the panel
	# was closed (or in a previous session) only appear on refresh.
	refresh_quest_list()
	_refresh_floor_sizes()
	# The box is placed AFTER the base's clamp, which runs inside open(): the
	# clamp's own center preset is the zero-area one this law exists to retire.
	_place_modal()

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# The ARGUMENT is the setting (the old pass read the global instead and
	# ignored its own parameter). A zero or negative scale is no scale.
	var scale: float = text_scale if text_scale > 0.0 else 1.0
	if _tab_buttons:
		for btn in _tab_buttons:
			if btn and is_instance_valid(btn):
				btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_apply_text_scale(btn, scale)

	# Update quest list items
	if _quest_list:
		for child in _quest_list.get_children():
			if child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_apply_text_scale(child, scale)
			elif child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var style: StyleBoxFlat = child.get_theme_stylebox("panel")
				if style:
					if high_contrast:
						style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
						style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
					else:
						style.bg_color = UIStyles.COLORS.background_dark
						style.border_color = UIStyles.COLORS.border

## Text scale applies to a BASE size captured once, never to the size the node
## carries now. The old pass read `get_theme_font_size()` and multiplied it, so
## two settings passes at 2x compounded to 4x.
func _apply_text_scale(node: Control, scale: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	var base: int = int(node.get_meta("base_font_size", 0))
	if base <= 0:
		base = node.get_theme_font_size("font_size")
		if base <= 0:
			return
		node.set_meta("base_font_size", base)
	node.add_theme_font_size_override("font_size", maxi(1, int(round(float(base) * scale))))

func _setup_content() -> void:
	if mode == Mode.TRACKER:
		_setup_tracker_content()
		return
	var panel := get_panel()
	if not panel:
		return

	var main: VBoxContainer = panel.get_node_or_null("Main")
	if not main:
		return

	# Tab bar. The row owns the min width, the focus style and the TabButton
	# variation (which is the fix for the round-12 "one text run" screenshot).
	var tabs := [
		{"id": Tab.ACTIVE, "name": "Active"},
		{"id": Tab.COMPLETE, "name": "Complete"},
		{"id": Tab.AVAILABLE, "name": "Available"}
	]

	_tab_bar = UIStyles.create_tab_row(tabs, _on_tab_clicked)
	# A tab is a thing a finger presses: 36 units drew 23 px on an 800x450 glass
	# (round 108 frame), so the row takes the one live floor when that is
	# taller. `UIStyles.tap_floor()` is measured on the glass the finger touches.
	_tab_bar.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	main.add_child(_tab_bar)
	for child in _tab_bar.get_children():
		if child is Button:
			_tab_buttons.append(child)

	# Content area (split view). The gutter is a spacing RUNG: the detail title
	# used to start on the very next pixel after the list's border (round 108
	# frame: list border x 397..398, title x 399), which reads as one column.
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(content)

	# Quest list (left). The right gutter keeps rows and the empty card clear
	# of the shared scrollbar lane.
	var list_scroll := preload("res://ui/components/drag_scroll.gd").new()
	list_scroll.custom_minimum_size.x = 190
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.focus_mode = Control.FOCUS_ALL
	_list_scroll = list_scroll
	list_scroll.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	content.add_child(list_scroll)

	var list_gutter := MarginContainer.new()
	list_gutter.name = "ListGutter"
	list_gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_gutter.add_theme_constant_override("margin_right",
		int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	list_scroll.add_child(list_gutter)

	_quest_group = ButtonGroup.new()
	_quest_list = VBoxContainer.new()
	_quest_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quest_list.add_theme_constant_override("separation", UIStyles.space("xs"))
	list_gutter.add_child(_quest_list)

	# An empty column's card lives BESIDE the scroller, not inside it: a ScrollContainer
	# sizes its child to the child's MINIMUM, so the card's expand spacers had nothing to
	# expand into (measured on the real 500x450 pane: a 101 px host at the top of a 322 px
	# column), and stating a minimum inside the scroll fed the panel's seat law until a
	# 500x450 journal grew to 1512 tall. A sibling takes its height from the split, so the
	# card fills and centres with no size write at all.
	_list_empty_host = VBoxContainer.new()
	_list_empty_host.name = "ListEmpty"
	_list_empty_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_empty_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_empty_host.custom_minimum_size.x = 190
	_list_empty_host.visible = false
	content.add_child(_list_empty_host)

	# Quest detail (right). The body WRAPS, so a horizontal bar has nothing to
	# scroll: it drew a 59 px grabber under wrapped text (round 108 frame).
	var detail_scroll := preload("res://ui/components/drag_scroll.gd").new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.focus_mode = Control.FOCUS_ALL
	_detail_scroll = detail_scroll
	for scroller in [list_scroll, detail_scroll]:
		if not scroller.resized.is_connected(_sync_column_fill):
			scroller.resized.connect(_sync_column_fill)
	detail_scroll.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	content.add_child(detail_scroll)

	var detail_gutter := MarginContainer.new()
	detail_gutter.name = "DetailGutter"
	detail_gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_gutter.add_theme_constant_override("margin_right",
		int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	detail_scroll.add_child(detail_gutter)

	_quest_detail = VBoxContainer.new()
	_quest_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quest_detail.add_theme_constant_override("separation", UIStyles.space("xs"))
	detail_gutter.add_child(_quest_detail)

	_detail_empty_host = VBoxContainer.new()
	_detail_empty_host.name = "DetailEmpty"
	_detail_empty_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_empty_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_empty_host.visible = false
	content.add_child(_detail_empty_host)

	# Initialize with empty state
	_show_empty_detail()

## AN EMPTY COLUMN SHOWS ITS CARD INSTEAD OF ITS SCROLL. The card used to be built
## INSIDE the column's ScrollContainer, which sizes a child to the child's minimum, so
## the card's two expand spacers had nothing to expand into: measured on the journal's
## real 500x450 pane, a 101 px host sat at the top of a 322 px column and read as a
## stray note over a blank area. Stating a minimum inside the scroll only fed the
## panel's seat law (a 500x450 journal grew to 1512 tall). So the card is a SIBLING of
## the scroller and the two swap: an empty column fills, a column with content scrolls.
func _sync_column_fill() -> void:
	if _list_scroll != null:
		_list_scroll.visible = _list_selectable
	if _list_empty_host != null:
		_list_empty_host.visible = not _list_selectable
	if _detail_scroll != null:
		_detail_scroll.visible = not _detail_empty
	if _detail_empty_host != null:
		# The detail's card is only true while the list has something to pick: with an
		# empty tab the LIST carries the message (one empty state at a time).
		_detail_empty_host.visible = _detail_empty and _list_selectable
	# The journal's box is AUTHORED: its content scrolls, so it never needs to grow. A
	# grow-to-content seat captured a transient minimum (the empty cards' autowrapping
	# hints) and left a 500x450 pane 569 tall. Re-state the authored box after every
	# column change.
	_reseat_authored.call_deferred()


## The journal's box is AUTHORED -- its content scrolls, so it never needs to grow.
## The seat law's grow pass runs DEFERRED after an open, so this re-states the box
## after it (a transient minimum from the empty cards' autowrapping hints left a
## 500x450 journal 569 tall). Idempotent: a box already at the authored size is left
## alone, so the `resized` signal cannot ping-pong with the grow pass.
func _reseat_authored() -> void:
	if not _seated or _requested_panel_size == Vector2.ZERO:
		return
	var pane := get_panel()
	if pane == null or pane.size.is_equal_approx(_requested_panel_size):
		return
	seat_board(_requested_panel_size)

## An empty card instead of a lone line at the top of a blank list.
##
## `fill_width` is the DETAIL column's shape: the card spans the column and is
## centred between two expand spacers. A CenterContainer sizes its child to the
## child's own minimum, so the detail's card used to be a ~220 px column in a
## ~900 px empty pane (1280x720 frame): legible, but a stray note rather than the
## column's own answer.
func _make_empty_state(title_text: String, hint_text: String,
		min_height: float = 0.0, min_width: float = 160.0,
		fill_width: bool = false) -> Control:
	var host: Control
	if fill_width:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for _i in 2:
			var spacer := Control.new()
			spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.add_child(spacer)
		host = column
	else:
		var center := CenterContainer.new()
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		center.custom_minimum_size.y = min_height
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host = center
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 0.0 if fill_width else min_width
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if fill_width else Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A fill card is added BETWEEN the two spacers, so it is centred vertically.
	host.add_child(card)
	if fill_width:
		host.move_child(card, 1)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.text = hint_text
	# An autowrapping Label answers its MINIMUM size for its LONGEST WORD, so inside a
	# container that has not laid it out yet the text wraps into a tall column: the
	# empty card measured 1019 px tall in a 322 px column and grew the whole pane to
	# 1147 (the seat law capped the minimum, not the card). The hint states the width it
	# wraps at, so its height is the height the player reads.
	hint.custom_minimum_size.x = maxf(80.0, min_width - 2.0 * UIStyles.space("md"))
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	box.add_child(hint)
	return host

func _connect_signals() -> void:
	if _questservice():
		_questservice().quest_accepted.connect(_on_quest_accepted)
		_questservice().quest_updated.connect(_on_quest_updated)
		_questservice().quest_completed.connect(_on_quest_completed)
		_questservice().quest_rewarded.connect(_on_quest_rewarded)
		# A quest can also LEAVE the journal without being rewarded: a repeatable
		# whose cadence elapses is erased (quest_reset), and a half-done one
		# EXPIRES by name (quest_failed). Neither had a journal listener, so the
		# list kept a row for a quest the service no longer held until the panel
		# was reopened -- the tracker kept its "+1 more" line for it too.
		if _questservice().has_signal("quest_reset") and not _questservice().quest_reset.is_connected(_on_quest_reset):
			_questservice().quest_reset.connect(_on_quest_reset)
		if _questservice().has_signal("quest_failed") and not _questservice().quest_failed.is_connected(_on_quest_failed):
			_questservice().quest_failed.connect(_on_quest_failed)
		if _questservice().has_signal("quest_unlocked") and not _questservice().quest_unlocked.is_connected(_on_quest_unlocked):
			_questservice().quest_unlocked.connect(_on_quest_unlocked)

	if mode == Mode.TRACKER:
		_refresh_tracker()
		return

	# Load quests for local player
	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	if not local_id.is_empty():
		refresh_quest_list()

func _on_tab_clicked(tab_id: int) -> void:
	_current_tab = tab_id

	# The group unpresses the others; the TabButton variation paints the
	# active stop, so no colour is overridden here.
	for i in range(_tab_buttons.size()):
		var btn: Button = _tab_buttons[i]
		btn.button_pressed = (i == tab_id)

	refresh_quest_list()

## Clear a box NOW, not at the end of the frame. `queue_free()` on its own
## leaves the old rows inside the container until the frame ends, so one
## repaint drew the old rows AND the new ones stacked -- a scroll jump and a
## momentary double list on every objective tick.
func _clear_children(container: Node) -> void:
	if container == null:
		return
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func refresh_quest_list() -> void:
	# _ready can reach here via _connect_signals before the list is built.
	if _quest_list == null:
		return
	_clear_children(_quest_list)
	# Deferred: the branches below set `_list_selectable`, and the scroll mode has to
	# read the FINAL answer, not the one from the previous repaint.
	_sync_column_fill.call_deferred()

	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	if local_id.is_empty():
		_list_selectable = false
		if _list_empty_host != null:
			_clear_children(_list_empty_host)
			_list_empty_host.add_child(_make_empty_state("No hero loaded",
				"Enter the world to see your quest journal.", 260.0))
		return

	var quests: Array = []
	match _current_tab:
		Tab.ACTIVE:
			quests = _questservice().get_active_quests(local_id)
		Tab.COMPLETE:
			quests = _get_completed_quests(local_id)
		Tab.AVAILABLE:
			quests = _questservice().get_available_quests(local_id)

	if quests.is_empty():
		_list_selectable = false
		var hint := "Accept a quest from a quest giver to start one."
		match _current_tab:
			Tab.COMPLETE:
				hint = "Finish a quest and turn it in. Completed quests appear here."
			Tab.AVAILABLE:
				hint = "No new quests are open yet. Check back after you finish one."
		if _list_empty_host != null:
			_clear_children(_list_empty_host)
			_list_empty_host.add_child(_make_empty_state("No quests", hint, 260.0))
		return

	_list_selectable = true

	# The three tabs yield different element shapes: ACTIVE/COMPLETE are
	# id strings, AVAILABLE is {id, name, description, min_level} dicts
	# (_questservice().get_available_quests). Normalize to the id the button
	# is built from -- passing a Dictionary into _create_quest_button's
	# String param is a runtime "Cannot convert" error. Round 20.
	for quest in quests:
		var quest_id: String = str(quest.get("id", "")) if quest is Dictionary else str(quest)
		if quest_id.is_empty():
			continue
		var quest_btn := _create_quest_button(quest_id)
		_quest_list.add_child(quest_btn)
		quest_btn.set_pressed_no_signal(quest_id == _selected_quest)

func _get_completed_quests(player_id: String) -> Array:
	var completed := []
	var player_quests: Dictionary = _questservice().get_player_quests(player_id)
	for quest_id in player_quests:
		var state: int = player_quests[quest_id].get("state", QuestData.QuestState.LOCKED)
		# COMPLETE = objectives done, awaiting turn-in; REWARDED = turned in.
		# Both belong in the Complete tab -- filtering only COMPLETE made
		# turned-in quests vanish from the journal entirely (and the REWARDED
		# branch of _get_quest_type_color unreachable).
		if state == QuestData.QuestState.COMPLETE or state == QuestData.QuestState.REWARDED:
			completed.append(quest_id)
	return completed

func _create_quest_button(quest_id: String) -> Button:
	var btn := Button.new()
	# A row is a button, so it takes the same live floor the equipment rows do:
	# 40 units drew 25 px on an 800x450 glass (round 108 frame read 29 px with
	# its border), under the 44 px law.
	btn.custom_minimum_size.y = maxf(QUEST_ROW_MIN, UIStyles.tap_floor())
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# A row is a toggle in one group: the pressed variation marks the quest
	# whose detail is on the right. The text is clipped with an ellipsis:
	# a long authored quest name used to widen the whole list column from
	# 190 px to 315 px at 1280x720 and squeeze the detail pane to 127 px.
	btn.toggle_mode = true
	btn.button_group = _quest_group
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.set_meta("quest_id", quest_id)
	btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Get quest name
	var quest_name := _get_quest_name(quest_id)
	btn.text = "  " + quest_name
	btn.icon = _quest_icon(quest_id)
	btn.expand_icon = false
	btn.add_theme_constant_override("icon_max_width", 24)

	btn.pressed.connect(_on_quest_selected.bind(quest_id))

	# Inspect: the list is a click away from the detail panel, so a held finger
	# (or a hover) answers "what is this quest" without leaving the list.
	var quest_data: QuestData = _load_quest_data(quest_id)
	TooltipManager.attach(btn, func() -> Dictionary: return _quest_tooltip_data(quest_id, quest_data), "quest")
	return btn


func _quest_tooltip_data(quest_id: String, data: QuestData) -> Dictionary:
	if data == null:
		return {}
	return {
		"name": data.display_name,
		# QuestType is an enum; the tooltip colors off the name (main/side/daily).
		"type": QuestData.QuestType.keys()[data.quest_type].capitalize(),
		"description": data.description,
	}

func _get_quest_name(quest_id: String) -> String:
	# The LIVE hero's progress, not "": progress is keyed by player, so an empty
	# id always missed and the whole first branch was dead work.
	var progress: Dictionary = _questservice().get_quest_progress(_local_entity_id(), quest_id)
	if not progress.is_empty():
		var data: QuestData = progress.get("data")
		if data:
			return data.display_name
	# The empty-id progress lookup always misses (progress is keyed by player),
	# so without the catalog fallback every tab listed raw ids. Read the catalog
	# for the display name.
	var catalog: QuestData = _load_quest_data(quest_id)
	if catalog and not catalog.display_name.is_empty():
		return catalog.display_name
	return quest_id

func _on_quest_selected(quest_id: String) -> void:
	_selected_quest = quest_id
	_mark_selected_row()
	_show_quest_detail(quest_id)


## Light the row of the selected quest (a programmatic selection such as a
## test or a future keyboard path has no button press of its own).
func _mark_selected_row() -> void:
	if _quest_list == null:
		return
	for child in _quest_list.get_children():
		if child is Button:
			(child as Button).set_pressed_no_signal(str(child.get_meta("quest_id", "")) == _selected_quest)

func _show_quest_detail(quest_id: String) -> void:
	_clear_children(_quest_detail)
	_action_buttons.clear()
	_detail_empty = false
	_sync_column_fill()

	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	var progress: Dictionary = _questservice().get_quest_progress(local_id, quest_id)
	# An AVAILABLE quest is not in _player_quests yet, so progress is {} and
	# the detail used to fall through to the empty state -- the quest listed
	# but no Accept button. Fall back to the catalog data + AVAILABLE state.
	var data: QuestData = progress.get("data")
	var state: int = progress.get("state", QuestData.QuestState.AVAILABLE)
	if progress.is_empty() or data == null:
		data = _load_quest_data(quest_id)
		if data == null:
			_show_empty_detail()
			return
		state = QuestData.QuestState.AVAILABLE

	# Quest detail header icon: the same icon the journal row shows, read from
	# QuestData.icon_path with the safe default. Direct child named QuestIcon.
	var header_icon := TextureRect.new()
	header_icon.name = "QuestIcon"
	header_icon.texture = quest_icon_texture(str(data.icon_path) if data != null else "")
	header_icon.custom_minimum_size = Vector2(32, 32)
	header_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	header_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIStyles.apply_accessibility(header_icon, "Quest icon", str(data.display_name) if data else quest_id, Control.FOCUS_NONE)
	_quest_detail.add_child(header_icon)

	# Quest title. Wrapped: an authored name is data, and a long one used to
	# push its minimum width past the panel's rect and draw outside the column.
	var title := Label.new()
	title.name = "QuestTitle"
	title.text = data.display_name if data else quest_id
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_quest_detail.add_child(title)

	# Quest type badge
	var type_label := Label.new()
	if data:
		var type_names := ["Main", "Side", "Daily", "Weekly", "Event", "Guild"]
		type_label.text = "[%s]" % type_names[data.quest_type]
	else:
		type_label.text = "[Unknown]"
	type_label.add_theme_color_override("font_color", _get_quest_type_color(state))
	_quest_detail.add_child(type_label)

	# Separator
	var sep := HSeparator.new()
	_quest_detail.add_child(sep)

	# Description
	var desc := Label.new()
	desc.text = data.description if data else "No description"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_quest_detail.add_child(desc)

	# Where the work is done, in plain language, from the same place law the
	# map pins use (spawn zone / zone target / giver zone fallback).
	var place_text := QuestMapPins.quest_place_text(data, _data_service())
	if place_text != "":
		var where := Label.new()
		where.name = "QuestPlace"
		where.text = "Where: %s" % place_text
		where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		where.add_theme_color_override("font_color", UIStyles.COLORS.info)
		UIStyles.apply_accessibility(where, "Quest place", where.text, Control.FOCUS_NONE)
		_quest_detail.add_child(where)

	# Reaction line: the giver's own words when the last step completed,
	# shown beside the finished objectives so the journal keeps the moment.
	var reaction: String = str(data.completion_reaction) if data and "completion_reaction" in data else ""
	if reaction.strip_edges() != "" and (state == QuestData.QuestState.COMPLETE or state == QuestData.QuestState.REWARDED):
		var reaction_label := Label.new()
		reaction_label.name = "QuestReaction"
		reaction_label.text = reaction
		reaction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reaction_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reaction_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		UIStyles.apply_accessibility(reaction_label, "Quest reaction", reaction, Control.FOCUS_NONE)
		_quest_detail.add_child(reaction_label)

	# Objectives header
	var obj_header := Label.new()
	obj_header.text = "Objectives:"
	obj_header.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_quest_detail.add_child(obj_header)

	# Objectives list
	for obj_text in _questservice().get_quest_objectives_text(local_id, quest_id):
		var obj_label := RichTextLabel.new()
		obj_label.bbcode_enabled = true
		# get_quest_objectives_text() returns service-formatted BBCode (it
		# escapes the dynamic target itself and wraps the line in [color=]).
		# Escaping it again here rendered the tags literally, and [bullet]
		# is not a valid Godot tag -- prefix a plain ASCII dash instead.
		obj_label.text = "- %s" % str(obj_text)
		obj_label.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
		# Fit the rich label to its wrapped text: a fixed 20 px box clipped
		# objectives that wrapped onto a second line.
		obj_label.fit_content = true
		obj_label.scroll_active = false
		obj_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		obj_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_quest_detail.add_child(obj_label)

	# What the quest PAYS. A player deciding whether to accept must see it, and
	# the panel's own description already promised it.
	var reward_text := ", ".join(reward_lines(data))
	if not reward_text.is_empty():
		var rewards_row := Label.new()
		rewards_row.name = "QuestRewards"
		rewards_row.theme_type_variation = "MutedLabel"
		rewards_row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rewards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rewards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rewards_row.text = "Reward: %s" % reward_text
		UIStyles.apply_accessibility(rewards_row, "Reward", reward_text, Control.FOCUS_NONE)
		_quest_detail.add_child(rewards_row)

	# State-specific actions. The row takes the live finger floor (it carried a
	# hard-coded 40 px literal), and every button in it is built at that floor.
	var action_container := HBoxContainer.new()
	action_container.name = "QuestActions"
	action_container.custom_minimum_size.y = _action_floor()
	_quest_detail.add_child(action_container)

	# What the journal may do, from ONE law (journal_action): a quest with an
	# authored giver or turn-in body is taken and paid at that body, because the
	# dialogue door refuses anyone else (round 75). A giverless quest is
	# granted by the world, so the journal keeps its button.
	var action := journal_action(data, state)
	if action == "accept":
		var accept_btn := _make_action_button("Accept Quest", "PrimaryButton",
			_on_accept_quest.bind(quest_id))
		action_container.add_child(accept_btn)
	elif action.begins_with("giver:"):
		var giver_row := Label.new()
		giver_row.name = "QuestGiverRow"
		giver_row.theme_type_variation = "MutedLabel"
		giver_row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# A wrapping Label inside an HBox takes its minimum width (the longest
		# word) unless it expands: measured at 1280x720 the row was 1 px wide
		# and 231 px tall, every word on its own line. EXPAND_FILL gives the
		# sentence the detail column's width.
		giver_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		giver_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		giver_row.text = "Offered by %s. Talk to them to accept." % action.trim_prefix("giver:")
		UIStyles.apply_accessibility(giver_row, "Quest giver", giver_row.text, Control.FOCUS_NONE)
		action_container.add_child(giver_row)
	elif action == "turn_in":
		var turn_in_btn := _make_action_button("Turn In", "GoldButton",
			_on_turn_in_quest.bind(quest_id))
		action_container.add_child(turn_in_btn)
	elif action.begins_with("turn_in:"):
		var where_row := Label.new()
		where_row.name = "QuestTurnInRow"
		where_row.theme_type_variation = "MutedLabel"
		where_row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		where_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		where_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		where_row.text = "Ready to hand in to %s." % action.trim_prefix("turn_in:")
		UIStyles.apply_accessibility(where_row, "Turn in to", where_row.text, Control.FOCUS_NONE)
		action_container.add_child(where_row)
	elif state == QuestData.QuestState.IN_PROGRESS:
		var abandon_btn := _make_action_button("Abandon", "DangerButton",
			_on_abandon_quest.bind(quest_id))
		action_container.add_child(abandon_btn)

## The reward row states what the TURN-IN PAYS.
## `QuestService._apply_rewards` folds the structured `rewards` array first and
## reads the scalar xp/gold/faction/title exports ONLY as a fallback, because
## the catalog authors both forms for the same numbers (Wolf Hunt carries
## `rewards` gold 100 + experience 150 AND `gold_reward` 100 / `xp_reward` 150).
## `QuestData.get_reward_summary()` is a SECOND fold that does not know that
## precedence -- it counts both forms, so it would read "150 XP, 150 XP" for the
## starter quest. The panel therefore folds with the payment's precedence here,
## and `test_quest_ui_readout` compares this text against the summary the service
## really pays on turn-in.
## PATCH FOR THE SERVICE OWNER: move this fold to `QuestData.reward_preview()`
## and have `_apply_rewards` read it, so one fold serves the payment and the
## journal; this function then returns `data.reward_preview()`.
## What the journal may offer for this quest, as DATA so a receipt can ask it
## without mounting a panel: "accept" / "giver:<name>" for an available quest,
## "turn_in" / "turn_in:<name>" for a finished one, "" for none, and
## "abandon" for a quest in progress. Named bodies are resolved to words here,
## once, so the panel and any future caller cannot disagree.
static func journal_action(quest: QuestData, state: int) -> String:
	if quest == null:
		return ""
	if state == QuestData.QuestState.AVAILABLE:
		var giver := str(quest.giver_npc_id)
		if giver.is_empty():
			return "accept"
		return "giver:%s" % _npc_display(giver)
	if state == QuestData.QuestState.COMPLETE:
		var by := str(quest.turn_in_npc_id)
		if by.is_empty():
			return "turn_in"
		return "turn_in:%s" % _npc_display(by)
	if state == QuestData.QuestState.IN_PROGRESS:
		return "abandon"
	return ""

## The spoken name of an NPC id, falling back to a readable id. Static so the
## pure journal law above can name a body without a panel or a scene tree.
static func _npc_display(npc_id: String) -> String:
	if npc_id.is_empty():
		return "the quest giver"
	# A static function cannot name an autoload identifier (the parser refuses
	# it: "Identifier not found: DataService"), so the catalog is reached
	# through the main loop. Without a tree the id is humanised instead.
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var ds = (loop as SceneTree).root.get_node_or_null("DataService")
		if ds != null and ds.has_method("get_npc"):
			var npc = ds.get_npc(npc_id)
			if npc != null and str(npc.get("display_name")) != "":
				return str(npc.get("display_name"))
	return npc_id.replace("_", " ").capitalize()

func reward_lines(data: QuestData) -> Array[String]:
	var lines: Array[String] = []
	if data == null:
		return lines
	var xp: int = 0
	var gold: int = 0
	var has_xp: bool = false
	var has_gold: bool = false
	var items: Array = []
	var reputation: Dictionary = {}
	var titles: Array = []
	for reward in data.rewards:
		if not reward is Dictionary:
			continue
		var rtype: String = str(reward.get("type", ""))
		var rid: String = str(reward.get("id", ""))
		var amount: int = int(reward.get("quantity", 0))
		match rtype:
			"experience", "xp":
				has_xp = true
				xp += amount
			"gold":
				has_gold = true
				gold += amount
			"item":
				items.append([rid, int(reward.get("quantity", 1))])
			"reputation", "faction":
				reputation[rid] = int(reputation.get(rid, 0)) + amount
			"title":
				titles.append(rid)
	if not has_xp:
		xp += int(data.xp_reward)
	if not has_gold:
		gold += int(data.gold_reward)
	if not data.faction_reward.is_empty() and int(data.faction_amount) != 0:
		reputation[data.faction_reward] = int(reputation.get(data.faction_reward, 0)) + int(data.faction_amount)
	if not data.title_reward.is_empty():
		titles.append(data.title_reward)
	if xp > 0:
		lines.append("%d XP" % xp)
	if gold > 0:
		lines.append("%d Gold" % gold)
	for entry in items:
		lines.append("Item: %s x%d" % [_item_name(str(entry[0])), int(entry[1])])
	for faction in reputation.keys():
		var rep: int = int(reputation[faction])
		lines.append("Reputation: %s %s" % [("+%d" % rep) if rep > 0 else str(rep), str(faction)])
	for title_id in titles:
		if str(title_id).is_empty():
			continue
		lines.append("Title: %s" % str(title_id))
	return lines

func _show_empty_detail() -> void:
	_clear_children(_quest_detail)
	_action_buttons.clear()
	_detail_empty = true
	if _detail_empty_host != null:
		_clear_children(_detail_empty_host)
	_sync_column_fill()
	# The list column already carries the message when it has nothing to offer
	# (no hero, an empty tab). Repeating a second card here -- "pick a quest on
	# the left" -- points at an empty column and reads as two screens disagreeing.
	if not _list_selectable:
		return

	if _detail_empty_host != null:
		_detail_empty_host.add_child(_make_empty_state("Select a quest",
			"Pick a quest on the left to see its objectives, rewards and actions.",
			280.0, 220.0, true))
	_sync_column_fill()

func _get_quest_type_color(state: int) -> Color:
	match state:
		QuestData.QuestState.AVAILABLE: return UIStyles.COLORS.info
		QuestData.QuestState.IN_PROGRESS: return UIStyles.COLORS.warning
		QuestData.QuestState.COMPLETE: return UIStyles.COLORS.success
		QuestData.QuestState.REWARDED: return UIStyles.COLORS.text_secondary
	return UIStyles.COLORS.text_primary

func _on_accept_quest(quest_id: String) -> void:
	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	if local_id.is_empty():
		return

	if _questservice().accept_quest(local_id, quest_id):
		show_notification("Quest accepted!")
		_current_tab = Tab.ACTIVE
		refresh_quest_list()

func _on_turn_in_quest(quest_id: String) -> void:
	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	if local_id.is_empty():
		return

	if _questservice().turn_in_quest(local_id, quest_id):
		show_notification("Quest completed! Rewards received.")
		_current_tab = Tab.COMPLETE
		refresh_quest_list()

func _on_abandon_quest(quest_id: String) -> void:
	var pmq := _pm()
	var local_id: String = str(pmq.local_player.entity_id) if pmq and pmq.local_player else ""
	if local_id.is_empty():
		return

	if _questservice().abandon_quest(local_id, quest_id):
		show_notification("Quest abandoned.", false)
		refresh_quest_list()
		_show_empty_detail()

func _on_quest_accepted(player_id: String, quest_id: String) -> void:
	if mode == Mode.TRACKER:
		if player_id == _local_entity_id():
			_refresh_tracker()
		return
	if player_id == _local_entity_id():
		refresh_quest_list()

func _on_quest_updated(player_id: String, quest_id: String, objective_id: String, progress: int) -> void:
	if mode == Mode.TRACKER:
		# The tracker follows the quest it is SHOWING, not a selection: it has
		# none. Every tick for the local hero redraws the line.
		if player_id == _local_entity_id():
			_refresh_tracker()
		return
	if player_id == _local_entity_id():
		if _selected_quest == quest_id:
			_show_quest_detail(quest_id)

func _on_quest_completed(player_id: String, quest_id: String) -> void:
	if mode == Mode.TRACKER:
		if player_id == _local_entity_id():
			_refresh_tracker()
		return
	if player_id == _local_entity_id():
		refresh_quest_list()

## A quest the service no longer holds (cadence elapsed) must leave both
## surfaces. The tracker is redrawn wholesale, so one refresh is enough there.
func _on_quest_reset(player_id: String, _quest_id: String) -> void:
	_after_service_change(player_id)

func _on_quest_failed(player_id: String, _quest_id: String, _reason: String) -> void:
	_after_service_change(player_id)

## A turn-in can offer the next step of a chain: the Available tab changed.
func _on_quest_unlocked(player_id: String, _quest_id: String) -> void:
	_after_service_change(player_id)

func _after_service_change(player_id: String) -> void:
	if player_id != _local_entity_id():
		return
	if mode == Mode.TRACKER:
		_refresh_tracker()
		return
	if _quest_list == null:
		return
	refresh_quest_list()
	# The open detail may be the quest that just left the service.
	if _selected_quest != "":
		_show_quest_detail(_selected_quest)


func _on_quest_rewarded(player_id: String, quest_id: String, rewards: Dictionary) -> void:
	if mode == Mode.TRACKER:
		if player_id == _local_entity_id():
			_refresh_tracker()
		return
	if player_id == _local_entity_id():
		refresh_quest_list()
