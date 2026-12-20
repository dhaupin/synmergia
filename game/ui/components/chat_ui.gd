## ChatUI - In-game chat panel with channels
## Uses UIStyles for consistent theming
extends Control
class_name ChatUI

## Script-class reference (ChatService is an autoload in-game; loading
## the script directly gives us its enum/constants without the global --
## script-mode-safe; mirrors the ReportKind idiom in chat_service).
const ChatSvcScript = preload("res://core/services/chat_service.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")
const PointerLaw = preload("res://core/input/pointer_law.gd")

func _chat_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("ChatService")) if tree and tree.root else null

func _pmgr() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _entity_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EntityService")) if tree and tree.root else null

func _perm_mgr() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func _notify_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null

func _admin_cmds() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AdminCommands")) if tree and tree.root else null

func _security_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("SecurityService")) if tree and tree.root else null


## Escape BBCode brackets in user-supplied content. One law, not two: this
## delegates to the chat service's escaper instead of carrying its own copy
## (test_xss_bbcode asserts both sides apply the SAME transformation).
static func _esc(text: String) -> String:
	return ChatSvcScript._escape_bbcode(text)

## Chat history display
var _chat_history: RichTextLabel
var _chat_input: LineEdit
var _channel_selector: OptionButton
## The send chip. The keyboard's Enter used to be the ONLY way to send a line,
## and a touch player has no Enter: the dock opened, the line was typed, and
## nothing could send it. The chip calls the SAME door Enter does
## (`_on_message_submitted`), so the words, the channel and the fold cannot
## drift apart.
var _send_chip: Button

## State
var _current_channel: int = ChatSvcScript.Channel.SAY
var _is_visible: bool = true
var _max_messages: int = 100
var _message_count: int = 0

## Channel tabs
var _tabs: HBoxContainer
var _tab_buttons: Dictionary = {}

## Constants
const CHAT_WIDTH: int = 400
const CHAT_HEIGHT: int = 250
const INPUT_HEIGHT: int = 30
const TABS_HEIGHT: int = 28
const HEADER_HEIGHT: int = 32
const VBOX_GAP: int = 4

## Local player info
var _player_info_label: Label

## Dock state. The panel sits in the bottom-left corner and collapses to a
## one-line bar that previews the latest message, so a persistent 400x290
## block never covers the HUD or the panels that load beside it. Collapsed is
## the default: chat is a tool you open, not a wall you play behind.
enum Dock { COLLAPSED, EXPANDED }
const DOCK_HEIGHT: int = 28
## The dock's own bottom margin, and the band it claims above the screen's
## bottom edge (`bottom_inset`). The self frame sits ABOVE this band and must
## read the number from here: a private copy (36 = 8 + 28) is a second source,
## and the bar's paint used to start 4 px above the dock's own rect, so the
## chat bar covered the frame's bottom border (round 65 frame,
## `hud_in_world_60s.png`).
const DOCK_MARGIN: int = 8


## The band the dock claims at the bottom-left, margin + bar. The frame above
## it reads this, so the two can never disagree about where the dock starts.
static func bottom_inset() -> int:
	return DOCK_MARGIN + DOCK_HEIGHT
const PREVIEW_CHARS: int = 44
## Room kept for the bar's own padding and the trim marker, in pixels.
const MARKER_ROOM_PX: float = 14.0

var _dock_state: int = Dock.COLLAPSED
var _dock_bar: Button
var _panel_root: VBoxContainer
## The expanded body's own backing, so the HUD self frame behind the dock does
## not show through the tabs and input row. Its alpha follows chat_opacity.
var _body_backdrop: Panel = null
## True while this panel is on MenuManager's interaction stack, so the back
## gesture (ESC / Android back / web back) folds the chat instead of pausing.
var _dock_interaction: bool = false
var _latest_preview: String = ""
var _unread: int = 0

## --- Chat display settings (the Gameplay/Social tab's dead writes) ---------
##
## Six concepts the settings panel authored and nothing read, now read HERE,
## at boot and on setting_changed:
##   chat_font_size   -> the transcript's font size
##   chat_opacity     -> the transcript BACKDROP's alpha (the text stays opaque)
##   chat_timestamps  -> a "[HH:MM] " prefix on every rendered line
##   chat_sounds      -> a UI click per received line, through AudioService
##   profanity_filter -> a DISPLAY mask; the stored message is never rewritten
##   channel_toggles  -> a channel switched off does not render
##
## The defaults mirror the authored record, so a probe with no PlayerConfig
## still builds the same dock a player sees.
const DEFAULT_CHAT_FONT_SIZE: int = 14
const DEFAULT_CHAT_OPACITY: float = 0.9
const DEFAULT_CHAT_TIMESTAMPS: int = 2
const CHAT_NOTIFY_SOUND: String = "ui_click"
const FONT_SIZE_MIN: int = 8
const FONT_SIZE_MAX: int = 40

var _chat_font_size: int = DEFAULT_CHAT_FONT_SIZE
var _chat_opacity: float = DEFAULT_CHAT_OPACITY
var _chat_timestamps: int = DEFAULT_CHAT_TIMESTAMPS
var _chat_sounds: bool = true
var _profanity_filter: bool = true
var _channel_toggles: Dictionary = {}

func _ready() -> void:
	_setup_ui()
	_apply_chat_settings()
	_setup_accessibility()
	_connect_signals()
	_connect_settings()

## --- the settings readers ------------------------------------------------

func _connect_settings() -> void:
	var pc := _player_config()
	if pc == null or not pc.has_signal("setting_changed"):
		return
	if not pc.setting_changed.is_connected(_on_account_setting_changed):
		pc.setting_changed.connect(_on_account_setting_changed)

## Read every key once (boot, and on any change that restyles the transcript).
func _apply_chat_settings() -> void:
	var pc := _player_config()
	if pc != null:
		_chat_font_size = int(pc.get_account_setting("chat_font_size", DEFAULT_CHAT_FONT_SIZE))
		_chat_opacity = float(pc.get_account_setting("chat_opacity", DEFAULT_CHAT_OPACITY))
		_chat_timestamps = int(pc.get_account_setting("chat_timestamps", DEFAULT_CHAT_TIMESTAMPS))
		_chat_sounds = bool(pc.get_account_setting("chat_sounds", true))
		_profanity_filter = bool(pc.get_account_setting("profanity_filter", true))
		var toggles: Variant = pc.get_account_setting("channel_toggles", {})
		_channel_toggles = toggles if toggles is Dictionary else {}
	_apply_transcript_style()

