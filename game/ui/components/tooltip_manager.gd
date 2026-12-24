## TooltipManager - Unified tooltip system
## Item tooltips, ability tooltips, NPC info tooltips
extends Control
class_name TooltipManager

const GameTier = preload("res://core/schemas/game_tier.gd")
const UIStyles = preload("res://ui/components/ui_styles.gd")
const PointerLaw = preload("res://core/input/pointer_law.gd")


## Tooltip types
enum TooltipType { ITEM, ABILITY, NPC, QUEST, PLAYER }

## Singleton
static var instance: TooltipManager

## Current tooltip
var _current_type: TooltipType = TooltipType.ITEM
var _data: Dictionary = {}
var _owner: Control = null

## Components
var _panel: PanelContainer
var _content: VBoxContainer

## Positioning
var _offset: Vector2 = Vector2(EDGE_GAP, EDGE_GAP)
var _follow_mouse: bool = true
## Position updates run only while the panel is up, and a solve that lands
## on the same rect writes nothing (a Control write marks the canvas dirty).
var _applied_position: Vector2 = Vector2.INF

## ============================================================================
## THE PLACEMENT LAW (round 73)
## ============================================================================
## A tooltip is the only way to read an item's stats and an ability's cost, so
## it has to be ON THE FRAME. The old body read the canvas, flipped at the
## right and bottom edge, and then wrote the flipped position with no clamp --
## a flipped panel could leave the frame by its whole width -- and nothing
## bounded the size: a long description made a panel wider and taller than the
## screen, because a wrapping Label only reports one word of minimum width and
## the height was summed from those unwrapped minimums.
##
## Two sizes, two jobs (the same law `notification_toast.gd` learned in round
## 36): `canvas` is where Control offsets live (the 1280x720 stretch canvas);
## `drawn` is the window the player actually sees, and it alone decides
## COMPACT, because a 1280x720 canvas drawn into a 640x360 frame is a small
## screen whatever the canvas says.
const EDGE_GAP: float = 10.0
## The panel never touches the frame's edge.
const SCREEN_EDGE: float = 8.0
## The most of the frame a tooltip may take: wide window / compact window.
const WIDTH_SHARE: float = 0.45
const HEIGHT_SHARE: float = 0.72
const WIDTH_SHARE_COMPACT: float = 0.34
const HEIGHT_SHARE_COMPACT: float = 0.55
## A window narrower or shorter than this is compact. One predicate, so the
## law and its gate cannot disagree about what "compact" is.
const COMPACT_BELOW_W: float = 1000.0
const COMPACT_BELOW_H: float = 600.0
## The narrowest a tooltip gets, whatever the frame (and the least it may
## shrink to on a frame too small for that).
const MIN_WIDTH: float = 200.0
const MIN_WIDTH_FLOOR: float = 80.0
## A font's line height, with the label's own breathing room.
const LINE_FACTOR: float = 1.35

## A headless gate cannot resize a window, so it hands the two sizes in.
## Zero in every real build.
var _canvas_override: Vector2 = Vector2.ZERO
var _drawn_override: Vector2 = Vector2.ZERO
## The size the last `_update_size` solved. Placement uses THIS, not
## `get_combined_minimum_size()`: a Container reports its new minimum only
## after it sorts, so the old body placed the panel with the PREVIOUS size.
var _panel_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	instance = self
	_setup_ui()
	hide()
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)
	set_process(false)


func _on_visibility_changed() -> void:
	set_process(visible)


func _setup_ui() -> void:
	name = "TooltipManager"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_panel = PanelContainer.new()
	_panel.name = "TooltipPanel"
	_panel.custom_minimum_size = Vector2(250, 100)
	_panel.z_index = 1000
	add_child(_panel)

	_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.surface_raised, UIStyles.COLORS.accent_gold, 2, "md", "sm"))

	_content = VBoxContainer.new()
	_content.name = "Content"
	_panel.add_child(_content)


func _process(_delta: float) -> void:
	# An owner can move under the panel (a scrolling list, a dragged window),
	# so the position is re-solved while the panel is up, not only while the
	# pointer is followed.
	if visible:
		_update_position()


