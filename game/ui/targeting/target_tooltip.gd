## TargetTooltip - the tooltip for the currently targeted entity.
extends Control

## TargetTooltip - Generic tooltip for any targeting system
## Wired to _targetingmanager() for unified targeting display

class_name TargetTooltip

## Script-class reference (script-mode-safe; mirrors ChatSvcScript):
## TargetInfo is a nested class on the service resource, not a global.
const TargetingScript = preload("res://core/targeting/targeting_manager.gd")
const InteractionLayerLib = preload("res://core/input/interaction_layer.gd")

func _glog() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("GameLog")) if tree and tree.root else null

func _perm_svc() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PermissionManager")) if tree and tree.root else null

func _hub() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("EventHub")) if tree and tree.root else null
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

const UIStyles = preload("res://ui/components/ui_styles.gd")
# Entity is not an autoload (class_name only). This component uses
# Entity.EntityType.X for color mapping, which requires Entity's
# class_name registered at parse time. Preload it here.
const Entity = preload("res://core/entities/entity.gd")

const CharacterData := preload("res://core/schemas/character_data.gd")

## Runtime autoload lookups (script-mode-safe; the bare identifiers
## fail compile when autoloads are absent -- script mode has no autoloads).
func _targetingmanager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("TargetingManager")) if tree and tree.root else null



var _interaction_layer  # InteractionLayerLib instance (runtime-resolved)
var _current_target_id: String = ""
var _current_entity_type: int = 0

var _header_label: Label
var _info_label: Label
## A GRID, not a row. Twelve chips in one HBox are ~1080 px wide and a
## PanelContainer sizes to its content, so the tooltip grew into a full-width
## slab over the world (round 98 frame: a "full-screen black panel"). Two
## columns keep every verb inside the authored 310 px panel.
var _actions_container: GridContainer
var _status_label: Label
var _level_label: Label
var _pin_btn: Button
var _close_btn: Button
var _action_buttons: Array = []
var _panel: PanelContainer
var _vbox: VBoxContainer
var _is_sticky: bool = false
var _is_dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO
var _fade_tween: Tween = null
## Bumped on every acquire: a pending clear's delayed hide() only lands if no
## target was acquired while it waited (set_target emits clear THEN acquire).
var _acquire_gen: int = 0

signal action_clicked(action_id: String, target_id: String)
signal tooltip_closed()
signal tooltip_opened()

func _ready() -> void:
	# The root MUST span the viewport: it is parented to the window root as a
	# plain Control (0x0 at 0,0), so the panel's right/top anchors resolved
	# against an empty rect and the card landed at x -320 -- off the screen.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_setup_ui()
	_connect_signals()
	hide()

func _connect_signals() -> void:
	if _targetingmanager():
		_targetingmanager().target_acquired.connect(_on_target_acquired)
		_targetingmanager().target_cleared.connect(_on_target_cleared)
		_targetingmanager().target_updated.connect(_on_target_updated)
		_targetingmanager().target_type_changed.connect(_on_target_type_changed)

	if _interaction_layer == null:
		var il_tree := Engine.get_main_loop() as SceneTree
		_interaction_layer = il_tree.root.get_node_or_null(NodePath("InteractionLayer")) if il_tree and il_tree.root else null
	if _interaction_layer:
		_interaction_layer.tap.connect(_on_interaction_tap)

func set_interaction_layer(layer) -> void:
	_interaction_layer = layer

## ============================================================================
## SIGNAL HANDLERS
## ============================================================================

func _on_target_acquired(target: TargetingScript.TargetInfo) -> void:
	if not _targetingmanager():
		return

	# Only show tooltip for a valid target with a live node. (The local
	# player id is not needed here; the previous `local_id` read was an
	# unused variable that called a method TargetingManager lacked.)
	if target.id == "" or not target.node:
		return

	_acquire_gen += 1
	_current_target_id = target.id
	_current_entity_type = target.entity_type

	# Render on acquisition: without this the card showed the build-time
	# placeholders ("Target" / "Lv.1") until the next target_updated.
	_refresh_tooltip()
	# The HUD's own target frame owns the readout in every world that mounts
	# the HUD; this legacy card would draw on top of it at the same slot.
	if _hud_target_frame_present():
		return
	show()
	tooltip_opened.emit()

	# Animate in
	_fade_in()

func _on_target_cleared(previous_target: TargetingScript.TargetInfo) -> void:
	if _is_sticky:
		return

	_fade_out()
	var gen := _acquire_gen
	await get_tree().create_timer(0.2).timeout
	# A switch is clear + acquire in one call: the new target owns the
	# tooltip now, so this hide must not land on it.
	if gen != _acquire_gen:
		return
	hide()
	tooltip_closed.emit()

