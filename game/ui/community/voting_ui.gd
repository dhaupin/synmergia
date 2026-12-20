## VotingUI - In-game UI for community voting
## Migrated onto UIPanel base class.
extends "res://ui/components/ui_panel.gd"
class_name VotingUI

const DragScroll = preload("res://ui/components/drag_scroll.gd")

## The board's authored box and the tab row's authored height. The tab row is
## a thing a finger presses, so its drawn height is the tap floor when that is
## taller (the Guild pane's law).
const PANEL_W: float = 760.0
const PANEL_H: float = 560.0
const TAB_MIN: float = 36.0
const OPTION_MIN: float = 36.0
const DETAIL_W: float = 350.0

## Runtime autoload lookup (script-mode-safe; the bare
## identifier fails compile when autoloads are absent -- test_ui_doors).
func cg() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("CommunityGovernance")) if tree and tree.root else null

var _tab_row: HBoxContainer
var _pages: VBoxContainer
var _page_boxes: Array = []
var _current_section: int = 0
var _active_box: VBoxContainer
var _active_row: HBoxContainer
var _active_empty: CenterContainer
var _vote_list: ItemList
var _detail_panel: PanelContainer
var _detail_scroll: DragScroll
var _vote_detail: VBoxContainer
var _option_buttons: Array = []
var _my_votes_scroll: DragScroll
var _my_votes_status: Label
var _my_votes_empty: CenterContainer
var _my_votes_box: VBoxContainer
var _stats_box: VBoxContainer
var _current_vote_id: String = ""
var _current_voter: String = ""
var _open_votes: Array = []

signal closed()  # Alias of panel_closed for back-compat.
signal vote_cast(vote_id: String, option_id)

func _ready() -> void:
	super._ready()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()
	_setup_accessibility()


## The pane speaks for itself, its tab row and the vote list. Reused focus
## modes, so no stop is added to the Tab ring.
func _setup_accessibility() -> void:
	focus_mode = Control.FOCUS_ALL
	UIStyles.apply_accessibility(self, "Community Voting",
		"Vote on open community votes, read your record and your standing.", focus_mode)
	if _tab_row != null:
		UIStyles.apply_accessibility(_tab_row, "Voting sections",
			"Tab reaches the Active, My Votes and Stats sections.", _tab_row.focus_mode)
	if _vote_list != null:
		UIStyles.apply_accessibility(_vote_list, "Open votes",
			"One row per open vote with its vote count. Pick a row to read it.", _vote_list.focus_mode)


func _bind_service_signals() -> void:
	if not cg():
		return
	if cg().has_signal("vote_created"):
		if not cg().vote_created.is_connected(_on_vote_created):
			cg().vote_created.connect(_on_vote_created)
	if cg().has_signal("vote_closed"):
		if not cg().vote_closed.is_connected(_on_vote_closed):
			cg().vote_closed.connect(_on_vote_closed)
	if cg().has_signal("vote_expired"):
		if not cg().vote_expired.is_connected(_on_vote_expired):
			cg().vote_expired.connect(_on_vote_expired)


func _on_vote_created(_vote) -> void:
	if is_open():
		_refresh_vote_list()


func _on_vote_closed(_vote) -> void:
	if is_open():
		_refresh_vote_list()


func _on_vote_expired(_vote) -> void:
	if is_open():
		_refresh_vote_list()

func _setup_panel() -> void:
	# The base builds Panel/Main and runs the standard header (title + close X)
	# before _setup_content(); this hook authors the size and the name.
	set_title("Community Voting")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	if main == null:
		return

	# ONE TAB LAW. This pane used a TabContainer, whose stops drew as stock
	# grey tabs beside the gold TabButton boxes every other pane uses. The
	# tab row owns the chosen stop now (`UIStyles.create_tab_row`). The holder
	# keeps the name "Tabs" (Main -> Tabs -> Sections) the door tests read.
	_active_box = VBoxContainer.new()
	_active_box.name = "Tabs"
	_active_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_box.add_theme_constant_override("separation", UIStyles.space("sm"))
	main.add_child(_active_box)

	_tab_row = UIStyles.create_tab_row([
		{"id": 0, "name": "Active"},
		{"id": 1, "name": "My Votes"},
		{"id": 2, "name": "Stats"}
	], _on_section_selected)
	_tab_row.custom_minimum_size.y = maxf(TAB_MIN, UIStyles.tap_floor())
	_active_box.add_child(_tab_row)

	_pages = VBoxContainer.new()
	_pages.name = "Sections"
	_pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_box.add_child(_pages)

	_setup_active_tab()
	_setup_my_votes_tab()
	_setup_stats_tab()
	_on_section_selected(0)

