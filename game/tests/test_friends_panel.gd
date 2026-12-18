## test_friends_panel - the Friends pane gates its actions and speaks its state.
##
## Pass 6's AAA sweep of the social panes found the Friends board carrying six
## defects a player meets on the first open:
##
##   * Accept, Decline and Unblock were always enabled and silently did nothing
##     when no row was selected (the Bank pane's Withdraw law: a disabled
##     button says so before the click, and the status line says what to do);
##   * clicking a friend row opened a Remove Friend prompt straight away, so a
##     plain selection ran a destructive prompt before the player asked for
##     any action;
##   * a friend row showed no status in words: an online friend with no zone
##     looked exactly like an offline one, and an offline friend said nothing;
##   * the Requests tab's "Received:" label was a muted body-rung caption
##     instead of the gold section heading, and the "+ Add Friend" label
##     carried a plus sign;
##   * the buttons had no tap-floor of their own (the theme's pad draws ~36);
##   * the Add Friend request sent `_player_id` as the sender's NAME, so the
##     recipient read "From: <entity id>".
##
## The gate builds the REAL pane, drives the REAL FriendsService, and reads
## the labels, the disabled states and the tooltips the player actually gets.
## Run: bash scripts/godot_test_runner.sh test_friends_panel
extends SceneTree

const FRIENDS_UI := "res://ui/social/friends_list.gd"
const UIStyles := preload("res://ui/components/ui_styles.gd")

