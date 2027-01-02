## PartyService - Party management
## Handles party creation, invites, member management, loot rules, and XP sharing
extends Node
# QoSService uses static shim methods (AGENTS.md allowlist); the const is required.
const QoSService = preload("res://core/autoload/qos_service.gd")

## Resolve CooldownService autoload safely.
func _cooldown():
	var ml = Engine.get_main_loop()
	if ml == null:
		return null
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("CooldownService")
const CharacterData = preload("res://core/schemas/character_data.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")

# Frame-level notification dispatch (see game/core/notifications/).
# kick_player dispatches a PARTY kind toast to the kicked member so
# they know it was a leader action (vs. a disconnect or a disband).
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind

# Party data (party_id -> party data dict)
var _parties: Dictionary = {}

# Player to party mapping (entity_id -> party_id)
var _player_parties: Dictionary = {}

# Party limits (using GameConfig for centralized configuration)
const MAX_PARTY_SIZE: int = GameConfig.Party.MAX_SIZE
const MAX_PARTY_ROSTER_SIZE: int = GameConfig.Party.MAX_ROSTER_SIZE
const INVITE_TIMEOUT_SECONDS: float = GameConfig.Party.INVITE_TIMEOUT_SECONDS
## How long a SETTLED invite (accepted / declined / expired / closed) stays in
## the book. A leader who pressed Invite has to be able to read the answer;
## before this an invite was ERASED the moment it was answered, so the leader's
## row simply vanished and "did they say no?" had no answer anywhere.
const INVITE_SETTLED_KEEP_SECONDS: float = GameConfig.Party.INVITE_SETTLED_KEEP_SECONDS

## The invite book's states. `open` is the only one that can be answered; the
## rest are outcomes the leader reads.
const INVITE_OPEN := "open"
const INVITE_ACCEPTED := "accepted"
const INVITE_DECLINED := "declined"
const INVITE_EXPIRED := "expired"
## Closed for a reason other than the invitee's own answer: the target joined a
## party by another door, the party filled, or the party disbanded.
const INVITE_CLOSED := "closed"

## The outcome words the pane draws, in ONE table: the leader's row tail and a
## screen reader both read this, so a state can never be spelled twice.
const INVITE_STATE_LABELS := {
	INVITE_OPEN: "Waiting",
	INVITE_ACCEPTED: "Accepted",
	INVITE_DECLINED: "Declined",
	INVITE_EXPIRED: "Expired",
	INVITE_CLOSED: "Closed",
}

## Every reason a party action can be refused, in the words the pane states and
## the service notifies -- ONE table, so a sentence cannot drift between the two
## doors, and the two-canvas audit measures every sentence it holds.
const REFUSAL := {
	"no_name": "A player name is required.",
	"no_member": "You are not in a party.",
	"no_party": "That party is gone.",
	"self": "You cannot invite yourself.",
	"restricted": "You are restricted from inviting.",
	"cooldown": "Too soon after your last invite.",
	"full": "The party is full.",
	"already_member": "Already in your party.",
	"in_party": "Already in a party.",
	"already_invited": "Already invited.",
	"declined_invites": "Not accepting party invites.",
	"in_room": "Inside a room - leave it first.",
}

# Pending invites (invite_id -> {from, to, timestamp})
var _pending_invites: Dictionary = {}
var _next_invite_id: int = 1

const _kv_party := "party:"
const _kv_invite := "party:invite:"

# Loot rules
enum LootRule {
				FREE_FOR_ALL,		 # Everyone can loot
				ROUND_ROBIN,		 # Rotate who can loot
				LEADER,					 # Only leader can loot
				MASTER_LOOTER		 # Leader assigns loot
}

signal party_created(party_id: String, leader_id: String)
signal party_disbanded(party_id: String)
signal player_joined_party(party_id: String, player_id: String)
signal player_left_party(party_id: String, player_id: String, reason: String)
signal party_invite_sent(from_id: String, to_id: String)
signal party_invite_accepted(from_id: String, to_id: String)
signal party_invite_declined(from_id: String, to_id: String)
signal party_invite_expired(invite_id: String)
signal leader_changed(party_id: String, old_leader_id: String, new_leader_id: String)
signal loot_rule_changed(party_id: String, rule: LootRule)
signal party_member_updated(party_id: String, player_id: String)
signal xp_shared(party_id: String, base_xp: int, xp_distribution: Dictionary, killer_id: String)

func _ready() -> void:
	GameLog.info("PartyService: Ready")

	_load_parties()