## One page at a time: the row says which, the pages follow. A page refreshes
## when it is chosen, so a vote cast on Active is already in My Votes and Stats.
func _on_section_selected(index: int) -> void:
	_current_section = index
	for i in range(_page_boxes.size()):
		var page: Control = _page_boxes[i]
		if page != null and is_instance_valid(page):
			page.visible = i == index
	if index == 1:
		_refresh_my_votes()
	elif index == 2:
		_refresh_stats()

func _on_open() -> void:
	_current_vote_id = ""
	_refresh_floor_sizes()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_on_section_selected(_current_section)
	_refresh_vote_list()
	_refresh_my_votes()
	_refresh_stats()

## The pane is built while the world boots, often before the window has its
## final size, so the tap floor baked into the controls is re-read on open and
## on resize (the Guild pane's law).
func _refresh_floor_sizes() -> void:
	var floor_h: float = maxf(TAB_MIN, UIStyles.tap_floor())
	if _tab_row != null and is_instance_valid(_tab_row):
		_tab_row.custom_minimum_size.y = floor_h
	var option_h: float = maxf(OPTION_MIN, floor_h)
	for btn in _option_buttons:
		if btn != null and is_instance_valid(btn):
			(btn as Button).custom_minimum_size.y = option_h

func _on_viewport_resized() -> void:
	if not visible:
		return
	_refresh_floor_sizes()

## THE ONE SECTION HEADING (the Sky Almanac's law): the gold accent on the
## label rung, the same on every heading in the pane.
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

## A centered empty card instead of a lone muted line at the top of a blank
## list: one title, one next step, the shape every other pane uses.
func _make_empty_state(title_text: String, hint_text: String) -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = 280.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	return center

## A box is rebuilt in place: rows leave the tree first, so a second rebuild
## in the same frame never leaves two children with one name.
func _clear_box(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func _set_active_empty(show_empty: bool) -> void:
	if _active_row != null:
		_active_row.visible = not show_empty
	if _active_empty != null:
		_active_empty.visible = show_empty

func _setup_active_tab() -> void:
	var page := Control.new()
	page.name = "Active"
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(page)
	_page_boxes.append(page)

	var body := VBoxContainer.new()
	body.name = "ActiveBody"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(body)

	_active_row = HBoxContainer.new()
	_active_row.name = "ActiveRow"
	_active_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_row.add_theme_constant_override("separation", UIStyles.space("sm"))
	body.add_child(_active_row)

	_vote_list = ItemList.new()
	_vote_list.name = "VoteList"
	_vote_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vote_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# A clipped subject used to end mid-word with no sign it had been cut; the
	# ellipsis says so, and the full text is the row's tooltip.
	_vote_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_vote_list.item_selected.connect(_on_vote_selected)
	_active_row.add_child(_vote_list)

	# The detail sits in a CardPanel (the shared card box) instead of a second
	# hand-styled panel, and it scrolls: a long question, description, four
	# options and the results list used to push past the board's bottom edge.
	_detail_panel = PanelContainer.new()
	_detail_panel.name = "VoteDetail"
	_detail_panel.theme_type_variation = "CardPanel"
	_detail_panel.custom_minimum_size.x = DETAIL_W
	_detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_row.add_child(_detail_panel)

	_detail_scroll = DragScroll.new()
	_detail_scroll.name = "DetailScroll"
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.add_child(_detail_scroll)

	var gutter := MarginContainer.new()
	gutter.name = "DetailGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	_detail_scroll.add_child(gutter)

	_vote_detail = VBoxContainer.new()
	_vote_detail.name = "DetailBody"
	_vote_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vote_detail.add_theme_constant_override("separation", UIStyles.space("sm"))
	gutter.add_child(_vote_detail)

	_active_empty = _make_empty_state("No open votes",
		"Nothing is being decided right now. New votes appear here when they open.")
	_active_empty.visible = false
	body.add_child(_active_empty)

func _setup_my_votes_tab() -> void:
	# Was a static "your history will appear here" label. The service has
	# tracked every cast since the first vote; the tab just never asked.
	var page := Control.new()
	page.name = "My Votes"
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(page)
	_page_boxes.append(page)

	var body := VBoxContainer.new()
	body.name = "MyVotesBody"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", UIStyles.space("sm"))
	page.add_child(body)

	_my_votes_status = Label.new()
	_my_votes_status.name = "MyVotesStatus"
	_my_votes_status.theme_type_variation = "CaptionLabel"
	_my_votes_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_my_votes_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIStyles.set_live_region(_my_votes_status, UIStyles.LIVE_POLITE)
	body.add_child(_my_votes_status)

	_my_votes_scroll = DragScroll.new()
	_my_votes_scroll.name = "MyVotesScroll"
	_my_votes_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_my_votes_scroll)

	var gutter := MarginContainer.new()
	gutter.name = "MyVotesGutter"
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", int(UIStyles.SCROLLBAR_WIDTH) + int(UIStyles.space("xs")))
	_my_votes_scroll.add_child(gutter)

	_my_votes_box = VBoxContainer.new()
	_my_votes_box.name = "MyVotes"
	_my_votes_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_my_votes_box.add_theme_constant_override("separation", UIStyles.space("sm"))
	gutter.add_child(_my_votes_box)

	_my_votes_empty = _make_empty_state("No votes cast yet",
		"Open the Active tab, pick a vote and choose an option. Your record appears here.")
	_my_votes_empty.visible = false
	body.add_child(_my_votes_empty)

