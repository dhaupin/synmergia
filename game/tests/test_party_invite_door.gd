## test_party_invite_door - a party invite can be ANSWERED (T187-SYN-NCKZQ).
##
## The Party pane had an inviter's half and no invitee's half: the pending
## section read `get_pending_invites(party_id)` -- the PARTY's sent rows -- and
## was hidden unless you were already in a party, so the one player who needed
## it (invited, not yet in a party) saw nothing. `accept_invite` had no live
## caller at all: every call site in the repo was a test or a probe. A player
## could be invited and could never answer.
##
## This gate builds the REAL pane over the REAL PartyService and asserts:
##
##   D1. The INVITEE's row exists with no party: the section is visible, the
##       row reads "From <inviter>", and the "No party yet" card yields to it.
##   D2. The answer row appears with a received invite and both buttons are
##       DISABLED until a row is picked (an invite you did not pick is not an
##       invite you answered).
##   D3. Accept joins the inviter's party and clears the row.
##   D4. Decline removes the invite and joins nothing.
##   D5. A SENT row (the leader's view) never arms the buttons.
##
## Run: bash scripts/godot_test_runner.sh test_party_invite_door
extends SceneTree

const PARTY_UI := "res://ui/social/party_ui.gd"

const MATE := "pidoor_mate"
## One inviter per leg: the service's authored invite cooldown is 30 s per
## inviter, so a leg that re-invited from the same body would be refused by
## the cooldown and prove nothing about the pane.
const LEAD := "pidoor_lead"
const LEAD2 := "pidoor_lead2"
const LEAD3 := "pidoor_lead3"

var _pass: int = 0
var _fail: int = 0
var _ui: Node = null
var _ps: Node = null


func _initialize() -> void:
	await process_frame
	await _run()
	print("PARTY_INVITE_DOOR: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (the pane did not build)")
		quit(1)
		return
	quit(1 if _fail > 0 else 0)


func _run() -> void:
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

	await _leg_the_invitee_sees_their_row()
	await _leg_the_answer_row_follows_the_selection()
	await _leg_accept_joins()
	await _leg_decline_removes()
	await _leg_a_sent_row_is_not_answerable()

	_cleanup()
	_ui.queue_free()
	await process_frame


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _cleanup() -> void:
	var cd := root.get_node_or_null("CooldownService")
	if cd != null and cd.has_method("cancel_all"):
		for pid in [LEAD, LEAD2, LEAD3, MATE]:
			cd.cancel_all(pid)
	for pid in [MATE, LEAD, LEAD2, LEAD3]:
		while _ps.is_in_party(pid):
			_ps.leave_party(pid)
	for pid in [LEAD, LEAD2, LEAD3, MATE]:
		while _ps.decline_invite(pid):
			pass


## `inviter` starts a party and invites MATE, who has no party at all.
func _invite_mate(inviter: String) -> String:
	var party_id: String = str(_ps.create_party(inviter))
	if not bool(_ps.invite_player(inviter, MATE)):
		_check("the invite from %s could not be sent" % inviter, false, party_id)
	return party_id


func _rows() -> Array:
	var out: Array = []
	var list := _list()
	if list != null:
		for i in range(list.item_count):
			out.append(list.get_item_text(i))
	return out


func _list() -> ItemList:
	return _ui.find_child("PendingList", true, false) as ItemList


func _btn(node_name: String) -> Button:
	return _ui.find_child(node_name, true, false) as Button


func _answer_row() -> HBoxContainer:
	return _ui.get("_answer_row") as HBoxContainer


## --- D1: the invitee's own row, with no party -------------------------------

