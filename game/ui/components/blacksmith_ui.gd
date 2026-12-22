## BlacksmithUI - Equipment repair interface
## Opened when player interacts with an NPC that has a blacksmith offering.
## Shows repairable equipment, costs, and executes repairs via BlacksmithService.
extends "res://ui/components/ui_panel.gd"

class_name BlacksmithUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")
const RepairBalanceData = preload("res://core/schemas/repair_balance_data.gd")

## The forge pickers' own spoken sentences. A picker disabled for a missing
## ingredient reads the gate's reason instead, so the description never
## invites a choice the board has already closed.
const PICKER_DESC: Dictionary = {
	"ForgeTarget": "The weapon or armor you want to forge. It stays; only the sacrifice burns.",
	"ForgeSacrifice": "A piece of the same tier with a stronger primary stat. It burns either way.",
	"ForgeOre": "Raw stock from your bag. The ore's grade bends the odds.",
}
const REPAIR_BTN_DESC: String = "Repairs every listed item you can pay for, and takes the gold."
const FORGE_BTN_DESC: String = "Burns the chosen sacrifice and one ore and tries to raise the target a level."

var _inventory: InventoryComponent = null
var _offers_discount: bool = true
var _cost_modifier: float = 1.0

var _npc_position: Vector3 = Vector3.ZERO
var _proximity_enabled: bool = false

## Context passed by the player body at interaction time. Assigns the
## repair list's inventory source and the NPC's pricing. Previously
## player_controller called open_with_context(), a method this class
## never had, so the context silently never applied and _inventory
## stayed null (repair list always empty).
func open_with_context(player_id: String, inventory: InventoryComponent,
		cost_modifier: float = 1.0, offers_discount: bool = true) -> void:
	_inventory = inventory
	_cost_modifier = cost_modifier
	_offers_discount = offers_discount
	open(player_id)
	_refresh_items()

## MenuManager hotkey path: no NPC context, just the player's bag so
## the repair list has a data source.
func set_inventory(inventory: InventoryComponent) -> void:
	_inventory = inventory
	_refresh_items()

var _item_list: VBoxContainer
var _total_label: Label
var _gold_label: Label
var _repair_btn: Button
var _close_btn: Button

## THE FORGE ROW. The smithy owns the forge verb service-side
## (`BlacksmithService.attempt_upgrade`), but the panel only ever offered
## repair, so the NPC menu leg `reforge` named a `reforge` panel nobody
## registered and opened nothing. The player picks target / sacrifice / ore
## from the bag here and the SERVICE judges every gate -- this panel restates
## no tier, no stat and no chance law.
var _target_pick: OptionButton
var _sacrifice_pick: OptionButton
var _ore_pick: OptionButton
var _forge_btn: Button
var _forge_answer: Label
## The missing-materials line under "The Forge" heading: an empty picker is a
## blank box, so the board says in words what the bag lacks.
var _forge_hint: Label
## The bulk-discount badge: its words follow the live preview and the repair
## pricing record, never a fixed "10% OFF!" built once at setup.
var _discount_badge: Label = null
## The last answer the forge service gave, so a gate (and a support report)
## can read it back instead of scraping the label.
var _last_forge: Dictionary = {}

## Repair row columns: one right edge for durability and one for cost across
## every row, so the numbers read as a column and not a ragged edge.
const DUR_COL_W: float = 52.0
const COST_COL_W: float = 56.0

func _setup_panel() -> void:
	set_title("The Smithy")
	set_panel_size(Vector2(420, 640))

## One shade darker than the base sheet; re-style the base box.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

func _ready() -> void:
	super._ready()
	set_interior_art("res://ui/textures/interiors/interior_blacksmith.webp")
	_setup_accessibility()
	set_process(false)


## ============================================================================
## ACCESSIBILITY
## ============================================================================

