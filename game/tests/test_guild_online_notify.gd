# test_guild_online_notify.gd - "Guild Member Online Alerts" has a real emitter.
#
# The defect class: Settings > Social authored `notify_guild_online`, the
# NotificationService had a tested helper (notify_guild_member_online) and the
# preference was resolved at the delivery door -- but NOTHING ever emitted the
# event, so the switch saved a bool and changed nothing.
#
# The seam is FriendsService.player_status_changed: it owns the tree's ONE
# presence book (`_online_players`). GuildService reads that flip and speaks
# only for a genuine offline -> online transition by a member of the LOCAL
# player's guild, once per arrival.
#
# Legs, all on the real autoloads (no stub service):
#   1. WIRED     -- GuildService is connected to FriendsService's signal.
#   2. ONCE      -- a guild-mate coming online delivers exactly one
#                   guild_online notification, addressed to the local player.
#   3. NO REPEAT -- a repeated set_player_online (reconnect / re-sync) adds none.
#   4. RE-ARM    -- offline then online is a NEW arrival and speaks again.
#   5. SELF      -- the local player's own seat is never announced.
#   6. STRANGER  -- a player who is not in the guild is never announced.
#   7. NO GUILD  -- with no local guild, nothing is announced.
#
#   sh ./scripts/godot_test_runner.sh test_guild_online_notify -j 1
#
# Exit 0 = every leg holds. Failures print FAIL lines and exit 1.
extends SceneTree

## A local-player seat with the two fields PlayerManager duck-types. Node2D
## (not Node) so the a11y world walk finds a global_position on it.
class ProbeBody extends Node2D:
	var entity_id: String = ""
	var display_name: String = ""

var _checks: int = 0
var _fails: int = 0
var _seen: Array = []
var _gs: Node = null
var _friends: Node = null
var _ns: Node = null
var _pm: Node = null

const LEAD := "glon_lead"
const MEMBER := "glon_m1"
const STRANGER := "glon_stranger"
const SOLO := "glon_solo"


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  ok    %s  %s" % [label, detail])
	else:
		_fails += 1
		print("  FAIL  %s  %s" % [label, detail])


## Every delivered notification, in order.
func _capture(entity_id: String, notification: Dictionary) -> void:
	_seen.append({"entity_id": entity_id, "notification": notification})


## How many guild_online alerts reached `member_name`, optionally only those
## addressed to `recipient`.
func _guild_online_count(member_name: String, recipient: String = "") -> int:
	var found := 0
	for row in _seen:
		var note: Dictionary = row.get("notification", {})
		var data: Dictionary = note.get("data", {})
		if str(data.get("notify_class", "")) != "guild_online":
			continue
		if recipient != "" and str(row.get("entity_id", "")) != recipient:
			continue
		if bool(data.get("notify_suppressed", false)):
			continue
		if str(note.get("message", "")).contains(member_name):
			found += 1
	return found


func _seat(entity_id: String) -> void:
	var body := ProbeBody.new()
	body.entity_id = entity_id
	body.display_name = entity_id
	root.add_child(body)
	_pm.set_local_player(body)


func _join(leader: String, who: String) -> bool:
	var cd: Node = root.get_node_or_null("CooldownService")
	if cd != null:
		cd.cancel_cooldown(leader, "guild_invite")
	if not _gs.invite_player(leader, who):
		return false
	for invite_id in _gs._pending_guild_invites.keys():
		if str(_gs._pending_guild_invites[invite_id].get("to_id", "")) == who:
			return _gs.accept_guild_invite(invite_id, who)
	return false


