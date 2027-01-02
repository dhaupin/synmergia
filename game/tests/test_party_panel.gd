## test_party_panel - the Party pane tells the truth in every state.
##
## The pass-8 review of the party board found six things off at 1280x720:
##
##   * "Members" and "Pending Invites" were muted labels with a private colour
##     override, not the gold section headings every other board uses;
##   * the leader was marked with a lone "*" glyph whose meaning lived only in
##     a screen-reader hint, and the GM flag was dead code (`"" if is_gm else ""`);
##   * a party with nobody invited drew a blank 100 px list box where a pending
##     invites heading sat above it;
##   * the action row drew 39 px tall, under the 44 px tap floor, and Disband
##     was offered to every member even though only the leader may disband;
##   * the panel had no status line: what a party IS (size, loot rule) and what
##     the last action answered (invite sent, left, refused) were nowhere in it;
##   * the authored size was under its own content and the lists were fixed
##     heights, so the board could neither grow on a tall canvas nor shrink to
##     the 800x450 floor.
##
## The gate builds the REAL pane, drives the REAL PartyService, and reads the
## labels, the disabled states, the tooltips and the drawn rects.
## Run: bash scripts/godot_test_runner.sh test_party_panel
extends SceneTree

const PARTY_UI := "res://ui/social/party_ui.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const LEAD := "ppanel_lead"
const MATE := "ppanel_mate"
const INVITEE := "ppanel_invitee"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _ps: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("PARTY_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)
	_ps = root.get_node_or_null("PartyService")
	_check("PartyService autoload is present", _ps != null)
	if _ps == null:
		return
	_cleanup()
	var script: Script = load(PARTY_UI)
	_check("the Party pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)
	_ui.open(LEAD)
	await _frames(4)

	await _leg_no_party()
	await _leg_start_and_invite()
	await _leg_member_view()
	await _leg_floor_min()
	await _leg_leave_and_disband()

	_cleanup()
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## Leave every probe party and drop every probe invite, so a killed earlier run
## can never stain this one.
func _cleanup() -> void:
	for pid in [MATE, INVITEE, LEAD]:
		while _ps.is_in_party(pid):
			_ps.leave_party(pid)
	for pid in [LEAD, MATE, INVITEE]:
		while _ps.decline_invite(pid):
			pass


func _panel_rect() -> Rect2:
	var panel := _ui.get_node_or_null("Panel") as PanelContainer
	return panel.get_global_rect() if panel != null else Rect2()


func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _leg_no_party() -> void:
	var floor_h := _floor()
	_check("No party: the empty card replaces the blank lists",
		_ui._party_empty.visible and not _ui._members_list.visible
			and not _ui._pending_list.visible and not _ui._pending_empty.visible)
	var title := _ui._party_empty.find_child("EmptyTitle", true, false) as Label
	var hint := _ui._party_empty.find_child("EmptyHint", true, false) as Label
	_check("No party: the card says 'No party yet' in the gold title variation",
		title != null and title.text == "No party yet"
			and String(title.theme_type_variation) == "TitleLabel",
		title.text if title != null else "<no title>")
	_check("No party: the card hint wears CaptionLabel with no private colour",
		hint != null and hint.text == "Invite a player to start a party."
			and String(hint.theme_type_variation) == "CaptionLabel"
			and not hint.has_theme_color_override("font_color"),
		hint.text if hint != null else "<no hint>")
	_check("No party: both section headings are hidden with the lists",
		not _ui._members_label.visible and not _ui._pending_label.visible)
	_check("No party: Invite stays live as the way to start a party, with its hint",
		not _ui._invite_btn.disabled and _ui._invite_btn.tooltip_text == "Invite a player to start a party.",
		_ui._invite_btn.tooltip_text)
	_check("No party: Leave is locked with a reason in its tooltip",
		_ui._leave_btn.disabled and _ui._leave_btn.tooltip_text == "Join or start a party first.",
		_ui._leave_btn.tooltip_text)
	_check("No party: Disband is locked with the same reason",
		_ui._disband_btn.disabled and _ui._disband_btn.tooltip_text == "Join or start a party first.",
		_ui._disband_btn.tooltip_text)
	_check("No party: the status line is silent (the card carries the copy)",
		_ui._status_label.text == "", "'%s'" % _ui._status_label.text)
	_check("the actions carry the tap floor (%.0f px)" % floor_h,
		_ui._invite_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._leave_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._disband_btn.custom_minimum_size.y >= floor_h - 0.01,
		"invite=%.1f leave=%.1f disband=%.1f" % [
			_ui._invite_btn.custom_minimum_size.y, _ui._leave_btn.custom_minimum_size.y,
			_ui._disband_btn.custom_minimum_size.y])
	var rect := _panel_rect()
	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	_check("the board sits inside the 1280x720 canvas",
		canvas.encloses(rect), "rect=%s" % str(rect))
	_check("the board is centred in the canvas",
		absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	var title_label := _ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check("the header reads 'Party' in the TitleLabel variation",
		title_label != null and title_label.text == "Party"
			and String(title_label.theme_type_variation) == "TitleLabel")


func _leg_start_and_invite() -> void:
	# The first invite from a player with no party creates one with them as
	# leader and sends the invite through the real service.
	_ui._invite_named(MATE)
	await _frames(3)
	_check("Invite from no party starts a party led by the caller",
		_ps.is_in_party(LEAD) and _ui._in_party() and _ui._is_leader())
	var rect := _panel_rect()
	_check("In party: the roster replaces the empty card",
		_ui._members_list.visible and not _ui._party_empty.visible
			and _ui._members_label.visible and _ui._pending_label.visible)
	_check("In party: the Members heading wears the gold accent on the body rung",
		_ui._members_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
			and _ui._members_label.get_theme_font_size("font_size") == UIStyles.font_rung("body"),
		"%s / %d" % [str(_ui._members_label.get_theme_color("font_color")),
			_ui._members_label.get_theme_font_size("font_size")])
	_check("In party: the Pending Invites heading wears the gold accent on the body rung",
		_ui._pending_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold)
			and _ui._pending_label.get_theme_font_size("font_size") == UIStyles.font_rung("body"))
	_check("In party: the leader row names the leader in words (no asterisk glyph)",
		_ui._members_list.item_count == 1
			and _ui._members_list.get_item_text(0) == "%s [Adventurer] - Leader" % LEAD,
		_ui._members_list.get_item_text(0) if _ui._members_list.item_count > 0 else "<no rows>")
	_check("In party: the sent invite shows in the pending list",
		_ui._pending_list.visible and not _ui._pending_empty.visible
			and _ui._pending_list.item_count == 1
			and _ui._pending_list.get_item_text(0) == "Sent to %s" % MATE,
		_ui._pending_list.get_item_text(0) if _ui._pending_list.item_count > 0 else "<no rows>")
	_check("In party: the status line reports the action and its ink is the success green",
		_ui._status_label.text == "Invite sent to %s." % MATE
			and _ui._status_label.tooltip_text == _ui._status_label.text
			and _ui._status_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_green),
		"'%s' %s" % [_ui._status_label.text, str(_ui._status_label.get_theme_color("font_color"))])
	_check("In party: Leave is live and Disband is live for the leader",
		not _ui._leave_btn.disabled and not _ui._disband_btn.disabled
			and _ui._disband_btn.tooltip_text == "")
	_check("In party: Invite is live with no locked reason",
		not _ui._invite_btn.disabled and _ui._invite_btn.tooltip_text == "")
	_check("In party: the action row is drawn at least the tap floor tall",
		_ui._invite_btn.size.y >= _floor() - 0.01
			and _ui._leave_btn.size.y >= _floor() - 0.01
			and _ui._disband_btn.size.y >= _floor() - 0.01,
		"invite=%.1f leave=%.1f disband=%.1f" % [
			_ui._invite_btn.size.y, _ui._leave_btn.size.y, _ui._disband_btn.size.y])
	_check("In party: the board encloses every action",
		rect.grow(1.0).encloses(_ui._invite_btn.get_global_rect())
			and rect.grow(1.0).encloses(_ui._leave_btn.get_global_rect())
			and rect.grow(1.0).encloses(_ui._disband_btn.get_global_rect()))


func _leg_member_view() -> void:
	var accepted: bool = bool(_ps.accept_invite(MATE))
	_check("the invited player accepts the party invite", accepted)
	# Reopen the leader's view: the last action's message clears, so the
	# status line falls back to the party's own summary.
	_ui.open(LEAD)
	await _frames(4)
	_check("Two members: both rows show, the leader marked and the mate plain",
		_ui._members_list.item_count == 2
			and _ui._members_list.get_item_text(0) == "%s [Adventurer] - Leader" % LEAD
			and _ui._members_list.get_item_text(1) == "%s [Adventurer]" % MATE,
		"%s | %s" % [
			_ui._members_list.get_item_text(0) if _ui._members_list.item_count > 0 else "<none>",
			_ui._members_list.get_item_text(1) if _ui._members_list.item_count > 1 else "<none>"])
	_check("Two members: the accepted invite STAYS as its outcome, not a vanished row",
			_ui._pending_list.visible and not _ui._pending_empty.visible
			and _ui._pending_list.item_count == 1
			and _ui._pending_list.get_item_text(0) == "Sent to %s - Accepted" % MATE,
			_ui._pending_list.get_item_text(0) if _ui._pending_list.item_count > 0 else "<no rows>")
	_check("Two members: the caption keeps its wording for a party that invited nobody",
			_ui._pending_empty.text == "No pending invites."
			and String(_ui._pending_empty.theme_type_variation) == "CaptionLabel",
			"'%s'" % _ui._pending_empty.text)
	_check("Two members: the summary names the size and the loot rule",
		_ui._status_label.text == "2 members - Loot: round robin.",
		"'%s'" % _ui._status_label.text)

	# The mate's view: a non-leader may leave but cannot disband.
	_ui.open(MATE)
	await _frames(4)
	_check("Mate view: Leave is live and Invite is live",
		not _ui._leave_btn.disabled and not _ui._invite_btn.disabled)
	_check("Mate view: Disband is locked with the leader-only reason",
		_ui._disband_btn.disabled
			and _ui._disband_btn.tooltip_text == "Only the party leader can disband.",
		"disabled=%s tooltip='%s'" % [str(_ui._disband_btn.disabled), _ui._disband_btn.tooltip_text])
	_ui._on_disband()
	await _frames(2)
	_check("Mate view: a forced disband call is refused and says why",
		_ui._status_label.text == "Only the party leader can disband."
			and _ui._status_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.error)
			and _ps.is_in_party(MATE) and _ui.is_open(),
		"'%s'" % _ui._status_label.text)


