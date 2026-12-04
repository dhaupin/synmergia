## test_social_settings - the Social tab's privacy switches, proved on the
## services that own the decision.
##
## The defect class: the settings panel authored the row, nothing read the key,
## so the switch saved a value and changed nothing. Each leg flips a setting and
## asserts the SERVICE moved -- the refusal is named, the allow case still
## works (no over-blocking), and an auto-accept goes through the SAME path a
## manual accept uses.
##
##   allow_friend_requests        -> FriendsService.send_friend_request refuses
##   receive_party_invites        -> PartyService.invite_player refuses
##   auto_accept_party_invites    -> PartyService.invite_player joins via
##                                   accept_invite
##   allow_guild_invites          -> GuildService.invite_player refuses
##   auto_accept_guild_invites    -> GuildService.invite_player joins via
##                                   accept_guild_invite
##   block_trade_requests         -> TradeService.request_trade refuses
##   show_online_status           -> FriendsService.get_friends hides presence
##   show_location_to_friends     -> FriendsService.get_friends hides the zone
##
## WHICH PLAYER'S PREFERENCE: this host holds one account's settings, so it is
## authoritative exactly for the player PlayerManager.get_local_player_id()
## names. A recipient this host cannot know is never refused on a guess -- leg
## 3 is that negative control.
##
## Every write uses save=false so a test run cannot leave a dirty account.
##
##   sh ./scripts/godot_test_runner.sh test_social_settings -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

## A body with the one property PlayerManager duck-types for its local id.
class PhantomPlayer extends Node:
	var entity_id: String = ""


const LOCAL := "probe_local"

var _pass := 0
var _fail := 0
var _pc: Node = null
var _friends: Node = null
var _party: Node = null
var _guild: Node = null
var _trade: Node = null
var _phantom := PhantomPlayer.new()


