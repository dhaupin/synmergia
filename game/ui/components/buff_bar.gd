## BuffBar - Active effects display
## Shows buffs/debuffs with duration timers
extends Control
class_name BuffBar
const UIStyles = preload("res://ui/components/ui_styles.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")


## Buff types
enum BuffType { BUFF, DEBUFF }

## Effect categories for filtering
enum EffectCategory {
	ALL = -1,
	MAGIC = 0,
	PHYSICAL = 1,
	POISON = 2,
	DISEASE = 3,
	CURSE = 4
}

## Max visible buffs/debuffs per row
const MAX_BUFFS: int = 16
const MAX_DEBUFFS: int = 16

var _buffs: Array = []
var _debuffs: Array = []
var _timer: Timer

## Filter state
var _show_only_player_cast: bool = false
var _filter_category: int = EffectCategory.ALL

## UI Components
var _surface: PanelContainer
var _buff_container: HBoxContainer
var _debuff_container: HBoxContainer
var _filter_bar: HBoxContainer
var _buffs_row: PanelContainer
var _debuffs_row: PanelContainer
var _buffs_caption: Label
var _debuffs_caption: Label

signal buff_added(buff_id: String)
signal buff_removed(buff_id: String)
signal filter_changed(category: int, player_only: bool)

func _ready() -> void:
	_setup_ui()
	_create_timer()
	_setup_accessibility()

func _setup_accessibility() -> void:
	UIStyles.apply_accessibility(self, "Effects", "Your active buffs and debuffs, with their remaining time.")
	_speak_state()


## The icons are the readout: name the counts the filter actually shows, so
## the name and the row can never disagree.
func _speak_state() -> void:
	var shown_buffs := 0
	for b in _buffs:
		if _should_show_effect(b):
			shown_buffs += 1
	var shown_debuffs := 0
	for d in _debuffs:
		if _should_show_effect(d):
			shown_debuffs += 1
	set("accessibility_name", "Effects: %d buff%s, %d debuff%s" % [
		shown_buffs, "" if shown_buffs == 1 else "s", shown_debuffs, "" if shown_debuffs == 1 else "s"])
func update_accessibility_settings(high_contrast: bool, text_scale: float, reduce_motion: bool) -> void:
	# One scale source: the caller's number when it is real, the saved setting
	# as fallback -- the same law combat_log and menu_bar follow.
	var scale: float = float(text_scale) if float(text_scale) > 0.0 else float(UIStyles.get_text_scale())
	# Update focus styles for filter buttons
	if _filter_bar:
		for child in _filter_bar.get_children():
			if child is Button:
				child.add_theme_stylebox_override("focus", UIStyles.create_focus_style())
				_apply_scaled_font(child as Control, "font_size", scale)

	# Icons are TextureRects with Label children (Timer, StackLabel); the old
	# PanelContainer loop matched nothing.
	for container in [_buff_container, _debuff_container]:
		if container:
			for child in container.get_children():
				for label_name in ["Timer", "StackLabel"]:
					var label: Label = child.get_node_or_null(label_name)
					if label:
						_apply_scaled_font(label, "font_size", scale)