func _leg_floor_min() -> void:
	# The base seat law caps a board at 92% of the glass; a PanelContainer's
	# real size is its content's minimum, so the body itself must be able to
	# shrink to the 800x450 floor (414 px). Headless cannot resize the root
	# window, so the leg measures the body's own minimum: the lists at their
	# floors, the actions at the tap floor, the pending caption in place.
	var floor_h := _floor()
	var panel := _ui.get_node("Panel") as PanelContainer
	var main := panel.get_node("Main") as VBoxContainer
	var style: StyleBox = panel.get_theme_stylebox("panel")
	var need: float = main.get_combined_minimum_size().y + style.get_minimum_size().y
	_check("the lists carry authored floors, not fixed heights",
		is_equal_approx(_ui._members_list.custom_minimum_size.y, _ui.MEMBERS_MIN)
			and is_equal_approx(_ui._pending_list.custom_minimum_size.y, _ui.PENDING_MIN),
		"members=%.1f pending=%.1f" % [_ui._members_list.custom_minimum_size.y, _ui._pending_list.custom_minimum_size.y])
	_check("the body's minimum height fits the 800x450 clamp (414 px)",
		need <= 450.0 * 0.92 + 0.5, "need=%.1f" % need)
	_check("on the 1280x720 board the roster list EXPANDS past its floor",
		_ui._members_list.size.y > _ui._members_list.custom_minimum_size.y + 1.0,
		"drawn=%.1f floor=%.1f" % [_ui._members_list.size.y, _ui._members_list.custom_minimum_size.y])
	_check("the actions keep the tap floor inside the fitted body",
		_ui._invite_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._leave_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._disband_btn.custom_minimum_size.y >= floor_h - 0.01)
	await _frames(1)


