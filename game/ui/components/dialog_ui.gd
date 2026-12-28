## DialogUI - NPC dialog system
## Quest offers, conversation, choices
## Extends UIPanel with bottom-anchored positioning
extends "res://ui/components/ui_panel.gd"
class_name DialogUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")

# NOTE: DialogService is an autoload; reference it directly.

## Dialog state
var _current_npc: String = ""
var _current_npc_id: String = ""
var _dialogue_id: String = ""
var _current_dialogue_id: String = ""
var _current_node: int = 0
var _choices: Array = []
var _npc_position: Vector3 = Vector3.ZERO  # For distance-based close

## Escape BBCode brackets in user-supplied content.
static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")

## Components
var _speaker_label: Label
var _text_rich_label: RichTextLabel
var _choice_buttons: VBoxContainer
var _continue_btn: Button
var _body_scroll: ScrollContainer
var _portrait_initial: Label
## The speaker's painted NPC icon (icons/npcs/<name>.png, through
## IconResolver.get_npc_icon), beside the speaker name. Hidden while there is
## no NPC record or no id; the monogram badge stands in for it.
var _speaker_icon: TextureRect
var _portrait_badge: PanelContainer

## A HUD holds TWO DialogUI nodes: the one `hud_layer.tscn` places and the one
## `MenuManager` builds in its own `_ready`. Both bound the same service
## signals, so ONE Talk opened two panels at the same rect, with two close
## paths and two accessibility trees (round 74, measured). `_armed` is false on
## the copy that stands down; it never listens and never paints.
var _armed: bool = true

func _ready() -> void:
	super._ready()
	# The panel's own name. The speaker label is CONTENT; a screen
	# reader that lands on the dialog should hear what it is, not the
	# node name.
	set_panel_title("Dialog")
	_bind_signals()
	panel_closed.connect(_on_panel_closed)
	set_process(false)
	# Deferred: both copies must be in the tree before they can be counted.
	call_deferred("_settle_copies")

## Keep ONE dialog copy. The copy MenuManager resolves for "dialog" wins
## (it is the one the menu stack, the back gesture and `show_dialog` reach);
## with no MenuManager, the first copy in tree order wins. The loser hides and
## unbinds, so a single Talk paints a single panel.
func _settle_copies() -> void:
	if not is_inside_tree():
		return
	var mine := str(get_script().resource_path)
	var copies: Array = []
	for node in get_tree().root.find_children("*", "", true, false):
		var scr = node.get_script()
		if scr != null and str(scr.resource_path) == mine:
			copies.append(node)
	if copies.size() <= 1:
		return
	var winner: Node = _menu_owned_copy()
	if winner == null:
		winner = copies[0]
	if winner != self:
		_stand_down()

## The copy MenuManager owns, or null when there is no menu manager.
func _menu_owned_copy() -> Node:
	var mm := _menu_manager()
	if mm == null or not mm.has_method("get_panel_node"):
		return null
	var panel = mm.get_panel_node("dialog")
	if panel != null and is_instance_valid(panel):
		return panel
	return null

## MenuManager is NOT preloaded here: menu_manager.gd preloads this file, so a
## preload would be the cyclic pair 4.7.2 rejects. Resolve its static instance.
func _menu_manager() -> Node:
	var scr = load("res://ui/components/menu_manager.gd")
	if scr == null or not ("instance" in scr):
		return null
	var mm = scr.instance
	if mm != null and is_instance_valid(mm):
		return mm
	return null

func _stand_down() -> void:
	_armed = false
	visible = false
	_is_open = false
	set_process(false)
	_unbind_signals()

## The speaker's words for a node that authored none. The id in `_current_npc`
## is the body the player walked up to; its own record carries the name.
func _npc_display_name(npc_id: String) -> String:
	if npc_id == "":
		return "NPC"
	var tree := Engine.get_main_loop() as SceneTree
	var ds = tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null
	if ds != null and ds.has_method("get_npc"):
		var npc = ds.get_npc(npc_id)
		if npc != null and str(npc.display_name) != "":
			return str(npc.display_name)
	return npc_id.replace("_", " ").capitalize()

