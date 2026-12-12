## test_hud_hint_chrome - the HUD's top chrome says what it is.
##
## Two defects were read in a rendered 1280x720 frame (round 65,
## `artifacts/play/round65/`):
##
##   1 ORPHAN GLYPH. A lone "E" floated on the world at canvas (240..286,
##     70..108) with no chip, band, tick or word. It was the compass's bare
##     EAST bearing letter: the heading tape had no band, so one visible
##     bearing read as litter instead of as an instrument.
##
##   2 GLYPH ON A BORDER. The avatar chip showed the literal "[C]" (its class
##     placeholder), and it was drawn ON the chip's left border: a Button does
##     not lay out its children, so the HBox started at the button's origin.
##     A player reads "[C]" as "press C", and it told them nothing about the
##     class.
##
## The gate asks for: no bare keycap text anywhere in the bar; a REAL class
## icon in the badge, inside the chip's padding; a band under every visible
## bearing letter; a tick for each visible bearing; and no top chrome that
## intersects the self frame, the skill bar or the chat dock.
##
## Run: bash scripts/godot_test_runner.sh test_hud_hint_chrome
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"
const BAR_SCRIPT := "res://ui/components/main_menu_bar.gd"
const COMPASS_SCRIPT := "res://ui/components/compass.gd"
const WARRIOR_ICON := "res://ui/icons/classes/human_warrior.png"