## The panel's own accessibility pass, run after UIPanel._ready built the
## content box. The smithy is a list plus one action, and neither said so: the
## item list was a node name and "Repair All" never said what it repairs.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "The Smithy",
		"Your repairable gear with its durability and cost, and the repair action.",
		focus_mode)
	if _item_list != null:
		UIStyles.apply_accessibility(_item_list, "Repairable items",
			"One row per item, with its durability, its repair cost, and whether you can afford it.",
			_item_list.focus_mode)
	if _repair_btn != null:
		UIStyles.apply_accessibility(_repair_btn, "Repair all",
			REPAIR_BTN_DESC, _repair_btn.focus_mode)
	if _close_btn != null:
		UIStyles.apply_accessibility(_close_btn, "Close the smithy",
			"Closes this panel. Walking away from the smith closes it too.",
			_close_btn.focus_mode)
	if _target_pick != null:
		UIStyles.apply_accessibility(_target_pick, "Forge target",
			str(PICKER_DESC["ForgeTarget"]), _target_pick.focus_mode)
	if _sacrifice_pick != null:
		UIStyles.apply_accessibility(_sacrifice_pick, "Forge sacrifice",
			str(PICKER_DESC["ForgeSacrifice"]), _sacrifice_pick.focus_mode)
	if _ore_pick != null:
		UIStyles.apply_accessibility(_ore_pick, "Forge ore",
			str(PICKER_DESC["ForgeOre"]), _ore_pick.focus_mode)
	if _forge_btn != null:
		UIStyles.apply_accessibility(_forge_btn, "Forge",
			FORGE_BTN_DESC, _forge_btn.focus_mode)
	if _forge_answer != null:
		UIStyles.apply_accessibility(_forge_answer, "Forge answer",
			"The forge's own answer to your last attempt.",
			_forge_answer.focus_mode)
		# The answer is the result the player waits for: mark it a polite live
		# region so a screen reader speaks the forge's verdict unprompted.
		UIStyles.set_live_region(_forge_answer, UIStyles.LIVE_POLITE)
	if _forge_hint != null:
		UIStyles.apply_accessibility(_forge_hint, "Forge materials",
			"What the forge still needs from your bag.", Control.FOCUS_NONE)

## THE SETTINGS REACH THE SMITHY. UIPanel's body takes the three flags and
## repaints the panel (high contrast, text scale); the old override restyled
## focus on three buttons and walked a list of PanelContainer rows carrying
## ItemName / Durability / Cost labels this panel never built (a repair row is
## an HBox of labels), then never called the base -- so high contrast and the
## text-scale slider left this board unchanged. The theme's focus style
## already follows every button, so the base body is the whole law here.
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	super.update_accessibility_settings(high_contrast, text_scale, reduce_motion)