func _setup_stats_tab() -> void:
	# Was a heading with nothing under it. The progression record (level, XP,
	# participation, accuracy, badges) existed the whole time.
	var page := Control.new()
	page.name = "Stats"
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages.add_child(page)
	_page_boxes.append(page)

	var scroll := DragScroll.new()
	scroll.name = "StatsScroll"
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.name = "StatsBox"
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(vbox)

	vbox.add_child(_section_heading("Your Community Record", "StatsHeading"))

	_stats_box = VBoxContainer.new()
	_stats_box.name = "StatsRows"
	_stats_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_box.add_theme_constant_override("separation", UIStyles.space("xs"))
	vbox.add_child(_stats_box)

func _refresh_vote_list() -> void:
	if not _vote_list:
		return
	_vote_list.clear()
	_open_votes = []
	if not cg():
		_set_active_empty(true)
		_show_empty_detail()
		return

	# The jury scope lives in the service: report-validation votes are only
	# listed for a voter with the `trusted_jury` privilege.
	_open_votes = cg().get_open_votes(_current_voter)

	if _open_votes.is_empty():
		# The empty state is a card, not a fake list row: a row that is not a
		# vote breaks the 1:1 index contract _on_vote_selected relies on.
		_set_active_empty(true)
		_show_empty_detail()
		return

	_set_active_empty(false)
	for i in range(_open_votes.size()):
		var vote: Dictionary = _open_votes[i]
		var question := str(vote.get("question", "Unknown"))
		_vote_list.add_item(_vote_row_text(question, int(vote.get("total_votes", 0))))
		_vote_list.set_item_tooltip(i, question)

	# Keep the open vote chosen across a refresh (a cast re-reads it).
	if _current_vote_id != "":
		for i in range(_open_votes.size()):
			if str(_open_votes[i].get("id", "")) == _current_vote_id:
				_vote_list.select(i)
				_show_vote_detail(_current_vote_id)
				return
	_show_empty_detail()


## One line per vote. An ItemList row is a single line, so the old
## "question\n  N votes" lost the count entirely -- and a long question was
## clipped mid-word. The count rides the same line; the subject, unclipped, is
## the row's tooltip (a newline in a subject would still break the row, so it is
## folded to a space here).
static func _vote_row_text(question: String, total_votes: int) -> String:
	var subject := question.replace("\n", " ").replace("\r", " ").strip_edges()
	if subject == "":
		subject = "Unknown"
	return "%s  -  %d %s" % [subject, total_votes, "vote" if total_votes == 1 else "votes"]

## The count in words, singular at one. One phrase for the detail meta line,
## the result rows and the history cards.
static func _votes_phrase(total_votes: int) -> String:
	return "%d %s so far" % [total_votes, "vote" if total_votes == 1 else "votes"]

