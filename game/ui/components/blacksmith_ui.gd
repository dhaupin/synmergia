## BlacksmithUI - Equipment repair interface
## Opened when player interacts with an NPC that has a blacksmith offering.
## Shows repairable equipment, costs, and executes repairs via BlacksmithService.
extends "res://ui/components/ui_panel.gd"

class_name BlacksmithUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")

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
## The last answer the forge service gave, so a gate (and a support report)
## can read it back instead of scraping the label.
var _last_forge: Dictionary = {}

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
	_setup_accessibility()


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
			"Repairs every listed item you can pay for, and takes the gold.",
			_repair_btn.focus_mode)
	if _close_btn != null:
		UIStyles.apply_accessibility(_close_btn, "Close the smithy",
			"Closes this panel. Walking away from the smith closes it too.",
			_close_btn.focus_mode)
	if _target_pick != null:
		UIStyles.apply_accessibility(_target_pick, "Forge target",
			"The weapon or armor you want to forge. It stays; only the sacrifice burns.",
			_target_pick.focus_mode)
	if _sacrifice_pick != null:
		UIStyles.apply_accessibility(_sacrifice_pick, "Forge sacrifice",
			"A piece of the same tier with a stronger primary stat. It burns either way.",
			_sacrifice_pick.focus_mode)
	if _ore_pick != null:
		UIStyles.apply_accessibility(_ore_pick, "Forge ore",
			"Raw stock from your bag. The ore's grade bends the odds.",
			_ore_pick.focus_mode)
	if _forge_btn != null:
		UIStyles.apply_accessibility(_forge_btn, "Forge",
			"Burns the chosen sacrifice and one ore and tries to raise the target a level.",
			_forge_btn.focus_mode)
	if _forge_answer != null:
		UIStyles.apply_accessibility(_forge_answer, "Forge answer",
			"The forge's own answer to your last attempt.",
			_forge_answer.focus_mode)

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# Update focus styles for buttons and item list
	for btn in [_repair_btn, _close_btn, _forge_btn]:
		if btn and is_instance_valid(btn):
			btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Update item list focus styles
	if _item_list:
		for child in _item_list.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				var style: StyleBoxFlat = child.get_theme_stylebox("panel")
				if style:
					if high_contrast:
						style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
						style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
					else:
						style.bg_color = UIStyles.COLORS.background_dark
						style.border_color = UIStyles.COLORS.border

			# Update text sizes
			var scale = UIStyles.get_text_scale()
			for label_name in ["ItemName", "Durability", "Cost"]:
				var label: Label = child.get_node_or_null(label_name)
				if label:
					var current_size := label.get_theme_font_size("font_size")
					if current_size > 0:
						label.add_theme_font_size_override("font_size", int(current_size * scale))


func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main") as VBoxContainer
	if not main:
		return

	var gold_row := HBoxContainer.new()
	gold_row.custom_minimum_size.y = 32
	main.add_child(gold_row)

	var gold_title := Label.new()
	gold_title.text = "Your Gold: "
	gold_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	gold_row.add_child(gold_title)

	_gold_label = Label.new()
	_gold_label.text = "0"
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	gold_row.add_child(_gold_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gold_row.add_child(spacer)

	var discount_badge := Label.new()
	discount_badge.text = "10% OFF!" if _offers_discount else ""
	discount_badge.add_theme_color_override("font_color", UIStyles.COLORS.success)
	gold_row.add_child(discount_badge)

	# The repair list is bounded, not a 340 px hole: an empty list (every item
	# repaired) used to leave a third of the board blank and push the Forge
	# button past the 720 px frame.
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.custom_minimum_size.y = 160
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)

	_item_list = VBoxContainer.new()
	_item_list.custom_minimum_size.y = 140
	scroll.add_child(_item_list)

	var summary_row := HBoxContainer.new()
	summary_row.custom_minimum_size.y = 36
	main.add_child(summary_row)

	var summary_title := Label.new()
	summary_title.text = "Total: "
	summary_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	summary_row.add_child(summary_title)

	_total_label = Label.new()
	_total_label.text = "0"
	_total_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	summary_row.add_child(_total_label)

	var btn_row := HBoxContainer.new()
	btn_row.custom_minimum_size.y = 44
	main.add_child(btn_row)

	_repair_btn = Button.new()
	_repair_btn.text = "Repair All"
	_repair_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_repair_btn.pressed.connect(_on_repair_all_pressed)
	btn_row.add_child(_repair_btn)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	_close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_btn.pressed.connect(close)
	btn_row.add_child(_close_btn)

	var forge_title := Label.new()
	forge_title.text = "The Forge"
	forge_title.add_theme_font_size_override("font_size", int(UIStyles.font_rung("label")))
	main.add_child(forge_title)

	var forge_grid := GridContainer.new()
	forge_grid.columns = 2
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
	_forge_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_forge_btn.pressed.connect(_on_forge_pressed)
	main.add_child(_forge_btn)

	_forge_answer = Label.new()
	_forge_answer.name = "ForgeAnswer"
	_forge_answer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_forge_answer.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	main.add_child(_forge_answer)

func _process(_delta: float) -> void:
	if not _proximity_enabled or _npc_position == Vector3.ZERO:
		return
	if not visible:
		# Shut by any route (Close, X, walk-away, MenuManager hiding it):
		# the arm belonged to that visit. Left armed, a walk-away re-closed
		# the shut panel every frame and the next open elsewhere (the home
		# station) was shut on its first frame.
		_proximity_enabled = false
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


func open_for_player(player_id: String) -> void:
	open(player_id)
	_refresh_items()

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
	return pick

func _picker_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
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
	for child in _item_list.get_children():
		child.queue_free()
	if _gold_label and _inventory != null:
		_gold_label.text = str(_inventory.get_gold())
	var preview := _repair_preview()
	var items: Array = preview.get("items", [])
	if items.is_empty():
		_item_list.add_child(_make_empty_repair_card())
		_total_label.text = "0"
		return
	for entry in items:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 32
		_item_list.add_child(row)
		var name_lbl := Label.new()
		name_lbl.text = String(entry.get("item_name", "Unknown"))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_lbl)
		var dur_label := Label.new()
		dur_label.text = "%d/%d" % [int(entry.get("current_durability", 0)), int(entry.get("max_durability", 0))]
		dur_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		row.add_child(dur_label)
		var cost_label := Label.new()
		cost_label.text = "%d g" % int(entry.get("cost", 0))
		cost_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		row.add_child(cost_label)
	_total_label.text = "%d g" % int(preview.get("total_cost", 0))

## An empty repair list reads as a card in the same card language as the other
## panels, centered in the list's 140 px box, so the space above "Total" is a
## stated state and not a blank hole between two lines of text.
func _make_empty_repair_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "RepairEmpty"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size.y = 140.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.name = "RepairEmptyLabel"
	lbl.text = "All items are fully repaired"
	lbl.theme_type_variation = "CaptionLabel"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(lbl)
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
