## SkillAcademyUI - the skill academy panel (learn, train and upgrade skills).
extends "res://ui/components/ui_panel.gd"
class_name SkillAcademyUI

const GameTier = preload("res://core/schemas/game_tier.gd")
const DragScroll = preload("res://ui/components/drag_scroll.gd")

func _r_gm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameManager")) if tree and tree.root else null

func _entity_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null

func _notify_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null

func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _inv_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("InventoryService")) if tree and tree.root else null


## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _skillacademyservice() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SkillAcademyService")) if tree and tree.root else null

## SkillAcademyUI - Skill book upgrades and Skill Academy NPC panel
##
## 5 tabs:
##   1. Skills     -- all upgradable skills, current level, available upgrades
##   2. Books     -- books in inventory, grouped by tier
##   3. Upgrade   -- select a skill + consume 4 books to upgrade
##   4. Signature -- choose 1 of 3 class signatures (level 10+)
##   5. Respec    -- reset all upgrades (books NOT returned)

const CharacterData = preload("res://core/schemas/character_data.gd")
const SkillBook = preload("res://core/schemas/skill_book.gd")
const SkillSchema = preload("res://core/schemas/skill.gd")
const Item = preload("res://core/schemas/item.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
# _skillacademyservice() and _inv_svc() are autoloads, accessed by bare identifier

## The panel contract (open/close/toggle/is_open, get_panel/get_content,
## set_title/set_panel_size, show_notification) is the BASE's. This class used
## to shadow nine of them with stubs: `get_panel()`/`get_content()` returned
## null -- which silently disabled `_clamp_panel_to_viewport()`, because the
## guard reads get_panel() -- while set_title/set_panel_size/show_notification
## were `pass`, and `is_open()` re-implemented the base's flag as
## `_is_open and visible` to work around the one door that did not go through
## the panel (MenuManager hid panels with `visible = false`; it now calls
## close()). _setup_panel() below builds the standard Panel/Main shell, so
## every inherited method has a real node to work with.


enum Tab { SKILLS, BOOKS, UPGRADE, SIGNATURE, STATS, RESPEC }

## One authored board: 640x580 on 1280x720, clamped to the 92% box on 800x450
## (every tab's body scrolls, so the clamp never has to fight the content).
const PANEL_W: float = 640.0
const PANEL_H: float = 580.0
const HEADER_HEIGHT: int = 50
const TAB_BAR_HEIGHT: int = 44
const FOOTER_HEIGHT: int = 50
const SLOT_SIZE: int = 50
## One authored row width for wrapped text: a Label at width 0 measures its
## longest line and grows the board, so every wrapping label carries this floor.
const TEXT_MIN_W: float = 180.0

var _tab_buttons: Array[Button] = []
var _tab_contents: Array[Control] = []
var _active_tab: Tab = Tab.SKILLS

# Skill tab
var _skill_list: VBoxContainer
var _skill_buttons: Array[Button] = []
var _selected_skill_id: String = ""

# Books tab
var _books_list: VBoxContainer

# Upgrade tab
var _upgrade_skill_label: Label
var _upgrade_preview_label: Label
var _upgrade_button: Button

# Stats tab
var _stat_rows: Dictionary = {}  # stat_name -> {container, value_label, plus_btn, minus_btn}
var _stat_points_label: Label
var _stat_focal_label: Label
var _stat_respec_button: Button
var _stat_warnings_label: Label

# Signature tab
var _signature_list: VBoxContainer
var _signature_info: Label

const _TIER_THRESHOLDS: Dictionary = GameTier.TIER_STAT_THRESHOLD

# Respec tab
var _respec_label: Label
var _respec_button: Button
var _respec_cost_label: Label

var _skill_data: CharacterData = null
var _inventory_books: Array = []
## True only for the open() that follows open_with_context(): the caller
## already handed us the live sheet and books, so _on_open must not replace
## them with a second lookup.
var _context_from_caller: bool = false

var _npc_position: Vector3 = Vector3.ZERO
var _proximity_enabled: bool = false

var _buy_skill_picker: OptionButton
var _buy_button: Button
var _buy_shard_button: Button
var _buy_result_label: Label


func _ready() -> void:
	# MUST call super: UIPanel._ready sets visible = false and builds the
	# overlay/panel chrome. Without it this panel boots VISIBLE with an
	# empty tracker state, which poisons the K toggle (first press sees
	# visible -> closes; second press re-opens) and leaves a stale
	# _open_panels entry that breaks ESC stack handling.
	super._ready()
	set_interior_art("res://ui/textures/interiors/interior_academy.webp")
	_setup_accessibility()
	_bind_service_signals()
	set_process(false)


## The panel's own accessibility pass, run after UIPanel._ready built the six
## sections. The stat steppers and the buy picker name themselves where they are
## built; what was silent is the section strip, the skill list it drives, and the
## two boxes that hold them. Focus modes are reused, so no Tab stop is added.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Skill Academy",
		"Skills, books, upgrades, signature, stats and respec, in six sections.",
		focus_mode)
	for btn in _tab_buttons:
		if btn != null and is_instance_valid(btn):
			UIStyles.apply_accessibility(btn, "Open the %s section" % btn.text,
				"Switches the academy to this section.", btn.focus_mode)
	if _skill_list != null:
		UIStyles.apply_accessibility(_skill_list, "Skill list",
			"One row per skill in the chosen section. Selecting one shows its upgrade in the detail.",
			_skill_list.focus_mode)
	if _books_list != null:
		UIStyles.apply_accessibility(_books_list, "Skill books",
			"One row per book you are carrying that the academy can teach from.",
			_books_list.focus_mode)

func _bind_service_signals() -> void:
	var svc = _skillacademyservice()
	if not svc:
		return
	if svc.has_signal("upgrade_applied"):
		if not svc.upgrade_applied.is_connected(_on_upgrade_applied):
			svc.upgrade_applied.connect(_on_upgrade_applied)
	if svc.has_signal("respec_completed"):
		if not svc.respec_completed.is_connected(_on_respec_completed):
			svc.respec_completed.connect(_on_respec_completed)
	if svc.has_signal("signature_selected"):
		if not svc.signature_selected.is_connected(_on_signature_changed):
			svc.signature_selected.connect(_on_signature_changed)


func _on_upgrade_applied(_player_id: String, skill_id: String, _new_level: int) -> void:
	if is_open():
		_refresh_active_tab()


## The service's signature_selected(player_id, signature_id, is_free) is a
## notice that a change landed, so it refreshes like upgrade_applied. It was
## bound to the BUTTON handler _on_signature_selected(sig_id): one arg
## against three, so every change raised instead of refreshing (and that
## handler would re-run the change if it were ever called).
func _on_signature_changed(_player_id: String, _signature_id: String, _is_free: bool) -> void:
	if is_open():
		_refresh_active_tab()