## Options arrive as {id, text} rows (a report vote) or as bare strings (a
## simple poll). One reader for both shapes: a string option takes its
## position as the id, so the choice buttons and the results agree.
static func _option_rows(raw: Array) -> Array:
	var out: Array = []
	for i in range(raw.size()):
		var o = raw[i]
		if o is Dictionary:
			out.append({"id": int(o.get("id", i + 1)), "text": str(o.get("text", "Option"))})
		else:
			out.append({"id": i + 1, "text": str(o)})
	return out

## Has THIS voter already cast on this vote, and for which option?
##
## The service's get_vote(vote_id, voter_id) answers `user_voted` for the
## voter the pane passes, and its history rows carry the cast option per vote.
## The pane asks the history for WHICH option this voter picked (so the results
## can mark "Your pick"); -1 means this voter has not voted.
func _pick_from_history(vote_id: String) -> int:
	if vote_id == "" or _current_voter == "" or not cg():
		return -1
	for row in cg().get_vote_history(_current_voter):
		var r: Dictionary = row
		if str(r.get("id", "")) == vote_id:
			return int(r.get("my_option", -1))
	return -1

func _show_empty_detail() -> void:
	if _vote_detail == null:
		return
	_clear_box(_vote_detail)
	_option_buttons = []
	var hint := Label.new()
	hint.name = "DetailHint"
	hint.text = "Pick a vote on the left to read it."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.theme_type_variation = "CaptionLabel"
	_vote_detail.add_child(hint)


func _on_vote_selected(index: int) -> void:
	if not cg():
		return
	if index >= 0 and index < _open_votes.size():
		var vote_data: Dictionary = _open_votes[index]
		_show_vote_detail(str(vote_data.get("id", "")))

func _show_vote_detail(vote_id: String) -> void:
	_current_vote_id = vote_id
	_clear_box(_vote_detail)
	_option_buttons = []

	if not cg():
		return

	var vote_data: Dictionary = cg().get_vote(vote_id, _current_voter)
	if vote_data.is_empty():
		# A vote that is gone releases the selection: a refresh must not keep
		# hunting for it.
		_current_vote_id = ""
		var gone := Label.new()
		gone.name = "DetailHint"
		gone.text = "This vote is no longer open."
		gone.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gone.theme_type_variation = "CaptionLabel"
		_vote_detail.add_child(gone)
		return

	var my_pick: int = _pick_from_history(vote_id)
	var has_voted: bool = my_pick >= 0 or bool(vote_data.get("user_voted", false))
	var options: Array = _option_rows(vote_data.get("options", []))

	# The question and description wrap to the card: a long poll subject used
	# to run off the right edge of the detail box.
	var question := Label.new()
	question.name = "VoteQuestion"
	question.text = str(vote_data.get("question", ""))
	question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	question.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vote_detail.add_child(question)

	var description := str(vote_data.get("description", ""))
	if description != "":
		var desc := Label.new()
		desc.name = "VoteDescription"
		desc.text = description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc.theme_type_variation = "CaptionLabel"
		_vote_detail.add_child(desc)

	var meta := Label.new()
	meta.name = "VoteMeta"
	meta.text = _votes_phrase(int(vote_data.get("total_votes", 0)))
	meta.theme_type_variation = "CaptionLabel"
	_vote_detail.add_child(meta)

	_vote_detail.add_child(HSeparator.new())

	if has_voted:
		var voted_label := Label.new()
		voted_label.name = "VotedLabel"
		voted_label.text = "You have already voted on this."
		voted_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		voted_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		voted_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
		_vote_detail.add_child(voted_label)
	elif options.is_empty():
		var none := Label.new()
		none.name = "NoOptions"
		none.text = "This vote lists no options yet."
		none.theme_type_variation = "CaptionLabel"
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_vote_detail.add_child(none)
	else:
		_vote_detail.add_child(_section_heading("Cast your vote", "ChoiceHeading"))
		var option_h: float = maxf(OPTION_MIN, UIStyles.tap_floor())
		for opt in options:
			var opt_id: int = int(opt.get("id", 0))
			var opt_text: String = str(opt.get("text", "Option"))
			# A choice is a real button in the panel's default family at the
			# tap floor, with the option as its spoken name and a tooltip that
			# says what a press does. It was a raw 35 px stock Button.
			var btn := UIStyles.create_accessible_button(opt_text, opt_text,
				"Cast your vote for this option.")
			btn.name = "Option_%d" % opt_id
			btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.custom_minimum_size.y = option_h
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.pressed.connect(func() -> void: _cast_vote(opt_id))
			_vote_detail.add_child(btn)
			_option_buttons.append(btn)

	# Results: the count in numbers AND a bar, so the share reads at a glance.
	# The old rows were muted "  text: N votes (x%)" lines with no bar, and the
	# player's own pick was indistinguishable from the rest.
	var results: Array = vote_data.get("results", [])
	if not results.is_empty():
		_vote_detail.add_child(HSeparator.new())
		_vote_detail.add_child(_section_heading("Current results", "ResultsHeading"))
		var results_box := VBoxContainer.new()
		results_box.name = "ResultsBox"
		results_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		results_box.add_theme_constant_override("separation", UIStyles.space("sm"))
		_vote_detail.add_child(results_box)
		for result in results:
			var r: Dictionary = result
			var r_id: int = int(r.get("id", 0))
			var r_text: String = str(r.get("text", "?"))
			var r_votes: int = int(r.get("votes", 0))
			var pct: float = clampf(float(r.get("percentage", 0.0)), 0.0, 100.0)
			var is_pick: bool = has_voted and r_id == my_pick
			results_box.add_child(_result_row(r_id, r_text, r_votes, pct, is_pick))