## Create a new party
func create_party(leader_id: String, is_raid: bool = false) -> String:
		# QoS: Rate limit party creation (player notified by QoSService)
	if not QoSService.rate_limit(leader_id, "party"):
		return ""

		# Security: Check if player is party restricted
	if SecurityService.is_restricted(leader_id, "party"):
		_notify_player(leader_id, "You are temporarily restricted from creating parties.")
		return ""

	if _player_parties.has(leader_id):
		GameLog.warn("PartyService: Player %s already in a party" % leader_id)
		return ""

	var party_id := "party_%s_%d" % [leader_id, Time.get_ticks_msec()]
	var party := {
	"id": party_id,
	"leader_id": leader_id,
	"is_raid": is_raid,
	"members": [leader_id],
	"max_size": MAX_PARTY_ROSTER_SIZE if is_raid else MAX_PARTY_SIZE,
			# A party that has expressed no preference SHARES. It used to open one bag
		# for whoever walked over first, so a two-member kill paid one member; the
		# deposit seam now deals item shares round-robin over the members present
		# (LootRulesService.party_share_plan). FREE_FOR_ALL is still a real choice
		# (/lootrule ffa) and still means one open bag.
		"loot_rule": LootRule.ROUND_ROBIN,
	# WHERE the rule came from: "default" (nothing chosen yet), "party" (the
	# leader chose it through /lootrule or the party panel) or "dungeon_join"
	# (a room entry named the default out loud). A dungeon entry never
	# overwrites a choice; `apply_dungeon_loot_rule` reads this field.
	"loot_rule_source": "default",
	"xp_share_enabled": true,
	"created_at": Time.get_unix_time_from_system()
	}

	_parties[party_id] = party
	_player_parties[leader_id] = party_id

	_persist_party(party_id)

	party_created.emit(party_id, leader_id)
	GameLog.info("PartyService: Created party %s with leader %s" % [party_id, leader_id])

	return party_id

## Disband a party
func disband_party(party_id: String) -> bool:
		# QoS: Rate limit party disband
	if not QoSService.rate_limit(party_id, "party"):
		GameLog.debug("PartyService: Rate limited party disband for %s" % party_id)
		return false

	var party: Dictionary = _parties.get(party_id)
	if not party:
		return false

	# A disband closes the invites this party sent: an invitee must not be left
	# holding an invite into a party that no longer exists.
	_settle_party_invites(party_id, INVITE_CLOSED, "the party disbanded")

		# Remove all members from party tracking
	for member_id in party["members"]:
		_player_parties.erase(member_id)

		# Emit events for each member
	for member_id in party["members"]:
		player_left_party.emit(party_id, member_id, "Party disbanded")

	_parties.erase(party_id)
	_persist_party(party_id)
	party_disbanded.emit(party_id)
	GameLog.info("PartyService: Disbanded party %s" % party_id)

	return true

## --- Recipient privacy (Settings > Social) ---
##
## Two Social-tab switches decide whether THIS service may put an invite in
## front of the recipient: `receive_party_invites` (refuse by name) and
## `auto_accept_party_invites` (accept through the SAME path a manual accept
## uses). Before this both were written and read by nobody.
##
## WHICH PLAYER'S PREFERENCE: this host holds one account's settings
## (PlayerConfig), so the value is authoritative exactly for the player
## `PlayerManager.get_local_player_id()` names; any other recipient is not
## knowable here and the gate is skipped rather than refused on a guess.
func _player_manager() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

func _player_config() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerConfig")) if tree and tree.root else null

func _owns_settings_for(player_id: String) -> bool:
	var pm := _player_manager()
	if pm == null or not pm.has_method("get_local_player_id"):
		return false
	return str(pm.call("get_local_player_id")) == player_id

func _recipient_preference(player_id: String, key: String, default: Variant) -> Variant:
	if not _owns_settings_for(player_id):
		return default
	var pc := _player_config()
	if pc == null or not pc.has_method("get_account_setting"):
		return default
	var value = pc.get_account_setting(key, default)
	return default if value == null else value

## --- The invite book -------------------------------------------------------
##
## An invite is a QUESTION with an outcome, and both halves read the same
## records: `party_invites` is the leader's view (every row this party sent, with
## the outcome it reached) and `invites_for` is the invitee's view (OPEN rows
## only -- an answered invite is not a question). Before this the book had one
## state, "waiting": accept, decline and expiry all ERASED the row, so a leader
## could not tell "still waiting" from "said no".

## An invite's state. A record written before the book had states carries none
## and reads as open (open was the only kind then).
func _state_of(invite) -> String:
	if not (invite is Dictionary):
		return INVITE_CLOSED
	return str((invite as Dictionary).get("state", INVITE_OPEN))

## The words for a state, from the ONE table.
static func invite_state_label(state: String) -> String:
	return str(INVITE_STATE_LABELS.get(state, INVITE_STATE_LABELS[INVITE_CLOSED]))

## Settle ONE open invite into its outcome. False when it was already settled:
## an outcome is written once and never rewritten by a later door.
func _settle_invite(invite_id: String, state: String, note: String = "") -> bool:
	if not _pending_invites.has(invite_id):
		return false
	var invite = _pending_invites[invite_id]
	if not (invite is Dictionary) or _state_of(invite) != INVITE_OPEN:
		return false
	(invite as Dictionary)["state"] = state
	(invite as Dictionary)["settled_at"] = Time.get_unix_time_from_system()
	(invite as Dictionary)["note"] = note
	_persist_invite(invite_id)
	return true

## Settle every OPEN invite addressed to a player. The moment a body joins a
## party no other party's invite can be answered, and a leader's row that still
## said "Waiting" would be a lie. `joined_party_id` names WHICH party they
## joined, so the note can say whether the dead invite came from it.
func _settle_player_invites(player_id: String, state: String, joined_party_id: String, except_id: String = "") -> void:
	for invite_id in _pending_invites.keys():
		if str(invite_id) == except_id:
			continue
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str((inv as Dictionary).get("to", "")) != player_id:
			continue
		var same := str((inv as Dictionary).get("party_id", "")) == joined_party_id
		_settle_invite(str(invite_id), state, "joined this party" if same else "joined another party")