## Base size x scale, never current size x scale: a second settings pass
## used to compound (a 1.3x pass run twice drew 1.69x text).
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
	name = "BuffBar"
	# Placement authority is the host scene (hud_layer.tscn anchors the
	# widget top-right at y230..290 under the QuickAccessBar). This widget
	# used to re-anchor itself top-right at y60..140 -- exactly over the
	# Minimap -- so on the globe the minimap's layer toggles (P N E Q * $ W)
	# rendered UNDER a pile of buff filter chrome (feedback #4). Only
	# self-place when nothing anchored us yet (standalone/code use): the
	# scene root is a CanvasLayer, so parent-type checks do not work here.
	var placed: bool = anchor_left != 0.0 or anchor_top != 0.0 or anchor_right != 0.0
	if not placed:
		set_anchors_preset(Control.PRESET_TOP_RIGHT)
		offset_left = -380
		offset_top = 60
		offset_right = -200
		offset_bottom = 188

	# A plate behind the rows. The widget used to be a bare Control with a
	# stylebox "background" set on its HBoxContainers -- and an HBoxContainer
	# is not a Panel, so it draws no stylebox at all: the buff bar never
	# painted its background or the green/red row outlines. A PanelContainer
	# DOES draw its `panel` box; it is sized to its content in _fit_surface()
	# and hidden while there is nothing to show (the empty law below).
	_surface = PanelContainer.new()
	_surface.name = "Surface"
	add_child(_surface)
	_surface.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "lg", "sm"))

	# Main container inside the plate.
	var vbox := VBoxContainer.new()
	vbox.name = "Box"
	vbox.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	_surface.add_child(vbox)

	# Filter bar
	_filter_bar = HBoxContainer.new()
	_filter_bar.name = "Filter Bar"
	_filter_bar.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(_filter_bar)

	# "Player Only" toggle
	var player_only_btn := Button.new()
	player_only_btn.name = "PlayerOnlyBtn"
	player_only_btn.text = "Mine"
	player_only_btn.toggle_mode = true
	player_only_btn.button_pressed = _show_only_player_cast
	player_only_btn.custom_minimum_size = Vector2(60, 20)
	player_only_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	player_only_btn.tooltip_text = "Show only player-cast effects"
	UIStyles.apply_accessibility(player_only_btn, "Only my buffs", "Show only effects you cast", Control.FOCUS_ALL)
	player_only_btn.focus_mode = Control.FOCUS_ALL
	# A filter chip drawn over the world: the same overlay chip the menu bar
	# and the minimap toggles wear, so ON fills with the accent instead of
	# looking like a stock dialog button.
	player_only_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	player_only_btn.add_theme_color_override("font_focus_color", UIStyles.COLORS.accent_gold)
	UIStyles.apply_overlay_button(player_only_btn, UIStyles.COLORS.accent_gold, 1, "sm", "xs")
	player_only_btn.toggled.connect(_on_player_only_toggled)
	_filter_bar.add_child(player_only_btn)

	# Category filter dropdown
	var category_btn := Button.new()
	category_btn.name = "CategoryBtn"
	category_btn.text = "All"
	category_btn.custom_minimum_size = Vector2(80, 20)
	category_btn.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	category_btn.tooltip_text = "Filter by effect type"
	UIStyles.apply_accessibility(category_btn, "Buff category filter", "Filter buffs by effect type", Control.FOCUS_ALL)
	category_btn.focus_mode = Control.FOCUS_ALL
	category_btn.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	category_btn.add_theme_color_override("font_focus_color", UIStyles.COLORS.accent_gold)
	UIStyles.apply_overlay_button(category_btn, UIStyles.COLORS.border, 1, "sm", "xs")
	_filter_bar.add_child(category_btn)

	var category_menu := PopupMenu.new()
	category_menu.name = "CategoryMenu"
	category_menu.add_item("All Types", EffectCategory.ALL)
	category_menu.add_item("Magic", EffectCategory.MAGIC)
	category_menu.add_item("Physical", EffectCategory.PHYSICAL)
	category_menu.add_item("Poison", EffectCategory.POISON)
	category_menu.add_item("Disease", EffectCategory.DISEASE)
	category_menu.add_item("Curse", EffectCategory.CURSE)
	category_menu.id_pressed.connect(_on_category_selected)
	category_btn.pressed.connect(func(): category_menu.popup_())
	add_child(category_menu)

	# Buffs row (green outline). The outline lives on the PanelContainer: an
	# HBoxContainer is not a Panel and never draws its stylebox.
	var buffs_row := PanelContainer.new()
	buffs_row.name = "Buffs Row"
	buffs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buffs_row.add_theme_stylebox_override("panel", UIStyles.create_outline_style(
		UIStyles.COLORS.success, 1, "sm", "xs"))
	vbox.add_child(buffs_row)
	_buffs_row = buffs_row
	var buffs_inner := HBoxContainer.new()
	buffs_inner.name = "Row"
	buffs_inner.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	buffs_row.add_child(buffs_inner)

	var buffs_label := Label.new()
	buffs_label.text = "Buffs:"
	buffs_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	buffs_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	buffs_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
	buffs_inner.add_child(buffs_label)
	_buffs_caption = buffs_label

	_buff_container = HBoxContainer.new()
	_buff_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buff_container.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	buffs_inner.add_child(_buff_container)

	# Debuffs row (red outline)
	var debuffs_row := PanelContainer.new()
	debuffs_row.name = "Debuffs Row"
	debuffs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	debuffs_row.add_theme_stylebox_override("panel", UIStyles.create_outline_style(
		UIStyles.COLORS.error, 1, "sm", "xs"))
	vbox.add_child(debuffs_row)
	_debuffs_row = debuffs_row
	var debuffs_inner := HBoxContainer.new()
	debuffs_inner.name = "Row"
	debuffs_inner.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	debuffs_row.add_child(debuffs_inner)

	var debuffs_label := Label.new()
	debuffs_label.text = "Debuffs:"
	debuffs_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	debuffs_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	debuffs_label.add_theme_color_override("font_color", UIStyles.COLORS.error)
	debuffs_inner.add_child(debuffs_label)
	_debuffs_caption = debuffs_label

	_debuff_container = HBoxContainer.new()
	_debuff_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_debuff_container.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	debuffs_inner.add_child(_debuff_container)
	resized.connect(_fit_surface)
	_apply_empty_law()

