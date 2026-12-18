## test_voting_panel - the Community Voting pane (the Vote Board) tells the truth.
##
## Pass 8's AAA sweep of the Vote Board found the defects a player meets:
##
##   * the three tabs were a stock TabContainer (grey engine tabs) beside the
##     gold TabButton stops every other pane uses;
##   * the detail sat in a privately styled box with no scroll, so a long
##     question, description, four options and the results list ran off the
##     board;
##   * a choice was a raw 35 px stock Button with no accessible name, no family
##     and no tap floor;
##   * the results were muted text lines with no bar, and the player's own pick
##     was indistinguishable;
##   * the empty Active tab was a lone muted line at the top of a blank list and
##     the empty My Votes tab a lone muted line;
##   * My Votes printed the option's RAW ID ("your pick: 2") instead of its
##     text, and its rows were plain two-line labels;
##   * Stats was six muted "Key: value" lines under a private primary-ink
##     heading;
##   * the service's `user_voted` is false for every voter, so after a cast the
##     choice buttons stayed on screen and the next press answered "already
##     voted". The pane now reads the cast option from the voter's history.
##
## The gate builds the REAL pane, drives the REAL CommunityGovernance autoload,
## and reads the labels, the disabled states and the tooltips a player gets.
## Run: bash scripts/godot_test_runner.sh test_voting_panel
extends SceneTree

const VOTING_UI := "res://ui/community/voting_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const VOTER := "vpanel_voter"
const CREATOR := "vpanel_creator"
const QUESTION := "Should the eastern watchtower be rebuilt this season?"

var _pass: int = 0
var _fail: int = 0
var _cg: Node = null
var _ui: Node = null
var _made: Array = []


