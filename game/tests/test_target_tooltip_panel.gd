## test_target_tooltip_panel -- AAA UI pass 11 gates for the target frame and
## the tooltip family (TooltipManager + the TargetTooltip card).
##
## Measured defects these legs carry:
##
##   A. TARGET FRAME READOUT ON BARE WORLD. The frame had no plate behind its
##      rows, a long name pushed the level out (no clip), the cast block was a
##      plain Control with 0 minimum height (its rows drew over the buff rows),
##      and interrupt_cast painted the cast bar with the dead
##      add_theme_color_override("fill") key (a ProgressBar fill is a STYLEBOX).
##   B. TOOLTIP COLOURS AND GAPS WERE RAW LITERALS. Requires Level, Cooldown
##      and PvP Enabled carried Color(...) literals, the toast started from
##      Color(1,1,1,0), and _add_spacer(5) was off the spacing rungs.
##   C. THE TARGET TOOLTIP CARD RAN OFF THE SCREEN. Anchored centre-right with
##      a +500 bottom offset it ended at y 860 on a 720 px canvas, its buttons
##      were 32 px (under the tap floor), open_sticky() appended a second copy
##      of the whole body on every call, and a rate-limit flash mutated the
##      shared stylebox's bg_color with a raw Color literal.
##
## Run: godot --headless --path game --script res://tests/test_target_tooltip_panel.gd
extends SceneTree

const FRAME_PATH := "res://ui/components/target_frame.gd"
const TOOLTIP_PATH := "res://ui/components/tooltip_manager.gd"
const CARD_PATH := "res://ui/targeting/target_tooltip.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const CANVAS_720 := Rect2(0.0, 0.0, 1280.0, 720.0)
const CANVAS_450 := Rect2(0.0, 0.0, 800.0, 450.0)
## The authored target frame rect at 1280x720 (PRESET_CENTER_TOP -200..200,
## 108..308); pinned by test_combat_hud_panel and test_hud_layout.
const TARGET_RECT_720 := Rect2(440.0, 108.0, 400.0, 200.0)
const TARGET_RECT_450 := Rect2(200.0, 108.0, 400.0, 200.0)

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("TARGET_TOOLTIP_PANEL: %d passed, %d failed" % [_pass, _fail])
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


