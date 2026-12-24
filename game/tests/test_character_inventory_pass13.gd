## test_character_inventory_pass13.gd - AAA UI pass 13 gates for the character
## sheet and the bag.
##
## What is pinned, each fail-first on the tree that shipped it:
##
##   1 THE SHEET'S ACTION BUTTONS SAT UNDER THE TAP FLOOR. Sort and Organize
##     were bare GhostButtons at the theme's 36 px minimum and the Titles
##     Change buttons were the same, so a finger on a small glass missed them.
##     They now take the live floor and re-read it on open and resize.
##   2 THE SHEET'S TEXT SCALE COMPOUNDED. `update_accessibility_settings`
##     multiplied the CURRENT font size and read `UIStyles.get_text_scale()`
##     instead of its own argument, so 2x twice became 4x. It now scales from
##     a captured base and honours the argument (the bug InventoryUI fixed).
##   3 THE BAG TAB HID ITEMS PAST THE TWENTIETH. Twenty cells were a fixed
##     ceiling while the bag holds 24/30, so later items never drew on this
##     sheet. The grid now grows to the bag's slot count.
##   4 EMPTY SLOTS AND THE SKILLS TAB WERE UNNAMED. An empty bag cell carried
##     no spoken name and a stale tooltip provider; a skill placeholder read
##     a bare "+" instead of the sheet's one empty word and had no name.
##   5 THE SKILL POINTS LINE SAT BELOW FOUR PLACEHOLDER GRIDS. The number a
##     player opens the Skills tab to read is now the first line of the tab.
##   6 THE BAG'S USE/EQUIP/DROP STAYED LIVE WITH NOTHING SELECTED. A press on
##     an empty selection was a silent no-op; the three verbs are disabled
##     until the selected cell holds an item.
##   7 THE BAG HAD NO VISIBLE KEY HINT. Arrow keys and Enter have worked since
##     round 111; the sheet now states them on one row beside the fill line,
##     without growing its height, and the hint scales from its base once.
##   8 THE HEADER PURSE HAD NO RUNG. Gold and the ledger were raw theme-size
##     labels; the ledger now clips instead of pushing the close chip, hides
##     when empty and states its contents on hover.
##   9 A SOULBOUND DROP WAS SILENT. Drop on a protected item did nothing and
##     said nothing; the bag now names the refusal on its info line.
##
## Run: godot --headless --path game --script res://tests/test_character_inventory_pass13.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const CharacterData := preload("res://core/schemas/character_data.gd")
const PanelScript := preload("res://ui/components/character_panel.gd")
const BagScript := preload("res://ui/components/inventory_ui.gd")
const InvComp := preload("res://core/components/inventory_component.gd")

const PLAYER := "char_inv_pass13_player"
const STALE_FLOOR := 112.6