## One result row: the option and its count on the first line (a gold "Your
## pick" caption when it is this voter's choice), a bar on the second.
func _result_row(result_id: int, text: String, votes: int, pct: float, is_pick: bool) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.name = "Result_%d" % result_id
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", UIStyles.space("xs"))

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", UIStyles.space("xs"))
	row.add_child(top)

	var name_label := Label.new()
	name_label.name = "ResultName"
	name_label.text = text
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.tooltip_text = text
	top.add_child(name_label)

	if is_pick:
		var pick := Label.new()
		pick.name = "YourPick"
		pick.text = "Your pick"
		pick.theme_type_variation = "CaptionLabel"
		pick.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		top.add_child(pick)

	var count_label := Label.new()
	count_label.name = "ResultCount"
	count_label.text = "%d %s (%.1f%%)" % [votes, "vote" if votes == 1 else "votes", pct]
	count_label.theme_type_variation = "CaptionLabel"
	top.add_child(count_label)

	var bar := create_progress_bar(160, 8, false,
		UIStyles.COLORS.accent_gold if is_pick else UIStyles.COLORS.info)
	bar.name = "ResultBar"
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size.y = 8
	bar.value = pct
	bar.tooltip_text = "%s: %d %s (%.1f%%)" % [text, votes, "vote" if votes == 1 else "votes", pct]
	UIStyles.apply_accessibility(bar, "%s share" % text, bar.tooltip_text, Control.FOCUS_NONE)
	row.add_child(bar)
	return row

func _cast_vote(option_id: int) -> void:
	if not cg() or _current_voter == "":
		return
	# cast_vote(vote_id, voter_id, option_id). The arguments were SWAPPED here,
	# so every cast from this panel asked the service for a vote whose id was
	# the player's own id and failed with "Vote not found".
	var result: Dictionary = cg().cast_vote(_current_vote_id, _current_voter, option_id)

	if result.get("success", false):
		show_notification("Vote cast!", true)
		_refresh_vote_list()
		_refresh_my_votes()
		_refresh_stats()
		vote_cast.emit(_current_vote_id, option_id)
	else:
		show_notification("Vote failed: %s" % result.get("message", ""), false)

## The base owns the toast (UIPanel.show_notification): it paints the shared
## toast and honours success/error colour.
func _refresh_my_votes() -> void:
	if _my_votes_box == null or not cg():
		return
	_clear_box(_my_votes_box)
	var rows: Array = cg().get_vote_history(_current_voter) if _current_voter != "" else []
	var has_rows := not rows.is_empty()
	if _my_votes_scroll != null and is_instance_valid(_my_votes_scroll):
		_my_votes_scroll.visible = has_rows
	if _my_votes_empty != null and is_instance_valid(_my_votes_empty):
		_my_votes_empty.visible = not has_rows
	if _my_votes_status != null and is_instance_valid(_my_votes_status):
		_my_votes_status.visible = has_rows
		_my_votes_status.text = "%d %s on your record." % [rows.size(), "vote" if rows.size() == 1 else "votes"] if has_rows else ""
	if not has_rows:
		return
	for row in rows:
		var r: Dictionary = row
		_my_votes_box.add_child(_history_card(r))