func _on_respec_completed(_player_id: String, points_refunded: int) -> void:
	if is_open():
		_refresh_active_tab()

func _setup_panel() -> void:
	set_title("Skill Academy")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

## THE ONE SEAT: the pane takes a full-canvas box so the base seat law can
## centre the board in it (without this the board drew at the glass corner).
func _seat_in_canvas() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	seat_board(Vector2(PANEL_W, PANEL_H))

## The tap floor for a row verb (44 px live at 1280x720).
func _row_floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

## One heading style for a tab's group (the gold label rung the other boards
## use for a section).
func _section_heading(text: String, node_name: String) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	lbl.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return lbl

## The shared empty card: gold title over a caption hint, centred where the
## list would sit (never a lone muted sentence).
func _empty_card(title_text: String, hint_text: String, node_name: String = "EmptyState") -> CenterContainer:
	var center := CenterContainer.new()
	center.name = node_name
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyCard"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = TEXT_MIN_W
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.name = "EmptyBody"
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return center

## One DragScroll body with the scrollbar's lane reserved: the bar draws at the
## scroll's right edge, so full-width rows had their verbs clipped under it.
## Returns [scroll, wrapper] -- add content to the wrapper.
func _scroll_body(scroll_name: String) -> Array:
	var sc := DragScroll.new()
	sc.name = scroll_name
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gutter := MarginContainer.new()
	gutter.name = "Gutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	sc.add_child(gutter)
	var wrapper := VBoxContainer.new()
	wrapper.name = "Wrapper"
	wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	gutter.add_child(wrapper)
	return [sc, wrapper]

## Leave the box NOW, then free: queue_free alone left the old rows in the tree
## for a frame, so a same-frame refresh stacked a second copy of every row.
func _clear_box(box: Node) -> void:
	if box == null or not is_instance_valid(box):
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

## A wrapping caption line: the muted rung, word-wrapped at the authored floor.
func _caption(text: String, node_name: String = "") -> Label:
	var lbl := Label.new()
	if node_name != "":
		lbl.name = node_name
	lbl.text = text
	lbl.theme_type_variation = "CaptionLabel"
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size.x = TEXT_MIN_W
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header := main.get_node_or_null("Header") as Control
	if header:
		header.custom_minimum_size.y = HEADER_HEIGHT

	# Tab bar
	var tab_bar := _build_tab_bar()
	main.add_child(tab_bar)

	# Content (6 tabs stacked, show only active)
	var content_stack := _build_tab_contents()
	main.add_child(content_stack)

	# Footer with points summary
	var footer := _build_footer()
	main.add_child(footer)

func _build_tab_bar() -> Control:
	var tabs: Array = []
	for name in ["Skills", "Books", "Upgrade", "Signature", "Stats", "Respec"]:
		tabs.append({"name": name})

	# The shared row: TabButton stops in one ButtonGroup, so the active tab is
	# the only lit one without this panel syncing presses by hand.
	var bar := UIStyles.create_tab_row(tabs, _switch_tab)
	bar.custom_minimum_size.y = TAB_BAR_HEIGHT
	for child in bar.get_children():
		if child is Button:
			# Six 100 px stops made a 620 px row: 12 px wider than the 640 px
			# panel's 608 px content box at 1280/800, and 63 px wider at 640.
			# 84 px keeps "Signature" readable and the row at 524 px.
			child.custom_minimum_size = Vector2(84, TAB_BAR_HEIGHT)
			_tab_buttons.append(child)
	return bar

func _build_tab_contents() -> Control:
	var stack := VBoxContainer.new()
	stack.name = "ContentStack"
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_tab_contents.resize(Tab.RESPEC + 1)
	_tab_contents[Tab.SKILLS] = _build_skills_tab()
	_tab_contents[Tab.BOOKS] = _build_books_tab()
	_tab_contents[Tab.UPGRADE] = _build_upgrade_tab()
	_tab_contents[Tab.SIGNATURE] = _build_signature_tab()
	_tab_contents[Tab.STATS] = _build_stats_tab()
	_tab_contents[Tab.RESPEC] = _build_respec_tab()

	for i in _tab_contents.size():
		var c: Control = _tab_contents[i]
		c.visible = (i == _active_tab)
		stack.add_child(c)

	return stack

func _build_skills_tab() -> Control:
	var parts := _scroll_body("SkillsTab")
	var sc: ScrollContainer = parts[0]
	var wrapper: VBoxContainer = parts[1]

	var header_row := HBoxContainer.new()
	header_row.name = "ColumnHeaders"
	header_row.custom_minimum_size.y = 24
	header_row.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	var name_h := Label.new(); name_h.name = "SkillHeader"; name_h.text = "Skill"; name_h.theme_type_variation = "CaptionLabel"; name_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL; name_h.clip_text = true; header_row.add_child(name_h)
	var level_h := Label.new(); level_h.name = "LevelHeader"; level_h.text = "Level"; level_h.theme_type_variation = "CaptionLabel"; level_h.custom_minimum_size.x = 80; header_row.add_child(level_h)
	var tier_h := Label.new(); tier_h.name = "TierHeader"; tier_h.text = "Next Tier"; tier_h.theme_type_variation = "CaptionLabel"; tier_h.custom_minimum_size.x = 100; header_row.add_child(tier_h)
	# The action column keeps the header on the same grid as the rows.
	var pick_h := Label.new(); pick_h.name = "ActionHeader"; pick_h.text = "Action"; pick_h.theme_type_variation = "CaptionLabel"; pick_h.custom_minimum_size.x = 84; pick_h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; header_row.add_child(pick_h)
	wrapper.add_child(header_row)

	_skill_list = VBoxContainer.new()
	_skill_list.name = "SkillList"
	_skill_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_skill_list.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(_skill_list)

	return sc

