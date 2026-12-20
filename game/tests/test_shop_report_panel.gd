## test_shop_report_panel.gd -- the pass-9 UI receipt for the Concord Sigil
## Vault (premium_shop_ui) and the player Report dialog (report_dialog).
##
## The round-9 survey found two real defects and fixed them here:
##   * the vault board drew at the canvas corner (0,0), 543 px wide, with no
##     seated box (the pane sat on a 0x0 root under the CanvasLayer);
##   * the report dialog drew from the corner at 450x1799 px -- a wrapped
##     description measured at width 0 grew the plate and buried the Submit
##     row below the frame -- and its type picker was a bare OptionButton.
##
## Run:
##   godot --headless --path game --script res://tests/test_shop_report_panel.gd
extends SceneTree

const InvCompPath = "res://core/components/inventory_component.gd"
const ShopServicePath = "res://core/services/premium_shop_service.gd"
const PremiumPanelPath = "res://ui/components/premium_shop_ui.gd"
const ReportDialogPath = "res://ui/player/report_dialog.tscn"
const ReprPath = "res://core/admin/player_reporter.gd"

const BUYER := "shop_report_probe"
const LOCKED_SKU := "sigil_pack_charter"
const OPEN_SKU := "sigil_pack_pouch"
const CLAMP_800_MIN_H := 450.0 * 0.92

var _pass := 0
var _fail := 0
var _bodies: Array = []
var _box: Control


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


