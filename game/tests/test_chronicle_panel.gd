## test_chronicle_panel - the Concord Chronicle pane (Journal, J) reads cleanly.
##
## Pass 8's AAA sweep of the Chronicle found the defects a player meets:
##
##   * section headings were a raw gold override at the default body size with a
##     private 6 px spacer literal after every block, beside the label-rung gold
##     headings of every other long page;
##   * body lines painted their own muted colour override instead of the theme's
##     MutedLabel, and headings could not wrap, so a long act name pushed the
##     page wider than the board;
##   * an unlocked mystery was a bare VBox: raw gold title, a stock LineEdit with
##     no spoken name, and a raw stock "Speak" Button with no family, no
##     accessible name, no tooltip and no tap floor;
##   * a rebuild in one frame (a submit and the opened signal) left two children
##     with one name under the scroll body.
##
## The gate builds the REAL pane, drives the REAL ActsService autoload and reads
## the labels, the variations and the tooltips a player gets.
## Run: bash scripts/godot_test_runner.sh test_chronicle_panel
extends SceneTree

const CHRONICLE_UI := "res://ui/components/chronicle_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const READER := "chronicle_reader"
const UNLOCKED_MYSTERY := "mystery_the_first_vault"

var _pass: int = 0
var _fail: int = 0
var _acts: Node = null
var _sign: Node = null
var _ds: Node = null
var _ui: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("CHRONICLE_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	_ds = root.get_node_or_null("DataService")
	_sign = root.get_node_or_null("SignService")
	_acts = root.get_node_or_null("ActsService")
	_check("DataService, SignService and ActsService autoloads are present",
		_ds != null and _sign != null and _acts != null)
	if _ds == null or _sign == null or _acts == null:
		return
	# Let the backend boot settle, then read the authored data (test_acts_service's
	# own start-up, so the acts and mysteries are loaded).
	await _frames(2)
	if not _ds._loaded:
		_ds.load_all_data()
	if _sign.has_method("ensure_initialized"):
		_sign.ensure_initialized()
	if _acts.has_method("ensure_initialized"):
		_acts.ensure_initialized()
	_reset_chronicle()

	var script: Script = load(CHRONICLE_UI)
	_check("the Chronicle pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)
	_check("the pane sizes itself to its authored board",
		_ui.get_panel() != null and _ui.get_panel().custom_minimum_size == Vector2(560, 560),
		str(_ui.get_panel().custom_minimum_size) if _ui.get_panel() != null else "no Panel")
	_ui.open(READER)
	await _frames(3)
	_check("the pane opens through the UIPanel law", _ui.is_open())

	await _leg_chrome()
	_leg_closed_chronicle()
	_leg_unlocked_mystery()
	await _leg_submit_and_solved()

	_reset_chronicle()
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


## A clean ledger for the probe (the same reset test_acts_service uses).
func _reset_chronicle() -> void:
	for d in [1, 2, 3]:
		_sign._unlocked_days.erase(d)
	_acts._recorded.clear()
	_acts._next_fill.clear()
	_acts._rebuild_next_fill()
	_acts._solved.clear()


## A section heading is a direct Label child of the scroll body that paints its
## own ink (the gold accent); a body line wears the MutedLabel variation and
## paints none. Headings and lines both stay direct children: the ActsService
## gate reads them there.
func _is_heading(node: Node) -> bool:
	if not (node is Label):
		return false
	var l := node as Label
	return String(l.theme_type_variation) == "" and l.has_theme_color_override("font_color")


## Direct heading children of the scroll body.
func _section_titles() -> Array:
	var out: Array = []
	if _ui._sections == null:
		return out
	for child in _ui._sections.get_children():
		if _is_heading(child):
			out.append(child)
	return out


func _title_with(prefix: String) -> Label:
	for title in _section_titles():
		if (title as Label).text.begins_with(prefix):
			return title as Label
	return null


## --- 1: chrome, the scroll and the closed chronicle -----------------------------
func _leg_chrome() -> void:
	var main: Node = _ui.get_content()
	_check("the pane builds into Main (one box, standard header)",
		main != null and main.get_node_or_null("Header") != null)
	var title_label := main.get_node_or_null("Header/Title") as Label
	_check("the header names the Chronicle",
		title_label != null and title_label.text == "The Concord Chronicle",
		title_label.text if title_label != null else "<none>")
	var scroll: ScrollContainer = _ui._scroll
	_check("the page rides the shared DragScroll (wheel and drag)",
		scroll != null and scroll.get_script() != null
			and String(scroll.get_script().resource_path).ends_with("drag_scroll.gd"))
	_check("the page scroll is dressed with the visible palette bar",
		scroll != null and scroll.get_v_scroll_bar() != null
			and int(scroll.get_v_scroll_bar().custom_minimum_size.x) == UIStyles.SCROLLBAR_WIDTH
			and scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED)
	var gutter := _ui.find_child("ChronicleGutter", true, false) as MarginContainer
	var want_right: int = int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs"))
	_check("the gutter reserves the scrollbar lane",
		gutter != null and gutter.get_theme_constant("margin_right") == want_right,
		"%s vs %d" % [str(gutter.get_theme_constant("margin_right")) if gutter != null else "?", want_right])

	# A rebuild removes the old rows from the tree first: two refreshes in one
	# frame must not leave two children with one name.
	_ui.refresh()
	_ui.refresh()
	var duplicate_names := 0
	var seen: Dictionary = {}
	for child in _ui._sections.get_children():
		var key := String(child.name)
		if seen.has(key):
			duplicate_names += 1
		seen[key] = true
	_check("two refreshes in one frame leave no duplicate children", duplicate_names == 0, str(duplicate_names))


func _leg_closed_chronicle() -> void:
	var titles: Array = _section_titles()
	_check("every act and mystery is a section under the scroll body", titles.size() >= 9, str(titles.size()))
	_check("the first act names its recorded count",
		_title_with("Act I: The First Vault (0/3 recorded)") != null,
		_title_with("Act I: The First Vault").text if _title_with("Act I: The First Vault") != null else "<none>")
	_check("a sealed chapter is named as sealed",
		_title_with("The Vault That Answered the Sky [sealed -- the Chronicle gates it]") != null)
	_check("the closing Concord hint is a section",
		_title_with("The Skyward Concord") != null)

	# T134: the next unwalked hint sits above "Places You Have Walked" with
	# the same wording the Codex uses, even before any place is walked.
	var places_heading := _title_with("Places You Have Walked")
	var next_hint := _ui._sections.get_node_or_null("NextUnwalkedHint") as Label
	_check("the next unwalked hint sits above Places You Have Walked",
		places_heading != null and next_hint != null
			and next_hint.get_index() < places_heading.get_index()
			and next_hint.text == "Next unwalked: Meadowhaven",
		"%s at %d, heading at %d" % [next_hint.text if next_hint != null else "<none>",
			next_hint.get_index() if next_hint != null else -1,
			places_heading.get_index() if places_heading != null else -1])

	# ONE heading style: the gold accent on the label rung, wrapped, on every
	# section title (raw gold at the body size and private spacers are gone).
	var bad_style := 0
	var bad_wrap := 0
	for title in titles:
		var l := title as Label
		if not l.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold) \
				or l.get_theme_font_size("font_size") != UIStyles.font_rung("label"):
			bad_style += 1
		if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
			bad_wrap += 1
	_check("every section title is the gold accent on the label rung", bad_style == 0, str(bad_style))
	_check("every section title wraps (a long act name cannot widen the page)", bad_wrap == 0, str(bad_wrap))

	# Body lines ride the theme's MutedLabel variation (no private colour write)
	# and each section closes with a drawn rule instead of a spacer literal.
	var muted_ok := true
	var private_ink := 0
	var sealed_lines := 0
	for child in _ui._sections.get_children():
		if child is Label and not _is_heading(child):
			var l := child as Label
			if String(l.theme_type_variation) != "MutedLabel":
				muted_ok = false
			if l.has_theme_color_override("font_color"):
				private_ink += 1
			if l.text.contains("[sealed"):
				sealed_lines += 1
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
				muted_ok = false
	_check("every body line wears the MutedLabel variation and wraps", muted_ok)
	_check("no body line paints a private colour override", private_ink == 0, str(private_ink))
	_check("the closed chronicle still shows sealed frames", sealed_lines >= 1, str(sealed_lines))
	var rules := 0
	var spacers := 0
	for child in _ui._sections.get_children():
		if child is HSeparator:
			rules += 1
		elif child.get_class() == "Control":
			spacers += 1
	_check("each section closes with a drawn rule", rules == titles.size(), "%d rules for %d titles" % [rules, titles.size()])
	_check("no bare spacer Control is left in the scroll body (the 6 px literal is gone)", spacers == 0, str(spacers))


## --- 2: an unlocked mystery is a card with a real Speak button ------------------
func _leg_unlocked_mystery() -> void:
	# Day 1 open: act 1 chapter 1 records (gate) and act 3 chapter 1 records
	# (fill-in), which unlocks two mysteries.
	_sign._unlocked_days[1] = true
	_acts._on_door_opened(1)
	_ui.refresh()
	await _frames(2)
	_check("the recorded chapter moves the act's count",
		_title_with("Act I: The First Vault (1/3 recorded)") != null,
		_title_with("Act I: The First Vault").text if _title_with("Act I: The First Vault") != null else "<none>")
	var m = _acts.get_mystery(UNLOCKED_MYSTERY)
	_check("the first-vault mystery is unlocked by the recorded chapter",
		m != null and _acts.is_mystery_unlocked(UNLOCKED_MYSTERY))

	var card := _ui.find_child("MysteryCard_%s" % UNLOCKED_MYSTERY, true, false) as PanelContainer
	_check("an unlocked mystery sits on a CardPanel (no private stylebox)",
		card != null and String(card.theme_type_variation) == "CardPanel"
			and not card.has_theme_stylebox_override("panel"))
	if card == null:
		return
	var title := card.find_child("MysteryTitle", true, false) as Label
	_check("the mystery card heading is the gold accent on the label rung",
		title != null and title.text == str(m.display_name)
			and title.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
			and title.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		title.text if title != null else "<none>")
	var riddle := card.find_child("MysteryRiddle", true, false) as Label
	_check("the riddle wraps in the MutedLabel variation",
		riddle != null and riddle.text == str(m.get_riddle_line())
			and String(riddle.theme_type_variation) == "MutedLabel"
			and riddle.autowrap_mode != TextServer.AUTOWRAP_OFF)
	var floor_h: float = maxf(_ui.TAB_MIN, UIStyles.tap_floor())
	var input := card.find_child("AnswerInput_%s" % UNLOCKED_MYSTERY, true, false) as LineEdit
	_check("the answer field is named for a screen reader and carries the tap floor",
		input != null and input.placeholder_text == "speak the answer"
			and int(input.custom_minimum_size.x) == 260
			and float(input.custom_minimum_size.y) >= floor_h
			and String(input.get("accessibility_name")) == "Mystery answer",
		"name='%s' h=%s vs %s" % [str(input.get("accessibility_name")) if input != null else "?",
			str(input.custom_minimum_size.y) if input != null else "?", str(floor_h)])
	var speak := card.find_child("SpeakButton", true, false) as Button
	_check("Speak is a PrimaryButton at the tap floor with a spoken name and a tooltip",
		speak != null and speak.text == "Speak"
			and String(speak.theme_type_variation) == "PrimaryButton"
			and String(speak.get("accessibility_name")) == "Speak your answer"
			and speak.tooltip_text == "Submit your answer to this mystery."
			and float(speak.custom_minimum_size.y) >= floor_h
			and speak.focus_mode == Control.FOCUS_ALL,
		"var=%s name='%s' tip='%s' h=%s" % [String(speak.theme_type_variation) if speak != null else "?",
			str(speak.get("accessibility_name")) if speak != null else "?",
			speak.tooltip_text if speak != null else "?", str(speak.custom_minimum_size.y) if speak != null else "?"])
	var row := card.find_child("MysteryRow", true, false) as HBoxContainer
	_check("the answer row uses the sm gap rung",
		row != null and row.get_theme_constant("separation") == UIStyles.space("sm"),
		str(row.get_theme_constant("separation")) if row != null else "?")
	# The mysteries still gated by an unrecorded chapter stay sealed.
	_check("a still-gated mystery stays a sealed section (no answer field)",
		_title_with("What Answers at the Core [sealed -- the Chronicle gates it]") != null
			and _ui.find_child("MysteryCard_mystery_the_nexus_core", true, false) == null)

	# The recorded chapter line is readable in full.
	var recorded_line := ""
	for view in _acts.get_act_chapter_views("act_1_the_first_vault"):
		if view.recorded:
			recorded_line = str(view.get_record_line())
	_check("the recorded chapter's own line is on the page",
		recorded_line != "" and _label_with_text(recorded_line) != null, recorded_line.left(60))


func _label_with_text(text: String) -> Label:
	for child in _ui._sections.get_children():
		if child is Label and (child as Label).text == text:
			return child as Label
	return null


## --- 3: a wrong answer rebuilds in place; a solved mystery flips its block ------
func _leg_submit_and_solved() -> void:
	var card := _ui.find_child("MysteryCard_%s" % UNLOCKED_MYSTERY, true, false)
	var input := _ui.find_child("AnswerInput_%s" % UNLOCKED_MYSTERY, true, false) as LineEdit
	var speak := _ui.find_child("SpeakButton", true, false) as Button
	_check("the mystery card, field and button are live before the attempt",
		card != null and input != null and speak != null)
	if input == null or speak == null:
		return
	input.text = "not the words the sky said"
	speak.pressed.emit()
	await _frames(2)
	var cards: Array = _ui._sections.find_children("MysteryCard_%s" % UNLOCKED_MYSTERY, "PanelContainer", true, false)
	_check("a wrong answer keeps the mystery open as ONE card (no duplicate children)",
		cards.size() == 1, str(cards.size()))
	_check("a wrong answer records nothing", not _acts.is_mystery_solved(UNLOCKED_MYSTERY, READER))
	# An empty attempt is ignored and still leaves one card.
	var input2 := _ui.find_child("AnswerInput_%s" % UNLOCKED_MYSTERY, true, false) as LineEdit
	var speak2 := _ui.find_child("SpeakButton", true, false) as Button
	if input2 != null and speak2 != null:
		input2.text = "   "
		speak2.pressed.emit()
		await _frames(1)
	_check("an empty attempt changes nothing",
		_ui._sections.find_children("MysteryCard_%s" % UNLOCKED_MYSTERY, "PanelContainer", true, false).size() == 1)

	# Solved: the card is replaced by the solved section (riddle + record).
	_acts._solved[UNLOCKED_MYSTERY] = {READER: true}
	_ui.refresh()
	await _frames(1)
	_check("a solved mystery flips to its solved section",
		_title_with("%s -- solved" % str(_acts.get_mystery(UNLOCKED_MYSTERY).display_name)) != null)
	_check("a solved mystery no longer shows an answer field",
		_ui.find_child("MysteryCard_%s" % UNLOCKED_MYSTERY, true, false) == null)