## Is a frame this COMPACT? Same rule as the toast face.
static func is_compact_frame(drawn: Vector2) -> bool:
	return drawn.x < COMPACT_BELOW_W or drawn.y < COMPACT_BELOW_H


## The panel's size, for a content width and the two sizes of the frame.
## Returns {"ok", "reason", "width", "max_height", "compact"}. A frame with
## no size is REFUSED BY NAME; the caller keeps the narrow default.
static func solve_size(content_min: Vector2, canvas: Vector2,
		drawn: Vector2 = Vector2.ZERO) -> Dictionary:
	if canvas.x < 1.0 or canvas.y < 1.0:
		return {"ok": false, "compact": false, "width": MIN_WIDTH, "max_height": 0.0,
			"reason": "no frame size (%.0fx%.0f): the tooltip cannot be measured" % [canvas.x, canvas.y]}
	var seen: Vector2 = drawn if drawn.x >= 1.0 and drawn.y >= 1.0 else canvas
	var compact: bool = is_compact_frame(seen)
	var share_w: float = WIDTH_SHARE_COMPACT if compact else WIDTH_SHARE
	var share_h: float = HEIGHT_SHARE_COMPACT if compact else HEIGHT_SHARE
	var floor_w: float = minf(MIN_WIDTH, maxf(MIN_WIDTH_FLOOR, canvas.x - 2.0 * SCREEN_EDGE))
	var ceiling: float = canvas.x * share_w
	var width: float = clampf(content_min.x, floor_w, maxf(floor_w, ceiling))
	return {"ok": true, "reason": "", "width": width,
		"max_height": canvas.y * share_h, "compact": compact}


## Where the panel goes. The owner first -- above it when that fits, else
## below -- and the pointer second (right/below, flipped at the right and
## bottom edge). EVERY answer is clamped into `bounds`, so a flip can never
## take the panel off the frame.
static func place(panel: Vector2, owner_rect: Rect2, pointer: Vector2,
		bounds: Rect2, gap: float = EDGE_GAP) -> Vector2:
	var pos := Vector2.ZERO
	if owner_rect.size.x > 0.0 or owner_rect.size.y > 0.0:
		pos = Vector2(owner_rect.position.x, owner_rect.position.y - panel.y - gap)
		if pos.y < bounds.position.y:
			pos.y = owner_rect.end.y + gap
	else:
		pos = pointer + Vector2(gap, gap)
		if pos.x + panel.x > bounds.end.x:
			pos.x = pointer.x - panel.x - gap
		if pos.y + panel.y > bounds.end.y:
			pos.y = pointer.y - panel.y - gap
	pos.x = clampf(pos.x, bounds.position.x, maxf(bounds.position.x, bounds.end.x - panel.x))
	pos.y = clampf(pos.y, bounds.position.y, maxf(bounds.position.y, bounds.end.y - panel.y))
	return pos


## Place the panel next to the control that OWNS it when there is one. The old
## body followed the mouse unconditionally, which is wrong twice: `at_owner`
## was accepted and ignored, and on a touch device there is no mouse to follow
## -- the panel landed at the last touch point, under the finger. Anchoring to
## the owner is the one placement both a hovering pointer and a finger get.
func _update_position() -> void:
	if not _panel:
		return
	var canvas := _canvas_size()
	var size := _panel_size
	if size.x < 1.0 or size.y < 1.0:
		size = _panel.get_combined_minimum_size()
	var bounds := Rect2(SCREEN_EDGE, SCREEN_EDGE,
		maxf(1.0, canvas.x - 2.0 * SCREEN_EDGE), maxf(1.0, canvas.y - 2.0 * SCREEN_EDGE))
	var owner_rect := Rect2()
	if _owner != null and is_instance_valid(_owner) and _owner.is_inside_tree():
		owner_rect = _owner.get_global_rect()
	var pointer := Vector2.ZERO
	var vp := get_viewport()
	if vp != null:
		pointer = vp.get_mouse_position()
	if _panel.size != size:
		_panel.size = size
	var next_pos := place(size, owner_rect, pointer, bounds, _offset.x)
	if _applied_position != next_pos or _panel.global_position != next_pos:
		_applied_position = next_pos
		_panel.global_position = next_pos


