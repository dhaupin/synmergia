## playthrough_social - the social loop: send a friend request, accept it, block
## the friend, then drive the chat pipeline across channels and the ignore book.
## It needs nothing but the local player id, so it is the cheapest slice.
extends "res://tests/support/playthrough_harness.gd"

func title() -> String:
	return "PLAYTHROUGH_SOCIAL"

func _stages(ctx: Dictionary) -> void:
	var pid: String = ctx["pid"]

	await _stage_social_friends(pid)
	await _stage_chat_social(pid)

## Stage 16: the friend request -> accept -> block loop. Two real player ids
## drive FriendsService's request/accept/block surface; asserts the loop's
## observable state (friendship, one-time accept, block auto-unfriends).
func _stage_social_friends(pid: String) -> void:
	var fsvc := get_tree().root.get_node_or_null("FriendsService")
	_ok("FriendsService up", fsvc != null)
	if fsvc == null:
		return
	var peer := "playthrough_peer"
	var accepted_signals := [0]
	var declined_signals := [0]
	fsvc.friend_request_accepted.connect(func(_fid): accepted_signals[0] += 1)
	fsvc.friend_request_declined.connect(func(_f, _t): declined_signals[0] += 1)

	var req: Dictionary = fsvc.send_friend_request(pid, "Playthrough Player", peer)
	_ok("send_friend_request succeeded", bool(req.get("success", false)), "(%s)" % str(req.get("message", "")))
	var req_id := str(req.get("request_id", ""))
	if req_id == "":
		return
	var accept: Dictionary = fsvc.accept_friend_request(peer, req_id)
	_ok("accept_friend_request succeeded", bool(accept.get("success", false)), "(%s)" % str(accept.get("message", "")))
	_ok("the two players are friends after accept", fsvc.is_friend(pid, peer))
	# Regression: accept used to ALSO emit friend_request_declined (copy-paste
	# from decline), so the UI saw an accept and a decline for one request.
	_ok("accept emitted accepted exactly once, declined not at all",
		accepted_signals[0] == 1 and declined_signals[0] == 0,
		"(accepted=%d declined=%d)" % [accepted_signals[0], declined_signals[0]])

	var blk: Dictionary = fsvc.block_player(pid, peer)
	_ok("block_player succeeded", bool(blk.get("success", false)), "(%s)" % str(blk.get("message", "")))
	_ok("blocking auto-unfriended the pair", not fsvc.is_friend(pid, peer))
	_ok("the peer can no longer interact with the blocker", not fsvc.can_interact_with(peer, pid))
	var unblk: Dictionary = fsvc.unblock_player(pid, peer)
	_ok("unblock_player succeeded", bool(unblk.get("success", false)), "(%s)" % str(unblk.get("message", "")))
	_ok("the peer can interact again after unblock", fsvc.can_interact_with(peer, pid))

## Stage 17: the chat pipeline + the ignore book. A real party makes PARTY
## chat resolve a live audience (send_message returns true + message_received
## fires); the ignore book then hides the peer's lines at the display surface
## while System stays visible.
func _stage_chat_social(pid: String) -> void:
	var csvc := get_tree().root.get_node_or_null("ChatService")
	_ok("ChatService up", csvc != null)
	if csvc == null:
		return
	var peer := "playthrough_chatter"

	# A real party makes PARTY chat resolve a live target set.
	var psvc := get_tree().root.get_node_or_null("PartyService")
	var got: Array = []
	csvc.message_received.connect(func(sender_id, channel, msg, targets): got.append([sender_id, channel, msg, targets]))
	if psvc != null:
		# create_party rides the QoS "party" bucket, which the world boot's
		# arena-gateway queue stones also spend (they enqueue the local player
		# through LobbyService.join_queue on the stream rebuilds). By this stage
		# the bucket may be empty, so retry the real call until the token
		# refills (a player would simply try again) -- bounded, not faked.
		var party_id: String = ""
		for _attempt in range(8):
			party_id = psvc.create_party(pid)
			if party_id != "":
				break
			await _settle(1.2)
		_ok("party created for chat", party_id != "", "(%s)" % party_id)
		psvc.invite_player(pid, peer)
		psvc.accept_invite(peer)
		var sent: bool = csvc.send_message(pid, csvc.Channel.PARTY, "playthrough hello")
		_ok("party chat delivered to a real audience", sent)
		_ok("message_received fired for the party line", not got.is_empty())
		psvc.leave_party(pid)
		psvc.leave_party(peer)
	else:
		_ok("PartyService up (for the chat audience)", false)

	# System messages always land, even with an ignore list.
	var sys_lines: Array = []
	csvc.message_received.connect(func(sender_id, channel, msg, _targets):
		if channel == csvc.Channel.SYSTEM:
			sys_lines.append(msg))
	csvc.send_system_message(pid, "Playthrough system line")
	_ok("send_system_message emitted a SYSTEM line", not sys_lines.is_empty())

	# The ignore book: ignoring the peer hides their lines (by id), System
	# stays visible, and unignoring restores delivery.
	var ign: Dictionary = csvc.ignore_player(pid, peer)
	_ok("ignore_player succeeded", bool(ign.get("success", false)), "(%s)" % str(ign.get("message", "")))
	_ok("is_ignored_sender reports the ignored peer", csvc.is_ignored_sender(pid, peer))
	_ok("is_ignored_sender never hides SYSTEM", not csvc.is_ignored_sender(pid, "SYSTEM"))
	var unign: Dictionary = csvc.unignore_player(pid, peer)
	_ok("unignore_player succeeded", bool(unign.get("success", false)), "(%s)" % str(unign.get("message", "")))
	_ok("the peer is no longer ignored", not csvc.is_ignored_sender(pid, peer))

	# The display surface: ChatUI (the live chat panel) drops an ignored
	# sender's line but keeps a System line.
	var mm := get_tree().root.get_node_or_null("MenuManager")
	if mm == null and get_tree().current_scene != null:
		var hud = get_tree().current_scene.get_node_or_null("HudLayer")
		mm = hud.get_node_or_null("MenuManager") if hud else null
	var chat = mm.get_node_or_null("ChatUI") if mm != null else null
	_ok("the HUD chat panel is in the tree", chat != null)
	if chat != null and chat.has_method("add_message"):
		csvc.ignore_player(pid, peer)
		var count_before: int = int(chat.get("_message_count"))
		chat.add_message(peer, csvc.Channel.SAY, "hidden line", pid)
		var after_hidden: int = int(chat.get("_message_count"))
		chat.add_message("SYSTEM", csvc.Channel.SYSTEM, "visible line", pid)
		var after_system: int = int(chat.get("_message_count"))
		_ok("ChatUI dropped the ignored sender's line", after_hidden == count_before,
			"(%d -> %d)" % [count_before, after_hidden])
		_ok("ChatUI kept the System line", after_system > after_hidden)
		csvc.unignore_player(pid, peer)
