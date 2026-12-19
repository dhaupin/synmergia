## WorkbenchUI - the crafting recipe table (S16.9, prd-crafting.md).
## Station-aware recipe browser: lists the CraftingService catalog,
## shows the bill (inputs the checker will demand), the outputs, and
## the failure posture, and executes every craft through the ONE gate
## ( CraftingService.craft -- no side-door crafting exists in the UI
## any more than in the service ).
##
## Opening context:
##   open_for_player(pid, station)      -- a workbench surface (the
##      station filters which recipes the bench even lists).
##   set_inventory(inventory)           -- the purse the craft's
##      affordability counts ride on (mirrors BlacksmithUI's seam).
##
## The station names the board (The Forge / The Workbench / The Cauldron /
## Hand Crafts). Every row is a card: its bill lines in the success or error
## ink, its output and failure honesty, its authored level requirement, and
## one green Craft button that is gated with the missing-bill reason on its
## tooltip while the bag cannot pay. The status line under the list speaks
## the gate's own answer (never a raw reason key) and is a polite live region.
##
extends "res://ui/components/ui_panel.gd"

class_name WorkbenchUI

const UIPanel = preload("res://ui/components/ui_panel.gd")
const RecipeData = preload("res://core/schemas/recipe_data.gd")
const InventoryComponent = preload("res://core/components/inventory_component.gd")

const CraftingService = preload("res://core/services/crafting_service.gd")

const REASON_TEXT: Dictionary = {
	"unknown_recipe": "That recipe is not taught here.",
	"missing_inputs": "You lack the bill for that craft.",
	"recipe_data_defect": "That recipe's data is broken (the service refuses).",
	"no_inventory": "You have no purse to craft with.",
	"forge_ate_it": "The forge ate it - but the byproducts keep the loop fed.",
	# The gate emits two more reachable reasons (empty crafter id, and
	# the QoS cadence limit when a craft bot spams the bench). Every
	# reason the gate CAN speak must be mapped here -- a raw key on the
	# status line would be the UI inventing a message the gate didn't.
	"no_crafter": "No crafter stood at this bench.",
	"rate_limited": "Catch your breath between crafts.",
	"level_too_low": "That craft is above your level.",
	"wrong_station": "That recipe belongs at another station.",
	# The two reasons the gate gained with the level/station and full-bag
	# doors. `level_unresolved` is a caller whose level could not be read
	# (a purse with no registered body), never a silent pass.
	"level_unresolved": "That craft needs your level, and it could not be read here.",
	"inventory_full": "You have no room for that craft.",
}

const STATION_NAMES: Dictionary = {
	RecipeData.Station.NONE: "Hand craft (anywhere)",
	RecipeData.Station.FORGE: "The Forge",
	RecipeData.Station.WORKBENCH: "The Workbench",
	RecipeData.Station.ALCHEMY: "The Cauldron",
}

## The board's title per station: a forge bench lists The Forge's recipes, so
## it says The Forge, not "The Workbench" on every station.
const STATION_TITLES: Dictionary = {
	RecipeData.Station.NONE: "Hand Crafts",
	RecipeData.Station.FORGE: "The Forge",
	RecipeData.Station.WORKBENCH: "The Workbench",
	RecipeData.Station.ALCHEMY: "The Cauldron",
}

## The action column: one width for every recipe, so the Craft buttons line up
## down the list. The description wraps at DESC_MIN_W, which fits beside it
## inside the authored 460 px board (the old 300 px floor widened the board).
const ACTION_COL_W: float = 132.0
const DESC_MIN_W: float = 236.0
## The craft button's action sentence, read to a screen reader. A gated row
## leads with the missing-bill reason instead, so the description can never
## say the craft is ready while the button is disabled.
const CRAFT_DESC: String = "Runs the craft through the crafting gate. The bill leaves your bag when it runs."

var inventory: InventoryComponent = null
var station: RecipeData.Station = RecipeData.Station.NONE

