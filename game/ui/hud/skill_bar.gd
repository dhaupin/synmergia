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
## casts from (the body assembled it from its class data at spawn, its class
## kit first and the shared general verbs after). No skill id is authored here
## and no `.tres` is re-read.
##
## Round 81: eight keyed slots is a LAYOUT limit (the bar must stay clear of
## the self frame), so a 12-skill body used to draw eight and silently hide
## four -- and the order that put the ten general verbs first hid the hero's
## own attack kit. The order is fixed on the body (`PlayerBase`), and every
## skill past the eighth now rides a second row named "More Skills": drawn,
## clickable, and read by the a11y walk, with no key label because no key
## casts it. Reachable is drawn, never assumed.
##
## The slots are annotated Buttons, so `A11yService.surface_rows()` publishes
## them as "Cast <skill>" rows: the agent surface and a screen reader reach the
## hotbar through the same walk, with no second list to keep in sync.
##
## Round 69: a pressed skill showed nothing about its cooldown. The truth was
## already on the body -- `Skill.remaining_cooldown`, ticked by CombatSystem and
## read through `get_cooldown_remaining()` -- so each slot now carries a veil
## plus the seconds left, and the row's description says which of the three
## states it is in: ready, cooling, or refused by `can_cast`. No cooldown state
## is kept here; the bar reads the skill's own clock every tick.
##
## Round 71: the refusal said only "You cannot cast this now", so a player who
## pressed a skill with no mana learned nothing. The sentence now comes from the
## skill itself -- `Skill.cast_refusal(caster)`, the SAME law both cast doors
## answer with -- so the slot, its tooltip and the row read the real reason
## ("Not enough mana (10 needed)."). A skill that has no `cast_refusal` keeps
## the generic sentence: the bar never invents a reason.
extends Control
class_name HudSkillBar

const REFRESH_SEC: float = 0.5
## While any slot is cooling the bar reads the clock 10x faster, so a 1 s
## cooldown is not invisible between two half-second polls. The structure
## refresh (a slot rebuild) still happens only when the skill list changes.
const COOLING_SEC: float = 0.1
## The veil at full cooldown. The colour is the panel's own dark, so the veil
## dims the chip instead of painting a second palette on it.
const VEIL_ALPHA: float = 0.65
## A slot whose skill `can_cast` refuses reads as unavailable, not as absent.
const BLOCKED_ALPHA: float = 0.55
## The sentence a skill that predates `cast_refusal` still gets. Silence is not
## a refusal, and an invented reason is worse than a general one.
const GENERIC_REFUSAL: String = "You cannot cast this now."
const SLOT_W: float = 64.0
const SLOT_H: float = 56.0
const GAP: float = 4.0
## ability_1 .. ability_8 are the keys a hotbar shows: slot i is cast by key
## i+1, and the body indexes `skillbar` with the same number. Eight is also the
## width that keeps the bar clear of the self frame at 1280 wide.
const MAX_SLOTS: int = 8
## Two rows of eight is every starting skill any class can carry (the warrior's
## 12 is the widest today). Past this the bar would need a page, and a page
## must move the keys too -- that is a body-order change, not a drawn one.
const MAX_DRAWN: int = MAX_SLOTS * 2
## The sentence a refused press answered, written onto the slot button so the
## agent door can report the refusal instead of ok:true (round 125: a Rally or
## Regen act answered ok:true while the game log said "You cannot cast right
## now."). Cleared at the start of every press; empty means the cast started.
const CAST_REFUSAL_META: String = "last_cast_refusal"