## Settle every OPEN invite a PARTY has sent: a disband closes them, because the
## party they invite into no longer exists.
func _settle_party_invites(party_id: String, state: String, note: String) -> void:
	for invite_id in _pending_invites.keys():
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str((inv as Dictionary).get("party_id", "")) != party_id:
			continue
		_settle_invite(str(invite_id), state, note)

## The id of this party's OPEN invite to a player, or "" when it has none.
func _open_invite_id(party_id: String, to_id: String) -> String:
	for invite_id in _pending_invites:
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary) or _state_of(inv) != INVITE_OPEN:
			continue
		if str((inv as Dictionary).get("party_id", "")) == party_id and str((inv as Dictionary).get("to", "")) == to_id:
			return str(invite_id)
	return ""

## Why `from_id` may NOT invite `to_id`, in the words the pane states, or ""
## when the invite is allowed. PURE: no cooldown is started and nothing is
## written, so the pane can ask before it offers the press. ONE copy of the law
## -- `invite_player` refuses through this door, never with its own ladder.
func invite_refusal(from_id: String, to_id: String) -> String:
	if to_id.strip_edges() == "":
		return REFUSAL["no_name"]
	if from_id == to_id:
		return REFUSAL["self"]
	if SecurityService.is_restricted(from_id, "party"):
		return REFUSAL["restricted"]
	var party_id: String = _player_parties.get(from_id, "")
	if party_id == "":
		return REFUSAL["no_member"]
	var party: Dictionary = _parties.get(party_id, {})
	if party.is_empty():
		return REFUSAL["no_party"]
	if party["members"].size() >= int(party["max_size"]):
		return REFUSAL["full"]
	if _player_parties.has(to_id):
		return REFUSAL["already_member"] if str(_player_parties[to_id]) == party_id else REFUSAL["in_party"]
	if _open_invite_id(party_id, to_id) != "":
		return REFUSAL["already_invited"]
	if not bool(_recipient_preference(to_id, "receive_party_invites", true)):
		return REFUSAL["declined_invites"]
	# LAST: a timing token must never mask the real answer about the TARGET.
	# Asked first, "Too soon after your last invite" hid "Already in your party"
	# and the pane stated the wrong reason for the right refusal.
	if _cooldown() and _cooldown().is_on_cooldown(from_id, "party_invite"):
		return REFUSAL["cooldown"]
	return ""

## Invite a player to party
func invite_player(from_id: String, to_id: String) -> bool:
	# ONE refusal law, asked before anything is written: the pane asks the same
	# door before it offers an invite, so "already in your party" is STATED
	# instead of a press that vanishes into a log line.
	var why: String = invite_refusal(from_id, to_id)
	if why != "":
		_notify_player(from_id, why, NotifKind.PLAYER_WARNED)
		GameLog.warn("PartyService: invite %s -> %s refused: %s" % [from_id, to_id, why])
		return false

	# The cooldown is a token, not a state: it starts here and its own refusal
	# already notifies, so the reason is never stated twice.
	if _cooldown() and not _cooldown().try_start(from_id, "party_invite"):
		return false

	var inviter_party_id: String = _player_parties.get(from_id, "")

	# Create invite
	var invite_id := "invite_%d" % _next_invite_id
	_next_invite_id += 1

	_pending_invites[invite_id] = {
		"from": from_id,
		"to": to_id,
		"party_id": inviter_party_id,
		"timestamp": Time.get_unix_time_from_system(),
		"state": INVITE_OPEN,
		"settled_at": 0.0,
		"note": "",
	}

	_persist_invite(invite_id)

	party_invite_sent.emit(from_id, to_id)
	GameLog.info("PartyService: Invite %s from %s to %s" % [invite_id, from_id, to_id])

	# Auto-accept goes through the SAME accept path a manual accept uses, so an
	# auto-accepted invite is one membership and one set of signals, never a
	# half-join written by a second code path.
	if bool(_recipient_preference(to_id, "auto_accept_party_invites", false)):
		accept_invite(to_id, invite_id)

	return true