## A real registered body: the level gate reads EntityService, not a duck's
## local integer (the same door test_premium_lock uses).
func _body(pid: String, level: int) -> Node:
	var BodyScript = load("res://entities/player/player_base.gd")
	var body: Node = BodyScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	var es: Node = root.get_node_or_null("EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _box_of(w: float, h: float) -> Control:
	var box := Control.new()
	box.name = "CanvasBox"
	root.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	box.position = Vector2.ZERO
	box.size = Vector2(w, h)
	return box


func _find(root_node: Node, node_name: String) -> Node:
	return root_node.find_child(node_name, true, false)


func _run() -> void:
	await process_frame
	await process_frame
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	if inv_svc == null:
		_check(false, "InventoryService is up in script mode")
		_finish()
		return
	var InvComp = load(InvCompPath)
	var ShopServiceScript = load(ShopServicePath)
	var svc = ShopServiceScript.singleton()
	root.add_child(svc)
	var bag = InvComp.new()
	bag.set_owner_id(BUYER)
	root.add_child(bag)
	inv_svc.register_inventory(BUYER, bag)
	_body(BUYER, 1)

	await _leg_premium_1280()
	await _leg_report_1280()
	await _leg_clamp_800()
	_finish()


## ---------------------------------------------------------------------------
## 1. The vault on 1280x720: seated board, wallet card, three titled sections,
##    card rows, the Lock chip + visible reason, the tap-floor verbs.
## ---------------------------------------------------------------------------
func _leg_premium_1280() -> void:
	var box := _box_of(1280.0, 720.0)
	_box = box
	var panel = load(PremiumPanelPath).new()
	box.add_child(panel)
	await process_frame
	panel.open(BUYER)
	await process_frame
	await process_frame

	var board: Control = panel.get_panel()
	var rect: Rect2 = board.get_global_rect()
	_check(Rect2(0, 0, 1280, 720).encloses(rect), "the vault board sits inside the 1280x720 canvas", str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the vault board is centred in the canvas (it used to draw at (0,0))",
		"rect=%s" % str(rect))
	_check(rect.size == Vector2(460, 520), "the vault board keeps its authored 460x520 seat", str(rect.size))

	var wallet := _find(panel, "WalletCard") as PanelContainer
	_check(wallet != null and String(wallet.theme_type_variation) == "CardPanel",
		"the wallet rides a CardPanel card",
		String(wallet.theme_type_variation) if wallet != null else "<missing>")
	var sigils := _find(panel, "Sigils") as Label
	_check(sigils != null and String(sigils.theme_type_variation) == "TitleLabel"
		and sigils.text == "0",
		"the wallet balance is the gold title rung and reads the purse (0 sigils)",
		sigils.text if sigils != null else "<missing>")
	var wallet_caption := _find(panel, "WalletCaption") as Label
	_check(wallet_caption != null and String(wallet_caption.theme_type_variation) == "CaptionLabel"
		and wallet_caption.text == "Concord Sigils",
		"the wallet carries its caption line", wallet_caption.text if wallet_caption != null else "<missing>")
	var status := _find(panel, "Status") as Label
	_check(status != null and String(status.theme_type_variation) == "CaptionLabel"
		and str(status.text).begins_with("Checkout answers to:"),
		"the provider status line is a caption", str(status.text) if status != null else "<missing>")

	# Three titled sections: gold label-rung headings, each above its own box.
	for spec in [["PacksHeading", "Sigil Packs"], ["RollsHeading", "Deep Rolls"], ["SinksHeading", "Where Sigils Go"]]:
		var head := _find(panel, spec[0]) as Label
		_check(head != null and head.text == spec[1]
			and head.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and head.has_theme_font_size_override("font_size")
			and head.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
			"the section heading '%s' wears the gold label rung" % spec[1],
			(head.text if head != null else "<missing>"))

	var scroll := _find(panel, "VaultScroll") as ScrollContainer
	var body := _find(panel, "VaultBody") as Control
	var rows := _find(panel, "Rows") as VBoxContainer
	var rolls := _find(panel, "RollsBox") as VBoxContainer
	var sinks := _find(panel, "SinksBox") as VBoxContainer
	_check(scroll != null and rows != null and scroll.is_ancestor_of(rows)
		and scroll.is_ancestor_of(rolls) and scroll.is_ancestor_of(sinks),
		"all three sections ride the ONE VaultScroll body")
	if scroll != null and body != null:
		_check(body.size.y > scroll.size.y + 0.5,
			"the vault content is taller than the scroll viewport, so the list scrolls",
			"content=%.1f viewport=%.1f" % [body.size.y, scroll.size.y])
		_check(body.size.x <= scroll.size.x + 0.5,
			"no row widens the body past the scroll viewport",
			"body=%.1f viewport=%.1f" % [body.size.x, scroll.size.x])
		var cluster: Control = _find(panel, "VaultGutter") as Control if _find(panel, "VaultGutter") != null else null
		_check(cluster != null, "the scroll body reserves a scrollbar gutter (no clipped right edge)")

	# SKU cards: unlocked row sells with a PrimaryButton at the tap floor; the
	# locked row shows the Lock chip plus the reason as VISIBLE text.
	var sku_locked := rows.get_node_or_null("Sku_%s" % LOCKED_SKU) as PanelContainer if rows != null else null
	var sku_open := rows.get_node_or_null("Sku_%s" % OPEN_SKU) as PanelContainer if rows != null else null
	_check(sku_locked != null and String(sku_locked.theme_type_variation) == "CardPanel",
		"a SKU card is a CardPanel row")
	if sku_locked != null:
		var chip := sku_locked.find_child("Lock", true, false) as Label
		_check(chip != null and chip.visible and String(chip.theme_type_variation) == "CaptionLabel"
			and str(chip.tooltip_text).contains("level 10"),
			"the locked SKU carries the Lock chip with the till's reason as tooltip",
			str(chip.tooltip_text) if chip != null else "<missing>")
		var why := sku_locked.find_child("LockReason", true, false) as Label
		_check(why != null and why.visible and str(why.text).contains("level 10")
			and String(why.theme_type_variation) == "CaptionLabel"
			and why.autowrap_mode != TextServer.AUTOWRAP_OFF,
			"the lock reason is VISIBLE wrapping text on the row (not tooltip-only)",
			str(why.text) if why != null else "<missing>")
		_check(sku_locked.find_child("Purchase", true, false) == null,
			"the locked SKU offers no Purchase button")
		var locked_name := sku_locked.find_child("Name", true, false) as Label
		_check(locked_name != null and locked_name.text == "Vault Charter of Sigils"
			and locked_name.autowrap_mode != TextServer.AUTOWRAP_OFF,
			"the ware name wraps inside its card", str(locked_name.text) if locked_name != null else "<missing>")
	if sku_open != null:
		var buy := sku_open.find_child("Purchase", true, false) as Button
		_check(buy != null and String(buy.theme_type_variation) == "PrimaryButton"
			and buy.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5
			and String(buy.accessibility_name) != "",
			"the buyable SKU's Purchase wears PrimaryButton at the tap floor and speaks its name",
			"%s min_h=%.1f" % [String(buy.theme_type_variation) if buy != null else "<missing>",
				buy.custom_minimum_size.y if buy != null else -1.0])

	# Roll cards: title + visible wrapping hint + GoldButton Roll.
	if rolls != null:
		var roll_row := rolls.get_node_or_null("Roll_tide") as PanelContainer
		_check(roll_row != null, "the Tide Pull is a roll card")
		if roll_row != null:
			var rname := roll_row.find_child("Name", true, false) as Label
			var rhint := roll_row.find_child("Hint", true, false) as Label
			var rbtn := roll_row.find_child("Roll", true, false) as Button
			_check(rname != null and rname.text == "Tide Pull - 3 sigils",
				"the roll card names the pull and its price", str(rname.text) if rname != null else "<missing>")
			_check(rhint == null or (rhint.visible and String(rhint.theme_type_variation) == "CaptionLabel"
				and rhint.autowrap_mode != TextServer.AUTOWRAP_OFF),
				"the roll hint is a wrapping caption when the table authors one")
			_check(rbtn != null and String(rbtn.theme_type_variation) == "GoldButton"
				and rbtn.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5,
				"the Roll verb wears GoldButton at the tap floor",
				String(rbtn.theme_type_variation) if rbtn != null else "<missing>")

	# Sink cards: heading + one card per catalog row; name, gold price, wrapped
	# detail, and a verb (GoldButton Buy, or a disabled GhostButton "Owned").
	if sinks != null:
		_check(sinks.get_child_count() >= 10,
			"the sink surface renders its heading plus one card per catalog row",
			"children=%d" % sinks.get_child_count())
		var sink_row := sinks.get_node_or_null("Sink_respawn_soulbind_ticket") as PanelContainer
		_check(sink_row != null and String(sink_row.theme_type_variation) == "CardPanel",
			"a sink is a CardPanel card")
		if sink_row != null:
			var sname := sink_row.find_child("Name", true, false) as Label
			var sprice := sink_row.find_child("Price", true, false) as Label
			var sdetail := sink_row.find_child("Detail", true, false) as Label
			var sbtn := sink_row.find_child("Buy", true, false) as Button
			_check(sname != null and sname.text == "Soulbinder's Ticket",
				"the sink card names the ware", str(sname.text) if sname != null else "<missing>")
			_check(sprice != null and sprice.text == "25 sigils"
				and sprice.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
				and String(sprice.theme_type_variation) == "CaptionLabel",
				"the sink price is a gold caption in its own column",
				str(sprice.text) if sprice != null else "<missing>")
			_check(sdetail != null and sdetail.text != ""
				and sdetail.autowrap_mode != TextServer.AUTOWRAP_OFF
				and String(sdetail.theme_type_variation) == "CaptionLabel",
				"the sink detail is a wrapping caption (not tooltip-only)")
			_check(sbtn != null and String(sbtn.theme_type_variation) == "GoldButton"
				and sbtn.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5,
				"the sink Buy verb wears GoldButton at the tap floor",
				String(sbtn.theme_type_variation) if sbtn != null else "<missing>")

	# The shared empty card: gold TitleLabel title + CaptionLabel hint.
	var empty: PanelContainer = panel._make_empty_card("No packs on the shelf", "The vault lists no sigil packs.")
	var etitle := empty.find_child("EmptyTitle", true, false) as Label if empty.find_child("EmptyTitle", true, false) != null else empty.get_child(0).get_child(0) as Label
	_check(empty.theme_type_variation == "CardPanel" and etitle != null and String(etitle.theme_type_variation) == "TitleLabel",
		"the empty state is the centred gold-title card",
		String(etitle.theme_type_variation) if etitle != null else "<missing>")
	empty.queue_free()

	box.queue_free()
	await process_frame


## ---------------------------------------------------------------------------
## 2. The report dialog on 1280x720: seated 560x480 board, six selectable type
##    stops in one ButtonGroup, live record swap, pinned verbs, readable
##    validation, the form inside ONE scroll.
## ---------------------------------------------------------------------------
func _leg_report_1280() -> void:
	var ReportKind = load(ReprPath)
	var box := _box_of(1280.0, 720.0)
	var dlg = load(ReportDialogPath).instantiate()
	box.add_child(dlg)
	await process_frame
	dlg.open_player_report("report_probe_reporter", "griefer_9")
	await process_frame
	await process_frame

	var board: Control = dlg.get_panel()
	var rect: Rect2 = board.get_global_rect()
	_check(Rect2(0, 0, 1280, 720).encloses(rect), "the report board sits inside the 1280x720 canvas", str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the report board is centred in the canvas (it used to draw 1799 px tall from the corner)",
		"rect=%s" % str(rect))
	_check(rect.size == Vector2(560, 480), "the report board keeps its authored 560x480 seat", str(rect.size))

	var type_box := _find(dlg, "TypeOptions") as Control
	_check(type_box != null, "the type picker is a clean selectable group, not a dropdown")
	_check(type_box is GridContainer and (type_box as GridContainer).columns == 2,
		"the type picker is a compact two-column grid (stops stay on screen above the fields)")
	var types: Array = ReportKind.types()
	var stops: Array = []
	if type_box != null:
		for child in type_box.get_children():
			if child is Button:
				stops.append(child)
	_check(stops.size() == types.size() and stops.size() == 6,
		"one stop per report type, in taxonomy order", "stops=%d" % stops.size())
	var all_pressed := 0
	var variations_ok := true
	var labels_ok := true
	var floor_ok := true
	for i in range(stops.size()):
		var stop: Button = stops[i]
		if stop.button_pressed:
			all_pressed += 1
		if String(stop.theme_type_variation) != "TabButton" or not stop.toggle_mode:
			variations_ok = false
		if stop.text != ReportKind.label(types[i]):
			labels_ok = false
		if stop.custom_minimum_size.y < UIStyles.tap_floor() - 0.5:
			floor_ok = false
	_check(variations_ok, "every type stop is a TabButton toggle (theme variation paints the lit row)")
	_check(labels_ok, "every type stop carries the reporter's own taxonomy label")
	_check(floor_ok, "every type stop meets the tap floor")
	_check(all_pressed == 1 and (stops[0] as Button).button_pressed,
		"exactly one stop is lit, and it is the opened type (Player Abuse)", "lit=%d" % all_pressed)

	var title := _find(dlg, "Header") as Control
	var title_label := _find(dlg, "Title") as Label
	_check(title_label != null and title_label.text == "Report Player" and String(title_label.theme_type_variation) == "TitleLabel",
		"the header names the opened type in the TitleLabel variation",
		title_label.text if title_label != null else "<missing>")
	var target_field := dlg.get("_target_field") as LineEdit
	var target_label := _find(dlg, "TargetLabel") as Label
	_check(target_field != null and target_field.text == "griefer_9" and target_field.visible
		and target_field.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5,
		"the reported player is prefilled and visible for Player Abuse")
	_check(target_label != null and target_label.visible
		and target_label.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
		"the target group heading wears the gold label rung")

	# Pick another type through the stop's own pressed signal (the a11y activate
	# path): title, target visibility, placeholder and help all follow.
	var bug_index: int = types.find(ReportKind.ReportType.BUG)
	var bug_stop: Button = stops[bug_index]
	bug_stop.pressed.emit()
	await process_frame
	var desc := dlg.get("_description_field") as TextEdit
	var help := _find(dlg, "HelpLabel") as Label
	var lit_now := 0
	for stop in stops:
		if (stop as Button).button_pressed:
			lit_now += 1
	_check(dlg.get("_report_type") == int(ReportKind.ReportType.BUG) and title_label.text == "Report Bug",
		"picking another stop swaps the title to that type's record", str(title_label.text))
	_check(lit_now == 1 and bug_stop.button_pressed,
		"the pressed stop moves: one lit row, no double highlight", "lit=%d" % lit_now)
	_check(target_field != null and not target_field.visible and not target_label.visible,
		"the target field hides for a type that needs no player name")
	_check(desc != null and str(desc.placeholder_text).begins_with("Describe what happened")
		and help != null and help.visible and String(help.theme_type_variation) == "CaptionLabel"
		and help.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the description placeholder and wrapping help caption follow the record")
	var fb_index: int = types.find(ReportKind.ReportType.FEEDBACK)
	(stops[fb_index] as Button).pressed.emit()
	await process_frame
	_check(help != null and not help.visible,
		"a type with no help copy hides the help line (no empty caption)")

	# Only the type stops count as lit: emit one feedback press twice and check
	# the group never leaves two rows pressed.
	(stops[fb_index] as Button).pressed.emit()
	await process_frame
	var lit_twice := 0
	for stop in stops:
		if (stop as Button).button_pressed:
			lit_twice += 1
	_check(lit_twice == 1, "pressing the current stop again keeps exactly one lit row", "lit=%d" % lit_twice)

	# The form scroll: fields inside, verbs pinned under it.
	var form_scroll := _find(dlg, "FormScroll") as ScrollContainer
	var form_body := _find(dlg, "FormBody") as Control
	var actions := _find(dlg, "Actions") as Control
	var submit := _find(dlg, "SubmitButton") as Button
	var cancel := _find(dlg, "CancelButton") as Button
	_check(form_scroll != null and type_box != null and form_scroll.is_ancestor_of(type_box)
		and desc != null and form_scroll.is_ancestor_of(desc),
		"the type group and the description ride the ONE FormScroll body")
	_check(form_scroll != null and actions != null and not form_scroll.is_ancestor_of(actions),
		"the action row is pinned OUTSIDE the scroll (always reachable)")
	if form_scroll != null and form_body != null:
		_check(form_body.size.y > form_scroll.size.y + 0.5,
			"the form is taller than its viewport, so it scrolls on the authored board",
			"content=%.1f viewport=%.1f" % [form_body.size.y, form_scroll.size.y])
	if actions != null:
		var act_rect: Rect2 = actions.get_global_rect()
		_check(act_rect.end.y <= rect.end.y + 0.5 and act_rect.position.y >= rect.position.y,
			"the pinned action row sits inside the board's bottom edge", str(act_rect))
	_check(submit != null and submit.text == "Submit Report"
		and String(submit.theme_type_variation) == "PrimaryButton"
		and submit.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5,
		"Submit Report wears PrimaryButton at the tap floor",
		String(submit.theme_type_variation) if submit != null else "<missing>")
	_check(cancel != null and String(cancel.theme_type_variation) == "GhostButton"
		and cancel.custom_minimum_size.y >= UIStyles.tap_floor() - 0.5,
		"Cancel wears GhostButton at the tap floor",
		String(cancel.theme_type_variation) if cancel != null else "<missing>")

	# Validation line: readable, coloured from the palette, never hidden.
	var notice := dlg.get("_cooldown_label") as Label
	desc.text = ""
	dlg.call("_on_submit")
	_check(notice != null and notice.visible and notice.text == "Please enter a description"
		and notice.get_theme_color("font_color") == UIStyles.COLORS.error
		and notice.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"an empty description answers a visible, wrapped error line",
		str(notice.text) if notice != null else "<missing>")
	desc.text = "short"
	dlg.call("_on_submit")
	_check(notice != null and notice.visible
		and str(notice.text).begins_with("Description too short"),
		"a short description answers the too-short error line", str(notice.text) if notice != null else "")
	# Back to Player Abuse: valid text but no target name answers its own error.
	(stops[0] as Button).pressed.emit()
	target_field.text = ""
	desc.text = "This player kept shouting slurs in the harbour chat."
	dlg.call("_on_submit")
	_check(notice != null and notice.visible and notice.text == "Please enter a player name",
		"a player report without a name answers the target error line",
		str(notice.text) if notice != null else "")
	dlg.call("_show_success", "Report submitted successfully. Thank you!")
	_check(notice != null and notice.visible
		and notice.get_theme_color("font_color") == UIStyles.COLORS.success,
		"a success notice paints the success colour from the palette")
	# The opened dialog must STILL sit inside the canvas after a wrapped notice.
	await process_frame
	var rect_after: Rect2 = board.get_global_rect()
	_check(Rect2(0, 0, 1280, 720).encloses(rect_after),
		"a wrapped validation notice never pushes the board out of the canvas", str(rect_after))

	box.queue_free()
	await process_frame


## ---------------------------------------------------------------------------
## 3. The 800x450 clamp: both boards shrink to the 92% box (414 px tall) and
##    their scroll bodies absorb the rest -- nothing draws below the frame.
## ---------------------------------------------------------------------------
func _leg_clamp_800() -> void:
	var box := _box_of(800.0, 450.0)
	var panel = load(PremiumPanelPath).new()
	box.add_child(panel)
	await process_frame
	panel.open(BUYER)
	await process_frame
	await process_frame
	var vault: Rect2 = panel.get_panel().get_global_rect()
	_check(Rect2(0, 0, 800, 450).encloses(vault), "the vault board fits the 800x450 canvas", str(vault))
	_check(vault.size.y <= CLAMP_800_MIN_H + 0.5 and vault.size.y >= 300.0,
		"the vault board clamps to the 92% box (<= 414 px tall), not past it", str(vault.size))
	var vscroll := _find(panel, "VaultScroll") as Control
	_check(vscroll != null and vscroll.size.y >= 100.0
		and vscroll.get_global_rect().end.y <= vault.end.y + 0.5,
		"the vault scroll body stays inside the clamped board",
		str(vscroll.get_global_rect()) if vscroll != null else "<missing>")
	box.queue_free()
	await process_frame

	var box2 := _box_of(800.0, 450.0)
	var dlg = load(ReportDialogPath).instantiate()
	box2.add_child(dlg)
	await process_frame
	dlg.open_player_report("report_probe_reporter", "griefer_9")
	await process_frame
	await process_frame
	var report: Rect2 = dlg.get_panel().get_global_rect()
	_check(Rect2(0, 0, 800, 450).encloses(report), "the report board fits the 800x450 canvas", str(report))
	_check(report.size.y <= CLAMP_800_MIN_H + 0.5 and report.size.y >= 300.0,
		"the report board clamps to the 92% box (<= 414 px tall), not past it", str(report.size))
	var fscroll := _find(dlg, "FormScroll") as Control
	var actions := _find(dlg, "Actions") as Control
	_check(fscroll != null and fscroll.size.y >= 100.0
		and fscroll.get_global_rect().end.y <= report.end.y + 0.5,
		"the report scroll body stays inside the clamped board",
		str(fscroll.get_global_rect()) if fscroll != null else "<missing>")
	_check(actions != null and actions.get_global_rect().end.y <= report.end.y + 0.5,
		"the report verbs stay inside the clamped board (never below the frame)",
		str(actions.get_global_rect()) if actions != null else "<missing>")
	box2.queue_free()
	await process_frame


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	print("shop_report_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0 or _fail > 0:
		print("SHOP-REPORT-PANEL-FAILED")
		quit(1)
		return
	print("SHOP-REPORT-PANEL-ALL-OK")
	quit(0)
