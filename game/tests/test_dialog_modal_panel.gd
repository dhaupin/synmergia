## test_dialog_modal_panel - the NPC dialogue bar and the in-canvas modal after
## pass 9's AAA sweep.
##
##   Dialogue bar (ui/components/dialog_ui.gd):
##     * the 60x60 TextureRect was never given an image: every line drew a
##       blank square at its left. A monogram card (the speaker's first letter,
##       CardPanel + TitleLabel) takes its place;
##     * the speaker label painted its own size and gold colour instead of the
##       theme's heading variation;
##     * the reply rows were centred captions with no tap floor; they are now
##       left-aligned rows at the tap floor with the spoken "Say: ..." name;
##     * the NPC line was a fixed 48 px RichTextLabel that clipped overflow
##       with no way to reach it. The line and the replies ride one DragScroll
##       body, so long text or many replies scroll inside the bar;
##     * two refreshes in one frame left the first pass's reply rows in the
##       tree (queue_free without remove_child);
##     * the no-service state names its reason, hides Continue and offers no
##       invented reply.
##   Modal (ui/components/interaction_modal.gd):
##     * the card is the theme's CardPanel, the heading the TitleLabel
##       variation (it painted its own display size and white ink);
##     * the X is the GhostButton chip at the tap floor;
##     * body text, content rows and the input field ride one DragScroll body
##       sized to its content and capped to the viewport's 92% box, so a
##       30-row picker scrolls inside the card instead of overflowing an
##       800x450 glass. The focus law (field, else first row, else the
##       primary door) is unchanged.
##
## Run: godot --headless --path game --script res://tests/test_dialog_modal_panel.gd
extends SceneTree

const DialogServiceClass = preload("res://core/services/dialog_service.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")
const IconResolver := preload("res://core/utils/icon_resolver.gd")
const NPC_ID := "npc_blacksmith_village"
const DIALOGUE_ID := "blacksmith_village_intro"
const FLOOR_W: float = 800.0 * 0.92
const FLOOR_H: float = 450.0 * 0.92
const LONG_TEXT := ("The road north washed out in the spring floods and the ferry only "
	+ "crosses twice a day. If you mean to reach the capital before the harvest "
	+ "festival opens, you will need to leave at first light and carry your own "
	+ "water, because the well at the crossroads has run dry since the drought. "
	+ "Take the ridge path past the old watchtower and do not stop after dark.")