var _body: Node = null
var _stack: VBoxContainer = null
var _overflow_box: HBoxContainer = null
var _slots_box: HBoxContainer = null
var _slots: Array = []
var _skill_ids: Array = []
var _skills: Array = []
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
func _fit_rect(count: int, overflow_count: int = 0) -> void:
	var pad: float = float(UIStyles.space("xs"))
	var widest: int = maxi(count, overflow_count)
	var bar_w: float = float(widest) * SLOT_W + float(maxi(0, widest - 1)) * GAP
	var rows: float = SLOT_H + (float(SLOT_H + GAP) if overflow_count > 0 else 0.0)
	var total := Vector2(bar_w + pad * 2.0, rows + pad * 2.0)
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
	# Two rows, the overflow one on top and only drawn when the body carries
	# more skills than the eight keys can cast.
	_stack = VBoxContainer.new()
	_stack.name = "Stack"
	_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	_stack.add_theme_constant_override("separation", int(GAP))
	panel.add_child(_stack)
	_overflow_box = HBoxContainer.new()
	_overflow_box.name = "MoreSkills"
	_overflow_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_overflow_box.add_theme_constant_override("separation", int(GAP))
	_overflow_box.visible = false
	_stack.add_child(_overflow_box)
	_slots_box = HBoxContainer.new()
	_slots_box.name = "Slots"
	_slots_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_slots_box.add_theme_constant_override("separation", int(GAP))
	_stack.add_child(_slots_box)
	UIStyles.apply_accessibility(self, "Skill bar", "Your skills. Click a slot or press its number key.", Control.FOCUS_NONE)


## A slot is keyed only when its action EXISTS and carries a key event. Two of
## the eight actions ship with no binding (`ability_7`, `ability_8`), so the bar
## printed a "7" and an "8" that no press could reach (measured round 81:
## physical keycodes 49..54 for 1..6, none for 7 and 8). A number that casts
## nothing is a lie, so the label follows the BINDING, not the row.
static func slot_has_key(index: int, slots: int = MAX_SLOTS) -> bool:
	if index < 0 or index >= slots:
		return false
	var action := "ability_%d" % (index + 1)
	if not InputMap.has_action(action):
		return false
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return true
	return false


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
## The READOUTS are repainted every tick, because a cooldown is a clock.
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
	for i in range(mini(skills.size(), MAX_DRAWN)):
		ids.append(_skill_id(skills[i]))
	if ids != _skill_ids:
		_skill_ids = ids
		_rebuild(skills)
	_update_readouts(body)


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
	for child in _overflow_box.get_children():
		child.queue_free()
	_slots.clear()
	_skills.clear()
	var total: int = mini(skills.size(), MAX_DRAWN)
	var keyed: int = mini(total, MAX_SLOTS)
	for i in range(total):
		var slot: Button = _build_slot(i, skills[i], slot_has_key(i))
		if i < MAX_SLOTS:
			_slots_box.add_child(slot)
		else:
			_overflow_box.add_child(slot)
		_slots.append(slot)
		_skills.append(skills[i])
	var over: int = total - keyed
	_overflow_box.visible = over > 0
	_slots_box.custom_minimum_size = Vector2(
		float(keyed) * SLOT_W + float(maxi(0, keyed - 1)) * GAP, SLOT_H)
	_overflow_box.custom_minimum_size = Vector2(
		float(over) * SLOT_W + float(maxi(0, over - 1)) * GAP, SLOT_H) if over > 0 else Vector2.ZERO
	_fit_rect(keyed, over)


func _build_slot(index: int, skill: Variant, keyed: bool = true) -> Button:
	var btn := Button.new()
	btn.name = "SkillSlot_%d" % index
	btn.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
	btn.focus_mode = Control.FOCUS_ALL
	btn.tooltip_text = _skill_detail(skill)
	# A control drawn ON the 3D world is a chip, never a private stylebox. The
	# plate is slate glass, not gold: twelve gold frames made the bar louder
	# than the world. Gold stays on the key glyph and the focus/pressed ring.
	UIStyles.apply_overlay_button(btn, UIStyles.COLORS.border, 1, "sm", "xs")

	var key := Label.new()
	key.name = "Key"
	# A slot past the eighth key has no key to print. An empty label, not a
	# number, so the bar never promises a press that casts nothing.
	key.text = str(index + 1) if keyed else ""
	key.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	key.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	key.position = Vector2(4, 1)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(key)

	# The cooldown readout: a veil over the chip and the seconds left. Both are
	# built once and only shown or hidden per tick, so a per-frame cooldown
	# never adds a node or re-resolves a theme.
	var veil := Panel.new()
	veil.name = "CooldownVeil"
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_theme_stylebox_override("panel", UIStyles.create_solid_style(
		UIStyles.COLORS.background_dark, "sm"))
	veil.visible = false
	btn.add_child(veil)

	var time_label := Label.new()
	time_label.name = "CooldownTime"
	time_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	time_label.offset_top = 14.0
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	time_label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	time_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	time_label.visible = false
	btn.add_child(time_label)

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

	# Draw order: the veil and its number sit ON TOP of the name, so the readout
	# is never hidden by the label it dims.
	btn.move_child(veil, btn.get_child_count() - 1)
	btn.move_child(time_label, btn.get_child_count() - 1)

	UIStyles.apply_accessibility(btn, "Cast %s" % _skill_name(skill), _skill_detail(skill))
	btn.pressed.connect(_on_slot_pressed.bind(index))
	return btn