var _pass: int = 0
var _fail: int = 0
var _ds: Node = null
var _inv_svc: Node = null
var _pm: Node = null
var _prev_local = null


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("CHARACTER_INVENTORY_PASS13: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _run() -> void:
	_ds = root.get_node_or_null("DataService")
	_inv_svc = root.get_node_or_null("InventoryService")
	_pm = root.get_node_or_null("PlayerManager")
	_check("DataService, InventoryService and PlayerManager mount",
		_ds != null and _inv_svc != null and _pm != null)
	if _ds == null or _inv_svc == null or _pm == null:
		return
	if not _ds._loaded:
		_ds.load_all_data()
	await _leg_sheet_floor()
	await _leg_sheet_text_scale()
	await _leg_sheet_bag_grid()
	await _leg_sheet_skills()
	await _leg_sheet_stats_fit()
	await _leg_bag_actions()
	await _leg_bag_hint_and_purse()
	await _leg_bag_scale_and_drop()


## A fake local player so PlayerManager.get_local_player_id answers PLAYER.
func _seat_player() -> void:
	var fake_script := GDScript.new()
	fake_script.source_code = "extends Node\nvar entity_id: String = \"%s\"\n" % PLAYER
	fake_script.reload()
	var fake = fake_script.new()
	fake.name = "Pass13LocalPlayer"
	root.add_child(fake)
	_prev_local = _pm.local_player
	_pm.set_local_player(fake)


func _unseat_player() -> void:
	if _pm != null:
		_pm.set_local_player(_prev_local if _prev_local != null and is_instance_valid(_prev_local) else null)


## --- 1 + 4: the sheet's floor-tracked buttons and titles --------------------
func _leg_sheet_floor() -> void:
	var floor_h: float = maxf(40.0, UIStyles.tap_floor())
	var panel: Control = PanelScript.new()
	panel.name = "Pass13SheetFloor"
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(2)

	var tabs: Array = panel.get("_tab_buttons")
	var tab_bar: Control = panel.get("_tab_bar") as Control
	var all_tab_floor: bool = tabs.size() == 5 and tab_bar != null
	if tab_bar == null or tab_bar.custom_minimum_size.y < floor_h - 0.01:
		all_tab_floor = false
	for btn in tabs:
		# A tab stop fills the bar's row: its DRAWN height is what a finger hits.
		if btn == null or (btn as Control).size.y < floor_h - 0.5:
			all_tab_floor = false
	_check("the tab row asks the live tap floor and its stops draw at it", all_tab_floor,
		"bar min=%.1f stop=%.1f floor=%.1f" % [tab_bar.custom_minimum_size.y if tab_bar != null else -1.0,
			(tabs[0] as Control).size.y if tabs.size() > 0 else -1.0, floor_h])

	var sort_btn: Button = panel.find_child("SortButton", true, false) as Button
	var org_btn: Button = panel.find_child("OrganizeButton", true, false) as Button
	_check("the bag tab builds Sort and Organize buttons", sort_btn != null and org_btn != null)
	if sort_btn != null and org_btn != null:
		for btn in [sort_btn, org_btn]:
			_check("%s minimum is the live tap floor" % btn.name,
				btn.custom_minimum_size.y >= floor_h - 0.01,
				"min=%.1f floor=%.1f" % [btn.custom_minimum_size.y, floor_h])
			_check("%s is focusable with a tooltip" % btn.name,
				btn.focus_mode == Control.FOCUS_ALL and btn.tooltip_text != "",
				btn.tooltip_text)
		# Fail-first: a stale small-glass floor is re-read on the next refresh.
		sort_btn.custom_minimum_size.y = STALE_FLOOR
		org_btn.custom_minimum_size.y = STALE_FLOOR
		panel.call("_refresh_tab_floor")
		_check("a stale floor on Sort is re-read to the live floor",
			is_equal_approx(sort_btn.custom_minimum_size.y, floor_h),
			"%.1f" % sort_btn.custom_minimum_size.y)
		_check("a stale floor on Organize is re-read to the live floor",
			is_equal_approx(org_btn.custom_minimum_size.y, floor_h),
			"%.1f" % org_btn.custom_minimum_size.y)

	# The Titles tab's Change buttons take the same floor and say which slot.
	var prefix_btn: Button = panel.find_child("PrefixChangeButton", true, false) as Button
	var suffix_btn: Button = panel.find_child("SuffixChangeButton", true, false) as Button
	_check("the Titles tab builds both Change buttons", prefix_btn != null and suffix_btn != null)
	if prefix_btn != null and suffix_btn != null:
		_check("the prefix Change button takes the live floor",
			prefix_btn.custom_minimum_size.y >= floor_h - 0.01,
			"min=%.1f" % prefix_btn.custom_minimum_size.y)
		_check("the suffix Change button takes the live floor",
			suffix_btn.custom_minimum_size.y >= floor_h - 0.01,
			"min=%.1f" % suffix_btn.custom_minimum_size.y)
		_check("the prefix Change button is announced by its slot",
			String(prefix_btn.get("accessibility_name")) == "Change prefix title",
			String(prefix_btn.get("accessibility_name")))
		_check("the suffix Change button is announced by its slot",
			String(suffix_btn.get("accessibility_name")) == "Change suffix title",
			String(suffix_btn.get("accessibility_name")))
	_check("titles list is named for a screen reader",
		panel.find_child("TitlesList", true, false) != null
		and String((panel.find_child("TitlesList", true, false) as Control).get("accessibility_name")) == "Unlocked titles")

	panel.queue_free()
	await _frames(1)


## --- 2: the sheet's text scale lands once and honours its argument ---------
func _leg_sheet_text_scale() -> void:
	var panel: Control = PanelScript.new()
	panel.name = "Pass13SheetScale"
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(2)
	var tabs: Array = panel.get("_tab_buttons")
	_check("tab buttons exist for the text-scale leg", tabs.size() == 5)
	if tabs.size() != 5:
		panel.queue_free()
		return
	var tab_btn: Button = tabs[0]
	var sort_btn: Button = panel.find_child("SortButton", true, false) as Button
	var tab_base: int = tab_btn.get_theme_font_size("font_size")
	var sort_base: int = sort_btn.get_theme_font_size("font_size") if sort_btn != null else 0
	panel.update_accessibility_settings(false, 2.0, false)
	var twice: int = tab_btn.get_theme_font_size("font_size")
	panel.update_accessibility_settings(false, 2.0, false)
	var twice_again: int = tab_btn.get_theme_font_size("font_size")
	_check("a 2x text scale lands once on the tab row, not squared",
		twice == tab_base * 2 and twice_again == twice,
		"%d -> %d -> %d (base %d)" % [tab_base, twice, twice_again, tab_base])
	if sort_btn != null:
		_check("a 2x text scale lands once on the action buttons",
			sort_btn.get_theme_font_size("font_size") == sort_base * 2,
			"%d (base %d)" % [sort_btn.get_theme_font_size("font_size"), sort_base])
	panel.update_accessibility_settings(false, 1.5, false)
	_check("a 1.5x scale honours the argument",
		tab_btn.get_theme_font_size("font_size") == int(round(float(tab_base) * 1.5)),
		"got %d want %d" % [tab_btn.get_theme_font_size("font_size"), int(round(float(tab_base) * 1.5))])
	panel.update_accessibility_settings(false, 1.0, false)
	_check("a 1.0x scale returns to the authored rung",
		tab_btn.get_theme_font_size("font_size") == tab_base,
		"got %d want %d" % [tab_btn.get_theme_font_size("font_size"), tab_base])
	panel.queue_free()
	await _frames(1)


## --- 3 + 4: the bag tab grows to the bag and names its empty cells ----------
func _leg_sheet_bag_grid() -> void:
	_seat_player()
	var bag := InvComp.new()
	bag.name = "Pass13SheetBag"
	bag.max_inventory_slots = 24
	root.add_child(bag)
	_inv_svc.register_inventory(PLAYER, bag)
	await _frames(2)
	# 22 single-stack swords fill 22 of 24 slots; two cells stay empty.
	var sword = _ds.get_item("wep_iron_sword")
	_check("the probe weapon loads from data", sword != null)
	if sword == null:
		_inv_svc.unregister_inventory(PLAYER)
		bag.queue_free()
		_unseat_player()
		return
	for _i in range(22):
		bag.add_item(sword.duplicate(true))
	await _frames(1)
	_check("22 swords sit in 22 distinct bag slots", bag.get_inventory_count() == 22,
		str(bag.get_inventory_count()))

	var panel: Control = PanelScript.new()
	panel.name = "Pass13SheetBagGrid"
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(2)
	panel.refresh_inventory()
	await _frames(3)
	var grid: GridContainer = panel.find_child("InventoryGrid", true, false) as GridContainer
	_check("the bag tab grid exists", grid != null)
	if grid != null:
		_check("the grid grows to the bag's 24 slots (20 was the old ceiling)",
			grid.get_child_count() == 24, "%d cells" % grid.get_child_count())
		var cell20: Node = grid.get_child(20) if grid.get_child_count() > 20 else null
		var lbl20: Label = cell20.get_node_or_null("ItemLabel") if cell20 != null else null
		_check("item 21 draws its name in cell 21",
			lbl20 != null and lbl20.text == str(sword.display_name) and lbl20.visible,
			str(lbl20.text) if lbl20 != null else "<none>")
		var empty_cell: Node = grid.get_child(23) if grid.get_child_count() > 23 else null
		var want_empty: String = "Slot 24: %s" % UIStyles.EMPTY_TEXT
		_check("an empty bag cell carries its spoken name",
			empty_cell != null and String(empty_cell.get("accessibility_name")) == want_empty,
			String(empty_cell.get("accessibility_name")) if empty_cell != null else "<none>")
		var filled_cell: Node = grid.get_child(0)
		_check("a filled bag cell keeps its item name",
			String(filled_cell.get("accessibility_name")).contains(str(sword.display_name)),
			String(filled_cell.get("accessibility_name")))
		_check("the empty bag hint left once items arrived",
			panel.find_child("EmptyHint", true, false) == null)

	panel.queue_free()
	_inv_svc.unregister_inventory(PLAYER)
	bag.queue_free()
	_unseat_player()
	await _frames(1)


## --- 5: the Skills tab leads with the points and says its one empty word ----
func _leg_sheet_skills() -> void:
	var panel: Control = PanelScript.new()
	panel.name = "Pass13SheetSkills"
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(2)
	var cd: CharacterData = CharacterData.new()
	cd.character_id = "pass13_skills_probe"
	cd.species_id = "human"
	cd.class_id = "human_warrior"
	cd.level = 1
	cd.spent_skill_points = 1
	var earned: int = cd.get_earned_skill_points()
	panel.call("set_character_data", cd)
	panel.call("_show_tab", PanelScript.Tab.SKILLS)
	await _frames(2)
	var container: ScrollContainer = (panel.get("_tab_contents") as Dictionary).get(PanelScript.Tab.SKILLS)
	var vbox: VBoxContainer = null
	if container != null:
		for child in container.get_children():
			if child is VBoxContainer:
				vbox = child
				break
	_check("the Skills tab body is a VBox", vbox != null)
	if vbox == null:
		panel.queue_free()
		return
	var first: Node = vbox.get_child(0)
	_check("the skill points line leads the Skills tab",
		first != null and String(first.name) == "SkillPoints", String(first.name) if first != null else "<none>")
	var points: Label = panel.find_child("SkillPoints", true, false) as Label
	_check("the points line reads at the label rung",
		points != null and points.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"%d" % (points.get_theme_font_size("font_size") if points != null else -1))
	_check("the points line names available and spent points without a double subtraction",
		points != null and points.text == "Skill Points: %d available, 1 spent" % (earned - 1)
			and not points.text.contains(" / "),
		"%s (want %d available of %d earned)" % [points.text if points != null else "<none>", earned - 1, earned])

	var states: Array = panel.find_children("SlotState", "Label", true, false)
	_check("every skill placeholder is built (16 cells)", states.size() == 16, "%d" % states.size())
	var one_word := true
	for lbl in states:
		if (lbl as Label).text != UIStyles.EMPTY_TEXT:
			one_word = false
	_check("skill placeholders say the sheet's one empty word, not a bare +", one_word)
	var first_slot: Node = (states[0] as Node).get_parent() if states.size() > 0 else null
	_check("a skill placeholder is announced with its category and index",
		first_slot != null and String(first_slot.get("accessibility_name")) == "Combat skill slot 1",
		String(first_slot.get("accessibility_name")) if first_slot != null else "<none>")
	panel.queue_free()
	await _frames(1)


## --- stats card: the breakdown fits the 3-card column at its rung ----------
func _leg_sheet_stats_fit() -> void:
	var panel: Control = PanelScript.new()
	panel.name = "Pass13SheetStats"
	root.add_child(panel)
	await _frames(2)
	panel.open("")
	await _frames(2)
	var cd: CharacterData = CharacterData.new()
	cd.character_id = "pass13_stats_probe"
	cd.species_id = "human"
	cd.class_id = "human_warrior"
	cd.level = 1
	panel.call("set_character_data", cd)
	panel.call("_show_tab", PanelScript.Tab.STATS)
	await _frames(3)
	var card: PanelContainer = panel.find_child("Stat_str", true, false) as PanelContainer
	_check("the Strength stat card is built", card != null)
	if card != null:
		var name_lbl: Label = card.get_node_or_null("HBox/VBox/Name")
		var val_lbl: Label = card.get_node_or_null("HBox/VBox/Value") as Label
		_check("the stat card value survives its own refresh path", val_lbl != null)
		if val_lbl != null:
			_check("the stat value draws at the small rung",
				val_lbl.get_theme_font_size("font_size") == UIStyles.font_rung("small"),
				"%d" % val_lbl.get_theme_font_size("font_size"))
			var inner: float = card.get_global_rect().size.x - 2.0 * float(UIStyles.space("sm"))
			var widest := "100 (+10 pts, +10 gear)"
			var need: float = ThemeDB.fallback_font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1,
				UIStyles.font_rung("small")).x
			_check("the longest stat breakdown fits the card's inner width",
				need <= inner + 0.5, "need %.1f <= inner %.1f (card %.1f)" % [need, inner, card.get_global_rect().size.x])
		# Name label reads secondary from the caption rung, keeping hierarchy.
		_check("the stat card name draws at the caption rung",
			name_lbl != null and name_lbl.get_theme_font_size("font_size") == UIStyles.font_rung("caption") and name_lbl.text == "Strength",
			"%s @ %d" % [name_lbl.text if name_lbl != null else "<none>", name_lbl.get_theme_font_size("font_size") if name_lbl != null else -1])
		_check("the stat card keeps its named value path",
			card.get_node_or_null("HBox/VBox/Value") != null)
	panel.queue_free()
	await _frames(1)