## An unknown dialogue is REFUSED by name, never replaced with a made-up tree.
func _refuse_dialogue(why: String) -> void:
	push_warning("DialogUI: %s" % why)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var gl := tree.root.get_node_or_null(NodePath("GameLog"))
		if gl != null and gl.has_method("warn"):
			gl.warn("DialogUI: %s" % why)
	announce_for_screen_reader(why)

## Script-class reference (script-mode-safe; the bare autoload
## identifier fails compile when autoloads are absent).
const DialogServiceClass = preload("res://core/services/dialog_service.gd")

func _bind_signals() -> void:
	if DialogServiceClass:
		var svc = DialogServiceClass.singleton()
		if svc:
			if not svc.node_changed.is_connected(_on_node_changed):
				svc.node_changed.connect(_on_node_changed)
			if not svc.dialogue_started.is_connected(_on_dialogue_started):
				svc.dialogue_started.connect(_on_dialogue_started)
			if not svc.dialogue_ended.is_connected(_on_dialogue_ended):
				svc.dialogue_ended.connect(_on_dialogue_ended)

func _unbind_signals() -> void:
	if DialogServiceClass:
		var svc = DialogServiceClass.singleton()
		if svc:
			if svc.node_changed.is_connected(_on_node_changed):
				svc.node_changed.disconnect(_on_node_changed)
			if svc.dialogue_started.is_connected(_on_dialogue_started):
				svc.dialogue_started.disconnect(_on_dialogue_started)
			if svc.dialogue_ended.is_connected(_on_dialogue_ended):
				svc.dialogue_ended.disconnect(_on_dialogue_ended)

func _on_panel_closed() -> void:
	_current_npc = ""
	_dialogue_id = ""
	_npc_position = Vector3.ZERO
	set_process(false)

## The ONE back gesture (ESC / Android back / web back) closes the dialog.
## The panel is a live INTERACTION, not a menu panel: unregistered, Escape
## walked past it to the exit question while the conversation stayed up
## (round 74, measured: exit_modal=true, dialog visible=true).
func _on_open() -> void:
	set_process(_npc_position != Vector3.ZERO)
	var mm := _menu_manager()
	if mm != null and mm.has_method("push_interaction"):
		mm.push_interaction(self)

func _on_close() -> void:
	set_process(false)
	if not _armed:
		return
	var mm := _menu_manager()
	if mm != null and mm.has_method("pop_interaction"):
		mm.pop_interaction(self)
	# Closing the panel ENDS the conversation. Without this `dialogue_ended`
	# never fired, so a TALK objective never got its credit and the service
	# stayed mid-conversation after Escape or the X.
	var svc = DialogServiceClass.singleton()
	if svc and not svc.get_current_node().is_empty():
		svc.end_dialogue()

## The interaction stack's close door (MenuManager calls this, then pops).
func close_modal() -> void:
	close()

func _process(_delta: float) -> void:
	# Canonical distance check for dialog auto-close. The walk-away watchdog
	# runs only while a conversation with a live NPC position is open.
	if not _is_open or _npc_position == Vector3.ZERO:
		set_process(false)
		return
	var player := _get_local_player()
	if player != null:
		check_interact_distance(player.global_position, _npc_position)

func _get_npc_position(npc_id: String) -> Vector3:
	# Look up NPC position via EntityService at runtime.
	var entity_svc = get_node_or_null("/root/EntityService")
	if entity_svc:
		var npc = entity_svc.get_entity(npc_id)
		if npc and is_instance_valid(npc):
			return npc.global_position
	return Vector3.ZERO