func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main") as VBoxContainer
	if not main:
		return

	var gold_row := HBoxContainer.new()
	gold_row.name = "GoldRow"
	gold_row.custom_minimum_size.y = 32
	main.add_child(gold_row)

	var gold_title := Label.new()
	gold_title.text = "Your Gold: "
	gold_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gold_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	gold_row.add_child(gold_title)

	_gold_label = Label.new()
	_gold_label.text = "0"
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_row.add_child(_gold_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_row.add_child(spacer)

	_discount_badge = Label.new()
	_discount_badge.name = "DiscountBadge"
	_discount_badge.theme_type_variation = "CaptionLabel"
	_discount_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_discount_badge.text = ""
	_discount_badge.visible = false
	_discount_badge.add_theme_color_override("font_color", UIStyles.COLORS.success)
	gold_row.add_child(_discount_badge)
	_update_discount_badge({})

	# The repair list is the ONLY row that takes the board's free height, so an
	# empty list is a stated state that fills its box -- the old fixed 160 px
	# scroll held a 140 px card that drew 160 px wide at the left edge, with a
	# blank band under it before "Total".
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "RepairScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 140
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)

	_item_list = VBoxContainer.new()
	_item_list.name = "RepairList"
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_item_list.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	scroll.add_child(_item_list)

	var summary_row := HBoxContainer.new()
	summary_row.name = "SummaryRow"
	summary_row.custom_minimum_size.y = 36
	main.add_child(summary_row)

	var summary_title := Label.new()
	summary_title.text = "Total: "
	summary_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	summary_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	summary_row.add_child(summary_title)

	_total_label = Label.new()
	_total_label.text = "0 g"
	_total_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_total_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	summary_row.add_child(_total_label)

	# The action row: the forward verb is the board's one green button and
	# Close a ghost chip, the Bank's own Deposit / Close family so the two
	# boards read alike. Both are tap targets.
	var row_h: float = maxf(44.0, UIStyles.tap_floor())
	var btn_row := HBoxContainer.new()
	btn_row.name = "Actions"
	btn_row.custom_minimum_size.y = row_h
	btn_row.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	main.add_child(btn_row)

	_repair_btn = Button.new()
	_repair_btn.name = "RepairAllButton"
	_repair_btn.text = "Repair All"
	_repair_btn.theme_type_variation = "PrimaryButton"
	_repair_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_repair_btn.custom_minimum_size.y = row_h
	_repair_btn.pressed.connect(_on_repair_all_pressed)
	btn_row.add_child(_repair_btn)

	_close_btn = Button.new()
	_close_btn.name = "CloseFooterButton"
	_close_btn.text = "Close"
	_close_btn.theme_type_variation = "GhostButton"
	_close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_btn.custom_minimum_size.y = row_h
	_close_btn.pressed.connect(close)
	btn_row.add_child(_close_btn)

	# The forge is a second section, so it opens on a rule under the same gold
	# section heading Market's three sections use.
	var forge_rule := HSeparator.new()
	forge_rule.name = "ForgeRule"
	main.add_child(forge_rule)

	var forge_title := Label.new()
	forge_title.name = "ForgeTitle"
	forge_title.text = "The Forge"
	_style_section_heading(forge_title)
	main.add_child(forge_title)

	# The missing-materials line: an empty picker draws a blank box, so the
	# board names what the bag lacks and hides the line once all three are
	# ready (nothing to show draws nothing).
	# ONE line with an ellipsis, never autowrap: an autowrap Label reports its
	# minimum height for its CURRENT width, and a fresh/hidden label is 0 wide,
	# so "No ore in your bag." was measured 777 px tall and the whole board
	# grew to 1316 before the first layout pass.
	_forge_hint = Label.new()
	_forge_hint.name = "ForgeHint"
	_forge_hint.theme_type_variation = "CaptionLabel"
	_forge_hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_forge_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_forge_hint.clip_text = true
	_forge_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_forge_hint.visible = false
	main.add_child(_forge_hint)

	var forge_grid := GridContainer.new()
	forge_grid.name = "ForgeGrid"
	forge_grid.columns = 2
	forge_grid.add_theme_constant_override("h_separation", int(UIStyles.space("sm")))
	forge_grid.add_theme_constant_override("v_separation", int(UIStyles.space("xs")))
	main.add_child(forge_grid)

	_target_pick = _forge_picker("ForgeTarget")
	forge_grid.add_child(_picker_label("Target"))
	forge_grid.add_child(_target_pick)
	_sacrifice_pick = _forge_picker("ForgeSacrifice")
	forge_grid.add_child(_picker_label("Sacrifice"))
	forge_grid.add_child(_sacrifice_pick)
	_ore_pick = _forge_picker("ForgeOre")
	forge_grid.add_child(_picker_label("Ore"))
	forge_grid.add_child(_ore_pick)

	_forge_btn = Button.new()
	_forge_btn.name = "ForgeButton"
	_forge_btn.text = "Forge"
	_forge_btn.theme_type_variation = "GoldButton"
	_forge_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_forge_btn.custom_minimum_size.y = row_h
	_forge_btn.pressed.connect(_on_forge_pressed)
	main.add_child(_forge_btn)

	_forge_answer = Label.new()
	_forge_answer.name = "ForgeAnswer"
	_forge_answer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_forge_answer.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_forge_answer)

## One section heading style for The Forge, the gold label rung Market's three
## market sections share.
func _style_section_heading(label: Label) -> void:
	label.add_theme_font_size_override("font_size", int(UIStyles.font_rung("label")))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)

