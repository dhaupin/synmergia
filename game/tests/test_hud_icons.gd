## test_hud_icons - the two HUD strips that used to speak in letters are
## icons now, and every button still has a name a reader can hear.
##
## Two surfaces carried abbreviations because the widget is small:
##
##   touch cluster  ATK / JMP / CRH / DSL / MNT / ACT on 64 px circles
##   minimap strip  twelve silhouettes on 22x16 chips, + M
##
## The four touch abilities keep their digit, because the digit IS the
## keyboard slot it mirrors; a digit is not an abbreviation.
##
## The visual label and the spoken label are separate things, and this gate
## holds both: every icon must resolve to a real, non-empty texture of the
## authored size, and every control must keep the name
## UIStyles.apply_accessibility gave it, so removing a glyph can never quietly
## remove the name a screen reader was given.
##
## The minimap half spawns the real node and reads the buttons it built, not a
## table: the layer list is local to the builder, so the live tree is the only
## honest witness that a chip got an icon.
##
## Run: cd game && godot --headless --path . --script res://tests/test_hud_icons.gd
##
## The texture legs read the IMPORTED image, so a freshly minted or hand-edited
## PNG needs `godot --headless --path game --import` first -- the same class
## cache rule that applies to a new class_name. CI always imports from scratch.
extends SceneTree

const VJ := "res://ui/components/virtual_joystick.gd"
const MINIMAP := "res://ui/components/minimap.gd"
const ICON_SIZE := 64
const VERB_ACTIONS := ["attack", "jump", "crouch", "dodge", "dismount", "interact"]
const DIGIT_ACTIONS := ["ability_1", "ability_2", "ability_3", "ability_4"]
## Round 104: the TARGET button has a DRAWN glyph (a crosshair built into an
## ImageTexture) because no PNG exists for it. A drawn glyph is an icon, so it
## is held to the same law: no visible text, a real bitmap behind it, and a
## spoken name. It is listed apart from VERB_ACTIONS because the exact-icon
## count leg counts the authored PNGs.
const GLYPH_ACTIONS := ["target_next"]
const MAP_LAYERS := ["party", "npcs", "enemies", "quests", "pois",
        "vendors", "waypoints", "gates", "ankhs", "towns", "home", "sky"]

var _pass := 0
var _fail := 0

func _initialize() -> void:
        await _run()
        print("hud_icons: %d passed, %d failed" % [_pass, _fail])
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
        _check_touch_cluster()
        await _check_minimap_strip()

func _read(path: String) -> String:
        if not FileAccess.file_exists(path):
                return ""
        return FileAccess.get_file_as_string(path)

## The builder a drawn glyph names. "crosshair" is built by
## `_crosshair_texture()`; a glyph with no builder would draw nothing with a
## name attached, which is the gap this leg exists to catch.
func _glyph_builder(glyph: String) -> String:
        if glyph == "crosshair":
                return "_crosshair_texture"
        return "__no_builder_for_" + glyph

## One icon, held to the same standards wherever it is used: the path resolves,
## the texture is the authored size, and it carries ink -- an all-transparent
## PNG renders as an empty button and passes a path-only check.
func _check_icon(icon_path: String) -> void:
        _check(ResourceLoader.exists(icon_path), "icon exists: %s" % icon_path)
        var tex := load(icon_path)
        _check(tex is Texture2D, "icon loads as a texture: %s" % icon_path)
        if not (tex is Texture2D):
                return
        _check(tex.get_width() == ICON_SIZE and tex.get_height() == ICON_SIZE,
                        "%s is %dx%d" % [icon_path.get_file(), ICON_SIZE, ICON_SIZE])
        var ink := _ink(tex)
        var sampled := (ICON_SIZE / 2) * (ICON_SIZE / 2)
        _check(ink > 40, "%s has ink (%d of %d sampled pixels)" % [icon_path.get_file(), ink, sampled])
        _check(ink < int(sampled * 0.9), "%s is a silhouette, not a filled tile (%d)" % [icon_path.get_file(), ink])