## The dialogue sits above the bottom HUD band (action bar, self frame, chat
## dock, Back chip). It used to end at -20, so at 500 px it covered the chat
## dock and clipped the lower reply rows; 290 px holds the badge, text and
## all three authored replies without clipping.
const DIALOG_SIDE_MARGIN: float = 50.0
const DIALOG_HEIGHT: float = 320.0
const DIALOG_BOTTOM_GAP: float = 160.0
## The floor a reply row and the Continue door take: the same tap law every
## other panel uses.
const ACTION_FLOOR: float = UIStyles.TAP_FLOOR_PX

func _setup_panel() -> void:
	# Bottom-anchored positioning (unlike center UIPanel default)
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = DIALOG_SIDE_MARGIN
	offset_top = -(DIALOG_BOTTOM_GAP + DIALOG_HEIGHT)
	offset_right = -DIALOG_SIDE_MARGIN
	offset_bottom = -DIALOG_BOTTOM_GAP

	# Background panel
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.name = "Panel"
	add_child(panel)

	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.accent_gold, 2, "lg", "md"))

	# NOT named "Main": the base class mounts its standard title row and X on
	# any child box called Main, and this dialogue owns its own header.
	var layout := VBoxContainer.new()
	layout.name = "Layout"
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.add_theme_constant_override("separation", UIStyles.space("sm"))
	panel.add_child(layout)

	# Speaker row. No NPC portrait art is authored, so the old empty 60x60
	# TextureRect was a blank square at the left of every line; a monogram
	# badge (the speaker's first letter on a card) takes its place.
	var speaker_row := HBoxContainer.new()
	speaker_row.name = "SpeakerRow"
	speaker_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	layout.add_child(speaker_row)

	# The monogram badge beside the speaker's name: two xl steps plus one xs
	# (48 + 4 = 52 canvas units), the same square at every glass.
	var badge_side: float = float(UIStyles.space("xl") * 2 + UIStyles.space("xs"))
	var badge := PanelContainer.new()
	badge.name = "PortraitBadge"
	badge.theme_type_variation = "CardPanel"
	badge.custom_minimum_size = Vector2(badge_side, badge_side)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speaker_row.add_child(badge)
	_portrait_badge = badge

	# The speaker's painted NPC icon, leading the speaker row beside the name.
	# 32 px, the row-icon rung; the monogram badge yields to it when it shows.
	_speaker_icon = TextureRect.new()
	_speaker_icon.name = "SpeakerIcon"
	_speaker_icon.custom_minimum_size = Vector2(32, 32)
	_speaker_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_speaker_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_speaker_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speaker_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker_icon.visible = false
	speaker_row.add_child(_speaker_icon)
	speaker_row.move_child(_speaker_icon, 0)

	_portrait_initial = Label.new()
	_portrait_initial.name = "PortraitInitial"
	_portrait_initial.text = "?"
	_portrait_initial.theme_type_variation = "TitleLabel"
	_portrait_initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_initial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(_portrait_initial)

	_speaker_label = Label.new()
	_speaker_label.name = "Speaker"
	# The theme's heading variation owns the size and the gold ink: the label
	# used to paint its own size and colour.
	UIStyles.apply_panel_title(_speaker_label)
	_speaker_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# A long speaker name takes the free width and trims with an ellipsis so it
	# can never push the close button off the row.
	_speaker_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speaker_label.clip_text = true
	_speaker_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	speaker_row.add_child(_speaker_label)

	# The way out with the mouse: every other panel carries the themed X, and
	# this one closes on Escape or a reply only. It sits on the speaker row so
	# the conversation keeps its whole 320 px height.
	var close_btn := create_close_button()
	close_btn.name = "CloseButton"
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speaker_row.add_child(close_btn)

	# The line and the replies ride ONE drag-scroll body: long NPC text or
	# more replies than fit scroll here instead of pushing the footer (or the
	# panel) past the viewport clamp.
	_body_scroll = DragScroll.new()
	_body_scroll.name = "BodyScroll"
	_body_scroll.custom_minimum_size.y = float(UIStyles.space("xl") * 4)
	_body_scroll.focus_mode = Control.FOCUS_NONE
	layout.add_child(_body_scroll)

	var body := VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", UIStyles.space("xs"))
	_body_scroll.set_content(body)

	# Dialog text: fit to its own words, so the scroll body (not the label)
	# is what moves when a line is long. The label used to clip its overflow
	# with no visible way to reach the rest of the sentence.
	_text_rich_label = RichTextLabel.new()
	_text_rich_label.name = "DialogText"
	_text_rich_label.bbcode_enabled = true
	_text_rich_label.fit_content = true
	_text_rich_label.scroll_active = false
	_text_rich_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_rich_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_rich_label.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	body.add_child(_text_rich_label)

	# Choices container
	_choice_buttons = VBoxContainer.new()
	_choice_buttons.name = "Choices"
	_choice_buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_choice_buttons.add_theme_constant_override("separation", UIStyles.space("xs"))
	body.add_child(_choice_buttons)

	# Continue button: the one primary door of the bar, under the scroll body
	# so it stays in reach while a long line scrolls.
	_continue_btn = Button.new()
	_continue_btn.name = "Continue"
	_continue_btn.text = "Continue..."
	_continue_btn.theme_type_variation = "PrimaryButton"
	_continue_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_continue_btn.custom_minimum_size = Vector2(0.0, maxf(ACTION_FLOOR, UIStyles.tap_floor()))
	_continue_btn.pressed.connect(_on_continue_pressed)
	# A11y: reader hears the verb and its consequence, not just text.
	UIStyles.apply_accessibility(_continue_btn, "Continue dialog", "Advances the conversation to the next line")
	layout.add_child(_continue_btn)

