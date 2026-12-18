## BossHealthBar - Raid boss health display
## Large HP bar with boss name, phase, enrage timer, mechanics warnings
##
## LAYOUT LAW: bottom-centre, above the horde bar and the skill bar. The old
## centre-top rect (290..990, 40..240) covered the player frame, the compass
## strip, the target frame (440..840, 108..308) and the horde bar
## (460..820, 120..184); and its VBox was never anchored to the root, so the
## bar drew 298 px wide in the root's top-left corner. Anchored to the bottom
## edge this 560x140 board sits 8 px under the target frame and 8 px above
## the horde bar at 1280x720, and stays inside an 800x450 canvas too.
extends Control
class_name BossHealthBar
const UIStyles = preload("res://ui/components/ui_styles.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")

const PANEL_W: float = 560.0
const PANEL_H: float = 140.0
## Skill bar bottom inset (44) + two skill rows (116) + gap (8) + horde bar
## (88) + gap (8) = 264. 720 - 264 = 456 bottom edge; 140 tall -> top 316,
## 8 px below the target frame (which ends at 308).
const BOTTOM_INSET: float = 264.0
## Base font sizes, captured ONCE per node: scaling the CURRENT size scaled
## the previous pass (the combat log's law).
var _base_font_sizes: Dictionary = {}


## Components
var _name_label: Label
var _hp_bar: ProgressBar
var _hp_label: Label
var _phase_label: Label
var _timer_label: Label
var _enrage_timer: Timer
var _mechanics_container: VBoxContainer
var _mechanics_warning: Label
var _phase_indicators: HBoxContainer
var _mechanics_icons: HBoxContainer

## State
var _boss_id: String = ""
var _current_hp: int = 0
var _max_hp: int = 100
var _phase: int = 1
var _max_phases: int = 3
var _enrage_time: float = 0
var _enrage_remaining: float = 0
var _mechanics_active: Array = []

func _ready() -> void:
	_setup_ui()
	_setup_accessibility()
	_create_timer()
	hide()

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Boss", "The raid boss: name, health, phase and enrage timer.")
	_speak_state()


## A blind player cannot see the fill, so the accessible name carries the
## number. Every state change that moves the bar calls this.
func _speak_state() -> void:
	var who := _name_label.text if _name_label != null and _name_label.text != "" else "Boss"
	var pct := int(round(100.0 * float(_current_hp) / float(maxi(_max_hp, 1))))
	set("accessibility_name", "%s: %d percent health" % [who, pct])
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# The caller's scale is the law when it is a real number; the global setting
	# is only the fallback (the combat log's law).
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update HP bar
	if _hp_bar and is_instance_valid(_hp_bar):
		_hp_bar.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Update labels (base x scale, never the current size).
	for label in [_name_label, _hp_label, _phase_label, _timer_label, _mechanics_warning]:
		if label and is_instance_valid(label):
			_apply_scaled_font(label, "font_size", scale)

	# Update phase indicators
	if _phase_indicators:
		for child in _phase_indicators.get_children():
			if child is PanelContainer:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())


## Base size x scale, always. The base is captured on the first pass and never
## re-read from the node, so two 1.5x passes no longer draw 2.25x text.
func _apply_scaled_font(node: Control, key: String, scale: float) -> void:
	var id := node.get_instance_id()
	if not _base_font_sizes.has(id):
		var base: int = node.get_theme_font_size(key)
		if base <= 0:
			return
		_base_font_sizes[id] = base
	node.add_theme_font_size_override(key, int(round(float(_base_font_sizes[id]) * scale)))