## The size the law measures for GEOMETRY: the canvas the Control offsets
## live in, or the explicit one a resize (or a gate) handed in.
func _canvas_size() -> Vector2:
	if _canvas_override.x >= 1.0 and _canvas_override.y >= 1.0:
		return _canvas_override
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return size


## The size the player SEES: the window, not the stretch canvas. It is the
## only input to compact vs wide.
func _drawn_size() -> Vector2:
	if _drawn_override.x >= 1.0 and _drawn_override.y >= 1.0:
		return _drawn_override
	if _canvas_override.x >= 1.0 and _canvas_override.y >= 1.0:
		return _canvas_override
	var w := get_window()
	if w != null and w.size.x >= 1.0 and w.size.y >= 1.0:
		return Vector2(w.size)
	return _canvas_size()


## The one door a gate (or a resize) uses to state the two sizes.
func apply_frame_size(canvas: Vector2, drawn: Vector2 = Vector2.ZERO) -> void:
	_canvas_override = canvas
	_drawn_override = drawn
	_update_size()
	_update_position()


## ============================================================================
## PUBLIC API
## ============================================================================

static func singleton() -> TooltipManager:
	return instance


func show_item(item_data: Dictionary, at_owner: Control = null) -> void:
	_current_type = TooltipType.ITEM
	_data = item_data
	_owner = at_owner
	_follow_mouse = at_owner == null
	_populate_item_tooltip()
	_update_size()
	show()
	_update_position()


func show_ability(ability_data: Dictionary, at_owner: Control = null) -> void:
	_current_type = TooltipType.ABILITY
	_data = ability_data
	_owner = at_owner
	_follow_mouse = at_owner == null
	_populate_ability_tooltip()
	_update_size()
	show()
	_update_position()


func show_npc(npc_data: Dictionary, at_owner: Control = null) -> void:
	_current_type = TooltipType.NPC
	_data = npc_data
	_owner = at_owner
	_follow_mouse = at_owner == null
	_populate_npc_tooltip()
	_update_size()
	show()
	_update_position()


func show_player(player_data: Dictionary, at_owner: Control = null) -> void:
	_current_type = TooltipType.PLAYER
	_data = player_data
	_owner = at_owner
	_follow_mouse = at_owner == null
	_populate_player_tooltip()
	_update_size()
	show()
	_update_position()


func show_quest(quest_data: Dictionary, at_owner: Control = null) -> void:
	_current_type = TooltipType.QUEST
	_data = quest_data
	_owner = at_owner
	_follow_mouse = at_owner == null
	_populate_quest_tooltip()
	_update_size()
	show()
	_update_position()


func hide_tooltip() -> void:
	hide()
	_applied_position = Vector2.INF
	_data = {}
	_owner = null


## ============================================================================
## THE INSPECT AFFORDANCE -- one attach, both modes
## ============================================================================
##
## A tooltip is the only way to read an item's stats, an ability's cost or an
## NPC's purpose. The builders above shipped with ZERO call sites, and hover
## is the only gesture a mouse has: on touch there is no hover at all, so a
## hover-only wiring is a desktop-only feature.
##
## So the gesture and the surface are separate. `attach()` installs BOTH --
## hover where there is a pointer that can hover, long-press where there is a
## finger -- and both end in the same show_*() call. One call shape means a
## new slot cannot ship desktop-only:
##
##     TooltipManager.attach(slot, func() -> Dictionary: return item.tooltip_data(), "item")
##
## `provider` is called at gesture time, so a slot whose item changes needs no
## re-wiring; call attach() again only to change the kind.

const LONG_PRESS_SECONDS := 0.45
const META_KIND := "tooltip_kind"
const META_PROVIDER := "tooltip_provider"
const META_TIMER := "tooltip_timer"
const META_WIRED := "tooltip_wired"
const META_ACTION := "tooltip_action"
const META_PRESS := "tooltip_press"