func _build_books_tab() -> Control:
	var parts := _scroll_body("BooksTab")
	var sc: ScrollContainer = parts[0]
	var wrapper: VBoxContainer = parts[1]

	var info := _caption("Skill books in your inventory. Higher tier books drop from bosses and rare spawns.", "Info")
	wrapper.add_child(info)

	_books_list = VBoxContainer.new()
	_books_list.name = "BooksList"
	_books_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_books_list.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(_books_list)

	var divider := HSeparator.new()
	divider.name = "Divider"
	wrapper.add_child(divider)

	var svc = _skillacademyservice()
	var buy_text: String = "Buy Common Skill Book"
	if svc != null:
		buy_text = "Buy Common Skill Book (%d gold)" % svc.get_common_book_price()
	var buy_label := _section_heading(buy_text, "BuyLabel")
	wrapper.add_child(buy_label)

	var buy_row := HBoxContainer.new()
	buy_row.name = "BuyRow"
	buy_row.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(buy_row)

	_buy_skill_picker = OptionButton.new()
	_buy_skill_picker.name = "BuySkillPicker"
	UIStyles.apply_accessibility(_buy_skill_picker, "Skill to buy", "Lists the skill books the academy can teach you")
	_buy_skill_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_row.add_child(_buy_skill_picker)

	_buy_button = Button.new()
	_buy_button.name = "BuyButton"
	_buy_button.text = "Buy"
	_buy_button.theme_type_variation = "PrimaryButton"
	_buy_button.custom_minimum_size = Vector2(84, _row_floor())
	UIStyles.apply_accessibility(_buy_button, "Buy book", "Buys one common skill book for the selected skill.")
	_buy_button.pressed.connect(_on_buy_book_pressed)
	buy_row.add_child(_buy_button)

	_buy_shard_button = Button.new()
	_buy_shard_button.name = "BuyMythicButton"
	_buy_shard_button.text = "Mythic Book"
	if svc != null:
		_buy_shard_button.text = "Mythic Book (%d shards)" % svc.get_mythic_book_shard_price()
	_buy_shard_button.theme_type_variation = "GhostButton"
	_buy_shard_button.custom_minimum_size = Vector2(0, _row_floor())
	UIStyles.apply_accessibility(_buy_shard_button, "Buy mythic book", "Buys one mythic skill book for the selected skill with Conduit Shards.")
	_buy_shard_button.pressed.connect(_on_buy_mythic_book_pressed)
	buy_row.add_child(_buy_shard_button)

	_buy_result_label = Label.new()
	_buy_result_label.name = "BuyResult"
	_buy_result_label.theme_type_variation = "CaptionLabel"
	_buy_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_buy_result_label.custom_minimum_size.x = TEXT_MIN_W
	_buy_result_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.add_child(_buy_result_label)

	return sc

func _build_upgrade_tab() -> Control:
	var root := VBoxContainer.new()
	root.name = "UpgradeTab"
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	# The info and the preview ride one drag-scroll body; the verb stays pinned
	# under it, so a long preview never pushes Upgrade off the board.
	var parts := _scroll_body("UpgradeScroll")
	var sc: ScrollContainer = parts[0]
	var wrapper: VBoxContainer = parts[1]
	root.add_child(sc)

	var info := _caption("Select a skill from the Skills tab, then upgrade here using 4 matching-tier books.", "Info")
	wrapper.add_child(info)

	var divider := HSeparator.new()
	divider.name = "Divider"
	wrapper.add_child(divider)

	var selected_box := VBoxContainer.new()
	selected_box.name = "SelectedBox"
	selected_box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(selected_box)

	var skill_lbl := Label.new()
	skill_lbl.name = "SkillLabel"
	skill_lbl.text = "No skill selected"
	UIStyles.apply_panel_title(skill_lbl)
	skill_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	skill_lbl.custom_minimum_size.x = TEXT_MIN_W
	skill_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selected_box.add_child(skill_lbl)
	_upgrade_skill_label = skill_lbl

	var preview_lbl := _caption("", "PreviewLabel")
	selected_box.add_child(preview_lbl)
	_upgrade_preview_label = preview_lbl

	var btn := Button.new()
	btn.name = "UpgradeButton"
	btn.text = "Upgrade (requires 4 books + 1 skill point)"
	btn.theme_type_variation = "PrimaryButton"
	btn.custom_minimum_size.y = _row_floor()
	UIStyles.apply_accessibility(btn, "Upgrade skill", "Spends 4 matching-tier books and 1 skill point on the selected skill.")
	btn.pressed.connect(_on_upgrade_pressed)
	btn.disabled = true
	root.add_child(btn)
	_upgrade_button = btn

	return root

func _build_signature_tab() -> Control:
	var root := VBoxContainer.new()
	root.name = "SignatureTab"
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	var header := Label.new()
	header.name = "Header"
	header.text = "Choose Your Signature"
	UIStyles.apply_panel_title(header)
	root.add_child(header)

	var info := _caption("Your signature is a defining ability unique to your class. Choose one of three variants at level 10. The first selection is FREE. Subsequent changes cost %d gold." % CharacterData.new().signature_change_cost, "Info")
	root.add_child(info)
	_signature_info = info

	var divider := HSeparator.new()
	divider.name = "Divider"
	root.add_child(divider)

	# Three signature cards scroll inside the tab, so the board keeps its size
	# and the 800x450 clamp never has to fight the cards.
	var parts := _scroll_body("SignatureScroll")
	var sc: ScrollContainer = parts[0]
	var wrapper: VBoxContainer = parts[1]
	root.add_child(sc)

	var sig_list := VBoxContainer.new()
	sig_list.name = "SignatureList"
	sig_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sig_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sig_list.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(sig_list)
	_signature_list = sig_list

	return root

func _build_stats_tab() -> Control:
	var root := VBoxContainer.new()
	root.name = "StatsTab"
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	# Points available row (a tab's summary strip, not the panel header)
	var header := HBoxContainer.new()
	header.name = "PointsRow"
	header.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	var pts_lbl := Label.new()
	pts_lbl.name = "PointsLabel"
	pts_lbl.text = "Available Points: --"
	pts_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pts_lbl.add_theme_color_override("font_color", UIStyles.COLORS.points_available)
	header.add_child(pts_lbl)
	_stat_points_label = pts_lbl

	var focal_lbl := Label.new()
	focal_lbl.name = "FocalLabel"
	focal_lbl.theme_type_variation = "CaptionLabel"
	focal_lbl.text = ""
	focal_lbl.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	header.add_child(focal_lbl)
	_stat_focal_label = focal_lbl

	root.add_child(header)

	# Stats list
	var parts := _scroll_body("StatsScroll")
	var stats_scroll: ScrollContainer = parts[0]
	var stats_wrapper: VBoxContainer = parts[1]
	root.add_child(stats_scroll)

	var stats_list := VBoxContainer.new()
	stats_list.name = "StatsList"
	stats_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_list.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	stats_wrapper.add_child(stats_list)

	var stats := ["strength", "agility", "intelligence", "vitality", "endurance", "wisdom"]
	for stat in stats:
		var row := _build_stat_row(stat)
		stats_list.add_child(row)

	# Warnings section
	_stat_warnings_label = Label.new()
	_stat_warnings_label.name = "Warnings"
	_stat_warnings_label.theme_type_variation = "CaptionLabel"
	_stat_warnings_label.add_theme_color_override("font_color", UIStyles.COLORS.caution)
	_stat_warnings_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stat_warnings_label.custom_minimum_size.x = TEXT_MIN_W
	_stat_warnings_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_stat_warnings_label)

	# Respec button
	var respec_box := HBoxContainer.new()
	respec_box.name = "RespecBox"
	respec_box.alignment = BoxContainer.ALIGNMENT_END
	respec_box.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	var respec_lbl := Label.new()
	respec_lbl.name = "ResetLabel"
	respec_lbl.theme_type_variation = "CaptionLabel"
	respec_lbl.text = "Reset all points:"
	respec_box.add_child(respec_lbl)

	_stat_respec_button = Button.new()
	_stat_respec_button.name = "StatRespecButton"
	_stat_respec_button.text = "Respec Stats (-- gold)"
	_stat_respec_button.theme_type_variation = "GhostButton"
	_stat_respec_button.custom_minimum_size.y = _row_floor()
	UIStyles.apply_accessibility(_stat_respec_button, "Respec stat points", "Resets all allocated stat points for the listed gold.")
	_stat_respec_button.pressed.connect(_on_stat_respec_pressed)
	respec_box.add_child(_stat_respec_button)

	root.add_child(respec_box)

	return root