func show_dialog(npc_id: String, dialogue_id: String) -> void:
	_current_npc = npc_id
	_dialogue_id = dialogue_id
	# Store NPC position for distance check
	_npc_position = _get_npc_position(npc_id)
	set_max_interact_distance(5.0)  # Default dialog range
	var svc = DialogServiceClass.singleton()
	if svc:
		# The service's `dialogue_started` opens the panel; an id it cannot load
		# is refused BY NAME. The old fallback opened a fabricated
		# "Hello, traveler!" conversation for a dialogue that does not exist.
		if svc.start_dialogue(npc_id, dialogue_id):
			return
		_refuse_dialogue("No such dialogue: %s" % dialogue_id)
		return
	# Service-less boot (a probe or a --script run): say so. This path used to
	# open a FABRICATED conversation -- "Hello, traveler!" and two invented
	# replies -- so a player, and a screen reader, read words no NPC ever said.
	# A pane that has no content must name the failure, not invent content.
	open("")
	_show_unavailable("Dialogue is unavailable: no dialogue service is running.")


## The honest no-service panel: name WHY there is no conversation, paint no
## invented line, and offer no invented reply. `_refuse_dialogue` speaks the
## same sentence to the screen reader and the log, so one string serves both.
func _show_unavailable(why: String) -> void:
	_current_node = 0
	_speaker_label.text = "Dialogue"
	_set_badge("Dialogue")
	_set_speaker_icon("")
	_text_rich_label.clear()
	_text_rich_label.append_text(why)
	_clear_choices()
	_choices.clear()
	_continue_btn.visible = false
	_refuse_dialogue(why)

## Leave the box NOW, then free: queue_free alone keeps an old row in the
## tree for the rest of the frame, so a second refresh in the same frame
## (or a screen reader) saw every reply twice.
func _clear_choices() -> void:
	for child in _choice_buttons.get_children():
		_choice_buttons.remove_child(child)
		child.queue_free()