func _process(_delta: float) -> void:
	if not _proximity_enabled or _npc_position == Vector3.ZERO:
		set_process(false)
		return
	if not visible:
		# Shut by any route (Close, X, walk-away, MenuManager hiding it):
		# the arm belonged to that visit. Left armed, a walk-away re-closed
		# the shut panel every frame and the next open elsewhere (the home
		# station) was shut on its first frame.
		_proximity_enabled = false
		set_process(false)
		return
	var player := _get_local_player()
	if player == null:
		return
	# Use canonical distance check with configurable threshold (it closes
	# the panel itself)
	if not check_interact_distance(player.global_position, _npc_position):
		var ns = get_node_or_null("/root/NotificationService")
		if ns:
			var NotifKind = load("res://core/notifications/notification_kind.gd").NotifKind
			ns.notify(NotifKind.CUSTOM, "Moved too far from the blacksmith.",
				"BlacksmithUI", "bs_out_of_range", {}, _player_id)



func _on_open() -> void:
	# A small boot glass bakes a larger canvas tap floor into the buttons and
	# pickers: re-read the live floor on open and on every resize.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor_sizes):
		vp.size_changed.connect(_refresh_floor_sizes)
	_refresh_floor_sizes()
	_refresh_items()

	var bs = get_node_or_null("/root/BlacksmithService")
	if not bs:
		return
	if bs.has_signal("repair_completed"):
		if not bs.repair_completed.is_connected(_on_repair_completed):
			bs.repair_completed.connect(_on_repair_completed)
	if bs.has_signal("repair_failed"):
		if not bs.repair_failed.is_connected(_on_repair_failed):
			bs.repair_failed.connect(_on_repair_failed)
	var inv = get_node_or_null("/root/InventoryService")
	if inv:
		# InventoryService has no inventory_updated signal (that is on the
		# per-player InventoryComponent); subscribe to the component's
		# item signals instead so the list refreshes on changes.
		var comp = inv.get_inventory(_player_id) if inv.has_method("get_inventory") else null
		if comp:
			if not comp.item_added.is_connected(_on_inventory_changed):
				comp.item_added.connect(_on_inventory_changed)
			if not comp.item_removed.is_connected(_on_inventory_changed):
				comp.item_removed.connect(_on_inventory_changed)
			if not comp.gold_changed.is_connected(_on_inventory_changed):
				comp.gold_changed.connect(_on_inventory_changed)


func set_npc_proximity(pos: Vector3) -> void:
	_npc_position = pos
	_proximity_enabled = true
	set_process(true)


func open_for_player(player_id: String) -> void:
	open(player_id)
	_refresh_items()


## Re-read the live tap floor on the smithy's buttons and forge pickers. The
## pickers drew 23 px at 1280x720 (under the 44 px finger floor); the floor
## returns on resize the same way the header X does.
func _refresh_floor_sizes() -> void:
	var row_h: float = maxf(44.0, UIStyles.tap_floor())
	for btn in [_repair_btn, _close_btn, _forge_btn]:
		if btn != null and is_instance_valid(btn):
			(btn as Control).custom_minimum_size.y = row_h
	var pick_h: float = maxf(36.0, UIStyles.tap_floor())
	for pick in [_target_pick, _sacrifice_pick, _ore_pick]:
		if pick != null and is_instance_valid(pick):
			(pick as Control).custom_minimum_size.y = pick_h
	var panel := get_panel()
	if panel != null:
		var actions := panel.get_node_or_null("Main/Actions") as Control
		if actions != null:
			actions.custom_minimum_size.y = row_h

func toggle_for_player(player_id: String) -> void:
	toggle(player_id)

func _on_repair_all_pressed() -> void:
	if not _player_id or _inventory == null:
		return
	var bs = get_node_or_null("/root/BlacksmithService")
	if not bs:
		return
	if int(_repair_preview().get("item_count", 0)) == 0:
		show_notification("No items need repair", false)
		return
	# The service checks the purse, charges, repairs, and answers through
	# repair_completed / repair_failed (refresh / toast below).
	bs.repair_all_equipped(_player_id, _inventory, _offers_discount)