## `action` is the control's SECONDARY action, offered inside the panel:
## {"label": "Clear slot", "callable": Callable}. A held finger on a slot means
## "tell me about this", so a destructive secondary action cannot ride the same
## gesture (SecondaryGesture defers to the provider) -- the panel carries it
## instead, and the mouse keeps its right click.
static func attach(control: Control, provider: Callable, kind: String = "item",
		action: Dictionary = {}) -> void:
	var tm := singleton()
	if tm == null or control == null or not is_instance_valid(control):
		return
	tm._attach(control, provider, kind, action)


func _attach(control: Control, provider: Callable, kind: String, action: Dictionary = {}) -> void:
	control.set_meta(META_PROVIDER, provider)
	control.set_meta(META_KIND, kind)
	control.set_meta(META_ACTION, action)
	if control.has_meta(META_WIRED):
		return
	control.set_meta(META_WIRED, true)
	control.mouse_entered.connect(_on_attach_hover_in.bind(control))
	control.mouse_exited.connect(_on_attach_hover_out.bind(control))
	control.gui_input.connect(_on_attach_input.bind(control))
	var timer := Timer.new()
	timer.name = "TooltipLongPress"
	timer.one_shot = true
	timer.wait_time = LONG_PRESS_SECONDS
	timer.timeout.connect(_show_for.bind(control))
	control.add_child(timer)
	control.set_meta(META_TIMER, timer)


## Is there a pointer that can hover? NOT a question about the platform: the
## web build runs on phones AND on desktops with a mouse, so "web" is not an
## answer. InputManager already resolves it (web + touchscreen => TOUCH mode).
## Test seam: a headless run cannot change the hardware. Null in every real
## build, so the probe below is the only answer the game ever gets.
var _pointer_override = null


func pointer_is_mouse() -> bool:
	if _pointer_override != null:
		return bool(_pointer_override)
	# A real event outranks the hardware probe: a touch laptop has a mouse, and
	# a phone with a stylus has a pointer. What the user actually used last is
	# the answer -- and a finger mid-scroll must not pop a phantom hover.
	if PointerLaw.last_known():
		return not PointerLaw.last_is_finger()
	var im = get_node_or_null("/root/InputManager")
	if im != null and im.has_method("get_input_mode"):
		if int(im.get_input_mode()) == int(im.InputMode.TOUCH):
			return false
	return not (DisplayServer.is_touchscreen_available() \
		and (OS.has_feature("web") or OS.has_feature("mobile")))


func _on_attach_hover_in(control: Control) -> void:
	if not pointer_is_mouse():
		return
	_show_for(control)


func _on_attach_hover_out(control: Control) -> void:
	if is_visible_for(control):
		hide_tooltip()


func _on_attach_input(event: InputEvent, control: Control) -> void:
	if PointerLaw.is_ghost(event):
		return
	if not control.has_meta(META_TIMER):
		return
	var timer := control.get_meta(META_TIMER) as Timer
	if timer == null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			control.set_meta(META_PRESS, event.position)
			timer.start()
		else:
			# A short tap is the control's own gesture (select/use). Only the
			# long press inspects, so the same finger keeps doing both.
			timer.stop()
	elif event is InputEventScreenDrag and timer.time_left > 0.0:
		# A hold is a press that does NOT move: once the finger travels past the
		# slop it is a drag (a scroll body, a slot reorder), not an inspect.
		var from: Vector2 = control.get_meta(META_PRESS, event.position)
		if from.distance_to(event.position) > PointerLaw.DRAG_SLOP:
			timer.stop()