func _stage(size: Vector2) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(int(size.x), int(size.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	return vp


func _inside(rect: Rect2, canvas: Rect2) -> bool:
	return rect.position.x >= canvas.position.x - 0.5 \
		and rect.position.y >= canvas.position.y - 0.5 \
		and rect.end.x <= canvas.end.x + 0.5 \
		and rect.end.y <= canvas.end.y + 0.5


func _run() -> void:
	await _leg_target_frame()
	await _leg_tooltip_manager()
	await _leg_target_tooltip_card()
	_leg_source_laws()


## ---------------------------------------------------------------------------
## A. TargetFrame
## ---------------------------------------------------------------------------

func _mounted_frame(vp: Node) -> Control:
	var frame: Control = load(FRAME_PATH).new()
	vp.add_child(frame)
	return frame


func _leg_target_frame() -> void:
	var frame_script: GDScript = load(FRAME_PATH)
	_check(frame_script != null, "target_frame.gd loads")
	if frame_script == null:
		return

	for spec in [[Vector2(1280, 720), TARGET_RECT_720, CANVAS_720], [Vector2(800, 450), TARGET_RECT_450, CANVAS_450]]:
		var vp := _stage(spec[0])
		var frame := _mounted_frame(vp)
		var canvas: Rect2 = spec[2]
		var want: Rect2 = spec[1]
		frame.set_target({
			"id": "boar", "schema_id": "enemy", "name": "Thistle Boar", "level": 7,
			"health": 30, "max_health": 60, "relation": "hostile",
			"class": "Beast", "guild": "The Wilds",
		})
		await _frames(4)
		var rect: Rect2 = frame.get_global_rect()
		var label := "%dx%d" % [int(spec[0].x), int(spec[0].y)]
		_check(rect.position.distance_to(want.position) <= 0.5 and rect.size.distance_to(want.size) <= 0.5,
			"%s: the target frame keeps its authored rect (pinned by HUD layout)" % label,
			str(rect))
		_check(_inside(rect, canvas), "%s: the target frame sits inside the canvas" % label, str(rect))

		var plate := frame.find_child("Plate", true, false) as Control
		_check(plate != null, "%s: the readout sits on a Plate (not bare text over the world)" % label)
		if plate != null:
			var plate_rect: Rect2 = plate.get_global_rect()
			_check(plate_rect.position.x >= rect.position.x - 0.5 and plate_rect.end.x <= rect.end.x + 0.5
					and plate_rect.position.y >= rect.position.y - 0.5 and plate_rect.end.y <= rect.end.y + 0.5,
				"%s: the plate hugs the rows inside the authored rect" % label,
				"plate %s, frame %s" % [str(plate_rect), str(rect)])
			_check(plate_rect.size.y > 0.0 and plate_rect.size.y < rect.size.y - 0.5,
				"%s: the plate is content-tight, not the whole 200 px rect" % label,
				"h=%.1f" % plate_rect.size.y)
			var sb := plate.get_theme_stylebox("panel") as StyleBoxFlat
			_check(sb != null and sb.bg_color.a > 0.5,
				"%s: the plate draws a real panel background" % label)

		var name_label := frame.get("_name_label") as Label
		_check(name_label != null and name_label.clip_text
				and name_label.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"%s: the name trims with an ellipsis instead of pushing the level out" % label)
		if plate != null:
			_check(name_label != null and plate.get_global_rect().grow(0.5).encloses(name_label.get_global_rect()),
				"%s: the name label paints inside the plate" % label,
				str(name_label.get_global_rect()) if name_label != null else "<none>")

		if label == "1280x720":
			# A long name and guild still fit: nothing spills past the plate.
			frame.set_target({
				"id": "long", "schema_id": "enemy",
				"name": "Ancient Clockwork Colossus of the Shattered Spire",
				"level": 60, "health": 5000, "max_health": 5000,
				"guild": "The Order of the Endless Archive", "class": "Construct",
			})
			await _frames(3)
			var long_bad: Array = []
			var plate_now: Rect2 = plate.get_global_rect() if plate != null else Rect2()
			for nm in ["_name_label", "_level_label", "_class_label", "_guild_label"]:
				var lbl := frame.get(nm) as Label
				if lbl != null and lbl.is_visible_in_tree():
					if not plate_now.grow(0.5).encloses(lbl.get_global_rect()):
						long_bad.append("%s %s" % [nm, str(lbl.get_global_rect())])
			_check(long_bad.is_empty(), "a long name and guild stay inside the plate (%s)" % str(long_bad))
			_check(plate_now.end.x <= rect.end.x + 0.5, "the plate never grows past the 400 px frame width",
				"plate %s" % str(plate_now))

			# The cast block takes real height above the rows below it.
			frame.start_cast("A Very Long Incantation of the Clockwork Saint", 2.0, true)
			await _frames(3)
			var cast_box := frame.get("_cast_container") as Control
			var indicator := frame.get("_interruptible_indicator") as TextureRect
			var cast_bar := frame.get("_cast_bar") as ProgressBar
			_check(cast_box != null and cast_box.visible, "start_cast shows the cast block")
			if cast_box != null:
				var cr: Rect2 = cast_box.get_global_rect()
				_check(cr.size.y > 0.0, "the cast block takes real height (its rows no longer sit on the buff rows)",
					"h=%.1f" % cr.size.y)
				plate_now = plate.get_global_rect() if plate != null else Rect2()
				_check(plate_now.grow(0.5).encloses(cr), "the cast block paints inside the plate",
					"cast %s, plate %s" % [str(cr), str(plate_now)])
			_check(indicator != null and indicator.modulate.is_equal_approx(UIStyles.COLORS.warning),
				"an interruptible cast tints its indicator through the real modulate property",
				str(indicator.modulate) if indicator != null else "<none>")
			var cast_label := frame.get("_cast_label") as Label
			_check(cast_label != null and cast_label.clip_text, "a long cast name trims instead of pushing the indicator out")

			# interrupt_cast repaints the bar through the bar law (a STYLEBOX).
			frame.interrupt_cast()
			var fill := cast_bar.get_theme_stylebox("fill") as StyleBoxFlat if cast_bar != null else null
			_check(fill != null and fill.bg_color.is_equal_approx(UIStyles.COLORS.error),
				"interrupt_cast paints the bar's fill red (no inert fill colour override)",
				str(fill.bg_color) if fill != null else "<none>")
			await create_timer(0.6).timeout
			fill = cast_bar.get_theme_stylebox("fill") as StyleBoxFlat if cast_bar != null else null
			_check(fill != null and fill.bg_color.is_equal_approx(UIStyles.COLORS.accent_gold),
				"after the interruption the cast bar returns to the gold cast fill",
				str(fill.bg_color) if fill != null else "<none>")
			_check(not cast_box.visible, "stop_cast hides the cast block again")

			# Tooltip payload carries the fields the tooltip builders read.
			frame.set_target({
				"id": "guard", "schema_id": "enemy", "name": "Town Guard", "level": 12,
				"health": 300, "max_health": 300, "description": "Keeps the peace.",
			})
			await _frames(3)
			var tip: Dictionary = frame.call("_target_tooltip_data")
			_check(String(tip.get("name", "")) == "Town Guard" and String(tip.get("kind", "")) == "npc",
				"the inspect payload names the target and its kind", str(tip))
			_check(int(tip.get("health", -1)) == 300 and int(tip.get("max_health", -1)) == 300,
				"the inspect payload carries live health and max health", str(tip))
			_check(int(tip.get("level", -1)) == 12, "the inspect payload carries the level")
			_check(String(tip.get("description", "")) == "Keeps the peace.",
				"the inspect payload carries the target's description", str(tip.get("description", "")))

		vp.queue_free()
		await process_frame


## ---------------------------------------------------------------------------
## B. TooltipManager: palette inks, rungs, placement inside the canvas
## ---------------------------------------------------------------------------

func _label_named(content: Control, text: String) -> Label:
	if content == null:
		return null
	for child in content.get_children():
		if child is Label and (child as Label).text == text:
			return child as Label
	return null


func _leg_tooltip_manager() -> void:
	var tm_script: GDScript = load(TOOLTIP_PATH)
	_check(tm_script != null, "tooltip_manager.gd loads")
	if tm_script == null:
		return
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())

	for spec in [[Vector2(1280, 720), CANVAS_720], [Vector2(800, 450), CANVAS_450]]:
		var vp := _stage(spec[0])
		var canvas: Rect2 = spec[1]
		var label := "%dx%d" % [int(spec[0].x), int(spec[0].y)]
		var tm: Control = tm_script.new()
		tm.name = "TooltipManager"
		vp.add_child(tm)
		var owner := Control.new()
		owner.name = "Owner"
		owner.position = Vector2(canvas.size.x - 70.0, canvas.size.y - 40.0)
		owner.size = Vector2(60, 30)
		vp.add_child(owner)
		await _frames(3)
		tm.call("apply_frame_size", spec[0], spec[0])

		var panel := tm.get("_panel") as Control
		var content := tm.get("_content") as Control
		_check(panel != null and content != null, "%s: the tooltip manager builds its panel and content" % label)
		if panel == null or content == null:
			vp.queue_free()
			await process_frame
			continue

		# Item tooltip: palette inks, rungs, and inside the frame at the corner.
		tm.call("show_item", {
			"name": "Soldier's Arming Sword", "type": "Weapon", "rarity": "rare",
			"required_level": 5, "stats": [{"name": "Strength", "value": 3}],
			"description": "A well-balanced blade carried by the village guard for a hundred years.",
			"soulbound": true, "stack_size": 3,
		}, owner)
		await _frames(2)
		var pr: Rect2 = panel.get_global_rect()
		_check(pr.size.x > 0.0 and pr.size.y > 0.0, "%s: the item tooltip draws a real panel" % label, str(pr))
		_check(_inside(pr, canvas), "%s: a tooltip owned by a bottom-right control stays inside the canvas" % label, str(pr))
		var req := _label_named(content, "Requires Level 5")
		_check(req != null and req.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.caution),
			"%s: 'Requires Level' uses the palette's caution ink" % label)
		var bound := _label_named(content, "Soulbound")
		_check(bound != null and bound.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.caution),
			"%s: 'Soulbound' uses the palette's caution ink" % label)
		var title := _label_named(content, "Soldier's Arming Sword")
		_check(title != null and title.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.text_primary) == false,
			"%s: the item title wears a tier ink, not body text" % label,
			str(title.get_theme_color("font_color")) if title != null else "<none>")

		# Ability tooltip: cooldown ink is the palette caution.
		tm.call("show_ability", {
			"name": "Fireball", "type": "Spell", "mana_cost": 20, "cooldown": 4.0,
			"range": 30.0, "cast_time": 2.0, "description": "Hurls a sphere of flame.",
		}, owner)
		await _frames(2)
		var cd := _label_named(content, "Cooldown: 4.0s")
		_check(cd != null and cd.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.caution),
			"%s: 'Cooldown' uses the palette's caution ink" % label)
		pr = panel.get_global_rect()
		_check(_inside(pr, canvas), "%s: the ability tooltip stays inside the canvas" % label, str(pr))

		# Player tooltip: PvP flag ink and payload fields.
		tm.call("show_player", {
			"name": "Aria", "guild": "Wardens", "level": 5, "class": "Mage",
			"health": 80, "max_health": 100, "pvp_enabled": true,
		}, owner)
		await _frames(2)
		var pvp := _label_named(content, "PvP Enabled")
		_check(pvp != null and pvp.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.caution),
			"%s: 'PvP Enabled' uses the palette's caution ink" % label)
		_check(_label_named(content, "Level 5 Mage") != null and _label_named(content, "Health: 80 / 100") != null,
			"%s: the player tooltip carries level, class and health" % label)
		pr = panel.get_global_rect()
		_check(_inside(pr, canvas), "%s: the player tooltip stays inside the canvas" % label, str(pr))

		# Placement law: a pointer at the extreme bottom-right corner flips
		# inside the bounds (negative control: the unclamped flip leaves it).
		var bounds := Rect2(8.0, 8.0, canvas.size.x - 16.0, canvas.size.y - 16.0)
		var panel_size := Vector2(240.0, 180.0)
		var placed: Vector2 = tm_script.call("place", panel_size, Rect2(), Vector2(canvas.size.x - 2.0, canvas.size.y - 2.0), bounds, 10.0)
		var placed_rect := Rect2(placed, panel_size)
		_check(bounds.grow(0.5).encloses(placed_rect),
			"%s: a tooltip following a pointer at the bottom-right corner stays inside the bounds" % label, str(placed_rect))
		# Negative control: a pointer reported past the frame would place the
		# panel wholly outside the bounds without the law's clamp.
		var far_pointer := Vector2(canvas.size.x + 150.0, canvas.size.y + 200.0)
		var raw_pos := far_pointer + Vector2(10.0, 10.0)
		_check(not bounds.grow(0.5).encloses(Rect2(raw_pos, panel_size)),
			"%s: negative control -- the unclamped placement leaves the bounds" % label)
		var clamped: Vector2 = tm_script.call("place", panel_size, Rect2(), far_pointer, bounds, 10.0)
		_check(bounds.grow(0.5).encloses(Rect2(clamped, panel_size)),
			"%s: the placement law clamps an out-of-frame pointer back inside" % label, str(Rect2(clamped, panel_size)))

		# The action door is at the tap floor.
		tm.call("attach", owner, func() -> Dictionary:
			return {"name": "Soldier's Arming Sword", "type": "Weapon", "rarity": "rare"}, "item",
			{"label": "Clear slot", "callable": func() -> void: pass})
		tm.call("_show_for", owner)
		await _frames(2)
		var action := content.find_child("TooltipAction", true, false) as Button
		_check(action != null and action.custom_minimum_size.y >= floor_h - 0.01,
			"%s: the tooltip action button is at the tap floor (%.0f px)" % [label, floor_h],
			str(action.custom_minimum_size) if action != null else "<none>")
		_check(action != null and action.size.y >= floor_h - 0.5,
			"%s: the tooltip action button draws at the floor height" % label,
			str(action.size) if action != null else "<none>")
		pr = panel.get_global_rect()
		_check(_inside(pr, canvas), "%s: the tooltip with an action row stays inside the canvas" % label, str(pr))

		tm.call("hide_tooltip")
		vp.queue_free()
		await process_frame


