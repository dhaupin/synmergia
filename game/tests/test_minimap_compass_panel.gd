## test_minimap_compass_panel -- AAA UI pass 11 gates for the minimap widget
## and the compass heading tape.
##
## What this pins (measured headless on the real hud_layer.tscn in a
## SubViewport at both supported window classes):
##
##   A. THE HEADING READOUT FELL OFF THE CANVAS AT 800x450. The band carries
##      its degree cell LEFT of the centred 640 px tape. At 800 px wide only
##      80 px stand on each side of the tape, and the 100 px lead put the band
##      at x -20 and the "0 deg N" readout at x -14. The lead now never grows
##      past the gutter the strip gives it, so the band, the readout and every
##      chip stay inside the compass rect and the canvas.
##   B. ONE OWNER FOR EACH MAP TINT. The layer chip and the map dot for the
##      same layer each carried their own copy of the hue. Both now read the
##      same minimap constant, and the plaque/outline inks come from the one
##      palette (`UIStyles.COLORS.shadow` / `background` / `text_primary`)
##      instead of `Color.BLACK` and raw literals.
##   C. The plaque rows, the map chip, the zoom slider and the 12 layer chips
##      stay inside the minimap and carry spoken names.
##
## Run: godot --headless --path game --script res://tests/test_minimap_compass_panel.gd
## Exit 0 = every leg passed.
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const MINIMAP_SCRIPT := "res://ui/components/minimap.gd"
const COMPASS_SCRIPT := "res://ui/components/compass.gd"
const COMPASS_TAPE_SCRIPT := "res://ui/components/compass_tape.gd"
const CompassTape = preload("res://ui/components/compass_tape.gd")
const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(800, 450)]

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	for size in SIZES:
		await _measure_size(size)
	_leg_source_laws()
	print("MINIMAP_COMPASS_PANEL: %d passed, %d failed" % [_pass, _fail])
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


func _inside(rect: Rect2, box: Rect2) -> bool:
	return rect.position.x >= box.position.x - 0.25 and rect.position.y >= box.position.y - 0.25 \
		and rect.end.x <= box.end.x + 0.25 and rect.end.y <= box.end.y + 0.25