## --- 6: the bag's verbs are live only for a selected item -------------------
func _leg_bag_actions() -> void:
	_seat_player()
	var bag_comp := InvComp.new()
	bag_comp.name = "Pass13BagActions"
	root.add_child(bag_comp)
	_inv_svc.register_inventory(PLAYER, bag_comp)
	await _frames(2)
	var potion = _ds.get_item("potion_health_small")
	_check("the probe potion loads from data", potion != null)
	if potion == null:
		_inv_svc.unregister_inventory(PLAYER)
		bag_comp.queue_free()
		_unseat_player()
		return
	bag_comp.add_item(potion.duplicate(true), 2)
	await _frames(1)

	var ui: Control = BagScript.new()
	ui.name = "Pass13BagActionsUI"
	root.add_child(ui)
	await _frames(2)
	ui.open(PLAYER)
	await _frames(3)
	var use_btn: Button = ui.get("_use_btn")
	var equip_btn: Button = ui.get("_equip_btn")
	var drop_btn: Button = ui.get("_drop_btn")
	_check("the bag builds its three verb buttons", use_btn != null and equip_btn != null and drop_btn != null)
	if use_btn == null or equip_btn == null or drop_btn == null:
		ui.queue_free()
		_inv_svc.unregister_inventory(PLAYER)
		bag_comp.queue_free()
		_unseat_player()
		return
	_check("with nothing selected, Use / Equip / Drop are disabled",
		use_btn.disabled and equip_btn.disabled and drop_btn.disabled)
	_check("the verb buttons carry hover hints",
		use_btn.tooltip_text != "" and equip_btn.tooltip_text != "" and drop_btn.tooltip_text != "")

	var item_slot: int = bag_comp.find_item("potion_health_small")
	var empty_slot := -1
	for i in range(bag_comp.get_total_slots()):
		if bag_comp.get_item(i) == null:
			empty_slot = i
			break
	_check("the bag has a filled cell and an empty cell", item_slot >= 0 and empty_slot >= 0,
		"item=%d empty=%d" % [item_slot, empty_slot])
	if empty_slot >= 0:
		ui.call("_select_slot", empty_slot)
		await _frames(1)
		_check("selecting an empty cell keeps all three verbs disabled",
			use_btn.disabled and equip_btn.disabled and drop_btn.disabled)
	if item_slot >= 0:
		ui.call("_select_slot", item_slot)
		await _frames(1)
		_check("selecting a carried item wakes all three verbs",
			not use_btn.disabled and not equip_btn.disabled and not drop_btn.disabled)

	ui.queue_free()
	_inv_svc.unregister_inventory(PLAYER)
	bag_comp.queue_free()
	_unseat_player()
	await _frames(1)