func _show_for(control: Control) -> void:
	if control == null or not is_instance_valid(control):
		return
	var provider: Callable = control.get_meta(META_PROVIDER, Callable())
	if not provider.is_valid():
		return
	var data = provider.call()
	if not (data is Dictionary) or (data as Dictionary).is_empty():
		return
	# A provider that knows better than its attach() site says so itself (a
	# target frame inspects an NPC or a player depending on what it holds).
	var kind := String(control.get_meta(META_KIND, "item"))
	if data.has("kind"):
		kind = String(data["kind"])
	match kind:
		"ability": show_ability(data, control)
		"npc": show_npc(data, control)
		"player": show_player(data, control)
		"quest": show_quest(data, control)
		_: show_item(data, control)
	_add_action(control)
	_update_size()
	_update_position()
	_announce(data)


## The control's secondary action, as a button in the panel. Sized as a touch
## target because this button is the ONLY way to reach the action on a phone.
func _add_action(control: Control) -> void:
	var action: Dictionary = control.get_meta(META_ACTION, {})
	var cb: Callable = action.get("callable", Callable())
	if not cb.is_valid() or _content == null:
		return
	_add_divider()
	var btn := Button.new()
	btn.name = "TooltipAction"
	btn.text = String(action.get("label", "Action"))
	btn.custom_minimum_size = Vector2(0, maxf(36.0, UIStyles.tap_floor()))
	btn.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	UIStyles.apply_accessibility(btn, btn.text)
	btn.pressed.connect(func() -> void:
		hide_tooltip()
		cb.call())
	_content.add_child(btn)


## A tooltip is content a reader must get: the panel is drawn over the world
## and is never focused, so nothing else would ever speak it.
func _announce(data: Dictionary) -> void:
	var text := String(data.get("name", ""))
	var desc := String(data.get("description", ""))
	if desc != "":
		text = "%s. %s" % [text, desc] if text != "" else desc
	if text.strip_edges() == "":
		return
	var svc := get_node_or_null("/root/A11yService")
	if svc != null and svc.has_method("announce"):
		svc.announce(text, UIStyles.LIVE_POLITE, "tooltip")


## A tooltip opened by a long press has no mouse-exit to close it: the next
## touch anywhere else is the dismissal. A tap ON the owner is the control's
## own gesture and is left alone.
##
## This autoload sees every event, so it is also where PointerLaw learns what
## the user last really used. Without that, a finger mid-scroll still emits a
## phantom hover and pops a tooltip.
func _input(event: InputEvent) -> void:
	PointerLaw.note(event)
	if not visible:
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed \
		and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	else:
		return
	# A press ON the panel is the panel's own control (the action button).
	if _panel != null and _panel.is_visible_in_tree() and _panel.get_global_rect().has_point(pos):
		return
	if _owner != null and is_instance_valid(_owner) and _owner.is_inside_tree() \
		and _owner.get_global_rect().has_point(pos):
		return
	hide_tooltip()


func is_visible_for(p_owner: Control) -> bool:
	return visible and _owner == p_owner


## ============================================================================
## TOAST BAR
## ============================================================================
##
## Lightweight floating notification. Stacks from the top-right, fades in
## and auto-dismisses after `duration`. Called by HudIntegrator when
## NotificationService signals fire (and any other system that wants a
## non-blocking player-visible alert).

const _TOAST_STACK_LIMIT: int = 5
const _TOAST_FADE_SECONDS: float = 0.25

var _toast_root: VBoxContainer
var _active_toasts: Array[Control] = []

func _ensure_toast_root() -> void:
	if _toast_root and is_instance_valid(_toast_root):
		return
	_toast_root = VBoxContainer.new()
	_toast_root.name = "ToastStack"
	_toast_root.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toast_root.anchor_left = 1.0
	_toast_root.anchor_right = 1.0
	# Same band as the rich toast face (notification_toast.gd): under the
	# quick-access/buff rows, left of the minimap column (-200..-10).
	_toast_root.offset_left = -560.0
	_toast_root.offset_top = 150.0
	_toast_root.offset_right = -215.0
	_toast_root.add_theme_constant_override("separation", UIStyles.space("sm"))
	_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_root)