## The three states a slot can be in, read from the skill itself every tick.
## COOLING owns the veil and the seconds; REFUSED (a `can_cast` false with no
## cooldown running) dims the chip and says so; READY paints neither. A skill
## with no authored cooldown is always READY -- `get_cooldown_remaining()` is 0
## for it, so there is no "ready" flag to keep in sync.
const STATE_READY := "ready"
const STATE_COOLING := "cooling"
const STATE_REFUSED := "refused"


func _update_readouts(body: Node) -> void:
	var cooling: int = 0
	for i in range(_slots.size()):
		var btn: Button = _slots[i]
		if not is_instance_valid(btn):
			continue
		var skill: Variant = _skills[i] if i < _skills.size() else null
		var remaining: float = _remaining_of(skill)
		var refusal: String = ""
		var state := STATE_READY
		if remaining > 0.0:
			state = STATE_COOLING
			cooling += 1
		else:
			refusal = _refusal_words(skill, body)
			if refusal != "":
				state = STATE_REFUSED
		_paint_slot(btn, skill, state, remaining, refusal, slot_has_key(i))
	var want_rate: float = COOLING_SEC if cooling > 0 else REFRESH_SEC
	if is_instance_valid(_timer) and not is_equal_approx(_timer.wait_time, want_rate):
		_timer.wait_time = want_rate


func _paint_slot(btn: Button, skill: Variant, state: String, remaining: float,
		refusal: String = "", keyed: bool = true) -> void:
	var veil := btn.get_node_or_null("CooldownVeil") as Control
	var time_label := btn.get_node_or_null("CooldownTime") as Label
	if veil != null:
		veil.visible = state == STATE_COOLING
		if veil.visible:
			var veil_tint := veil.modulate
			veil_tint.a = clampf(VEIL_ALPHA * _cooling_fraction(skill, remaining), 0.05, VEIL_ALPHA)
			veil.modulate = veil_tint
	if time_label != null:
		time_label.visible = state == STATE_COOLING
		if time_label.visible:
			time_label.text = _seconds_words(remaining)
	var tint := btn.modulate
	tint.a = BLOCKED_ALPHA if state == STATE_REFUSED else 1.0
	btn.modulate = tint
	# NOT OFFERED, not merely dimmed. A refused chip used to stay a LIVE press:
	# the press reached `use_skill`, which drops a cast it cannot make without a
	# word, so a level-1 hero pressing a level-10 skill got no cast, no damage
	# and no refusal (round 87, six presses). A Button the law refuses is
	# disabled, so the press cannot happen at all. Nothing is hidden by that:
	# the reason stays on the description and the tooltip below, and the a11y
	# row still publishes the slot with `disabled: true`, so a reader can always
	# learn WHY it is unavailable. COOLING stays pressable on purpose -- a
	# cooldown is a wait the player may re-press, not a lock.
	btn.disabled = state == STATE_REFUSED
	# A description is read aloud: one period between the detail and the state,
	# never the stutter a detail that already ends in one would make. The
	# refusal is the skill's own sentence, so the row and the cast door cannot
	# disagree about why a press did nothing.
	var detail := _skill_detail(skill)
	if detail.ends_with("."):
		detail = detail.substr(0, detail.length() - 1)
	# A slot past the keyed row is clickable but has no key. Say which one it is
	# instead of letting a reader look for a number that is not there.
	if not keyed:
		detail = "%s. No key: click the slot" % detail
	_set_description(btn, "%s. %s" % [detail, _state_words(state, remaining, refusal)])
	# The tooltip is the same sentence for a pointer: a refused slot must say the
	# reason on hover too, not only to a screen reader.
	var tip := detail
	if refusal != "":
		tip = "%s. %s" % [detail, _trim_period(refusal)]
	_set_tooltip(btn, tip)


