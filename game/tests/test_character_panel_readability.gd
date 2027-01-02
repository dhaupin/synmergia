## test_character_panel_readability - a bag slot and a class card must be READABLE,
## and nothing may be clipped without a way to reach it.
##
## EVIDENCE (real pixels, 2026-12-08, 800x450, the first play session):
##   - character-panel.png: bag cells ~50 logical px held caption-rung (10 px)
##     item labels whose wrapped third line ("Soldier's Sword") spilled out of
##     the cell into the row below. The Gold/Weight line under them was fine,
##     so the defect was the CELL and its name label.
##   - class-select.png: six human classes, four drawn, the rest below the fold
##     with no visible sign that anything was missing. The strip only scrolls
##     (a card cannot shrink below its own text), so the missing sign IS the bug.
##
## WHAT THIS PINS
##   1. the bag name rung is readable (>= 12 px) and comes from the type scale;
##   2. the cell box is MEASURED from the names (widest word + padding, two
##      lines of height), never a magic 50 px;
##   3. the label law: two lines, then an ellipsis -- and the FULL name rides the
##      slot as its tooltip and announced name, so a trim is never a dead end;
##   4. the column count fits the grid, so no cell is pushed out of the panel;
##   5. every class has a card, no card is clipped horizontally, the compact row
##      FITS the design frame in one row, and a strip that really cannot fit
##      SAYS so with a notice that names the hidden classes and the way to
##      reach them. Round 63 made six compact cards share the 484 px viewport,
##      so the old "it always overflows here" premise was retired: both halves
##      of the law are measured now (a fit, and a forced 240 px frame).
##
## Run: godot --headless --path game --script res://tests/test_character_panel_readability.gd
extends SceneTree

