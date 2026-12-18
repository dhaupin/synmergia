## PartyFrames - Party member frames display
## Top-left vertical stack showing party members with health/mana/role/distance
extends Control
class_name PartyFrames
const UIStyles = preload("res://ui/components/ui_styles.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")
const ActionMenu = preload("res://ui/components/action_menu.gd")
const Entity = preload("res://core/entities/entity.gd")


## Max party size
const MAX_PARTY_SIZE: int = 5
## The frame box: 240 wide sits inside the HUD's 260 px top-left column, and
## the 56 px row leaves five members plus the title row inside 800x450.
const FRAME_W: float = 240.0
const FRAME_H: float = 56.0
## Interactive chips take the live glass's tap floor, never below 36 px.
const FLOOR_MIN: float = 36.0

## Party member data structure
## {
##   "player_id": String,
##   "name": String,
##   "class": String,
##   "level": int,
##   "health": int,
##   "max_health": int,
##   "mana": int,
##   "max_mana": int,
##   "role": int,  # 0=TANK, 1=HEALER, 2=DPS
##   "distance": float,
##   "is_leader": bool,
##   "ready_check": bool
## }

## Components
var _member_containers: Array[Control] = []
var _member_data: Array[Dictionary] = []
var _update_timer: Timer
var _count_label: Label

## Role constants
enum Role { TANK = 0, HEALER = 1, DPS = 2 }

func _ready() -> void:
	_setup_ui()
	_create_timer()
	_setup_accessibility()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floors):
		vp.size_changed.connect(_refresh_floors)
	hide()

## The ready-check chip and the frame rows sit on the live glass's tap floor.
func _ready_floor() -> float:
	return maxf(FLOOR_MIN, UIStyles.tap_floor())

## Re-read the floor on resize/rescale: only a real change is written, so the
## resize this triggers settles instead of looping.
func _refresh_floors() -> void:
	if not has_node("PartyContainer/TitleRow/ReadyCheckBtn"):
		return
	var btn := get_node("PartyContainer/TitleRow/ReadyCheckBtn") as Button
	var floor_h: float = _ready_floor()
	if btn != null and absf(btn.custom_minimum_size.y - floor_h) > 0.5:
		btn.custom_minimum_size.y = floor_h

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Party", "Your party members, their health and their distance from you.")
	_speak_state()


## The frames are the readout: the name carries how many are filled.
func _speak_state() -> void:
	var shown := 0
	for i in range(_member_containers.size()):
		if i < _member_data.size() and _member_containers[i] != null and _member_containers[i].visible:
			shown += 1
	set("accessibility_name", "Party: %d member%s" % [shown, "" if shown == 1 else "s"])
	if _count_label != null and is_instance_valid(_count_label):
		_count_label.text = "%d/%d" % [shown, MAX_PARTY_SIZE]

## Base size x scale, never current size x scale: the old pass read the label's
## current size on every broadcast, so a second settings pass compounded
## (1.3x twice drew 1.69x text) and its node lookups missed every nested label.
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

func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# One scale source: the caller's number when it is real, the saved setting
	# as fallback -- the same law buff_bar and combat_log follow.
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	for container in _member_containers:
		if container == null or not is_instance_valid(container):
			continue
		container.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
		for label in container.find_children("*", "Label", true, false):
			_apply_scaled_font(label as Control, "font_size", scale)
		for bar_name in ["HPBar", "MPBar"]:
			var bar: ProgressBar = container.find_child(bar_name, true, false) as ProgressBar
			if bar != null and is_instance_valid(bar):
				bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
	# Title row: the heading, the count and the ready-check chip follow too.
	if has_node("PartyContainer/TitleRow"):
		var title_row := get_node("PartyContainer/TitleRow")
		for label in title_row.find_children("*", "Label", true, false):
			_apply_scaled_font(label as Control, "font_size", scale)
		var ready_check_btn := title_row.get_node_or_null("ReadyCheckBtn") as Button
		if ready_check_btn != null and is_instance_valid(ready_check_btn):
			ready_check_btn.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
			_apply_scaled_font(ready_check_btn, "font_size", scale)