func show_toast(text: String, color: Color = UIStyles.COLORS.text_primary, duration: float = 3.0) -> void:
	if text == "":
		return
	_ensure_toast_root()
	# Trim the stack so a flood of notifications doesn't bury the player.
	while _active_toasts.size() >= _TOAST_STACK_LIMIT:
		var oldest: Control = _active_toasts.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()

	var panel := PanelContainer.new()
	panel.modulate.a = 0.0
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, color, 2, "sm", "sm"))
	_toast_root.add_child(panel)

	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(320, 0)
	panel.add_child(label)

	_active_toasts.append(panel)

	# The fade is motion; the hold is dwell. Only the fade is collapsed under
	# reduce motion -- accelerating the whole tween would make a toast vanish
	# instead of resting for the time the player was given to read it.
	var fade: float = UIStyles.get_animation_duration(_TOAST_FADE_SECONDS)
	# ui-motion-exempt: dwell timer, the fades around it are already collapsed
	var tween := create_tween()
	tween.tween_property(panel, "modulate:a", 1.0, fade)
	tween.tween_interval(maxf(0.1, duration))
	tween.tween_property(panel, "modulate:a", 0.0, fade)
	tween.tween_callback(Callable(panel, "queue_free"))
	# Keep the stack list in sync if Godot frees it earlier. Capture the
	# instance id (an int) rather than the node: the manager-owned tween
	# outlives the panel, and invoking a lambda whose captured Object was
	# freed prints "Lambda capture at index 0 was freed" every toast.
	var panel_id := panel.get_instance_id()
	tween.tween_callback(func() -> void:
		for i in range(_active_toasts.size() - 1, -1, -1):
			var t = _active_toasts[i]
			if not is_instance_valid(t) or t.get_instance_id() == panel_id:
				_active_toasts.remove_at(i)
	)


## ============================================================================
## TOOLTIP CONTENT
## ============================================================================

func _clear_content() -> void:
	if not _content:
		return
	for child in _content.get_children():
		child.queue_free()


func _add_title(text: String, color: Color = UIStyles.COLORS.text_primary) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	label.add_theme_color_override("font_color", color)
	if _content:
		_content.add_child(label)


func _add_line(text: String, color: Color = UIStyles.COLORS.text_secondary) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	if _content:
		_content.add_child(label)


func _add_spacer(height: int = -1) -> void:
	var spacer := Control.new()
	# A rung, never a raw pixel gap: the default is the `xs` step.
	spacer.custom_minimum_size.y = float(height if height > 0 else UIStyles.space("xs"))
	if _content:
		_content.add_child(spacer)


func _add_divider() -> void:
	var sep := HSeparator.new()
	if _content:
		_content.add_child(sep)


func _populate_item_tooltip() -> void:
	_clear_content()

	var item_name: String = _data.get("name", "Unknown Item")
	var rarity: String = _data.get("rarity", "common")

	var rarity_color: Color = GameTier.color(rarity)

	_add_title(item_name, rarity_color)

	var item_type: String = _data.get("type", "Item")
	var item_level: int = _data.get("item_level", 0)
	if item_level > 0:
		item_type = "%s  -  Item Level %d" % [item_type, item_level]
	_add_line(item_type, UIStyles.COLORS.text_secondary)

	var required_level: int = _data.get("required_level", 0)
	if required_level > 1:
		_add_line("Requires Level %d" % required_level, UIStyles.COLORS.caution)

	_add_spacer()

	# Stats
	var stats: Array = _data.get("stats", [])
	for stat in stats:
		var stat_text := "  %s: +%d" % [stat.get("name", ""), stat.get("value", 0)]
		_add_line(stat_text, UIStyles.COLORS.success)

	_add_spacer()

	# Description
	var desc: String = _data.get("description", "")
	if not desc.is_empty():
		_add_line(desc, UIStyles.COLORS.text_secondary)

	_add_spacer()

	# Bind status
	if _data.get("soulbound", false):
		_add_line("Soulbound", UIStyles.COLORS.caution)
	elif _data.get("bind_on_pickup", false):
		_add_line("Binds on pickup", UIStyles.COLORS.caution)

	# Stack info
	if _data.get("stack_size", 1) > 1:
		_add_line("Stack: %d" % _data.get("stack_size", 1), UIStyles.COLORS.text_secondary)