const PanelScript := preload("res://ui/components/character_panel.gd")
const CharacterData := preload("res://core/schemas/character_data.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

## The smallest window the game is played at (the play session's own frame,
## 800x450) and the LOGICAL space it maps to: canvas_items stretch with
## aspect=expand on a 16:9 window is exactly the design size, so the class strip
## gets 720 - 128 - 108 = 484 px of height there (24 px of it is the reserved
## band the overflow notice lives in). Headless boots at a square
## 1280x1280 window, where the strip happens to fit -- so the strip is laid out
## inside a frame of the design size instead of trusting the headless window.
const DESIGN_SIZE := Vector2(1280, 720)

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("=== CHARACTER PANEL READABILITY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("   PASS  %s" % what)
	else:
		_fail += 1
		print("   FAIL  %s" % what)


func _run() -> void:
	_test_rung_is_readable()
	await _test_cell_is_measured()
	await _test_label_law()
	_test_columns_fit()
	await _test_class_strip()


## 1. The name rung is the readable floor, not the caption rung that failed.
func _test_rung_is_readable() -> void:
	var rung: int = UIStyles.font_rung(PanelScript.SLOT_NAME_RUNG)
	_check(rung >= 12, "the bag name rung is at least 12 px (got %d)" % rung)
	var caption: int = UIStyles.font_rung("caption")
	_check(rung > caption, "the name rung is above the caption rung (%d > %d)" % [rung, caption])
	_check(PanelScript.SLOT_NAME_LINES == 2, "a name gets two lines before it is trimmed (%d)" % PanelScript.SLOT_NAME_LINES)


## 2. The cell box comes from the font's own measure of the names it must show.
func _test_cell_is_measured() -> void:
	var names: Array = ["Soldier's Sword", "Remnant", "Reins"]
	var box: Vector2 = PanelScript.slot_box_for(names)
	var f: Font = ThemeDB.fallback_font
	var size: int = UIStyles.font_rung(PanelScript.SLOT_NAME_RUNG)
	var widest: float = 0.0
	for n in names:
		for w in String(n).split(" ", false):
			widest = maxf(widest, f.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	var pad: float = float(PanelScript.SLOT_PAD)
	_check(box.x >= widest + pad * 2.0 - 0.5,
		"the cell is at least as wide as the widest word (%.1f >= %.1f + %d)" % [box.x, widest, int(pad) * 2])
	_check(box.y >= f.get_height(size) * float(PanelScript.SLOT_NAME_LINES),
		"the cell is tall enough for two lines (%.1f >= %.1f)" % [box.y, f.get_height(size) * 2.0])
	# The old cell was 50x50, narrower than "Soldier's" at the readable rung.
	var soldier: float = f.get_string_size("Soldier's", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_check(box.x > 50.0, "the cell is wider than the retired 50 px box (%.1f)" % box.x)
	_check(box.x >= soldier, "a sentence-case weapon word fits whole (%.1f >= %.1f)" % [box.x, soldier])
	# An empty bag still gets a sane cell: no zero-size grid.
	var empty: Vector2 = PanelScript.slot_box_for([])
	_check(empty.x >= PanelScript.SLOT_MIN_SIZE and empty.y >= PanelScript.SLOT_MIN_SIZE,
		"an empty bag keeps a usable cell (%.0fx%.0f)" % [empty.x, empty.y])


## 3. The label law, on a real Label in the tree (theme overrides resolve there).
func _test_label_law() -> void:
	var lbl := Label.new()
	lbl.name = "ItemLabel"
	root.add_child(lbl)
	await process_frame
	PanelScript.apply_slot_name_law(lbl)
	await process_frame
	var want: int = UIStyles.font_rung(PanelScript.SLOT_NAME_RUNG)
	_check(lbl.get_theme_font_size("font_size") == want,
		"the label draws at the name rung (%d, want %d)" % [lbl.get_theme_font_size("font_size"), want])
	_check(lbl.max_lines_visible == PanelScript.SLOT_NAME_LINES,
		"the label is capped at two lines (%d)" % lbl.max_lines_visible)
	_check(lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"a longer name ends in an ellipsis, not a hard cut")
	_check(lbl.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the name wraps at spaces instead of running out of the cell")
	_check(lbl.clip_text, "the label clips to its own box (no spill into the next row)")
	lbl.queue_free()


## 4. The chosen column count fits the grid width it was asked about.
func _test_columns_fit() -> void:
	var box: Vector2 = PanelScript.slot_box_for(["Soldier's Sword", "Remnant", "Reins"])
	var sep: float = 4.0
	var width: float = 380.0
	var cols: int = PanelScript.columns_for(width, box.x, sep)
	var used: float = float(cols) * box.x + float(cols - 1) * sep
	_check(cols >= 1 and cols <= 5, "the column count stays inside the bag's ladder (%d)" % cols)
	_check(used <= width + 0.5, "the chosen columns fit the grid width (%.1f <= %.1f)" % [used, width])
	_check(PanelScript.columns_for(0.0, box.x, sep) == 1, "a zero-width grid still answers one column")
	_check(PanelScript.columns_for(60.0, 100.0, sep) == 1, "a cell wider than the grid does not claim a second column")


## 5. The class strip: every class present, nothing clipped sideways, and an
## overflow notice that names what fell below the fold.
func _test_class_strip() -> void:
	var scene := load("res://ui/menus/character_select.tscn")
	if scene == null:
		_check(false, "character_select.tscn loads")
		return
	var frame := Control.new()
	frame.name = "DesignFrame"
	frame.size = DESIGN_SIZE
	root.add_child(frame)
	await process_frame
	var cs = scene.instantiate()
	frame.add_child(cs)
	await process_frame
	cs._on_species_card_selected("human")
	for i in range(5):
		await process_frame

	var scroll := cs.get_node_or_null("SpeciesScroll") as ScrollContainer
	var cont := cs.get_node_or_null("SpeciesScroll/List/SpeciesContainer") as Control
	_check(scroll != null and cont != null, "the class strip and its flow container exist")
	if scroll == null or cont == null:
		cs.queue_free()
		return

	var expected: int = CharacterData.get_available_classes_for_species("human").size()
	var cards: Array = []
	for child in cont.get_children():
		if String(child.name).begins_with("class_"):
			cards.append(child)
	_check(expected > 0, "the human catalog was read (%d classes)" % expected)
	_check(cards.size() == expected, "every class has a card (%d of %d)" % [cards.size(), expected])

	var scroll_rect: Rect2 = scroll.get_global_rect()
	var outside: Array = []
	for card in cards:
		var r: Rect2 = (card as Control).get_global_rect()
		if r.size.x <= 0.0:
			outside.append("%s has no size" % card.name)
			continue
		if r.position.x < scroll_rect.position.x - 0.5 or r.end.x > scroll_rect.end.x + 0.5:
			outside.append("%s %s" % [card.name, str(r)])
	_check(outside.is_empty(), "no class card is clipped at the strip's edge (%s)" % str(outside))

	# Round 63 made the six cards share ONE compact row at the design size, so
	# the old premise ("the strip always overflows here") is dead. The law is
	# the fit, and the notice is its negative: it shows only when the strip
	# really cannot fit. Both halves are measured below.
	var view_rect: Rect2 = scroll.get_global_rect()
	var content_rect: Rect2 = cont.get_global_rect()
	var overflows: bool = content_rect.end.y > view_rect.end.y + 1.0
	var hint := cs.get_node_or_null("ClassOverflowHint") as Label
	_check(hint != null, "the strip carries a ClassOverflowHint node")

	# The prefit's arithmetic, asked BOTH ways: a constant answer fails one of
	# the two legs, so a broken `_natural_fits()` cannot pass here.
	_check(not cs._natural_fits(cards, view_rect.size),
		"the natural card cannot fit the design viewport (%.0f px tall, %d cards)" % [view_rect.size.y, cards.size()])
	_check(cs._natural_fits(cards, Vector2(view_rect.size.x, 1200.0)),
		"the natural card would fit a tall viewport (the fit law is not a constant)")
	_check(not overflows, "the dressed strip fits its window (content %.1f <= view %.1f)"
		% [content_rect.end.y - view_rect.position.y, view_rect.size.y])

	# One row: no card starts below another card's vertical middle. A shorter
	# card is centred on the row, so equal top edges are NOT the law.
	var one_row := true
	var tops: Array = []
	for a in cards:
		var ra: Rect2 = (a as Control).get_global_rect()
		tops.append(int(round(ra.position.y)))
		for b in cards:
			if a == b:
				continue
			var rb: Rect2 = (b as Control).get_global_rect()
			if ra.position.y >= rb.position.y + rb.size.y * 0.5 or rb.position.y >= ra.position.y + ra.size.y * 0.5:
				one_row = false
	_check(one_row, "the six class cards share one row (tops %s)" % str(tops))
	for card in cards:
		var r: Rect2 = (card as Control).get_global_rect()
		_check(view_rect.grow(0.5).encloses(r), "%s is wholly inside the strip's window (%s)" % [card.name, str(r)])

	if hint != null:
		_check(hint.visible == overflows,
			"the notice shows exactly when the strip overflows (visible=%s, overflows=%s)" % [str(hint.visible), str(overflows)])
		_check(not hint.visible, "a strip that fits shows no overflow notice")
		_check(not hint.text.contains("below the fold"),
			"a fit leaves no stale notice text (%s)" % hint.text)

	# A deliberately long class name must WRAP or SHRINK, never overflow.
	await _test_long_name_wraps(cs, cards[0])

	# The notice's own half: force a frame too short to hold the row.
	await _test_small_viewport_notice(cs, frame)
	frame.queue_free()


## One long name at the narrowest compact card: the labels wrap (or trim with
## an ellipsis) and the card still publishes a rect inside its dressed width.
func _test_long_name_wraps(cs, card: Control) -> void:
	var desc := card.get_node_or_null("Margin/VBox/Desc") as Label
	var name_label := card.get_node_or_null("Margin/VBox/Title") as Label
	if name_label != null:
		name_label.text = "Runebound Stormcaller of the Wide Marches"
	await process_frame
	cs._dress_card(card, cs.STRIP_COMPACT_MIN_W, true)
	await process_frame
	var dressed: float = card.custom_minimum_size.x
	_check(is_equal_approx(dressed, cs.STRIP_COMPACT_MIN_W),
		"a long-named card is dressed at the compact floor (%.1f)" % dressed)
	var inside: bool = card.size.x <= dressed + 2.0 and card.get_global_rect().size.x <= dressed + 2.0
	_check(inside, "the long-named card keeps its dressed width (%.1f <= %.1f)" % [card.get_global_rect().size.x, dressed])
	if desc != null:
		_check(desc.autowrap_mode != TextServer.AUTOWRAP_OFF, "the description wraps instead of running out of the card")
		# THE CUT IS TEXT (T184): the dress spends the card's own lines and appends
		# the ellipsis itself, so nothing hides behind a line cap and a receipt can
		# grade exactly what a reader sees.
		_check(desc.max_lines_visible <= 0,
			"nothing is hidden behind a line cap (%d)" % desc.max_lines_visible)
		var desc_full := str(desc.get_meta("full_text", desc.text))
		var desc_cut: bool = desc.text != desc_full
		var desc_stem: String = desc.text.trim_suffix("...")
		_check(not desc_cut or (desc.text.ends_with("...") and desc_full.begins_with(desc_stem)
				and desc_full.substr(desc_stem.length(), 1) == " "),
			"a capped description ends in an ellipsis at a word, not a hard cut ('%s')" % desc.text)
	if name_label != null:
		_check(name_label.autowrap_mode != TextServer.AUTOWRAP_OFF or name_label.clip_text,
			"a long class name wraps or clips inside the card")


## A frame too short for the row must say so: the notice names the hidden
## classes, the way to reach them, and the scroll really reaches them.
func _test_small_viewport_notice(cs, frame: Control) -> void:
	frame.size = Vector2(DESIGN_SIZE.x, 240.0)
	await process_frame
	var scroll := cs.get_node_or_null("SpeciesScroll") as ScrollContainer
	var cont := cs.get_node_or_null("SpeciesScroll/List/SpeciesContainer") as Control
	if scroll == null or cont == null:
		_check(false, "the strip survives a short frame")
		return
	# The resize handler refits; give the latched pass its frames.
	for _i in range(14):
		await process_frame
	var view_rect: Rect2 = scroll.get_global_rect()
	var overflow: bool = cont.get_global_rect().end.y > view_rect.end.y + 1.0
	var hint := cs.get_node_or_null("ClassOverflowHint") as Label
	_check(overflow, "a 240 px frame cannot hold the strip (content %.1f > view %.1f)"
		% [cont.get_global_rect().end.y - view_rect.position.y, view_rect.size.y])
	if hint == null:
		_check(false, "the short frame keeps a ClassOverflowHint node")
		return
	_check(hint.visible, "the notice appears when the strip cannot fit (visible=%s)" % str(hint.visible))
	_check(hint.text.contains("below the fold"), "the notice says what fell below the fold (%s)" % hint.text)
	_check(hint.text.contains("scroll"), "the notice names the way to reach them (%s)" % hint.text)
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	_check(bar.max_value >= cont.size.y - 1.0,
		"the strip scrolls to its last card (bar %.1f >= content %.1f)" % [bar.max_value, cont.size.y])
	# The named classes are the catalog minus what is fully drawn -- no repeats.
	var visible_names: Array = []
	for child in cont.get_children():
		var card := child as Control
		if card == null or not card.visible:
			continue
		if not view_rect.grow(-1.0).encloses(card.get_global_rect()):
			continue
		var shown = card.get("cls")
		if shown != null:
			visible_names.append(String(shown.display_name))
	for name in visible_names:
		if name == "":
			continue
		_check(not hint.text.contains("see: %s" % name) or visible_names.size() == 0,
			"a fully drawn class is not named as hidden (%s)" % name)
		break