## Accept a party invite. `only_invite_id` names WHICH pending invite when the
## caller just created one (the auto-accept path); "" keeps the manual law of
## accepting the player's oldest pending invite. ONE join body either way, so
## an auto-accepted invite can never consume a different, older invite and
## become a half-join.
func accept_invite(to_id: String, only_invite_id: String = "") -> bool:
	# Find the invite for this player
	for invite_id in _pending_invites:
		if only_invite_id != "" and invite_id != only_invite_id:
			continue
		var invite = _pending_invites[invite_id]
		if not (invite is Dictionary) or str((invite as Dictionary).get("to", "")) != to_id:
			continue
		# An answered invite is not a second answer: the row stays in the book as
		# the outcome it already is.
		if _state_of(invite) != INVITE_OPEN:
			continue
		var party_id: String = str((invite as Dictionary).get("party_id", ""))
		var from_id: String = str((invite as Dictionary).get("from", ""))

		# An expired invite is SETTLED in place -- the leader reads "Expired" --
		# and the search CONTINUES: a stale invite used to answer false for a
		# fresh one sitting behind it in the same book.
		var age: float = Time.get_unix_time_from_system() - float((invite as Dictionary).get("timestamp", 0))
		if age > INVITE_TIMEOUT_SECONDS:
			_settle_invite(str(invite_id), INVITE_EXPIRED, "timed out")
			party_invite_expired.emit(str(invite_id))
			continue

		# The party is gone or full: this invite can never be answered, and the
		# leader is told which of the two happened.
		var party: Dictionary = _parties.get(party_id, {})
		if party.is_empty() or party["members"].size() >= int(party["max_size"]):
			_settle_invite(str(invite_id), INVITE_CLOSED, "the party is gone" if party.is_empty() else "the party is full")
			continue

		party["members"].append(to_id)
		_player_parties[to_id] = party_id
		# The outcome is written BEFORE the join signals: a listener that re-reads
		# the book sees the same answer the signals announce.
		_settle_invite(str(invite_id), INVITE_ACCEPTED, "")
		_settle_player_invites(to_id, INVITE_CLOSED, party_id, str(invite_id))
		_persist_party(party_id)

		player_joined_party.emit(party_id, to_id)
		party_member_updated.emit(party_id, to_id)
		party_invite_accepted.emit(from_id, to_id)
		GameLog.info("PartyService: %s joined party %s" % [to_id, party_id])
		return true

	return false

## Decline a party invite. `only_invite_id` names WHICH pending invite when
## a pane answers a selected row -- "" keeps the oldest-invite law, so a
## caller that names a row can never decline a different, older invite.
func decline_invite(to_id: String, only_invite_id: String = "") -> bool:
	for invite_id in _pending_invites:
		if only_invite_id != "" and invite_id != only_invite_id:
			continue
		var invite = _pending_invites[invite_id]
		if not (invite is Dictionary) or str((invite as Dictionary).get("to", "")) != to_id:
			continue
		# Only a question can be answered: a settled invite keeps the answer it
		# already has.
		if _state_of(invite) != INVITE_OPEN:
			continue
		var from_id: String = str((invite as Dictionary).get("from", ""))
		_settle_invite(str(invite_id), INVITE_DECLINED, "")
		party_invite_declined.emit(from_id, to_id)
		GameLog.info("PartyService: %s declined invite from %s" % [to_id, from_id])
		return true

	return false

## Leave a party
## Why `player_id` may NOT leave the party, in the words the pane states, or ""
## when leaving is allowed.
##
## A ROOM RUN BELONGS TO THE PARTY. A member who leaves while standing in a live
## room is stranded in a run whose party they no longer belong to, and the
## members left behind fight on with a roster the room was opened for. The
## refusal names the door out -- the Rooms board's Leave Room releases the seat
## first, and then this door opens.
func leave_refusal(player_id: String) -> String:
	if not _player_parties.has(player_id):
		return REFUSAL["no_member"]
	if _parties.get(_player_parties[player_id], {}).is_empty():
		return REFUSAL["no_party"]
	if _standing_in_room(player_id):
		return REFUSAL["in_room"]
	return ""

## Does this body stand in a LIVE room right now? ONE read, through the world's
## own door (`ZoneManager.is_body_in_room`), never a second room table.
func _standing_in_room(player_id: String) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	var zm := tree.root.get_node_or_null(NodePath("ZoneManager"))
	var es := tree.root.get_node_or_null(NodePath("EntityService"))
	if zm == null or es == null or not zm.has_method("is_body_in_room") or not es.has_method("get_entity"):
		return false
	var body = es.get_entity(player_id)
	if body == null or not is_instance_valid(body):
		return false
	return bool(zm.is_body_in_room(body))

## Leave a party
func leave_party(player_id: String) -> bool:
	var why: String = leave_refusal(player_id)
	if why != "":
		_notify_player(player_id, why, NotifKind.PLAYER_WARNED)
		GameLog.warn("PartyService: %s may not leave: %s" % [player_id, why])
		return false

	var party_id: String = _player_parties.get(player_id, "")
	var party: Dictionary = _parties.get(party_id, {})
	if party.is_empty():
		return false

	# Remove from members
	party["members"].erase(player_id)
	_player_parties.erase(player_id)

	# If leader left, assign new leader
	var old_leader: String = party["leader_id"]
	if player_id == old_leader:
		if party["members"].size() > 0:
			party["leader_id"] = party["members"][0]
			leader_changed.emit(party_id, old_leader, party["leader_id"])
			GameLog.info("PartyService: New leader %s for party %s" % [party["leader_id"], party_id])
		else:
			# No members left, disband
			disband_party(party_id)
			return true

	# The roster is persisted ledger state: the boot loader rebuilds
	# _player_parties from it, so an unsaved leave/kick/promote put the
	# member back in the party after a restart.
	_persist_party(party_id)
	player_left_party.emit(party_id, player_id, "Left party")
	party_member_updated.emit(party_id, player_id)
	GameLog.info("PartyService: %s left party %s" % [player_id, party_id])

	# Check if party should be disbanded
	if party["members"].size() == 0:
		disband_party(party_id)

	return true

