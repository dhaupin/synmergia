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

## Invite a player to party
func invite_player(from_id: String, to_id: String) -> bool:
		# Use CooldownService for unified cooldown management
	if _cooldown() and not _cooldown().try_start(from_id, "party_invite"):
		return false

		# Security: Check if player is party restricted
	if SecurityService.is_restricted(from_id, "party"):
		_notify_player(from_id, "You are temporarily restricted from party invites.")
		return false

	if from_id == to_id:
		return false

		# Check if inviter is in a party
	var inviter_party_id: String = _player_parties.get(from_id, "")
	if inviter_party_id == "":
		GameLog.warn("PartyService: Inviter %s not in a party" % from_id)
		return false

	var party: Dictionary = _parties.get(inviter_party_id)
	if not party:
		return false

		# Check party size
	if party["members"].size() >= party["max_size"]:
		GameLog.warn("PartyService: Party %s is full" % inviter_party_id)
		return false

		# Check if invitee is already in a party
	if _player_parties.has(to_id):
		GameLog.warn("PartyService: Target %s already in a party" % to_id)
		return false

	# The recipient's Social tab decides, by name: the inviter is told why
	# there is no invite instead of the request vanishing.
	if not bool(_recipient_preference(to_id, "receive_party_invites", true)):
		_notify_player(from_id, "%s is not accepting party invites." % to_id)
		return false

		# Create invite
	var invite_id := "invite_%d" % _next_invite_id
	_next_invite_id += 1

	_pending_invites[invite_id] = {
	"from": from_id,
	"to": to_id,
	"party_id": inviter_party_id,
	"timestamp": Time.get_unix_time_from_system()
	}

	_persist_invite(invite_id)

	party_invite_sent.emit(from_id, to_id)
	GameLog.info("PartyService: Invite %s from %s to %s" % [invite_id, from_id, to_id])

	# Auto-accept goes through the SAME accept path a manual accept uses, so an
	# auto-accepted invite is one membership and one set of signals, never a
	# half-join written by a second code path.
	if bool(_recipient_preference(to_id, "auto_accept_party_invites", false)):
		accept_invite(to_id, invite_id)

		# Set up expire timer (simplified - in production use a proper timer)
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
		var invite: Dictionary = _pending_invites[invite_id]
		if invite["to"] == to_id:
			var party_id: String = invite["party_id"]
			var from_id: String = invite["from"]

		# Remove expired invites
			var age: float = Time.get_unix_time_from_system() - invite["timestamp"]
			if age > INVITE_TIMEOUT_SECONDS:
				_pending_invites.erase(invite_id)
				party_invite_expired.emit(invite_id)
				return false

		# Add to party
			var party: Dictionary = _parties.get(party_id)
			if party and party["members"].size() < party["max_size"]:
				party["members"].append(to_id)
				_player_parties[to_id] = party_id
				_pending_invites.erase(invite_id)
				_persist_invite(invite_id)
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
		var invite: Dictionary = _pending_invites[invite_id]
		if invite["to"] == to_id:
			var from_id: String = invite["from"]
			_pending_invites.erase(invite_id)
			_persist_invite(invite_id)
			party_invite_declined.emit(from_id, to_id)
			GameLog.info("PartyService: %s declined invite from %s" % [to_id, from_id])
			return true

	return false

## Leave a party
func leave_party(player_id: String) -> bool:
	var party_id: String = _player_parties.get(player_id, "")
	if party_id == "":
		return false

	var party: Dictionary = _parties.get(party_id)
	if not party:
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

## Pending invites addressed to members of this party, in the row shape the
## Party panel reads. The panel called this method, but PartyService never
## defined it, so the pending list stayed empty after a successful invite.
func get_pending_invites(party_id: String) -> Array:
	var rows: Array = []
	for invite_id in _pending_invites:
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str(inv.get("party_id", "")) != party_id:
			continue
		var to_id := str(inv.get("to", ""))
		rows.append({
			"id": str(invite_id),
			"to_id": to_id,
			"from_id": str(inv.get("from", "")),
			"player_name": to_id,
		})
	return rows

## Pending invites ADDRESSED TO this player, oldest first -- the INVITEE's side
## of the book. `get_pending_invites` above answers the PARTY's side (whom this
## party has invited), which is the leader's view and the opposite of what an
## invitee can act on: the Party pane showed only the leader's rows, so an
## invitee could neither see nor answer their own invite, and `accept_invite`
## had no live caller at all.
func invites_for(player_id: String) -> Array:
	if player_id == "":
		return []
	var rows: Array = []
	for invite_id in _pending_invites:
		var inv = _pending_invites[invite_id]
		if not (inv is Dictionary):
			continue
		if str(inv.get("to", "")) != player_id:
			continue
		var age: float = Time.get_unix_time_from_system() - float(inv.get("timestamp", 0))
		rows.append({
			"id": str(invite_id),
			"from_id": str(inv.get("from", "")),
			"from_name": _name_of(str(inv.get("from", ""))),
			"party_id": str(inv.get("party_id", "")),
			"age_s": int(age),
			"expired": age > INVITE_TIMEOUT_SECONDS,
		})
	rows.sort_custom(func(a, b): return int(a.get("age_s", 0)) > int(b.get("age_s", 0)))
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
func _process(delta: float) -> void:
	var now := Time.get_unix_time_from_system()
	var to_remove: Array = []

	for invite_id in _pending_invites:
		var invite: Dictionary = _pending_invites[invite_id]
		var age: float = now - invite.get("timestamp", 0.0)
		if age > INVITE_TIMEOUT_SECONDS:
			to_remove.append(invite_id)

	for invite_id in to_remove:
		_pending_invites.erase(invite_id)
		party_invite_expired.emit(invite_id)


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