func _populate_ability_tooltip() -> void:
	_clear_content()

	var ability_name: String = _data.get("name", "Unknown Ability")
	var gold: Color = UIStyles.COLORS.text_gold
	_add_title(ability_name, gold)

	var ability_type: String = _data.get("type", "Ability")
	_add_line(ability_type, UIStyles.COLORS.text_secondary)

	_add_spacer()

	# Cost
	var mana_cost: int = _data.get("mana_cost", 0)
	if mana_cost > 0:
		_add_line("Mana Cost: %d" % mana_cost, UIStyles.COLORS.info)

	# Cooldown
	var cooldown: float = _data.get("cooldown", 0.0)
	if cooldown > 0:
		_add_line("Cooldown: %.1fs" % cooldown, UIStyles.COLORS.caution)

	_add_spacer()

	# Range
	var range_val: float = _data.get("range", 0.0)
	if range_val > 0:
		_add_line("Range: %.1fm" % range_val, UIStyles.COLORS.text_secondary)

	# Cast time
	var cast_time: float = _data.get("cast_time", 0.0)
	if cast_time > 0:
		_add_line("Cast Time: %.1fs" % cast_time, UIStyles.COLORS.text_secondary)

	_add_spacer()

	# Description
	var desc: String = _data.get("description", "")
	if not desc.is_empty():
		_add_line(desc, UIStyles.COLORS.text_secondary)


func _populate_npc_tooltip() -> void:
	_clear_content()

	var npc_name: String = _data.get("name", "Unknown NPC")
	var gold: Color = UIStyles.COLORS.text_gold
	_add_title(npc_name, gold)

	var npc_type: String = _data.get("type", "NPC")
	_add_line(npc_type, UIStyles.COLORS.text_secondary)

	_add_spacer()

	# Level (if combat NPC)
	var level: int = _data.get("level", 0)
	if level > 0:
		_add_line("Level: %d" % level, UIStyles.COLORS.text_primary)

	var max_health: int = _data.get("max_health", 0)
	if max_health > 0:
		_add_line("Health: %d / %d" % [_data.get("health", max_health), max_health],
				UIStyles.COLORS.success)

	var desc: String = _data.get("description", "")
	if not desc.is_empty():
		_add_line(desc, UIStyles.COLORS.text_secondary)

	# Services
	var services: Array = _data.get("services", [])
	for service in services:
		_add_line("[%s]" % service, UIStyles.COLORS.info)


func _populate_player_tooltip() -> void:
	_clear_content()

	var player_name: String = _data.get("name", "Unknown")
	var guild_name: String = _data.get("guild", "")
	var gold: Color = UIStyles.COLORS.text_gold

	_add_title(player_name, gold)

	if not guild_name.is_empty():
		_add_line("[%s]" % guild_name, UIStyles.COLORS.info)

	_add_spacer()

	var level: int = _data.get("level", 1)
	var class_label: String = _data.get("class", "Adventurer")
	_add_line("Level %d %s" % [level, class_label], UIStyles.COLORS.text_secondary)

	var max_health: int = _data.get("max_health", 0)
	if max_health > 0:
		_add_line("Health: %d / %d" % [_data.get("health", max_health), max_health],
				UIStyles.COLORS.success)

	# PvP status
	if _data.get("pvp_enabled", false):
		_add_line("PvP Enabled", UIStyles.COLORS.caution)


func _populate_quest_tooltip() -> void:
	_clear_content()

	var quest_name: String = _data.get("name", "Unknown Quest")
	var quest_type: String = _data.get("type", "Side")

	var type_color: Color = UIStyles.COLORS.text_secondary
	match quest_type.to_lower():
		"main": type_color = UIStyles.COLORS.text_gold
		"side": type_color = UIStyles.COLORS.info
		"daily": type_color = UIStyles.COLORS.success

	_add_title(quest_name, type_color)
	_add_line("[%s Quest]" % quest_type, type_color)

	_add_spacer()

	var desc: String = _data.get("description", "")
	if not desc.is_empty():
		_add_line(desc, UIStyles.COLORS.text_secondary)