func _leg_the_invitee_sees_their_row() -> void:
	_invite_mate(LEAD)
	_ui.open(MATE)
	await _frames(4)
	var rows := _rows()
	_check("D1: the invitee's pending list is VISIBLE with no party",
			_list() != null and _list().visible, "list hidden")
	_check("D1: the row names the INVITER",
			rows.size() == 1 and str(rows[0]).begins_with("From "), str(rows))
	_check("D1: the row carries the inviter's id when the world has no body for them",
			rows.size() == 1 and str(rows[0]) == "From %s" % LEAD, str(rows))
	_check("D1: the 'No party yet' card yields to a waiting invite",
			not (_ui.get("_party_empty") as Control).visible)
	_check("D1: the section heading is shown for the invitee",
			(_ui.get("_pending_label") as Label).visible)


## --- D2: the answer row follows the SELECTION ------------------------------

func _leg_the_answer_row_follows_the_selection() -> void:
	var accept := _btn("AcceptInviteButton")
	var decline := _btn("DeclineInviteButton")
	_check("D2: the answer row appears while an invite waits",
			_answer_row() != null and _answer_row().visible)
	_check("D2: Accept starts DISABLED (nothing picked yet)",
			accept != null and accept.disabled)
	_check("D2: Decline starts DISABLED (nothing picked yet)",
			decline != null and decline.disabled)
	_list().select(0)
	_ui.call("_update_answer_buttons")
	_check("D2: picking a received row enables Accept",
			accept != null and not accept.disabled)
	_check("D2: picking a received row enables Decline",
			decline != null and not decline.disabled)


## --- D3: Accept joins ------------------------------------------------------

func _leg_accept_joins() -> void:
	var lead_party: String = str(_ps.get_player_party(LEAD).get("id", ""))
	_ui.call("_on_accept")
	await _frames(2)
	var mate_party: String = str(_ps.get_player_party(MATE).get("id", ""))
	_check("D3: Accept puts the invitee in the inviter's party",
			mate_party != "" and mate_party == lead_party,
			"%s vs %s" % [mate_party, lead_party])
	# T0G392-SYN-PCQPF changed this law on purpose: an answered invite is not
	# ERASED from the inviter's book, it reads its OUTCOME. The invitee's side is
	# still empty -- there is nothing left for them to answer.
	_check("D3: the answered invite reads its outcome on the leader's side",
			_rows().size() == 1 and str(_rows()[0]).ends_with(" - Accepted"), str(_rows()))
	_check("D3: and nothing waits for the invitee to answer",
			(_ps.invites_for(MATE) as Array).is_empty(), str(_ps.invites_for(MATE)))
	_check("D3: the answer row hides once nothing waits",
			not _answer_row().visible)


## --- D4: Decline removes and joins nothing ---------------------------------

func _leg_decline_removes() -> void:
	while _ps.is_in_party(MATE):
		_ps.leave_party(MATE)
	_invite_mate(LEAD2)
	_ui.open(MATE)
	await _frames(4)
	_check("D4: a fresh invite is waiting again", _rows().size() == 1, str(_rows()))
	_list().select(0)
	_ui.call("_update_answer_buttons")
	_ui.call("_on_decline")
	await _frames(2)
	_check("D4: Decline clears the invite", _rows().is_empty(), str(_rows()))
	_check("D4: Decline joins nothing",
			str(_ps.get_player_party(MATE).get("id", "")) == "")


## --- D5: a SENT row is not yours to answer ---------------------------------

func _leg_a_sent_row_is_not_answerable() -> void:
	_invite_mate(LEAD3)
	_ui.open(LEAD3)
	await _frames(4)
	var rows := _rows()
	_check("D5: the leader sees the party's SENT invite",
			rows.size() == 1 and str(rows[0]) == "Sent to %s" % MATE, str(rows))
	var accept := _btn("AcceptInviteButton")
	_check("D5: the answer row is hidden for a leader with no received invite",
			not _answer_row().visible)
	_list().select(0)
	_ui.call("_update_answer_buttons")
	_check("D5: selecting a SENT row never enables Accept",
			accept != null and accept.disabled)


## --- harness ---------------------------------------------------------------

func _check(what: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS  " + what)
		return
	_fail += 1
	print("FAIL  " + what + ((" -- " + detail) if detail != "" else ""))

