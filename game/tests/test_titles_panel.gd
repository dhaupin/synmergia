## test_titles_panel.gd - the Titles pane wears the panel family and tells the
## truth in every state.
##
## Pass 8's AAA sweep of the Titles pane found these defects a player meets on
## the first open:
##
##   * "Preview" and "Unlocked Titles" painted gold on a bare default-size
##     label instead of the label-rung gold heading Market and Blacksmith use;
##   * the four slot buttons (Color, Unequip) were bare `Button.new()` in the
##     default style, one above the other; Unequip was disabled with no reason
##     and the dialog's two equip buttons were bare buttons at a literal 44;
##   * the unlocked list was an ItemList wrapped in a DragScroll: a nested
##     scroller, and its rows carried no caption and no tap-floor button;
##   * the empty roster was a lone wrapped line, not the centred card the other
##     panes use;
##   * every answer (equipped, unequipped, colour saved, refusal) was a toast
##     only -- no status line on the pane, and nothing announced politely;
##   * a title with no prefix and no suffix opened an EMPTY equip dialog.
##
## The gate mounts the REAL pane on a 1280x720 canvas under the window theme,
## drives the REAL TitleService, and reads what the player gets.
## Run: bash scripts/godot_test_runner.sh test_titles_panel
extends SceneTree

const PANEL_PATH := "res://ui/components/title_ui.gd"
const TitleData := preload("res://core/schemas/title_data.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")
const IconResolver := preload("res://core/utils/icon_resolver.gd")

const PID := "tpanel_a"
const EMPTY_TITLE := "No titles unlocked yet"
const STATUS_PICK := "Select Equip on a title to wear it as a prefix or a suffix."

var _pass: int = 0
var _fail: int = 0
var _svc: Node = null
var _layer: CanvasLayer = null
var _pane: Control = null
var _theme_before: Theme = null
var _size_before: Vector2i = Vector2i.ZERO