## Add a member to a party PROGRAMMATICALLY (no invite loop). The invite/
## accept dance exists for a human clicking a UI; an agent has no UI, and a
## remote door needs one call. The gate is the party LEADER's consent: only
## `by_id` == the leader may add. Emits the standard join signals and
## persists, so every consumer sees the same membership as an invite join.
## Refusals are honest and named (no silent no-op).
func add_member(party_id: String, player_id: String, by_id: String) -> Dictionary:
	if player_id.strip_edges() == "":
		return {"ok": false, "reason": "a member id is required"}
	var party: Dictionary = _parties.get(party_id, {})
	if party.is_empty():
		return {"ok": false, "reason": "no such party"}
	if String(party.get("leader_id", "")) != by_id:
		return {"ok": false, "reason": "only the party leader may add a member"}
	if _player_parties.has(player_id):
		return {"ok": false, "reason": "%s is already in a party" % player_id}
	if party["members"].size() >= int(party["max_size"]):
		return {"ok": false, "reason": "the party is full (%d of %d)" % [party["members"].size(), int(party["max_size"])]}
	party["members"].append(player_id)
	_player_parties[player_id] = party_id
	# The join answers every invite addressed to this player, including the one
	# this leader may have sent: a row that still said "Waiting" would be a lie.
	_settle_player_invites(player_id, INVITE_CLOSED, party_id)
	_persist_party(party_id)
	player_joined_party.emit(party_id, player_id)
	party_member_updated.emit(party_id, player_id)
	GameLog.info("PartyService: %s added to party %s by %s" % [player_id, party_id, by_id])
	return {"ok": true, "party_id": party_id, "member_id": player_id}


## Kick a player from party
func kick_player(leader_id: String, target_id: String) -> bool:
	var party_id: String = _player_parties.get(leader_id, "")
	if party_id == "":
		return false

	var party: Dictionary = _parties.get(party_id)
	if not party or party["leader_id"] != leader_id:
		GameLog.warn("PartyService: Only leader can kick players")
		return false

	if not party["members"].has(target_id):
		return false

	party["members"].erase(target_id)
	_player_parties.erase(target_id)
	_persist_party(party_id)
	player_left_party.emit(party_id, target_id, "Kicked by leader")
	party_member_updated.emit(party_id, target_id)
	GameLog.info("PartyService: Kicked %s from party %s" % [target_id, party_id])

	# Frame-level dispatch. PLAYER_WARNED -> ALERT + NORMAL. The kicked
	# member needs to know it was a leader action (so they don't think
	# the party just disbanded or they disconnected). Dedupe on
	# (target, party_id) so a kick from a different party leader within
	# the 2s PLAYER_WARNED window still surfaces, but a re-kick from
	# the same leader for the same party (e.g. a UI double-fire) collapses.
	if is_instance_valid(NotificationService):
		NotificationService.notify(
			NotifKind.PLAYER_WARNED,
			"You were kicked from the party by %s." % leader_id,
			"PartyService",
			"party_kick:%s:%s" % [target_id, party_id],
			{"party_id": party_id, "leader_id": leader_id, "event": "kicked"},
			target_id
		)

	return true

## Get party by ID
func get_party(party_id: String) -> Dictionary:
	return _parties.get(party_id, {})

## Get player's party
func get_player_party(player_id: String) -> Dictionary:
	var party_id: String = _player_parties.get(player_id, "")
	return get_party(party_id)

## Get party members
func get_party_members(party_id: String) -> Array:
	var party: Dictionary = _parties.get(party_id, {})
	return party.get("members", [])

## A readable class label for the roster: "human_warrior" -> "Human Warrior".
static func _class_label(class_id: String) -> String:
	var cleaned := class_id.strip_edges()
	if cleaned == "" or cleaned == "?":
		return "Adventurer"
	var parts := cleaned.split("_")
	for i in parts.size():
		parts[i] = parts[i].capitalize()
	return " ".join(parts)

## Get enriched party member data with names, classes, and GM status
func get_party_member_details(party_id: String) -> Array[Dictionary]:
	var party: Dictionary = _parties.get(party_id, {})
	var member_ids: Array = party.get("members", [])
	var details: Array[Dictionary] = []

	for member_id in member_ids:
		var detail: Dictionary = {"id": member_id, "name": str(member_id), "class": "Adventurer", "is_gm": false, "is_leader": false}

		# Get player entity data. Server bodies expose character_data as a
		# property, but the live globe body owns it behind _get_character_data()
		# (and carries character_class as a string): reading only the property
		# left every member as "Hero [?]".
		var entity = EntityService.get_entity(member_id) if EntityService else null
		if entity:
			var char_data = null
			if entity.has_method("_get_character_data"):
				char_data = entity.call("_get_character_data")
			if char_data == null and "character_data" in entity:
				char_data = entity.get("character_data")
			var class_raw := ""
			if char_data != null:
				if "display_name" in char_data and str(char_data.display_name) != "":
					detail["name"] = str(char_data.display_name)
				if "class_id" in char_data:
					class_raw = str(char_data.class_id)
				if "is_gm" in char_data and char_data.has_method("is_gm"):
					detail["is_gm"] = bool(char_data.is_gm())
			if class_raw == "" and "character_class" in entity:
				class_raw = str(entity.get("character_class"))
			if class_raw != "":
				detail["class"] = _class_label(class_raw)
				if char_data == null:
					detail["is_gm"] = CharacterData.is_gm_class(class_raw)
			if "display_name" in entity and str(entity.get("display_name")) != "":
				detail["name"] = str(entity.get("display_name"))

		# Check if leader
		if party.get("leader_id", "") == member_id:
			detail["is_leader"] = true

		details.append(detail)

	return details