## The speaker's painted icon for an NPC record, through IconResolver. An
## unknown id or a missing record hides the icon and shows the monogram badge
## instead (the default placeholder tile is never painted for an unknown NPC).
func _set_speaker_icon(npc_id: String) -> void:
	if _speaker_icon == null:
		return
	var tex: Texture2D = null
	if npc_id != "":
		var tree := Engine.get_main_loop() as SceneTree
		var ds = tree.root.get_node_or_null(NodePath("DataService")) if tree and tree.root else null
		if ds != null and ds.has_method("get_npc"):
			var npc = ds.get_npc(npc_id)
			if npc != null:
				tex = IconResolver.get_npc_icon(npc)
	_speaker_icon.texture = tex
	_speaker_icon.visible = tex != null
	if _portrait_badge != null and is_instance_valid(_portrait_badge):
		_portrait_badge.visible = tex == null

## The badge shows the speaker's first letter. An empty name is still a name
## slot: it shows ? rather than nothing.
func _set_badge(speaker: String) -> void:
	if _portrait_initial == null:
		return
	var trimmed := speaker.strip_edges()
	_portrait_initial.text = trimmed.substr(0, 1).to_upper() if trimmed != "" else "?"

func _on_dialogue_started(npc_id: String, dialogue_id: String) -> void:
	_current_npc_id = npc_id
	_current_dialogue_id = dialogue_id
	open("")

func _on_dialogue_ended(npc_id: String, dialogue_id: String) -> void:
	_current_npc_id = ""
	_current_dialogue_id = ""
	# `close()` already ran when the PLAYER closed the panel, and _on_close ends
	# the conversation -- calling close() again here would be a second close.
	if _is_open:
		close()
	else:
		visible = false

func _on_node_changed(node_index: int, node_data: Dictionary) -> void:
	_show_node_data(node_data)

func _show_node_data(node: Dictionary) -> void:
	# A node that authored no speaker belongs to the body the player talked to;
	# the old law painted "NPC" over a conversation with a named villager.
	var speaker: String = str(node.get("speaker", ""))
	if speaker == "":
		speaker = _npc_display_name(_current_npc_id if _current_npc_id != "" else _current_npc)
	_speaker_label.text = speaker
	_set_badge(speaker)
	_set_speaker_icon(_current_npc_id if _current_npc_id != "" else _current_npc)
	_text_rich_label.clear()
	var text: String = node.get("text", "")
	_text_rich_label.append_text("[color=%s]%s[/color]" % [UIStyles.COLORS.text_primary.to_html(), _esc(text)])

	_clear_choices()
	_choices.clear()
	if _body_scroll != null:
		_body_scroll.scroll_vertical = 0

	var choices: Array = node.get("choices", [])
	if not choices.is_empty():
		var reply_floor: float = maxf(ACTION_FLOOR, UIStyles.tap_floor())
		for i in range(choices.size()):
			var choice: Dictionary = choices[i]
			var btn := Button.new()
			btn.text = str(choice.get("text", ""))
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			# A reply is a row you read and pick, not a centred caption: left
			# aligned on the theme's button plate, at the tap floor.
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.custom_minimum_size.y = reply_floor
			# A screen reader hears the REPLY, not "Button 2".
			UIStyles.apply_accessibility(btn, "Say: %s" % btn.text, "Replies to the NPC with this choice")
			btn.pressed.connect(_on_choice_selected.bind(i))
			_choice_buttons.add_child(btn)
			_continue_btn.visible = false
	else:
		_continue_btn.visible = true

func _on_choice_selected(choice_index: int) -> void:
	var svc = DialogServiceClass.singleton()
	if svc:
		svc.select_choice(choice_index)
		return
	# No service, no choice: the panel offers none, so a press can only close it.
	close()

func _on_continue_pressed() -> void:
	# Advance the REAL dialogue service (the same call the receipt/tree walk
	# uses). The old body called the demo fallback _show_node(), so pressing
	# Continue on a choice-less node (every authored dialogue ends on one)
	# painted the placeholder "Hello, traveler!" and never advanced or closed
	# the conversation -- the demo path is only for a service-less boot.
	var svc = DialogServiceClass.singleton()
	if svc and svc.get_current_node() != {}:
		svc.advance()
		return
	# No conversation to advance: the panel is a sentence, so the button closes.
	close()