func _setup_ui() -> void:
	name = "PartyFrames"
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = 20
	offset_top = 60
	offset_right = 280
	offset_bottom = 400

	# Main container
	var vbox := VBoxContainer.new()
	vbox.name = "PartyContainer"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	add_child(vbox)

	# Title row: the gold caption heading, the filled count, then the ready check.
	var title_row := HBoxContainer.new()
	title_row.name = "TitleRow"
	title_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	vbox.add_child(title_row)

	var title_label := Label.new()
	title_label.name = "PartyTitle"
	title_label.text = "PARTY"
	title_label.theme_type_variation = "CaptionLabel"
	title_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title_label)

	_count_label = Label.new()
	_count_label.name = "PartyCount"
	_count_label.text = "0/%d" % MAX_PARTY_SIZE
	_count_label.theme_type_variation = "CaptionLabel"
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(_count_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(spacer)

	# Ready check chip: the overlay chip family at the tap floor (the old raw
	# 100x24 Button drew the stock dialog box below the finger floor).
	var ready_check_btn := Button.new()
	ready_check_btn.name = "ReadyCheckBtn"
	ready_check_btn.text = "Ready Check"
	ready_check_btn.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 5), _ready_floor())
	ready_check_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	ready_check_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	ready_check_btn.focus_mode = Control.FOCUS_ALL
	UIStyles.apply_overlay_button(ready_check_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	UIStyles.apply_accessibility(ready_check_btn, "Ready check",
		"Ask the party if everyone is ready", Control.FOCUS_ALL)
	ready_check_btn.pressed.connect(_on_ready_check_pressed)
	title_row.add_child(ready_check_btn)

	# Member frames
	for i in range(MAX_PARTY_SIZE):
		var member_frame := _create_member_frame(i)
		_member_containers.append(member_frame)
		vbox.add_child(member_frame)
		member_frame.visible = false

func _create_member_frame(index: int) -> Control:
	var frame := PanelContainer.new()
	frame.name = "MemberFrame_%d" % index
	# Inspect + secondary, both modes, armed once: hover/long-press reads the
	# member, and the panel carries the action menu a right click opens. A held
	# finger must not fire a menu that can kick somebody, so the menu is a
	# button in the panel rather than the hold gesture (see SecondaryGesture).
	var member_of := func() -> Dictionary:
		return _member_data[index] if index < _member_data.size() else {}
	TooltipManager.attach(frame, func() -> Dictionary: return _player_tooltip_data(member_of.call()),
			"player",
			{"label": "Party actions", "callable": func() -> void:
				_open_member_menu(frame, String(frame.get_meta("player_id", "")))})
	SecondaryGesture.attach(frame, func(_pos: Vector2) -> void:
		_open_member_menu(frame, String(frame.get_meta("player_id", ""))))
	frame.custom_minimum_size = Vector2(FRAME_W, FRAME_H)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.focus_mode = Control.FOCUS_ALL
	frame.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))

	# Add focus style
	frame.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, false))

	# Named explicitly: a Node.new() child is auto-renamed "@HBoxContainer@N",
	# so the old "HBoxContainer/..." lookups in _update_member_frame missed
	# every widget and the rows kept their build-time defaults ("Player",
	# "Lv.1", 100/100) for the whole session.
	var hbox := HBoxContainer.new()
	hbox.name = "HBoxContainer"
	hbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	frame.add_child(hbox)

	# Class icon
	var class_icon := TextureRect.new()
	class_icon.name = "ClassIcon"
	class_icon.custom_minimum_size = Vector2(32, 32)
	class_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	class_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	class_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	class_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(class_icon)

	# Role icon
	var role_icon := TextureRect.new()
	role_icon.name = "RoleIcon"
	role_icon.custom_minimum_size = Vector2(20, 20)
	role_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	role_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	role_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	role_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(role_icon)

	# Info column (name row, health row with readout, mana bar)
	var info_vbox := VBoxContainer.new()
	info_vbox.name = "InfoColumn"
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	hbox.add_child(info_vbox)

	var name_row := HBoxContainer.new()
	name_row.name = "NameRow"
	name_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	info_vbox.add_child(name_row)

	# The name takes the row's spare width and elides: a long name used to push
	# the frame wider than its 240 px column and over the HUD. The full name is
	# in the frame's tooltip and its spoken name.
	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = "Player"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(name_label)

	var level_label := Label.new()
	level_label.name = "LevelLabel"
	level_label.text = "Lv 1"
	level_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	level_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(level_label)

	var distance_label := Label.new()
	distance_label.name = "DistanceLabel"
	distance_label.text = ""
	distance_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	distance_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
	distance_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	distance_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(distance_label)

	# Leader marker: the word, not "[LEADER]" -- eight bracketed capitals stole
	# the name's room in a 240 px frame.
	var leader_icon := Label.new()
	leader_icon.name = "LeaderIcon"
	leader_icon.text = ""
	leader_icon.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	leader_icon.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	leader_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	leader_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(leader_icon)

	# Ready check status
	var ready_icon := Label.new()
	ready_icon.name = "ReadyIcon"
	ready_icon.text = ""
	ready_icon.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	ready_icon.add_theme_color_override("font_color", UIStyles.COLORS.success)
	ready_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ready_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(ready_icon)

	# State word: Dead / Offline. Empty while the member is up and online.
	var state_label := Label.new()
	state_label.name = "StateLabel"
	state_label.text = ""
	state_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	state_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
	state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(state_label)

	# Health row: the bar expands and the numeric readout keeps its column.
	# The readout is named HPLabel so the HUD's show_health_bars gate hides it
	# with its bar (hud_layer HEALTH_BAR_NODES).
	var hp_row := HBoxContainer.new()
	hp_row.name = "HPRow"
	hp_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	info_vbox.add_child(hp_row)

	var hp_bar := ProgressBar.new()
	hp_bar.name = "HPBar"
	hp_bar.min_value = 0
	hp_bar.max_value = 100
	hp_bar.value = 100
	hp_bar.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 4), UIStyles.space("sm") + 2)
	hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_bar.show_percentage = false
	hp_bar.focus_mode = Control.FOCUS_ALL
	hp_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style(2, false))
	UIStyles.apply_pool_bar(hp_bar, UIStyles.COLORS.success)
	hp_row.add_child(hp_bar)

	var hp_label := Label.new()
	hp_label.name = "HPLabel"
	hp_label.text = ""
	hp_label.custom_minimum_size.x = float(UIStyles.space("xl") * 2 + UIStyles.space("sm"))
	hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hp_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	hp_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_row.add_child(hp_label)

	# Mana bar
	var mp_bar := ProgressBar.new()
	mp_bar.name = "MPBar"
	mp_bar.min_value = 0
	mp_bar.max_value = 100
	mp_bar.value = 100
	mp_bar.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 4), UIStyles.space("xs") + 2)
	mp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mp_bar.show_percentage = false
	UIStyles.apply_pool_bar(mp_bar, UIStyles.COLORS.info)
	mp_bar.focus_mode = Control.FOCUS_ALL
	mp_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style(2, false))
	info_vbox.add_child(mp_bar)

	# Mouse input: the frame itself takes the click (its children ignore it).
	frame.mouse_filter = Control.MOUSE_FILTER_PASS

	return frame