## The PARTY's side of the invite book -- the LEADER's view: every invite this
## party has sent, OPEN or SETTLED, with the outcome it reached. It used to
## answer open rows only and an answered invite was erased, so the leader's row
## vanished the moment the invitee said yes or no and the pane could never say
## which. `invites_for` is the invitee's side and answers OPEN rows only.
func party_invites(party_id: String) -> Array:
	var rows: Array = []
	var now := Time.get_unix_time_from_system()
	for invite_id in _pending_invites:
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str((inv as Dictionary).get("party_id", "")) != party_id:
			continue
		var to_id := str((inv as Dictionary).get("to", ""))
		# A row past its timeout is SETTLED on read, so the leader reads
		# "Expired" even on a host whose sweep has not run yet.
		if _state_of(inv) == INVITE_OPEN:
			if now - float((inv as Dictionary).get("timestamp", 0)) > INVITE_TIMEOUT_SECONDS:
				_settle_invite(str(invite_id), INVITE_EXPIRED, "timed out")
		var state := _state_of(inv)
		var ts := float((inv as Dictionary).get("timestamp", 0.0))
		var age: float = now - ts
		rows.append({
			"id": str(invite_id),
			"to_id": to_id,
			"player_name": _name_of(to_id),
			"state": state,
			"state_label": invite_state_label(state),
			"note": str((inv as Dictionary).get("note", "")),
			"age_s": int(age),
			"ts": ts,
		})
	# Newest first, by the RECORD's own stamp: two invites sent in the same
	# second tie on a whole-second age and would sort arbitrarily.
	rows.sort_custom(func(a, b): return float(a.get("ts", 0.0)) > float(b.get("ts", 0.0)))
	return rows

## Pending invites ADDRESSED TO this player, oldest first -- the INVITEE's side
## of the book. `party_invites` above answers the PARTY's side (whom this party
## has invited), which is the leader's view and the opposite of what an
## invitee can act on: the Party pane showed only the leader's rows, so an
## invitee could neither see nor answer their own invite, and `accept_invite`
## had no live caller at all.
func invites_for(player_id: String) -> Array:
	if player_id == "":
		return []
	var rows: Array = []
	var now := Time.get_unix_time_from_system()
	for invite_id in _pending_invites:
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str((inv as Dictionary).get("to", "")) != player_id:
			continue
		# An answered invite is not a question: this list is what the invitee can
		# answer, and nothing else.
		if _state_of(inv) != INVITE_OPEN:
			continue
		var ts := float((inv as Dictionary).get("timestamp", 0.0))
		var age: float = now - ts
		if age > INVITE_TIMEOUT_SECONDS:
			_settle_invite(str(invite_id), INVITE_EXPIRED, "timed out")
			continue
		rows.append({
			"id": str(invite_id),
			"from_id": str((inv as Dictionary).get("from", "")),
			"from_name": _name_of(str((inv as Dictionary).get("from", ""))),
			"party_id": str((inv as Dictionary).get("party_id", "")),
			"age_s": int(age),
			"ts": ts,
			"state": INVITE_OPEN,
		})
	# Newest first, by the record's own stamp (see party_invites).
	rows.sort_custom(func(a, b): return float(a.get("ts", 0.0)) > float(b.get("ts", 0.0)))
	return rows

## A body's display name when the world has one, the id otherwise. The pane
## names an inviter by the name a player knows them by, never a raw id.
func _name_of(player_id: String) -> String:
	if player_id == "":
		return ""
	var es = get_node_or_null(NodePath("/root/EntityService"))
	if es != null and es.has_method("get_entity"):
		var body = es.get_entity(player_id)
		if body != null and is_instance_valid(body) and "display_name" in body:
			var shown := str(body.display_name)
			if shown != "":
				return shown
	return player_id

## Check if player is in a party
func is_in_party(player_id: String) -> bool:
	return _player_parties.has(player_id)

## Get party size
func get_party_size(party_id: String) -> int:
	var party: Dictionary = _parties.get(party_id)
	return party["members"].size() if party else 0

## Set loot rule
func set_loot_rule(leader_id: String, rule: LootRule) -> bool:
	var party_id: String = _player_parties.get(leader_id, "")
	if party_id == "":
		return false

	var party: Dictionary = _parties.get(party_id)
	if not party or party["leader_id"] != leader_id:
		return false

	party["loot_rule"] = rule
	# An explicit choice is the party's own from now on: a later dungeon join
	# must keep it, not replace it with the room's default.
	party["loot_rule_source"] = "party"
	_persist_party(party_id)
	loot_rule_changed.emit(party_id, rule)
	GameLog.info("PartyService: Loot rule changed to %s for party %s" % [LootRule.keys()[rule], party_id])

	return true

