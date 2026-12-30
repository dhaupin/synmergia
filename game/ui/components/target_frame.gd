## TargetFrame - Target information display
## Shows HP, name, level, buffs/debuffs, cast bar, faction relation icon
extends Control
class_name TargetFrame
const UIStyles = preload("res://ui/components/ui_styles.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const ActionMenu = preload("res://ui/components/action_menu.gd")
const Entity = preload("res://core/entities/entity.gd")


## Components
var _name_label: Label
var _level_label: Label
var _hp_bar: ProgressBar
var _mp_bar: ProgressBar
var _hp_label: Label
var _mp_label: Label
var _buff_container: HBoxContainer
var _debuff_container: HBoxContainer
## The two effect rows, kept so the empty-chrome law can switch them.
var _buffs_row: HBoxContainer
var _debuffs_row: HBoxContainer
var _class_label: Label
var _guild_label: Label
var _class_icon: TextureRect
## The relation's ink is the NAME's tone (`_apply_faction_color`); there is no
## faction icon any more. Measured on a live 800x450 frame: the three shipped
## relation PNGs are the same blue-violet mark on the same dark plate
## (friendly (103,126,246) / hostile (110,127,233) / neutral (116,120,212) over
## the identical (20,22,26) backing), so at 22 px on a dark HUD a friendly guard
## and a hostile wolf both read as one blue block -- it named no relation and
## was louder than the name it sat beside.
var _cast_bar: ProgressBar
var _cast_label: Label
var _cast_container: Control
var _interruptible_indicator: TextureRect

## Target data
var _target_id: String = ""
var _target_schema_id: String = "enemy"
## Whether this target's schema wants a health readout at all. An ankh, a loot
## bag, a dwelling or a gateway authors `show_health = false`; the frame used to
## draw them as an enemy with a default 100/100 bar because it never read the
## schema. Resolved in set_target, honoured by the bar, the HP readout, the
## tooltip and the spoken label.
var _show_health: bool = true
## The schema's `show_level` switch, read the same way `show_health` is. Six of
## the eight shipped records author `show_level = false` (an ankh, a loot bag,
## a dwelling, a gateway, an NPC, the bout stone) and nothing read the field, so
## the frame drew "Lv.1" over every one of them -- a level no body owns,
## invented from `data.get("level", 1)`.
var _show_level: bool = true
## Whether this target has mana OF ITS OWN. No producer in the tree writes a
## `mana` key, and the frame defaulted to 50/50, so every enemy showed a blue
## bar and "MP: 50 / 50" that no body had. A payload (or `update_mana()`) says
## a target has mana; nothing else does.
var _show_mana: bool = false
## The health fill bands. A ProgressBar reads `fill` as a STYLEBOX, so the
## shipped `add_theme_color_override("fill", ...)` wrote a colour into a slot
## nothing reads: a target at 5 percent and a target at 100 percent both
## painted the same green. The band is chosen from the health RATIO and the
## bar is repainted only when the band changes.
const BAND_SUCCESS := "success"
const BAND_WARNING := "warning"
const BAND_ERROR := "error"


## THE HEALTH BAND LAW, one owner for the bar's fill AND the readout's ink.
## Three rungs, each a palette key: above half is healthy, above a quarter is the
## warning, and the rest is the danger. The readout used to be pinned to
## `error` at build time, so a target at FULL health announced itself in the
## danger ink while its own bar was green.
static func health_ink_key(hp: int, max_hp: int) -> String:
	if max_hp <= 0:
		return BAND_SUCCESS
	var ratio: float = float(hp) / float(max_hp)
	if ratio <= 0.25:
		return BAND_ERROR
	if ratio <= 0.5:
		return BAND_WARNING
	return BAND_SUCCESS
var _hp_band: String = ""
## The dict _update_display() last rendered -- the inspect provider reads this
## rather than rebuilding a second description of the same target.
var _target_data: Dictionary = {}
var _current_hp: int = 100
var _max_hp: int = 100
var _current_mp: int = 50
var _max_mp: int = 50
var _current_cast: float = 0.0
var _max_cast: float = 0.0
var _cast_skill_name: String = ""
var _target_effects: Dictionary = {}
var _is_interruptible: bool = false

func _ready() -> void:
	_setup_ui()
	_setup_accessibility()
	_connect_signals()
	# Inspect + secondary in both modes: hover/long-press reads the target, and
	# the panel carries the action menu a right click opens on desktop.
	TooltipManager.attach(self, _target_tooltip_data, "npc",
			{"label": "Target actions", "callable": func() -> void: _open_target_menu(get_global_rect().position)})
	SecondaryGesture.attach(self, func(_pos: Vector2) -> void: _open_target_menu(get_global_rect().position))
	hide()
	# Hidden is the resting state (nothing targeted), so the frame polls
	# nothing until it is shown. show()/hide() emit visibility_changed, so
	# this one sync covers set_target, clear_target and _on_target_cleared.
	visibility_changed.connect(_sync_visibility_process)
	_sync_visibility_process()

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Target", "Who you have targeted: name, level, health and effects.")
	_speak_state()


## The frame is the readout, so the name carries who and how hurt -- and it
## says "no target" when the frame empties, instead of leaving the last one.
func _speak_state() -> void:
	if _target_id == "":
		set("accessibility_name", "No target")
		return
	var who := _name_label.text if _name_label != null and _name_label.text != "" else "Target"
	if not _show_health:
		# Nothing to announce a percentage of: a woken ankh is not wounded.
		set("accessibility_name", "Target %s" % who)
		return
	var pct := 0
	if _hp_bar != null and _hp_bar.max_value > 0.0:
		pct = int(round(100.0 * _hp_bar.value / _hp_bar.max_value))
	set("accessibility_name", "Target %s: %d percent health" % [who, pct])
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# Update focus styles for progress bars
	for bar in [_hp_bar, _mp_bar, _cast_bar]:
		if bar and is_instance_valid(bar):
			bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Update buff/debuff containers
	for container in [_buff_container, _debuff_container]:
		if container:
			for child in container.get_children():
				if child is PanelContainer:
					child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
					var style: StyleBoxFlat = child.get_theme_stylebox("panel")
					if style:
						if high_contrast:
							style.bg_color = UIStyles.HIGH_CONTRAST_COLORS.background
							style.border_color = UIStyles.HIGH_CONTRAST_COLORS.border
						else:
							style.bg_color = UIStyles.COLORS.background_dark
							style.border_color = UIStyles.COLORS.border

	# Update text sizes from the BASE rung, never the current size: a second
	# settings pass used to compound the scale (1.3x twice drew 1.69x and the
	# name row spilled out of the 400 px frame).
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	for label in [_name_label, _level_label, _class_label, _guild_label, _cast_label, _hp_label, _mp_label]:
		_apply_scaled_font(label, "font_size", scale)


## Base size x scale, captured once on the node so a second pass cannot grow it.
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
	name = "TargetFrame"
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -200
	# The compass tape owns y 60..100 (it is always on now), so the target
	# frame starts BELOW it instead of on top of the heading numbers.
	offset_top = 108
	offset_right = 200
	offset_bottom = 308

	# Plate behind the readout: the HUD draws over a 3D world, and the name
	# ink alone on terrain was hard to read over bright ground. A top-wide
	# PanelContainer with a zero bottom offset takes its own minimum height,
	# so the plate hugs the rows and the frame's authored (440, 108) 400x200
	# rect stays exactly what the HUD layout pins.
	var plate := PanelContainer.new()
	plate.name = "Plate"
	plate.set_anchors_preset(Control.PRESET_TOP_WIDE)
	plate.offset_left = 0.0
	plate.offset_top = 0.0
	plate.offset_right = 0.0
	plate.offset_bottom = 0.0
	plate.mouse_filter = Control.MOUSE_FILTER_PASS
	plate.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "lg", "sm"))
	add_child(plate)

	# Main container
	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	plate.add_child(vbox)

	# Name and level row
	var name_row := HBoxContainer.new()
	vbox.add_child(name_row)

	# Class icon
	_class_icon = TextureRect.new()
	_class_icon.name = "ClassIcon"
	_class_icon.custom_minimum_size = Vector2(22, 22)
	_class_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_class_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_class_icon.visible = false
	name_row.add_child(_class_icon)

	_name_label = Label.new()
	_name_label.text = "No Target"
	_name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A long name trims with an ellipsis instead of pushing the level out of
	# the 400 px frame (labels report a wide minimum that no HBox can shrink).
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_row.add_child(_name_label)

	_level_label = Label.new()
	_level_label.text = ""
	_level_label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_level_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	name_row.add_child(_level_label)

	# Class and guild
	var info_row := HBoxContainer.new()
	vbox.add_child(info_row)

	_class_label = Label.new()
	_class_label.text = ""
	_class_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_class_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	info_row.add_child(_class_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(spacer)

	_guild_label = Label.new()
	_guild_label.text = ""
	_guild_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_guild_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	_guild_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_guild_label.clip_text = true
	_guild_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_row.add_child(_guild_label)

	# Health bar
	_hp_bar = ProgressBar.new()
	_hp_bar.name = "HPBar"
	_hp_bar.min_value = 0
	_hp_bar.max_value = 100
	_hp_bar.value = 100
	_hp_bar.custom_minimum_size.y = 20
	_hp_bar.show_percentage = false
	vbox.add_child(_hp_bar)

	# Mana bar (smaller)
	_mp_bar = ProgressBar.new()
	_mp_bar.name = "MPBar"
	_mp_bar.min_value = 0
	_mp_bar.max_value = 100
	_mp_bar.value = 50
	_mp_bar.custom_minimum_size.y = 12
	_mp_bar.show_percentage = false
	vbox.add_child(_mp_bar)

	# HP/MP text
	var hp_row := HBoxContainer.new()
	vbox.add_child(hp_row)

	var hp_label := Label.new()
	hp_label.name = "HPLabel"
	hp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	# The readout's ink is the health BAND, set on every update -- never a
	# standing red. A full-health target used to read `HP: 300 / 300` in the
	# danger ink because this line pinned `error` at build time.
	hp_label.add_theme_color_override("font_color",
		UIStyles.COLORS.get(health_ink_key(1, 1), UIStyles.COLORS.success))
	hp_row.add_child(hp_label)
	_hp_label = hp_label

	var mp_label := Label.new()
	mp_label.name = "MPLabel"
	mp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	mp_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	hp_row.add_child(mp_label)
	_mp_label = mp_label

	# Cast bar (hidden by default). A VBoxContainer, not a plain Control: a
	# plain Control reports 0 minimum height, so the cast rows drew on top of
	# the buff rows below them while a cast ran.
	_cast_container = VBoxContainer.new()
	_cast_container.name = "CastContainer"
	_cast_container.visible = false
	vbox.add_child(_cast_container)

	var cast_vbox := VBoxContainer.new()
	_cast_container.add_child(cast_vbox)

	var cast_header := HBoxContainer.new()
	cast_vbox.add_child(cast_header)

	_cast_label = Label.new()
	_cast_label.name = "CastLabel"
	_cast_label.text = ""
	_cast_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_cast_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_cast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cast_label.clip_text = true
	_cast_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cast_header.add_child(_cast_label)

	# Interruptible indicator
	_interruptible_indicator = TextureRect.new()
	_interruptible_indicator.name = "InterruptibleIndicator"
	_interruptible_indicator.custom_minimum_size = Vector2(16, 16)
	_interruptible_indicator.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_interruptible_indicator.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_interruptible_indicator.visible = false
	cast_header.add_child(_interruptible_indicator)

	_cast_bar = ProgressBar.new()
	_cast_bar.name = "CastBar"
	_cast_bar.min_value = 0
	_cast_bar.max_value = 100
	_cast_bar.value = 0
	_cast_bar.custom_minimum_size.y = 14
	_cast_bar.show_percentage = false
	cast_vbox.add_child(_cast_bar)

	# A pool bar carries a trough: an empty or nearly empty target must still
	# read as a bar. The trough is the one trough law (`UIStyles.bar_trough`),
	# never a grey -- this frame shipped the theme's default (0.1, 0.1, 0.1, alpha
	# 0.3), measured at 1.05:1 on the panel.
	_hp_band = BAND_SUCCESS
	_paint_health_bar()
	UIStyles.apply_pool_bar(_mp_bar, UIStyles.COLORS.info)

	# Gold is the cast: it is the one bar that reports a MOMENT, not a pool.
	UIStyles.apply_bar_styles(_cast_bar, UIStyles.COLORS.accent_gold, UIStyles.COLORS.background_dark)

	# Buffs row
	var buffs_row := HBoxContainer.new()
	buffs_row.name = "Buffs Row"
	vbox.add_child(buffs_row)
	_buffs_row = buffs_row

	var buffs_label := Label.new()
	buffs_label.text = "Buffs:"
	buffs_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	buffs_row.add_child(buffs_label)

	_buff_container = HBoxContainer.new()
	_buff_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buffs_row.add_child(_buff_container)

	# Debuffs row
	var debuffs_row := HBoxContainer.new()
	debuffs_row.name = "Debuffs Row"
	vbox.add_child(debuffs_row)
	_debuffs_row = debuffs_row

	var debuffs_label := Label.new()
	debuffs_label.text = "Debuffs:"
	debuffs_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	debuffs_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	debuffs_row.add_child(debuffs_label)

	_debuff_container = HBoxContainer.new()
	_debuff_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	debuffs_row.add_child(_debuff_container)
	# An empty frame draws no headers at all (see _apply_effect_chrome).
	_apply_effect_chrome(0, 0)

	# Mouse input
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_stylebox_override("focus", UIStyles.create_focus_style())

func _connect_signals() -> void:
	var _tree := Engine.get_main_loop() as SceneTree
	var targeting_manager := _tree.root.get_node_or_null(NodePath("TargetingManager")) if _tree and _tree.root else null
	var hub := _tree.root.get_node_or_null(NodePath("EventHub")) if _tree and _tree.root else null
	if targeting_manager:
		targeting_manager.target_acquired.connect(_on_target_acquired)
		targeting_manager.target_cleared.connect(_on_target_cleared)
		targeting_manager.target_updated.connect(_on_target_updated)
	# Effect signals live on EventHub only when provided; EntityService
	# The hub now declares entity_effect_added/removed (aura_component
	# emits snapshot dicts); the has_signal guard stays as belt-and-braces.
	if hub and hub.has_signal("entity_effect_added"):
		hub.entity_effect_added.connect(_on_effect_added)
	if hub and hub.has_signal("entity_effect_removed"):
		hub.entity_effect_removed.connect(_on_effect_removed)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			# Left click - re-target with the entity's schema type
			var input_tree := Engine.get_main_loop() as SceneTree
			var tm := input_tree.root.get_node_or_null(NodePath("TargetingManager")) if input_tree and input_tree.root else null
			if _target_id != "" and tm:
				tm.set_target(_target_id, _target_schema_id)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# Right click - show action menu. Scope note: this is the desktop
			# "right click anywhere" path and stays global; the touch long press
			# is armed on the frame itself (SecondaryGesture) so it cannot fight
			# the inspect long press every other HUD control owns.
			_open_target_menu(get_global_mouse_position())


func _open_target_menu(at: Vector2) -> void:
	if _target_id == "" or not ActionMenu:
		return
	var action_menu: ActionMenu = ActionMenu.new()
	add_child(action_menu)
	var target_data: Dictionary = _target_effects.get("target_data", {})
	var target_type: int = target_data.get("entity_type", Entity.EntityType.ENEMY)
	action_menu.show_menu(at, _target_id, target_type)
	# This door used to build a menu nobody listened to: every row (Talk,
	# Quests, Trade, Sigil Vault, Blacksmith, Attack...) closed the box and ran
	# nothing. The local body owns the whole context vocabulary, so the pick
	# goes back to it.
	if not action_menu.action_selected.is_connected(_on_context_action_selected):
		action_menu.action_selected.connect(_on_context_action_selected)


## A row picked in the right-click menu: hand it to the local body's context
## fan-out (world legs plus the social legs it forwards to the HUD).
func _on_context_action_selected(action_id: String, target_id: String) -> void:
	var pm := get_node_or_null(NodePath("/root/PlayerManager"))
	var player = pm.get_local_player() if pm != null and pm.has_method("get_local_player") else null
	if player == null or not is_instance_valid(player):
		return
	if player.has_method("handle_context_action"):
		player.call("handle_context_action", action_id, target_id)
	elif player.has_method("_on_context_action"):
		player.call("_on_context_action", action_id, target_id)


## The target's inspect data, from the dict the frame already renders. The
## provider decides NPC vs player: the same frame holds both.
func _target_tooltip_data() -> Dictionary:
	if _target_id == "":
		return {}
	var data := _target_data.duplicate()
	data["kind"] = "player" if _target_schema_id == "player" else "npc"
	data["name"] = String(data.get("name", _target_id))
	if not _show_health:
		# The schema owns this. A tooltip that carries health for a target whose
		# record says show_health = false invents the very bar the record
		# refused -- the defect this read exists to stop.
		data.erase("health")
		data.erase("max_health")
	else:
		data["health"] = _current_hp
		data["max_health"] = _max_hp
	data["description"] = _target_effects.get("target_data", {}).get("description", "")
	return data

func set_target(target) -> void:
	if target == null:
		clear_target()
		return

	var schema_id: String = _schema_id_of(target)
	_target_schema_id = schema_id
	_show_health = _schema_show_health(schema_id)
	_show_level = _schema_show_level(schema_id)

	# Identity comes from TargetInfo.id, a live entity's entity_id, or a dict.
	# The old read was `target.entity_id` only, so a TargetInfo (what
	# target_acquired emits) always resolved to "" and the frame hid itself.
	_target_id = _target_id_of(target)
	if _target_id.is_empty():
		hide()
		return

	show()
	_target_effects.clear()
	# Render immediately: acquisition used to leave the name/level/HP blank
	# until the next target_updated (which only fires when the target moves).
	_update_display(_to_display_dict(target))
	_refresh_effects()

## Which schema this target belongs to. The payload's own `schema_id` wins --
## TargetInfo has carried it since the manager started emitting it, and the
## frame used to throw it away and re-derive a guess from `entity_type` with a
## hardcoded match (PLAYER -> player, NPC -> npc, everything else -> enemy), so
## an ankh, loot, a dwelling or a gateway was drawn as an enemy. When the
## payload does not name one, ask TargetingManager, which already owns the
## entity_type -> schema map; `enemy` is only the last resort the old match
## defaulted to.
func _schema_id_of(target) -> String:
	if target is Dictionary:
		var sid := String(target.get("schema_id", ""))
		if sid != "":
			return sid
	elif "schema_id" in target:
		var sid := String(target.schema_id)
		if sid != "":
			return sid
	var et := 0
	if target is Dictionary:
		et = int(target.get("entity_type", 0))
	elif "entity_type" in target:
		et = int(target.entity_type)
	var tm := get_node_or_null("/root/TargetingManager")
	if tm != null and tm.has_method("get_schema_for_entity_type"):
		var resolved = tm.get_schema_for_entity_type(et)
		if resolved != null and String(resolved.id) != "":
			return String(resolved.id)
	return "enemy"


## The schema's own health switch. An unresolvable schema keeps the TargetSchema
## default (true) rather than guessing false: a target we cannot describe shows
## no worse than it did before.
func _schema_show_health(schema_id: String) -> bool:
	var tm := get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_schema"):
		return true
	var schema = tm.get_schema(schema_id)
	if schema == null:
		return true
	return bool(schema.show_health)


## The schema's own level switch. An unresolvable schema keeps the TargetSchema
## default (true), the same last resort `_schema_show_health` takes.
func _schema_show_level(schema_id: String) -> bool:
	var tm := get_node_or_null("/root/TargetingManager")
	if tm == null or not tm.has_method("get_schema"):
		return true
	var schema = tm.get_schema(schema_id)
	if schema == null:
		return true
	return bool(schema.show_level)


func _on_target_acquired(target) -> void:
	set_target(target)

func _on_target_updated(target) -> void:
	if target == null:
		return
	var tid: String = _target_id_of(target)
	if tid == "" or _target_id != tid:
		return
	_update_display(_to_display_dict(target))


## HudIntegrator's own update path. It called `update_target()` behind a
## `has_method` guard and the frame never had one, so that call was a silent
## no-op; the frame only ever updated through its own direct signal. One
## destination, two callers: this forwards to the same render.
func update_target(target) -> void:
	if target == null:
		return
	if _target_id == "":
		set_target(target)
		return
	_on_target_updated(target)

## Identity of a target payload: TargetInfo uses `id`, entities use `entity_id`,
## and a pre-built dict may carry either.
func _target_id_of(target) -> String:
	if target is Dictionary:
		return str(target.get("entity_id", target.get("id", "")))
	if "entity_id" in target:
		return str(target.entity_id)
	if "id" in target:
		return str(target.id)
	return ""

## Normalize any target payload (TargetInfo, live Entity/the player body node,
## or an already-built Dictionary) into the display dict _update_display reads.
## target_updated emits a TargetInfo whose node is the live entity; the frame
## used to be handed that object directly and threw "Cannot convert argument 1
## from Object to Dictionary" on every moving-target frame.
func _to_display_dict(target) -> Dictionary:
	if target is Dictionary:
		return target
	var d: Dictionary = {}
	d["entity_id"] = _target_id_of(target)
	var node = null
	if "node" in target and target.node != null and is_instance_valid(target.node):
		node = target.node
	elif target is Node:
		node = target
	if node != null:
		if "display_name" in node:
			d["name"] = str(node.display_name)
		if "level" in node:
			d["level"] = int(node.level)
		if "relation" in node:
			d["relation"] = _relation_name(int(node.relation))
		if "health_component" in node and node.health_component != null:
			d["health"] = int(node.health_component.current_health)
			d["max_health"] = int(node.health_component.max_health)
		elif "current_health" in node:
			d["health"] = int(node.current_health)
			d["max_health"] = int(node.max_health)
		if "enemy_data" in node and node.enemy_data != null:
			var et := int(node.enemy_data.enemy_type)
			if et == 1:
				d["elite_type"] = "ELITE"
			elif et >= 3:
				d["elite_type"] = "BOSS"
		if "char_class" in node and str(node.char_class) != "":
			d["class"] = str(node.char_class)
	# TargetInfo carries its own display name when no live node is attached.
	if not d.has("name") and "display_name" in target:
		d["name"] = str(target.display_name)
	return d

func _relation_name(relation: int) -> String:
	match relation:
		Entity.Relation.FRIENDLY:
			return "friendly"
		Entity.Relation.HOSTILE:
			return "hostile"
		_:
			return "neutral"

func _on_effect_added(entity_id: String, effect_data: Dictionary) -> void:
	if entity_id != _target_id:
		return
	_target_effects[effect_data.get("id", "")] = effect_data
	_refresh_effects()

func _on_effect_removed(entity_id: String, effect_id: String) -> void:
	if entity_id != _target_id:
		return
	_target_effects.erase(effect_id)
	_refresh_effects()

func _refresh_effects() -> void:
	_clear_effects(_buff_container)
	_clear_effects(_debuff_container)

	var buffs := 0
	var debuffs := 0
	for effect_id in _target_effects:
		var effect: Dictionary = _target_effects[effect_id]
		# `target_data` is the target's own render dict, parked in this map so
		# the action menu can read it (see _update_display). It is NOT an
		# effect: drawing it put one nameless icon under "Buffs:" on every
		# target that had no effects at all.
		if str(effect_id) == "target_data" or not effect.has("id"):
			continue
		var is_debuff: bool = effect.get("is_debuff", false)
		var container := _debuff_container if is_debuff else _buff_container
		_add_effect_icon(container, effect)
		if is_debuff:
			debuffs += 1
		else:
			buffs += 1
	_apply_effect_chrome(buffs, debuffs)


## NOTHING TO SHOW DRAWS NOTHING (round 79). Both headers were built once and
## left visible for every target, so a Town Guard with no effects showed a green
## "Buffs:" and a red "Debuffs:" with no icon under either -- measured in
## artifacts/play/round78/bag_after.png at x 272..320. The rule is the ONE law
## `UIStyles.show_effect_rows`, shared with the player's own effects bar.
func _apply_effect_chrome(buffs: int, debuffs: int) -> void:
	UIStyles.show_effect_rows(_buffs_row, _debuffs_row, buffs, debuffs)

func _clear_effects(container: HBoxContainer) -> void:
	for child in container.get_children():
		child.queue_free()

func _add_effect_icon(container: HBoxContainer, effect: Dictionary) -> void:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(24, 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = IconResolver.get_effect_icon_from_dict(effect)
	icon.tooltip_text = _build_effect_tooltip(effect)
	icon.mouse_filter = Control.MOUSE_FILTER_PASS
	container.add_child(icon)

	# Timer label
	var timer := Label.new()
	timer.custom_minimum_size = Vector2(24, 12)
	timer.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	timer.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	timer.name = "Timer"
	var remaining: float = effect.get("remaining", 0)
	timer.text = UIStyles.format_time_remaining(remaining)
	icon.add_child(timer)

func _build_effect_tooltip(effect: Dictionary) -> String:
	var name: String = effect.get("name", "Unknown Effect")
	var desc: String = effect.get("description", "")
	var remaining: float = effect.get("remaining", 0)
	var stack: int = effect.get("stack", 1)
	var text := "[b]%s[/b]\n" % name
	if stack > 1:
		text += "Stack: %d\n" % stack
	if remaining > 0:
		text += "Duration: %s\n" % UIStyles.format_time_remaining(remaining)
	if desc != "":
		text += "\n%s" % desc
	return text

func _on_target_cleared(_previous_target) -> void:
	_target_id = ""
	_target_effects.clear()
	_apply_effect_chrome(0, 0)
	hide()

func _update_display(data: Dictionary) -> void:
	_name_label.text = data.get("name", "Unknown")
	_apply_faction_color(data)

	# A level is drawn only when the RECORD wants one and the PAYLOAD has one.
	# "Lv.1" over a loot bag was the schema field going unread plus a default
	# standing in for data nobody sent.
	var level: int = data.get("level", 1)
	var elite_type: String = data.get("elite_type", "")
	var has_level: bool = _show_level and data.has("level")
	_level_label.visible = has_level
	if not has_level:
		_level_label.text = ""
	elif elite_type == "BOSS":
		_level_label.text = "[Boss] %d" % level
		_level_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
	elif elite_type == "ELITE":
		_level_label.text = "[Elite] %d" % level
		_level_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	else:
		_level_label.text = "Lv.%d" % level
		_level_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)

	# Class icon and label
	var char_class_name: String = data.get("class", "")
	var class_icon_path: String = data.get("class_icon", "")
	if char_class_name != "":
		_class_label.text = char_class_name
		if class_icon_path != "":
			_class_icon.texture = load(class_icon_path)
			_class_icon.visible = true
		else:
			# Try to resolve class icon from IconResolver
			var icon := IconResolver.get_icon_for_path("res://ui/textures/classes/%s.png" % char_class_name.to_lower())
			if icon:
				_class_icon.texture = icon
				_class_icon.visible = true
	else:
		_class_icon.visible = false

	_guild_label.text = data.get("guild", "")

	_target_data = data
	_current_hp = data.get("health", 100)
	_max_hp = data.get("max_health", 100)
	# Mana is present only if the payload says so. The old defaults (50 / 50)
	# invented a pool for every target in the game.
	_show_mana = data.has("mana") or data.has("max_mana")
	_current_mp = int(data.get("mana", 0))
	_max_mp = int(data.get("max_mana", 0))

	_update_bars()

	# Store target data for action menu
	_target_effects["target_data"] = data
	_speak_state()
func _update_bars() -> void:
	if _hp_bar:
		_hp_bar.visible = _show_health
		_hp_bar.max_value = _max_hp if _max_hp > 0 else 1
		_hp_bar.value = _current_hp

		# The bar's COLOUR is a band, and the band is painted as a stylebox.
		var band: String = health_ink_key(_current_hp, _max_hp)
		if band != _hp_band:
			_hp_band = band
			_paint_health_bar()

	if _mp_bar:
		_mp_bar.visible = _show_mana
		_mp_bar.max_value = _max_mp if _max_mp > 0 else 1
		_mp_bar.value = _current_mp

	# Update HP/MP labels via the stored refs. The old code walked
	# get_child(0).get_child(5) -- but index 5 is the cast container
	# (not the hp row at index 4), so the typed HBoxContainer
	# assignment threw and aborted the update on every render.
	if _hp_label:
		_hp_label.text = "HP: %d / %d" % [_current_hp, _max_hp]
		_hp_label.visible = _show_health
		# The number and the bar speak the same band, so a full bar can never
		# stand beside a danger-red readout.
		_hp_label.add_theme_color_override("font_color",
			UIStyles.COLORS.get(health_ink_key(_current_hp, _max_hp), UIStyles.COLORS.success))
	if _mp_label:
		_mp_label.visible = _show_mana
		_mp_label.text = ("  MP: %d / %d" % [_current_mp, _max_mp]) if _show_mana else ""


## Repaint the health bar for `_hp_band`, with the trough law `UIStyles` owns --
## one law for every pool bar in the game.
func _paint_health_bar() -> void:
	if _hp_bar == null:
		return
	var fill: Color = UIStyles.COLORS.get(_hp_band, UIStyles.COLORS.success)
	UIStyles.apply_pool_bar(_hp_bar, fill)

func update_health(current: int, maximum: int) -> void:
	_current_hp = current
	_max_hp = maximum
	_update_bars()

func update_mana(current: int, maximum: int) -> void:
	_current_mp = current
	_max_mp = maximum
	# A caller that pushes mana is the second way a target says it has mana.
	_show_mana = true
	_update_bars()

func clear_target() -> void:
	_target_id = ""
	_show_health = true
	_show_level = true
	_show_mana = false
	_target_effects.clear()
	_apply_effect_chrome(0, 0)
	hide()
	_speak_state()

func get_target_id() -> String:
	return _target_id


# == Faction coloring =====================================================

# Tint the name label based on the target's relation to the local player.
# hostile = red (player can attack), friendly = green, neutral = white.
# Falls back to the data's pre-baked color if relation is unknown.
func _apply_faction_color(data: Dictionary) -> void:
	if not _name_label:
		return
	var relation: String = str(data.get("relation", "")).to_lower()
	var color: Color
	match relation:
		"hostile", "enemy":
			color = UIStyles.COLORS.error
		"friendly", "ally":
			color = UIStyles.COLORS.success
		"neutral":
			color = UIStyles.COLORS.text_primary
		_:
			if data.has("color") and data["color"] is Color:
				color = data["color"]
			else:
				color = UIStyles.COLORS.text_primary
	_name_label.add_theme_color_override("font_color", color)


## == Cast Bar =============================================================

func start_cast(skill_name: String, cast_time: float, interruptible: bool = true) -> void:
	_cast_skill_name = skill_name
	_max_cast = cast_time
	_current_cast = 0.0
	_is_interruptible = interruptible
	_cast_label.text = "Casting: %s" % skill_name
	_cast_container.visible = true
	_cast_bar.max_value = cast_time
	_cast_bar.value = 0

	# Update interruptible indicator. `add_theme_color_override("modulate")`
	# wrote into a theme key nothing reads; `modulate` is the property that
	# actually colours the texture.
	if _interruptible_indicator:
		_interruptible_indicator.visible = interruptible
		if interruptible:
			_interruptible_indicator.texture = IconResolver.get_icon_for_path("res://ui/textures/icons/interruptible.png")
			_interruptible_indicator.modulate = UIStyles.COLORS.warning
		else:
			_interruptible_indicator.modulate = UIStyles.COLORS.text_disabled

func update_cast(delta: float) -> void:
	if not _cast_container.visible:
		return
	_current_cast += delta
	if _current_cast >= _max_cast:
		stop_cast()
		return
	_cast_bar.value = _current_cast
	_cast_bar.max_value = _max_cast

func stop_cast() -> void:
	_cast_container.visible = false
	_cast_skill_name = ""
	_current_cast = 0.0
	_max_cast = 0.0
	_is_interruptible = false
	if _interruptible_indicator:
		_interruptible_indicator.visible = false

func interrupt_cast() -> void:
	_cast_label.text = "Interrupted"
	# The cast bar IS a STYLEBOX, so the old `add_theme_color_override("fill")`
	# was inert (the same dead key the health bar used to carry). Repaint the
	# bar through the one bar law instead.
	UIStyles.apply_bar_styles(_cast_bar, UIStyles.COLORS.error, UIStyles.COLORS.background_dark)
	await get_tree().create_timer(0.5).timeout
	stop_cast()
	UIStyles.apply_bar_styles(_cast_bar, UIStyles.COLORS.accent_gold, UIStyles.COLORS.background_dark)


## == Effect Timer Updates =================================================

## A hidden target frame has nothing to tick: its _process only advances the
## cast bar and the effect timers of a SHOWN frame.
func _sync_visibility_process() -> void:
	set_process(visible)


func _process(delta: float) -> void:
	if not visible:
		return

	# Update cast bar
	if _cast_container.visible:
		update_cast(delta)

	# Update effect timers
	_update_effect_timers(delta)

func _update_effect_timers(delta: float) -> void:
	if _target_effects.is_empty():
		return
	# A permanent effect has no timer to tick: skip the icon scan entirely.
	var any_timed: bool = false
	for eid in _target_effects:
		var probe: Dictionary = _target_effects[eid]
		if probe.has("remaining"):
			any_timed = true
			break
	if not any_timed:
		return
	for container in [_buff_container, _debuff_container]:
		for child in container.get_children():
			if child is TextureRect:
				var timer: Label = child.get_node_or_null("Timer")
				if timer:
					# Use tooltip text to find matching effect (name is in tooltip)
					var tooltip_name: String = str(child.tooltip_text).get_slice("[b]", 1).get_slice("[/b]", 0)
					for eid in _target_effects:
						var effect: Dictionary = _target_effects[eid]
						# An effect with NO authored duration never runs out. The old
						# read took `remaining` as 0 and erased it on the first frame,
						# so a permanent effect flashed for one frame and vanished.
						if not effect.has("remaining"):
							continue
						if effect.get("name", "") == tooltip_name:
							var remaining: float = effect.get("remaining", 0) - delta
							effect.remaining = remaining
							if remaining <= 0:
								_target_effects.erase(eid)
								_refresh_effects()
								break
							var timer_words := UIStyles.format_time_remaining(remaining)
							if timer.text != timer_words:
								timer.text = timer_words
							break