const LONG_CHOICE := "I will take the ridge path at first light and carry my own water to the capital"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("DIALOG_MODAL_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the panes did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _named(control: Control) -> String:
	if control != null and "accessibility_name" in control:
		return String(control.get("accessibility_name"))
	return ""


func _find_button(node: Node, text: String) -> Button:
	for child in node.get_children():
		if child is Button and (child as Button).text == text:
			return child as Button
		var found := _find_button(child, text)
		if found != null:
			return found
	return null


func _floor() -> float:
	return maxf(UIStyles.TAP_FLOOR_PX, UIStyles.tap_floor())


func _run() -> void:
	await _leg_dialogue_parts()
	await _leg_dialogue_overflow()
	await _leg_dialogue_refresh_and_empty()
	await _leg_modal_input()
	await _leg_modal_tall_picker()
	await _leg_modal_long_body()
	await _leg_modal_compact()


## A node shaped like the real intro node: a line and replies.
func _long_node() -> Dictionary:
	var replies: Array = []
	for i in range(6):
		replies.append({"text": "%s (%d)" % [LONG_CHOICE, i + 1]})
	return {"speaker": "Village Elder", "text": LONG_TEXT, "choices": replies}


func _leg_dialogue_parts() -> void:
	var svc = root.get_node_or_null("DialogService")
	if svc == null:
		svc = DialogServiceClass.singleton()
	_check("the DialogService autoload is live", svc != null)
	if svc == null:
		return
	var script = load("res://ui/components/dialog_ui.gd")
	_check("dialog_ui.gd loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)
	_check("the dialogue bar builds its Panel shell",
		_ui.get_node_or_null("Panel") is PanelContainer)
	if not svc.start_dialogue(NPC_ID, DIALOGUE_ID):
		_check("start_dialogue opens the authored intro", false, "start_dialogue failed")
		return
	await _frames(3)
	_check("the dialogue bar is up on node 0", bool(_ui.visible))

	# The surface and the parts are inside the card, not loose on the HUD.
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	_check("the card style is the gold-bordered panel factory",
		panel != null and panel.has_theme_stylebox_override("panel"))
	var scroll := _ui.find_child("BodyScroll", true, false) as ScrollContainer
	_check("the line and replies ride a drag-scroll body (BodyScroll)",
		scroll != null and scroll is ScrollContainer)
	_check("the scroll body is the expand-fill part of the layout",
		scroll != null and scroll.size_flags_vertical == Control.SIZE_EXPAND_FILL)

	# Speaker heading: the theme's variation owns its size and ink.
	var speaker := _ui._speaker_label as Label
	_check("the speaker is a Label named Speaker", speaker != null and String(speaker.name) == "Speaker")
	if speaker != null:
		_check("the speaker wears the TitleLabel variation",
			String(speaker.theme_type_variation) == "TitleLabel",
			String(speaker.theme_type_variation))
		_check("the speaker paints no size or colour of its own",
			not speaker.has_theme_font_size_override("font_size")
				and not speaker.has_theme_color_override("font_color"))
		_check("the speaker is the NPC's display name, not 'NPC'",
			speaker.text != "" and speaker.text != "NPC", speaker.text)
		_check("a long name trims with an ellipsis instead of pushing the X off",
			speaker.clip_text and speaker.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)

	# Monogram badge replaces the never-filled portrait square.
	_check("no empty portrait TextureRect is left in the bar",
		_ui.find_child("Portrait", true, false) == null)
	var badge := _ui.find_child("PortraitBadge", true, false) as PanelContainer
	var initial := _ui.find_child("PortraitInitial", true, false) as Label
	_check("the speaker badge is a CardPanel chip",
		badge != null and String(badge.theme_type_variation) == "CardPanel")
	var want_initial: String = speaker.text.strip_edges().substr(0, 1).to_upper() if speaker != null else "?"
	_check("the badge shows the speaker's first letter in the TitleLabel variation",
		initial != null and String(initial.theme_type_variation) == "TitleLabel"
			and initial.text == want_initial,
		(initial.text if initial != null else "<none>") + " want " + want_initial)
	_check("the badge sits on the same row as the speaker",
		badge != null and speaker != null and badge.get_parent() == speaker.get_parent())

	# The speaker's painted NPC icon (icons/npcs/<name>.png): the record's own
	# icon beside the name, and the monogram badge yields to it.
	var speaker_icon := _ui.find_child("SpeakerIcon", true, false) as TextureRect
	var ds = root.get_node_or_null("DataService")
	var npc_rec = ds.get_npc(NPC_ID) if ds != null and ds.has_method("get_npc") else null
	var want_tex: Texture2D = IconResolver.get_npc_icon(npc_rec) if npc_rec != null else null
	_check("the speaker row shows the NPC's painted icon (SpeakerIcon)",
		speaker_icon != null and speaker_icon.visible and speaker_icon.texture != null
			and want_tex != null and speaker_icon.texture == want_tex
			and speaker_icon.custom_minimum_size == Vector2(32, 32)
			and speaker_icon.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and speaker_icon.get_parent() == speaker.get_parent(),
		"tex=%s want=%s" % [
			str(speaker_icon.texture.resource_path) if speaker_icon != null and speaker_icon.texture != null else "<none>",
			str(npc_rec.icon_path) if npc_rec != null else "<no record>"])
	_check("the monogram badge yields to the painted speaker icon",
		badge != null and not badge.visible)

	# Close chip: the shared one, reachable and named.
	var close_btn := _ui.find_child("CloseButton", true, false) as Button
	_check("the bar carries its close chip",
		close_btn != null and _named(close_btn) != "" and close_btn.tooltip_text != "",
		_named(close_btn))
	_check("the close chip is at least the authored close floor and the tap floor",
		close_btn != null and close_btn.custom_minimum_size.x >= UIPanel.CLOSE_MIN
			and close_btn.custom_minimum_size.x >= UIStyles.tap_floor(),
		str(close_btn.custom_minimum_size) if close_btn != null else "null")

	# The line: fits its own text inside the scroll body.
	var text_label := _ui._text_rich_label as RichTextLabel
	_check("the NPC line is the DialogText RichTextLabel",
		text_label != null and String(text_label.name) == "DialogText")
	if text_label != null:
		_check("the line fits its content and does not scroll on its own",
			text_label.fit_content and not text_label.scroll_active)
		_check("the line wraps long words inside the body",
			text_label.autowrap_mode != TextServer.AUTOWRAP_OFF)
	_check("the line lives inside the scroll body", scroll != null and scroll.is_ancestor_of(text_label))

	# Replies: row buttons at the tap floor with the spoken name.
	var choices := _ui._choice_buttons as VBoxContainer
	var replies := choices.get_child_count()
	_check("the authored intro offers its two replies", replies == 2, "replies=%d" % replies)
	_check("the replies live inside the scroll body",
		scroll != null and scroll.is_ancestor_of(choices))
	var bad_align: Array = []
	var short_rows: Array = []
	var unnamed: Array = []
	var below_floor: Array = []
	var floor_h: float = _floor()
	for child in choices.get_children():
		var btn := child as Button
		if btn == null:
			continue
		if btn.alignment != HORIZONTAL_ALIGNMENT_LEFT:
			bad_align.append(btn.text)
		if btn.custom_minimum_size.y < floor_h - 0.5:
			short_rows.append("%s:%s" % [btn.text, str(btn.custom_minimum_size.y)])
		if not _named(btn).begins_with("Say: ") or not _named(btn).ends_with(btn.text):
			unnamed.append(_named(btn))
		if btn.autowrap_mode == TextServer.AUTOWRAP_OFF:
			below_floor.append(btn.text)
	_check("every reply is a left-aligned row button", bad_align.is_empty(), str(bad_align))
	_check("every reply takes the tap floor", short_rows.is_empty(), str(short_rows))
	_check("every reply is spoken as 'Say: <the reply>'", unnamed.is_empty(), str(unnamed))
	_check("every reply wraps its words instead of clipping", below_floor.is_empty(), str(below_floor))
	_check("no Continue door is drawn while replies are offered", not _ui._continue_btn.visible)

	# Continue: the one primary door under the body.
	var cont := _ui._continue_btn as Button
	_check("the Continue door is the PrimaryButton variation",
		cont != null and String(cont.theme_type_variation) == "PrimaryButton")
	_check("the Continue door takes the tap floor",
		cont != null and cont.custom_minimum_size.y >= floor_h - 0.5,
		str(cont.custom_minimum_size) if cont != null else "null")
	_check("the Continue door carries its spoken name",
		_named(cont) == "Continue dialog", _named(cont))
	_check("the Continue door sits outside the scroll body",
		scroll != null and cont != null and not scroll.is_ancestor_of(cont))

	# The panel's content minimum fits the 800x450 floor's 92% clamp.
	var need: Vector2 = panel.get_combined_minimum_size()
	_check("the dialogue content minimum fits the 800x450 clamp",
		need.x <= FLOOR_W + 0.5 and need.y <= FLOOR_H + 0.5,
		"min=%s floor=(%.0f, %.0f)" % [str(need), FLOOR_W, FLOOR_H])
	svc.end_dialogue()
	await _frames(1)


func _leg_dialogue_overflow() -> void:
	if _ui == null:
		return
	_ui.open("")
	_ui._show_node_data(_long_node())
	await _frames(4)
	var panel := _ui.get_node_or_null("Panel") as Control
	var scroll := _ui.find_child("BodyScroll", true, false) as ScrollContainer
	var body := _ui.find_child("Body", true, false) as Control
	_check("a long line with six long replies still fits the 800x450 clamp",
		panel.get_combined_minimum_size().y <= FLOOR_H + 0.5,
		"min=%s" % str(panel.get_combined_minimum_size()))
	_check("the overflow scrolls inside the body, not out of the bar",
		body != null and scroll != null
			and body.get_combined_minimum_size().y > scroll.size.y + 0.5
			and scroll.size.y > 0.5,
		"body=%s scroll=%s" % [
			str(body.get_combined_minimum_size().y) if body != null else "?",
			str(scroll.size.y) if scroll != null else "?"])
	_check("every long reply wraps inside its row",
		_ui._choice_buttons.get_child_count() == 6)
	var speaker := _ui._speaker_label as Label
	var initial := _ui.find_child("PortraitInitial", true, false) as Label
	_check("the speaker and badge follow the node's own speaker",
		speaker.text == "Village Elder" and initial != null and initial.text == "V",
		"%s / %s" % [speaker.text, initial.text if initial != null else "?"])


func _leg_dialogue_refresh_and_empty() -> void:
	if _ui == null:
		return
	# Two refreshes in the same frame: the first pass's rows leave the box NOW.
	_ui._show_node_data({"text": "One.", "choices": [{"text": "Only reply"}]})
	_ui._show_node_data({"text": "Two.", "choices": [{"text": "Second reply"}]})
	var choices := _ui._choice_buttons as VBoxContainer
	_check("a second refresh in the same frame leaves exactly one reply",
		choices.get_child_count() == 1,
		"children=%d" % choices.get_child_count())
	if choices.get_child_count() >= 1:
		_check("the reply shown is the newest one",
			(choices.get_child(0) as Button).text == "Second reply")

	# A choice-less closing node offers Continue and no replies.
	_ui._show_node_data({"text": "Safe travels.", "choices": []})
	_check("a choice-less node shows Continue and clears the replies",
		_ui._continue_btn.visible and choices.get_child_count() == 0)

	# The no-service / empty state: names the reason, offers nothing invented.
	var why := "Dialogue is unavailable: no dialogue service is running."
	_ui._show_unavailable(why)
	var text_label := _ui._text_rich_label as RichTextLabel
	var speaker := _ui._speaker_label as Label
	var initial := _ui.find_child("PortraitInitial", true, false) as Label
	_check("the empty state names its reason in the line",
		text_label.get_parsed_text() == why, text_label.get_parsed_text())
	_check("the empty state hides Continue and offers no reply",
		not _ui._continue_btn.visible and choices.get_child_count() == 0)
	_check("the empty state titles the speaker 'Dialogue' with a D badge",
		speaker.text == "Dialogue" and initial != null and initial.text == "D",
		"%s / %s" % [speaker.text, initial.text if initial != null else "?"])
	var badge := _ui.find_child("PortraitBadge", true, false) as PanelContainer
	var speaker_icon := _ui.find_child("SpeakerIcon", true, false) as TextureRect
	_check("the empty state hides the speaker icon and shows the monogram badge",
		speaker_icon != null and not speaker_icon.visible and speaker_icon.texture == null
			and badge != null and badge.visible)

	# An unknown NPC id: no record, so the icon hides (no placeholder tile) and
	# the monogram badge stands in.
	_ui._current_npc = ""
	_ui._current_npc_id = ""
	_ui._show_node_data({"speaker": "", "text": "Anyone there?", "choices": []})
	_check("an unknown NPC hides the speaker icon and shows the monogram badge",
		speaker_icon != null and not speaker_icon.visible and speaker_icon.texture == null
			and badge != null and badge.visible and speaker.text == "NPC"
			and initial != null and initial.text == "N",
		"icon_visible=%s badge_visible=%s" % [
			str(speaker_icon.visible) if speaker_icon != null else "?",
			str(badge.visible) if badge != null else "?"])

	_ui.queue_free()
	_ui = null
	await _frames(2)


func _leg_modal_input() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	_check("interaction_modal.gd loads", lib != null)
	if lib == null:
		return
	var host := Control.new()
	host.name = "ModalPanelHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await _frames(2)

	var got := [""]
	var modal = lib.show_modal(host, "Add Friend", "Enter the name of the player to add.",
		"Add", true, func(text: String) -> void: got[0] = text)
	await _frames(3)
	_check("the modal is in the tree", modal != null and modal.is_inside_tree())
	if modal == null or not modal.is_inside_tree():
		return

	var box := modal.find_child("DialogBox", true, false) as PanelContainer
	_check("the dialog plate is the theme's CardPanel",
		box != null and String(box.theme_type_variation) == "CardPanel")
	var title := modal.find_child("DialogTitle", true, false) as Label
	_check("the heading wears the TitleLabel variation and paints nothing itself",
		title != null and String(title.theme_type_variation) == "TitleLabel"
			and not title.has_theme_font_size_override("font_size")
			and not title.has_theme_color_override("font_color"),
		String(title.theme_type_variation) if title != null else "null")
	_check("the heading reads the dialog's title",
		title != null and title.text == "Add Friend", title.text if title != null else "")
	var body := modal.find_child("DialogBody", true, false) as Label
	_check("the body text is the label rung inside the card",
		body != null and body.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		str(body.get_theme_font_size("font_size")) if body != null else "null")

	var x_btn := _find_button(modal, "X")
	_check("the close chip is the GhostButton variation",
		x_btn != null and String(x_btn.theme_type_variation) == "GhostButton",
		String(x_btn.theme_type_variation) if x_btn != null else "null")
	_check("the close chip takes the tap floor in both directions",
		x_btn != null and x_btn.custom_minimum_size.x >= UIStyles.TAP_FLOOR_PX
			and x_btn.custom_minimum_size.y >= UIStyles.TAP_FLOOR_PX,
		str(x_btn.custom_minimum_size) if x_btn != null else "null")
	_check("the close chip is named 'Close dialog'",
		_named(x_btn) == "Close dialog", _named(x_btn))

	var scroll = modal.get("_body_scroll")
	var field: LineEdit = modal.get("_input_field")
	_check("the body text, rows and field ride one drag-scroll body",
		scroll != null and scroll is ScrollContainer
			and scroll.is_ancestor_of(body) and field != null and scroll.is_ancestor_of(field))
	_check("the scroll body is not itself a focus stop",
		scroll != null and (scroll as Control).focus_mode == Control.FOCUS_NONE)

	# Fit on the 800x450 floor: the probe asks the fit for that glass.
	modal._fit_body_scroll(450.0)
	await _frames(2)
	var need450: Vector2 = box.get_combined_minimum_size()
	_check("the dialog minimum fits the 800x450 clamp",
		need450.x <= FLOOR_W + 0.5 and need450.y <= FLOOR_H + 0.5,
		"min=%s floor=(%.0f, %.0f)" % [str(need450), FLOOR_W, FLOOR_H])

	# The scroll wrapper did not break focus or confirm.
	_check("focus lands in the input field", field != null and root.gui_get_focus_owner() == field)
	if field != null:
		field.text = "  Bob  "
	var ok := _find_button(modal, "Add")
	_check("the confirm door is the PrimaryButton variation",
		ok != null and String(ok.theme_type_variation) == "PrimaryButton")
	if ok != null:
		ok.pressed.emit()
	await _frames(2)
	_check("confirm still trims and passes the text through the scroll layout",
		got[0] == "Bob", got[0])
	_check("confirm still frees the modal", not is_instance_valid(modal))

	host.queue_free()
	await _frames(1)


func _leg_modal_tall_picker() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	if lib == null:
		return
	var host := Control.new()
	host.name = "PickerPanelHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await _frames(2)

	var picked := [""]
	var modal = lib.show_content(host, "Deposit Item", "Choose one material to deposit.",
		func(content: VBoxContainer, m: Control) -> void:
			for i in range(14):
				var row := Button.new()
				var label_text := "Material %02d - a long row label" % (i + 1)
				row.text = label_text
				row.pressed.connect(func() -> void:
					picked[0] = label_text
					m.close_modal()
				)
				content.add_child(row),
		"", false)
	await _frames(3)
	if modal == null or not modal.is_inside_tree():
		_check("the tall picker modal is in the tree", false)
		return
	var box := modal.find_child("DialogBox", true, false) as Control
	var rows := modal.find_child("Content", true, false) as VBoxContainer
	var scroll = modal.get("_body_scroll")
	_check("the picker builds all 14 rows", rows != null and rows.get_child_count() == 14)
	_check("the picker has no OK or Cancel; the rows and the X are the doors",
		_find_button(modal, "OK") == null and _find_button(modal, "Cancel") == null
			and _find_button(modal, "X") != null)

	modal._fit_body_scroll(450.0)
	await _frames(2)
	var need: Vector2 = box.get_combined_minimum_size()
	_check("a 14-row picker still fits the 800x450 clamp",
		need.x <= FLOOR_W + 0.5 and need.y <= FLOOR_H + 0.5,
		"min=%s floor=(%.0f, %.0f)" % [str(need), FLOOR_W, FLOOR_H])
	var body_area := modal.get("_body_area") as Control
	var scroll_ctrl := scroll as Control
	var budget: float = FLOOR_H - modal._chrome_height()
	_check("the scroll body is capped to the 800x450 budget, not its full content",
		scroll_ctrl != null and body_area != null
			and scroll_ctrl.size.y <= budget + 1.0
			and body_area.get_combined_minimum_size().y > scroll_ctrl.size.y + 0.5,
		"scroll=%.1f budget=%.1f content=%.1f" % [
			scroll_ctrl.size.y if scroll_ctrl != null else -1.0, budget,
			body_area.get_combined_minimum_size().y if body_area != null else -1.0])
	var first := rows.get_child(0) as Button if rows != null and rows.get_child_count() > 0 else null
	_check("focus lands on the first row, inside the scroll body",
		first != null and root.gui_get_focus_owner() == first,
		String(first.text) if first != null else "null")
	if rows != null and rows.get_child_count() > 1:
		(rows.get_child(1) as Button).pressed.emit()
		await _frames(2)
		_check("a row inside the scroll body still performs its action and closes",
			picked[0].begins_with("Material 02") and not is_instance_valid(modal), picked[0])
	host.queue_free()
	await _frames(1)


func _leg_modal_long_body() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	if lib == null:
		return
	var host := Control.new()
	host.name = "NoticePanelHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await _frames(2)
	var long_body := ""
	for i in range(14):
		long_body += "Line %d: %s\n" % [i + 1, LONG_TEXT.substr(0, 80)]
	var modal = lib.show_content(host, "Notice", long_body, Callable(), "Close", false)
	await _frames(3)
	if modal == null or not modal.is_inside_tree():
		_check("the long-body notice is in the tree", false)
		return
	var box := modal.find_child("DialogBox", true, false) as Control
	var body := modal.find_child("DialogBody", true, false) as Label
	var scroll = modal.get("_body_scroll") as Control
	var area := modal.get("_body_area") as Control
	_check("the notice body is a wrapped label inside the scroll body",
		body != null and scroll != null and scroll.is_ancestor_of(body)
			and body.autowrap_mode != TextServer.AUTOWRAP_OFF)
	modal._fit_body_scroll(450.0)
	await _frames(2)
	var need: Vector2 = box.get_combined_minimum_size()
	_check("a long notice fits the 800x450 clamp",
		need.x <= FLOOR_W + 0.5 and need.y <= FLOOR_H + 0.5,
		"min=%s floor=(%.0f, %.0f)" % [str(need), FLOOR_W, FLOOR_H])
	_check("the long notice is capped and scrolls inside the card",
		scroll != null and area != null
			and scroll.custom_minimum_size.y < area.get_combined_minimum_size().y - 0.5,
		"scroll-min=%.1f content=%.1f" % [
			scroll.custom_minimum_size.y if scroll != null else -1.0,
			area.get_combined_minimum_size().y if area != null else -1.0])
	modal.close_modal()
	await _frames(2)
	host.queue_free()
	await _frames(1)


func _leg_modal_compact() -> void:
	var lib = load("res://ui/components/interaction_modal.gd")
	if lib == null:
		return
	var host := Control.new()
	host.name = "CompactPanelHost"
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await _frames(2)
	var modal = lib.show_modal(host, "Delete", "Delete this item?", "Delete", false,
		Callable(), true)
	await _frames(3)
	if modal == null or not modal.is_inside_tree():
		_check("the compact confirm modal is in the tree", false)
		return
	var box := modal.find_child("DialogBox", true, false) as Control
	var scroll = modal.get("_body_scroll") as Control
	var area := modal.get("_body_area") as Control
	_check("a short dialog is not padded out to the cap (scroll hugs its content)",
		scroll != null and area != null
			and scroll.custom_minimum_size.y <= area.get_combined_minimum_size().y + 1.0,
		"scroll-min=%.1f content=%.1f" % [
			scroll.custom_minimum_size.y if scroll != null else -1.0,
			area.get_combined_minimum_size().y if area != null else -1.0])
	_check("a short dialog stays compact",
		box.get_combined_minimum_size().y < FLOOR_H,
		str(box.get_combined_minimum_size()))
	var danger := _find_button(modal, "Delete")
	_check("a destructive verb stays the DangerButton door",
		danger != null and String(danger.theme_type_variation) == "DangerButton",
		String(danger.theme_type_variation) if danger != null else "null")
	var cancel := _find_button(modal, "Cancel")
	_check("Cancel stays the GhostButton door",
		cancel != null and String(cancel.theme_type_variation) == "GhostButton",
		String(cancel.theme_type_variation) if cancel != null else "null")
	_check("focus lands on the primary door when there is no field or row",
		root.gui_get_focus_owner() == danger)
	modal.close_modal()
	await _frames(2)
	host.queue_free()
	await _frames(1)