## The ONE repair law is BlacksmithService's: it prices and repairs the
## EQUIPPED gear (what combat wears down). The panel used to carry a private
## copy that read a `durability` field Item does not have (it is
## current_durability), scanned the bag instead of the equipment, totalled a
## different formula from the one the service charges, and repaired through
## PlayerManager.has_player()/BlacksmithService.repair_all(), which do not
## exist -- so a worn blade never listed and Repair All could not run.
func _repair_preview() -> Dictionary:
	var bs = get_node_or_null("/root/BlacksmithService")
	if bs == null or _inventory == null:
		return {}
	return bs.get_repair_preview(_inventory, _offers_discount)


## The forge's shelf: gear for target and sacrifice (the two classes the
## service upgrades), raw stock for ore. Categorised by the item's own
## ItemCategory, never by an id prefix.
func _bag_items_by(category: int) -> Array:
	var out: Array = []
	if _inventory == null or not _inventory.has_method("get_all_items"):
		return out
	for item in _inventory.get_all_items():
		if item == null:
			continue
		if int(item.get("item_category")) == category:
			out.append(item)
	return out

func _forge_picker(row_name: String) -> OptionButton:
	var pick := OptionButton.new()
	pick.name = row_name
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.focus_mode = Control.FOCUS_ALL
	pick.custom_minimum_size.y = maxf(36.0, UIStyles.tap_floor())
	pick.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, _high_contrast))
	return pick

func _picker_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	return lbl

func _refresh_forge_picks() -> void:
	for pick in [_target_pick, _sacrifice_pick]:
		if pick == null:
			continue
		pick.clear()
		for category in [0, 1]:  # ItemCategory.WEAPON, ItemCategory.ARMOR
			for item in _bag_items_by(category):
				pick.add_item(str(item.display_name))
				pick.set_item_metadata(pick.item_count - 1, item)
	if _ore_pick != null:
		_ore_pick.clear()
		for item in _bag_items_by(4):  # ItemCategory.RESOURCE
			_ore_pick.add_item(str(item.display_name))
			_ore_pick.set_item_metadata(_ore_pick.item_count - 1, item)
	_apply_forge_gate()

## What the bag lacks for a forge attempt, as words. An empty OptionButton
## draws a blank box, so the board names the missing stock and disables the
## pickers and the Forge button, and the gate is visible before the press
## (the Trade board's law). The pickers keep their real item counts: a bag
## with gear lists the gear, never a placeholder row.
func _forge_gate_reason() -> String:
	if _inventory == null:
		return "Your bag cannot be read right now."
	var needs_gear: bool = _target_pick == null or _target_pick.item_count == 0
	var needs_ore: bool = _ore_pick == null or _ore_pick.item_count == 0
	if needs_gear and needs_ore:
		return "No weapon, armor or ore in your bag."
	if needs_gear:
		return "No weapon or armor in your bag."
	if needs_ore:
		return "No ore in your bag."
	return ""

## Push the gate onto the three pickers, the hint line and the Forge button.
func _apply_forge_gate() -> void:
	var reason := _forge_gate_reason()
	for pick in [_target_pick, _sacrifice_pick, _ore_pick]:
		if pick == null:
			continue
		pick.disabled = pick.item_count == 0
		pick.tooltip_text = reason if pick.item_count == 0 else ""
		var base: String = str(PICKER_DESC.get(String(pick.name), ""))
		var pick_desc: String = reason if pick.disabled else base
		if pick_desc != "":
			UIStyles.apply_accessibility(pick, str(pick.get("accessibility_name")), pick_desc, pick.focus_mode)
	if _forge_hint != null:
		_forge_hint.text = reason
		_forge_hint.visible = reason != ""
	if _forge_btn != null:
		_forge_btn.disabled = reason != ""
		_forge_btn.tooltip_text = reason
		UIStyles.apply_accessibility(_forge_btn, "Forge",
			reason if reason != "" else FORGE_BTN_DESC, _forge_btn.focus_mode)

func _picked(pick: OptionButton):
	if pick == null or pick.selected < 0 or pick.item_count == 0:
		return null
	return pick.get_item_metadata(pick.selected)