## The ONE name for a rule, in the words a player reads. Every surface that
## announces a rule (the /lootrule command's answer, the dungeon join) asks
## here, so a rule can never be "round robin" in one place and "rotating" in
## another. Index-safe: an unknown rule answers the enum's own word.
static func loot_rule_label(rule: int) -> String:
	var names := ["free for all", "round robin", "leader", "master looter"]
	if rule < 0 or rule >= names.size():
		return "unset"
	return names[rule]


## The DUNGEON JOIN's loot law: a party of TWO OR MORE that enters a room
## leaves with a stated rule, and every member can read it.
##
## Why here and not in the room: the rule belongs to the PARTY (the split
## reads `party["loot_rule"]` through LootRulesService), so the room asks the
## owner of the rule instead of keeping a second copy. A party that already
## CHOSE a rule keeps it -- a room entry must never overwrite a decision. A
## party that never chose gets ROUND_ROBIN, which is the same default
## `create_party` writes and the same one `test_party_loot` proves splits the
## bag; naming it at the door is what turns a silent default into a rule the
## player was told.
##
## A solo run sets nothing and says nothing: one hand has nothing to split.
##
## Returns {applied, party_id, rule, source, members, reason}. `source` is
## "party" when a choice was kept and "dungeon_join" when the door named one.
func apply_dungeon_loot_rule(member_id: String, zone_id: String) -> Dictionary:
	var out := {
		"applied": false, "party_id": "", "rule": -1, "source": "",
		"members": [], "reason": "",
	}
	var party_id: String = _player_parties.get(member_id, "")
	if party_id == "":
		out["reason"] = "solo -- one hand has nothing to split"
		return out
	out["party_id"] = party_id
	var party: Dictionary = _parties.get(party_id, {})
	if party.is_empty():
		out["reason"] = "party '%s' is not loaded" % party_id
		return out
	var members: Array = party.get("members", [])
	out["members"] = members
	if members.size() < 2:
		out["reason"] = "one member has nothing to split"
		return out
	var rule: int = int(party.get("loot_rule", LootRule.ROUND_ROBIN))
	if str(party.get("loot_rule_source", "default")) == "party":
		out["applied"] = true
		out["rule"] = rule
		out["source"] = "party"
		return out
	party["loot_rule"] = LootRule.ROUND_ROBIN
	party["loot_rule_source"] = "dungeon_join"
	party["loot_rule_set_in"] = zone_id
	_parties[party_id] = party
	_persist_party(party_id)
	# The party panel and every other listener see the change the same way a
	# /lootrule press announces it -- one door, one signal.
	loot_rule_changed.emit(party_id, LootRule.ROUND_ROBIN)
	GameLog.info("PartyService: dungeon '%s' named %s for party %s" % [
		zone_id, loot_rule_label(LootRule.ROUND_ROBIN), party_id])
	out["applied"] = true
	out["rule"] = LootRule.ROUND_ROBIN
	out["source"] = "dungeon_join"
	return out


## The party's stated rule, or -1 when it has no party. Read by a surface
## that must show what a shared drop will do (the room's own row).
func get_loot_rule(member_id: String) -> int:
	var party_id: String = _player_parties.get(member_id, "")
	if party_id == "":
		return -1
	return int(_parties.get(party_id, {}).get("loot_rule", -1))


## Promote member to leader
func promote_to_leader(current_leader_id: String, new_leader_id: String) -> bool:
	var party_id: String = _player_parties.get(current_leader_id, "")
	if party_id == "":
		return false

	var party: Dictionary = _parties.get(party_id)
	if not party or party["leader_id"] != current_leader_id:
		return false

	if not party["members"].has(new_leader_id):
		return false

	var old_leader: String = party["leader_id"]
	party["leader_id"] = new_leader_id

		# Move old leader to end of members list (MOVE: the old leader is
		# still on the roster, so a bare append listed them twice -- the
		# party read one fuller, share_xp split over the extra head, and
		# leaving erased only one copy, leaving a ghost member behind)
	party["members"].erase(new_leader_id)
	party["members"].erase(old_leader)
	party["members"].insert(0, new_leader_id)
	party["members"].append(old_leader)
	_persist_party(party_id)

	leader_changed.emit(party_id, old_leader, new_leader_id)
	GameLog.info("PartyService: Promoted %s to leader of party %s" % [new_leader_id, party_id])

	return true

## Get nearby party members (for sharing buffs, XP, etc.)
func get_nearby_members(player_id: String, range: float = 100.0) -> Array[String]:
	var party_id: String = _player_parties.get(player_id, "")
	if party_id == "":
		return []

	var party: Dictionary = _parties.get(party_id)
	if not party:
		return []

		# This would need access to player positions
		# For now, return all members except self
	var nearby: Array[String] = []
	for member_id in party["members"]:
		if member_id != player_id:
			nearby.append(member_id)

	return nearby