var _recipe_list: VBoxContainer
var _gold_label: Label
var _status_label: Label
var _close_btn: Button
## The bag whose signals the bench is bound to (one bag at a time).
var _wired_inventory = null
## The Craft buttons of the rows currently drawn, so the resize pass can
## re-read the live tap floor without searching the list.
var _craft_buttons: Array = []


func open_for_player(player_id: String, at_station: int = RecipeData.Station.NONE) -> void:
	station = at_station
	if not _is_open:
		open(player_id)
	else:
		# Already-open re-offer (the bench handed to the NEXT crafter
		# without a close in between): rebind the crafter id, or the
		# craft press still bills the PREVIOUS crafter's purse (the
		# probe pinned exactly that with two owners on one bench).
		_player_id = player_id
		_apply_station_title()
		_clear_status()
		refresh_purse()
		_refresh_recipes()


func set_inventory(inventory_component: InventoryComponent) -> void:
	inventory = inventory_component
	_wire_inventory(inventory_component)
	refresh_purse()
	if _recipe_list != null:
		_refresh_recipes()


func _setup_panel() -> void:
	set_title("The Workbench")
	set_panel_size(Vector2(460, 500))

## One shade darker than the base sheet; re-style the base box.
func _setup_base_panel() -> PanelContainer:
	var panel := super()
	panel.add_theme_stylebox_override("panel",
		UIStyles.create_panel_style(UIStyles.COLORS.background_dark))
	return panel

func _ready() -> void:
	super._ready()


func _setup_content() -> void:
	var panel := get_panel()
	if not panel:
		return
	var main: VBoxContainer = panel.get_node_or_null("Main") as VBoxContainer
	if not main:
		return

	# Purse row -- the craft bill lives against the inventory.
	var purse_row := HBoxContainer.new()
	purse_row.name = "GoldRow"
	purse_row.custom_minimum_size.y = 32
	main.add_child(purse_row)

	var purse_title := Label.new()
	purse_title.name = "GoldTitle"
	purse_title.text = "Your Gold: "
	purse_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	purse_title.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	purse_row.add_child(purse_title)

	_gold_label = Label.new()
	_gold_label.name = "GoldValue"
	_gold_label.text = "0"
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	purse_row.add_child(_gold_label)

	# The recipe table itself. The body takes the room the board gives it (the
	# old fixed 380 px floor left a blank band under a two-recipe list).
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.name = "RecipeScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 240
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)

	_recipe_list = VBoxContainer.new()
	_recipe_list.name = "RecipeList"
	_recipe_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_recipe_list.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	scroll.add_child(_recipe_list)
	UIStyles.apply_accessibility(_recipe_list, "Recipes",
		"One card per recipe: its bill, its output and a Craft button.", Control.FOCUS_NONE)

	# Status / gate-refusal line -- crafting answers speak HERE. Hidden until
	# a craft answers, so an idle bench does not reserve an empty strip.
	_status_label = Label.new()
	_status_label.name = "CraftStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_status_label.visible = false
	main.add_child(_status_label)
	UIStyles.set_live_region(_status_label, UIStyles.LIVE_POLITE)
	UIStyles.apply_accessibility(_status_label, "Craft status",
		"The workbench's answer to your last craft: the item made, or the reason it refused.",
		Control.FOCUS_NONE)

	# The action row: a full-width ghost Close, the Bank panel's footer family.
	var row_h: float = maxf(44.0, UIStyles.tap_floor())
	var btn_row := HBoxContainer.new()
	btn_row.name = "Actions"
	btn_row.custom_minimum_size.y = row_h
	main.add_child(btn_row)

	_close_btn = Button.new()
	_close_btn.name = "CloseFooterButton"
	_close_btn.text = "Close"
	_close_btn.theme_type_variation = "GhostButton"
	_close_btn.custom_minimum_size.y = row_h
	_close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style(8, _high_contrast))
	_close_btn.pressed.connect(close)
	btn_row.add_child(_close_btn)
	UIStyles.apply_accessibility(_close_btn, "Close the workbench",
		"Closes this panel. Escape does the same.", _close_btn.focus_mode)

	if _is_open:
		_refresh_recipes()


