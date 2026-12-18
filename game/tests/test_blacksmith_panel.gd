## test_blacksmith_panel - the Smithy board's own AAA pass: the section
## heading, the button family, the empty repair card, the disabled gates and
## the settings wire, measured on the real panel at the 1280x720 glass.
##
## Defects this pins (seen on the 1280x720 frames, then in the script):
##   * "The Forge" was a bare white label with no heading style and no rule
##     above it, unlike Market's three gold section headings;
##   * Repair All, Close and Forge were all the same neutral button, so the
##     smithy had no green forward verb and no ghost close (the Bank family);
##   * the empty repair card was a 160 px box at the left edge of the list
##     with a blank band under it before "Total", and "Total" read "0" while a
##     non-empty list read "0 g";
##   * Repair All and Forge stayed enabled with nothing to do and answered a
##     press with a red toast; the three forge pickers drew as blank boxes;
##   * a repair row was three labels with no gap, no column edge and no
##     ellipsis; a broken piece (0/100) was drawn in the same grey as a worn one;
##   * update_accessibility_settings never called the base, so high contrast
##     and the text-scale slider never reached this board;
##   * the refreshes that land in one frame (set_inventory, open, _on_open)
##     queue_freed the old rows without leaving the tree, so the engine renamed
##     the new empty card "@PanelContainer@..." on the name collision;
##   * an autowrap hint was measured at width 0 before the first layout pass
##     (777 px tall for one short sentence) and grew the board from 640 to 1316.
##
## Run: bash scripts/godot_test_runner.sh test_blacksmith_panel
extends SceneTree