const ME := "fpanel_a"
const BOB := "fpanel_b"
const CARA := "fpanel_c"
const DAN := "fpanel_d"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _fs: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("FRIENDS_PANEL: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
	_fs = root.get_node_or_null("FriendsService")
	_check("FriendsService autoload is present", _fs != null)
	if _fs == null:
		return
	_cleanup()
	var script: Script = load(FRIENDS_UI)
	_check("the Friends pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await process_frame
	_ui.open(ME)
	await _frames(3)
	_ui._refresh_all()
	await _frames(2)

	await _leg_empty()
	await _leg_friend_rows()
	await _leg_remove_flow()
	await _leg_requests()
	await _leg_blocked()
	_leg_sender_name()

	_cleanup()
	_ui.queue_free()
	await process_frame


func _cleanup() -> void:
	for pair in [[ME, BOB], [ME, CARA], [BOB, ME], [CARA, ME], [ME, "fpanel_unknown"], [ME, "fpanel_target"], ["fpanel_target", ME]]:
		_fs.remove_friend(pair[0], pair[1])
	if _fs.is_blocked(ME, DAN):
		_fs.unblock_player(ME, DAN)
	for rid in _fs._pending_requests.keys():
		var req = _fs._pending_requests[rid]
		if req.from_player_id in [ME, BOB, CARA, DAN, "fpanel_unknown", "fpanel_target"] or req.to_player_id in [ME, BOB, CARA, DAN, "fpanel_unknown", "fpanel_target"]:
			_fs._cancel_request(req)


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _modal_count(host: Node) -> int:
	var n: int = 0
	for child in host.get_children():
		var scr = child.get_script()
		if scr != null and str((scr as Script).resource_path).ends_with("interaction_modal.gd"):
			n += 1
	return n


func _find_modal(host: Node) -> Node:
	for child in host.get_children():
		var scr = child.get_script()
		if scr != null and str((scr as Script).resource_path).ends_with("interaction_modal.gd"):
			return child
	return null


func _leg_empty() -> void:
	var floor_h: float = maxf(_ui.TAB_MIN, UIStyles.tap_floor())
	# --- Friends tab, no friends --------------------------------------------
	_check("Friends: the empty card replaces the blank list",
		_ui._friends_empty.visible and not _ui._friends_list.visible)
	_check("Friends: Add Friend is live", not _ui._add_btn.disabled)
	_check("Friends: Remove Friend is locked with a reason in its tooltip",
		_ui._remove_btn.disabled and _ui._remove_btn.tooltip_text == "Select a friend first.",
		_ui._remove_btn.tooltip_text)
	_check("Friends: the status line is empty while the card carries the copy",
		_ui._friends_status.text == "", _ui._friends_status.text)
	_check("Friends: the Add Friend label has no plus sign",
		_ui._add_btn.text == "Add Friend", _ui._add_btn.text)
	var empty_hint := _ui._friends_empty.find_child("EmptyHint", true, false) as Label
	_check("Friends: the empty hint names the real button",
		empty_hint != null and empty_hint.text == "Use Add Friend to add someone.",
		empty_hint.text if empty_hint != null else "<none>")

	# --- Requests tab, empty ------------------------------------------------
	var requests_page: Node = _ui._page_boxes[1]
	var heading: Label = null
	for child in requests_page.find_children("*", "Label", true, false):
		var label := child as Label
		if label != null and label.text == "Friend Requests" and String(label.theme_type_variation) == "":
			heading = label
	_check("Requests: the section heading exists", heading != null)
	if heading != null:
		_check("Requests: the heading wears the gold accent (not muted text_secondary)",
			heading.get_theme_color("font_color").is_equal_approx(UIStyles.COLORS.accent_gold),
			str(heading.get_theme_color("font_color")))
		_check("Requests: the heading sits on the body rung",
			heading.get_theme_font_size("font_size") == UIStyles.font_rung("body"),
			str(heading.get_theme_font_size("font_size")))
	_check("Requests: the empty card is shown", _ui._requests_empty.visible)
	_check("Requests: Accept and Decline are locked with a reason",
		_ui._accept_btn.disabled and _ui._decline_btn.disabled
			and _ui._accept_btn.tooltip_text == "Select a request first."
			and _ui._decline_btn.tooltip_text == "Select a request first.",
		_ui._accept_btn.tooltip_text)
	_check("Requests: the status line is empty while the list is empty",
		_ui._requests_status.text == "", _ui._requests_status.text)

	# --- Blocked tab, empty -------------------------------------------------
	_check("Blocked: the empty card is shown", _ui._blocked_empty.visible)
	_check("Blocked: Unblock is locked with a reason",
		_ui._unblock_btn.disabled and _ui._unblock_btn.tooltip_text == "Select a player first.",
		_ui._unblock_btn.tooltip_text)
	_check("Blocked: the status line is empty while the list is empty",
		_ui._blocked_status.text == "", _ui._blocked_status.text)

	# --- The tap floor -------------------------------------------------------
	_check("Every action button carries the tap floor as its own minimum height",
		_ui._add_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._remove_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._accept_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._decline_btn.custom_minimum_size.y >= floor_h - 0.01
			and _ui._unblock_btn.custom_minimum_size.y >= floor_h - 0.01,
		"add=%.1f floor=%.1f" % [_ui._add_btn.custom_minimum_size.y, floor_h])
	_check("The DRAWN Add Friend button is at least the tap floor tall",
		_ui._add_btn.size.y >= floor_h - 0.01,
		"drawn=%.1f floor=%.1f" % [_ui._add_btn.size.y, floor_h])


func _leg_friend_rows() -> void:
	var added: Dictionary = _fs.add_friend(ME, BOB, "Bob")
	_check("Bob is added to the probe friend list", bool(added.get("success", false)))
	_fs.set_player_online(BOB, "Bob", "Haven")
	_ui._refresh_all()
	await _frames(2)
	_check("Friends: the list replaces the empty card",
		_ui._friends_list.visible and not _ui._friends_empty.visible)
	var online_text: String = _ui._friends_list.get_item_text(0) if _ui._friends_list.item_count > 0 else ""
	_check("Friends: an online row says Online and the zone in WORDS",
		online_text == "Bob - Online (Haven)", online_text)
	_check("Friends: the status line counts friends and online ones",
		_ui._friends_status.text == "1 friend, 1 online. Select one to remove.",
		_ui._friends_status.text)

	_fs.update_player_zone(BOB, "")
	_ui._refresh_all()
	online_text = _ui._friends_list.get_item_text(0)
	_check("Friends: an online friend with no shared zone still reads Online",
		online_text == "Bob - Online", online_text)

	_fs.set_player_offline(BOB)
	_ui._refresh_all()
	await _frames(2)
	var offline_text: String = _ui._friends_list.get_item_text(0)
	_check("Friends: an offline row says when the friend was last seen",
		offline_text == "Bob - Last seen just now", offline_text)
	_check("Friends: the offline row is dimmed as well as worded",
		_ui._friends_list.get_item_custom_fg_color(0).is_equal_approx(UIStyles.COLORS.text_disabled),
		str(_ui._friends_list.get_item_custom_fg_color(0)))
	_check("Friends: the status line drops to zero online",
		_ui._friends_status.text == "1 friend, 0 online. Select one to remove.",
		_ui._friends_status.text)


func _leg_remove_flow() -> void:
	# Selecting a row must NOT open a prompt on its own (the old defect).
	_ui._friends_list.select(0)
	_ui._on_friend_selected(0)
	await _frames(1)
	_check("Friends: picking a row opens NO modal by itself", _modal_count(_ui) == 0,
		"modals=%d" % _modal_count(_ui))
	_check("Friends: picking a row unlocks Remove Friend and names the pick",
		not _ui._remove_btn.disabled and _ui._friends_status.text == "Selected: Bob.",
		_ui._friends_status.text + " / disabled=" + str(_ui._remove_btn.disabled))
	_check("Friends: Remove Friend wears the DangerButton family",
		String(_ui._remove_btn.theme_type_variation) == "DangerButton",
		String(_ui._remove_btn.theme_type_variation))

	# The explicit button asks the question.
	_ui._on_remove_friend()
	await _frames(1)
	_check("Friends: Remove Friend opens the confirm modal", _modal_count(_ui) == 1,
		"modals=%d" % _modal_count(_ui))
	var modal := _find_modal(_ui)
	if modal != null:
		modal.queue_free()
		await _frames(2)

	# Confirming removes the row; the pane goes back to its empty state.
	var removed: Dictionary = _fs.remove_friend(ME, BOB)
	_check("the probe friend is removed", bool(removed.get("success", false)))
	_ui._refresh_friends()
	await _frames(2)
	_check("Friends: the list goes back to the empty card",
		_ui._friends_empty.visible and not _ui._friends_list.visible)
	_check("Friends: Remove Friend locks again and the status line clears",
		_ui._remove_btn.disabled and _ui._friends_status.text == "",
		"disabled=%s text=%s" % [str(_ui._remove_btn.disabled), _ui._friends_status.text])


func _leg_requests() -> void:
	var sent: Dictionary = _fs.send_friend_request(CARA, "Cara", ME)
	_check("Cara's friend request is sent", bool(sent.get("success", false)), str(sent.get("message", "")))
	_ui._refresh_all()
	await _frames(2)
	_check("Requests: the list replaces the empty card",
		_ui._requests_list.visible and not _ui._requests_empty.visible)
	_check("Requests: the row names the sender",
		_ui._requests_list.item_count == 1 and _ui._requests_list.get_item_text(0) == "From: Cara",
		_ui._requests_list.get_item_text(0) if _ui._requests_list.item_count > 0 else "<no rows>")
	_check("Requests: Accept and Decline stay locked until a row is picked",
		_ui._accept_btn.disabled and _ui._decline_btn.disabled
			and _ui._accept_btn.tooltip_text == "Select a request first.",
		"disabled=%s tooltip=%s" % [str(_ui._accept_btn.disabled), _ui._accept_btn.tooltip_text])
	_check("Requests: the status line says what to do",
		_ui._requests_status.text == "Select a request, then choose Accept or Decline.",
		_ui._requests_status.text)

	_ui._requests_list.select(0)
	_ui._on_request_selected(0)
	await _frames(1)
	_check("Requests: picking a row unlocks Accept and Decline",
		not _ui._accept_btn.disabled and not _ui._decline_btn.disabled
			and _ui._accept_btn.tooltip_text == "",
		"disabled=%s" % str(_ui._accept_btn.disabled))
	_check("Requests: the status line names the picked request",
		_ui._requests_status.text == "Selected: request from Cara.", _ui._requests_status.text)

	_ui._on_accept_request()
	await _frames(2)
	_check("Requests: accepting empties the list and re-locks the buttons",
		_ui._requests_empty.visible and _ui._accept_btn.disabled and _ui._decline_btn.disabled
			and _ui._requests_status.text == "",
		_ui._requests_status.text)
	# The accepter's list names the sender from the request, so the row reads
	# Cara's name at once (the service used to store it blank until her next
	# login).
	_check("Friends: Cara is now on the friends list, offline and named",
		_ui._friends_list.item_count == 1
			and _ui._friends_list.get_item_text(0) == "Cara - Offline",
		_ui._friends_list.get_item_text(0) if _ui._friends_list.item_count > 0 else "<no rows>")
	_fs.remove_friend(ME, CARA)

	# A sender with no name in the request must still not draw " - Offline":
	# the row falls back to the player id.
	var unknown := "fpanel_unknown"
	_fs.send_friend_request(unknown, "", ME)
	var anon_id := ""
	for req in _fs.get_pending_requests_received(ME):
		if str(req.get("from_player_id", "")) == unknown:
			anon_id = str(req.get("id", ""))
	if anon_id != "":
		_fs.accept_friend_request(ME, anon_id)
	_ui._refresh_all()
	await _frames(2)
	var anon_row := ""
	for i in range(_ui._friends_list.item_count):
		if _ui._friends_list.get_item_text(i).begins_with(unknown):
			anon_row = _ui._friends_list.get_item_text(i)
	_check("Friends: a nameless sender falls back to the player id",
		anon_row == "%s - Offline" % unknown,
		anon_row if anon_row != "" else "<no row>")
	_fs.remove_friend(ME, unknown)

	# The requester's side: the accepted friend is named from the request's
	# recipient name, not the requester's own name (the old bug).
	var other := "fpanel_target"
	var sent_out: Dictionary = _fs.send_friend_request(ME, "Me", other, "Target")
	var out_id := str(sent_out.get("request_id", ""))
	if out_id != "":
		_fs.accept_friend_request(other, out_id)
	var target_name := ""
	for row in _fs.get_friends(ME):
		if str(row.get("player_id", "")) == other:
			target_name = str(row.get("player_name", ""))
	_check("Friends: the requester's entry names the accepter, not themselves",
		target_name == "Target", "name='%s'" % target_name)
	_fs.remove_friend(ME, other)
	_fs.remove_friend(other, ME)


func _leg_blocked() -> void:
	var blocked: Dictionary = _fs.block_player(ME, DAN, "probe")
	_check("Dan is blocked for the probe", bool(blocked.get("success", false)))
	_ui._refresh_all()
	await _frames(2)
	_check("Blocked: the list replaces the empty card",
		_ui._blocked_list.visible and not _ui._blocked_empty.visible)
	_check("Blocked: the row names the blocked player",
		_ui._blocked_list.item_count == 1 and _ui._blocked_list.get_item_text(0) == DAN,
		_ui._blocked_list.get_item_text(0) if _ui._blocked_list.item_count > 0 else "<no rows>")
	_check("Blocked: Unblock stays locked until a row is picked, with a reason",
		_ui._unblock_btn.disabled and _ui._unblock_btn.tooltip_text == "Select a player first.",
		_ui._unblock_btn.tooltip_text)
	_check("Blocked: the status line says what to do",
		_ui._blocked_status.text == "Select a player, then choose Unblock.",
		_ui._blocked_status.text)

	_ui._blocked_list.select(0)
	_ui._on_blocked_selected(0)
	await _frames(1)
	_check("Blocked: picking a row unlocks Unblock and names the pick",
		not _ui._unblock_btn.disabled and _ui._blocked_status.text == "Selected: %s." % DAN,
		_ui._blocked_status.text)

	_ui._on_unblock()
	await _frames(2)
	_check("Blocked: unblocking empties the list and re-locks the button",
		_ui._blocked_empty.visible and _ui._unblock_btn.disabled
			and _ui._blocked_status.text == "",
		_ui._blocked_status.text)


func _leg_sender_name() -> void:
	# With no live body the sender falls back to the player id; the request must
	# carry that, not a second copy of the id under the name field. When a body
	# exists the display name wins (read here through the same helper).
	var pm: Node = root.get_node_or_null("PlayerManager")
	var expected: String = ME
	if pm != null:
		var shown: String = str(pm.get("character_name"))
		if shown != "" and shown != "Player":
			expected = shown
	_check("the friend request's sender name is the display name (or the id with no body)",
		_ui._local_display_name() == expected,
		"got=%s expected=%s" % [_ui._local_display_name(), expected])


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok   %s" % label)
	else:
		_fail += 1
		print("  FAIL %s%s" % [label, (" (%s)" % detail) if detail != "" else ""])