## The width the content WANTS: a wrapping label's own unwrapped text width,
## not its one-word minimum. Without this every tooltip would be as narrow as
## its longest word.
func _natural_width() -> float:
	var w := MIN_WIDTH
	if not _content:
		return w
	for child in _content.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Label and (child as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			var lbl := child as Label
			var font: Font = lbl.get_theme_font("font")
			var fs: int = lbl.get_theme_font_size("font_size")
			if font != null and fs > 0:
				w = maxf(w, font.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		elif child is Control:
			w = maxf(w, (child as Control).get_combined_minimum_size().x)
	return w


## One line of a label, including its own leading.
func _line_height(lbl: Label) -> float:
	var font: Font = lbl.get_theme_font("font")
	var fs: int = lbl.get_theme_font_size("font_size")
	if font == null or fs <= 0:
		return float(UIStyles.font_rung("body")) * LINE_FACTOR
	return font.get_height(fs) * LINE_FACTOR


## How many lines this label takes at this width.
func _label_lines(lbl: Label, width: float) -> int:
	var font: Font = lbl.get_theme_font("font")
	var fs: int = lbl.get_theme_font_size("font_size")
	if font == null or fs <= 0:
		return 1
	var measured := font.get_multiline_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT,
		maxf(1.0, width), fs)
	return maxi(1, int(ceil(measured.y / maxf(1.0, _line_height(lbl)))))


## The panel's stylebox padding, so the text is measured at its real width.
func _panel_padding() -> Vector2:
	var sb := _panel.get_theme_stylebox("panel")
	if sb == null:
		return Vector2.ZERO
	return Vector2(sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT),
		sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM))


## The content's height at a given text width, honouring each label's own
## `max_lines_visible` (the clamp the height law applies).
func _content_height(inner_w: float) -> float:
	if not _content:
		return 0.0
	var total := 0.0
	var rows := 0
	for child in _content.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is Label and (child as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			var lbl := child as Label
			var lines := _label_lines(lbl, inner_w)
			if lbl.max_lines_visible > 0:
				lines = mini(lines, lbl.max_lines_visible)
			total += float(lines) * _line_height(lbl)
		elif child is Control:
			total += (child as Control).get_combined_minimum_size().y
		rows += 1
	if rows > 1:
		total += float(rows - 1) * float(_content.get_theme_constant("separation"))
	return total


func _update_size() -> void:
	# The size IS a law, not a sum of unwrapped minimums: a long description
	# wraps to the frame's width share, and the last long line gives up its
	# tail instead of growing the panel off the bottom of the screen. The full
	# text is still spoken -- `_announce` reads the data, not the label.
	if not _content or not _panel:
		return
	var canvas := _canvas_size()
	var plan := solve_size(Vector2(_natural_width(), 0.0), canvas, _drawn_size())
	var width: float = float(plan.get("width", MIN_WIDTH))
	var max_h: float = float(plan.get("max_height", canvas.y))
	var pad := _panel_padding()
	var inner_w: float = maxf(1.0, width - pad.x)
	_panel.custom_minimum_size.x = width
	_content.custom_minimum_size.x = inner_w
	for child in _content.get_children():
		if child is Label and (child as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			(child as Label).custom_minimum_size.x = inner_w
			(child as Label).max_lines_visible = -1
	var height := _content_height(inner_w) + pad.y
	if height > max_h:
		var trim: Label = null
		for i in range(_content.get_child_count() - 1, -1, -1):
			var c := _content.get_child(i)
			if c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
				trim = c
				break
		while trim != null and height > max_h:
			var lines := _label_lines(trim, inner_w)
			var shown: int = lines if trim.max_lines_visible < 1 else trim.max_lines_visible
			if shown <= 1:
				break
			trim.max_lines_visible = shown - 1
			height = _content_height(inner_w) + pad.y
	height = maxf(60.0, minf(height, maxf(max_h, 60.0)))
	_panel.custom_minimum_size.y = height
	_panel_size = Vector2(width, height)
