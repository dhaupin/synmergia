## test_sea_storm_pass12 - AAA UI pass 12: the storm, sea, horde and boss bars.
##
## Four HUD widgets that were "wire-only" got their finish checked in a live
## frame. What this gate pins:
##   1. StormBar: no raw Color() literals; a Plate from the panel factory;
##      named rows; the fog-bite ink and the calm ink are PALETTE entries
##      (font_color overrides, not modulate); the spoken name carries the
##      phase and the safe ring, and a bite says so.
##   2. SeaBar: no raw Color() literals; palette inks for band / breath /
##      drowning / pressure; the chip starts one gap UNDER the storm chip
##      (both used to sit at y 192 and painted over each other); the spoken
##      name carries band, breath and pressure; a dry body resets it.
##   3. HordeBar: set_horde_state({}) ends the encounter through hide_horde,
##      so active_horde_id() does not answer a hidden bar's old id.
##   4. BossHealthBar: a mechanic whose texture does not ship takes the
##      palette's MEANING colour instead of IconResolver's grey fallback (the
##      old blind load logged a missing-resource error and made the colour
##      branch dead code); icons carry stable names and their spoken tooltip.
##
## Run: godot --headless --path game --script res://tests/test_sea_storm_pass12.gd
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("SEA_STORM_PASS12: %d passed, %d failed" % [_pass, _fail])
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


func _raw_color_literals(path: String) -> Array:
	var hits: Array = []
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return hits
	var rx := RegEx.new()
	rx.compile("\\bColor\\s*\\(")
	var line_no := 0
	for line in text.split("\n"):
		line_no += 1
		if line.strip_edges().begins_with("#"):
			continue
		if rx.search(line) != null and not line.contains("add_theme_color_override") and not line.contains("font_color"):
			hits.append("%s:%d" % [path.get_file(), line_no])
	return hits


func _sea_body() -> Node:
	var scr := GDScript.new()
	scr.source_code = "extends Node\nvar _sea_wet := true\nvar _sea_band := 3\nvar _sea_depth := 55.0\nvar _sea_breath_s := 20.0\nvar _sea_breath_max := 45.0\nvar _sea_drowning_s := 0.0\nvar _sea_pressure := 3.5\n"
	scr.reload()
	return scr.new()


func _run() -> void:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = Vector2(1280, 720)
	root.add_child(stage)
	await _frames(2)

	await _leg_storm(stage)
	await _leg_sea(stage)
	await _leg_horde(stage)
	await _leg_boss(stage)

	stage.queue_free()
	await _frames(2)