func _build_stat_row(stat_name: String) -> HBoxContainer:
	var floor_h: float = _row_floor()
	var row := HBoxContainer.new()
	row.name = stat_name.capitalize() + "Row"
	row.custom_minimum_size.y = maxf(SLOT_SIZE, floor_h)
	row.add_theme_constant_override("separation", int(UIStyles.space("xs")))

	# Stat name (takes the rest and trims with an ellipsis, vertical centre)
	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.text = stat_name.capitalize()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.custom_minimum_size.x = 0
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_lbl)

	# Value display (right-aligned in a fixed column)
	var value_lbl := Label.new()
	value_lbl.name = "Value"
	value_lbl.text = "--"
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value_lbl.custom_minimum_size.x = 88
	row.add_child(value_lbl)

	# Minus button
	var minus_btn := Button.new()
	minus_btn.name = "Minus"
	minus_btn.text = "-"
	minus_btn.theme_type_variation = "GhostButton"
	minus_btn.custom_minimum_size = Vector2(maxf(40.0, floor_h), floor_h)
	UIStyles.apply_accessibility(minus_btn, "Decrease %s" % stat_name.capitalize(), "Takes a point out of %s" % stat_name)
	minus_btn.pressed.connect(func(): _on_stat_minus(stat_name))
	row.add_child(minus_btn)

	# Plus button
	var plus_btn := Button.new()
	plus_btn.name = "Plus"
	plus_btn.text = "+"
	plus_btn.theme_type_variation = "GhostButton"
	plus_btn.custom_minimum_size = Vector2(maxf(40.0, floor_h), floor_h)
	UIStyles.apply_accessibility(plus_btn, "Increase %s" % stat_name.capitalize(), "Puts a point into %s" % stat_name)
	plus_btn.pressed.connect(func(): _on_stat_plus(stat_name))
	row.add_child(plus_btn)

	# Tier indicator
	var tier_lbl := Label.new()
	tier_lbl.name = "TierIndicator"
	tier_lbl.theme_type_variation = "CaptionLabel"
	tier_lbl.text = "[C]"
	tier_lbl.add_theme_color_override("font_color", UIStyles.COLORS.tier_label)
	tier_lbl.custom_minimum_size.x = 35
	tier_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(tier_lbl)

	# Focal indicator (the class focal stats carry a star)
	var focal_lbl := Label.new()
	focal_lbl.name = "FocalIndicator"
	focal_lbl.text = ""
	focal_lbl.add_theme_color_override("font_color", UIStyles.COLORS.stat_focal)
	focal_lbl.custom_minimum_size.x = 16
	focal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	focal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(focal_lbl)

	_stat_rows[stat_name] = {
		"container": row,
		"value_label": value_lbl,
		"plus_btn": plus_btn,
		"minus_btn": minus_btn,
		"tier_lbl": tier_lbl,
		"focal_lbl": focal_lbl
	}

	return row

func _refresh_stats_tab() -> void:
	if _skill_data == null:
		return

	var cls := _skill_data.class_data
	var focal1 := cls.focal_stat_1 if cls else ""
	var focal2 := cls.focal_stat_2 if cls else ""

	# Update focal indicator label (the stored node: the old
	# "Header/FocalLabel" path never resolved, so this line stayed blank).
	if _stat_focal_label != null and is_instance_valid(_stat_focal_label):
		if focal1 == "" and focal2 == "":
			_stat_focal_label.text = "Focal: none"
		elif focal2 == "":
			_stat_focal_label.text = "Focal: %s" % focal1.capitalize()
		elif focal1 == "":
			_stat_focal_label.text = "Focal: %s" % focal2.capitalize()
		else:
			_stat_focal_label.text = "Focal: %s + %s" % [focal1.capitalize(), focal2.capitalize()]

	# Update available points
	var available := _skill_data.get_available_stat_points()
	_stat_points_label.text = "Available Points: %d" % available

	# Update each stat row
	var all_stats := _skill_data.get_all_stats_with_allocated()
	for stat_name in _stat_rows.keys():
		var row_data: Dictionary = _stat_rows[stat_name]
		var total: int = all_stats.get(stat_name, 0)
		var allocated: int = _skill_data.get_allocated_points(stat_name)
		var base: int = total - allocated

		row_data["value_label"].text = "%d (+%d)" % [total, allocated]

		# Update tier indicator
		var tier_color: Color
		var tier_text: String
		if total >= _TIER_THRESHOLDS.get("mythic", 120):
			tier_color = UIStyles.RARITY_COLORS.mythic
			tier_text = "[M]"
		elif total >= _TIER_THRESHOLDS.get("legendary", 90):
			tier_color = UIStyles.RARITY_COLORS.legendary
			tier_text = "[L]"
		elif total >= _TIER_THRESHOLDS.get("epic", 60):
			tier_color = UIStyles.RARITY_COLORS.epic
			tier_text = "[E]"
		elif total >= _TIER_THRESHOLDS.get("rare", 30):
			tier_color = UIStyles.RARITY_COLORS.rare
			tier_text = "[R]"
		else:
			tier_color = UIStyles.RARITY_COLORS.common
			tier_text = "[C]"
		row_data["tier_lbl"].text = tier_text
		row_data["tier_lbl"].add_theme_color_override("font_color", tier_color)

		# Highlight focal stats
		var is_focal: bool = stat_name == focal1 or stat_name == focal2
		row_data["focal_lbl"].text = "*" if is_focal else ""

		# Enable/disable buttons
		row_data["plus_btn"].disabled = available <= 0
		row_data["minus_btn"].disabled = allocated <= 0

	# Update respec cost
	var total_allocated := _skill_data.get_total_allocated_points()
	var svc = _skillacademyservice()
	var respec_cost: int = svc.get_stat_respec_cost(total_allocated) if svc != null else 0
	_stat_respec_button.text = "Respec Stats (%d gold)" % respec_cost
	_stat_respec_button.disabled = total_allocated <= 0

func _on_stat_plus(stat_name: String) -> void:
	if _skill_data == null:
		return

	if _skill_data.allocate_stat_point(stat_name):
		_refresh_stats_tab()
		_notify_stat_changed()

func _on_stat_minus(stat_name: String) -> void:
	if _skill_data == null:
		return

	if _skill_data.deallocate_stat_point(stat_name):
		_refresh_stats_tab()
		_notify_stat_changed()