func _initialize() -> void:
	await process_frame
	await _run()
	print("TITLES_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	_svc = root.get_node_or_null("TitleService")
	_check(_svc != null, "TitleService autoload is present")
	if _svc == null:
		return
	_cleanup_player()
	var script: Script = load(PANEL_PATH)
	_check(script != null, "the Titles pane script loads")
	if script == null:
		return

	# The live mount: the window's theme on a 1280x720 canvas, the pane on a
	# CanvasLayer (MenuManager's shape) so its controls resolve the theme.
	var UITheme = load("res://core/ui/ui_theme.gd")
	_theme_before = root.theme
	_size_before = root.size
	root.theme = UITheme.build(null)
	root.size = Vector2i(1280, 720)
	await process_frame
	_layer = CanvasLayer.new()
	_layer.name = "TitlesPanelLayer"
	root.add_child(_layer)
	await process_frame

	_pane = script.new()
	_pane.name = "TitlePanelTest"
	_layer.add_child(_pane)
	await process_frame
	_pane.open(PID)
	await _frames(4)

	await _leg_empty()
	await _leg_unlocked()
	await _leg_equip_dialog()
	await _leg_unequip_and_colour()
	_leg_row_edges()

	# Cleanup: leave no probe titles behind, restore the window.
	_cleanup_player()
	if _pane != null and is_instance_valid(_pane):
		_pane.queue_free()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	root.theme = _theme_before
	root.size = _size_before
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _cleanup_player() -> void:
	if _svc == null:
		return
	var titles: Dictionary = _svc.get("_player_titles")
	titles.erase(PID)
	_svc.call("_persist_player_titles", PID)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _node(node_name: String) -> Node:
	return _pane.find_child(node_name, true, false)


func _desc(control: Control) -> String:
	if control != null and "accessibility_description" in control:
		return str(control.get("accessibility_description"))
	return ""


func _label_with_text(page: Node, text: String) -> Label:
	for child in page.find_children("*", "Label", true, false):
		var label := child as Label
		if label != null and label.text == text:
			return label
	return null


## 1. Nothing unlocked: the empty card, the one empty word, the hint line, the
##    disabled Unequip gate with its reason, and the panel fits the canvas.
func _leg_empty() -> void:
	var empty: CenterContainer = _node("TitlesEmpty") as CenterContainer
	var scroll: Control = _node("TitlesScroll") as Control
	_check(empty != null and empty.visible and scroll != null and not scroll.visible,
		"empty -- the centred empty card shows where the list would be",
		"empty=%s scroll=%s" % [str(empty.visible) if empty else "?", str(scroll.visible) if scroll else "?"])
	var title: Label = _node("EmptyTitle") as Label
	var hint: Label = _node("EmptyHint") as Label
	_check(title != null and title.text == EMPTY_TITLE and String(title.theme_type_variation) == "TitleLabel",
		"empty -- the card opens with the gold title-rung line", title.text if title else "<null>")
	_check(hint != null and hint.text == "Earn titles through deeds and achievements."
			and String(hint.theme_type_variation) == "CaptionLabel",
		"empty -- the caption gives the next step in the caption variation",
		hint.text if hint else "<null>")
	var card: Node = _node("EmptyCard")
	_check(card is PanelContainer and String((card as PanelContainer).theme_type_variation) == "CardPanel",
		"empty -- the card rides the CardPanel variation")

	var prefix_lbl: Label = _node("PrefixLabel") as Label
	var suffix_lbl: Label = _node("SuffixLabel") as Label
	_check(prefix_lbl != null and prefix_lbl.text == UIStyles.EMPTY_TEXT
			and suffix_lbl != null and suffix_lbl.text == UIStyles.EMPTY_TEXT,
		"slots -- an unequipped slot reads the one empty word",
		"%s / %s" % [prefix_lbl.text if prefix_lbl else "?", suffix_lbl.text if suffix_lbl else "?"])

	var prefix_unequip: Button = _node("PrefixUnequipBtn") as Button
	var suffix_unequip: Button = _node("SuffixUnequipBtn") as Button
	_check(prefix_unequip != null and prefix_unequip.disabled
			and prefix_unequip.tooltip_text == "No prefix title is equipped."
			and _desc(prefix_unequip) == "No prefix title is equipped.",
		"unequip -- a worn-nothing prefix slot locks Unequip and says why on hover and to AT",
		"disabled=%s tooltip='%s' desc='%s'" % [str(prefix_unequip.disabled) if prefix_unequip else "?",
			prefix_unequip.tooltip_text if prefix_unequip else "", _desc(prefix_unequip)])
	_check(suffix_unequip != null and suffix_unequip.disabled
			and suffix_unequip.tooltip_text == "No suffix title is equipped.",
		"unequip -- and the suffix slot likewise",
		"disabled=%s tooltip='%s'" % [str(suffix_unequip.disabled) if suffix_unequip else "?",
			suffix_unequip.tooltip_text if suffix_unequip else ""])

	var prefix_color: Button = _node("PrefixColorBtn") as Button
	var suffix_color: Button = _node("SuffixColorBtn") as Button
	for pair in [["PrefixColorBtn", prefix_color], ["SuffixColorBtn", suffix_color]]:
		var btn: Button = pair[1]
		_check(btn != null and String(btn.theme_type_variation) == "GhostButton"
				and btn.custom_minimum_size.y >= UIStyles.tap_floor()
				and btn.tooltip_text != "",
			"buttons -- %s is a ghost button at the tap floor with a tooltip" % str(pair[0]),
			"variation=%s h=%.0f tooltip='%s'" % [String(btn.theme_type_variation) if btn else "?",
				btn.custom_minimum_size.y if btn else -1.0, btn.tooltip_text if btn else ""])
	for pair in [["PrefixUnequipBtn", prefix_unequip], ["SuffixUnequipBtn", suffix_unequip]]:
		var btn2: Button = pair[1]
		_check(btn2 != null and String(btn2.theme_type_variation) == "GhostButton"
				and btn2.custom_minimum_size.y >= UIStyles.tap_floor(),
			"buttons -- %s is a ghost button at the tap floor" % str(pair[0]),
			"variation=%s h=%.0f" % [String(btn2.theme_type_variation) if btn2 else "?",
				btn2.custom_minimum_size.y if btn2 else -1.0])
	_check(prefix_color != null and str(prefix_color.get("accessibility_name")) == "Prefix title colour"
			and suffix_color != null and str(suffix_color.get("accessibility_name")) == "Suffix title colour",
		"buttons -- the two Color buttons name their own slot to screen readers",
		"%s / %s" % [str(prefix_color.get("accessibility_name")) if prefix_color else "?",
			str(suffix_color.get("accessibility_name")) if suffix_color else "?"])
	_check(prefix_unequip != null and str(prefix_unequip.get("accessibility_name")) == "Unequip prefix title"
			and suffix_unequip != null and str(suffix_unequip.get("accessibility_name")) == "Unequip suffix title",
		"buttons -- the two Unequip buttons name their own slot to screen readers",
		"%s / %s" % [str(prefix_unequip.get("accessibility_name")) if prefix_unequip else "?",
			str(suffix_unequip.get("accessibility_name")) if suffix_unequip else "?"])

	var status: Label = _node("TitlesStatus") as Label
	_check(status != null and not status.visible and status.text == "",
		"empty -- the empty card owns the words and the bottom status line stays quiet",
		("%s visible=%s" % [status.text, str(status.visible)]) if status else "<null>")
	_check(status != null and int(status.get("accessibility_live")) == UIStyles.LIVE_POLITE,
		"status -- the line is a polite live region",
		str(status.get("accessibility_live")) if status else "<null>")
	_check(hint != null and title != null and hint.text != title.text
			and not hint.text.begins_with("Titles you earn"),
		"empty -- the card hint is not repeated by a second footer line",
		hint.text if hint else "<null>")

	var preview: Label = _node("PreviewLabel") as Label
	var preview_card: Node = _node("PreviewCard")
	_check(preview != null and preview.text == UIStyles.PREVIEW_BASE_NAME,
		"preview -- nothing equipped reads the one base name", preview.text if preview else "<null>")
	_check(preview_card is PanelContainer
			and String((preview_card as PanelContainer).theme_type_variation) == "CardPanel",
		"preview -- the sample name rides a CardPanel plate")

	# Headings: the gold accent at the label rung (Market / Blacksmith law).
	var preview_heading := _label_with_text(_pane, "Preview")
	var list_heading := _label_with_text(_pane, "Unlocked Titles")
	_check(preview_heading != null and list_heading != null
			and preview_heading.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and list_heading.get_theme_color("font_color") == UIStyles.COLORS.accent_gold
			and preview_heading.get_theme_font_size("font_size") == UIStyles.font_rung("label")
			and list_heading.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"headings -- Preview and Unlocked Titles are the gold label-rung headings",
		"%s / %s" % [str(preview_heading.get_theme_font_size("font_size")) if preview_heading else "?",
			str(list_heading.get_theme_font_size("font_size")) if list_heading else "?"])

	# The header row the base panel adds: the title in the TitleLabel variation.
	var header_title: Label = _node("Title") as Label
	_check(header_title != null and header_title.text == "Titles"
			and String(header_title.theme_type_variation) == "TitleLabel",
		"header -- the panel title is the shared TitleLabel heading",
		header_title.text if header_title else "<null>")

	# Fit: the plate sits inside the 1280x720 canvas and its minimum fits the
	# 800x450 floor's 92% clamp.
	var plate: Control = _pane.get_panel() as Control
	var canvas := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	_check(plate != null and canvas.encloses(plate.get_global_rect()),
		"fit -- the plate sits inside the 1280x720 canvas",
		"plate=%s canvas=%s" % [str(plate.get_global_rect()) if plate else "?", str(canvas)])
	# The board's minimum is its authored box; what has to fit the floor's 92%
	# clamp is the CONTENT minimum plus the panel's own margins.
	var main_box: Control = _node("Main") as Control
	var box_style: StyleBox = plate.get_theme_stylebox("panel") if plate != null else null
	var pad := Vector2.ZERO
	if box_style != null:
		pad = Vector2(box_style.content_margin_left + box_style.content_margin_right,
			box_style.content_margin_top + box_style.content_margin_bottom)
	var content_min: Vector2 = (main_box.get_combined_minimum_size() if main_box != null else Vector2.ZERO) + pad
	_check(content_min.x <= 800.0 * 0.92 and content_min.y <= 450.0 * 0.92,
		"fit -- the content minimum fits the 800x450 floor's 92% clamp",
		"content min=%s floor=(736, 414)" % str(content_min))


## 2. Titles unlocked: rows in the list, a row per title with its caption and an
##    Equip button, the status prompt, and the empty card gone.
func _leg_unlocked() -> void:
	var unlocked: bool = bool(_svc.call("unlock", PID, "explorer"))
	_check(unlocked, "unlock -- TitleService unlocks the Explorer title for the probe")
	var unlocked2: bool = bool(_svc.call("unlock", PID, "first_blood"))
	_check(unlocked2, "unlock -- TitleService unlocks the Bloodletter title for the probe")
	_pane.call("_refresh")
	await _frames(3)

	var empty: CenterContainer = _node("TitlesEmpty") as CenterContainer
	var scroll: Control = _node("TitlesScroll") as Control
	_check(empty != null and not empty.visible and scroll != null and scroll.visible,
		"list -- the rows replace the empty card")
	var rows: VBoxContainer = _node("TitlesList") as VBoxContainer
	_check(rows != null and rows.get_child_count() == 2,
		"list -- one row per unlocked title", str(rows.get_child_count()) if rows else "<null>")
	var row: Node = _node("TitleRow_explorer")
	_check(row != null, "list -- the Explorer row is named TitleRow_explorer")
	if row == null:
		return
	var name_label: Label = row.find_child("TitleName", true, false) as Label
	var forms: Label = row.find_child("TitleForms", true, false) as Label
	_check(name_label != null and name_label.text == "Explorer"
			and name_label.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"row -- the title name is the label rung", name_label.text if name_label else "<null>")
	_check(forms != null and forms.text == "Prefix and suffix title"
			and String(forms.theme_type_variation) == "CaptionLabel",
		"row -- the caption names the forms the title can wear", forms.text if forms else "<null>")
	var equip: Button = row.find_child("Equip_explorer", true, false) as Button
	_check(equip != null and not equip.disabled
			and String(equip.theme_type_variation) == "PrimaryButton"
			and equip.custom_minimum_size.y >= UIStyles.tap_floor(),
		"row -- Equip is a green PrimaryButton at the tap floor",
		"variation=%s h=%.0f" % [String(equip.theme_type_variation) if equip else "?",
			equip.custom_minimum_size.y if equip else -1.0])
	_check(equip != null and str(equip.get("accessibility_name")) == "Equip Explorer"
			and equip.tooltip_text != "",
		"row -- Equip names the title to AT and carries its description on hover",
		"name='%s' tooltip='%s'" % [str(equip.get("accessibility_name")) if equip else "?",
			equip.tooltip_text if equip else ""])
	# The painted title icon (icons/titles/<name>.png): leading the row, 32 px,
	# non-interactive, the exact texture TitleData.icon_path names.
	var row_icon: TextureRect = row.find_child("TitleIcon", true, false) as TextureRect
	var explorer_tex: Texture2D = IconResolver.try_icon("res://icons/titles/explorer.png")
	_check(row_icon != null and row_icon.visible and row_icon.texture != null
			and explorer_tex != null and row_icon.texture.get_size() == explorer_tex.get_size()
			and row_icon.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and row_icon.custom_minimum_size == Vector2(32, 32)
			and row_icon.get_index() == 0,
		"row -- TitleIcon leads the row with the painted Explorer icon and ignores the mouse",
		"size=%s" % (str(row_icon.texture.get_size()) if row_icon != null and row_icon.texture != null else "<null>"))
	var child_icon: Node = row.find_child("TitleIcon", true, false)
	_check(child_icon != null and child_icon.get_parent() == row,
		"row -- TitleIcon is a direct child of the row",
		str(child_icon.get_path()) if child_icon != null else "<null>")

	var status: Label = _node("TitlesStatus") as Label
	_check(status != null and status.text == STATUS_PICK
			and status.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
		"status -- with titles the line prompts for a pick, back to muted",
		status.text if status else "<null>")


## 3. The equip dialog: its buttons are the theme's CTA family at the tap floor,
##    and a prefix press equips the title, updates the slot, preview and status.
func _leg_equip_dialog() -> void:
	var explorer_tex_slot: Texture2D = IconResolver.try_icon("res://icons/titles/explorer.png")
	var equip: Button = _node("Equip_explorer") as Button
	if equip == null:
		_check(false, "dialog -- Equip button exists")
		return
	equip.pressed.emit()
	await _frames(2)
	var modal: Control = null
	for child in _layer.get_children():
		if child is Control and child.has_method("close_modal"):
			modal = child as Control
	_check(modal != null, "dialog -- pressing Equip opens the InteractionModal")
	if modal == null:
		return
	var prefix_btn: Button = null
	var suffix_btn: Button = null
	for child in modal.find_children("*", "Button", true, false):
		var btn := child as Button
		if btn.text == "Equip as Prefix":
			prefix_btn = btn
		elif btn.text == "Equip as Suffix":
			suffix_btn = btn
	_check(prefix_btn != null and String(prefix_btn.theme_type_variation) == "PrimaryButton"
			and prefix_btn.custom_minimum_size.y >= UIStyles.tap_floor(),
		"dialog -- Equip as Prefix is the green PrimaryButton at the tap floor",
		"variation=%s" % (String(prefix_btn.theme_type_variation) if prefix_btn else "<missing>"))
	_check(suffix_btn != null and String(suffix_btn.theme_type_variation) == "GoldButton"
			and suffix_btn.custom_minimum_size.y >= UIStyles.tap_floor(),
		"dialog -- Equip as Suffix is the gold button at the tap floor",
		"variation=%s" % (String(suffix_btn.theme_type_variation) if suffix_btn else "<missing>"))
	# The dialog's leading row carries the same 32 px painted title icon the
	# unlocked row leads with, beside the form caption.
	var head_icon: TextureRect = modal.find_child("EquipTitleIcon", true, false) as TextureRect
	var head_forms: Label = modal.find_child("EquipForms", true, false) as Label
	var head_row: Node = modal.find_child("EquipTitleRow", true, false)
	_check(head_icon != null and head_icon.visible and head_icon.texture != null
			and explorer_tex_slot != null and head_icon.texture == explorer_tex_slot
			and head_icon.custom_minimum_size == Vector2(32, 32)
			and head_icon.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and head_row != null and head_icon.get_parent() == head_row
			and head_forms != null and head_forms.text == "Prefix and suffix title",
		"dialog -- EquipTitleIcon leads with the 32 px painted title icon beside the form caption",
		"size=%s caption='%s'" % [
			str(head_icon.texture.get_size()) if head_icon != null and head_icon.texture != null else "<null>",
			head_forms.text if head_forms != null else "<null>"])
	# Each equip action carries the title's own icon, capped at 24 px by the
	# Button icon_max_width constant so the painted source never grows the CTA.
	_check(prefix_btn != null and String(prefix_btn.name) == "EquipPrefixAction"
			and prefix_btn.icon != null and explorer_tex_slot != null and prefix_btn.icon == explorer_tex_slot
			and not prefix_btn.expand_icon and prefix_btn.get_theme_constant("icon_max_width") == 24,
		"dialog -- the prefix action carries the title's painted icon capped at 24 px",
		"icon=%s cap=%s" % [
			"set" if prefix_btn != null and prefix_btn.icon != null else "<none>",
			str(prefix_btn.get_theme_constant("icon_max_width")) if prefix_btn != null else "?"])
	_check(suffix_btn != null and String(suffix_btn.name) == "EquipSuffixAction"
			and suffix_btn.icon != null and explorer_tex_slot != null and suffix_btn.icon == explorer_tex_slot
			and not suffix_btn.expand_icon and suffix_btn.get_theme_constant("icon_max_width") == 24,
		"dialog -- the suffix action carries the title's painted icon capped at 24 px",
		"icon=%s cap=%s" % [
			"set" if suffix_btn != null and suffix_btn.icon != null else "<none>",
			str(suffix_btn.get_theme_constant("icon_max_width")) if suffix_btn != null else "?"])
	# A title with no form and no icon: no action rows, no icon, NoForms stands.
	var bare_title: TitleData = TitleData.new()
	bare_title.id = "probe_bare_form"
	bare_title.display_name = "Probe Bare"
	var bare_box := VBoxContainer.new()
	bare_box.name = "ProbeBareBox"
	_pane.add_child(bare_box)
	_pane.call("_build_equip_dialog", bare_box, null, bare_title)
	var bare_icon: TextureRect = bare_box.find_child("EquipTitleIcon", true, false) as TextureRect
	var bare_forms: Label = bare_box.find_child("NoForms", true, false) as Label
	var bare_actions: Array = bare_box.find_children("Equip*Action", "Button", true, false)
	_check(bare_icon != null and not bare_icon.visible and bare_icon.texture == null
			and bare_actions.is_empty() and bare_forms != null,
		"dialog -- a formless, icon-less title shows no action icon and keeps the NoForms caption",
		"icon_visible=%s actions=%d" % [str(bare_icon.visible) if bare_icon != null else "?", bare_actions.size()])
	bare_box.queue_free()
	if prefix_btn == null:
		return
	prefix_btn.pressed.emit()
	await _frames(3)

	var prefix_lbl: Label = _node("PrefixLabel") as Label
	var suffix_lbl: Label = _node("SuffixLabel") as Label
	_check(prefix_lbl != null and prefix_lbl.text == "[The Explorer]",
		"equip -- the prefix slot shows the worn prefix", prefix_lbl.text if prefix_lbl else "<null>")
	var prefix_icon: TextureRect = _node("PrefixIcon") as TextureRect
	var explorer_slot_tex: Texture2D = IconResolver.try_icon("res://icons/titles/explorer.png")
	_check(prefix_icon != null and prefix_icon.visible and prefix_icon.texture != null
			and explorer_slot_tex != null and prefix_icon.texture.get_size() == explorer_slot_tex.get_size()
			and prefix_icon.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and _node("PrefixValueRow") != null
			and prefix_lbl != null and prefix_lbl.get_parent() == _node("PrefixValueRow"),
		"equip -- the prefix slot shows the worn title's painted icon beside its name",
		"size=%s" % (str(prefix_icon.texture.get_size()) if prefix_icon != null and prefix_icon.texture != null else "<null>"))
	_check(suffix_lbl != null and suffix_lbl.text == UIStyles.EMPTY_TEXT,
		"equip -- the suffix slot stays empty", suffix_lbl.text if suffix_lbl else "<null>")
	var prefix_unequip: Button = _node("PrefixUnequipBtn") as Button
	_check(prefix_unequip != null and not prefix_unequip.disabled
			and prefix_unequip.tooltip_text == "Clear the equipped prefix title.",
		"equip -- Unequip unlocks and its tooltip says what the press does",
		"disabled=%s tooltip='%s'" % [str(prefix_unequip.disabled) if prefix_unequip else "?",
			prefix_unequip.tooltip_text if prefix_unequip else ""])
	var preview: Label = _node("PreviewLabel") as Label
	_check(preview != null and preview.text == "[The Explorer] %s" % UIStyles.PREVIEW_BASE_NAME,
		"equip -- the preview composes the prefix onto the base name",
		preview.text if preview else "<null>")
	var status: Label = _node("TitlesStatus") as Label
	_check(status != null and status.text == "Equipped Explorer as your prefix title."
			and status.get_theme_color("font_color") == UIStyles.COLORS.success,
		"equip -- the status line says what was equipped in the success ink",
		status.text if status else "<null>")


## 4. Unequip, the suffix slot, the title colour and the reopen reset.
func _leg_unequip_and_colour() -> void:
	var prefix_unequip: Button = _node("PrefixUnequipBtn") as Button
	if prefix_unequip != null:
		prefix_unequip.pressed.emit()
		await _frames(3)
	var prefix_lbl: Label = _node("PrefixLabel") as Label
	var preview: Label = _node("PreviewLabel") as Label
	var status: Label = _node("TitlesStatus") as Label
	_check(prefix_lbl != null and prefix_lbl.text == UIStyles.EMPTY_TEXT
			and prefix_unequip != null and prefix_unequip.disabled
			and prefix_unequip.tooltip_text == "No prefix title is equipped.",
		"unequip -- the prefix clears, the button locks again and says why",
		"text=%s" % (prefix_lbl.text if prefix_lbl else "?"))
	var cleared_icon: TextureRect = _node("PrefixIcon") as TextureRect
	_check(cleared_icon != null and not cleared_icon.visible and cleared_icon.texture == null,
		"unequip -- the prefix slot hides and clears its icon",
		"visible=%s" % (str(cleared_icon.visible) if cleared_icon != null else "<null>"))
	_check(preview != null and preview.text == UIStyles.PREVIEW_BASE_NAME,
		"unequip -- the preview returns to the base name", preview.text if preview else "<null>")
	_check(status != null and status.text == "Prefix title unequipped."
			and status.get_theme_color("font_color") == UIStyles.COLORS.success,
		"unequip -- the status line says the prefix was cleared",
		status.text if status else "<null>")

	# Suffix through the service path the dialog uses.
	_pane.call("_equip_title", "first_blood", "suffix")
	await _frames(2)
	var suffix_lbl: Label = _node("SuffixLabel") as Label
	preview = _node("PreviewLabel") as Label
	_check(suffix_lbl != null and suffix_lbl.text == "the bloodletter"
			and preview != null and preview.text == "%s, the bloodletter" % UIStyles.PREVIEW_BASE_NAME,
		"suffix -- the suffix slot and preview compose the suffix form",
		"%s | %s" % [suffix_lbl.text if suffix_lbl else "?", preview.text if preview else "?"])

	# The colour: the saved key repaints the preview and the worn slot.
	_pane.call("_apply_color_key", "info")
	await _frames(2)
	suffix_lbl = _node("SuffixLabel") as Label
	preview = _node("PreviewLabel") as Label
	status = _node("TitlesStatus") as Label
	_check(preview != null and preview.get_theme_color("font_color") == UIStyles.COLORS["info"]
			and suffix_lbl != null and suffix_lbl.get_theme_color("font_color") == UIStyles.COLORS["info"],
		"colour -- the preview and the worn slot draw the saved palette ink",
		"preview=%s" % (str(preview.get_theme_color("font_color")) if preview else "?"))
	_check(status != null and status.text == "Title colour saved."
			and status.get_theme_color("font_color") == UIStyles.COLORS.success,
		"colour -- the status line says the colour was saved", status.text if status else "<null>")

	# A reopen starts from the neutral prompt again, not the last green line,
	# and still shows what is worn.
	_pane.close()
	await process_frame
	_pane.open(PID)
	await _frames(3)
	status = _node("TitlesStatus") as Label
	suffix_lbl = _node("SuffixLabel") as Label
	_check(status != null and status.text == STATUS_PICK
			and status.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
		"reopen -- the status line resets to the muted prompt",
		status.text if status else "<null>")
	_check(suffix_lbl != null and suffix_lbl.text == "the bloodletter",
		"reopen -- the worn suffix is still shown", suffix_lbl.text if suffix_lbl else "<null>")

	# Clean the colour key and the suffix so the row legs see a quiet pane.
	_pane.call("_apply_color_key", "")
	_pane.call("_on_unequip_suffix")
	await _frames(2)


## 5. Row shapes the shipped title data does not happen to contain: a prefix-only
##    title, a suffix-only title, and a title with no form at all (it used to
##    open an empty equip dialog).
func _leg_row_edges() -> void:
	var prefix_only := TitleData.new()
	prefix_only.id = "tpanel_prefix_only"
	prefix_only.display_name = "Prefix Only"
	prefix_only.prefix_form = "The Prefix"
	prefix_only.suffix_form = ""
	var suffix_only := TitleData.new()
	suffix_only.id = "tpanel_suffix_only"
	suffix_only.display_name = "Suffix Only"
	suffix_only.prefix_form = ""
	suffix_only.suffix_form = "the suffix"
	var no_form := TitleData.new()
	no_form.id = "tpanel_no_form"
	no_form.display_name = "Decorative"
	no_form.prefix_form = ""
	no_form.suffix_form = ""
	var long_title := TitleData.new()
	long_title.id = "tpanel_long"
	long_title.display_name = "The Very Long Honorific Of An Unreasonably Wordy Title"
	long_title.prefix_form = "The Very Long Honorific"
	long_title.suffix_form = ""

	var row_a: Node = _pane.call("_make_title_row", prefix_only)
	var forms_a: Label = row_a.find_child("TitleForms", true, false) as Label
	_check(forms_a != null and forms_a.text == "Prefix title",
		"row -- a prefix-only title says Prefix title", forms_a.text if forms_a else "<null>")
	var row_b: Node = _pane.call("_make_title_row", suffix_only)
	var forms_b: Label = row_b.find_child("TitleForms", true, false) as Label
	_check(forms_b != null and forms_b.text == "Suffix title",
		"row -- a suffix-only title says Suffix title", forms_b.text if forms_b else "<null>")
	var row_c: Node = _pane.call("_make_title_row", no_form)
	var forms_c: Label = row_c.find_child("TitleForms", true, false) as Label
	var equip_c: Button = row_c.find_child("Equip_tpanel_no_form", true, false) as Button
	_check(forms_c != null and forms_c.text == "No prefix or suffix form.",
		"row -- a title with no form says so on its caption", forms_c.text if forms_c else "<null>")
	_check(equip_c != null and equip_c.disabled
			and equip_c.tooltip_text == "This title has no prefix or suffix form."
			and _desc(equip_c) == "This title has no prefix or suffix form.",
		"row -- a title with no form cannot open a dialog and its Equip says why",
		"disabled=%s tooltip='%s'" % [str(equip_c.disabled) if equip_c else "?",
			equip_c.tooltip_text if equip_c else ""])
	var modal_before: int = 0
	for child in _layer.get_children():
		if child is Control and child.has_method("close_modal"):
			modal_before += 1
	if equip_c != null:
		equip_c.pressed.emit()
	await _frames(2)
	var modal_after: int = 0
	for child in _layer.get_children():
		if child is Control and child.has_method("close_modal"):
			modal_after += 1
	_check(modal_after == modal_before,
		"row -- a disabled Equip opens no modal", "%d -> %d" % [modal_before, modal_after])

	var row_d: Node = _pane.call("_make_title_row", long_title)
	var name_d: Label = row_d.find_child("TitleName", true, false) as Label
	_check(name_d != null and name_d.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and name_d.size_flags_horizontal == Control.SIZE_EXPAND_FILL,
		"row -- a long title name ellipsizes and never widens the board")
	for row in [row_a, row_b, row_c, row_d]:
		if row != null:
			row.free()
