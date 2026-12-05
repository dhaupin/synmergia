## VotingUI - In-game UI for community voting
## Migrated onto UIPanel base class.
extends "res://ui/components/ui_panel.gd"
class_name VotingUI

## Runtime autoload lookup (script-mode-safe; the bare
## identifier fails compile when autoloads are absent -- test_ui_doors).
func cg() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("CommunityGovernance")) if tree and tree.root else null

var _tab_container: TabContainer
var _vote_list: ItemList
var _vote_detail: VBoxContainer
var _current_vote_id: String = ""
var _current_voter: String = ""
var _open_votes: Array = []
var _my_votes_box: VBoxContainer
var _stats_box: VBoxContainer

signal closed()  # Alias of panel_closed for back-compat.
signal vote_cast(vote_id: String, option_id)

func _ready() -> void:
	super._ready()
	panel_closed.connect(func() -> void: closed.emit())
	_bind_service_signals()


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
	# before _setup_content(); this hook only authors the size and the name.
	set_title("Community Voting")
	set_panel_size(Vector2(760, 560))

func _setup_content() -> void:
	var main := add_content_to_panel(get_panel())
	if main == null:
		return

	_tab_container = TabContainer.new()
	_tab_container.name = "Tabs"
	_tab_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(_tab_container)

	var active_tab := Control.new()
	active_tab.name = "Active"
	_tab_container.add_child(active_tab)
	_setup_active_tab(active_tab)

	var my_votes_tab := Control.new()
	my_votes_tab.name = "My Votes"
	_tab_container.add_child(my_votes_tab)
	_setup_my_votes_tab(my_votes_tab)

	var stats_tab := Control.new()
	stats_tab.name = "Stats"
	_tab_container.add_child(stats_tab)
	_setup_stats_tab(stats_tab)

func _on_open() -> void:
	_refresh_vote_list()
	_refresh_my_votes()
	_refresh_stats()

func _setup_active_tab(tab: Control) -> void:
	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	tab.add_child(hbox)

	_vote_list = ItemList.new()
	_vote_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A clipped subject used to end mid-word with no sign it had been cut; the
	# ellipsis says so, and the full text is the row's tooltip.
	_vote_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_vote_list.item_selected.connect(_on_vote_selected)
	hbox.add_child(_vote_list)

	var detail_panel := PanelContainer.new()
	detail_panel.custom_minimum_size.x = 350
	hbox.add_child(detail_panel)

	detail_panel.add_theme_stylebox_override("panel", UIStyles.create_panel_style(UIStyles.COLORS.background,
		UIStyles.COLORS.border,
		1,
		"sm",
		"md"))

	_vote_detail = VBoxContainer.new()
	detail_panel.add_child(_vote_detail)

func _setup_my_votes_tab(tab: Control) -> void:
	# Was a static "your history will appear here" label. The service has
	# tracked every cast since the first vote; the tab just never asked.
	var scroll := preload("res://ui/components/drag_scroll.gd").new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tab.add_child(scroll)
	_my_votes_box = VBoxContainer.new()
	_my_votes_box.name = "MyVotes"
	_my_votes_box.add_theme_constant_override("separation", UIStyles.space("sm"))
	scroll.add_child(_my_votes_box)

func _setup_stats_tab(tab: Control) -> void:
	# Was a heading with nothing under it. The progression record (level, XP,
	# participation, accuracy, badges) existed the whole time.
	var vbox := VBoxContainer.new()
	vbox.name = "StatsBox"
	vbox.add_theme_constant_override("separation", UIStyles.space("sm"))
	tab.add_child(vbox)

	var heading := Label.new()
	heading.text = "Your Community Stats"
	heading.add_theme_font_size_override("font_size", UIStyles.font_rung("label"))
	heading.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	vbox.add_child(heading)

	_stats_box = VBoxContainer.new()
	_stats_box.name = "StatsRows"
	vbox.add_child(_stats_box)

func _refresh_vote_list() -> void:
	if not _vote_list:
		return
	_vote_list.clear()
	_open_votes = []
	if not cg():
		return

	# The jury scope lives in the service: report-validation votes are only
	# listed for a voter with the `trusted_jury` privilege.
	_open_votes = cg().get_open_votes(_current_voter)

	if _open_votes.is_empty():
		# The empty state belongs in the DETAIL pane, not as a fake list row:
		# a row that is not a vote breaks the 1:1 index contract _on_vote_selected
		# relies on, and it reads as a selectable item that does nothing.
		_show_empty_detail()
		return

	for i in range(_open_votes.size()):
		var vote: Dictionary = _open_votes[i]
		var question := str(vote.get("question", "Unknown"))
		_vote_list.add_item(_vote_row_text(question, int(vote.get("total_votes", 0))))
		_vote_list.set_item_tooltip(i, question)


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

