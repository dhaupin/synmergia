## test_action_bar_panel -- AAA UI pass 11 gates for the action bar and the
## quick access (consumable) bar.
##
## Measured defects these legs carry:
##
##   A. THE PAGING ROW WAS THREE STOCK GODOT BUTTONS, 80x20. They sat under the
##      44 px finger floor and wore the engine default box beside the styled
##      slots. They are now overlay chips (UIStyles.apply_overlay_button) at the
##      tap floor, sized from the spacing rungs.
##   B. CLEARING A SLOT THREW A RUNTIME ERROR. update_slot(i, {}) assigned
##      `slot.disabled = false` on a PanelContainer, which has no such property,
##      so every empty-slot refresh (load_from_character on a fresh hero) raised
##      "Invalid assignment of property or key 'disabled'". The line is gone.
##   C. RAW COLOURS. `Color.BLACK` outlines, raw overlay tints, the raw spiral
##      textures and a 0.8-alpha full-rect low-stock block that hid the item art
##      and its stack count. Every colour now comes from UIStyles.COLORS, and
##      the low-stock tint sits UNDER the icon at a light alpha.
##   D. TEXT SCALE COMPOUNDED IN THE ACTION BAR. update_accessibility_settings
##      multiplied the CURRENT font size by the scale each pass (2x twice drew
##      4x) and ignored its text_scale argument. Both bars now read rung x scale.
##
## Run: godot --headless --path game --script res://tests/test_action_bar_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const AB_PATH := "res://ui/components/action_bar.gd"
const QAB_PATH := "res://ui/components/quick_access_bar.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0

var _ab_src: String = ""
var _qab_src: String = ""


func _initialize() -> void:
	await process_frame
	_ab_src = FileAccess.get_file_as_string(AB_PATH)
	_qab_src = FileAccess.get_file_as_string(QAB_PATH)
	await _leg_source_laws()
	for size in [Vector2(1280, 720), Vector2(800, 450)]:
		await _leg_action_bar(size)
		await _leg_quick_access(size)
	_leg_scale_law()
	print("ACTION_BAR_PANEL: %d passed, %d failed" % [_pass, _fail])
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


func _set_canvas(w: int, h: int) -> void:
	root.size = Vector2i(w, h)
	root.content_scale_size = Vector2i(w, h)
	for i in range(4):
		await process_frame


func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


## Every visible Control inside the panel plate must stay inside the plate.
func _overflowing(panel: Control) -> Array:
	var out: Array = []
	if panel == null:
		return out
	var plate: Rect2 = panel.get_global_rect()
	for node in panel.find_children("*", "Control", true, false):
		var c := node as Control
		if c == null or not c.visible:
			continue
		if c.top_level:
			continue
		if not plate.grow(0.5).encloses(c.get_global_rect()):
			out.append("%s %s" % [String(c.name), str(c.get_global_rect())])
	return out


func _plate_inside_canvas(bar: Control, size: Vector2) -> bool:
	var panel := bar.find_child("Panel", true, false) as Control
	if panel == null:
		return false
	return Rect2(Vector2.ZERO, size).grow(0.5).encloses(panel.get_global_rect())


func _leg_source_laws() -> void:
	for pair in [[AB_PATH, _ab_src], [QAB_PATH, _qab_src]]:
		var path := String(pair[0])
		var src := String(pair[1])
		var file := path.get_file()
		_check(not src.contains("StyleBoxFlat.new("), "%s builds no hand-made StyleBoxFlat" % file)
		_check(not src.contains("Color("), "%s writes no raw Color(...) literal" % file)
		_check(not src.contains("Color.BLACK"), "%s uses the shadow ink, not Color.BLACK" % file)
	_check(not _ab_src.contains("slot.disabled"), "the action bar never assigns a `disabled` property to a slot panel")
	_check(_ab_src.contains("UIStyles.apply_overlay_button(btn"), "the action bar paging buttons use the overlay chip factory")
	_check(_ab_src.contains("UIStyles.COLORS.shadow"), "the action bar outlines use the palette shadow ink")
	_check(_qab_src.contains("UIStyles.COLORS.shadow"), "the quick access outlines use the palette shadow ink")


