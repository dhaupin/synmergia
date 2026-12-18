## test_skill_academy_panel - the Skill Academy board's layout law (pass 10).
##
## The pass-10 review of the Skill Academy found the board reading as a raw
## build placeholder:
##
##   * the pane never seated itself: the board drew at the glass corner instead
##     of centre in the canvas;
##   * every verb was a stock Button (Buy, Upgrade, Select, the stat +/- steppers
##     and the Respec confirm) with no theme variation and no height floor;
##   * the Upgrade preview printed a literal backslash-n between its lines, and
##     the focal line looked up a path ("Header/FocalLabel") that never existed,
##     so it stayed blank;
##   * the Signature cards were hand-styled panels, the active border override
##     painted nothing, and the three cards could push the board past the
##     800x450 clamp;
##   * empty lists were a lone muted sentence, and old rows stayed in the tree
##     for a frame on refresh (queue_free alone).
##
## This gate builds the REAL panel against the real SkillAcademyService, a real
## CharacterData sheet, a registered body and inventory, and reads the nodes,
## sizes, variations and names the player gets. It also proves every tab fits
## the 800x450 92% clamp (414 px tall).
## Run: godot --headless --path game --script res://tests/test_skill_academy_panel.gd
extends SceneTree

const PANEL := "res://ui/components/skill_academy_ui.gd"
const CHARACTER_DATA := "res://core/schemas/character_data.gd"
const WARRIOR_CLASS := "res://data/classes/class_human_warrior.tres"
const INVENTORY := "res://core/components/inventory_component.gd"
const BODY := "res://entities/player/player_base.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("skill_academy_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the panel did not build)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)

	# --- source guards: one palette, one style-file law --------------------
	var src := FileAccess.get_file_as_string(PANEL)
	_check(not src.contains("StyleBoxFlat.new("), "the panel authors no raw StyleBoxFlat")
	_check(not src.contains("Color("), "the panel paints no raw colour literal")
	_check(not src.contains("Color.WHITE") and not src.contains("Color.BLACK"),
		"the panel uses no named colour literal")
	_check(not src.contains("\\\\n"), "no GDScript string holds an escaped backslash-n (real newlines only)")

	var es := root.get_node_or_null("EntityService")
	var sac := root.get_node_or_null("SkillAcademyService")
	_check(es != null and sac != null, "EntityService and SkillAcademyService are live")
	if es == null or sac == null:
		return
	var gm := root.get_node_or_null("GameManager")
	if gm != null and "selected_character_data" in gm:
		gm.selected_character_data = null

	var script: Script = load(PANEL)
	_check(script != null, "the Skill Academy script loads")
	if script == null:
		return
	var ui: Control = script.new()
	root.add_child(ui)
	await _frames(2)

	# --- 1. the board seats, centres and names itself -----------------------
	var panel := ui.get_node_or_null("Panel") as PanelContainer
	_check(panel != null, "the pane builds its standard Panel shell")
	if panel == null:
		ui.queue_free()
		return
	ui.open("probe_academy_nodata")
	await _frames(4)

	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var rect: Rect2 = panel.get_global_rect()
	_check(canvas.encloses(rect), "the board sits inside the 1280x720 canvas", "rect=%s" % str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the board is centred in the canvas",
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	_check(panel.custom_minimum_size == Vector2(640, 580),
		"the board takes its authored size on 1280x720", str(panel.custom_minimum_size))
	var title := ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check(title != null and title.text == "Skill Academy"
			and String(title.theme_type_variation) == "TitleLabel",
		"the header reads 'Skill Academy' in the TitleLabel variation",
		title.text if title != null else "<no title>")
	_check(ui.get_node_or_null("Panel/Main/Header/CloseButton") != null,
		"the header carries the close (X) chip")
	var spoken: String = str(panel.get("accessibility_name"))
	_check(spoken == "Skill Academy", "the board speaks its own title", spoken)

	# --- 2. no sheet: the shared empty card ---------------------------------
	_check(not is_instance_valid(ui._skill_data), "an unopened board with no character carries no sheet")
	var skill_list := ui.find_child("SkillList", true, false) as VBoxContainer
	var empty := skill_list.find_child("EmptyState", true, false) as CenterContainer if skill_list != null else null
	_check(empty != null, "the Skills tab shows the shared empty card, not a blank body")
	var empty_title := empty.find_child("EmptyTitle", true, false) as Label if empty != null else null
	var empty_hint := empty.find_child("EmptyHint", true, false) as Label if empty != null else null
	_check(empty_title != null and empty_title.text == "No skills to train yet"
		and String(empty_title.theme_type_variation) == "TitleLabel",
		"the empty card has a gold TitleLabel heading",
		empty_title.text if empty_title != null else "<none>")
	_check(empty_hint != null and empty_hint.text != ""
		and String(empty_hint.theme_type_variation) == "CaptionLabel",
		"the empty card carries a CaptionLabel hint",
		empty_hint.text if empty_hint != null else "<none>")

	# --- the probe sheet, body and bag ---------------------------------------
	var cd = load(CHARACTER_DATA).new()
	cd.level = 10
	cd.class_data = load(WARRIOR_CLASS)
	cd.skill_upgrades = {"human_charge": 1}
	cd.spent_skill_points = 1
	cd.allocated_stats = {"strength": 0, "agility": 0, "intelligence": 0,
		"vitality": 0, "endurance": 0, "wisdom": 0}

	var pid := "probe_academy_panel"
	var body = load(BODY).new()
	body.entity_id = pid
	body.display_name = "Probe Scholar"
	body.level = 10
	var inv = load(INVENTORY).new()
	inv.add_gold(2000)
	body.inventory_component = inv
	root.add_child(body)
	await process_frame
	_check(str(es.register_entity(body, null, pid)) == pid,
		"the probe body registers under its entity_id")

	var books: Array = []
	var common_book = sac.create_book("human_charge", "common")
	books.append(common_book)
	books.append(sac.create_book("human_charge", "common"))
	books.append(sac.create_book("human_charge", "rare"))
	_check(books.size() == 3 and common_book != null, "the probe books are real SkillBooks")

	ui.open_with_context(pid, cd, books)
	await _frames(4)
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())

	# --- 3. Skills tab: row grid, captions and tap-floor verbs ---------------
	var cat_ids: Array = sac.get_catalog_skill_ids()
	skill_list = ui.find_child("SkillList", true, false) as VBoxContainer
	_check(skill_list != null and skill_list.get_child_count() == cat_ids.size()
		and cat_ids.size() > 0,
		"the Skills tab lists one row per catalog skill",
		"%d rows / %d catalog" % [skill_list.get_child_count() if skill_list != null else 0, cat_ids.size()])
	var first_row: Node = skill_list.get_child(0) if skill_list != null and skill_list.get_child_count() > 0 else null
	var select_btn := first_row.find_child("SelectButton", true, false) as Button if first_row != null else null
	var skill_name_lbl := first_row.find_child("SkillName", true, false) as Label if first_row != null else null
	_check(select_btn != null and String(select_btn.theme_type_variation) == "GhostButton",
		"a row verb wears the GhostButton variation",
		String(select_btn.theme_type_variation) if select_btn != null else "<none>")
	_check(select_btn != null and select_btn.custom_minimum_size.y >= floor_h - 0.01,
		"the row verb is at the tap floor", "%s vs %s" % [str(select_btn.custom_minimum_size) if select_btn != null else "?", str(floor_h)])
	_check(select_btn != null and str(select_btn.get("accessibility_name")).begins_with("Select "),
		"the row verb names its skill for a screen reader",
		str(select_btn.get("accessibility_name")) if select_btn != null else "<none>")
	_check(skill_name_lbl != null and skill_name_lbl.clip_text
		and skill_name_lbl.custom_minimum_size.x == 0.0 and skill_name_lbl.tooltip_text != "",
		"a long skill name trims with an ellipsis and keeps its tooltip")
	var hdr_ok := true
	for col in ["SkillHeader", "LevelHeader", "TierHeader", "ActionHeader"]:
		var h := ui.find_child(col, true, false) as Label
		if h == null or String(h.theme_type_variation) != "CaptionLabel":
			hdr_ok = false
	_check(hdr_ok, "the column headers are caption-rung cells")
	var tier_now := first_row.find_child("NextTier", true, false) as Label if first_row != null else null
	var first_id: String = str(cat_ids[0]) if cat_ids.size() > 0 else ""
	var want_tier: String = sac.get_next_tier_name(first_id, cd.get_skill_upgrade_level(first_id)).capitalize()
	_check(tier_now != null and tier_now.text == want_tier,
		"the Next Tier cell names the next tier for the first catalog skill",
		"%s vs %s" % [tier_now.text if tier_now != null else "<none>", want_tier])

	# --- 4. Select switches to Upgrade; preview breaks real lines -------------
	if select_btn != null:
		select_btn.pressed.emit()
	await _frames(3)
	var upgrade_btn := ui.find_child("UpgradeButton", true, false) as Button
	var upgrade_lbl := ui.find_child("SkillLabel", true, false) as Label
	var preview_lbl := ui.find_child("PreviewLabel", true, false) as Label
	_check(int(ui._active_tab) == 2 and (ui._tab_contents[2] as Control).visible,
		"Select on a row switches the academy to the Upgrade tab", str(ui._active_tab))
	var first_schema = sac.get_skill_schema(first_id)
	var want_head: String = "%s -- Level %d / 5" % [first_schema.display_name if first_schema != null else "?", cd.get_skill_upgrade_level(first_id)]
	_check(upgrade_lbl != null and upgrade_lbl.text == want_head
		and String(upgrade_lbl.theme_type_variation) == "TitleLabel",
		"the Upgrade tab heads with the chosen skill at the title rung",
		"%s vs %s" % [upgrade_lbl.text if upgrade_lbl != null else "<none>", want_head])
	_check(preview_lbl != null and preview_lbl.text.contains("\n")
		and not preview_lbl.text.contains("\\n"),
		"the preview breaks into real lines (no literal backslash-n)",
		preview_lbl.text.left(48) if preview_lbl != null else "<none>")
	_check(preview_lbl != null and String(preview_lbl.theme_type_variation) == "CaptionLabel"
		and preview_lbl.custom_minimum_size.x >= 180.0,
		"the preview is a wrapping caption with an authored floor")
	_check(upgrade_btn != null and String(upgrade_btn.theme_type_variation) == "PrimaryButton"
		and upgrade_btn.custom_minimum_size.y >= floor_h - 0.01 and not upgrade_btn.disabled,
		"Upgrade is a PrimaryButton at the tap floor, enabled with a skill chosen")
	_check(upgrade_btn != null and str(upgrade_btn.get("accessibility_name")) == "Upgrade skill",
		"Upgrade names itself for a screen reader")

	# --- 5. Books tab: grouped rows, buy verb, empty card ---------------------
	ui._tab_buttons[1].pressed.emit()
	await _frames(3)
	_check(int(ui._active_tab) == 1 and (ui._tab_contents[1] as Control).visible,
		"the Books tab stop switches the section", str(ui._active_tab))
	var books_list := ui.find_child("BooksList", true, false) as VBoxContainer
	_check(books_list != null and books_list.get_child_count() == 2,
		"the books list groups books by skill and tier",
		"%d rows" % (books_list.get_child_count() if books_list != null else 0))
	var first_book_row: Node = books_list.get_child(0) if books_list != null and books_list.get_child_count() > 0 else null
	var count_lbl := first_book_row.find_child("Count", true, false) as Label if first_book_row != null else null
	var tier_lbl := first_book_row.find_child("Tier", true, false) as Label if first_book_row != null else null
	var book_name := first_book_row.find_child("BookName", true, false) as Label if first_book_row != null else null
	_check(count_lbl != null and count_lbl.text == "x2 / 4 needed"
		and String(count_lbl.theme_type_variation) == "CaptionLabel",
		"the count cell reads 'x2 / 4 needed' as a caption",
		count_lbl.text if count_lbl != null else "<none>")
	_check(tier_lbl != null and tier_lbl.text != "" and String(tier_lbl.theme_type_variation) == "CaptionLabel",
		"the tier cell is a caption", tier_lbl.text if tier_lbl != null else "<none>")
	_check(book_name != null and book_name.clip_text and book_name.tooltip_text != "",
		"a book name trims with an ellipsis and keeps its tooltip")
	var buy_btn := ui.find_child("BuyButton", true, false) as Button
	_check(buy_btn != null and String(buy_btn.theme_type_variation) == "PrimaryButton"
		and buy_btn.custom_minimum_size.y >= floor_h - 0.01,
		"Buy is a PrimaryButton at the tap floor")
	_check(buy_btn != null and str(buy_btn.get("accessibility_name")) == "Buy book",
		"Buy names itself for a screen reader")
	var picker := ui.find_child("BuySkillPicker", true, false) as OptionButton
	_check(picker != null and picker.item_count == cat_ids.size(),
		"the buy picker lists the catalog",
		"%d items" % (picker.item_count if picker != null else 0))
	var buy_result := ui.find_child("BuyResult", true, false) as Label
	_check(buy_result != null and String(buy_result.theme_type_variation) == "CaptionLabel"
		and buy_result.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the buy result is a wrapping caption")
	var before_books: int = (ui._inventory_books as Array).size()
	if buy_btn != null:
		buy_btn.pressed.emit()
	await _frames(2)
	_check(buy_result != null and buy_result.text.begins_with("Purchased: "),
		"Buy purchases the selected book and says so",
		buy_result.text if buy_result != null else "<none>")
	_check((ui._inventory_books as Array).size() == before_books + 1,
		"the bought book joins the carried books",
		"%d -> %d" % [before_books, (ui._inventory_books as Array).size()])
	_check(int(inv.get_gold()) < 2000, "the book price left the bag", str(inv.get_gold()))

	# empty books: the shared empty card
	ui.open_with_context(pid, cd, [])
	await _frames(3)
	books_list = ui.find_child("BooksList", true, false) as VBoxContainer
	var books_empty := books_list.find_child("EmptyState", true, false) as CenterContainer if books_list != null else null
	var books_empty_title := books_empty.find_child("EmptyTitle", true, false) as Label if books_empty != null else null
	_check(books_empty != null and books_empty_title != null and books_empty_title.text == "No skill books"
		and String(books_empty_title.theme_type_variation) == "TitleLabel",
		"with no books the Books tab shows the shared empty card",
		books_empty_title.text if books_empty_title != null else "<none>")

	# --- 6. Signature tab: cards on a scroll body -----------------------------
	ui.open_with_context(pid, cd, books)
	await _frames(3)
	ui._tab_buttons[3].pressed.emit()
	await _frames(3)
	_check(int(ui._active_tab) == 3 and (ui._tab_contents[3] as Control).visible,
		"the Signature tab stop switches the section", str(ui._active_tab))
	var sig_scroll := ui.find_child("SignatureScroll", true, false) as ScrollContainer
	_check(sig_scroll != null, "the signature cards ride a drag-scroll body")
	var sig_list := ui.find_child("SignatureList", true, false) as VBoxContainer
	var card_count: int = sig_list.get_child_count() if sig_list != null else 0
	_check(card_count > 0, "the Signature tab lists this class's signatures", "%d cards" % card_count)
	var sig_card: PanelContainer = sig_list.get_child(0) as PanelContainer if sig_list != null and card_count > 0 else null
	_check(sig_card != null and String(sig_card.theme_type_variation) == "CardPanel",
		"a signature card wears the CardPanel variation")
	var sig_name := sig_card.find_child("Name", true, false) as Label if sig_card != null else null
	var sig_state := sig_card.find_child("StateLabel", true, false) as Label if sig_card != null else null
	var sig_desc := sig_card.find_child("Description", true, false) as Label if sig_card != null else null
	var sig_btn := sig_card.find_child("SelectButton", true, false) as Button if sig_card != null else null
	_check(sig_name != null and sig_name.clip_text and sig_name.tooltip_text != "",
		"the signature name trims with an ellipsis and keeps its tooltip")
	_check(sig_state != null and String(sig_state.theme_type_variation) == "CaptionLabel"
		and sig_state.text == "Available",
		"the state word reads 'Available' as a caption", sig_state.text if sig_state != null else "<none>")
	_check(sig_desc != null and String(sig_desc.theme_type_variation) == "CaptionLabel"
		and sig_desc.custom_minimum_size.x >= 180.0
		and sig_desc.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the signature description is a wrapping caption with an authored floor")
	_check(sig_btn != null and String(sig_btn.theme_type_variation) == "PrimaryButton"
		and sig_btn.custom_minimum_size.y >= floor_h - 0.01,
		"the free first signature offers a PrimaryButton at the tap floor",
		"%s %s" % [String(sig_btn.theme_type_variation) if sig_btn != null else "?", str(sig_btn.custom_minimum_size) if sig_btn != null else "?"])
	_check(sig_btn != null and str(sig_btn.get("accessibility_name")).begins_with("Select "),
		"the signature verb names its skill for a screen reader")
	_check(ui._signature_info != null and ui._signature_info.text.begins_with("You reached level 10!")
		and String(ui._signature_info.theme_type_variation) == "CaptionLabel",
		"the info line invites the first free pick at level 10",
		ui._signature_info.text if ui._signature_info != null else "<none>")

	# a level-1 character (no body) sees locked cards instead of verbs
	ui.open_with_context("probe_academy_low", cd, books)
	await _frames(3)
	sig_list = ui.find_child("SignatureList", true, false) as VBoxContainer
	sig_card = sig_list.get_child(0) as PanelContainer if sig_list != null and sig_list.get_child_count() > 0 else null
	var locked_lbl := sig_card.find_child("LockedLabel", true, false) as Label if sig_card != null else null
	var locked_state := sig_card.find_child("StateLabel", true, false) as Label if sig_card != null else null
	var locked_btn := sig_card.find_child("SelectButton", true, false) as Button if sig_card != null else null
	_check(locked_lbl != null and locked_lbl.text == "Unlock at level 10"
		and String(locked_lbl.theme_type_variation) == "CaptionLabel" and locked_btn == null,
		"below level 10 a signature card shows the lock caption, no verb")
	_check(locked_state != null and locked_state.text == "Locked",
		"the locked card's state word reads 'Locked'", locked_state.text if locked_state != null else "<none>")
	_check(ui._signature_info != null
		and ui._signature_info.text == "Reach level 10 to unlock signature selection."
		and not ui._signature_info.has_theme_color_override("font_color"),
		"the info line falls back to the caption ink (no stale success colour)")

	# --- 7. Stats tab: focal line, steppers, allocation path -------------------
	ui.open_with_context(pid, cd, books)
	await _frames(3)
	ui._tab_buttons[4].pressed.emit()
	await _frames(3)
	_check(int(ui._active_tab) == 4 and (ui._tab_contents[4] as Control).visible,
		"the Stats tab stop switches the section", str(ui._active_tab))
	_check(ui._stat_points_label != null and ui._stat_points_label.text.begins_with("Available Points: "),
		"the stats strip names the available points",
		ui._stat_points_label.text if ui._stat_points_label != null else "<none>")
	_check(ui._stat_focal_label != null and ui._stat_focal_label.text == "Focal: Strength + Agility",
		"the focal line names the class focal stats (the old path never resolved)",
		ui._stat_focal_label.text if ui._stat_focal_label != null else "<none>")
	var avail0: int = cd.get_available_stat_points()
	_check(avail0 > 0, "the probe sheet has stat points to spend", str(avail0))
	var str_plus: Button = ui._stat_rows["strength"]["plus_btn"] as Button
	var str_minus: Button = ui._stat_rows["strength"]["minus_btn"] as Button
	var str_value: Label = ui._stat_rows["strength"]["value_label"] as Label
	_check(str_plus != null and String(str_plus.theme_type_variation) == "GhostButton"
		and str_plus.custom_minimum_size.y >= floor_h - 0.01 and str_plus.custom_minimum_size.x >= 40.0,
		"a stat stepper is a GhostButton at the tap floor",
		"%s %s" % [String(str_plus.theme_type_variation) if str_plus != null else "?", str(str_plus.custom_minimum_size) if str_plus != null else "?"])
	_check(str_minus != null and str_minus.disabled, "minus starts disabled with no allocated points")
	var val_before: String = str_value.text
	if str_plus != null:
		str_plus.pressed.emit()
	await _frames(2)
	_check(int(cd.get_allocated_points("strength")) == 1 and str_value.text != val_before,
		"plus allocates a point and the value refreshes",
		"%s -> %s" % [val_before, str_value.text])
	_check(str_minus != null and not str_minus.disabled, "minus enables after an allocation")
	if str_minus != null:
		str_minus.pressed.emit()
	await _frames(2)
	_check(int(cd.get_allocated_points("strength")) == 0, "minus takes the point back")
	var stat_respec := ui.find_child("StatRespecButton", true, false) as Button
	_check(stat_respec != null and String(stat_respec.theme_type_variation) == "GhostButton"
		and stat_respec.custom_minimum_size.y >= floor_h - 0.01,
		"the stat respec verb is a GhostButton at the tap floor")
	_check(stat_respec != null and str(stat_respec.get("accessibility_name")) == "Respec stat points",
		"the stat respec verb names itself for a screen reader")

	# --- 8. Respec tab: danger confirm, cost line, empty state -----------------
	ui._tab_buttons[5].pressed.emit()
	await _frames(3)
	_check(int(ui._active_tab) == 5 and (ui._tab_contents[5] as Control).visible,
		"the Respec tab stop switches the section", str(ui._active_tab))
	var respec_btn := ui.find_child("RespecButton", true, false) as Button
	var warning_lbl := ui.find_child("Warning", true, false) as Label
	_check(respec_btn != null and String(respec_btn.theme_type_variation) == "DangerButton"
		and respec_btn.custom_minimum_size.y >= floor_h - 0.01,
		"the confirm verb is a DangerButton at the tap floor",
		String(respec_btn.theme_type_variation) if respec_btn != null else "<none>")
	_check(respec_btn != null and str(respec_btn.get("accessibility_name")) == "Confirm respec",
		"the confirm verb names itself for a screen reader")
	_check(warning_lbl != null and String(warning_lbl.theme_type_variation) == "CaptionLabel"
		and warning_lbl.text.contains("\n") and warning_lbl.custom_minimum_size.x >= 180.0,
		"the warning is a wrapping caution caption with real line breaks")
	_check(ui._respec_label != null and ui._respec_label.text.begins_with("You have spent 1 skill point")
		and ui._respec_cost_label != null and ui._respec_cost_label.text.begins_with("Respec cost: "),
		"the Respec tab names the spent points and the cost",
		"%s | %s" % [ui._respec_label.text if ui._respec_label != null else "?", ui._respec_cost_label.text if ui._respec_cost_label != null else "?"])
	cd.spent_skill_points = 0
	ui._refresh_respec_tab()
	await _frames(1)
	_check(ui._respec_label.text == "No skill points spent. Nothing to reset."
		and respec_btn != null and respec_btn.disabled and ui._respec_cost_label.text == "",
		"with no points spent the confirm verb disables and the stale cost clears")
	cd.spent_skill_points = 1

	# --- 9. the 800x450 92% clamp: every tab fits ------------------------------
	var host := Control.new()
	host.name = "SmallGlass"
	host.position = Vector2.ZERO
	host.size = Vector2(800, 450)
	root.add_child(host)
	ui.reparent(host)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(3)
	ui._seat_in_canvas()
	await _frames(3)
	var box := Rect2(host.global_position, host.size)
	var small_rect: Rect2 = panel.get_global_rect()
	_check(box.encloses(small_rect), "in an 800x450 box the board fits inside the box",
		"rect=%s box=%s" % [str(small_rect), str(box)])
	_check(panel.get_combined_minimum_size().y <= 414.0 and small_rect.size.y <= 414.0,
		"in an 800x450 box the board is clamped to the 92% box (414 px)",
		"min=%s rect=%s" % [str(panel.get_combined_minimum_size()), str(small_rect.size)])
	var overflow: Array = []
	for t in [0, 1, 2, 3, 4, 5]:
		ui._tab_buttons[t].pressed.emit()
		await _frames(2)
		var need: Vector2 = panel.get_combined_minimum_size()
		if need.y > 414.0 or need.x > 736.0:
			overflow.append("tab%d=%s" % [t, str(need)])
	_check(overflow.is_empty(), "every tab's content fits the 800x450 92% clamp", ", ".join(overflow))
	ui._tab_buttons[2].pressed.emit()
	await _frames(2)
	_check(upgrade_btn != null and upgrade_btn.is_visible_in_tree(),
		"in an 800x450 box the Upgrade verb stays built inside the body")
	ui.reparent(root)
	await _frames(2)
	root.remove_child(host)
	host.free()

	# --- cleanup ----------------------------------------------------------------
	ui.queue_free()
	await process_frame
	es.unregister_entity(body, "probe")
	body.queue_free()
	await process_frame