func _on_open() -> void:
	# The menu path opens the bench without set_inventory: resolve the
	# crafter's own bag so the bills and the purse are never a blank 0.
	if inventory == null:
		var inv_svc = get_node_or_null("/root/InventoryService")
		if inv_svc != null and inv_svc.has_method("get_inventory"):
			inventory = inv_svc.get_inventory(_player_id)
	_apply_station_title()
	_clear_status()
	_wire_inventory(inventory)
	refresh_purse()
	_refresh_recipes()
	# The bench may have been built on a small boot glass: re-read the live
	# tap floor now and on every resize (the pass-12 law).
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor_sizes):
		vp.size_changed.connect(_refresh_floor_sizes)
	_refresh_floor_sizes()


## Re-read the live tap floor on the bench's buttons: a small boot glass baked
## a >44 canvas floor into them, and it must return when the window grows back
## to 1280x720 (the pass-12 law).
func _refresh_floor_sizes() -> void:
	var floor_h: float = maxf(44.0, UIStyles.tap_floor())
	if _close_btn != null and is_instance_valid(_close_btn):
		_close_btn.custom_minimum_size.y = floor_h
	var panel := get_panel()
	if panel != null:
		var actions := panel.get_node_or_null("Main/Actions") as Control
		if actions != null:
			actions.custom_minimum_size.y = floor_h
	for btn in _craft_buttons:
		if btn != null and is_instance_valid(btn):
			(btn as Control).custom_minimum_size = Vector2(0.0, floor_h)


## The station names the board.
func _apply_station_title() -> void:
	set_title(str(STATION_TITLES.get(station, "The Workbench")))


## Drop the previous craft answer (reopen, re-offer at another station).
func _clear_status() -> void:
	if _status_label != null and is_instance_valid(_status_label):
		_status_label.text = ""
		_status_label.visible = false
		_status_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)


## Bind to ONE bag's signals so the purse and the bill lines move while the
## bench stays open. The smithy's own seam: the per-player InventoryComponent
## emits item_added/item_removed(item, slot) and gold_changed(amount); the
## handler takes optional args so any of the three can call it.
func _wire_inventory(comp) -> void:
	if comp == _wired_inventory:
		return
	_unwire_inventory()
	if comp == null:
		return
	_wired_inventory = comp
	for sig in ["item_added", "item_removed", "gold_changed"]:
		if comp.has_signal(sig) and not comp.is_connected(sig, _on_inventory_changed):
			comp.connect(sig, _on_inventory_changed)


func _unwire_inventory() -> void:
	if _wired_inventory != null and is_instance_valid(_wired_inventory):
		for sig in ["item_added", "item_removed", "gold_changed"]:
			if _wired_inventory.has_signal(sig) and _wired_inventory.is_connected(sig, _on_inventory_changed):
				_wired_inventory.disconnect(sig, _on_inventory_changed)
	_wired_inventory = null


## Bound to the bag's item_added / item_removed (item, slot) and gold_changed
## (amount). The args are not needed, but a handler that takes none is never
## called by a signal that passes some.
func _on_inventory_changed(_a = null, _b = null) -> void:
	refresh_purse()
	_refresh_recipes()


## Count how many of one item id the purse holds (a stack aware count).
func _purse_count_of(item_id: String) -> int:
	if inventory == null:
		return 0
	var total := 0
	for it in inventory.get_all_items():
		if it != null and str(it.id) == item_id:
			total += maxi(1, int(it.current_stack))
	return total


## The display name of an item OR a mount: a glider recipe's output is a mount,
## and asking only get_item printed the raw id in the posture line and in the
## "Crafted ..." answer.
func _resolve_display_name(ds, item_id: String) -> String:
	if ds != null and item_id != "":
		if ds.has_method("get_item"):
			var item = ds.get_item(item_id)
			if item != null and str(item.display_name) != "":
				return str(item.display_name)
		if ds.has_method("get_mount"):
			var mount = ds.get_mount(item_id)
			if mount != null and str(mount.display_name) != "":
				return str(mount.display_name)
	return item_id