## Share XP with party members
func share_xp(party_id: String, base_xp: int, killer_id: String) -> Dictionary:
	var party: Dictionary = _parties.get(party_id)
	if not party:
		return {}

	var members: Array = party["members"]
	var member_count: int = members.size()

	# Guard against empty party
	if member_count == 0:
		return {}

	# XP sharing bonus per additional member
	var xp_bonus: float = 1.0 + (member_count - 1) * 0.1

	var xp_distribution: Dictionary = {}
	for member_id in members:
		var xp := int(base_xp * xp_bonus / member_count)
		xp_distribution[member_id] = xp

	# The share announcement: the HUD's companion line (who saw the
	# split) never had an emitter OR a listener -- the signal is the
	# contract, and kill_rewards already drives this entry point.
	xp_shared.emit(party_id, base_xp, xp_distribution, killer_id)

	return xp_distribution

## Periodic cleanup of expired invites
func _process(_delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	for invite_id in _pending_invites.keys():
		var invite = _pending_invites[invite_id]
		if not (invite is Dictionary):
			_pending_invites.erase(invite_id)
			continue
		if _state_of(invite) == INVITE_OPEN:
			if now - float((invite as Dictionary).get("timestamp", 0.0)) > INVITE_TIMEOUT_SECONDS:
				_settle_invite(str(invite_id), INVITE_EXPIRED, "timed out")
				party_invite_expired.emit(str(invite_id))
			continue
		# A settled row is the leader's receipt: it stays long enough to be read,
		# then it goes.
		if now - float((invite as Dictionary).get("settled_at", 0.0)) > INVITE_SETTLED_KEEP_SECONDS:
			_pending_invites.erase(invite_id)
			_persist_invite(str(invite_id))

func _notify_player(player_id: String, message: String, kind: int = NotifKind.SECURITY_BLOCKED) -> void:
	if not is_instance_valid(NotificationService):
		GameLog.warn("PartyService: NotificationService not available, cannot notify %s" % player_id)
		return
	# Frame-level dispatch. Default kind is SECURITY_BLOCKED because
	# both call sites (line 57/117) are security-driven restrictions
	# from SecurityService.is_restricted.
	NotificationService.notify(
		kind,
		message,
		"PartyService",
		"party_notif:%s:%s" % [player_id, message.hash()],
		{"player_id": player_id},
		player_id
	)

func _load_parties() -> void:
	var store := DictStore.new()
	var keys := store.all_keys()
	var party_keys: Array = []
	var invite_keys: Array = []
	for key in keys:
		if key.begins_with(_kv_party):
			party_keys.append(key)
		elif key.begins_with(_kv_invite):
			invite_keys.append(key)

	if not party_keys.is_empty():
		var party_results: Dictionary = store.get_many(party_keys)
		for key in party_keys:
			var data: Dictionary = party_results.get(key, {})
			if data:
				var party_id: String = key.substr(_kv_party.length())
				_parties[party_id] = data
				for member_id in data.get("members", []):
					_player_parties[member_id] = party_id

	if not invite_keys.is_empty():
		var invite_results: Dictionary = store.get_many(invite_keys)
		for key in invite_keys:
			var data: Dictionary = invite_results.get(key, {})
			if data:
				var invite_id: String = key.substr(_kv_invite.length())
				_pending_invites[invite_id] = data
		# The id counter must clear every loaded id, or the next invite reuses a
		# name and overwrites a record the book already holds.
		for invite_id in _pending_invites.keys():
			var suffix: String = str(invite_id).trim_prefix("invite_")
			if suffix.is_valid_int():
				_next_invite_id = maxi(_next_invite_id, int(suffix) + 1)
		# A restart is not a second chance to answer an old invite: an OPEN row
		# past its timeout settles as expired, and a settled row past its keep
		# window goes.
		var now := Time.get_unix_time_from_system()
		for invite_id in _pending_invites.keys():
			var inv = _pending_invites[invite_id]
			if not (inv is Dictionary):
				_pending_invites.erase(invite_id)
				continue
			if _state_of(inv) == INVITE_OPEN:
				if now - float((inv as Dictionary).get("timestamp", 0.0)) > INVITE_TIMEOUT_SECONDS:
					_settle_invite(str(invite_id), INVITE_EXPIRED, "timed out")
				continue
			if now - float((inv as Dictionary).get("settled_at", 0.0)) > INVITE_SETTLED_KEEP_SECONDS:
				_pending_invites.erase(invite_id)
				_persist_invite(str(invite_id))

func _persist_party(party_id: String) -> void:
	var store := DictStore.new()
	var key := _kv_party + party_id
	if _parties.has(party_id) and not _parties[party_id].is_empty():
		store.set_kv(key, _parties[party_id])
	else:
		store.erase(key)

func _persist_invite(invite_id: String) -> void:
	var store := DictStore.new()
	var key := _kv_invite + invite_id
	if _pending_invites.has(invite_id) and not _pending_invites[invite_id].is_empty():
		store.set_kv(key, _pending_invites[invite_id])
	else:
		store.erase(key)


func persist_all() -> void:
	var store := DictStore.new()
	var entries: Dictionary = {}
	for party_id in _parties.keys():
		var key: String = _kv_party + party_id
		if _parties[party_id] and not _parties[party_id].is_empty():
			entries[key] = _parties[party_id]
	for invite_id in _pending_invites.keys():
		var key: String = _kv_invite + invite_id
		if _pending_invites[invite_id] and not _pending_invites[invite_id].is_empty():
			entries[key] = _pending_invites[invite_id]
	if not entries.is_empty():
		store.set_batch(entries)
