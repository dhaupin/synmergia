## test_workbench_panel - the Workbench board's own AAA pass: the station
## title, the button family, the bill gate, the empty card, the status line
## and the 1280x720 geometry, measured on the REAL panel.
##
## Defects this pins (seen in the script and the old 1280x720 frame
## artifacts/uiq/econpass_workbench_cur.png):
##   * the bill, posture and refusal strings carried non-ASCII glyphs (bullet,
##     multiplication sign, em dash) in violation of the ASCII-only UI law;
##   * every Craft button was a raw default Button with no family, so the
##     board had no forward verb;
##   * Craft stayed live with an empty bag and answered a press with a red
##     refusal; it now disables with the reason on its tooltip, the Trade,
##     Bank and Smithy law;
##   * the output name of a mount recipe (a glider) was the raw item id in the
##     posture line and the "Crafted ..." answer, because only get_item was
##     asked (the service resolves mounts through get_mount);
##   * the status line was not a named live region and never reset on reopen;
##   * the title was "The Workbench" at every station (a forge bench lists
##     The Forge recipes under a Workbench heading);
##   * the recipe list was rebuilt with a bare queue_free, so two refreshes in
##     one frame collided on the auto node names;
##   * the empty state was a bare muted sentence at the left edge of the list;
##   * the purse never listened to the bag, so gold and bill sufficiency went
##     stale while the bench stayed open;
##   * a description label's 300 px minimum widened the authored 460 px board.
##
## Run: bash scripts/godot_test_runner.sh test_workbench_panel
extends SceneTree