## The veil shrinks with the clock, so a nearly-ready skill is nearly clear.
func _cooling_fraction(skill: Variant, remaining: float) -> float:
	var total: float = remaining
	if skill != null and skill is Object:
		var v: Variant = skill.get("cooldown")
		if v != null:
			total = maxf(float(v), remaining)
	return clampf(remaining / maxf(total, 0.001), 0.0, 1.0)


func _remaining_of(skill: Variant) -> float:
	if skill == null or not (skill is Object):
		return 0.0
	if not skill.has_method("get_cooldown_remaining"):
		return 0.0
	return maxf(0.0, float(skill.call("get_cooldown_remaining")))


## Why a slot refuses, in the skill's OWN words. `cast_refusal` is the one law
## (round 70), duck-typed with `call` so a skill, a fake or an older record that
## has only `can_cast` still works -- it gets the generic sentence. A body-less
## probe, or a skill with neither method, is not refused: silence is not a
## refusal, so the slot stays READY rather than inventing a state.
func _refusal_words(skill: Variant, body: Node) -> String:
	if skill == null or not (skill is Object) or body == null:
		return ""
	if skill.has_method("cast_refusal"):
		return str(skill.call("cast_refusal", body))
	if skill.has_method("can_cast") and not bool(skill.call("can_cast", body)):
		return GENERIC_REFUSAL
	return ""


func _trim_period(text: String) -> String:
	return text.substr(0, text.length() - 1) if text.ends_with(".") else text


## Rounded UP to the next tenth: a cooling slot must never read "0.0" while it
## still refuses a cast, and the number is what the player acts on.
func _seconds_words(remaining: float) -> String:
	if remaining >= 10.0:
		return "%d" % int(ceil(remaining))
	return "%.1f" % (ceil(maxf(remaining, 0.0) * 10.0) / 10.0)


func _state_words(state: String, remaining: float, refusal: String = "") -> String:
	if state == STATE_COOLING:
		return "Cooling, %s seconds left" % _seconds_words(remaining)
	if state == STATE_REFUSED:
		return _trim_period(refusal) if refusal != "" else _trim_period(GENERIC_REFUSAL)
	return "Ready"


## The description is the one live surface a screen reader and an agent row read;
## the name stays the stable "Cast <skill>" the a11y walk published already.
func _set_description(btn: Control, text: String) -> void:
	if "accessibility_description" in btn:
		btn.set("accessibility_description", text)


## Assigned only when it changed: a running cooldown ticks ten times a second
## and a tooltip write is a control property change.
func _set_tooltip(btn: Button, text: String) -> void:
	if btn.tooltip_text != text:
		btn.tooltip_text = text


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
	var btn: Control = _slots[index] if index >= 0 and index < _slots.size() else null
	if btn != null:
		btn.remove_meta(CAST_REFUSAL_META)
	var body := _local_body()
	if body == null or not body.has_method("use_skill"):
		return
	# The bar never asks the body for a slot it does not hold: a stale slot
	# index (a skill list that shrank between two polls) is dropped here rather
	# than cast as some other skill's number.
	var live: Variant = body.get("skillbar") if "skillbar" in body else null
	if live is Array and index >= (live as Array).size():
		return
	# The chip is disabled while the law refuses, but a press can still arrive
	# in the frame before a repaint (a cooldown that started somewhere else).
	# Ask the same sentence the slot paints, so the fall-through press is never
	# a silent no-op: the bar is a surface, and it does not forward a cast it
	# has just told the player is impossible.
	if live is Array:
		var words: String = _refusal_words((live as Array)[index], body)
		if words != "":
			if btn != null:
				btn.set_meta(CAST_REFUSAL_META, words)
			return
	# `use_skill` answers "" when the cast started and the refusal sentence
	# when it did not (the GCD gate, no mana, a dead body). Keep it on the
	# slot so the agent door can answer what happened.
	var answer: Variant = body.use_skill(index)
	if btn != null and answer is String and str(answer) != "":
		btn.set_meta(CAST_REFUSAL_META, str(answer))