## One live path for all six. A restyle key re-reads the block (the UI text
## scale multiplies the chat font size, so the two must be re-read together).
func _on_account_setting_changed(_category, key: String, value: Variant) -> void:
	match key:
		"chat_font_size", "chat_opacity", "ui_text_scale", "high_contrast", "reset":
			_apply_chat_settings()
		"chat_timestamps":
			_chat_timestamps = int(value)
		"chat_sounds":
			_chat_sounds = bool(value)
		"profanity_filter":
			_profanity_filter = bool(value)
		"channel_toggles":
			_channel_toggles = value if value is Dictionary else {}

## The transcript's two look settings. Font size is the account value times
## the ONE UI text scale (UIStyles.get_text_scale), never the theme's current
## size -- reading the current size and multiplying it compounds on every
## broadcast. Opacity is the BACKDROP's alpha, so a soft transcript still
## reads: a per-line modulate would fade the text the player came to read.
func _apply_transcript_style() -> void:
	if _chat_history == null:
		return
	var size: int = clampi(_chat_font_size, FONT_SIZE_MIN, FONT_SIZE_MAX)
	size = maxi(FONT_SIZE_MIN, int(round(float(size) * UIStyles.get_text_scale())))
	_chat_history.add_theme_font_size_override("default_font_size", size)
	var bg: Color = UIStyles.COLORS.background_dark
	bg.a = clampf(_chat_opacity, 0.0, 1.0)
	# Inner padding (pad_step "sm", zero border) keeps glyphs off the rounded
	# edge and clear of the text scrollbar; without it a wrapped line touched
	# the right edge.
	_chat_history.add_theme_stylebox_override("normal", UIStyles.create_panel_style(bg, bg, 0, "sm", "sm"))
	if _body_backdrop != null:
		_body_backdrop.add_theme_stylebox_override("panel", UIStyles.create_solid_style(bg))

## 0 = off, 1 = 12-hour, 2 = 24-hour. Returned as the line's plain prefix (it
## sits OUTSIDE the channel's BBCode colour span, so it cannot break a tag).
func _timestamp_prefix() -> String:
	if _chat_timestamps <= 0:
		return ""
	var now := Time.get_time_dict_from_system()
	var hour: int = int(now.hour)
	var minute: int = int(now.minute)
	if _chat_timestamps == 1:
		var suffix: String = "AM" if hour < 12 else "PM"
		var hour12: int = hour % 12
		if hour12 == 0:
			hour12 = 12
		return "[%d:%02d %s] " % [hour12, minute, suffix]
	return "[%02d:%02d] " % [hour, minute]

## The channel_toggles record uses the lower-case display names the authored
## dictionary carries (global, zone, party, guild, whisper, trade, system).
## A channel the record does not name stays visible -- an absent toggle is not
## an off switch.
static func _channel_toggle_key(channel: int) -> String:
	if not ChatSvcScript.Channel.values().has(channel):
		return ""
	var enum_name: String = str(ChatSvcScript.Channel.keys()[channel])
	var label: String = str(ChatSvcScript.MUTE_LABELS.get(enum_name, enum_name))
	return label.to_lower()

func _channel_visible(channel: int) -> bool:
	var key := _channel_toggle_key(channel)
	if key == "" or not _channel_toggles.has(key):
		return true
	return bool(_channel_toggles[key])

## The chat_sounds gate, named so a headless test can assert the read without
## an audio device: no sound path exists in a headless run, and pretending a
## click played would be a false receipt.
func _should_play_chat_sound() -> bool:
	return _chat_sounds

func _play_chat_sound() -> void:
	if not _should_play_chat_sound():
		return
	var audio := _audio()
	if audio != null and audio.has_method("play_ui"):
		audio.call("play_ui", CHAT_NOTIFY_SOUND)

func _audio() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("AudioService")) if tree and tree.root else null

func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null

## The panel's own accessibility pass. The dock bar, the channel selector and
## the channel stops name themselves where they are built; what a player
## actually reads and types into was silent, so the transcript and the message
## field announced only their node names.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	if _tabs != null:
		UIStyles.apply_accessibility(_tabs, "Chat channels",
			"Tab reaches each channel stop; the selector beside it reads the same list.",
			_tabs.focus_mode)
	if _chat_history != null:
		UIStyles.apply_accessibility(_chat_history, "Chat transcript",
			"The message history for the selected channel, newest at the bottom.",
			_chat_history.focus_mode)
	if _chat_input != null:
		UIStyles.apply_accessibility(_chat_input, "Chat message",
			"Type a message and press Enter to send it to the selected channel.",
			_chat_input.focus_mode)

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# ONE scale source: the caller's number when it is real, the saved setting
	# otherwise.
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update channel tabs
	if _tabs:
		for child in _tabs.get_children():
			if child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_apply_scaled_font(child as Control, "font_size", scale)

	# Update chat history. The font size re-derives from the ACCOUNT VALUE
	# times the one scale (never from the theme's current size, which would
	# compound on every broadcast), and the backdrop alpha comes with it.
	if _chat_history:
		_chat_history.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		_apply_transcript_style()

	# Update chat input
	if _chat_input:
		_chat_input.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		_apply_scaled_font(_chat_input, "font_size", scale)

	# Update the dock bar
	if _dock_bar:
		_apply_scaled_font(_dock_bar, "font_size", scale)


