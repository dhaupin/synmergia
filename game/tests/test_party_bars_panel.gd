## test_party_bars_panel -- AAA UI pass 10 gate for the two HUD frames that
## ride the buff band and the top-left party column: buff_bar.gd and
## party_frames.gd.
##
## What this gate pins:
##   1. BuffBar: the empty law (nothing to show draws nothing), the labelled
##      rows, the compact countdown that FITS a 30 px icon, the countdown that
##      actually ticks (the old icon match compared a name add_buff never set,
##      so every timer stayed frozen), the effect name read from the id (not
##      "Unknown Effect"), the spoken name of each focusable icon, the tap-floor
##      filter chips, and the overflow "+N" label with the hidden names.
##   2. PartyFrames: the title row (gold caption heading, count, tap-floor
##      ready-check chip), member rows (name elision inside the 240 px frame,
##      numeric health readout gated with the bar as HPLabel, word markers
##      Leader/Ready, Dead/Offline state words, palette inks), the row stack
##      fitting 800x450 with five members, and text scaling that does not
##      compound on a second pass.
##
## Run: godot --headless --path game --script res://tests/test_party_bars_panel.gd
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const BUFF_BAR_PATH := "res://ui/components/buff_bar.gd"
const PARTY_FRAMES_PATH := "res://ui/components/party_frames.gd"

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("PARTY_BARS_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _stage(size: Vector2) -> Control:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = size
	root.add_child(stage)
	return stage


func _run() -> void:
	await _leg_buff_bar()
	await _leg_party_frames()


# ============================================================================
# BuffBar
# ============================================================================
func _leg_buff_bar() -> void:
	var script: Script = load(BUFF_BAR_PATH)
	_check(script != null, "buff_bar.gd loads")
	if script == null:
		return
	var stage := _stage(Vector2(1280, 720))
	var bar: Control = script.new()
	stage.add_child(bar)
	await _frames(2)
	# The widget runs a 0.5 s decrement timer; stop it so every countdown below
	# is driven by the test and never by wall-clock time.
	if bar._timer != null:
		bar._timer.stop()
	var surface: PanelContainer = bar._surface
	var buffs_row: Control = bar._buffs_row
	var debuffs_row: Control = bar._debuffs_row
	var filter_bar: Control = bar._filter_bar
	_check(surface != null and buffs_row != null and debuffs_row != null and filter_bar != null,
		"the widget builds its surface, two rows and filter bar")
	if surface == null or buffs_row == null or debuffs_row == null or filter_bar == null:
		stage.queue_free()
		await process_frame
		return

	# --- empty law -----------------------------------------------------------
	_check(not surface.visible and not buffs_row.visible and not debuffs_row.visible and not filter_bar.visible,
		"an empty effects list draws nothing")

	# --- compact countdown helper -------------------------------------------
	_check(str(script._compact_remaining(45.0)) == "45s", "45 s reads '45s'", str(script._compact_remaining(45.0)))
	_check(str(script._compact_remaining(90.0)) == "1:30", "90 s reads '1:30'", str(script._compact_remaining(90.0)))
	_check(str(script._compact_remaining(7200.0)) == "2h", "2 h reads '2h'", str(script._compact_remaining(7200.0)))
	_check(str(script._compact_remaining(0.0)) == "0s", "zero reads '0s'", str(script._compact_remaining(0.0)))

	# --- one buff, one debuff ------------------------------------------------
	bar.add_buff("buff_fury", null, 90.0, 2, false, true)
	bar.add_buff("debuff_poison", null, 5.0, 1, true, false)
	await _frames(1)
	_check(surface.visible and buffs_row.visible and debuffs_row.visible and filter_bar.visible,
		"effects show both rows and the filter chips")

	# Row captions: captions, not colons; semantic inks.
	var buffs_caption := buffs_row.find_child("BuffsCaption", true, false) as Label
	var debuffs_caption := debuffs_row.find_child("DebuffsCaption", true, false) as Label
	_check(buffs_caption != null and buffs_caption.text == "Buffs"
			and String(buffs_caption.theme_type_variation) == "CaptionLabel"
			and buffs_caption.get_theme_color("font_color") == UIStyles.COLORS.success,
		"the buff row caption is 'Buffs' in the CaptionLabel variation, success ink",
		buffs_caption.text if buffs_caption != null else "<none>")
	_check(debuffs_caption != null and debuffs_caption.text == "Debuffs"
			and String(debuffs_caption.theme_type_variation) == "CaptionLabel"
			and debuffs_caption.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the debuff row caption is 'Debuffs' in the CaptionLabel variation, error ink",
		debuffs_caption.text if debuffs_caption != null else "<none>")

	# Buff icon: id meta, resolved name in the tooltip, compact timer at the top.
	var buff_icon: TextureRect = bar._buff_container.get_child(0) as TextureRect
	var buff_timer := buff_icon.get_node_or_null("Timer") as Label if buff_icon != null else null
	_check(buff_icon != null and str(buff_icon.get_meta("effect_id", "")) == "buff_fury",
		"the icon records the effect id it was built for")
	if buff_icon != null:
		var buff_tip: String = str(buff_icon.tooltip_text)
		_check(buff_tip.contains("[b]Fury[/b]") and not buff_tip.contains("Unknown Effect"),
			"the tooltip names the effect from its id ('Fury', not 'Unknown Effect')", buff_tip.split("\n")[0])
		_check(buff_tip.contains("Stack: 2") and buff_tip.contains("Source: You") and buff_tip.contains("Duration: 1m 30s"),
			"the tooltip carries stack, source and the full duration words")
		_check(buff_timer != null and buff_timer.text == "1:30",
			"the icon shows the compact countdown '1:30'", buff_timer.text if buff_timer != null else "<none>")
		_check(buff_timer != null and buff_timer.clip_text and buff_timer.get_theme_constant("outline_size") == 2
				and buff_timer.get_theme_color("outline_color") == UIStyles.COLORS.shadow,
			"the countdown is clipped and outlined in the shadow ink for legibility over icon art")
		var spoken: String = str(buff_icon.get("accessibility_name")) if "accessibility_name" in buff_icon else ""
		_check(spoken == "Fury, buff", "the focusable icon speaks its name and kind", spoken)
		var desc: String = str(buff_icon.get("accessibility_description")) if "accessibility_description" in buff_icon else ""
		_check(desc.contains("1m 30s left") and desc.contains("stack of 2") and desc.contains("cast by you"),
			"the icon's description carries time left, stack and source", desc)

	# The countdown actually ticks: update_buff_duration AND the timer tick.
	bar.update_buff_duration("buff_fury", 60.2)
	_check(buff_timer != null and buff_timer.text == "1:01", "a new duration redraws the icon countdown",
		buff_timer.text if buff_timer != null else "<none>")
	bar._update_buffs()
	_check(buff_timer != null and buff_timer.text == "1:00",
		"the 0.5 s tick decrements the icon countdown (the old match left it frozen)",
		buff_timer.text if buff_timer != null else "<none>")
	bar.update_buff_duration("buff_fury", 4.6)
	_check(buff_timer != null and buff_timer.text == "5s", "a short timer reads '5s'",
		buff_timer.text if buff_timer != null else "<none>")

	# The debuff icon speaks debuff and shows its own timer.
	var debuff_icon: TextureRect = bar._debuff_container.get_child(0) as TextureRect
	_check(debuff_icon != null and str(debuff_icon.get_meta("effect_id", "")) == "debuff_poison",
		"the debuff icon records its effect id")
	if debuff_icon != null:
		var debuff_timer := debuff_icon.get_node_or_null("Timer") as Label
		_check(debuff_timer != null and debuff_timer.text == "5s",
			"the debuff icon shows '5s'", debuff_timer.text if debuff_timer != null else "<none>")
		var debuff_spoken: String = str(debuff_icon.get("accessibility_name")) if "accessibility_name" in debuff_icon else ""
		_check(debuff_spoken == "Poison, debuff", "the debuff icon speaks its kind", debuff_spoken)
		_check(str(debuff_icon.tooltip_text).contains("[b]Poison[/b]"),
			"the debuff tooltip names Poison")

	# --- filter chips on the tap floor --------------------------------------
	var mine := filter_bar.get_node_or_null("PlayerOnlyBtn") as Button
	var category := filter_bar.get_node_or_null("CategoryBtn") as Button
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	_check(mine != null and mine.custom_minimum_size.y >= floor_h - 0.01,
		"the Mine chip is at the tap floor", "h=%s floor=%s" % [str(mine.custom_minimum_size.y) if mine != null else "?", str(floor_h)])
	_check(category != null and category.custom_minimum_size.y >= floor_h - 0.01,
		"the category chip is at the tap floor", "h=%s" % (str(category.custom_minimum_size.y) if category != null else "?"))
	_check(mine != null and mine.custom_minimum_size.x >= 60.0 and category != null and category.custom_minimum_size.x >= 60.0,
		"both chips keep a readable minimum width")
	_check(filter_bar.get_global_rect().end.x <= surface.get_global_rect().end.x + 0.5,
		"the filter chips stay inside the surface width",
		"%s vs %s" % [str(filter_bar.get_global_rect().end.x), str(surface.get_global_rect().end.x)])
	# The chip floor is re-read on a window resize: a 500x648 boot baked 113 px
	# chips into the plate, and back at 1280x720 they stayed 113 tall.
	var bar_vp := bar.get_viewport()
	_check(bar_vp != null and bar_vp.size_changed.is_connected(Callable(bar, "_fit_surface")),
		"the effect plate listens for the window's resize to re-read its chip floor")
	if mine != null and category != null:
		mine.custom_minimum_size.y = 112.6
		category.custom_minimum_size.y = 112.6
		bar.resized.emit()
		await _frames(1)
		_check(absf(mine.custom_minimum_size.y - floor_h) <= 0.5 and absf(category.custom_minimum_size.y - floor_h) <= 0.5,
			"a stale 113 px floor returns to the live chip floor on resize",
			"mine=%s category=%s floor=%s" % [str(mine.custom_minimum_size.y), str(category.custom_minimum_size.y), str(floor_h)])

	# --- player-only filter still filters ------------------------------------
	bar.add_buff("buff_aura", null, 30.0, 1, false, false)
	await _frames(1)
	bar.set_filter_player_only(true)
	_check(bar._shown_counts() == Vector2i(1, 0), "Mine hides both buffs and debuffs you did not cast",
		str(bar._shown_counts()))
	bar.set_filter_player_only(false)

	# --- many buffs: overflow label + names, row stays inside the bar --------
	bar.remove_buff("buff_aura")
	bar.remove_buff("debuff_poison")
	bar.remove_buff("buff_fury")
	await _frames(1)
	_check(not surface.visible, "removing the last effect hides the chrome again")
	var many := ["buff_alpha", "buff_beta", "buff_gamma", "buff_delta", "buff_epsilon", "buff_zeta", "buff_eta", "buff_theta"]
	for id in many:
		bar.add_buff(id, null, 30.0)
	await _frames(2)
	var icons: Array = []
	for child in bar._buff_container.get_children():
		if child is TextureRect:
			icons.append(child)
	var more := bar._buff_container.find_child("MoreLabel", true, false) as Label
	var hidden_count := int(str(more.text).substr(1)) if more != null and str(more.text).begins_with("+") else 0
	_check(icons.size() >= 1 and icons.size() + hidden_count == many.size(),
		"eight buffs collapse into icons plus a '+N' label", "%d icons + %d hidden" % [icons.size(), hidden_count])
	_check(more != null and not str(more.tooltip_text).contains("Unknown Effect")
			and str(more.tooltip_text).split("\n").size() == hidden_count,
		"the '+N' tooltip names every hidden effect (no 'Unknown Effect')",
		str(more.tooltip_text).replace("\n", ", ") if more != null else "<none>")
	_check(more != null and str(more.get("accessibility_name")) == "%d more effects" % hidden_count,
		"the '+N' label speaks its count", str(more.get("accessibility_name")) if more != null else "<none>")
	_check(buffs_row.get_combined_minimum_size().x <= surface.size.x + 0.5,
		"the overflowed row stays inside the bar width",
		"row=%s bar=%s" % [str(buffs_row.get_combined_minimum_size().x), str(surface.size.x)])
	# Both rows at once: the plate's tallest state (filter chips + two icon rows).
	bar.add_buff("debuff_burn", null, 20.0, 1, true)
	await _frames(2)
	var surface_rect: Rect2 = surface.get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(surface_rect),
		"at 1280x720 the tallest plate is inside the canvas", str(surface_rect))
	_check(surface_rect.size.y <= float(UIStyles.space("xl") * 6),
		"the tallest plate (filter chips at the tap floor + two rows) stays under 6 xl rungs tall",
		"h=%d" % int(surface_rect.size.y))
	# The HUD band the scene reserves for the widget is the widget's own rect
	# (two icon rows + the tap-floor chips). The plate used to paint 8 px BELOW
	# it because the panel style added its own 4 px top and bottom padding.
	var band_rect: Rect2 = bar.get_global_rect()
	_check(surface_rect.position.y >= band_rect.position.y - 0.5 and surface_rect.end.y <= band_rect.end.y + 0.5,
		"the tallest plate stays inside the widget's two-row HUD band (plate %s, band %s)" % [str(surface_rect), str(band_rect)])

	# --- 800x450: the right-anchored widget and its plate stay on screen ----
	stage.size = Vector2(800, 450)
	await _frames(3)
	surface_rect = surface.get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(800, 450)).encloses(surface_rect),
		"at 800x450 the plate stays inside the canvas", str(surface_rect))

	# --- text scale does not compound on a second pass ----------------------
	var icon_after: TextureRect = bar._buff_container.get_child(0) as TextureRect
	var timer_after := icon_after.get_node_or_null("Timer") as Label if icon_after != null else null
	bar.update_accessibility_settings(false, 2.0, false)
	bar.update_accessibility_settings(false, 2.0, false)
	_check(timer_after != null and timer_after.get_theme_font_size("font_size") == UIStyles.font_rung("caption") * 2,
		"two 2x broadcasts leave the countdown at 2x, not 4x",
		"size=%d base=%d" % [timer_after.get_theme_font_size("font_size") if timer_after != null else -1, UIStyles.font_rung("caption")])
	bar.update_accessibility_settings(false, 1.0, false)
	_check(timer_after != null and timer_after.get_theme_font_size("font_size") == UIStyles.font_rung("caption"),
		"a 1x broadcast restores the caption rung")

	stage.queue_free()
	await _frames(2)