func _setup_ui() -> void:
	name = "BossHealthBar"
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -PANEL_W * 0.5
	offset_right = PANEL_W * 0.5
	offset_bottom = -BOTTOM_INSET
	offset_top = -BOTTOM_INSET - PANEL_H
	custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Plate: the one panel factory, caption padding so the 140 px height budget
	# holds (the theme's default PanelContainer padding is two rungs larger).
	var plate := PanelContainer.new()
	plate.name = "Plate"
	plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plate.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.error, 1, "md", "sm"))
	add_child(plate)

	# Container: fills the plate, top to bottom.
	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	plate.add_child(vbox)

	# Boss name: the shared gold heading, one line, ellipsized with the full
	# name on hover (a long authored name must not widen the board).
	_name_label = Label.new()
	_name_label.name = "BossName"
	_name_label.text = "Boss Name"
	UIStyles.apply_panel_title(_name_label)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.tooltip_text = _name_label.text
	vbox.add_child(_name_label)

	# Health bar
	_hp_bar = ProgressBar.new()
	_hp_bar.name = "HPBar"
	_hp_bar.min_value = 0
	_hp_bar.max_value = 100
	_hp_bar.value = 100
	_hp_bar.custom_minimum_size.y = float(UIStyles.space("xl") + UIStyles.space("xs"))
	_hp_bar.show_percentage = false
	vbox.add_child(_hp_bar)

	# A boss bar says "this is a fight": the shape is the theme's, the red is
	# the meaning, and the trough is the one pool-bar law (a red-tinted slot, so
	# a nearly dead boss still reads as a bar).
	UIStyles.apply_pool_bar(_hp_bar, UIStyles.COLORS.error)

	# Readout row: phase pips and the phase word on the left, the percentage in
	# the middle, the enrage timer on the right.
	var info_row := HBoxContainer.new()
	info_row.name = "InfoRow"
	info_row.add_theme_constant_override("separation", UIStyles.space("xs"))
	vbox.add_child(info_row)

	# Phase progress indicators
	_phase_indicators = HBoxContainer.new()
	_phase_indicators.name = "PhaseIndicators"
	_phase_indicators.alignment = BoxContainer.ALIGNMENT_BEGIN
	_phase_indicators.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_phase_indicators.add_theme_constant_override("separation", UIStyles.space("xs"))
	info_row.add_child(_phase_indicators)

	_phase_label = Label.new()
	_phase_label.name = "PhaseLabel"
	_phase_label.text = "Phase 1 / 3"
	_phase_label.theme_type_variation = "CaptionLabel"
	_phase_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_row.add_child(_phase_label)

	var left_gap := Control.new()
	left_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(left_gap)

	_hp_label = Label.new()
	_hp_label.name = "HPLabel"
	_hp_label.text = "100%"
	_hp_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_row.add_child(_hp_label)

	var right_gap := Control.new()
	right_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(right_gap)

	_timer_label = Label.new()
	_timer_label.name = "TimerLabel"
	_timer_label.text = ""
	_timer_label.theme_type_variation = "CaptionLabel"
	_timer_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_row.add_child(_timer_label)

	# Mechanics row (hidden until a warning or icons are shown): the icons and
	# the boxed warning share ONE line, so the board stays inside its 140 px.
	_mechanics_container = VBoxContainer.new()
	_mechanics_container.name = "MechanicsContainer"
	_mechanics_container.visible = false
	_mechanics_container.add_theme_constant_override("separation", UIStyles.space("xs"))
	vbox.add_child(_mechanics_container)

	var mechanics_row := HBoxContainer.new()
	mechanics_row.name = "MechanicsRow"
	mechanics_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mechanics_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	_mechanics_container.add_child(mechanics_row)

	# Mechanics icons row (spread, stack, interrupt, dodge)
	_mechanics_icons = HBoxContainer.new()
	_mechanics_icons.name = "MechanicsIcons"
	_mechanics_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	_mechanics_icons.add_theme_constant_override("separation", UIStyles.space("xs"))
	mechanics_row.add_child(_mechanics_icons)

	_mechanics_warning = Label.new()
	_mechanics_warning.name = "MechanicsWarning"
	_mechanics_warning.text = ""
	_mechanics_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mechanics_warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_mechanics_warning()
	mechanics_row.add_child(_mechanics_warning)

## The warning's own look: label rung, warning ink, one boxed line that trims
## with an ellipsis (the full words stay on hover).
func _style_mechanics_warning() -> void:
	_mechanics_warning.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	_mechanics_warning.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	_mechanics_warning.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mechanics_warning.add_theme_stylebox_override("normal", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.warning, 1, "sm", "xs"))

func _create_timer() -> void:
	_enrage_timer = Timer.new()
	_enrage_timer.wait_time = 1.0
	_enrage_timer.timeout.connect(_on_enrage_tick)
	add_child(_enrage_timer)