func _leg_storm(stage: Control) -> void:
	var script: GDScript = load("res://ui/components/storm_bar.gd")
	var bar: Control = script.new()
	stage.add_child(bar)
	await _frames(2)
	_check(not bar.visible, "the storm chip starts hidden")
	var literals: Array = _raw_color_literals(script.resource_path)
	_check(literals.is_empty(), "storm_bar.gd holds no raw Color() literal", str(literals))
	var plate := bar.find_child("Plate", true, false) as PanelContainer
	_check(plate != null and plate.get_theme_stylebox("panel") is StyleBoxFlat
			and (plate.get_theme_stylebox("panel") as StyleBoxFlat).border_color == UIStyles.COLORS.info,
		"the storm plate is a factory panel with the palette's info border")
	var radius_bar := bar.find_child("RadiusBar", true, false) as ProgressBar
	_check(radius_bar != null and radius_bar.custom_minimum_size.y >= float(UIStyles.space("sm")),
		"the radius bar has an explicit rung height", str(radius_bar.custom_minimum_size) if radius_bar != null else "<none>")

	bar.call("show_storm", "royale_1", 5, 200.0)
	await _frames(1)
	_check(bar.visible, "a live bout shows the storm chip")
	var spoken_ready := str(bar.get("accessibility_name"))
	_check(spoken_ready.contains("LAST LIGHT") and spoken_ready.contains("Safe ring: 200 m"),
		"the calm chip speaks its title and safe ring", spoken_ready)
	bar.call("show_phase_advanced", 120.0, 1)
	await _frames(1)
	var spoken_armed := str(bar.get("accessibility_name"))
	_check(spoken_armed.contains("Phase 2 / 5") and spoken_armed.contains("Safe ring: 120 m"),
		"an armed chip speaks its phase and radius", spoken_armed)
	var radius_label := bar.find_child("RadiusLabel", true, false) as Label
	_check(radius_label != null and radius_label.text == "Safe ring: 120 m", "the radius row reads the safe ring",
		radius_label.text if radius_label != null else "<none>")
	_check(radius_label != null and radius_label.get_theme_color("font_color") == UIStyles.COLORS.text_primary,
		"the calm radius ink is the palette's primary text")
	bar.call("show_fog_bite")
	await _frames(1)
	_check(radius_label != null and radius_label.text.contains("BITES"), "a fog bite flashes the radius row",
		radius_label.text if radius_label != null else "<none>")
	_check(radius_label != null and radius_label.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the fog-bite ink is the palette's error red (not a raw Color literal)")
	_check(str(bar.get("accessibility_name")).contains("fog bites"),
		"a fog bite speaks itself", str(bar.get("accessibility_name")))
	bar.call("show_phase_advanced", 90.0, 2)
	await _frames(1)
	_check(radius_label != null and radius_label.text == "Safe ring: 90 m"
			and radius_label.get_theme_color("font_color") == UIStyles.COLORS.text_primary,
		"the next phase restores the calm radius text and ink")
	# The rect law: a 360x64 chip centred top at y 192 in a 1280x720 canvas.
	var r: Rect2 = bar.get_global_rect()
	_check(absf(r.position.x - 460.0) <= 0.5 and absf(r.position.y - 192.0) <= 0.5
			and absf(r.size.x - 360.0) <= 0.5 and absf(r.size.y - 64.0) <= 0.5,
		"the storm chip sits centred at (460, 192) 360x64", str(r))
	bar.call("hide_storm")
	await _frames(1)
	_check(not bar.visible, "the bout close hides the storm chip")
	bar.queue_free()
	await _frames(1)


func _leg_sea(stage: Control) -> void:
	var script: GDScript = load("res://ui/components/sea_bar.gd")
	var sea: Control = script.new()
	stage.add_child(sea)
	await _frames(2)
	_check(not sea.visible, "the sea chip starts hidden")
	var literals: Array = _raw_color_literals(script.resource_path)
	_check(literals.is_empty(), "sea_bar.gd holds no raw Color() literal", str(literals))
	var plate := sea.find_child("Plate", true, false) as PanelContainer
	_check(plate != null and plate.get_theme_stylebox("panel") is StyleBoxFlat
			and (plate.get_theme_stylebox("panel") as StyleBoxFlat).border_color == UIStyles.COLORS.info,
		"the sea plate is a factory panel with the palette's info border")
	var breath_bar := sea.find_child("BreathBar", true, false) as ProgressBar
	_check(breath_bar != null and breath_bar.custom_minimum_size.y >= float(UIStyles.space("sm")),
		"the breath bar has an explicit rung height", str(breath_bar.custom_minimum_size) if breath_bar != null else "<none>")

	var body := _sea_body()
	root.add_child(body)
	sea.call("update_from_body", body)
	await _frames(1)
	_check(sea.visible, "a wet body shows the sea chip")
	var band_label := sea.find_child("BandLabel", true, false) as Label
	var breath_label := sea.find_child("BreathLabel", true, false) as Label
	var pressure_label := sea.find_child("PressureLabel", true, false) as Label
	_check(band_label != null and band_label.get_theme_color("font_color") == UIStyles.COLORS.info,
		"the band ink is the palette's info blue")
	_check(breath_label != null and breath_label.get_theme_color("font_color") == UIStyles.COLORS.text_primary,
		"the breath ink is the palette's primary text")
	_check(pressure_label != null and pressure_label.get_theme_color("font_color") == UIStyles.COLORS.warning,
		"the pressure ink is the palette's warning amber")
	var spoken := str(sea.get("accessibility_name"))
	_check(spoken.contains("SQUEEZE") and spoken.contains("Breath 0:20") and spoken.contains("Pressure 3.5"),
		"the wet chip speaks band, breath and pressure", spoken)
	body.set("_sea_drowning_s", 2.0)
	sea.call("update_from_body", body)
	await _frames(1)
	_check(breath_label != null and breath_label.get_theme_color("font_color") == UIStyles.COLORS.error,
		"the drowning ink is the palette's error red")
	_check(str(sea.get("accessibility_name")).contains("Drowning"),
		"drowning speaks itself", str(sea.get("accessibility_name")))
	sea.call("update_from_body", null)
	await _frames(1)
	_check(not sea.visible and str(sea.get("accessibility_name")) == "Sea state",
		"a dry body hides the chip and resets its spoken name", str(sea.get("accessibility_name")))

	# Both chips live in the same centre-top column: the sea chip must clear
	# the storm chip, and both must sit inside the 1280x720 canvas.
	var storm_script: GDScript = load("res://ui/components/storm_bar.gd")
	var storm: Control = storm_script.new()
	stage.add_child(storm)
	await _frames(2)
	storm.call("show_storm", "royale_1", 5, 200.0)
	sea.call("update_from_body", body)
	await _frames(1)
	var sr: Rect2 = storm.get_global_rect()
	var er: Rect2 = sea.get_global_rect()
	_check(not sr.intersects(er), "the sea chip does not paint over the storm chip", "storm %s sea %s" % [str(sr), str(er)])
	_check(er.position.y >= sr.end.y + 8.0 - 0.5, "the sea chip starts one gap under the storm chip",
		"sea top %.1f storm bottom %.1f" % [er.position.y, sr.end.y])
	_check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(er), "the sea chip stays inside the 1280x720 canvas", str(er))
	body.queue_free()
	sea.queue_free()
	storm.queue_free()
	await _frames(1)