func _on_stat_respec_pressed() -> void:
	if _skill_data == null:
		return

	var preview: Dictionary = _skillacademyservice().preview_stat_respec(_skill_data)
	var downgrades: Array = preview.get("affected_skills", [])

	if not downgrades.is_empty():
		var msg := "WARNING: The following skills will be DOWNGRADED:\n"
		for d in downgrades:
			msg += "- %s (Lvl %d -> Lvl %d)\n" % [d.get("display_name", ""), d.get("current_level", 0), d.get("downgrade_to", 0)]
		msg += "\nContinue?"
		_stat_warnings_label.text = msg
	else:
		_stat_warnings_label.text = ""

func _notify_stat_changed() -> void:
	# Notify _r_gm() that player stats changed (for derived stat recalculation)
	if _r_gm() and _player_id != "":
		var entity = _entity_svc().get_entity(_player_id)
		if entity and entity.has_method("on_stats_changed"):
			entity.on_stats_changed()

func _build_respec_tab() -> Control:
	var root := VBoxContainer.new()
	root.name = "RespecTab"
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var parts := _scroll_body("RespecScroll")
	var sc: ScrollContainer = parts[0]
	var wrapper: VBoxContainer = parts[1]
	root.add_child(sc)

	var warning := _caption("WARNING: Respeccing will RESET ALL skill upgrades.\nYour consumed books will NOT be returned.\nYou will get all spent skill points back.", "Warning")
	warning.add_theme_color_override("font_color", UIStyles.COLORS.caution)
	wrapper.add_child(warning)

	var divider := HSeparator.new()
	divider.name = "Divider"
	wrapper.add_child(divider)

	var confirm_box := VBoxContainer.new()
	confirm_box.name = "ConfirmBox"
	confirm_box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	wrapper.add_child(confirm_box)

	_respec_label = Label.new()
	_respec_label.name = "RespecLabel"
	_respec_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_respec_label.custom_minimum_size.x = TEXT_MIN_W
	_respec_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_box.add_child(_respec_label)

	_respec_cost_label = Label.new()
	_respec_cost_label.name = "RespecCostLabel"
	_respec_cost_label.theme_type_variation = "CaptionLabel"
	_respec_cost_label.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	confirm_box.add_child(_respec_cost_label)

	_respec_button = Button.new()
	_respec_button.name = "RespecButton"
	_respec_button.text = "Confirm Respec"
	_respec_button.theme_type_variation = "DangerButton"
	_respec_button.custom_minimum_size.y = _row_floor()
	UIStyles.apply_accessibility(_respec_button, "Confirm respec", "Resets every skill upgrade and refunds the spent skill points. Books are not returned.")
	_respec_button.pressed.connect(_on_respec_pressed)
	confirm_box.add_child(_respec_button)

	return root

func _build_footer() -> Control:
	var f := HBoxContainer.new()
	f.custom_minimum_size.y = FOOTER_HEIGHT
	f.name = "Footer"
	f.alignment = BoxContainer.ALIGNMENT_BEGIN

	var pts_lbl := Label.new()
	pts_lbl.name = "PointsLabel"
	pts_lbl.theme_type_variation = "CaptionLabel"
	pts_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pts_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pts_lbl.text = "Skill Points: --"
	pts_lbl.clip_text = true
	pts_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	f.add_child(pts_lbl)

	return f

func _switch_tab(tab_id: int) -> void:
	if tab_id == _active_tab:
		return
	_tab_contents[_active_tab].visible = false

	_active_tab = tab_id
	_tab_contents[tab_id].visible = true
	_tab_buttons[tab_id].button_pressed = true

	_refresh_active_tab()

func _refresh_active_tab() -> void:
	match _active_tab:
		Tab.SKILLS:
			_refresh_skills_tab()
		Tab.BOOKS:
			_refresh_books_tab()
		Tab.UPGRADE:
			_refresh_upgrade_tab()
		Tab.SIGNATURE:
			_refresh_signature_tab()
		Tab.STATS:
			_refresh_stats_tab()
		Tab.RESPEC:
			_refresh_respec_tab()

func _refresh_skills_tab() -> void:
	_skill_buttons.clear()
	if _skill_list == null or not is_instance_valid(_skill_list):
		return
	# Leave the old rows NOW, then free: queue_free alone kept them in the tree
	# for a frame, so a same-frame refresh stacked a second copy of the list.
	_clear_box(_skill_list)

	if not is_instance_valid(_skill_data):
		_skill_list.add_child(_empty_card("No skills to train yet",
			"Open the academy with a character to see its skills."))
		return

	var svc = _skillacademyservice()
	if svc == null:
		_skill_list.add_child(_empty_card("Academy unavailable",
			"The skill academy service is not running."))
		return

	var floor_h: float = _row_floor()
	var catalog_ids: Array = svc.get_catalog_skill_ids()
	for skill_id in catalog_ids:
		var schema: SkillSchema = svc.get_skill_schema(skill_id)
		if schema == null:
			continue

		var current_level: int = _skill_data.get_skill_upgrade_level(skill_id)
		var maxed: bool = current_level >= 5
		var next_tier: String = svc.get_next_tier_name(skill_id, current_level)

		var row := HBoxContainer.new()
		row.name = "SkillRow"
		row.custom_minimum_size.y = maxf(SLOT_SIZE, floor_h)
		row.add_theme_constant_override("separation", int(UIStyles.space("xs")))

		var name_lbl := Label.new()
		name_lbl.name = "SkillName"
		name_lbl.text = schema.display_name
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.custom_minimum_size.x = 0
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.tooltip_text = schema.display_name
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_lbl)

		var level_lbl := Label.new()
		level_lbl.name = "Level"
		level_lbl.text = "%d / 5" % current_level
		level_lbl.custom_minimum_size.x = 80
		level_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(level_lbl)

		var tier_lbl := Label.new()
		tier_lbl.name = "NextTier"
		if maxed:
			tier_lbl.text = "MAX"
			tier_lbl.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		else:
			tier_lbl.text = next_tier.capitalize()
		tier_lbl.custom_minimum_size.x = 100
		tier_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(tier_lbl)

		var select_btn := Button.new()
		select_btn.name = "SelectButton"
		select_btn.text = "Select"
		select_btn.theme_type_variation = "GhostButton"
		select_btn.custom_minimum_size = Vector2(84, floor_h)
		UIStyles.apply_accessibility(select_btn, "Select %s" % schema.display_name,
			"Shows the upgrade for %s on the Upgrade tab." % schema.display_name)
		select_btn.pressed.connect(func(): _select_skill_for_upgrade(skill_id))
		row.add_child(select_btn)
		_skill_buttons.append(select_btn)

		_skill_list.add_child(row)
	if _skill_list.get_child_count() == 0:
		_skill_list.add_child(_empty_card("No skills to train yet",
			"The academy has no upgradable skills for this character."))