func _create_mechanic_icon(mechanic_type: String, tooltip: String) -> TextureRect:
	var icon := TextureRect.new()
	icon.name = "MechanicIcon_%s" % mechanic_type.to_lower()
	UIStyles.apply_accessibility(icon, tooltip, "Boss mechanic")
	var icon_px: int = int(UIStyles.space("xl"))
	icon.custom_minimum_size = Vector2(icon_px, icon_px)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.tooltip_text = tooltip
	icon.focus_mode = Control.FOCUS_ALL
	icon.add_theme_stylebox_override("focus", UIStyles.create_focus_style())

	# Ask only for a texture that ships. The mechanics folder is not authored, so
	# a blind IconResolver.get_icon_for_path() logged a missing-resource error on
	# every icon AND answered its grey fallback, which made the meaning-colour
	# square below dead code: SPREAD, STACK, INTERRUPT and DODGE all drew the
	# same grey. Now a missing texture takes the palette's meaning colour.
	var icon_path := "res://ui/textures/mechanics/%s.png" % mechanic_type.to_lower()
	var texture: Texture2D = null
	if ResourceLoader.exists(icon_path):
		texture = IconResolver.get_icon_for_path(icon_path)
	if texture != null:
		icon.texture = texture
	else:
		# Fallback: a square in the palette's MEANING colour for the mechanic.
		var tint: Color = UIStyles.COLORS.text_secondary
		match mechanic_type.to_upper():
			"SPREAD":
				tint = UIStyles.COLORS.success
			"STACK":
				tint = UIStyles.COLORS.info
			"INTERRUPT":
				tint = UIStyles.COLORS.caution
			"DODGE":
				tint = UIStyles.COLORS.school_arcane
		var img := Image.create(icon_px, icon_px, false, Image.FORMAT_RGBA8)
		img.fill(tint)
		icon.texture = ImageTexture.create_from_image(img)

	# Add pulsing animation (respect reduce motion)
	if not UIStyles.is_reduce_motion_enabled():
		# ui-motion-exempt: looping pulse, gated on reduce motion above
		var tween := icon.create_tween()
		tween.set_loops()
		tween.tween_property(icon, "modulate:a", 0.5, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(icon, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	return icon

func set_target(target) -> void:
	if target == null:
		clear_boss()
		return

	var boss_id: String = target.entity_id if target and "entity_id" in target else ""
	var name := ""
	var max_hp := 100

	if target is Dictionary:
		name = target.get("display_name", target.get("name", "Boss"))
		max_hp = target.get("max_health", target.get("health", 100))
	else:
		if "display_name" in target:
			name = target.display_name
		elif "name" in target:
			name = target.name
		if "max_health" in target:
			max_hp = target.max_health
		elif "health" in target:
			max_hp = target.health

	set_boss(boss_id, name, max_hp)

func _on_enrage_tick() -> void:
	if _enrage_remaining > 0:
		_enrage_remaining -= 1.0
		_update_timer_display()

## Leave the tree NOW, then free: queue_free alone leaves the old pips/icons
## in the row for a frame, so the row measures both generations at once.
static func _clear_now(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
func _update_timer_display() -> void:
	if _enrage_remaining <= 0:
		_timer_label.text = ""
		_enrage_timer.stop()
		return

	var minutes := int(_enrage_remaining) / 60
	var seconds := int(_enrage_remaining) % 60
	_timer_label.text = "Enrage: %d:%02d" % [minutes, seconds]

	# Flash when low
	if _enrage_remaining < 60:
		_timer_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
	elif _enrage_remaining < 180:
		_timer_label.add_theme_color_override("font_color", UIStyles.COLORS.warning)
	else:
		_timer_label.add_theme_color_override("font_color", UIStyles.COLORS.info)

func set_boss(boss_id: String, name: String, max_hp: int, enrage_time: float = 0, max_phases: int = 3) -> void:
	_boss_id = boss_id
	_name_label.text = name
	_name_label.tooltip_text = name
	# A boss authored with 0 max health (a record that never filled the field)
	# leaves a bar whose max is 0: `update_health` guards it, `set_boss` did not.
	_max_hp = maxi(max_hp, 1)
	_current_hp = max_hp
	_enrage_time = enrage_time
	_enrage_remaining = enrage_time
	_phase = 1
	_max_phases = maxi(max_phases, 1)
	_mechanics_active.clear()
	# A new boss starts with no mechanics row: the old boss's warning must not
	# sit over the new fight until its own timer clears it.
	_clear_now(_mechanics_icons)
	_mechanics_container.visible = false
	_mechanics_warning.text = ""
	_mechanics_warning.tooltip_text = ""
	_mechanics_warning.modulate = Color.WHITE

	_hp_bar.max_value = _max_hp
	_hp_bar.value = _current_hp
	_hp_label.text = "100%"

	_phase_label.text = "Phase %d / %d" % [_phase, _max_phases]
	_build_phase_indicators()
	_update_timer_display()
	_speak_state()

	if enrage_time > 0:
		_enrage_timer.start()

	show()

func _build_phase_indicators() -> void:
	# Clear existing indicators (now, not next frame)
	_clear_now(_phase_indicators)

	# Build phase indicators based on max phases
	var pip_px: float = float(UIStyles.space("sm") + UIStyles.space("xs"))
	for i in range(_max_phases):
		var indicator := PanelContainer.new()
		indicator.custom_minimum_size = Vector2(pip_px, pip_px)
		indicator.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		var pip: Color = UIStyles.COLORS.background_dark
		if i + 1 <= _phase:
			pip = UIStyles.COLORS.accent_gold if i + 1 == _phase else UIStyles.COLORS.success
		var style := UIStyles.create_solid_style(pip, "md")

		indicator.add_theme_stylebox_override("panel", style)
		_phase_indicators.add_child(indicator)

func update_health(current: int, maximum: int) -> void:
	_current_hp = current
	_max_hp = maximum if maximum > 0 else 1

	_hp_bar.max_value = _max_hp
	_hp_bar.value = _current_hp

	var percent := int((float(_current_hp) / float(_max_hp)) * 100)
	_hp_label.text = "%d%%" % percent
	_speak_state()

	# Check for phase transitions based on health thresholds
	_check_phase_transition(percent)

func _check_phase_transition(percent: int) -> void:
	# Default phase thresholds: 75%, 50%, 25%
	var thresholds := [75, 50, 25]

	# Check if we crossed a threshold
	for i in range(thresholds.size()):
		var threshold: int = thresholds[i]
		if percent <= threshold and _phase == i + 1:
			set_phase(i + 2)
			break

func set_phase(phase: int) -> void:
	_phase = clampi(phase, 1, _max_phases)
	_phase_label.text = "Phase %d / %d" % [_phase, _max_phases]
	_build_phase_indicators()

	# Show phase change announcement
	_show_mechanics_warning("PHASE %d" % _phase, 3.0, UIStyles.COLORS.accent_gold)

	# Emit signal for phase change
	emit_signal("phase_changed", _phase)

func show_mechanics_warning(message: String, duration: float = 5.0, color: Color = UIStyles.COLORS.warning) -> void:
	_show_mechanics_warning(message, duration, color)

func _show_mechanics_warning(message: String, duration: float, color: Color) -> void:
	_mechanics_warning.text = message
	_mechanics_warning.tooltip_text = message
	_mechanics_warning.add_theme_color_override("font_color", color)
	_mechanics_warning.modulate = Color.WHITE
	_mechanics_container.visible = true

	var fade_dur: float = UIStyles.get_animation_duration(0.2)

	# Flash animation (respect reduce motion). `fade_dur` is already collapsed
	# by get_animation_duration; the interval is the warning's dwell (never a
	# negative wait on a short duration).
	# ui-motion-exempt: fade collapsed above, interval is dwell
	var tween: Tween = _mechanics_warning.create_tween()
	tween.tween_property(_mechanics_warning, "modulate:a", 1.0, fade_dur)
	tween.tween_interval(maxf(0.0, duration - fade_dur * 2.0))
	tween.tween_property(_mechanics_warning, "modulate:a", 0.0, fade_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void:
		_mechanics_container.visible = false
		_mechanics_warning.modulate = Color.WHITE
	)

func add_mechanic(mechanic_name: String, warning_text: String, duration: float = 10.0) -> void:
	_mechanics_active.append({
		"name": mechanic_name,
		"warning": warning_text,
		"time": duration,
		"start_time": Time.get_ticks_msec() / 1000.0
	})
	_show_mechanics_warning(warning_text, duration, UIStyles.COLORS.warning)

func add_mechanic_icons(mechanic_types: Array[String]) -> void:
	# Clear existing icons (now, not next frame)
	_clear_now(_mechanics_icons)

	# Add icons for each mechanic type
	for mechanic in mechanic_types:
		var tooltip := _get_mechanic_tooltip(mechanic)
		var icon := _create_mechanic_icon(mechanic, tooltip)
		_mechanics_icons.add_child(icon)

	_mechanics_container.visible = true

func _get_mechanic_tooltip(mechanic: String) -> String:
	match mechanic.to_upper():
		"SPREAD":
			return "Spread Out - Move away from other players"
		"STACK":
			return "Stack Up - Group together with your team"
		"INTERRUPT":
			return "Interruptible - Use interrupt abilities now"
		"DODGE":
			return "Dodge - Avoid incoming attack"
		_:
			return "Unknown mechanic"

func clear_boss() -> void:
	_boss_id = ""
	_enrage_timer.stop()
	_mechanics_active.clear()
	hide()

func get_boss_id() -> String:
	return _boss_id

func is_active() -> bool:
	return not _boss_id.is_empty()

signal phase_changed(phase: int)