## --- 7 + 8: one-row key hint and the header purse ---------------------------
func _leg_bag_hint_and_purse() -> void:
	_seat_player()
	var bag_comp := InvComp.new()
	bag_comp.name = "Pass13BagHint"
	root.add_child(bag_comp)
	_inv_svc.register_inventory(PLAYER, bag_comp)
	await _frames(2)
	var ui: Control = BagScript.new()
	ui.name = "Pass13BagHintUI"
	root.add_child(ui)
	await _frames(2)
	ui.open(PLAYER)
	await _frames(3)

	var hint: Label = ui.get("_hint_label")
	var status: Label = ui.get("_status_label")
	var panel: Control = ui.get_panel()
	_check("the bag builds its key hint and fill line", hint != null and status != null)
	if hint != null and status != null and panel != null:
		_check("the key hint names arrows, Enter and drag",
			hint.text.contains("Arrows") and hint.text.contains("Enter") and hint.text.contains("Drag"),
			hint.text)
		_check("the key hint draws at the small rung",
			hint.get_theme_font_size("font_size") == UIStyles.font_rung("small"),
			"%d" % hint.get_theme_font_size("font_size"))
		_check("the key hint is visible",
			hint.visible and hint.size.x > 0.0 and hint.size.y > 0.0,
			str(hint.size))
		_check("the fill line keeps its exact text", status.text == "0 / %d slots" % bag_comp.get_total_slots(),
			status.text)
		var prect: Rect2 = panel.get_global_rect()
		var srect: Rect2 = status.get_global_rect()
		var hrect: Rect2 = hint.get_global_rect()
		_check("the key hint sits inside the sheet", prect.encloses(hrect), "hint=%s sheet=%s" % [str(hrect), str(prect)])
		_check("the key hint sits on the fill line's row, not above it",
			absf(hrect.get_center().y - srect.get_center().y) <= 4.0,
			"hint_y=%.1f status_y=%.1f" % [hrect.get_center().y, srect.get_center().y])
		_check("the key hint and the fill line never overlap", not srect.intersects(hrect),
			"status=%s hint=%s" % [str(srect), str(hrect)])

	# The header purse: a rung size, gold exact, ledger hidden while empty and
	# shown when a currency is held.
	var gold: Label = ui.get("_gold_label")
	var ledger: Label = ui.get("_ledger_label")
	_check("the header builds gold and ledger labels", gold != null and ledger != null)
	if gold != null and ledger != null:
		_check("the gold label reads at the label rung",
			gold.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
			"%d" % gold.get_theme_font_size("font_size"))
		_check("the gold label reads its exact wallet text",
			gold.text == "Gold: %d" % bag_comp.get_gold(), gold.text)
		_check("the ledger stays hidden while no currency is held",
			not ledger.visible, "visible=%s text='%s'" % [str(ledger.visible), ledger.text])
		var added: bool = bag_comp.add_currency("currency_junker_scrip", 5)
		await _frames(2)
		_check("a held currency enters the ledger", added and ledger.visible and ledger.text.contains("5"),
			"added=%s visible=%s text='%s'" % [str(added), str(ledger.visible), ledger.text])
		_check("the ledger states its contents on hover", ledger.tooltip_text == ledger.text,
			ledger.tooltip_text)
		_check("the ledger clips instead of pushing the close chip", ledger.clip_text)

	# Count badge fits a three-digit stack.
	var slots: Array = ui.get("_slots")
	if slots.size() > 0:
		var count: Label = (slots[0] as Node).get_node_or_null("Count") as Label
		_check("the bag cell builds its count badge", count != null)
		if count != null:
			var badge_w: float = count.offset_right - count.offset_left
			var need: float = ThemeDB.fallback_font.get_string_size("999", HORIZONTAL_ALIGNMENT_LEFT, -1,
				UIStyles.font_rung("small")).x
			_check("a three-digit stack fits the count badge", need <= badge_w + 0.5,
				"need %.1f <= badge %.1f" % [need, badge_w])

	ui.queue_free()
	_inv_svc.unregister_inventory(PLAYER)
	bag_comp.queue_free()
	_unseat_player()
	await _frames(1)