func _initialize() -> void:
	await process_frame
	await _run()
	print("VOTING_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	_cg = root.get_node_or_null("CommunityGovernance")
	_check("CommunityGovernance autoload is present", _cg != null)
	if _cg == null:
		return
	var script: Script = load(VOTING_UI)
	_check("the Voting pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)
	_ui.open(VOTER)
	await _frames(3)
	_check("the pane opens through the UIPanel law", _ui.is_open())
	_check("the pane sizes itself to its authored board",
		_ui.get_panel() != null and _ui.get_panel().custom_minimum_size == Vector2(760, 560),
		str(_ui.get_panel().custom_minimum_size) if _ui.get_panel() != null else "no Panel")

	await _leg_chrome()
	await _leg_empty()
	await _leg_detail_and_cast()
	await _leg_my_votes_and_stats()

	for vid in _made:
		_cg._votes.erase(vid)
		_cg._applied_vote_ids.erase(vid)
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


## --- 1: chrome and the tab law ------------------------------------------------
func _leg_chrome() -> void:
	var main: Node = _ui.get_content()
	_check("the pane builds into Main (one box, standard header)",
		main != null and main.get_node_or_null("Header") != null)
	var tabs_holder: Node = main.get_node_or_null("Tabs")
	_check("Tabs hangs off Main", tabs_holder != null)
	_check("Tabs is NOT a stock TabContainer", tabs_holder != null and not (tabs_holder is TabContainer))

	var row: HBoxContainer = _ui._tab_row
	_check("the pane wears the shared tab row", row != null and row.name == "TabBar")
	var stops: Array = row.get_children() if row != null else []
	var labels: Array = []
	for stop in stops:
		labels.append((stop as Button).text)
	_check("three tab stops: Active, My Votes, Stats",
		stops.size() == 3 and labels == ["Active", "My Votes", "Stats"], str(labels))
	var all_tabs := true
	for stop in stops:
		if String((stop as Button).theme_type_variation) != "TabButton":
			all_tabs = false
	_check("every stop is a TabButton variation (one tab law)", all_tabs)
	var floor_h: float = maxf(_ui.TAB_MIN, UIStyles.tap_floor())
	_check("the tab row carries the tap floor",
		row != null and float(row.custom_minimum_size.y) >= floor_h,
		"%s vs %s" % [str(row.custom_minimum_size.y), str(floor_h)])
	_check("the first stop is the chosen one", stops.size() == 3 and (stops[0] as Button).button_pressed)
	_check("only the Active page shows at open",
		_ui._page_boxes.size() == 3 and _ui._page_boxes[0].visible
			and not _ui._page_boxes[1].visible and not _ui._page_boxes[2].visible)

	# Page switching through the shared row's own press law.
	if stops.size() == 3:
		(stops[1] as Button).pressed.emit()
		await _frames(1)
		_check("pressing the My Votes stop shows that page and lights the stop",
			_ui._page_boxes[1].visible and not _ui._page_boxes[0].visible
				and (stops[1] as Button).button_pressed and not (stops[0] as Button).button_pressed)
		(stops[2] as Button).pressed.emit()
		await _frames(1)
		_check("pressing the Stats stop shows the Stats page",
			_ui._page_boxes[2].visible and not _ui._page_boxes[1].visible)
		(stops[0] as Button).pressed.emit()
		await _frames(1)
		_check("pressing Active returns to the vote list",
			_ui._page_boxes[0].visible and not _ui._page_boxes[2].visible)

	_check("the detail rides a CardPanel variation (no private stylebox)",
		_ui._detail_panel.theme_type_variation == "CardPanel"
			and not _ui._detail_panel.has_theme_stylebox_override("panel"))
	_check("the vote list keeps the ellipsis clip for long subjects",
		_ui._vote_list.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)


## --- 2: empty states -----------------------------------------------------------
func _leg_empty() -> void:
	var open_count: int = _cg.get_open_votes(VOTER).size()
	_check("no open votes exist yet in this process", open_count == 0, str(open_count))
	_check("the empty card replaces the list+detail row",
		_ui._active_empty.visible and not _ui._active_row.visible)
	var title := _ui._active_empty.find_child("EmptyTitle", true, false) as Label
	var hint := _ui._active_empty.find_child("EmptyHint", true, false) as Label
	_check("Active: the empty card says there are no open votes",
		title != null and title.text == "No open votes", title.text if title != null else "<none>")
	_check("Active: the empty card names the next step",
		hint != null and hint.text.begins_with("Nothing is being decided right now"),
		hint.text if hint != null else "<none>")
	_check("Active: the empty title rides the shared TitleLabel variation",
		title != null and String(title.theme_type_variation) == "TitleLabel")
	_check("Active: the empty hint rides CaptionLabel",
		hint != null and String(hint.theme_type_variation) == "CaptionLabel")

	_ui._on_section_selected(1)
	await _frames(1)
	_check("My Votes: the empty card replaces the scroll",
		_ui._my_votes_empty.visible and not _ui._my_votes_scroll.visible)
	var my_title := _ui._my_votes_empty.find_child("EmptyTitle", true, false) as Label
	var my_hint := _ui._my_votes_empty.find_child("EmptyHint", true, false) as Label
	_check("My Votes: the empty card says no votes yet",
		my_title != null and my_title.text == "No votes cast yet", my_title.text if my_title != null else "<none>")
	_check("My Votes: the empty card names the next step",
		my_hint != null and my_hint.text.contains("Active tab"), my_hint.text if my_hint != null else "<none>")

	_ui._on_section_selected(2)
	await _frames(1)
	var heading := _ui.find_child("StatsHeading", true, false) as Label
	_check("Stats: the section heading exists",
		heading != null and heading.text == "Your Community Record",
		heading.text if heading != null else "<none>")
	_check("Stats: the heading is the gold accent on the label rung",
		heading != null
			and heading.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
			and heading.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		"%s / %s" % [str(heading.get_theme_color("font_color")) if heading != null else "?",
			str(heading.get_theme_font_size("font_size")) if heading != null else "?"])
	var grid := _ui.find_child("StatsGrid", true, false) as GridContainer
	_check("Stats: the record is a two-column grid", grid != null and grid.columns == 2)
	var level_val := _ui.find_child("Stat_level", true, false) as Label
	_check("Stats: Level reads 1 for a fresh voter",
		level_val != null and level_val.text == "1", level_val.text if level_val != null else "<none>")
	var key := _ui.find_child("StatKey_votes", true, false) as Label
	_check("Stats: the key wears the muted caption variation",
		key != null and String(key.theme_type_variation) == "CaptionLabel")
	_ui._on_section_selected(0)
	await _frames(1)


## --- 3: detail, choice buttons, the cast, results -------------------------------
func _leg_detail_and_cast() -> void:
	var description := "The watchtower on the eastern road fell in the spring storms."
	var options := [
		{"id": 1, "text": "Yes, rebuild it now"},
		{"id": 2, "text": "No, wait for the next council"},
		{"id": 3, "text": "Maybe, after a survey of the road"},
	]
	var made: Dictionary = _cg.create_vote(_cg.VoteType.COMMUNITY_POLL, "vpanel_subject_east",
		QUESTION, description, options, CREATOR)
	_check("a poll is created", bool(made.get("success", false)), str(made.get("message", "")))
	if not bool(made.get("success", false)):
		return
	var vote_id := str(made.get("vote_id", ""))
	_made.append(vote_id)
	_cg.cast_vote(vote_id, "vpanel_neighbour", 1)
	_ui._refresh_vote_list()
	await _frames(1)
	_check("the new poll appears as one row", _ui._vote_list.item_count == 1, str(_ui._vote_list.item_count))
	_check("the row names the question and its count",
		_ui._vote_list.get_item_text(0) == "%s  -  1 vote" % QUESTION, _ui._vote_list.get_item_text(0))
	_check("the empty card is gone and the list+detail row shows",
		not _ui._active_empty.visible and _ui._active_row.visible)

	_ui._vote_list.select(0)
	_ui._on_vote_selected(0)
	await _frames(1)
	var q_lbl := _ui.find_child("VoteQuestion", true, false) as Label
	_check("detail: the question wraps in the detail card",
		q_lbl != null and q_lbl.text == QUESTION and q_lbl.autowrap_mode != TextServer.AUTOWRAP_OFF,
		q_lbl.text if q_lbl != null else "<none>")
	var d_lbl := _ui.find_child("VoteDescription", true, false) as Label
	_check("detail: the description rides the muted caption variation",
		d_lbl != null and d_lbl.text == description and String(d_lbl.theme_type_variation) == "CaptionLabel")
	var meta := _ui.find_child("VoteMeta", true, false) as Label
	_check("detail: the count line reads 1 vote so far (singular)",
		meta != null and meta.text == "1 vote so far", meta.text if meta != null else "<none>")
	var choice := _ui.find_child("ChoiceHeading", true, false) as Label
	_check("detail: the choice heading is the gold accent on the label rung",
		choice != null and choice.text == "Cast your vote"
			and choice.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
			and choice.get_theme_font_size("font_size") == UIStyles.font_rung("label"),
		choice.text if choice != null else "<none>")

	var floor_h: float = maxf(_ui.OPTION_MIN, UIStyles.tap_floor())
	var option_btns: Array = []
	for opt in options:
		var btn := _ui.find_child("Option_%d" % int(opt["id"]), true, false) as Button
		option_btns.append(btn)
		if btn == null:
			_check("option %d: the choice button exists" % int(opt["id"]), false)
			continue
		_check("option %d: text, accessible name and tooltip" % int(opt["id"]),
			btn.text == opt["text"] and String(btn.get("accessibility_name")) == opt["text"]
				and btn.tooltip_text == "Cast your vote for this option.",
			"text='%s' name='%s' tip='%s'" % [btn.text, str(btn.get("accessibility_name")), btn.tooltip_text])
		_check("option %d: tap floor, left aligned, ellipsis clip, focusable" % int(opt["id"]),
			float(btn.custom_minimum_size.y) >= floor_h and btn.alignment == HORIZONTAL_ALIGNMENT_LEFT
				and btn.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
				and btn.focus_mode == Control.FOCUS_ALL,
			"%s vs %s" % [str(btn.custom_minimum_size.y), str(floor_h)])
	_check("three choice buttons are built",
		option_btns.size() == 3 and option_btns[0] != null and option_btns[1] != null and option_btns[2] != null)
	var res_heading := _ui.find_child("ResultsHeading", true, false) as Label
	_check("detail: the results heading is a gold section heading",
		res_heading != null and res_heading.text == "Current results"
			and res_heading.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold))
	_check("detail: no 'your pick' marker while this voter has not voted",
		_ui.find_child("YourPick", true, false) == null)

	if option_btns.size() == 3 and option_btns[1] != null:
		_cg.cast_vote(vote_id, "vpanel_second", 1)
		(option_btns[1] as Button).pressed.emit()
		await _frames(2)
		var after: Dictionary = _cg.get_vote(vote_id)
		_check("pressing an option casts a vote through the service",
			int(after.get("total_votes", 0)) == 3, str(after.get("total_votes", 0)))
		var voted := _ui.find_child("VotedLabel", true, false) as Label
		_check("detail: after the cast the voted line shows",
			voted != null and voted.text == "You have already voted on this.", voted.text if voted != null else "<none>")
		_check("detail: after the cast the choice buttons are gone",
			_ui.find_child("Option_1", true, false) == null and _ui.find_child("Option_2", true, false) == null)
		_check("detail: the voted line paints the success ink",
			voted != null and voted.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.success))
		# The state is sticky on a fresh read (the service's own flag is false).
		_ui._show_vote_detail(vote_id)
		await _frames(1)
		_check("detail: re-reading the vote keeps the voted state (no stale choice buttons)",
			_ui.find_child("VotedLabel", true, false) != null and _ui.find_child("Option_2", true, false) == null)

		var box := _ui.find_child("ResultsBox", true, false) as Container
		_check("results: one row per option", box != null and box.get_child_count() == 3,
			str(box.get_child_count()) if box != null else "<none>")
		var row1 := _ui.find_child("Result_1", true, false)
		var row2 := _ui.find_child("Result_2", true, false)
		var row3 := _ui.find_child("Result_3", true, false)
		var count1: Label = null
		var count2: Label = null
		var bar1: ProgressBar = null
		var bar2: ProgressBar = null
		if row1 != null:
			count1 = row1.find_child("ResultCount", true, false) as Label
			bar1 = row1.find_child("ResultBar", true, false) as ProgressBar
		if row2 != null:
			count2 = row2.find_child("ResultCount", true, false) as Label
			bar2 = row2.find_child("ResultBar", true, false) as ProgressBar
		_check("results: the leading option names its count and share",
			count1 != null and count1.text == "2 votes (66.7%)", count1.text if count1 != null else "<none>")
		_check("results: this voter's pick names its count and share",
			count2 != null and count2.text == "1 vote (33.3%)", count2.text if count2 != null else "<none>")
		_check("results: bars carry the share",
			bar1 != null and absf(bar1.value - 66.7) < 0.2 and bar2 != null and absf(bar2.value - 33.3) < 0.2,
			"%s / %s" % [str(bar1.value) if bar1 != null else "?", str(bar2.value) if bar2 != null else "?"])
		var fill1: StyleBoxFlat = bar1.get_theme_stylebox("fill") as StyleBoxFlat if bar1 != null else null
		var fill2: StyleBoxFlat = bar2.get_theme_stylebox("fill") as StyleBoxFlat if bar2 != null else null
		_check("results: the pick's bar is gold and the rest are info ink",
			fill1 != null and fill1.bg_color.is_equal_approx(UIStyles.COLORS.info)
				and fill2 != null and fill2.bg_color.is_equal_approx(UIStyles.COLORS.accent_gold))
		var pick2: Label = null
		if row2 != null:
			pick2 = row2.find_child("YourPick", true, false) as Label
		var pick1 := row1 != null and row1.find_child("YourPick", true, false) != null
		var pick3 := row3 != null and row3.find_child("YourPick", true, false) != null
		_check("results: only this voter's pick carries the gold 'Your pick' caption",
			pick2 != null and pick2.text == "Your pick"
				and pick2.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
				and not pick1 and not pick3)

		# The vote is no longer open -> the detail says so.
		_ui._show_vote_detail("vpanel_missing_vote")
		await _frames(1)
		var gone := _ui.find_child("DetailHint", true, false) as Label
		_check("a vote that is gone says so in the detail",
			gone != null and gone.text == "This vote is no longer open.",
			gone.text if gone != null else "<none>")
		# Picking the still-open vote again shows the same voted state.
		_ui._vote_list.select(0)
		_ui._on_vote_selected(0)
		await _frames(1)
		_check("re-selecting the open vote keeps the voted state",
			_ui._vote_list.get_selected_items().has(0)
				and _ui.find_child("VotedLabel", true, false) != null
				and _ui.find_child("Option_2", true, false) == null)