func _mount(script_path: String) -> Control:
	var bar: Control = load(script_path).new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bar)
	await _frames(3)
	bar.call("open", "")
	await _frames(4)
	return bar


func _leg_action_bar(size: Vector2) -> void:
	print("--- ActionBar at %dx%d" % [int(size.x), int(size.y)])
	await _set_canvas(int(size.x), int(size.y))
	var bar: Control = await _mount(AB_PATH)
	var label := "%dx%d" % [int(size.x), int(size.y)]
	var panel := bar.find_child("Panel", true, false) as PanelContainer
	_check(panel != null and _plate_inside_canvas(bar, size),
		"%s: the action bar plate stays inside the canvas" % label,
		str(panel.get_global_rect()) if panel != null else "<no panel>")
	if panel == null:
		bar.queue_free()
		await _frames(2)
		return
	var overflow := _overflowing(panel)
	_check(overflow.is_empty(), "%s: every visible child sits inside the plate (%s)" % [label, str(overflow)])

	# --- page buttons: overlay chips at the tap floor ----------------------
	var floor_h := _floor()
	var page_problems: Array = []
	for i in range(3):
		var btn := bar.find_child("PageBtn_%d" % i, true, false) as Button
		if btn == null:
			page_problems.append("PageBtn_%d missing" % i)
			continue
		if btn.custom_minimum_size.y < floor_h - 0.01 or btn.size.y < floor_h - 0.01:
			page_problems.append("%s height %s < %.0f" % [btn.name, str(btn.size.y), floor_h])
		if not btn.has_theme_stylebox_override("normal") or not btn.has_theme_stylebox_override("pressed"):
			page_problems.append("%s unstyled" % btn.name)
		if not btn.has_theme_stylebox_override("focus"):
			page_problems.append("%s no focus ring" % btn.name)
		if String(btn.get("accessibility_name")) == "":
			page_problems.append("%s no spoken name" % btn.name)
		if btn.get_theme_font_size("font_size") != UIStyles.font_rung("caption"):
			page_problems.append("%s font %d" % [btn.name, btn.get_theme_font_size("font_size")])
	_check(page_problems.is_empty(), "%s: the three paging buttons are tap-floor overlay chips (%s)" % [label, str(page_problems)])
	# NEGATIVE CONTROL: the old 80x20 stock button is under the floor this leg
	# measures -- the floor check can fail.
	_check(20.0 < floor_h, "%s: control -- a 20 px tall button is under the tap floor (%.0f)" % [label, floor_h])

	var page_0 := bar.find_child("PageBtn_0", true, false) as Control
	var slot_0 := bar.find_child("Slot_0", true, false) as Control
	if page_0 != null and slot_0 != null:
		_check(page_0.get_global_rect().end.y <= slot_0.get_global_rect().position.y + 0.5,
			"%s: the paging row sits above the slot row" % label,
			"%s vs %s" % [str(page_0.get_global_rect()), str(slot_0.get_global_rect())])
	var bar_container := bar.find_child("BarContainer", true, false) as Control
	if bar_container != null:
		var outside_pages: Array = []
		for child in bar_container.get_children():
			if child is Control and (child as Control).visible:
				if not panel.get_global_rect().grow(0.5).encloses((child as Control).get_global_rect()):
					outside_pages.append(String(child.name))
		_check(outside_pages.is_empty(), "%s: every slot sits inside the plate (%s)" % [label, str(outside_pages)])

	# --- slots --------------------------------------------------------------
	var ring: Array = bar.get("_slots")
	_check(ring.size() == 12, "%s: twelve numbered slots are built (%d)" % [label, ring.size()])
	var ultimate := bar.find_child("UltimateSlot", true, false) as Control
	_check(ultimate != null, "%s: the signature slot is built beside the ring" % label)
	var bad_slots: Array = []
	for s in ring:
		var sc := s as Control
		if sc == null:
			continue
		if sc.custom_minimum_size.x < floor_h - 0.01 or sc.custom_minimum_size.y < floor_h - 0.01:
			bad_slots.append("%s %s" % [sc.name, str(sc.custom_minimum_size)])
		if not sc.has_theme_stylebox_override("panel"):
			bad_slots.append("%s no plate style" % sc.name)
	_check(bad_slots.is_empty(), "%s: every slot is a styled panel at the tap floor (%s)" % [label, str(bad_slots)])

	# --- filling and clearing a slot (the old clear raised a runtime error) --
	bar.call("update_slot", 0, {"skill_id": "x", "name": "Strike", "mana_cost": 5, "charges": 3})
	bar.call("update_slot", 1, {})
	await _frames(2)
	var s0 := ring[0] as Control
	var s1 := ring[1] as Control
	var body := s0.find_child("VBox", true, false) as Control
	if s0 != null and body != null:
		_check(body.get_global_rect().end.y <= panel.get_global_rect().end.y + 0.5,
			"%s: a filled slot's content stays inside the plate" % label)
	var icon0 := s0.find_child("Icon", true, false) as TextureRect
	var keybind0 := s0.find_child("Keybind", true, false) as Label
	_check(keybind0 != null and keybind0.text == "1", "%s: slot 1 keeps its number key label" % label,
		keybind0.text if keybind0 != null else "<none>")
	if keybind0 != null:
		var kr: Rect2 = keybind0.get_global_rect()
		_check(kr.size.y + 0.5 >= keybind0.get_combined_minimum_size().y,
			"%s: the key label is not vertically clipped (%.1f >= %.1f)" % [label, kr.size.y, keybind0.get_combined_minimum_size().y])
	var icon1 := s1.find_child("Icon", true, false) as TextureRect
	_check(icon1 != null and icon1.texture == null and icon1.modulate == UIStyles.COLORS.spent,
		"%s: clearing a slot empties its icon" % label)
	_check(String(s1.get("accessibility_name")).begins_with("Empty skill slot"),
		"%s: a cleared slot speaks itself as empty" % label, str(s1.get("accessibility_name")))
	var s0_name := String(s0.get("accessibility_name"))
	_check(s0_name.begins_with("Cast Strike"), "%s: a filled slot speaks the skill name" % label, s0_name)
	_check(icon0 != null, "%s: the slot icon node is present" % label)

	# Reduced motion: the glow only runs as an animation, never blocks layout.
	if bar.has_method("set_slot_cooldown"):
		bar.call("set_slot_cooldown", 0, 4.0, 10.0)
		bar.call("set_slot_range_indicator", 0, false)
		await _frames(1)
		var cd := s0.find_child("CooldownText", true, false) as Label
		_check(cd != null and cd.get_global_rect().size.y + 0.5 >= cd.get_combined_minimum_size().y,
			"%s: the cooldown text is not clipped" % label)
	var overflow_after := _overflowing(panel)
	_check(overflow_after.is_empty(), "%s: children stay inside the plate after updates (%s)" % [label, str(overflow_after)])
	bar.queue_free()
	await _frames(2)


