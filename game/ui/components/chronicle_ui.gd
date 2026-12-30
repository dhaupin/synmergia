## ChronicleUI -- the Concord Chronicle reader (labs/prd-psy.md section 5)
##
## The shelf for the shard's shared memory: every act the tribe has
## unlocked, every recorded chapter readable in full, unrecorded ones
## as sealed frames that say what they wait on (never the lesson).
## Built to grow: future mysteries, puzzles, and lore blocks hang on
## the same scroll via _add_section().
##
## Hotkey: J ("journal"). Registered in MenuManager as "chronicle".
## The almanac's "Open the Chronicle" button lands here too.
extends "res://ui/components/ui_panel.gd"

class_name ChronicleUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")

const PANEL_W: float = 560.0
const PANEL_H: float = 560.0
const TAB_MIN: float = 36.0

var _sections: VBoxContainer
var _scroll: DragScroll
## The mystery answer fields and Speak buttons, rebuilt with every refresh.
## Their height is the LIVE finger floor, so they are re-read on every refresh
## and on every window resize (the bank's law).
var _floor_controls: Array = []


func _ready() -> void:
	super._ready()
	# Re-pull service truth every time the panel opens.
	panel_opened.connect(refresh)
	refresh()


func _setup_panel() -> void:
	set_title("The Concord Chronicle")
	set_panel_size(Vector2(PANEL_W, PANEL_H))


func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	if main == null:
		return
	_scroll = DragScroll.new()
	_scroll.name = "ChronicleScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_scroll)
	# Reserve the scrollbar's lane so a long line never clips under the bar
	# (the Sky Almanac's law).
	var gutter := MarginContainer.new()
	gutter.name = "ChronicleGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	_scroll.add_child(gutter)
	_sections = VBoxContainer.new()
	_sections.name = "ChronicleBody"
	_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sections.add_theme_constant_override("separation", UIStyles.space("sm"))
	gutter.add_child(_sections)
	# A pane built at boot on a small glass baked that glass's larger floor into
	# its controls; back at 1280x720 they stayed overgrown. Re-read on resize.
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_refresh_floor):
		vp.size_changed.connect(_refresh_floor)
	if not resized.is_connected(_refresh_floor):
		resized.connect(_refresh_floor)


## Re-read the control floor from the live glass. Only a real change is
## written, so the resize it asks for settles instead of looping.
func _refresh_floor() -> void:
	var floor_h: float = maxf(TAB_MIN, UIStyles.tap_floor())
	for ctrl in _floor_controls:
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		if absf((ctrl as Control).custom_minimum_size.y - floor_h) > 0.5:
			(ctrl as Control).custom_minimum_size.y = floor_h


## Rebuild every section from service truth. The Chronicle withholds
## what no door has paid for: unrecorded chapters render as sealed
## frames (they name what they WAIT on -- calendar knowledge, not the
## lesson itself).
func refresh() -> void:
	if _sections == null:
		return
	for child in _sections.get_children():
		# Rows leave the tree first: two refreshes in one frame (a submit and
		# the opened signal) used to leave two children with one name.
		_sections.remove_child(child)
		child.queue_free()
	_floor_controls.clear()
	_add_acts_section()
	_add_mysteries_section()
	_add_places_section()
	_add_concord_hint()
	_refresh_floor()


## ONE SECTION HEADING (the Sky Almanac's law): the gold accent on the label
## rung, the same on every heading in the scroll. The headings used to be a
## raw gold override at the default body size with a 6 px spacer literal after
## each block.
func _section_heading(text: String, node_name: String = "") -> Label:
	var label := Label.new()
	if node_name != "":
		label.name = node_name
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	return label