## ---------------------------------------------------------------------------
## C. TargetTooltip card
## ---------------------------------------------------------------------------

func _leg_target_tooltip_card() -> void:
	var card_script: GDScript = load(CARD_PATH)
	_check(card_script != null, "target_tooltip.gd loads")
	if card_script == null:
		return
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	for spec in [[Vector2(1280, 720), CANVAS_720], [Vector2(800, 450), CANVAS_450]]:
		var vp := _stage(spec[0])
		var canvas: Rect2 = spec[1]
		var label := "%dx%d" % [int(spec[0].x), int(spec[0].y)]
		var card: Control = card_script.new()
		card.name = "TargetTooltip"
		vp.add_child(card)
		await _frames(4)
		card.call("open_sticky")
		await _frames(3)
		var panel := card.get("_panel") as Control
		_check(panel != null, "%s: the card builds its panel" % label)
		if panel == null:
			vp.queue_free()
			await process_frame
			continue
		var pr: Rect2 = panel.get_global_rect()
		_check(pr.size.x > 0.0 and pr.size.y > 0.0, "%s: the card draws a real panel" % label, str(pr))
		_check(_inside(pr, canvas), "%s: the pinned card stays inside the canvas (it used to end at y 860)" % label, str(pr))
		# The card lives in the top-centre target slot: under the compass strip
		# and clear of the minimap column (top-right). A top-right anchor put it
		# straight over the minimap in the 1280x720 live frame.
		_check(pr.position.y >= 100.0,
			"%s: the card starts below the compass strip (top %.1f)" % [label, pr.position.y])
		var map_column := Rect2(canvas.size.x - 220.0, 0.0, 220.0, 300.0)
		_check(not pr.intersects(map_column),
			"%s: the card clears the minimap column (card %s, map %s)" % [label, str(pr), str(map_column)])
		var body := card.get("_vbox") as Control
		var headers := 0
		if body != null:
			for child in body.get_children():
				if child is HBoxContainer:
					headers += 1
		_check(headers == 1, "%s: pinning the card does not append a second header copy (%d)" % [label, headers])
		card.call("open_sticky")
		await _frames(2)
		if body != null:
			headers = 0
			for child in body.get_children():
				if child is HBoxContainer:
					headers += 1
		_check(headers == 1, "%s: a second open_sticky() still leaves one header (%d)" % [label, headers])
		for nm in ["CloseButton", "PinButton"]:
			var btn := panel.find_child(nm, true, false) as Button
			_check(btn != null and btn.custom_minimum_size.x >= floor_h - 0.01 and btn.custom_minimum_size.y >= floor_h - 0.01,
				"%s: the %s is a named button at the tap floor (%.0f px)" % [label, nm, floor_h],
				str(btn.custom_minimum_size) if btn != null else "<none>")
			_check(btn != null and String(btn.accessibility_name) != "",
				"%s: the %s speaks its name" % [label, nm])
		var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
		_check(sb != null and sb.border_color.is_equal_approx(UIStyles.COLORS.accent_gold),
			"%s: the card's border is the palette accent gold" % label)
		vp.queue_free()
		await process_frame

	# The HUD target frame owns the readout: with a HudLayer/TargetFrame in the
	# tree the legacy card stays hidden (the two target plates used to draw
	# over each other at the top-centre slot in the live 1280x720 frame).
	var vp2 := _stage(Vector2(1280, 720))
	var card2: Control = card_script.new()
	card2.name = "TargetTooltip"
	vp2.add_child(card2)
	await _frames(3)
	_check(not bool(card2.call("_hud_target_frame_present")),
		"1280x720: a bare tree has no HUD target frame")
	var hud_stub := Node.new()
	hud_stub.name = "HudLayer"
	var frame_stub := Control.new()
	frame_stub.name = "TargetFrame"
	hud_stub.add_child(frame_stub)
	root.add_child(hud_stub)
	await _frames(1)
	_check(bool(card2.call("_hud_target_frame_present")),
		"1280x720: a mounted HudLayer with a TargetFrame is detected")
	card2.call("open_sticky")
	await _frames(2)
	_check(not card2.visible,
		"1280x720: the legacy card stays hidden while the HUD target frame is mounted")
	hud_stub.queue_free()
	vp2.queue_free()
	await _frames(2)