# ============================================================================
# PartyFrames
# ============================================================================
func _member(id: String, name_text: String, role: int, hp: int, max_hp: int, extra: Dictionary = {}) -> Dictionary:
	var m := {
		"player_id": id,
		"name": name_text,
		"class": "human_warrior",
		"level": 12,
		"health": hp,
		"max_health": max_hp,
		"mana": 50,
		"max_mana": 80,
		"role": role,
		"distance": 9.0,
		"is_leader": false,
		"ready_check": false,
	}
	for k in extra.keys():
		m[k] = extra[k]
	return m


func _leg_party_frames() -> void:
	var script: Script = load(PARTY_FRAMES_PATH)
	_check(script != null, "party_frames.gd loads")
	if script == null:
		return
	var stage := _stage(Vector2(1280, 720))
	var party: Control = script.new()
	stage.add_child(party)
	await _frames(2)
	_check(not party.visible, "an empty party hides the frames")

	var long_name := "Sir Bonesworth the Unbelievably Long-Named"
	var m0 := _member("p_bones", long_name, 0, 80, 100,
		{"is_leader": true, "ready_check": true, "class": "human_warrior"})
	m0["level"] = 12
	var m1 := _member("p_ash", "Ash", 1, 0, 100,
		{"distance": 45.0, "class": "human_cleric", "health": 0})
	m1["health"] = 0
	var m2 := _member("p_vex", "Vex", 2, 55, 100, {"distance": 0.0, "online": false})
	party.update_party([m0, m1, m2])
	await _frames(3)
	_check(party.visible and party.get_member_count() == 3, "three members show the frames",
		"visible=%s count=%d" % [str(party.visible), party.get_member_count()])

	var pc := party.get_node_or_null("PartyContainer") as VBoxContainer
	_check(pc != null, "PartyContainer sits at the root")
	if pc == null:
		stage.queue_free()
		await _frames(2)
		return

	# --- title row -----------------------------------------------------------
	var title_row := pc.get_node_or_null("TitleRow") as HBoxContainer
	_check(title_row != null, "the title row is named TitleRow")
	var title := pc.get_node_or_null("TitleRow/PartyTitle") as Label
	_check(title != null and title.text == "PARTY"
			and String(title.theme_type_variation) == "CaptionLabel"
			and title.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
		"the heading is 'PARTY' in the CaptionLabel variation, gold ink",
		title.text if title != null else "<none>")
	var count := pc.get_node_or_null("TitleRow/PartyCount") as Label
	_check(count != null and count.text == "3/5" and String(count.theme_type_variation) == "CaptionLabel",
		"the count reads 3/5 in the caption variation", count.text if count != null else "<none>")
	var ready := pc.get_node_or_null("TitleRow/ReadyCheckBtn") as Button
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	_check(ready != null and ready.custom_minimum_size.y >= floor_h - 0.01,
		"the Ready Check chip is at the tap floor",
		"h=%s floor=%s" % [str(ready.custom_minimum_size.y) if ready != null else "?", str(floor_h)])
	_check(ready != null and ready.has_theme_stylebox_override("normal")
			and ready.has_theme_stylebox_override("hover")
			and ready.has_theme_stylebox_override("pressed")
			and ready.has_theme_stylebox_override("focus"),
		"the Ready Check chip wears the overlay chip styles (no stock dialog button)")
	_check(ready != null and str(ready.get("accessibility_name")) == "Ready check",
		"the Ready Check chip speaks its name", str(ready.get("accessibility_name")) if ready != null else "<none>")

	# --- member 0: leader, ready, full health --------------------------------
	var f0 := party._member_containers[0] as PanelContainer
	_check(f0 != null and f0.visible, "the first member frame is visible")
	if f0 == null:
		stage.queue_free()
		await _frames(2)
		return
	var name0 := f0.find_child("NameLabel", true, false) as Label
	_check(name0 != null and name0.text == long_name and name0.clip_text
			and name0.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
			and name0.size_flags_horizontal == Control.SIZE_EXPAND_FILL,
		"the name is full text, clipped with an ellipsis, and takes the spare width",
		name0.text if name0 != null else "<none>")
	var level0 := f0.find_child("LevelLabel", true, false) as Label
	_check(level0 != null and level0.text == "Lv 12", "the level label reads 'Lv 12'",
		level0.text if level0 != null else "<none>")
	var leader0 := f0.find_child("LeaderIcon", true, false) as Label
	var ready0 := f0.find_child("ReadyIcon", true, false) as Label
	var state0 := f0.find_child("StateLabel", true, false) as Label
	_check(leader0 != null and leader0.text == "Leader"
			and leader0.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
		"the leader marker is the word 'Leader' in gold", leader0.text if leader0 != null else "<none>")
	_check(ready0 != null and ready0.text == "Ready"
			and ready0.get_theme_color("font_color") == UIStyles.COLORS.success,
		"the ready marker is the word 'Ready' in success ink", ready0.text if ready0 != null else "<none>")
	_check(state0 != null and state0.text == "", "a living member has no state word",
		state0.text if state0 != null else "<none>")
	var hp0 := f0.find_child("HPBar", true, false) as ProgressBar
	var hpl0 := f0.find_child("HPLabel", true, false) as Label
	var mp0 := f0.find_child("MPBar", true, false) as ProgressBar
	_check(hp0 != null and int(hp0.value) == 80 and int(hp0.max_value) == 100,
		"the health bar carries 80 of 100")
	_check(hpl0 != null and hpl0.text == "80/100", "the numeric health readout reads '80/100'",
		hpl0.text if hpl0 != null else "<none>")
	_check(mp0 != null and int(mp0.value) == 50 and int(mp0.max_value) == 80,
		"the mana bar carries 50 of 80")
	var spoken0: String = str(f0.get("accessibility_name")) if "accessibility_name" in f0 else ""
	_check(spoken0.contains("Sir Bonesworth") and spoken0.contains("Tank") and spoken0.contains("level 12")
			and spoken0.contains("80 of 100 health"),
		"the frame speaks name, role, level and health", spoken0)
	var hp_spoken: String = str(hp0.get("accessibility_name")) if hp0 != null and "accessibility_name" in hp0 else ""
	_check(hp_spoken.contains("health"), "the health bar speaks whose health it is", hp_spoken)

	# --- layout: the 240 px frame holds the long name inside the 260 px column
	_check(pc.get_combined_minimum_size().x <= party.size.x + 0.5,
		"the whole stack's minimum width stays inside the HUD column",
		"min_w=%s column=%s" % [str(pc.get_combined_minimum_size().x), str(party.size.x)])
	var info_col := f0.find_child("InfoColumn", true, false) as Control
	var name_row := f0.find_child("NameRow", true, false) as Control
	_check(info_col != null and name_row != null and name_row.get_combined_minimum_size().x <= info_col.size.x + 0.5,
		"the name row fits its info column (the long name elides instead of pushing)",
		"row=%s col=%s" % [str(name_row.get_combined_minimum_size().x) if name_row != null else "?", str(info_col.size.x) if info_col != null else "?"])
	_check(f0.get_combined_minimum_size().y >= script.FRAME_H - 0.5,
		"a member row keeps its authored 56 px floor", "h=%s" % str(f0.get_combined_minimum_size().y))

	# --- member 1: dead, out of range ----------------------------------------
	var f1 := party._member_containers[1] as PanelContainer
	var name1 := f1.find_child("NameLabel", true, false) as Label
	var state1 := f1.find_child("StateLabel", true, false) as Label
	var dist1 := f1.find_child("DistanceLabel", true, false) as Label
	var hpl1 := f1.find_child("HPLabel", true, false) as Label
	var hp1 := f1.find_child("HPBar", true, false) as ProgressBar
	_check(state1 != null and state1.text == "Dead"
			and state1.get_theme_color("font_color") == UIStyles.COLORS.error,
		"a member at 0 health shows the 'Dead' state word in error ink",
		state1.text if state1 != null else "<none>")
	_check(name1 != null and name1.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the dead member's name wears the error ink")
	_check(f1.modulate == UIStyles.COLORS.dim and dist1 != null and dist1.text == "45.0m"
			and dist1.get_theme_color("font_color") == UIStyles.COLORS.warning,
		"a member past 40 m dims and shows the distance in warning ink",
		dist1.text if dist1 != null else "<none>")
	_check(hpl1 != null and hpl1.text == "0/100", "the dead member's readout reads '0/100'",
		hpl1.text if hpl1 != null else "<none>")
	var fill1: StyleBoxFlat = hp1.get_theme_stylebox("fill") as StyleBoxFlat if hp1 != null else null
	_check(fill1 != null and fill1.bg_color == UIStyles.COLORS.error, "an empty health bar fills in error ink")
	_check(str(f1.get("accessibility_name")).contains("dead"),
		"the dead frame speaks its state", str(f1.get("accessibility_name")))

	# --- member 2: offline, in range -----------------------------------------
	var f2 := party._member_containers[2] as PanelContainer
	var state2 := f2.find_child("StateLabel", true, false) as Label
	var dist2 := f2.find_child("DistanceLabel", true, false) as Label
	_check(state2 != null and state2.text == "Offline"
			and state2.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
		"an offline member shows the 'Offline' state word", state2.text if state2 != null else "<none>")
	_check(f2.modulate == UIStyles.COLORS.dim and dist2 != null and dist2.text == "",
		"an offline member dims and shows no distance")
	_check(str(f2.get("accessibility_name")).contains("offline"),
		"the offline frame speaks its state", str(f2.get("accessibility_name")))

	# --- role words ----------------------------------------------------------
	_check(party._role_word(0) == "Tank" and party._role_word(1) == "Healer" and party._role_word(2) == "DPS",
		"the role words are Tank / Healer / DPS")

	# --- five members fit 800x450 and 1280x720 --------------------------------
	var five: Array = []
	for i in range(5):
		five.append(_member("p_five_%d" % i, "Member %d with a fairly long name" % i, i % 3, 60, 100,
			{"is_leader": i == 0, "ready_check": i == 1}))
	party.update_party(five)
	stage.size = Vector2(800, 450)
	await _frames(3)
	var canvas_small := Rect2(Vector2.ZERO, Vector2(800, 450))
	var pc_rect: Rect2 = pc.get_global_rect()
	_check(canvas_small.encloses(pc_rect), "five members fit inside the 800x450 canvas", str(pc_rect))
	var all_in := true
	for f in party._member_containers:
		if (f as Control).visible and not canvas_small.encloses((f as Control).get_global_rect()):
			all_in = false
	_check(all_in, "every visible member row sits inside 800x450")
	_check(pc.get_combined_minimum_size().x <= party.size.x + 0.5,
		"five long-named members still do not widen the column",
		"min_w=%s column=%s" % [str(pc.get_combined_minimum_size().x), str(party.size.x)])
	stage.size = Vector2(1280, 720)
	await _frames(3)
	_check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(pc.get_global_rect()),
		"and inside 1280x720", str(pc.get_global_rect()))

	# --- text scale does not compound on a second pass ----------------------
	var name5 := (party._member_containers[0] as Control).find_child("NameLabel", true, false) as Label
	var base_small: int = UIStyles.font_rung("small")
	party.update_accessibility_settings(false, 2.0, false)
	party.update_accessibility_settings(false, 2.0, false)
	_check(name5 != null and name5.get_theme_font_size("font_size") == base_small * 2,
		"two 2x broadcasts leave the name at 2x, not 4x",
		"size=%d base=%d" % [name5.get_theme_font_size("font_size") if name5 != null else -1, base_small])
	_check(ready != null and ready.get_theme_font_size("font_size") == UIStyles.font_rung("caption") * 2,
		"the Ready Check chip text follows the same scale")
	party.update_accessibility_settings(false, 1.0, false)
	_check(name5 != null and name5.get_theme_font_size("font_size") == base_small,
		"a 1x broadcast restores the small rung")

	# --- empty party hides again, count returns to 0/5 ----------------------
	party.update_party([])
	await _frames(2)
	_check(not party.visible and count != null and count.text == "0/5",
		"an empty party hides the frames and the count reads 0/5",
		count.text if count != null else "<none>")

	stage.queue_free()
	await _frames(2)