func _leg_horde(stage: Control) -> void:
	var script: GDScript = load("res://ui/components/horde_bar.gd")
	var bar: Control = script.new()
	stage.add_child(bar)
	await _frames(2)
	_check(not bar.visible, "the horde bar starts hidden")
	_check(str(bar.get("accessibility_name")) == "Horde", "the horde bar carries its base spoken name",
		str(bar.get("accessibility_name")))
	bar.call("show_horde_started", "horde_1", "zone_plains", 3)
	await _frames(1)
	_check(bar.visible and bar.call("active_horde_id") == "horde_1", "a started horde shows and answers its id")
	var spoken := str(bar.get("accessibility_name"))
	_check(spoken.contains("HORDE") and spoken.contains("Wave 0 / 3"), "the bar speaks the zone and the wave", spoken)
	bar.call("set_horde_state", {})
	await _frames(1)
	_check(not bar.visible, "an empty horde state hides the bar")
	_check(str(bar.call("active_horde_id")) == "", "an empty horde state clears the active id (no live bar answers an old id)",
		str(bar.call("active_horde_id")))
	bar.queue_free()
	await _frames(1)


func _leg_boss(stage: Control) -> void:
	var script: GDScript = load("res://ui/components/boss_health_bar.gd")
	var boss: Control = script.new()
	stage.add_child(boss)
	await _frames(2)
	boss.call("set_boss", "b1", "Vault Warden", 1000, 300.0, 3)
	await _frames(1)
	var mechs: Array[String] = ["SPREAD", "STACK", "INTERRUPT", "DODGE"]
	boss.call("add_mechanic_icons", mechs)
	await _frames(2)
	var row := boss.find_child("MechanicsIcons", true, false) as HBoxContainer
	_check(row != null and row.get_child_count() == 4, "four mechanic icons are built",
		str(row.get_child_count()) if row != null else "<none>")
	if row == null or row.get_child_count() < 4:
		boss.queue_free()
		await _frames(1)
		return
	var want := {
		"spread": UIStyles.COLORS.success,
		"stack": UIStyles.COLORS.info,
		"interrupt": UIStyles.COLORS.caution,
		"dodge": UIStyles.COLORS.school_arcane,
	}
	for i in range(4):
		var icon := row.get_child(i) as TextureRect
		var key := mechs[i].to_lower()
		_check(icon != null and icon.name == "MechanicIcon_%s" % key,
			"the %s icon has a stable name" % key, str(icon.name) if icon != null else "<none>")
		if icon == null:
			continue
		var tex: Texture2D = icon.texture
		var px_ok := false
		if tex != null:
			var img: Image = tex.get_image()
			if img != null and img.get_width() > 0:
				# RGBA8 quantises the palette float to 8 bits, so compare with
				# a channel tolerance, not exact equality.
				var got: Color = img.get_pixel(0, 0)
				var to_c: Color = want[key]
				px_ok = absf(got.r - to_c.r) < 0.01 and absf(got.g - to_c.g) < 0.01 \
					and absf(got.b - to_c.b) < 0.01 and absf(got.a - to_c.a) < 0.01
		_check(px_ok, "the %s icon draws the palette's meaning colour, not the grey fallback" % key,
			str(want[key]))
		var tooltip: String = icon.tooltip_text
		_check(tooltip != "" and str(icon.get("accessibility_name")) == tooltip,
			"the %s icon speaks its tooltip" % key, str(icon.get("accessibility_name")))
	boss.queue_free()
	await _frames(1)