func _show_empty_detail() -> void:
	if _vote_detail == null:
		return
	for child in _vote_detail.get_children():
		child.queue_free()
	var empty := Label.new()
	empty.text = "Nothing open right now."
	empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_vote_detail.add_child(empty)


func _on_vote_selected(index: int) -> void:
	if not cg():
		return
	if index >= 0 and index < _open_votes.size():
		var vote_data: Dictionary = _open_votes[index]
		_show_vote_detail(vote_data.get("id", ""))

func _show_vote_detail(vote_id: String) -> void:
	_current_vote_id = vote_id

	for child in _vote_detail.get_children():
		child.queue_free()

	if not cg():
		return

	var vote_data: Dictionary = cg().get_vote(vote_id)

	if vote_data.is_empty():
		return

	var question := Label.new()
	question.text = vote_data.get("question", "")
	question.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	question.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	question.autowrap_mode = TextServer.AUTOWRAP_WORD
	_vote_detail.add_child(question)

	var desc := Label.new()
	desc.text = vote_data.get("description", "")
	desc.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	_vote_detail.add_child(desc)

	var sep := Label.new()
	sep.custom_minimum_size.y = 10
	_vote_detail.add_child(sep)

	var has_voted: bool = vote_data.get("user_voted", false)

	if has_voted:
		var voted_label := Label.new()
		voted_label.text = " You have already voted"
		voted_label.add_theme_color_override("font_color", UIStyles.COLORS.success)
		_vote_detail.add_child(voted_label)
	else:
		var options: Array = vote_data.get("options", [])
		for option in options:
			var opt: Dictionary = option
			var opt_id: int = opt.get("id", 0)
			var opt_text: String = opt.get("text", "Option")

			var btn := Button.new()
			btn.text = opt_text
			btn.custom_minimum_size.y = 35
			btn.pressed.connect(func() -> void: _cast_vote(opt_id))
			_vote_detail.add_child(btn)

	var results: Array = vote_data.get("results", [])
	if not results.is_empty():
		var results_label := Label.new()
		results_label.text = "\nCurrent Results:"
		results_label.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
		_vote_detail.add_child(results_label)

		for result in results:
			var r: Dictionary = result
			var result_text := "  %s: %d votes (%.1f%%)" % [
				r.get("text", "?"),
				r.get("votes", 0),
				r.get("percentage", 0.0)
			]
			var result_label := Label.new()
			result_label.text = result_text
			result_label.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
			_vote_detail.add_child(result_label)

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
		_show_vote_detail(_current_vote_id)
		_refresh_my_votes()
		vote_cast.emit(_current_vote_id, option_id)
	else:
		show_notification("Vote failed: %s" % result.get("message", ""), false)

## The base owns the toast (UIPanel.show_notification): it paints the shared
## toast and honours success/error colour. This panel used to build a raw Label
## at a hardcoded (100, 100) on the root and free it after 3s.
func _refresh_my_votes() -> void:
	if _my_votes_box == null or not cg():
		return
	for child in _my_votes_box.get_children():
		child.queue_free()
	var rows: Array = cg().get_vote_history(_current_voter)
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "You have not voted yet. Open the Active tab."
		empty.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		_my_votes_box.add_child(empty)
		return
	for row in rows:
		var r: Dictionary = row
		var line := Label.new()
		var outcome := "open"
		if int(r.get("status", 0)) != 0:
			outcome = "decided"
		var mine := "you did not vote"
		if int(r.get("my_option", -1)) > 0:
			mine = "your pick: %d" % int(r.get("my_option", 0))
		line.text = "%s\n  %s, %d votes, %s" % [r.get("question", "?"), outcome,
			int(r.get("total_votes", 0)), mine]
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		_my_votes_box.add_child(line)


func _refresh_stats() -> void:
	if _stats_box == null or not cg():
		return
	for child in _stats_box.get_children():
		child.queue_free()
	var prog: Dictionary = cg().get_progression(_current_voter)
	var stats: Dictionary = cg().get_player_mod_stats(_current_voter)
	var rows := [
		["Level", str(prog.get("level", 1))],
		["Experience", "%d / 100" % int(prog.get("experience", 0))],
		["Votes participated", str(int(prog.get("votes_participated", 0)))],
		["Accuracy", "%.0f%%" % (float(prog.get("accuracy", 0.0)) * 100.0)],
		["Badges", ", ".join(PackedStringArray(prog.get("badges", []))) if not prog.get("badges", []).is_empty() else "none yet"],
		["Reputation", str(int(stats.get("reputation_score", 0)))],
	]
	for row in rows:
		var line := Label.new()
		line.text = "%s: %s" % [row[0], row[1]]
		line.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
		_stats_box.add_child(line)

func open(voter_id: String) -> void:
	# _current_voter is set BEFORE super() because the base's open() calls
	# _on_open(), which refreshes all three tabs -- the jury scope and the
	# history must be read for THIS voter, not whoever was here at _ready.
	_current_voter = voter_id
	super(voter_id)