func _refresh_recipes() -> void:
	if not _recipe_list:
		return
	# Leave the tree AND queue: a bare queue_free leaves the old rows as
	# children until the end of the frame, so the refreshes that land in one
	# frame (set_inventory, open, a bag signal) collided on the auto names.
	for child in _recipe_list.get_children():
		_recipe_list.remove_child(child)
		child.queue_free()
	_craft_buttons.clear()

	var cs = get_node_or_null("/root/CraftingService")
	if cs == null or not cs.has_method("get_recipe"):
		_add_empty_card("RecipesEmpty", "The bench is cold",
			"The crafting service is not running.")
		return

	# The service owns the catalog law; the bench only filters by
	# which station it IS (a forge lists FORGE+NONE recipes, etc).
	var ds = get_node_or_null("/root/DataService")
	var recipes: Array = []
	var svc_catalog = cs.call("all_recipe_ids") if cs.has_method("all_recipe_ids") else []
	for rid in svc_catalog:
		var recipe = cs.call("get_recipe", rid)
		if recipe == null:
			continue
		# A TYPED Resource's Object.get(property) is 1-arg-only (the
		# two-arg Variant form throws), but the one-arg call returns null
		# for an absent property -- so coalesce the default ourselves
		# (the probe pinned the 2-arg crash on the WORKBENCH branch).
		var station_raw = recipe.get("station")
		var recipe_station := int(station_raw if station_raw != null else RecipeData.Station.NONE)
		# StationNONE (0) recipes list everywhere; others only at home.
		if recipe_station == RecipeData.Station.NONE or recipe_station == station:
			recipes.append(recipe)

	if recipes.is_empty():
		_add_empty_card("RecipesEmpty", "No recipes taught here",
			"This bench has nothing to teach yet.")
		return

	recipes.sort_custom(Callable(self, "_by_display_name"))
	for recipe in recipes:
		_add_recipe_row(recipe, ds)


## The empty list: the same two-line card Market, Guild and the Smithy use for
## an empty list -- a title naming the state and a caption naming the next
## step -- filling the list box.
func _add_empty_card(card_name: String, title_text: String, hint_text: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = card_name
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.name = "EmptyBox"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	# Single lines with an ellipsis, never autowrap: a fresh Label is 0 wide, so
	# an autowrap card measured thousands of px tall inside the list before the
	# first layout pass (the smithy's own defect).
	var lbl := Label.new()
	lbl.name = "EmptyLabel"
	lbl.text = title_text
	UIStyles.apply_panel_title(lbl)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lbl)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.theme_type_variation = "CaptionLabel"
	hint.text = hint_text
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(hint)
	_recipe_list.add_child(card)
	return card


## The typed-Resource property read: one-arg get(), null-coalesced to
## the default. Works on typed RecipeData AND dictionary-backed
## entries alike (a two-arg Variant get would throw on the former).
func _prop(thing, property: String, default):
	var value = thing.get(property)
	return default if value == null else value


## Sort helper: the typed-Resource law on both sides of the compare.
func _by_display_name(a, b) -> bool:
	return str(_prop(a, "display_name", "")) < str(_prop(b, "display_name", ""))