## Base size x scale, never the current size x scale: a second settings pass
## used to compound the tabs, the input and the dock bar (1.3x twice = 1.69x).
func _apply_scaled_font(node: Control, key: String, scale: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	var base: int = int(node.get_meta("base_font_size", 0))
	if base <= 0:
		base = node.get_theme_font_size(key)
		if base > 0:
			node.set_meta("base_font_size", base)
	if base > 0:
		node.add_theme_font_size_override(key, int(round(float(base) * scale)))

func _setup_ui() -> void:
	# Bottom-left dock. The control's own rect is the whole dock; the body
	# (tabs, history, input) is one child and the collapsed bar is another,
	# so the two can never disagree about where the panel is. The old layout
	# anchored the inner vbox to BOTTOM_LEFT inside a CanvasLayer parent,
	# which left the panel's own rect undefined -- on the web export the tabs
	# rendered at the top edge while the input landed mid-screen with a dead
	# gap between them (the "garbled chat" in feedback #4).
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = DOCK_MARGIN
	offset_bottom = -DOCK_MARGIN

	# The expanded body's backing panel (drawn before the body, hidden when
	# collapsed). Offsets match the body so the dock bar stays uncovered.
	_body_backdrop = Panel.new()
	_body_backdrop.name = "ChatBackdrop"
	_body_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_body_backdrop.offset_left = 4
	_body_backdrop.offset_top = 4
	_body_backdrop.offset_right = -4
	_body_backdrop.offset_bottom = -(DOCK_HEIGHT + 4)
	add_child(_body_backdrop)

	# Main container
	var vbox := VBoxContainer.new()
	vbox.name = "ChatBody"
	vbox.add_theme_constant_override("separation", VBOX_GAP)
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 4
	vbox.offset_top = 4
	vbox.offset_right = -4
	# The body stops above the bar: the bar is a SIBLING of it now (see
	# _build_dock_bar), so the bar keeps its own pixels while the body folds.
	vbox.offset_bottom = -(DOCK_HEIGHT + 4)
	add_child(vbox)
	_panel_root = vbox

	# Player info header: the speaker line and the two chat doors ([Ignore]
	# and [Channels]). The builder existed but nothing called it, so the live
	# chat never showed either button.
	_add_player_info_row(vbox)

	# Channel tabs
	_tabs = HBoxContainer.new()
	_tabs.custom_minimum_size.y = TABS_HEIGHT
	_tabs.focus_mode = Control.FOCUS_ALL
	_tabs.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	vbox.add_child(_tabs)
	_create_channel_tabs()

	# Chat history (RichTextLabel for colorized messages)
	_chat_history = RichTextLabel.new()
	_chat_history.custom_minimum_size.y = CHAT_HEIGHT
	_chat_history.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_history.bbcode_enabled = true
	_chat_history.scroll_following = true
	# The transcript's translucency is its BACKDROP (chat_opacity), applied in
	# _apply_transcript_style; the text itself stays fully opaque, so this node's
	# modulate is left at the engine default instead of being reset with a
	# colour literal.
	_chat_history.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	_chat_history.meta_underlined = false
	_chat_history.focus_mode = Control.FOCUS_ALL
	_chat_history.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	# Scrollback is a WHEEL gesture on desktop and nothing at all on touch --
	# a RichTextLabel does not drag. Same affordance, per-mode gesture: drag
	# the history to read back, and landing at the bottom re-arms following.
	_chat_history.gui_input.connect(_on_history_gui_input)
	vbox.add_child(_chat_history)

	# Input container
	var input_container := HBoxContainer.new()
	input_container.custom_minimum_size.y = INPUT_HEIGHT
	vbox.add_child(input_container)

	# Channel selector dropdown
	_channel_selector = OptionButton.new()
	UIStyles.apply_accessibility(_channel_selector, "Chat channel", "Choose who hears your message", Control.FOCUS_ALL)
	_channel_selector.custom_minimum_size.x = 70
	_channel_selector.focus_mode = Control.FOCUS_ALL
	_channel_selector.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	_populate_channel_dropdown()
	_channel_selector.item_selected.connect(_on_channel_selected)
	input_container.add_child(_channel_selector)

	# Chat input
	_chat_input = LineEdit.new()
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.placeholder_text = "Press Enter to chat..."
	var svc := _chat_svc()
	_chat_input.max_length = svc.MAX_MESSAGE_LENGTH if svc else 200
	_chat_input.focus_mode = Control.FOCUS_ALL
	_chat_input.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	_chat_input.text_submitted.connect(_on_message_submitted)
	_chat_input.gui_input.connect(_on_chat_input_gui_input)
	input_container.add_child(_chat_input)

	# The send chip rides the input row, so it is where the finger already is
	# when the dock is open. It is a chip (the HUD-over-world factory), a
	# caption-rung label and a focus stop, so Enter, a tap and a screen reader
	# all reach the same door.
	_send_chip = Button.new()
	_send_chip.name = "ChatSend"
	_send_chip.text = "Send"
	_send_chip.custom_minimum_size.x = 56
	_send_chip.focus_mode = Control.FOCUS_ALL
	_send_chip.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	UIStyles.apply_accessibility(_send_chip, "Send message",
		"Send the typed line to the current channel", Control.FOCUS_ALL)
	UIStyles.apply_overlay_button(_send_chip, UIStyles.COLORS.border, 1, "sm", "xs")
	_send_chip.pressed.connect(_on_send_pressed)
	input_container.add_child(_send_chip)

	# Set initial channel
	_set_active_channel(ChatSvcScript.Channel.SAY)

	# The collapsed bar is the dock's OWN child, not the body's. It used to be
	# the last child of the vbox, and the vbox IS _panel_root -- so folding the
	# dock hid the bar along with the body and the collapsed dock drew NOTHING.
	# The pixel probe caught it as a rect with no pixels: an 8x31 "sliver" that
	# was the bar's own geometry, never its ink.
	_build_dock_bar(self)
	_apply_dock_state(false)

## The slim bar: one line, the latest message, and an unread count. Clicking
## it (or pressing Enter anywhere in the HUD) opens the panel; Escape or a
## sent message folds it back.
func _build_dock_bar(parent: Control) -> void:
	_dock_bar = Button.new()
	_dock_bar.name = "ChatDock"
	_dock_bar.custom_minimum_size.y = DOCK_HEIGHT
	_dock_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dock_bar.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_dock_bar.clip_text = true
	_dock_bar.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_dock_bar.text = "Chat"
	UIStyles.apply_accessibility(_dock_bar, "Chat", "Open the chat panel", Control.FOCUS_ALL)
	# The bar is ONE line in a 28 px slot: the body rung's line height plus the
	# chip padding made its minimum 31 px. Caption is the rung whose line fits
	# the slot (a longer message is trimmed, and the full text is on the panel).
	_dock_bar.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	# A Control cannot paint shorter than its minimum, and the themed Button's
	# padding made this bar 31 px against the 28 it is authored as. The dock's
	# band (and the self frame's band above it) is one source with 28, so the
	# bar takes the HUD-over-world chip factory, whose padding is a rung: it
	# paints exactly DOCK_HEIGHT, and its pressed state still reads as "open".
	UIStyles.apply_overlay_button(_dock_bar, UIStyles.COLORS.border, 1, "sm", "xs")
	_dock_bar.tooltip_text = "Chat (Enter to open)"
	_dock_bar.pressed.connect(toggle_dock)
	parent.add_child(_dock_bar)
	# Pinned to the bottom edge of the dock control, which is the whole dock:
	# collapsed it is the only thing drawn, expanded it sits under the body.
	_dock_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dock_bar.offset_left = 4
	_dock_bar.offset_right = -4
	# INSIDE the dock's own rect: the bar used to start 4 px above it
	# (`-DOCK_HEIGHT - 4`), so its paint reached past the dock's top edge and
	# over the self frame's bottom border. The bar IS the dock's height now.
	_dock_bar.offset_top = -DOCK_HEIGHT
	_dock_bar.offset_bottom = 0

## Collapsed shows only the bar; expanded shows the body above it. The rect is
## sized from the state, so a hidden body can never leave a dead gap.
func _apply_dock_state(animate: bool) -> void:
	var collapsed: bool = _dock_state == Dock.COLLAPSED
	_panel_root.visible = not collapsed
	if _body_backdrop != null:
		_body_backdrop.visible = not collapsed
	# The expanded rect must contain the body's OWN minimum height (tabs,
	# transcript, input row and the VBox gaps), or the input row spills into the
	# dock bar and its lower edge is clipped. Four pixels of body padding sit
	# above and below the VBox (top offset 4, bottom -(DOCK_HEIGHT + 4)).
	var body_height: int = int(ceil(_panel_root.get_combined_minimum_size().y))
	if body_height <= 0:
		body_height = CHAT_HEIGHT + INPUT_HEIGHT + TABS_HEIGHT + HEADER_HEIGHT + 3 * VBOX_GAP
	var height: int = DOCK_HEIGHT if collapsed else body_height + DOCK_HEIGHT + 8
	offset_left = DOCK_MARGIN
	offset_right = DOCK_MARGIN + CHAT_WIDTH
	offset_bottom = -DOCK_MARGIN
	offset_top = -DOCK_MARGIN - height
	if animate and not collapsed:
		_panel_root.modulate.a = 0.0
		var tween: Tween = UIStyles.create_accessible_tween(_panel_root, 0.15)
		tween.tween_property(_panel_root, "modulate:a", 1.0, 0.15)

func is_collapsed() -> bool:
	return _dock_state == Dock.COLLAPSED

## The back gesture's close door (MenuManager.request_back_internal).
func close_modal() -> void:
	collapse_dock()

## The live MenuManager singleton, or null in a bare probe / script run.
func _menu_manager() -> Node:
	var script = load("res://ui/components/menu_manager.gd")
	if script == null or not ("instance" in script):
		return null
	var mm = script.instance
	if mm != null and is_instance_valid(mm):
		return mm
	return null

## Register the expanded dock as a dismissible interaction so ESC / Android
## back / web back folds it instead of pausing the world. Safe without a
## MenuManager (the static instance is null and no stack is touched).
func _set_dock_interaction(active: bool) -> void:
	if active == _dock_interaction:
		return
	var mm := _menu_manager()
	if mm == null:
		if not active:
			_dock_interaction = false
		return
	if active and mm.has_method("push_interaction"):
		mm.call("push_interaction", self)
		_dock_interaction = true
	elif not active and mm.has_method("pop_interaction"):
		mm.call("pop_interaction", self)
		_dock_interaction = false

func _exit_tree() -> void:
	_set_dock_interaction(false)

func toggle_dock() -> void:
	if _dock_state == Dock.COLLAPSED:
		expand_dock()
	else:
		collapse_dock()

func expand_dock() -> void:
	if _dock_state == Dock.EXPANDED:
		return
	_dock_state = Dock.EXPANDED
	_unread = 0
	_apply_dock_state(true)
	_refresh_dock_bar()
	_set_dock_interaction(true)
	# The bar is the DOOR, the input is the ROOM. Once the bar draws (it used to
	# be hidden inside the body, so it could never take focus), Enter on it
	# expanded the dock and left the caret on the door -- a keyboard player had
	# to press Enter twice to type. Any expansion lands in the box.
	if _chat_input != null:
		_chat_input.grab_focus()

func collapse_dock() -> void:
	if _dock_state == Dock.COLLAPSED:
		_set_dock_interaction(false)
		return
	_dock_state = Dock.COLLAPSED
	_set_dock_interaction(false)
	_apply_dock_state(false)
	_refresh_dock_bar()
	if _dock_bar:
		_dock_bar.grab_focus()

## The bar's text is the plain preview (no BBCode: it is a Button label).
## Truncation keeps one line even when a player pastes a wall of text.
func _update_dock_preview(sender_name: String, message: String) -> void:
	var preview: String = message
	if sender_name != "" and sender_name != "System":
		preview = "%s: %s" % [sender_name, message]
	preview = trim_preview(preview)
	_latest_preview = preview
	if _dock_state == Dock.COLLAPSED:
		_unread += 1
	_refresh_dock_bar()

## THE DOCK'S ONE LINE, trimmed at a WORD with a marker. A 800x450 frame read
## `Chat | Chat loaded. Press Enter to` -- the sentence stopped mid-clause and
## the old cut's own three dots were the first thing the bar's width trimmed
## away, so the reader met a cut word and no marker at all. A marker only marks
## if it SURVIVES the bar, so the cut leaves room for it and never splits a word.
## ASCII only (the codebase refuses a UTF-8 ellipsis in source).
static func trim_preview(text: String, limit: int = PREVIEW_CHARS) -> String:
	if limit <= 4 or text.length() <= limit:
		return text
	var marker: String = "..."
	var room: int = maxi(1, limit - marker.length())
	var cut: String = text.substr(0, room)
	var space: int = cut.rfind(" ")
	if space > 0:
		cut = cut.substr(0, space)
	cut = cut.rstrip(" ,.;:!?-")
	if cut.is_empty():
		cut = text.substr(0, room)
	return cut + marker


## THE PIXEL LAW for the dock's one line. `trim_preview` bounds the WORDS; this
## bounds the DRAWN width, which is what a player meets. Measured in a 800x450
## frame: `Chat | Chat loaded. Press Enter to` -- a 45-character line that the
## 44-char budget let through untouched, then the bar's own width cut it, and
## the marker (the last three glyphs) was the first thing to fall off the end.
## So the marker is reserved BEFORE the width is filled, and the trim lands on a
## word. A bar with no width yet (a panel built before layout) falls back to the
## character budget.
static func fit_dock_line(head: String, preview: String, bar: Control) -> String:
	var full: String = "%s  |  %s" % [head, preview]
	if bar == null:
		return full
	var marker: String = "..."
	# THE BUTTON'S OWN INSETS ARE PART OF THE WIDTH. A line fitted to the raw rect
	# still overflows the button's content box, so the widget trims it AGAIN -- on
	# its own word boundary and with its own marker -- which is where a 800x450
	# frame met `... click ...` (a space before the marker). Fitting inside the
	# content box means the widget never re-trims a line this law produced.
	var inset: float = 0.0
	var style: StyleBox = bar.get_theme_stylebox("normal")
	if style != null:
		inset = maxf(0.0, style.get_margin(SIDE_LEFT)) + maxf(0.0, style.get_margin(SIDE_RIGHT))
	var budget: float = bar.size.x - MARKER_ROOM_PX - inset
	if budget <= 0.0:
		return full
	var font: Font = bar.get_theme_font("font")
	var rung: int = bar.get_theme_font_size("font_size")
	if font == null or rung <= 0:
		return full
	if _text_width(font, full, rung) <= budget:
		return full
	var body: String = preview
	while body.length() > 1 and _text_width(font, "%s  |  %s%s" % [head, body, marker], rung) > budget:
		body = body.substr(0, body.length() - 1)
	var space: int = body.rfind(" ")
	if space > 0:
		body = body.substr(0, space)
	body = body.rstrip(" ,.;:!?-")
	body = body.strip_edges()
	if body.is_empty():
		return "%s  |  %s" % [head, marker]
	return "%s  |  %s%s" % [head, body, marker]


static func _text_width(font: Font, text: String, rung: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, rung).x


func _refresh_dock_bar() -> void:
	if _dock_bar == null:
		return
	var head: String = "Chat"
	if _unread > 0:
		head = "Chat (%d)" % _unread
	if _latest_preview != "":
		_dock_bar.text = fit_dock_line(head, _latest_preview, _dock_bar)
	else:
		_dock_bar.text = head
	var description: String = "Open the chat panel."
	if _unread > 0:
		description = "Open the chat panel. %d unread." % _unread
	if _latest_preview != "":
		description += " Latest: %s" % _latest_preview
	UIStyles.apply_accessibility(_dock_bar, "Chat", description, Control.FOCUS_ALL)

## Touch scrollback. `scroll_following` is the "stick to newest" flag: a drag
## that leaves the bottom turns it off (so incoming lines do not yank the view
## out from under the reader), and dragging back to the bottom turns it on.
func _on_history_gui_input(event: InputEvent) -> void:
	if not (event is InputEventScreenDrag):
		return
	if PointerLaw.is_ghost(event):
		return
	var bar: VScrollBar = _chat_history.get_v_scroll_bar()
	if bar == null:
		return
	bar.value -= event.relative.y
	var at_bottom: bool = bar.value >= bar.max_value - 1.0
	_chat_history.scroll_following = at_bottom
	_chat_history.accept_event()


func _create_channel_tabs() -> void:
	# Create tabs for common channels
	var channels := [
		{"id": ChatSvcScript.Channel.SAY, "name": "Say", "color": UIStyles.COLORS.text_primary},
		{"id": ChatSvcScript.Channel.ZONE, "name": "Zone", "color": Color(0.0, 1.0, 0.0)},
		{"id": ChatSvcScript.Channel.PARTY, "name": "Party", "color": Color(0.0, 1.0, 0.53)},
		{"id": ChatSvcScript.Channel.GUILD, "name": "Guild", "color": Color(1.0, 0.67, 0.0)},
		{"id": ChatSvcScript.Channel.WHISPER, "name": "Whisper", "color": Color(1.0, 0.6, 1.0)},
	]

	for ch in channels:
		var btn := Button.new()
		btn.text = ch.name
		UIStyles.apply_accessibility(btn, "%s channel" % ch.name, "Read the %s channel" % ch.name, Control.FOCUS_ALL)
		btn.add_theme_color_override("font_color", ch.color)
		btn.add_theme_color_override("font_hover_color", UIStyles.COLORS.text_primary)
		btn.custom_minimum_size.x = 60
		btn.toggle_mode = true
		btn.theme_type_variation = "TabButton"
		btn.button_pressed = false
		btn.focus_mode = Control.FOCUS_ALL
		btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		btn.pressed.connect(_on_tab_clicked.bind(ch.id))
		_tabs.add_child(btn)
		_tab_buttons[ch.id] = btn

func _populate_channel_dropdown() -> void:
	_channel_selector.clear()
	_channel_selector.add_item("Say", ChatSvcScript.Channel.SAY)
	_channel_selector.add_item("Zone", ChatSvcScript.Channel.ZONE)
	_channel_selector.add_item("Party", ChatSvcScript.Channel.PARTY)
	_channel_selector.add_item("Guild", ChatSvcScript.Channel.GUILD)
	_channel_selector.add_item("Whisper", ChatSvcScript.Channel.WHISPER)
	_channel_selector.add_item("Trade", ChatSvcScript.Channel.TRADE)
	_channel_selector.add_item("Yell", ChatSvcScript.Channel.YELL)

func _connect_signals() -> void:
	var svc_sig := _chat_svc()
	if svc_sig:
		svc_sig.message_received.connect(_on_chat_message)

	# System messages on startup
	add_system_message("Chat loaded. Press Enter to chat, click tabs to switch channels.")
	# The startup hint is not an unread message; it is the panel saying hello.
	_unread = 0
	_refresh_dock_bar()

func _on_tab_clicked(channel: int) -> void:
	_set_active_channel(channel)

func _on_channel_selected(index: int) -> void:
	var channel: int = _channel_selector.get_item_id(index)
	_set_active_channel(channel)

func _set_active_channel(channel: int) -> void:
	_current_channel = channel

	# Update tab buttons
	for ch_id in _tab_buttons:
		var btn: Button = _tab_buttons[ch_id]
		btn.button_pressed = (ch_id == channel)

	# Update dropdown
	for i in range(_channel_selector.item_count):
		if _channel_selector.get_item_id(i) == channel:
			_channel_selector.selected = i
			break

	# Update player info channel label
	if _player_info_label:
		_player_info_label.text = _chat_svc().get_channel_name(channel)

	# Update input placeholder
	var channel_name: String = _chat_svc().get_channel_name(channel)
	_chat_input.placeholder_text = "Chat in %s..." % channel_name

func _on_message_submitted(text: String) -> void:
	if text.is_empty():
		return

	# Handle commands
	if text.begins_with("/"):
		_handle_command(text)
		_chat_input.clear()
		collapse_dock()
		return

	# Send via _chat_svc()
	var local_player_id := ""
	var sig_tree := Engine.get_main_loop() as SceneTree
	var player_manager := sig_tree.root.get_node_or_null(NodePath("PlayerManager")) if sig_tree and sig_tree.root else null
	if player_manager and player_manager.local_player:
		local_player_id = str(player_manager.local_player.entity_id)

	var success: bool = _chat_svc().send_message(
		local_player_id,
		_current_channel,
		text
	)

	_chat_input.clear()
	if success:
		# Enter sends and folds the panel: chat is a tool, not a wall.
		collapse_dock()
	# Rate limited or blocked: stay open so the line can be retried.

## The send chip's door: the LineEdit's own submit, with the LineEdit's own
## text. A blank line is refused by `_on_message_submitted` itself, so the
## empty-line rule stays one copy.
func _on_send_pressed() -> void:
	if _chat_input == null:
		return
	_on_message_submitted(_chat_input.text)

## Escape folds the panel from the input; the bar keeps the keyboard.
func _on_chat_input_gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		collapse_dock()

func _handle_command(text: String) -> void:
	var parts := text.substr(1).split(" ")
	var cmd: String = parts[0].to_lower()
	var args: String = " ".join(parts.slice(1)) if parts.size() > 1 else ""

	match cmd:
		"w", "whisper":
			var target_and_msg := args.split(" ", true, 1)
			if target_and_msg.size() >= 2:
				# /w PlayerName message
				var target_name: String = target_and_msg[0]
				var msg: String = target_and_msg[1]
				_chat_svc().send_whisper("", target_name, msg)
			else:
				add_system_message("Usage: /w PlayerName message")
		"r", "reply":
			# Reply to last whisper
			_chat_svc().send_whisper_to_last("", args)
		"party":
			add_system_message("Party commands: /invite, /leave, /kick")
		"guild":
			add_system_message("Guild commands: /g message")
		"me":
			# Emote
			if not args.is_empty():
				var local_id := str(_pmgr().get_local_player_id()) if _pmgr() else ""
				# The registry decides whether this verb can play on this
				# body (rigstruct/emotes.json); the chat line only goes
				# out once it actually started, so a refusal is not
				# announced to the room as if it happened.
				var emote_result: Dictionary = EmoteService.get_instance().request(local_id, args)
				if emote_result.has("verbs"):
					# The registry answered, so the list can never go stale.
					add_system_message("Emotes: " + ", ".join(PackedStringArray(emote_result.get("verbs", []))))
				elif not bool(emote_result.get("ok", false)):
					add_system_message(str(emote_result.get("reason", "That emote cannot be played.")))
				elif _chat_svc() != null:
					# The service composed the line (an aimed emote names its
					# target); the panel does not re-phrase it.
					_chat_svc().send_emote(local_id, str(emote_result.get("line", args)))
		_:
			# Slash passthrough: every command the local star-match did
			# not claim reaches the service's own command router (/ignore,
			# /unignore, /muted, /report, /bug, the admin set). Direct
			# router call (not send_message): the send pipeline returns
			# true for unknown commands, which would silence the
			# unknown-command feedback.
			var svc := _chat_svc()
			if svc == null:
				add_system_message("Unknown command: %s" % cmd)
				return
			var local_id := _local_player_id_safe()
			var handled: bool = svc._handle_command(local_id, _current_channel, text.substr(1), "")
			if not handled:
				add_system_message("Unknown command: %s" % cmd)

func _on_chat_message(sender_id: String, channel: int, message: String, targets: Array) -> void:
	add_message(sender_id, channel, message)
	# chat_sounds: one click per RECEIVED line, and only for a line the
	# player can actually see.
	if _channel_visible(channel):
		_play_chat_sound()

func add_message(sender_id: String, channel: int, message: String, viewer_id: String = "") -> void:
	# The ignore-book display law: a blocked sender's lines never
	# reach the history (by id or best-known name; System lines are
	# exempted inside the service). Both chat surfaces -- THIS
	# panel and MenuManager's chat feed -- route through add_message,
	# so one check covers both. viewer_id: an explicit perspective
	# (receipts, embeds); empty falls back to the local player.
	var svc := _chat_svc()
	if svc == null:
		return
	var local_id := _local_player_id_safe()
	if local_id == "":
		local_id = viewer_id
	if local_id != "" and svc.is_ignored_sender(local_id, sender_id):
		return
	# The channel-mute law: a viewer-hidden channel's incoming lines
	# never reach this chat's history (receive-side only -- your own
	# sends ride the normal pipeline). Same one-filter-covers-both
	# routing as the ignore law above.
	if local_id != "" and svc.is_channel_muted(local_id, channel):
		return
	# The channel_toggles law: a channel the player switched off in Settings
	# does not render. Same early return as the two gates above, so a hidden
	# line cannot tick the unread count on the collapsed dock either.
	if not _channel_visible(channel):
		return
	var sender_name := _get_sender_name(sender_id)
	# profanity_filter is a DISPLAY mask: the message that was stored and
	# transmitted is untouched; only what this transcript prints changes.
	var shown: String = svc.filter_for_display(message, _profanity_filter)
	var formatted: String = _chat_svc().format_message(sender_id, channel, shown, sender_name)
	_chat_history.append_text(_timestamp_prefix() + formatted + "\n")
	_message_count += 1
	_update_dock_preview(sender_name, message)

	# Trim old messages
	if _message_count > _max_messages:
		_trim_history()

## Local player id without hard-crashing when the manager is absent
## (script probes): local_player's entity-id first, the manager
## lookup id second, "" when neither exists.
func _local_player_id_safe() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var mgr: Node = tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null
	if mgr != null and mgr.get("local_player") != null:
		var lp: Variant = mgr.get("local_player")
		if is_instance_valid(lp) and lp.get("entity_id") != null:
			return str(lp.get("entity_id"))
	if mgr != null and mgr.has_method("get_local_player_id"):
		return str(mgr.call("get_local_player_id"))
	return ""

func add_system_message(message: String) -> void:
	var formatted := "[color=%s][System]:[/color] %s" % [UIStyles.COLORS.warning.to_html(), _esc(message)]
	# The panel's own notices always render: channel_toggles gates the SYSTEM
	# CHANNEL's broadcast lines (through add_message), not the dock's own
	# "Chat loaded" line or a command's usage hint.
	_chat_history.append_text(_timestamp_prefix() + formatted + "\n")
	_message_count += 1
	_update_dock_preview("System", message)

func _get_sender_name(sender_id: String) -> String:
	var name: String = sender_id
	if _entity_svc():
		var entity = _entity_svc().get_entity(sender_id)
		# Duck-typed membership: get_entity may return a live body (Node) as
		# well as a Dictionary; Node has no has(), so `"k" in x` is the guard
		# that works for both.
		if entity and "character_data" in entity:
			var char_data = entity.character_data
			if char_data and "player_name" in char_data:
				name = char_data.player_name
	return name

func _trim_history() -> void:
	# Keep the newest half. append_text() never updates RichTextLabel.text
	# (it stays ""), so the old split-and-rebuild of `.text` trimmed nothing
	# and the history grew without bound (~16 KB per line). Drop whole
	# paragraphs off the top instead; the last paragraph is the empty one
	# after the newest line's "\n". no_invalidate keeps the kept lines'
	# shaped caches -- they only shift up.
	var keep: int = _max_messages / 2
	while _chat_history.get_paragraph_count() > keep + 1:
		_chat_history.remove_paragraph(0, true)
	_message_count = _chat_history.get_paragraph_count() - 1

func _add_player_info_row(vbox: VBoxContainer) -> void:
	# Player info header
	var player_header := HBoxContainer.new()
	player_header.name = "PlayerHeader"
	player_header.custom_minimum_size.y = HEADER_HEIGHT
	_add_player_info_header(player_header)
	vbox.add_child(player_header)

func _add_player_info_header(header: HBoxContainer) -> void:
	# Player name
	var name_label := Label.new()
	name_label.text = "[Player]"
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	header.add_child(name_label)

	# Separator
	var sep := Label.new()
	sep.text = " | "
	sep.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	header.add_child(sep)

	# Channel indicator
	var channel_label := Label.new()
	channel_label.text = "Say"
	channel_label.name = "ChannelLabel"
	channel_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	channel_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	header.add_child(channel_label)

	_player_info_label = channel_label

	# Spacer
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	# Ignore-book button: a real panel behind the funnel -- /ignore
	# and this button write the same persisted list. Both doors wear the HUD
	# overlay chip (the send chip's law): border ink, caption rung, focus stop.
	var ignore_btn := Button.new()
	ignore_btn.name = "IgnoreButton"
	ignore_btn.text = "[Ignore]"
	ignore_btn.focus_mode = Control.FOCUS_ALL
	ignore_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	UIStyles.apply_overlay_button(ignore_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(ignore_btn, "Ignore list",
		"Open the ignore list: hide lines from chosen players", Control.FOCUS_ALL)
	ignore_btn.tooltip_text = "Ignore list"
	ignore_btn.pressed.connect(_open_ignore_book)
	header.add_child(ignore_btn)

	# Channel-settings button: the mute knob for incoming lines.
	var channels_btn := Button.new()
	channels_btn.name = "ChannelsButton"
	channels_btn.text = "[Channels]"
	channels_btn.focus_mode = Control.FOCUS_ALL
	channels_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	UIStyles.apply_overlay_button(channels_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(channels_btn, "Channel settings",
		"Hide or show chat channels in your view", Control.FOCUS_ALL)
	channels_btn.tooltip_text = "Channel settings"
	channels_btn.pressed.connect(_open_channel_settings)
	header.add_child(channels_btn)

	# Admin button (if GM/admin): the same overlay chip family as the two
	# header doors beside it, with its own spoken name and tooltip.
	if _is_admin():
		var admin_btn := Button.new()
		admin_btn.name = "AdminButton"
		admin_btn.text = "[Admin]"
		admin_btn.focus_mode = Control.FOCUS_ALL
		admin_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
		admin_btn.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		UIStyles.apply_overlay_button(admin_btn, UIStyles.COLORS.accent_gold, 1, "sm", "xs")
		UIStyles.apply_accessibility(admin_btn, "Admin shell",
			"Open the admin command shell", Control.FOCUS_ALL)
		admin_btn.tooltip_text = "Admin shell"
		admin_btn.pressed.connect(_toggle_admin_shell)
		header.add_child(admin_btn)

## Ignore-book funnel: rides MenuManager's static instance like the
## world-map interaction registration does.
func _open_ignore_book() -> void:
	var mm_script: GDScript = load("res://ui/components/menu_manager.gd")
	if mm_script == null:
		return
	# The world-map registration pattern: MenuManager holds its own
	# static var instance.
	var mm = mm_script.instance
	if mm != null and is_instance_valid(mm) and mm.has_method("open_menu"):
		mm.call("open_menu", "ignore")

## Channel-settings funnel: same MenuManager static-instance law as
## the ignore book; both buttons open panels that write the service
## they read.
func _open_channel_settings() -> void:
	var mm_script: GDScript = load("res://ui/components/menu_manager.gd")
	if mm_script == null:
		return
	var mm = mm_script.instance
	if mm != null and is_instance_valid(mm) and mm.has_method("open_menu"):
		mm.call("open_menu", "channels")

func _is_admin() -> bool:
	var local_id := str(_pmgr().get_local_player_id()) if _pmgr() else ""
	if local_id.is_empty():
		return false
	if _perm_mgr():
		return _perm_mgr().is_admin(local_id) or _perm_mgr().is_gm(local_id)
	return false

func _toggle_admin_shell() -> void:
	if has_node("AdminPanel"):
		var panel: Control = get_node("AdminPanel")
		panel.visible = not panel.visible
	else:
		_create_admin_shell()

func _create_admin_shell() -> void:
	var panel := PanelContainer.new()
	panel.name = "AdminPanel"
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -320
	panel.offset_top = 0
	panel.offset_right = -10
	panel.offset_bottom = 200
	panel.focus_mode = Control.FOCUS_ALL

	var style := UIStyles.create_panel_style(UIStyles.COLORS.background_dark,
		UIStyles.COLORS.accent_gold,
		2,
		"sm",
		"sm")
	panel.add_theme_stylebox_override("panel", style)
	panel.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "ADMIN SHELL"
	title.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	title.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	vbox.add_child(title)

	# Admin input
	var admin_input := LineEdit.new()
	admin_input.name = "AdminInput"
	admin_input.placeholder_text = "> admin command..."
	admin_input.focus_mode = Control.FOCUS_ALL
	admin_input.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	admin_input.text_submitted.connect(_on_admin_command)
	vbox.add_child(admin_input)

	# Admin output
	var admin_output := RichTextLabel.new()
	admin_output.name = "AdminOutput"
	admin_output.custom_minimum_size.y = 120
	admin_output.bbcode_enabled = true
	admin_output.add_theme_color_override("default_color", UIStyles.COLORS.text_primary)
	admin_output.focus_mode = Control.FOCUS_ALL
	admin_output.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	vbox.add_child(admin_output)

	# Welcome message
	var welcome := "[color=%s]Admin shell loaded. Type 'help' for commands.[/color]" % UIStyles.COLORS.warning.to_html()
	admin_output.append_text(welcome)

func _on_admin_command(text: String) -> void:
	var admin_input: LineEdit = get_node_or_null("AdminPanel/AdminInput")
	var admin_output: RichTextLabel = get_node_or_null("AdminPanel/AdminOutput")
	if not admin_input or not admin_output:
		return

	admin_input.clear()

	# Parse command
	var parts := text.split(" ")
	var cmd: String = parts[0].to_lower()
	var args := " ".join(parts.slice(1)) if parts.size() > 1 else ""

	var result := ""
	match cmd:
		"help":
			result = "[color=%s]Commands:[/color]\n" % UIStyles.COLORS.info.to_html()
			result += "  /announce <msg> - Server announcement\n"
			result += "  /kick <player> [reason] - Kick player\n"
			result += "  /ban <player> [reason] - Ban player\n"
			result += "  /mute <player> [duration] - Mute player\n"
			result += "  /teleport <x> <y> <z> - Teleport\n"
			result += "  /spawn <entity> [count] - Spawn entity\n"
			result += "  /heal <player> - Heal player\n"
			result += "  /stats <player> - View player stats\n"
			result += "  /online - List online players\n"
			result += "  /clear - Clear this output"
		"announce":
			if args.is_empty():
				result = "[color=%s]Usage: /announce <message>[/color]" % UIStyles.COLORS.error.to_html()
			else:
				_notify_svc().broadcast_alert(args, [_notify_svc().AlertScope.server_wide()], _notify_svc().NotificationType.ALERT)
				result = "[color=%s]Announcement sent:[/color] %s" % [UIStyles.COLORS.success.to_html(), _esc(args)]
		"kick":
			if args.is_empty():
				result = "[color=%s]Usage: /kick <player> [reason][/color]" % UIStyles.COLORS.error.to_html()
			else:
				var target: String = args.split(" ")[0]
				var reason: String = " ".join(args.split(" ").slice(1)) if args.split(" ").size() > 1 else "No reason"
				var _adm := _admin_cmds()
				if _adm: _adm.kick_player(target, reason)
				result = "[color=%s]Kicked:[/color] %s (reason: %s)" % [UIStyles.COLORS.warning.to_html(), _esc(target), _esc(reason)]
		"ban":
			if args.is_empty():
				result = "[color=%s]Usage: /ban <player> [reason][/color]" % UIStyles.COLORS.error.to_html()
			else:
				var target: String = args.split(" ")[0]
				var reason: String = " ".join(args.split(" ").slice(1)) if args.split(" ").size() > 1 else "Banned by admin"
				var _adm := _admin_cmds()
				if _adm: _adm.ban_player(target, reason)
				result = "[color=%s]Banned:[/color] %s" % [UIStyles.COLORS.error.to_html(), _esc(target)]
		"mute":
			if args.is_empty():
				result = "[color=%s]Usage: /mute <player> [duration][/color]" % UIStyles.COLORS.error.to_html()
			else:
				var target: String = args.split(" ")[0]
				var duration: String = args.split(" ")[1] if args.split(" ").size() > 1 else "60"
				_security_svc().restrict_player(target, "chat", int(duration))
				result = "[color=%s]Muted:[/color] %s for %s seconds" % [UIStyles.COLORS.warning.to_html(), _esc(target), _esc(duration)]
		"teleport", "tp":
			var coords: PackedStringArray = args.split(" ")
			if coords.size() >= 3:
				var pos := Vector3(float(coords[0]), float(coords[1]), float(coords[2]))
				if _pmgr():
					var local_player = _pmgr().local_player
					if local_player:
						local_player.global_position = pos
					result = "[color=%s]Teleported:[/color] to %s" % [UIStyles.COLORS.success.to_html(), _esc(str(pos))]
				else:
					result = "[color=%s]Usage: /tp <x> <y> <z>[/color]" % UIStyles.COLORS.error.to_html()
		"spawn":
			if args.is_empty():
				result = "[color=%s]Usage: /spawn <entity_type> [count][/color]" % UIStyles.COLORS.error.to_html()
			else:
				result = "[color=%s]Spawn:[/color] %s (use admin console for full spawn)" % [UIStyles.COLORS.info.to_html(), _esc(args)]
		"heal":
			if _pmgr():
				var local_player = _pmgr().local_player
				if local_player and local_player.has("health_component"):
					local_player.health_component.current_health = local_player.health_component.max_health
					result = "[color=%s]Healed:[/color] You are now at full health" % UIStyles.COLORS.success.to_html()
		"stats":
			if args.is_empty():
				result = "[color=%s]Usage: /stats <player_name>[/color]" % UIStyles.COLORS.error.to_html()
			else:
				result = "[color=%s]Stats:[/color] Use character panel for detailed stats" % UIStyles.COLORS.info.to_html()
		"online":
			result = "[color=%s]Online:[/color] %d players" % [UIStyles.COLORS.info.to_html(), _entity_svc().get_player_count() if _entity_svc() else 0]
		"clear":
			admin_output.clear()
			return
		_:
			result = "[color=%s]Unknown command:[/color] %s (type 'help')" % [UIStyles.COLORS.error.to_html(), _esc(cmd)]

	admin_output.append_text("\n> " + _esc(text))
	admin_output.append_text("\n" + result)

func focus_input() -> void:
	# Enter from anywhere in the HUD opens the panel; a collapsed dock
	# must never swallow the keystroke.
	expand_dock()
	_chat_input.grab_focus()

func clear_chat() -> void:
	_chat_history.clear()
	_message_count = 0