func _leg_quick_access(size: Vector2) -> void:
	print("--- QuickAccessBar at %dx%d" % [int(size.x), int(size.y)])
	await _set_canvas(int(size.x), int(size.y))
	var bar: Control = await _mount(QAB_PATH)
	var label := "%dx%d" % [int(size.x), int(size.y)]
	var panel := bar.find_child("Panel", true, false) as PanelContainer
	_check(panel != null and _plate_inside_canvas(bar, size),
		"%s: the quick access plate stays inside the canvas" % label,
		str(panel.get_global_rect()) if panel != null else "<no panel>")
	if panel == null:
		bar.queue_free()
		await _frames(2)
		return
	var overflow := _overflowing(panel)
	_check(overflow.is_empty(), "%s: every visible child sits inside the plate (%s)" % [label, str(overflow)])

	var ring: Array = bar.get("_slots")
	_check(ring.size() == 6, "%s: six consumable slots are built (%d)" % [label, ring.size()])
	var floor_h := _floor()
	var bad_slots: Array = []
	for s in ring:
		var sc := s as Control
		if sc == null:
			continue
		if sc.custom_minimum_size.x < floor_h - 0.01 or sc.custom_minimum_size.y < floor_h - 0.01:
			bad_slots.append("%s %s" % [sc.name, str(sc.custom_minimum_size)])
		if not sc.has_theme_stylebox_override("panel"):
			bad_slots.append("%s no plate style" % sc.name)
	_check(bad_slots.is_empty(), "%s: every consumable slot is a styled panel at the tap floor (%s)" % [label, str(bad_slots)])

	# Low stock: the warning tint sits UNDER the icon row, at a light alpha.
	bar.call("set_slot_item", 0, {"id": "potion", "name": "Potion", "quantity": 2})
	bar.call("set_slot_item", 1, {})
	await _frames(2)
	var s0 := ring[0] as Control
	var warn := s0.find_child("LowStackWarning", true, false) as ColorRect
	var vbox := s0.find_child("VBox", true, false) as Control
	_check(warn != null and warn.visible, "%s: a low stack shows its warning tint" % label)
	if warn != null:
		_check(warn.color.a <= 0.3, "%s: the warning tint is light enough to read the item art through (a=%.2f)" % [label, warn.color.a])
		_check(warn.color.r == UIStyles.COLORS.warning.r and warn.color.g == UIStyles.COLORS.warning.g,
			"%s: the warning tint is the palette warning ink" % label)
		_check(vbox != null and warn.get_index() < vbox.get_index(),
			"%s: the warning tint draws under the icon row" % label)
	_check(String(s0.get("accessibility_name")).begins_with("Use Potion"),
		"%s: a filled slot speaks the item name" % label, str(s0.get("accessibility_name")))
	var s1 := ring[1] as Control
	_check(String(s1.get("accessibility_name")).begins_with("Empty item slot"),
		"%s: an empty slot speaks itself as empty" % label, str(s1.get("accessibility_name")))
	var stack0 := s0.find_child("StackCount", true, false) as Label
	_check(stack0 != null and stack0.text == "2" and stack0.get_global_rect().size.y + 0.5 >= stack0.get_combined_minimum_size().y,
		"%s: the stack count is drawn and not clipped" % label)
	var overflow_after := _overflowing(panel)
	_check(overflow_after.is_empty(), "%s: children stay inside the plate after updates (%s)" % [label, str(overflow_after)])
	bar.queue_free()
	await _frames(2)


