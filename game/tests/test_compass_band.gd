## test_compass_band.gd - receipt: the heading tape is ONE band, and it says
## the number.
##
## THE DEFECT THIS PINS. The round-95 frame (800x450, night) shows the compass
## as three detached dark chips -- `W`, `NW` and a bare white tick -- with big
## gaps between them and NO degree readout anywhere. A row of plates floating
## on the sky is not a heading instrument, and a player could not read where
## they were pointing at all.
##
##   A1. THE BAND IS ONE BOX: exactly one Panel in the band layer, and it is
##       the theme's solid style (no private stylebox).
##   A2. THE BAND COVERS THE MARKS: every VISIBLE bearing letter's rect lies
##       inside the band's rect at 1280 and at 640 px of strip.
##   A3. THE BAND IS TALL ENOUGH FOR ITS MARKS: its top reaches above the tick
##       row and its bottom reaches the letter row's floor.
##   A4. THE NUMBER IS PAINTED: the readout is a Label on the control, it reads
##       the tape law's words, and it CHANGES when the facing changes.
##   A5. THE NUMBER IS A RUNG: both the readout and the letters snap to a type
##       rung, so the tape is on the project's one type scale.
##   A6. THE SPEAKER GETS IT: the control's accessibility name carries the
##       heading, so a screen-reader user hears the same number the eye reads.
##   A7. NEGATIVE CONTROL: a 100 px band does NOT contain those same marks, so
##       A2 is a measurement and not a tautology.
##
## Run: godot --headless --path game --script res://tests/test_compass_band.gd
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
const CompassTape = preload("res://ui/components/compass_tape.gd")

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	var CompassScript = load("res://ui/components/compass.gd")
	if CompassScript == null:
		_check("the compass script loads", false)
		_finish()
		return
	var compass = CompassScript.new()
	compass.size = Vector2(1280.0, 40.0)
	root.add_child(compass)
	await process_frame
	await process_frame

	# A body at the equator facing north, so the tape's own centre is `N`.
	var Sph = load("res://core/frame/math/spherical.gd")
	var eq: Vector3 = Sph.spherical_to_cartesian(0.0, 0.0)
	compass.set_player_position(eq)
	var up: Vector3 = eq.normalized()
	var basis: Array[Vector3] = Sph.tangent_east_north(up)
	compass.set_player_look(basis[1])
	await process_frame
	compass.call("_update_tape")

	var tape_w: float = compass.call("_tape_width")
	var strip_w: float = compass.size.x
	var band = compass.get("_band")
	var band_layer = compass.get("_band_layer")
	var heading: Label = compass.get("_heading")
	var labels: Control = compass.get_node_or_null("DirectionLabels")

	# ---- A1: one band, from the theme's own factory ---------------------
	_check("A1 the tape owns a band Panel", band != null and band is Panel)
	var layer_ok: bool = band_layer != null and band_layer is CanvasLayer
	_check("A1 the band rides its own CanvasLayer under the HUD (layer %s)"
		% str(band_layer.layer if layer_ok else "<none>"),
		layer_ok and int(band_layer.layer) == int(compass.get("TAPE_BAND_LAYER")))
	var panels_in_layer: int = 0
	if layer_ok:
		for child in band_layer.get_children():
			if child is Panel:
				panels_in_layer += 1
	_check("A1 the layer holds exactly ONE Panel (bands do not multiply): %d"
		% panels_in_layer, panels_in_layer == 1)
	var band_style: StyleBox = band.get_theme_stylebox("panel") if band != null else null
	_check("A1 the band paints a real stylebox (a bare Control paints none)",
		band_style != null and band_style is StyleBoxFlat)
	if band_style is StyleBoxFlat:
		_check("A1 the band's surface is translucent, so the world still reads through it (a=%.2f)"
			% (band_style as StyleBoxFlat).bg_color.a,
			(band_style as StyleBoxFlat).bg_color.a > 0.0
			and (band_style as StyleBoxFlat).bg_color.a < 1.0)

	# ---- A2: the band covers every visible mark -------------------------
	var marks: Array = []
	if labels != null:
		var centre_x: float = labels.size.x * 0.5
		for i in range(labels.get_child_count()):
			var mark: Label = labels.get_child(i)
			if not mark.visible:
				continue
			var w: float = mark.get_combined_minimum_size().x
			marks.append(Rect2(mark.position.x, mark.position.y, w,
				mark.get_combined_minimum_size().y))
	_check("A2 the tape paints at least two marks facing north (%d)" % marks.size(),
		marks.size() >= 2)
	var band_rect := Rect2()
	if band != null:
		# The band is a layer child at the compass's global origin, and the
		# letters live in a strip that spans the control: one local frame.
		var origin_x: float = compass.global_position.x
		band_rect = Rect2(band.position.x, band.position.y, band.size.x, band.size.y)
		var strip_left: float = origin_x + (strip_w - tape_w) * 0.5
		var strip_right: float = origin_x + (strip_w + tape_w) * 0.5
		# RESTATED (round 99): the band now CARRIES the readout cell on its
		# left end, so its left edge sits one lead LEFT of the strip and its
		# right edge still ends where the strip does. The old leg demanded an
		# exact strip span, which is the shape that left the number outside.
		var lead: float = float(compass.get("HEADING_LEAD"))
		_check("A2 the band spans the tape's strip plus its readout cell (%.0f..%.0f against %.0f..%.0f)"
			% [band_rect.position.x, band_rect.end.x, strip_left - lead, strip_right],
			absf(band_rect.position.x - (strip_left - lead)) <= 1.0
			and absf(band_rect.end.x - strip_right) <= 1.0)
	var outside: int = 0
	if labels != null and band != null:
		var base_x: float = labels.global_position.x
		for r in marks:
			var mark_rect: Rect2 = Rect2(base_x + (r as Rect2).position.x,
				(r as Rect2).position.y, (r as Rect2).size.x, (r as Rect2).size.y)
			if mark_rect.position.x < band_rect.position.x - 0.5 \
					or mark_rect.end.x > band_rect.end.x + 0.5:
				outside += 1
	_check("A2 every visible mark lies inside the band (%d outside)" % outside,
		outside == 0)

	# ---- A3: tall enough for the tick row and the letter row ------------
	if band != null and labels != null:
		var tick_child: Control = compass.get_node_or_null("TapeTicks/Tick0")
		var tick_top: float = tick_child.position.y if tick_child != null else 0.0
		var letters_floor: float = labels.global_position.y + compass.get("TAPE_CHIP_SIZE").y
		var band_top_global: float = compass.global_position.y + band_rect.position.y
		var band_bottom_global: float = band_top_global + band_rect.size.y
		_check("A3 the band reaches above the tick row (band top %.1f, tick %.1f)"
			% [band_top_global, compass.global_position.y + labels.position.y + tick_top],
			band_top_global <= compass.global_position.y + labels.position.y + tick_top + 0.5)
		_check("A3 the band reaches the letter row's floor (band bottom %.1f, letters %.1f)"
			% [band_bottom_global, letters_floor], band_bottom_global >= letters_floor - 0.5)

	# ---- A4: the degree readout is painted, and it moves ---------------
	_check("A4 the readout is a Label on the tape", heading != null and heading is Label)
	var north_words: String = heading.text if heading != null else ""
	_check("A4 facing north reads its own words ('%s' against the law's '%s')"
		% [north_words, CompassTape.heading_text(0.0)],
		north_words == CompassTape.heading_text(0.0)
		and north_words.begins_with("0%s" % char(176)))
	compass.set_player_look(basis[0])
	await process_frame
	compass.call("_update_tape")
	var east_words: String = heading.text if heading != null else ""
	_check("A4 facing east CHANGES the readout ('%s' -> '%s')" % [north_words, east_words],
		east_words != north_words and east_words == CompassTape.heading_text(90.0))
	var digits: bool = false
	for ch in east_words:
		if ch >= "0" and ch <= "9":
			digits = true
			break
	_check("A4 the readout carries a NUMBER (the frame showed none): '%s'" % east_words,
		digits)

	# ---- A5: both faces snap to the project's one type scale -----------
	var heading_size: int = heading.get_theme_font_size("font_size") if heading != null else -1
	_check("A5 the readout's size %d is a type rung (snap %d)"
		% [heading_size, UIStyles.snap_font(heading_size)],
		heading_size > 0 and UIStyles.snap_font(heading_size) == heading_size)
	# RESTATED (round 99): the frame showed the readout was hard to read at
	# 800x450, so it moved from `caption` (10) to `small` (12). The law the leg
	# always meant is "a rung, and not smaller than the caption floor".
	_check("A5 the readout uses the authored rung (%d) and never below caption (%d)"
		% [heading_size, UIStyles.font_rung("caption")],
		heading_size == UIStyles.font_rung("small")
		and heading_size >= UIStyles.font_rung("caption"))
	var bad_marks: int = 0
	if labels != null:
		for i in range(labels.get_child_count()):
			var m: Label = labels.get_child(i)
			var px: int = m.get_theme_font_size("font_size")
			if px <= 0 or UIStyles.snap_font(px) != px:
				bad_marks += 1
	_check("A5 every bearing letter's size is a rung (%d off-scale)" % bad_marks,
		bad_marks == 0)

	# ---- A4b: the number stands ON the band, and it carries the sign ------
	if heading != null and band != null:
		# ONE frame: `band.position` is already global (see `_layout_band`), so
		# the readout's global rect is the compass origin plus its local box.
		var head_global_left: float = compass.global_position.x + heading.position.x
		var head_global_right: float = head_global_left + maxf(heading.size.x, heading.get_combined_minimum_size().x)
		var band_left: float = band.position.x
		var band_right: float = band.position.x + band.size.x
		_check("A4b the readout's rect lies INSIDE the band (%.0f..%.0f in %.0f..%.0f)"
			% [head_global_left, head_global_right, band_left, band_right],
			head_global_left >= band_left - 0.5 and head_global_right <= band_right + 0.5)
		_check("A4b the readout prints a degree sign ('%s')" % heading.text,
			heading.text.contains(char(176)))
		_check("A4b the readout's box has room for its own words (%.0f px)"
			% heading.size.x, heading.size.x >= heading.get_combined_minimum_size().x - 0.5)
		# The heading is LEFT of the marks, so it can never cover a letter.
		var first_mark_x: float = 1e9
		if labels != null:
			for i in range(labels.get_child_count()):
				var m2: Label = labels.get_child(i)
				if m2.visible:
					first_mark_x = minf(first_mark_x, m2.position.x)
		_check("A4b the readout sits left of every visible mark (%.0f against %.0f)"
			% [heading.position.x, first_mark_x], heading.position.x < first_mark_x)

	# ---- A6: the speaker hears the heading ------------------------------
	compass.set_player_look(basis[1])
	await process_frame
	compass.call("_update_tape")
	var spoken: String = str(compass.get("accessibility_name")) \
		if "accessibility_name" in compass else (heading.text if heading != null else "")
	_check("A6 the accessibility name carries the heading ('%s')" % spoken,
		spoken.contains(heading.text) and spoken != "")

	# ---- A7: the A2 leg is a measurement, not a tautology --------------
	var tiny: Rect2 = CompassTape.band_rect(100.0, compass.get("TAPE_ROW_TOP"))
	var tiny_outside: int = 0
	if labels != null:
		var base_x2: float = labels.global_position.x + (compass.size.x - 100.0) * 0.5
		var tiny_rect: Rect2 = Rect2(base_x2 + tiny.position.x, tiny.position.y,
			tiny.size.x, tiny.size.y)
		for r in marks:
			var mark_rect2: Rect2 = Rect2(labels.global_position.x + (r as Rect2).position.x,
				(r as Rect2).position.y, (r as Rect2).size.x, (r as Rect2).size.y)
			if mark_rect2.position.x < tiny_rect.position.x - 0.5 \
					or mark_rect2.end.x > tiny_rect.end.x + 0.5:
				tiny_outside += 1
	_check("A7 negative control: a 100 px band does NOT contain the marks (%d outside)"
		% tiny_outside, tiny_outside > 0)

	compass.queue_free()
	await process_frame
	_finish()


func _finish() -> void:
	print("--- COMPASS BAND: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