func _add_recipe_row(recipe, ds) -> void:		# The typed-Resource get law (see _refresh_recipes): one-arg get
		# + null-coalesce; Dict-typed props tolerate the two-arg form.

	var recipe_id := str(_prop(recipe, "id", ""))
	var recipe_name := str(_prop(recipe, "display_name", recipe_id))
	var recipe_station := int(_prop(recipe, "station", RecipeData.Station.NONE))
	var description := str(_prop(recipe, "description", ""))
	var inputs: Array = _prop(recipe, "inputs", [])
	var output: Dictionary = _prop(recipe, "output", {})
	var by_raw = _prop(recipe, "byproducts", [])
	var byproducts: int = (by_raw as Array).size() if by_raw is Array else 0
	var failure_rate := float(_prop(recipe, "failure_rate", 0.0))
	var required_level := int(_prop(recipe, "required_level", 1))

	var row := PanelContainer.new()
	row.name = "RecipeRow_%s" % recipe_id
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_stylebox_override("panel", UIStyles.create_panel_style(UIStyles.COLORS.background,
		UIStyles.COLORS.border,
		1,
		"md",
		"sm"))
	_recipe_list.add_child(row)

	var row_box := HBoxContainer.new()
	row_box.name = "RowBox"
	row_box.add_theme_constant_override("separation", UIStyles.space("md"))
	row.add_child(row_box)

	# Left column: name, bill, posture, level requirement, description.
	var info := VBoxContainer.new()
	info.name = "Info"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	row_box.add_child(info)

	var name_row := HBoxContainer.new()
	name_row.name = "NameRow"
	name_row.add_theme_constant_override("separation", int(UIStyles.space("sm")))
	info.add_child(name_row)

	var name_lbl := Label.new()
	name_lbl.name = "ItemName"
	name_lbl.text = recipe_name
	name_lbl.tooltip_text = recipe_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	name_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	name_row.add_child(name_lbl)

	# The station badge marks the odd row: a hand-craft recipe listed at a
	# station bench. A workbench recipe under a Workbench heading repeating
	# "The Workbench" on every row was noise.
	var station_badge := Label.new()
	station_badge.name = "Station"
	station_badge.theme_type_variation = "CaptionLabel"
	station_badge.text = str(STATION_NAMES.get(recipe_station, "Anywhere"))
	station_badge.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	station_badge.visible = recipe_station != int(station)
	name_row.add_child(station_badge)

	# The bill: one colored line per input (sufficiency coloring).
	var missing_any := false
	for input_dict: Dictionary in inputs:
		var iid := str(input_dict.get("item_id", ""))
		var need := int(input_dict.get("qty", 1))
		var have := _purse_count_of(iid)
		var enough := have >= need
		if not enough:
			missing_any = true
		var display := _resolve_display_name(ds, iid)
		var input_lbl := Label.new()
		input_lbl.name = "Bill_%s" % iid
		input_lbl.text = "%dx %s - have %d" % [need, display, have]
		input_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
		input_lbl.add_theme_color_override("font_color",
			UIStyles.COLORS.success if enough else UIStyles.COLORS.error)
		info.add_child(input_lbl)

	# Posture: the output on its own line, then the failure honesty on a second
	# line. One combined sentence ("Makes 1x Silver Scale Legs - fails 10% ...")
	# was 335 px wide, wider than the info column, and it dragged the authored
	# 460 px board out to 527. Both lines cut with an ellipsis and carry the
	# full sentence on their tooltip if a long output name ever overruns.
	var out_id := str(output.get("item_id", ""))
	var out_qty := int(output.get("qty", 1))
	var out_name := _resolve_display_name(ds, out_id)
	var posture := "Makes %dx %s" % [out_qty, out_name]
	var posture_lbl := Label.new()
	posture_lbl.name = "Posture"
	posture_lbl.text = posture
	posture_lbl.tooltip_text = posture
	posture_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	posture_lbl.clip_text = true
	posture_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	posture_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	posture_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info.add_child(posture_lbl)

	var fate := ""
	if failure_rate > 0.0:
		fate = "Fails %d%%" % int(failure_rate * 100.0)
		if byproducts > 0:
			fate += " - byproducts: %d" % byproducts
	elif byproducts > 0:
		fate = "Byproducts: %d" % byproducts
	var fate_lbl := Label.new()
	fate_lbl.name = "Fate"
	fate_lbl.text = fate
	fate_lbl.tooltip_text = fate
	fate_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fate_lbl.clip_text = true
	fate_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fate_lbl.visible = fate != ""
	fate_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	fate_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info.add_child(fate_lbl)

	# The recipe's authored level requirement (a readout, not a gate: the
	# service still judges the crafter's real level on the press). Hidden when
	# the recipe asks nothing above level 1.
	var level_lbl := Label.new()
	level_lbl.name = "LevelReq"
	level_lbl.theme_type_variation = "CaptionLabel"
	level_lbl.text = "Needs level %d" % required_level if required_level > 1 else ""
	level_lbl.visible = required_level > 1
	level_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info.add_child(level_lbl)

	if not description.is_empty():
		var desc_lbl := Label.new()
		desc_lbl.name = "Description"
		desc_lbl.text = description
		desc_lbl.tooltip_text = description
		desc_lbl.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
		desc_lbl.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# A pinned width the action column leaves room for: an unpinned
		# autowrap label is measured at width 0 before the first layout pass.
		desc_lbl.custom_minimum_size.x = DESC_MIN_W
		info.add_child(desc_lbl)

	# Right column: the green Craft button, gated with the missing-bill reason
	# while the bag cannot pay (the Bank, Trade and Smithy law: a disabled gate
	# says why). A direct call to _on_craft_pressed still asks the service.
	var action_col := VBoxContainer.new()
	action_col.name = "Action"
	action_col.custom_minimum_size.x = ACTION_COL_W
	action_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row_box.add_child(action_col)

	var reason_bill: String = str(REASON_TEXT.get("missing_inputs", ""))
	var craft_btn := Button.new()
	craft_btn.name = "Craft"
	craft_btn.text = "Craft"
	craft_btn.theme_type_variation = "PrimaryButton"
	craft_btn.custom_minimum_size = Vector2(0.0, maxf(44.0, UIStyles.tap_floor()))
	craft_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	craft_btn.disabled = missing_any
	craft_btn.tooltip_text = reason_bill if missing_any else ""
	craft_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style(8, _high_contrast))
	# A gated button reads its reason first, so the spoken description can never
	# say the craft is ready while the press is refused.
	var craft_desc: String = "%s %s" % [reason_bill, CRAFT_DESC] if missing_any else CRAFT_DESC
	UIStyles.apply_accessibility(craft_btn, "Craft %s" % recipe_name, craft_desc,
		craft_btn.focus_mode)
	craft_btn.pressed.connect(_on_craft_pressed.bind(recipe_id))
	action_col.add_child(craft_btn)
	_craft_buttons.append(craft_btn)