## Opaque pixels, sampled on a 2 px grid: a blank texture scores 0.
func _ink(tex: Texture2D) -> int:
        var img: Image = tex.get_image()
        if img == null:
                return 0
        var ink := 0
        for y in range(0, img.get_height(), 2):
                for x in range(0, img.get_width(), 2):
                        if img.get_pixel(x, y).a > 0.5:
                                ink += 1
        return ink

func _check_touch_cluster() -> void:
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

                if not icon_path.is_empty() or not str(cfg.get("glyph", "")).is_empty():
                        iconed.append(action)
                        _check(text == "", "iconed '%s' carries no visible text" % action)
                        if not icon_path.is_empty():
                                _check_icon(icon_path)
                        else:
                                # A drawn glyph: the builder must really exist, or
                                # the button is an empty circle with a name.
                                _check(_read(VJ).contains("func " + _glyph_builder(str(cfg.get("glyph", "")))),
                                                "the drawn glyph of '%s' has a builder" % action)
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
        _check(iconed.size() == VERB_ACTIONS.size() + GLYPH_ACTIONS.size(),
                        "exactly %d verb buttons are iconed (%d)" % [VERB_ACTIONS.size() + GLYPH_ACTIONS.size(), iconed.size()])
        for action in GLYPH_ACTIONS:
                _check(iconed.has(action), "the glyph verb '%s' is iconed" % action)

## The layer strip: twelve chips, all iconed, all still named, plus the
## world-map opener on its own seat in the zoom row. Spawned rather than read
## from a table, because the layer list lives inside _build_layer_toggles.
## Round 78 moved the map chip out of the strip: as the 13th chip it wrapped
## onto a third row the plaque cannot hold.
func _check_minimap_strip() -> void:
        var script = load(MINIMAP)
        _check(script != null, "minimap.gd loads")
        if script == null:
                return
        var node: Node = script.new()
        root.add_child(node)
        await process_frame
        await process_frame

        var row := node.get_node_or_null("Panel/MapContainer/LayerToggles")
        _check(row != null, "the layer toggle row exists")
        if row == null:
                node.queue_free()
                return

        var chips: Array = []
        for child in row.get_children():
                if child is Button:
                        chips.append(child)
        _check(chips.size() == MAP_LAYERS.size(),
                        "the strip carries %d layer chips (%d)" % [MAP_LAYERS.size(), chips.size()])
        var map_chip := node.get_node_or_null("Panel/MapContainer/MapButton") as Button
        _check(map_chip != null, "the world-map opener sits on the plaque, not in the strip")
        if map_chip != null:
                _check(map_chip.icon != null, "the world-map opener wears an icon")
                _check(String(map_chip.get("accessibility_name")).length() >= 2,
                                "the world-map opener still has a spoken name")

        var seen: Array[String] = []
        for chip in chips:
                var btn := chip as Button
                var chip_name := String(btn.name)
                var icon := btn.icon
                _check(icon != null, "%s wears an icon" % chip_name)
                _check(btn.text == "", "%s carries no visible text ('%s')" % [chip_name, btn.text])
                var spoken = btn.get("accessibility_name")
                _check(spoken != null and String(spoken).strip_edges().length() >= 2,
                                "%s still has a spoken name ('%s')" % [chip_name, String(spoken)])
                if icon != null:
                        var ink := _ink(icon)
                        _check(icon.get_width() == ICON_SIZE and icon.get_height() == ICON_SIZE,
                                        "%s icon is %dx%d" % [chip_name, ICON_SIZE, ICON_SIZE])
                        _check(ink > 40, "%s icon has ink (%d)" % [chip_name, ink])
                if chip_name.begins_with("Toggle_"):
                        seen.append(chip_name.trim_prefix("Toggle_"))

        for key in MAP_LAYERS:
                _check(seen.has(key), "the layer '%s' has a chip" % key)
        _check(seen.size() == MAP_LAYERS.size(),
                        "every chip is a distinct layer (%d of %d)" % [seen.size(), MAP_LAYERS.size()])
        node.queue_free()