func _initialize() -> void:
	print("=== SOCIAL SETTINGS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_friends = root.get_node_or_null("FriendsService")
	_party = root.get_node_or_null("PartyService")
	_guild = root.get_node_or_null("GuildService")
	_trade = root.get_node_or_null("TradeService")
	var pm := root.get_node_or_null("PlayerManager")
	_ok("PlayerConfig autoload present", _pc != null)
	_ok("FriendsService autoload present", _friends != null)
	_ok("PartyService autoload present", _party != null)
	_ok("GuildService autoload present", _guild != null)
	_ok("TradeService autoload present", _trade != null)
	_ok("PlayerManager autoload present", pm != null)
	if _pc == null or _friends == null or _party == null or _guild == null or _trade == null or pm == null:
		_finish()
		return
	# Bind a stand-in body so "this host owns LOCAL's settings" is true and the
	# gate has a player to be authoritative for.
	_phantom.entity_id = LOCAL
	_phantom.name = "ProbeLocalBody"
	root.add_child(_phantom)
	pm.set("local_player", _phantom)
	_ok("the host's local player is the probe body",
		str(pm.call("get_local_player_id")) == LOCAL)

	_test_friend_requests()
	_test_party_invites()
	_test_guild_invites()
	_test_trade_requests()
	_test_visibility()
	_reset()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write_setting(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


func _reset() -> void:
	_write_setting("allow_friend_requests", true)
	_write_setting("receive_party_invites", true)
	_write_setting("auto_accept_party_invites", false)
	_write_setting("allow_guild_invites", true)
	_write_setting("auto_accept_guild_invites", false)
	_write_setting("block_trade_requests", false)
	_write_setting("show_online_status", true)
	_write_setting("show_location_to_friends", true)


## --- 1: allow_friend_requests ---------------------------------------------

func _test_friend_requests() -> void:
	print("--- allow_friend_requests -> FriendsService ---")
	_write_setting("allow_friend_requests", false)
	var refused: Dictionary = _friends.send_friend_request("probe_sender_a", "A", LOCAL)
	_ok("a closed door refuses the request", bool(refused.get("success", true)) == false,
		"success=%s" % str(refused.get("success")))
	_ok("the refusal says it was the recipient",
		bool(refused.get("refused_by_recipient", false)))
	_ok("the refusal is named, not silent",
		String(refused.get("message", "")).contains("not accepting friend requests"),
		String(refused.get("message", "")))
	_ok("no request row is created", _friends.get_pending_requests_received(LOCAL).is_empty())

	_write_setting("allow_friend_requests", true)
	var allowed: Dictionary = _friends.send_friend_request("probe_sender_b", "B", LOCAL)
	_ok("an open door still accepts", bool(allowed.get("success", false)),
		String(allowed.get("message", "")))
	_ok("the request carries an id", String(allowed.get("request_id", "")) != "")

	# Negative control: this host cannot know a REMOTE account's preference, so
	# it must not invent a refusal for one.
	_write_setting("allow_friend_requests", false)
	var remote: Dictionary = _friends.send_friend_request("probe_sender_c", "C", "probe_remote")
	_ok("a recipient this host cannot know is not refused on a guess",
		bool(remote.get("success", false)), String(remote.get("message", "")))


## --- 2 / 3: party invites, with and without auto-accept --------------------

func _pending_invites_for(to_id: String) -> int:
	var rows: Dictionary = _party.get("_pending_invites")
	var count := 0
	for invite_id in rows:
		if str(rows[invite_id].get("to", "")) == to_id:
			count += 1
	return count


func _test_party_invites() -> void:
	print("--- receive_party_invites / auto_accept_party_invites -> PartyService ---")
	_write_setting("auto_accept_party_invites", false)
	_write_setting("receive_party_invites", false)

	var party_a: String = _party.create_party("probe_leader_a")
	_ok("a party exists to invite into", party_a != "")
	_ok("a closed door refuses the invite",
		_party.invite_player("probe_leader_a", LOCAL) == false)
	_ok("and no invite row is left behind", _pending_invites_for(LOCAL) == 0)

	_write_setting("receive_party_invites", true)
	var party_b: String = _party.create_party("probe_leader_b")
	_ok("a second party exists", party_b != "")
	_ok("an open door sends the invite",
		_party.invite_player("probe_leader_b", LOCAL) == true)
	_ok("the invite is pending", _pending_invites_for(LOCAL) == 1)
	_ok("but the player has not joined by hand",
		_party.is_in_party(LOCAL) == false)
	# Clear the hand-sent invite so the auto-accept leg's ledger is exact.
	_ok("the pending invite can be declined", _party.decline_invite(LOCAL) == true)
	_ok("declining clears it", _pending_invites_for(LOCAL) == 0)

	# Auto-accept must go through accept_invite: one membership, one signal.
	_write_setting("auto_accept_party_invites", true)
	var party_c: String = _party.create_party("probe_leader_c")
	_ok("a third party exists", party_c != "")
	_ok("auto-accept sends the invite",
		_party.invite_player("probe_leader_c", LOCAL) == true)
	_ok("auto-accept joined the party through the manual path",
		_party.is_in_party(LOCAL), "is_in_party=%s" % str(_party.is_in_party(LOCAL)))
	_ok("the invite row was consumed, not duplicated", _pending_invites_for(LOCAL) == 0)
	var members: Array = _party.get_party_members(party_c)
	_ok("the member list carries the player once", members.count(LOCAL) == 1,
		"%d occurrence(s)" % members.count(LOCAL))
	_party.leave_party(LOCAL)


## --- 4 / 5: guild invites, with and without auto-accept --------------------

func _test_guild_invites() -> void:
	print("--- allow_guild_invites / auto_accept_guild_invites -> GuildService ---")
	_write_setting("auto_accept_guild_invites", false)
	_write_setting("allow_guild_invites", false)

	var guild_a: String = _guild.create_guild("ProbeGuildA", "PGA", "probe_founder_a")
	_ok("a guild exists to invite into", guild_a != "")
	_ok("a closed door refuses the invite",
		_guild.invite_player("probe_founder_a", LOCAL) == false)
	_ok("and the player did not join", _guild.is_in_guild(LOCAL) == false)

	_write_setting("allow_guild_invites", true)
	var guild_b: String = _guild.create_guild("ProbeGuildB", "PGB", "probe_founder_b")
	_ok("a second guild exists", guild_b != "")
	_ok("an open door sends the invite",
		_guild.invite_player("probe_founder_b", LOCAL) == true)
	_ok("but the player has not joined by hand", _guild.is_in_guild(LOCAL) == false)

	_write_setting("auto_accept_guild_invites", true)
	var guild_c: String = _guild.create_guild("ProbeGuildC", "PGC", "probe_founder_c")
	_ok("a third guild exists", guild_c != "")
	_ok("auto-accept sends the invite",
		_guild.invite_player("probe_founder_c", LOCAL) == true)
	_ok("auto-accept joined through the manual accept path",
		_guild.is_in_guild(LOCAL), "is_in_guild=%s" % str(_guild.is_in_guild(LOCAL)))
	var guild_row: Dictionary = _guild.get_player_guild(LOCAL)
	_ok("the membership is the inviter's guild",
		str(guild_row.get("id", "")) == guild_c,
		"got '%s' want '%s'" % [str(guild_row.get("id", "")), guild_c])
	var members: Array = guild_row.get("members", [])
	_ok("the member list carries the player once", _count_member(members, LOCAL) == 1,
		"%d occurrence(s)" % _count_member(members, LOCAL))


func _count_member(members: Array, player_id: String) -> int:
	var n := 0
	for row in members:
		if row is Dictionary and str(row.get("id", "")) == player_id:
			n += 1
	return n


## --- 6: block_trade_requests ----------------------------------------------

func _test_trade_requests() -> void:
	print("--- block_trade_requests -> TradeService ---")
	_write_setting("block_trade_requests", false)
	_ok("an open door has no refusal to name", _trade.trade_refusal(LOCAL) == "")

	_write_setting("block_trade_requests", true)
	var refusal: String = _trade.trade_refusal(LOCAL)
	_ok("a closed door names the recipient", refusal.contains(LOCAL), refusal)
	_ok("the refusal says what is blocked",
		refusal.contains("not accepting trade requests"), refusal)
	_ok("the request entry point refuses it",
		_trade.request_trade("probe_trader", LOCAL) == false)

	# A recipient this host cannot know is not refused on a guess.
	_ok("a remote recipient is not refused on a guess", _trade.trade_refusal("probe_remote") == "")


## --- 7 / 8: what another player is told ------------------------------------

func _friend_row(viewer_id: String, target_id: String) -> Dictionary:
	for row in _friends.get_friends(viewer_id):
		if str(row.get("player_id", "")) == target_id:
			return row
	return {}


func _test_visibility() -> void:
	print("--- show_online_status / show_location_to_friends -> FriendsService ---")
	_write_setting("show_online_status", true)
	_write_setting("show_location_to_friends", true)
	_friends.set_player_online(LOCAL, "Me", "zone_starter_plains")
	_friends.add_friend("probe_viewer", LOCAL, "Me")

	var open_row := _friend_row("probe_viewer", LOCAL)
	_ok("a sharing player shows as online to a friend",
		bool(open_row.get("online", false)), str(open_row))
	_ok("and shares the zone", str(open_row.get("zone", "")) == "zone_starter_plains",
		str(open_row.get("zone", "")))

	_write_setting("show_online_status", false)
	var hidden_row := _friend_row("probe_viewer", LOCAL)
	_ok("hiding presence drops the online flag", bool(hidden_row.get("online", true)) == false)
	_ok("hiding presence drops last_seen", int(hidden_row.get("last_seen", -1)) == 0)
	_ok("hiding presence drops the zone too",
		str(hidden_row.get("zone", "x")) == "", str(hidden_row.get("zone", "")))

	_write_setting("show_online_status", true)
	_write_setting("show_location_to_friends", false)
	var no_zone := _friend_row("probe_viewer", LOCAL)
	_ok("presence is shared again", bool(no_zone.get("online", false)))
	_ok("but the location is withheld", str(no_zone.get("zone", "x")) == "",
		str(no_zone.get("zone", "")))

	# The player's OWN view is never gated by their privacy switches.
	var own: Dictionary = _friends.call("_get_player_status", LOCAL)
	_ok("the player still sees their own presence", bool(own.get("online", false)))
	_ok("the player still sees their own zone",
		str(own.get("zone", "")) == "zone_starter_plains", str(own.get("zone", "")))
	_ok("the services still see the player online", _friends.is_online(LOCAL))


func _finish() -> void:
	print("=== %d passed, %d failed ===" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