func _leg_leave_and_disband() -> void:
	_ui.open(MATE)
	await _frames(4)
	_ui._on_leave()
	await _frames(3)
	_check("Leave: the mate is out of the party and the empty card is back",
		not _ps.is_in_party(MATE) and not _ui._in_party()
			and _ui._party_empty.visible and not _ui._members_list.visible
			and not _ui._members_label.visible and not _ui._pending_label.visible)
	_check("Leave: the status line names the answer in the success green",
		_ui._status_label.text == "Left the party."
			and _ui._status_label.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_green),
		"'%s'" % _ui._status_label.text)
	_check("Leave: Leave and Disband lock again with the no-party reason",
		_ui._leave_btn.disabled and _ui._disband_btn.disabled
			and _ui._disband_btn.tooltip_text == "Join or start a party first.")
	_ui.open(MATE)
	await _frames(3)
	_check("Reopening clears the last action's message",
		_ui._status_label.text == "", "'%s'" % _ui._status_label.text)

	# The leader is alone now (a party of one); Disband closes the board.
	_ui.open(LEAD)
	await _frames(4)
	_check("Leader alone: Disband is still live and the summary reads one member",
		not _ui._disband_btn.disabled and _ui._status_label.text == "1 member - Loot: round robin.",
		"'%s'" % _ui._status_label.text)
	var closed_count := [0]
	_ui.closed.connect(func() -> void: closed_count[0] += 1)
	_ui._on_disband()
	await _frames(3)
	_check("Disband: the party is gone and the board closes",
		not _ps.is_in_party(LEAD) and not _ui.is_open() and closed_count[0] == 1,
		"in_party=%s open=%s closed=%d" % [str(_ps.is_in_party(LEAD)), str(_ui.is_open()), closed_count[0]])


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