## ---------------------------------------------------------------------------
## Source laws: no raw colour / stylebox literals in the three files
## ---------------------------------------------------------------------------

func _leg_source_laws() -> void:
	for path in [FRAME_PATH, TOOLTIP_PATH, CARD_PATH]:
		var src := FileAccess.get_file_as_string(path)
		# Ignore comment text: a raw literal in a comment explains the fix.
		var code := ""
		for line in src.split("\n"):
			var stripped := line.strip_edges()
			if stripped.begins_with("#"):
				continue
			code += line + "\n"
		_check(not code.contains("StyleBoxFlat.new("), "%s: no hand-built StyleBoxFlat" % path.get_file())
		_check(not code.contains("Color("), "%s: no raw Color(...) literal" % path.get_file())
		_check(not code.contains("add_theme_color_override(\"fill\"") and not code.contains("add_theme_color_override(\"modulate\""),
			"%s: no inert progress-bar fill or modulate override" % path.get_file())
	# The card renders on acquisition: without this it showed the build-time
	# placeholders ("Target" / "Lv.1") until a target_update arrived.
	var card_src := FileAccess.get_file_as_string(CARD_PATH)
	var acq_at := card_src.find("func _on_target_acquired")
	var acq_body := card_src.substr(acq_at, card_src.find("func _on_target_cleared", acq_at) - acq_at) if acq_at >= 0 else ""
	_check(acq_body != "" and acq_body.contains("_refresh_tooltip()"),
		"the tooltip refreshes its labels when a target is acquired", acq_body.strip_edges().substr(0, 60))
	_check(acq_body.contains("_hud_target_frame_present()"),
		"acquisition yields to the HUD target frame when it is mounted")
	# UIManager must not show the card at game start: with no target it painted
	# an empty card with the build-time placeholders over the HUD.
	var um_src := FileAccess.get_file_as_string("res://core/ui/ui_manager.gd")
	var show_at := um_src.find("func _show_game_ui")
	var show_body := um_src.substr(show_at, um_src.find("func _hide_game_ui", show_at) - show_at) if show_at >= 0 else ""
	_check(show_body != "" and not show_body.contains("_tooltip.show()"),
		"UIManager does not show the target card before a target exists")
