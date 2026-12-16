## SelfFrame - the player's OWN health, mana and experience readout.
##
## Round 59 measured the gap: the HUD published a TargetFrame, a BossHealthBar
## and PartyFrames, and no frame for the body the player IS. A level-1 Warrior
## read Max Health 200 / Mana 90 in the character sheet and saw no bar at all.
##
## The values are the LIVE body's own fields -- `health_component.current_health`
## (the component owns the damage path) with `max_health` beside it, then
## `current_mana` / `max_mana` and `experience` / `experience_to_next_level` on
## the shared PlayerBase. Nothing here invents a number, and the frame shows
## nothing while no local body exists (a menu, a lobby).
##
## Placement is the bottom-left band, above the chat dock: the bottom centre
## belongs to the skill bar and the top-left is the menu bar.
extends Control
class_name HudSelfFrame

const REFRESH_SEC: float = 0.25
## The frame's own size. Small on purpose: three bars and two numbers. 262, not
## 236: the caption column below is 60 px (the width of "Experience" at the
## caption rung), and the extra 26 px keeps the BARS the width they had before
## the column grew.
const FRAME_W: float = 262.0
const FRAME_H: float = 92.0
const EDGE: float = 12.0
## One caption column, wide enough for the longest caption ("Experience").
## A Label's minimum width is its text, so a 34 px column let "Experience"
## push its bar 13 px right of the Health and Mana bars.
const CAPTION_W: float = 60.0
## The chat dock's bar is 28 px at the bottom-left; this frame sits above it.
const CHAT_DOCK_H: float = 36.0
## What a row shows when the body carries no such quantity at all. A defined
## placeholder, never a blank: a blank readout reads as a missing value.
const XP_NO_DATA: String = "--"

var _body: Node = null
var _name_label: Label = null
var _level_label: Label = null
var _hp_bar: ProgressBar = null
var _mp_bar: ProgressBar = null
var _xp_bar: ProgressBar = null
var _hp_text: Label = null
var _mp_text: Label = null
var _xp_text: Label = null
var _timer: Timer = null


func _ready() -> void:
	name = "SelfFrame"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom-left, growing upward from above the chat dock. Anchors stay
	# top-left inside the band so the offsets ARE the rect.
	anchor_left = 0.0
	anchor_top = 1.0
	anchor_right = 0.0
	anchor_bottom = 1.0
	offset_left = EDGE
	offset_right = EDGE + FRAME_W
	offset_bottom = -CHAT_DOCK_H
	offset_top = -CHAT_DOCK_H - FRAME_H
	_build()
	_refresh()
	_timer = Timer.new()
	_timer.name = "SelfFrameTimer"
	_timer.wait_time = REFRESH_SEC
	_timer.one_shot = false
	_timer.timeout.connect(_refresh)
	add_child(_timer)
	_timer.start()


func _build() -> void:
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background_dark, UIStyles.COLORS.border, 1, "md", "sm"))
	add_child(panel)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.name = "Head"
	head.add_theme_constant_override("separation", UIStyles.space("sm"))
	box.add_child(head)

	_name_label = Label.new()
	_name_label.name = "Name"
	_name_label.text = ""
	_name_label.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_name_label.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_name_label)

	_level_label = Label.new()
	_level_label.name = "Level"
	_level_label.text = ""
	_level_label.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	_level_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	head.add_child(_level_label)

	_hp_bar = _add_row(box, "Health", "HPBar", UIStyles.COLORS.error)
	_hp_text = _last_row_text
	_mp_bar = _add_row(box, "Mana", "MPBar", UIStyles.COLORS.info)
	_mp_text = _last_row_text
	_xp_bar = _add_row(box, "Experience", "XPBar", UIStyles.COLORS.accent_gold)
	_xp_text = _last_row_text
	# Every row shows a value, the XP row too. Round 65's rendered frame read
	# Health `100 / 100` and Mana `100 / 100` beside a BLANK experience readout:
	# an empty label was kept visible only to hold the column, which reads as a
	# missing number, not as a deliberate one. The column stays 62 px, and the
	# value is the same shape as the two above it.

	# The frame is one group: a screen reader reaches the three named bars
	# (a11y_service publishes every ProgressBar as a row) and the name.
	UIStyles.apply_accessibility(self, "Your hero", "Your own health, mana and experience", Control.FOCUS_NONE)

## The readout Label of the row just added, so _build can keep or hide it.
var _last_row_text: Label = null


## A trough is a TINT OF ITS OWN ROW, never a grey -- one law for every pool
## bar in the game, authored in `UIStyles.bar_trough` (moved there when the
## target frame became its second caller). Its measured numbers live beside it.


