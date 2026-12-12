## SkillBar - the always-on hotbar, drawn from the LOCAL BODY's own skills.
##
## Round 59: a level-1 Warrior's `starting_skills` (human_shield_bash,
## human_strike) appeared in no panel, no slot and no `skillbar` key, while
## `PlayerBase.use_skill(slot)` would have cast them. The data already existed
## on the body; no surface showed it. The authored `ActionBar` is a UIPanel --
## it opens with a full-screen scrim and a touch-HUD yield, so it is a menu,
## not a hotbar, and it was hidden during play.
##
## This bar has ONE source: `body.skillbar`, the same Array `use_skill(slot)`
## casts from (the body assembled it from its class data at spawn, general
## skills first). No skill id is authored here and no `.tres` is re-read.
##
## The slots are annotated Buttons, so `A11yService.surface_rows()` publishes
## them as "Cast <skill>" rows: the agent surface and a screen reader reach the
## hotbar through the same walk, with no second list to keep in sync.
extends Control
class_name HudSkillBar

const REFRESH_SEC: float = 0.5
const SLOT_W: float = 64.0
const SLOT_H: float = 56.0
const GAP: float = 4.0
## ability_1 .. ability_8 are the keys a hotbar shows; the body's own list
## may be longer, and the remaining skills stay castable through it. Eight is
## also the width that keeps the bar clear of the self frame at 1280 wide.
const MAX_SLOTS: int = 8

var _body: Node = null
var _slots_box: HBoxContainer = null
var _slots: Array = []
var _skill_ids: Array = []
var _timer: Timer = null


func _ready() -> void:
	name = "SkillBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	_fit_rect(0)
	_build()
	_refresh()
	_timer = Timer.new()
	_timer.name = "SkillBarTimer"
	_timer.wait_time = REFRESH_SEC
	_timer.one_shot = false
	_timer.timeout.connect(_refresh)
	add_child(_timer)
	_timer.start()


## The bar's rect IS its content. A plain Control does not take its child's
## minimum size, so a zero-width rect at the centre anchor let the panel
## overflow to the RIGHT of the centre: measured at 800x450, the bar began at
## the screen centre and ran 540 canvas px right, 61 window px from the edge.
## The offsets are symmetric around the centre anchor, so the bar is centred at
## every width. The panel's own content margin is added on both sides: the
## PanelContainer is full-rect, so a rect that ignored the margin would clip
## the first and last slot by one pad step.
func _fit_rect(count: int) -> void:
	var pad: float = float(UIStyles.space("xs"))
	var bar_w: float = float(count) * SLOT_W + float(maxi(0, count - 1)) * GAP
	var total := Vector2(bar_w + pad * 2.0, SLOT_H + pad * 2.0)
	custom_minimum_size = total
	offset_left = -total.x * 0.5
	offset_right = total.x * 0.5
	offset_top = -total.y - 44.0
	offset_bottom = -44.0


func _build() -> void:
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "sm", "xs"))
	add_child(panel)
	_slots_box = HBoxContainer.new()
	_slots_box.name = "Slots"
	_slots_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_slots_box.add_theme_constant_override("separation", int(GAP))
	panel.add_child(_slots_box)
	UIStyles.apply_accessibility(self, "Skill bar", "Your skills. Click a slot or press its number key.", Control.FOCUS_NONE)


func _local_body() -> Node:
	if _body != null and is_instance_valid(_body):
		return _body
	if not is_inside_tree():
		return null
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and "local_player" in pm:
		var seat = pm.get("local_player")
		if seat is Node and is_instance_valid(seat):
			_body = seat
			return _body
	var found := get_tree().get_first_node_in_group("players")
	if found is Node and is_instance_valid(found):
		_body = found
		return _body
	return null


## Rebuild only when the body's skill list changed identity or size: the
## timer polls, and rebuilding a row of Buttons every 0.5 s would fight focus.
func _refresh() -> void:
	var body := _local_body()
	if body == null:
		visible = false
		return
	var live: Variant = body.get("skillbar") if "skillbar" in body else null
	var skills: Array = live if live is Array else []
	if skills.is_empty():
		visible = false
		return
	visible = true
	var ids: Array = []
	for i in range(mini(skills.size(), MAX_SLOTS)):
		ids.append(_skill_id(skills[i]))
	if ids == _skill_ids:
		return
	_skill_ids = ids
	_rebuild(skills)


func _skill_id(skill: Variant) -> String:
	if skill == null or not (skill is Object):
		return ""
	var v: Variant = skill.get("skill_id")
	return "" if v == null else str(v)


func _skill_name(skill: Variant) -> String:
	if skill == null or not (skill is Object):
		return "Skill"
	var v: Variant = skill.get("skill_name")
	var text := "" if v == null else str(v)
	if text == "":
		text = _skill_id(skill)
	return text


func _rebuild(skills: Array) -> void:
	for child in _slots_box.get_children():
		child.queue_free()
	_slots.clear()
	var count: int = mini(skills.size(), MAX_SLOTS)
	for i in range(count):
		var slot: Button = _build_slot(i, skills[i])
		_slots_box.add_child(slot)
		_slots.append(slot)
	_slots_box.custom_minimum_size = Vector2(
		float(count) * SLOT_W + float(maxi(0, count - 1)) * GAP, SLOT_H)
	_fit_rect(count)


func _build_slot(index: int, skill: Variant) -> Button:
	var btn := Button.new()
	btn.name = "SkillSlot_%d" % index
	btn.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
	btn.focus_mode = Control.FOCUS_ALL
	btn.tooltip_text = _skill_detail(skill)
	# A control drawn ON the 3D world is a chip, never a private stylebox.
	UIStyles.apply_overlay_button(btn, UIStyles.COLORS.accent_gold, 1, "sm", "xs")

	var key := Label.new()
	key.name = "Key"
	key.text = str(index + 1)
	key.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	key.add_theme_color_override("font_color", UIStyles.COLORS.text_disabled)
	key.position = Vector2(4, 1)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(key)

	var name_label := Label.new()
	name_label.name = "SkillName"
	name_label.text = _skill_name(skill)
	name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	name_label.offset_left = 2.0
	name_label.offset_right = -2.0
	name_label.offset_top = 12.0
	name_label.offset_bottom = -2.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(name_label)

	UIStyles.apply_accessibility(btn, "Cast %s" % _skill_name(skill), _skill_detail(skill))
	btn.pressed.connect(_on_slot_pressed.bind(index))
	return btn


func _skill_detail(skill: Variant) -> String:
	var parts: Array = []
	if skill != null and skill is Object:
		var cost: int = int(skill.get("mana_cost")) if skill.get("mana_cost") != null else 0
		if cost > 0:
			parts.append("%d mana" % cost)
		var cd: float = float(skill.get("cooldown")) if skill.get("cooldown") != null else 0.0
		if cd > 0.0:
			parts.append("%.1f s cooldown" % cd)
		var desc: Variant = skill.get("description")
		if desc != null and str(desc) != "":
			parts.append(str(desc))
	if parts.is_empty():
		return "Click to cast, or press its number key."
	return ". ".join(parts)


## A click casts through the body's own entry point -- the same call a number
## key makes -- so the bar is a surface, not a second combat path.
func _on_slot_pressed(index: int) -> void:
	var body := _local_body()
	if body != null and body.has_method("use_skill"):
		body.use_skill(index)