func _refresh_books_tab() -> void:
	if _books_list == null or not is_instance_valid(_books_list):
		return
	_clear_box(_books_list)

	var svc = _skillacademyservice()

	# Rebuild buy-picker with current catalog
	if _buy_skill_picker:
		_buy_skill_picker.clear()
		var skill_ids: Array = svc.get_catalog_skill_ids() if svc != null else []
		for sid in skill_ids:
			var schema: SkillSchema = svc.get_skill_schema(sid)
			var label: String = schema.display_name if schema else sid
			_buy_skill_picker.add_item(label)

	# Count books by skill_id + tier
	var book_counts: Dictionary = {}
	for book in _inventory_books:
		if book is SkillBook:
			var key: String = "%s:%d" % [book.book_skill_id, book.book_upgrade_level]
			if not book_counts.has(key):
				book_counts[key] = {"count": 0, "book": book}
			book_counts[key]["count"] += 1

	if book_counts.is_empty():
		_books_list.add_child(_empty_card("No skill books",
			"Buy a common book below, or find higher tier books from bosses and rare spawns."))
		return

	var floor_h: float = _row_floor()
	for key in book_counts:
		var parts: PackedStringArray = key.split(":")
		var skill_id: String = parts[0]
		var level: int = int(parts[1])
		var info: Dictionary = book_counts[key]
		var count: int = info["count"]
		var book: Item = info["book"]

		var row := HBoxContainer.new()
		row.name = "BookRow"
		row.custom_minimum_size.y = maxf(SLOT_SIZE, floor_h)
		row.add_theme_constant_override("separation", int(UIStyles.space("xs")))

		var name_lbl := Label.new()
		name_lbl.name = "BookName"
		name_lbl.text = book.display_name
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.custom_minimum_size.x = 0
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.tooltip_text = book.display_name
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_lbl)

		var tier_lbl := Label.new()
		tier_lbl.name = "Tier"
		tier_lbl.theme_type_variation = "CaptionLabel"
		tier_lbl.text = GameTier.display(level - 1)
		tier_lbl.add_theme_color_override("font_color", book.get_rarity_color())
		tier_lbl.custom_minimum_size.x = 80
		tier_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(tier_lbl)

		var count_lbl := Label.new()
		count_lbl.name = "Count"
		count_lbl.theme_type_variation = "CaptionLabel"
		count_lbl.text = "x%d / 4 needed" % count
		count_lbl.custom_minimum_size.x = 120
		count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(count_lbl)

		_books_list.add_child(row)

func _select_skill_for_upgrade(skill_id: String) -> void:
	_selected_skill_id = skill_id
	_switch_tab(Tab.UPGRADE)

func _refresh_upgrade_tab() -> void:
	if _upgrade_skill_label == null:
		return
	var svc = _skillacademyservice()

	if _selected_skill_id == "":
		_upgrade_skill_label.text = "No skill selected"
		_upgrade_preview_label.text = "Go to the Skills tab and click a skill to upgrade it."
		_upgrade_button.disabled = true
		return

	var schema: SkillSchema = svc.get_skill_schema(_selected_skill_id) if svc != null else null
	if schema == null:
		_upgrade_skill_label.text = "Unknown skill"
		_upgrade_preview_label.text = "This skill is not in the academy catalog."
		_upgrade_button.disabled = true
		return

	var current_level: int = 0
	if is_instance_valid(_skill_data):
		current_level = _skill_data.get_skill_upgrade_level(_selected_skill_id)

	if current_level >= 5:
		_upgrade_skill_label.text = "%s -- MAX LEVEL (5)" % schema.display_name
		_upgrade_preview_label.text = "This skill is fully upgraded."
		_upgrade_button.disabled = true
		return

	_upgrade_skill_label.text = "%s -- Level %d / 5" % [schema.display_name, current_level]

	var preview: Dictionary = svc.get_upgrade_preview(_selected_skill_id, current_level)
	if preview.is_empty() or preview.get("maxed", false):
		_upgrade_preview_label.text = "No more upgrade tiers."
		_upgrade_button.disabled = true
		return

	var tier: String = preview.get("tier", "").capitalize()
	var books_req: int = preview.get("books_required", 4)
	var cumulative: Dictionary = preview.get("cumulative", {})

	# Real newlines: the old strings held an escaped backslash, so the preview
	# printed a literal backslash-n between its lines.
	var preview_text := "Next upgrade: %s tier (%d books needed)\n" % [tier, books_req]
	preview_text += "Effect at level %d:\n" % preview.get("next_level", 0)
	for key in cumulative:
		var pct: float = (cumulative[key] - 1.0) * 100.0
		var sign: String = "+" if pct >= 0 else ""
		preview_text += "  %s: %s%.1f%%\n" % [key, sign, pct]
	preview_text += "\nSkill points available: "
	if is_instance_valid(_skill_data):
		preview_text += "%d" % _skill_data.get_available_skill_points()
	else:
		preview_text += "--"
	_upgrade_preview_label.text = preview_text

	_upgrade_button.disabled = false

func _on_upgrade_pressed() -> void:
	if _selected_skill_id == "" or not is_instance_valid(_skill_data):
		return

	var result: Dictionary = _skillacademyservice().apply_upgrade(
		_player_id, _selected_skill_id, _skill_data, _inventory_books
	)

	if result.get("success", false):
		show_notification("Upgraded %s to level %d!" % [_selected_skill_id, result.get("new_level", "?")])
		_inventory_books = result.get("remaining_books", [])
		_refresh_all()
	else:
		show_notification("Upgrade failed: %s" % result.get("reason", "Unknown error"), false)