## The plate is as tall as the rows it carries. The scene reserves a two-row
## band so the HUD layout keeps the widget clear of the map, but one row must
## not paint an empty box below itself. Width is the widget's own rect.
func _fit_surface() -> void:
	if _surface == null or not is_instance_valid(_surface):
		return
	var w: float = size.x
	if w <= 1.0:
		w = 180.0
	var h: float = _surface.get_combined_minimum_size().y
	_surface.position = Vector2.ZERO
	_surface.size = Vector2(maxf(w, 1.0), maxf(h, 1.0))

## NOTHING TO SHOW DRAWS NOTHING (round 78). The filter chips and the
## "Buffs:"/"Debuffs:" headers were built once and left visible forever, so a
## fresh hero saw a green "Buffs:" and a red "Debuffs:" with no icon under
## either, and two filter chips ("Mine", "All") explaining a list that was
## empty -- measured in artifacts/play/round77/01_hud.png at x 272..320,
## y 34..48. Each row now follows its own count, and the filter bar follows
## the pair: a filter for effects you do not have is noise, not a control.
func _apply_empty_law() -> void:
	var shown := _shown_counts()
	# The rule is `UIStyles.show_effect_rows`: the target frame draws the same
	# two headers and follows the same law.
	UIStyles.show_effect_rows(_buffs_row, _debuffs_row, shown.x, shown.y, _filter_bar)
	var any: bool = shown.x + shown.y > 0
	if _surface != null and is_instance_valid(_surface):
		_surface.visible = any
		if any:
			_fit_surface()
			_fit_surface.call_deferred()

## The counts the filter actually shows, as one read (x = buffs, y = debuffs).
func _shown_counts() -> Vector2i:
	var buffs := 0
	for b in _buffs:
		if _should_show_effect(b):
			buffs += 1
	var debuffs := 0
	for d in _debuffs:
		if _should_show_effect(d):
			debuffs += 1
	return Vector2i(buffs, debuffs)

func _create_timer() -> void:
	_timer = Timer.new()
	_timer.wait_time = 0.5
	_timer.timeout.connect(_on_timer_tick)
	add_child(_timer)
	_timer.start()