## --- 4: My Votes and Stats after the cast ---------------------------------------
func _leg_my_votes_and_stats() -> void:
	_ui._on_section_selected(1)
	await _frames(2)
	_check("My Votes: the scroll shows and the empty card hides",
		_ui._my_votes_scroll.visible and not _ui._my_votes_empty.visible)
	_check("My Votes: the status line names the count",
		_ui._my_votes_status.visible and _ui._my_votes_status.text == "1 vote on your record.",
		_ui._my_votes_status.text)
	var cards: Array = _ui._my_votes_box.get_children()
	_check("My Votes: one history card for the cast vote", cards.size() == 1, str(cards.size()))
	if cards.size() == 1:
		var card := cards[0] as PanelContainer
		_check("My Votes: the card rides the CardPanel variation",
			card != null and String(card.theme_type_variation) == "CardPanel"
				and not card.has_theme_stylebox_override("panel"))
		var q := card.find_child("HistoryQuestion", true, false) as Label
		var m := card.find_child("HistoryMeta", true, false) as Label
		_check("My Votes: the card repeats the question",
			q != null and q.text == QUESTION and q.autowrap_mode != TextServer.AUTOWRAP_OFF,
			q.text if q != null else "<none>")
		_check("My Votes: the meta line names the state, count, pick text and leader",
			m != null and m.text == "Open  -  3 votes so far  -  Your pick: No, wait for the next council  -  Leader: Yes, rebuild it now",
			m.text if m != null else "<none>")
		_check("My Votes: the pick is its TEXT, not its raw id",
			m != null and not m.text.contains("Your pick: 2"))
		_check("My Votes: the meta wears the muted caption variation",
			m != null and String(m.theme_type_variation) == "CaptionLabel")

	# A decided vote: the card says Decided and names the winner.
	for vid in _made:
		var vote_obj = _cg._votes.get(vid, null)
		if vote_obj != null:
			vote_obj.status = _cg.VoteStatus.CLOSED
	_ui._refresh_my_votes()
	await _frames(1)
	var meta_closed: Label = null
	if _ui._my_votes_box.get_child_count() > 0:
		meta_closed = _ui._my_votes_box.get_child(0).find_child("HistoryMeta", true, false) as Label
	_check("My Votes: a closed vote reads Decided with its winner",
		meta_closed != null and meta_closed.text == "Decided  -  3 votes so far  -  Your pick: No, wait for the next council  -  Winner: Yes, rebuild it now",
		meta_closed.text if meta_closed != null else "<none>")

	_ui._on_section_selected(2)
	await _frames(1)
	var exp := _ui.find_child("Stat_experience", true, false) as Label
	var votes := _ui.find_child("Stat_votes", true, false) as Label
	var acc := _ui.find_child("Stat_accuracy", true, false) as Label
	var badges := _ui.find_child("Stat_badges", true, false) as Label
	_check("Stats: one cast is recorded (Votes participated 1, Experience 10 / 100)",
		votes != null and votes.text == "1" and exp != null and exp.text == "10 / 100",
		"%s / %s" % [votes.text if votes != null else "?", exp.text if exp != null else "?"])
	_check("Stats: accuracy is 0% with no decided vote scored yet",
		acc != null and acc.text == "0%", acc.text if acc != null else "<none>")
	_check("Stats: badges say none yet",
		badges != null and badges.text == "none yet", badges.text if badges != null else "<none>")