func _refresh_signature_tab() -> void:
	if _signature_list == null or not is_instance_valid(_signature_list):
		return
	_clear_box(_signature_list)

	if not is_instance_valid(_skill_data):
		if _signature_info != null and is_instance_valid(_signature_info):
			_signature_info.remove_theme_color_override("font_color")
			_signature_info.text = "Character data unavailable."
		_signature_list.add_child(_empty_card("No signatures to show",
			"Open the academy with a character to see its signature abilities."))
		return

	var svc = _skillacademyservice()
	if svc == null:
		_signature_list.add_child(_empty_card("Academy unavailable",
			"The skill academy service is not running."))
		return

	# Get player level from entity
	var player_level: int = 1
	var player: Node = _entity_svc().get_entity(_player_id) if _entity_svc() else null
	if player and "level" in player:
		player_level = player.level

	var info: Dictionary = svc.get_signature_info(_skill_data, player_level)

	# Update info text based on state. The colour override is cleared first:
	# the success ink used to stay on the line after the state changed.
	if _signature_info != null and is_instance_valid(_signature_info):
		_signature_info.remove_theme_color_override("font_color")
		if info.get("must_select", false):
			_signature_info.text = "You reached level 10! Choose your signature ability. First selection is FREE."
			_signature_info.add_theme_color_override("font_color", UIStyles.COLORS.success)
		elif info.get("can_change", false):
			var cost: int = info.get("change_cost", 1000)
			var free_text: String = " (FREE)" if info.get("is_free", false) else " (%d gold)" % cost
			_signature_info.text = "Your signature: %s. Click another to change it.%s" % [
				info.get("active_signature", "None"),
				free_text
			]
		else:
			_signature_info.text = "Reach level 10 to unlock signature selection."

	# Populate signature list
	var available_sigs: Array = info.get("available_signatures", [])
	if available_sigs.is_empty():
		_signature_list.add_child(_empty_card("No signatures available",
			"This class has no signature abilities yet."))
		return
	var floor_h: float = _row_floor()
	for sig_info in available_sigs:
		var sig_id: String = sig_info.get("skill_id", "")
		var display_name: String = sig_info.get("display_name", sig_id)
		var desc: String = sig_info.get("description", "")
		var is_active: bool = sig_info.get("is_active", false)
		var is_locked: bool = sig_info.get("is_locked", true)

		var card := PanelContainer.new()
		card.name = "SignatureCard"
		card.theme_type_variation = "CardPanel"
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var card_inner := VBoxContainer.new()
		card_inner.name = "Body"
		card_inner.add_theme_constant_override("separation", int(UIStyles.space("xs")))
		card.add_child(card_inner)

		var name_row := HBoxContainer.new()
		name_row.name = "NameRow"
		name_row.add_theme_constant_override("separation", int(UIStyles.space("xs")))
		card_inner.add_child(name_row)

		var name_lbl := Label.new()
		name_lbl.name = "Name"
		name_lbl.text = display_name
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.custom_minimum_size.x = 0
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.tooltip_text = display_name
		if is_active:
			name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.success)
		name_row.add_child(name_lbl)

		# The state word reads as a caption column, not a bracketed tag.
		var state_lbl := Label.new()
		state_lbl.name = "StateLabel"
		state_lbl.theme_type_variation = "CaptionLabel"
		state_lbl.text = "Active" if is_active else ("Locked" if is_locked else "Available")
		state_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if is_active:
			state_lbl.add_theme_color_override("font_color", UIStyles.COLORS.success)
		elif is_locked:
			state_lbl.add_theme_color_override("font_color", UIStyles.COLORS.warning)
		name_row.add_child(state_lbl)

		var desc_lbl := Label.new()
		desc_lbl.name = "Description"
		desc_lbl.text = desc
		desc_lbl.theme_type_variation = "CaptionLabel"
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.custom_minimum_size.x = TEXT_MIN_W
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_inner.add_child(desc_lbl)

		if is_locked:
			var locked_lbl := Label.new()
			locked_lbl.name = "LockedLabel"
			locked_lbl.theme_type_variation = "CaptionLabel"
			locked_lbl.text = "Unlock at level 10"
			locked_lbl.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			card_inner.add_child(locked_lbl)
		else:
			var select_btn := Button.new()
			select_btn.name = "SelectButton"
			select_btn.custom_minimum_size.y = floor_h
			if is_active:
				select_btn.text = "Active"
				select_btn.theme_type_variation = "GhostButton"
				select_btn.disabled = true
			elif info.get("is_free", false):
				select_btn.text = "Select (FREE)"
				select_btn.theme_type_variation = "PrimaryButton"
			else:
				select_btn.text = "Select (%d gold)" % int(info.get("change_cost", 1000))
				select_btn.theme_type_variation = "GoldButton"
			UIStyles.apply_accessibility(select_btn, "Select %s" % display_name,
				"Makes %s your signature ability." % display_name)
			select_btn.pressed.connect(func(): _on_signature_selected(sig_id))
			card_inner.add_child(select_btn)

		_signature_list.add_child(card)

func _refresh_respec_tab() -> void:
	if _respec_label == null or _respec_button == null:
		return
	if not is_instance_valid(_skill_data):
		_respec_label.text = "Character data unavailable."
		if _respec_cost_label != null:
			_respec_cost_label.text = ""
		_respec_button.disabled = true
		return

	var total_spent: int = _skill_data.spent_skill_points
	if total_spent == 0:
		_respec_label.text = "No skill points spent. Nothing to reset."
		if _respec_cost_label != null:
			_respec_cost_label.text = ""
		_respec_button.disabled = true
	else:
		var svc = _skillacademyservice()
		var cost: int = svc.get_respec_cost(total_spent) if svc != null else 0
		_respec_label.text = "You have spent %d skill points on %d upgrade levels." % [total_spent, _skill_data.get_total_upgrade_levels()]
		if _respec_cost_label != null:
			_respec_cost_label.text = "Respec cost: %d gold" % cost
		_respec_button.disabled = false

func _on_signature_selected(sig_id: String) -> void:
	if sig_id == "" or not is_instance_valid(_skill_data):
		return

	var player_level: int = 1
	var player: Node = _entity_svc().get_entity(_player_id) if _entity_svc() else null
	if player and "level" in player:
		player_level = player.level

	var gold: int = 0
	var inventory: Node = null
	if player and player.inventory_component:
		inventory = player.inventory_component
		gold = inventory.get_gold()

	var result: Dictionary = _skillacademyservice().change_signature(
		_player_id, _skill_data, sig_id, player_level, gold, inventory
	)

	if result.get("success", false):
		var msg: String = "Signature set to %s!" % sig_id
		if result.get("cost", 0) > 0:
			msg += " (-%d gold)" % result.get("cost", 0)
		show_notification(msg)
		_refresh_all()
	else:
		show_notification("Failed to change signature: %s" % result.get("reason", "Unknown error"), false)

func _on_respec_pressed() -> void:
	if not is_instance_valid(_skill_data):
		return

	var player: Node = _entity_svc().get_entity(_player_id)
	if not player or not player.inventory_component:
		return
	var inventory: Node = player.inventory_component
	var gold: int = inventory.get_gold()

	var result: Dictionary = _skillacademyservice().respec(_player_id, _skill_data, gold, player)
	if result.get("success", false):
		show_notification("Respec complete. %d points refunded for %d gold." % [result.get("points_refunded", 0), result.get("cost", 0)])
		_refresh_all()
	else:
		show_notification("Respec failed: %s" % result.get("reason", "Unknown error"), false)