func _on_timer_tick() -> void:
	_update_buffs()
	_update_debuffs()
	_apply_empty_law()

func _on_player_only_toggled(pressed: bool) -> void:
	_show_only_player_cast = pressed
	_refresh_display()
	filter_changed.emit(_filter_category, _show_only_player_cast)

func _on_category_selected(id: int) -> void:
	_filter_category = id
	var category_btn: Button = _filter_bar.get_node("CategoryBtn")
	var names := ["All", "Magic", "Physical", "Poison", "Disease", "Curse"]
	if id >= 0 and id < names.size():
		category_btn.text = names[id]
	_refresh_display()
	filter_changed.emit(_filter_category, _show_only_player_cast)

func _should_show_effect(effect: Dictionary) -> bool:
	# Check player-only filter
	if _show_only_player_cast:
		var is_player_cast: bool = effect.get("is_player_cast", false)
		if not is_player_cast:
			return false

	# Check category filter
	if _filter_category != EffectCategory.ALL:
		var effect_category: int = effect.get("category", EffectCategory.MAGIC)
		if effect_category != _filter_category:
			return false

	return true

func _refresh_display() -> void:
	_fill_row(_buff_container, _buffs, false)
	_fill_row(_debuff_container, _debuffs, true)
	_apply_empty_law()
	_speak_state()


## One icon row, bounded by the widget's own width. The row used to grow to
## the full buff count (6 icons = 232 px inside a 180 px strip), so it ran
## right into the minimap column. Icons past the row's share collapse into a
## "+N" label whose tooltip names them; the counts still speak every effect.
func _fill_row(container: HBoxContainer, effects: Array, is_debuff: bool) -> void:
	if container == null:
		return
	_clear_effects(container)
	var wanted: Array = []
	for effect in effects:
		if _should_show_effect(effect):
			wanted.append(effect)
	var cap: int = _row_capacity(container, is_debuff)
	var total: int = wanted.size()
	var shown: int = mini(total, cap)
	if total > cap:
		shown = mini(total, maxi(1, cap - 1))
	for i in range(shown):
		_add_effect_icon(container, wanted[i], is_debuff)
	if total > shown:
		_add_overflow_label(container, wanted.slice(shown))


## How many 30 px icons fit beside the row's caption, inside the widget's own
## rect (minus the plate's padding and the row outline's padding).
const ICON_SIZE: float = 30.0
func _row_capacity(container: HBoxContainer, is_debuff: bool) -> int:
	var bar_w: float = size.x if size.x > 1.0 else 180.0
	var row: Control = _debuffs_row if is_debuff else _buffs_row
	var caption: Label = _debuffs_caption if is_debuff else _buffs_caption
	var label_w: float = 44.0
	if caption != null and is_instance_valid(caption):
		label_w = caption.get_combined_minimum_size().x
	var sep: float = float(UIStyles.space("xs"))
	var sep_v: int = container.get_theme_constant("separation")
	if sep_v > 0:
		sep = float(sep_v)
	var chrome: float = 0.0
	if _surface != null and is_instance_valid(_surface):
		var surface_box: StyleBox = _surface.get_theme_stylebox("panel")
		if surface_box != null:
			chrome += surface_box.get_minimum_size().x
	if row != null and is_instance_valid(row):
		var box: StyleBox = row.get_theme_stylebox("panel")
		if box != null:
			chrome += box.get_minimum_size().x
	var avail: float = bar_w - label_w - sep - chrome
	var pitch: float = ICON_SIZE + sep
	return maxi(1, int(floor((avail + sep) / pitch)))