const SIZES: Array = [Vector2(800, 450), Vector2(1280, 720), Vector2(1920, 1080)]
## A keycap and nothing else: "[C]", "[E]", "[F5]". That shape is what the
## badge used to publish.
const KEYCAP := "^\\[[A-Za-z][A-Za-z0-9]?\\]$"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _leg_avatar_badge()
	await _leg_compass_chips()
	await _leg_hud_wiring()
	await _leg_no_collision()
	print("HUD_HINT_CHROME: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _stage(size: Vector2) -> Control:
	var stage := Control.new()
	stage.name = "Stage"
	stage.size = size
	root.add_child(stage)
	return stage


## A leg is a LiST of texts the chip published. The badge must publish NONE.
func _keycap_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	var re := RegEx.new()
	re.compile(KEYCAP)
	for child in node.find_children("*", "", true, false):
		if child is Label or child is Button:
			var text: String = str(child.get("text"))
			if text != "" and re.search(text) != null:
				out.append(text)
	return out


func _leg_avatar_badge() -> void:
	var stage := _stage(Vector2(1280, 720))
	var bar_script: Script = load(BAR_SCRIPT)
	_check(bar_script != null, "the menu bar script loads")
	if bar_script == null:
		return
	var bar: Control = bar_script.new()
	bar.size = Vector2(1280, 60)
	stage.add_child(bar)
	await process_frame
	await process_frame
	bar.update_character_info("Hero", 1, WARRIOR_ICON, "Warrior")
	await process_frame

	var caps := _keycap_texts(bar)
	_check(caps.is_empty(), "the avatar chip publishes no bare keycap (found %s)" % str(caps))

	var btn := bar.find_child("avatar_button", true, false) as Button
	_check(btn != null, "the avatar chip exists")
	if btn == null:
		return
	var icon := bar.find_child("class_icon", true, false) as TextureRect
	_check(icon != null, "the chip has a class badge node")
	if icon == null:
		return
	_check(icon.visible and icon.texture != null,
		"the badge is the class's OWN icon, not a glyph")
	if not (icon.visible and icon.texture != null):
		return

	# The badge must sit INSIDE the chip's padding, never on its border.
	var outer := btn.get_global_rect()
	var inner := outer
	var style: StyleBox = btn.get_theme_stylebox("normal")
	var border := 0.0
	if style != null:
		inner = Rect2(
			outer.position + Vector2(style.get_content_margin(SIDE_LEFT), style.get_content_margin(SIDE_TOP)),
			outer.size - Vector2(
				style.get_content_margin(SIDE_LEFT) + style.get_content_margin(SIDE_RIGHT),
				style.get_content_margin(SIDE_TOP) + style.get_content_margin(SIDE_BOTTOM)))
		if style is StyleBoxFlat:
			border = float((style as StyleBoxFlat).border_width_left)
	var badge := icon.get_global_rect()
	_check(inner.encloses(badge),
		"the badge is inside the chip's padding (badge %s, inner %s)" % [badge, inner])
	_check(badge.position.x >= outer.position.x + border,
		"the badge clears the chip's left border (badge x %.1f, border %.1f)" % [badge.position.x, border])

	# A class with no icon shows NO badge rather than a glyph.
	bar.update_character_info("Hero", 1, "", "Warrior")
	await process_frame
	_check(not icon.visible, "a class with no icon shows no badge at all")
	stage.queue_free()
	await process_frame


## Count the children of a container that are visible Controls.
func _visible_children(root_node: Node) -> Array[Control]:
	var out: Array[Control] = []
	if root_node == null:
		return out
	for child in root_node.get_children():
		if child is Control and (child as Control).visible:
			out.append(child as Control)
	return out


func _leg_compass_chips() -> void:
	var compass_script: Script = load(COMPASS_SCRIPT)
	_check(compass_script != null, "the compass script loads")
	if compass_script == null:
		return
	for size in SIZES:
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var stage := _stage(Vector2(size.x, 40.0))
		var compass: Control = compass_script.new()
		compass.size = Vector2(size.x, 40.0)
		stage.add_child(compass)
		await process_frame
		compass._update_tape()
		await process_frame

		var dirs := compass.find_child("DirectionLabels", true, false)
		var chips_root := compass.find_child("TapeChips", true, false)
		_check(dirs != null and chips_root != null, "%s: the tape has letters and chips" % label)
		if dirs == null or chips_root == null:
			stage.queue_free()
			await process_frame
			continue

		var letters: Array[Control] = []
		for child in dirs.get_children():
			if child is Label and (child as Control).visible:
				letters.append(child as Control)
		_check(letters.size() >= 1, "%s: at least one bearing letter is visible (%d)" % [label, letters.size()])

		var chips: Array[Control] = []
		for child in chips_root.get_children():
			if child is Control and (child as Control).visible:
				chips.append(child as Control)
		_check(chips.size() == letters.size(),
			"%s: one chip per visible bearing (%d chips, %d letters)" % [label, chips.size(), letters.size()])

		# A letter must sit ON its chip: that is what makes one visible
		# bearing read as the tape, not as a glyph on the world.
		var on_chip := 0
		var first_detail := ""
		for i in range(mini(letters.size(), chips.size())):
			var chip_rect := chips[i].get_global_rect()
			var letter_rect := letters[i].get_global_rect()
			if chip_rect.encloses(letter_rect):
				on_chip += 1
			if first_detail == "":
				first_detail = "letter %s, chip %s" % [letter_rect, chip_rect]
		_check(on_chip == letters.size(),
			"%s: every visible bearing letter sits on its chip (%d/%d, %s)"
				% [label, on_chip, letters.size(), first_detail])

		var ticks := _visible_children(compass.find_child("TapeTicks", true, false))
		_check(ticks.size() == letters.size(),
			"%s: one tick per visible bearing (%d ticks, %d letters)" % [label, ticks.size(), letters.size()])

		var on_screen := 0
		for chip in chips:
			if compass.get_global_rect().encloses(chip.get_global_rect()):
				on_screen += 1
		_check(on_screen == chips.size(),
			"%s: every chip stays inside the compass strip (%d/%d)" % [label, on_screen, chips.size()])

		stage.queue_free()
		await process_frame


## The real path: the HUD resolves the character's class record and pushes the
## class's icon and name into the chip. The test above only proves the chip
## can display an icon; this proves the HUD actually asks for one.
func _leg_hud_wiring() -> void:
	var packed: PackedScene = load(HUD_SCENE)
	if packed == null:
		_check(false, "the HUD scene loads for the wiring leg")
		return
	var hud: Node = packed.instantiate()
	root.add_child(hud)
	await process_frame
	await process_frame
	var data := CharacterData.new()
	data.display_name = "Hero"
	data.class_id = "human_warrior"
	data.level = 3
	var gm := root.get_node_or_null("GameManager")
	var previous = null
	if gm != null:
		previous = gm.get("selected_character_data")
		gm.set("selected_character_data", data)
	hud._push_character_to_main_menu()
	await process_frame
	var bar := hud.get_node_or_null("MainMenuBar")
	_check(bar != null, "the HUD built its menu bar")
	if bar != null:
		var icon := bar.find_child("class_icon", true, false) as TextureRect
		_check(icon != null and icon.visible and icon.texture != null,
			"the HUD pushes the class's own icon into the chip")
		var btn := bar.find_child("avatar_button", true, false) as Button
		if btn != null:
			_check(btn.tooltip_text.contains("Warrior"),
				"the chip's spoken label names the class (%s)" % btn.tooltip_text)
		_check(_keycap_texts(bar).is_empty(), "the wired chip publishes no bare keycap")
	if gm != null:
		gm.set("selected_character_data", previous)
	hud.queue_free()
	await process_frame


func _leg_no_collision() -> void:
	var packed: PackedScene = load(HUD_SCENE)
	_check(packed != null, "the HUD scene loads")
	if packed == null:
		return
	var hud: Node = packed.instantiate()
	root.add_child(hud)
	await process_frame
	await process_frame
	var compass := hud.get_node_or_null("Compass") as Control
	_check(compass != null, "the HUD has a compass")
	if compass == null:
		return
	var chips := _visible_children(compass.find_child("TapeChips", true, false))
	_check(chips.size() >= 1, "the live HUD compass draws a chip per visible bearing (%d)" % chips.size())
	if chips.is_empty():
		return
	var chat := hud.get_node_or_null("ChatUI")
	if chat == null:
		chat = hud.get_node_or_null("MenuManager/ChatUI")
	var owners := {
		"SelfFrame": hud.get_node_or_null("SelfFrame"),
		"SkillBar": hud.get_node_or_null("SkillBar"),
		"ChatUI": chat,
	}
	var found := 0
	var hits := 0
	for key in owners.keys():
		var other := owners[key] as Control
		if other == null:
			continue
		found += 1
		for chip in chips:
			if chip.get_global_rect().intersects(other.get_global_rect()):
				hits += 1
				print("FAIL detail: chip %s meets %s at %s" % [chip.get_global_rect(), key, other.get_global_rect()])
	_check(hits == 0, "no bearing chip meets the self frame, the skill bar or the chat dock (%d hits)" % hits)
	# The menu bar's OWN rect is a full-width pass-through strip; what a
	# player sees are its chips, so the bearing chips are checked against those.
	var bar := hud.get_node_or_null("MainMenuBar")
	var bar_chips := 0
	var bar_hits := 0
	if bar != null:
		for child in bar.find_children("*", "Button", true, false):
			var chip := child as Control
			if not chip.visible:
				continue
			bar_chips += 1
			for bearing in chips:
				if bearing.get_global_rect().intersects(chip.get_global_rect()):
					bar_hits += 1
					print("FAIL detail: bearing chip %s meets menu-bar chip %s at %s"
						% [bearing.get_global_rect(), chip.name, chip.get_global_rect()])
	_check(bar_chips >= 2, "the menu bar's chips are present (%d)" % bar_chips)
	_check(bar_hits == 0, "no bearing chip meets a menu-bar chip (%d hits)" % bar_hits)
	_check(found >= 3, "the three HUD surfaces the chips must avoid are present (%d/3)" % found)
	hud.queue_free()
	await process_frame