func _on_buy_book_pressed() -> void:
	if not _buy_skill_picker or _buy_skill_picker.selected < 0:
		return

	var skill_ids: Array = _skillacademyservice().get_catalog_skill_ids()
	if _buy_skill_picker.selected >= skill_ids.size():
		return

	var skill_id: String = skill_ids[_buy_skill_picker.selected]
	var player: Node = _entity_svc().get_entity(_player_id)
	if not player or not player.inventory_component:
		_buy_result_label.text = "Cannot access inventory."
		return

	var inventory: InventoryComponent = player.inventory_component
	var gold: int = inventory.get_gold()

	var result: Dictionary = _skillacademyservice().purchase_book(_player_id, skill_id, gold)
	if result.get("success", false):
		inventory.remove_gold(result.get("cost", 0))
		var book: Item = result.get("book")
		if book and inventory.add_item(book):
			_inventory_books.append(book)
			_buy_result_label.text = "Purchased: %s" % book.display_name
			_buy_result_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
			_refresh_books_tab()
		else:
			_buy_result_label.text = "Purchased but inventory full -- gold refunded."
			_buy_result_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
			inventory.add_gold(result.get("cost", 0))
	else:
		_buy_result_label.text = result.get("reason", "Purchase failed")
		_buy_result_label.add_theme_color_override("font_color", UIStyles.COLORS.error)

func _on_buy_mythic_book_pressed() -> void:
	if not _buy_skill_picker or _buy_skill_picker.selected < 0:
		return
	var skill_ids: Array = _skillacademyservice().get_catalog_skill_ids()
	if _buy_skill_picker.selected >= skill_ids.size():
		return
	var skill_id: String = skill_ids[_buy_skill_picker.selected]
	var player: Node = _entity_svc().get_entity(_player_id)
	if not player or not player.inventory_component:
		_buy_result_label.text = "Cannot access inventory."
		return
	var inventory: InventoryComponent = player.inventory_component
	var result: Dictionary = _skillacademyservice().purchase_mythic_book_with_shards(_player_id, skill_id, inventory)
	if result.get("success", false):
		var book: Item = result.get("book")
		if book:
			_inventory_books.append(book)
			_buy_result_label.text = "Purchased: %s" % book.display_name
			_buy_result_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
			_refresh_books_tab()
	else:
		_buy_result_label.text = result.get("reason", "Purchase failed")
		_buy_result_label.add_theme_color_override("font_color", UIStyles.COLORS.error)

func _refresh_all() -> void:
	_refresh_skills_tab()
	_refresh_books_tab()
	_refresh_upgrade_tab()
	_refresh_signature_tab()
	_refresh_stats_tab()
	_refresh_respec_tab()
	_refresh_footer()

func _refresh_footer() -> void:
	var panel: PanelContainer = get_panel()
	if not panel:
		return
	var footer: HBoxContainer = panel.get_node_or_null("Main/Footer")
	if not footer:
		return
	var pts_lbl: Label = footer.get_node_or_null("PointsLabel")
	if pts_lbl == null:
		return
	if is_instance_valid(_skill_data):
		var earned: int = _skill_data.get_earned_skill_points()
		var spent: int = _skill_data.spent_skill_points
		var available: int = _skill_data.get_available_skill_points()
		pts_lbl.text = "Skill Points: %d earned | %d spent | %d available" % [earned, spent, available]
		pts_lbl.tooltip_text = pts_lbl.text
	else:
		pts_lbl.text = "Skill Points: --"
		pts_lbl.tooltip_text = ""

func _process(_delta: float) -> void:
	if not _proximity_enabled or _npc_position == Vector3.ZERO:
		set_process(false)
		return
	if not visible:
		# Shut by any route: the arm belonged to that visit (see
		# BlacksmithUI._process -- left armed, it re-closed every frame).
		_proximity_enabled = false
		set_process(false)
		return
	var player := _get_local_player()
	if player == null:
		return
	if player.global_position.distance_to(_npc_position) > _max_interact_distance:
		close()
		if _notify_svc():
			var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
			_notify_svc().notify(NotifKind.CUSTOM, "Moved too far from the trainer.",
				"SkillAcademyUI", "sac_out_of_range", {}, _player_id)


func _get_local_player() -> Node:
	if _pm() and _pm().has_method("get_local_player"):
		return _pm().get_local_player()
	return null


func _on_open() -> void:
	_seat_in_canvas()
	# MenuManager opens panels through open(player_id) and does NOT call
	# load_player_context(); the globe body's own door calls
	# open_with_context(). Resolve the live sheet on the menu door too, or
	# every tab opens empty because _skill_data stays null.
	var from_caller: bool = _context_from_caller
	_context_from_caller = false
	if not from_caller or not is_instance_valid(_skill_data):
		var pid: String = _resolve_context_player_id()
		load_player_context(pid)
	_refresh_all()


func _resolve_context_player_id() -> String:
	if _player_id != "":
		return _player_id
	if _pm() != null and _pm().has_method("get_local_player_id"):
		_player_id = str(_pm().get_local_player_id())
	if _player_id == "" and _pm() != null and _pm().has_method("get_local_player"):
		var local = _pm().get_local_player()
		if local != null and "entity_id" in local:
			_player_id = str(local.entity_id)
	if _player_id == "" and _r_gm() != null:
		var gm = _r_gm()
		if "selected_character_data" in gm and gm.selected_character_data != null:
			var cd = gm.selected_character_data
			if "character_id" in cd:
				_player_id = str(cd.character_id)
	return _player_id


func set_npc_proximity(pos: Vector3) -> void:
	_npc_position = pos
	_proximity_enabled = true
	set_process(true)


func open_with_context(player_id: String, skill_data: CharacterData, inventory_books: Array) -> void:
	_skill_data = skill_data
	_inventory_books = inventory_books
	_selected_skill_id = ""
	_context_from_caller = true
	open(player_id)


## Load skill data and inventory from the current player context.
## Called by player_controller when opening the UI.
func load_player_context(player_id: String) -> void:
	_player_id = player_id
	_skill_data = null
	_inventory_books = []

	var es = _entity_svc()
	var player_entity = es.get_entity(player_id) if es != null and es.has_method("get_entity") else null
	if player_entity == null and _pm() != null and _pm().has_method("get_local_player"):
		player_entity = _pm().get_local_player()
	# NOTE: Node has no .has(); use the `in` operator (4.7.2).
	if player_entity != null and "character_data" in player_entity and player_entity.character_data != null:
		_skill_data = player_entity.character_data
	# A PlayerBase body has no character_data field; the selected sheet is
	# the same one its door in globe_player reads.
	if not is_instance_valid(_skill_data):
		var gm = _r_gm()
		if gm != null and "selected_character_data" in gm and gm.selected_character_data != null:
			_skill_data = gm.selected_character_data

	# get_player_items() never existed; the registered InventoryComponent is
	# the authoritative item store. Fall back to the live body's bag when the
	# service has no entry for the id yet.
	var inv = null
	if _inv_svc() != null and _inv_svc().has_method("get_inventory"):
		inv = _inv_svc().get_inventory(player_id)
	if inv == null and player_entity != null and "inventory_component" in player_entity:
		var comp = player_entity.inventory_component
		if comp != null and comp.has_method("get_all_items"):
			inv = comp
	if inv != null and inv.has_method("get_all_items"):
		var inv_items: Array = inv.get_all_items()
		for item in inv_items:
			if item is SkillBook:
				_inventory_books.append(item)