## One vote on this player's record as a card: the question, then one muted
## line naming the state, the count, the option this player picked (by its
## TEXT, not its raw id) and the leader or winner.
func _history_card(r: Dictionary) -> PanelContainer:
	var vote_id := str(r.get("id", ""))
	var detail: Dictionary = cg().get_vote(vote_id, _current_voter) if vote_id != "" else {}
	var labels: Dictionary = {}
	for opt in _option_rows(detail.get("options", [])):
		labels[int(opt.get("id", 0))] = str(opt.get("text", ""))
	var my_option: int = int(r.get("my_option", -1))
	var winner: int = int(r.get("winner", -1))
	var total_votes: int = int(r.get("total_votes", 0))
	var is_open: bool = int(r.get("status", 0)) == 0

	var card := PanelContainer.new()
	card.name = "HistoryCard"
	card.theme_type_variation = "CardPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.name = "HistoryBody"
	box.add_theme_constant_override("separation", UIStyles.space("xs"))
	card.add_child(box)

	var question := Label.new()
	question.name = "HistoryQuestion"
	question.text = str(r.get("question", "?"))
	question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	question.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(question)

	var parts: Array = []
	parts.append("Open" if is_open else "Decided")
	parts.append(_votes_phrase(total_votes))
	if my_option >= 0:
		parts.append("Your pick: %s" % _option_label(labels, my_option))
	else:
		parts.append("You did not vote")
	if winner >= 0 and total_votes > 0:
		parts.append(("Leader: %s" if is_open else "Winner: %s") % _option_label(labels, winner))

	var meta := Label.new()
	meta.name = "HistoryMeta"
	meta.text = "  -  ".join(PackedStringArray(parts))
	meta.theme_type_variation = "CaptionLabel"
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(meta)
	return card

## An option's text from its id, with a plain fallback when the vote carries no
## such option any more. The old history line printed the raw id ("your pick: 2").
func _option_label(labels: Dictionary, option_id: int) -> String:
	var text := str(labels.get(option_id, ""))
	return text if text != "" else "option %d" % option_id


func _refresh_stats() -> void:
	if _stats_box == null or not cg():
		return
	_clear_box(_stats_box)
	var prog: Dictionary = cg().get_progression(_current_voter) if _current_voter != "" else cg().get_progression("")
	var stats: Dictionary = cg().get_player_mod_stats(_current_voter) if _current_voter != "" else {}
	var badge_list: Array = prog.get("badges", [])
	var rows := [
		["Level", "level", str(prog.get("level", 1))],
		["Experience", "experience", "%d / 100" % int(prog.get("experience", 0))],
		["Votes participated", "votes", str(int(prog.get("votes_participated", 0)))],
		["Accuracy", "accuracy", "%.0f%%" % (float(prog.get("accuracy", 0.0)) * 100.0)],
		["Badges", "badges", ", ".join(PackedStringArray(badge_list)) if not badge_list.is_empty() else "none yet"],
		["Reputation", "reputation", str(int(stats.get("reputation_score", 0)))],
	]
	# A two-column record: the label is a muted caption, the value primary ink.
	# It used to be six identical muted "Key: value" lines under a private
	# primary-ink heading.
	var grid := GridContainer.new()
	grid.name = "StatsGrid"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", UIStyles.space("lg"))
	grid.add_theme_constant_override("v_separation", UIStyles.space("sm"))
	_stats_box.add_child(grid)
	for row in rows:
		var key := Label.new()
		key.name = "StatKey_%s" % str(row[1])
		key.text = str(row[0])
		key.theme_type_variation = "CaptionLabel"
		grid.add_child(key)
		var value := Label.new()
		value.name = "Stat_%s" % str(row[1])
		value.text = str(row[2])
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		grid.add_child(value)

func open(voter_id: String) -> void:
	# _current_voter is set BEFORE super() because the base's open() calls
	# _on_open(), which refreshes all three tabs -- the jury scope and the
	# history must be read for THIS voter, not whoever was here at _ready.
	_current_voter = voter_id
	super(voter_id)