func _measure_size(size: Vector2) -> void:
	var label := "%dx%d" % [int(size.x), int(size.y)]
	var vp := SubViewport.new()
	vp.name = "MapCompassViewport_%d" % int(size.x)
	vp.size = Vector2i(int(size.x), int(size.y))
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var hud: Node = load(HUD_SCENE).instantiate()
	hud.name = "HudLayer"
	vp.add_child(hud)
	# The scene boots hidden (the world shows it); a hidden HUD does not sort
	# its containers, so show it before measuring.
	(hud as CanvasLayer).show()
	await _frames(6)

	var canvas := Rect2(Vector2.ZERO, size)
	var minimap := hud.get_node_or_null("Minimap") as Control
	var compass := hud.get_node_or_null("Compass") as Control
	_check(minimap != null and compass != null, "%s: the HUD mounts the minimap and the compass" % label)
	if minimap == null or compass == null:
		vp.queue_free()
		await _frames(2)
		return

	# ---- A. the compass strip and its heading tape ---------------------------
	# The compass is full-width and sits under the top chrome (menu bar ends
	# at y 68; the strip is 60..100 and its ink starts at y 68).
	var strip: Rect2 = compass.get_global_rect()
	_check(_inside(strip, canvas), "%s: the compass strip sits inside the canvas" % label, str(strip))
	await _frames(2)

	var heading := compass.get_node_or_null("HeadingLabel") as Label
	_check(heading != null, "%s: the compass builds its heading readout" % label)
	if heading != null:
		var hr: Rect2 = heading.get_global_rect()
		_check(_inside(hr, strip), "%s: the heading readout sits inside the compass strip" % label,
			"readout %s, strip %s" % [str(hr), str(strip)])
		var words := String(heading.text)
		var tail := words.get_slice(" ", words.get_slice_count(" ") - 1)
		_check(words.contains(char(176)) and CompassTape.POINTS.has(tail),
			"%s: the readout carries the degree sign and a cardinal word" % label, words)
		_check(heading.get_theme_font_size("font_size") == UIStyles.font_rung("small"),
			"%s: the readout draws at the small rung" % label, str(heading.get_theme_font_size("font_size")))
		_check(heading.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"%s: the readout wears the secondary palette ink" % label)

	var band := compass.find_child("TapeBand", true, false) as Control
	_check(band != null and band.visible, "%s: the tape band is drawn" % label)
	if band != null:
		var br: Rect2 = band.get_global_rect()
		_check(_inside(br, canvas), "%s: the tape band stays inside the canvas" % label, str(br))
		_check(br.position.y >= strip.position.y - 0.25 and br.end.y <= strip.end.y + 0.25,
			"%s: the tape band stays inside the 40 px compass strip" % label,
			"band %s, strip %s" % [str(br), str(strip)])
		if heading != null:
			# The label's line box is 23 px tall on a 26 px band: a 2 px standoff
			# covers the font ascent, and anything further is off the band.
			_check(br.grow(2.0).encloses(heading.get_global_rect()),
				"%s: the degree cell stands on the band it belongs to" % label,
				"readout %s, band %s" % [str(heading.get_global_rect()), str(br)])
		# NEGATIVE CONTROL: the pre-fix lead (unclamped HEADING_LEAD = 100)
		# puts the band left edge at (size.x - tape_w) / 2 - lead, which is
		# under 0 at 800 px wide. The fix is only meaningful there.
		var tape_w: float = minf(size.x, 640.0)
		var old_left: float = (size.x - tape_w) * 0.5 - 100.0
		_check(br.position.x >= 0.0, "%s: the band starts at or right of the canvas edge" % label,
			"band left %.1f (unclamped would be %.1f)" % [br.position.x, old_left])

	var chips := compass.find_child("TapeChips", true, false) as Control
	if chips != null:
		var spill: Array = []
		for child in chips.get_children():
			if child is Control and (child as Control).visible:
				var cr: Rect2 = (child as Control).get_global_rect()
				if not _inside(cr, strip):
					spill.append("%s %s" % [(child as Control).name, str(cr)])
		_check(spill.is_empty(), "%s: every visible bearing chip sits inside the compass strip (%s)" % [label, str(spill)])
	var ticks := compass.find_child("TapeTicks", true, false) as Control
	if ticks != null:
		var tick_spill: Array = []
		for child in ticks.get_children():
			if child is Control and (child as Control).visible:
				var tr: Rect2 = (child as Control).get_global_rect()
				if not _inside(tr, strip):
					tick_spill.append("%s %s" % [(child as Control).name, str(tr)])
		_check(tick_spill.is_empty(), "%s: every visible bearing tick sits inside the compass strip (%s)" % [label, str(tick_spill)])
	var marker := compass.get_node_or_null("CenterMarker") as Control
	_check(marker != null, "%s: the compass carries its dead-ahead marker" % label)

	# ---- B/C. the minimap widget -------------------------------------------
	var map_rect: Rect2 = minimap.get_global_rect()
	_check(_inside(map_rect, canvas), "%s: the minimap sits inside the canvas" % label, str(map_rect))
	var disk := minimap.find_child("Disk", true, false) as Control
	_check(disk != null and map_rect.encloses(disk.get_global_rect()),
		"%s: the map disk sits inside the minimap widget" % label,
		"disk %s, widget %s" % [str(disk.get_global_rect()) if disk != null else "<none>", str(map_rect)])
	var toggles := minimap.find_child("LayerToggles", true, false) as Control
	_check(toggles != null, "%s: the minimap carries its layer strip" % label)
	if toggles != null:
		var chip_count := 0
		var outside: Array = []
		var unstyled: Array = []
		var silent: Array = []
		var rows: Array = []
		for child in toggles.get_children():
			if not (child is Button) or not (child as Control).visible:
				continue
			var btn := child as Button
			chip_count += 1
			var r: Rect2 = btn.get_global_rect()
			if not map_rect.encloses(r):
				outside.append("%s %s" % [btn.name, str(r)])
			if not (btn.get_theme_stylebox("normal") is StyleBoxFlat) or btn.get_theme_stylebox("pressed") == null:
				unstyled.append(btn.name)
			if String(btn.get("accessibility_name")) == "":
				silent.append(btn.name)
			if not rows.has(r.position.y):
				rows.append(r.position.y)
		_check(chip_count == 12, "%s: the strip holds the 12 layer chips (%d)" % [label, chip_count])
		_check(outside.is_empty(), "%s: every layer chip paints inside the minimap (%s)" % [label, str(outside)])
		_check(rows.size() <= 2, "%s: the 12 chips fit in the plaque's two rows (%d)" % [label, rows.size()])
		_check(unstyled.is_empty(), "%s: every layer chip wears the overlay chip style (%s)" % [label, str(unstyled)])
		_check(silent.is_empty(), "%s: every layer chip carries its spoken name (%s)" % [label, str(silent)])

	var map_btn := minimap.find_child("MapButton", true, false) as Button
	_check(map_btn != null and map_btn.visible, "%s: the world-map chip is drawn" % label)
	if map_btn != null:
		_check(map_rect.encloses(map_btn.get_global_rect()),
			"%s: the map chip sits inside the minimap (%s)" % [label, str(map_btn.get_global_rect())])
		_check(String(map_btn.get("accessibility_name")) == "Open World Map",
			"%s: the map chip speaks its action" % label, String(map_btn.get("accessibility_name")))
	var slider := minimap.find_child("ZoomSlider", true, false) as Control
	_check(slider != null and map_rect.encloses(slider.get_global_rect()),
		"%s: the zoom slider sits inside the minimap" % label,
		str(slider.get_global_rect()) if slider != null else "<none>")

	# Plaque rows: the palette outline (the old raw Color.BLACK) and rung sizes.
	for nm in ["ZoneName", "FocusLabel", "TimeLabel"]:
		var lbl := minimap.find_child(nm, true, false) as Label
		_check(lbl != null and map_rect.encloses(lbl.get_global_rect()),
			"%s: plaque row %s sits inside the minimap" % [label, nm],
			str(lbl.get_global_rect()) if lbl != null else "<none>")
		if lbl != null:
			_check(lbl.get_theme_color("outline_color") == UIStyles.COLORS.shadow,
				"%s: %s outlines in the palette shadow ink (not a raw black)" % [label, nm])
			_check(lbl.get_theme_font_size("font_size") == UIStyles.font_rung("caption")
					or lbl.get_theme_font_size("font_size") == UIStyles.font_rung("small"),
				"%s: %s draws at a type rung" % [label, nm], str(lbl.get_theme_font_size("font_size")))

	vp.queue_free()
	await _frames(2)


