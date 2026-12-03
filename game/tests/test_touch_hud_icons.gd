## test_touch_hud_icons - the touch cluster's labels are icons, and every
## button still has a name a reader can hear.
##
## The cluster used to say ATK / JMP / CRH / DSL / MNT / ACT: a 64 px circle
## has no room for a word, and an abbreviation means nothing to a player who
## has not memorised the layout. The six verbs are icons now; the four
## abilities keep their digit, because the digit IS the keyboard slot.
##
## The visual label and the spoken label are separate things, and this gate
## holds both: every icon path must resolve to a real, non-empty texture of
## the authored size, and every action must have an entry in ACTION_VERBS
## (the map UIStyles.apply_accessibility is fed), so removing a glyph can
## never quietly remove the name a screen reader was given.
##
## Run: cd game && godot --headless --path . --script res://tests/test_touch_hud_icons.gd
##
## The texture legs read the IMPORTED image, so a freshly minted or hand-edited
## PNG needs `godot --headless --path game --import` first -- the same class
## cache rule that applies to a new class_name. CI always imports from scratch.
extends SceneTree

const VJ := "res://ui/components/virtual_joystick.gd"
const ICON_SIZE := 64
const VERB_ACTIONS := ["attack", "jump", "crouch", "dodge", "dismount", "interact"]
const DIGIT_ACTIONS := ["ability_1", "ability_2", "ability_3", "ability_4"]

var _pass := 0
var _fail := 0

func _initialize() -> void:
	_run()
	print("touch_hud_icons: %d passed, %d failed" % [_pass, _fail])
	# A run that asserts nothing proves nothing (the #140 false-gate lesson).
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)

func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)

func _run() -> void:
	# load(), not preload(): the component reads autoload identifiers, and the
	# constants are all this gate needs.
	var script = load(VJ)
	_check(script != null, "the touch HUD script loads")
	if script == null:
		return

	var consts: Dictionary = script.get_script_constant_map()
	var buttons: Array = consts.get("DEFAULT_BUTTONS", [])
	var verbs: Dictionary = consts.get("ACTION_VERBS", {})
	_check(not buttons.is_empty(), "DEFAULT_BUTTONS is readable (%d entries)" % buttons.size())
	_check(not verbs.is_empty(), "ACTION_VERBS is readable (%d entries)" % verbs.size())

	var iconed: Array[String] = []
	var texted: Array[String] = []
	var abbrev := RegEx.new()
	abbrev.compile("^[A-Z]{2,4}$")

	for cfg in buttons:
		var action := str(cfg.get("action", ""))
		var icon_path := str(cfg.get("icon", ""))
		var text := str(cfg.get("text", ""))

		# The spoken name is what a reader gets; it must exist whatever the
		# visible label becomes.
		_check(verbs.has(action), "the action '%s' has a spoken verb" % action)

		if not icon_path.is_empty():
			iconed.append(action)
			_check(text == "", "iconed '%s' carries no visible text" % action)
			_check(ResourceLoader.exists(icon_path), "icon exists: %s" % icon_path)
			var tex := load(icon_path)
			_check(tex is Texture2D, "icon loads as a texture: %s" % icon_path)
			if tex is Texture2D:
				_check(tex.get_width() == ICON_SIZE and tex.get_height() == ICON_SIZE,
						"%s is %dx%d" % [icon_path.get_file(), ICON_SIZE, ICON_SIZE])
				# An all-transparent PNG renders as an empty circle and would
				# pass every path check; count the ink.
				var img: Image = tex.get_image()
				var ink := 0
				if img != null:
					for y in range(0, img.get_height(), 2):
						for x in range(0, img.get_width(), 2):
							if img.get_pixel(x, y).a > 0.5:
								ink += 1
				var sampled := (ICON_SIZE / 2) * (ICON_SIZE / 2)
				_check(ink > 40, "%s has ink (%d of %d sampled pixels)" % [icon_path.get_file(), ink, sampled])
				_check(ink < int(sampled * 0.9), "%s is a silhouette, not a filled tile (%d)" % [icon_path.get_file(), ink])
		else:
			texted.append(action)
			_check(not text.is_empty(), "text button '%s' has a label" % action)
			# The thing this change removed: a letter pair standing in for a word.
			_check(abbrev.search(text) == null,
					"'%s' is not a letter abbreviation ('%s')" % [action, text])

	for action in VERB_ACTIONS:
		_check(iconed.has(action), "the verb '%s' is iconed" % action)
	for action in DIGIT_ACTIONS:
		_check(texted.has(action), "the ability '%s' keeps its digit" % action)
	_check(iconed.size() == VERB_ACTIONS.size(),
			"exactly %d verb buttons are iconed (%d)" % [VERB_ACTIONS.size(), iconed.size()])