## THE FORGE DOOR. `target`, `sacrifice` and `ore` are real Item resources
## picked from the bag. BlacksmithService owns every gate (class, tier,
## superior stat, ore grade, bag membership, the roll), so this door only
## carries the pick and reports the service's own answer.
func forge_selected(target, sacrifice, ore) -> Dictionary:
	var bs = get_node_or_null("/root/BlacksmithService")
	if bs == null or not bs.has_method("attempt_upgrade"):
		_last_forge = {"ok": false, "reason": "forge_unbalanced"}
	elif _inventory == null:
		_last_forge = {"ok": false, "reason": "no_purse"}
	else:
		_last_forge = bs.attempt_upgrade(_player_id, _inventory, target, sacrifice, ore)
	_show_forge_answer(_last_forge, target)
	_refresh_items()
	return _last_forge

func _on_forge_pressed() -> void:
	if _player_id.is_empty():
		return
	forge_selected(_picked(_target_pick), _picked(_sacrifice_pick), _picked(_ore_pick))

## The service's refusals are CODES; a player needs the sentence. `forge_ate_it`
## is not a refusal -- the sacrifice is gone and the target may have dropped a
## level -- so it gets its own words.
const FORGE_WORDS := {
	"forge_unbalanced": "The forge has no balance record.",
	"no_materials": "Pick a target, a sacrifice and an ore.",
	"not_upgradable": "Only weapons and armor can be forged.",
	"hard_cap": "That piece is already at the forge's hard cap.",
	"tier_mismatch": "The sacrifice must be the same tier as the target.",
	"sacrifice_not_superior": "The sacrifice must be stronger than the target.",
	"no_purse": "The bag cannot be read.",
	"ore_not_in_bag": "The ore is not in your bag.",
	"sacrifice_not_in_bag": "The sacrifice is not in your bag.",
}

func _show_forge_answer(answer: Dictionary, target) -> void:
	var piece := str(target.display_name) if target != null else "the piece"
	var reason := str(answer.get("reason", ""))
	var ok := bool(answer.get("ok", false))
	var words := ""
	if ok:
		words = "Forged %s to level %d." % [piece, int(answer.get("new_level", 0))]
	elif reason == "forge_ate_it":
		words = "The forge ate %s: it is now level %d." % [piece, int(answer.get("level", 0))]
	else:
		words = str(FORGE_WORDS.get(reason, "The forge refused: %s." % reason))
	if _forge_answer != null:
		_forge_answer.text = words
		_forge_answer.add_theme_color_override("font_color",
			UIStyles.COLORS.success if ok else UIStyles.COLORS.warning)
	show_notification(words, ok)

func _refresh_items() -> void:
	if not _item_list:
		return
	_refresh_forge_picks()
	# Leave the tree AND queue: a bare queue_free() leaves the old rows as
	# children until the end of the frame, so the refreshes that land in one
	# frame (set_inventory, open, _on_open) collided on the same node names
	# (the new RepairEmpty was renamed "@PanelContainer@..." by the engine).
	for child in _item_list.get_children():
		_item_list.remove_child(child)
		child.queue_free()
	if _gold_label and _inventory != null:
		_gold_label.text = str(_inventory.get_gold())
	var preview := _repair_preview()
	_update_discount_badge(preview)
	var items: Array = preview.get("items", [])
	var total_cost: int = int(preview.get("total_cost", 0))
	var priced: bool = total_cost >= 0
	_total_label.text = ("%d g" % total_cost) if priced else "--"
	if items.is_empty():
		_item_list.add_child(_make_empty_repair_card())
		_set_repair_gate("Nothing needs repair right now." if priced
			else "The smithy cannot price a repair right now.")
		return
	_set_repair_gate("" if priced else "The smithy cannot price a repair right now.")
	var index := 0
	for entry in items:
		_item_list.add_child(_make_repair_row(entry, index))
		index += 1

## Repair All stays green while there is a priced repair to buy and disables
## with the reason on its tooltip otherwise -- the Trade and Bank boards' law,
## so an empty list no longer answers a press with a red error toast.
func _set_repair_gate(reason: String) -> void:
	if _repair_btn == null:
		return
	_repair_btn.disabled = reason != ""
	_repair_btn.tooltip_text = reason
	UIStyles.apply_accessibility(_repair_btn, "Repair all",
		reason if reason != "" else REPAIR_BTN_DESC, _repair_btn.focus_mode)