func _on_craft_pressed(recipe_id: String) -> void:
	if not _player_id:
		return
	var cs = get_node_or_null("/root/CraftingService")
	if cs == null or not cs.has_method("craft"):
		_set_status("The workbench is cold (crafting service absent).", false)
		return
	var result: Dictionary = cs.craft(_player_id, recipe_id, 1, station)
	if bool(result.get("ok", false)):
		var results: Array = result.get("results", [])
		var out := "it"
		if not results.is_empty():
			var ds = get_node_or_null("/root/DataService")
			out = _resolve_display_name(ds, str(results[0].get("item_id", "")))
		_set_status("Crafted %s." % out, true)
	else:
		# The gate's own reason is the UI's law: speak it verbatim.
		# The answer shape keeps a BATCH-level refusal reason at top
		# level (unknown_recipe, recipe_data_defect, no_inventory,
		# no_crafter); the per-craft refusal (missing_inputs,
		# rate_limited, forge_ate_it) opens the door in results[0]
		# with the top-level key ABSENT. Prefer the per-attempt
		# reason, fall back to the batch reason, and only then the
		# neutral fallback (previously every refusal rendered as the
		# raw string "refused" -- the player never saw WHY).
		var reason := ""
		var per_attempt: Array = result.get("results", [])
		if not per_attempt.is_empty():
			reason = str(per_attempt[0].get("reason", ""))
		if reason.is_empty():
			reason = str(result.get("reason", "refused"))
		var human: String = REASON_TEXT.get(reason, reason)
		_set_status(human, false)
	refresh_purse()
	_refresh_recipes()


func refresh_purse() -> void:
	if _gold_label and inventory and inventory.has_method("get_gold"):
		_gold_label.text = str(inventory.get_gold())


func _set_status(msg: String, ok: bool) -> void:
	if _status_label and is_instance_valid(_status_label):
		_status_label.text = msg
		_status_label.visible = msg != ""
		# COLORS.danger does not exist (the stylesheet's key is "error");
		# an absent-key read throws and the refusal never renders. Use
		# the dict's OWN error red, like every other UI does.
		_status_label.add_theme_color_override("font_color",
			UIStyles.COLORS.success if ok else UIStyles.COLORS.error)