func _run() -> void:
	await process_frame
	_gs = root.get_node_or_null("GuildService")
	_friends = root.get_node_or_null("FriendsService")
	_ns = root.get_node_or_null("NotificationService")
	_pm = root.get_node_or_null("PlayerManager")
	_check("GuildService autoload present", _gs != null)
	_check("FriendsService autoload present", _friends != null)
	_check("NotificationService autoload present", _ns != null)
	_check("PlayerManager autoload present", _pm != null)
	if _gs == null or _friends == null or _ns == null or _pm == null:
		_finish()
		return

	# The bridge is deferred (autoload order puts FriendsService after
	# GuildService), so give the deferred call its frame.
	await process_frame
	_check("GuildService is bridged to FriendsService presence",
		_friends.player_status_changed.is_connected(Callable(_gs, "_on_member_presence_changed")))

	_seat(LEAD)
	_check("the local seat resolves to the probe body", _pm.get_local_player_id() == LEAD,
		_pm.get_local_player_id())
	var gid: String = _gs.create_guild("OnlineProbe", "OP", LEAD)
	_check("guild created", gid != "")
	_check("a member joins the local player's guild", _join(LEAD, MEMBER))
	_check("the stranger stays guildless", not _gs.is_in_guild(STRANGER))

	_ns.notification_sent.connect(_capture)

	print("--- 2. a guild-mate arriving speaks once ---")
	# No body is mounted for the member, so GuildService resolves the name to
	# the id: the alert reads "glon_m1 is now online."
	_friends.set_player_online(MEMBER, "Mira", "zone_probe")
	await process_frame
	_check("one guild_online alert for the arrival", _guild_online_count(MEMBER) == 1,
		"%d" % _guild_online_count(MEMBER))
	_check("it is addressed to the local player",
		_guild_online_count(MEMBER, LEAD) == 1)

	print("--- 3. a repeated online (reconnect / re-sync) does not repeat ---")
	_friends.set_player_online(MEMBER, "Mira", "zone_probe")
	await process_frame
	_friends.set_player_online(MEMBER, "Mira", "zone_probe")
	await process_frame
	_check("still exactly one alert", _guild_online_count(MEMBER) == 1,
		"%d" % _guild_online_count(MEMBER))

	print("--- 4. offline then back is a NEW arrival ---")
	_friends.set_player_offline(MEMBER)
	await process_frame
	_ns.reset_dedupe()
	_friends.set_player_online(MEMBER, "Mira", "zone_probe")
	await process_frame
	_check("the second arrival speaks again", _guild_online_count(MEMBER) == 2,
		"%d" % _guild_online_count(MEMBER))

	print("--- 5. the local seat is never announced to itself ---")
	_friends.set_player_online(LEAD, "Lead", "zone_probe")
	await process_frame
	_check("no alert about our own seat", _guild_online_count(LEAD, LEAD) == 0,
		"%d" % _guild_online_count(LEAD, LEAD))

	print("--- 6. a non-member is never announced ---")
	_friends.set_player_online(STRANGER, "Sam", "zone_probe")
	await process_frame
	_check("no alert about a stranger", _guild_online_count(STRANGER) == 0,
		"%d" % _guild_online_count(STRANGER))

	print("--- 7. no guild, no guild-mate alerts ---")
	_seat(SOLO)
	_friends.set_player_offline(MEMBER)
	await process_frame
	_ns.reset_dedupe()
	var before := _guild_online_count(MEMBER)
	_friends.set_player_online(MEMBER, "Mira", "zone_probe")
	await process_frame
	_check("a guildless local player hears nothing", _guild_online_count(MEMBER) == before,
		"%d -> %d" % [before, _guild_online_count(MEMBER)])

	_finish()


func _finish() -> void:
	if _pm != null:
		_pm.set_local_player(null)
	# A count footer the vacuous guard can READ. "%d checks, %d failed" is not
	# a receipt (the rule wants "N passed" / "N compiled"), and this test's
	# per-leg line says "ok" without any verdict word -- so a full 16-leg run
	# was reported VACUOUS, which is a red gate on a test that asserted.
	print("=== GUILD ONLINE: %d passed, %d failed (%d checks) ===" % [
		_checks - _fails, _fails, _checks])
	quit(1 if _fails > 0 else 0)
