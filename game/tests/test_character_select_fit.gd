## test_character_select_fit - every class card must sit INSIDE the drawn frame.
##
## DEFECT (round 62, measured on the live client): the last two class cards
## published rects at y 1000-1029 on a 720-tall window. `act` reached them by
## handle, but a person's pointer could not: they were below the drawn frame and
## nothing said so. The strip now measures its own viewport and steps down to one
## compact row (`_fit_class_strip`), and the overflow hint names whatever is
## still below the fold.
##
## This gate pins the RESULT, not the mechanism: every card's whole rect lies
## inside the scroll's visible rect, at 1280x720 and at 800x450, and the card
## count is the class catalog for the species. It also pins that the measurement
## can FAIL: dressed at the natural size, the same strip spills the viewport, so
## a green leg is evidence and not a vacuous one.
##
## Run: bash scripts/godot_test_runner.sh test_character_select_fit
extends SceneTree

# load(), not preload(): a preloaded scene compiles at test parse time, before
# the autoload singletons its cards name (DataService, GameLog) are registered.
const SCENE_PATH := "res://ui/menus/character_select.tscn"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


func _finish() -> void:
	print("character_select_fit: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## The fit pass awaits two frames per attempt (up to three attempts), plus the
## deferred kick-off and the hint refresh. Twenty frames is a generous settle:
## a fixed wait, not a guess about a clock.
func _settle() -> void:
	for _i in 20:
		await process_frame


func _run() -> void:
	var scene = load(SCENE_PATH)
	_check(scene != null, "character_select.tscn loads")
	if scene == null:
		return _finish()
	var screen = scene.instantiate()
	root.add_child(screen)
	# The headless root boots bigger than the shipped canvas, so the first leg
	# must SET the size a player gets or it measures a frame nobody has.
	root.size = Vector2i(1280, 720)
	await _settle()

	# The species with the MOST classes is the worst case for a strip.
	var species := CharacterData.get_all_species()
	_check(species.size() > 0, "the species catalog is not empty")
	var worst_id := ""
	var worst_n := 0
	for sp in species:
		var n: int = CharacterData.get_available_classes_for_species(sp.id).size()
		if n > worst_n:
			worst_n = n
			worst_id = sp.id
	_check(worst_n >= 2, "a species publishes at least two classes (%s: %d)" % [worst_id, worst_n])

	screen._on_species_card_selected(worst_id)
	await _settle()

	var scroll := screen.get_node_or_null("SpeciesScroll") as ScrollContainer
	_check(scroll != null, "the class strip lives in SpeciesScroll")
	if scroll == null:
		return _finish()

	var cards: Array = screen._class_cards()
	print("measured strip: %d cards, viewport %s, canvas %s" % [
		cards.size(), str(scroll.size), str(root.get_visible_rect().size)])
	# SpeciesScroll is the canvas minus the 128 px header and the 108 px bar: at
	# 720 that is 484. A different number means the leg is not the shipped frame.
	_check(absf(scroll.size.y - 484.0) < 1.5,
		"the 720 canvas gives the shipped 484 px strip viewport (got %.1f)" % scroll.size.y)
	_check(cards.size() == worst_n,
		"one card per authored class (%d cards, %d classes)" % [cards.size(), worst_n])
	_check(cards.size() > 0, "the strip has cards to judge")
	_report_cards(cards, "1280x720")
	_assert_inside(cards, scroll, "1280x720 canvas")
	# Containment is not legibility. A card can sit wholly inside the viewport and
	# still be unreadable: the 1280x720 frame showed grey caption lines over a
	# bright class portrait ("Support", "Armor: Cloth / Leather") and a description
	# cut mid-word ("slowin..."). Both halves are graded here, from the BUILT card,
	# so a scene edit that fades the scrim or a dress pass that reverts the trim
	# fails this gate instead of shipping a quieter card.
	_assert_card_legibility(cards, "1280x720 canvas")

	# THE SUMMARY MUST NOT REPEAT THE HEADER. The strip's header already says
	# "CHOOSE A CLASS - <SPECIES>", and the bottom summary said "Choose a class
	# for your <species>" -- the same instruction twice, dim grey over the
	# backdrop (1280x720 frame). The summary now says what the choice UNLOCKS.
	var summary := screen.get_node_or_null("SelectionSummary") as Label
	_check(summary != null, "the strip draws its selection summary")
	if summary != null:
		var said := summary.text.to_lower()
		_check(said != "" and not said.contains("choose a class"),
			"the summary does not restate the header's instruction ('%s')" % summary.text)
		_check(said.contains("enter world"),
			"the summary says what the choice unlocks ('%s')" % summary.text)

		# A CHOSEN class reads in TWO lines: the identity, then what the choice
		# unlocks. The band grew to hold both, so a second line that clips is a
		# defect one line could never show.

		# PROVE THE CUT ON A LONG DESCRIPTION. The authored sentences are short enough
		# that a two-row strip never has to cut one, so the law is graded on a sentence
		# that must be cut: a whole-word prefix plus the ellipsis, in the label's TEXT.
		# No await: the deferred fit pass would re-dress the card at the strip's own
		# width, and this leg is about what the dress wrote, not about the next frame.
		if not cards.is_empty():
			var probe_card: Control = cards[0] as Control
			var probe_desc: Label = probe_card.get_node_or_null("Margin/VBox/Desc") as Label
			if probe_desc != null:
				var long_sentence := "Masters of melee combat who hold the line, spend their own blood to keep an ally standing, and turn a broken formation into a wall of iron and will."
				probe_desc.set_meta("full_text", long_sentence)
				screen._dress_card(probe_card, 200.0, true)
				var shown: String = probe_desc.text
				_check(shown != long_sentence and shown.length() < long_sentence.length(),
					"a long description is cut to the compact card (%d of %d chars)" % [shown.length(), long_sentence.length()])
				_check(shown.ends_with("..."), "the cut wears an ellipsis ('%s')" % shown)
				var stem := shown.trim_suffix("...")
				_check(long_sentence.begins_with(stem) and long_sentence.substr(stem.length(), 1) == " ",
					"the cut lands on a word boundary, not inside one ('%s')" % shown)
				var probe_font: Font = probe_desc.get_theme_font("font")
				var probe_fs: int = probe_desc.get_theme_font_size("font_size")
				var probe_w: float = screen._desc_width(probe_card, 200.0)
				var drawn_h: float = probe_font.get_multiline_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, probe_w, probe_fs).y if probe_font != null else 0.0
				var budget: float = probe_font.get_height(probe_fs) * float(screen.STRIP_COMPACT_DESC_LINES) + 1.0 if probe_font != null else 0.0
				_check(drawn_h <= budget, "the cut fits the card's own lines (%.1f of %.1f)" % [drawn_h, budget])
				_check(probe_desc.max_lines_visible <= 0, "nothing is hidden behind a line cap")
				# A WORD WIDER THAN THE CARD (T186). One long word has no word boundary to cut
				# at, and the old fallback character-trimmed it -- a fragment of a word, which is
				# exactly what this cut exists to prevent. The card now says 'there is more text
				# than I can show' and shows none of it: the ellipsis alone.
				var wide_word := "Supercalifragilisticexpialidociousantidisestablishmentarianismpneumonoultramicroscopicsilicovolcanoconiosis" + " " + long_sentence
				probe_desc.set_meta("full_text", wide_word)
				screen._dress_card(probe_card, 200.0, true)
				var wide_shown: String = probe_desc.text
				_check(wide_shown == "...",
					"a word wider than the card shows the ellipsis alone, never a fragment ('%s')" % wide_shown)
				# A WIDE WORD LATER IN THE SENTENCE stops the cut BEFORE it: the words that do
				# fit are shown whole, and the wide one is neither broken nor drawn.
				var late_wide := "Masters of " + "Unbreakablesupercalifragilisticexpialidocious" + " " + long_sentence
				probe_desc.set_meta("full_text", late_wide)
				screen._dress_card(probe_card, 200.0, true)
				var late_shown: String = probe_desc.text
				_check(late_shown == "Masters of...",
					"the cut stops before a word wider than the line ('%s')" % late_shown)
				_check(not late_shown.contains("Unbreakable"),
					"no part of the wide word is drawn ('%s')" % late_shown)
		if summary != null and not cards.is_empty():
			var pick_id := ""
			for card in cards:
				var cls = card.get("cls")
				if cls != null:
					pick_id = String(cls.id)
					break
			if pick_id != "":
				screen._on_class_selected(pick_id)
				await process_frame
				var lines: PackedStringArray = summary.text.split("\n")
				_check(lines.size() == 2, "a chosen class reads in two lines ('%s')" % summary.text.replace("\n", " | "))
				_check(lines.size() == 2 and lines[1].to_lower().contains("role:") and lines[1].to_lower().contains("lane"),
					"the second line names the role and its lane ('%s')" % (lines[1] if lines.size() > 1 else ""))
				_check(summary.size.y + 0.5 >= summary.get_minimum_size().y,
					"the summary's band holds both lines (%.1f of %.1f)" % [summary.size.y, summary.get_minimum_size().y])
	# The FIRST PAINTED frame must already fit. A wasm first visit to this screen
	# costs seconds per frame, so a fit that needs two frames shows a two-row
	# strip with the last cards below the frame -- measured on the local build at
	# 640x360: cards at y 1025 / 1054, and a real pointer press selected nothing.
	var other_id := ""
	for sp in species:
		if String(sp.id) != worst_id:
			other_id = String(sp.id)
			break
	if other_id != "":
		screen._on_species_card_selected(other_id)
		# Two frames: one lays out the cards the switch just added, the next is the
		# frame the client draws. The measured fit pass needs two frames per
		# ATTEMPT and its first attempt starts only after the deferred call, so a
		# strip that is correct here is correct on the first painted frame.
		await process_frame
		await process_frame
		var fresh: Array = screen._class_cards()
		for card in fresh:
			print("  first-frame %s %s" % [String(card.name), str((card as Control).get_global_rect())])
		var fresh_view := scroll.get_global_rect().grow(-1.0)
		var early: Array = []
		for card in fresh:
			if card == null or not is_instance_valid(card):
				continue
			if not fresh_view.encloses((card as Control).get_global_rect()):
				early.append(String(card.name))
		_check(early.is_empty(),
			"the first painted frame after a species switch already fits (%s)"
				% ("all in" if early.is_empty() else ", ".join(early)))
		screen._on_species_card_selected(worst_id)
		await _settle()

	# A small window: the project stretches a 1280x720 canvas with aspect
	# `expand`, so a same-aspect 800x450 window keeps the SAME canvas -- this leg
	# proves that, and that a resize does not push a card out. (A different
	# aspect would move the canvas; no leg here covers a natural-fit canvas.)
	root.size = Vector2i(800, 450)
	await _settle()
	screen._on_strip_resized()
	await _settle()
	cards = screen._class_cards()
	print("measured strip at 800x450 root: canvas %s, viewport %s"
		% [str(root.get_visible_rect().size), str(scroll.size)])
	_report_cards(cards, "800x450 root")
	_assert_inside(cards, scroll, "800x450 root (same 1280x720 canvas)")

	# The overflow hint must be SILENT when nothing is hidden, and must name the
	# class when something is: a green strip with a warning is a lie too.
	var hint := screen.get_node_or_null("ClassOverflowHint") as Label
	var hint_state := "none"
	if hint != null and is_instance_valid(hint):
		hint_state = "visible" if hint.visible else "hidden (last text: %s)" % String(hint.text)
	_check(hint == null or not hint.visible,
		"no overflow hint is shown when every card is inside the frame (hint: %s)" % hint_state)

	# NEGATIVE CONTROL: the same strip at the natural size spills the viewport,
	# so the predicate above is capable of saying no.
	var before := cards.size()
	for card in cards:
		screen._dress_card(card, screen.STRIP_NATURAL_W, false)
	await _settle()
	cards = screen._class_cards()
	var spills: bool = not bool(screen._strip_inside(cards, scroll))
	_check(cards.size() == before, "the negative control keeps every card")
	_check(spills, "at the natural size the strip DOES spill the viewport (the gate can fail)")
	if hint != null and is_instance_valid(hint):
		print("natural-size hint: visible=%s text=%s" % [str(hint.visible), String(hint.text)])

	_finish()