func _add_overflow_label(container: HBoxContainer, hidden: Array) -> void:
	var more := Label.new()
	more.name = "MoreLabel"
	more.text = "+%d" % hidden.size()
	more.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	more.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	more.mouse_filter = Control.MOUSE_FILTER_PASS
	var names: Array[String] = []
	for effect in hidden:
		names.append(str(effect.get("name", effect.get("id", "Unknown Effect"))))
	more.tooltip_text = "\n".join(names)
	UIStyles.apply_accessibility(more, "%d more effects" % hidden.size(),
		"\n".join(names), Control.FOCUS_NONE)
	container.add_child(more)

func add_buff(buff_id: String, icon: Texture2D, duration: float, stack_count: int = 1, is_debuff: bool = false, is_player_cast: bool = false, category: int = EffectCategory.MAGIC) -> void:
	var effect := {
	"id": buff_id,
	"icon": icon,
	"duration": duration,
	"remaining": duration,
	"stack": stack_count,
	"is_debuff": is_debuff,
	"is_player_cast": is_player_cast,
	"category": category,
	"is_new": true  # Flag for flash animation
	}

	if is_debuff:
		if _debuffs.size() < MAX_DEBUFFS:
			_debuffs.append(effect)
	else:
		if _buffs.size() < MAX_BUFFS:
			_buffs.append(effect)

	if is_debuff:
		_fill_row(_debuff_container, _debuffs, true)
	else:
		_fill_row(_buff_container, _buffs, false)

	_apply_empty_law()
	_speak_state()
	buff_added.emit(buff_id)

func remove_buff(buff_id: String) -> void:
	var removed := false
	for i in range(_buffs.size()):
		if _buffs[i].id == buff_id:
			_buffs.remove_at(i)
			removed = true
			break
	if not removed:
		for j in range(_debuffs.size()):
			if _debuffs[j].id == buff_id:
				_debuffs.remove_at(j)
				removed = true
				break
	if removed:
		_refresh_display()
		buff_removed.emit(buff_id)

func update_buff_duration(buff_id: String, remaining: float) -> void:
	for buff in _buffs:
		if buff.id == buff_id:
			buff.remaining = remaining
			_update_icon_timer(buff, remaining)
			return
	for debuff in _debuffs:
		if debuff.id == buff_id:
			debuff.remaining = remaining
			_update_icon_timer(debuff, remaining)
			return

func _update_icon_timer(effect: Dictionary, remaining: float) -> void:
	# Find the icon in the container and update its timer
	var container := _debuff_container if effect.is_debuff else _buff_container
	for child in container.get_children():
		if child is TextureRect:
			var timer: Label = child.get_node_or_null("Timer")
			if timer:
				# Match by tooltip name
				var tooltip_name: String = str(child.tooltip_text).get_slice("[b]", 1).get_slice("[/b]", 0)
				if tooltip_name == effect.get("name", ""):
					timer.text = UIStyles.format_time_remaining(remaining)
					# Pulse if <5s remaining
					if remaining > 0 and remaining <= 5.0:
						_pulse_timer(timer)
					break