## --- 7b + 9: hint text scale and the soulbound drop refusal ----------------
func _leg_bag_scale_and_drop() -> void:
	_seat_player()
	var bag_comp := InvComp.new()
	bag_comp.name = "Pass13BagScale"
	root.add_child(bag_comp)
	_inv_svc.register_inventory(PLAYER, bag_comp)
	await _frames(2)
	var bound = _ds.get_item("potion_health_small").duplicate(true)
	bound.display_name = "Bound Token"
	bound.soulbound = true
	bag_comp.add_item(bound)
	await _frames(1)

	var ui: Control = BagScript.new()
	ui.name = "Pass13BagScaleUI"
	root.add_child(ui)
	await _frames(2)
	ui.open(PLAYER)
	await _frames(3)
	var hint: Label = ui.get("_hint_label")
	var info: Label = ui.get("_info_label")
	_check("the hint label exists for the scale leg", hint != null)
	if hint != null:
		var base: int = int((ui.get("_base_fonts") as Dictionary).get("ControlsHint", 0))
		_check("the panel remembers the hint's authored size", base > 0, "base=%d" % base)
		ui.update_accessibility_settings(false, 2.0, false)
		var twice: int = hint.get_theme_font_size("font_size")
		ui.update_accessibility_settings(false, 2.0, false)
		var again: int = hint.get_theme_font_size("font_size")
		_check("the key hint's 2x scale lands once, not squared",
			twice == base * 2 and again == twice,
			"%d -> %d -> %d (base %d)" % [base, twice, again, base])
		ui.update_accessibility_settings(false, 1.0, false)

	var slot: int = bag_comp.find_item("potion_health_small")
	_check("the soulbound item sits in the bag", slot >= 0, "slot=%d" % slot)
	if slot >= 0:
		ui.call("_select_slot", slot)
		await _frames(1)
		ui.call("_on_drop_item")
		await _frames(1)
		_check("a soulbound drop is refused in words on the info line",
			info != null and info.text == "Bound Token cannot be dropped.",
			info.text if info != null else "<none>")
		_check("the soulbound item stays in the bag after the refused drop",
			bag_comp.find_item("potion_health_small") == slot)

	ui.queue_free()
	_inv_svc.unregister_inventory(PLAYER)
	bag_comp.queue_free()
	_unseat_player()
	await _frames(1)
