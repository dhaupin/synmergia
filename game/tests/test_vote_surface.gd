## test_vote_surface -- the F9 panel was a room with no furniture: nothing in the
## codebase ever created a vote, so get_open_votes() always answered empty, and
## the one interactive path (cast) had its arguments swapped. This receipt walks
## the whole chain:
##
##   1. a player-conduct report opens a validation vote (the producer)
##   2. the vote carries the report's SUBJECT, never its body
##   3. a bug report opens nothing, and an URGENT report can never be voted on
##   4. the vote list is scoped to the trusted jury (`trusted_jury` privilege)
##   5. cast_vote(vote_id, voter_id, option) is the ONLY order that works
##   6. a passed vote applies its verdict to the report (the consumer)
##   7. no quorum leaves the report PENDING for a moderator, not dismissed
##   8. the outcome is applied once (a second emit changes nothing)
##   9. the panel lists what the service lists and its cast path succeeds
##
## Run: godot --headless --path . --script res://tests/test_vote_surface.gd
extends SceneTree

var _pass := 0
var _fail := 0

var _cg: Node
var _pr: Node


func _initialize() -> void:
	# Autoload-lag law: the body runs on the first idle frame.
	_run.call_deferred()


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	_cg = root.get_node_or_null("CommunityGovernance")
	_pr = root.get_node_or_null("PlayerReporter")
	if _cg == null or _pr == null:
		push_error("FAIL: CommunityGovernance/PlayerReporter autoloads are not live in script mode")
		quit(1)
		return

	_test_producer()
	_test_jury_scope()
	_test_cast_order()
	_test_verdict_applied()
	_test_no_quorum()
	await _test_panel()
	await _test_vote_row_shape()
	_test_string_options()

	print("vote_surface: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _open_report_votes() -> Array:
	return _cg.get_votes_by_type(_cg.VoteType.REPORT_VALIDATION, _cg.VoteStatus.OPEN)


## 1-3: the producer, and what it refuses to produce.
func _test_producer() -> void:
	var before: int = _open_report_votes().size()

	var abuse_body := "he said something I will not repeat here"
	var res: Dictionary = _pr.submit_report("probe_reporter_a", _pr.ReportType.ABUSE,
		{"target": "Rude_One", "reason": abuse_body})
	_check(bool(res.get("success", false)), "an abuse report is accepted", str(res.get("message", "")))
	var report_id: String = str(res.get("report_id", ""))
	var after: Array = _open_report_votes()
	_check(after.size() == before + 1, "the report opened a validation vote",
		"%d -> %d" % [before, after.size()])

	var vote_id := ""
	for row in after:
		if str(row.get("id", "")).begins_with("vote_"):
			vote_id = str(row.get("id", ""))
			break
	var detail: Dictionary = _cg.get_vote(vote_id) if vote_id != "" else {}
	_check(str(detail.get("subject_id", "")) == report_id,
		"the vote's subject is the report id", str(detail.get("subject_id", "")))
	var desc := str(detail.get("description", ""))
	_check(desc.contains("Abuse Report"), "the vote names the report's subject", desc)
	_check(not desc.contains(abuse_body),
		"the vote does NOT carry the report body (jurors see the subject only)")

	var bug: Dictionary = _pr.submit_report("probe_reporter_b", _pr.ReportType.BUG,
		{"description": "the door does not open", "steps": "walk into it"})
	_check(bool(bug.get("success", false)), "a bug report is accepted")
	_check(_open_report_votes().size() == after.size(),
		"a bug report opens NO validation vote (it is not a validity question)")

	var exploit: Dictionary = _pr.submit_report("probe_reporter_c", _pr.ReportType.EXPLOIT,
		{"description": "duplication glitch", "player": "Cheaty_McCheat"})
	_check(bool(exploit.get("success", false)), "an exploit report is accepted")
	_check(_open_report_votes().size() == after.size(),
		"an URGENT report opens NO vote (it is escalated to SYSTEM, not judged by players)")
	var refused: Dictionary = _pr.apply_community_verdict(
		str(exploit.get("report_id", "")), "valid", "probe")
	_check(not bool(refused.get("success", false)),
		"a verdict cannot be applied to an URGENT report", str(refused.get("message", "")))


## 4: report validation is the trusted jury's work.
func _test_jury_scope() -> void:
	var outsider: Array = _cg.get_open_votes("probe_outsider")
	var sees_report_vote := false
	for row in outsider:
		var d: Dictionary = _cg.get_vote(str(row.get("id", "")))
		if int(d.get("type", -1)) == _cg.VoteType.REPORT_VALIDATION:
			sees_report_vote = true
	_check(not sees_report_vote, "a non-juror is not shown report-validation votes")

	# Level 9 is `trusted_jury`; 90 participations at 10 XP each clears it.
	for i in range(90):
		_cg.record_participation("probe_juror", false)
	_check(_cg.has_privilege("probe_juror", "trusted_jury"),
		"90 participations earn the trusted_jury privilege",
		"level %d" % int(_cg.get_progression("probe_juror").get("level", 0)))
	var juror: Array = _cg.get_open_votes("probe_juror")
	var juror_sees := false
	for row in juror:
		var d: Dictionary = _cg.get_vote(str(row.get("id", "")))
		if int(d.get("type", -1)) == _cg.VoteType.REPORT_VALIDATION:
			juror_sees = true
	_check(juror_sees, "a juror IS shown report-validation votes")


## 5: the argument order the panel used to send.
func _test_cast_order() -> void:
	var votes: Array = _open_report_votes()
	if votes.is_empty():
		_check(false, "a validation vote exists to cast on")
		return
	var vote_id := str(votes[0].get("id", ""))
	var swapped: Dictionary = _cg.cast_vote("probe_voter_swapped", vote_id, 1)
	_check(not bool(swapped.get("success", false)),
		"the OLD swapped order fails (voter id read as a vote id)",
		str(swapped.get("message", "")))
	var good: Dictionary = _cg.cast_vote(vote_id, "probe_voter_swapped", 1)
	_check(bool(good.get("success", false)),
		"cast_vote(vote_id, voter_id, option) succeeds", str(good.get("message", "")))
	var again: Dictionary = _cg.cast_vote(vote_id, "probe_voter_swapped", 1)
	_check(not bool(again.get("success", false)) and str(again.get("message", "")).contains("already"),
		"a second cast from the same voter is refused", str(again.get("message", "")))
	var prog: Dictionary = _cg.get_progression("probe_voter_swapped")
	_check(int(prog.get("votes_participated", 0)) == 1,
		"casting records participation (the XP that earns the jury seat)",
		str(prog.get("votes_participated", 0)))


## 6-8: the verdict, the no-quorum rule, and idempotence.
func _test_verdict_applied() -> void:
	var votes: Array = _open_report_votes()
	if votes.is_empty():
		_check(false, "a validation vote exists to decide")
		return
	var vote_id := str(votes[0].get("id", ""))
	var vote: Object = _cg._votes.get(vote_id, null)
	if vote == null:
		_check(false, "the vote object is reachable")
		return
	var report_id: String = str(vote.subject_id)

	# Fill the quorum with option 1 ("Valid - deserves action").
	for i in range(1, 5):
		_cg.cast_vote(vote_id, "probe_juror_%d" % i, 1)
	_check(vote.get_total_votes() >= 5, "the vote reached its quorum",
		"%d votes" % vote.get_total_votes())

	vote.expires_at = 0
	await process_frame
	await process_frame
	var report: Object = _pr.get_report(report_id)
	_check(report != null, "the report is still readable")
	if report != null:
		_check(int(report.status) == int(_pr.Status.ESCALATED),
			"a passed 'valid' vote escalates the report", str(report.status))
		_check(str(report.assigned_to) == "COMMUNITY_VOTE",
			"the report records that the community decided it", str(report.assigned_to))

	# 8: applying twice must not change anything.
	var notes_before: String = str(report.resolution_notes) if report != null else ""
	var correct_before: int = int(_cg.get_progression("probe_juror_1").get("votes_correct", 0))
	_cg._on_vote_ended(vote)
	var notes_after: String = str(report.resolution_notes) if report != null else ""
	var correct_after: int = int(_cg.get_progression("probe_juror_1").get("votes_correct", 0))
	_check(notes_after == notes_before and correct_after == correct_before,
		"a second end-of-vote emit changes nothing (idempotent)",
		"notes same=%s, xp same=%s" % [notes_after == notes_before, correct_after == correct_before])


## 7: apathy is not a verdict.
func _test_no_quorum() -> void:
	var res: Dictionary = _pr.submit_report("probe_reporter_d", _pr.ReportType.ABUSE,
		{"target": "Rude_Two", "reason": "spamming the same line"})
	if not bool(res.get("success", false)):
		_check(false, "the second abuse report is accepted", str(res.get("message", "")))
		return
	var report_id := str(res.get("report_id", ""))
	var vote_id := ""
	for row in _open_report_votes():
		var d: Dictionary = _cg.get_vote(str(row.get("id", "")))
		if str(d.get("subject_id", "")) == report_id:
			vote_id = str(row.get("id", ""))
	_check(vote_id != "", "the second report opened its own vote")
	if vote_id == "":
		return

	_cg.cast_vote(vote_id, "probe_juror_7", 1)
	_cg.cast_vote(vote_id, "probe_juror_8", 1)
	var vote: Object = _cg._votes.get(vote_id, null)
	vote.expires_at = 0
	await process_frame
	await process_frame
	var report: Object = _pr.get_report(report_id)
	_check(report != null and int(report.status) == int(_pr.Status.PENDING),
		"no quorum leaves the report PENDING for a moderator",
		str(report.status) if report != null else "missing")
	_check(report != null and str(report.resolution_notes).contains("no quorum"),
		"the note says why nothing was decided",
		str(report.resolution_notes) if report != null else "")


## 9: the panel is the service's list, and its cast path works.
func _test_panel() -> void:
	var panel: Control = load("res://ui/community/voting_ui.gd").new()
	root.add_child(panel)
	await process_frame
	panel.open("probe_juror")
	await process_frame

	var listed: int = panel._vote_list.item_count if panel._vote_list != null else -1
	var expected: int = _cg.get_open_votes("probe_juror").size()
	_check(listed == expected, "the panel lists exactly what the service lists",
		"%d vs %d" % [listed, expected])
	_check(panel.get_content() != null and panel.get_content().get_node_or_null("Tabs") != null,
		"the panel builds into Main (one box, standard header)")

	# A fresh vote, cast through the PANEL (the path whose arguments were swapped).
	var res: Dictionary = _pr.submit_report("probe_reporter_e", _pr.ReportType.ABUSE,
		{"target": "Rude_Three", "reason": "blocking the doorway"})
	var report_id := str(res.get("report_id", ""))
	var vote_id := ""
	for row in _cg.get_open_votes("probe_juror"):
		var d: Dictionary = _cg.get_vote(str(row.get("id", "")))
		if str(d.get("subject_id", "")) == report_id:
			vote_id = str(row.get("id", ""))
	_check(vote_id != "", "the panel's juror sees the fresh vote")
	if vote_id == "":
		panel.queue_free()
		return

	panel._show_vote_detail(vote_id)
	panel._cast_vote(1)
	await process_frame
	var after: Dictionary = _cg.get_vote(vote_id)
	_check(int(after.get("total_votes", 0)) == 1,
		"a vote cast through the PANEL reaches the service",
		"%d votes" % int(after.get("total_votes", 0)))
	panel.queue_free()
	await process_frame


## 11: bare string options. `create_vote` accepts `["Yes", "No"]`, but
## Vote.get_results() read `option.id` / `option.text` on a String and raised a
## script error. Options are normalised at the door now ({id, text}, ids 1..N),
## and get_vote(vote_id, voter_id) answers `user_voted` for the asking voter.
func _test_string_options() -> void:
	var made: Dictionary = _cg.create_vote(_cg.VoteType.COMMUNITY_POLL, "probe_subject_strings",
		"String options?", "A poll with bare string options.", ["Yes", "No"], "probe_creator")
	_check(bool(made.get("success", false)), "a poll with bare string options is created",
		str(made.get("message", "")))
	if not bool(made.get("success", false)):
		return
	var vote_id := str(made.get("vote_id", ""))
	var detail: Dictionary = _cg.get_vote(vote_id, "probe_juror_strings")
	var results: Array = detail.get("results", [])
	_check(results.size() == 2 and str(results[0].get("text", "")) in ["Yes", "No"],
		"get_vote answers results for string options without a script error",
		"%d rows" % results.size())
	_check(bool(detail.get("user_voted", false)) == false,
		"user_voted is false for a voter who has not cast")
	var cast: Dictionary = _cg.cast_vote(vote_id, "probe_juror_strings", 1)
	_check(bool(cast.get("success", false)), "the voter casts on the string-option poll",
		str(cast.get("message", "")))
	var after: Dictionary = _cg.get_vote(vote_id, "probe_juror_strings")
	_check(bool(after.get("user_voted", false)) == true,
		"user_voted is true for the voter who cast, when get_vote is asked for that voter")
	_check(bool(_cg.get_vote(vote_id).get("user_voted", true)) == false,
		"and it is still false for a get_vote call with no voter (the old default)")
	_cg.set_current_voter("probe_juror_strings")
	_check(bool(_cg.get_vote(vote_id).get("user_voted", false)) == true,
		"set_current_voter makes the one-argument get_vote answer for that voter")
	_cg.set_current_voter("")

## 10: a row is ONE line. An ItemList row is single-line, so the old
## "question\n  N votes" dropped the count, and a long question was clipped
## mid-word with no sign it had been cut.
func _test_vote_row_shape() -> void:
	var long_q := ("Should the northern bridge be rebuilt before the harvest festival "
		+ "opens, given that the ferry only runs twice a day and the road is washed "
		+ "out?\n(proposed by the ferry guild)")
	var made: Dictionary = _cg.create_vote(_cg.VoteType.COMMUNITY_POLL, "probe_subject_long",
		long_q, "A poll about the bridge.", ["Yes", "No"], "probe_creator")
	_check(bool(made.get("success", false)), "a poll with a long subject is created",
		str(made.get("message", "")))
	if not bool(made.get("success", false)):
		return

	var panel: Control = load("res://ui/community/voting_ui.gd").new()
	root.add_child(panel)
	await process_frame
	panel.open("probe_juror")
	await process_frame
	panel._refresh_vote_list()

	var row := -1
	for i in range(panel._vote_list.item_count):
		if str(panel._vote_list.get_item_tooltip(i)).begins_with("Should the northern bridge"):
			row = i
	_check(row >= 0, "the long poll is a row in the panel")
	if row >= 0:
		var text := str(panel._vote_list.get_item_text(row))
		_check(not text.contains("\n"), "the row is ONE line", text)
		_check(text.contains("0 votes"), "the row still names the count", text)
		_check(str(panel._vote_list.get_item_tooltip(row)) == long_q,
			"the unclipped subject is the row's tooltip")
	_check(panel._vote_list.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"a clipped subject shows an ellipsis rather than ending mid-word")
	_check(panel._vote_row_text("one\ntwo", 1) == "one two  -  1 vote",
		"a newline in a subject is folded, and a single vote is singular",
		panel._vote_row_text("one\ntwo", 1))
	panel.queue_free()
	await process_frame