## One labelled bar row: a caption, the bar (named for its meaning) and a
## "current / max" readout.
func _add_row(box: VBoxContainer, label: String, bar_name: String, fill: Color) -> ProgressBar:
	var row := HBoxContainer.new()
	row.name = bar_name + "Row"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	box.add_child(row)

	var caption := Label.new()
	caption.name = "Caption"
	caption.text = label
	caption.custom_minimum_size.x = CAPTION_W
	caption.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	caption.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(caption)

	var bar := ProgressBar.new()
	bar.name = bar_name
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.custom_minimum_size.y = 10.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# A trough the panel cannot swallow, and a trough that keeps a whisper of the
	# row's hue: `UIStyles.apply_pool_bar` states both. A grey trough made an
	# empty row read as disabled (round 67's 0 / 1000 experience row); a trough
	# that kept most of the fill's chroma made the same empty row read as a
	# FILLED bar of muted gold (round 77's rendered frame). The slot law lives in
	# `UIStyles.bar_trough` and the panel colour is read from the palette, so this
	# frame cannot drift from either.
	UIStyles.apply_pool_bar(bar, fill)
	UIStyles.apply_accessibility(bar, label, "Your current %s" % label.to_lower(), Control.FOCUS_NONE)
	row.add_child(bar)

	var readout := Label.new()
	readout.name = "Readout"
	readout.text = ""
	readout.custom_minimum_size.x = 62.0
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.add_theme_font_size_override("font_size", UIStyles.font_rung("caption"))
	readout.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	row.add_child(readout)
	_last_row_text = readout
	return bar


## The local body: PlayerManager's seat first (the authoritative one), the
## players group second (a probe or a script-mode boot may only have that).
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


func _refresh() -> void:
	var body := _local_body()
	if body == null:
		visible = false
		return
	# `in_world` is the body's own answer; a body that exists but is not in
	# the world yet (a boot frame) has nothing to report.
	if "in_world" in body and not bool(body.get("in_world")):
		visible = false
		return
	visible = true
	var shown_name: String = str(body.get("character_name")) if "character_name" in body else ""
	if shown_name.is_empty() and "display_name" in body:
		shown_name = str(body.get("display_name"))
	if shown_name.is_empty() or shown_name.to_lower() == "player":
		var gm := get_node_or_null("/root/GameManager")
		if gm != null and "selected_character_data" in gm:
			var cd = gm.get("selected_character_data")
			if cd != null:
				var chosen := ""
				if "display_name" in cd and str(cd.display_name) != "":
					chosen = str(cd.display_name)
				elif "character_name" in cd and str(cd.character_name) != "":
					chosen = str(cd.character_name)
				if chosen != "":
					shown_name = chosen
	_set_text(_name_label, shown_name if shown_name != "" else "Hero")
	var lv: int = int(body.get("level")) if "level" in body else 0
	_set_text(_level_label, "Lv %d" % lv if lv > 0 else "")
	var hp: int = 0
	var hp_max: int = int(body.get("max_health")) if "max_health" in body else 100
	var comp = body.get("health_component") if "health_component" in body else null
	if comp != null and is_instance_valid(comp):
		hp = int(comp.get("current_health"))
		hp_max = int(comp.get("max_health"))
	elif "current_health" in body:
		hp = int(body.get("current_health"))
	_hp_bar.max_value = maxf(1.0, float(hp_max))
	_hp_bar.value = float(hp)
	_set_text(_hp_text, "%d / %d" % [hp, hp_max])
	var mp: int = int(body.get("current_mana")) if "current_mana" in body else 0
	var mp_max: int = int(body.get("max_mana")) if "max_mana" in body else 1
	_mp_bar.max_value = maxf(1.0, float(mp_max))
	_mp_bar.value = float(mp)
	_set_text(_mp_text, "%d / %d" % [mp, mp_max])
	# One value law for the three rows: a readout is never blank. A body that
	# reports no next-level threshold still has a total to show (`N XP`), and a
	# body that reports no experience at all shows a defined placeholder, so a
	# blank label can never be mistaken for "zero".
	if "experience" in body:
		var xp: int = int(body.get("experience"))
		var xp_max: int = int(body.get("experience_to_next_level")) if "experience_to_next_level" in body else 0
		_xp_bar.max_value = maxf(1.0, float(xp_max))
		_xp_bar.value = float(xp)
		_set_text(_xp_text, "%d / %d" % [xp, xp_max] if xp_max > 0 else "%d XP" % xp)
	else:
		_xp_bar.max_value = 1.0
		_xp_bar.value = 0.0
		_set_text(_xp_text, XP_NO_DATA)


## A readout only relayouts when its words change: the 4 Hz refresh used to
## reassign every label each tick even when nothing moved.
func _set_text(label: Label, value: String) -> void:
	if label != null and label.text != value:
		label.text = value