func _pulse_timer(timer: Label) -> void:
	if timer.has_meta("pulsing"):
		return
	# Respect reduce motion setting
	if UIStyles.is_reduce_motion_enabled():
		return
	timer.set_meta("pulsing", true)
	# ui-motion-exempt: looping pulse, gated on reduce motion above
	var tween := timer.create_tween()
	tween.set_loops()
	tween.tween_property(timer, "modulate:a", 0.3, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(timer, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _update_buffs() -> void:
	var to_remove := []
	for buff in _buffs:
		buff.remaining -= 0.5
		if buff.remaining <= 0:
			to_remove.append(buff.id)
		else:
			_update_icon_timer(buff, buff.remaining)
	for buff_id in to_remove:
		remove_buff(buff_id)

func _update_debuffs() -> void:
	var to_remove := []
	for debuff in _debuffs:
		debuff.remaining -= 0.5
		if debuff.remaining <= 0:
			to_remove.append(debuff.id)
		else:
			_update_icon_timer(debuff, debuff.remaining)
	for buff_id in to_remove:
		remove_buff(buff_id)

func _clear_effects(container: HBoxContainer) -> void:
	for child in container.get_children():
		# Detach before queueing: a queued child is still a child for the rest
		# of the frame, so the timer sweep would read the old icons too.
		container.remove_child(child)
		child.queue_free()

func _add_effect_icon(container: HBoxContainer, effect: Dictionary, is_debuff: bool) -> void:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(30, 30)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.focus_mode = Control.FOCUS_ALL

	# Use provided icon or resolve from effect data
	if effect.has("icon") and effect.icon:
		icon.texture = effect.icon
	else:
		icon.texture = IconResolver.get_effect_icon_from_dict(effect)

	icon.tooltip_text = _build_effect_tooltip(effect)
	icon.mouse_filter = Control.MOUSE_FILTER_PASS
	icon.add_theme_stylebox_override("focus", UIStyles.create_focus_style(4, false))
	container.add_child(icon)

	# Timer label
	var timer := Label.new()
	timer.custom_minimum_size = Vector2(30, 14)
	timer.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	timer.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	timer.name = "Timer"
	var remaining: float = effect.get("remaining", 0)
	timer.text = UIStyles.format_time_remaining(remaining)
	icon.add_child(timer)

	# Stack count label
	if effect.get("stack", 1) > 1:
		var stack_label := Label.new()
		stack_label.name = "StackLabel"
		stack_label.custom_minimum_size = Vector2(30, 14)
		stack_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
		stack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		stack_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		stack_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		stack_label.text = "x%d" % effect.stack
		icon.add_child(stack_label)

	# Flash animation for new effects
	if effect.get("is_new", false):
		effect.is_new = false
		_flash_new_effect(icon)

	# Pulse if <5s remaining
	if remaining > 0 and remaining <= 5.0:
		_pulse_timer(timer)

func _flash_new_effect(icon: TextureRect) -> void:
	var tween := UIStyles.create_accessible_tween(icon, 0.3)
	tween.tween_property(icon, "modulate", Color(1, 1, 0.5, 1), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(icon, "modulate", Color.WHITE, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

func _build_effect_tooltip(effect: Dictionary) -> String:
	var name: String = effect.get("name", "Unknown Effect")
	var desc: String = effect.get("description", "")
	var remaining: float = effect.get("remaining", 0)
	var stack: int = effect.get("stack", 1)
	var category: int = effect.get("category", 0)
	var category_names := ["Magic", "Physical", "Poison", "Disease", "Curse"]
	var cat_name := "Magic"
	if category >= 0 and category < category_names.size():
		cat_name = category_names[category]

	var text := "[b]%s[/b]\n" % name
	text += "Type: %s\n" % cat_name
	if stack > 1:
		text += "Stack: %d\n" % stack
	if remaining > 0:
		text += "Duration: %s\n" % UIStyles.format_time_remaining(remaining)
	if effect.get("is_player_cast", false):
		text += "Source: You\n"
	if desc != "":
		text += "\n%s" % desc
	return text

func get_buffs() -> Array:
	return _buffs

func get_debuffs() -> Array:
	return _debuffs

func has_buff(buff_id: String) -> bool:
	for buff in _buffs:
		if buff.id == buff_id:
			return true
	for debuff in _debuffs:
		if debuff.id == buff_id:
			return true
	return false

func set_filter_player_only(enabled: bool) -> void:
	_show_only_player_cast = enabled
	var btn: Button = _filter_bar.get_node("PlayerOnlyBtn")
	if btn:
		btn.button_pressed = enabled
	_refresh_display()

func set_filter_category(category: int) -> void:
	_filter_category = category
	var category_btn: Button = _filter_bar.get_node("CategoryBtn")
	if category_btn:
		var names := ["All", "Magic", "Physical", "Poison", "Disease", "Curse"]
		if category >= 0 and category < names.size():
			category_btn.text = names[category]
	_refresh_display()