## The scrim a class card's text needs. 0.8 is the authored floor: below it the
## portrait's highlights come through under the caption rows and a secondary
## label stops reading (0.6 was the shipped value when the frame was taken).
const MIN_CARD_TOP_VEIL := 0.8


## The two legibility laws a class card carries: its picture is scrimmed hard
## enough to be a FIELD for the text, and a description it has to cut stops at a
## word rather than inside one.
func _assert_card_legibility(cards: Array, label: String) -> void:
	var thin: Array = []
	var mid_word: Array = []
	var capped: Array = []
	for card in cards:
		if card == null or not is_instance_valid(card):
			continue
		var art: Node = (card as Node).get_node_or_null("Art")
		if art != null:
			var veil: float = float(art.get("top_veil"))
			if veil < MIN_CARD_TOP_VEIL:
				thin.append("%s=%.2f" % [String(card.name), veil])
		var desc: Label = (card as Node).get_node_or_null("Margin/VBox/Desc") as Label
		if desc != null:
			# THE CUT IS TEXT, NOT A HIDDEN TAIL. A compact card spends its own lines
			# and appends the ellipsis itself, so the label holds exactly what a reader
			# sees. `max_lines_visible` hiding the rest cannot be graded from outside,
			# and the round-119 frame was the only witness that it cut "slowin..."
			# mid-word.
			if desc.max_lines_visible > 0:
				capped.append(String(card.name))
			var full := str(desc.get_meta("full_text", desc.text))
			if desc.text != full:
				var stem := desc.text.trim_suffix("...")
				if not desc.text.ends_with("..."):
					mid_word.append("%s (no ellipsis: '%s')" % [String(card.name), desc.text])
				elif not full.begins_with(stem) or (full.length() > stem.length() and full.substr(stem.length(), 1) != " "):
					mid_word.append("%s ('%s')" % [String(card.name), desc.text])
	_check(thin.is_empty(), "every class card scrims its portrait enough to read (%s)%s"
		% [label, "" if thin.is_empty() else ": " + ", ".join(thin)])
	_check(mid_word.is_empty(), "no class description is cut inside a word (%s)%s"
		% [label, "" if mid_word.is_empty() else ": " + ", ".join(mid_word)])
	_check(capped.is_empty(), "no class description hides its tail behind a line cap (%s)%s"
		% [label, "" if capped.is_empty() else ": " + ", ".join(capped)])

func _report_cards(cards: Array, label: String) -> void:
	for card in cards:
		if card == null or not is_instance_valid(card):
			continue
		print("  %s %s %s" % [label, String(card.name), str((card as Control).get_global_rect())])


func _assert_inside(cards: Array, scroll: ScrollContainer, label: String) -> void:
	if cards.is_empty():
		return
	var view := scroll.get_global_rect().grow(-1.0)
	var outside: Array = []
	for card in cards:
		if card == null or not is_instance_valid(card):
			continue
		var rect := (card as Control).get_global_rect()
		if not view.encloses(rect):
			outside.append("%s %s" % [String(card.name), str(rect)])
	_check(outside.is_empty(), "every class card is fully inside the viewport (%s)" % label)
	for row in outside.slice(0, 6):
		print("  outside %s: %s" % [label, String(row)])
