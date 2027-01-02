## test_party_invite_book - the LEADER's half of the invite book.
##
## The pane had an invitee's half (T187-SYN-NCKZQ) and, on the inviter's side,
## one word: "Sent to X". Accept, decline and expiry all ERASED the row, so a
## leader could not tell "still waiting" from "said no", and an invite to a
## current member was pressed into a void that answered only a log line.
##
## This gate builds the REAL pane over the REAL PartyService and asserts:
##
##   B1. An ACCEPTED invite reads as accepted, and leaves the invitee's
##       incoming list.
##   B2. A DECLINED invite reads as declined.
##   B3. An EXPIRED invite reads as expired (settled on read, not erased).
##   B4. A target already in the party is NOT OFFERED: the service names the
##       reason, the pane states it, and no open row is drawn for them.
##   B5. A second invite to the same target is refused by name.
##   B6. A body that joins closes every OTHER party's open invite to it.
##   B7. A disband closes the invites the party sent.
##   B8. The new sentences and rows FIT: the 1280x720 board draws every row
##       whole, and the body still shrinks to the 800x450 floor (414 px).
##
## Every leg that opens a party uses a FRESH leader id: the game's own party
## rate gate allows one action per three seconds per subject, and these legs are
## about the invite book, not about the gate.
##
## Run: bash scripts/godot_test_runner.sh test_party_invite_book
extends SceneTree

const PARTY_UI := "res://ui/social/party_ui.gd"

const MATE := "pbook_mate"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _ps: Node = null
var _n: int = 0
var _leader: String = ""