## A wrapped body line in the muted body rung. The theme's MutedLabel owns the
## size and the ink, so no private colour override is painted here.
func _body_line(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.theme_type_variation = "MutedLabel"
	return l


## The acts and chapters, readable in full once recorded.
func _add_acts_section() -> void:
	if ActsService == null:
		return
	ActsService.ensure_initialized()
	var act_ids: Array = ActsService.get_acts().keys()
	act_ids.sort()
	for aid in act_ids:
		var act = ActsService.get_act(str(aid))
		if act == null:
			continue
		var lines: Array = []
		if not str(act.description).is_empty():
			lines.append(str(act.description))
		for view in ActsService.get_act_chapter_views(str(aid)):
			if view.recorded:
				lines.append("")
				lines.append(view.get_record_line())
			elif int(view.gate_day) >= 0:
				lines.append("%d. [sealed -- opens when day %d's Ancient is earned]" % [int(view.index), int(view.gate_day)])
			else:
				lines.append("%d. [sealed -- the next door open records it]" % int(view.index))
		_add_section("%s (%d/%d recorded)" % [str(act.display_name), ActsService.get_recorded_chapters(str(aid)).size(), act.get_chapter_count()], lines)


## Chronicle mysteries (data/mysteries/): locked mysteries tease,
## unlocked ones show the riddle + an answer field, solved ones record
## the finding. The riddle IS the data; answers are derived from the
## sky's own record, never stored.
func _add_mysteries_section() -> void:
	if ActsService == null:
		return
	ActsService.ensure_initialized()
	var mystery_ids: Array = ActsService.get_mysteries().keys()
	mystery_ids.sort()
	for mid in mystery_ids:
		var m = ActsService.get_mystery(str(mid))
		if m == null:
			continue
		if not ActsService.is_mystery_unlocked(str(mid)):
			_add_section("%s [sealed -- the Chronicle gates it]" % str(m.display_name), [
				"Some records wait for their chapter.",
			])
			continue
		if ActsService.is_mystery_solved(str(mid), _observer_id()):
			_add_section("%s -- solved" % str(m.display_name), [
				str(m.riddle),
				"",
				"The record opens. The Concord remembers who paid attention.",
			])
			continue
		# Unlocked and unsolved: the riddle + the attempt field, on a card.
		_add_mystery_card(str(mid), m)


## An unlocked, unsolved mystery is an interactive block, so it sits on a
## CardPanel: heading (gold, label rung), wrapped riddle (muted body), then one
## row with the answer field and a green Speak button at the tap floor. The
## button was a raw stock Button with no accessible name and no floor height,
## and the row had no gap of its own.
func _add_mystery_card(mid: String, m) -> void:
	var card := PanelContainer.new()
	card.name = "MysteryCard_%s" % mid
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sections.add_child(card)

	var box := VBoxContainer.new()
	box.name = "MysteryBody"
	box.add_theme_constant_override("separation", UIStyles.space("sm"))
	card.add_child(box)

	box.add_child(_section_heading(str(m.display_name), "MysteryTitle"))
	var riddle := _body_line(str(m.get_riddle_line()))
	riddle.name = "MysteryRiddle"
	box.add_child(riddle)

	var row := HBoxContainer.new()
	row.name = "MysteryRow"
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	box.add_child(row)

	var floor_h: float = maxf(TAB_MIN, UIStyles.tap_floor())
	var input := LineEdit.new()
	input.name = "AnswerInput_%s" % mid
	input.placeholder_text = "speak the answer"
	input.custom_minimum_size.x = 260
	input.custom_minimum_size.y = floor_h
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.apply_accessibility(input, "Mystery answer",
		"Type the answer to the riddle, then press Speak.")
	# Enter in the answer field speaks the answer: the field used to ignore
	# Enter, so a player who typed the answer and pressed Return saw nothing.
	input.text_submitted.connect(_on_mystery_answer_entered.bind(mid, input))
	row.add_child(input)
	_floor_controls.append(input)

	var btn := UIStyles.create_accessible_button("Speak", "Speak your answer",
		"Submit your answer to this mystery.")
	btn.name = "SpeakButton"
	btn.theme_type_variation = "PrimaryButton"
	btn.custom_minimum_size.y = floor_h
	btn.pressed.connect(_on_mystery_submit.bind(mid, input))
	row.add_child(btn)
	_floor_controls.append(btn)

	_sections.add_child(HSeparator.new())


## Whose ledger are we reading? PlayerManager local player in-game;
## a stable offline id for headless contexts.
func _observer_id() -> String:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_method("get_local_player"):
		var local = pm.get_local_player()
		if local != null and "entity_id" in local:
			var eid := str(local.entity_id)
			if not eid.is_empty():
				return eid
	return "chronicle_reader"


## Enter in the answer field is the same door as the Speak button.
func _on_mystery_answer_entered(_text: String, mystery_id: String, input: LineEdit) -> void:
	_on_mystery_submit(mystery_id, input)


## An attempt was spoken: route through ActsService truth, then
## feedback toast + rebuild (solved mysteries flip their block).
func _on_mystery_submit(mystery_id: String, input: LineEdit) -> void:
	var attempt := str(input.text)
	if ActsService == null or attempt.strip_edges().is_empty():
		return
	var result: Dictionary = ActsService.attempt_mystery(mystery_id, _observer_id(), attempt)
	if NotificationService != null:
		var msg := ""
		var NotifKindConst = load("res://core/notifications/notification_kind.gd").NotifKind
		var kind: int = NotifKindConst.CUSTOM
		match str(result.get("reason", "")):
			"":
				msg = "The Chronicle accepts your answer."
				kind = NotifKindConst.ACHIEVEMENT_UNLOCKED
			"wrong":
				msg = "The record stays silent. That is not what the sky said."
			"locked":
				msg = "The Chronicle gates this mystery still."
			"already":
				msg = "You have already answered this one."
			_:  # "unknown" and anything unexpected
				msg = "The Chronicle holds no such record."
		NotificationService.notify(
			kind,
			msg,
			"ChronicleUI",
			"chronicle:mystery:%s:%s" % [mystery_id, str(result.get("reason", "err"))],
			{"mystery_id": mystery_id},
			_observer_id()
		)
	var audio = get_node_or_null("/root/AudioService")
	if audio != null and audio.has_method("play_ui"):
		if bool(result.get("ok", false)):
			audio.play_ui("mystery_solved", -2.0)
		else:
			audio.play_ui("ui_click", -8.0)
	refresh()


## The places this player has stood in this session (T125). Every entry is the
## place's own authored lore row from world_content -- the same record the
## Codex reads -- listed in visit order with its full text: title, then the
## five prose fields (overview, people, first sight, history, hook). Each
## visited title carries the one seen mark the shared visit ledger drives
## (T131), so it matches the "seen" mark the Codex place rows use. Above
## the section sits the same next-unwalked hint the Codex shows (T134),
## word for word, from the same ledger and the same authored place order.
func _add_places_section() -> void:
	var zm := get_node_or_null("/root/ZoneManager")
	var ds := get_node_or_null("/root/DataService")
	if zm == null or ds == null:
		return
	if not zm.has_method("visited_place_ids") or not ds.has_method("get_lore_for_place"):
		return
	var visited: Array = zm.visited_place_ids(_observer_id())
	if ds.has_method("next_unwalked_hint"):
		var hint := _body_line(str(ds.next_unwalked_hint(visited)))
		hint.name = "NextUnwalkedHint"
		_sections.add_child(hint)
	_add_section("Places You Have Walked", [])
	for pid in visited:
		var row: Dictionary = ds.get_lore_for_place(str(pid))
		if row.is_empty():
			continue
		var lines: Array = []
		for field in ["overview", "people", "first_sight", "history", "hook"]:
			var line := str(row.get(field, "")).strip_edges()
			if line != "":
				lines.append(line)
		_add_section("%s [seen]" % str(row.get("title", str(pid))), lines)


## The living part of the world: a short pointer into the Concord loop.
func _add_concord_hint() -> void:
	_add_section("The Skyward Concord", [
		"Four windows a day, one sign each. Three watchers make a glyph public.",
		"Assemble the code and tomorrow's Ancient door opens -- and the Chronicle takes its chapter.",
		"Watch the sky from the almanac (V) or at any Concord Stone.",
	])


## EXTENSION POINT for future mysteries and puzzles: append a titled
## block of lines to the scroll, closed by a rule. Keep copy historical
## (prd-psy.md section 4) -- record, lesson, observation; never faith
## language. Headings and lines stay DIRECT children of `_sections` (the
## almanac and the ActsService gate read them there).
func _add_section(title: String, lines: Array) -> void:
	if _sections == null:
		return
	_sections.add_child(_section_heading(title))
	for line in lines:
		_sections.add_child(_body_line(str(line)))
	_sections.add_child(HSeparator.new())