const WorkbenchUI := preload("res://ui/components/workbench_ui.gd")
const RecipeData := preload("res://core/schemas/recipe_data.gd")
const InventoryComponent := preload("res://core/components/inventory_component.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

const PID := "workbench_panel_probe"
const KITE := "recipe_weaver_kite"
const KITE_ROW := "RecipeRow_recipe_weaver_kite"
const INGOT := "recipe_iron_ingot"
const HAND := "recipe_reed_breather"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("WORKBENCH_PANEL: %d passed, %d failed" % [_pass, _fail])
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


func _rows(panel) -> Array:
	var list: VBoxContainer = panel.get("_recipe_list")
	var out: Array = []
	if list == null:
		return out
	for child in list.get_children():
		if not child.is_queued_for_deletion():
			out.append(child)
	return out


func _find_row(panel, item_text: String) -> PanelContainer:
	for row in _rows(panel):
		var name_lbl := row.find_child("ItemName", true, false) as Label
		if name_lbl != null and name_lbl.text == item_text:
			return row as PanelContainer
	return null


func _non_ascii(text: String) -> int:
	var n := 0
	for i in range(text.length()):
		var c := text.unicode_at(i)
		if c > 126 or (c < 32 and c != 9 and c != 10):
			n += 1
	return n


func _find_label(root_node: Node, text: String) -> Label:
	if root_node == null:
		return null
	for child in root_node.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Label and String((child as Label).text) == text:
			return child as Label
		var deep := _find_label(child, text)
		if deep != null:
			return deep
	return null


func _run() -> void:
	var ds := root.get_node_or_null("DataService")
	var cs := root.get_node_or_null("CraftingService")
	var inv_svc := root.get_node_or_null("InventoryService")
	var ride := root.get_node_or_null("RideService")
	_check(ds != null and cs != null and inv_svc != null and ride != null,
		"DataService, CraftingService, InventoryService and RideService are live")
	if ds == null or cs == null or inv_svc == null or ride == null:
		return

	# --- 1. the source is ASCII only (the UI law) ---------------------------
	var src := FileAccess.get_file_as_string("res://ui/components/workbench_ui.gd")
	_check(not src.is_empty() and _non_ascii(src) == 0,
		"workbench_ui.gd is ASCII only (no bullet, multiplication sign or em dash)",
		"non-ascii=%d" % _non_ascii(src))

	root.size = Vector2i(1280, 720)
	await _frames(2)
	var CrafterBody = load("res://tests/support/crafter_body.gd")
	CrafterBody.spawn(root, PID, 5)
	var layer := CanvasLayer.new()
	layer.name = "WorkbenchPanelProbeLayer"
	root.add_child(layer)
	var panel: WorkbenchUI = WorkbenchUI.new()
	panel.name = "WorkbenchPanelProbe"
	layer.add_child(panel)
	await _frames(2)
	var bag := InventoryComponent.new()
	bag.name = "WorkbenchPanelProbeBag"
	bag.set_owner_id(PID)
	root.add_child(bag)
	inv_svc.register_inventory(PID, bag)
	await process_frame
	var box: PanelContainer = panel.get_panel()
	panel.set_inventory(bag)
	panel.open_for_player(PID, RecipeData.Station.WORKBENCH)
	await _frames(5)

	# --- 2. chrome: title, X chip, footer, list name ----------------------
	var title := panel.find_child("Title", true, false) as Label
	_check(title != null and title.text == "The Workbench",
		"a workbench bench is titled The Workbench", title.text if title != null else "-")
	_check(panel.find_child("CloseButton", true, false) != null, "the header carries the one X chip")
	var close_btn := panel.find_child("CloseFooterButton", true, false) as Button
	_check(close_btn != null and close_btn.theme_type_variation == "GhostButton"
			and close_btn.custom_minimum_size.y >= UIStyles.tap_floor(),
		"the footer Close is a ghost chip at the tap floor",
		"var=%s h=%.0f" % [str(close_btn.theme_type_variation) if close_btn != null else "-",
			close_btn.custom_minimum_size.y if close_btn != null else -1.0])
	_check(close_btn != null and String(close_btn.get("accessibility_name")) == "Close the workbench",
		"the footer Close names what it closes",
		String(close_btn.get("accessibility_name")) if close_btn != null else "-")
	var list: VBoxContainer = panel.get("_recipe_list")
	_check(list != null and String(list.get("accessibility_name")) == "Recipes",
		"the recipe list has a spoken name",
		String(list.get("accessibility_name")) if list != null else "-")

	# --- 3. the station filter is intact ----------------------------------
	var kite_row := _find_row(panel, "Sew a Weaver's Kite")
	_check(kite_row != null, "the workbench lists its own kite recipe")
	_check(_find_row(panel, "Smelt Iron Ingot") == null,
		"the workbench does NOT list the forge's iron ingot")
	var hand_row := _find_row(panel, "Bore a Hollow Reed")
	_check(hand_row != null, "the workbench lists the hand-craft recipe (Station.NONE lists everywhere)")
	if kite_row == null or hand_row == null:
		panel.close()
		panel.queue_free()
		bag.queue_free()
		return
	_check(kite_row.name == KITE_ROW, "a recipe row carries a stable RecipeRow_<id> name",
		String(kite_row.name))

	# --- 4. row labels: ASCII, named, right inks ---------------------------
	var bill_timber := kite_row.find_child("Bill_res_timber", true, false) as Label
	var bill_stone := kite_row.find_child("Bill_res_stone", true, false) as Label
	_check(bill_timber != null and bill_timber.text == "6x Timber - have 0",
		"the bill line reads in ASCII with the real item name and count",
		bill_timber.text if bill_timber != null else "-")
	_check(bill_timber != null and bill_timber.get_theme_color("font_color") == UIStyles.COLORS.error,
		"an unmet bill line is inked in the error red")
	_check(bill_stone != null and bill_stone.text == "1x Stone - have 0",
		"the second bill line names its own item", bill_stone.text if bill_stone != null else "-")
	var posture := kite_row.find_child("Posture", true, false) as Label
	_check(posture != null and posture.text.begins_with("Makes 1x Weaver's Kite"),
		"the posture names the OUTPUT by its display name (a mount is not a raw id)",
		posture.text if posture != null else "-")
	var kite_fate := kite_row.find_child("Fate", true, false) as Label
	_check(kite_fate == null or not kite_fate.visible,
		"a recipe with no failure posture hides the fate line")
	var level_req := kite_row.find_child("LevelReq", true, false) as Label
	_check(level_req != null and level_req.visible and level_req.text == "Needs level 5",
		"the recipe states its authored level requirement before a press",
		(level_req.text if level_req != null else "-") + " vis=" + (str(level_req.visible) if level_req != null else "?"))
	_check(level_req != null and level_req.theme_type_variation == "CaptionLabel",
		"the level requirement is a muted caption",
		str(level_req.theme_type_variation) if level_req != null else "-")
	var station_badge := kite_row.find_child("Station", true, false) as Label
	_check(station_badge != null and not station_badge.visible,
		"a recipe of the bench's own station does not repeat the station name")
	var hand_badge := hand_row.find_child("Station", true, false) as Label
	_check(hand_badge != null and hand_badge.visible and hand_badge.text == "Hand craft (anywhere)",
		"a hand-craft recipe listed at a station still says it is hand-craft",
		hand_badge.text if hand_badge != null else "-")
	var row_non_ascii := 0
	for row in _rows(panel):
		for lbl in row.find_children("*", "Label", true, false):
			row_non_ascii += _non_ascii(String((lbl as Label).text))
	_check(row_non_ascii == 0, "no row label draws a non-ASCII glyph", "non-ascii=%d" % row_non_ascii)

	# --- 5. the Craft button: family, tap floor, gate with a reason -------
	var craft_btn := kite_row.find_child("Craft", true, false) as Button
	_check(craft_btn != null and craft_btn.theme_type_variation == "PrimaryButton",
		"Craft is the green PrimaryButton (the board's forward verb)",
		str(craft_btn.theme_type_variation) if craft_btn != null else "-")
	_check(craft_btn != null and craft_btn.custom_minimum_size.y >= UIStyles.tap_floor(),
		"Craft takes the tap floor", "%.0f" % (craft_btn.custom_minimum_size.y if craft_btn != null else -1.0))
	_check(craft_btn != null and String(craft_btn.get("accessibility_name")) == "Craft Sew a Weaver's Kite",
		"the Craft button names its recipe",
		String(craft_btn.get("accessibility_name")) if craft_btn != null else "-")
	var reason_bill: String = str(WorkbenchUI.REASON_TEXT.get("missing_inputs", ""))
	_check(craft_btn != null and craft_btn.disabled and craft_btn.tooltip_text == reason_bill,
		"Craft is disabled with the missing-bill reason when the bag cannot pay",
		"disabled=%s tip='%s'" % [str(craft_btn.disabled) if craft_btn != null else "?", craft_btn.tooltip_text if craft_btn != null else "-"])
	var hand_btn := hand_row.find_child("Craft", true, false) as Button
	_check(hand_btn != null and hand_btn.disabled and hand_btn.tooltip_text == reason_bill,
		"every unfunded row is gated the same way")

	# --- 6. the board geometry on the 1280x720 glass ------------------------
	var glass: Vector2 = panel.get_viewport_rect().size
	_check(glass.x >= 1280.0 and glass.y >= 720.0, "the headless glass is 1280x720",
		"%.0fx%.0f" % [glass.x, glass.y])
	var rect: Rect2 = box.get_global_rect()
	_check(rect.position.x > 1.0 and rect.position.y > 1.0
			and rect.end.x < glass.x - 1.0 and rect.end.y < glass.y - 1.0,
		"the board sits inside the glass with a margin on all four sides",
		"board %.1f,%.1f..%.1f,%.1f" % [rect.position.x, rect.position.y, rect.end.x, rect.end.y])
	_check(absf(rect.size.x - 460.0) <= 0.5 and absf(rect.size.y - 500.0) <= 0.5,
		"the board keeps its authored 460x500 size (a description label does not widen it)",
		"size %.1fx%.1f" % [rect.size.x, rect.size.y])

	# --- 7. the purse listens to the bag -----------------------------------
	var gold_label: Label = panel.get("_gold_label")
	_check(gold_label != null and gold_label.text == "0", "the purse starts at 0",
		gold_label.text if gold_label != null else "-")
	bag.add_gold(25)
	await _frames(2)
	_check(gold_label != null and gold_label.text == "25",
		"gold added to the bag repaints the purse while the bench is open",
		gold_label.text if gold_label != null else "-")

	# --- 8. item changes repaint the bills through the bag's own signals --
	bag.add_item(ds.get_item("res_timber"), 6)
	await _frames(3)
	kite_row = _find_row(panel, "Sew a Weaver's Kite")
	bill_timber = kite_row.find_child("Bill_res_timber", true, false) as Label if kite_row != null else null
	bill_stone = kite_row.find_child("Bill_res_stone", true, false) as Label if kite_row != null else null
	craft_btn = kite_row.find_child("Craft", true, false) as Button if kite_row != null else null
	_check(bill_timber != null and bill_timber.text == "6x Timber - have 6"
			and bill_timber.get_theme_color("font_color") == UIStyles.COLORS.success,
		"adding timber flips its bill line to the success ink with no manual refresh",
		bill_timber.text if bill_timber != null else "-")
	_check(bill_stone != null and bill_stone.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the stone line is still short and still red")
	_check(craft_btn != null and craft_btn.disabled and craft_btn.tooltip_text == reason_bill,
		"one missing input keeps the row gated")
	bag.add_item(ds.get_item("res_stone"), 1)
	await _frames(3)
	kite_row = _find_row(panel, "Sew a Weaver's Kite")
	craft_btn = kite_row.find_child("Craft", true, false) as Button if kite_row != null else null
	_check(craft_btn != null and not craft_btn.disabled and craft_btn.tooltip_text == "",
		"funding the whole bill opens the gate",
		"disabled=%s tip='%s'" % [str(craft_btn.disabled) if craft_btn != null else "?", craft_btn.tooltip_text if craft_btn != null else "-"])

	# --- 9. the real press: the gate runs, the answer names the output ----
	var status: Label = panel.get("_status_label")
	if craft_btn != null:
		craft_btn.pressed.emit()
	await _frames(4)
	_check(status != null and status.visible and status.text == "Crafted Weaver's Kite.",
		"the Craft press answers with the output's display name",
		("'%s' vis=%s" % [status.text, str(status.visible)]) if status != null else "-")
	_check(status != null and status.get_theme_color("font_color") == UIStyles.COLORS.success,
		"a crafted answer is inked in the success colour")
	# A wing is a GLIDER-slot ITEM now: the gate hands it to the BAG, and the
	# ride ledger stays beast-only (one acquisition law, two homes).
	_check(ride.owns_record(PID, "glider_weaver_kite")
			and not ride.owns_mount(PID, "glider_weaver_kite"),
			"the kite is owned in the bag, never on the ride ledger (the gate ran)")
	_check(bag.count_item("res_timber") == 0 and bag.count_item("res_stone") == 0,
		"the bill left the bag through the gate")
	_check(status != null and int(status.get("accessibility_live")) == UIStyles.LIVE_POLITE,
		"the status line is a polite live region",
		str(status.get("accessibility_live")) if status != null else "-")
	_check(status != null and String(status.get("accessibility_name")) == "Craft status",
		"the status line carries a spoken name",
		String(status.get("accessibility_name")) if status != null else "-")
	kite_row = _find_row(panel, "Sew a Weaver's Kite")
	craft_btn = kite_row.find_child("Craft", true, false) as Button if kite_row != null else null
	_check(craft_btn != null and craft_btn.disabled and craft_btn.tooltip_text == reason_bill,
		"after the craft the drained bill re-locks the button")
	rect = box.get_global_rect()
	_check(absf(rect.size.x - 460.0) <= 0.5 and absf(rect.size.y - 500.0) <= 0.5
			and rect.end.x < glass.x - 1.0 and rect.end.y < glass.y - 1.0,
		"the board stays 460x500 inside the glass with the status line showing",
		"size %.1fx%.1f end %.1f,%.1f" % [rect.size.x, rect.size.y, rect.end.x, rect.end.y])

	# --- 10. a refusal speaks the gate's mapped sentence -------------------
	panel._on_craft_pressed(HAND)
	await _frames(3)
	_check(status != null and status.visible and status.text == str(WorkbenchUI.REASON_TEXT.get("missing_inputs", "")),
		"a refused press speaks the gate's mapped reason",
		status.text if status != null else "-")
	_check(status != null and status.get_theme_color("font_color") == UIStyles.COLORS.error,
		"a refusal is inked in the error red")
	rect = box.get_global_rect()
	_check(absf(rect.size.x - 460.0) <= 0.5 and absf(rect.size.y - 500.0) <= 0.5,
		"a long refusal sentence does not grow the board", "size %.1fx%.1f" % [rect.size.x, rect.size.y])

	# --- 11. reopen clears the last answer ---------------------------------
	panel.close()
	await _frames(2)
	panel.open_for_player(PID, RecipeData.Station.WORKBENCH)
	await _frames(4)
	_check(status != null and not status.visible and status.text == "",
		"reopening the bench clears the previous answer",
		("'%s' vis=%s" % [status.text, str(status.visible)]) if status != null else "-")

	# --- 12. the title and the rows follow the station ---------------------
	bag.add_item(ds.get_item("res_iron_ore"), 2)
	panel.open_for_player(PID, RecipeData.Station.FORGE)
	await _frames(4)
	title = panel.find_child("Title", true, false) as Label
	_check(title != null and title.text == "The Forge",
		"a forge bench is titled The Forge (the station names the board)",
		title.text if title != null else "-")
	var ingot_row := _find_row(panel, "Smelt Iron Ingot")
	_check(ingot_row != null and _find_row(panel, "Sew a Weaver's Kite") == null,
		"the forge lists its own ingot and not the workbench kite")
	if ingot_row != null:
		var ingot_req := ingot_row.find_child("LevelReq", true, false) as Label
		_check(ingot_req != null and not ingot_req.visible,
			"a level-1 recipe hides the level requirement line")
		var ingot_posture := ingot_row.find_child("Posture", true, false) as Label
		_check(ingot_posture != null and ingot_posture.text == "Makes 1x Iron Ingot",
			"the posture line names the output in ASCII",
			ingot_posture.text if ingot_posture != null else "-")
		var ingot_fate := ingot_row.find_child("Fate", true, false) as Label
		_check(ingot_fate != null and ingot_fate.visible
				and ingot_fate.text == "Fails 10% - byproducts: 1",
			"the failure honesty sits on its own short fate line",
			(ingot_fate.text if ingot_fate != null else "-") + " vis=" + (str(ingot_fate.visible) if ingot_fate != null else "?"))
		var ingot_badge := ingot_row.find_child("Station", true, false) as Label
		_check(ingot_badge != null and not ingot_badge.visible,
			"the forge's own recipes do not repeat The Forge")
	panel.open_for_player(PID, RecipeData.Station.NONE)
	await _frames(4)
	title = panel.find_child("Title", true, false) as Label
	_check(title != null and title.text == "Hand Crafts",
		"a hand-craft bench is titled Hand Crafts", title.text if title != null else "-")
	_check(_find_row(panel, "Bore a Hollow Reed") != null and _find_row(panel, "Smelt Iron Ingot") == null,
		"the hand-craft bench lists only hand recipes")

	# --- 13. the empty list draws a full card, not a stray sentence -------
	# No station is empty in today's data (the two hand recipes list
	# everywhere), so the card the empty branch builds is laid out directly.
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	panel.call("_add_empty_card", "RecipesEmpty", "No recipes taught here",
		"This bench has nothing to teach yet.")
	await _frames(4)
	var empty_rows := _rows(panel)
	var empty_card := empty_rows[0] as PanelContainer if empty_rows.size() == 1 else null
	_check(empty_card != null and empty_card.name == "RecipesEmpty"
			and empty_card.theme_type_variation == "CardPanel",
		"an empty list draws one empty CardPanel",
		"%d rows, first=%s" % [empty_rows.size(), empty_card.name if empty_card != null else "-"])
	_check(empty_card != null and _find_label(empty_card, "No recipes taught here") != null,
		"the empty card names the state")
	_check(empty_card != null and _find_label(empty_card, "This bench has nothing to teach yet.") != null,
		"the empty card names the next step")
	_check(empty_card != null and list != null and empty_card.size.x >= list.size.x - 1.0,
		"the empty card spans the list (not a sentence at the left edge)",
		"card=%.1f list=%.1f" % [empty_card.size.x if empty_card != null else -1.0,
			list.size.x if list != null else -1.0])
	_check(empty_card != null and empty_card.size.y >= 160.0,
		"the empty card fills the list box", "h=%.1f" % (empty_card.size.y if empty_card != null else -1.0))

	# --- 14. one-frame refreshes leave no duplicate or auto-named rows -----
	panel.set_inventory(bag)
	panel.open_for_player(PID, RecipeData.Station.WORKBENCH)
	await _frames(4)
	_check(_find_row(panel, "Sew a Weaver's Kite") != null and _rows(panel).size() >= 3,
		"reopening at the workbench restores the real recipe rows", "%d rows" % _rows(panel).size())
	var bad_names: Array = []
	var tree_count := 0
	for child in list.get_children():
		tree_count += 1
		if child.is_queued_for_deletion():
			bad_names.append("queued:" + String(child.name))
		elif not String(child.name).begins_with("RecipeRow_"):
			bad_names.append("@:" + String(child.name))
	_check(bad_names.is_empty() and tree_count == _rows(panel).size(),
		"two refreshes in one frame leave only named rows in the tree",
		"tree=%d rows=%d bad=%s" % [tree_count, _rows(panel).size(), str(bad_names.slice(0, 4))])

	panel.close()
	panel.queue_free()
	bag.queue_free()
	await _frames(2)