const BlacksmithUI := preload("res://ui/components/blacksmith_ui.gd")
const InventoryComponent := preload("res://core/components/inventory_component.gd")
const ItemSchema := preload("res://core/schemas/item.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("blacksmith_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> bool:
	var tail := ("  (" + detail + ")") if detail != "" else ""
	if cond:
		_pass += 1
		print("PASS: %s%s" % [what, tail])
	else:
		_fail += 1
		print("FAIL: %s%s" % [what, tail])
	return cond


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## A worn piece: real equip slot and durability so the inventory can wear it.
func _worn(item_id: String, kind: int, slot: int, max_dur: int, cur_dur: int):
	var item = ItemSchema.new()
	item.id = item_id
	item.display_name = item_id.capitalize()
	item.item_category = kind
	item.equip_slot = slot
	item.max_durability = max_dur
	item.current_durability = cur_dur
	return item


## A gear piece shaped for the forge: kind 0 (weapon) or 1 (armor), rarity is
## the forge tier, power is the primary stat the transfer law compares.
func _forge_gear(item_id: String, kind: int, rarity: int, power: int):
	var item = ItemSchema.new()
	item.id = item_id
	item.display_name = item_id.capitalize()
	item.item_category = kind
	item.rarity = rarity
	if kind == 0:
		item.weapon_damage_min = maxi(1, power - 1)
		item.weapon_damage_max = power
	else:
		item.armor_value = power
	return item


func _labels_text(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Label:
			out.append(String((child as Label).text))
		out.append_array(_labels_text(child))
	return out


func _find_desc(node: Node, node_name: String) -> Node:
	if node == null:
		return null
	return node.find_child(node_name, true, false)



func _run() -> void:
	var ds := root.get_node_or_null("DataService")
	var bs := root.get_node_or_null("BlacksmithService")
	_check(ds != null and bs != null, "DataService and BlacksmithService are live")
	if ds == null or bs == null:
		return

	# The board is mounted the way the HUD mounts it: a Control under a
	# CanvasLayer, on the 1280x720 glass. That is the mount whose seat law the
	# base's keep-in-view guard applies (a bare Control under the Window has no
	# box to seat in).
	root.size = Vector2i(1280, 720)
	await _frames(2)
	var layer := CanvasLayer.new()
	layer.name = "SmithPanelProbeLayer"
	root.add_child(layer)
	var panel: Control = BlacksmithUI.new()
	layer.add_child(panel)
	await _frames(2)

	# --- 1. the board's chrome: header, button family, section heading ----
	var title := _find_desc(panel, "Title") as Label
	_check(title != null and title.text == "The Smithy", "the header names the board",
		title.text if title != null else "-")
	_check(_find_desc(panel, "CloseButton") != null, "the header carries the one X chip")
	var repair_btn: Button = panel.get("_repair_btn")
	var close_btn: Button = panel.get("_close_btn")
	var forge_btn: Button = panel.get("_forge_btn")
	_check(repair_btn != null and repair_btn.theme_type_variation == "PrimaryButton",
		"Repair All is the green PrimaryButton",
		str(repair_btn.theme_type_variation) if repair_btn != null else "-")
	_check(close_btn != null and close_btn.theme_type_variation == "GhostButton",
		"Close is a ghost chip",
		str(close_btn.theme_type_variation) if close_btn != null else "-")
	_check(forge_btn != null and forge_btn.theme_type_variation == "GoldButton",
		"Forge is the gold button",
		str(forge_btn.theme_type_variation) if forge_btn != null else "-")
	var forge_title := _find_desc(panel, "ForgeTitle") as Label
	_check(forge_title != null and forge_title.text == "The Forge"
			and forge_title.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and forge_title.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"The Forge uses the gold section heading (label rung)")
	_check(_find_desc(panel, "ForgeRule") is HSeparator, "a rule opens the forge section")

	# --- 2. the empty board: full-width card, honest total, disabled gate --
	var bag := InventoryComponent.new()
	bag.name = "SmithPanelProbeBag"
	root.add_child(bag)
	await process_frame
	panel.set_inventory(bag)
	panel.open_for_player("smith_panel_probe")
	await _frames(4)
	var total: Label = panel.get("_total_label")
	_check(total != null and total.text == "0 g", "an empty list totals 0 g, not a bare 0",
		total.text if total != null else "-")
	_check(repair_btn != null and repair_btn.disabled
			and repair_btn.tooltip_text == "Nothing needs repair right now.",
		"Repair All is disabled with its reason when nothing needs repair",
		"disabled=%s tip='%s'" % [str(repair_btn.disabled) if repair_btn != null else "-",
			repair_btn.tooltip_text if repair_btn != null else "-"])
	var card := _find_desc(panel, "RepairEmpty") as Control
	var list: Control = panel.get("_item_list")
	var seen_text := _labels_text(list)
	_check(card != null and seen_text.has("All items are fully repaired"),
		"the empty list names its state", str(seen_text))
	_check(seen_text.has("Worn gear shows here. Repair All restores it for gold."),
		"the empty card carries a next-step caption")
	_check(card != null and list != null and card.size.x >= list.size.x - 1.0,
		"the empty card spans the repair list (not a narrow box at the left)",
		"card=%.1f list=%.1f" % [card.size.x if card != null else -1.0,
			list.size.x if list != null else -1.0])
	if card != null and list != null:
		var card_bottom: float = card.get_global_rect().end.y
		var list_bottom: float = list.get_global_rect().end.y
		_check(card.size.y >= 96.0 and absf(card_bottom - list_bottom) <= 2.0,
			"the empty card fills the list box (no blank band before Total)",
			"card y %.1f..%.1f, list y %.1f..%.1f" % [card.get_global_rect().position.y,
				card_bottom, list.get_global_rect().position.y, list_bottom])

	# --- 3. the forge gate: words for the missing stock, states that show it
	var hint: Label = panel.get("_forge_hint")
	var target_pick: OptionButton = panel.get("_target_pick")
	var ore_pick: OptionButton = panel.get("_ore_pick")
	_check(hint != null and hint.visible and hint.text == "No weapon, armor or ore in your bag.",
		"an empty bag names everything the forge lacks", hint.text if hint != null else "-")
	_check(forge_btn != null and forge_btn.disabled and forge_btn.tooltip_text == hint.text,
		"Forge is disabled with that reason on its tooltip",
		forge_btn.tooltip_text if forge_btn != null else "-")
	_check(target_pick != null and target_pick.disabled and ore_pick != null and ore_pick.disabled,
		"the empty pickers are disabled, not live blank boxes")
	_check(target_pick != null and target_pick.tooltip_text != "",
		"an empty picker explains itself on hover",
		target_pick.tooltip_text if target_pick != null else "-")

	# A real weapon template: the equip gate judges a weapon's own type and
	# stats, so the worn sword is the shipped iron sword (as the repair test).
	var template = ds.get_item("wep_iron_sword") if ds.has_method("get_item") else null
	_check(template != null, "wep_iron_sword resolves")
	if template == null:
		return
	bag.add_item(template.duplicate(), 1)
	panel.set_inventory(bag)
	await _frames(2)
	_check(hint != null and hint.text == "No ore in your bag.",
		"gear without ore says so", hint.text if hint != null else "-")
	_check(forge_btn != null and forge_btn.disabled and target_pick != null
			and not target_pick.disabled and ore_pick != null and ore_pick.disabled,
		"the gear picker opens while the ore picker stays shut")

	# --- 4. the repair rows: columns, gap and the broken ink --------------
	var sword_slot: int = bag.find_item("wep_iron_sword")
	_check(sword_slot >= 0 and bag.equip_item(sword_slot), "the probe sword is equipped")
	var worn_sword = bag.get_equipped(int(template.equip_slot))
	if worn_sword != null:
		worn_sword.current_durability = int(worn_sword.max_durability / 2)
	var worn_chest = _worn("arm_probe_chest", ItemSchema.ItemCategory.ARMOR,
		ItemSchema.EquipSlot.CHEST, 100, 100)
	bag.add_item(worn_chest, 1)
	var chest_slot: int = bag.find_item("arm_probe_chest")
	_check(chest_slot >= 0 and bag.equip_item(chest_slot), "the probe chest is equipped")
	var chest_worn = bag.get_equipped(ItemSchema.EquipSlot.CHEST)
	if chest_worn != null:
		chest_worn.current_durability = 0
	bag.add_gold(5000)
	panel.set_inventory(bag)
	await _frames(4)

	var preview: Dictionary = bs.get_repair_preview(bag, true)
	_check(int(preview.get("item_count", 0)) == 2, "the service sees both worn pieces",
		str(preview.get("item_count", -1)))
	_check(total != null and total.text == "%d g" % int(preview.get("total_cost", 0)),
		"the total reads with its gold unit", total.text if total != null else "-")
	_check(repair_btn != null and not repair_btn.disabled and repair_btn.tooltip_text == "",
		"Repair All is live while a priced repair is listed")
	var rows: Array = []
	for child in list.get_children():
		if not child.is_queued_for_deletion() and child.name.begins_with("RepairRow"):
			rows.append(child)
	_check(rows.size() == 2, "two repair rows are drawn", str(rows.size()))
	for row in rows:
		var row_node := row as HBoxContainer
		_check(row_node != null
				and row_node.get_theme_constant("separation") == UIStyles.space("sm"),
			"a repair row spaces its columns on the sm rung",
			str(row_node.get_theme_constant("separation") if row_node != null else -1))
		var name_lbl := row_node.get_node_or_null("ItemName") as Label
		var dur_lbl := row_node.get_node_or_null("Durability") as Label
		var cost_lbl := row_node.get_node_or_null("Cost") as Label
		_check(name_lbl != null and name_lbl.clip_text
				and name_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"a long item name cuts with an ellipsis instead of pushing the columns out")
		_check(dur_lbl != null and dur_lbl.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT
				and is_equal_approx(dur_lbl.custom_minimum_size.x, BlacksmithUI.DUR_COL_W),
			"durability sits in one right-aligned column",
			"%s / %.1f" % [str(dur_lbl.horizontal_alignment) if dur_lbl != null else "-",
				dur_lbl.custom_minimum_size.x if dur_lbl != null else -1.0])
		_check(cost_lbl != null and cost_lbl.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT
				and is_equal_approx(cost_lbl.custom_minimum_size.x, BlacksmithUI.COST_COL_W),
			"cost sits in one right-aligned column")
		if name_lbl != null and dur_lbl != null and chest_worn != null \
				and name_lbl.text == String(chest_worn.display_name):
			_check(dur_lbl.text == "0/100"
					and dur_lbl.get_theme_color("font_color") == UIStyles.COLORS.error,
				"a broken piece draws its 0/100 durability in the error red",
				"%s %s" % [dur_lbl.text, str(dur_lbl.get_theme_color("font_color"))])
		elif name_lbl != null and dur_lbl != null and worn_sword != null \
				and name_lbl.text == String(worn_sword.display_name):
			_check(dur_lbl.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
				"a worn piece keeps the muted durability ink")

	# --- 5. the repair empties the list and closes the gate again --------
	panel._on_repair_all_pressed()
	await _frames(3)
	_check(chest_worn != null and chest_worn.current_durability == 100,
		"Repair All restores the broken chest")
	_check(total != null and total.text == "0 g" and repair_btn != null and repair_btn.disabled,
		"after the repair the total is 0 g and Repair All is gated")

	# --- 6. the forge flow: real counts, live button, honest gate after -----
	var forge_bag := InventoryComponent.new()
	forge_bag.name = "SmithPanelForgeBag"
	root.add_child(forge_bag)
	var t = _forge_gear("wep_panel_forge_target", 0, 0, 6)
	var s = _forge_gear("wep_panel_forge_feed", 0, 0, 7)
	var ore = ds.get_item("res_iron_ore") if ds.has_method("get_item") else null
	_check(ore != null, "res_iron_ore resolves")
	if ore == null:
		return
	forge_bag.add_item(t, 1)
	forge_bag.add_item(s, 1)
	forge_bag.add_item(ore, 1)
	panel.set_inventory(forge_bag)
	await _frames(3)
	_check(target_pick != null and target_pick.item_count == 2
			and target_pick.get_item_text(0) == String(t.display_name),
		"the target picker lists the bag's two real gear pieces (no placeholder row)",
		"items=%d first=%s" % [target_pick.item_count if target_pick != null else -1,
			target_pick.get_item_text(0) if target_pick != null and target_pick.item_count > 0 else "-"])
	_check(ore_pick != null and ore_pick.item_count == 1 and not ore_pick.disabled,
		"the ore picker lists the bag's real ore")
	_check(forge_btn != null and not forge_btn.disabled and not hint.visible,
		"with gear and ore the Forge button is live and the hint is hidden")
	seed(4242)
	var answer: Dictionary = panel.forge_selected(t, s, ore)
	var answer_lbl: Label = panel.get("_forge_answer")
	_check(answer_lbl != null and not answer_lbl.text.strip_edges().is_empty(),
		"the forge answers in words", answer_lbl.text if answer_lbl != null else "-")
	await _frames(3)
	_check(forge_bag.count_item("res_iron_ore") == 0 and ore_pick != null and ore_pick.item_count == 0,
		"the forge takes its ore and the ore picker empties")
	_check(hint != null and hint.visible and hint.text == "No ore in your bag."
			and forge_btn != null and forge_btn.disabled,
		"after the burn the gate names the missing ore again",
		"%s / %s" % [hint.text if hint != null else "-", str(forge_btn.disabled) if forge_btn != null else "-"])
	_check(answer_lbl != null
			and answer_lbl.get_theme_color("font_color") == (UIStyles.COLORS.success
				if bool(answer.get("ok", false)) else UIStyles.COLORS.warning),
		"the answer ink follows the forge's verdict")

	# --- 7. the board fits the 1280x720 glass with the answer showing ------
	var panel_box: PanelContainer = panel.get_panel()
	var rect: Rect2 = panel_box.get_global_rect()
	var glass: Vector2 = panel.get_viewport_rect().size
	_check(glass.x >= 1280.0 and glass.y >= 720.0, "the headless glass is 1280x720",
		"%.0fx%.0f" % [glass.x, glass.y])
	_check(is_equal_approx(rect.size.y, 640.0),
		"the board keeps its authored 640 height (an autowrap hint once grew it to 1316)",
		"h=%.1f" % rect.size.y)
	_check(rect.position.x > 1.0 and rect.position.y > 1.0
			and rect.end.x < glass.x - 1.0 and rect.end.y < glass.y - 1.0,
		"the board sits inside the glass with a margin on all four sides",
		"board %.1f,%.1f..%.1f,%.1f" % [rect.position.x, rect.position.y, rect.end.x, rect.end.y])
	_check(answer_lbl != null and answer_lbl.get_global_rect().end.y <= rect.end.y - 1.0,
		"the forge answer stays inside the board",
		"answer ends %.1f, board ends %.1f" % [answer_lbl.get_global_rect().end.y if answer_lbl != null else -1.0,
			rect.end.y])

	# --- 8. the settings wire: the base body runs --------------------------
	panel.update_accessibility_settings(true, 1.5, true)
	await process_frame
	_check(bool(panel.get("_high_contrast")) and is_equal_approx(float(panel.get("_text_scale")), 1.5)
			and bool(panel.get("_reduce_motion")),
		"the three settings reach the smithy",
		"hc=%s scale=%.2f rm=%s" % [str(panel.get("_high_contrast")),
			float(panel.get("_text_scale")), str(panel.get("_reduce_motion"))])
	_check(panel_box.has_meta("hc_style"), "high contrast really repaints the board")
	panel.update_accessibility_settings(false, 1.0, false)
	await process_frame
	_check(not bool(panel.get("_high_contrast"))
			and is_equal_approx(float(panel.get("_text_scale")), 1.0)
			and not panel_box.has_meta("hc_style"),
		"turning them off reaches the smithy too")

	panel.close()
	panel.queue_free()
	bag.queue_free()
	forge_bag.queue_free()
	await process_frame