## The source laws: one tint table for chips and dots, no raw inks.
func _leg_source_laws() -> void:
	var minimap_src := FileAccess.get_file_as_string(MINIMAP_SCRIPT)
	var compass_src := FileAccess.get_file_as_string(COMPASS_SCRIPT)
	_check(not minimap_src.contains("Color.BLACK"), "minimap.gd has no raw Color.BLACK ink")
	_check(not compass_src.contains("Color(1, 1, 1, 0.9)"),
		"compass.gd draws its centre marker from the palette, not a raw white")
	# The six layer hues exist once as constants and are never re-typed as
	# literals in the toggle table or the marker table.
	for tint in _tint_literals():
		_check(minimap_src.count(tint) == 1,
			"minimap.gd types the hue %s once (the shared tint constant)" % tint,
			"count=%d" % minimap_src.count(tint))
	_check(not FileAccess.get_file_as_string(COMPASS_TAPE_SCRIPT).contains("Color("),
		"compass_tape.gd stays free of raw colours")


func _tint_literals() -> Array:
	return [
		"Color(0.8, 1.0, 0.4)",
		"Color(0.65, 0.85, 1.0)",
		"Color(0.85, 0.7, 1.0)",
		"Color(0.95, 0.85, 0.5)",
		"Color(1.0, 0.78, 0.55)",
		"Color(0.55, 0.9, 0.95)",
	]


const UIStyles = preload("res://ui/components/ui_styles.gd")