func _initialize() -> void:
	await process_frame
	await _run()
	print("PARTY_INVITE_BOOK: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _check(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label)
	else:
		_fail += 1
		printerr("FAIL  ", label, "  ", detail)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_ps = root.get_node_or_null("PartyService")
	_check("PartyService autoload is present", _ps != null)
	if _ps == null:
		return
	var script: Script = load(PARTY_UI)
	_check("the Party pane script loads", script != null)
	if script == null:
		return
	_ui = script.new()
	root.add_child(_ui)
	await _frames(2)

	await _leg_accepted_reads_as_accepted()
	await _leg_declined_reads_as_declined()
	await _leg_expired_reads_as_expired()
	await _leg_a_member_is_not_offered()
	await _leg_a_second_invite_is_refused()
	await _leg_a_join_closes_the_other_invites()
	await _leg_a_disband_closes_the_invites()
	await _leg_the_text_fits_both_canvases()

	await _cleanup()
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## A leader id no earlier leg has used, with its own rate/cooldown budget.
func _fresh_leader() -> String:
	_n += 1
	var pid := "pbook_lead_%d" % _n
	var gate := root.get_node_or_null("GateService")
	if gate != null and gate.has_method("reset"):
		gate.reset(pid)
	var cd := root.get_node_or_null("CooldownService")
	if cd != null and cd.has_method("cancel_all"):
		cd.cancel_all(pid)
	return pid


func _clear_timing(pid: String) -> void:
	var cd := root.get_node_or_null("CooldownService")
	if cd != null and cd.has_method("cancel_all"):
		cd.cancel_all(pid)


## A fresh leader opens a party and invites MATE. Returns the party id and sets
## `_leader`.
func _invite_mate() -> String:
	_leader = _fresh_leader()
	var party_id: String = str(_ps.create_party(_leader))
	_check("the party opened for %s" % _leader, party_id != "", party_id)
	if not bool(_ps.invite_player(_leader, MATE)):
		_check("the invite from %s could not be sent" % _leader, false, party_id)
	return party_id


func _party_of(pid: String) -> String:
	return str(_ps.get_player_party(pid).get("id", ""))


func _list() -> ItemList:
	return _ui.find_child("PendingList", true, false) as ItemList


func _rows() -> Array:
	var out: Array = []
	var list := _list()
	if list != null:
		for i in range(list.item_count):
			out.append(list.get_item_text(i))
	return out


## The one SENT row the leader sees, or "" when the list holds none.
func _sent_row() -> String:
	for text in _rows():
		if str(text).begins_with("Sent to "):
			return str(text)
	return ""


## A body that has joined a party by another door must still be named by the
## service's own refusal table, never by a second copy in the pane.
func _refusal(inviter: String) -> String:
	return str(_ps.invite_refusal(inviter, MATE))


func _mate_out() -> void:
	while bool(_ps.is_in_party(MATE)):
		if not bool(_ps.leave_party(MATE)):
			break


## --- B1: accepted -----------------------------------------------------------

func _leg_accepted_reads_as_accepted() -> void:
	_invite_mate()
	_ui.open(_leader)
	await _frames(4)
	_check("B1: the leader's open row reads 'Sent to <mate>'",
			_sent_row() == "Sent to %s" % MATE, _sent_row())
	_check("B1: the invitee accepts", bool(_ps.accept_invite(MATE)))
	_ui.open(_leader)
	await _frames(4)
	_check("B1: the row now reads ACCEPTED",
			_sent_row() == "Sent to %s - Accepted" % MATE, _sent_row())
	_check("B1: the answered invite is gone from the invitee's incoming list",
			(_ps.invites_for(MATE) as Array).is_empty(), str(_ps.invites_for(MATE)))


## --- B2: declined -----------------------------------------------------------

func _leg_declined_reads_as_declined() -> void:
	_mate_out()
	_invite_mate()
	_check("B2: the invitee declines", bool(_ps.decline_invite(MATE)))
	_ui.open(_leader)
	await _frames(4)
	_check("B2: the row now reads DECLINED",
			_sent_row() == "Sent to %s - Declined" % MATE, _sent_row())
	_check("B2: a declined row is not answerable from the invitee's side",
			not bool(_ps.accept_invite(MATE)) and not _ps.is_in_party(MATE))


## --- B3: expired ------------------------------------------------------------

func _leg_expired_reads_as_expired() -> void:
	_mate_out()
	_invite_mate()
	# Age the ONE record past its authored timeout. The service owns the timeout
	# (GameConfig.Party.INVITE_TIMEOUT_SECONDS); this leg moves the clock instead
	# of sleeping through it.
	var aged := false
	for invite_id in _ps._pending_invites:
		var inv: Dictionary = _ps._pending_invites[invite_id]
		if str(inv.get("to", "")) == MATE and str(inv.get("state", "open")) == "open":
			inv["timestamp"] = float(inv.get("timestamp", 0.0)) - 3600.0
			aged = true
	_check("B3: a waiting invite was found to age", aged)
	_ui.open(_leader)
	await _frames(4)
	_check("B3: the row now reads EXPIRED",
			_sent_row() == "Sent to %s - Expired" % MATE, _sent_row())
	_check("B3: an expired invite cannot be accepted", not bool(_ps.accept_invite(MATE)))
	_check("B3: and it is not offered to the invitee", (_ps.invites_for(MATE) as Array).is_empty())


## --- B4: a member is not offered -------------------------------------------

func _leg_a_member_is_not_offered() -> void:
	_mate_out()
	# MATE joins by the leader-gated add door, so the pane's Invite dialog is
	# asked about a CURRENT MEMBER.
	var leader := _fresh_leader()
	var party_id: String = str(_ps.create_party(leader))
	var added: Dictionary = _ps.add_member(party_id, MATE, leader)
	_check("B4: the mate is a member", bool(added.get("ok", false)), str(added))
	_check("B4: the service refuses the invite BY NAME",
			_refusal(leader) == "Already in your party.", _refusal(leader))
	_check("B4: the service's invite door agrees", not bool(_ps.invite_player(leader, MATE)))
	_ui.open(leader)
	await _frames(4)
	_ui.call("_invite_named", MATE)
	await _frames(3)
	_check("B4: the pane states the reason instead of 'Could not invite'",
			_ui._status_label.text == "Already in your party.", _ui._status_label.text)
	_check("B4: and draws no open row for a member", _sent_row() == "", _sent_row())


## --- B5: no duplicate invite ------------------------------------------------

func _leg_a_second_invite_is_refused() -> void:
	_mate_out()
	_invite_mate()
	# Same leader, same target: the cooldown is cleared because this leg is about
	# the duplicate, not about the timing token.
	_clear_timing(_leader)
	_check("B5: a second invite to the same target is refused by name",
			_refusal(_leader) == "Already invited.", _refusal(_leader))
	_ui.open(_leader)
	await _frames(4)
	_ui.call("_invite_named", MATE)
	await _frames(3)
	_check("B5: the pane states it", _ui._status_label.text == "Already invited.", _ui._status_label.text)
	var open_rows: Array = (_ps.party_invites(_party_of(_leader)) as Array).filter(
			func(r): return str(r.get("state", "")) == "open")
	_check("B5: one OPEN row, not two", open_rows.size() == 1, str(_rows()))


## --- B6: a join closes the other parties' invites ---------------------------

func _leg_a_join_closes_the_other_invites() -> void:
	# Two parties invite MATE; MATE accepts the newer. The first leader's row
	# must stop saying "Waiting" -- it can never be answered.
	_mate_out()
	_invite_mate()
	var first_leader := _leader
	var first_party := _party_of(first_leader)
	_invite_mate()
	var newer: Array = _ps.invites_for(MATE)
	_check("B6: the mate has an open invite from each party", newer.size() >= 2, str(newer))
	# The newest leader's own invite, by party id: same-second invites tie on a
	# whole-second age, so the row is picked by the party it belongs to.
	var pick := ""
	for row in newer:
		if str(row.get("party_id", "")) == _party_of(_leader):
			pick = str(row.get("id", ""))
	_check("B6: the newest party's invite is among them", pick != "", str(newer))
	_check("B6: the mate accepts the newer invite", bool(_ps.accept_invite(MATE, pick)))
	_ui.open(first_leader)
	await _frames(4)
	_check("B6: the other party's row reads CLOSED and says why",
			_rows().has("Sent to %s - joined another party" % MATE), str(_rows()))
	_check("B6: and nothing in that book still says it is waiting",
			not _rows().has("Sent to %s" % MATE), str(_rows()))
	_check("B6: the accepting party's row reads ACCEPTED",
			(_ps.party_invites(_party_of(_leader)) as Array).any(
				func(r): return str(r.get("state", "")) == "accepted"),
			str(_ps.party_invites(_party_of(_leader))))
	_check("B6: the two parties are distinct", first_party != _party_of(_leader))


## --- B7: a disband closes the invites ---------------------------------------

func _leg_a_disband_closes_the_invites() -> void:
	_mate_out()
	var party_id := _invite_mate()
	var leader := _leader
	_check("B7: the party disbands", bool(_ps.disband_party(party_id)))
	_check("B7: the invitee is left holding nothing", (_ps.invites_for(MATE) as Array).is_empty(),
			str(_ps.invites_for(MATE)))
	_check("B7: and cannot answer it", not bool(_ps.accept_invite(MATE)))
	_check("B7: the leader is out", not bool(_ps.is_in_party(leader)))


## --- B8: the text fits both canvases ---------------------------------------

## A label with clip_text + ellipsis says nothing when a sentence does not fit:
## the reason a press was refused would be unreadable. Every authored sentence is
## measured against the surface it is drawn on.
func _leg_the_text_fits_both_canvases() -> void:
	# One settled row and one OPEN row, so the list is at its widest.
	_mate_out()
	_invite_mate()
	_check("B8: the mate accepts the first invite", bool(_ps.accept_invite(MATE)))
	_clear_timing(_leader)
	_ui.open(_leader)
	await _frames(3)
	_ui.call("_invite_named", "pbook_other")
	await _frames(3)
	_check("B8: the book holds a settled row and an open one",
			_rows().any(func(t): return str(t).contains(" - "))
			and _rows().has("Sent to pbook_other"), str(_rows()))

	var list := _list()
	var font := list.get_theme_font("font")
	var size := list.get_theme_font_size("font_size")
	_check("B8: the invite list draws on the 1280x720 board", list.size.x > 0.0 and list.size.y > 0.0,
			"%.0fx%.0f" % [list.size.x, list.size.y])
	for text in _rows():
		var w: float = font.get_string_size(str(text), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_check("B8: row '%s' fits the list at 1280x720" % str(text), w <= list.size.x - 8.0,
				"%.1f of %.1f" % [w, list.size.x])

	var status: Label = _ui._status_label
	var sfont := status.get_theme_font("font")
	var ssize := status.get_theme_font_size("font_size")
	for state in _ps.INVITE_STATE_LABELS:
		var sentence: String = "Sent to %s - %s" % [MATE, str(_ps.INVITE_STATE_LABELS[state])]
		var w: float = font.get_string_size(sentence, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_check("B8: the %s row fits the list at 1280x720" % str(state), w <= list.size.x - 8.0,
				"%.1f of %.1f" % [w, list.size.x])
	for key in _ps.REFUSAL:
		var why: String = str(_ps.REFUSAL[key])
		var w: float = sfont.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, ssize).x
		_check("B8: the refusal '%s' fits the status line" % why, w <= status.size.x - 4.0,
				"%.1f of %.1f" % [w, status.size.x])

	# The 800x450 floor: the board's own minimum must still fit the 92% clamp.
	var panel := _ui.get_node("Panel") as PanelContainer
	var main := panel.get_node("Main") as VBoxContainer
	var style: StyleBox = panel.get_theme_stylebox("panel")
	var need: float = main.get_combined_minimum_size().y + style.get_minimum_size().y
	_check("B8: the body still fits the 800x450 clamp (414 px)", need <= 450.0 * 0.92 + 0.5,
			"need=%.1f" % need)
	_check("B8: the board sits inside the 1280x720 canvas",
			panel.get_global_rect().end.y <= 720.5 and panel.get_global_rect().end.x <= 1280.5,
			str(panel.get_global_rect()))


func _cleanup() -> void:
	_mate_out()
	for pid in _ps._player_parties.keys():
		var leader := str(pid)
		while bool(_ps.is_in_party(leader)):
			if not bool(_ps.leave_party(leader)):
				break
	for invite_id in _ps._pending_invites.keys():
		_ps._pending_invites.erase(invite_id)
	await process_frame