func _create_timer() -> void:
	_update_timer = Timer.new()
	_update_timer.wait_time = 0.5
	_update_timer.timeout.connect(_on_update_timer)
	_update_timer.autostart = true
	add_child(_update_timer)

func _on_update_timer() -> void:
	if not visible:
		return
	_update_all_frames()

## The column is only as tall as the rows it shows. HudLayout docks the combat
## log under this rect, so a column fixed at the 5-row height left a two-member
## party with a 200 px hole between its cards and the docked log. The title
## row keeps the tap floor as its floor so an empty column is still a band.
func _fit_column() -> void:
	var box := get_node_or_null("PartyContainer") as Control
	if box == null:
		return
	var h: float = maxf(box.get_combined_minimum_size().y, _ready_floor())
	if absf(size.y - h) > 0.5:
		size = Vector2(size.x, h)

func _update_all_frames() -> void:
	for i in range(_member_containers.size()):
		if i < _member_data.size():
			_update_member_frame(i, _member_data[i])
		else:
			_member_containers[i].visible = false
	# After the rows: the spoken count and the title count follow what is
	# actually visible. Before the rows, a freshly pushed member was counted
	# only on the next 0.5 s tick (the title read 0/5 while three rows showed).
	_speak_state()
	_fit_column()

func _update_member_frame(index: int, data: Dictionary) -> void:
	var frame := _member_containers[index]
	if not frame:
		return

	frame.visible = true

	# Named widgets live under the HBox built in _create_member_frame();
	# get_node_or_null so a rebuilt/foreign frame never crashes the
	# update tick (missing pieces are just skipped).
	var class_icon := frame.get_node_or_null("HBoxContainer/ClassIcon") as TextureRect
	var role_icon := frame.get_node_or_null("HBoxContainer/RoleIcon") as TextureRect
	var info_vbox: VBoxContainer = frame.get_node_or_null("HBoxContainer/InfoColumn") as VBoxContainer
	if info_vbox == null:
		var hbox: Node = frame.get_node_or_null("HBoxContainer")
		if hbox != null:
			for child in hbox.get_children():
				if child is VBoxContainer:
					info_vbox = child
					break
	var name_label: Label = info_vbox.get_node_or_null("NameRow/NameLabel") as Label if info_vbox != null else null
	var level_label: Label = info_vbox.get_node_or_null("NameRow/LevelLabel") as Label if info_vbox != null else null
	var distance_label: Label = info_vbox.get_node_or_null("NameRow/DistanceLabel") as Label if info_vbox != null else null
	var leader_icon: Label = info_vbox.get_node_or_null("NameRow/LeaderIcon") as Label if info_vbox != null else null
	var ready_icon: Label = info_vbox.get_node_or_null("NameRow/ReadyIcon") as Label if info_vbox != null else null
	var state_label: Label = info_vbox.get_node_or_null("NameRow/StateLabel") as Label if info_vbox != null else null
	var hp_bar: ProgressBar = info_vbox.get_node_or_null("HPRow/HPBar") as ProgressBar if info_vbox != null else null
	var hp_label: Label = info_vbox.get_node_or_null("HPRow/HPLabel") as Label if info_vbox != null else null
	var mp_bar: ProgressBar = info_vbox.get_node_or_null("MPBar") as ProgressBar if info_vbox != null else null

	var member_name: String = str(data.get("name", "Unknown"))
	var level_num: int = int(data.get("level", 1))
	var current_hp: int = int(data.get("health", 100))
	var max_hp: int = int(data.get("max_health", 100))
	var current_mp: int = int(data.get("mana", 100))
	var max_mp: int = int(data.get("max_mana", 100))
	var role: int = int(data.get("role", Role.DPS))
	var role_word: String = _role_word(role)
	var dead: bool = max_hp > 0 and current_hp <= 0
	var offline: bool = data.has("online") and not bool(data.get("online", true))

	# Name and level. A dead member's name wears the error ink, an offline one
	# the disabled ink; both mute the whole frame below.
	if name_label:
		name_label.text = member_name
		var name_ink: Color = UIStyles.COLORS.text_primary
		if dead:
			name_ink = UIStyles.COLORS.error
		elif offline:
			name_ink = UIStyles.COLORS.text_disabled
		name_label.add_theme_color_override("font_color", name_ink)
	if level_label:
		level_label.text = "Lv %d" % level_num

	# Distance: amber and muted past 40m (out of range).
	var dimmed: bool = offline
	if distance_label:
		var distance: float = float(data.get("distance", 0.0))
		if distance > 0:
			distance_label.text = "%.1fm" % distance
			if distance > 40.0:
				distance_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
				dimmed = true
			else:
				distance_label.add_theme_color_override("font_color", UIStyles.COLORS.info)
		else:
			distance_label.text = ""
	frame.modulate = UIStyles.COLORS.dim if dimmed else Color.WHITE

	# Class icon
	if class_icon:
		var class_name_str: String = str(data.get("class", "")).to_lower().replace(" ", "_")
		if class_name_str != "":
			var icon_path := "res://ui/textures/classes/%s.png" % class_name_str
			# Only ask for a texture that ships: the class list is authored data
			# and most classes share the default badge, so a blind load logged a
			# missing-resource error on every row. The fallback badge draws.
			if not ResourceLoader.exists(icon_path):
				icon_path = "res://ui/textures/classes/default.png"
			var texture := IconResolver.get_icon_for_path(icon_path)
			class_icon.texture = texture
		else:
			class_icon.texture = null

	# Role icon
	if role_icon:
		role_icon.texture = _get_role_icon(role)

	# Leader and ready markers: one word each, empty when not set, so they
	# give the name its room back ("Leader", "Ready" instead of "[LEADER]").
	if leader_icon:
		leader_icon.text = "Leader" if bool(data.get("is_leader", false)) else ""
	if ready_icon:
		ready_icon.text = "Ready" if bool(data.get("ready_check", false)) else ""

	# State word: Dead / Offline, empty while up and online.
	if state_label:
		if dead:
			state_label.text = "Dead"
			state_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
		elif offline:
			state_label.text = "Offline"
			state_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		else:
			state_label.text = ""

	# Health bar
	if hp_bar:
		hp_bar.max_value = max_hp if max_hp > 0 else 1
		hp_bar.value = current_hp

		var hp_percent: float = 0.0
		if max_hp > 0:
			hp_percent = float(current_hp) / float(max_hp)

		# Low health flash (<30%). A looping pulse cannot be "skipped" -- speeding
		# it up only spins it -- so reduce motion never starts it.
		if hp_percent < 0.3 and hp_percent > 0 and not UIStyles.is_reduce_motion_enabled():
			# Pulse animation
			if not hp_bar.has_meta("pulsing"):
				hp_bar.set_meta("pulsing", true)
				# ui-motion-exempt: looping pulse, gated on reduce motion above
				var tween := hp_bar.create_tween()
				tween.set_loops()
				tween.tween_property(hp_bar, "modulate:a", 0.3, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				tween.tween_property(hp_bar, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		else:
			hp_bar.modulate = Color.WHITE
			hp_bar.remove_meta("pulsing")

		# HP bar color based on percentage
		var hp_fill_style: StyleBoxFlat = hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if hp_fill_style:
			if hp_percent > 0.5:
				hp_fill_style.bg_color = UIStyles.COLORS.success
			elif hp_percent > 0.25:
				hp_fill_style.bg_color = UIStyles.COLORS.warning
			else:
				hp_fill_style.bg_color = UIStyles.COLORS.error
		UIStyles.apply_accessibility(hp_bar, "%s health" % member_name,
			"%d of %d health" % [current_hp, max_hp], Control.FOCUS_ALL)
	if hp_label:
		hp_label.text = "%d/%d" % [current_hp, max_hp]

	# Mana bar
	if mp_bar:
		mp_bar.max_value = max_mp if max_mp > 0 else 1
		mp_bar.value = current_mp
		UIStyles.apply_accessibility(mp_bar, "%s mana" % member_name,
			"%d of %d mana" % [current_mp, max_mp], Control.FOCUS_ALL)

	# Store data for click handling, and speak the whole row: each frame is a
	# focus stop, and a focus stop with no name is a silent stop.
	frame.set_meta("player_id", data.get("player_id", ""))
	var spoken: Array[String] = ["%s, %s, level %d" % [member_name, role_word, level_num]]
	if dead:
		spoken.append("dead")
	elif offline:
		spoken.append("offline")
	spoken.append("%d of %d health" % [current_hp, max_hp])
	UIStyles.apply_accessibility(frame, ", ".join(spoken), "Party member", Control.FOCUS_ALL)
	if not frame.gui_input.is_connected(_on_member_gui_input):
		frame.gui_input.connect(_on_member_gui_input.bind(frame))

## The role as a word: the frame's spoken name and its tooltip. The icon alone
## named nothing.
func _role_word(role: int) -> String:
	match role:
		Role.TANK:
			return "Tank"
		Role.HEALER:
			return "Healer"
		_:
			return "DPS"

func _get_role_icon(role: int) -> Texture2D:
	var icon_path := ""
	match role:
		Role.TANK:
			icon_path = "res://ui/textures/icons/role_tank.png"
		Role.HEALER:
			icon_path = "res://ui/textures/icons/role_healer.png"
		Role.DPS:
			icon_path = "res://ui/textures/icons/role_dps.png"
		_:
			icon_path = "res://ui/textures/icons/role_dps.png"

	var texture := IconResolver.get_icon_for_path(icon_path)
	if not texture:
		# Fallback: create simple colored square
		var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
		# Palette inks, not hand-mixed colours: info = shield, success = cross,
		# error = sword, the same inks the HUD uses for those meanings.
		match role:
			Role.TANK:
				img.fill(UIStyles.COLORS.info)
			Role.HEALER:
				img.fill(UIStyles.COLORS.success)
			Role.DPS:
				img.fill(UIStyles.COLORS.error)
		texture = ImageTexture.create_from_image(img)
	return texture

func _on_member_gui_input(frame: Control, event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			# Left click - target the party member
			var player_id: String = frame.get_meta("player_id", "")
			if player_id != "" and TargetingManager:
				TargetingManager.set_target(player_id, "player")
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# Right click - show action menu (SecondaryGesture routes the touch
			# long press to the same handler; this branch is the mouse's).
			_open_member_menu(frame, String(frame.get_meta("player_id", "")))


func _open_member_menu(frame: Control, player_id: String) -> void:
	if player_id == "" or not ActionMenu:
		return
	var action_menu: ActionMenu = ActionMenu.new()
	add_child(action_menu)
	var at := frame.get_global_rect().position if frame != null and is_instance_valid(frame) \
			else get_global_mouse_position()
	action_menu.show_menu(at, player_id, Entity.EntityType.PLAYER)


## The member's tooltip, from the same data the frame renders (one source).
func _player_tooltip_data(member: Dictionary) -> Dictionary:
	if member.is_empty():
		return {}
	# One line that carries what the 240 px row cannot: role word, distance and
	# the dead/offline state. The name, class and health are their own fields.
	var desc_parts: Array[String] = ["Party member", _role_word(int(member.get("role", Role.DPS)))]
	var distance: float = float(member.get("distance", 0.0))
	if distance > 0.0:
		desc_parts.append("%.1fm away" % distance)
	if bool(member.get("is_leader", false)):
		desc_parts.append("leader")
	if int(member.get("max_health", 0)) > 0 and int(member.get("health", 0)) <= 0:
		desc_parts.append("dead")
	elif member.has("online") and not bool(member.get("online", true)):
		desc_parts.append("offline")
	return {
		"name": String(member.get("name", "Party member")),
		"level": int(member.get("level", 1)),
		"class": String(member.get("class", "Adventurer")),
		"guild": String(member.get("guild", "")),
		"health": int(member.get("health", 0)),
		"max_health": int(member.get("max_health", 0)),
		"description": ", ".join(desc_parts),
	}

func _on_ready_check_pressed() -> void:
	# PartyService has no start_ready_check(); the bare call raised
	# 'Nonexistent function' on every click. Guard it until the ready-check
	# feature lands (tracked separately) so the button cannot crash the HUD.
	if PartyService and PartyService.has_method("start_ready_check"):
		PartyService.start_ready_check()

func update_party(party_members: Array) -> void:
	# Untyped parameter: scene-tree callers (HUD integrator, PartyService
	# bridges, probes) pass plain arrays; re-type locally so older
	# Godot 4.x Array/Array[Dictionary] mixed callers all still bind.
	var typed_members: Array[Dictionary] = []
	for m in party_members:
		if m is Dictionary:
			typed_members.append(m)
	_member_data = typed_members
	_update_all_frames()

	if _member_data.size() > 0:
		show()
	else:
		hide()

func update_member(player_id: String, data: Dictionary) -> void:
	for i in range(_member_data.size()):
		if _member_data[i].get("player_id", "") == player_id:
			_member_data[i] = data
			_update_member_frame(i, data)
			return
	# Add new member if not found
	if _member_data.size() < MAX_PARTY_SIZE:
		_member_data.append(data)
		_update_all_frames()

func remove_member(player_id: String) -> void:
	for i in range(_member_data.size()):
		if _member_data[i].get("player_id", "") == player_id:
			_member_data.remove_at(i)
			_update_all_frames()
			return

func set_ready_status(player_id: String, ready: bool) -> void:
	for i in range(_member_data.size()):
		if _member_data[i].get("player_id", "") == player_id:
			_member_data[i].ready_check = ready
			_update_member_frame(i, _member_data[i])
			return

func get_member_count() -> int:
	return _member_data.size()