## The bulk-discount badge reads the REPAIR PRICING RECORD and the live
## preview: the old badge was a fixed "10% OFF!" built once at setup, so a
## smithy with one worn piece advertised a discount that applies only at the
## record's threshold (5 items), and a smithy that offers no discount still
## claimed ten percent. It now names the real offer and whether it applied.
func _update_discount_badge(preview: Dictionary) -> void:
	if _discount_badge == null or not is_instance_valid(_discount_badge):
		return
	if not _offers_discount:
		_discount_badge.text = ""
		_discount_badge.visible = false
		return
	var record = RepairBalanceData.current()
	var need: int = int(record.bulk_threshold) if record != null else 0
	var pct: int = int(round(float(record.bulk_discount) * 100.0)) if record != null else 0
	if pct <= 0 or need <= 0:
		_discount_badge.text = ""
		_discount_badge.visible = false
		return
	if bool(preview.get("discount_applied", false)):
		_discount_badge.text = "%d%% OFF applied" % pct
		_discount_badge.add_theme_color_override("font_color", UIStyles.COLORS.success)
	else:
		_discount_badge.text = "%d%% OFF %d+ items" % [pct, need]
		_discount_badge.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_discount_badge.visible = true

## One repairable item: the name takes the row's spare width and cuts with an
## ellipsis, durability and cost keep one right edge each. A broken piece's
## durability is inked in the palette's error red (0/100 is not a grey fact).
func _make_repair_row(entry: Dictionary, index: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "RepairRow%d" % index
	row.custom_minimum_size.y = 32
	row.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	var broken := bool(entry.get("is_broken", false))
	var name_lbl := Label.new()
	name_lbl.name = "ItemName"
	name_lbl.text = String(entry.get("item_name", "Unknown"))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_lbl)
	var dur_label := Label.new()
	dur_label.name = "Durability"
	dur_label.text = "%d/%d" % [int(entry.get("current_durability", 0)), int(entry.get("max_durability", 0))]
	dur_label.custom_minimum_size.x = DUR_COL_W
	dur_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dur_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dur_label.add_theme_color_override("font_color",
		UIStyles.COLORS.error if broken else UIStyles.COLORS.text_secondary)
	row.add_child(dur_label)
	var cost_label := Label.new()
	cost_label.name = "Cost"
	cost_label.text = "%d g" % int(entry.get("cost", 0))
	cost_label.custom_minimum_size.x = COST_COL_W
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	row.add_child(cost_label)
	return row

## The empty repair list: the same two-line card Market, Guild and Party use
## for an empty list -- a title naming the state and a caption naming the next
## step -- filling the list box so the space above "Total" is a stated state
## and not a narrow card with a blank band under it.
func _make_empty_repair_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "RepairEmpty"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.name = "RepairEmptyBox"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	# Single lines with an ellipsis, never autowrap: a fresh Label is 0 wide, so
	# an autowrap card measured 1844 px tall inside the list before the first
	# layout pass.
	var lbl := Label.new()
	lbl.name = "RepairEmptyLabel"
	lbl.text = "All items are fully repaired"
	UIStyles.apply_panel_title(lbl)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lbl)
	var hint := Label.new()
	hint.name = "RepairEmptyHint"
	hint.theme_type_variation = "CaptionLabel"
	hint.text = "Worn gear shows here. Repair All restores it for gold."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(hint)
	return card

func _on_repair_completed(_p: String, _i: int, _c: int) -> void:
	_refresh_items()
	show_notification("Items repaired", true)

func _on_repair_failed(_p: String, _r: String) -> void:
	show_notification(_r, false)

## Bound to the component's item_added/item_removed (item, slot) and
## gold_changed (amount). The args are not needed, but a handler that
## takes none is never called by a signal that passes some: the list and
## the purse went stale and every inventory change raised an error.
func _on_inventory_changed(_a = null, _b = null) -> void:
	_refresh_items()