## The scale law: base rung x scale, never current x scale; a 1x pass walks the
## size back to the rung.
func _leg_scale_law() -> void:
	print("--- text scale does not compound")
	await _set_canvas(1280, 720)
	var ab: Control = await _mount(AB_PATH)
	var ab_key := ab.find_child("Keybind", true, false) as Label
	var base_ab := UIStyles.font_rung("caption")
	_check(ab_key != null and ab_key.get_theme_font_size("font_size") == base_ab,
		"action bar keybind starts at the caption rung (%d)" % base_ab)
	ab.call("update_accessibility_settings", false, 2.0, false)
	ab.call("update_accessibility_settings", false, 2.0, false)
	_check(ab_key != null and ab_key.get_theme_font_size("font_size") == base_ab * 2,
		"two 2x passes on the action bar do not compound (%d)" % (ab_key.get_theme_font_size("font_size") if ab_key != null else -1))
	ab.call("update_accessibility_settings", false, 1.0, false)
	_check(ab_key != null and ab_key.get_theme_font_size("font_size") == base_ab,
		"a 1x pass walks the action bar back to the rung (%d)" % (ab_key.get_theme_font_size("font_size") if ab_key != null else -1))
	ab.queue_free()
	await _frames(2)

	var qab: Control = await _mount(QAB_PATH)
	var qab_key := qab.find_child("Keybind", true, false) as Label
	_check(qab_key != null and qab_key.get_theme_font_size("font_size") == base_ab,
		"quick access keybind starts at the caption rung")
	qab.call("update_accessibility_settings", false, 2.0, false)
	qab.call("update_accessibility_settings", false, 2.0, false)
	_check(qab_key != null and qab_key.get_theme_font_size("font_size") == base_ab * 2,
		"two 2x passes on the quick access bar do not compound (%d)" % (qab_key.get_theme_font_size("font_size") if qab_key != null else -1))
	qab.call("update_accessibility_settings", false, 1.0, false)
	_check(qab_key != null and qab_key.get_theme_font_size("font_size") == base_ab,
		"a 1x pass walks the quick access bar back to the rung (%d)" % (qab_key.get_theme_font_size("font_size") if qab_key != null else -1))
	qab.queue_free()
	await _frames(2)