func _on_target_updated(target: TargetingScript.TargetInfo) -> void:
	# Refresh tooltip on any update (e.g., health change)
	if _current_target_id != "" and target.id == _current_target_id:
		_refresh_tooltip()

func _on_target_type_changed(new_type: int) -> void:
	# target_type_changed fires for the CURRENT target on a type flip and
	# carries only the new type; keep the cached type in sync and refresh
	# so the tooltip's type row updates.
	_current_entity_type = new_type
	if _current_target_id != "":
		_refresh_tooltip()

func _on_interaction_tap(position: Vector2) -> void:
	if not is_visible():
		return

	# Check if tap is on tooltip - if not, maybe close
	if not _panel:
		return

	var tooltip_rect := Rect2(_panel.global_position, _panel.size)
	if not tooltip_rect.has_point(position):
		# Tapped outside tooltip - close unless sticky
		if not _is_sticky:
			_targetingmanager().clear_target()

## ============================================================================
## UI SETUP
## ============================================================================

## The panel's one stylebox, through the one factory (radius and padding are
## rungs). Restyling a flash replaces the stylebox instead of mutating the
## shared one.
func _apply_panel_style(border: Color) -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, border, 2, "lg", "md"))

func _setup_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	# TOP CENTRE, growing down from a fixed top edge: the slot the HUD's target
	# frame owns (x 440..840, y 108..308 at 1280x720, the compass strip ends at
	# y 100). The old centre-right anchor with a +500 bottom offset ran the
	# panel off the screen (y 860 on 720 px); the top-RIGHT corner put the card
	# straight over the minimap column, measured in the 1280x720 live frame.
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.offset_left = -155
	_panel.offset_right = 155
	_panel.offset_top = 108
	_panel.offset_bottom = 108
	_panel.z_index = 1000
	_panel.modulate = Color.WHITE
	_apply_panel_style(UIStyles.COLORS.accent_gold)

	_panel.gui_input.connect(_on_panel_input)
	add_child(_panel)

	var vbox := VBoxContainer.new()
	_vbox = vbox
	_panel.add_child(vbox)
	_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Header with name and type
	var header := HBoxContainer.new()
	_vbox.add_child(header)

	_header_label = Label.new()
	_header_label.text = "Target"
	UIStyles.apply_panel_title(_header_label)
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_header_label)

	_level_label = Label.new()
	_level_label.text = "Lv.1"
	_level_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_level_label)

	var tap: float = maxf(36.0, UIStyles.tap_floor())
	_close_btn = Button.new()
	_close_btn.name = "CloseButton"
	_close_btn.text = "X"
	UIStyles.apply_accessibility(_close_btn, "Close target details", "Close this target panel", Control.FOCUS_ALL)
	_close_btn.custom_minimum_size = Vector2(tap, tap)
	_close_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_close_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	UIStyles.apply_overlay_button(_close_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	_close_btn.pressed.connect(close_tooltip)
	header.add_child(_close_btn)

	_pin_btn = Button.new()
	_pin_btn.name = "PinButton"
	_pin_btn.text = "Pin"
	UIStyles.apply_accessibility(_pin_btn, "Pin target details", "Keep this panel open", Control.FOCUS_ALL)
	_pin_btn.custom_minimum_size = Vector2(tap, tap)
	_pin_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_pin_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	UIStyles.apply_overlay_button(_pin_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	_pin_btn.pressed.connect(_toggle_sticky)
	header.add_child(_pin_btn)

	# Entity type/status
	_info_label = Label.new()
	_info_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	_info_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_vbox.add_child(_info_label)

	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
	_status_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_vbox.add_child(_status_label)

	var sep := Label.new()
	sep.custom_minimum_size.y = 8
	_vbox.add_child(sep)

	# Actions container
	_actions_container = GridContainer.new()
	_actions_container.columns = 2
	_actions_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vbox.add_child(_actions_container)

## ============================================================================
## TOOLTIP UPDATE
## ============================================================================

func _refresh_tooltip() -> void:
	var target: Variant = _targetingmanager().get_current_target()
	if not target:
		return

	# Check if this is a GM player
	var is_gm_player: bool = false
	var char_data = target.node.get("character_data") if target.node else null
	if char_data and char_data.has("is_gm"):
		is_gm_player = char_data.is_gm()
	elif target.node and target.node.get("class_id") != null:
		is_gm_player = CharacterData.is_gm_class(target.node.get("class_id"))

	# Build display name with GM prefix
	var display_name: String = target.display_name
	if is_gm_player:
		display_name = "[GM] " + display_name

	_header_label.text = display_name

	# Set color based on entity type (gold for GM players)
	_header_label.add_theme_color_override("font_color", _get_name_color(target.entity_type, is_gm_player))

	# Entity type info
	var type_str: String = _targetingmanager().entity_type_to_string(target.entity_type)
	if is_gm_player:
		type_str = " GAME MASTER"
	_info_label.text = type_str

	# Status
	_status_label.text = _get_status_text(target, is_gm_player)

	# Update action buttons
	_update_action_buttons_from_schema(target.schema_id)

	# Update level if available
	if target.node and target.node.get("level") != null:
		_level_label.text = "Lv.%d" % target.node.level
	else:
		_level_label.text = ""

func _get_name_color(entity_type: int, is_gm: bool = false) -> Color:
	if is_gm:
		return UIStyles.COLORS.accent_gold
	match entity_type:
		Entity.EntityType.PLAYER: return UIStyles.COLORS.info
		Entity.EntityType.ENEMY: return UIStyles.COLORS.error
		Entity.EntityType.NPC: return UIStyles.COLORS.success
		Entity.EntityType.LOOT: return UIStyles.COLORS.text_gold
		Entity.EntityType.TELEPORT: return UIStyles.COLORS.info
		_: return UIStyles.COLORS.text_primary

func _get_status_text(target: TargetingScript.TargetInfo, is_gm: bool = false) -> String:
	match target.entity_type:
		Entity.EntityType.PLAYER:
			var online_val = target.node.get("is_online") if target.node else null
			if is_gm:
				return "* Online "
			return "* Online" if online_val else "o Offline"
		Entity.EntityType.ENEMY:
			if target.node and target.node.get("health") != null:
				var hp_val = target.node.get("health")
				var hp: int = hp_val if hp_val != null else 0
				var max_hp_val = target.node.get("max_health")
				var max_hp: int = max_hp_val if max_hp_val != null else 1
				return " %d/%d HP" % [hp, max_hp]
			return " Hostile"
		Entity.EntityType.NPC:
			return " Click to interact"
		Entity.EntityType.LOOT:
			return " Press to loot"
		Entity.EntityType.TELEPORT:
			return " Enter to teleport"
		Entity.EntityType.OBJECT:
			return " Interact"
		_:
			return ""

func _update_action_buttons_from_schema(schema_id: String) -> void:
	# Clear existing buttons
	for btn in _action_buttons:
		btn.queue_free()
	_action_buttons.clear()

	if not _targetingmanager():
		return

	var schema: Variant = _targetingmanager().get_schema(schema_id)
	if not schema:
		return

	var button_size := Vector2(90, 40)
	if _interaction_layer:
		button_size = _interaction_layer.get_button_size()

	# THE ONE DOOR: the manager answers what this body may do to this target --
	# the permission ladder AND the self rule. Reading `schema.available_actions`
	# here skipped both, so a hero's own menu offered `Ban Player` (round 98).
	# The schema's own list stays only as the answer for a target nobody
	# registered, where the manager has no permission record to judge.
	var published: Array = []
	var tm = _targetingmanager()
	if tm == null:
		return
	var registered: bool = false
	if _current_target_id != "" and tm.has_method("get_targetable"):
		registered = not (tm.get_targetable(_current_target_id) as Dictionary).is_empty()
	if registered and tm.has_method("get_available_actions_for"):
		published = Array(tm.get_available_actions_for(_current_target_id))
	elif schema != null:
		published = Array(schema.available_actions)

	var seen: Array = []
	for action_id in published:
		# The label table is the ONE vocabulary (round 73). An action the UI
		# cannot name is refused by name here, never shown as a capitalised id.
		if action_label(action_id) == "":
			push_error("TargetTooltip: no label for action '%s' -- chip refused" % action_id)
			continue
		if seen.has(action_id):
			continue
		seen.append(action_id)
		var btn := _create_action_button(action_id, button_size)
		_actions_container.add_child(btn)
		_action_buttons.append(btn)

func _create_action_button(action_id: String, size: Vector2) -> Button:
	var btn := Button.new()
	var icon := action_icon(action_id)
	var label := action_label(action_id)
	btn.text = (icon + " " + label) if icon != "" else label
	btn.custom_minimum_size = size
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

	# An action chip over the world, tinted by the action's CATEGORY: one
	# factory, one alpha, rung radius/padding.
	var accent := UIStyles.COLORS.border_highlight
	match action_category(action_id):
		"moderation":
			accent = UIStyles.COLORS.error
		"admin":
			accent = UIStyles.COLORS.warning
		"social":
			accent = UIStyles.COLORS.info
		"interaction":
			accent = UIStyles.COLORS.success
		_:
			accent = UIStyles.COLORS.border_highlight
	UIStyles.apply_overlay_button(btn, accent, 1, "md", "sm")

	# Connect action with QoS check
	btn.pressed.connect(_on_action_button_pressed.bind(action_id, _current_target_id))

	return btn

## ============================================================================
## THE ACTION VOCABULARY (one table, read by every target UI)
## ============================================================================
## An action id comes from a TARGET SCHEMA (`data/targets/*.tres`), and the
## manager registers what it can execute. The words for that id are the UI's
## own vocabulary, so they live here ONCE: the tooltip chips and the context
## menu (ui/components/action_menu.gd) both read this table. An id with no row
## is an id the interface cannot name: the chip and the menu row are REFUSED by
## name (an empty label), never shown as a capitalised id. The gate
## `test_action_menu_verbs` fails when a registered action has no row.
const ACTION_VOCABULARY := {
	# Social
	"whisper": {"label": "Whisper", "icon": "", "category": "social"},
	"invite_party": {"label": "Invite to Party", "icon": "", "category": "social"},
	"invite_guild": {"label": "Invite to Guild", "icon": "", "category": "social"},
	"add_friend": {"label": "Add Friend", "icon": "", "category": "social"},
	"ignore": {"label": "Ignore", "icon": "", "category": "social"},
	"follow": {"label": "Follow", "icon": "", "category": "social"},
	"view_character": {"label": "View Character", "icon": "", "category": "social"},
	"trade": {"label": "Trade", "icon": "", "category": "social"},
	# Moderation / admin
	"report": {"label": "Report Player", "icon": "", "category": "moderation"},
	"mod_mute": {"label": "Mute Player", "icon": "", "category": "moderation"},
	"mod_kick": {"label": "Kick Player", "icon": "", "category": "moderation"},
	"mod_lookup": {"label": "Look Up Player", "icon": "", "category": "moderation"},
	"admin_ban": {"label": "Ban Player", "icon": "", "category": "admin"},
	"admin_restrict": {"label": "Restrict Player", "icon": "", "category": "admin"},
	# World interaction
	"talk": {"label": "Talk", "icon": "", "category": "interaction"},
	"quest": {"label": "Quests", "icon": "", "category": "interaction"},
	"bank": {"label": "Bank", "icon": "", "category": "interaction"},
	"skill_academy": {"label": "Skill Academy", "icon": "", "category": "interaction"},
	"blacksmith": {"label": "Blacksmith", "icon": "", "category": "interaction"},
	"premium": {"label": "Sigil Vault", "icon": "", "category": "interaction"},
	"craft": {"label": "Craft", "icon": "", "category": "interaction"},
	"loot": {"label": "Loot", "icon": "", "category": "interaction"},
	"pass": {"label": "Pass", "icon": "", "category": "interaction"},
	"use": {"label": "Use", "icon": "", "category": "interaction"},
	"enter": {"label": "Enter", "icon": "", "category": "interaction"},
	"view_gate": {"label": "View Gate", "icon": "", "category": "interaction"},
	"queue_bout": {"label": "Queue for Bout", "icon": "", "category": "interaction"},
	"leave_bout_queue": {"label": "Leave Queue", "icon": "", "category": "interaction"},
	"check_lobby": {"label": "Check Lobby", "icon": "", "category": "interaction"},
	"ankh_set": {"label": "Set Ankh (Bind)", "icon": "", "category": "interaction"},
	"ankh_info": {"label": "Ankh Info", "icon": "", "category": "interaction"},
	"resurrect": {"label": "Resurrect", "icon": "", "category": "interaction"},
	"revive": {"label": "Revive", "icon": "", "category": "interaction"},
	# Combat
	"attack": {"label": "Attack", "icon": "", "category": "combat"},
	"spell": {"label": "Cast Spell", "icon": "", "category": "combat"},
	"cancel": {"label": "Cancel", "icon": "", "category": "default"}
}

## The words for an action id. Empty string = the UI cannot name it (refuse).
static func action_label(action_id: String) -> String:
	return str(ACTION_VOCABULARY.get(action_id, {}).get("label", ""))

## The glyph for an action id ('' when the row carries no glyph).
static func action_icon(action_id: String) -> String:
	return str(ACTION_VOCABULARY.get(action_id, {}).get("icon", ""))

## The chip tint group for an action id.
static func action_category(action_id: String) -> String:
	return str(ACTION_VOCABULARY.get(action_id, {}).get("category", "default"))

func _get_action_icon(action_id: String) -> String:
	return action_icon(action_id)

func _get_action_name(action_id: String) -> String:
	return action_label(action_id)

func _get_action_category(action_id: String) -> String:
	return action_category(action_id)

## ============================================================================
## ACTION EXECUTION WITH QOS & PERMISSIONS
## ============================================================================

func _on_action_button_pressed(action_id: String, target_id: String) -> void:
	if not _targetingmanager() or not QoSService:
		action_clicked.emit(action_id, target_id)
		return

	# Rate limit check
	if QoSService.rate_limit(_current_target_id, "tooltip_action"):
		if _glog(): _glog().debug("TargetTooltip: Rate limited action %s" % action_id)
		_flash_rate_limit_warning()
		return

	# NO permission check here any more. The old one was `and false` -- a gate
	# that never ran -- and it named ids that do not exist (`kick`, `ban`) while
	# passing a permission LEVEL where an ACTION ID belongs. The real check is at
	# the door: `get_available_actions_for` publishes only what this body may do
	# (permission + the self rule), and `execute_action_on` refuses by name with
	# the level the action needs. One owner, not three.

	# Execute action through _targetingmanager()
	var result: Dictionary = _targetingmanager().execute_action_on(action_id, target_id)
	var success: bool = result.get("success") if result.get("success") != null else false

	if success:
		action_clicked.emit(action_id, target_id)
		# Emit to EventBus for other systems
		var hub := _hub()
		if hub:
			hub.emit_signal("target_action_executed",
				_targetingmanager().get_local_player_id(),
				target_id,
				action_id,
				true
			)
	else:
		_show_action_failed(action_id)

func _flash_rate_limit_warning() -> void:
	_apply_panel_style(UIStyles.COLORS.error)
	await get_tree().create_timer(0.3).timeout
	_apply_panel_style(UIStyles.COLORS.accent_gold)

func _show_permission_denied(action_id: String) -> void:
	_status_label.text = " Permission denied"
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.error)

func _show_action_failed(action_id: String) -> void:
	_status_label.text = " Action failed"
	_status_label.add_theme_color_override("font_color", UIStyles.COLORS.caution)

## ============================================================================
## UI INTERACTION
## ============================================================================

func _toggle_sticky() -> void:
	_is_sticky = not _is_sticky
	_pin_btn.text = "Pinned" if _is_sticky else "Pin"

	var tween := UIStyles.create_accessible_tween(self, 0.2)
	if _is_sticky:
		tween.tween_property(_panel, "modulate", UIStyles.COLORS.accent_gold.lerp(Color.WHITE, 0.7), 0.2)
	else:
		tween.tween_property(_panel, "modulate", Color.WHITE, 0.2)

func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		if not _is_dragging:
			_is_dragging = true
			_drag_offset = event.position - _panel.global_position
		_panel.global_position = event.position - _drag_offset

	if event is InputEventScreenTouch and not event.pressed:
		_is_dragging = false

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_bring_to_front()
		else:
			_is_dragging = false

func _bring_to_front() -> void:
	if _panel:
		_panel.z_index = 1001

func _fade_in() -> void:
	if _fade_tween:
		_fade_tween.kill()
	_fade_tween = UIStyles.create_accessible_tween(self, 0.15)
	_panel.modulate = Color.WHITE
	_panel.modulate.a = 0.0
	_fade_tween.tween_property(_panel, "modulate:a", 1.0, 0.15)

func _fade_out() -> void:
	if _fade_tween:
		_fade_tween.kill()
	_fade_tween = UIStyles.create_accessible_tween(self, 0.15)
	_fade_tween.tween_property(_panel, "modulate:a", 0.0, 0.15)

func close_tooltip() -> void:
	_is_sticky = false
	var tm := _targetingmanager()
	if tm != null:
		tm.clear_target()
	hide()
	tooltip_closed.emit()

## True when the HUD layer with its own TargetFrame is mounted. That frame is
## the target readout; the legacy card stays hidden so two target plates never
## draw over each other at the top-centre slot (measured live at 1280x720).
func _hud_target_frame_present() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	var hud := tree.root.find_child("HudLayer", true, false)
	return hud != null and hud.find_child("TargetFrame", true, false) != null

## Pin the panel open. This used to append a SECOND copy of the whole header,
## info row, status row and action grid to the body on every call; the panel
## was already built once in _setup_ui, so pinning only refreshes it.
func open_sticky() -> void:
	if _hud_target_frame_present():
		return
	_is_sticky = true
	show()
	if _targetingmanager() != null:
		_refresh_tooltip()
